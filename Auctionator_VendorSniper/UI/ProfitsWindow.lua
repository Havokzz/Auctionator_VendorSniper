local _, VS = ...

-- The Profits window: what the Buy button's purchases earned, by day and by method, with a graph of daily
-- profit (bars) and the running total (line). It needs no auction house, so it's a window of its own: the
-- Profits button on our auction house tabs, /vsnipe profits, a key binding and the add-on menu by the
-- minimap open it. Two views (VendorSniperDB setting profitsView): "deals" (Vendor Deals: vendor flips and
-- disenchants, with the latest purchases) and "sniper" (Mat Sniper's snipes, with the profit per item).

local UI = VS.UI

local WIDTH, HEIGHT = 680, 560
local CHART_HEIGHT = 190
local CHART_MARGIN = 58 -- left and right of the chart, for the axis labels
local PERIODS = { 7, 30, 90 }
local RECENT_ROWS = 8
local ROW_HEIGHT = 16
local DAY = 86400

local COLORS = {
  vendor = CreateColor(1, 0.82, 0),        -- gold
  disenchant = CreateColor(0.64, 0.4, 1),  -- the Alt+click disenchant purple
  snipe = CreateColor(0.3, 0.75, 1),       -- Mat Sniper
  running = CreateColor(0.25, 1, 0.25),
}
local LABELS = { vendor = "Vendor flips", disenchant = "Disenchants", snipe = "Mat snipes" }
local ALL_METHODS = { "vendor", "disenchant", "snipe" } -- every bar the chart can draw
local ITEM_ROWS = 8

-- The view shown: "deals" or "sniper".
local function View()
  return VS.GetSetting("profitsView") == "sniper" and "sniper" or "deals"
end

-- The methods of the view shown.
local function Methods()
  return View() == "sniper" and { "snipe" } or VS.Profits.METHODS
end
local GREEN, RED, GREY = "|cff40ff40", "|cffff5050", "|cff999999"

local frame -- created the first time it opens

-- Money ------------------------------------------------------------------------------------------

local function Signed(copper)
  copper = math.floor((copper or 0) + 0.5)
  return (copper < 0 and RED .. "-" or GREEN .. "+") .. GetMoneyString(math.abs(copper), true) .. "|r"
end

-- Short amounts for the graph's axes: "12g", "40s", "5c".
local function Short(copper)
  if copper ~= copper or copper == math.huge or copper == -math.huge then
    return "" -- not a number (never expected: the scale keeps room on both sides)
  end
  copper = math.floor(math.abs(copper) + 0.5)
  if copper >= 10000 then
    return ("%dg"):format(math.floor(copper / 10000 + 0.5))
  elseif copper >= 100 then
    return ("%ds"):format(math.floor(copper / 100 + 0.5))
  end
  return ("%dc"):format(copper)
end

-- Data -------------------------------------------------------------------------------------------

-- One entry per day, oldest first: { time, key, vendor, disenchant (each { profit, spent, count } or nil),
-- total, running }.
local function Series(days)
  local today = date("*t")
  today.hour, today.min, today.sec = 12, 0, 0 -- noon, so a daylight saving change can't skip a date
  local noon = time(today)
  local series, running = {}, 0
  for back = days - 1, 0, -1 do
    local t = noon - back * DAY
    local key = VS.Profits.DayKey(t)
    local day = View() == "sniper" and { snipe = VS.Profits.SnipeDay(key) } or VS.Profits.Day(key)
    local entry = { time = t, key = key, total = 0 }
    for _, method in ipairs(Methods()) do
      entry[method] = day and day[method]
      entry.total = entry.total + (entry[method] and entry[method].profit or 0)
    end
    running = running + entry.total
    entry.running = running
    series[#series + 1] = entry
  end
  return series
end

-- The graph --------------------------------------------------------------------------------------

local function CreateChart(parent)
  local chart = CreateFrame("Frame", nil, parent)
  chart:SetHeight(CHART_HEIGHT)
  UI.Background(chart, 0, 0, 0, 0.35)
  chart.columns, chart.lines = {}, {}

  chart.zero = chart:CreateTexture(nil, "ARTWORK", nil, 1)
  chart.zero:SetColorTexture(1, 1, 1, 0.35)
  chart.zero:SetHeight(1)

  local function AxisLabel(side, color)
    local label = UI.Text(chart, "GameFontHighlightSmall", side == "LEFT" and "RIGHT" or "LEFT")
    label:SetWidth(CHART_MARGIN - 6)
    if color then
      label:SetTextColor(color:GetRGB())
    end
    return label
  end
  chart.leftTop, chart.leftBottom, chart.leftZero = AxisLabel("LEFT"), AxisLabel("LEFT"), AxisLabel("LEFT")
  chart.rightTop, chart.rightBottom = AxisLabel("RIGHT", COLORS.running), AxisLabel("RIGHT", COLORS.running)
  chart.firstDate = UI.Text(chart, "GameFontDisableSmall")
  chart.firstDate:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -3)
  chart.lastDate = UI.Text(chart, "GameFontDisableSmall", "RIGHT")
  chart.lastDate:SetPoint("TOPRIGHT", chart, "BOTTOMRIGHT", 0, -3)
  chart.empty = UI.Text(chart, "GameFontDisable", "CENTER")
  chart.empty:SetPoint("CENTER")
  return chart
end

local function ShowDayTooltip(column)
  local entry = column.entry
  if not entry then
    return
  end
  GameTooltip:SetOwner(column, "ANCHOR_RIGHT")
  GameTooltip:SetText(date("%A %d %B", entry.time))
  local any = false
  for _, method in ipairs(ALL_METHODS) do
    local totals = entry[method]
    if totals then
      any = true
      GameTooltip:AddDoubleLine(("%s (%d item%s)"):format(LABELS[method], totals.count,
        totals.count == 1 and "" or "s"), Signed(totals.profit), COLORS[method]:GetRGB())
    end
  end
  if not any then
    GameTooltip:AddLine(View() == "sniper" and "Nothing sniped" or "Nothing bought or disenchanted", 0.6, 0.6, 0.6)
  else
    GameTooltip:AddDoubleLine("Day's profit", Signed(entry.total), 1, 1, 1)
  end
  GameTooltip:AddDoubleLine("Running total", Signed(entry.running), COLORS.running:GetRGB())
  GameTooltip:Show()
end

local function Column(chart, i)
  local column = chart.columns[i]
  if not column then
    column = CreateFrame("Frame", nil, chart)
    column.bars = {}
    for _, method in ipairs(ALL_METHODS) do
      local bar = chart:CreateTexture(nil, "ARTWORK")
      bar:SetColorTexture(COLORS[method]:GetRGBA())
      column.bars[method] = bar
    end
    column.highlight = column:CreateTexture(nil, "BACKGROUND")
    column.highlight:SetAllPoints()
    column.highlight:SetColorTexture(1, 1, 1, 0.08)
    column.highlight:Hide()
    column:EnableMouse(true)
    column:SetScript("OnEnter", function(self)
      self.highlight:Show()
      ShowDayTooltip(self)
    end)
    column:SetScript("OnLeave", function(self)
      self.highlight:Hide()
      GameTooltip:Hide()
    end)
    chart.columns[i] = column
  end
  return column
end

-- A linear scale shared by the bars and the line: the same zero height for both, each with its own range.
-- zero = how far up the zero line is (0-1); returns copper per pixel.
local function Scale(top, bottom, zero, height)
  local up = top > 0 and top / ((1 - zero) * height) or 0
  local down = bottom > 0 and zero > 0 and bottom / (zero * height) or 0
  return math.max(up, down, 1 / height)
end

local function DrawChart(chart, series)
  local width, height = chart:GetWidth(), CHART_HEIGHT
  if width <= 0 then
    return
  end
  local count = #series

  -- ranges: the highest and lowest bar (methods stack), and the running total's
  local barTop, barBottom, runTop, runBottom, any = 0, 0, 0, 0, false
  for _, entry in ipairs(series) do
    local up, down = 0, 0
    for _, method in ipairs(ALL_METHODS) do
      local profit = entry[method] and entry[method].profit or 0
      if profit >= 0 then
        up = up + profit
      else
        down = down - profit
      end
      any = any or entry[method] ~= nil
    end
    barTop, barBottom = math.max(barTop, up), math.max(barBottom, down)
    runTop, runBottom = math.max(runTop, entry.running), math.max(runBottom, -entry.running)
  end
  local function Below(top, bottom)
    return (top + bottom) > 0 and bottom / (top + bottom) or 0
  end
  local zero = math.max(Below(barTop, barBottom), Below(runTop, runBottom))
  -- room on each side that has values: bars above zero while the running total is all below it put zero at
  -- the very top, and the scale above it divided by nothing (an "integer overflow" error on the axis labels)
  if barTop > 0 or runTop > 0 then
    zero = math.min(zero, 0.85)
  end
  if barBottom > 0 or runBottom > 0 then
    zero = math.max(zero, 0.15)
  end
  local barScale = Scale(barTop, barBottom, zero, height)
  local runScale = Scale(runTop, runBottom, zero, height)
  local zeroY = zero * height

  chart.zero:ClearAllPoints()
  chart.zero:SetPoint("BOTTOMLEFT", 0, zeroY)
  chart.zero:SetPoint("BOTTOMRIGHT", 0, zeroY)

  -- bars
  local step = width / count
  local barWidth = math.max(1, step * 0.7)
  for i, entry in ipairs(series) do
    local column = Column(chart, i)
    column.entry = entry
    column:ClearAllPoints()
    column:SetPoint("TOPLEFT", (i - 1) * step, 0)
    column:SetSize(step, height)
    column:Show()
    local left = (i - 1) * step + (step - barWidth) / 2
    local up, down = zeroY, zeroY
    for _, method in ipairs(ALL_METHODS) do
      local bar = column.bars[method]
      local profit = entry[method] and entry[method].profit or 0
      local size = math.abs(profit) / barScale
      bar:ClearAllPoints()
      if size < 0.5 then
        bar:Hide()
      else
        bar:SetSize(barWidth, size)
        if profit >= 0 then
          bar:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", left, up)
          up = up + size
        else
          down = down - size
          bar:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", left, down)
        end
        bar:Show()
      end
    end
  end
  for i = count + 1, #chart.columns do
    chart.columns[i]:Hide()
    for _, bar in pairs(chart.columns[i].bars) do
      bar:Hide()
    end
  end

  -- running total: a line through the middle of each day
  for _, line in pairs(chart.lines) do -- keyed from 2 (a line joins each day to the one before)
    line:Hide()
  end
  if chart.CreateLine and any then
    local previousX, previousY
    for i, entry in ipairs(series) do
      local x, y = (i - 0.5) * step, zeroY + entry.running / runScale
      if previousX then
        local line = chart.lines[i]
        if not line then
          line = chart:CreateLine(nil, "OVERLAY")
          line:SetThickness(2)
          line:SetColorTexture(COLORS.running:GetRGBA())
          chart.lines[i] = line
        end
        line:SetStartPoint("BOTTOMLEFT", chart, previousX, previousY)
        line:SetEndPoint("BOTTOMLEFT", chart, x, y)
        line:Show()
      end
      previousX, previousY = x, y
    end
  end

  -- axes: the most the chart's height holds above and below zero
  local function Place(label, side, y, text)
    label:ClearAllPoints()
    if side == "LEFT" then
      label:SetPoint("RIGHT", chart, "BOTTOMLEFT", -6, y)
    else
      label:SetPoint("LEFT", chart, "BOTTOMRIGHT", 6, y)
    end
    label:SetText(text)
    label:SetShown(text ~= nil)
  end
  local above, below = height - zeroY, zeroY
  local topOK, bottomOK = above > 14, below > 14
  Place(chart.leftTop, "LEFT", height - 6, any and topOK and Short(above * barScale) or nil)
  Place(chart.leftZero, "LEFT", zeroY, "0")
  Place(chart.leftBottom, "LEFT", 6, any and bottomOK and ("-" .. Short(below * barScale)) or nil)
  Place(chart.rightTop, "RIGHT", height - 6, any and topOK and Short(above * runScale) or nil)
  Place(chart.rightBottom, "RIGHT", 6, any and bottomOK and ("-" .. Short(below * runScale)) or nil)

  chart.firstDate:SetText(date("%d %b", series[1].time))
  chart.lastDate:SetText("Today")
  chart.empty:SetText(any and "" or (View() == "sniper" and "No snipes recorded in these days yet. Snipes are"
    .. " recorded from version 2.4." or "No profit recorded in these days yet. Buy deals on the Vendor Deals tab."))
end

-- Recent bookings --------------------------------------------------------------------------------

local RECENT_COLUMNS = {
  { key = "method", header = "How", width = 90 },
  { key = "cost", header = "Cost", width = 85 },
  { key = "value", header = "Worth", width = 85 },
  { key = "profit", header = "Profit", width = 85 },
}
local WHEN_WIDTH = 92

local function CreateRecentRow(parent)
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(ROW_HEIGHT)
  row:EnableMouse(true)
  row.when = UI.Text(row, "GameFontDisableSmall")
  row.when:SetPoint("LEFT", 4, 0)
  row.when:SetWidth(WHEN_WIDTH)
  row.cells = {}
  local right = -4
  for i = #RECENT_COLUMNS, 1, -1 do
    local column = RECENT_COLUMNS[i]
    local cell = UI.Text(row, "GameFontHighlightSmall", column.key == "method" and "LEFT" or "RIGHT")
    cell:SetWidth(column.width)
    cell:SetPoint("RIGHT", right, 0)
    right = right - column.width - 6
    row.cells[column.key] = cell
  end
  row.item = UI.Text(row, "GameFontHighlightSmall")
  row.item:SetPoint("LEFT", row.when, "RIGHT", 4, 0)
  row.item:SetPoint("RIGHT", row.cells.method, "LEFT", -6, 0)
  local highlight = row:CreateTexture(nil, "BACKGROUND")
  highlight:SetAllPoints()
  highlight:SetColorTexture(1, 1, 1, 0.08)
  highlight:Hide()
  row:SetScript("OnEnter", function(self)
    highlight:Show()
    if self.booking and self.booking.link then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink(self.booking.link)
      if self.booking.refused then
        GameTooltip:AddLine(("Vendors won't buy this, though the game gives it a vendor price. The %s booked"
          .. " as profit when it was bought is taken back."):format(GetMoneyString(-self.booking.value, true)),
          1, 0.31, 0.31, true)
      end
      GameTooltip:Show()
    end
  end)
  row:SetScript("OnLeave", function()
    highlight:Hide()
    GameTooltip:Hide()
  end)
  return row
end

local function ShowBooking(row, booking)
  row.booking = booking
  row:SetShown(booking ~= nil)
  if not booking then
    return
  end
  row.when:SetText(date("%d %b %H:%M", booking.time))
  row.item:SetText((booking.link or "?") .. (booking.quantity > 1 and (" x" .. booking.quantity) or ""))
  if booking.refused then
    -- a correction: vendors won't buy the item, so the vendor value booked when it was bought is taken back
    row.cells.method:SetText(RED_FONT_COLOR:WrapTextInColorCode("Not sellable"))
    row.cells.cost:SetText("")
    row.cells.value:SetText(GRAY_FONT_COLOR:WrapTextInColorCode("taken back"))
    row.cells.profit:SetText(Signed(booking.value))
    return
  end
  row.cells.method:SetText(COLORS[booking.method]:WrapTextInColorCode(LABELS[booking.method] or booking.method))
  row.cells.cost:SetText(GetMoneyString(booking.cost, true))
  row.cells.value:SetText(GetMoneyString(booking.value, true) .. (booking.unpriced and " +?" or ""))
  row.cells.profit:SetText(Signed(booking.value - booking.cost))
end

-- Profit per item (Mat Sniper view) ------------------------------------------------------------------

local ITEM_COLUMNS = {
  { key = "units", header = "Units", width = 50 },
  { key = "each", header = "Avg paid", width = 80 },
  { key = "spent", header = "Spent", width = 85 },
  { key = "worth", header = "Sells for", width = 85 },
  { key = "profit", header = "Profit", width = 85 },
  { key = "roi", header = "ROI", width = 44 },
}

local function CreateItemRow(parent)
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(ROW_HEIGHT)
  row:EnableMouse(true)
  row.cells = {}
  local right = -4
  for i = #ITEM_COLUMNS, 1, -1 do
    local column = ITEM_COLUMNS[i]
    local cell = UI.Text(row, "GameFontHighlightSmall", "RIGHT")
    cell:SetWidth(column.width)
    cell:SetPoint("RIGHT", right, 0)
    right = right - column.width - 6
    row.cells[column.key] = cell
  end
  row.item = UI.Text(row, "GameFontHighlightSmall")
  row.item:SetPoint("LEFT", 4, 0)
  row.item:SetPoint("RIGHT", row.cells.units, "LEFT", -6, 0)
  local highlight = row:CreateTexture(nil, "BACKGROUND")
  highlight:SetAllPoints()
  highlight:SetColorTexture(1, 1, 1, 0.08)
  highlight:Hide()
  row:SetScript("OnEnter", function(self)
    highlight:Show()
    if self.data then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetItemByID(self.data.itemID)
      if self.data.units > self.data.valued then
        GameTooltip:AddLine(("%d of the %d units had no market price when bought: their profit isn't counted.")
          :format(self.data.units - self.data.valued, self.data.units), 0.6, 0.6, 0.6, true)
      end
      GameTooltip:AddLine("Sells for: at the going rate when it was bought, less the auction house's 5%.", 0.6,
        0.8, 1, true)
      GameTooltip:Show()
    end
  end)
  row:SetScript("OnLeave", function()
    highlight:Hide()
    GameTooltip:Hide()
  end)
  return row
end

-- The period's snipes added up per item, best profit first: { itemID, units, spent, worth, valuedPaid, valued,
-- profit, roi }.
local function ItemTotals(series)
  local byItem = {}
  for _, entry in ipairs(series) do
    local day = entry.snipe
    for itemID, item in pairs(day and day.items or {}) do
      local sum = byItem[itemID] or { itemID = itemID, units = 0, spent = 0, worth = 0, valuedPaid = 0, valued = 0 }
      byItem[itemID] = sum
      sum.units, sum.spent = sum.units + item.units, sum.spent + item.spent
      sum.worth, sum.valuedPaid = sum.worth + item.worth, sum.valuedPaid + item.valuedPaid
      if item.valuedPaid > 0 or item.worth > 0 then
        sum.valued = sum.valued + item.units
      end
    end
  end
  local list = {}
  for _, sum in pairs(byItem) do
    sum.profit = math.floor(sum.worth * 0.95 - sum.valuedPaid)
    sum.roi = sum.valuedPaid > 0 and sum.profit / sum.valuedPaid * 100 or nil
    list[#list + 1] = sum
  end
  table.sort(list, function(a, b)
    return a.profit > b.profit
  end)
  return list
end

local function ShowItem(row, data)
  row.data = data
  row:SetShown(data ~= nil)
  if not data then
    return
  end
  local _, link = C_Item.GetItemInfo(data.itemID)
  row.item:SetText(link or ("item " .. data.itemID))
  row.cells.units:SetText(data.units)
  row.cells.each:SetText(GetMoneyString(math.floor(data.spent / math.max(1, data.units) + 0.5), true))
  row.cells.spent:SetText(GetMoneyString(data.spent, true))
  row.cells.worth:SetText(data.worth > 0 and GetMoneyString(math.floor(data.worth * 0.95 + 0.5), true) or "?")
  row.cells.profit:SetText(Signed(data.profit))
  row.cells.roi:SetText(data.roi and ((data.roi >= 0 and GREEN or RED) .. ("%d%%"):format(data.roi + 0.5) .. "|r")
    or "")
end

-- The window -------------------------------------------------------------------------------------

-- Items the game hasn't loaded yet show as "item 16724": load them, then draw the list again. Each is asked
-- for once per opening of the window, so one that never loads can't keep it redrawing.
local requested = {}
local Refresh

local function LoadMissingItems(items)
  local missing = {}
  for _, data in ipairs(items) do
    if not requested[data.itemID] and not C_Item.GetItemInfo(data.itemID) then
      requested[data.itemID] = true
      missing[#missing + 1] = data.itemID
    end
  end
  if #missing > 0 then
    VS.ItemData.LoadMany(missing, 10, function()
      Refresh()
    end)
  end
end

function Refresh()
  if not (frame and frame:IsShown()) then
    return
  end
  local days = VS.GetSetting("profitsDays") or 30
  for _, button in ipairs(frame.periodButtons) do
    button:SetEnabled(button.days ~= days)
  end
  local series = Series(days)
  local sniper = View() == "sniper"
  for _, button in ipairs(frame.viewButtons) do
    button:SetEnabled(button.view ~= View())
  end
  frame.legend:SetText(frame.legends[View()])
  frame.listLabel:SetText(sniper and "Profit per item" or "Recent")
  frame.recentHeader:SetShown(not sniper)
  frame.itemHeader:SetShown(sniper)

  local totals, profit, spent = {}, 0, 0
  for _, entry in ipairs(series) do
    for _, method in ipairs(Methods()) do
      local day = entry[method]
      if day then
        local sum = totals[method] or { profit = 0, count = 0 }
        totals[method] = sum
        sum.profit, sum.count = sum.profit + day.profit, sum.count + day.count
        profit, spent = profit + day.profit, spent + day.spent
      end
    end
  end
  frame.total:SetText(("Profit in the last %d days: %s"):format(days, Signed(profit)))
  local parts = {}
  for _, method in ipairs(Methods()) do
    local sum = totals[method] or { profit = 0, count = 0 }
    parts[#parts + 1] = ("%s %s (%d item%s)"):format(COLORS[method]:WrapTextInColorCode(LABELS[method]),
      Signed(sum.profit), sum.count, sum.count == 1 and "" or "s")
  end
  parts[#parts + 1] = "Spent " .. GetMoneyString(spent, true)
  frame.methods:SetText(table.concat(parts, "     "))
  local waiting, waitingCost = VS.Profits.WaitingTotals()
  frame.waiting:SetText((not sniper and waiting > 0) and ("%sWaiting to be disenchanted: %d item%s bought for"
    .. " %s|r"):format(GREY, waiting, waiting == 1 and "" or "s", GetMoneyString(waitingCost, true)) or "")
  if sniper then
    frame.total:SetText(("Sniping profit in the last %d days: %s"):format(days, Signed(profit)))
    frame.waiting:SetText(GREY .. "A rough profit: what the mats would sell for at the going rate when you bought"
      .. " them, less the auction house's 5%, minus what you paid.|r")
  end

  DrawChart(frame.chart, series)

  local recent = sniper and {} or VS.Profits.Recent()
  for i, row in ipairs(frame.recentRows) do
    ShowBooking(row, recent[i])
  end
  local items = sniper and ItemTotals(series) or {}
  for i, row in ipairs(frame.itemRows) do
    ShowItem(row, items[i])
  end
  LoadMissingItems({ unpack(items, 1, math.min(#items, #frame.itemRows)) })
  if sniper then
    frame.noRecent:SetText(#items == 0 and "Snipes from version 2.4 on show here, per item." or
      (#items > ITEM_ROWS and ("%d more item%s not shown."):format(#items - ITEM_ROWS,
      #items - ITEM_ROWS == 1 and "" or "s") or ""))
    frame.noRecent:SetShown(#items == 0 or #items > ITEM_ROWS)
  else
    frame.noRecent:SetText("Purchases made with the Buy button show here. Gear bought to disenchant shows once"
      .. " it's disenchanted.")
    frame.noRecent:SetShown(#recent == 0)
  end
end

StaticPopupDialogs.VENDORSNIPER_CLEAR_PROFITS = {
  text = "Forget every recorded profit? This can't be undone.",
  button1 = YES,
  button2 = NO,
  OnShow = function(self)
    local text = View() == "sniper" and "Forget the Mat Sniper profit history? The all-time totals on the Mat Sniper"
      .. " tab stay. This can't be undone." or "Forget the Vendor Deals profit history? This can't be undone."
    if self.text then
      self.text:SetText(text)
    end
  end,
  OnAccept = function()
    if View() == "sniper" then
      VS.Profits.ClearSnipes()
    else
      VS.Profits.Clear()
    end
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}

local function CreateWindow()
  local f = CreateFrame("Frame", "VendorSniperProfitsFrame", UIParent, "ButtonFrameTemplate")
  f:SetSize(WIDTH, HEIGHT)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  if ButtonFrameTemplate_HidePortrait then
    ButtonFrameTemplate_HidePortrait(f)
  end
  if ButtonFrameTemplate_HideButtonBar then
    ButtonFrameTemplate_HideButtonBar(f)
  end
  if f.SetTitle then
    f:SetTitle("Profiteer: Profits")
  end
  tinsert(UISpecialFrames, f:GetName()) -- Escape closes it
  f:Hide()

  -- above the inset: the period, and clearing the history
  f.periodButtons = {}
  local previous
  for _, days in ipairs(PERIODS) do
    local button = UI.FlatButton(f, days .. " days", 74, 22)
    if previous then
      button:SetPoint("LEFT", previous, "RIGHT", 4, 0)
    else
      button:SetPoint("TOPLEFT", 12, -30)
    end
    button.days = days
    button:SetScript("OnClick", function(self)
      VS.SetSetting("profitsDays", self.days)
      Refresh()
    end)
    f.periodButtons[#f.periodButtons + 1] = button
    previous = button
  end
  local clear = UI.FlatButton(f, "Clear history", 110, 22)
  clear:SetPoint("TOPRIGHT", -12, -30)

  -- the view: Vendor Deals or Mat Sniper
  f.viewButtons = {}
  local sniperButton = UI.FlatButton(f, "Mat Sniper", 100, 22)
  sniperButton:SetPoint("RIGHT", clear, "LEFT", -16, 0)
  local dealsButton = UI.FlatButton(f, "Vendor Deals", 100, 22)
  dealsButton:SetPoint("RIGHT", sniperButton, "LEFT", -4, 0)
  for view, button in pairs({ deals = dealsButton, sniper = sniperButton }) do
    button.view = view
    button:SetScript("OnClick", function()
      VS.SetSetting("profitsView", view)
      Refresh()
    end)
    f.viewButtons[#f.viewButtons + 1] = button
  end
  clear:SetScript("OnClick", function()
    StaticPopup_Show("VENDORSNIPER_CLEAR_PROFITS")
  end)

  local content = f.Inset or f
  f.total = UI.Text(content, "GameFontNormalLarge")
  f.total:SetPoint("TOPLEFT", 12, -10)
  f.methods = UI.Text(content, "GameFontHighlight")
  f.methods:SetPoint("TOPLEFT", 12, -34)
  f.waiting = UI.Text(content, "GameFontHighlightSmall")
  f.waiting:SetPoint("TOPLEFT", 12, -54)

  local perDay = UI.Text(content, "GameFontNormalSmall")
  perDay:SetPoint("TOPLEFT", 12, -74)
  perDay:SetText("Profit per day")
  local runningLabel = UI.Text(content, "GameFontNormalSmall", "RIGHT")
  runningLabel:SetPoint("TOPRIGHT", -12, -74)
  runningLabel:SetText(COLORS.running:WrapTextInColorCode("Running total"))

  f.chart = CreateChart(content)
  f.chart:SetPoint("TOPLEFT", CHART_MARGIN, -90)
  f.chart:SetPoint("TOPRIGHT", -CHART_MARGIN, -90)

  -- legend, under the dates
  local legend = UI.Text(content, "GameFontHighlightSmall", "CENTER")
  legend:SetPoint("TOP", f.chart, "BOTTOM", 0, -4)
  local square = "|TInterface\\Buttons\\WHITE8X8:10:10:0:0:8:8:0:8:0:8:%d:%d:%d|t "
  local function Swatch(color)
    local r, g, b = color:GetRGB()
    return square:format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
  end
  f.legend = legend
  f.legends = {
    deals = ("%s%s     %s%s     %s"):format(Swatch(COLORS.vendor), LABELS.vendor, Swatch(COLORS.disenchant),
      LABELS.disenchant, COLORS.running:WrapTextInColorCode("--- Running total")),
    sniper = ("%s%s     %s"):format(Swatch(COLORS.snipe), LABELS.snipe,
      COLORS.running:WrapTextInColorCode("--- Running total")),
  }

  -- recent bookings
  local recentTop = -90 - CHART_HEIGHT - 30
  local recentLabel = UI.Text(content, "GameFontNormal")
  recentLabel:SetPoint("TOPLEFT", 12, recentTop)
  recentLabel:SetText("Recent")
  f.listLabel = recentLabel
  local header = CreateRecentRow(content)
  f.recentHeader = header
  header:EnableMouse(false)
  header:SetPoint("TOPLEFT", 8, recentTop - 18)
  header:SetPoint("TOPRIGHT", -8, recentTop - 18)
  header.when:SetText("When")
  header.item:SetText("Item")
  for _, column in ipairs(RECENT_COLUMNS) do
    header.cells[column.key]:SetText(column.header)
  end
  for _, text in pairs({ header.when, header.item, header.cells.method, header.cells.cost, header.cells.value,
    header.cells.profit }) do
    text:SetFontObject("GameFontNormalSmall")
  end
  f.recentRows = {}
  for i = 1, RECENT_ROWS do
    local row = CreateRecentRow(content)
    row:SetPoint("TOPLEFT", 8, recentTop - 18 - i * ROW_HEIGHT)
    row:SetPoint("TOPRIGHT", -8, recentTop - 18 - i * ROW_HEIGHT)
    f.recentRows[i] = row
  end
  -- the Mat Sniper view's list: profit per item, in the same place
  local itemHeader = CreateItemRow(content)
  itemHeader:EnableMouse(false)
  itemHeader:SetPoint("TOPLEFT", 8, recentTop - 18)
  itemHeader:SetPoint("TOPRIGHT", -8, recentTop - 18)
  itemHeader.item:SetText("Item")
  itemHeader.item:SetFontObject("GameFontNormalSmall")
  for _, column in ipairs(ITEM_COLUMNS) do
    itemHeader.cells[column.key]:SetText(column.header)
    itemHeader.cells[column.key]:SetFontObject("GameFontNormalSmall")
  end
  f.itemHeader = itemHeader
  f.itemRows = {}
  for i = 1, ITEM_ROWS do
    local row = CreateItemRow(content)
    row:SetPoint("TOPLEFT", 8, recentTop - 18 - i * ROW_HEIGHT)
    row:SetPoint("TOPRIGHT", -8, recentTop - 18 - i * ROW_HEIGHT)
    row:Hide()
    f.itemRows[i] = row
  end
  f.noRecent = UI.Text(content, "GameFontDisable", "CENTER")
  f.noRecent:SetPoint("TOP", header, "BOTTOM", 0, -24)
  f.noRecent:SetText("Purchases made with the Buy button show here. Gear bought to disenchant shows once it's"
    .. " disenchanted.")

  f:SetScript("OnShow", function()
    wipe(requested)
    Refresh()
  end)
  f.chart:SetScript("OnSizeChanged", Refresh)
  return f
end

-- view: "deals" or "sniper" to open (or switch to) that view; nil toggles the window as it is.
function UI.ToggleProfits(view)
  if not frame then
    frame = CreateWindow()
  end
  if view and view ~= View() then
    VS.SetSetting("profitsView", view)
    if frame:IsShown() then
      Refresh()
      return
    end
  end
  frame:SetShown(not frame:IsShown())
end

-- A "Profits" button for our auction house tabs.
function UI.ProfitsButton(parent)
  local button = UI.Button(parent, "Profits", 90, 24)
  button:SetScript("OnClick", function()
    UI.ToggleProfits("deals")
  end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Profits")
    GameTooltip:AddLine("What your Vendor Deals purchases earned, by day, with a graph. Also opens with"
      .. " /vsnipe profits, a key binding, or the add-on menu by the minimap.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)
  return button
end

VS.On("PROFITS_CHANGED", Refresh)

-- The add-on menu by the minimap (AddonCompartmentFunc in the .toc)
function VendorSniper_OnAddonCompartmentClick()
  UI.ToggleProfits()
end

function VendorSniper_OnAddonCompartmentEnter(_, button)
  GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText("Auctionator: Profiteer")
  GameTooltip:AddLine("Click to open Profits.", 1, 1, 1)
  GameTooltip:Show()
end

function VendorSniper_OnAddonCompartmentLeave()
  GameTooltip:Hide()
end
