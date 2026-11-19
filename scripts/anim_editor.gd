## Weapon Animation Editor (main menu -> ANIMATION EDITOR).
##
## For every weapon, in first person and third person:
##   * pick which clip plays for each action, and its speed
##   * set the weapon's rest offset (position / rotation / scale)
##   * add simple keyframes (position + rotation offsets) on a timeline, on top of the clip.
##     Use them to tune a clip or to animate actions that have no clip at all.
## Saved per weapon as res://weapons/anim/<weapon>.tres (see WeaponAnimProfile).
##
## View controls: LMB drag = move weapon, Shift + LMB drag = rotate, wheel = push/pull
## (third person: wheel = zoom, Ctrl + wheel = push/pull, RMB drag = orbit camera).
## In KEY mode, moving the weapon writes a key at the playhead (creating one if needed).
extends Node

const VIEWMODEL_FOV := 58.7
const ACCENT := Color(1, 0.65, 0.15)

# ---- state
var weapons: Array = []
var wi := 0
var fp := true
var action := "idle"
var t := 0.0
var playing := false
var looping := true
var edit_key_mode := false
var sel_key := -1
var profiles := {}            # weapon file -> working WeaponAnimProfile
var dirty := {}               # weapon file -> true
var key_clipboard: Array = []
var preview_char := ""
var _suppress := false

# ---- 3D
var sv: SubViewport
var view_box: SubViewportContainer
var cam: Camera3D
var fp_pivot: Node3D
var vm: WeaponModel
var tp_root: Node3D
var cm: CharacterModel
var tp_weapon: WeaponModel
var orbit := Vector2(deg_to_rad(-35.0), deg_to_rad(-8.0))   # yaw, pitch
var orbit_dist := 2.4
var orbit_target := Vector3(0, 1.25, 0)
var _drag := 0                # 0 none, 1 move/rotate, 2 orbit

# ---- UI
var weapon_opt: OptionButton
var fp_btn: Button
var tp_btn: Button
var action_list: ItemList
var char_row: Control
var char_opt: OptionButton
var clip_opt: OptionButton
var speed_spin: SpinBox
var rest_btn: Button
var key_btn: Button
var edit_title: Label
var f_pos: Array[SpinBox] = []
var f_rot: Array[SpinBox] = []
var f_scale: SpinBox
var scale_row: Control
var key_time_row: Control
var key_time: SpinBox
var timeline: Timeline
var time_label: Label
var play_btn: Button
var loop_chk: CheckBox
var status: Label
var info: Label


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	weapons = Weapons.ladder().weapons.filter(func(w): return w != null)
	preview_char = Game.resolve_character(Game.character)
	_build_ui()
	_build_world()
	if Game.has_meta("anim_editor_weapon"):
		wi = clampi(int(Game.get_meta("anim_editor_weapon")), 0, weapons.size() - 1)
		fp = bool(Game.get_meta("anim_editor_fp", true))
	weapon_opt.select(wi)
	_load_weapon()

# =============================================================== data helpers

func weapon() -> WeaponData:
	return weapons[wi]

func prof() -> WeaponAnimProfile:
	var f := WeaponAnimProfile.file_name(weapon())
	if not profiles.has(f):
		profiles[f] = WeaponAnimProfile.for_weapon(weapon()).duplicate(true)
	return profiles[f]

func _mark_dirty() -> void:
	dirty[WeaponAnimProfile.file_name(weapon())] = true
	_set_status("Unsaved changes", Color(1, 0.8, 0.4))

func _keys() -> Array:
	var d := prof().keys(fp)
	if not d.has(action):
		d[action] = []
	return d[action]

func _sort_keys() -> void:
	var k := _keys()
	var sel = k[sel_key] if sel_key >= 0 and sel_key < k.size() else null
	k.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
	sel_key = k.find(sel) if sel != null else -1

func _clean_keys() -> void:
	for d in [prof().fp_keys, prof().tp_keys]:
		for a in d.keys():
			if (d[a] as Array).is_empty():
				d.erase(a)

func hold_slot() -> String:
	match weapon().hold_pose:
		"melee": return "hold_melee"
		"throwable": return "hold_throwable"
	return "aim"

