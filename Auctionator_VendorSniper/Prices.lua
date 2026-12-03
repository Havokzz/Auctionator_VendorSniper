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

-- PRICES_UPDATED fires when Auctionator has saved new prices: after a scan, and after every search. Auctionator
-- saves a scan's prices a little at a time, up to a few seconds after the last page arrives, so anything
-- that shows prices recalculates on this rather than on SCAN_DONE alone.
VS.On("LOADED", function()
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.RegisterForDBUpdate then
    pcall(api.RegisterForDBUpdate, VS.callerID, function()
      VS.Fire("PRICES_UPDATED")
    end)
  end
end)

-- Auctionator's latest auction house price per unit, or nil.
function Prices.Auction(itemID)
  return CallAPI("GetAuctionPriceByItemID", itemID)
end

-- Auctionator's latest auction house price for the item in a link, or nil. Gear needs this: Auctionator
-- prices it by item level and suffix ("of the Eagle"), which its item ID lookup doesn't find.
function Prices.AuctionByLink(link)
  if type(link) ~= "string" then
    return Prices.Auction(link)
  end
  return CallAPI("GetAuctionPriceByItemLink", link) or Prices.Auction(C_Item.GetItemInfoInstant(link))
end

-- Days since Auctionator last saw the item on the auction house (0 = today), or nil.
function Prices.AgeDays(itemID)
  return CallAPI("GetAuctionAgeByItemID", itemID)
end

-- What a vendor charges for the item (Auctionator records it at merchants), or nil.
function Prices.VendorBuy(itemID)
  return CallAPI("GetVendorPriceByItemID", itemID)
end

-- The cheapest way to get one unit: auction house or a vendor. price, source ("AH" or "vendor"), or nil.
function Prices.Cheapest(itemID)
  local auction, vendor = Prices.Auction(itemID), Prices.VendorBuy(itemID)
  if vendor and vendor > 0 and (not auction or vendor <= auction) then
    return vendor, "vendor"
  end
  if auction and auction > 0 then
    return auction, "AH"
  end
end
