local _, VS = ...

-- Mat Sniper: a shopping list of crafting materials, each with the most you'll pay per unit and, optionally,
-- how many you still want ("To buy", counted down as purchases go through). Cheap materials sell out within
-- seconds, so instead of a full scan only the items on the list are searched, over and over while sniping.
--
-- WoW needs a real click or key press for each purchase call, and search results arrive after the press, so a
-- press can't search and buy at once. Instead the waiting is done in between:
--   IDLE        press: start sniping
--   WATCHING    the list is searched item by item, again and again (a short pause between rounds), until
--               something is at or below its price. Nothing needs pressing while it watches.
--   READY       press: buy it. Commodities (cloth, herbs, ore...): StartCommoditiesPurchase for every unit
--               under the price; other items: PlaceBid on the cheapest auction under the price.
--               Where the game allows it, the commodity quote is asked for without a press (startNeedsPress
--               is learned the first time the game blocks it), so this step is skipped.
--   QUOTING     the server works out the total
--   CONFIRM     press, or letting go of the press that asked for the quote (Shop.Release; the game counts
--               a key or mouse button going up as a press too): ConfirmCommoditiesPurchase. The quote
--               must not be more than what the search saw, so no unit costs more than its price; if some
--               were bought meanwhile (12 seen, 10 left), the item is searched again and the units still
--               under the price are quoted instead.
--   PURCHASING  then back to watching.
-- The purchase call is the first thing a press does: Forever blocks purchases that come after other work
-- (see Buy.lua). Purchases count towards the session's max spend, like Vendor Deals.
--
-- Also saved: VendorSniperDB.shopBought[itemID] = { units, spent, last, valued, valuedPaid, worth }: every
-- Mat Sniper purchase added up, for the tooltip's "Sniped" line and the tab's totals. valued, valuedPaid,
-- worth: the units bought with a market value (recorded from 2.1), what they cost, and that market value
-- (see Bought). (Test builds saved "saved" = worth - paid instead of worth: read as such.)
-- The list: { { itemID, maxPrice (copper per unit, nil = not set), toBuy (nil = no limit; 0 = done), off
-- (true = unticked: kept on the list, not sniped) } }, one per profile (see Profiles below). Also finds items
-- by name for the tab's search bar (an auction house browse search).

VS.Shop = {}
local Shop = VS.Shop

-- Test log (/vsnipe shoplog on|off|clear): every press, release, state change, search, quote and purchase,
-- with the time, kept in VendorSniperDB.shopLog (saved on /reload or logout) for reading outside the game.
local LOG_MAX = 20000
local COPY_LINES = 400 -- lines /vsnipe shoplog copy shows: the end of a session, short enough to paste
local idlePresses, idleReleases = 0, 0 -- presses and releases that did nothing, counted instead of logged

