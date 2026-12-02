## In-match HUD: crosshair, health, weapon/ladder, killfeed, scoreboard (Tab), pause menu (Esc),
## scope overlay, damage flash, grenade / sword-battery / gravity-gun readouts.
extends CanvasLayer

var world: Node
var root: Control
var crosshair: Control
var hp_label: Label
var hp_fill: ColorRect
var hp_bg: ColorRect
## The held weapon's own game HUD (Halo, Doom, Minecraft, ...).
var game_hud: GameHud
var weapon_label: Label
var ammo_label: Label
var level_label: Label
var next_label: Label
var extra_label: Label
var nade_label: Label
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
var pause_panel: Control
var pause_options: OptionsWindow
var pause_first: Button
var pause_sub: Label
var paused := false
var ladder: LadderStrip
var source_label: Label
var charge_bar: ChargeBar
var scope: ScopeOverlay
# weapon-unlock card (Corridor's Ultimate Gun Game style: every kill hands you the next weapon)
var card: Control
var card_title: Label
var card_game: Label
var card_level: Label
var card_t := 0.0
var _seen_level := -1

## Top-centre gun game ladder: one pip per weapon, done = gold, current = big, next ones dim.
class LadderStrip extends Control:
	var count := 1
	var current := 0
	var leader := -1
	var pulse := 0.0
	func _draw() -> void:
		var pip := 22.0
		var gap := 6.0
		var w := count * pip + (count - 1) * gap
		var x0 := (size.x - w) * 0.5
		var font := get_theme_default_font()
		for i in count:
			var r := Rect2(x0 + i * (pip + gap), 10, pip, pip)
			var col := Color(UiTheme.BG_DARK, 0.85)
			if i < current:
				col = UiTheme.ORANGE
			elif i == current:
				var g := 1.0 + sin(pulse * 6.0) * 0.1
				r = r.grow(5.0 * g)
				col = UiTheme.TXT
			draw_rect(Rect2(r.position + Vector2(2, 2), r.size), Color(0, 0, 0, 0.5))
			draw_rect(r, col)
			# VGUI bevel: light top-left edge, dark bottom-right
			draw_line(r.position, r.position + Vector2(r.size.x, 0), UiTheme.BEVEL_LIGHT, 1.0)
			draw_line(r.position, r.position + Vector2(0, r.size.y), UiTheme.BEVEL_LIGHT, 1.0)
			draw_line(r.end, r.end - Vector2(r.size.x, 0), UiTheme.BEVEL_DARK, 1.0)
			draw_line(r.end, r.end - Vector2(0, r.size.y), UiTheme.BEVEL_DARK, 1.0)
			if i == count - 1:
				draw_rect(r.grow(1), Color(1.0, 0.3, 0.2), false, 2.0)
			if i == current:
				var t := str(i + 1)
				var ts := font.get_string_size(t, HORIZONTAL_ALIGNMENT_CENTER, -1, 16)
				draw_string(font, r.position + Vector2((r.size.x - ts.x) * 0.5, r.size.y * 0.5 + 6), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiTheme.BG_DARK)
			if i == leader and leader != current:
				draw_rect(Rect2(r.position + Vector2(0, r.size.y + 3), Vector2(r.size.x, 3)), Color(1, 0.35, 0.3))

## Sniper scope: black surround, thin crosshair (AWP).
class ScopeOverlay extends Control:
	func _draw() -> void:
		var c := size * 0.5
		var r := size.y * 0.46
		var black := Color(0, 0, 0, 1)
		draw_rect(Rect2(0, 0, c.x - r, size.y), black)
		draw_rect(Rect2(c.x + r, 0, size.x - c.x - r, size.y), black)
		var pts := PackedVector2Array()
		for i in 65:
			var a := TAU * i / 64.0
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		# the corners of the square around the lens
		for q in 4:
			var poly := PackedVector2Array()
			var a0 := q * PI * 0.5
			var corner := c + Vector2(cos(a0 + PI * 0.25), sin(a0 + PI * 0.25)) * r * 1.5
			for i in 17:
				var a := a0 + PI * 0.5 * i / 16.0
				poly.append(c + Vector2(cos(a), sin(a)) * r)
			poly.append(c + Vector2(cos(a0 + PI * 0.5), sin(a0 + PI * 0.5)) * r * 1.42)
			poly.append(corner)
			poly.append(c + Vector2(cos(a0), sin(a0)) * r * 1.42)
			draw_colored_polygon(poly, black)
		draw_polyline(pts, black, 4.0)
		draw_line(Vector2(c.x - r, c.y), Vector2(c.x + r, c.y), black, 1.5)
		draw_line(Vector2(c.x, c.y - r), Vector2(c.x, c.y + r), black, 1.5)

