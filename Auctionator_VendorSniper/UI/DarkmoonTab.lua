local _, VS = ...

-- The "Darkmoon" tab: every Darkmoon Faire turn-in item ranked by what a Darkmoon Prize Ticket costs from the
-- auction house (Darkmoon.lua). Milestone 1 of the handover: the ranked table.

local UI = VS.UI
local Darkmoon = VS.Darkmoon

local ROW_HEIGHT = 20
local STALE_DAYS = 2 -- prices at least this old are greyed out

-- Columns, anchored from the right edge
local COLUMNS = {
  { key = "perTicket", header = "Per ticket", width = 80, right = -8 },
  { key = "tickets", header = "Tickets", width = 46, right = -92 },
  { key = "perTurnIn", header = "Per turn-in", width = 90, right = -142 },
  { key = "unit", header = "Each", width = 80, right = -236 },
  { key = "age", header = "Age", width = 26, right = -320 },
  { key = "qty", header = "Qty", width = 30, right = -350 },
  { key = "tier", header = "Tier", width = 30, right = -384 },
}
local NAME_RIGHT = -420

local GREY, GREEN, ORANGE = "|cff808080", "|cff40ff40", "|cffff9933"
local WHITE, GOLD, NPC = "|cffffffff", "|cffffd100", "|cff66ccff"
-- tiers in item quality colours, low to high (the plan's tier labels and item names)
local TIER_COLOR = { "|cffd8d8d8", "|cff1eff00", "|cff3c9dff", "|cffb366ff", "|cffff8000" }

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
  GameTooltip:AddDoubleLine("Darkmoon turn-in", ("tier %d, to %s"):format(data.tier, data.npc), 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine(("%d per turn-in"):format(data.qty), ("%d ticket%s"):format(data.tickets,
    data.tickets == 1 and "" or "s"), 1, 1, 1, 1, 1, 1)
  if data.unit then
    local source = data.buyer and ("vendor, %s"):format(VS.Prices.CharacterName(data.buyer)) or data.source
    local when = data.listedAt and (", " .. UI.TimeAgo(time() - data.listedAt) .. " ago")
      or (data.age and (", " .. data.age .. "d ago") or "")
    GameTooltip:AddDoubleLine(("Each (%s%s)"):format(source, when),
      Money(data.unit), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Per turn-in", Money(data.perTurnIn), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Per ticket", Money(math.floor(data.perTicket + 0.5)), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddLine("Estimate at the lowest price: buying many takes the dearer listings too.", 0.6, 0.6, 0.6,
      true)
  else
    GameTooltip:AddLine(data.noneListed and "None listed right now." or "No price data: press Update prices.", 1,
      0.5, 0.5)
  end
  if data.lock then
    GameTooltip:AddLine(data.lock, 1, 0.31, 0.31, true)
  end
  if data.unverified then
    GameTooltip:AddLine("Unconfirmed: one Forever database says this no longer pays tickets. Hand one in to check.",
      1, 0.6, 0.2, true)
  end
  if data.best then
    GameTooltip:AddLine("The cheapest tickets this character can get.", 0.25, 1, 0.25)
  end
  GameTooltip:AddLine("Click to search it in Auctionator's Shopping tab.", 0.6, 0.8, 1)
  GameTooltip:Show()
end

local function BuildRow(row)
  row.vsBuilt = true
  row.best = row:CreateTexture(nil, "BACKGROUND")
  row.best:SetAllPoints()
  row.best:SetColorTexture(0.25, 1, 0.25, 0.12)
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
      Darkmoon.Search(self.data)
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
  row.best:SetShown(data.best == true)
  row.icon:SetTexture(C_Item.GetItemIconByID(data.itemID))
  local name = ItemName(data.itemID)
  if data.unverified then
    name = name .. ORANGE .. " (?)|r"
  end
  row.name:SetText(data.lock and (GREY .. name .. "|r") or name)
  row.tier:SetText(data.tier)
  row.qty:SetText(data.qty)
  row.tickets:SetText(data.tickets)
  if data.listedAt then
    local minutes = math.floor((time() - data.listedAt) / 60)
    row.age:SetText(minutes < 1 and "now" or (minutes < 60 and (minutes .. "m") or (GREY .. math.floor(minutes / 60)
      .. "h|r")))
  else
    row.age:SetText(data.age and ((data.age >= STALE_DAYS and GREY or "") .. data.age .. "d|r") or "")
  end
  if data.unit then
    row.unit:SetText(VS.FormatMoney(data.unit))
    row.perTurnIn:SetText(VS.FormatMoney(data.perTurnIn))
    local perTicket = VS.FormatMoney(math.floor(data.perTicket + 0.5))
    row.perTicket:SetText(data.best and (GREEN .. perTicket .. "|r") or perTicket)
  else
    local none = data.noneListed and "None listed" or "No data"
    row.unit:SetText(GREY .. none .. "|r")
    row.perTurnIn:SetText("")
    row.perTicket:SetText(GREY .. none .. "|r")
  end
  -- locked rows: greyed out, apart from the reason in the tooltip
  local alpha = data.lock and 0.45 or 1
  for _, column in ipairs(COLUMNS) do
    row[column.key]:SetAlpha(alpha)
  end
  row.icon:SetAlpha(alpha)
  row.icon:SetDesaturated(data.lock ~= nil)
end

-- The tab ----------------------------------------------------------------------------------------

-- "Mon 4 Jan"
local function Day(stamp)
  return ("%s %d %s"):format(date("%a", stamp), date("*t", stamp).day, date("%b", stamp))
end

-- When it closes: "end of Sun 13 Dec" for midnight, else "Mon 14 Dec, 04:00".
local function Closes(stamp)
  local t = date("*t", stamp)
  if t.hour == 0 and t.min == 0 then
    return "end of " .. Day(stamp - 60)
  end
  return ("%s, %s"):format(Day(stamp), date("%H:%M", stamp))
end

-- Time from now until a timestamp: "2d 5h", "12h", or minutes only under an hour ("35m").
local function Left(stamp)
  local seconds = math.max(0, stamp - VS.Darkmoon.Now())
  local days, hours = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600)
  if days > 0 then
    return ("%dd %dh"):format(days, hours)
  elseif hours > 0 then
    return ("%dh"):format(hours)
  end
  return ("%dm"):format(math.floor(seconds / 60))
end

-- One short line on the Faire: open where until when, setting up, or when and where the next one is.
local function FaireText()
  local ok, status = pcall(VS.Darkmoon.FaireStatus)
  if not ok or not status then
    return nil
  end
  if status.state == "open" then
    -- the time left: orange under a day, red under an hour (the rest of the line stays green)
    local seconds = status.closes - VS.Darkmoon.Now()
    local colour = seconds < 3600 and "|cffff5050" or seconds < 86400 and "|cffff9900" or "|cff40ff40"
    return ("|cff40ff40Faire open in %s until %s (|r%s%s left|r|cff40ff40).|r"):format(status.place,
      Closes(status.closes), colour, Left(status.closes))
  elseif status.state == "setup" then
    return ("|cffffd100Faire setting up in %s, opens %s (in %s).|r"):format(status.place, Day(status.opens),
      Left(status.opens))
  end
  return ("|cffff5050Faire isn't up. Next: %s, %s (in %s).|r"):format(status.next.place, Day(status.next.opens),
    Left(status.next.opens))
end

function UI.CreateDarkmoonTab(parent)
  local panel = CreateFrame("Frame", "VendorSniperDarkmoonTab", parent)
  UI.AnchorInAuctionHouse(panel)

  -- Update prices: searches just the turn-in items (about a second each), not the whole auction house. The
  -- table shows their cheapest listing, and the plan is priced from the listings (a neck takes hundreds:
  -- the cheap ones run out) and never buys more than is on sale.
  local updateButton = UI.Button(panel, "Update prices", 130, 24)
  updateButton:SetPoint("TOPRIGHT", -8, -4)
  local Refresh -- defined below
  local function RefreshUpdateButton()
    local running, done, total = Darkmoon.CheckStatus()
    updateButton:SetText(running and ("Checking %d/%d"):format(done, total) or "Update prices")
    updateButton:SetEnabled(not running and not VS.Scan.IsBusy())
  end
  updateButton:SetScript("OnClick", function()
    Darkmoon.CheckListings(Darkmoon.ItemIDs(), function()
      RefreshUpdateButton()
      Refresh()
    end)
    RefreshUpdateButton()
  end)
  updateButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Update prices")
    GameTooltip:AddLine("Searches just the Darkmoon turn-in items (about a second each, not a whole scan). The"
      .. " table then shows each one's cheapest listing, and the plan is priced from everything listed, so big"
      .. " buys count the dearer listings too and never more than is on sale.", 1, 1, 1, true)
    local age = Darkmoon.ListingsAge()
    if age then
      GameTooltip:AddLine("Last checked " .. UI.TimeAgo(time() - age) .. " ago.", 0.6, 0.8, 1)
    end
    GameTooltip:Show()
  end)
  updateButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  -- you: tickets held, Faire reputation, level
  -- the reputation bonus the planner uses: found on the character (Diplomat), or set here; click cycles
  -- Auto, 0, 2 ... 10%
  local bonusButton = UI.Button(panel, "", 140, 24)
  bonusButton:SetPoint("RIGHT", updateButton, "LEFT", -6, 0)
  bonusButton:SetScript("OnClick", function()
    local steps, current = Darkmoon.BONUS_STEPS, VendorSniperDB.repBonus
    current = current == -1 and 0 or current
    local nextValue
    if current == nil then
      nextValue = steps[1]
    else
      for i, value in ipairs(steps) do
        if value == current then
          nextValue = steps[i + 1] -- after the last: back to Auto (nil)
        end
      end
    end
    -- 0 is stored as -1 so "set to 0%" differs from Auto
    VendorSniperDB.repBonus = nextValue and (nextValue == 0 and -1 or nextValue) or nil
    Refresh()
  end)
  bonusButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Reputation bonus")
    GameTooltip:AddLine("The Diplomat legacy talent gives 2% more reputation a rank, so each turn-in gives more"
      .. " and every tier closes sooner. Auto reads it from this character's talent. Click to set it by hand"
      .. " if Auto gets it wrong.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  bonusButton:SetScript("OnLeave", GameTooltip_Hide)

  local summary = UI.Text(panel, "GameFontHighlightSmall")
  summary:SetPoint("TOPLEFT", 58, -6)
  summary:SetPoint("RIGHT", bonusButton, "LEFT", -10, 0)
  summary:SetWordWrap(true)


  local headerName = UI.Text(panel, "GameFontNormalSmall")
  headerName:SetPoint("TOPLEFT", 30, -38)
  headerName:SetText("Turn-in item")
  for _, column in ipairs(COLUMNS) do
    local header = UI.Text(panel, "GameFontNormalSmall", "RIGHT")
    header:SetWidth(column.width)
    header:SetPoint("TOPRIGHT", panel, "TOPRIGHT", column.right - 20, -38)
    header:SetText(column.header)
  end

  local listArea = CreateFrame("Frame", nil, panel)
  listArea:SetPoint("TOPLEFT", 0, -54)
  listArea:SetPoint("BOTTOMRIGHT", -20, 168) -- the goal planner sits below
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
  hint:SetText("Prices from Auctionator's last scan, at the lowest listing (an estimate: big buys cost more). Green ="
    .. " the cheapest tickets you can get. Grey = locked by level or reputation (see the tooltip). (?) = may no"
    .. " longer pay tickets.")

  -- goal planner (milestone 2) ----------------------------------------------------------------------
  -- VendorSniperDB.darkmoonPlan = { goal = "box" | "neck" | "custom", custom = tickets, voucher = true/nil }
  local function Settings()
    VendorSniperDB.darkmoonPlan = VendorSniperDB.darkmoonPlan or { goal = "neck" }
    return VendorSniperDB.darkmoonPlan
  end
  local planSteps = {} -- the shown plan's steps: { itemID, buy }
  local goalLabel = UI.Text(panel, "GameFontNormalSmall")
  goalLabel:SetPoint("TOPLEFT", listArea, "BOTTOMLEFT", 6, -10)
  goalLabel:SetText("Goal:")
  local goalButtons = {}
  local previous = goalLabel
  for _, goal in ipairs(Darkmoon.GOALS) do
    local button = UI.Button(panel, ("%s (%s)"):format(goal.label, BreakUpLargeNumbers and
      BreakUpLargeNumbers(goal.tickets) or goal.tickets), 124, 22)
    button:SetPoint("LEFT", previous, "RIGHT", 8, 0)
    button:SetScript("OnClick", function()
      Settings().goal = goal.key
      Refresh()
    end)
    goalButtons[goal.key] = button
    previous = button
  end
  local customLabel = UI.Text(panel, "GameFontHighlightSmall")
  customLabel:SetPoint("LEFT", previous, "RIGHT", 12, 0)
  customLabel:SetText("or")
  local customBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
  customBox:SetSize(60, 20)
  customBox:SetPoint("LEFT", customLabel, "RIGHT", 10, 0)
  customBox:SetAutoFocus(false)
  customBox:SetNumeric(true)
  customBox:SetMaxLetters(5)
  local customUnit = UI.Text(panel, "GameFontHighlightSmall")
  customUnit:SetPoint("LEFT", customBox, "RIGHT", 4, 0)
  customUnit:SetText("tickets")
  local function UseCustom(self)
    local value = tonumber(self:GetText())
    if value and value > 0 then
      Settings().goal, Settings().custom = "custom", value
    end
    self:ClearFocus()
    Refresh()
  end
  customBox:SetScript("OnEnterPressed", UseCustom)
  customBox:SetScript("OnEditFocusLost", function(self)
    if tonumber(self:GetText()) and tonumber(self:GetText()) > 0 then
      Settings().goal, Settings().custom = "custom", tonumber(self:GetText())
      Refresh()
    end
  end)
  customBox:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
  end)

  local voucher = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  voucher:SetSize(22, 22)
  voucher:SetPoint("LEFT", customUnit, "RIGHT", 14, 0)
  local voucherLabel = UI.Text(panel, "GameFontHighlightSmall")
  voucherLabel:SetPoint("LEFT", voucher, "RIGHT", 2, 0)
  voucherLabel:SetText(("%d-ticket voucher"):format(Darkmoon.VOUCHER))
  voucher:SetScript("OnClick", function(self)
    Settings().voucher = self:GetChecked() or nil
    Refresh()
  end)

  local planText = UI.Text(panel, "GameFontHighlightSmall")
  planText:SetPoint("TOPLEFT", goalLabel, "BOTTOMLEFT", 0, -12)
  planText:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
  planText:SetWordWrap(true)
  planText:SetJustifyV("TOP")
  planText:SetHeight(100)
  planText:SetSpacing(2)

  -- Search the whole plan in Auctionator's Shopping tab: every item still to buy, with its amount.
  local searchButton = UI.Button(panel, "Search the plan", 140, 22)

  -- the two plan buttons stand on the right of the plan, one above the other; the plan's text runs beside them
  searchButton:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
  searchButton:SetPoint("TOP", goalLabel, "BOTTOM", 0, -8)
  planText:SetPoint("RIGHT", searchButton, "LEFT", -10, 0)
  searchButton:SetScript("OnClick", function()
    if VS.Scan.IsReceiving() then
      VS.Print("wait until the scan reaches 95%, then click again (a search now would break the scan).")
      return
    end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.MultiSearchAdvanced) then
      VS.Print("Auctionator's search isn't available.")
      return
    end
    local terms = {}
    for _, step in ipairs(planSteps) do
      local name = C_Item.GetItemInfo(step.itemID)
      if name and step.buy > 0 then
        terms[#terms + 1] = { searchString = name, isExact = true, quantity = step.buy }
      end
    end
    if #terms == 0 then
      VS.Print("nothing to buy for this plan.")
      return
    end
    local ok, err = pcall(api.MultiSearchAdvanced, VS.callerID, terms)
    if not ok then
      VS.Print("Auctionator's search failed: %s", tostring(err))
    end
  end)
  searchButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Search the plan")
    GameTooltip:AddLine("Opens Auctionator's Shopping tab with every item the plan still needs you to buy, and"
      .. " how many.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  searchButton:SetScript("OnLeave", GameTooltip_Hide)

  local function Number(value)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(value) or tostring(value)
  end

  -- The plan text for the chosen goal, from the table's rows.
  local function PlanText(rows)
    wipe(planSteps)
    local settings = Settings()
    local goalTickets, goalInfo = settings.custom or 0, nil
    for _, goal in ipairs(Darkmoon.GOALS) do
      if goal.key == settings.goal then
        goalTickets, goalInfo = goal.tickets, goal
      end
    end
    for key, button in pairs(goalButtons) do
      button:SetAlpha(key == settings.goal and 1 or 0.6)
    end
    if settings.goal == "custom" and not customBox:HasFocus() then
      customBox:SetText(settings.custom and tostring(settings.custom) or "")
    end
    voucher:SetChecked(settings.voucher == true)
    if goalTickets <= 0 then
      return "Pick a goal, or type how many tickets you want."
    end
    local held = Darkmoon.Tickets() or 0
    local fromVoucher = settings.voucher and Darkmoon.VOUCHER or 0
    local need = goalTickets - held - fromVoucher
    local lines = {}
    local head = ("%sGoal|r %s%s|r tickets - %s held"):format(GOLD, WHITE, Number(goalTickets), Number(held))
    if fromVoucher > 0 then
      head = head .. (" - %d voucher"):format(fromVoucher)
    end
    head = head .. (" = %s%s to get|r"):format(GOLD, Number(math.max(0, need)))
    local level = UnitLevel("player") or 1
    if goalInfo and level < goalInfo.minLevel then
      head = head .. ("  |cffff9933(%s needs level %d to buy.)|r"):format(goalInfo.label, goalInfo.minLevel)
    end
    lines[1] = head
    if need <= 0 then
      lines[2] = GREEN .. "You already have enough.|r"
      return table.concat(lines, "\n")
    end
    -- Each tier's cost for any number of turn-ins: its cheapest usable item for that many, after what you already
    -- have, priced from its listings once checked (else at its lowest price). Worked out once per count.
    local candidates = {}
    for _, row in ipairs(rows) do
      if not row.unverified and level >= Darkmoon.TIERS[row.tier].minLevel
        and (row.unit or Darkmoon.listings[row.itemID]) then
        candidates[row.tier] = candidates[row.tier] or {}
        table.insert(candidates[row.tier], row)
      end
    end
    local owned, picks, costs = {}, {}, {}
    local function Owned(itemID)
      owned[itemID] = owned[itemID] or Darkmoon.Owned(itemID)
      return owned[itemID]
    end
    for tier = 1, 5 do
      if candidates[tier] then
        picks[tier] = {}
        costs[tier] = function(count)
          local known = picks[tier][count]
          if known ~= nil then
            return known and known.cost or nil
          end
          local pick = false
          for _, row in ipairs(candidates[tier]) do
            local needed = count * row.qty
            local have = math.min(needed, Owned(row.itemID))
            local buy = needed - have
            local itemCost, live
            if Darkmoon.listings[row.itemID] then
              itemCost, live = Darkmoon.ListedCost(row.itemID, buy), true
            elseif row.unit then
              itemCost = buy * row.unit
            end
            if itemCost and (not pick or itemCost < pick.cost) then
              pick = { cost = itemCost, row = row, needed = needed, have = have, buy = buy, live = live }
            end
          end
          picks[tier][count] = pick
          return pick and pick.cost or nil
        end
      end
    end
    local plan, why = Darkmoon.Solve(need, level, Darkmoon.Reputation(), costs, Darkmoon.RepPerTurnIn())
    if not plan then
      lines[2] = "|cffff5050No plan: " .. tostring(why) .. "|r"
      return table.concat(lines, "\n")
    end
    -- in ascending tier order: that's the order to hand them in (each one adds reputation). Items already in
    -- your bags or bank come off what to buy, and off the cost.
    local step, cost, liveSteps = 0, 0, 0
    for tier = 1, 5 do
      local count = plan.n[tier]
      if count > 0 then
        step = step + 1
        costs[tier](count)
        local pick = picks[tier][count]
        local row, needed, have, buy, stepCost = pick.row, pick.needed, pick.have, pick.buy, pick.cost
        liveSteps = liveSteps + (pick.live and 1 or 0)
        cost = cost + stepCost
        planSteps[#planSteps + 1] = { itemID = row.itemID, buy = buy }
        local color = TIER_COLOR[tier]
        local buyText
        if buy == 0 then
          buyText = ("%sall %s in your bags|r"):format(GREEN, Number(needed))
        elseif have > 0 then
          buyText = ("buy %s%s|r (+%s you have)"):format(WHITE, Number(buy), Number(have))
        else
          buyText = ("buy %s%s|r"):format(WHITE, Number(buy))
        end
        lines[#lines + 1] = ("%s%d.|r %sTier %d|r  %s%s|r: %s  ->  %s%d|r turn-in%s at %s%s|r  %s%s|r"):format(
          GOLD, step, color, tier, color, ItemName(row.itemID), buyText, WHITE, count, count == 1 and "" or "s",
          NPC, row.npc, GREY, stepCost > 0 and VS.FormatMoney(stepCost) or "free")
      end
    end
    local basis = "Estimate at the lowest price; Update prices for the real cost."
    if liveSteps == step then
      basis = ("Priced from the listings, checked %s ago."):format(UI.TimeAgo(time() - (Darkmoon.ListingsAge() or
        time())))
    elseif liveSteps > 0 then
      basis = "Partly from the listings, partly at the lowest price."
    end
    lines[#lines + 1] = ("%sTotal|r %s%s|r for %s%s|r tickets, %d left over.  %s(%s Hand in the lower tiers"
      .. " first.)|r"):format(GOLD, GREEN, VS.FormatMoney(cost), WHITE, Number(plan.tickets), plan.tickets - need,
      GREY, basis)
    return table.concat(lines, "\n")
  end

  local function RefreshSummary()
    local rep, standing = Darkmoon.Reputation()
    local tickets = Darkmoon.Tickets()
    local bonus, from = Darkmoon.RepBonus()
    bonus = math.max(0, bonus) -- -1 = set to 0%
    -- short, to fit the button: "Rep +10% (auto)", or "Rep +10%" when set by hand
    bonusButton:SetText(from == "set" and ("Rep +%d%%"):format(bonus) or ("Rep +%d%% (auto)"):format(bonus))
    local perTurnIn = Darkmoon.REP_PER_TURN_IN * (1 + bonus / 100)
    -- the Faire's status first, then yours
    local faire = FaireText()
    -- 100 x 1.1 isn't exactly 110 in floating point: show whole numbers without a decimal
    local whole = math.abs(perTurnIn - math.floor(perTurnIn + 0.5)) < 0.05
    summary:SetText((faire and (faire .. "\n") or "") .. ("You: %s ticket%s, rep %d%s, level %d, %s rep per"
      .. " turn-in%s."):format(tickets and tostring(tickets) or "?", tickets == 1 and "" or "s", rep,
      standing and (" (" .. standing .. ")") or "", UnitLevel("player") or 0,
      whole and ("%d"):format(math.floor(perTurnIn + 0.5)) or ("%.1f"):format(perTurnIn),
      from == "Diplomat" and (" (Diplomat +%d%%)"):format(bonus) or ""))
  end

  function Refresh()
    RefreshSummary()
    local rows = Darkmoon.GetRows()
    scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
    local ok, text = pcall(PlanText, rows)
    planText:SetText(ok and text or ("|cffff5050The planner hit an error: " .. tostring(text) .. "|r"))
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

  -- names and icons arrive a moment after they're asked for; tickets and reputation change on turn-ins
  panel:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  VS.SafeRegister(panel, "CURRENCY_DISPLAY_UPDATE")
  VS.SafeRegister(panel, "UPDATE_FACTION")
  VS.SafeRegister(panel, "PLAYER_LEVEL_UP")
  panel:RegisterEvent("BAG_UPDATE_DELAYED") -- items bought or handed in: the plan buys fewer
  VS.SafeRegister(panel, "CALENDAR_UPDATE_EVENT_LIST") -- the calendar loaded: it may name the Faire's place
  panel:SetScript("OnEvent", RefreshSoon)

  panel:SetScript("OnShow", function()
    for _, itemID in ipairs(Darkmoon.ItemIDs()) do
      if C_Item.RequestLoadItemDataByID and not C_Item.GetItemInfo(itemID) then
        C_Item.RequestLoadItemDataByID(itemID)
      end
    end
    VS.Darkmoon.LoadCalendar()
    RefreshUpdateButton()
    Refresh()
    -- the Faire's countdown: the summary line again every 30 seconds while the tab shows
    if not panel.countdown then
      panel.countdown = C_Timer.NewTicker(30, RefreshSummary)
    end
  end)
  panel:SetScript("OnHide", function()
    if panel.countdown then
      panel.countdown:Cancel()
      panel.countdown = nil
    end
  end)

  panel:Hide()
  return panel
end
