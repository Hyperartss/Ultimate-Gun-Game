extends Node
## Gore cost: real rockets at bots standing still, plus a shotgun-style volley of small hits.
## Prints the worst frame after each event next to the baseline, and whether the rocket gibbed.
var t := 0.0
var step := 0
var bots: Array = []
var last := 0
var worst := {}
var phase := "load"
var frames := {}
func _ready() -> void:
	if get_tree().current_scene == self:
		var h := Node.new(); h.set_script(get_script()); get_tree().root.add_child.call_deferred(h)
		Game.bot_count = 3
		Game.mode = "solo"
		Game.quirk_vote = false
		Game.cheater_on = false
		Game.gore = 2
		get_tree().change_scene_to_file.call_deferred("res://scenes/world.tscn")
		set_process(false)
func _gibs(w) -> int:
	return w.gore.get_children().filter(func(c): return c is RigidBody3D).size()
func _rocket(w, me, b) -> void:
	var wd: WeaponData = load("res://weapons/data/rocket_launcher.tres")
	var from: Vector3 = me.global_position + Vector3(0, 1.4, 0)
	var to: Vector3 = b.global_position + Vector3(0, 1.0, 0)
	w.projectiles.server_spawn("rocket", String(me.name), wd, from, (to - from).normalized() * 30.0)
func _process(d: float) -> void:
	var now := Time.get_ticks_usec()
	if last > 0:
		worst[phase] = maxf(float(worst.get(phase, 0.0)), (now - last) / 1000.0)
		if not frames.has(phase): frames[phase] = []
		frames[phase].append((now - last) / 1000.0)
	last = now
	var w := get_tree().current_scene
	if w == null or not ("local_player" in w) or w.local_player == null or w.get_entities().size() < 4:
		return
	t += d
	var me = w.local_player
	if step == 0 and t > 1.0:
		bots = w.get_entities().filter(func(e): return e.is_bot)
		var base: Vector3 = me.global_position
		for i in bots.size():
			var b = bots[i]
			b.set_quirk("afk"); b.bot_afk_wake = 0.0
			b.global_position = base + Vector3((i - 1) * 3.0, 0, -6.0)
			b.net_pos = b.global_position
		step = 1
		phase = "base"
	elif step == 1 and t > 3.0:
		phase = "rocket1"; _rocket(w, me, bots[0]); step = 2
	elif step == 2 and t > 4.5:
		print("[bench] rocket1 dead=%s gib_chunks=%d" % [not bots[0].alive, _gibs(w)])
		phase = "pellets"
		for i in 8:
			w.server_damage(String(bots[1].name), 6.0, String(me.name), false, false, "Pump Shotgun")
		step = 3
	elif step == 3 and t > 6.0:
		phase = "rocket2"; _rocket(w, me, bots[2]); step = 4
	elif step == 4 and t > 7.5:
		print("[bench] rocket2 dead=%s gib_chunks=%d hp=%s" % [not bots[2].alive, _gibs(w), bots[2].health])
		phase = "after"; step = 5
	elif step == 5 and t > 9.0:
		for k in ["base", "rocket1", "pellets", "rocket2", "after"]:
			var f: Array = frames.get(k, [0.0]); f.sort()
			print("[bench] %-8s worst %6.1f ms  median %6.1f ms" % [k, float(worst.get(k, 0.0)), f[f.size() / 2]])
		print("[bench] gore cpu: %s" % [w.gore.get_meta("cpu", {})])
		get_tree().quit()
