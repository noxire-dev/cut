shader_type canvas_item;
// The low-res 3D frame on its way to the screen: 15-bit colour with an ordered dither.

const float LEVELS = 31.0;
const mat4 BAYER = mat4(
	vec4(0.0, 12.0, 3.0, 15.0), vec4(8.0, 4.0, 11.0, 7.0),
	vec4(2.0, 14.0, 1.0, 13.0), vec4(10.0, 6.0, 9.0, 5.0));

void fragment() {
	ivec2 pixel = ivec2(floor(UV / TEXTURE_PIXEL_SIZE));
	float threshold = BAYER[pixel.x % 4][pixel.y % 4] / 16.0;
	COLOR = vec4(floor(texture(TEXTURE, UV).rgb * LEVELS + threshold) / LEVELS, 1.0);
}
