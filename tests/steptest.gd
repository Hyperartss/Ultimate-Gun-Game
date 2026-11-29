extends Node
## Walks the local player into steps of 0.2 / 0.35 / 0.48 / 0.7 m and prints the heights reached.
var t := 0.0
var p
var stage := 0
var base := Vector3(0, 60, 0)
func _ready() -> void:
	if get_tree().current_scene == self:
		var h := Node.new(); h.set_script(get_script()); h.name = "StepHelper"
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
		# floor, then a run of steps along -Z, each 1.2 m deep
		_box(base + Vector3(0, -0.5, -6), Vector3(4, 1, 20))
		var h := 0.0
		for i in 4:
			var rise: float = [0.2, 0.35, 0.48, 0.7][i]
			h += rise
			_box(base + Vector3(0, h / 2.0, -2.0 - i * 1.2 - 0.6), Vector3(4, h, 1.2))
		p.global_position = base + Vector3(0, 0.05, 0)
		p.rotation.y = 0.0
		p.velocity = Vector3.ZERO
		Input.action_press("move_forward")
		stage = 1
	elif stage == 1 and t > 5.0:
		print("[step] y=%.2f z=%.2f (top of 3rd step = 1.03, 4th = 1.73)" % [p.global_position.y - base.y, p.global_position.z - base.z])
		get_tree().quit()
