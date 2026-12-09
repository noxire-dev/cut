class_name DuelAI
extends RefCounted
## The opponent. It plays through the same Intent the player does, so it wins
## and loses binds by the same physics.

enum { GUARD, WINDUP, CUT, RECOVER }

const GUARD_AIM := Vector2(0.0, 0.1)
const ATTACKS: Array[Array] = [
	[Vector2(0, 0.95), Vector2(0, -0.25)], # men: straight down
	[Vector2(0.6, 0.85), Vector2(-0.5, -0.5)], # kesa: diagonal
	[Vector2(-0.6, 0.85), Vector2(0.5, -0.5)],
	[Vector2(0.95, 0.15), Vector2(-0.7, -0.05)], # do: across the body
	[Vector2(-0.95, 0.15), Vector2(0.7, -0.05)],
	[Vector2(0, -0.1), Vector2(0, 0.1)], # tsuki: thrust
	[Vector2(0, -0.45), Vector2(0, -0.2), Vector2(0, 1)], # hands high, point low: a thrust that comes in under a guard
]

var rng: RandomNumberGenerator
var state := GUARD
var yields := false ## give up once an arm or a leg is gone
var t := 0.0
var wait: float
var attack: Array = ATTACKS[0]
var aim := GUARD_AIM
var hands := Vector2.ZERO
var seen := Vector2.ZERO ## where it believes the opponent's tip is, 0.18 s late
var bound := 0.0
var open := 0.0
var strafe := 1.0


func _init(rng_: RandomNumberGenerator = null, side := 1.0) -> void:
	rng = rng_ if rng_ else RandomNumberGenerator.new()
	strafe = side
	wait = 1.0 + rng.randf() * 1.5


## `engaged` is false for the one the player is not facing: it hangs back, works
## round to the flank, and comes in less often, with a longer walk-in to warn of it.
func think(w: Sim, me: Sim.Fighter, foe: Sim.Fighter, dt: float, engaged := true) -> Sim.Intent:
	var gap := me.pos.distance_to(foe.pos)
	var v := foe.tip - me.hilt
	var f := v.dot(me.facing)
	var r := v.dot(me.right)
	var threat := Vector2(atan2(r, f) / Sim.YAW, atan2(v.y, Vector2(f, r).length()) / Sim.PITCH)
	seen += (threat - seen) * minf(1.0, dt / 0.18)
	var bind := w.contact_of(me)
	bound = bound + dt if bind else 0.0
	open = open + dt if foe.dir.dot(foe.facing) < 0.3 else 0.0 # their point is off me
	t += dt

	var out := Sim.Intent.new()
	if yields and (me.lame or not (me.arms[0] and me.arms[1])):
		out.give_up = true
		return out
	var grip := Vector2.ZERO # where the hands should go this tick
	match state:
		GUARD:
			aim = aim.move_toward(GUARD_AIM + seen * 0.6, 3.0 * dt) # put the blade between theirs and me
			out.move = Vector2(strafe * (0.25 if engaged else 0.6), clampf((gap - (2.0 if engaged else 2.7)) * 2.0, -1.0, 1.0))
			if bound > 0.4: # in a long bind, bring the hands to the contact and take the leverage
				var at := bind.point - (me.pos + Vector3.UP * 1.2)
				grip = Vector2(at.dot(me.right), at.y) / Sim.HANDS
			if engaged and rng.randf() < dt * 0.3:
				strafe = -strafe
			if gap < 3.0:
				wait -= dt if engaged else dt * 0.45
			if wait <= 0.0 or (engaged and open > 0.25 and gap < 2.2):
				state = WINDUP
				t = 0.0
				attack = ATTACKS[rng.randi() % ATTACKS.size()]
		WINDUP:
			aim = aim.move_toward(attack[0], 6.0 * dt)
			grip = attack[2] if attack.size() > 2 else Vector2.ZERO
			out.move.y = 1.0 if gap > 1.4 else 0.0
			if t > 0.38 and (gap < 1.7 or t > 0.9):
				state = CUT
				t = 0.0
		CUT:
			aim = aim.move_toward(attack[1], 14.0 * dt)
			grip = attack[2] if attack.size() > 2 else Vector2.ZERO
			out.extend = true
			out.move.y = 0.6 if gap > 1.3 else 0.0
			if t > 0.4:
				state = RECOVER
				t = 0.0
		RECOVER:
			aim = aim.move_toward(GUARD_AIM, 2.5 * dt) # slow back to guard: this is the opening
			out.move.y = -0.6
			if t > 0.6:
				state = GUARD
				wait = 1.0 + rng.randf() * 1.8
	hands = hands.move_toward(grip.clamp(-Vector2.ONE, Vector2.ONE), 5.0 * dt)
	out.hands = hands
	out.aim = aim
	out.brace = state == GUARD and bound > 0.4
	return out
