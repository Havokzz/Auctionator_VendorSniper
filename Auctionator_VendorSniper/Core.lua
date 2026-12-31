local addonName, VS = ...

-- Shared namespace, saved settings, a tiny internal event bus, money helpers and the slash command.

VS.name = addonName
VS.callerID = addonName -- identifies us to Auctionator's API

local DEFAULTS = {
  minItemProfit = 1, -- copper each item must earn at least (vendor price minus what we pay)
  maxSpend = 0,      -- copper per session, 0 = no limit
  autoScan = false,  -- Vendor Deals scans again on its own while the tab is open (UI/DealsTab.lua)
  autoScanSeconds = 60, -- seconds from the end of one scan to the next automatic one (at least 30)
  sellToVendor = false, -- mark purchases and sell them at the next merchant
  dealSource = "vendor",     -- what a deal is worth: "vendor" price, "disenchant" value or "both" (VS.DEAL_SOURCES)
  maxDisenchantRisk = 100,   -- percent: disenchant deals more likely to lose money aren't bought (100 = no limit)
  dealSort = "profit",       -- the Vendor Deals list's order, picked in its Sort dropdown (Scan.SORTS)
  altClickDisenchant = true, -- Alt+click a bag item to disenchant it
  sellJunk = false,          -- sell grey items at every merchant
  merchantBulkBuy = true,    -- right-click a stackable merchant item to buy any amount
  vendorBagIcons = true,     -- a coin on bag items better sold to a vendor than listed on the auction house
  vendorBagMargin = 15,      -- percent: the coin shows unless the auction house pays this much more (after its cut)
  itemCounts = true,         -- item tooltips show how many each of your characters has
  disenchantTooltip = true,  -- gear tooltips show the disenchant value and materials
  disenchantColor = true,    -- each line of it green when it pays more than selling, white about even, red less
  merchantPriceTooltip = true, -- tooltips show what a merchant charges, and whether the auction house is cheaper
  professionProfits = true,  -- profit or loss next to each recipe in the profession window
  recipeTooltips = true,     -- trainer and recipe item tooltips show a recipe's profit before it's learned
  sellRateTooltip = true,    -- item tooltips show how much of what you put up for auction sold
  profitsDays = 30,          -- the days the Profits window shows, picked on the window
  gearOverFlat = 0,          -- Gear tab: copper an item may cost above its vendor price
  gearOverPercent = 0,       -- Gear tab: or this percent of its vendor price, whichever allows more
  gearUsableOnly = true,     -- Gear tab: leave out gear this character can't use
  gearIncludeCrafts = true,  -- Gear tab: also gear your characters can craft for no more than the allowance
  gearUpgradesOnly = true,   -- Gear tab: only gear better than what this character wears (Gear.Upgrade)
  gearSort = "reqLevel",     -- Gear tab: the list's order (Gear.SORTS), also the order the Buy button buys in
  gearSortDescending = false,
  craftSort = "profit",      -- Crafting tab: the list's order (Crafting.SORTS), picked in its column headers
  craftSortDescending = true,
  shopSound = true,          -- Mat Sniper: a sound when it finds something under your price
  craftGroup = false,        -- Crafting tab: the list under a heading per profession
}

-- The Vendor Deals tab's "Deals" dropdown, also in the options: what an auction is compared with.
VS.DEAL_SOURCES = {
  { key = "vendor", text = "Vendor only",
    tooltip = "Auctions cheaper than a vendor pays for the item. Disenchant values aren't used." },
  { key = "disenchant", text = "Disenchant only",
    tooltip = "Gear priced against what disenchanting it is worth (after the 5% auction house cut), even when a"
      .. " vendor would pay more. Min profit and Max risk apply; a deal over Max risk is dropped, never listed at"
      .. " its vendor price." },
  { key = "both", text = "Both",
    tooltip = "Whichever is worth more: the vendor price or the disenchant value. A disenchant deal over Max risk"
      .. " counts at its vendor price instead." },
}

VS.session = { spent = 0, vendorValue = 0, purchases = 0 }

-- Output -----------------------------------------------------------------------------------------

function VS.Print(text, ...)
  if select("#", ...) > 0 then
    text = text:format(...)
  end
  print("|cff33ff99Profiteer|r: " .. text)
end

