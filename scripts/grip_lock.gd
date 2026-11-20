## Holds the hand's finger bones at one grip pose while the base animation changes.
## The pack authors walk/sprint with a different (open) hand than idle — the right-hand finger
## joints differ by up to ~170 degrees between the two clips, so every idle<->walk crossfade
## made the fingers snap around. Runs after the AnimationPlayer each frame and re-applies the
## idle grip, exactly like BoneOffsetModifier applies its offsets.
##
## Rotation only: the clips never key a finger's position, and writing one (even a "neutral"
## zero) pulls the whole finger chain onto its parent's origin, which shreds the hand mesh.
class_name GripLock
extends SkeletonModifier3D

## bone name -> local rotation: Quaternion
var bones: Dictionary = {}
## Off in the animation editor, so clip previews still show the authored finger motion.
var enabled := true

func _process_modification() -> void:
	if not enabled:
		return
	var sk := get_skeleton()
	if sk == null:
		return
	for n in bones:
		var i := sk.find_bone(String(n))
		if i < 0:
			continue
		sk.set_bone_pose_rotation(i, bones[n])
