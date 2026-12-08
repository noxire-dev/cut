import { expect, test } from 'vitest';
import { createAI } from './ai';
import { aimDir, createWorld, step, TICK, type Intent, type World } from './sim';

const still = (aimX: number, aimY: number): Intent => ({ aimX, aimY, extend: false, brace: false, moveF: 0, moveR: 0 });

function run(w: World, seconds: number, ia: (t: number) => Intent, ib: (t: number) => Intent) {
  const hits = [];
  for (let t = 0; t < seconds; t += TICK) {
    step(w, ia(t), ib(t));
    hits.push(...w.hits);
  }
  return hits;
}

// B winds up on its right, then cuts across the body with arms extended.
const sideCut = (t: number): Intent => (t < 0.5 ? still(0.9, 0.2) : { ...still(-0.8, 0.1), extend: true });

test('a cut lands on a fighter whose blade is out of the way', () => {
  const w = createWorld(1.45);
  const hits = run(w, 1.2, () => still(0, -1), sideCut);
  expect(hits.map((h) => h.on)).toEqual([w.a]);
});

test('a blade held in the path of the cut stops it', () => {
  const w = createWorld(1.45);
  let bound = false;
  const hits = run(w, 1.2, () => { bound ||= !!w.contact; return still(-0.15, 0.9); }, sideCut);
  expect(bound).toBe(true);
  expect(hits).toEqual([]);
});

test('a blade laid slowly on the body does not cut', () => {
  const w = createWorld(1.3);
  w.b.dir.copy(aimDir(w.b, 0.9, 0.1)); // start out to the side, arms already extended
  w.b.ext = 1;
  w.a.dir.copy(aimDir(w.a, 0, 1)); // defender's blade already raised, clear of both bodies
  const hits = run(w, 4, () => still(0, 1), (t) => ({ ...still(0.9 - t * 0.4, 0.1), extend: true }));
  expect(hits).toEqual([]);
});

test('in a bind, the blade met nearer its grip gives way less', () => {
  const w = createWorld(1.6);
  // A holds an upright guard. B leans a level blade against it and pushes across.
  const aimA = still(0, 0.8);
  const aimB = (t: number) => still(Math.max(-0.5, 0.5 - t), 0.15);
  run(w, 1.5, () => aimA, aimB);
  expect(w.contact).not.toBeNull();
  expect(w.contact!.armA).toBeLessThan(w.contact!.armB);
  const offA = w.a.dir.angleTo(aimDir(w.a, 0, 0.8));
  const offB = w.b.dir.angleTo(aimDir(w.b, -0.5, 0.15));
  expect(offB).toBeGreaterThan(offA * 1.5);
  // Each blade is pushed off its aim in proportion to its own arm.
  expect(offB / offA).toBeCloseTo(w.contact!.armB / w.contact!.armA, 0);
});

test('two AIs fight: blades meet, someone gets cut, nothing blows up', () => {
  let seed = 7;
  const rand = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 2 ** 32);
  let w = createWorld();
  let a = createAI(rand), b = createAI(rand);
  let hits = 0, binds = 0;
  for (let t = 0; t < 120; t += TICK) {
    step(w, a(w, w.a, w.b, TICK), b(w, w.b, w.a, TICK));
    if (w.contact) binds++;
    expect(Number.isFinite(w.a.dir.x + w.b.dir.x + w.a.pos.x + w.b.pos.x)).toBe(true);
    if (w.hits.length) {
      hits++;
      w = createWorld();
      a = createAI(rand);
      b = createAI(rand);
    }
  }
  expect(binds).toBeGreaterThan(100);
  expect(hits).toBeGreaterThan(3);
});
