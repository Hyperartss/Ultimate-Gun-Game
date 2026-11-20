## Half-Life-1-style flat grade for a scene map: one hard sun with crisp shadows, plenty of flat
## sky ambient so the shadow side stays readable, linear tonemapping, no specular anywhere and
## per-vertex (Gouraud) shading, so surfaces read as matte, evenly lit planes instead of glossy
## physically based surfaces. Depth still comes from fog and the sun's shadow, not from bloom.
##
## The project renders with the GL Compatibility backend, so this only touches what that backend
## supports (no SSAO/SSIL/SDFGI/volumetric fog). Bots and spawned props get the same material
## treatment from character_model.gd and world.gd.
class_name MapLighting
extends RefCounted

const AMBIENT_MIN := 0.24
const AMBIENT_MAX := 0.4
const SUN_MIN := 0.95
const SUN_MAX := 1.15
const EXPOSURE := 0.78
const SATURATION := 1.1
const GLOW_INTENSITY := 0.3
const GLOW_THRESHOLD := 2.0

static func apply(map: Node3D) -> void:
	var env := _environment(map)
	_tune_environment(env)
	_sun(map)
	flatten(map)

## The map's own WorldEnvironment if it has one, otherwise a new one.
static func _environment(map: Node3D) -> Environment:
	var we := map.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we == null:
		for n in map.find_children("*", "WorldEnvironment", true, false):
			we = n as WorldEnvironment
			break
	if we == null:
		we = WorldEnvironment.new()
		we.name = "WorldEnvironment"
		map.add_child(we)
	if we.environment == null:
		we.environment = Environment.new()
	return we.environment

static func _tune_environment(env: Environment) -> void:
	if env.sky != null:
		env.background_mode = Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_sky_contribution = 1.0
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Flat shading needs a lot of uniform ambient or everything facing away from the sun goes
	# black; HL1 lit most of a level with ambient plus a single hard sun and no bounce light.
	env.ambient_light_energy = clampf(env.ambient_light_energy, AMBIENT_MIN, AMBIENT_MAX)
	# No filmic curve. Linear keeps each face at the brightness the light maths gave it, which is
	# what makes the shading read flat instead of rounded.
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = EXPOSURE
	# Punch the palette, not the contrast: saturated flat colours, no crushed shadows.
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.0
	env.adjustment_saturation = SATURATION
	# Bloom only on genuinely over-white pixels (muzzle flashes, tracers). Surfaces never glow,
	# so nothing gets the soft halo that made the old grade look photographic.
	env.glow_enabled = true
	env.glow_intensity = GLOW_INTENSITY
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = GLOW_THRESHOLD
	env.glow_hdr_scale = 2.0
	if env.fog_enabled:
		# Maps keep their own fog colour and density; no sun scatter / aerial perspective, so
		# distance just fades to one flat colour like a fog table.
		env.fog_sun_scatter = 0.0
		env.fog_aerial_perspective = 0.0

## The map's sun, with crisp shadows that follow the player far enough to matter.
static func _sun(map: Node3D) -> DirectionalLight3D:
	var sun := map.get_node_or_null("Sun") as DirectionalLight3D
	if sun == null:
		for n in map.find_children("*", "DirectionalLight3D", true, false):
			sun = n as DirectionalLight3D
			if sun.shadow_enabled:
				break
	if sun == null:
		sun = DirectionalLight3D.new()
		sun.name = "Sun"
		map.add_child(sun)
		sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.shadow_enabled = true
	sun.light_specular = 0.0
	sun.light_energy = clampf(sun.light_energy, SUN_MIN, SUN_MAX)
	sun.directional_shadow_max_distance = maxf(sun.directional_shadow_max_distance, 110.0)
	# Sharp shadow edge, no soft penumbra: the hard terminator is half of the HL1 look.
	sun.light_angular_distance = 0.0
	sun.shadow_blur = 1.0
	flatten_light(sun)
	return sun

## Kills the glossy highlight on a light (every light under the map gets this).
static func flatten_light(light: Light3D) -> void:
	light.light_specular = 0.0

## Turns every lit surface under `root` into a flat, matte, per-vertex-shaded one.
static func flatten(root: Node) -> void:
	var seen := {}
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if gi == null:
			continue
		_flatten_material(gi.material_override, seen)
		_flatten_material(gi.material_overlay, seen)
		var mi := gi as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			_flatten_material(mi.mesh.surface_get_material(i), seen)
	for n in root.find_children("*", "Light3D", true, false):
		flatten_light(n as Light3D)

static func _flatten_material(m: Material, seen: Dictionary) -> void:
	if m == null or not (m is StandardMaterial3D):
		return
	var id := m.get_instance_id()
	if seen.has(id):
		return
	seen[id] = true
	var s := m as StandardMaterial3D
	# Unshaded materials (HUD glows, FX) already have no lighting to flatten.
	if s.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return
	# Gouraud: light is solved once per vertex, so a wall is lit by a handful of samples instead
	# of a glossy per-pixel BRDF. Compatibility falls back to per-pixel where the driver has no
	# vertex lighting; the rest of this function still flattens those surfaces.
	s.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	# HL1 had no specular term: matte surfaces, hard light falloff, no metal sheen.
	s.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	s.metallic_specular = 0.0
	s.metallic = 0.0
	s.roughness = 1.0
	s.normal_enabled = false
	s.rim_enabled = false
	# Crisp texels instead of bilinear mush: the small generated textures only read as surfaces
	# (rather than smooth paint) when their pixels stay square on screen.
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	s.clearcoat_enabled = false
	s.anisotropy_enabled = false
	s.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