## Actions this weapon actually uses (shown first, marked with a dot).
func used_actions() -> Array:
	var w := weapon()
	if fp:
		var u := ["idle", "walk", "sprint", "crouch_idle", "crouch_walk", "draw", "melee"]
		match w.behavior:
			"gun", "needler":
				u += ["fire", "reload"]
				if w.can_aim:
					u += ["ads_idle", "ads_walk", "ads_in", "ads_out", "ads_fire"]
				if w.shell_reload:
					u += ["reload_start", "reload_step", "reload_end"]
			"gravity":
				u += ["fire"]
			"grenade":
				u += ["throw"]
			"melee":
				u += ["swing", "swing_alt"]
				if w.lunge_range > 0.0:
					u += ["lunge"]
		return u
	var tu := [hold_slot(), w.tp_attack_action, "punch"]
	if hold_slot() == "aim":
		tu += ["aim_up", "aim_down"]
	if w.uses_ammo():
		tu.append("reload")
	return tu

func action_names() -> Array:
	var all: Array = WeaponAnimProfile.FP_ACTIONS if fp else WeaponAnimProfile.TP_SLOTS
	var used := used_actions()
	var out := []
	for a in all:
		if a in used:
			out.append(a)
	for a in all:
		if not a in used:
			out.append(a)
	return out

func is_loop(a: String) -> bool:
	return a in (WeaponAnimProfile.FP_LOOPS if fp else WeaponAnimProfile.TP_LOOPS)

## Length of the current action in clip/key time.
func natural_length() -> float:
	var l := 0.0
	if fp and vm:
		l = vm.editor_length(StringName(action))
	elif not fp and cm:
		l = cm.slot_length(action)
		l = maxf(l, WeaponAnimProfile.keys_length(prof().keys_of(false, action)))
	return l

func span() -> float:
	return maxf(maxf(natural_length(), WeaponAnimProfile.keys_length(_keys()) + 0.25), 1.0)

# =============================================================== 3D

func _build_world() -> void:
	sv = SubViewport.new()
	sv.own_world_3d = true
	sv.msaa_3d = Viewport.MSAA_2X
	view_box.add_child(sv)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.35, 0.5, 0.75)
	sm.sky_horizon_color = Color(0.75, 0.8, 0.85)
	sm.ground_bottom_color = Color(0.2, 0.2, 0.2)
	sm.ground_horizon_color = Color(0.5, 0.5, 0.5)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -30, 0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sv.add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.32, 0.34, 0.33)
	pm.material = fm
	floor_mi.mesh = pm
	sv.add_child(floor_mi)
	# a few reference boxes so motion reads in first person
	for i in 5:
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1, 1 + i % 3, 1)
		var mm := StandardMaterial3D.new()
		mm.albedo_color = Color.from_hsv(0.08 * i, 0.35, 0.7)
		bm.material = mm
		b.mesh = bm
		b.position = Vector3(-4 + i * 2, bm.size.y / 2.0, -7 - (i % 2) * 3)
		sv.add_child(b)
	cam = Camera3D.new()
	cam.near = 0.01
	cam.far = 200.0
	sv.add_child(cam)
	cam.current = true
	fp_pivot = Node3D.new()
	cam.add_child(fp_pivot)
	tp_root = Node3D.new()
	sv.add_child(tp_root)

func _rebuild_preview() -> void:
	if vm:
		vm.queue_free()
		vm = null
	if tp_weapon:
		tp_weapon.queue_free()
		tp_weapon = null
	var w := weapon()
	if fp:
		tp_root.visible = false
		cam.fov = VIEWMODEL_FOV
		cam.transform = Transform3D(Basis(), Vector3(0, 1.6, 0))
		if w.view_model:
			vm = w.view_model.instantiate() as WeaponModel
			if vm:
				vm.editor_mode = true
				fp_pivot.add_child(vm)
	else:
		tp_root.visible = true
		cam.fov = 50.0
		if cm == null or cm.char_path != preview_char:
			if cm:
				cm.queue_free()
			cm = CharacterModel.new()
			tp_root.add_child(cm)
			cm.setup(preview_char)
		if w.world_model:
			var inst := w.world_model.instantiate()
			if inst is WeaponModel:
				tp_weapon = inst
				tp_weapon.editor_mode = true
				cm.get_weapon_socket().add_child(tp_weapon)
			else:
				inst.queue_free()
		_update_orbit()

func _update_orbit() -> void:
	if fp:
		return
	var b := Basis.from_euler(Vector3(orbit.y, orbit.x, 0))
	cam.transform = Transform3D(b, orbit_target + b.z * orbit_dist)

