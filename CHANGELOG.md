# Changelog

## [1.1.1] - 2026-08-05

### Fixed

- The T latch now clears whenever the engine resets input state (focus or
  visibility loss, pad disconnect): a T released while the window was out
  of focus previously left the hotkey dead for the whole session.
- Removed an unreachable negative-wrap branch in the ball-preference cycler
  (Lua 5.1 `%` is always floored).

### Changed

- The preference wrap arithmetic was extracted into pure `prefIndex` /
  `cyclePref` helpers and exported for headless tests; the option row and
  the throw path share them.

## [1.1.0] - 2026-08-04

### Added

- OPTIONS gains a THROW BALL row (POKé / GREAT / ULTRA / MASTER): T throws
  the preferred ball when the player owns one, else falls back to the
  first ball in bag order. The choice persists through options.lua
  (survives New Game and Continue).
- In the Safari Zone T now throws a SAFARI BALL from the safari counter
  (the only ball available there); the preference is ignored.
- The T hotkey integrates with Mods Hotkeys: it is detected from the
  source (`throw_ball_hotkey|main.lua|key:t`) and any rebind re-emits the
  original T press, so a rebound key, pad button or combo throws exactly
  like T. Covered by a cross-mod integration test.

## [1.0.0] - 2026-08-04

### Added

- Pressing T on the main battle menu instantly throws the first POKé BALL
  in the bag (consumed, turn spent, full vanilla toss chain).
