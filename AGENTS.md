# CUT

A prototype of one mechanic: a lock-on samurai duel where the mouse is the tip of the sword and
blades physically stop each other. There is no parry button. A guard is a blade in the way, and a
bind is won by leverage (meet his blade near your hands) and pressure (aim past the contact).
One clean cut ends the round.

It exists to answer whether that feels good. It is not the game yet.

## Layout

- `src/sim.ts`: the duel. No rendering, no input, fixed 120 Hz ticks. Fighters act only through `Intent`.
- `src/ai.ts`: the opponent, producing an `Intent` like the player does.
- `src/main.ts`: three.js view, mouse and keys, sound, HUD. Decides nothing about who gets cut.
- `src/sim.test.ts`: the rules that can break (guard stops a cut, slow touch doesn't cut, leverage).
- `index.html`: HUD markup and CSS.

Tuning constants sit at the top of `sim.ts`. Change feel there, not in the view.

## Try a change

```
npm run dev            # http://localhost:5173
```

`/?demo` runs AI against AI, for watching and for screenshots without a mouse.
Where the browser refuses pointer lock (embedded panes), aim falls back to pointer position.

## Checks

```
npm run check          # tsc + vitest
```

## Finishing a change

- `npm run check` passes.
- A rule change in `sim.ts` has a test in `sim.test.ts`.
- Anything visible was looked at in the browser: title, fight, bound blades, round over, paused.
- The controls on the title card (`HELP` in `main.ts`) still match the input code.
