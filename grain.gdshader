shader_type canvas_item;
// Film grain and a vignette over the whole frame.

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	float n = hash(floor(FRAGCOORD.xy / 2.0) + floor(TIME * 12.0) * 17.0);
	float edge = smoothstep(0.45, 1.0, distance(UV, vec2(0.5)) * 1.35);
	float alpha = 0.04 + edge * 0.6;
	COLOR = vec4(vec3(n) * 0.04 / alpha, alpha); // grain stays even, the vignette is plain black
}
