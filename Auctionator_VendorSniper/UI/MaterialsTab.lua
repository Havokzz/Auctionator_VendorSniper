local _, VS = ...

-- The "Mat Sniper" tab: a shopping list of materials with the most you'll pay per unit (and optionally how
-- many to buy per check). One button, or the Buy key binding, checks the list and then buys what's under
-- your price, one press per step (see Shop.lua). Items are added with the search bar: type a name and press
-- Enter, or Shift+click an item while the search bar has focus.

local UI = VS.UI
local Shop = VS.Shop

local ROWS = 14
local SEARCH_DELAY = 0.4      -- seconds after the last key before the search bar searches by itself
local SEARCH_MIN_LETTERS = 3
local ROW_HEIGHT = 22
local PROFILE_MENU_ROWS = 16  -- the Profile dropdown scrolls past this many rows (its 4 actions and divider count)
local GREY, GREEN, RED = "|cff808080", "|cff40ff40", "|cffff5050"

-- A price input like the game's own: a gold, a silver and a copper box, each with its coin. Tab and Enter
-- move to the next box; the price is saved once none of the three has focus (OnChanged(copper or nil)).
-- Silver and copper are wider than two digits need in the game's own font: with a wider one (a font add-on, another
-- language) the first digit was pushed out of a 24-wide box.
local COINS = {
  { key = "gold", width = 40, letters = 6, icon = "Interface\\MoneyFrame\\UI-GoldIcon" },
  { key = "silver", width = 32, letters = 2, icon = "Interface\\MoneyFrame\\UI-SilverIcon" },
  { key = "copper", width = 32, letters = 2, icon = "Interface\\MoneyFrame\\UI-CopperIcon" },
}

local function MoneyInput(parent, OnChanged)
  local input = CreateFrame("Frame", nil, parent)
  input:SetSize(165, 20)
  local boxes = {}

  function input:HasFocus()
    for _, box in ipairs(boxes) do
      if box:HasFocus() then
        return true
      end
    end
    return false
  end

  function input:GetCopper()
    local gold, silver, copper = tonumber(boxes[1]:GetText()), tonumber(boxes[2]:GetText()),
      tonumber(boxes[3]:GetText())
    if not gold and not silver and not copper then
      return nil
    end
    return (gold or 0) * 10000 + math.min(silver or 0, 99) * 100 + math.min(copper or 0, 99)
  end

  function input:SetCopper(copper)
    if not copper then
      for _, box in ipairs(boxes) do
        box:SetText("")
      end
      return
    end
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    -- empty rather than 0 in the bigger coins, so "3s 80c" doesn't read "0g 3s 80c"
    boxes[1]:SetText(gold > 0 and tostring(gold) or "")
    boxes[2]:SetText((gold > 0 or silver > 0) and tostring(silver) or "")
    boxes[3]:SetText(tostring(rest))
  end

  local function Commit()
    C_Timer.After(0, function() -- after the focus moved: still in one of the boxes means not done yet
      if not input:HasFocus() then
        OnChanged(input:GetCopper())
      end
    end)
  end

  local previous
  for i, coin in ipairs(COINS) do
    local box = CreateFrame("EditBox", nil, input, "InputBoxTemplate")
    box:SetSize(coin.width, 18)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(coin.letters)
    box:SetJustifyH("RIGHT")
    -- the digits ran into the box's right edge (a "1" was hard to see): room on the right, in the same font as
    -- every other box
    box:SetTextInsets(0, 6, 0, 0)
    if previous then
      box:SetPoint("LEFT", previous, "RIGHT", 8, 0)
    else
      box:SetPoint("LEFT", 6, 0)
    end
    local icon = input:CreateTexture(nil, "ARTWORK")
    icon:SetSize(12, 12)
    icon:SetTexture(coin.icon)
    icon:SetPoint("LEFT", box, "RIGHT", 1, 0)
    box:SetScript("OnTabPressed", function()
      local nextBox = boxes[IsShiftKeyDown() and (i == 1 and #boxes or i - 1) or (i % #boxes + 1)]
      nextBox:SetFocus()
      nextBox:HighlightText()
    end)
    box:SetScript("OnEnterPressed", function(self)
      if i < #boxes then
        boxes[i + 1]:SetFocus()
        boxes[i + 1]:HighlightText()
      else
        self:ClearFocus()
      end
    end)
    box:SetScript("OnEscapePressed", function(self)
      self:ClearFocus()
    end)
    box:SetScript("OnEditFocusGained", function(self)
      self:HighlightText()
    end)
    box:SetScript("OnEditFocusLost", Commit)
    boxes[i] = box
    previous = icon
  end
  return input
end

local function ItemName(itemID)
  return C_Item.GetItemInfo(itemID) or ("item " .. itemID)
end

-- What the last check found for an entry.
local function ResultText(entry)
  if entry.off then
    return GREY .. "Not sniping (tick it to snipe it)|r"
  end
  if not entry.maxPrice then
    return RED .. "Set a price to include it|r"
  end
  if entry.toBuy == 0 then
    return GREEN .. "Done: bought all you wanted|r"
  end
  local result = Shop.GetResult(entry.itemID)
  if not result then
    return GREY .. "Not checked yet|r"
  end
  local text
  if result.none then
    text = GREY .. "Not on sale|r"
  elseif result.units > 0 then
    text = ("%s%d under your price|r for %s"):format(GREEN, result.units, VS.FormatMoney(result.cost))
  else
    text = GREY .. "Cheapest " .. VS.FormatMoney(result.cheapest or 0) .. "|r"
  end
  return text
end

local function MoneyBox(parent, width)
  local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  edit:SetSize(width, 18)
  edit:SetAutoFocus(false)
  edit:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
  end)
  edit:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
  end)
  return edit
