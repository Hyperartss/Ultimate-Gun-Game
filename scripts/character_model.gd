## Third-person character: loads any humanoid model (retargeted to SkeletonProfileHumanoid),
## drives it with the shared AnimLib library through an AnimationTree, and exposes a
## right-hand weapon socket. Built entirely in code so any model in the catalog works.
##
## AnimationTree parameters (if you build your own tree, keep these names):
##   loco_state/transition_request  idle | walk | run | sprint | crouch_idle | crouch_move | air
##   walk|run|sprint/blend_position  Vector2(strafe, forward) in -1..1
##   loco_speed/scale               playback speed for locomotion
##   upper/blend_amount             0 = arms follow locomotion, 1 = weapon hold pose
##   hold/transition_request        gun | melee | throwable
##   aim_pitch/blend_position       -1 (down) .. 1 (up)
##   action_select/transition_request shoot | reload | sword_attack | melee_hook | punch | throw
##   action_speed/scale, action/request (OneShot, upper body only)
##   life/transition_request        alive | dead
class_name CharacterModel
extends Node3D

const TEXTURE_FALLBACKS := {
	"Character_Female_01": "Character_Female_02",
	"Character_Killer_10_01": "Character_Killer_10",
}

var model: Node3D
var skeleton: Skeleton3D
var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var weapon_socket: Node3D
var aim_mod: AimModifier
var char_path := ""

var bone_mod: BoneOffsetModifier
## Puts the hands on the held weapon's GripR / GripL markers (see HandIK).
var hand_ik: HandIK
## "pistol" / "rifle" / "heavy": the weapon sits on the aim line and both hands are solved onto it.
## "melee" / "throwable": the weapon hangs from the animated right hand by its GripR.
var hold_style := ""
## Radians the aim is turned past the hips (player.gd turns the hips a beat behind the aim). The
## spine takes the twist, so the chest, head and gun stay on the aim while the legs catch up.
var body_twist := 0.0:
	set(v):
		body_twist = v
		if aim_mod:
			aim_mod.body_twist = v
var _held: Node3D
var _grip_r: Node3D
var _grip_l: Node3D
var _chest := -1
var _aim_dir := Vector3.ZERO
## Where the main (right) grip sits relative to the chest, in the aim frame (x right, y up, -z ahead).
const HOLD_OFFSETS := {
	"pistol": Vector3(0.07, -0.07, -0.47),
	"rifle": Vector3(0.11, -0.13, -0.26),
	"heavy": Vector3(0.15, -0.30, -0.30),
	"melee": Vector3(0.22, -0.30, -0.30),
	"throwable": Vector3(0.21, -0.22, -0.33),
}
## Torso turn per hold (degrees, + = support shoulder forward): a shouldered rifle is held side-on.
const HOLD_TWIST := {"pistol": 0.0, "rifle": 30.0, "heavy": 22.0, "melee": 10.0, "throwable": 8.0}
var _spine_ids: Array = []
## One-handed weapons: the free left hand rests here (aim frame), palm in, fingers down.
const LEFT_REST := Vector3(-0.2, -0.5, -0.06)
var _left_rest: Node3D
var _wlib: AnimationLibrary
var _wspeed := {}
var _state := &""
var _dead := false
var _hold := &""

## Bone the third-person weapon is held in.
var weapon_bone := "RightHand"
## Extra offset applied in that bone's space (weapon rest offsets are per weapon).
var weapon_offset := Transform3D()
var _socket_bone := -1

static var _tree_root: AnimationNodeBlendTree

