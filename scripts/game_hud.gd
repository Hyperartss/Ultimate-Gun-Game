## Per-game HUD skins. Every weapon on the ladder comes from a different game, so the corner
## readouts (health, ammo) switch to that game's look while you hold it: Halo's shield bar and
## motion tracker, Doom's status bar, Minecraft's hotbar and hearts, Zelda's hearts, Mega Man's
## energy bar and so on. Everything is drawn with primitives, so swap in textures later if you like.
##
## The style comes from WeaponData.hud_style, or from source_game when that is empty (see STYLES).
class_name GameHud
extends Control

const STYLES := {
	"Standard Issue": "cod", "Counter-Strike": "cs", "GoldenEye 007": "goldeneye",
	"Gears of War": "gears", "Call of Duty: Zombies": "codz", "Mega Man": "megaman",
	"Halo": "halo", "Minecraft": "minecraft", "Super Mario Bros.": "mario",
	"Harry Potter": "wand", "Half-Life": "halflife", "Half-Life 2": "halflife",
	"Portal": "portal", "Doom": "doom", "Corridor Digital": "cod",
	"The Legend of Zelda": "zelda", "Star Wars": "starwars",
	"Duck Hunt": "duckhunt", "Aliens": "aliens", "Quake": "quake", "Quake III Arena": "quake",
	"Unreal Tournament": "ut", "Ghostbusters": "ghostbusters", "Men in Black": "mib",
	"Final Fantasy VII": "ff7",
}

var style := "cod"
var p: Node = null
var world: Node = null
var t := 0.0
# Doom status-bar face: a live close-up of the character you're playing
var _face_vp: SubViewport
var _face_cam: Camera3D
var _face_char: CharacterModel
var _face_path := ""

static func style_for(w: WeaponData) -> String:
	if w.hud_style != "":
		return w.hud_style
	return STYLES.get(w.source_game, "cod")

## True when the skin draws its own health and ammo (the default COD-style readout hides).
func owns_readout() -> bool:
	return style != "cod"

func _process(delta: float) -> void:
	t += delta
	if (style == "doom" or style == "quake") and p != null and is_instance_valid(p) and p.model:
		_update_face(delta)
	elif _face_vp:
		_face_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	queue_redraw()

## Builds (once per character) a little 3D scene with your own character model and points a
## camera at its face. Like Doomguy, it glances left and right, and flinches when you're hit.
func _update_face(_delta: float) -> void:
	var path: String = p.model.char_path
	if _face_vp == null:
		_face_vp = SubViewport.new()
		_face_vp.size = Vector2i(160, 160)
		_face_vp.own_world_3d = true
		_face_vp.transparent_bg = true
		add_child(_face_vp)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.7, 0.7, 0.7)
		var we := WorldEnvironment.new()
		we.environment = env
		_face_vp.add_child(we)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-25, 20, 0)
		_face_vp.add_child(sun)
		_face_cam = Camera3D.new()
		_face_cam.fov = 16.0
		_face_vp.add_child(_face_cam)
		_face_cam.current = true
	_face_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if path != _face_path:
		_face_path = path
		if _face_char:
			_face_char.queue_free()
		_face_char = CharacterModel.new()
		_face_vp.add_child(_face_char)
		_face_char.setup(path)
	if _face_char == null or _face_char.skeleton == null:
		return
	# glance around like Doomguy; snap to the side you were hit from for a moment
	var hurt_recent: float = clampf(1.0 - (world.clock() - p.last_hurt) * 2.0, 0.0, 1.0)
	var glance := signf(sin(t * 0.9)) * 0.35 if fmod(t, 3.0) > 2.2 else 0.0
	_face_char.rotation.y = glance + hurt_recent * 0.25 * sin(t * 40.0)
	var sk := _face_char.skeleton
	var hb := sk.find_bone("Head")
	if hb < 0:
		return
	var head: Vector3 = sk.global_transform * sk.get_bone_global_pose(hb).origin + Vector3(0, 0.08, 0)
	_face_cam.look_at_from_position(head + Vector3(0, 0.02, -0.95), head)

func _font() -> Font:
	return get_theme_default_font()

func _text(pos: Vector2, s: String, fs: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, shadow := true) -> void:
	if shadow:
		draw_string(_font(), pos + Vector2(2, 2), s, align, width, fs, Color(0, 0, 0, col.a * 0.7))
	draw_string(_font(), pos, s, align, width, fs, col)

func _hp() -> float:
	return clampf(p.health / 100.0, 0.0, 1.0)

func _ammo() -> String:
	var w: WeaponData = p.weapon()
	if w.behavior == "grenade":
		return str(p.grenades)
	if not w.uses_ammo():
		return "--"
	return str(p.ammo)

