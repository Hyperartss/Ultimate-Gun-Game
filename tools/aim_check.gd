## Headless check for the third-person aim: prints how far the barrel is from the aim and
## whether the rig gets stretched (bone distances / bone scale must not change with aim).
## godot --headless --path . tools/aim_check.tscn
extends Node3D

const CHAR := "res://myassets/character/thirdperson/Models/Rig/Killer_M/Character_Killer_01.fbx"

var _cm: CharacterModel
var _gun: WeaponModel
var _rest_len := {}
var _rest_scale := {}
var _rest_local := {}


func _ready() -> void:
	_cm = CharacterModel.new()
	add_child(_cm)
	_cm.setup(CHAR)
	_cm.set_hold(&"gun")
	var w: WeaponData = Weapons.get_weapon(0)
	if w != null and w.world_model:
		_gun = w.world_model.instantiate() as WeaponModel
		_cm.get_weapon_socket().add_child(_gun)
		_cm.refresh_weapon_socket()
		_gun.apply_profile(WeaponAnimProfile.for_weapon(w), false, "aim")
	for i in 20:
		_aim(0.0)
		await get_tree().physics_frame
	var matched := []
	for b in _cm.aim_mod.spine_bones:
		matched.append("%s=%d" % [b, _cm.skeleton.find_bone(b)])
	print("bones=%d spine: %s calibrated=%s"
		% [_cm.skeleton.get_bone_count(), " ".join(matched), str(_cm.aim_mod.enabled)])

	# rest reference: no aim correction at all
	_cm.aim_mod.enabled = false
	for i in 6:
		await get_tree().physics_frame
	_sample_rest()
	_cm.aim_mod.enabled = true

	await _trace()
	for p in [0.0, 0.9, -0.9, 0.35, -0.35]:
		await _check(p)
	get_tree().quit()


## Per-frame view of the aim loop: the barrel error and how much correction is applied.
func _trace() -> void:
	_aim(0.0)
	for i in 40:
		await get_tree().physics_frame
		if i % 4 == 0:
			var d := _gun_dir()
			var ap: Vector3 = _cm.aim_mod._spine_now
			var aa: Vector3 = _cm.aim_mod._hand_now
			print("f%02d barrel=%+6.1f/%+6.1f spine=%5.1f hand=%5.1f local=%s"
				% [i, rad_to_deg(asin(clampf(d.y, -1.0, 1.0))), rad_to_deg(atan2(-d.x, -d.z)),
					rad_to_deg(ap.length()), rad_to_deg(aa.length()), str(_cm.aim_mod.barrel_local)])


func _aim(pitch: float) -> void:
	_cm.set_aim_pitch(pitch)
	_cm.set_aim_world_dir(Vector3(0, sin(pitch), -cos(pitch)))


## Barrel direction in character space (x = right, y = up, z = back).
func _gun_dir() -> Vector3:
	if _gun == null:
		return Vector3.ZERO
	var d := (_gun.get_muzzle_position() - _gun.global_position).normalized()
	return (_cm.global_transform.basis.inverse() * d).normalized()


func _sample_rest() -> void:
	var sk := _cm.skeleton
	for i in sk.get_bone_count():
		var p := sk.get_bone_parent(i)
		_rest_len[i] = (sk.get_bone_global_pose(i).origin - sk.get_bone_global_pose(p).origin).length() if p >= 0 else 0.0
		_rest_scale[i] = sk.get_bone_global_pose(i).basis.get_scale()
		_rest_local[i] = sk.get_bone_pose_rotation(i)


func _check(pitch: float) -> void:
	_aim(pitch)
	for i in 24:
		await get_tree().physics_frame
	var sk := _cm.skeleton
	var max_dpos := 0.0
	var max_scale := 0.0
	var worst := "-"
	for i in sk.get_bone_count():
		var p := sk.get_bone_parent(i)
		if p >= 0:
			var d := (sk.get_bone_global_pose(i).origin - sk.get_bone_global_pose(p).origin).length()
			var dd: float = absf(d - float(_rest_len.get(i, d)))
			if dd > max_dpos:
				max_dpos = dd
				worst = sk.get_bone_name(i)
		var s := sk.get_bone_global_pose(i).basis.get_scale()
		max_scale = maxf(max_scale, (s - (_rest_scale.get(i, s) as Vector3)).length())
	var d := _gun_dir()
	print("pitch=%+5.1f barrel=%+6.1f yaw=%+6.1f stretch=%.4fm (%s) scale_dev=%.4f"
		% [rad_to_deg(pitch), rad_to_deg(asin(clampf(d.y, -1.0, 1.0))),
			rad_to_deg(atan2(-d.x, -d.z)), max_dpos, worst, max_scale])
