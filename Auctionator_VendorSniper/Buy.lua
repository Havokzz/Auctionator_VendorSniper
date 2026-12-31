local _, VS = ...

-- Buying the current deal, one click per purchase.
--
-- Blizzard requires a real click (hardware event) for purchases, so PlaceBid, StartCommoditiesPurchase
-- and ConfirmCommoditiesPurchase are only ever called from Buy.Click, which the Buy button's OnClick
-- calls. Searches need no click and run on their own.
--
-- Flow for the current deal (the selected row, or the top one):
--   SEARCHING   live search for the item, to get real auctions and today's prices. A disenchant deal whose value is
--               an estimate (deal.unsure, see Scan.lua) has those materials looked up first, one by one; it's only
--               offered when it's still a deal at their real prices
--   READY       the next purchase is known; the button says what it buys
--     gear:        click -> PlaceBid(auctionID, buyout) -> PURCHASING
--     stackables:  click -> StartCommoditiesPurchase -> QUOTING -> server quotes a total ->
--                  CONFIRM (only if still below vendor value) -> click -> ConfirmCommoditiesPurchase
--   PURCHASING  waiting for the result; the item stays selected while more sell at the same price
-- Once it's sold out at that price (or nothing below vendor price is left, and the deal is removed), the
-- deal that takes its place in the list is selected and searched.
-- "Vendor price" here is the deal's value: what a vendor pays or what disenchanting is worth, as the deal
-- source setting says (see Disenchant.WorthOf).

VS.Buy = {}
local Buy = VS.Buy

local SEARCH_TIMEOUT = 5   -- seconds to wait for search results before sending the search again
local SEARCH_ATTEMPTS = 3  -- searches without an answer before the item counts as no longer on sale
local THROTTLE_WAIT = 2    -- seconds to wait for the server's throttle before searching anyway (not while scanning)
local QUOTE_TIMEOUT = 10
local PURCHASE_TIMEOUT = 8
local THROTTLE_RETRY = 0.25
local DROPPED_RETRY_SCANNING = 1.5 -- seconds before sending a dropped search again while a scan pages

Buy.IDLE, Buy.SEARCHING, Buy.READY = "idle", "searching", "ready"
Buy.QUOTING, Buy.CONFIRM, Buy.PURCHASING = "quoting", "confirm", "purchasing"

local state = Buy.IDLE
local target    -- the deal being worked on (an entry of the list being bought from)
local offer     -- { kind = "item", auctions = {...} } or { kind = "commodity", quantity, price, value }
local quote     -- total the server quoted for the commodity purchase
local pending   -- the item auction a PlaceBid is waiting on
local moneyBefore -- GetMoney() when the purchase was sent: money leaving is the surest sign it went through
local attempts = 0 -- searches sent for the current target without an answer
local throttledSince
local checking -- itemID of the disenchant material being looked up for the target, or nil
local token = 0 -- every state change invalidates the timers of the previous state
local active = false
local useBuyTab = false -- set once the game blocks our gear purchase: hand gear over to Blizzard's Buy tab
local skipped = {} -- itemID -> true, deals skipped this session
local unchecked = {} -- itemID -> true: no answer about its materials, so it's passed over while they're estimates
local picked = false -- the target is a row the player clicked (kept even when it isn't the best deal)
local gone = {}    -- auctionID -> true: the server said it's gone, though searches may still list it for a while
local sent = {}    -- item purchases sent and not confirmed yet (see RecordItem)

-- The list being bought from: Vendor Deals (VS.deals, the default) or another tab's list (the Gear tab's).
-- A list is { list() -> its deals in buying order, remove(deal), update(deal), minProfit() (optional), event
-- (fired when the list changes) }. A deal's value is the most it may cost per item, and its worth (when it
-- has one) what one is worth to us: for Vendor Deals both are its vendor (or disenchant) value; for gear
-- bought to wear, the most you'll pay above vendor price and the vendor price.
Buy.DEALS = {
  list = function() return VS.deals end,
  remove = function(deal) VS.Scan.RemoveDeal(deal) end,
  update = function(deal) VS.Scan.UpdateDeal(deal) end,
  event = "DEALS_CHANGED",
}
local source = Buy.DEALS

-- Least profit per item (worth minus what we pay for it).
local function MinProfit()
  if source.minProfit then
    return source.minProfit()
  end
  return math.max(1, VS.GetSetting("minItemProfit"))
end

local function WorthOf(deal)
  return deal.worth or deal.value
end

-- What we may spend now: our money, capped by the session limit.
local function Budget()
  local budget = GetMoney()
  local maxSpend = VS.GetSetting("maxSpend")
  if maxSpend > 0 then
    budget = math.min(budget, maxSpend - VS.session.spent)
  end
  return math.max(0, budget)
end

local function SetState(newState)
  if newState ~= state then
    VS.Debug("buy: %s -> %s%s", state, newState, target and (" (" .. (target.name or target.itemID) .. ")") or "")
  end
  state = newState
  token = token + 1
  VS.Fire("BUY_CHANGED")
