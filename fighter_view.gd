class_name FighterView
extends Node3D
## One fighter on screen: body, arms, sword and the trail of a cutting swing.
## Built from the sim's own measurements so the picture matches what collides.

const TRAIL := 10

var _body := Node3D.new()
var _sword := Node3D.new()
var _arms: Array[MeshInstance3D] = []
var _trail := ImmediateMesh.new()
var _trail_mat := StandardMaterial3D.new()
var _mids: Array[Vector3] = []
var _tips: Array[Vector3] = []
var _fall := 0.0


func _init(color: Color) -> void:
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = color
	cloth.roughness = 0.95
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color.WHITE
	steel.metallic = 0.6
	steel.roughness = 0.3
	steel.emission_enabled = true
	steel.emission = Color.WHITE
	steel.emission_energy_multiplier = 0.55
	var fitting := StandardMaterial3D.new()
	fitting.albedo_color = Color(0.07, 0.07, 0.07)

	var torso := CapsuleMesh.new()
	torso.radius = 0.19
	torso.height = 0.88
	var head := SphereMesh.new()
	head.radius = 0.12
	head.height = 0.24
	_body.add_child(_part(torso, cloth, 1.16))
	_body.add_child(_part(head, cloth, 1.62))
	_body.add_child(_part(_cylinder(0.2, 0.36, 0.92), cloth, 0.46))

	var blade := BoxMesh.new()
	blade.size = Vector3(0.018, Sim.BLADE, 0.045)
	_sword.add_child(_part(blade, steel, Sim.BLADE / 2.0))
	_sword.add_child(_part(_cylinder(0.045, 0.045, 0.012), fitting, 0.0))
	_sword.add_child(_part(_cylinder(0.017, 0.017, 0.26), fitting, -0.13))

	for i in 2:
		_arms.append(_part(_cylinder(0.045, 0.04, 1.0), cloth, 0.0))

	_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var trail := MeshInstance3D.new()
	trail.mesh = _trail
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	for node in [_body, _sword, trail, _arms[0], _arms[1]]:
		add_child(node)


## Forget the trail, so a new round does not streak across the field.
func clear() -> void:
	_mids.clear()
	_tips.clear()


func show_fighter(f: Sim.Fighter, delta: float) -> void:
	_fall = 0.0 if f.alive else minf(1.0, _fall + delta * 2.2)
	_body.position = f.pos
	_body.rotation = Vector3(-_fall * 1.45, atan2(f.facing.x, f.facing.z), 0.0)
	# A fallen fighter's sword drops and lies flat.
	var flat := Vector3(f.dir.x, 0.0, f.dir.z).normalized()
	_sword.position = f.hilt.lerp(Vector3(f.hilt.x, 0.03, f.hilt.z), _fall)
	_sword.basis = Basis(Quaternion(Vector3.UP, f.dir.lerp(flat, _fall).normalized()))
	for i in 2:
		_arms[i].visible = f.alive
		var shoulder := f.pos + Vector3.UP * 1.38 + f.right * (0.2 if i else -0.2)
		var hand := f.hilt - f.dir * (0.04 if i else 0.2)
		var reach := hand - shoulder
		_arms[i].position = (shoulder + hand) / 2.0
		_arms[i].basis = Basis(Quaternion(Vector3.UP, reach.normalized())) * Basis.from_scale(Vector3(1.0, reach.length(), 1.0))

	# The trail only shows on a swing fast enough to cut.
	_mids.push_front(f.hilt + f.dir * (Sim.BLADE * 0.45))
	_tips.push_front(f.tip)
	if _mids.size() > TRAIL:
		_mids.pop_back()
		_tips.pop_back()
	var tip_speed := (f.hilt_vel + f.vel * Sim.BLADE).length()
	var opacity := clampf((tip_speed - Sim.CUT_SPEED) / 6.0, 0.0, 0.55) if f.alive else 0.0
	_trail.clear_surfaces()
	if opacity > 0.0 and _mids.size() > 1:
		_trail_mat.albedo_color = Color(1, 1, 1, opacity)
		_trail.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _trail_mat)
		for i in _mids.size():
			_trail.surface_add_vertex(_mids[i])
			_trail.surface_add_vertex(_tips[i])
		_trail.surface_end()


func _part(mesh: Mesh, material: Material, y: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position.y = y
	return node


func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	return mesh
