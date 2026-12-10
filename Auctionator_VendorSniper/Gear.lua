local _, VS = ...

-- Leveling gear (the Gear tab): weapons and armor on the auction house for little more than a vendor pays
-- for them, in a required level range, to wear for a few levels and sell to a vendor once outleveled.
--
-- Built from the Vendor Deals scan (Scan.Current): every item on sale with its cheapest price. An item is
-- listed when that price is at most its vendor price plus your allowance ("Max over vendor": a fixed amount
-- and/or a percentage of the vendor price, whichever allows more; 0 = only at or below vendor price). The
-- Buy button buys from this list the same way it buys vendor deals (Buy.UseList), each item checked live
-- first, and never pays more than that.
--
-- A gear deal: { itemID, itemKey, name, link, quality, icon, sellPrice, price (cheapest per item), onSale,
-- worth (= sellPrice: what a vendor pays back), value (the most it may cost: vendor price + allowance),
-- profit (sellPrice - price; below 0 = what wearing it costs you), via = "gear", reqLevel, itemLevel,
-- equipLoc, slot (text), usable }.
--
-- Saved settings: gearOverFlat (copper), gearOverPercent, gearUsableOnly, gearSort / gearSortDescending
-- (reqLevel, itemLevel, price, over), gearLevelFrom / gearLevelTo (nil = around your level).

VS.Gear = {}
local Gear = VS.Gear

VS.gear = {}

local GetItemInfo = C_Item.GetItemInfo
local WEAPON, ARMOR = 2, 4
local LEVELS_BELOW, LEVELS_ABOVE = 5, 5 -- the level range until you set one: your level -5 to +5
local NOT_GEAR = { INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BAG = true,
  INVTYPE_QUIVER = true, INVTYPE_AMMO = true }

local deals = {}     -- itemID -> deal, kept across rebuilds so the Buy button keeps working on the same object
local removedAt = {} -- itemID -> GetTime() the buy flow found nothing left to buy
local livePrice = {} -- itemID -> the price the buy flow saw live (newer than the scan's)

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
local DUAL_WIELD = 674
local CLOTH = 9078

local Knows = IsPlayerSpell or (C_SpellBook and C_SpellBook.IsSpellKnown)

-- True when this client tracks proficiencies as spells (every class knows Cloth).
local function CanTell()
  return Knows and Knows(CLOTH) and true or false
end
Gear.CanTellUsable = CanTell

local function Usable(classID, subclassID, equipLoc)
  if not CanTell() then
    return true
  end
  if classID == ARMOR then
    local class = RELIC_CLASSES[subclassID]
    if class then
      return select(2, UnitClass("player")) == class
    end
    local spell = ARMOR_SPELLS[subclassID]
    return not spell or Knows(spell)
  end
  local spell = WEAPON_SPELLS[subclassID]
  if spell and not Knows(spell) then
    return false
  end
  return equipLoc ~= "INVTYPE_WEAPONOFFHAND" or Knows(DUAL_WIELD)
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
    return a.itemID < b.itemID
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
-- nil while the client hasn't loaded it.
local static = {}
local function Static(itemID)
  local known = static[itemID]
  if known ~= nil then
    return known
  end
  local name, _, _, itemLevel, reqLevel, _, subType, _, equipLoc, _, sellPrice, classID, subclassID =
    GetItemInfo(itemID)
  if not name then
    return nil
  end
  if (classID ~= WEAPON and classID ~= ARMOR) or not equipLoc or equipLoc == "" or NOT_GEAR[equipLoc]
    or (sellPrice or 0) <= 0 then
    static[itemID] = false
    return false
  end
  known = { classID = classID, subclassID = subclassID, equipLoc = equipLoc, reqLevel = reqLevel or 0,
    itemLevel = itemLevel or 0, sellPrice = sellPrice, slot = SlotText(equipLoc, classID, subclassID, subType) }
  static[itemID] = known
  return known
end

-- replaced = the buy flow should start over from the top of the list.
function Gear.Rebuild(replaced)
  local scan = VS.Scan.Current()
  local list = {}
  if scan then
    local from, to = Gear.LevelRange()
    local usableOnly = VS.GetSetting("gearUsableOnly")
    local keep = {}
    for _, itemID in ipairs(scan.order) do
      local item = scan.items[itemID]
      local info = item and (removedAt[itemID] or 0) < scan.startedAt and Static(itemID)
      if info and info.reqLevel >= from and info.reqLevel <= to then
        local price = livePrice[itemID] or item.price
        local maxPay = Gear.MaxPay(info.sellPrice)
        local usable = price <= maxPay and Usable(info.classID, info.subclassID, info.equipLoc)
        if price <= maxPay and (usable or not usableOnly) then
          local deal = deals[itemID] or { itemID = itemID }
          keep[itemID] = deal
          if deal.price ~= price then
            deal.buyUnits, deal.totalProfit = nil, nil
          end
          local name, link, quality = GetItemInfo(itemID)
          deal.itemKey, deal.name, deal.link, deal.quality = item.itemKey, name or deal.name, link or deal.link, quality
          deal.icon = C_Item.GetItemIconByID(itemID)
          deal.sellPrice, deal.worth, deal.value = info.sellPrice, info.sellPrice, maxPay
          deal.price, deal.onSale, deal.profit = price, item.onSale, info.sellPrice - price
          deal.via, deal.stackable = "gear", false
          deal.reqLevel, deal.itemLevel = info.reqLevel, info.itemLevel
          deal.equipLoc, deal.slot, deal.usable = info.equipLoc, info.slot, usable
          list[#list + 1] = deal
        end
      end
    end
    deals = keep
  end
  SortGear(list)
  VS.gear = list
  VS.Fire("GEAR_CHANGED", replaced)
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

-- The list the Buy button works on while the Gear tab is open (see Buy.UseList).
Gear.LIST = {
  list = function() return VS.gear end,
  remove = function(deal)
    removedAt[deal.itemID] = GetTime()
    deals[deal.itemID] = nil
    for i, other in ipairs(VS.gear) do
      if other == deal then
        table.remove(VS.gear, i)
        VS.Fire("GEAR_CHANGED")
        return
      end
    end
  end,
  update = function(deal)
    livePrice[deal.itemID] = deal.price
    SortGear(VS.gear)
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
events:SetScript("OnEvent", function()
  if watching then
    C_Timer.After(1, function() Gear.Rebuild() end)
  end
end)
