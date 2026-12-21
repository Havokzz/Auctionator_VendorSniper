local _, VS = ...

-- The "Merchant's Favor" tab: every Waylaid Crate with its cheapest bundle, sorted by what a point of
-- Merchant's Favor costs (Favor.lua).

local UI = VS.UI
local Favor = VS.Favor

local ROW_HEIGHT = 20
local STALE_DAYS = 2 -- crate prices at least this old are greyed out

-- Columns, anchored from the right edge
local COLUMNS = {
  { key = "perFavor", header = "Per Favor", width = 76, right = -8, sort = "perFavor" },
  { key = "total", header = "Total", width = 84, right = -92 },
  { key = "fillCost", header = "Fill cost", width = 84, right = -184 },
  { key = "fillName", header = "Cheapest fill", width = 130, right = -276 },
  { key = "crate", header = "Crate", width = 84, right = -414, sort = "crate" },
  { key = "age", header = "Age", width = 26, right = -506 },
  { key = "favor", header = "Favor", width = 48, right = -540,
    tip = "Merchant's Favor this crate gives when you hand it in: white 5, green 10, blue 15-20, purple 30,"
      .. " orange 40." },
}
local NAME_RIGHT = -596

local GREY = "|cff808080"
local MERCHANTS_FAVOR = 3402 -- the currency

-- The Merchant's Favor icon as inline text (nil if the game doesn't say), so the Favor column reads as Favor.
local favorIcon
local function FavorIcon()
  if favorIcon == nil then
    local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, MERCHANTS_FAVOR)
    favorIcon = ok and info and info.iconFileID and ("|T%d:0|t"):format(info.iconFileID) or false
  end
  return favorIcon or nil
end

