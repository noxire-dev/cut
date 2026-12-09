class_name FighterView
extends Node3D
## One fighter on screen: a low-poly swordsman built from boxes and prisms, his
## arms bent to reach the sword wherever the sim puts it, and the trail of a
## cutting swing. Sized from the sim's measurements so the picture matches what collides.

const TRAIL := 10
const UPPER := 0.3 ## shoulder to elbow
const FORE := 0.3 ## elbow to wrist

var body := Node3D.new() ## blood stains are parented here, so they move with him
var _body := body
var _sword := Node3D.new()
var _arms: Array[Array] = [] # per arm: [sleeve, forearm, hand]
var _bones := {} # bone name -> the meshes that move with it, for when he is cut down
var _steel: ShaderMaterial
var _trail := ImmediateMesh.new()
var _trail_mat := StandardMaterial3D.new()
var _mids: Array[Vector3] = []
var _tips: Array[Vector3] = []
var _stride := 0.0
var dropped := false ## his sword is out of his hands and on the ground: Gore has it
var _lost: Array[int] = [0, 0] # per arm: 0 whole, 1 cut below the elbow, 2 gone at the shoulder
var _legs: Array[Array] = [] # per leg: [hip pivot, knee pivot, thigh, shin, foot]
var _lost_legs: Array[int] = [0, 0] # per leg: 0 whole, 1 cut below the knee, 2 gone at the hip


## look: kimono, hakama, skin, hair (Colors) and head: "kasa" (straw hat), "knot" or "band".
func _init(look: Dictionary) -> void:
	var cloth := Psx.mat(look.kimono, Psx.noise(16, 0.82, 1.0, 5))
	var pleats := Psx.mat(look.hakama, Psx.noise(16, 0.6, 1.0, 9, 0, true), Vector2(3, 1))
	var skin := Psx.mat(look.skin)
	var hair := Psx.mat(look.hair)
	var lacquer := Psx.mat(Color(0.05, 0.05, 0.05))
	_steel = Psx.mat(Color.WHITE, null, Vector2.ONE, 0.6)
	var steel := _steel

	# Two wide trouser legs, each turning at the hip and the knee. Leg 0 is his left, as in
	# the sim, which is +X here: the body's +Z faces forward.
	for i in 2:
		var hip := Node3D.new()
		hip.position = Vector3(0.1 if i == 0 else -0.1, 0.95, 0)
		_body.add_child(hip)
		var knee := Node3D.new()
		knee.position = Vector3(0, -0.46, 0)
		hip.add_child(knee)
		var thigh := _piece(hip, _prism(0.1, 0.125, 0.46), pleats, Vector3(0, -0.23, 0), Vector3(1, 1, 0.9))
		var shin := _piece(knee, _prism(0.125, 0.165, 0.42), pleats, Vector3(0, -0.21, 0), Vector3(1, 1, 0.9))
		var foot := _piece(knee, _box(Vector3(0.09, 0.06, 0.2)), skin, Vector3(0, -0.455, 0.05))
		_legs.append([hip, knee, thigh, shin, foot])
		_bones["thigh%d" % i] = [thigh]
		_bones["shin%d" % i] = [shin, foot]
	_bones.torso = [
		_piece(_body, _prism(0.185, 0.185, 0.09), Psx.mat(look.hakama.lerp(look.kimono, 0.5)), Vector3(0, 0.97, 0), Vector3(1, 1, 0.78)), # obi
		_piece(_body, _prism(0.215, 0.175, 0.46), cloth, Vector3(0, 1.23, 0), Vector3(1, 1, 0.68)), # kimono
	]
	_bones.head = [_piece(_body, _prism(0.05, 0.05, 0.1), skin, Vector3(0, 1.5, 0))]
	var head := SphereMesh.new()
	head.radius = 0.105
	head.height = 0.21
	head.radial_segments = 6
	head.rings = 3
	_bones.head.append(_piece(_body, head, skin, Vector3(0, 1.6, 0)))
	var scabbard := _piece(_body, _box(Vector3(0.03, 0.03, 0.62)), lacquer, Vector3(0.2, 0.93, -0.1)) # left hip
	scabbard.rotation = Vector3(0.45, -0.25, 0)
	_bones.torso.append(scabbard)
	match look.head:
		"kasa":
			_bones.head.append(_piece(_body, _prism(0.01, 0.31, 0.15, 8), Psx.mat(Color(0.8, 0.8, 0.8), Psx.noise(16, 0.65, 1.0, 2, 0, true), Vector2(4, 1)), Vector3(0, 1.71, 0)))
		"knot":
			_bones.head.append(_piece(_body, _box(Vector3(0.2, 0.07, 0.2)), hair, Vector3(0, 1.68, -0.015)))
			_bones.head.append(_piece(_body, _box(Vector3(0.04, 0.05, 0.1)), hair, Vector3(0, 1.74, -0.04)))
		"band":
			_bones.head.append(_piece(_body, _box(Vector3(0.2, 0.07, 0.2)), hair, Vector3(0, 1.68, -0.015)))
			_bones.head.append(_piece(_body, _prism(0.112, 0.112, 0.03), Psx.mat(Color(0.95, 0.95, 0.95)), Vector3(0, 1.635, 0)))
	_piece(_sword, _box(Vector3(0.014, Sim.BLADE, 0.04)), steel, Vector3(0, Sim.BLADE / 2.0, 0))
	_piece(_sword, _prism(0.05, 0.05, 0.012), lacquer, Vector3.ZERO)
	_piece(_sword, _box(Vector3(0.028, 0.26, 0.036)), Psx.mat(Color(0.3, 0.3, 0.3), Psx.noise(8, 0.3, 1.0, 4), Vector2(1, 4)), Vector3(0, -0.13, 0))

	for i in 2:
		_arms.append([
			_piece(self, _box(Vector3(0.12, 1.0, 0.13)), cloth, Vector3.ZERO),
			_piece(self, _box(Vector3(0.075, 1.0, 0.075)), cloth, Vector3.ZERO),
			_piece(self, _box(Vector3(0.06, 0.07, 0.06)), skin, Vector3.ZERO),
		])
		_bones["upper%d" % i] = [_arms[i][0]]
		_bones["fore%d" % i] = [_arms[i][1], _arms[i][2]]

	_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var trail := MeshInstance3D.new()
	trail.mesh = _trail
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for node in [_body, _sword, trail]:
		add_child(node)