end

function UI.CreateMaterialsTab(parent)
  local panel = CreateFrame("Frame", "VendorSniperMaterialsTab", parent)
  UI.AnchorInAuctionHouse(panel)

  -- search bar --------------------------------------------------------------------------------------
  local search = CreateFrame("EditBox", "VendorSniperMaterialsSearch", panel, "InputBoxTemplate")
  search:SetSize(300, 20)
  search:SetPoint("TOPLEFT", 64, -8)
  search:SetAutoFocus(false)
  local hint = UI.Text(search, "GameFontDisableSmall")
  hint:SetPoint("LEFT", 2, 0)
  hint:SetText("Type an item name, or click here then Shift+click an item")
  local function UpdateHint()
    hint:SetShown(search:GetText() == "" and not search:HasFocus())
  end
  search:HookScript("OnEditFocusGained", UpdateHint)
  search:HookScript("OnEditFocusLost", UpdateHint)
  search:HookScript("OnTextChanged", UpdateHint)

  local results = CreateFrame("Frame", nil, panel)
  results:SetPoint("TOPLEFT", search, "BOTTOMLEFT", -4, -2)
  results:SetSize(320, 10)
  results:SetFrameStrata("DIALOG")
  UI.Background(results, 0.05, 0.05, 0.05, 0.97)
  results:EnableMouse(true)
  results:Hide()
  results.rows = {}

  local function AddItem(itemID)
    results:Hide()
    search:SetText("")
    search:ClearFocus()
    Shop.Add(itemID)
  end

  local function ShowResults(found)
    if #found == 0 then
      VS.Print("no items on sale match \"%s\".", search:GetText())
      results:Hide()
      return
    end
    for i, item in ipairs(found) do
      local row = results.rows[i]
      if not row then
        row = CreateFrame("Button", nil, results)
        row:SetSize(312, 20)
        row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 20)
        local highlight = row:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        highlight:SetColorTexture(1, 0.82, 0, 0.2)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", 2, 0)
        row.text = UI.Text(row, "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row:SetScript("OnClick", function(self)
          AddItem(self.itemID)
        end)
        results.rows[i] = row
      end
      row.itemID = item.itemID
      row.icon:SetTexture(item.icon)
      row.text:SetText(item.name)
      if not C_Item.GetItemInfo(item.itemID) and C_Item.RequestLoadItemDataByID then
        C_Item.RequestLoadItemDataByID(item.itemID) -- its name shows once it loads (see the panel's OnEvent)
      end
      row:Show()
    end
    for i = #found + 1, #results.rows do
      results.rows[i]:Hide()
    end
    results:SetHeight(#found * 20 + 8)
    results:Show()
  end

  -- A name search: results only for what's still typed when they arrive.
  local function FindByName(text)
    Shop.FindByName(text, function(found)
      if strtrim(search:GetText() or "") == text and search:IsVisible() then
        ShowResults(found)
      end
    end)
  end

  search:SetScript("OnEnterPressed", function(self)
    local text = strtrim(self:GetText() or "")
    local itemID = text:find("|Hitem:") and C_Item.GetItemInfoInstant(text) or tonumber(text)
    if itemID then
      AddItem(itemID)
    elseif text ~= "" then
      FindByName(text)
    end
  end)
  -- Searches by itself once typing pauses (SEARCH_DELAY), from SEARCH_MIN_LETTERS letters, so the list shows
  -- without pressing Enter. Each search is a request to the auction house, so not on every key.
  local typedAt = 0
  search:HookScript("OnTextChanged", function(self, userInput)
    if not userInput then
      return
    end
    local text = strtrim(self:GetText() or "")
    if #text < SEARCH_MIN_LETTERS or text:find("|H") or tonumber(text) then
      results:Hide()
      return
    end
    typedAt = GetTime()
    local mine = typedAt
    C_Timer.After(SEARCH_DELAY, function()
      if mine == typedAt and self:HasFocus() and strtrim(self:GetText() or "") == text then
        FindByName(text)
      end
    end)
  end)
  search:SetScript("OnEscapePressed", function(self)
    results:Hide()
    self:ClearFocus()
  end)
  -- Shift+click an item (bags, chat, the auction house...) while the search bar has focus: add it. Forever
  -- passes the link through ChatFrameUtil.InsertLink (the older clients' ChatEdit_InsertLink otherwise).
  -- Hooked, not replaced: replacing it taints the game's stack split box (Auctionator found the same).
  local shiftAddedAt -- GetTime() an item was added by Shift+click
  local function OnInsertLink(link)
    if search:HasFocus() and type(link) == "string" and link:find("|Hitem:") then
      shiftAddedAt = GetTime()
      AddItem(C_Item.GetItemInfoInstant(link))
    end
  end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink)
  elseif ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", OnInsertLink)
  end
  -- Nothing told the game the link was used, so Shift+click on a stack in the bags also opens its "split
  -- stack" box. Close it when it opens in the same moment the search bar took the item.
  if StackSplitFrame then
    StackSplitFrame:HookScript("OnShow", function(self)
      if shiftAddedAt and GetTime() - shiftAddedAt < 0.1 then
        shiftAddedAt = nil
        self:Hide()
      end
    end)
  end

  -- Keybinds: opens the game's key bindings (the Profiteer section has Buy, which does each step here);
  -- the tooltip shows what's bound now
  local keybinds = UI.Button(panel, "Keybinds", 90, 22)
  keybinds:SetPoint("TOPRIGHT", -8, -7)
  keybinds:SetScript("OnClick", function()
    if InCombatLockdown() then
      VS.Print("the key bindings can't open during combat.")
      return
    end
    if Settings and Settings.OpenToCategory and Settings.KEYBINDINGS_CATEGORY_ID then
      Settings.OpenToCategory(Settings.KEYBINDINGS_CATEGORY_ID)
      VS.Print("scroll down to the Profiteer section. \"Buy the current deal\" is the key that snipes here.")
    else
      VS.Print("open Options > Keybindings and find the Profiteer section.")
    end
  end)
  keybinds:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Key bindings")
    local function Key(action)
      local key = GetBindingKey(action)
      return key and (GetBindingText and GetBindingText(key) or key) or "|cff808080not set|r"
    end
    GameTooltip:AddDoubleLine("Buy (each step here)", Key("VENDORSNIPER_BUY"), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("Stop sniping", Key("VENDORSNIPER_SKIP"), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddLine("Click to change them (Options > Keybindings > Profiteer).", 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end)

  keybinds:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  -- Profits: the Profits window on its Mat Sniper view (profit by day, and per sniped item)
  local profits = UI.Button(panel, "Profits", 80, 22)
  profits:SetPoint("RIGHT", keybinds, "LEFT", -6, 0)
  -- The sound for a find, on or off (shopSound, also in the options), left of the search box. Turning it on plays it
  -- once (Shop.lua).
  local sound = CreateFrame("Button", "ProfiteerSnipeSound", panel)
  sound:SetSize(26, 26)
  sound:SetPoint("RIGHT", search, "LEFT", -14, 0)
  sound.icon = sound:CreateTexture(nil, "ARTWORK")
  sound.icon:SetAllPoints()
  local function ShowSound() -- the game's own gold speaker, with a red line through it when it's off
    local atlas = VS.GetSetting("shopSound") ~= false and "common-dropdown-icon-sound-on"
      or "common-dropdown-icon-sound-off"
    sound.icon:SetAtlas(atlas)
    sound:SetHighlightAtlas(atlas, "ADD")
  end
  local function ShowSoundTooltip()
    local on = VS.GetSetting("shopSound") ~= false
    GameTooltip:SetOwner(sound, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText(on and "Sound: on" or "Sound: off")
    GameTooltip:AddLine(("Plays when something is under your price. Click to turn it %s."):format(on and "off" or "on"),
      1, 1, 1, true)
    GameTooltip:Show()
  end
  -- The first time: the game's own help box points at it, until the player closes it or clicks the speaker
  -- (VendorSniperDB.shopSoundTip).
  local SOUND_TIP = "Mat Sniper plays a sound when it finds something under your price. Click here to turn it off"
    .. " or on."
  local function ShowSoundTip()
    if VendorSniperDB.shopSoundTip or not (HelpTip and HelpTip.Show) then
      return
    end
    HelpTip:Show(panel, {
      text = SOUND_TIP,
      buttonStyle = HelpTip.ButtonStyle.GotIt,
      targetPoint = HelpTip.Point.BottomEdgeCenter,
      alignment = HelpTip.Alignment.Left,
      onAcknowledgeCallback = function() VendorSniperDB.shopSoundTip = true end,
    }, sound)
  end
  sound:SetScript("OnClick", function()
    if not VendorSniperDB.shopSoundTip then
      VendorSniperDB.shopSoundTip = true
      pcall(function() HelpTip:Hide(panel, SOUND_TIP) end)
    end
    VS.SetSetting("shopSound", VS.GetSetting("shopSound") == false)
    ShowSoundTooltip()
  end)
  sound:SetScript("OnEnter", ShowSoundTooltip)
  sound:SetScript("OnLeave", GameTooltip_Hide)
  VS.On("SETTINGS_CHANGED", function(key)
    if key == "shopSound" then
      ShowSound()
    end
  end)
  ShowSound()
  profits:SetScript("OnClick", function()
    UI.ToggleProfits("sniper")
  end)
  profits:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Profits")
    GameTooltip:AddLine("What your snipes earned: a rough profit by day, with a graph, and the profit per sniped"
      .. " item. Vendor Deals' profits are a button away in the same window.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  profits:SetScript("OnLeave", GameTooltip_Hide)

  -- Profile: which saved list this character snipes (Shop.lua, Profiles). New, Copy, Rename and Delete at the
  -- top, then the profiles to switch between. Between the search bar and the Profits button, as wide as the gap.
  local profileLabel = UI.Text(panel, "GameFontNormalSmall")
  profileLabel:SetPoint("LEFT", search, "RIGHT", 14, 0)
  profileLabel:SetText("Profile:")
  local profileDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
  profileDropdown:SetPoint("LEFT", profileLabel, "RIGHT", 6, 0)
  profileDropdown:SetPoint("RIGHT", profits, "LEFT", -12, 0)
  local function Done(ok, why)
    if not ok and why then
      VS.Print(why)
    end
    return ok, why
  end
  local function AskName(title, text, value, accept, OnName)
    UI.Ask({ title = title, text = text, value = value, maxLetters = Shop.PROFILE_NAME_MAX, accept = accept,
      OnAccept = OnName })
  end
  profileDropdown:SetupMenu(function(_, root)
    local names = Shop.GetProfiles()
    root:CreateButton("New profile...", function()
      AskName("New profile", "An empty list, for this character to snipe from now on.",
        Shop.FreeProfileName("New profile"), "Create", function(text)
          return Shop.NewProfile(text)
        end)
    end)
    root:CreateButton("Copy this profile...", function()
      local current = Shop.GetProfile()
      AskName("Copy profile", ("A copy of %s: its items, prices, To buy and Min units."):format(current),
        Shop.FreeProfileName(current .. " copy"), "Copy", function(text)
          return Shop.NewProfile(text, true)
        end)
    end)
    root:CreateButton("Rename this profile...", function()
      local current = Shop.GetProfile()
      AskName("Rename profile", ("A new name for %s. Characters using it keep it."):format(current), current,
        "Rename", function(text)
          return Shop.RenameProfile(current, text)
        end)
    end)
    local delete = root:CreateButton("Delete this profile...", function()
      local current, profile = Shop.GetProfile()
      UI.Ask({ title = "Delete profile", accept = "Delete",
        text = ("Delete %s and its %d item%s? Characters using it switch to another profile. This can't be"
          .. " undone."):format(current, #profile.list, #profile.list == 1 and "" or "s"),
        OnAccept = function()
          return Shop.DeleteProfile(current)
        end })
    end)
    if #names < 2 then
      delete:SetEnabled(false) -- the last profile stays
    end
    root:CreateDivider()
    for _, name in ipairs(names) do
      root:CreateRadio(name, function()
        return Shop.GetProfile() == name
      end, function()
        Done(Shop.SetProfile(name))
      end)
    end
    -- a long list scrolls rather than running off the screen; it opens at the top, where the actions are
    if #names + 5 > PROFILE_MENU_ROWS and root.SetScrollMode then
      root:SetScrollMode(PROFILE_MENU_ROWS * 20)
    end
  end)
  profileDropdown:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Profile")
    GameTooltip:AddLine("Saved lists to switch between, e.g. one per market or way of sniping. Each keeps its"
      .. " own items, prices, To buy and Min units.", 1, 1, 1, true)
    GameTooltip:AddLine("Every character can use every profile; each remembers the one it's on.", 0.8, 0.8, 0.8,
      true)
    GameTooltip:AddLine("Also /vsnipe profile <name>, e.g. in a macro.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end)
  profileDropdown:HookScript("OnLeave", GameTooltip_Hide)

  -- headers and rows --------------------------------------------------------------------------------
  local headers = {
    { "Item", 52 }, { "Max price each", 294 }, { "To buy", 454 }, { "Last check", 516 },
  }
  for _, header in ipairs(headers) do
    local text = UI.Text(panel, "GameFontNormalSmall")
    text:SetPoint("TOPLEFT", header[2], -38)
    text:SetText(header[1])
  end

  local listArea = CreateFrame("Frame", nil, panel)
  listArea:SetPoint("TOPLEFT", 0, -54)
  listArea:SetPoint("BOTTOMRIGHT", -4, 66) -- room for the totals line above the bottom bar
  UI.Background(listArea, 0, 0, 0, 0.3)
  local emptyText = UI.Text(listArea, "GameFontDisable", "CENTER")
  emptyText:SetPoint("CENTER")
  -- the how-to that sat beside the search bar until the Profile dropdown took its place (also the Start button's
  -- tooltip)
  emptyText:SetText("Add the materials you want to snipe with the search bar above, then set a price for each.\n"
    .. "Start sniping, then press the button or the Buy key when something is at your price.")
  emptyText:SetSpacing(4)

  local offset = 0
  local rows = {}
  local Refresh, Visible -- defined below

  for i = 1, ROWS do
    local row = CreateFrame("Frame", nil, listArea)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", listArea, "RIGHT", 0, 0)
    -- the Snipe tick: unticked items stay on the list but aren't searched (Shop.SetSniping)
    row.snipe = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.snipe:SetSize(22, 22)
    row.snipe:SetPoint("LEFT", 2, 0)
    row.snipe:SetScript("OnClick", function(self)
      if row.index then
        Shop.SetSniping(row.index, self:GetChecked())
      end
    end)
    row.snipe:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Snipe")
      GameTooltip:AddLine("Ticked items are searched while sniping. Unticked ones stay on the list with their"
        .. " price and To buy. Fewer ticked items are each checked more often.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    row.snipe:SetScript("OnLeave", function()
      GameTooltip:Hide()
    end)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", row.snipe, "RIGHT", 2, 0)
    row.nameButton = CreateFrame("Button", nil, row)
    row.nameButton:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.nameButton:SetSize(228, ROW_HEIGHT)
    row.name = UI.Text(row.nameButton, "GameFontHighlightSmall")
    row.name:SetAllPoints()
    row.nameButton:SetScript("OnEnter", function(self)
      if row.entry then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(row.entry.itemID)
        GameTooltip:Show()
      end
    end)
    row.nameButton:SetScript("OnLeave", function()
      GameTooltip:Hide()
    end)

    row.price = MoneyInput(row, function(copper)
      if row.index then
        Shop.SetPrice(row.index, copper)
      end
    end)
    row.price:SetPoint("LEFT", 288, 0)

    row.qty = MoneyBox(row, 50)
    row.qty:SetPoint("LEFT", 460, 0)
    row.qty:SetNumeric(true)
    row.qty:SetScript("OnEditFocusLost", function(self)
      if row.index then
        Shop.SetToBuy(row.index, tonumber(self:GetText()))
      end
    end)
    row.qty:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText("To buy")
      GameTooltip:AddLine("How many you still want. It counts down as you buy, and the item is skipped at 0."
        .. " Empty: no limit, buy everything under your price.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    row.qty:SetScript("OnLeave", function()
      GameTooltip:Hide()
    end)

    row.result = UI.Text(row, "GameFontHighlightSmall")
    row.result:SetPoint("LEFT", 522, 0)
    row.result:SetPoint("RIGHT", row, "RIGHT", -34, 0)
    -- point at Last check: the lowest price seen since Start sniping, beside the cheapest now and your max
    row.resultHover = CreateFrame("Frame", nil, row)
    row.resultHover:SetAllPoints(row.result)
    row.resultHover:SetScript("OnEnter", function(self)
      local item = row.entry
      if not item then
        return
      end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Lowest price seen")
      local low, now = Shop.GetLowest(item.itemID), Shop.GetResult(item.itemID)
      if low then
        GameTooltip:AddDoubleLine("Lowest since you started sniping", VS.FormatMoney(low.price), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Seen", ("%s (%s)"):format(UI.TimeAgo(time() - low.at), date("%H:%M", low.at)),
          0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
      else
        GameTooltip:AddLine("Nothing seen yet since you started sniping.", 0.7, 0.7, 0.7, true)
      end
      if now and now.cheapest then
        GameTooltip:AddDoubleLine("Cheapest now", VS.FormatMoney(now.cheapest), 1, 1, 1, 1, 1, 1)
      end
      if item.maxPrice then
        GameTooltip:AddDoubleLine("Your max", VS.FormatMoney(item.maxPrice), 1, 0.82, 0, 1, 1, 1)
      end
      if low and item.maxPrice and low.price > item.maxPrice then
        GameTooltip:AddLine("It never came down to your max this run.", 0.7, 0.7, 0.7, true)
      end
      GameTooltip:Show()
    end)
    row.resultHover:SetScript("OnLeave", GameTooltip_Hide)

    row.remove = UI.Button(row, "x", 24, 20)
    row.remove:SetPoint("RIGHT", -4, 0)
    row.remove:SetScript("OnClick", function()
      if row.index then
        Shop.Remove(row.index)
      end
    end)
    rows[i] = row
  end

  listArea:EnableMouseWheel(true)
  listArea:SetScript("OnMouseWheel", function(_, delta)
    local count = #Shop.GetList()
    offset = math.max(0, math.min(math.max(0, count - Visible()), offset - delta * 3))
    Refresh()
  end)

  -- bottom bar --------------------------------------------------------------------------------------
  local button = UI.Button(panel, "", 340, 32)
  button:SetPoint("BOTTOMLEFT", 4, 10)
  -- a slow gold pulse over the button while sniping: something visibly happening, without busy text
  local glow = button:CreateTexture(nil, "OVERLAY")
  glow:SetPoint("TOPLEFT", 4, -4)
  glow:SetPoint("BOTTOMRIGHT", -4, 4)
  glow:SetColorTexture(1, 0.82, 0, 0.18)
  glow:SetAlpha(0)
  local pulse = glow:CreateAnimationGroup()
  pulse:SetLooping("BOUNCE")
  local fade = pulse:CreateAnimation("Alpha")
  fade:SetFromAlpha(0)
  fade:SetToAlpha(1)
  fade:SetDuration(0.9)
  fade:SetSmoothing("IN_OUT")
  pulse:SetScript("OnStop", function()
    glow:SetAlpha(0)
  end)
  -- down asks for the quote, up confirms it if it's back: one click can buy (see Shop.Release)
  button:SetScript("OnMouseDown", function(self, mouseButton)
    if mouseButton == "LeftButton" and self:IsEnabled() then
      Shop.Press()
    end
  end)
  button:SetScript("OnMouseUp", function(_, mouseButton)
    if mouseButton == "LeftButton" then
      Shop.Release()
    end
  end)
  button:SetScript("OnEnter", function(self)
    if Shop.GetStep() ~= Shop.IDLE then
      return -- while sniping the button's own text says what a press does
    end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Start sniping")
    GameTooltip:AddLine("Your ticked items are checked over and over. When one is at your price this button turns"
      .. " into Buy: press it, or the Buy key, to buy.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", GameTooltip_Hide)
  local stop = UI.Button(panel, "Stop sniping", 110, 32)
  stop:SetPoint("LEFT", button, "RIGHT", 8, 0)
  stop:SetScript("OnClick", function()
    Shop.Stop()
  end)
  -- Min units: a buy waits until at least this many units are under the price (Shop.MinUnits); each profile
  -- has its own. A label with a box under it, beside the buttons; an empty box means no minimum.
  local minUnitsBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
  minUnitsBox:SetSize(46, 18)
  minUnitsBox:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -14, 11)
  minUnitsBox:SetAutoFocus(false)
  minUnitsBox:SetNumeric(true)
  minUnitsBox:SetMaxLetters(4)
  minUnitsBox:SetJustifyH("CENTER")
  local minUnitsLabel = UI.Text(panel, "GameFontNormalSmall", "CENTER")
  minUnitsLabel:SetPoint("BOTTOM", minUnitsBox, "TOP", 0, 3)
  minUnitsLabel:SetText("Min units")
  local function ShowMinUnits()
    local least = Shop.GetMinUnits()
    minUnitsBox:SetText(least > 1 and tostring(least) or "")
  end
  ShowMinUnits()
  local function SaveMinUnits(self)
    local least = math.max(1, math.floor(tonumber(self:GetText()) or 1))
    if least ~= Shop.GetMinUnits() then
      Shop.SetMinUnits(least)
    end
    ShowMinUnits()
  end
  minUnitsBox:SetScript("OnEnterPressed", function(self)
    SaveMinUnits(self)
    self:ClearFocus()
  end)
  minUnitsBox:SetScript("OnEditFocusLost", SaveMinUnits)
  minUnitsBox:SetScript("OnEscapePressed", function(self)
    ShowMinUnits() -- back to what it was
    self:ClearFocus()
  end)
  minUnitsBox:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Min units")
    GameTooltip:AddLine("Only buy once at least this many units are under your price (all listings together)."
      .. " A lone cheap unit, often a lure listed over and over, then doesn't trigger a buy.", 1, 1, 1, true)
    GameTooltip:AddLine("When it buys, it still buys the cheapest units first, the game can't skip a listing,"
      .. " so cheap singles below a stack come along at their lower price.", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("An item with fewer left to buy (To buy) waits for what it still needs.", 0.8, 0.8, 0.8,
      true)
    GameTooltip:AddLine("Leave it empty for no minimum. Each profile keeps its own.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end)
  minUnitsBox:SetScript("OnLeave", GameTooltip_Hide)
  local status = UI.Text(panel, "GameFontHighlightSmall")
  status:SetPoint("LEFT", stop, "RIGHT", 12, 0)
  status:SetPoint("RIGHT", panel, "BOTTOMRIGHT", -80, 26) -- clear of Min units, level with the buttons
  status:SetWordWrap(true)

  -- totals: this session and all time, with what the snipes saved against the going rate
  local totals = CreateFrame("Frame", nil, panel)
  totals:SetPoint("BOTTOMLEFT", 8, 46)
  totals:SetPoint("BOTTOMRIGHT", -12, 46)
  totals:SetHeight(18)
  totals:EnableMouse(true) -- for the tooltip
  local totalsText = UI.Text(totals, "GameFontHighlightSmall")
  totalsText:SetPoint("LEFT")
  totalsText:SetPoint("RIGHT")
  local function UpdateTotals()
    local units, spent, profit, margin, allUnits, allSpent, allProfit, allMargin = Shop.GetTotals()
    -- kept short to fit on one line: copper is dropped from amounts of 1g or more (the tooltip has the details)
    local function Money(copper)
      copper = math.abs(copper)
      return VS.FormatMoney(copper >= 10000 and math.floor(copper / 100) * 100 or copper)
    end
    local function Part(label, count, cost, gain, rate)
      local text = ("%s |cffffffff%d|r for %s"):format(label, count, Money(cost))
      if gain then
        local color = gain >= 0 and "|cff40ff40" or "|cffff4040"
        text = text .. (", %s%s%s|r profit"):format(color, gain < 0 and "-" or "", Money(gain))
        if rate then
          text = text .. (" (%s%d%%|r ROI)"):format(color, math.floor(rate + 0.5))
        end
      end
      return text
    end
    totalsText:SetText("|cffffd100" .. Part("Session:", units, spent, profit, margin) .. "    "
      .. Part("All time:", allUnits, allSpent, allProfit, allMargin) .. "|r")
  end
  totals:SetScript("OnEnter", function(self)
    local _, _, _, _, allUnits, _, allProfit, _, valued = Shop.GetTotals()
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Mat Sniper totals")
    GameTooltip:AddLine("Profit: what the mats would sell for at the going rate, less the auction house's 5%,"
      .. " minus what you paid. The going rate is the cheapest price above your max in that check, or"
      .. " Auctionator's price when nothing was listed above it.", 1, 1, 1, true)
    GameTooltip:AddLine("ROI (return on investment): the profit as a % of what you paid. 200% ROI means mats"
      .. " that cost you 1g would make 2g profit, so 3g once sold.", 1, 1, 1, true)
    if valued < allUnits then
      GameTooltip:AddLine(("Counted from version 2.1: %d of the %d units sniped before that have no market"
        .. " value."):format(allUnits - valued, allUnits), 0.6, 0.6, 0.6, true)
    end
    if allProfit then
      GameTooltip:AddLine("An estimate: you only profit once you use or sell them.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
  end)
  totals:SetScript("OnLeave", GameTooltip_Hide)

  local function UpdateButton()
    UpdateTotals()
    local state, itemID, units, price = Shop.GetStep()
    local wanted, rounds, bought = Shop.GetStats()
    local text, enabled = "", false
    if state == Shop.IDLE then
      text, enabled = ("Start sniping (%d item%s)"):format(wanted, wanted == 1 and "" or "s"), wanted > 0
    elseif state == Shop.WATCHING then
      -- no item names (they changed every second), but a count that goes up with each round of checks, and
      -- the button's slow pulse, so it's plain it's still looking
      text = rounds > 0 and ("Sniping... %d check%s, nothing at your price yet"):format(rounds,
        rounds == 1 and "" or "s") or ("Sniping %d item%s..."):format(wanted, wanted == 1 and "" or "s")
    elseif state == Shop.READY then
      text = ("Buy %d %s for %s"):format(units, ItemName(itemID), VS.FormatMoney(price))
      enabled = true
    elseif state == Shop.QUOTING then
      -- kept enabled, so letting go of the mouse button still reaches it (and confirms, if the price is back;
      -- holding is an optional shortcut, so the text doesn't ask for it)
      text, enabled = "Getting the price...", true
    elseif state == Shop.CONFIRM then
      text, enabled = ("Confirm: %d %s for %s"):format(units, ItemName(itemID), VS.FormatMoney(price)), true
    elseif state == Shop.PURCHASING then
      text = "Buying..."
    end
    button:SetText(text)
    button:SetEnabled(enabled)
    if state == Shop.WATCHING then
      if not pulse:IsPlaying() then
        pulse:Play()
      end
    elseif pulse:IsPlaying() then
      pulse:Stop()
    end
    stop:SetEnabled(state ~= Shop.IDLE and state ~= Shop.PURCHASING)
    -- how often each ticked item gets looked at: one search (with its fresh answer) and the pause, per item
    local every = wanted > 0 and ("%d sniped, each checked about every %.1fs"):format(wanted,
      wanted * Shop.CHECK_SECONDS) or "Tick an item to snipe it"
    if state == Shop.IDLE then
      status:SetText(every .. (bought > 0 and (". Bought %d this session"):format(bought) or ""))
    else
      status:SetText(("%s. Round %d, bought %d"):format(every, rounds, bought))
    end
  end

  -- rows that fit the list area (at most ROWS): the window's height decides
  function Visible()
    local height = listArea:GetHeight() or 0
    return height > 0 and math.min(ROWS, math.floor(height / ROW_HEIGHT)) or ROWS
  end

  function Refresh()
    local list = Shop.GetList()
    local visible = Visible()
    offset = math.max(0, math.min(offset, math.max(0, #list - visible)))
    emptyText:SetShown(#list == 0)
    for i, row in ipairs(rows) do
      local index = offset + i
      local entry = i <= visible and list[index] or nil
      row.index, row.entry = entry and index or nil, entry
      if entry then
        local _, link, _, _, _, _, _, _, _, icon = C_Item.GetItemInfo(entry.itemID)
        row.icon:SetTexture(icon or C_Item.GetItemIconByID(entry.itemID))
        row.name:SetText(link or ItemName(entry.itemID))
        if not row.price:HasFocus() then
          row.price:SetCopper(entry.maxPrice)
        end
        if not row.qty:HasFocus() then
          row.qty:SetText(entry.toBuy and tostring(entry.toBuy) or "")
        end
        row.result:SetText(ResultText(entry))
        row.snipe:SetChecked(not entry.off)
        -- unticked: greyed, apart from the tick itself
        local alpha = entry.off and 0.45 or 1
        row.icon:SetAlpha(alpha)
        row.nameButton:SetAlpha(alpha)
        row.price:SetAlpha(alpha)
        row.qty:SetAlpha(alpha)
        row.result:SetAlpha(entry.off and 0.8 or 1)
        row:Show()
      else
        row:Hide()
      end
    end
    UpdateButton()
  end

  -- another profile: its list from the top, its Min units, and the dropdown shows its (new) name
  VS.On("SHOP_PROFILES_CHANGED", function()
    offset = 0
    if not minUnitsBox:HasFocus() then
      ShowMinUnits()
    end
    profileDropdown:GenerateMenu()
  end)
  VS.On("SHOP_CHANGED", function()
    if panel:IsShown() then
      Refresh()
    end
  end)
  panel:RegisterEvent("GET_ITEM_INFO_RECEIVED") -- names and icons of items that were still loading
  local refreshPending = false -- the event comes for every item the game loads: redraw once for a burst
  panel:SetScript("OnEvent", function()
    if panel:IsShown() and not refreshPending then
      refreshPending = true
      C_Timer.After(0.3, function()
        refreshPending = false
        if panel:IsShown() then
          Refresh()
          -- search results whose names were still loading ("item 264153")
          for _, row in ipairs(results.rows) do
            local name = row:IsShown() and row.itemID and C_Item.GetItemInfo(row.itemID)
            if name then
              row.text:SetText(name)
            end
          end
        end
      end)
    end
  end)
  panel:SetScript("OnShow", function()
    Shop.SetActive(true)
    Refresh()
    local ok, err = pcall(ShowSoundTip)
    if not ok then
      VS.Debug("the sound's help box failed: %s", tostring(err))
    end
  end)
  panel:SetScript("OnHide", function()
    results:Hide()
    Shop.SetActive(false)
  end)
  return panel
end