## Charge / draw / spin-up meter under the crosshair.
class ChargeBar extends Control:
	var frac := 0.0
	var col := Color(0.4, 0.9, 1.0)
	func _draw() -> void:
		if frac <= 0.001:
			return
		var c := size * 0.5 + Vector2(0, 46)
		var r := Rect2(c - Vector2(60, 4), Vector2(120, 8))
		draw_rect(r.grow(2), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(r.position, Vector2(r.size.x * frac, r.size.y)), col if frac < 0.999 else Color(1, 1, 1))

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
	# the menus' Half-Life look: the pixel font everywhere (sizes snap to its 16 px grid)
	var th := Theme.new()
	th.default_font = UiTheme.font()
	th.default_font_size = UiTheme.S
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
	hp_label = _label(26, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.ORANGE)
	_place(hp_label, Control.PRESET_BOTTOM_LEFT, Vector2(32, -96), Vector2(300, 34))
	hp_bg = ColorRect.new()
	hp_bg.color = Color(UiTheme.BG_DARK, 0.75)
	_place(hp_bg, Control.PRESET_BOTTOM_LEFT, Vector2(32, -58), Vector2(260, 16))
	root.add_child(hp_bg)
	hp_fill = ColorRect.new()
	hp_fill.color = UiTheme.ORANGE
	_place(hp_fill, Control.PRESET_BOTTOM_LEFT, Vector2(34, -56), Vector2(256, 12))
	root.add_child(hp_fill)

	# the game's own HUD skin for the held weapon, under everything else
	game_hud = GameHud.new()
	game_hud.world = world
	game_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(game_hud)
	# top centre, under the ladder strip: which gun you're on and where it's from (Corridor style)
	level_label = _label(18, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.ORANGE)
	_place(level_label, Control.PRESET_CENTER_TOP, Vector2(-400, 58), Vector2(800, 24))
	weapon_label = _label(30, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.TXT)
	_place(weapon_label, Control.PRESET_CENTER_TOP, Vector2(-400, 80), Vector2(800, 38))
	next_label = _label(16, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.TXT_DIM)
	_place(next_label, Control.PRESET_CENTER_TOP, Vector2(-400, 140), Vector2(800, 22))
	# bottom-right: plain ammo readout (only for weapons whose game skin doesn't draw its own)
	ammo_label = _label(44, HORIZONTAL_ALIGNMENT_RIGHT, UiTheme.ORANGE)
	_place(ammo_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-560, -96), Vector2(530, 56))
	# offhand grenade (G) + flashlight (F)
	nade_label = _label(20, HORIZONTAL_ALIGNMENT_RIGHT)
	_place(nade_label, Control.PRESET_BOTTOM_RIGHT, Vector2(-560, -132), Vector2(530, 28))
	extra_label = _label(18, HORIZONTAL_ALIGNMENT_CENTER, Color(0.6, 0.85, 1.0))
	_place(extra_label, Control.PRESET_CENTER_BOTTOM, Vector2(-500, -150), Vector2(1000, 26))

	leader_label = _label(20, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.TXT)
	_place(leader_label, Control.PRESET_TOP_LEFT, Vector2(28, 20), Vector2(700, 30))

	feed = VBoxContainer.new()
	feed.add_theme_constant_override("separation", 2)
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_place(feed, Control.PRESET_TOP_RIGHT, Vector2(-720, 20), Vector2(690, 240))
	root.add_child(feed)

	center_label = _label(44, HORIZONTAL_ALIGNMENT_CENTER, Color(1, 0.9, 0.85))
	_place(center_label, Control.PRESET_CENTER, Vector2(-700, -200), Vector2(1400, 120))
	banner_label = _label(28, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.ORANGE)
	_place(banner_label, Control.PRESET_CENTER, Vector2(-500, 90), Vector2(1000, 40))

	ladder = LadderStrip.new()
	ladder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(ladder, Control.PRESET_CENTER_TOP, Vector2(-600, 6), Vector2(1200, 50))
	root.add_child(ladder)
	source_label = _label(16, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.TXT_DIM)
	_place(source_label, Control.PRESET_CENTER_TOP, Vector2(-400, 116), Vector2(800, 22))
	scope = ScopeOverlay.new()
	scope.set_anchors_preset(Control.PRESET_FULL_RECT)
	scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope.visible = false
	root.add_child(scope)
	root.move_child(scope, 0)
	charge_bar = ChargeBar.new()
	charge_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	charge_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(charge_bar)
	_build_card()
	_build_board()
	_build_pause()

