## In-game map editor. Import level models (.glb / .gltf / .fbx), place spawn points, bot
## patrol points and physics props (for the gravity gun), choose placed or random spawns,
## set up sky / sun / fog, then save and play-test. Maps are saved to user://maps/<id>/
## (map.json + a copy of the model files) and show up in the main menu's map list.
## When you host, clients without the map download it automatically.
##
## Camera: hold Right Mouse to look, WASD to move, Q/E down/up, Shift faster, wheel = speed.
## Left click places with the current tool; Select tool picks and drags markers. Delete removes.
extends Node3D

const CustomMap := preload("res://scripts/custom_map.gd")
const MODEL_EXTS := ["glb", "gltf", "fbx"]
const SIDE_EXTS := ["png", "jpg", "jpeg", "tga", "bmp", "webp", "bin", "ktx2"]
const TOOLS := ["Select / Move", "Spawn point", "Patrol point", "Crate", "Barrel", "Explosive barrel"]
const PROP_FOR_TOOL := {3: "crate", 4: "barrel", 5: "explosive_barrel"}

var data: Dictionary
var map_id := ""
var cam: Camera3D
var map_root: Node3D
var geo_root: Node3D
var marker_root: Node3D
var ground: StaticBody3D
var cam_speed := 12.0
var looking := false
var tool := 1
var selected := {}            # {"kind": "spawn|patrol|prop", "index": i}
var dragging := false
var sel_model := -1

# UI
var ui: Control
var name_edit: LineEdit
var open_opt: OptionButton
var model_list: ItemList
var tf_spins := {}
var tool_btns: Array[Button] = []
var spawn_mode_opt: OptionButton
var kill_spin: SpinBox
var env_ctrls := {}
var status: Label
var file_dialog: FileDialog
var custom_maps: Array = []

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	map_root = Node3D.new()
	map_root.name = "Map"
	add_child(map_root)
	geo_root = Node3D.new()
	geo_root.name = "Geometry"
	map_root.add_child(geo_root)
	marker_root = Node3D.new()
	marker_root.name = "Markers"
	add_child(marker_root)
	cam = Camera3D.new()
	cam.position = Vector3(0, 12, 22)
	cam.rotation_degrees = Vector3(-30, 0, 0)
	cam.far = 2000
	add_child(cam)
	cam.current = true
	# invisible ground so you can place things before importing anything
	ground = StaticBody3D.new()
	ground.collision_layer = 8
	var cs := CollisionShape3D.new()
	var plane := WorldBoundaryShape3D.new()
	cs.shape = plane
	ground.add_child(cs)
	add_child(ground)
	var grid := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	pm.subdivide_width = 99
	pm.subdivide_depth = 99
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.4, 0.45, 0.5, 0.25)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.material = gm
	grid.mesh = pm
	grid.position.y = -0.01
	add_child(grid)
	_build_ui()
	_new_map()

# ---------------------------------------------------------------- data

func _slug(s: String) -> String:
	var out := ""
	for ch in s.to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	return out.strip_edges().trim_prefix("_").trim_suffix("_") if out.strip_edges() != "" else "map"

func _map_dir() -> String:
	return Game.CUSTOM_MAPS_DIR.path_join(map_id)

func _new_map() -> void:
	var base := "new_map"
	var n := 1
	map_id = base
	while DirAccess.dir_exists_absolute(Game.CUSTOM_MAPS_DIR.path_join(map_id)):
		n += 1
		map_id = "%s_%d" % [base, n]
	data = CustomMap.default_data("New Map %d" % n if n > 1 else "New Map")
	_rebuild_all()

func _open_map(json_path: String) -> void:
	map_id = json_path.get_base_dir().get_file()
	data = CustomMap.load_data(json_path)
	_rebuild_all()
	_status("Opened " + data["name"])

func save_map() -> bool:
	data["name"] = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Untitled"
	DirAccess.make_dir_recursive_absolute(_map_dir())
	var f := FileAccess.open(_map_dir().path_join("map.json"), FileAccess.WRITE)
	if f == null:
		_status("Could not save map!")
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	_refresh_open_list()
	_status("Saved to " + ProjectSettings.globalize_path(_map_dir()))
	return true

