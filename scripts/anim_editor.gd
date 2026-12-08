## Weapon Animation Editor (main menu -> ANIMATION EDITOR).
##
## For every weapon, in first person and third person:
##   * pick which clip plays for each action, and its speed
##   * set the weapon's rest offset (position / rotation / scale) and any bone's rest pose
##     (fingers, hands, gun parts) per group of actions - REST POSE GROUP at the top left
##     (Default, ADS, Reload, Melee... in first person; Default, Aim, Reload, Melee, Throw
##     in third person), so one pose covers every animation in that group
##   * add simple keyframes (position + rotation offsets) on a timeline, on top of the clip.
##     Use them to tune a clip or to animate actions that have no clip at all.
## Saved per weapon as res://weapons/anim/<weapon>.tres (see WeaponAnimProfile).
##
## TARGET: the whole weapon, or any bone - hands, fingers, arms, gun parts (slide, magazine...)
## and in third person the character's body. Click a bone dot in the view to select it.
## View controls - weapon: LMB drag = move, Shift+LMB = rotate, wheel = push/pull.
##                 bone:   LMB drag = rotate, Shift+LMB = move, wheel = twist.
## Third person: RMB drag = orbit camera, wheel = zoom (Ctrl+wheel = edit).
## In KEY mode, editing writes a key at the playhead (creating one if needed).
extends Node

const VIEWMODEL_FOV := 58.7
const ACCENT := UiTheme.ORANGE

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
var rest_group := ""          # rest pose category being viewed/edited ("" = the plain pose)
var profiles := {}            # weapon file -> working WeaponAnimProfile
var dirty := {}               # weapon file -> true
var key_clipboard: Array = []
var preview_char := ""
var sel_bone := ""            # "" = whole weapon
var bone_side := 0            # target list filter: 0 all, 1 left, 2 right, 3 weapon parts
var show_bones := true
var _suppress := false
var _press_pos := Vector2.ZERO
var _pose_cache := {}         # skeleton instance id -> Array[Transform3D] (final pose, after modifiers)
var show_guides := true       # crosshair, muzzle and grip markers in the view
# undo / redo: snapshots of a weapon's whole profile ({"f": file, "p": WeaponAnimProfile})
var _undo: Array = []
var _redo: Array = []
var _snap: WeaponAnimProfile
var _snap_f := ""
var _last_edit_ms := -10000
const UNDO_MAX := 200
# PLAY ALL: steps through every action this weapon uses, to check a fix everywhere
var play_all := false
var _all_list: Array = []
var _all_i := 0
var _cycling := false
var _all_t := 0.0
var rest_clipboard := {}
var hold_opt: OptionButton
var all_btn: Button
var undo_btn: Button
var redo_btn: Button

# ---- 3D
var sv: SubViewport
var view_box: SubViewportContainer
var overlay: Control
var target_list: ItemList
var mag_box: VBoxContainer
var mag_info: Label
var mag_list: ItemList
var target_filter: LineEdit
var pos_label: Label
var rot_label: Label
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
var group_opt: OptionButton
var group_hint: Label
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
		profiles[f] = WeaponAnimProfile.for_weapon(weapon()).clone()
	return profiles[f]

func _mark_dirty() -> void:
	var f := WeaponAnimProfile.file_name(weapon())
	dirty[f] = true
	_set_status("Unsaved changes", Color(1, 0.8, 0.4))
	_update_group_hint()
	_push_undo(f)

# =============================================================== undo / redo

## Called after every edit: the state before it goes on the undo stack. A burst of edits (a drag,
## holding a spin arrow, typing) is one step.
func _push_undo(f: String) -> void:
	var now := Time.get_ticks_msec()
	if _snap != null and _snap_f == f and now - _last_edit_ms > 350:
		_undo.push_back({"f": f, "p": _snap, "wi": wi, "fp": fp})
		if _undo.size() > UNDO_MAX:
			_undo.pop_front()
		_redo.clear()
	_last_edit_ms = now
	_snap = prof().clone()
	_snap_f = f
	_update_undo_btns()

## Remembers the weapon's state before its first edit (on load / switch).
func _take_snap() -> void:
	var f := WeaponAnimProfile.file_name(weapon())
	if _snap_f != f:
		_snap = prof().clone()
		_snap_f = f
		_last_edit_ms = -10000

func _undo_redo(redo: bool) -> void:
	var from: Array = _redo if redo else _undo
	var to: Array = _undo if redo else _redo
	if from.is_empty():
		_set_status("Nothing to " + ("redo" if redo else "undo"), Color(0.7, 0.72, 0.78))
		return
	var e: Dictionary = from.pop_back()
	var f: String = e["f"]
	var cur: WeaponAnimProfile = profiles[f].clone() if profiles.has(f) else null
	if cur:
		to.push_back({"f": f, "p": cur, "wi": e["wi"], "fp": e["fp"]})
	profiles[f] = (e["p"] as WeaponAnimProfile).clone()
	dirty[f] = true
	_snap = profiles[f].clone()
	_snap_f = f
	_last_edit_ms = -10000
	if wi != int(e["wi"]) or fp != bool(e["fp"]):
		wi = int(e["wi"])
		fp = bool(e["fp"])
		_load_weapon()
	else:
		_refresh_all()
	_set_status(("Redo" if redo else "Undo") + "  (%d more)" % from.size(), Color(0.7, 0.9, 1))
	_update_undo_btns()

func _update_undo_btns() -> void:
	if undo_btn:
		undo_btn.disabled = _undo.is_empty()
		redo_btn.disabled = _redo.is_empty()

## Re-reads every panel from the working profile (after undo, paste, reset...).
func _refresh_all() -> void:
	if not fp and cm and tp_weapon:
		cm.set_weapon_hold(prof().hold_style_for(weapon()), tp_weapon)
	_fill_hold_opt()
	_fill_actions_keep()
	_fill_clips()
	_fill_group_opt()
	_fill_targets()
	_fill_mag_ui()
	_sync_fields()
	_pose()

func _keys() -> Array:
	if sel_bone == "&LEFT":
		var lp := prof().fp_left
		if not lp.has(action):
			lp[action] = []
		return lp[action]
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
	for d in [prof().fp_keys, prof().tp_keys, prof().fp_left]:
		for a in d.keys():
			if (d[a] as Array).is_empty():
				d.erase(a)

## Drops empty rest-pose category entries so the saved resource stays small.
func _clean_groups() -> void:
	var p := prof()
	for d in [p.fp_group_rest, p.tp_group_rest]:
		for g in d.keys():
			var e: Dictionary = d[g]
			var bones: Dictionary = e.get("bones", {})
			for b in bones.keys():
				var v: Dictionary = bones[b]
				if (v.get("pos", Vector3.ZERO) as Vector3).is_zero_approx() \
						and (v.get("rot", Vector3.ZERO) as Vector3).is_zero_approx():
					bones.erase(b)
			if bones.is_empty():
				e.erase("bones")
			if e.is_empty():
				d.erase(g)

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
		if w.alt_attack == "chainsaw":
			u += ["chainsaw"]
		elif w.alt_attack == "block":
			u += ["block", "deflect"]
		match w.behavior:
			"projectile":
				u += ["fire"]
				if w.fire_delay > 0.0:
					u += ["charge"]
				if w.uses_ammo():
					u += ["reload"]
			"charge":
				u += ["fire", "charge_hold"]
			"portal":
				u += ["fire"]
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
				if cm:
					cm.refresh_weapon_socket()
			else:
				inst.queue_free()
		if cm:
			cm.set_bone_source(tp_weapon)
			# carry it exactly as the game does (upper-body hold + hands on the grips)
			cm.set_hold(StringName(w.hold_pose))
			if tp_weapon:
				tp_weapon.apply_profile(prof(), false, hold_slot())
				cm.set_weapon_hold(prof().hold_style_for(w), tp_weapon)
		_update_orbit()
	_hook_skeletons()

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
	time_label.text = "%s%.2f s  /  %.2f s%s" % [
		"ALL %d/%d  %s   " % [_all_i + 1, _all_list.size(), action] if play_all else "",
		t, natural_length(), "" if natural_length() > 0.0 else "  (no clip / keys yet)"]

func _process(delta: float) -> void:
	if overlay:
		overlay.queue_redraw()
	if playing:
		var p := prof()
		t += delta * p.speed_of(fp, action)
		var end := natural_length()
		if end <= 0.0:
			end = span()
		if play_all:
			# loops get a short look, one-shots play through once
			_all_t += delta
			var dur := clampf(end, 1.2, 2.5) if looping else maxf(end, 0.6) + 0.3
			if _all_t * p.speed_of(fp, action) > dur:
				_next_in_all()
				return
			if t > end:
				t = fmod(t, end) if looping and end > 0.0 else end
			_pose()
			return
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
	_take_snap()
	_rebuild_preview()
	_fill_hold_opt()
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
		var cat := WeaponAnimProfile.category_of(fp, a)
		if cat != "":
			tags.append(cat if p.group_rest(fp).get(cat, {}).is_empty() else cat + " pose")
		var txt := ("●  " if a in used else "    ") + label
		if not tags.is_empty():
			txt += "   [" + ", ".join(tags) + "]"
		var i := action_list.add_item(txt)
		action_list.set_item_metadata(i, a)
		if not a in used:
			action_list.set_item_custom_fg_color(i, Color(0.6, 0.6, 0.65))

