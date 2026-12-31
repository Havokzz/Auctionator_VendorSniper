local _, VS = ...

-- Buying a recipe's missing materials (the Crafting tab's Buy missing button), one material at a time.
--
-- Blizzard requires a real click (or key press) for every purchase, so StartCommoditiesPurchase and
-- ConfirmCommoditiesPurchase are only called from CraftBuy.Click. Searches need no click and run on their own.
--
-- For each material in turn:
--   SEARCHING   live search, to see what the cheapest units cost now. When Auctionator's price isn't from today, a
--               browse search for the material goes first: Auctionator saves the prices that finds
--   READY       click: StartCommoditiesPurchase for every missing unit -> QUOTING
--   QUOTING     the server quotes the total -> CONFIRM (cancelled if it's over the price limit)
--   CONFIRM     click: ConfirmCommoditiesPurchase -> PURCHASING -> the next material, once the gold has left
-- A material is skipped (and said why) when nobody sells it, it isn't sold by the unit (gear-like items),
-- or every unit costs more than its limit: today's price plus OVERPAY, so a lone overpriced listing isn't
-- bought. Without a price from today, the cheapest on sale counts. The limit stays the same for the whole run.
-- Only runs while Mat Sniper and the Vendor Deals buyer aren't buying.

VS.CraftBuy = {}
local CraftBuy = VS.CraftBuy

CraftBuy.IDLE, CraftBuy.SEARCHING, CraftBuy.READY = "idle", "searching", "ready"
CraftBuy.QUOTING, CraftBuy.CONFIRM, CraftBuy.PURCHASING = "quoting", "confirm", "purchasing"

local OVERPAY = 0.2        -- the most above Auctionator's price a unit may cost
local SEARCH_TIMEOUT = 5   -- seconds before a search without an answer is sent again
local SEARCH_ATTEMPTS = 3
local QUOTE_TIMEOUT = 10
local PURCHASE_TIMEOUT = 30 -- a purchase without an answer: nothing else is bought until then, so never twice
local SAVE_SECONDS = 0.5   -- for Auctionator to save the prices a browse search found
local GOLD_TIMEOUT = 5     -- seconds for the gold to leave after the game says it was bought
local THROTTLE_RETRY = 0.25

local state = CraftBuy.IDLE
local queue = {}  -- { itemID, quantity (still to buy), name } in buying order
local index = 0   -- the material being bought
local offer       -- { quantity, cost } for the current material
local quote       -- the server's total for it
local moneyBefore -- GetMoney() when the purchase was confirmed: the gold leaving is what proves it
local attempts = 0
local browsing = false -- waiting for the browse search that refreshes the material's price
local browsed = {} -- itemID -> true: refreshed in this run
local trouble     -- why the last try failed, for when they've all been used up
local token = 0   -- every state change invalidates the timers of the previous state
local skipped = {} -- { itemID, name, why, unclear } of this run, for the summary
local coming = {}  -- itemID -> { left, seen }: bought in a run that didn't get everything, and not in the bags yet

local function Current()
  return queue[index]
end

local function SetState(newState)
  state = newState
  token = token + 1
  VS.Fire("CRAFT_BUY_CHANGED")
end

local function After(seconds, fn)
  local current = token
  C_Timer.After(seconds, function()
    if current == token then
      fn()
    end
  end)
end

local function NameOf(entry)
  return C_Item.GetItemInfo(entry.itemID) or entry.name or ("item " .. entry.itemID)
end

-- Auctionator's price for an item, only when it's from today.
local function PriceToday(itemID)
  return VS.Prices.AgeDays(itemID) == 0 and VS.Prices.Auction(itemID) or nil
end

-- Whether another buyer is in the middle of a purchase (they'd take each other's quotes).
local function OthersBusy()
  if VS.Shop and VS.Shop.IsSniping and VS.Shop.IsSniping() then
    return "Mat Sniper is sniping: stop it first"
  end
  local buying = VS.Buy and VS.Buy.GetState and VS.Buy.GetState()
  if buying == "quoting" or buying == "confirm" or buying == "purchasing" then
    return "the Vendor Deals buyer is in the middle of a purchase"
  end
end

local Search -- defined below

-- How many of an item were bought here and are still in the mail, as far as the bags tell. Only after a run that
-- didn't get everything, so trying again doesn't buy the rest twice.
function CraftBuy.Coming(itemID)
  local item = coming[itemID]
  if not item then
    return 0
  end
  local count = C_Item.GetItemCount(itemID, true) or 0
  item.left, item.seen = item.left - math.max(0, count - item.seen), count
  if item.left <= 0 then
    coming[itemID] = nil
    return 0
  end
  return item.left
end

local function Finish()
  SetState(CraftBuy.IDLE)
  local bought = 0
  for _, entry in ipairs(queue) do
    if entry.quantity <= 0 then
      bought = bought + 1
    end
  end
  if #skipped > 0 then
    local parts = {}
    for _, skip in ipairs(skipped) do
      parts[#parts + 1] = ("%s (%s)"):format(skip.name, skip.why)
    end
    VS.Print("materials: %d bought; not bought: %s.", bought, table.concat(parts, ", "))
  elseif bought > 0 then
    VS.Print("all %d missing materials bought.", bought)
  end
  queue, index, offer = {}, 0, nil
  if #skipped == 0 then
    coming = {}
  end
  -- the run went through every material (not stopped), with the ones it didn't get. When it got them all, the
  -- Crafting tab sets its crafts to 0, so another click on Buy missing can't start a new round by accident.
  VS.Fire("CRAFT_BUY_DONE", skipped)
end

local function NextMaterial()
  offer, quote, attempts, trouble = nil, nil, 0, nil
  index = index + 1
  while Current() and Current().quantity <= 0 do
    index = index + 1
  end
  if not Current() then
    Finish()
    return
  end
  Search()
end

-- unclear: it may have been bought after all, so it mustn't be bought again without a look in the mailbox.
local function Skip(why, unclear)
  skipped[#skipped + 1] = { itemID = Current().itemID, name = NameOf(Current()), why = why, unclear = unclear }
  NextMaterial()
end

function Search()
  local entry = Current()
  if not entry then
    return
  end
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    CraftBuy.Stop()
    return
  end
  if VS.Scan.IsReceiving() then
    After(1, Search) -- a search now would break the scan
    return
  end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    After(THROTTLE_RETRY, Search)
    return
  end
  local name = C_Item.GetItemInfo(entry.itemID)
  if name and not browsed[entry.itemID] and not PriceToday(entry.itemID) then
    browsed[entry.itemID] = true
    entry.before = VS.Prices.Auction(entry.itemID) -- the old price, to say when it went up a lot
    SetState(CraftBuy.SEARCHING)
    browsing = true
    C_AuctionHouse.SendBrowseQuery({ searchString = name, sorts = {}, filters = {}, itemClassFilters = {} })
    After(SEARCH_TIMEOUT, Search)
    return
  end
  browsing = false
  attempts = attempts + 1
  if attempts > SEARCH_ATTEMPTS then
    Skip(trouble or "no answer from the auction house")
    return
  end
  SetState(CraftBuy.SEARCHING)
  -- separateOwnerItems: your own auctions come back as rows of their own, so they're left out
  C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(entry.itemID), {}, true)
  After(SEARCH_TIMEOUT, Search)
end

-- The cheapest units of the current material, up to what's missing and under its limit.
local function ReadResults(itemID)
  local entry = Current()
  local usual = PriceToday(itemID)
  entry.limit = entry.limit or usual and math.floor(usual * (1 + OVERPAY))
  local quantity, cost, overLimit, onSale = 0, 0, false, false
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local row = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if row and not row.containsOwnerItem then
      onSale = true
      entry.limit = entry.limit or math.floor(row.unitPrice * (1 + OVERPAY)) -- the first row is the cheapest
      if row.unitPrice > entry.limit then
        overLimit = true
        break
      end
      local take = math.min(row.quantity, entry.quantity - quantity)
      quantity, cost = quantity + take, cost + take * row.unitPrice
      if quantity >= entry.quantity then
        break
      end
    end
  end
  if quantity == 0 then
    Skip(overLimit and ("costs over %s"):format(VS.FormatMoney(entry.limit)) or (onSale and "only yours on sale"
      or "none on sale"))
    return
  end
  if cost > GetMoney() then
    Skip("not enough gold")
    return
  end
  offer = { quantity = quantity, cost = cost }
  SetState(CraftBuy.READY)
end

-- Starts buying: list = { { itemID, quantity, name } } (materials with quantity 0 are passed over). Returns
-- false and why when it can't start.
function CraftBuy.Start(list)
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    return false, "open the auction house first"
  end
  local busy = OthersBusy()
  if busy then
    return false, busy
  end
  CraftBuy.Stop()
  VS.Prices.StopLookUp()
  queue, index, skipped, browsed = {}, 0, {}, {}
  for _, item in ipairs(list) do
    if item.quantity > 0 then
      queue[#queue + 1] = { itemID = item.itemID, quantity = item.quantity, name = item.name }
    end
  end
  if #queue == 0 then
    return false, "nothing is missing"
  end
  NextMaterial()
  return true
end

function CraftBuy.Stop()
  if state == CraftBuy.QUOTING or state == CraftBuy.CONFIRM then
    C_AuctionHouse.CancelCommoditiesPurchase()
  end
  if state ~= CraftBuy.IDLE then
    queue, index, offer = {}, 0, nil
    SetState(CraftBuy.IDLE)
  end
end

-- Called by the Buy missing button's OnClick (or the Buy key). Never call this from anything that isn't a
-- click: the purchase calls come first, before any bookkeeping.
function CraftBuy.Click()
  local entry = Current()
  if state == CraftBuy.READY and entry and offer then
    C_AuctionHouse.StartCommoditiesPurchase(entry.itemID, offer.quantity)
    quote = nil
    SetState(CraftBuy.QUOTING)
    After(QUOTE_TIMEOUT, function()
      C_AuctionHouse.CancelCommoditiesPurchase()
      Search()
    end)
  elseif state == CraftBuy.CONFIRM and entry and offer and quote then
    C_AuctionHouse.ConfirmCommoditiesPurchase(entry.itemID, offer.quantity)
    moneyBefore = GetMoney()
    SetState(CraftBuy.PURCHASING)
    After(PURCHASE_TIMEOUT, function()
      Skip("no answer: check your mailbox", true)
    end)
  end
end

-- The purchase went through when its gold has left, whatever the game's own events say. True when it has.
local function CheckPaid()
  local entry = Current()
  if state ~= CraftBuy.PURCHASING or not entry or moneyBefore - GetMoney() < (quote or offer.cost) * 0.5 then
    return false
  end
  VS.session.spent = VS.session.spent + (quote or offer.cost)
  local item = coming[entry.itemID] or { left = 0, seen = C_Item.GetItemCount(entry.itemID, true) or 0 }
  item.left = item.left + offer.quantity
  coming[entry.itemID] = item
  entry.quantity = entry.quantity - offer.quantity
  if entry.quantity > 0 then
    attempts = 0
    Search() -- some were bought by others first: get the rest
  else
    NextMaterial()
  end
  return true
end

-- What the button should say (short), whether a click does something now, and the details for beside it.
function CraftBuy.GetStep()
  local entry = Current()
  local of = ("(%d of %d)"):format(index, #queue)
  if state == CraftBuy.SEARCHING and entry then
    return "Checking...", false, ("Checking %s %s"):format(NameOf(entry), of)
  elseif state == CraftBuy.READY and offer then
    local text = ("%d %s for %s %s"):format(offer.quantity, NameOf(entry), VS.FormatMoney(offer.cost), of)
    if entry.before and offer.cost > entry.before * (1 + OVERPAY) * offer.quantity then
      text = ("%s - was %s each"):format(text, VS.FormatMoney(entry.before))
    end
    return "Buy", true, text
  elseif state == CraftBuy.QUOTING and offer then
    return "Wait...", false, ("Getting the price of %d %s %s"):format(offer.quantity, NameOf(entry), of)
  elseif state == CraftBuy.CONFIRM and quote then
    return "Confirm", true, ("%d %s: %s quoted %s"):format(offer.quantity, NameOf(entry), VS.FormatMoney(quote), of)
  elseif state == CraftBuy.PURCHASING and offer then
    return "Buying...", false, ("Buying %d %s %s"):format(offer.quantity, NameOf(entry), of)
  end
  return nil, false, nil
end

function CraftBuy.GetState()
  return state
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
  "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED",
  "COMMODITY_PURCHASE_FAILED", "PLAYER_MONEY", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED" }) do
  VS.SafeRegister(events, event)
end
events:SetScript("OnEvent", function(_, event, ...)
  if state == CraftBuy.IDLE then
    return
  end
  local entry = Current()
  if event == "AUCTION_HOUSE_CLOSED" then
    CraftBuy.Stop()
  elseif not entry then
    return
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    if state == CraftBuy.SEARCHING and browsing then
      browsing = false
      After(SAVE_SECONDS, Search)
    end
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    local itemID = ...
    if state ~= CraftBuy.SEARCHING or attempts == 0 or itemID ~= entry.itemID then
      return
    end
    -- the event also fires while a search restarts with no rows yet; wait for the full results
    if C_AuctionHouse.GetNumCommoditySearchResults(itemID) == 0 and not (C_AuctionHouse.HasFullCommoditySearchResults
      and C_AuctionHouse.HasFullCommoditySearchResults(itemID)) then
      return
    end
    ReadResults(itemID)
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    local itemKey = ...
    if state == CraftBuy.SEARCHING and attempts > 0 and itemKey and itemKey.itemID == entry.itemID then
      Skip("not sold by the unit")
    end
  elseif event == "COMMODITY_PRICE_UPDATED" then
    if state ~= CraftBuy.QUOTING then
      return
    end
    local _, total = ...
    if total and total <= GetMoney() and total <= entry.limit * offer.quantity then
      quote = total
      SetState(CraftBuy.CONFIRM)
    else
      C_AuctionHouse.CancelCommoditiesPurchase()
      trouble = "its price keeps going up"
      Search() -- the price went up: see what's left
    end
  elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
    if state == CraftBuy.QUOTING then
      Search()
    end
  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    if state == CraftBuy.PURCHASING and not CheckPaid() then
      After(GOLD_TIMEOUT, function() -- the gold can leave a moment later (PLAYER_MONEY)
        if not CheckPaid() then
          Skip("no gold was spent", true)
        end
      end)
    end
  elseif event == "PLAYER_MONEY" then
    CheckPaid()
  elseif event == "COMMODITY_PURCHASE_FAILED" then
    if state == CraftBuy.PURCHASING then
      trouble = "the auction house refused the purchase"
      Search() -- someone else bought some first: see what's left
    end
  end
end)
