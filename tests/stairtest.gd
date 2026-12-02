extends Node
## Walks the local player up a flight of 10 stairs (0.25 m rise, 0.3 m deep) and prints how long
## it took, the slowest walking speed on the way and the biggest single-frame jump of the camera.
var t := 0.0
var p
var stage := 0
var base := Vector3(0, 60, 0)
var start_t := 0.0
var min_speed := 99.0
var max_jump := 0.0
var last_cam := 0.0
func _ready() -> void:
	if get_tree().current_scene == self:
		var h := Node.new(); h.set_script(get_script()); h.name = "StairHelper"
		get_tree().root.add_child.call_deferred(h)
		Game.bot_count = 0
		Game.mode = "solo"
		get_tree().change_scene_to_file.call_deferred("res://scenes/world.tscn")
		set_process(false)
func _box(pos: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new(); var c := CollisionShape3D.new(); var s := BoxShape3D.new()
	s.size = size; c.shape = s; b.add_child(c); get_tree().current_scene.add_child(b); b.global_position = pos
func _physics_process(d: float) -> void:
	var w := get_tree().current_scene
	if w == null or not ("local_player" in w) or w.local_player == null:
		return
	p = w.local_player
	t += d
	if stage == 0 and t > 1.0:
		_box(base + Vector3(0, -0.5, -6), Vector3(4, 1, 24))
		for i in 10:
			var h := 0.25 * (i + 1)
			_box(base + Vector3(0, h / 2.0, -3.0 - i * 0.3 - 0.15), Vector3(4, h, 0.3))
		_box(base + Vector3(0, 1.25, -9.5), Vector3(4, 2.5, 7))   # landing
		p.global_position = base + Vector3(0, 0.05, 0)
		p.rotation.y = 0.0
		p.velocity = Vector3.ZERO
		Input.action_press("move_forward")
		stage = 1
	elif stage == 1:
		var z: float = p.global_position.z - base.z
		var cam: float = p.camera.global_position.y
		if z < -2.8 and start_t == 0.0:
			start_t = t
			last_cam = cam
		if start_t > 0.0 and z > -6.0:
			min_speed = minf(min_speed, Vector2(p.velocity.x, p.velocity.z).length())
			max_jump = maxf(max_jump, absf(cam - last_cam))
		last_cam = cam
		if z <= -6.0 or t > 12.0:
			print("[stairs] top=%s climb=%.2fs y=%.2f slowest=%.2f m/s biggest camera jump=%.3f m/frame" % [p.global_position.y - base.y > 2.4, t - start_t, p.global_position.y - base.y, min_speed, max_jump])
			get_tree().quit()