## Draw his head and hat, or not: the first-person camera sits inside them.
func show_head(shown: bool) -> void:
	for part: MeshInstance3D in _bones.head:
		part.visible = shown


## A new round: no trail streaking across the field, no blood on him or his blade.
func clear() -> void:
	_mids.clear()
	_tips.clear()
	_trail.clear_surfaces()
	wet(0.0)
	_lost = [0, 0]
	_lost_legs = [0, 0]
	dropped = false
	for arm in _arms:
		for part: MeshInstance3D in arm:
			part.visible = true
	for leg in _legs:
		for part: Node3D in leg:
			part.visible = true


## How bloody the blade is, 0 to 1.
func wet(amount: float) -> void:
	_steel.set_shader_parameter("albedo", Color.WHITE.lerp(Blood.RED, amount * 0.85))


## Everything he is made of except the sword, by bone, as it stands this frame.
## Each bone becomes one rigid body when Gore takes him.
func bones() -> Dictionary:
	var left := _bones.duplicate()
	for i in 2:
		for bone in arm_bones(i, true).slice(0, _lost[i]) + leg_bones(i, true).slice(0, _lost_legs[i]):
			left.erase(bone)
	return left


## The bones a cut to arm `i` takes off: the forearm and hand, and the upper arm with them if it was cut above the elbow.
func arm_bones(i: int, whole: bool) -> Array[String]:
	var taken: Array[String] = ["fore%d" % i]
	if whole:
		taken.append("upper%d" % i)
	return taken


## The bones a cut to leg `i` takes off: the shin and foot, and the thigh with them if it was cut above the knee.
func leg_bones(i: int, whole: bool) -> Array[String]:
	var taken: Array[String] = ["shin%d" % i]
	if whole:
		taken.append("thigh%d" % i)
	return taken


func lose_leg(i: int, whole: bool) -> void:
	_lost_legs[i] = 2 if whole else 1
	_legs[i][2].visible = not whole
	_legs[i][3].visible = false
	_legs[i][4].visible = false


