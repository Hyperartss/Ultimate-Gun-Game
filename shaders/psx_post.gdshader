// PSX-style post: 15-bit colour with 4x4 ordered dithering.
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float color_levels = 32.0;   // 32 = 5 bits per channel like the PS1
uniform float dither_strength = 1.0;

const float BAYER[16] = float[](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	ivec2 p = ivec2(mod(FRAGCOORD.xy, 4.0));
	float t = (BAYER[p.y * 4 + p.x] / 16.0 - 0.5) * dither_strength;
	c += t / color_levels;
	c = floor(c * color_levels + 0.5) / color_levels;
	COLOR = vec4(c, 1.0);
}