## Rest-pose category picker: the plain pose, then every category of this view.
func _fill_group_opt() -> void:
	if group_opt == null:
		return
	var cats := WeaponAnimProfile.categories(fp)
	if not rest_group in cats:
		rest_group = ""
	_suppress = true
	group_opt.clear()
	group_opt.add_item("Default (all other actions)")
	group_opt.set_item_metadata(0, "")
	var sel := 0
	var i := 1
	for cat in cats:
		group_opt.add_item(_group_label(cat))
		group_opt.set_item_metadata(i, cat)
		if cat == rest_group:
			sel = i
		i += 1
	group_opt.select(sel)
	_suppress = false
	_update_group_hint()

## Dropdown text for a rest pose group: its action count and whether it has a pose yet.
func _group_label(cat: String) -> String:
	var n: int = (WeaponAnimProfile.categories(fp).get(cat, []) as Array).size()
	var pose: Dictionary = prof().group_rest(fp).get(cat, {})
	var has_pose: bool = not pose.is_empty()
	return "%s  (%d action%s)%s" % [cat, n, "" if n == 1 else "s", "  -  pose set" if has_pose else ""]

## Explains what the selected rest pose group covers and whether it has a pose yet.
func _update_group_hint() -> void:
	if group_hint == null:
		return
	if rest_group == "":
		group_hint.text = "Covers every action that is not in a group."
	else:
		var acts: Array = WeaponAnimProfile.categories(fp).get(rest_group, [])
		var d: Dictionary = prof().group_rest(fp).get(rest_group, {})
		var bones: Dictionary = d.get("bones", {})
		var state := "no pose yet - it uses the Default pose"
		if not bones.is_empty():
			state = "pose set: %d bone%s + weapon offset" % [bones.size(), "" if bones.size() == 1 else "s"]
		elif not d.is_empty():
			state = "pose set: weapon offset"
		group_hint.text = "%s  -  %s\n%s" % [rest_group, ", ".join(acts), state]
	var idx := group_opt.selected
	if idx >= 0 and String(group_opt.get_item_metadata(idx)) == rest_group:
		group_opt.set_item_text(idx, _group_label(rest_group))

## Switches the timeline to an action of the given category, so the preview shows that pose.
func _action_of_group(a: String) -> void:
	_select_action(a)

func _select_action(a: String) -> void:
	if not _cycling and play_all:
		_set_play_all(false)
	action = a
	# Follow the action's rest-pose category, so the preview shows what the game uses.
	rest_group = WeaponAnimProfile.category_of(fp, a)
	for i in action_list.item_count:
		if action_list.get_item_metadata(i) == a:
			action_list.select(i)
			action_list.ensure_current_is_visible()
	t = 0.0
	sel_key = -1
	looping = is_loop(a)
	loop_chk.button_pressed = looping
	_fill_clips()
	_fill_group_opt()
	_pose()
	if sel_bone != "" and not sel_bone in _visible_targets() and not sel_bone in _grip_targets():
		sel_bone = ""
	_fill_targets()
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
	if sel_bone == "&LEFT" and not edit_key_mode:
		edit_key_mode = true   # the left-hand path is keys only
		rest_btn.button_pressed = false
		key_btn.button_pressed = true
	if _rest_only() and edit_key_mode:
		edit_key_mode = false   # grips (and the gun-in-hands, which moves them) are rest pose only
		rest_btn.button_pressed = true
		key_btn.button_pressed = false
	var what: String = "WEAPON" if sel_bone == "" else ("GUN (hands stay put)" if _is_gun() else (GRIP_LABELS[sel_bone] if _is_grip() else (RELOAD_LABELS[sel_bone] if _is_reload_t() else "BONE " + _bone_label(sel_bone))))
	scale_row.visible = not edit_key_mode and sel_bone == ""
	pos_label.text = "Position (m)" if sel_bone == "" or sel_bone == GUN else ("Grip move (weapon space, m)" if _is_grip() else "Bone move (parent space)")
	rot_label.text = "Rotation (degrees)" if sel_bone == "" or sel_bone == GUN else ("Grip rotation (degrees)" if _is_grip() else "Bone rotation (degrees)")
	if sel_bone == "&LEFT":
		pos_label.text = "Hand point (weapon space, m)"
		rot_label.text = "Reach: first box, 0 = on its grip, 1 = at the point"
	elif sel_bone == "&SLOT" or sel_bone == "&HAND":
		pos_label.text = "Prop position (%s space, m)" % ("weapon" if sel_bone == "&SLOT" else "hand")
		rot_label.text = "Prop rotation (degrees)"
	if sel_bone == "&SLOT" or sel_bone == "&HAND":
		edit_title.text = "%s\n(every reload; drag it in the view)" % what
		var rr := _rest_get()
		pos = rr[0]
		rot = rr[1]
	elif _is_grip():
		edit_title.text = "%s - where this hand holds the weapon\n(%s, every action)" % [what, "first person" if fp else "third person"]
		var g := _rest_get()
		pos = g[0]
		rot = g[1]
	elif edit_key_mode:
		if have_key:
			edit_title.text = "%s - key %d of %d (offset from rest)%s" % [what, sel_key + 1, k.size(),
				"" if _chan_has(k[sel_key]) else "\n(not keyed yet: editing adds it)"]
			var v := _chan_get(k[sel_key]) if _chan_has(k[sel_key]) else _chan_sample(float(k[sel_key]["t"]))
			pos = v[0]
			rot = v[1]
			key_time.value = float(k[sel_key]["t"])
		else:
			edit_title.text = "%s - KEY MODE\nEditing adds a key at the playhead" % what
			var v := _chan_sample(t)
			pos = v[0]
			rot = v[1]
	else:
		var scope := "every action" if rest_group == "" else "every %s action" % rest_group
		edit_title.text = "%s - REST POSE (%s, %s)" % [what, "first person" if fp else "third person", scope]
		var r := _rest_get()
		pos = r[0]
		rot = r[1]
		if sel_bone == "":
			f_scale.value = _rest_scale()
	for i in 3:
		f_pos[i].value = pos[i]
		f_rot[i].value = rot[i]
	_suppress = false
	_update_group_hint()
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

# ---- the gun in the hands: moves the gun while the hands stay where they are

## "#GUN": in first person on a hand-IK weapon (the fiction guns) the hands follow the gun, so
## moving the whole weapon dragged the arms along. This target moves the gun's plain rest pose
## and re-solves both hand grips so each hand keeps its exact place in the world.
const GUN := "#GUN"

## What the GUN diamond grabs in this view: #GUN (IK guns, first person), the gun's own root
## bone (pack guns, first person: their arms are animated separately from the gun), or the
## whole weapon (third person, where it's only the gun anyway).
func _gun_target() -> String:
	if not fp or vm == null:
		return ""
	if vm.ik_holder != null:
		return GUN
	var b := _gun_root_bone()
	return b if b != "" else ""

## The pack gun's root bone ("...Armature/Skeleton3D:Main" or its top bone).
func _gun_root_bone() -> String:
	var fallback := ""
	for n in vm.bone_names():
		if String(n).to_lower().contains("arms"):
			continue
		var r := _resolve_bone(n)
		if r[0] == null or r[1] < 0:
			continue
		if (r[0] as Skeleton3D).get_bone_name(r[1]) == "Main":
			return n
		if fallback == "" and (r[0] as Skeleton3D).get_bone_parent(r[1]) < 0:
			fallback = n
	return fallback

## Is the selected target the gun itself (drag = move like the whole weapon, Shift = rotate)?
func _is_gun(n: String = "") -> bool:
	var t := sel_bone if n == "" else n
	return t == GUN or (t != "" and t == _gun_target())

## Sets the gun's rest pose with the hands held still (see GUN).
func _gun_set(pos: Vector3, rot: Vector3) -> void:
	var before := {}
	for g in ["GripR", "GripL"]:
		var m := vm.grip_node(g)
		if m:
			before[g] = m.global_transform
	if fp:
		prof().fp_pos = pos
		prof().fp_rot = rot
	_pose()
	var d := prof().grips(fp)
	for g in before:
		var m := vm.grip_node(g)
		if m == null or m.get_parent() == null or not vm._grip_orig.has(g):
			continue
		var want: Transform3D = (m.get_parent() as Node3D).global_transform.affine_inverse() * (before[g] as Transform3D)
		var orig: Transform3D = vm._grip_orig[g]
		var rq := want.basis.orthonormalized() * orig.basis.orthonormalized().inverse()
		var e := rq.get_euler()
		d[g] = {"pos": want.origin - orig.origin, "rot": Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z))}
	_pose()

# ---- hand grips: "@GripR" / "@GripL" targets move where each hand holds the weapon

const GRIP_LABELS := {"@GripR": "RIGHT HAND GRIP", "@GripL": "LEFT HAND GRIP"}

# ---- reload system targets (first person, hand-IK weapons)
## &LEFT: the left hand's path during this action (WeaponAnimProfile.fp_left), keys only.
## &SLOT: where the reload prop sits in the gun (fp_mag slot_pos / slot_rot, or the slot of
##        the selected seat event), rest only. &HAND: the prop's offset in the left hand.
const RELOAD_LABELS := {"&LEFT": "LEFT HAND PATH (this action)", "&SLOT": "RELOAD PROP: SLOT IN THE GUN", "&HAND": "RELOAD PROP: IN THE HAND"}
const MAG_EVENTS := ["grab", "drop", "new", "seat", "eject", "hide"]
var mag_event := -1           # selected reload event (index into fp_mag.events)

func _is_reload_t(n: String = "") -> bool:
	return (sel_bone if n == "" else n).begins_with("&")

## Grips, the gun in the hands and the reload prop's slot / hand offsets are rest pose only.
func _rest_only() -> bool:
	return _is_grip() or sel_bone == GUN or sel_bone == "&SLOT" or sel_bone == "&HAND"