# ---------------------------------------------------------------- building the preview

func _rebuild_all() -> void:
	for c in geo_root.get_children():
		c.queue_free()
	for i in data["models"].size():
		_add_model_node(i)
	CustomMap.apply_env(map_root, data["env"])
	_rebuild_markers()
	_sync_ui()

func _model_path(m: Dictionary) -> String:
	var file: String = m.get("file", "")
	return file if file.begins_with("res://") or file.is_absolute_path() else _map_dir().path_join(file)

func _add_model_node(i: int) -> void:
	var m: Dictionary = data["models"][i]
	var node := CustomMap.load_model(_model_path(m))
	if node == null:
		node = Node3D.new()
		_status("Couldn't load " + m.get("file", "?"))
	node.set_meta("model_index", i)
	geo_root.add_child(node)
	_apply_model_xform(i)
	if m.get("collision", true):
		CustomMap.add_collision(node)

func _model_node(i: int) -> Node3D:
	for c in geo_root.get_children():
		if c.get_meta("model_index", -1) == i and not c.is_queued_for_deletion():
			return c
	return null

func _apply_model_xform(i: int) -> void:
	var n := _model_node(i)
	if n == null:
		return
	var m: Dictionary = data["models"][i]
	n.position = CustomMap.v3(m.get("pos", [0, 0, 0]))
	n.rotation_degrees = CustomMap.v3(m.get("rot", [0, 0, 0]))
	n.scale = Vector3.ONE * float(m.get("scale", 1.0))

func _rebuild_markers() -> void:
	for c in marker_root.get_children():
		c.queue_free()
	for i in data["spawns"].size():
		var s: Array = data["spawns"][i]
		marker_root.add_child(_marker_visual("spawn", i, CustomMap.v3(s), float(s[3]) if s.size() > 3 else 0.0))
	for i in data["patrol"].size():
		marker_root.add_child(_marker_visual("patrol", i, CustomMap.v3(data["patrol"][i]), 0.0))
	for i in data["props"].size():
		var p: Dictionary = data["props"][i]
		var mk := _marker_visual("prop", i, CustomMap.v3(p["pos"]), CustomMap.v3(p.get("rot", [0, 0, 0])).y, p.get("type", "crate"))
		marker_root.add_child(mk)

func _marker_visual(kind: String, i: int, pos: Vector3, yaw: float, prop_type: String = "") -> Node3D:
	var n := Node3D.new()
	n.set_meta("kind", kind)
	n.set_meta("index", i)
	n.position = pos
	n.rotation_degrees.y = yaw
	var sel: bool = selected.get("kind", "") == kind and selected.get("index", -1) == i
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	match kind:
		"spawn":
			mat.albedo_color = Color(0.3, 1.0, 0.4) if not sel else Color(1, 1, 0.3)
			var body := MeshInstance3D.new()
			var cap := CapsuleMesh.new()
			cap.radius = 0.35
			cap.height = 1.8
			cap.material = mat
			body.mesh = cap
			body.position.y = 0.9
			n.add_child(body)
			var arrow := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.12, 0.12, 0.8)
			bm.material = mat
			arrow.mesh = bm
			arrow.position = Vector3(0, 1.5, -0.55)
			n.add_child(arrow)
		"patrol":
			mat.albedo_color = Color(0.3, 0.6, 1.0) if not sel else Color(1, 1, 0.3)
			var s := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.3
			sm.height = 0.6
			sm.material = mat
			s.mesh = sm
			s.position.y = 0.3
			n.add_child(s)
		"prop":
			var scene_path := "res://scenes/props/%s.tscn" % prop_type
			if ResourceLoader.exists(scene_path):
				var inst: Node = load(scene_path).instantiate()
				for c in inst.get_children():
					if c is MeshInstance3D:
						var copy: MeshInstance3D = c.duplicate()
						if sel:
							copy.material_override = mat
							mat.albedo_color = Color(1, 1, 0.3)
						n.add_child(copy)
				inst.free()
	return n

