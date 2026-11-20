## PSX helpers: material factory, unshaded FX materials, box meshes, texture generator
## (used by tools/build_assets.gd to make the placeholder textures in res://textures/).
class_name Psx
extends RefCounted

const SHADER := preload("res://shaders/psx_lit.gdshader")
const FLASH_SHADER := preload("res://shaders/muzzle_flash.gdshader")

static var _mat_cache := {}
static var _unshaded_cache := {}
static var _flash_cache := {}

static func mat(color: Color, tex_kind: String = "", tile: float = 0.5, world_uv: bool = true, emission: float = 0.0) -> ShaderMaterial:
	var key := "%s|%s|%s|%s|%s" % [color.to_html(), tex_kind, tile, world_uv, emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("albedo", color)
	if tex_kind != "":
		m.set_shader_parameter("tex", load("res://textures/%s.png" % tex_kind))
		m.set_shader_parameter("use_tex", true)
	m.set_shader_parameter("tile", tile)
	m.set_shader_parameter("world_uv", world_uv and tex_kind != "")
	m.set_shader_parameter("emission", emission)
	_mat_cache[key] = m
	return m

## Billboard glow for muzzle flashes / spark bursts (see shaders/muzzle_flash.gdshader).
static func flash(tex: Texture2D, tint: Color, roll: float = 0.0) -> ShaderMaterial:
	var key := "%s|%s|%s" % [tex.resource_path, tint.to_html(), roll]
	if _flash_cache.has(key):
		return _flash_cache[key]
	var m := ShaderMaterial.new()
	m.shader = FLASH_SHADER
	m.set_shader_parameter("tex", tex)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("roll", roll)
	_flash_cache[key] = m
	return m

static func unshaded(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if _unshaded_cache.has(key):
		return _unshaded_cache[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_unshaded_cache[key] = m
	return m

static func box_mesh(size: Vector3, material: Material, offset: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	# Subdivide big faces so vertex snapping / affine warping doesn't get extreme.
	bm.subdivide_width = clampi(int(size.x / 2.5), 0, 24)
	bm.subdivide_height = clampi(int(size.y / 2.5), 0, 24)
	bm.subdivide_depth = clampi(int(size.z / 2.5), 0, 24)
	bm.material = material
	mi.mesh = bm
	mi.position = offset
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

static func make_image(kind: String) -> Image:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	for y in 32:
		for x in 32:
			var n := rng.randf()
			var c := Color.WHITE
			match kind:
				"concrete":
					var v := 0.62 + n * 0.12 - (0.08 if (x * 7 + y * 3) % 23 == 0 else 0.0)
					c = Color(v, v, v * 1.03)
				"brick":
					var row := int(y / 6)
					var off := 0 if row % 2 == 0 else 6
					var mortar := (y % 6 == 0) or ((x + off) % 12 == 0)
					c = Color(0.7, 0.68, 0.62) if mortar else Color(0.58 + n * 0.1, 0.27 + n * 0.06, 0.2 + n * 0.05)
				"metal":
					var v := 0.55 + 0.1 * sin(x * 0.8) + n * 0.06
					c = Color(v * 0.88, v * 0.94, v)
					if n > 0.94:
						c = Color(0.55, 0.33, 0.16)
				"crate":
					var border: bool = x < 2 or x > 29 or y < 2 or y > 29 or abs(x - y) < 2 or abs(x + y - 31) < 2
					var plank := 0.85 if y % 8 == 0 else 1.0
					var b := 0.7 if border else 1.0
					c = Color((0.6 + n * 0.08) * plank * b, (0.43 + n * 0.06) * plank * b, (0.22 + n * 0.04) * plank * b)
				"dirt":
					c = Color(0.42 + n * 0.1, 0.38 + n * 0.09, 0.24 + n * 0.06)
					if n > 0.82:
						c = Color(0.3, 0.42 + n * 0.08, 0.2)
				"tile":
					var check := (int(x / 8) + int(y / 8)) % 2
					var v := 0.62 + 0.08 * check + n * 0.04
					if x % 8 == 0 or y % 8 == 0:
						v *= 0.7
					c = Color(v, v * 0.97, v * 0.92)
			img.set_pixel(x, y, c)
	return img
