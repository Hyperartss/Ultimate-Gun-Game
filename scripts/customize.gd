## Character customization: pick your character (with a live 3D preview) and set up the
## bot roster (name, character or Random, skill). Saved to user://settings.cfg.
extends Control

var preview_root: Node3D
var preview_model: CharacterModel
var preview_path := ""
var cat_opt: OptionButton
var list: ItemList
var name_edit: LineEdit
var shown: Array = []
var selecting_for := -1         # -1 = player, else bot index
var target_label: Label
var bot_rows: VBoxContainer
var _spin := 0.0

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var th := Theme.new()
	th.default_font_size = 20
	theme = th
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.07, 0.09)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 30)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	margin.add_child(cols)

	# --- left: character list
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 430
	left.add_theme_constant_override("separation", 8)
	cols.add_child(left)
	var title := Label.new()
	title.text = "CUSTOMIZE"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(1, 0.65, 0.15))
	left.add_child(title)
	target_label = Label.new()
	target_label.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	left.add_child(target_label)
	cat_opt = OptionButton.new()
	for c in ["All", "Male", "Female", "Killers & Monsters"]:
		cat_opt.add_item(c)
	cat_opt.item_selected.connect(func(_i: int) -> void: _fill_list())
	left.add_child(cat_opt)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(_on_pick)
	left.add_child(list)
	var rnd := Button.new()
	rnd.text = "RANDOM CHARACTER"
	rnd.pressed.connect(func() -> void: _assign("random"))
	left.add_child(rnd)

	# --- middle: preview
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(mid)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.msaa_3d = Viewport.MSAA_4X
	svc.add_child(sv)
	preview_root = Node3D.new()
	sv.add_child(preview_root)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.1, 3.0)
	cam.rotation_degrees.x = -6
	cam.fov = 45
	preview_root.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 25, 0)
	preview_root.add_child(sun)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.13, 0.15, 0.19)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.62, 0.7)
	we.environment = env
	preview_root.add_child(we)
	var floor_mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.8
	cyl.bottom_radius = 0.8
	cyl.height = 0.05
	floor_mi.mesh = cyl
	floor_mi.position.y = -0.025
	preview_root.add_child(floor_mi)

	# --- right: player + bots
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 560
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)
	var pl := Label.new()
	pl.text = "YOU"
	pl.add_theme_font_size_override("font_size", 28)
	right.add_child(pl)
	var prow := HBoxContainer.new()
	name_edit = LineEdit.new()
	name_edit.text = Game.player_name
	name_edit.max_length = 16
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(t: String) -> void: Game.player_name = t)
	prow.add_child(name_edit)
	var pb := Button.new()
	pb.text = "Edit character"
	pb.pressed.connect(func() -> void: _select_target(-1))
	prow.add_child(pb)
	right.add_child(prow)
	var bl := Label.new()
	bl.text = "BOTS  (first N are used, N = bot count)"
	bl.add_theme_font_size_override("font_size", 28)
	right.add_child(bl)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)
	bot_rows = VBoxContainer.new()
	bot_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(bot_rows)
	var rnd_all := Button.new()
	rnd_all.text = "RANDOMIZE ALL BOTS"
	rnd_all.pressed.connect(_randomize_bots)
	right.add_child(rnd_all)
	var back := Button.new()
	back.text = "SAVE & BACK"
	back.custom_minimum_size.y = 50
	back.pressed.connect(_back)
	right.add_child(back)

	Game.ensure_bot_roster(12)
	_build_bot_rows()
	_fill_list()
	_select_target(-1)

func _fill_list() -> void:
	list.clear()
	shown.clear()
	var cat := cat_opt.get_item_text(cat_opt.selected)
	for e in Game.catalog():
		if cat == "All" or e["category"] == cat:
			shown.append(e)
			list.add_item("%s   (%s)" % [e["name"], e["category"]])

func _current_choice() -> String:
	return Game.character if selecting_for < 0 else String(Game.bots[selecting_for].get("character", "random"))

func _select_target(i: int) -> void:
	selecting_for = i
	target_label.text = "Choosing for: " + (Game.player_name if i < 0 else "Bot %d — %s" % [i + 1, Game.bots[i]["name"]])
	var c := _current_choice()
	list.deselect_all()
	for k in shown.size():
		if shown[k]["path"] == c:
			list.select(k)
			list.ensure_current_is_visible()
	_show_preview(Game.resolve_character(c))

func _on_pick(i: int) -> void:
	_assign(shown[i]["path"])

func _assign(path: String) -> void:
	if selecting_for < 0:
		Game.character = path
	else:
		Game.bots[selecting_for]["character"] = path
		_build_bot_rows()
	_show_preview(Game.resolve_character(path))

func _show_preview(path: String) -> void:
	if path == preview_path:
		return
	preview_path = path
	if preview_model:
		preview_model.queue_free()
	preview_model = CharacterModel.new()
	preview_root.add_child(preview_model)
	preview_model.setup(path)
	preview_model.rotation.y = PI

func _process(delta: float) -> void:
	if preview_model:
		preview_model.rotate_y(delta * 0.5)
		preview_model.update_locomotion(Vector3.ZERO, true, false, false)

func _build_bot_rows() -> void:
	for c in bot_rows.get_children():
		c.queue_free()
	for i in Game.bots.size():
		var b: Dictionary = Game.bots[i]
		var row := HBoxContainer.new()
		var idx := Label.new()
		idx.text = "%2d" % (i + 1)
		idx.custom_minimum_size.x = 34
		row.add_child(idx)
		var ne := LineEdit.new()
		ne.text = b.get("name", "")
		ne.max_length = 16
		ne.custom_minimum_size.x = 150
		ne.text_changed.connect(func(t: String) -> void: Game.bots[i]["name"] = t)
		row.add_child(ne)
		var ch := Button.new()
		ch.text = Game.character_name(b.get("character", "random"))
		ch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ch.clip_text = true
		ch.pressed.connect(func() -> void: _select_target(i))
		row.add_child(ch)
		var sk := OptionButton.new()
		for s in ["Default", "Easy", "Normal", "Hard"]:
			sk.add_item(s)
		sk.selected = int(b.get("skill", -1)) + 1
		sk.item_selected.connect(func(v: int) -> void: Game.bots[i]["skill"] = v - 1)
		row.add_child(sk)
		bot_rows.add_child(row)

func _randomize_bots() -> void:
	for b in Game.bots:
		b["character"] = Game.random_character()
	_build_bot_rows()
	if selecting_for >= 0:
		_select_target(selecting_for)

func _back() -> void:
	Game.player_name = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Player"
	Game.save_settings()
	get_tree().change_scene_to_file("res://scenes/menu.tscn")
