"""Runs the real Prices.lua and checks when it announces new Auctionator prices (PRICES_UPDATED), which the Crafting
tab, the Professions window and other views refresh on: after Auctionator's scans, and after your own searches or
posted auctions (Auctionator's Selling tab saves prices then without announcing them), but not for Profiteer's
own searches (scans, sniping, buying), and once for a burst."""
from harness import Checker, load, new_lua

lua = new_lua()
lua.execute(r"""
TIMERS = {}
C_Timer = { After = function(seconds, fn) TIMERS[#TIMERS + 1] = { seconds, fn } end }
function RunTimers() local t = TIMERS; TIMERS = {}; for _, x in ipairs(t) do x[2]() end end
FRAMES = {}
function CreateFrame()
  local f = { events = {}, scripts = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(n, fn) self.scripts[n] = fn end
  FRAMES[#FRAMES + 1] = f
  return f
end
function Fire(event) for _, f in ipairs(FRAMES) do if f.events[event] and f.scripts.OnEvent then
  f.scripts.OnEvent(f, event) end end end
FIRED, LISTENERS = 0, {}
VS = { callerID = "Profiteer" }
function VS.On(n, fn) LISTENERS[n] = fn end
function VS.Fire(n) if n == "PRICES_UPDATED" then FIRED = FIRED + 1 end end
function VS.SafeRegister(f, e) f:RegisterEvent(e) end
SCANNING, SNIPING, BUYSTATE = false, false, "idle"
VS.Scan = { IsBusy = function() return SCANNING end }
VS.Shop = { IsSniping = function() return SNIPING end }
VS.Buy = { GetState = function() return BUYSTATE end }
FETCHING = false
VS.Gear = { IsFetchingVersion = function() return FETCHING end }
DBCALLBACK = nil
Auctionator = { API = { v1 = { RegisterForDBUpdate = function(_, fn) DBCALLBACK = fn end } } }
""")
load(lua, "Prices.lua")
c = Checker()
L, X = lua.eval, lua.execute

X("Fire('COMMODITY_SEARCH_RESULTS_UPDATED')")
c.check(L("FIRED") == 0 and L("#TIMERS") == 1 and L("TIMERS[1][1]") >= 1,
        "a search (Selling tab): waits a moment for Auctionator to save its price")
X("RunTimers()")
c.check(L("FIRED") == 1, "then announces new prices once")

X("FIRED = 0; Fire('ITEM_SEARCH_RESULTS_UPDATED'); Fire('ITEM_SEARCH_RESULTS_UPDATED'); Fire('COMMODITY_SEARCH_RESULTS_UPDATED')")
c.check(L("#TIMERS") == 1, "a burst of results: one wait")
X("RunTimers()")
c.check(L("FIRED") == 1, "and one announcement")

X("FIRED = 0; Fire('AUCTION_HOUSE_AUCTION_CREATED'); RunTimers()")
c.check(L("FIRED") == 1, "an auction posted: announced (Auctionator may save your price)")

for flag, what in (("SCANNING = true", "a Profiteer scan"), ("SNIPING = true", "Mat Sniper sniping"),
                   ("BUYSTATE = 'searching'", "a buy searching")):
    X(f"FIRED = 0; SCANNING, SNIPING, BUYSTATE = false, false, 'idle'; {flag}")
    X("Fire('COMMODITY_SEARCH_RESULTS_UPDATED'); Fire('ITEM_SEARCH_RESULTS_UPDATED'); RunTimers()")
    c.check(L("FIRED") == 0, f"{what}: its own search results don't announce")
X("FIRED = 0; SCANNING, SNIPING, BUYSTATE, FETCHING = false, false, 'idle', true")
X("Fire('ITEM_SEARCH_RESULTS_UPDATED'); RunTimers()")
c.check(L("FIRED") == 0, "the Gear tab fetching a version's stats: its search results don't announce")
X("FETCHING = false")
X("FIRED = 0; Fire('AUCTION_HOUSE_AUCTION_CREATED'); RunTimers()")
c.check(L("FIRED") == 1, "but an auction posted meanwhile still does")
X("FIRED = 0; SCANNING, SNIPING, BUYSTATE = false, false, 'ready'; Fire('COMMODITY_SEARCH_RESULTS_UPDATED'); RunTimers()")
c.check(L("FIRED") == 1, "a deal waiting for your click (Buy ready) doesn't hold it back")

X("FIRED = 0; LISTENERS.LOADED(); DBCALLBACK()")
c.check(L("FIRED") == 1, "Auctionator's own scan callback still announces")
c.done()
