// Billboard glow sprite for muzzle flashes / spark bursts.
// The RetroWeaponsPack flash texture is greyscale with an alpha channel that is not coverage:
// its dead corners are black at ~87% alpha, so rendering it with plain alpha blending painted a
// dark square around every shot. Here brightness drives the coverage instead, which fades the
// corners to nothing in world space *and* inside the transparent first-person viewport (where an
// additive blend would otherwise write a square of alpha).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform sampler2D tex : source_color, filter_linear, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float glow_low = 0.10;   // brightness that starts to show
uniform float glow_high = 0.50;  // brightness that is fully opaque
uniform float roll = 0.0;        // random spin around the view axis

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 uv = UV - 0.5;
	float s = sin(roll);
	float c = cos(roll);
	uv = vec2(uv.x * c - uv.y * s, uv.x * s + uv.y * c) + 0.5;
	vec4 texel = texture(tex, uv);
	float lum = dot(texel.rgb, vec3(0.299, 0.587, 0.114));
	float glow = smoothstep(glow_low, glow_high, lum);
	ALBEDO = tint.rgb * (texel.rgb * 1.6 + vec3(0.2) * glow);
	ALPHA = clamp(glow * tint.a, 0.0, 1.0);
}
