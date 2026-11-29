## The Locker: pick a skin for yourself or any of the bots. The selected skin stands big on the
## left (drag to spin it); the skins are a grid of cards on the right, with a tab per franchise and
## size / gender filters (each card is tagged like "Large Fem"). Small and big skins can be banned
## from random picks. You also set your nameplate here: a title under your name and its colour. The
## card portraits are rendered here the first time and cached in user://thumbs.
## "Wearing" at the top picks who you're dressing: you, or one of the bots (their name and skill
## are edited right there). Saved to user://settings.cfg on the way out.
extends Control

const THUMB_SIZE := Vector2i(150, 200)
const THUMB_VERSION := "v1"
const MAX_SHOWN_HEIGHT := 2.0
const SIZES := ["Any size", "Small", "Normal", "Large"]
const GENDERS := ["Any gender", "Male", "Fem", "Unknown"]

var preview_root: Node3D
var preview_model: CharacterModel
var preview_path := ""
var preview_cam: Camera3D
var skin_name: Label
var skin_cat: Label
var slot_opt: OptionButton
var name_edit: LineEdit
var skill_opt: OptionButton
var skill_row: Control
var grid: GridContainer
var cat_btns: Array = []
var category := "All"           # franchise tab
var size_filter := 0            # SIZES index
var gender_filter := 0          # GENDERS index
var plate_row: Control
var title_edit: LineEdit
var plate_btns: Array = []
var cards := {}                 # path ("random" too) -> Button
var selecting_for := -1         # -1 = you, else bot index
var _spin := 0.0
var _drag := false

# portrait rendering
var _thumb_sv: SubViewport
var _thumb_root: Node3D
var _thumb_queue: Array = []
var _thumb_busy := false
var _thumbs := {}               # path -> Texture2D

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	UiTheme.apply(self)
	Game.ensure_bot_roster(12)
	_build_backdrop()
	_build_preview()
	_build_left()
	_build_grid()
	_build_thumb_renderer()
	_fill_slots()
	_select_slot(-1)
	_fill_grid()

# =============================================================== layout

func _build_backdrop() -> void:
	var bg := TextureRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	var g := Gradient.new()
	g.set_color(0, Color8(58, 64, 50))
	g.set_color(1, Color8(14, 16, 12))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.28, 0.55)
	gt.fill_to = Vector2(0.95, 1.1)
	bg.texture = gt
	add_child(bg)

func _build_preview() -> void:
	var svc := SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	svc.offset_right = 980
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_STOP
	svc.gui_input.connect(_on_preview_input)
	add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.transparent_bg = true
	sv.msaa_3d = Viewport.MSAA_4X
	svc.add_child(sv)
	preview_root = Node3D.new()
	sv.add_child(preview_root)
	preview_cam = Camera3D.new()
	preview_cam.fov = 32
	preview_root.add_child(preview_cam)
	preview_cam.position = Vector3(0, 1.05, 5.2)
	preview_cam.look_at(Vector3(0, 0.95, 0))
	_add_lights(preview_root)
	# a low plinth to stand on
	var plinth := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.55
	cyl.bottom_radius = 0.6
	cyl.height = 0.1
	plinth.mesh = cyl
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color8(34, 38, 30)
	pm.roughness = 0.9
	plinth.material_override = pm
	plinth.position.y = -0.05
	preview_root.add_child(plinth)
	var rim := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.555
	tor.outer_radius = 0.575
	rim.mesh = tor
	var rm := StandardMaterial3D.new()
	rm.albedo_color = UiTheme.ORANGE
	rm.emission_enabled = true
	rm.emission = UiTheme.ORANGE
	rm.emission_energy_multiplier = 0.25
	rim.material_override = rm
	rim.position.y = -0.005
	preview_root.add_child(rim)

func _add_lights(root: Node3D) -> void:
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-30, -35, 0)
	key.light_color = Color(1.0, 0.94, 0.85)
	key.light_energy = 1.15
	key.shadow_enabled = true
	root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15, 160, 0)
	rim.light_color = Color(1.0, 0.68, 0.3)
	rim.light_energy = 1.3
	root.add_child(rim)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.62, 0.56)
	env.ambient_light_energy = 0.75
	we.environment = env
	root.add_child(we)

