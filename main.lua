-- Throw Ball Hotkey: in battle, pressing T on the main battle menu
-- (FIGHT/PKMN/ITEM/RUN) instantly throws a POKé BALL, exactly as if it
-- had been picked from the ITEM menu: the ball is consumed and the turn
-- is spent, with the full vanilla toss chain (wild catch / trainer block
-- / ghost dodge included).
--
-- OPTIONS gains a THROW BALL row (POKé / GREAT / ULTRA / MASTER) picking
-- the preferred ball; T throws the preferred ball when the player owns
-- one, else falls back to the first ball in bag order (the same order
-- the vanilla ball menu lists).  In the Safari Zone the safari ball
-- counter is the only source of balls, so T throws a SAFARI BALL there
-- (the vanilla safariAction) and the preference is ignored.
--
-- T is not a Game Boy button and never reaches Input:wasPressed, so the
-- mod steals its raw keyboard edge: Input.keypressed latches the press
-- only while the battle menu is the top state on the stack (a press that
-- lands over a blocking overlay -- bag, party, text box -- must not fire
-- the instant the box closes), and a wrapped BattleState.update consumes
-- the edge where the phase is current. A held latch stops keyboard
-- auto-repeat from re-triggering.

local Strings = require("src.core.Strings")

-- the THROW BALL options row ladder (SAFARI_BALL is deliberately absent:
-- it can only ever be thrown inside the Safari Zone, which handles its
-- own counter)
local BALL_PREFS = { "POKE_BALL", "GREAT_BALL", "ULTRA_BALL", "MASTER_BALL" }

local state = { held = false, edge = false }

-- live save.options (nil-safe); the row and the throw path both read this
-- same field, so a change made in OPTIONS is seen the next time T is pressed
local function saveOpts(g)
  return g.save and g.save.options
end

-- index of the saved preference in BALL_PREFS (1 when unset/unknown)
local function prefIndex(opts)
  local cur = opts and opts.throwBall
  for i, id in ipairs(BALL_PREFS) do
    if id == cur then return i end
  end
  return 1
end

-- the preference dir steps (-1 left, +1 right/A) from the current one,
-- wrapping around the ladder (Lua 5.1's floored % keeps this in range)
local function cyclePref(opts, dir)
  local n = #BALL_PREFS
  return BALL_PREFS[((prefIndex(opts) - 1 + (dir or 1)) % n) + 1]
end

-- display name for a ball id (the item data name, else the raw id)
local function ballName(data, id)
  local def = data and data.items and data.items[id]
  return Strings(def and def.name or id)
end

-- Pure resolution: the preferred ball first (when owned), else the first
-- owned ball in bag acquisition order (Bag.order, like the vanilla ball
-- menu); nil when the bag holds no balls at all.
local function pickBall(preference, order, inventory, isBall)
  if isBall(preference) and (inventory[preference] or 0) > 0 then
    return preference
  end
  for _, id in ipairs(order or {}) do
    if isBall(id) and (inventory[id] or 0) > 0 then return id end
  end
  return nil
end

-- Consume the ball and run the vanilla throw.  Returns false when the
-- battle is not throwable (the edge is left for tryThrow's guard); the
-- no-ball case prints a message and returns to the menu without spending
-- the turn.
local function throwFirstBall(battle, Bag, ItemEffects)
  local save = battle.game and battle.game.save
  if not save then return false end
  local preference = save.options and save.options.throwBall
  local ball = pickBall(preference, Bag.order(save), save.inventory,
                        ItemEffects.isBall)
  battle.phase = "messages"
  battle.afterQueue = "menu"
  if not ball then
    battle:say(Strings("You're all out\nof POKé BALLs!"))
    return true
  end
  Bag.remove(save, ball, 1)
  battle:throwBall(ball)
  return true
end

-- Consume one press edge; throws only when the battle menu is up.  The
-- old-man demo never reads player input, so its edge is dropped.  Safari
-- uses its own ball counter (SAFARI BALL is the only option there); the
-- zero-balls game-over belongs to the vanilla menu block, so the edge is
-- dropped too.  Everywhere else the preferred ball is thrown.
local function tryThrow(battle)
  if not state.edge then return false end
  state.edge = false
  if not (battle and battle.phase == "menu") then return false end
  if battle.demo then return false end
  if battle.safari then
    if (battle.safari.balls or 0) <= 0 then return false end
    battle:safariAction("ball")
    return true
  end
  local Bag = require("src.inventory.Bag")
  local ItemEffects = require("src.inventory.ItemEffects")
  return throwFirstBall(battle, Bag, ItemEffects)
end

return function(mod)
  -- the THROW BALL preference row: cycles the ball ladder on
  -- left/right/A and persists through the OptionsMenu's writeOptions,
  -- like every vanilla row (survives New Game and Continue via
  -- options.lua)
  mod.hooks:wrap("ui.options.rows", function(next, game, rows)
    rows = next(game, rows)
    rows[#rows + 1] = {
      id = "throwBall",
      label = Strings("THROW BALL"),
      value = function(g)
        return ballName(g.data, BALL_PREFS[prefIndex(saveOpts(g))])
      end,
      step = function(g, dir)
        local opts = saveOpts(g)
        if not opts then return false end
        opts.throwBall = cyclePref(opts, dir)
        return true
      end,
    }
    return rows
  end)

  mod.events:on("game.ready", function()
    local Input = require("src.core.Input")
    local StateStack = require("src.core.StateStack")
    local vanillaKeyPress, vanillaKeyRelease = Input.keypressed, Input.keyreleased
    Input.keypressed = function(self, key)
      if key == "t" then
        -- latch only while the battle menu is the top state: a stale edge
        -- re-fires the instant a blocking box closes, and auto-repeat
        -- (held) must never queue a second throw
        local top = StateStack:top()
        if not state.held and top and top.phase == "menu"
           and not top.demo then
          state.edge = true
        end
        state.held = true
      end
      return vanillaKeyPress(self, key)
    end
    Input.keyreleased = function(self, key)
      if key == "t" then state.held = false end
      return vanillaKeyRelease(self, key)
    end
    -- The engine resets its own pressed/hold state on focus/visibility
    -- loss and gamepad disconnect (Game:focus/visible/onResume/recoverInput
    -- -> Input:reset): a key-up the OS swallowed would otherwise leave a
    -- button held forever.  Mirror that for the T latch, or a T released
    -- off-focus stays latched and the hotkey silently dies until a manual
    -- press+release.
    local vanillaReset = Input.reset
    Input.reset = function(self, ...)
      state.held = false
      state.edge = false
      return vanillaReset(self, ...)
    end
    local BattleState = require("src.battle.BattleState")
    local vanillaUpdate = BattleState.update
    BattleState.update = function(self, dt)
      vanillaUpdate(self, dt)
      tryThrow(self)
    end
  end)

  mod.exports = {
    BALL_PREFS = BALL_PREFS,
    pickBall = pickBall,
    ballName = ballName,
    prefIndex = prefIndex,
    cyclePref = cyclePref,
    throwFirstBall = throwFirstBall,
    tryThrow = tryThrow,
    state = state,
  }
end