## Pose everything at the playhead with the working (unsaved) profile.
func _pose() -> void:
	var p := prof()
	if fp:
		if vm:
			vm.editor_pose(StringName(action), t, p, true)
	else:
		if cm:
			cm.set_weapon_clips(p.tp_clips, p.tp_speed)
			cm.editor_pose(action, t)
		if tp_weapon:
			tp_weapon.editor_pose(StringName(action), t, p, false, action if action == hold_slot() else "")
	timeline.queue_redraw()
	time_label.text = "%.2f s  /  %.2f s%s" % [t, natural_length(), "" if natural_length() > 0.0 else "  (no clip / keys yet)"]

func _process(delta: float) -> void:
	if playing:
		var p := prof()
		t += delta * p.speed_of(fp, action)
		var end := natural_length()
		if end <= 0.0:
			end = span()
		if t > end:
			if looping:
				t = fmod(t, end) if end > 0.0 else 0.0
			else:
				t = end
				_set_playing(false)
		_pose()

# =============================================================== selection / sync

func _load_weapon() -> void:
	weapon_opt.select(wi)
	Game.set_meta("anim_editor_weapon", wi)
	Game.set_meta("anim_editor_fp", fp)
	fp_btn.button_pressed = fp
	tp_btn.button_pressed = not fp
	char_row.visible = not fp
	_rebuild_preview()
	_fill_actions()
	var names := action_names()
	if not action in names:
		action = names[0]
	_select_action(action)

func _fill_actions() -> void:
	action_list.clear()
	var used := used_actions()
	var p := prof()
	for a in action_names():
		var label: String = WeaponAnimProfile.TP_LABELS.get(a, a) if not fp else a
		var tags := []
		if String(p.clips(fp).get(a, "")) != "":
			tags.append("clip")
		var nk := p.keys_of(fp, a).size()
		if nk > 0:
			tags.append("%d keys" % nk)
		if float(p.speeds(fp).get(a, 1.0)) != 1.0:
			tags.append("x%.2f" % float(p.speeds(fp)[a]))
		var txt := ("●  " if a in used else "    ") + label
		if not tags.is_empty():
			txt += "   [" + ", ".join(tags) + "]"
		var i := action_list.add_item(txt)
		action_list.set_item_metadata(i, a)
		if not a in used:
			action_list.set_item_custom_fg_color(i, Color(0.6, 0.6, 0.65))

func _select_action(a: String) -> void:
	action = a
	for i in action_list.item_count:
		if action_list.get_item_metadata(i) == a:
			action_list.select(i)
			action_list.ensure_current_is_visible()
	t = 0.0
	sel_key = -1
	looping = is_loop(a)
	loop_chk.button_pressed = looping
	_fill_clips()
	_pose()
	_sync_fields()
	_set_playing(true)

func _fill_clips() -> void:
	_suppress = true
	clip_opt.clear()
	var cur := String(prof().clips(fp).get(action, ""))
	var def := ""
	var names := PackedStringArray()
	if fp:
		if vm:
			def = vm.default_clip(action)
			names = vm.clip_list()
	else:
		def = WeaponAnimProfile.TP_DEFAULT_CLIPS.get(action, "")
		names = AnimLib.all_clip_names()
	clip_opt.add_item("Default  (%s)" % (def if def != "" else "none"))
	clip_opt.set_item_metadata(0, "")
	clip_opt.add_item("None (keyframes only)")
	clip_opt.set_item_metadata(1, "-")
	var sel := 0 if cur == "" else (1 if cur == "-" else -1)
	for n in names:
		clip_opt.add_item(n)
		var i := clip_opt.item_count - 1
		clip_opt.set_item_metadata(i, n)
		if n == cur:
			sel = i
	if sel < 0:
		clip_opt.add_item(cur + "  (missing)")
		clip_opt.set_item_metadata(clip_opt.item_count - 1, cur)
		sel = clip_opt.item_count - 1
	clip_opt.select(sel)
	speed_spin.value = prof().speed_of(fp, action)
	_suppress = false