func _build_left() -> void:
	var top := VBoxContainer.new()
	top.position = Vector2(96, 72)
	top.add_theme_constant_override("separation", 4)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	top.add_child(UiTheme.label("LOCKER", UiTheme.L, Color.WHITE))
	top.add_child(UiTheme.label("PICK A SKIN FOR YOU OR YOUR BOTS", UiTheme.S, UiTheme.ORANGE))

	# the selected skin's name, under the title
	var info := VBoxContainer.new()
	info.position = Vector2(96, 230)
	info.size = Vector2(800, 80)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(info)
	skin_name = UiTheme.label("", UiTheme.M, Color.WHITE)
	info.add_child(skin_name)
	skin_cat = UiTheme.label("", UiTheme.S, UiTheme.TXT_DIM)
	info.add_child(skin_cat)

	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	vb.offset_left = 96
	vb.offset_right = 700
	vb.offset_top = -150
	vb.offset_bottom = -48
	vb.add_theme_constant_override("separation", 4)
	add_child(vb)
	var back := UiTheme.menu_item("SAVE & BACK", _back)
	vb.add_child(back)
	vb.add_child(UiTheme.menu_item("RANDOMIZE ALL BOTS", _randomize_bots))
	back.grab_focus.call_deferred()

func _build_grid() -> void:
	var win := UiTheme.window()
	win.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	win.offset_left = -900
	win.offset_right = -64
	win.offset_top = 64
	win.offset_bottom = -64
	add_child(win)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	win.add_child(vb)
	vb.add_child(UiTheme.title_bar("Skins", _back))

	# who you're dressing, and their details
	var who := HBoxContainer.new()
	who.add_theme_constant_override("separation", 10)
	var wl := UiTheme.label("Wearing", UiTheme.S, UiTheme.TXT, false)
	wl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	who.add_child(wl)
	slot_opt = OptionButton.new()
	slot_opt.custom_minimum_size.x = 260
	slot_opt.item_selected.connect(func(i: int) -> void: _select_slot(i - 1))
	who.add_child(slot_opt)
	var nl := UiTheme.label("Name", UiTheme.S, UiTheme.TXT, false)
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	who.add_child(nl)
	name_edit = LineEdit.new()
	name_edit.max_length = 16
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(_on_name)
	who.add_child(name_edit)
	skill_row = HBoxContainer.new()
	skill_row.add_theme_constant_override("separation", 10)
	var sl := UiTheme.label("Skill", UiTheme.S, UiTheme.TXT, false)
	sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	skill_row.add_child(sl)
	skill_opt = OptionButton.new()
	for s in ["Default", "Easy", "Normal", "Hard"]:
		skill_opt.add_item(s)
	skill_opt.item_selected.connect(func(v: int) -> void:
		if selecting_for >= 0:
			Game.bots[selecting_for]["skill"] = v - 1)
	skill_row.add_child(skill_opt)
	who.add_child(skill_row)
	vb.add_child(who)

	# your nameplate: a title line and its colour (shown over your head and on the scoreboard)
	plate_row = HBoxContainer.new()
	plate_row.add_theme_constant_override("separation", 10)
	var tl := UiTheme.label("Title", UiTheme.S, UiTheme.TXT, false)
	tl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plate_row.add_child(tl)
	title_edit = LineEdit.new()
	title_edit.max_length = 20
	title_edit.placeholder_text = "under your name"
	title_edit.custom_minimum_size.x = 260
	title_edit.text = Game.player_title
	title_edit.text_changed.connect(func(t: String) -> void: Game.player_title = t.strip_edges())
	plate_row.add_child(title_edit)
	var pl := UiTheme.label("Plate", UiTheme.S, UiTheme.TXT, false)
	pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plate_row.add_child(pl)
	for i in Game.PLATE_COLORS.size():
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(30, 30)
		sw.focus_mode = Control.FOCUS_NONE
		sw.toggle_mode = true
		var c: Color = Game.PLATE_COLORS[i]
		sw.add_theme_stylebox_override("normal", UiTheme.frame(c, UiTheme.BEVEL_DARK, 2))
		sw.add_theme_stylebox_override("hover", UiTheme.frame(c, UiTheme.TXT, 2))
		sw.add_theme_stylebox_override("pressed", UiTheme.frame(c, UiTheme.ORANGE, 4))
		sw.add_theme_stylebox_override("hover_pressed", UiTheme.frame(c, UiTheme.ORANGE, 4))
		sw.button_pressed = i == Game.plate_color
		sw.pressed.connect(func() -> void:
			Game.plate_color = i
			for j in plate_btns.size():
				(plate_btns[j] as Button).set_pressed_no_signal(j == i))
		plate_row.add_child(sw)
		plate_btns.append(sw)
	vb.add_child(plate_row)
	vb.add_child(HSeparator.new())

	# a tab per franchise (catalog "franchise"; older entries fall back to their category)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	var bg := ButtonGroup.new()
	var franchises := ["All"]
	for e in Game.catalog():
		var f := Game.char_franchise(e["path"])
		if not franchises.has(f):
			franchises.append(f)
	for c in franchises:
		var b := Button.new()
		b.text = c
		b.toggle_mode = true
		b.button_group = bg
		b.button_pressed = c == category
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			category = c
			_fill_grid())
		tabs.add_child(b)
		cat_btns.append(b)
	vb.add_child(tabs)

	# size / gender filters, and the size bans
	var filt := HBoxContainer.new()
	filt.add_theme_constant_override("separation", 10)
	var so := OptionButton.new()
	for t in SIZES:
		so.add_item(t)
	so.item_selected.connect(func(i: int) -> void:
		size_filter = i
		_fill_grid())
	filt.add_child(so)
	var go := OptionButton.new()
	for t in GENDERS:
		go.add_item(t)
	go.item_selected.connect(func(i: int) -> void:
		gender_filter = i
		_fill_grid())
	filt.add_child(go)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filt.add_child(sp)
	for pair in [["Allow small", "allow_small"], ["Allow big", "allow_big"]]:
		var cb := CheckBox.new()
		cb.text = pair[0]
		cb.tooltip_text = "Off: random picks and bots skip these, and a banned pick is swapped at match start"
		cb.button_pressed = Game.get(pair[1])
		cb.focus_mode = Control.FOCUS_NONE
		var key: String = pair[1]
		cb.toggled.connect(func(v: bool) -> void:
			Game.set(key, v)
			_fill_grid())
		filt.add_child(cb)
	vb.add_child(filt)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)
	grid = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)

