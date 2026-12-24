"""Runs the real ItemData.lua, Disenchant.lua and Scan.lua with a client whose item cache holds fewer items than a
scan loads. No deal may be lost to that, so changing Min profit after a scan never turns up deals it missed, every
deal gets its name, and items that never load are reported."""
from lupa.lua51 import LuaRuntime

from harness import ADDON, Checker

GAME = r"""
NOW, TIMERS, FRAMES, MESSAGES = 1000, {}, {}, {}
function GetTime() return NOW end
function time() return NOW end
local clock = 0
function debugprofilestop() clock = clock + 0.01; return clock end
C_Timer = { After = function(seconds, fn) TIMERS[#TIMERS + 1] = { NOW + seconds, fn } end }
function Advance(seconds)
  local stop = NOW + seconds
  while true do
    local first
    for i, timer in ipairs(TIMERS) do
      if timer[1] <= stop and (not first or timer[1] < TIMERS[first][1]) then first = i end
    end
    if not first then break end
    local timer = table.remove(TIMERS, first)
    NOW = math.max(NOW, timer[1])
    timer[2]()
  end
  NOW = stop
end
function CreateFrame()
  local frame = { events = {} }
  function frame:SetScript(_, fn) self.script = fn end
  function frame:RegisterEvent(event) self.events[event] = true end
  function frame:UnregisterEvent(event) self.events[event] = nil end
  function frame:IsEventRegistered(event) return self.events[event] == true end
  FRAMES[#FRAMES + 1] = frame
  return frame
end
function FireEvent(event, ...)
  for _, frame in ipairs(FRAMES) do
    if frame.events[event] then frame.script(frame, event, ...) end
  end
end
function hooksecurefunc(t, name, fn)
  local old = t[name]
  t[name] = function(...) old(...); fn(...) end
end
AuctionHouseFrame = { IsShown = function() return true end }
RESULTS, FULL = {}, false
C_AuctionHouse = {
  SendBrowseQuery = function() end, RequestMoreBrowseResults = function() end,
  IsThrottledMessageSystemReady = function() return true end,
  HasFullBrowseResults = function() return FULL end, GetBrowseResults = function() return RESULTS end,
}
Enum = { ItemQuality = { Uncommon = 2, Rare = 3, Epic = 4 }, ItemClass = { Weapon = 2, Armor = 4 } }

-- the item cache: CAP items, the longest-loaded leave first. NEVER[id]: an item the server never sends.
CACHE, QUEUE, LEFT, NEVER = {}, {}, 0, {}
local function IdOf(item) return tonumber(item) or tonumber(tostring(item):match("(%d+)")) end
C_Item = {
  GetItemInfoInstant = IdOf, GetItemIconByID = function() return 1 end,
  GetItemInfo = function(item)
    local id = IdOf(item)
    if not CACHE[id] then return nil end
    if id <= 8 then
      return "Vest" .. id, "[Vest" .. id .. "]", 2, 18, 13, "Armor", "Leather", 1, "INVTYPE_CHEST", 1, 40, 4
    end
    return "Item" .. id, "[Item" .. id .. "]", 1, 20, 0, "Trade Goods", "x", 20, "", 1, 10, 7
  end,
  RequestLoadItemDataByID = function(id)
    C_Timer.After(0.2, function()
      if NEVER[id] then return end
      if not CACHE[id] then
        CACHE[id], QUEUE[#QUEUE + 1] = true, id
        if #QUEUE > CAP then
          CACHE[table.remove(QUEUE, 1)] = nil
          LEFT = LEFT + 1
        end
      end
      FireEvent("ITEM_DATA_LOAD_RESULT", id, true)
    end)
  end,
}

VendorSniperDB = { minItemProfit = 50, dealSort = "profit", dealSource = "disenchant", maxDisenchantRisk = 100 }
VS = { deals = {} }
function VS.GetSetting(key) return VendorSniperDB[key] end
function VS.T(text) return text end
VS.N, VS.P = VS.T, VS.T
local listeners = {}
function VS.On(name, fn) listeners[name] = listeners[name] or {}; table.insert(listeners[name], fn) end
function VS.Fire(name, ...) for _, fn in ipairs(listeners[name] or {}) do fn(...) end end
function VS.Print(text, ...) MESSAGES[#MESSAGES + 1] = select("#", ...) > 0 and text:format(...) or text end
function VS.Debug() end
function VS.SafeRegister(frame, event) frame:RegisterEvent(event) end
VS.AutoSell = { VendorsRefuse = function() return false end }

-- eight green vests first, then the rest of the auction house, and the materials they give last
function ScanHouse(others)
  local all = {}
  local function Add(id, price)
    all[#all + 1] = { itemKey = { itemID = id }, minPrice = price, totalQuantity = 1 }
  end
  for id = 1, 8 do Add(id, 100 + id * 25) end
  for i = 1, others do Add(20000 + i, 5000) end
  for id, price in pairs({ [10940] = 300, [10939] = 600, [10938] = 200, [10978] = 900 }) do Add(id, price) end
  RESULTS, FULL = {}, false
  VS.Scan.Start()
  local page = {}
  for i, result in ipairs(all) do
    RESULTS[i], page[#page + 1] = result, result
    if #page == 500 or i == #all then
      FULL = i == #all
      FireEvent(i <= 500 and "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", page)
      page = {}
      Advance(1)
    end
  end
  Advance(90)
end
function SetMinProfit(copper)
  VendorSniperDB.minItemProfit = copper
  VS.Fire("SETTINGS_CHANGED", "minItemProfit", copper)
  Advance(90)
end
function Unnamed()
  local count = 0
  for _, deal in ipairs(VS.deals) do
    if not deal.link or deal.name ~= "Vest" .. deal.itemID then count = count + 1 end
  end
  return count
end
function Said(text)
  for _, message in ipairs(MESSAGES) do if message:find(text, 1, true) then return true end end
  return false
end
"""
OTHERS = 1500


