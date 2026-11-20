## In-match HUD: crosshair, health, weapon/ladder, killfeed, scoreboard (Tab), pause menu (Esc),
## scope overlay, damage flash, grenade / sword-battery / gravity-gun readouts.
extends CanvasLayer

var world: Node
var root: Control
var crosshair: Control
var hp_label: Label
var hp_fill: ColorRect
var weapon_label: Label
var ammo_label: Label
var level_label: Label
var next_label: Label
var extra_label: Label
var leader_label: Label
var feed: VBoxContainer
var center_label: Label
var center_t := 0.0
var banner_label: Label
var banner_t := 0.0
var dmg_rect: ColorRect
var dmg_a := 0.0
var board: PanelContainer
var board_grid: GridContainer
var board_t := 0.0
var pause_panel: PanelContainer
var paused := false

class Crosshair extends Control:
	var gap := 6.0
	var hit_t := 0.0
	var show_cross := true
	var locked := false
	var dot_only := false
	func _draw() -> void:
		var c := (size / 2.0).floor()
		var col := Color(1, 0.25, 0.25, 0.95) if locked else Color(1, 1, 1, 0.9)
		var sh := Color(0, 0, 0, 0.6)
		if show_cross:
			if dot_only:
				draw_circle(c, 3.0, sh)
				draw_circle(c, 2.0, col)
			else:
				var g := floorf(gap)
				for r in [Rect2(c.x - g - 10, c.y - 1, 10, 2), Rect2(c.x + g, c.y - 1, 10, 2),
						Rect2(c.x - 1, c.y - g - 10, 2, 10), Rect2(c.x - 1, c.y + g, 2, 10)]:
					draw_rect(Rect2(r.position + Vector2(1, 1), r.size), sh)
					draw_rect(r, col)
				draw_rect(Rect2(c - Vector2(1, 1), Vector2(2, 2)), col)
		if hit_t > 0.0:
			var hc := Color(1, 1, 1, clampf(hit_t * 6.0, 0.0, 1.0))
			for s in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				draw_line(c + s * 6.0, c + s * 14.0, hc, 2.0)

func _ready() -> void:
	layer = 2
	# corner vignette, under the HUD so it never draws over the crosshair or menus
	var vig := ColorRect.new()
	vig.name = "Vignette"
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vmat := ShaderMaterial.new()
	vmat.shader = preload("res://shaders/vignette.gdshader")
	vig.material = vmat
	add_child(vig)
	# dither + grain over the 3D view only (under the HUD), so gradients never read as smooth
	var grit := ColorRect.new()
	grit.name = "Grit"
	grit.set_anchors_preset(Control.PRESET_FULL_RECT)
	grit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gmat := ShaderMaterial.new()
	gmat.shader = preload("res://shaders/grit.gdshader")
	grit.material = gmat
	add_child(grit)
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := Theme.new()
	th.default_font_size = 22
	root.theme = th
	add_child(root)

	dmg_rect = ColorRect.new()
	dmg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	dmg_rect.color = Color(0.8, 0, 0, 0)
	dmg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dmg_rect)

	crosshair = Crosshair.new()
	crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair)

	# bottom-left: health
	hp_label = _label(26, HORIZONTAL_ALIGNMENT_LEFT)
	_place(hp_label, Control.PRESET_BOTTOM_LEFT, Vector2(32, -96), Vector2(300, 34))
	var hp_bg := ColorRect.new()
	hp_bg.color = Color(0, 0, 0, 0.55)
	_place(hp_bg, Control.PRESET_BOTTOM_LEFT, Vector2(32, -58), Vector2(260, 16))
	root.add_child(hp_bg)
	hp_fill = ColorRect.new()
	hp_fill.color = Color(0.3, 0.9, 0.35)
	_place(hp_fill, Control.PRESET_BOTTOM_LEFT, Vector2(34, -56), Vector2(256, 12))
	root.add_child(hp_fill)

	# bottom-right: weapon block
	level_label = _label(22, HORIZONTAL_ALIGNMENT_RIGHT, Color(1, 0.8, 0.3))
	_place(level_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-560, -190), Vector2(530, 30))
	weapon_label = _label(30, HORIZONTAL_ALIGNMENT_RIGHT)
	_place(weapon_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-560, -160), Vector2(530, 40))
	ammo_label = _label(44, HORIZONTAL_ALIGNMENT_RIGHT)
	_place(ammo_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-560, -120), Vector2(530, 56))
	extra_label = _label(20, HORIZONTAL_ALIGNMENT_RIGHT, Color(0.6, 0.85, 1.0))
	_place(extra_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-560, -66), Vector2(530, 28))
	next_label = _label(18, HORIZONTAL_ALIGNMENT_RIGHT, Color(0.75, 0.75, 0.8))
	_place(next_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-560, -38), Vector2(530, 26))

	leader_label = _label(20, HORIZONTAL_ALIGNMENT_LEFT, Color(0.85, 0.85, 0.9))
	_place(leader_label, Control.PRESET_TOP_LEFT, Vector2(28, 20), Vector2(700, 30))

	feed = VBoxContainer.new()
	feed.add_theme_constant_override("separation", 2)
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_place(feed, Control.PRESET_TOP_RIGHT, Vector2(-720, 20), Vector2(690, 240))
	root.add_child(feed)

	center_label = _label(44, HORIZONTAL_ALIGNMENT_CENTER, Color(1, 0.9, 0.85))
	_place(center_label, Control.PRESET_CENTER, Vector2(-700, -200), Vector2(1400, 120))
	banner_label = _label(28, HORIZONTAL_ALIGNMENT_CENTER, Color(1, 0.85, 0.2))
	_place(banner_label, Control.PRESET_CENTER, Vector2(-500, 90), Vector2(1000, 40))

	_build_board()
	_build_pause()

