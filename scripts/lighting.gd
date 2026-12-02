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
const AMBIENT_FLOOR := 0.62   # darkest ambient colour a map may have (luminance)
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
	two_sided(map)
	light_fixtures(map)

## Map walls are one-sided as imported, so from behind (or from inside a wall's thickness) they
## vanish and you see straight through. Draw both faces and cast shadows from both.
static func two_sided(map: Node3D) -> void:
	var seen := {}
	for n in map.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i) as BaseMaterial3D
			if m and not seen.has(m.get_instance_id()):
				seen[m.get_instance_id()] = true
				m.cull_mode = BaseMaterial3D.CULL_DISABLED

const LIGHT_MAX := 28            # lamps per map (the Compatibility renderer pays per light)
const LIGHT_CELL := 4.0          # lamp faces closer than this share one light
const LIGHT_RANGE := 9.0
const LIGHT_ENERGY := 1.1

## Half-Life lit its rooms from the light textures (the ~LIGHT fluorescent strips). Any surface
## whose texture is mostly near-white is a lamp: it glows, and every cluster of lamp faces gets
## a real light just in front of it, tinted like the lamp. The map's sun still does the outside.
static func light_fixtures(map: Node3D) -> void:
	var cells := {}    # Vector3i -> [sum pos, sum normal, faces, colour]
	var tex_cache := {}
	for n in map.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		for si in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(si) as BaseMaterial3D
			if mat == null or mat.albedo_texture == null:
				continue
			var tid := mat.albedo_texture.get_instance_id()
			if not tex_cache.has(tid):
				tex_cache[tid] = _lamp_colour(mat.albedo_texture)
			var col = tex_cache[tid]
			if col == null or not _is_lamp(mi, si, mat):
				continue
			mat.emission_enabled = true
			mat.emission = Color.WHITE
			mat.emission_texture = mat.albedo_texture
			mat.emission_energy_multiplier = 1.0
			var arr := mi.mesh.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var tris := idx.size() / 3 if idx.size() > 0 else v.size() / 3
			var xf := mi.global_transform
			for t in tris:
				var a := xf * v[idx[t * 3] if idx.size() > 0 else t * 3]
				var b := xf * v[idx[t * 3 + 1] if idx.size() > 0 else t * 3 + 1]
				var c := xf * v[idx[t * 3 + 2] if idx.size() > 0 else t * 3 + 2]
				var nrm := (b - a).cross(c - a)
				if nrm.length() < 1e-6:
					continue
				var mid := (a + b + c) / 3.0
				var key := Vector3i((mid / LIGHT_CELL).floor())
				if not cells.has(key):
					cells[key] = [Vector3.ZERO, Vector3.ZERO, 0, col]
				cells[key][0] += mid
				cells[key][1] += nrm.normalized()
				cells[key][2] += 1
	var list := cells.values()
	list.sort_custom(func(x, y): return x[2] > y[2])
	var holder := Node3D.new()
	holder.name = "LampLights"
	map.add_child(holder)
	for i in mini(list.size(), LIGHT_MAX):
		var e: Array = list[i]
		var pos: Vector3 = e[0] / float(e[2])
		var nrm: Vector3 = e[1]
		# a lamp's faces point into the room; both-sided strips cancel out, so just sit on them
		var off := nrm.normalized() * 0.5 if nrm.length() > 0.3 * float(e[2]) else Vector3.ZERO
		var l := OmniLight3D.new()
		l.light_color = e[3]
		l.light_energy = LIGHT_ENERGY
		l.light_specular = 0.0
		l.omni_range = LIGHT_RANGE
		l.omni_attenuation = 1.4
		l.shadow_enabled = false
		holder.add_child(l)
		l.global_position = pos + off

## Bright isn't enough (Dust2's sand, Beaver Creek's bridge and water are bright too and would
## glow as white planes): a lamp is named like one ("light", "lamp"), or is a small fixture
## (a few faces, none facing up: lights hang on ceilings and walls, not floors).
static func _is_lamp(mi: MeshInstance3D, si: int, mat: BaseMaterial3D) -> bool:
	var names := (mat.resource_name + " " + mat.albedo_texture.resource_path.get_file() + " " + mat.albedo_texture.resource_name).to_lower()
	if "light" in names or "lamp" in names:
		return true
	var nr = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_NORMAL]
	if nr == null:
		return false
	var faces := 0
	for v in nr:
		faces += 1
		if (mi.global_transform.basis * v).normalized().y > 0.7:
			return false
	return faces <= 72   # vertices: about two dozen faces

## The lamp's light colour if the texture is a lamp (mostly near-white), else null.
static func _lamp_colour(tex: Texture2D) -> Variant:
	var img := tex.get_image()
	if img == null:
		return null
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.resize(16, 16, Image.INTERPOLATE_BILINEAR)
	var bright := 0
	var sum := Color(0, 0, 0)
	for y in 16:
		for x in 16:
			var c := img.get_pixel(x, y)
			if c.get_luminance() > 0.78:
				bright += 1
				sum += c
	if bright < 0.2 * 256:
		return null
	var avg := sum / float(bright)
	# lamps tint the room, they don't paint it: pull the colour most of the way to white
	return Color(1, 1, 1).lerp(Color(avg.r, avg.g, avg.b), 0.35)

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
	# A dark sky (Snark Pit's is night grey) gives dark ambient, and indoors ambient is all there
	# is: corridors went black. Floor it at a readable level, keeping the sky's tint.
	var sm := env.sky.sky_material as ProceduralSkyMaterial if env.sky else null
	var amb := env.ambient_light_color
	if sm:
		amb = sm.sky_horizon_color.lerp(sm.sky_top_color, 0.3)
	if env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR or sm:
		var lum := maxf(amb.get_luminance(), 0.001)
		if lum < AMBIENT_FLOOR:
			var tint := amb / lum if amb.get_luminance() > 0.01 else Color(1, 1, 1)
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(tint.r, tint.g, tint.b).lerp(Color(1, 1, 1), 0.4) * AMBIENT_FLOOR
			env.ambient_light_energy = AMBIENT_MAX + 0.2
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

const SUN_SHADOW_ATLAS := 8192
const SUN_SHADOW_RANGE := 70.0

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
	# Thin lines of sunlight leak in where walls meet floors (a shadow texel straddles the join and
	# reads as lit). A finer shadow map, four cascades spent on what's close, and small offsets
	# make those slivers thinner than a pixel; beyond SUN_SHADOW_RANGE shadows are a few pixels.
	RenderingServer.directional_shadow_atlas_set_size(SUN_SHADOW_ATLAS, true)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = SUN_SHADOW_RANGE
	sun.shadow_bias = 0.02
	sun.shadow_normal_bias = 0.3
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