end

-- Runs fn after `seconds` unless the state changed in the meantime.
local function After(seconds, fn)
  local current = token
  C_Timer.After(seconds, function()
    if current == token then
      fn()
    end
  end)
end

local function CancelQuote()
  if state == Buy.QUOTING or state == Buy.CONFIRM then
    C_AuctionHouse.CancelCommoditiesPurchase()
  end
end

-- Choosing the deal ------------------------------------------------------------------------------

local Search -- defined below

-- The first deal in the list (in its sort order, see Scan.SORTS) that isn't skipped.
-- itemID -> what we could spend when its auctions turned out too expensive. Such a deal is passed over
-- until there's more to spend, so the buy flow doesn't stall on a deal it can't afford.
local tooExpensive = {}

local function Eligible(deal, budget)
  return not skipped[deal.itemID] and not (deal.unsure and unchecked[deal.itemID]) and (deal.price or 0) <= budget
    and not (tooExpensive[deal.itemID] and budget <= tooExpensive[deal.itemID])
end

-- The first deal in the list that isn't skipped and that we can afford.
local function Best()
  local budget = Budget()
  for _, deal in ipairs(source.list()) do
    if Eligible(deal, budget) then
      return deal
    end
  end
end
Buy.Best = Best

-- Where a deal is in the list, or nil.
local function Position(deal)
  for i, other in ipairs(source.list()) do
    if other == deal then
      return i
    end
  end
end

-- Moves on to the first deal in the list (see Best).
local function Next()
  target, offer, quote, pending = nil, nil, nil, nil
  picked = false
  if not active then
    SetState(Buy.IDLE)
    return
  end
  target = Best()
  if not target then
    SetState(Buy.IDLE)
    return
  end
  attempts = 0
  Search()
end

-- Moves on to the deal at `position` in the list: when the current one sold out at its profit, or left
-- the list, this is the row that took its place (the list moved up, or the old deal sorted lower with what
-- it has left). Below it if that one can't be bought; the best deal if nothing below can. A row the
-- player clicked keeps counting as clicked, so the selection stays where they were working.
local function NextAt(position)
  if not position then
    Next()
    return
  end
  local keepPicked = picked
  target, offer, quote, pending = nil, nil, nil, nil
  if not active then
    SetState(Buy.IDLE)
    return
  end
  local budget, deals = Budget(), source.list()
  for i = position, #deals do
    if Eligible(deals[i], budget) then
      target = deals[i]
      break
    end
  end
  if not target then
    Next()
    return
  end
  picked = keepPicked
  attempts = 0
  Search()
end

-- Nothing (affordable and) profitable is left for the current deal, so it leaves the list. `reason` says
-- why; it's printed when the player clicked the row, so it never just vanishes from under the cursor.
-- Takes the deal being worked on off its list. The caller moves on itself (NextAt), so the list change this
-- fires mustn't move on too (see ListChanged).
local removing = false
local function RemoveTarget()
  removing = true
  source.remove(target)
  removing = false
end

local function DealGone(reason)
  reason = reason or "nothing below its value is left (someone else bought it, or it was relisted higher)"
  if picked then
    VS.Print("%s: %s - removed from the list.", target.link or target.name, reason)
  else
    VS.Debug("buy: removed %s: %s", target.name or target.itemID, reason)
  end
  local position = Position(target)
  RemoveTarget()
  NextAt(position)
end

-- Stops because of money, without dropping the deal.
local function OutOfBudget()
  if not picked then
    -- the buy flow chose it: pass it over for now and go on with deals we can afford
    VS.Debug("buy: can't afford %s, moving on", target.name or target.itemID)
    tooExpensive[target.itemID] = Budget()
    NextAt(Position(target))
    return
  end
  local maxSpend = VS.GetSetting("maxSpend")
  if maxSpend > 0 and VS.session.spent >= maxSpend then
    VS.Print("max spend for this session reached (%s). Change it with /vsnipe maxspend.", VS.FormatMoney(maxSpend))
  else
    VS.Print("not enough money for %s.", target.link or target.name)
  end
  offer = nil
  SetState(Buy.IDLE)
end

-- Searching --------------------------------------------------------------------------------------

-- No auctions came back. The scan's item key carries details like the item level; if searching with it
-- finds nothing, a plain key for the item ID is tried once.
local function NoResults()
  VS.Debug("buy: no results for %s", target.name or target.itemID)
  -- (not for a deal that's one version of an item, like the Gear tab's "of the Eagle" ones: a plain key finds
  -- any version)
  if not target.triedPlainKey and not target.exactKey then
    target.triedPlainKey = true
    local key = target.itemKey
    if key and ((key.itemLevel or 0) > 0 or (key.itemSuffix or 0) > 0) then
      target.searchKey = C_AuctionHouse.MakeItemKey(target.itemID)
      attempts = 0
      Search()
      return
    end
  end
  DealGone("it's no longer on the auction house")
