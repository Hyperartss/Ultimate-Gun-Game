// HL1-era grit over the 3D view: 4x4 ordered dither, a little per-pixel noise, then a low colour
// count. Smooth lighting ramps turn into textured bands instead of the soft oily gradients a
// modern linear-grade image produces.
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
// Per-pixel noise, in colour units. Keep it tiny or the whole image crawls.
uniform float noise_amount : hint_range(0.0, 0.1) = 0.025;
uniform float dither_amount : hint_range(0.0, 1.0) = 1.0;
// Colour steps per channel. 32 is 5-bit (PS1/16-bit), 64 is 6-bit and still visibly banded.
uniform float color_levels = 64.0;

const float BAYER[16] = float[](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	ivec2 p = ivec2(mod(FRAGCOORD.xy, 4.0));
	float d = (BAYER[p.y * 4 + p.x] / 16.0 - 0.5) * dither_amount;
	c += d / color_levels;
	c += (hash(FRAGCOORD.xy) - 0.5) * noise_amount;
	c = floor(c * color_levels + 0.5) / color_levels;
	COLOR = vec4(c, 1.0);
}
