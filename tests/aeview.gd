extends Node
## Screenshot of the animation editor: -- <weapon index> <fp|tp> <action> <out.png>
var frame := 0
var ed
func _ready() -> void:
	ed = load("res://scenes/anim_editor.tscn").instantiate()
	add_child(ed)
func _process(_d: float) -> void:
	frame += 1
	var args := OS.get_cmdline_user_args()
	if frame == 15:
		var cat: Array = Game.catalog()
		for c in cat:
			if String(c["name"]).contains(OS.get_environment("AE_CHAR") if OS.has_environment("AE_CHAR") else "Killer"):
				ed.preview_char = c["path"]
				break
		if OS.has_environment("AE_YAW"):
			ed.orbit = Vector2(float(OS.get_environment("AE_YAW")), -0.15)
		ed.wi = int(args[0]); ed.fp = args[1] == "fp"; ed._load_weapon()
		ed._select_action(args[2]); ed._set_playing(false); ed.t = 0.0; ed._pose()
	if frame == 45:
		get_viewport().get_texture().get_image().save_png(args[3])
		get_tree().quit()
