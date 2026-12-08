## Root script for weapon model scenes (first-person view models and third-person world models).
## The player tells it what's happening (base state + one-shot actions); it plays whatever
## animation is mapped in `anim_map`. Missing animations are simply skipped, and the player
## adds procedural motion (bob/sway/recoil) on top.
class_name WeaponModel
extends Node3D

static var _body_tex: ImageTexture

## The RetroWeapons pack ships a diffuse map per gun, but its glTF export drops them: the
## material references nothing, so every gun body rendered as one flat slab of the material's
## grey. Keyed by the FBX material name ("Pistol_01_MI" -> "Pistol_01").
const PACK_ALBEDO := {
	"Pistol_01": "res://myassets/weapons/basic guns/RetroWeaponsPack/Guns/Pistol_01/Textures/Pistol_01_Albedo.png",
	"Rifle_01": "res://myassets/weapons/basic guns/RetroWeaponsPack/Guns/Rifle_01/Textures/Rifle_01_Albedo.png",
	"Shotgun_01": "res://myassets/weapons/basic guns/RetroWeaponsPack/Guns/Shotgun_01/Textures/Shotgun_01_Albedo.png",
	"SMG_01": "res://myassets/weapons/basic guns/RetroWeaponsPack/Guns/SMG_01/Textures/SMG_01_Albedo.png",
	"Projectiles": "res://myassets/weapons/basic guns/RetroWeaponsPack/Guns/AdditionalMeshes/Projectiles/Texture/Projectiles_Albedo.png",
}

const FINGER_BONES := ["index", "middle", "ring", "pinky", "thumb"]

## Gun finishes. Only surfaces with no map in the pack use these: tints are multiplied by the
## grain (mean ~0.74), so parts that would otherwise all be the same grey stay distinguishable.
const METAL_TINTS := [
	Color(0.74, 0.76, 0.78),   # bright steel
	Color(0.52, 0.56, 0.62),   # cold blued steel
	Color(0.58, 0.5, 0.38),    # desert tan
	Color(0.46, 0.5, 0.4),     # olive drab
	Color(0.4, 0.42, 0.45),    # plain gunmetal
	Color(0.62, 0.42, 0.32),   # worn copper
	Color(0.44, 0.47, 0.5),    # parkerised
]

signal action_finished(action: StringName)

@export var anim_player: AnimationPlayer
## Barrel tip. Tracers and muzzle flashes start here. Auto-found by name "Muzzle" if empty.
@export var muzzle: Node3D
## game state/action -> animation name in anim_player.
## Base loops: idle, walk, sprint, crouch_idle, crouch_walk, ads_idle, ads_walk
## One-shots: fire, ads_fire, ads_in, ads_out, reload, reload_start, reload_step, reload_end,
##            draw, melee, throw, swing, swing_alt, lunge
@export var anim_map: Dictionary = {}
## Base loops that should repeat.
@export var loop_states: PackedStringArray = ["idle", "walk", "sprint", "crouch_idle", "crouch_walk", "ads_idle", "ads_walk"]
@export var blend_time := 0.2
## Adds procedural bob/sway when walking (turn off if the animations already have it).
@export var procedural_bob := false
## Nodes shown only while the weapon is "loaded" (e.g. a grenade in hand), hidden after throwing.
@export var throwable_item: Node3D

@export_group("Hand IK (non-pack weapons)")
## Arms rig whose hands are solved onto the weapon's GripR/GripL ("fparms" for the first-person
## arms_rig). Empty = the view has its own authored hand animation (Retro Weapons Pack guns).
@export var ik_rig := ""
## Node the weapon hangs from. Profile rest pose and keys move this node; the hands follow it.
@export var ik_holder: Node3D
## Where the left hand goes on a one-handed weapon (out of view).
@export var ik_left_rest: Node3D
## Texture for the first-person arms (the arms pack's gloved or bare skin, same UV layout).
@export var arms_skin: Texture2D
@export_group("")
## Built-in key animation per action (action -> keyframes, see WeaponAnimProfile). A profile's
## keys for the same action replace these.
@export var default_keys: Dictionary = {}
@export var default_speeds: Dictionary = {}
## Same for the third-person model (keys move the weapon in the aim frame; the arms follow it).
@export var default_tp_keys: Dictionary = {}
## Left-hand reference per action (sampled from the arms packs' clips): [{t, pos, w}], pos in the
## weapon item's frame (origin = right grip). While the action plays, the left hand leaves its
## grip / rest by weight w and goes to pos - e.g. pulling and seating the magazine on a reload.
@export var left_keys: Dictionary = {}

