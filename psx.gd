class_name Psx
extends RefCounted
## Materials and textures for the PlayStation look. Every texture is made here
## at startup, so the project has no image files.

const LIT: Shader = preload("res://psx.gdshader")
const GROUND: Shader = preload("res://psx_ground.gdshader")


static func mat(colour: Color, tex: Texture2D = null, uv := Vector2.ONE, glow := 0.0, shader := LIT) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("albedo", colour)
	material.set_shader_parameter("uv_scale", uv)
	material.set_shader_parameter("glow", glow)
	if tex:
		material.set_shader_parameter("tex", tex)
	return material


## Grey speckle between `low` and `high`. `blotch` mixes in patches that many
## pixels wide (earth); `streak` makes the columns agree (bark, pleats, straw).
static func noise(size: int, low: float, high: float, seed_: int, blotch := 0, streak := false) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var coarse := PackedFloat32Array()
	for i in size * size:
		coarse.append(rng.randf())
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var v := rng.randf()
			if streak:
				v = coarse[x] * 0.75 + v * 0.25
			elif blotch > 0:
				v = coarse[(y / blotch) * size + x / blotch] * 0.6 + v * 0.4
			v = lerpf(low, high, v)
			image.set_pixel(x, y, Color(v, v, v))
	return ImageTexture.create_from_image(image)


## The face of a cut: meat, marbled, with a bone in the middle.
static func flesh() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var size := 16
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var from_middle := ((Vector2(x, y) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE).length()
			var meat := Color(0.78, 0.03, 0.05).darkened(rng.randf() * 0.35)
			if from_middle < 0.2:
				meat = Color(0.92, 0.9, 0.82)
			elif from_middle < 0.32:
				meat = Color(0.4, 0.0, 0.02)
			image.set_pixel(x, y, meat)
	return ImageTexture.create_from_image(image)


## A blood splat: a lobed blot with a few thrown drops, hard-edged.
static func splat(seed_: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var size := 32
	var phase := [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
	var drops: Array[Vector3] = [] # x, y, radius
	for i in 7:
		var at := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.6, 0.95)
		drops.append(Vector3(at.x, at.y, rng.randf_range(0.03, 0.09)))
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) / size * 2.0 - Vector2.ONE
			var angle := p.angle()
			var edge := 0.5 + 0.2 * sin(3.0 * angle + phase[0]) + 0.12 * sin(7.0 * angle + phase[1]) + 0.08 * sin(11.0 * angle + phase[2])
			var wet := p.length() < edge
			for drop in drops:
				wet = wet or p.distance_to(Vector2(drop.x, drop.y)) < drop.z
			image.set_pixel(x, y, Color(1, 1, 1, 1.0 if wet else 0.0))
	return ImageTexture.create_from_image(image)
