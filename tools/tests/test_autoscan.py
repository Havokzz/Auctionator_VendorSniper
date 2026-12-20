"""Runs the real UI/Widgets.lua and UI/DealsTab.lua (plus Core.lua's slash command) against stand-ins, and checks
Vendor Deals' auto-scan: button text, countdown, when it scans, when it waits, and the slash command."""
from lupa.lua51 import LuaRuntime

from harness import ADDON
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
NOW = 1000000
function time() return NOW end
function GetTime() return NOW end
function debugprofilestop() return 0 end
BUTTONS, PRINTED = {}, {}
local Methods = {}
function NewObj(kind)
  local o = { scripts = {}, shown = true, enabled = true, kind = kind }
  return setmetatable(o, { __index = function(_, k)
    if Methods[k] then return Methods[k] end
    if type(k) == 'string' and k:match('^%u') then return function() return nil end end
  end })
end
function Methods.SetScript(self, name, fn) self.scripts[name] = fn end
function Methods.GetScript(self, name) return self.scripts[name] end
function Methods.SetText(self, t) self.text = t end
function Methods.GetText(self) return self.text end
function Methods.Show(self) self.shown = true end
function Methods.Hide(self) self.shown = false end
function Methods.SetShown(self, v) self.shown = not not v end
function Methods.IsShown(self) return self.shown end
function Methods.IsVisible(self) return self.shown end
function Methods.SetEnabled(self, v) self.enabled = not not v end
function Methods.IsEnabled(self) return self.enabled end
function Methods.HasFocus() return false end
function Methods.CreateTexture() return NewObj("texture") end
function Methods.CreateFontString() return NewObj("text") end
function Methods.GetStringWidth() return 50 end
function CreateFrame(kind) return NewObj(kind) end
function CreateScrollBoxListLinearView() return NewObj("view") end
ScrollUtil = { InitScrollBoxListWithScrollBar = function() end }
function CreateDataProvider(t) return t end
ScrollBoxConstants = { RetainScrollPosition = true }
GameTooltip = NewObj("tooltip")
TIP = {}
GameTooltip.AddLine = function(self, t) TIP[#TIP + 1] = t end
GameTooltip_Hide = function() end
C_Timer = { After = function() end }
AuctionHouseFrame = NewObj("ah")
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
SlashCmdList = {}
VendorSniperDB = {}
VS = { name = "Auctionator_VendorSniper" }
""")
g = lua.globals()
def load(path):
    lua.eval("function(src, name) return assert(loadstring(src, name)) end")(
        open(ADDON + path, encoding="utf-8").read(), path)(None, g.VS)
load("UI/Widgets.lua")
lua.execute(r"""
local UI = VS.UI
function UI.Text() return NewObj("text") end
function UI.Button(parent, text, w) local b = NewObj("button"); b.text = text; b.width = w; BUTTONS[#BUTTONS + 1] = b; return b end
function UI.Background() end
function UI.AnchorInAuctionHouse() end
function UI.ClickToEdit() return { editing = false } end
setmetatable(UI, { __index = function() return function() return NewObj('helper') end end })
function VS.FormatMoney(c) return tostring(c) .. "c" end
function VS.Print(fmt, ...) PRINTED[#PRINTED + 1] = string.format(fmt, ...) end
local listeners = {}
function VS.On(name, fn) listeners[name] = listeners[name] or {}; table.insert(listeners[name], fn) end
function VS.Fire(name, ...) for _, fn in ipairs(listeners[name] or {}) do fn(...) end end
VS.deals = {}
SCANS, BUSY = 0, false
VS.Scan = { IDLE = "idle", SCANNING = "scanning", LOADING = "loading", EVALUATING = "evaluating", SORTS = {},
  IsBusy = function() return BUSY end, IsReceiving = function() return BUSY end,
  GetProgress = function() return "idle", 0, 0, 0, 0 end,
  Start = function() SCANS = SCANS + 1; BUSY = true end, Toggle = function() end }
BUYSTATE = "idle"
VS.Buy = { IDLE = "idle", SEARCHING = "searching", READY = "ready", QUOTING = "quoting", CONFIRM = "confirm",
  PURCHASING = "purchasing", DEALS = {},
  GetState = function() return BUYSTATE end, Best = function() end, IsSkipped = function() return false end,
  UseList = function() end, SetActive = function() end, Release = function() end, UsesBuyTab = function() end }
VS.Disenchant = { AtLeast = function() end, LossChanceMany = function() end }
VS.session = { bought = 0, spent = 0, value = 0 }
""")
# Core.lua: only its settings, defaults and slash command are needed; load it and fill in its defaults
lua.execute("""
GetMoneyString = function(c) return c .. 'c' end
function GetRealmName() return 'Realm' end
function UnitFullName() return 'P', 'Realm' end
""")
try:
    load("Core.lua")
except Exception as e:
    print("Core.lua load note:", str(e)[:120])
lua.execute("""
-- the defaults Core sets at login (read from its DEFAULTS table)
VendorSniperDB.autoScan = VendorSniperDB.autoScan == nil and false or VendorSniperDB.autoScan
VendorSniperDB.autoScanSeconds = VendorSniperDB.autoScanSeconds or 60
VendorSniperDB.minItemProfit, VendorSniperDB.maxSpend, VendorSniperDB.maxDisenchantRisk = 1, 0, 100
VendorSniperDB.dealSort, VendorSniperDB.dealSource = 'profit', 'vendor'
""")
load("UI/DealsTab.lua")
lua.execute("""
PANEL = VS.UI.CreateDealsTab(NewObj('parent'))
for _, b in ipairs(BUTTONS) do if (b.text or ''):match('^Auto') or b.width == 120 then AUTO = b end end
-- as in the game: a hidden frame's OnUpdate doesn't run
function Tick(seconds) for _ = 1, seconds do NOW = NOW + 1; if PANEL.shown then PANEL.scripts.OnUpdate(PANEL, 1) end end end
function Finish() BUSY = false; VS.dealsScannedAt = NOW; VS.Fire('SCAN_DONE'); VS.Fire('SCAN_CHANGED') end
""")
ok = 0
def check(cond, what):
    global ok
    assert cond, what
    ok += 1
    print("ok:", what)
L = lua.eval
check(L("AUTO ~= nil"), "an Auto-scan button on the bar")
lua.execute("PANEL:Show(); PANEL.scripts.OnShow(PANEL)")
check(L("AUTO.text") == "Auto-scan: off" and L("SCANS") == 0, "off by default: no scan")
lua.execute("Tick(300)")
check(L("SCANS") == 0, "off: still no scan after 5 minutes")
lua.execute("AUTO.scripts.OnClick(AUTO)")
check(L("VendorSniperDB.autoScan") is True and L("SCANS") == 1, "switched on with no recent scan: scans at once")
check(L("AUTO.text") == "Auto: scanning", "while scanning: Auto: scanning")
lua.execute("Tick(10); Finish(); Tick(1)")
check(L("AUTO.text") == "Auto-scan 0:59" and L("SCANS") == 1, "after a scan: counts down from 1:00 (the default)")
lua.execute("Tick(58)")
check(L("SCANS") == 1, "not before the minute is up")
lua.execute("Tick(1)")
check(L("SCANS") == 2, "a minute after the scan finished: scans again")
lua.execute("Finish(); BUYSTATE = 'confirm'; Tick(130)")
check(L("SCANS") == 2 and L("AUTO.text") == "Auto: waiting", "a purchase under way: waits, says waiting")
lua.execute("BUYSTATE = 'idle'; Tick(1)")
check(L("SCANS") == 3, "purchase done: the due scan starts")
lua.execute("BUSY = false; Tick(5)")  # a scan that stopped without finishing (no new dealsScannedAt)
check(L("SCANS") == 3, "a scan that failed to finish isn't retried every second")
lua.execute("Tick(30)")
check(L("SCANS") == 4, "it's retried after 30 seconds")
lua.execute("Finish(); AuctionHouseFrame:Hide(); Tick(200)")
check(L("SCANS") == 4, "auction house closed: no scan")
lua.execute("AuctionHouseFrame:Show(); PANEL:Hide(); Tick(200)")
check(L("SCANS") == 4, "tab hidden: the ticker doesn't run, no scan")
lua.execute("PANEL:Show(); PANEL.scripts.OnShow(PANEL)")
check(L("SCANS") == 5, "tab shown again with a scan overdue: scans at once")
lua.execute("Finish(); Tick(20); VS.dealsScannedAt = NOW; BUSY = false")  # a manual scan just finished
lua.execute("Tick(59)")
check(L("SCANS") == 5, "a manual scan resets the countdown too")
# slash command
lua.execute("PRINTED = {}; SlashCmdList.VENDORSNIPER('autoscan 90')")
check(L("VendorSniperDB.autoScanSeconds") == 90, "/vsnipe autoscan 90 sets the interval")
lua.execute("SlashCmdList.VENDORSNIPER('autoscan 10')")
check(L("VendorSniperDB.autoScanSeconds") == 30, "at least 30 seconds")
lua.execute("SlashCmdList.VENDORSNIPER('autoscan off'); Tick(1)")
check(L("VendorSniperDB.autoScan") is False and L("AUTO.text") == "Auto-scan: off", "/vsnipe autoscan off")
lua.execute("TIP = {}; AUTO.scripts.OnEnter(AUTO)")
tip = " ".join(str(x) for x in lua.eval("TIP").values())
check("turn it on" in tip and "30s" in tip and "Buy key" in tip, "tooltip: on/off, the interval, buying needs a click")
lua.execute("OPENED = 0; VS.OpenOptions = function() OPENED = OPENED + 1 end")
lua.execute("for _, b in ipairs(BUTTONS) do if b.text == 'Options' then OPTIONS = b end end")
check(L("OPTIONS ~= nil"), "an Options button at the top")
lua.execute("OPTIONS.scripts.OnClick(OPTIONS)")
check(L("OPENED") == 1, "clicking it opens Profiteer's options")
print(f"\nall {ok} checks passed")
