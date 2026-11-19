## Rotates the spine chain after animation: corrects the sideways stance of the Set 1 pistol
## clips (so the gun points where the player looks) and adds look pitch for non-gun holds.
class_name AimModifier
extends SkeletonModifier3D

## Degrees of yaw added while holding a gun (Set 1 pistol aim clips face ~sideways).
const GUN_YAW_FIX := 0.0

var yaw := 0.0
var pitch := 0.0
var bones := PackedStringArray(["Spine", "Chest", "UpperChest"])

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or (absf(yaw) < 0.001 and absf(pitch) < 0.001):
		return
	var ids := []
	for b in bones:
		var i := sk.find_bone(b)
		if i >= 0:
			ids.append(i)
	if ids.is_empty():
		return
	var share := 1.0 / ids.size()
	var delta := Basis(Vector3.UP, yaw * share) * Basis(Vector3.RIGHT, -pitch * share)
	for i in ids:
		var g := sk.get_bone_global_pose(i)
		g.basis = delta * g.basis
		sk.set_bone_global_pose(i, g)
