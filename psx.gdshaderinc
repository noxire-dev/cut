// The PlayStation look, per surface: vertices snap to the pixels of a coarse
// grid, so edges swim as things move, and textures are mapped without
// perspective correction, so they warp across large polygons.

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D tex : source_color, filter_nearest, repeat_enable, hint_default_white;
uniform vec2 uv_scale = vec2(1.0);
uniform float glow = 0.0;
uniform vec2 grid = vec2(213.0, 120.0); // half the low-res frame
varying float affine;

void vertex() {
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec4 clip = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
	clip.xy = floor(clip.xy / clip.w * grid + 0.5) / grid * clip.w;
	POSITION = clip;
	affine = max(clip.w, 0.1);
	UV = UV * uv_scale * affine;
}

void fragment() {
	vec3 colour = albedo.rgb * texture(tex, UV / affine).rgb;
	ALBEDO = colour;
	EMISSION = colour * glow;
}
