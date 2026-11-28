## Puts the gun on the aim line on top of the animation, without replacing any of it.
##
## CharacterModel measures where the barrel sits inside the hand bone (from the weapon's muzzle),
## and this adds a small rotation to the wrist plus a smaller one to the spine. Both are *local
## pose offsets composed with the animated pose*, so shoot / reload / death and every locomotion
## clip keep playing exactly as authored - an earlier version overrode the bones' global poses,
## which wiped the arm animation and left a twisted torso.
##
## The correction is solved exactly every frame (shortest arc from the measured barrel to the
## target, split between the two bones), so it settles in a couple of frames with no leftover
## degrees and no oscillation.
class_name AimModifier
extends SkeletonModifier3D

const GUN_YAW_FIX := 0.0

## Set by CharacterModel once a weapon is in the hand.
var enabled := false
## Bone the weapon is held in: carries most of the correction (a wrist that points the gun).
var hand_bone := -1
## Barrel direction inside the hand bone's space.
var barrel_local := Vector3.ZERO
## World-space direction the character is shooting in.
var target_world := Vector3.ZERO

var spine_bones := PackedStringArray(["Spine", "Chest", "UpperChest"])
## Share of the correction the spine takes; the wrist takes the rest.
var spine_share := 0.25
## Never bend further than this onto the aim (a winded pose looks broken).
var max_total := deg_to_rad(80.0)
## 1 = snap onto the aim every frame.
var smoothing := 0.5
var _spine_now := Vector3.ZERO
var _hand_now := Vector3.ZERO
## Kept for the animation editor.
var yaw := 0.0
var pitch := 0.0
## Hips lagging behind the aim (CharacterModel.body_twist): that turn is taken by the spine, not
## the wrist.
var body_twist := 0.0
var bones := PackedStringArray(["Spine", "Chest", "UpperChest"])

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var want_spine := Vector3.ZERO
	var want_hand := Vector3.ZERO
	if enabled and hand_bone >= 0 and barrel_local.length_squared() > 0.01 \
			and target_world.length_squared() >= 0.01:
		var tgt := (sk.global_transform.basis.inverse() * target_world).normalized()
		var barrel := (sk.get_bone_global_pose(hand_bone).basis * barrel_local).normalized()
		var axis := barrel.cross(tgt)
		var ang := acos(clampf(barrel.dot(tgt), -1.0, 1.0))
		if axis.length() > 0.0001 and ang > 0.0001:
			# Same axis for both bones, so the shares add up to exactly the full correction.
			var a := axis.normalized()
			var total := minf(ang, max_total)
			var v := a * total
			var up := (sk.global_transform.basis.inverse() * Vector3.UP).normalized()
			var turn := up * v.dot(up)
			var bend := v - turn
			# a turn the hips haven't made yet is mostly the spine's (the whole chest turns);
			# the up/down aim stays mostly in the wrist as before
			var ts := lerpf(spine_share, 0.9, clampf(absf(body_twist) / 0.35, 0.0, 1.0))
			want_spine = turn * ts + bend * spine_share
			want_hand = turn * (1.0 - ts) + bend * (1.0 - spine_share)
	_spine_now = _spine_now.lerp(want_spine, smoothing)
	_hand_now = _hand_now.lerp(want_hand, smoothing)
	var acc := _apply_spine(sk, _spine_now)
	_apply_local(sk, hand_bone, _hand_now, acc)

## Where each spine bone's share of the up/down bend goes. Turning (yaw) is spread evenly, but
## leaning is kept high in the chest so the character does not fold over at the waist when it
## aims down.
const BEND_WEIGHTS := {"Spine": 0.12, "Chest": 0.34, "UpperChest": 0.54}

## Adds the spine share as local pose rotation offsets; returns the rotation the body got.
func _apply_spine(sk: Skeleton3D, rot: Vector3) -> Quaternion:
	var out := Quaternion.IDENTITY
	if rot.length() < 0.0001:
		return out
	var ids := []
	var weights := []
	var wsum := 0.0
	for b in spine_bones:
		var i := sk.find_bone(b)
		if i >= 0:
			ids.append(i)
			var w: float = float(BEND_WEIGHTS.get(String(b), 0.3))
			weights.append(w)
			wsum += w
	if ids.is_empty():
		return out
	var turn := Vector3.UP * rot.dot(Vector3.UP)
	var bend := rot - turn
	for k in ids.size():
		var i: int = ids[k]
		var part: Vector3 = turn / float(ids.size()) + bend * (float(weights[k]) / maxf(0.001, wsum))
		if part.length() < 0.0001:
			continue
		_apply_local(sk, i, part, out)
		out = Quaternion(part.normalized(), part.length()) * out
	return out

## Rotates one bone by `rot` (skeleton-space axis * angle) on top of its animated pose. `above`
## is the extra rotation the bones between it and the root already got this frame.
func _apply_local(sk: Skeleton3D, bone: int, rot: Vector3, above: Quaternion) -> void:
	if bone < 0 or rot.length() < 0.0001:
		return
	var frame := Basis(above)
	var p := sk.get_bone_parent(bone)
	if p >= 0:
		frame = Basis(above) * sk.get_bone_global_pose(p).basis.orthonormalized()
	var axis_local := (frame.inverse() * rot.normalized()).normalized()
	var q := Quaternion(axis_local, rot.length())
	sk.set_bone_pose_rotation(bone, q * sk.get_bone_pose_rotation(bone))
