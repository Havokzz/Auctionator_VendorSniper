"""Shared pieces for Profiteer's offline tests (tools/tests/test_*.py, run by tools/run_tests.py).

The tests run the add-on's real Lua files under Lua 5.1 (lupa) against stand-ins for the game's API. They can't
catch everything the real client does differently, but they do catch load-order mistakes and nil errors.

    from harness import ADDON, new_lua, load, Checker
"""
import os
import sys

from lupa.lua51 import LuaRuntime

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
# the add-on folder; a test can be pointed at another copy (an older version, to show a bug) with ADDON_DIR
ADDON = os.environ.get("ADDON_DIR") or os.path.join(ROOT, "Auctionator_VendorSniper")
ADDON = ADDON.replace("\\", "/").rstrip("/") + "/"
ADDON_NAME = "Auctionator_VendorSniper"


def new_lua():
    return LuaRuntime(unpack_returned_tuples=True)


def load(lua, path, vs=None, name=ADDON_NAME):
    """Runs one of the add-on's files the way the game does: as a chunk given (addon name, private table)."""
    with open(ADDON + path.replace("\\", "/"), encoding="utf-8") as f:
        source = f.read()
    chunk = lua.eval("function(src, n) return assert(loadstring(src, n)) end")(source, path.replace("\\", "/"))
    return chunk(name, vs if vs is not None else lua.globals().VS)


