## Main menu. You (and your party) stand in a random map (sunset backdrop if none loads); the menu is on the right, PLAY
## bottom right with the match setup above it, party invite + EDIT (customize) under the players.
## PLAY: alone = offline vs bots; party leader = host the match and take the party in;
## party member = waits for the leader (or joins their match if they're already in one).
extends Control

const CustomMap := preload("res://scripts/custom_map.gd")
const ACCENT := Color8(255, 168, 32)
const SLOT_GAP := 1.05
const SLOT_ORDER := [0, -1, 1, -2, 2, -3, 3, -4]
const MAX_SHOWN_HEIGHT := 2.0

var f_big: FontVariation      # (same pixel font; kept for older call sites)
var f_ui: FontVariation       # GNU Unifont, no anti-aliasing
var party_list: VBoxContainer # names in the party box, bottom right
var menu_rows: Array = []     # the main menu's buttons, top to bottom
var setup_box: Control        # map / bots, under PLAY
var desc_label: Label         # bottom bar: what the selected item does
var _cam_base := Transform3D()
var _t := 0.0

var bg: ColorRect
var sv: SubViewport
var cam: Camera3D
var stage: Node3D
var rig: Node3D               # camera + players; placed somewhere open in the backdrop map
var backdrop_map: Node3D
var backdrop_path := ""
var _backdrop_token := 0
var _backdrop_t := -1.0      # counts down after a map change, then the backdrop follows
var _fill: DirectionalLight3D
var _stage_lights: Array = []
var tags: Control
var models := {}              # roster key -> {"node": CharacterModel, "path": String, "tag": Label}

var name_edit: LineEdit
var map_label: Label
var bots_label: Label
var nade_label: Label
var play_btn: Button
var play_hint: Label
var invite_label: Label
var toast: Label
var party_panel: PanelContainer
var party_body: VBoxContainer
var settings_panel: PanelContainer
var join_edit: LineEdit

# settings
var skill_opt: OptionButton
var ramp_check: CheckBox
var audio_opt: OptionButton
var audio_devices: Array = []
var port_edit: LineEdit

var maps: Array = []
var map_i := 0
var _toast_tw: Tween
var _party_started := false

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.play_music("menu")
	_fonts()
	maps = Game.list_maps()
	for i in maps.size():
		if maps[i]["path"] == Game.map_path:
			map_i = i

	_build_backdrop()
	_build_stage()
	_load_backdrop_map.call_deferred()
	_build_top()
	_build_party_bar()
	_build_right_menu()
	_build_party_panel()
	_build_settings()
	toast = _label("", f_ui, S, Color.WHITE)
	toast.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	toast.offset_left = 96
	toast.offset_right = 1000
	toast.offset_top = -96
	toast.offset_bottom = -64
	add_child(toast)

	# (in a party, the host leaving the match is just the party coming back here)
	if Game.last_error != "" and not (Game.party.is_member() and Game.last_error.begins_with("Lost connection")):
		_toast(Game.last_error, true)
	Game.last_error = ""
	Game.party.changed.connect(on_party_changed)
	Game.party.message.connect(_toast)
	Game.party.on_menu()
	on_party_changed()

	if Game.autotest != "":
		match Game.autotest:
			"solo": _play_solo.call_deferred()
			"host": _host.call_deferred()
			"join": _join.call_deferred()
	match Game.party_test:
		"host": Game.party.open()
		"join": Game.party.join(Game.join_ip)
	_focus_menu.call_deferred()

# =============================================================== look
# Half-Life / CS 1.6 style: a pixel font (GNU Unifont, crisp at multiples of 16 px), the menu as a
# plain list on the left that lights up Half-Life orange, and Steam-era olive windows with bevelled
# buttons for the dialogs. The map behind is shown as-is, the players stand right of centre.

const S := UiTheme.S
const M := UiTheme.M
const L := UiTheme.L
const BG := UiTheme.BG
const BG_DARK := UiTheme.BG_DARK
const TXT := UiTheme.TXT
const TXT_DIM := UiTheme.TXT_DIM
const ORANGE := UiTheme.ORANGE
const SEL := UiTheme.SEL

func _fonts() -> void:
	f_ui = UiTheme.font()
	f_big = f_ui
	UiTheme.apply(self)

func _bevel(fill: Color, sunken: bool) -> StyleBoxTexture:
	return UiTheme.bevel(fill, sunken)

