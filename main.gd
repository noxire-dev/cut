extends Node3D
## View, input and sound around the sim. Nothing here decides who gets cut.
##
## User args (after `--`): --demo plays AI against AI; --shots=<dir> saves a
## screenshot of each state there and quits.

const IVORY := Color(0.91, 0.89, 0.85)
const HELP := """MOUSE     the tip of your sword
LEFT BUTTON     extend the arms, so a cut or thrust reaches
RIGHT BUTTON     brace: win the push, too slow to cut
SHIFT + MOUSE     move your hands. The tip stays, the blade turns about it
SPACE   hands back to centre
W A S D   step          R   new round          ESC   pause

A blade in the way stops a blade.
Meet his near your hands and you move him.
Raise the hilt to level a tilted blade, then slide along his or come in under it.

click to draw"""

@onready var _cam: Camera3D = $Camera
@onready var _flash: ColorRect = $HUD/Flash
@onready var _score_label: Label = $HUD/Top/Score
@onready var _hint: Label = $HUD/Bottom/Hint
@onready var _reticle: Control = $HUD/Aim
@onready var _card: ColorRect = $HUD/Card
@onready var _kanji: Label = $HUD/Card/Box/Kanji
@onready var _line: Label = $HUD/Card/Box/Line
@onready var _help: Label = $HUD/Card/Box/Help

var _world := Sim.new()
var _foe := DuelAI.new()
var _stand := DuelAI.new() ## plays the player's side in --demo
var _views: Array[FighterView] = []
var _sfx := Sfx.new()
var _spark := MeshInstance3D.new()
var _demo := false
var _started := false
var _aim := Vector2(0.0, 0.1)
var _hands := Vector2.ZERO ## -1..1, moved with Shift held
var _arm := 0.0 ## last tick's lever arm, to hear the contact slide
var _slide := 0.0 ## m/s the contact is travelling along the player's blade
var _over := 0.0 ## seconds since the round ended, 0 while fighting
var _score := Vector2i.ZERO ## x you, y him
var _shake := 0.0
var _was_bound := false
var _look := Vector3(0, 1.25, 0)
var _pose: Sim.Intent = null ## --shots only: holds the player in a fixed stance


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_demo = "--demo" in args
	_started = _demo
	add_child(_sfx)
	for color: Color in [Color(0.08, 0.08, 0.08), Color(0.87, 0.87, 0.87)]:
		var view := FighterView.new(color)
		add_child(view)
		_views.append(view)

	var dot := SphereMesh.new()
	dot.radius = 0.03
	dot.height = 0.06
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark.mesh = dot
	_spark.material_override = glow
	add_child(_spark)

	_plant_trunks()
	_reticle.draw.connect(_draw_reticle)
	for arg in args:
		if arg.begins_with("--shots="):
			_take_shots(arg.trim_prefix("--shots="))


## Bare trunks, so stepping around him reads against something.
func _plant_trunks() -> void:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.12
	trunk.bottom_radius = 0.2
	trunk.height = 9.0
	trunk.radial_segments = 6
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.16, 0.16, 0.16)
	trunk.material = bark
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
	add_child(node)


