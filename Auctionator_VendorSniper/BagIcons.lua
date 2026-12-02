local _, VS = ...

-- A gold coin in the top right corner of a bag item that's better sold to a vendor: the auction house, after
-- its 5% cut, pays less than vendorBagMargin percent (15 by default) more than a vendor. A listing that
-- doesn't sell loses its deposit, so a slightly higher auction price isn't worth the risk and the undercutting.
--
-- Junk (grey items) always gets the coin. Other items are compared only when Auctionator has an auction
-- price; soulbound items, items without a vendor price and items vendors refuse (AutoSell.VendorsRefuse)
-- get no coin. The default bags only: each bag
-- frame's UpdateItems is hooked (the combined bag and the separate bags, the reagent bag included).

VS.BagIcons = {}
local BagIcons = VS.BagIcons

local ICON = "Interface\\MoneyFrame\\UI-GoldIcon"
local ICON_SIZE = 13

local function IsOn()
  return VendorSniperDB ~= nil and VS.GetSetting("vendorBagIcons") ~= false -- nil: saved settings not loaded yet
end

-- True if the bag item is better sold to a vendor: junk, or the auction house, after its cut, pays less than
-- the margin more than a vendor.
local function VendorIsBetter(bag, slot)
  local info = C_Container.GetContainerItemInfo(bag, slot)
  if not (info and info.itemID) or info.hasNoValue or VS.AutoSell.VendorsRefuse(info.itemID) then
    return false
  end
  local sellPrice = select(11, C_Item.GetItemInfo(info.hyperlink or info.itemID))
  if not (sellPrice and sellPrice > 0) then
    return false
  end
  if info.quality == Enum.ItemQuality.Poor then
    return true -- junk goes to a vendor, whatever the auction house says
  end
  local auction = VS.Prices.Auction(info.itemID)
  if info.isBound or not (auction and auction > 0) then
    return false
  end
  local margin = tonumber(VS.GetSetting("vendorBagMargin")) or 15
  return auction * VS.Disenchant.AH_CUT <= sellPrice * (1 + margin / 100)
end

local function UpdateButton(button)
  local ok, bag = pcall(button.GetBagID, button)
  local slot = button:GetID()
  local show = IsOn() and ok and type(bag) == "number" and slot and slot > 0 and VendorIsBetter(bag, slot)
  local icon = button.VendorSniperCoin
  if show and not icon then
    icon = button:CreateTexture(nil, "OVERLAY", nil, 2)
    icon:SetTexture(ICON)
    icon:SetSize(ICON_SIZE, ICON_SIZE)
    icon:SetPoint("TOPRIGHT", -2, -2)
    button.VendorSniperCoin = icon
  end
  if icon then
    icon:SetShown(show and true or false)
  end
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

-- Redraws the coins of the open bags (after a scan brought new prices, or the setting changed).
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

VS.On("SCAN_DONE", BagIcons.Refresh)
VS.On("VENDOR_REFUSED", BagIcons.Refresh)
VS.On("SETTINGS_CHANGED", function(key)
  if key == "vendorBagIcons" or key == "vendorBagMargin" then
    BagIcons.Refresh()
  end
end)
