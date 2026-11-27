## Main menu: offline vs bots, host (optional bots), join by IP, customize, map editor.
extends Control

var name_edit: LineEdit
var bots_spin: SpinBox
var skill_opt: OptionButton
var ramp_check: CheckBox
var map_opt: OptionButton
var audio_opt: OptionButton
var audio_devices: Array = []
var vol_slider: HSlider
var ip_edit: LineEdit
var port_edit: LineEdit
var status: Label
var maps: Array = []

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.play_music("menu")
	var th := Theme.new()
	th.default_font_size = 24
	theme = th

	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.07, 0.09)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size.x = 560
	vb.add_theme_constant_override("separation", 10)
	center.add_child(vb)

	var title := Label.new()
	title.text = "ULTIMATE GUN GAME"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(1, 0.65, 0.15))
	title.add_theme_color_override("font_outline_color", Color(0.3, 0.05, 0.0))
	title.add_theme_constant_override("outline_size", 12)
	vb.add_child(title)
	var sub := Label.new()
	sub.text = "GUN GAME  //  WEAPONS FROM ALL ACROSS FICTION"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	vb.add_child(sub)
	vb.add_child(_spacer(14))

	name_edit = LineEdit.new()
	name_edit.text = Game.player_name
	name_edit.max_length = 16
	vb.add_child(_row("Name", name_edit))
	bots_spin = SpinBox.new()
	bots_spin.min_value = 0
	bots_spin.max_value = 12
	bots_spin.value = Game.bot_count
	vb.add_child(_row("Bots", bots_spin))
	skill_opt = OptionButton.new()
	for s in ["Easy", "Normal", "Hard"]:
		skill_opt.add_item(s)
	skill_opt.selected = Game.bot_skill
	vb.add_child(_row("Bot skill", skill_opt))
	ramp_check = CheckBox.new()
	ramp_check.text = "Bots get harder as the match goes on"
	ramp_check.button_pressed = Game.difficulty_ramp
	vb.add_child(_row("Difficulty ramp", ramp_check))
	map_opt = OptionButton.new()
	_fill_maps()
	vb.add_child(_row("Map", map_opt))

	audio_devices = AudioServer.get_output_device_list()
	audio_opt = OptionButton.new()
	for d in audio_devices:
		audio_opt.add_item(_device_label(d))
	audio_opt.selected = maxi(audio_devices.find(Game.audio_device), 0)
	audio_opt.item_selected.connect(_pick_device)
	var aud := HBoxContainer.new()
	aud.add_theme_constant_override("separation", 8)
	audio_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aud.add_child(audio_opt)
	var test := Button.new()
	test.text = "TEST"
	test.pressed.connect(func() -> void: Sfx.play(self, "heavy", Vector3.ZERO, 1.0, true, 0.0))
	aud.add_child(test)
	vb.add_child(_row("Audio out", aud))
	vol_slider = HSlider.new()
	vol_slider.min_value = -30
	vol_slider.max_value = 6
	vol_slider.step = 1
	vol_slider.value = Game.audio_db
	vol_slider.value_changed.connect(func(v: float) -> void:
		Game.audio_db = v
		AudioServer.set_bus_volume_db(0, v))
	vb.add_child(_row("Volume (dB)", vol_slider))
	var mus := HSlider.new()
	mus.min_value = -40
	mus.max_value = 0
	mus.step = 1
	mus.value = Game.music_db
	mus.value_changed.connect(func(v: float) -> void: Game.set_music_volume(v))
	vb.add_child(_row("Music (dB, far left = off)", mus))
	vb.add_child(_spacer(6))

	vb.add_child(_button("PLAY OFFLINE (BOTS)", _play_solo))
	vb.add_child(_button("HOST GAME", _host))
	ip_edit = LineEdit.new()
	ip_edit.text = Game.join_ip
	ip_edit.placeholder_text = "Host IP"
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	port_edit = LineEdit.new()
	port_edit.text = str(Game.port)
	port_edit.custom_minimum_size.x = 110
	var hb := HBoxContainer.new()
	hb.add_child(ip_edit)
	hb.add_child(port_edit)
	vb.add_child(hb)
	vb.add_child(_button("JOIN GAME", _join))
	vb.add_child(_spacer(6))
	var hb2 := HBoxContainer.new()
	hb2.add_theme_constant_override("separation", 10)
	var cb := _button("CUSTOMIZE", _customize)
	cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb2.add_child(cb)
	var eb := _button("MAP EDITOR", _editor)
	eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb2.add_child(eb)
	vb.add_child(hb2)
	vb.add_child(_button("ANIMATION EDITOR", _anim_editor))
	vb.add_child(_button("QUIT", func() -> void: get_tree().quit()))

	status = Label.new()
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color(1, 0.4, 0.35))
	status.add_theme_font_size_override("font_size", 18)
	status.text = Game.last_error
	Game.last_error = ""
	vb.add_child(status)

	var help := Label.new()
	help.text = "WASD move   SHIFT sprint   CTRL crouch   SPACE jump   LMB fire   RMB aim / grab   R reload   V melee   TAB scores   ESC menu"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_font_size_override("font_size", 16)
	help.add_theme_color_override("font_color", Color(0.55, 0.55, 0.65))
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	help.offset_top = -40
	add_child(help)

	if Game.autotest != "":
		match Game.autotest:
			"solo": _play_solo.call_deferred()
			"host": _host.call_deferred()
			"join": _join.call_deferred()

func _fill_maps() -> void:
	maps = Game.list_maps()
	map_opt.clear()
	for i in maps.size():
		map_opt.add_item(maps[i]["name"])
		if maps[i]["path"] == Game.map_path:
			map_opt.selected = i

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
	Sfx.play(self, "heavy", Vector3.ZERO, 1.0, true, 0.0)

func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c

func _row(text: String, ctrl: Control) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = 150
	hb.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ctrl)
	return hb

func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 48
	b.pressed.connect(cb)
	return b

func _apply() -> void:
	Game.player_name = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Player"
	if Game.autotest == "":
		Game.bot_count = int(bots_spin.value)
	Game.bot_skill = skill_opt.selected
	Game.difficulty_ramp = ramp_check.button_pressed
	if map_opt.selected >= 0 and map_opt.selected < maps.size():
		Game.map_path = maps[map_opt.selected]["path"]
	Game.join_ip = ip_edit.text.strip_edges()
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
