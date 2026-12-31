local _, VS = ...

-- Small helpers for building frames.

VS.UI = {}
local UI = VS.UI

function UI.Button(parent, text, width, height)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(width, height or 22)
  button:SetText(text)
  return button
end

-- A flat dark button with a thin edge and centred text (Windup's style): the edge and text turn gold under
-- the mouse, grey while disabled, and the text dips while held. A plain Button, not UIPanelButtonTemplate:
-- SetText writes to its own font string (GetFontString and SetNormalFontObject don't apply).
-- Used in our own windows; the auction house tabs keep the game's buttons, like Auctionator's beside them.
function UI.FlatButton(parent, text, width, height)
  local button = CreateFrame("Button", nil, parent)
  button:SetSize(width, height or 22)
  local edge = button:CreateTexture(nil, "BACKGROUND")
  edge:SetAllPoints()
  local backing = button:CreateTexture(nil, "BORDER")
  backing:SetColorTexture(0.06, 0.06, 0.06, 1)
  backing:SetPoint("TOPLEFT", 1, -1)
  backing:SetPoint("BOTTOMRIGHT", -1, 1)
  local label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("CENTER", 0, 0)
  label:SetWordWrap(false)
  function button:SetText(value) label:SetText(value) end
  function button:GetText() return label:GetText() end

  -- kept from the enter and leave events: asking IsMouseOver as the mouse arrives can still say no at
  -- the button's very edge, which made the highlight come on late
  local hovered = false
  local function Look()
    if not button:IsEnabled() then
      edge:SetColorTexture(0.25, 0.25, 0.25, 1)
      label:SetTextColor(0.5, 0.5, 0.5)
    elseif hovered then
      edge:SetColorTexture(1, 0.82, 0, 0.8)
      label:SetTextColor(1, 0.82, 0)
    else
      edge:SetColorTexture(0.4, 0.4, 0.4, 1)
      label:SetTextColor(1, 1, 1)
    end
  end
  button:SetScript("OnEnter", function() hovered = true Look() end)
  button:SetScript("OnLeave", function() hovered = false Look() end)
  button:SetScript("OnHide", function() hovered = false end)
  button:SetScript("OnEnable", Look)
  button:SetScript("OnDisable", Look)
  button:SetScript("OnShow", Look)
  button:SetScript("OnMouseDown", function()
    if button:IsEnabled() then
      label:SetPoint("CENTER", 1, -1)
    end
  end)
  button:SetScript("OnMouseUp", function() label:SetPoint("CENTER", 0, 0) end)
  button:SetText(text)
  Look()
  return button
end

function UI.Text(parent, font, justify)
  local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
  text:SetJustifyH(justify or "LEFT")
  text:SetWordWrap(false)
  return text
end

function UI.Background(frame, r, g, b, a)
  local texture = frame:CreateTexture(nil, "BACKGROUND")
  texture:SetAllPoints()
  texture:SetColorTexture(r or 0, g or 0, b or 0, a or 0.35)
  return texture
end

-- The area of the auction house window our tabs use: below the title bar, above the bottom edge.
function UI.AnchorInAuctionHouse(frame)
  frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 10, -28)
  frame:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -8, 28)
end

-- A window with text to copy (Ctrl+A, Ctrl+C), e.g. a log for a bug report. The text is selected when it
-- opens; typing in it doesn't change it.
local copyBox

