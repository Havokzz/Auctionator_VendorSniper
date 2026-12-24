"""Loads the whole add-on with a client whose item cache holds fewer items than a scan loads, scans, and opens the
Gear tab. All the gear must be listed at once, with its name, link and upgrade verdict, though most of its data
has left the cache by then."""
from harness import ADDON_NAME, GAME, Checker, load, new_lua, toc_files

CLIENT = r"""
-- timers with their delays
NOW, TIMERS = 1000, {}
function print() end
function GetTime() return NOW end
C_Timer.After = function(seconds, fn) TIMERS[#TIMERS + 1] = { NOW + seconds, fn } end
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
    local ok, err = pcall(timer[2])
    if not ok then ERRORS[#ERRORS + 1] = "timer: " .. tostring(err) end
  end
  NOW = stop
end

-- the item cache: CAP items, the longest-loaded leave first; asking for one that isn't in it loads it
CACHE, QUEUE, LEFT, ASKED = {}, {}, 0, {}
local function IdOf(item) return tonumber(item) or tonumber(tostring(item):match("item:(%d+)")) end
local function Request(id)
  if ASKED[id] then return end
  ASKED[id] = true
  C_Timer.After(0.2, function()
    ASKED[id] = nil
    if not CACHE[id] then
      CACHE[id], QUEUE[#QUEUE + 1] = true, id
      if #QUEUE > CAP then
        CACHE[table.remove(QUEUE, 1)] = nil
        LEFT = LEFT + 1
      end
    end
    Fire("ITEM_DATA_LOAD_RESULT", id, true)
    Fire("GET_ITEM_INFO_RECEIVED", id, true)
  end)
end
C_Item.RequestLoadItemDataByID = Request
C_Item.GetItemInfoInstant = IdOf
C_Item.GetItemInfo = StrictItemInfo(function(item)
  local id = IdOf(item)
  if not CACHE[id] then
    if id then Request(id) end
    return nil
  end
  if id <= 40 then
    return "Helm" .. id, "|Hitem:" .. id .. "|h[Helm" .. id .. "]|h", 2, 65, 58, "Armor", "Plate", 1, "INVTYPE_HEAD",
      1, 5000, 4, 4
  end
  return "Item" .. id, "|Hitem:" .. id .. "|h[Item" .. id .. "]|h", 1, 20, 0, "Trade Goods", "x", 20, "", 1, 10, 7, 0
end)

-- the auction house: 40 helms first, then everything else
AuctionHouseFrame = { IsShown = function() return true end }
AuctionatorIncrementalScanFrame = false
RESULTS, FULL = {}, false
C_AuctionHouse = setmetatable({
  SendBrowseQuery = function() end, RequestMoreBrowseResults = function() end,
  IsThrottledMessageSystemReady = function() return true end,
  HasFullBrowseResults = function() return FULL end, GetBrowseResults = function() return RESULTS end,
}, { __index = function() return function() end end })
function ScanHouse(others)
  local all = {}
  for id = 1, 40 do all[id] = { itemKey = { itemID = id }, minPrice = 4000, totalQuantity = 1 } end
  for i = 1, others do all[#all + 1] = { itemKey = { itemID = 20000 + i }, minPrice = 9000, totalQuantity = 1 } end
  VS.Scan.Start()
  local page = {}
  for i, result in ipairs(all) do
    RESULTS[i], page[#page + 1] = result, result
    if #page == 500 or i == #all then
      FULL = i == #all
      Fire(i <= 500 and "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", page)
      page = {}
      Advance(1)
    end
  end
  Advance(90)
end
-- how many helms are listed with their own name and link
function Listed()
  local good = 0
  for _, deal in ipairs(VS.gear) do
    if deal.name == "Helm" .. deal.itemID and (deal.link or ""):find("[" .. deal.name .. "]", 1, true) then
      good = good + 1
    end
  end
  return good
end
"""

c = Checker()
for source in ("item level", "Forever Leveling BiS"):
    for cap in (2000, 1200, 600):
        lua = new_lua()
        lua.execute(GAME)
        lua.execute(CLIENT)
        lua.globals().CAP = cap
        if source != "item level":
            lua.execute("ForeverLevelingBiS_API = { version = 2, UPGRADE_GAIN = 1, GetGain = function() return 5 end }")
        for path in toc_files():
            load(lua, path)
        L = lua.eval
        lua.execute(f"""
        rawset(_G, "VendorSniperDB", {{ gearUpgradesOnly = true, gearIncludeCrafts = false }})
        Fire("ADDON_LOADED", "{ADDON_NAME}"); Fire("PLAYER_LOGIN"); Advance(5)
        ScanHouse(1500)
        """)
        case = f"{source}, cache of {cap}"
        c.check(not L("VS.Scan.IsBusy()") and L("VS.Gear.UpgradeSource()") == source,
                f"{case}: the scan is done ({L('LEFT')} items left the cache)")
        lua.execute("VS.Gear.SetWatching(true)")
        c.check(L("Listed()") == 40, f"{case}: opening the tab lists all 40 helms at once ({L('Listed()')})")
        lua.execute("Advance(30)")
        c.check(L("Listed()") == 40, f"{case}: and they stay listed ({L('Listed()')})")
        c.check(L("#ERRORS") == 0, f"{case}: no errors ({L('ERRORS[1]')})")
c.done()