-- Step-by-step trace, on with /vsnipe debug.
function VS.Debug(text, ...)
  if VendorSniperDB and VendorSniperDB.debug then
    if select("#", ...) > 0 then
      text = text:format(...)
    end
    print("|cff888888Profiteer debug:|r " .. text)
  end
end

-- Internal events --------------------------------------------------------------------------------

local listeners = {}

function VS.On(name, fn)
  listeners[name] = listeners[name] or {}
  table.insert(listeners[name], fn)
end

function VS.Fire(name, ...)
  for _, fn in ipairs(listeners[name] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok then
      geterrorhandler()(err)
    end
  end
end

-- Registers a game event without erroring when the client doesn't know it (event names differ
-- slightly between game versions). Returns true if registered.
-- True when the item in this bag slot belongs to one of the player's equipment sets (the game's Equipment
-- Manager): never marked to vendor or disenchant, nor sold, so useful gear isn't lost by mistake.
function VS.InEquipmentSet(bag, slot)
  local get = C_Container and C_Container.GetContainerItemEquipmentSetInfo
  if not get then
    return false
  end
  local ok, inSet = pcall(get, bag, slot)
  return ok and inSet == true
end

function VS.SafeRegister(frame, event)
  return (pcall(frame.RegisterEvent, frame, event))
end

-- Money ------------------------------------------------------------------------------------------

function VS.FormatMoney(copper)
  copper = math.floor((copper or 0) + 0.5)
  local negative = copper < 0
  copper = math.abs(copper)
  local text
  if GetMoneyString then
    text = GetMoneyString(copper, true)
  else
    text = GetCoinTextureString(copper)
  end
  return negative and ("-" .. text) or text
end

-- Copper as text that ParseMoney reads back, e.g. "1g20s5c", "50c", "0c".
function VS.MoneyInputText(copper)
  copper = math.max(0, math.floor((copper or 0) + 0.5))
  local gold, silver, rest = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
  local text = (gold > 0 and (gold .. "g") or "") .. (silver > 0 and (silver .. "s") or "")
    .. (rest > 0 and (rest .. "c") or "")
  return text ~= "" and text or "0c"
end

-- Accepts "1g20s5c", "50s", "3g", or a plain number (copper). Returns copper or nil.
function VS.ParseMoney(text)
  if not text then
    return nil
  end
  -- accepts "50c", "50 copper", "1s50c", "1.5s", "2g 30s", or plain copper ("50")
  text = text:lower():gsub("%s+", ""):gsub("gold", "g"):gsub("silver", "s"):gsub("copper", "c")
  if text == "" then
    return nil
  end
  if text:match("^%d+$") then
    return tonumber(text)
  end
  local total, matched = 0, false
  for amount, unit in text:gmatch("([%d%.]+)([gsc])") do
    amount = tonumber(amount)
    if not amount then
      return nil
    end
    matched = true
    if unit == "g" then
      total = total + amount * 10000
    elseif unit == "s" then
      total = total + amount * 100
    else
      total = total + amount
    end
  end
  -- reject leftovers like "5x"
  if not matched or text:gsub("[%d%.]+[gsc]", "") ~= "" then
    return nil
  end
  return math.floor(total + 0.5)
end

-- Auctionator ------------------------------------------------------------------------------------

function VS.HasAuctionator()
  return Auctionator ~= nil and Auctionator.API ~= nil and Auctionator.API.v1 ~= nil
end

-- Settings & slash command -----------------------------------------------------------------------

function VS.GetSetting(key)
  if not VendorSniperDB then
    -- saved settings load after the files run, but the options' dropdown asks for its value while being created
    return DEFAULTS[key]
  end
  return VendorSniperDB[key]
end

function VS.SetSetting(key, value)
  VendorSniperDB[key] = value
  VS.Fire("SETTINGS_CHANGED", key, value)
end

