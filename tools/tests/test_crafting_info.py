"""Runs the real UI/ProfessionsWindow.lua against a stand-in Professions window and checks the crafting info under
a recipe's reagents: with Auctionator's lines showing ("To Craft:", "Profit:"), Profiteer adds only "Sell rate:"
after them; without them (Auctionator's crafting info turned off, or not there), Profiteer shows its own block
with To Craft, Profit and Sell rate. Also Sales.RateText, which words the rate for tooltips and this line."""
from harness import Checker, load, new_lua

STANDINS = r"""
TIMERS, FRAMES = {}, {}
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
C_Timer = { After = function(_, fn) TIMERS[#TIMERS + 1] = fn end }
function RunTimers() for _ = 1, 10 do local t = TIMERS; TIMERS = {}; if #t == 0 then return end
  for _, fn in ipairs(t) do fn() end end end
function hooksecurefunc(t, name, fn)
  local old = t[name]
  t[name] = function(...) local r = { old(...) }; fn(...); return unpack(r) end
end
local function FontString()
  local fs = { text = "" }
  function fs:SetText(t) self.text = t end
  function fs:GetText() return self.text end
  function fs:SetPoint() end
  function fs:SetJustifyH() end
  function fs:SetSpacing() end
  return fs
end
function NewFrame(parent)
  local f = { shown = true, height = 16, parent = parent, scripts = {}, events = {} }
  function f:SetScript(n, fn) self.scripts[n] = fn end
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetSize(_, h) self.height = h end
  function f:SetHeight(h) self.height = h end
  function f:GetHeight() return self.height end
  function f:SetFrameLevel() end
  function f:SetPoint() end
  function f:ClearAllPoints() end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:IsShown() return self.shown end
  function f:IsVisible() return self.shown end
  function f:GetBottom() return self.bottom or 100 end
  function f:GetParent() return self.parent end
  function f:CreateFontString() return FontString() end
  return f
end
function CreateFrame(_, _, parent) local f = NewFrame(parent); FRAMES[#FRAMES + 1] = f; return f end
local function Color(code)
  return { WrapTextInColorCode = function(_, t) return code .. t .. "|r" end }
end
NORMAL_FONT_COLOR, WHITE_FONT_COLOR, RED_FONT_COLOR = Color("<gold>"), Color("<white>"), Color("<red>")
GREEN_FONT_COLOR, YELLOW_FONT_COLOR = Color("<green>"), Color("<yellow>")
function GetMoneyString(c) return tostring(c) .. "c" end

-- the Professions window: one recipe picked
RECIPE = { recipeID = 100, name = "Arcanite Rod" }
FORM = NewFrame()
FORM.Reagents = NewFrame(FORM)
FORM.OptionalReagents = NewFrame(FORM); FORM.OptionalReagents.shown = false
FORM.extraSlotFrames = {}
function FORM:GetRecipeInfo() return RECIPE end
function FORM:Init() end
ProfessionsFrame = { CraftingPage = { SchematicForm = FORM } }
C_TradeSkillUI = { GetRecipeOutputItemData = function(id)
  if id == 100 then return { hyperlink = "|Hitem:16206|h[Arcanite Rod]|h" } end end }

-- Auctionator's crafting info frame (when Auctionator is there)
function MakeAuctionatorFrame()
  local f = NewFrame(FORM)
  f.Total = FontString()
  function f:UpdateTotal() self.Total:SetText("To Craft: 752712c\nProfit: 34741c"); self.height = 32 end
  AuctionatorCraftingInfoProfessionsFrame = f
  return f
end

-- Profiteer's side
SETTINGS = {}
RATE = { ["|Hitem:16206|h[Arcanite Rod]|h"] = "<green>64%|r (16 of 25 sold)" }
EVAL = { cost = 752712, unpriced = 0, profit = 34741 }
RECIPES = { [100] = { output = 16206, reagents = { { itemID = 12360, quantity = 3 } } } }
VS = {}
local listeners = {}
function VS.On(n, fn) listeners[n] = fn end
function VS.SafeRegister(f, e) f:RegisterEvent(e) end
function VS.Debug(fmt, ...) DEBUG = string.format(fmt, ...) end
function VS.GetSetting(k) return SETTINGS[k] end
function VS.FormatMoney(c) return tostring(c) .. "c" end
VS.Sales = { RateText = function(item) return RATE[item] end }
VS.Crafting = { Evaluate = function() return EVAL end, LoadItems = function() end }
VS.Recipes = { ReadRecipe = function(id) return RECIPES[id] end }
VS.Prices = { Cheapest = function() return 1 end }
"""

c = Checker()


