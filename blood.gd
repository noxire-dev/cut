class_name Blood
extends Node3D
## Blood by the bucket. A wound sprays under pressure, in pulses, for a couple
## of seconds. Every drop that lands leaves a splat on the ground, and a drop
## that meets a body or a piece of one leaves a stain that moves with it.

const MAX_DROPS := 1100
const MAX_STAINS := 220
const MAX_SPLATS := 1200
const GRAVITY := 9.8
const RED := Color(0.72, 0.02, 0.03)

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _age := PackedFloat32Array()
var _wounds: Array[Dictionary] = [] # at, dir, age, rate, on (a body the wound rides, or null)
var _bodies: Array[Dictionary] = [] # node, a, b, r: a capsule in the node's space
var _stains: Array[Decal] = []
var _splat_tex: Texture2D
var _frame := 0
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
	_splat_tex = Psx.splat(3)
	stain.albedo_texture = _splat_tex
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


## Open a wound at `at` that sprays roughly along `dir`. With `on`, both are in
## that node's space and the wound moves with it.
func spurt(at: Vector3, dir: Vector3, on: Node3D = null, rate := 520.0, burst := 90) -> void:
	_wounds.append({at = at, dir = dir.normalized(), age = 0.0, rate = rate, on = on})
	var from := on.global_transform * at if on else at
	var toward := (on.global_basis * dir if on else dir).normalized()
	for i in burst:
		_throw(from, toward, 0.9, _rng.randf_range(3.0, 8.0))


## Let drops stick to a body: a capsule from `a` to `b`, radius `r`, in the node's space.
func land_on(node: Node3D, a: Vector3, b: Vector3, r: float) -> void:
	forget(node)
	_bodies.append({node = node, a = a, b = b, r = r})


func forget(node: Node3D) -> void:
	_bodies = _bodies.filter(func(body: Dictionary) -> bool: return body.node != node)


## Start a pool spreading under a body.
func pool(at: Vector3) -> void:
	_pools.append({index = _stain(Vector3(at.x, 0, at.z), 0.2, 1.0, _rng.randf() * TAU), at = at, size = 0.2, turn = _rng.randf() * TAU})


func clear() -> void:
	_pos.clear()
	_vel.clear()
	_age.clear()
	_wounds.clear()
	_bodies.clear()
	for stain in _stains:
		if is_instance_valid(stain):
			stain.queue_free()
	_stains.clear()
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
	_age.append(0.0)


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


## Leave a stain on a body where a drop struck it. A Decal projects along its
## own -Y, so it is turned to face the way the drop was flying.
func _mark(body: Node3D, at: Vector3, flight: Vector3) -> void:
	var stain := Decal.new()
	var size := _rng.randf_range(0.12, 0.3)
	stain.size = Vector3(size, 0.3, size)
	stain.texture_albedo = _splat_tex
	stain.modulate = RED.darkened(0.15)
	body.add_child(stain)
	var way := flight.normalized() if flight.length() > 0.01 else Vector3.DOWN
	var side := way.cross(Vector3.RIGHT if absf(way.x) < 0.9 else Vector3.UP).normalized()
	stain.global_transform = Transform3D(Basis(side, -way, side.cross(-way)).rotated(way, _rng.randf() * TAU), at)
	_stains.append(stain)
	if _stains.size() > MAX_STAINS:
		var oldest: Decal = _stains.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()


func _process(dt: float) -> void:
	if dt <= 0.0:
		return
	_frame += 1
	_wounds = _wounds.filter(func(w: Dictionary) -> bool: return w.age < 2.4 and (w.on == null or is_instance_valid(w.on)))
	_bodies = _bodies.filter(func(body: Dictionary) -> bool: return is_instance_valid(body.node) and body.node.is_inside_tree())
	var capsules: Array[Array] = [] # this frame's bodies in world space
	for body in _bodies:
		var place: Transform3D = body.node.global_transform
		capsules.append([place * body.a, place * body.b, body.r, body.node])

	for wound in _wounds:
		wound.age += dt
		var pressure: float = exp(-wound.age * 1.3) * (0.55 + 0.45 * sin(wound.age * 16.0)) # a heartbeat
		var from: Vector3 = wound.on.global_transform * wound.at if wound.on else wound.at
		var toward: Vector3 = wound.on.global_basis * wound.dir if wound.on else wound.dir
		for i in int(wound.rate * pressure * dt + _rng.randf()):
			_throw(from, toward, 0.3, (3.0 + 6.0 * pressure) * _rng.randf_range(0.6, 1.0))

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
			_drop(i)
			continue
		_age[i] += dt
		# A third of the drops are tested each frame. A drop is let clear of its own wound first.
		if _age[i] > 0.12 and (i + _frame) % 3 == 0:
			var struck: Node3D = null
			for capsule in capsules:
				if Geometry3D.get_closest_point_to_segment(_pos[i], capsule[0], capsule[1]).distance_to(_pos[i]) < capsule[2]:
					struck = capsule[3]
					break
			if struck:
				_mark(struck, _pos[i], _vel[i])
				_drop(i)
				continue
		var speed := _vel[i].length()
		var basis := Basis(Quaternion(Vector3.UP, _vel[i] / speed)) * Basis.from_scale(Vector3(1.0, 0.6 + speed * 0.14, 1.0))
		_drops.set_instance_transform(i, Transform3D(basis, _pos[i]))
		i += 1
	_drops.visible_instance_count = _pos.size()


func _drop(i: int) -> void:
	var last := _pos.size() - 1
	_pos[i] = _pos[last]
	_vel[i] = _vel[last]
	_age[i] = _age[last]
	_pos.resize(last)
	_vel.resize(last)
	_age.resize(last)
