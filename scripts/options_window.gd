## The Options window, shared by the main menu and the pause menu: Game (mouse, field of view,
## and in the menu the bot / network settings), Audio, and Keys (click a control, press the new key
## or mouse button; Esc cancels). Everything saves as soon as it changes.
class_name OptionsWindow
extends PanelContainer

signal closed

var in_match := false
var _waiting := ""
var _wait_btn: Button
var _key_btns := {}
var _audio_devices: Array = []

static func create(match_open: bool) -> OptionsWindow:
	var w := OptionsWindow.new()
	w.in_match = match_open
	return w

func _ready() -> void:
	var sb := UiTheme.bevel(UiTheme.BG, false)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 18
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size = Vector2(780, 0)
	visible = false
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	add_child(vb)
	vb.add_child(UiTheme.title_bar("Options", close))
	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(0, 430)
	vb.add_child(tabs)
	tabs.add_child(_game_tab())
	if not in_match:
		tabs.add_child(_match_tab())
	tabs.add_child(_audio_tab())
	tabs.add_child(_keys_tab())
	var ok := Button.new()
	ok.text = "OK"
	ok.custom_minimum_size.x = 110
	ok.pressed.connect(close)
	var okr := HBoxContainer.new()
	okr.alignment = BoxContainer.ALIGNMENT_END
	okr.add_child(ok)
	vb.add_child(okr)

func open() -> void:
	visible = true
	_refresh_keys()

func close() -> void:
	_cancel_wait()
	visible = false
	closed.emit()

# ---------------------------------------------------------------- tabs

func _page(title: String) -> VBoxContainer:
	var p := VBoxContainer.new()
	p.name = title
	p.add_theme_constant_override("separation", 12)
	return p

func _row(text: String, ctrl: Control) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var l := UiTheme.label(text, UiTheme.S, UiTheme.TXT, false)
	l.custom_minimum_size.x = 210
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ctrl)
	return hb

func _slider(lo: float, hi: float, step: float, value: float, on_change: Callable, fmt: String = "%d") -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var v := UiTheme.label(fmt % value, UiTheme.S, Color.WHITE, false)
	v.custom_minimum_size.x = 64
	s.value_changed.connect(func(x: float) -> void:
		v.text = fmt % x
		on_change.call(x))
	hb.add_child(s)
	hb.add_child(v)
	return hb

func _section(p: VBoxContainer, text: String) -> void:
	p.add_child(UiTheme.label(text, UiTheme.S, UiTheme.ORANGE, false))

func _game_tab() -> Control:
	var p := _page("Game")
	_section(p, "Mouse and view")
	p.add_child(_row("Mouse sensitivity", _slider(0.5, 8.0, 0.1, Game.mouse_sens * 1000.0, func(x: float) -> void:
		Game.mouse_sens = x / 1000.0
		Game.save_settings(), "%.1f")))
	p.add_child(_row("Field of view", _slider(60, 110, 1, Game.fov, func(x: float) -> void:
		Game.fov = x
		Game.save_settings())))
	_section(p, "Gore")
	var gore := OptionButton.new()
	for g in ["Off", "Blood", "Full (head pops and gibs)"]:
		gore.add_item(g)
	gore.selected = clampi(Game.gore, 0, 2)
	gore.tooltip_text = "Only changes what you see; other players pick their own"
	gore.item_selected.connect(func(i: int) -> void:
		Game.gore = i
		Game.save_settings())
	p.add_child(_row("Gore", gore))
	if in_match:
		p.add_child(UiTheme.label("Bot and network settings are in Options on the main menu.", UiTheme.S, UiTheme.TXT_DIM, false))
		return p
	_section(p, "Bots")
	var skill := OptionButton.new()
	for s in ["Easy", "Normal", "Hard"]:
		skill.add_item(s)
	skill.selected = Game.bot_skill
	skill.item_selected.connect(func(i: int) -> void:
		Game.bot_skill = i
		Game.save_settings())
	p.add_child(_row("Bot skill", skill))
	var ramp := CheckBox.new()
	ramp.text = "Bots get harder as the match goes on"
	ramp.button_pressed = Game.difficulty_ramp
	ramp.toggled.connect(func(v: bool) -> void:
		Game.difficulty_ramp = v
		Game.save_settings())
	p.add_child(_row("Difficulty ramp", ramp))
	_section(p, "Network")
	var port := LineEdit.new()
	port.text = str(Game.port)
	port.tooltip_text = "Port for parties and matches (everyone in a party uses the leader's)"
	port.text_changed.connect(func(t: String) -> void:
		if t.is_valid_int():
			Game.port = int(t)
			Game.save_settings())
	p.add_child(_row("Port", port))
	return p