func _sync_fields() -> void:
	_suppress = true
	var k := _keys()
	var have_key := sel_key >= 0 and sel_key < k.size()
	rest_btn.button_pressed = not edit_key_mode
	key_btn.button_pressed = edit_key_mode
	scale_row.visible = not edit_key_mode
	key_time_row.visible = edit_key_mode and have_key
	var pos := Vector3.ZERO
	var rot := Vector3.ZERO
	if edit_key_mode:
		edit_title.text = ("KEY %d of %d  (offset from rest)" % [sel_key + 1, k.size()]) if have_key \
			else "KEY MODE - move the weapon to add a key at the playhead"
		if have_key:
			pos = k[sel_key]["pos"]
			rot = k[sel_key]["rot"]
			key_time.value = float(k[sel_key]["t"])
	else:
		edit_title.text = "REST POSE  (%s, every action)" % ("first person" if fp else "third person")
		var r := prof().rest(fp)
		pos = r[0]
		rot = r[1]
		f_scale.value = r[2]
	for i in 3:
		f_pos[i].value = pos[i]
		f_rot[i].value = rot[i]
	_suppress = false
	info.text = _info_text()

func _info_text() -> String:
	var w := weapon()
	var s := "%s  -  %s view\n" % [w.display_name, "first-person" if fp else "third-person"]
	if fp:
		s += "Clips come from this weapon's own first-person model."
	else:
		s += "Clips can be any clip from the animation packs. Holds/aims affect the upper body; legs keep walking.\nThis weapon holds as: %s" % WeaponAnimProfile.TP_LABELS.get(hold_slot(), hold_slot())
	return s

# =============================================================== edits

func _target_values() -> Array:
	## [pos, rot] currently being edited (creates a key at the playhead in key mode).
	if edit_key_mode:
		var k := _keys()
		if sel_key < 0 or sel_key >= k.size():
			sel_key = _key_at(t)
			if sel_key < 0:
				var s := WeaponAnimProfile.sample(k, t)
				k.append({"t": snappedf(t, 0.01), "pos": s[0], "rot": s[1]})
				sel_key = k.size() - 1
				_sort_keys()
				_fill_actions_keep()
		return [k[sel_key]["pos"], k[sel_key]["rot"]]
	var r := prof().rest(fp)
	return [r[0], r[1]]

func _write_values(pos: Vector3, rot: Vector3) -> void:
	if edit_key_mode:
		var k := _keys()
		k[sel_key]["pos"] = pos
		k[sel_key]["rot"] = rot
	elif fp:
		prof().fp_pos = pos
		prof().fp_rot = rot
	else:
		prof().tp_pos = pos
		prof().tp_rot = rot
	_mark_dirty()
	_pose()

func _key_at(time: float) -> int:
	var k := _keys()
	for i in k.size():
		if absf(float(k[i]["t"]) - time) < 0.006:
			return i
	return -1

func _on_field_changed(_v: float) -> void:
	if _suppress:
		return
	_target_values()
	_write_values(Vector3(f_pos[0].value, f_pos[1].value, f_pos[2].value),
		Vector3(f_rot[0].value, f_rot[1].value, f_rot[2].value))
	_sync_fields()

func _on_scale_changed(v: float) -> void:
	if _suppress:
		return
	if fp:
		prof().fp_scale = v
	else:
		prof().tp_scale = v
	_mark_dirty()
	_pose()

func _on_key_time_changed(v: float) -> void:
	if _suppress or sel_key < 0:
		return
	_keys()[sel_key]["t"] = v
	_sort_keys()
	t = v
	_mark_dirty()
	_pose()
	_sync_fields()

func _on_clip_selected(i: int) -> void:
	if _suppress:
		return
	var c: String = clip_opt.get_item_metadata(i)
	var d := prof().clips(fp)
	if c == "":
		d.erase(action)
	else:
		d[action] = c
	_mark_dirty()
	t = 0.0
	_fill_actions_keep()
	_pose()

func _on_speed_changed(v: float) -> void:
	if _suppress:
		return
	if is_equal_approx(v, 1.0):
		prof().speeds(fp).erase(action)
	else:
		prof().speeds(fp)[action] = v
	_mark_dirty()
	_fill_actions_keep()

func _fill_actions_keep() -> void:
	var scroll := action_list.get_v_scroll_bar().value
	_fill_actions()
	for i in action_list.item_count:
		if action_list.get_item_metadata(i) == action:
			action_list.select(i)
	action_list.get_v_scroll_bar().value = scroll

