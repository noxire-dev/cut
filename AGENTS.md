# CUT

A Godot 4.6 prototype of one mechanic: a lock-on samurai duel where the mouse is the tip of the
sword and blades physically stop each other. There is no parry button. A guard is a blade in the
way, and a bind is won by leverage (meet his blade near your hands) and pressure (aim past the
contact). The wheel raises and lowers the hands (Shift+mouse moves them any way) while the tip keeps its spot, which levels a tilted blade,
brings the grip to the contact, or sets up a thrust under his guard. A cut to the body or the head kills. A cut to an arm takes that hand off the sword (one hand holds a weaker blade) and a cut to a leg takes the leg, so he hobbles on the other; the second wound of either kind fells him. From the front a man's hands and blade cover his arms and legs, so limbs are mostly lost when he extends or is caught from the side. The fight is one against one or one against two (keys 1 and 2), with Q
moving the lock, and so the camera, to the other man. V switches the camera between over the shoulder and first person; Ctrl+mouse turns the eyes (camera only, never the sim) and letting go brings them back. With the arms extended the whole sword travels sideways with the blade (`Sim.SWEEP`), so a cut is drawn through him. Extending also steps him in by `Sim.LUNGE` and letting go steps him back; the reticle's ring is drawn firm while that would reach the man he faces. Space dashes (`Sim.DASH` metres in `Sim.DASH_TIME`, the way he steps or straight back), and a man with his arms out turns slowly (`Sim.COMMIT`), so a dash past a cut leaves you at his side.

Key 3 plays the clearing, the first piece of the game around the duel: you walk in with your sword
sheathed, a man speaks (E hears him out, F draws), you fight, and when he has lost a limb he drops
his sword and kneels. F sheathes and spares him; a cut kills him. The ending says which you did and
whether you listened first.

It exists to answer whether that feels good. It is not the game yet. Where it is headed: an old
samurai's road to redemption, in small hand-made places walked with the sword sheathed.

## Layout

- `sim.gd`: the fight. No rendering, no input, fixed 120 Hz ticks. `fighters[0]` is the player. Fighters act only through `Sim.Intent`.
- `ai.gd`: the opponent, producing an `Intent` like the player does. He guards toward a wind-up, and judges each cut of yours once: stand, dash back out, or dash past it and cut (`DODGE`, `FLANK`); he comes in as you pull a spent cut back (`PUNISH`). With `yields` set he gives up once a limb is gone.
- `encounter.gd`: the clearing as a story: walk, talk, duel, yielded, end. Pure logic over the sim's state; it holds the lines and the endings and decides nothing about who gets cut.
- `main.gd` + `main.tscn`: camera, input, HUD, round flow. Decides nothing about who gets cut.
- `fighter_view.gd`: one low-poly swordsman, built in code from the sim's measurements, arms bent to reach the sword.
- `gore.gd`: what a cut leaves. A felled man becomes a ragdoll: one rigid body per bone (`FighterView.bones()`), joined where `FighterView.joints()` says. A cut divides every body it passes through along the plane the blade moved in (`Sim.Hit.dir` x `Sim.Hit.vel`), caps both faces with flesh, and each joint stays with the half its anchor is on, so what is cut off falls away. Pieces stay cuttable (`sweep`), up to `MAX_CHUNKS`. This is the one place Godot physics (Jolt) is used. Set a new body's velocity, never an impulse: its mass has not reached the physics server yet.
- `blood.gd`: spraying wounds (which can ride a moving piece), drops, the splats they leave on the ground, and the stains (Decals) they leave on any body registered with `land_on`.
- `psx.gd` + `psx*.gdshader*`: the PlayStation look per surface (vertex snap, affine textures, vertex lighting) and every texture, generated at startup.
- `post.gdshader`: 15-bit colour and dither on the low-res frame. `grain.gdshader`: film grain and vignette over everything.
- `sfx.gd`: sounds, synthesised at startup. `main.gd` decides when: a hard bind clangs and knocks the camera back, a cut stops the picture (longer for a kill) and carries the camera the way the blade went, a dash scrapes and throws dirt.
- `tests/run.gd`: the rules that can break (guard stops a cut, slow touch doesn't cut, leverage, wounds, how a body is cut apart).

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
godot --path . -- --first            # start in first person (V switches)
godot --path . -- --story            # start in the clearing (key 3)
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
- Anything visible was looked at: run `--shots` and open title, hands, lunge, lunge_first, dash, fight, first, look, bound, over, arm, wounds, spray, slices, blood, road, talk, yield, spared, fallen, two, paused.
- The controls on the title card (`HELP` in `main.gd`) still match `_unhandled_input` and `_player`, and the bottom-bar hints (`_hint_text`, and `Encounter.prompt` in the clearing) still say true things.
