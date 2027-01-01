local _, VS = ...

-- The "Crafting" tab: every recipe this character knows, sorted by profit per craft or by the column header clicked,
-- and grouped by profession if you like. The profession's colour is the skill-up colour. Clicking a recipe opens it:
-- a line per material (how many the crafts need, how many this character has in bags and bank, how many to
-- buy and what they cost), with Buy missing (CraftBuy.lua: one click per purchase) and Search at the bottom.

local UI = VS.UI
local Crafting = VS.Crafting

local ROW_HEIGHT = 20
local STALE_DAYS = 2 -- auction prices at least this old are greyed out

-- Columns, anchored from the right edge. sort: the order (Crafting.SORTS) a click on the header picks, and what the
-- header's tooltip calls it.
local COLUMNS = {
  { key = "profit", header = "Profit", width = 84, right = -8, sort = "profit", by = "profit" },
  { key = "revenue", header = "Sells for", width = 124, right = -100, sort = "revenue", by = "what it sells for" },
  { key = "cost", header = "Cost", width = 90, right = -232, sort = "cost", by = "cost" },
  { key = "made", header = "Makes", width = 40, right = -330 },
  { key = "craftable", header = "In bags", width = 50, right = -378, sort = "craftable",
    by = "how many you can craft now" },
  { key = "age", header = "Age", width = 28, right = -436 },
  { key = "sold", header = "Sold", width = 40, right = -472, sort = "sold", by = "your sell rate" },
  { key = "profession", header = "Prof.", width = 36, right = -520, sort = "difficulty", by = "skill-up" },
}
local NAME_RIGHT = -564

-- How a crafted item sells best (Crafting.lua's via), as the Sells for column shows it.
local SOLD_BY = {
  AH = Crafting.SALE_COLORS.AH .. "(AH)|r",
  vendor = Crafting.SALE_COLORS.vendor .. "(vendor)|r",
  disenchant = Crafting.SALE_COLORS.disenchant .. "(DE)|r",
}

-- Short profession names for the narrow Profession column; others show their first four letters.
local SHORT_PROFESSION = {
  Alchemy = "Alch", Blacksmithing = "BS", Cooking = "Cook", Enchanting = "Ench", Engineering = "Eng",
  ["First Aid"] = "FA", Inscription = "Insc", Jewelcrafting = "JC", Leatherworking = "LW", Mining = "Mine",
  Tailoring = "Tail",
}

local GREY = "|cff808080"
local GREEN, RED = "|cff40ff40", "|cffff5050"
local GOLD = "|cffffd100"
local ORANGE = "|cffff8040"
local CLOCK_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"
local CLOCK = ("|T%s:12|t "):format(CLOCK_ICON) -- before the name of a recipe on cooldown

-- The skill-up colours of the profession window, by the recipe's difficulty, and what they mean.
local SKILL_UPS = {
  [0] = { color = "|cffff8040", text = "certain" },
  [1] = { color = "|cffffff00", text = "likely" },
  [2] = { color = "|cff40bf40", text = "unlikely" },
  [3] = { color = GREY, text = "none" },
}

-- The opened recipe (one at a time), how many crafts to buy for, and materials left out of Buy missing.
local opened -- recipeID
local crafts = 1
local excluded = {} -- itemID -> true
local notBought -- what the last Buy missing didn't get (CraftBuy's skipped list), while its recipe stays open
local collapsed = {} -- profession name -> true: its group is folded up (the By profession box)
local searched = "" -- the search box's text, in lower case; "" shows every craft

-- Whether every word searched for is in the crafted item's name or the recipe's.
local function Matches(data)
  local names = ((data.name or "") .. "\n" .. (data.recipeName or "")):lower()
  for word in searched:gmatch("%S+") do
    if not names:find(word, 1, true) then
      return false
    end
  end
  return true
end

