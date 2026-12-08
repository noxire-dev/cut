// View, input and sound around the sim. Nothing here decides who gets cut.
import * as THREE from 'three';
import { createAI } from './ai';
import { BLADE, CUT_SPEED, PITCH, TICK, YAW, createWorld, step, type Fighter, type Intent } from './sim';

const $ = (id: string) => document.getElementById(id)!;
const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));
const demo = new URLSearchParams(location.search).has('demo'); // AI plays both sides
const canvas = $('view') as HTMLCanvasElement;
const UP = new THREE.Vector3(0, 1, 0);

const HELP = [
  ['mouse', 'the tip of your sword'],
  ['left button', 'extend the arms, so a cut or thrust reaches'],
  ['right button', 'brace: win the push, too slow to cut'],
  ['W A S D', 'step'],
  ['R', 'new round'],
].map(([key, does]) => `<b>${key}</b><span>${does}</span>`).join('') +
  '<p>A blade in the way stops a blade. Meet his near your hands and you move him.</p>';

function card(kanji: string, line: string, help = '', banner = false) {
  $('kanji').textContent = kanji;
  $('line').textContent = line;
  $('help').innerHTML = help;
  $('card').className = banner ? 'banner' : '';
  $('card').hidden = false;
}

let renderer: THREE.WebGLRenderer;
try {
  renderer = new THREE.WebGLRenderer({ canvas, antialias: true });
} catch {
  card('無', 'NO WEBGL', 'This browser could not start a 3D context.');
  throw new Error('WebGL unavailable');
}
renderer.shadowMap.enabled = true;
renderer.setPixelRatio(Math.min(devicePixelRatio, 2));

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x9c9c9c);
scene.fog = new THREE.Fog(0x9c9c9c, 8, 42);
const camera = new THREE.PerspectiveCamera(40, 1, 0.1, 100);
scene.add(new THREE.HemisphereLight(0xffffff, 0x555555, 1.6));
const sun = new THREE.DirectionalLight(0xffffff, 2.4);
sun.position.set(6, 10, 4);
sun.castShadow = true;
sun.shadow.mapSize.set(2048, 2048);
Object.assign(sun.shadow.camera, { left: -8, right: 8, top: 8, bottom: -8 });
scene.add(sun, sun.target);

const ground = new THREE.Mesh(new THREE.CircleGeometry(70, 48), new THREE.MeshStandardMaterial({ color: 0x6a6a6a, roughness: 1 }));
ground.rotation.x = -Math.PI / 2;
ground.receiveShadow = true;
scene.add(ground);

// Bare trunks, so stepping around him reads against something.
const trunks = new THREE.InstancedMesh(new THREE.CylinderGeometry(0.12, 0.2, 9, 6), new THREE.MeshStandardMaterial({ color: 0x2a2a2a }), 60);
for (let i = 0, m = new THREE.Matrix4(); i < 60; i++) {
  const a = i * 2.4, r = 9 + ((i * 7) % 26);
  trunks.setMatrixAt(i, m.makeTranslation(Math.cos(a) * r, 4.5, Math.sin(a) * r));
}
scene.add(trunks);

const steel = new THREE.MeshStandardMaterial({ color: 0xffffff, emissive: 0xffffff, emissiveIntensity: 0.55, metalness: 0.6, roughness: 0.3 });
const fitting = new THREE.MeshStandardMaterial({ color: 0x111111 });
const TRAIL = 10;