end

-- A material of the current deal was looked up: its cheapest price, or nil when none is on sale. The scan values
-- its deals again with that; when this one is still a deal, the next material or the item itself is searched.
local function MaterialFound(price)
  VS.Debug("buy: material %d costs %s", checking, price and VS.FormatMoney(price) or "nothing (none on sale)")
  local position = Position(target)
  local itemID = checking
  checking, attempts = nil, 0
  removing = true -- the list changes; what to do about it is decided here (see ListChanged)
  VS.Scan.MaterialChecked(itemID, price)
  removing = false
  if not Position(target) then
    if picked then
      VS.Print("%s: disenchanting it isn't worth it at its materials' current prices - removed from the list.",
        target.link or target.name)
      NextAt(position)
    else
      Next()
    end
  elseif not picked and Best() ~= target then
    Next() -- another deal is better at today's prices
  else
    Search()
  end
end

-- No answer about a material: the deal can't be trusted, so it's passed over (clicking its row tries again).
local function MaterialUnknown()
  if picked then
    VS.Print("%s: couldn't check its materials' prices. Click it to try again.", target.link or target.name)
  end
  local position = Position(target)
  checking = nil
  unchecked[target.itemID] = true
  NextAt(position)
end

-- The search went unanswered: send it again a few times before giving up on the item.
local function SearchTimedOut()
  if attempts < SEARCH_ATTEMPTS then
    VS.Debug("buy: no answer to search %d, sending it again", attempts)
    Search()
  elseif checking then
    MaterialUnknown()
  else
    NoResults()
  end
end

function Search()
  if not target then
    SetState(Buy.IDLE)
    return
  end
  if state ~= Buy.SEARCHING then
    throttledSince = nil
  end
  SetState(Buy.SEARCHING)
  -- While a scan pages through the results, the server's throttle is busy almost all the time: each page
  -- is requested the moment the previous one arrives, so polling for "ready" loses that race for seconds.
  -- The client queues a message sent while throttled and sends it after the current page, so search now.
  -- (A dropped message is sent again, see AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED.)
  if not C_AuctionHouse.IsThrottledMessageSystemReady() and not VS.Scan.IsReceiving() then
    throttledSince = throttledSince or GetTime()
    if GetTime() - throttledSince < THROTTLE_WAIT then
      After(THROTTLE_RETRY, Search)
      return
    end
    VS.Debug("buy: still throttled after %ds, searching anyway", THROTTLE_WAIT)
  end
  throttledSince = nil
  attempts = attempts + 1
  checking = target.unsure and target.unsure[1] or nil
  if checking then
    VS.Debug("buy: search %d for material %d of %s", attempts, checking, target.name or target.itemID)
    C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(checking), {}, true)
    After(SEARCH_TIMEOUT, SearchTimedOut)
    return
  end
  target.searchKey = target.searchKey or target.itemKey or C_AuctionHouse.MakeItemKey(target.itemID)
  local sorts = {}
  if not target.stackable then
    sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }
  end
  local key = target.searchKey
  VS.Debug("buy: search %d for item %d (level %s, suffix %s, %s)", attempts, key.itemID, tostring(key.itemLevel),
    tostring(key.itemSuffix), target.stackable and "stackable" or "gear")
  -- separateOwnerItems: our own auctions come back as rows of their own, so they can be left out
  C_AuctionHouse.SendSearchQuery(key, sorts, true)
  After(SEARCH_TIMEOUT, SearchTimedOut)
end

-- Shows the live cheapest price in the list.
-- Shows what a live check found: the cheapest price (and so the profit per item), and how many units one
-- click buys with their total profit (nil = not known until the item is checked again).
local function UpdateTarget(price, units, totalProfit)
  if price then
    target.price, target.profit = price, WorthOf(target) - price
    if target.outcomes then
      target.risk = VS.Disenchant.LossChance(target.outcomes, price)
    end
  end
  target.buyUnits, target.totalProfit = units, totalProfit
  source.update(target)
end

-- Units and total profit of the item auctions still on offer.
local function ItemTotals(auctions)
  local units, total = 0, 0
  for _, auction in ipairs(auctions) do
    units = units + auction.quantity
    total = total + auction.profit
  end
  return units, total
end

