local _, VS = ...

-- Shows each recipe's profit (green) or loss (red) at the right edge of its row in Blizzard's profession
-- window, with the same numbers as the Crafting tab. "?" means a price is missing. Recipes that make no
-- item (enchants) show what their materials cost instead, in grey. Setting: professionProfits.
-- The window is Blizzard_Professions, loaded on demand, so the hook is installed the first time it opens.

local Crafting, Recipes = VS.Crafting, VS.Recipes

local GREEN, RED, GREY = "|cff40ff40", "|cffff5050", "|cff808080"

local hooked = false
local cache = {} -- recipeID -> text ("" when there's nothing to show)

-- What the materials of a recipe cost at their cheapest source, or nil if one has no price.
local function MaterialCost(recipe)
  local cost = 0
  for _, reagent in ipairs(recipe.reagents) do
    local price = VS.Prices.Cheapest(reagent.itemID)
    if not price then
      return nil
    end
    cost = cost + price * reagent.quantity
  end
  return cost
end

local function ProfitText(recipeID)
  local text = cache[recipeID]
  if text then
    return text
  end
  text = ""
  local recipe = Recipes.ReadRecipe(recipeID, true)
  if recipe and not recipe.output then
    if #recipe.reagents > 0 then
      local cost = MaterialCost(recipe)
      text = GREY .. (cost and ("-" .. VS.FormatMoney(cost)) or "?") .. "|r"
    end
  elseif recipe then
    local row = Crafting.Evaluate(recipeID, recipe)
    if row.profit == nil then
      text = GREY .. "?|r"
    elseif row.profit >= 0 then
      text = GREEN .. "+" .. VS.FormatMoney(row.profit) .. "|r"
    else
      text = RED .. "-" .. VS.FormatMoney(-row.profit) .. "|r"
    end
  end
  cache[recipeID] = text
  return text
end

-- Shortens the recipe name (Blizzard's Label, which ends in "..." when cut) so it and the "[7]" craftable
-- count after it end before our text. Returns false if the row has no position yet.
local GAP = 6
local function FitLabel(frame)
  local label, ours = frame.Label, frame.vsProfit
  local text = ours and ours:GetText()
  if not label or not label.SetWidth or not text or text == "" then
    return true
  end
  local right, left = frame:GetRight(), label:GetLeft()
  if not right or not left then
    return false
  end
  local room = right - 6 - ours:GetStringWidth() - GAP - left
  local count = frame.Count
  if count and count:IsShown() and (count:GetText() or "") ~= "" then
    room = room - count:GetStringWidth() - 4
  end
  local full = label.GetUnboundedStringWidth and label:GetUnboundedStringWidth() or label:GetStringWidth()
  if room > 30 and full > room then
    label:SetWordWrap(false) -- one line, cut with "..."
    label:SetWidth(room)
  end
  return true
end

-- "Enchant Bracer - Minor Agility" -> "Bracer - Minor Agility": the category already says it's an enchant.
-- Blizzard sets the full name again whenever it sets up the row, so this runs every time.
local function ShortenName(frame)
  local label = frame.Label
  local name = label and label.GetText and label:GetText()
  local short = name and name:match("^Enchant (.+)$")
  if not short then
    return
  end
  local width = label:GetWidth()
  label:SetText(short)
  -- Blizzard sized the label for the full name; shrink it so the "[7]" count after it doesn't leave a gap
  local needed = label.GetUnboundedStringWidth and label:GetUnboundedStringWidth() or label:GetStringWidth()
  if needed and needed > 0 and (not width or width <= 0 or needed < width) then
    label:SetWidth(needed + 1)
  end
end

local function Decorate(frame, elementData, extra)
  if frame == VS then -- called with the owner first
    frame, elementData = elementData, extra
  end
  if type(frame) ~= "table" or not frame.CreateFontString then
    return
  end
  local node = elementData or (frame.GetElementData and frame:GetElementData())
  local data = node and node.GetData and node:GetData()
  local recipeInfo = data and data.recipeInfo
  if not recipeInfo or VS.GetSetting("professionProfits") == false then
    if frame.vsProfit then
      frame.vsProfit:SetText("")
    end
    return
  end
  if not frame.vsProfit then
    frame.vsProfit = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.vsProfit:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
    frame.vsProfit:SetJustifyH("RIGHT")
  end
  local ok, text = pcall(ProfitText, recipeInfo.recipeID)
  frame.vsProfit:SetText(ok and text or "")
  ShortenName(frame)
  if not FitLabel(frame) then
    C_Timer.After(0, function() -- the row isn't placed yet: try once it is
      FitLabel(frame)
    end)
  end
end

local function RecipeScrollBox()
  local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
  return page and page.RecipeList and page.RecipeList.ScrollBox
end

local function RefreshAll()
  wipe(cache)
  local scrollBox = RecipeScrollBox()
  if scrollBox and scrollBox:IsVisible() then
    scrollBox:ForEachFrame(Decorate)
  end
end

local function Hook()
  local scrollBox = RecipeScrollBox()
  if hooked or not scrollBox then
    return
  end
  hooked = true
  if ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
    -- runs for every row Blizzard sets up (scrolling, filtering, opening a category), after Blizzard's own setup
    ScrollUtil.AddInitializedFrameCallback(scrollBox, Decorate, VS, true)
  else
    hooksecurefunc(scrollBox, "Update", function(self)
      self:ForEachFrame(Decorate)
    end)
  end
end

-- Auctionator's crafting info under a recipe's reagents ("To Craft:", "Profit:"): a "Sell rate:" line after
-- them, for the item the recipe makes, when you've sold or had some expire (Sales.lua). Same setting as the
-- tooltip line (sellRateTooltip). Auctionator rewrites its text on every update, so the line is added after each.
local sellRateHooked = false

-- "Sell rate: 64% (16 of 25 sold)" for the recipe a schematic form shows, or nil.
local function SellRateLine(form)
  if VS.GetSetting("sellRateTooltip") == false then
    return nil
  end
  local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
  if not info then
    return nil
  end
  local output = C_TradeSkillUI.GetRecipeOutputItemData and C_TradeSkillUI.GetRecipeOutputItemData(info.recipeID)
  local text = VS.Sales.RateText(output and output.hyperlink or info.name)
  return text and (NORMAL_FONT_COLOR:WrapTextInColorCode("Sell rate: ") .. WHITE_FONT_COLOR:WrapTextInColorCode(text))
end

local function AddSellRate(frame)
  if not frame.Total then
    return
  end
  local line = SellRateLine(frame:GetParent())
  if not line then
    return
  end
  local before = frame.Total:GetText()
  if before and before ~= "" then
    frame.Total:SetText(before .. "\n" .. line)
    frame:SetHeight(frame:GetHeight() + 16) -- Auctionator's 16 per line
  else
    frame.Total:SetText(line)
  end
end

local function HookSellRate()
  local frame = AuctionatorCraftingInfoProfessionsFrame
  if sellRateHooked or not frame or not frame.UpdateTotal then
    return
  end
  sellRateHooked = true
  hooksecurefunc(frame, "UpdateTotal", function(self)
    local ok, err = pcall(AddSellRate, self)
    if not ok then
      VS.Debug("sell rate line failed: %s", tostring(err))
    end
  end)
  if frame:IsShown() then
    frame:UpdateTotal()
  end
end

-- When Auctionator's crafting info isn't showing (turned off in Auctionator's options, or not there at all),
-- Profiteer shows its own in the same place: "To Craft:" (the materials at their cheapest source), "Profit:"
-- (the Crafting tab's: the best sale after the auction house cut, less the materials) and "Sell rate:".
-- To Craft and Profit follow the professionProfits setting, Sell rate the sellRateTooltip one.
local ownInfo

local function AuctionatorInfoShown()
  local frame = AuctionatorCraftingInfoProfessionsFrame
  return frame and frame:IsShown() and frame.Total and (frame.Total:GetText() or "") ~= ""
end

local function Money(copper)
  return GetMoneyString(math.max(0, math.floor(copper + 0.5)), true)
end

local function OwnInfoLines(form)
  local lines = {}
  local info = form.GetRecipeInfo and form:GetRecipeInfo()
  if not info then
    return lines
  end
  if VS.GetSetting("professionProfits") ~= false then
    local recipe = Recipes.ReadRecipe(info.recipeID, true)
    if recipe and #recipe.reagents > 0 then
      local row = Crafting.Evaluate(info.recipeID, recipe)
      local cost = row.cost and row.cost > 0 and (Money(row.cost) .. (row.unpriced > 0 and " +?" or "")) or "?"
      lines[#lines + 1] = NORMAL_FONT_COLOR:WrapTextInColorCode("To Craft: ")
        .. WHITE_FONT_COLOR:WrapTextInColorCode(cost)
      if recipe.output then
        local profit = row.profit == nil and "?"
          or row.profit >= 0 and Money(row.profit)
          or RED_FONT_COLOR:WrapTextInColorCode("-" .. Money(-row.profit))
        lines[#lines + 1] = NORMAL_FONT_COLOR:WrapTextInColorCode("Profit: ")
          .. WHITE_FONT_COLOR:WrapTextInColorCode(profit)
      end
    end
  end
  lines[#lines + 1] = SellRateLine(form)
  return lines
end

-- Below the reagents, and below the optional reagent slots when a recipe has them.
local function PlaceOwnInfo(form)
  local lowest = form.Reagents
  local others = { form.OptionalReagents }
  for _, slot in ipairs(form.extraSlotFrames or {}) do
    others[#others + 1] = slot
  end
  for _, other in ipairs(others) do
    local bottom, lowestBottom = other and other:IsShown() and other:GetBottom(), lowest:GetBottom()
    if bottom and lowestBottom and bottom < lowestBottom then
      lowest = other
    end
  end
  ownInfo:ClearAllPoints()
  ownInfo:SetPoint("LEFT", form.Reagents, "LEFT", 0, 0)
  ownInfo:SetPoint("TOP", lowest, "BOTTOM", 0, -5)
end

local function UpdateOwnInfo()
  local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
  if not form or not form.Reagents then
    return
  end
  if not ownInfo then
    ownInfo = CreateFrame("Frame", nil, form)
    ownInfo:SetSize(300, 16)
    ownInfo:SetFrameLevel(520)
    ownInfo.text = ownInfo:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ownInfo.text:SetPoint("TOPLEFT")
    ownInfo.text:SetJustifyH("LEFT")
    ownInfo.text:SetSpacing(1.5)
  end
  local lines = (not AuctionatorInfoShown() and form:IsVisible()) and OwnInfoLines(form) or {}
  if #lines == 0 then
    ownInfo:Hide()
    return
  end
  ownInfo.text:SetText(table.concat(lines, "\n"))
  ownInfo:SetHeight(16 * #lines)
  PlaceOwnInfo(form)
  ownInfo:Show()
end

-- after a recipe is picked, once Auctionator (if it's there) has had its turn
local function UpdateOwnInfoSoon()
  C_Timer.After(0, function()
    local ok, err = pcall(UpdateOwnInfo)
    if not ok then
      VS.Debug("crafting info failed: %s", tostring(err))
    end
  end)
end

local ownInfoHooked = false
local function HookOwnInfo()
  local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
  if ownInfoHooked or not form or not form.Init then
    return
  end
  ownInfoHooked = true
  hooksecurefunc(form, "Init", UpdateOwnInfoSoon)
end

local events = CreateFrame("Frame")
VS.SafeRegister(events, "TRADE_SKILL_SHOW")
events:SetScript("OnEvent", function()
  local ok, err = pcall(Hook)
  if not ok then
    VS.Debug("profession window hook failed: %s", tostring(err))
  end
  -- Auctionator makes its frame when the window first loads: hook it now, or once it's there
  pcall(HookSellRate)
  if not sellRateHooked then
    C_Timer.After(0, function()
      pcall(HookSellRate)
    end)
  end
  pcall(HookOwnInfo)
  UpdateOwnInfoSoon()
  VS.Crafting.LoadItems()
  RefreshAll()
end)

-- prices or item data changed: recalculate the visible rows
local refreshPending = false
local function RefreshSoon()
  if refreshPending then
    return
  end
  refreshPending = true
  C_Timer.After(0.2, function()
    refreshPending = false
    RefreshAll()
    UpdateOwnInfoSoon()
  end)
end
VS.On("SALES_CHANGED", RefreshSoon) -- auction mail counted: the sell rate
VS.On("RECIPES_CHANGED", function()
  VS.Crafting.LoadItems()
  RefreshSoon()
end)
VS.On("CRAFTING_CHANGED", RefreshSoon)
VS.On("SCAN_DONE", RefreshSoon)
VS.On("PRICES_UPDATED", RefreshSoon) -- Auctionator saved new prices (see Prices.lua)
-- Turning it off clears our numbers at once; the full "Enchant ..." names come back as Blizzard redraws the rows.
VS.On("SETTINGS_CHANGED", function(key)
  if key == "professionProfits" then
    RefreshAll()
  end
end)
