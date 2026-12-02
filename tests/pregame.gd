extends Node
## Pre-game screen: opens a solo round, shoots the screen, ticks Campers + Bhoppers, turns off big
## models, presses Start, then checks the spawn. -- <dir>
var frame := -1
var out := ""
func _ready() -> void:
	out = OS.get_cmdline_user_args()[0]
	if get_tree().current_scene == self:
		var h := Node.new(); h.set_script(get_script()); h.name = "PGHelper"
		get_tree().root.add_child.call_deferred(h)
		Game.bot_count = 6
		Game.mode = "solo"
		Game.quirk_vote = true
		get_tree().change_scene_to_file.call_deferred("res://scenes/world.tscn")
		set_process(false)
func _process(_d: float) -> void:
	var w := get_tree().current_scene
	if w == null or not w.has_node("HUD"):
		return
	frame += 1
	var hud = w.get_node("HUD")
	if frame == 60:
		print("[pg] open=%s entities=%d left=%.1f" % [hud.is_pregame(), w.get_entities().size(), w.pg_left])
		(hud.pg_quirk_rows["camper"][0] as CheckBox).button_pressed = true
		(hud.pg_quirk_rows["bhop"][0] as CheckBox).button_pressed = true
		(hud.pg_rule_boxes["allow_big"] as CheckBox).button_pressed = false
	if frame == 90:
		get_viewport().get_texture().get_image().save_png(out + "/pregame.png")
		w.pg_start()
	if frame == 200:
		var qs := {}
		for e in w.get_entities():
			if e.is_bot:
				qs[e.display_name] = e.bot_quirk
			if Game.char_size(e.character) == "large":
				print("[pg] BANNED SIZE SPAWNED: ", e.display_name, " ", e.character)
		print("[pg] open=%s entities=%d quirks=%s allow_big=%s" % [hud.is_pregame(), w.get_entities().size(), qs, Game.allow_big])
		get_viewport().get_texture().get_image().save_png(out + "/after.png")
		Game.allow_big = true
		Game.save_settings()
		get_tree().quit()