function makeFighter(color: number) {
  const cloth = new THREE.MeshStandardMaterial({ color, roughness: 0.95 });
  const body = new THREE.Group();
  body.rotation.order = 'YXZ';
  const torso = new THREE.Mesh(new THREE.CapsuleGeometry(0.19, 0.5, 4, 12), cloth);
  torso.position.y = 1.16;
  const head = new THREE.Mesh(new THREE.SphereGeometry(0.12, 16, 12), cloth);
  head.position.y = 1.62;
  const hakama = new THREE.Mesh(new THREE.CylinderGeometry(0.2, 0.36, 0.92, 12), cloth);
  hakama.position.y = 0.46;
  body.add(torso, head, hakama);

  const sword = new THREE.Group();
  const blade = new THREE.Mesh(new THREE.BoxGeometry(0.018, BLADE, 0.045), steel);
  blade.position.y = BLADE / 2;
  const guard = new THREE.Mesh(new THREE.CylinderGeometry(0.045, 0.045, 0.012, 12), fitting);
  const handle = new THREE.Mesh(new THREE.CylinderGeometry(0.017, 0.017, 0.26, 8), fitting);
  handle.position.y = -0.13;
  sword.add(blade, guard, handle);

  const arms = [0, 1].map(() => new THREE.Mesh(new THREE.CylinderGeometry(0.045, 0.04, 1, 8), cloth));

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(new Float32Array(TRAIL * 6), 3));
  const index: number[] = [];
  for (let i = 0; i < TRAIL - 1; i++) index.push(i * 2, i * 2 + 1, i * 2 + 2, i * 2 + 1, i * 2 + 3, i * 2 + 2);
  geo.setIndex(index);
  const trail = new THREE.Mesh(geo, new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0, side: THREE.DoubleSide, depthWrite: false }));
  trail.frustumCulled = false;

  for (const m of [torso, head, hakama, blade, ...arms]) m.castShadow = true;
  scene.add(body, sword, trail, ...arms);
  return { body, sword, arms, trail, fall: 0, fresh: true };
}
type View = ReturnType<typeof makeFighter>;

function span(mesh: THREE.Mesh, from: THREE.Vector3, to: THREE.Vector3) {
  const d = to.clone().sub(from);
  mesh.position.copy(from).addScaledVector(d, 0.5);
  mesh.scale.y = d.length();
  mesh.quaternion.setFromUnitVectors(UP, d.normalize());
}

function draw(v: View, f: Fighter, dt: number) {
  v.body.position.copy(f.pos);
  v.body.rotation.y = Math.atan2(f.facing.x, f.facing.z);
  v.fall = f.alive ? 0 : Math.min(1, v.fall + dt * 2.2);
  v.body.rotation.x = -v.fall * 1.45;
  v.sword.position.copy(f.hilt);
  v.sword.quaternion.setFromUnitVectors(UP, f.dir);
  v.arms.forEach((arm, i) => {
    arm.visible = f.alive;
    const shoulder = f.pos.clone().addScaledVector(UP, 1.38).addScaledVector(f.right, i ? 0.2 : -0.2);
    span(arm, shoulder, f.hilt.clone().addScaledVector(f.dir, i ? -0.04 : -0.2));
  });

  // The trail only shows on a swing fast enough to cut.
  const pos = v.trail.geometry.attributes.position as THREE.BufferAttribute;
  const arr = pos.array as Float32Array;
  const mid = f.hilt.clone().addScaledVector(f.dir, BLADE * 0.45);
  if (v.fresh) for (let i = 0; i < TRAIL; i++) { mid.toArray(arr, i * 6); f.tip.toArray(arr, i * 6 + 3); }
  v.fresh = false;
  arr.copyWithin(6, 0);
  mid.toArray(arr, 0);
  f.tip.toArray(arr, 3);
  pos.needsUpdate = true;
  const tipSpeed = f.hiltVel.clone().addScaledVector(f.vel, BLADE).length();
  (v.trail.material as THREE.MeshBasicMaterial).opacity = f.alive ? clamp((tipSpeed - CUT_SPEED) / 6, 0, 0.55) : 0;
}

const views = { a: makeFighter(0x141414), b: makeFighter(0xdedede) };
const spark = new THREE.Mesh(new THREE.SphereGeometry(0.03, 8, 6), new THREE.MeshBasicMaterial({ color: 0xffffff }));
scene.add(spark);