func _running() -> bool:
	return _demo or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	var held := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseButton and event.pressed and not held and not _demo:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_started = true
	elif event is InputEventMouseMotion and held:
		var moved: Vector2 = event.screen_relative
		var step := Vector2(moved.x, -moved.y) / 360.0
		if Input.is_physical_key_pressed(KEY_SHIFT):
			_hands = (_hands + step).clamp(-Vector2.ONE, Vector2.ONE)
		else:
			_aim = (_aim + step).clamp(-Vector2.ONE, Vector2.ONE)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			_reset()
		elif event.physical_keycode == KEY_SPACE:
			_hands = Vector2.ZERO
		elif event.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _player() -> Sim.Intent:
	var intent := Sim.Intent.new(_aim, Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	intent.brace = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	intent.hands = _hands
	intent.move = Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	return intent


func _reset() -> void:
	_world = Sim.new()
	_foe = DuelAI.new()
	_stand = DuelAI.new()
	_aim = Vector2(0.0, 0.1)
	_hands = Vector2.ZERO
	_over = 0.0
	for view in _views:
		view.clear()


## The sim ticks here, once per physics frame (120 Hz, set in project.godot).
func _physics_process(delta: float) -> void:
	if not _running():
		return
	if _over > 0.0:
		_over += delta
		if _over > 2.6:
			_reset()
			return
	var a := _world.a
	var b := _world.b
	var mine := _pose if _pose else (_stand.think(_world, a, b, Sim.TICK) if _demo else _player())
	var slow := _over > 0.0 and _over < 0.9 # the cut lands in slow motion
	_world.step(mine, _foe.think(_world, b, a, Sim.TICK), Sim.TICK * (0.25 if slow else 1.0))

	if _world.contact and not _was_bound:
		_sfx.ring(clampf(_world.contact.force / 2500.0, 0.05, 0.5))
		_shake = maxf(_shake, clampf(_world.contact.force / 40000.0, 0.0, 0.06))
	_slide = absf(_world.contact.arm_a - _arm) / delta if _world.contact and _was_bound else 0.0
	_arm = _world.contact.arm_a if _world.contact else 0.0
	_was_bound = _world.contact != null

	if not _world.hits.is_empty() and _over == 0.0:
		_over = 0.0001
		_score += Vector2i(0 if b.alive else 1, 0 if a.alive else 1)
		_sfx.thud()
		_shake = 0.12
		_flash.color.a = 0.4
		if not a.alive and not b.alive:
			_show_card("相打ち", "BOTH FELL", "", true)
		elif not b.alive:
			_show_card("勝", "YOU CUT HIM DOWN", "", true)
		else:
			_show_card("敗", "YOU WERE CUT DOWN", "", true)


func _show_card(kanji: String, line: String, help := "", banner := false) -> void:
	_card.visible = true
	_card.color.a = 0.0 if banner else 0.72
	_kanji.text = kanji
	_line.text = line
	_help.text = help
	_help.visible = help != ""


func _process(delta: float) -> void:
	var running := _running()
	var a := _world.a
	var b := _world.b
	var contact := _world.contact

	if _over == 0.0:
		if not _started:
			_show_card("斬", "CUT", HELP)
		elif not running:
			_show_card("間", "PAUSED", "click to return")
		else:
			_card.visible = false
	_reticle.visible = running
	_reticle.queue_redraw()
	_score_label.text = "YOU    %d  —  %d    RONIN" % [_score.x, _score.y]
	_hint.text = "DEMO  ·  AI AGAINST AI" if _demo else ("BOUND" if contact else "")
	_flash.color.a = move_toward(_flash.color.a, 0.0, delta / 1.5)

	_views[0].show_fighter(a, delta)
	_views[1].show_fighter(b, delta)
	_spark.visible = contact != null
	if contact:
		_spark.position = contact.point
		_spark.scale = Vector3.ONE * (0.6 + sqrt(contact.force) / 25.0)
	_sfx.bind(contact.force if contact and running else 0.0, _slide, delta)

	var ease := 1.0 - exp(-delta * 8.0)
	_cam.position = _cam.position.lerp(a.pos - a.facing * 2.2 + a.right * 1.25 + Vector3.UP * 1.95, ease)
	var between := a.pos.lerp(b.pos, 0.6)
	_look = _look.lerp(Vector3(between.x, 1.25, between.z), ease)
	_shake *= exp(-delta * 9.0)
	_cam.look_at(_look + Vector3(randf() - 0.5, randf() - 0.5, 0.0) * _shake)


## A small sword seen from behind: the square is your hands, the dot is the
## blade's point, the ring is where you are aiming it.
func _draw_reticle() -> void:
	var centre := _reticle.size / 2.0
	var radius := centre.x
	_reticle.draw_arc(centre, radius, 0.0, TAU, 48, Color(IVORY, 0.35), 1.0, true)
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


# --- screenshots of every state, for checking a change without playing ---

func _take_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await _shot(dir, "title", 20)
	_demo = true
	_started = true
	_pose = Sim.Intent.new(Vector2(0, 0.45)) # a tilted blade, levelled by raising the hands
	_pose.hands = Vector2(0, 1)
	await _shot(dir, "hands", 50)
	_pose = null
	while _world.a.pos.distance_to(_world.b.pos) > 2.2:
		await get_tree().process_frame
	await _shot(dir, "fight", 20)
	while _world.contact == null:
		await get_tree().process_frame
	await _shot(dir, "bound", 0)
	while _over < 0.5:
		await get_tree().process_frame
	await _shot(dir, "over", 0)
	_demo = false
	_over = 0.0
	await _shot(dir, "paused", 3)
	get_tree().quit()


func _shot(dir: String, state: String, frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(state + ".png"))
