"""Runs the real Core.lua and Recipes.lua and checks that professions a character dropped are forgotten: at login
and when its skills change, saved professions (and their not-yet-learned recipes) the game no longer lists go, the
ones it lists stay, and a missing, empty, unready or erroring profession API forgets nothing. First Aid, Cooking and
Fishing are never forgotten this way (Forever doesn't list them). Other characters' data is never touched. Also
/vsnipe forgetprofessions, which clears this character's saved professions by hand."""
from harness import Checker, load, new_lua

STANDINS = r"""
TIMERS, FRAMES, PRINTED = {}, {}, {}
C_Timer = { After = function(_, fn) TIMERS[#TIMERS + 1] = fn end }
function RunTimers() local t = TIMERS; TIMERS = {}; for _, fn in ipairs(t) do fn() end end
function CreateFrame()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:SetScript(n, fn) self.scripts[n] = fn end
  FRAMES[#FRAMES + 1] = f
  return f
end
function FireEvent(event, ...)
  for _, f in ipairs(FRAMES) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
function print(text) PRINTED[#PRINTED + 1] = text end
function Printed(word)
  for _, line in ipairs(PRINTED) do if line:find(word, 1, true) then return line end end
end
function geterrorhandler() return error end
function GetMoneyString(c) return tostring(c) .. "c" end
SlashCmdList = {}
function UnitFullName() return "Elf", "Realm" end
function GetRealmName() return "Realm" end
C_TradeSkillUI = {}
VS = {}

-- the game's professions: PLACES is what GetProfessions returns (n = how many places, nils included), INFO what
-- GetProfessionInfo says of each index: { name, skillLine }
PLACES, INFO = { n = 5 }, {}
function GetProfessions() return unpack(PLACES, 1, PLACES.n) end
function GetProfessionInfo(index)
  local info = INFO[index]
  if info then return info[1], "icon", 75, 150, 0, 0, info[2] end
end
function Profession(name) return { updated = 1, recipes = { [1] = { name = name .. " recipe" } } } end
function Reset()
  VendorSniperDB.characters = {
    ["Elf-Realm"] = {
      professions = { Tailoring = Profession("Tailoring"), Enchanting = Profession("Enchanting"),
        Cooking = Profession("Cooking") },
      unlearned = { Tailoring = Profession("Tailoring"), Enchanting = Profession("Enchanting") },
    },
    ["Alt-Realm"] = { professions = { Enchanting = Profession("Enchanting") },
      unlearned = { Enchanting = Profession("Enchanting") } },
  }
  PRINTED, TIMERS, CHANGED = {}, {}, 0
end
function Mine(group, name) return VendorSniperDB.characters["Elf-Realm"][group][name] ~= nil end
function Login() FireEvent("PLAYER_LOGIN"); RunTimers() end
"""

c = Checker()
lua = new_lua()
lua.execute(STANDINS)
load(lua, "Core.lua")
lua.execute("FireEvent('ADDON_LOADED', 'Auctionator_VendorSniper')")
load(lua, "Recipes.lua")
lua.execute("CHANGED = 0; VS.On('RECIPES_CHANGED', function() CHANGED = CHANGED + 1 end)")
L, X = lua.eval, lua.execute

# Tailoring and Mining (Forever: 7 places), and Cooking in its place; Enchanting was dropped
X("Reset(); PLACES = { 1, 2, nil, nil, 3, n = 7 }")
X("INFO = { { 'Tailoring', 197 }, { 'Mining', 186 }, { 'Cooking', 185 } }")
X("Login()")
c.check(not L("Mine('professions', 'Enchanting')"), "a dropped profession is forgotten")
c.check(not L("Mine('unlearned', 'Enchanting')"), "and its recipes not learned yet too")
c.check(L("Mine('professions', 'Tailoring') and Mine('unlearned', 'Tailoring')"), "a profession still had stays")
c.check(L("Mine('professions', 'Cooking')"), "Cooking, listed in its place, stays")
c.check(L("VendorSniperDB.characters['Alt-Realm'].professions.Enchanting ~= nil")
        and L("VendorSniperDB.characters['Alt-Realm'].unlearned.Enchanting ~= nil"),
        "another character's professions are untouched")