// --- sound: steel scraping while blades are bound, a ring when they meet ---
let audio: AudioContext | undefined;
let scrape: GainNode | undefined;
let noise: AudioBuffer;
function startAudio() {
  if (audio) return;
  audio = new AudioContext();
  noise = audio.createBuffer(1, audio.sampleRate, audio.sampleRate);
  const data = noise.getChannelData(0);
  for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
  const src = audio.createBufferSource();
  src.buffer = noise;
  src.loop = true;
  const band = audio.createBiquadFilter();
  band.type = 'bandpass';
  band.frequency.value = 3400;
  scrape = audio.createGain();
  scrape.gain.value = 0;
  src.connect(band).connect(scrape).connect(audio.destination);
  src.start();
}
function ring(volume: number) {
  if (!audio) return;
  for (const hz of [1900, 2870]) {
    const osc = audio.createOscillator(), gain = audio.createGain();
    osc.type = 'triangle';
    osc.frequency.value = hz;
    gain.gain.setValueAtTime(volume, audio.currentTime);
    gain.gain.exponentialRampToValueAtTime(0.001, audio.currentTime + 0.22);
    osc.connect(gain).connect(audio.destination);
    osc.start();
    osc.stop(audio.currentTime + 0.25);
  }
}
function thud() {
  if (!audio) return;
  const src = audio.createBufferSource(), low = audio.createBiquadFilter(), gain = audio.createGain();
  src.buffer = noise;
  low.type = 'lowpass';
  low.frequency.value = 260;
  gain.gain.setValueAtTime(0.9, audio.currentTime);
  gain.gain.exponentialRampToValueAtTime(0.001, audio.currentTime + 0.35);
  src.connect(low).connect(gain).connect(audio.destination);
  src.start();
  src.stop(audio.currentTime + 0.4);
}

// --- input ---
const aim = { x: 0, y: 0.1 };
const keys = new Set<string>();
let lmb = false, rmb = false, started = demo;
let locked = false; // we hold the pointer: relative mouse, or `free` where the browser refuses the lock
let free = false;

const hold = (on: boolean) => {
  locked = on;
  started ||= on;
  lmb = rmb = false;
  keys.clear();
};
const unsheathe = () => {
  startAudio();
  if (demo || locked) return;
  const refused = () => { free = true; hold(true); }; // aim by pointer position instead
  try { Promise.resolve(canvas.requestPointerLock()).catch(refused); } catch { refused(); }
};
$('card').addEventListener('click', unsheathe);
canvas.addEventListener('click', unsheathe);
document.addEventListener('pointerlockchange', () => { free = false; hold(document.pointerLockElement === canvas); });
document.addEventListener('mousemove', (e) => {
  if (!locked) return;
  if (free) {
    aim.x = clamp((e.clientX / innerWidth - 0.5) * 2.6, -1, 1);
    aim.y = clamp((0.5 - e.clientY / innerHeight) * 2.6, -1, 1);
    return;
  }
  aim.x = clamp(aim.x + e.movementX / 360, -1, 1);
  aim.y = clamp(aim.y - e.movementY / 360, -1, 1);
});
const button = (e: MouseEvent, down: boolean) => {
  if (!locked) return;
  if (e.button === 0) lmb = down;
  if (e.button === 2) rmb = down;
};
document.addEventListener('mousedown', (e) => button(e, true));
document.addEventListener('mouseup', (e) => button(e, false));
document.addEventListener('contextmenu', (e) => e.preventDefault());
document.addEventListener('keydown', (e) => {
  keys.add(e.code);
  if (e.code === 'KeyR') reset();
  if (e.code === 'Escape' && free) hold(false); // a real pointer lock is released by the browser
});
document.addEventListener('keyup', (e) => keys.delete(e.code));

const playerIntent = (): Intent => ({
  aimX: aim.x,
  aimY: aim.y,
  extend: lmb,
  brace: rmb,
  moveF: +keys.has('KeyW') - +keys.has('KeyS'),
  moveR: +keys.has('KeyD') - +keys.has('KeyA'),
});

// --- round ---
let world = createWorld();
let foe = createAI();
let stand = createAI(); // plays the player's side in ?demo
const score = { you: 0, him: 0 };
let over = 0; // seconds since the round ended, 0 while fighting
let wasBound = false;
let shake = 0;

function reset() {
  world = createWorld();
  foe = createAI();
  stand = createAI();
  aim.x = 0;
  aim.y = 0.1;
  over = 0;
  views.a.fresh = views.b.fresh = true;
}

