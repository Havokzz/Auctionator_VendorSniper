"""Runs the real UI/ProfessionsWindow.lua on a stand-in row of Blizzard's recipe list: the profit sits at the right
edge, or left of the text TrainerSpells writes there, the recipe name makes room for both, and it gets its own text
and width back when the profit gets shorter or is turned off. Also the .toc check of tools/check.py. The stand-in
measures text at 6 pixels a letter; colour codes and coins count as nothing."""
import os
import sys
import tempfile

from harness import Checker, load, new_lua

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from check import toc_problems  # noqa: E402

STANDINS = r"""
VS, TIMERS, LISTEN, SETTINGS = {}, {}, {}, {}
C_Timer = { After = function(_, fn) TIMERS[#TIMERS + 1] = fn end }
function RunTimers() for _ = 1, 10 do local t = TIMERS; TIMERS = {}; if #t == 0 then return end
  for _, fn in ipairs(t) do fn() end end end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
local function Letters(s) return #(s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 6 end
function FontString()
  local fs = { text = "", width = 0, shown = true }
  function fs:SetText(t) self.text = t end
  function fs:GetText() return self.text end
  function fs:SetPoint(point, to, toPoint, x) self.at = { point, to, toPoint, x } end
  function fs:SetJustifyH() end
  function fs:SetWordWrap() end
  function fs:SetWidth(w) self.width = w end
  function fs:GetUnboundedStringWidth() return Letters(self.text) end
  function fs:GetWidth() return self.width > 0 and self.width or Letters(self.text) end
  function fs:GetStringWidth() return math.min(Letters(self.text), self.width > 0 and self.width or 9999) end
  function fs:GetLeft() return 20 end
  function fs:IsShown() return self.shown end
  return fs
end
ROW = { Label = FontString(), Count = FontString(), CreateFontString = FontString, GetRight = function() return 300 end }
NODE = { GetData = function() return { recipeInfo = { recipeID = 100 } } end }
LIST = { IsVisible = function() return true end, ForEachFrame = function(_, fn) fn(ROW, NODE) end }
ProfessionsFrame = { CraftingPage = { RecipeList = { ScrollBox = LIST } } }
ScrollUtil = { AddInitializedFrameCallback = function(_, fn, owner) SETUP = function() fn(owner, ROW, NODE) end end }
function CreateFrame() return { SetScript = function(_, _, fn) ONEVENT = fn end } end
function GetMoneyString(c) return tostring(c) end
EVAL = { output = 1, profit = 5, via = "AH", sales = {} }
VS.SafeRegister = function() end
VS.On = function(n, fn) LISTEN[n] = fn end
VS.GetSetting = function(k) return SETTINGS[k] end
VS.FormatMoney = function(c) return tostring(c) end
VS.Debug = function(...) error(string.format(...)) end
VS.Recipes = { ReadRecipe = function() return { output = 1, reagents = {} } end }
VS.Crafting = { SALE_COLORS = { AH = "|cff40ff40" }, Evaluate = function() return EVAL end, LoadItems = function() end }

-- Blizzard sets up the row for a recipe: its full name, as wide as it needs
function Blizzard(name, count)
  ROW.Label:SetText(name)
  ROW.Label:SetWidth(math.min(270, #name * 6))
  ROW.Count.text, ROW.Count.shown = count or "", count ~= nil
  SETUP()
  RunTimers()
end
function Profit(copper) EVAL.profit = copper; LISTEN.PRICES_UPDATED(); RunTimers() end
function Profits(on) SETTINGS.professionProfits = on; LISTEN.SETTINGS_CHANGED("professionProfits"); RunTimers() end
function Name() return ROW.Label.text .. " " .. ROW.Label.width end
function TrainerSpells(text)
  ROW.tsSkillChance = ROW.tsSkillChance or FontString()
  ROW.tsSkillChance.text, ROW.tsSkillChance.shown = text, text ~= ""
end
"""

c = Checker()
lua = new_lua()
lua.execute(STANDINS)
load(lua, "UI/ProfessionsWindow.lua")
lua.execute("ONEVENT(); RunTimers()")
g = lua.globals()

LONG = "Mooncloth Robe of the Very Long Name"  # 36 letters: 216 pixels
at = lua.eval("function() local a = ROW.vsProfit.at return a[1], a[2] == ROW and 'row' or a[2] == ROW.tsSkillChance"
              " and 'theirs' or '?', a[3], a[4] end")