## path: character model (fbx/glb/tscn). Returns false if it couldn't be loaded.
func setup(path: String) -> bool:
	# Try the requested model, then other catalog models, then a placeholder mannequin,
	# so a model that failed to import never leaves an invisible player.
	var ps: PackedScene = _try_load(path)
	var tries := 0
	while ps == null and tries < 8:
		tries += 1
		path = Game.random_character()
		if path == "":
			break
		ps = _try_load(path)
	char_path = path
	if ps == null:
		push_warning("No character model could be loaded - using a placeholder mannequin.")
		_build_placeholder()
		return true
	model = ps.instantiate() as Node3D
	model.rotation.y = PI  # models face +Z, players face -Z
	add_child(model)
	skeleton = model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	_apply_texture(path)
	if skeleton == null:
		push_warning("Character has no retargeted skeleton (check its .import): " + path)
		return true
	anim_player = AnimationPlayer.new()
	anim_player.name = "AnimationPlayer"
	model.add_child(anim_player)
	anim_player.root_node = NodePath("..")
	anim_player.add_animation_library("", AnimLib.library())
	# per-character "w" library: the weapon-specific hold/attack clips (see set_weapon_clips)
	_wlib = AnimationLibrary.new()
	for slot in WeaponAnimProfile.TP_SLOTS:
		var a := AnimLib.get_clip(WeaponAnimProfile.TP_DEFAULT_CLIPS[slot])
		if a:
			_wlib.add_animation(slot, a)
	anim_player.add_animation_library("w", _wlib)
	anim_tree = AnimationTree.new()
	anim_tree.name = "AnimationTree"
	model.add_child(anim_tree)
	anim_tree.root_node = NodePath("..")
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)
	anim_tree.tree_root = _get_tree_root()
	anim_tree.active = true
	anim_tree.set("parameters/life/transition_request", "alive")
	anim_tree.set("parameters/upper/blend_amount", 0.0)

	weapon_socket = Node3D.new()
	weapon_socket.name = "WeaponSocket"
	add_child(weapon_socket)
	_socket_bone = skeleton.find_bone(weapon_bone)
	if _socket_bone < 0:
		_socket_bone = _find_bone(["RightHand", "mixamorig_RightHand", "Hand.R", "hand_r", "Bip01_R_Hand"])
	if _socket_bone < 0:
		push_warning("Character has no '%s' bone - holding the weapon in front of the body." % weapon_bone)
		weapon_socket.position = Vector3(0.25, 1.15, -0.3)
	# The socket is placed from the *final* hand pose, not with a BoneAttachment3D: an
	# attachment is a SkeletonModifier3D processed in tree order, so it misses the hand and
	# spine poses the modifiers apply afterwards and the gun drifts out of the hand.
	skeleton.skeleton_updated.connect(_update_weapon_socket)
	_update_weapon_socket()

	aim_mod = AimModifier.new()
	skeleton.add_child(aim_mod)
	bone_mod = BoneOffsetModifier.new()
	skeleton.add_child(bone_mod)
	hand_ik = HandIK.new()
	hand_ik.rig = "humanoid"
	skeleton.add_child(hand_ik)
	BoneOffsetModifier.after_hand_ik(hand_ik, bone_mod)   # finger edits on top of the grip
	_chest = _find_bone(["UpperChest", "Chest", "Spine"])
	return true

static func _try_load(path: String) -> PackedScene:
	if path == "" or Game.bad_characters.has(path) or not ResourceLoader.exists(path):
		return null
	var ps := load(path) as PackedScene
	if ps == null:
		push_warning("Character failed to load (check its import): " + path)
		Game.bad_characters[path] = true
	return ps

## Visible stand-in used only when no character model loads at all.
func _build_placeholder() -> void:
	model = Node3D.new()
	model.name = "Placeholder"
	add_child(model)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.7, 0.62)
	_flatten(mat)
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.28
	cap.height = 1.45
	body.mesh = cap
	body.position.y = 0.75
	body.material_override = mat
	model.add_child(body)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.15
	sph.height = 0.3
	head.mesh = sph
	head.position.y = 1.62
	head.material_override = mat
	model.add_child(head)
	weapon_socket = Node3D.new()
	weapon_socket.name = "WeaponSocket"
	weapon_socket.position = Vector3(0.25, 1.15, -0.3)
	model.add_child(weapon_socket)

func _apply_texture(path: String) -> void:
	var base := path.get_file().get_basename()
	base = TEXTURE_FALLBACKS.get(base, base)
	# Search upward from the model folder for a sibling "Textures" folder.
	var tex_path := ""
	var dir := path.get_base_dir()
	for i in 5:
		dir = dir.get_base_dir()
		var cand := dir + "/Textures/" + base + ".png"
		if ResourceLoader.exists(cand):
			tex_path = cand
			break
		if dir == "res://" or dir.is_empty():
			break
	if tex_path.is_empty():
		return
	var tex := load(tex_path) as Texture2D
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.9
	_flatten(mat)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = mat

## Bots are shaded like the level: matte, hard diffuse falloff, no specular highlight.
static func _flatten(mat: StandardMaterial3D) -> void:
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.metallic_specular = 0.0
	mat.roughness = 1.0
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT

func get_weapon_socket() -> Node3D:
	return weapon_socket if weapon_socket else self

