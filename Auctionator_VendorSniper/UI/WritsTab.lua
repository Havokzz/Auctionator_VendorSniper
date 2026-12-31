local _, VS = ...

-- The "Craftsman's Writs" tab: every known writ order, sorted by what a point of reputation costs once the
-- Coin Pouch is counted (Writs.lua).

local UI = VS.UI
local Writs = VS.Writs

local ROW_HEIGHT = 20
local STALE_DAYS = 2 -- order prices at least this old are greyed out

-- Columns, anchored from the right edge
local COLUMNS = {
  { key = "perRep", header = "Per rep", width = 70, right = -8, sort = "perRep" },
  { key = "cost", header = "Net cost", width = 80, right = -82 },
  { key = "coin", header = "Coin", width = 56, right = -166 },
  { key = "item", header = "Item", width = 104, right = -226 },
  { key = "order", header = "Order", width = 80, right = -334 },
  { key = "rep", header = "Rep", width = 30, right = -418 },
  { key = "zone", header = "Zone", width = 112, right = -452, sort = "zone" },
}
local NAME_RIGHT = -568
local TIER_LETTER = { journeyman = "J", expert = "E", artisan = "A" }
-- the tier letter in the item quality colours, from low to high: green, blue, purple
local TIER_COLOR = { journeyman = "|cff1eff00", expert = "|cff0070dd", artisan = "|cffa335ee" }

local GREY = "|cff808080"
local GREEN, RED = "|cff40ff40", "|cffff5050"

local function Money(value)
  return value and VS.FormatMoney(value) or "?"
end

-- Gold per reputation point; below 0 the coin pays for more than the goods, so it earns gold.
local function PerRep(value, color)
  local copper = math.floor(value + 0.5)
  if copper < 0 then
    return GREEN .. "+" .. VS.FormatMoney(-copper) .. "|r"
  end
  return color .. VS.FormatMoney(copper) .. "|r"
end

-- Sorting by a clickable column header (VendorSniperDB.writsSort = { key, descending }): the cost per
-- reputation (the default), or the zone, so every order for one zone can be bought together (cheapest per
-- reputation first within a zone). Orders this character has done always go last.
local function PerRepValue(row)
  return row.perRep or (row.ownPerRep and row.ownPerRep + 1e12) -- "*" rows after the ones with an order price
end

local function SortRows(rows)
  local sort = VendorSniperDB.writsSort or {}
  local key, descending = sort.key or "perRep", sort.descending
  table.sort(rows, function(a, b)
    if a.done ~= b.done then
      return b.done
    end
    if key == "zone" and a.zone ~= b.zone then
      if (a.zone ~= nil) ~= (b.zone ~= nil) then
        return a.zone ~= nil
      end
      if descending then
        return a.zone > b.zone
      end
      return a.zone < b.zone
    end
    local x, y = PerRepValue(a), PerRepValue(b)
    if (x ~= nil) ~= (y ~= nil) then
      return x ~= nil
    end
    if x and x ~= y then
      if descending and key == "perRep" then
        return x > y
      end
      return x < y
    end
    return a.name < b.name
  end)
  return rows
end

-- Money you pay in red, money you get back in green (with a +).
local function Net(copper)
  if copper < 0 then
    return GREEN .. "+" .. VS.FormatMoney(-copper) .. "|r"
  end
  return RED .. VS.FormatMoney(copper) .. "|r"
end

-- Rows -------------------------------------------------------------------------------------------

