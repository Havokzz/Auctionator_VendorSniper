local _, VS = ...

-- Live listings: searches single items (one at a time, as the auction house allows) and keeps what's listed,
-- price and amount, cheapest first. Lets a tab price an amount from what's really on sale instead of the
-- lowest listing, which can be a single cheap "lure": the Darkmoon tab's Update prices and plan, and the
-- Merchant's Favor tab's check before it opens a search. Kept for the session.

VS.Listings = {}
local Listings = VS.Listings


local listings = {} -- itemID -> { at = time(), units = { { price, quantity }, ... } cheapest first, total }
Listings.data = listings

-- What `units` of an item cost from its listings, cheapest first; nil (and how many are listed) when fewer are
-- on sale, or when it hasn't been checked.
function Listings.Cost(itemID, units)
  local data = listings[itemID]
  if not data then
    return nil
  end
  if units <= 0 then
    return 0
  end
  local left, cost = units, 0
  for _, listing in ipairs(data.units) do
    local take = math.min(left, listing[2])
    cost, left = cost + take * listing[1], left - take
    if left <= 0 then
      return cost
    end
  end
  return nil, data.total
end

local check = { queue = {}, done = 0, total = 0 } -- the listing check under way
local SEARCH_TIMEOUT = 3
local checkEvents = CreateFrame("Frame")
local CheckNext -- defined below

local function Finish(changed)
  check.running, check.item = false, nil
  if check.onChange then
    check.onChange()
  end
  if changed and check.label then
    VS.Print("%s: listings checked for %d item%s.", check.label, check.done, check.done == 1 and "" or "s")
  end
  if check.onDone then
    check.onDone(changed)
  end
end

local function Store(itemID, units)
  table.sort(units, function(a, b)
    return a[1] < b[1]
  end)
  local total = 0
  for _, listing in ipairs(units) do
    total = total + listing[2]
  end
  listings[itemID] = { at = time(), units = units, total = total }
end

local function ReadCommodity(itemID)
  local units = {}
  for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local row = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
    if row and row.unitPrice and row.quantity and not row.containsOwnerItem then
      units[#units + 1] = { row.unitPrice, row.quantity }
    end
  end
  Store(itemID, units)
end

local function ReadItems(itemKey)
  local units = {}
  for index = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local row = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
    if row and row.buyoutAmount and not row.containsOwnerItem then
      local quantity = math.max(1, row.quantity or 1)
      units[#units + 1] = { row.buyoutAmount / quantity, quantity }
    end
  end
  Store(itemKey.itemID, units)
end

function CheckNext()
  if not check.running then
    return
  end
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    VS.Print("the price check stopped (the auction house closed).")
    Finish(false)
    return
  end
  if VS.Shop.IsSniping() or VS.Scan.IsBusy() then
    C_Timer.After(1, CheckNext) -- wait: their searches would cross ours
    return
  end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    C_Timer.After(0.25, CheckNext)
    return
  end
  local itemID = table.remove(check.queue, 1)
  if not itemID then
    Finish(true)
    return
  end
  check.item = itemID
  check.id = (check.id or 0) + 1
  local mine = check.id
  C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(itemID), {}, true)
  if check.onChange then
    check.onChange()
  end
  C_Timer.After(SEARCH_TIMEOUT, function()
    if check.running and check.id == mine and check.item == itemID then
      -- no answer: nothing listed
      Store(itemID, {})
      check.done = check.done + 1
      check.item = nil
      CheckNext()
    end
  end)
end

checkEvents:SetScript("OnEvent", function(_, event, arg)
  if not (check.running and check.item) then
    return
  end
  local itemID = event == "COMMODITY_SEARCH_RESULTS_UPDATED" and arg or (type(arg) == "table" and arg.itemID)
  if itemID ~= check.item then
    return
  end
  local ok, err = pcall(event == "COMMODITY_SEARCH_RESULTS_UPDATED" and ReadCommodity or ReadItems, arg)
  if not ok then
    VS.Debug("listings: %s", tostring(err))
  end
  check.done = check.done + 1
  check.item = nil
  CheckNext()
end)
VS.SafeRegister(checkEvents, "COMMODITY_SEARCH_RESULTS_UPDATED")
VS.SafeRegister(checkEvents, "ITEM_SEARCH_RESULTS_UPDATED")

-- Starts searching the listings of these items (one at a time, as the auction house allows). onChange is
-- called as it goes and when it's done.
function Listings.Check(itemIDs, onChange, onDone, label)
  if check.running then
    return
  end
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    VS.Print("open the auction house first.")
    return
  end
  if VS.Scan.IsReceiving() then
    VS.Print("wait until the scan reaches 95%, then check again (a search now would break the scan).")
    return
  end
  check.queue, check.done, check.total, check.running = {}, 0, #itemIDs, true
  check.onChange, check.onDone, check.label = onChange, onDone, label
  for i, itemID in ipairs(itemIDs) do
    check.queue[i] = itemID
  end
  CheckNext()
end

-- The check's state: running, items done, items in all.
function Listings.Status()
  return check.running == true, check.done, check.total
end

-- When the listings were last checked (time()), or nil.
function Listings.Age()
  local newest
  for _, data in pairs(listings) do
    newest = math.max(newest or 0, data.at)
  end
  return newest
end

-- An item's listings when checked within maxAge seconds (default 10 minutes), else nil.
function Listings.Fresh(itemID, maxAge)
  local data = listings[itemID]
  if data and time() - data.at <= (maxAge or 600) then
    return data
  end
end
