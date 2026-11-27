## Autoload "AnimLib": builds one shared humanoid AnimationLibrary from the retargeted
## animation packs (Set 1 = Universal Animation Library, Set 2 = Human Basic Motions).
## Every character uses it, since all skeletons are retargeted to Godot's
## SkeletonProfileHumanoid at import (see tools/retarget_setup.gd and the .import files).
##
## Set 1 is used first; Set 2 only fills what Set 1 doesn't have (directional walk/run/sprint,
## falling, hand grip pose). See README "Missing animations" for what neither set provides.
extends Node

const SET1_A := "res://myassets/animations/Set1/UAL1_Standard.glb"
const SET1_B := "res://myassets/animations/Set1/UAL2_Standard.glb"
const SET2 := "res://myassets/animations/Set2/Male/"
const POSES := "res://myassets/animations/Set2/Masked Poses/"

## our name -> [source scene, animation name inside it, loop]
const SOURCES := {
	# --- Set 1 ---
	"idle": [SET1_A, "Idle", true],
	"walk_f": [SET1_A, "Walk", true],
	"run_f": [SET1_A, "Jog_Fwd", true],
	"sprint_f": [SET1_A, "Sprint", true],
	"crouch_idle": [SET1_A, "Crouch_Idle", true],
	"crouch_f": [SET1_A, "Crouch_Fwd", true],
	"jump_start": [SET1_A, "Jump_Start", false],
	"jump": [SET1_A, "Jump", false],
	"land": [SET1_A, "Jump_Land", false],
	"death": [SET1_A, "Death01", false],
	"hit": [SET1_A, "Hit_Chest", false],
	"aim": [SET1_A, "Pistol_Aim_Neutral", true],
	"aim_up": [SET1_A, "Pistol_Aim_Up", true],
	"aim_down": [SET1_A, "Pistol_Aim_Down", true],
	"gun_idle": [SET1_A, "Pistol_Idle", true],
	"shoot": [SET1_A, "Pistol_Shoot", false],
	"reload": [SET1_A, "Pistol_Reload", false],
	"sword_idle": [SET1_A, "Sword_Idle", true],
	"sword_attack": [SET1_A, "Sword_Attack", false],
	"punch": [SET1_A, "Punch_Jab", false],
	"melee_hook": [SET1_B, "Melee_Hook", false],
	"throw": [SET1_B, "OverhandThrow", false],
	"carry": [SET1_B, "Walk_Carry", true],
	# --- Set 2 (only what Set 1 lacks) ---
	"walk_b": [SET2 + "Movement/Walk/HumanM@Walk01_Backward.fbx", "", true],
	"walk_l": [SET2 + "Movement/Walk/HumanM@Walk01_Left.fbx", "", true],
	"walk_r": [SET2 + "Movement/Walk/HumanM@Walk01_Right.fbx", "", true],
	"walk_fl": [SET2 + "Movement/Walk/HumanM@Walk01_ForwardLeft.fbx", "", true],
	"walk_fr": [SET2 + "Movement/Walk/HumanM@Walk01_ForwardRight.fbx", "", true],
	"walk_bl": [SET2 + "Movement/Walk/HumanM@Walk01_BackwardLeft.fbx", "", true],
	"walk_br": [SET2 + "Movement/Walk/HumanM@Walk01_BackwardRight.fbx", "", true],
	"run_b": [SET2 + "Movement/Run/HumanM@Run01_Backward.fbx", "", true],
	"run_l": [SET2 + "Movement/Run/HumanM@Run01_Left.fbx", "", true],
	"run_r": [SET2 + "Movement/Run/HumanM@Run01_Right.fbx", "", true],
	"run_fl": [SET2 + "Movement/Run/HumanM@Run01_ForwardLeft.fbx", "", true],
	"run_fr": [SET2 + "Movement/Run/HumanM@Run01_ForwardRight.fbx", "", true],
	"run_bl": [SET2 + "Movement/Run/HumanM@Run01_BackwardLeft.fbx", "", true],
	"run_br": [SET2 + "Movement/Run/HumanM@Run01_BackwardRight.fbx", "", true],
	"sprint_l": [SET2 + "Movement/Sprint/HumanM@Sprint01_Left.fbx", "", true],
	"sprint_r": [SET2 + "Movement/Sprint/HumanM@Sprint01_Right.fbx", "", true],
	"fall": [SET2 + "Movement/Jump/HumanM@Fall01.fbx", "", true],
	"grip": [POSES + "Human@ObjectGripHands01.fbx", "", true],
}