function tick() {
  const { a, b } = world;
  step(world, demo ? stand(world, a, b, TICK) : playerIntent(), foe(world, b, a, TICK));
  if (world.contact && !wasBound) {
    ring(clamp(world.contact.force / 2500, 0.05, 0.5));
    shake = Math.max(shake, clamp(world.contact.force / 40000, 0, 0.06));
  }
  wasBound = !!world.contact;
  if (world.hits.length && !over) {
    over = 1e-6;
    if (!a.alive) score.him++;
    if (!b.alive) score.you++;
    thud();
    shake = 0.12;
    $('flash').className = 'on';
    requestAnimationFrame(() => requestAnimationFrame(() => ($('flash').className = '')));
    if (!a.alive && !b.alive) card('相打ち', 'BOTH FELL', '', true);
    else if (!b.alive) card('勝', 'YOU CUT HIM DOWN', '', true);
    else card('敗', 'YOU WERE CUT DOWN', '', true);
  }
}

const look = new THREE.Vector3(0, 1.25, 0);
let last = performance.now();
let owed = 0;

function frame(now: number) {
  requestAnimationFrame(frame);
  const dt = Math.min(0.05, (now - last) / 1000);
  last = now;
  const running = demo || locked;

  if (running) {
    if (over) {
      over += dt;
      if (over > 2.6) reset();
    }
    owed += dt * (over && over < 0.9 ? 0.25 : 1); // the cut lands in slow motion
    for (; owed >= TICK; owed -= TICK) tick();
  }

  if (!over) {
    if (!started) card('斬', 'CUT', HELP + '<p>click to draw</p>');
    else if (!running) card('間', 'PAUSED', 'click to return');
    else $('card').hidden = true;
  }
  $('aim').hidden = !running;
  $('score').innerHTML = `YOU <b>${score.you}</b>—<b>${score.him}</b> RONIN`;
  $('hint').textContent = demo ? 'DEMO · AI AGAINST AI' : world.contact ? 'BOUND' : '';

  const { a, b } = world;
  draw(views.a, a, dt);
  draw(views.b, b, dt);
  spark.visible = !!world.contact;
  if (world.contact) {
    spark.position.copy(world.contact.point);
    spark.scale.setScalar(0.6 + Math.sqrt(world.contact.force) / 25);
  }
  if (scrape && audio) scrape.gain.setTargetAtTime(world.contact && running ? clamp(world.contact.force / 6000, 0, 0.18) : 0, audio.currentTime, 0.03);

  // The ring is where you aim, the dot is where the blade actually is.
  const dot = (el: HTMLElement, x: number, y: number) => {
    el.style.left = `${50 + clamp(x, -1, 1) * 50}%`;
    el.style.top = `${50 - clamp(y, -1, 1) * 50}%`;
  };
  dot($('want'), aim.x, aim.y);
  dot($('blade'), Math.atan2(a.dir.dot(a.right), a.dir.dot(a.facing)) / YAW, Math.asin(clamp(a.dir.y, -1, 1)) / PITCH);
  $('blade').className = world.contact ? 'bound' : '';
  if (demo) $('want').hidden = true;

  const ease = 1 - Math.exp(-dt * 8);
  const seat = a.pos.clone().addScaledVector(a.facing, -2.2).addScaledVector(a.right, 1.25).addScaledVector(UP, 1.95);
  camera.position.lerp(seat, ease);
  look.lerp(a.pos.clone().lerp(b.pos, 0.6).setY(1.25), ease);
  shake *= Math.exp(-dt * 9);
  camera.lookAt(look.x + (Math.random() - 0.5) * shake, look.y + (Math.random() - 0.5) * shake, look.z);
  sun.target.position.copy(a.pos);
  sun.position.copy(a.pos).add(new THREE.Vector3(6, 10, 4));

  if (canvas.width !== Math.floor(innerWidth * renderer.getPixelRatio()) || canvas.height !== Math.floor(innerHeight * renderer.getPixelRatio())) {
    renderer.setSize(innerWidth, innerHeight, false);
    camera.aspect = innerWidth / innerHeight;
    camera.updateProjectionMatrix();
  }
  renderer.render(scene, camera);
}
camera.position.set(0.75, 1.85, 5.2);
requestAnimationFrame(frame);