func _draw() -> void:
	if p == null or not is_instance_valid(p) or not p.alive:
		return
	match style:
		"halo": _halo()
		"doom": _doom()
		"minecraft": _minecraft()
		"zelda": _zelda()
		"megaman": _megaman()
		"mario": _mario()
		"halflife": _halflife()
		"portal": _portal()
		"cs": _cs()
		"codz": _codz()
		"goldeneye": _goldeneye()
		"gears": _gears()
		"starwars": _starwars()
		"wand": _wand()
		"duckhunt": _duckhunt()
		"aliens": _aliens()
		"quake": _quake()
		"ut": _ut()
		"ghostbusters": _ghostbusters()
		"mib": _mib()
		"ff7": _ff7()

# ---------------------------------------------------------------- Halo
func _halo() -> void:
	var cyan := Color(0.35, 0.85, 1.0, 0.95)
	# shield bar, top centre (health doubles as shields: it recharges)
	var w := 420.0
	var r := Rect2(size.x * 0.5 - w * 0.5, 176, w, 16)
	draw_rect(r.grow(3), Color(0, 0.15, 0.25, 0.5))
	draw_rect(Rect2(r.position, Vector2(w * _hp(), r.size.y)), cyan if p.health > 30 else Color(1, 0.3, 0.2, 0.6 + 0.4 * sin(t * 12.0)))
	draw_rect(r.grow(3), cyan, false, 2.0)
	# ammo counter + bullet ticks, top left
	var wd: WeaponData = p.weapon()
	_text(Vector2(40, 110), _ammo(), 44, cyan)
	if wd.uses_ammo():
		var per_row := 20
		for i in wd.magazine:
			var x := 40 + (i % per_row) * 9
			var y := 124 + (i / per_row) * 14
			draw_rect(Rect2(x, y, 5, 10), cyan if i < p.ammo else Color(cyan, 0.2))
	# motion tracker, bottom left: enemies within 25 m that are moving or shooting
	var c := Vector2(130, size.y - 130)
	var rad := 95.0
	draw_circle(c, rad, Color(0, 0.1, 0.18, 0.5))
	draw_arc(c, rad, 0, TAU, 48, cyan, 2.0)
	draw_arc(c, rad * 0.5, 0, TAU, 32, Color(cyan, 0.35), 1.0)
	draw_line(c - Vector2(rad, 0), c + Vector2(rad, 0), Color(cyan, 0.25), 1.0)
	draw_line(c - Vector2(0, rad), c + Vector2(0, rad), Color(cyan, 0.25), 1.0)
	draw_circle(c, 5, Color(1, 0.95, 0.4))
	var inv: Transform3D = p.global_transform.affine_inverse()
	for e in world.get_entities():
		if e == p or not e.alive:
			continue
		var l: Vector3 = inv * e.global_position
		var d := Vector2(l.x, l.z)
		# like Halo: anyone walking, running or close shows up; crouch-walkers don't
		var moving: bool = Vector2(e.velocity.x, e.velocity.z).length() > 2.0 and not e.crouching
		if d.length() > 25.0 or not (moving or d.length() < 6.0):
			continue
		draw_circle(c + d / 25.0 * rad, 7, Color(1, 0.2, 0.15, 0.9))
	# grenade count
	_text(Vector2(size.x - 150, 110), "x%d" % p.grenades if wd.behavior == "grenade" else "", 30, cyan)

# ---------------------------------------------------------------- Doom
func _doom() -> void:
	var h := 96.0
	var y := size.y - h
	var bw := size.x * 0.62
	var x0 := 0.0
	draw_rect(Rect2(x0, y, bw, h), Color(0.38, 0.38, 0.36))
	draw_rect(Rect2(x0, y, bw, 4), Color(0.6, 0.6, 0.58))
	var red := Color(0.85, 0.08, 0.05)
	var cells := [["AMMO", _ammo()], ["HEALTH", "%d%%" % ceili(p.health)], ["", ""], ["ARMOR", "0%"]]
	var cw := bw / 4.0
	for i in 4:
		var cx := x0 + i * cw
		draw_rect(Rect2(cx + 4, y + 8, cw - 8, h - 14), Color(0.28, 0.28, 0.27))
		if i == 2:
			_doomguy(Vector2(cx + cw * 0.5, y + h * 0.5))
			continue
		_text(Vector2(cx, y + 58), cells[i][1], 46, red, HORIZONTAL_ALIGNMENT_CENTER, cw)
		_text(Vector2(cx, y + h - 12), cells[i][0], 16, Color(0.85, 0.85, 0.8), HORIZONTAL_ALIGNMENT_CENTER, cw)