local function ReadCommodities()
  attempts = 0
  local itemID, worth = target.itemID, target.value
  local budget, minProfit = Budget(), MinProfit()
  local quantity, cost, budgetLimited = 0, 0, false
  local first = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, 1)
  local cheapest = first and not first.containsOwnerItem and first.unitPrice or nil
  for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
    -- sorted by unit price; the server always sells the cheapest units first, so stop at the first
    -- row that isn't cheap enough or is our own
    if not result or worth - result.unitPrice < minProfit or result.containsOwnerItem then
      break
    end
    local affordable = math.min(result.quantity, math.floor((budget - cost) / result.unitPrice))
    if affordable < result.quantity then
      budgetLimited = true
    end
    if affordable <= 0 then
      break
    end
    quantity = quantity + affordable
    cost = cost + affordable * result.unitPrice
    if budgetLimited then
      break
    end
  end
  local value = quantity * worth
  VS.Debug("buy: %d units below vendor price for %s%s", quantity, VS.FormatMoney(cost),
    budgetLimited and " (limited by money)" or "")
  if quantity == 0 then
    if budgetLimited then
      UpdateTarget(cheapest)
      OutOfBudget()
    elseif first and first.containsOwnerItem then
      DealGone("the cheapest units are your own auctions")
    else
      DealGone()
    end
    return
  end
  offer = { kind = "commodity", quantity = quantity, price = cost, value = value }
  UpdateTarget(cheapest, quantity, value - cost)
  -- the list showed an older price (e.g. before we bought its cheapest units): if another deal is better
  -- now, check that one instead
  if not picked and Best() ~= target then
    Next()
    return
  end
  SetState(Buy.READY)
end

local function ShowItemOffer()
  local cheapest
  for _, auction in ipairs(offer.auctions) do
    local unitPrice = math.floor(auction.price / auction.quantity)
    cheapest = math.min(cheapest or unitPrice, unitPrice)
  end
  UpdateTarget(cheapest, ItemTotals(offer.auctions))
  if not picked and Best() ~= target then
    Next() -- another deal is better at today's prices
    return
  end
  SetState(Buy.READY)
end

local function ReadItems(itemKey)
  attempts = 0
  local count = C_AuctionHouse.GetNumItemSearchResults(itemKey)
  local budget, minProfit = Budget(), MinProfit()
  local auctions, budgetLimited = {}, false
  local bidOnly, own = 0, 0 -- auctions below its value that can't be bought outright: bid only, or our own
  local risky = 0 -- auctions below its value whose price is above the "Max disenchant risk" option
  for index = 1, count do
    local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
    local cheap = result and (result.buyoutAmount or result.bidAmount or math.huge) <= target.value
    if cheap and result.containsOwnerItem then
      own = own + 1
    elseif cheap and not (result.buyoutAmount and result.buyoutAmount > 0) then
      bidOnly = bidOnly + 1 -- the scan's cheapest price can be a bid
    end
    if result and result.auctionID and not gone[result.auctionID]
      and not (sent[result.auctionID] and not sent[result.auctionID].unanswered)
      and result.buyoutAmount and result.buyoutAmount > 0
      and not result.containsOwnerItem then
      -- worth per item: the deal's value from the scan. Its disenchant value is priced from the scan's own
      -- results; Auctionator's saved prices can be older than that while a scan is being saved.
      local worth, via, limit = WorthOf(target), target.via, target.value
      local _, maxStack = VS.ItemData.GetSellInfo(result.itemLink or target.itemID)
      -- one auction can't hold more than a stack: a bigger quantity counts identical auctions grouped in one
      -- row, and buying (PlaceBid) gets one of them
      local quantity = math.min(result.quantity or 1, maxStack or 1)
      local value = worth * quantity
      -- disenchant deals: the chance this auction loses money, at its own price per item
      local unitPrice = result.buyoutAmount / quantity
      local risk = target.outcomes and VS.Disenchant.LossChance(target.outcomes, unitPrice) or nil
      local cheapEnough = limit * quantity - result.buyoutAmount >= minProfit * quantity
      if risk and cheapEnough and VS.Disenchant.TooRisky(target.outcomes, unitPrice) then
        risky = risky + 1
      elseif cheapEnough then
        if result.buyoutAmount > budget then
          budgetLimited = true
        else
          auctions[#auctions + 1] = {
            auctionID = result.auctionID,
            price = result.buyoutAmount,
            quantity = quantity,
            value = value,
            profit = value - result.buyoutAmount,
            via = via,
            risk = risk,
            link = result.itemLink,
          }
        end
      end
    end
  end
  VS.Debug("buy: %d auctions found, %d below vendor price, %d bid only, %d own, %d too risky%s", count, #auctions,
    bidOnly, own, risky, budgetLimited and ", some too expensive" or "")
  if #auctions == 0 then
    if budgetLimited then
      OutOfBudget()
    elseif bidOnly > 0 then
      DealGone(("the auction%s below its value %s no buyout, only a bid (bid in Blizzard's Buy tab)"):format(
        bidOnly == 1 and "" or "s", bidOnly == 1 and "has" or "have"))
    elseif own > 0 then
      DealGone("the auctions below its value are your own")
    elseif risky > 0 then
      DealGone(("the auction%s left %s above your max disenchant risk (%d%%)"):format(risky == 1 and "" or "s",
        risky == 1 and "is" or "are", VS.GetSetting("maxDisenchantRisk")))
    else
      DealGone()
    end
    return
  end
  table.sort(auctions, function(a, b) return a.profit > b.profit end) -- the cheapest per item first
  offer = { kind = "item", auctions = auctions }
  ShowItemOffer()
