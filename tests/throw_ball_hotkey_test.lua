-- Standalone: luajit mods/throw_ball_hotkey/tests/throw_ball_hotkey_test.lua
-- Loads the mod through the real headless loader, stubs BattleState.update
-- before game.ready so the mod wraps the stub, then drives the real Input
-- module with T presses and asserts: the first-in-bag-order ball is picked,
-- the ball is consumed, throwBall runs the vanilla chain, and stale edges
-- (overlay open, other phases, safari/demo) can never fire.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local Data = require("src.core.Data")
Data:load()

local run = T.sdk.loadMod("mods/throw_ball_hotkey", { data = Data })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")

local ex = run.loader.exports.throw_ball_hotkey
T.check(type(ex.pickBall) == "function", "pickBall is published")
T.check(type(ex.tryThrow) == "function", "tryThrow is published")

-- ---------- pickBall (pure) ----------

-- nil-safe like ItemEffects.isBall (a nil preference is just not a ball)
local isBall = function(id)
  return type(id) == "string" and id:find("_BALL") ~= nil
end
T.eq(ex.pickBall("POKE_BALL", { "POKE_BALL", "FIX_POTION" },
  { POKE_BALL = 3, FIX_POTION = 2 }, isBall),
  "POKE_BALL", "the preferred ball wins when owned")
T.eq(ex.pickBall("ULTRA_BALL", { "POKE_BALL", "ULTRA_BALL" },
  { POKE_BALL = 1, ULTRA_BALL = 5 }, isBall),
  "ULTRA_BALL", "a later-in-order preference still wins")
T.eq(ex.pickBall("MASTER_BALL", { "FIX_POTION", "POKE_BALL" },
  { FIX_POTION = 2, POKE_BALL = 1 }, isBall),
  "POKE_BALL", "an unowned preference falls back to the first owned ball")
T.eq(ex.pickBall("POKE_BALL", { "POKE_BALL", "ULTRA_BALL" },
  { ULTRA_BALL = 5 }, isBall),
  "ULTRA_BALL", "a zero-count preference falls back")
T.eq(ex.pickBall("FIX_POTION", { "FIX_POTION", "POKE_BALL" },
  { FIX_POTION = 2, POKE_BALL = 1 }, isBall),
  "POKE_BALL", "a non-ball preference falls back")
T.eq(ex.pickBall(nil, { "FIX_POTION", "POKE_BALL", "ULTRA_BALL" },
  { FIX_POTION = 2, POKE_BALL = 1, ULTRA_BALL = 5 }, isBall),
  "POKE_BALL", "no preference: first ball in order wins")
T.eq(ex.pickBall(nil, { "POKE_BALL", "ULTRA_BALL" }, { ULTRA_BALL = 5 }, isBall),
  "ULTRA_BALL", "no preference: zero-count balls are skipped")
T.eq(ex.pickBall(nil, { "FIX_POTION" }, { FIX_POTION = 2 }, isBall), nil,
  "no balls yields nil")
T.eq(ex.pickBall(nil, nil, {}, isBall), nil, "nil order is safe")

-- ---------- install the wraps the way the game would ----------

local Input = require("src.core.Input")
Input:init()
local StateStack = require("src.core.StateStack")
StateStack:init()

local BattleState = require("src.battle.BattleState")
local realUpdate = BattleState.update
local updateCalls = 0
BattleState.update = function(self, dt)
  updateCalls = updateCalls + 1
end

local Runtime = require("src.mods.Runtime")
Runtime.emit("game.ready", { game = { data = Data } })

-- ---------- the battle fake ----------

