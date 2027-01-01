local _, VS = ...

-- Shows each recipe's profit or loss at the right edge of its row in Blizzard's profession window, with the same
-- numbers as the Crafting tab. A profit's colour says how to sell the item (Crafting.SALE_COLORS: auction house,
-- vendor or disenchant), a loss is red. "?" means a price is missing. Recipes that make no
-- item (enchants) show what their materials cost instead, in grey. Setting: professionProfits.
-- The window is Blizzard_Professions, loaded on demand, so the hook is installed the first time it opens.

local Crafting, Recipes = VS.Crafting, VS.Recipes

local RED, GREY = "|cffff5050", "|cff808080"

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
      text = Crafting.SALE_COLORS[row.via] .. "+" .. VS.FormatMoney(row.profit) .. "|r"
    else
      text = RED .. "-" .. VS.FormatMoney(-row.profit) .. "|r"
    end
  end
  cache[recipeID] = text
  return text
end

local GAP = 6
local MIN_NAME = 30 -- pixels; a recipe name is never cut shorter than this

-- TrainerSpells writes a skill chance and its own profit at the right edge of the row, where ours goes: its text
-- while it's shown, else nil.
local function TrainerSpellsText(frame)
  local theirs = frame.tsSkillChance
  if type(theirs) == "table" and theirs:IsShown() and (theirs:GetText() or "") ~= "" then
    return theirs
  end
  return nil
end

-- Our text goes at the row's right edge, or just left of TrainerSpells' text.
local function PlaceProfit(frame)
  local theirs = TrainerSpellsText(frame)
  if theirs then
    frame.vsProfit:SetPoint("RIGHT", theirs, "LEFT", -GAP, 0)
  else
    frame.vsProfit:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
  end
end

-- Shortens the recipe name (Blizzard's Label, which ends in "..." when cut) so it and the "[7]" craftable
-- count after it end before our text. Returns false if the row has no position yet.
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
  local theirs = TrainerSpellsText(frame)
  if theirs then
    room = math.max(room - theirs:GetStringWidth() - GAP, MIN_NAME + 1) -- two texts can leave next to no room
  end
  local count = frame.Count
  if count and count:IsShown() and (count:GetText() or "") ~= "" then
    room = room - count:GetStringWidth() - 4
  end
  local full = label.GetUnboundedStringWidth and label:GetUnboundedStringWidth() or label:GetStringWidth()
  if room > MIN_NAME and full > room then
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

-- Gives the name back the text and width Blizzard set, so a row decorated again starts from those: with a shorter
-- profit there's room for more of the name, and with profits turned off for all of it. Not when the text isn't the
-- one we left: Blizzard has set the row up again since, for this recipe or another.
local function RestoreLabel(frame)
  local label, was = frame.Label, frame.vsLabel
  frame.vsLabel = nil
  if label and was and label:GetText() == was.ours then
    label:SetText(was.text)
    label:SetWidth(was.width)
  end
end

local function Decorate(frame, elementData, extra)
  local fresh = frame == VS -- called with the owner first: Blizzard has just set the row up
  if fresh then
    frame, elementData = elementData, extra
  end
  if type(frame) ~= "table" or not frame.CreateFontString then
    return
  end
  if fresh then
    frame.vsLabel = nil
  end
  RestoreLabel(frame)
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
    frame.vsProfit:SetJustifyH("RIGHT")
  end
  PlaceProfit(frame)
  local ok, text = pcall(ProfitText, recipeInfo.recipeID)
  frame.vsProfit:SetText(ok and text or "")
  local label = frame.Label
  local was = label and { text = label:GetText(), width = label:GetWidth() }
  ShortenName(frame)
  if was then
    was.ours = label:GetText()
    frame.vsLabel = was
  end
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

-- Auctionator's crafting info under a recipe's reagents ("To Craft:", "Profit:"): after them, what the item sells
-- for each way (setting: professionProfits), and a "Sell rate:" line when you've sold or had some expire (Sales.lua;
-- same setting as the tooltip line, sellRateTooltip). Auctionator rewrites its text on every update, so our lines
-- are added after each.
local infoHooked = false

local SALES = { { "AH", "AH: " }, { "vendor", "Vendor: " }, { "disenchant", "DE: " } }
local BIND_ON_PICKUP = 1

local function Money(copper)
  return GetMoneyString(math.max(0, math.floor(copper + 0.5)), true)
end

local PROFIT = "|cff40ff40"

