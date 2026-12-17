"""Loads every file in the TOC's order the way the game does, then fires the login events, and checks nothing
errors. Catches load-order mistakes like 2.8.0's: the game runs an add-on's files before its saved variables
exist, so anything that reads VendorSniperDB while the files load (Options built its Deals dropdown, and
Blizzard's dropdowns ask "is this selected?" right away) errors at every login.

The game's API is a permissive stand-in: frames and unknown functions return more stand-ins. What matters for
these bugs is real: VendorSniperDB is nil until ADDON_LOADED, dropdowns call their isSelected checks while being
set up, C_Item.GetItemInfo errors on nil, and times, money and strings are plain values.
"""
from harness import ADDON_NAME, STRICT_ITEM_INFO, Checker, load, new_lua, toc_files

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


def run(saved):
    """Loads the add-on, then logs in. saved: Lua for the saved variables the game assigns before ADDON_LOADED
    (nil for a new user). Returns (file errors, event errors)."""
    lua = new_lua()
    lua.execute(GAME)
    file_errors = []
    for path in toc_files():
        try:
            load(lua, path)
        except Exception as e:  # noqa: BLE001 - every error is a finding
            file_errors.append(f"{path}: {str(e).splitlines()[0]}")
    lua.execute(f"rawset(_G, 'VendorSniperDB', {saved})")
    lua.execute(f"""
      Fire("ADDON_LOADED", "Auctionator"); Fire("ADDON_LOADED", "{ADDON_NAME}")
      Fire("PLAYER_LOGIN"); Fire("PLAYER_ENTERING_WORLD", true, false); RunTimers()
    """)
    event_errors = [str(e).splitlines()[0] for e in lua.globals().ERRORS.values()]
    saved_ok = lua.eval("type(rawget(_G, 'VendorSniperDB')) == 'table'")
    return file_errors, event_errors, saved_ok


c = Checker()
files = toc_files()
c.check(len(files) > 20, f"the TOC lists the add-on's files ({len(files)})")
for label, saved in (("a new user (no saved variables)", "nil"),
                     ("an existing user", "{ dealSource = 'both', minItemProfit = 100, autoScan = true }")):
    file_errors, event_errors, saved_ok = run(saved)
    for e in file_errors + event_errors:
        print("   ", e)
    c.check(not file_errors, f"{label}: every file loads without an error, before the saved variables exist")
    c.check(not event_errors, f"{label}: ADDON_LOADED, PLAYER_LOGIN and PLAYER_ENTERING_WORLD run without an error")
    c.check(saved_ok, f"{label}: VendorSniperDB is set up at ADDON_LOADED")
c.done()