func _reload_targets() -> Array:
	if not fp or vm == null or vm.ik_holder == null:
		return []
	var out := ["&LEFT"]
	var m: Dictionary = prof().fp_mag
	if not m.is_empty():
		if String(m.get("part", "")) == "":
			out.append("&SLOT")
		out.append("&HAND")
	return out

func _mag_on_timeline() -> bool:
	return fp and not prof().fp_mag.is_empty() and action == String(prof().fp_mag.get("action", "reload"))

func _mag_events() -> Array:
	var m := prof().fp_mag
	if not m.has("events"):
		m["events"] = []
	return m["events"]

func _sort_mag_events() -> void:
	var sel = _mag_events()[mag_event] if mag_event >= 0 and mag_event < _mag_events().size() else null
	_mag_events().sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	mag_event = _mag_events().find(sel) if sel != null else -1

## The fp_mag key the &SLOT target edits: a seat event's own slot when one is selected and the
## prop has per-seat "slots", else slot_pos.
func _slot_ref() -> Array:
	var m := prof().fp_mag
	var slots: Array = m.get("slots", [])
	if not slots.is_empty():
		var i := 0
		if mag_event >= 0 and mag_event < _mag_events().size():
			var ev: Array = _mag_events()[mag_event]
			if ev.size() > 2:
				i = int(ev[2])
		return ["slots", clampi(i, 0, slots.size() - 1)]
	return ["slot_pos", -1]

func _reload_rest_get() -> Array:
	var m := prof().fp_mag
	if sel_bone == "&HAND":
		return [m.get("hand_pos", Vector3.ZERO), m.get("hand_rot", Vector3.ZERO)]
	var r := _slot_ref()
	var pos: Vector3 = (m["slots"] as Array)[r[1]] if r[1] >= 0 else m.get("slot_pos", Vector3.ZERO)
	return [pos, m.get("slot_rot", Vector3.ZERO)]

func _reload_rest_set(pos: Vector3, rot: Vector3) -> void:
	var m := prof().fp_mag
	if sel_bone == "&HAND":
		m["hand_pos"] = pos
		m["hand_rot"] = rot
		return
	var r := _slot_ref()
	if r[1] >= 0:
		(m["slots"] as Array)[r[1]] = pos
	else:
		m["slot_pos"] = pos
	m["slot_rot"] = rot

## Where a reload target is in the view (for its dot and for dragging).
func _reload_world(n: String) -> Transform3D:
	if vm == null or vm._item == null:
		return Transform3D()
	var item: Transform3D = vm._item.global_transform
	match n:
		"&LEFT":
			var lk: Array = prof().fp_left.get(action, [])
			if lk.is_empty():
				var gl: Node3D = vm.grip_node("GripL")
				return gl.global_transform if gl else item
			return Transform3D(item.basis, item * (WeaponModel._sample_left(lk, t)[0] as Vector3))
		"&SLOT":
			var v := _reload_rest_get()
			return item * Transform3D(Basis.from_euler(WeaponAnimProfile._rad(v[1])), v[0])
		"&HAND":
			return vm._mag_hand_xf() if vm._left_target != null else item
	return Transform3D()

## Moves a reload target by a world-space amount (stored in the weapon's or the hand's frame).
func _move_reload_world(d: Vector3) -> void:
	var b: Basis = vm._item.global_transform.basis if vm and vm._item else Basis()
	if sel_bone == "&HAND" and vm and vm._left_target:
		var h: Node3D = vm._left_hand if vm._left_hand != null else vm._left_target
		b = h.global_transform.basis
	var v := _target_values()
	_write_values(v[0] + b.orthonormalized().inverse() * d, v[1])
	_sync_fields()

func _add_mag_event(kind: String) -> void:
	var ev := [snappedf(t, 0.01), kind]
	if kind == "seat" and not (prof().fp_mag.get("slots", []) as Array).is_empty():
		ev.append(0)
	_mag_events().append(ev)
	mag_event = _mag_events().size() - 1
	_sort_mag_events()
	if not prof().fp_mag.has("action"):
		prof().fp_mag["action"] = "reload"
	_mark_dirty()
	_fill_mag_ui()
	_pose()

func _delete_mag_event() -> void:
	if mag_event >= 0 and mag_event < _mag_events().size():
		_mag_events().remove_at(mag_event)
		mag_event = -1
		_mark_dirty()
		_fill_mag_ui()
		_pose()

func _move_mag_event_here() -> void:
	if mag_event >= 0 and mag_event < _mag_events().size():
		_mag_events()[mag_event][0] = snappedf(t, 0.01)
		_sort_mag_events()
		_mark_dirty()
		_fill_mag_ui()
		_pose()

func _select_mag_event(i: int) -> void:
	mag_event = i
	if i >= 0 and i < _mag_events().size():
		t = float(_mag_events()[i][0])
		_set_playing(false)
		_sync_fields()
		_pose()
	_fill_mag_ui()

## Fills the RELOAD panel: what the weapon loads and its event list.
func _fill_mag_ui() -> void:
	if mag_box == null:
		return
	var show := fp and vm != null and vm.ik_holder != null
	mag_box.visible = show
	if not show:
		return
	var m := prof().fp_mag
	var parts := prof().fp_parts.keys()
	var what := "nothing (no reload prop)" if m.is_empty() else (String(m.get("kind", "prop")) + (" - the model's own " + String(m["part"]) if m.has("part") else (" - copy of part " + String(m["prop_part"]) if m.has("prop_part") else " - placeholder " + String(m.get("shape", "box")))))
	mag_info.text = "Loads: %s
On the timeline of: %s
Parts split off the model: %s%s" % [what, String(m.get("action", "reload")),
		", ".join(parts) if not parts.is_empty() else "none",
		(("\nRounds you can see: " + ", ".join(prof().fp_ammo_parts.filter(func(x): return String(x) != ""))) if not prof().fp_ammo_parts.is_empty() else "") +
		(("\nLoads round by round: %d rounds, a partial reload skips the ones still loaded (fp_mag rounds)" % ((m["rounds"] as Array).size() - 1)) if (m.get("rounds", []) as Array).size() > 1 else "")]
	mag_list.clear()
	var evs := _mag_events() if not m.is_empty() else []
	for i in evs.size():
		var ev: Array = evs[i]
		var j := mag_list.add_item("%.2fs   %s%s" % [float(ev[0]), String(ev[1]).to_upper(), ("  #%d" % int(ev[2])) if ev.size() > 2 else ""])
		if i == mag_event:
			mag_list.select(j)
	if timeline:
		timeline.queue_redraw()


func _is_grip(n: String = "") -> bool:
	return (sel_bone if n == "" else n).begins_with("@")

func _grip_node(n: String) -> Node3D:
	var owner_node: WeaponModel = vm if fp else tp_weapon
	return owner_node.grip_node(n.substr(1)) if owner_node else null

## Grip targets this weapon has in the current view.
func _grip_targets() -> Array:
	var out := []
	for n in GRIP_LABELS:
		if _grip_node(n) != null:
			out.append(n)
	return out

## Moves the selected grip by a world-space amount (stored in the weapon's space).
func _move_grip_world(d: Vector3) -> void:
	var m := _grip_node(sel_bone)
	if m == null or m.get_parent() == null:
		return
	var pb := (m.get_parent() as Node3D).global_transform.basis
	var v := _rest_get()
	_write_values(v[0] + pb.inverse() * d, v[1])
	_sync_fields()

## Turns the selected grip by a world-space rotation.
func _rotate_grip_world(dq: Quaternion) -> void:
	var m := _grip_node(sel_bone)
	if m == null or m.get_parent() == null:
		return
	var pq := (m.get_parent() as Node3D).global_transform.basis.orthonormalized().get_rotation_quaternion()
	var v := _rest_get()
	var q := (pq.inverse() * dq * pq) * WeaponAnimProfile.euler_quat(v[1])
	var e := q.get_euler()
	_write_values(v[0], Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z)))
	_sync_fields()

# ---- channels: a key holds the weapon channel ("pos"/"rot") and/or bone channels

func _chan_has(key: Dictionary) -> bool:
	if sel_bone == "&LEFT":
		return key.has("pos")
	if sel_bone == "":
		return key.has("pos")
	return key.has("bones") and key["bones"].has(sel_bone)

func _chan_get(key: Dictionary) -> Array:
	if sel_bone == "&LEFT":
		return [key.get("pos", Vector3.ZERO), Vector3(float(key.get("w", 1.0)), 0, 0)]
	if sel_bone == "":
		return [key.get("pos", Vector3.ZERO), key.get("rot", Vector3.ZERO)]
	var b: Dictionary = key["bones"][sel_bone]
	return [b.get("pos", Vector3.ZERO), b.get("rot", Vector3.ZERO)]

func _chan_set(key: Dictionary, pos: Vector3, rot: Vector3) -> void:
	if sel_bone == "&LEFT":
		key["pos"] = pos
		key["w"] = clampf(rot.x, 0.0, 1.0)
		return
	if sel_bone == "":
		key["pos"] = pos
		key["rot"] = rot
	else:
		if not key.has("bones"):
			key["bones"] = {}
		key["bones"][sel_bone] = {"pos": pos, "rot": rot}

