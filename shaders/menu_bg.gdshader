// Main menu backdrop: magenta-red sky, a big glowing sun, a hill / rooftop silhouette on the
// horizon, a dark glossy floor with the sun's reflection and a couple of light streaks.
shader_type canvas_item;

uniform float aspect = 1.7778;
uniform float horizon = 0.66;
uniform vec2 sun_pos = vec2(0.5, 0.47);
uniform float sun_radius = 0.235;
uniform vec3 sky_top : source_color = vec3(0.24, 0.02, 0.10);
uniform vec3 sky_mid : source_color = vec3(0.78, 0.08, 0.28);
uniform vec3 sky_low : source_color = vec3(1.0, 0.32, 0.42);
uniform vec3 sun_hi : source_color = vec3(1.0, 0.62, 0.66);
uniform vec3 sun_lo : source_color = vec3(1.0, 0.22, 0.42);
uniform vec3 land : source_color = vec3(0.16, 0.01, 0.06);
uniform vec3 floor_col : source_color = vec3(0.30, 0.02, 0.10);

float hash(float n) { return fract(sin(n) * 43758.5453); }

// skyline height above the horizon at x (0..aspect): rolling hills plus blocky rooftops
float skyline(float x) {
	float hills = 0.03 * sin(x * 2.3 + 0.7) + 0.018 * sin(x * 5.9 + 2.0) + 0.008 * sin(x * 13.0);
	hills = max(hills, 0.0) + 0.01;
	float cell = floor(x * 9.0);
	float roof = 0.0;
	if (hash(cell) > 0.55) {
		float f = fract(x * 9.0);
		float hgt = 0.02 + 0.05 * hash(cell + 7.0);
		// little pagoda-ish tiers: narrower as they go up
		roof = hgt * step(0.15, f) * step(f, 0.85);
		roof += hgt * 0.45 * step(0.3, f) * step(f, 0.7);
	}
	// keep the middle (behind the players) mostly clear
	float mid = smoothstep(0.18, 0.45, abs(x / aspect - 0.5));
	return hills + roof * mid;
}

void fragment() {
	vec2 uv = UV;
	vec3 col;
	if (uv.y < horizon) {
		float t = uv.y / horizon;
		col = mix(sky_top, sky_mid, smoothstep(0.0, 0.7, t));
		col = mix(col, sky_low, smoothstep(0.55, 1.0, t));
		vec2 p = (uv - sun_pos) * vec2(aspect, 1.0);
		float r = length(p);
		float disc = smoothstep(sun_radius + 0.002, sun_radius - 0.002, r);
		vec3 sun = mix(sun_hi, sun_lo, smoothstep(-sun_radius, sun_radius, p.y));
		col = mix(col, sun, disc);
		col += sun_lo * 0.55 * exp(-max(r - sun_radius, 0.0) * 7.0) * (1.0 - disc);
		// skyline in front of the sun, a little haze toward the horizon
		float h = skyline(uv.x * aspect);
		float sil = step(horizon - h, uv.y);
		col = mix(col, land, sil * 0.92);
		col = mix(col, sky_low * 0.6, smoothstep(horizon - 0.06, horizon, uv.y) * 0.25 * (1.0 - sil));
	} else {
		float d = (uv.y - horizon) / (1.0 - horizon);
		col = mix(floor_col * 1.4, floor_col * 0.45, smoothstep(0.0, 1.0, d));
		// sun reflection: a soft vertical smear under it
		float rx = abs(uv.x - sun_pos.x) * aspect;
		col += sun_lo * 0.45 * exp(-rx * 5.0) * exp(-d * 3.0) * (0.75 + 0.25 * sin(d * 120.0));
		// light streaks sweeping across the floor
		for (int i = 0; i < 3; i++) {
			float fi = float(i);
			float y = 0.18 + fi * 0.2 + 0.06 * sin(uv.x * 3.0 + fi * 1.7);
			float line = exp(-abs(d - y) * (260.0 - fi * 60.0));
			float fade = smoothstep(0.0, 0.25, uv.x) * smoothstep(1.0, 0.55, uv.x + fi * 0.08);
			col += vec3(1.0, 0.35, 0.45) * line * fade * (0.55 - fi * 0.12);
		}
	}
	// vignette
	vec2 v = uv - 0.5;
	col *= 1.0 - dot(v, v) * 0.9;
	COLOR = vec4(col, 1.0);
}
