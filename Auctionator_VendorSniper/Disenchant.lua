local _, VS = ...

-- What gear disenchants into, and what that's worth at Auctionator's prices.
--
-- Forever uses the classic-era enchanting materials. The table below is the classic-era disenchant table
-- (item level range -> materials with amounts and chances), written for this addon from the game's
-- published drop data, then checked band by band against Wowhead's Forever disenchant data (results that
-- players' Wowhead Client uploads, Dec 2026). Where Forever differs, the Forever result is used and the
-- comment says so. Chances are typical values; a single disenchant varies.

VS.Disenchant = {}
local Disenchant = VS.Disenchant

local GetItemInfo = C_Item.GetItemInfo

-- Materials
local STRANGE_DUST, SOUL_DUST, VISION_DUST, DREAM_DUST, ILLUSION_DUST = 10940, 11083, 11137, 11176, 16204
local LESSER_MAGIC, GREATER_MAGIC = 10938, 10939
local LESSER_ASTRAL, GREATER_ASTRAL = 10998, 11082
local LESSER_MYSTIC, GREATER_MYSTIC = 11134, 11135
local LESSER_NETHER, GREATER_NETHER = 11174, 11175
local LESSER_ETERNAL, GREATER_ETERNAL = 16202, 16203
local SMALL_GLIMMERING, LARGE_GLIMMERING = 10978, 11084
local SMALL_GLOWING, LARGE_GLOWING = 11138, 11139
local SMALL_RADIANT, LARGE_RADIANT = 11177, 11178
local SMALL_BRILLIANT, LARGE_BRILLIANT = 14343, 14344
local NEXUS_CRYSTAL = 20725

-- Uncommon (green) gear: per item level band, the dust, essence and shard with their amounts. Armor
-- mostly gives dust, weapons mostly essence.
local UNCOMMON = {
  -- maxLevel, dust {id, min, max}, essence {id, min, max}, shard id (or nil)
  { 15, { STRANGE_DUST, 1, 2 }, { LESSER_MAGIC, 1, 2 }, nil },
  { 20, { STRANGE_DUST, 2, 3 }, { GREATER_MAGIC, 1, 2 }, SMALL_GLIMMERING },
  { 25, { STRANGE_DUST, 4, 6 }, { LESSER_ASTRAL, 1, 2 }, SMALL_GLIMMERING },
  { 30, { SOUL_DUST, 1, 2 }, { GREATER_ASTRAL, 1, 2 }, LARGE_GLIMMERING },
  { 35, { SOUL_DUST, 2, 5 }, { LESSER_MYSTIC, 1, 2 }, SMALL_GLOWING },
  { 40, { VISION_DUST, 1, 2 }, { GREATER_MYSTIC, 1, 2 }, LARGE_GLOWING },
  { 45, { VISION_DUST, 2, 5 }, { LESSER_NETHER, 1, 2 }, SMALL_RADIANT },
  { 50, { DREAM_DUST, 1, 2 }, { GREATER_NETHER, 1, 2 }, LARGE_RADIANT },
  { 55, { DREAM_DUST, 2, 5 }, { LESSER_ETERNAL, 1, 2 }, SMALL_BRILLIANT },
  { 60, { ILLUSION_DUST, 1, 2 }, { GREATER_ETERNAL, 1, 2 }, LARGE_BRILLIANT },
  { 99, { ILLUSION_DUST, 2, 5 }, { GREATER_ETERNAL, 2, 3 }, LARGE_BRILLIANT },
}
local UNCOMMON_MIN_LEVEL = 5

-- Forever differs for green weapons of item level 21-30: they give Greater Magic Essence (about 75%), not the
-- Astral essences the classic table has. Wowhead's Forever disenchant data, Dec 2026: no green weapon was seen
-- giving Lesser or Greater Astral at all, and weapons 16-30 gave Greater Magic (e.g. Bronze Axe, item level
-- 23: 8 of 8); a player saw the same in game. Their dust and shard follow the classic bands.
local FOREVER_WEAPON_ESSENCE = { minLevel = 21, maxLevel = 30, essence = { GREATER_MAGIC, 1, 2 } }