func _chan_sample(time: float) -> Array:
	var k := _keys()
	if sel_bone == "&LEFT":
		if k.is_empty():
			var gl: Node3D = vm.grip_node("GripL") if vm else null
			return [gl.position if gl else Vector3.ZERO, Vector3.ZERO]
		var sl := WeaponModel._sample_left(k, time)
		return [sl[0], Vector3(float(sl[1]), 0, 0)]
	if sel_bone == "":
		return WeaponAnimProfile.sample(k, time)
	return WeaponAnimProfile.sample_bones(k, time).get(sel_bone, [Vector3.ZERO, Vector3.ZERO])

## Rest bones the fields edit: the plain rest pose, or the selected category's overrides.
func _rest_bones() -> Dictionary:
	if rest_group == "":
		return prof().bone_rest(fp)
	var g := prof().group_data(fp, rest_group)
	if not g.has("bones"):
		g["bones"] = {}
	var d: Dictionary = g["bones"]
	return d

## Scale the fields show for the selected rest pose.
func _rest_scale() -> float:
	var r := prof().rest(fp)
	if rest_group == "":
		return r[2]
	var d: Dictionary = prof().group_rest(fp).get(rest_group, {})
	return float(d.get("scale", r[2]))

func _rest_get() -> Array:
	if sel_bone == "&SLOT" or sel_bone == "&HAND":
		return _reload_rest_get()
	if sel_bone == GUN:
		var gr := prof().rest(fp)
		return [gr[0], gr[1]]
	if _is_grip():
		var g: Dictionary = prof().grips(fp).get(sel_bone.substr(1), {})
		return [g.get("pos", Vector3.ZERO), g.get("rot", Vector3.ZERO)]
	if sel_bone == "":
		var r := prof().rest(fp)
		if rest_group == "":
			return [r[0], r[1]]
		var d: Dictionary = prof().group_rest(fp).get(rest_group, {})
		return [d.get("pos", r[0]), d.get("rot", r[1])]
	# Unset entries show the plain rest pose they inherit, so you tune from what you see.
	var b: Dictionary = _rest_bones().get(sel_bone, prof().bone_rest(fp).get(sel_bone, {}))
	return [b.get("pos", Vector3.ZERO), b.get("rot", Vector3.ZERO)]

func _rest_set(pos: Vector3, rot: Vector3) -> void:
	if sel_bone == "&SLOT" or sel_bone == "&HAND":
		_reload_rest_set(pos, rot)
		return
	if sel_bone == GUN:
		_gun_set(pos, rot)
		return
	if _is_grip():
		var d := prof().grips(fp)
		if pos.is_zero_approx() and rot.is_zero_approx():
			d.erase(sel_bone.substr(1))
		else:
			d[sel_bone.substr(1)] = {"pos": pos, "rot": rot}
		return
	if sel_bone != "":
		var d := _rest_bones()
		if pos == Vector3.ZERO and rot == Vector3.ZERO:
			d.erase(sel_bone)
		else:
			d[sel_bone] = {"pos": pos, "rot": rot}
	elif rest_group != "":
		# Always stored, so a zero offset here really means "no offset" for this category.
		var g := prof().group_data(fp, rest_group)
		g["pos"] = pos
		g["rot"] = rot
	elif fp:
		prof().fp_pos = pos
		prof().fp_rot = rot
	else:
		prof().tp_pos = pos
		prof().tp_rot = rot

## Key at the playhead holding the current target's channel (created if needed).
func _ensure_key() -> Dictionary:
	var k := _keys()
	if sel_key < 0 or sel_key >= k.size():
		sel_key = _key_at(t)
	if sel_key < 0:
		k.append({"t": snappedf(t, 0.01)})
		sel_key = k.size() - 1
		_sort_keys()
	var key: Dictionary = k[sel_key]
	if not _chan_has(key):
		var sm := _chan_sample(float(key["t"]))
		_chan_set(key, sm[0], sm[1])
		_fill_actions_keep()
	return key

func _target_values() -> Array:
	## [pos, rot] currently being edited (creates a key at the playhead in key mode).
	if sel_bone == "&LEFT":
		edit_key_mode = true
	if edit_key_mode and not _rest_only():
		return _chan_get(_ensure_key())
	return _rest_get()

func _write_values(pos: Vector3, rot: Vector3) -> void:
	if edit_key_mode and not _rest_only():
		_chan_set(_ensure_key(), pos, rot)
	else:
		_rest_set(pos, rot)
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
	if rest_group != "":
		var g := prof().group_data(fp, rest_group)
		if is_equal_approx(v, 1.0):
			g.erase("scale")
		else:
			g["scale"] = v
	elif fp:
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
	sel_key = _key_at(t)
	_ensure_key()
	_set_playing(false)
	_mark_dirty()
	_fill_actions_keep()
	_sync_fields()
	_pose()

## Removes the current target's channel from the selected key (the key goes when empty).
func _delete_key() -> void:
	var k := _keys()
	if sel_key >= 0 and sel_key < k.size():
		var key: Dictionary = k[sel_key]
		if sel_bone == "&LEFT":
			key.erase("pos")
		elif sel_bone == "":
			key.erase("pos")
			key.erase("rot")
		elif key.has("bones"):
			key["bones"].erase(sel_bone)
			if key["bones"].is_empty():
				key.erase("bones")
		if not key.has("pos") and not key.has("bones"):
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
	if fp:
		p.fp_left.erase(action)
	sel_key = -1
	_mark_dirty()
	_fill_actions_keep()
	_fill_clips()
	_sync_fields()
	_pose()

func _reset_rest() -> void:
	if _is_grip():
		prof().grips(fp).erase(sel_bone.substr(1))
		_mark_dirty()
		_sync_fields()
		_pose()
		_fill_targets()
		return
	if sel_bone != "":
		if rest_group == "":
			prof().bone_rest(fp).erase(sel_bone)
		else:
			var g := prof().group_data(fp, rest_group)
			if g.has("bones"):
				(g["bones"] as Dictionary).erase(sel_bone)
				if (g["bones"] as Dictionary).is_empty():
					g.erase("bones")
		_mark_dirty()
		_sync_fields()
		_pose()
		_fill_targets()
		return
	if rest_group != "":
		prof().group_rest(fp).erase(rest_group)
		_mark_dirty()
		_sync_fields()
		_pose()
		return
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

# ---- third-person hold style

func _fill_hold_opt() -> void:
	if hold_opt == null:
		return
	_suppress = true
	hold_opt.clear()
	hold_opt.add_item("Default  (%s)" % weapon().hold_style)
	hold_opt.set_item_metadata(0, "")
	var sel := 0
	for st in WeaponAnimProfile.HOLD_STYLES:
		hold_opt.add_item(st.capitalize())
		hold_opt.set_item_metadata(hold_opt.item_count - 1, st)
		if st == prof().tp_hold:
			sel = hold_opt.item_count - 1
	hold_opt.select(sel)
	_suppress = false

func _on_hold_selected(i: int) -> void:
	if _suppress:
		return
	prof().tp_hold = String(hold_opt.get_item_metadata(i))
	if cm and tp_weapon:
		cm.set_weapon_hold(prof().hold_style_for(weapon()), tp_weapon)
	_mark_dirty()
	_pose()

# ---- copy / paste a whole rest pose (weapon offset, scale, bone fixes, grips)

## The rest pose of the current view and group, everything in it.
func _rest_snapshot() -> Dictionary:
	var p := prof()
	var r := p.rest(fp)
	var d := {"grips": p.grips(fp).duplicate(true)}
	if rest_group == "":
		d["pos"] = r[0]
		d["rot"] = r[1]
		d["scale"] = r[2]
		d["bones"] = p.bone_rest(fp).duplicate(true)
	else:
		var g: Dictionary = p.group_rest(fp).get(rest_group, {})
		d["pos"] = g.get("pos", r[0])
		d["rot"] = g.get("rot", r[1])
		d["scale"] = float(g.get("scale", r[2]))
		d["bones"] = (g.get("bones", {}) as Dictionary).duplicate(true)
	return d

func _copy_rest() -> void:
	rest_clipboard = {"fp": fp, "from": weapon().display_name, "group": rest_group, "pose": _rest_snapshot()}
	_set_status("Copied the %s rest pose of %s%s" % ["first-person" if fp else "third-person",
		weapon().display_name, "" if rest_group == "" else " (" + rest_group + ")"], Color(0.7, 0.9, 1))

func _paste_rest() -> void:
	if rest_clipboard.is_empty():
		_set_status("Copy a rest pose first", Color(1, 0.8, 0.4))
		return
	if bool(rest_clipboard["fp"]) != fp:
		_set_status("That pose is from the %s view: switch views to paste it" % ("first-person" if rest_clipboard["fp"] else "third-person"), Color(1, 0.8, 0.4))
		return
	var d: Dictionary = (rest_clipboard["pose"] as Dictionary).duplicate(true)
	var p := prof()
	if rest_group == "":
		if fp:
			p.fp_pos = d["pos"]; p.fp_rot = d["rot"]; p.fp_scale = d["scale"]
			p.fp_bone_rest = d["bones"]
		else:
			p.tp_pos = d["pos"]; p.tp_rot = d["rot"]; p.tp_scale = d["scale"]
			p.tp_bone_rest = d["bones"]
	else:
		var g := p.group_data(fp, rest_group)
		g["pos"] = d["pos"]
		g["rot"] = d["rot"]
		if is_equal_approx(float(d["scale"]), 1.0):
			g.erase("scale")
		else:
			g["scale"] = d["scale"]
		g["bones"] = d["bones"]
	if fp:
		p.fp_grips = d["grips"]
	else:
		p.tp_grips = d["grips"]
	_mark_dirty()
	_refresh_all()
	_set_status("Pasted the rest pose from %s" % rest_clipboard["from"], Color(0.5, 1, 0.6))

