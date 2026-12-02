extends Node
## A bot that says "brb" stands still until it says it's back.
var t := 0.0
var bot
var p0 := Vector3.ZERO
func _ready() -> void:
	if get_tree().current_scene == self:
		var h := Node.new(); h.set_script(get_script()); get_tree().root.add_child.call_deferred(h)
		Game.bot_count = 2
		Game.mode = "solo"
		Game.quirk_vote = false
		get_tree().change_scene_to_file.call_deferred("res://scenes/world.tscn")
		set_process(false)
func _process(d: float) -> void:
	var w := get_tree().current_scene
	if w == null or not ("local_player" in w) or w.get_entities().size() < 2:
		return
	t += d
	if bot == null and t > 2.0:
		bot = w.get_entities().filter(func(e): return e.is_bot and not e.bot_classic)[0]
		bot.set_meta("chat_next", 0.0)
		w._chat_queue.append([w.clock(), String(bot.name), "brb"])
		print("[brb] %s says brb" % bot.display_name)
	if bot and t > 4.0 and p0 == Vector3.ZERO:
		p0 = bot.global_position
		print("[brb] away=%.1f" % bot.bot_away)
		bot.bot_away = minf(bot.bot_away, 4.0)
	if bot and t > 7.0 and not has_meta("m"):
		set_meta("m", 1)
		print("[brb] moved while away: %.2f m" % bot.global_position.distance_to(p0))
	if t > 12.0:
		print("[brb] away now %.1f" % bot.bot_away)
		get_tree().quit()
