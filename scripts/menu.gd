## Main menu. You (and your party) stand in a random map (sunset backdrop if none loads); the menu is on the right, PLAY
## bottom right with the match setup above it, party invite + EDIT (customize) under the players.
## PLAY: alone = offline vs bots; party leader = host the match and take the party in;
## party member = waits for the leader (or joins their match if they're already in one).
extends Control

const ACCENT := Color(1.0, 0.8, 0.2)
const PANEL_BG := Color(0.07, 0.02, 0.05, 0.88)
const SLOT_GAP := 1.05
const SLOT_ORDER := [0, -1, 1, -2, 2, -3, 3, -4]
const MAX_SHOWN_HEIGHT := 2.0

var f_big: FontVariation      # Anton, slanted
var f_ui: FontVariation       # Roboto, condensed semibold

var bg: ColorRect
var sv: SubViewport
var cam: Camera3D
var stage: Node3D
var rig: Node3D               # camera + players; placed somewhere open in the backdrop map
var backdrop_map: Node3D
var _stage_lights: Array = []
var tags: Control
var models := {}              # roster key -> {"node": CharacterModel, "path": String, "tag": Label}

var name_edit: LineEdit
var map_label: Label
var bots_label: Label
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
	_build_right_menu()
	_build_play()
	_build_party_bar()
	_build_party_panel()
	_build_settings()
	toast = _label("", f_ui, 22, Color.WHITE)
	toast.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	toast.position = Vector2(48, -70)
	toast.offset_left = 48
	toast.offset_top = -70
	toast.offset_bottom = -40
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

# =============================================================== look

func _fonts() -> void:
	f_big = FontVariation.new()
	f_big.base_font = load("res://assets/fonts/Anton-Regular.ttf")
	# slanted like an italic (x leans with height)
	f_big.variation_transform = Transform2D(Vector2(1, 0.2), Vector2(0, 1), Vector2.ZERO)
	f_ui = FontVariation.new()
	f_ui.base_font = load("res://assets/fonts/Roboto-Variable.ttf")
	var ts := TextServerManager.get_primary_interface()
	f_ui.variation_opentype = {ts.name_to_tag("wdth"): 80.0, ts.name_to_tag("wght"): 600.0}
	var th := Theme.new()
	th.default_font = f_ui
	th.default_font_size = 22
	# dark translucent inputs / dropdowns / buttons inside panels
	for t in ["LineEdit", "OptionButton", "Button"]:
		th.set_stylebox("normal", t, _box(Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.25)))
		th.set_stylebox("hover", t, _box(Color(1, 1, 1, 0.14), ACCENT))
		th.set_stylebox("pressed", t, _box(Color(1, 1, 1, 0.2), ACCENT))
		th.set_stylebox("focus", t, _box(Color(0, 0, 0, 0), ACCENT))
	th.set_stylebox("read_only", "LineEdit", _box(Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.12)))
	th.set_color("font_hover_color", "Button", ACCENT)
	theme = th

func _box(fill: Color, border: Color, bw: int = 2) -> StyleBoxFlat:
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
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.35))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l

## A big slanted text button with no box: white, accent on hover.
func _text_button(text: String, size: int, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", f_big)
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", ACCENT)
	b.add_theme_color_override("font_pressed_color", ACCENT.darkened(0.2))
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.35))
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.25))
	b.add_theme_constant_override("outline_size", 4)
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.pressed.connect(cb)
	return b

func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := _box(PANEL_BG, ACCENT, 0)
	sb.border_width_top = 4
	sb.set_content_margin_all(28)
	p.add_theme_stylebox_override("panel", sb)
	return p

func _build_backdrop() -> void:
	bg = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/menu_bg.gdshader")
	bg.material = mat
	add_child(bg)

