extends Node3D
## Bends an index finger through the animation editor's per-bone fix on a few weapons' first-person
## arms and checks the finger really moves (HandIK guns used to throw finger edits away).
var seen := Vector3.ZERO
func _grab(sk: Skeleton3D, i: int) -> void:
	seen = sk.get_bone_global_pose(i).origin
func _ready() -> void:
	for id in ["zapper", "noisy_cricket", "dl44", "smg"]:
		var vm: Node3D = load("res://weapons/models/%s_view.tscn" % id).instantiate()
		vm.set("editor_mode", true)
		add_child(vm)
		for f in 4: await get_tree().process_frame
		var sk: Skeleton3D = null
		var bone := -1
		for s in vm.find_children("*", "Skeleton3D", true, false):
			for n in ["f_index.01.R", "RightIndexProximal", "index_01_r"]:
				if (s as Skeleton3D).find_bone(n) >= 0:
					sk = s; bone = sk.find_bone(n)
					break
			if sk: break
		if sk == null:
			print("[finger] %-14s no finger bone" % id); vm.queue_free(); continue
		var tip: int = sk.get_bone_children(bone)[0]
		sk.skeleton_updated.connect(_grab.bind(sk, tip))
		for f in 3: await get_tree().process_frame
		var before := seen
		var key := str(vm.get_path_to(sk)) + ":" + sk.get_bone_name(bone)
		vm._bone_rest[key] = [Vector3.ZERO, Vector3(70, 0, 0)]   # what the editor's rest edit sets
		vm._apply_offset()
		for f in 4: await get_tree().process_frame
		print("[finger] %-14s grip-IK=%s finger tip moved %.3f m" % [id, vm.get("hand_ik") != null, before.distance_to(seen)])
		sk.skeleton_updated.disconnect(_grab)
		vm.queue_free()
	get_tree().quit()