# ---------------------------------------------------------------- input

func _ui_has_mouse() -> bool:
	var hovered := get_viewport().gui_get_hovered_control()
	return hovered != null and hovered != ui

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			looking = mb.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if looking else Input.MOUSE_MODE_VISIBLE
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			cam_speed = minf(cam_speed * 1.2, 200.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			cam_speed = maxf(cam_speed / 1.2, 1.0)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and not _ui_has_mouse():
				_click(mb.position)
			elif not mb.pressed:
				dragging = false
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if looking:
			cam.rotation.y -= mm.relative.x * 0.003
			cam.rotation.x = clampf(cam.rotation.x - mm.relative.y * 0.003, -1.5, 1.5)
		elif dragging and not selected.is_empty():
			var hit := _pick(mm.position)
			if not hit.is_empty():
				_move_selected(hit["position"])
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if (k.keycode == KEY_DELETE or k.keycode == KEY_BACKSPACE) and not (get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is SpinBox):
			_delete_selected()
		elif k.keycode == KEY_ESCAPE:
			selected = {}
			_rebuild_markers()

func _process(delta: float) -> void:
	if not looking:
		return
	var dir := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W): dir.z -= 1
	if Input.is_physical_key_pressed(KEY_S): dir.z += 1
	if Input.is_physical_key_pressed(KEY_A): dir.x -= 1
	if Input.is_physical_key_pressed(KEY_D): dir.x += 1
	if Input.is_physical_key_pressed(KEY_E): dir.y += 1
	if Input.is_physical_key_pressed(KEY_Q): dir.y -= 1
	var spd := cam_speed * (3.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	cam.position += (cam.global_transform.basis * dir) * spd * delta

func _pick(screen: Vector2) -> Dictionary:
	var from := cam.project_ray_origin(screen)
	var to := from + cam.project_ray_normal(screen) * 2000.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 8)
	return get_world_3d().direct_space_state.intersect_ray(q)

func _click(screen: Vector2) -> void:
	var hit := _pick(screen)
	if tool == 0:
		_select_at(screen)
		dragging = not selected.is_empty()
		return
	if hit.is_empty():
		_status("Nothing to place on — import a model (or click the grid).")
		return
	var p: Vector3 = hit["position"]
	var yaw := cam.rotation_degrees.y
	match tool:
		1:
			data["spawns"].append(CustomMap.arr(p + Vector3(0, 0.05, 0)) + [snappedf(yaw, 1.0)])
			selected = {"kind": "spawn", "index": data["spawns"].size() - 1}
		2:
			data["patrol"].append(CustomMap.arr(p + Vector3(0, 0.05, 0)))
			selected = {"kind": "patrol", "index": data["patrol"].size() - 1}
		_:
			var type: String = PROP_FOR_TOOL[tool]
			var lift := 0.45 if type == "crate" else 0.55
			data["props"].append({"type": type, "pos": CustomMap.arr(p + Vector3(0, lift, 0)), "rot": [0.0, snappedf(randf() * 360.0, 1.0), 0.0]})
			selected = {"kind": "prop", "index": data["props"].size() - 1}
	_rebuild_markers()
	_update_counts()

func _select_at(screen: Vector2) -> void:
	var from := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	var best := {}
	var best_d := 1.2
	for m in marker_root.get_children():
		var c: Vector3 = (m as Node3D).global_position + Vector3(0, 0.6, 0)
		var t := (c - from).dot(dir)
		if t < 0.0:
			continue
		var d := (from + dir * t).distance_to(c)
		if d < best_d:
			best_d = d
			best = {"kind": m.get_meta("kind"), "index": m.get_meta("index")}
	selected = best
	_rebuild_markers()