func _add_key() -> void:
	edit_key_mode = true
	var k := _keys()
	sel_key = _key_at(t)
	if sel_key < 0:
		var s := WeaponAnimProfile.sample(k, t)
		k.append({"t": snappedf(t, 0.01), "pos": s[0], "rot": s[1]})
		sel_key = k.size() - 1
		_sort_keys()
	_set_playing(false)
	_mark_dirty()
	_fill_actions_keep()
	_sync_fields()
	_pose()

func _delete_key() -> void:
	var k := _keys()
	if sel_key >= 0 and sel_key < k.size():
		k.remove_at(sel_key)
		sel_key = -1
		_mark_dirty()
		_fill_actions_keep()
		_sync_fields()
		_pose()

func _jump_key(dir: int) -> void:
	var k := _keys()
	if k.is_empty():
		return
	_set_playing(false)
	var best := -1
	for i in k.size():
		var kt := float(k[i]["t"])
		if (dir > 0 and kt > t + 0.004) or (dir < 0 and kt < t - 0.004):
			if best < 0 or (dir > 0 and kt < float(k[best]["t"])) or (dir < 0 and kt > float(k[best]["t"])):
				best = i
	if best >= 0:
		select_key(best)

func select_key(i: int) -> void:
	sel_key = i
	t = float(_keys()[i]["t"])
	edit_key_mode = true
	_set_playing(false)
	_sync_fields()
	_pose()

func _copy_keys() -> void:
	key_clipboard = _keys().duplicate(true)
	_set_status("Copied %d keys" % key_clipboard.size(), Color(0.7, 0.9, 1))

func _paste_keys() -> void:
	if key_clipboard.is_empty():
		return
	prof().keys(fp)[action] = key_clipboard.duplicate(true)
	sel_key = -1
	_mark_dirty()
	_fill_actions_keep()
	_sync_fields()
	_pose()

func _clear_keys() -> void:
	prof().keys(fp).erase(action)
	sel_key = -1
	_mark_dirty()
	_fill_actions_keep()
	_sync_fields()
	_pose()

func _reset_action() -> void:
	var p := prof()
	p.clips(fp).erase(action)
	p.speeds(fp).erase(action)
	p.keys(fp).erase(action)
	sel_key = -1
	_mark_dirty()
	_fill_actions_keep()
	_fill_clips()
	_sync_fields()
	_pose()

func _reset_rest() -> void:
	if fp:
		prof().fp_pos = Vector3.ZERO
		prof().fp_rot = Vector3.ZERO
		prof().fp_scale = 1.0
	else:
		prof().tp_pos = Vector3.ZERO
		prof().tp_rot = Vector3.ZERO
		prof().tp_scale = 1.0
	_mark_dirty()
	_sync_fields()
	_pose()

func _set_playing(v: bool) -> void:
	playing = v
	play_btn.text = "❚❚  PAUSE" if v else "▶  PLAY"

func _save() -> void:
	var n := 0
	for i in weapons.size():
		var f := WeaponAnimProfile.file_name(weapons[i])
		if dirty.has(f) and profiles.has(f):
			var keep := wi
			wi = i
			_clean_keys()
			wi = keep
			var copy: WeaponAnimProfile = profiles[f].duplicate(true)
			if WeaponAnimProfile.save_for(weapons[i], copy) != OK:
				_set_status("Could not save " + f, Color(1, 0.4, 0.35))
				return
			n += 1
	dirty.clear()
	var where := "res://weapons/anim/" if OS.has_feature("editor") else "user://weapon_anims/"
	_set_status("Saved %d weapon%s to %s" % [n, "" if n == 1 else "s", where], Color(0.5, 1, 0.6))

func _revert() -> void:
	var f := WeaponAnimProfile.file_name(weapon())
	profiles.erase(f)
	dirty.erase(f)
	sel_key = -1
	_load_weapon()
	_set_status("Reverted %s" % weapon().display_name, Color(0.7, 0.9, 1))

func _test_in_game() -> void:
	if not dirty.is_empty():
		_save()
	Game.mode = "solo"
	Game.test_weapon_level = wi
	Game.return_scene = "res://scenes/anim_editor.tscn"
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _back() -> void:
	get_tree().change_scene_to_file("res://scenes/menu.tscn")

func _set_status(s: String, c: Color) -> void:
	status.text = s
	status.add_theme_color_override("font_color", c)

# =============================================================== view input