## Clears everything this weapon has in the current view (rest, groups, bones, grips, clips,
## speeds, keys) back to the built-in animation. Undo brings it back.
func _reset_view() -> void:
	var p := prof()
	if fp:
		p.fp_pos = Vector3.ZERO; p.fp_rot = Vector3.ZERO; p.fp_scale = 1.0
		p.fp_clips = {}; p.fp_speed = {}; p.fp_keys = {}
		p.fp_bone_rest = {}; p.fp_group_rest = {}; p.fp_grips = {}; p.fp_left = {}
		p.fp_mag = {}; p.fp_parts = {}; p.fp_ammo_parts = []
	else:
		p.tp_pos = Vector3.ZERO; p.tp_rot = Vector3.ZERO; p.tp_scale = 1.0
		p.tp_clips = {}; p.tp_speed = {}; p.tp_keys = {}
		p.tp_bone_rest = {}; p.tp_group_rest = {}; p.tp_grips = {}; p.tp_hold = ""
	sel_key = -1
	_mark_dirty()
	_refresh_all()
	_set_status("Cleared every %s edit of %s (Ctrl+Z to undo)" % ["first-person" if fp else "third-person", weapon().display_name], Color(1, 0.8, 0.4))

func _set_playing(v: bool) -> void:
	playing = v
	play_btn.text = "❚❚  PAUSE" if v else "▶  PLAY"

## PLAY ALL: plays every action this weapon uses, one after another, so a rest pose or grip fix
## can be checked across all of them without clicking through the list.
func _set_play_all(v: bool) -> void:
	play_all = v
	if all_btn:
		all_btn.set_pressed_no_signal(v)
	if not v:
		return
	_all_list = used_actions().filter(func(a): return a in action_names())
	if _all_list.is_empty():
		play_all = false
		return
	_all_i = maxi(0, _all_list.find(action))
	_all_t = 0.0
	_cycling = true
	_select_action(_all_list[_all_i])
	_cycling = false

func _next_in_all() -> void:
	_all_t = 0.0
	_all_i = (_all_i + 1) % _all_list.size()
	_cycling = true
	_select_action(_all_list[_all_i])
	_cycling = false

func _save() -> void:
	var n := 0
	for i in weapons.size():
		var f := WeaponAnimProfile.file_name(weapons[i])
		if dirty.has(f) and profiles.has(f):
			var keep := wi
			wi = i
			_clean_keys()
			_clean_groups()
			wi = keep
			var copy: WeaponAnimProfile = profiles[f].clone()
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
				# the gun's own handle wins over the bone dots crowding it
				if _near_weapon_handle(mb.position):
					var gt := _gun_target()
					if sel_bone != gt:
						_select_target(gt)
						_set_status("Gun selected (the hands stay put): drag to move, Shift+drag to rotate. WHOLE WEAPON in the list moves the arms too.", Color(1, 0.75, 0.4))
					return
				var picked := _pick_bone(mb.position) if show_bones else ""
				if picked != "" and picked != sel_bone:
					_select_target(picked)
					_drag = 0
				elif picked == "" and sel_bone != "" and _hits_weapon(mb.position):
					# clicking the gun itself (away from any dot) grabs the whole weapon
					_select_target("")
					_set_status("Whole weapon selected", Color(1, 0.75, 0.4))
					_drag = 0
		elif mb.button_index == MOUSE_BUTTON_RIGHT and not fp:
			_drag = 2 if mb.pressed else 0
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var d := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			if not fp and not mb.ctrl_pressed:
				orbit_dist = clampf(orbit_dist * (0.9 if d > 0 else 1.1), 0.6, 8.0)
				_update_orbit()
			elif _is_grip():
				_set_playing(false)
				_move_grip_world(-cam.global_basis.z * d * 0.005)
			elif _is_reload_t():
				_set_playing(false)
				_move_bone_world(-cam.global_basis.z * d * 0.005)
			elif sel_bone != "":
				_set_playing(false)
				_rotate_bone_world(Quaternion(-cam.global_basis.z, d * 0.08))
			else:
				_set_playing(false)
				_nudge_world(-cam.global_basis.z * d * (0.01 if fp else 0.02))
	elif e is InputEventMouseMotion and _drag != 0:
		var mm := e as InputEventMouseMotion
		if _drag == 2:
			orbit.x -= mm.relative.x * 0.008
			orbit.y = clampf(orbit.y - mm.relative.y * 0.008, -1.4, 1.2)
			_update_orbit()
		elif _is_grip():
			if mm.shift_pressed:
				_rotate_grip_world(Quaternion(cam.global_basis.y, mm.relative.x * 0.01) *
					Quaternion(cam.global_basis.x, mm.relative.y * 0.01))
			else:
				_move_grip_world((cam.global_basis.x * mm.relative.x - cam.global_basis.y * mm.relative.y) *
					((0.0006 if fp else 0.0015) * (1.0 if fp else orbit_dist / 2.4)))
		elif sel_bone == GUN:
			if mm.shift_pressed:
				var gv := _target_values()
				_write_values(gv[0], gv[1] + Vector3(mm.relative.y, mm.relative.x, 0) * 0.4)
				_sync_fields()
			else:
				_nudge_world((cam.global_basis.x * mm.relative.x - cam.global_basis.y * mm.relative.y) * 0.0009)
		elif _is_gun():
			# the pack gun's root bone: drag moves the gun, Shift+drag turns it
			if mm.shift_pressed:
				_rotate_bone_world(Quaternion(cam.global_basis.y, mm.relative.x * 0.01) *
					Quaternion(cam.global_basis.x, mm.relative.y * 0.01))
			else:
				_move_bone_world((cam.global_basis.x * mm.relative.x - cam.global_basis.y * mm.relative.y) * 0.0006)
		elif _is_reload_t():
			if mm.shift_pressed:
				_rotate_bone_world(Quaternion(cam.global_basis.y, mm.relative.x * 0.01) *
					Quaternion(cam.global_basis.x, mm.relative.y * 0.01))
			else:
				_move_bone_world((cam.global_basis.x * mm.relative.x - cam.global_basis.y * mm.relative.y) * 0.0006)
		elif sel_bone != "":
			if mm.shift_pressed:
				_move_bone_world((cam.global_basis.x * mm.relative.x - cam.global_basis.y * mm.relative.y) *
					((0.0006 if fp else 0.002) * (1.0 if fp else orbit_dist / 2.4)))
			else:
				_rotate_bone_world(Quaternion(cam.global_basis.y, mm.relative.x * 0.01) *
					Quaternion(cam.global_basis.x, mm.relative.y * 0.01))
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

# ---- bones

## [Skeleton3D, bone index] for a target name ("<path>:<bone>" or a humanoid bone name).
func _resolve_bone(n: String) -> Array:
	var sk: Skeleton3D = null
	var bone := n
	if n.contains(":"):
		var owner_node: Node = vm if fp else tp_weapon
		if owner_node == null:
			return [null, -1]
		sk = owner_node.get_node_or_null(NodePath(n.get_slice(":", 0))) as Skeleton3D
		bone = n.get_slice(":", 1)
	elif cm:
		sk = cm.skeleton
	if sk == null:
		return [null, -1]
	return [sk, sk.find_bone(bone)]

func _bone_world(n: String) -> Transform3D:
	if _is_reload_t(n):
		return _reload_world(n)
	if n.begins_with("part:"):
		var pn: Node3D = vm.part_node(n) if fp and vm else null
		return pn.global_transform if pn else Transform3D()
	if _is_grip(n):
		var m := _grip_node(n)
		return m.global_transform if m else Transform3D()
	var r := _resolve_bone(n)
	if r[0] == null or r[1] < 0:
		return Transform3D()
	return _bone_global(r[0], r[1])

## Final (post-modifier) global transform of a bone. Modifier results only exist while the
## skeleton updates, so they're captured in _cache_skel.
func _bone_global(sk: Skeleton3D, i: int) -> Transform3D:
	var arr: Array = _pose_cache.get(sk.get_instance_id(), [])
	var local: Transform3D = arr[i] if i < arr.size() else sk.get_bone_global_pose(i)
	return sk.global_transform * local

func _hook_skeletons() -> void:
	var roots: Array = []
	for n in [vm, cm, tp_weapon]:
		if n and is_instance_valid(n):
			roots.append(n)
	for r in roots:
		for sk in (r as Node).find_children("*", "Skeleton3D", true, false):
			var cb := _cache_skel.bind(sk)
			if not sk.skeleton_updated.is_connected(cb):
				sk.skeleton_updated.connect(cb)

func _cache_skel(sk: Skeleton3D) -> void:
	var arr := []
	arr.resize(sk.get_bone_count())
	for i in sk.get_bone_count():
		arr[i] = sk.get_bone_global_pose(i)
	_pose_cache[sk.get_instance_id()] = arr

func _bone_label(n: String) -> String:
	if n.begins_with("part:"):
		return "GUN PART / " + n.substr(5)
	if not n.contains(":"):
		return n
	var path := n.get_slice(":", 0).get_base_dir().get_file().trim_suffix("_Armature")
	return path + " / " + n.get_slice(":", 1)

## Rotates the selected bone by a world-space rotation (converted into its local offset).
func _rotate_bone_world(dq: Quaternion) -> void:
	if sel_bone == "&LEFT":
		return
	var g := _bone_world(sel_bone).basis.orthonormalized().get_rotation_quaternion()
	var x := g.inverse() * dq * g
	var v := _target_values()
	var q := WeaponAnimProfile.euler_quat(v[1]) * x
	var e := q.get_euler()
	_write_values(v[0], Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z)))
	_sync_fields()

