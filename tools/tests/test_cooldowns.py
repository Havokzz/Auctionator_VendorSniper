"""Runs the real Cooldowns.lua: how long until a recipe with a cooldown can be crafted again, from its spell or the
profession window; and what it does while the game hides cooldowns (in combat), when every number it gives is a value
that can't be compared or used in maths."""
from harness import Checker, load, new_lua

lua = new_lua()
lua.execute(r"""
CLOCK, UPTIME = 1000000, 5000
function time() return CLOCK end
function GetTime() return UPTIME end
function Pass(seconds) CLOCK, UPTIME = CLOCK + seconds, UPTIME + seconds end
-- a hidden value: comparing it or doing maths with it is an error, as in the game
local bad = function() error("a secret value was used") end
SECRET = setmetatable({}, { __lt = bad, __le = bad, __add = bad, __sub = bad, __eq = bad })
function issecretvalue(v) return rawequal(v, SECRET) end
HIDDEN = false
C_Secrets = { ShouldCooldownsBeSecret = function() return HIDDEN end }
SPELLS, WINDOW = {}, {}
C_Spell = { GetSpellCooldown = function(id)
  if ALL_SECRET then return { startTime = SECRET, duration = SECRET } end
  local s = SPELLS[id]; return s and { startTime = s[1], duration = s[2] } end }
C_TradeSkillUI = { GetRecipeCooldown = function(id)
  if ALL_SECRET then return SECRET, false, SECRET end
  local w = WINDOW[id]; if w == "error" then error("no window") end
  if w then return w[1], false, w[2] or 0, w[3] or 0 end end }
VS = {}
function Left(id) local at = VS.Cooldowns.ReadyAt(id); return at and VS.Cooldowns.LeftText(at) or "ready" end
""")
load(lua, "Cooldowns.lua")
c = Checker()
L, X = lua.eval, lua.execute

c.check(L("Left(1)") == "ready", "a recipe the game says nothing about: not on cooldown")
X("SPELLS[1] = { 0, 0 }; SPELLS[2] = { UPTIME - 0.5, 1.5 }")
c.check(L("Left(1)") == "ready" and L("Left(2)") == "ready", "ready, or only the global cooldown: not on cooldown")
X("SPELLS[3] = { UPTIME - 3600, 48 * 3600 }")
c.check(L("Left(3)") == "1d 23h", "48 hours, an hour ago: 1d 23h left")
X("Pass(42 * 3600)")
c.check(L("Left(3)") == "5h 0m", "42 hours later: 5h 0m")
X("Pass(4.25 * 3600)")
c.check(L("Left(3)") == "45m", "then 45m")
X("SPELLS[3] = { 0, 0 }")
c.check(L("Left(3)") == "ready", "and ready once the game says so")

X("SPELLS[4] = { UPTIME - 7200 + 2 ^ 32 / 1000, 24 * 3600 }")
c.check(L("Left(4)") == "22h 0m", "a start from before the computer was restarted, which comes back far too high")

X("WINDOW[5] = { 7200 }; WINDOW[6] = { 7200, 1, 2 }; WINDOW[7] = 'error'")
c.check(L("Left(5)") == "2h 0m", "only the profession window knows it: its time")
c.check(L("Left(6)") == "ready", "a charge left: it can be crafted")
c.check(L("Left(7)") == "ready", "an error in there is no error here")

X("SPELLS[8] = { UPTIME, 10 * 3600 }; FIRST = Left(8); HIDDEN, ALL_SECRET = true, true; Pass(3600)")
c.check(L("FIRST") == "10h 0m" and L("Left(8)") == "9h 0m", "hidden in combat: the last known time goes on counting down")
c.check(L("Left(9)") == "ready", "one never seen before: nothing to say")
X("HIDDEN = false")
c.check(L("Left(8)") == "9h 0m", "hidden without the game announcing it: the same, and no error")
X("Pass(10 * 3600)")
c.check(L("Left(8)") == "ready", "its time is over while hidden: ready")
c.check(L("VS.Cooldowns.LeftText(CLOCK + 20)") == "<1m", "the last minute: <1m")
c.done()