func _doomguy(c: Vector2, half := 40.0) -> void:
	var hurt := 1.0 - _hp()
	if _face_vp and _face_char and _face_char.skeleton:
		# your own character's face, getting bloodier as you lose health
		var tex := _face_vp.get_texture()
		var r := Rect2(c - Vector2(half, half), Vector2(half, half) * 2.0)
		draw_texture_rect(tex, r, false, Color(1.0, 1.0 - hurt * 0.55, 1.0 - hurt * 0.6))
		if hurt > 0.4:
			for i in int(hurt * 6):
				var sp := c + Vector2(sin(i * 12.9), cos(i * 7.3)) * half * 0.65
				draw_circle(sp, 3.0 + hurt * 4.0, Color(0.6, 0.0, 0.0, 0.75))
		return
	var skin := Color(0.85, 0.6, 0.45).lerp(Color(0.75, 0.25, 0.2), hurt * 0.7)
	draw_circle(c, 32, skin)
	draw_rect(Rect2(c + Vector2(-32, -34), Vector2(64, 16)), Color(0.45, 0.3, 0.15))
	var look := sin(t * 1.3) * 5.0
	draw_circle(c + Vector2(-11 + look, -4), 4, Color.WHITE)
	draw_circle(c + Vector2(11 + look, -4), 4, Color.WHITE)
	draw_circle(c + Vector2(-11 + look, -4), 2, Color(0.1, 0.3, 0.7))
	draw_circle(c + Vector2(11 + look, -4), 2, Color(0.1, 0.3, 0.7))
	draw_line(c + Vector2(-10, 16), c + Vector2(10, 16 + hurt * 4.0), Color(0.3, 0.1, 0.05), 3.0)

# ---------------------------------------------------------------- Minecraft
func _minecraft() -> void:
	var slot := 52.0
	var w := slot * 9
	var x0 := size.x * 0.5 - w * 0.5
	var y := size.y - slot - 14
	for i in 9:
		var r := Rect2(x0 + i * slot, y, slot, slot)
		draw_rect(r, Color(0.2, 0.2, 0.2, 0.75))
		draw_rect(r, Color(0.55, 0.55, 0.55), false, 3.0)
	var sel := Rect2(x0 - 2, y - 2, slot + 4, slot + 4)
	draw_rect(sel, Color(1, 1, 1), false, 4.0)
	# your gun in the selected slot, side on, as a chunky pixel item
	var icon := _item_icon()
	if icon:
		draw_texture_rect(icon, Rect2(x0 + 4, y + 4, slot - 8, slot - 8), false)
	# xp bar
	draw_rect(Rect2(x0, y - 14, w, 7), Color(0.1, 0.1, 0.1, 0.8))
	draw_rect(Rect2(x0, y - 14, w * fmod(float(p.kills) * 0.25, 1.0), 7), Color(0.5, 0.95, 0.2))
	_text(Vector2(x0, y - 18), str(p.level), 20, Color(0.5, 0.95, 0.2), HORIZONTAL_ALIGNMENT_CENTER, w)
	# hearts
	var hp: float = p.health / 10.0
	for i in 10:
		var hx := x0 + i * 22
		var hy := y - 40
		_heart(Vector2(hx + 9, hy + 8), 9, Color(0.2, 0.05, 0.05))
		var f := clampf(hp - i, 0.0, 1.0)
		if f >= 0.5:
			_heart(Vector2(hx + 9, hy + 8), 7, Color(0.85, 0.1, 0.1) if f >= 1.0 else Color(0.85, 0.1, 0.1, 0.55))

# Minecraft item icons: each weapon's world model rendered side on once, then cut down to 24 px
# with hard edges so it reads like an inventory item instead of a photo.
var _icons := {}
var _icon_vp: SubViewport
var _icon_busy := ""
func _item_icon() -> Texture2D:
	var w = p.weapon()
	if w == null or w.world_model == null:
		return null
	var key: String = w.world_model.resource_path
	if _icons.has(key):
		return _icons[key]
	if _icon_busy == "":
		_icon_busy = key
		_render_icon(w.world_model, key)
	return null

