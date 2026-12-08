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
		# Half-Life medkit pickup (assets/items/Medkit), lying flat
		PsxBake.bake("medkit", "res://assets/items/Medkit/w_medkit.dae", {"width": 0.42})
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
			bs.size = Vector3(1.1, 1.1, 1.1)
			cs.shape = bs
			var bm := BoxMesh.new()
			bm.size = Vector3(1.1, 1.1, 1.1)
			bm.material = MAT[spec[3]]
			mi.mesh = bm
		else:
			var c := CylinderShape3D.new()
			c.radius = 0.36
			c.height = 1.15
			cs.shape = c
			var cm := CylinderMesh.new()
			cm.top_radius = 0.36
			cm.bottom_radius = 0.36
			cm.height = 1.15
			cm.material = MAT[spec[3]]
			mi.mesh = cm
		rb.add_child(cs)
		rb.add_child(mi)
		if spec[0] == "explosive_barrel":
			rb.set_meta("hp", 40.0)
			var stripe := MeshInstance3D.new()
			stripe.name = "Stripe"
			var sm := CylinderMesh.new()
			sm.top_radius = 0.37
			sm.bottom_radius = 0.37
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

## Grip marker basis. Marker -Z = the way the knuckles point, +X = the way the palm faces
## (see HandIK). Described by where the palm faces and where the thumb points along the handle.
static func _grip_basis(palm: Vector3, thumb: Vector3, right: bool) -> Basis:
	var x := palm.normalized()
	var t := (thumb - x * thumb.dot(x)).normalized()
	var point := x.cross(t) if right else t.cross(x)
	var z := -point
	return Basis(x, z.cross(x), z)

static func _tilt_thumb(deg: float) -> Vector3:
	# thumb up the handle, leaning forward at the top by `deg` (pistol grips rake back)
	return Vector3(0, cos(deg_to_rad(deg)), -sin(deg_to_rad(deg)))

func _marker(parent: Node3D, owner_node: Node, n: String, pos: Vector3, b: Basis, meta: Dictionary = {}) -> Marker3D:
	var m := Marker3D.new()
	m.name = n
	m.transform = Transform3D(b, pos)
	for k in meta:
		m.set_meta(k, meta[k])
	parent.add_child(m)
	return m

## A weapon model in the canonical frame every hold uses: barrel along -Z, up +Y, origin = the
## centre of the right fist on the main grip. Carries GripR, GripL (two-handed), Muzzle.
## it: {path | build (Callable -> Node3D), rot, grip (point in the raw model), scale,
##      thumb (main grip), left: {pos, palm, thumb, curl}, muzzle, curl, thumb_curl}
func _canon_item(it: Dictionary, owner_node: Node) -> Node3D:
	var item := Node3D.new()
	item.name = "Item"
	var model: Node3D
	if it.has("build"):
		model = it["build"].call()
		model.name = "Model"
		item.add_child(model)
	else:
		model = _instance(it["path"])
		model.name = "Model"
		item.add_child(model)
	var sc: float = it.get("scale", 1.0)
	model.rotation_degrees = it.get("rot", Vector3.ZERO)
	model.scale = Vector3.ONE * sc
	model.position = -(model.basis * (it.get("grip", Vector3.ZERO) as Vector3))
	_marker(item, owner_node, "GripR", Vector3.ZERO,
		_grip_basis(Vector3(-1, 0, 0), it.get("thumb", Vector3.UP), true),
		{"curl": it.get("curl", 0.9), "thumb": it.get("thumb_curl", 0.65)})
	if it.has("left"):
		var l: Dictionary = it["left"]
		_marker(item, owner_node, "GripL", (l["pos"] as Vector3) * sc, _grip_basis(l.get("palm", Vector3(0, 1, 0)), l.get("thumb", Vector3(0, 0, -1)), false),
			{"curl": l.get("curl", 0.75), "thumb": l.get("thumb_curl", 0.5)})
	var mz_pos: Vector3 = it.get("muzzle", Vector3(0, 0.05, -0.3))
	_marker(item, owner_node, "Muzzle", mz_pos * sc, Basis())
	return item

## Third-person model: the canonical item under a WeaponModel root (the character's hold places it).
func _canon_world(it: Dictionary, n: String) -> Node3D:
	var root := _wrapper(n)
	var item := _canon_item(it, root)
	# how it is carried in third person (a crowbar rests angled up), turning about the grip
	item.rotation_degrees = it.get("tp_rot", Vector3.ZERO)
	root.add_child(item)
	root.muzzle = item.get_node("Muzzle")
	root.default_tp_keys = _tp_keys()
	return root

## Third-person melee from the same poses as first person: the fist path is re-centred on the
## character's melee hold point (right hip, see CharacterModel.HOLD_OFFSETS) and exaggerated a
## little so it reads from a distance. Keys: hold_melee (idle), sword_attack / melee_hook /
## punch (swing), block.
func _melee_world(it: Dictionary, n: String, pose_set: Array, attack := "sword_attack") -> Node3D:
	var root := _canon_world(it, n)
	var idle: Array = pose_set[0]
	var P: Dictionary = pose_set[1]
	var t_inv := Basis.from_euler(_rad3(it.get("tp_rot", Vector3.ZERO))).inverse()
	var home := Vector3(0.0, 0.08, 0.02)
	var conv := func(rows: Array) -> Array:
		var out := []
		for r in rows:
			var p: Vector3 = home + ((r[1] as Vector3) - (idle[0] as Vector3)) * 1.5
			out.append([r[0], p, _deg(_pb(r[2], r[3]) * t_inv)])
		return _k(out)
	var keys := _tp_keys()
	keys["hold_melee"] = conv.call([[0.0] + idle])
	keys[attack] = conv.call(P["swing"])
	keys["punch"] = conv.call(P["swing_alt"] if P.has("swing_alt") else P["swing"])
	if P.has("block"):
		keys["block"] = conv.call(P["block"])
	root.default_tp_keys = keys
	return root

static func _rad3(v: Vector3) -> Vector3:
	return Vector3(deg_to_rad(v.x), deg_to_rad(v.y), deg_to_rad(v.z))

## Built-in third-person animations (the weapon moves in the aim frame, the arms follow it).
static func _tp_keys() -> Dictionary:
	var z := Vector3.ZERO
	var swing := _k([[0.0, z, z], [0.13, Vector3(0.05, 0.28, 0.12), Vector3(42, 0, -20)],
		[0.3, Vector3(-0.38, -0.12, -0.28), Vector3(-72, 42, 40)], [0.62, z, z]])
	return {
		"shoot": _k([[0.0, z, z], [0.04, Vector3(0, 0.012, 0.05), Vector3(7, 0, 0)], [0.16, z, z]]),
		"reload": _k([[0.0, z, z], [0.3, Vector3(-0.06, -0.13, 0.06), Vector3(-25, 0, 30)],
			[1.0, Vector3(-0.06, -0.14, 0.06), Vector3(-28, 0, 32)], [1.3, z, z]]),
		"punch": _k([[0.0, z, z], [0.1, Vector3(-0.06, 0.06, -0.24), Vector3(15, 20, 0)], [0.36, z, z]]),
		"sword_attack": swing,
		"melee_hook": swing,
		"throw": _k([[0.0, z, z], [0.2, Vector3(0.05, 0.36, 0.26), Vector3(-60, 0, 0)],
			[0.36, Vector3(0.0, 0.2, -0.42), Vector3(30, 0, 0)], [0.62, z, z]]),
		"chainsaw": _saw_keys(0.08),
		"block": _k([[0.0, Vector3(-0.22, 0.22, 0.05), Vector3(10, 30, 75)]]),
		"charge_hold": _k([[0.0, Vector3(0, 0.02, 0.1), Vector3(0, 0, 0)]]),
	}

## Chainsaw: shove forward and judder while the blade bites.
static func _saw_keys(amp: float) -> Array:
	var rows := [[0.0, Vector3.ZERO, Vector3.ZERO], [0.1, Vector3(0, -0.02, -amp * 1.5), Vector3(-6, 0, 0)]]
	for i in 8:
		var t := 0.14 + i * 0.05
		rows.append([t, Vector3(0.012 * (1 if i % 2 == 0 else -1), -0.02, -amp * 2.0), Vector3(-6 + (3 if i % 2 == 0 else -3), 0, 0)])
	rows.append([0.75, Vector3.ZERO, Vector3.ZERO])
	return _k(rows)

## First-person view for weapons without their own arm animations: the first-person arms rig with
## its hands solved onto the item's grips (HandIK). `anchor` = where the right fist sits in camera
## space; `aim` = the weapon's rotation there (deg). Actions are keyframed on the holder, so the
## hands always move with the weapon.
func _ik_view(it: Dictionary, n: String, anchor: Vector3, aim: Vector3, keys: Dictionary, lift := 0.06, left: Dictionary = {}) -> Node3D:
	var root := _wrapper(n)
	var arms := _instance(ARMS)
	arms.name = "Arms"
	arms.position = Vector3(0, -ARMS_CAMERA_HEIGHT + lift - 0.19, -0.01)   # shoulders low, just behind the eye
	arms.rotation.y = PI
	root.add_child(arms)
	arms.owner = root
	var holder := Node3D.new()
	holder.name = "Holder"
	holder.position = anchor
	holder.rotation_degrees = aim
	root.add_child(holder)
	var item := _canon_item(it, root)
	holder.add_child(item)
	var rest := _marker(root, root, "LeftRest", Vector3(-0.26, -0.85, 0.05),
		_grip_basis(Vector3(1, 0, 0), Vector3(0, 0, -1), false))
	root.ik_rig = "fparms"
	root.arms_skin = load(ARMS_SKIN)
	root.ik_holder = holder
	root.ik_left_rest = rest
	root.anim_player = arms.get_node("AnimationPlayer")
	root.anim_map = {"idle": "rest", "walk": "rest", "sprint": "rest", "crouch_idle": "rest", "crouch_walk": "rest"}
	root.default_keys = keys
	root.left_keys = left
	root.throwable_item = item
	root.procedural_bob = not keys.has("walk")   # sampled walk keys replace the generic bob
	root.muzzle = item.get_node("Muzzle")
	return root

# ---------------------------------------------------------------- reference motion
# The hand-made clips in your arms packs are the reference for the custom weapons' keyframes.
# _ref_keys samples a clip bone (the Retro pack gun's "Main" bone = the gun in the right hand, or
# the arms rig's right hand for the knife clips) and turns its motion relative to the idle pose
# into Holder keys: the custom weapon moves the way the pack's gun / knife moves, and HandIK keeps
# your own arms on it. Nothing is played from the packs at runtime.

## Weapons that may still kill with one body hit (WeaponData.body_one_shot): shotguns up close
## and explosives. Every other gun needs a headshot for that, and two to the body.
## Weapons whose body shots can kill outright (everything else needs a headshot for that).
## The pump and the flak cannon take two; the super shotgun only one-shots up close.
const BODY_ONE_SHOT := ["super_shotgun", "rocket_launcher", "bfg", "noisy_cricket"]
const ONE_SHOT_RANGE := {"super_shotgun": 7.0}

## Doom / Quake guns sit dead centre at the bottom of the screen, like in those games.
const CENTER_ANCHOR := Vector3(0.0, -0.3, -0.42)

## Recorded sounds (res://audio/game, cut from your packs in audio/): [fire, reload, pitch].
## Weapons not listed keep their procedural / per-game synth sound.
const WEAPON_SOUNDS := {
	"pistol": ["shot_9mm", "reload_pistol"], "smg": ["shot_9mm", "reload_ar", 1.12],
	"shotgun": ["shot_20g", "shell_load"], "assault_rifle": ["shot_556", "reload_ar"],
	"awp": ["shot_308", "bolt"], "golden_gun": ["shot_22", "reload_break", 0.9],
	"super_shotgun": ["shot_20g", "reload_break", 0.85], "pulse_rifle": ["shot_556", "reload_ar", 1.18],
	"lancer": ["shot_762", "reload_ak"], "dl44": ["scifi_shot1", "charging_handle", 1.1],
	"ray_gun": ["scifi_shot2", "charging_handle"], "railgun": ["energy_burst", "charging_handle", 1.25],
	"flak_cannon": ["shot_20g", "pump", 0.7], "noisy_cricket": ["energy_burst", "", 1.5],
	"rocket_launcher": ["", "pump", 1.0],
}

## The user's own weapon sounds (myassets/sounds), by weapon and moment. "fire" / "reload" replace
## the stock ones above; every other moment goes into WeaponData.sounds (see weapon_data.gd for
## what each one is). Numbers are marks in seconds (the Proton Pack's beam loop).
const SND := "res://myassets/sounds/"
const SOUNDS := {
	"awp": {"fire": "awpshoot.wav", "reload": "awp_reload.wav", "bolt": "awp_loadchamber.wav"},
	"bfg": {"fire": "BFG-shoot.wav", "explode": "BFG explode.wav"},
	"bow": {"fire": "bowshoot.ogg", "impact": "bowhit.ogg"},
	"crowbar": {"miss": "crowbar_miss.wav", "hit": "crowbar_hitperson.wav", "hit_object": "browbar_hitobject.wav"},
	"buster_sword": {"miss": "busterswordhit.wav"},   # a slash: plays on every swing
	"dl44": {"fire": "dl44shoot.WAV"},
	"energy_sword": {"hit": "ENERGYSWORDhit.wav", "miss": "energyswordmiss.wav", "loop": "energyswordloop.wav"},
	"flak_cannon": {"fire": "FlakCannon_shoot.ogg", "reload": "FlakCannon_reload.ogg"},
	"gravity_gun": {"grab": "gavitygun_pickup.wav", "hold_loop": "gavitygun_hold_loop.wav", "drop": "gravitygun_drop.wav",
		"launch": "gravitygun_launch.wav", "dry": "gravitygun_missproporgrabnothing.wav"},
	"golden_gun": {"fire": "goldengunshoot.wav", "reload": "goldengunreload.wav"},
	"lancer": {"fire": "lancer_shoot.ogg", "saw": "lancer_chainsawrev.ogg"},
	"lightsaber": {"draw": "lightsbaeractivate.wav", "loop": "lightsaberloop.wav", "miss": "lighsabermiss.wav", "block": "lightsaberblock.wav"},
	"fire_flower": {"fire": "mario_fireball.wav"},
	"master_sword": {"miss": "master swordhit.wav", "beam": "master swordflashprojectile.wav"},   # every swing
	"mega_buster": {"fire": "MegaBuster_shoot.wav", "fire_big": "megabuster_shootlarge.wav", "charge_low": "megabuster_chargelow.wav",
		"charge_high": "megabuster_chargehigh.wav", "charge_full": "megabuster_fullcharge.wav"},
	"needler": {"fire": "needler_shoot.wav", "reload": "needle_reload.wav", "explode": "needler_explode.wav"},
	"portal_gun": {"fire_blue": "portalgun_shoot_blue.wav", "fire_orange": "portalgun_shoot_orange.wav", "open_blue": "portal_openblue.wav",
		"open_orange": "portal_openorange.wav", "close": "portal_close.wav", "portal_loop": "portal_ambient_loop.wav"},
	"proton_pack": {"fire_loop": "proton-pack-shoot with ending.mp3", "beam_from": 1.3, "beam_to": 9.0, "beam_end": 10.3,
		"reload": "proton-pack-reload.mp3"},
	"railgun": {"fire": "railgunshoot.wav", "loop": "railgun_hum.wav"},
	"ray_gun": {"fire": "raygunshoot.mp3", "reload": "raygunreload.mp3"},
	"rocket_launcher": {"fire": "rocketlaunchershoot.WAV", "reload": "rocketlauncherreload.wav"},
	"super_shotgun": {"fire": "supershotgun_shoot.wav", "reload_open": "supershotgun open.wav", "reload_load": "supershotgun load.wav",
		"reload_close": "supershotgun close.wav"},
	"wand": {"fire": "wandshoot.ogg", "impact": "wand_hit.ogg"},
	"zapper": {"fire": "zappershoot.wav"},
}

