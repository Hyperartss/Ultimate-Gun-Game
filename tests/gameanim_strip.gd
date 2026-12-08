extends Node
## Saves frames of first-person actions from the animation editor's view (for checking keys).
## godot --path . tests/gameanim_strip.tscn -- <out dir> <weapon index>:<action> ...
var ed
var jobs := []
var out := ""
var cur := -1
var frame_i := 0
var wait := 0
const FRAMES := 8
func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	for i in range(1, args.size()):
		jobs.append(String(args[i]).split(":"))
	ed = load("res://scenes/anim_editor.tscn").instantiate()
	add_child(ed)
	ed.show_guides = OS.get_environment("GUIDES") == "1"
func _process(_d: float) -> void:
	if wait > 0:
		wait -= 1
		return
	if cur >= 0 and frame_i > 0:
		var img: Image = ed.sv.get_texture().get_image()
		img.save_png("%s/%s_%s_%d.png" % [out, jobs[cur][0], jobs[cur][1], frame_i - 1])
	if cur < 0 or frame_i >= FRAMES:
		cur += 1
		frame_i = 0
		if cur >= jobs.size():
			print("STRIP DONE"); get_tree().quit(); return
		ed.wi = int(jobs[cur][0]); ed.fp = true; ed._load_weapon()
		ed._select_action(jobs[cur][1]); ed._set_playing(false)
	var len: float = maxf(0.01, ed.vm.editor_length(StringName(jobs[cur][1])))
	ed.t = len * float(frame_i) / float(FRAMES - 1)
	ed._pose()
	frame_i += 1
	wait = 3