func _render_icon(scene: PackedScene, key: String) -> void:
	if _icon_vp == null:
		_icon_vp = SubViewport.new()
		_icon_vp.size = Vector2i(192, 192)
		_icon_vp.own_world_3d = true
		_icon_vp.transparent_bg = true
		add_child(_icon_vp)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.85, 0.85, 0.85)
		var we := WorldEnvironment.new()
		we.environment = env
		_icon_vp.add_child(we)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-35, 60, 0)
		_icon_vp.add_child(sun)
		var cam := Camera3D.new()
		cam.name = "Cam"
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		_icon_vp.add_child(cam)
		cam.current = true
	var m := scene.instantiate() as Node3D
	_icon_vp.add_child(m)
	# Minecraft holds items pointing up-right: muzzle (-Z) to the top right of the slot
	m.rotation_degrees = Vector3(0, 0, 0)
	var ab := AABB()
	var first := true
	for mi in m.find_children("*", "VisualInstance3D", true, false):
		var b: AABB = (mi as VisualInstance3D).global_transform * (mi as VisualInstance3D).get_aabb()
		ab = b if first else ab.merge(b)
		first = false
	var cam: Camera3D = _icon_vp.get_node("Cam")
	var c := ab.get_center()
	var span := maxf(ab.size.z, ab.size.y) * 1.12 + 0.01
	cam.size = span
	# from the gun's right side, rolled 40 degrees so the barrel climbs to the right
	cam.global_transform = Transform3D(Basis(Vector3(1, 0, 0), deg_to_rad(-40)) * Basis.looking_at(Vector3(-1, 0, 0), Vector3.UP), c + Basis(Vector3(1, 0, 0), deg_to_rad(-40)) * Vector3(4, 0, 0))
	_icon_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := _icon_vp.get_texture().get_image()
	m.queue_free()
	# crop square around what was drawn, so thin guns (the bow) fill the slot too
	var used := img.get_used_rect()
	if used.size.x > 2 and used.size.y > 2:
		var side := maxi(used.size.x, used.size.y) + 6
		var cx := used.get_center()
		var sq := Image.create(side, side, false, img.get_format())
		sq.blit_rect(img, Rect2i(cx - Vector2i(side, side) / 2, Vector2i(side, side)), Vector2i.ZERO)
		img = sq
	img.resize(24, 24, Image.INTERPOLATE_BILINEAR)
	# hard alpha edges and a dark outline, like an item sprite
	for yy in 24:
		for xx in 24:
			var px := img.get_pixel(xx, yy)
			img.set_pixel(xx, yy, Color(px.r, px.g, px.b, 1.0 if px.a > 0.45 else 0.0))
	var out := img.duplicate()
	for yy in 24:
		for xx in 24:
			if img.get_pixel(xx, yy).a > 0.0:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(xx, yy) + d
				if q.x >= 0 and q.y >= 0 and q.x < 24 and q.y < 24 and img.get_pixel(q.x, q.y).a > 0.0:
					out.set_pixel(xx, yy, Color(0.1, 0.1, 0.1, 1.0))
					break
	out.resize(96, 96, Image.INTERPOLATE_NEAREST)  # stays blocky however it's scaled
	var tex := ImageTexture.create_from_image(out)
	_icons[key] = tex
	_icon_busy = ""

func _heart(c: Vector2, r: float, col: Color) -> void:
	draw_circle(c + Vector2(-r * 0.5, -r * 0.2), r * 0.55, col)
	draw_circle(c + Vector2(r * 0.5, -r * 0.2), r * 0.55, col)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 1.02, -r * 0.05), c + Vector2(r * 1.02, -r * 0.05), c + Vector2(0, r * 1.0)]), col)

# ---------------------------------------------------------------- Zelda
func _zelda() -> void:
	_text(Vector2(40, 80), "-LIFE-", 22, Color(0.95, 0.2, 0.15))
	var hp: float = p.health / 10.0
	for i in 10:
		var c := Vector2(52 + i * 30, 104)
		_heart(c, 12, Color(0.15, 0.05, 0.05, 0.8))
		var f := clampf(hp - i, 0.0, 1.0)
		if f > 0.0:
			_heart(c, 10, Color(0.95, 0.15, 0.12, 0.35 + 0.65 * f))
	# rupees = kills
	var rc := Vector2(52, 150)
	draw_colored_polygon(PackedVector2Array([rc + Vector2(0, -12), rc + Vector2(8, -5), rc + Vector2(8, 5), rc + Vector2(0, 12), rc + Vector2(-8, 5), rc + Vector2(-8, -5)]), Color(0.2, 0.85, 0.3))
	_text(Vector2(68, 160), "x%03d" % p.kills, 24, Color.WHITE)
	if p.weapon().sword_beam and p.health >= 99.5:
		_text(Vector2(40, 196), "SWORD BEAM READY", 16, Color(0.55, 0.85, 1.0))

# ---------------------------------------------------------------- Mega Man
func _megaman() -> void:
	var segs := 28
	var x := 60.0
	var y0 := 70.0
	draw_rect(Rect2(x - 4, y0 - 4, 26, segs * 8 + 8), Color(0, 0, 0, 0.9))
	var lit := int(round(_hp() * segs))
	for i in segs:
		var yy := y0 + (segs - 1 - i) * 8
		if i < lit:
			draw_rect(Rect2(x, yy, 18, 5), Color(1.0, 0.95, 0.6))
			draw_rect(Rect2(x + 4, yy, 10, 5), Color(1, 1, 1))
	# weapon energy (charge)
	var cx := x + 30
	draw_rect(Rect2(cx - 4, y0 - 4, 26, segs * 8 + 8), Color(0, 0, 0, 0.9))
	var ch := int(round(p.charge_frac() * segs)) if p.charging else segs
	for i in segs:
		if i < ch:
			draw_rect(Rect2(cx, y0 + (segs - 1 - i) * 8, 18, 5), Color(0.3, 0.75, 1.0) if not p.charging or ch < segs else Color(1, 1, 1) if int(t * 16) % 2 == 0 else Color(0.3, 0.75, 1.0))