# =============================================================== who's being dressed

func _fill_slots() -> void:
	slot_opt.clear()
	slot_opt.add_item("You  (%s)" % Game.player_name)
	for i in Game.bots.size():
		slot_opt.add_item("Bot %d  (%s)" % [i + 1, Game.bots[i].get("name", "?")])
	slot_opt.select(selecting_for + 1)

func _select_slot(i: int) -> void:
	selecting_for = i
	slot_opt.select(i + 1)
	name_edit.text = Game.player_name if i < 0 else String(Game.bots[i].get("name", ""))
	skill_row.visible = i >= 0
	plate_row.visible = i < 0
	if i >= 0:
		skill_opt.selected = int(Game.bots[i].get("skill", -1)) + 1
	_mark_selected()
	_show_preview(Game.resolve_character(_current_choice()) if _current_choice() != "random" else Game.my_character())
	if _current_choice() == "random":
		skin_name.text = "RANDOM"
		skin_cat.text = "A different skin every match"

func _on_name(t: String) -> void:
	if selecting_for < 0:
		Game.player_name = t
		slot_opt.set_item_text(0, "You  (%s)" % t)
	else:
		Game.bots[selecting_for]["name"] = t
		slot_opt.set_item_text(selecting_for + 1, "Bot %d  (%s)" % [selecting_for + 1, t])

