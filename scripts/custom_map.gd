## Builds a playable map from a map-editor save (user://maps/<id>/map.json).
##
## map.json:
## {
##   "name": "My Map", "version": 1,
##   "spawn_mode": "placed" | "random",     random = anywhere on the navmesh
##   "kill_height": -40,
##   "models": [{"file": "models/level.glb", "pos": [x,y,z], "rot": [x,y,z] (deg), "scale": 1.0, "collision": true}],
##   "spawns": [[x,y,z,yaw_deg], ...], "patrol": [[x,y,z], ...],
##   "props": [{"type": "crate|barrel|explosive_barrel", "pos": [x,y,z], "rot": [x,y,z]}],
##   "env": {"sky_top": "#rrggbb", "sky_horizon": "#..", "ground": "#..", "sun_pitch": -50, "sun_yaw": 30,
##           "sun_energy": 1.0, "sun_color": "#..", "ambient": 0.6, "fog": 0.0, "fog_color": "#..", "shadows": true},
##   "spectator": [x,y,z,pitch_deg,yaw_deg]
## }
## Model files can be .glb / .gltf / .fbx (loaded at runtime) or res:// scenes.
extends RefCounted

const PROP_TYPES := ["crate", "barrel", "explosive_barrel"]

static func default_data(map_name: String) -> Dictionary:
	return {
		"name": map_name, "version": 1, "spawn_mode": "placed", "kill_height": -40.0,
		"models": [], "spawns": [], "patrol": [], "props": [],
		"env": {"sky_top": "#3b6fb0", "sky_horizon": "#a9c3db", "ground": "#4a4136", "sun_pitch": -50.0, "sun_yaw": 30.0,
			"sun_energy": 1.0, "sun_color": "#fff2d9", "ambient": 0.6, "fog": 0.0, "fog_color": "#a9c3db", "shadows": true},
		"spectator": [0.0, 25.0, 35.0, -35.0, 0.0],
	}

static func load_data(json_path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	var d := default_data(json_path.get_base_dir().get_file())
	if parsed is Dictionary:
		for k in parsed:
			d[k] = parsed[k]
		var env: Dictionary = default_data("")["env"]
		for k in parsed.get("env", {}):
			env[k] = parsed["env"][k]
		d["env"] = env
	return d

static func v3(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a is Array and a.size() >= 3 else Vector3.ZERO

static func arr(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]

## Loads a model file at runtime. Returns null on failure.
static func load_model(path: String) -> Node3D:
	if path.begins_with("res://"):
		var ps := load(path) as PackedScene
		return ps.instantiate() as Node3D if ps else null
	var ext := path.get_extension().to_lower()
	var doc: GLTFDocument
	if ext == "glb" or ext == "gltf":
		doc = GLTFDocument.new()
	elif ext == "fbx":
		doc = FBXDocument.new()
	else:
		push_warning("Unsupported model format: " + path)
		return null
	var state: GLTFState = FBXState.new() if ext == "fbx" else GLTFState.new()
	var err := doc.append_from_file(path, state, 0, path.get_base_dir())
	if err != OK:
		push_warning("Could not load model %s (error %d)" % [path, err])
		return null
	return doc.generate_scene(state) as Node3D

static func build(json_path: String, for_editor: bool = false) -> Node3D:
	var d := load_data(json_path)
	var base := json_path.get_base_dir()
	var root := Node3D.new()
	root.name = "CustomMap"
	root.set_meta("spawn_mode", d.get("spawn_mode", "placed"))
	root.set_meta("kill_height", float(d.get("kill_height", -40.0)))
	root.set_meta("map_name", d.get("name", "Custom Map"))
	apply_env(root, d["env"])

	var region := NavigationRegion3D.new()
	region.name = "NavigationRegion3D"
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 40.0
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	region.navigation_mesh = nm
	root.add_child(region)
	var geo := Node3D.new()
	geo.name = "Geometry"
	region.add_child(geo)
	var i := 0
	for m in d.get("models", []):
		var file: String = m.get("file", "")
		var full := file if file.begins_with("res://") or file.begins_with("user://") or file.is_absolute_path() else base.path_join(file)
		var node := load_model(full)
		if node == null:
			continue
		node.name = "Model%d" % i
		node.set_meta("model_index", i)
		node.position = v3(m.get("pos", [0, 0, 0]))
		node.rotation_degrees = v3(m.get("rot", [0, 0, 0]))
		node.scale = Vector3.ONE * float(m.get("scale", 1.0))
		geo.add_child(node)
		if m.get("collision", true):
			add_collision(node)
		i += 1

	var spawns := Node3D.new()
	spawns.name = "SpawnPoints"
	root.add_child(spawns)
	for s in d.get("spawns", []):
		var mk := Marker3D.new()
		mk.position = v3(s)
		mk.rotation_degrees.y = float(s[3]) if s.size() > 3 else 0.0
		spawns.add_child(mk)
		mk.add_to_group("spawn_point")
	var patrol := Node3D.new()
	patrol.name = "PatrolPoints"
	root.add_child(patrol)
	for s in d.get("patrol", []):
		var mk := Marker3D.new()
		mk.position = v3(s)
		patrol.add_child(mk)
		mk.add_to_group("patrol_point")
	var props := Node3D.new()
	props.name = "PropMarkers"
	root.add_child(props)
	for p in d.get("props", []):
		var mk := Marker3D.new()
		mk.position = v3(p.get("pos", [0, 0, 0]))
		mk.rotation_degrees = v3(p.get("rot", [0, 0, 0]))
		mk.set_meta("prop", p.get("type", "crate"))
		props.add_child(mk)
		mk.add_to_group("physics_prop")
	var sp: Array = d.get("spectator", [])
	if sp.size() >= 5:
		var cam := Camera3D.new()
		cam.name = "SpectatorCamera"
		cam.position = v3(sp)
		cam.rotation_degrees = Vector3(float(sp[3]), float(sp[4]), 0)
		root.add_child(cam)
	return root

## Trimesh collision for every mesh under node (static world geometry, layer 1).
static func add_collision(node: Node) -> void:
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = m.mesh.create_trimesh_shape()
		body.add_child(cs)
		m.add_child(body)

static func apply_env(root: Node3D, env_d: Dictionary) -> void:
	var we := root.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we == null:
		we = WorldEnvironment.new()
		we.name = "WorldEnvironment"
		root.add_child(we)
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(env_d.get("sky_top", "#3b6fb0"))
	sky_mat.sky_horizon_color = Color(env_d.get("sky_horizon", "#a9c3db"))
	sky_mat.ground_bottom_color = Color(env_d.get("ground", "#4a4136"))
	sky_mat.ground_horizon_color = Color(env_d.get("sky_horizon", "#a9c3db"))
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = float(env_d.get("ambient", 0.6))
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var fog := float(env_d.get("fog", 0.0))
	env.fog_enabled = fog > 0.0
	env.fog_density = fog
	env.fog_light_color = Color(env_d.get("fog_color", "#a9c3db"))
	we.environment = env
	var sun := root.get_node_or_null("Sun") as DirectionalLight3D
	if sun == null:
		sun = DirectionalLight3D.new()
		sun.name = "Sun"
		root.add_child(sun)
	sun.rotation_degrees = Vector3(float(env_d.get("sun_pitch", -50.0)), float(env_d.get("sun_yaw", 30.0)), 0)
	sun.light_energy = float(env_d.get("sun_energy", 1.0))
	sun.light_color = Color(env_d.get("sun_color", "#fff2d9"))
	sun.shadow_enabled = bool(env_d.get("shadows", true))
