local _, VS = ...

-- Darkmoon Faire: the cheapest Darkmoon Prize Tickets from the auction house (the Darkmoon tab).
--
-- Each turn-in item is handed in by the stack (Coarse Weightstone x10, Thorium Widget x6...) for a number of
-- tickets set by its tier, so its price per item says little: the tab ranks them by gold per ticket. Every
-- turn-in also gives Darkmoon Faire reputation, and each tier stops paying once your reputation reaches its
-- cutoff, so low tiers are only open to characters still low in reputation.
--
-- Data: Wowhead's Forever Darkmoon Faire guide (item IDs, quantities, tiers), Dec 2026. Prices: Auctionator,
-- as everywhere in Profiteer (VS.Prices); gear is priced by its link when its ID gives nothing.

VS.Darkmoon = {}
local Darkmoon = VS.Darkmoon

-- To confirm in game (quick to change here) -------------------------------------------------------------
local REP_PER_TURN_IN = 100   -- some sources say 250
local TIER5_CLOSES = false    -- Wowhead lists a 5,999/6,000 Friendly cutoff; players say tier 5 keeps paying
local TIER5_CUTOFF = 5999     -- used only when TIER5_CLOSES
local TICKET_CURRENCY_ID = 515
local DARKMOON_FACTION_ID = 909
-- Tier cutoffs in reputation points from 0/3000 Neutral (players report tiers 1-2 closer to 400 and 1,000)
local TIERS = {
  [1] = { tickets = 1, minLevel = 1, repCutoff = 500 },
  [2] = { tickets = 4, minLevel = 10, repCutoff = 1100 },
  [3] = { tickets = 8, minLevel = 20, repCutoff = 1700 },
  [4] = { tickets = 12, minLevel = 30, repCutoff = 2500 },
  [5] = { tickets = 20, minLevel = 40, repCutoff = nil },
}
-------------------------------------------------------------------------------------------------------------

Darkmoon.TIERS = TIERS
Darkmoon.REP_PER_TURN_IN = REP_PER_TURN_IN

-- Reputation bonus --------------------------------------------------------------------------------------------
-- The Diplomat legacy talent raises reputation gains by 2% a rank (10% at 5/5: a turn-in gives 110). More
-- reputation per turn-in closes each tier sooner, so the planner needs it. Read from the talent's own
-- description ("Increases your reputation gains by 10%"), so any rank works without knowing its spell; if the
-- game doesn't show it, VendorSniperDB.repBonus (set on the tab) says what to use.
local DIPLOMAT = "Diplomat"
local DIPLOMAT_SPELL = 1225485 -- its spell, as its tooltip in the legacy talent window says (rank 5/5)
Darkmoon.BONUS_STEPS = { 0, 2, 4, 6, 8, 10 }

local function PercentIn(spellID)
  local text = spellID and C_Spell and C_Spell.GetSpellDescription and C_Spell.GetSpellDescription(spellID)
  return text and tonumber(text:match("reputation gains by (%d+)%%"))
end

