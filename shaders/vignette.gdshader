// Camera vignette for the match view: darkens and slightly cools the frame edges.
shader_type canvas_item;

uniform vec4 tint : source_color = vec4(0.03, 0.04, 0.06, 1.0);
// How dark the corners get (0 = off, 1 = black corners).
uniform float strength : hint_range(0.0, 1.0) = 0.2;
// Where the darkening starts, in screen-radius units.
uniform float inner : hint_range(0.0, 1.0) = 0.42;

void fragment() {
	vec2 p = SCREEN_UV - vec2(0.5);
	float d = length(p * vec2(1.12, 1.0));
	float v = smoothstep(inner, 0.95, d);
	COLOR = vec4(tint.rgb, clamp(v * strength, 0.0, 1.0));
}