end

-- Purchases --------------------------------------------------------------------------------------

local SETTLE_SECONDS = 0.8 -- after a purchase, the gold has left the bags by then

local function Record(itemID, link, price, quantity, worth, ordered, via)
  local value = worth * quantity
  local session = VS.session
  session.spent = session.spent + price
  session.vendorValue = session.vendorValue + value
  session.purchases = session.purchases + 1
  if via == "gear" then
    VS.Print("bought %s for %s (a vendor pays %s back).", link, VS.FormatMoney(price), VS.FormatMoney(value))
  else
    VS.Print("bought %dx %s for %s (%s value %s, profit %s)%s.", quantity, link, VS.FormatMoney(price),
      via == "disenchant" and "disenchant" or "vendor", VS.FormatMoney(value), VS.FormatMoney(value - price),
      ordered and ordered ~= quantity and (" - %d were ordered"):format(ordered) or "")
  end
  VS.Fire("SESSION_CHANGED")
  VS.Fire("PURCHASED", itemID, quantity, via, price, value, link)
end

-- Records a purchase from the gold that actually left the bags, not from what was ordered: the server may
-- sell fewer units than asked for. `expected` = { itemID, link, price, quantity, worth (per item), via,
-- commodity, money }.
local function RecordPurchase(expected)
  C_Timer.After(SETTLE_SECONDS, function()
    local paid = expected.money - GetMoney()
    local price, quantity = expected.price, expected.quantity
    if paid > 0 then
      if expected.commodity then
        local unitPrice = expected.price / expected.quantity
        quantity = math.max(1, math.min(expected.quantity, math.floor(paid / unitPrice + 0.5)))
        price = paid
      elseif paid >= expected.price * 0.5 and paid <= expected.price * 1.5 then
        price = paid
      end
    end
    VS.Debug("purchase settled: paid %s, expected %s for %d", VS.FormatMoney(math.max(0, paid)),
      VS.FormatMoney(expected.price), expected.quantity)
    Record(expected.itemID, expected.link, price, quantity, expected.worth,
      expected.commodity and expected.quantity or nil, expected.via)
  end)
end

-- Item purchases sent but not confirmed yet: auctionID -> { itemID, link, price, quantity, worth, via }.
-- A purchase can be confirmed seconds after an error that turned out to be about something else (Forever
-- sends DatabaseError while a scan is paging, then completes the purchase), or after we stopped waiting
-- for it, so each one is recorded whenever its confirmation arrives. (`sent` is declared at the top.)

