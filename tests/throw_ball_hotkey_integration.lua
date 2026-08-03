-- Integration: load mods_hotkeys + throw_ball_hotkey through the real
-- loader, let mods_hotkeys detect the T hotkey from this mod's real
-- source, rebind it, and drive the full chain: the rebound key's press
-- re-emits the original "t" through Game:keypressed -> Input:keypressed
-- -> the mod's latch -> the wrapped BattleState.update throws the ball.
-- Run: POKEPORT_DATA_DIR=tests/fixture_data luajit mods/throw_ball_hotkey/tests/throw_ball_hotkey_integration.lua
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local Data = require("src.core.Data")
Data:load()

local run = T.sdk.loadMods(
  { "mods/throw_ball_hotkey", "mods/mods_hotkeys" }, { data = Data })
T.eq(#run.errors, 0, "both mods load clean (" .. tostring(run.errors[1]) .. ")")

local tbh = run.loader.exports.throw_ball_hotkey
local mhk = run.loader.exports.mods_hotkeys

-- --------------------------------------------------- stub the seams

local Game = require("src.core.Game")
local Input = require("src.core.Input")
Input:init()

-- Game key events record AND forward to the real Input, so a re-emitted
-- "t" really reaches the mod's Input.keypressed wrap (mods_hotkeys wraps
-- Game.keypressed; throw_ball_hotkey wraps Input.keypressed)
local received = {}
Game.keypressed = function(self, key)
  received[#received + 1] = { "key", key }
  Input:keypressed(key)
end
Game.keyreleased = function(self, key)
  received[#received + 1] = { "rel", key }
  Input:keyreleased(key)
end
Game.gamepadpressed = function(self, joy, button)
  received[#received + 1] = { "pad", button }
end
Game.gamepadreleased = function(self, joy, button)
  received[#received + 1] = { "padrel", button }
end

local BattleState = require("src.battle.BattleState")
BattleState.update = function(self, dt)
  received[#received + 1] = { "update", dt }
end

-- the loader seam mods_hotkeys reads at game.ready: Game.mods must be
-- the live loader (scanMods reads the mods' real sources through its fs)
Game.mods = run.loader
run.loader.modOptions = {}
Game.save = { options = {} }

-- the battle on top of the stack
local StateStack = require("src.core.StateStack")
StateStack:init()
local thrown = {}
local battle = {
  phase = "menu",
  kind = "wild",
  game = { save = {
    inventory = { POKE_BALL = 3 },
    bagOrder = { "POKE_BALL" },
    options = {},
  } },
  throwBall = function(self, ball) thrown[#thrown + 1] = ball end,
  say = function(self, text) end,
  safariAction = function(self, choice) thrown[#thrown + 1] = "SAFARI_" .. choice end,
}
StateStack:push(battle)

-- -------------------------------------------------- game.ready install

run.loader.events:emit("game.ready", { game = Game })
T.neq(Game._modsHotkeysInstalled, nil, "mods_hotkeys wraps installed")
T.neq(Input.keypressed, nil, "throw_ball_hotkey Input wrap installed")

-- --------------------------------------------------------- detection

local hotkeyId = "throw_ball_hotkey|main.lua|key:t"
local hk = mhk.state.hotkeys[hotkeyId]
T.neq(hk, nil, "the T hotkey is detected from the mod's real source")
T.eq(hk.pieces[1].kind, "key", "detected as a keyboard trigger")
T.eq(hk.pieces[1].name, "t", "detected trigger is T")
T.eq(mhk.currentTrigger(hotkeyId), "T", "row shows the default trigger")

-- --------------------------------------------- rebind + translation

mhk.setRebinds({ [hotkeyId] = { pieces = { { kind = "key", name = "f6" } } } })
mhk.applyRebinds()
T.eq(mhk.state.rebinds[hotkeyId] ~= nil, true, "rebind is live")
T.eq(mhk.currentTrigger(hotkeyId), "F6", "row shows the rebound trigger")

-- press F6: mods_hotkeys re-emits the original "t" press through
-- Game:keypressed -> Input:keypressed -> the mod's latch
received = {}
Game.keypressed(Game, "f6")
local sawT, sawF6 = false, false
for _, ev in ipairs(received) do
  if ev[1] == "key" and ev[2] == "t" then sawT = true end
  if ev[1] == "key" and ev[2] == "f6" then sawF6 = true end
end
T.eq(sawT, true, "the rebound key re-emits the original T press")
T.eq(sawF6, true, "the rebound key passes through to the engine")
T.check(tbh.state.edge, "the re-emitted T press latches the mod")

BattleState.update(battle, 0)
T.eq(#thrown, 1, "the rebound press throws the ball")
T.eq(thrown[1], "POKE_BALL", "the thrown ball is the bag's ball")
T.eq(battle.game.save.inventory.POKE_BALL, 2, "the ball was consumed")
T.eq(battle.phase, "messages", "the throw left the menu phase")

-- release F6: the original "t" release is re-emitted, clearing the latch
received = {}
Game.keyreleased(Game, "f6")
T.check(not tbh.state.held, "the re-emitted release clears the held latch")

-- held auto-repeat never double-throws
battle.phase = "menu"
received = {}
Game.keypressed(Game, "f6")
Game.keypressed(Game, "f6")
local tCount = 0
for _, ev in ipairs(received) do
  if ev[1] == "key" and ev[2] == "t" then tCount = tCount + 1 end
end
T.eq(tCount, 1, "auto-repeat fires the original once")
BattleState.update(battle, 0)
T.eq(#thrown, 2, "one throw from the held press")
Game.keyreleased(Game, "f6")

-- the default T press still works alongside the rebind
-- (the engine's add-never-remove rebind philosophy)
battle.phase = "menu"
Game.keypressed(Game, "t")
T.check(tbh.state.edge, "the default T press still latches")
BattleState.update(battle, 0)
T.eq(#thrown, 3, "the default T still throws")
Game.keyreleased(Game, "t")

-- reset the row: F6 stops translating, T is the only trigger again
mhk.setRebinds({})
mhk.applyRebinds()
received = {}
Game.keypressed(Game, "f6")
local tAfterReset = false
for _, ev in ipairs(received) do
  if ev[1] == "key" and ev[2] == "t" then tAfterReset = true end
end
T.check(not tAfterReset, "after reset the rebound key emits nothing")

T.finish("throw_ball_hotkey_integration")