# ---------------------------------------------------------------- Super Mario Bros.
func _mario() -> void:
	var col := Color.WHITE
	var cols := ["MARIO", "", "WORLD", "TIME"]
	var vals := ["%06d" % (p.kills * 200), "x%02d" % p.kills, "%d-%d" % [1 + p.level / 4, 1 + p.level % 4], "%03d" % maxi(0, 400 - int(world.match_time))]
	var cw := size.x / 4.0
	for i in 4:
		_text(Vector2(i * cw, 200), cols[i], 30, col, HORIZONTAL_ALIGNMENT_CENTER, cw)
		_text(Vector2(i * cw, 234), vals[i], 30, col, HORIZONTAL_ALIGNMENT_CENTER, cw)
	# blinking coin next to the coin count
	var cc := Vector2(cw * 1.5 - 44, 224)
	draw_circle(cc, 9, Color(1.0, 0.75, 0.2) if int(t * 3) % 2 == 0 else Color(0.9, 0.55, 0.1))
	# small health as Super / small Mario
	_text(Vector2(40, size.y - 40), "SUPER" if p.health > 50 else "SMALL", 26, Color(1, 0.4, 0.3))

# ---------------------------------------------------------------- Half-Life
func _halflife() -> void:
	var amber := Color(1.0, 0.82, 0.25, 0.95)
	var bg := Color(0, 0, 0, 0.35)
	var hb := Rect2(32, size.y - 110, 230, 78)
	draw_rect(hb, bg)
	_text(hb.position + Vector2(14, 30), "HEALTH", 18, amber)
	_text(hb.position + Vector2(100, 62), str(ceili(p.health)), 52, amber if p.health > 25 else Color(1, 0.2, 0.1))
	var sb := Rect2(276, size.y - 110, 200, 78)
	draw_rect(sb, bg)
	_text(sb.position + Vector2(14, 30), "SUIT", 18, amber)
	_text(sb.position + Vector2(90, 62), "0", 52, amber)
	var wd: WeaponData = p.weapon()
	if wd.behavior != "melee":
		var ab := Rect2(size.x - 600, size.y - 110, 230, 78)
		draw_rect(ab, bg)
		_text(ab.position + Vector2(14, 30), "AMMO", 18, amber)
		_text(ab.position + Vector2(90, 62), "ZERO-POINT" if wd.behavior == "gravity" else _ammo(), 30 if wd.behavior == "gravity" else 52, amber)

# ---------------------------------------------------------------- Portal
func _portal() -> void:
	var c := size * 0.5
	var mine: Array = world.portals.get(String(p.name), [{}, {}])
	var blue := Color(0.25, 0.6, 1.0)
	var orange := Color(1.0, 0.55, 0.1)
	draw_arc(c + Vector2(-6, 0), 18, PI * 0.6, PI * 1.4, 16, blue, 4.0)
	draw_arc(c + Vector2(6, 0), 18, -PI * 0.4, PI * 0.4, 16, orange, 4.0)
	if not mine[0].is_empty():
		draw_circle(c + Vector2(-26, -14), 4, blue)
	if not mine[1].is_empty():
		draw_circle(c + Vector2(26, 14), 4, orange)
	# Portal has no health bar: the screen just reddens (handled by the damage flash)

# ---------------------------------------------------------------- Counter-Strike
func _cs() -> void:
	var amber := Color(1.0, 0.7, 0.2, 0.9)
	var y := size.y - 30
	_text(Vector2(40, y), "+  %d" % ceili(p.health), 40, amber)
	_text(Vector2(220, y), "ARMOR  0", 40, amber)
	var wd: WeaponData = p.weapon()
	_text(Vector2(size.x - 640, y), "%s  |  %d" % [_ammo(), wd.magazine * 3], 40, amber, HORIZONTAL_ALIGNMENT_RIGHT, 300)
	_text(Vector2(40, 120), "$ %d" % (800 + p.kills * 300), 30, Color(0.4, 0.95, 0.4, 0.9))

# ---------------------------------------------------------------- COD Zombies
func _codz() -> void:
	var red := Color(0.75, 0.05, 0.03)
	# round tallies = ladder level
	var n: int = p.level + 1
	var x := 40.0
	var y := size.y - 120
	for i in n:
		var g := i / 5
		var k := i % 5
		var gx := x + g * 70
		if k < 4:
			draw_line(Vector2(gx + k * 12, y), Vector2(gx + k * 12 + 4, y + 70), red, 7.0)
		else:
			draw_line(Vector2(gx - 6, y + 50), Vector2(gx + 48, y + 18), red, 7.0)
	_text(Vector2(size.x - 640, size.y - 70), "%d" % (500 + p.kills * 130), 28, Color(1, 0.9, 0.4), HORIZONTAL_ALIGNMENT_RIGHT, 300)
	_text(Vector2(size.x - 640, size.y - 30), "%s   %d" % [_ammo(), 160], 34, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 300)

