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
- `fighter_view.gd`: one low-poly swordsman, built in code from the sim's measurements, arms bent to reach the sword.
- `gore.gd`: what a cut leaves. A felled man becomes rigid bodies made of his own meshes, sliced along the plane the blade moved in (`Sim.Hit.dir` x `Sim.Hit.vel`), each cut face capped with flesh. Pieces stay cuttable (`sweep`), up to `MAX_CHUNKS`. This is the one place Godot physics is used, and pieces only collide with the ground.
- `blood.gd`: spraying wounds (which can ride a moving piece), drops, the splats they leave on the ground, and the stains (Decals) they leave on any body registered with `land_on`.
- `psx.gd` + `psx*.gdshader*`: the PlayStation look per surface (vertex snap, affine textures, vertex lighting) and every texture, generated at startup.
- `post.gdshader`: 15-bit colour and dither on the low-res frame. `grain.gdshader`: film grain and vignette over everything.
- `sfx.gd`: sounds, synthesised at startup.
- `tests/run.gd`: the rules that can break (guard stops a cut, slow touch doesn't cut, leverage).

The look: a black-and-white film shot on a PlayStation, where blood is the only colour. The world
renders at 426x240 inside `View/Port` (a SubViewport) and is scaled up unfiltered; the HUD is drawn
at full resolution on top. There are no model, image or audio files: add world nodes to `_stage`,
not to the root, and give meshes a `Psx.mat` so they snap and dither with the rest.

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
- A rule change in `sim.gd` or a change to how `gore.gd` cuts has a test in `tests/run.gd`.
- Anything visible was looked at: run `--shots` and open title, hands, fight, bound, over, spray, slices, blood, two, paused.
- The controls on the title card (`HELP` in `main.gd`) still match `_unhandled_input` and `_player`, and the bottom-bar hints (`_hint_text`) still say true things.
