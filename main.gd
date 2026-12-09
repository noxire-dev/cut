extends Node
## View, input and sound around the sim. Nothing here decides who gets cut.
##
## User args (after `--`): --demo plays AI against AI; --foes=2 starts against
## two; --shots=<dir> saves a screenshot of each state there and quits.

const IVORY := Color(0.91, 0.89, 0.85)
const HELP := """MOUSE   the tip of your sword
LEFT BUTTON   step in and extend the arms, so a cut or thrust reaches. The ring firms when it will
RIGHT BUTTON   brace: win the push, too slow to cut
WHEEL   raise or lower your hands, the tip stays          SHIFT + MOUSE   move them any way
W A S D   step          SPACE   dash that way, or back          Q   face the other man          MIDDLE   hands to centre
1  /  2   one or two ronin          3   the clearing: a man is waiting          R   new round          ESC   pause
CTRL + MOUSE   look around, the sword stays          V   first person
-  /  =   mouse speed          H   hints          F11   fullscreen

A blade in the way stops a blade. Meet his near your hands and you move him.
An arm or a leg can be cut off and a man fights on. The body or the head ends it.

click to draw"""

@onready var _stage: SubViewport = $View/Port ## the low-res 3D frame; everything in the world goes in here
@onready var _cam: Camera3D = $View/Port/Camera
@onready var _flash: ColorRect = $HUD/Flash
@onready var _score_label: Label = $HUD/Top/Score
@onready var _hint: Label = $HUD/Bottom/Hint
@onready var _reticle: Control = $HUD/Aim
@onready var _edges: Control = $HUD/Edges
@onready var _card: ColorRect = $HUD/Card
@onready var _kanji: Label = $HUD/Card/Box/Kanji
@onready var _line: Label = $HUD/Card/Box/Line
@onready var _help: Label = $HUD/Card/Box/Help

var _foes := 1
var _world: Sim
var _ais: Array[DuelAI] = [] ## one per foe
var _stand: DuelAI ## plays the player's side in --demo
var _views: Array[FighterView] = []
var _sfx := Sfx.new()
var _spark := MeshInstance3D.new() ## glows where the blades touch
var _mark := MeshInstance3D.new() ## floats over the man you are facing, when there are two
var _sparks: CPUParticles3D
var _blood := Blood.new()
var _gore := Gore.new(_blood)
var _then := Time.get_ticks_usec()
var _dust: CPUParticles3D
var _puffs: Array[CPUParticles3D] = [] ## per fighter: the dirt a dash kicks up
var _dashing: Array[float] = [0.0, 0.0, 0.0] ## per fighter: last tick's Fighter.dash_left

var _demo := false
var _started := false
var _aim := Vector2(0.0, 0.1)
var _hands := Vector2.ZERO ## -1..1, moved with Shift held
var _switch := -1 ## fighter index to lock on to next tick
var _speed := 1.0 ## mouse speed multiplier
var _hints := true
var _toast := ""
var _toast_left := 0.0

