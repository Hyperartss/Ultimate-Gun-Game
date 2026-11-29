extends Node
## Anim editor: grab the GUN on an IK gun (zapper) and a pack gun (AR), move it, and check the
## hands stay put while the gun moves. -- [out.png]
var frame := 0
var ed
var stage := 0
var before := {}
func _ready() -> void:
	ed = load("res://scenes/anim_editor.tscn").instantiate()
	add_child(ed)
func _hands() -> Dictionary:
	var out := {}
	for n in ed.vm.bone_names():
		var l := String(n).to_lower()
		if l.contains("hand") and not l.contains("ik") and (l.ends_with("_r") or l.ends_with("_l") or l.ends_with(".r") or l.ends_with(".l")):
			out[n] = ed._bone_world(n).origin
	return out
func _gun_pos() -> Vector3:
	if ed.sel_bone != ed.GUN and ed.sel_bone != "":
		return ed._bone_world(ed.sel_bone).origin
	return ed._weapon_handle()
func _process(_d: float) -> void:
	frame += 1
	var weapons := [5, 2]   # zapper, assault rifle
	var idx := stage / 3
	if idx >= weapons.size():
		if OS.get_cmdline_user_args().size() > 0:
			get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
		print("AEGUN DONE"); get_tree().quit(); return
	var step := stage % 3
	if frame % 20 != 0:
		return
	if step == 0:
		ed.wi = weapons[idx]; ed.fp = true; ed._load_weapon()
		ed._select_action("idle"); ed._set_playing(false); ed.t = 0.0; ed._pose()
	elif step == 1:
		ed._select_target(ed._gun_target())
		before = _hands(); before["@gun"] = _gun_pos()
		print("[aegun] weapon %d target %s" % [weapons[idx], ed.sel_bone])
		for i in 10:
			ed._nudge_world(Vector3(-0.004, 0.003, 0)) if ed.sel_bone == ed.GUN else ed._move_bone_world(Vector3(-0.004, 0.003, 0))
	else:
		var after := _hands()
		var worst := 0.0
		for n in after:
			if before.has(n):
				worst = maxf(worst, (after[n] as Vector3).distance_to(before[n]))
		print("[aegun] gun moved %.3f m, hands moved at most %.4f m (%d hand bones)" % [_gun_pos().distance_to(before["@gun"]), worst, after.size()])
	stage += 1