## Left-hand keys in use: the scene's left_keys with the profile's fp_left on top. An action
## whose keys a profile replaces drops the scene's left-hand path (it was timed to the old keys)
## unless the profile brings its own.
var _left := {}
var _left_set := false

var hand_ik: HandIK
var _base := &"idle"
var _busy := &""

# --- animation profile layer (see WeaponAnimProfile / the Animation Editor)
var _locks: Array[GripLock] = []
var _orig := Transform3D.IDENTITY
var _orig_map := {}
var _rest := [Vector3.ZERO, Vector3.ZERO, 1.0]
var _keys := {}          # action -> keyframes
var _speeds := {}        # action -> speed
var _track := &""        # action whose keys are playing
var _track_t := 0.0      # time in clip/key time
var _track_rate := 1.0
var _track_len := 0.0
var _track_loop := false
var _offset := [Vector3.ZERO, Vector3.ZERO]
var _blend_from := [Vector3.ZERO, Vector3.ZERO]
var _blend_t := 1.0
var _bone_rest := {}      # bone -> [pos, rot_deg]
var _profile: WeaponAnimProfile
var _fp := true
var _base_alias := ""
var _bones := {}          # sampled key bone offsets: bone -> [pos, rot_deg]
var _bones_from := {}
var _bone_out := {}       # final: bone -> [pos, Quaternion]  (read by BoneOffsetModifier)
## When true the editor drives the pose (editor_pose) and nothing advances on its own.
var editor_mode := false

## The gun meshes in this pack ship with flat-colour materials: only the arms have an albedo
## texture, so the weapon itself read as one solid slab. Give those surfaces the tiled metal
## grain (the pack's colour stays as a tint) instead of inventing new art per weapon.
## The hands' albedo is one flat peach image, so in this bright flat grade they came out as the
## brightest, smoothest thing on screen. Pull them down a little to sit in the scene's values.
func _tint_hands() -> void:
	for n in find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if not (m is StandardMaterial3D):
				continue
			var s := m as StandardMaterial3D
			if s.albedo_texture == null or not s.albedo_texture.resource_path.contains("Arms"):
				continue
			if s.albedo_color.is_equal_approx(Color.WHITE):
				s.albedo_color = Color(0.82, 0.8, 0.78)

func _texture_gun_bodies() -> void:
	var seen := {}
	var tint := _body_tint()
	for n in find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		_texture_body_mat(mi.material_override, seen, tint)
		for i in mi.mesh.get_surface_count():
			_texture_body_mat(mi.mesh.surface_get_material(i), seen, tint)

## Stable finish per weapon: first-person and third-person scenes of the same gun hash the same,
## because the _view/_world suffix is dropped before hashing.
func _body_tint() -> Color:
	var key := get_scene_file_path().get_file().get_basename()
	key = key.trim_suffix("_view").trim_suffix("_world")
	if key == "":
		key = String(name)
	return METAL_TINTS[absi(key.hash()) % METAL_TINTS.size()]

func _texture_body_mat(m: Material, seen: Dictionary, tint: Color) -> void:
	if m == null or not (m is StandardMaterial3D):
		return
	var id := m.get_instance_id()
	if seen.has(id):
		return
	seen[id] = true
	var s := m as StandardMaterial3D
	# "keep": hand-picked colours (the procedural fiction weapons) stay as they are
	if s.albedo_texture != null or s.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or s.has_meta("keep"):
		return
	var tex := pack_albedo(String(s.resource_name))
	if tex != null:
		# real diffuse map: keep the UVs as the model authored them (no tiling), and drop the
		# pack's metallic so the map's own shading survives this flat, sky-lit grade.
		s.albedo_texture = tex
		s.albedo_color = Color.WHITE
		s.metallic = 0.0
		s.roughness = 0.85
		s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		return
	# no map for this surface: the pack ships these parts as a metal, and with a high metallic
	# factor the sky reflection swallows the diffuse colour, which is exactly why they read as
	# one solid slab. Keep only a hint of metal so the grain (and the part's own colour) shows.
	s.albedo_texture = _body_texture()
	s.albedo_color = Color(tint.r, tint.g, tint.b, s.albedo_color.a)
	s.metallic = 0.0
	s.roughness = 0.85
	s.uv1_scale = s.uv1_scale * 5.0

