class_name Gore
extends Node3D
## What a blade leaves behind. A felled man becomes a ragdoll: his own meshes
## turned into rigid bodies, one per bone, joined where the bones meet. A cut
## divides every body it passes through along the plane the blade travelled in
## (the plane holds the blade's direction and its velocity), and a joint stays
## with the half its anchor is on, so whatever is cut off comes away and falls.
## Every piece can be cut again.

const MAX_CHUNKS := 96
const DENSITY := 500.0 ## kg per cubic metre of a part's box: a man comes out near 60 kg
const FLESH: Shader = preload("res://psx_flesh.gdshader")


class Tris:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()

	func add(tris: Tris) -> void:
		v.append_array(tris.v)
		n.append_array(tris.n)
		uv.append_array(tris.uv)


## A convex solid in its chunk's space: its outside, and the cut faces it has been given.
class Part:
	var skin := Tris.new()
	var meat := Tris.new()
	var material: Material
	var box := AABB()

	func measure() -> void:
		var all := skin.v + meat.v
		box = AABB(all[0], Vector3.ZERO)
		for p in all:
			box = box.expand(p)


## Parts that move as one.
class Chunk extends RigidBody3D:
	var bone := "" ## which bone of the man it came from
	var of: FighterView ## the man it came from
	var parts: Array[Part] = []
	var bounds := AABB()
	var cool := 0.2 ## seconds before it can be cut again, so one swing is one cut
	var cuttable := true


## Two chunks joined at a point, given in the space of each.
class Link:
	var a: Chunk
	var b: Chunk
	var at_a: Vector3
	var at_b: Vector3
	var swing: float
	var joint: Joint3D


var chunks: Array[Chunk] = []
var links: Array[Link] = []
var _blood: Blood
var _flesh: ShaderMaterial
var _rng := RandomNumberGenerator.new()


func _init(blood: Blood) -> void:
	_blood = blood
	_flesh = Psx.mat(Color.WHITE, Psx.flesh(), Vector2.ONE, 0.0, FLESH)


func clear() -> void:
	for chunk in chunks.duplicate():
		_remove(chunk)


func _physics_process(delta: float) -> void:
	for chunk: Chunk in chunks.duplicate():
		chunk.cool -= delta
		if not chunk.global_transform.is_finite() or chunk.global_position.y < -5.0:
			_remove(chunk) # physics lost it; better gone than poisoning the frame


## The biggest piece left of a fallen man's head, or null: where his eyes are now.
func head_of(view: FighterView) -> Chunk:
	var best: Chunk = null
	for chunk in chunks:
		if chunk.of == view and chunk.bone == "head" and (best == null or chunk.bounds.get_volume() > best.bounds.get_volume()):
			best = chunk
	return best


## How many joints hold this chunk to others.
func joined(chunk: Chunk) -> int:
	return links.filter(func(link: Link) -> bool: return link.a == chunk or link.b == chunk).size()


## A wound on a man still standing: it bleeds from his body as he moves.
func bleed(view: FighterView, hit: Sim.Hit) -> void:
	_blood.spurt(view.body.to_local(hit.point), view.body.global_basis.inverse() * (Vector3.UP * 0.6 + hit.vel.normalized()), view.body, 260.0, 60)


## Take the named bones off a man still standing (an arm or a leg, cut by `hit`), slice
## them along the cut and let them fall. The view is told to stop drawing them by the caller.
func sever(view: FighterView, hit: Sim.Hit, names: Array[String]) -> void:
	var across := hit.dir.cross(hit.vel)
	for chunk: Chunk in _take(view, names, hit.vel.normalized() * 1.2 + Vector3.UP).values():
		if across.length() > hit.vel.length() * 0.35:
			slice(chunk, Plane(across.normalized(), hit.point), hit.vel)
	bleed(view, hit)