-- A material line of the opened recipe: { kind = "mat", recipe, itemID, need, have, toBuy, price, source,
-- vendor }. Vendor materials aren't bought here (buy them from a vendor).
local function MaterialLines(recipe)
  local lines = {}
  if recipe.readyAt then
    lines[1] = { kind = "cooldown", recipe = recipe } -- a warning only: its materials can still be bought
  end
  if notBought then
    lines[#lines + 1] = { kind = "notbought", recipe = recipe }
  end
  lines[#lines + 1] = { kind = "mathead", recipe = recipe }
  for _, reagent in ipairs(recipe.reagents) do
    local need = reagent.quantity * crafts
    local coming = VS.CraftBuy.Coming(reagent.itemID) -- bought just now, still in the mail
    local have = (C_Item.GetItemCount(reagent.itemID, true) or 0) + coming
    lines[#lines + 1] = { kind = "mat", recipe = recipe, itemID = reagent.itemID, need = need, have = have,
      coming = coming, toBuy = math.max(0, need - have), price = reagent.price, source = reagent.source,
      vendor = reagent.source == "vendor" }
  end
  return lines
end

-- What Buy missing buys for the opened recipe: { itemID, quantity, name } of the ticked auction materials, and
-- their cost at the list's prices (unpriced counted apart).
local function MissingOf(lines)
  local list, cost, unpriced = {}, 0, 0
  for _, line in ipairs(lines) do
    if line.kind == "mat" and line.toBuy > 0 and not line.vendor and not excluded[line.itemID] then
      list[#list + 1] = { itemID = line.itemID, quantity = line.toBuy, name = C_Item.GetItemInfo(line.itemID) }
      if line.price then
        cost = cost + line.price * line.toBuy
      else
        unpriced = unpriced + 1
      end
    end
  end
  return list, cost, unpriced
end

local function Money(value)
  return value and VS.FormatMoney(value) or "?"
end

local function AgeText(days)
  if not days then
    return ""
  end
  local text = days .. "d" -- days since the auction price was seen: 0d is today
  return days >= STALE_DAYS and (GREY .. text .. "|r") or text
end

-- Your sell rate of the crafted item (Sales.lua): green, yellow or red; grey "3/4" while there are too few
-- sales to call it a rate; empty if you haven't sold any.
local function SoldText(data)
  if not data.sold or data.ended == 0 then
    return ""
  end
  if not data.sellRate then
    return ("%s%d/%d|r"):format(GREY, data.sold, data.ended)
  end
  local color = data.sellRate >= 0.6 and GREEN or data.sellRate >= 0.3 and "|cffffff00" or RED
  return ("%s%d%%|r"):format(color, data.sellRate * 100 + 0.5)
end

-- Rows -------------------------------------------------------------------------------------------

-- "Chance of a loss: 48%" for a craft that sells best disenchanted: its profit is an average.
local function AddLossChance(data)
  local chance = Crafting.LossChance(data)
  if chance then
    local color = chance >= 0.5 and RED or chance >= 0.25 and "|cffffff00" or GREEN
    GameTooltip:AddDoubleLine("Chance of a loss, disenchanting one", ("%s%d%%|r"):format(color, chance * 100 + 0.5),
      1, 0.82, 0, 1, 1, 1)
  end
  return chance
end

local function AddSkillUpHint(data)
  if not SKILL_UPS[data.difficulty] then
    GameTooltip:AddLine(("Open your %s window once to see its skill-up colour."):format(data.profession), 0.7, 0.7,
      0.7)
  end
end

local function ShowRowTooltip(row)
  local data = row.data
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if data.enchant then
    GameTooltip:SetSpellByID(data.recipeID)
  elseif data.link then
    GameTooltip:SetHyperlink(data.link)
  else
    GameTooltip:SetItemByID(data.output)
  end
  GameTooltip:AddLine(" ")
  if data.readyAt then
    GameTooltip:AddLine(("On cooldown: ready in %s."):format(VS.Cooldowns.LeftText(data.readyAt)), 1, 0.5, 0.25)
    GameTooltip:AddLine(("Your bags have the materials for %d."):format(data.craftable), 1, 1, 1)
    GameTooltip:AddLine(" ")
  end
  GameTooltip:AddLine(("Reagents for one craft (%s):"):format(Money(data.cost)), 1, 0.82, 0)
  for _, reagent in ipairs(data.reagents) do
    local name = C_Item.GetItemInfo(reagent.itemID) or ("item " .. reagent.itemID)
    -- a vendor price says which character pays it (merchants charge each one differently)
    local source = reagent.buyer and ("vendor, %s"):format(VS.Prices.CharacterName(reagent.buyer)) or reagent.source
    local price = reagent.price and ("%s (%s)"):format(VS.FormatMoney(reagent.price * reagent.quantity), source)
      or (RED .. "no price|r")
    GameTooltip:AddDoubleLine(("   %dx %s"):format(reagent.quantity, name), price, 1, 1, 1, 1, 1, 1)
  end
  if data.enchant then
    GameTooltip:AddLine("It can't be sold, so it's listed after your other crafts.", 0.7, 0.7, 0.7)
  elseif data.revenue then
    GameTooltip:AddDoubleLine(("Sells for %s"):format(SOLD_BY[data.via]), Money(data.revenue), 1, 0.82, 0, 1, 1, 1)
  else
    GameTooltip:AddLine("No auction or vendor price for the crafted item yet.", 1, 0.5, 0.5)
  end
  AddLossChance(data)
  AddSkillUpHint(data)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Click to see its materials and buy what's missing.", 0.6, 0.8, 1)
  if not data.enchant then
    GameTooltip:AddLine("Point at Sells for or Profit to see how the profit adds up.", 0.6, 0.8, 1)
  end
  GameTooltip:Show()
end

-- Over the Sells for and Profit columns: how the profit adds up, with the auction house's 5% cut.
local function ShowProfitTooltip(row)
  local data = row.data
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText("Profit per craft")
  if not data.revenue then
    GameTooltip:AddLine("No auction or vendor price for the crafted item yet.", 1, 0.5, 0.5)
    GameTooltip:Show()
    return
  end
  local items = ""
  if data.made ~= 1 then
    items = (" (%s items)"):format(data.made == math.floor(data.made) and data.made or ("%.1f"):format(data.made))
  end
  if data.listed then
    local label = data.via == "disenchant" and "Disenchanted, the materials sell for"
      or "Sells on the auction house for"
    GameTooltip:AddDoubleLine(label .. items, Money(data.listed), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Auction house cut (5%)", "-" .. Money(data.listed - data.revenue),
      1, 1, 1, 1, 0.31, 0.31)
    GameTooltip:AddDoubleLine("You get", Money(data.revenue), 1, 0.82, 0, 1, 1, 1)
  else
    GameTooltip:AddDoubleLine("Sells to a vendor for" .. items, Money(data.revenue), 1, 0.82, 0, 1, 1, 1)
  end
  GameTooltip:AddDoubleLine("Reagents", "-" .. Money(data.cost) .. (data.unpriced > 0 and " +?" or ""),
    1, 1, 1, 1, 0.31, 0.31)
  if data.profit then
    GameTooltip:AddDoubleLine("Profit", (data.profit < 0 and "-" or "") .. Money(math.abs(data.profit)), 1, 0.82, 0,
      data.profit >= 0 and 0.25 or 1, data.profit >= 0 and 1 or 0.31, data.profit >= 0 and 0.25 or 0.31)
  else
    GameTooltip:AddDoubleLine("Profit", "?", 1, 0.82, 0, 0.5, 0.5, 0.5)
    GameTooltip:AddLine(("%d reagent%s no price yet."):format(data.unpriced, data.unpriced == 1 and " has" or "s have"),
      1, 0.5, 0.5)
  end
  local loss = AddLossChance(data)
  GameTooltip:AddLine(" ")
  if data.extra then
    GameTooltip:AddLine(("Master Chef makes an extra one %d%% of the time, so this counts %.1f per craft."):format(
      data.extra, data.made), 0.6, 0.8, 1, true)
  end
  if loss then
    GameTooltip:AddLine("The profit is an average: most disenchants give the cheaper material.", 0.6, 0.8, 1, true)
  end
  if data.listed then
    GameTooltip:AddLine("The auction house keeps 5% of every sale, so the profit counts only what you get.",
      0.6, 0.8, 1, true)
  else
    GameTooltip:AddLine("A vendor pays more for it than the auction house would after its 5% cut.", 0.6, 0.8, 1, true)
  end
  GameTooltip:Show()
end

-- Which tooltip the cursor's spot on the row calls for, shown only when that changes.
local function UpdateRowTooltip(row)
  if not row.data then
    return
  end
  local left = row.revenue:GetLeft()
  local x = GetCursorPosition() / row:GetEffectiveScale()
  local kind = (left and x >= left and not row.data.enchant) and "profit" or "item"
  if kind ~= row.tooltipKind then
    row.tooltipKind = kind
    if kind == "profit" then
      ShowProfitTooltip(row)
    else
      ShowRowTooltip(row)
    end
  end
end

local Reopen -- the tab's refresh, set when the tab is made

local function ShowNotBoughtTooltip(row)
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:AddLine("Not bought")
  local unclear, dear = false, false
  for _, item in ipairs(notBought or {}) do
    GameTooltip:AddDoubleLine(item.name, item.why, 1, 1, 1, 1, 0.5, 0.5)
    unclear = unclear or item.unclear
    dear = dear or item.why:find("^costs over") ~= nil
  end
  if dear then
    GameTooltip:AddLine("Buy missing pays at most 20% over today's price. It has gone up since then: press Check"
      .. " prices and try again.", 1, 0.82, 0, true)
  end
  if unclear then
    GameTooltip:AddLine("Look in your mailbox first, in case it was bought after all. It's unticked until you tick it"
      .. " again.", 1, 0.82, 0, true)
  end
  GameTooltip:Show()
end

local function ShowMaterialTooltip(row)
  local line = row.data
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetItemByID(line.itemID)
  GameTooltip:AddLine(" ")
  if line.vendor then
    GameTooltip:AddLine("Sold by vendors: buy it from one (Buy missing leaves it out).", 1, 0.82, 0, true)
  else
    GameTooltip:AddLine(("Ticked materials are bought by Buy missing. Click to %s it."):format(
      excluded[line.itemID] and "tick" or "untick"), 0.6, 0.8, 1, true)
  end
  GameTooltip:AddLine("Have counts this character's bags and bank.", 0.7, 0.7, 0.7, true)
  GameTooltip:Show()
end

local function BuildRow(row)
  row.vsBuilt = true
  row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
  row.highlight:SetAllPoints()
  row.highlight:SetColorTexture(1, 1, 1, 0.08)
  row.open = row:CreateTexture(nil, "BACKGROUND")
  row.open:SetAllPoints()
  row.open:SetColorTexture(0.4, 0.7, 1, 0.15)
  row.matBack = row:CreateTexture(nil, "BACKGROUND")
  row.matBack:SetAllPoints()
  row.matBack:SetColorTexture(0, 0, 0, 0.35)
  row.tickBox = row:CreateTexture(nil, "ARTWORK")
  row.tickBox:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
  row.tickBox:SetSize(18, 18)
  row.tickBox:SetPoint("LEFT", 20, 0)
  row.tick = row:CreateTexture(nil, "OVERLAY")
  row.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
  row.tick:SetAllPoints(row.tickBox)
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
  row.note = UI.Text(row, "GameFontHighlight") -- a line of text across the whole row
  row.note:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.note:SetPoint("RIGHT", row, "RIGHT", -8, 0)
  row:SetScript("OnClick", function(self)
    local data = self.data
    if not data then
      return
    elseif data.kind == "mat" then
      if not data.vendor then
        excluded[data.itemID] = not excluded[data.itemID] or nil
        Reopen()
        ShowMaterialTooltip(self)
      end
    elseif data.kind == "group" then
      if searched ~= "" then
        return -- a search looks in folded professions too
      end
      collapsed[data.profession] = not collapsed[data.profession] or nil
      if data.holdsOpened then
        VS.CraftBuy.Stop() -- folding it up closes the opened recipe
      end
      Reopen()
    elseif data.kind == nil then
      -- a recipe: open it, or close it when it's the open one
      notBought = nil
      opened = opened ~= data.recipeID and data.recipeID or nil
      if opened and crafts == 0 then
        crafts = 1 -- a new recipe after a finished run starts at one craft again
      end
      VS.CraftBuy.Stop()
      Reopen()
    end
  end)
  row:SetScript("OnEnter", function(self)
    if self.data and self.data.kind == "mat" then
      ShowMaterialTooltip(self)
      return
    elseif self.data and self.data.kind == "notbought" then
      ShowNotBoughtTooltip(self)
      return
    elseif self.data and self.data.kind then
      return
    end
    self.tooltipKind = nil
    UpdateRowTooltip(self)
    self:SetScript("OnUpdate", UpdateRowTooltip)
  end)
  row:SetScript("OnLeave", function(self)
    self:SetScript("OnUpdate", nil)
    self.tooltipKind = nil
    GameTooltip:Hide()
  end)
end

-- A material line (or the header above them) of the opened recipe, in the recipe columns: Need (In bags), Have
-- (Makes), To buy (Cost), Price each (Sells for) and Cost (Profit).
local function InitMaterialRow(row, data)
  row.open:Hide()
  row.matBack:Show()
  row.profession:SetText("")
  row.age:SetText("")
  row.sold:SetText("")
  row.icon:ClearAllPoints()
  row.icon:SetPoint("LEFT", 42, 0)
  if data.kind == "cooldown" or data.kind == "notbought" then
    row.tickBox:Hide()
    row.tick:Hide()
    row.icon:Show()
    row.icon:SetTexture(data.kind == "cooldown" and CLOCK_ICON or "Interface\\RaidFrame\\ReadyCheck-NotReady")
    for _, key in ipairs({ "name", "craftable", "made", "cost", "revenue", "profit" }) do
      row[key]:SetText("")
    end
    if data.kind == "notbought" then
      local parts = {}
      for i, item in ipairs(notBought or {}) do
        parts[i] = ("%s (%s)"):format(item.name, item.why)
      end
      row.note:SetText(("%sNot bought:|r %s"):format(RED, table.concat(parts, ", ")))
      return
    end
    row.note:SetText(("%sOn cooldown: you can't craft this for another %s.|r You can still buy the materials."):format(
      ORANGE, VS.Cooldowns.LeftText(data.recipe.readyAt)))
    return
  elseif data.kind == "mathead" then
    row.tickBox:Hide()
    row.tick:Hide()
    row.icon:Hide()
    row.name:SetText(GOLD .. (crafts == 0 and "Materials (set Crafts to buy for more)"
      or ("Materials for %d craft%s"):format(crafts, crafts == 1 and "" or "s")) .. "|r")
    row.craftable:SetText(GOLD .. "Need|r")
    row.made:SetText(GOLD .. "Have|r")
    row.cost:SetText(GOLD .. "To buy|r")
    row.revenue:SetText(GOLD .. "Price each|r")
    row.profit:SetText(GOLD .. "Cost|r")
    return
  end
  row.icon:Show()
  row.icon:SetTexture(C_Item.GetItemIconByID(data.itemID))
  row.tickBox:SetShown(not data.vendor)
  row.tick:SetShown(not data.vendor and not excluded[data.itemID])
  local _, link = C_Item.GetItemInfo(data.itemID)
  if not link then
    C_Item.RequestLoadItemDataByID(data.itemID)
  end
  local out = excluded[data.itemID] or data.vendor
  row.name:SetText((link or ("item " .. data.itemID)) .. (out and not data.vendor and (GREY .. "  (left out)|r") or ""))
  row.craftable:SetText(data.need)
  local have = data.coming > 0 and ("%d+%d"):format(data.have - data.coming, data.coming) or data.have
  row.made:SetText(data.have >= data.need and (GREEN .. have .. "|r") or have)
  row.cost:SetText(data.toBuy > 0 and data.toBuy or (GREY .. "0|r"))
  row.revenue:SetText(data.price and ("%s %s(%s)|r"):format(VS.FormatMoney(data.price), GREY,
    data.vendor and "vendor" or "AH") or (RED .. "no price|r"))
  if data.toBuy == 0 then
    row.profit:SetText(GREY .. "-|r")
  elseif data.vendor then
    row.profit:SetText(GREY .. "at a vendor|r")
  elseif excluded[data.itemID] then
    row.profit:SetText(GREY .. "left out|r")
  else
    row.profit:SetText(data.price and VS.FormatMoney(data.price * data.toBuy) or "?")
  end
end

-- A profession's heading (the By profession box): click to fold it up.
local function InitGroupRow(row, data)
  row.open:Hide()
  row.matBack:Show()
  row.tickBox:Hide()
  row.tick:Hide()
  for _, column in ipairs(COLUMNS) do
    row[column.key]:SetText("")
  end
  row.icon:Show()
  row.icon:ClearAllPoints()
  row.icon:SetPoint("LEFT", 4, 0)
  row.icon:SetTexture("Interface\\Buttons\\UI-" .. (data.folded and "Plus" or "Minus") .. "Button-Up")
  row.name:SetText(("%s%s|r %s(%d)|r"):format(GOLD, data.profession, GREY, data.count))
end

local function InitRow(row, data)
  if not row.vsBuilt then
    BuildRow(row)
  end
  row.data = data
  row.note:SetText("")
  row.tooltipKind = nil -- a refresh under the cursor shows the new numbers
  if data.kind == "group" then
    InitGroupRow(row, data)
    return
  elseif data.kind then
    InitMaterialRow(row, data)
    return
  end
  row.matBack:Hide()
  row.tickBox:Hide()
  row.tick:Hide()
  row.open:SetShown(data.recipeID == opened)
  row.icon:Show()
  row.icon:ClearAllPoints()
  row.icon:SetPoint("LEFT", 4, 0)
  row.icon:SetTexture(data.icon)
  -- the link (quality colour) can arrive after the list was built: an item that loaded late is looked up again
  if not data.link and data.output then
    local _, link = C_Item.GetItemInfo(data.output)
    data.link = link
  end
  -- (as in the profession window, an enchant's name goes without the "Enchant " in front)
  local name = data.enchant and ((data.name or "?"):match("^Enchant (.+)$") or data.name or "?")
    or data.link or data.name or ("item " .. data.output)
  row.name:SetText((data.readyAt and CLOCK or "") .. name)
  local skillUp = SKILL_UPS[data.difficulty]
  local short = SHORT_PROFESSION[data.profession] or data.profession:sub(1, 4)
  row.profession:SetText((skillUp and skillUp.color or "|cffffffff") .. short .. "|r")
  row.age:SetText(AgeText(data.age))
  row.sold:SetText(SoldText(data))
  if data.readyAt then -- can't be crafted now, whatever the bags hold
    row.craftable:SetText(ORANGE .. VS.Cooldowns.LeftText(data.readyAt) .. "|r")
  else
    row.craftable:SetText(data.craftable > 0 and data.craftable or (GREY .. "0|r"))
  end
  row.made:SetText(data.made == math.floor(data.made) and data.made or ("%.1f"):format(data.made))
  row.cost:SetText(Money(data.cost) .. (data.unpriced > 0 and (RED .. " +?|r") or ""))
  if data.enchant then -- nothing to sell: only what it costs
    row.made:SetText("")
    row.revenue:SetText(GREY .. "-|r")
    row.profit:SetText(GREY .. "-|r")
    return
  end
  row.revenue:SetText(data.revenue and ("%s %s"):format(VS.FormatMoney(data.revenue), SOLD_BY[data.via]) or "?")
  if data.profit then
    row.profit:SetText((data.profit >= 0 and GREEN or RED) .. (data.profit < 0 and "-" or "")
      .. VS.FormatMoney(math.abs(data.profit)) .. "|r")
  else
    row.profit:SetText(GREY .. "?|r")
  end
end

-- The tab ----------------------------------------------------------------------------------------

-- This character's professions, by name: { name, count = recipes, updated }.
local function Professions()
  local list = {}
  for name, profession in pairs(VS.Recipes.GetProfessions()) do
    local count = 0
    for _, recipes in ipairs({ profession.recipes, profession.enchants or {} }) do
      for _ in pairs(recipes) do
        count = count + 1
      end
    end
    list[#list + 1] = { name = name, count = count, updated = profession.updated }
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

-- "Alchemy 28  |  Cooking 7", or nil without any.
local function ProfessionsText()
  local parts = {}
  for i, profession in ipairs(Professions()) do
    parts[i] = ("%s %d"):format(profession.name, profession.count)
  end
  return #parts > 0 and table.concat(parts, "  |  ") or nil
end

function UI.CreateCraftingTab(parent)
  local panel = CreateFrame("Frame", "VendorSniperCraftingTab", parent)
  UI.AnchorInAuctionHouse(panel)

  -- top bar (starts right of the character portrait)
  -- Update prices: the same summary scan as Vendor Deals. It sends Auctionator a fresh price for every
  -- item on sale, crafted items and reagents alike; the list recalculates once Auctionator has saved them
  -- (PRICES_UPDATED).
  local updateButton = UI.Button(panel, "Update prices", 130, 24)
  updateButton:SetPoint("TOPRIGHT", -8, -4)
  updateButton:SetScript("OnClick", function()
    VS.Scan.Toggle()
  end)
  updateButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Update prices")
    GameTooltip:AddLine("Scans the whole auction house (a few seconds, no cooldown) so Auctionator has today's"
      .. " prices for every crafted item and reagent. Keep the auction house open until it reaches 95%. Click"
      .. " again while it runs to stop it.", 1, 1, 1, true)
    if VS.dealsScannedAt then
      GameTooltip:AddLine("Last scan: " .. UI.TimeAgo(time() - VS.dealsScannedAt), 0.6, 0.8, 1)
    end
    GameTooltip:Show()
  end)
  updateButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  -- the search box, then the professions (their tooltip says when each one's recipes were read)
  local searchBox = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
  searchBox:SetSize(150, 20)
  searchBox:SetPoint("TOPLEFT", (parent.leftInset or 58) + 6, -6)
  searchBox:SetAutoFocus(false)
  if searchBox.Instructions then
    searchBox.Instructions:SetText("Search crafts")
  end
  local professionsText = UI.Text(panel, "GameFontNormal")
  professionsText:SetPoint("LEFT", searchBox, "RIGHT", 14, 0)
  local professionsHover = CreateFrame("Frame", nil, panel)
  professionsHover:SetAllPoints(professionsText)
  professionsHover:EnableMouse(true)
  professionsHover:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Your recipes")
    for _, profession in ipairs(Professions()) do
      GameTooltip:AddDoubleLine(("%s: %d"):format(profession.name, profession.count),
        "read " .. UI.TimeAgo(time() - profession.updated), 1, 1, 1, 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine("Opening a profession's window reads them again.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  professionsHover:SetScript("OnLeave", GameTooltip_Hide)

  local groupLabel = UI.Text(panel, "GameFontHighlightSmall")
  groupLabel:SetPoint("RIGHT", updateButton, "LEFT", -12, 0)
  groupLabel:SetText("By profession")
  local groupCheck = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  groupCheck:SetSize(24, 24)
  groupCheck:SetPoint("RIGHT", groupLabel, "LEFT", -2, 0)
  groupCheck:SetScript("OnClick", function(self)
    VS.SetSetting("craftGroup", self:GetChecked() and true or false)
  end)
  groupCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine("By profession")
    GameTooltip:AddLine("Lists each profession under its own heading, sorted by the column you clicked. Click a"
      .. " heading to fold it up.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  groupCheck:SetScript("OnLeave", GameTooltip_Hide)
  professionsText:SetPoint("RIGHT", groupCheck, "LEFT", -10, 0)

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

  -- column headers; the sortable ones are buttons
  local sortHeaders = {} -- Crafting.SORTS key -> { text, label }
  local function UpdateHeaders()
    local key, descending = VS.GetSetting("craftSort"), VS.GetSetting("craftSortDescending")
    for sort, header in pairs(sortHeaders) do
      header.text:SetText(sort == key and ("|cffffffff%s %s|r"):format(header.label, descending and "v" or "^")
        or header.label)
    end
    groupCheck:SetChecked(VS.GetSetting("craftGroup") and true or false)
  end
  local function Sortable(text, label, sort, by)
    sortHeaders[sort] = { text = text, label = label }
    local button = CreateFrame("Button", nil, panel)
    button:SetAllPoints(text)
    button:SetScript("OnClick", function()
      if VS.GetSetting("craftSort") == sort then
        VendorSniperDB.craftSortDescending = not VS.GetSetting("craftSortDescending")
      else
        VendorSniperDB.craftSortDescending = Crafting.SORTS[sort].descending or false
      end
      VS.SetSetting("craftSort", sort)
    end)
    button:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(("Click to sort by %s; again to reverse."):format(by))
      if sort == "difficulty" then
        GameTooltip:AddLine("The colour is the chance of a skill point, as in the profession window:", 1, 1, 1, true)
        for difficulty = 0, 3 do
          local skillUp = SKILL_UPS[difficulty]
          GameTooltip:AddLine("   " .. skillUp.color .. skillUp.text .. "|r")
        end
        GameTooltip:AddLine("Opening the profession window updates it.", 0.7, 0.7, 0.7, true)
      elseif sort == "revenue" then
        GameTooltip:AddLine("The best of these, after the auction house's 5% cut:", 1, 1, 1, true)
        GameTooltip:AddLine("   " .. SOLD_BY.AH .. " sell it on the auction house")
        GameTooltip:AddLine("   " .. SOLD_BY.vendor .. " sell it to a vendor")
        GameTooltip:AddLine("   " .. SOLD_BY.disenchant .. " disenchant it and sell the materials")
        GameTooltip:AddLine("Bind on Pickup items only count as DE on a character with Enchanting.", 0.7, 0.7,
          0.7, true)
      end
      GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
  end
  local headerName = UI.Text(panel, "GameFontNormalSmall")
  headerName:SetPoint("TOPLEFT", 30, -38)
  headerName:SetWidth(120)
  headerName:SetText("Crafted item")
  Sortable(headerName, "Crafted item", "name", "name")
  for _, column in ipairs(COLUMNS) do
    local header = UI.Text(panel, "GameFontNormalSmall", "RIGHT")
    header:SetWidth(column.width + 8) -- with the gap to the next column, for the sort mark
    header:SetPoint("TOPRIGHT", panel, "TOPRIGHT", column.right - 20, -38)
    header:SetText(column.header)
    if column.sort then
      Sortable(header, column.header, column.sort, column.by)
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

  local emptyText = UI.Text(listArea, "GameFontDisable", "CENTER")
  emptyText:SetPoint("CENTER")
  emptyText:SetText("Open each of your profession windows once, so the addon can learn your recipes.")

  -- bottom bar: a hint, or the opened recipe's crafts, missing cost, Buy missing and Check prices
  local hint = UI.Text(panel, "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 4, 12)
  hint:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
  hint:SetText("Prices come from Auctionator's last scan (Update prices scans again). Sells for = the best of"
    .. " auction house (after the 5% cut), vendor, or disenchanting (DE). Click a recipe to see its materials.")

  local bar = CreateFrame("Frame", nil, panel)
  bar:SetPoint("BOTTOMLEFT", 4, 4)
  bar:SetPoint("BOTTOMRIGHT", -8, 4)
  bar:SetHeight(28)
  bar:Hide()
  local craftsLabel = UI.Text(bar, "GameFontNormalSmall")
  craftsLabel:SetPoint("LEFT", 2, 0)
  craftsLabel:SetText("Crafts:")
  -- how many crafts to buy for: type a number (it applies as you type), or - and +
  local minusButton = UI.Button(bar, "-", 22, 22)
  minusButton:SetPoint("LEFT", craftsLabel, "RIGHT", 6, 0)
  local craftsBox = CreateFrame("EditBox", nil, bar, "InputBoxTemplate")
  craftsBox:SetSize(36, 20)
  craftsBox:SetPoint("LEFT", minusButton, "RIGHT", 8, 0)
  craftsBox:SetAutoFocus(false)
  craftsBox:SetNumeric(true)
  craftsBox:SetMaxLetters(3)
  craftsBox:SetJustifyH("CENTER")
  local plusButton = UI.Button(bar, "+", 22, 22)
  plusButton:SetPoint("LEFT", craftsBox, "RIGHT", 4, 0)
  local missingText = UI.Text(bar, "GameFontHighlightSmall")
  missingText:SetPoint("LEFT", plusButton, "RIGHT", 12, 0)
  local checkButton = UI.Button(bar, "Check prices", 110, 24)
  checkButton:SetPoint("RIGHT", 0, 0)
  local buyButton = UI.Button(bar, "Buy missing", 110, 24)
  buyButton:SetPoint("RIGHT", checkButton, "LEFT", -6, 0)
  missingText:SetPoint("RIGHT", buyButton, "LEFT", -8, 0)
  VS.UI.craftBuyButton = buyButton -- the Buy key clicks it while it shows (UI/Bindings.lua)

  local openedRow, openedLines -- the opened recipe's row and material lines, from the last refresh

  local function RefreshBar()
    local open = openedRow ~= nil
    if not craftsBox:HasFocus() then
      craftsBox:SetText(crafts)
    end
    bar:SetShown(open)
    hint:SetShown(not open)
    if not open then
      return
    end
    local list, cost, unpriced = MissingOf(openedLines)
    local step, clickable, detail = VS.CraftBuy.GetStep()
    if detail then
      missingText:SetText(GOLD .. detail .. "|r") -- what the next click does
    elseif notBought then
      missingText:SetText(("%sNot everything was bought|r: see the line above the materials."):format(RED))
    elseif crafts == 0 then
      missingText:SetText(GREY .. "Done. Set Crafts to buy for more." .. "|r")
    elseif #list == 0 then
      missingText:SetText(GREEN .. "Nothing missing from the auction house." .. "|r")
    else
      missingText:SetText(("Missing for %d craft%s: %d material%s, about %s%s"):format(crafts,
        crafts == 1 and "" or "s", #list, #list == 1 and "" or "s", VS.FormatMoney(cost),
        unpriced > 0 and (RED .. " +?|r") or ""))
    end
    if VS.CraftBuy.GetState() ~= VS.CraftBuy.IDLE then
      buyButton:SetText(step or "Buying...")
      buyButton:SetEnabled(clickable)
      checkButton:SetText("Stop")
      checkButton:SetEnabled(true)
    else
      buyButton:SetText("Buy missing")
      buyButton:SetEnabled(#list > 0)
      local at, of = VS.Prices.LookingUp()
      checkButton:SetText(at and ("Checking %d/%d"):format(at, of) or "Check prices")
      checkButton:SetEnabled(not at)
    end
  end

  -- The list's lines from the sorted recipes: a heading per profession when they're grouped, and the opened
  -- recipe's materials under it.
  local function Lines(rows)
    local groups, order = {}, {}
    local grouped = VS.GetSetting("craftGroup")
    for _, row in ipairs(rows) do
      if Matches(row) then
        local name = grouped and row.profession or ""
        if not groups[name] then
          groups[name] = {}
          order[#order + 1] = name
        end
        table.insert(groups[name], row)
      end
    end
    table.sort(order)
    local lines = {}
    for _, name in ipairs(order) do
      local heading
      if grouped then
        heading = { kind = "group", profession = name, count = #groups[name],
          folded = searched == "" and collapsed[name] or nil }
        lines[#lines + 1] = heading
      end
      if not (heading and heading.folded) then
        for _, row in ipairs(groups[name]) do
          lines[#lines + 1] = row
          if row.recipeID == opened then
            openedRow, openedLines = row, MaterialLines(row)
            for _, line in ipairs(openedLines) do
              lines[#lines + 1] = line
            end
            if heading then
              heading.holdsOpened = true
            end
          end
        end
      end
    end
    return lines
  end

  local function Refresh()
    local text = ProfessionsText()
    professionsText:SetText(text or "No recipes yet")
    openedRow, openedLines = nil, nil
    local rows = Lines(text and Crafting.SortRows(Crafting.GetRows()) or {})
    if not openedRow then
      opened = nil
    end
    scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
    emptyText:SetShown(#rows == 0)
    emptyText:SetText(text and searched ~= "" and "None of your crafts match that search."
      or "Open each of your profession windows once, so the addon can learn your recipes.")
    RefreshBar()
  end
  Reopen = Refresh

  searchBox:HookScript("OnTextChanged", function(self)
    local text = strtrim(self:GetText() or ""):lower()
    if text == searched then
      return
    end
    searched = text
    local before = opened
    Refresh()
    if before and not opened then
      VS.CraftBuy.Stop() -- the opened recipe isn't among them: closed, like folding it up
    end
  end)
  searchBox:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
  end)
  searchBox:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
  end)

  local function SetCrafts(count)
    count = math.max(0, math.min(999, count)) -- 0: nothing to buy (after a finished run)
    if count ~= crafts then
      crafts = count
      VS.CraftBuy.Stop()
      Refresh()
    end
  end
  -- applies as you type (a moment after the last key), so the lines show the new amounts straight away
  local typedAt = 0
  craftsBox:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then
      return
    end
    typedAt = GetTime()
    C_Timer.After(0.4, function()
      if GetTime() - typedAt >= 0.39 and tonumber(self:GetText()) then
        SetCrafts(tonumber(self:GetText()))
      end
    end)
  end)
  craftsBox:SetScript("OnEnterPressed", function(self)
    SetCrafts(tonumber(self:GetText()) or crafts)
    self:SetText(crafts)
    self:ClearFocus()
  end)
  craftsBox:SetScript("OnEscapePressed", function(self)
    self:SetText(crafts)
    self:ClearFocus()
  end)
  craftsBox:SetScript("OnEditFocusLost", function(self)
    self:SetText(crafts)
  end)
  craftsBox:SetText(crafts)
  minusButton:SetScript("OnClick", function()
    SetCrafts(crafts - 1)
    craftsBox:SetText(crafts)
  end)
  plusButton:SetScript("OnClick", function()
    SetCrafts(crafts + 1)
    craftsBox:SetText(crafts)
  end)
  craftsBox:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Crafts")
    GameTooltip:AddLine("How many times you'll craft it: the materials lines and Buy missing count for all of"
      .. " them, minus what you have.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  craftsBox:SetScript("OnLeave", GameTooltip_Hide)

  buyButton:SetScript("OnClick", function()
    if VS.CraftBuy.GetState() ~= VS.CraftBuy.IDLE then
      VS.CraftBuy.Click() -- a purchase step: the click is what the game needs
      return
    end
    if not openedLines then
      return
    end
    notBought = nil
    local ok, why = VS.CraftBuy.Start((MissingOf(openedLines)))
    if not ok then
      VS.Print("can't buy the materials: %s.", why)
    end
  end)
  buyButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Buy missing")
    if openedRow and openedRow.readyAt then
      GameTooltip:AddLine(("On cooldown: you can't craft this for another %s."):format(
        VS.Cooldowns.LeftText(openedRow.readyAt)), 1, 0.5, 0.25, true)
    end
    GameTooltip:AddLine(("Buys the ticked materials you're short of, one material at a time: click to check its"
      .. " price, click to buy, click to confirm the price the auction house quotes. It won't pay more than %d%%"
      .. " over today's price, and skips a material instead (with the reason in chat)."):format(20),
      1, 1, 1, true)
    GameTooltip:AddLine("The Buy key works too. Vendor materials are left out: buy them from a vendor.", 0.7, 0.7,
      0.7, true)
    GameTooltip:Show()
  end)
  buyButton:SetScript("OnLeave", GameTooltip_Hide)
  checkButton:SetScript("OnClick", function()
    if VS.CraftBuy.GetState() ~= VS.CraftBuy.IDLE then
      VS.CraftBuy.Stop()
    elseif openedRow then
      local items = { openedRow.output } -- (nil for an enchant)
      for _, reagent in ipairs(openedRow.reagents) do
        if reagent.source ~= "vendor" then
          items[#items + 1] = reagent.itemID
        end
      end
      local ok, why = VS.Prices.LookUp(items)
      if not ok then
        VS.Print("can't check the prices: %s.", why)
      end
    end
  end)
  checkButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if VS.CraftBuy.GetState() ~= VS.CraftBuy.IDLE then
      GameTooltip:AddLine("Stop buying")
    else
      GameTooltip:AddLine("Check prices")
      GameTooltip:AddLine("Looks up today's price of this craft and its materials, about a second each, and updates"
        .. " the list.", 1, 1, 1, true)
    end
    GameTooltip:Show()
  end)
  checkButton:SetScript("OnLeave", GameTooltip_Hide)
  VS.On("LOOK_UP_CHANGED", function()
    if panel:IsShown() then
      RefreshBar()
    end
  end)
  VS.On("LOOK_UP_DONE", function(missing)
    if #missing > 0 then
      VS.Print("not on sale right now: %s. The last known price stays.", table.concat(missing, ", "))
    end
  end)
  VS.On("CRAFT_BUY_CHANGED", function()
    if panel:IsShown() then
      RefreshBar()
    end
  end)
  -- a buying run finished. It got everything: crafts back to 0, so Buy missing greys out until a new number is set.
  -- It didn't: say what's missing and why, and leave it ready to try again. One that may have been bought after all is
  -- left out until it's ticked again.
  VS.On("CRAFT_BUY_DONE", function(skipped)
    if not skipped or #skipped == 0 then
      crafts = 0
      craftsBox:SetText(crafts)
    elseif panel:IsShown() then -- (another tab's run otherwise: Skill Up)
      notBought = skipped
      for _, item in ipairs(skipped) do
        excluded[item.itemID] = item.unclear or excluded[item.itemID]
      end
    end
    if panel:IsShown() then
      Refresh()
    end
  end)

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

  VS.On("RECIPES_CHANGED", function()
    if panel:IsShown() then
      Crafting.LoadItems()
      RefreshSoon()
    end
  end)
  VS.On("CRAFTING_CHANGED", RefreshSoon)
  VS.On("SETTINGS_CHANGED", function(key)
    if key == "craftSort" or key == "craftGroup" then
      UpdateHeaders()
      if panel:IsShown() then
        Refresh()
      end
    end
  end)
  VS.On("SALES_CHANGED", RefreshSoon) -- auction mail counted (the Sold column)
  VS.On("SCAN_DONE", RefreshSoon)
  VS.On("PRICES_UPDATED", RefreshSoon) -- Auctionator saved new prices, which ends after SCAN_DONE
  VS.On("SCAN_CHANGED", function()
    if panel:IsShown() then
      RefreshUpdateButton()
    end
  end)

  panel:RegisterEvent("BAG_UPDATE_DELAYED")
  -- an item's data arriving late only changes names: redraw the rows on screen (at most twice a second)
  panel:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  local namesPending = false
  panel:SetScript("OnEvent", function(_, event)
    if event ~= "GET_ITEM_INFO_RECEIVED" then
      RefreshSoon()
    elseif not namesPending and panel:IsShown() then
      namesPending = true
      C_Timer.After(0.5, function()
        namesPending = false
        scrollBox:ForEachFrame(function(row)
          if row.data then
            InitRow(row, row.data)
          end
        end)
      end)
    end
  end)

  -- the time left on cooldowns goes on while the tab is open
  local ticking = false
  local function Tick()
    ticking = panel:IsShown()
    if ticking then
      C_Timer.After(60, function()
        RefreshSoon()
        Tick()
      end)
    end
  end

  panel:SetScript("OnShow", function()
    RefreshUpdateButton()
    UpdateHeaders()
    Crafting.LoadItems()
    Refresh()
    if not ticking then
      Tick()
    end
  end)
  panel:SetScript("OnHide", function()
    VS.CraftBuy.Stop()
  end)

  panel:Hide()
  return panel
end