func _flat(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_content_margin_all(4)
	return sb

func _box(fill: Color, border: Color, bw: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_content_margin_all(10)
	return sb

func _label(text: String, font: Font, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	var sh := 2 if size <= S else 4
	l.add_theme_constant_override("shadow_offset_x", sh)
	l.add_theme_constant_override("shadow_offset_y", sh)
	return l

## A main-menu item (orange + arrow when selected), from the shared theme.
func _row_button(text: String, size: int, cb: Callable, desc: String = "") -> Button:
	var b := UiTheme.menu_item(text, cb, size)
	b.set_meta("desc", desc)
	return b

## Small flat text button (the < > steppers).
func _text_button(text: String, size: int, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", f_ui)
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(cb)
	return b

## A Steam-era window: olive panel with a bevel, a title and a close button.
func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := _bevel(BG, false)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 18
	p.add_theme_stylebox_override("panel", sb)
	return p

func _build_backdrop() -> void:
	# only seen if no map loads
	bg = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/menu_bg.gdshader")
	mat.set_shader_parameter("sky_top", Color(0.05, 0.06, 0.05))
	mat.set_shader_parameter("sky_mid", Color(0.16, 0.17, 0.13))
	mat.set_shader_parameter("sky_low", Color(0.42, 0.36, 0.24))
	mat.set_shader_parameter("sun_hi", Color(0.95, 0.75, 0.4))
	mat.set_shader_parameter("sun_lo", Color(0.8, 0.45, 0.15))
	mat.set_shader_parameter("sun_radius", 0.1)
	mat.set_shader_parameter("sun_pos", Vector2(0.7, 0.5))
	mat.set_shader_parameter("land", Color(0.05, 0.05, 0.04))
	mat.set_shader_parameter("floor_col", Color(0.14, 0.12, 0.09))
	bg.material = mat
	add_child(bg)

func _build_stage() -> void:
	var svc := SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svc.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(svc)
	sv = SubViewport.new()
	sv.transparent_bg = true
	sv.own_world_3d = true
	sv.msaa_3d = Viewport.MSAA_4X
	svc.add_child(sv)
	stage = Node3D.new()
	sv.add_child(stage)
	rig = Node3D.new()
	stage.add_child(rig)
	cam = Camera3D.new()
	cam.fov = 40
	rig.add_child(cam)
	# the camera sits left of the players so they stand right of centre, clear of the menu
	cam.position = Vector3(-1.25, 1.25, 4.9)
	cam.look_at(Vector3(-1.25, 1.0, 0))
	_cam_base = cam.transform
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-25, -30, 0)
	key.light_color = Color(1.0, 0.93, 0.82)
	stage.add_child(key)
	_stage_lights.append(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 180, 0)
	rim.light_color = Color(1.0, 0.7, 0.4)
	rim.light_energy = 1.2
	stage.add_child(rim)
	_stage_lights.append(rim)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.55, 0.5)
	env.ambient_light_energy = 0.7
	we.environment = env
	stage.add_child(we)
	_stage_lights.append(we)
	# shade down the left so the menu reads over any map, and a soft vignette
	var vig := ColorRect.new()
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vmat := ShaderMaterial.new()
	vmat.shader = preload("res://shaders/vignette.gdshader")
	vmat.set_shader_parameter("strength", 0.6)
	vmat.set_shader_parameter("inner", 0.35)
	vig.material = vmat
	add_child(vig)
	vig.visible = false
	vig.add_to_group("menu_shade")
	var shade := TextureRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 1050
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.8))
	g.set_color(1, Color(0, 0, 0, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	shade.texture = gt
	add_child(shade)
	tags = Control.new()
	tags.set_anchors_preset(Control.PRESET_FULL_RECT)
	tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tags)

func _build_top() -> void:
	var logo := VBoxContainer.new()
	logo.position = Vector2(96, 96)
	logo.add_theme_constant_override("separation", 4)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(logo)
	logo.add_child(_label("ULTIMATE GUN GAME", f_ui, L, Color.WHITE))
	logo.add_child(_label("WEAPONS FROM ALL ACROSS FICTION", f_ui, S, ORANGE))

	# your name, top right
	var tr := HBoxContainer.new()
	tr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tr.offset_left = -560
	tr.offset_right = -64
	tr.offset_top = 56
	tr.offset_bottom = 100
	tr.alignment = BoxContainer.ALIGNMENT_END
	tr.add_theme_constant_override("separation", 12)
	add_child(tr)
	var nl := _label("Name", f_ui, S, TXT_DIM)
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tr.add_child(nl)
	name_edit = LineEdit.new()
	name_edit.text = Game.player_name
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(300, 44)
	name_edit.add_theme_font_size_override("font_size", M)
	name_edit.tooltip_text = "Your name"
	name_edit.text_submitted.connect(func(_t: String) -> void: _save_name(); name_edit.release_focus())
	name_edit.focus_exited.connect(_save_name)
	tr.add_child(name_edit)

func _spacer_w(w: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.x = w
	return c

## The menu: a plain list down the left, the match setup tucked under PLAY.
func _build_right_menu() -> void:
	var vb := VBoxContainer.new()
	vb.position = Vector2(96, 330)
	vb.add_theme_constant_override("separation", 6)
	add_child(vb)
	play_btn = _row_button("PLAY", M, _on_play)
	vb.add_child(play_btn)
	_build_play(vb)
	menu_rows = [play_btn]
	for it in [["PARTY", func() -> void: _show_panel(party_panel)],
			["LOCKER", _customize],
			["MAP EDITOR", _editor],
			["ANIMATION EDITOR", _anim_editor],
			["OPTIONS", func() -> void: _show_panel(settings_panel)],
			["QUIT", func() -> void: get_tree().quit()]]:
		var b := _row_button(it[0], M, it[1])
		vb.add_child(b)
		menu_rows.append(b)

## Under PLAY: map and bots, and a line saying what PLAY does right now.
func _build_play(parent: VBoxContainer) -> void:
	setup_box = VBoxContainer.new()
	setup_box.add_theme_constant_override("separation", 6)
	var setup := HBoxContainer.new()
	setup.add_theme_constant_override("separation", 6)
	setup.add_child(_spacer_w(28))
	var ml := _label("Map", f_ui, S, TXT_DIM)
	ml.custom_minimum_size.x = 48
	setup.add_child(ml)
	setup.add_child(_arrow("<", func() -> void: _step_map(-1)))
	map_label = _label("", f_ui, S, Color.WHITE)
	map_label.custom_minimum_size.x = 150
	map_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	setup.add_child(map_label)
	setup.add_child(_arrow(">", func() -> void: _step_map(1)))
	setup.add_child(_spacer_w(20))
	setup.add_child(_label("Bots", f_ui, S, TXT_DIM))
	setup.add_child(_arrow("<", func() -> void: _step_bots(-1)))
	bots_label = _label("", f_ui, S, Color.WHITE)
	bots_label.custom_minimum_size.x = 36
	bots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	setup.add_child(bots_label)
	setup.add_child(_arrow(">", func() -> void: _step_bots(1)))
	setup.add_child(_spacer_w(20))
	setup.add_child(_label("Grenade", f_ui, S, TXT_DIM))
	setup.add_child(_arrow("<", func() -> void: _step_nade(-1)))
	nade_label = _label("", f_ui, S, Color.WHITE)
	nade_label.custom_minimum_size.x = 96
	nade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	setup.add_child(nade_label)
	setup.add_child(_arrow(">", func() -> void: _step_nade(1)))
	setup_box.add_child(setup)
	var hint_row := HBoxContainer.new()
	hint_row.add_child(_spacer_w(28))
	play_hint = _label("", f_ui, S, TXT_DIM)
	hint_row.add_child(play_hint)
	setup_box.add_child(hint_row)
	setup_box.add_child(_spacer_w(0))
	parent.add_child(setup_box)
	_refresh_setup()

func _arrow(text: String, cb: Callable) -> Button:
	var b := _text_button(text, S, cb)
	b.custom_minimum_size = Vector2(28, 26)
	b.add_theme_stylebox_override("normal", _bevel(BG, false))
	return b

## Bottom right: your party, Steam-friends style.
func _build_party_bar() -> void:
	var box := _panel()
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	box.offset_left = -380
	box.offset_right = -64
	box.offset_top = -64
	box.offset_bottom = -64
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(box)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	box.add_child(vb)
	var top := HBoxContainer.new()
	invite_label = _label("", f_ui, S, TXT)
	invite_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	invite_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(invite_label)
	var plus := Button.new()
	plus.text = "Invite..."
	plus.focus_mode = Control.FOCUS_NONE
	plus.tooltip_text = "Party: invite friends or join theirs"
	plus.pressed.connect(func() -> void: _show_panel(party_panel))
	top.add_child(plus)
	vb.add_child(top)
	party_list = VBoxContainer.new()
	party_list.add_theme_constant_override("separation", 2)
	vb.add_child(party_list)

func _describe(text: String) -> void:
	if desc_label:
		desc_label.text = text

func _build_party_panel() -> void:
	party_panel = _panel()
	party_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	party_panel.offset_left = -300
	party_panel.offset_right = 300
	party_panel.offset_top = -140
	party_panel.offset_bottom = -140
	party_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	party_panel.visible = false
	add_child(party_panel)
	party_body = VBoxContainer.new()
	party_body.add_theme_constant_override("separation", 12)
	party_panel.add_child(party_body)

## Options: the shared window (Game / Audio / Keys), same as in the pause menu.
func _build_settings() -> void:
	settings_panel = OptionsWindow.create(false)
	settings_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	settings_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	settings_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	settings_panel.closed.connect(_focus_menu)
	add_child(settings_panel)

## Window title bar: title on the left, a little bevelled x on the right.
func _panel_title(text: String, panel: Control) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var t := _label(text, f_ui, S, Color.WHITE)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(t)
	var x := Button.new()
	x.text = "x"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(26, 24)
	x.pressed.connect(func() -> void: _close_panels())
	hb.add_child(x)
	return hb

func _row(text: String, ctrl: Control) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var l := _label(text, f_ui, S, TXT)
	l.custom_minimum_size.x = 170
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ctrl)
	return hb

func _show_panel(p: Control) -> void:
	for o in [party_panel, settings_panel]:
		if o != p:
			o.visible = false
	p.visible = not p.visible
	if p == settings_panel and p.visible:
		(settings_panel as OptionsWindow).open()
	if p == party_panel:
		_fill_party_panel()
	if not p.visible:
		_focus_menu()

func _close_panels() -> void:
	party_panel.visible = false
	if settings_panel.visible:
		(settings_panel as OptionsWindow).close()
	_focus_menu()

func _focus_menu() -> void:
	for b in menu_rows:
		if not b.disabled:
			b.grab_focus()
			return

func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k and k.pressed and k.keycode == KEY_ESCAPE:
		_close_panels()

# =============================================================== party

## Party roster / role changed (also tells Party this scene is the menu).
func on_party_changed() -> void:
	var p := Game.party
	invite_label.text = "Party  %d/%d" % [p.size(), Party.MAX_MEMBERS] if p.role != Party.Role.NONE \
		else "No party"
	for c in party_list.get_children():
		c.queue_free()
	if p.role != Party.Role.NONE and p.in_lobby:
		for id in _roster_ids():
			var m: Dictionary = p.members[id]
			party_list.add_child(_label(("★ " if int(id) == 1 else "• ") + String(m.get("name", "?")), f_ui, S, Color.WHITE if int(id) == 1 else TXT))
	_refresh_play()
	_sync_models()
	if party_panel.visible:
		_fill_party_panel()

func _fill_party_panel() -> void:
	for c in party_body.get_children():
		c.queue_free()
	var p := Game.party
	match p.role:
		Party.Role.NONE:
			party_body.add_child(_panel_title("Party", party_panel))
			var intro := _label("Open a party and your friends can join you. When you hit PLAY, everyone goes into the same match.", f_ui, S, TXT)
			intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			party_body.add_child(intro)
			var open := Button.new()
			open.text = "Open a party"
			open.custom_minimum_size.y = 36
			open.pressed.connect(func() -> void: _apply(); Game.party.open())
			party_body.add_child(open)
			party_body.add_child(HSeparator.new())
			party_body.add_child(_label("Join a friend's party", f_ui, S, ORANGE))
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 6)
			join_edit = LineEdit.new()
			join_edit.text = Game.join_ip
			join_edit.placeholder_text = "Their IP address"
			join_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			join_edit.text_submitted.connect(func(_t: String) -> void: _join_party())
			hb.add_child(join_edit)
			var jb := Button.new()
			jb.text = "Join"
			jb.custom_minimum_size.x = 90
			jb.pressed.connect(_join_party)
			hb.add_child(jb)
			party_body.add_child(hb)
		Party.Role.LEADER:
			party_body.add_child(_panel_title("Your party", party_panel))
			party_body.add_child(_label("Friends join with this address:", f_ui, S, TXT))
			var addr := Party.share_address() + ("" if Game.port == Game.DEFAULT_PORT else ":%d" % Game.port)
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 6)
			var ae := LineEdit.new()
			ae.text = addr
			ae.editable = false
			ae.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ae.add_theme_font_size_override("font_size", M)
			hb.add_child(ae)
			var cp := Button.new()
			cp.text = "Copy"
			cp.custom_minimum_size.x = 90
			cp.pressed.connect(func() -> void:
				DisplayServer.clipboard_set(addr)
				_toast("Copied %s" % addr, false))
			hb.add_child(cp)
			party_body.add_child(hb)
			var note := _label("Over the internet they need your public IP, and port %d forwarded." % Game.port, f_ui, S, TXT_DIM)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			party_body.add_child(note)
			party_body.add_child(HSeparator.new())
			_member_list()
			var lb := Button.new()
			lb.text = "Close party"
			lb.pressed.connect(func() -> void: Game.party.leave())
			var lr := HBoxContainer.new()
			lr.alignment = BoxContainer.ALIGNMENT_END
			lr.add_child(lb)
			party_body.add_child(lr)
		Party.Role.MEMBER:
			var leader: String = p.members.get(1, {}).get("name", "")
			party_body.add_child(_panel_title(("%s's party" % leader) if leader != "" else "Joining...", party_panel))
			_member_list()
			var lb := Button.new()
			lb.text = "Leave party"
			lb.pressed.connect(func() -> void: Game.party.leave())
			var lr := HBoxContainer.new()
			lr.alignment = BoxContainer.ALIGNMENT_END
			lr.add_child(lb)
			party_body.add_child(lr)

