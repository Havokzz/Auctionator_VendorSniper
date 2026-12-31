"""Loads the whole add-on and builds the real Crafting tab: the skill-up colours read from the profession window, the
sortable column headers, the list grouped by profession (and folded up), the opened recipe's materials under it, and
the chance of a loss on a craft that sells best disenchanted."""
from harness import ADDON_NAME, GAME, RECORDING_TOOLTIP, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(RECORDING_TOOLTIP)
lua.execute(r"""
-- the items: products 1-6, their materials 101-106; prices and vendor prices in copper
NAMES = { "Zinc Rod", "Silk Bag", "Apple Pie", "Bracers", "Linen Belt", "Mystery" }
PRICES = { [1] = 1000, [2] = 3000, [3] = 500, [5] = 200, [101] = 400, [102] = 900, [103] = 100, [104] = 1000,
  [105] = 300, [11083] = 300, [11134] = 2000, [11138] = 3000 }
local function IdOf(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
C_Item.GetItemInfoInstant = IdOf
C_Item.GetItemInfo = StrictItemInfo(function(item)
  local id = IdOf(item)
  local name = NAMES[id] or ("Mat" .. id)
  if id == 4 then -- a level 33 green
    return name, "|Hitem:4|h[Bracers]|h", 2, 33, 28, "Armor", "Mail", 1, "INVTYPE_WRIST", 1, 10, 4, 3, BIND or 2
  end
  return name, "|Hitem:" .. id .. "|h[" .. name .. "]|h", 1, 20, 0, "Trade Goods", "x", 20, "", 1, 0, 7, 0
end)
-- the profession window: which one is open, and its recipes { id, difficulty }
WINDOWS = { Tailoring = { { 2, 0 }, { 5, 3 } }, Blacksmithing = { { 1, 1 }, { 4, 2 }, { 6, 0 } }, Cooking = { { 3, 0 } } }
local function Find(id)
  for _, recipe in ipairs(WINDOWS[OPEN]) do if recipe[1] == id then return recipe end end
end
C_TradeSkillUI = {
  IsTradeSkillReady = function() return true end,
  GetBaseProfessionInfo = function() return { professionName = OPEN, professionID = 1 } end,
  GetAllRecipeIDs = function()
    local ids = {}
    for _, recipe in ipairs(WINDOWS[OPEN]) do ids[#ids + 1] = recipe[1] end
    return ids
  end,
  GetRecipeInfo = function(id) return { name = NAMES[id], learned = true, icon = 1, relativeDifficulty = Find(id)[2] } end,
  GetRecipeSchematic = function(id)
    return { outputItemID = id, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
      { reagents = { { itemID = 100 + id } }, reagentType = Enum.CraftingReagentType.Basic, quantityRequired = 1 } } }
  end,
}
Enum.CraftingReagentType = { Basic = 1 }
function OpenWindow(name) OPEN = name; Fire("TRADE_SKILL_SHOW"); RunTimers() end
function CreateDataProvider(rows) ROWS = rows; return rows end
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
VS.Prices.Auction = function(id) return PRICES[id] end
ENCHANTER = true
IsPlayerSpell = function(id) return id == 13262 and ENCHANTER end; IsSpellKnown = IsPlayerSpell
VS.Prices.AuctionByLink = function() return nil end
for name in pairs(WINDOWS) do OpenWindow(name) end
INITIALIZERS = {{}}
-- the header buttons (the only plain buttons), and the By profession box
HEADERS, CHECK = {{}}, nil
local Create = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local frame = Create(kind, name, parent, template)
  if kind == "Button" and not template then HEADERS[#HEADERS + 1] = frame end
  if kind == "CheckButton" then CHECK = frame end
  if template == "SearchBoxTemplate" then SEARCH = frame end
  return frame
end
PANEL = VS.UI.CreateCraftingTab(Create("Frame"))
CreateFrame = Create
INIT = INITIALIZERS[#INITIALIZERS]
""")
lua.execute(r"""
rawset(PANEL, "IsShown", function() return true end)
PANEL.__scripts.OnShow(PANEL)
function Header(i) HEADERS[i].__scripts.OnClick(HEADERS[i]) end
function List()
  local out = {}
  for _, row in ipairs(ROWS) do
    out[#out + 1] = row.kind == "group" and ("[" .. row.profession .. " " .. row.count .. (row.folded and " +" or "") .. "]")
      or row.kind or row.name
  end
  return table.concat(out, ", ")
end
function Named(name) for _, row in ipairs(ROWS) do if row.name == name or row.profession == name and row.kind then
  return row end end end
-- a row drawn for real: the text its cells were set to
local mt = getmetatable(CreateFrame("Frame"))
local index = mt.__index
mt.__index = function(self, key)
  if key == "SetText" then return function(s, t) rawset(s, "__text", t) end end
  return index(self, key)
end
function Draw(name)
  local row = CreateFrame("Button")
  rawset(row, "vsBuilt", false)
  INIT(row, Named(name))
  return row
end
function Cell(name, key) return rawget(Draw(name)[key], "__text") end
function Click(name) local row = Draw(name); row.__scripts.OnClick(row) end
function Tip(name)
  local row = Draw(name)
  rawset(row.revenue, "GetLeft", function() return nil end)
  row.__scripts.OnEnter(row)
  return table.concat(TT.lines, "\n")
end
""")
c = Checker()
L, X = lua.eval, lua.execute


