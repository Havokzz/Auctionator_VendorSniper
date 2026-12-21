"""Loads the whole add-on, builds real Merchant's Favor tab rows and checks how a hand-in's Favor shows: the
number coloured by amount (white 5, green 10, blue 15-20, purple 30, orange 40) with the Favor icon after it,
and the row's tooltip says "Hand it in for N Merchant's Favor" in green."""
from harness import ADDON_NAME, GAME, RECORDING_TOOLTIP, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(RECORDING_TOOLTIP)
lua.execute("C_CurrencyInfo = { GetCurrencyInfo = function(id) if id == 3402 then return { iconFileID = 999 } end end }")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
INITIALIZERS = {{}}
VS.UI.CreateFavorTab(CreateFrame("Frame"))
INIT = INITIALIZERS[#INITIALIZERS]
COLOURS = {{}}
function Row(favor, expected)
  local row = CreateFrame("Button")
  rawset(row, "vsBuilt", false) -- a new row (the stand-in frame answers every unknown field)
  INIT(row, {{ itemID = 1, name = "Expert Textiles", favor = favor, expected = expected, age = 0, crate = 107,
    fills = {{}}, total = 5707, perFavor = 380, fillPerFavor = 373, level = 20 }})
  return row
end
function FavorText(favor, expected)
  local row = Row(favor, expected)
  -- the cell's text, as set (the stand-in font string keeps it in __text)
  local cell = row.favor
  return rawget(cell, "__text")
end
""")
c = Checker()
L, X = lua.eval, lua.execute
# record what the favor cell is set to
X("""
SET = {}
local mt = getmetatable(CreateFrame("Frame"))
local index = mt.__index
mt.__index = function(self, key)
  if key == "SetText" then return function(s, t) rawset(s, "__text", t) end end
  return index(self, key)
end
""")
cases = [(5, "|cffffffff", "white"), (10, "|cff1eff00", "green"), (15, "|cff3399ff", "blue"),
         (20, "|cff3399ff", "blue"), (30, "|cffa335ee", "purple"), (40, "|cffff8000", "orange")]
for favor, code, colour in cases:
    text = L(f"FavorText({favor})")
    c.check(text == f"{code}{favor}|r |T999:0|t", f"{favor} Favor: {colour}, with the Favor icon ({text!r})")
c.check(L("FavorText(20, true)") == "|cff3399ff20|r|cff808080?|r |T999:0|t", "a Favor not confirmed yet: a grey ?")
X("ROW = Row(15); ROW.__scripts.OnEnter(ROW)")
lines = list(L("TT.lines").values())
c.check(lines[1] == "Hand it in for 15 Merchant's Favor",
        "the tooltip's first line under the crate: Hand it in for 15 Merchant's Favor")
c.done()