local function Log(text, ...)
  if select("#", ...) > 0 then
    text = text:format(...)
  end
  VS.Debug("shop: %s", text)
  if VendorSniperDB and VendorSniperDB.shopLogOn then
    VendorSniperDB.shopLog = VendorSniperDB.shopLog or {}
    local log = VendorSniperDB.shopLog
    if idlePresses + idleReleases > 0 then
      log[#log + 1] = ("%s %.3f (%d presses and %d releases did nothing)"):format(date("%H:%M:%S"), GetTime(),
        idlePresses, idleReleases)
      idlePresses, idleReleases = 0, 0
    end
    log[#log + 1] = ("%s %.3f %s"):format(date("%H:%M:%S"), GetTime(), text)
    -- trimmed in batches: one call can add two lines, so removing one per call let it grow past the cap
    -- (81,000 lines in a test), and shifting a long list on every line is slow
    if #log > LOG_MAX + 1000 then
      local kept = {}
      for i = #log - LOG_MAX + 1, #log do
        kept[#kept + 1] = log[i]
      end
      VendorSniperDB.shopLog = kept
    end
  end
end

function Shop.SetLog(command)
  if command == "on" then
    VendorSniperDB.shopLogOn = true
    VS.Print("Mat Sniper test log on (%d lines so far). /reload when done so it's saved.",
      #(VendorSniperDB.shopLog or {}))
  elseif command == "off" then
    VendorSniperDB.shopLogOn = nil
    VS.Print("Mat Sniper test log off; /reload to save it.")
  elseif command == "clear" then
    VendorSniperDB.shopLog = nil
    VS.Print("Mat Sniper test log cleared.")
  elseif command == "copy" then
    -- the newest lines only, in a box to copy from: no character names in them, unlike the saved data file
    local log = VendorSniperDB.shopLog or {}
    if #log == 0 then
      VS.Print("the Mat Sniper test log is empty. Turn it on with /vsnipe shoplog on and try again.")
      return
    end
    local first = math.max(1, #log - COPY_LINES + 1)
    local lines = { ("Profiteer %s, Mat Sniper log: last %d of %d lines"):format(VS.version or "?",
      #log - first + 1, #log) }
    for i = first, #log do
      lines[#lines + 1] = log[i]
    end
    VS.UI.ShowCopyBox("Mat Sniper log", table.concat(lines, "\n"))
  else
    VS.Print("Mat Sniper test log is %s, %d lines. Use /vsnipe shoplog on, off, clear or copy.",
      VendorSniperDB.shopLogOn and "on" or "off", #(VendorSniperDB.shopLog or {}))
  end
end

local SEARCH_TIMEOUT = 4   -- seconds without results before an item counts as not on sale
-- Units a search showed are often gone by the time our quote or purchase reaches the server: another buyer
-- took them in that second or two, or the search was a little behind (test logs: 3 Mageweave at 2s 50c in
-- the search, quoted at 4s 65c). Once a quote comes back higher than the search, the listings it was meant
-- to buy (price and amount) are "phantoms", skipped for PHANTOM_TIME so they aren't chased again and again.
-- Short, so a seller's new batch at the same price and amount isn't missed for long; a new listing with a
-- different amount still counts at once. A purchase that fails after a good quote isn't skipped: the quote
-- showed the units were there, so it's tried again at once (lures, single units posted over and over at one
-- price, fail often but are worth winning). (A quote also makes the game refresh
-- that item's search: that's the second results event in the logs, not a second answer from the server.)
local PHANTOM_TIME = 5
local ROUND_PAUSE = 0.3    -- seconds between rounds of searches while watching (the throttle still applies)
local CONFIRM_DELAY = 0.15 -- a confirm sooner than this after the quote is ignored: the server needs a
                           -- moment (test log: 1 of 13 such confirms went through, against ~40% otherwise)
local QUOTE_TIMEOUT = 10
local QUOTE_ERROR_WAIT = 1.5 -- after an auction house error while waiting for a quote: how long it may still come
local QUOTE_HOLD = 30      -- seconds a quote waits for its confirming press before it's let go
local PURCHASE_TIMEOUT = 8
local REQUOTES = 3         -- searches again in a row when quotes come back above what the search saw
local THROTTLE_RETRY = 0.2
local DROPPED_RETRIES = 3  -- times in a row a dropped search is sent again before the next item gets its turn
local DEFAULT_SHARE = 0.8  -- a new item's price limit: this share of Auctionator's price, when it has one
local NAME_RESULTS = 12

local AuctionError = Enum.AuctionHouseError or {}
local SOLD_ERRORS = {} -- the auction is gone or can't be bought by us
for _, name in ipairs({ "ItemNotFound", "ItemNotAvailable", "HigherBid", "BidOwn", "DoubleBid" }) do
  if AuctionError[name] then
    SOLD_ERRORS[AuctionError[name]] = true
  end
end

Shop.IDLE, Shop.WATCHING, Shop.READY = "idle", "watching", "ready"
Shop.QUOTING, Shop.CONFIRM, Shop.PURCHASING = "quoting", "confirm", "purchasing"

local state = Shop.IDLE
local active = false
local token = 0       -- every state change cancels the previous state's timers
local queue = {}      -- list entries still to search in this round
local checking        -- the entry being searched
local searchID = 0
local answered        -- itemID of the last search answered with nothing to buy: see ExtraResult
local droppedEntry, drops = nil, 0 -- the entry whose search was dropped last, and how many times in a row
local phantoms = {}   -- itemID -> { ["price:amount"] = GetTime() until which that listing is skipped }
local rounds = 0
Shop.CHECK_SECONDS = 1.2 -- about how long one item's check takes (test logs): with N ticked, each every N*1.2s
local offer           -- what's being bought: { entry, kind = "commodity", quantity, cost } or
                      -- { entry, kind = "item", auctions = {...} }
local quote           -- the server's total for the commodity purchase being confirmed
local throttleLogged = false
local quotedAt        -- GetTime() it arrived
local requotes = 0
local autoQuoting = false -- the current quote was asked for without a press
local moneyBefore
local results = {}    -- itemID -> what the last search found: { units, cost, cheapest, at } or { none = true }
local lowest = {}     -- itemID -> the lowest cheapest price seen since sniping started: { price, at }

-- Keeps the lowest price a search has seen for an item since Start sniping (shown when you point at Last
-- check), so a dip you couldn't buy (above your max, or taken first) still shows afterwards.
local function NoteLowest(itemID, cheapest)
  if cheapest and cheapest > 0 and (not lowest[itemID] or cheapest < lowest[itemID].price) then
    lowest[itemID] = { price = math.floor(cheapest), at = time() }
  end
end
local bought = 0      -- units bought this session
local sessionSpent, sessionWorth, sessionValuedPaid = 0, 0, 0
local AH_CUT = 0.95 -- the rough profit: the mats sold at market on the auction house, which keeps 5%
-- itemID -> the cheapest price per unit above the item's max in its latest search: the going rate once the
-- cheap units are gone, which is what a snipe saves against (Auctionator's price is no good here: the
-- searches while sniping feed it the snipe prices themselves). Session only.
local market = {}

-- Usual prices: what a sniped mat normally costs, for its market value. The cheapest price above your max
-- isn't it when a big cheap batch is listed in steps (a player's log, Dec 2026: Wool bought at 1s 98c was
-- valued at the batch's next steps, 2s 05c-2s 18c, while its usual price was 2s 38c). So each check that
-- finds nothing under your max (no dip going on) records the item's cheapest price, and the usual price is
-- the middle of the latest ones. Saved: VendorSniperDB.shopUsual[itemID] = { prices, newest last }.
local USUAL_KEEP = 200  -- prices kept per item
local USUAL_NEEDS = 20  -- prices needed before they're trusted

local function Median(values)
  local sorted = {}
  for i, value in ipairs(values) do
    sorted[i] = value
  end
  table.sort(sorted)
  local n = #sorted
  if n == 0 then
    return nil
  end
  if n % 2 == 1 then
    return sorted[(n + 1) / 2]
  end
  return (sorted[n / 2] + sorted[n / 2 + 1]) / 2
end

local function RecordUsual(itemID, cheapest)
  if not cheapest or cheapest <= 0 then
    return
  end
  VendorSniperDB.shopUsual = VendorSniperDB.shopUsual or {}
  local prices = VendorSniperDB.shopUsual[itemID] or {}
  VendorSniperDB.shopUsual[itemID] = prices
  prices[#prices + 1] = cheapest
  while #prices > USUAL_KEEP do
    table.remove(prices, 1)
  end
end

-- Auctionator's history: the middle of the item's daily prices (each day's highest cheapest price, which a
-- short dip doesn't move), or nil with under 2 days.
local function HistoryUsual(itemID)
  local database = Auctionator and Auctionator.Database and Auctionator.Database.db
  local entry = type(database) == "table" and database[tostring(itemID)]
  if type(entry) ~= "table" or type(entry.h) ~= "table" then
    return nil
  end
  local highs = {}
  for _, high in pairs(entry.h) do
    if type(high) == "number" and high > 0 then
      highs[#highs + 1] = high
    end
  end
  return #highs >= 2 and Median(highs) or nil
end

-- The usual price of a sniped item, and where it came from: "checks" (the middle of its recent cheapest
-- prices when nothing was under your max), "history" (Auctionator's daily prices) or nil when neither knows.
function Shop.UsualPrice(itemID)
  local prices = VendorSniperDB.shopUsual and VendorSniperDB.shopUsual[itemID]
  if prices and #prices >= USUAL_NEEDS then
    return Median(prices), "checks"
  end
  local ok, history = pcall(HistoryUsual, itemID)
  if ok and history then
    return history, "history"
  end
end
local nameSearch      -- callback waiting for a browse search's results

-- Profiles ---------------------------------------------------------------------------------------

-- Saved: VendorSniperDB.shopProfiles[name] = { list (above), minUnits (Min units, 1 = any) }: named lists
-- every character can use, e.g. one per market or way of sniping. Each character keeps the one it's on in
-- VendorSniperDB.shopProfileOf[character key]; one with none (or whose profile was deleted) uses Default, or
-- the first by name. Before profiles there was one list (shopList) and one Min units (shopMinUnits): they
-- became the Default profile.
local DEFAULT_PROFILE = "Default"
Shop.PROFILE_NAME_MAX = 32

local function Changed()
  VS.Fire("SHOP_CHANGED")
end

local function ProfilesChanged()
  VS.Fire("SHOP_PROFILES_CHANGED")
  Changed()
end

local function WholeUnits(value)
  return math.max(1, math.floor(tonumber(value) or 1))
end

-- The saved name of a profile, found whatever its capitals: "herbs" finds "Herbs".
local function FindIn(profiles, name)
  if type(name) ~= "string" then
    return nil
  end
  if profiles[name] then
    return name
  end
  local lower = name:lower()
  for saved in pairs(profiles) do
    if saved:lower() == lower then
      return saved
    end
  end
end

-- base, or base 2, base 3... whichever no profile has.
local function FreeIn(profiles, base)
  local name, number = base, 1
  while FindIn(profiles, name) do
    number = number + 1
    name = ("%s %d"):format(base, number)
  end
  return name
end

local function Profiles()
  local db = VendorSniperDB
  db.shopProfiles = db.shopProfiles or {}
  local profiles = db.shopProfiles
  -- the one list from before profiles becomes Default. An older version run since then saves a list of its
  -- own again: kept as another profile if anything is on it, so nothing added there is lost.
  local oldList = db.shopList
  if not next(profiles) or (type(oldList) == "table" and #oldList > 0) then
    profiles[FreeIn(profiles, DEFAULT_PROFILE)] = {
      list = type(oldList) == "table" and oldList or {}, minUnits = WholeUnits(db.shopMinUnits) }
  end
  db.shopList, db.shopMinUnits = nil, nil
  return profiles
end

-- The names of every profile, A to Z.
function Shop.GetProfiles()
  local names = {}
  for name in pairs(Profiles()) do
    names[#names + 1] = name
  end
  table.sort(names, function(a, b)
    return a:lower() < b:lower()
  end)
  return names
end

-- This character's profile: its name and its saved table.
function Shop.GetProfile()
  local profiles = Profiles()
  VendorSniperDB.shopProfileOf = VendorSniperDB.shopProfileOf or {}
  local key = VS.Recipes.CharacterKey()
  local name = VendorSniperDB.shopProfileOf[key]
  if not (name and profiles[name]) then
    name = profiles[DEFAULT_PROFILE] and DEFAULT_PROFILE or Shop.GetProfiles()[1]
    VendorSniperDB.shopProfileOf[key] = name
  end
  local profile = profiles[name]
  profile.list = profile.list or {}
  return name, profile
end

-- The profile's saved name, whatever capitals name has, or nil when there's none.
function Shop.FindProfile(name)
  return FindIn(Profiles(), name and strtrim(name))
end

-- A name no profile has yet: base, or base 2, base 3...
function Shop.FreeProfileName(base)
  return FreeIn(Profiles(), base)
end

-- A name a profile can take: trimmed, not empty, not too long, and not another profile's (except). Returns the
-- name, or nil and why not.
local function CheckName(name, except)
  name = strtrim(name or "")
  if name == "" then
    return nil, "Type a name."
  end
  if #name > Shop.PROFILE_NAME_MAX then
    return nil, ("At most %d letters."):format(Shop.PROFILE_NAME_MAX)
  end
  local taken = Shop.FindProfile(name)
  if taken and taken ~= except then
    return nil, ("There's already a profile called %s."):format(taken)
  end
  return name
end

-- Switching while a purchase is on its way would lose track of it; anything else just stops sniping first.
local function CanSwitch()
  if state == Shop.PURCHASING then
    return false, "Wait for the purchase to finish."
  end
  return true
end

local function StopForSwitch()
  if state ~= Shop.IDLE then
    Shop.Stop()
    VS.Print("stopped sniping to change profile.")
  end
end

-- Puts this character on another profile. Returns true, or false and why not.
function Shop.SetProfile(name)
  local saved = Shop.FindProfile(name)
  if not saved then
    return false, ("There's no profile called %s."):format(tostring(name))
  end
  if saved == Shop.GetProfile() then
    return true
  end
  local ok, why = CanSwitch()
  if not ok then
    return false, why
  end
  StopForSwitch()
  VendorSniperDB.shopProfileOf[VS.Recipes.CharacterKey()] = saved
  ProfilesChanged()
  return true
end

-- A new profile, empty or (copy) a copy of this character's, which then switches to it. Returns true, or false
-- and why not.
function Shop.NewProfile(name, copy)
  local why
  name, why = CheckName(name)
  if not name then
    return false, why
  end
  local ok
  ok, why = CanSwitch()
  if not ok then
    return false, why
  end
  local _, current = Shop.GetProfile()
  local list = {}
  if copy then
    for i, entry in ipairs(current.list) do
      list[i] = { itemID = entry.itemID, maxPrice = entry.maxPrice, toBuy = entry.toBuy, off = entry.off }
    end
  end
  Profiles()[name] = { list = list, minUnits = copy and WholeUnits(current.minUnits) or 1 }
  return Shop.SetProfile(name)
end

-- Every character on the profile stays on it under its new name. Returns true, or false and why not.
function Shop.RenameProfile(old, new)
  local saved = Shop.FindProfile(old)
  if not saved then
    return false, ("There's no profile called %s."):format(tostring(old))
  end
  local name, why = CheckName(new, saved)
  if not name then
    return false, why
  end
  if name ~= saved then
    local profiles = Profiles()
    profiles[name], profiles[saved] = profiles[saved], nil
    for key, using in pairs(VendorSniperDB.shopProfileOf or {}) do
      if using == saved then
        VendorSniperDB.shopProfileOf[key] = name
      end
    end
    ProfilesChanged()
  end
  return true
end

-- Characters that were on it go to Default (or the first by name). The last profile can't be deleted.
-- Returns true, or false and why not.
function Shop.DeleteProfile(name)
  local saved = Shop.FindProfile(name)
  if not saved then
    return false, ("There's no profile called %s."):format(tostring(name))
  end
  if #Shop.GetProfiles() < 2 then
    return false, "The last profile can't be deleted."
  end
  if saved == Shop.GetProfile() then
    local ok, why = CanSwitch()
    if not ok then
      return false, why
    end
    StopForSwitch()
  end
  Profiles()[saved] = nil
  for key, using in pairs(VendorSniperDB.shopProfileOf or {}) do
    if using == saved then
      VendorSniperDB.shopProfileOf[key] = nil
    end
  end
  ProfilesChanged()
  return true
end

-- Min units, kept in each profile (see MinUnits).
function Shop.GetMinUnits()
  local _, profile = Shop.GetProfile()
  return WholeUnits(profile.minUnits)
end

function Shop.SetMinUnits(units)
  local _, profile = Shop.GetProfile()
  profile.minUnits = WholeUnits(units)
  Changed()
end

-- /vsnipe profile [name]: switch this character's profile, or list them.
function Shop.ProfileCommand(name)
  name = strtrim(name or "")
  if name == "" then
    local current = Shop.GetProfile()
    local names = {}
    for _, saved in ipairs(Shop.GetProfiles()) do
      names[#names + 1] = saved == current and ("|cffffd100%s|r (this character)"):format(saved) or saved
    end
    VS.Print("Mat Sniper profiles: %s. Switch with /vsnipe profile <name>.", table.concat(names, ", "))
    return
  end
  local ok, why = Shop.SetProfile(name)
  if ok then
    local current, profile = Shop.GetProfile()
    VS.Print("Mat Sniper profile: %s (%d item%s).", current, #profile.list, #profile.list == 1 and "" or "s")
  else
    VS.Print(why)
  end
end

-- The list ---------------------------------------------------------------------------------------

-- This character's profile's list.
function Shop.GetList()
  local _, profile = Shop.GetProfile()
  return profile.list
end

local function ItemLink(itemID)
  return select(2, C_Item.GetItemInfo(itemID)) or ("item " .. itemID)
end

function Shop.Add(itemID)
  if not itemID then
    return
  end
  local list = Shop.GetList()
  for _, entry in ipairs(list) do
    if entry.itemID == itemID then
      VS.Print("%s is already on the list.", ItemLink(itemID))
      return
    end
  end
  local price = VS.Prices.Auction(itemID)
  list[#list + 1] = { itemID = itemID, maxPrice = price and math.max(1, math.floor(price * DEFAULT_SHARE)) or nil }
  Changed()
end

function Shop.Remove(index)
  table.remove(Shop.GetList(), index)
  Changed()
end

function Shop.SetPrice(index, copper)
  local entry = Shop.GetList()[index]
  if entry then
    entry.maxPrice = copper and copper > 0 and copper or nil
    Changed()
  end
end

-- The Snipe tick: unticked items stay on the list, with their price and To buy, but aren't searched. A tick
-- joins the next round; an untick leaves this one (a purchase of it already under way finishes).
function Shop.SetSniping(index, on)
  local entry = Shop.GetList()[index]
  if not entry then
    return
  end
  entry.off = not on or nil
  if not on then
    for i = #queue, 1, -1 do
      if queue[i] == entry then
        table.remove(queue, i)
      end
    end
  end
  Changed()
end

-- How many still to buy: nil = no limit, 0 = done.
function Shop.SetToBuy(index, quantity)
  local entry = Shop.GetList()[index]
  if entry then
    entry.toBuy = quantity and math.max(0, math.floor(quantity)) or nil
    Changed()
  end
end

-- All the item's Mat Sniper purchases so far (every character, every session): units, copper spent; or nil.
function Shop.GetSniped(itemID)
  local total = VendorSniperDB and VendorSniperDB.shopBought and VendorSniperDB.shopBought[itemID]
  if total and total.units > 0 then
    return total.units, total.spent
  end
end

function Shop.GetLowest(itemID)
  return lowest[itemID]
end

function Shop.GetResult(itemID)
  return results[itemID]
end

-- Entries that are searched: ticked (off = unticked), priced and not done.
local function Wanted(entry)
  return not entry.off and entry.maxPrice ~= nil and entry.toBuy ~= 0
end

local function WantedEntry(itemID)
  for _, entry in ipairs(Shop.GetList()) do
    if entry.itemID == itemID and Wanted(entry) then
      return entry
    end
  end
end

-- State ------------------------------------------------------------------------------------------

local function SetState(newState)
  if newState ~= state then
    Log("state %s -> %s%s", state, newState, offer and (" (%s x%s)"):format(offer.entry.itemID,
      tostring(offer.quantity or (offer.auctions and offer.auctions[1] and offer.auctions[1].quantity))) or "")
  end
  state = newState
  token = token + 1
  Changed()
end

local function After(seconds, fn)
  local mine = token
  C_Timer.After(seconds, function()
    if mine == token then
      fn()
    end
  end)
end

-- What may be spent now: our money, capped by the session's max spend.
local function Budget()
  local budget = GetMoney()
  local maxSpend = VS.GetSetting("maxSpend") or 0
  if maxSpend > 0 then
    budget = math.min(budget, maxSpend - VS.session.spent)
  end
  return math.max(0, budget)
end

local function CancelQuote()
  if state == Shop.QUOTING or state == Shop.CONFIRM then
    C_AuctionHouse.CancelCommoditiesPurchase()
  end
  quote = nil
end

-- Watching ---------------------------------------------------------------------------------------

local SearchNext, Offer, NothingToSnipe -- defined below

-- Back to watching: carry on with this round, or start the next after a pause.
local function Watch(pause)
  offer, quote, requotes = nil, nil, 0
  if state == Shop.IDLE then
    return
  end
  SetState(Shop.WATCHING)
  if #queue > 0 then
    SearchNext()
  else
    After(pause or ROUND_PAUSE, SearchNext)
  end
end

local function StartRound()
  wipe(queue)
  for _, entry in ipairs(Shop.GetList()) do
    if Wanted(entry) then
      queue[#queue + 1] = entry
    end
  end
  rounds = rounds + 1
  return #queue > 0
end

-- Said at most every few seconds: a spammed key would otherwise repeat it on every press.
local lastNothing = 0
function NothingToSnipe()
  if GetTime() - lastNothing > 5 then
    lastNothing = GetTime()
    VS.Print("nothing to snipe: tick an item, give it a price, and a To buy above 0 (or empty).")
  end
end

function SearchNext()
  if not active or state ~= Shop.WATCHING or checking then
    return
  end
  if #queue == 0 and not StartRound() then
    NothingToSnipe()
    SetState(Shop.IDLE)
    return
  end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    if not throttleLogged then
      throttleLogged = true
      Log("search waits: throttled")
    end
    After(THROTTLE_RETRY, SearchNext)
    return
  end
  throttleLogged = false
  local entry = table.remove(queue, 1)
  checking = entry
  searchID = searchID + 1
  local mine = searchID
  C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(entry.itemID), {}, true)
  Changed() -- the button counts the checks
  Log("search %d: item %d (round %d, %d left in round)", mine, entry.itemID, rounds, #queue)
  C_Timer.After(SEARCH_TIMEOUT, function()
    if mine == searchID and checking == entry then
      Log("search %d: no answer in %ds, counted as not on sale", mine, SEARCH_TIMEOUT)
      checking = nil
      results[entry.itemID] = { none = true, at = time() }
      Changed()
      if #queue > 0 then
        SearchNext()
      else
        After(ROUND_PAUSE, SearchNext)
      end
    end
  end)
end

-- The game dropped an auction house message (its queue was full), maybe our search, which then never gets an answer.
-- The answer still has THROTTLE_RETRY to come, in case the dropped message was something else; then the search is
-- sent again. Not counted as "not on sale": the last result stays. After DROPPED_RETRIES in a row the next item gets
-- its turn, so one item can't hold up the list.
local function SearchDropped()
  local entry, mine = checking, searchID
  C_Timer.After(THROTTLE_RETRY, function()
    if mine ~= searchID or checking ~= entry then
      return -- answered meanwhile, stopped, or already sent again
    end
    if droppedEntry ~= entry then
      droppedEntry, drops = entry, 0
    end
    drops = drops + 1
    checking = nil
    if drops > DROPPED_RETRIES then
      Log("search %d: dropped again, on to the next item", mine)
      droppedEntry = nil
      After(ROUND_PAUSE, SearchNext)
    else
      Log("search %d: dropped, sending it again (%d of %d)", mine, drops, DROPPED_RETRIES)
      table.insert(queue, 1, entry)
      SearchNext()
    end
  end)
end

-- Searches one entry again straight away (its quote came back higher than its search: some were bought).
local function Recheck(entry)
  for i = #queue, 1, -1 do
    if queue[i] == entry then
      table.remove(queue, i)
    end
  end
  table.insert(queue, 1, entry)
  Watch(0)
end

-- For companion add-ons (they get this add-on's table from Profiteer_AddTab): search this item next, after
-- any search under way, without touching a purchase in progress. Only while sniping, and only for an item
-- Mat Sniper is sniping. True when it's queued.
function Shop.CheckSoon(itemID)
  if not active or state == Shop.IDLE then
    return false
  end
  local entry = WantedEntry(itemID)
  if not entry then
    return false
  end
  if checking == entry or queue[1] == entry then
    return true
  end
  for i = #queue, 1, -1 do
    if queue[i] == entry then
      table.remove(queue, i)
    end
  end
  table.insert(queue, 1, entry)
  if state == Shop.WATCHING and not checking then
    SearchNext() -- in the pause between rounds: now
  end
  return true
end

-- The first ask for a batch: 40% of the units a search showed (4 or more), cheapest first. Other buyers take
-- some within the second before the quote: in the test logs about half of batches were all gone by the first
-- quote, and asking for every unit passed it least often. Replayed over 610 batches (Nov 2026), 80% passed
-- for 28% more units than asking for all. With more snipers about (Dec 2026, 175 batches asking 80%), 40%
-- would have passed the quote half as often again (32% of batches against 21%) for the same units, and a
-- smaller purchase is likelier to go through too. Whatever's left is bought after it (Bought searches again).
local FIRST_ASK, FIRST_ASK_FROM = 0.4, 4

-- Min units (each profile's minUnits): a buy is only offered once at least this many units are under the
-- price, all listings together, so a lone cheap unit (often a lure, posted again and again) doesn't trigger it.
-- The server always sells the cheapest units first, so a buy can't skip a small listing; this only decides
-- when to buy. An item with fewer than that left to buy (To buy) waits for what it still needs. (It replaced
-- "Grab single units", which asked for single units between searches and bought less overall.)
local function MinUnits(entry)
  local least = Shop.GetMinUnits()
  if entry.toBuy and entry.toBuy > 0 then
    least = math.min(least, entry.toBuy)
  end
  return least
end
Shop.MinUnits = MinUnits

-- Units of a commodity under the entry's price, cheapest first, within To buy and the budget. isExtra: not the
-- answer to a search of ours (ExtraResult), so it's left out of the usual price: those come when the price moves.
local function ReadCommodity(entry, isExtra)
  local itemID = entry.itemID
  local budget = Budget()
  local quantity, cost, cheapest, listings, rows, skipped, tiers = 0, 0, nil, 0, {}, 0, {}
  local nextPrice -- the first price above the limit: what the server sells next once the cheap units are gone
  local now, known = GetTime(), phantoms[itemID]
  for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
    local row = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
    if not row then
      break
    end
    local key = row.unitPrice .. ":" .. row.quantity
    if row.containsOwnerItem then
      -- our own auctions: the search keeps them in rows of their own (separateOwnerItems), and the server
      -- never sells us our own, so they're skipped. Other sellers' units at the same price or above are still
      -- bought (e.g. stacks listed at the price of a lure of ours). Not counted as the cheapest price either.
    elseif known and (known[key] or 0) > now then
      skipped = skipped + 1
    else
      cheapest = cheapest or row.unitPrice
      -- sorted by unit price, and the server sells the cheapest units first: stop at the first row that's
      -- too dear
      if row.unitPrice > entry.maxPrice then
        nextPrice = row.unitPrice
        break
      end
      local units = row.quantity
      if entry.toBuy then
        units = math.min(units, entry.toBuy - quantity)
      end
      units = math.min(units, math.floor((budget - cost) / row.unitPrice))
      if units <= 0 then
        break
      end
      quantity, cost = quantity + units, cost + units * row.unitPrice
      listings = listings + 1
      rows[#rows + 1] = key
      tiers[#tiers + 1] = { price = row.unitPrice, units = units }
    end
  end
  if skipped > 0 then
    Log("skipped %d phantom listing%s of item %d", skipped, skipped == 1 and "" or "s", itemID)
  end
  market[itemID] = nextPrice or market[itemID]
  -- nothing under your max (not merely nothing left to buy: To buy used up, or the spending limit), and no lure
  -- being skipped: no dip going on, so its cheapest price is its usual one
  if cheapest and cheapest > entry.maxPrice and skipped == 0 and not isExtra then
    RecordUsual(itemID, cheapest)
  end
  results[itemID] = { units = quantity, cost = cost, cheapest = cheapest, at = time() }
  NoteLowest(itemID, cheapest)
  if quantity > 0 and quantity < MinUnits(entry) then
    Log("results item %d: %d under the price, fewer than Min units (%d): waiting", itemID, quantity, MinUnits(entry))
    return nil
  end
  if quantity > 0 then
    local found = { entry = entry, kind = "commodity", quantity = quantity, cost = cost, listings = listings,
      rows = rows, tiers = tiers, nextPrice = nextPrice }
    if quantity >= FIRST_ASK_FROM then
      local want = math.ceil(quantity * FIRST_ASK)
      local asked, asking = 0, 0
      for _, tier in ipairs(tiers) do
        local units = math.min(tier.units, want - asked)
        if units <= 0 then
          break
        end
        asked, asking = asked + units, asking + units * tier.price
      end
      found.quantity, found.cost = asked, asking
      Log("first ask: %d of the %d seen", asked, quantity)
    end
    return found
  end
end

-- The listings a failed offer was meant to buy turned out not to be there: skip them for a while.
local function Phantoms(failed)
  if not (failed and failed.rows) then
    return
  end
  local itemID = failed.entry.itemID
  phantoms[itemID] = phantoms[itemID] or {}
  local now = GetTime()
  for key, untilTime in pairs(phantoms[itemID]) do
    if untilTime <= now then
      phantoms[itemID][key] = nil
    end
  end
  -- only briefly: the same price and amount often comes back as a new listing (lures: single units posted
  -- over and over at one price, which test logs show being bought between failures), so it isn't skipped
  -- for longer when it fails again
  for _, key in ipairs(failed.rows) do
    phantoms[itemID][key] = now + PHANTOM_TIME
  end
  Log("phantoms: %s of item %d skipped for %ds", table.concat(failed.rows, ", "), itemID, PHANTOM_TIME)
end

-- After a failed purchase, or a quote above what the search saw: ask for half as many of the same cheapest units
-- (52 -> 26 -> 13 ...) on the next press, without searching again. Usually another buyer took some of them,
-- not all, so a smaller amount still gets most of what's left. (The auction house groups all units at one
-- price into one row, so "fewer listings" isn't possible; fewer units is.) The cost is worked out from the
-- price tiers the search saw, so the quote check stays the same. False once it's down to 1 unit.
--
-- With a quote that came back too high, the amount still there is worked out instead of halved: if k of the N
-- units asked for are still at the cheap price p and the rest come at the next price up q, the quote is
-- k*p + (N-k)*q, so k = (N*q - quote) / (q - p). (The rest can cost more than q, which only makes k smaller,
-- so it's never too many.) Returns "none" when that leaves nothing at the cheap price.
local function Shrink(failed, quote)
  if not (failed and failed.kind == "commodity" and failed.quantity > 1 and failed.tiers) then
    return false
  end
  local want = math.floor(failed.quantity / 2)
  local each, q = failed.cost / failed.quantity, failed.nextPrice
  if quote and q and q > each then
    local left = math.floor((failed.quantity * q - quote) / (q - each))
    if left < 1 then
      return "none"
    end
    want = math.min(left, failed.quantity - 1)
  end
  local quantity, cost = 0, 0
  for _, tier in ipairs(failed.tiers) do
    local units = math.min(tier.units, want - quantity)
    if units <= 0 then
      break
    end
    quantity, cost = quantity + units, cost + units * tier.price
  end
  failed.quantity, failed.cost, failed.shrunk = quantity, cost, true
  return true
end

-- Auctions of a non-commodity item under the entry's price per unit, cheapest first.
local function ReadItems(entry, itemKey)
  local budget = Budget()
  local auctions, quantity, cost, cheapest = {}, 0, 0, nil
  local above -- the cheapest price per unit above the max (market)
  for index = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
    local row = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
    -- bid-only auctions (no buyout) can't be bought outright: left out
    if row and row.buyoutAmount and row.buyoutAmount > 0 and not row.containsOwnerItem then
      -- a row of identical auctions (recipes, gear) gives the price of ONE and how many there are: one auction
      -- holds at most a stack, so the price is per auction, divided only by its own stack size (an
      -- unstackable item, or one whose data hasn't loaded, counts as 1)
      local _, maxStack = VS.ItemData.GetSellInfo(row.itemLink or entry.itemID)
      local stack = math.max(1, math.min(row.quantity or 1, maxStack or 1))
      local each = row.buyoutAmount / stack
      cheapest = math.min(cheapest or each, each)
      if each <= entry.maxPrice then
        auctions[#auctions + 1] = { auctionID = row.auctionID, price = row.buyoutAmount, quantity = stack }
      else
        above = math.min(above or each, each)
      end
    end
  end
  table.sort(auctions, function(a, b)
    return a.price / a.quantity < b.price / b.quantity
  end)
  local kept = {}
  for _, auction in ipairs(auctions) do
    if cost + auction.price <= budget and (not entry.toBuy or quantity + auction.quantity <= entry.toBuy) then
      kept[#kept + 1] = auction
      quantity, cost = quantity + auction.quantity, cost + auction.price
    end
  end
  market[entry.itemID] = above and math.floor(above) or market[entry.itemID]
  if cheapest and cheapest > entry.maxPrice then
    RecordUsual(entry.itemID, math.floor(cheapest))
  end
  results[entry.itemID] = { units = quantity, cost = cost, cheapest = cheapest and math.floor(cheapest), at = time() }
  NoteLowest(entry.itemID, cheapest)
  if #kept > 0 and quantity < MinUnits(entry) then
    Log("results item %d: %d under the price, fewer than Min units (%d): waiting", entry.itemID, quantity,
      MinUnits(entry))
    return nil
  end
  if #kept > 0 then
    return { entry = entry, kind = "item", auctions = kept }
  end
end

-- Asks for the commodity quote without a press, where the game allows it.
local function AutoQuote()
  autoQuoting = true
  SetState(Shop.QUOTING) -- before the call: a block is reported during it (ADDON_ACTION_BLOCKED)
  C_AuctionHouse.StartCommoditiesPurchase(offer.entry.itemID, offer.quantity)
  if state == Shop.QUOTING then
    After(QUOTE_TIMEOUT, function()
      -- no answer at all to a quote asked for without a press: as good as blocked, even when the game didn't
      -- say so. Ask for a press from now on, so it can't go round asking unanswered for good.
      if autoQuoting and not VendorSniperDB.shopStartNeedsPress then
        VendorSniperDB.shopStartNeedsPress = true
        Log("no answer to a quote without a press: asking for a press from now on")
      end
      CancelQuote()
      Recheck(offer.entry)
    end)
  end
end

-- Something at or below its price was found: buy it (the next press), checking the rest of the list later.
-- The sound for a find (Sounds/Find.ogg, by soundeffect-lab.info: see LICENSE), on the master volume, as many players
-- turn sound effects down. The game's ready check stands in when it can't be played, as before the restart a new file
-- needs.
local ALERT_PAUSE = 5 -- seconds without another one for the same item: what's left of a find is often offered again
local alerted, alertedAt

local function PlayAlert()
  if not PlaySoundFile("Interface\\AddOns\\Auctionator_VendorSniper\\Sounds\\Find.ogg", "Master") then
    PlaySound(SOUNDKIT and SOUNDKIT.READY_CHECK or 8960, "Master")
  end
end

local function Alert(itemID)
  if VS.GetSetting("shopSound") == false or (alerted == itemID and GetTime() - alertedAt < ALERT_PAUSE) then
    return
  end
  alerted, alertedAt = itemID, GetTime()
  PlayAlert()
end

VS.On("SETTINGS_CHANGED", function(key, value)
  if key == "shopSound" and value then
    PlayAlert() -- ticked in the options: this is what it sounds like
  end
end)

function Offer(found)
  Alert(found.entry.itemID)
  offer, quote = found, nil
  if found.kind == "commodity" and not VendorSniperDB.shopStartNeedsPress then
    AutoQuote()
  else
    SetState(Shop.READY)
  end
end

-- Buying -----------------------------------------------------------------------------------------

local function Bought(quantity, paid)
  Log("BOUGHT %d of item %d for %s (To buy left before: %s%s)", quantity, offer.entry.itemID, tostring(paid),
    tostring(offer.entry.toBuy), offer.shrunk and ", after halving" or "")
  local entry = offer.entry
  VS.session.spent = VS.session.spent + paid
  VS.Fire("SESSION_CHANGED")
  bought = bought + quantity
  -- the running total per item, for the tooltip's "Sniped" line (Shop.GetSniped)
  VendorSniperDB.shopBought = VendorSniperDB.shopBought or {}
  local total = VendorSniperDB.shopBought[entry.itemID] or { units = 0, spent = 0 }
  total.units, total.spent, total.last = total.units + quantity, total.spent + paid, time()
  -- market value: the going rate above the max (market), or Auctionator's price when nothing was listed
  -- above it
  -- market value: its usual price (see Shop.UsualPrice), else the cheapest price above your max in that check,
  -- else Auctionator's price
  local each, from = Shop.UsualPrice(entry.itemID)
  if not each then
    each, from = market[entry.itemID] or VS.Prices.Auction(entry.itemID), "next listing"
  end
  if each then
    local worth = math.floor(each * quantity)
    total.worth = (total.worth or ((total.valuedPaid or 0) + (total.saved or 0))) + worth
    total.saved = nil
    total.valued, total.valuedPaid = (total.valued or 0) + quantity, (total.valuedPaid or 0) + paid
    sessionWorth, sessionValuedPaid = sessionWorth + worth, sessionValuedPaid + paid
  end
  VendorSniperDB.shopBought[entry.itemID] = total
  sessionSpent = sessionSpent + paid
  -- by day and by item too, for the Profits window's Mat Sniper view
  VS.Profits.BookSnipe(entry.itemID, quantity, paid, each and math.floor(each * quantity) or nil)
  Log("market value %s each (%s)", tostring(each), tostring(from))
  if entry.toBuy then
    entry.toBuy = math.max(0, entry.toBuy - quantity)
  end
  VS.Print("bought %d %s for %s%s.", quantity, ItemLink(entry.itemID), VS.FormatMoney(paid),
    entry.toBuy == 0 and " - that's all you wanted" or "")
  if offer.kind == "item" then
    table.remove(offer.auctions, 1)
    -- the next auction under the price, while more are wanted and affordable
    local nextAuction = offer.auctions[1]
    if nextAuction and (not entry.toBuy or nextAuction.quantity <= entry.toBuy) and nextAuction.price <= Budget() then
      SetState(Shop.READY)
      return
    end
  end
  -- search the same item again first: more may have been listed under the price
  if entry.toBuy ~= 0 then
    Recheck(entry)
  else
    Watch(0)
  end
end

local function Gone(reason)
  Log("gone: %s", tostring(reason))
  if offer and reason then
    VS.Print("%s: %s", ItemLink(offer.entry.itemID), reason)
  end
  Watch(0)
end

-- What the button says: state, itemID, units, price (nil when nothing is on offer).
function Shop.GetStep()
  if not offer then
    return state
  end
  if offer.kind == "commodity" then
    return state, offer.entry.itemID, offer.quantity, quote or offer.cost
  end
  local auction = offer.auctions[1]
  return state, offer.entry.itemID, auction and auction.quantity, auction and auction.price
end

-- The item being searched right now (its ID), or nil: the button shows it while sniping.
function Shop.GetChecking()
  return checking and checking.itemID
end

function Shop.GetStats()
  local wanted = 0
  for _, entry in ipairs(Shop.GetList()) do
    if Wanted(entry) then
      wanted = wanted + 1
    end
  end
  return wanted, rounds, bought
end

-- Rough profit of the units with a market value: sold at that value, less the auction house's 5%, minus what
-- they cost; and the ROI, that profit as a % of what they cost (200 = made twice what was spent, on top of
-- getting it back). Nil when none have a market value.
local function Profit(worth, valuedPaid)
  if worth <= 0 then
    return nil
  end
  local profit = math.floor(worth * AH_CUT - valuedPaid)
  return profit, valuedPaid > 0 and profit / valuedPaid * 100 or nil
end

-- Mat Sniper totals: this session's units, copper spent, rough profit and ROI, then the same for every
-- purchase ever. Profit only counts units with a market value (from 2.1): valued is how many.
function Shop.GetTotals()
  local units, spent, worth, valued, valuedPaid = 0, 0, 0, 0, 0
  for _, total in pairs(VendorSniperDB.shopBought or {}) do
    units, spent = units + total.units, spent + total.spent
    worth = worth + (total.worth or ((total.valuedPaid or 0) + (total.saved or 0)))
    valued, valuedPaid = valued + (total.valued or 0), valuedPaid + (total.valuedPaid or 0)
  end
  local profit, margin = Profit(sessionWorth, sessionValuedPaid)
  local allProfit, allMargin = Profit(worth, valuedPaid)
  return bought, sessionSpent, profit, margin, units, spent, allProfit, allMargin, valued
end

function Shop.IsSniping()
  return state ~= Shop.IDLE
end

function Shop.Stop()
  CancelQuote()
  wipe(queue)
  checking, offer, droppedEntry, answered = nil, nil, nil, nil
  SetState(Shop.IDLE)
end

-- Buys the quoted commodity. Only from a press or a release (the confirm call comes first).
local function Confirm()
  local money = GetMoney()
  C_AuctionHouse.ConfirmCommoditiesPurchase(offer.entry.itemID, offer.quantity)
  moneyBefore = money
  SetState(Shop.PURCHASING)
  After(PURCHASE_TIMEOUT, function()
    Gone("no answer from the auction house; check your mail.")
  end)
end

-- Letting go of the button or the Buy key: the game counts that as a press of its own. If the quote asked for
-- on the way down is back already, it's confirmed now, so a normal press (or holding it a moment) buys in
-- one go. If it isn't back yet, the button says Confirm and the next press buys.
-- True once the quote has had CONFIRM_DELAY to settle, so a confirm now can go through.
local function QuoteSettled()
  return quotedAt ~= nil and GetTime() - quotedAt >= CONFIRM_DELAY
end

function Shop.Release()
  if state == Shop.CONFIRM and offer and quote and QuoteSettled() then
    Confirm()
    Log("release: confirmed (quote %s)", tostring(quote))
  else
    idleReleases = idleReleases + 1
  end
end

-- The tab's big button and the Buy key binding, on the way down. Never call this from anything that isn't a
-- click or key press: the purchase call must come first.
-- Safe to spam: a press only acts in IDLE (start), READY (one purchase call) and CONFIRM (one confirm), and
-- each of those moves on to a state where presses do nothing (WATCHING, QUOTING, PURCHASING) before the
-- next press can arrive, so one press never buys twice. Spending is capped by each item's price, To buy and
-- the session's max spend, whatever the pressing.
local function PressStep()
  if state == Shop.READY and offer and offer.kind == "commodity" then
    if offer.cost > Budget() then
      Gone("not enough money left (or the session's max spend is reached).")
      return
    end
    C_AuctionHouse.StartCommoditiesPurchase(offer.entry.itemID, offer.quantity)
    autoQuoting, quote = false, nil
    SetState(Shop.QUOTING)
    After(QUOTE_TIMEOUT, function()
      CancelQuote()
      Recheck(offer.entry)
    end)
  elseif state == Shop.READY and offer and offer.kind == "item" then
    local auction = offer.auctions[1]
    local money = GetMoney()
    C_AuctionHouse.PlaceBid(auction.auctionID, auction.price)
    moneyBefore = money
    SetState(Shop.PURCHASING)
    After(PURCHASE_TIMEOUT, function()
      Gone("no answer from the auction house; check your mail.")
    end)
  elseif state == Shop.CONFIRM and offer and quote and QuoteSettled() then
    Confirm()
  elseif state == Shop.IDLE then
    if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
      VS.Print("open the auction house first.")
      return
    end
    local anything = false
    for _, entry in ipairs(Shop.GetList()) do
      anything = anything or Wanted(entry)
    end
    if not anything then
      NothingToSnipe()
      return
    end
    wipe(queue)
    wipe(lowest) -- a new run: the lowest prices start over
    rounds = 0
    local wanted = Shop.GetStats()
    -- say what's happening: the button stays on "Sniping..." until something is cheap enough, which can
    -- take a while (testers weren't sure it was doing anything)
    VS.Print("sniping %d item%s: each is checked about every %.1fs. When one is at or below your price, the"
      .. " button turns into Buy.", wanted, wanted == 1 and "" or "s", wanted * Shop.CHECK_SECONDS)
    Log("start: profile %s, min units %d", (Shop.GetProfile()), Shop.GetMinUnits())
    SetState(Shop.WATCHING)
    SearchNext()
  end
end

function Shop.Press()
  local before = state
  PressStep() -- first: it holds the purchase call
  if state == before then
    idlePresses = idlePresses + 1
  else
    Log("press in %s -> %s", before, state)
  end
end

-- The Mat Sniper tab tells us when it's visible; nothing runs while it isn't.
function Shop.SetActive(isActive)
  if active == isActive then
    return
  end
  active = isActive
  if not active then
    Shop.Stop()
  end
end

-- Finding items by name: an auction house browse search, so it finds anything on sale. callback(list of
-- { itemID, name, icon }).
function Shop.FindByName(text, callback)
  if VS.Scan.IsBusy() then
    VS.Print("wait for the scan to finish before searching.")
    return
  end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    C_Timer.After(THROTTLE_RETRY, function()
      Shop.FindByName(text, callback)
    end)
    return
  end
  nameSearch = callback
  C_AuctionHouse.SendBrowseQuery({ searchString = text, sorts = {}, filters = {}, itemClassFilters = {} })
end

local function NameResults()
  local callback = nameSearch
  nameSearch = nil
  local found, seen = {}, {}
  for _, result in ipairs(C_AuctionHouse.GetBrowseResults()) do
    local itemID = result.itemKey and result.itemKey.itemID
    if itemID and not seen[itemID] then
      seen[itemID] = true
      local name, _, _, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
      found[#found + 1] = { itemID = itemID, name = name or ("item " .. itemID),
        icon = icon or C_Item.GetItemIconByID(itemID) }
      if #found >= NAME_RESULTS then
        break
      end
    end
  end
  callback(found)
end

-- Events -----------------------------------------------------------------------------------------

-- A search's results were read: buy what's under the price, or carry on watching.
local function Searched(found)
  local result = checking and results[checking.itemID]
  if result then
    Log("results item %d: %s under %s for %s, cheapest %s", checking.itemID, tostring(result.units),
      tostring(checking.maxPrice), tostring(result.cost), tostring(result.cheapest))
  end
  answered = not found and checking and checking.itemID or nil
  checking, droppedEntry = nil, nil
  if found then
    Offer(found)
  else
    Changed()
    if #queue > 0 then
      SearchNext()
    else
      After(ROUND_PAUSE, SearchNext)
    end
  end
end

-- The game often sends a commodity's results a second time, about a second after our search and mostly while the
-- next one still waits for the throttle (test log, Dec 2026: after 1 in 7 searches). In that log it was a repeat 95
-- times out of 95, but there were no lures to catch; the log lines below show whether it ever helps.
-- If something is under the price by then, it's offered at once
-- instead of on the item's next turn. Only for the item answered last, until the next answer, so it can't go
-- round without searches.
local function ExtraResult(itemID)
  local entry = itemID == answered and WantedEntry(itemID)
  if not entry then
    return
  end
  if C_AuctionHouse.GetNumCommoditySearchResults(itemID) == 0 then
    Log("extra result item %d: no rows%s", itemID, checking and ", another search is under way" or "")
    return
  end
  local before = results[itemID] and results[itemID].cheapest
  local found = ReadCommodity(entry, true)
  local now = results[itemID]
  Log("extra result item %d: %s under %s for %s, cheapest %s (was %s)%s", itemID, tostring(now.units),
    tostring(entry.maxPrice), tostring(now.cost), tostring(now.cheapest), tostring(before),
    checking and ", another search is under way" or "")
  if not found then
    return
  end
  answered = nil
  if checking then -- its answer isn't waited for: it's searched again after this purchase
    table.insert(queue, 1, checking)
    checking = nil
    searchID = searchID + 1
  end
  Offer(found)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "COMMODITY_PRICE_UPDATED",
  "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
  "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR", "PLAYER_MONEY", "AUCTION_HOUSE_CLOSED",
  "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" }) do
  VS.SafeRegister(events, event)
end

local function OnEvent(_, event, ...)
  local logging = VendorSniperDB and VendorSniperDB.shopLogOn and state ~= Shop.IDLE
  if logging and event ~= "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"
    and (event ~= "PLAYER_MONEY" or state == Shop.PURCHASING) then
    local a, b, c = ...
    if type(a) == "table" then
      a = "itemKey " .. tostring(a.itemID)
    end
    Log("event %s %s %s %s", event, tostring(a), tostring(b), tostring(c))
  end
  if event == "AUCTION_HOUSE_CLOSED" then
    Shop.SetActive(false)
    nameSearch = nil
    return
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    if nameSearch then
      NameResults()
    end
    return
  elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
    -- the game wants a press for the quote too: remember it, and wait for the press
    local addon, func = ...
    -- any block of ours during an automatic quote: some games report the function as "UNKNOWN()" (a player's
    -- log, Dec 2026), and matching the name left Mat Sniper quoting, blocked, every 10 seconds for good
    if addon == VS.name and autoQuoting and state == Shop.QUOTING then
      VendorSniperDB.shopStartNeedsPress = true
      autoQuoting = false
      Log("BLOCKED %s: the game wants a press to start a purchase; asking for one from now on", tostring(func))
      SetState(Shop.READY)
    end
    return
  end
  if not active or state == Shop.IDLE then
    return
  end

  if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
    if state == Shop.WATCHING and checking then
      SearchDropped()
    end

  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    local itemID = ...
    -- Fresh results for the item on offer (a quote makes the game refresh its search) while waiting for the
    -- press: rebuild the offer from them, back at full size after halving.
    if state == Shop.READY and not checking and offer and offer.kind == "commodity" and itemID == offer.entry.itemID
      and C_AuctionHouse.GetNumCommoditySearchResults(itemID) > 0 then
      local fresh = ReadCommodity(offer.entry)
      if fresh then
        Log("fresh results for item %d: %d under the price for %s (was %d)", itemID, fresh.quantity,
          tostring(fresh.cost), offer.quantity)
        offer = fresh
        SetState(Shop.READY)
      else
        Log("fresh results for item %d: nothing under the price any more", itemID)
        Watch(0)
      end
      return
    end
    if not checking or itemID ~= checking.itemID then
      if state == Shop.WATCHING then
        ExtraResult(itemID)
      end
      return
    end
    -- the event also comes while a search restarts with no rows yet; wait for the real ones
    local AH = C_AuctionHouse
    if AH.GetNumCommoditySearchResults(itemID) == 0
      and not (AH.HasFullCommoditySearchResults and AH.HasFullCommoditySearchResults(itemID)) then
      return
    end
    Searched(ReadCommodity(checking))

  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    local itemKey = ...
    if not checking or not itemKey or itemKey.itemID ~= checking.itemID then
      return
    end
    if C_AuctionHouse.GetNumItemSearchResults(itemKey) == 0
      and not (C_AuctionHouse.HasFullItemSearchResults and C_AuctionHouse.HasFullItemSearchResults(itemKey)) then
      return
    end
    Searched(ReadItems(checking, itemKey))

  elseif event == "COMMODITY_PRICE_UPDATED" then
    local _, total = ...
    if state ~= Shop.QUOTING or not offer then
      return
    end
    -- no more than the search saw for these units: then none of them costs more than its price
    if total and total <= offer.cost and total <= Budget() then
      quote, quotedAt = total, GetTime()
      SetState(Shop.CONFIRM)
      After(QUOTE_HOLD, function()
        CancelQuote()
        Recheck(offer.entry)
      end)
    else
      -- some of the cheap units were bought meanwhile: ask for half as many, or (down to 1) search again
      CancelQuote()
      local asked, seen = offer.quantity, offer.cost
      local shrunk = Shrink(offer, total)
      if shrunk == "none" then
        Log("quote %s above the %s seen for %d: none left at the price; checking again", tostring(total),
          tostring(seen), asked)
        Phantoms(offer)
        Recheck(offer.entry)
        return
      elseif shrunk then
        Log("quote %s above the %s seen for %d; asking for %d next", tostring(total), tostring(seen), asked,
          offer.quantity)
        SetState(Shop.READY)
        return
      end
      requotes = requotes + 1
      if requotes > REQUOTES then
        Gone("its price keeps rising above your limit; skipped for now.")
      else
        Log("quote %s above the %s seen (try %d); checking again", tostring(total), tostring(offer.cost), requotes)
        Phantoms(offer)
        local entry, tries = offer.entry, requotes
        Recheck(entry)
        requotes = tries
      end
    end

  elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
    if state == Shop.QUOTING and offer then
      -- fewer units on sale than asked for: search again and take what's left
      CancelQuote()
      Recheck(offer.entry)
    end

  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    if state == Shop.PURCHASING and offer and offer.kind == "commodity" then
      Bought(offer.quantity, quote or offer.cost)
    end

  elseif event == "COMMODITY_PURCHASE_FAILED" then
    if state == Shop.PURCHASING and offer and offer.kind == "commodity" then
      local asked = offer.quantity
      if Shrink(offer) then
        Log("purchase FAILED for %d; asking for %d next", asked, offer.quantity)
        SetState(Shop.READY) -- someone took some of them: try for fewer straight away
        return
      end
      Log("purchase FAILED for 1; checking again")
      Recheck(offer.entry) -- someone may have bought them first, or a lure: try again for what's left
    end

  elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
    local auctionID = ...
    local auction = offer and offer.kind == "item" and offer.auctions[1]
    if state == Shop.PURCHASING and auction and auction.auctionID == auctionID then
      Bought(auction.quantity, auction.price)
    end

  elseif event == "PLAYER_MONEY" then
    -- money leaving is the surest sign an item purchase went through
    local auction = offer and offer.kind == "item" and offer.auctions[1]
    if state == Shop.PURCHASING and auction and moneyBefore and moneyBefore - GetMoney() >= auction.price then
      moneyBefore = nil
      Bought(auction.quantity, auction.price)
    end

  elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
    -- an item someone bought first: move on to its next auction. Other errors (a busy server) aren't taken
    -- as a failure: on Forever the purchase usually completes a moment later (see Buy.lua).
    local code = ...
    if state == Shop.QUOTING and offer then
      -- the quote may have failed: rather than wait out QUOTE_TIMEOUT, give the answer a moment to come
      -- anyway (on Forever errors sometimes come right before one), then search again. A player's report.
      Log("error %s while quoting: searching again in %.1fs unless the quote comes", tostring(code), QUOTE_ERROR_WAIT)
      local entry = offer.entry
      After(QUOTE_ERROR_WAIT, function()
        CancelQuote()
        Recheck(entry)
      end)
      return
    end
    if state == Shop.PURCHASING and offer and offer.kind == "item" and SOLD_ERRORS[code] then
      table.remove(offer.auctions, 1)
      if #offer.auctions > 0 then
        SetState(Shop.READY)
      else
        Recheck(offer.entry)
      end
    end
  end
end

events:SetScript("OnEvent", function(...)
  local ok, err = pcall(OnEvent, ...)
  if not ok then
    Log("LUA ERROR %s", tostring(err))
  end
end)
