class_name Blood
extends Node3D
## Blood by the bucket. A wound sprays under pressure, in pulses, for a couple
## of seconds; every drop that lands leaves a splat that stays for the round.

const MAX_DROPS := 700
const MAX_SPLATS := 1200
const GRAVITY := 9.8
const RED := Color(0.72, 0.02, 0.03)

var time_scale := 1.0 ## follows the fight's slow motion
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _wounds: Array[Dictionary] = [] # at, dir, age
var _pools: Array[Dictionary] = [] # index, at, size
var _drops := MultiMesh.new()
var _splats := MultiMesh.new()
var _landed := 0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	var streak := CylinderMesh.new() # a three-sided sliver, laid along the drop's flight
	streak.top_radius = 0.004
	streak.bottom_radius = 0.016
	streak.height = 0.12
	streak.radial_segments = 3
	streak.rings = 1
	var wet := StandardMaterial3D.new()
	wet.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wet.albedo_color = RED
	streak.material = wet
	_field(_drops, streak, MAX_DROPS)

	var blot := PlaneMesh.new()
	blot.size = Vector2.ONE
	var stain := StandardMaterial3D.new()
	stain.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stain.albedo_color = RED.darkened(0.25)
	stain.albedo_texture = Psx.splat(3)
	stain.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	stain.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	blot.material = stain
	_field(_splats, blot, MAX_SPLATS)


func _field(multi: MultiMesh, mesh: Mesh, count: int) -> void:
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = count
	multi.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.custom_aabb = AABB(Vector3(-200, -1, -200), Vector3(400, 30, 400)) # never culled
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


## Open a wound at `at` that sprays roughly along `dir`.
func spurt(at: Vector3, dir: Vector3) -> void:
	_wounds.append({at = at, dir = dir.normalized(), age = 0.0})
	for i in 90:
		_throw(at, dir.normalized(), 0.9, _rng.randf_range(3.0, 8.0))


## Start a pool spreading under a body.
func pool(at: Vector3) -> void:
	_pools.append({index = _stain(Vector3(at.x, 0, at.z), 0.2, 1.0, _rng.randf() * TAU), at = at, size = 0.2, turn = _rng.randf() * TAU})


func clear() -> void:
	_pos.clear()
	_vel.clear()
	_wounds.clear()
	_pools.clear()
	_landed = 0
	_drops.visible_instance_count = 0
	_splats.visible_instance_count = 0


func _throw(at: Vector3, dir: Vector3, scatter: float, speed: float) -> void:
	if _pos.size() >= MAX_DROPS:
		return
	var wild := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * scatter
	_pos.append(at)
	_vel.append((dir + wild).normalized() * speed)


## Put a splat on the ground and return its slot. Old ones are reused once the field is full.
func _stain(at: Vector3, size: float, stretch: float, turn: float) -> int:
	var index := _landed % MAX_SPLATS
	_landed += 1
	_splats.visible_instance_count = mini(_landed, MAX_SPLATS)
	_place(index, at, size, stretch, turn)
	return index


func _place(index: int, at: Vector3, size: float, stretch: float, turn: float) -> void:
	var basis := Basis(Vector3.UP, turn) * Basis.from_scale(Vector3(size, 1.0, size * stretch))
	_splats.set_instance_transform(index, Transform3D(basis, Vector3(at.x, 0.02 + (index % 60) * 0.0005, at.z)))


func _process(delta: float) -> void:
	var dt := delta * time_scale
	if dt <= 0.0:
		return

	for wound in _wounds:
		wound.age += dt
		var pressure: float = exp(-wound.age * 1.3) * (0.55 + 0.45 * sin(wound.age * 16.0)) # a heartbeat
		for i in int(520.0 * pressure * dt + _rng.randf()):
			_throw(wound.at, wound.dir, 0.3, (3.0 + 6.0 * pressure) * _rng.randf_range(0.6, 1.0))
		wound.at.y = move_toward(wound.at.y, 0.25, dt * 1.2) # the body is going down
	_wounds = _wounds.filter(func(w): return w.age < 2.4)

	for puddle in _pools:
		if puddle.size < 1.7:
			puddle.size += dt * 0.45
			_place(puddle.index, puddle.at, puddle.size, 1.0, puddle.turn)

	var i := 0
	while i < _pos.size():
		_vel[i] += Vector3.DOWN * GRAVITY * dt
		_pos[i] += _vel[i] * dt
		if _pos[i].y <= 0.0:
			var along := Vector2(_vel[i].x, _vel[i].z)
			_stain(_pos[i], _rng.randf_range(0.08, 0.4), 1.0 + minf(along.length() * 0.3, 1.8), atan2(along.x, along.y))
			_pos[i] = _pos[_pos.size() - 1]
			_vel[i] = _vel[_vel.size() - 1]
			_pos.resize(_pos.size() - 1)
			_vel.resize(_vel.size() - 1)
			continue
		var speed := _vel[i].length()
		var basis := Basis(Quaternion(Vector3.UP, _vel[i] / speed)) * Basis.from_scale(Vector3(1.0, 0.6 + speed * 0.14, 1.0))
		_drops.set_instance_transform(i, Transform3D(basis, _pos[i]))
		i += 1
	_drops.visible_instance_count = _pos.size()
