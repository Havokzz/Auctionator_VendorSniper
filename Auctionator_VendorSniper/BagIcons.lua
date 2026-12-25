local _, VS = ...

-- An icon in the top right corner of a bag item, saying what to do with it:
--   a gold coin: sell it to a vendor. The auction house, after its 5% cut, pays less than vendorBagMargin
--     percent (15 by default) more than a vendor, and disenchanting doesn't pay more. A listing that doesn't
--     sell loses its deposit, so a slightly higher price isn't worth the risk and the undercutting. Junk (grey
--     items) always gets the coin.
--   the disenchant icon (the loot roll's): disenchant it. Its materials, after the cut, are worth more than a
--     vendor pays, by however little: listing materials costs next to nothing. The item itself sells for less
--     on the auction house, or for too little above the vendor's price to be worth listing (the margin).
--   a green + or an orange -: an essence that sells for more converted (see Disenchant.Convert). +: combine
--     three lesser into a greater, shown once there are three in the bags; -: split a greater into three lesser.
--   nothing: list it on the auction house, or there's nothing to compare (an item that can be listed but has
--     no auction price yet).
-- Soulbound gear can't be listed or traded, so it's only compared on a character who can disenchant. Gear
-- that isn't soulbound counts its disenchant value on every character, as it can be sent to an enchanter.
-- Items vendors refuse (AutoSell.VendorsRefuse) count as worth nothing to a vendor.
-- The default bags: each bag frame's UpdateItems is hooked (the combined bag and the separate bags, the
-- reagent bag included). Baganator, which replaces them: the icon is one of its corner widgets, registered
-- through its public API (top right by default; players can move it in Baganator's icon corner settings).

VS.BagIcons = {}
local BagIcons = VS.BagIcons

local COIN = "Interface\\MoneyFrame\\UI-GoldIcon"
local DISENCHANT = "Interface\\Buttons\\UI-GroupLoot-DE-Up" -- the loot roll's Disenchant button
local TEXTURES = {
  vendor = COIN,
  disenchant = DISENCHANT,
  combine = "Interface\\AddOns\\Auctionator_VendorSniper\\Textures\\Combine",
  split = "Interface\\AddOns\\Auctionator_VendorSniper\\Textures\\Split",
}
local ICON_SIZE = 13

local function IsOn()
  return VendorSniperDB ~= nil and VS.GetSetting("vendorBagIcons") ~= false -- nil: saved settings not loaded yet
end

-- What to do with an essence before listing it: "combine" or "split", and what one is then worth on the auction
-- house; nil to list it as it is. Combining takes three lesser ones: all in this character's bags count, for an
-- alt's in Baganator only that stack.
local function Conversion(info, bag)
  local way, _, after = VS.Disenchant.Convert(info.itemID)
  if way == "combine" then
    local needed = VS.Disenchant.LESSER_PER_GREATER
    local count = bag and C_Item.GetItemCount(info.itemID) or info.stackCount or info.itemCount or 0
    if count < needed then
      return nil
    end
    after = after / needed
  end
  return way, after
end

-- What to do with an item: a key of TEXTURES, or nil (list it, or nothing to compare).
-- info: its container item info (itemID, hyperlink or Baganator's itemLink, quality, isBound, hasNoValue, count).
-- bag, slot: where it is in this character's bags; nil for an item seen elsewhere (an alt's bags in Baganator),
-- which skips the equipment set check and doesn't compare soulbound gear.
local function Verdict(info, bag, slot)
  if not (info and info.itemID) then
    return nil
  end
  local link = info.hyperlink or info.itemLink or info.itemID
  if not C_Item.GetItemInfo(link) then
    BagIcons.waiting = true -- not loaded yet: no icon until it is (see GET_ITEM_INFO_RECEIVED below)
    return nil
  end
  local sellPrice = 0
  if not info.hasNoValue and not VS.AutoSell.VendorsRefuse(info.itemID) then
    sellPrice = select(11, C_Item.GetItemInfo(link)) or 0
  end
  if info.quality == Enum.ItemQuality.Poor then
    return sellPrice > 0 and "vendor" or nil -- junk goes to a vendor, whatever the auction house says
  end
  if bag and VS.InEquipmentSet(bag, slot) then
    return nil -- part of an equipment set: keep it, whatever it's worth (junk is never useful gear)
  end
  local cut = VS.Disenchant.AH_CUT
  local auction = 0
  if not info.isBound then
    -- by link: gear is priced by item level and suffix
    auction = VS.Prices.AuctionByLink(link)
    if not (auction and auction > 0) then
      return nil -- it can be listed, but at an unknown price: nothing to compare
    end
    auction = auction * cut
  end
  local disenchant = 0
  if not info.isBound or (bag and VS.DisenchantClick.KnowsDisenchant()) then
    disenchant = (VS.Disenchant.GetValue(link) or 0) * cut
  end
  local convert, converted = Conversion(info, bag)
  -- the best the auction house pays, for the item, its materials or what it converts into
  local listed = math.max(auction, disenchant, (converted or 0) * cut)
  if listed <= 0 then
    return nil
  end
  local worthListing = sellPrice * (1 + (tonumber(VS.GetSetting("vendorBagMargin")) or 15) / 100)
  if disenchant > sellPrice and (disenchant > auction or auction <= worthListing) then
    return "disenchant"
  elseif sellPrice > 0 and listed <= worthListing then
    return "vendor"
  end
  return convert
end

local function UpdateButton(button)
  local ok, bag = pcall(button.GetBagID, button)
  local slot = button:GetID()
  local verdict = IsOn() and ok and type(bag) == "number" and slot and slot > 0
    and Verdict(C_Container.GetContainerItemInfo(bag, slot), bag, slot)
  local icon = button.VendorSniperCoin
  if verdict and not icon then
    icon = button:CreateTexture(nil, "OVERLAY", nil, 2)
    icon:SetSize(ICON_SIZE, ICON_SIZE)
    icon:SetPoint("TOPRIGHT", -2, -2)
    button.VendorSniperCoin = icon
  end
  if not icon then
    return
  end
  if verdict then
    icon:SetTexture(TEXTURES[verdict])
  end
  icon:SetShown(verdict and true or false)
end

local function UpdateFrame(frame)
  if type(frame.EnumerateValidItems) ~= "function" then
    return
  end
  for _, button in frame:EnumerateValidItems() do
    if type(button.GetBagID) == "function" then
      UpdateButton(button)
    end
  end
end

local function EachBagFrame(fn)
  if ContainerFrameCombinedBags then
    fn(ContainerFrameCombinedBags)
  end
  for n = 1, NUM_CONTAINER_FRAMES or 13 do
    local frame = _G["ContainerFrame" .. n]
    if frame then
      fn(frame)
    end
  end
end

-- Baganator: where its item button's item is in this character's bags, or nil (an alt's bags, a bank seen
-- away from the bank). The button's slot is checked to still hold the item Baganator is drawing.
local function BaganatorSlot(button, link)
  if not (button and type(button.GetBagID) == "function") then
    return nil
  end
  local ok, bag = pcall(button.GetBagID, button)
  local slot = button:GetID()
  if ok and type(bag) == "number" and slot and slot > 0 and C_Container.GetContainerItemLink(bag, slot) == link then
    return bag, slot
  end
end

-- Baganator calls this to draw the widget on an item button; details: its item's info. Never returns nil, which
-- would make Baganator retry every frame while an item loads: a refresh comes once it has (see below).
local function BaganatorUpdate(icon, details)
  if details and details.quality == Enum.ItemQuality.Poor and Baganator.API.IsCornerWidgetActive
    and Baganator.API.IsCornerWidgetActive("junk") then
    return false -- junk: Baganator's own junk coin already shows
  end
  local verdict = IsOn() and details and details.itemLink
    and Verdict(details, BaganatorSlot(icon.VendorSniperButton, details.itemLink))
  if verdict then
    icon:SetTexture(TEXTURES[verdict])
  end
  return verdict and true or false
end

-- Baganator calls this once per item button for the widget it places in the corner.
local function BaganatorInit(button)
  local icon = button:CreateTexture(nil, "OVERLAY", nil, 2)
  icon:SetSize(ICON_SIZE, ICON_SIZE)
  icon.VendorSniperButton = button
  return icon
end

local function RegisterBaganator()
  local api = Baganator and Baganator.API
  if BagIcons.baganator or not (api and type(api.RegisterCornerWidget) == "function") then
    return
  end
  BagIcons.baganator = true
  api.RegisterCornerWidget("Profiteer: vendor, disenchant, combine or split", "profiteer_vendor_disenchant",
    BaganatorUpdate, BaganatorInit, { corner = "top_right", priority = 1 })
end

-- Redraws the icons of the open bags (after a scan brought new prices, or the setting changed).
function BagIcons.Refresh()
  EachBagFrame(function(frame)
    if frame:IsShown() then
      UpdateFrame(frame)
    end
  end)
  if BagIcons.baganator and type(Baganator.API.RequestItemButtonsRefresh) == "function" then
    local reasons = Baganator.Constants and Baganator.Constants.RefreshReason
    -- only the item widgets (nil, in older versions: everything)
    Baganator.API.RequestItemButtonsRefresh(reasons and reasons.ItemWidgets and { reasons.ItemWidgets } or nil)
  end
end

-- Baganator loads first (OptionalDeps); otherwise once it does.
RegisterBaganator()
if not BagIcons.baganator then
  local baganatorLoad = CreateFrame("Frame")
  baganatorLoad:RegisterEvent("ADDON_LOADED")
  baganatorLoad:SetScript("OnEvent", function(self, _, name)
    if name == "Baganator" then
      RegisterBaganator()
      self:UnregisterEvent("ADDON_LOADED")
    end
  end)
end

EachBagFrame(function(frame)
  if type(frame.UpdateItems) == "function" then
    hooksecurefunc(frame, "UpdateItems", UpdateFrame)
  end
end)

-- A bag item whose data hadn't loaded has no icon yet (its price can't be told apart from its other
-- suffixes' until then, see Prices.AuctionByLink): redraw once items arrive. GET_ITEM_INFO_RECEIVED comes
-- for every item the game loads, thousands during a scan, so only while something is waiting, at most
-- twice a second.
local REDRAW_DELAY = 0.5
local redrawPending = false
local loads = CreateFrame("Frame")
loads:RegisterEvent("GET_ITEM_INFO_RECEIVED")
loads:SetScript("OnEvent", function()
  if not BagIcons.waiting or redrawPending then
    return
  end
  redrawPending = true
  C_Timer.After(REDRAW_DELAY, function()
    redrawPending = false
    BagIcons.waiting = false
    BagIcons.Refresh()
  end)
end)

VS.On("SCAN_DONE", BagIcons.Refresh)
VS.On("PRICES_UPDATED", BagIcons.Refresh)
VS.On("VENDOR_REFUSED", BagIcons.Refresh)
-- an item put into an equipment set, or taken out: its icon comes or goes
local sets = CreateFrame("Frame")
VS.SafeRegister(sets, "EQUIPMENT_SETS_CHANGED")
sets:SetScript("OnEvent", function()
  BagIcons.Refresh()
end)
-- a third lesser essence arriving, or leaving: the + comes or goes on every stack of them, in other bags too
local enough = ""
local counts = CreateFrame("Frame")
VS.SafeRegister(counts, "BAG_UPDATE_DELAYED")
counts:SetScript("OnEvent", function()
  if not IsOn() then
    return
  end
  local now = ""
  for _, itemID in ipairs(VS.Disenchant.LESSER_ESSENCES) do
    now = now .. (C_Item.GetItemCount(itemID) >= VS.Disenchant.LESSER_PER_GREATER and "1" or "0")
  end
  if now ~= enough then
    enough = now
    BagIcons.Refresh()
  end
end)
VS.On("SETTINGS_CHANGED", function(key)
  if key == "vendorBagIcons" or key == "vendorBagMargin" then
    BagIcons.Refresh()
  end
end)
