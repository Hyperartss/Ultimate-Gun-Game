extends Node
## Checks the editor tools: grips move the hands, undo/redo, ALL ACTIONS, hold override,
## copy/paste rest, body twist. Prints results; screenshots into the folder given as last arg.
var frame := 0
var ed
var out := ""
var visited := {}
var b0 := Vector3.ZERO
func _ready() -> void:
	out = OS.get_cmdline_user_args()[-1]
	ed = load("res://scenes/anim_editor.tscn").instantiate()
	add_child(ed)
func _hand(n: String) -> Vector3:
	if ed.fp:
		for sk in ed.vm.find_children("*", "Skeleton3D", true, false):
			var i: int = sk.find_bone(n)
			if i >= 0:
				return ed._bone_global(sk, i).origin
		return Vector3.INF
	var j: int = ed.cm.skeleton.find_bone(n)
	return ed._bone_global(ed.cm.skeleton, j).origin
func shot(name: String) -> void:
	get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
func _process(_d: float) -> void:
	frame += 1
	match frame:
		10:
			for c in Game.catalog():
				if String(c["name"]).contains("Killer"):
					ed.preview_char = c["path"]
					break
			ed.orbit = Vector2(2.5, -0.15)
			ed.wi = 3; ed.fp = false; ed._load_weapon()
			ed._select_action("aim"); ed._set_playing(false); ed.t = 0.0; ed._pose()
		30:
			b0 = _hand("LeftHand")
			ed._select_target("@GripL")
			ed._write_values(Vector3(0, 0, 0.12), Vector3.ZERO)
			ed._sync_fields()
		45:
			var b1 := _hand("LeftHand")
			print("TP left hand moved by grip: %.3f m  (grips=%s)" % [b1.distance_to(b0), ed.prof().tp_grips])
			shot("tp_grip")
			ed._undo_redo(false)
		60:
			print("after undo: tp_grips=%s  hand back: %.3f" % [ed.prof().tp_grips, _hand("LeftHand").distance_to(b0)])
			ed._undo_redo(true)
		70:
			print("after redo: tp_grips=%s" % [ed.prof().tp_grips])
			# hold override: carry it as a pistol
			for i in ed.hold_opt.item_count:
				if ed.hold_opt.get_item_metadata(i) == "pistol":
					ed.hold_opt.select(i); ed._on_hold_selected(i)
			print("hold override -> cm.hold_style=%s tp_hold=%s" % [ed.cm.hold_style, ed.prof().tp_hold])
		85:
			shot("tp_pistol_hold")
			ed._copy_rest()
			ed.wi = 2; ed._load_weapon()
			ed._select_action("aim"); ed._paste_rest()
			print("pasted onto %s: tp_grips=%s" % [ed.weapon().display_name, ed.prof().tp_grips])
			# body twist: hips 40 deg behind the aim
			ed.wi = 3; ed._load_weapon(); ed._select_action("aim"); ed._set_playing(false)
			ed.cm.body_twist = deg_to_rad(40.0)
			ed.cm.rotation.y = -deg_to_rad(40.0)
		100:
			shot("tp_twist")
			ed.cm.body_twist = 0.0
			ed.cm.rotation.y = 0.0
			ed.fp = true; ed.wi = 11; ed._load_weapon(); ed._select_action("idle"); ed._set_playing(false); ed.t = 0.0; ed._pose()
		115:
			b0 = _hand("hand_r")
			ed._select_target("@GripR")
			ed._write_values(Vector3(0.0, -0.03, 0.05), Vector3(0, 0, 20))
			ed._sync_fields()
		130:
			print("FP right hand moved by grip: %.3f m" % _hand("hand_r").distance_to(b0))
			shot("fp_grip")
			ed._set_play_all(true)
		_:
			if frame > 130:
				visited[ed.action] = true
			if frame > 130 and visited.size() >= ed.used_actions().size() or frame == 2500:
				print("ALL ACTIONS visited: ", visited.keys(), "  used: ", ed.used_actions())
				print("undo depth: ", ed._undo.size())
				get_tree().quit()
