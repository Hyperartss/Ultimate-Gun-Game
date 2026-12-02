## Match controller (res://scenes/world.tscn): loads the map, runs networking, spawns players
## and owns the gun game rules on the host (damage, kills, levels, respawns, win).
##
## Maps are either scenes (res://scenes/maps/*.tscn) or maps made in the in-game map editor
## (user://maps/<id>/map.json). Scene maps need:
##  * Marker3D nodes in group "spawn_point" (player spawns), or meta "spawn_mode" = "random"
##    on the map root to spawn anywhere on the navmesh
##  * optional Marker3D nodes in group "patrol_point" (bot wander targets)
##  * optional Marker3D nodes in group "physics_prop" with meta "prop" (crate|barrel|explosive_barrel)
##  * a NavigationRegion3D with geometry under it for bots (baked at load if empty)
##  * their own WorldEnvironment / lights
extends Node3D

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const CustomMap := preload("res://scripts/custom_map.gd")
const MapTransfer := preload("res://scripts/map_transfer.gd")
const MapLighting := preload("res://scripts/lighting.gd")

const RESPAWN_TIME := 3.0
const REGEN_DELAY := 4.0
const MATCH_END_TIME := 8.0
const MAX_PLAYERS := 16

@onready var map_slot: Node3D = $MapSlot
@onready var entities: Node3D = $Entities
@onready var fx_root: Node3D = $FX
@onready var props: Node3D = $Props
@onready var projectiles: Node3D = $Projectiles
@onready var hud: CanvasLayer = $HUD
@onready var spec_cam: Camera3D = $SpectatorCamera

var map: Node = null
var map_path_loaded := ""
var spawns: Array = []
var patrol: Array = []
var random_spawns := false
var kill_height := -40.0
var nav_region: NavigationRegion3D
var local_player: Node = null
## Host only: peers that have loaded the map and received the initial state.
var joined_peers: Array[int] = []
var match_over := false
var leaving := false
var _regen_t := 0.0
var _clock := 0.0
var _test_t := 0.0
var _transfer := MapTransfer.new()
var _in_explosion := false
## Seconds since this match (re)started, for the difficulty ramp.
var match_time := 0.0
## Difficulty ramp 0..1: how far into the match we are (6 minutes, or the leader's ladder
## progress, whichever is further). Bots read it to sharpen their aim and reactions.
var heat := 0.0
const RAMP_SECONDS := 360.0

func clock() -> float:
	return _clock

var gore: Gore

func _ready() -> void:
	spec_cam.current = true
	gore = Gore.new()
	gore.name = "Gore"
	add_child(gore)
	hud.world = self
	props.world = self
	projectiles.world = self

	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	match Game.mode:
		"host":
			var peer := ENetMultiplayerPeer.new()
			var err := peer.create_server(Game.port, MAX_PLAYERS)
			if err != OK:
				_abort("Could not host on port %d (error %d)" % [Game.port, err])
				return
			multiplayer.multiplayer_peer = peer
			print("[net] hosting on port %d" % Game.port)
			if not load_map(Game.map_path):
				return
			_server_start()
		"join":
			var peer := ENetMultiplayerPeer.new()
			var err := peer.create_client(Game.join_ip, Game.port)
			if err != OK:
				_abort("Could not connect to %s:%d (error %d)" % [Game.join_ip, Game.port, err])
				return
			multiplayer.multiplayer_peer = peer
			hud.center_message("CONNECTING TO %s..." % Game.join_ip, 15.0)
		_:
			multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
			if not load_map(Game.map_path):
				return
			_server_start()

func has_peers() -> bool:
	return multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer) \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
		and multiplayer.get_peers().size() > 0

## Host: run a call_local RPC here and send it to every joined peer.
func _all(method: StringName, args: Array) -> void:
	callv(method, args)
	for id in joined_peers:
		callv("rpc_id", [id, method] + args)

func input_blocked() -> bool:
	return hud.is_paused()

func get_entities() -> Array:
	var out := []
	for c in entities.get_children():
		if not c.is_queued_for_deletion():
			out.append(c)
	return out

func get_entity(n: String) -> Node:
	if n == "":
		return null
	return entities.get_node_or_null(NodePath(n))

# ---------------------------------------------------------------- map loading

## Loads a scene map (.tscn) or an editor map (map.json) into MapSlot.
## Footstep sound per map (Sfx.step surfaces).
const MAP_STEPS := {"dust2": "sand", "beaver_creek": "gravel", "snark_pit": "stone", "test_yard": "concrete"}
var step_surface := "concrete"

func load_map(path: String) -> bool:
	if map:
		return true
	Game.play_music(Game.music_for_map(path))
	for k in MAP_STEPS:
		if path.contains(k):
			step_surface = MAP_STEPS[k]
	if Game.is_custom_map(path):
		if not FileAccess.file_exists(path):
			_abort("Map not found: %s" % path)
			return false
		map = CustomMap.build(path)
	else:
		var ps: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else null
		if ps == null:
			_abort("Map not found: %s" % path)
			return false
		map = ps.instantiate()
	map_path_loaded = path
	map_slot.add_child(map)
	if not Game.is_custom_map(path):
		# editor maps carry their own lighting settings; scene maps get the game's look
		var root := map as Node3D
		if root:
			MapLighting.apply(root)
	random_spawns = String(map.get_meta("spawn_mode", "placed")) == "random"
	kill_height = float(map.get_meta("kill_height", -40.0))
	spawns.clear()
	patrol.clear()
	for n in get_tree().get_nodes_in_group("spawn_point"):
		spawns.append((n as Node3D).global_position)
	for n in get_tree().get_nodes_in_group("patrol_point"):
		patrol.append((n as Node3D).global_position)
	var cam := map.find_child("SpectatorCamera", true, false) as Camera3D
	if cam:
		spec_cam.global_transform = cam.global_transform
	for r in map.find_children("*", "NavigationRegion3D", true, false):
		nav_region = r
		var region := r as NavigationRegion3D
		if multiplayer.is_server() and region.navigation_mesh and region.navigation_mesh.get_polygon_count() == 0:
			region.bake_navigation_mesh(false)
	if nav_region != null:
		_nav_points = _nav_island_points()
	if spawns.is_empty() and not random_spawns:
		random_spawns = true
	if patrol.is_empty():
		patrol = spawns.duplicate()
	var markers := get_tree().get_nodes_in_group("physics_prop")
	markers.sort_custom(func(a, b): return String(a.get_path()) < String(b.get_path()))
	props.spawn_from_markers(markers)
	props.remember_homes()
	# Barrels and crates are spawned here rather than authored in the map, so they need the same
	# flat, specular-free shading the map itself got.
	MapLighting.flatten(props)
	if multiplayer.is_server():
		_place_medkits()
	return true

# ---------------------------------------------------------------- medkits
## Half-Life medkits scattered over the map. The server picks the spots and owns pickups;
## clients just show them. Walk over one when hurt: +MEDKIT_HEAL, back after MEDKIT_RESPAWN s.
const MEDKIT_HEAL := 50.0
const MEDKIT_RESPAWN := 20.0
var medkit_pos: Array = []
var medkit_up: Array = []
var _medkit_t: Array = []
var _medkit_nodes: Array = []

func _place_medkits() -> void:
	var cand: Array = patrol.duplicate()
	cand.append_array(spawns)
	for p in _nav_points:
		cand.append(p)
	cand.shuffle()
	var want := clampi(cand.size() / 4, 3, 10)
	var spots: Array = []
	for c in cand:
		if spots.size() >= want:
			break
		var ok := true
		for s2 in spots:
			if (s2 as Vector3).distance_to(c) < 9.0:
				ok = false
				break
		if not ok:
			continue
		# sit on the floor under the point
		var q := PhysicsRayQueryParameters3D.create(c + Vector3(0, 1.0, 0), c + Vector3(0, -3.0, 0), 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			continue
		spots.append(hit["position"])
	_set_medkits(spots, [])
	print("[medkits] %d placed" % spots.size())

func _set_medkits(spots: Array, taken: Array) -> void:
	for n in _medkit_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_medkit_nodes.clear()
	medkit_pos = spots
	medkit_up.clear()
	_medkit_t.clear()
	var mesh: Mesh = load("res://weapons/models/src/medkit.res") if ResourceLoader.exists("res://weapons/models/src/medkit.res") else null
	for i in spots.size():
		medkit_up.append(not taken.has(i))
		_medkit_t.append(0.0)
		var root := Node3D.new()
		root.name = "Medkit%d" % i
		var mi := MeshInstance3D.new()
		if mesh:
			mi.mesh = mesh
		else:
			var bm := BoxMesh.new()
			bm.size = Vector3(0.42, 0.13, 0.5)
			mi.mesh = bm
		mi.position.y = 0.07
		root.add_child(mi)
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.85, 0.7)
		glow.light_energy = 0.4
		glow.omni_range = 1.6
		glow.position.y = 0.5
		root.add_child(glow)
		fx_root.add_child(root)
		root.global_position = spots[i]
		root.rotation.y = float(i) * 1.7
		root.visible = medkit_up[i]
		_medkit_nodes.append(root)
	if mesh == null:
		push_warning("medkit.res missing: run tools/build_assets.gd")

func _process_medkits_visual(delta: float) -> void:
	for i in _medkit_nodes.size():
		var n: Node3D = _medkit_nodes[i]
		if is_instance_valid(n) and n.visible:
			n.rotation.y += delta * 0.8

func _server_medkits(delta: float) -> void:
	for i in medkit_pos.size():
		if not medkit_up[i]:
			_medkit_t[i] -= delta
			if _medkit_t[i] <= 0.0:
				_all(&"cl_medkit", [i, true, ""])
			continue
		for e in get_entities():
			if e.alive and e.health < MAX_HP - 0.5 and (e.global_position - (medkit_pos[i] as Vector3)).length() < 1.3:
				_medkit_t[i] = MEDKIT_RESPAWN
				_all(&"cl_health", [String(e.name), minf(MAX_HP, e.health + MEDKIT_HEAL), false])
				_all(&"cl_medkit", [i, false, String(e.name)])
				if Game.autotest != "":
					print("[medkit] %s healed" % e.name)
				break

const MAX_HP := 100.0

## Closest medkit that's on the floor right now (server), or Vector3.INF.
func nearest_medkit(from: Vector3, max_d: float) -> Vector3:
	var best := Vector3.INF
	var bd := max_d
	for i in medkit_pos.size():
		if medkit_up[i]:
			var d := from.distance_to(medkit_pos[i])
			if d < bd:
				bd = d
				best = medkit_pos[i]
	return best