var _lib: AnimationLibrary
var _scene_cache := {}
var _all_names := PackedStringArray()

func library() -> AnimationLibrary:
	if _lib == null:
		_build()
	return _lib

func has(anim: String) -> bool:
	return library().has_animation(anim)

## Every clip the editor can offer: our named clips, then every clip inside the Set 1 packs
## ("UAL1/Name", "UAL2/Name"), then Set 2 files that are retargeted ("Set2/Folder/File").
func all_clip_names() -> PackedStringArray:
	if not _all_names.is_empty():
		return _all_names
	var names := PackedStringArray(SOURCES.keys())
	for pack in [["UAL1", SET1_A], ["UAL2", SET1_B]]:
		var ap := _source_player(pack[1])
		if ap:
			for n in ap.get_animation_list():
				if n != "RESET" and n != "A_TPose":
					names.append(pack[0] + "/" + n)
	_scan_set2("res://myassets/animations/Set2/", names)
	_all_names = names
	return names

func _scan_set2(dir: String, out: PackedStringArray) -> void:
	var seen := {}
	for f0 in DirAccess.get_files_at(dir):
		# exported builds list "X.fbx.import" (the .fbx itself isn't packed)
		var f := f0.trim_suffix(".remap").trim_suffix(".import")
		if f.get_extension().to_lower() != "fbx" or seen.has(f):
			continue
		seen[f] = true
		var imp := dir + f + ".import"
		if FileAccess.file_exists(imp) and FileAccess.get_file_as_string(imp).contains("GeneralSkeleton"):
			out.append("Set2/" + (dir + f).trim_prefix("res://myassets/animations/Set2/").get_basename())
	for d in DirAccess.get_directories_at(dir):
		_scan_set2(dir + d + "/", out)

## Returns a clip by any name from all_clip_names() (loads it on first use), or null.
func get_clip(clip_name: String) -> Animation:
	if library().has_animation(clip_name):
		return library().get_animation(clip_name)
	# library names can't contain / : , [  -> cache under a safe key
	var key := clip_name.replace("/", "~").replace(":", "_").replace(",", "_").replace("[", "(")
	if _lib.has_animation(key):
		return _lib.get_animation(key)
	var path := ""
	var inner := ""
	if clip_name.begins_with("UAL1/"):
		path = SET1_A
		inner = clip_name.trim_prefix("UAL1/")
	elif clip_name.begins_with("UAL2/"):
		path = SET1_B
		inner = clip_name.trim_prefix("UAL2/")
	elif clip_name.begins_with("Set2/"):
		path = "res://myassets/animations/Set2/" + clip_name.trim_prefix("Set2/") + ".fbx"
	else:
		return null
	var ap := _source_player(path)
	if ap == null:
		return null
	if inner == "":
		var list := ap.get_animation_list()
		if list.is_empty():
			return null
		inner = list[0]
	if not ap.has_animation(inner):
		return null
	var a: Animation = ap.get_animation(inner).duplicate(true)
	var low := inner.to_lower() + clip_name.to_lower()
	a.loop_mode = Animation.LOOP_LINEAR if (low.contains("idle") or low.contains("walk") or low.contains("jog") \
		or low.contains("sprint") or low.contains("run") or low.contains("fwd") or low.contains("aim")) else Animation.LOOP_NONE
	_strip(a)
	_lib.add_animation(key, a)
	return a