func _on_view_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_drag = 1 if mb.pressed else 0
			if mb.pressed:
				_set_playing(false)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and not fp:
			_drag = 2 if mb.pressed else 0
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var d := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			if not fp and not mb.ctrl_pressed:
				orbit_dist = clampf(orbit_dist * (0.9 if d > 0 else 1.1), 0.6, 8.0)
				_update_orbit()
			else:
				_set_playing(false)
				_nudge_world(-cam.global_basis.z * d * (0.01 if fp else 0.02))
	elif e is InputEventMouseMotion and _drag != 0:
		var mm := e as InputEventMouseMotion
		if _drag == 2:
			orbit.x -= mm.relative.x * 0.008
			orbit.y = clampf(orbit.y - mm.relative.y * 0.008, -1.4, 1.2)
			_update_orbit()
		elif mm.shift_pressed:
			var v := _target_values()
			_write_values(v[0], v[1] + Vector3(mm.relative.y, mm.relative.x, 0) * 0.4)
			_sync_fields()
		else:
			var px := (0.0009 if fp else 0.0025) * (1.0 if fp else orbit_dist / 2.4)
			_nudge_world((cam.global_basis.x * mm.relative.x - cam.global_basis.y * mm.relative.y) * px)

## Moves the edited target by a world-space amount (converted into the weapon's parent space).
func _nudge_world(d: Vector3) -> void:
	var node: Node3D = vm if fp else tp_weapon
	if node == null or node.get_parent() == null:
		return
	var parent := node.get_parent() as Node3D
	var local := parent.global_transform.basis.inverse() * d
	var v := _target_values()
	_write_values(v[0] + local, v[1])
	_sync_fields()

func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	match k.keycode:
		KEY_SPACE:
			_set_playing(not playing)
		KEY_K:
			_add_key()
		KEY_DELETE:
			_delete_key()
		KEY_COMMA:
			_jump_key(-1)
		KEY_PERIOD:
			_jump_key(1)
		KEY_S:
			if k.ctrl_pressed:
				_save()