## The pack's diffuse map for this material, if it ships one (cached by the resource loader).
static func pack_albedo(mat_name: String) -> Texture2D:
	for key in PACK_ALBEDO:
		if mat_name.begins_with(key):
			return load(PACK_ALBEDO[key]) as Texture2D
	return null

## Worn steel, built once: isotropic grain with a few brighter scratches, so the gun bodies stop
## being one flat slab of colour without turning into stripes along the mesh's UV seams.
static func _body_texture() -> ImageTexture:
	if _body_tex != null:
		return _body_tex
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20251120
	for y in size:
		for x in size:
			var v := 0.74 + (rng.randf() - 0.5) * 0.16
			if rng.randf() < 0.01:
				v = minf(1.0, v + 0.12)
			img.set_pixel(x, y, Color(v, v, v))
	# a couple of darker pits so the grain has some depth
	for i in 14:
		var px := rng.randi_range(0, size - 1)
		var py := rng.randi_range(0, size - 1)
		img.set_pixel(px, py, Color(0.58, 0.58, 0.58))
	_body_tex = ImageTexture.create_from_image(img)
	return _body_tex

func _enter_tree() -> void:
	if _orig_map.is_empty():
		_orig = _offset_node().transform
		_orig_map = anim_map.duplicate()

## Node the rest pose and keys move: the IK holder (hands follow it) or the whole model.
func _offset_node() -> Node3D:
	return ik_holder if ik_holder != null else self

func _ready() -> void:
	_texture_gun_bodies()
	_tint_hands()
	if muzzle == null:
		muzzle = find_child("Muzzle*", true, false) as Node3D
	if anim_player == null:
		anim_player = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim_player:
		for st in loop_states:
			var n := _clip(StringName(st))
			if n != &"" and anim_player.has_animation(n):
				anim_player.get_animation(n).loop_mode = Animation.LOOP_LINEAR
		anim_player.animation_finished.connect(_on_finished)
	_ensure_bone_modifiers()
	if ik_rig == "":
		_lock_fingers()
	else:
		_setup_hand_ik()
	if _keys.is_empty() and not default_keys.is_empty():
		_keys = default_keys.duplicate()
		_speeds = default_speeds.duplicate()
	if not _left_set:
		_left = left_keys.duplicate()
	if editor_mode:
		return
	if not play_action(&"draw"):
		_play_base(true)

func _clip(key: StringName) -> StringName:
	return StringName(anim_map.get(String(key), ""))

func _has_clip(key: StringName) -> bool:
	var n := _clip(key)
	return anim_player != null and n != &"" and anim_player.has_animation(n)

func has_action(key: StringName) -> bool:
	if _skip_raw_ads(key):
		return false
	return _has_clip(key) or _keys.has(String(key))

## Aiming in/out: the pack's aim-in/out clips carry the hands properly (the left hand comes up
## onto the handguard), so they play, and their hand-off into the next loop gets a long blend
## (SEAM_BLEND) because they end up to 31 degrees from where that loop starts (AR left forearm):
## with the normal 0.2 s blend the arm whipped across. A straight hip<->ADS cross-fade instead
## dragged the left hand through mid-air.
## The exception is a gun whose ADS pose comes from its own keys (the SMG's fix, the shotgun's
## built aim): the raw clip would stack on the keys and throw the gun off, so those glide
## straight into the keyed pose, unless ads_in / ads_out are keyed too.
const SEAM_BLEND := 0.3
func _skip_raw_ads(key: StringName) -> bool:
	return (key == &"ads_in" or key == &"ads_out") and not _keys.has(String(key)) \
		and not (_keys.get("ads_idle", []) as Array).is_empty()

func _speed(key: StringName) -> float:
	return maxf(0.05, float(_speeds.get(String(key), 1.0)))

## Natural length in clip/key time (before speed).
func _natural_length(key: StringName) -> float:
	var l := 0.0
	if _has_clip(key):
		l = anim_player.get_animation(_clip(key)).length
	if _keys.has(String(key)):
		l = maxf(l, WeaponAnimProfile.keys_length(_keys[String(key)]))
	return l

