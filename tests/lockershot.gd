extends Node
## Screenshot of the Locker once the card portraits are done: -- <out.png> [bot index]
var frame := 0
var lk
func _ready() -> void:
	lk = load("res://scenes/customize.tscn").instantiate()
	add_child(lk)
func _process(_d: float) -> void:
	frame += 1
	var args := OS.get_cmdline_user_args()
	if frame == 5 and args.size() > 1:
		lk._select_slot(int(args[1]))
	if frame > 30 and ((lk._thumb_queue.is_empty() and not lk._thumb_busy) or frame > 3000):
		print("[locker] thumbs done at frame ", frame, " cards ", lk.cards.size())
		get_viewport().get_texture().get_image().save_png(args[0])
		get_tree().quit()