func _exit_tree() -> void:
	for ap in _scene_cache.values():
		if is_instance_valid(ap):
			ap.free()
	_scene_cache.clear()

func _source_player(path: String) -> AnimationPlayer:
	if _scene_cache.has(path):
		return _scene_cache[path]
	var ap: AnimationPlayer = null
	if ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		if ps:
			var inst := ps.instantiate()
			ap = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if ap:
				ap = ap.duplicate()  # keep the player (and its libraries) alive
			inst.free()
	_scene_cache[path] = ap
	return ap

func _build() -> void:
	_lib = AnimationLibrary.new()
	var missing := []
	for key in SOURCES:
		var src: Array = SOURCES[key]
		var ap := _source_player(src[0])
		if ap == null:
			missing.append(key)
			continue
		var anim_name: String = src[1]
		if anim_name == "":
			var list := ap.get_animation_list()
			if list.is_empty():
				missing.append(key)
				continue
			anim_name = list[0]
		if not ap.has_animation(anim_name):
			missing.append(key)
			continue
		var a: Animation = ap.get_animation(anim_name).duplicate(true)
		a.loop_mode = Animation.LOOP_LINEAR if src[2] else Animation.LOOP_NONE
		_strip(a)
		_lib.add_animation(key, a)
	if not missing.is_empty():
		push_warning("AnimLib: missing animations (check the .import retarget settings): %s" % ", ".join(missing))

## Keeps only humanoid-skeleton tracks and drops horizontal root motion so clips stay in place.
func _strip(a: Animation) -> void:
	for i in range(a.get_track_count() - 1, -1, -1):
		var p := String(a.track_get_path(i))
		if not p.begins_with("%GeneralSkeleton:"):
			a.remove_track(i)
			continue
		var bone := p.get_slice(":", 1)
		if a.track_get_type(i) == Animation.TYPE_POSITION_3D and bone != "Hips":
			a.remove_track(i)
		elif a.track_get_type(i) == Animation.TYPE_POSITION_3D and bone == "Hips":
			# keep vertical bob, remove forward/sideways drift
			var first: Vector3 = a.track_get_key_value(i, 0) if a.track_get_key_count(i) > 0 else Vector3.ZERO
			for k in a.track_get_key_count(i):
				var v: Vector3 = a.track_get_key_value(i, k)
				a.track_set_key_value(i, k, Vector3(first.x, v.y, first.z))
		elif bone == "Root":
			a.remove_track(i)

## Upper-body bones (used to filter aim/action layers so the legs keep their locomotion).
static func upper_body_bones() -> PackedStringArray:
	var b := PackedStringArray(["Spine", "Chest", "UpperChest", "Neck", "Head"])
	for side in ["Left", "Right"]:
		for part in ["Shoulder", "UpperArm", "LowerArm", "Hand",
				"ThumbMetacarpal", "ThumbProximal", "ThumbDistal",
				"IndexProximal", "IndexIntermediate", "IndexDistal",
				"MiddleProximal", "MiddleIntermediate", "MiddleDistal",
				"RingProximal", "RingIntermediate", "RingDistal",
				"LittleProximal", "LittleIntermediate", "LittleDistal"]:
			b.append(side + part)
	return b

static func finger_bones() -> PackedStringArray:
	var b := PackedStringArray()
	for side in ["Left", "Right"]:
		for part in ["ThumbMetacarpal", "ThumbProximal", "ThumbDistal",
				"IndexProximal", "IndexIntermediate", "IndexDistal",
				"MiddleProximal", "MiddleIntermediate", "MiddleDistal",
				"RingProximal", "RingIntermediate", "RingDistal",
				"LittleProximal", "LittleIntermediate", "LittleDistal"]:
			b.append(side + part)
	return b