@rpc("authority", "call_local", "reliable")
func cl_medkit(i: int, up: bool, ename: String) -> void:
	if i < 0 or i >= _medkit_nodes.size():
		return
	medkit_up[i] = up
	var n: Node3D = _medkit_nodes[i]
	n.visible = up
	if up:
		Sfx.play(self, "object_drop", n.global_position, 1.2, false, -12.0)
	else:
		var me := local_player != null and String(local_player.name) == ename
		Sfx.play(self, "pickup", n.global_position, 1.0, me, -4.0)
		if me and hud and hud.has_method("pickup_flash"):
			hud.pickup_flash()

@rpc("authority", "call_remote", "reliable")
func cl_medkits(spots: Array, taken: Array) -> void:
	_set_medkits(spots, taken)

## Polygon centres of the largest connected piece of the baked navmesh. Imported maps bake into
## many disconnected fragments (ratrace: 77% of its polygons are islands), and a bot handed a
## patrol point on a fragment it cannot path to walks straight at it and falls off the map.
func _nav_island_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	if nav_region == null or nav_region.navigation_mesh == null:
		return out
	var nm := nav_region.navigation_mesh
	var n := nm.get_polygon_count()
	if n == 0:
		return out
	var verts := nm.get_vertices()
	var parent := PackedInt32Array()
	parent.resize(n)
	for i in n:
		parent[i] = i
	var owner_poly := {}
	for i in n:
		for vi in nm.get_polygon(i):
			if owner_poly.has(vi):
				var a: int = i
				var b: int = int(owner_poly[vi])
				while parent[a] != a:
					a = parent[a]
				while parent[b] != b:
					b = parent[b]
				if a != b:
					parent[b] = a
			else:
				owner_poly[vi] = i
	var sizes := {}
	for i in n:
		var r: int = i
		while parent[r] != r:
			r = parent[r]
		sizes[r] = int(sizes.get(r, 0)) + 1
	var best := -1
	var best_size := 0
	for k in sizes:
		if int(sizes[k]) > best_size:
			best_size = int(sizes[k])
			best = k
	for i in n:
		var r: int = i
		while parent[r] != r:
			r = parent[r]
		if r != best:
			continue
		var poly := nm.get_polygon(i)
		var p := Vector3.ZERO
		for vi in poly:
			p += verts[vi]
		out.append(p / float(poly.size()))
	return out

var _nav_points := PackedVector3Array()

func _random_nav_point() -> Vector3:
	if not _nav_points.is_empty():
		return _nav_points[randi() % _nav_points.size()]
	if nav_region == null:
		return Vector3(0, 1, 0)
	var m := nav_region.get_navigation_map()
	if NavigationServer3D.map_get_iteration_id(m) == 0:
		NavigationServer3D.map_force_update(m)
	return NavigationServer3D.map_get_random_point(m, 1, true)

func pick_spawn(for_e: Node) -> Vector3:
	var candidates: Array = []
	if random_spawns:
		# Anything with solid ground under it is usable; spots that also have head room are
		# preferred. Without the loose list, an imported map where every sample sits under a
		# ceiling (or its navmesh sits under the floor) ran out of candidates and dropped back to
		# the origin - which is inside a wall on most of them.
		var loose: Array = []
		var space := get_world_3d().direct_space_state
		for i in 40:
			var p := _random_nav_point()
			# The baked navmesh can sit a little under the real floor on imported geometry (it is
			# voxelised), so drop onto whatever is actually below instead of trusting the polygon
			# height - otherwise the player spawns half inside the ground.
			# Look only just around the nav point: a long ray would happily land on a roof or a
			# crate top above it, which is not walkable.
			var down := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.35, 0), p - Vector3(0, 0.6, 0), 1)
			var hit := space.intersect_ray(down)
			if hit.is_empty():
				continue  # nothing solid here at all
			var spot: Vector3 = hit["position"] + Vector3(0, 0.1, 0)
			# A navmesh polygon can sit where the player capsule does not fit (under a stair, in a
			# wall corner, inside a prop). Skip those instead of spawning half inside geometry.
			if not _spawn_fits(spot):
				continue
			loose.append(spot)
			var head := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 0.3, 0), spot + Vector3(0, 2.2, 0), 1)
			if space.intersect_ray(head).is_empty():
				candidates.append(spot)
		if candidates.is_empty():
			candidates = loose
	else:
		candidates = spawns
	if candidates.is_empty():
		return spawns[0] if not spawns.is_empty() else Vector3(0, 1, 0)
	var best: Vector3 = candidates[0]
	var best_score := -1.0
	for s in candidates:
		var md := 60.0
		for e in get_entities():
			if e != for_e and e.alive:
				md = minf(md, e.global_position.distance_to(s))
		md += randf() * 8.0
		if md > best_score:
			best_score = md
			best = s
	return best

## True when the player capsule can stand at spot (origin at the feet) without overlapping
## static geometry.
func _spawn_fits(spot: Vector3) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	q.shape = cap
	q.collision_mask = 1
	q.transform = Transform3D(Basis(), spot + Vector3(0, 0.92, 0))
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func random_patrol_point() -> Vector3:
	if random_spawns or patrol.is_empty():
		return _random_nav_point()
	return patrol[randi() % patrol.size()]

# Dev aid: GG_STRIP=<action> with --autosolo plays that first-person action once after 1.5 s
# and saves 12 frames across it to GG_STRIP_DIR (default /tmp/strip).
var _strip_i := -1
var _strip_next := 0.0
var _strip_len := 0.5
func _strip_capture() -> void:
	var p := local_player
	if p == null or p.viewmodel == null:
		return
	if _strip_i < 0 and _test_t > 1.5:
		var act := StringName(OS.get_environment("GG_STRIP"))
		if act == &"fire":
			p.try_fire()
		elif act == &"aim" or act == &"aimfire" or act == &"aimcycle":
			# hold aim (and fire) like a player would
			Input.action_press("aim")
			if act == &"aimfire":
				Input.action_press("fire")
		else:
			p.viewmodel.play_action(act)
		_strip_len = 1.0 if act in [&"aim", &"aimfire"] else maxf(0.2, p.viewmodel.action_length(act))
		if act == &"aimcycle":
			# aim in, hold, let go: GG_STRIP_N frames over 2.4 s, aim released at 1.2 s
			_strip_len = 2.4
			get_tree().create_timer(1.2).timeout.connect(func() -> void: Input.action_release("aim"))
		_strip_i = 0
		_strip_next = _test_t
	var nframes := int(OS.get_environment("GG_STRIP_N")) if OS.has_environment("GG_STRIP_N") else 12
	if _strip_i >= 0 and _strip_i < nframes and _test_t >= _strip_next:
		var dir := OS.get_environment("GG_STRIP_DIR") if OS.has_environment("GG_STRIP_DIR") else "/tmp/strip"
		DirAccess.make_dir_recursive_absolute(dir)
		get_viewport().get_texture().get_image().save_png("%s/%02d.png" % [dir, _strip_i])
		_strip_i += 1
		_strip_next += _strip_len / float(nframes - 1)

# ---------------------------------------------------------------- per frame

func _physics_process(delta: float) -> void:
	_clock += delta
	if not match_over:
		match_time += delta
	var lead := 0
	for e in get_entities():
		lead = maxi(lead, e.level)
	heat = 0.0 if not Game.difficulty_ramp else clampf(maxf(match_time / RAMP_SECONDS, float(lead) / maxf(1.0, Weapons.count() - 1)), 0.0, 1.0)
	if Game.autotest != "" and Game.autotest_time > 0.0:
		_test_t += delta
		if OS.has_environment("GG_STRIP"):
			_strip_capture()
		if _test_t > Game.autotest_time:
			_print_test_summary()
			get_tree().quit()
	_process_medkits_visual(delta)
	_tick_pregame(delta)
	if not multiplayer.is_server():
		return
	_server_chat(delta)
	_server_medkits(delta)
	_regen_t -= delta
	if _regen_t <= 0.0:
		_regen_t = 0.25
		for e in get_entities():
			if e.alive and e.health < 100.0 and _clock - e.last_hurt > REGEN_DELAY:
				_all(&"cl_health", [String(e.name), minf(100.0, e.health + 12.0), false])
			if e.alive and e.global_position.y < kill_height:
				server_damage(String(e.name), 999.0, "", false, false, "Fell")

func _print_test_summary() -> void:
	if OS.has_environment("GG_SHOT"):
		get_viewport().get_texture().get_image().save_png(OS.get_environment("GG_SHOT"))
	print("[test] summary (%s, id %d): props=%d nav_points=%d sfx=%d" % [Game.autotest, multiplayer.get_unique_id(), props.props.size(), _nav_points.size(), Sfx.plays])
	for e in get_entities():
		print("  %s (%s) lvl=%d k=%d d=%d alive=%s char=%s pos=%s" % [e.display_name, e.name, e.level, e.kills, e.deaths, e.alive, e.character.get_file(), e.global_position.snapped(Vector3(0.1, 0.1, 0.1))])

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		hud.toggle_pause()
		return
	if event is InputEventMouseButton and event.pressed and not hud.is_paused() and pg_left <= 0.0 \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ---------------------------------------------------------------- connection

func _server_start() -> void:
	var p1 := {"name": "P1", "peer": 1, "bot": false, "dname": Game.player_name,
		"char": Game.my_character(), "title": Game.player_title, "plate": Game.plate_color}
	if Game.test_start_level >= 0:
		p1["level"] = Game.test_start_level
	if Game.test_weapon_level >= 0:
		p1["level"] = Game.test_weapon_level
	if _use_pregame():
		# nobody spawns until the pre-game screen closes: the round starts with its rules
		_pending = [p1]
		_open_pregame()
		return
	_spawn_human(p1)
	_spawn_bots([])

func _spawn_human(d: Dictionary) -> void:
	d = d.duplicate()
	d["char"] = Game.resolve_character(String(d.get("char", "random")))   # size bans apply here
	d["pos"] = pick_spawn(null)
	_server_spawn(d)

func _names_taken() -> Array:
	return get_entities().map(func(e): return String(e.display_name))

