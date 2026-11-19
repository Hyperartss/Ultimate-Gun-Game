// PSX-style surface: vertex snapping (wobble), affine texture warping, nearest textures.
shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_back;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D tex : source_color, filter_nearest, repeat_enable;
uniform bool use_tex = false;
uniform bool world_uv = false;   // box-project UVs from world position (for level geometry)
uniform float tile = 0.5;        // texture repeats per metre (world_uv) or UV scale
uniform float snap_res = 160.0;  // lower = more vertex wobble
uniform float affine = 1.0;      // 0 = perspective-correct, 1 = full PSX affine warp
uniform float emission = 0.0;

varying vec3 aff_uv;
varying vec2 persp_uv;

void vertex() {
	vec2 uv = UV * tile;
	if (world_uv) {
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 wn = abs(normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz));
		if (wn.y > wn.x && wn.y > wn.z) {
			uv = wp.xz;
		} else if (wn.x > wn.z) {
			uv = vec2(wp.z, -wp.y);
		} else {
			uv = vec2(wp.x, -wp.y);
		}
		uv *= tile;
	}
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (clip.w > 0.0) {
		vec2 grid = vec2(snap_res, snap_res * 0.5625);
		clip.xy = floor(clip.xy / clip.w * grid + 0.5) / grid * clip.w;
	}
	POSITION = clip;
	aff_uv = vec3(uv * clip.w, clip.w);
	persp_uv = uv;
}

void fragment() {
	vec2 uv = mix(persp_uv, aff_uv.xy / aff_uv.z, affine);
	vec3 c = albedo.rgb;
	if (use_tex) {
		c *= texture(tex, uv).rgb;
	}
	ALBEDO = c;
	EMISSION = c * emission;
}