# ---------------------------------------------------------------- GoldenEye
func _goldeneye() -> void:
	# health and armour as two arcs that fade in when you're hit
	var a := clampf((world.clock() - p.last_hurt) * -1.0 + 3.0, 0.0, 1.0) * 0.8 + 0.2
	var c := size * 0.5
	var r := size.y * 0.36
	draw_arc(c, r, PI * 0.75, PI * 0.75 + PI * 0.5 * _hp(), 32, Color(0.2, 0.85, 1.0, a), 10.0)
	draw_arc(c, r, PI * 0.25, PI * 0.25 - PI * 0.5 * 0.0, 32, Color(0.35, 0.6, 1.0, a), 10.0)
	# ammo: bullet icons + count, bottom right
	var wd: WeaponData = p.weapon()
	for i in wd.magazine:
		draw_rect(Rect2(size.x - 680 + i * 12, size.y - 60, 8, 22), Color(1, 0.85, 0.3) if i < p.ammo else Color(0.3, 0.3, 0.3))
	_text(Vector2(size.x - 640, size.y - 30), "%s" % _ammo(), 32, Color(1, 0.9, 0.5), HORIZONTAL_ALIGNMENT_RIGHT, 300)

# ---------------------------------------------------------------- Gears of War
func _gears() -> void:
	# Crimson Omen: the red cog-skull fills in as you get hurt
	var hurt := 1.0 - _hp()
	if hurt > 0.05:
		var c := size * 0.5
		var r := size.y * 0.22
		var col := Color(0.7, 0.02, 0.02, hurt * 0.55)
		for i in 12:
			var ang := TAU * i / 12.0
			draw_rect(Rect2(c + Vector2(cos(ang), sin(ang)) * r - Vector2(14, 14), Vector2(28, 28)), col)
		draw_arc(c, r * 0.9, 0, TAU, 48, col, 26.0)
		draw_circle(c + Vector2(-r * 0.3, -r * 0.1), r * 0.16, col)
		draw_circle(c + Vector2(r * 0.3, -r * 0.1), r * 0.16, col)
	# weapon box, top right under the feed
	var b := Rect2(size.x - 330, 270, 290, 80)
	draw_rect(b, Color(0, 0, 0, 0.45))
	draw_rect(b, Color(0.8, 0.1, 0.05, 0.8), false, 2.0)
	_text(b.position + Vector2(16, 54), _ammo(), 40, Color.WHITE)
	_text(b.position + Vector2(110, 54), "| %d" % (p.weapon().magazine * 2), 30, Color(0.8, 0.8, 0.8))
	if p.reload_t > 0.0:
		# active-reload bar
		var rb := Rect2(b.position + Vector2(10, -20), Vector2(270, 10))
		draw_rect(rb, Color(0.2, 0.2, 0.2, 0.8))
		draw_rect(Rect2(rb.position + Vector2(rb.size.x * 0.55, 0), Vector2(rb.size.x * 0.12, rb.size.y)), Color(1, 1, 1, 0.9))
		var f: float = 1.0 - p.reload_t / maxf(0.01, p.weapon().reload_time)
		draw_rect(Rect2(rb.position + Vector2(rb.size.x * f, -3), Vector2(3, 16)), Color(1, 0.2, 0.1))

# ---------------------------------------------------------------- Star Wars
func _starwars() -> void:
	var c := Vector2(120, size.y - 120)
	draw_circle(c, 70, Color(0, 0, 0, 0.4))
	draw_arc(c, 62, PI * 0.5, PI * 0.5 + TAU * _hp(), 48, Color(0.3, 1.0, 0.4, 0.9), 10.0)
	draw_arc(c, 46, PI * 0.5, PI * 0.5 + TAU * (0.4 if p.blocking else 1.0), 48, Color(0.3, 0.6, 1.0, 0.9), 8.0)
	_text(c + Vector2(-40, 10), str(ceili(p.health)), 30, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 80)
	_text(Vector2(40, size.y - 20), "FORCE" if not p.blocking else "BLOCKING", 16, Color(0.5, 0.75, 1.0))

# ---------------------------------------------------------------- Harry Potter
func _wand() -> void:
	var gold := Color(1.0, 0.85, 0.45)
	_text(Vector2(0, size.y - 60), "AVADA KEDAVRA", 30, Color(0.35, 1.0, 0.45, 0.85 if p.fire_cd > 0.0 else 0.35), HORIZONTAL_ALIGNMENT_CENTER, size.x)
	# health as a lightning-bolt scar that fades
	var c := Vector2(90, size.y - 120)
	var pts := PackedVector2Array([c + Vector2(10, -50), c + Vector2(-14, -4), c + Vector2(6, -4), c + Vector2(-12, 46), c + Vector2(22, -12), c + Vector2(0, -12), c + Vector2(18, -50)])
	draw_colored_polygon(pts, Color(gold, 0.25 + 0.75 * _hp()))
	_text(c + Vector2(40, 12), str(ceili(p.health)), 36, gold)

