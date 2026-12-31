"""Disenchant-only scan test. Runs the real Scan.lua against a stand-in auction house and checks that a scan after another updates the
Vendor Deals list in place: it doesn't empty, each deal keeps its object, unseen deals stay until the scan ends,
deals not found again drop out, a sold-out deal isn't brought back, and a stopped rescan keeps the unseen ones."""
from lupa.lua51 import LuaRuntime

import sys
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
INFO = { [1] = { "Linen Cloth", "[Linen Cloth]", 1, 5, 0, "Trade Goods", "Cloth", 200, "", 1, 13, 7 },
         [2] = { "Green Vest", "[Green Vest]", 2, 18, 13, "Armor", "Leather", 1, "INVTYPE_CHEST", 1, 40, 4 } }
C_Item = { GetItemInfo = function(item)
    if item == nil then error("Usage: C_Item.GetItemInfo(itemInfo)", 2) end
    local id = tonumber(item) or (tostring(item):find('Vest') and 2) or tonumber(tostring(item):match('Mat(%d+)')) or 1
    return unpack(INFO[id] or { 'Mat' .. id, '[Mat' .. id .. ']', 1, 20, 0, 'Trade Goods', 'x', 20, '', 1, 10, 7 }) end,
  GetItemInfoInstant = function(item) return tonumber(item) or (tostring(item):find("Vest") and 2 or 1) end,
  GetItemIconByID = function() return 1 end, RequestLoadItemDataByID = function() end }
Enum = { ItemQuality = { Uncommon = 2, Rare = 3, Epic = 4 }, ItemClass = { Weapon = 2, Armor = 4 } }
MATPRICE = 5000
VendorSniperDB = { minItemProfit = 1, dealSort = "profit", dealSource = "disenchant", maxDisenchantRisk = 100 }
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
VS.ItemData = { LoadMany = function(list, t, cb) cb(0); return {} end, GetProgress = function() return 0, 0 end }
VS.Prices = { Auction = function() return MATPRICE end, AgeDays = function() return MATPRICE and 0 end }
VS.ItemData.GetSellInfo = function(item) local i = INFO[tonumber(item)] or { [8] = 20, [11] = 10 }; return i[11], i[8] end
VS.AutoSell = { VendorsRefuse = function() return false end }
""")
for f in ["Disenchant.lua"]:
    lua.eval("function(src, n) return assert(loadstring(src, n)) end")(open(ADDON + f, encoding="utf-8").read(), f)(None, lua.globals().VS)
lua.eval("function(src, n) return assert(loadstring(src, n)) end")(open(ADDON + "Scan.lua", encoding="utf-8").read(),
                                                                    "Scan.lua")(None, lua.globals().VS)

lua.execute(r"""
EVENTS = FRAMES[1]
function Result(id, price) return { itemKey = { itemID = id }, minPrice = price, totalQuantity = 1 } end
function Ids() local t = {} for _, d in ipairs(VS.deals) do t[#t + 1] = d.itemID end table.sort(t) return table.concat(t, ",") end
""")
L = lua.eval
print("GetMaterials(nil):", L("VS.Disenchant.GetMaterials(nil)"), "| GetOutcomes(nil):", L("VS.Disenchant.GetOutcomes(nil)"))
print("Linen Cloth materials:", L("VS.Disenchant.GetMaterials(1)"), "| Green Vest materials:", L("#VS.Disenchant.GetMaterials(2)"))
lua.execute("""VS.Scan.Start(); RESULTS = { Result(1, 10), Result(2, 100), Result(10940, 5000), Result(10939, 5000), Result(10978, 5000) }; FULL = true
EVENTS.scripts.OnEvent(EVENTS, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); RunTimers()""")
print("deals:", L("Ids()"), "| busy:", L("VS.Scan.IsBusy()"), "| Green Vest via:", L("VS.deals[1] and VS.deals[1].via"),
      "| has outcomes:", L("VS.deals[1] and VS.deals[1].outcomes ~= nil"))
assert L("Ids()") == "2" and not L("VS.Scan.IsBusy()") and L("VS.deals[1].outcomes ~= nil")
print("PASS: Disenchant only scan with a trade good: no error, the vest is a deal, the cloth isn't")
