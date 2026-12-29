"""Loads the whole add-on and checks which link the Gear tab judges "of the ..." gear by: only a link with the
suffix's bonus has its stats (the auction house gives the ID of the suffix's name instead, which brings none). With
stand-ins for Forever Leveling BiS and Polestar, and with neither."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

KNIGHT, BONUS = 14334, 12755  # "of the Knight": its name's ID, and its bonus on Huntsman's Bands (9886)

SETUP = r"""
ASKED = {}
-- an upgrade only for a link that has the bonus with the stats
local function HasStats(link) return link:find("1:%d+", 1) and link:find(":%d*:1:12755") ~= nil end
function UseFLB()
  ForeverLevelingBiS_API = { version = 9, UPGRADE_GAIN = 1, OnChanged = function() end,
    GetSpecLines = function() return { { spec = "retribution", label = "Retribution" } } end,
    GetGain = function(link) ASKED[#ASKED + 1] = link; return HasStats(link) and 5 or -3 end }
end
function UsePolestar()
  Polestar = { Gear = { CompareToEquipped = function(link)
    ASKED[#ASKED + 1] = link; return { delta = HasStats(link) and 5 or -3 } end } }
end
rawset(_G, "ForeverLevelingBiS_API", false); rawset(_G, "Polestar", false)
C_Item.GetItemInfoInstant = function(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
C_Item.GetItemInfo = StrictItemInfo(function(item)
  local id = C_Item.GetItemInfoInstant(item)
  if NOT_LOADED then return nil end
  local bonus = tostring(item):match("^item:%d+::::::::::::1:(%d+)$") -- the form the game answers with stats
  local link = bonus and ("|Hitem:%d::::::::60:1486:::1:%d::::::|h[Bands of the Knight]|h"):format(id, bonus)
    or ("|Hitem:%d::::::::60:1486:::::::::|h[Bands]|h"):format(id)
  return "Bands", link, 2, 50, 45, "Armor", "Mail", 1, "INVTYPE_WRIST", 1, 5000, 4, 3
end)
INFO = { itemID = 9886, link = "plain", equipLoc = "INVTYPE_WRIST", itemLevel = 50, reqLevel = 45, sellPrice = 5000 }
function Ask(id, suffix)
  ASKED = {}
  VS.Gear.ForgetVerdicts()
  return tostring((VS.Gear.Upgrade(id, suffix, INFO, true)))
end
"""


def game(use=""):
    lua = new_lua()
    lua.execute(GAME)
    lua.execute(SETUP)
    for path in toc_files():
        load(lua, path)
    lua.execute(f'rawset(_G, "VendorSniperDB", {{}}); Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN")')
    lua.execute(use)
    return lua


c = Checker()

lua = game("UseFLB()")
L = lua.eval
c.check(L(f"VS.GearSuffixes.Bonus(9886, {KNIGHT})") == BONUS, "the table: of the Knight on Huntsman's Bands")
c.check(L(f"VS.GearSuffixes.Bonus(9886, {BONUS})") is None, "a number that isn't a suffix's name: none")
c.check(L(f"VS.GearSuffixes.Bonus(1, {KNIGHT})") is None, "an item without suffixes: none")
c.check(L(f"Ask(9886, {KNIGHT})") == "true" and f"1:{BONUS}" in L("ASKED[1]"),
        "Forever Leveling BiS is asked about the version with its stats")
c.check(L("Ask(9886, nil)") == "false" and str(BONUS) not in L("ASKED[1]"), "the plain item: its own link")
c.check(L("Ask(9886, 99999)") == "false" and L("#ASKED") > 0, "a suffix the table doesn't have: the plain item")
lua.execute("NOT_LOADED = true")
c.check(L(f"Ask(9886, {KNIGHT})") == "pending", "not loaded yet: no verdict for now")
lua.execute("NOT_LOADED = false")

lua.execute(f"""
REAL = "|Hitem:9886::::::::60:1486:::1:{BONUS}:1:28:5247:::::|h[A listing]|h"
rawset(_G, "C_AuctionHouse", C_AuctionHouse)
C_AuctionHouse.GetNumItemSearchResults = function() return 1 end
C_AuctionHouse.GetItemSearchResultInfo = function() return {{ itemLink = REAL }} end
Fire("ITEM_SEARCH_RESULTS_UPDATED", {{ itemID = 9886, itemLevel = 50, itemSuffix = {KNIGHT} }})
""")
c.check(L(f"Ask(9886, {KNIGHT})") == "true" and L("ASKED[1] == REAL"), "a listing's own link comes first")

lua = game("UsePolestar()")
c.check(lua.eval(f"Ask(9886, {KNIGHT})") == "true" and f"1:{BONUS}" in lua.eval("ASKED[1]"),
        "Polestar gets the version with its stats too")
c.check(lua.eval("Ask(9886, nil)") == "false", "and the plain item as before")

lua = game("function GetInventoryItemLink() return nil end")
c.check(lua.eval(f"Ask(9886, {KNIGHT}) == Ask(9886, nil)") and lua.eval("#ASKED") == 0,
        "with neither add-on: by item level, the same for every version")

c.done()
