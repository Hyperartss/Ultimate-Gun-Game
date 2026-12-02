extends Node
## Gore: three bots stand in front of you; one is shot (blood), one headshot hard (head pop),
## one blown up (gibs). Frames saved along the way. -- <dir> [gore level]
var t := 0.0
var step := 0
var out := ""
var bots: Array = []
func _ready() -> void:
	out = OS.get_cmdline_user_args()[0]
	if get_tree().current_scene == self:
		var h := Node.new(); h.set_script(get_script()); get_tree().root.add_child.call_deferred(h)
		Game.bot_count = 3
		Game.mode = "solo"
		Game.quirk_vote = false
		Game.cheater_on = false
		Game.gore = int(OS.get_cmdline_user_args()[1]) if OS.get_cmdline_user_args().size() > 1 else 2
		Game.map_path = "res://scenes/maps/test_yard.tscn"
		get_tree().change_scene_to_file.call_deferred("res://scenes/world.tscn")
		set_process(false)
func _shot(n: String) -> void:
	get_viewport().get_texture().get_image().save_png(out + "/" + n + ".png")
func _process(d: float) -> void:
	var w := get_tree().current_scene
	if w == null or not ("local_player" in w) or w.local_player == null or w.get_entities().size() < 4:
		return
	t += d
	var me = w.local_player
	if step == 0 and t > 1.5:
		bots = w.get_entities().filter(func(e): return e.is_bot)
		var base: Vector3 = me.global_position
		me.rotation.y = PI
		me.head.rotation.x = deg_to_rad(-8)
		for i in bots.size():
			var b = bots[i]
			b.set_quirk("afk")
			b.bot_afk_wake = 0.0
			b.global_position = base + Vector3((i - 1) * 2.4, 0, 5.0)
			b.net_pos = b.global_position
			b.rotation.y = 0.0
		step = 1
	elif step == 1 and t > 2.5:
		for i in 3:
			w.server_damage(String(bots[0].name), 18.0, String(me.name), false, false, "Pistol")
		w.server_damage(String(bots[1].name), 120.0, String(me.name), false, true, "AWP")
		step = 2
	elif step == 2 and t > 2.62 and not has_meta("a"):
		set_meta("a", 1)
		_shot("a_hits")
	elif step == 2 and t > 3.4 and not has_meta("p"):
		set_meta("p", 1)
		_shot("a2_headless")
	elif step == 2 and t > 3.5:
		w.server_explosion(bots[2].global_position + Vector3(0.6, 0.3, 0.3), 260.0, 1.6, String(me.name), "Rocket Launcher")
		step = 3
	elif step == 3 and t > 3.62:
		_shot("b_blast")
		step = 4
	elif step == 4 and t > 4.3:
		_shot("c_gibs")
		step = 5
	elif step == 5 and t > 7.0:
		_shot("d_after")
		Game.gore = 2
		Game.cheater_on = true
		get_tree().quit()
