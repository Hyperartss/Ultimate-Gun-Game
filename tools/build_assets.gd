## Generates the project's scenes/resources from the imported assets. Not needed at runtime;
## re-run only if you want to regenerate (it overwrites the files it makes).
##   godot --headless --path . --script tools/build_assets.gd
extends SceneTree

const FP := "res://assets/weapons/fp/"
const TP := "res://assets/weapons/tp/"
const PROPS := "res://assets/weapons/props/"
const ARMS := "res://myassets/character/firstperson/arms_rig.glb"
const ARMS_CAMERA_HEIGHT := 1.743

var MAT := {}
var _pending := true

func _initialize() -> void:
	pass

# Everything runs on the first frame: bone poses and navmesh baking need a live SceneTree.
func _process(_d: float) -> bool:
	if _pending:
		_pending = false
		_materials()
		_prop_scenes()
		_weapons()
		_player()
		_simple_scenes()
		_map()
		_world()
		return true
	return false

func _save(res: Resource, path: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var err := ResourceSaver.save(res, path)
	print(("saved " if err == OK else "FAILED %d " % err) + path)

func _save_scene(root: Node, path: String) -> void:
	var ps := PackedScene.new()
	ps.pack(root)
	_save(ps, path)

func _own(n: Node, owner_node: Node) -> void:
	for c in n.get_children():
		c.owner = owner_node
		if c.scene_file_path == "":
			_own(c, owner_node)

func _instance(path: String) -> Node3D:
	return (load(path) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D

# ---------------------------------------------------------------- materials

func _materials() -> void:
	var defs := {
		"dirt": [Color(0.75, 0.72, 0.62), "dirt", 0.5], "concrete": [Color(0.62, 0.62, 0.6), "concrete", 0.5],
		"brick": [Color.WHITE, "brick", 0.5], "tile": [Color.WHITE, "tile", 0.5],
		"crate": [Color.WHITE, "crate", 1.0 / 1.4], "container_red": [Color(0.9, 0.45, 0.35), "metal", 0.5],
		"container_blue": [Color(0.45, 0.6, 0.9), "metal", 0.5], "container_green": [Color(0.5, 0.8, 0.5), "metal", 0.5],
		"barrel_blue": [Color(0.35, 0.5, 0.75), "metal", 1.5], "barrel_red": [Color(0.85, 0.2, 0.15), "metal", 1.5],
	}
	for k in defs:
		var m := StandardMaterial3D.new()
		m.albedo_color = defs[k][0]
		m.albedo_texture = load("res://textures/%s.png" % defs[k][1])
		m.uv1_triplanar = true
		# Level geometry projects from world space (seamless across boxes); the gravity gun's
		# props must project from their own origin, or the texture swims over them while carried.
		m.uv1_world_triplanar = not (k.begins_with("barrel") or k.begins_with("crate"))
		m.uv1_scale = Vector3.ONE * defs[k][2]
		m.roughness = 0.85
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_save(m, "res://materials/%s.tres" % k)
		MAT[k] = load("res://materials/%s.tres" % k)

# ---------------------------------------------------------------- physics props

func _prop_scenes() -> void:
	for spec in [["crate", 15.0, "box", "crate"], ["barrel", 20.0, "cyl", "barrel_blue"], ["explosive_barrel", 18.0, "cyl", "barrel_red"]]:
		var rb := RigidBody3D.new()
		rb.name = spec[0].capitalize().replace(" ", "")
		rb.mass = spec[1]
		rb.collision_layer = 4
		rb.collision_mask = 1 | 2 | 4
		rb.continuous_cd = true
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var mi := MeshInstance3D.new()
		mi.name = "Mesh"
		if spec[2] == "box":
			var bs := BoxShape3D.new()
			bs.size = Vector3(0.9, 0.9, 0.9)
			cs.shape = bs
			var bm := BoxMesh.new()
			bm.size = Vector3(0.9, 0.9, 0.9)
			bm.material = MAT[spec[3]]
			mi.mesh = bm
		else:
			var c := CylinderShape3D.new()
			c.radius = 0.32
			c.height = 1.0
			cs.shape = c
			var cm := CylinderMesh.new()
			cm.top_radius = 0.32
			cm.bottom_radius = 0.32
			cm.height = 1.0
			cm.material = MAT[spec[3]]
			mi.mesh = cm
		rb.add_child(cs)
		rb.add_child(mi)
		if spec[0] == "explosive_barrel":
			rb.set_meta("hp", 40.0)
			var stripe := MeshInstance3D.new()
			stripe.name = "Stripe"
			var sm := CylinderMesh.new()
			sm.top_radius = 0.33
			sm.bottom_radius = 0.33
			sm.height = 0.12
			var smat := StandardMaterial3D.new()
			smat.albedo_color = Color(1.0, 0.85, 0.1)
			sm.material = smat
			stripe.mesh = sm
			stripe.position.y = 0.2
			rb.add_child(stripe)
		_own(rb, rb)
		_save_scene(rb, "res://scenes/props/%s.tscn" % spec[0])

# ---------------------------------------------------------------- weapons

const RETRO_MAP := {
	"idle": "idle", "walk": "walk", "sprint": "sprint", "crouch_idle": "crouch_idle", "crouch_walk": "crouch_walk",
	"ads_idle": "ads_idle", "ads_walk": "ads_walk", "fire": "fire", "ads_fire": "ads_fire", "ads_in": "ads_in",
	"ads_out": "ads_out", "reload": "reload", "reload_start": "reload_start", "reload_step": "reload_step",
	"reload_end": "reload_end", "draw": "draw", "melee": "melee",
}
const ARMS_MELEE_MAP := {"idle": "knife_idle", "walk": "knife_idle", "sprint": "knife_idle", "draw": "knife_draw",
	"swing": "knife_hit_01", "swing_alt": "knife_hit_02", "lunge": "knife_hit_02", "melee": "knife_hit_01"}
const ARMS_THROW_MAP := {"idle": "knife_idle", "walk": "knife_idle", "sprint": "knife_idle", "draw": "knife_draw",
	"throw": "push_R", "melee": "jab_R"}

func _wrapper(n: String) -> Node3D:
	var root := Node3D.new()
	root.name = n
	root.set_script(load("res://scripts/weapon_model.gd"))
	return root

## Retro Weapons Pack gun: arms + gun with their own animations.
func _retro_view(gun: String) -> Node3D:
	var root := _wrapper(gun.capitalize() + "View")
	var fp := _instance(FP + "fp_%s.glb" % gun)
	fp.name = "FP"
	fp.scale = Vector3.ONE * 0.01
	fp.rotation_degrees.y = 90
	root.add_child(fp)
	fp.owner = root
	root.set_editable_instance(fp, true)
	root.anim_player = fp.get_node("AnimationPlayer")
	root.anim_map = RETRO_MAP.duplicate()
	root.muzzle = fp.find_child("Muzzle*", true, false)
	return root

## Item held by another pack's rig (gravity gun on the rifle rig, needler on the SMG rig):
## the original gun meshes are hidden and the item rides the gun's "Main" bone.
func _rig_item_view(rig: String, item: String, n: String, along: float, drop: float, scale: float) -> Node3D:
	var root := _retro_view(rig)
	root.name = n
	var fp: Node3D = root.get_node("FP")
	get_root().add_child(root)
	var ap: AnimationPlayer = root.anim_player
	ap.play("idle")
	ap.seek(0.0, true)
	var gun_skel: Skeleton3D = null
	for s in fp.find_children("*", "Skeleton3D", true, false):
		if (s as Skeleton3D).find_bone("Main") >= 0:
			gun_skel = s
	var arm_skel: Skeleton3D = null
	for s in fp.find_children("*", "Skeleton3D", true, false):
		if (s as Skeleton3D).find_bone("hand_r") >= 0:
			arm_skel = s
	# hide original gun meshes
	for mi in fp.find_children("*", "MeshInstance3D", true, false):
		if mi.get_parent() == gun_skel:
			mi.visible = false
	var main_g := gun_skel.global_transform * gun_skel.get_bone_global_pose(gun_skel.find_bone("Main"))
	var grip := (arm_skel.global_transform * arm_skel.get_bone_global_pose(arm_skel.find_bone("hand_r"))).origin
	var muzzle: Node3D = root.muzzle
	var fwd := (muzzle.global_position - grip).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	var desired := Transform3D(Basis(right, up, -fwd), grip + fwd * along - up * drop)
	var att := BoneAttachment3D.new()
	att.name = "ItemAttachment"
	att.bone_name = "Main"
	gun_skel.add_child(att)
	att.owner = root
	var it := _instance(PROPS + item + ".glb")
	it.name = "Item"
	att.add_child(it)
	it.owner = root
	# BoneAttachment follows the bone's global pose; express the item relative to it
	it.transform = (main_g.affine_inverse() * desired).scaled_local(Vector3.ONE * scale)
	var mz := Marker3D.new()
	mz.name = "Muzzle"
	mz.position = Vector3(0, 0, -0.3)
	it.add_child(mz)
	mz.owner = root
	root.muzzle = mz
	root.anim_map.erase("ads_idle")
	root.anim_map.erase("ads_walk")
	root.anim_map.erase("ads_in")
	root.anim_map.erase("ads_out")
	root.anim_map.erase("ads_fire")
	get_root().remove_child(root)
	return root

## Generic arms rig holding an item in the right hand (crowbar, sword, grenades).
func _arms_item_view(item: String, n: String, rot: Vector3, pos: Vector3, map: Dictionary, lift: float, scale: float) -> Node3D:
	var root := _wrapper(n)
	var arms := _instance(ARMS)
	arms.name = "Arms"
	arms.position = Vector3(0, -ARMS_CAMERA_HEIGHT + lift, 0)
	arms.rotation.y = PI
	root.add_child(arms)
	arms.owner = root
	root.set_editable_instance(arms, true)
	var skel: Skeleton3D = arms.find_child("Skeleton3D", true, false)
	var att := BoneAttachment3D.new()
	att.name = "HandAttachment"
	att.bone_name = "hand.R"
	skel.add_child(att)
	att.owner = root
	var it := _instance(PROPS + item + ".glb")
	it.name = "Item"
	it.rotation_degrees = rot
	it.position = pos
	it.scale = Vector3.ONE * scale
	att.add_child(it)
	it.owner = root
	root.anim_player = arms.get_node("AnimationPlayer")
	root.anim_map = map.duplicate()
	root.throwable_item = it
	root.procedural_bob = true
	var mz := Marker3D.new()
	mz.name = "Muzzle"
	it.add_child(mz)
	mz.owner = root
	root.muzzle = mz
	return root

## Third-person model on the character's right-hand socket.
func _world_model(path: String, n: String, rot: Vector3, local_offset: Vector3, scale: float = 1.0) -> Node3D:
	var root := _wrapper(n)
	var it := _instance(path)
	it.name = "Model"
	it.rotation_degrees = rot
	it.scale = Vector3.ONE * scale
	it.position = it.basis * local_offset
	root.add_child(it)
	it.owner = root
	var mz := it.find_child("Muzzle*", true, false)
	if mz == null:
		mz = Marker3D.new()
		mz.name = "Muzzle"
		mz.position = Vector3(0, 0, -0.3)
		it.add_child(mz)
		mz.owner = root
	root.muzzle = mz
	return root

func _weapons() -> void:
	var specs := [
		{"id": "pistol", "name": "Pistol", "behavior": "gun", "view": func(): return _retro_view("pistol"),
			"world": func(): return _world_model(TP + "tp_pistol.glb", "PistolWorld", Vector3(90, 0, 0), Vector3.ZERO),
			"stats": {"damage": 34.0, "fire_rate": 5.5, "automatic": false, "spread": 1.4, "magazine": 12, "recoil": 1.6, "zoom_fov": 60.0, "bot_range": 13.0, "fallback_sound": "shot", "sound_pitch": 1.3}},
		{"id": "smg", "name": "SMG", "behavior": "gun", "view": func(): return _retro_view("smg"),
			"world": func(): return _world_model(TP + "tp_smg.glb", "SMGWorld", Vector3(90, 0, 0), Vector3.ZERO),
			"stats": {"damage": 22.0, "fire_rate": 13.0, "automatic": true, "spread": 2.6, "magazine": 32, "recoil": 0.6, "max_range": 70.0, "zoom_fov": 60.0, "bot_range": 10.0, "fallback_sound": "shot", "sound_pitch": 1.25}},
		{"id": "shotgun", "name": "Pump Shotgun", "behavior": "gun", "view": func(): return _retro_view("shotgun"),
			"world": func(): return _world_model(TP + "tp_shotgun.glb", "ShotgunWorld", Vector3(90, 0, 0), Vector3.ZERO),
			"stats": {"damage": 14.0, "pellets": 9, "fire_rate": 1.1, "automatic": false, "spread": 6.0, "ads_spread_mult": 0.7, "magazine": 6, "shell_reload": true, "recoil": 5.0, "max_range": 35.0, "zoom_fov": 65.0, "bot_range": 7.0, "fallback_sound": "heavy", "sound_pitch": 0.8}},
		{"id": "assault_rifle", "name": "Assault Rifle", "behavior": "gun", "view": func(): return _retro_view("rifle"),
			"world": func(): return _world_model(TP + "tp_rifle.glb", "RifleWorld", Vector3(90, 0, 0), Vector3.ZERO),
			"stats": {"damage": 28.0, "fire_rate": 10.0, "automatic": true, "spread": 1.8, "magazine": 30, "recoil": 0.9, "zoom_fov": 50.0, "bot_range": 16.0, "fallback_sound": "shot", "sound_pitch": 1.0}},
		{"id": "needler", "name": "Needler", "behavior": "needler", "view": func(): return _rig_item_view("smg", "needler_fp", "NeedlerView", 0.16, 0.04, 0.5),
			"world": func(): return _world_model(PROPS + "needler.glb", "NeedlerWorld", Vector3(90, 0, 0), Vector3(0, -0.04, -0.1)),
			"stats": {"damage": 9.0, "fire_rate": 8.6, "automatic": true, "spread": 2.0, "magazine": 19, "reload_time": 2.4, "recoil": 0.3, "can_aim": false,
				"projectile_speed": 26.0, "homing": 3.5, "supercombine_count": 7, "supercombine_damage": 150.0, "show_tracer": false,
				"tracer_color": Color(1.0, 0.35, 0.9), "bot_range": 18.0, "fallback_sound": "laser", "sound_pitch": 1.9}},
		{"id": "gravity_gun", "name": "Gravity Gun", "behavior": "gravity", "view": func(): return _rig_item_view("rifle", "gravity_gun", "GravityGunView", 0.2, 0.05, 0.9),
			"world": func(): return _world_model(PROPS + "gravity_gun.glb", "GravityGunWorld", Vector3(90, 0, 0), Vector3(0, -0.05, -0.12)),
			"stats": {"damage": 0.0, "fire_rate": 2.0, "can_aim": false, "magazine": 0, "show_tracer": false, "tracer_color": Color(1.0, 0.6, 0.15),
				"bot_range": 15.0, "fallback_sound": "heavy", "sound_pitch": 1.6}},
		{"id": "frag_grenade", "name": "Frag Grenade", "behavior": "grenade", "hold": "throwable", "tp": "throw",
			"view": func(): return _arms_item_view("frag_grenade", "FragView", Vector3(0, 0, 0), Vector3(0, 0.06, 0.03), ARMS_THROW_MAP, 0.08, 1.0),
			"world": func(): return _world_model(PROPS + "frag_grenade.glb", "FragWorld", Vector3(0, 0, 0), Vector3(0, 0.05, 0)),
			"stats": {"fire_rate": 1.1, "can_aim": false, "magazine": 0, "projectile_speed": 17.0, "fuse_time": 1.8, "max_fuse": 4.0, "splash_radius": 5.5, "splash_damage": 180.0,
				"show_tracer": false, "bot_range": 15.0, "fallback_sound": "swing", "sound_pitch": 1.0}},
		{"id": "plasma_grenade", "name": "Plasma Grenade", "behavior": "grenade", "hold": "throwable", "tp": "throw",
			"view": func(): return _arms_item_view("plasma_grenade", "PlasmaView", Vector3(0, 0, 0), Vector3(0, 0.06, 0.03), ARMS_THROW_MAP, 0.08, 0.75),
			"world": func(): return _world_model(PROPS + "plasma_grenade.glb", "PlasmaWorld", Vector3(0, 0, 0), Vector3(0, 0.05, 0)),
			"stats": {"fire_rate": 1.1, "can_aim": false, "magazine": 0, "projectile_speed": 16.0, "fuse_time": 2.5, "max_fuse": 4.5, "sticky": true, "splash_radius": 4.5, "splash_damage": 200.0,
				"show_tracer": false, "bot_range": 14.0, "fallback_sound": "swing", "sound_pitch": 0.9}},
		{"id": "crowbar", "name": "Crowbar", "behavior": "melee", "hold": "melee", "tp": "melee_hook",
			"view": func(): return _arms_item_view("crowbar", "CrowbarView", Vector3(90, 0, 0), Vector3(0, 0.35, 0), ARMS_MELEE_MAP, 0.08, 1.0),
			"world": func(): return _world_model(PROPS + "crowbar.glb", "CrowbarWorld", Vector3(90, 0, 0), Vector3(0, 0, -0.33)),
			"stats": {"damage": 25.0, "fire_rate": 2.5, "can_aim": false, "magazine": 0, "melee_range": 2.0, "show_tracer": false, "bot_range": 1.5, "fallback_sound": "swing", "sound_pitch": 1.0}},
		{"id": "energy_sword", "name": "Energy Sword", "behavior": "melee", "hold": "melee", "tp": "sword_attack",
			"view": func(): return _arms_item_view("energy_sword", "EnergySwordView", Vector3(-90, 0, 0), Vector3(0, 0.3, 0), ARMS_MELEE_MAP, 0.08, 1.0),
			"world": func(): return _world_model(PROPS + "energy_sword.glb", "EnergySwordWorld", Vector3(90, 0, 0), Vector3.ZERO),
			"stats": {"damage": 200.0, "fire_rate": 1.4, "can_aim": false, "magazine": 0, "melee_range": 2.2, "lunge_range": 6.0, "battery_per_lunge": 10.0,
				"show_tracer": false, "tracer_color": Color(0.3, 0.7, 1.0), "bot_range": 1.5, "fallback_sound": "swing", "sound_pitch": 0.7}},
	]
	var ladder := WeaponLadder.new()
	var arr: Array[WeaponData] = []
	for s in specs:
		var view_path := "res://weapons/models/%s_view.tscn" % s["id"]
		var world_path := "res://weapons/models/%s_world.tscn" % s["id"]
		var v: Node3D = s["view"].call()
		_own_keep(v)
		_save_scene(v, view_path)
		var w: Node3D = s["world"].call()
		_own_keep(w)
		_save_scene(w, world_path)
		var d := WeaponData.new()
		d.display_name = s["name"]
		d.behavior = s["behavior"]
		d.hold_pose = s.get("hold", "gun")
		d.tp_attack_action = s.get("tp", "shoot")
		d.view_model = load(view_path)
		d.world_model = load(world_path)
		for k in s["stats"]:
			d.set(k, s["stats"][k])
		var data_path := "res://weapons/data/%s.tres" % s["id"]
		_save(d, data_path)
		arr.append(load(data_path))
	ladder.weapons = arr
	_save(ladder, "res://weapons/gun_game_ladder.tres")

## Sets owner on generated (non-instanced) nodes only, keeping instance internals intact.
func _own_keep(root: Node) -> void:
	for c in root.find_children("*", "", true, false):
		if c.owner == null:
			c.owner = root

# ---------------------------------------------------------------- player

func _player() -> void:
	var root := CharacterBody3D.new()
	root.name = "Player"
	root.set_script(load("res://scripts/player.gd"))
	root.collision_layer = 2
	root.collision_mask = 1 | 4
	root.floor_max_angle = deg_to_rad(46)
	root.floor_snap_length = 0.4
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	root.add_child(cs)
	var model_root := Node3D.new()
	model_root.name = "ModelRoot"
	root.add_child(model_root)
	var head := Node3D.new()
	head.name = "Head"
	head.position.y = 1.6
	root.add_child(head)
	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.fov = 80
	cam.near = 0.05
	cam.far = 1000
	cam.cull_mask = 1
	head.add_child(cam)
	var tag := Label3D.new()
	tag.name = "NameTag"
	tag.text = "Player"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.pixel_size = 0.004
	tag.font_size = 48
	tag.outline_size = 12
	tag.position.y = 2.1
	tag.no_depth_test = false
	root.add_child(tag)
	var nav := NavigationAgent3D.new()
	nav.name = "NavigationAgent3D"
	nav.path_desired_distance = 0.8
	nav.target_desired_distance = 1.0
	nav.radius = 0.45
	nav.height = 1.8
	nav.path_max_distance = 4.0
	root.add_child(nav)
	_own(root, root)
	_save_scene(root, "res://scenes/player/player.tscn")

func _simple_scenes() -> void:
	var c := Control.new()
	c.name = "Customize"
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.set_script(load("res://scripts/customize.gd"))
	_save_scene(c, "res://scenes/customize.tscn")
	var e := Node3D.new()
	e.name = "MapEditor"
	e.set_script(load("res://scripts/map_editor.gd"))
	_save_scene(e, "res://scenes/map_editor.tscn")
	var ae := Node.new()
	ae.name = "AnimEditor"
	ae.set_script(load("res://scripts/anim_editor.gd"))
	_save_scene(ae, "res://scenes/anim_editor.tscn")
	var m := Control.new()
	m.name = "Menu"
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.set_script(load("res://scripts/menu.gd"))
	_save_scene(m, "res://scenes/menu.tscn")

# ---------------------------------------------------------------- map

func _bb(parent: Node, n: String, center: Vector3, size: Vector3, mat_key: String, rot: Vector3 = Vector3.ZERO) -> Node3D:
	var b := StaticBody3D.new()
	b.set_script(load("res://scripts/blockout_box.gd"))
	b.name = n
	b.position = center
	b.rotation = rot
	parent.add_child(b)
	b.size = size
	b.material = MAT[mat_key]
	return b

func _group(parent: Node, n: String) -> Node3D:
	var g := Node3D.new()
	g.name = n
	parent.add_child(g)
	return g

func _ramp(parent: Node, n: String, low: Vector3, high: Vector3, width: float, mat_key: String) -> void:
	var thick := 0.4
	var dir := high - low
	var fwd := dir.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	var b := _bb(parent, n, Vector3.ZERO, Vector3(width, thick, dir.length() + 0.4), mat_key)
	b.transform = Transform3D(Basis(right, up, -fwd), (low + high) * 0.5 - up * thick * 0.5)

func _map() -> void:
	var root := Node3D.new()
	root.name = "TestYard"
	root.set_meta("spawn_mode", "placed")
	root.set_meta("kill_height", -30.0)
	get_root().add_child(root)

	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.25, 0.45, 0.75)
	sm.sky_horizon_color = Color(0.68, 0.76, 0.85)
	sm.ground_bottom_color = Color(0.25, 0.22, 0.18)
	sm.ground_horizon_color = Color(0.68, 0.76, 0.85)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.85
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.76, 0.85)
	env.fog_density = 0.004
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(35), 0)
	sun.light_energy = 0.9
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 80.0
	root.add_child(sun)
	var spec := Camera3D.new()
	spec.name = "SpectatorCamera"
	spec.position = Vector3(0, 22, 34)
	spec.rotation = Vector3(deg_to_rad(-35), 0, 0)
	root.add_child(spec)

	var region := NavigationRegion3D.new()
	region.name = "NavigationRegion3D"
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 40.0
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	region.navigation_mesh = nm
	root.add_child(region)

	var geo := _group(region, "Geometry")
	_bb(_group(geo, "Ground"), "Ground", Vector3(0, -0.5, 0), Vector3(66, 1, 66), "dirt")
	var walls := _group(geo, "PerimeterWalls")
	_bb(walls, "WallNorth", Vector3(0, 2.5, -32.5), Vector3(66, 5, 1), "brick")
	_bb(walls, "WallSouth", Vector3(0, 2.5, 32.5), Vector3(66, 5, 1), "brick")
	_bb(walls, "WallWest", Vector3(-32.5, 2.5, 0), Vector3(1, 5, 66), "brick")
	_bb(walls, "WallEast", Vector3(32.5, 2.5, 0), Vector3(1, 5, 66), "brick")
	var bld := _group(geo, "Building")
	_bb(bld, "Floor", Vector3(0, 0.02, 0), Vector3(13.5, 0.04, 13.5), "tile")
	for s in [-1.0, 1.0]:
		var side := "S" if s > 0 else "N"
		_bb(bld, "Wall%s_A" % side, Vector3(-4.25, 1.75, 7.0 * s), Vector3(5.5, 3.5, 0.5), "concrete")
		_bb(bld, "Wall%s_B" % side, Vector3(4.25, 1.75, 7.0 * s), Vector3(5.5, 3.5, 0.5), "concrete")
		_bb(bld, "Lintel%s" % side, Vector3(0, 3.0, 7.0 * s), Vector3(3.0, 1.0, 0.5), "concrete")
		side = "E" if s > 0 else "W"
		_bb(bld, "Wall%s_A" % side, Vector3(7.0 * s, 1.75, -4.25), Vector3(0.5, 3.5, 5.5), "concrete")
		_bb(bld, "Wall%s_B" % side, Vector3(7.0 * s, 1.75, 4.25), Vector3(0.5, 3.5, 5.5), "concrete")
		_bb(bld, "Lintel%s" % side, Vector3(7.0 * s, 3.0, 0), Vector3(0.5, 1.0, 3.0), "concrete")
	_bb(bld, "Roof", Vector3(0, 3.7, 0), Vector3(14.5, 0.4, 14.5), "concrete")
	_bb(bld, "RoofCoverN", Vector3(-4.0, 4.4, -7.0), Vector3(6, 1, 0.4), "concrete")
	_bb(bld, "RoofCoverS", Vector3(4.0, 4.4, 7.0), Vector3(6, 1, 0.4), "concrete")
	_bb(bld, "RoofCoverW", Vector3(-7.0, 4.4, 3.5), Vector3(0.4, 1, 6), "concrete")
	_bb(bld, "InsideWall", Vector3(3.5, 0.6, 3.0), Vector3(3.0, 1.2, 0.6), "brick")
	_bb(bld, "RampLanding", Vector3(8.75, 3.7, -6.25), Vector3(3, 0.4, 2.6), "concrete")
	_bb(bld, "LandingPost", Vector3(8.75, 1.75, -6.25), Vector3(0.5, 3.5, 0.5), "concrete")
	_ramp(bld, "RoofRamp", Vector3(8.75, 0.0, 5.0), Vector3(8.75, 3.9, -5.0), 3.0, "concrete")
	for s in [-1.0, 1.0]:
		var nest := _group(geo, "SniperNestWest" if s < 0 else "SniperNestEast")
		var x: float = 26.0 * s
		_bb(nest, "Platform", Vector3(x, 2.5, 0), Vector3(6, 0.4, 8), "concrete")
		var pi := 0
		for px in [-2.5, 2.5]:
			for pz in [-3.5, 3.5]:
				_bb(nest, "Post%d" % pi, Vector3(x + px, 1.15, pz), Vector3(0.5, 2.3, 0.5), "concrete")
				pi += 1
		_bb(nest, "Parapet", Vector3(x - 2.8 * s, 3.2, 0), Vector3(0.4, 1.0, 4.0), "brick")
		_ramp(nest, "Ramp", Vector3(x, 0.0, 11.0 * s), Vector3(x, 2.7, 4.0 * s), 3.0, "concrete")
	var cont := _group(geo, "Containers")
	_bb(cont, "ContainerA", Vector3(-18, 1.3, -14), Vector3(6, 2.6, 2.5), "container_red")
	_bb(cont, "ContainerB", Vector3(-18, 1.3, -11.4), Vector3(6, 2.6, 2.5), "container_blue")
	_bb(cont, "ContainerC", Vector3(-18, 3.9, -12.7), Vector3(6, 2.6, 2.5), "container_green")
	_bb(cont, "ContainerD", Vector3(18, 1.3, 16), Vector3(2.5, 2.6, 6), "container_blue")
	_bb(cont, "ContainerE", Vector3(19, 1.3, -20), Vector3(6, 2.6, 2.5), "container_green")
	_bb(cont, "ContainerF", Vector3(-16, 1.3, 19), Vector3(6, 2.6, 2.5), "container_red", Vector3(0, deg_to_rad(30), 0))
	var cover := _group(geo, "Cover")
	_bb(cover, "LowWallN", Vector3(0, 0.6, -15), Vector3(8, 1.2, 0.6), "brick")
	_bb(cover, "LowWallS", Vector3(0, 0.6, 15), Vector3(8, 1.2, 0.6), "brick")
	_bb(cover, "LowWallW", Vector3(-15, 0.6, 0), Vector3(0.6, 1.2, 8), "brick")
	_bb(cover, "LowWallE", Vector3(17, 0.6, 0), Vector3(0.6, 1.2, 8), "brick")
	var pls := [Vector3(-12, 2.0, -26), Vector3(12, 2.0, 26), Vector3(20, 2.0, 8), Vector3(-20, 2.0, -8)]
	for i in pls.size():
		_bb(cover, "Pillar%d" % (i + 1), pls[i], Vector3(1.2, 4.0, 1.2), "concrete")
	var stat := _group(geo, "StaticCrates")
	var cp := [Vector3(-10, 0.7, -20), Vector3(-8.6, 0.7, -20), Vector3(-9.3, 2.1, -20), Vector3(4, 0.7, 20),
		Vector3(5.4, 0.7, 20), Vector3(4.7, 2.1, 20), Vector3(-24, 0.7, 26), Vector3(25, 0.7, -27)]
	for i in cp.size():
		_bb(stat, "Crate%02d" % (i + 1), cp[i], Vector3(1.4, 1.4, 1.4), "crate")

	region.bake_navigation_mesh(false)
	print("navmesh polygons: ", nm.get_polygon_count())

	var spawns := _group(root, "SpawnPoints")
	var sp := [Vector3(-28, 0.1, -28), Vector3(0, 0.1, -29), Vector3(28, 0.1, -29), Vector3(-28, 0.1, 29), Vector3(0, 0.1, 29),
		Vector3(28, 0.1, 29), Vector3(-29, 0.1, -14), Vector3(29, 0.1, 14), Vector3(-21, 0.1, 10), Vector3(21, 0.1, -9),
		Vector3(3, 0.1, 3), Vector3(-10, 0.1, -9), Vector3(10, 0.1, 11), Vector3(-29, 0.1, 18), Vector3(29, 0.1, -16)]
	for i in sp.size():
		var m := Marker3D.new()
		m.name = "Spawn%02d" % (i + 1)
		m.position = sp[i]
		m.gizmo_extents = 0.6
		spawns.add_child(m)
		m.add_to_group("spawn_point", true)
	var patrol := _group(root, "PatrolPoints")
	var pp := [Vector3(0, 4.0, -3), Vector3(-26, 2.8, 0), Vector3(26, 2.8, 0), Vector3(0, 0.1, -10), Vector3(0, 0.1, 10),
		Vector3(-3, 0.1, 3), Vector3(10, 0.1, -16), Vector3(-20, 0.1, -20), Vector3(20, 0.1, 20), Vector3(-22, 0.1, 22), Vector3(22, 0.1, -24)]
	for i in pp.size():
		var m := Marker3D.new()
		m.name = "Patrol%02d" % (i + 1)
		m.position = pp[i]
		patrol.add_child(m)
		m.add_to_group("patrol_point", true)
	var props := _group(root, "PhysicsProps")
	var pr := [["crate", Vector3(12, 0.5, -12)], ["crate", Vector3(14, 0.5, 4)], ["crate", Vector3(-13, 0.5, 4)], ["crate", Vector3(-13, 0.5, 5.2)],
		["crate", Vector3(0, 0.5, -24)], ["crate", Vector3(-24, 0.5, -5)], ["crate", Vector3(12, 0.5, 24)], ["crate", Vector3(-6, 0.5, 12)],
		["crate", Vector3(-3.5, 0.5, -3.5)], ["crate", Vector3(0, 4.4, 0)],
		["barrel", Vector3(6, 0.55, -8)], ["barrel", Vector3(-8, 0.55, 8)], ["barrel", Vector3(22, 0.55, 4)], ["barrel", Vector3(-22, 0.55, -2)],
		["explosive_barrel", Vector3(-5, 0.55, -12)], ["explosive_barrel", Vector3(9, 0.55, 14)], ["explosive_barrel", Vector3(-17, 0.55, -9)],
		["explosive_barrel", Vector3(16, 0.55, -18)], ["explosive_barrel", Vector3(3, 0.55, -3)], ["explosive_barrel", Vector3(-26, 3.3, 2)]]
	for i in pr.size():
		var m := Marker3D.new()
		m.name = "%s%02d" % [String(pr[i][0]).capitalize().replace(" ", ""), i + 1]
		m.position = pr[i][1]
		m.set_meta("prop", pr[i][0])
		props.add_child(m)
		m.add_to_group("physics_prop", true)
	_own(root, root)
	# test_yard was removed from the game; the builder stays for the props it exercises but no
	# longer writes that scene.
	# _save_scene(root, "res://scenes/maps/test_yard.tscn")
	root.queue_free()

func _world() -> void:
	var root := Node3D.new()
	root.name = "World"
	root.set_script(load("res://scripts/world.gd"))
	for n in ["MapSlot", "Entities", "FX"]:
		var c := Node3D.new()
		c.name = n
		root.add_child(c)
	var props := Node3D.new()
	props.name = "Props"
	props.set_script(load("res://scripts/props.gd"))
	root.add_child(props)
	var proj := Node3D.new()
	proj.name = "Projectiles"
	proj.set_script(load("res://scripts/projectiles.gd"))
	root.add_child(proj)
	var cam := Camera3D.new()
	cam.name = "SpectatorCamera"
	cam.position = Vector3(0, 22, 34)
	cam.rotation = Vector3(deg_to_rad(-35), 0, 0)
	root.add_child(cam)
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	hud.set_script(load("res://scripts/hud.gd"))
	root.add_child(hud)
	_own(root, root)
	_save_scene(root, "res://scenes/world.tscn")