def order(expected, what):
    seen = L("List()")
    c.check(seen == expected, f"{what} ({seen})")


c.check(L("#HEADERS") == 7, f"seven sortable headers ({L('#HEADERS')})")
# profits: Silk Bag 1950, Zinc Rod 550, Bracers 418, Apple Pie 375, Linen Belt -110; Mystery has no price
order("Silk Bag, Zinc Rod, Bracers, Apple Pie, Linen Belt, Mystery", "by profit, as before; the unknown one last")

for name, code, colour in (("Silk Bag", "|cffff8040", "orange"), ("Zinc Rod", "|cffffff00", "yellow"),
                           ("Bracers", "|cff40bf40", "green"), ("Linen Belt", "|cff808080", "grey")):
    text = L(f"Cell('{name}', 'profession')")
    c.check(text.startswith(code), f"{name}: its profession is {colour} ({text})")

X("Header(7)")
order("Silk Bag, Apple Pie, Mystery, Zinc Rod, Bracers, Linen Belt", "by skill-up: orange first, then by profit")
X("Header(7)")
order("Linen Belt, Bracers, Zinc Rod, Silk Bag, Apple Pie, Mystery", "again: reversed")
X("Header(4)")
order("Apple Pie, Linen Belt, Zinc Rod, Silk Bag, Bracers, Mystery", "by cost: cheapest first, no price last")
X("Header(4)")
order("Bracers, Silk Bag, Zinc Rod, Linen Belt, Apple Pie, Mystery", "again: dearest first, no price still last")
X("Header(1)")
order("Apple Pie, Bracers, Linen Belt, Mystery, Silk Bag, Zinc Rod", "by name")
X("Header(2)")
order("Silk Bag, Zinc Rod, Bracers, Apple Pie, Linen Belt, Mystery", "back to profit, highest first")

X("CHECK.GetChecked = function() return true end; CHECK.__scripts.OnClick(CHECK)")
order("[Blacksmithing 3], Zinc Rod, Bracers, Mystery, [Cooking 1], Apple Pie, [Tailoring 2], Silk Bag, Linen Belt",
      "by profession: a heading each, sorted by profit inside")
X("Click('Zinc Rod')")
order("[Blacksmithing 3], Zinc Rod, mathead, mat, Bracers, Mystery, [Cooking 1], Apple Pie, [Tailoring 2], Silk Bag,"
      " Linen Belt", "a clicked recipe opens its materials under it")
X("Click('Blacksmithing')")
order("[Blacksmithing 3 +], [Cooking 1], Apple Pie, [Tailoring 2], Silk Bag, Linen Belt", "a clicked heading folds up")
X("Click('Blacksmithing')")
order("[Blacksmithing 3], Zinc Rod, Bracers, Mystery, [Cooking 1], Apple Pie, [Tailoring 2], Silk Bag, Linen Belt",
      "and unfolds, with its opened recipe closed")

# 2-5 dust at 3s, 1-2 essence at 20s, a shard at 30s, after the 5% cut, against 10s: 2 and 3 dust lose (5s70c, 8s55c)
tip = L("Tip('Bracers')")
c.check("Chance of a loss, disenchanting one | |cffffff0038%|r" in tip, f"2 or 3 Soul Dust is a loss: 38% ({tip!r})")
c.check("kill-up" not in tip, "no skill-up line in the tooltip: the Prof. column shows it")
c.check("Chance of a loss" not in L("Tip('Silk Bag')"), "no loss chance on a craft sold as it is")

