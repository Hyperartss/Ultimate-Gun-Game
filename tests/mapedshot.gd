extends Node
## Screenshot of the map editor: -- <out.png>
var frame := 0
func _ready() -> void:
	add_child(load("res://scenes/map_editor.tscn").instantiate())
func _process(_d: float) -> void:
	frame += 1
	if frame == 60:
		get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
		get_tree().quit()