## Moves the selected bone by a world-space amount (in its parent's space).
func _move_bone_world(d: Vector3) -> void:
	if _is_reload_t():
		_move_reload_world(d)
		return
	if sel_bone.begins_with("part:"):
		var pn: Node3D = vm.part_node(sel_bone) if fp and vm else null
		if pn:
			var v0 := _target_values()
			_write_values(v0[0] + pn.get_parent_node_3d().global_transform.basis.orthonormalized().inverse() * d, v0[1])
			_sync_fields()
		return
	var r := _resolve_bone(sel_bone)
	if r[0] == null or r[1] < 0:
		return
	var sk: Skeleton3D = r[0]
	var parent := sk.get_bone_parent(r[1])
	var pb := sk.global_transform.basis
	if parent >= 0:
		pb = _bone_global(sk, parent).basis
	var v := _target_values()
	_write_values(v[0] + pb.inverse() * d, v[1])
	_sync_fields()

func _visible_targets() -> Array:
	var names := PackedStringArray()
	if fp:
		if vm:
			names = vm.bone_names()
	else:
		if cm:
			names = cm.bone_names()
		if tp_weapon:
			names.append_array(tp_weapon.bone_names())
	var f := target_filter.text.strip_edges().to_lower() if target_filter else ""
	var out := []
	for n in names:
		var low := n.to_lower()
		var bone := low.get_slice(":", 1) if low.contains(":") else low
		var is_part := (fp and not low.contains("arms")) or (not fp and low.contains(":"))
		match bone_side:
			1:
				if not (bone.ends_with("_l") or bone.begins_with("left")):
					continue
			2:
				if not (bone.ends_with("_r") or bone.begins_with("right")):
					continue
			3:
				if not is_part:
					continue
		if f != "" and not low.contains(f):
			continue
		out.append(n)
	return out

func _bone_edited(n: String) -> bool:
	if _is_grip(n):
		return prof().grips(fp).has(n.substr(1))
	if prof().bone_rest(fp).has(n):
		return true
	if rest_group != "":
		var gd: Dictionary = prof().group_rest(fp).get(rest_group, {})
		if (gd.get("bones", {}) as Dictionary).has(n):
			return true
	for key in _keys():
		if key.has("bones") and key["bones"].has(n):
			return true
	return false

func _fill_targets() -> void:
	if target_list == null:
		return
	target_list.clear()
	var i := target_list.add_item("◆  WHOLE WEAPON  (gun + arms)" if fp else "◆  WHOLE WEAPON")
	target_list.set_item_metadata(i, "")
	if sel_bone == "":
		target_list.select(i)
	var gt := _gun_target()
	if gt != "":
		i = target_list.add_item("◆  GUN  (in the hands)")
		target_list.set_item_metadata(i, gt)
		target_list.set_item_custom_fg_color(i, Color(1, 0.6, 0.1))
		if sel_bone == gt:
			target_list.select(i)
	for g in _grip_targets():
		i = target_list.add_item(("✋• " if _bone_edited(g) else "✋  ") + GRIP_LABELS[g])
		target_list.set_item_metadata(i, g)
		target_list.set_item_custom_fg_color(i, Color(1, 0.75, 0.4) if g == "@GripR" else Color(0.45, 0.9, 1))
		if g == sel_bone:
			target_list.select(i)
	for n in _reload_targets():
		i = target_list.add_item("⟳  " + RELOAD_LABELS[n])
		target_list.set_item_metadata(i, n)
		target_list.set_item_custom_fg_color(i, Color(0.55, 1, 0.7))
		if n == sel_bone:
			target_list.select(i)
	for n in _visible_targets():
		i = target_list.add_item(("•  " if _bone_edited(n) else "    ") + _bone_label(n))
		target_list.set_item_metadata(i, n)
		if n == sel_bone:
			target_list.select(i)
	if overlay:
		overlay.queue_redraw()

func _select_target(n: String) -> void:
	sel_bone = n
	_fill_targets()
	for i in target_list.item_count:
		if target_list.get_item_metadata(i) == n:
			target_list.ensure_current_is_visible()
	_sync_fields()
	timeline.queue_redraw()

## The weapon's own handle: a diamond at the middle of the gun's meshes, in every view and for
## every weapon (the fiction guns have no gun bone to grab, so this is how you get at the gun).
func _weapon_handle() -> Vector3:
	var model: Node = vm if fp else tp_weapon
	if model == null:
		return Vector3.INF
	var ab := AABB()
	var first := true
	var bone_sum := Vector3.ZERO
	var bone_n := 0
	for mi in _weapon_meshes(model):
		var m := mi as MeshInstance3D
		var sk := m.get_node_or_null(m.skeleton) as Skeleton3D if m.skin != null else null
		if sk:
			# skinned (pack guns): the mesh's box is its rest pose, so go by where the bones are
			for i in sk.get_bone_count():
				bone_sum += _bone_global(sk, i).origin
				bone_n += 1
			continue
		var b := m.global_transform * m.get_aabb()
		ab = b if first else ab.merge(b)
		first = false
	if bone_n > 0:
		return bone_sum / float(bone_n)
	return Vector3.INF if first else ab.get_center()

func _near_weapon_handle(p: Vector2) -> bool:
	var w := _weapon_handle()
	if w == Vector3.INF or cam.is_position_behind(w):
		return false
	return cam.unproject_position(w).distance_to(p) < 16.0

## The gun's meshes: not the arms rig, not a skinned arm.
func _weapon_meshes(model: Node) -> Array:
	var out := []
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.is_visible_in_tree() or m.mesh == null:
			continue
		var path := String(m.get_path())
		if path.contains("Arms") or path.contains("ArmsRig"):
			continue
		if m.skeleton != NodePath("") and m.skin != null:
			var sk := m.get_node_or_null(m.skeleton)
			if sk and String(sk.get_path()).contains("Arms"):
				continue
		out.append(m)
	return out

## Is the screen point over the weapon's own meshes (not the arms or the character)?
func _hits_weapon(p: Vector2) -> bool:
	var model: Node = vm if fp else tp_weapon
	if model == null:
		return false
	for mi in _weapon_meshes(model):
		var m := mi as MeshInstance3D
		var ab := m.get_aabb()
		var rect := Rect2()
		var first := true
		for i in 8:
			var w: Vector3 = m.global_transform * ab.get_endpoint(i)
			if cam.is_position_behind(w):
				continue
			var sp := cam.unproject_position(w)
			rect = Rect2(sp, Vector2.ZERO) if first else rect.expand(sp)
			first = false
		if not first and rect.grow(4).has_point(p):
			return true
	return false

func _pick_bone(p: Vector2) -> String:
	var best := ""
	var best_d := 11.0
	for n in _grip_targets() + _reload_targets() + _visible_targets():
		var w := _bone_world(n).origin
		if cam.is_position_behind(w):
			continue
		var sp := cam.unproject_position(w)
		var d := sp.distance_to(p)
		if d < best_d:
			best_d = d
			best = n
	return best

func _draw_overlay() -> void:
	if cam == null:
		return
	if show_guides:
		_draw_guides()
	_draw_weapon_handle()
	if not show_bones:
		return
	for n in _reload_targets():
		var rw := _bone_world(n).origin
		if cam.is_position_behind(rw):
			continue
		var rsp := cam.unproject_position(rw)
		var rc := Color(0.55, 1, 0.7)
		if n == sel_bone:
			overlay.draw_arc(rsp, 11.0, 0, TAU, 24, Color(1, 1, 1), 1.5)
			rc = Color(1, 0.6, 0.1)
		overlay.draw_polyline(PackedVector2Array([rsp + Vector2(0, -6), rsp + Vector2(6, 0), rsp + Vector2(0, 6), rsp + Vector2(-6, 0), rsp + Vector2(0, -6)]), rc, 2.0)
	for n in _visible_targets():
		if n.begins_with("part:"):
			var pw := _bone_world(n).origin
			if not cam.is_position_behind(pw):
				var psp := cam.unproject_position(pw)
				if n == sel_bone:
					overlay.draw_circle(psp, 7.0, Color(1, 0.6, 0.1))
					overlay.draw_arc(psp, 11.0, 0, TAU, 24, Color(1, 1, 1), 1.5)
				else:
					overlay.draw_rect(Rect2(psp - Vector2(4, 4), Vector2(8, 8)), Color(1, 0.85, 0.3) if _bone_edited(n) else Color(0.55, 1, 0.7, 0.9))
			continue
		var r := _resolve_bone(n)
		if r[0] == null or r[1] < 0:
			continue
		var sk: Skeleton3D = r[0]
		var w := _bone_global(sk, r[1]).origin
		if cam.is_position_behind(w):
			continue
		var sp := cam.unproject_position(w)
		var par: int = sk.get_bone_parent(r[1])
		if par >= 0 and n != sel_bone:
			var pw := _bone_global(sk, par).origin
			if not cam.is_position_behind(pw):
				overlay.draw_line(cam.unproject_position(pw), sp, Color(0.6, 0.85, 1, 0.25), 1.0)
		if n == sel_bone:
			overlay.draw_circle(sp, 7.0, Color(1, 0.6, 0.1))
			overlay.draw_arc(sp, 11.0, 0, TAU, 24, Color(1, 1, 1), 1.5)
		else:
			overlay.draw_circle(sp, 3.5, Color(0.55, 0.85, 1, 0.9) if not _bone_edited(n) else Color(1, 0.85, 0.3))