-- Records a confirmed item purchase. False if it was already recorded (or isn't ours).
local function RecordItem(auctionID)
  local purchase = sent[auctionID]
  if not purchase then
    return false
  end
  sent[auctionID] = nil
  gone[auctionID] = true -- searches can list it for a while yet
  Record(purchase.itemID, purchase.link, purchase.price, purchase.quantity, purchase.worth, nil, purchase.via)
  return true
end

local function SentCount()
  local count = 0
  for _, purchase in pairs(sent) do
    if not purchase.unanswered then
      count = count + 1
    end
  end
  return count
end

local function WaitForPurchase(link)
  SetState(Buy.PURCHASING)
  After(PURCHASE_TIMEOUT, function()
    VS.Print("no answer to the purchase of %s after %d seconds - checking the auctions again.",
      link or target.link or target.name, PURCHASE_TIMEOUT)
    -- Usually it didn't happen (the auction is still listed), so it may be offered again. It's still
    -- recorded if a confirmation does arrive.
    if pending and sent[pending.auctionID] then
      sent[pending.auctionID].unanswered = true
    end
    pending = nil
    Search()
  end)
end

-- Opens Blizzard's own Buy tab on the item, where its Buyout button does the purchase.
local function OpenInBuyTab(deal)
  local ok, err = pcall(function()
    local buyTab = AuctionHouseFrame.BuyTab or AuctionHouseFrameBuyTab
    if buyTab then
      buyTab:Click()
    end
    AuctionHouseFrame:SelectBrowseResult({ itemKey = deal.itemKey or C_AuctionHouse.MakeItemKey(deal.itemID),
      minPrice = deal.price or 0 })
  end)
  if not ok then
    VS.Print("couldn't open the Buy tab: %s", tostring(err))
  end
end

-- Called by the Buy button's OnClick. Never call this from anything that isn't a click.
-- The purchase call comes first, before any of our own bookkeeping or interface updates, the same way
-- Auctionator's buy buttons do it (Forever blocked our PlaceBid when it came after them).
function Buy.Click()
  if state == Buy.READY and offer and offer.kind == "item" and useBuyTab then
    OpenInBuyTab(target)
  elseif state == Buy.READY and offer and offer.kind == "item" then
    local auction = offer.auctions[1]
    if auction.price > Budget() then
      OutOfBudget()
      return
    end
    local money = GetMoney()
    C_AuctionHouse.PlaceBid(auction.auctionID, auction.price) -- PlaceBid with the buyout price buys it outright
    pending, moneyBefore = auction, money
    sent[auction.auctionID] = { itemID = target.itemID, link = auction.link or target.link or target.name,
      price = auction.price, quantity = auction.quantity, worth = math.floor(auction.value / auction.quantity),
      via = auction.via }
    VS.Debug("buy: PlaceBid(auction %s, %s)", tostring(auction.auctionID), VS.FormatMoney(auction.price))
    WaitForPurchase(auction.link)
  elseif state == Buy.READY and offer and offer.kind == "commodity" then
    if offer.price > Budget() then
      OutOfBudget()
      return
    end
    C_AuctionHouse.StartCommoditiesPurchase(target.itemID, offer.quantity)
    quote = nil
    VS.Debug("buy: StartCommoditiesPurchase(%d, %d)", target.itemID, offer.quantity)
    SetState(Buy.QUOTING)
    After(QUOTE_TIMEOUT, function()
      CancelQuote()
      Search()
    end)
  elseif state == Buy.CONFIRM and offer and quote then
    local money = GetMoney()
    C_AuctionHouse.ConfirmCommoditiesPurchase(target.itemID, offer.quantity)
    moneyBefore = money
    VS.Debug("buy: ConfirmCommoditiesPurchase(%d, %d)", target.itemID, offer.quantity)
    WaitForPurchase()
  elseif state == Buy.IDLE then
    Next()
  end
end

-- Skips the current deal for the rest of the session.
function Buy.Skip()
  if not target then
    return
  end
  CancelQuote()
  skipped[target.itemID] = true
  Next()
end

-- Works on a specific deal (a clicked row).
function Buy.Select(deal)
  CancelQuote()
  skipped[deal.itemID], unchecked[deal.itemID] = nil, nil
  target, offer, quote, pending = deal, nil, nil, nil
  picked = true
  attempts, throttledSince = 0, nil -- searches sent for the previous deal don't count against this one
  if active then
    Search()
  else
    SetState(Buy.IDLE)
  end
end

-- The deals tab tells us when it is visible; searches only run while it is.
function Buy.SetActive(isActive)
  if active == isActive then
    return
  end
  active = isActive
  if active then
    if state == Buy.IDLE then
      if target then
        Search()
      else
        Next()
      end
    end
  else
    CancelQuote()
    target, offer, quote, pending = nil, nil, nil, nil
    SetState(Buy.IDLE)
  end
end

function Buy.GetState()
  return state, target, offer, quote
end

-- A tab shown: buy from its list from now on (Buy.DEALS, or the tab's own). Whatever was under way for the
-- other list is dropped.
function Buy.UseList(list)
  if list == source then
    return
  end
  CancelQuote()
  source = list
  target, offer, quote, pending = nil, nil, nil, nil
  picked = false
  SetState(Buy.IDLE)
  if active then
    Next()
  end
end

-- A tab hidden: stops buying, unless another tab already took over (tabs are shown and hidden in any order).
function Buy.Release(list)
  if list == source then
    Buy.SetActive(false)
  end
end

function Buy.CurrentList()
  return source
end

-- True once gear purchases go through Blizzard's Buy tab (the game blocked ours).
function Buy.UsesBuyTab()
  return useBuyTab
end

function Buy.IsSkipped(itemID)
  return skipped[itemID] == true
end

-- Events -----------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
for _, event in ipairs({
  "COMMODITY_SEARCH_RESULTS_UPDATED",
  "ITEM_SEARCH_RESULTS_UPDATED",
  "COMMODITY_PRICE_UPDATED",
  "COMMODITY_PRICE_UNAVAILABLE",
  "COMMODITY_PURCHASE_SUCCEEDED",
  "COMMODITY_PURCHASE_FAILED",
  "AUCTION_HOUSE_PURCHASE_COMPLETED",
  "AUCTION_HOUSE_SHOW_ERROR",
  "UI_ERROR_MESSAGE",
  "AUCTION_HOUSE_CLOSED",
  "PLAYER_MONEY",
  "ADDON_ACTION_BLOCKED",
  "ADDON_ACTION_FORBIDDEN",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
}) do
  VS.SafeRegister(events, event)
end

-- Auction house errors (Enum.AuctionHouseError). Only these mean the purchase failed; others, like
-- DatabaseError (10) while a scan pages, came right before purchases that completed.
local AuctionError = Enum and Enum.AuctionHouseError or {}
local NOT_ENOUGH_MONEY = AuctionError.NotEnoughMoney or 0
local SOLD_ERRORS = {} -- the auction is gone or can't be bought by us
for _, name in ipairs({ "ItemNotFound", "ItemNotAvailable", "HigherBid", "BidOwn", "DoubleBid" }) do
  if AuctionError[name] then
    SOLD_ERRORS[AuctionError[name]] = true
  end
end
local ERROR_NAMES = {}
for name, code in pairs(AuctionError) do
  ERROR_NAMES[code] = name
end

-- The purchase went through: count it and move on to the next auction or search again.
-- After a purchase the item stays selected while more are on sale at the same price. Once it's sold out at
-- that price, the deal that takes its place in the list is selected (see NextAt).
local function RemoveOffered(auctionID)
  for i, auction in ipairs(offer.auctions) do
    if auction.auctionID == auctionID then
      table.remove(offer.auctions, i)
      return
    end
  end
end

local function ItemBought()
  local position = Position(target)
  local boughtAt = math.floor(pending.price / pending.quantity)
  RecordItem(pending.auctionID)
  RemoveOffered(pending.auctionID)
  pending = nil
  local cheapest
  for _, auction in ipairs(offer.auctions) do
    cheapest = math.min(cheapest or auction.price, math.floor(auction.price / auction.quantity))
  end
  if cheapest and cheapest <= boughtAt then
    ShowItemOffer() -- more at the same price: the same profit, so it stays selected and in its place
    return
  end
  -- Sold out at this profit. Its row shows what's left (sorting lower) or leaves the list, and the deal
  -- that takes its place is selected.
  if cheapest then
    local units, total = ItemTotals(offer.auctions)
    UpdateTarget(cheapest, units, total)
  else
    RemoveTarget() -- every auction below its value was bought
  end
  NextAt(position)
end

-- Every unit below its value was bought in one go, so the deal leaves the list and the one that takes its
-- place is selected. Units listed later show up in the next scan.
local function CommodityBought()
  RecordPurchase({ itemID = target.itemID, link = target.link or target.name, price = quote or offer.price,
    quantity = offer.quantity, worth = WorthOf(target), via = target.via, commodity = true, money = moneyBefore })
  local position = Position(target)
  RemoveTarget()
  NextAt(position)
end

events:SetScript("OnEvent", function(_, event, ...)
  if event ~= "PLAYER_MONEY" and event ~= "UI_ERROR_MESSAGE" then
    VS.Debug("event %s %s", event, tostring((...)))
  end
  if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
    local addon, func = ...
    -- only purchase calls are ours to handle here (selling to vendors has its own handler)
    if addon ~= VS.name or not tostring(func):find("Bid") and not tostring(func):find("Commodit") then
      return
    end
    if not active then
      return -- not Vendor Deals' purchase (Mat Sniper's, see Shop.lua)
    end
    VS.Print("the game blocked %s, so this purchase didn't happen.", tostring(func))
    if target and offer and offer.kind == "item" then
      useBuyTab = true
      VS.Print("from now on the Buy button opens gear in Blizzard's Buy tab - click Buyout there, then come back.")
      OpenInBuyTab(target)
    end
    if pending then
      sent[pending.auctionID] = nil
    end
    pending = nil
    if target then
      Search()
    end
    return
  end
  if event == "AUCTION_HOUSE_CLOSED" then
    Buy.SetActive(false)
    return
  end
  if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
    -- the client's queue was full and dropped a message, maybe our search: send it again shortly. It
    -- doesn't count as an unanswered search.
    -- While a scan pages, wait longer: resending every quarter second kept the queue full, which can drop
    -- the scan's own page requests.
    if state == Buy.SEARCHING then
      attempts = math.max(0, attempts - 1)
      After(VS.Scan.IsReceiving() and DROPPED_RETRY_SCANNING or THROTTLE_RETRY, Search)
    end
    return
  end
  if event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
    local auctionID = ...
    if state == Buy.PURCHASING and pending and pending.auctionID == auctionID then
      ItemBought()
    elseif RecordItem(auctionID) and state == Buy.READY and offer and offer.kind == "item" then
      -- a purchase confirmed after we stopped waiting for it: don't offer that auction again
      RemoveOffered(auctionID)
      if #offer.auctions > 0 then
        ShowItemOffer()
      else
        Search()
      end
    end
    return
  end
  if not target then
    return
  end

  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    local itemID = ...
    if state == Buy.SEARCHING and checking and itemID == checking then
      if C_AuctionHouse.GetNumCommoditySearchResults(itemID) > 0 then
        MaterialFound(C_AuctionHouse.GetCommoditySearchResultInfo(itemID, 1).unitPrice)
      elseif C_AuctionHouse.HasFullCommoditySearchResults
        and C_AuctionHouse.HasFullCommoditySearchResults(itemID) then
        MaterialFound(nil)
      end
      return
    end
    if state ~= Buy.SEARCHING or checking or itemID ~= target.itemID then
      return
    end
    -- the event also fires while a search restarts with no rows yet; wait for the real ones
    if C_AuctionHouse.GetNumCommoditySearchResults(itemID) == 0 then
      if C_AuctionHouse.HasFullCommoditySearchResults and C_AuctionHouse.HasFullCommoditySearchResults(itemID) then
        DealGone()
      end
      return
    end
    target.stackable = true
    ReadCommodities()

  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    local itemKey = ...
    if state ~= Buy.SEARCHING or checking or not itemKey or itemKey.itemID ~= target.itemID then
      return
    end
    if C_AuctionHouse.GetNumItemSearchResults(itemKey) == 0 then
      if C_AuctionHouse.HasFullItemSearchResults and C_AuctionHouse.HasFullItemSearchResults(itemKey) then
        NoResults()
      end
      return
    end
    target.stackable = false
    ReadItems(itemKey)

  elseif event == "COMMODITY_PRICE_UPDATED" then
    if state ~= Buy.QUOTING then
      return
    end
    local _, totalPrice = ...
    if totalPrice and totalPrice <= offer.value - MinProfit() * offer.quantity and totalPrice <= Budget() then
      quote = totalPrice
      offer.price = totalPrice
      SetState(Buy.CONFIRM)
    else
      VS.Print("%s: the price went up to %s, no longer profitable - skipped this purchase.",
        target.link or target.name, VS.FormatMoney(totalPrice or 0))
      CancelQuote()
      Search()
    end

  elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
    if state == Buy.QUOTING then
      CancelQuote()
      Search()
    end

  elseif event == "PLAYER_MONEY" then
    -- the surest sign a purchase went through, whatever the auction house's own events are called
    if state == Buy.PURCHASING and moneyBefore then
      local paid = moneyBefore - GetMoney()
      VS.Debug("money changed by %s while buying", VS.FormatMoney(math.abs(paid)))
      -- only when this is the one item purchase waiting: an earlier one may be what was just paid for
      if offer and offer.kind == "item" and pending and paid >= pending.price and SentCount() == 1 then
        ItemBought()
      elseif offer and offer.kind == "commodity" and paid > 0 and paid >= (quote or offer.price) * 0.5 then
        CommodityBought()
      end
    end

  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    if state == Buy.PURCHASING and offer and offer.kind == "commodity" then
      CommodityBought()
    end

  elseif event == "COMMODITY_PURCHASE_FAILED" then
    if state == Buy.PURCHASING then
      VS.Print("purchase of %s failed.", target.link or target.name)
      Search()
    end

  elseif event == "AUCTION_HOUSE_SHOW_ERROR" or event == "UI_ERROR_MESSAGE" then
    if state ~= Buy.PURCHASING then
      return
    end
    local code = event == "AUCTION_HOUSE_SHOW_ERROR" and (...) or nil
    local message = event == "UI_ERROR_MESSAGE" and select(2, ...) or nil
    VS.Debug("error while buying: %s", tostring(message or ERROR_NAMES[code] or code))
    -- commodities: COMMODITY_PURCHASE_FAILED or the timeout decide
    if not (offer and offer.kind == "item" and pending) then
      return
    end
    if code == NOT_ENOUGH_MONEY then
      sent[pending.auctionID], pending = nil, nil
      OutOfBudget()
    elseif code and SOLD_ERRORS[code] then
      -- someone bought it first. Don't offer it again. When others are left, search the item again: if one
      -- auction was bought, others from the same search often were too (an item with many cheap auctions), and
      -- offering them one by one would cost a press each. The new search offers only what's still listed; with
      -- nothing left, the item leaves the list.
      gone[pending.auctionID], sent[pending.auctionID] = true, nil
      RemoveOffered(pending.auctionID)
      pending = nil
      if #offer.auctions > 0 then
        VS.Print("%s is no longer for sale - checking what's left.", target.link or target.name)
        offer = nil
        attempts = 0
        Search()
      else
        VS.Print("%s is no longer for sale.", target.link or target.name)
        DealGone("someone else bought it first")
      end
    end
    -- Any other error (DatabaseError, IsBusy...) isn't taken as a failure: on Forever the purchase usually
    -- completes a few seconds later. AUCTION_HOUSE_PURCHASE_COMPLETED or the purchase timeout moves on.
  end
end)

-- A new scan replaced the list: start over from its top deal, unless a purchase is under way.
-- Otherwise, start as soon as deals arrive, even while the scan is still receiving pages: the best deal so
-- far is checked, and after every purchase the best one at that moment is picked.
local function ListChanged(event, replaced)
  if not active or event ~= source.event then
    return
  end
  local between = state == Buy.IDLE or state == Buy.SEARCHING or state == Buy.READY -- no purchase under way
  if replaced and between then
    Next()
  elseif between and target and not removing and not tContains(source.list(), target) then
    Next() -- the deal being worked on left the list (a rescan didn't find it again): on to the next
  elseif state == Buy.IDLE and not target and #source.list() > 0 then
    Next()
  end
end
VS.On("DEALS_CHANGED", function(replaced) ListChanged("DEALS_CHANGED", replaced) end)
VS.On("GEAR_CHANGED", function(replaced) ListChanged("GEAR_CHANGED", replaced) end)

VS.On("SCAN_CHANGED", function()
  if active and state == Buy.IDLE and not target and #source.list() > 0 then
    Next()
  end
end)