function UI.ShowCopyBox(title, text)
  if not copyBox then
    copyBox = CreateFrame("Frame", "VendorSniperCopyBox", UIParent, "BasicFrameTemplateWithInset")
    copyBox:SetSize(620, 420)
    copyBox:SetPoint("CENTER")
    copyBox:SetFrameStrata("DIALOG")
    copyBox:EnableMouse(true)
    copyBox:SetMovable(true)
    copyBox:RegisterForDrag("LeftButton")
    copyBox:SetScript("OnDragStart", copyBox.StartMoving)
    copyBox:SetScript("OnDragStop", copyBox.StopMovingOrSizing)
    tinsert(UISpecialFrames, copyBox:GetName()) -- Escape closes it
    copyBox.title = copyBox.TitleText or copyBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not copyBox.TitleText then
      copyBox.title:SetPoint("TOP", 0, -5)
    end
    local hint = UI.Text(copyBox, "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 14, -30)
    hint:SetText("Press Ctrl+C to copy it all, then paste it where you're reporting the problem.")

    local scroll = CreateFrame("ScrollFrame", nil, copyBox, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -50)
    scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:SetFontObject("GameFontHighlightSmall")
    edit:SetWidth(560)
    edit:SetScript("OnEscapePressed", function()
      copyBox:Hide()
    end)
    edit:SetScript("OnTextChanged", function(self, userInput)
      if userInput then -- read-only: put the text back
        self:SetText(copyBox.text or "")
        self:HighlightText()
      end
    end)
    scroll:SetScrollChild(edit)
    copyBox.edit = edit
  end
  copyBox.title:SetText(title)
  copyBox.text = text
  copyBox:Show()
  copyBox.edit:SetText(text)
  copyBox.edit:SetFocus()
  copyBox.edit:HighlightText()
end

-- A small window that asks for a name, or (no opts.value) only to confirm. opts: title, text (what's asked),
-- value (the box's starting text), maxLetters, accept (the OK button's text), OnAccept(text) = true when done,
-- or false and why not (shown in red, and the window stays open). Enter is OK, Escape cancels.
local askBox

function UI.Ask(opts)
  if not askBox then
    askBox = CreateFrame("Frame", "VendorSniperAskBox", UIParent, "BasicFrameTemplateWithInset")
    askBox:SetSize(340, 150)
    askBox:SetPoint("CENTER", 0, 120)
    askBox:SetFrameStrata("DIALOG")
    askBox:SetToplevel(true)
    askBox:EnableMouse(true)
    askBox:SetMovable(true)
    askBox:RegisterForDrag("LeftButton")
    askBox:SetScript("OnDragStart", askBox.StartMoving)
    askBox:SetScript("OnDragStop", askBox.StopMovingOrSizing)
    tinsert(UISpecialFrames, askBox:GetName()) -- Escape closes it
    askBox.title = askBox.TitleText or askBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not askBox.TitleText then
      askBox.title:SetPoint("TOP", 0, -5)
    end
    local text = UI.Text(askBox, "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 16, -34)
    text:SetPoint("TOPRIGHT", -16, -34)
    text:SetWordWrap(true)
    askBox.text = text
    local edit = CreateFrame("EditBox", nil, askBox, "InputBoxTemplate")
    edit:SetSize(296, 20)
    edit:SetPoint("TOPLEFT", 22, -68)
    edit:SetAutoFocus(false)
    askBox.edit = edit
    local why = UI.Text(askBox, "GameFontRedSmall")
    why:SetPoint("TOPLEFT", 16, -94)
    why:SetPoint("TOPRIGHT", -16, -94)
    askBox.why = why
    local ok = UI.Button(askBox, OKAY, 110, 22)
    ok:SetPoint("BOTTOMRIGHT", askBox, "BOTTOM", -4, 12)
    askBox.ok = ok
    local cancel = UI.Button(askBox, CANCEL, 110, 22)
    cancel:SetPoint("BOTTOMLEFT", askBox, "BOTTOM", 4, 12)
    local function Accept()
      local done, reason = askBox.OnAccept(askBox.edit:IsShown() and strtrim(askBox.edit:GetText() or "") or nil)
      if done then
        askBox:Hide()
      else
        why:SetText(reason or "")
      end
    end
    ok:SetScript("OnClick", Accept)
    cancel:SetScript("OnClick", function()
      askBox:Hide()
    end)
    edit:SetScript("OnEnterPressed", Accept)
    edit:SetScript("OnEscapePressed", function()
      askBox:Hide()
    end)
    edit:SetScript("OnTextChanged", function(_, userInput)
      if userInput then
        why:SetText("")
      end
    end)
  end
  askBox.title:SetText(opts.title or "")
  askBox.text:SetText(opts.text or "")
  askBox.why:SetText("")
  askBox.ok:SetText(opts.accept or OKAY)
  askBox.OnAccept = opts.OnAccept
  askBox:Show()
  askBox:Raise()
  if opts.value then
    askBox.edit:SetMaxLetters(opts.maxLetters or 0)
    askBox.edit:SetText(opts.value)
    askBox.edit:Show()
    askBox.edit:SetFocus()
    askBox.edit:HighlightText()
  else
    askBox.edit:Hide()
    askBox.edit:ClearFocus()
  end
end

-- A text that turns into an edit box when clicked: type a value, Enter saves it, Escape cancels.
-- opts: font and hoverFont of the text, side ("LEFT" or "RIGHT": where the box lines up with the text),
-- label (beside the box), boxWidth, current() = the box's starting text, save(text) = true when it was
-- saved (false keeps the box open), tooltip(), called to fill the GameTooltip. The text gets an underline
-- (gold under the mouse) so it reads as something to click.
function UI.ClickToEdit(panel, text, opts)
  local edit = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
  edit:SetSize(opts.boxWidth, 20)
  edit:SetAutoFocus(false)
  edit:SetMaxLetters(16)
  edit:Hide()
  local label = UI.Text(panel, "GameFontNormalSmall", opts.side)
  label:SetText(opts.label)
  label:Hide()
  if opts.side == "RIGHT" then
    edit:SetPoint("RIGHT", text, "RIGHT", 0, 0)
    label:SetPoint("RIGHT", edit, "LEFT", -8, 0)
  else
    label:SetPoint("LEFT", text, "LEFT", 0, 0)
    edit:SetPoint("LEFT", label, "RIGHT", 12, 0) -- the box's border reaches 5 px left of it
  end
  local button = CreateFrame("Button", nil, panel)
  button:SetAllPoints(text)
  local underline = button:CreateTexture(nil, "OVERLAY")
  underline:SetColorTexture(1, 1, 1, 0.35)
  underline:SetHeight(1)
  underline:SetPoint("BOTTOMLEFT", text, "BOTTOMLEFT", 0, -1)
  underline:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", 0, -1)
  local control = { editing = false }
  local function StopEditing()
    control.editing = false
    edit:ClearFocus()
    edit:Hide()
    label:Hide()
    text:Show()
    underline:Show()
  end
  edit:SetScript("OnEnterPressed", function(self)
    if opts.save(self:GetText()) then
      StopEditing()
    else
      self:HighlightText()
    end
  end)
  edit:SetScript("OnEscapePressed", StopEditing)
  edit:SetScript("OnEditFocusLost", StopEditing)
  button:SetScript("OnClick", function()
    control.editing = true
    text:Hide()
    underline:Hide()
    label:Show()
    edit:SetText(opts.current())
    edit:Show()
    edit:SetFocus()
    edit:HighlightText()
  end)
  button:SetScript("OnEnter", function(self)
    text:SetFontObject(opts.hoverFont)
    underline:SetColorTexture(1, 0.82, 0, 0.9)
    GameTooltip:SetOwner(self, opts.side == "RIGHT" and "ANCHOR_BOTTOMLEFT" or "ANCHOR_BOTTOMRIGHT")
    opts.tooltip()
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function()
    text:SetFontObject(opts.font)
    underline:SetColorTexture(1, 1, 1, 0.35)
    GameTooltip:Hide()
  end)
  return control
end

-- A tab that holds several views, switched with buttons at the left of its top bar (Writs & Favor),
-- so the row of tabs stays short. views = { { key, label, width, title, create(parent) } }; the
-- view shown last is kept in VendorSniperDB[setting]. Each view's own top bar starts at parent.leftInset, right of
-- the buttons. host.Show(key) shows a view.
function UI.CreateViewHost(parent, frameName, views, setting)
  local host = CreateFrame("Frame", frameName, parent)
  UI.AnchorInAuctionHouse(host)
  local x = 58 -- right of the character portrait in the auction house's top-left corner
  for _, view in ipairs(views) do
    local button = UI.FlatButton(host, view.label, view.width, 22)
    button:SetPoint("TOPLEFT", x, -6)
    -- a gold bar under the view that's shown
    button.mark = button:CreateTexture(nil, "OVERLAY")
    button.mark:SetColorTexture(1, 0.82, 0, 1)
    button.mark:SetHeight(2)
    button.mark:SetPoint("BOTTOMLEFT", 1, 1)
    button.mark:SetPoint("BOTTOMRIGHT", -1, 1)
    view.button = button
    x = x + view.width + 4
  end
  host.leftInset = x + 10
  for _, view in ipairs(views) do
    view.panel = view.create(host)
    view.panel:ClearAllPoints()
    view.panel:SetAllPoints(host)
  end

  local function Title(view)
    if host:IsVisible() and AuctionHouseFrame and AuctionHouseFrame.SetTitle then
      AuctionHouseFrame:SetTitle(view.title)
    end
  end
  function host.Show(key)
    local shown = views[1]
    for _, view in ipairs(views) do
      if view.key == key then
        shown = view
      end
    end
    VendorSniperDB[setting] = shown.key
    for _, view in ipairs(views) do
      view.panel:SetShown(view == shown)
      view.button.mark:SetShown(view == shown)
    end
    Title(shown)
  end
  for _, view in ipairs(views) do
    view.button:SetFrameLevel(host:GetFrameLevel() + 50) -- above the views' own frames
    view.button:SetScript("OnClick", function()
      host.Show(view.key)
      if PlaySound and SOUNDKIT then
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
      end
    end)
  end
  host:SetScript("OnShow", function()
    host.Show(VendorSniperDB[setting])
  end)
  -- hidden themselves too, so views that recalculate while they're shown stop when another tab is
  host:SetScript("OnHide", function()
    for _, view in ipairs(views) do
      view.panel:Hide()
    end
  end)
  -- the title of the view that's shown (the tab row sets one for the whole tab, then calls this)
  function host.RefreshTitle()
    for _, view in ipairs(views) do
      if view.key == VendorSniperDB[setting] then
        Title(view)
      end
    end
  end
  host:Hide()
  return host
end

-- "just now", "35 min ago", then only the hours ("16h ago"), then only the days ("2d ago").
function UI.TimeAgo(seconds)
  if seconds < 60 then
    return "just now"
  elseif seconds < 3600 then
    return ("%d min ago"):format(math.floor(seconds / 60))
  elseif seconds < 86400 then
    return ("%dh ago"):format(math.floor(seconds / 3600))
  end
  return ("%dd ago"):format(math.floor(seconds / 86400))
end

-- Money for a list's narrow column: from 10g up without the copper, rounded to the nearest silver.
local NO_COPPER_FROM = 10 * 10000

function UI.ListMoney(copper)
  if math.abs(copper) >= NO_COPPER_FROM then
    copper = math.floor(copper / 100 + 0.5) * 100
  end
  return VS.FormatMoney(copper)
end

-- Item tooltips in the lists ----------------------------------------------------------------------

local SELECT_FOR_STATS = "Select this item to load its stats."

-- For a version whose stats we don't know (Gear.VersionLinkFor), the auction group's tooltip says "Items in this
-- group may vary in stats and appearance...": that line, near the top, says how to load them instead (else the
-- note goes at the end).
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

-- Fills GameTooltip with a deal's item. A random-suffix version ("of the Eagle"): its own link, with its stats
-- (Gear.VersionLinkFor). For one our table doesn't have, until a search brings its link: the auction group's
-- tooltip, saying to select it.
function UI.SetDealTooltip(deal)
  local key = deal.itemKey
  local suffix = key and key.itemSuffix or 0
  if suffix ~= 0 then
    local link, item = VS.Gear.VersionLinkFor(key)
    link = link or item
    if link and pcall(GameTooltip.SetHyperlink, GameTooltip, link) then
      return
    end
  end
  if suffix == 0 or not (GameTooltip.SetItemKey
    and pcall(GameTooltip.SetItemKey, GameTooltip, key.itemID, key.itemLevel or 0, suffix)) then
    if deal.link then
      GameTooltip:SetHyperlink(deal.link)
    else
      GameTooltip:SetItemByID(deal.itemID)
    end
  end
  if suffix ~= 0 then
    ShowSelectForStats()
  end
end
