extends Node
## Menu backdrop follows the map picker: shots before and after stepping the map. -- <dir>
var frame := 0
var menu
func _ready() -> void:
	menu = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
func _process(_d: float) -> void:
	frame += 1
	var out := OS.get_cmdline_user_args()[0]
	if frame == 180:
		print("[menumap] A map=%s backdrop=%s" % [menu.maps[menu.map_i]["name"], menu.backdrop_path])
		get_viewport().get_texture().get_image().save_png(out + "/mapA.png")
		menu._step_map(1)
	if frame == 420:
		print("[menumap] B map=%s backdrop=%s" % [menu.maps[menu.map_i]["name"], menu.backdrop_path])
		get_viewport().get_texture().get_image().save_png(out + "/mapB.png")
		menu._show_panel(menu.settings_panel)
		var tabs: TabContainer = menu.settings_panel.find_children("*", "TabContainer", true, false)[0]
		tabs.current_tab = 2
	if frame == 450:
		get_viewport().get_texture().get_image().save_png(out + "/keys.png")
		menu._step_map(-1)
		get_tree().quit()
