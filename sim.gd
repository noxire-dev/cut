class_name Sim
extends RefCounted
## The fight, with no rendering and no input: fighters, blades, fixed ticks.
## A blade is a unit direction on a spring toward where its fighter aims. Blades
## collide as line segments, so a guard is geometry and a bind is two springs
## pushing through one contact point. A cut to the body or the head kills. A cut
## to an arm takes that hand off the sword, and a cut to a leg takes the leg and
## lames him; the second wound of either kind fells him.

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
const LUNGE := 0.5 ## metres he steps in as the arms go out, and back as they come home
const HANDS := Vector2(0.3, 0.35) ## metres the hands travel sideways and up at hands = +-1
const HAND_SPEED := 2.0 ## m/s
const SWEEP := 0.28 ## metres the whole sword travels to the side its blade points, arms extended
const TURN := 8.0 ## rad/s a fighter turns to face the man he is locked on to
const COMMIT := 0.3 ## how much of that turn he keeps with his arms out: a cut commits him to its line
const DASH := 1.3 ## metres a dash covers
const DASH_TIME := 0.16 ## seconds it takes
const DASH_COOL := 0.7 ## seconds from the start of one dash to the next
const ONE_HAND := 0.55 ## how much of the blade's strength one hand keeps
const LAME := 0.35 ## how much of his walk a man on one leg keeps
const KNEEL := 0.45 ## metres a man who has yielded sinks
const HURT := 0.5 ## seconds after a hit in which he cannot be hit again: one swing, one wound

enum Part { VITAL, ARM, LEG }


class Intent:
	var aim := Vector2(0.0, 0.1) ## -1..1, where the tip should point, relative to facing the opponent
	var extend := false
	var brace := false
	var move := Vector2.ZERO ## x right, y forward
	## -1..1, where the hands go. The tip keeps aiming at the same point, so moving
	## the hands turns the blade about its tip: raise them and a tilted blade levels.
	var hands := Vector2.ZERO
	var target := -1 ## index of the fighter to lock on to, -1 to keep the current one
	var sheathed := false ## the sword is in its scabbard: it guards nothing and cuts nothing
	var dash := false ## dash the way `move` points, or straight back with no `move`. Not on one leg
	var give_up := false ## drop the sword and kneel. There is no taking it back

	func _init(aim_ := Vector2(0.0, 0.1), extend_ := false) -> void:
		aim = aim_
		extend = extend_


class Fighter:
	var pos := Vector3.ZERO
	var body_vel := Vector3.ZERO
	var dash_dir := Vector3.ZERO ## which way he is dashing, fixed when it starts
	var dash_left := 0.0 ## seconds of the dash still to go
	var dash_cool := 0.0 ## seconds until he can dash again
	var walk := Vector3.ZERO ## body_vel without the step in: what his feet are doing
	var facing := Vector3.FORWARD
	var right := Vector3.RIGHT
	var dir := Vector3.FORWARD ## blade direction, unit
	var vel := Vector3.ZERO ## d(dir)/dt
	var hilt := Vector3.ZERO
	var hilt_vel := Vector3.ZERO
	var tip := Vector3.ZERO
	var ext := 0.0
	var hands := Vector2.ZERO ## metres off the neutral grip: x right, y up
	var lunged := 0.0 ## metres of where he stands that are the step in, not his walking
	var sweep := 0.0 ## metres the sword has travelled sideways with an extended cut
	var draw := 0.0 ## metres the grip pulls back along the blade so the tip stays on its spot
	var alive := true
	var arms: Array[bool] = [true, true] ## the hands still on the sword: left, right
	var legs: Array[bool] = [true, true] ## the legs he still stands on: left, right
	var lame: bool: ## on one leg
		get: return not (legs[0] and legs[1])
	var hurt := 0.0 ## seconds left in which he cannot be hit again
	var drawn := true ## his sword is in his hands
	var yielded := false ## he has dropped it and knelt; any cut now kills him
	var team := 0
	var target := 0 ## index of the fighter it faces