## Places the weapon socket on the hand using the final (post-modifier) pose, so rest-pose
## bone edits, keyframed fingers and the spine aim all keep the gun in the hand. Runs by
## itself whenever the skeleton updates; call it after attaching a weapon for an instant snap.
func refresh_weapon_socket() -> void:
	_update_weapon_socket()

func _update_weapon_socket() -> void:
	if weapon_socket == null or skeleton == null or _socket_bone < 0:
		return
	if hand_ik != null and hand_ik.place_weapon.is_valid():
		return  # HandIK places the weapon (aim line or grip-in-hand)
	if not is_instance_valid(skeleton) or not skeleton.is_inside_tree() or not weapon_socket.is_inside_tree():
		return
	weapon_socket.global_transform = skeleton.global_transform * skeleton.get_bone_global_pose(_socket_bone) * weapon_offset

## hold: &"gun", &"melee", &"throwable" or &"" for none.
func set_hold(hold: StringName) -> void:
	if anim_tree == null or hold == _hold:
		return
	_hold = hold
	if hold == &"":
		anim_tree.set("parameters/upper/blend_amount", 0.0)
	else:
		anim_tree.set("parameters/upper/blend_amount", 1.0)
		anim_tree.set("parameters/hold/transition_request", String(hold))
	if aim_mod:
		aim_mod.yaw = deg_to_rad(AimModifier.GUN_YAW_FIX) if hold == &"gun" else 0.0

func set_aim_pitch(pitch: float) -> void:
	if anim_tree:
		# Only part of the pitch goes to the clips (the aim_down clip folds the whole body over);
		# the aim modifier turns the rest of the way onto the shot.
		anim_tree.set("parameters/aim_pitch/blend_position", clampf(pitch / 1.8, -1.0, 1.0))
	if aim_mod:
		aim_mod.pitch = 0.0 if _hold == &"gun" else pitch * 0.5
	if _hold == &"gun" and not _dead and not _uses_aim_hold():
		_calibrate_aim()

## Sets how the held weapon is carried. `weapon` is the node under the weapon socket; it should
## have GripR (and GripL for two-handed) markers. Without a GripR the old hand socket is used.
func set_weapon_hold(style: String, weapon: Node3D) -> void:
	hold_style = style
	_held = weapon
	_grip_r = weapon.find_child("GripR", true, false) as Node3D if weapon else null
	_grip_l = weapon.find_child("GripL", true, false) as Node3D if weapon else null
	if hand_ik == null:
		return
	hand_ik.place_weapon = Callable()
	hand_ik.target_r = null
	hand_ik.target_l = null
	hand_ik.idle_curl_l = -1.0
	if _dead or _grip_r == null:
		return
	if HOLD_OFFSETS.has(style):
		hand_ik.place_weapon = _place_on_aim
		hand_ik.target_r = _grip_r
		if _grip_l == null:
			if _left_rest == null:
				_left_rest = Node3D.new()
				_left_rest.name = "LeftRest"
				_left_rest.set_meta("curl", 0.35)
				_left_rest.set_meta("thumb", 0.2)
				add_child(_left_rest)
			hand_ik.target_l = _left_rest
		else:
			hand_ik.target_l = _grip_l
		hand_ik.solve_arm_r = true
		hand_ik.solve_arm_l = true
		if aim_mod:
			aim_mod.enabled = false

func _uses_aim_hold() -> bool:
	return hand_ik != null and HOLD_OFFSETS.has(hold_style) and _grip_r != null and not _dead

## Weapon on the aim line in front of the chest; hands are solved onto it afterwards.
func _place_on_aim(sk: Skeleton3D) -> void:
	if _held == null or not is_instance_valid(_held) or _chest < 0 or not _held.is_inside_tree():
		return
	_twist_torso(sk, float(HOLD_TWIST.get(hold_style, 0.0)) - rad_to_deg(body_twist))
	var chest := (sk.global_transform * sk.get_bone_global_pose(_chest)).origin
	var dir := _aim_dir
	if dir.length_squared() < 0.01:
		dir = -global_transform.basis.z
	dir = dir.normalized()
	var b := Basis.looking_at(dir, Vector3.UP)
	var point := chest + b * (HOLD_OFFSETS[hold_style] as Vector3)
	var gr := (_held.global_transform.affine_inverse() * _grip_r.global_transform).origin
	# the weapon's own transform (rest pose / keys) moves it from there; the hands follow it
	weapon_socket.global_transform = Transform3D(b, point - b * gr)
	hand_ik.pole_r = b * Vector3(0.75, -1.0, 0.35)
	hand_ik.pole_l = b * Vector3(-0.55, -1.0, 0.15)
	if _left_rest != null and hand_ik.target_l == _left_rest:
		# palm towards the leg, fingers down (marker: -Z = knuckles, +X = palm)
		_left_rest.global_transform = Transform3D(Basis(b.x, -b.z, b.y), chest + b * LEFT_REST)

