local _, VS = ...

-- When a recipe with a cooldown (Mooncloth, the transmutes) can be crafted again, for this character. A recipe's ID is
-- also its spell's, so the game tells its cooldown while the profession window is closed too, and for recipes that
-- share one (the transmutes) it tells it for each of them.
--
-- The game hides cooldowns from add-ons at times, such as in combat: the numbers come back "secret", and doing maths
-- on one is an error. Every number is checked first, and while they're hidden the last known time counts.

VS.Cooldowns = {}
local Cooldowns = VS.Cooldowns

local GCD = 2 -- seconds; a shorter one is the global cooldown, not the recipe's
local WRAP = 2 ^ 32 / 1000 -- a start from before the computer was started can come back this much too high

local lastKnown = {} -- recipeID -> time() it's ready

local function IsSecret(value)
  return issecretvalue ~= nil and issecretvalue(value) or false
end

local function Hidden()
  return C_Secrets and C_Secrets.ShouldCooldownsBeSecret and C_Secrets.ShouldCooldownsBeSecret() or false
end

-- Seconds left on the recipe's spell: 0 when it's ready, nil when the game doesn't say.
local function SpellLeft(recipeID)
  local info = C_Spell and C_Spell.GetSpellCooldown and C_Spell.GetSpellCooldown(recipeID)
  local start, duration = info and info.startTime, info and info.duration
  if IsSecret(start) or IsSecret(duration) or not start or not duration then
    return nil
  end
  if start == 0 or duration <= GCD then
    return 0
  end
  if start > GetTime() + 1 then
    start = start - WRAP
  end
  return math.min(duration, math.max(0, start + duration - GetTime()))
end

-- The same from the profession window's own data, which may only answer while that's open.
local function RecipeLeft(recipeID)
  local GetCooldown = C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown
  if not GetCooldown then
    return nil
  end
  local left, _, charges = GetCooldown(recipeID)
  if IsSecret(left) or IsSecret(charges) or not left or (charges and charges > 0) then
    return nil
  end
  return left > GCD and left or 0
end

-- time() at which the recipe can be crafted again, or nil when it isn't on cooldown (as far as the game says).
function Cooldowns.ReadyAt(recipeID)
  local now = time()
  if not Hidden() then
    local okSpell, spell = pcall(SpellLeft, recipeID)
    local okRecipe, recipe = pcall(RecipeLeft, recipeID)
    spell, recipe = okSpell and spell or nil, okRecipe and recipe or nil
    if spell or recipe then
      local left = math.max(spell or 0, recipe or 0)
      lastKnown[recipeID] = left > 0 and now + left or nil
    end
  end
  local readyAt = lastKnown[recipeID]
  if readyAt and readyAt <= now then
    lastKnown[recipeID], readyAt = nil, nil
  end
  return readyAt
end

-- "1d 23h", "5h 12m", "45m", "<1m": how long until readyAt.
function Cooldowns.LeftText(readyAt)
  local minutes = math.floor(math.max(0, readyAt - time()) / 60)
  if minutes >= 1440 then
    return ("%dd %dh"):format(math.floor(minutes / 1440), math.floor(minutes % 1440 / 60))
  elseif minutes >= 60 then
    return ("%dh %dm"):format(math.floor(minutes / 60), minutes % 60)
  end
  return minutes > 0 and ("%dm"):format(minutes) or "<1m"
end