## The bots for a round; `quirks` are spread across them. With none they all play normal.
func _spawn_bots(quirks: Array) -> void:
	var nbots := Game.bot_count
	if Game.test_weapon_level >= 0:
		nbots = mini(nbots, 3)
	Game.ensure_bot_roster(nbots)
	var order: Array = range(nbots)
	order.shuffle()
	var qmap := {}
	for j in order.size():
		# voted quirks are spread across the bots; nothing voted: normal bots
		qmap[order[j]] = quirks[j % quirks.size()] if not quirks.is_empty() else ""
	for i in nbots:
		var b: Dictionary = Game.bots[i]
		var skill: int = b.get("skill", -1)
		var dname := String(b.get("name", "Bot%d" % (i + 1)))
		if dname.to_lower() == Game.cheater_name.to_lower() or dname.to_lower() == "havoc":
			# the cheater's name belongs to the cheater: with him off, nobody called that plays
			dname = "Spike" if not _names_taken().has("Spike") else "Bot%d" % (i + 1)
		_server_spawn({"name": "B%d" % (i + 1), "peer": 1, "bot": true, "dname": dname,
			"char": Game.resolve_character(String(b.get("character", "random"))),
			"skill": Game.bot_skill if skill < 0 else skill, "pos": pick_spawn(null),
			"level": maxi(0, Game.test_start_level), "quirk": qmap.get(i, "")})
	# the cheater: one extra bot on the old snap-aim AI, always a pro, wearing a title
	if Game.cheater_on and nbots > 0 and Game.test_weapon_level < 0:
		_server_spawn({"name": "B%d" % (nbots + 1), "peer": 1, "bot": true, "dname": Game.cheater_name,
			"char": Game.resolve_character("random"), "skill": 2, "pos": pick_spawn(null),
			"level": maxi(0, Game.test_start_level), "classic": true, "title": Game.cheater_title, "plate": 4})
	for e in get_entities():
		if e.is_bot and e.bot_quirk != "":
			e.set_quirk(e.bot_quirk)
	# chat tempers: about one bot in four rages, one in five is a good sport, the rest are neutral
	var talkers := get_entities().filter(func(x): return x.is_bot and not x.bot_classic)
	talkers.shuffle()
	var n_rage := ceili(talkers.size() / 4.0)
	var n_nice := floori(talkers.size() / 5.0)
	for j in talkers.size():
		var tb: Node = talkers[j]
		tb.bot_temper = "rager" if j < n_rage else ("nice" if j < n_rage + n_nice else "neutral")
		if tb.bot_quirk == "friendly":
			tb.bot_temper = "nice"

func _on_connected() -> void:
	print("[net] connected as %d" % multiplayer.get_unique_id())
	hud.center_message("LOADING MAP...", 30.0)
	srv_hello.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func srv_hello() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var info := _transfer.map_info(map_path_loaded)
	cl_map_info.rpc_id(id, info)

## Client: is the host's map available locally? If not, ask for it.
@rpc("authority", "call_remote", "reliable")
func cl_map_info(info: Dictionary) -> void:
	var local := _transfer.find_local(info)
	if local != "":
		_finish_join(local)
	else:
		hud.center_message("DOWNLOADING MAP \"%s\"..." % info.get("name", "?"), 120.0)
		srv_request_map.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func srv_request_map() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var chunks := _transfer.pack_chunks(map_path_loaded)
	for i in chunks.size():
		cl_map_chunk.rpc_id(id, i, chunks.size(), chunks[i])

@rpc("authority", "call_remote", "reliable")
func cl_map_chunk(index: int, total: int, data: PackedByteArray) -> void:
	var done := _transfer.receive_chunk(index, total, data)
	hud.center_message("DOWNLOADING MAP... %d%%" % int(100.0 * (index + 1) / total), 120.0)
	if done != "":
		_finish_join(done)

func _finish_join(path: String) -> void:
	if not load_map(path):
		return
	hud.center_message("", 0.0)
	request_join.rpc_id(1, Game.player_name, Game.my_character(), Game.player_title, Game.plate_color)

func _on_connection_failed() -> void:
	_abort("Connection failed (%s:%d)" % [Game.join_ip, Game.port])

func _on_server_disconnected() -> void:
	_abort("Lost connection to host")

func _on_peer_disconnected(id: int) -> void:
	joined_peers.erase(id)
	if leaving or not multiplayer.is_server():
		return
	if pg_left > 0.0:
		var en := "P%d" % id
		_pending = _pending.filter(func(d): return d["name"] != en)
		pg_votes.erase(en)
		pg_ready.erase(en)
		_pg_broadcast()
	var e := get_entity("P%d" % id)
	if e:
		var held: int = props.holder_of(String(e.name))
		if held >= 0:
			props.release(held)
		_all(&"cl_feed", ["%s left" % e.display_name])
		_all(&"cl_despawn", [String(e.name)])

@rpc("any_peer", "call_remote", "reliable")
func request_join(pname: String, character: String, ptitle: String = "", pplate: int = 0) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	for e in get_entities():
		cl_spawn.rpc_id(id, e.to_data())
	var taken: Array = []
	for i in medkit_up.size():
		if not medkit_up[i]:
			taken.append(i)
	cl_medkits.rpc_id(id, medkit_pos, taken)
	if match_over:
		cl_match_over.rpc_id(id, "")
	joined_peers.append(id)
	pname = pname.strip_edges().substr(0, 16)
	if pname == "":
		pname = "Player%d" % (id % 1000)
	var pd := {"name": "P%d" % id, "peer": id, "bot": false, "dname": pname, "char": character,
		"title": ptitle.strip_edges().substr(0, 20), "plate": clampi(pplate, 0, Game.PLATE_COLORS.size() - 1)}
	if pg_left > 0.0:
		_pending.append(pd)
		cl_pregame_open.rpc_id(id, _pg_state())
		_pg_broadcast()
	else:
		_spawn_human(pd)
		cl_rules.rpc_id(id, {"grenade_choice": Game.grenade_choice})
	_all(&"cl_feed", ["%s joined" % pname])
	if Game.party_test != "":
		print("[net] %s joined the match" % pname)

func leave() -> void:
	leaving = true
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var back := Game.return_scene if Game.return_scene != "" else "res://scenes/menu.tscn"
	Game.return_scene = ""
	Game.test_weapon_level = -1
	get_tree().change_scene_to_file(back)

func _abort(msg: String) -> void:
	push_warning(msg)
	Game.last_error = msg
	if Game.autotest != "":
		print("[test] abort: ", msg)
		get_tree().quit(1)
		return
	call_deferred("leave")

# ---------------------------------------------------------------- spawning

func _server_spawn(data: Dictionary) -> void:
	_all(&"cl_spawn", [data])

@rpc("authority", "call_local", "reliable")
func cl_spawn(data: Dictionary) -> void:
	if entities.has_node(NodePath(String(data["name"]))):
		return
	var e: CharacterBody3D = PLAYER_SCENE.instantiate()
	e.world = self
	e.setup(data)
	entities.add_child(e)
	if e.is_local_human():
		local_player = e
		spec_cam.current = false

@rpc("authority", "call_local", "reliable")
func cl_despawn(ename: String) -> void:
	var e := get_entity(ename)
	if e:
		if e == local_player:
			local_player = null
			spec_cam.current = true
		clear_portals(ename)
		e.queue_free()

# ---------------------------------------------------------------- requests from players

func _is_server_call() -> bool:
	return multiplayer.is_server()

func _sender_owns(aname: String) -> bool:
	var a := get_entity(aname)
	return a != null and not a.is_bot and a.peer_id == multiplayer.get_remote_sender_id()

func request_damage(tname: String, dmg: float, aname: String, melee: bool, headshot: bool) -> void:
	if multiplayer.is_server():
		server_damage(tname, dmg, aname, melee, headshot)
	else:
		srv_damage.rpc_id(1, tname, dmg, aname, melee, headshot)

@rpc("any_peer", "call_remote", "reliable")
func srv_damage(tname: String, dmg: float, aname: String, melee: bool, headshot: bool) -> void:
	if multiplayer.is_server() and _sender_owns(aname):
		server_damage(tname, clampf(dmg, 0.0, 400.0), aname, melee, headshot)

## Props hit by hitscan / melee (explosive barrels, nudges).
func request_prop_hit(index: int, dmg: float, dir: Vector3, aname: String) -> void:
	if multiplayer.is_server():
		_server_prop_hit(index, dmg, dir, aname)
	else:
		srv_prop_hit.rpc_id(1, index, dmg, dir, aname)

@rpc("any_peer", "call_remote", "reliable")
func srv_prop_hit(index: int, dmg: float, dir: Vector3, aname: String) -> void:
	if multiplayer.is_server() and _sender_owns(aname):
		_server_prop_hit(index, clampf(dmg, 0.0, 400.0), dir.normalized(), aname)

func _server_prop_hit(index: int, dmg: float, dir: Vector3, aname: String) -> void:
	var p: RigidBody3D = props.get_prop(index)
	if p:
		p.apply_central_impulse(dir * minf(dmg, 60.0) * 0.08 * p.mass)
		props.damage_prop(index, dmg, aname)

## Needles and grenades are simulated by the host.
## power: charge / draw fraction 0..1 (Mega Buster, bow), 1 for everything else.
func request_projectile(kind: String, aname: String, pos: Vector3, dir: Vector3, target: String, power: float = 1.0) -> void:
	if multiplayer.is_server():
		_server_projectile(kind, aname, pos, dir, target, power)
	else:
		srv_projectile.rpc_id(1, kind, aname, pos, dir, target, power)

@rpc("any_peer", "call_remote", "reliable")
func srv_projectile(kind: String, aname: String, pos: Vector3, dir: Vector3, target: String, power: float) -> void:
	if multiplayer.is_server() and _sender_owns(aname):
		_server_projectile(kind, aname, pos, dir.normalized(), target, clampf(power, 0.0, 1.0))

func _server_projectile(kind: String, aname: String, pos: Vector3, dir: Vector3, target: String, power: float = 1.0) -> void:
	var a := get_entity(aname)
	if a == null or not a.alive or match_over:
		return
	var w: WeaponData = a.weapon()
	if kind == "frag" or kind == "plasma":
		w = (a as Object).get_script().grenade_data(kind)   # offhand grenades work with every weapon
	var vel := dir * w.projectile_speed
	if kind == "frag" or kind == "plasma":
		vel += Vector3.UP * 2.5 + Vector3(a.velocity.x, 0, a.velocity.z) * 0.5
	elif kind == "arrow":
		vel *= lerpf(0.18, 1.0, power)
	projectiles.server_spawn(kind, aname, w, pos, vel, target, power)

# ---------------------------------------------------------------- portals

## Portal gun: owner name -> [blue, orange], each {} or {"pos", "normal", "node"}.
var portals := {}
## Host: entity name -> [portal owner, clock] of the last portal it went through (fall-kill credit).
var _portal_used := {}

