local _, VS = ...

-- An icon in the top right corner of a bag item, saying what to do with it:
--   a gold coin: sell it to a vendor. The auction house, after its 5% cut, pays less than vendorBagMargin
--     percent (15 by default) more than a vendor, for the item itself and for its disenchant materials. A
--     listing that doesn't sell loses its deposit, so a slightly higher price isn't worth the risk and the
--     undercutting. Junk (grey items) always gets the coin.
--   the disenchant icon (the loot roll's): disenchant it. Its materials, after the cut, are worth more than
--     the item on the auction house and more than the margin above what a vendor pays.
--   nothing: list it on the auction house, or there's nothing to compare (an item that can be listed but has
--     no auction price yet).
-- Soulbound gear can't be listed or traded, so it's only compared on a character who can disenchant. Gear
-- that isn't soulbound counts its disenchant value on every character, as it can be sent to an enchanter.
-- Items vendors refuse (AutoSell.VendorsRefuse) count as worth nothing to a vendor.
-- The default bags only: each bag frame's UpdateItems is hooked (the combined bag and the separate bags, the
-- reagent bag included).

VS.BagIcons = {}
local BagIcons = VS.BagIcons

local COIN = "Interface\\MoneyFrame\\UI-GoldIcon"
local DISENCHANT = "Interface\\Buttons\\UI-GroupLoot-DE-Up" -- the loot roll's Disenchant button
local ICON_SIZE = 13

local function IsOn()
  return VendorSniperDB ~= nil and VS.GetSetting("vendorBagIcons") ~= false -- nil: saved settings not loaded yet
end

-- What to do with the bag item: "vendor", "disenchant", or nil (list it, or nothing to compare).
local function Verdict(bag, slot)
  local info = C_Container.GetContainerItemInfo(bag, slot)
  if not (info and info.itemID) then
    return nil
  end
  local link = info.hyperlink or info.itemID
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
  if VS.InEquipmentSet(bag, slot) then
    return nil -- part of an equipment set: keep it, whatever it's worth (junk is never useful gear)
  end
  local cut = VS.Disenchant.AH_CUT
  local auction = 0
  if not info.isBound then
    -- by link: gear is priced by item level and suffix
    auction = VS.Prices.AuctionByLink(info.hyperlink or info.itemID)
    if not (auction and auction > 0) then
      return nil -- it can be listed, but at an unknown price: nothing to compare
    end
    auction = auction * cut
  end
  local disenchant = 0
  if not info.isBound or VS.DisenchantClick.KnowsDisenchant() then
    disenchant = (VS.Disenchant.GetValue(link) or 0) * cut
  end
  local listed = math.max(auction, disenchant) -- the best the auction house pays, for the item or its materials
  if listed <= 0 then
    return nil
  end
  local margin = tonumber(VS.GetSetting("vendorBagMargin")) or 15
  if sellPrice > 0 and listed <= sellPrice * (1 + margin / 100) then
    return "vendor"
  elseif disenchant > auction then
    return "disenchant"
  end
end

local function UpdateButton(button)
  local ok, bag = pcall(button.GetBagID, button)
  local slot = button:GetID()
  local verdict = IsOn() and ok and type(bag) == "number" and slot and slot > 0 and Verdict(bag, slot)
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
  if verdict == "vendor" then
    icon:SetTexture(COIN)
  elseif verdict == "disenchant" then
    icon:SetTexture(DISENCHANT)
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

-- Redraws the icons of the open bags (after a scan brought new prices, or the setting changed).
function BagIcons.Refresh()
  EachBagFrame(function(frame)
    if frame:IsShown() then
      UpdateFrame(frame)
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
VS.On("SETTINGS_CHANGED", function(key)
  if key == "vendorBagIcons" or key == "vendorBagMargin" then
    BagIcons.Refresh()
  end
end)