## Turn the named bones of a view into chunks, joined where its joints say, all moving at `push`.
func _take(view: FighterView, names: Array, push: Vector3) -> Dictionary:
	var bones := {}
	var named: Dictionary = view.bones()
	for bone: String in names:
		var chunk := _gather(named[bone], bone)
		chunk.of = view
		chunk.linear_velocity = push
		bones[bone] = chunk
	for joint: Array in view.joints():
		if not (bones.has(joint[0]) and bones.has(joint[1])):
			continue
		var link := Link.new()
		link.a = bones[joint[0]]
		link.b = bones[joint[1]]
		link.at_a = link.a.to_local(joint[2])
		link.at_b = link.b.to_local(joint[2])
		link.swing = joint[3]
		links.append(link)
		_bind(link)
	return bones


## His sword leaves his hands and falls. Does nothing if it already has.
func disarm(view: FighterView, push := Vector3.UP * 0.5) -> void:
	if view.dropped:
		return
	var sword := _gather(view.sword_pieces(), "sword")
	sword.cuttable = false
	sword.collision_mask = 1 # it starts inside his hands, so it only meets the ground
	# Velocities are set outright: a new body's mass has not reached the physics server yet,
	# so an impulse sized for it would throw it across the field.
	sword.linear_velocity = push
	sword.angular_velocity = _wild() * 4.0
	view.drop_sword()


## Turn a fighter who has just been felled into a ragdoll. A swing cuts through
## him along its plane; a thrust leaves him whole, to crumple bleeding. With
## `open` false he only falls: the wound that finished him was dealt with already.
func kill(view: FighterView, hit: Sim.Hit, open := true) -> void:
	var stains := view.stains()
	disarm(view, Vector3.UP * 1.5 + hit.vel.normalized())

	var across := hit.dir.cross(hit.vel)
	var cut := open and across.length() > hit.vel.length() * 0.35 # the edge was moving sideways
	var knock := (hit.vel if cut else hit.dir) * Vector3(1, 0, 1)
	knock = knock.normalized() if knock.length() > 0.01 else Vector3.ZERO

	var bones := _take(view, view.bones().keys(), knock * 0.5)

	var made: Array[Chunk] = []
	var wounded := false
	for bone: String in bones:
		var pieces: Array[Chunk] = [bones[bone]]
		if cut:
			pieces = slice(bones[bone], Plane(across.normalized(), hit.point), hit.vel)
		wounded = wounded or pieces.size() > 1
		made.append_array(pieces)
	if open and not wounded: # run through, or the cut found nothing to part
		var struck := _nearest(made, hit.point)
		_blood.spurt(struck.to_local(hit.point), struck.global_basis.inverse() * (Vector3.UP - hit.dir), struck)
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
	var wounds: Array = [null, null] # where each side was opened, if it was
	for part in chunk.parts:
		var halves := _split(part, local)
		for side in 2:
			if halves[side]:
				sides[side].append(halves[side])
				if halves[0] and halves[1]:
					wounds[side] = halves[2]
	if sides[0].is_empty() or sides[1].is_empty() or chunks.size() >= MAX_CHUNKS:
		return [chunk]

	var made: Array[Chunk] = []
	for side in 2:
		var piece := Chunk.new()
		piece.bone = chunk.bone
		piece.of = chunk.of
		piece.parts.assign(sides[side])
		add_child(piece)
		piece.global_transform = chunk.global_transform
		_finish(piece)
		var away := plane.normal * (1.0 if side == 0 else -1.0)
		var drag := swing.normalized() * clampf(4.0 / piece.mass, 0.1, 1.0) # the blade takes light pieces with it
		piece.linear_velocity = chunk.linear_velocity + away * 0.5 + drag * 1.5
		piece.angular_velocity = chunk.angular_velocity + _wild() * clampf(2.0 / piece.mass, 0.2, 2.0)
		if wounds[side] != null: # every fresh wound bleeds, from the piece it is on
			_blood.spurt(wounds[side], -local.normal if side == 0 else local.normal, piece, 170.0, 25)
		made.append(piece)

	# A joint stays with the half its anchor is on.
	for link in links:
		if link.a == chunk:
			link.a = made[0] if local.distance_to(link.at_a) >= 0.0 else made[1]
			_bind(link)
		elif link.b == chunk:
			link.b = made[0] if local.distance_to(link.at_b) >= 0.0 else made[1]
			_bind(link)
	_rehome(chunk.get_children().filter(func(node: Node) -> bool: return node is Decal), made)
	_remove(chunk)
	return made


