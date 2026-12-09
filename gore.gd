class_name Gore
extends Node3D
## What a blade leaves behind. A felled man becomes a physics body made of his
## own meshes, cut along the plane the blade travelled in: the plane holds the
## blade's direction and its velocity, so a level swing takes the top off and a
## downward one splits him lengthwise. Every piece can be cut again.

const MAX_CHUNKS := 48
const FLESH: Shader = preload("res://psx_flesh.gdshader")


## A convex run of triangles with one material, in its chunk's space.
class Part:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var material: Material
	var cap := false ## a cut face: flat, so it is never capped itself
	var box := AABB()

	func measure() -> void:
		box = AABB(v[0], Vector3.ZERO)
		for p in v:
			box = box.expand(p)


class Chunk extends RigidBody3D:
	var parts: Array[Part] = []
	var bounds := AABB()
	var cool := 0.2 ## seconds before it can be cut again, so one swing is one cut
	var cuttable := true

	func _init() -> void:
		# ponytail: pieces meet the ground, not each other. Halves are born touching, and
		# hulls that overlap throw each other across the field. Stack them when piles matter.
		collision_layer = 2
		collision_mask = 1
		angular_damp = 1.5


var chunks: Array[Chunk] = []
var _blood: Blood
var _flesh: ShaderMaterial
var _rng := RandomNumberGenerator.new()


func _init(blood: Blood) -> void:
	_blood = blood
	_flesh = Psx.mat(Color.WHITE, Psx.flesh(), Vector2.ONE, 0.0, FLESH)


func clear() -> void:
	for chunk in chunks:
		chunk.queue_free()
	chunks.clear()


func _physics_process(delta: float) -> void:
	for chunk in chunks:
		chunk.cool -= delta


## Turn a fighter who has just been hit into pieces. A swing cuts him in two
## along its plane; a thrust leaves him whole, to fall over bleeding.
func kill(view: FighterView, hit: Sim.Hit) -> void:
	var stains := view.stains()
	var sword := _gather(view.sword_pieces())
	sword.cuttable = false
	# Velocities are set outright: a new body's mass has not reached the physics server yet,
	# so an impulse sized for it would throw it across the field.
	sword.linear_velocity = Vector3.UP * 1.5 + hit.vel.normalized()
	sword.angular_velocity = _wild() * 4.0

	var body := _gather(view.pieces())
	var made: Array[Chunk] = [body]
	var across := hit.dir.cross(hit.vel)
	if across.length() > hit.vel.length() * 0.35: # the edge was moving sideways: a cut
		made = slice(body, Plane(across.normalized(), hit.point), hit.vel)
	if made.size() == 1: # run through, or the cut found nothing to part
		_blood.spurt(body.to_local(hit.point), body.global_basis.inverse() * (Vector3.UP - hit.dir), body)
		body.linear_velocity = hit.dir * 0.8
		body.angular_velocity = Vector3.UP.cross(hit.dir) * 2.0 # over backwards, off the point
	_rehome(stains, made)


## Cut anything lying or flying in the path of a living fighter's blade.
func sweep(f: Sim.Fighter) -> void:
	var from := f.hilt + f.dir * (Sim.BLADE * 0.2)
	for chunk: Chunk in chunks.duplicate():
		if not chunk.cuttable or chunk.cool > 0.0:
			continue
		var inv := chunk.global_transform.affine_inverse()
		var a := inv * from
		var b := inv * f.tip
		if chunk.bounds.intersects_segment(a, b) == null:
			continue
		for part in chunk.parts:
			var at: Variant = part.box.intersects_segment(a, b)
			if at == null:
				continue
			var point: Vector3 = chunk.global_transform * (at as Vector3)
			var along := (point - f.hilt).dot(f.dir)
			var speed := f.hilt_vel + f.vel * along - chunk.linear_velocity
			var across := f.dir.cross(speed)
			if speed.length() > Sim.CUT_SPEED and across.length() > speed.length() * 0.35:
				slice(chunk, Plane(across.normalized(), point), speed)
			break


