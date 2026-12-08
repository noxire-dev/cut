class_name Sim
extends RefCounted
## The duel, with no rendering and no input: two fighters, two blades, fixed ticks.
## A blade is a unit direction on a spring toward where its fighter aims. Blades
## collide as line segments, so a guard is geometry and a bind is two springs
## pushing through one contact point.

const BLADE := 0.95 ## metres, guard to tip
const YAW := 1.6 ## radians of blade yaw at aim x = +-1
const PITCH := 1.25
const CUT_SPEED := 4.0 ## m/s a blade point needs to cut
const THRUST_SPEED := 2.5 ## m/s along the blade for the tip to pierce
const TICK := 1.0 / 120.0

const SUBSTEPS := 4
const GRIP := 0.25 ## the hands turn the sword about a point this far up the blade
const SPRING := 220.0
const BRACE := 2.0 ## spring multiplier while bracing
const BRACE_TOP_SPEED := 5.0 ## rad/s: a braced blade is too slow to cut
const THICKNESS := 0.05
const CONTACT_K := 30000.0
const CONTACT_C := 100.0
const CONTACT_MAX := 4000.0
const LEVERAGE := 1.5
const WALK := 1.8
const REACH := 0.4 ## how far the arms extend
const HANDS := Vector2(0.3, 0.35) ## metres the hands travel sideways and up at hands = +-1
const HAND_SPEED := 2.0 ## m/s


class Intent:
	var aim := Vector2(0.0, 0.1) ## -1..1, where the tip should point, relative to facing the opponent
	var extend := false
	var brace := false
	var move := Vector2.ZERO ## x right, y forward
	## -1..1, where the hands go. The tip keeps aiming at the same point, so moving
	## the hands turns the blade about its tip: raise them and a tilted blade levels.
	var hands := Vector2.ZERO

	func _init(aim_ := Vector2(0.0, 0.1), extend_ := false) -> void:
		aim = aim_
		extend = extend_


class Fighter:
	var pos := Vector3.ZERO
	var body_vel := Vector3.ZERO
	var facing := Vector3.FORWARD
	var right := Vector3.RIGHT
	var dir := Vector3.FORWARD ## blade direction, unit
	var vel := Vector3.ZERO ## d(dir)/dt
	var hilt := Vector3.ZERO
	var hilt_vel := Vector3.ZERO
	var tip := Vector3.ZERO
	var ext := 0.0
	var hands := Vector2.ZERO ## metres off the neutral grip: x right, y up
	var draw := 0.0 ## metres the grip pulls back along the blade so the tip stays on its spot
	var alive := true


## arm: distance from the grip point to the contact, along that fighter's blade.
## The smaller arm has the leverage.
class Contact:
	var point: Vector3
	var force: float
	var arm_a: float
	var arm_b: float


class Hit:
	var by: Fighter
	var on: Fighter
	var point: Vector3


var a := Fighter.new()
var b := Fighter.new()
var contact: Contact = null
var hits: Array[Hit] = [] ## the hits that landed during the last step
var _last_n := Vector3.ZERO
var _near := false


func _init(gap := 5.0) -> void:
	a.pos = Vector3(0, 0, gap / 2.0)
	b.pos = Vector3(0, 0, -gap / 2.0)
	_face()
	for f: Fighter in [a, b]:
		f.dir = aim_dir(f, Vector2(0.0, 0.1))
		_hold(f, 0.0)


static func aim_dir(f: Fighter, aim: Vector2) -> Vector3:
	var yaw := clampf(aim.x, -1.0, 1.0) * YAW
	var pitch := clampf(aim.y, -1.0, 1.0) * PITCH
	return f.facing * (cos(pitch) * cos(yaw)) + f.right * (cos(pitch) * sin(yaw)) + Vector3.UP * sin(pitch)


## Where the blade wants to point: from the hands to the spot the aim picks out.
static func target_dir(f: Fighter, aim: Vector2) -> Vector3:
	return (aim_dir(f, aim) * (BLADE - GRIP) - f.right * f.hands.x - Vector3.UP * f.hands.y).normalized()


## Advance one tick.
func step(ia: Intent, ib: Intent, dt := TICK) -> void:
	hits = []
	for i in SUBSTEPS:
		_substep(ia, ib, dt / SUBSTEPS)


func _face() -> void:
	var d := b.pos - a.pos
	d.y = 0.0
	d = d.normalized()
	a.facing = d
	a.right = d.cross(Vector3.UP)
	b.facing = -d
	b.right = -a.right


func _hold(f: Fighter, h: float) -> void:
	var prev := f.hilt
	f.hilt = (f.pos + Vector3.UP * (1.2 + f.hands.y) + f.right * f.hands.x
		+ f.facing * (0.45 + REACH * f.ext) - f.dir * (GRIP + f.draw))
	f.tip = f.hilt + f.dir * BLADE
	if h > 0.0:
		f.hilt_vel = (f.hilt - prev) / h