## Real playback length in seconds (with the profile's speed).
func action_length(key: StringName) -> float:
	return _natural_length(key) / _speed(key) if has_action(key) else 0.0

## Clip names available in this model's AnimationPlayer.
func clip_list() -> PackedStringArray:
	var out := PackedStringArray()
	if anim_player:
		for n in anim_player.get_animation_list():
			if n != "RESET":
				out.append(n)
	return out

## The clip mapped to an action by the weapon scene itself (before any profile).
func default_clip(key: String) -> String:
	return String(_orig_map.get(key, ""))

## Applies a WeaponAnimProfile. fp = first person view model, else third-person world model.
## base_alias: for third person, the hold slot whose keys play while idle ("aim" etc).
func apply_profile(p: WeaponAnimProfile, fp: bool, base_alias: String = "") -> void:
	if _orig_map.is_empty():
		_orig = _offset_node().transform
		_orig_map = anim_map.duplicate()
	anim_map = _orig_map.duplicate()
	_profile = p
	_fp = fp
	_base_alias = base_alias
	_apply_grips()
	_left = left_keys.duplicate() if fp else {}
	_left_set = true
	if p == null:
		_keys = default_keys.duplicate() if fp else default_tp_keys.duplicate()
		_speeds = default_speeds.duplicate() if fp else {}
	else:
		_speeds = default_speeds.duplicate() if fp else {}
		for k in p.speeds(fp):
			_speeds[k] = p.speeds(fp)[k]
		_keys = default_keys.duplicate() if fp else default_tp_keys.duplicate()
		for k in p.keys(fp):
			if not (p.keys(fp)[k] as Array).is_empty():
				_keys[k] = p.keys(fp)[k]
				if fp:
					_left.erase(k)
		if fp:
			for k in p.fp_left:
				if not (p.fp_left[k] as Array).is_empty():
					_left[k] = p.fp_left[k]
		if base_alias != "" and _keys.has(base_alias):
			_keys["idle"] = _keys[base_alias]
			if _speeds.has(base_alias):
				_speeds["idle"] = _speeds[base_alias]
		if fp:
			var c := p.clips(true)
			for k in c:
				if String(c[k]) == "-":
					anim_map.erase(k)
				elif String(c[k]) != "" and anim_player and anim_player.has_animation(StringName(c[k])):
					anim_map[k] = c[k]
	if anim_player:
		for st in loop_states:
			if _has_clip(StringName(st)):
				anim_player.get_animation(_clip(StringName(st))).loop_mode = Animation.LOOP_LINEAR
	_start_track(_busy if _busy != &"" else _base, 1.0, _busy == &"")
	_apply_offset()

## Profile grip offsets (WeaponAnimProfile *_grips): moves the GripR / GripL markers the hands
## are solved onto, so a hold is fixed once for every action of the view.
var _grip_orig := {}
func _apply_grips() -> void:
	var d: Dictionary = _profile.grips(_fp) if _profile else {}
	for n in WeaponAnimProfile.GRIPS:
		var m := find_child(n, true, false) as Node3D
		if m == null:
			continue
		if not _grip_orig.has(n):
			_grip_orig[n] = m.transform
		var g: Dictionary = d.get(n, {})
		m.transform = WeaponAnimProfile.compose(_grip_orig[n], g.get("pos", Vector3.ZERO),
			g.get("rot", Vector3.ZERO), 1.0, Vector3.ZERO, Vector3.ZERO)

## The grip marker node (GripR / GripL), or null.
func grip_node(n: String) -> Node3D:
	return find_child(n, true, false) as Node3D

func get_muzzle_position() -> Vector3:
	return muzzle.global_position if muzzle else global_position

func is_busy() -> bool:
	return _busy != &""

## Base loop: idle | walk | sprint | crouch_idle | crouch_walk | ads_idle | ads_walk
func set_base(state: StringName) -> void:
	if not has_action(state):
		state = &"ads_idle" if state == &"ads_walk" and has_action(&"ads_idle") else (&"idle" if not state.begins_with("ads") else state)
		if not has_action(state):
			state = &"idle"
	if state == _base:
		return
	_base = state
	if _busy == &"":
		_play_base(false, true)