func _member_list() -> void:
	for id in _roster_ids():
		var m: Dictionary = Game.party.members[id]
		var t := ("★ " if int(id) == 1 else "• ") + String(m.get("name", "?")) + \
			("  (you)" if int(id) == multiplayer.get_unique_id() else "")
		party_body.add_child(_label(t, f_ui, S, Color.WHITE))

func _join_party() -> void:
	var t := join_edit.text.strip_edges()
	if t == "":
		_toast("Type your friend's IP address", true)
		return
	_apply()
	if t.contains(":") and t.count(":") == 1:
		var parts := t.split(":")
		t = parts[0]
		if parts[1].is_valid_int():
			Game.port = int(parts[1])
	Game.join_ip = t
	Game.save_settings()
	Game.party.join(t)

## Roster in display order: you first (centre), then everyone else.
func _roster_ids() -> Array:
	var ids: Array = Game.party.members.keys()
	var me := multiplayer.get_unique_id() if Game.party.in_lobby else -1
	ids.sort_custom(func(a, b) -> bool:
		if int(a) == me: return true
		if int(b) == me: return false
		return int(a) < int(b))
	return ids

# =============================================================== players on stage

## One character per party member (just you when there's no party), you in the middle.
func _sync_models() -> void:
	var roster := []   # [key, name, character, leader]
	var p := Game.party
	if p.role == Party.Role.NONE or p.members.is_empty() or not p.in_lobby:
		roster.append(["me", Game.player_name, Game.my_character(), false])
	else:
		for id in _roster_ids():
			var m: Dictionary = p.members[id]
			roster.append([str(id), String(m.get("name", "?")), String(m.get("character", "")), int(id) == 1])
	var keep := {}
	for i in roster.size():
		var r: Array = roster[i]
		var key: String = r[0]
		keep[key] = true
		var path: String = r[2] if r[2] != "" else Game.resolve_character("random")
		var slot: Dictionary = models.get(key, {})
		if slot.is_empty() or slot["path"] != path:
			if not slot.is_empty():
				slot["node"].queue_free()
				slot["tag"].queue_free()
			var cm := CharacterModel.new()
			rig.add_child(cm)
			cm.setup(path)
			cm.add_child(_blob_shadow())
			var tag := _label("", f_ui, S, Color.WHITE)
			tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			tag.custom_minimum_size.x = 300
			tags.add_child(tag)
			slot = {"node": cm, "path": path, "tag": tag}
			models[key] = slot
		var x: float = SLOT_ORDER[mini(i, SLOT_ORDER.size() - 1)] * SLOT_GAP
		var node: Node3D = slot["node"]
		node.position = Vector3(x, _floor_at(x, -absf(x) * 0.35), -absf(x) * 0.35)
		# face the camera, turned a touch toward the middle
		node.rotation.y = PI - x * 0.12
		slot["tag"].text = ("★ " if r[3] else "") + String(r[1])
	for key in models.keys():
		if not keep.has(key):
			models[key]["node"].queue_free()
			models[key]["tag"].queue_free()
			models.erase(key)

