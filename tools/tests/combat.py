"""Combat, for the offline tests: hidden values, blocked actions, and a run through everything an add-on does.

The same file is kept in every Havokzz add-on with combat tests; change it in all of them. It goes on top of a
stand-in for the game (one that has CreateFrame), before the add-on's files are loaded:

    lua.execute(GAME); lua.execute(COMBAT)

COMBAT.on       in combat: InCombatLockdown() is true, and blocked actions are written down in COMBAT.blocked
COMBAT.hidden   the calls given to Cover() answer with hidden ("secret") values
COMBAT.says     whether C_Secrets admits to it. False is the case that catches people out
Secret(v)       v as a hidden value. type() still says what it is, as in the game, so checking the type of
                something doesn't protect against it being hidden

A blocked action isn't a Lua error in the game (it shows the "blocked from an action" message and does nothing),
so here it's a line in COMBAT.blocked, and pcall can't cover it up.

What it can't show: the game also raises an error for hidden == x, "if hidden then" and t[hidden]. Lua 5.1 gives
a stand-in no way to do that (== is false, "if" is true, t[hidden] is nil), so the checks look at what the add-on
shows and saves as well.

The protected methods are the ones marked IsProtectedFunction in the API documentation of Forever 1.60.1.71619,
and SetAttribute. Files are loaded before the lockdown starts, so a secure button may be made there.
"""

COMBAT = r"""
COMBAT = { on = false, hidden = false, says = true, blocked = {}, tickers = {} }

-- Hidden values: comparing one or doing maths on it is an error.
local secrets = setmetatable({}, { __mode = "k" }) -- [hidden value] = its type
local realType = type
function Secret(v)
  local s = newproxy(true)
  secrets[s] = v == nil and "number" or realType(v)
  return s
end
function issecretvalue(v) return v ~= nil and secrets[v] ~= nil end
function type(...)
  local v = ...
  return v ~= nil and secrets[v] or realType(...)
end
C_Secrets = setmetatable({}, { __index = function() return function() return COMBAT.hidden and COMBAT.says end end })

local function At(path)
  local owner, name = _G, path
  local space, field = path:match("^([%w_]+)%.([%w_]+)$")
  if space then owner, name = rawget(_G, space), field end
  return owner, name
end

-- Cover("C_Spell.GetSpellCooldown", ...): while COMBAT.hidden, what these return is hidden. A table comes back
-- with every field hidden, nil stays nil.
function Cover(...)
  for _, path in ipairs({ ... }) do
    local owner, name = At(path)
    local real = owner and rawget(owner, name)
    if real then
      owner[name] = function(...)
        if not COMBAT.hidden then return real(...) end
        local n, r = 0, nil
        local function keep(...) n = select("#", ...); r = { ... } end
        keep(real(...))
        for i = 1, n do
          if type(r[i]) == "table" then
            local t = {}
            for k, v in pairs(r[i]) do t[k] = Secret(v) end
            r[i] = t
          elseif r[i] ~= nil then
            r[i] = Secret(r[i])
          end
        end
        return unpack(r, 1, n)
      end
    end
  end
end

-- Blocked actions
function InCombatLockdown() return COMBAT.on end
function UnitAffectingCombat() return COMBAT.on end
local function Block(what)
  local where = "?"
  for level = 3, 20 do
    local info = debug.getinfo(level, "Sl")
    if not info then break end
    if info.source:sub(1, 1) == "@" then where = info.short_src .. ":" .. info.currentline; break end
  end
  COMBAT.blocked[#COMBAT.blocked + 1] = what .. " at " .. where
end

for path in ([[ShowUIPanel HideUIPanel SetUIPanelShown ToggleFrame SetBinding SetBindingClick SetBindingSpell
  SetBindingItem SetBindingMacro SaveBindings LoadBindings SetOverrideBinding SetOverrideBindingClick
  SetOverrideBindingSpell SetOverrideBindingItem SetOverrideBindingMacro ClearOverrideBindings RegisterStateDriver
  UnregisterStateDriver RegisterAttributeDriver UnregisterAttributeDriver CreateMacro EditMacro DeleteMacro
  Settings.OpenToCategory C_SettingsUtil.OpenSettingsPanel]]):gmatch("%S+") do
  local owner, name = At(path)
  local space = path:match("^([%w_]+)%.")
  if space and not owner and _G[space] then -- answered by the stand-in's catch-all: make it a real one
    owner = _G[space]
    rawset(_G, space, owner)
  end
  local real = owner and rawget(owner, name)
  if owner then
    rawset(owner, name, function(...)
      if COMBAT.on then Block(path) return end
      if real then return real(...) end
    end)
  end
end

-- Protected frames: one made from a Secure template, and whatever it sits in or is anchored to. That second half
-- is how a whole window ends up stuck in combat. COMBAT.Parent(frame), if a test sets it, finds the parent of
-- frames the stand-in makes without CreateFrame (a list's rows).
local METHODS = {}
for name in ([[AdjustPointsOffset ClearAllPoints ClearPoint ClearPointsOffset Disable Enable EnableKeyboard
  EnableMouse EnableMouseMotion EnableMouseWheel Hide Lower Raise RegisterForClicks RegisterForMouse SetAllPoints
  SetAttribute SetClampRectInsets SetClampedToScreen SetEnabled SetFixedFrameLevel SetFixedFrameStrata SetFrameLevel
  SetFrameStrata SetHeight SetHitRectInsets SetHorizontalScroll SetID SetIgnoreParentScale SetMouseClickEnabled
  SetMouseMotionEnabled SetParent SetPoint SetPropagateMouseClicks SetScale SetScrollChild SetShown SetSize
  SetToplevel SetVerticalScroll SetWidth Show StartMoving StartSizing StopMovingOrSizing]]):gmatch("%S+") do
  METHODS[#METHODS + 1] = name
end
local names = {}
local protected, holds = {}, {} -- holds[frame] = the frames it sits in or is anchored to
local function Protect(frame)
  if type(frame) ~= "table" or protected[frame] or frame == rawget(_G, "UIParent") then return end
  protected[frame] = true
  for other in pairs(holds[frame] or {}) do Protect(other) end
  if COMBAT.Parent then Protect(COMBAT.Parent(frame)) end
end
local function Hold(frame, other)
  if type(other) ~= "table" or other == frame then return end
  holds[frame] = holds[frame] or {}
  holds[frame][other] = true
  if protected[frame] then Protect(other) end
end
function IsProtectedFrame(frame) return protected[frame] == true end

local wrapped
local function Wrap(frame)
  if not wrapped then
    wrapped = {}
    for _, name in ipairs(METHODS) do
      local ok, real = pcall(function() return frame[name] end)
      if ok and real then
        wrapped[name] = function(self, ...)
          if COMBAT.on and protected[self] then
            Block((names[self] or "a secure frame") .. ":" .. name)
            return
          end
          if name == "SetPoint" then
            Hold(self, (select(2, ...)))
          elseif name == "SetAllPoints" or name == "SetParent" then
            Hold(self, (...))
          end
          return real(self, ...)
        end
      end
    end
  end
  for name, fn in pairs(wrapped) do rawset(frame, name, fn) end
end
local MakeFrame = CreateFrame
function CreateFrame(kind, name, parent, template, ...)
  local secure = type(template) == "string" and template:find("Secure") ~= nil
  if secure and COMBAT.on then Block("CreateFrame " .. template) end
  local frame = MakeFrame(kind, name, parent, template, ...)
  names[frame] = name
  Wrap(frame)
  Hold(frame, parent)
  if secure then Protect(frame) end
  return frame
end

local ticker = C_Timer.NewTicker
C_Timer.NewTicker = function(seconds, fn, ...)
  COMBAT.tickers[#COMBAT.tickers + 1] = fn
  return ticker(seconds, fn, ...)
end
"""