func request_portal(aname: String, idx: int, pos: Vector3, normal: Vector3) -> void:
	if multiplayer.is_server():
		_server_portal(aname, idx, pos, normal)
	else:
		srv_portal.rpc_id(1, aname, idx, pos, normal)

@rpc("any_peer", "call_remote", "reliable")
func srv_portal(aname: String, idx: int, pos: Vector3, normal: Vector3) -> void:
	if multiplayer.is_server() and _sender_owns(aname):
		_server_portal(aname, idx, pos, normal.normalized())

func _server_portal(aname: String, idx: int, pos: Vector3, normal: Vector3) -> void:
	var a := get_entity(aname)
	if a == null or not a.alive or match_over or a.weapon().behavior != "portal":
		return
	_portal_bisect(aname)
	_all(&"cl_portal", [aname, clampi(idx, 0, 1), pos, normal])

@rpc("authority", "call_local", "reliable")
func cl_portal(aname: String, idx: int, pos: Vector3, normal: Vector3) -> void:
	var pair: Array = portals.get(aname, [{}, {}])
	var old: Dictionary = pair[idx]
	var pg := Weapons.by_behavior("portal")
	if old.has("node") and is_instance_valid(old["node"]):
		_portal_closed(old)
	var node := _portal_visual(idx, normal)
	fx_root.add_child(node)
	if pg and pg.snd("portal_loop"):
		var hum := Sfx.loop_player(node, -14.0 + pg.db("portal_loop"), 2.0, 18.0)
		hum.stream = pg.snd("portal_loop")
		hum.play(randf() * 2.0)
	node.global_position = pos + normal * 0.03
	var up := Vector3.UP if absf(normal.y) < 0.7 else Vector3.FORWARD
	node.global_basis = Basis.looking_at(-normal, up)
	pair[idx] = {"pos": pos, "normal": normal, "node": node}
	portals[aname] = pair
	var open: AudioStream = pg.snd("open_blue" if idx == 0 else "open_orange") if pg else null
	if open:
		Sfx.play_stream(self, open, pos, 1.0, false, -2.0 + pg.db("open_blue" if idx == 0 else "open_orange"))
	else:
		Sfx.play(self, "portal", pos, 1.0 if idx == 0 else 0.8, false, -2.0)

## A portal goes away (replaced, or its owner died / left): it fizzles out.
func _portal_closed(pt: Dictionary) -> void:
	var pg := Weapons.by_behavior("portal")
	if pg and pg.snd("close") and pt.has("pos"):
		Sfx.play_stream(self, pg.snd("close"), pt["pos"], 1.0, false, -6.0 + pg.db("close"))
	pt["node"].queue_free()

func _portal_visual(idx: int, normal: Vector3) -> Node3D:
	var col := Color(0.15, 0.55, 1.0) if idx == 0 else Color(1.0, 0.5, 0.05)
	var root := Node3D.new()
	var floor_like := absf(normal.y) >= 0.7
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.48
	tm.outer_radius = 0.58
	tm.rings = 24
	tm.ring_segments = 6
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col.lightened(0.3)
	tm.material = m
	rim.mesh = tm
	rim.rotation_degrees.x = 90
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var face := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 0.5
	cm.height = 0.01
	cm.radial_segments = 24
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.albedo_color = Color(col.r * 0.5, col.g * 0.5, col.b * 0.5, 0.75)
	cm.material = fm
	face.mesh = cm
	face.rotation_degrees.x = 90
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var oval := Node3D.new()
	# wall portals are tall ovals, floor / ceiling ones round
	oval.scale = Vector3(1.0, 1.0, 1.0) if floor_like else Vector3(0.95, 1.75, 1.0)
	oval.add_child(rim)
	oval.add_child(face)
	root.add_child(oval)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 1.5
	l.omni_range = 3.0
	l.position.z = -0.4
	root.add_child(l)
	return root

## Portal pair an entity standing at `center` (body middle) moving at `vel` should go through:
## returns {} or {"owner", "from", "to"} (to = the other portal's dictionary).
func portal_entry(center: Vector3, feet: Vector3, head_pos: Vector3, vel: Vector3, skip: Dictionary) -> Dictionary:
	for owner_name in portals:
		var pair: Array = portals[owner_name]
		if pair[0].is_empty() or pair[1].is_empty():
			continue
		for i in 2:
			var pt: Dictionary = pair[i]
			if pt == skip:
				continue
			var n: Vector3 = pt["normal"]
			var probe := center
			if n.y > 0.7:
				probe = feet
			elif n.y < -0.7:
				probe = head_pos
			var rel: Vector3 = probe - pt["pos"]
			var d := rel.dot(n)
			var lat := rel - n * d
			var tall := absf(n.y) < 0.7
			var ok_lat := (Vector2(lat.x, lat.z).length() < 0.55 and absf(lat.y) < 0.95) if tall else lat.length() < 0.6
			if ok_lat and d < 0.5 and d > -0.7 and vel.dot(n) < 0.5:
				return {"owner": owner_name, "from": pt, "to": pair[1 - i]}
	return {}

func clear_portals(aname: String = "") -> void:
	for k in portals.keys():
		if aname != "" and k != aname:
			continue
		for pt in portals[k]:
			if pt.has("node") and is_instance_valid(pt["node"]):
				if aname != "":
					_portal_closed(pt)
				else:
					pt["node"].queue_free()   # new round: no fizzle chorus
		portals.erase(k)

## An entity went through `owner_name`'s portals; telefrags whoever stands at the exit.
func request_portal_used(ename: String, owner_name: String, exit_pos: Vector3) -> void:
	if multiplayer.is_server():
		_server_portal_used(ename, owner_name, exit_pos)
	else:
		srv_portal_used.rpc_id(1, ename, owner_name, exit_pos)

@rpc("any_peer", "call_remote", "reliable")
func srv_portal_used(ename: String, owner_name: String, exit_pos: Vector3) -> void:
	if multiplayer.is_server() and _sender_owns(ename):
		_server_portal_used(ename, owner_name, exit_pos)

func _server_portal_used(ename: String, owner_name: String, exit_pos: Vector3) -> void:
	_portal_used[ename] = [owner_name, _clock]
	_portal_transit.erase(ename)
	for e in get_entities():
		var en := String(e.name)
		if not e.alive or en == ename or en == owner_name:
			continue
		if (e.global_position + Vector3(0, 0.9, 0)).distance_to(exit_pos) < 1.1:
			server_damage(en, 999.0, owner_name, false, false, "Portal Gun (Telefrag)")

## Portal gun hit on a player: they're pulled into the portal and come out of the other one
## (if both are open). Getting pulled, walking or falling into a portal puts you "in transit"
## for PORTAL_TRANSIT seconds; if the portal owner moves either portal while you're inside,
## you're cut in half.
const PORTAL_TRANSIT := 0.6
## Host: entity name -> [portal owner, clock when the transit window closes]
var _portal_transit := {}

func request_portal_pull(tname: String, aname: String, clicked: int) -> void:
	if multiplayer.is_server():
		_server_portal_pull(tname, aname, clicked)
	else:
		srv_portal_pull.rpc_id(1, tname, aname, clicked)

@rpc("any_peer", "call_remote", "reliable")
func srv_portal_pull(tname: String, aname: String, clicked: int) -> void:
	if multiplayer.is_server() and _sender_owns(aname):
		_server_portal_pull(tname, aname, clampi(clicked, 0, 1))

func _server_portal_pull(tname: String, aname: String, clicked: int) -> void:
	var t := get_entity(tname)
	var a := get_entity(aname)
	if t == null or a == null or not t.alive or not a.alive or a.weapon().behavior != "portal" or tname == aname:
		return
	var pair: Array = portals.get(aname, [{}, {}])
	if pair[1 - clicked].is_empty() or in_transit(tname) != "":
		return
	_portal_transit[tname] = [aname, _clock + PORTAL_TRANSIT + 0.3]
	_portal_used[tname] = [aname, _clock]
	_all(&"cl_portal_pull", [tname, aname, 1 - clicked])

@rpc("authority", "call_local", "reliable")
func cl_portal_pull(tname: String, aname: String, exit_idx: int) -> void:
	var t := get_entity(tname)
	if t:
		t.portal_pull(aname, exit_idx)

## Someone stepped / fell into a portal (their own client reports it).
func request_portal_enter(ename: String, owner_name: String) -> void:
	if multiplayer.is_server():
		_portal_transit[ename] = [owner_name, _clock + PORTAL_TRANSIT + 0.3]
	else:
		srv_portal_enter.rpc_id(1, ename, owner_name)

@rpc("any_peer", "call_remote", "reliable")
func srv_portal_enter(ename: String, owner_name: String) -> void:
	if multiplayer.is_server() and _sender_owns(ename):
		_portal_transit[ename] = [owner_name, _clock + PORTAL_TRANSIT + 0.3]

## Host: whose portals `ename` is inside right now ("" if none).
func in_transit(ename: String) -> String:
	var rec: Array = _portal_transit.get(ename, ["", -1.0])
	return rec[0] if _clock <= float(rec[1]) else ""

## Host: `aname` is moving one of their portals: anyone inside their portals is cut in half.
func _portal_bisect(aname: String) -> void:
	for en in _portal_transit.keys():
		if in_transit(en) != aname:
			continue
		_portal_transit.erase(en)
		var e := get_entity(en)
		if e == null or not e.alive:
			continue
		_all(&"cl_bisect", [e.global_position + Vector3(0, 0.6, 0)])
		server_damage(en, 999.0, aname, false, false, "Portal Gun (Cut in Half)")

@rpc("authority", "call_local", "reliable")
func cl_bisect(pos: Vector3) -> void:
	for i in 8:
		fx_impact(pos + Vector3(randf_range(-0.3, 0.3), randf_range(-0.1, 0.5), randf_range(-0.3, 0.3)), Color(0.65, 0.0, 0.0))
	fx_beam(pos + Vector3(-0.8, 0, 0), pos + Vector3(0.8, 0, 0), Color(1, 1, 1), 0.04, 0.3)
	fx_beam(pos + Vector3(0, 0, -0.8), pos + Vector3(0, 0, 0.8), Color(1, 1, 1), 0.04, 0.3)
	Sfx.play(self, "saber", pos, 0.5, false, 2.0)

## Fall damage. A fall that starts in someone's portal counts as their kill.
func request_fall(ename: String, dmg: float) -> void:
	if multiplayer.is_server():
		_server_fall(ename, dmg)
	else:
		srv_fall.rpc_id(1, ename, dmg)

