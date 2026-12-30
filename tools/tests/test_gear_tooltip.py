"""Loads the whole add-on and checks the tooltips of random-suffix versions ("of the Eagle"). One in our table
(GearSuffixes.lua) shows its stats at once, in the Gear tab and in Vendor Deals, and is never searched for. The rest
is for gear the table doesn't have (item 9999 here): its stats come only from its listings' links, so after a list build Gear.lua searches for the versions it shows in the background,
one at a time, while nothing else is searching, and keeps each link; a row's tooltip then shows that link (its
stats) straight away. Pointing at a version not fetched yet shows the auction group's tooltip saying to select it,
and searches for nothing; selecting it (the Buy button's search, which runs even during a scan) brings its link,
and the tooltip redraws with its stats. Vendor Deals rows show the same tooltip."""
from harness import ADDON_NAME, GAME, RECORDING_TOOLTIP, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(RECORDING_TOOLTIP)
lua.execute(r"""
-- timers with their delays: RunDue(seconds) runs only those due by then (a search's 5 s timeout stays pending)
DELAYED = {}
C_Timer.After = function(delay, fn) DELAYED[#DELAYED + 1] = { delay, fn } end
function RunDue(limit)
  for _ = 1, 20 do
    local due, keep = {}, {}
    for _, t in ipairs(DELAYED) do if t[1] <= limit then due[#due + 1] = t[2] else keep[#keep + 1] = t end end
    DELAYED = keep
    if #due == 0 then return end
    for _, fn in ipairs(due) do fn() end
  end
end
-- the auction house: open; each version's listing link by item ID and suffix
SEARCHES, READY = {}, true
AuctionHouseFrame = { IsShown = function() return true end }
LINKS = {}
local function K(key) return key.itemID .. ":" .. (key.itemSuffix or 0) end
C_AuctionHouse = setmetatable({
  IsThrottledMessageSystemReady = function() return READY end,
  SendSearchQuery = function(key) SEARCHES[#SEARCHES + 1] = K(key) end,
  GetNumItemSearchResults = function(key) return LINKS[K(key)] and 1 or 0 end,
  HasFullItemSearchResults = function() return true end,
  GetItemSearchResultInfo = function(key) return { itemLink = LINKS[K(key)] } end,
}, { __index = function() return function() end end })
Enum.AuctionHouseSortOrder = { Buyout = 1, Price = 0 }
-- the auction group's tooltip, as on Forever: its title, then Blizzard's "may vary" line; the tooltip's lines
-- are readable and writable as GameTooltipTextLeftN
VARY = "Items in this group may vary in stats and appearance. Check the auction's tooltip before buying."
local setKey = GameTooltip.SetItemKey
GameTooltip.SetItemKey = function(self, id, ...)
  setKey(self, id, ...)
  if not NO_VARY_LINE then TT.lines[#TT.lines + 1] = "Bandit Cinch"; TT.lines[#TT.lines + 1] = VARY end
end
GameTooltip.NumLines = function() return #TT.lines end
for i = 1, 40 do
  _G["GameTooltipTextLeft" .. i] = { GetText = function() return TT.lines[i] end,
    SetText = function(_, t) TT.lines[i] = t end, SetTextColor = function() end }
end
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{}})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); RunTimers()
INITIALIZERS = {{}}
VS.UI.CreateGearTab(CreateFrame("Frame"))
INIT = INITIALIZERS[#INITIALIZERS]
VS.UI.CreateDealsTab(CreateFrame("Frame"))
INIT_DEAL = INITIALIZERS[#INITIALIZERS]
pcall(VS.Gear.SetWatching, true) -- the Gear tab is open
DELAYED, SEARCHES = {{}}, {{}}
function Deal(fields)
  local deal = {{ itemID = 9999, key = "9999", icon = 1, name = "Bandit Cinch", reqLevel = 20, itemLevel = 25,
    price = 5000, value = 6000, profit = 1000, onSale = 1, quality = 2, slot = "Waist", sellPrice = 900,
    usable = true, via = "vendor", itemKey = {{ itemID = 9999, itemLevel = 25 }} }}
  for k, v in pairs(fields) do deal[k] = v end
  return deal
end
function Version(suffix, name)
  LINKS["9999:" .. suffix] = "|Hitem:9999::::::::25:::" .. suffix .. "|h[Bandit Cinch " .. name .. "]|h"
  return Deal({{ suffix = suffix, key = "9999:" .. suffix, keyName = "Bandit Cinch " .. name,
    link = "|Hitem:9999|h[Bandit Cinch]|h", itemKey = {{ itemID = 9999, itemLevel = 25, itemSuffix = suffix }} }})
end
function Row(deal)
  local row = CreateFrame("Button")
  rawset(row, "vsBuilt", false) -- a new row (the stand-in frame answers every unknown field)
  INIT(row, deal)
  return row
end
function DealRow(suffix, link) -- a Vendor Deals row: its deal has no suffix of its own, only its item key's
  local row = CreateFrame("Button")
  rawset(row, "vsBuilt", false)
  INIT_DEAL(row, {{ itemID = 9999, icon = 1, name = "Bandit Cinch", link = link, price = 500, value = 900,
    sellPrice = 900, profit = 400, onSale = 1, quality = 2, via = "vendor",
    itemKey = {{ itemID = 9999, itemLevel = 25, itemSuffix = suffix }} }})
  return row
end
function Hover(row) row.__scripts.OnEnter(row); return TT.shown end
function Leave(row) row.__scripts.OnLeave(row) end
function Selecting() for _, l in ipairs(TT.lines) do if l == "Select this item to load its stats." then return true end end end
function Results(suffix) Fire("ITEM_SEARCH_RESULTS_UPDATED", {{ itemID = 9999, itemLevel = 25, itemSuffix = suffix }}) end
EAGLE, WHALE, BEAR = Version(1018, "of the Eagle"), Version(1020, "of the Whale"), Version(1030, "of the Bear")
""")
c = Checker()
L, X = lua.eval, lua.execute
S = lambda: ",".join(lua.eval("SEARCHES").values())
c.check(L("INIT ~= nil"), "the Gear tab's list has a row initializer")

