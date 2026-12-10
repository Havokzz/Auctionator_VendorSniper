local _, VS = ...

-- Saved profit history of the Buy button's purchases, by method, for the Profits window:
--   vendor:     bought below what a vendor pays. Booked at the purchase: the vendor price is fixed, so the
--               profit is known then.
--   disenchant: gear bought for its disenchant value. Booked when it's disenchanted: what it cost against
--               the materials that came out, at their auction price at that moment, after the 5% cut.
--
-- VendorSniperDB.profits = {
--   days = { ["2026-11-26"] = { vendor = { profit, spent, count }, disenchant = { ... } } },
--   recent = { { time, method, link, quantity, cost, value, unpriced }, ... } newest first
-- }
-- VendorSniperDB.toDisenchant["Name-Realm"][itemID] = { { cost, time }, ... }: gear this character bought to
-- disenchant and hasn't disenchanted yet, oldest first. Identical items can't be told apart (one bought, one
-- looted), so the first ones disenchanted count as the bought ones.

VS.Profits = {}
local Profits = VS.Profits

Profits.METHODS = { "vendor", "disenchant" }

local RECENT_MAX = 50
local WAITING_DAYS = 30 -- gear not disenchanted by then was probably sold or kept: forgotten
local DISENCHANT = 13262 -- spell ID
local LOOT_WINDOW = 10   -- seconds after a disenchant starts in which loot counts as its materials
local GIVE_UP = 15       -- seconds after a disenchant succeeds: stop trying to book it

local function Data()
  local data = VendorSniperDB.profits
  if not data then
    data = { days = {}, recent = {} }
    VendorSniperDB.profits = data
  end
  return data
end

function Profits.DayKey(t)
  return date("%Y-%m-%d", t or time())
end

-- The totals of one day: { vendor = { profit, spent, count }, disenchant = { ... } }, or nil.
function Profits.Day(key)
  return Data().days[key]
end

-- The latest bookings, newest first.
function Profits.Recent()
  return Data().recent
end

-- Forgets the history. Gear waiting to be disenchanted stays.
function Profits.Clear()
  VendorSniperDB.profits = nil
  VS.Fire("PROFITS_CHANGED")
end

-- Today's totals for a method, created when missing.
local function Today(method)
  local data = Data()
  local key = Profits.DayKey()
  local day = data.days[key] or {}
  data.days[key] = day
  local totals = day[method] or { profit = 0, spent = 0, count = 0 }
  day[method] = totals
  return totals
end

-- itemID: given for vendor bookings, which add to data.vendorItems[itemID] = { count, value }, the units
-- and vendor value booked for the item, in case vendors turn out not to buy it (see VENDOR_REFUSED below).
local function Book(method, link, quantity, cost, value, unpriced, itemID)
  local data = Data()
  local totals = Today(method)
  totals.profit = totals.profit + value - cost
  totals.spent = totals.spent + cost
  totals.count = totals.count + quantity
  if itemID then
    data.vendorItems = data.vendorItems or {}
    local booked = data.vendorItems[itemID] or { count = 0, value = 0 }
    data.vendorItems[itemID] = booked
    booked.count, booked.value = booked.count + quantity, booked.value + value
  end
  table.insert(data.recent, 1, { time = time(), method = method, link = link, quantity = quantity, cost = cost,
    value = value, unpriced = unpriced or nil })
  while #data.recent > RECENT_MAX do
    table.remove(data.recent)
  end
  VS.Debug("profits: %s %dx %s, cost %s, worth %s", method, quantity, tostring(link), VS.FormatMoney(cost),
    VS.FormatMoney(value))
  VS.Fire("PROFITS_CHANGED")
end

-- Mat Sniper ---------------------------------------------------------------------------------------
-- Every snipe by day and by item, for the Profits window's Mat Sniper view (the all-time totals per item are
-- Shop.lua's VendorSniperDB.shopBought). Its rough profit is the Mat Sniper tab's: the market value (the going
-- rate above your max when it was bought) less the auction house's 5%, minus what it cost; 0 when no market
-- value was known. Recorded from 2.4.
-- VendorSniperDB.snipeProfits = { days = { ["2026-12-10"] = { profit, spent, count,
--   items = { [itemID] = { units, spent, worth, valuedPaid } } } } }
local AH_CUT = 0.95

