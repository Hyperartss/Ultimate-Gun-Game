extends Node
var frame := 0
var ed
var out := "/tmp/aef"
func _ready() -> void:
	ed = load("res://scenes/anim_editor.tscn").instantiate()
	add_child(ed)
func _process(_d: float) -> void:
	frame += 1
	var steps := [[0.0, 0.0], [-50.0, 50.0], [50.0, -50.0]]
	if frame == 10:
		for c in Game.catalog():
			if String(c["name"]).contains("Killer"):
				ed.preview_char = c["path"]
				break
		ed.orbit = Vector2(0.6, -0.5)
		ed.orbit_dist = 3.2
		ed.wi = 3; ed.fp = false; ed._load_weapon(); ed._select_action("aim"); ed._set_playing(false); ed.show_bones = false
	for k in steps.size():
		if frame == 20 + k * 25:
			ed.cm.rotation.y = deg_to_rad(steps[k][0])
			ed.cm.body_twist = deg_to_rad(steps[k][1])
			ed.cm.set_aim_world_dir(Vector3(0, 0, -1))
			ed._update_orbit()
		if frame == 40 + k * 25:
			get_viewport().get_texture().get_image().save_png(out + "/tw%d.png" % k)
	if frame == 100:
		get_tree().quit()