def client(cap):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(GAME)
    lua.globals().CAP = cap
    load = lua.eval("function(source, name) return assert(loadstring(source, name)) end")
    for name in ("ItemData.lua", "Disenchant.lua", "Scan.lua"):
        with open(ADDON + name, encoding="utf-8") as file:
            load(file.read(), "=" + name)(None, lua.globals().VS)
    return lua


c = Checker()
# room for everything, a few items too many, and far too many
for cap in (OTHERS + 100, OTHERS + 8, OTHERS + 4, OTHERS - 300, 600):
    lua = client(cap)
    L = lua.eval
    lua.execute(f"ScanHouse({OTHERS})")
    c.check(not L("VS.Scan.IsBusy()") and L("#VS.deals") == 8,
            f"cache of {cap}: the scan finds all 8 deals ({L('#VS.deals')}; {L('LEFT')} items left the cache)")
    c.check(L("Unnamed()") == 0, f"cache of {cap}: every deal has its name")
    lua.execute("SetMinProfit(100)")
    c.check(L("#VS.deals") == 8, f"cache of {cap}: a higher Min profit turns up no deals the scan missed")
    lua.execute("SetMinProfit(500)")
    fewer = L("#VS.deals")
    lua.execute("SetMinProfit(50)")
    c.check(0 < fewer < 8 and L("#VS.deals") == 8, f"cache of {cap}: it still filters ({fewer}), and back again")
    c.check(not L("Said('never loaded')"), f"cache of {cap}: nothing is reported as skipped")

lua = client(600)
lua.execute(f"NEVER[3], NEVER[20001] = true, true; ScanHouse({OTHERS})")
c.check(lua.eval("#VS.deals") == 7 and lua.eval("Said('2 items never loaded')"),
        "items the server never sends are skipped, and the chat says how many")
c.done()