local function Snipes()
  VendorSniperDB.snipeProfits = VendorSniperDB.snipeProfits or { days = {} }
  return VendorSniperDB.snipeProfits
end

-- worth: the market value of the units bought, or nil when none was known.
function Profits.BookSnipe(itemID, quantity, paid, worth)
  local data = Snipes()
  local key = Profits.DayKey()
  local day = data.days[key] or { profit = 0, spent = 0, count = 0, items = {} }
  data.days[key] = day
  day.profit = day.profit + (worth and math.floor(worth * AH_CUT - paid) or 0)
  day.spent, day.count = day.spent + paid, day.count + quantity
  local item = day.items[itemID] or { units = 0, spent = 0, worth = 0, valuedPaid = 0 }
  day.items[itemID] = item
  item.units, item.spent = item.units + quantity, item.spent + paid
  if worth then
    item.worth, item.valuedPaid = item.worth + worth, item.valuedPaid + paid
  end
  VS.Fire("PROFITS_CHANGED")
end

-- A day's snipes: { profit, spent, count, items }, or nil.
function Profits.SnipeDay(key)
  return Snipes().days[key]
end

-- Forgets the snipe history (the Mat Sniper tab's all-time totals stay).
function Profits.ClearSnipes()
  VendorSniperDB.snipeProfits = nil
  VS.Fire("PROFITS_CHANGED")
end

-- Gear waiting to be disenchanted ----------------------------------------------------------------

local function Waiting(create)
  VendorSniperDB.toDisenchant = VendorSniperDB.toDisenchant or {}
  local key = VS.Recipes.CharacterKey()
  local waiting = VendorSniperDB.toDisenchant[key]
  if not waiting and create then
    waiting = {}
    VendorSniperDB.toDisenchant[key] = waiting
  end
  return waiting
end

-- How many items this character bought to disenchant and hasn't yet, and what they cost.
function Profits.WaitingTotals()
  local count, cost = 0, 0
  for _, units in pairs(Waiting(false) or {}) do
    for _, unit in ipairs(units) do
      count = count + 1
      cost = cost + unit.cost
    end
  end
  return count, cost
end

local function ForgetOldWaiting()
  local oldest = time() - WAITING_DAYS * 86400
  for _, waiting in pairs(VendorSniperDB.toDisenchant or {}) do
    for itemID, units in pairs(waiting) do
      for i = #units, 1, -1 do
        if (units[i].time or 0) < oldest then
          table.remove(units, i)
        end
      end
      if #units == 0 then
        waiting[itemID] = nil
      end
    end
  end
end

-- Purchases --------------------------------------------------------------------------------------

VS.On("PURCHASED", function(itemID, quantity, via, price, value, link)
  -- gear from the Gear tab is bought to wear, not to sell: no profit to book
  if not (itemID and quantity and quantity > 0 and price) or via == "gear" then
    return
  end
  if via == "disenchant" then
    local waiting = Waiting(true)
    local units = waiting[itemID] or {}
    waiting[itemID] = units
    for _ = 1, quantity do
      units[#units + 1] = { cost = math.floor(price / quantity + 0.5), time = time() }
    end
    VS.Fire("PROFITS_CHANGED")
  else
    Book("vendor", link, quantity, price, value or 0, nil, itemID)
  end
end)

-- Vendor deals that vendors won't buy (Blinding Powder has a vendor price, but vendors refuse it): the
-- vendor value booked for them never came in. Today's vendor profit loses all of it, shown in Recent as a
-- correction, and the item's tally is dropped so it's taken back once.
VS.On("VENDOR_REFUSED", function(itemID, link)
  local data = Data()
  local booked = data.vendorItems and data.vendorItems[itemID]
  if not booked or booked.value <= 0 then
    return
  end
  data.vendorItems[itemID] = nil
  local totals = Today("vendor")
  totals.profit = totals.profit - booked.value
  table.insert(data.recent, 1, { time = time(), method = "vendor", link = link, quantity = booked.count, cost = 0,
    value = -booked.value, refused = true })
  while #data.recent > RECENT_MAX do
    table.remove(data.recent)
  end
  VS.Debug("profits: vendors won't buy %s, took back %s booked for %d", tostring(link),
    VS.FormatMoney(booked.value), booked.count)
  VS.Fire("PROFITS_CHANGED")
end)

-- Disenchants ------------------------------------------------------------------------------------
-- Works for any Disenchant cast, Alt+click or not, whatever order the game's events come in. Each cast is
-- followed by its cast ID until it's booked:
--   the item:      the gear locked in the bags while Disenchant casts, else the gear the bags lost;
--   the materials: the loot window's (auto loot too), else what the bags gained of the materials the item
--                  disenchants into.
-- It's booked once it succeeded and both are known.

local LAST_BAG = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4

local casts = {} -- castGUID -> { at, itemID, link, before, succeeded, materials }

local function SpellName(spellID)
  if C_Spell and C_Spell.GetSpellName then
    return C_Spell.GetSpellName(spellID)
  end
  return GetSpellInfo and (GetSpellInfo(spellID)) or nil
end

local function IsDisenchant(spellID)
  if spellID == DISENCHANT then
    return true
  end
  local ok, name = pcall(SpellName, spellID)
  return ok and name ~= nil and name == SpellName(DISENCHANT)
end

-- itemID -> { count, link } of everything in the bags
local function BagItems()
  local items = {}
  for bag = 0, LAST_BAG do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID then
        local entry = items[info.itemID]
        if not entry then
          entry = { count = 0, link = info.hyperlink }
          items[info.itemID] = entry
        end
        entry.count = entry.count + (info.stackCount or 1)
      end
    end
  end
  return items
end

local function IsGear(itemID)
  local classID = select(6, C_Item.GetItemInfoInstant(itemID))
  return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

local function LockedGear()
  for bag = 0, LAST_BAG do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.isLocked and info.hyperlink and VS.Disenchant.GetMaterials(info.hyperlink) then
        return info.itemID, info.hyperlink
      end
    end
  end
end

-- The gear the bags have fewer of than before the cast.
local function LostGear(before)
  local now = BagItems()
  for itemID, entry in pairs(before) do
    if IsGear(itemID) and (now[itemID] and now[itemID].count or 0) < entry.count then
      return itemID, entry.link
    end
  end
end

-- What the bags gained, since before the cast, of the materials `link` disenchants into.
local function GainedMaterials(link, before)
  local possible = VS.Disenchant.GetMaterials(link)
  if not possible then
    return nil
  end
  local now, materials = BagItems(), {}
  for _, material in ipairs(possible) do
    local id = material[1]
    local gained = (now[id] and now[id].count or 0) - (before[id] and before[id].count or 0)
    if gained > 0 then
      materials[#materials + 1] = { itemID = id, quantity = gained }
    end
  end
  return #materials > 0 and materials or nil
end

local function LootMaterials()
  local materials = {}
  for slot = 1, GetNumLootItems() do
    local link = GetLootSlotLink(slot)
    local _, _, quantity = GetLootSlotInfo(slot)
    local itemID = link and C_Item.GetItemInfoInstant(link)
    if itemID and quantity and quantity > 0 then
      materials[#materials + 1] = { itemID = itemID, quantity = quantity }
    end
  end
  return materials
end

local function BookDisenchant(itemID, link, materials)
  local waiting = Waiting(false)
  local units = waiting and waiting[itemID]
  if not units or #units == 0 then
    VS.Debug("profits: disenchanted %s, which the Buy button didn't buy (or it was bought on another"
      .. " character)", tostring(link))
    return
  end
  local unit = table.remove(units, 1)
  if #units == 0 then
    waiting[itemID] = nil
  end
  local value, unpriced = 0, false
  for _, material in ipairs(materials) do
    local price = VS.Prices.Auction(material.itemID)
    if price then
      value = value + price * material.quantity * VS.Disenchant.AH_CUT
    else
      unpriced = true
    end
  end
  Book("disenchant", link, 1, unit.cost, math.floor(value + 0.5), unpriced)
end

-- Books the cast if it can be. `last`: the final try, so give up if not.
local function Try(guid, last)
  local cast = casts[guid]
  if not cast or not cast.succeeded then
    return
  end
  local itemID, link = cast.itemID, cast.link
  if not itemID then
    itemID, link = LostGear(cast.before)
  end
  local materials = cast.materials or (link and GainedMaterials(link, cast.before))
  if itemID and materials then
    casts[guid] = nil
    VS.Debug("profits: disenchanting %s gave %d kind%s of material (from the %s)", tostring(link), #materials,
      #materials == 1 and "" or "s", cast.materials and "loot window" or "bags")
    -- every disenchant, bought or not: DisenchantReport checks it against the table. From the bags only the
    -- materials the table expects are seen, so the loot window's list is the complete one.
    VS.Fire("DISENCHANTED", itemID, link, materials, cast.materials ~= nil)
    BookDisenchant(itemID, link, materials)
  elseif last then
    casts[guid] = nil
    VS.Debug("profits: gave up on a disenchant: item %s, materials %s", tostring(link),
      materials and #materials or "none found")
  end
end

local function TryAll()
  for guid in pairs(casts) do
    Try(guid)
  end
end

local function Started(guid, event)
  local now = GetTime()
  for other, cast in pairs(casts) do
    if now - cast.at > LOOT_WINDOW + GIVE_UP then
      casts[other] = nil
    end
  end
  local cast = casts[guid]
  if not cast then
    cast = { at = now, before = BagItems() }
    casts[guid] = cast
  end
  if not cast.itemID then
    cast.itemID, cast.link = LockedGear()
  end
  VS.Debug("profits: %s, item %s", event, tostring(cast.link or "not locked yet"))
end

local function OnLoot()
  -- the newest disenchant that has no materials yet
  local newest, newestGUID
  for guid, cast in pairs(casts) do
    if not cast.materials and GetTime() - cast.at <= LOOT_WINDOW and (not newest or cast.at > newest.at) then
      newest, newestGUID = cast, guid
    end
  end
  if not newest then
    return
  end
  local materials = LootMaterials()
  VS.Debug("profits: loot window with %d item%s", #materials, #materials == 1 and "" or "s")
  if #materials > 0 then
    newest.materials = materials
    Try(newestGUID)
  end
end

local function OnEvent(_, event, ...)
  if event == "LOOT_READY" or event == "LOOT_OPENED" then
    OnLoot()
    return
  elseif event == "BAG_UPDATE_DELAYED" then
    TryAll()
    return
  elseif event == "ITEM_LOCK_CHANGED" then
    for _, cast in pairs(casts) do
      if not cast.itemID and not cast.succeeded then
        cast.itemID, cast.link = LockedGear()
      end
    end
    return
  end
  local unit, guid, spellID = ...
  if event == "UNIT_SPELLCAST_SENT" then
    local _
    unit, _, guid, spellID = ...
  end
  if unit ~= "player" or not guid or not IsDisenchant(spellID) then
    return
  end
  if event == "UNIT_SPELLCAST_SENT" or event == "UNIT_SPELLCAST_START" then
    Started(guid, event)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local cast = casts[guid]
    if not cast then
      VS.Debug("profits: a disenchant succeeded without being seen to start")
      cast = { at = GetTime(), before = {} }
      casts[guid] = cast
    end
    cast.succeeded = true
    VS.Debug("profits: disenchant succeeded, item %s", tostring(cast.link or "unknown yet"))
    Try(guid)
    C_Timer.After(1, function() Try(guid) end)
    C_Timer.After(3, function() Try(guid) end)
    C_Timer.After(GIVE_UP, function() Try(guid, true) end)
  else -- interrupted or failed
    casts[guid] = nil
  end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED",
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_DELAYED", "LOOT_READY",
  "LOOT_OPENED" }) do
  VS.SafeRegister(events, event)
end
events:SetScript("OnEvent", function(...)
  local ok, err = pcall(OnEvent, ...)
  if not ok then
    VS.Debug("profits: %s", tostring(err))
  end
end)

VS.On("LOADED", ForgetOldWaiting)
