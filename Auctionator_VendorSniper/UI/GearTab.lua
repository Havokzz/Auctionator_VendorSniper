local _, VS = ...

-- The "Gear" tab: leveling gear on the auction house for little more than a vendor pays for it (Gear.lua),
-- in a required level range, sorted by level. Uses the Vendor Deals scan; the Buy button and key buy from
-- this list while the tab is open (Buy.UseList).

local UI = VS.UI
local Scan, Buy, Gear = VS.Scan, VS.Buy, VS.Gear

local ROW_HEIGHT = 20
local GREY, GREEN, RED, YELLOW = "|cff808080", "|cff40ff40", "|cffff5050", "|cffffd100"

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

local function OverText()
  local flat, percent = VS.GetSetting("gearOverFlat") or 0, VS.GetSetting("gearOverPercent") or 0
  if flat > 0 and percent > 0 then
    return ("%s or %d%%"):format(Money(flat), percent)
  elseif flat > 0 then
    return Money(flat)
  elseif percent > 0 then
    return percent .. "%"
  end
  return "0"
end

-- Rows -------------------------------------------------------------------------------------------

local function ShowRowTooltip(row)
  local deal = row.deal
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if deal.link then
    GameTooltip:SetHyperlink(deal.link)
  else
    GameTooltip:SetItemByID(deal.itemID)
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine("Cheapest on the auction house", RED .. Money(deal.price) .. "|r", 1, 1, 1)
  GameTooltip:AddDoubleLine("A vendor pays back", GREEN .. Money(deal.sellPrice) .. "|r", 1, 1, 1)
  local difference = deal.sellPrice - deal.price
  if difference >= 0 then
    GameTooltip:AddLine(("Wearing it costs nothing: a vendor pays %s more than it costs."):format(Money(difference)),
      0.25, 1, 0.25, true)
  else
    GameTooltip:AddLine(("Wearing it costs %s: what it costs above what a vendor pays back."):format(
      Money(-difference)), 1, 0.82, 0, true)
  end
  GameTooltip:AddDoubleLine("The most the Buy button pays", Money(deal.value), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
  if not deal.usable then
    GameTooltip:AddLine("This character can't use it (yet).", 1, 0.5, 0.5)
  end
  GameTooltip:AddLine("Click to buy this one next.", 0.6, 0.8, 1)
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
    if self.deal then
      Buy.Select(self.deal)
    end
  end)
  row:SetScript("OnEnter", function(self)
    if self.deal then
      ShowRowTooltip(self)
    end
  end)
  row:SetScript("OnLeave", GameTooltip_Hide)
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
  row.name:SetText(deal.link or deal.name)
  local level = UnitLevel("player") or 1
  -- a level you haven't reached yet in yellow: for later, or for an alt
  row.reqLevel:SetText(deal.reqLevel > level and (YELLOW .. deal.reqLevel .. "|r") or deal.reqLevel)
  row.itemLevel:SetText(deal.itemLevel > 0 and deal.itemLevel or (GREY .. "-|r"))
  row.slot:SetText(deal.usable and deal.slot or (RED .. deal.slot .. "|r"))
  row.onSale:SetText(deal.onSale)
  row.price:SetText(Money(deal.price))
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
  for _, deal in ipairs(VS.gear) do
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

local function ScanStatusText(count)
  local state, overall = Scan.GetProgress()
  if state ~= Scan.IDLE then
    return ("Scanning %d%% - gear shows up as it's found"):format(overall * 100)
  end
  if VS.dealsScannedAt then
    return ("Last scan %s: %d item%s in your range"):format(UI.TimeAgo(time() - VS.dealsScannedAt), count,
      count == 1 and "" or "s")
  end
  return "No scan yet - it's the same scan as Vendor Deals"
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
  local scanStatus = UI.Text(panel, "GameFontNormal")
  scanStatus:SetPoint("LEFT", scanButton, "RIGHT", 10, 0)
  scanStatus:SetPoint("RIGHT", panel, "RIGHT", -8, 0)

  -- options row: required level range, max over vendor price, only usable gear
  local levelText = UI.Text(panel, "GameFontHighlightSmall")
  levelText:SetPoint("TOPLEFT", 58, -36)
  local levelEdit = UI.ClickToEdit(panel, levelText, {
    font = "GameFontHighlightSmall", hoverFont = "GameFontNormalSmall", side = "LEFT", boxWidth = 60,
    label = "Req. level (e.g. 20-30, auto):",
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
    label = "Max over vendor (e.g. 1s10c, 5%):",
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
      GameTooltip:AddLine("Max over vendor price")
      GameTooltip:AddLine("Click to change it: how much more than a vendor pays for it you'll spend on gear to"
        .. " wear. A fixed amount (1s10c), a percentage of the vendor price (5%), or both (whichever allows more).",
        1, 1, 1, true)
      GameTooltip:AddLine("0 lists only gear at or below vendor price: wearing it then costs nothing, since a"
        .. " vendor buys it back for at least what you paid.", 0.8, 0.8, 0.8, true)
    end,
  })

  local usableCheck = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  usableCheck:SetSize(24, 24)
  usableCheck:SetPoint("LEFT", overText, "RIGHT", 20, 0)
  local usableLabel = UI.Text(panel, "GameFontHighlightSmall")
  usableLabel:SetPoint("LEFT", usableCheck, "RIGHT", 2, 0)
  usableLabel:SetText("Only gear I can use")
  usableCheck:SetScript("OnClick", function(self)
    VS.SetSetting("gearUsableOnly", self:GetChecked() and true or false)
  end)
  usableCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("Only gear I can use")
    GameTooltip:AddLine("Leaves out armor types and weapons this character can't use (yet): plate before you"
      .. " learn it, weapon skills you don't have, off-hand weapons without Dual Wield.", 1, 1, 1, true)
    if not Gear.CanTellUsable() then
      GameTooltip:AddLine("The game doesn't say which this character can use, so nothing is left out.", 1, 0.5, 0.25,
        true)
    end
    GameTooltip:AddLine("Turn it off when shopping for an alt.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end)
  usableCheck:SetScript("OnLeave", GameTooltip_Hide)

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
        if column.sort == "over" then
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
  listArea:SetPoint("BOTTOMRIGHT", -20, 74)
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
  local function RefreshList()
    local copy = {}
    for i, deal in ipairs(VS.gear) do
      copy[i] = deal
    end
    scrollBox:SetDataProvider(CreateDataProvider(copy), ScrollBoxConstants.RetainScrollPosition)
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
    overText:SetText("Max over vendor: " .. OverText())
    overText:SetShown(not overEdit.editing)
    usableCheck:SetChecked(VS.GetSetting("gearUsableOnly") and true or false)
    if #VS.gear > 0 then
      emptyText:Hide()
    else
      if Scan.IsBusy() then
        emptyText:SetText("Scanning - gear shows up here as it's found.")
      elseif Scan.Current() then
        emptyText:SetText("No gear for that level range at or near vendor price right now. Widen the level range,"
          .. " or raise Max over vendor.")
      else
        emptyText:SetText("Click Scan to find leveling gear selling for about what a vendor pays for it.")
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
      targetText:SetText(("Now: %s - level %d, cheapest %s, vendor price %s (%s)"):format(target.link or target.name,
        target.reqLevel or 0, Money(target.price), Money(target.sellPrice), VsVendor(target)))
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