def fresh(with_auctionator=True):
    lua = new_lua()
    lua.execute(STANDINS)
    if with_auctionator:
        lua.execute("AF = MakeAuctionatorFrame()")
    load(lua, "UI/ProfessionsWindow.lua")
    lua.execute("""
      for _, f in ipairs(FRAMES) do if f.scripts.OnEvent and f.events.TRADE_SKILL_SHOW then f.scripts.OnEvent(f, "TRADE_SKILL_SHOW") end end
      RunTimers()
      function Own() for _, f in ipairs(FRAMES) do if f.text and f.parent == FORM then return f end end end
      function OwnText() local f = Own(); return f and f.shown and f.text:GetText() or nil end
      function Pick(recipe) RECIPE = recipe; FORM:Init(); if AF and AF.shown then AF:UpdateTotal() end; RunTimers() end
    """)
    return lua


lua = fresh()
L = lua.eval
lua.execute("AF:UpdateTotal()")
c.check(L("AF.Total:GetText()") == "To Craft: 752712c\nProfit: 34741c\n<gold>Sell rate: |r<white><green>64%|r (16 of 25 sold)|r",
        "Auctionator's lines showing: Sell rate added after them")
c.check(L("AF:GetHeight()") == 48, "its frame grows by one line (16)")
c.check(L("OwnText()") is None, "Profiteer's own block stays hidden")

lua.execute("Pick({ recipeID = 200, name = 'Iron Buckle' })")
c.check(L("AF.Total:GetText()") == "To Craft: 752712c\nProfit: 34741c" and L("AF:GetHeight()") == 32,
        "a recipe with no sales yet: Auctionator's lines untouched")

lua.execute("RECIPE = { recipeID = 100, name = 'Arcanite Rod' }; AF:Hide(); Pick(RECIPE)")
c.check(L("OwnText()") == "<gold>To Craft: |r<white>752712c|r\n<gold>Profit: |r<white>34741c|r\n"
        "<gold>Sell rate: |r<white><green>64%|r (16 of 25 sold)|r",
        "Auctionator's crafting info turned off: Profiteer shows To Craft, Profit and Sell rate")
c.check(L("Own().height") == 48, "three lines tall")

lua.execute("AF:Show(); Pick(RECIPE)")
c.check(L("OwnText()") is None, "Auctionator's showing again: Profiteer's block hides")

lua = fresh(with_auctionator=False)
L = lua.eval
lua.execute("Pick(RECIPE)")
c.check(L("OwnText()") is not None and L("OwnText()").count("\n") == 2,
        "no Auctionator frame at all: Profiteer's own three lines")
lua.execute("EVAL = { cost = 5000, unpriced = 1, profit = nil }; Pick(RECIPE)")
c.check("To Craft: |r<white>5000c +?|r" in L("OwnText()") and "Profit: |r<white>?|r" in L("OwnText()"),
        "a material with no price: To Craft '+?', Profit '?'")
lua.execute("EVAL = { cost = 5000, unpriced = 0, profit = -1200 }; Pick(RECIPE)")
c.check("Profit: |r<white><red>-1200c|r|r" in L("OwnText()"), "a loss shows in red with a minus")
lua.execute("RECIPES[300] = { reagents = { { itemID = 1, quantity = 1 } } }; Pick({ recipeID = 300, name = 'Enchant' })")
c.check(L("OwnText()") == "<gold>To Craft: |r<white>5000c|r", "an enchant (no item made): To Craft only")
lua.execute("SETTINGS.sellRateTooltip = false; Pick({ recipeID = 100, name = 'Arcanite Rod' })")
c.check("Sell rate" not in L("OwnText()") and L("OwnText()").count("\n") == 1, "Your sell rate off: no Sell rate line")
lua.execute("SETTINGS.professionProfits = false; Pick(RECIPE)")
c.check(L("OwnText()") is None, "both settings off: nothing shown")

# Sales.RateText, as tooltips and this line word it
lua = new_lua()
lua.execute(STANDINS + r"""
function GetRealmName() return "" end
function UnitFactionGroup() return "Horde" end
function time() return 0 end
C_Item = { GetItemInfo = function(x) return x end }
VS.Fire = function() end
VendorSniperDB = { salesSeenMerged = true, sales = { [" Horde"] = {
  ["Arcanite Rod"] = { s = 16, e = 9, c = 0 }, ["Iron Buckle"] = { s = 1, e = 1, c = 0 },
  ["Felcloth"] = { s = 1, e = 9, c = 0 }, ["Cancelled"] = { s = 0, e = 0, c = 3 } } } }
""")
load(lua, "Sales.lua")
rt = lua.eval("VS.Sales.RateText")
c.check(rt("Arcanite Rod") == "<green>64%|r (16 of 25 sold)", "RateText: 64% in green, with the counts")
c.check(rt("Felcloth") == "<red>10%|r (1 of 10 sold)", "RateText: under 30% in red")
c.check(rt("Iron Buckle") == "1 of 2 sold", "RateText: too few to call a rate: just the counts")
c.check(rt("Cancelled") is None and rt("Never Listed") is None, "RateText: nothing sold or expired: nil")
c.done()