# the name's room: 300 - 6 - the profit - 6 - 20
g.Blizzard(LONG)
g.Profit(5)
c.check(at() == ("RIGHT", "row", "RIGHT", -6), "without TrainerSpells: the profit is at the row's right edge")
c.check(g.Name() == f"{LONG} 216", "a short profit: the whole name fits")
g.Profit(123456789012)
c.check(g.Name() == f"{LONG} {268 - 13 * 6}", "a long profit: the name is cut to make room")
g.Profit(1234567890)
c.check(g.Name() == f"{LONG} {268 - 11 * 6}", "a shorter one: it gets the extra room")
g.Profit(5)
c.check(g.Name() == f"{LONG} 216", "a short one: the whole name is back")
g.Profit(123456789012)
g.Profits(False)
c.check(g.Name() == f"{LONG} 216" and lua.eval("ROW.vsProfit.text") == "", "profits turned off: the whole name is back")
g.Profits(True)
c.check(g.Name() == f"{LONG} {268 - 13 * 6}", "turned on again: cut to make room")

ENCHANT = "Enchant Cloak - Greater Resistance"  # 34 letters
g.Profit(5)
g.Blizzard(ENCHANT)
c.check(g.Name() == f"{ENCHANT[8:]} {26 * 6 + 1}", "an enchant: 'Enchant' is left out")
g.Profit(6)
g.Profit(7)
c.check(g.Name() == f"{ENCHANT[8:]} {26 * 6 + 1}", "and still is after new prices")
g.Profits(False)
c.check(g.Name() == f"{ENCHANT} {34 * 6}", "profits turned off: 'Enchant' is back at once")
g.Profits(True)

g.Blizzard("Iron Buckle")
c.check(g.Name() == "Iron Buckle 66", "the row reused for another recipe: that one's name, not the last one's")
g.Profits(False)
c.check(g.Name() == "Iron Buckle 66", "and it stays with profits turned off")
g.Profits(True)

# Blizzard sets the row up again without telling us (its own refresh), then prices change
g.Blizzard(ENCHANT)
lua.execute("ROW.Label:SetText('Iron Buckle') ROW.Label:SetWidth(66)")
g.Profit(8)
c.check(g.Name() == "Iron Buckle 66", "a name we didn't leave there is never overwritten")

# TrainerSpells' text at the right edge
g.TrainerSpells("45% +12345")  # 10 letters: 60 pixels
g.Blizzard(LONG)
c.check(at() == ("RIGHT", "theirs", "LEFT", -6), "TrainerSpells' text is there: the profit sits left of it")
c.check(g.Name() == f"{LONG} {268 - 2 * 6 - 60 - 6}", "and the name makes room for both")
c.check(lua.eval("ROW.tsSkillChance.text") == "45% +12345" and lua.eval("ROW.tsSkillChance.at") is None,
        "their text isn't touched")
g.Profits(False)
c.check(g.Name() == f"{LONG} 216", "profits turned off: the name as Blizzard set it")
g.Profits(True)
g.TrainerSpells("x" * 45)
g.Profit(9)
c.check(g.Name() == f"{LONG} 31", "no room left: the name keeps a little")
g.TrainerSpells("")
g.Profit(10)
c.check(at() == ("RIGHT", "row", "RIGHT", -6), "their text hides: the profit is back at the right edge")
g.Blizzard(LONG, " [7] ")
g.Profit(123456789012)
c.check(g.Name() == f"{LONG} {268 - 13 * 6 - 5 * 6 - 4}", "the craftable count keeps its room too")

# tools/check.py: the .toc's file list
with tempfile.TemporaryDirectory() as folder:
    os.mkdir(os.path.join(folder, "UI"))
    files = [os.path.join(folder, "Core.lua"), os.path.join(folder, "UI", "Tab.lua")]
    for path in files:
        open(path, "w").close()

    def toc(*lines):
        with open(os.path.join(folder, "A.toc"), "w", encoding="utf-8") as f:
            f.write("## Interface: 16001\n\n" + "\n".join(lines) + "\n")
        return [p.split(": ", 1)[1] for p in toc_problems(folder, files)]

    c.check(toc("Core.lua", "UI\\Tab.lua") == [], "a .toc with every file: nothing to report")
    c.check(toc("Core.lua") == ["UI/Tab.lua isn't listed, so it never loads"], "a file left out")
    c.check(toc("Core.lua", "UI/Tab.lua", "Core.lua") == ["Core.lua is listed twice"], "a file listed twice")
    c.check(toc("Core.lua", "UI/Tab.lua", "Old.lua") == ["Old.lua is listed but isn't there"], "a file that's gone")
c.done()