func _build_stage() -> void:
	var svc := SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	cam.fov = 36
	rig.add_child(cam)
	cam.position = Vector3(0, 1.15, 4.7)
	cam.look_at(Vector3(0, 0.98, 0))
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-25, -30, 0)
	key.light_color = Color(1.0, 0.9, 0.88)
	key.light_energy = 1.1
	stage.add_child(key)
	_stage_lights.append(key)
	# the sun behind them: a pink rim on every silhouette
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 180, 0)
	rim.light_color = Color(1.0, 0.35, 0.5)
	rim.light_energy = 2.2
	stage.add_child(rim)
	_stage_lights.append(rim)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.45, 0.55)
	env.ambient_light_energy = 0.7
	we.environment = env
	stage.add_child(we)
	_stage_lights.append(we)
	# over the map: darker edges (like the match view) and shade behind the menu text
	var vig := ColorRect.new()
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vmat := ShaderMaterial.new()
	vmat.shader = preload("res://shaders/vignette.gdshader")
	vmat.set_shader_parameter("strength", 0.75)
	vmat.set_shader_parameter("inner", 0.3)
	vig.material = vmat
	add_child(vig)
	for side in [[Control.PRESET_RIGHT_WIDE, -900.0, Vector2(0, 0), Vector2(1, 0)],
			[Control.PRESET_BOTTOM_WIDE, -320.0, Vector2(0, 0), Vector2(0, 1)],
			[Control.PRESET_TOP_WIDE, 200.0, Vector2(0, 1), Vector2(0, 0)]]:
		var shade := TextureRect.new()
		shade.set_anchors_and_offsets_preset(side[0])
		if side[0] == Control.PRESET_RIGHT_WIDE:
			shade.offset_left = side[1]
		elif side[0] == Control.PRESET_BOTTOM_WIDE:
			shade.offset_top = side[1]
		else:
			shade.offset_bottom = side[1]
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shade.stretch_mode = TextureRect.STRETCH_SCALE
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0))
		g.set_color(1, Color(0, 0, 0, 0.55))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill_from = side[2]
		gt.fill_to = side[3]
		shade.texture = gt
		shade.visible = false
		shade.add_to_group("menu_shade")
		add_child(shade)
	vig.visible = false
	vig.add_to_group("menu_shade")
	tags = Control.new()
	tags.set_anchors_preset(Control.PRESET_FULL_RECT)
	tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tags)

func _build_top() -> void:
	var logo := VBoxContainer.new()
	logo.position = Vector2(56, 34)
	logo.add_theme_constant_override("separation", -6)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(logo)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var bar := ColorRect.new()
	bar.color = ACCENT
	bar.custom_minimum_size = Vector2(10, 0)
	row.add_child(bar)
	row.add_child(_label("ULTIMATE GUN GAME", f_big, 56, Color.WHITE))
	logo.add_child(row)
	var sub := _label("WEAPONS FROM ALL ACROSS FICTION", f_ui, 18, Color(1, 1, 1, 0.75))
	sub.position.x = 24
	var subrow := HBoxContainer.new()
	subrow.add_child(_spacer_w(26))
	subrow.add_child(sub)
	logo.add_child(subrow)

	# your name, top right: click and type
	var tr := HBoxContainer.new()
	tr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tr.offset_left = -470
	tr.offset_right = -56
	tr.offset_top = 40
	tr.offset_bottom = 92
	tr.alignment = BoxContainer.ALIGNMENT_END
	tr.add_theme_constant_override("separation", 10)
	add_child(tr)
	name_edit = LineEdit.new()
	name_edit.text = Game.player_name
	name_edit.max_length = 16
	name_edit.custom_minimum_size = Vector2(300, 52)
	name_edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	name_edit.add_theme_font_override("font", f_big)
	name_edit.add_theme_font_size_override("font_size", 28)
	name_edit.tooltip_text = "Your name"
	var nb := _box(Color(0, 0, 0, 0.35), Color(1, 1, 1, 0), 0)
	nb.border_width_bottom = 3
	nb.border_color = ACCENT
	name_edit.add_theme_stylebox_override("normal", nb)
	name_edit.text_submitted.connect(func(_t: String) -> void: _save_name(); name_edit.release_focus())
	name_edit.focus_exited.connect(_save_name)
	tr.add_child(name_edit)

