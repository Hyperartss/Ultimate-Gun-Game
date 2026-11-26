extends Node3D
## Renders baked weapon sources: side (from +X), top (from +Y), back (from +Z) with a 5 cm grid.
## Overlays the old procedural model in red where one exists. Grip marked as a yellow cross.
## Args: --ids=a,b,c --rebake --out=/dir --items (use the builder's item frame: grip at origin)

var B = load("res://tools/build_assets.gd")

func _ready():
	var ids: PackedStringArray = []
	var out := "/tmp/srcview"
	var rebake := false
	var items := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ids="): ids = a.substr(6).split(",")
		elif a.begins_with("--out="): out = a.substr(6)
		elif a == "--rebake": rebake = true
		elif a == "--items": items = true
	DirAccess.make_dir_recursive_absolute(out)
	if ids.is_empty(): ids = PackedStringArray(WeaponSources.all().keys())
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.16, 0.17, 0.2)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color(0.7, 0.7, 0.7)
	add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, 30, 0); add_child(sun)
	for id in ids:
		var mesh := WeaponSources.mesh(id, rebake)
		var holder := Node3D.new(); add_child(holder)
		var mi := MeshInstance3D.new(); mi.mesh = mesh; holder.add_child(mi)
		var bb := mesh.get_aabb()
		var info := ""
		if items:
			var it: Dictionary = B.new()._fiction_items().get(id, {})
			if it.has("build"):
				mi.queue_free()
				mi = MeshInstance3D.new()
				var bn: Node3D = it["build"].call()
				mi.add_child(bn)
				holder.add_child(mi)
			if it.has("grip"): mi.position = -(it["grip"] as Vector3) * float(it.get("scale", 1.0))
			mi.scale = Vector3.ONE * float(it.get("scale", 1.0))
			bb = Transform3D(Basis.from_scale(mi.scale), mi.position) * bb
			for mk in ["muzzle"]:
				if it.has(mk): _cross(holder, (it[mk] as Vector3) * float(it.get("scale", 1.0)), Color.CYAN)
			if it.has("left"): _cross(holder, (it["left"]["pos"] as Vector3) * float(it.get("scale", 1.0)), Color.GREEN)
			_cross(holder, Vector3.ZERO, Color.YELLOW)
		var proc = null if items else _procedural(id)
		if proc != null:
			holder.add_child(proc)
			for m in proc.find_children("*", "MeshInstance3D", true, false):
				var pm := StandardMaterial3D.new(); pm.albedo_color = Color(1, 0.1, 0.1, 0.35)
				pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				(m as MeshInstance3D).material_override = pm
				bb = bb.merge(m.global_transform * (m as MeshInstance3D).get_aabb()) if m.is_inside_tree() else bb
		var ext := maxf(bb.size.x, maxf(bb.size.y, bb.size.z)) * 1.15 + 0.05
		var c := bb.get_center()
		_grid(holder, c, ext)
		var imgs := []
		for v in [[Vector3.RIGHT, Vector3.UP], [Vector3.UP, Vector3.FORWARD], [Vector3.BACK, Vector3.UP]]:
			var vp := SubViewport.new(); vp.size = Vector2i(420, 420); vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			vp.own_world_3d = false; add_child(vp)
			var cam := Camera3D.new(); cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = ext
			vp.add_child(cam)
			cam.look_at_from_position(c + v[0] * 5.0, c, v[1])
			cam.current = true
			imgs.append(vp)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var full := Image.create(1260, 420, false, Image.FORMAT_RGB8)
		for i in 3:
			var im: Image = imgs[i].get_texture().get_image(); im.convert(Image.FORMAT_RGB8)
			full.blit_rect(im, Rect2i(0, 0, 420, 420), Vector2i(i * 420, 0))
			imgs[i].queue_free()
		full.save_png(out + "/" + id + ".png")
		print("VIEW ", id, " aabb=", bb, " ext=", ext)
		holder.queue_free()
		await get_tree().process_frame
	get_tree().quit()

func _procedural(id: String):
	var it: Dictionary = B.new()._fiction_items().get(id, {})
	if it.has("build") and it["build"] is Callable and (it["build"] as Callable).is_valid() and not it.has("src"):
		return it["build"].call()
	return null

func _cross(p: Node3D, at: Vector3, col: Color):
	for ax in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		var m := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3.ONE * 0.006 + ax * 0.05; m.mesh = bm
		var mat := StandardMaterial3D.new(); mat.albedo_color = col; mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.no_depth_test = true
		m.material_override = mat; m.position = at; p.add_child(m)

func _grid(p: Node3D, c: Vector3, ext: float):
	# 5 cm lines through the planes x=0 (side), y=0 (top), z=0 (back), drawn behind everything
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.vertex_color_use_as_albedo = true
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	var n := int(ceil(ext / 0.05)) + 2
	for i in range(-n, n + 1):
		var t := i * 0.05
		var col := Color(0.5, 0.5, 0.55) if i % 2 else Color(0.85, 0.85, 0.9)
		if i == 0: col = Color(1, 0.6, 0.2)
		im.surface_set_color(col)
		for pl in 3:
			var a: Vector3; var b: Vector3; var a2: Vector3; var b2: Vector3
			var e := n * 0.05
			match pl:
				0: a = Vector3(-1, t, -e); b = Vector3(-1, t, e); a2 = Vector3(-1, -e, t); b2 = Vector3(-1, e, t)
				1: a = Vector3(t, -1, -e); b = Vector3(t, -1, e); a2 = Vector3(-e, -1, t); b2 = Vector3(e, -1, t)
				2: a = Vector3(t, -e, -1); b = Vector3(t, e, -1); a2 = Vector3(-e, t, -1); b2 = Vector3(e, t, -1)
			im.surface_add_vertex(a); im.surface_add_vertex(b); im.surface_add_vertex(a2); im.surface_add_vertex(b2)
	im.surface_end()
	var gi := MeshInstance3D.new(); gi.mesh = im; p.add_child(gi)