func _wild() -> Vector3:
	return Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))


func _nearest(among: Array[Chunk], to: Vector3) -> Chunk:
	var best := among[0]
	for chunk in among:
		if (chunk.global_transform * chunk.bounds.get_center()).distance_to(to) < (best.global_transform * best.bounds.get_center()).distance_to(to):
			best = chunk
	return best


func _remove(chunk: Chunk) -> void:
	for link: Link in links.duplicate():
		if link.a == chunk or link.b == chunk:
			if link.joint:
				link.joint.queue_free()
			links.erase(link)
	chunks.erase(chunk)
	_blood.forget(chunk)
	chunk.queue_free()


## (Re)make the joint for a link, where its anchor is now.
func _bind(link: Link) -> void:
	if link.joint:
		link.joint.queue_free()
	var joint := ConeTwistJoint3D.new()
	joint.swing_span = link.swing
	joint.twist_span = link.swing * 0.5
	add_child(joint)
	joint.global_position = link.a.global_transform * link.at_a
	joint.node_a = joint.get_path_to(link.a)
	joint.node_b = joint.get_path_to(link.b)
	link.joint = joint


## Build one chunk out of live meshes, wherever they are right now.
func _gather(nodes: Array, bone: String) -> Chunk:
	var chunk := Chunk.new()
	chunk.bone = bone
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
			part.skin.v.append(to_chunk * verts[i])
			part.skin.n.append((turn * normals[i]).normalized())
			part.skin.uv.append(uvs[i])
		chunk.parts.append(part)
	_finish(chunk)
	return chunk


## Give a chunk its mesh, a collision hull per part and its weight, and let blood land on it.
func _finish(chunk: Chunk) -> void:
	chunk.collision_layer = 2
	chunk.collision_mask = 3 # the ground, and each other
	chunk.angular_damp = 0.6
	var skins := {} # material -> Tris
	var meat := Tris.new()
	var volume := 0.0
	for part in chunk.parts:
		part.measure()
		chunk.bounds = part.box if part == chunk.parts[0] else chunk.bounds.merge(part.box)
		(skins.get_or_add(part.material, Tris.new()) as Tris).add(part.skin)
		meat.add(part.meat)
		volume += part.box.get_volume()
		if part.box.get_shortest_axis_size() < 0.008:
			continue # too thin to make a hull of; it rides on the others
		var seen := {}
		for p in part.skin.v + part.meat.v:
			seen[p.snapped(Vector3.ONE * 0.004)] = true
		var hull := ConvexPolygonShape3D.new()
		hull.points = PackedVector3Array(seen.keys().slice(0, 48))
		var shape := CollisionShape3D.new()
		shape.shape = hull
		chunk.add_child(shape)
	if chunk.get_child_count() == 0: # a sliver: something has to hit the ground
		var shape := CollisionShape3D.new()
		shape.shape = SphereShape3D.new()
		(shape.shape as SphereShape3D).radius = 0.02
		shape.position = chunk.bounds.get_center()
		chunk.add_child(shape)
	chunk.mass = maxf(0.15, volume * DENSITY)

	var mesh := ArrayMesh.new()
	if not meat.v.is_empty():
		skins[_flesh] = meat
	for material: Material in skins:
		var tris: Tris = skins[material]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = tris.v
		arrays[Mesh.ARRAY_NORMAL] = tris.n
		arrays[Mesh.ARRAY_TEX_UV] = tris.uv
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	var view := MeshInstance3D.new()
	view.mesh = mesh
	chunk.add_child(view)
	chunks.append(chunk)

	# Blood sticks to a capsule laid along the chunk's longest side.
	var axis := chunk.bounds.get_longest_axis()
	var radius := maxf(0.07, (chunk.bounds.size - axis * chunk.bounds.size.dot(axis)).length() * 0.4)
	var half := axis * maxf(chunk.bounds.get_longest_axis_size() / 2.0 - radius, 0.0)
	_blood.land_on(chunk, chunk.bounds.get_center() - half, chunk.bounds.get_center() + half, radius)


