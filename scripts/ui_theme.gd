## The game's menu look, shared by every screen (main menu, locker, pause, options, editors):
## Half-Life / CS 1.6 style. A pixel font (GNU Unifont, crisp at multiples of 16 px), Steam-era
## olive windows with bevelled buttons, and Half-Life orange for what's selected.
##   UiTheme.apply(control)   theme a whole screen (and snap its text sizes to the pixel grid)
##   UiTheme.window()         an olive bevelled window; title_bar() for its top row
##   UiTheme.menu_item()      a main-menu style list item (orange + arrow when selected)
class_name UiTheme
extends RefCounted

const S := 16     # small text (Unifont's native size)
const M := 32     # menu / big text
const L := 64     # titles
const BG := Color8(76, 88, 68)
const BG_DARK := Color8(62, 70, 55)
const BEVEL_LIGHT := Color8(136, 145, 128)
const BEVEL_DARK := Color8(40, 46, 34)
const TXT := Color8(216, 222, 211)
const TXT_DIM := Color8(160, 170, 149)
const ORANGE := Color8(255, 168, 32)
const SEL := Color8(149, 136, 49)

static var _theme: Theme
static var _font: FontVariation
static var _arrows := {}

static func font() -> FontVariation:
	if _font == null:
		var crisp := (load("res://assets/fonts/Unifont-Latin.otf") as FontFile).duplicate() as FontFile
		crisp.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		crisp.hinting = TextServer.HINTING_NONE
		crisp.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		crisp.generate_mipmaps = false
		# anything outside the trimmed set (other scripts, symbols) falls back to the system font
		crisp.fallbacks = [SystemFont.new()]
		_font = FontVariation.new()
		_font.base_font = crisp
	return _font