func _move_selected(p: Vector3) -> void:
	match selected.get("kind", ""):
		"spawn":
			var s: Array = data["spawns"][selected["index"]]
			var yaw: float = s[3] if s.size() > 3 else 0.0
			data["spawns"][selected["index"]] = CustomMap.arr(p + Vector3(0, 0.05, 0)) + [yaw]
		"patrol":
			data["patrol"][selected["index"]] = CustomMap.arr(p + Vector3(0, 0.05, 0))
		"prop":
			var pr: Dictionary = data["props"][selected["index"]]
			pr["pos"] = CustomMap.arr(p + Vector3(0, 0.5, 0))
	_rebuild_markers()

func _delete_selected() -> void:
	match selected.get("kind", ""):
		"spawn": data["spawns"].remove_at(selected["index"])
		"patrol": data["patrol"].remove_at(selected["index"])
		"prop": data["props"].remove_at(selected["index"])
		_: return
	selected = {}
	_rebuild_markers()
	_update_counts()

# ---------------------------------------------------------------- models

func _import_pressed() -> void:
	file_dialog.popup_centered_ratio(0.7)

func _on_file_chosen(path: String) -> void:
	var ext := path.get_extension().to_lower()
	if not ext in MODEL_EXTS:
		_status("Unsupported file. Use .glb, .gltf or .fbx")
		return
	if not save_map():
		return
	var dest_dir := _map_dir().path_join("models")
	DirAccess.make_dir_recursive_absolute(dest_dir)
	var src_dir := path.get_base_dir()
	var err := DirAccess.copy_absolute(path, dest_dir.path_join(path.get_file()))
	if err != OK:
		_status("Copy failed (%d)" % err)
		return
	# bring along textures / buffers next to the model (and in a textures/ folder)
	for d in [src_dir, src_dir.path_join("textures"), src_dir.path_join("Textures")]:
		if not DirAccess.dir_exists_absolute(d):
			continue
		var rel: String = "" if d == src_dir else String(d).get_file()
		for f in DirAccess.get_files_at(d):
			if f.get_extension().to_lower() in SIDE_EXTS:
				var out := dest_dir.path_join(rel).path_join(f) if rel != "" else dest_dir.path_join(f)
				DirAccess.make_dir_recursive_absolute(out.get_base_dir())
				DirAccess.copy_absolute(d.path_join(f), out)
	data["models"].append({"file": "models/" + path.get_file(), "pos": [0.0, 0.0, 0.0], "rot": [0.0, 0.0, 0.0], "scale": 1.0, "collision": true})
	_add_model_node(data["models"].size() - 1)
	_sync_ui()
	model_list.select(data["models"].size() - 1)
	_on_model_selected(data["models"].size() - 1)
	save_map()
	_status("Imported " + path.get_file())

func _on_model_selected(i: int) -> void:
	sel_model = i
	var m: Dictionary = data["models"][i]
	var pos := CustomMap.v3(m.get("pos", [0, 0, 0]))
	var rot := CustomMap.v3(m.get("rot", [0, 0, 0]))
	for k in ["px", "py", "pz", "rx", "ry", "rz", "s"]:
		tf_spins[k].set_value_no_signal({"px": pos.x, "py": pos.y, "pz": pos.z, "rx": rot.x, "ry": rot.y, "rz": rot.z, "s": float(m.get("scale", 1.0))}[k])

func _on_tf_changed(_v: float) -> void:
	if sel_model < 0 or sel_model >= data["models"].size():
		return
	var m: Dictionary = data["models"][sel_model]
	m["pos"] = [tf_spins["px"].value, tf_spins["py"].value, tf_spins["pz"].value]
	m["rot"] = [tf_spins["rx"].value, tf_spins["ry"].value, tf_spins["rz"].value]
	m["scale"] = tf_spins["s"].value
	_apply_model_xform(sel_model)

func _remove_model() -> void:
	if sel_model < 0 or sel_model >= data["models"].size():
		return
	data["models"].remove_at(sel_model)
	sel_model = -1
	for c in geo_root.get_children():
		c.queue_free()
	for i in data["models"].size():
		_add_model_node(i)
	_sync_ui()

# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := Theme.new()
	th.default_font_size = 17
	ui.theme = th
	layer.add_child(ui)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.1, 0.92)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_right = 400
	ui.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	scroll.add_child(vb)

	vb.add_child(_header("MAP EDITOR"))
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Map name"
	name_edit.text_changed.connect(func(t: String) -> void: data["name"] = t)
	vb.add_child(name_edit)
	var row := HBoxContainer.new()
	row.add_child(_btn("New", _new_map))
	row.add_child(_btn("Save", func() -> void: save_map()))
	row.add_child(_btn("Play test", _play_test))
	row.add_child(_btn("Back", _back))
	vb.add_child(row)
	var orow := HBoxContainer.new()
	open_opt = OptionButton.new()
	open_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	orow.add_child(open_opt)
	orow.add_child(_btn("Open", func() -> void:
		if open_opt.selected >= 0 and open_opt.selected < custom_maps.size():
			_open_map(custom_maps[open_opt.selected]["path"])))
	vb.add_child(orow)

	vb.add_child(_header("MODELS"))
	vb.add_child(_btn("Import model (.glb / .gltf / .fbx)...", _import_pressed))
	model_list = ItemList.new()
	model_list.custom_minimum_size.y = 90
	model_list.item_selected.connect(_on_model_selected)
	vb.add_child(model_list)
	var grid := GridContainer.new()
	grid.columns = 4
	for row_def in [["Pos", "px", "py", "pz", 0.1], ["Rot", "rx", "ry", "rz", 1.0]]:
		var l := Label.new()
		l.text = row_def[0]
		grid.add_child(l)
		for k in [row_def[1], row_def[2], row_def[3]]:
			var s := SpinBox.new()
			s.min_value = -10000
			s.max_value = 10000
			s.step = row_def[4]
			s.custom_minimum_size.x = 100
			s.value_changed.connect(_on_tf_changed)
			tf_spins[k] = s
			grid.add_child(s)
	var sl := Label.new()
	sl.text = "Scale"
	grid.add_child(sl)
	var ss := SpinBox.new()
	ss.min_value = 0.001
	ss.max_value = 1000
	ss.step = 0.01
	ss.value = 1.0
	ss.value_changed.connect(_on_tf_changed)
	tf_spins["s"] = ss
	grid.add_child(ss)
	vb.add_child(grid)
	vb.add_child(_btn("Remove selected model", _remove_model))

	vb.add_child(_header("TOOLS  (left click in the view)"))
	var tg := ButtonGroup.new()
	var tgrid := GridContainer.new()
	tgrid.columns = 2
	for i in TOOLS.size():
		var b := Button.new()
		b.text = TOOLS[i]
		b.toggle_mode = true
		b.button_group = tg
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: tool = i)
		tool_btns.append(b)
		tgrid.add_child(b)
	tool_btns[1].button_pressed = true
	vb.add_child(tgrid)
	vb.add_child(_btn("Delete selected marker (Del)", _delete_selected))
	var srow := HBoxContainer.new()
	var sml := Label.new()
	sml.text = "Spawns"
	srow.add_child(sml)
	spawn_mode_opt = OptionButton.new()
	spawn_mode_opt.add_item("Placed spawn points")
	spawn_mode_opt.add_item("Random (anywhere walkable)")
	spawn_mode_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spawn_mode_opt.item_selected.connect(func(i: int) -> void: data["spawn_mode"] = "random" if i == 1 else "placed")
	srow.add_child(spawn_mode_opt)
	vb.add_child(srow)
	var krow := HBoxContainer.new()
	var kl := Label.new()
	kl.text = "Kill height (fall death)"
	krow.add_child(kl)
	kill_spin = SpinBox.new()
	kill_spin.min_value = -10000
	kill_spin.max_value = 10000
	kill_spin.value_changed.connect(func(v: float) -> void: data["kill_height"] = v)
	krow.add_child(kill_spin)
	vb.add_child(krow)
	vb.add_child(_btn("Set spectator view = current camera", func() -> void:
		data["spectator"] = CustomMap.arr(cam.position) + [snappedf(cam.rotation_degrees.x, 0.1), snappedf(cam.rotation_degrees.y, 0.1)]
		_status("Spectator camera set")))

	vb.add_child(_header("ENVIRONMENT"))
	for c in [["sky_top", "Sky top"], ["sky_horizon", "Horizon"], ["ground", "Ground"], ["sun_color", "Sun colour"], ["fog_color", "Fog colour"]]:
		var r := HBoxContainer.new()
		var l := Label.new()
		l.text = c[1]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(l)
		var cp := ColorPickerButton.new()
		cp.custom_minimum_size = Vector2(90, 28)
		var key: String = c[0]
		cp.color_changed.connect(func(col: Color) -> void: _set_env(key, "#" + col.to_html(false)))
		env_ctrls[key] = cp
		r.add_child(cp)
		vb.add_child(r)
	for c in [["sun_pitch", "Sun pitch", -90.0, 0.0, 1.0], ["sun_yaw", "Sun yaw", -180.0, 180.0, 1.0],
			["sun_energy", "Sun energy", 0.0, 4.0, 0.05], ["ambient", "Ambient", 0.0, 3.0, 0.05], ["fog", "Fog density", 0.0, 0.1, 0.001]]:
		var l := Label.new()
		l.text = c[1]
		vb.add_child(l)
		var s := HSlider.new()
		s.min_value = c[2]
		s.max_value = c[3]
		s.step = c[4]
		var key: String = c[0]
		s.value_changed.connect(func(v: float) -> void: _set_env(key, v))
		env_ctrls[key] = s
		vb.add_child(s)
	var sh := CheckBox.new()
	sh.text = "Sun shadows"
	sh.toggled.connect(func(on: bool) -> void: _set_env("shadows", on))
	env_ctrls["shadows"] = sh
	vb.add_child(sh)

	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color(0.7, 0.9, 1.0))
	vb.add_child(status)
	var help := Label.new()
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", 14)
	help.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	help.text = "Hold RMB + WASD/QE to fly (Shift = fast, wheel = speed). LMB places with the selected tool. Select tool: click a marker, drag to move, Del to remove."
	vb.add_child(help)

	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.use_native_dialog = true
	file_dialog.filters = PackedStringArray(["*.glb, *.gltf, *.fbx ; 3D models"])
	file_dialog.file_selected.connect(_on_file_chosen)
	ui.add_child(file_dialog)
	_refresh_open_list()

