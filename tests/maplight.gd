extends Node3D
## -- <map.tscn> <out.png> [off]: the map lit as in game, photographed from a few spots near its lamps.
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var m: Node3D = load(a[0]).instantiate()
	add_child(m)
	MapLighting.apply(m)
	var lamps := m.get_node_or_null("LampLights")
	if a.size() > 2 and a[2] == "off" and lamps:
		lamps.visible = false
	print("[maplight] lamps: ", lamps.get_child_count() if lamps else 0)
	var cam := Camera3D.new(); add_child(cam); cam.fov = 80
	var shots := []
	var spots := []
	if lamps:
		for i in mini(4, lamps.get_child_count()):
			spots.append(lamps.get_child(i).global_position)
	for p in spots:
		var from: Vector3 = p + Vector3(4.0, -1.5, 3.0)
		cam.look_at_from_position(from, p + Vector3(0, -1.5, 0))
		await get_tree().process_frame; await get_tree().process_frame; await RenderingServer.frame_post_draw
		shots.append(get_viewport().get_texture().get_image())
	if shots.is_empty():
		get_tree().quit(); return
	var w: int = shots[0].get_width(); var h: int = shots[0].get_height()
	var o := Image.create(w * 2, h * 2, false, shots[0].get_format())
	for i in shots.size():
		o.blit_rect(shots[i], Rect2i(0, 0, w, h), Vector2i((i % 2) * w, (i / 2) * h))
	o.save_png(a[1]); get_tree().quit()