## Turns the spine about the vertical so the support shoulder comes forward (split over the
## spine bones). Runs inside the hand IK pass, before the weapon is placed.
func _twist_torso(sk: Skeleton3D, deg: float) -> void:
	if absf(deg) < 0.01:
		return
	if _spine_ids.is_empty():
		for n in ["Spine", "Chest", "UpperChest"]:
			var i := sk.find_bone(n)
			if i >= 0:
				_spine_ids.append(i)
	if _spine_ids.is_empty():
		return
	var up := (sk.global_transform.basis.inverse() * Vector3.UP).normalized()
	var step := deg_to_rad(-deg) / float(_spine_ids.size())
	for i in _spine_ids:
		var par := sk.get_bone_global_pose(sk.get_bone_parent(i))
		var g := sk.get_bone_global_pose(i)
		var g2 := Transform3D(Basis(up, step) * g.basis, g.origin)
		var local := par.affine_inverse() * g2
		sk.set_bone_pose_rotation(i, local.basis.orthonormalized().get_rotation_quaternion())

## Weapon hanging from the animated right hand: GripR lands exactly in the fist.
func _place_in_hand(sk: Skeleton3D) -> void:
	if _held == null or not is_instance_valid(_held) or not _held.is_inside_tree():
		return
	var fist := hand_ik.hand_grip_frame(sk, "R")
	var tg := _held.global_transform.affine_inverse() * _grip_r.global_transform
	weapon_socket.global_transform = fist * tg.affine_inverse() * _held.transform.affine_inverse()

## World-space direction the character is shooting in; the gun is turned onto it.
func set_aim_world_dir(dir: Vector3) -> void:
	_aim_dir = dir
	if _uses_aim_hold():
		return
	if aim_mod:
		aim_mod.target_world = dir if not _dead else Vector3.ZERO

## Learns where the barrel sits inside the hand bone, so the aim modifier can turn the character
## exactly onto its shots. Everything is measured from the weapon's own transforms (muzzle in
## gun space, gun in socket space), so it does not depend on the pose the aim modifier applies
## and never goes stale while a hold clip is still blending or the weapon animates.
func _calibrate_aim() -> void:
	if skeleton == null or aim_mod == null or not is_inside_tree():
		return
	aim_mod.hand_bone = _socket_bone
	var gun: Node = weapon_socket.get_child(0) if weapon_socket and weapon_socket.get_child_count() > 0 else null
	if not (gun is WeaponModel) or _socket_bone < 0:
		aim_mod.enabled = false
		return
	var wm := gun as WeaponModel
	var muzzle := wm.global_transform.affine_inverse() * wm.get_muzzle_position()
	if muzzle.length() < 0.01:
		aim_mod.enabled = false
		return
	aim_mod.barrel_local = (weapon_offset.basis * wm.transform.basis * muzzle.normalized()).normalized()
	aim_mod.enabled = true

## local_vel: velocity in the character's local frame (x = right, z = back).
func update_locomotion(local_vel: Vector3, on_floor: bool, crouching: bool, sprinting: bool) -> void:
	if anim_tree == null or _dead:
		return
	var h := Vector2(local_vel.x, -local_vel.z)
	var speed := h.length()
	var dir := h / speed if speed > 0.01 else Vector2.ZERO
	var st := &"idle"
	var scale := 1.0
	if not on_floor:
		st = &"air"
	elif crouching:
		st = &"crouch_move" if speed > 0.4 else &"crouch_idle"
		scale = clampf(speed / 2.8, 0.6, 1.6) if speed > 0.4 else 1.0
	elif speed > 0.4:
		if sprinting and speed > 6.5:
			st = &"sprint"
			anim_tree.set("parameters/sprint/blend_position", dir)
			scale = speed / 8.2
		elif speed > 4.0:
			st = &"run"
			anim_tree.set("parameters/run/blend_position", dir)
			scale = speed / 5.5
		else:
			st = &"walk"
			anim_tree.set("parameters/walk/blend_position", dir)
			scale = clampf(speed / 2.0, 0.6, 1.8)
	if st != _state:
		anim_tree.set("parameters/loco_state/transition_request", String(st))
		_state = st
	anim_tree.set("parameters/loco_speed/scale", scale)

