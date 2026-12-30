local _, VS = ...

-- Leveling gear (the Gear tab): weapons and armor on the auction house for little more than a vendor pays
-- for them, in a required level range, to wear for a few levels and sell to a vendor once outleveled.
--
-- Built from the Vendor Deals scan (Scan.Current): every item on sale with its cheapest price. An item is
-- listed when that price is at most its vendor price plus your allowance ("Pay up to": a fixed amount
-- and/or a percentage of the vendor price, whichever allows more; 0 = only at or below vendor price). The
-- Buy button buys from this list the same way it buys vendor deals (Buy.UseList), each item checked live
-- first, and never pays more than that.
--
-- A gear deal: { itemID, itemKey, name, link, quality, icon, sellPrice, price (cheapest per item), onSale,
-- worth (= sellPrice: what a vendor pays back), value (the most it may cost: vendor price + allowance),
-- profit (sellPrice - price; below 0 = what wearing it costs you), via = "gear", reqLevel, itemLevel,
-- equipLoc, slot (text), usable }.
--
-- Crafting counts too (gearIncludeCrafts): gear one of your characters can craft (the recipes Recipes.lua saved,
-- from every character whose profession window was opened) for materials costing at most the same. Each item
-- is listed once, the cheapest way: a crafted one is a deal with via = "craft", price = the materials' cost,
-- and craft = { crafter, profession, output, name, reagents } (for Crafting.SearchReagents). The Buy button
-- can't craft, so it buys from VS.gearBuyable: the list without them.
--
-- Saved settings: gearOverFlat (copper), gearOverPercent, gearUsableOnly, gearIncludeCrafts, gearSort /
-- gearSortDescending (reqLevel, itemLevel, price, over), gearLevelFrom / gearLevelTo (nil = around your level).

VS.Gear = {}
local Gear = VS.Gear

VS.gear = {}
VS.gearBuyable = {}

local GetItemInfo = C_Item.GetItemInfo
local WEAPON, ARMOR = 2, 4
local LEVELS_BELOW, LEVELS_ABOVE = 5, 5 -- the level range until you set one: your level -5 to +5
local NOT_GEAR = { INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BAG = true,
  INVTYPE_QUIVER = true, INVTYPE_AMMO = true }