func _header(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", Color(1, 0.65, 0.15))
	return l

func _btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b

func _set_env(key: String, v) -> void:
	data["env"][key] = v
	CustomMap.apply_env(map_root, data["env"])

func _sync_ui() -> void:
	name_edit.text = data.get("name", "")
	model_list.clear()
	for m in data["models"]:
		model_list.add_item(String(m.get("file", "?")).get_file())
	spawn_mode_opt.selected = 1 if data.get("spawn_mode", "placed") == "random" else 0
	kill_spin.set_value_no_signal(float(data.get("kill_height", -40.0)))
	var env: Dictionary = data["env"]
	for k in env_ctrls:
		var c = env_ctrls[k]
		if c is ColorPickerButton:
			c.color = Color(env.get(k, "#ffffff"))
		elif c is HSlider:
			c.set_value_no_signal(float(env.get(k, 0.0)))
		elif c is CheckBox:
			c.set_pressed_no_signal(bool(env.get(k, true)))
	_update_counts()

func _update_counts() -> void:
	_status("%d spawns, %d patrol points, %d props" % [data["spawns"].size(), data["patrol"].size(), data["props"].size()])

func _refresh_open_list() -> void:
	custom_maps = []
	open_opt.clear()
	for m in Game.list_maps():
		if m["custom"]:
			custom_maps.append(m)
			open_opt.add_item(m["name"].trim_suffix("  (custom)"))

func _status(t: String) -> void:
	if status:
		status.text = t

func _play_test() -> void:
	if data["spawns"].is_empty() and data.get("spawn_mode", "placed") == "placed":
		data["spawn_mode"] = "random"
	if not save_map():
		return
	Game.map_path = _map_dir().path_join("map.json")
	Game.mode = "solo"
	Game.save_settings()
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _back() -> void:
	get_tree().change_scene_to_file("res://scenes/menu.tscn")