# ---------------------------------------------------------------- Duck Hunt
func _duckhunt() -> void:
	var y := size.y - 90
	var black := Color(0, 0, 0, 0.85)
	var green := Color(0.5, 0.85, 0.2)
	# SHOT box
	var sb := Rect2(40, y, 120, 60)
	draw_rect(sb, black)
	draw_rect(sb, green, false, 3.0)
	for i in p.weapon().magazine:
		draw_rect(Rect2(56 + i * 30, y + 10, 10, 22), Color(0.9, 0.6, 0.2) if i < p.ammo else Color(0.2, 0.2, 0.2))
	_text(Vector2(56, y + 52), "SHOT", 16, Color(0.4, 0.8, 1.0), HORIZONTAL_ALIGNMENT_LEFT, -1, false)
	# HIT row: one duck per kill this life
	var hb := Rect2(180, y, 440, 60)
	draw_rect(hb, black)
	draw_rect(hb, green, false, 3.0)
	_text(Vector2(192, y + 38), "HIT", 22, green, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
	for i in 10:
		var c := Vector2(262 + i * 34, y + 30)
		draw_circle(c, 10, Color(1, 0.3, 0.2) if i < p.kills % 11 else Color(1, 1, 1))
	# score
	var scb := Rect2(640, y, 200, 60)
	draw_rect(scb, black)
	draw_rect(scb, green, false, 3.0)
	_text(Vector2(652, y + 30), "%06d" % (p.kills * 500), 24, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, -1, false)
	_text(Vector2(652, y + 54), "SCORE", 16, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, -1, false)

# ---------------------------------------------------------------- Aliens
func _aliens() -> void:
	# the M41A's red LED ammo counter, plus the motion tracker's ping
	var r := Rect2(size.x - 330, size.y - 130, 150, 90)
	draw_rect(r, Color(0.05, 0.02, 0.02, 0.9))
	draw_rect(r, Color(0.3, 0.3, 0.3), false, 3.0)
	_text(r.position + Vector2(0, 72), "%02d" % mini(99, p.ammo), 64, Color(1.0, 0.15, 0.1), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, false)
	var c := Vector2(size.x * 0.5, size.y - 70)
	draw_arc(c, 130, PI * 1.15, PI * 1.85, 40, Color(0.3, 0.9, 1.0, 0.6), 3.0)
	var ping := fmod(t, 1.6) / 1.6
	draw_arc(c, 130 * ping, PI * 1.15, PI * 1.85, 40, Color(0.3, 0.9, 1.0, 0.6 * (1.0 - ping)), 2.0)
	var inv: Transform3D = p.global_transform.affine_inverse()
	var nearest := 999.0
	for e in world.get_entities():
		if e == p or not e.alive:
			continue
		var l: Vector3 = inv * e.global_position
		nearest = minf(nearest, l.length())
		if l.z < 0.0 and l.length() < 30.0:
			var d := Vector2(l.x, l.z) / 30.0 * 130.0
			if d.angle() > PI * 1.15 - TAU and d.length() <= 130.0:
				draw_circle(c + d, 6, Color(0.6, 1.0, 1.0))
	_text(Vector2(size.x * 0.5 - 100, size.y - 20), "%.1f m" % nearest if nearest < 999.0 else "--", 20, Color(0.3, 0.9, 1.0), HORIZONTAL_ALIGNMENT_CENTER, 200)

# ---------------------------------------------------------------- Quake
func _quake() -> void:
	var y := size.y - 20
	var yel := Color(1.0, 0.8, 0.2)
	var red := Color(1.0, 0.2, 0.15)
	_text(Vector2(40, y), str(ceili(p.health)), 64, yel if p.health > 25 else red)
	# face plate next to health: your own character, bloodier as you get hurt
	var plate := Rect2(166, y - 66, 66, 66)
	draw_rect(plate, Color(0.33, 0.27, 0.18))
	_doomguy(plate.get_center(), 30.0)
	draw_rect(plate, Color(0.6, 0.5, 0.3), false, 3.0)
	_text(Vector2(size.x - 640, y), _ammo(), 64, yel, HORIZONTAL_ALIGNMENT_RIGHT, 300)

# ---------------------------------------------------------------- Unreal Tournament
func _ut() -> void:
	var gold := Color(1.0, 0.85, 0.3)
	var blue := Color(0.3, 0.55, 1.0, 0.85)
	var hb := Rect2(32, size.y - 110, 260, 80)
	draw_rect(hb, Color(blue, 0.3))
	draw_rect(hb, blue, false, 3.0)
	draw_line(hb.position + Vector2(20, 40), hb.position + Vector2(50, 40), gold, 10.0)
	draw_line(hb.position + Vector2(35, 25), hb.position + Vector2(35, 55), gold, 10.0)
	_text(hb.position + Vector2(80, 60), str(ceili(p.health)), 52, gold)
	var ab := Rect2(size.x - 600, size.y - 110, 230, 80)
	draw_rect(ab, Color(blue, 0.3))
	draw_rect(ab, blue, false, 3.0)
	_text(ab.position + Vector2(20, 60), _ammo(), 52, gold)
	var spree: int = p.kills % 10
	if spree >= 3:
		_text(Vector2(0, size.y * 0.3), ["", "", "", "KILLING SPREE!", "RAMPAGE!", "DOMINATING!", "UNSTOPPABLE!", "GODLIKE!", "GODLIKE!", "GODLIKE!"][spree], 34, Color(1, 0.3, 0.2, 0.6 + 0.4 * sin(t * 6.0)), HORIZONTAL_ALIGNMENT_CENTER, size.x)

# ---------------------------------------------------------------- Ghostbusters
func _ghostbusters() -> void:
	# pack heat gauge (ammo) + PKE meter blips for nearby "ghosts"
	var r := Rect2(size.x - 360, size.y - 140, 300, 40)
	var heat: float = 1.0 - float(p.ammo) / maxf(1.0, p.weapon().magazine)
	draw_rect(r, Color(0.1, 0.1, 0.1, 0.8))
	draw_rect(Rect2(r.position, Vector2(r.size.x * heat, r.size.y)), Color(1.0, 0.6, 0.1).lerp(Color(1, 0.1, 0.05), heat))
	draw_rect(r, Color(0.8, 0.8, 0.8), false, 2.0)
	_text(r.position + Vector2(0, -8), "PACK HEAT" if p.reload_t <= 0.0 else "VENTING...", 18, Color(1, 0.8, 0.4))
	var pke := Rect2(40, size.y - 160, 90, 130)
	draw_rect(pke, Color(0.15, 0.15, 0.15, 0.85))
	var near := 0.0
	for e in world.get_entities():
		if e != p and e.alive:
			near = maxf(near, 1.0 - e.global_position.distance_to(p.global_position) / 30.0)
	for i in 6:
		var on := near * 6.0 > i
		draw_rect(Rect2(pke.position + Vector2(18, 110 - i * 18), Vector2(54, 12)), Color(1, 0.25, 0.1) if on else Color(0.3, 0.1, 0.05))
	_text(Vector2(40, size.y - 12), "PKE", 18, Color(1, 0.8, 0.4))
	_text(Vector2(140, size.y - 40), str(ceili(p.health)), 36, Color.WHITE)

# ---------------------------------------------------------------- Men in Black
func _mib() -> void:
	var c := Color(0.85, 0.9, 1.0)
	_text(Vector2(40, size.y - 40), "AGENT  %d" % ceili(p.health), 30, c)
	_text(Vector2(size.x - 640, size.y - 40), "HOLD ON TIGHT", 22, Color(0.5, 0.8, 1.0, 0.5 + 0.5 * sin(t * 4.0)), HORIZONTAL_ALIGNMENT_RIGHT, 300)

# ---------------------------------------------------------------- Final Fantasy VII
func _ff7() -> void:
	var r := Rect2(size.x * 0.5 - 330, size.y - 130, 660, 100)
	var top := Color(0.15, 0.2, 0.6, 0.92)
	draw_rect(r, top)
	draw_rect(Rect2(r.position + Vector2(0, r.size.y * 0.5), Vector2(r.size.x, r.size.y * 0.5)), Color(0.05, 0.06, 0.25, 0.92))
	draw_rect(r, Color(0.9, 0.9, 1.0), false, 3.0)
	_text(r.position + Vector2(24, 40), p.display_name.to_upper() if "display_name" in p else "CLOUD", 24, Color.WHITE)
	_text(r.position + Vector2(260, 40), "HP", 20, Color(0.5, 0.8, 1.0))
	_text(r.position + Vector2(300, 40), "%d/ 100" % ceili(p.health), 24, Color.WHITE)
	draw_rect(Rect2(r.position + Vector2(300, 52), Vector2(160, 6)), Color(0.1, 0.1, 0.1))
	draw_rect(Rect2(r.position + Vector2(300, 52), Vector2(160 * _hp(), 6)), Color(0.4, 0.75, 1.0))
	# limit gauge = kill streak
	_text(r.position + Vector2(490, 40), "LIMIT", 18, Color(1.0, 0.6, 0.8))
	draw_rect(Rect2(r.position + Vector2(490, 52), Vector2(140, 6)), Color(0.1, 0.1, 0.1))
	draw_rect(Rect2(r.position + Vector2(490, 52), Vector2(140 * clampf(float(p.kills % 5) / 4.0, 0.0, 1.0), 6)), Color(1.0, 0.4, 0.6))
	_text(r.position + Vector2(24, 88), "ATTACK", 22, Color.WHITE)