# =============================================================== UI construction

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var th := Theme.new()
	th.default_font_size = 16
	root.theme = th
	layer.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.055, 0.07)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.add_theme_constant_override("separation", 0)
	root.add_child(hb)

	# ---------------- left: weapon / view / actions
	var left := _panel(330)
	hb.add_child(left)
	var lv := _vbox(left)
	lv.add_child(_header("ANIMATION EDITOR"))
	lv.add_child(_small("Weapon"))
	weapon_opt = OptionButton.new()
	for i in weapons.size():
		weapon_opt.add_item("%d. %s" % [i + 1, weapons[i].display_name])
	weapon_opt.item_selected.connect(func(i: int) -> void:
		wi = i
		sel_key = -1
		_load_weapon())
	lv.add_child(weapon_opt)
	var vrow := HBoxContainer.new()
	fp_btn = _toggle("FIRST PERSON", func() -> void: _set_view(true))
	tp_btn = _toggle("THIRD PERSON", func() -> void: _set_view(false))
	vrow.add_child(fp_btn)
	vrow.add_child(tp_btn)
	lv.add_child(vrow)
	char_row = VBoxContainer.new()
	char_row.add_child(_small("Preview character"))
	char_opt = OptionButton.new()
	var cat := Game.catalog()
	var csel := 0
	for i in cat.size():
		char_opt.add_item(cat[i]["name"])
		char_opt.set_item_metadata(i, cat[i]["path"])
		if cat[i]["path"] == preview_char:
			csel = i
	if char_opt.item_count > 0:
		char_opt.select(csel)
	char_opt.item_selected.connect(func(i: int) -> void:
		preview_char = char_opt.get_item_metadata(i)
		_rebuild_preview()
		_pose())
	char_row.add_child(char_opt)
	lv.add_child(char_row)
	lv.add_child(_small("Actions   (● = used by this weapon)"))
	action_list = ItemList.new()
	action_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	action_list.item_selected.connect(func(i: int) -> void: _select_action(action_list.get_item_metadata(i)))
	lv.add_child(action_list)
	info = _small("")
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(info)

	# ---------------- center: view + timeline
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 0)
	hb.add_child(center)
	view_box = SubViewportContainer.new()
	view_box.stretch = true
	view_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_box.gui_input.connect(_on_view_input)
	center.add_child(view_box)
	var tl_panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.11)
	sb.set_content_margin_all(10)
	tl_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(tl_panel)
	var tv := VBoxContainer.new()
	tl_panel.add_child(tv)
	var row1 := HBoxContainer.new()
	play_btn = _btn("▶  PLAY", func() -> void: _set_playing(not playing))
	play_btn.size_flags_horizontal = 0
	play_btn.custom_minimum_size.x = 120
	row1.add_child(play_btn)
	loop_chk = CheckBox.new()
	loop_chk.text = "Loop"
	loop_chk.toggled.connect(func(v: bool) -> void: looping = v)
	row1.add_child(loop_chk)
	time_label = Label.new()
	time_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row1.add_child(time_label)
	row1.add_child(_small("Speed"))
	speed_spin = _spin(0.1, 4.0, 0.05)
	speed_spin.value = 1.0
	speed_spin.value_changed.connect(_on_speed_changed)
	row1.add_child(speed_spin)
	tv.add_child(row1)
	timeline = Timeline.new()
	timeline.editor = self
	timeline.custom_minimum_size.y = 64
	tv.add_child(timeline)
	var row2 := HBoxContainer.new()
	for b in [["◀ PREV KEY  ( , )", func() -> void: _jump_key(-1)],
			["+ KEY HERE  (K)", _add_key],
			["DELETE KEY  (Del)", _delete_key],
			["NEXT KEY ▶  ( . )", func() -> void: _jump_key(1)],
			["COPY KEYS", _copy_keys], ["PASTE KEYS", _paste_keys], ["CLEAR KEYS", _clear_keys]]:
		row2.add_child(_btn(b[0], b[1]))
	tv.add_child(row2)
	var help := _small("View: LMB drag = move   Shift+LMB = rotate   Wheel = push/pull" +
		"   |   3rd person: RMB drag = orbit, Wheel = zoom, Ctrl+Wheel = push/pull   |   Space = play/pause, Ctrl+S = save")
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tv.add_child(help)

	# ---------------- right: clip / transform / save
	var right := _panel(360)
	hb.add_child(right)
	var rv := _vbox(right)
	rv.add_child(_header("CLIP"))
	clip_opt = OptionButton.new()
	clip_opt.fit_to_longest_item = false
	clip_opt.item_selected.connect(_on_clip_selected)
	rv.add_child(clip_opt)
	rv.add_child(_header("EDIT"))
	var mrow := HBoxContainer.new()
	rest_btn = _toggle("REST POSE", func() -> void:
		edit_key_mode = false
		_sync_fields())
	key_btn = _toggle("KEYS", func() -> void:
		edit_key_mode = true
		sel_key = _key_at(t)
		_set_playing(false)
		_sync_fields())
	mrow.add_child(rest_btn)
	mrow.add_child(key_btn)
	rv.add_child(mrow)
	edit_title = _small("")
	edit_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	edit_title.add_theme_color_override("font_color", Color(0.75, 0.85, 1))
	rv.add_child(edit_title)
	key_time_row = HBoxContainer.new()
	key_time_row.add_child(_small("Key time (s)"))
	key_time = _spin(0.0, 30.0, 0.01)
	key_time.value_changed.connect(_on_key_time_changed)
	key_time_row.add_child(key_time)
	rv.add_child(key_time_row)
	rv.add_child(_small("Position (m)"))
	var prow := HBoxContainer.new()
	for i in 3:
		var s := _spin(-3.0, 3.0, 0.002)
		s.prefix = ["X", "Y", "Z"][i]
		s.value_changed.connect(_on_field_changed)
		f_pos.append(s)
		prow.add_child(s)
	rv.add_child(prow)
	rv.add_child(_small("Rotation (degrees)"))
	var rrow := HBoxContainer.new()
	for i in 3:
		var s := _spin(-360.0, 360.0, 0.5)
		s.prefix = ["X", "Y", "Z"][i]
		s.value_changed.connect(_on_field_changed)
		f_rot.append(s)
		rrow.add_child(s)
	rv.add_child(rrow)
	scale_row = HBoxContainer.new()
	scale_row.add_child(_small("Scale"))
	f_scale = _spin(0.05, 10.0, 0.01)
	f_scale.value = 1.0
	f_scale.value_changed.connect(_on_scale_changed)
	scale_row.add_child(f_scale)
	rv.add_child(scale_row)
	var rrow2 := HBoxContainer.new()
	rrow2.add_child(_btn("RESET REST POSE", _reset_rest))
	rrow2.add_child(_btn("RESET ACTION", _reset_action))
	rv.add_child(rrow2)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(spacer)
	var tips := _small("Rest pose moves the weapon for every action in this view.\n" +
		"Keys are offsets from the rest pose. They are layered on top of the clip and blend smoothly between keys.\n" +
		"An action with keys but no clip still plays, so you can animate weapons that have no clips.")
	tips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(tips)
	status = _small("")
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(status)
	rv.add_child(_btn("TEST IN GAME", _test_in_game))
	var srow := HBoxContainer.new()
	srow.add_child(_btn("SAVE", _save))
	srow.add_child(_btn("REVERT", _revert))
	srow.add_child(_btn("BACK", _back))
	rv.add_child(srow)