## How loud each of those files is, evened out: dB added when it plays (measured with ffmpeg:
## gunshots to about -13 dB mean, other one-shots -16, hums -20; boosts stop 3 dB past the peak).
const SOUND_DB := {
	"BFG explode.wav": 0.4, "BFG-shoot.wav": -0.2, "ENERGYSWORDhit.wav": -2.8, "FlakCannon_reload.ogg": -8.4,
	"FlakCannon_shoot.ogg": -2.0, "MegaBuster_shoot.wav": 11.9, "awp_loadchamber.wav": 6.4, "awp_reload.wav": 5.2,
	"awpshoot.wav": -6.6, "bowhit.ogg": 3.0, "bowshoot.ogg": 3.1, "browbar_hitobject.wav": -6.1,
	"busterswordhit.wav": 11.2, "crowbar_hitperson.wav": -7.6, "crowbar_miss.wav": 6.8, "dl44shoot.WAV": 3.2,
	"energyswordloop.wav": 12.0, "energyswordmiss.wav": 11.0, "gavitygun_hold_loop.wav": -4.3, "gavitygun_pickup.wav": 1.3,
	"goldengunreload.wav": 7.9, "goldengunshoot.wav": 2.2, "gravitygun_drop.wav": 0.8, "gravitygun_launch.wav": -0.8,
	"gravitygun_missproporgrabnothing.wav": -5.5, "lancer_chainsawrev.ogg": -4.5, "lancer_shoot.ogg": -2.4,
	"lighsabermiss.wav": -6.9, "lightsaberblock.wav": -2.4, "lightsaberloop.wav": -3.6, "lightsbaeractivate.wav": 2.2,
	"mario_fireball.wav": 9.4, "master swordflashprojectile.wav": 12.0, "master swordhit.wav": 10.2,
	"megabuster_chargehigh.wav": 7.1, "megabuster_chargelow.wav": 9.6, "megabuster_fullcharge.wav": 4.7,
	"megabuster_shootlarge.wav": 9.1, "needle_reload.wav": 3.7, "needler_explode.wav": 8.3, "needler_shoot.wav": 4.5,
	"portal_ambient_loop.wav": -5.3, "portal_close.wav": 4.6, "portal_openblue.wav": 5.9, "portal_openorange.wav": 2.4,
	"portalgun_shoot_blue.wav": 3.0, "portalgun_shoot_orange.wav": 3.0, "proton-pack-reload.mp3": -5.5,
	"proton-pack-shoot with ending.mp3": 3.7, "railgun_hum.wav": -5.3, "railgunshoot.wav": -2.6, "raygunreload.mp3": 3.5,
	"raygunshoot.mp3": 3.0, "rocketlauncherreload.wav": -0.7, "rocketlaunchershoot.WAV": -6.4,
	"supershotgun close.wav": 2.0, "supershotgun load.wav": 3.1, "supershotgun open.wav": 3.9,
	"supershotgun_shoot.wav": -5.4, "wand_hit.ogg": 9.5, "wandshoot.ogg": 5.3, "zappershoot.wav": 10.0
}

const REF_PACK := {
	"pistol": {"src": FP + "fp_pistol.glb", "bone": "Main", "point": Vector3.ZERO, "scale": 0.01, "rot_y": 90.0, "idle": "idle"},
	"rifle": {"src": FP + "fp_rifle.glb", "bone": "Main", "point": Vector3.ZERO, "scale": 0.01, "rot_y": 90.0, "idle": "idle"},
	"knife": {"src": ARMS, "bone": "hand.R", "point": Vector3(0, 0.08, 0), "scale": 1.0, "rot_y": 180.0, "idle": "knife_idle"},
}
const REF_GUN_CLIPS := {"idle": "idle", "walk": "walk", "sprint": "sprint", "crouch_idle": "crouch_idle",
	"crouch_walk": "crouch_walk", "fire": "fire", "reload": "reload", "draw": "draw", "melee": "melee"}
const REF_KNIFE_CLIPS := {"idle": "knife_idle", "draw": "knife_draw", "swing": "knife_hit_01", "swing_alt": "knife_hit_02",
	"fire": "knife_hit_01", "melee": "knife_hit_01"}
static var _ref_cache := {}

## Keys for `clips` (action -> clip) from reference rig `ref`. pos_mul / rot_mul exaggerate the
## motion (a sword swing reads bigger than the knife it was sampled from).
func _ref_keys(ref: String, clips: Dictionary, pos_mul := 1.0, rot_mul := 1.0) -> Dictionary:
	var ck := "%s|%s|%s|%s" % [ref, str(clips), pos_mul, rot_mul]
	if _ref_cache.has(ck):
		return (_ref_cache[ck] as Dictionary).duplicate(true)
	var R: Dictionary = REF_PACK[ref]
	var scene: Node = (load(R["src"]) as PackedScene).instantiate()
	var ap: AnimationPlayer = scene.find_child("AnimationPlayer", true, false)
	var sk: Skeleton3D = null
	for n in scene.find_children("*", "Skeleton3D", true, false):
		if (n as Skeleton3D).find_bone(R["bone"]) >= 0:
			sk = n
	var place := Transform3D(Basis(Vector3.UP, deg_to_rad(R["rot_y"])).scaled(Vector3.ONE * float(R["scale"])), Vector3.ZERO)
	var sk_xf := Transform3D.IDENTITY
	var q: Node = sk
	while q != scene and q != null:
		if q is Node3D:
			sk_xf = (q as Node3D).transform * sk_xf
		q = q.get_parent()
	var bone := sk.find_bone(R["bone"])
	var sample := func(anim: Animation, t: float) -> Transform3D:
		var x := Transform3D.IDENTITY
		var b := bone
		while b >= 0:
			x = _bone_local(sk, anim, b, t) * x
			b = sk.get_bone_parent(b)
		var g := place * sk_xf * x
		return Transform3D(g.basis.orthonormalized(), g * (R["point"] as Vector3))
	var g0: Transform3D = sample.call(ap.get_animation(R["idle"]), 0.0)
	var out := {}
	for action in clips:
		var anim := ap.get_animation(clips[action])
		if anim == null:
			continue
		var rows := []
		var steps := maxi(2, int(ceil(anim.length * 24.0)))
		for i in steps + 1:
			var t := anim.length * float(i) / float(steps)
			var g: Transform3D = sample.call(anim, t)
			var d := g.basis * g0.basis.inverse()
			var e := d.get_euler() * rot_mul
			rows.append([t, (g.origin - g0.origin) * pos_mul, Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z))])
		out[action] = _k(rows)
	scene.free()
	_ref_cache[ck] = out
	return out.duplicate(true)

## Left hand during `clip`, in the pack gun's frame turned into the canonical item frame (origin =
## the right grip, -Z = barrel): [{t, pos, w}], w = how far the hand has left its idle spot.
func _ref_left(ref: String, clip: String) -> Array:
	var ck := "L|%s|%s" % [ref, clip]
	if _ref_cache.has(ck):
		return (_ref_cache[ck] as Array).duplicate(true)
	var R: Dictionary = REF_PACK[ref]
	var scene: Node = (load(R["src"]) as PackedScene).instantiate()
	var ap: AnimationPlayer = scene.find_child("AnimationPlayer", true, false)
	var arms: Skeleton3D = null
	var gun: Skeleton3D = null
	for n in scene.find_children("*", "Skeleton3D", true, false):
		if (n as Skeleton3D).find_bone("hand_item_l") >= 0:
			arms = n
		if (n as Skeleton3D).find_bone("Main") >= 0:
			gun = n
	var xf_of := func(sk: Skeleton3D) -> Transform3D:
		var x := Transform3D.IDENTITY
		var q: Node = sk
		while q != scene and q != null:
			if q is Node3D:
				x = (q as Node3D).transform * x
			q = q.get_parent()
		return x
	var chain := func(sk: Skeleton3D, anim: Animation, bone: int, t: float) -> Transform3D:
		var x := Transform3D.IDENTITY
		var b := bone
		while b >= 0:
			x = _bone_local(sk, anim, b, t) * x
			b = sk.get_bone_parent(b)
		return xf_of.call(sk) * x
	var anim := ap.get_animation(clip)
	var out := []
	if anim != null:
		var hl := arms.find_bone("hand_item_l")
		var mb := gun.find_bone("Main")
		var to_item := Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)).inverse()
		var p0 := Vector3.ZERO
		var steps := maxi(2, int(ceil(anim.length * 24.0)))
		for i in steps + 1:
			var t := anim.length * float(i) / float(steps)
			var m: Transform3D = chain.call(gun, anim, mb, t)
			var l: Transform3D = chain.call(arms, anim, hl, t)
			# pack units are centimetres; Main's +X = barrel, +Y = up, +Z = right
			var local := m.affine_inverse() * l.origin * float(R["scale"])
			var p := to_item * local
			if i == 0:
				p0 = p
			var w := clampf((p.distance_to(p0) - 0.03) / 0.07, 0.0, 1.0)
			out.append({"t": t, "pos": p, "w": w})
	scene.free()
	_ref_cache[ck] = out
	return out.duplicate(true)

## A bone's local pose at time t: the clip's tracks where it has them, the rest pose otherwise.
static func _bone_local(sk: Skeleton3D, anim: Animation, b: int, t: float) -> Transform3D:
	var rest := sk.get_bone_rest(b)
	var pos := rest.origin
	var rot := rest.basis.get_rotation_quaternion()
	var scl := rest.basis.get_scale()
	var name := sk.get_bone_name(b)
	for i in anim.get_track_count():
		var path := anim.track_get_path(i)
		if path.get_subname_count() == 0 or String(path.get_subname(0)) != name:
			continue
		match anim.track_get_type(i):
			Animation.TYPE_POSITION_3D:
				pos = anim.position_track_interpolate(i, t)
			Animation.TYPE_ROTATION_3D:
				rot = anim.rotation_track_interpolate(i, t)
			Animation.TYPE_SCALE_3D:
				scl = anim.scale_track_interpolate(i, t)
	return Transform3D(Basis(rot).scaled(scl), pos)

## Gun keys: the pack gun's motion for every action it has, the weapon's own keys for the rest
## (charge, chainsaw, bolt cycling...) and for anything listed in `own` (a flower flick, a bow).
func _gun_keys(ref: String, own: Dictionary = {}, keep_own := [], fire_mul := 1.0) -> Dictionary:
	var d := own.duplicate(true)
	var r := _ref_keys(ref, REF_GUN_CLIPS)
	if fire_mul != 1.0:
		r["fire"] = _ref_keys(ref, {"fire": "fire"}, fire_mul, fire_mul)["fire"]
	for k in r:
		if not keep_own.has(k):
			d[k] = r[k]
	return d

## IK view for a gun with reference keys; the left hand also follows the pack's reload
## (to the magazine and back) unless the weapon keeps its own reload.
func _gun_view(it: Dictionary, n: String, anchor: Vector3, aim: Vector3, ref: String, own: Dictionary = {}, keep_own := [], fire_mul := 1.0) -> Node3D:
	var left := {} if keep_own.has("reload") else {"reload": _ref_left(ref, "reload")}
	if ref == "pistol" and not it.has("left") and not keep_own.has("reload"):
		# the pack holds pistols two-handed: support hand cupped under the grip, like its idle
		it = it.merged({"left": {"pos": Vector3(-0.03, -0.025, 0.01), "palm": Vector3(1, 0, 0), "thumb": _tilt_thumb(15), "curl": 0.8}})
	var keys := _gun_keys(ref, own, keep_own, fire_mul)
	if GUN_MELEE.has(n) and not keep_own.has("melee"):
		var m: Array = GUN_MELEE[n]
		keys["melee"] = _melee_move(m[0], m[1])
	return _ik_view(it, n, anchor, aim, keys, 0.06, left)

## Quick melee (V) per gun: each fiction gun hits with its own move instead of sharing the
## pack's one rifle/pistol bash. [move, size]
const GUN_MELEE := {
	"ZapperView": ["twirl", 1.0], "GoldenGunView": ["twirl", 0.9], "NoisyCricketView": ["whip", 0.7],
	"RayGunView": ["hook", 0.9], "BusterView": ["uppercut", 1.1], "NeedlerView": ["jab", 1.0],
	"AWPView": ["butt", 1.1], "RailgunView": ["butt", 1.0], "PulseRifleView": ["butt", 0.95], "LancerView": ["butt", 1.15],
	"SuperShotgunView": ["bash", 0.9], "FlakCannonView": ["bash", 1.0], "RocketLauncherView": ["bash", 1.15],
	"BFGView": ["bash", 1.25], "ProtonPackView": ["hook", 1.1], "GravityGunView": ["jab", 1.2],
	"PortalGunView": ["uppercut", 0.9], "WandView": ["jab", 0.8], "DL44View": ["whip", 1.0],
}

