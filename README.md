# CUT

A sword-fighting prototype in Godot 4.6. You lock on to a man and the mouse becomes the tip of
your sword. There is no parry button: a guard is your blade in the way of his, and when blades
meet you win by leverage and pressure, the way a real bind is won. A cut to the body or the head ends it. A cut to an arm or a leg
maims, and he fights on with what is left. Bodies come apart along the line your blade took.

The clearing (key 3) is the first scene of the game this is growing into: an old samurai who did
terrible things, and whether he can be anything else. You walk in with your sword sheathed, a man
speaks, and it ends with him on his knees and a choice.

It looks like a black-and-white samurai film shot on a PlayStation. Blood is the only colour.
Every model, texture and sound is generated in code, so there are no asset files.

## Play

Install [Godot 4.6](https://godotengine.org/download), then from this folder:

```
godot --path .
```

| | |
|---|---|
| Mouse | the tip of your sword |
| Space | dash the way you are stepping, or straight back if you are standing still. A short burst you cannot steer, then a moment before the next |
| Left button | step in and extend the arms, so a cut or thrust reaches; you step back as you let go. The ring around the reticle firms when a cut would reach him |
| Right button | brace: win the push, too slow to cut |
| Wheel | raise or lower your hands while the tip stays |
| Shift + mouse | move your hands any way; the middle button recentres them |
| W A S D | step |
| Q | face the other man |
| 1 / 2 | one or two ronin |
| 3 | the clearing: a man is waiting. E hears him out, F draws or sheathes |
| Ctrl + mouse | look around while the sword stays put; let go and your eyes return to him |
| V | first person, or back over the shoulder |
| R, H, Esc, F11 | new round, hints, pause, fullscreen |

Watch the AI fight itself with `godot --path . -- --demo` (add `--foes=2` for one against two, `--first` to start in first person).

## Work on it

`AGENTS.md` is the map: what each file does, how to run the tests, and what to check before
calling a change finished. The short version:

```
godot --headless --path . --import                  # once, and after adding a class_name
godot --headless --path . --script tests/run.gd     # must print "0 failed"
godot --path . -- --shots=.shots                    # a PNG of every state, to look at
```

The fight rules live in `sim.gd` and have no rendering or input in them. Tune feel with the
constants at the top of that file.