## glide_bones: base loop to base loop (hip to ADS...). The clips cross-fade, so the bone
## fixes fade with them instead of snapping.
func _play_base(instant: bool, glide_bones: bool = false, blend := -1.0) -> void:
	# hip <-> ADS straight (no aim-in clip) is the aim move itself: give it time to read as one
	var aim_switch := glide_bones and String(_base).begins_with("ads") != String(_track).begins_with("ads")
	var t := blend if blend >= 0.0 else (0.26 if aim_switch else blend_time)
	if _has_clip(_base):
		anim_player.play(_clip(_base), 0.0 if instant else t, _speed(_base))
	_start_track(_base, _speed(_base), true, glide_bones)
	_blend_dur = 0.24 if aim_switch else 0.12

## Plays a one-shot. duration > 0 stretches it to that many seconds. Returns false if missing.
func play_action(action: StringName, duration: float = 0.0) -> bool:
	if not has_action(action):
		return false
	var length := _natural_length(action)
	var speed := length / duration if duration > 0.0 and length > 0.0 else _speed(action)
	if _has_clip(action):
		anim_player.stop()
		anim_player.play(_clip(action), 0.05, speed)
	_busy = action
	_start_track(action, speed, false)
	return true

func cancel_action() -> void:
	if _busy != &"":
		_busy = &""
		_play_base(false)

func _on_finished(_anim_name: StringName) -> void:
	pass  # one-shots end in _process, so clips and keyframes stay in sync

func _finish_action() -> void:
	var done := _busy
	_busy = &""
	_play_base(false, false, SEAM_BLEND if done == &"ads_in" or done == &"ads_out" else -1.0)
	action_finished.emit(done)

var _blend_dur := 0.12   # seconds the weapon-offset keys take to blend into a new action
func _start_track(action: StringName, rate: float, loop: bool, glide_bones: bool = false) -> void:
	_blend_dur = 0.12
	_blend_from = _offset.duplicate()
	# Bone offsets are attachment fixes (gun in the hands, finger grip), not motion. Start the
	# blend from the new action's own first frame: the clip switches instantly, so an offset
	# that exists on one action and not the next has to switch at the same moment or the gun
	# slides out of the hands for the length of the blend (visible on every ADS in/out).
	var keys := _keys_for(action)
	_bones_from = _bones.duplicate() if glide_bones else WeaponAnimProfile.sample_bones(keys, 0.0)
	_bones = _bones_from.duplicate()
	_blend_t = 0.0 if _track != action else _blend_t
	_track = action
	_track_t = 0.0
	_track_rate = rate
	_track_loop = loop
	_track_len = _natural_length(action)
	_apply_rest(String(action))

## Picks the rest pose the action uses: its category's pose if the weapon has one for that
## category (ADS, reload, melee...), otherwise the plain rest pose.
func _apply_rest(action: String) -> void:
	_rest = [Vector3.ZERO, Vector3.ZERO, 1.0]
	_bone_rest = {}
	if _profile == null:
		return
	var a := action
	if a == "idle" and _base_alias != "":
		a = _base_alias
	_rest = _profile.rest_for(_fp, a)
	var br := _profile.bone_rest_for(_fp, a)
	for b in br:
		_bone_rest[b] = [br[b].get("pos", Vector3.ZERO), br[b].get("rot", Vector3.ZERO)]

func _process(delta: float) -> void:
	if editor_mode:
		return
	_track_t += delta * _track_rate
	if _busy != &"" and _track_t >= _track_len:
		_finish_action()
	elif _track_loop and _track_len > 0.0 and _track_t > _track_len:
		_track_t = fmod(_track_t, _track_len)
	_blend_t = minf(1.0, _blend_t + delta / _blend_dur)
	var k := _keys_for(_track)
	var target: Array = WeaponAnimProfile.sample(k, _track_t)
	var bones := WeaponAnimProfile.sample_bones(k, _track_t)
	if _blend_t < 1.0:
		var f := _blend_t * _blend_t * (3.0 - 2.0 * _blend_t)
		target = [(_blend_from[0] as Vector3).lerp(target[0], f), (_blend_from[1] as Vector3).lerp(target[1], f)]
		var mixed := {}
		for b in bones.keys() + _bones_from.keys():
			var a: Array = _bones_from.get(b, [Vector3.ZERO, Vector3.ZERO])
			var c: Array = bones.get(b, [Vector3.ZERO, Vector3.ZERO])
			mixed[b] = [(a[0] as Vector3).lerp(c[0], f), (a[1] as Vector3).lerp(c[1], f)]
		bones = mixed
	_offset = target
	_bones = bones
	_apply_offset()

