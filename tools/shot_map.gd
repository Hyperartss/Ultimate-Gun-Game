## Renders a scene map through the lighting pass, to eyeball sun/shadows/sky/fog. Needs a display.
## godot --path . tools/shot_map.tscn -- dust2
extends Node3D

const MapLighting := preload("res://scripts/lighting.gd")


func _ready() -> void:
	get_window().size = Vector2i(640, 360)
	DirAccess.make_dir_recursive_absolute("res://tools/shots")
	var args := OS.get_cmdline_user_args()
	var key := String(args[0]) if args.size() > 0 else "dust2"
	var ps := load("res://scenes/maps/%s.tscn" % key) as PackedScene
	var map := ps.instantiate() as Node3D
	add_child(map)
	var plain := args.size() > 1 and String(args[1]) == "plain"
	var close := args.has("close")
	var grit := args.has("grit")
	if not plain:
		MapLighting.apply(map)
	if grit:
		# The same screen pass the match HUD draws, so the grain/quantise can be eyeballed here.
		var layer := CanvasLayer.new()
		add_child(layer)
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var gm := ShaderMaterial.new()
		gm.shader = preload("res://shaders/grit.gdshader")
		rect.material = gm
		layer.add_child(rect)

	var box := AABB()
	var first := true
	for n in map.find_children("*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		if m.mesh == null:
			continue
		var b := m.global_transform * m.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var centre := box.get_center()
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 70.0
	# "close" gives an eye-level shot: the angle you actually play at, where flat shading and the
	# shadow terminator are easy to judge.
	var eye := Vector3(box.size.x * 0.18, maxf(box.size.y * 0.35, 5.0), box.size.z * 0.22) if close \
		else Vector3(box.size.x * 0.3, maxf(box.size.y * 0.8, 14.0), box.size.z * 0.3)
	cam.look_at_from_position(centre + eye, centre + Vector3(0, -box.size.y * 0.15, 0), Vector3.UP)
	cam.current = true
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(
		"res://tools/shots/map_%s%s%s%s.png" % [key, "_plain" if plain else "", "_close" if close else "", "_grit" if grit else ""])
	print("map=%s aabb=%s" % [key, str(box)])
	get_tree().quit()