X("VS.Gear.QueueVersions({ EAGLE, WHALE, Deal({ link = '|Hitem:2000|h[Plain Gloves]|h' }) })")
c.check(S() == "9999:1018", "a list build: the first version is searched for at once, one at a time")
c.check(L("VS.Gear.IsFetchingVersion()"), "while it's on its way, Profiteer counts it as its own search")
X("Results(1018); RunDue(1)")
c.check(S() == "9999:1018,9999:1020", "its listings arrive: the next version is searched for")
c.check(L("Hover(Row(EAGLE))") == "SetHyperlink " + L("LINKS['9999:1018']") and not L("Selecting()"),
        "pointing at a fetched version: its own link (its stats), straight away")

X("BEARROW = Row(BEAR); N = #SEARCHES; Hover(BEARROW)")
c.check(L("TT.shown") == "SetItemKey 9999" and L("Selecting()"),
        "a version not fetched yet: the group tooltip, saying to select it to load its stats")
c.check(L("TT.lines[2]") == "Select this item to load its stats."
        and not any("may vary" in t for t in L("TT.lines").values()),
        "that line takes the place of Blizzard's 'may vary' line, near the top")
c.check(len(L("SEARCHES")) == L("N"), "pointing at it searches for nothing")
X("NO_VARY_LINE = true; Hover(BEARROW); NO_VARY_LINE = false")
c.check(L("Selecting()") and L("TT.lines[2]") != "Select this item to load its stats.",
        "without Blizzard's line: it's added below the item")
X("Results(1020); RunDue(1)")
c.check(len(L("SEARCHES")) == L("N"), "the background fetch doesn't move it up the line either")
X("Hover(BEARROW); Results(1030)") # selecting it: the Buy button's search for it comes back
c.check(L("TT.shown") == "SetHyperlink " + L("LINKS['9999:1030']"),
        "selected: its search comes back and the tooltip shows its stats")

X("Leave(BEARROW); TT.shown = nil; GOOSE = Version(1040, 'of the Goose'); VS.Scan.IsBusy = function() return SCANNING end")
X("SCANNING = true; N = #SEARCHES; VS.Gear.QueueVersions({ GOOSE }); RunDue(1)")
c.check(len(L("SEARCHES")) == L("N"), "while a scan runs: no background search")
X("SCANNING = false; RunDue(1)")
c.check(S().endswith("9999:1040"), "once it's free: the waiting version is searched for")
X("Results(1040); RunDue(1)")
c.check(L("TT.shown") is None, "a link arriving for a row nobody points at: no tooltip pops up")