var _over := 0.0 ## real seconds since the round ended, 0 while fighting
var _score := Vector2i.ZERO ## x you, y them
var _shake := 0.0
var _story: Encounter ## the clearing, when it is being played; null in a plain duel
var _talk := false ## E was pressed since the last tick
var _draw := false ## F was pressed since the last tick
var _speech := Label.new() ## what is being said, under the picture's middle
var _gaze := Vector2.ZERO ## where he is looking, off the man he faces: radians right and up
var _gaze_to := Vector2.ZERO ## where Ctrl + mouse has turned it; zero once Ctrl is let go
var _lunge := 0.0 ## the player's step in, as his eyes follow it: a moment behind his feet
var _dash := false ## Space was pressed since the last tick
var _first := false ## the camera is behind the player's eyes, not over his shoulder
var _riding := false ## the first-person camera is fixed to the player's fallen head
var _ride := Transform3D() ## the camera in that head's space, as it was when he was felled
var _freeze := 0.0 ## real seconds of hit-stop left
var _was_bound := false
var _arm := 0.0 ## last tick's lever arm, to hear the contact slide
var _slide := 0.0 ## m/s the contact is travelling along the player's blade
var _look := Vector3(0, 1.25, 0)
var _pose: Sim.Intent = null ## --shots only: holds the player in a fixed stance


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_demo = "--demo" in args
	_foes = 2 if "--foes=2" in args else 1
	_started = _demo
	add_child(_sfx)
	var grey := func(v: float) -> Color: return Color(v, v, v)
	for look: Dictionary in [
		{kimono = grey.call(0.13), hakama = grey.call(0.07), skin = grey.call(0.6), hair = grey.call(0.03), head = "kasa"},
		{kimono = grey.call(0.92), hakama = grey.call(0.5), skin = grey.call(0.75), hair = grey.call(0.03), head = "knot"},
		{kimono = grey.call(0.45), hakama = grey.call(0.2), skin = grey.call(0.7), hair = grey.call(0.03), head = "band"},
	]:
		var view := FighterView.new(look)
		_stage.add_child(view)
		_views.append(view)
		var puff := _burst(Color(0.75, 0.75, 0.75, 0.6), 18, 0.55, 2.2)
		puff.spread = 40.0
		puff.gravity = Vector3(0, -2.5, 0)
		puff.scale_amount_min = 1.5
		puff.scale_amount_max = 4.0
		_stage.add_child(puff)
		_puffs.append(puff)
	$View/Port/Ground.material_override = Psx.mat(grey.call(0.5), Psx.noise(64, 0.7, 1.0, 1, 8), Vector2(70, 70), 0.0, Psx.GROUND)

	_spark.mesh = _ball(0.03)
	_mark.mesh = _ball(0.035)
	_sparks = _burst(Color.WHITE, 16, 0.35, 5.0)
	_dust = _burst(Color(0.9, 0.9, 0.9, 0.5), 90, 6.0, 3.0)
	_dust.one_shot = false
	_dust.explosiveness = 0.0
	_dust.gravity = Vector3.ZERO
	_dust.direction = Vector3(1.0, 0.05, 0.35)
	_dust.spread = 8.0
	_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_dust.emission_box_extents = Vector3(14, 1.4, 14)
	for node in [_spark, _mark, _sparks, _dust, _blood, _gore]:
		_stage.add_child(node)
	var floor_body := StaticBody3D.new() # for the pieces to land on; the fighters do not use physics
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_shape)
	_stage.add_child(floor_body)
	_dust.emitting = true

	_plant_trunks()
	_reticle.draw.connect(_draw_reticle)
	_speech.label_settings = _line.label_settings
	_speech.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speech.anchor_top = 0.68
	_speech.anchor_bottom = 0.76
	_speech.anchor_right = 1.0
	_speech.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$HUD.add_child(_speech)
	$HUD.move_child(_speech, _card.get_index())
	if args.has("--story"):
		_story = Encounter.new()
		_foes = 1
	_edges.draw.connect(_draw_edges)
	_reset()
	_first = args.has("--first")
	for arg in args:
		if arg.begins_with("--shots="):
			_take_shots(arg.trim_prefix("--shots="))


func _ball(radius: float) -> SphereMesh:
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	ball.radial_segments = 8
	ball.rings = 4
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ball.material = glow
	return ball


