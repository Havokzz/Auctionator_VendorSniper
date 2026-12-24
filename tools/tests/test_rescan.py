"""Runs the real Scan.lua against a stand-in auction house and checks that a scan after another updates the
Vendor Deals list in place: it doesn't empty, each deal keeps its object, unseen deals stay until the scan ends,
deals not found again drop out, a sold-out deal isn't brought back, and a stopped rescan keeps the unseen ones."""
from lupa.lua51 import LuaRuntime

from harness import ADDON
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
NOW = 1000
function GetTime() return NOW end
function time() return NOW end
local clock = 0
function debugprofilestop() clock = clock + 0.01; return clock end
TIMERS = {}
C_Timer = { After = function(_, fn) TIMERS[#TIMERS + 1] = fn end }
function RunTimers() for _ = 1, 50 do local t = TIMERS; TIMERS = {}; if #t == 0 then return end; for _, fn in ipairs(t) do fn() end end end
local Methods = {}
function NewObj(kind)
  local o = { scripts = {}, events = {}, shown = true, kind = kind }
  return setmetatable(o, { __index = function(_, k)
    if Methods[k] then return Methods[k] end
    if type(k) == 'string' and k:match('^%u') then return function() return nil end end
  end })
end
function Methods.SetScript(self, n, fn) self.scripts[n] = fn end
function Methods.RegisterEvent(self, e) self.events[e] = true end
function Methods.UnregisterEvent(self, e) self.events[e] = nil end
function Methods.IsEventRegistered(self, e) return self.events[e] == true end
function Methods.IsShown(self) return self.shown end
FRAMES = {}
function CreateFrame(kind) local f = NewObj(kind); FRAMES[#FRAMES + 1] = f; return f end
function hooksecurefunc(t, name, fn) local old = t[name]; t[name] = function(...) local r = old(...); fn(...); return r end end
AuctionHouseFrame = NewObj("ah")
RESULTS, FULL = {}, false
C_AuctionHouse = {
  SendBrowseQuery = function() end, RequestMoreBrowseResults = function() end,
  IsThrottledMessageSystemReady = function() return true end,
  HasFullBrowseResults = function() return FULL end,
  GetBrowseResults = function() return RESULTS end,
}
C_Item = { GetItemInfo = function(id) return "Item" .. id, "[Item" .. id .. "]", 2 end,
  GetItemIconByID = function() return 1 end, RequestLoadItemDataByID = function() end }
VendorSniperDB = { minItemProfit = 1, dealSort = "profit", dealSource = "vendor", maxDisenchantRisk = 100 }
VS = { deals = {} }
function VS.GetSetting(k) return VendorSniperDB[k] end
local listeners = {}
function VS.On(n, fn) listeners[n] = listeners[n] or {}; table.insert(listeners[n], fn) end
REPLACED = 0
function VS.Fire(n, ...) if n == "DEALS_CHANGED" and (...) == true then REPLACED = REPLACED + 1 end
  for _, fn in ipairs(listeners[n] or {}) do fn(...) end end
function VS.Print() end
function VS.Debug() end
function VS.SafeRegister(f, e) f:RegisterEvent(e) end
SELL = { [1] = 50, [2] = 40, [3] = 30, [4] = 60 }
VS.ItemData = { LoadMany = function(list, t, cb) cb(0); return {} end, GetProgress = function() return 0, 0 end,
  GetSellInfo = function(id) return SELL[id], 1 end }
VS.Disenchant = { WorthOf = function(sellPrice) return sellPrice, "vendor" end,
  GetMaterials = function() end, TooRisky = function() return false end, LossChance = function() end }
VS.AutoSell = { VendorsRefuse = function() return false end }
""")
lua.eval("function(src, n) return assert(loadstring(src, n)) end")(open(ADDON + "Scan.lua", encoding="utf-8").read(),
                                                                    "Scan.lua")(None, lua.globals().VS)
lua.execute(r"""
EVENTS = FRAMES[1]
function Result(id, price) return { itemKey = { itemID = id }, minPrice = price, totalQuantity = 1 } end
function Page(first, list, full)
  FULL = full
  if first then RESULTS = list; EVENTS.scripts.OnEvent(EVENTS, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  else for _, r in ipairs(list) do RESULTS[#RESULTS + 1] = r end
    EVENTS.scripts.OnEvent(EVENTS, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", list) end
  RunTimers()
end
function Ids() local t = {} for _, d in ipairs(VS.deals) do t[#t + 1] = d.itemID end table.sort(t) return table.concat(t, ",") end
function Deal(id) for _, d in ipairs(VS.deals) do if d.itemID == id then return d end end end
""")
ok = 0
def check(cond, what):
    global ok
    assert cond, what
    ok += 1
    print("ok:", what)
L = lua.eval
# scan 1: three deals
lua.execute("VS.Scan.Start(); Page(true, { Result(1, 10), Result(2, 10), Result(3, 10) }, true)")
check(L("Ids()") == "1,2,3" and not L("VS.Scan.IsBusy()"), "first scan: three deals")
check(L("REPLACED") == 1, "the first scan started from an empty list")
lua.execute("A, B = Deal(1), Deal(2)")
# scan 2: a rescan
lua.execute("REPLACED = 0; NOW = NOW + 120; VS.Scan.Start()")
check(L("Ids()") == "1,2,3" and L("REPLACED") == 0, "rescan starts: the list stays, no start-over")
lua.execute("Page(true, { Result(1, 20) }, false)")
check(L("Ids()") == "1,2,3" and L("Deal(1) == A") and L("Deal(1).price") == 20,
      "first page: item 1 updated in place (same deal, new price), 2 and 3 still shown")
lua.execute("Page(false, { Result(3, 35) }, false)")
check(L("Ids()") == "1,2", "item 3 reached and no longer a deal (35 > its 30): it drops out")
lua.execute("Page(false, { Result(4, 10) }, true)")
check(L("Ids()") == "1,4" and not L("VS.Scan.IsBusy()"),
      "scan ends: new deal 4 in, item 2 (not found again) out")
check(L("Deal(1) == A"), "the deal being bought is still the same object")
# a sold-out deal during a rescan isn't brought back
lua.execute("NOW = NOW + 120; VS.Scan.Start(); VS.Scan.RemoveDeal(Deal(4))")
check(L("Ids()") == "1", "sold out during a rescan: gone from the list")
lua.execute("Page(true, { Result(1, 20) }, false)")
check(L("Ids()") == "1", "the next page doesn't bring it back from the previous list")
lua.execute("Page(false, { Result(4, 10) }, true)")
check(L("Ids()") == "1", "nor when the scan reaches it (its results are older than the sell-out)")
# a rescan stopped partway keeps the deals it hadn't reached
lua.execute("NOW = NOW + 120; VS.Scan.Start(); Page(true, { Result(2, 10) }, false)")
check(L("Ids()") == "1,2", "rescan: new deal 2 shows while 1 isn't reached yet")
lua.execute("VS.Scan.Stop(); RunTimers()")
check(L("Ids()") == "1,2" and not L("VS.Scan.IsBusy()"), "stopped partway: the unreached deal 1 stays")
# the auction house closing mid-rescan
lua.execute("NOW = NOW + 120; VS.Scan.Start(); Page(true, { Result(3, 10) }, false)")
lua.execute("EVENTS.scripts.OnEvent(EVENTS, 'AUCTION_HOUSE_CLOSED'); RunTimers()")
check(L("Ids()") == "1,2,3" and not L("VS.Scan.IsBusy()"), "auction house closed mid-rescan: the list stays")
print(f"\nall {ok} checks passed")