# On top of GAME's own Fire, RunTimers, FRAMES and ERRORS: everything an add-on can be made to do.
EVERYTHING = r"""
PAYLOAD = PAYLOAD or {} -- event -> function returning what the game sends with it

-- Every event any frame has asked for, in alphabetical order.
function Registered()
  local seen, list = {}, {}
  for _, f in ipairs(FRAMES) do
    for e in pairs(f.__events) do
      if not seen[e] then seen[e] = true; list[#list + 1] = e end
    end
  end
  table.sort(list)
  return list
end

local SETUP = { ADDON_LOADED = true, PLAYER_LOGIN = true, PLAYER_LOGOUT = true,
  PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true }
function EveryEvent()
  for _, e in ipairs(Registered()) do
    if not SETUP[e] then
      if PAYLOAD[e] then Fire(e, PAYLOAD[e]()) else Fire(e) end
    end
  end
end

local function Try(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then ERRORS[#ERRORS + 1] = what .. ": " .. tostring(err) end
end

-- What runs by itself: timers, tickers and OnUpdate.
function Tick(seconds)
  CLOCK = (CLOCK or 1000) + (seconds or 1)
  RunTimers()
  for _, fn in ipairs(COMBAT.tickers) do Try("ticker", fn) end
  for i = 1, #FRAMES do
    local f = FRAMES[i]
    local fn = f.__scripts.OnUpdate
    if fn and f:IsShown() then Try("OnUpdate", fn, f, seconds or 1) end
  end
  RunTimers()
end

-- The mouse over, and on, everything there is.
function EveryClick()
  for i = 1, #FRAMES do
    local f = FRAMES[i]
    for _, script in ipairs({ "OnEnter", "OnClick", "OnLeave" }) do
      local fn = f.__scripts[script]
      if fn then Try(script, fn, f, "LeftButton", false) end
    end
  end
  RunTimers()
end

function Command(text)
  for _, fn in pairs(SlashCmdList) do Try("command " .. text, fn, text) end
end

function EnterCombat(hidden, says)
  Fire("PLAYER_REGEN_DISABLED") -- still allowed to touch secure frames here
  COMBAT.on, COMBAT.hidden, COMBAT.says = true, hidden ~= false, says ~= false
end
function LeaveCombat()
  COMBAT.on, COMBAT.hidden, COMBAT.says = false, false, true
  Fire("PLAYER_REGEN_ENABLED")
end

-- A table as text with its keys in order, to compare saved data before and after. A hidden value stands out.
function Dump(v, indent)
  indent = indent or ""
  if issecretvalue(v) then return "HIDDEN" end
  if type(v) ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = indent .. tostring(k) .. " = " .. Dump(v[k], indent .. "  ") end
  return "{\n" .. table.concat(out, "\n") .. "\n" .. indent .. "}"
end
"""