@rpc("any_peer", "call_remote", "reliable")
func srv_fall(ename: String, dmg: float) -> void:
	if multiplayer.is_server() and _sender_owns(ename):
		_server_fall(ename, clampf(dmg, 0.0, 400.0))

func _server_fall(ename: String, dmg: float) -> void:
	var by := ename
	var label := "Fall"
	var rec: Array = _portal_used.get(ename, ["", -100.0])
	if rec[0] != "" and rec[0] != ename and _clock - float(rec[1]) < 8.0:
		by = rec[0]
		label = "Portal Gun"
	server_damage(ename, dmg, by, false, false, label)

# ---------------------------------------------------------------- lancer / lightsaber

## Remote FX + state for right-mouse specials: saw | block_on | block_off
func request_alt(aname: String, what: String) -> void:
	if multiplayer.is_server():
		_all(&"cl_alt", [aname, what])
	else:
		srv_alt.rpc_id(1, aname, what)

@rpc("any_peer", "call_remote", "reliable")
func srv_alt(aname: String, what: String) -> void:
	if multiplayer.is_server() and _sender_owns(aname):
		_all(&"cl_alt", [aname, what])

@rpc("authority", "call_local", "reliable")
func cl_alt(aname: String, what: String) -> void:
	var a := get_entity(aname)
	if a:
		a.on_alt(what)

func server_beam(a: Vector3, b: Vector3, col: Color) -> void:
	_all(&"cl_beam", [a, b, col])

@rpc("authority", "call_local", "unreliable")
func cl_beam(a: Vector3, b: Vector3, col: Color) -> void:
	fx_beam(a, b, col)

## Gravity gun: action = grab | drop | launch | punt
func request_gravity(action: String, aname: String, index: int, dir: Vector3) -> void:
	if multiplayer.is_server():
		_server_gravity(action, aname, index, dir)
	else:
		srv_gravity.rpc_id(1, action, aname, index, dir)

@rpc("any_peer", "call_remote", "reliable")
func srv_gravity(action: String, aname: String, index: int, dir: Vector3) -> void:
	if multiplayer.is_server() and _sender_owns(aname):
		_server_gravity(action, aname, index, dir.normalized())

func _server_gravity(action: String, aname: String, index: int, dir: Vector3) -> void:
	var a := get_entity(aname)
	if a == null or not a.alive:
		return
	var w: WeaponData = a.weapon()
	var held: int = props.holder_of(aname)
	var ok := false
	match action:
		"grab":
			if held < 0 and index >= 0 and not props.held.has(index):
				var p: RigidBody3D = props.get_prop(index)
				if p and p.global_position.distance_to(a.head.global_position) <= w.pull_range + 1.0:
					ok = props.grab(index, aname)
		"drop":
			if held >= 0:
				props.release(held)
				ok = true
		"launch":
			if held >= 0:
				props.launch(held, dir, w.launch_speed, aname)
				ok = true
		"punt":
			if index >= 0 and props.get_prop(index) != null:
				props.punt(index, dir, w.punt_impulse, aname)
				ok = true
	# only tell everyone about what actually happened (a failed grab used to leave the client
	# thinking it held something)
	if ok:
		_all(&"cl_gravity_fx", [aname, action])

@rpc("authority", "call_local", "reliable")
func cl_gravity_fx(aname: String, action: String) -> void:
	var a := get_entity(aname)
	if a:
		a.on_gravity_fx(action)

## Gravity gun punt on a player: knockback, no damage (as in HL2DM).
func request_knockback(tname: String, vel: Vector3, aname: String) -> void:
	if multiplayer.is_server():
		_all(&"cl_knockback", [tname, vel])
	else:
		srv_knockback.rpc_id(1, tname, vel, aname)

@rpc("any_peer", "call_remote", "reliable")
func srv_knockback(tname: String, vel: Vector3, aname: String) -> void:
	if multiplayer.is_server() and _sender_owns(aname):
		_all(&"cl_knockback", [tname, vel.limit_length(20.0)])

@rpc("authority", "call_local", "reliable")
func cl_knockback(tname: String, vel: Vector3) -> void:
	var e := get_entity(tname)
	if e and e.is_sim():
		e.velocity += vel

# ---------------------------------------------------------------- server rules

func server_explosion(pos: Vector3, dmg: float, radius: float, aname: String, label: String = "", fx: bool = true, color: Color = Color(1.0, 0.55, 0.15)) -> void:
	if fx:
		_all(&"cl_explosion", [pos, radius, color, label])
	_in_explosion = true
	_blast_at = pos
	for e in get_entities():
		if not e.alive:
			continue
		var d: float = (e.global_position + Vector3(0, 0.9, 0)).distance_to(pos)
		if d < radius and has_los(pos + Vector3(0, 0.2, 0), e.global_position + Vector3(0, 1.0, 0)):
			var amount := dmg * lerpf(1.0, 0.25, d / radius)
			if String(e.name) == aname:
				amount *= 0.5
			# blast push (rocket jumps: your own rockets throw you hardest, for less damage)
			var push: Vector3 = ((e.global_position + Vector3(0, 0.9, 0)) - pos).normalized() * (1.0 - d / radius) * 11.0
			if String(e.name) == aname:
				push *= 1.4
			if push.length() > 0.5:
				_all(&"cl_knockback", [String(e.name), push + Vector3.UP * push.length() * 0.3])
			server_damage(String(e.name), amount, aname, false, false, label)
	_in_explosion = false
	for p in props.props:
		var d: float = p.global_position.distance_to(pos)
		if d < radius and d > 0.01:
			p.apply_central_impulse((p.global_position - pos).normalized() * (1.0 - d / radius) * 12.0 * p.mass)
			if p.get_meta("kind") == "explosive_barrel" and d < radius * 0.7:
				props.damage_prop(p.get_meta("index"), 999.0, aname)

func server_fx_impact(pos: Vector3, color: Color) -> void:
	_all(&"cl_impact", [pos, color])

func server_feed(text: String) -> void:
	_all(&"cl_feed", [text])

## A rocket (or other explosive) hitting someone directly: same as being in its blast, so a
## direct-hit kill blows them apart too.
func server_blast_hit(tname: String, dmg: float, aname: String, at: Vector3, label: String) -> void:
	_in_explosion = true
	_blast_at = at
	server_damage(tname, dmg, aname, false, false, label)
	_in_explosion = false

func server_damage(tname: String, dmg: float, aname: String, melee: bool, headshot: bool, label: String = "") -> void:
	if match_over:
		return
	var t := get_entity(tname)
	var a := get_entity(aname)
	if t == null or not t.alive:
		return
	# lightsaber block: shots and swings from the front just spark off the blade (explosions,
	# telefrags and falls still hurt)
	if t.blocking and a and a != t and not _in_explosion and not label.begins_with("Portal"):
		var to: Vector3 = a.global_position - t.global_position
		var fwd: Vector3 = -t.global_transform.basis.z
		if Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z)) < deg_to_rad(75) and absf(Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z))) < deg_to_rad(75):
			_all(&"cl_impact", [t.global_position + Vector3(0, 1.2, 0) - t.global_transform.basis.z * 0.6, Color(0.4, 0.9, 1.0)])
			_all(&"cl_alt", [String(t.name), "deflect"])
			return
	t.last_hurt = _clock
	if t.is_bot and a and a != t:
		if t.bot_quirk == "friendly" and t.bot_angry_at != a:
			t.bot_angry_at = a
			bot_say(t, "friendly_angry", a.display_name, 0.8)
		if t.bot_quirk == "afk" and t.bot_afk_wake <= 0.0:
			t.bot_afk_wake = 20.0
			bot_say(t, "afk", "", 0.5)
	if t.is_bot and a and a != t and (t.bot_target == null or not is_instance_valid(t.bot_target)):
		t.bot_target = a
		t.bot_react_t = 0.3
	var hp := maxf(0.0, t.health - dmg)
	_all(&"cl_health", [tname, hp, true])
	# where it came from, for the blood (a blast's centre, else the attacker's eyes)
	var from: Vector3 = _blast_at if _in_explosion else (a.global_position + Vector3(0, 1.5, 0) if a and a != t else t.global_position + Vector3(0, 3, 0))
	if hp <= 0.0:
		_server_kill(t, a, melee, headshot, label)
		if label != "Fell":
			_all(&"cl_gore", [tname, from, _gore_kind(dmg, headshot, label), dmg, headshot])
	elif dmg > 0.0:
		_all(&"cl_gore_hit", [tname, from, dmg, headshot])

# ---------------------------------------------------------------- gore (what happened; each
# player draws it at their own Options level, see gore.gd)

const GORE_HIT := 0
const GORE_KILL := 1
const GORE_HEAD := 2
const GORE_GIB := 3
var _blast_at := Vector3.ZERO

## Explosions and huge single hits gib; heavy headshots take the head off.
func _gore_kind(dmg: float, headshot: bool, label: String) -> int:
	if _in_explosion or label.begins_with("Portal Gun ("):
		return GORE_GIB
	if headshot and dmg >= 90.0:
		return GORE_HEAD
	if dmg >= 150.0:
		return GORE_GIB
	return GORE_KILL

func _gore_wound(e: Node, headshot: bool, from: Vector3) -> Vector3:
	var at: Vector3 = e.global_position + Vector3(0, 1.62 if headshot else 1.1, 0)
	var to := from - at
	to.y = 0.0
	return at + (to.normalized() * 0.18 if to.length() > 0.01 else Vector3.ZERO)

@rpc("authority", "call_local", "unreliable")
func cl_gore_hit(ename: String, from: Vector3, dmg: float, headshot: bool) -> void:
	var e := get_entity(ename)
	if e == null:
		return
	# a shotgun's pellets arrive together: one spray per body per frame, sized by the total
	if _gore_hits.is_empty():
		_flush_gore_hits.call_deferred()
	var h: Array = _gore_hits.get(ename, [from, 0.0, false])
	_gore_hits[ename] = [from, float(h[1]) + dmg, bool(h[2]) or headshot]

var _gore_hits := {}   # entity name -> [from, damage this frame, headshot]
func _flush_gore_hits() -> void:
	for ename in _gore_hits:
		var e := get_entity(ename)
		var h: Array = _gore_hits[ename]
		if e:
			gore.hit(_gore_wound(e, h[2], h[0]), h[0], h[1])
	_gore_hits.clear()

