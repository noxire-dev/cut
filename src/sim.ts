// The duel, with no rendering and no input: two fighters, two blades, fixed ticks.
// A blade is a unit direction on a spring toward where its fighter aims. Blades
// collide as line segments, so a guard is geometry and a bind is two springs
// pushing through one contact point.
import { Vector3 } from 'three';

export const BLADE = 0.95; // metres, guard to tip
export const YAW = 1.6; // radians of blade yaw at aim x = ±1
export const PITCH = 1.25;
export const CUT_SPEED = 4; // m/s a blade point needs to cut
export const THRUST_SPEED = 2.5; // m/s along the blade for the tip to pierce
export const TICK = 1 / 120;

const UP = new Vector3(0, 1, 0);
const SUBSTEPS = 4;
const GRIP = 0.25; // the hands turn the sword about a point this far up the blade
const SPRING = 220;
const BRACE = 2; // spring multiplier while bracing
const BRACE_TOP_SPEED = 5; // rad/s: a braced blade is too slow to cut
const THICKNESS = 0.05;
const CONTACT_K = 30000;
const CONTACT_C = 100;
const CONTACT_MAX = 4000;
const LEVERAGE = 1.5;
const WALK = 1.8;
const REACH = 0.4; // how far the arms extend

export type Intent = {
  aimX: number; // -1..1, where the tip should point, relative to facing the opponent
  aimY: number;
  extend: boolean;
  brace: boolean;
  moveF: number;
  moveR: number;
};

export type Fighter = {
  pos: Vector3;
  bodyVel: Vector3;
  facing: Vector3;
  right: Vector3;
  dir: Vector3; // blade direction, unit
  vel: Vector3; // d(dir)/dt
  hilt: Vector3;
  hiltVel: Vector3;
  tip: Vector3;
  ext: number;
  alive: boolean;
};

// arm: distance from the grip point to the contact, along that fighter's blade.
// The smaller arm has the leverage.
export type Contact = { point: Vector3; force: number; armA: number; armB: number };
export type Hit = { by: Fighter; on: Fighter; point: Vector3 };
export type World = { a: Fighter; b: Fighter; contact: Contact | null; hits: Hit[]; lastN: Vector3 | null };

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

export function aimDir(f: Fighter, x: number, y: number): Vector3 {
  const yaw = clamp(x, -1, 1) * YAW;
  const pitch = clamp(y, -1, 1) * PITCH;
  return new Vector3()
    .addScaledVector(f.facing, Math.cos(pitch) * Math.cos(yaw))
    .addScaledVector(f.right, Math.cos(pitch) * Math.sin(yaw))
    .addScaledVector(UP, Math.sin(pitch));
}

function face(w: World) {
  for (const [f, o] of [[w.a, w.b], [w.b, w.a]]) {
    f.facing.subVectors(o.pos, f.pos).setY(0).normalize();
    f.right.crossVectors(f.facing, UP);
  }
}

function hold(f: Fighter, h: number) {
  const prev = f.hilt.clone();
  f.hilt
    .copy(f.pos)
    .addScaledVector(UP, 1.2)
    .addScaledVector(f.facing, 0.45 + REACH * f.ext)
    .addScaledVector(f.dir, -GRIP);
  f.tip.copy(f.hilt).addScaledVector(f.dir, BLADE);
  if (h > 0) f.hiltVel.subVectors(f.hilt, prev).divideScalar(h);
}

function fighter(z: number): Fighter {
  const v = () => new Vector3();
  return {
    pos: new Vector3(0, 0, z), bodyVel: v(), facing: v(), right: v(), dir: v(), vel: v(),
    hilt: v(), hiltVel: v(), tip: v(), ext: 0, alive: true,
  };
}

export function createWorld(gap = 5): World {
  const w: World = { a: fighter(gap / 2), b: fighter(-gap / 2), contact: null, hits: [], lastN: null };
  face(w);
  for (const f of [w.a, w.b]) {
    f.dir.copy(aimDir(f, 0, 0.1));
    hold(f, 0);
  }
  return w;
}

// Closest points between segments p1-q1 and p2-q2 (Ericson, Real-Time Collision Detection).
function closest(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) {
  const d1 = q1.clone().sub(p1);
  const d2 = q2.clone().sub(p2);
  const r = p1.clone().sub(p2);
  const a = d1.dot(d1), e = d2.dot(d2), f = d2.dot(r), c = d1.dot(r), b = d1.dot(d2);
  const denom = a * e - b * b;
  let s = denom > 1e-9 ? clamp((b * f - c * e) / denom, 0, 1) : 0;
  let t = (b * s + f) / e;
  if (t < 0) { t = 0; s = clamp(-c / a, 0, 1); }
  else if (t > 1) { t = 1; s = clamp((b - c) / a, 0, 1); }
  return { s, t, c1: p1.clone().addScaledVector(d1, s), c2: p2.clone().addScaledVector(d2, t) };
}