## Melee moves as weapon offsets: [t, pos, rot_deg]; `size` scales the reach and the swing.
static func _melee_move(kind: String, size: float) -> Array:
	var z := Vector3.ZERO
	var rows: Array = []
	match kind:
		"whip":      # pistol-whip: cock back right, backhand across to the left
			rows = [[0.0, z, z], [0.08, Vector3(0.10, 0.02, -0.04), Vector3(0, -30, -45)],
				[0.18, Vector3(-0.13, -0.02, -0.22), Vector3(5, 45, 60)], [0.42, z, z]]
		"hook":      # the other way: wind left, hook in from the right
			rows = [[0.0, z, z], [0.08, Vector3(-0.08, 0.03, 0.0), Vector3(0, 30, 35)],
				[0.18, Vector3(0.10, -0.01, -0.2), Vector3(0, -40, -55)], [0.44, z, z]]
		"butt":      # rifle butt-stroke: stock swung up and forward
			rows = [[0.0, z, z], [0.1, Vector3(0.05, -0.08, 0.06), Vector3(-25, -20, 10)],
				[0.2, Vector3(-0.06, 0.08, -0.22), Vector3(35, 40, -15)], [0.46, z, z]]
		"bash":      # heavy: raise it, slam it down and forward
			rows = [[0.0, z, z], [0.14, Vector3(0.0, 0.14, 0.05), Vector3(-45, 0, 8)],
				[0.24, Vector3(-0.02, -0.06, -0.22), Vector3(35, 8, -4)], [0.52, z, z]]
		"jab":       # straight thrust, muzzle first
			rows = [[0.0, z, z], [0.07, Vector3(0.0, 0.0, 0.06), Vector3(-6, 0, 0)],
				[0.15, Vector3(-0.02, 0.02, -0.28), Vector3(4, -6, 8)], [0.38, z, z]]
		"uppercut":  # low to high
			rows = [[0.0, z, z], [0.09, Vector3(0.04, -0.12, 0.02), Vector3(25, 10, -10)],
				[0.19, Vector3(-0.04, 0.1, -0.2), Vector3(-40, -10, 20)], [0.44, z, z]]
		"twirl":     # spin it round the trigger finger, then crack them with the grip
			rows = [[0.0, z, z], [0.1, Vector3(0.0, 0.03, -0.06), Vector3(0, 0, -180)],
				[0.2, Vector3(-0.05, 0.0, -0.22), Vector3(15, 25, -340)], [0.3, Vector3(-0.02, 0.0, -0.1), Vector3(5, 10, -360)], [0.46, z, Vector3(0, 0, -360)]]
	for r in rows:
		r[1] = (r[1] as Vector3) * size
		if kind != "twirl":
			r[2] = (r[2] as Vector3) * lerpf(1.0, size, 0.5)
	return _k(rows)

## Melee keys: the knife clips' hand motion (exaggerated for long blades) over the weapon's own
## idle pose; lunge / block / deflect stay hand-set.
func _melee_keys(own: Dictionary = {}, mul := 1.25) -> Dictionary:
	var d := own.duplicate(true)
	var r := _ref_keys("knife", REF_KNIFE_CLIPS, mul, mul)
	for k in r:
		d[k] = r[k]
	return d

# ---------------------------------------------------------------- pose-authored melee animation
# Melee swings are authored as where the fist is and where the blade points, in camera space
# (x right, y up, -z ahead), then converted to the Holder's key offsets. That keeps a slash a
# clean arc across the screen instead of a pile of Euler deltas.

## Weapon basis for a pose: -Z (blade / barrel) along `fwd`, +X (the back of the right hand on
## every grip, see _grip_basis) as close to `back` as possible. Authoring the back of the hand
## instead of a free "up" keeps wrists natural: it never rolls the forearm inside out.
static func _pb(fwd: Vector3, back: Vector3) -> Basis:
	var z := -fwd.normalized()
	var x := back - z * back.dot(z)
	if x.length() < 0.001:
		x = Vector3.UP.cross(z)
	x = x.normalized()
	return Basis(x, z.cross(x), z)

static func _deg(b: Basis) -> Vector3:
	var e := b.get_euler()
	return Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z))

## poses: {action: [[t, fist_pos, blade_dir, blade_up], ...]}; idle = [fist_pos, blade_dir, blade_up].
static func _pose_keys(idle: Array, poses: Dictionary) -> Dictionary:
	var b0 := _pb(idle[1], idle[2])
	var out := {}
	for act in poses:
		var rows := []
		for r in poses[act]:
			if r.size() == 3:   # [t, pos, rot] delta row (mixed in for small moves)
				rows.append(r)
				continue
			var b := _pb(r[2], r[3])
			rows.append([r[0], (r[1] as Vector3) - (idle[0] as Vector3), _deg(b * b0.inverse())])
		out[act] = _k(rows)
	return out

## shift moves the whole animation (idle and every swing) in camera space.
func _melee_view(it: Dictionary, n: String, idle: Array, poses: Dictionary, shift := Vector3.ZERO) -> Node3D:
	var keys := _keys_common()
	keys.erase("melee")
	keys.merge(_pose_keys(idle, poses), true)
	# the hand-made knife clips drive idle / draw / both swings; lunge, block, deflect stay posed
	keys = _melee_keys(keys)
	if not keys.has("fire"):
		keys["fire"] = keys["swing"]
	if not keys.has("melee"):
		keys["melee"] = keys["swing"]
	return _ik_view(it, n, (idle[0] as Vector3) + shift, _deg(_pb(idle[1], idle[2])), keys)

## Halo energy sword: held like a katar, blades forward-up. Fast flat slash right to left, a
## rising backhand, and the lunge thrust.
static func _esword_poses() -> Array:
	# rows: [t, fist position, blade direction, back-of-hand direction] (camera space)
	var idle := [Vector3(0.2, -0.24, -0.42), Vector3(-0.3, 0.42, -1), Vector3(0.6, 0.8, 0.1)]
	var P := {
		"swing": [[0.0] + idle, [0.08, Vector3(0.3, -0.14, -0.34), Vector3(1, 0.25, -0.55), Vector3(0, 1, 0.3)],
			[0.17, Vector3(0.04, -0.16, -0.48), Vector3(-0.35, 0.25, -0.9), Vector3(0.1, 1, 0)],
			[0.26, Vector3(-0.2, -0.22, -0.42), Vector3(-1, -0.1, -0.35), Vector3(0, 1, -0.2)],
			[0.5] + idle],
		"swing_alt": [[0.0] + idle, [0.08, Vector3(-0.08, -0.3, -0.38), Vector3(-0.8, -0.3, -0.6), Vector3(-0.6, 0.5, -0.6)],
			[0.17, Vector3(0.08, -0.14, -0.5), Vector3(0.45, 0.35, -0.8), Vector3(0.4, 0.6, -0.6)],
			[0.26, Vector3(0.3, -0.06, -0.38), Vector3(1, 0.4, -0.3), Vector3(0.6, 0.6, 0)],
			[0.5] + idle],
		"lunge": [[0.0] + idle, [0.1, Vector3(0.17, -0.18, -0.32), Vector3(-0.1, 0.15, -1), Vector3(0.3, 1, 0)],
			[0.22, Vector3(0.06, -0.15, -0.62), Vector3(-0.02, 0.05, -1), Vector3(0.3, 1, 0)],
			[0.34, Vector3(0.06, -0.15, -0.6), Vector3(-0.02, 0.05, -1), Vector3(0.3, 1, 0)], [0.55] + idle],
		"draw": [[0.0, Vector3(0.28, -0.55, -0.3), Vector3(0.2, 0.2, -1), Vector3(0.6, 0.8, 0)], [0.32] + idle],
	}
	return [idle, P]

## Half-Life crowbar: rests angled up and across, chops diagonally from up-right to down-left.
static func _crowbar_poses() -> Array:
	var idle := [Vector3(0.21, -0.19, -0.42), Vector3(-0.35, 0.75, -0.55), Vector3(1, 0.2, 0.3)]
	var P := {
		"swing": [[0.0] + idle, [0.07, Vector3(0.28, -0.07, -0.32), Vector3(0.35, 0.95, 0.15), Vector3(1, -0.2, 0.2)],
			[0.16, Vector3(0.06, -0.15, -0.5), Vector3(-0.35, -0.05, -1), Vector3(0.6, 0.8, 0)],
			[0.23, Vector3(-0.08, -0.22, -0.46), Vector3(-0.75, -0.5, -0.45), Vector3(0.3, 0.8, -0.4)],
			[0.45] + idle],
		"swing_alt": [[0.0] + idle, [0.07, Vector3(0.3, -0.1, -0.32), Vector3(1, 0.3, -0.2), Vector3(0, 1, 0.3)],
			[0.16, Vector3(0.04, -0.14, -0.5), Vector3(0, 0.1, -1), Vector3(0, 1, 0)],
			[0.23, Vector3(-0.14, -0.17, -0.42), Vector3(-1, 0, -0.3), Vector3(0, 1, -0.2)],
			[0.45] + idle],
		"draw": [[0.0, Vector3(0.3, -0.55, -0.25), Vector3(0.3, 0.6, -0.6), Vector3(1, 0, 0.3)], [0.3] + idle],
	}
	return [idle, P]

## Master Sword: blade up at the ready, Link's horizontal slash, and an overhead chop.
static func _msword_poses() -> Array:
	var idle := [Vector3(0.2, -0.27, -0.4), Vector3(-0.25, 0.75, -0.6), Vector3(1, 0.2, 0.3)]
	var P := {
		"swing": [[0.0] + idle, [0.08, Vector3(0.3, -0.12, -0.32), Vector3(1, 0.3, -0.4), Vector3(0, 0.6, 0.8)],
			[0.17, Vector3(0.03, -0.16, -0.48), Vector3(-0.45, 0.35, -0.8), Vector3(0.2, 1, 0)],
			[0.27, Vector3(-0.22, -0.22, -0.4), Vector3(-1, -0.05, -0.3), Vector3(0, 1, -0.2)],
			[0.5] + idle],
		"swing_alt": [[0.0] + idle, [0.09, Vector3(0.18, -0.02, -0.38), Vector3(0.05, 1, 0.3), Vector3(1, 0, 0)],
			[0.18, Vector3(0.06, -0.2, -0.5), Vector3(0, 0.45, -0.9), Vector3(1, 0, 0)],
			[0.27, Vector3(0.04, -0.3, -0.46), Vector3(-0.1, -0.75, -0.65), Vector3(1, 0, 0)],
			[0.5] + idle],
		"draw": [[0.0, Vector3(0.3, -0.05, -0.15), Vector3(0.2, 1, 0.5), Vector3(1, 0, 0)], [0.35] + idle],
	}
	return [idle, P]

## Fork (Corridor's "forkstab"): held like a dagger, quick stabs.
static func _fork_poses() -> Array:
	var idle := [Vector3(0.18, -0.17, -0.4), Vector3(-0.15, 0.35, -1), Vector3(1, 0.3, 0)]
	var P := {
		"swing": [[0.0] + idle, [0.07, Vector3(0.2, -0.13, -0.3), Vector3(-0.1, 0.5, -1), Vector3(1, 0.3, 0)],
			[0.14, Vector3(0.06, -0.12, -0.6), Vector3(-0.1, 0.0, -1), Vector3(1, 0.3, 0)], [0.36] + idle],
		"swing_alt": [[0.0] + idle, [0.07, Vector3(0.24, -0.08, -0.32), Vector3(0.4, 0.6, -0.8), Vector3(1, 0, 0.3)],
			[0.15, Vector3(0.02, -0.14, -0.56), Vector3(-0.3, -0.25, -1), Vector3(0.8, 0.6, 0)], [0.38] + idle],
		"draw": [[0.0, Vector3(0.25, -0.45, -0.3), Vector3(0, 0.5, -1), Vector3(1, 0, 0)], [0.25] + idle],
	}
	return [idle, P]

## Wand: point and flick (Avada Kedavra).
static func _keys_wand() -> Dictionary:
	var z := Vector3.ZERO
	var d := _keys_common()
	d["fire"] = _k([[0.0, z, z], [0.06, Vector3(0.02, 0.05, 0.06), Vector3(30, 0, -10)], [0.13, Vector3(-0.02, -0.02, -0.08), Vector3(-25, 0, 8)], [0.4, z, z]])
	return d

## Sniper: bolt cycle after every shot, scope in to the centre of the screen.
static func _keys_sniper() -> Dictionary:
	var z := Vector3.ZERO
	var d := _keys_gun(2.2)
	d["fire"] = _k([[0.0, z, z], [0.05, Vector3(0, 0.02, 0.1), Vector3(12, 0, 0)], [0.35, Vector3(0.0, -0.04, 0.03), Vector3(-6, 0, 22)],
		[0.65, Vector3(0.0, -0.04, 0.03), Vector3(-6, 0, 22)], [0.95, z, z]])
	d["ads_idle"] = _k([[0.0, Vector3(-0.17, 0.12, 0.08), z]])
	d["ads_walk"] = d["ads_idle"]
	d["ads_fire"] = _k([[0.0, Vector3(-0.15, 0.06, 0.06), z], [0.05, Vector3(-0.15, 0.08, 0.14), Vector3(10, 0, 0)], [0.4, Vector3(-0.15, 0.06, 0.06), z]])
	return d

## Lightsaber: hilt low right, blade up and across. Diagonal slashes, horizontal guard to block.
static func _saber_poses() -> Array:
	var idle := [Vector3(0.18, -0.3, -0.38), Vector3(-0.35, 0.85, -0.4), Vector3(1, 0.2, 0.4)]
	var guard := [Vector3(0.1, -0.2, -0.45), Vector3(-1, 0.3, -0.25), Vector3(0, 0.5, -1)]
	var P := {
		"swing": [[0.0] + idle, [0.08, Vector3(0.3, -0.02, -0.3), Vector3(0.5, 0.85, 0.15), Vector3(1, -0.4, 0.3)],
			[0.17, Vector3(0.03, -0.18, -0.48), Vector3(-0.55, 0.45, -0.7), Vector3(0.6, 0.8, 0)],
			[0.26, Vector3(-0.15, -0.32, -0.42), Vector3(-0.75, -0.55, -0.4), Vector3(0.2, 0.6, -0.8)],
			[0.5] + idle],
		"swing_alt": [[0.0] + idle, [0.08, Vector3(-0.05, -0.34, -0.38), Vector3(-0.8, -0.5, -0.3), Vector3(-0.6, 0.5, -0.6)],
			[0.17, Vector3(0.06, -0.18, -0.5), Vector3(0.5, 0.4, -0.75), Vector3(0.4, 0.6, -0.6)],
			[0.26, Vector3(0.28, -0.04, -0.36), Vector3(0.7, 0.75, -0.2), Vector3(1, -0.2, 0.2)],
			[0.5] + idle],
		"block": [[0.0] + guard],
		"deflect": [[0.0] + guard, [0.06, Vector3(0.12, -0.16, -0.42), Vector3(-1, 0.45, -0.1), Vector3(0, 0.5, -1)], [0.2] + guard],
		"draw": [[0.0, Vector3(0.25, -0.5, -0.3), Vector3(0, 1, 0), Vector3(1, 0, 0)], [0.3] + idle],
	}
	return [idle, P]

## First-person arms wear the pack's fingerless gloves (arms_gloves_01.png, same UV as the bare
## arms; WeaponModel.arms_skin applies it). Point ARMS_SKIN at arms_01.png for bare hands.
const ARMS_SKIN := "res://myassets/character/firstperson/arms_gloves_01.png"

