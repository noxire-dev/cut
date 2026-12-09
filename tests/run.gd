extends SceneTree
## The rules that can break. Run: godot --headless --path . --script tests/run.gd

var _failures := 0


func _init() -> void:
	await process_frame # the gore tests need nodes that are in the tree
	for test in [
		"a_cut_lands_on_a_fighter_whose_blade_is_out_of_the_way",
		"a_blade_held_in_the_path_of_the_cut_stops_it",
		"a_blade_laid_slowly_on_the_body_does_not_cut",
		"in_a_bind_the_blade_met_nearer_its_grip_gives_way_less",
		"raising_the_hands_levels_a_tilted_blade_about_its_tip",
		"hands_brought_to_the_contact_take_the_leverage",
		"two_ais_fight_and_nothing_blows_up",
		"the_player_turns_to_the_foe_it_locks_on_to",
		"the_lock_leaves_a_fallen_foe_for_the_one_standing",
		"one_against_two_runs_to_a_finish",
		"a_cut_to_the_arm_takes_the_arm_and_the_second_takes_the_man",
		"a_cut_to_the_legs_lames_him_and_the_second_fells_him",
		"one_hand_gives_way_sooner_in_a_bind",
		"a_level_sweep_of_the_mouse_is_a_level_cut_fast_enough_to_kill",
		"extending_steps_him_in_and_letting_go_brings_him_back",
		"a_dash_is_a_short_straight_burst_that_must_cool",
		"a_man_with_his_arms_out_cannot_turn_with_a_dash_past_him",
		"the_ronin_guards_toward_a_wind_up",
		"the_ronin_sometimes_dashes_out_of_a_cut_and_sometimes_stands",
		"a_sheathed_sword_neither_guards_nor_cuts",
		"a_man_who_yields_kneels_unarmed_and_any_cut_kills_him",
		"the_encounter_remembers_whether_you_listened_and_what_you_did",
		"a_level_cut_parts_a_man_along_the_blades_plane",
		"a_downward_cut_splits_him_left_from_right",
		"the_pieces_can_be_cut_again_and_a_miss_cuts_nothing",
		"a_thrust_leaves_him_whole_and_jointed",
		"what_is_cut_off_comes_away",
	]:
		var before := _failures
		call("_" + test)
		print(("ok    " if _failures == before else "FAIL  ") + test.replace("_", " "))
	print("%d failed" % _failures)
	quit(1 if _failures else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		print("      expected: " + what)


func _still(x: float, y: float, extend := false) -> Sim.Intent:
	return Sim.Intent.new(Vector2(x, y), extend)


## Runs the world and returns every fighter that was felled.
func _run(w: Sim, seconds: float, ia: Callable, ib: Callable, each := Callable()) -> Array:
	var got := []
	var t := 0.0
	while t < seconds:
		w.step([ia.call(t), ib.call(t)])
		for hit in w.hits:
			if hit.fatal:
				got.append(hit.on)
		if each.is_valid():
			each.call()
		t += Sim.TICK
	return got


## B winds up on its right, then cuts across the body with arms extended.
func _side_cut(t: float) -> Sim.Intent:
	return _still(0.9, 0.2) if t < 0.5 else _still(-0.8, 0.1, true)


func _a_cut_lands_on_a_fighter_whose_blade_is_out_of_the_way() -> void:
	var w := Sim.new(1.45)
	var seen := {hits = []}
	_run(w, 1.2, func(_t): return _still(0, -1), _side_cut, func(): seen.hits.append_array(w.hits))
	_check(seen.hits.size() == 1 and seen.hits[0].on == w.a, "only A is hit, got %d hits" % seen.hits.size())
	w = Sim.new(1.5)
	var hits := _swing_through(w, w.b.pos + Vector3(0, 1.62, 0), Vector3.RIGHT)
	_check(hits.size() == 1 and hits[0].part == Sim.Part.VITAL and not w.b.alive, "a cut to the head kills")


func _a_blade_held_in_the_path_of_the_cut_stops_it() -> void:
	var w := Sim.new(1.45)
	var seen := {bound = false}
	var got := _run(w, 1.2, func(_t): return _still(-0.15, 0.9), _side_cut,
		func(): seen.bound = seen.bound or w.contact != null)
	_check(seen.bound, "the blades met")
	_check(got.is_empty(), "nobody is hit")


func _a_blade_laid_slowly_on_the_body_does_not_cut() -> void:
	var w := Sim.new(1.3)
	w.b.dir = Sim.aim_dir(w.b, Vector2(0.9, 0.1)) # start out to the side, arms already extended
	w.b.ext = 1.0
	w.a.dir = Sim.aim_dir(w.a, Vector2(0, 1)) # defender's blade already raised, clear of both bodies
	var seen := {graze = false}
	var got := _run(w, 4.0, func(_t): return _still(0, 1), func(t): return _still(0.9 - t * 0.4, 0.1, true),
		func(): seen.graze = seen.graze or w.grazes.has(w.b))
	_check(got.is_empty(), "nobody is hit")
	_check(seen.graze, "the touch is reported as a graze")


func _in_a_bind_the_blade_met_nearer_its_grip_gives_way_less() -> void:
	var w := Sim.new(1.6)
	# A holds an upright guard. B leans a level blade against it and pushes across.
	_run(w, 1.5, func(_t): return _still(0, 0.8), func(t): return _still(maxf(-0.5, 0.5 - t), 0.15))
	_check(w.contact != null, "the blades are bound")
	if w.contact == null:
		return
	_check(w.contact.arm_a < w.contact.arm_b, "A is met nearer its grip")
	var off_a := w.a.dir.angle_to(Sim.aim_dir(w.a, Vector2(0, 0.8)))
	var off_b := w.b.dir.angle_to(Sim.aim_dir(w.b, Vector2(-0.5, 0.15)))
	_check(off_b > off_a * 1.5, "B gives way more (%.2f vs %.2f)" % [off_b, off_a])
	# Each blade is pushed off its aim in proportion to its own arm.
	var arms := w.contact.arm_b / w.contact.arm_a
	_check(absf(off_b / off_a - arms) < 0.5, "give ratio %.2f matches arm ratio %.2f" % [off_b / off_a, arms])


func _raising_the_hands_levels_a_tilted_blade_about_its_tip() -> void:
	var w := Sim.new(5.0) # far apart: nothing touches
	var tilted := _still(0, 0.45)
	_run(w, 1.0, func(_t): return tilted, func(_t): return _still(0, 0.1))
	var tip_before := w.a.tip
	_check(w.a.dir.y > 0.5, "the blade starts tilted up (%.2f)" % w.a.dir.y)
	var raised := _still(0, 0.45)
	raised.hands = Vector2(0, 1)
	_run(w, 1.0, func(_t): return raised, func(_t): return _still(0, 0.1))
	_check(absf(w.a.dir.y) < 0.1, "the blade ends level (%.2f)" % w.a.dir.y)
	_check(w.a.hilt.y > 1.4, "the hilt came up (%.2f)" % w.a.hilt.y)
	_check(w.a.tip.distance_to(tip_before) < 0.05, "the tip stayed put (moved %.2f)" % w.a.tip.distance_to(tip_before))


## The bind from the leverage test, with A's hands low or raised to the contact.
func _bind_with_hands(y: float) -> Sim:
	var w := Sim.new(1.6)
	var guard := _still(0, 0.8)
	guard.hands = Vector2(0, y)
	_run(w, 1.5, func(_t): return guard, func(t): return _still(maxf(-0.5, 0.5 - t), 0.15))
	return w


func _hands_brought_to_the_contact_take_the_leverage() -> void:
	var low := _bind_with_hands(-1.0)
	var high := _bind_with_hands(0.3)
	_check(low.contact != null and high.contact != null, "both binds hold")
	if low.contact == null or high.contact == null:
		return
	_check(absf(high.contact.arm_a) < absf(low.contact.arm_a), "the contact is nearer the grip with the hands raised")
	var off_low := low.a.dir.angle_to(Sim.target_dir(low.a, Vector2(0, 0.8)))
	var off_high := high.a.dir.angle_to(Sim.target_dir(high.a, Vector2(0, 0.8)))
	_check(off_high < off_low * 0.6, "A gives way less with the hands raised (%.2f vs %.2f)" % [off_high, off_low])


func _two_ais_fight_and_nothing_blows_up() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var w := Sim.new()
	var a := DuelAI.new(rng)
	var b := DuelAI.new(rng)
	var cuts := 0
	var binds := 0
	var finite := true
	var t := 0.0
	while t < 120.0:
		w.step([a.think(w, w.a, w.b, Sim.TICK), b.think(w, w.b, w.a, Sim.TICK)])
		binds += 1 if w.contact else 0
		finite = finite and (w.a.dir + w.b.dir + w.a.pos + w.b.pos).is_finite()
		if not (w.a.alive and w.b.alive):
			cuts += 1
			w = Sim.new()
			a = DuelAI.new(rng)
			b = DuelAI.new(rng)
		t += Sim.TICK
	_check(finite, "every position stays finite")
	_check(binds > 100, "blades meet (%d bound ticks)" % binds)
	_check(cuts > 3, "someone gets cut (%d rounds decided)" % cuts)


func _the_player_turns_to_the_foe_it_locks_on_to() -> void:
	var w := Sim.new(5.0, 2)
	var me := w.fighters[0]
	var to_second := (w.fighters[2].pos - me.pos).normalized()
	_check(me.target == 1, "the lock starts on the first foe")
	var switch := _still(0, 0.1)
	switch.target = 2
	w.step([switch, _still(0, 0.1), _still(0, 0.1)])
	_check(me.target == 2, "the lock moves when asked")
	_check(me.facing.angle_to(to_second) > 0.5, "the body has not snapped round yet")
	for i in 60:
		w.step([_still(0, 0.1), _still(0, 0.1), _still(0, 0.1)])
	_check(me.facing.angle_to(to_second) < 0.01, "half a second later it faces the second foe")


func _the_lock_leaves_a_fallen_foe_for_the_one_standing() -> void:
	var w := Sim.new(5.0, 2)
	w.fighters[1].alive = false
	w.step([_still(0, 0.1), _still(0, 0.1), _still(0, 0.1)])
	_check(w.fighters[0].target == 2, "the lock is on the second foe")
	var back := _still(0, 0.1)
	back.target = 1
	w.step([back, _still(0, 0.1), _still(0, 0.1)])
	_check(w.fighters[0].target == 2, "a fallen foe cannot be locked")


func _one_against_two_runs_to_a_finish() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var w := Sim.new(5.0, 2)
	var me := DuelAI.new(rng)
	var foes := [DuelAI.new(rng, 1.0), DuelAI.new(rng, -1.0)]
	var finite := true
	var t := 0.0
	while t < 120.0 and w.fighters[0].alive and (w.fighters[1].alive or w.fighters[2].alive):
		var p := w.fighters[0]
		var intents := [me.think(w, p, w.fighters[p.target], Sim.TICK)]
		for k in 2:
			intents.append(foes[k].think(w, w.fighters[k + 1], p, Sim.TICK, p.target == k + 1))
		w.step(intents)
		for f in w.fighters:
			finite = finite and (f.dir + f.pos).is_finite()
		t += Sim.TICK
	_check(finite, "every position stays finite")
	_check(t < 120.0, "the fight is decided inside two minutes (%.0f s)" % t)


## Put A's blade through `point` on B, moving at 8 rad/s across `sweep`, and run one tick.
## Returns the hits on B in that tick.
func _swing_through(w: Sim, point: Vector3, sweep: Vector3) -> Array:
	var x := w.a
	x.ext = 1.0
	for i in 8: # stand where the last tenth of the blade reaches the point, and no further
		var to := point - x.hilt
		x.pos += (to * Vector3(1, 0, 1)).normalized() * (to.length() - Sim.BLADE * 0.9)
		x.dir = to.normalized()
		w._hold(x, 0.0)
	x.vel = (sweep - x.dir * sweep.dot(x.dir)).normalized() * 8.0
	var hold := Sim.Intent.new(Vector2.ZERO, true)
	w.step([hold, _still(0, 0.1)])
	# Standing this close can shove B's blade into A; only what A's swing did is of interest.
	return w.hits.filter(func(hit: Sim.Hit) -> bool: return hit.on == w.b)


func _reach_out(f: Sim.Fighter) -> void:
	f.ext = 1.0
	Sim.new()._hold(f, 0.0)


func _wait(w: Sim, seconds: float) -> void:
	w.a.dir = Sim.aim_dir(w.a, Vector2(0, 1)) # A's blade up and out of the way
	w.a.vel = Vector3.ZERO
	var t := 0.0
	while t < seconds:
		w.step([_still(0, 1), _still(0, 0.1)])
		t += Sim.TICK


func _a_cut_to_the_arm_takes_the_arm_and_the_second_takes_the_man() -> void:
	var w := Sim.new(1.5)
	_reach_out(w.b) # held in close his arms are against his chest, and a cut there kills him
	var arm := Sim.arm_of(w.b, 1)
	var hits := _swing_through(w, arm[0].lerp(arm[1], 0.8), Vector3.DOWN)
	_check(hits.size() == 1 and hits[0].part == Sim.Part.ARM and hits[0].limb == 1, "the right forearm is hit (%d hits)" % hits.size())
	if hits.size() != 1:
		return
	_check(not hits[0].fatal and w.b.alive, "he is still standing")
	_check(w.b.arms == [true, false], "his right hand is off the sword")
	_check(not hits[0].whole, "a cut near the wrist leaves the upper arm")
	arm = Sim.arm_of(w.b, 0)
	_check(_swing_through(w, arm[0].lerp(arm[1], 0.8), Vector3.DOWN).is_empty(), "the same swing cannot wound him twice")
	_wait(w, Sim.HURT + 0.1)
	_reach_out(w.b)
	arm = Sim.arm_of(w.b, 0)
	hits = _swing_through(w, arm[0].lerp(arm[1], 0.8), Vector3.DOWN)
	_check(hits.size() == 1 and hits[0].fatal and not w.b.alive, "losing the second arm fells him")


## Lay A's blade level through leg `k` of B from that leg's side, moving forward fast
## enough to cut, and apply what it does. From the front his hands and blade cover his legs.
func _cut_leg(w: Sim, k: int, along: float) -> Sim.Hit:
	var leg := Sim.leg_of(w.b, k)
	var out := w.b.right * (1.0 if k else -1.0)
	w.a.hilt = leg[0].lerp(leg[1], along) + out * (Sim.BLADE * 0.9)
	w.a.dir = -out
	w.a.tip = w.a.hilt + w.a.dir * Sim.BLADE
	w.a.hilt_vel = Vector3.ZERO
	w.a.vel = w.b.facing * 8.0
	var hit := w._strike(w.a, w.b)
	if hit:
		w._wound(hit)
	return hit


func _a_cut_to_the_legs_lames_him_and_the_second_fells_him() -> void:
	var w := Sim.new(3.0)
	var hit := _cut_leg(w, 1, 0.7)
	_check(hit != null and hit.part == Sim.Part.LEG and hit.limb == 1, "his right leg is hit")
	if hit == null:
		return
	_check(not hit.fatal and w.b.alive and w.b.lame and w.b.legs == [true, false], "he has lost that leg, not his life")
	_check(not hit.whole, "a cut below the knee leaves the thigh")
	var sound := Sim.new(3.0)
	var from := w.b.pos
	var walk := Sim.Intent.new()
	walk.move = Vector2(1, 0) # sideways, so nobody runs into anybody
	for i in 120:
		w.step([_still(0, 1), walk])
		sound.step([_still(0, 1), walk])
	var limped := w.b.pos.distance_to(from)
	var walked := sound.b.pos.distance_to(from)
	_check(absf(limped / walked - Sim.LAME) < 0.1, "he walks at %.2f of a sound man's pace (%.2f)" % [Sim.LAME, limped / walked])
	hit = _cut_leg(w, 0, 0.3)
	_check(hit != null and hit.whole, "a cut above the knee takes the whole leg")
	_check(hit != null and hit.fatal and not w.b.alive, "losing the second leg fells him")


## How far A's upright guard is pushed off its aim by B leaning a level blade on it.
func _give(one_handed: bool) -> float:
	var w := Sim.new(1.6)
	w.a.arms[1] = not one_handed
	_run(w, 1.5, func(_t): return _still(0, 0.8), func(t): return _still(maxf(-0.5, 0.5 - t), 0.15))
	return w.a.dir.angle_to(Sim.aim_dir(w.a, Vector2(0, 0.8))) if w.contact else -1.0


func _one_hand_gives_way_sooner_in_a_bind() -> void:
	var two := _give(false)
	var one := _give(true)
	_check(two > 0.0 and one > 0.0, "both binds hold")
	_check(one > two * 1.3, "one hand is pushed further off its guard (%.2f vs %.2f)" % [one, two])


func _a_level_sweep_of_the_mouse_is_a_level_cut_fast_enough_to_kill() -> void:
	var w := Sim.new(6.0) # far apart: nothing in the way
	var seen := {low = INF, high = -INF, fastest = 0.0, middle = 0.0, left = INF, right = -INF}
	var t := 0.0
	while t < 1.0: # wound back to the left, then the mouse crosses to the right in an eighth of a second
		var k := clampf((t - 0.5) / 0.12, 0.0, 1.0)
		w.step([_still(lerpf(-0.9, 0.9, k), 0.45, true), _still(0, 0.1)])
		if k > 0.0 and absf(w.a.dir.dot(w.a.right)) < 0.9: # while the blade is crossing in front of him
			seen.low = minf(seen.low, w.a.tip.y)
			seen.high = maxf(seen.high, w.a.tip.y)
			seen.fastest = maxf(seen.fastest, (w.a.hilt_vel + w.a.vel * (Sim.BLADE * 0.8)).length())
			seen.middle = maxf(seen.middle, (w.a.hilt_vel + w.a.vel * (Sim.BLADE * 0.5)).length())
			seen.left = minf(seen.left, w.a.sweep)
			seen.right = maxf(seen.right, w.a.sweep)
		t += Sim.TICK
	_check(seen.high - seen.low < 0.15, "the tip stays level as it crosses (%.2f to %.2f m)" % [seen.low, seen.high])
	_check(seen.right - seen.left > Sim.SWEEP, "the hands travel across with the cut (%.2f m)" % (seen.right - seen.left))
	_check(seen.middle > Sim.CUT_SPEED * 1.3, "so the middle of the blade cuts too (%.1f m/s)" % seen.middle)
	_check(seen.fastest > Sim.CUT_SPEED * 1.3, "the cutting third of the blade is moving fast enough to cut (%.1f m/s)" % seen.fastest)
	w = Sim.new(1.9) # the step in covers the rest
	var hits := []
	t = 0.0
	while t < 1.0 and hits.is_empty():
		var k := clampf((t - 0.5) / 0.12, 0.0, 1.0)
		w.step([_still(lerpf(-0.9, 0.9, k), 0.45, true), _still(0.9, 0.1)]) # his blade off to his side
		hits = w.hits.filter(func(hit: Sim.Hit) -> bool: return hit.on == w.b)
		t += Sim.TICK
	_check(hits.size() == 1 and hits[0].fatal and hits[0].point.y > 1.4, "aimed high from a step away, it takes him at the neck (%s)" % ("y %.2f" % hits[0].point.y if hits else "no hit"))

func _extending_steps_him_in_and_letting_go_brings_him_back() -> void:
	var w := Sim.new(6.0)
	var gap := w.a.pos.distance_to(w.b.pos)
	_run(w, 0.5, func(_t: float) -> Sim.Intent: return _still(0, 0.1, true), func(_t: float) -> Sim.Intent: return _still(0, 0.1))
	var lunged := gap - w.a.pos.distance_to(w.b.pos)
	_check(absf(lunged - Sim.LUNGE) < 0.01, "arms out, he is a step closer (%.2f m)" % lunged)
	_run(w, 0.5, func(_t: float) -> Sim.Intent: return _still(0, 0.1), func(_t: float) -> Sim.Intent: return _still(0, 0.1))
	_check(absf(gap - w.a.pos.distance_to(w.b.pos)) < 0.01, "arms home, he is back where he stood")
	w.a.legs[0] = false
	_run(w, 0.5, func(_t: float) -> Sim.Intent: return _still(0, 0.1, true), func(_t: float) -> Sim.Intent: return _still(0, 0.1))
	lunged = gap - w.a.pos.distance_to(w.b.pos)
	_check(lunged < Sim.LUNGE * 0.5, "on one leg it is barely a step (%.2f m)" % lunged)

func _dash(x: float, y: float, extend := false) -> Sim.Intent:
	var out := _still(0, 0.1, extend)
	out.move = Vector2(x, y)
	out.dash = true
	return out


func _a_dash_is_a_short_straight_burst_that_must_cool() -> void:
	var w := Sim.new(6.0)
	var from := w.a.pos
	var right := w.a.right
	w.step([_dash(1, 0), _still(0, 0.1)])
	_run(w, 0.3, func(_t: float) -> Sim.Intent: return _dash(0, 0), func(_t: float) -> Sim.Intent: return _still(0, 0.1))
	var went := w.a.pos - from
	_check(absf(went.dot(right) - Sim.DASH) < 0.03 and absf(went.length() - Sim.DASH) < 0.03, "he goes the dash's length to his right, and asking again at once does nothing (%.2f m)" % went.length())
	_run(w, Sim.DASH_COOL, func(_t: float) -> Sim.Intent: return _still(0, 0.1), func(_t: float) -> Sim.Intent: return _still(0, 0.1))
	from = w.a.pos
	var back := -w.a.facing
	_run(w, 0.3, func(_t: float) -> Sim.Intent: return _dash(0, 0), func(_t: float) -> Sim.Intent: return _still(0, 0.1))
	_check((w.a.pos - from).dot(back) > Sim.DASH - 0.03, "cooled, and with no way asked for, he dashes straight back")
	w.a.legs[1] = false
	_run(w, Sim.DASH_COOL, func(_t: float) -> Sim.Intent: return _still(0, 0.1), func(_t: float) -> Sim.Intent: return _still(0, 0.1))
	from = w.a.pos
	_run(w, 0.3, func(_t: float) -> Sim.Intent: return _dash(0, 0), func(_t: float) -> Sim.Intent: return _still(0, 0.1))
	_check(w.a.pos.distance_to(from) < 0.01, "a man on one leg cannot dash")


## How far off the line B is facing A stands, in radians, after A dashes past B's left side.
func _flank(his_arms_out: bool) -> float:
	var w := Sim.new(2.2)
	_run(w, 0.3, func(_t: float) -> Sim.Intent: return _still(0, 0.1), func(_t: float) -> Sim.Intent: return _still(-0.9, 0.1, his_arms_out))
	w.step([_dash(1, 0.6), _still(-0.9, 0.1, his_arms_out)])
	_run(w, Sim.DASH_TIME, func(_t: float) -> Sim.Intent: return _still(0, 0.1), func(_t: float) -> Sim.Intent: return _still(-0.9, 0.1, his_arms_out))
	var to_me := w.a.pos - w.b.pos
	return absf(w.b.facing.signed_angle_to(to_me.normalized(), Vector3.UP))


func _a_man_with_his_arms_out_cannot_turn_with_a_dash_past_him() -> void:
	var guarded := _flank(false)
	var committed := _flank(true)
	_check(guarded < 0.15, "in guard he turns with it and still faces you (%.2f rad off)" % guarded)
	_check(committed > 0.3, "arms out, he is left facing where you were (%.2f rad off)" % committed)

## Where the ronin's guard ends up after watching A hold his blade at `x` from out of reach.
func _guard_against(x: float) -> float:
	var w := Sim.new(2.8)
	var ai := DuelAI.new(RandomNumberGenerator.new())
	ai.wait = 99.0 # he is not coming in: this is only about his guard
	_run(w, 0.8, func(_t: float) -> Sim.Intent: return _still(x, 0.3), func(_t: float) -> Sim.Intent:
		var out := ai.think(w, w.b, w.a, Sim.TICK)
		out.move = Vector2.ZERO
		return out)
	return ai.aim.x


func _the_ronin_guards_toward_a_wind_up() -> void:
	var centred := _guard_against(0.0)
	var wound := _guard_against(0.9)
	_check(absf(centred) < 0.15, "against a blade on the centre line his guard stays there (%.2f)" % centred)
	_check(absf(wound) > 0.4, "against a blade wound back to one side his guard goes out to meet it (%.2f)" % wound)
	_check(signf(_guard_against(-0.9)) == -signf(wound), "and to the other side for the other wind-up")


func _the_ronin_sometimes_dashes_out_of_a_cut_and_sometimes_stands() -> void:
	var dashed := 0
	for seed_ in 40:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_
		var w := Sim.new(2.4)
		var ai := DuelAI.new(rng)
		ai.wait = 99.0
		var did := [false]
		_run(w, 0.4, func(_t: float) -> Sim.Intent: return _still(0.9, 0.3, true), func(_t: float) -> Sim.Intent:
			var out := ai.think(w, w.b, w.a, Sim.TICK)
			did[0] = did[0] or out.dash
			return out)
		dashed += 1 if did[0] else 0
	_check(dashed > 8 and dashed < 30, "out of 40 ronin shown the same cut, some dash and some stand (%d dashed)" % dashed)

func _a_sheathed_sword_neither_guards_nor_cuts() -> void:
	var w := Sim.new(1.5)
	var away := _still(0, 0.1)
	away.sheathed = true
	w.step([away, _still(0, 0.1)])
	_check(not w.a.drawn, "his sword is in its scabbard")
	var hits := _swing_through(w, w.b.pos + Vector3(0, 1.62, 0), Vector3.RIGHT) # this helper holds the sword out
	_check(hits.size() == 1, "drawn, the same swing kills")
	w = Sim.new(1.5)
	w.a.drawn = false
	w.a.dir = (w.b.pos + Vector3(0, 1.3, 0) - w.a.hilt).normalized()
	w.a.vel = Vector3.RIGHT * 8.0
	w.step([away, _still(0, 0.1)])
	_check(w.hits.is_empty() and w.b.alive, "sheathed, it cuts nothing")
	w = Sim.new(1.45) # the cut that a raised blade stops, against a man who has not drawn
	var got := _run(w, 1.2, func(_t): var i := _still(-0.15, 0.9); i.sheathed = true; return i, _side_cut,
		func(): got_bind = got_bind or w.contact != null)
	_check(not got_bind, "sheathed, it stops nothing")
	_check(not w.a.alive or not w.a.arms[0] or not w.a.arms[1] or got.size() > 0, "the cut reaches him")


var got_bind := false


func _a_man_who_yields_kneels_unarmed_and_any_cut_kills_him() -> void:
	var w := Sim.new(1.5)
	var ai := DuelAI.new()
	ai.yields = true
	_check(not ai.think(w, w.b, w.a, Sim.TICK).give_up, "a whole man fights on")
	w.b.arms[1] = false
	var intent := ai.think(w, w.b, w.a, Sim.TICK)
	_check(intent.give_up, "with an arm gone, he gives up")
	var stubborn := DuelAI.new()
	_check(not stubborn.think(w, w.b, w.a, Sim.TICK).give_up, "a ronin of the duel mode never does")
	var from := w.b.pos
	intent.move = Vector2(1, 1)
	for i in 60:
		w.step([_still(0, 1), intent])
	_check(w.b.yielded and not w.b.drawn and w.b.alive, "he has yielded, and his sword is out of his hands")
	_check(w.b.pos.distance_to(from) < 0.01, "he stays where he knelt")
	_reach_out(w.b)
	var hits := _swing_through(w, w.b.pos + Vector3(0, 1.3 - Sim.KNEEL, 0), Vector3.RIGHT)
	_check(hits.size() == 1 and hits[0].fatal and not w.b.alive, "a cut to a kneeling man kills him")


func _the_encounter_remembers_whether_you_listened_and_what_you_did() -> void:
	var w := Sim.new(9.0)
	var story := Encounter.new()
	story.step(w, false, false)
	_check(story.phase == Encounter.Phase.WALK and story.sheathed and not story.hostile, "it starts on the road, swords away")
	w.a.pos = w.b.pos + Vector3(0, 0, 3.0)
	story.step(w, false, false)
	_check(story.phase == Encounter.Phase.TALK and story.speech()[1] == Encounter.LINES[0][1], "close up, he speaks")
	for i in Encounter.LINES.size() - 1:
		_check(not story.hostile, "he waits while you listen")
		story.step(w, true, false)
	_check(story.phase == Encounter.Phase.DUEL and story.heard and story.hostile and not story.sheathed, "heard out, he calls you to draw")
	w.b.yielded = true
	story.step(w, false, false)
	_check(story.phase == Encounter.Phase.YIELDED, "he yields and the duel stops")
	story.step(w, false, true)
	_check(story.outcome == Encounter.Outcome.SPARED and story.sheathed, "sheathing over him spares him")
	_check(story.ending()[2] == "He knows your face now, and you know his.", "and the ending knows you listened")

	story = Encounter.new()
	story.step(w, false, false)
	story.step(w, false, true)
	_check(story.phase == Encounter.Phase.DUEL and not story.heard, "drawing first cuts him off")
	story.step(w, false, false)
	w.b.alive = false
	story.step(w, false, false)
	_check(story.outcome == Encounter.Outcome.EXECUTED, "killing a man who has yielded is remembered as that")
	_check(story.ending()[2] == "You never learned why he came.", "and the ending knows you did not listen")

	w = Sim.new(2.0)
	story = Encounter.new()
	story.step(w, false, true)
	w.b.alive = false
	story.step(w, false, false)
	_check(story.outcome == Encounter.Outcome.KILLED, "a man killed on his feet is not an execution")
	w = Sim.new(2.0)
	story = Encounter.new()
	story.step(w, false, true)
	w.a.alive = false
	story.step(w, false, false)
	_check(story.outcome == Encounter.Outcome.DIED, "and you can lose")


## A man in his guard, cut down by a blade pointing away from the cutter and
## moving as `swing` says. Returns the gore, the cut's plane, and where he stood.
func _cut_down(swing: Vector3) -> Array:
	var blood := Blood.new()
	var gore := Gore.new(blood)
	root.add_child(gore)
	gore.add_child(blood) # so freeing the gore frees everything the test made
	var view := FighterView.new({kimono = Color.WHITE, hakama = Color.GRAY, skin = Color.WHITE, hair = Color.BLACK, head = "knot"})
	gore.add_child(view)
	var w := Sim.new()
	w.step([_still(0, 0.1), _still(0, 0.1)])
	view.show_fighter(w.b, Sim.TICK)
	var hit := Sim.Hit.new()
	hit.point = w.b.pos + Vector3(0, 1.2, 0)
	hit.dir = Vector3.FORWARD
	hit.vel = swing
	gore.kill(view, hit)
	return [gore, Plane(hit.dir.cross(swing).normalized(), hit.point), w.b.pos]


func _bodies(gore: Gore) -> Array:
	return gore.chunks.filter(func(chunk: Gore.Chunk) -> bool: return chunk.cuttable)


func _wounded(gore: Gore) -> Array:
	return _bodies(gore).filter(func(chunk: Gore.Chunk) -> bool:
		return chunk.parts.any(func(part: Gore.Part) -> bool: return not part.meat.v.is_empty()))


## True if no piece has flesh on both sides of the plane.
func _parted(gore: Gore, plane: Plane) -> bool:
	for chunk: Gore.Chunk in _bodies(gore):
		var front := 0
		var back := 0
		for part: Gore.Part in chunk.parts:
			for v in part.skin.v + part.meat.v:
				var d := plane.distance_to(chunk.global_transform * v)
				front += int(d > 0.002)
				back += int(d < -0.002)
		if front and back:
			return false
	return true


func _a_level_cut_parts_a_man_along_the_blades_plane() -> void:
	var made := _cut_down(Vector3(6, 0, 0))
	var gore: Gore = made[0]
	_check(absf((made[1] as Plane).normal.y) > 0.99, "a level swing cuts level")
	_check(_parted(gore, made[1]), "no piece lies on both sides of the cut")
	var heights: Array = _wounded(gore).map(func(c: Gore.Chunk) -> float: return (c.global_transform * c.bounds.get_center()).y)
	_check(heights.size() >= 2 and heights.max() > 1.2 and heights.min() < 1.2, "an open wound above the cut and one below (%d wounds)" % heights.size())
	gore.free()


func _a_downward_cut_splits_him_left_from_right() -> void:
	var made := _cut_down(Vector3(0, -6, 0))
	var gore: Gore = made[0]
	var x: float = (made[2] as Vector3).x
	_check(absf((made[1] as Plane).normal.x) > 0.99, "a downward swing cuts upright")
	_check(_parted(gore, made[1]), "no piece lies on both sides of the cut")
	var sides: Array = _wounded(gore).map(func(c: Gore.Chunk) -> float: return (c.global_transform * c.bounds.get_center()).x - x)
	_check(sides.size() >= 2 and sides.max() > 0.0 and sides.min() < 0.0, "an open wound on his left and one on his right (%d wounds)" % sides.size())
	gore.free()


func _the_pieces_can_be_cut_again_and_a_miss_cuts_nothing() -> void:
	var gore: Gore = _cut_down(Vector3(6, 0, 0))[0]
	var before := _bodies(gore).size()
	for chunk: Gore.Chunk in _bodies(gore):
		gore.slice(chunk, Plane(Vector3.UP, Vector3(0, 9, 0)), Vector3.RIGHT)
	_check(_bodies(gore).size() == before, "a cut that passes over him changes nothing")
	for height: float in [0.9, 0.6, 0.3]:
		for chunk: Gore.Chunk in _bodies(gore):
			gore.slice(chunk, Plane(Vector3.UP, Vector3(0, height, 0)), Vector3.RIGHT)
	_check(_bodies(gore).size() >= before + 3, "three more cuts leave at least three more pieces (%d to %d)" % [before, _bodies(gore).size()])
	for i in 60:
		for chunk: Gore.Chunk in _bodies(gore):
			gore.slice(chunk, Plane(Vector3.UP, Vector3(0, 0.02 + i * 0.03, 0)), Vector3.RIGHT)
	_check(gore.chunks.size() <= Gore.MAX_CHUNKS, "the field never holds more than %d pieces (%d)" % [Gore.MAX_CHUNKS, gore.chunks.size()])
	gore.free()


func _a_thrust_leaves_him_whole_and_jointed() -> void:
	var gore: Gore = _cut_down(Vector3(0, 0, -4))[0] # the blade moving along its own length
	_check(_wounded(gore).is_empty(), "a man run through is not cut apart")
	_check(_bodies(gore).size() == 10 and gore.links.size() == 9, "he falls as 10 bones on 9 joints (%d on %d)" % [_bodies(gore).size(), gore.links.size()])
	gore.free()


func _what_is_cut_off_comes_away() -> void:
	var gore: Gore = _cut_down(Vector3(0, 0, -4))[0]
	var arm: Gore.Chunk = _bodies(gore).filter(func(c: Gore.Chunk) -> bool: return c.bone == "fore0")[0]
	_check(gore.joined(arm) == 1, "a forearm hangs from its elbow")
	# The forearm runs along its own Y: cut it across the middle.
	var across := Plane(arm.global_basis * arm.bounds.get_longest_axis(), arm.global_transform * arm.bounds.get_center())
	var halves := gore.slice(arm, across, Vector3.DOWN * 6.0)
	_check(halves.size() == 2, "the forearm is in two")
	var held: Array = halves.map(func(c: Gore.Chunk) -> int: return gore.joined(c))
	_check(held.max() == 1 and held.min() == 0, "one half still hangs from the elbow, the other is free")
	_check(gore.links.size() == 9, "no joint was lost or made (%d)" % gore.links.size())

	var head: Gore.Chunk = _bodies(gore).filter(func(c: Gore.Chunk) -> bool: return c.bone == "head")[0]
	var at_neck := head.global_transform * head.bounds.get_center()
	at_neck.y = head.global_transform.origin.y + head.bounds.position.y + 0.04
	halves = gore.slice(head, Plane(Vector3.UP, at_neck), Vector3.RIGHT * 6.0)
	held = halves.map(func(c: Gore.Chunk) -> int: return gore.joined(c))
	_check(halves.size() == 2 and held.max() == 1 and held.min() == 0, "a head cut off above the neck joint is free of the body")
	gore.free()