# =============================================================== backdrop map

## Built-in maps only (custom ones can be half-built); the test yard is a blockout, skip it.
func _backdrop_choices() -> Array:
	var out := []
	for m in maps:
		if not bool(m.get("custom", false)) and not String(m["path"]).get_file().begins_with("test"):
			out.append(m["path"])
	return out

## The map you've picked stands behind the menu (built-in maps lit the way the game lights them,
## your own maps with their own lighting); change the map and the backdrop follows. The party
## stands at one of its spots with open floor, room for the camera and a long view behind.
func _load_backdrop_map(path: String = "") -> void:
	if Game.autotest != "":
		return
	if path == "":
		path = String(maps[map_i]["path"]) if not maps.is_empty() else ""
	if OS.has_environment("GG_MENU_MAP"):
		path = OS.get_environment("GG_MENU_MAP")
	_backdrop_token += 1
	var token := _backdrop_token
	var m: Node3D = null
	if Game.is_custom_map(path):
		if FileAccess.file_exists(path):
			m = CustomMap.build(path)
	elif path != "" and ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		m = ps.instantiate() as Node3D if ps else null
	if m == null or token != _backdrop_token:
		if m:
			m.free()
		return
	_clear_backdrop()
	backdrop_map = m
	backdrop_path = path
	stage.add_child(m)
	if not Game.is_custom_map(path):
		MapLighting.apply(m)
	# the map brings its own sky and sun
	for n in _stage_lights:
		n.queue_free()
	_stage_lights.clear()
	# a soft light on the players' faces so they read against the map
	if _fill == null:
		_fill = DirectionalLight3D.new()
		_fill.light_energy = 0.35
		_fill.shadow_enabled = false
		rig.add_child(_fill)
		_fill.rotation_degrees = Vector3(-20, 0, 0)
	cam.current = true
	# collision shapes need a physics frame before rays see them
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_instance_valid(m) or token != _backdrop_token:
		return
	var spot := _pick_spot(m)
	if OS.has_environment("GG_MENU_MAP"):
		print("[menu] map %s spot %s" % [path, spot])
	if spot.is_empty():
		# nowhere good to stand: the sunset instead
		_clear_backdrop()
		return
	var d: Vector3 = spot["dir"]
	rig.global_transform = Transform3D(Basis.looking_at(-d, Vector3.UP), spot["pos"])
	sv.transparent_bg = false
	bg.visible = false
	for n in get_tree().get_nodes_in_group("menu_shade"):
		n.visible = true
	for key in models:
		models[key]["node"].queue_free()
		models[key]["tag"].queue_free()
	models.clear()
	_sync_models()