func _set_view(v: bool) -> void:
	fp = v
	sel_key = -1
	_load_weapon()

func _panel(w: float) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.1)
	sb.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.x = w
	return p

func _vbox(parent: Control) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	parent.add_child(v)
	return v

func _header(s: String) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", ACCENT)
	return l

func _small(s: String) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.7, 0.72, 0.78))
	return l

func _btn(s: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = s
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b

func _toggle(s: String, cb: Callable) -> Button:
	var b := _btn(s, cb)
	b.toggle_mode = true
	return b

func _spin(lo: float, hi: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.allow_greater = true
	s.allow_lesser = true
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.select_all_on_focus = true
	return s


## Timeline strip: ticks, clip extent, key diamonds and the playhead.
## Click/drag to scrub, click a diamond to select that key, drag a selected diamond to retime it.
class Timeline extends Control:
	var editor
	var _drag_key := -1
	var _scrubbing := false

	func _x(time: float) -> float:
		return 12.0 + (size.x - 24.0) * time / editor.span()

	func _time(x: float) -> float:
		return clampf((x - 12.0) / (size.x - 24.0), 0.0, 1.0) * editor.span()

	func _draw() -> void:
		if editor == null:
			return
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.11, 0.12, 0.15))
		var sp: float = editor.span()
		var nat: float = editor.natural_length()
		if nat > 0.0:
			draw_rect(Rect2(_x(0), 6, _x(nat) - _x(0), size.y - 12), Color(0.2, 0.26, 0.34))
		var step := 0.1 if sp <= 3.0 else 0.5
		var font := get_theme_default_font()
		var tt := 0.0
		while tt <= sp + 0.0001:
			var major := is_zero_approx(fmod(tt + 0.00001, step * 5.0)) or fmod(tt + 0.00001, step * 5.0) < 0.0002
			draw_line(Vector2(_x(tt), size.y - (14 if major else 8)), Vector2(_x(tt), size.y), Color(0.5, 0.5, 0.55))
			if major:
				draw_string(font, Vector2(_x(tt) + 2, 14), "%.1fs" % tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.6, 0.6, 0.65))
			tt += step
		var k: Array = editor._keys()
		for i in k.size():
			var x := _x(float(k[i]["t"]))
			var c := Color(1, 0.65, 0.15) if i == editor.sel_key else Color(0.9, 0.9, 0.95)
			var y := size.y * 0.55
			draw_colored_polygon(PackedVector2Array([Vector2(x, y - 8), Vector2(x + 7, y), Vector2(x, y + 8), Vector2(x - 7, y)]), c)
		var px := _x(editor.t)
		draw_line(Vector2(px, 0), Vector2(px, size.y), Color(1, 0.3, 0.3), 2.0)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := e as InputEventMouseButton
			if mb.pressed:
				editor._set_playing(false)
				var k: Array = editor._keys()
				_drag_key = -1
				for i in k.size():
					if absf(_x(float(k[i]["t"])) - mb.position.x) < 8.0:
						_drag_key = i
				if _drag_key >= 0:
					editor.select_key(_drag_key)
				else:
					_scrubbing = true
					editor.sel_key = -1
					editor.t = _time(mb.position.x)
					editor._sync_fields()
					editor._pose()
			else:
				_drag_key = -1
				_scrubbing = false
		elif e is InputEventMouseMotion:
			var mm := e as InputEventMouseMotion
			if _drag_key >= 0 and editor.sel_key >= 0:
				var nt := snappedf(_time(mm.position.x), 0.01)
				editor._keys()[editor.sel_key]["t"] = nt
				editor._sort_keys()
				editor.t = nt
				editor._mark_dirty()
				editor._sync_fields()
				editor._pose()
			elif _scrubbing:
				editor.t = _time(mm.position.x)
				editor._pose()