func _build_card() -> void:
	card = Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(card, Control.PRESET_CENTER, Vector2(-450, 110), Vector2(900, 150))
	root.add_child(card)
	# a Steam-era olive window with an orange title strip (the menus' look)
	var bar := Panel.new()
	bar.add_theme_stylebox_override("panel", UiTheme.bevel(Color(UiTheme.BG, 0.92), false))
	bar.position = Vector2(0, 10)
	bar.size = Vector2(900, 128)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(bar)
	var stripe := ColorRect.new()
	stripe.color = UiTheme.ORANGE
	stripe.position = Vector2(3, 13)
	stripe.size = Vector2(894, 3)
	card.add_child(stripe)
	card_level = _label(20, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.ORANGE)
	card_level.reparent(card)
	card_level.position = Vector2(0, 20)
	card_level.size = Vector2(900, 28)
	card_title = _label(54, HORIZONTAL_ALIGNMENT_CENTER, Color.WHITE)
	card_title.reparent(card)
	card_title.position = Vector2(0, 44)
	card_title.size = Vector2(900, 64)
	card_game = _label(20, HORIZONTAL_ALIGNMENT_CENTER, UiTheme.TXT_DIM)
	card_game.reparent(card)
	card_game.position = Vector2(0, 106)
	card_game.size = Vector2(900, 28)
	card.visible = false

## Big "NEW WEAPON" card. Called whenever the local player's level changes.
func show_unlock(w: WeaponData, level: int, demoted: bool) -> void:
	card_level.text = ("DEMOTED  -  GUN %d / %d" if demoted else "GUN %d / %d") % [level + 1, Weapons.count()]
	if level == Weapons.count() - 1 and not demoted:
		card_level.text = "FINAL WEAPON  -  ONE KILL TO WIN"
	card_title.text = w.display_name.to_upper()
	card_game.text = ("from  " + w.source_game.to_upper()) if w.source_game != "" else ""
	card_t = 2.6
	card.visible = true
	card.modulate.a = 1.0
	card.scale = Vector2(1.25, 1.25)
	card.pivot_offset = Vector2(450, 75)
	if world.local_player and not demoted:
		Sfx.play(world, "levelup", world.local_player.global_position, 1.0, true, -4.0)