func _current_choice() -> String:
	return Game.character if selecting_for < 0 else String(Game.bots[selecting_for].get("character", "random"))

# =============================================================== skin grid

func _fill_grid() -> void:
	for c in grid.get_children():
		c.queue_free()
	cards.clear()
	_add_card("random", "Random", "")
	for e in Game.catalog():
		var p: String = e["path"]
		if category != "All" and Game.char_franchise(p) != category:
			continue
		if size_filter > 0 and Game.char_size(p) != String(SIZES[size_filter]).to_lower():
			continue
		if gender_filter > 0 and Game.char_tag(p).split(" ")[1] != GENDERS[gender_filter]:
			continue
		_add_card(p, e["name"], Game.char_tag(p))
	_mark_selected()

func _add_card(path: String, title: String, cat: String) -> void:
	var b := Button.new()
	b.custom_minimum_size = Vector2(THUMB_SIZE.x, THUMB_SIZE.y + 48)
	var banned := path != "random" and not Game.size_allowed(path)
	b.text = title + "\n" + ("BANNED" if banned else cat)
	b.clip_text = true
	b.tooltip_text = title + ("  (%s)" % cat if cat != "" else "")
	if banned:
		b.modulate = Color(1, 1, 1, 0.45)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.expand_icon = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.BG_DARK, UiTheme.BEVEL_DARK, 2))
	b.add_theme_stylebox_override("hover", UiTheme.frame(UiTheme.BG_DARK.lightened(0.06), UiTheme.TXT_DIM, 2))
	b.add_theme_stylebox_override("pressed", UiTheme.frame(UiTheme.BG_DARK, UiTheme.ORANGE, 3))
	b.add_theme_stylebox_override("hover_pressed", UiTheme.frame(UiTheme.BG_DARK, UiTheme.ORANGE, 3))
	b.toggle_mode = true
	b.pressed.connect(func() -> void: _assign(path))
	grid.add_child(b)
	cards[path] = b
	if path == "random":
		b.icon = _random_icon()
	elif _thumbs.has(path):
		b.icon = _thumbs[path]
	else:
		var cached := _load_thumb(path)
		if cached:
			_thumbs[path] = cached
			b.icon = cached
		elif not _thumb_queue.has(path):
			_thumb_queue.append(path)

func _mark_selected() -> void:
	var c := _current_choice()
	for p in cards:
		(cards[p] as Button).set_pressed_no_signal(p == c)

func _assign(path: String) -> void:
	if selecting_for < 0:
		Game.character = path
	else:
		Game.bots[selecting_for]["character"] = path
	_mark_selected()
	_show_preview(Game.resolve_character(path) if path != "random" else Game.my_character())
	if path == "random":
		skin_name.text = "RANDOM"
		skin_cat.text = "A different skin every match"