X("SCANNING = true; FOX = Version(1050, 'of the Fox'); FOXROW = Row(FOX); Hover(FOXROW); N = #SEARCHES")
c.check(L("Selecting()") and len(L("SEARCHES")) == L("N"), "during a scan: 'Select this item', no search")
X("Results(1050)") # selecting it: the Buy button's search, which runs during a scan
c.check(L("TT.shown") == "SetHyperlink " + L("LINKS['9999:1050']"),
        "selected mid-scan: its search comes back, its link is kept and the tooltip shows its stats")
X("SCANNING = false; RunDue(1)")
c.check(len(L("SEARCHES")) == L("N"), "after the scan: it isn't searched for again")
plain = "|Hitem:2000|h[Plain Gloves]|h"
c.check(L(f"Hover(Row(Deal({{ link = '{plain}' }})))") == "SetHyperlink " + plain, "gear without a suffix: its link")
c.check(L("Hover(Row(Deal({})))") == "SetItemByID 9999", "no link at all: the item by ID")

# Vendor Deals
base = "|Hitem:9999|h[Bandit Cinch]|h"
X(f"Version(1060, 'of the Owl'); OWL = DealRow(1060, '{base}'); N = #SEARCHES; Hover(OWL)")
c.check(L("TT.shown") == "SetItemKey 9999" and L("Selecting()"),
        "Vendor Deals, stats not in yet: not the plain item, but its version, saying to select it")
c.check(len(L("SEARCHES")) == L("N"), "pointing at it searches for nothing")
X("OWL.deal.totalProfit, OWL.deal.buyUnits = 400, 1; Results(1060)") # selecting it: the Buy button's search
c.check(L("TT.shown") == "SetHyperlink " + L("LINKS['9999:1060']") and not L("Selecting()"),
        "selected: the tooltip redraws with the version's stats")
c.check(any("One click buys 1" in t for t in L("TT.lines").values()), "with the deal's own lines below them")
c.check(L(f"Hover(DealRow(1018, '{base}'))") == "SetHyperlink " + L("LINKS['9999:1018']"),
        "stats the Gear tab loaded show here at once")
c.check(L(f"Hover(DealRow(0, '{base}'))") == "SetHyperlink " + base and not L("Selecting()"),
        "gear without a suffix: its link, nothing to select")
c.check(L("Hover(DealRow(nil, nil))") == "SetItemByID 9999", "no link: the item by ID")
X("Leave(OWL); TT.shown = nil; Version(1070, 'of the Falcon'); DealRow(1070); Results(1070)")
c.check(L("TT.shown") is None, "nobody points at the row: no tooltip pops up")
# versions our table has: Huntsman's Bands (9886) of the Knight (14334, its bonus 12755)
X("""
function Known(deal) deal.itemID, deal.key = 9886, "9886:14334"
  deal.itemKey = { itemID = 9886, itemLevel = 50, itemSuffix = 14334 } return deal end
KNIGHT = Known(Version(14334, "of the Knight"))
N = #SEARCHES; VS.Gear.QueueVersions({ KNIGHT }); RunDue(10); Hover(Row(KNIGHT))""")
made = "item:9886::::::::::::1:12755"
c.check(L("TT.shown") == "SetHyperlink " + made and not L("Selecting()"),
        "a version our table has: its stats at once, even before the game has loaded the item")
c.check(len(L("SEARCHES")) == L("N"), "and it's never searched for")
X(f"KNIGHTROW = DealRow(14334, '{base}'); Known(KNIGHTROW.deal)")
c.check(L("Hover(KNIGHTROW)") == "SetHyperlink " + made and not L("Selecting()"), "the same in Vendor Deals")
REAL = "|Hitem:9886::::::::60:1486:::1:12755::::::|h[A listing]|h"
X(f"LINKS['9886:14334'] = '{REAL}'; Fire('ITEM_SEARCH_RESULTS_UPDATED', KNIGHT.itemKey)")
c.check(L("Hover(KNIGHTROW)") == "SetHyperlink " + REAL, "a listing seen in a search: that listing's own link")
# money in the list's columns
X("VS.FormatMoney = function(copper) return copper end")
c.check([L(f"VS.UI.ListMoney({n})") for n in (99999, 100000, 123449, 123450)] == [99999, 100000, 123400, 123500],
        "list prices: exact under 10g, then to the nearest silver")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")
c.done()
