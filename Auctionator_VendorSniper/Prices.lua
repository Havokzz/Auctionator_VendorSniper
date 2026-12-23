local _, VS = ...

-- Prices from Auctionator's official API (Auctionator.API.v1). Every call is guarded, so an Auctionator
-- problem shows up as "no price" instead of an error.

VS.Prices = {}
local Prices = VS.Prices

local function CallAPI(name, itemID)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  local fn = api and api[name]
  if not fn or not itemID then
    return nil
  end
  local ok, value = pcall(fn, VS.callerID, itemID)
  if ok then
    return value
  end
end

-- PRICES_UPDATED fires when Auctionator has saved new prices: after its scans (Auctionator's own update
-- callback), and after you search for or post an item yourself, as its Selling tab does (Auctionator saves the
-- lowest price it finds, and your posted price when it's lower, but doesn't announce those). Auctionator saves
-- a scan's prices a little at a time, up to a few seconds after the last page arrives, so anything that shows
-- prices recalculates on this rather than on SCAN_DONE alone.
VS.On("LOADED", function()
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.RegisterForDBUpdate then
    pcall(api.RegisterForDBUpdate, VS.callerID, function()
      VS.Fire("PRICES_UPDATED")
    end)
  end
end)

-- After a search's results or a posted auction, once Auctionator has saved its price (it may wait for the
-- item's data to load first): one PRICES_UPDATED for a burst of them. Profiteer's own searches (a scan,
-- sniping, buying, the Gear tab fetching versions' stats) are left out: Auctionator saves nothing from them,
-- and they come every few seconds.
local SEARCH_SETTLE = 1
local searchRefreshPending = false

local function ProfiteerSearching()
  return (VS.Scan and VS.Scan.IsBusy and VS.Scan.IsBusy())
    or (VS.Shop and VS.Shop.IsSniping and VS.Shop.IsSniping())
    or (VS.Buy and VS.Buy.GetState and VS.Buy.GetState() == "searching")
    or (VS.Gear and VS.Gear.IsFetchingVersion and VS.Gear.IsFetchingVersion())
end

local searchEvents = CreateFrame("Frame")
for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
  "AUCTION_HOUSE_AUCTION_CREATED" }) do
  VS.SafeRegister(searchEvents, event)
end
searchEvents:SetScript("OnEvent", function(_, event)
  if searchRefreshPending or (event ~= "AUCTION_HOUSE_AUCTION_CREATED" and ProfiteerSearching()) then
    return
  end
  searchRefreshPending = true
  C_Timer.After(SEARCH_SETTLE, function()
    searchRefreshPending = false
    VS.Fire("PRICES_UPDATED")
  end)
end)

-- Auctionator's latest auction house price per unit, or nil.
function Prices.Auction(itemID)
  return CallAPI("GetAuctionPriceByItemID", itemID)
end