## arm: distance from the grip point to the contact, along that fighter's blade.
## The smaller arm has the leverage.
class Contact:
	var a: Fighter
	var b: Fighter
	var point: Vector3
	var force: float
	var arm_a: float
	var arm_b: float


class Hit:
	var by: Fighter
	var on: Fighter
	var point: Vector3
	var dir: Vector3 ## the blade's direction as it landed
	var vel: Vector3 ## how the blade was moving through him there
	var part := Part.VITAL
	var limb := -1 ## which arm or leg: 0 left, 1 right
	var whole := false ## the limb was cut above the elbow or the knee
	var fatal := true


var fighters: Array[Fighter] = [] ## fighters[0] is the player, the rest are against it
var contacts: Array[Contact] = []
var hits: Array[Hit] = [] ## the hits that landed during the last step
var grazes: Array[Fighter] = [] ## whose blade lay on a body too slowly to cut, during the last step
var _sides := {} ## pair -> contact normal, kept only while the two blades are near

var a: Fighter:
	get: return fighters[0]
var b: Fighter:
	get: return fighters[1]
var contact: Contact: ## the player's bind, if any
	get: return contact_of(fighters[0])


func _init(gap := 5.0, foes := 1) -> void:
	var player := Fighter.new()
	player.pos = Vector3(0, 0, gap / 2.0)
	player.target = 1
	fighters.append(player)
	for k in foes:
		var angle := (k - (foes - 1) / 2.0) * 0.9
		var foe := Fighter.new()
		foe.pos = player.pos + Vector3(sin(angle), 0, -cos(angle)) * gap
		foe.team = 1
		fighters.append(foe)
	_face(0.0)
	for f in fighters:
		f.dir = aim_dir(f, Vector2(0.0, 0.1))
		_hold(f, 0.0)


static func aim_dir(f: Fighter, aim: Vector2) -> Vector3:
	var yaw := clampf(aim.x, -1.0, 1.0) * YAW
	var pitch := clampf(aim.y, -1.0, 1.0) * PITCH
	return f.facing * (cos(pitch) * cos(yaw)) + f.right * (cos(pitch) * sin(yaw)) + Vector3.UP * sin(pitch)


## Where the blade wants to point: from the hands to the spot the aim picks out.
static func target_dir(f: Fighter, aim: Vector2) -> Vector3:
	return (aim_dir(f, aim) * (BLADE - GRIP) - f.right * f.hands.x - Vector3.UP * f.hands.y).normalized()


## An arm as the sim sees it: from the shoulder to the hand on the hilt. 0 is the left.
static func arm_of(f: Fighter, k: int) -> Array[Vector3]:
	return [f.pos + Vector3.UP * 1.38 + f.right * (0.21 if k else -0.21), f.hilt - f.dir * (0.04 if k else 0.2)]


## A leg as the sim sees it: from the hip to the foot. 0 is the left.
static func leg_of(f: Fighter, k: int) -> Array[Vector3]:
	var side := f.right * (0.1 if k else -0.1)
	return [f.pos + side + Vector3.UP * 0.9, f.pos + side + Vector3.UP * 0.05]


func contact_of(f: Fighter) -> Contact:
	for c in contacts:
		if c.a == f or c.b == f:
			return c
	return null


## Advance one tick. One Intent per fighter, in order.
func step(intents: Array, dt := TICK) -> void:
	hits = []
	grazes = []
	for i in SUBSTEPS:
		_substep(intents, dt / SUBSTEPS)


