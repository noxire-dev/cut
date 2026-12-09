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


## Runs the world and returns every fighter that got hit.
func _run(w: Sim, seconds: float, ia: Callable, ib: Callable, each := Callable()) -> Array:
	var got := []
	var t := 0.0
	while t < seconds:
		w.step([ia.call(t), ib.call(t)])
		for hit in w.hits:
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
	var got := _run(w, 1.2, func(_t): return _still(0, -1), _side_cut)
	_check(got == [w.a], "only A is hit, got %d hits" % got.size())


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
		if not w.hits.is_empty():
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
	_check(_bodies(gore).size() == 8 and gore.links.size() == 7, "he falls as 8 bones on 7 joints (%d on %d)" % [_bodies(gore).size(), gore.links.size()])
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
	_check(gore.links.size() == 7, "no joint was lost or made (%d)" % gore.links.size())

	var head: Gore.Chunk = _bodies(gore).filter(func(c: Gore.Chunk) -> bool: return c.bone == "head")[0]
	var at_neck := head.global_transform * head.bounds.get_center()
	at_neck.y = head.global_transform.origin.y + head.bounds.position.y + 0.04
	halves = gore.slice(head, Plane(Vector3.UP, at_neck), Vector3.RIGHT * 6.0)
	held = halves.map(func(c: Gore.Chunk) -> int: return gore.joined(c))
	_check(halves.size() == 2 and held.max() == 1 and held.min() == 0, "a head cut off above the neck joint is free of the body")
	gore.free()