## Closest points between segments p1-q1 and p2-q2 (Ericson, Real-Time Collision
## Detection). Returns [s, t, point on 1, point on 2].
static func _closest(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> Array:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var aa := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var c := d1.dot(r)
	var bb := d1.dot(d2)
	var denom := aa * e - bb * bb
	var s := clampf((bb * f - c * e) / denom, 0.0, 1.0) if denom > 1e-9 else 0.0
	var t := (bb * s + f) / e
	if t < 0.0:
		t = 0.0
		s = clampf(-c / aa, 0.0, 1.0)
	elif t > 1.0:
		t = 1.0
		s = clampf((bb - c) / aa, 0.0, 1.0)
	return [s, t, p1 + d1 * s, p2 + d2 * t]


static func _strike(x: Fighter, y: Fighter) -> Hit:
	var from := x.hilt + x.dir * (BLADE * 0.2)
	# [low, high, radius]: torso, head
	for part: Array in [[0.9, 1.42, 0.19], [1.58, 1.66, 0.12]]:
		var c := _closest(from, x.tip, y.pos + Vector3.UP * part[0], y.pos + Vector3.UP * part[1])
		var on_blade: Vector3 = c[2]
		if on_blade.distance_to(c[3]) > part[2]:
			continue
		var s: float = 0.2 + 0.8 * c[0]
		var v := x.hilt_vel + x.vel * (s * BLADE) - y.body_vel
		if v.length() > CUT_SPEED or (s > 0.9 and v.dot(x.dir) > THRUST_SPEED):
			var hit := Hit.new()
			hit.by = x
			hit.on = y
			hit.point = on_blade
			return hit
	return null


func _substep(ia: Intent, ib: Intent, h: float) -> void:
	var fs: Array[Fighter] = [a, b]
	var ins: Array[Intent] = [ia, ib]

	for k in 2:
		var f := fs[k]
		f.body_vel = Vector3.ZERO
		if not f.alive:
			continue
		f.body_vel = (f.facing * ins[k].move.y + f.right * ins[k].move.x).limit_length(1.0) * WALK
		f.pos += f.body_vel * h
	var gap := a.pos.distance_to(b.pos)
	if gap < 0.9:
		var push := (a.pos - b.pos).normalized() * ((0.9 - gap) / 2.0)
		a.pos += push
		b.pos -= push
	_face()

	var acc: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	for k in 2:
		var f := fs[k]
		var i := ins[k]
		f.ext += clampf((1.0 if f.alive and i.extend else 0.0) - f.ext, -4.0 * h, 9.0 * h)
		var spring := 40.0 if not f.alive else (SPRING * BRACE if i.brace else SPRING)
		var reach := i.hands.clamp(-Vector2.ONE, Vector2.ONE) * HANDS if f.alive else Vector2.ZERO
		f.hands = f.hands.move_toward(reach, HAND_SPEED * h)
		var target := target_dir(f, i.aim) if f.alive else aim_dir(f, Vector2(0.5, -1.0))
		var to_spot := aim_dir(f, i.aim) * (BLADE - GRIP) - f.right * f.hands.x - Vector3.UP * f.hands.y
		f.draw = move_toward(f.draw, BLADE - GRIP - to_spot.length() if f.alive else 0.0, HAND_SPEED * h)
		_hold(f, h)
		acc[k] = (target - f.dir) * spring - f.vel * (1.7 * sqrt(spring))

	contact = null
	if a.alive and b.alive:
		var c := _closest(a.hilt, a.tip, b.hilt, b.tip)
		var s: float = c[0]
		var t: float = c[1]
		var n: Vector3 = c[2] - c[3]
		var d := n.length()
		if d > 1e-6:
			n /= d
		else:
			n = _last_n if _near else Vector3.UP
		# A normal that flips between substeps, away from either tip, means the
		# blades passed through each other. Keep the old side and call it depth.
		var interior := s > 0.02 and s < 0.98 and t > 0.02 and t < 0.98
		if _near and interior and d < 0.2 and n.dot(_last_n) < -0.3:
			n = _last_n
			d = -d
		_near = d < 0.4
		_last_n = n
		var depth := THICKNESS - d
		if depth > 0.0:
			var arm_a := s * BLADE - GRIP - a.draw
			var arm_b := t * BLADE - GRIP - b.draw
			var closing := (a.hilt_vel + a.vel * (s * BLADE) - b.hilt_vel - b.vel * (t * BLADE)).dot(n)
			var force := clampf(CONTACT_K * depth - CONTACT_C * closing, 0.0, CONTACT_MAX)
			acc[0] += n * (force * arm_a * LEVERAGE)
			acc[1] -= n * (force * arm_b * LEVERAGE)
			contact = Contact.new()
			contact.point = (c[2] + c[3]) * 0.5
			contact.force = force
			contact.arm_a = arm_a
			contact.arm_b = arm_b

	for k in 2:
		var f := fs[k]
		f.vel += acc[k] * h
		f.vel -= f.dir * f.vel.dot(f.dir)
		if f.alive and ins[k].brace:
			f.vel = f.vel.limit_length(BRACE_TOP_SPEED)
		f.dir = (f.dir + f.vel * h).normalized()

	if a.alive and b.alive:
		for hit: Hit in [_strike(a, b), _strike(b, a)]:
			if hit == null:
				continue
			hit.on.alive = false
			hits.append(hit)
