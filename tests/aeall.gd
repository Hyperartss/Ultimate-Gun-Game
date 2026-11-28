extends Node
var frame := 0
var ed
var visited := []
func _ready() -> void:
	ed = load("res://scenes/anim_editor.tscn").instantiate()
	add_child(ed)
func _process(_d: float) -> void:
	frame += 1
	if frame == 10:
		ed.wi = 11; ed.fp = true; ed._load_weapon()
		ed._set_play_all(true)
	if frame > 10 and (visited.is_empty() or visited[-1] != ed.action):
		visited.append(ed.action)
		print("now ", ed.action, " t=", Time.get_ticks_msec())
	if frame > 10 and (visited.size() > ed.used_actions().size() or frame > 3000):
		print("visited ", visited, "\nused    ", ed.used_actions(), "\nplay_all ", ed.play_all, " frames ", frame)
		get_tree().quit()