@rpc("authority", "call_local", "reliable")
func cl_gore(ename: String, from: Vector3, kind: int, dmg: float, headshot: bool) -> void:
	var e := get_entity(ename)
	if e == null:
		return
	match kind:
		GORE_GIB:
			gore.gib(e, from)
		GORE_HEAD:
			gore.head_pop(e, from)
			gore.kill(e.global_position, from)
		_:
			gore.hit(_gore_wound(e, headshot, from), from, dmg)
			gore.kill(e.global_position, from)

## Grenade kills count toward the next level, but it takes this many of them to get there.
const GRENADE_KILLS_TO_PROMOTE := 2

var _nade_names: Array = []
func _is_grenade(label: String) -> bool:
	if _nade_names.is_empty():
		for k in ["frag", "plasma"]:
			var d := load("res://weapons/data/%s_grenade.tres" % k) as WeaponData
			if d:
				_nade_names.append(d.display_name)
	return label != "" and label in _nade_names

func _server_kill(t: Node, a: Node, melee: bool, headshot: bool, label: String) -> void:
	t.deaths += 1
	var held: int = props.holder_of(String(t.name))
	if held >= 0:
		props.release(held)
	var wname := label if label != "" else "World"
	var humiliation := false
	var winner: Node = null
	if a and a != t:
		var aw: WeaponData = a.weapon()
		if label == "":
			wname = aw.display_name
		a.kills += 1
		var new_level: int = a.level
		if melee and not aw.is_melee():
			wname = "Melee"
			humiliation = true
			t.level = maxi(0, t.level - 1)
			t.nade_kills = 0
		elif _is_grenade(label) and a.nade_kills + 1 < GRENADE_KILLS_TO_PROMOTE:
			# grenade kills only promote every GRENADE_KILLS_TO_PROMOTE-th time
			a.nade_kills += 1
			wname = "%s (%d/%d)" % [wname, a.nade_kills, GRENADE_KILLS_TO_PROMOTE]
		else:
			if _is_grenade(label):
				wname = "%s (%d/%d)" % [wname, GRENADE_KILLS_TO_PROMOTE, GRENADE_KILLS_TO_PROMOTE]
			a.nade_kills = 0
			new_level += 1
			if new_level >= Weapons.count():
				winner = a
				new_level = Weapons.count() - 1
		_all(&"cl_stats", [String(a.name), new_level, a.kills, a.deaths])
	_all(&"cl_stats", [String(t.name), t.level, t.kills, t.deaths])
	_all(&"cl_death", [String(t.name), String(a.name) if a else "", wname, headshot, humiliation])
	if a and a != t:
		_kill_talk(t, a, headshot, humiliation)
		_track_overkill(t, a)
	if winner:
		_server_match_over(winner)
	else:
		get_tree().create_timer(RESPAWN_TIME).timeout.connect(_server_respawn.bind(String(t.name)))

## Hitboxes are a little generous: a shot that passes within HIT_PAD of a player's body (their
## 0.4 m capsule) still hits. Returns {"e": player, "pos": point on the shot} for the first one
## the path from -> to brushes past, or {} if none. Call with `to` at the wall the shot stopped on.
const HIT_PAD := 0.14

func near_miss(from: Vector3, to: Vector3, exclude: String) -> Dictionary:
	var best := {}
	var best_d := INF
	for e in get_entities():
		if not e.alive or String(e.name) == exclude:
			continue
		var base: Vector3 = e.global_position
		var top: float = 1.0 if e.crouching else 1.4
		var pts := Geometry3D.get_closest_points_between_segments(from, to, base + Vector3(0, 0.4, 0), base + Vector3(0, top, 0))
		if pts[0].distance_to(pts[1]) > 0.4 + HIT_PAD:
			continue
		var d := from.distance_to(pts[0])
		if d < best_d:
			best_d = d
			best = {"e": e, "pos": pts[0]}
	return best

func _server_respawn(ename: String) -> void:
	var e := get_entity(ename)
	if e == null or e.alive or match_over:
		return
	var at := pick_spawn(e)
	_recent_spawns.append(at)
	if _recent_spawns.size() > 8:
		_recent_spawns.pop_front()
	_all(&"cl_respawn", [ename, at])

# ---------------------------------------------------------------- bot chat

var _chat_next := 0.0
var _chat_idle := 25.0
var _chat_queue: Array = []   # [when, entity name, text]

## A bot says something for `event` (chance 0..1). Each bot waits a while between lines, and the
## line goes out after a "typing" pause, one at a time, so the chat reads like people.
func bot_say(e: Node, event: String, who: String = "", chance: float = 1.0) -> void:
	if not multiplayer.is_server() or e == null or not is_instance_valid(e) or not e.is_bot:
		return
	if randf() > chance or float(e.get_meta("chat_next", 0.0)) > _clock:
		return
	var text := BotChat.line(event, who)
	if text == "":
		return
	e.set_meta("chat_next", _clock + randf_range(8.0, 14.0))
	_chat_queue.append([_clock + randf_range(0.7, 2.4) + text.length() * 0.05, String(e.name), text])

func _server_chat(delta: float) -> void:
	_chat_idle -= delta
	if _chat_idle <= 0.0:
		_chat_idle = randf_range(25.0, 50.0)
		var bots := get_entities().filter(func(x): return x.is_bot)
		if not bots.is_empty():
			var b: Node = bots[randi() % bots.size()]
			var q: String = b.bot_quirk
			bot_say(b, q if q != "" and randf() < 0.6 and BotChat.LINES.has(q) else ("cheater" if b.bot_classic and randf() < 0.4 else "idle"))
	if _chat_queue.is_empty() or _clock < _chat_next:
		return
	_chat_queue.sort_custom(func(x, y): return x[0] < y[0])
	if float(_chat_queue[0][0]) > _clock:
		return
	var m: Array = _chat_queue.pop_front()
	var e := get_entity(String(m[1]))
	if e:
		if Game.autotest != "" or OS.has_environment("GG_CHATLOG"):
			print("[chat] %s: %s" % [e.display_name, m[2]])
		_all(&"cl_chat", [e.display_name, String(m[2]), e.plate, not e.alive])
		_chat_next = _clock + 1.0
		# said they're stepping away: they actually do
		if e.is_bot and not e.bot_classic and e.bot_quirk != "afk" and BotChat.is_away(String(m[2])):
			e.bot_away = randf_range(25.0, 60.0)

@rpc("authority", "call_local", "reliable")
func cl_chat(who: String, text: String, plate: int, dead := false) -> void:
	# no plate colour picked: a steady colour from the name, like HL's player colours
	var p: int = plate if plate > 0 else 1 + (absi(who.hash()) % (Game.PLATE_COLORS.size() - 1))
	hud.add_chat(who, text, Game.PLATE_COLORS[clampi(p, 0, Game.PLATE_COLORS.size() - 1)], dead)

func _kill_talk(t: Node, a: Node, headshot: bool, humiliation: bool) -> void:
	a.death_streak = 0
	t.death_streak += 1
	# ragers trash-talk and tilt, nice players say ns / gg, and most are neutral: short, flat,
	# a bit salty now and then, the way most of a lobby actually types
	if a.is_bot:
		var at: String = a.bot_temper
		if a.bot_classic:
			bot_say(a, "cheater", "", 0.25)
		elif a.level >= Weapons.count() - 1:
			bot_say(a, "last_gun", "", 0.4)
		elif headshot:
			bot_say(a, "headshot", "", 0.25 if at == "rager" else 0.12)
		elif at == "rager":
			bot_say(a, "kill_toxic" if randf() < 0.7 else "kill_neutral", "", 0.25)
		elif at == "nice":
			bot_say(a, "kill", "", 0.1)
		else:
			bot_say(a, "kill_toxic" if randf() < 0.15 else "kill_neutral", "", 0.12)
	if t.is_bot:
		var by_same: int = _streak.get("%s>%s" % [t.name, a.name], 0)
		var tt: String = t.bot_temper
		if humiliation:
			bot_say(t, "humiliated" if tt != "nice" else "humiliated_chill", "", 0.75 if tt == "rager" else 0.5)
		elif a.bot_classic:
			bot_say(t, "cheater_killed", a.display_name, 0.45 if tt == "rager" else 0.3)
		elif by_same >= 2 and randf() < 0.5:
			# the same person keeps getting them
			match tt:
				"rager": bot_say(t, "rage_at", a.display_name, 0.7)
				"nice": bot_say(t, "streak_chill", a.display_name, 0.3)
				_: bot_say(t, "rage_at" if randf() < 0.35 else "streak_chill", a.display_name, 0.35)
		elif t.death_streak >= 3:
			# losing streak: ragers blow up, the rest grumble or shrug
			match tt:
				"rager": bot_say(t, "rage", "", minf(0.25 + 0.12 * float(t.death_streak), 0.85))
				"nice": bot_say(t, "losing", "", 0.15)
				_: bot_say(t, "rage" if randf() < 0.25 else "losing", "", 0.2)
		else:
			match tt:
				"rager": bot_say(t, "death_salty" if randf() < 0.75 else "death_neutral", "", 0.3)
				"nice": bot_say(t, "death" if randf() < 0.85 else "death_neutral", "", 0.15)
				_:
					var r := randf()
					bot_say(t, "death_neutral" if r < 0.6 else ("death_salty" if r < 0.85 else "death"), "", 0.2)

# ---------------------------------------------------------------- overkill

const OVERKILL_KILLS := 3
var _streak := {}   # "victim>killer" -> kills in a row
var _recent_spawns: Array = []

## Kill someone OVERKILL_KILLS times without them getting one back and (bots) they come for you.
func _track_overkill(t: Node, a: Node) -> void:
	_streak.erase("%s>%s" % [a.name, t.name])   # revenge clears the other way round
	var k := "%s>%s" % [t.name, a.name]
	_streak[k] = int(_streak.get(k, 0)) + 1
	if a.is_bot and a.bot_nemesis == t:
		a.bot_nemesis = null   # got them
	if Game.overkill and t.is_bot and not t.bot_classic and int(_streak[k]) == OVERKILL_KILLS:
		t.bot_nemesis = a
		bot_say(t, "overkill" if t.bot_temper == "rager" else "overkill_chill", a.display_name, 1.0)
		_all(&"cl_overkill", [t.display_name, String(a.name), a.display_name])

@rpc("authority", "call_local", "reliable")
func cl_overkill(hunter: String, target_ename: String, target_name: String) -> void:
	if local_player and String(local_player.name) == target_ename:
		hud.banner("OVERKILL: %s IS HUNTING YOU" % hunter.to_upper())
	else:
		hud.add_feed("%s is hunting %s" % [hunter, target_name], Color(1.0, 0.5, 0.3))