# how each craft sells best; without Enchanting, only Bind on Pickup crafts aren't disenchanted
c.check(L("Cell('Bracers', 'revenue')").endswith("|cffa335ee(DE)|r"), "disenchanting: a purple DE")
c.check(L("Cell('Silk Bag', 'revenue')").endswith("|cff40ff40(AH)|r"), "the auction house: a green AH")
c.check("Sells for |cffa335ee(DE)|r" in tip, "the tooltip says it the same way")
X("ENCHANTER = false; PANEL.__scripts.OnShow(PANEL)")
c.check(L("Cell('Bracers', 'revenue')").endswith("|cffa335ee(DE)|r"), "no Enchanting, Bind on Equip: still DE")
X("BIND = 0; PANEL.__scripts.OnShow(PANEL)")
c.check(L("Cell('Bracers', 'revenue')").endswith("|cffa335ee(DE)|r"), "no Enchanting, no binding at all: still DE")
X("BIND = 1; PANEL.__scripts.OnShow(PANEL)")
c.check("(DE)" not in L("Cell('Bracers', 'revenue')") and L("Cell('Bracers', 'revenue')").endswith("|cff4dbfff(vendor)|r"),
        "no Enchanting, Bind on Pickup: the next best, a blue vendor")
c.check("Chance of a loss" not in L("Tip('Bracers')"), "and no chance of a loss from disenchanting")
X("PRICES[4] = 900")
X("PANEL.__scripts.OnShow(PANEL)")
c.check(L("Cell('Bracers', 'revenue')").endswith("|cff40ff40(AH)|r"), "or the auction house when that pays more")
X("PRICES[4] = nil; ENCHANTER = true; PANEL.__scripts.OnShow(PANEL)")
c.check(L("Cell('Bracers', 'revenue')").endswith("|cffa335ee(DE)|r"), "Bind on Pickup, with Enchanting: DE")
X("TT.lines = {}; HEADERS[3].__scripts.OnEnter(HEADERS[3])")
c.check(any("only count as DE on a character with Enchanting" in str(t) for t in L("TT.lines").values()),
        "the Sells for header explains the three")

X("PRICES[11138] = nil")
c.check(L("VS.Crafting.LossChance(VS.Crafting.GetRows()[1])") is None, "none when a price is missing")

X("for _, p in pairs(VS.Recipes.GetProfessions()) do for _, r in pairs(p.recipes) do r.difficulty = nil end end"
  " PANEL.__scripts.OnShow(PANEL)")
c.check(L("Cell('Silk Bag', 'profession')").startswith("|cffffffff"), "saved before this version: white, not grey")
c.check("Open your Tailoring window once" in L("Tip('Silk Bag')"), "and the tooltip says how to get the colour")
X("rawset(_G, 'ProfessionsFrame', { IsShown = function() return true end }); WINDOWS.Tailoring[1][2] = 1;"
  " OPEN = 'Tailoring'; Fire('SKILL_LINES_CHANGED'); RunTimers()")
c.check(L("Cell('Silk Bag', 'profession')").startswith("|cffffff00"), "a skill point turns it yellow by itself")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")

# a recipe on cooldown: a clock before its name and the time left instead of how many the bags are good for
X("""COOLING = {}
issecretvalue = function() return false end -- cooldowns can be read (hidden ones: test_cooldowns.py)
C_Secrets = { ShouldCooldownsBeSecret = function() return false end }
C_TradeSkillUI.GetRecipeCooldown = function() end
C_Spell.GetSpellCooldown = function(id) return { startTime = COOLING[id] and GetTime() - 60 or 0, duration = COOLING[id] or 0 } end
C_Item.GetItemCount = function() return 7 end
if ROWS[1].kind == "group" then VendorSniperDB.craftGroup = false end
VS.Fire("CRAFTING_CHANGED"); RunTimers()""")
c.check(L("Cell('Silk Bag', 'craftable')") == 7 and "PocketWatch" not in L("Cell('Silk Bag', 'name')"),
        "no cooldown: how many the bags are good for, as before")
X('COOLING[2] = 24 * 3600; VS.Fire("CRAFTING_CHANGED"); RunTimers()')
c.check(L("Cell('Silk Bag', 'craftable')") == "|cffff804023h 59m|r" and "PocketWatch" in L("Cell('Silk Bag', 'name')"),
        "on cooldown: a clock before its name, and the time left")
c.check("On cooldown: ready in 23h 59m." in L("Tip('Silk Bag')") and "materials for 7" in L("Tip('Silk Bag')"),
        "its tooltip says so, and how many the bags are good for")
c.check("cooldown" not in L("Tip('Apple Pie')").lower(), "other recipes' tooltips don't mention it")
X('if VS.UI and not Named("cooldown") then Click("Silk Bag") end')
kinds = L("List()").split(", ")
at = kinds.index("Silk Bag")
c.check(kinds[at + 1:at + 4] == ["cooldown", "mathead", "mat"], f"opened: a warning line above its materials ({kinds})")
X('for _, row in ipairs(ROWS) do if row.kind == "cooldown" then NOTE = CreateFrame("Button"); rawset(NOTE, "vsBuilt", false)'
  ' INIT(NOTE, row) end end')