func _random_icon() -> Texture2D:
	var img := Image.create(THUMB_SIZE.x, THUMB_SIZE.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# a chunky pixel "?"
	var q := ["..####..", ".##..##.", "......##", ".....##.", "....##..", "...##...", "...##...", "........", "...##...", "...##..."]
	var px := 12
	var ox := (THUMB_SIZE.x - 8 * px) / 2
	var oy := (THUMB_SIZE.y - q.size() * px) / 2
	for y in q.size():
		for x in 8:
			if q[y][x] == "#":
				img.fill_rect(Rect2i(ox + x * px, oy + y * px, px, px), UiTheme.ORANGE)
	return ImageTexture.create_from_image(img)

# =============================================================== preview

func _show_preview(path: String) -> void:
	for e in Game.catalog():
		if e["path"] == path:
			skin_name.text = String(e["name"]).to_upper()
			skin_cat.text = "%s  -  %s" % [Game.char_franchise(path), Game.char_tag(path)]
	if path == preview_path:
		return
	preview_path = path
	if preview_model:
		preview_model.queue_free()
	preview_model = CharacterModel.new()
	preview_root.add_child(preview_model)
	preview_model.setup(path)
	preview_model.rotation.y = PI + _spin
	_fit(preview_model)

## Giants (bigfoot, bears) are shrunk to fit the frame; the head bone gives the real height.
func _fit(cm: CharacterModel) -> void:
	var sk := cm.skeleton
	if sk == null:
		return
	var top := 0.0
	for i in sk.get_bone_count():
		var n := sk.get_bone_name(i).to_lower()
		if n.contains("head") and not n.contains("end") and not n.contains("top"):
			top = maxf(top, (sk.global_transform * sk.get_bone_global_pose(i)).origin.y - cm.global_position.y)
	top += 0.12
	if top > MAX_SHOWN_HEIGHT:
		cm.scale = Vector3.ONE * (MAX_SHOWN_HEIGHT / top)

func _on_preview_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_drag = (e as InputEventMouseButton).pressed
	elif e is InputEventMouseMotion and _drag:
		_spin += (e as InputEventMouseMotion).relative.x * 0.01

func _process(delta: float) -> void:
	if not _drag:
		_spin += delta * 0.25
	if preview_model:
		preview_model.rotation.y = PI + _spin
		preview_model.update_locomotion(Vector3.ZERO, true, false, false)
	if not _thumb_busy and not _thumb_queue.is_empty():
		_render_thumb(_thumb_queue.pop_front())

func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k and k.pressed and k.keycode == KEY_ESCAPE:
		_back()

# =============================================================== card portraits

func _build_thumb_renderer() -> void:
	_thumb_sv = SubViewport.new()
	_thumb_sv.size = THUMB_SIZE * 2
	_thumb_sv.own_world_3d = true
	_thumb_sv.transparent_bg = true
	_thumb_sv.msaa_3d = Viewport.MSAA_4X
	_thumb_sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_thumb_sv)
	_thumb_root = Node3D.new()
	_thumb_sv.add_child(_thumb_root)
	var cam := Camera3D.new()
	cam.fov = 30
	_thumb_root.add_child(cam)
	cam.position = Vector3(0, 1.2, 4.4)
	cam.look_at(Vector3(0, 0.95, 0))
	_add_lights(_thumb_root)

func _thumb_file(path: String) -> String:
	return "user://thumbs/%s_%s.png" % [(path + THUMB_VERSION).md5_text(), path.get_file().get_basename().validate_filename()]

func _load_thumb(path: String) -> Texture2D:
	var f := _thumb_file(path)
	if not FileAccess.file_exists(f):
		return null
	var img := Image.load_from_file(f)
	return ImageTexture.create_from_image(img) if img else null

## Pose the skin alone in a little stage, snap it, cache it, hand it to its card.
func _render_thumb(path: String) -> void:
	_thumb_busy = true
	var cm := CharacterModel.new()
	_thumb_root.add_child(cm)
	cm.setup(path)
	cm.rotation.y = PI - 0.35
	for i in 3:
		await get_tree().process_frame
		if not is_instance_valid(cm):
			_thumb_busy = false
			return
		cm.update_locomotion(Vector3.ZERO, true, false, false)
	_fit(cm)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_instance_valid(_thumb_sv):
		return
	var img := _thumb_sv.get_texture().get_image()
	img.resize(THUMB_SIZE.x, THUMB_SIZE.y, Image.INTERPOLATE_BILINEAR)
	DirAccess.make_dir_recursive_absolute("user://thumbs")
	img.save_png(_thumb_file(path))
	var tex := ImageTexture.create_from_image(img)
	_thumbs[path] = tex
	if cards.has(path) and is_instance_valid(cards[path]):
		(cards[path] as Button).icon = tex
	cm.queue_free()
	_thumb_busy = false

# =============================================================== bots / leave

func _randomize_bots() -> void:
	for b in Game.bots:
		b["character"] = Game.random_character()
	if selecting_for >= 0:
		_select_slot(selecting_for)

func _back() -> void:
	Game.player_name = Game.player_name.strip_edges() if Game.player_name.strip_edges() != "" else "Player"
	Game.save_settings()
	get_tree().change_scene_to_file("res://scenes/menu.tscn")
