local assertions = 0

local function Equal(actual, expected, label)
  assertions = assertions + 1
  if actual ~= expected then
    error(("%s: expected %s, got %s"):format(label, tostring(expected), tostring(actual)))
  end
end

local setting = true
local recipes = {
  [1] = { reagents = { { itemID = 100, quantity = 1 } } }, -- an enchant: material cost only
  [2] = { output = 200, reagents = { { itemID = 100, quantity = 1 } } },
}
local listeners, frames = {}, {}
local initializedCallback, initializedOwner

local function FontString()
  local text = ""
  local shown = true
  return {
    SetPoint = function() end,
    SetJustifyH = function() end,
    SetText = function(_, value) text = value or "" end,
    GetText = function() return text end,
    GetStringWidth = function() return #text * 5 end,
    IsShown = function() return shown end,
    Show = function() shown = true end,
    Hide = function() shown = false end,
  }
end

local label = {
  text = "Enchant Bracer - Minor Agility",
  width = 180,
  wordWrap = true,
  left = 10,
}
function label:GetText() return self.text end
function label:SetText(value) self.text = value end
function label:GetWidth() return self.width end
function label:SetWidth(value) self.width = value end
function label:GetWordWrap() return self.wordWrap end
function label:SetWordWrap(value) self.wordWrap = value end
function label:GetLeft() return self.left end
function label:GetStringWidth() return #self.text * 10 end
function label:GetUnboundedStringWidth() return #self.text * 10 end

local row = {
  Label = label,
  hooks = {},
  hookCount = 0,
  recipeID = 1,
}
function row:GetRight() return 200 end
function row:GetElementData()
  local recipeID = self.recipeID
  return { GetData = function() return { recipeInfo = { recipeID = recipeID } } end }
end
function row:CreateFontString()
  self.fontStringCount = (self.fontStringCount or 0) + 1
  return FontString()
end
function row:HookScript(name, callback)
  self.hookCount = self.hookCount + 1
  self.hooks[name] = self.hooks[name] or {}
  table.insert(self.hooks[name], callback)
end
function row:RunHooks(name)
  for _, callback in ipairs(self.hooks[name] or {}) do
    callback(self)
  end
end

local scrollBox = {}
function scrollBox:IsVisible() return true end
function scrollBox:ForEachFrame(callback)
  callback(row, row:GetElementData())
end

ProfessionsFrame = { CraftingPage = { RecipeList = { ScrollBox = scrollBox } } }
ScrollUtil = {
  AddInitializedFrameCallback = function(_, callback, owner, runInitial)
    initializedCallback, initializedOwner = callback, owner
    if runInitial then
      callback(owner, row, row:GetElementData())
    end
  end,
}
C_Timer = { After = function() end }
wipe = function(tableToWipe)
  for key in pairs(tableToWipe) do tableToWipe[key] = nil end
end

local VS = {
  UI = {},
  Crafting = {
    LoadItems = function() end,
    Evaluate = function() return { profit = 25 } end,
  },
  Recipes = { ReadRecipe = function(recipeID) return recipes[recipeID] end },
  Prices = { Cheapest = function() return 10 end },
  SafeRegister = function(frame, event) frame:RegisterEvent(event) end,
  On = function(name, callback)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], callback)
  end,
  GetSetting = function(key)
    if key == "professionProfits" then return setting end
  end,
  FormatMoney = function(amount) return tostring(amount) .. "c" end,
}