func _draw_weapon_handle() -> void:
	var w := _weapon_handle()
	if w == Vector3.INF or cam.is_position_behind(w):
		return
	var c := cam.unproject_position(w)
	var on := sel_bone == _gun_target()
	var r := 10.0 if on else 8.0
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0), c + Vector2(0, -r)])
	overlay.draw_colored_polygon(pts.slice(0, 4), Color(1, 0.6, 0.1) if on else Color(0, 0, 0, 0.55))
	overlay.draw_polyline(pts, Color(1, 1, 1) if on else Color(1, 0.75, 0.4), 2.0)
	overlay.draw_string(UiTheme.font(), c + Vector2(r + 4, 5), "GUN", HORIZONTAL_ALIGNMENT_LEFT, -1, 16,
		Color(1, 1, 1) if on else Color(1, 0.75, 0.4))

## Crosshair (first person: where shots go), the muzzle and its line, and the two hand grips with
## the way the knuckles point. Grips can be clicked like bone dots.
func _draw_guides() -> void:
	var sz := overlay.size
	if fp:
		var c := sz / 2.0
		for pass_i in 2:
			var col := Color(0, 0, 0, 0.6) if pass_i == 0 else Color(1, 1, 1, 0.9)
			var wdt := 4.0 if pass_i == 0 else 2.0
			overlay.draw_line(c - Vector2(14, 0), c - Vector2(4, 0), col, wdt)
			overlay.draw_line(c + Vector2(4, 0), c + Vector2(14, 0), col, wdt)
			overlay.draw_line(c - Vector2(0, 14), c - Vector2(0, 4), col, wdt)
			overlay.draw_line(c + Vector2(0, 4), c + Vector2(0, 14), col, wdt)
		overlay.draw_line(Vector2(c.x, sz.y - 40), Vector2(c.x, sz.y), Color(1, 1, 1, 0.18), 1.0)
	var wm: WeaponModel = vm if fp else tp_weapon
	if wm:
		var mz := wm.get_muzzle_position()
		if mz.distance_to(wm.global_position) > 0.02 and not cam.is_position_behind(mz):
			# weapons are built barrel-along -Z (holder frame)
			var fwd := -wm._offset_node().global_transform.basis.z.normalized()
			var far := mz + fwd * (0.6 if fp else 1.2)
			var p0 := cam.unproject_position(mz)
			if not cam.is_position_behind(far):
				overlay.draw_line(p0, cam.unproject_position(far), Color(1, 0.3, 0.25, 0.7), 2.0)
			overlay.draw_circle(p0, 4.0, Color(1, 0.3, 0.25))
	for g in _grip_targets():
		var m := _grip_node(g)
		var gp := m.global_position
		if cam.is_position_behind(gp):
			continue
		var col2 := Color(1, 0.6, 0.15) if g == "@GripR" else Color(0.3, 0.85, 1)
		var sp := cam.unproject_position(gp)
		var tip := gp - m.global_transform.basis.z.normalized() * (0.05 if fp else 0.08)
		if not cam.is_position_behind(tip):
			overlay.draw_line(sp, cam.unproject_position(tip), col2, 2.5)
		var r := 9.0 if g == sel_bone else 6.5
		overlay.draw_arc(sp, r, 0, TAU, 20, col2, 2.5)
		overlay.draw_string(ThemeDB.fallback_font, sp + Vector2(10, -8), "R" if g == "@GripR" else "L",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col2)

func _unhandled_key_input(e: InputEvent) -> void:
	var k := e as InputEventKey
	if k == null or not k.pressed:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	if k.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN]:
		_arrow_nudge(k)
		get_viewport().set_input_as_handled()
		return
	if k.echo:
		return
	if k.ctrl_pressed and k.keycode == KEY_Z:
		_undo_redo(k.shift_pressed)
		return
	if k.ctrl_pressed and k.keycode == KEY_Y:
		_undo_redo(true)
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
		KEY_A:
			if not k.ctrl_pressed:
				_set_play_all(not play_all)
		KEY_W, KEY_ESCAPE:
			# back to the whole weapon from a bone or grip
			if sel_bone != "":
				_select_target("")

## Arrow keys move the selected target in the view plane (PgUp / PgDn: toward / away), Shift = 5x.
## Hold Ctrl to rotate instead (1 degree a press, Shift = 5).
func _arrow_nudge(k: InputEventKey) -> void:
	_set_playing(false)
	var dx := 0.0
	var dy := 0.0
	var dz := 0.0
	match k.keycode:
		KEY_LEFT: dx = -1.0
		KEY_RIGHT: dx = 1.0
		KEY_UP: dy = 1.0
		KEY_DOWN: dy = -1.0
		KEY_PAGEUP: dz = 1.0
		KEY_PAGEDOWN: dz = -1.0
	var mul := 5.0 if k.shift_pressed else 1.0
	if k.ctrl_pressed:
		var a := deg_to_rad(1.0) * mul
		var dq := Quaternion(cam.global_basis.y, dx * a) * Quaternion(cam.global_basis.x, -dy * a) * Quaternion(-cam.global_basis.z, dz * a)
		if _is_grip():
			_rotate_grip_world(dq)
		elif sel_bone != "" and sel_bone != GUN:
			_rotate_bone_world(dq)
		else:
			var v := _target_values()
			_write_values(v[0], v[1] + Vector3(-dy, dx, dz) * mul)
			_sync_fields()
		return
	var step := (0.002 if fp else 0.005) * mul
	var d := (cam.global_basis.x * dx + cam.global_basis.y * dy - cam.global_basis.z * dz) * step
	if _is_grip():
		_move_grip_world(d)
	elif sel_bone != "" and sel_bone != GUN:
		_move_bone_world(d)
	else:
		_nudge_world(d)

