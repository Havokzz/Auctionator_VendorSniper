"""Loads the whole add-on and rebuilds the Gear tab's list for characters of several classes and levels, with Usable
only on: mail and plate stay out until level 40 is near, and a weapon skill counts by its spell or its skill line."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(r"""
-- the gear: { name, required level, class, subclass, slot }
GEAR = { { "Mail", 22, 4, 3, "INVTYPE_CHEST" }, { "Sword", 22, 2, 7, "INVTYPE_WEAPONMAINHAND" },
  { "Late mail", 41, 4, 3, "INVTYPE_CHEST" }, { "Polearm", 16, 2, 6, "INVTYPE_2HWEAPON" },
  { "Fist", 22, 2, 13, "INVTYPE_WEAPONMAINHAND" } }
local function IdOf(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
C_Item.GetItemInfoInstant = IdOf
C_Item.GetItemInfo = StrictItemInfo(function(item)
  local id = IdOf(item)
  local g = GEAR[id]
  if g then return g[1], "|Hitem:" .. id .. "|h[" .. g[1] .. "]|h", 2, 30, g[2], "Gear", "x", 1, g[5], 1, 5000, g[3], g[4] end
end)
CLASS, LEVEL, SPELLS, SKILLS = "SHAMAN", 20, {}, {}
function UnitClass() return CLASS, CLASS, 1 end
function UnitLevel() return LEVEL end
function UnitFactionGroup() return "Alliance" end
function IsPlayerSpell(id) return id == 9078 or SPELLS[id] or false end -- everyone knows cloth
C_SkillInfo = { GetNumSkillLines = function() return 0 end, GetSkillLineInfo = function() return nil end,
  GetSkillLineInfoByID = function(id) return SKILLS[id] and { skillID = id, rank = SKILLS[id], maxRank = 100 } end }
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{ gearLevelFrom = 1, gearLevelTo = 60, gearUpgradesOnly = false, gearIncludeCrafts = false }})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
local scan = {{ startedAt = 1, order = {{}}, items = {{}} }}
for id in ipairs(GEAR) do
  scan.order[id], scan.items[id] = id, {{ price = 1000, onSale = 1, itemKey = {{ itemID = id }} }}
end
VS.Scan.Current = function() return scan end
function Listed(class, level, spells, skills)
  CLASS, LEVEL, SPELLS, SKILLS = class, level, spells or {{}}, skills or {{}}
  VS.Gear.Rebuild(true)
  local out = {{}}
  for _, deal in ipairs(VS.gear) do
    out[#out + 1] = deal.name .. (deal.usable and "" or deal.learn and " (learn)" or " (never)")
  end
  table.sort(out)
  return table.concat(out, ", ")
end
""")
c = Checker()


def listed(call, expected, what):
    seen = lua.eval(f"Listed({call})")
    c.check(seen == expected, f"{what} ({seen})")


listed('"SHAMAN", 20', "Fist (learn), Late mail (learn)", "a level 20 shaman: no level 22 mail, but level 41 mail")
listed('"SHAMAN", 34', "Fist (learn), Late mail (learn)", "nor at 34")
listed('"SHAMAN", 35', "Fist (learn), Late mail (learn), Mail (learn)", "from 35 it's marked (learn)")
listed('"SHAMAN", 41, { [8737] = true }', "Fist (learn), Late mail, Mail", "once learned it's usable")
listed('"HUNTER", 12', "Fist (learn), Late mail (learn), Sword (learn)", "a level 12 hunter: no polearm before 20")
listed('"HUNTER", 15', "Fist (learn), Late mail (learn), Polearm (learn), Sword (learn)", "from 15 it's marked")
listed('"MAGE", 20', "Sword (learn)", "a mage can learn one-handed swords, and no mail or polearms")
listed('"MAGE", 20, { [201] = true }', "Sword", "a mage who learned them, by the spell")
listed('"MAGE", 20, {}, { [43] = 5 }', "Sword", "and by the skill, when the game doesn't list the spell")
listed('"MAGE", 20, {}, { [43] = 0 }', "Sword (learn)", "a skill at 0 isn't learned")
listed('"SHAMAN", 20, {}, { [162] = 50 }', "Fist (learn), Late mail (learn)", "Unarmed doesn't count as fist weapons")
lua.execute("VendorSniperDB.gearUsableOnly = false")
listed('"SHAMAN", 20', "Fist (learn), Late mail (learn), Mail (learn), Polearm (never), Sword (never)",
       "Usable only off: everything")
c.check(lua.eval("#ERRORS") == 0, f"no errors ({lua.eval('ERRORS[1]')})")
c.done()
