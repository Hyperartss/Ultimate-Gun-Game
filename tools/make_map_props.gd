## Writes gravity-gun props (crates, barrels, explosive barrels) into the converted map scenes.
## Samples the baked navmesh so every marker stands on solid, reachable ground, keeps them a few
## metres apart, and rewrites the scene's trailing "PhysicsProps" block.
## godot --headless --path . --script tools/make_map_props.gd
extends SceneTree

const MAPS := ["beaver_creek", "snark_pit", "ratrace", "dust2", "ice_fields"]
const SPACING := 10.0
const BLOCK := "[node name=\"PhysicsProps\""

var _done := false


func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var host := Node3D.new()
	get_root().add_child(host)
	for key in MAPS:
		var path := "res://scenes/maps/%s.tscn" % key
		_make(key, path, host)
	quit()
	return true


func _make(key: String, path: String, host: Node3D) -> void:
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		print("FAIL %-12s cannot load" % key)
		return
	var m: Node = ps.instantiate()
	host.add_child(m)
	var regions := m.find_children("*", "NavigationRegion3D", true, false)
	if regions.is_empty():
		print("FAIL %-12s no nav region" % key)
		return
	var region: NavigationRegion3D = regions[0]
	region.bake_navigation_mesh(false)
	# sample the baked mesh itself: the navigation server map is not synced yet inside a
	# --script run, and the polygons are the same walkable surface anyway
	var navmesh: NavigationMesh = region.navigation_mesh
	var verts := navmesh.get_vertices()
	var poly_count := navmesh.get_polygon_count()

	var space := get_root().world_3d.direct_space_state
	var picks: Array = []
	var tries := 0
	var area := 0.0
	var aabb := _bounds(m)
	area = aabb.size.x * aabb.size.z
	# one prop per ~1200 m^2, clamped so even the small maps have something to throw
	var want := clampi(int(round(area / 1200.0)), 7, 16)
	while picks.size() < want and tries < 400 and poly_count > 0:
		tries += 1
		var poly := navmesh.get_polygon(randi() % poly_count)
		var p := Vector3.ZERO
		for vi in poly:
			p += verts[vi]
		p /= float(poly.size())
		var down := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.0, 0), p - Vector3(0, 3.0, 0), 1)
		var hit := space.intersect_ray(down)
		if hit.is_empty():
			continue
		var pos: Vector3 = hit["position"]
		var clear := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.4, 0), pos + Vector3(0, 2.0, 0), 1)
		if not space.intersect_ray(clear).is_empty():
			continue
		var too_close := false
		for q in picks:
			if (q as Vector3).distance_to(pos) < SPACING:
				too_close = true
				break
		if too_close:
			continue
		picks.append(pos + Vector3(0, 0.6, 0))

	var txt := FileAccess.get_file_as_string(path)
	var cut := txt.find(BLOCK)
	if cut >= 0:
		txt = txt.substr(0, cut)
	if not txt.ends_with("\n"):
		txt += "\n"
	txt += "\n[node name=\"PhysicsProps\" type=\"Node3D\" parent=\".\"]\n"
	for i in picks.size():
		var p: Vector3 = picks[i]
		var kind := "crate"
		if i % 5 == 3:
			kind = "barrel"
		elif i % 5 == 4:
			kind = "explosive_barrel"
		txt += "\n[node name=\"Prop%02d\" type=\"Marker3D\" parent=\"PhysicsProps\" groups=[\"physics_prop\"]]\n" % i
		txt += "transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %.2f, %.2f, %.2f)\n" % [p.x, p.y, p.z]
		txt += "metadata/prop = \"%s\"\n" % kind
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("FAIL %-12s cannot write %s" % [key, path])
		return
	f.store_string(txt)
	f.close()
	print("OK   %-12s %d props (area %.0f m2)" % [key, picks.size(), area])
	host.remove_child(m)
	m.free()


func _bounds(m: Node) -> AABB:
	var box := AABB()
	var first := true
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := mi as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var b: AABB = mesh_instance.global_transform * mesh_instance.get_aabb()
		if first:
			box = b
			first = false
		else:
			box = box.merge(b)
	return box