note = L('rawget(NOTE.note, "__text")')
c.check("On cooldown: you can't craft this for another 23h 59m." in note and "still buy the materials" in note,
        "it says it can't be crafted for how long, and that the materials can still be bought")
X('for _, row in ipairs(ROWS) do if row.name == "Apple Pie" then INIT(NOTE, row) end end')
c.check(L('rawget(NOTE.note, "__text")') == "", "the same row used for another recipe: no warning left on it")
c.check(L("(function() for _, r in ipairs(ROWS) do if r.kind == 'mat' then return r.toBuy ~= nil and not r.blocked end end end)()"),
        "its materials are listed to buy as always")
X('Click("Silk Bag"); VendorSniperDB.craftSort, VendorSniperDB.craftSortDescending = "craftable", true; VS.Fire("CRAFTING_CHANGED"); RunTimers()')
c.check(L("ROWS[#ROWS].name") == "Silk Bag", "sorted by how many can be crafted now: it comes last")

# the search box: by the crafted item's name or the recipe's, any order of words, in folded professions too
X("""COOLING = {}
VendorSniperDB.craftSort, VendorSniperDB.craftSortDescending, VendorSniperDB.craftGroup = "name", false, false
for _, p in pairs(VS.Recipes.GetProfessions()) do for id, r in pairs(p.recipes) do
  if id == 6 then r.name = "Transmute: Riddle" end end end
STOPS = 0; local stop = VS.CraftBuy.Stop; VS.CraftBuy.Stop = function(...) STOPS = STOPS + 1 return stop(...) end
function Search(text) rawset(SEARCH, "GetText", function() return text end); SEARCH.__scripts.OnTextChanged(SEARCH, true); return List() end""")
everything = L("Search('')") if L("Search('zzz')") is not None else ""
c.check(len(everything.split(", ")) == 6, f"no search: every craft ({everything})")
c.check(L("Search('SILK')") == "Silk Bag" and L("Search('  bag silk ')") == "Silk Bag", "part of a name, any case and order")
c.check(L("Search('transmute')") == "Mystery", "a recipe's own name finds the item it makes")
c.check(L("Search('in')") == "Linen Belt, Zinc Rod", "several match: all of them, in the list's order")
c.check(L("Search('silk rod')") == "", "every word has to match")
X('Search("silk"); Click("Silk Bag"); STOPS = 0; Search("sil")')
c.check("mat" in L("List()").split(", ") and L("STOPS") == 0, "an opened craft that still matches stays open")
X('Search("pie")')
c.check(L("List()") == "Apple Pie" and L("STOPS") > 0, "one that no longer matches closes, and stops buying for it")
X('Search(""); VS.SetSetting("craftGroup", true); RunTimers(); Click("Cooking")')
c.check("[Cooking 1 +]" in L("List()") and "Apple Pie" not in L("List()"), "by profession, Cooking folded up")
c.check(L("Search('pie')") == "[Cooking 1], Apple Pie", "a search shows it all the same")
c.check("[Cooking 1 +]" in L("Search('')"), "and it's folded up again afterwards")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")

# enchants: nothing to sell, but their materials can be bought from here
X("""SAID = {}; VS.Print = function(text, ...) SAID[#SAID + 1] = select("#", ...) > 0 and text:format(...) or text end
NAMES[51], NAMES[52], NAMES[53] = "Enchant Bracer - Minor Agility", "Enchant Boots - Minor Speed", "Enchant Cloak - Unknown"
WINDOWS.Enchanting = { { 1, 1 }, { 51, 0 }, { 52, 3 }, { 53, 2 } } -- the rod is an item, the rest are enchants
PRICES[151], PRICES[152] = 700, 90000
local Info, Schematic = C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetRecipeSchematic
C_TradeSkillUI.GetRecipeInfo = function(id) local info = Info(id); info.learned = id ~= 53; return info end
C_TradeSkillUI.GetRecipeSchematic = function(id) local s = Schematic(id); if id > 50 then s.outputItemID = nil end return s end
VendorSniperDB.craftSort, VendorSniperDB.craftSortDescending, VendorSniperDB.craftGroup = "profit", true, false
OpenWindow("Enchanting"); Search("")""")
names = L("List()").split(", ")
c.check(names[-2:] == ["Enchant Boots - Minor Speed", "Enchant Bracer - Minor Agility"],
        f"the enchants you know come last, by name; one you haven't learned isn't listed ({names[-3:]})")