-- Green chances: main material, side material, shard. Forever's data (Wowhead, each shard's greens, Dec 2026):
-- the shard comes about 11% of the time at item level 21-25, 6.5% at 26-45 (6.3-6.5% over 13,000-18,000
-- disenchants a shard), 5.3% at 46-50 and 3.4% from 51; the main material stays about 75%.
local function GreenChances(itemLevel)
  if itemLevel >= 21 and itemLevel <= 25 then
    return 0.75, 0.15, 0.10
  elseif itemLevel >= 26 and itemLevel <= 45 then
    return 0.75, 0.185, 0.065
  elseif itemLevel >= 51 then
    return 0.75, 0.22, 0.03
  end
  return 0.75, 0.20, 0.05
end

-- Blues up to item level 20 disenchant like greens of their level on Forever (dust and essence, the shard
-- only now and then): all 16 blue item level 18 weapons in Wowhead's data did. From 21 up blues give a shard.
local RARE_AS_GREEN_MAX_LEVEL = 20

-- Blues above item level 20 that still disenchant like greens of their level: items Forever made blue that kept
-- their green results. From Wowhead's Forever disenchant data, Dec 2026: each gave dust or essence (and the shard
-- only now and then) in every one of at least 10 disenchants. Items whose newer data shows a shard every time
-- (Feyscale Cloak, Riptide Shoes) disenchant as blues now and aren't listed.
local RARE_AS_GREEN_ITEMS = {
  [5444] = true,  -- Miner's Cape (22): 85 Strange Dust, 21 Greater Magic Essence, 2 shards of 108
  [10331] = true, -- Scarlet Gauntlets (38): 246 Vision Dust, 56 Greater Mystic Essence, 16 shards of 318
  [6832] = true,  -- Cloak of Blight (42)
  [11265] = true, -- Cragwood Maul (42)
  [1604] = true,  -- Chromatic Sword (47)
  [12018] = true, -- Conservator Helm (54)
  [10803] = true, -- Blade of the Wretched (54)
  [11902] = true, -- Linken's Sword of Mastery (56)
  [18345] = true, -- Murmuring Ring (60)
  [18346] = true, -- Threadbare Trousers (60): 13 Illusion Dust, 5 Greater Eternal Essence, 3 shards of 21
  [18347] = true, -- Well Balanced Axe (61)
  [18351] = true, -- Magically Sealed Bracers (61)
  [18353] = true, -- Stoneflower Staff (61)
}

-- Rare (blue) gear: one shard; the top band sometimes gives a Nexus Crystal instead.
local RARE = {
  { 25, { { SMALL_GLIMMERING, 1, 1, 1 } } },
  { 30, { { LARGE_GLIMMERING, 1, 1, 1 } } },
  { 35, { { SMALL_GLOWING, 1, 1, 1 } } },
  { 40, { { LARGE_GLOWING, 1, 1, 1 } } },
  { 45, { { SMALL_RADIANT, 1, 1, 1 } } },
  { 50, { { LARGE_RADIANT, 1, 1, 1 } } },
  { 55, { { SMALL_BRILLIANT, 1, 1, 1 } } },
  { 99, { { LARGE_BRILLIANT, 1, 1, 0.995 }, { NEXUS_CRYSTAL, 1, 1, 0.005 } } },
}
local RARE_MIN_LEVEL = 11

