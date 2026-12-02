extends Node
## Chat layout: a few lines (one *DEAD*) over the live HUD. -- <out.png> <level>
var t := 0.0
var done := false
func _ready() -> void:
	if get_tree().current_scene == self:
		var h := Node.new(); h.set_script(get_script()); get_tree().root.add_child.call_deferred(h)
		Game.bot_count = 3
		Game.mode = "solo"
		Game.quirk_vote = false
		Game.test_start_level = int(OS.get_cmdline_user_args()[1])
		get_tree().change_scene_to_file.call_deferred("res://scenes/world.tscn")
		set_process(false)
func _process(d: float) -> void:
	var w := get_tree().current_scene
	if w == null or not ("local_player" in w) or w.local_player == null:
		return
	t += d
	if t > 2.0 and not done:
		done = true
		w.cl_chat("Viper", "glhf", 0)
		w.cl_chat("Rook", "havoc is hacking", 0, true)
		w.cl_chat("Havoc", "gaming chair", 4)
		w.cl_chat(Game.player_name, "lol", Game.plate_color)
		w.cl_chat("Nomad", "THIS GAME IS RIGGED", 0)
	if t > 3.0:
		get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
		Game.test_start_level = -1
		get_tree().quit()