func _label(size: int, align := HORIZONTAL_ALIGNMENT_LEFT, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", UiTheme.snap_size(size))
	l.add_theme_color_override("font_color", col)
	# a hard drop shadow keeps pixel letters crisp (an outline smears them)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.add_theme_constant_override("shadow_outline_size", 0)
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

# ---------------------------------------------------------------- bot quirk vote + chat

var chat_box: VBoxContainer

# ---------------------------------------------------------------- pre-game screen

var pregame: Control
var pg_timer: Label
var pg_quirk_rows := {}     # quirk id -> [CheckBox, count Label]
var pg_rule_boxes := {}     # rule key -> CheckBox
var pg_nade: OptionButton
var pg_ready_btn: Button
var pg_ready_lbl: Label
var pg_host := false
var _pg_quiet := false

const RULE_LABELS := {
	"grenade_choice": ["Grenade choice", "Players pick their grenade (off: random for everyone)"],
	"allow_small": ["Allow small models", "Off: small skins are swapped for others this round"],
	"allow_big": ["Allow big models", "Off: big skins are swapped for others this round"],
	"cheater_on": ["Cheater bot", "An extra bot on the old snap-aim AI"],
	"overkill": ["Overkill", "Kill a bot 3 times in a row and it hunts you"]}

func is_pregame() -> bool:
	return pregame != null

func show_pregame(st: Dictionary, host: bool) -> void:
	hide_pregame()
	pg_host = host
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pregame = Control.new()
	pregame.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(pregame)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	pregame.add_child(dim)
	var win := UiTheme.window()
	win.set_anchors_preset(Control.PRESET_CENTER)
	win.grow_horizontal = Control.GROW_DIRECTION_BOTH
	win.grow_vertical = Control.GROW_DIRECTION_BOTH
	win.custom_minimum_size = Vector2(980, 0)
	pregame.add_child(win)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	win.add_child(vb)
	var top := HBoxContainer.new()
	var title := UiTheme.label("PRE-GAME", UiTheme.M, UiTheme.ORANGE, false)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	pg_timer = UiTheme.label("", UiTheme.M, UiTheme.TXT, false)
	top.add_child(pg_timer)
	vb.add_child(top)
	vb.add_child(HSeparator.new())
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 30)
	vb.add_child(cols)

	# left: the quirk vote
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(UiTheme.label("BOT QUIRKS", UiTheme.S, UiTheme.ORANGE, false))
	left.add_child(UiTheme.label("Tick any: on if half the players tick it.", UiTheme.S, UiTheme.TXT_DIM, false))
	left.add_child(UiTheme.label("None ticked: normal bots.", UiTheme.S, UiTheme.TXT_DIM, false))
	pg_quirk_rows.clear()
	for q in world.QUIRKS:
		var row := HBoxContainer.new()
		var cb := CheckBox.new()
		cb.text = world.QUIRKS[q]
		cb.tooltip_text = world.QUIRK_HELP.get(q, "")
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.toggled.connect(func(_v: bool) -> void: _pg_send_votes())
		row.add_child(cb)
		var n := UiTheme.label("", UiTheme.S, UiTheme.TXT_DIM, false)
		n.custom_minimum_size.x = 70
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(n)
		left.add_child(row)
		pg_quirk_rows[q] = [cb, n]
	cols.add_child(left)

	# right: rules (the host sets them) and your grenade
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(UiTheme.label("MATCH RULES" + ("" if host else "  (set by the host)"), UiTheme.S, UiTheme.ORANGE, false))
	pg_rule_boxes.clear()
	for k in world.RULE_KEYS:
		var cb := CheckBox.new()
		cb.text = RULE_LABELS[k][0]
		cb.tooltip_text = RULE_LABELS[k][1]
		cb.disabled = not host
		var key: String = k
		cb.toggled.connect(func(v: bool) -> void:
			if not _pg_quiet:
				world.pg_rule(key, v))
		right.add_child(cb)
		pg_rule_boxes[k] = cb
	right.add_child(HSeparator.new())
	var nrow := HBoxContainer.new()
	var nl := UiTheme.label("Your grenade", UiTheme.S, UiTheme.TXT, false)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nrow.add_child(nl)
	pg_nade = OptionButton.new()
	for t in ["Random", "Frag", "Plasma"]:
		pg_nade.add_item(t)
	pg_nade.selected = maxi(0, ["random", "frag", "plasma"].find(Game.grenade))
	pg_nade.item_selected.connect(func(i: int) -> void:
		Game.grenade = ["random", "frag", "plasma"][i]
		Game.save_settings())
	nrow.add_child(pg_nade)
	right.add_child(nrow)
	cols.add_child(right)

	vb.add_child(HSeparator.new())
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 16)
	pg_ready_lbl = UiTheme.label("", UiTheme.S, UiTheme.TXT_DIM, false)
	pg_ready_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pg_ready_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bottom.add_child(pg_ready_lbl)
	pg_ready_btn = Button.new()
	pg_ready_btn.text = "READY"
	pg_ready_btn.toggle_mode = true
	pg_ready_btn.custom_minimum_size = Vector2(160, 40)
	pg_ready_btn.toggled.connect(func(v: bool) -> void:
		pg_ready_btn.text = "READY!" if v else "READY"
		world.pg_set_ready(v))
	bottom.add_child(pg_ready_btn)
	if host:
		var go := Button.new()
		go.text = "START NOW"
		go.custom_minimum_size = Vector2(180, 40)
		go.pressed.connect(func() -> void: world.pg_start())
		bottom.add_child(go)
	vb.add_child(bottom)
	UiTheme.apply(pregame)
	update_pregame(st)