## The keys an action plays.
func _keys_for(action: StringName) -> Array:
	return _keys.get(String(action), [])

func _apply_offset() -> void:
	_offset_node().transform = WeaponAnimProfile.compose(_orig, _rest[0], _rest[1], _rest[2], _offset[0], _offset[1])
	var out := {}
	for b in _bone_rest.keys() + _bones.keys():
		if out.has(b):
			continue
		var r: Array = _bone_rest.get(b, [Vector3.ZERO, Vector3.ZERO])
		var k: Array = _bones.get(b, [Vector3.ZERO, Vector3.ZERO])
		out[b] = [(r[0] as Vector3) + (k[0] as Vector3),
			WeaponAnimProfile.euler_quat(r[1]) * WeaponAnimProfile.euler_quat(k[1])]
	_bone_out = out

## Arms rig + HandIK: the hands sit on the holder's GripR/GripL (left hand out of view when the
## weapon is one-handed), so moving the weapon moves the hands with it.
func _setup_hand_ik() -> void:
	var holder := _offset_node()
	var sk: Skeleton3D = null
	for s in find_children("*", "Skeleton3D", true, false):
		if holder != self and holder.is_ancestor_of(s):
			continue
		sk = s
		break
	if sk == null:
		return
	if arms_skin:
		var m := StandardMaterial3D.new()
		m.albedo_texture = arms_skin
		m.roughness = 0.75
		m.set_meta("keep", true)
		for mi in sk.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = m
		for mi in sk.get_parent().find_children("*", "MeshInstance3D", false, false):
			(mi as MeshInstance3D).material_override = m
	hand_ik = HandIK.new()
	hand_ik.name = "HandIK"
	hand_ik.rig = ik_rig
	hand_ik.max_shoulder_slide = 0.35
	hand_ik.target_r = holder.find_child("GripR", true, false) as Node3D
	hand_ik.target_l = holder.find_child("GripL", true, false) as Node3D
	if hand_ik.target_l == null:
		hand_ik.target_l = ik_left_rest
	# elbows: down and out, in camera space (this model rides the camera)
	hand_ik.pole_r = global_transform.basis * Vector3(1.0, -1.0, 0.3) if is_inside_tree() else Vector3(1, -1, 0.3)
	hand_ik.pole_l = global_transform.basis * Vector3(-1.0, -1.0, 0.3) if is_inside_tree() else Vector3(-1, -1, 0.3)
	var left_base := hand_ik.target_l
	var item := hand_ik.target_r.get_parent() as Node3D if hand_ik.target_r else null
	var left_t: Marker3D = null
	# always made (a profile can add left-hand keys after the view is built)
	if left_base != null and item != null:
		left_t = Marker3D.new()
		left_t.name = "LeftHandTarget"
		for k in ["curl", "thumb"]:
			if left_base.has_meta(k):
				left_t.set_meta(k, left_base.get_meta(k))
		add_child(left_t)
		hand_ik.target_l = left_t
	hand_ik.place_weapon = func(_sk: Skeleton3D) -> void:
		hand_ik.pole_r = global_transform.basis * Vector3(1.0, -1.0, 0.3)
		hand_ik.pole_l = global_transform.basis * Vector3(-1.0, -1.0, 0.3)
		if left_t != null:
			var g := left_base.global_transform
			var lk: Array = _left.get(String(_track), [])
			if not lk.is_empty():
				var s := _sample_left(lk, _track_t)
				var w: float = s[1]
				g.origin = g.origin.lerp(item.global_transform * (s[0] as Vector3), w)
			left_t.global_transform = g
	sk.add_child(hand_ik)
	# finger edits from the animation editor go on after the grip curl, not under it
	for c in sk.get_children():
		if c is BoneOffsetModifier and (c as BoneOffsetModifier).main == null:
			BoneOffsetModifier.after_hand_ik(hand_ik, c)
			break