## Arm `i` has been cut off and Gore has the pieces: stop drawing them here.
func lose_arm(i: int, whole: bool) -> void:
	_lost[i] = 2 if whole else 1
	_arms[i][0].visible = not whole
	_arms[i][1].visible = false
	_arms[i][2].visible = false


## Where his bones meet: [bone, bone, the point in the world, how far it bends in radians].
func joints() -> Array:
	var all := [
		["torso", "head", _body.to_global(Vector3(0, 1.47, 0)), 0.6],
	]
	for i in 2:
		all.append(["torso", "thigh%d" % i, (_legs[i][0] as Node3D).global_position, 0.9])
		all.append(["thigh%d" % i, "shin%d" % i, (_legs[i][1] as Node3D).global_position, 1.1])
	for i in 2: # a sleeve runs from the shoulder at its -Y end to the elbow at its +Y end
		var sleeve: MeshInstance3D = _arms[i][0]
		all.append(["torso", "upper%d" % i, sleeve.to_global(Vector3(0, -0.5, 0)), 1.4])
		all.append(["upper%d" % i, "fore%d" % i, sleeve.to_global(Vector3(0, 0.5, 0)), 1.3])
	var have := bones()
	return all.filter(func(joint: Array) -> bool: return have.has(joint[0]) and have.has(joint[1]))


func sword_pieces() -> Array:
	return _sword.get_children()


## His sword has left his hands and Gore has it: stop drawing it here.
func drop_sword() -> void:
	dropped = true
	_sword.visible = false


## The blood that has landed on him.
func stains() -> Array:
	return _body.get_children().filter(func(node: Node) -> bool: return node is Decal)