## action: shoot | reload | sword_attack | melee_hook | punch | throw
func play_action(action: StringName, duration: float = 0.0) -> void:
	if anim_tree == null or _dead or _wlib == null or not _wlib.has_animation(action):
		return
	var length := _wlib.get_animation(action).length
	var spd := float(_wspeed.get(String(action), 1.0))
	anim_tree.set("parameters/action_select/transition_request", String(action))
	anim_tree.set("parameters/action_speed/scale", length / duration if duration > 0.0 else spd)
	anim_tree.set("parameters/action/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)

## Weapon-specific third-person clips: slot -> clip name (any AnimLib.all_clip_names()).
## Missing slots use WeaponAnimProfile.TP_DEFAULT_CLIPS.
func set_weapon_clips(clips: Dictionary, speeds: Dictionary = {}) -> void:
	if _wlib == null:
		return
	_wspeed = speeds.duplicate()
	for slot in WeaponAnimProfile.TP_SLOTS:
		var want: String = String(clips.get(slot, ""))
		if want == "" or want == "-":
			want = WeaponAnimProfile.TP_DEFAULT_CLIPS[slot]
		var a := AnimLib.get_clip(want)
		if a == null:
			a = AnimLib.get_clip(WeaponAnimProfile.TP_DEFAULT_CLIPS[slot])
		if a == null:
			continue
		if slot in WeaponAnimProfile.TP_LOOPS and a.loop_mode == Animation.LOOP_NONE:
			a = a.duplicate()
			a.loop_mode = Animation.LOOP_LINEAR
		if _wlib.has_animation(slot) and _wlib.get_animation(slot) == a:
			continue
		if _wlib.has_animation(slot):
			_wlib.remove_animation(slot)
		_wlib.add_animation(slot, a)

## Editor: freeze the character on a slot's clip at time t (bypasses the AnimationTree).
func editor_pose(slot: String, t: float) -> void:
	if anim_player == null:
		return
	if anim_tree:
		anim_tree.active = false
	var n := "w/" + slot
	if anim_player.has_animation(n):
		anim_player.play(n, 0.0, 1.0)
		anim_player.seek(t, true)
		anim_player.pause()

## The held weapon (a WeaponModel) supplies hand/finger/body bone offsets from its profile.
func set_bone_source(src: Object) -> void:
	if bone_mod:
		bone_mod.source = src

func _find_bone(names: Array) -> int:
	if skeleton == null:
		return -1
	for n in names:
		var i := skeleton.find_bone(String(n))
		if i >= 0:
			return i
	return -1

func bone_names() -> PackedStringArray:
	var out := PackedStringArray()
	if skeleton:
		for i in skeleton.get_bone_count():
			out.append(skeleton.get_bone_name(i))
	return out

func slot_length(slot: String) -> float:
	return _wlib.get_animation(slot).length if _wlib and _wlib.has_animation(slot) else 0.0

func die() -> bool:
	_dead = true
	if hand_ik:
		# the corpse falls with the weapon still in its (animated) hand
		hand_ik.target_r = null
		hand_ik.target_l = null
		hand_ik.place_weapon = _place_in_hand if _grip_r != null else Callable()
	if aim_mod:
		# the corpse plays its death clip untouched
		aim_mod.enabled = false
		aim_mod.target_world = Vector3.ZERO
	if anim_tree == null:
		return false
	anim_tree.set("parameters/action/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	anim_tree.set("parameters/life/transition_request", "dead")
	return true

func revive() -> void:
	_dead = false
	if _held != null and is_instance_valid(_held):
		set_weapon_hold(hold_style, _held)
	_state = &""
	if anim_tree:
		anim_tree.set("parameters/life/transition_request", "alive")

# ---------------------------------------------------------------- tree

static func _anim(n: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = n
	return a

static func _space(prefix: String, extra: Dictionary = {}) -> AnimationNodeBlendSpace2D:
	var bs := AnimationNodeBlendSpace2D.new()
	bs.blend_mode = AnimationNodeBlendSpace2D.BLEND_MODE_INTERPOLATED
	var pts := {"f": Vector2(0, 1), "b": Vector2(0, -1), "l": Vector2(-1, 0), "r": Vector2(1, 0),
		"fl": Vector2(-0.7, 0.7), "fr": Vector2(0.7, 0.7), "bl": Vector2(-0.7, -0.7), "br": Vector2(0.7, -0.7)}
	for k in pts:
		var anim_name: String = extra.get(k, prefix + k)
		if AnimLib.has(anim_name):
			bs.add_blend_point(_anim(anim_name), pts[k], -1, StringName(k))
	return bs

static func _get_tree_root() -> AnimationNodeBlendTree:
	if _tree_root:
		return _tree_root
	var bt := AnimationNodeBlendTree.new()
	# locomotion
	var loco := AnimationNodeTransition.new()
	loco.xfade_time = 0.2
	var states := {
		"idle": _anim("idle"),
		"walk": _space("walk_"),
		"run": _space("run_", {"b": "run_b"}),
		"sprint": _space("sprint_", {"b": "run_b", "fl": "sprint_l", "fr": "sprint_r", "bl": "run_bl", "br": "run_br"}),
		"crouch_idle": _anim("crouch_idle"),
		"crouch_move": _anim("crouch_f"),
		"air": _anim("fall"),
	}
	var y := 0
	for k in states:
		loco.add_input(k)
		bt.add_node(k, states[k], Vector2(-900, y))
		y += 140
	bt.add_node("loco_state", loco, Vector2(-600, 300))
	var i := 0
	for k in states:
		bt.connect_node("loco_state", i, k)
		i += 1
	bt.add_node("loco_speed", AnimationNodeTimeScale.new(), Vector2(-400, 300))
	bt.connect_node("loco_speed", 0, "loco_state")
	# upper-body hold pose
	var aim := AnimationNodeBlendSpace1D.new()
	aim.add_blend_point(_anim("w/aim_down"), -1.0, -1, &"down")
	aim.add_blend_point(_anim("w/aim"), 0.0, -1, &"neutral")
	aim.add_blend_point(_anim("w/aim_up"), 1.0, -1, &"up")
	bt.add_node("aim_pitch", aim, Vector2(-900, 1100))
	bt.add_node("hold_melee", _anim("w/hold_melee"), Vector2(-900, 1250))
	bt.add_node("hold_throwable", _anim("w/hold_throwable"), Vector2(-900, 1400))
	var hold := AnimationNodeTransition.new()
	hold.xfade_time = 0.15
	for n in ["gun", "melee", "throwable"]:
		hold.add_input(n)
	bt.add_node("hold", hold, Vector2(-600, 1200))
	bt.connect_node("hold", 0, "aim_pitch")
	bt.connect_node("hold", 1, "hold_melee")
	bt.connect_node("hold", 2, "hold_throwable")
	var upper := AnimationNodeBlend2.new()
	upper.filter_enabled = true
	for b in AnimLib.upper_body_bones():
		upper.set_filter_path(NodePath("%GeneralSkeleton:" + b), true)
	bt.add_node("upper", upper, Vector2(-200, 500))
	bt.connect_node("upper", 0, "loco_speed")
	bt.connect_node("upper", 1, "hold")
	# one-shot actions (upper body)
	var sel := AnimationNodeTransition.new()
	sel.xfade_time = 0.0
	var actions := ["shoot", "reload", "sword_attack", "melee_hook", "punch", "throw"]
	y = 1700
	for a in actions:
		sel.add_input(a)
		bt.add_node("act_" + a, _anim("w/" + a), Vector2(-900, y))
		y += 130
	bt.add_node("action_select", sel, Vector2(-600, 1900))
	for k in actions.size():
		bt.connect_node("action_select", k, "act_" + actions[k])
	bt.add_node("action_speed", AnimationNodeTimeScale.new(), Vector2(-400, 1900))
	bt.connect_node("action_speed", 0, "action_select")
	var shot := AnimationNodeOneShot.new()
	shot.fadein_time = 0.08
	shot.fadeout_time = 0.15
	shot.filter_enabled = true
	for b in AnimLib.upper_body_bones():
		shot.set_filter_path(NodePath("%GeneralSkeleton:" + b), true)
	bt.add_node("action", shot, Vector2(0, 700))
	bt.connect_node("action", 0, "upper")
	bt.connect_node("action", 1, "action_speed")
	# death
	var life := AnimationNodeTransition.new()
	life.xfade_time = 0.1
	life.add_input("alive")
	life.add_input("dead")
	bt.add_node("death", _anim("death"), Vector2(0, 1000))
	bt.add_node("life", life, Vector2(250, 700))
	bt.connect_node("life", 0, "action")
	bt.connect_node("life", 1, "death")
	bt.connect_node("output", 0, "life")
	_tree_root = bt
	return bt
