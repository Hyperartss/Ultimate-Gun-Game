extends Node
## Contact sheet: every ladder weapon in the editor preview. -- <fp|tp> <out dir>
var frame := 0
var ed
var i := -1
var n := 0
var ids: Array = []
func _ready() -> void:
	ed = load("res://scenes/anim_editor.tscn").instantiate()
	add_child(ed)
func _process(_d: float) -> void:
	frame += 1
	var args := OS.get_cmdline_user_args()
	if frame == 10:
		for c in Game.catalog():
			if String(c["name"]).contains("Killer"):
				ed.preview_char = c["path"]
				break
		n = ed.weapons.size()
		if OS.has_environment("SHEET_IDS"):
			ids = Array(OS.get_environment("SHEET_IDS").split(",")).map(func(x): return int(x))
			n = ids.size()
	if frame >= 10 and (frame - 10) % 14 == 0:
		if i >= 0:
			ed.sv.get_texture().get_image().save_png(args[1] + "/w%02d.png" % (ids[i] if not ids.is_empty() else i))
		i += 1
		if i >= n:
			get_tree().quit()
			return
		ed.orbit = Vector2(float(OS.get_environment("SHEET_YAW")) if OS.has_environment("SHEET_YAW") else 2.2, -0.2)
		ed.orbit_dist = 2.2
		ed.wi = ids[i] if not ids.is_empty() else i; ed.fp = args[0] == "fp"; ed._load_weapon()
		ed._select_action(ed.used_actions()[0]); ed._set_playing(false); ed.t = 0.0; ed.show_bones = false; ed._pose()
