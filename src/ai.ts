// The opponent. It plays through the same Intent the player does, so it wins
// and loses binds by the same physics.
import { PITCH, YAW, type Fighter, type Intent, type World } from './sim';

const ATTACKS: { from: [number, number]; to: [number, number] }[] = [
  { from: [0, 0.95], to: [0, -0.25] }, // men: straight down
  { from: [0.6, 0.85], to: [-0.5, -0.5] }, // kesa: diagonal
  { from: [-0.6, 0.85], to: [0.5, -0.5] },
  { from: [0.95, 0.15], to: [-0.7, -0.05] }, // do: across the body
  { from: [-0.95, 0.15], to: [0.7, -0.05] },
  { from: [0, -0.1], to: [0, 0.1] }, // tsuki: thrust
];

export function createAI(rand: () => number = Math.random) {
  let state: 'guard' | 'windup' | 'cut' | 'recover' = 'guard';
  let t = 0;
  let wait = 1 + rand() * 1.5;
  let atk = ATTACKS[0];
  let x = 0, y = 0.1;
  let seenX = 0, seenY = 0; // where it believes the opponent's tip is, 0.18 s late
  let bound = 0, open = 0, strafe = 1;

  const toward = (tx: number, ty: number, speed: number, dt: number) => {
    const dx = tx - x, dy = ty - y;
    const m = Math.min(1, (speed * dt) / (Math.hypot(dx, dy) || 1));
    x += dx * m;
    y += dy * m;
  };

  return (w: World, me: Fighter, foe: Fighter, dt: number): Intent => {
    const gap = me.pos.distanceTo(foe.pos);
    const v = foe.tip.clone().sub(me.hilt);
    const f = v.dot(me.facing), r = v.dot(me.right);
    const lag = Math.min(1, dt / 0.18);
    seenX += (Math.atan2(r, f) / YAW - seenX) * lag;
    seenY += (Math.atan2(v.y, Math.hypot(f, r)) / PITCH - seenY) * lag;
    bound = w.contact ? bound + dt : 0;
    open = foe.dir.dot(foe.facing) < 0.3 ? open + dt : 0; // their point is off me
    t += dt;

    let moveF = 0, moveR = 0, extend = false;
    if (state === 'guard') {
      toward(seenX * 0.6, 0.1 + seenY * 0.6, 3, dt); // put the blade between theirs and me
      moveF = Math.max(-1, Math.min(1, (gap - 2) * 2));
      moveR = strafe * 0.25;
      if (rand() < dt * 0.3) strafe = -strafe;
      if (gap < 2.4) wait -= dt;
      if (wait <= 0 || (open > 0.25 && gap < 2.2)) {
        state = 'windup';
        t = 0;
        atk = ATTACKS[Math.floor(rand() * ATTACKS.length)];
      }
    } else if (state === 'windup') {
      toward(atk.from[0], atk.from[1], 6, dt);
      moveF = gap > 1.4 ? 1 : 0;
      if (t > 0.38) { state = 'cut'; t = 0; }
    } else if (state === 'cut') {
      toward(atk.to[0], atk.to[1], 14, dt);
      extend = true;
      moveF = gap > 1.3 ? 0.6 : 0;
      if (t > 0.4) { state = 'recover'; t = 0; }
    } else {
      toward(0, 0.1, 2.5, dt); // slow back to guard: this is the opening
      moveF = -0.6;
      if (t > 0.6) { state = 'guard'; wait = 1 + rand() * 1.8; }
    }
    return { aimX: x, aimY: y, extend, brace: state === 'guard' && bound > 0.4, moveF, moveR };
  };
}