## Divide a part by a plane. Returns [front half, back half, the middle of the cut];
## a half is null when the part lies wholly on the other side.
func _split(part: Part, plane: Plane) -> Array:
	var halves: Array[Part] = [Part.new(), Part.new()]
	var ring := PackedVector3Array()
	for half in halves:
		half.material = part.material
	_clip(part.skin, plane, halves[0].skin, halves[1].skin, ring)
	_clip(part.meat, plane, halves[0].meat, halves[1].meat, ring)
	var centre := Vector3.ZERO
	for p in ring:
		centre += p / ring.size()
	for side in 2:
		if halves[side].skin.v.is_empty() and halves[side].meat.v.is_empty():
			halves[side] = null
	if halves[0] and halves[1]:
		_cap(ring, centre, -plane.normal, halves[0].meat) # the front half's wound faces back
		_cap(ring, centre, plane.normal, halves[1].meat)
	for half in halves:
		if half:
			half.measure()
	return [halves[0], halves[1], centre]


func _clip(tris: Tris, plane: Plane, front: Tris, back: Tris, ring: PackedVector3Array) -> void:
	var out: Array[Tris] = [front, back]
	for t in range(0, tris.v.size(), 3):
		var poly: Array[Array] = [[], []] # per side, [position, normal, uv] in winding order
		for i in 3:
			var here := t + i
			var next := t + (i + 1) % 3
			var d_here := plane.distance_to(tris.v[here])
			var d_next := plane.distance_to(tris.v[next])
			poly[0 if d_here >= 0.0 else 1].append([tris.v[here], tris.n[here], tris.uv[here]])
			if (d_here >= 0.0) != (d_next >= 0.0):
				var k := d_here / (d_here - d_next)
				var cut := [tris.v[here].lerp(tris.v[next], k), tris.n[here].lerp(tris.n[next], k), tris.uv[here].lerp(tris.uv[next], k)]
				poly[0].append(cut)
				poly[1].append(cut)
				ring.append(cut[0])
		for side in 2:
			for i in range(1, poly[side].size() - 1): # a fan keeps the winding
				for corner: Array in [poly[side][0], poly[side][i], poly[side][i + 1]]:
					out[side].v.append(corner[0])
					out[side].n.append(corner[1])
					out[side].uv.append(corner[2])


## The cut face of a convex part: its cut points, ordered round their middle.
func _cap(ring: PackedVector3Array, centre: Vector3, normal: Vector3, onto: Tris) -> void:
	if ring.size() < 3:
		return
	var u := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
	var w := normal.cross(u)
	var around: Array[Array] = []
	var reach := 0.001
	for p in ring:
		var q := p - centre
		around.append([atan2(q.dot(w), q.dot(u)), p])
		reach = maxf(reach, q.length())
	around.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in around.size():
		for p: Vector3 in [centre, around[i][1], around[(i + 1) % around.size()][1]]:
			onto.v.append(p)
			onto.n.append(normal)
			onto.uv.append(Vector2((p - centre).dot(u), (p - centre).dot(w)) / (reach * 2.0) + Vector2(0.5, 0.5))


## Move blood stains onto whichever chunk they are nearest.
func _rehome(stains: Array, onto: Array[Chunk]) -> void:
	for stain: Decal in stains:
		stain.reparent(_nearest(onto, stain.global_position))
