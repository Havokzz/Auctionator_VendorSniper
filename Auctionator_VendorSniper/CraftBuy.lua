local _, VS = ...

-- Buying a recipe's missing materials (the Crafting tab's Buy missing button), one material at a time.
--
-- Blizzard requires a real click (or key press) for every purchase, so StartCommoditiesPurchase and
-- ConfirmCommoditiesPurchase are only called from CraftBuy.Click. Searches need no click and run on their own.
--
-- For each material in turn:
--   SEARCHING   live search, to see what the cheapest units cost now
--   READY       click: StartCommoditiesPurchase for every missing unit -> QUOTING
--   QUOTING     the server quotes the total -> CONFIRM (cancelled if it's over the price limit)
--   CONFIRM     click: ConfirmCommoditiesPurchase -> PURCHASING -> the next material
-- A material is skipped (and said why) when nobody sells it, it isn't sold by the unit (gear-like items: use
-- Search), or every unit costs more than its limit: Auctionator's price plus OVERPAY, so a lone overpriced
-- listing isn't bought. Only runs while Mat Sniper and the Vendor Deals buyer aren't buying.

VS.CraftBuy = {}
local CraftBuy = VS.CraftBuy

CraftBuy.IDLE, CraftBuy.SEARCHING, CraftBuy.READY = "idle", "searching", "ready"
CraftBuy.QUOTING, CraftBuy.CONFIRM, CraftBuy.PURCHASING = "quoting", "confirm", "purchasing"

local OVERPAY = 0.2        -- the most above Auctionator's price a unit may cost
local SEARCH_TIMEOUT = 5   -- seconds before a search without an answer is sent again
local SEARCH_ATTEMPTS = 3
local QUOTE_TIMEOUT = 10
local PURCHASE_TIMEOUT = 10
local THROTTLE_RETRY = 0.25

local state = CraftBuy.IDLE
local queue = {}  -- { itemID, quantity (still to buy), name } in buying order
local index = 0   -- the material being bought
local offer       -- { quantity, cost } for the current material
local quote       -- the server's total for it
local attempts = 0
local token = 0   -- every state change invalidates the timers of the previous state
local skipped = {} -- { name, why } of this run, for the summary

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

-- The most a unit may cost: Auctionator's price plus OVERPAY (nil when it has no price: no limit).
local function Limit(itemID)
  local usual = VS.Prices.Auction(itemID)
  return usual and math.floor(usual * (1 + OVERPAY)) or nil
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
  -- the run went through every material (not stopped): the Crafting tab sets its crafts to 0, so another
  -- click on Buy missing can't start a new round by accident
  VS.Fire("CRAFT_BUY_DONE")
end

local function NextMaterial()
  offer, quote, attempts = nil, nil, 0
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

local function Skip(why)
  skipped[#skipped + 1] = { name = NameOf(Current()), why = why }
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
  attempts = attempts + 1
  if attempts > SEARCH_ATTEMPTS then
    Skip("no answer from the auction house")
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
  local limit = Limit(itemID)
  local quantity, cost, overLimit, onSale = 0, 0, false, false
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local row = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if row and not row.containsOwnerItem then
      onSale = true
      if limit and row.unitPrice > limit then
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
    Skip(overLimit and ("every unit costs over %s"):format(VS.FormatMoney(limit)) or (onSale and "only yours on sale"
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
  queue, index, skipped = {}, 0, {}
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
    SetState(CraftBuy.PURCHASING)
    After(PURCHASE_TIMEOUT, Search)
  end
end

-- What the button should say (short), whether a click does something now, and the details for beside it.
function CraftBuy.GetStep()
  local entry = Current()
  local of = ("(%d of %d)"):format(index, #queue)
  if state == CraftBuy.SEARCHING and entry then
    return "Checking...", false, ("Checking %s %s"):format(NameOf(entry), of)
  elseif state == CraftBuy.READY and offer then
    return "Buy", true, ("%d %s for %s %s"):format(offer.quantity, NameOf(entry), VS.FormatMoney(offer.cost), of)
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
  "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_CLOSED" }) do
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
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    local itemID = ...
    if state ~= CraftBuy.SEARCHING or itemID ~= entry.itemID then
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
    if state == CraftBuy.SEARCHING and itemKey and itemKey.itemID == entry.itemID then
      Skip("not sold by the unit: use Search")
    end
  elseif event == "COMMODITY_PRICE_UPDATED" then
    if state ~= CraftBuy.QUOTING then
      return
    end
    local _, total = ...
    local limit = Limit(entry.itemID)
    if total and total <= GetMoney() and (not limit or total <= limit * offer.quantity) then
      quote = total
      SetState(CraftBuy.CONFIRM)
    else
      C_AuctionHouse.CancelCommoditiesPurchase()
      Search() -- the price went up: see what's left
    end
  elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
    if state == CraftBuy.QUOTING then
      Search()
    end
  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    if state == CraftBuy.PURCHASING then
      VS.session.spent = VS.session.spent + (quote or offer.cost)
      entry.quantity = entry.quantity - offer.quantity
      if entry.quantity > 0 then
        attempts = 0
        Search() -- some were bought by others first: get the rest
      else
        NextMaterial()
      end
    end
  elseif event == "COMMODITY_PURCHASE_FAILED" then
    if state == CraftBuy.PURCHASING then
      Search() -- someone else bought some first: see what's left
    end
  end
end)