## Drop the current backdrop map (back to the sunset until the next one is in).
func _clear_backdrop() -> void:
	if backdrop_map and is_instance_valid(backdrop_map):
		backdrop_map.queue_free()
	backdrop_map = null
	backdrop_path = ""
	sv.transparent_bg = true
	bg.visible = true
	for n in get_tree().get_nodes_in_group("menu_shade"):
		n.visible = false
	rig.transform = Transform3D()

func _space() -> PhysicsDirectSpaceState3D:
	return rig.get_world_3d().direct_space_state

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return _space().intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))

## How far you can see from `from` along `dir` (capped).
func _free(from: Vector3, dir: Vector3, cap: float) -> float:
	var h := _ray(from, from + dir * cap)
	return cap if h.is_empty() else from.distance_to(h["position"])

func _pick_spot(m: Node3D) -> Dictionary:
	# places people actually play: spawn / patrol markers where a map has them, and the spots its
	# physics props start on (every map has those, and they sit on the floor of the play areas)
	var pts: Array = []
	for g in ["spawn_point", "patrol_point", "physics_prop"]:
		for n in get_tree().get_nodes_in_group(g):
			if m.is_ancestor_of(n):
				pts.append((n as Node3D).global_position)
	if pts.is_empty():
		return {}
	pts.shuffle()
	var best := {}
	var best_score := -1.0
	if OS.has_environment("GG_MENU_MAP"):
		print("[menu] %d candidate points, first %s" % [pts.size(), pts[0]])
	for p in pts.slice(0, 16):
		var down := _ray(p + Vector3(0, 1.5, 0), p + Vector3(0, -4, 0))
		if down.is_empty():
			continue
		var floor_p: Vector3 = down["position"]
		if (down["normal"] as Vector3).y < 0.8:
			continue
		var eye := floor_p + Vector3(0, 1.3, 0)
		# headroom: not wedged under a low ceiling
		if _free(floor_p + Vector3(0, 0.2, 0), Vector3.UP, 2.6) < 2.5:
			continue
		for k in 12:
			var d := Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 12.0)
			var to_cam := _free(eye, d, 9.0)
			if to_cam < 5.4:
				continue
			var side := Vector3.UP.cross(d).normalized()
			var room := minf(_free(eye, side, 3.0), _free(eye, -side, 3.0))
			if room < 1.4:
				continue
			# level ground under the camera and across the row of players
			if not _level(floor_p, floor_p + d * 4.7, 0.5) or not _level(floor_p, floor_p + side * 1.1, 0.25) \
					or not _level(floor_p, floor_p - side * 1.1, 0.25):
				continue
			var view := _free(eye, -d, 40.0)
			var score := view + room * 2.0 + to_cam
			if score > best_score:
				best_score = score
				best = {"pos": floor_p, "dir": d}
	return best

