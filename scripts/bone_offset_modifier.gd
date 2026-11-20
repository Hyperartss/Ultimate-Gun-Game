## Adds per-bone position/rotation offsets on top of whatever the skeleton is animating.
## Offsets come from `source.get_bone_offsets()` -> {name: [pos: Vector3, rot: Quaternion]}.
## `prefix` = "" takes plain bone names (humanoid character bones); otherwise only names
## starting with the prefix ("<skeleton path>:") are used, with the prefix removed.
class_name BoneOffsetModifier
extends SkeletonModifier3D

var source: Object
var prefix := ""

func _process_modification() -> void:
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
		var i := sk.find_bone(n)
		if i < 0:
			continue
		var o: Array = offs[key]
		sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i) * (o[1] as Quaternion))
		if o[0] != Vector3.ZERO:
			sk.set_bone_pose_position(i, sk.get_bone_pose_position(i) + (o[0] as Vector3))