local deals = {}     -- itemID -> deal, kept across rebuilds so the Buy button keeps working on the same object
local craftDeals = {} -- itemID -> crafted deal, kept the same way
-- keyed by the deal's key: its itemID, or "itemID:suffix" for one version of random-suffix gear
local removedAt = {} -- key -> GetTime() the buy flow found nothing left to buy
local livePrice = {} -- key -> the price the buy flow saw live (newer than the scan's)
local suffixNames = {} -- "itemID:suffix" -> "of the Eagle", once the game has sent the version's name

-- A random-suffix version's suffix ("of the Eagle"), from its full name minus the item's own; nil until the
-- game has sent the name (ITEM_KEY_ITEM_INFO_RECEIVED). Also returns the full name.
local function SuffixName(key, itemKey, baseName)
  local known = suffixNames[key]
  if known then
    return known[1], known[2]
  end
  local keyInfo = C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(itemKey)
  local full = keyInfo and keyInfo.itemName
  if not (full and baseName) then
    return nil, full
  end
  local suffix = full:sub(1, #baseName) == baseName and strtrim(full:sub(#baseName + 1)) or full
  if suffix == "" then
    suffix = nil
  end
  suffixNames[key] = { suffix, full }
  return suffix, full
end

-- Upgrades --------------------------------------------------------------------------------------
-- "Upgrades only" (gearUpgradesOnly): better than what this character wears in that slot, judged by the best
-- of what's installed:
--   1. Forever Leveling BiS (by Timearc), through its public API ForeverLevelingBiS_API, which any add-on may
--      call (its terms; nothing of it is copied here): the item's gain over the worn gear in its score
--      points, for the main spec picked in it (/bis), then for each off spec set up in it (its API's version 4),
--      which it compares with the best of what's worn and carried unless told otherwise. Gear wearable only at a
--      higher level gets its "later" gain. An upgrade gains at least its UPGRADE_GAIN, as its own green bag arrow.
--   2. Polestar: its own verdict (Polestar.Gear.CompareToEquipped, which its header documents: the item's
--      stats under its weights for your class and spec, against the worn piece), and its gain.
--   3. Neither: a higher item level than the worn piece (the weaker of two rings or trinkets, the main hand
--      for a two-hander), or an empty slot.
-- Random-suffix gear is asked about with its version's link, so its "of the Eagle" stats count.

local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
  INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
  INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 },
  INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local function EquippedLevel(slot)
  local link = GetInventoryItemLink("player", slot)
  if not link then
    return 0
  end
  return (C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)) or 0
end

-- Forever Leveling BiS's API, when installed (version 2 and later have GetGain).
local function FLB()
  local api = _G.ForeverLevelingBiS_API
  if type(api) == "table" and (tonumber(api.version) or 1) >= 2 and type(api.GetGain) == "function" then
    return api
  end
end
Gear.HasFLB = function() return FLB() ~= nil end

local function Polestar()
  local gear = type(_G.Polestar) == "table" and _G.Polestar.Gear
  if type(gear) == "table" and type(gear.CompareToEquipped) == "function"
    and (type(gear.IsEnabled) ~= "function" or gear.IsEnabled()) then
    return gear
  end
end

function Gear.UpgradeSource()
  if FLB() then
    return "Forever Leveling BiS"
  elseif Polestar() then
    return "Polestar"
  end
  return "item level"
end

-- Its answers change with gear, level, spec and weights: the list is checked again then.
local listening = false
local function ListenToFLB(api)
  if not listening and type(api.OnChanged) == "function" then
    listening = true
    pcall(api.OnChanged, function()
      Gear.RebuildSoon()
    end)
  end
end

-- An item's link, for a random-suffix version that version's, with its stats (Gear.VersionLinkFor). A suffix our
-- table doesn't have gets the plain item's stats. Nil while the game hasn't loaded it: the plain item's link would
-- have none of the version's stats.
local function VersionLink(itemID, suffix, info)
  if suffix then
    local link, known = Gear.VersionLinkFor({ itemID = itemID, itemSuffix = suffix })
    if not link and not known then
      _, link = GetItemInfo(("item:%d::::::%d"):format(itemID, suffix))
    end
    return link
  end
  local _, link = GetItemInfo(itemID)
  return link or info.link
end

-- The off specs set up in Forever Leveling BiS: { line = its number in the API, label = icon and name, icon }.
-- Read again for every list (Gear.Rebuild), as the numbers change when the player edits them.
local offSpecs
local function OffSpecs(api)
  if not offSpecs then
    offSpecs = {}
    if (tonumber(api.version) or 1) >= 4 and type(api.GetSpecLines) == "function" then
      local ok, lines = pcall(api.GetSpecLines)
      for i = 2, ok and type(lines) == "table" and #lines or 0 do
        offSpecs[#offSpecs + 1] = { line = i, label = lines[i].label or lines[i].spec, icon = lines[i].icon }
      end
    end
  end
  return offSpecs
end

-- For the Upgrades only tooltip: each off spec's label and how many items on the list are upgrades for it alone.
-- Nil without Forever Leveling BiS.
function Gear.OffSpecCounts()
  local api = FLB()
  if not api then
    return nil
  end
  local counts = {}
  for i, spec in ipairs(OffSpecs(api)) do
    counts[i] = { label = spec.label, count = 0 }
    for _, deal in ipairs(VS.gear) do
      if deal.upgrade and deal.offSpec and deal.offSpec.line == spec.line then
        counts[i].count = counts[i].count + 1
      end
    end
  end
  return counts
end

-- What an item gains a spec (line: an off spec's number, nil = the main spec) -> the gain in points and whether
-- that's for later, once this character can wear it; nil when the spec can't use it; or "pending" / "skip".
local function GainFor(api, link, line)
  local ok, gain, loading = pcall(api.GetGain, link, line)
  if not ok then
    return "skip"
  elseif loading == true then
    return "pending"
  elseif gain ~= nil then
    return tonumber(gain), false
  end
  -- not wearable now: its gain for when it can be (a level to reach)
  ok, gain, loading = pcall(api.GetGain, link, line, { later = true })
  if ok and loading == true then
    return "pending"
  end
  return ok and tonumber(gain) or nil, true
end

local function GainText(gain, later)
  return ("%+.1f points%s"):format(gain, later and ", once you can wear it" or "")
end

-- The main spec decides first; an off spec is only asked when it's no upgrade for that. Third result: the off
-- spec (OffSpecs) it's an upgrade for, nil for the main spec.
local function ByFLB(api, link, usableNow)
  ListenToFLB(api)
  local least = tonumber(api.UPGRADE_GAIN) or 0
  local function IsUpgrade(gain)
    return type(gain) == "number" and gain > 0 and gain >= least
  end
  local gain, later = GainFor(api, link)
  if gain == "skip" or gain == "pending" then
    return gain
  elseif IsUpgrade(gain) then
    return true, GainText(gain, later)
  end
  local waiting = false
  for _, spec in ipairs(OffSpecs(api)) do
    local offGain, offLater = GainFor(api, link, spec.line)
    if IsUpgrade(offGain) then
      return true, GainText(offGain, offLater), spec
    end
    waiting = waiting or offGain == "pending"
  end
  if waiting then
    return "pending"
  elseif gain then
    return false, GainText(gain, later)
  end
  -- no gain at all: not wearable for this spec, or armor its Armor type setting leaves out. Gear with a skill
  -- to learn first (Gear tab's "(learn)") gets no verdict either way.
  if usableNow then
    return false, "not for your spec in Forever Leveling BiS"
  end
  return nil
end

local function ByPolestar(polestar, link)
  local ok, result = pcall(polestar.CompareToEquipped, link)
  if not ok or type(result) ~= "table" then
    return "skip"
  end
  if result.pending then
    return "pending"
  end
  if result.empty then
    return true, "empty slot"
  end
  local text
  if result.delta and type(polestar.PointsText) == "function" then
    local shown, points = pcall(polestar.PointsText, result.delta, result.pct)
    text = shown and points or nil
  end
  return (result.delta or 0) > 0, text
end

local function ByItemLevel(info)
  local slots = SLOTS[info.equipLoc]
  if not slots then
    return true
  end
  local worn
  for _, slot in ipairs(slots) do
    local level = EquippedLevel(slot)
    worn = worn and math.min(worn, level) or level
  end
  if worn == 0 then
    return true, "empty slot"
  end
  local gain = info.itemLevel - worn
  return gain > 0, ("item level %+d"):format(gain)
end

-- Is it better than what's worn? -> true/false, "pending" while the answer waits on item data (a scan loads
-- thousands: with Upgrades only on, such gear stays hidden until it's answered, rather than showing for a
-- moment), or nil when there's no verdict (gear with a skill to learn first); the gain as text; and the off spec
-- it's for (ByFLB), nil when it's for the main one.
-- usableNow: this character can wear it once it reaches its level (no skill
-- to learn first).
local function UpgradeNow(itemID, suffix, info, usableNow)
  local link = VersionLink(itemID, suffix, info)
  local api = FLB()
  if api then
    if not link then
      return "pending"
    end
    local verdict, text, offSpec = ByFLB(api, link, usableNow)
    if verdict ~= "skip" then
      return verdict, text, offSpec
    end
  end
  local polestar = Polestar()
  if polestar then
    if not link then
      return "pending"
    end
    local verdict, text = ByPolestar(polestar, link)
    if verdict ~= "skip" then
      return verdict, text
    end
  end
  return ByItemLevel(info)
end

-- The last real answer per item (or version). Loading thousands of items at the end of a scan pushes gear out
-- of the client's item cache, so a fresh answer is "pending" again for a moment: the last one stands in until
-- it comes, rather than every row vanishing at once. Forgotten when the worn gear changes.
local verdicts = {} -- key -> { upgrade, text, off spec }

function Gear.Upgrade(itemID, suffix, info, usableNow)
  local key = suffix and (itemID .. ":" .. suffix) or itemID
  local upgrade, text, offSpec = UpgradeNow(itemID, suffix, info, usableNow)
  if upgrade == "pending" then
    local last = verdicts[key]
    if last then
      return last[1], last[2], last[3]
    end
    return "pending"
  end
  verdicts[key] = { upgrade, text, offSpec }
  return upgrade, text, offSpec
end

function Gear.ForgetVerdicts()
  wipe(verdicts)
end

-- The suffixes picked in the tab's Suffix filter (VendorSniperDB.gearSuffixes: name -> true), or nil = all.
function Gear.SuffixFilter()
  local picked = VS.GetSetting("gearSuffixes")
  return picked and next(picked) and picked or nil
end

-- Can this character use it? --------------------------------------------------------------------------
-- From the proficiencies the character knows: each armor type and weapon skill is a spell (learned with the
-- class, at a level, or from a weapon trainer). Where the game doesn't keep them as spells, nothing is left out.

-- cloth, leather, mail, plate, shield
local ARMOR_SPELLS = { [1] = 9078, [2] = 9077, [3] = 8737, [4] = 750, [6] = 9116 }
local RELIC_CLASSES = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }           -- librams, idols, totems
local WEAPON_SPELLS = {
  [0] = 196, [1] = 197, [2] = 264, [3] = 266, [4] = 198, [5] = 199, [6] = 200, [7] = 201, [8] = 202,
  [10] = 227, [13] = 15590, [15] = 1180, [16] = 2567, [18] = 5011, [19] = 5009,
} -- axes, bows, guns, maces, polearms, swords, staves, fist weapons, daggers, thrown, crossbows, wands
-- The skill line of each weapon skill (the IDs of Blizzard's Skills window). A trained skill counts by its spell or
-- by its skill line, in case the game doesn't list the spell: a player reported one-handed swords on a mage (Dec
-- 2026). Fist weapons share theirs with Unarmed, which everyone has, so for them only the spell counts.
local WEAPON_SKILL_LINES = {
  [0] = 44, [1] = 172, [2] = 45, [3] = 46, [4] = 54, [5] = 160, [6] = 229, [7] = 43, [8] = 55, [10] = 136,
  [15] = 173, [16] = 176, [18] = 226, [19] = 228,
}
local DUAL_WIELD = 674
local CLOTH = 9078

local Knows = IsPlayerSpell or (C_SpellBook and C_SpellBook.IsSpellKnown)

-- True when this client tracks proficiencies as spells (every class knows Cloth).
local function CanTell()
  return Knows and Knows(CLOTH) and true or false
end
Gear.CanTellUsable = CanTell

local function KnowsWeapon(subclassID)
  local spell, line = WEAPON_SPELLS[subclassID], WEAPON_SKILL_LINES[subclassID]
  if not spell or Knows(spell) then
    return true
  end
  if line and C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then
    local ok, skill = pcall(C_SkillInfo.GetSkillLineInfoByID, line)
    return ok and type(skill) == "table" and (tonumber(skill.rank) or 0) > 0
  end
  return false
end

-- What each class can learn on Forever, and where. Weapons (item subclasses) a class can train; Forever lets
-- rogues use one-handed axes and druids polearms. Mail (3) or plate (4) is learned from the class trainer at
-- level 40; Dual Wield from the class trainer at a level (shamans get it from a talent). Weapon skills come
-- from the weapon masters in the capitals (polearms from level 20). Checked against Polestar's notes on
-- Forever's trainers (the facts only).
local CLASS_WEAPONS = {
  WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 },
  PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
  HUNTER = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },
  ROGUE = { 0, 2, 3, 4, 7, 13, 15, 16, 18 },
  PRIEST = { 4, 10, 15, 19 },
  SHAMAN = { 0, 1, 4, 5, 10, 13, 15 },
  MAGE = { 7, 10, 15, 19 },
  WARLOCK = { 7, 10, 15, 19 },
  DRUID = { 4, 5, 6, 10, 13, 15 },
}
local ARMOR_AT_40 = { WARRIOR = 4, PALADIN = 4, HUNTER = 3, SHAMAN = 3 }
local DUAL_WIELD_AT = { WARRIOR = 20, HUNTER = 20, ROGUE = 10 }
local WEAPON_NAMES = {
  [0] = "One-Handed Axes", [1] = "Two-Handed Axes", [2] = "Bows", [3] = "Guns", [4] = "One-Handed Maces",
  [5] = "Two-Handed Maces", [6] = "Polearms", [7] = "One-Handed Swords", [8] = "Two-Handed Swords", [10] = "Staves",
  [13] = "Fist Weapons", [15] = "Daggers", [16] = "Thrown", [18] = "Crossbows", [19] = "Wands",
}
local ARMOR_NAMES = { [3] = "Mail", [4] = "Plate Mail" }
local WEAPON_MASTERS = {
  Alliance = {
    { "Woo Ping", "Stormwind", { 6, 7, 8, 10, 15, 18 } },
    { "Buliwyf Stonehand", "Ironforge", { 0, 1, 3, 4, 5, 13 } },
    { "Bixi Wobblebonk", "Ironforge", { 15, 16, 18 } },
    { "Ilyenia Moonfire", "Darnassus", { 2, 10, 13, 15, 16 } },
  },
  Horde = {
    { "Hanashi", "Orgrimmar", { 0, 1, 2, 10, 16 } },
    { "Sayoc", "Orgrimmar", { 0, 1, 2, 13, 15, 16 } },
    { "Ansekhwa", "Thunder Bluff", { 3, 4, 5, 10 } },
    { "Archibald", "Undercity", { 6, 7, 8, 15, 18 } },
  },
}
local POLEARM_LEVEL = 20