## Is the floor at `at` about as high as at `base` (and is there floor at all)?
func _level(base: Vector3, at: Vector3, tol: float) -> bool:
	var h := _ray(at + Vector3(0, 1.0, 0), at + Vector3(0, -1.5, 0))
	return not h.is_empty() and absf((h["position"] as Vector3).y - base.y) <= tol

## Floor height under a slot (local x, z on the rig), so nobody floats or sinks on a slope.
func _floor_at(x: float, z: float) -> float:
	if backdrop_map == null or not rig.is_inside_tree():
		return 0.0
	var gp := rig.global_transform * Vector3(x, 0, z)
	var h := _ray(gp + Vector3(0, 1.2, 0), gp + Vector3(0, -2.0, 0))
	return 0.0 if h.is_empty() else (rig.global_transform.affine_inverse() * h["position"]).y

func _shrink() -> float:
	return float((sv.get_parent() as SubViewportContainer).stretch_shrink)

## Height of a character model, from its skeleton's head bone (skinned mesh bounds aren't
## reliable). Models differ: a bear or a bigfoot isn't a person.
func _model_height(cm: CharacterModel) -> float:
	var sk := cm.skeleton
	if sk == null:
		return 1.85
	var top := 0.0
	for i in sk.get_bone_count():
		var n := sk.get_bone_name(i).to_lower()
		if n.contains("head") and not n.contains("end") and not n.contains("top"):
			top = maxf(top, (sk.global_transform * sk.get_bone_global_pose(i)).origin.y - cm.global_position.y)
	if top <= 0.0:
		for i in sk.get_bone_count():
			top = maxf(top, (sk.global_transform * sk.get_bone_global_pose(i)).origin.y - cm.global_position.y)
		return top if top > 0.5 else 1.85
	return top + 0.12

