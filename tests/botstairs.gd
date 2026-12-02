extends Node
## A bot walks up the same 10-stair flight as stairtest with its own movement and hop logic.
## Prints the time, whether it jumped on the way, and the slowest pace.
var t := 0.0
var stage := 0
var base := Vector3(0, 60, 0)
var b
var jumps := 0
var start_t := 0.0
var min_speed := 99.0
func _ready() -> void:
	if get_tree().current_scene == self:
		var h := Node.new(); h.set_script(get_script()); h.name = "BotStairHelper"
		get_tree().root.add_child.call_deferred(h)
		Game.bot_count = 1
		Game.mode = "solo"
		Game.quirk_vote = false
		Game.cheater_on = false
		get_tree().change_scene_to_file.call_deferred("res://scenes/world.tscn")
		set_process(false)
func _box(pos: Vector3, size: Vector3) -> void:
	var bx := StaticBody3D.new(); var c := CollisionShape3D.new(); var s := BoxShape3D.new()
	s.size = size; c.shape = s; bx.add_child(c); get_tree().current_scene.add_child(bx); bx.global_position = pos
func _physics_process(d: float) -> void:
	var w := get_tree().current_scene
	if w == null or not ("local_player" in w) or w.local_player == null:
		return
	var bots: Array = w.get_entities().filter(func(e): return e.is_bot)
	if bots.is_empty():
		return
	t += d
	if stage == 0 and t > 1.0:
		b = bots[0]
		b.set_physics_process(false)   # the test drives it, with the bot's own move + hop
		w.local_player.global_position = base + Vector3(30, 0, 0)
		_box(base + Vector3(0, -0.5, -6), Vector3(4, 1, 24))
		_box(base + Vector3(30, -0.5, 0), Vector3(4, 1, 4))
		for i in 10:
			var hh := 0.25 * (i + 1)
			_box(base + Vector3(0, hh / 2.0, -3.0 - i * 0.3 - 0.15), Vector3(4, hh, 0.3))
		_box(base + Vector3(0, 1.25, -9.5), Vector3(4, 2.5, 7))
		b.global_position = base + Vector3(0, 0.05, 0)
		b.velocity = Vector3.ZERO
		stage = 1
	elif stage == 1:
		var dir := Vector3(0, 0, -1)
		var hop: bool = b._bot_should_hop(dir)
		if hop: jumps += 1
		b._apply_crouch(d)
		b._move(dir, b.RUN_SPEED if "RUN_SPEED" in b else 5.5, hop, d)
		var z: float = b.global_position.z - base.z
		if z < -2.8 and start_t == 0.0: start_t = t
		if start_t > 0.0 and z > -6.0:
			min_speed = minf(min_speed, Vector2(b.velocity.x, b.velocity.z).length())
		if z <= -6.0 or t > 12.0:
			print("[botstairs] top=%s climb=%.2fs jumps=%d slowest=%.2f m/s" % [b.global_position.y - base.y > 2.4, t - start_t, jumps, min_speed])
			get_tree().quit()