func show_fighter(f: Sim.Fighter, delta: float) -> void:
	if not f.alive:
		return # Gore has him now
	# A lunge is one long step, not a burst of walking: the back foot stays where it was, the
	# front knee bends under him and he sinks between them. Walking is what is left over.
	# The sim says how fast he walks. Measuring it here, frame to frame, strobes on any screen
	# that draws faster than the sim ticks: no movement one frame, two ticks of it the next.
	var walked := f.walk
	var pace := walked.length()
	var lunge := smoothstep(0.0, 1.0, f.lunged / Sim.LUNGE)
	_stride += pace * delta * 5.0
	var lean := f.ext * 0.12 + walked.dot(f.facing) * 0.03 # into a lunge, and into a step
	# A dash throws him low and over toward where he is going, and stands him up as it ends.
	var dash := sin(PI * clampf(f.dash_left / Sim.DASH_TIME, 0.0, 1.0))
	lean += f.dash_dir.dot(f.facing) * 0.4 * dash
	# On one leg he stands over it: hips sunk on a bent knee, the body tipped to that side and hunched.
	var stood := -1 if not f.lame or f.yielded else (1 if _lost_legs[0] else 0) # the leg he has left
	var roll := f.dash_dir.dot(f.right) * 0.22 * dash + (0.0 if stood < 0 else (0.13 if stood == 1 else -0.13))
	if stood >= 0:
		lean += 0.1
	var sunk := Vector3.UP * ((Sim.KNEEL if f.yielded else 0.0) + lunge * 0.12 + dash * 0.1 + (0.06 if stood >= 0 else 0.0))
	_sword.visible = f.drawn and not dropped # sheathed, it is the scabbard at his hip
	var limp := 3.0 if f.lame else 1.0 # a cut leg drags: he sinks on every step and rolls over it
	_body.position = f.pos - sunk + Vector3.UP * (absf(sin(_stride)) * 0.025 * limp * minf(pace * limp, 1.0))
	_body.rotation = Vector3(lean, atan2(f.facing.x, f.facing.z), (sin(_stride) * 0.07 * minf(pace * limp, 1.0) if f.lame else 0.0) + roll)
	for i in 2: # a guard stance, left foot forward, and a stride that swings from the hip
		var swing := sin(_stride + PI * i) * 0.4 * minf(pace, 1.0) if not f.lame else 0.0
		(_legs[i][0] as Node3D).rotation.x = swing + (-0.12 - lunge * 0.55 if i == 0 else 0.12 + lunge * 0.5)
		(_legs[i][1] as Node3D).rotation.x = maxf(swing, 0.0) * 0.8 + 0.06 + (lunge * 0.75 if i == 0 else 0.0)
		(_legs[i][0] as Node3D).rotation.z = 0.0
		if i == stood: # the foot comes in under him and the knee takes his weight
			(_legs[i][0] as Node3D).rotation = Vector3(-0.35, 0, -roll * 1.6)
			(_legs[i][1] as Node3D).rotation.x = 0.7
		elif stood >= 0: # what is left of the other is held up off the ground
			(_legs[i][0] as Node3D).rotation.x = -0.6
		if f.yielded: # on his knees: thighs forward, shins folded back under him
			(_legs[i][0] as Node3D).rotation.x = -1.35
			(_legs[i][1] as Node3D).rotation.x = 2.3
	_sword.position = f.hilt
	_sword.basis = _up_to(f.dir)

	for i in 2:
		var side := 1.0 if i else -1.0
		var shoulder := f.pos - sunk + Vector3.UP * 1.38 + f.right * (side * 0.21 + sin(roll) * 1.38) + f.facing * (sin(lean) * 1.38)
		if _lost[i] == 2:
			continue
		if _lost[i] == 1: # a stump, hanging
			_span(_arms[i][0], shoulder, shoulder + (Vector3.DOWN + f.right * (side * 0.35) + f.facing * 0.3).normalized() * 0.22)
			continue
		var hand := f.hilt - f.dir * (0.04 if i else 0.2)
		if not f.drawn: # empty hands hang at his sides
			hand = shoulder + Vector3.DOWN * 0.55 + f.right * (side * 0.06) + f.facing * 0.08
		# Two bones: the elbow sits off the shoulder-hand line, down and out to the side.
		var reach := hand - shoulder
		var span := minf(reach.length(), UPPER + FORE - 0.01)
		var axis := reach.normalized()
		var along := (UPPER * UPPER - FORE * FORE + span * span) / (2.0 * span)
		var pole := Vector3.DOWN + f.right * (side * 0.7)
		pole = (pole - axis * pole.dot(axis)).normalized()
		var elbow := shoulder + axis * along + pole * sqrt(maxf(UPPER * UPPER - along * along, 0.0))
		_span(_arms[i][0], shoulder, elbow)
		_span(_arms[i][1], elbow, hand)
		_arms[i][2].position = hand
		_arms[i][2].basis = _sword.basis

	# The trail only shows on a swing fast enough to cut.
	_mids.push_front(f.hilt + f.dir * (Sim.BLADE * 0.45))
	_tips.push_front(f.tip)
	if _mids.size() > TRAIL:
		_mids.pop_back()
		_tips.pop_back()
	var tip_speed := f.vel.length() * Sim.BLADE # the blade turning, not the man stepping: a lunge leaves no trail
	var opacity := clampf((tip_speed - Sim.CUT_SPEED) / 6.0, 0.0, 0.55) if _sword.visible else 0.0
	_trail.clear_surfaces()
	if opacity > 0.0 and _mids.size() > 1:
		_trail_mat.albedo_color = Color(1, 1, 1, opacity)
		_trail.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _trail_mat)
		for i in _mids.size():
			_trail.surface_add_vertex(_mids[i])
			_trail.surface_add_vertex(_tips[i])
		_trail.surface_end()


func _span(part: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	var d := to - from
	part.position = (from + to) / 2.0
	part.basis = _up_to(d.normalized()) * Basis.from_scale(Vector3(1.0, d.length(), 1.0))


## A basis whose Y points along `dir`. Quaternion(UP, dir) is not a number when dir points straight down.
func _up_to(dir: Vector3) -> Basis:
	return Basis(Quaternion(Vector3.UP, dir)) if dir.y > -0.999 else Basis(Vector3.RIGHT, Vector3.DOWN, Vector3.FORWARD)


func _piece(parent: Node3D, mesh: Mesh, material: Material, at: Vector3, size := Vector3.ONE) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	node.scale = size
	parent.add_child(node)
	return node


func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _prism(top: float, bottom: float, height: float, sides := 6) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	return mesh