func _check(text: String, on: bool, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.toggled.connect(func(v: bool) -> void:
		cb.call(v)
		Game.save_settings())
	return c

func _edit(text: String, max_len: int, cb: Callable) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.max_length = max_len
	e.text_changed.connect(func(t: String) -> void:
		cb.call(t)
		Game.save_settings())
	return e

## Match rules. When you host (or play solo) yours apply to everyone.
func _match_tab() -> Control:
	var p := _page("Match")
	_section(p, "Bots")
	p.add_child(_row("Pre-game screen", _check("Before each round: vote bot quirks and set the rules (these are the defaults)", Game.quirk_vote,
		func(v: bool) -> void: Game.quirk_vote = v)))
	var cheat := _check("Add a cheater bot (the old snap-aim AI)", Game.cheater_on, func(v: bool) -> void: Game.cheater_on = v)
	p.add_child(_row("Cheater", cheat))
	p.add_child(_row("Cheater's name", _edit(Game.cheater_name, 16, func(t: String) -> void:
		Game.cheater_name = t.strip_edges() if t.strip_edges() != "" else "Havoc")))
	p.add_child(_row("Cheater's title", _edit(Game.cheater_title, 20, func(t: String) -> void: Game.cheater_title = t.strip_edges())))
	_section(p, "Rules")
	p.add_child(_row("Grenade choice", _check("Players pick their grenade (off: random for everyone)", Game.grenade_choice,
		func(v: bool) -> void: Game.grenade_choice = v)))
	p.add_child(_row("Overkill", _check("Kill someone 3 times in a row and they hunt you down", Game.overkill,
		func(v: bool) -> void: Game.overkill = v)))
	return p

func _audio_tab() -> Control:
	var p := _page("Audio")
	_audio_devices = AudioServer.get_output_device_list()
	var dev := OptionButton.new()
	for d in _audio_devices:
		dev.add_item(_device_label(d))
	dev.selected = maxi(_audio_devices.find(Game.audio_device), 0)
	dev.clip_text = true
	dev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dev.item_selected.connect(func(i: int) -> void:
		if i < 0 or i >= _audio_devices.size():
			return
		Game.audio_device = _audio_devices[i]
		AudioServer.set_output_device(Game.audio_device)
		Game.save_settings()
		Sfx.play(self, "heavy", Vector3.ZERO, 1.0, true, 0.0))
	var aud := HBoxContainer.new()
	aud.add_theme_constant_override("separation", 6)
	aud.add_child(dev)
	var test := Button.new()
	test.text = "Test"
	test.pressed.connect(func() -> void: Sfx.play(self, "heavy", Vector3.ZERO, 1.0, true, 0.0))
	aud.add_child(test)
	p.add_child(_row("Output device", aud))
	p.add_child(_row("Volume", _slider(-30, 6, 1, Game.audio_db, func(x: float) -> void:
		Game.audio_db = x
		AudioServer.set_bus_volume_db(0, x)
		Game.save_settings(), "%+d dB")))
	p.add_child(_row("Music", _slider(-40, 0, 1, Game.music_db, func(x: float) -> void:
		Game.set_music_volume(x)
		Game.save_settings(), "%+d dB")))
	p.add_child(UiTheme.label("Music all the way down turns it off.", UiTheme.S, UiTheme.TXT_DIM, false))
	return p

func _keys_tab() -> Control:
	var p := _page("Keys")
	p.add_child(UiTheme.label("Click a control, then press the key or mouse button you want. Esc cancels.", UiTheme.S, UiTheme.TXT_DIM, false))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for b in Game.BINDABLE:
		var action: String = b[0]
		var l := UiTheme.label(b[1], UiTheme.S, UiTheme.TXT, false)
		l.custom_minimum_size.x = 260
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		grid.add_child(l)
		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func() -> void: _start_wait(action, btn))
		grid.add_child(btn)
		_key_btns[action] = btn
	var reset := Button.new()
	reset.text = "Reset to defaults"
	reset.pressed.connect(func() -> void:
		_cancel_wait()
		Game.reset_binds()
		_refresh_keys())
	var rr := HBoxContainer.new()
	rr.alignment = BoxContainer.ALIGNMENT_END
	rr.add_child(reset)
	p.add_child(rr)
	_refresh_keys()
	return p

func _refresh_keys() -> void:
	for action in _key_btns:
		var btn: Button = _key_btns[action]
		btn.text = Game.bind_text(action)
		btn.remove_theme_color_override("font_color")

func _start_wait(action: String, btn: Button) -> void:
	_cancel_wait()
	_waiting = action
	_wait_btn = btn
	btn.text = "Press a key..."
	btn.add_theme_color_override("font_color", UiTheme.ORANGE)

func _cancel_wait() -> void:
	_waiting = ""
	_wait_btn = null
	_refresh_keys()

func _input(e: InputEvent) -> void:
	if _waiting == "" or not visible:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		get_viewport().set_input_as_handled()
		if (e as InputEventKey).keycode == KEY_ESCAPE:
			_cancel_wait()
			return
		Game.rebind(_waiting, e)
		_cancel_wait()
	elif e is InputEventMouseButton and e.pressed:
		get_viewport().set_input_as_handled()
		Game.rebind(_waiting, e)
		_cancel_wait()

## "plughw:CARD=Generic,DEV=0;HD-Audio Generic, ALCS1200A Analog\\nHardware device..." -> the
## readable part.
func _device_label(d: String) -> String:
	var s := d.split("\n")[0]
	if s.contains(";"):
		s = s.split(";")[1]
	return s.strip_edges()
