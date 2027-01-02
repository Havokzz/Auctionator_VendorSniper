local _, VS = ...

-- Learns the recipes of each profession when its window is opened. Forever uses the retail profession API
-- (C_TradeSkillUI), which only has recipe data while the window is open, so what was seen is saved per
-- character: VendorSniperDB.characters["Name-Realm"].professions[professionName] =
--   { updated = time(), professionID, recipes = { [recipeID] = { name, icon, output, made, difficulty, reagents =
--   { {itemID, quantity} } } }, enchants = { the same, for learned recipes that make no item (output nil) } }
-- difficulty: the skill-up colour (0 orange, 1 yellow, 2 green, 3 grey), at the skill the character had then.
-- Recipes without an item to sell (most enchants) are kept apart in enchants: only the Crafting tab lists them, for
-- buying their materials. Professions the character no longer has are
-- forgotten at login and when its skills change (see "Dropped professions" below).
-- Recipes not learned yet are saved apart, in .unlearned[professionName] = { updated, recipes } (enchants
-- included, with output nil), for the recipe profit in trainer and recipe item tooltips. The Crafting tab
-- and the profession window only use learned ones.

VS.Recipes = {}
local Recipes = VS.Recipes

local C = C_TradeSkillUI

function Recipes.CharacterKey()
  local name, realm = UnitFullName("player")
  return ("%s-%s"):format(name or "?", realm or GetRealmName() or "?")
end

local function CharacterData(create)
  VendorSniperDB.characters = VendorSniperDB.characters or {}
  local key = Recipes.CharacterKey()
  local data = VendorSniperDB.characters[key]
  if not data and create then
    data = { professions = {} }
    VendorSniperDB.characters[key] = data
  end
  return data
end

-- This character's professions: name -> { updated, recipes }.
function Recipes.GetProfessions()
  local data = CharacterData(false)
  return data and data.professions or {}
end

-- A window showing someone else's recipes (a linked profession, a guild member's, an NPC's) isn't ours.
local function IsOwnWindow()
  return not ((C.IsTradeSkillLinked and C.IsTradeSkillLinked()) or (C.IsTradeSkillGuild and C.IsTradeSkillGuild())
    or (C.IsNPCCrafting and C.IsNPCCrafting()))
end

