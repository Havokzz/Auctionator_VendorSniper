local _, VS = ...

-- The "Gear" tab: leveling gear on the auction house, or crafted by one of your characters, for little more
-- than a vendor pays for it (Gear.lua), in a required level range, sorted by level. Uses the Vendor Deals scan;
-- the Buy button and key buy from this list while the tab is open (Buy.UseList), skipping crafted rows: a
-- click on one searches its materials in Auctionator instead.

local UI = VS.UI
local Scan, Buy, Gear = VS.Scan, VS.Buy, VS.Gear

local ROW_HEIGHT = 20
local GREY, GREEN, RED, YELLOW, ORANGE = "|cff808080", "|cff40ff40", "|cffff5050", "|cffffd100", "|cffff9933"

-- Columns, anchored from the right edge. sort = the Gear.SORTS key a click on the header sorts by.
local COLUMNS = {
  { key = "vsVendor", header = "Vs vendor", width = 86, right = -8, sort = "over" },
  { key = "sellPrice", header = "Vendor", width = 86, right = -100 },
  { key = "price", header = "Cheapest", width = 86, right = -192, sort = "price" },
  { key = "onSale", header = "On sale", width = 44, right = -284 },
  { key = "slot", header = "Type", width = 130, right = -334, justify = "LEFT" },
  { key = "itemLevel", header = "iLvl", width = 30, right = -470, sort = "itemLevel" },
  { key = "reqLevel", header = "Req", width = 30, right = -506, sort = "reqLevel" },
}
local NAME_RIGHT = -542

local function Money(copper)
  return VS.FormatMoney(copper)
end

-- What it costs compared with selling it to a vendor: green + below vendor price, red - above it.
local function VsVendor(deal)
  local difference = deal.sellPrice - deal.price
  if difference > 0 then
    return GREEN .. "+" .. Money(difference) .. "|r"
  elseif difference < 0 then
    return RED .. "-" .. Money(-difference) .. "|r"
  end
  return GREY .. "0|r"
end

-- The most you'll pay, as shown above the list: "vendor price + 5%", "vendor price + 1s 10c", or both.
local function PayUpToText()
  local flat, percent = VS.GetSetting("gearOverFlat") or 0, VS.GetSetting("gearOverPercent") or 0
  if flat > 0 and percent > 0 then
    return ("vendor price + %s or %d%%"):format(Money(flat), percent)
  elseif flat > 0 then
    return "vendor price + " .. Money(flat)
  elseif percent > 0 then
    return ("vendor price + %d%%"):format(percent)
  end
  return "vendor price"
end

-- Rows -------------------------------------------------------------------------------------------

local hovered -- the row the mouse is on, to redraw its tooltip when its version's stats arrive
local SELECT_FOR_STATS = "Select this item to load its stats."