## Turn each fighter toward its target, at once when h is 0.
func _face(h: float) -> void:
	for f in fighters:
		if not f.alive:
			continue
		var want := fighters[f.target].pos - f.pos
		want.y = 0.0
		if want.length() < 1e-6:
			continue
		want = want.normalized()
		if h > 0.0:
			var turn := f.facing.signed_angle_to(want, Vector3.UP)
			var most := TURN * lerpf(1.0, COMMIT, f.ext) * h
			want = f.facing.rotated(Vector3.UP, clampf(turn, -most, most))
		f.facing = want
		f.right = want.cross(Vector3.UP)


## Take the lock the fighter asked for, or move it off a fallen target to the nearest one standing.
func _retarget(f: Fighter, wanted: int) -> void:
	if wanted >= 0 and wanted < fighters.size() and fighters[wanted].alive and fighters[wanted].team != f.team:
		f.target = wanted
	if fighters[f.target].alive:
		return
	var nearest := INF
	for k in fighters.size():
		var other := fighters[k]
		if other.alive and other.team != f.team and other.pos.distance_to(f.pos) < nearest:
			nearest = other.pos.distance_to(f.pos)
			f.target = k


func _hold(f: Fighter, h: float) -> void:
	var prev := f.hilt
	f.hilt = (f.pos + Vector3.UP * (1.2 + f.hands.y) + f.right * (f.hands.x + f.sweep)
		+ f.facing * (0.45 + REACH * f.ext) - f.dir * (GRIP + f.draw))
	f.tip = f.hilt + f.dir * BLADE
	if h > 0.0:
		f.hilt_vel = (f.hilt - prev) / h


## Which way, and how hard, the blade is pulled toward `target`: a vector across
## the blade whose length is the angle left to turn. The turn is taken in yaw and
## pitch, not by the shortest way round, so a mouse swept level carries the blade
## level, and a wide wind-up pulls harder than a small correction. A straight
## line to the target would pull a blade wound far back through its own hilt,
## weakly, and send a sideways cut arcing over the top.
func _pull(f: Fighter, target: Vector3) -> Vector3:
	var yaw := atan2(f.dir.dot(f.right), f.dir.dot(f.facing))
	var pitch := asin(clampf(f.dir.y, -1.0, 1.0))
	var yaw_left := wrapf(atan2(target.dot(f.right), target.dot(f.facing)) - yaw, -PI, PI)
	var pitch_left := asin(clampf(target.y, -1.0, 1.0)) - pitch
	# A small step along that turn gives its direction on the sphere, with yaw
	# counting for less the steeper the blade stands.
	var step := 0.02
	var near := (f.facing * (cos(pitch + pitch_left * step) * cos(yaw + yaw_left * step))
		+ f.right * (cos(pitch + pitch_left * step) * sin(yaw + yaw_left * step))
		+ Vector3.UP * sin(pitch + pitch_left * step))
	return (near - f.dir) / step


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


func _strike(x: Fighter, y: Fighter) -> Hit:
	if y.hurt > 0.0:
		return null
	var from := x.hilt + x.dir * (BLADE * 0.2)
	# [from, to, radius, part, limb]. The vitals come first: a blade that is in the body
	# and an arm at once has killed him. An arm is only hit by a blade that reaches it first.
	var low := Vector3.UP * (KNEEL if y.yielded else 0.0)
	var parts: Array[Array] = [
		[y.pos + Vector3.UP * 0.9 - low, y.pos + Vector3.UP * 1.42 - low, 0.19, Part.VITAL, -1], # torso
		[y.pos + Vector3.UP * 1.58 - low, y.pos + Vector3.UP * 1.66 - low, 0.12, Part.VITAL, -1], # head
	]
	for k in 2:
		if y.yielded:
			break # a kneeling man is all one target
		if y.arms[k]:
			var arm := arm_of(y, k)
			parts.append([arm[0], arm[1], 0.06, Part.ARM, k])
	for k in 2:
		if y.legs[k] and not y.yielded:
			var leg := leg_of(y, k)
			parts.append([leg[0], leg[1], 0.13, Part.LEG, k])
	var best: Hit = null
	var nearest := INF
	for part in parts:
		var c := _closest(from, x.tip, part[0], part[1])
		var on_blade: Vector3 = c[2]
		var gap := on_blade.distance_to(c[3]) - (part[2] as float)
		if gap > 0.0:
			continue
		var s: float = 0.2 + 0.8 * c[0]
		var v := x.hilt_vel + x.vel * (s * BLADE) - y.body_vel
		if not (v.length() > CUT_SPEED or (s > 0.9 and v.dot(x.dir) > THRUST_SPEED)):
			if not grazes.has(x):
				grazes.append(x)
			continue
		if best and (best.part == Part.VITAL or gap > nearest):
			continue # the vitals win; between limbs, the one the blade is deepest in
		nearest = gap
		best = Hit.new()
		best.by = x
		best.on = y
		best.point = on_blade
		best.dir = x.dir
		best.vel = v
		best.part = part[3]
		best.limb = part[4]
		best.whole = c[1] < 0.5
	return best