local function PrintHelp()
  VS.Print("commands (all settings are also in Options > AddOns, or /vsnipe options):")
  print("  /vsnipe options             - open this addon's options")
  print(("  /vsnipe minprofit <amount>  - least profit per item, e.g. 5s or 1g (now %s)")
    :format(VS.FormatMoney(VS.GetSetting("minItemProfit"))))
  local maxSpend = VS.GetSetting("maxSpend")
  print(("  /vsnipe maxspend <amount>   - stop buying after spending this much per session, 0 = off (now %s)")
    :format(maxSpend > 0 and VS.FormatMoney(maxSpend) or "off"))
  local maxRisk = VS.GetSetting("maxDisenchantRisk")
  print(("  /vsnipe maxrisk <percent>   - skip disenchant deals more likely than this to lose money,"
    .. " 100 = off (now %s)")
    :format(maxRisk < 100 and (maxRisk .. "%") or "off"))
  print(("  /vsnipe deals <vendor|disenchant|both> - what Vendor Deals compares auctions with (now %s)")
    :format(VS.GetSetting("dealSource")))
  print("  /vsnipe scan                - scan the auction house (it must be open)")
  print(("  /vsnipe autoscan <on|off|seconds> - Vendor Deals scans again on its own (now %s, every %ds)")
    :format(VS.GetSetting("autoScan") and "on" or "off", VS.GetSetting("autoScanSeconds")))
  print("  /vsnipe stop                - stop the scan; the deals found so far stay")
  print("  /vsnipe profits             - open the Profits window: what your purchases earned, by day")
  print("  /vsnipe profile [name]      - switch this character's Mat Sniper profile, or list them")
  print("  /vsnipe session             - what you bought this session")
  print("  /vsnipe clearsell           - forget which bought items are waiting to be sold to a vendor")
  print("  /vsnipe forgetprofessions   - forget this character's saved professions and recipes (open them again"
    .. " to relearn)")
  print(("  /vsnipe altde               - Alt+click a bag item to disenchant it, on or off (now %s)")
    :format(VS.GetSetting("altClickDisenchant") and "on" or "off"))
  print("  /vsnipe debug               - turn the step-by-step trace in chat on or off")
  print("  Key bindings for Buy, Skip and Scan/Stop: Options > Keybindings > Profiteer.")
end