local thrown = {}
local said = {}
local function makeBattle(over)
  return {
    phase = "menu",
    kind = "wild",
    game = {
      save = {
        inventory = { POKE_BALL = 3, FIX_POTION = 2 },
        bagOrder = { "FIX_POTION", "POKE_BALL" },
      },
    },
    throwBall = function(self, ball) thrown[#thrown + 1] = ball end,
    say = function(self, text) said[#said + 1] = text end,
    safariAction = function(self, choice)
      self.phase = "messages"
      self.afterQueue = "menu"
      self.safari.balls = self.safari.balls - 1
      thrown[#thrown + 1] = "SAFARI_" .. choice
    end,
    ui = function() end,
  }
end

-- ---------- lifecycle ----------

local battle = makeBattle()
StateStack:push(battle)

local function update()
  BattleState.update(battle, 0)
end

-- the real game returns to the menu when the queue drains (afterQueue);
-- the stub update has no queue, so the test models that transition
local function backToMenu()
  battle.phase = "menu"
end

T.check(not ex.state.edge, "no press yet: no edge")
update()
T.eq(updateCalls, 1, "the stub update ran once")

Input:keypressed("t")
T.check(ex.state.edge, "T on the battle menu latches the edge")
update()
T.eq(#thrown, 1, "T throws the ball")
T.eq(thrown[1], "POKE_BALL", "the first ball in bag order is thrown")
T.eq(battle.game.save.inventory.POKE_BALL, 2, "the ball is consumed")
T.eq(battle.phase, "messages", "the throw leaves the menu phase")
T.eq(battle.afterQueue, "menu", "the throw returns to the menu when done")
T.check(not ex.state.edge, "the edge is consumed")

Input:keypressed("t")
T.check(not ex.state.edge, "auto-repeat while held queues no second throw")
update()
T.eq(#thrown, 1, "still one throw")
Input:keyreleased("t")
backToMenu()

Input:keypressed("t")
T.check(ex.state.edge, "a fresh T after release re-arms")
update()
T.eq(#thrown, 2, "the fresh press throws again")
T.eq(battle.game.save.inventory.POKE_BALL, 1, "second ball consumed")
Input:keyreleased("t")
backToMenu()

-- bag order decides the ball: ULTRA_BALL sits before POKE_BALL
battle.game.save.bagOrder = { "ULTRA_BALL", "POKE_BALL" }
battle.game.save.inventory.ULTRA_BALL = 4
Input:keypressed("t")
update()
T.eq(thrown[#thrown], "ULTRA_BALL", "bag order decides which ball")
T.eq(battle.game.save.inventory.ULTRA_BALL, 3, "ULTRA_BALL consumed")
Input:keyreleased("t")
backToMenu()

-- the saved preference beats bag order (OPTIONS > THROW BALL)
battle.game.save.options = { throwBall = "POKE_BALL" }
battle.game.save.inventory.POKE_BALL = 2
Input:keypressed("t")
update()
T.eq(thrown[#thrown], "POKE_BALL", "the preferred ball wins over bag order")
T.eq(battle.game.save.inventory.POKE_BALL, 1, "the preferred ball consumed")
Input:keyreleased("t")
backToMenu()

-- an unowned preference falls back to the first owned ball
battle.game.save.options.throwBall = "MASTER_BALL"
Input:keypressed("t")
update()
T.eq(thrown[#thrown], "ULTRA_BALL", "an unowned preference falls back")
T.eq(battle.game.save.inventory.ULTRA_BALL, 2, "fallback ball consumed")
Input:keyreleased("t")
backToMenu()

-- no ball in the bag: message, no throw, no turn spent
battle.game.save.inventory = { FIX_POTION = 2 }
battle.game.save.bagOrder = { "FIX_POTION" }
Input:keypressed("t")
update()
T.eq(#thrown, 5, "no ball: nothing thrown")
T.eq(battle.phase, "messages", "the no-ball message leaves the menu")
T.eq(battle.afterQueue, "menu", "the no-ball message returns to the menu")
T.check(said[#said]:find("out\nof POK", 1, true) ~= nil,
  "no-ball message names the missing balls")
Input:keyreleased("t")
backToMenu()

-- trainer battle: still throws (vanilla wastes the ball on the block)
battle.kind = "trainer"
battle.game.save.inventory = { POKE_BALL = 1 }
battle.game.save.bagOrder = { "POKE_BALL" }
Input:keypressed("t")
update()
T.eq(#thrown, 6, "a trainer battle still spends the throw")
T.eq(battle.game.save.inventory.POKE_BALL, nil, "trainer throw consumed the ball")
Input:keyreleased("t")
backToMenu()

-- ---------- guards: no stale edges, no wrong phases ----------

-- an overlay on top of the battle (bag, party, text box) swallows the latch
-- -- real overlays are phase-less, unlike the battle's menu phase
local overlay = {}
StateStack:push(overlay)
Input:keypressed("t")
T.check(not ex.state.edge, "a press over a blocking overlay sets no edge")
update()
T.eq(#thrown, 6, "the overlay press threw nothing")
Input:keyreleased("t")
StateStack:pop()

-- moveSelect: no latch, and a latched edge is consumed without throwing
battle.phase = "moveSelect"
Input:keypressed("t")
T.check(not ex.state.edge, "T in moveSelect sets no edge")
Input:keyreleased("t")
battle.phase = "menu"
Input:keypressed("t")
T.check(ex.state.edge, "edge latches in menu phase")
battle.phase = "moveSelect"
update()
T.eq(#thrown, 6, "an edge consumed outside the menu throws nothing")
T.check(not ex.state.edge, "the stray edge is consumed")
battle.phase = "menu"

-- safari: the safari ball counter owns the throw, never the bag
battle.safari = { balls = 30 }
Input:keypressed("t")
T.check(not ex.state.edge, "T in safari sets no edge")
Input:keyreleased("t")
battle.safari = nil
battle.phase = "menu"

-- old-man demo: input is never read
battle.demo = true
Input:keypressed("t")
T.check(not ex.state.edge, "T in the demo battle sets no edge")
Input:keyreleased("t")
battle.demo = nil

-- a fresh menu-phase press after every guard still works
battle.game.save.inventory = { POKE_BALL = 1 }
battle.game.save.bagOrder = { "POKE_BALL" }
Input:keypressed("t")
T.check(ex.state.edge, "guards never break a normal T press")
update()
T.eq(#thrown, 7, "normal throw after the guards")
Input:keyreleased("t")

-- ---------- options row: pure preference cycling ----------

T.eq(ex.prefIndex(nil), 1, "nil options reads as the first preference")
T.eq(ex.prefIndex({ throwBall = "ULTRA_BALL" }), 3,
  "a saved preference maps to its ladder index")
T.eq(ex.prefIndex({ throwBall = "FIX_POTION" }), 1,
  "an unknown saved value falls back to the first")
T.eq(ex.cyclePref({ throwBall = "POKE_BALL" }, -1), "MASTER_BALL",
  "left on POKE_BALL wraps backward")
T.eq(ex.cyclePref({ throwBall = "MASTER_BALL" }, 1), "POKE_BALL",
  "right on MASTER_BALL wraps forward")
T.eq(ex.cyclePref(nil, 1), "GREAT_BALL", "A on the default row advances once")

-- ---------- safari: the counter owns the throw ----------

-- a fresh press latches (safari keeps the menu phase) and tryThrow's
-- safari branch spends the counter, never the bag
battle.phase = "menu"
battle.safari = { balls = 30 }
Input:keypressed("t")
T.check(ex.state.edge, "T latches in a safari battle menu")
update()
T.eq(thrown[#thrown], "SAFARI_ball", "safari T throws a safari ball")
T.eq(battle.safari.balls, 29, "the safari counter is spent")
T.eq(battle.phase, "messages", "the safari throw left the menu phase")
T.check(not ex.state.edge, "the safari edge is consumed")
Input:keyreleased("t")

-- zero safari balls: the edge is consumed with no throw; the vanilla
-- zero-balls game-over owns the next menu frame
battle.safari.balls = 0
battle.phase = "menu"
local throwsAtZero = #thrown
Input:keypressed("t")
T.check(ex.state.edge, "T still latches at zero safari balls")
update()
T.eq(#thrown, throwsAtZero, "zero-balls T throws nothing")
T.check(not ex.state.edge, "the zero-balls edge is consumed")
T.eq(battle.phase, "menu", "the zero-balls guard leaves the phase alone")
Input:keyreleased("t")
battle.safari = nil

-- ---------- tryThrow's own demo guard ----------

-- the latch never sets an edge over the demo (top.demo), but a manually
-- latched edge must still be dropped by tryThrow, not thrown
battle.demo = true
battle.phase = "menu"
ex.state.edge = true
update()
T.check(not ex.state.edge, "tryThrow drops the edge for the demo battle")
T.eq(#thrown, throwsAtZero, "the demo edge throws nothing")
battle.demo = nil

-- ---------- Input.reset clears the T latch ----------

-- the engine resets all input state on focus/visibility loss and pad
-- disconnect (Game:focus/visible/onResume/recoverInput -> Input:reset); a
-- T released off-focus must not leave the hotkey latched and dead
battle.game.save.inventory = { POKE_BALL = 1 }
battle.game.save.bagOrder = { "POKE_BALL" }
Input:keypressed("t")
T.check(ex.state.edge, "T latches before a reset")
Input:reset()
T.check(not ex.state.edge, "Input:reset clears the latched edge")
T.check(not ex.state.held, "Input:reset clears the held latch")
Input:keypressed("t")
T.check(ex.state.edge, "T re-arms after the reset cleared the held latch")
Input:keyreleased("t")
update()
T.eq(#thrown, 9, "the reset did not break a normal throw")
T.eq(thrown[#thrown], "POKE_BALL", "the post-reset throw is a real throw")
T.check(not ex.state.edge, "the post-reset edge is consumed")

T.check(type(realUpdate) == "function", "real update restored by release")
run.release()
T.finish("throw_ball_hotkey")
