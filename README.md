# Throw Ball Hotkey

In battle, press **T** on the main battle menu (FIGHT / PKMN / ITEM / RUN)
to instantly throw a POKé BALL — the ball is consumed and the turn is
spent, exactly as if you had picked it from the ITEM menu.

Try it: start a wild battle, press T.

## What it does

- Watches `Input.keypressed` for `t`. T is not a Game Boy button, so the
  press never reaches the battle's button bindings and is free to steal.
  Auto-repeat while held is latched, so the ball never double-throws.
- The press is latched only while the battle menu is the top state, so a
  T pressed over another menu (bag, party, text box) can never fire the
  instant that box closes.
- The throw runs the full vanilla toss chain: wild catch with wobbles,
  the trainer block ("The trainer blocked the BALL!"), and the ghost
  dodge all play as they do from the bag. Throwing still works against
  trainers, wasting the ball like vanilla.
- **OPTIONS > THROW BALL** picks the preferred ball (POKé / GREAT / ULTRA /
  MASTER). T throws the preferred ball when you own one, else falls back
  to the first ball in bag order — the same order the in-battle ball menu
  lists them. The choice is saved with your options.
- In the **Safari Zone** T throws a SAFARI BALL from the safari counter —
  the only ball available there — and the preference is ignored.
- No ball in the bag: T prints "You're all out of POKé BALLs!" and
  returns you to the menu without spending the turn.
- The old-man catch demo never reads player input; T does nothing there.

## Rebinding with Mods Hotkeys

With the **Mods Hotkeys** mod installed, the T hotkey appears in
OPTIONS > MODS HOTKEYS as **Throw Ball Hotkey — T**. Rebinding it works
for any trigger — another key, a pad button, or a combo: Mods Hotkeys
re-emits the original T press, so the rebound trigger throws exactly
like T. The default T keeps working alongside the rebind, and SELECT on
the row resets it.

## Notes

- T is the desktop keyboard default and is not rebindable on its own
  (the bindings menu covers Game Boy buttons only); use Mods Hotkeys to
  change it.