func _pg_send_votes() -> void:
	if _pg_quiet:
		return
	var ids: Array = []
	for q in pg_quirk_rows:
		if (pg_quirk_rows[q][0] as CheckBox).button_pressed:
			ids.append(q)
	world.pg_vote(ids)

func update_pregame(st: Dictionary) -> void:
	if pregame == null:
		return
	_pg_quiet = true
	var players: int = st.get("players", 1)
	for q in pg_quirk_rows:
		var n: int = st["counts"].get(q, 0)
		var on := n > 0 and n * 2 >= players
		var l: Label = pg_quirk_rows[q][1]
		l.text = "%d/%d" % [n, players]
		l.add_theme_color_override("font_color", UiTheme.ORANGE if on else UiTheme.TXT_DIM)
	for k in pg_rule_boxes:
		(pg_rule_boxes[k] as CheckBox).set_pressed_no_signal(bool(st["rules"].get(k, false)))
	(pg_rule_boxes["cheater_on"] as CheckBox).text = "Cheater bot (%s)" % st.get("cheater", "Havoc")
	pg_nade.disabled = not bool(st["rules"].get("grenade_choice", true))
	pg_ready_lbl.text = "%d / %d ready" % [st.get("ready", 0), players]
	_pg_quiet = false
	pregame_tick(float(st.get("left", 0.0)))

func pregame_tick(left: float) -> void:
	if pg_timer:
		pg_timer.text = "STARTS IN %d" % ceili(maxf(left, 0.0))

func hide_pregame() -> void:
	if pregame:
		pregame.queue_free()
	pregame = null
	pg_timer = null
	if not is_paused():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## Chat the way Half-Life / CS 1.6 did it: left side, about two thirds down the screen (above
## every HUD style, not on top of the vitals), no box, "Name : text" with the name in the
## player's colour and the text in a light tan, *DEAD* in front if they're dead. Five lines at
## most; each fades out after 10 seconds.
const CHAT_TEXT := Color(1.0, 0.9, 0.7)
func add_chat(who: String, text: String, col: Color, dead := false) -> void:
	if chat_box == null:
		chat_box = VBoxContainer.new()
		chat_box.alignment = BoxContainer.ALIGNMENT_END
		chat_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chat_box.add_theme_constant_override("separation", 2)
		chat_box.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		chat_box.anchor_top = 0.5
		chat_box.anchor_bottom = 0.72
		chat_box.offset_left = 24
		chat_box.offset_right = 760
		chat_box.offset_top = 0
		chat_box.offset_bottom = 0
		root.add_child(chat_box)
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_override("normal_font", UiTheme.font())
	r.add_theme_font_size_override("normal_font_size", UiTheme.S)
	r.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	r.add_theme_constant_override("shadow_offset_x", 2)
	r.add_theme_constant_override("shadow_offset_y", 2)
	r.text = "%s[color=#%s]%s[/color] : [color=#%s]%s[/color]" % ["[color=#c8c8c8]*DEAD* [/color]" if dead else "",
		col.to_html(false), who.replace("[", "("), CHAT_TEXT.to_html(false), text.replace("[", "(")]
	chat_box.add_child(r)
	while chat_box.get_child_count() > 5:
		var old := chat_box.get_child(0)
		chat_box.remove_child(old)
		old.queue_free()
	get_tree().create_timer(10.0).timeout.connect(_expire_feed.bind(r.get_instance_id()))

func _build_board() -> void:
	board = UiTheme.window()
	board.visible = false
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(board, Control.PRESET_CENTER, Vector2(-450, -300), Vector2(900, 0))
	root.add_child(board)
	UiTheme.apply(board)
	board_grid = GridContainer.new()
	board_grid.columns = 5
	board_grid.add_theme_constant_override("h_separation", 34)
	board_grid.add_theme_constant_override("v_separation", 4)
	board.add_child(board_grid)