func _spacer_w(w: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.x = w
	return c

func _build_right_menu() -> void:
	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	vb.offset_left = -620
	vb.offset_right = -56
	vb.offset_top = -330
	vb.offset_bottom = 60
	vb.alignment = BoxContainer.ALIGNMENT_BEGIN
	vb.add_theme_constant_override("separation", -10)
	add_child(vb)
	for it in [["CUSTOMIZE", _customize], ["MAP EDITOR", _editor], ["ANIMATION EDITOR", _anim_editor],
			["SETTINGS", func() -> void: _show_panel(settings_panel)], ["QUIT", func() -> void: get_tree().quit()]]:
		vb.add_child(_text_button(it[0], 60, it[1]))

func _build_play() -> void:
	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	vb.offset_left = -760
	vb.offset_right = -56
	vb.offset_top = -330
	vb.offset_bottom = -40
	vb.alignment = BoxContainer.ALIGNMENT_END
	vb.add_theme_constant_override("separation", -4)
	add_child(vb)
	# match setup: map and bots
	var setup := HBoxContainer.new()
	setup.alignment = BoxContainer.ALIGNMENT_END
	setup.add_theme_constant_override("separation", 6)
	setup.add_child(_label("MAP", f_ui, 20, Color(1, 1, 1, 0.7)))
	setup.add_child(_arrow("<", func() -> void: _step_map(-1)))
	map_label = _label("", f_big, 32, Color.WHITE)
	map_label.custom_minimum_size.x = 170
	map_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	setup.add_child(map_label)
	setup.add_child(_arrow(">", func() -> void: _step_map(1)))
	setup.add_child(_spacer_w(26))
	setup.add_child(_label("BOTS", f_ui, 20, Color(1, 1, 1, 0.7)))
	setup.add_child(_arrow("<", func() -> void: _step_bots(-1)))
	bots_label = _label("", f_big, 32, Color.WHITE)
	bots_label.custom_minimum_size.x = 44
	bots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	setup.add_child(bots_label)
	setup.add_child(_arrow(">", func() -> void: _step_bots(1)))
	vb.add_child(setup)
	play_hint = _label("", f_ui, 20, Color(1, 1, 1, 0.8))
	play_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vb.add_child(play_hint)
	play_btn = _text_button("PLAY", 170, _on_play)
	vb.add_child(play_btn)
	_refresh_setup()

func _arrow(text: String, cb: Callable) -> Button:
	var b := _text_button(text, 34, cb)
	b.custom_minimum_size.x = 34
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	return b

func _build_party_bar() -> void:
	var vb := VBoxContainer.new()
	vb.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	vb.offset_left = -220
	vb.offset_right = 220
	vb.offset_top = -210
	vb.offset_bottom = -40
	vb.alignment = BoxContainer.ALIGNMENT_END
	vb.add_theme_constant_override("separation", 10)
	add_child(vb)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	invite_label = _label("", f_big, 28, Color.WHITE)
	row.add_child(invite_label)
	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(48, 48)
	plus.focus_mode = Control.FOCUS_NONE
	plus.tooltip_text = "Party: invite friends or join theirs"
	plus.add_theme_font_override("font", f_ui)
	plus.add_theme_font_size_override("font_size", 38)
	plus.add_theme_stylebox_override("normal", _box(Color(0, 0, 0, 0.35), Color(1, 1, 1, 0.85)))
	plus.add_theme_stylebox_override("hover", _box(Color(0, 0, 0, 0.5), ACCENT))
	plus.add_theme_stylebox_override("pressed", _box(Color(0, 0, 0, 0.6), ACCENT))
	plus.pressed.connect(func() -> void: _show_panel(party_panel))
	row.add_child(plus)
	vb.add_child(row)
	var edit := Button.new()
	edit.text = "EDIT"
	edit.custom_minimum_size = Vector2(240, 52)
	edit.focus_mode = Control.FOCUS_NONE
	edit.tooltip_text = "Pick your character and set up the bots"
	edit.add_theme_font_override("font", f_big)
	edit.add_theme_font_size_override("font_size", 26)
	edit.add_theme_color_override("font_color", Color(0.12, 0.05, 0.05))
	edit.add_theme_color_override("font_hover_color", Color(0.12, 0.05, 0.05))
	edit.add_theme_color_override("font_pressed_color", Color(0.12, 0.05, 0.05))
	edit.add_theme_stylebox_override("normal", _box(ACCENT, ACCENT, 0))
	edit.add_theme_stylebox_override("hover", _box(ACCENT.lightened(0.25), ACCENT, 0))
	edit.add_theme_stylebox_override("pressed", _box(ACCENT.darkened(0.15), ACCENT, 0))
	edit.pressed.connect(_customize)
	var er := HBoxContainer.new()
	er.alignment = BoxContainer.ALIGNMENT_CENTER
	er.add_child(edit)
	vb.add_child(er)

func _build_party_panel() -> void:
	party_panel = _panel()
	party_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	party_panel.offset_left = -330
	party_panel.offset_right = 330
	party_panel.offset_top = -620
	party_panel.offset_bottom = -230
	party_panel.visible = false
	add_child(party_panel)
	party_body = VBoxContainer.new()
	party_body.add_theme_constant_override("separation", 12)
	party_panel.add_child(party_body)

func _build_settings() -> void:
	settings_panel = _panel()
	settings_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	settings_panel.offset_left = -400
	settings_panel.offset_right = 400
	settings_panel.offset_top = -380
	settings_panel.offset_bottom = 380
	settings_panel.visible = false
	add_child(settings_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	settings_panel.add_child(vb)
	vb.add_child(_panel_title("SETTINGS", settings_panel))
	skill_opt = OptionButton.new()
	for s in ["Easy", "Normal", "Hard"]:
		skill_opt.add_item(s)
	skill_opt.selected = Game.bot_skill
	skill_opt.item_selected.connect(func(_i: int) -> void: _apply())
	vb.add_child(_row("Bot skill", skill_opt))
	ramp_check = CheckBox.new()
	ramp_check.text = "Bots get harder as the match goes on"
	ramp_check.button_pressed = Game.difficulty_ramp
	ramp_check.toggled.connect(func(_v: bool) -> void: _apply())
	vb.add_child(_row("Difficulty ramp", ramp_check))
	audio_devices = AudioServer.get_output_device_list()
	audio_opt = OptionButton.new()
	for d in audio_devices:
		audio_opt.add_item(_device_label(d))
	audio_opt.selected = maxi(audio_devices.find(Game.audio_device), 0)
	audio_opt.item_selected.connect(_pick_device)
	audio_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var aud := HBoxContainer.new()
	aud.add_child(audio_opt)
	var test := Button.new()
	test.text = "TEST"
	test.pressed.connect(func() -> void: Sfx.play(self, "heavy", Vector3.ZERO, 1.0, true, 0.0))
	aud.add_child(test)
	vb.add_child(_row("Audio out", aud))
	var vol := HSlider.new()
	vol.min_value = -30
	vol.max_value = 6
	vol.step = 1
	vol.value = Game.audio_db
	vol.value_changed.connect(func(v: float) -> void:
		Game.audio_db = v
		AudioServer.set_bus_volume_db(0, v)
		Game.save_settings())
	vb.add_child(_row("Volume", vol))
	var mus := HSlider.new()
	mus.min_value = -40
	mus.max_value = 0
	mus.step = 1
	mus.value = Game.music_db
	mus.value_changed.connect(func(v: float) -> void:
		Game.set_music_volume(v)
		Game.save_settings())
	vb.add_child(_row("Music (far left = off)", mus))
	port_edit = LineEdit.new()
	port_edit.text = str(Game.port)
	port_edit.tooltip_text = "Port for parties and matches (everyone in a party uses the leader's)"
	port_edit.text_changed.connect(func(_t: String) -> void: _apply())
	vb.add_child(_row("Network port", port_edit))
	vb.add_child(_label("CONTROLS", f_big, 26, ACCENT))
	var help := _label("WASD move   SHIFT sprint   CTRL crouch   SPACE jump\nLMB fire   RMB aim / grab   R reload   V melee   G grenade   F flashlight\nTAB scores   ESC menu", f_ui, 19, Color(1, 1, 1, 0.8))
	vb.add_child(help)

func _panel_title(text: String, panel: Control) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var t := _label(text, f_big, 40, Color.WHITE)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(t)
	var x := _text_button("✕", 30, func() -> void: panel.visible = false)
	x.add_theme_font_override("font", f_ui)
	hb.add_child(x)
	return hb

func _row(text: String, ctrl: Control) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var l := _label(text, f_ui, 22, Color(1, 1, 1, 0.85))
	l.custom_minimum_size.x = 230
	hb.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ctrl)
	return hb

func _show_panel(p: Control) -> void:
	for o in [party_panel, settings_panel]:
		if o != p:
			o.visible = false
	p.visible = not p.visible
	if p == party_panel:
		_fill_party_panel()

func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k and k.pressed and k.keycode == KEY_ESCAPE:
		party_panel.visible = false
		settings_panel.visible = false

# =============================================================== party

## Party roster / role changed (also tells Party this scene is the menu).
func on_party_changed() -> void:
	var p := Game.party
	invite_label.text = "INVITE TO PARTY  %d/%d" % [p.size(), Party.MAX_MEMBERS] if p.role != Party.Role.NONE \
		else "INVITE TO PARTY"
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
			party_body.add_child(_panel_title("PARTY", party_panel))
			party_body.add_child(_label("Open a party and your friends can join you here. PLAY then takes everyone into one match.", f_ui, 20, Color(1, 1, 1, 0.8)))
			party_body.get_child(-1).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var open := Button.new()
			open.text = "OPEN A PARTY"
			open.custom_minimum_size.y = 50
			open.add_theme_font_override("font", f_big)
			open.add_theme_font_size_override("font_size", 26)
			open.pressed.connect(func() -> void: _apply(); Game.party.open())
			party_body.add_child(open)
			party_body.add_child(_label("OR JOIN A FRIEND", f_big, 24, ACCENT))
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 8)
			join_edit = LineEdit.new()
			join_edit.text = Game.join_ip
			join_edit.placeholder_text = "Their IP address"
			join_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			join_edit.text_submitted.connect(func(_t: String) -> void: _join_party())
			hb.add_child(join_edit)
			var jb := Button.new()
			jb.text = "JOIN"
			jb.custom_minimum_size.x = 110
			jb.add_theme_font_override("font", f_big)
			jb.add_theme_font_size_override("font_size", 24)
			jb.pressed.connect(_join_party)
			hb.add_child(jb)
			party_body.add_child(hb)
		Party.Role.LEADER:
			party_body.add_child(_panel_title("YOUR PARTY", party_panel))
			party_body.add_child(_label("Friends join with this address:", f_ui, 20, Color(1, 1, 1, 0.8)))
			var addr := Party.share_address() + ("" if Game.port == Game.DEFAULT_PORT else ":%d" % Game.port)
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 8)
			var ae := LineEdit.new()
			ae.text = addr
			ae.editable = false
			ae.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ae.add_theme_font_override("font", f_big)
			ae.add_theme_font_size_override("font_size", 28)
			hb.add_child(ae)
			var cp := Button.new()
			cp.text = "COPY"
			cp.pressed.connect(func() -> void:
				DisplayServer.clipboard_set(addr)
				_toast("Copied %s" % addr, false))
			hb.add_child(cp)
			party_body.add_child(hb)
			party_body.add_child(_label("(over the internet they need your public IP and port %d forwarded)" % Game.port, f_ui, 17, Color(1, 1, 1, 0.55)))
			_member_list()
			var lb := Button.new()
			lb.text = "CLOSE PARTY"
			lb.pressed.connect(func() -> void: Game.party.leave())
			party_body.add_child(lb)
		Party.Role.MEMBER:
			var leader: String = p.members.get(1, {}).get("name", "")
			party_body.add_child(_panel_title(("%s'S PARTY" % leader.to_upper()) if leader != "" else "JOINING...", party_panel))
			_member_list()
			var lb := Button.new()
			lb.text = "LEAVE PARTY"
			lb.pressed.connect(func() -> void: Game.party.leave())
			party_body.add_child(lb)