## Cut a chunk along a plane given in world space. Returns the chunks that
## exist afterwards: the same one if the plane missed it or the field is full.
func slice(chunk: Chunk, plane: Plane, swing: Vector3) -> Array[Chunk]:
	var local: Plane = chunk.global_transform.affine_inverse() * plane
	var sides: Array[Array] = [[], []] # in front of the plane, behind it
	for part in chunk.parts:
		var halves := _split(part, local)
		for side in 2:
			if halves[side]:
				sides[side].append(halves[side])
		if halves[0] and halves[1] and not part.cap:
			for side in 2: # the front piece's wound faces back along the normal
				var face := _cap(halves[2], -local.normal if side == 0 else local.normal)
				if face:
					sides[side].append(face)
	if sides[0].is_empty() or sides[1].is_empty():
		return [chunk]

	# Pieces that no longer touch fall apart: a severed forearm is its own chunk.
	var groups: Array[Array] = []
	for side in 2:
		for island in _islands(sides[side]):
			groups.append(island)
	if chunks.size() - 1 + groups.size() > MAX_CHUNKS:
		return [chunk]

	var made: Array[Chunk] = []
	for island in groups:
		var piece := Chunk.new()
		piece.parts.assign(island)
		add_child(piece)
		piece.global_transform = chunk.global_transform
		_finish(piece)
		var side := signf(plane.distance_to(piece.global_transform * piece.bounds.get_center()))
		var along := swing.normalized() * clampf(8.0 / piece.mass, 0.2, 1.0) # the blade drags light pieces with it
		piece.linear_velocity = chunk.linear_velocity + plane.normal * side * 1.1 + along * 1.8
		piece.angular_velocity = chunk.angular_velocity + Vector3.UP.cross(along) * 2.0 + _wild() * 1.5
		for part in island:
			if part.cap: # every fresh wound bleeds, from the piece it is on
				_blood.spurt(part.box.get_center(), part.n[0], piece, 170.0, 25)
				break
		made.append(piece)

	var stains: Array = []
	for child in chunk.get_children():
		if child is Decal:
			stains.append(child)
	_rehome(stains, made)
	chunks.erase(chunk)
	_blood.forget(chunk)
	chunk.queue_free()
	return made


func _wild() -> Vector3:
	return Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))


## Build one chunk out of live meshes, wherever they are right now.
func _gather(nodes: Array) -> Chunk:
	var chunk := Chunk.new()
	add_child(chunk)
	var middle := Vector3.ZERO
	for node: MeshInstance3D in nodes:
		middle += node.global_position / nodes.size()
	chunk.global_position = middle
	var inv := chunk.global_transform.affine_inverse()
	for node: MeshInstance3D in nodes:
		var arrays := node.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var to_chunk := inv * node.global_transform
		var turn := to_chunk.basis.inverse().transposed()
		var part := Part.new()
		part.material = node.material_override
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			part.v.append(to_chunk * verts[i])
			part.n.append((turn * normals[i]).normalized())
			part.uv.append(uvs[i])
		chunk.parts.append(part)
	_finish(chunk)
	return chunk


## Give a chunk its mesh, its collision hull and its weight, and let blood land on it.
func _finish(chunk: Chunk) -> void:
	var by_material := {}
	for part in chunk.parts:
		part.measure()
		by_material.get_or_add(part.material, []).append(part)
	chunk.bounds = chunk.parts[0].box
	var mesh := ArrayMesh.new()
	var cloud := PackedVector3Array()
	for material: Material in by_material:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var uv := PackedVector2Array()
		for part: Part in by_material[material]:
			chunk.bounds = chunk.bounds.merge(part.box)
			v.append_array(part.v)
			n.append_array(part.n)
			uv.append_array(part.uv)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_TEX_UV] = uv
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
		cloud.append_array(v)
	var view := MeshInstance3D.new()
	view.mesh = mesh
	chunk.add_child(view)

	var points := PackedVector3Array()
	for i in range(0, cloud.size(), maxi(1, cloud.size() / 90)):
		points.append(cloud[i])
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var shape := CollisionShape3D.new()
	shape.shape = hull
	chunk.add_child(shape)
	chunk.mass = maxf(0.4, chunk.bounds.get_volume() * 150.0)
	chunks.append(chunk)
	_blood.land_on(chunk, chunk.bounds.get_center(), chunk.bounds.get_center(), chunk.bounds.get_longest_axis_size() * 0.35)