# =============================================================== UI construction

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	UiTheme.apply(root)    # the menus' Half-Life / CS look
	var bg := ColorRect.new()
	bg.color = Color8(30, 34, 27)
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
	lv.add_child(_header("REST POSE GROUP"))
	group_opt = OptionButton.new()
	group_opt.item_selected.connect(func(i: int) -> void:
		var g := String(group_opt.get_item_metadata(i))
		var cats := WeaponAnimProfile.categories(fp)
		if g != "" and not action in (cats[g] as Array):
			_action_of_group(String((cats[g] as Array)[0]))
			return
		if g == "" and WeaponAnimProfile.category_of(fp, action) != "":
			# Show an action that really uses the plain pose, so edits are visible.
			for a in action_names():
				if WeaponAnimProfile.category_of(fp, a) == "" and a in used_actions():
					_action_of_group(a)
					return
		rest_group = g
		edit_key_mode = false
		_sync_fields()
		_pose())
	lv.add_child(group_opt)
	group_hint = _small("")
	group_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(group_hint)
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
	char_row.add_child(_small("Carried as (third person)"))
	hold_opt = OptionButton.new()
	hold_opt.tooltip_text = "How the character carries this weapon: where it sits in front of the chest and how the hands take it."
	hold_opt.item_selected.connect(_on_hold_selected)
	char_row.add_child(hold_opt)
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
	var wrap := Control.new()
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.clip_contents = true
	center.add_child(wrap)
	view_box = SubViewportContainer.new()
	view_box.stretch = true
	view_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	view_box.gui_input.connect(_on_view_input)
	wrap.add_child(view_box)
	overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	wrap.add_child(overlay)
	var tl_panel := UiTheme.window()
	center.add_child(tl_panel)
	var tv := VBoxContainer.new()
	tl_panel.add_child(tv)
	var row1 := HBoxContainer.new()
	play_btn = _btn("▶  PLAY", func() -> void: _set_playing(not playing))
	play_btn.size_flags_horizontal = 0
	play_btn.custom_minimum_size.x = 120
	row1.add_child(play_btn)
	all_btn = _toggle("⟳ ALL ACTIONS  (A)", func() -> void: _set_play_all(all_btn.button_pressed))
	all_btn.size_flags_horizontal = 0
	all_btn.tooltip_text = "Plays every action this weapon uses, one after another, so you can check a fix everywhere."
	row1.add_child(all_btn)
	loop_chk = CheckBox.new()
	loop_chk.text = "Loop"
	loop_chk.toggled.connect(func(v: bool) -> void: looping = v)
	row1.add_child(loop_chk)
	time_label = Label.new()
	time_label.clip_text = true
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
		var kb := _btn(b[0], b[1])
		kb.clip_text = true
		kb.custom_minimum_size.x = 40
		kb.add_theme_font_size_override("font_size", 13)
		row2.add_child(kb)
	tv.add_child(row2)
	var help := _small("Weapon: drag = move, Shift+drag = rotate, wheel = push/pull   |   Bone: drag = rotate, Shift+drag = move, wheel = twist" +
		"   |   Grip: drag = move, Shift+drag = rotate   |   Arrows / PgUp / PgDn nudge (Ctrl = rotate, Shift = x5)" +
		"   |   3rd person: RMB = orbit, wheel = zoom (Ctrl+wheel = edit)   |   Space play, A all actions, GUN diamond: the gun in the hands, W / Esc: whole weapon, K key, Ctrl+Z / Ctrl+Y, Ctrl+S save")
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = 200
	tv.add_child(help)

	# ---------------- right: clip / transform / save
	var right := _panel(370)
	hb.add_child(right)
	var rscroll := ScrollContainer.new()
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(rscroll)
	var rv := _vbox(rscroll)
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_header("CLIP"))
	clip_opt = OptionButton.new()
	clip_opt.fit_to_longest_item = false
	clip_opt.item_selected.connect(_on_clip_selected)
	rv.add_child(clip_opt)
	rv.add_child(_header("TARGET"))
	var frow := HBoxContainer.new()
	var side_opt := OptionButton.new()
	for it in ["All bones", "Left side", "Right side", "Weapon parts"]:
		side_opt.add_item(it)
	side_opt.item_selected.connect(func(i: int) -> void:
		bone_side = i
		_fill_targets())
	frow.add_child(side_opt)
	target_filter = LineEdit.new()
	target_filter.placeholder_text = "Search: index, thumb, hand..."
	target_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	target_filter.text_changed.connect(func(_t: String) -> void: _fill_targets())
	frow.add_child(target_filter)
	rv.add_child(frow)
	target_list = ItemList.new()
	target_list.custom_minimum_size.y = 230
	target_list.item_selected.connect(func(i: int) -> void: _select_target(target_list.get_item_metadata(i)))
	rv.add_child(target_list)
	var show_chk := CheckBox.new()
	show_chk.text = "Show bone dots (click one to select it)"
	show_chk.button_pressed = true
	show_chk.toggled.connect(func(v: bool) -> void: show_bones = v)
	rv.add_child(show_chk)
	var guide_chk := CheckBox.new()
	guide_chk.text = "Show guides (crosshair, muzzle line, R / L grips)"
	guide_chk.button_pressed = true
	guide_chk.toggled.connect(func(v: bool) -> void: show_guides = v)
	rv.add_child(guide_chk)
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
	pos_label = _small("Position (m)")
	rv.add_child(pos_label)
	var prow := HBoxContainer.new()
	for i in 3:
		var s := _spin(-3.0, 3.0, 0.002)
		s.prefix = ["X", "Y", "Z"][i]
		s.value_changed.connect(_on_field_changed)
		f_pos.append(s)
		prow.add_child(s)
	rv.add_child(prow)
	rot_label = _small("Rotation (degrees)")
	rv.add_child(rot_label)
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
	rrow2.add_child(_btn("RESET REST", _reset_rest))
	rrow2.add_child(_btn("RESET ACTION", _reset_action))
	rv.add_child(rrow2)
	var rrow3 := HBoxContainer.new()
	var cb := _btn("COPY REST", _copy_rest)
	cb.tooltip_text = "Copies this view's rest pose (weapon offset, scale, bone fixes, hand grips) to paste onto another weapon or group."
	rrow3.add_child(cb)
	rrow3.add_child(_btn("PASTE REST", _paste_rest))
	var rvb := _btn("RESET VIEW", _reset_view)
	rvb.tooltip_text = "Clears everything this weapon has in this view (rest, groups, grips, clips, keys). Ctrl+Z undoes it."
	rrow3.add_child(rvb)
	rv.add_child(rrow3)
	var urow := HBoxContainer.new()
	undo_btn = _btn("↶ UNDO  (Ctrl+Z)", func() -> void: _undo_redo(false))
	redo_btn = _btn("REDO ↷  (Ctrl+Y)", func() -> void: _undo_redo(true))
	urow.add_child(undo_btn)
	urow.add_child(redo_btn)
	rv.add_child(urow)
	_update_undo_btns()
	# ---- reload system (first person, hand-IK weapons)
	mag_box = VBoxContainer.new()
	mag_box.add_theme_constant_override("separation", 6)
	mag_box.add_child(_header("RELOAD (MAG / PARTS)"))
	mag_info = _small("")
	mag_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mag_box.add_child(mag_info)
	mag_box.add_child(_small("Events on the reload timeline (green marks). Click one to jump there, drag a mark to retime it."))
	mag_list = ItemList.new()
	mag_list.custom_minimum_size.y = 120
	mag_list.item_selected.connect(_select_mag_event)
	mag_box.add_child(mag_list)
	var erow := HBoxContainer.new()
	var ev_opt := OptionButton.new()
	for k in MAG_EVENTS:
		ev_opt.add_item(k.to_upper())
	erow.add_child(ev_opt)
	erow.add_child(_btn("ADD AT PLAYHEAD", func() -> void: _add_mag_event(MAG_EVENTS[ev_opt.selected])))
	mag_box.add_child(erow)
	var erow2 := HBoxContainer.new()
	erow2.add_child(_btn("MOVE TO PLAYHEAD", _move_mag_event_here))
	erow2.add_child(_btn("DELETE EVENT", _delete_mag_event))
	mag_box.add_child(erow2)
	var mtips := _small("GRAB: the prop leaves the gun in the left hand. DROP: it falls. NEW: a fresh one appears in the hand. SEAT: it goes into its slot. EJECT: spent ones pop out. HIDE: gone.\n" +
		"Pick LEFT HAND PATH in TARGET to key where the left hand goes (Reach 0 = on its grip, 1 = at the point). RELOAD PROP targets place it in the gun / in the hand. GUN PART targets are the moving pieces split off the model: key them like bones.")
	mtips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mag_box.add_child(mtips)
	rv.add_child(mag_box)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(spacer)
	var tips := _small("Fix a bad hold for EVERY action: move the WHOLE WEAPON (where it sits / how big), or a HAND GRIP (where that hand holds it). Check it with ALL ACTIONS.\n" +
		"Rest pose group (top left) applies to every action in it (Default = all other actions).\n" +
		"Pick a bone (finger, hand, gun part) in TARGET, then edit its rest pose here.\n" +
		"Keys are offsets on top of the clip.\n" +
		"Each target (weapon or bone) blends only between keys that contain it.\n" +
		"Bone: drag = rotate, Shift+drag = move, wheel = twist.")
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
	var p := UiTheme.window()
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
	l.add_theme_color_override("font_color", UiTheme.TXT_DIM)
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
	s.custom_minimum_size.x = 60
	s.select_all_on_focus = true
	return s


## Timeline strip: ticks, clip extent, key diamonds and the playhead.
## Click/drag to scrub, click a diamond to select that key, drag a selected diamond to retime it.
class Timeline extends Control:
	var editor
	var _drag_key := -1
	var _drag_ev := -1
	var _scrubbing := false

	func _x(time: float) -> float:
		return 12.0 + (size.x - 24.0) * time / editor.span()

	func _time(x: float) -> float:
		return clampf((x - 12.0) / (size.x - 24.0), 0.0, 1.0) * editor.span()

	func _draw() -> void:
		if editor == null:
			return
		draw_rect(Rect2(Vector2.ZERO, size), UiTheme.BG_DARK.darkened(0.25))
		draw_rect(Rect2(Vector2.ZERO, size), UiTheme.BEVEL_DARK, false, 1.0)
		var sp: float = editor.span()
		var nat: float = editor.natural_length()
		if nat > 0.0:
			draw_rect(Rect2(_x(0), 6, _x(nat) - _x(0), size.y - 12), UiTheme.BG.darkened(0.1))
		var step := 0.1 if sp <= 3.0 else 0.5
		var font := get_theme_default_font()
		var tt := 0.0
		while tt <= sp + 0.0001:
			var major := is_zero_approx(fmod(tt + 0.00001, step * 5.0)) or fmod(tt + 0.00001, step * 5.0) < 0.0002
			draw_line(Vector2(_x(tt), size.y - (14 if major else 8)), Vector2(_x(tt), size.y), UiTheme.TXT_DIM)
			if major:
				draw_string(font, Vector2(_x(tt) + 2, 16), "%.1fs" % tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiTheme.TXT_DIM)
			tt += step
		var k: Array = editor._keys()
		for i in k.size():
			var x := _x(float(k[i]["t"]))
			var mine: bool = editor._chan_has(k[i])
			var c := UiTheme.ORANGE if i == editor.sel_key else (UiTheme.TXT if mine else UiTheme.TXT_DIM.darkened(0.3))
			var r := 8.0 if mine or i == editor.sel_key else 5.0
			var y := size.y * 0.55
			draw_colored_polygon(PackedVector2Array([Vector2(x, y - r), Vector2(x + r * 0.9, y), Vector2(x, y + r), Vector2(x - r * 0.9, y)]), c)
		if editor._mag_on_timeline():
			var evs: Array = editor._mag_events()
			for i in evs.size():
				var ex := _x(float(evs[i][0]))
				var ec := UiTheme.ORANGE if i == editor.mag_event else Color(0.4, 1, 0.6)
				draw_colored_polygon(PackedVector2Array([Vector2(ex - 6, 18), Vector2(ex + 6, 18), Vector2(ex, 28)]), ec)
				draw_string(font, Vector2(ex + 7, 30), String(evs[i][1]).substr(0, 4).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ec)
		var px := _x(editor.t)
		draw_line(Vector2(px, 0), Vector2(px, size.y), Color(1, 0.3, 0.3), 2.0)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := e as InputEventMouseButton
			if mb.pressed:
				editor._set_playing(false)
				_drag_ev = -1
				if editor._mag_on_timeline() and mb.position.y < 32:
					var evs: Array = editor._mag_events()
					for i in evs.size():
						if absf(_x(float(evs[i][0])) - mb.position.x) < 7.0:
							_drag_ev = i
					if _drag_ev >= 0:
						editor._select_mag_event(_drag_ev)
						return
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
				_drag_ev = -1
				_scrubbing = false
		elif e is InputEventMouseMotion:
			var mm := e as InputEventMouseMotion
			if _drag_ev >= 0 and editor.mag_event >= 0:
				editor._mag_events()[editor.mag_event][0] = snappedf(_time(mm.position.x), 0.01)
				editor._sort_mag_events()
				_drag_ev = editor.mag_event
				editor.t = float(editor._mag_events()[editor.mag_event][0])
				editor._mark_dirty()
				editor._fill_mag_ui()
				editor._pose()
			elif _drag_key >= 0 and editor.sel_key >= 0:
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