func _member_list() -> void:
	for id in _roster_ids():
		var m: Dictionary = Game.party.members[id]
		var t := ("♛  " if int(id) == 1 else "     ") + String(m.get("name", "?")) + \
			("   (you)" if int(id) == multiplayer.get_unique_id() else "")
		party_body.add_child(_label(t, f_ui, 24, Color.WHITE))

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
			var tag := _label("", f_ui, 22, Color.WHITE)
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
		slot["tag"].text = ("♛ " if r[3] else "") + String(r[1])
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

## A random map behind the menu, lit the way the game lights it. The party stands at one of its
## spawn points: the one with open floor for them, room for the camera, and a long view behind.
func _load_backdrop_map() -> void:
	var choices := _backdrop_choices()
	if choices.is_empty() or Game.autotest != "":
		return
	var path: String = choices[randi() % choices.size()]
	if OS.has_environment("GG_MENU_MAP"):
		path = OS.get_environment("GG_MENU_MAP")
	var ps := load(path) as PackedScene
	if ps == null:
		return
	var m := ps.instantiate() as Node3D
	if m == null:
		return
	backdrop_map = m
	stage.add_child(m)
	MapLighting.apply(m)
	# the map brings its own sky and sun
	for n in _stage_lights:
		n.queue_free()
	_stage_lights.clear()
	# a soft light on the players' faces so they read against the map
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.35
	fill.shadow_enabled = false
	rig.add_child(fill)
	fill.rotation_degrees = Vector3(-20, 0, 0)
	cam.current = true
	# collision shapes need a physics frame before rays see them
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_instance_valid(m):
		return
	var spot := _pick_spot(m)
	if OS.has_environment("GG_MENU_MAP"):
		print("[menu] map %s spot %s" % [path, spot])
	if spot.is_empty():
		# nowhere good: back to the sunset
		m.queue_free()
		backdrop_map = null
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