-- Auctionator's latest auction house price for the item in a link, or nil. Gear needs this: Auctionator
-- prices it by suffix ("of the Beast") as well as by item, and the item's price is the cheapest of all its
-- suffixes (in game: Tracker's Tunic of the Beast 2g 10s, any Tracker's Tunic 1g 10s).
-- Auctionator tells the suffix from the item's full name, which only exists once the game has loaded the
-- item; asked before that, it answers with the cheapest-of-all price. So an item that isn't loaded yet has
-- no price here (it's asked to load, and GET_ITEM_INFO_RECEIVED follows), and a suffixed item never falls
-- back to the item ID's price.
function Prices.AuctionByLink(link)
  if type(link) ~= "string" then
    return Prices.Auction(link)
  end
  local itemID = C_Item.GetItemInfoInstant(link)
  local name = C_Item.GetItemInfo(link)
  if not name then
    if itemID and C_Item.RequestLoadItemDataByID then
      C_Item.RequestLoadItemDataByID(itemID)
    end
    return nil
  end
  local price = CallAPI("GetAuctionPriceByItemLink", link)
  local suffixed = itemID and C_Item.GetItemNameByID and name ~= C_Item.GetItemNameByID(itemID)
  if price or suffixed then
    return price
  end
  return Prices.Auction(itemID)
end

-- Days since Auctionator last saw the item on the auction house (0 = today), or nil.
function Prices.AgeDays(itemID)
  return CallAPI("GetAuctionAgeByItemID", itemID)
end

-- Merchant prices per character. A merchant charges each character differently (reputation discounts), and
-- Auctionator keeps one vendor price per item, from whichever character saw it last. So every character
-- records what merchants charge it: VendorSniperDB.vendorPrices[itemID]["Name-Realm"] = copper per unit
-- (gold-priced items only), updated whenever a merchant window is open, and which merchant and where:
-- VendorSniperDB.vendorWhere[itemID]["Name-Realm"] = "Merchant, Zone". A character keeps its cheapest
-- merchant's price: another merchant's replaces it only when cheaper; the same merchant's always does (a
-- price that changed). MERCHANT_PRICES_CHANGED fires when any of it changed.
local function RecordMerchant()
  local key = VS.Recipes.CharacterKey()
  VendorSniperDB.vendorPrices = VendorSniperDB.vendorPrices or {}
  VendorSniperDB.vendorWhere = VendorSniperDB.vendorWhere or {}
  local prices, wheres = VendorSniperDB.vendorPrices, VendorSniperDB.vendorWhere
  local merchant, zone = UnitName("npc"), GetRealZoneText()
  local here = merchant and ((zone and zone ~= "") and (merchant .. ", " .. zone) or merchant) or nil
  local changed = false
  for index = 1, GetMerchantNumItems() do
    local itemID = GetMerchantItemID(index)
    local price, stack, extended
    local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(index)
    if info then
      price, stack, extended = info.price, info.stackCount, info.hasExtendedCost
    else
      local _
      _, _, price, stack, _, _, _, extended = GetMerchantItemInfo(index)
    end
    if itemID and price and price > 0 and not extended then
      local each = math.floor(price / math.max(1, stack or 1) + 0.5)
      prices[itemID] = prices[itemID] or {}
      local old = prices[itemID][key]
      local oldWhere = wheres[itemID] and wheres[itemID][key]
      if not old or each <= old or (here and oldWhere == here) then
        changed = changed or each ~= old or here ~= oldWhere
        prices[itemID][key] = each
        wheres[itemID] = wheres[itemID] or {}
        wheres[itemID][key] = here
      end
    end
  end
  if changed then
    VS.Fire("MERCHANT_PRICES_CHANGED")
  end
end

local merchantEvents = CreateFrame("Frame")
merchantEvents:RegisterEvent("MERCHANT_SHOW")
VS.SafeRegister(merchantEvents, "MERCHANT_UPDATE")
merchantEvents:SetScript("OnEvent", function()
  if VendorSniperDB then
    pcall(RecordMerchant)
  end
end)

-- What a merchant charges for the item: the cheapest of your characters' prices, and that character
-- ("Name-Realm"); before any of them has seen it at a merchant, Auctionator's vendor price (no character).
-- Nil when neither knows.
function Prices.VendorBuy(itemID)
  local known = VendorSniperDB and VendorSniperDB.vendorPrices and VendorSniperDB.vendorPrices[itemID]
  if known then
    local best, who
    for key, price in pairs(known) do
      if not best or price < best then
        best, who = price, key
      end
    end
    if best then
      return best, who
    end
  end
  return CallAPI("GetVendorPriceByItemID", itemID)
end

-- Which merchant charges a character ("Name-Realm") its price for the item, and where: "Merchant, Zone", or
-- nil (not recorded: prices saved by older versions, or Auctionator's).
function Prices.VendorWhere(itemID, key)
  local wheres = VendorSniperDB and VendorSniperDB.vendorWhere and VendorSniperDB.vendorWhere[itemID]
  return key and wheres and wheres[key] or nil
end

-- The character name of a "Name-Realm" key, for display.
function Prices.CharacterName(key)
  return key and key:match("^[^-]+") or nil
end

-- The cheapest way to get one unit: auction house or a vendor. price, source ("AH" or "vendor"), and for a
-- vendor the character who pays that price (or nil); or nil.
function Prices.Cheapest(itemID)
  local auction = Prices.Auction(itemID)
  local vendor, who = Prices.VendorBuy(itemID)
  if vendor and vendor > 0 and (not auction or vendor <= auction) then
    return vendor, "vendor", who
  end
  if auction and auction > 0 then
    return auction, "AH"
  end
end