-- Until a version's stats are in, the auction group's tooltip says "Items in this group may vary in stats and
-- appearance...": that line, near the top, says how to load them instead (else the note goes at the end).
-- Selecting the row searches for that version (the Buy button's search), which brings them.
local function ShowSelectForStats()
  for i = 1, GameTooltip:NumLines() do
    local line = _G["GameTooltipTextLeft" .. i]
    local text = line and line:GetText()
    if text and text:find("may vary in stats", 1, true) then
      line:SetText(SELECT_FOR_STATS)
      line:SetTextColor(0.4, 0.8, 1)
      return
    end
  end
  GameTooltip:AddLine(SELECT_FOR_STATS, 0.4, 0.8, 1, true)
end

local function ShowRowTooltip(row)
  local deal = row.deal
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  local key = deal.itemKey
  -- a random-suffix version ("of the Eagle"): its own link from its listings, with its stats (Gear.lua keeps
  -- them from the background fetch after a scan and from selecting a row). Until then, the auction group's
  -- tooltip, saying to select it.
  local shown, waiting
  if deal.suffix then
    local link = Gear.VersionLinkFor(deal)
    if link then
      shown = pcall(GameTooltip.SetHyperlink, GameTooltip, link)
    end
    if not shown then
      shown = GameTooltip.SetItemKey
        and pcall(GameTooltip.SetItemKey, GameTooltip, key.itemID, key.itemLevel or 0, deal.suffix)
      waiting = true
    end
  end
  if waiting then
    ShowSelectForStats()
  end
  if not shown then
    if deal.link then
      GameTooltip:SetHyperlink(deal.link)
    else
      GameTooltip:SetItemByID(deal.itemID)
    end
  end
  if deal.suffix and deal.via ~= "craft" then
    GameTooltip:AddLine("The cheapest version on sale. Other versions (\"of the ...\") can cost more.", 0.7, 0.7,
      0.7, true)
  end
  GameTooltip:AddLine(" ")
  local craft = deal.craft
  if deal.via == "craft" then
    GameTooltip:AddLine(("Craft it: %s (%s)"):format(craft.crafter, craft.profession), 1, 0.82, 0)
    for _, reagent in ipairs(craft.reagents) do
      local name = C_Item.GetItemInfo(reagent.itemID) or ("item " .. reagent.itemID)
      GameTooltip:AddDoubleLine(("  %dx %s%s"):format(reagent.quantity, name,
        reagent.source == "vendor" and " (vendor)" or ""), Money(reagent.price * reagent.quantity),
        0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
    end
    GameTooltip:AddDoubleLine("Materials", RED .. Money(deal.price) .. "|r", 1, 1, 1)
  else
    GameTooltip:AddDoubleLine("Cheapest on the auction house", RED .. Money(deal.price) .. "|r", 1, 1, 1)
  end
  GameTooltip:AddDoubleLine("A vendor pays back", GREEN .. Money(deal.sellPrice) .. "|r", 1, 1, 1)
  local difference = deal.sellPrice - deal.price
  if difference >= 0 then
    GameTooltip:AddLine(("Wearing it costs nothing: a vendor pays %s more than it costs."):format(Money(difference)),
      0.25, 1, 0.25, true)
  else
    GameTooltip:AddLine(("Wearing it costs %s: what it costs above what a vendor pays back."):format(
      Money(-difference)), 1, 0.82, 0, true)
  end
  if deal.via ~= "craft" then
    GameTooltip:AddDoubleLine("The most the Buy button pays", Money(deal.value), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
    if craft then
      GameTooltip:AddLine(("Crafting it would cost %s in materials (%s, %s)."):format(Money(craft.cost),
        craft.crafter, craft.profession), 0.7, 0.7, 0.7, true)
    end
  end
  if deal.upgrade then
    GameTooltip:AddLine(("Upgrade over what you wear: %s (%s)"):format(deal.upgradeText or "yes",
      Gear.UpgradeSource()), 0.25, 1, 0.25, true)
  elseif deal.upgrade == false then
    GameTooltip:AddLine(("Not an upgrade over what you wear (%s)%s"):format(Gear.UpgradeSource(),
      deal.upgradeText and (": " .. deal.upgradeText) or ""), 1, 0.5, 0.5, true)
  end
  if deal.learn then
    GameTooltip:AddLine("You can't use it yet: " .. deal.learn, 1, 0.6, 0.2, true)
  elseif not deal.usable then
    GameTooltip:AddLine("This character can't use it.", 1, 0.5, 0.5)
  end
  if deal.via == "craft" then
    GameTooltip:AddLine("Click to search the materials in Auctionator's Shopping tab. The Buy button skips"
      .. " crafted gear.", 0.6, 0.8, 1, true)
  else
    GameTooltip:AddLine("Click to buy this one next.", 0.6, 0.8, 1)
  end
  GameTooltip:Show()
end

local function BuildRow(row)
  row.vsBuilt = true
  row:SetHeight(ROW_HEIGHT)
  row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
  row.highlight:SetAllPoints()
  row.highlight:SetColorTexture(1, 1, 1, 0.08)
  row.selected = row:CreateTexture(nil, "BACKGROUND")
  row.selected:SetAllPoints()
  row.selected:SetColorTexture(1, 0.82, 0, 0.18)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW_HEIGHT - 2, ROW_HEIGHT - 2)
  row.icon:SetPoint("LEFT", 4, 0)
  row.name = UI.Text(row, "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.name:SetPoint("RIGHT", row, "RIGHT", NAME_RIGHT, 0)
  for _, column in ipairs(COLUMNS) do
    local text = UI.Text(row, "GameFontHighlightSmall", column.justify or "RIGHT")
    text:SetWidth(column.width)
    text:SetPoint("RIGHT", row, "RIGHT", column.right, 0)
    text:SetWordWrap(false)
    row[column.key] = text
  end
  row:SetScript("OnClick", function(self)
    if self.deal and self.deal.via == "craft" then
      VS.Crafting.SearchReagents(self.deal.craft)
    elseif self.deal then
      Buy.Select(self.deal)
    end
  end)
  row:SetScript("OnEnter", function(self)
    hovered = self
    if self.deal then
      ShowRowTooltip(self)
    end
  end)
  row:SetScript("OnLeave", function(self)
    if hovered == self then
      hovered = nil
    end
    GameTooltip_Hide()
  end)
end

local function UpdateSelection(row)
  local _, target = Buy.GetState()
  row.selected:SetShown(row.deal ~= nil and row.deal == target)
end

local function InitRow(row, deal)
  if not row.vsBuilt then
    BuildRow(row)
  end
  row.deal = deal
  row.icon:SetTexture(deal.icon)
  if deal.keyName and deal.via ~= "craft" then
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[deal.quality or 1]
    row.name:SetText((color and color.hex or "") .. deal.keyName .. "|r")
  else
    row.name:SetText(deal.link or deal.name)
  end
  local level = UnitLevel("player") or 1
  -- a level you haven't reached yet in yellow: for later, or for an alt
  row.reqLevel:SetText(deal.reqLevel > level and (YELLOW .. deal.reqLevel .. "|r") or deal.reqLevel)
  row.itemLevel:SetText(deal.itemLevel > 0 and deal.itemLevel or (GREY .. "-|r"))
  -- orange "(learn)": a skill to train first (the tooltip says where); red: never usable by this class
  if deal.usable then
    row.slot:SetText(deal.slot)
  elseif deal.learn then
    row.slot:SetText(ORANGE .. deal.slot .. " (learn)|r")
  else
    row.slot:SetText(RED .. deal.slot .. "|r")
  end
  row.onSale:SetText(deal.onSale > 0 and deal.onSale or (GREY .. "-|r"))
  row.price:SetText(Money(deal.price) .. (deal.via == "craft" and (GREY .. " (c)|r") or ""))
  row.sellPrice:SetText(GREY .. Money(deal.sellPrice) .. "|r")
  row.vsVendor:SetText(VsVendor(deal))
  UpdateSelection(row)
end

-- Texts ------------------------------------------------------------------------------------------

local function NothingToBuy()
  local state, target = Buy.GetState()
  if state ~= Buy.IDLE or target then
    return false
  end
  for _, deal in ipairs(VS.gearBuyable) do
    if not Buy.IsSkipped(deal.itemID) then
      return false
    end
  end
  return true
end

local function BuyButtonState()
  local state, target, offer = Buy.GetState()
  local name = target and target.name or ""
  if NothingToBuy() then
    if Scan.IsBusy() then
      return "Nothing yet - scanning...", false
    end
    return "Nothing to buy - Scan", true
  end
  if state == Buy.IDLE and not target and not Buy.Best() then
    return "Not enough money for any of it", false
  elseif state == Buy.IDLE then
    return "Start buying", true
  elseif state == Buy.SEARCHING then
    return ("Checking %s..."):format(name), false
  elseif state == Buy.READY and offer and offer.kind == "item" then
    local auction = offer.auctions[1]
    local verb = Buy.UsesBuyTab() and "Open %s in the Buy tab  (%s)" or "Buy %s for %s"
    return verb:format(name, Money(auction.price)), true
  elseif state == Buy.PURCHASING then
    return "Buying...", false
  end
  return "", false
end

-- Crafted gear in a few words, for the status line: how many fit, of those in the level range.
local function CraftsShort()
  local stats = Gear.craftStats
  if not stats then
    return ""
  end
  return ("  |cff808080(crafts: %d of %d fit)|r"):format(stats.listed, stats.inRange)
end

-- Why crafted gear isn't listed, for the Include crafts tooltip and the empty list.
local function CraftsWhy()
  local stats = Gear.craftStats
  if not stats then
    return nil
  end
  local lines = {}
  if stats.inRange == 0 then
    lines[#lines + 1] = "None of your characters' recipes make gear in this level range."
  end
  if stats.tooDear > 0 then
    local closest = stats.closest
    lines[#lines + 1] = ("%d cost more to craft than Pay up to allows. Closest: %s, whose materials cost %s:"
      .. " vendor price + %d%%."):format(stats.tooDear, closest.name or "?", Money(closest.cost),
      math.floor(closest.over * 100 + 0.5))
  end
  if stats.cheaperToBuy > 0 then
    lines[#lines + 1] = ("%d are cheaper to buy (listed as auctions)."):format(stats.cheaperToBuy)
  end
  if stats.unusable > 0 then
    lines[#lines + 1] = ("%d this character can't use."):format(stats.unusable)
  end
  if stats.notUpgrade > 0 then
    lines[#lines + 1] = ("%d aren't upgrades over what you wear."):format(stats.notUpgrade)
  end
  if stats.unpriced > 0 then
    lines[#lines + 1] = ("%d have a material with no price yet."):format(stats.unpriced)
  end
  return lines
end

local function ScanStatusText(count)
  local state, overall = Scan.GetProgress()
  if state ~= Scan.IDLE then
    return ("Scanning %d%% - gear shows up as it's found"):format(overall * 100)
  end
  if VS.dealsScannedAt then
    return ("Last scan %s: %d item%s in your range"):format(UI.TimeAgo(time() - VS.dealsScannedAt), count,
      count == 1 and "" or "s") .. CraftsShort()
  end
  return "No scan yet - it's the same scan as Vendor Deals" .. CraftsShort()
end

-- The tab ----------------------------------------------------------------------------------------

function UI.CreateGearTab(parent)
  local panel = CreateFrame("Frame", "ProfiteerGearTab", parent)
  UI.AnchorInAuctionHouse(panel)

  -- top bar
  local scanButton = UI.Button(panel, "Scan", 130, 24)
  scanButton:SetPoint("TOPLEFT", 58, -4)
  scanButton:SetScript("OnClick", function()
    Scan.Toggle()
  end)
  scanButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(Scan.IsReceiving() and "Stop the scan" or "Scan")
    GameTooltip:AddLine("Scans the whole auction house (no cooldown). The same scan fills Vendor Deals.", 1, 1, 1,
      true)
    GameTooltip:Show()
  end)
  scanButton:SetScript("OnLeave", GameTooltip_Hide)
  -- Suffix filter: only the "of the ..." versions picked (gear without a suffix always shows)
  local suffixDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
  suffixDropdown:SetWidth(160)
  suffixDropdown:SetPoint("TOPRIGHT", -8, -4)
  local function SuffixText()
    local picked = Gear.SuffixFilter()
    if not picked then
      return "Suffix: any"
    end
    local names = {}
    for name in pairs(picked) do
      names[#names + 1] = name
    end
    return #names == 1 and names[1] or ("Suffix: %d picked"):format(#names)
  end
  suffixDropdown:SetupMenu(function(_, root)
    root:CreateButton("Any suffix", function()
      VS.SetSetting("gearSuffixes", nil)
    end)
    if #(Gear.suffixes or {}) == 0 then
      root:CreateTitle("No \"of the ...\" gear in the list yet")
    end
    for _, name in ipairs(Gear.suffixes or {}) do
      root:CreateCheckbox(name, function()
        local picked = Gear.SuffixFilter()
        return picked and picked[name] or false
      end, function()
        local picked = {}
        for other in pairs(Gear.SuffixFilter() or {}) do
          picked[other] = true
        end
        picked[name] = not picked[name] or nil
        VS.SetSetting("gearSuffixes", next(picked) and picked or nil)
      end)
    end
  end)
  suffixDropdown:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine("Suffix")
    GameTooltip:AddLine("Random-suffix gear gets its stats from its \"of the ...\" part: of the Eagle is"
      .. " Stamina and Intellect, of the Bear Stamina and Strength. Pick the ones your class wants; the"
      .. " others are hidden.", 1, 1, 1, true)
    GameTooltip:AddLine("Gear with fixed stats (no suffix) always shows. The menu lists the suffixes on sale in"
      .. " your level range and price.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  suffixDropdown:HookScript("OnLeave", GameTooltip_Hide)
  local function ShowSuffixText()
    local text = SuffixText()
    if suffixDropdown.OverrideText then
      suffixDropdown:OverrideText(text)
    elseif suffixDropdown.SetDefaultText then
      suffixDropdown:SetDefaultText(text)
    end
  end

  local scanStatus = UI.Text(panel, "GameFontNormal")
  scanStatus:SetPoint("LEFT", scanButton, "RIGHT", 10, 0)
  scanStatus:SetPoint("RIGHT", suffixDropdown, "LEFT", -10, 0)

  -- options row: required level range, max over vendor price, only usable gear
  local levelText = UI.Text(panel, "GameFontHighlightSmall")
  levelText:SetPoint("TOPLEFT", 58, -36)
  local levelEdit = UI.ClickToEdit(panel, levelText, {
    font = "GameFontHighlightSmall", hoverFont = "GameFontNormalSmall", side = "LEFT", boxWidth = 60,
    label = "Req. level:",
    current = function()
      local from, to = Gear.LevelRange()
      return from .. "-" .. to
    end,
    save = function(input)
      if input:lower():find("auto") then
        VendorSniperDB.gearLevelFrom, VendorSniperDB.gearLevelTo = nil, nil
        VS.SetSetting("gearLevelFrom", nil)
        return true
      end
      local from, to = input:match("^%s*(%d+)%s*[-%s]%s*(%d+)%s*$")
      from, to = tonumber(from), tonumber(to)
      if not from then
        from = tonumber(input:match("^%s*(%d+)%s*$"))
        to = from
      end
      if not from then
        VS.Print("couldn't read \"%s\" as levels. Examples: 20-30, 25, auto.", input)
        return false
      end
      from, to = math.min(from, to), math.max(from, to)
      VendorSniperDB.gearLevelTo = to
      VS.SetSetting("gearLevelFrom", from)
      return true
    end,
    tooltip = function()
      GameTooltip:AddLine("Required level")
      GameTooltip:AddLine("Click to change it: gear needing a level in this range is listed. Type a range like"
        .. " 20-30 (for an alt, too), or auto for your level -5 to +5.", 1, 1, 1, true)
      GameTooltip:AddLine("Levels you haven't reached yet show in yellow.", 0.8, 0.8, 0.8, true)
    end,
  })

  local overText = UI.Text(panel, "GameFontHighlightSmall")
  overText:SetPoint("LEFT", levelText, "RIGHT", 24, 0)
  local overEdit = UI.ClickToEdit(panel, overText, {
    font = "GameFontHighlightSmall", hoverFont = "GameFontNormalSmall", side = "LEFT", boxWidth = 90,
    label = "Pay up to vendor price +",
    current = function()
      local flat, percent = VS.GetSetting("gearOverFlat") or 0, VS.GetSetting("gearOverPercent") or 0
      local parts = {}
      if flat > 0 then
        parts[#parts + 1] = VS.MoneyInputText(flat)
      end
      if percent > 0 then
        parts[#parts + 1] = percent .. "%"
      end
      return #parts > 0 and table.concat(parts, " ") or "0"
    end,
    save = function(input)
      local text = input:lower()
      local percent = tonumber(text:match("([%d%.]+)%s*%%")) or 0
      local rest = text:gsub("[%d%.]+%s*%%", ""):gsub("or", ""):gsub("%s+", "")
      local flat = 0
      if rest ~= "" then
        flat = VS.ParseMoney(rest)
        if not flat then
          VS.Print("couldn't read \"%s\". Examples: 1s10c, 5%%, 50c 5%%, 0.", input)
          return false
        end
      end
      VendorSniperDB.gearOverPercent = math.max(0, math.floor(percent + 0.5))
      VS.SetSetting("gearOverFlat", math.max(0, flat))
      return true
    end,
    tooltip = function()
      GameTooltip:AddLine("Pay up to")
      GameTooltip:AddLine("The most you'll pay for a piece, compared with what a vendor gives you for it when you"
        .. " sell it after outleveling it. The difference is what wearing it really costs you.", 1, 1, 1, true)
      GameTooltip:AddLine("Example: at vendor price + 5%, a piece a vendor buys for 1g is listed when it costs"
        .. " 1g 5s or less, so wearing it costs you at most 5s.", 0.8, 0.8, 0.8, true)
      GameTooltip:AddLine("Click to change it. Type a percentage (5%), an amount (1s10c), both (50c 5%: whichever"
        .. " allows more), or 0 for only gear at or below vendor price, which costs you nothing.", 0.6, 0.8, 1, true)
    end,
  })

  local usableCheck = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  usableCheck:SetSize(24, 24)
  -- placed from the right edge (below), so the edit boxes on the left never run into them
  local usableLabel = UI.Text(panel, "GameFontHighlightSmall")
  usableCheck:SetPoint("RIGHT", usableLabel, "LEFT", -2, 0)
  usableLabel:SetText("Usable only")
  usableCheck:SetScript("OnClick", function(self)
    VS.SetSetting("gearUsableOnly", self:GetChecked() and true or false)
  end)
  usableCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("Usable only")
    GameTooltip:AddLine("Leaves out armor types and weapons this character's class can never use. Gear you can"
      .. " learn to use now or within 5 levels (a weapon skill, mail or plate at 40, Dual Wield) stays, marked"
      .. " (learn): hover it for where to learn it.", 1, 1, 1, true)
    if not Gear.CanTellUsable() then
      GameTooltip:AddLine("The game doesn't say which this character can use, so nothing is left out.", 1, 0.5, 0.25,
        true)
    end
    GameTooltip:AddLine("Turn it off when shopping for an alt.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end)
  usableCheck:SetScript("OnLeave", GameTooltip_Hide)

  local craftsCheck = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  craftsCheck:SetSize(24, 24)
  local craftsLabel = UI.Text(panel, "GameFontHighlightSmall")
  craftsLabel:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -36)
  craftsCheck:SetPoint("RIGHT", craftsLabel, "LEFT", -2, 0)
  usableLabel:SetPoint("RIGHT", craftsCheck, "LEFT", -14, 0)
  craftsLabel:SetText("Crafts")
  craftsCheck:SetScript("OnClick", function(self)
    VS.SetSetting("gearIncludeCrafts", self:GetChecked() and true or false)
  end)
  craftsCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("Crafts")
    GameTooltip:AddLine("Also lists gear one of your characters can craft, when its materials cost no more than"
      .. " Pay up to, and less than buying one. Marked (c); hover one to see who"
      .. " crafts it and the materials.", 1, 1, 1, true)
    GameTooltip:AddLine("Recipes count once the profession window has been opened on that character.", 0.8, 0.8,
      0.8, true)
    local why = CraftsWhy()
    if why and #why > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(("In this level range: %d listed."):format(Gear.craftStats.listed), 1, 0.82, 0)
      for _, line in ipairs(why) do
        GameTooltip:AddLine(line, 1, 1, 1, true)
      end
    end
    GameTooltip:Show()
  end)
  craftsCheck:SetScript("OnLeave", GameTooltip_Hide)

  local upgradesCheck = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  upgradesCheck:SetSize(24, 24)
  local upgradesLabel = UI.Text(panel, "GameFontHighlightSmall")
  upgradesLabel:SetPoint("RIGHT", usableCheck, "LEFT", -14, 0)
  upgradesCheck:SetPoint("RIGHT", upgradesLabel, "LEFT", -2, 0)
  upgradesLabel:SetText("Upgrades only")
  upgradesCheck:SetScript("OnClick", function(self)
    VS.SetSetting("gearUpgradesOnly", self:GetChecked() and true or false)
  end)
  upgradesCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("Upgrades only")
    local source = Gear.UpgradeSource()
    if source == "Forever Leveling BiS" then
      GameTooltip:AddLine("Only gear Forever Leveling BiS rates better than what you wear, for the spec picked in"
        .. " it (/bis). Hover a row for the gain.", 1, 1, 1, true)
    elseif source == "Polestar" then
      GameTooltip:AddLine("Only gear Polestar rates better than what you wear. Hover a row for the gain. For"
        .. " upgrades scored for your spec, install Forever Leveling BiS.", 1, 1, 1, true)
    else
      GameTooltip:AddLine("Only gear with a higher item level than what you wear in that slot. Item level is a"
        .. " rough guide: install Forever Leveling BiS for real upgrades for your spec.", 1, 1, 1, true)
    end
    GameTooltip:AddLine("Turn it off when shopping for an alt.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end)
  upgradesCheck:SetScript("OnLeave", GameTooltip_Hide)

  -- column headers; the sortable ones are buttons
  local headerName = UI.Text(panel, "GameFontNormalSmall")
  headerName:SetPoint("TOPLEFT", 30, -60)
  headerName:SetText("Item")
  local Refresh -- defined below
  local sortHeaders = {}
  local function UpdateHeaders()
    local key, descending = VS.GetSetting("gearSort") or "reqLevel", VS.GetSetting("gearSortDescending")
    for sortKey, header in pairs(sortHeaders) do
      if sortKey == key then
        header.text:SetText(("|cffffffff%s %s|r"):format(header.label, descending and "v" or "^"))
      else
        header.text:SetText(header.label)
      end
    end
  end
  for _, column in ipairs(COLUMNS) do
    local header = UI.Text(panel, "GameFontNormalSmall", column.justify or "RIGHT")
    header:SetWidth(column.width)
    header:SetPoint("TOPRIGHT", panel, "TOPRIGHT", column.right - 20, -60) -- the scroll bar takes 20 px
    header:SetText(column.header)
    if column.sort then
      local button = CreateFrame("Button", nil, panel)
      button:SetAllPoints(header)
      button.text, button.label = header, column.header
      sortHeaders[column.sort] = button
      button:SetScript("OnClick", function()
        if (VS.GetSetting("gearSort") or "reqLevel") == column.sort then
          VendorSniperDB.gearSortDescending = not VS.GetSetting("gearSortDescending")
        else
          VendorSniperDB.gearSortDescending = false
        end
        VS.SetSetting("gearSort", column.sort)
        UpdateHeaders()
      end)
      button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(("Click to sort by %s; again to reverse."):format(column.header:lower()))
        GameTooltip:AddLine("The Buy button buys in the list's order.", 0.6, 0.8, 1)
        if column.sort == "price" then
          GameTooltip:AddLine("(c) = crafted by one of your characters: what the materials cost.", 1, 1, 1, true)
        elseif column.sort == "over" then
          GameTooltip:AddLine("Vs vendor: green + = a vendor pays more than it costs; red - = what it costs above"
            .. " what a vendor pays back.", 1, 1, 1, true)
        end
        GameTooltip:Show()
      end)
      button:SetScript("OnLeave", GameTooltip_Hide)
    end
  end
  UpdateHeaders()

  -- list
  local listArea = CreateFrame("Frame", nil, panel)
  listArea:SetPoint("TOPLEFT", 0, -76)
  listArea:SetPoint("BOTTOMRIGHT", -20, 88)
  UI.Background(listArea, 0, 0, 0, 0.3)
  local scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
  scrollBox:SetAllPoints(listArea)
  local scrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW_HEIGHT)
  view:SetElementInitializer("Button", InitRow)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
  local emptyText = UI.Text(listArea, "GameFontDisable", "CENTER")
  emptyText:SetPoint("CENTER")
  emptyText:SetWidth(520)
  emptyText:SetWordWrap(true)

  -- bottom bar
  local targetText = UI.Text(panel, "GameFontHighlightSmall")
  targetText:SetPoint("BOTTOMLEFT", 4, 50)
  targetText:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
  local flbNotice = UI.Text(panel, "GameFontNormalSmall")
  flbNotice:SetPoint("BOTTOMLEFT", 4, 70)
  flbNotice:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
  local function NoticeText()
    local by = Gear.UpgradeSource() == "Polestar" and "Polestar" or "item level only"
    return ("|cffff9933Upgrades are judged by %s. For real upgrades for your spec, install Forever Leveling BiS"
      .. " (CurseForge) and pick your spec with /bis.|r"):format(by)
  end
  local buyButton = UI.Button(panel, "", 400, 32)
  buyButton:SetPoint("BOTTOMLEFT", 4, 10)
  buyButton:SetScript("OnClick", function()
    -- a real click: only reads come before Buy.Click, which must make the purchase call first
    if NothingToBuy() then
      Scan.Start()
    else
      Buy.Click()
    end
  end)
  local skipButton = UI.Button(panel, "Skip", 80, 32)
  skipButton:SetPoint("LEFT", buyButton, "RIGHT", 8, 0)
  skipButton:SetScript("OnClick", function()
    Buy.Skip()
  end)
  UI.gearButtons = { buy = buyButton, skip = skipButton } -- for the key bindings (UI/Bindings.lua)
  local sessionText = UI.Text(panel, "GameFontHighlightSmall", "RIGHT")
  sessionText:SetPoint("TOPLEFT", skipButton, "TOPRIGHT", 12, 0)
  sessionText:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -8, 10)
  sessionText:SetJustifyV("MIDDLE")
  sessionText:SetWordWrap(true)

  -- updates
  -- The list is updated in place, not replaced: rows that left are removed, new ones inserted where the sort
  -- puts them, and the rest stay (with fresh texts), so it doesn't jump while a scan adds gear.
  local provider = CreateDataProvider()
  local shown = {} -- deal -> true while it's in the provider
  local rank = {}  -- deal -> its place in VS.gear
  provider:SetSortComparator(function(a, b)
    return (rank[a] or math.huge) < (rank[b] or math.huge)
  end, true)
  scrollBox:SetDataProvider(provider)

  local function RefreshList()
    wipe(rank)
    for i, deal in ipairs(VS.gear) do
      rank[deal] = i
    end
    local gone = {}
    for deal in pairs(shown) do
      if not rank[deal] then
        gone[#gone + 1] = deal
      end
    end
    for _, deal in ipairs(gone) do
      shown[deal] = nil
      provider:Remove(deal)
    end
    local added = {}
    for _, deal in ipairs(VS.gear) do
      if not shown[deal] then
        shown[deal] = true
        added[#added + 1] = deal
      end
    end
    if #added > 0 then
      provider:InsertTable(added)
    end
    -- sorted again only when the order changed
    local inOrder, place = true, 0
    for _, deal in provider:EnumerateEntireRange() do
      place = place + 1
      if rank[deal] ~= place then
        inOrder = false
        break
      end
    end
    if not inOrder then
      provider:Sort()
    end
    scrollBox:ForEachFrame(function(row)
      if row.deal then
        InitRow(row, row.deal)
      end
    end)
  end

  local function RefreshStatus()
    scanStatus:SetText(ScanStatusText(#VS.gear))
    local _, overall = Scan.GetProgress()
    if Scan.IsReceiving() then
      scanButton:SetText(("Stop (%d%%)"):format(overall * 100))
      scanButton:SetEnabled(true)
    elseif Scan.IsBusy() then
      scanButton:SetText(("Scanning %d%%"):format(overall * 100))
      scanButton:SetEnabled(false)
    else
      scanButton:SetText("Scan")
      scanButton:SetEnabled(true)
    end
    local from, to, auto = Gear.LevelRange()
    levelText:SetText(("Req. level: %d-%d%s"):format(from, to, auto and (GREY .. " (auto)|r") or ""))
    levelText:SetShown(not levelEdit.editing)
    overText:SetText("Pay up to: " .. PayUpToText())
    overText:SetShown(not overEdit.editing)
    usableCheck:SetChecked(VS.GetSetting("gearUsableOnly") and true or false)
    flbNotice:SetShown(not Gear.HasFLB())
    if not Gear.HasFLB() then
      flbNotice:SetText(NoticeText())
    end
    craftsCheck:SetChecked(VS.GetSetting("gearIncludeCrafts") and true or false)
    upgradesCheck:SetChecked(VS.GetSetting("gearUpgradesOnly") and true or false)
    ShowSuffixText()
    if #VS.gear > 0 then
      emptyText:Hide()
    else
      if Scan.IsBusy() then
        emptyText:SetText("Scanning - gear shows up here as it's found.")
      elseif Scan.Current() then
        local why = CraftsWhy()
        emptyText:SetText("No gear for that level range at or near vendor price right now. Widen the level range,"
          .. " raise Pay up to, or loosen the filters (Upgrades only, Usable only, Suffix)."
          .. (why and #why > 0 and ("\n\nCrafts: " .. table.concat(why, " ")) or ""))
      else
        -- two lines, so a narrow window doesn't wrap it at an odd place
        emptyText:SetText("Click Scan to find leveling gear selling for about what a vendor pays for it\n(or that"
          .. " you can craft for about that).")
      end
      emptyText:Show()
    end
  end

  local function RefreshBuy()
    local text, enabled = BuyButtonState()
    buyButton:SetText(text)
    buyButton:SetEnabled(enabled)
    local state, target = Buy.GetState()
    skipButton:SetEnabled(target ~= nil and state ~= Buy.PURCHASING)
    if target then
      local name = target.keyName or target.link or target.name or ("item " .. tostring(target.itemID))
      targetText:SetText(("Now: %s - level %d, cheapest %s, vendor price %s (%s)"):format(name,
        target.reqLevel or 0, Money(target.price or 0), Money(target.sellPrice or 0), VsVendor(target)))
    else
      targetText:SetText("")
    end
    scrollBox:ForEachFrame(UpdateSelection)
  end

  local function RefreshSession()
    local session = VS.session
    sessionText:SetText(("Session: %d bought, spent %s"):format(session.purchases, Money(session.spent)))
  end

  function Refresh()
    RefreshList()
    RefreshStatus()
    RefreshBuy()
  end

  -- a version's stats arrived: the row being pointed at shows them at once
  VS.On("GEAR_VERSION_LINK", function(key)
    if hovered and hovered.deal and hovered.deal.key == key and GameTooltip:GetOwner() == hovered then
      ShowRowTooltip(hovered)
    end
  end)
  VS.On("GEAR_CHANGED", function()
    if panel:IsShown() then
      RefreshList()
      RefreshStatus()
    end
  end)
  VS.On("SCAN_CHANGED", function()
    if panel:IsShown() then
      RefreshStatus()
      RefreshBuy()
    end
  end)
  VS.On("SETTINGS_CHANGED", function(key)
    if panel:IsShown() then
      RefreshStatus()
      if key == "gearSort" then
        UpdateHeaders()
      end
    end
  end)
  VS.On("BUY_CHANGED", function()
    if panel:IsShown() then
      RefreshBuy()
    end
  end)
  VS.On("SESSION_CHANGED", RefreshSession)

  local elapsed = 0
  panel:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + delta
    if elapsed >= (Scan.IsBusy() and 0.25 or 1) then
      elapsed = 0
      RefreshStatus()
    end
  end)
  panel:SetScript("OnShow", function()
    Gear.SetWatching(true)
    Buy.UseList(Gear.LIST)
    Buy.SetActive(true)
    RefreshSession()
    Refresh()
  end)
  panel:SetScript("OnHide", function()
    Gear.SetWatching(false)
    Buy.Release(Gear.LIST)
  end)

  panel:Hide()
  return panel
end