## Keyframe helper: [[t, pos, rot_deg], ...] -> WeaponAnimProfile key array.
static func _k(rows: Array) -> Array:
	var out := []
	for r in rows:
		out.append({"t": float(r[0]), "pos": r[1], "rot": r[2]})
	return out

## Built-in first-person animations for IK weapons (the hands follow the weapon).
static func _keys_common() -> Dictionary:
	var z := Vector3.ZERO
	return {
		"draw": _k([[0.0, Vector3(0.02, -0.28, 0.06), Vector3(-45, 10, 0)], [0.32, z, z]]),
		"sprint": _k([[0.0, Vector3(0.04, -0.07, 0.04), Vector3(-18, 28, 12)]]),
		"melee": _k([[0.0, z, z], [0.09, Vector3(-0.07, 0.04, -0.16), Vector3(18, 28, 32)], [0.35, z, z]]),
	}

static func _keys_gun(kick: float) -> Dictionary:
	var z := Vector3.ZERO
	var d := _keys_common()
	d["fire"] = _k([[0.0, z, z], [0.035, Vector3(0, 0.008, 0.045 * kick), Vector3(7 * kick, 0, 0)], [0.16, z, z]])
	d["reload"] = _k([[0.0, z, z], [0.28, Vector3(0.02, -0.11, 0.03), Vector3(-22, 8, 28)],
		[0.55, Vector3(0.02, -0.13, 0.03), Vector3(-26, 8, 32)], [0.9, Vector3(0.02, -0.11, 0.03), Vector3(-20, 6, 26)], [1.2, z, z]])
	return d

## Reload with a signature move: rot / pos at the bottom of the reload, plus a slap halfway.
static func _keys_reload(kick: float, pos: Vector3, rot: Vector3, length := 1.2) -> Dictionary:
	var z := Vector3.ZERO
	var d := _keys_gun(kick)
	d["reload"] = _k([[0.0, z, z], [length * 0.25, pos, rot], [length * 0.5, pos + Vector3(0, 0.015, -0.01), rot + Vector3(-4, 0, 0)],
		[length * 0.56, pos, rot], [length * 0.78, pos, rot], [length, z, z]])
	return d

static func _keys_lancer() -> Dictionary:
	# Gears: the Lancer tips right and comes back to the chest for the mag swap
	var d := _keys_reload(0.9, Vector3(-0.05, -0.04, 0.08), Vector3(-12, -10, -38))
	d["chainsaw"] = _saw_keys(0.12)
	return d

## Mega Buster / BFG: the barrel shakes while it charges.
static func _keys_charger(kick: float) -> Dictionary:
	var d := _keys_gun(kick)
	var z := Vector3.ZERO
	d["charge_hold"] = _k([[0.0, Vector3(0, -0.01, 0.03), z], [0.05, Vector3(0.004, -0.008, 0.03), Vector3(0.6, 0, 0)],
		[0.1, Vector3(-0.004, -0.012, 0.03), Vector3(-0.6, 0, 0)]])
	d["charge"] = _k([[0.0, z, z], [0.25, Vector3(0, -0.015, 0.04), Vector3(-3, 0, 0)], [0.5, Vector3(0.006, -0.01, 0.05), Vector3(2, 0, 0)],
		[0.75, Vector3(-0.006, -0.015, 0.05), Vector3(-2, 0, 0)]])
	return d

## Bow: draw back toward the eye and hold, loose = snap forward.
static func _keys_bow() -> Dictionary:
	var z := Vector3.ZERO
	var d := _keys_common()
	d["charge_hold"] = _k([[0.0, Vector3(-0.05, 0.07, 0.12), Vector3(4, -6, 14)]])
	d["fire"] = _k([[0.0, Vector3(-0.05, 0.07, 0.12), Vector3(4, -6, 14)], [0.06, Vector3(0, 0.02, -0.04), Vector3(-4, 0, 0)], [0.3, z, z]])
	return d

## Fire Flower: flick the flower forward.
static func _keys_flower() -> Dictionary:
	var z := Vector3.ZERO
	var d := _keys_common()
	d["fire"] = _k([[0.0, z, z], [0.06, Vector3(0, 0.04, 0.05), Vector3(-25, 0, 0)], [0.14, Vector3(0, 0.0, -0.12), Vector3(25, 0, 0)], [0.32, z, z]])
	return d

static func _keys_saber() -> Dictionary:
	var d := _keys_melee()
	d["block"] = _k([[0.0, Vector3(-0.2, 0.12, 0.02), Vector3(20, 40, 65)]])
	d["deflect"] = _k([[0.0, Vector3(-0.2, 0.12, 0.02), Vector3(20, 40, 65)], [0.06, Vector3(-0.17, 0.16, -0.02), Vector3(26, 30, 50)],
		[0.2, Vector3(-0.2, 0.12, 0.02), Vector3(20, 40, 65)]])
	return d

static func _keys_melee() -> Dictionary:
	var z := Vector3.ZERO
	var d := _keys_common()
	d["swing"] = _k([[0.0, z, z], [0.07, Vector3(0.07, 0.07, 0.06), Vector3(22, -12, -28)],
		[0.17, Vector3(-0.2, -0.12, -0.1), Vector3(-55, 42, 45)], [0.42, z, z]])
	d["swing_alt"] = _k([[0.0, z, z], [0.07, Vector3(-0.05, 0.09, 0.06), Vector3(28, 14, 30)],
		[0.17, Vector3(0.12, -0.12, -0.1), Vector3(-50, -40, -40)], [0.42, z, z]])
	d["lunge"] = _k([[0.0, z, z], [0.1, Vector3(0, 0.03, 0.12), Vector3(-12, 0, 0)],
		[0.24, Vector3(-0.02, 0.0, -0.24), Vector3(6, 4, 0)], [0.5, z, z]])
	d["fire"] = d["swing"]
	return d

static func _keys_throw() -> Dictionary:
	var z := Vector3.ZERO
	var d := _keys_common()
	d["throw"] = _k([[0.0, z, z], [0.16, Vector3(0.05, 0.13, 0.2), Vector3(-40, 0, 0)],
		[0.3, Vector3(-0.03, 0.06, -0.36), Vector3(32, 0, 0)], [0.5, Vector3(0, -0.35, 0), Vector3(-30, 0, 0)],
		[0.85, z, z]])
	return d

## Canonical items (see _canon_item). Grip points were measured on each model in its own space.
func _items() -> Dictionary:
	var fore := Vector3(0, 1, 0)    # support hand under a foregrip: palm up
	return {
		"pistol": {"path": TP + "tp_pistol.glb", "grip": Vector3(-0.023, 0.02, -0.07), "thumb": _tilt_thumb(22),
			"left": {"pos": Vector3(-0.045, -0.015, -0.005), "palm": Vector3(1, 0, 0), "thumb": _tilt_thumb(22), "curl": 0.8},
			"muzzle": Vector3(0, 0.07, -0.193)},
		"smg": {"path": TP + "tp_smg.glb", "grip": Vector3(-0.018, 0.01, -0.085), "thumb": _tilt_thumb(10),
			"left": {"pos": Vector3(0, 0.025, -0.135), "palm": fore, "thumb": Vector3(0, 0, -1)},
			"muzzle": Vector3(0, 0.07, -0.387)},
		"shotgun": {"path": TP + "tp_shotgun.glb", "grip": Vector3(-0.0145, -0.02, -0.09), "thumb": _tilt_thumb(25),
			"left": {"pos": Vector3(0, -0.03, -0.31), "palm": fore, "thumb": Vector3(0, 0, -1)},
			"muzzle": Vector3(0, 0.02, -0.68)},
		"rifle": {"path": TP + "tp_rifle.glb", "grip": Vector3(0, -0.085, -0.085), "thumb": _tilt_thumb(28),
			"left": {"pos": Vector3(0, 0.10, -0.295), "palm": fore, "thumb": Vector3(0, 0, -1)},
			"muzzle": Vector3(0, 0.165, -0.565)},
		"needler": {"path": PROPS + "needler.glb", "rot": Vector3(0, 180, 0), "scale": 0.6, "grip": Vector3(0, -0.11, -0.14),
			"thumb": Vector3(0, 0.13, -0.2), "muzzle": Vector3(0, 0.14, -0.39)},
		"needler_fp": {"path": PROPS + "needler_fp.glb", "rot": Vector3(0, 180, 0), "grip": Vector3(0, -0.11, -0.14), "scale": 0.62,
			"thumb": Vector3(0, 0.13, -0.2), "muzzle": Vector3(0, 0.14, -0.39)},
		# the model is upside down: rolled 180 about the barrel, so its grip point flips too
		"gravity_gun": {"path": PROPS + "gravity_gun.glb", "rot": Vector3(0, 0, 180), "grip": Vector3(0, 0.075, 0.1), "thumb": _tilt_thumb(15),
			"left": {"pos": Vector3(0, -0.005, -0.19), "palm": fore, "thumb": Vector3(0, 0, -1)},
			"muzzle": Vector3(0, 0.075, -0.4)},
		"crowbar": {"path": PROPS + "crowbar.glb", "scale": 0.62, "grip": Vector3(0, -0.045, 0.32), "thumb": Vector3(0, 0, -1),
			"tp_rot": Vector3(58, 0, 0), "muzzle": Vector3(0, 0, -0.7)},
		"energy_sword": {"path": PROPS + "energy_sword.glb", "grip": Vector3(0, -0.02, 0.42), "thumb": Vector3(0, 1, 0),
			"curl": 0.95, "tp_rot": Vector3(12, 0, 0), "muzzle": Vector3(0, 0, -0.9)},
		"frag_grenade": {"path": PROPS + "frag_grenade.glb", "grip": Vector3.ZERO, "curl": 0.55, "thumb_curl": 0.5,
			"muzzle": Vector3(0, 0, -0.06)},
		"plasma_grenade": {"path": PROPS + "plasma_grenade.glb", "grip": Vector3.ZERO, "scale": 0.8, "curl": 0.55, "thumb_curl": 0.5,
			"muzzle": Vector3(0, 0, -0.06)},
	}

# ---------------------------------------------------------------- procedural placeholder models
# Stand-ins for the fiction weapons that have no model yet: simple primitives in the canonical
# frame (barrel -Z, right fist on the grip at the origin). Swap in a real model by giving the
# item a "path" + "grip" like the ones above.

