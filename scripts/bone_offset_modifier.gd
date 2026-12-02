## Adds per-bone position/rotation offsets on top of whatever the skeleton is animating.
## Offsets come from `source.get_bone_offsets()` -> {name: [pos: Vector3, rot: Quaternion]}.
## `prefix` = "" takes plain bone names (humanoid character bones); otherwise only names
## starting with the prefix ("<skeleton path>:") are used, with the prefix removed.
class_name BoneOffsetModifier
extends SkeletonModifier3D

var source: Object
var prefix := ""
## Bone names this one leaves alone / applies alone. HandIK rebuilds the fingers from scratch to
## close them on the grip, so finger offsets go in a second modifier placed after it (see
## after_hand_ik), and the first one skips them.
var skip := {}
var only := {}
## The second modifier reads its source and prefix from the main one (they can change).
var main: BoneOffsetModifier

## A modifier for just the hand bones, added after `ik` so finger edits land on top of the grip.
static func after_hand_ik(ik: HandIK, main_mod: BoneOffsetModifier) -> BoneOffsetModifier:
	var bones := HandIK.hand_bones(ik.rig)
	main_mod.skip = bones
	var m := BoneOffsetModifier.new()
	m.name = "HandBoneOffsets"
	m.main = main_mod
	m.only = bones
	var sk := ik.get_parent()
	sk.add_child(m)
	sk.move_child(m, ik.get_index() + 1)
	return m

func _process_modification() -> void:
	if main != null and is_instance_valid(main):
		source = main.source
		prefix = main.prefix
	if source == null or not is_instance_valid(source):
		return
	var offs: Dictionary = source.get_bone_offsets()
	if offs.is_empty():
		return
	var sk := get_skeleton()
	if sk == null:
		return
	for key in offs:
		var n := String(key)
		if prefix == "":
			if n.contains(":"):
				continue
		elif n.begins_with(prefix):
			n = n.substr(prefix.length())
		else:
			continue
		if (not only.is_empty() and not only.has(n)) or skip.has(n):
			continue
		var i := sk.find_bone(n)
		if i < 0:
			continue
		var o: Array = offs[key]
		sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i) * (o[1] as Quaternion))
		if o[0] != Vector3.ZERO:
			sk.set_bone_pose_position(i, sk.get_bone_pose_position(i) + (o[0] as Vector3))