-- Epic (purple) gear. On Forever, epics from item level 56 give a Nexus Crystal about 80% of the time and
-- 2-4 Large Brilliant Shards otherwise (Wowhead's Forever data, Dec 2026: 93 epics). Up to 60 it's always
-- one Nexus; from 61 it's 1 or 2, about half each (e.g. Shadowstrike, 375 disenchants).
local EPIC = {
  { 45, { { SMALL_RADIANT, 2, 4, 1 } } },
  { 50, { { LARGE_RADIANT, 2, 4, 1 } } },
  { 55, { { SMALL_BRILLIANT, 2, 4, 1 } } },
  { 60, { { NEXUS_CRYSTAL, 1, 1, 0.8 }, { LARGE_BRILLIANT, 2, 4, 0.2 } } },
  { 99, { { NEXUS_CRYSTAL, 1, 2, 0.8 }, { LARGE_BRILLIANT, 2, 4, 0.2 } } },
}
local EPIC_MIN_LEVEL = 40

local WEAPON, ARMOR = 2, 4
local NOT_DISENCHANTABLE_SLOTS = { INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_NON_EQUIP_IGNORE = true }

-- Gear the game won't let you disenchant. The client has no function that says so, so they're listed here.
-- Wands made by enchanters can't be disenchanted: every Enchanting recipe on Wowhead's Forever data that makes
-- a wand (Dec 2026), none of which has disenchant results there, unlike other wands.
local NOT_DISENCHANTABLE_ITEMS = {
  [11287] = true,  -- Lesser Magic Wand
  [11288] = true,  -- Greater Magic Wand
  [11289] = true,  -- Lesser Mystic Wand
  [11290] = true,  -- Greater Mystic Wand
  [249144] = true, -- Twisted Nether Wand
  [249232] = true, -- Lesser Eternal Wand
  [249234] = true, -- Dreambough Wand (reported by a player)
  [249237] = true, -- Greater Eternal Wand
  [249385] = true, -- Brilliant Wand
  [279246] = true, -- Torch of Light
}

local function Band(bands, itemLevel)
  for _, band in ipairs(bands) do
    if itemLevel <= band[1] then
      return band
    end
  end
end

-- The materials an item disenchants into: list of { itemID, min, max, chance }, or nil if it can't be
-- disenchanted (or isn't loaded yet, or isn't an item ID or link: the game's GetItemInfo errors on nil).
function Disenchant.GetMaterials(item)
  if type(item) ~= "number" and type(item) ~= "string" then
    return nil
  end
  local _, link, quality, itemLevel, _, _, _, _, equipLoc, _, _, classID = GetItemInfo(item)
  local itemID = link and C_Item.GetItemInfoInstant(link)
  if not link or (classID ~= WEAPON and classID ~= ARMOR) or not equipLoc or equipLoc == ""
    or NOT_DISENCHANTABLE_SLOTS[equipLoc] or NOT_DISENCHANTABLE_ITEMS[itemID] then
    return nil
  end
  itemLevel = (C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)) or itemLevel or 0

  local rareAsGreen = quality == Enum.ItemQuality.Rare
    and (itemLevel <= RARE_AS_GREEN_MAX_LEVEL or RARE_AS_GREEN_ITEMS[itemID])
  if (quality == Enum.ItemQuality.Uncommon or rareAsGreen) and itemLevel >= UNCOMMON_MIN_LEVEL then
    local band = Band(UNCOMMON, itemLevel)
    local dust, essence, shard = band[2], band[3], band[4]
    if classID == WEAPON and itemLevel >= FOREVER_WEAPON_ESSENCE.minLevel
      and itemLevel <= FOREVER_WEAPON_ESSENCE.maxLevel then
      essence = FOREVER_WEAPON_ESSENCE.essence
    end
    -- blues up to item level 20 give one more than greens: 2-3 dust or essence, about half each (Wowhead's
    -- Forever data, Dec 2026: Lesser Magic 2.45 a drop over 196, Greater Magic 2.36 over 1419, Strange Dust 2.48
    -- over 728, against 1.5-1.9 from greens)
    if quality == Enum.ItemQuality.Rare and itemLevel <= RARE_AS_GREEN_MAX_LEVEL then
      dust, essence = { dust[1], 2, 3 }, { essence[1], 2, 3 }
    end
    -- armor: mostly dust; weapons: mostly essence
    local main, side = dust, essence
    if classID == WEAPON then
      main, side = essence, dust
    end
    local materials = {}
    if shard then
      local mainChance, sideChance, shardChance = GreenChances(itemLevel)
      materials[1] = { main[1], main[2], main[3], mainChance }
      materials[2] = { side[1], side[2], side[3], sideChance }
      materials[3] = { shard, 1, 1, shardChance }
    else
      materials[1] = { main[1], main[2], main[3], 0.80 }
      materials[2] = { side[1], side[2], side[3], 0.20 }
    end
    return materials
  elseif quality == Enum.ItemQuality.Rare and itemLevel >= RARE_MIN_LEVEL then
    return Band(RARE, itemLevel)[2]
  elseif quality == Enum.ItemQuality.Epic and itemLevel >= EPIC_MIN_LEVEL then
    return Band(EPIC, itemLevel)[2]
  end
end

-- `item` is an item (ID, link) or a list of materials from GetMaterials. A list works when the item has
-- left the client's cache: what an item disenchants into never changes, only the prices do.
local function MaterialsOf(item)
  if type(item) == "table" then
    return item
  end
  return Disenchant.GetMaterials(item)
end

-- Expected auction house value of disenchanting one item: value, materials, and whether some material
-- had no price (then value counts only the priced ones). nil if it can't be disenchanted.
-- priceOf(itemID) prices the materials; by default Auctionator's last saved price.
function Disenchant.GetValue(item, priceOf)
  local materials = MaterialsOf(item)
  if not materials then
    return nil
  end
  priceOf = priceOf or VS.Prices.Auction
  local value, unpriced = 0, false
  for _, material in ipairs(materials) do
    local price = priceOf(material[1])
    if price then
      value = value + price * material[4] * (material[2] + material[3]) / 2
    else
      unpriced = true
    end
  end
  return math.floor(value), materials, unpriced
end

-- Essences convert both ways by using them, three lesser to one greater (Wowhead's Forever data, Dec 2026;
-- shards don't). PAIR_OF: essence -> the one it converts into.
local ESSENCE_PAIRS = {
  { LESSER_MAGIC, GREATER_MAGIC }, { LESSER_ASTRAL, GREATER_ASTRAL }, { LESSER_MYSTIC, GREATER_MYSTIC },
  { LESSER_NETHER, GREATER_NETHER }, { LESSER_ETERNAL, GREATER_ETERNAL },
}
local LESSER_PER_GREATER = 3
local CONVERT_GAIN = 0.05 -- less than this isn't worth the clicks, and would flip with every small price change
local PAIR_OF, IS_LESSER = {}, {}
Disenchant.LESSER_ESSENCES = {}
Disenchant.LESSER_PER_GREATER = LESSER_PER_GREATER
for _, pair in ipairs(ESSENCE_PAIRS) do
  PAIR_OF[pair[1]], PAIR_OF[pair[2]] = pair[2], pair[1]
  IS_LESSER[pair[1]] = true
  table.insert(Disenchant.LESSER_ESSENCES, pair[1])
end

-- Whether an essence sells for more converted: "combine" (three lesser into a greater) or "split" (a greater
-- into three lesser), the essence it becomes, what one conversion's result sells for, and how much more that is
-- (0.34 = 34%). nil when it isn't an essence, a price is missing or it gains less than CONVERT_GAIN.
function Disenchant.Convert(itemID)
  local into = PAIR_OF[itemID]
  local price, intoPrice = into and VS.Prices.Auction(itemID), into and VS.Prices.Auction(into)
  if not (price and intoPrice and price > 0 and intoPrice > 0) then
    return nil
  end
  local way, before, after = "split", price, intoPrice * LESSER_PER_GREATER
  if IS_LESSER[itemID] then
    way, before, after = "combine", price * LESSER_PER_GREATER, intoPrice
  end
  local gain = after / before - 1
  if gain < CONVERT_GAIN then
    return nil
  end
  return way, into, after, gain
end

local AH_CUT = 0.95 -- the materials are sold on the auction house, which keeps 5%
Disenchant.AH_CUT = AH_CUT

-- Risk ---------------------------------------------------------------------------------------------
--
-- One disenchant gives one material, in an amount from its range. The table only gives the range, so each
-- amount in it counts as equally likely. That makes a short list of possible results with their chances:
-- e.g. 2, 3, 4 or 5 dust at 18.75% each, 2 or 3 essences at 10% each, a shard at 5%. Its average is the
-- disenchant value; how often a result is worth less than the price paid is the risk of a loss.

-- Every possible result of disenchanting one item, cheapest first: list of { value (copper, after the
-- auction house cut), chance (0-1), itemID, amount }, and whether some material had no price (its results
-- count as 0). nil if it can't be disenchanted.
function Disenchant.GetOutcomes(item, priceOf)
  local materials = MaterialsOf(item)
  if not materials then
    return nil
  end
  priceOf = priceOf or VS.Prices.Auction
  local outcomes, unpriced = {}, false
  for _, material in ipairs(materials) do
    local price = priceOf(material[1])
    unpriced = unpriced or not price
    local amounts = material[3] - material[2] + 1
    for amount = material[2], material[3] do
      outcomes[#outcomes + 1] = { value = (price or 0) * amount * AH_CUT, chance = material[4] / amounts,
        itemID = material[1], amount = amount }
    end
  end
  table.sort(outcomes, function(a, b) return a.value < b.value end)
  return outcomes, unpriced
end

-- Chance (0-1) that one disenchant is worth less than `price`.
function Disenchant.LossChance(outcomes, price)
  local chance = 0
  for _, outcome in ipairs(outcomes) do
    if outcome.value < price then
      chance = chance + outcome.chance
    end
  end
  return math.min(1, chance)
end

-- The value one disenchant reaches or beats with the given chance: AtLeast(outcomes, 0.75) is what you
-- get or more 3 times in 4.
function Disenchant.AtLeast(outcomes, chance)
  local above = 1 -- chance of this result or a better one
  local value = outcomes[1] and outcomes[1].value or 0
  for _, outcome in ipairs(outcomes) do
    if above + 1e-9 < chance then
      break
    end
    value = outcome.value
    above = above - outcome.chance
  end
  return value
end

-- Average and spread (standard deviation) of one disenchant.
local function Moments(outcomes)
  local mean, square = 0, 0
  for _, outcome in ipairs(outcomes) do
    mean = mean + outcome.value * outcome.chance
    square = square + outcome.value * outcome.value * outcome.chance
  end
  return mean, math.sqrt(math.max(0, square - mean * mean))
end

-- Normal distribution: chance of a value below x standard deviations from the average.
local function NormalBelow(x)
  -- Abramowitz and Stegun 7.1.26, accurate to about 1e-7
  local z = math.abs(x) / math.sqrt(2)
  local t = 1 / (1 + 0.3275911 * z)
  local erf = 1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592)
    * t * math.exp(-z * z)
  return x >= 0 and (1 + erf) / 2 or (1 - erf) / 2
end

local EXACT_UNITS = 30 -- up to this many disenchants the sum is worked out result by result
local BUCKETS = 1000   -- totals closer together than 1/BUCKETS of the range are merged (keeping their average)

-- Chance (0-1) that `units` disenchants together are worth less than `cost`, the total paid for them.
-- Several disenchants even out: one is mostly dust, but ten rarely miss every essence and shard.
function Disenchant.LossChanceMany(outcomes, units, cost)
  if units <= 1 then
    return Disenchant.LossChance(outcomes, cost)
  end
  if units > EXACT_UNITS then
    local mean, spread = Moments(outcomes)
    if spread == 0 then
      return mean * units < cost and 1 or 0
    end
    return NormalBelow((cost - mean * units) / (spread * math.sqrt(units)))
  end
  -- the totals after each disenchant: bucket -> { chance, value (the bucket's average total) }
  local width = math.max(1, outcomes[#outcomes].value * units / BUCKETS)
  local totals = { [0] = { 1, 0 } }
  for _ = 1, units do
    local nextTotals = {}
    for _, total in pairs(totals) do
      for _, outcome in ipairs(outcomes) do
        local chance = total[1] * outcome.chance
        if chance > 0 then
          local value = total[2] + outcome.value
          local key = math.floor(value / width)
          local bucket = nextTotals[key]
          if bucket then
            bucket[2] = (bucket[2] * bucket[1] + value * chance) / (bucket[1] + chance)
            bucket[1] = bucket[1] + chance
          else
            nextTotals[key] = { chance, value }
          end
        end
      end
    end
    totals = nextTotals
  end
  local loss = 0
  for _, total in pairs(totals) do
    if total[2] < cost then
      loss = loss + total[1]
    end
  end
  return math.min(1, loss)
end

-- True when the "Max disenchant risk" option rules out buying at `price` to disenchant.
function Disenchant.TooRisky(outcomes, price)
  local limit = VS.GetSetting("maxDisenchantRisk") or 100
  return limit < 100 and Disenchant.LossChance(outcomes, price) * 100 > limit + 1e-6
end

-- What one item is worth to the deal source setting, and how, from its vendor sell price and the item (or its
-- materials, see MaterialsOf): value, via.
-- "vendor": the vendor price. "both": the vendor price, or the disenchant value (after the auction house cut)
-- when that's more. "disenchant": always the disenchant value, even below the vendor price; 0 when the item
-- can't be disenchanted or its materials have no price, so it never makes a profit.
function Disenchant.WorthOf(sellPrice, item, priceOf)
  local source = VS.GetSetting("dealSource")
  if source == "vendor" then
    return sellPrice, "vendor"
  end
  local disenchant = item and Disenchant.GetValue(item, priceOf)
  disenchant = disenchant and math.floor(disenchant * AH_CUT)
  if source == "disenchant" then
    return disenchant or 0, "disenchant"
  end
  if disenchant and disenchant > sellPrice then
    return disenchant, "disenchant"
  end
  return sellPrice, "vendor"
end
