local _, VS = ...

-- Scanning the auction house for items selling below vendor price.
--
-- This uses a summary scan: an empty Browse search, paged until the server has sent everything. It lists
-- every item on sale once, with its cheapest price per unit (minPrice) and how many are on sale. It has
-- no cooldown, unlike the full "replicate" scan (one per 15 minutes). The cheapest price is all we need:
-- if any auction of an item is below vendor price, the cheapest one is. How many units are cheap enough
-- is only known once the item is searched, which the Buy flow does before every purchase anyway.
--
-- Our Scan button starts *Auctionator's* summary scan, so Auctionator stores the prices too; we read the
-- same Browse results. That function is Auctionator-internal (not its official API), so it's guarded: if
-- it's missing or errors, we page through the results ourselves. When Auctionator's own Full Scan button
-- starts a summary scan, a hook notices and we read that one as well.
--
-- Steps and their share of the progress bar, roughly their share of the time (receiving takes most of a
-- minute; the vendor prices mostly load while the pages arrive, so the rest takes about a second):
--   scanning  0-95%    the server sends the items in pages of 500 (the auction house must stay open)
--   loading   95-99%   vendor prices of items the client hasn't cached yet
--   finding   99-100%  deals

VS.Scan = {}
local Scan = VS.Scan
local ItemData = VS.ItemData

local LOAD_TIMEOUT = 60    -- seconds to wait for item data (vendor prices) before skipping the rest
local NAME_TIMEOUT = 10    -- the same for the names of deals in the list
local STALL_TIMEOUT = 30   -- seconds without a new page before the scan is given up
local NUDGE_AFTER = 4      -- seconds without a new page before the next page is asked for again
local THROTTLE_RETRY = 0.25
local SLICE_MS = 6         -- milliseconds of work per frame, so the game doesn't freeze
local DEFAULT_EXPECTED = 20000 -- browse results a first scan expects (gear has one per item level and suffix)

Scan.IDLE, Scan.SCANNING, Scan.LOADING, Scan.EVALUATING = "idle", "scanning", "loading", "evaluating"

local state = Scan.IDLE
local scanId = 0
local startedAt = 0      -- GetTime() when the scan started
local lastPageAt = 0     -- GetTime() of the last page of results
local lastNudgeAt = 0    -- GetTime() the next page was last asked for again (see Nudge)
local Nudge -- defined below
local driver             -- "auctionator" when Auctionator pages through the results, "self" when we do
local awaitingQuery = false -- the scan's browse query hasn't gone out yet (see the SendBrowseQuery hook)
local lastQuerySentAt = -1  -- GetTime() a browse query last went out
local done, total = 0, 0 -- progress within the current step
local hooked = false
local loadBatch -- the vendor prices being loaded (ItemData batch)
local removedAt = {} -- itemID -> GetTime() the buy flow found nothing left to buy
local live    -- the scan whose pages are arriving (see NewScan)
local lastScan -- the last complete scan, rechecked when a setting changes what counts as a deal
local finishing -- the scan being finished: every page is in, its vendor prices load and its deals are found
-- A scan after another (a rescan, or auto-scan) doesn't empty the list: the deals before it (by item) stay,
-- each updated in place once the new results reach its item, and those the new scan doesn't find again drop
-- out when it ends. nil for a scan into an empty list.
local previous
local NewScan -- defined below

VS.deals = {}
VS.dealsScannedAt = nil
VS.dealsStoppedAt = nil -- 0-1: how far the last scan got when it was stopped, nil if it finished

local events = CreateFrame("Frame")

local function SetState(newState, newDone, newTotal)
  state = newState
  done, total = newDone or 0, newTotal or 0
  VS.Fire("SCAN_CHANGED")
end

-- Progress -----------------------------------------------------------------------------------------

function Scan.IsBusy()
  return state ~= Scan.IDLE
end

-- True while the server is still sending pages: searches would compete with them for the throttle.
function Scan.IsReceiving()
  return state == Scan.SCANNING
end

-- state, overall progress 0-1, done and total within the current step, seconds since the scan started
function Scan.GetProgress()
  if state == Scan.LOADING then
    local loaded, all = ItemData.GetProgress(loadBatch)
    done, total = loaded or 0, all or 0
  end
  local step = total > 0 and math.min(1, done / total) or 0
  local overall = 0
  if state == Scan.SCANNING then
    overall = 0.95 * math.min(step, 0.98) -- the result count is an estimate from the last scan
  elseif state == Scan.LOADING then
    overall = 0.95 + 0.04 * step
  elseif state == Scan.EVALUATING then
    overall = 0.99 + 0.01 * step
  end
  return state, overall, done, total, state == Scan.IDLE and 0 or GetTime() - startedAt