c.check(L("Printed('forgot Enchanting')") is not None, "chat says what was forgotten")
c.check(L("CHANGED") == 1, "RECIPES_CHANGED fires once, so the Crafting tab refreshes")

X("PRINTED, CHANGED = {}, 0; Login()")
c.check(L("#PRINTED") == 0 and L("CHANGED") == 0, "nothing dropped: no message and no refresh")

# Skill events come in bursts: one check
X("Reset(); FireEvent('SKILL_LINES_CHANGED'); FireEvent('SKILL_LINES_CHANGED'); FireEvent('SKILL_LINES_CHANGED')")
c.check(L("#TIMERS") == 1, "a burst of SKILL_LINES_CHANGED: one check")
X("RunTimers()")
c.check(not L("Mine('professions', 'Enchanting')"), "which forgets the dropped profession")

# The game can't say yet: nothing goes
for setup, what in (
    ("PLACES = { n = 5 }", "GetProfessions lists nothing (not loaded yet)"),
    ("PLACES = { n = 0 }", "GetProfessions returns nothing at all"),
    ("GetProfessions = nil", "GetProfessions is missing"),
    ("GetProfessionInfo = nil", "GetProfessionInfo is missing"),
    ("GetProfessions = function() error('not ready') end", "GetProfessions errors"),
    ("PLACES = { 1, 2, n = 5 }; INFO = { { 'Tailoring', 197 } }", "a listed profession has no name yet"),
    ("PLACES = { 1, 2, n = 5 }; INFO = { { 'Tailoring', 197 }, { '', 186 } }", "a listed profession's name is empty"),
):
    X("SAVED = { GetProfessions, GetProfessionInfo, PLACES, INFO }")
    X("Reset(); " + setup + "; Login()")
    c.check(L("Mine('professions', 'Enchanting') and Mine('professions', 'Tailoring')")
            and L("Mine('professions', 'Cooking') and Mine('unlearned', 'Enchanting')"),
            f"{what}: nothing is forgotten")
    c.check(L("CHANGED") == 0 and L("#PRINTED") == 0, f"{what}: no message and no refresh")
    X("GetProfessions, GetProfessionInfo, PLACES, INFO = unpack(SAVED, 1, 4)")

# Secondary professions (First Aid, Cooking, Fishing) are never forgotten: on Forever GetProfessions returns 7
# places but leaves theirs empty, even for a character that has them
X("Reset()")
X("for _, n in ipairs({ 'First Aid', 'Fishing' }) do VendorSniperDB.characters['Elf-Realm'].professions[n] ="
  " Profession(n) end")
X("PLACES = { 1, 2, n = 7 }; INFO = { { 'Tailoring', 197 }, { 'Mining', 186 } }; Login()")
c.check(L("Mine('professions', 'First Aid') and Mine('professions', 'Cooking') and Mine('professions', 'Fishing')"),
        "Forever's list (7 places, secondary ones empty): First Aid, Cooking and Fishing stay")
c.check(not L("Mine('professions', 'Enchanting')"), "while a dropped primary profession still goes")
c.check(L("Printed('forgot Enchanting:')") is not None and L("Printed('Cooking')") is None,
        "and chat names only that one")
X("Reset(); VendorSniperDB.characters['Elf-Realm'].professions.Secourisme = Profession('Secourisme')")
X("VendorSniperDB.characters['Elf-Realm'].professions.Secourisme.professionID = 129")
X("PLACES = { 1, n = 7 }; INFO = { { 'Tailoring', 197 } }; Login()")
c.check(L("Mine('professions', 'Secourisme')"), "a secondary profession in another language stays (by its saved ID)")
X("Reset(); VendorSniperDB.characters['Elf-Realm'].professions['Erste Hilfe'] = Profession('Erste Hilfe')")
X("C_TradeSkillUI.GetTradeSkillDisplayName = function(id) return id == 129 and 'Erste Hilfe' or nil end; Login()")
c.check(L("Mine('professions', 'Erste Hilfe')"), "or by the game's name for it, saved before IDs were")
X("C_TradeSkillUI.GetTradeSkillDisplayName = nil")
X("Reset(); VendorSniperDB.characters['Elf-Realm'].professions.Kochkunst = Profession('Kochkunst')")
X("C_Spell = { GetSpellName = function(id) return id == 2550 and 'Kochkunst' or nil end }; Login()")
c.check(L("Mine('professions', 'Kochkunst')"), "or by its apprentice spell's name (C_Spell)")
X("C_Spell = nil; GetSpellInfo = function(id) return id == 7620 and 'Angeln' or nil end")
X("Reset(); VendorSniperDB.characters['Elf-Realm'].professions.Angeln = Profession('Angeln'); Login()")
c.check(L("Mine('professions', 'Angeln')"), "or GetSpellInfo")
X("GetSpellInfo = nil")

