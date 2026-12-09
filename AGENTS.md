# CUT

A Godot 4.6 prototype of one mechanic: a lock-on samurai duel where the mouse is the tip of the
sword and blades physically stop each other. There is no parry button. A guard is a blade in the
way, and a bind is won by leverage (meet his blade near your hands) and pressure (aim past the
contact). Shift+mouse moves the hands while the tip keeps its spot, which levels a tilted blade,
brings the grip to the contact, or sets up a thrust under his guard. One clean cut fells a man. The fight is one against one or one against two (keys 1 and 2), with Q
or the wheel moving the lock, and so the camera, to the other man.

It exists to answer whether that feels good. It is not the game yet.

## Layout

- `sim.gd`: the fight. No rendering, no input, fixed 120 Hz ticks. `fighters[0]` is the player. Fighters act only through `Sim.Intent`.
- `ai.gd`: the opponent, producing an `Intent` like the player does.
- `main.gd` + `main.tscn`: camera, input, HUD, round flow. Decides nothing about who gets cut.
- `fighter_view.gd`: one fighter's meshes, built from the sim's measurements.
- `sfx.gd`: sounds, synthesised at startup. `grain.gdshader`: film grain and vignette.
- `tests/run.gd`: the rules that can break (guard stops a cut, slow touch doesn't cut, leverage).

Tuning constants sit at the top of `sim.gd`. Change feel there, not in the view.
The sim does not use Godot physics: blades are two line segments resolved by hand in `_substep`.

## Try a change

```
godot --path .                       # play
godot --path . -- --demo             # AI against AI
godot --path . -- --demo --foes=2    # the same, one against two
godot --path . -- --shots=.shots     # save a PNG of every state, then quit
```

## Checks

```
godot --headless --path . --import                  # once, and after adding a class_name
godot --headless --path . --script tests/run.gd     # exit code 1 on failure
```

## Finishing a change

- The test run prints `0 failed`.
- A rule change in `sim.gd` has a test in `tests/run.gd`.
- Anything visible was looked at: run `--shots` and open title, hands, fight, bound, over, two, paused.
- The controls on the title card (`HELP` in `main.gd`) still match `_unhandled_input` and `_player`, and the bottom-bar hints (`_hint_text`) still say true things.