## Pause: the match darkened behind a Half-Life style list (same look as the main menu), and the
## shared Options window (mouse, view, audio, key binds).
func _build_pause() -> void:
	pause_panel = Control.new()
	pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.visible = false
	root.add_child(pause_panel)
	UiTheme.apply(pause_panel)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.6)
	pause_panel.add_child(dim)
	var shade := TextureRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 900
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.5))
	g.set_color(1, Color(0, 0, 0, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(1, 0)
	shade.texture = gt
	pause_panel.add_child(shade)
	var vb := VBoxContainer.new()
	vb.position = Vector2(96, 300)
	vb.add_theme_constant_override("separation", 6)
	pause_panel.add_child(vb)
	vb.add_child(UiTheme.label("PAUSED", UiTheme.L, Color.WHITE))
	pause_sub = UiTheme.label("", UiTheme.S, UiTheme.ORANGE)
	vb.add_child(pause_sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 24
	vb.add_child(gap)
	pause_first = UiTheme.menu_item("RESUME", toggle_pause)
	vb.add_child(pause_first)
	vb.add_child(UiTheme.menu_item("OPTIONS", func() -> void: pause_options.open()))
	vb.add_child(UiTheme.menu_item("LEAVE MATCH", func() -> void: world.leave()))
	pause_options = OptionsWindow.create(true)
	pause_options.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pause_options.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pause_options.grow_vertical = Control.GROW_DIRECTION_BOTH
	pause_options.closed.connect(func() -> void:
		if paused:
			pause_first.grab_focus())
	pause_panel.add_child(pause_options)

func is_paused() -> bool:
	return paused

func toggle_pause() -> void:
	# Esc in Options goes back to the pause list first
	if paused and pause_options and pause_options.visible:
		pause_options.close()
		return
	paused = not paused
	pause_panel.visible = paused
	if paused:
		pause_first.grab_focus.call_deferred()
		if world and "map_path_loaded" in world:
			pause_sub.text = String(world.map_path_loaded).get_file().get_basename().replace("_", " ").to_upper()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused or pregame != null else Input.MOUSE_MODE_CAPTURED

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
	heal_a = 0.0

var heal_a := 0.0
## Medkit picked up: a quick green wash.
func pickup_flash() -> void:
	heal_a = 0.3

func add_feed(text: String, col := Color(0.88, 0.88, 0.92)) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_size_override("font_size", UiTheme.S)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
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
	heal_a = move_toward(heal_a, 0.0, delta * 0.9)
	crosshair.hit_t = maxf(0.0, crosshair.hit_t - delta)

	var p: Node = world.local_player
	var has_p := p != null and is_instance_valid(p)
	for n in [hp_label, weapon_label, ammo_label, level_label, next_label, extra_label, source_label, ladder, nade_label]:
		n.visible = has_p
	card_t -= delta
	if card.visible:
		card.scale = card.scale.lerp(Vector2.ONE, minf(1.0, delta * 14.0))
		card.modulate.a = clampf(card_t / 0.4, 0.0, 1.0)
		card.visible = card_t > 0.0
	ladder.pulse += delta
	var low_hp := 0.0
	if has_p:
		var w: WeaponData = p.weapon()
		var n := Weapons.count()
		hp_label.text = "HP  %d" % ceili(p.health)
		hp_fill.size.x = 256.0 * clampf(p.health / 100.0, 0.0, 1.0)
		hp_fill.color = UiTheme.ORANGE if p.health > 40 else Color(0.95, 0.3, 0.2)
		low_hp = clampf((50.0 - p.health) / 50.0, 0.0, 1.0) * 0.25 if p.alive else 0.0
		weapon_label.text = w.display_name.to_upper()
		source_label.text = w.source_game.to_upper()
		game_hud.p = p
		game_hud.world = world
		game_hud.style = GameHud.style_for(w)
		var own := game_hud.owns_readout()
		hp_label.visible = not own
		hp_bg.visible = not own
		hp_fill.visible = not own
		extra_label.text = ""
		var plasma: bool = p.grenade_kind == "plasma"
		nade_label.text = "%s%s  %s  [G]" % ["[F] LIGHT   " if p.flashlight_on else "", "PLASMA" if plasma else "FRAG",
			"▮".repeat(p.grenades) + "·".repeat(maxi(0, p.GRENADE_MAX - p.grenades))]
		nade_label.add_theme_color_override("font_color", Color(0.45, 0.75, 1.0) if plasma else Color(0.6, 0.9, 0.45))
		nade_label.visible = p.alive
		if p.level != _seen_level:
			if _seen_level >= 0 and not world.match_over:
				show_unlock(w, p.level, p.level < _seen_level)
			_seen_level = p.level
		ladder.count = n
		ladder.current = p.level
		var lead := -1
		for e in world.get_entities():
			if e != p and e.level > lead:
				lead = e.level
		ladder.leader = lead
		ladder.queue_redraw()
		scope.visible = w.scoped and p.alive and p.ads_blend > 0.85
		charge_bar.frac = p.charge_frac() if p.alive else 0.0
		charge_bar.queue_redraw()
		match w.behavior:
			"melee":
				ammo_label.text = "MELEE"
				if w.lunge_range > 0.0:
					extra_label.text = "BATTERY %d%%" % ceili(p.battery)
			"grenade":
				ammo_label.text = "x%d" % p.grenades
				extra_label.text = "G throw"
			"gravity":
				ammo_label.text = "HOLDING" if p.grav_holding else "READY"
				extra_label.text = "LMB punt / launch    RMB pick up / drop"
			"portal":
				var mine: Array = world.portals.get(String(p.name), [{}, {}])
				ammo_label.text = ("BLUE " if not mine[0].is_empty() else "blue ") + ("ORANGE" if not mine[1].is_empty() else "orange")
				extra_label.text = "LMB blue  RMB orange  -  zap a player to pull them through, then move a portal to cut them in half"
			"charge":
				if w.min_charge > 0.0:
					ammo_label.text = "DRAW %d%%" % int(p.charge_frac() * 100.0) if p.charging else "READY"
					extra_label.text = "hold LMB to draw, release to shoot"
				else:
					ammo_label.text = "CHARGE %d%%" % int(p.charge_frac() * 100.0) if p.charging else "READY"
					extra_label.text = "tap to shoot, hold to charge"
			_:
				if w.magazine <= 0:
					ammo_label.text = "READY" if p.fire_cd <= 0.0 else "..."
				elif p.reload_t > 0.0:
					ammo_label.text = "RELOADING"
				else:
					ammo_label.text = "%d / %d" % [p.ammo, w.magazine]
				if w.behavior == "needler":
					extra_label.text = "%d needles = supercombine" % w.supercombine_count
				elif w.alt_attack == "chainsaw":
					extra_label.text = "RMB chainsaw"
		if w.alt_attack == "block":
			extra_label.text = "BLOCKING" if p.blocking else "RMB block"
		if w.sword_beam:
			extra_label.text = "full health: sword beam"
		level_label.text = "GUN %d / %d" % [p.level + 1, n]
		if p.level + 1 < n:
			next_label.text = "NEXT: %s" % Weapons.get_weapon(p.level + 1).display_name.to_upper()
		else:
			next_label.text = "FINAL WEAPON — GET A KILL TO WIN"
		ammo_label.visible = not game_hud.owns_readout()
		# difficulty ramp readout next to the gun count
		if Game.difficulty_ramp and world.heat > 0.05:
			level_label.text += "     THREAT %s" % "▮".repeat(1 + int(world.heat * 4.99))
		crosshair.show_cross = p.alive and p.ads_blend < 0.5
		crosshair.dot_only = w.behavior in ["melee", "grenade", "portal"]
		crosshair.locked = (w.behavior == "needler" or w.lunge_range > 0.0) and p.alive and p._lock_target(40.0 if w.behavior == "needler" else w.lunge_range, 10.0) != null
		var spread := w.spread * (1.0 + Vector2(p.velocity.x, p.velocity.z).length() / 10.0)
		crosshair.gap = clampf(4.0 + spread * 4.0, 4.0, 40.0)
	else:
		crosshair.show_cross = false
	dmg_rect.color.a = maxf(dmg_a, low_hp)
	if heal_a > 0.0 and heal_a > dmg_rect.color.a:
		dmg_rect.color = Color(0.2, 0.9, 0.3, heal_a)
	else:
		dmg_rect.color = Color(0.8, 0, 0, dmg_rect.color.a)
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
		var tag := ""
		if e.is_bot:
			tag = "  [CHEATER]" if e.bot_classic else ("  [%s]" % String(world.QUIRKS.get(e.bot_quirk, "BOT")).to_upper())
		_cell(e.display_name + (" <%s>" % e.title if e.title != "" else "") + tag, col)
		_cell(str(e.level + 1), col)
		_cell(str(e.kills), col)
		_cell(str(e.deaths), col)
		_cell(e.weapon().display_name, col)

func _cell(text: String, col: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UiTheme.S)
	l.add_theme_color_override("font_color", col)
	board_grid.add_child(l)