def toc_files():
    """The add-on's Lua files in the order its TOC loads them."""
    files = []
    with open(ADDON + ADDON_NAME + ".toc", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and line.endswith(".lua"):
                files.append(line.replace("\\", "/"))
    return files


class Checker:
    """check(condition, what): prints ok/FAIL; done() prints the total and exits 1 if anything failed."""

    def __init__(self):
        self.passed, self.failed = 0, []

    def check(self, condition, what):
        if condition:
            self.passed += 1
            print("ok:", what)
        else:
            self.failed.append(what)
            print("FAIL:", what)

    def done(self):
        if self.failed:
            print(f"\n{len(self.failed)} of {self.passed + len(self.failed)} checks FAILED")
            sys.exit(1)
        print(f"\nall {self.passed} checks passed")


# The game's item API is strict: C_Item.GetItemInfo errors on nil, as in the real client (Disenchant-only scans
# in 2.8.2 hit this). Tests that stand in for C_Item should go through STRICT_ITEM_INFO.
STRICT_ITEM_INFO = r"""
function StrictItemInfo(lookup)
  return function(item)
    if item == nil or (type(item) ~= "number" and type(item) ~= "string") then
      error("Usage: local itemInfo = C_Item.GetItemInfo(itemInfo)", 2)
    end
    return lookup(item)
  end
end
"""


# A permissive stand-in for the game's API, for loading the whole add-on (test_load_order.py and others):
# frames and unknown globals are stand-ins; VendorSniperDB is nil until a test sets it; dropdowns ask isSelected
# while being set up; C_Item.GetItemInfo errors on nil; times, money and strings are plain values.
# Fire(event, ...) and RunTimers() collect errors in ERRORS.
GAME = STRICT_ITEM_INFO + r"""
UNKNOWN = {}
local Fake
local FakeMeta = {}
FRAMES, TIMERS = {}, {}
local Methods = {}
function Fake(kind) return setmetatable({ __kind = kind or "fake", __scripts = {}, __events = {} }, FakeMeta) end
FakeMeta.__index = function(self, key)
  local m = Methods[key]
  if m then return m end
  local child = Fake("field " .. tostring(key))
  rawset(self, key, child)
  return child
end
FakeMeta.__call = function() return Fake("result") end
FakeMeta.__tostring = function(self) return "<" .. rawget(self, "__kind") .. ">" end
FakeMeta.__concat = function(a, b) return tostring(a) .. tostring(b) end
for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm" }) do
  FakeMeta[op] = function() return 0 end
end
FakeMeta.__len = function() return 0 end
function IsFake(x) return getmetatable(x) == FakeMeta end

-- frames: scripts and events are recorded so the test can fire them
function Methods.SetScript(self, name, fn) self.__scripts[name] = fn end
function Methods.GetScript(self, name) return self.__scripts[name] end
function Methods.HookScript(self, name, fn)
  local old = self.__scripts[name]
  self.__scripts[name] = old and function(...) old(...); fn(...) end or fn
end
function Methods.RegisterEvent(self, e) self.__events[e] = true end
function Methods.RegisterUnitEvent(self, e) self.__events[e] = true end
function Methods.UnregisterEvent(self, e) self.__events[e] = nil end
function Methods.UnregisterAllEvents(self) self.__events = {} end
function Methods.IsEventRegistered(self, e) return self.__events[e] == true end
function Methods.Show(self) self.__shown = true end
function Methods.Hide(self) self.__shown = false end
function Methods.SetShown(self, shown) self.__shown = shown and true or false end
function Methods.IsShown(self) return self.__shown ~= false end
function Methods.IsVisible(self) return self.__shown ~= false end
function Methods.GetName(self) return rawget(self, "__name") end
function Methods.GetObjectType(self) return rawget(self, "__kind") end
function Methods.IsForbidden() return false end
function Methods.GetWidth() return 100 end
function Methods.GetHeight() return 20 end
function Methods.GetSize() return 100, 20 end
function Methods.GetStringWidth() return 50 end
function Methods.GetStringHeight() return 12 end
function Methods.GetText() return "" end
function Methods.GetNumber() return 0 end
function Methods.GetValue() return 0 end
function Methods.GetChecked() return false end
function Methods.GetNumPoints() return 0 end
function Methods.GetFrameLevel() return 1 end
function Methods.GetVerticalScroll() return 0 end
function Methods.GetScale() return 1 end
function Methods.GetEffectiveScale() return 1 end
function Methods.GetLeft() return 0 end
function Methods.GetRight() return 100 end
function Methods.GetTop() return 100 end
function Methods.GetBottom() return 0 end
function Methods.GetCenter() return 50, 50 end
function Methods.GetID() return 1 end
function Methods.GetAlpha() return 1 end
function Methods.GetNumLines() return 0 end
function Methods.GetMinMaxValues() return 0, 100 end
function Methods.IsMouseOver() return false end
function Methods.HasFocus() return false end
function Methods.IsEnabled() return true end
-- dropdowns (Blizzard_Menu): SetupMenu builds the menu at once, and building it asks every radio and
-- checkbox whether it's selected
local function MenuRoot()
  local root = Fake("menu")
  local function element() return Fake("menu element") end
  root.CreateRadio = function(_, text, isSelected, setSelected, data) isSelected(data); return element() end
  root.CreateCheckbox = function(_, text, isSelected, setSelected, data) isSelected(data); return element() end
  root.CreateButton = function() return element() end
  root.CreateTitle = function() return element() end
  root.CreateDivider = function() return element() end
  root.CreateSpacer = function() return element() end
  return root
end
function Methods.SetupMenu(self, generator)
  self.__generator = generator
  generator(self, MenuRoot())
end
function Methods.GenerateMenu(self)
  if self.__generator then self.__generator(self, MenuRoot()) end
end
-- scroll lists: the row initializer each list view is given, for a test to build and fill real rows
INITIALIZERS = {}
function Methods.SetElementInitializer(self, template, fn) INITIALIZERS[#INITIALIZERS + 1] = fn end

function CreateFrame(kind, name, parent, template)
  local f = Fake(kind or "Frame")
  rawset(f, "__name", name)
  if name then rawset(_G, name, f) end
  FRAMES[#FRAMES + 1] = f
  return f
end

-- plain values the add-on does arithmetic, comparisons or string work with
NOW = 1797400000
function time() return NOW end
function GetTime() return 1000 end
function GetServerTime() return NOW end
function debugprofilestop() return 0 end
function GetMoney() return 1000000 end
function GetRealmName() return "Realm" end
function GetNormalizedRealmName() return "Realm" end
function UnitName() return "Tester", nil end
function UnitFullName() return "Tester", "Realm" end
function UnitFactionGroup() return "Horde", "Horde" end
function UnitLevel() return 60 end
function UnitClass() return "Warrior", "WARRIOR", 1 end
function UnitGUID() return "Player-1-0001" end
function GetLocale() return "enUS" end
function GetBuildInfo() return "1.0.0", "1", "Dec 1 2026", 16001 end
function GetAddOnMetadata(_, field) return field == "Version" and "test" or nil end
C_AddOns = { GetAddOnMetadata = GetAddOnMetadata, IsAddOnLoaded = function() return true end,
  LoadAddOn = function() return true end }
function IsAddOnLoaded() return true end
function GetCVar() return "0" end
function GetCVarBool() return false end
function InCombatLockdown() return false end
function IsShiftKeyDown() return false end
function IsControlKeyDown() return false end
function IsAltKeyDown() return false end
function GetScreenWidth() return 1920 end
function GetScreenHeight() return 1080 end
function GetNumGroupMembers() return 0 end
function IsInGroup() return false end
function GetMerchantNumItems() return 0 end
function GetInboxNumItems() return 0, 0 end
function GetNumBindings() return 0 end
function GetBindingKey() return nil end
function GetCursorPosition() return 0, 0 end
function IsPlayerSpell() return false end
function GetSpellInfo() return nil end
C_Spell = { GetSpellInfo = function() return nil end, GetSpellName = function() return nil end,
  IsSpellKnown = function() return false end }
C_Container = { GetContainerNumSlots = function() return 0 end, GetContainerItemInfo = function() return nil end,
  GetContainerItemLink = function() return nil end, GetContainerItemID = function() return nil end }
C_Item = setmetatable({
  GetItemInfo = StrictItemInfo(function() return nil end),
  GetItemInfoInstant = function() return nil end,
  GetItemNameByID = function() return nil end,
  GetItemIconByID = function() return 134400 end,
  GetItemCount = function() return 0 end,
  GetDetailedItemLevelInfo = function() return nil end,
  IsItemDataCachedByID = function() return false end,
  RequestLoadItemDataByID = function() end,
  GetItemQualityByID = function() return nil end,
}, { __index = function(_, k) return function() return nil end end })
GetItemInfo = C_Item.GetItemInfo
C_Timer = {
  After = function(_, fn) TIMERS[#TIMERS + 1] = fn end,
  NewTimer = function(_, fn) TIMERS[#TIMERS + 1] = fn; return Fake("timer") end,
  NewTicker = function() return Fake("ticker") end,
}
SlashCmdList = {}
hash_SlashCmdList = {}
function hooksecurefunc(a, b, c)
  local tbl, name, fn = a, b, c
  if type(a) == "string" then tbl, name, fn = _G, a, b end
  local old = tbl[name]
  if type(old) == "function" then tbl[name] = function(...) local r = { old(...) }; fn(...); return unpack(r) end end
end
function securecallfunction(fn, ...) return fn(...) end
function issecure() return false end
-- Lua helpers the game adds
strsplit = function(sep, s, n)
  local out, start = {}, 1
  while true do
    local i, j = string.find(s, sep, start, true)
    if not i or (n and #out == n - 1) then out[#out + 1] = s:sub(start); break end
    out[#out + 1] = s:sub(start, i - 1); start = j + 1
  end
  return unpack(out)
end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
strjoin = function(sep, ...) return table.concat({ ... }, sep) end
strlower, strupper, strlen, strsub, strfind = string.lower, string.upper, string.len, string.sub, string.find
format, gsub, tinsert, tremove = string.format, string.gsub, table.insert, table.remove
floor, ceil, abs, max, min = math.floor, math.ceil, math.abs, math.max, math.min
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function tContains(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
function CopyTable(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end return c end
function Mixin(o, ...) for _, m in ipairs({ ... }) do for k, v in pairs(m) do o[k] = v end end return o end
function CreateFromMixins(...) return Mixin({}, ...) end
function CreateColor(r, g, b, a)
  local c = { r = r, g = g, b = b, a = a or 1 }
  function c.WrapTextInColorCode(_, t) return t end
  function c.GenerateHexColor() return "ffffffff" end
  function c.GetRGB() return r, g, b end
  function c.GetRGBA() return r, g, b, a or 1 end
  return c
end
for _, name in ipairs({ "NORMAL_FONT_COLOR", "HIGHLIGHT_FONT_COLOR", "WHITE_FONT_COLOR", "GRAY_FONT_COLOR",
  "RED_FONT_COLOR", "GREEN_FONT_COLOR", "ORANGE_FONT_COLOR", "YELLOW_FONT_COLOR", "DISABLED_FONT_COLOR",
  "LIGHTGRAY_FONT_COLOR", "BLUE_FONT_COLOR" }) do
  _G[name] = CreateColor(1, 1, 1)
end
function GetMoneyString(c) return tostring(c) .. "c" end
function BreakUpLargeNumbers(n) return tostring(n) end
function Round(x) return math.floor(x + 0.5) end
function Clamp(x, a, b) return math.max(a, math.min(b, x)) end
AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"
Enum = setmetatable({
  ItemQuality = { Poor = 0, Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 },
  ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Armor = 4, Reagent = 5, Tradegoods = 7, Recipe = 9 },
  TooltipDataType = { Item = 0 },
}, { __index = function(_, k) local t = Fake("Enum." .. k); return t end })
-- Auctionator: present, with no prices
Auctionator = Fake("Auctionator")
Auctionator.API = { v1 = setmetatable({}, { __index = function() return function() return nil end end }) }

-- any other global: a stand-in, noted
setmetatable(_G, { __index = function(_, k)
  if k == "VendorSniperDB" or k == "VendorSniperCharDB" then return nil end
  -- the game's all-capitals globals are constants (numbers, strings): unknown ones are nil, so the add-on's
  -- own fallbacks (NUM_BAG_SLOTS or 4) are used
  if type(k) == "string" and k:match("^[%u%d_]+$") then return nil end
  UNKNOWN[k] = true
  return Fake("global " .. tostring(k))
end })
VS = {}

-- Fires an event at every frame registered for it; errors are collected, not raised.
ERRORS = {}
function Fire(event, ...)
  for _, f in ipairs(FRAMES) do
    local handler = f.__scripts.OnEvent
    if f.__events[event] and handler then
      local ok, err = pcall(handler, f, event, ...)
      if not ok then ERRORS[#ERRORS + 1] = event .. ": " .. tostring(err) end
    end
  end
end
function RunTimers()
  for _ = 1, 20 do
    local list = TIMERS; TIMERS = {}
    if #list == 0 then return end
    for _, fn in ipairs(list) do
      local ok, err = pcall(fn)
      if not ok then ERRORS[#ERRORS + 1] = "timer: " .. tostring(err) end
    end
  end
end
"""


# A GameTooltip that records what it's asked to show: TT.shown (the call that set its item: "SetHyperlink <link>",
# "SetItemKey <id>", "SetItemByID <id>"), TT.lines ("left | right" per line), TT.hooks (HookScript), TT.item (the
# link GetItem returns). Run after GAME and before loading the add-on's files, so their hooks land on it.
RECORDING_TOOLTIP = r"""
TT = { lines = {}, hooks = {} }
local Recorder = {}
function Recorder:SetOwner(owner) TT.lines, TT.shown, TT.owner = {}, nil, owner end
function Recorder:GetOwner() return TT.owner end
function Recorder:IsShown() return TT.owner ~= nil end
function Recorder:SetHyperlink(link) TT.shown = "SetHyperlink " .. tostring(link) end
function Recorder:SetItemKey(id) TT.shown = "SetItemKey " .. tostring(id) end
function Recorder:SetSpellByID(id) TT.shown = "SetSpellByID " .. tostring(id) end
function Recorder:SetItemByID(id) TT.shown = "SetItemByID " .. tostring(id) end
function Recorder:AddLine(text) TT.lines[#TT.lines + 1] = tostring(text) end
function Recorder:AddDoubleLine(l, r) TT.lines[#TT.lines + 1] = tostring(l) .. " | " .. tostring(r) end
function Recorder:HookScript(name, fn) TT.hooks[name] = fn end
function Recorder:GetItem() return "item", TT.item end
function Recorder:GetName() return "GameTooltip" end
function Recorder:IsForbidden() return false end
GameTooltip = setmetatable(Recorder, { __index = function() return function() end end })
"""