static func theme() -> Theme:
	if _theme:
		return _theme
	var th := Theme.new()
	th.default_font = font()
	th.default_font_size = S
	var raised := bevel(BG, false)
	var hot := bevel(BG.lightened(0.08), false)
	var sunk := bevel(BG_DARK, true)
	for t in ["Button", "OptionButton", "MenuButton", "CheckButton"]:
		th.set_stylebox("normal", t, raised)
		th.set_stylebox("hover", t, hot)
		th.set_stylebox("pressed", t, sunk)
		th.set_stylebox("hover_pressed", t, sunk)
		th.set_stylebox("focus", t, StyleBoxEmpty.new())
		th.set_stylebox("disabled", t, raised)
		th.set_color("font_color", t, TXT)
		th.set_color("font_hover_color", t, Color.WHITE)
		th.set_color("font_pressed_color", t, ORANGE)
		th.set_color("font_hover_pressed_color", t, ORANGE)
		th.set_color("font_focus_color", t, TXT)
		th.set_color("font_disabled_color", t, TXT_DIM)
	for t in ["CheckBox"]:
		th.set_color("font_color", t, TXT)
		th.set_color("font_hover_color", t, Color.WHITE)
		th.set_color("font_pressed_color", t, TXT)
		th.set_color("font_hover_pressed_color", t, Color.WHITE)
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			th.set_stylebox(st, t, StyleBoxEmpty.new())
	for t in ["LineEdit", "TextEdit", "SpinBox"]:
		th.set_stylebox("normal", t, sunk)
		th.set_stylebox("focus", t, StyleBoxEmpty.new())
		th.set_stylebox("read_only", t, sunk)
		th.set_color("font_color", t, Color.WHITE)
		th.set_color("selection_color", t, SEL)
		th.set_color("caret_color", t, ORANGE)
	th.set_stylebox("panel", "PopupMenu", bevel(BG, false))
	th.set_stylebox("hover", "PopupMenu", flat(SEL))
	th.set_color("font_color", "PopupMenu", TXT)
	th.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	th.set_stylebox("panel", "PopupPanel", bevel(BG, false))
	th.set_stylebox("panel", "TooltipPanel", bevel(BG_DARK, false))
	th.set_color("font_color", "TooltipLabel", TXT)
	for t in ["Label", "RichTextLabel"]:
		th.set_color("font_color", t, TXT)
	th.set_color("default_color", "RichTextLabel", TXT)
	th.set_stylebox("panel", "PanelContainer", bevel(BG, false))
	th.set_stylebox("panel", "Panel", bevel(BG, false))
	# lists, trees, item lists: an inset box, olive-gold selection
	for t in ["ItemList", "Tree"]:
		th.set_stylebox("panel", t, sunk)
		th.set_stylebox("focus", t, StyleBoxEmpty.new())
		th.set_stylebox("selected", t, flat(SEL))
		th.set_stylebox("selected_focus", t, flat(SEL))
		th.set_stylebox("cursor", t, StyleBoxEmpty.new())
		th.set_stylebox("cursor_unfocused", t, StyleBoxEmpty.new())
		th.set_stylebox("hovered", t, flat(Color(1, 1, 1, 0.06)))
		th.set_color("font_color", t, TXT)
		th.set_color("font_selected_color", t, Color.WHITE)
		th.set_color("font_hovered_color", t, Color.WHITE)
		th.set_color("guide_color", t, Color(0, 0, 0, 0))
	# tabs: raised bevels, the open one sunk with orange text
	th.set_stylebox("tab_unselected", "TabContainer", raised)
	th.set_stylebox("tab_hovered", "TabContainer", hot)
	th.set_stylebox("tab_selected", "TabContainer", sunk)
	th.set_stylebox("panel", "TabContainer", bevel(BG, false))
	th.set_color("font_selected_color", "TabContainer", ORANGE)
	th.set_color("font_unselected_color", "TabContainer", TXT)
	th.set_color("font_hovered_color", "TabContainer", Color.WHITE)
	for t in ["TabBar"]:
		th.set_stylebox("tab_unselected", t, raised)
		th.set_stylebox("tab_hovered", t, hot)
		th.set_stylebox("tab_selected", t, sunk)
		th.set_color("font_selected_color", t, ORANGE)
		th.set_color("font_unselected_color", t, TXT)
	for t in ["HSlider", "VSlider"]:
		th.set_stylebox("slider", t, bevel(BG_DARK, true))
		th.set_stylebox("grabber_area", t, flat(SEL))
		th.set_stylebox("grabber_area_highlight", t, flat(ORANGE))
	for t in ["HScrollBar", "VScrollBar"]:
		th.set_stylebox("scroll", t, bevel(BG_DARK, true))
		th.set_stylebox("grabber", t, raised)
		th.set_stylebox("grabber_highlight", t, hot)
		th.set_stylebox("grabber_pressed", t, sunk)
	var line := StyleBoxLine.new()
	line.color = BEVEL_DARK
	line.thickness = 2
	th.set_stylebox("separator", "HSeparator", line)
	var vline := StyleBoxLine.new()
	vline.color = BEVEL_DARK
	vline.thickness = 2
	vline.vertical = true
	th.set_stylebox("separator", "VSeparator", vline)
	_theme = th
	return th

## Theme a whole screen. Text sizes set by hand in older screens get snapped to 16 / 32 / 64 so
## the pixel font stays sharp (now and for anything added later).
static func apply(root: Control) -> void:
	root.theme = theme()
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_snap_tree(root)
	if root.has_meta("ui_snap") or not root.is_inside_tree():
		return
	root.set_meta("ui_snap", true)
	var tree := root.get_tree()
	var cb := func(n: Node) -> void:
		if is_instance_valid(root) and root.is_ancestor_of(n):
			_snap.call_deferred(n)
	tree.node_added.connect(cb)
	root.tree_exiting.connect(func() -> void:
		if tree.node_added.is_connected(cb):
			tree.node_added.disconnect(cb))

static func _snap_tree(n: Node) -> void:
	_snap(n)
	for c in n.get_children():
		_snap_tree(c)

static func snap_size(size: int) -> int:
	if size >= 48:
		return L
	if size >= 24:
		return M
	return S

static func _snap(n: Node) -> void:
	if not is_instance_valid(n) or not (n is Control):
		return
	var c := n as Control
	for key in ["font_size", "normal_font_size", "bold_font_size"]:
		if c.has_theme_font_size_override(key):
			var v := c.get_theme_font_size(key)
			var s := snap_size(v)
			if s != v:
				c.add_theme_font_size_override(key, s)