function CreateFrame()
  local frame = { registered = {} }
  function frame:RegisterEvent(event) self.registered[event] = true end
  function frame:SetScript(name, callback) self[name] = callback end
  frames[#frames + 1] = frame
  return frame
end

local chunk = assert(loadfile("Auctionator_VendorSniper/UI/ProfessionsWindow.lua"))
chunk("Auctionator_VendorSniper", VS)
local events = assert(frames[1], "the module should create one event frame")
events.OnEvent(events, "TRADE_SKILL_SHOW")

Equal(initializedCallback ~= nil, true, "scroll box callback installed")
Equal(initializedOwner, VS, "scroll box callback owner")
Equal(row.Label:GetText(), "Bracer - Minor Agility", "enchant name is shortened while profits are shown")
Equal(row.Label:GetWidth() < 180, true, "profit text makes room in the recipe row")
Equal(row.hookCount, 1, "one row cleanup hook installed")

setting = false
for _, callback in ipairs(listeners.SETTINGS_CHANGED) do callback("professionProfits") end
Equal(row.Label:GetText(), "Enchant Bracer - Minor Agility", "disabling restores Blizzard's full recipe label")
Equal(row.Label:GetWidth(), 180, "disabling restores Blizzard's label width")
Equal(row.Label:GetWordWrap(), true, "disabling restores Blizzard's word-wrap setting")
Equal(row.vsProfit:GetText(), "", "disabling clears the added profit text")

setting = true
for _ = 1, 5 do events.OnEvent(events, "TRADE_SKILL_SHOW") end
Equal(row.hookCount, 1, "reopening does not add duplicate row hooks")
Equal(row.Label:GetWidth() < 180, true, "reopening reapplies the profit layout")

-- Blizzard rebinds a recycled row to a short recipe. The old enchant label/width must not leak into it.
row.recipeID = 2
row.Label:SetText("Bolt")
row.Label:SetWidth(180)
row.Label:SetWordWrap(true)
initializedCallback(initializedOwner, row, row:GetElementData())
Equal(row.Label:GetText(), "Bolt", "a recycled row keeps the new recipe label")
Equal(row.Label:GetWidth(), 180, "a recycled row recovers its available label width")

setting = false
for _, callback in ipairs(listeners.SETTINGS_CHANGED) do callback("professionProfits") end
Equal(row.Label:GetText(), "Bolt", "row cleanup does not restore stale text after rebinding")
Equal(row.Label:GetWidth(), 180, "row cleanup restores the new recipe width")
Equal(row.vsProfit:GetText(), "", "disabling clears the added profit text after rebinding")

-- Closing/recycling an active enchant row must restore its label before it is reused.
setting = true
row.recipeID = 1
row.Label:SetText("Enchant Bracer - Minor Agility")
row.Label:SetWidth(180)
row.Label:SetWordWrap(true)
initializedCallback(initializedOwner, row, row:GetElementData())
Equal(row.Label:GetWidth() < 180, true, "active enchant row uses its narrowed label")
row:RunHooks("OnHide")
Equal(row.Label:GetText(), "Enchant Bracer - Minor Agility", "hiding restores the full Blizzard label")
Equal(row.Label:GetWidth(), 180, "hiding restores the Blizzard label width")
Equal(row.Label:GetWordWrap(), true, "hiding restores Blizzard's word-wrap setting")
Equal(row.vsProfit:GetText(), "", "hiding clears the added profit text")

-- TrainerSpells uses this same right-edge slot for its own skill/profit overlay. Profiteer yields the slot
-- and fits the recipe name before it, so the two amounts cannot draw on top of each other.
setting = true
row.recipeID = 2
row.Label:SetText("A Very Long Recipe Name That Needs Space")
row.Label:SetWidth(180)
row.Label:SetWordWrap(true)
row.tsSkillChance = FontString()
row.tsSkillChance:SetText("+25c")
initializedCallback(initializedOwner, row, row:GetElementData())
Equal(row.vsProfit:GetText(), "", "an existing row overlay suppresses Profiteer's duplicate amount")
Equal(row.fontStringCount, 1, "an existing overlay does not create a second profit font string")
Equal(row.Label:GetText(), "A Very Long Recipe Name That Needs Space", "overlay compatibility keeps the recipe name")
Equal(row.Label:GetWidth() < 180, true, "the recipe name leaves room for the existing overlay")

setting = false
for _, callback in ipairs(listeners.SETTINGS_CHANGED) do callback("professionProfits") end
Equal(row.vsProfit:GetText(), "", "disabling Profiteer leaves the other add-on's amount visible alone")
Equal(row.Label:GetWidth() < 180, true, "disabling restores then refits a row still occupied by the other overlay")

setting = true
row.tsSkillChance:Hide()
initializedCallback(initializedOwner, row, row:GetElementData())
Equal(row.Label:GetText(), "A Very Long Recipe Name That Needs Space", "Profiteer restores the recipe name when the other overlay is hidden")
Equal(row.vsProfit:GetText(), "|cff40ff40+25c|r", "Profiteer's amount returns after the other overlay is hidden")

return assertions