func _label(size: int, align := HORIZONTAL_ALIGNMENT_LEFT, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(l)
	return l

func _place(c: Control, preset: int, offset: Vector2, size: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = offset.x
	c.offset_top = offset.y
	c.offset_right = offset.x + size.x
	c.offset_bottom = offset.y + size.y

func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.08, 0.88)
	sb.border_color = Color(1, 0.6, 0.15)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(18)
	return sb

func _build_board() -> void:
	board = PanelContainer.new()
	board.add_theme_stylebox_override("panel", _panel_style())
	board.visible = false
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(board, Control.PRESET_CENTER, Vector2(-450, -300), Vector2(900, 0))
	root.add_child(board)
	board_grid = GridContainer.new()
	board_grid.columns = 5
	board_grid.add_theme_constant_override("h_separation", 34)
	board_grid.add_theme_constant_override("v_separation", 4)
	board.add_child(board_grid)

func _build_pause() -> void:
	pause_panel = PanelContainer.new()
	pause_panel.add_theme_stylebox_override("panel", _panel_style())
	pause_panel.visible = false
	_place(pause_panel, Control.PRESET_CENTER, Vector2(-220, -170), Vector2(440, 0))
	root.add_child(pause_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	pause_panel.add_child(vb)
	var t := Label.new()
	t.text = "PAUSED"
	t.add_theme_font_size_override("font_size", 34)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var resume := Button.new()
	resume.text = "Resume"
	resume.pressed.connect(toggle_pause)
	vb.add_child(resume)
	var sl := Label.new()
	sl.text = "Mouse sensitivity"
	vb.add_child(sl)
	var slider := HSlider.new()
	slider.min_value = 0.0005
	slider.max_value = 0.008
	slider.step = 0.0001
	slider.value = Game.mouse_sens
	slider.value_changed.connect(func(v: float) -> void:
		Game.mouse_sens = v
		Game.save_settings())
	vb.add_child(slider)
	var fl := Label.new()
	fl.text = "Field of view"
	vb.add_child(fl)
	var fov := HSlider.new()
	fov.min_value = 60
	fov.max_value = 110
	fov.step = 1
	fov.value = Game.fov
	fov.value_changed.connect(func(v: float) -> void:
		Game.fov = v
		Game.save_settings())
	vb.add_child(fov)
	var leave := Button.new()
	leave.text = "Leave Match"
	leave.pressed.connect(func() -> void: world.leave())
	vb.add_child(leave)

func is_paused() -> bool:
	return paused

func toggle_pause() -> void:
	paused = not paused
	pause_panel.visible = paused
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED

func center_message(text: String, time: float) -> void:
	center_label.text = text
	center_t = time

func banner(text: String) -> void:
	banner_label.text = text
	banner_t = 2.0

func hitmarker() -> void:
	crosshair.hit_t = 0.18

func damage_flash() -> void:
	dmg_a = 0.35

func add_feed(text: String, col := Color(0.88, 0.88, 0.92)) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_size_override("font_size", 19)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 5)
	feed.add_child(l)
	while feed.get_child_count() > 7:
		var old := feed.get_child(0)
		feed.remove_child(old)
		old.queue_free()
	get_tree().create_timer(6.0).timeout.connect(_expire_feed.bind(l.get_instance_id()))

func _expire_feed(id: int) -> void:
	var o := instance_from_id(id)
	if o is Node and is_instance_valid(o):
		(o as Node).queue_free()

func add_kill(killer: String, victim: String, wname: String, headshot: bool, humiliation: bool) -> void:
	var text := ""
	if killer == "" or killer == victim:
		text = "%s  [%s]" % [victim, wname] if wname != "World" else "%s died" % victim
	else:
		text = "%s  [%s%s]  %s" % [killer, wname, " HS" if headshot else "", victim]
	var col := Color(0.88, 0.88, 0.92)
	var lp: Node = world.local_player
	if lp and (killer == lp.display_name or victim == lp.display_name):
		col = Color(1, 0.8, 0.3)
	if humiliation:
		col = Color(1, 0.4, 0.4)
	add_feed(text, col)

func _process(delta: float) -> void:
	center_t -= delta
	center_label.visible = center_t > 0.0
	banner_t -= delta
	banner_label.visible = banner_t > 0.0
	dmg_a = move_toward(dmg_a, 0.0, delta * 0.8)
	crosshair.hit_t = maxf(0.0, crosshair.hit_t - delta)

	var p: Node = world.local_player
	var has_p := p != null and is_instance_valid(p)
	for n in [hp_label, weapon_label, ammo_label, level_label, next_label, extra_label]:
		n.visible = has_p
	var low_hp := 0.0
	if has_p:
		var w: WeaponData = p.weapon()
		var n := Weapons.count()
		hp_label.text = "HP  %d" % ceili(p.health)
		hp_fill.size.x = 256.0 * clampf(p.health / 100.0, 0.0, 1.0)
		hp_fill.color = Color(0.3, 0.9, 0.35) if p.health > 40 else Color(0.95, 0.3, 0.2)
		low_hp = clampf((50.0 - p.health) / 50.0, 0.0, 1.0) * 0.25 if p.alive else 0.0
		weapon_label.text = w.display_name.to_upper()
		extra_label.text = ""
		match w.behavior:
			"melee":
				ammo_label.text = "MELEE"
				if w.lunge_range > 0.0:
					extra_label.text = "BATTERY %d%%" % ceili(p.battery)
			"grenade":
				ammo_label.text = "x%d" % p.grenades
				extra_label.text = "LMB throw"
			"gravity":
				ammo_label.text = "HOLDING" if p.grav_holding else "READY"
				extra_label.text = "LMB punt / launch    RMB pick up / drop"
			_:
				if p.reload_t > 0.0:
					ammo_label.text = "RELOADING"
				else:
					ammo_label.text = "%d / %d" % [p.ammo, w.magazine]
				if w.behavior == "needler":
					extra_label.text = "%d needles = supercombine" % w.supercombine_count
		level_label.text = "GUN %d / %d" % [p.level + 1, n]
		if p.level + 1 < n:
			next_label.text = "NEXT: %s" % Weapons.get_weapon(p.level + 1).display_name.to_upper()
		else:
			next_label.text = "FINAL WEAPON — GET A KILL TO WIN"
		crosshair.show_cross = p.alive and p.ads_blend < 0.5
		crosshair.dot_only = w.behavior == "melee" or w.behavior == "grenade"
		crosshair.locked = (w.behavior == "needler" or w.lunge_range > 0.0) and p.alive and p._lock_target(40.0 if w.behavior == "needler" else w.lunge_range, 10.0) != null
		var spread := w.spread * (1.0 + Vector2(p.velocity.x, p.velocity.z).length() / 10.0)
		crosshair.gap = clampf(4.0 + spread * 4.0, 4.0, 40.0)
	else:
		crosshair.show_cross = false
	dmg_rect.color.a = maxf(dmg_a, low_hp)
	crosshair.queue_redraw()

	var leader: Node = null
	for e in world.get_entities():
		if leader == null or e.level > leader.level or (e.level == leader.level and e.kills > leader.kills):
			leader = e
	leader_label.text = "LEADER: %s  (GUN %d)" % [leader.display_name, leader.level + 1] if leader else ""

	board.visible = Input.is_action_pressed("scoreboard") or world.match_over
	if board.visible:
		board_t -= delta
		if board_t <= 0.0:
			board_t = 0.3
			_refresh_board()

func _refresh_board() -> void:
	for c in board_grid.get_children():
		c.queue_free()
	for h in ["NAME", "GUN", "K", "D", "WEAPON"]:
		_cell(h, Color(1, 0.75, 0.3))
	var list: Array = world.get_entities()
	list.sort_custom(func(a, b) -> bool: return a.level > b.level or (a.level == b.level and a.kills > b.kills))
	for e in list:
		var col := Color(1, 0.9, 0.5) if e == world.local_player else Color(0.9, 0.9, 0.95)
		_cell(e.display_name + ("  [BOT]" if e.is_bot else ""), col)
		_cell(str(e.level + 1), col)
		_cell(str(e.kills), col)
		_cell(str(e.deaths), col)
		_cell(e.weapon().display_name, col)

func _cell(text: String, col: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", col)
	board_grid.add_child(l)