func _substep(ins: Array, h: float) -> void:
	var n := fighters.size()

	for k in n:
		var f := fighters[k]
		var i: Intent = ins[k]
		f.body_vel = Vector3.ZERO
		f.walk = Vector3.ZERO
		f.hurt = maxf(f.hurt - h, 0.0)
		if not f.alive:
			continue
		_retarget(f, i.target)
		f.yielded = f.yielded or i.give_up
		f.drawn = not (i.sheathed or f.yielded)
		if f.yielded:
			continue
		f.body_vel = (f.facing * i.move.y + f.right * i.move.x).limit_length(1.0) * (WALK * (LAME if f.lame else 1.0))
		f.walk = f.body_vel
		f.dash_cool = maxf(f.dash_cool - h, 0.0)
		if i.dash and f.dash_cool <= 0.0 and not f.lame:
			var way := f.facing * i.move.y + f.right * i.move.x
			f.dash_dir = way.normalized() if way.length() > 0.01 else -f.facing
			f.dash_left = DASH_TIME
			f.dash_cool = DASH_COOL
		if f.dash_left > 0.0: # a straight line, fixed when it began: he cannot steer it
			f.dash_left -= h
			f.body_vel = f.dash_dir * (DASH / DASH_TIME)
		f.pos += f.body_vel * h
	for i in n:
		for j in range(i + 1, n):
			var x := fighters[i]
			var y := fighters[j]
			var gap := x.pos.distance_to(y.pos)
			if x.alive and y.alive and gap < 0.9:
				var push := (x.pos - y.pos).normalized() * ((0.9 - gap) / 2.0)
				x.pos += push
				y.pos -= push
	_face(h)

	var acc: Array[Vector3] = []
	for k in n:
		var f := fighters[k]
		var i: Intent = ins[k]
		var out := clampf((1.0 if f.alive and i.extend else 0.0) - f.ext, -4.0 * h, 9.0 * h)
		f.ext += out
		# The arms going out carry him a step in, and he comes back with them: a cut is made
		# with the feet, and it puts his body where the other man's blade can find it.
		var step := f.facing * (out * LUNGE * (LAME if f.lame else 1.0))
		f.pos += step
		f.body_vel += step / h
		f.lunged += out * LUNGE * (LAME if f.lame else 1.0)
		var grip := 1.0 if f.arms[0] and f.arms[1] else ONE_HAND
		var spring := 40.0 if not f.alive else SPRING * grip * (BRACE if i.brace else 1.0)
		var reach := i.hands.clamp(-Vector2.ONE, Vector2.ONE) * HANDS if f.alive else Vector2.ZERO
		f.hands = f.hands.move_toward(reach, HAND_SPEED * h)
		# Arms out, the whole sword goes across with the blade: a cut is drawn through him by
		# the sword travelling as well as turning, so the middle of the blade cuts and not only
		# the tip. It follows the blade, not the aim, so the hands arrive with the cut and not
		# before it. Unlike `hands`, this carries the tip along with it.
		f.sweep = f.dir.dot(f.right) * SWEEP * f.ext
		var target := target_dir(f, i.aim) if f.alive else aim_dir(f, Vector2(0.5, -1.0))
		var to_spot := aim_dir(f, i.aim) * (BLADE - GRIP) - f.right * f.hands.x - Vector3.UP * f.hands.y
		f.draw = move_toward(f.draw, BLADE - GRIP - to_spot.length() if f.alive else 0.0, HAND_SPEED * h)
		_hold(f, h)
		acc.append(_pull(f, target) * spring - f.vel * (1.7 * sqrt(spring)))

	contacts = []
	for i in n:
		for j in range(i + 1, n):
			var x := fighters[i]
			var y := fighters[j]
			if x.team == y.team or not x.alive or not y.alive or not x.drawn or not y.drawn:
				continue
			var pair := i * 16 + j
			var near: bool = _sides.has(pair)
			var last_n: Vector3 = _sides.get(pair, Vector3.UP)
			var c := _closest(x.hilt, x.tip, y.hilt, y.tip)
			var s: float = c[0]
			var t: float = c[1]
			var normal: Vector3 = c[2] - c[3]
			var d := normal.length()
			if d > 1e-6:
				normal /= d
			else:
				normal = last_n
			# A normal that flips between substeps, away from either tip, means the
			# blades passed through each other. Keep the old side and call it depth.
			var interior := s > 0.02 and s < 0.98 and t > 0.02 and t < 0.98
			if near and interior and d < 0.2 and normal.dot(last_n) < -0.3:
				normal = last_n
				d = -d
			if d < 0.4:
				_sides[pair] = normal
			else:
				_sides.erase(pair)
			var depth := THICKNESS - d
			if depth <= 0.0:
				continue
			var arm_x := s * BLADE - GRIP - x.draw
			var arm_y := t * BLADE - GRIP - y.draw
			var closing := (x.hilt_vel + x.vel * (s * BLADE) - y.hilt_vel - y.vel * (t * BLADE)).dot(normal)
			var force := clampf(CONTACT_K * depth - CONTACT_C * closing, 0.0, CONTACT_MAX)
			acc[i] += normal * (force * arm_x * LEVERAGE)
			acc[j] -= normal * (force * arm_y * LEVERAGE)
			var bind := Contact.new()
			bind.a = x
			bind.b = y
			bind.point = (c[2] + c[3]) * 0.5
			bind.force = force
			bind.arm_a = arm_x
			bind.arm_b = arm_y
			contacts.append(bind)

	for k in n:
		var f := fighters[k]
		f.vel += acc[k] * h
		f.vel -= f.dir * f.vel.dot(f.dir)
		if f.alive and (ins[k] as Intent).brace:
			f.vel = f.vel.limit_length(BRACE_TOP_SPEED)
		f.dir = (f.dir + f.vel * h).normalized()

	var landed: Array[Hit] = []
	for x in fighters:
		for y in fighters:
			if x.alive and y.alive and x.drawn and x.team != y.team:
				var hit := _strike(x, y)
				if hit:
					landed.append(hit)
	for hit in landed: # after the loop, so two fighters can cut each other in the same instant
		if _wound(hit):
			hits.append(hit)


## Apply a hit to the man it landed on. False if it came too soon after another to count.
func _wound(hit: Hit) -> bool:
	var y := hit.on
	if y.hurt > 0.0:
		return false # two men reached him in the same instant: the first cut is the one that counts
	y.hurt = HURT
	if hit.part == Part.ARM:
		y.arms[hit.limb] = false
		hit.fatal = not (y.arms[0] or y.arms[1])
	elif hit.part == Part.LEG:
		y.legs[hit.limb] = false
		hit.fatal = not (y.legs[0] or y.legs[1])
	hit.fatal = hit.fatal or y.yielded
	y.alive = not hit.fatal
	return true