static func _mat(col: Color, emit := false, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.set_meta("keep", true)
	m.albedo_color = col
	m.metallic = metal
	m.roughness = 0.55
	if emit:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 1.6
	return m

## parts: [shape, size, pos, rot_deg, color, emissive?]; shape box (size Vector3) | cyl (size =
## (radius, height, top radius)) | sphere (size.x = radius) | torus (size = (inner, outer)).
static func _parts(n: String, parts: Array) -> Node3D:
	var root := Node3D.new()
	root.name = n
	var i := 0
	for p in parts:
		var mi := MeshInstance3D.new()
		mi.name = "%s%d" % [p[0], i]
		i += 1
		var sz: Vector3 = p[1]
		var mesh: PrimitiveMesh
		match String(p[0]):
			"box":
				var b := BoxMesh.new()
				b.size = sz
				mesh = b
			"cyl":
				var c := CylinderMesh.new()
				c.bottom_radius = sz.x
				c.top_radius = sz.z if sz.z > 0.0 else sz.x
				c.height = sz.y
				c.radial_segments = 12
				c.rings = 1
				mesh = c
			"sphere":
				var sp := SphereMesh.new()
				sp.radius = sz.x
				sp.height = sz.x * 2.0
				sp.radial_segments = 12
				sp.rings = 6
				mesh = sp
			"torus":
				var t := TorusMesh.new()
				t.inner_radius = sz.x
				t.outer_radius = sz.y
				t.rings = 16
				t.ring_segments = 6
				mesh = t
		mesh.material = _mat(p[4], p.size() > 5 and p[5], 0.3 if not (p.size() > 5 and p[5]) else 0.0)
		mi.mesh = mesh
		mi.position = p[2]
		mi.rotation_degrees = p[3]
		root.add_child(mi)
	return root

const X90 := Vector3(90, 0, 0)

static func _lancer_model() -> Node3D:
	var gun := Color(0.2, 0.21, 0.23)
	var dark := Color(0.1, 0.1, 0.11)
	var red := Color(0.75, 0.08, 0.05)
	var parts := [
		["box", Vector3(0.07, 0.13, 0.62), Vector3(0, 0.08, -0.15), Vector3.ZERO, gun],          # receiver
		["box", Vector3(0.09, 0.05, 0.4), Vector3(0, 0.165, -0.12), Vector3.ZERO, dark],          # top rail
		["box", Vector3(0.06, 0.1, 0.2), Vector3(0, 0.06, 0.23), Vector3(-8, 0, 0), gun],        # stock
		["box", Vector3(0.045, 0.12, 0.05), Vector3(0, -0.02, 0.0), Vector3(-15, 0, 0), dark],    # pistol grip
		["box", Vector3(0.05, 0.16, 0.08), Vector3(0, -0.03, -0.12), Vector3(8, 0, 0), dark],     # magazine
		["cyl", Vector3(0.022, 0.32, 0), Vector3(0, 0.1, -0.6), X90, dark],                       # barrel
		["box", Vector3(0.035, 0.07, 0.52), Vector3(0, -0.02, -0.52), Vector3.ZERO, Color(0.35, 0.35, 0.37)],  # saw bar
		["box", Vector3(0.05, 0.08, 0.14), Vector3(0, 0.0, -0.3), Vector3.ZERO, red],             # saw motor
	]
	for i in 12:
		parts.append(["box", Vector3(0.03, 0.025, 0.025), Vector3(0, -0.065, -0.3 - i * 0.04), Vector3.ZERO, Color(0.8, 0.8, 0.82)])
	return _parts("LancerModel", parts)

static func _buster_model() -> Node3D:
	var blue := Color(0.15, 0.45, 0.95)
	var light := Color(0.35, 0.8, 1.0)
	return _parts("BusterModel", [
		["cyl", Vector3(0.085, 0.36, 0.08), Vector3(0, 0.0, 0.0), X90, blue],
		["cyl", Vector3(0.095, 0.06, 0), Vector3(0, 0, 0.15), X90, light],
		["cyl", Vector3(0.07, 0.07, 0.055), Vector3(0, 0, -0.2), X90, light],
		["cyl", Vector3(0.04, 0.02, 0), Vector3(0, 0, -0.236), X90, Color(0.05, 0.05, 0.08)],
		["cyl", Vector3(0.025, 0.021, 0), Vector3(0, 0, -0.238), X90, Color(1, 0.95, 0.5), true],
	])

static func _flower_model() -> Node3D:
	var parts := [
		["cyl", Vector3(0.012, 0.22, 0), Vector3(0, 0.08, 0), Vector3.ZERO, Color(0.2, 0.65, 0.2)],
		["box", Vector3(0.07, 0.01, 0.035), Vector3(0.035, 0.03, 0), Vector3(0, 0, 25), Color(0.25, 0.75, 0.25)],
		["box", Vector3(0.07, 0.01, 0.035), Vector3(-0.035, 0.06, 0), Vector3(0, 0, -25), Color(0.25, 0.75, 0.25)],
		["sphere", Vector3(0.035, 0, 0), Vector3(0, 0.215, -0.01), Vector3.ZERO, Color(1.0, 0.95, 0.6), true],
	]
	for i in 8:
		var a := TAU * i / 8.0
		parts.append(["sphere", Vector3(0.032, 0, 0), Vector3(cos(a) * 0.05, 0.215 + sin(a) * 0.05, -0.005), Vector3.ZERO,
			Color(1.0, 0.35, 0.08) if i % 2 == 0 else Color(1.0, 0.6, 0.1), true])
	return _parts("FlowerModel", parts)

static func _bow_model() -> Node3D:
	# blocky pixel bow: a stack of cubes bent into an arc, a string and a nocked arrow
	var wood := Color(0.45, 0.3, 0.15)
	var parts := []
	for i in range(-6, 7):
		var y := i * 0.045
		var z := 0.0045 * i * i - 0.0
		parts.append(["box", Vector3(0.035, 0.05, 0.035), Vector3(0, y, z * 1.0 - 0.0), Vector3.ZERO, wood if absi(i) > 1 else Color(0.3, 0.2, 0.1)])
	parts.append(["box", Vector3(0.006, 0.56, 0.006), Vector3(0, 0, 0.17), Vector3.ZERO, Color(0.9, 0.9, 0.9)])
	parts.append(["box", Vector3(0.016, 0.016, 0.62), Vector3(0.025, 0.0, -0.13), Vector3.ZERO, Color(0.55, 0.38, 0.2)])
	parts.append(["box", Vector3(0.03, 0.03, 0.05), Vector3(0.025, 0.0, -0.45), Vector3.ZERO, Color(0.7, 0.7, 0.75)])
	return _parts("BowModel", parts)

static func _portal_model() -> Node3D:
	var white := Color(0.92, 0.92, 0.9)
	var grey := Color(0.25, 0.26, 0.28)
	return _parts("PortalGunModel", [
		["box", Vector3(0.12, 0.13, 0.36), Vector3(0, 0.08, 0.02), Vector3.ZERO, white],
		["sphere", Vector3(0.09, 0, 0), Vector3(0, 0.09, 0.19), Vector3.ZERO, white],
		["box", Vector3(0.045, 0.12, 0.06), Vector3(0, -0.02, 0.0), Vector3(-12, 0, 0), grey],
		["cyl", Vector3(0.05, 0.16, 0.035), Vector3(0, 0.08, -0.22), X90, grey],
		["cyl", Vector3(0.04, 0.05, 0), Vector3(0, 0.08, -0.32), X90, Color(0.4, 0.75, 1.0), true],
		["box", Vector3(0.012, 0.012, 0.12), Vector3(0.05, 0.12, -0.33), Vector3(0, 12, 0), white],
		["box", Vector3(0.012, 0.012, 0.12), Vector3(-0.05, 0.12, -0.33), Vector3(0, -12, 0), white],
		["box", Vector3(0.012, 0.012, 0.12), Vector3(0, 0.03, -0.33), Vector3(-12, 0, 0), white],
		["box", Vector3(0.1, 0.035, 0.16), Vector3(0, 0.0, -0.13), Vector3.ZERO, grey],
	])

static func _bfg_model() -> Node3D:
	var body := Color(0.33, 0.36, 0.33)
	var dark := Color(0.14, 0.15, 0.14)
	var green := Color(0.35, 1.0, 0.35)
	return _parts("BFGModel", [
		["box", Vector3(0.2, 0.2, 0.7), Vector3(0, 0.1, -0.1), Vector3.ZERO, body],
		["box", Vector3(0.24, 0.07, 0.4), Vector3(0, 0.24, -0.05), Vector3.ZERO, dark],
		["cyl", Vector3(0.1, 0.2, 0.08), Vector3(0, 0.1, -0.53), X90, dark],
		["cyl", Vector3(0.065, 0.02, 0), Vector3(0, 0.1, -0.635), X90, green, true],
		["box", Vector3(0.05, 0.12, 0.06), Vector3(0, -0.03, 0.0), Vector3(-10, 0, 0), dark],
		["box", Vector3(0.21, 0.04, 0.2), Vector3(0, 0.0, -0.32), Vector3.ZERO, dark],
		["box", Vector3(0.205, 0.07, 0.07), Vector3(0, 0.12, -0.22), Vector3.ZERO, green, true],
		["box", Vector3(0.205, 0.07, 0.07), Vector3(0, 0.12, -0.05), Vector3.ZERO, green, true],
		["box", Vector3(0.12, 0.12, 0.14), Vector3(0, 0.06, 0.26), Vector3.ZERO, body],
	])

static func _master_sword_model() -> Node3D:
	var blue := Color(0.2, 0.3, 0.75)
	var steel := Color(0.82, 0.84, 0.88)
	return _parts("MasterSwordModel", [
		["cyl", Vector3(0.018, 0.17, 0), Vector3(0, 0, 0.02), X90, blue],               # grip
		["sphere", Vector3(0.026, 0, 0), Vector3(0, 0, 0.11), Vector3.ZERO, blue],       # pommel
		["box", Vector3(0.22, 0.035, 0.04), Vector3(0, 0, -0.08), Vector3.ZERO, blue],   # guard
		["box", Vector3(0.05, 0.05, 0.05), Vector3(0.12, 0.0, -0.1), Vector3(0, 0, 45), blue],
		["box", Vector3(0.05, 0.05, 0.05), Vector3(-0.12, 0.0, -0.1), Vector3(0, 0, 45), blue],
		["sphere", Vector3(0.016, 0, 0), Vector3(0, 0.02, -0.08), Vector3.ZERO, Color(1.0, 0.85, 0.2), true],
		["box", Vector3(0.05, 0.012, 0.78), Vector3(0, 0, -0.49), Vector3.ZERO, steel],  # blade
		["box", Vector3(0.025, 0.012, 0.06), Vector3(0, 0, -0.9), Vector3(0, 45, 0), steel],
	])

static func _saber_model() -> Node3D:
	var metal := Color(0.7, 0.72, 0.75)
	return _parts("SaberModel", [
		["cyl", Vector3(0.019, 0.28, 0), Vector3(0, 0, 0.03), X90, metal],
		["cyl", Vector3(0.021, 0.08, 0), Vector3(0, 0, 0.02), X90, Color(0.12, 0.12, 0.13)],
		["cyl", Vector3(0.024, 0.04, 0), Vector3(0, 0, -0.1), X90, Color(0.15, 0.15, 0.16)],
		["cyl", Vector3(0.016, 1.0, 0.012), Vector3(0, 0, -0.62), X90, Color(0.4, 1.0, 0.45), true],
		["cyl", Vector3(0.007, 1.0, 0.006), Vector3(0, 0, -0.62), X90, Color(0.9, 1.0, 0.9), true],
	])

static func _awp_model() -> Node3D:
	var green := Color(0.28, 0.34, 0.24)
	var dark := Color(0.08, 0.08, 0.09)
	return _parts("AWPModel", [
		["box", Vector3(0.06, 0.1, 0.5), Vector3(0, 0.05, -0.05), Vector3.ZERO, green],
		["box", Vector3(0.055, 0.13, 0.28), Vector3(0, 0.02, 0.3), Vector3(-4, 0, 0), green],
		["box", Vector3(0.04, 0.1, 0.05), Vector3(0, -0.04, 0.02), Vector3(-15, 0, 0), dark],
		["box", Vector3(0.045, 0.08, 0.07), Vector3(0, -0.02, -0.14), Vector3.ZERO, dark],
		["cyl", Vector3(0.016, 0.55, 0), Vector3(0, 0.07, -0.55), X90, dark],
		["cyl", Vector3(0.03, 0.34, 0), Vector3(0, 0.15, -0.06), X90, dark],
		["cyl", Vector3(0.038, 0.06, 0), Vector3(0, 0.15, -0.24), X90, dark],
		["cyl", Vector3(0.034, 0.05, 0), Vector3(0, 0.15, 0.1), X90, dark],
		["box", Vector3(0.012, 0.012, 0.06), Vector3(0.035, 0.06, 0.05), Vector3(0, 0, 30), dark],
	])

static func _golden_gun_model() -> Node3D:
	var gold := Color(1.0, 0.78, 0.25)
	return _parts("GoldenGunModel", [
		["box", Vector3(0.035, 0.05, 0.2), Vector3(0, 0.05, -0.06), Vector3.ZERO, gold],
		["cyl", Vector3(0.012, 0.22, 0), Vector3(0, 0.06, -0.2), X90, gold],
		["box", Vector3(0.03, 0.11, 0.045), Vector3(0, -0.02, 0.01), Vector3(-12, 0, 0), gold],
		["cyl", Vector3(0.022, 0.03, 0), Vector3(0, 0.04, -0.03), Vector3(0, 0, 90), Color(0.85, 0.6, 0.15)],
		["box", Vector3(0.006, 0.04, 0.03), Vector3(0, 0.015, -0.035), Vector3.ZERO, gold],
	])

static func _ray_gun_model() -> Node3D:
	var red := Color(0.7, 0.12, 0.1)
	var steel := Color(0.65, 0.66, 0.7)
	return _parts("RayGunModel", [
		["cyl", Vector3(0.045, 0.16, 0.03), Vector3(0, 0.06, -0.08), X90, steel],
		["torus", Vector3(0.035, 0.055, 0), Vector3(0, 0.06, -0.06), X90, red],
		["torus", Vector3(0.03, 0.05, 0), Vector3(0, 0.06, -0.12), X90, red],
		["cyl", Vector3(0.016, 0.06, 0), Vector3(0, 0.06, -0.19), X90, Color(0.3, 1.0, 0.3), true],
		["box", Vector3(0.03, 0.1, 0.045), Vector3(0, -0.02, 0.0), Vector3(-15, 0, 0), red],
		["sphere", Vector3(0.035, 0, 0), Vector3(0, 0.06, 0.03), Vector3.ZERO, steel],
	])

static func _wand_model() -> Node3D:
	var wood := Color(0.35, 0.24, 0.16)
	var parts := [["cyl", Vector3(0.012, 0.13, 0.011), Vector3(0, 0, 0.0), X90, Color(0.25, 0.17, 0.11)]]
	for i in 3:
		parts.append(["torus", Vector3(0.009, 0.016, 0), Vector3(0, 0, 0.03 - i * 0.03), X90, wood])
	parts.append(["cyl", Vector3(0.009, 0.24, 0.004), Vector3(0, 0, -0.18), X90, wood])
	parts.append(["sphere", Vector3(0.014, 0, 0), Vector3(0, 0, 0.07), Vector3.ZERO, wood])
	return _parts("WandModel", parts)

static func _fork_model() -> Node3D:
	var steel := Color(0.85, 0.86, 0.9)
	var parts := [["box", Vector3(0.02, 0.008, 0.16), Vector3(0, 0, 0.02), Vector3.ZERO, steel],
		["box", Vector3(0.035, 0.006, 0.05), Vector3(0, 0, -0.08), Vector3.ZERO, steel]]
	for i in 4:
		parts.append(["box", Vector3(0.005, 0.005, 0.06), Vector3(-0.0135 + i * 0.009, 0, -0.13), Vector3.ZERO, steel])
	return _parts("ForkModel", parts)

static func _super_shotgun_model() -> Node3D:
	var steel := Color(0.25, 0.25, 0.27)
	var wood := Color(0.42, 0.24, 0.12)
	return _parts("SuperShotgunModel", [
		["cyl", Vector3(0.019, 0.62, 0), Vector3(0.02, 0.06, -0.38), X90, steel],
		["cyl", Vector3(0.019, 0.62, 0), Vector3(-0.02, 0.06, -0.38), X90, steel],
		["box", Vector3(0.07, 0.05, 0.14), Vector3(0, 0.05, -0.02), Vector3.ZERO, steel],
		["box", Vector3(0.06, 0.05, 0.22), Vector3(0, 0.02, -0.22), Vector3.ZERO, wood],
		["box", Vector3(0.05, 0.11, 0.3), Vector3(0, -0.02, 0.18), Vector3(-10, 0, 0), wood],
	])

static func _pulse_rifle_model() -> Node3D:
	var olive := Color(0.25, 0.27, 0.22)
	var dark := Color(0.1, 0.1, 0.1)
	return _parts("PulseRifleModel", [
		["box", Vector3(0.08, 0.12, 0.55), Vector3(0, 0.05, -0.18), Vector3.ZERO, olive],
		["box", Vector3(0.07, 0.07, 0.3), Vector3(0, -0.03, -0.32), Vector3.ZERO, dark],
		["cyl", Vector3(0.012, 0.12, 0), Vector3(0, 0.08, -0.5), X90, dark],
		["box", Vector3(0.05, 0.11, 0.05), Vector3(0, -0.04, 0.0), Vector3(-12, 0, 0), dark],
		["box", Vector3(0.05, 0.04, 0.26), Vector3(0, 0.08, 0.2), Vector3.ZERO, dark],
		["box", Vector3(0.05, 0.03, 0.04), Vector3(-0.0, 0.125, -0.02), Vector3.ZERO, Color(1.0, 0.15, 0.1), true],
	])

static func _rocket_launcher_model() -> Node3D:
	var body := Color(0.32, 0.3, 0.26)
	var dark := Color(0.12, 0.12, 0.12)
	return _parts("RocketLauncherModel", [
		["cyl", Vector3(0.06, 0.8, 0), Vector3(0, 0.1, -0.2), X90, body],
		["cyl", Vector3(0.068, 0.08, 0), Vector3(0, 0.1, -0.6), X90, dark],
		["box", Vector3(0.05, 0.11, 0.05), Vector3(0, -0.02, 0.0), Vector3(-10, 0, 0), dark],
		["box", Vector3(0.05, 0.1, 0.05), Vector3(0, -0.02, -0.25), Vector3.ZERO, dark],
		["box", Vector3(0.04, 0.04, 0.12), Vector3(0.07, 0.14, -0.1), Vector3.ZERO, dark],
	])

static func _railgun_model() -> Node3D:
	var body := Color(0.3, 0.32, 0.35)
	var green := Color(0.2, 1.0, 0.4)
	var parts := [["box", Vector3(0.07, 0.1, 0.6), Vector3(0, 0.06, -0.18), Vector3.ZERO, body],
		["cyl", Vector3(0.02, 0.35, 0), Vector3(0, 0.07, -0.6), X90, body],
		["box", Vector3(0.05, 0.11, 0.05), Vector3(0, -0.03, 0.0), Vector3(-12, 0, 0), Color(0.1, 0.1, 0.1)]]
	for i in 5:
		parts.append(["torus", Vector3(0.03, 0.045, 0), Vector3(0, 0.07, -0.45 - i * 0.06), X90, green, true])
	return _parts("RailgunModel", parts)

static func _flak_cannon_model() -> Node3D:
	var gold := Color(0.75, 0.5, 0.15)
	var dark := Color(0.15, 0.13, 0.1)
	return _parts("FlakCannonModel", [
		["box", Vector3(0.12, 0.14, 0.5), Vector3(0, 0.07, -0.15), Vector3.ZERO, gold],
		["cyl", Vector3(0.07, 0.2, 0), Vector3(0, 0.07, -0.45), X90, dark],
		["cyl", Vector3(0.08, 0.1, 0), Vector3(0, 0.07, 0.0), Vector3(0, 0, 90), dark],
		["box", Vector3(0.05, 0.11, 0.05), Vector3(0, -0.04, 0.0), Vector3(-12, 0, 0), dark],
		["box", Vector3(0.05, 0.06, 0.1), Vector3(0, -0.02, -0.3), Vector3.ZERO, dark],
	])

static func _noisy_cricket_model() -> Node3D:
	var silver := Color(0.8, 0.82, 0.86)
	return _parts("NoisyCricketModel", [
		["box", Vector3(0.025, 0.03, 0.09), Vector3(0, 0.03, -0.035), Vector3.ZERO, silver],
		["box", Vector3(0.02, 0.05, 0.025), Vector3(0, 0.0, 0.0), Vector3(-10, 0, 0), silver],
		["cyl", Vector3(0.014, 0.02, 0), Vector3(0, 0.03, -0.085), X90, Color(0.4, 0.8, 1.0), true],
	])

static func _proton_model() -> Node3D:
	var grey := Color(0.35, 0.35, 0.37)
	var yellow := Color(0.9, 0.75, 0.1)
	return _parts("ProtonWandModel", [
		["box", Vector3(0.07, 0.08, 0.36), Vector3(0, 0.05, -0.12), Vector3.ZERO, grey],
		["cyl", Vector3(0.025, 0.2, 0), Vector3(0, 0.06, -0.38), X90, Color(0.2, 0.2, 0.2)],
		["box", Vector3(0.03, 0.03, 0.08), Vector3(0.05, 0.08, -0.1), Vector3.ZERO, yellow],
		["box", Vector3(0.04, 0.1, 0.05), Vector3(0, -0.03, 0.0), Vector3(-12, 0, 0), Color(0.1, 0.1, 0.1)],
		["box", Vector3(0.04, 0.09, 0.04), Vector3(0, -0.02, -0.24), Vector3.ZERO, Color(0.1, 0.1, 0.1)],
		["cyl", Vector3(0.012, 0.02, 0), Vector3(0, 0.06, -0.485), X90, Color(1.0, 0.6, 0.2), true],
	])

static func _blaster_model() -> Node3D:
	var black := Color(0.08, 0.08, 0.09)
	return _parts("BlasterModel", [
		["box", Vector3(0.04, 0.06, 0.2), Vector3(0, 0.05, -0.07), Vector3.ZERO, black],
		["cyl", Vector3(0.018, 0.1, 0.012), Vector3(0, 0.05, -0.21), X90, black],
		["cyl", Vector3(0.012, 0.12, 0), Vector3(0, 0.1, -0.06), X90, Color(0.25, 0.25, 0.27)],
		["box", Vector3(0.035, 0.11, 0.045), Vector3(0, -0.02, 0.01), Vector3(-18, 0, 0), Color(0.35, 0.2, 0.1)],
	])

static func _zapper_model() -> Node3D:
	var orange := Color(1.0, 0.45, 0.1)
	return _parts("ZapperModel", [
		["box", Vector3(0.045, 0.06, 0.2), Vector3(0, 0.05, -0.06), Vector3.ZERO, orange],
		["cyl", Vector3(0.022, 0.08, 0), Vector3(0, 0.05, -0.19), X90, orange],
		["box", Vector3(0.04, 0.12, 0.05), Vector3(0, -0.02, 0.01), Vector3(-15, 0, 0), orange],
		["box", Vector3(0.02, 0.03, 0.025), Vector3(0, 0.015, -0.035), Vector3.ZERO, Color(0.15, 0.15, 0.15)],
	])

static func _buster_sword_model() -> Node3D:
	var steel := Color(0.7, 0.72, 0.75)
	return _parts("BusterSwordModel", [
		["cyl", Vector3(0.02, 0.26, 0), Vector3(0, 0, 0.04), X90, Color(0.2, 0.12, 0.08)],
		["box", Vector3(0.1, 0.05, 0.06), Vector3(0, 0, -0.12), Vector3.ZERO, Color(0.4, 0.4, 0.42)],
		["box", Vector3(0.24, 0.025, 1.2), Vector3(0.06, 0, -0.75), Vector3.ZERO, steel],
		["sphere", Vector3(0.018, 0, 0), Vector3(-0.02, 0.02, -0.25), Vector3.ZERO, Color(0.85, 0.85, 0.9)],
		["sphere", Vector3(0.018, 0, 0), Vector3(-0.02, 0.02, -0.33), Vector3.ZERO, Color(0.85, 0.85, 0.9)],
	])

## Buster Sword (FF7): too big to swing fast - wide, heavy horizontal sweeps.
static func _bsword_poses() -> Array:
	var idle := [Vector3(0.2, -0.3, -0.38), Vector3(-0.15, 0.95, -0.25), Vector3(1, 0.1, 0.3)]
	var P := {
		"swing": [[0.0] + idle, [0.15, Vector3(0.32, -0.12, -0.3), Vector3(1, 0.4, 0.2), Vector3(0, 0.6, 0.8)],
			[0.3, Vector3(0.03, -0.18, -0.48), Vector3(-0.5, 0.3, -0.8), Vector3(0.2, 1, 0)],
			[0.42, Vector3(-0.22, -0.26, -0.4), Vector3(-1, -0.1, -0.3), Vector3(0, 1, -0.2)],
			[0.8] + idle],
		"swing_alt": [[0.0] + idle, [0.16, Vector3(0.18, 0.0, -0.36), Vector3(0.05, 1, 0.35), Vector3(1, 0, 0)],
			[0.32, Vector3(0.06, -0.22, -0.5), Vector3(0, 0.3, -0.95), Vector3(1, 0, 0)],
			[0.44, Vector3(0.04, -0.34, -0.44), Vector3(-0.1, -0.8, -0.6), Vector3(1, 0, 0)],
			[0.8] + idle],
		"draw": [[0.0, Vector3(0.3, 0.05, -0.1), Vector3(0.1, 1, 0.6), Vector3(1, 0, 0)], [0.45] + idle],
	}
	return [idle, P]

## Canonical items for the procedural weapons (grip = origin, already in the canonical frame).
func _fiction_items() -> Dictionary:
	var fore := Vector3(0, 1, 0)
	# "src" models: the user's own meshes (myassets/weapons/new), auto PSX-ified into the canonical
	# frame by PsxBake (see tools/weapon_sources.gd). "grip" is where the right fist sits on the
	# baked mesh; left / muzzle are relative to it. "build" ones are still procedural.
	return {
		"lancer": {"src": "lancer", "build": _src.bind("lancer"), "grip": Vector3(0, -0.12, 0.40), "thumb": _tilt_thumb(15),
			"left": {"pos": Vector3(0, 0.1, -0.45), "palm": fore, "thumb": Vector3(0, 0, -1)}, "muzzle": Vector3(0, 0.19, -0.95)},
		"buster": {"src": "buster", "build": _src.bind("buster"), "grip": Vector3(0, 0, 0.04), "thumb": Vector3(0, 1, 0), "curl": 0.95, "muzzle": Vector3(0, 0, -0.2)},
		"flower": {"src": "flower", "build": _src.bind("flower"), "grip": Vector3(0, -0.09, 0.07), "thumb": Vector3(0, 1, 0), "curl": 0.85, "muzzle": Vector3(0, 0.14, -0.14)},
		"bow": {"src": "bow", "build": _bow_src, "grip": Vector3(0, 0, -0.05), "thumb": Vector3(0, 1, 0), "curl": 0.95, "tp_rot": Vector3(0, 0, -25),
			"left": {"pos": Vector3(0.0, 0.0, 0.14), "palm": Vector3(1, 0, 0), "thumb": Vector3(0, 1, 0), "curl": 0.6}, "muzzle": Vector3(0.025, 0, -0.46)},
		"portal_gun": {"src": "portal_gun", "build": _src.bind("portal_gun"), "grip": Vector3(0, -0.06, 0.02), "thumb": _tilt_thumb(12),
			"left": {"pos": Vector3(0, -0.03, -0.17), "palm": fore, "thumb": Vector3(0, 0, -1)}, "muzzle": Vector3(0, 0.09, -0.34)},
		"bfg": {"src": "bfg", "build": _src.bind("bfg"), "grip": Vector3(0, -0.12, 0.05), "thumb": _tilt_thumb(10),
			"left": {"pos": Vector3(0, 0.04, -0.4), "palm": fore, "thumb": Vector3(0, 0, -1)}, "muzzle": Vector3(0, 0.17, -0.52)},
		"awp": {"src": "awp", "build": _src.bind("awp"), "grip": Vector3(0, -0.06, 0.37), "thumb": _tilt_thumb(18),
			"left": {"pos": Vector3(0, 0.03, -0.39), "palm": fore, "thumb": Vector3(0, 0, -1)}, "muzzle": Vector3(0, 0.085, -0.99)},
		"golden_gun": {"src": "golden_gun", "build": _src.bind("golden_gun"), "grip": Vector3(0, -0.02, 0.09), "thumb": _tilt_thumb(8),
			"left": {"pos": Vector3(-0.03, -0.02, 0.0), "palm": Vector3(1, 0, 0), "thumb": _tilt_thumb(8), "curl": 0.8}, "muzzle": Vector3(0, 0.085, -0.26)},
		"ray_gun": {"src": "ray_gun", "build": _src.bind("ray_gun"), "grip": Vector3(0, -0.05, 0.07), "thumb": _tilt_thumb(22), "muzzle": Vector3(0, 0.08, -0.21)},
		"wand": {"src": "wand", "build": _src.bind("wand"), "grip": Vector3(0, 0, 0.12), "thumb": Vector3(0, 0, -1), "curl": 0.95, "muzzle": Vector3(0, 0, -0.31)},
		"fork": {"src": "fork", "build": _src.bind("fork"), "grip": Vector3(0, 0, 0.15), "thumb": Vector3(0, 0, -1), "curl": 0.95, "muzzle": Vector3(0, 0, -0.42)},
		"super_shotgun": {"src": "super_shotgun", "build": _src.bind("super_shotgun"), "grip": Vector3(0, -0.02, 0.30), "thumb": _tilt_thumb(15),
			"left": {"pos": Vector3(0, 0.01, -0.33), "palm": fore, "thumb": Vector3(0, 0, -1)}, "muzzle": Vector3(0, 0.06, -0.82)},
		"pulse_rifle": {"src": "pulse_rifle", "build": _src.bind("pulse_rifle"), "grip": Vector3(0, -0.08, 0.02), "thumb": _tilt_thumb(15),
			"left": {"pos": Vector3(0, 0.0, -0.27), "palm": fore, "thumb": Vector3(0, 0, -1)}, "muzzle": Vector3(0, 0.06, -0.47)},
		"rocket_launcher": {"src": "rocket_launcher", "build": _src.bind("rocket_launcher"), "grip": Vector3(0, -0.08, 0.15), "thumb": _tilt_thumb(10),
			"left": {"pos": Vector3(0, 0.06, -0.32), "palm": Vector3(1, 0, 0), "thumb": _tilt_thumb(5), "curl": 0.85}, "muzzle": Vector3(0, 0.14, -0.55)},
		"railgun": {"src": "railgun", "build": _src.bind("railgun"), "grip": Vector3(0, -0.1, 0.1), "thumb": _tilt_thumb(15),
			"left": {"pos": Vector3(0, 0.03, -0.35), "palm": fore, "thumb": Vector3(0, 0, -1)}, "muzzle": Vector3(0, 0.08, -0.5)},
		"flak_cannon": {"src": "flak_cannon", "build": _src.bind("flak_cannon"), "grip": Vector3(0, -0.085, 0.025), "thumb": _tilt_thumb(15),
			"left": {"pos": Vector3(0, 0.11, -0.2), "palm": Vector3(1, 0, 0), "thumb": _tilt_thumb(5), "curl": 0.85}, "muzzle": Vector3(0, 0.145, -0.3)},
		"noisy_cricket": {"src": "noisy_cricket", "build": _src.bind("noisy_cricket"), "grip": Vector3(0, -0.015, 0.025), "thumb": _tilt_thumb(15), "curl": 0.95, "muzzle": Vector3(0, 0.038, -0.075)},
		"proton": {"src": "proton", "build": _src.bind("proton"), "grip": Vector3(0, -0.01, 0.05), "thumb": _tilt_thumb(15),
			"left": {"pos": Vector3(0, 0.0, -0.2), "palm": Vector3(1, 0, 0), "thumb": _tilt_thumb(5), "curl": 0.85}, "muzzle": Vector3(0, 0.01, -0.3)},
		"dl44": {"src": "dl44", "build": _src.bind("dl44"), "grip": Vector3(0, -0.043, 0.113), "thumb": _tilt_thumb(22), "muzzle": Vector3(0, 0.096, -0.27)},
		"zapper": {"src": "zapper", "build": _src.bind("zapper"), "grip": Vector3(0, -0.025, 0.075), "thumb": _tilt_thumb(25), "muzzle": Vector3(0, 0.08, -0.205)},
		"buster_sword": {"src": "buster_sword", "build": _src.bind("buster_sword"), "grip": Vector3(0, 0, 0.62), "thumb": Vector3(0, 0, -1), "curl": 0.95, "tp_rot": Vector3(12, 0, 0), "muzzle": Vector3(0, 0, -1.39)},
		"master_sword": {"src": "master_sword", "build": _src.bind("master_sword"), "grip": Vector3(0, 0, 0.42), "thumb": Vector3(0, 0, -1), "curl": 0.95, "tp_rot": Vector3(12, 0, 0), "muzzle": Vector3(0, 0, -0.94)},
		"lightsaber": {"src": "lightsaber", "build": _saber_src, "grip": Vector3(0, 0, 0.04), "thumb": Vector3(0, 0, -1), "curl": 0.95, "tp_rot": Vector3(-10, 0, 0), "muzzle": Vector3(0, 0, -1.1)},
	}

## A baked source model (PsxBake) as a node; `extra` parts are in the baked mesh's own frame.
static func _src(id: String, extra: Array = []) -> Node3D:
	var root := _parts("Src_" + id, extra) if not extra.is_empty() else Node3D.new()
	root.name = "Src_" + id
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = WeaponSources.mesh(id)
	root.add_child(mi)
	return root

## Minecraft bow with a nocked Minecraft arrow on the string.
static func _bow_src() -> Node3D:
	var root := _src("bow")
	var arrow := MeshInstance3D.new()
	arrow.name = "Arrow"
	arrow.mesh = WeaponSources.mesh("arrow")
	arrow.position = Vector3(0.025, 0.0, 0.09 - 0.3)
	arrow.rotation_degrees = WeaponSources.ARROW_ROT
	arrow.scale = Vector3(0.35, 0.35, 1.0)   # Minecraft's fletching is drawn huge
	root.add_child(arrow)
	return root

## Phantom Menace hilt with the game's own glowing blade.
static func _saber_src() -> Node3D:
	return _src("lightsaber", [
		["cyl", Vector3(0.016, 1.0, 0.012), Vector3(0, 0, -0.64), X90, Color(0.4, 1.0, 0.45), true],
		["cyl", Vector3(0.007, 1.0, 0.006), Vector3(0, 0, -0.64), X90, Color(0.9, 1.0, 0.9), true],
	])

func _weapons() -> void:
	var I := _items()
	I.merge(_fiction_items())
	var specs := [
		{"id": "pistol", "name": "Pistol", "game": "Standard Issue", "behavior": "gun", "style": "pistol", "view": func(): return _retro_view("pistol"),
			"world": func(): return _canon_world(I["pistol"], "PistolWorld"),
			"stats": {"damage": 34.0, "fire_rate": 5.5, "automatic": false, "spread": 1.4, "magazine": 12, "recoil": 1.6, "zoom_fov": 60.0, "bot_range": 13.0, "fallback_sound": "shot", "sound_pitch": 1.3}},
		{"id": "smg", "name": "SMG", "game": "Standard Issue", "behavior": "gun", "style": "rifle", "view": func(): return _retro_view("smg"),
			"world": func(): return _canon_world(I["smg"], "SMGWorld"),
			"stats": {"damage": 22.0, "fire_rate": 13.0, "automatic": true, "spread": 2.6, "magazine": 32, "recoil": 0.6, "max_range": 70.0, "zoom_fov": 60.0, "bot_range": 10.0, "fallback_sound": "shot", "sound_pitch": 1.25}},
		{"id": "shotgun", "name": "Pump Shotgun", "game": "Standard Issue", "behavior": "gun", "style": "rifle", "view": func(): return _retro_view("shotgun"),
			"world": func(): return _canon_world(I["shotgun"], "ShotgunWorld"),
			"stats": {"damage": 17.0, "pellets": 10, "fire_rate": 1.35, "automatic": false, "spread": 4.5, "ads_spread_mult": 0.6, "magazine": 7, "shell_reload": true, "recoil": 4.5, "max_range": 45.0, "zoom_fov": 65.0, "bot_range": 7.0, "fallback_sound": "heavy", "sound_pitch": 0.8}},
		{"id": "assault_rifle", "name": "Assault Rifle", "game": "Standard Issue", "behavior": "gun", "style": "rifle", "view": func(): return _retro_view("rifle"),
			"world": func(): return _canon_world(I["rifle"], "RifleWorld"),
			"stats": {"damage": 28.0, "fire_rate": 10.0, "automatic": true, "spread": 1.8, "magazine": 30, "recoil": 0.9, "zoom_fov": 50.0, "bot_range": 16.0, "fallback_sound": "shot", "sound_pitch": 1.0}},
		{"id": "needler", "name": "Needler", "game": "Halo", "behavior": "needler", "style": "pistol",
			"view": func(): return _gun_view(I["needler_fp"], "NeedlerView", Vector3(0.14, -0.15, -0.40), Vector3(2, 4, 0), "pistol"),
			"world": func(): return _canon_world(I["needler"], "NeedlerWorld"),
			"stats": {"damage": 11.0, "fire_rate": 8.6, "automatic": true, "spread": 2.0, "magazine": 19, "reload_time": 2.4, "recoil": 0.3, "can_aim": false,
				"projectile_speed": 34.0, "homing": 6.0, "supercombine_count": 6, "supercombine_damage": 150.0, "show_tracer": false,
				"tracer_color": Color(1.0, 0.35, 0.9), "bot_range": 18.0, "fallback_sound": "laser", "sound_pitch": 1.9}},
		{"id": "gravity_gun", "name": "Gravity Gun", "game": "Half-Life 2", "behavior": "gravity", "style": "heavy",
			"view": func(): return _gun_view(I["gravity_gun"].merged({"scale": 0.8}), "GravityGunView", Vector3(0.12, -0.24, -0.44), Vector3(1, 3, 0), "rifle"),
			"world": func(): return _canon_world(I["gravity_gun"], "GravityGunWorld"),
			"stats": {"damage": 0.0, "fire_rate": 2.0, "can_aim": false, "magazine": 0, "show_tracer": false, "tracer_color": Color(1.0, 0.6, 0.15),
				"bot_range": 15.0, "fallback_sound": "heavy", "sound_pitch": 1.6}},
		{"id": "frag_grenade", "name": "Frag Grenade", "game": "Halo", "behavior": "grenade", "hold": "throwable", "style": "throwable", "tp": "throw",
			"view": func(): return _ik_view(I["frag_grenade"], "FragView", Vector3(0.15, -0.13, -0.32), Vector3(-10, 0, 0), _keys_throw()),
			"world": func(): return _canon_world(I["frag_grenade"], "FragWorld"),
			"stats": {"fire_rate": 1.1, "can_aim": false, "magazine": 0, "projectile_speed": 17.0, "fuse_time": 1.8, "max_fuse": 4.0, "splash_radius": 5.5, "splash_damage": 180.0,
				"show_tracer": false, "bot_range": 15.0, "fallback_sound": "swing", "sound_pitch": 1.0}},
		{"id": "plasma_grenade", "name": "Plasma Grenade", "game": "Halo", "behavior": "grenade", "hold": "throwable", "style": "throwable", "tp": "throw",
			"view": func(): return _ik_view(I["plasma_grenade"], "PlasmaView", Vector3(0.15, -0.13, -0.32), Vector3(-10, 0, 0), _keys_throw()),
			"world": func(): return _canon_world(I["plasma_grenade"], "PlasmaWorld"),
			"stats": {"fire_rate": 1.1, "can_aim": false, "magazine": 0, "projectile_speed": 16.0, "fuse_time": 2.5, "max_fuse": 4.5, "sticky": true, "splash_radius": 4.5, "splash_damage": 200.0,
				"show_tracer": false, "bot_range": 14.0, "fallback_sound": "swing", "sound_pitch": 0.9}},
		{"id": "crowbar", "name": "Crowbar", "game": "Half-Life", "behavior": "melee", "hold": "melee", "style": "melee", "tp": "melee_hook",
			"view": func(): return _melee_view(I["crowbar"], "CrowbarView", _crowbar_poses()[0], _crowbar_poses()[1], Vector3(0, 0.05, 0)),
			"world": func(): return _melee_world(I["crowbar"], "CrowbarWorld", _crowbar_poses(), "melee_hook"),
			"stats": {"damage": 55.0, "fire_rate": 3.0, "can_aim": false, "magazine": 0, "melee_range": 2.6, "lunge_range": 4.2, "battery_per_lunge": 0.0, "show_tracer": false, "bot_range": 2.0, "fallback_sound": "swing", "sound_pitch": 1.0}},
		{"id": "energy_sword", "name": "Energy Sword", "game": "Halo", "behavior": "melee", "hold": "melee", "style": "melee", "tp": "sword_attack",
			"view": func(): return _melee_view(I["energy_sword"].merged({"scale": 0.85}), "EnergySwordView", _esword_poses()[0], _esword_poses()[1], Vector3(0, 0.06, 0)),
			"world": func(): return _melee_world(I["energy_sword"], "EnergySwordWorld", _esword_poses()),
			"stats": {"damage": 200.0, "fire_rate": 1.4, "can_aim": false, "magazine": 0, "melee_range": 2.2, "lunge_range": 6.0, "battery_per_lunge": 10.0,
				"show_tracer": false, "tracer_color": Color(0.3, 0.7, 1.0), "bot_range": 1.5, "fallback_sound": "swing", "sound_pitch": 0.7}},
		# ---- fiction weapons (procedural placeholder models, see _fiction_items)
		{"id": "zapper", "name": "Zapper", "game": "Duck Hunt", "behavior": "gun", "style": "pistol",
			"view": func(): return _gun_view(I["zapper"], "ZapperView", Vector3(0.17, -0.2, -0.48), Vector3(3, 5, 0), "pistol"),
			"world": func(): return _canon_world(I["zapper"], "ZapperWorld"),
			"stats": {"damage": 55.0, "fire_rate": 3.0, "spread": 0.3, "magazine": 3, "reload_time": 1.2, "recoil": 1.0, "zoom_fov": 50.0,
				"bot_range": 22.0, "fallback_sound": "laser", "sound_pitch": 1.8, "show_tracer": false}},
		{"id": "super_shotgun", "name": "Super Shotgun", "game": "Doom", "behavior": "gun", "style": "rifle",
			"view": func(): return _gun_view(I["super_shotgun"], "SuperShotgunView", CENTER_ANCHOR, Vector3.ZERO, "rifle", {}, [], 2.0),
			"world": func(): return _canon_world(I["super_shotgun"], "SuperShotgunWorld"),
			"stats": {"damage": 11.0, "pellets": 20, "spread": 11.0, "fire_rate": 0.9, "magazine": 2, "reload_time": 1.4, "recoil": 5.0, "can_aim": false,
				"bot_range": 8.0, "fallback_sound": "heavy", "sound_pitch": 0.8}},
		{"id": "pulse_rifle", "name": "M41A Pulse Rifle", "game": "Aliens", "behavior": "gun", "style": "rifle",
			"view": func(): return _gun_view(I["pulse_rifle"], "PulseRifleView", Vector3(0.17, -0.3, -0.44), Vector3(5, 5, 0), "rifle"),
			"world": func(): return _canon_world(I["pulse_rifle"], "PulseRifleWorld"),
			"stats": {"damage": 19.0, "fire_rate": 14.0, "automatic": true, "spread": 2.4, "magazine": 99, "reload_time": 2.0, "recoil": 0.5, "zoom_fov": 50.0,
				"bot_range": 16.0, "fallback_sound": "shot", "sound_pitch": 1.25, "tracer_color": Color(1.0, 0.85, 0.5)}},
		# Quake II (PlayStation) model: centred like the other Quake guns, low enough that the stock stays out of view
		{"id": "railgun", "name": "Railgun", "game": "Quake II", "behavior": "gun", "style": "rifle",
			"view": func(): return _gun_view(I["railgun"], "RailgunView", Vector3(0.0, -0.42, -0.62), Vector3.ZERO, "rifle", {}, [], 1.8),
			"world": func(): return _canon_world(I["railgun"], "RailgunWorld"),
			"stats": {"can_aim": false, "damage": 100.0, "fire_rate": 0.65, "spread": 0.0, "magazine": 10, "reload_time": 2.0, "recoil": 2.0, "zoom_fov": 30.0,
				"ads_spread_mult": 0.0, "bot_range": 35.0, "fallback_sound": "rail", "sound_pitch": 1.0, "tracer_color": Color(0.3, 1.0, 0.5),
				"rail_trail": true}},
		{"id": "rocket_launcher", "name": "Rocket Launcher", "game": "Quake", "behavior": "projectile", "style": "heavy",
			"view": func(): return _gun_view(I["rocket_launcher"], "RocketLauncherView", CENTER_ANCHOR, Vector3.ZERO, "rifle", {}, [], 1.8),
			"world": func(): return _canon_world(I["rocket_launcher"], "RocketLauncherWorld"),
			"stats": {"damage": 100.0, "fire_rate": 1.25, "magazine": 4, "reload_time": 2.4, "can_aim": false, "projectile_kind": "rocket", "projectile_speed": 26.0,
				"splash_damage": 90.0, "splash_radius": 3.2, "recoil": 2.0, "show_tracer": false, "bot_range": 18.0, "fallback_sound": "boom", "sound_pitch": 1.4}},
		{"id": "flak_cannon", "name": "Flak Cannon", "game": "Unreal Tournament", "behavior": "projectile", "style": "heavy",
			"view": func(): return _gun_view(I["flak_cannon"], "FlakCannonView", Vector3(0.19, -0.28, -0.44), Vector3(4, 5, 0), "rifle", {}, [], 1.6),
			"world": func(): return _canon_world(I["flak_cannon"], "FlakCannonWorld"),
			"stats": {"damage": 16.0, "pellets": 9, "spread": 7.0, "fire_rate": 1.1, "magazine": 10, "reload_time": 2.2, "can_aim": false, "projectile_kind": "flak",
				"projectile_speed": 45.0, "recoil": 3.0, "show_tracer": false, "bot_range": 12.0, "fallback_sound": "heavy", "sound_pitch": 1.1}},
		{"id": "proton_pack", "name": "Proton Pack", "game": "Ghostbusters", "behavior": "gun", "style": "heavy",
			"view": func(): return _gun_view(I["proton"], "ProtonPackView", Vector3(0.17, -0.27, -0.44), Vector3(4, 5, 0), "rifle", _keys_charger(0.25), ["fire"]),
			"world": func(): return _canon_world(I["proton"], "ProtonPackWorld"),
			"stats": {"damage": 7.0, "fire_rate": 22.0, "automatic": true, "spread": 1.2, "magazine": 150, "reload_time": 3.0, "max_range": 22.0, "recoil": 0.1, "can_aim": false,
				"bot_range": 16.0, "fallback_sound": "laser", "sound_pitch": 0.5, "tracer_color": Color(1.0, 0.55, 0.15)}},
		{"id": "dl44", "name": "DL-44 Blaster", "game": "Star Wars", "behavior": "projectile", "style": "pistol",
			"view": func(): return _gun_view(I["dl44"], "DL44View", Vector3(0.17, -0.2, -0.48), Vector3(3, 5, 0), "pistol"),
			"world": func(): return _canon_world(I["dl44"], "DL44World"),
			"stats": {"damage": 50.0, "fire_rate": 3.0, "magazine": 12, "reload_time": 1.6, "zoom_fov": 42.0, "projectile_kind": "bolt", "projectile_speed": 70.0,
				"recoil": 1.0, "show_tracer": false, "bot_range": 20.0, "fallback_sound": "laser", "sound_pitch": 0.9}},
		{"id": "noisy_cricket", "name": "Noisy Cricket", "game": "Men in Black", "behavior": "projectile", "style": "pistol",
			"view": func(): return _gun_view(I["noisy_cricket"], "NoisyCricketView", Vector3(0.15, -0.18, -0.42), Vector3(3, 5, 0), "pistol", {}, [], 3.5),
			"world": func(): return _canon_world(I["noisy_cricket"], "NoisyCricketWorld"),
			"stats": {"damage": 120.0, "fire_rate": 0.9, "magazine": 0, "can_aim": false, "projectile_kind": "cricket", "projectile_speed": 45.0,
				"splash_damage": 120.0, "splash_radius": 3.5, "self_push": 16.0, "recoil": 8.0, "show_tracer": false, "bot_range": 18.0, "fallback_sound": "boom", "sound_pitch": 1.7}},
		{"id": "buster_sword", "name": "Buster Sword", "game": "Final Fantasy VII", "behavior": "melee", "hold": "melee", "style": "melee", "tp": "sword_attack",
			"view": func(): return _melee_view(I["buster_sword"].merged({"scale": 0.8}), "BusterSwordView", _bsword_poses()[0], _bsword_poses()[1], Vector3(0, 0.1, -0.02)),
			"world": func(): return _melee_world(I["buster_sword"], "BusterSwordWorld", _bsword_poses()),
			"stats": {"damage": 200.0, "fire_rate": 1.1, "can_aim": false, "magazine": 0, "melee_range": 3.0, "show_tracer": false,
				"bot_range": 2.0, "fallback_sound": "swing", "sound_pitch": 0.6}},
		{"id": "awp", "name": "AWP", "game": "Counter-Strike", "behavior": "gun", "style": "rifle",
			"view": func(): return _gun_view(I["awp"], "AWPView", Vector3(0.18, -0.33, -0.5), Vector3(5, 4, 0), "rifle", _keys_sniper(), ["fire"]),
			"world": func(): return _canon_world(I["awp"], "AWPWorld"),
			"stats": {"damage": 115.0, "fire_rate": 0.75, "spread": 6.0, "ads_spread_mult": 0.02, "magazine": 10, "reload_time": 3.4, "recoil": 4.0,
				"zoom_fov": 18.0, "scoped": true, "headshot_mult": 2.0, "bot_range": 30.0, "fallback_sound": "rail", "sound_pitch": 0.7, "tracer_color": Color(1, 0.9, 0.6)}},
		{"id": "golden_gun", "name": "Golden Gun", "game": "GoldenEye 007", "behavior": "gun", "style": "pistol",
			"view": func(): return _gun_view(I["golden_gun"], "GoldenGunView", Vector3(0.17, -0.2, -0.5), Vector3(3, 5, 0), "pistol"),
			"world": func(): return _canon_world(I["golden_gun"], "GoldenGunWorld"),
			"stats": {"can_aim": false, "damage": 999.0, "fire_rate": 2.0, "spread": 0.4, "magazine": 1, "reload_time": 1.6, "recoil": 2.5, "zoom_fov": 50.0,
				"bot_range": 20.0, "fallback_sound": "shot", "sound_pitch": 0.75, "tracer_color": Color(1.0, 0.85, 0.3)}},
		{"id": "ray_gun", "name": "Ray Gun", "game": "Call of Duty: Zombies", "behavior": "projectile", "style": "pistol",
			"view": func(): return _gun_view(I["ray_gun"], "RayGunView", Vector3(0.17, -0.2, -0.5), Vector3(3, 5, 0), "pistol"),
			"world": func(): return _canon_world(I["ray_gun"], "RayGunWorld"),
			"stats": {"damage": 45.0, "fire_rate": 3.2, "magazine": 20, "reload_time": 2.6, "zoom_fov": 52.0, "projectile_kind": "raygun", "projectile_speed": 55.0,
				"splash_damage": 40.0, "splash_radius": 2.0, "recoil": 0.8, "show_tracer": false, "bot_range": 16.0, "fallback_sound": "laser", "sound_pitch": 1.3}},
		{"id": "wand", "name": "Elder Wand", "game": "Harry Potter", "behavior": "projectile", "style": "pistol",
			"view": func(): return _gun_view(I["wand"], "WandView", Vector3(0.15, -0.14, -0.42), Vector3(4, 2, 0), "pistol", _keys_wand(), ["fire", "reload"]),
			"world": func(): return _canon_world(I["wand"], "WandWorld"),
			"stats": {"damage": 200.0, "fire_rate": 0.9, "magazine": 0, "can_aim": false, "projectile_kind": "spell", "projectile_speed": 70.0,
				"recoil": 0.5, "show_tracer": false, "bot_range": 20.0, "fallback_sound": "laser", "sound_pitch": 0.6}},
		{"id": "fork", "name": "Fork", "game": "Corridor Digital", "behavior": "melee", "hold": "melee", "style": "melee", "tp": "sword_attack",
			"view": func(): return _melee_view(I["fork"], "ForkView", _fork_poses()[0], _fork_poses()[1], Vector3(0, 0.03, 0)),
			"world": func(): return _melee_world(I["fork"], "ForkWorld", _fork_poses()),
			"stats": {"damage": 200.0, "fire_rate": 2.6, "can_aim": false, "magazine": 0, "melee_range": 1.7, "show_tracer": false,
				"bot_range": 1.5, "fallback_sound": "swing", "sound_pitch": 1.5}},
		{"id": "lancer", "name": "Lancer", "game": "Gears of War", "behavior": "gun", "style": "rifle",
			"view": func(): return _gun_view(I["lancer"].merged({"scale": 0.85}), "LancerView", Vector3(0.18, -0.31, -0.48), Vector3(6, 5, 0), "rifle", _keys_lancer()),
			"world": func(): return _canon_world(I["lancer"], "LancerWorld"),
			"stats": {"damage": 26.0, "fire_rate": 10.5, "automatic": true, "spread": 2.0, "magazine": 60, "reload_time": 2.2, "recoil": 0.8, "can_aim": false,
				"alt_attack": "chainsaw", "bot_range": 14.0, "fallback_sound": "shot", "sound_pitch": 0.85, "tracer_color": Color(1.0, 0.75, 0.4)}},
		{"id": "mega_buster", "name": "Mega Buster", "game": "Mega Man", "behavior": "charge", "style": "pistol",
			"view": func(): return _gun_view(I["buster"].merged({"scale": 0.8}), "BusterView", Vector3(0.2, -0.25, -0.5), Vector3(3, 4, 0), "pistol", _keys_charger(0.4), ["fire", "reload"]),
			"world": func(): return _canon_world(I["buster"], "BusterWorld"),
			"stats": {"damage": 20.0, "fire_rate": 7.0, "magazine": 0, "can_aim": false, "projectile_kind": "buster", "projectile_speed": 34.0,
				"charge_time": 1.2, "charged_mult": 5.0, "min_charge": 0.0, "recoil": 0.4, "show_tracer": false, "tracer_color": Color(1.0, 0.95, 0.4),
				"bot_range": 16.0, "fallback_sound": "buster", "sound_pitch": 1.0}},
		{"id": "bow", "name": "Bow", "game": "Minecraft", "behavior": "charge", "style": "pistol",
			"view": func(): return _gun_view(I["bow"].merged({"scale": 0.7}), "BowView", Vector3(0.12, -0.17, -0.48), Vector3(0, 2, -18), "pistol", _keys_bow(), ["fire", "reload", "melee"]),
			"world": func(): return _canon_world(I["bow"], "BowWorld"),
			# Minecraft bow: a full draw takes a second; taps fire feeble arrows that drop short
			"stats": {"damage": 95.0, "fire_rate": 4.0, "magazine": 0, "can_aim": false, "projectile_kind": "arrow", "projectile_speed": 48.0,
				"charge_time": 1.0, "min_charge": 0.05, "headshot_mult": 1.5, "recoil": 0.6, "show_tracer": false,
				"bot_range": 22.0, "fallback_sound": "bow", "sound_pitch": 1.0}},
		{"id": "fire_flower", "name": "Fire Flower", "game": "Super Mario Bros.", "behavior": "projectile", "hold": "throwable", "style": "throwable", "tp": "throw",
			"view": func(): return _gun_view(I["flower"].merged({"scale": 0.6}), "FireFlowerView", Vector3(0.17, -0.2, -0.42), Vector3(-5, 0, 0), "pistol", _keys_flower(), ["fire", "reload"]),
			"world": func(): return _canon_world(I["flower"], "FireFlowerWorld"),
			"stats": {"damage": 50.0, "fire_rate": 3.5, "magazine": 0, "can_aim": false, "projectile_kind": "fireball", "projectile_speed": 15.0,
				"show_tracer": false, "tracer_color": Color(1.0, 0.5, 0.1), "bot_range": 10.0, "fallback_sound": "fireball", "sound_pitch": 1.0}},
		{"id": "portal_gun", "name": "Portal Gun", "game": "Portal", "behavior": "portal", "style": "heavy",
			"view": func(): return _gun_view(I["portal_gun"].merged({"scale": 0.9}), "PortalGunView", Vector3(0.18, -0.3, -0.5), Vector3(5, 5, 0), "rifle"),
			"world": func(): return _canon_world(I["portal_gun"], "PortalGunWorld"),
			"stats": {"damage": 0.0, "fire_rate": 3.0, "magazine": 0, "can_aim": false, "show_tracer": false, "tracer_color": Color(0.3, 0.7, 1.0),
				"bot_range": 14.0, "fallback_sound": "portal", "sound_pitch": 1.4}},
		{"id": "bfg", "name": "BFG 9000", "game": "Doom", "behavior": "projectile", "style": "heavy",
			"view": func(): return _gun_view(I["bfg"].merged({"scale": 0.72}), "BFGView", CENTER_ANCHOR + Vector3(0, -0.02, 0), Vector3.ZERO, "rifle", _keys_charger(2.4), [], 2.0),
			"world": func(): return _canon_world(I["bfg"], "BFGWorld"),
			"stats": {"damage": 0.0, "fire_rate": 0.8, "fire_delay": 0.75, "magazine": 4, "reload_time": 3.0, "can_aim": false, "projectile_kind": "bfg",
				"projectile_speed": 13.0, "splash_damage": 200.0, "splash_radius": 5.0, "recoil": 4.0, "show_tracer": false,
				"tracer_color": Color(0.4, 1.0, 0.4), "bot_range": 18.0, "fallback_sound": "laser", "sound_pitch": 0.45}},
		{"id": "master_sword", "name": "Master Sword", "game": "The Legend of Zelda", "behavior": "melee", "hold": "melee", "style": "melee", "tp": "sword_attack",
			"view": func(): return _melee_view(I["master_sword"], "MasterSwordView", _msword_poses()[0], _msword_poses()[1], Vector3(0, 0.11, -0.02)),
			"world": func(): return _melee_world(I["master_sword"], "MasterSwordWorld", _msword_poses()),
			"stats": {"damage": 60.0, "fire_rate": 2.2, "can_aim": false, "magazine": 0, "melee_range": 2.4, "sword_beam": true, "projectile_speed": 26.0,
				"show_tracer": false, "tracer_color": Color(0.55, 0.85, 1.0), "bot_range": 1.5, "fallback_sound": "swing", "sound_pitch": 1.1}},
		{"id": "lightsaber", "name": "Lightsaber", "game": "Star Wars", "behavior": "melee", "hold": "melee", "style": "melee", "tp": "sword_attack",
			"view": func(): return _melee_view(I["lightsaber"], "LightsaberView", _saber_poses()[0], _saber_poses()[1], Vector3(0, 0.12, -0.02)),
			"world": func(): return _melee_world(I["lightsaber"], "LightsaberWorld", _saber_poses()),
			"stats": {"damage": 200.0, "fire_rate": 1.8, "can_aim": false, "magazine": 0, "melee_range": 2.6, "alt_attack": "block",
				"show_tracer": false, "tracer_color": Color(0.4, 1.0, 0.45), "bot_range": 1.5, "fallback_sound": "saber", "sound_pitch": 1.0}},
	]
	# gun game order, easiest first: standard guns -> one-shot weapons -> the awkward ones
	# (spells, physics guns, Mega Man, Mario, the bow) -> the melee finale (Corridor's lightsaber duel)
	var order := [
		"pistol", "smg", "assault_rifle", "shotgun", "pulse_rifle", "zapper", "dl44", "ray_gun", "needler",
		"lancer", "proton_pack", "flak_cannon",
		"awp", "golden_gun", "railgun", "super_shotgun", "noisy_cricket", "rocket_launcher", "bfg",
		"wand", "gravity_gun", "portal_gun", "mega_buster", "fire_flower", "bow",
		"crowbar", "fork", "buster_sword", "master_sword", "energy_sword", "lightsaber"]
	# grenades aren't a rung: everyone carries one random kind on G (Player.GRENADE_DATA)
	var offhand := ["frag_grenade", "plasma_grenade"]
	# weapons left out of `order` are skipped (their specs stay here for later)
	specs = specs.filter(func(sp) -> bool: return order.has(sp["id"]) or offhand.has(sp["id"]))
	specs.sort_custom(func(a, b) -> bool: return (order + offhand).find(a["id"]) < (order + offhand).find(b["id"]))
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
		d.hold_style = s.get("style", "rifle")
		d.source_game = s.get("game", "")
		d.view_model = load(view_path)
		d.world_model = load(world_path)
		for k in s["stats"]:
			d.set(k, s["stats"][k])
		d.body_one_shot = s["id"] in BODY_ONE_SHOT
		d.one_shot_range = ONE_SHOT_RANGE.get(s["id"], 0.0)
		if WEAPON_SOUNDS.has(s["id"]):
			var snd: Array = WEAPON_SOUNDS[s["id"]]
			if snd[0] != "":
				d.fire_sound = load("res://audio/game/%s.ogg" % snd[0])
			if snd[1] != "":
				d.reload_sound = load("res://audio/game/%s.ogg" % snd[1])
			if snd.size() > 2:
				d.sound_pitch = snd[2]
		d.sounds = {}
		d.sound_db = {}
		if SOUNDS.has(s["id"]):
			for ev in SOUNDS[s["id"]]:
				var sv: Variant = SOUNDS[s["id"]][ev]
				if not sv is String:
					d.sounds[ev] = sv
					continue
				var st: AudioStream = load(SND + String(sv))
				assert(st != null, "missing sound " + String(sv))
				if SOUND_DB.has(sv):
					d.sound_db[ev] = SOUND_DB[sv]
				match ev:
					"fire":
						d.fire_sound = st
						d.sound_pitch = 1.0   # recorded for this gun: play it as it is
					"reload":
						d.reload_sound = st
					_:
						d.sounds[ev] = st
		var data_path := "res://weapons/data/%s.tres" % s["id"]
		_save(d, data_path)
		if order.has(s["id"]):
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