## Somewhere people spawned lately (spawncampers wait there).
func recent_spawn() -> Vector3:
	if _recent_spawns.is_empty():
		return random_patrol_point()
	return _recent_spawns[randi() % _recent_spawns.size()]

# ---------------------------------------------------------------- pre-game

## Before each round, a Halo-style pre-game screen: everyone ticks the bot quirks they want
## (any number; a quirk is on if at least half the players ticked it, and the bots are spread
## across the winners), picks their grenade, and the host sets the match rules. Nobody is in
## the map yet; the round starts when everyone is ready, the host starts it, or time runs out.
const QUIRKS := {"newbie": "Newbies", "demote": "Demote hunters", "friendly": "Friendlies", "afk": "AFKs",
	"bhop": "Bhoppers", "camper": "Campers", "spawncamp": "Spawncampers"}
const QUIRK_HELP := {
	"newbie": "Easy skill, awful aim, hop around for no reason",
	"demote": "Go for the leader and rush in to knife them",
	"friendly": "Crouch-spam at you; only shoot once shot",
	"afk": "Stand still, wander back now and then, wake up when shot",
	"bhop": "Jump everywhere, a bit faster",
	"camper": "Pick a spot, crouch, hold it",
	"spawncamp": "Wait where people just spawned"}
const PREGAME_TIME := 45.0
const RULE_KEYS := ["grenade_choice", "allow_small", "allow_big", "cheater_on", "overkill"]

var pg_left := 0.0            # > 0 while the pre-game is up (every peer counts it down)
var pg_rules := {}
var pg_votes := {}            # player entity name -> Array of quirk ids (server)
var pg_ready := {}            # player entity name -> bool (server)
var pg_counts := {}           # quirk id -> votes (what everyone sees)
var _pending: Array = []      # players waiting to spawn (server)

static func quirk_label(q: String) -> String:
	return QUIRKS.get(q, "Normal bots")

func _use_pregame() -> bool:
	return Game.quirk_vote and (Game.autotest == "" or OS.has_environment("GG_VOTE"))

func _open_pregame() -> void:
	pg_rules = {}
	for k in RULE_KEYS:
		pg_rules[k] = Game.get(k)
	pg_votes.clear()
	pg_ready.clear()
	pg_left = PREGAME_TIME
	_all(&"cl_pregame_open", [_pg_state()])

func _pg_humans() -> int:
	return maxi(1, _pending.size())

func _pg_state() -> Dictionary:
	var counts := {}
	for q in QUIRKS:
		counts[q] = 0
	for en in pg_votes:
		for q in pg_votes[en]:
			counts[q] = int(counts.get(q, 0)) + 1
	var nready := 0
	for en in pg_ready:
		if pg_ready[en]:
			nready += 1
	return {"left": pg_left, "rules": pg_rules, "counts": counts, "players": _pg_humans(), "ready": nready,
		"cheater": Game.cheater_name}

func _pg_broadcast() -> void:
	_all(&"cl_pregame_state", [_pg_state()])

@rpc("authority", "call_local", "reliable")
func cl_pregame_open(st: Dictionary) -> void:
	pg_left = float(st["left"])
	_pg_apply(st)
	hud.show_pregame(st, multiplayer.is_server())

@rpc("authority", "call_local", "reliable")
func cl_pregame_state(st: Dictionary) -> void:
	pg_left = float(st["left"])
	_pg_apply(st)
	hud.update_pregame(st)

func _pg_apply(st: Dictionary) -> void:
	pg_rules = st["rules"]
	pg_counts = st["counts"]
	rule_grenade_choice = bool(pg_rules.get("grenade_choice", true))

# --- what this player does in the pre-game (the HUD calls these)
func pg_vote(ids: Array) -> void:
	if multiplayer.is_server():
		_server_pg_vote("P1", ids)
	else:
		srv_pg_vote.rpc_id(1, ids)

func pg_set_ready(on: bool) -> void:
	if multiplayer.is_server():
		_server_pg_ready("P1", on)
	else:
		srv_pg_ready.rpc_id(1, on)

## Host only.
func pg_rule(key: String, value: bool) -> void:
	if multiplayer.is_server() and key in RULE_KEYS and pg_left > 0.0:
		pg_rules[key] = value
		_pg_broadcast()

## Host only: start the round now.
func pg_start() -> void:
	if multiplayer.is_server() and pg_left > 0.0:
		_finish_pregame()

@rpc("any_peer", "call_remote", "reliable")
func srv_pg_vote(ids: Array) -> void:
	if multiplayer.is_server():
		_server_pg_vote("P%d" % multiplayer.get_remote_sender_id(), ids)

@rpc("any_peer", "call_remote", "reliable")
func srv_pg_ready(on: bool) -> void:
	if multiplayer.is_server():
		_server_pg_ready("P%d" % multiplayer.get_remote_sender_id(), on)

func _server_pg_vote(en: String, ids: Array) -> void:
	if pg_left <= 0.0:
		return
	pg_votes[en] = ids.filter(func(q): return QUIRKS.has(q))
	_pg_broadcast()

func _server_pg_ready(en: String, on: bool) -> void:
	if pg_left <= 0.0:
		return
	pg_ready[en] = on
	var all_ready := true
	for d in _pending:
		if not pg_ready.get(d["name"], false):
			all_ready = false
	if all_ready:
		_finish_pregame()
	else:
		_pg_broadcast()

func _tick_pregame(delta: float) -> void:
	if pg_left <= 0.0:
		return
	pg_left -= delta
	hud.pregame_tick(pg_left)
	if multiplayer.is_server() and pg_left <= 0.0:
		_finish_pregame()

## Close the pre-game: the rules become the host's settings, the quirks with at least half the
## players behind them are spread across the bots, and everyone spawns.
func _finish_pregame() -> void:
	pg_left = 0.0
	for k in RULE_KEYS:
		Game.set(k, bool(pg_rules.get(k, Game.get(k))))
	Game.save_settings()
	var st := _pg_state()
	var winners: Array = []
	for q in QUIRKS:
		var n: int = st["counts"].get(q, 0)
		if n > 0 and n * 2 >= _pg_humans():
			winners.append(q)
	if Game.autotest != "":
		print("[pregame] votes %s -> %s" % [st["counts"], winners])
	_all(&"cl_pregame_done", [winners, pg_rules])
	for d in _pending:
		_spawn_human(d)
	_pending.clear()
	_spawn_bots(winners)
	var bots := get_entities().filter(func(x): return x.is_bot and not x.bot_classic)
	for b in bots:
		if randf() < 0.3:
			bot_say(b, "start")
	for q in winners:
		var who := bots.filter(func(x): return x.bot_quirk == q)
		if not who.is_empty() and BotChat.LINES.has(q):
			bot_say(who[randi() % who.size()], q)

@rpc("authority", "call_local", "reliable")
func cl_pregame_done(winners: Array, rules: Dictionary) -> void:
	pg_left = 0.0
	rule_grenade_choice = bool(rules.get("grenade_choice", true))
	hud.hide_pregame()
	var names: Array = []
	for q in winners:
		names.append(quirk_label(q).to_upper())
	hud.banner("BOTS: " + (" + ".join(names) if not names.is_empty() else "NORMAL"))

func _server_match_over(winner: Node) -> void:
	match_over = true
	projectiles.clear_all()
	_all(&"cl_match_over", [winner.display_name])
	get_tree().create_timer(MATCH_END_TIME).timeout.connect(_server_reset)

func _server_reset() -> void:
	if not multiplayer.is_server():
		return
	for e in get_entities():
		e.nade_kills = 0
		_all(&"cl_stats", [String(e.name), 0, 0, 0])
	_all(&"cl_match_reset", [])
	for e in get_entities():
		_all(&"cl_respawn", [String(e.name), pick_spawn(e)])
	# a new match: grudges forgotten
	_streak.clear()
	for e in get_entities():
		e.death_streak = 0
		if e.is_bot:
			e.bot_nemesis = null
			e.bot_angry_at = null
			e.bot_away = 0.0
	if _use_pregame():
		# everyone back to the pre-game screen; the next round spawns with its rules
		_pending.clear()
		for e in get_entities():
			if not e.is_bot:
				_pending.append({"name": String(e.name), "peer": e.peer_id, "bot": false, "dname": e.display_name,
					"char": Game.my_character() if e.peer_id == 1 else e.character, "title": e.title, "plate": e.plate})
		for e in get_entities():
			_all(&"cl_despawn", [String(e.name)])
		_open_pregame()

## Who a bot can see right now: in front of it (a person's ~120 degree view, read off where its
## head points), in the open, within 70 m. Anyone right behind it (2.5 m) is felt. Everything
## else it has to hear first (bot_hear) and turn to look at.
const BOT_VIEW_HALF := 62.0
func bot_find_target(bot: Node, prefer_leader := false) -> Node:
	var best: Node = null
	var best_score := -1e9
	for e in get_entities():
		if e == bot or not e.alive or not bot_can_see(bot, e):
			continue
		var d: float = e.global_position.distance_to(bot.global_position)
		# nearest first; demote hunters go for whoever is furthest up the ladder
		var score := -d + (float(e.level) * 100.0 if prefer_leader else 0.0)
		if score > best_score:
			best_score = score
			best = e
	return best

func bot_can_see(bot: Node, e: Node) -> bool:
	var fwd: Vector3 = -bot.head.global_transform.basis.z
	fwd = Vector3(fwd.x, 0, fwd.z)
	var to: Vector3 = e.global_position - bot.global_position
	var d := to.length()
	if d > 70.0:
		return false
	# the classic (cheater) bot keeps the old wide-awake view
	var feel := 8.0 if bot.bot_classic else 2.5
	var half := 80.0 if bot.bot_classic else BOT_VIEW_HALF
	if d > feel and fwd.angle_to(Vector3(to.x, 0, to.z)) > deg_to_rad(half):
		return false
	return has_los(bot.head.global_position, e.global_position + Vector3(0, 1.3, 0))

# ---- noise: what bots can hear. Gunshots carry far, swings and footsteps don't.
var noises: Array = []   # [pos, radius, who, time]
## The host's match rules as this peer knows them (solo / host: our own settings).
var rule_grenade_choice := Game.grenade_choice

@rpc("authority", "call_remote", "reliable")
func cl_rules(r: Dictionary) -> void:
	rule_grenade_choice = bool(r.get("grenade_choice", true))
	if local_player:
		local_player._pick_grenade()