-- Forever's legacy talents are a trait tree (C_Traits, like the class talents), not a spell or a buff. Walks
-- every trait config the game names (the class talents', and each trait system's) for a node whose spell is
-- Diplomat: its rank x 2%, or the number in its description. Found = { percent, rank, maxRank, configID,
-- nodeID }, with notes on what was looked at (for /vsnipe diplomat).
local PER_RANK = 2
local function FromTraits(notes)
  if not (C_Traits and C_Traits.GetConfigInfo and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo
    and C_Traits.GetEntryInfo and C_Traits.GetDefinitionInfo) then
    notes[#notes + 1] = "no C_Traits functions"
    return nil
  end
  local configs, seen = {}, {}
  local function Add(id, from)
    if type(id) == "number" and id > 0 and not seen[id] then
      seen[id] = true
      configs[#configs + 1] = { id = id, from = from }
    end
  end
  if C_ClassTalents and C_ClassTalents.GetActiveConfigID then
    local ok, id = pcall(C_ClassTalents.GetActiveConfigID)
    Add(ok and id, "class talents")
  end
  if C_Traits.GetConfigIDBySystemID then
    for system = 1, 400 do
      local ok, id = pcall(C_Traits.GetConfigIDBySystemID, system)
      Add(ok and id, "system " .. system)
    end
  end
  notes[#notes + 1] = ("%d trait config%s found"):format(#configs, #configs == 1 and "" or "s")
  for _, config in ipairs(configs) do
    local ok, info = pcall(C_Traits.GetConfigInfo, config.id)
    local trees = ok and info and info.treeIDs or {}
    local nodes = 0
    for _, treeID in ipairs(trees) do
      local nodeOk, nodeIDs = pcall(C_Traits.GetTreeNodes, treeID)
      for _, nodeID in ipairs(nodeOk and nodeIDs or {}) do
        nodes = nodes + 1
        local node = C_Traits.GetNodeInfo(config.id, nodeID)
        for _, entryID in ipairs(node and node.entryIDs or {}) do
          local entry = C_Traits.GetEntryInfo(config.id, entryID)
          local definition = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
          local spellID = definition and (definition.spellID or definition.overriddenSpellID)
          local name = spellID and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
          if spellID == DIPLOMAT_SPELL or name == DIPLOMAT then
            local rank = node.activeRank or node.currentRank or 0
            local percent = PercentIn(spellID)
            if not percent or rank > 0 and percent ~= rank * PER_RANK then
              percent = rank * PER_RANK -- the description may show one rank's worth
            end
            notes[#notes + 1] = ("Diplomat in config %d (%s), node %d: rank %d/%s"):format(config.id, config.from,
              nodeID, rank, tostring(node.maxRanks))
            return { percent = percent, rank = rank, maxRank = node.maxRanks }
          end
        end
      end
    end
    notes[#notes + 1] = ("config %d (%s): %d tree%s, %d nodes, no Diplomat"):format(config.id, config.from,
      #trees, #trees == 1 and "" or "s", nodes)
  end
end

-- The detected bonus in %, or nil when no Diplomat talent was found. Notes say what was looked at.
local function DetectBonus(notes)
  notes = notes or {}
  local ok, found = pcall(FromTraits, notes)
  if ok and found then
    return found.percent
  elseif not ok then
    notes[#notes + 1] = "trait tree error: " .. tostring(found)
  end
  -- the talent's spell, when the game counts it as known
  local known = (IsPlayerSpell and IsPlayerSpell(DIPLOMAT_SPELL)) or (IsSpellKnown and IsSpellKnown(DIPLOMAT_SPELL))
  notes[#notes + 1] = ("spell %d known: %s"):format(DIPLOMAT_SPELL, tostring(known))
  if known then
    local percent = PercentIn(DIPLOMAT_SPELL)
    notes[#notes + 1] = ("its description says %s%%"):format(tostring(percent))
    if percent then
      return percent
    end
  end
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, DIPLOMAT)
    local percent = ok and info and PercentIn(info.spellID)
    if percent then
      return percent
    end
  end
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    for index = 1, 100 do
      local aura = C_UnitAuras.GetAuraDataByIndex("player", index, "HELPFUL")
      if not aura then
        break
      end
      if aura.name == DIPLOMAT then
        local percent = PercentIn(aura.spellId)
        if percent then
          return percent
        end
      end
    end
  end
end

-- /vsnipe diplomat: what the detection finds, step by step.
function Darkmoon.ReportBonus()
  local notes = {}
  local ok, percent = pcall(DetectBonus, notes)
  for _, note in ipairs(notes) do
    VS.Print("Diplomat: %s", note)
  end
  VS.Print("Diplomat: %s", ok and percent and ("+%d%% reputation"):format(percent)
    or ("not found%s"):format(ok and "" or (": " .. tostring(percent))))
end

-- The reputation bonus to plan with, in %, and where it comes from: "Diplomat" (found on this character),
-- "set" (picked on the tab) or "none".
function Darkmoon.RepBonus()
  local set = VendorSniperDB and VendorSniperDB.repBonus
  if set then
    return math.max(0, set), "set" -- -1 = set to 0% (nil is Auto)
  end
  local ok, detected = pcall(DetectBonus)
  if ok and detected then
    return detected, "Diplomat"
  end
  return 0, "none"
end

-- Reputation one turn-in gives this character.
function Darkmoon.RepPerTurnIn()
  return REP_PER_TURN_IN * (1 + Darkmoon.RepBonus() / 100)
end

-- unverified: one Forever database says it no longer pays tickets; shown with a warning, never the pick
local TURN_INS = {
  { tier = 1, itemID = 3240, qty = 10, npc = "Kerri Hicks" },     -- Coarse Weightstone
  { tier = 1, itemID = 4363, qty = 5, npc = "Rinling" },          -- Copper Modulator
  { tier = 1, itemID = 2309, qty = 3, npc = "Chronos" },          -- Embossed Leather Boots
  { tier = 1, itemID = 5134, qty = 5, npc = "Yebb Neblegear" },   -- Small Furry Paw
  { tier = 2, itemID = 3486, qty = 7, npc = "Kerri Hicks" },      -- Heavy Grinding Stone
  { tier = 2, itemID = 4375, qty = 7, npc = "Rinling" },          -- Whirring Bronze Gizmo
  { tier = 2, itemID = 2314, qty = 3, npc = "Chronos" },          -- Toughened Leather Armor
  { tier = 2, itemID = 11407, qty = 5, npc = "Yebb Neblegear" },  -- Torn Bear Pelt
  { tier = 3, itemID = 3835, qty = 3, npc = "Kerri Hicks" },      -- Green Iron Bracers
  { tier = 3, itemID = 9313, qty = 36, npc = "Rinling" },         -- Green Firework
  { tier = 3, itemID = 5739, qty = 3, npc = "Chronos", unverified = true },        -- Barbaric Harness
  { tier = 3, itemID = 4582, qty = 5, npc = "Yebb Neblegear", unverified = true }, -- Soft Bushy Tail
  { tier = 4, itemID = 7945, qty = 1, npc = "Kerri Hicks" },      -- Big Black Mace
  { tier = 4, itemID = 11590, qty = 6, npc = "Rinling" },         -- Mechanical Repair Kit
  { tier = 4, itemID = 8185, qty = 1, npc = "Chronos" },          -- Turtle Scale Leggings
  { tier = 4, itemID = 5117, qty = 5, npc = "Yebb Neblegear" },   -- Vibrant Plume
  { tier = 5, itemID = 12644, qty = 8, npc = "Kerri Hicks" },     -- Dense Grinding Stone
  { tier = 5, itemID = 15994, qty = 6, npc = "Rinling" },         -- Thorium Widget
  { tier = 5, itemID = 15564, qty = 8, npc = "Chronos" },         -- Rugged Armor Kit
  { tier = 5, itemID = 11404, qty = 10, npc = "Yebb Neblegear" }, -- Evil Bat Eye
  { tier = 5, itemID = 19933, qty = 10, npc = "Yebb Neblegear" }, -- Glowing Scorpid Blood
}

function Darkmoon.ItemIDs()
  local ids = {}
  for _, turnIn in ipairs(TURN_INS) do
    ids[#ids + 1] = turnIn.itemID
  end
  return ids
end

-- The cutoff a tier closes at, or nil when it never closes.
local function Cutoff(tier)
  if tier == 5 then
    return TIER5_CLOSES and TIER5_CUTOFF or nil
  end
  return TIERS[tier].repCutoff
end
Darkmoon.Cutoff = Cutoff

-- This character's Darkmoon Faire reputation in points from 0/3000 Neutral (0 when it never met the faction,
-- or the client has no way to say), and its standing's name when known.
function Darkmoon.Reputation()
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local ok, data = pcall(C_Reputation.GetFactionDataByID, DARKMOON_FACTION_ID)
    if ok and type(data) == "table" and data.currentStanding then
      return math.max(0, data.currentStanding), data.reaction and _G["FACTION_STANDING_LABEL" .. data.reaction]
    end
  end
  if GetFactionInfoByID then
    -- earned value: total since the start of Neutral (Friendly starts at 3000)
    local ok, name, _, standingID, _, _, earned = pcall(GetFactionInfoByID, DARKMOON_FACTION_ID)
    if ok and name and earned then
      return math.max(0, earned), standingID and _G["FACTION_STANDING_LABEL" .. standingID]
    end
  end
  return 0, nil
end

-- Darkmoon Prize Tickets held (a currency in Forever), or nil when the client doesn't say.
function Darkmoon.Tickets()
  if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
    local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, TICKET_CURRENCY_ID)
    if ok and type(info) == "table" then
      return info.quantity
    end
  end
end

-- Why this character can't use a tier (or nil when it can): too low a level, or reputation past its cutoff.
local function Lock(tier, level, rep)
  local info = TIERS[tier]
  if level < info.minLevel then
    return ("Needs level %d (you're %d)."):format(info.minLevel, level)
  end
  local cutoff = Cutoff(tier)
  if cutoff and rep >= cutoff then
    return ("Closed: tier %d stops paying at %d reputation, and you have %d."):format(tier, cutoff, rep)
  end
end

-- The auction price of one item: by ID, else by its link (gear is priced per item level), plus the source.
local function Price(itemID)
  local price, source, buyer = VS.Prices.Cheapest(itemID)
  if not price then
    local _, link = C_Item.GetItemInfo(itemID)
    price = link and VS.Prices.AuctionByLink(link)
    source = price and "AH" or nil
  end
  return price, source, buyer
end

-- One row per turn-in: { itemID, tier, qty, npc, tickets, unverified, unit (price per item or nil), source,
-- buyer, perTurnIn, perTicket, age (days since Auctionator saw it), lock (why not usable, or nil), best (the
-- cheapest one this character can use) }, cheapest per ticket first; unpriced last, never as 0.
function Darkmoon.GetRows()
  local level = UnitLevel("player") or 1
  local rep = Darkmoon.Reputation()
  local rows = {}
  for _, turnIn in ipairs(TURN_INS) do
    local tickets = TIERS[turnIn.tier].tickets
    local unit, source, buyer = Price(turnIn.itemID)
    local age = VS.Prices.AgeDays(turnIn.itemID)
    -- checked listings (Update prices on this tab) are fresher than Auctionator's price: the cheapest one
    local listed = Darkmoon.listings and Darkmoon.listings[turnIn.itemID]
    if listed then
      local cheapest = listed.units[1]
      unit, source, buyer, age = cheapest and cheapest[1] or nil, "listings", nil, nil
    end
    local row = {
      itemID = turnIn.itemID, tier = turnIn.tier, qty = turnIn.qty, npc = turnIn.npc, tickets = tickets,
      unverified = turnIn.unverified, unit = unit, source = source, buyer = buyer, age = age,
      listedAt = listed and listed.at, noneListed = listed and not listed.units[1] or nil,
      lock = Lock(turnIn.tier, level, rep),
    }
    if unit then
      row.perTurnIn = math.floor(unit * turnIn.qty + 0.5)
      row.perTicket = row.perTurnIn / tickets
    end
    rows[#rows + 1] = row
  end
  table.sort(rows, function(a, b)
    if (a.perTicket ~= nil) ~= (b.perTicket ~= nil) then
      return a.perTicket ~= nil
    end
    if a.perTicket and a.perTicket ~= b.perTicket then
      return a.perTicket < b.perTicket
    end
    if a.tier ~= b.tier then
      return a.tier < b.tier
    end
    return a.itemID < b.itemID
  end)
  for _, row in ipairs(rows) do
    if row.perTicket and not row.lock and not row.unverified then
      row.best = true
      break
    end
  end
  return rows
end

-- Goal planner (milestone 2) ------------------------------------------------------------------------------

Darkmoon.GOALS = {
  { key = "box", itemID = 19291, tickets = 50, minLevel = 6, label = "Storage Box" },
  { key = "neck", itemID = 19491, tickets = 1200, minLevel = 55, label = "Epic neck" },
}
Darkmoon.VOUCHER = 5 -- an unredeemed 5-ticket voucher

-- How many more turn-ins a tier still pays for at this reputation: math.huge when it never closes.
local function Room(tier, rep, perTurnIn)
  local cutoff = Cutoff(tier)
  if not cutoff then
    return math.huge
  end
  return math.max(0, math.ceil((cutoff - rep) / perTurnIn))
end

-- The cheapest mix of turn-ins for `need` tickets. costs[tier] = copper per turn-in of that tier's cheapest
-- usable item, or nil. Every turn-in adds reputation whatever its tier, and a tier stops paying once
-- reputation reaches its cutoff, so turn-ins go in ascending tier order and the lower tiers share the
-- reputation room: n[1] + ... + n[k] <= Room(k) whenever n[k] > 0. Tiers 1-4 are tried in every count that
-- fits (at most 5, 11, 17 and 25 from 0 reputation) and tier 5 fills the rest. Cheapest wins; then fewer
-- turn-ins; then more tickets. repPerTurnIn: reputation one turn-in gives (100, or 110 with Diplomat 5/5).
-- costs[tier] is copper per turn-in, or a function(count) giving the total for that many turn-ins (priced from
-- the real listings) or nil when that many can't be bought.
-- Returns { n = {n1..n5}, cost, tickets, turnIns }, or nil and why.
function Darkmoon.Solve(need, level, rep, costs, repPerTurnIn)
  repPerTurnIn = repPerTurnIn or REP_PER_TURN_IN
  local function CostOf(tier, count)
    if count == 0 then
      return 0
    end
    local cost = costs[tier]
    if type(cost) == "function" then
      return cost(count)
    end
    return cost * count
  end
  if need <= 0 then
    return { n = { 0, 0, 0, 0, 0 }, cost = 0, tickets = 0, turnIns = 0 }
  end
  local usable, room = {}, {}
  for tier = 1, 5 do
    room[tier] = Room(tier, rep, repPerTurnIn)
    usable[tier] = level >= TIERS[tier].minLevel and costs[tier] ~= nil and room[tier] > 0
  end
  local best
  local n = { 0, 0, 0, 0, 0 }
  local function Consider(prefixCount, prefixTickets, prefixCost)
    local rest = need - prefixTickets
    local n5 = 0
    if rest > 0 then
      if not usable[5] then
        return
      end
      n5 = math.ceil(rest / TIERS[5].tickets)
      if prefixCount + n5 > room[5] then
        return
      end
    end
    local fifth = CostOf(5, n5)
    if not fifth then
      return -- not that many listed
    end
    local plan = {
      cost = prefixCost + fifth, tickets = prefixTickets + n5 * TIERS[5].tickets, turnIns = prefixCount + n5,
    }
    if not best or plan.cost < best.cost or (plan.cost == best.cost and (plan.turnIns < best.turnIns
      or (plan.turnIns == best.turnIns and plan.tickets > best.tickets))) then
      plan.n = { n[1], n[2], n[3], n[4], n5 }
      best = plan
    end
  end
  local function Try(tier, prefixCount, prefixTickets, prefixCost)
    if tier > 4 then
      Consider(prefixCount, prefixTickets, prefixCost)
      return
    end
    local most = 0
    if usable[tier] then
      -- no more than the room left, nor more than the tickets still needed call for
      most = math.min(room[tier] - prefixCount,
        math.max(0, math.ceil((need - prefixTickets) / TIERS[tier].tickets)))
    end
    for count = 0, math.max(0, most) do
      local cost = CostOf(tier, count)
      if not cost then
        break -- not that many listed, nor any more
      end
      n[tier] = count
      Try(tier + 1, prefixCount + count, prefixTickets + count * TIERS[tier].tickets, prefixCost + cost)
    end
    n[tier] = 0
  end
  Try(1, 0, 0, 0)
  if best then
    return best
  end
  -- why not
  if not usable[5] then
    if level < TIERS[5].minLevel then
      return nil, ("Tier 5 needs level %d, and the tiers you can use can't reach %d tickets before your"
        .. " reputation closes them."):format(TIERS[5].minLevel, need)
    end
    return nil, ("No tier 5 item has a price, and the lower tiers can't reach %d tickets before your reputation"
      .. " closes them. Run Update prices."):format(need)
  end
  return nil, ("Tier 5 closes at %d reputation, too soon for %d tickets."):format(Cutoff(5) or 0, need)
end

-- The cheapest usable, confirmed, priced row of each tier, from GetRows' rows.
function Darkmoon.BestPerTier(rows)
  local best = {}
  for _, row in ipairs(rows) do
    if row.perTurnIn and not row.unverified then
      local level = UnitLevel("player") or 1
      if level >= TIERS[row.tier].minLevel and (not best[row.tier] or row.perTurnIn < best[row.tier].perTurnIn) then
        best[row.tier] = row
      end
    end
  end
  return best
end

-- The handover's six test cases, run on the real planner: /vsnipe darkmoontest. Prices in copper per item:
-- Green Iron Bracers (tier 3, 3 per turn-in) 2000, Vibrant Plume (tier 4, 5) 1300, Thorium Widget (tier 5, 6)
-- 5000; nothing else priced.
function Darkmoon.SelfTest()
  local costs = { nil, nil, 3 * 2000, 5 * 1300, 6 * 5000 }
  local cases = {
    { 60, 0, 1200, { 0, 0, 0, 25, 45 }, 1200, 1512500 },
    { 60, 2500, 1200, { 0, 0, 0, 0, 60 }, 1200, 1800000 },
    { 60, 0, 2400, { 0, 0, 0, 25, 105 }, 2400, 3312500 },
    { 30, 0, 45, { 0, 0, 0, 4, 0 }, 48, 26000 },
    { 20, 0, 45, { 0, 0, 6, 0, 0 }, 48, 36000 },
    { 19, 0, 45, nil },
  }
  local passed = 0
  for i, case in ipairs(cases) do
    local plan, why = Darkmoon.Solve(case[3], case[1], case[2], costs, 100)
    local ok
    if not case[4] then
      ok = plan == nil
    else
      ok = plan ~= nil and plan.tickets == case[5] and plan.cost == case[6]
      for tier = 1, 5 do
        ok = ok and plan.n[tier] == case[4][tier]
      end
    end
    passed = passed + (ok and 1 or 0)
    local result = "no plan: " .. tostring(why)
    if plan then
      result = ("%d/%d/%d/%d/%d turn-ins, %d tickets, %d copper"):format(plan.n[1], plan.n[2], plan.n[3],
        plan.n[4], plan.n[5], plan.tickets, plan.cost)
    end
    VS.Print("Darkmoon test %d (level %d, rep %d, %d tickets): %s - %s", i, case[1], case[2], case[3],
      ok and "|cff40ff40pass|r" or "|cffff5050FAIL|r", result)
  end
  VS.Print("Darkmoon planner: %d of %d tests passed.", passed, #cases)
end

-- Real listings (extra 3) ------------------------------------------------------------------------------------
-- A neck takes hundreds of items, so the lowest price understates the cost: the cheap listings run out. "Check
-- listings" searches each usable turn-in item and keeps its listings (price and amount, cheapest first); the
-- planner then prices every amount from them, and avoids buying more than is listed. Kept for the session.

local listings = {} -- itemID -> { at = time(), units = { { price, quantity }, ... } cheapest first, total }
Darkmoon.listings = listings

-- What `units` of an item cost from its listings, cheapest first; nil (and how many are listed) when fewer are
-- on sale, or when it hasn't been checked.
function Darkmoon.ListedCost(itemID, units)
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
  if changed then
    VS.Print("Darkmoon: listings checked for %d item%s.", check.done, check.done == 1 and "" or "s")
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
    VS.Print("Darkmoon: the listing check stopped (the auction house closed).")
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
    VS.Debug("darkmoon listings: %s", tostring(err))
  end
  check.done = check.done + 1
  check.item = nil
  CheckNext()
end)
VS.SafeRegister(checkEvents, "COMMODITY_SEARCH_RESULTS_UPDATED")
VS.SafeRegister(checkEvents, "ITEM_SEARCH_RESULTS_UPDATED")

-- Starts searching the listings of these items (one at a time, as the auction house allows). onChange is
-- called as it goes and when it's done.
function Darkmoon.CheckListings(itemIDs, onChange)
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
  check.queue, check.done, check.total, check.onChange, check.running = {}, 0, #itemIDs, onChange, true
  for i, itemID in ipairs(itemIDs) do
    check.queue[i] = itemID
  end
  CheckNext()
end

-- The check's state: running, items done, items in all.
function Darkmoon.CheckStatus()
  return check.running == true, check.done, check.total
end

-- When the listings were last checked (time()), or nil.
function Darkmoon.ListingsAge()
  local newest
  for _, data in pairs(listings) do
    newest = math.max(newest or 0, data.at)
  end
  return newest
end

-- How many of an item this character has in its bags, bank and reagent bank (the plan buys only the rest).
function Darkmoon.Owned(itemID)
  if C_Item and C_Item.GetItemCount then
    local ok, count = pcall(C_Item.GetItemCount, itemID, true, false, true)
    if ok and count then
      return count
    end
  end
  return GetItemCount and GetItemCount(itemID, true) or 0
end

-- Opens Auctionator's Shopping tab with a search for the item, enough for one turn-in.
function Darkmoon.Search(row)
  if VS.Scan.IsReceiving() then
    VS.Print("wait until the scan reaches 95%, then click again (a search now would break the scan).")
    return
  end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.MultiSearchAdvanced) then
    VS.Print("Auctionator's search isn't available.")
    return
  end
  local name = C_Item.GetItemInfo(row.itemID)
  if not name then
    VS.Print("nothing to search for: the item hasn't loaded yet.")
    return
  end
  local ok, err = pcall(api.MultiSearchAdvanced, VS.callerID, { { searchString = name, isExact = true,
    quantity = row.qty } })
  if not ok then
    VS.Print("Auctionator's search failed: %s", tostring(err))
  end
end