## A puff of small flecks thrown out at once: sparks. Also the drifting dust.
func _burst(color: Color, amount: int, life: float, speed: float) -> CPUParticles3D:
	var fleck := _ball(0.012)
	(fleck.material as StandardMaterial3D).albedo_color = color
	if color.a < 1.0:
		(fleck.material as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var puff := CPUParticles3D.new()
	puff.mesh = fleck
	puff.amount = amount
	puff.lifetime = life
	puff.one_shot = true
	puff.emitting = false
	puff.explosiveness = 1.0
	puff.direction = Vector3.UP
	puff.spread = 180.0
	puff.initial_velocity_min = speed * 0.3
	puff.initial_velocity_max = speed
	puff.scale_amount_min = 0.5
	puff.scale_amount_max = 1.6
	return puff


## Bare trunks, so stepping around him reads against something.
func _plant_trunks() -> void:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.12
	trunk.bottom_radius = 0.2
	trunk.height = 9.0
	trunk.radial_segments = 6
	trunk.rings = 3
	trunk.material = Psx.mat(Color(0.2, 0.2, 0.2), Psx.noise(16, 0.45, 1.0, 6, 0, true), Vector2(2, 3))
	var grove := MultiMesh.new()
	grove.transform_format = MultiMesh.TRANSFORM_3D
	grove.mesh = trunk
	grove.instance_count = 60
	for i in 60:
		var angle := i * 2.4
		var radius := 9.0 + (i * 7) % 26
		grove.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(cos(angle) * radius, 4.5, sin(angle) * radius)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = grove
	_stage.add_child(node)


func _running() -> bool:
	return _demo or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _say(text: String) -> void:
	_toast = text
	_toast_left = 1.6


func _unhandled_input(event: InputEvent) -> void:
	var held := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseButton and event.pressed:
		if not held and not _demo:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			_started = true
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			# The wheel is the hands' height, so the mouse can keep moving the tip at the same time.
			_hands.y = clampf(_hands.y + (0.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.25), -1.0, 1.0)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_hands = Vector2.ZERO
	elif event is InputEventMouseMotion and held:
		var moved: Vector2 = event.screen_relative
		var step := Vector2(moved.x, -moved.y) / 360.0 * _speed
		if Input.is_physical_key_pressed(KEY_CTRL): # his eyes move and his sword stays
			_gaze_to = (_gaze_to + step * 1.2).clamp(Vector2(-1.5, -1.2), Vector2(1.5, 0.8))
		elif Input.is_physical_key_pressed(KEY_SHIFT):
			_hands = (_hands + step).clamp(-Vector2.ONE, Vector2.ONE)
		else:
			_aim = (_aim + step).clamp(-Vector2.ONE, Vector2.ONE)
	elif event is InputEventKey and event.physical_keycode == KEY_CTRL and not event.pressed:
		_gaze_to = Vector2.ZERO # his eyes come back to the man in front of him
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_R:
				_reset()
			KEY_SPACE:
				_dash = true
			KEY_Q:
				_face_next()
			KEY_3:
				_foes = 1
				_story = Encounter.new()
				_reset()
				_say("THE CLEARING")
			KEY_E:
				_talk = true
			KEY_F:
				_draw = true
			KEY_1, KEY_2:
				_story = null
				_foes = 1 if event.physical_keycode == KEY_1 else 2
				_reset()
				_say("ONE RONIN" if _foes == 1 else "TWO RONIN")
			KEY_V:
				_first = not _first
				_say("FIRST PERSON" if _first else "OVER THE SHOULDER")
			KEY_H:
				_hints = not _hints
				_say("HINTS ON" if _hints else "HINTS OFF")
			KEY_MINUS, KEY_EQUAL:
				_speed = clampf(_speed * (1.15 if event.physical_keycode == KEY_EQUAL else 1.0 / 1.15), 0.3, 3.0)
				_say("MOUSE SPEED  %.1f" % _speed)
			KEY_F11:
				var full := get_window().mode == Window.MODE_FULLSCREEN
				get_window().mode = Window.MODE_WINDOWED if full else Window.MODE_FULLSCREEN
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Lock on to the next foe still standing.
func _face_next() -> void:
	var now := _world.a.target
	for hop in range(1, _foes):
		var index := 1 + (now - 1 + hop) % _foes
		if _world.fighters[index].alive:
			_switch = index
			return


func _player() -> Sim.Intent:
	var intent := Sim.Intent.new(_aim, Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	intent.brace = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	intent.hands = _hands
	intent.target = _switch
	_switch = -1
	intent.dash = _dash
	_dash = false
	intent.move = Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	return intent


func _reset() -> void:
	_world = Sim.new(9.0 if _story else 5.0, _foes)
	_card.visible = false
	_stand = DuelAI.new()
	_ais.clear()
	for k in _foes:
		_ais.append(DuelAI.new(null, 1.0 if k == 0 else -1.0))
	if _story:
		_story = Encounter.new()
		_ais[0].yields = true
	_talk = false
	_draw = false
	_aim = Vector2(0.0, 0.1)
	_hands = Vector2.ZERO
	_over = 0.0
	_was_bound = false
	_gore.clear()
	_blood.clear()
	_flash.color.a = 0.0
	for k in _views.size():
		_views[k].visible = k <= _foes
		_views[k].clear()
		for stain: Node in _views[k].stains():
			stain.queue_free()
		if k <= _foes:
			_blood.land_on(_views[k].body, Vector3(0, 0.15, 0), Vector3(0, 1.6, 0), 0.24)


func _standing() -> int:
	var count := 0
	for k in range(1, _world.fighters.size()):
		count += 1 if _world.fighters[k].alive else 0
	return count


## The sim ticks here, once per physics frame (120 Hz, set in project.godot).
func _physics_process(delta: float) -> void:
	if not _running():
		return
	var me := _world.a
	var mine := _pose if _pose else (_stand.think(_world, me, _world.fighters[me.target], Sim.TICK) if _demo else _player())
	var intents: Array = [mine]
	var alone := _standing() == 1
	if _story: # the story decides whether the swords are out; the fight itself is the same fight
		_story.step(_world, _talk, _draw)
		_talk = false
		_draw = false
		mine.sheathed = _story.sheathed
	for k in _foes:
		if _story and not _story.hostile:
			var waiting := Sim.Intent.new()
			waiting.sheathed = true
			intents.append(waiting)
		else:
			intents.append(_ais[k].think(_world, _world.fighters[k + 1], me, Sim.TICK, alone or me.target == k + 1))
	var was_drawn := me.drawn
	_world.step(intents)
	if me.drawn and not was_drawn:
		_sfx.ring(0.12) # steel leaving the scabbard
	for k in _world.fighters.size():
		if _world.fighters[k].yielded and not _views[k].dropped:
			_gore.disarm(_views[k])
			_sfx.thud()
	for f in _world.fighters:
		if f.alive:
			_gore.sweep(f) # the fallen can still be cut
	for k in _world.fighters.size(): # a dash is heard and seen where it starts: a scrape, and dirt thrown back
		var f := _world.fighters[k]
		if f.dash_left > _dashing[k]:
			_sfx.step(0.6 if f == me else 0.35)
			_puffs[k].position = f.pos + Vector3.UP * 0.05
			_puffs[k].direction = Vector3.UP * 0.5 - f.dash_dir
			_puffs[k].restart()
			if f == me:
				_cam.fov += 3.0 # the field rushes past, then settles
		_dashing[k] = f.dash_left

	var bind := _world.contact
	if bind and not _was_bound:
		var hard := clampf((bind.force - 1200.0) / 3000.0, 0.0, 1.0)
		_sfx.ring(clampf(bind.force / 2500.0, 0.05, 0.5), hard)
		_shake = maxf(_shake, clampf(bind.force / 40000.0, 0.0, 0.06))
		if bind.force > 1200.0:
			_sparks.position = bind.point
			_sparks.restart()
			_freeze = 0.03 + hard * 0.02
			if bind.a == me or bind.b == me: # the blow comes up his arms: the camera is knocked back from it
				_cam.position += (me.pos - bind.point).normalized() * (0.03 + hard * 0.07)
	_slide = absf(bind.arm_a - _arm) / delta if bind and _was_bound else 0.0
	_arm = bind.arm_a if bind else 0.0
	_was_bound = bind != null
	if _world.grazes.has(me) and not _demo:
		_say("TOO SLOW TO CUT  ·  swing through him, or hold LEFT and drive the point in")

	if _world.hits.is_empty():
		return
	for hit in _world.hits:
		_land(hit)
	_sfx.thud()
	_shake = 0.12
	# The picture stops on the cut, longer for one that ends a man, and the camera is carried the way the blade went.
	var deep: Sim.Hit = _world.hits[0]
	for hit in _world.hits:
		if hit.fatal:
			deep = hit
	_freeze = 0.11 if deep.fatal else 0.06
	_cam.position += deep.vel.normalized() * (0.12 if deep.fatal else 0.06)
	_cam.fov -= 3.0 if deep.fatal else 1.0
	if _story:
		return # the encounter closes the scene itself
	if _over > 0.0 or (me.alive and _standing() > 0):
		return # one of two is down and the fight goes on
	_over = 0.0001
	_score += Vector2i(1 if me.alive else 0, 0 if me.alive else 1)
	_flash.color.a = 0.4
	if not me.alive and _standing() == 0:
		_show_card("相打ち", "BOTH FELL", "", true)
	elif me.alive:
		_show_card("勝", "YOU CUT HIM DOWN" if _foes == 1 else "YOU CUT THEM DOWN", "", true)
	else:
		_show_card("敗", "YOU WERE CUT DOWN", "", true)


## Show what a hit did: an arm off, a leg opened, or a man down.
func _land(hit: Sim.Hit) -> void:
	var view := _views[_world.fighters.find(hit.on)]
	var mine := hit.on == _world.a
	_views[_world.fighters.find(hit.by)].wet(1.0)
	if hit.part == Sim.Part.ARM:
		_gore.sever(view, hit, view.arm_bones(hit.limb, hit.whole))
		view.lose_arm(hit.limb, hit.whole)
		_say("YOUR ARM IS GONE  ·  one hand holds the sword, and it gives way sooner" if mine else "YOU TOOK HIS ARM  ·  his blade is weaker now")
	elif hit.part == Sim.Part.LEG:
		_gore.sever(view, hit, view.leg_bones(hit.limb, hit.whole))
		view.lose_leg(hit.limb, hit.whole)
		_say("YOUR LEG IS GONE  ·  you can barely step" if mine else "YOU TOOK HIS LEG  ·  he cannot chase you")
	if mine:
		_flash.color.a = 0.25
	if hit.fatal:
		_gore.kill(view, hit, hit.part == Sim.Part.VITAL)
		view.visible = false
		_blood.forget(view.body)
		_blood.pool(hit.on.pos)


func _show_card(kanji: String, line: String, help := "", banner := false) -> void:
	_card.visible = true
	_card.color.a = 0.35 if banner else 0.72
	_kanji.text = kanji
	_line.text = line
	_help.text = help
	_help.visible = help != ""


## One line under the picture that says what the moment is asking for.
func _hint_text() -> String:
	if _story and _running() and _toast_left <= 0.0 and _story.prompt() != "":
		return _story.prompt()
	if _demo:
		return "DEMO  ·  AI AGAINST AI"
	if not _running():
		return ""
	if _toast_left > 0.0:
		return _toast
	if not _hints or _over > 0.0:
		return ""
	var me := _world.a
	var foe := _world.fighters[me.target]
	var gap := me.pos.distance_to(foe.pos)
	var other := "          Q  faces the other man" if _standing() > 1 else ""
	if _world.contact:
		return "BOUND  ·  aim past his blade  ·  RIGHT braces  ·  WHEEL brings your hands to the contact"
	if _ais[me.target - 1].state == DuelAI.RECOVER and gap < 2.4:
		return "HE IS OPEN"
	if gap > 2.1:
		return "W  closes the distance until the ring firms" + other
	return "hold LEFT and swing through him" + other


func _process(delta: float) -> void:
	var running := _running()
	# Slow motion, hit-stop and pause all go through the engine's clock, so the sim,
	# the flying pieces and the blood slow down together. These timers run on the wall clock.
	var now := Time.get_ticks_usec()
	var real := minf((now - _then) / 1e6, 0.1)
	_then = now
	_freeze = maxf(_freeze - real, 0.0)
	if running and _over > 0.0:
		_over += real
		if _over > 4.5:
			_reset()
	Engine.time_scale = 0.0 if not running else (0.03 if _freeze > 0.0 else (0.25 if _over > 0.0 and _over < 0.9 else 1.0))
	var me := _world.a
	var foe := _world.fighters[me.target]
	var bind := _world.contact

	if _over == 0.0:
		if not _started:
			_show_card("斬", "CUT", HELP)
		elif not running:
			_show_card("間", "PAUSED", "click to return")
		elif _story and _story.phase == Encounter.Phase.END:
			var closing := _story.ending()
			_show_card(closing[0], closing[1], closing[2], true)
		else:
			_card.visible = false
	_reticle.visible = running and me.drawn
	var said: Array[String] = _story.speech() if _story and running else (["", ""] as Array[String])
	_speech.text = said[1] if said[0] != "YOU" else "—  " + said[1]
	_speech.modulate = Color(1, 1, 1, 0.7) if said[0] == "YOU" else Color.WHITE
	_reticle.queue_redraw()
	_edges.visible = running
	_edges.queue_redraw()
	_toast_left -= real
	_score_label.text = "THE CLEARING" if _story else "YOU    %d  —  %d    RONIN" % [_score.x, _score.y] + ("  ×2" if _foes == 2 else "")
	_hint.text = _hint_text()
	_flash.color.a = move_toward(_flash.color.a, 0.0, real / 1.5)

	for k in _world.fighters.size():
		_views[k].show_fighter(_world.fighters[k], delta)
	_spark.visible = bind != null
	if bind:
		_spark.position = bind.point
		_spark.scale = Vector3.ONE * (0.6 + sqrt(bind.force) / 25.0)
	_mark.visible = running and _standing() > 1
	_mark.position = foe.pos + Vector3.UP * 1.95
	_dust.position = me.pos + Vector3(-6, 1.5, 0)
	_sfx.bind(bind.force if bind and running else 0.0, _slide, delta)
	_sfx.swing((me.hilt_vel + me.vel * Sim.BLADE).length() if running and me.alive and me.drawn else 0.0, delta)

	var ease := 1.0 - exp(-delta * 8.0)
	_views[0].show_head(not _first) # his own head would fill the frame
	var fallen := _gore.head_of(_views[0]) if _first and not me.alive else null
	if fallen: # his eyes go where his head goes
		if not _riding:
			_ride = fallen.global_transform.affine_inverse() * _cam.global_transform
			_riding = true
		for child in fallen.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).visible = false # or he would be looking at the inside of his own skull
		var eyes := fallen.global_transform * _ride
		eyes.origin.y = maxf(eyes.origin.y, 0.08)
		_cam.global_transform = eyes
	elif _first: # from his eyes, looking at the chest of the man he faces
		# His head goes in with a lunge, but later and softer than his feet, and sinks with his knees.
		_lunge = lerpf(_lunge, me.lunged, 1.0 - exp(-delta * 9.0))
		var eye := me.pos - me.facing * (me.lunged - _lunge * 0.8) + Vector3.UP * (1.6 - _lunge * 0.2) + me.facing * 0.1
		_cam.position = _cam.position.lerp(eye, 1.0 - exp(-delta * 30.0))
		_look = _look.lerp(foe.pos + Vector3.UP * 1.25, ease)
	else:
		# Over the shoulder the camera stays where he stood: the lunge is his to make, in frame.
		var stood := me.pos - me.facing * me.lunged
		_cam.position = _cam.position.lerp(stood - me.facing * 2.2 + me.right * 1.25 + Vector3.UP * 1.95, ease)
		var between := stood.lerp(foe.pos, 0.6)
		_look = _look.lerp(Vector3(between.x, 1.25, between.z), ease)
	_shake *= exp(-delta * 9.0)
	if fallen == null:
		_riding = false
		_cam.look_at(_look + Vector3(randf() - 0.5, randf() - 0.5, 0.0) * _shake)
		_gaze = _gaze.lerp(_gaze_to if running else Vector2.ZERO, 1.0 - exp(-delta * (14.0 if _gaze_to != Vector2.ZERO else 5.0)))
		_cam.rotate_y(-_gaze.x)
		_cam.rotate_object_local(Vector3.RIGHT, _gaze.y)
	# Wide from the eyes, so the hands and the blade stay in frame; wider over the shoulder while there are two to watch.
	_cam.fov = lerpf(_cam.fov, 75.0 if _first else (50.0 if _standing() > 1 else 40.0), ease * 0.3)
	_cam.near = 0.05


## A small sword seen from behind: the square is your hands, the dot is the
## blade's point, the ring is where you are aiming it.
func _draw_reticle() -> void:
	var centre := _reticle.size / 2.0
	var radius := centre.x
	# The ring is drawn firm while a cut made now would reach the man he faces: his blade's
	# length from where the hands will be at the end of the step in.
	var foe := _world.fighters[_world.a.target]
	var hands := _world.a.pos + _world.a.facing * (0.45 + Sim.REACH + Sim.LUNGE * (Sim.LAME if _world.a.lame else 1.0))
	var near := foe.alive and Vector2(hands.x - foe.pos.x, hands.z - foe.pos.z).length() < Sim.BLADE - Sim.GRIP + 0.05
	_reticle.draw_arc(centre, radius, 0.0, TAU, 48, Color(IVORY, 0.9 if near else 0.3), 2.5 if near else 1.0, true)
	if not _demo:
		_reticle.draw_arc(centre + Vector2(_aim.x, -_aim.y) * radius, 5.0, 0.0, TAU, 16, IVORY, 1.0, true)
	var f := _world.a
	var at := Vector2(atan2(f.dir.dot(f.right), f.dir.dot(f.facing)) / Sim.YAW, -asin(clampf(f.dir.y, -1.0, 1.0)) / Sim.PITCH)
	var blade := centre + at.clamp(-Vector2.ONE, Vector2.ONE) * radius
	var grip := centre + Vector2(f.hands.x / Sim.HANDS.x, -f.hands.y / Sim.HANDS.y) * radius * 0.5
	_reticle.draw_line(grip, blade, Color(IVORY, 0.6), 1.5, true)
	_reticle.draw_rect(Rect2(grip - Vector2(3.5, 3.5), Vector2(7, 7)), IVORY)
	if _world.contact:
		_reticle.draw_circle(blade, 9.0, Color(1, 1, 1, 0.35))
	_reticle.draw_circle(blade, 5.0, IVORY)


## An arrow at the screen edge for a foe you are not facing and cannot see.
## It fills in while he is winding up or cutting.
func _draw_edges() -> void:
	var size := _edges.size
	for k in range(1, _world.fighters.size()):
		var foe := _world.fighters[k]
		if not foe.alive or k == _world.a.target:
			continue
		var chest := foe.pos + Vector3.UP * 1.3
		var seen := not _cam.is_position_behind(chest) and Rect2(Vector2.ZERO, _stage.size).has_point(_cam.unproject_position(chest))
		if seen:
			continue
		var side := signf((chest - _cam.global_position).dot(_cam.global_basis.x))
		var tip := Vector2(size.x * (0.5 + side * 0.47), size.y * 0.5)
		var arrow := PackedVector2Array([tip, tip + Vector2(-side * 22, -16), tip + Vector2(-side * 22, 16)])
		if _ais[k - 1].state in [DuelAI.WINDUP, DuelAI.CUT]:
			_edges.draw_colored_polygon(arrow, IVORY)
		else:
			arrow.append(tip)
			_edges.draw_polyline(arrow, Color(IVORY, 0.6), 1.5, true)


# --- screenshots of every state, for checking a change without playing ---

func _take_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await _shot(dir, "title", 20)
	_demo = true
	_started = true
	_pose = Sim.Intent.new(Vector2(0, 0.45)) # a tilted blade, levelled by raising the hands
	_pose.hands = Vector2(0, 1)
	await _shot(dir, "hands", 50)
	_pose = Sim.Intent.new(Vector2(0.3, 0.2), true) # the step in: back foot planted, front knee bent
	await _shot(dir, "lunge", 40)
	_first = true
	await _shot(dir, "lunge_first", 30)
	_first = false
	_pose = Sim.Intent.new()
	_pose.move = Vector2(1, 0.3)
	_pose.dash = true
	await _shot(dir, "dash", 5)
	_pose = null
	while _world.a.pos.distance_to(_world.b.pos) > 2.2:
		await get_tree().process_frame
	await _shot(dir, "fight", 20)
	_first = true
	await _shot(dir, "first", 40)
	_gaze_to = Vector2(0.25, -0.9) # looking down at his own hands
	await _shot(dir, "look", 40)
	_gaze_to = Vector2.ZERO
	_first = false
	for i in 40: # let the camera swing back out
		await get_tree().process_frame
	while _world.contact == null:
		await get_tree().process_frame
	await _shot(dir, "bound", 0)
	while _over < 0.5:
		await get_tree().process_frame
	await _shot(dir, "over", 0)
	_reset() # wounds dealt by hand: his right forearm, then a leg
	_pose = Sim.Intent.new()
	var hurt := _world.b
	var wound := Sim.Hit.new()
	wound.by = _world.a
	wound.on = hurt
	wound.part = Sim.Part.ARM
	wound.limb = 1
	wound.fatal = false
	wound.point = Sim.arm_of(hurt, 1)[0].lerp(Sim.arm_of(hurt, 1)[1], 0.7)
	wound.dir = Vector3.BACK
	wound.vel = Vector3(1, -6, 0)
	hurt.arms[1] = false
	_land(wound)
	await _shot(dir, "arm", 30)
	wound.part = Sim.Part.LEG
	wound.limb = 0
	wound.point = Sim.leg_of(hurt, 0)[0].lerp(Sim.leg_of(hurt, 0)[1], 0.7)
	wound.vel = Vector3(6, -1, 0)
	hurt.legs[0] = false
	_land(wound)
	await _shot(dir, "wounds", 60)
	_reset() # a cut made by hand in plain view: a level swing through the chest, then two more slices
	_pose = Sim.Intent.new()
	var foe := _world.b
	foe.alive = false
	var cut := Sim.Hit.new()
	cut.by = _world.a
	cut.on = foe
	cut.point = foe.pos + Vector3.UP * 1.25
	cut.dir = Vector3.BACK
	cut.vel = Vector3(6, 1.5, 0)
	_gore.kill(_views[1], cut)
	_views[1].visible = false
	_blood.forget(_views[1].body)
	_blood.pool(foe.pos)
	await _shot(dir, "spray", 25)
	for height: float in [0.75, 0.4]:
		for chunk: Gore.Chunk in _gore.chunks.duplicate():
			if chunk.cuttable:
				_gore.slice(chunk, Plane(Vector3(0.2, 1, 0).normalized(), foe.pos + Vector3.UP * height), Vector3(5, 0, 0))
	await _shot(dir, "slices", 45)
	await _shot(dir, "blood", 220)
	_story = Encounter.new() # the clearing: the road, his words, his surrender, and mercy
	_reset()
	_pose = Sim.Intent.new()
	_pose.move = Vector2(0, 1)
	await _shot(dir, "road", 60)
	while _story.phase == Encounter.Phase.WALK:
		await get_tree().process_frame
	_pose.move = Vector2.ZERO
	_talk = true
	await _shot(dir, "talk", 40)
	_draw = true
	_world.b.arms[1] = false
	_views[1].lose_arm(1, false)
	await _shot(dir, "yield", 70)
	_draw = true
	await _shot(dir, "spared", 40)
	_story = null
	_pose = null
	_reset() # the player beheaded by hand, seen from his own falling head
	_first = true
	for i in 30:
		await get_tree().process_frame
	var me := _world.a
	me.alive = false
	var end := Sim.Hit.new()
	end.by = _world.b
	end.on = me
	end.point = me.pos + Vector3.UP * 1.5
	end.dir = Vector3.FORWARD
	end.vel = Vector3(6, 0, 0)
	_land(end)
	await _shot(dir, "fallen", 80)
	_first = false
	_pose = null
	_reset()
	_foes = 2
	_reset()
	while _world.a.pos.distance_to(_world.fighters[_world.a.target].pos) > 2.4:
		await get_tree().process_frame
	await _shot(dir, "two", 30)
	_demo = false
	await _shot(dir, "paused", 3)
	get_tree().quit()


func _shot(dir: String, state: String, frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(state + ".png"))