end

-- Auctionator ------------------------------------------------------------------------------------

local function AuctionatorScanFrame()
  local frame = AuctionatorIncrementalScanFrame
  if frame and type(frame.InitiateScan) == "function" then
    return frame
  end
end

-- Whether the server has sent every page. Auctionator queues its query, so its own check (which knows
-- whether the query went out yet) is used while it pages.
local function HasFullResults()
  if driver == "auctionator" and Auctionator and Auctionator.AH and Auctionator.AH.HasFullBrowseResults then
    local ok, full = pcall(Auctionator.AH.HasFullBrowseResults)
    if ok then
      return full
    end
  end
  return C_AuctionHouse.HasFullBrowseResults()
end

-- Starting a scan --------------------------------------------------------------------------------

-- The events read while pages arrive.
local SCAN_EVENTS = {
  "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
  "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
  "ITEM_DATA_LOAD_RESULT",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
  "AUCTION_HOUSE_SHOW_ERROR", -- DatabaseError came right before pages stopped, during purchases
}

local function ListenWhileScanning(on)
  for _, event in ipairs(SCAN_EVENTS) do
    if on then
      VS.SafeRegister(events, event)
    elseif events:IsEventRegistered(event) then
      events:UnregisterEvent(event)
    end
  end
end

local function Stop(message, ...)
  scanId = scanId + 1
  live = nil
  previous = nil
  ListenWhileScanning(false)
  SetState(Scan.IDLE)
  if message then
    VS.Print(message, ...)
  end
end

-- awaiting: the scan's query hasn't been sent yet, so the browse results until then are an older search's
local function BeginScanning(by, newDriver, awaiting)
  scanId = scanId + 1
  local id = scanId
  driver = newDriver
  awaitingQuery = awaiting
  startedAt, lastPageAt, lastNudgeAt = GetTime(), GetTime(), 0
  ListenWhileScanning(true)
  live = NewScan(true)
  finishing = nil
  VS.dealsStoppedAt = nil
  if VS.dealsByItem and next(VS.dealsByItem) then
    -- a rescan: the list stays (see previous); the deal being bought stays the same deal
    previous = VS.dealsByItem
  else
    previous = nil
    VS.deals, VS.dealsByItem, lastScan = {}, nil, nil
    VS.Fire("DEALS_CHANGED", true)
  end
  SetState(Scan.SCANNING, 0, VendorSniperDB.lastScanResults or DEFAULT_EXPECTED)
  VS.Print("scan started%s. Keep the auction house open until it reaches 95%%.", by and (" by " .. by) or "")
  local function CheckStall()
    if id ~= scanId or state ~= Scan.SCANNING then
      return
    end
    if GetTime() - lastPageAt >= STALL_TIMEOUT then
      Stop("scan stopped: the server sent nothing for %d seconds.", STALL_TIMEOUT)
      return
    end
    if GetTime() - lastPageAt >= NUDGE_AFTER and GetTime() - lastNudgeAt >= NUDGE_AFTER then
      Nudge(id, "no page for " .. math.floor(GetTime() - lastPageAt) .. "s")
    end
    C_Timer.After(1, CheckStall)
  end
  C_Timer.After(1, CheckStall)
end

-- Our own paging, used only when Auctionator's scan can't be started.
local function SendOwnQuery(id)
  if id ~= scanId then
    return
  end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    C_Timer.After(THROTTLE_RETRY, function() SendOwnQuery(id) end)
    return
  end
  C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
end

local function RequestMore(id)
  if id ~= scanId or state ~= Scan.SCANNING then
    return
  end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    C_Timer.After(THROTTLE_RETRY, function() RequestMore(id) end)
    return
  end
  C_AuctionHouse.RequestMoreBrowseResults()
end

-- Asks for the next page again when none came for a while. Searches and purchases made during a scan share
-- the game's small queue of auction house messages with the page requests; when the queue is full the game
-- drops one (AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED), and if that was a page request nobody asks again:
-- Auctionator only asks for the next page when the previous one arrives. When the page arrives, Auctionator
-- reads it as usual and carries on paging.
Nudge = function(id, why)
  if id ~= scanId or state ~= Scan.SCANNING or done == 0 or HasFullResults() then
    return -- no first page yet (that query is still queued), or nothing more to ask for
  end
  lastNudgeAt = GetTime()
  VS.Debug("scan: asking for the next page again (%s)", why)
  RequestMore(id)