# Signs elsewhere that the character still has it
X("Reset(); PLACES = { 1, n = 7 }; INFO = { { 'Tailoring', 197 } }")
X("C_SkillInfo = { GetNumSkillLines = function() return 2 end, GetSkillLineInfo = function(i)"
  " return ({ { name = 'Professions', isHeader = true, skillID = 0 },"
  " { name = 'Enchanting', skillID = 333, rank = 40, maxRank = 75 } })[i] end }; Login()")
c.check(L("Mine('professions', 'Enchanting')"), "a profession the skills list (C_SkillInfo) shows stays")
X("C_SkillInfo = nil")
X("Reset(); PLACES = { 1, n = 7 }; INFO = { { 'Tailoring', 197 } }")
X("GetNumSkillLines = function() return 1 end; GetSkillLineInfo = function() return 'Enchanting', false, false, 40 end")
X("Login()")
c.check(L("Mine('professions', 'Enchanting')"), "or the old skills list (GetSkillLineInfo) shows")
X("GetNumSkillLines, GetSkillLineInfo = nil, nil")
X("Reset(); VendorSniperDB.characters['Elf-Realm'].professions.Schneiderei = Profession('Schneiderei')")
X("VendorSniperDB.characters['Elf-Realm'].professions.Schneiderei.professionID = 197")
X("PLACES = { 1, n = 7 }; INFO = { { 'Tailoring', 197 } }; Login()")
c.check(L("Mine('professions', 'Schneiderei')"), "a profession saved under another name stays by its skill line")
X("Reset(); VendorSniperDB.characters['Elf-Realm'].professions.tailoring = Profession('tailoring')")
X("PLACES = { 1, n = 7 }; INFO = { { 'TAILORING', 197 } }; Login()")
c.check(L("Mine('professions', 'tailoring') and Mine('professions', 'Tailoring')"),
        "names are matched without caring about case")

# /vsnipe forgetprofessions
X("Reset(); SlashCmdList.VENDORSNIPER('forgetprofessions')")
c.check(L("next(VendorSniperDB.characters['Elf-Realm'].professions) == nil")
        and L("VendorSniperDB.characters['Elf-Realm'].unlearned == nil"),
        "/vsnipe forgetprofessions clears this character's professions and recipes")
c.check(L("VendorSniperDB.characters['Alt-Realm'].professions.Enchanting ~= nil"),
        "and leaves other characters alone")
line = L("Printed('forgot this character')")
c.check(line is not None and "3 saved professions" in line and "Open each profession" in line,
        "chat says how many and to open the professions again")
c.check(L("CHANGED") == 1, "the Crafting tab refreshes")
X("Reset(); SlashCmdList.VENDORSNIPER('ResetProfessions')")
c.check(L("next(VendorSniperDB.characters['Elf-Realm'].professions) == nil"), "/vsnipe resetprofessions does too")
X("VendorSniperDB.characters['Elf-Realm'] = nil; PRINTED = {}; SlashCmdList.VENDORSNIPER('forgetprofessions')")
c.check(L("Printed('0 saved professions')") is not None, "a character with nothing saved: no error, 0 forgotten")
X("PRINTED = {}; SlashCmdList.VENDORSNIPER('help')")
c.check(L("Printed('/vsnipe forgetprofessions')") is not None, "/vsnipe help lists it")
c.done()