## Steam-era bevel: light top-left / dark bottom-right edges (raised), or the other way round
## (sunken: pressed buttons, text boxes). A tiny 9-slice so the edges stay 1 px crisp.
static func bevel(fill: Color, sunken: bool) -> StyleBoxTexture:
	var img := Image.create(6, 6, false, Image.FORMAT_RGBA8)
	img.fill(fill)
	var tl := BEVEL_DARK if sunken else BEVEL_LIGHT
	var br := BEVEL_LIGHT if sunken else BEVEL_DARK
	for i in 6:
		img.set_pixel(i, 0, tl)
		img.set_pixel(0, i, tl)
		img.set_pixel(i, 5, br)
		img.set_pixel(5, i, br)
	img.set_pixel(5, 0, fill.darkened(0.2))
	img.set_pixel(0, 5, fill.darkened(0.2))
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	sb.set_texture_margin_all(2)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb

static func flat(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_content_margin_all(4)
	return sb

## An orange 2 px frame (selected locker card and the like).
static func frame(fill: Color, border: Color, width: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_content_margin_all(6)
	return sb

## A pixel-font label. Drop shadow for text over the 3D view; off for text inside windows.
static func label(text: String, size: int = S, col: Color = TXT, shadow: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if not shadow:
		return l
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	var sh := 2 if size <= S else 4
	l.add_theme_constant_override("shadow_offset_x", sh)
	l.add_theme_constant_override("shadow_offset_y", sh)
	return l

## An olive bevelled window.
static func window() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := bevel(BG, false)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 12
	sb.content_margin_bottom = 18
	p.add_theme_stylebox_override("panel", sb)
	return p

## A window's top row: the title, and a little bevelled x that calls on_close.
static func title_bar(text: String, on_close: Callable) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var t := label(text, S, Color.WHITE, false)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(t)
	if on_close.is_valid():
		var x := Button.new()
		x.text = "x"
		x.focus_mode = Control.FOCUS_NONE
		x.custom_minimum_size = Vector2(26, 24)
		x.pressed.connect(on_close)
		hb.add_child(x)
	return hb

## A main-menu item, Half-Life style: plain text that turns orange with a little arrow when it's
## selected (mouse or keyboard).
static func menu_item(text: String, cb: Callable, size: int = M) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override("font", font())
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", TXT)
	for c in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, ORANGE)
	b.add_theme_color_override("font_disabled_color", TXT_DIM)
	b.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	b.add_theme_constant_override("shadow_offset_x", 3)
	b.add_theme_constant_override("shadow_offset_y", 3)
	b.add_theme_constant_override("h_separation", 12)
	for st in ["normal", "hover", "focus", "pressed", "hover_pressed", "disabled"]:
		var e := StyleBoxEmpty.new()
		e.content_margin_top = 4
		e.content_margin_bottom = 4
		b.add_theme_stylebox_override(st, e)
	b.icon = arrow_icon(false, size)
	b.focus_entered.connect(func() -> void: b.icon = arrow_icon(true, size))
	b.focus_exited.connect(func() -> void: b.icon = arrow_icon(false, size))
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			b.grab_focus())
	b.pressed.connect(cb)
	return b

## The menu cursor: a small orange pixel arrow (a blank of the same size when not selected, so
## the text doesn't jump).
static func arrow_icon(on: bool, size: int = M) -> Texture2D:
	var key := "%s%d" % [on, size]
	if _arrows.has(key):
		return _arrows[key]
	var h := size
	var img := Image.create(h / 2, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	if on:
		var tri := int(h * 0.44)
		var top := (h - tri) / 2
		for y in tri:
			var w := tri / 2 - absi(y - tri / 2)
			for x in w:
				img.set_pixel(1 + x, top + y, ORANGE if x < w - 1 else ORANGE.darkened(0.3))
	_arrows[key] = ImageTexture.create_from_image(img)
	return _arrows[key]
