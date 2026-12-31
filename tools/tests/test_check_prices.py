"""The Crafting tab's Check prices button, with the whole add-on: it looks up the opened craft and its materials one
after the other, without leaving the tab, and says which of them nobody sells."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
lua.execute(r"""
CLOCK, QUEUE, ASKED, SAID = 0, {}, {}, {}
C_Timer.After = function(s, f) QUEUE[#QUEUE + 1] = { CLOCK + s, f } end
function Advance(seconds)
  local stop = CLOCK + seconds
  while true do
    local k
    for i, t in ipairs(QUEUE) do if t[1] <= stop and (not k or t[1] < QUEUE[k][1]) then k = i end end
    if not k then break end
    local t = table.remove(QUEUE, k)
    CLOCK = math.max(CLOCK, t[1]); t[2]()
  end
  CLOCK = stop
end
NAMES = { [1] = "Silk Bag", [101] = "Bolt of Silk", [102] = "Silk Thread", [103] = "Rare Dye" }
local function Id(i) return tonumber(i) or tonumber(tostring(i):match("item:(%d+)")) end
C_Item.GetItemInfoInstant = Id
C_Item.GetItemInfo = StrictItemInfo(function(i) if NAMES[Id(i)] then return NAMES[Id(i)], nil, 1, 1, 0, "", "", 20, "", 1, 10, 7, 0 end end)
ONSALE, SHOWN, READY = { [1] = 3000, [101] = 400 }, true, true
AuctionHouseFrame = { IsShown = function() return SHOWN end }
rawset(_G, "C_AuctionHouse", setmetatable({
  IsThrottledMessageSystemReady = function() return READY end,
  SendBrowseQuery = function(q)
    ASKED[#ASKED + 1] = q.searchString
    if SILENT ~= q.searchString then C_Timer.After(0.5, function() Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end) end
  end,
  GetBrowseResults = function()
    local out = {}
    for id, price in pairs(ONSALE) do out[#out + 1] = { itemKey = { itemID = id }, minPrice = price, totalQuantity = 5 } end
    return out
  end,
}, { __index = function() return function() end end }))
BUTTONS = {}
""")
for path in toc_files():
    load(lua, path)
lua.execute(f"""
rawset(_G, "VendorSniperDB", {{ characters = {{ ["Tester-Realm"] = {{ professions = {{ Tailoring = {{ updated = 1, recipes = {{
  [50] = {{ name = "Silk Bag", output = 1, made = 1, difficulty = 1,
    reagents = {{ {{ itemID = 101, quantity = 2 }}, {{ itemID = 102, quantity = 1 }}, {{ itemID = 103, quantity = 1 }} }} }} }} }} }} }} }} }})
Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); Advance(30)
VS.Print = function(text, ...) SAID[#SAID + 1] = select("#", ...) > 0 and text:format(...) or text end
VS.Prices.Auction = function(id) return ONSALE[id] or 50 end
VS.Prices.VendorBuy = function(id) if id == 102 then return 10 end end -- the thread comes from a vendor
local Button = VS.UI.Button
VS.UI.Button = function(parent, text, w, h)
  local b = Button(parent, text, w, h)
  rawset(b, "text", text)
  rawset(b, "SetText", function(_, t) rawset(b, "text", t) end)
  rawset(b, "SetEnabled", function(_, on) rawset(b, "on", on and true or false) end)
  BUTTONS[#BUTTONS + 1] = b
  return b
end
INITIALIZERS = {{}}
function CreateDataProvider(rows) ROWS = rows; return rows end
PANEL = VS.UI.CreateCraftingTab(CreateFrame("Frame"))
rawset(PANEL, "IsShown", function() return true end)
PANEL.__scripts.OnShow(PANEL)
local row = CreateFrame("Button"); rawset(row, "vsBuilt", false)
INITIALIZERS[#INITIALIZERS](row, ROWS[1]); row.__scripts.OnClick(row)
for _, b in ipairs(BUTTONS) do if b.text == "Check prices" then CHECK = b end end
function Press() ASKED, SAID = {{}}, {{}}; CHECK.__scripts.OnClick(CHECK) end
function Asked() return table.concat(ASKED, ", ") end
""")
c = Checker()
L, X = lua.eval, lua.execute
c.check(L("CHECK ~= nil"), "an opened craft has a Check prices button, and no Search")
X("Press()")
c.check(L("Asked()") == "Silk Bag" and L("CHECK.text") == "Checking 1/3" and not L("CHECK.on"), "pressed: the craft first, and the button counts")
X("Advance(1)")
c.check(L("CHECK.text") == "Checking 2/3", "about a second each")
X("Advance(5)")
c.check(L("Asked()") == "Silk Bag, Bolt of Silk, Rare Dye", f"then its materials, without the one a vendor sells ({L('Asked()')})")
c.check(L("CHECK.text") == "Check prices" and L("CHECK.on"), "done: the button is itself again")
c.check(L("SAID[1]") == "not on sale right now: Rare Dye. The last known price stays.", f"what nobody sells is named ({L('SAID[1]')})")
X("ONSALE[103] = 90; Press(); Advance(5)")
c.check(L("#SAID") == 0, "all on sale: nothing to say")
X("SILENT = 'Bolt of Silk'; Press(); Advance(4)")
c.check(L("CHECK.text") == "Checking 2/3", "no answer to one: it waits")
X("Advance(8)")
c.check(L("CHECK.text") == "Check prices" and L("Asked()").endswith("Rare Dye"), "and goes on with the next after 5 seconds")
X("SILENT = nil; Press(); Fire('AUCTION_HOUSE_CLOSED'); Advance(5)")
c.check(L("Asked()") == "Silk Bag" and L("CHECK.text") == "Check prices", "the auction house closes: it stops")
X("Press(); VS.CraftBuy.Start({ { itemID = 101, quantity = 1 } })")
c.check(L("VS.Prices.LookingUp()") is None, "Buy missing pressed meanwhile: it stops, as buying looks up what it needs")
X("VS.CraftBuy.Stop(); VS.Scan.IsReceiving = function() return true end; Press()")
c.check(L("Asked()") == "" and "a scan is running" in L("SAID[1]"), "not during a scan, which it would break")
X("VS.Scan.IsReceiving = function() return false end; SHOWN = false; Press()")
c.check("open the auction house first" in L("SAID[1]"), "nor away from the auction house")
c.check(L("#ERRORS") == 0, f"no errors ({L('ERRORS[1]')})")
c.done()
