## Dev check: load every converted map, build its collision, bake its navmesh, report.
## godot --headless --path . --script tools/check_maps.gd
extends SceneTree

const MAPS := ["beaver_creek", "snark_pit", "ratrace", "dust2", "ice_fields"]

var _done := false


func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var found: Array = DirAccess.get_files_at("res://scenes/maps")
	found.sort()
	print("scenes/maps: ", found)
	var host := Node3D.new()
	get_root().add_child(host)
	for key in MAPS:
		var path := "res://scenes/maps/%s.tscn" % key
		var ps: PackedScene = load(path) as PackedScene
		if ps == null:
			print("FAIL  %-12s cannot load" % key)
			continue
		var m: Node = ps.instantiate()
		host.add_child(m)
		var meshes := 0
		var bodies := 0
		var faces := 0
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			meshes += 1
		for b in m.find_children("*", "StaticBody3D", true, false):
			bodies += 1
			for c in b.get_children():
				if c is CollisionShape3D and (c as CollisionShape3D).shape is ConcavePolygonShape3D:
					faces += (c as CollisionShape3D).shape.get_faces().size() / 3
		var regions := m.find_children("*", "NavigationRegion3D", true, false)
		if regions.is_empty():
			print("FAIL  %-12s no NavigationRegion3D" % key)
			continue
		var region: NavigationRegion3D = regions[0]
		var t := Time.get_ticks_msec()
		region.bake_navigation_mesh(false)
		var bake_ms := Time.get_ticks_msec() - t
		var polys := region.navigation_mesh.get_polygon_count()
		var kill := float(m.get_meta("kill_height", 0.0))
		var mode := String(m.get_meta("spawn_mode", "placed"))
		# prop markers, and whether each one actually stands on something
		var space: PhysicsDirectSpaceState3D = (m as Node3D).get_world_3d().direct_space_state
		var props := 0
		var floating := 0
		for mk in m.find_children("*", "Marker3D", true, false):
			if not (mk as Node).is_in_group("physics_prop"):
				continue
			props += 1
			var q := PhysicsRayQueryParameters3D.create(mk.global_position + Vector3(0, 0.3, 0), mk.global_position - Vector3(0, 1.5, 0), 1)
			if space.intersect_ray(q).is_empty():
				floating += 1
		# spawn placement: same rule world.gd uses for random maps, then check the player capsule
		# actually fits at that spot (that is the "spawned inside the floor" symptom)
		var bad_spawns := 0
		var tested := 0
		var navmesh: NavigationMesh = region.navigation_mesh
		var verts := navmesh.get_vertices()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.4
		cap.height = 1.8
		var shape_q := PhysicsShapeQueryParameters3D.new()
		shape_q.shape = cap
		shape_q.collision_mask = 1
		for i in 40:
			if navmesh.get_polygon_count() == 0:
				break
			var poly := navmesh.get_polygon(randi() % navmesh.get_polygon_count())
			var p := Vector3.ZERO
			for vi in poly:
				p += verts[vi]
			p /= float(poly.size())
			var down := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.35, 0), p - Vector3(0, 0.6, 0), 1)
			var hit := space.intersect_ray(down)
			if hit.is_empty():
				continue
			var spot: Vector3 = hit["position"] + Vector3(0, 0.1, 0)
			var head := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 0.3, 0), spot + Vector3(0, 2.2, 0), 1)
			if not space.intersect_ray(head).is_empty():
				continue
			shape_q.transform = Transform3D(Basis(), spot + Vector3(0, 0.92, 0))
			if not space.intersect_shape(shape_q, 1).is_empty():
				bad_spawns += 1  # world.gd now skips these; this counts how many it has to skip
			else:
				tested += 1
		# navmesh connectivity: bots pick random patrol points, so islands they cannot reach make
		# them walk straight at the target and fall off the map
		var island := PackedInt32Array()
		island.resize(polys)
		for i in polys:
			island[i] = i
		var by_vert := {}
		for i in polys:
			for vi in navmesh.get_polygon(i):
				if by_vert.has(vi):
					var a: int = by_vert[vi]
					var b: int = i
					while island[a] != a:
						a = island[a]
					while island[b] != b:
						b = island[b]
					if a != b:
						island[b] = a
				else:
					by_vert[vi] = i
		var sizes := {}
		for i in polys:
			var r: int = i
			while island[r] != r:
				r = island[r]
			sizes[r] = int(sizes.get(r, 0)) + 1
		var biggest := 0
		for k in sizes:
			biggest = maxi(biggest, int(sizes[k]))
		var share := 100.0 * float(biggest) / float(maxi(polys, 1))
		var ok := meshes > 0 and bodies > 0 and faces > 0 and polys > 0 and props > 0 and floating == 0 and tested >= 25
		print("%s %-12s meshes=%d bodies=%d tris=%d navpolys=%d islands=%d main=%.0f%% bake=%dms props=%d floating=%d spawns_ok=%d spawns_inside=%d"
			% ["OK  " if ok else "FAIL", key, meshes, bodies, faces, polys, sizes.size(), share, bake_ms, props, floating, tested, bad_spawns])
		host.remove_child(m)
		m.free()
	quit()
	return true
