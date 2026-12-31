"""Disenchant deals while a scan runs, with the whole add-on against a stand-in auction house: they show at once at
the prices their materials had before (marked as an estimate), are corrected as the real prices arrive, survive a
rescan, and are only offered for buying after their materials were looked up, so an old price can't sell a loss."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

SETUP = r"""
CLOCK, QUEUE, SEARCHES = 5000, {}, {}
function GetTime() return CLOCK end
C_Timer.After = function(seconds, fn) QUEUE[#QUEUE + 1] = { CLOCK + seconds, fn, #QUEUE } end
function Advance(seconds)
  local stop = CLOCK + seconds
  while true do
    local first
    for i, t in ipairs(QUEUE) do if t[1] <= stop and (not first or t[1] < QUEUE[first][1]) then first = i end end
    if not first then break end
    local t = table.remove(QUEUE, first)
    CLOCK = math.max(CLOCK, t[1]); t[2]()
  end
  CLOCK = stop
end
-- vests 1-3 (level 18 greens: Strange Dust, Lesser Magic Essence, Small Glimmering Shard, Greater Magic Essence)
local function Id(item) return type(item) == "table" and item.itemID or tonumber(item)
  or tonumber(tostring(item):match("item:(%d+)")) end
C_Item.GetItemInfoInstant = Id
C_Item.GetItemInfo = StrictItemInfo(function(item)
  local id = Id(item)
  if id <= 3 then return "Vest" .. id, "[Vest" .. id .. "]", 2, 18, 13, "Armor", "Leather", 1, "INVTYPE_CHEST", 1, 40, 4, 2 end
  return "Item" .. id, "[Item" .. id .. "]", 1, 20, 0, "Trade Goods", "x", 20, "", 1, 10, 7, 0
end)
MATS = { 10940, 10938, 10939, 10978 }
-- the auction house: what a search finds now, and what the scan's pages say
MARKET, SCANNED, RESULTS, FULL, SILENT = {}, {}, {}, false, {}
Enum.AuctionHouseSortOrder = { Buyout = 1, Price = 0 }
AuctionHouseFrame = { IsShown = function() return true end }
rawset(_G, "AuctionatorIncrementalScanFrame", false)
rawset(_G, "C_AuctionHouse", setmetatable({
  SendBrowseQuery = function() end, RequestMoreBrowseResults = function() end,
  IsThrottledMessageSystemReady = function() return true end,
  HasFullBrowseResults = function() return FULL end, GetBrowseResults = function() return RESULTS end,
  MakeItemKey = function(id) return { itemID = id } end,
  SendSearchQuery = function(key)
    local id = key.itemID
    SEARCHES[#SEARCHES + 1] = id
    if not SILENT[id] then C_Timer.After(0.3, function()
      Fire(id <= 3 and "ITEM_SEARCH_RESULTS_UPDATED" or "COMMODITY_SEARCH_RESULTS_UPDATED", id <= 3 and key or id) end) end
  end,
  GetNumItemSearchResults = function(key) return MARKET[key.itemID] and 1 or 0 end,
  GetNumCommoditySearchResults = function(id) return MARKET[id] and 1 or 0 end,
  HasFullItemSearchResults = function() return true end, HasFullCommoditySearchResults = function() return true end,
  GetItemSearchResultInfo = function(key) return { auctionID = 100 + key.itemID, buyoutAmount = MARKET[key.itemID], quantity = 1,
    itemLink = "|Hitem:" .. key.itemID .. "|h[Vest]|h" } end,
  GetCommoditySearchResultInfo = function(id) return { unitPrice = MARKET[id], quantity = 50 } end,
  PlaceBid = function(id) BID = id end,
}, { __index = function() return function() end end }))
function Set(t, price, ...) for _, id in ipairs({ ... }) do t[id] = price end end
function Mats(t, price) for _, id in ipairs(MATS) do t[id] = price end end
"""

READY = r"""
rawset(_G, "VendorSniperDB", { minItemProfit = 1, dealSource = "disenchant", maxDisenchantRisk = 100, dealSort = "profit" })
Fire("ADDON_LOADED", "%s"); Fire("PLAYER_LOGIN"); Advance(10)
SAVED, AGE, SAID = {}, 0, {}
VS.Prices.Auction = function(id) return SAVED[id] end
VS.Prices.AgeDays = function(id) return SAVED[id] and AGE end
VS.Print = function(text, ...) SAID[#SAID + 1] = select("#", ...) > 0 and text:format(...) or text end
function Page(ids, full)
  local page = {}
  for _, id in ipairs(ids) do page[#page + 1] = { itemKey = { itemID = id }, minPrice = SCANNED[id], totalQuantity = 1 } end
  local first = #RESULTS == 0
  for _, r in ipairs(page) do RESULTS[#RESULTS + 1] = r end
  FULL = full or false
  Fire(first and "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", page)
  Advance(1)
end
function Start() RESULTS = {}; VS.Scan.Start(); Advance(0.1) end
function List()
  local out = {}
  for _, d in ipairs(VS.deals) do out[#out + 1] = d.itemID .. (d.unsure and "~" or "") .. "=" .. d.value end
  table.sort(out)
  return table.concat(out, " ")
end
function Buying() local state, target = VS.Buy.GetState(); return state .. (target and " " .. target.itemID or "") end
"""


def game():
    lua = new_lua()
    lua.execute(GAME)
    lua.execute(SETUP)
    for path in toc_files():
        load(lua, path)
    lua.execute(READY % ADDON_NAME)
    lua.execute("Set(SCANNED, 100, 1, 2, 3); Set(MARKET, 100, 1, 2, 3); Mats(SCANNED, 200); Mats(MARKET, 200)")
    return lua


c = Checker()
lua = game()
L, X = lua.eval, lua.execute
X("Start(); Page({ 1, 2 })")
c.check(L("List()") == "", "no price known from before: no deals until the materials arrive, as always")
X("Page({ 10940, 10938, 10939, 10978 })")
real = L("List()").split(" ")[0].split("=")[1] if L("List()") else None
c.check(L("List()") == f"1={real} 2={real}", f"the materials arrive: the gear before them is checked again right away ({L('List()')})")
X("Page({ 3 }, true); Advance(5)")
c.check(L("List()") == f"1={real} 2={real} 3={real}", "the finished scan: all three, no estimates")

X("Start(); Page({ 1 })")
c.check(L("List()") == f"1~={real} 2={real} 3={real}", "a rescan reaches a vest first: it stays, as an estimate")
X("Mats(SCANNED, 400); Page({ 10940, 10938, 10939, 10978 })")
twice = L("List()").split(" ")[0].split("=")[1]
c.check("~" not in L("List()") and int(twice) > int(real), f"corrected as soon as the new prices arrive ({L('List()')})")
X("Mats(SCANNED, 20); Page({ 2, 3 }, true); Advance(5)")

lua = game()
L, X = lua.eval, lua.execute
X("Mats(SAVED, 200); AGE = 4; Start(); Page({ 1 })")
c.check(L("List()") == "", "saved prices of four days ago aren't used")
X("VS.Scan.Stop(); AGE = 1; Start(); Page({ 1, 2 })")
c.check(L("List()") == f"1~={real} 2~={real}", "yesterday's are, on a first scan too")

# buying: the materials are looked up first
X("SEARCHES = {}; VS.Buy.SetActive(true); Advance(0.2)")
c.check(L("Buying()") == "searching 1" and L("SEARCHES[1]") != 1, "the Buy button works on it: a material is looked up first")
X("Advance(3)")
order = list(L("SEARCHES").values())
c.check(order[-1] == 1 and sorted(order[:-1]) == [10938, 10939, 10940, 10978][:len(order) - 1] or
        order[-1] == 1 and len(set(order[:-1])) == len(order) - 1, f"each material once, then the vest ({order})")
c.check(L("Buying()") == "ready 1" and L("BID") is None, "only then can it be bought")
c.check("~" not in L("List()"), f"and the other vest isn't an estimate any more either ({L('List()')})")
X("SEARCHES = {}; VS.Buy.Select(VS.dealsByItem[2]); Advance(3)")
c.check(list(L("SEARCHES").values()) == [2] and L("Buying()") == "ready 2", "the next one: its materials aren't looked up again")

# an old price that was far too high
for click in (False, True):
    lua = game()
    L, X = lua.eval, lua.execute
    X("Mats(SAVED, 200); Mats(MARKET, 20); Start(); Page({ 1, 2 })")
    if click:
        X("VS.Buy.SetActive(true); VS.Buy.Select(VS.dealsByItem[2])")
    else:
        X("VS.Buy.SetActive(true)")
    X("STATES = {}; VS.On('BUY_CHANGED', function() STATES[(VS.Buy.GetState())] = true end); Advance(10)")
    how = "a clicked row" if click else "the best deal"
    c.check(L("List()") == "" and not L("STATES.ready"), f"{how}, but its materials cost far less now: never offered, off the list")
    c.check(any("isn't worth it" in s for s in L("SAID").values()) == click, "and it's said in chat only for a clicked row")
    X("Page({ 3 }); Advance(2)")
    c.check(L("List()") == "", "gear that arrives later uses the looked-up prices, not the old ones")

# no answer about a material
lua = game()
L, X = lua.eval, lua.execute
X("Mats(SAVED, 200); for _, id in ipairs(MATS) do SILENT[id] = true end; Start(); Page({ 1 }); VS.Buy.SetActive(true); Advance(20)")
c.check(L("List()") == f"1~={real}" and L("Buying()") == "idle", "no answer: it stays listed but isn't offered")
X("Page({ 10940, 10938, 10939, 10978 }); Advance(2)")
c.check(L("Buying()") == "ready 1", "until the scan brings the real prices")

# stopped partway
lua = game()
L, X = lua.eval, lua.execute
X("Mats(SAVED, 200); Start(); Page({ 1 }); VS.Scan.Stop(); Advance(1); SEARCHES = {}; VS.Buy.SetActive(true); Advance(4)")
c.check(L("Buying()") == "ready 1" and L("#SEARCHES") > 1 and L("List()") == f"1={real}",
        "a stopped scan: its estimates are looked up before buying too")
# vendor deals don't wait for materials
lua = game()
L, X = lua.eval, lua.execute
X("VendorSniperDB.dealSource = 'both'; Mats(SAVED, 1); Set(SCANNED, 30, 1); Set(MARKET, 30, 1); Start(); Page({ 1 });"
  " SEARCHES = {}; VS.Buy.SetActive(true); Advance(1)")
c.check(L("List()") == "1=40" and list(L("SEARCHES").values()) == [1], "worth more to a vendor: no estimate, no lookups")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")
c.done()