static func _sample_left(keys: Array, t: float) -> Array:
	if t <= float(keys[0]["t"]):
		return [keys[0]["pos"], keys[0]["w"]]
	for i in range(1, keys.size()):
		var b: Dictionary = keys[i]
		if t <= float(b["t"]):
			var a: Dictionary = keys[i - 1]
			var f := (t - float(a["t"])) / maxf(0.0001, float(b["t"]) - float(a["t"]))
			return [(a["pos"] as Vector3).lerp(b["pos"], f), lerpf(a["w"], b["w"], f)]
	var l: Dictionary = keys[keys.size() - 1]
	return [l["pos"], l["w"]]

## Current bone offsets {bone: [pos, Quaternion]} (used by BoneOffsetModifier).
func get_bone_offsets() -> Dictionary:
	return _bone_out

## Pins the fingers to the idle clip's grip. The pack's walk/sprint clips hold the hand open,
## so blending between base loops made the fingers snap through ~170 degrees.
func _lock_fingers() -> void:
	if anim_player == null:
		return
	var clip := _clip(&"idle")
	if clip == &"" or not anim_player.has_animation(clip):
		return
	var anim := anim_player.get_animation(clip)
	var poses := {}
	for t in anim.get_track_count():
		# rotations only: see GripLock. The clips never key a finger's position, so writing
		# one at all would collapse the finger chain onto its parent and wreck the hand.
		if anim.track_get_type(t) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := String(anim.track_get_path(t)).get_slice(":", 1)
		var is_finger := false
		for k in FINGER_BONES:
			if bone.contains(k):
				is_finger = true
				break
		if not is_finger:
			continue
		poses[bone] = anim.track_get_key_value(t, 0)
	if poses.is_empty():
		return
	for sk in find_children("*", "Skeleton3D", true, false):
		var skel := sk as Skeleton3D
		var usable := {}
		for b in poses:
			if skel.find_bone(String(b)) >= 0:
				usable[b] = poses[b]
		if usable.is_empty():
			continue
		var lock := GripLock.new()
		lock.name = "GripLock"
		lock.bones = usable
		skel.add_child(lock)
		# before BoneOffsetModifier, so profile finger offsets still land on top of the grip
		skel.move_child(lock, 0)
		_locks.append(lock)

## Every skeleton in this model gets a modifier that applies bone offsets keyed as "<path>:<bone>".
func _ensure_bone_modifiers() -> void:
	for sk in find_children("*", "Skeleton3D", true, false):
		var has_mod := false
		for c in sk.get_children():
			if c is BoneOffsetModifier:
				has_mod = true
		if not has_mod:
			var m := BoneOffsetModifier.new()
			m.source = self
			m.prefix = str(get_path_to(sk)) + ":"
			sk.add_child(m)

## Bone names this model can pose: ["<path>:<bone>", ...] (IK helper bones skipped).
func bone_names() -> PackedStringArray:
	var out := PackedStringArray()
	for sk in find_children("*", "Skeleton3D", true, false):
		var pre := str(get_path_to(sk)) + ":"
		for i in (sk as Skeleton3D).get_bone_count():
			var n := (sk as Skeleton3D).get_bone_name(i)
			if n.begins_with("ctrl_") or n == "camera" or n == "root":
				continue
			out.append(pre + n)
	return out

## Editor: show `action` frozen at time t (clip time). Pass a profile to preview unsaved edits.
func editor_pose(action: StringName, t: float, p: WeaponAnimProfile, fp: bool, base_alias: String = "") -> void:
	editor_mode = true
	for l in _locks:
		l.enabled = false
	apply_profile(p, fp, base_alias)
	_apply_rest(String(action))
	var key := action
	if base_alias != "" and action == StringName(base_alias):
		key = &"idle"
	if anim_player:
		if _has_clip(key):
			anim_player.play(_clip(key), 0.0, 1.0)
			anim_player.seek(t, true)
			anim_player.pause()
		else:
			anim_player.stop()
	_offset = WeaponAnimProfile.sample(_keys.get(String(key), []), t)
	_bones = WeaponAnimProfile.sample_bones(_keys.get(String(key), []), t)
	# so the left hand (HandIK.place_weapon) shows this action's left-hand keys too
	_track = key
	_track_t = t
	_apply_offset()

## Editor: length of an action in clip/key time.
func editor_length(action: StringName) -> float:
	return _natural_length(action)

func set_item_visible(v: bool) -> void:
	if throwable_item:
		throwable_item.visible = v
