extends Node
## Pause menu screenshots: starts a solo match, pauses, then opens Options > Keys. -- <dir>
## Run with: res://tests/pauseshot.tscn -- <dir>   (Game args via env not needed; uses autosolo)
var frame := -1
var out := ""
func _ready() -> void:
	out = OS.get_cmdline_user_args()[0]
	if get_parent() == get_tree().root and get_tree().current_scene == self:
		var h := Node.new()
		h.set_script(get_script())
		get_tree().root.add_child.call_deferred(h)
		Game.bot_count = 3
		Game.mode = "solo"
		get_tree().change_scene_to_file.call_deferred("res://scenes/world.tscn")
		set_process(false)
func _process(_d: float) -> void:
	var w := get_tree().current_scene
	if w == null or not w.has_node("HUD"):
		return
	frame += 1
	var hud = w.get_node("HUD")
	if frame == 120:
		hud.toggle_pause()
	if frame == 140:
		get_viewport().get_texture().get_image().save_png(out + "/pause.png")
		hud.pause_options.open()
		var tabs: TabContainer = hud.pause_options.find_children("*", "TabContainer", true, false)[0]
		tabs.current_tab = 1
	if frame == 160:
		get_viewport().get_texture().get_image().save_png(out + "/pause_audio.png")
		get_tree().quit()
