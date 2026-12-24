"""Loads the whole add-on and runs the real item tooltip hook on gear: the "Disenchant" value is green when its
materials, after the auction house's 5% cut, are worth more than both the item's own auction price and its vendor
price; red when they're worth less than either; white with nothing to compare, a material without a price, or the
"Colour the disenchant value" option off. Each material's line and the "Usually" line are coloured the same way, and
orange when it depends on how many come out."""
from harness import ADDON_NAME, GAME, RECORDING_TOOLTIP, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(RECORDING_TOOLTIP)
lua.execute("""
GREEN_FONT_COLOR = { WrapTextInColorCode = function(_, t) return "<green>" .. t end }
RED_FONT_COLOR = { WrapTextInColorCode = function(_, t) return "<red>" .. t end }
ORANGE_FONT_COLOR = { WrapTextInColorCode = function(_, t) return "<orange>" .. t end }
WHITE_FONT_COLOR = { WrapTextInColorCode = function(_, t) return "<white>" .. t end }
TooltipUtil = false -- the hook then reads the item from the tooltip (GetItem)
-- the game's tooltip hooks (as on Forever): the item one is what shows gear lines
TooltipDataProcessor = { AllTypes = "all", AddTooltipPostCall = function(kind, fn)
  if kind == Enum.TooltipDataType.Item then ITEM_HOOKS[#ITEM_HOOKS + 1] = fn end end }
ITEM_HOOKS = {}
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
-- the gear: disenchants into 10000 (9500 after the cut); its auction and vendor prices set per check
VALUE, UNPRICED, AUCTION, SELL = 10000, false, nil, nil
VS.Disenchant.GetValue = function() return VALUE, {{ {{ 10940, 1, 2, 1 }} }}, UNPRICED end
VS.Prices.AuctionByLink = function() return AUCTION end
VS.Prices.Auction = function() return 5000 end
C_Item.GetItemInfo = StrictItemInfo(function() return "Green Vest", TT.item, 2, 20, 15, "Armor", "Leather", 1,
  "INVTYPE_CHEST", 1, SELL, 4 end)
TT.item = "|Hitem:2000|h[Green Vest]|h"
DEBUG = {{}}
VS.Debug = function(fmt, ...) DEBUG[#DEBUG + 1] = string.format(fmt, ...) end
function DisenchantLine()
  GameTooltip:SetOwner()
  for _, hook in ipairs(ITEM_HOOKS) do hook(GameTooltip, {{}}) end
  for _, line in ipairs(TT.lines) do
    if line:find("^Disenchant |") then return line end
  end
end
""")
c = Checker()
L, X = lua.eval, lua.execute


def line(setup):
    X(setup)
    return L("DisenchantLine()")


c.check(L("#ITEM_HOOKS") > 0, "the item tooltip hooks are in place")
c.check(line("AUCTION, SELL = 8000, 1000").startswith("Disenchant | <green>"),
        "worth 9500 after the cut, on sale for 80s and vendors for 10s: green")
c.check(line("AUCTION, SELL = 12000, 1000").startswith("Disenchant | <red>"),
        "on sale for 1g20s: disenchanting is worth less: red")
c.check(line("AUCTION, SELL = nil, 9800").startswith("Disenchant | <red>"),
        "no auction price, a vendor pays 98s: red")
c.check(line("AUCTION, SELL = nil, 2000").startswith("Disenchant | <green>"), "no auction price, vendor 20s: green")
c.check(line("AUCTION, SELL = nil, nil").startswith("Disenchant | <white>"), "nothing to compare with: white")
c.check(line("AUCTION, SELL, UNPRICED = 8000, 1000, true").startswith("Disenchant | <white>"),
        "a material without a price: white (the value is too low to judge)")
c.check(line("UNPRICED = false; VendorSniperDB.disenchantColor = false").startswith("Disenchant | <white>"),
        "the option off: white")

# a level 60 green: 75% 1-2 Illusion Dust, 22% 1-2 Greater Eternal Essence, 3% a Large Brilliant Shard
X("""
VendorSniperDB.disenchantColor = true
local prices = { [16204] = 3600, [16203] = 30600, [14344] = 19295 }
VS.Prices.Auction = function(id) return prices[id] end
VS.Disenchant.GetValue = function() return 14726, { { 16204, 1, 2, 0.75 }, { 16203, 1, 2, 0.22 },
  { 14344, 1, 1, 0.03 } }, false end
function Colours()
  DisenchantLine()
  local out = {}
  for _, line in ipairs(TT.lines) do
    if line:find("^Disenchant |") or line:find("^   %d+%%") or line:find("^   Usually") then
      out[#out + 1] = line:match("| <(%a+)>") or "plain"
    end
  end
  return table.concat(out, " ")
end
""")


def colours(setup):
    X(setup)
    return L("Colours()")


# the average, dust, essence, shard, "Usually"
for setup, expected, why in (
    ("AUCTION, SELL = nil, 15585", "red red green green red", "a vendor pays 1g55s85c: only the essence and shard beat it"),
    ("AUCTION, SELL = 5000, 1000", "green orange green green orange", "on sale for 50s: one dust is worth less, two more"),
    ("AUCTION, SELL = 40000, 1000", "red red orange red red", "on sale for 4g: only two essences beat it"),
    ("AUCTION, SELL = nil, nil", "white plain plain plain orange", "nothing to compare with: as it was before"),
    ("SELL = 15585; VendorSniperDB.disenchantColor = false", "white plain plain plain orange", "the option off: the same"),
):
    seen = colours(setup)
    c.check(seen == expected, f"{why} ({seen})")
errors = [text for text in L("DEBUG").values() if "tooltip error" in text]
c.check(not errors, f"no errors in the tooltip ({errors})")
c.done()