c.check(L("SAID[#SAID]") == "learned 3 Enchanting recipes for the Crafting tab.", "chat counts them too")
for sort, down in (("cost", False), ("cost", True), ("name", False), ("craftable", True), ("difficulty", False)):
    X(f'VendorSniperDB.craftSort, VendorSniperDB.craftSortDescending = "{sort}", {str(down).lower()}; VS.Fire("CRAFTING_CHANGED"); RunTimers()')
    c.check(all("Enchant" in n for n in L("List()").split(", ")[-2:]), f"last when sorted by {sort}{' (highest first)' if down else ''} too")
E = "Enchant Bracer - Minor Agility"
c.check(L(f"Cell('{E}', 'name')") == "Bracer - Minor Agility" and L(f"Cell('{E}', 'cost')") == L("VS.FormatMoney(700)"),
        "its name without the Enchant in front, and what it costs")
c.check(L(f"Cell('{E}', 'profit')") == "|cff808080-|r" and L(f"Cell('{E}', 'revenue')") == "|cff808080-|r",
        "no price or profit, and no loss in red either")
c.check("can't be sold" in L(f"Tip('{E}')") and L("TT.shown") == "SetSpellByID 51" and "No auction" not in L(f"Tip('{E}')"),
        "its tooltip: the enchant itself, its materials, and why it's down there")
X(f"Click('{E}')")
c.check(f"{E}, mathead, mat, " in L("List()") + ", ", "opened: its materials, to buy like any other craft's")
c.check(L("(function() for _, r in ipairs(ROWS) do if r.kind == 'mat' then return r.itemID end end end)()") == 151, "the right ones")
X("ASKED = nil; Auctionator = { API = { v1 = { MultiSearchAdvanced = function(_, terms) ASKED = terms end } } };"
  " VS.Crafting.SearchReagents(Named('" + E + "'), 2)")
c.check(L("#ASKED") == 1 and L("ASKED[1].searchString") == "Mat151", "Search looks for its materials only, not for the enchant")
c.check(L("Search('agility')").split(", ")[0] == E, "the search box finds it")
X('Search(""); VS.SetSetting("craftGroup", true); RunTimers()')
c.check("[Enchanting 3], Zinc Rod, Enchant" in L("List()"), "by profession: under Enchanting, after what can be sold")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")

# Buy missing didn't get everything: the tab says so, and stays ready to try again
X("""VS.SetSetting("craftGroup", false); RunTimers(); Search("agility")
if not Named("mat") and #ROWS == 1 then Click("Enchant Bracer - Minor Agility") end
function Kinds() local out = {} for _, r in ipairs(ROWS) do out[#out + 1] = r.kind or "craft" end return table.concat(out, " ") end
function Note(kind) for _, r in ipairs(ROWS) do if r.kind == kind then local row = CreateFrame("Button")
  rawset(row, "vsBuilt", false); INIT(row, r); return row end end end
VS.Fire("CRAFT_BUY_DONE", { { itemID = 151, name = "Mat151", why = "costs over 5s" } })""")
c.check(L("Kinds()") == "craft notbought mathead mat", f"a red line above the materials ({L('Kinds()')})")
note = L('rawget(Note("notbought").note, "__text")')
c.check("Not bought:" in note and "Mat151 (costs over 5s)" in note, "it names what wasn't bought and why")
c.check(L("(function() for _, r in ipairs(ROWS) do if r.kind == 'mat' then return r.need end end end)()") == 1,
        "the crafts stay as they were, so Buy missing can be pressed again")
X('local row = Note("notbought"); row.__scripts.OnEnter(row)')
c.check("It has gone up since then" in " ".join(L("TT.lines").values()), "its tooltip says how to get past an old price")
X('VS.Fire("CRAFT_BUY_DONE", { { itemID = 151, name = "Mat151", why = "no gold was spent", unclear = true } })')
c.check("(left out)" in L('rawget(Note("mat").name, "__text")'), "one that may have been bought after all is unticked")
X('Click("Enchant Bracer - Minor Agility"); Click("Enchant Bracer - Minor Agility")')
c.check("notbought" not in L("Kinds()"), "opening the recipe again: the line is gone")
X('VS.Fire("CRAFT_BUY_DONE", {})')
c.check("notbought" not in L("Kinds()") and L("(function() for _, r in ipairs(ROWS) do if r.kind == 'mat' then return r.need end end end)()") == 0,
        "everything bought: no line, and crafts back to 0 as before")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")
c.done()