-- The Favor a hand-in gives, coloured on the item quality scale so the big ones stand out: 5 white, 10 green,
-- 15-20 blue, 30 purple, 40 orange (crafted crates give double a gathered one's).
local function FavorColor(favor)
  if favor >= 40 then
    return "|cffff8000"
  elseif favor >= 30 then
    return "|cffa335ee"
  elseif favor >= 15 then
    return "|cff3399ff"
  elseif favor >= 10 then
    return "|cff1eff00"
  end
  return "|cffffffff"
end
local RefreshList -- the tab's refresh, set when it's made (a click's price check re-sorts the list)
local GREEN, RED = "|cff40ff40", "|cffff5050"

-- Sorting by a clickable column header (VendorSniperDB.favorSort = { key, descending }): the crate's price, or
-- the cost per Favor (the default: Favor.GetRows' own order). Rows without that value go last.
local function SortValue(row, key)
  if key == "crate" then
    return row.crate
  end
  return row.perFavor or (row.fillPerFavor and row.fillPerFavor + 1e12) -- fill-only after the full ones
end

local function SortRows(rows)
  local sort = VendorSniperDB.favorSort or {}
  local key, descending = sort.key or "perFavor", sort.descending
  table.sort(rows, function(a, b)
    local x, y = SortValue(a, key), SortValue(b, key)
    if (x ~= nil) ~= (y ~= nil) then
      return x ~= nil
    end
    if x and x ~= y then
      if descending then
        return x > y
      end
      return x < y
    end
    return a.name < b.name
  end)
  return rows
end

local function Money(value)
  return value and VS.FormatMoney(value) or "?"
end

local function ItemName(itemID)
  return C_Item.GetItemInfo(itemID) or ("item " .. itemID)
end

-- Rows -------------------------------------------------------------------------------------------

local function ShowRowTooltip(row)
  local data = row.data
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetItemByID(data.itemID)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(("Hand it in for %d Merchant's Favor%s"):format(data.favor,
    data.expected and " (expected)" or ""), 0.25, 1, 0.25)
  GameTooltip:AddDoubleLine("Needs level", data.level, 1, 1, 1, 1, 1, 1)
  local crateText = GREY .. "not seen|r"
  if data.crate then
    crateText = Money(data.crate) .. (data.age and (" (%dd ago)"):format(data.age) or "")
  end
  GameTooltip:AddDoubleLine("The crate on the auction house", crateText, 1, 1, 1, 1, 1, 1)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Fill it with any one of:", 1, 0.82, 0)
  for i, fill in ipairs(data.fills) do
    local source = fill.buyer and ("vendor, %s"):format(VS.Prices.CharacterName(fill.buyer)) or fill.source
    local cost = fill.cost and ("%s (%s)"):format(VS.FormatMoney(fill.cost), source) or (RED .. "no price|r")
    local mark = (i == 1 and fill.cost) and GREEN .. "  cheapest|r" or ""
    GameTooltip:AddDoubleLine(("   %d %s%s"):format(fill.amount, ItemName(fill.itemID), mark), cost, 1, 1, 1, 1, 1, 1)
  end
  GameTooltip:AddLine(" ")
  if data.perFavor then
    GameTooltip:AddDoubleLine(("Crate + fill, per Favor (%s / %d)"):format(Money(data.total), data.favor),
      Money(data.perFavor), 1, 0.82, 0, 1, 1, 1)
  end
  if data.fillPerFavor then
    GameTooltip:AddDoubleLine("Fill only, per Favor (a crate you already have)", Money(data.fillPerFavor),
      1, 1, 1, 1, 1, 1)
  end
  if data.expected then
    GameTooltip:AddLine("Artisan gathered crates' Favor (20) isn't confirmed in game yet.", 0.6, 0.6, 0.6, true)
  end
  GameTooltip:AddLine("Click to search the crate and its cheapest fill in Auctionator's Shopping tab.", 0.6, 0.8, 1,
    true)
  GameTooltip:Show()
end

local function BuildRow(row)
  row.vsBuilt = true
  row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
  row.highlight:SetAllPoints()
  row.highlight:SetColorTexture(1, 1, 1, 0.08)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW_HEIGHT - 2, ROW_HEIGHT - 2)
  row.icon:SetPoint("LEFT", 4, 0)
  row.name = UI.Text(row, "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.name:SetPoint("RIGHT", row, "RIGHT", NAME_RIGHT, 0)
  for _, column in ipairs(COLUMNS) do
    local text = UI.Text(row, "GameFontHighlightSmall", "RIGHT")
    text:SetWidth(column.width)
    text:SetPoint("RIGHT", row, "RIGHT", column.right, 0)
    row[column.key] = text
  end
  row:SetScript("OnClick", function(self)
    if self.data then
      Favor.Open(self.data, function()
        if RefreshList then
          RefreshList()
        end
      end)
    end
  end)
  row:SetScript("OnEnter", ShowRowTooltip)
  row:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)
end

local function InitRow(row, data)
  if not row.vsBuilt then
    BuildRow(row)
  end
  row.data = data
  row.icon:SetTexture(C_Item.GetItemIconByID(data.itemID))
  row.name:SetText(data.name)
  row.favor:SetText(FavorColor(data.favor) .. data.favor .. "|r" .. (data.expected and (GREY .. "?|r") or "")
    .. (FavorIcon() and (" " .. FavorIcon()) or ""))
  if data.liveAt then
    row.age:SetText(GREEN .. "now|r") -- checked moments ago (a click checks the live prices)
  else
    row.age:SetText(data.age and ((data.age >= STALE_DAYS and GREY or "") .. data.age .. "d|r") or "")
  end
  row.crate:SetText(data.crate and VS.FormatMoney(data.crate) or (GREY .. (data.crateNone and "none listed"
    or "not seen") .. "|r"))
  local fill = data.fill
  if fill then
    row.fillName:SetText(("%d %s%s"):format(fill.amount, ItemName(fill.itemID),
      fill.source == "vendor" and (GREY .. " (v)|r") or ""))
    row.fillCost:SetText(VS.FormatMoney(fill.cost))
  else
    row.fillName:SetText(GREY .. "no prices|r")
    row.fillCost:SetText(GREY .. "?|r")
  end
  row.total:SetText(data.total and VS.FormatMoney(data.total) or (GREY .. "?|r"))
  if data.perFavor then
    row.perFavor:SetText(GREEN .. VS.FormatMoney(math.floor(data.perFavor + 0.5)) .. "|r")
  elseif data.fillPerFavor then
    -- no crate price: what the fill alone costs per Favor, for a crate you already have
    row.perFavor:SetText(GREY .. VS.FormatMoney(math.floor(data.fillPerFavor + 0.5)) .. "*|r")
  else
    row.perFavor:SetText(GREY .. "?|r")
  end
end

-- The tab ----------------------------------------------------------------------------------------

function UI.CreateFavorTab(parent)
  local panel = CreateFrame("Frame", "VendorSniperFavorTab", parent)
  UI.AnchorInAuctionHouse(panel)

  -- top bar (starts right of the character portrait)
  local updateButton = UI.Button(panel, "Update prices", 130, 24)
  updateButton:SetPoint("TOPRIGHT", -8, -4)
  updateButton:SetScript("OnClick", function()
    VS.Scan.Toggle()
  end)
  updateButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Update prices")
    GameTooltip:AddLine("Scans the whole auction house (a few seconds, no cooldown) so Auctionator has today's"
      .. " prices for every crate and bundle. Keep the auction house open until it reaches 95%.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  updateButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  local intro = UI.Text(panel, "GameFontHighlightSmall")
  intro:SetPoint("TOPLEFT", 58, -6)
  intro:SetPoint("RIGHT", updateButton, "LEFT", -10, 0)
  intro:SetWordWrap(true)
  intro:SetText("The cheapest Merchant's Favor: a Waylaid Crate from the auction house, filled with its cheapest"
    .. " bundle, then turned in at Three Corners (Redridge) or near the Crossroads (Barrens).")

  local function RefreshUpdateButton()
    local _, overall = VS.Scan.GetProgress()
    if VS.Scan.IsReceiving() then
      updateButton:SetText(("Stop (%d%%)"):format(overall * 100))
      updateButton:SetEnabled(true)
    elseif VS.Scan.IsBusy() then
      updateButton:SetText(("Updating %d%%"):format(overall * 100))
      updateButton:SetEnabled(false)
    else
      updateButton:SetText("Update prices")
      updateButton:SetEnabled(true)
    end
  end

  -- column headers
  local headerName = UI.Text(panel, "GameFontNormalSmall")
  headerName:SetPoint("TOPLEFT", 30, -38)
  headerName:SetText("Waylaid Crate")
  local Refresh -- defined below
  local sortHeaders = {}
  local function UpdateHeaders()
    local sort = VendorSniperDB.favorSort or {}
    for key, header in pairs(sortHeaders) do
      if (sort.key or "perFavor") == key then
        header.text:SetText(("|cffffffff%s %s|r"):format(header.label, sort.descending and "v" or "^"))
      else
        header.text:SetText(header.label)
      end
    end
  end
  for _, column in ipairs(COLUMNS) do
    local header = UI.Text(panel, "GameFontNormalSmall", "RIGHT")
    header:SetWidth(column.width)
    header:SetPoint("TOPRIGHT", panel, "TOPRIGHT", column.right - 20, -38)
    header:SetText(column.header)
    if column.sort then
      -- click to sort by this column, lowest first; click again for highest first
      local button = CreateFrame("Button", nil, panel)
      button:SetAllPoints(header)
      button.text, button.label = header, column.header
      sortHeaders[column.sort] = button
      button:SetScript("OnClick", function()
        local sort = VendorSniperDB.favorSort or {}
        if (sort.key or "perFavor") == column.sort then
          sort.descending = not sort.descending
        else
          sort.key, sort.descending = column.sort, false
        end
        VendorSniperDB.favorSort = sort
        UpdateHeaders()
        Refresh()
      end)
      button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Click to sort by " .. column.header:lower() .. "; again to reverse.")
        GameTooltip:Show()
      end)
      button:SetScript("OnLeave", GameTooltip_Hide)
    elseif column.tip then
      -- what the column means, on pointing at its header
      local button = CreateFrame("Button", nil, panel)
      button:SetAllPoints(header)
      button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(column.tip, 1, 1, 1, 1, true)
        GameTooltip:Show()
      end)
      button:SetScript("OnLeave", GameTooltip_Hide)
    end
  end
  UpdateHeaders()

  -- list
  local listArea = CreateFrame("Frame", nil, panel)
  listArea:SetPoint("TOPLEFT", 0, -54)
  listArea:SetPoint("BOTTOMRIGHT", -20, 34)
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

  -- bottom bar
  local hint = UI.Text(panel, "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 4, 6)
  hint:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
  hint:SetWordWrap(true)
  hint:SetText("Prices from Auctionator's last scan; (v) = bought from a vendor. * No crate seen on the auction"
    .. " house: the fill alone per Favor, for a crate you already have. Favor per crate is from player reports.")

  function Refresh()
    scrollBox:SetDataProvider(CreateDataProvider(SortRows(Favor.GetRows())), ScrollBoxConstants.RetainScrollPosition)
  end
  RefreshList = Refresh

  -- several events can come at once; recalculate once
  local refreshPending = false
  local function RefreshSoon()
    if refreshPending or not panel:IsShown() then
      return
    end
    refreshPending = true
    C_Timer.After(0.2, function()
      refreshPending = false
      if panel:IsShown() then
        Refresh()
      end
    end)
  end

  VS.On("SCAN_DONE", RefreshSoon)
  VS.On("PRICES_UPDATED", RefreshSoon)
  VS.On("SCAN_CHANGED", function()
    if panel:IsShown() then
      RefreshUpdateButton()
    end
  end)

  -- item names and icons arrive from the server a moment after they're first asked for
  panel:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  panel:SetScript("OnEvent", RefreshSoon)

  panel:SetScript("OnShow", function()
    for _, itemID in ipairs(Favor.ItemIDs()) do
      if C_Item.RequestLoadItemDataByID and not C_Item.GetItemInfo(itemID) then
        C_Item.RequestLoadItemDataByID(itemID)
      end
    end
    RefreshUpdateButton()
    Refresh()
  end)

  panel:Hide()
  return panel
end
