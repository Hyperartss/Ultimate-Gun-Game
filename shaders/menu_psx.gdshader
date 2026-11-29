// Menu backdrop: the 3D view is rendered small and drawn with hard pixels (the container's
// stretch_shrink + nearest filtering); this squeezes it to PS1-ish 15-bit colour with 4x4
// ordered dithering per (big) pixel, and lifts the shadows a touch like a CRT would.
shader_type canvas_item;

uniform float color_levels = 32.0;
uniform float dither_strength = 0.6;
uniform float lift = 0.03;

const float BAYER[16] = float[](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec4 src = texture(TEXTURE, UV);
	vec3 c = src.rgb * (1.0 - lift) + lift;
	ivec2 p = ivec2(mod(floor(UV / TEXTURE_PIXEL_SIZE), 4.0));
	float t = (BAYER[p.y * 4 + p.x] / 16.0 - 0.5) * dither_strength;
	c += t / color_levels;
	c = floor(c * color_levels + 0.5) / color_levels;
	COLOR = vec4(c, src.a);
}
