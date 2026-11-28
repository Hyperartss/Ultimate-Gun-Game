extends Node
## Screenshot of the main menu: -- <out.png> [panel: party|settings]
var frame := 0
var menu
func _ready() -> void:
	menu = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
func _process(_d: float) -> void:
	frame += 1
	var args := OS.get_cmdline_user_args()
	if frame == 20 and args.size() > 1:
		if args[1] == "party": menu._show_panel(menu.party_panel)
		elif args[1] == "settings": menu._show_panel(menu.settings_panel)
	if frame == (int(OS.get_environment("SHOT_FRAME")) if OS.has_environment("SHOT_FRAME") else 60):
		get_viewport().get_texture().get_image().save_png(args[0])
		get_tree().quit()