func _process(_delta: float) -> void:
	(bg.material as ShaderMaterial).set_shader_parameter("aspect", size.x / maxf(1.0, size.y))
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
		tag.position = cam.unproject_position(top) - Vector2(tag.custom_minimum_size.x / 2.0, 30)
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

func _step_map(d: int) -> void:
	if maps.is_empty():
		return
	map_i = wrapi(map_i + d, 0, maps.size())
	_apply()
	_refresh_setup()

func _step_bots(d: int) -> void:
	Game.bot_count = clampi(Game.bot_count + d, 0, 12)
	_apply()
	_refresh_setup()

func _refresh_play() -> void:
	var p := Game.party
	play_btn.disabled = false
	play_btn.add_theme_font_size_override("font_size", 170)
	match p.role:
		Party.Role.NONE:
			play_btn.text = "PLAY"
			play_hint.text = "OFFLINE VS BOTS  ·  OPEN A PARTY (+) TO PLAY WITH FRIENDS"
		Party.Role.LEADER:
			play_btn.text = "PLAY"
			play_hint.text = ("HOST A MATCH  ·  YOUR PARTY OF %d COMES WITH YOU" % p.size()) if p.size() > 1 \
				else "HOST A MATCH  ·  FRIENDS CAN STILL JOIN IT"
		Party.Role.MEMBER:
			if p.leader_in_match:
				play_btn.text = "JOIN MATCH"
				play_hint.text = "YOUR PARTY IS ALREADY PLAYING"
			else:
				play_btn.text = "READY"
				play_btn.disabled = true
				play_hint.text = "THE PARTY LEADER STARTS THE MATCH"
			play_btn.add_theme_font_size_override("font_size", 110)
	# the leader / solo player picks the match; members don't
	map_label.get_parent().visible = p.role != Party.Role.MEMBER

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
	Game.bot_skill = skill_opt.selected
	Game.difficulty_ramp = ramp_check.button_pressed
	if not maps.is_empty():
		Game.map_path = maps[map_i]["path"]
	Game.port = int(port_edit.text) if port_edit.text.is_valid_int() else Game.DEFAULT_PORT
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