## Soft round shadow on the floor under someone.
func _blob_shadow() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.3, 0.8)
	q.orientation = PlaneMesh.FACE_Y
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.55))
	g.set_color(1, Color(0, 0, 0, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = gt
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	q.material = mat
	mi.mesh = q
	mi.position.y = 0.01
	return mi

func _process(delta: float) -> void:
	(bg.material as ShaderMaterial).set_shader_parameter("aspect", size.x / maxf(1.0, size.y))
	if _backdrop_t > 0.0:
		_backdrop_t -= delta
		if _backdrop_t <= 0.0 and not maps.is_empty() and String(maps[map_i]["path"]) != backdrop_path:
			_load_backdrop_map(String(maps[map_i]["path"]))
	# a slow drift, like the old menus' flyovers
	_t += delta
	cam.transform = _cam_base * Transform3D(Basis(Vector3.UP, sin(_t * 0.13) * 0.06) * Basis(Vector3.RIGHT, sin(_t * 0.09) * 0.015), Vector3.ZERO)
	for key in models:
		var slot: Dictionary = models[key]
		var cm: CharacterModel = slot["node"]
		cm.update_locomotion(Vector3.ZERO, true, false, false)
		var tag: Label = slot["tag"]
		if not slot.has("h") and cm.skeleton:
			# giants are shrunk to fit the shot (here only, not in the game)
			var h := _model_height(cm)
			if h > MAX_SHOWN_HEIGHT:
				cm.scale = Vector3.ONE * (MAX_SHOWN_HEIGHT / h)
			slot["h"] = h
		var top := cm.global_position + Vector3(0, float(slot.get("h", 1.85)) * cm.scale.y + 0.05, 0)
		tag.visible = not cam.is_position_behind(top)
		# (the 3D view is rendered shrunk: scale its pixel position back up)
		tag.position = cam.unproject_position(top) * _shrink() - Vector2(tag.custom_minimum_size.x / 2.0, 30)
	if Game.party_test == "host" and not _party_started and Game.party.is_leader() and Game.party.size() >= Game.party_size:
		_party_started = true
		print("[party] %d in the party: starting" % Game.party.size())
		get_tree().create_timer(3.0).timeout.connect(func() -> void:
			if OS.has_environment("GG_MENU_SHOT"):
				get_viewport().get_texture().get_image().save_png(OS.get_environment("GG_MENU_SHOT"))
			_on_play())

# =============================================================== play / setup

func _refresh_setup() -> void:
	map_label.text = String(maps[map_i]["name"]).to_upper() if not maps.is_empty() else "-"
	bots_label.text = str(Game.bot_count)
	nade_label.text = Game.grenade.to_upper() if Game.grenade_choice else "RANDOM"
	nade_label.tooltip_text = "" if Game.grenade_choice else "Grenade choice is off (Options > Match)"

func _step_map(d: int) -> void:
	if maps.is_empty():
		return
	map_i = wrapi(map_i + d, 0, maps.size())
	_apply()
	_refresh_setup()
	# the backdrop follows once you stop clicking through maps
	_backdrop_t = 0.45

const NADES := ["random", "frag", "plasma"]
func _step_nade(d: int) -> void:
	if not Game.grenade_choice:
		return
	Game.grenade = NADES[wrapi(NADES.find(Game.grenade) + d, 0, NADES.size())]
	Game.save_settings()
	_refresh_setup()

func _step_bots(d: int) -> void:
	Game.bot_count = clampi(Game.bot_count + d, 0, 12)
	_apply()
	_refresh_setup()

func _refresh_play() -> void:
	var p := Game.party
	play_btn.disabled = false
	var desc := ""
	match p.role:
		Party.Role.NONE:
			play_btn.text = "PLAY"
			desc = "Play offline against bots. Open a party to play with friends."
		Party.Role.LEADER:
			play_btn.text = "PLAY"
			desc = ("Host a match: your party of %d comes with you." % p.size()) if p.size() > 1 \
				else "Host a match. Friends can still join it."
		Party.Role.MEMBER:
			if p.leader_in_match:
				play_btn.text = "JOIN MATCH"
				desc = "Your party is already playing: jump in."
			else:
				play_btn.text = "READY"
				play_btn.disabled = true
				desc = "The party leader picks the map and starts the match."
	play_hint.text = desc
	play_btn.set_meta("desc", desc)
	if play_btn.has_focus() or (desc_label and desc_label.text == ""):
		_describe(desc)
	# the leader / solo player picks the match; members don't
	setup_box.visible = p.role != Party.Role.MEMBER

func _on_play() -> void:
	_apply()
	match Game.party.role:
		Party.Role.NONE:
			_play_solo()
		Party.Role.LEADER:
			Game.party.start_match()
		Party.Role.MEMBER:
			if Game.party.leader_in_match:
				Game.party.join_match()

func _toast(text: String, err: bool) -> void:
	toast.text = text
	toast.add_theme_color_override("font_color", Color(1, 0.45, 0.4) if err else Color.WHITE)
	toast.modulate.a = 1.0
	if _toast_tw:
		_toast_tw.kill()
	_toast_tw = create_tween()
	_toast_tw.tween_interval(5.0)
	_toast_tw.tween_property(toast, "modulate:a", 0.0, 0.8)

func _save_name() -> void:
	var n := name_edit.text.strip_edges()
	Game.player_name = n if n != "" else "Player"
	name_edit.text = Game.player_name
	Game.save_settings()
	Game.party.refresh_me()
	_sync_models()

## "plughw:CARD=Generic,DEV=0;HD-Audio Generic, ALCS1200A Analog\nHardware device..." -> the
## readable part, so the list is usable.
func _device_label(d: String) -> String:
	var s := d.split("\n")[0]
	if s.contains(";"):
		s = s.split(";")[1]
	return s.strip_edges()

func _pick_device(i: int) -> void:
	if i < 0 or i >= audio_devices.size():
		return
	Game.audio_device = audio_devices[i]
	AudioServer.set_output_device(Game.audio_device)
	Game.save_settings()
	Sfx.play(self, "heavy", Vector3.ZERO, 1.0, true, 0.0)

func _apply() -> void:
	var n := name_edit.text.strip_edges()
	Game.player_name = n if n != "" else "Player"
	if not maps.is_empty():
		Game.map_path = maps[map_i]["path"]
	Game.save_settings()

func _play_solo() -> void:
	_apply()
	Game.mode = "solo"
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _host() -> void:
	_apply()
	Game.mode = "host"
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _join() -> void:
	_apply()
	Game.mode = "join"
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _customize() -> void:
	_apply()
	get_tree().change_scene_to_file("res://scenes/customize.tscn")

func _anim_editor() -> void:
	_apply()
	get_tree().change_scene_to_file("res://scenes/anim_editor.tscn")

func _editor() -> void:
	_apply()
	get_tree().change_scene_to_file("res://scenes/map_editor.tscn")