local function ShowRowTooltip(row)
  local data = row.data
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText(("%s order: %s%s"):format(data.tierLabel, data.amount > 1 and (data.amount .. " ") or "",
    data.name))
  GameTooltip:AddDoubleLine("Deliver to", ("%s, %s"):format(data.customer or "?", data.zone or "zone not known"),
    1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine("Reputation", data.rep, 1, 1, 1, 1, 1, 1)
  GameTooltip:AddLine(" ")
  local orderText = GREY .. "not seen|r"
  if data.order then
    orderText = RED .. Money(data.order) .. "|r" .. (data.age and (" (%dd ago)"):format(data.age) or "")
  end
  GameTooltip:AddDoubleLine("The order on the auction house", orderText, 1, 1, 1, 1, 1, 1)
  if data.item then
    local via = data.via == "craft" and "crafted by you" or data.via
    GameTooltip:AddDoubleLine(("%d %s (%s)"):format(data.amount, data.name, via), RED .. Money(data.item) .. "|r",
      1, 1, 1, 1, 1, 1)
  elseif not data.itemID then
    GameTooltip:AddLine("Item not known yet: Update prices (a scan) teaches the add-on what's on sale.", 1, 0.5, 0.5,
      true)
  else
    GameTooltip:AddLine("No price for the item yet.", 1, 0.5, 0.5)
  end
  GameTooltip:AddDoubleLine("Coin Pouch (about)", GREEN .. "+" .. Money(data.coin) .. "|r", 1, 1, 1, 1, 1, 1)
  GameTooltip:AddLine(" ")
  if data.perRep then
    GameTooltip:AddDoubleLine(("Per reputation (%s / %d)"):format(Net(data.cost), data.rep),
      PerRep(data.perRep, RED), 1, 0.82, 0, 1, 1, 1)
  end
  if data.ownPerRep then
    GameTooltip:AddDoubleLine("With an order you already have", PerRep(data.ownPerRep, RED), 1, 1, 1, 1, 1, 1)
  end
  if data.done then
    GameTooltip:AddLine("This character has done this order already: it gives nothing again.", 1, 0.5, 0.5, true)
  else
    GameTooltip:AddLine("Each order counts once per character.", 0.6, 0.6, 0.6)
  end
  GameTooltip:AddLine("Click to search the order and the item in Auctionator's Shopping tab.", 0.6, 0.8, 1, true)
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
      Writs.Search(self.data)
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
  row:SetAlpha(data.done and 0.4 or 1)
  row.icon:SetTexture(data.itemID and C_Item.GetItemIconByID(data.itemID) or C_Item.GetItemIconByID(data.orderID))
  local amount = data.amount > 1 and (data.amount .. " ") or ""
  row.name:SetText(("%s%s|r %s%s"):format(TIER_COLOR[data.tier], TIER_LETTER[data.tier], amount, data.name))
  row.zone:SetText(data.zone or (GREY .. "?|r"))
  row.rep:SetText(data.rep)
  if data.order then
    row.order:SetText(((data.age or 0) >= STALE_DAYS and GREY or "") .. VS.FormatMoney(data.order) .. "|r")
  else
    row.order:SetText(GREY .. "not seen|r")
  end
  if data.item then
    row.item:SetText(VS.FormatMoney(data.item) .. (data.via == "craft" and (GREY .. " (c)|r")
      or data.via == "vendor" and (GREY .. " (v)|r") or ""))
  else
    row.item:SetText(GREY .. (data.itemID and "?" or "not known") .. "|r")
  end
  row.coin:SetText(GREEN .. VS.FormatMoney(data.coin) .. "|r")
  if data.cost then
    local earns = data.cost < 0 and (GREEN .. "+" .. VS.FormatMoney(-data.cost) .. "|r")
    row.cost:SetText(earns or VS.FormatMoney(data.cost))
  else
    row.cost:SetText(GREY .. "?|r")
  end
  if data.done then
    row.perRep:SetText(GREY .. "done|r")
  elseif data.perRep then
    row.perRep:SetText(PerRep(data.perRep, ""))
  elseif data.ownPerRep then
    -- no order price: per reputation with an order you already have
    row.perRep:SetText(PerRep(data.ownPerRep, GREY) .. GREY .. "*|r")
  else
    row.perRep:SetText(GREY .. "?|r")
  end
end

-- The tab ----------------------------------------------------------------------------------------

function UI.CreateWritsTab(parent)
  local panel = CreateFrame("Frame", "VendorSniperWritsTab", parent)
  UI.AnchorInAuctionHouse(panel)

  local updateButton = UI.Button(panel, "Update prices", 130, 24)
  updateButton:SetPoint("TOPRIGHT", -8, -4)
  updateButton:SetScript("OnClick", function()
    VS.Scan.Toggle()
  end)
  updateButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Update prices")
    GameTooltip:AddLine("Scans the whole auction house (a few seconds, no cooldown) so Auctionator has today's"
      .. " prices for every order and item, and so the add-on learns the items the orders ask for. Keep the"
      .. " auction house open until it reaches 95%.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  updateButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  local intro = UI.Text(panel, "GameFontHighlightSmall")
  intro:SetPoint("TOPLEFT", parent.leftInset or 58, -6) -- right of the Writs/Merchant's Favor switch
  intro:SetPoint("RIGHT", updateButton, "LEFT", -10, 0)
  intro:SetWordWrap(true)
  intro:SetText("The cheapest supply faction reputation: the order and its item, minus the Coin Pouch. Each"
    .. " order counts once per character.")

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

  local headerName = UI.Text(panel, "GameFontNormalSmall")
  headerName:SetPoint("TOPLEFT", 30, -38)
  headerName:SetText("Order")
  local Refresh -- defined below
  local sortHeaders = {}
  local function UpdateHeaders()
    local sort = VendorSniperDB.writsSort or {}
    for key, header in pairs(sortHeaders) do
      if (sort.key or "perRep") == key then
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
      -- click to sort by this column; click again to reverse
      local button = CreateFrame("Button", nil, panel)
      button:SetAllPoints(header)
      button.text, button.label = header, column.header
      sortHeaders[column.sort] = button
      button:SetScript("OnClick", function()
        local sort = VendorSniperDB.writsSort or {}
        if (sort.key or "perRep") == column.sort then
          sort.descending = not sort.descending
        else
          sort.key, sort.descending = column.sort, false
        end
        VendorSniperDB.writsSort = sort
        UpdateHeaders()
        Refresh()
      end)
      button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if column.sort == "zone" then
          GameTooltip:SetText("Click to group the orders by zone, so you can buy a zone's orders together;"
            .. " again to reverse.", 1, 1, 1, 1, true)
        else
          GameTooltip:SetText("Click to sort by " .. column.header:lower() .. "; again to reverse.")
        end
        GameTooltip:Show()
      end)
      button:SetScript("OnLeave", GameTooltip_Hide)
    end
  end
  UpdateHeaders()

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

  local hint = UI.Text(panel, "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 4, 6)
  hint:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
  hint:SetWordWrap(true)
  hint:SetText("J/E/A = Journeyman/Expert/Artisan. Item: (c) crafted by you, (v) from a vendor. Green + = the coin"
    .. " pays more than it costs. * No order seen: per rep with an order you already have. Faded: done already.")

  function Refresh()
    scrollBox:SetDataProvider(CreateDataProvider(SortRows(Writs.GetRows())), ScrollBoxConstants.RetainScrollPosition)
  end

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

  panel:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  panel:RegisterEvent("QUEST_TURNED_IN") -- a finished order moves down as done
  panel:SetScript("OnEvent", RefreshSoon)

  panel:SetScript("OnShow", function()
    for _, itemID in ipairs(Writs.ItemsToLoad()) do
      if C_Item.RequestLoadItemDataByID and not C_Item.GetItemInfo(itemID) then
        C_Item.RequestLoadItemDataByID(itemID)
      end
    end
    VS.Crafting.LoadItems()
    RefreshUpdateButton()
    Refresh()
  end)

  panel:Hide()
  return panel
end