function strike(x: Fighter, y: Fighter): Hit | null {
  const from = x.hilt.clone().addScaledVector(x.dir, BLADE * 0.2);
  const at = (h: number) => y.pos.clone().addScaledVector(UP, h);
  const parts: [Vector3, Vector3, number][] = [
    [at(0.9), at(1.42), 0.19], // torso
    [at(1.58), at(1.66), 0.12], // head
  ];
  for (const [lo, hi, radius] of parts) {
    const c = closest(from, x.tip, lo, hi);
    if (c.c1.distanceTo(c.c2) > radius) continue;
    const s = 0.2 + 0.8 * c.s;
    const v = x.hiltVel.clone().addScaledVector(x.vel, s * BLADE).sub(y.bodyVel);
    if (v.length() > CUT_SPEED || (s > 0.9 && v.dot(x.dir) > THRUST_SPEED)) {
      return { by: x, on: y, point: c.c1 };
    }
  }
  return null;
}

function substep(w: World, ia: Intent, ib: Intent, h: number) {
  const { a, b } = w;
  const pairs: [Fighter, Intent][] = [[a, ia], [b, ib]];

  for (const [f, i] of pairs) {
    f.bodyVel.set(0, 0, 0);
    if (!f.alive) continue;
    f.bodyVel.addScaledVector(f.facing, i.moveF).addScaledVector(f.right, i.moveR).clampLength(0, 1).multiplyScalar(WALK);
    f.pos.addScaledVector(f.bodyVel, h);
  }
  const gap = a.pos.distanceTo(b.pos);
  if (gap < 0.9) {
    const push = a.pos.clone().sub(b.pos).setLength((0.9 - gap) / 2);
    a.pos.add(push);
    b.pos.sub(push);
  }
  face(w);

  const acc = pairs.map(([f, i]) => {
    f.ext += clamp((f.alive && i.extend ? 1 : 0) - f.ext, -4 * h, 9 * h);
    const k = !f.alive ? 40 : i.brace ? SPRING * BRACE : SPRING;
    const target = f.alive ? aimDir(f, i.aimX, i.aimY) : aimDir(f, 0.5, -1);
    hold(f, h);
    return target.sub(f.dir).multiplyScalar(k).addScaledVector(f.vel, -1.7 * Math.sqrt(k));
  });

  w.contact = null;
  if (a.alive && b.alive) {
    const c = closest(a.hilt, a.tip, b.hilt, b.tip);
    const n = c.c1.clone().sub(c.c2);
    let d = n.length();
    if (d > 1e-6) n.divideScalar(d);
    else n.copy(w.lastN ?? UP);
    // A normal that flips between substeps, away from either tip, means the
    // blades passed through each other. Keep the old side and call it depth.
    const interior = c.s > 0.02 && c.s < 0.98 && c.t > 0.02 && c.t < 0.98;
    if (w.lastN && interior && d < 0.2 && n.dot(w.lastN) < -0.3) {
      n.copy(w.lastN);
      d = -d;
    }
    w.lastN = d < 0.4 ? n.clone() : null;
    const depth = THICKNESS - d;
    if (depth > 0) {
      const armA = c.s * BLADE - GRIP;
      const armB = c.t * BLADE - GRIP;
      const closing = a.hiltVel.clone().addScaledVector(a.vel, c.s * BLADE)
        .sub(b.hiltVel).addScaledVector(b.vel, -c.t * BLADE).dot(n);
      const force = clamp(CONTACT_K * depth - CONTACT_C * closing, 0, CONTACT_MAX);
      acc[0].addScaledVector(n, force * armA * LEVERAGE);
      acc[1].addScaledVector(n, -force * armB * LEVERAGE);
      w.contact = { point: c.c1.add(c.c2).multiplyScalar(0.5), force, armA, armB };
    }
  }

  pairs.forEach(([f, i], k) => {
    f.vel.addScaledVector(acc[k], h);
    f.vel.addScaledVector(f.dir, -f.vel.dot(f.dir));
    if (f.alive && i.brace) f.vel.clampLength(0, BRACE_TOP_SPEED);
    f.dir.addScaledVector(f.vel, h).normalize();
  });

  if (a.alive && b.alive) {
    for (const hit of [strike(a, b), strike(b, a)]) {
      if (!hit) continue;
      hit.on.alive = false;
      w.hits.push(hit);
    }
  }
}

/** Advance one tick. `w.hits` holds the hits that landed during it. */
export function step(w: World, ia: Intent, ib: Intent, dt = TICK) {
  w.hits = [];
  for (let i = 0; i < SUBSTEPS; i++) substep(w, ia, ib, dt / SUBSTEPS);
}