-- A recipe as saved (see the top of this file), read from the open profession window; nil if it makes no
-- item (unless withoutItem is true: then such recipes, like enchants, have output nil), or isn't learned
-- (unless includeUnlearned is true).
local function ReadRecipe(recipeID, withoutItem, includeUnlearned)
  local info = C.GetRecipeInfo(recipeID)
  if not info or info.isDummyRecipe or not (info.learned or includeUnlearned) then
    return nil
  end
  local schematic = C.GetRecipeSchematic(recipeID, false)
  if not schematic or not (schematic.outputItemID or withoutItem) then
    return nil
  end
  local reagents = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    local first = slot.reagents and slot.reagents[1]
    -- basic reagents only: optional and finishing reagents aren't needed to craft
    if first and first.itemID and slot.reagentType == Enum.CraftingReagentType.Basic then
      reagents[#reagents + 1] = { itemID = first.itemID, quantity = slot.quantityRequired or 1 }
    end
  end
  local made = ((schematic.quantityMin or 1) + (schematic.quantityMax or schematic.quantityMin or 1)) / 2
  return { name = info.name, icon = info.icon, output = schematic.outputItemID, made = made, reagents = reagents,
    difficulty = info.relativeDifficulty }
end

Recipes.ReadRecipe = function(recipeID, withoutItem)
  return ReadRecipe(recipeID, withoutItem)
end

-- Calls fn(recipeID, recipe, professionName, learned, characterKey) for every saved recipe of this
-- character, learned or not, until it returns true. With allCharacters, your other characters' recipes
-- follow this character's.
local function EachRecipe(fn, allCharacters)
  local me = Recipes.CharacterKey()
  local keys = { me }
  if allCharacters then
    for key in pairs(VendorSniperDB.characters or {}) do
      if key ~= me then
        keys[#keys + 1] = key
      end
    end
  end
  for _, key in ipairs(keys) do
    local data = VendorSniperDB.characters and VendorSniperDB.characters[key]
    if type(data) == "table" then
      for _, group in ipairs({ { data.professions, true }, { data.unlearned, false } }) do
        for professionName, profession in pairs(group[1] or {}) do
          for recipeID, recipe in pairs(profession.recipes or {}) do
            if fn(recipeID, recipe, professionName, group[2], key) then
              return
            end
          end
        end
      end
    end
  end
end

-- Whether it's a cooking recipe: one any of your characters has seen in a Cooking window, learned or not.
local COOKING = 185
local cooking -- recipeID -> true, made when first asked for

function Recipes.IsCooking(recipeID)
  if not cooking then
    cooking = {}
    for _, data in pairs(VendorSniperDB.characters or {}) do
      for _, group in ipairs(type(data) == "table" and { data.professions or {}, data.unlearned or {} } or {}) do
        for _, profession in pairs(group) do
          for id in pairs(profession.professionID == COOKING and profession.recipes or {}) do
            cooking[id] = true
          end
        end
      end
    end
  end
  return cooking[recipeID] == true
end

-- A recipe by its ID (the spell a trainer teaches): recipe, professionName, learned. Saved recipes first,
-- then the game's own data, which may answer while the profession window is closed.
function Recipes.Find(recipeID)
  local found, foundProfession, foundLearned
  EachRecipe(function(id, recipe, professionName, learned)
    if id == recipeID then
      found, foundProfession, foundLearned = recipe, professionName, learned
      return true
    end
  end)
  if found or not (C and C.GetRecipeInfo) then
    return found, foundProfession, foundLearned
  end
  local ok, recipe = pcall(ReadRecipe, recipeID, true, true)
  if ok and recipe then
    return recipe, nil, nil
  end
end

-- The first saved recipe that Matches(recipeID, recipe): recipeID, recipe, professionName, learned, characterKey.
local function FirstMatch(Matches, allCharacters)
  local result
  EachRecipe(function(recipeID, recipe, professionName, learned, key)
    if Matches(recipeID, recipe) then
      result = { recipeID, recipe, professionName, learned, key }
      return true
    end
  end, allCharacters)
  if result then
    return result[1], result[2], result[3], result[4], result[5]
  end
end

-- A saved recipe by its name: recipeID, recipe, professionName, learned, characterKey. With allCharacters, your other
-- characters' recipes are searched after this character's.
function Recipes.FindByName(name, allCharacters)
  name = name:lower()
  return FirstMatch(function(_, recipe)
    return recipe.name ~= nil and recipe.name:lower() == name
  end, allCharacters)
end

-- The saved recipe an item teaches, the same way; of all your characters, as a recipe item bought on one is often for
-- another. By the game's own tables (RecipeItems.lua), or for an item they don't have by its name: "Runecloth Bag" for
-- "Pattern: Runecloth Bag". name: the item's, nil while it isn't loaded.
function Recipes.FindForItem(itemID, name)
  local teaches = VS.RecipeItems.Teaches(itemID)
  if teaches then
    return FirstMatch(function(recipeID)
      return recipeID == teaches
    end, true)
  elseif name then
    return Recipes.FindByName(name:match("^.-:%s*(.+)$") or name, true)
  end
end

local function Capture()
  if not (C and C.GetAllRecipeIDs and C.GetBaseProfessionInfo) or not IsOwnWindow() then
    return
  end
  if C.IsTradeSkillReady and not C.IsTradeSkillReady() then
    return
  end
  local profession = C.GetBaseProfessionInfo()
  local professionName = profession and profession.professionName
  local recipeIDs = C.GetAllRecipeIDs()
  if not professionName or professionName == "" or not recipeIDs or #recipeIDs == 0 then
    return
  end
  local recipes, count, unlearned, unlearnedCount = {}, 0, {}, 0
  local enchants = {}
  for _, recipeID in ipairs(recipeIDs) do
    local recipe = ReadRecipe(recipeID)
    if recipe then
      recipes[recipeID] = recipe
      count = count + 1
    else
      local info = C.GetRecipeInfo(recipeID)
      recipe = ReadRecipe(recipeID, true, true)
      if recipe and info.learned then
        if #recipe.reagents > 0 then
          enchants[recipeID] = recipe
          count = count + 1
        end
      elseif recipe then
        unlearned[recipeID] = recipe
        unlearnedCount = unlearnedCount + 1
      end
    end
  end
  if count == 0 and unlearnedCount == 0 then
    return -- the list isn't loaded yet; keep what was saved
  end
  local data = CharacterData(true)
  data.unlearned = data.unlearned or {}
  local professionID = profession.professionID
  data.unlearned[professionName] = { updated = time(), professionID = professionID, recipes = unlearned }
  cooking = nil -- (gathered again when next asked for)
  VS.Debug("recipes: %s, %d not learned yet", professionName, unlearnedCount)
  if count == 0 then
    return -- nothing is learned; keep the Crafting tab as it was
  end
  local previous = data.professions[professionName]
  local previousCount = 0
  for _, group in ipairs({ previous and previous.recipes or {}, previous and previous.enchants or {} }) do
    for _ in pairs(group) do
      previousCount = previousCount + 1
    end
  end
  data.professions[professionName] = { updated = time(), professionID = professionID, recipes = recipes,
    enchants = enchants }
  VS.Debug("recipes: %s, %d learned", professionName, count)
  if count ~= previousCount then
    VS.Print("learned %d %s recipes for the Crafting tab.", count, professionName)
  end
  VS.Fire("RECIPES_CHANGED")
end

-- The list updates several times while the window opens, so capture once things settle.
local pending = false
local function CaptureSoon()
  if pending then
    return
  end
  pending = true
  C_Timer.After(1, function()
    pending = false
    local ok, err = pcall(Capture)
    if not ok then
      VS.Debug("recipe capture failed: %s", tostring(err))
    end
  end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
  VS.SafeRegister(events, event)
end
events:SetScript("OnEvent", CaptureSoon)
-- a skill point can change the recipes' colours
local skillEvents = CreateFrame("Frame")
VS.SafeRegister(skillEvents, "SKILL_LINES_CHANGED")
skillEvents:SetScript("OnEvent", function()
  if ProfessionsFrame and ProfessionsFrame:IsShown() then
    CaptureSoon()
  end
end)

-- Dropped professions ------------------------------------------------------------------------------------------
-- Capture only adds professions, so one the character unlearned stayed in the Crafting tab for good (reinstalling
-- doesn't help: it's in the saved variables). At login and when the character's skills change, a saved profession
-- the game no longer lists for this character is forgotten, but only on firm ground: the game's list must be there
-- and name at least one profession, and any sign elsewhere that the character still has it keeps it. Secondary
-- professions (First Aid, Cooking, Fishing) are never forgotten this way: on Forever GetProfessions returns 7
-- places but leaves theirs empty even when the character has them. /vsnipe forgetprofessions clears all by hand.

-- secondary professions: skill line -> the spell their apprentice rank teaches (named like the profession)
local SECONDARY = { [129] = 3273, [185] = 2550, [356] = 7620 } -- First Aid, Cooking, Fishing
local ENGLISH_SECONDARY = { ["first aid"] = true, cooking = true, fishing = true }

local function Pack(...)
  return { n = select("#", ...), ... }
end

-- A skills list row of a skill the character has.
local function Learned(row)
  return type(row) == "table" and not row.isHeader and ((tonumber(row.rank) or 0) > 0
    or (tonumber(row.maxRank) or 0) > 0)
end

-- What the game says of this character's professions: { names = { [lowercased name] = true }, skillLines = {} },
-- or nil when it can't say (no API, nothing listed yet, or a profession without its name).
local function GameProfessions()
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then
    return nil
  end
  local packed = Pack(pcall(GetProfessions))
  if not packed[1] then
    return nil
  end
  local game, count = { names = {}, skillLines = {} }, 0
  for i = 2, packed.n do
    if packed[i] then
      local ok, name, _, _, _, _, _, skillLine = pcall(GetProfessionInfo, packed[i])
      if not ok or type(name) ~= "string" or name == "" then
        return nil
      end
      game.names[name:lower()] = true
      if skillLine then
        game.skillLines[skillLine] = true
      end
      count = count + 1
    end
  end
  if count == 0 then
    return nil
  end
  -- the skills list (where the client has one) can only add: a profession seen there is still the character's
  local S = C_SkillInfo
  if type(S) == "table" and type(S.GetNumSkillLines) == "function" and type(S.GetSkillLineInfo) == "function" then
    local ok, lines = pcall(S.GetNumSkillLines)
    for i = 1, ok and tonumber(lines) or 0 do
      local okRow, row = pcall(S.GetSkillLineInfo, i)
      if okRow and Learned(row) then
        if type(row.name) == "string" then
          game.names[row.name:lower()] = true
        end
        if row.skillID then
          game.skillLines[row.skillID] = true
        end
      end
    end
  elseif type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
    local ok, lines = pcall(GetNumSkillLines)
    for i = 1, ok and tonumber(lines) or 0 do
      local okRow, name, isHeader, _, rank = pcall(GetSkillLineInfo, i)
      if okRow and type(name) == "string" and not isHeader and (tonumber(rank) or 0) > 0 then
        game.names[name:lower()] = true
      end
    end
  end
  return game
end

local function SpellName(spellID)
  local ok, name = pcall(C_Spell and C_Spell.GetSpellName, spellID)
  if ok and type(name) == "string" then
    return name
  end
  ok, name = pcall(GetSpellInfo, spellID)
  return ok and type(name) == "string" and name or nil
end

-- Whether a saved profession is a secondary one (by its saved ID, its English name or the game's own name for it).
local function IsSecondary(name, entry)
  if SECONDARY[entry.professionID or false] then
    return true
  end
  name = name:lower()
  if ENGLISH_SECONDARY[name] then
    return true
  end
  for skillLine, spellID in pairs(SECONDARY) do
    local ok, display = pcall(C and C.GetTradeSkillDisplayName, skillLine)
    if ok and type(display) == "string" and display:lower() == name then
      return true
    end
    local spell = SpellName(spellID)
    if spell and spell:lower() == name then
      return true
    end
  end
  return false
end

local function StillHas(game, name, entry)
  local id = type(entry) == "table" and entry.professionID
  if game.names[name:lower()] or (id and game.skillLines[id]) then
    return true
  end
  if id and C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then
    local ok, row = pcall(C_SkillInfo.GetSkillLineInfoByID, id)
    if ok and Learned(row) then
      return true
    end
  end
  return IsSecondary(name, type(entry) == "table" and entry or {})
end

local function ForgetDropped()
  local data = VendorSniperDB and CharacterData(false)
  if not data then
    return
  end
  local game = GameProfessions()
  if not game then
    VS.Debug("professions: the game doesn't list them yet; none forgotten")
    return
  end
  local dropped, names = {}, {}
  for _, group in ipairs({ data.professions or {}, data.unlearned or {} }) do
    for name, entry in pairs(group) do
      if not StillHas(game, name, entry) then
        group[name] = nil
        if not dropped[name] then
          dropped[name] = true
          names[#names + 1] = name
        end
      end
    end
  end
  if #names == 0 then
    return
  end
  table.sort(names)
  VS.Print("forgot %s: this character no longer has %s.", table.concat(names, ", "), #names == 1 and "it" or "them")
  VS.Fire("RECIPES_CHANGED")
end

-- Skill events come in bursts; check once they settle.
local forgetPending = false
local dropEvents = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED" }) do
  VS.SafeRegister(dropEvents, event)
end
dropEvents:SetScript("OnEvent", function()
  if forgetPending then
    return
  end
  forgetPending = true
  C_Timer.After(2, function()
    forgetPending = false
    local ok, err = pcall(ForgetDropped)
    if not ok then
      VS.Debug("forgetting dropped professions failed: %s", tostring(err))
    end
  end)
end)

-- /vsnipe forgetprofessions: forgets this character's saved professions and recipes, learned or not. Returns how
-- many professions there were; opening each profession's window saves it again.
function Recipes.ForgetProfessions()
  local data = VendorSniperDB and CharacterData(false)
  local names = {}
  if data then
    for _, group in ipairs({ data.professions or {}, data.unlearned or {} }) do
      for name in pairs(group) do
        names[name] = true
      end
    end
    data.professions, data.unlearned = {}, nil
  end
  local count = 0
  for _ in pairs(names) do
    count = count + 1
  end
  VS.Fire("RECIPES_CHANGED")
  return count
end
