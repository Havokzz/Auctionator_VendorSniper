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

function UI.TimeAgo(seconds)
  if seconds < 60 then
    return "just now"
  elseif seconds < 3600 then
    return ("%d min ago"):format(math.floor(seconds / 60))
  end
  return ("%dh %dm ago"):format(math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
end