func noise(pos: Vector3, radius: float, who: Node) -> void:
	if not multiplayer.is_server():
		return
	var now := clock()
	for i in range(noises.size() - 1, -1, -1):
		if now - float(noises[i][3]) > 1.0:
			noises.remove_at(i)
	noises.append([pos, radius, who, now])

## The loudest-for-its-distance recent noise this bot can hear from someone else, as
## {"pos", "who"}; empty if it heard nothing. Walls muffle a sound to half its reach.
func bot_hear(bot: Node) -> Dictionary:
	var now := clock()
	var best := {}
	var best_f := 1.0
	for n in noises:
		if now - float(n[3]) > 0.6 or n[2] == bot or not is_instance_valid(n[2]):
			continue
		var d: float = bot.global_position.distance_to(n[0])
		var r: float = n[1]
		if d > r:
			continue
		if d > r * 0.5 and not has_los(bot.head.global_position, (n[0] as Vector3) + Vector3(0, 1.0, 0)):
			continue
		var f := d / r
		if f < best_f:
			best_f = f
			best = {"pos": n[0], "who": n[2]}
	return best

func has_los(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

# ---------------------------------------------------------------- client events

@rpc("authority", "call_local", "reliable")
func cl_health(ename: String, hp: float, hurt: bool) -> void:
	var e := get_entity(ename)
	if e == null:
		return
	var was: float = e.health
	e.health = hp
	if hurt and e == local_player and hp < was:
		hud.damage_flash()
		Sfx.play(self, "hurt", e.global_position, 1.0, true, -6.0)

@rpc("authority", "call_local", "reliable")
func cl_stats(ename: String, lvl: int, k: int, d: int) -> void:
	var e := get_entity(ename)
	if e:
		e.set_stats(lvl, k, d)

@rpc("authority", "call_local", "reliable")
func cl_death(vname: String, kname: String, wname: String, headshot: bool, humiliation: bool) -> void:
	var v := get_entity(vname)
	var k := get_entity(kname)
	if v == null:
		return
	v.health = 0.0
	v.die()
	var kd: String = k.display_name if k else ""
	hud.add_kill(kd, v.display_name, wname, headshot, humiliation)
	if Game.autotest != "":
		print("[kill] %s -> %s (%s)%s" % [kd, v.display_name, wname, " HS" if headshot else ""])
	if v == local_player:
		if k and k != v:
			hud.center_message(("KILLED BY %s" % kd.to_upper() if kd != "" else "YOU DIED") + ("\nHUMILIATED - DEMOTED" if humiliation else ""), RESPAWN_TIME)
		else:
			hud.center_message("YOU DIED", RESPAWN_TIME)
	elif k == local_player:
		Sfx.play(self, "kill", k.global_position, 1.0, true, -4.0)
		if humiliation:
			hud.banner("HUMILIATION! %s DEMOTED" % v.display_name.to_upper())
		elif not match_over:
			hud.banner("+1 KILL")

@rpc("authority", "call_local", "reliable")
func cl_respawn(ename: String, pos: Vector3) -> void:
	var e := get_entity(ename)
	if e:
		e.respawn_at(pos)

@rpc("authority", "call_local", "reliable")
func cl_feed(text: String) -> void:
	hud.add_feed(text)

@rpc("authority", "call_local", "reliable")
func cl_match_over(winner_name: String) -> void:
	match_over = true
	if winner_name != "":
		hud.center_message("%s WINS!" % winner_name.to_upper(), MATCH_END_TIME)
	if Game.autotest != "":
		print("[test] match over, winner: ", winner_name)

@rpc("authority", "call_local", "reliable")
func cl_match_reset() -> void:
	match_over = false
	match_time = 0.0
	gore.clear()
	clear_portals()
	hud.center_message("NEW MATCH", 2.0)

@rpc("authority", "call_local", "reliable")
func cl_explosion(pos: Vector3, radius: float, color: Color, label: String = "") -> void:
	var w := Weapons.by_name(label)
	fx_explosion(pos, radius, color, w.snd("explode") if w else null, w.db("explode") if w else 0.0)

## A weapon's own sound for `event` at `pos`, for everyone (melee hits, arrows landing...).
func weapon_sound(pos: Vector3, wname: String, event: String, vol := 0.0) -> void:
	if multiplayer.is_server():
		_all(&"cl_weapon_sound", [pos, wname, event, vol])
	else:
		srv_weapon_sound.rpc_id(1, pos, wname, event, vol)

@rpc("any_peer", "call_remote", "unreliable")
func srv_weapon_sound(pos: Vector3, wname: String, event: String, vol: float) -> void:
	if multiplayer.is_server():
		_all(&"cl_weapon_sound", [pos, wname, event, vol])

@rpc("authority", "call_local", "unreliable")
func cl_weapon_sound(pos: Vector3, wname: String, event: String, vol: float) -> void:
	var w := Weapons.by_name(wname)
	if w and w.snd(event):
		Sfx.play_stream(self, w.snd(event), pos, 1.0, false, vol + w.db(event))

@rpc("authority", "call_local", "unreliable")
func cl_impact(pos: Vector3, color: Color) -> void:
	fx_impact(pos, color)

# ---------------------------------------------------------------- effects

const MUZZLE_TEX := preload("res://myassets/weapons/basic guns/RetroWeaponsPack/FX/Textures/MuzzleFlash.png")

func _fx_free(n: Node, t: float) -> void:
	get_tree().create_timer(t).timeout.connect(n.queue_free)

func fx_tracer(a: Vector3, b: Vector3, col: Color, thick: bool) -> void:
	var length := a.distance_to(b)
	if length < 0.5:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var w := 0.03 if thick else 0.012
	bm.size = Vector3(w, w, minf(length, 6.0))
	bm.material = Psx.unshaded(Color(col.r, col.g, col.b, 0.8))
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx_root.add_child(mi)
	var dir := (b - a) / length
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
	mi.look_at_from_position(a + dir * minf(length, 6.0) * 0.5, b, up)
	var tw := mi.create_tween()
	tw.tween_property(mi, "global_position", b - dir * minf(length, 6.0) * 0.5, clampf(length / 250.0, 0.02, 0.15))
	tw.tween_callback(mi.queue_free)

## A straight line that hangs for a moment and fades (BFG tendrils, beams).
func fx_beam(a: Vector3, b: Vector3, col: Color, width: float = 0.05, life: float = 0.25) -> void:
	var length := a.distance_to(b)
	if length < 0.05:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, width, length)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(col.r, col.g, col.b, 0.9)
	bm.material = m
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx_root.add_child(mi)
	var up := Vector3.UP if absf((b - a).normalized().y) < 0.98 else Vector3.RIGHT
	mi.look_at_from_position((a + b) * 0.5, b, up)
	var tw := mi.create_tween()
	tw.tween_property(mi, "transparency", 1.0, life)
	tw.tween_callback(mi.queue_free)

## Railgun trail: a glowing beam with a white-hot core that hangs in the air and fades, plus a
## burst where it lands (Quake's rail).
func fx_rail(a: Vector3, b: Vector3, col: Color) -> void:
	# start a little out from the barrel: seen nearly end-on, the first bit would fill the screen
	var start := a + (b - a).normalized() * minf(0.6, a.distance_to(b) * 0.5)
	fx_beam(start, b, col, 0.045, 0.8)
	fx_beam(start, b, Color(1, 1, 1).lerp(col, 0.25), 0.015, 0.45)
	fx_impact(b, col)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 3.0
	l.omni_range = 4.0
	fx_root.add_child(l)
	l.global_position = b
	_fx_free(l, 0.15)

## Muzzle flash sprite + light at the barrel. In first person it's drawn in the view-model world.
func fx_flash(p: Vector3, col: Color, parent: Node3D = null, big := false) -> void:
	var root: Node3D = parent if parent else fx_root
	var s := Sprite3D.new()
	s.texture = MUZZLE_TEX
	s.pixel_size = (0.004 if parent == null else 0.0015) * (2.2 if big else 1.0)
	# Brightness drives the coverage (see shaders/muzzle_flash.gdshader); the texture's own
	# alpha is opaque in its dead corners and would draw a square around the shot.
	s.material_override = Psx.flash(MUZZLE_TEX, col.lightened(0.4), snappedf(randf() * TAU, PI / 4.0))
	root.add_child(s)
	s.global_position = p
	_fx_free(s, 0.12 if big else 0.05)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 4.0 if big else 2.0
	l.omni_range = 7.0 if big else 4.0
	fx_root.add_child(l)
	l.global_position = p if parent == null else (local_player.head.global_position - local_player.head.global_transform.basis.z * 0.5 if local_player else p)
	_fx_free(l, 0.12 if big else 0.05)

func fx_impact(p: Vector3, col: Color = Color(0.9, 0.85, 0.6)) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	sm.radial_segments = 6
	sm.rings = 3
	sm.material = Psx.unshaded(col)
	mi.mesh = sm
	fx_root.add_child(mi)
	mi.global_position = p
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * 2.5, 0.12)
	tw.tween_callback(mi.queue_free)
	# a ricochet now and then (a shotgun blast is one sound, not twelve)
	var now := Time.get_ticks_msec()
	if now - _impact_snd_ms > 45:
		_impact_snd_ms = now
		Sfx.play(self, "impact_metal" if randf() < 0.3 else "impact_concrete", p, randf_range(0.9, 1.15), false, -16.0)

var _impact_snd_ms := 0

func fx_explosion(p: Vector3, radius: float = 4.0, col: Color = Color(1.0, 0.55, 0.15), sound: AudioStream = null, sound_db := 0.0) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 12
	sm.rings = 6
	sm.material = Psx.unshaded(Color(col.r, col.g, col.b, 0.85))
	mi.mesh = sm
	fx_root.add_child(mi)
	mi.global_position = p
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * radius * 1.4, 0.25)
	tw.parallel().tween_property(mi, "transparency", 1.0, 0.25)
	tw.tween_callback(mi.queue_free)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 5.0
	l.omni_range = radius * 2.5
	fx_root.add_child(l)
	l.global_position = p + Vector3(0, 0.5, 0)
	_fx_free(l, 0.2)
	if sound:
		Sfx.play_stream(self, sound, p, 1.0, false, 4.0 + sound_db)
	else:
		Sfx.play(self, "boom", p, 1.0, false, 4.0)
	if local_player and local_player.head.global_position.distance_to(p) < radius * 3.0:
		local_player.add_shake(clampf(1.0 - local_player.head.global_position.distance_to(p) / (radius * 3.0), 0.0, 1.0) * 0.6)