local function Has(list, value)
  for _, entry in ipairs(list or {}) do
    if entry == value then
      return true
    end
  end
  return false
end

-- Where to learn a weapon skill: "Woo Ping (Stormwind)", the masters of your side that teach it.
local function WeaponMasters(subclassID)
  local where = {}
  local faction = UnitFactionGroup("player")
  for side, masters in pairs(WEAPON_MASTERS) do
    if not faction or faction == side or not WEAPON_MASTERS[faction] then
      for _, master in ipairs(masters) do
        if Has(master[3], subclassID) then
          where[#where + 1] = ("%s (%s)"):format(master[1], master[2])
        end
      end
    end
  end
  return #where > 0 and table.concat(where, " or ") or "a weapon master"
end

-- A skill learned at a level is too far off when that level is more than LEVELS_ABOVE away, unless the item needs
-- that level anyway: a level 20 shaman has no use for level 22 mail, which can't be worn before 40.
local function TooEarly(learnedAt, level, reqLevel)
  return learnedAt > level + LEVELS_ABOVE and (reqLevel or 0) < learnedAt
end

-- -> usable now, and when not: how this character can learn to use it (text), or nil when it never can; and
-- whether that's still too many levels away (Usable only leaves it out then).
local function Usable(classID, subclassID, equipLoc, reqLevel)
  if not CanTell() then
    return true
  end
  local class = select(2, UnitClass("player"))
  local level = UnitLevel("player") or 1
  if classID == ARMOR then
    local relic = RELIC_CLASSES[subclassID]
    if relic then
      return class == relic
    end
    local spell = ARMOR_SPELLS[subclassID]
    if not spell or Knows(spell) then
      return true
    end
    if ARMOR_AT_40[class] and subclassID <= ARMOR_AT_40[class] and ARMOR_NAMES[subclassID] then
      return false, ("Learn %s from your class trainer%s."):format(ARMOR_NAMES[subclassID],
        level < 40 and " at level 40" or ""), TooEarly(40, level, reqLevel)
    end
    return false
  end
  if not KnowsWeapon(subclassID) then
    if not (class and Has(CLASS_WEAPONS[class], subclassID)) then
      return false
    end
    local from = subclassID == 6 and level < POLEARM_LEVEL and (" at level " .. POLEARM_LEVEL) or ""
    return false, ("Learn %s from %s%s."):format(WEAPON_NAMES[subclassID] or "it", WeaponMasters(subclassID), from),
      subclassID == 6 and TooEarly(POLEARM_LEVEL, level, reqLevel)
  end
  if equipLoc == "INVTYPE_WEAPONOFFHAND" and not Knows(DUAL_WIELD) then
    if DUAL_WIELD_AT[class] then
      return false, ("Learn Dual Wield from your class trainer%s."):format(level < DUAL_WIELD_AT[class]
        and (" at level " .. DUAL_WIELD_AT[class]) or ""), TooEarly(DUAL_WIELD_AT[class], level, reqLevel)
    elseif class == "SHAMAN" then
      return false, "Needs the Dual Wield talent."
    end
    return false
  end
  return true
end

-- Whether the Usable only setting lets it be listed: usable, or learnable soon.
local function Allowed(usable, learn, early)
  return usable or (learn and not early) or not VS.GetSetting("gearUsableOnly")
end

-- Settings ---------------------------------------------------------------------------------------

-- The required levels listed: what you set, or your level -5 to +5.
function Gear.LevelRange()
  local level = UnitLevel("player") or 1
  local from = VS.GetSetting("gearLevelFrom") or math.max(1, level - LEVELS_BELOW)
  local to = VS.GetSetting("gearLevelTo") or (level + LEVELS_ABOVE)
  return from, to, VS.GetSetting("gearLevelFrom") == nil
end

-- The most an item may cost: its vendor price plus the allowance.
function Gear.MaxPay(sellPrice)
  local flat = VS.GetSetting("gearOverFlat") or 0
  local percent = VS.GetSetting("gearOverPercent") or 0
  return sellPrice + math.max(flat, math.floor(sellPrice * percent / 100))
end

-- Sorting ----------------------------------------------------------------------------------------

Gear.SORTS = {
  reqLevel = function(deal) return deal.reqLevel end,
  itemLevel = function(deal) return deal.itemLevel end,
  price = function(deal) return deal.price end,
  over = function(deal) return deal.price - deal.sellPrice end, -- what it costs above vendor price
}

local function SortGear(list)
  local key = VS.GetSetting("gearSort") or "reqLevel"
  local KeyOf = Gear.SORTS[key] or Gear.SORTS.reqLevel
  local descending = VS.GetSetting("gearSortDescending")
  table.sort(list, function(a, b)
    local x, y = KeyOf(a), KeyOf(b)
    if x ~= y then
      if descending then
        return x > y
      end
      return x < y
    end
    -- then the least over vendor price, then the highest item level
    local overA, overB = a.price - a.sellPrice, b.price - b.sellPrice
    if overA ~= overB then
      return overA < overB
    end
    if a.itemLevel ~= b.itemLevel then
      return a.itemLevel > b.itemLevel
    end
    if a.itemID ~= b.itemID then
      return a.itemID < b.itemID
    end
    -- the versions of one item ("of the Eagle", "of the Owl") tie on everything above: always the same order,
    -- so rows don't swap places between refreshes
    if (a.suffix or 0) ~= (b.suffix or 0) then
      return (a.suffix or 0) < (b.suffix or 0)
    end
    return (a.via == "craft" and 1 or 0) < (b.via == "craft" and 1 or 0)
  end)
end

-- Building the list ------------------------------------------------------------------------------

local function SlotText(equipLoc, classID, subclassID, subType)
  if classID == WEAPON then
    return subType or ""
  end
  local slot = _G[equipLoc] or ""
  if ARMOR_SPELLS[subclassID] and subclassID ~= 6 and subType then
    return ("%s, %s"):format(slot, subType)
  end
  return slot
end

-- What never changes about an item, looked up once: false when it isn't wearable gear with a vendor price,
-- nil while the client hasn't loaded it. A scan loads more items than the client's cache holds, so each one is
-- looked up as it loads (SCAN_ITEM): by the end of the scan it may be gone again.
local static = {}
local function Static(itemID)
  local known = static[itemID]
  if known ~= nil then
    return known
  end
  local name, link, quality, itemLevel, reqLevel, _, subType, _, equipLoc, _, sellPrice, classID, subclassID =
    GetItemInfo(itemID)
  if not name then
    return nil
  end
  -- grey (poor) gear is never worth wearing
  if (classID ~= WEAPON and classID ~= ARMOR) or not equipLoc or equipLoc == "" or NOT_GEAR[equipLoc]
    or (sellPrice or 0) <= 0 or (quality or 1) < 1 then
    static[itemID] = false
    return false
  end
  known = { classID = classID, subclassID = subclassID, equipLoc = equipLoc, reqLevel = reqLevel or 0,
    itemLevel = itemLevel or 0, sellPrice = sellPrice, slot = SlotText(equipLoc, classID, subclassID, subType),
    name = name, link = link, quality = quality }
  static[itemID] = known
  return known
end
VS.On("SCAN_ITEM", Static)

-- Gear your characters can craft, in the level range: itemID -> { cost (per item), crafter, profession,
-- output, name, reagents }, the cheapest crafter for each (this character first when it costs the same).
-- Recipes with a reagent that has no price are left out; the second value counts them (items, not recipes).
local function Crafts(from, to)
  local crafts, unpriced = {}, {}
  local me = VS.Recipes.CharacterKey()
  for key, character in pairs(VendorSniperDB.characters or {}) do
    for professionName, profession in pairs(character.professions or {}) do
      for _, recipe in pairs(profession.recipes or {}) do
        local info = recipe.output and Static(recipe.output)
        if info == nil and recipe.output then
          C_Item.RequestLoadItemDataByID(recipe.output) -- listed once it loads (GET_ITEM_INFO_RECEIVED)
        end
        if info and info.reqLevel >= from and info.reqLevel <= to and (recipe.made or 0) > 0 then
          local cost, reagents = 0, {}
          for _, reagent in ipairs(recipe.reagents or {}) do
            local price, source = VS.Prices.Cheapest(reagent.itemID)
            if not price then
              cost = nil
              unpriced[recipe.output] = true
              break
            end
            cost = cost + price * reagent.quantity
            reagents[#reagents + 1] = { itemID = reagent.itemID, quantity = reagent.quantity, price = price,
              source = source }
          end
          local each = cost and math.floor(cost / recipe.made + 0.5)
          local known = crafts[recipe.output]
          if each and (not known or each < known.cost or (each == known.cost and key == me)) then
            crafts[recipe.output] = { cost = each, crafter = key:match("^[^-]+") or key, mine = key == me,
              profession = professionName, output = recipe.output, name = recipe.name, reagents = reagents }
          end
        end
      end
    end
  end
  local missing = 0
  for itemID in pairs(unpriced) do
    if not crafts[itemID] then
      missing = missing + 1
    end
  end
  return crafts, missing
end

-- A crafted deal (see the notes at the top). onSale: how many are on the auction house, at any price.
local function CraftDeal(itemID, info, craft, maxPay, usable, onSale)
  local deal = craftDeals[itemID] or { itemID = itemID }
  local name, link, quality = GetItemInfo(itemID)
  deal.name, deal.link, deal.quality = name or info.name, link or info.link, quality or info.quality
  deal.icon = C_Item.GetItemIconByID(itemID)
  deal.sellPrice, deal.worth, deal.value = info.sellPrice, info.sellPrice, maxPay
  deal.price, deal.onSale, deal.profit = craft.cost, onSale or 0, info.sellPrice - craft.cost
  deal.via, deal.craft = "craft", craft
  deal.reqLevel, deal.itemLevel = info.reqLevel, info.itemLevel
  deal.equipLoc, deal.slot, deal.usable = info.equipLoc, info.slot, usable
  return deal
end

-- replaced = the buy flow should start over from the top of the list.
function Gear.Rebuild(replaced)
  offSpecs = nil
  local scan = VS.Scan.Current()
  local list = {}
  local from, to = Gear.LevelRange()
  local crafts, unpriced = {}, 0
  if VS.GetSetting("gearIncludeCrafts") then
    crafts, unpriced = Crafts(from, to)
  end
  local byItem = {} -- itemID -> the place in list of its cheapest row
  local picked = Gear.SuffixFilter()
  local upgradesOnly = VS.GetSetting("gearUpgradesOnly")
  local seen = {} -- suffix names of the versions in range and price, for the Suffix filter's menu
  if scan then
    local keep = {}
    -- one row per item, or per version of random-suffix gear ("of the Eagle"): its stats are in the suffix,
    -- so each version is listed, named and bought (the Buy button searches that version only) on its own
    local function Add(itemID, item, info, version, suffix)
      local key = suffix and (itemID .. ":" .. suffix) or itemID
      if (removedAt[key] or 0) >= scan.startedAt then
        return
      end
      local price = livePrice[key] or version.price
      local maxPay = Gear.MaxPay(info.sellPrice)
      if price > maxPay then
        return
      end
      -- gear this character can learn to use soon (a weapon skill, plate at 40) stays, marked with where to learn it
      local usable, learn, early = Usable(info.classID, info.subclassID, info.equipLoc, info.reqLevel)
      if not Allowed(usable, learn, early) then
        return
      end
      local name, link, quality = GetItemInfo(itemID)
      if not name then
        name, link, quality = info.name, info.link, info.quality -- it left the client's cache
      end
      local suffixName, fullName
      if suffix then
        suffixName, fullName = SuffixName(key, version.itemKey, name)
        if suffixName then
          seen[suffixName] = true
        end
        -- only gear with a suffix is filtered; a version whose name hasn't arrived yet can't be matched, so
        -- it's left out until it has (ITEM_KEY_ITEM_INFO_RECEIVED rebuilds the list)
        if picked and not (suffixName and picked[suffixName]) then
          return
        end
      end
      local upgrade, upgradeText, offSpec = Gear.Upgrade(itemID, suffix, info, usable)
      if upgradesOnly and (upgrade == false or upgrade == "pending") then
        return
      end
      if upgrade == "pending" then
        upgrade = nil
      end
      local deal = deals[key] or { itemID = itemID, key = key }
      keep[key] = deal
      deal.upgrade, deal.upgradeText, deal.offSpec = upgrade, upgradeText, offSpec
      if deal.price ~= price then
        deal.buyUnits, deal.totalProfit = nil, nil
      end
      deal.itemKey, deal.link, deal.quality, deal.name = version.itemKey, link, quality, name
      deal.suffix, deal.suffixName, deal.keyName, deal.exactKey = suffix, suffixName, fullName, suffix ~= nil
      deal.icon = C_Item.GetItemIconByID(itemID)
      deal.sellPrice, deal.worth, deal.value = info.sellPrice, info.sellPrice, maxPay
      deal.price, deal.onSale, deal.profit = price, version.onSale, info.sellPrice - price
      deal.via, deal.stackable = "gear", false
      deal.reqLevel, deal.itemLevel = info.reqLevel, info.itemLevel
      deal.equipLoc, deal.slot, deal.usable, deal.learn = info.equipLoc, info.slot, usable, learn
      deal.craft = crafts[itemID] -- crafting it, for the tooltip (dearer than buying, or it replaces this)
      list[#list + 1] = deal
      if not byItem[itemID] or price < list[byItem[itemID]].price then
        byItem[itemID] = #list
      end
    end
    for _, itemID in ipairs(scan.order) do
      local item = scan.items[itemID]
      local info = item and Static(itemID)
      if info and info.reqLevel >= from and info.reqLevel <= to then
        if item.versions then
          for suffix, version in pairs(item.versions) do
            Add(itemID, item, info, version, suffix)
          end
        else
          Add(itemID, item, info, item, nil)
        end
      end
    end
    deals = keep
  end
  -- crafted: listed when the materials cost no more than the allowance, and less than buying one. Why the
  -- others aren't is counted for the tab (Gear.craftStats), with the one closest to fitting.
  local keepCrafts = {}
  local stats = { inRange = 0, listed = 0, tooDear = 0, cheaperToBuy = 0, unusable = 0, notUpgrade = 0,
    unpriced = unpriced }
  for itemID, craft in pairs(crafts) do
    local info = Static(itemID)
    local maxPay = info and Gear.MaxPay(info.sellPrice)
    local usable, learn, early
    if info then
      usable, learn, early = Usable(info.classID, info.subclassID, info.equipLoc, info.reqLevel)
    end
    local place = byItem[itemID]
    local upgrade, upgradeText, offSpec
    if info then
      upgrade, upgradeText, offSpec = Gear.Upgrade(itemID, nil, info, usable)
    end
    if info then
      stats.inRange = stats.inRange + 1
      if not Allowed(usable, learn, early) then
        stats.unusable = stats.unusable + 1
      elseif upgradesOnly and (upgrade == false or upgrade == "pending") then
        stats.notUpgrade = stats.notUpgrade + 1
      elseif craft.cost > maxPay then
        stats.tooDear = stats.tooDear + 1
        local over = (craft.cost - info.sellPrice) / info.sellPrice
        if not stats.closest or over < stats.closest.over then
          stats.closest = { itemID = itemID, name = GetItemInfo(itemID) or craft.name, over = over, cost = craft.cost,
            sellPrice = info.sellPrice }
        end
      elseif place and craft.cost >= list[place].price then
        stats.cheaperToBuy = stats.cheaperToBuy + 1
      else
        stats.listed = stats.listed + 1
      end
    end
    local notUpgrade = upgradesOnly and (upgrade == false or upgrade == "pending")
    if info and craft.cost <= maxPay and Allowed(usable, learn, early) and not notUpgrade
      and (not place or craft.cost < list[place].price) then
      local item = scan and scan.items[itemID]
      local deal = CraftDeal(itemID, info, craft, maxPay, usable, item and item.onSale)
      deal.upgrade, deal.upgradeText, deal.learn = upgrade ~= "pending" and upgrade or nil, upgradeText, learn
      deal.offSpec = offSpec
      keepCrafts[itemID] = deal
      if place then
        list[place] = deal -- cheaper to craft than to buy
      else
        list[#list + 1] = deal
      end
    end
  end
  craftDeals = keepCrafts
  Gear.craftStats = VS.GetSetting("gearIncludeCrafts") and stats or nil
  local suffixes = {}
  for suffixName in pairs(seen) do
    suffixes[#suffixes + 1] = suffixName
  end
  for suffixName in pairs(picked or {}) do
    if not seen[suffixName] then
      suffixes[#suffixes + 1] = suffixName -- picked, though none is on sale right now
    end
  end
  table.sort(suffixes)
  Gear.suffixes = suffixes
  SortGear(list)
  local buyable = {}
  for _, deal in ipairs(list) do
    if deal.via ~= "craft" then
      buyable[#buyable + 1] = deal
    end
  end
  VS.gear, VS.gearBuyable = list, buyable
  VS.Fire("GEAR_CHANGED", replaced)
  Gear.QueueVersions(list)
end

-- /vsnipe gear [type]: the gear in the level range counted by what keeps it out of the Gear tab (the filters
-- in the order the tab applies them), with a few examples, printed to chat (for checking the add-on). With a
-- type ("plate", "staves", "neck"...), the gear whose Type column contains it; without, every random-suffix
-- version, with examples of the suffixes picked in the Suffix filter.
function Gear.Report(filter)
  local scan = VS.Scan.Current()
  if not scan then
    VS.Print("gear: no scan yet.")
    return
  end
  filter = filter and strtrim(filter):lower() or ""
  local from, to = Gear.LevelRange()
  local picked = Gear.SuffixFilter()
  local upgradesOnly = VS.GetSetting("gearUpgradesOnly")
  local counts = { inRange = 0, price = 0, usable = 0, noName = 0, suffix = 0, pending = 0, upgrade = 0, shown = 0 }
  local examples = 0
  local function Check(itemID, info, version, suffix, name)
    counts.inRange = counts.inRange + 1
    local suffixName, fullName
    if suffix then
      suffixName, fullName = SuffixName(itemID .. ":" .. suffix, version.itemKey, name)
    end
    local usable, learn, early = Usable(info.classID, info.subclassID, info.equipLoc, info.reqLevel)
    local maxPay = Gear.MaxPay(info.sellPrice)
    local reason
    if version.price > maxPay then
      reason = "price"
    elseif not Allowed(usable, learn, early) then
      reason = "usable"
    elseif suffix and picked and not suffixName then
      reason = "noName"
    elseif suffix and picked and not picked[suffixName] then
      reason = "suffix"
    end
    local upgrade, text
    if not reason then
      upgrade, text = Gear.Upgrade(itemID, suffix, info, usable)
      if upgradesOnly and upgrade == "pending" then
        reason = "pending"
      elseif upgradesOnly and upgrade == false then
        reason = "upgrade"
      else
        reason = "shown"
      end
    end
    counts[reason] = counts[reason] + 1
    local example = filter ~= "" or not picked or (suffixName and picked[suffixName])
    if example and examples < 6 then
      examples = examples + 1
      VS.Print("gear: %s (%s, level %d) - %s, price %s / max %s, usable %s%s, upgrade %s (%s)",
        tostring(fullName or name), info.slot, info.reqLevel, reason, VS.FormatMoney(version.price),
        VS.FormatMoney(maxPay), tostring(usable), learn and (" (" .. learn .. ")") or "", tostring(upgrade),
        tostring(text))
    end
  end
  for _, itemID in ipairs(scan.order) do
    local item = scan.items[itemID]
    local info = item and Static(itemID)
    if info and info.reqLevel >= from and info.reqLevel <= to then
      local name = GetItemInfo(itemID) or info.name
      if filter ~= "" then
        if info.slot:lower():find(filter, 1, true) then
          if item.versions then
            for suffix, version in pairs(item.versions) do
              Check(itemID, info, version, suffix, name)
            end
          else
            Check(itemID, info, item, nil, name)
          end
        end
      elseif item.versions then
        for suffix, version in pairs(item.versions) do
          Check(itemID, info, version, suffix, name)
        end
      end
    end
  end
  VS.Print("gear: levels %d-%d, %d %s: %d over Pay up to, %d unusable, %d name not loaded, %d other suffixes, %d"
    .. " upgrade pending, %d not upgrades, %d shown. Upgrades by %s.", from, to, counts.inRange,
    filter ~= "" and ("\"" .. filter .. "\" items") or "suffixed versions", counts.price, counts.usable,
    counts.noName, counts.suffix, counts.pending, counts.upgrade, counts.shown, Gear.UpgradeSource())
end

-- Rebuilt at most twice a second while scan pages arrive, and only while someone looks at it.
local pending = false
local watching = false
function Gear.RebuildSoon()
  if pending or not watching then
    return
  end
  pending = true
  C_Timer.After(0.5, function()
    pending = false
    if watching then
      Gear.Rebuild()
    end
  end)
end

-- The Gear tab tells us when it's shown: the list is kept up to date only then.
function Gear.SetWatching(on)
  watching = on
  if on then
    Gear.Rebuild(true)
  end
end

-- Random-suffix versions' stats ("of the Eagle") -------------------------------------------------------------
-- A version's stats are in extra data in its item link. The scan's item key (item ID, level, suffix number) only
-- gives its name, so the auction group's tooltip says "Items in this group may vary in stats and appearance". Our
-- table has that data (GearSuffixes.lua), so its link can be made without asking the server.
-- The rest is for gear the table doesn't have, such as a new patch's: after each list build, those versions are
-- searched for in the background, one at a time while the Gear tab is open and nothing else is searching (a scan,
-- sniping, a buy), and each one's first listing's link is kept for the session; so is one from any other search
-- for a version (selecting a row searches for it, even during a scan). Pointing at such a row searches for
-- nothing: its tooltip says to select it. GEAR_VERSION_LINK ("itemID:suffix") fires when a link arrives.
local QUEUE_MAX = 60   -- versions queued per list build, from the top of the list
local TRIES = 2        -- searches per version before giving up on it (until /reload)
local SEARCH_TIMEOUT = 5
local versionLinks = {} -- deal key -> the version's real link
local fetchQueue, queued, tried = {}, {}, {}
local fetching -- the version being searched for: { key, itemKey }
local retryPending = false

-- A version's link, with its stats: a listing's own when one was seen, else one made from our table. itemKey: its
-- auction house item key. Nil while the game hasn't loaded the item, then with its item string as the second
-- result (enough for a tooltip); nil alone when the table doesn't have it. Vendor Deals uses it too.
function Gear.VersionLinkFor(itemKey)
  local suffix = itemKey.itemSuffix or 0
  local real = versionLinks[itemKey.itemID .. ":" .. suffix]
  if real then
    return real, real
  end
  local bonus = VS.GearSuffixes.Bonus(itemKey.itemID, suffix)
  if bonus then
    local item = ("item:%d::::::::::::1:%d"):format(itemKey.itemID, bonus)
    local _, link = GetItemInfo(item)
    return link, item
  end
end

-- True while a version is being searched for (Prices.lua leaves these searches out of its price refresh).
function Gear.IsFetchingVersion()
  return fetching ~= nil
end

local function SameItemKey(a, b)
  return a and b and a.itemID == b.itemID and (a.itemSuffix or 0) == (b.itemSuffix or 0)
    and (a.itemLevel or 0) == (b.itemLevel or 0)
end

local function CanFetch()
  return watching and AuctionHouseFrame and AuctionHouseFrame:IsShown()
    and C_AuctionHouse.IsThrottledMessageSystemReady() and not VS.Scan.IsBusy() and not VS.Shop.IsSniping()
    and VS.Buy.GetState() ~= VS.Buy.SEARCHING
end

local function Queue(deal, first)
  local key = deal.key
  if not deal.suffix or not deal.itemKey or deal.via == "craft" or versionLinks[key]
    or VS.GearSuffixes.Bonus(deal.itemKey.itemID, deal.suffix) or (tried[key] or 0) >= TRIES then
    return false
  end
  if queued[key] then
    if first then
      for i, entry in ipairs(fetchQueue) do
        if entry.key == key then
          table.insert(fetchQueue, 1, table.remove(fetchQueue, i))
          break
        end
      end
    end
    return true
  end
  local entry = { key = key, itemKey = deal.itemKey }
  if first then
    table.insert(fetchQueue, 1, entry)
  else
    fetchQueue[#fetchQueue + 1] = entry
  end
  queued[key] = true
  return true
end

local function Pump()
  if fetching or #fetchQueue == 0 then
    return
  end
  if not CanFetch() then
    -- busy or throttled: look again soon, while there's a reason to
    if not retryPending and watching and AuctionHouseFrame and AuctionHouseFrame:IsShown() then
      retryPending = true
      C_Timer.After(1, function()
        retryPending = false
        Pump()
      end)
    end
    return
  end
  local entry = table.remove(fetchQueue, 1)
  queued[entry.key] = nil
  if versionLinks[entry.key] then
    return Pump()
  end
  tried[entry.key] = (tried[entry.key] or 0) + 1
  fetching = entry
  C_AuctionHouse.SendSearchQuery(entry.itemKey, { { sortOrder = Enum.AuctionHouseSortOrder.Buyout,
    reverseSort = false } }, false)
  C_Timer.After(SEARCH_TIMEOUT, function()
    if fetching == entry then
      fetching = nil -- no answer: it goes to the back of the line, if it has a try left
      Queue({ key = entry.key, itemKey = entry.itemKey, suffix = entry.itemKey.itemSuffix })
      Pump()
    end
  end)
end

-- The versions a list build shows, from the top, up to QUEUE_MAX.
function Gear.QueueVersions(list)
  local count = 0
  for _, deal in ipairs(list) do
    if count >= QUEUE_MAX then
      break
    end
    if Queue(deal) then
      count = count + 1
    end
  end
  Pump()
end

local versionEvents = CreateFrame("Frame")
VS.SafeRegister(versionEvents, "ITEM_SEARCH_RESULTS_UPDATED")
VS.SafeRegister(versionEvents, "AUCTION_HOUSE_CLOSED")
-- Keeps the link from any search results for a version, whoever searched: the background fetch, the Buy
-- button (clicking a row searches for that version, even while a scan runs) or the auction house's own tabs.
local function Keep(itemKey, count)
  local suffix = itemKey and itemKey.itemSuffix or 0
  if suffix == 0 then
    return
  end
  local key = itemKey.itemID .. ":" .. suffix
  if versionLinks[key] then
    return
  end
  for index = 1, count do
    local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
    if result and result.itemLink then
      versionLinks[key] = result.itemLink
      VS.Fire("GEAR_VERSION_LINK", key)
      return
    end
  end
end

versionEvents:SetScript("OnEvent", function(_, event, itemKey)
  if event == "AUCTION_HOUSE_CLOSED" then
    fetching, fetchQueue = nil, {}
    wipe(queued)
    return
  end
  local count = itemKey and C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
  Keep(itemKey, count)
  if not fetching or not SameItemKey(itemKey, fetching.itemKey) then
    return
  end
  if count == 0 and not (C_AuctionHouse.HasFullItemSearchResults
    and C_AuctionHouse.HasFullItemSearchResults(itemKey)) then
    return -- not in yet
  end
  fetching = nil
  C_Timer.After(0.2, Pump)
end)

-- The list the Buy button works on while the Gear tab is open (see Buy.UseList).
local function Drop(list, deal)
  for i, other in ipairs(list) do
    if other == deal then
      table.remove(list, i)
      return
    end
  end
end

Gear.LIST = {
  list = function() return VS.gearBuyable end,
  remove = function(deal)
    removedAt[deal.key or deal.itemID] = GetTime()
    deals[deal.key or deal.itemID] = nil
    Drop(VS.gear, deal)
    Drop(VS.gearBuyable, deal)
    VS.Fire("GEAR_CHANGED")
  end,
  update = function(deal)
    livePrice[deal.key or deal.itemID] = deal.price
    SortGear(VS.gear)
    SortGear(VS.gearBuyable)
    VS.Fire("GEAR_CHANGED")
  end,
  minProfit = function() return 0 end, -- anything up to the deal's value (vendor price + allowance)
  event = "GEAR_CHANGED",
}

-- A new scan's prices replace what the buy flow saw live.
VS.On("SCAN_CHANGED", function()
  local scan = VS.Scan.Current()
  if scan and scan ~= Gear.lastScan then
    Gear.lastScan = scan
    livePrice = {}
  end
end)
VS.On("DEALS_CHANGED", function(replaced)
  if replaced then
    if watching then
      Gear.Rebuild(true)
    end
  else
    Gear.RebuildSoon()
  end
end)
VS.On("SCAN_DONE", function()
  if watching then
    Gear.Rebuild(true)
  end
end)
VS.On("SETTINGS_CHANGED", function(key)
  if watching and type(key) == "string" and key:find("^gear") then
    Gear.Rebuild(true) -- the buy flow starts over from the new top of the list
  end
end)
-- leveling up moves the default level range, and may teach plate, mail or a weapon skill
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LEVEL_UP")
VS.SafeRegister(events, "LEARNED_SPELL_IN_TAB")
VS.SafeRegister(events, "SKILL_LINES_CHANGED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED") -- a crafted item's data arrived
VS.SafeRegister(events, "ITEM_KEY_ITEM_INFO_RECEIVED") -- a suffixed listing's name arrived
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED") -- what's an upgrade changed
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_EQUIPMENT_CHANGED" then
    Gear.ForgetVerdicts() -- what's an upgrade changed
  end
  if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_KEY_ITEM_INFO_RECEIVED"
    or event == "PLAYER_EQUIPMENT_CHANGED" then
    Gear.RebuildSoon()
  elseif watching then
    C_Timer.After(1, function() Gear.Rebuild() end)
  end
end)
-- new recipes seen in a profession window, or new prices
VS.On("CRAFTING_CHANGED", function() Gear.RebuildSoon() end)
VS.On("RECIPES_CHANGED", function() Gear.RebuildSoon() end)
VS.On("PRICES_UPDATED", function() Gear.RebuildSoon() end)