SLASH_VENDORSNIPER1 = "/vsnipe"
SLASH_VENDORSNIPER2 = "/vendorsniper"
SlashCmdList.VENDORSNIPER = function(input)
  local command, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  command = command:lower()
  if command == "minprofit" or command == "min" or command == "profit" then
    local value = VS.ParseMoney(rest)
    if not value then
      VS.Print("couldn't read \"%s\" as an amount. Examples: /vsnipe minprofit 50c, /vsnipe minprofit 1s50c,"
        .. " /vsnipe minprofit 2g", rest)
      return
    end
    VS.SetSetting("minItemProfit", math.max(1, value))
    VS.Print("minimum profit per item: %s", VS.FormatMoney(math.max(1, value)))
  elseif command == "maxspend" then
    local value = VS.ParseMoney(rest)
    if not value then
      VS.Print("usage: /vsnipe maxspend 100g  (0 turns it off)")
      return
    end
    VS.SetSetting("maxSpend", value)
    VS.Print("max spend per session: %s", value > 0 and VS.FormatMoney(value) or "off")
  elseif command == "maxrisk" or command == "risk" then
    local value = tonumber((rest:gsub("%%", "")))
    if not value then
      VS.Print("usage: /vsnipe maxrisk 50  (a percentage; 100 turns it off)")
      return
    end
    value = math.max(0, math.min(100, math.floor(value + 0.5)))
    VS.SetSetting("maxDisenchantRisk", value)
    VS.Print("max disenchant risk: %s", value < 100 and (value .. "% chance of a loss per item") or "off")
  elseif command == "autoscan" or command == "auto" then
    local word = rest:lower()
    local seconds = tonumber((word:gsub("s$", "")))
    if word == "on" or word == "off" then
      VS.SetSetting("autoScan", word == "on")
    elseif seconds then
      VS.SetSetting("autoScanSeconds", math.max(30, math.floor(seconds + 0.5)))
    else
      VS.Print("usage: /vsnipe autoscan on, off, or the seconds between scans (30 or more), e.g. /vsnipe autoscan 90")
      return
    end
    VS.Print(VS.GetSetting("autoScan") and "auto-scan: on, %ds after each scan finishes."
      or "auto-scan: off (when on: %ds after each scan finishes).", VS.GetSetting("autoScanSeconds"))
  elseif command == "deals" then
    local wanted = rest:lower()
    for _, source in ipairs(VS.DEAL_SOURCES) do
      if wanted == source.key or wanted == source.text:lower() then
        VS.SetSetting("dealSource", source.key)
        VS.Print("Vendor Deals: %s.", source.text:lower())
        return
      end
    end
    VS.Print("usage: /vsnipe deals vendor, disenchant or both (now %s)", VS.GetSetting("dealSource"))
  elseif command == "debug" then
    VendorSniperDB.debug = not VendorSniperDB.debug
    VS.Print("debug trace %s.", VendorSniperDB.debug and "on" or "off")
  elseif command == "scan" then
    VS.Scan.Start()
  elseif command == "stop" then
    if not VS.Scan.Stop() then
      VS.Print(VS.Scan.IsBusy() and "the scan is almost done and can't be stopped now." or "no scan is running.")
    end
  elseif command == "options" or command == "config" or command == "settings" then
    VS.OpenOptions()
  elseif command == "altde" then
    VS.SetSetting("altClickDisenchant", not VS.GetSetting("altClickDisenchant"))
    VS.Print("Alt+click to disenchant %s.", VS.GetSetting("altClickDisenchant") and "on" or "off")
  elseif command == "clearsell" then
    local count = VS.AutoSell.ClearMarks()
    VS.Print("forgot the vendor marks of %d item%s.", count, count == 1 and "" or "s")
  elseif command == "forgetprofessions" or command == "resetprofessions" then
    local count = VS.Recipes.ForgetProfessions()
    VS.Print("forgot this character's %d saved profession%s and their recipes. Open each profession you have"
      .. " to show it in the Crafting tab again.", count, count == 1 and "" or "s")
  elseif command == "profits" then
    VS.UI.ToggleProfits()
  elseif command == "profile" or command == "profiles" then
    VS.Shop.ProfileCommand(rest)
  elseif command == "shoplog" then
    VS.Shop.SetLog(rest:lower())
  elseif command == "diplomat" then
    VS.Darkmoon.ReportBonus() -- what the reputation bonus detection finds (hidden)
  elseif command == "darkmoontest" then
    VS.Darkmoon.SelfTest() -- the planner's test cases (hidden: for checking the add-on)
  elseif command == "faire" then
    VS.Darkmoon.ReportFaire()
  elseif command == "gear" then
    VS.Gear.Report(rest) -- why gear is or isn't in the Gear tab, e.g. "plate" (hidden: for checking)
  elseif command == "session" then
    local s = VS.session
    VS.Print("%d purchases, spent %s, worth %s, profit %s", s.purchases, VS.FormatMoney(s.spent),
      VS.FormatMoney(s.vendorValue), VS.FormatMoney(s.vendorValue - s.spent))
  else
    PrintHelp()
  end
end

-- Startup ----------------------------------------------------------------------------------------

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
  if name ~= addonName then
    return
  end
  self:UnregisterEvent("ADDON_LOADED")
  VendorSniperDB = VendorSniperDB or {}
  if VendorSniperDB.dealSource == nil and VendorSniperDB.includeDisenchant ~= nil then
    -- the "Include disenchant value" checkbox became the deal source dropdown
    VendorSniperDB.dealSource = VendorSniperDB.includeDisenchant and "both" or "vendor"
  end
  VendorSniperDB.includeDisenchant = nil
  for key, value in pairs(DEFAULTS) do
    if VendorSniperDB[key] == nil then
      VendorSniperDB[key] = value
    end
  end
  VendorSniperDB.minProfit, VendorSniperDB.lastOwnScan = nil, nil -- replaced in 0.2.0
  VendorSniperDB.auctionPrices = nil -- briefly saved by 0.4.0, Auctionator has them
  -- vendorPrices was also 0.4.0's (one price per item); since 2.2.0 it's each character's merchant prices
  -- (Prices.lua), so only 0.4.0's entries go
  for itemID, prices in pairs(VendorSniperDB.vendorPrices or {}) do
    if type(prices) ~= "table" then
      VendorSniperDB.vendorPrices[itemID] = nil
    end
  end
  VendorSniperDB.log = nil -- a troubleshooting log saved by test builds before 1.0.2
  VendorSniperDB.lastScanCount = nil -- items in the last scan, replaced by lastScanResults after 1.0.2
  if not VS.HasAuctionator() then
    VS.Print("Auctionator's API was not found - prices and shared scans won't work.")
  end
  VS.Fire("LOADED")
end)