end

-- Auctionator's frame is created the first time the auction house opens, so this is retried until it exists.
local function HookAuctionator()
  local frame = AuctionatorScanFrame()
  if hooked or not frame then
    return
  end
  hooked = true
  hooksecurefunc(frame, "InitiateScan", function(self)
    -- our own Start is already scanning by the time it calls this, so only Auctionator's button gets here
    if state == Scan.IDLE and self.doingFullScan then
      -- Auctionator queues its query: unless it went out during this call, it's still waiting
      BeginScanning("Auctionator", "auctionator", lastQuerySentAt ~= GetTime())
    end
  end)
end

-- Knowing when the scan's query actually goes out. Until then the browse results are the previous search's
-- (a scan that was stopped, or a search of the user's), and the game sends them again whenever it refreshes
-- their prices. Counted as the new scan's pages, a scan stopped at 93% would restart at 93%.
--
-- Any other browse query while the pages arrive (a search in Auctionator's Shopping tab or the Buy tab)
-- replaces the results the scan is reading: the server never finishes the scan's, and it sat at 93% for
-- good. So the scan stops and says why.
hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", function()
  lastQuerySentAt = GetTime()
  if state == Scan.SCANNING and not awaitingQuery then
    Stop("scan stopped: another auction house search replaced its results. Scan again any time - there's no"
      .. " cooldown - and search once it reaches 95%.")
    return
  end
  awaitingQuery = false
end)

function Scan.Start()
  if state ~= Scan.IDLE then
    VS.Print("a scan is already running.")
    return
  end
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    VS.Print("open the auction house first.")
    return
  end

  HookAuctionator()
  local frame = AuctionatorScanFrame()
  if frame and frame.doingFullScan then
    BeginScanning("Auctionator", "auctionator", false) -- it's already paging; read the same results
    return
  end
  BeginScanning(nil, frame and "auctionator" or "self", true)
  if not (frame and pcall(frame.InitiateScan, frame)) then
    driver = "self"
    SendOwnQuery(scanId)
  end
end

-- Finding deals ----------------------------------------------------------------------------------
--
-- Deals show up while the pages arrive: each item is checked as soon as its vendor price is known (most
-- are cached; the rest are requested and checked when they load). Once every page is in, the complete
-- results are checked again from scratch. Deal objects are kept per item ID across both passes, so the
-- deal the Buy button is working on stays the same object.

-- The orders the list can be in (the dealSort setting, picked in the Deals tab's Sort dropdown). Each gives
-- a number per deal, biggest first; ties go by profit per item. The buy flow works down the list in this order.
Scan.SORTS = {
  profit = function(deal) return deal.profit end,
  roi = function(deal) return deal.profit / math.max(1, deal.price) end, -- return: profit per copper spent
  risk = function(deal) return -(deal.risk or 0) end,                     -- lowest first; vendor deals have none
}

local function SortDeals(deals)
  local KeyOf = Scan.SORTS[VS.GetSetting("dealSort")] or Scan.SORTS.profit
  table.sort(deals, function(a, b)
    local keyA, keyB = KeyOf(a), KeyOf(b)
    if keyA ~= keyB then
      return keyA > keyB
    end
    if a.profit ~= b.profit then
      return a.profit > b.profit
    end
    return a.itemID < b.itemID
  end)
end

local publishPending = false

-- What a deal needs to know about an item, kept from the first time the client has it loaded: itemID ->
-- { sellPrice, maxStack, materials (what it disenchants into, or nil) }. None of it ever changes. The client's
-- cache holds only so many items and a scan loads thousands, so an item can have left it again by the final
-- pass; those were skipped without a word, and came back when a setting was changed.
local facts = {}

-- An item's facts, or nil while it has never been loaded.
local function Remember(itemID)
  local known = facts[itemID]
  if not known then
    local sellPrice, maxStack = ItemData.GetSellInfo(itemID)
    if not sellPrice then
      return nil
    end
    known = { sellPrice = sellPrice, maxStack = maxStack, materials = VS.Disenchant.GetMaterials(itemID) }
    facts[itemID] = known
    VS.Fire("SCAN_ITEM", itemID) -- loaded right now: the Gear tab keeps what it needs too
  end
  return known
end

-- Prices of disenchant materials while a scan runs -------------------------------------------------
--
-- Gear often arrives before the materials it disenchants into. Until a material's own result arrives, its price from
-- before counts, as an estimate: the deal shows at once (with a "~"), is corrected as soon as the real price is in,
-- and isn't offered for buying before Buy.lua has looked the material up (deal.unsure lists the ones to look up).
local LOOKED_UP_SECONDS = 300      -- how long a price that Buy.lua looked up counts as today's
local ESTIMATE_DAYS = 3            -- older prices than this aren't used
local lookedUp = {} -- itemID -> { price = copper or nil (none on sale), at = GetTime() }

-- A material's price from before the running scan, or nil.
local function EstimatedPrice(itemID)
  local old = lookedUp[itemID]
  local scan = lastScan and lastScan.items[itemID] and lastScan or nil
  if old and old.price and (not scan or old.at >= scan.startedAt) then
    return old.price
  elseif scan and GetTime() - scan.startedAt < ESTIMATE_DAYS * 86400 then
    return scan.items[itemID].price
  end
  local days = VS.Prices and VS.Prices.AgeDays(itemID)
  return days and days <= ESTIMATE_DAYS and VS.Prices.Auction(itemID) or nil
end

-- partial: its pages are still arriving (or it was stopped), so prices can be missing that are on the way.
NewScan = function(partial)
  local scan = {
    partial = partial,
    gearBy = {},  -- material itemID -> { [itemID of gear that disenchants into it] = true }, while partial
    items = {},   -- itemID -> { itemKey, price = cheapest per unit, onSale }
    order = {},   -- itemIDs in first-seen order
    waiting = {}, -- itemID -> true while its vendor price loads
    deals = {},   -- itemID -> deal
    startedAt = startedAt,
  }
  local estimates = {} -- itemID -> its price from before this scan, or false
  -- Disenchant materials are priced from this scan's own results, not Auctionator's saved prices:
  -- Auctionator only saves the new prices after the scan ends, so until then it has older ones. One looked up
  -- since the scan started is newer still. Returns the price, and true when it's only an estimate (see above).
  -- In a complete scan, a material that isn't on sale counts as unpriced, so a value is never too high.
  function scan.priceOf(itemID)
    local item, looked = scan.items[itemID], lookedUp[itemID]
    if looked and (looked.at >= scan.startedAt or (not item and GetTime() - looked.at < LOOKED_UP_SECONDS)) then
      return looked.price
    elseif item then
      return item.price
    elseif scan.partial then
      local price = estimates[itemID]
      if price == nil then -- asked once per scan: a page can hold hundreds of items made of the same few
        price = EstimatedPrice(itemID) or false
        estimates[itemID] = price
      end
      return price or nil, price ~= false
    end
  end
  return scan
end

local function AddResult(scan, result)
  local key = result.itemKey
  local itemID = key and key.itemID
  -- battle pets have no vendor price
  if not itemID or (key.battlePetSpeciesID or 0) ~= 0 or not result.minPrice or result.minPrice <= 0
    or (result.totalQuantity or 0) <= 0 then
    return nil
  end
  local item = scan.items[itemID]
  if not item then
    item = { itemKey = key, price = result.minPrice, onSale = result.totalQuantity }
    scan.items[itemID] = item
    scan.order[#scan.order + 1] = itemID
  else
    item.onSale = item.onSale + result.totalQuantity
    if result.minPrice < item.price then
      item.price, item.itemKey = result.minPrice, key
    end
  end
  -- random-suffix gear ("of the Eagle"): each version separately too, for the Gear tab (Vendor Deals only
  -- needs the cheapest). versions = suffix -> { itemKey, price, onSale }
  local suffix = key.itemSuffix or 0
  if suffix ~= 0 then
    item.versions = item.versions or {}
    local version = item.versions[suffix]
    if not version then
      item.versions[suffix] = { itemKey = key, price = result.minPrice, onSale = result.totalQuantity }
    else
      version.onSale = version.onSale + result.totalQuantity
      if result.minPrice < version.price then
        version.price, version.itemKey = result.minPrice, key
      end
    end
  end
  return itemID
end

-- Creates, updates or drops the deal for one item. False while its vendor price has never been loaded.
-- An item's value comes from the deal source setting: its vendor price, its disenchant value, or the higher,
-- always at this scan's prices.
local function CheckItem(scan, itemID, minProfit)
  local fact = Remember(itemID)
  if not fact then
    return false
  end
  local sellPrice, maxStack, materials = fact.sellPrice, fact.maxStack, fact.materials
  if scan.partial and materials and VS.GetSetting("dealSource") ~= "vendor" then
    for _, material in ipairs(materials) do
      scan.gearBy[material[1]] = scan.gearBy[material[1]] or {}
      scan.gearBy[material[1]][itemID] = true
    end
  end
  local value, via = VS.Disenchant.WorthOf(sellPrice, materials, scan.priceOf)
  local item = scan.items[itemID]
  -- every possible disenchant result: gives the risk of a loss. Above the "Max disenchant risk" option, the
  -- item counts at its vendor price instead, or is dropped when only disenchant deals are wanted.
  local outcomes
  -- (with Deals on Disenchant only, an item that can't be disenchanted comes as "disenchant" worth 0 and no
  -- materials: nothing to work out, and it drops out below)
  if via == "disenchant" and materials then
    outcomes = VS.Disenchant.GetOutcomes(materials, scan.priceOf)
    if outcomes and VS.Disenchant.TooRisky(outcomes, item.price) then
      if VS.GetSetting("dealSource") == "disenchant" then
        scan.deals[itemID] = nil
        return true
      end
      value, via, outcomes = sellPrice, "vendor", nil
    end
  end
  -- found sold out after this scan started: its results are older than that, so leave it out. Items the
  -- game showed vendors won't buy aren't vendor deals, whatever their vendor price says.
  if value - item.price < minProfit or (removedAt[itemID] or 0) >= scan.startedAt
    or (via == "vendor" and VS.AutoSell.VendorsRefuse(itemID)) then
    scan.deals[itemID] = nil
    return true
  end
  local deal = scan.deals[itemID]
  if not deal then
    deal = VS.dealsByItem and VS.dealsByItem[itemID] or { itemID = itemID }
    scan.deals[itemID] = deal
  end
  local name, link, quality = C_Item.GetItemInfo(itemID)
  deal.itemKey = item.itemKey
  deal.name = name or deal.name or ("item:" .. itemID)
  deal.link = link or deal.link
  deal.quality = quality or deal.quality
  deal.icon = C_Item.GetItemIconByID(itemID)
  deal.sellPrice = sellPrice           -- what a vendor pays
  deal.materials = materials           -- what it disenchants into (Disenchant.GetMaterials), or nil
  if maxStack then
    deal.stackable = maxStack > 1
  end
  if deal.price ~= item.price or deal.value ~= value then
    deal.buyUnits, deal.totalProfit = nil, nil -- from a check at another price or value: out of date
  end
  deal.value, deal.via = value, via    -- what one is worth, and how ("vendor" / "disenchant")
  deal.scan = scan
  deal.unsure = nil                    -- disenchant deals: the materials whose price is only an estimate, or nil
  for _, material in ipairs(via == "disenchant" and materials or {}) do
    local _, estimate = scan.priceOf(material[1])
    if estimate then
      deal.unsure = deal.unsure or {}
      table.insert(deal.unsure, material[1])
    end
  end
  deal.price = item.price              -- cheapest price per item
  deal.onSale = item.onSale            -- items on sale in all, at any price
  deal.profit = value - item.price     -- per item, at the cheapest price
  deal.outcomes = outcomes             -- disenchant deals: every possible result (Disenchant.GetOutcomes)
  deal.risk = outcomes and VS.Disenchant.LossChance(outcomes, item.price) or nil -- chance one is a loss
  deal.riskForAllKey = nil             -- the list's tooltip works out the risk for all units again
  return true
end

-- A deal found from its remembered facts can be out of the client's cache, so its name is loaded for the list.
local naming = {} -- itemID -> true while its name loads
local function LoadNames(deals)
  local unnamed = {}
  for _, deal in ipairs(deals) do
    if not deal.link and not naming[deal.itemID] then
      naming[deal.itemID] = true
      unnamed[#unnamed + 1] = deal.itemID
    end
  end
  if #unnamed == 0 then
    return
  end
  local named = false
  local function Name(itemID)
    local deal = VS.dealsByItem and VS.dealsByItem[itemID]
    local name, link, quality = C_Item.GetItemInfo(itemID)
    if deal and link then
      deal.name, deal.link, deal.quality, named = name, link, quality, true
    end
  end
  ItemData.LoadMany(unnamed, NAME_TIMEOUT, function()
    for _, itemID in ipairs(unnamed) do
      naming[itemID] = nil
      Name(itemID)
    end
    if named then
      VS.Fire("DEALS_CHANGED")
    end
  end, Name)
end

-- Shows the scan's current deals in the list. replaced = the buy flow should start over from the top deal.
-- keepUnseen (a rescan still running, or stopped): the previous list's deals whose item the scan hasn't reached
-- yet stay in the list; without it (the scan finished) only its own deals are shown.
local function Publish(scan, replaced, keepUnseen)
  local byItem = scan.deals
  if keepUnseen and previous then
    byItem = {}
    for itemID, deal in pairs(scan.deals) do
      byItem[itemID] = deal
    end
    for itemID, deal in pairs(previous) do
      if not scan.items[itemID] and not byItem[itemID] then
        byItem[itemID] = deal
      end
    end
  end
  local deals = {}
  for _, deal in pairs(byItem) do
    deals[#deals + 1] = deal
  end
  SortDeals(deals)
  VS.deals = deals
  VS.dealsByItem = byItem
  VS.Fire("DEALS_CHANGED", replaced)
  LoadNames(deals)
end

-- At most twice a second while pages arrive.
local function PublishSoon(id)
  if publishPending then
    return
  end
  publishPending = true
  C_Timer.After(0.5, function()
    publishPending = false
    if id == scanId and live then
      Publish(live, nil, true)
    end
  end)
end

-- Checks gear again whose materials just got their real price, a little per frame: a material can be in thousands.
local recheck, rechecking = {}, false -- itemIDs waiting, in order
local function Recheck(id)
  rechecking = id == scanId and live ~= nil and #recheck > 0
  if not rechecking then
    recheck = {}
    return
  end
  local minProfit = math.max(1, VS.GetSetting("minItemProfit"))
  local deadline = debugprofilestop() + SLICE_MS
  repeat
    local itemID = table.remove(recheck)
    if live.items[itemID] then
      CheckItem(live, itemID, minProfit)
    end
  until #recheck == 0 or debugprofilestop() > deadline
  PublishSoon(id)
  C_Timer.After(0, function() Recheck(id) end)
end

local function RecheckGear(materialID)
  for itemID in pairs(live.gearBy[materialID] or {}) do
    if live.items[itemID] then
      recheck[#recheck + 1] = itemID
    end
  end
  if #recheck > 0 and not rechecking then
    rechecking = true
    local id = scanId
    C_Timer.After(0, function() Recheck(id) end)
  end
end

-- A page of results arrived while scanning.
local function AddPage(results)
  local minProfit = math.max(1, VS.GetSetting("minItemProfit"))
  for _, result in ipairs(results) do
    local itemID = AddResult(live, result)
    if itemID and live.gearBy[itemID] then
      RecheckGear(itemID)
    end
    if itemID and not live.waiting[itemID] and not CheckItem(live, itemID, minProfit) then
      live.waiting[itemID] = true
      C_Item.RequestLoadItemDataByID(itemID)
    end
  end
  PublishSoon(scanId)
end

-- The final pass over the complete results.
local function Evaluate(id, scan)
  local order = scan.order
  SetState(Scan.EVALUATING, 0, #order)
  local minProfit = math.max(1, VS.GetSetting("minItemProfit"))
  local position, skipped = 0, 0
  local function Step()
    if id ~= scanId then
      return
    end
    local deadline = debugprofilestop() + SLICE_MS
    while position < #order do
      position = position + 1
      if not CheckItem(scan, order[position], minProfit) then
        skipped = skipped + 1
      end
      if debugprofilestop() > deadline then
        break
      end
    end
    done = position
    VS.Fire("SCAN_CHANGED")
    if position < #order then
      C_Timer.After(0, Step)
      return
    end
    Publish(scan)
    lastScan, finishing, previous = scan, nil, nil
    VS.dealsScannedAt = time()
    VS.dealsStoppedAt = nil
    local seconds = GetTime() - startedAt
    SetState(Scan.IDLE)
    VS.Print("scan done in %ds: %d items on sale, %d of them below vendor price.", seconds, #order, #VS.deals)
    VS.Fire("SCAN_DONE") -- Auctionator has new prices too
    if skipped > 0 then
      VS.Print("%d items never loaded their vendor price and were skipped.", skipped)
    end
  end
  Step()
end

-- Every page has arrived: rebuild from the complete results, load the missing vendor prices, check all.
local function ReadResults()
  local id = scanId
  ListenWhileScanning(false)
  local scan = NewScan()
  scan.deals = live and live.deals or {} -- keeps the deals shown so far, and their objects
  live = nil
  finishing = scan
  local results = C_AuctionHouse.GetBrowseResults()
  for _, result in ipairs(results) do
    AddResult(scan, result)
  end
  if #results > 0 then
    -- the next scan's progress estimate: it counts browse results as they arrive, not items
    VendorSniperDB.lastScanResults = #results
  end
  -- drop deals for items no longer in the results
  for itemID in pairs(scan.deals) do
    if not scan.items[itemID] then
      scan.deals[itemID] = nil
    end
  end
  -- everything needed is copied out; the auction house may close from here on
  SetState(Scan.LOADING)
  for _, itemID in ipairs(scan.order) do
    Remember(itemID) -- while it's still loaded: the batch below may push it out
  end
  loadBatch = ItemData.LoadMany(scan.order, LOAD_TIMEOUT, function()
    if id == scanId then
      Evaluate(id, scan)
    end
  end, Remember)
end

-- The scan's results, for other lists built from it (the Gear tab): the last complete scan, or the one
-- whose pages are arriving. { items = itemID -> { itemKey, price, onSale }, order, startedAt }, or nil.
function Scan.Current()
  return live or finishing or lastScan
end

-- Deal list maintenance (used by the buy flow) ---------------------------------------------------

function Scan.RemoveDeal(deal)
  removedAt[deal.itemID] = GetTime()
  -- out of the list, and (during a rescan, where the list is a merged copy) out of the running scan and the
  -- previous list too, so the next update doesn't bring it back
  for _, byItem in ipairs({ VS.dealsByItem or {}, previous or {}, live and live.deals or {} }) do
    if byItem[deal.itemID] == deal then
      byItem[deal.itemID] = nil
    end
  end
  for i, other in ipairs(VS.deals) do
    if other == deal then
      table.remove(VS.deals, i)
      VS.Fire("DEALS_CHANGED")
      return
    end
  end
end

-- Buy.lua looked up a material's cheapest price (nil: none on sale), so deals that counted on an estimate can be
-- bought, or turn out to be none. Returns once the list is up to date; what isn't in the list yet follows.
function Scan.MaterialChecked(itemID, price)
  lookedUp[itemID] = { price = price, at = GetTime() }
  local minProfit = math.max(1, VS.GetSetting("minItemProfit"))
  for gearID, deal in pairs(VS.dealsByItem or {}) do
    local uses = false
    for _, material in ipairs(deal.scan and deal.materials or {}) do
      uses = uses or material[1] == itemID
    end
    if uses and deal.scan.items[gearID] and CheckItem(deal.scan, gearID, minProfit)
      and deal.scan.deals[gearID] ~= deal then
      VS.dealsByItem[gearID] = nil
      if previous then
        previous[gearID] = nil
      end
    end
  end
  VS.deals = {}
  for _, deal in pairs(VS.dealsByItem or {}) do
    VS.deals[#VS.deals + 1] = deal
  end
  SortDeals(VS.deals)
  if live then
    RecheckGear(itemID)
  end
  VS.Fire("DEALS_CHANGED")
end

-- Stops a scan while its pages arrive (later steps take about a second and can't be stopped). The deals
-- found so far stay: a material is a single result, so a material price that arrived is final, and one
-- that didn't stays an estimate, looked up before buying. The Buy flow checks every deal live.
function Scan.Stop()
  if state ~= Scan.SCANNING then
    return false
  end
  local _, overall = Scan.GetProgress()
  local scan = live
  if driver == "auctionator" then
    -- Auctionator has no way to stop its scan. Without this flag it asks for no more pages: the one on its way
    -- ends it, and Auctionator saves the prices it received. Its own status ("43%") is cleared.
    local frame = AuctionatorScanFrame()
    if frame and frame.doingFullScan then
      frame.doingFullScan = false
      pcall(function()
        Auctionator.EventBus:Fire(frame, Auctionator.IncrementalScan.Events.ScanFailed)
      end)
    end
  end
  local before = previous
  Stop()
  if scan then
    previous = before -- the deals not reached yet stay (a rescan stopped partway)
    Publish(scan, nil, true)
    previous = nil
    lastScan = scan
  end
  VS.dealsScannedAt, VS.dealsStoppedAt = time(), overall
  VS.Print("scan stopped at %d%%: %d deal%s so far. Scan again for the rest.", overall * 100, #VS.deals,
    #VS.deals == 1 and "" or "s")
  VS.Fire("SCAN_CHANGED")
  return true
end

-- The Scan button and key binding: starts a scan, or stops the one whose pages are arriving.
function Scan.Toggle()
  if not Scan.Stop() then
    Scan.Start()
  end
end

-- The buy flow checked the item live: its price is newer than the scan's, so a recheck keeps it.
function Scan.UpdateDeal(deal)
  for _, scan in ipairs({ lastScan or {}, deal.scan or {} }) do
    local item = scan.items and scan.items[deal.itemID]
    if item and deal.price then
      item.price = deal.price
    end
  end
  SortDeals(VS.deals)
  VS.Fire("DEALS_CHANGED")
end

-- A new minimum profit, max risk or deal source applies to the list right away: every item
-- of the last scan is checked again. While a scan runs, its final pass uses the new setting anyway.
VS.On("SETTINGS_CHANGED", function(key, value)
  if key == "dealSort" then
    SortDeals(VS.deals)
    VS.Fire("DEALS_CHANGED", true) -- the buy flow starts over from the new top deal
    return
  end
  if key ~= "minItemProfit" and key ~= "dealSource" and key ~= "maxDisenchantRisk" then
    return
  end
  if state ~= Scan.IDLE then
    return
  end
  if not lastScan then
    if key == "dealSource" and value ~= "vendor" then
      VS.Print("disenchant values count from the next scan.")
    end
    return
  end
  local scan, before = lastScan, #VS.deals
  local minProfit = math.max(1, VS.GetSetting("minItemProfit"))
  -- items that never loaded during the scan can't be checked yet: load them, then check them again
  local unloaded = {}
  for _, itemID in ipairs(scan.order) do
    if not CheckItem(scan, itemID, minProfit) then
      unloaded[#unloaded + 1] = itemID
    end
  end
  Publish(scan, true) -- the buy flow starts over from the best deal
  local function Report()
    if #VS.deals ~= before then
      VS.Print("the list now has %d deal%s (was %d).", #VS.deals, #VS.deals == 1 and "" or "s", before)
    end
  end
  if #unloaded == 0 then
    Report()
    return
  end
  ItemData.LoadMany(unloaded, LOAD_TIMEOUT, function()
    if scan ~= lastScan then
      return -- a new scan replaced it
    end
    local current = math.max(1, VS.GetSetting("minItemProfit"))
    for _, itemID in ipairs(unloaded) do
      CheckItem(scan, itemID, current)
    end
    Publish(scan)
    Report()
  end, Remember)
end)

-- Events -----------------------------------------------------------------------------------------

events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:SetScript("OnEvent", function(_, event, ...)
  if event == "AUCTION_HOUSE_SHOW" then
    HookAuctionator()
    C_Timer.After(0, HookAuctionator) -- in case Auctionator creates its frame after us
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    if state ~= Scan.SCANNING or awaitingQuery then
      return -- not scanning, or the results of the search before the scan's (see the SendBrowseQuery hook)
    end
    lastPageAt = GetTime()
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
      local added = ...
      if type(added) == "table" then
        done = done + #added
        AddPage(added)
      end
    else
      -- the first page, or the whole list sent again: start the preview over, keeping the deal objects
      local results = C_AuctionHouse.GetBrowseResults()
      done = #results
      local deals = live.deals
      live = NewScan(true)
      live.deals = deals
      AddPage(results)
    end
    VS.Fire("SCAN_CHANGED")
    if HasFullResults() then
      ReadResults()
    elseif driver == "self" then
      RequestMore(scanId)
    end
  elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" or event == "AUCTION_HOUSE_SHOW_ERROR" then
    -- maybe the page request was dropped or failed: ask again shortly, unless a page arrives first
    local id, droppedAt = scanId, GetTime()
    local why = event == "AUCTION_HOUSE_SHOW_ERROR" and ("auction house error " .. tostring((...)))
      or "a message was dropped"
    VS.Debug("scan: %s", why)
    C_Timer.After(0.5, function()
      if lastPageAt < droppedAt then
        Nudge(id, why)
      end
    end)
  elseif event == "ITEM_DATA_LOAD_RESULT" then
    local itemID = ...
    if live and live.waiting[itemID] and live.items[itemID]
      and CheckItem(live, itemID, math.max(1, VS.GetSetting("minItemProfit"))) then
      live.waiting[itemID] = nil
      PublishSoon(scanId)
    end
  elseif event == "AUCTION_HOUSE_CLOSED" then
    if state == Scan.SCANNING then
      Stop("scan stopped: the auction house was closed before every page arrived. Scan again any time - there's"
        .. " no cooldown.")
    elseif state ~= Scan.IDLE then
      VS.Print("the auction house closed, but the results were already in - the deals will be ready next time you"
        .. " open it.")
    end
  end
end)