-- "AH: 7s 60c", "Vendor: 3s", "DE: 15s 90c": what one craft sells for each way, after the auction house's cut. The
-- best is green when it makes a profit and red when it's a loss (white: a material has no price), the rest grey.
-- A way that isn't possible is left out; an auction price that isn't known yet is a "?".
local function AddSaleLines(lines, row)
  local function Best(text)
    if row.profit and row.profit >= 0 then
      return PROFIT .. text .. "|r"
    end
    return (row.profit and RED_FONT_COLOR or WHITE_FONT_COLOR):WrapTextInColorCode(text)
  end
  for _, sale in ipairs(SALES) do
    local way, label = sale[1], sale[2]
    local value = row.sales[way]
    if value or (way == "AH" and select(14, C_Item.GetItemInfo(row.output)) ~= BIND_ON_PICKUP) then
      local text = value and Money(value) or "?"
      lines[#lines + 1] = Crafting.SALE_COLORS[way] .. label .. "|r"
        .. (way == row.via and Best(text) or GRAY_FONT_COLOR:WrapTextInColorCode(text))
    end
  end
end

-- "Master Chef Bonus: 50%", under the profit: a cooking craft's numbers all count the talent's extra food. Orange, a
-- colour none of the lines around it has.
local CHEF = "|cffff9040"

local function MasterChefLine(row)
  return row.extra and (CHEF .. "Master Chef Bonus: |r"
    .. WHITE_FONT_COLOR:WrapTextInColorCode(("%d%%"):format(row.extra))) or nil
end

local function CostText(row)
  return WHITE_FONT_COLOR:WrapTextInColorCode(row.cost and row.cost > 0
    and (Money(row.cost) .. (row.unpriced > 0 and " +?" or "")) or "?")
end

local function ProfitLineText(row)
  return WHITE_FONT_COLOR:WrapTextInColorCode(row.profit == nil and "?"
    or row.profit >= 0 and Money(row.profit)
    or RED_FONT_COLOR:WrapTextInColorCode("-" .. Money(-row.profit)))
end

-- Auctionator's text with our numbers in its "To Craft:" and "Profit:" lines: its own don't know about Master Chef, so
-- they wouldn't fit the lines below. A warning it put after the profit ("no price data") stays.
local function WithOurNumbers(text, row)
  local labels = { [AUCTIONATOR_L_TO_CRAFT_COLON or 1] = CostText, [AUCTIONATOR_L_PROFIT_COLON or 2] = ProfitLineText }
  local lines = { strsplit("\n", text) }
  for index, line in ipairs(lines) do
    for label, Text in pairs(labels) do
      if type(label) == "string" and line:sub(1, #label) == label then
        lines[index] = label .. " " .. Text(row) .. (line:match(".*|r(.*)$") or "")
      end
    end
  end
  return table.concat(lines, "\n")
end

-- The numbers of the recipe a schematic form shows. nil for enchants, or when it's off.
local function ShownCraft(form)
  local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
  local recipe = info and VS.GetSetting("professionProfits") ~= false and Recipes.ReadRecipe(info.recipeID, true)
  if recipe and recipe.output then
    return Crafting.Evaluate(info.recipeID, recipe)
  end
end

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

local function AddOwnLines(frame)
  if not frame.Total then
    return
  end
  local lines = {}
  local row = ShownCraft(frame:GetParent())
  if row then
    lines[1] = MasterChefLine(row)
    AddSaleLines(lines, row)
  end
  lines[#lines + 1] = SellRateLine(frame:GetParent())
  if #lines == 0 then
    return
  end
  local before = frame.Total:GetText()
  local added = #lines
  if before and before ~= "" then
    table.insert(lines, 1, row and row.extra and WithOurNumbers(before, row) or before)
  else
    added = added - 1 -- its height already has room for one line
  end
  frame.Total:SetText(table.concat(lines, "\n"))
  frame:SetHeight(frame:GetHeight() + 16 * added) -- Auctionator's 16 per line
end

local function HookInfo()
  local frame = AuctionatorCraftingInfoProfessionsFrame
  if infoHooked or not frame or not frame.UpdateTotal then
    return
  end
  infoHooked = true
  hooksecurefunc(frame, "UpdateTotal", function(self)
    local ok, err = pcall(AddOwnLines, self)
    if not ok then
      VS.Debug("crafting info lines failed: %s", tostring(err))
    end
  end)
  if frame:IsShown() then
    frame:UpdateTotal()
  end
end

-- When Auctionator's crafting info isn't showing (turned off in Auctionator's options, or not there at all),
-- Profiteer shows its own in the same place: "To Craft:" (the materials at their cheapest source), "Profit:"
-- (the Crafting tab's: the best sale after the auction house cut, less the materials), what the item sells for each
-- way and "Sell rate:". All but Sell rate (sellRateTooltip) follow the professionProfits setting.
local ownInfo

local function AuctionatorInfoShown()
  local frame = AuctionatorCraftingInfoProfessionsFrame
  return frame and frame:IsShown() and frame.Total and (frame.Total:GetText() or "") ~= ""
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
      lines[#lines + 1] = NORMAL_FONT_COLOR:WrapTextInColorCode("To Craft: ") .. CostText(row)
      if recipe.output then
        lines[#lines + 1] = NORMAL_FONT_COLOR:WrapTextInColorCode("Profit: ") .. ProfitLineText(row)
        lines[#lines + 1] = MasterChefLine(row)
        AddSaleLines(lines, row)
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
  pcall(HookInfo)
  if not infoHooked then
    C_Timer.After(0, function()
      pcall(HookInfo)
    end)
  end
  pcall(HookOwnInfo)
  UpdateOwnInfoSoon()
  VS.Crafting.LoadItems()
  RefreshAll()
end)

-- The picked recipe's lines again: Auctionator's block (ours are added after its own), or our own block.
local function RefreshInfo()
  local frame = AuctionatorCraftingInfoProfessionsFrame
  if infoHooked and frame and frame:IsVisible() then
    frame:UpdateTotal()
  end
  UpdateOwnInfoSoon()
end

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
    RefreshInfo()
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
-- Turning it off clears our numbers and gives the recipe names back at once.
VS.On("SETTINGS_CHANGED", function(key)
  if key == "professionProfits" then
    RefreshAll()
    RefreshInfo()
  end
end)