## Clip a part by a plane. Returns [front half, back half, the points where it was cut];
## a half is null when the part lies wholly on the other side.
func _split(part: Part, plane: Plane) -> Array:
	var halves: Array[Part] = [Part.new(), Part.new()]
	for half in halves:
		half.material = part.material
		half.cap = part.cap
	var ring := PackedVector3Array()
	for t in range(0, part.v.size(), 3):
		var d: Array[float] = [plane.distance_to(part.v[t]), plane.distance_to(part.v[t + 1]), plane.distance_to(part.v[t + 2])]
		var poly: Array[Array] = [[], []] # per side, [position, normal, uv] in winding order
		for i in 3:
			var here := t + i
			var next := t + (i + 1) % 3
			var d_here := d[i]
			var d_next := d[(i + 1) % 3]
			poly[0 if d_here >= 0.0 else 1].append([part.v[here], part.n[here], part.uv[here]])
			if (d_here >= 0.0) != (d_next >= 0.0):
				var k := d_here / (d_here - d_next)
				var cut := [part.v[here].lerp(part.v[next], k), part.n[here].lerp(part.n[next], k), part.uv[here].lerp(part.uv[next], k)]
				poly[0].append(cut)
				poly[1].append(cut)
				ring.append(cut[0])
		for side in 2:
			for i in range(1, poly[side].size() - 1): # a fan keeps the winding
				for corner: Array in [poly[side][0], poly[side][i], poly[side][i + 1]]:
					halves[side].v.append(corner[0])
					halves[side].n.append(corner[1])
					halves[side].uv.append(corner[2])
	for side in 2:
		if halves[side].v.is_empty():
			halves[side] = null
		else:
			halves[side].measure()
	return [halves[0], halves[1], ring]


## The cut face of a convex part: its cut points, ordered round their middle.
func _cap(ring: PackedVector3Array, normal: Vector3) -> Part:
	if ring.size() < 3:
		return null
	var centre := Vector3.ZERO
	for p in ring:
		centre += p / ring.size()
	var u := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
	var w := normal.cross(u)
	var around: Array[Array] = []
	var reach := 0.001
	for p in ring:
		var q := p - centre
		around.append([atan2(q.dot(w), q.dot(u)), p])
		reach = maxf(reach, q.length())
	around.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var face := Part.new()
	face.material = _flesh
	face.cap = true
	for i in around.size():
		for p: Vector3 in [centre, around[i][1], around[(i + 1) % around.size()][1]]:
			face.v.append(p)
			face.n.append(normal)
			face.uv.append(Vector2((p - centre).dot(u), (p - centre).dot(w)) / (reach * 2.0) + Vector2(0.5, 0.5))
	face.measure()
	return face


## Group parts that touch. Anything too small to see is dropped.
func _islands(parts: Array) -> Array[Array]:
	var group: Array[int] = []
	for i in parts.size():
		group.append(i)
	var changed := true
	while changed: # few parts, so the plain version is enough
		changed = false
		for i in parts.size():
			for j in range(i + 1, parts.size()):
				if group[i] != group[j] and (parts[i] as Part).box.grow(0.015).intersects((parts[j] as Part).box):
					var low := mini(group[i], group[j])
					group[i] = low
					group[j] = low
					changed = true
	var by_group := {}
	for i in parts.size():
		by_group.get_or_add(group[i], []).append(parts[i])
	var islands: Array[Array] = []
	for key: int in by_group:
		var size := (by_group[key][0] as Part).box
		for part: Part in by_group[key]:
			size = size.merge(part.box)
		if size.get_longest_axis_size() > 0.04:
			islands.append(by_group[key])
	return islands


## Move blood stains onto whichever new chunk they are nearest.
func _rehome(stains: Array, onto: Array[Chunk]) -> void:
	for stain: Decal in stains:
		var best := onto[0]
		for chunk in onto:
			var here := chunk.global_transform * chunk.bounds.get_center()
			if here.distance_to(stain.global_position) < (best.global_transform * best.bounds.get_center()).distance_to(stain.global_position):
				best = chunk
		stain.reparent(best)
