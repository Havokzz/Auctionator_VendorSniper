"""Loads the whole add-on and calls Profiteer.API.v1 the way another add-on would: every function's results (with
Profiteer's real price, disenchant, sales and crafting code behind them), nil for what isn't known or before the
saved variables load, tables that aren't Profiteer's own, and the callbacks."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(r"""
-- items: 100 cloth, 200 thread, 300 a bag (sells to vendors for 500), 400 a green chest piece (item level 20)
INFO = {
  [100] = { "Runecloth", 1, 50, 0, "Trade Goods", "Cloth", 20, "", 1, 10, 7 },
  [200] = { "Rune Thread", 1, 50, 0, "Trade Goods", "Parts", 20, "", 1, 25, 7 },
  [300] = { "Runecloth Bag", 1, 55, 0, "Container", "Bag", 1, "INVTYPE_BAG", 1, 500, 1 },
  [400] = { "Green Vest", 2, 20, 15, "Armor", "Leather", 1, "INVTYPE_CHEST", 1, 300, 4 },
}
local function ID(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
local function Link(id) return "|Hitem:" .. id .. "|h[" .. INFO[id][1] .. "]|h" end
C_Item.GetItemInfo = StrictItemInfo(function(item)
  local id = ID(item)
  if INFO[id] then return INFO[id][1], Link(id), unpack(INFO[id], 2) end
end)
C_Item.GetItemInfoInstant = function(item) return ID(item) end
C_Item.GetDetailedItemLevelInfo = function(item) return INFO[ID(item)][3] end
GetItemInfo = C_Item.GetItemInfo
VEST = Link(400)
AUCTION, AUCTIONATOR_VENDOR = {}, {}
Auctionator.API.v1 = setmetatable({
  GetAuctionPriceByItemID = function(_, id) return AUCTION[id] end,
  GetVendorPriceByItemID = function(_, id) return AUCTIONATOR_VENDOR[id] end,
}, { __index = function() return function() return nil end end })
HANDLED = {}
geterrorhandler = function() return function(err) HANDLED[#HANDLED + 1] = tostring(err) end end
""")
for path in toc_files():
    load(lua, path)
c = Checker()
L, X = lua.eval, lua.execute
X("A = Profiteer.API.v1")


def values(call):
    """A Lua call's results as a list, nils included."""
    X(f"R = {{ n = 0 }}; (function(...) R.n = select('#', ...); for i = 1, R.n do R[i] = (select(i, ...)) end end)({call})")
    return [L(f"R[{i}]") for i in range(1, L("R.n") + 1)]


CALLS = ["GetMerchantPrice(100)", "GetCheapestSource(100)", "GetDisenchantInfo(400)", "GetDisenchantRisk(400, 1)",
         "GetSellRate(300)", "GetCraftInfo(900)"]
c.check(all(L(f"(A.{call})") is None for call in CALLS), "before the saved variables load: nil, no error")

lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
AUCTION = {{ [100] = 40, [200] = 900, [300] = 1000, [10940] = 100, [10938] = 1000, [10939] = 1000, [10978] = 5000 }}
VendorSniperDB.vendorPrices = {{ [200] = {{ ["Tester-Realm"] = 500, ["Alt-Realm"] = 450 }} }}
VendorSniperDB.vendorWhere = {{ [200] = {{ ["Alt-Realm"] = "Borya, Orgrimmar" }} }}
AUCTIONATOR_VENDOR[100] = 80
VendorSniperDB.characters = {{ ["Tester-Realm"] = {{ professions = {{ Tailoring = {{ recipes = {{
  [900] = {{ name = "Runecloth Bag", output = 300, made = 1,
    reagents = {{ {{ itemID = 100, quantity = 5 }}, {{ itemID = 200, quantity = 1 }} }} }} }} }} }},
  unlearned = {{ Enchanting = {{ recipes = {{
    [901] = {{ name = "Enchant Bracer", made = 1, reagents = {{ {{ itemID = 100, quantity = 2 }} }} }},
    [902] = {{ name = "Odd Bag", output = 300, made = 1, reagents = {{ {{ itemID = 555, quantity = 1 }} }} }} }} }} }} }} }}
""")

# prices
c.check(values("A.GetMerchantPrice(200)") == [450, "Alt-Realm", "Borya, Orgrimmar"],
        "GetMerchantPrice: the cheapest character's price, who and where")
c.check(values("A.GetMerchantPrice('|Hitem:200|h[Rune Thread]|h')")[0] == 450, "and by link")
c.check(values("A.GetMerchantPrice(100)")[:2] == [80, None], "Auctionator's vendor price: no character")
c.check(L("(A.GetMerchantPrice(300))") is None, "no merchant sells it: nil")
c.check(values("A.GetCheapestSource(200)") == [450, "vendor", "Alt-Realm", "Borya, Orgrimmar"],
        "GetCheapestSource: a merchant, with who and where")
c.check(values("A.GetCheapestSource(100)")[:2] == [40, "auction"], "and the auction house")

# disenchanting
X("D = A.GetDisenchantInfo(VEST); OWN = VS.Disenchant.GetValue(VEST)")
c.check(L("D.value") == L("OWN") and L("D.valueAfterCut") == int(L("OWN") * 0.95) and L("D.unpriced") is False,
        "GetDisenchantInfo: the average value, and after the 5% cut")
total = sum(L(f"D.materials[{i}].chance") for i in range(1, L("#D.materials") + 1))
c.check(abs(total - 1) < 0.02 and L("D.materials[1].itemID") == 10940, f"its materials, chances adding up to {total:.2f}")
c.check(L("A.GetDisenchantInfo(100)") is None, "cloth can't be disenchanted: nil")
c.check(values("A.GetDisenchantRisk(VEST, 1)") == [0, False], "GetDisenchantRisk: at 1c, never a loss")
c.check(values("A.GetDisenchantRisk(VEST, 1000000)")[0] > 0.999, "at 100g, always")
one, many = values("A.GetDisenchantRisk(VEST, 400)")[0], values("A.GetDisenchantRisk(VEST, 400, 10)")[0]
c.check(0 < many < one < 1, f"below the average value, ten at once are safer than one ({many:.2f} < {one:.2f})")
X("AUCTION[10978] = nil")
c.check(L("A.GetDisenchantInfo(VEST).unpriced") and values("A.GetDisenchantRisk(VEST, 400)")[1] is True,
        "a material without a price: both say unpriced")

# sell rate: through the real counting store
X("""
VendorSniperDB.sales = setmetatable({}, { __index = function(_, key) return SOLD end })
SOLD = { ["Runecloth Bag"] = { s = 16, e = 9, c = 1 }, Runecloth = { s = 1, e = 0, c = 0 }, ["Green Vest"] = { s = 0, e = 0, c = 3 } }
""")
c.check(values("A.GetSellRate(300)") == [0.64, 16, 25], "GetSellRate: 64%, 16 of 25")
c.check(values("A.GetSellRate('|Hitem:300|h[Runecloth Bag]|h')") == [0.64, 16, 25], "and by link")
c.check(values("A.GetSellRate(100)") == [None, 1, 1], "too few to call a rate: rate nil, the counts still there")
c.check(L("(A.GetSellRate(400))") is None and L("(select(2, A.GetSellRate(400)))") is None, "only cancelled: nil")

# crafting: 5 x 40 + 450 = 650; the bag sells for 950 after the cut
X("I = A.GetCraftInfo(900)")
c.check([L(f"I.{k}") for k in ("name", "profession", "learned", "itemID", "made", "cost", "unpriced", "revenue", "soldBy",
                               "profit")]
        == ["Runecloth Bag", "Tailoring", True, 300, 1, 650, 0, 950, "auction", 300], "GetCraftInfo: cost, sale and profit")
c.check(L("I.reagents[2].source") == "vendor" and L("I.reagents[1].source") == "auction", "each reagent's price and source")
X("E = A.GetCraftInfo(901)")
c.check(L("E.cost") == 80 and L("E.itemID") is None and L("E.profit") is None and L("E.learned") is False,
        "an enchant (no item): its cost only, no error")
X("U = A.GetCraftInfo(902)")
c.check(L("U.unpriced") == 1 and L("U.profit") is None and L("U.revenue") == 950, "a reagent without a price: no profit")
X("AUCTION[300] = 100")
c.check(L("A.GetCraftInfo(900).soldBy") == "vendor" and L("A.GetCraftInfo(900).profit") == -150,
        "worth more to a vendor: soldBy vendor, and a loss is negative")

# copies
X("I.reagents[1].quantity = 99; I.reagents[2] = nil; D.materials[1].itemID = 1")
c.check(L("A.GetCraftInfo(900).cost") == 650 and L("A.GetDisenchantInfo(VEST).materials[1].itemID") == 10940,
        "changing a returned table changes nothing in Profiteer")
bad = ["nil", "{}", "true", "'no such item'", "987654"]
X("OK = true")
for name in ("GetMerchantPrice", "GetCheapestSource", "GetDisenchantInfo", "GetDisenchantRisk", "GetSellRate", "GetCraftInfo"):
    for arg in bad:
        X(f"local ok, r = pcall(A.{name}, {arg}); if not ok or r ~= nil then OK = false; print([[{name}({arg})]], r) end")
c.check(L("OK"), "anything that isn't a known item or recipe: nil, no error")
c.check(L("(A.GetDisenchantRisk(VEST, 'x'))") is None and L("(A.GetDisenchantRisk(VEST, 1, 0))") is None,
        "a bad price or number of units: nil")

# callbacks
X("""
GOT = {}
local function Bad() error("another add-on's bug") end
function Listen(event) GOT[#GOT + 1] = event end
A.RegisterCallback("PRICES_CHANGED", Bad)
for _, event in ipairs({ "PRICES_CHANGED", "SALES_CHANGED", "RECIPES_CHANGED", "MERCHANT_PRICES_CHANGED" }) do
  A.RegisterCallback(event, Listen)
end
A.RegisterCallback("PRICES_CHANGED", Listen)
VS.Fire("PRICES_UPDATED"); VS.Fire("SALES_CHANGED"); VS.Fire("RECIPES_CHANGED")
""")
c.check(L("table.concat(GOT, ',')") == "PRICES_CHANGED,SALES_CHANGED,RECIPES_CHANGED",
        "callbacks: called with the event, once even if registered twice")
c.check(L("#HANDLED") == 1 and "another add-on's bug" in L("HANDLED[1]"),
        "one that errors is reported and doesn't stop the next")
X("""
GOT = {}
UnitName = function(u) return u == "npc" and "Borya" or "Tester" end
GetRealZoneText = function() return "Orgrimmar" end
C_MerchantFrame = { GetItemInfo = function() return { price = MPRICE, stackCount = 1 } end }
GetMerchantNumItems = function() return 1 end
GetMerchantItemID = function() return 200 end
MPRICE = 440
Fire("MERCHANT_SHOW")
""")
c.check(L("table.concat(GOT, ',')") == "MERCHANT_PRICES_CHANGED" and values("A.GetMerchantPrice(200)")
        == [440, "Tester-Realm", "Borya, Orgrimmar"], "a merchant charges less: MERCHANT_PRICES_CHANGED, and the new price")
X("Fire('MERCHANT_SHOW')")
c.check(L("#GOT") == 1, "the same prices again: no callback")
X("GOT = {}; A.UnregisterCallback('SALES_CHANGED', Listen); VS.Fire('SALES_CHANGED')")
c.check(L("#GOT") == 0, "unregistered: not called")
X("""
GOT = {}
local function Once(event) GOT[#GOT + 1] = "once"; A.UnregisterCallback(event, GONCE) end
GONCE = Once
A.RegisterCallback("SALES_CHANGED", Once); A.RegisterCallback("SALES_CHANGED", Listen)
VS.Fire("SALES_CHANGED"); VS.Fire("SALES_CHANGED")
""")
c.check(L("table.concat(GOT, ',')") == "once,SALES_CHANGED,SALES_CHANGED",
        "one that unregisters itself while called doesn't make the next miss its turn")
c.check(not L("(pcall(A.RegisterCallback, 'NOPE', Listen))") and not L("(pcall(A.RegisterCallback, 'SALES_CHANGED'))"),
        "an unknown event, or no function: an error naming the mistake")
errors = list(L("ERRORS").values())
c.check(not errors, f"no errors anywhere else {errors}")
c.done()
