## Writes humanoid retarget settings (BoneMap -> SkeletonProfileHumanoid) into .import files,
## so every character and animation shares the same bone names and AnimLib works on all of them.
##   godot --headless --path . --script tools/retarget_setup.gd -- all
##   godot --headless --path . --script tools/retarget_setup.gd -- mixamo|ual|set2 <skeleton node path> <keep anims 0/1> <res paths...>
## Then reimport (open the editor, or: godot --headless --path . --import).
extends SceneTree

const SIDES := {"Left": ["l", "L", "Left"], "Right": ["r", "R", "Right"]}

static func mixamo_map() -> Dictionary:
	var m := {"Hips": "Hips", "Spine": "Spine", "Chest": "Spine1", "UpperChest": "Spine2", "Neck": "Neck", "Head": "Head"}
	for side in ["Left", "Right"]:
		m[side + "Shoulder"] = side + "Shoulder"
		m[side + "UpperArm"] = side + "Arm"
		m[side + "LowerArm"] = side + "ForeArm"
		m[side + "Hand"] = side + "Hand"
		m[side + "ThumbMetacarpal"] = side + "HandThumb1"
		m[side + "ThumbProximal"] = side + "HandThumb2"
		m[side + "ThumbDistal"] = side + "HandThumb3"
		for f in [["Index", "Index"], ["Middle", "Middle"], ["Ring", "Ring"], ["Little", "Pinky"]]:
			m[side + f[0] + "Proximal"] = side + "Hand" + f[1] + "1"
			m[side + f[0] + "Intermediate"] = side + "Hand" + f[1] + "2"
			m[side + f[0] + "Distal"] = side + "Hand" + f[1] + "3"
		m[side + "UpperLeg"] = side + "UpLeg"
		m[side + "LowerLeg"] = side + "Leg"
		m[side + "Foot"] = side + "Foot"
		m[side + "Toes"] = side + "ToeBase"
	var out := {}
	for k in m:
		out[k] = "mixamorig_" + m[k]
	return out

static func ual_map() -> Dictionary:
	var m := {"Root": "root", "Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_02", "UpperChest": "spine_03", "Neck": "neck_01", "Head": "Head"}
	for side in ["Left", "Right"]:
		var s := "l" if side == "Left" else "r"
		m[side + "Shoulder"] = "clavicle_" + s
		m[side + "UpperArm"] = "upperarm_" + s
		m[side + "LowerArm"] = "lowerarm_" + s
		m[side + "Hand"] = "hand_" + s
		m[side + "ThumbMetacarpal"] = "thumb_01_" + s
		m[side + "ThumbProximal"] = "thumb_02_" + s
		m[side + "ThumbDistal"] = "thumb_03_" + s
		for f in [["Index", "index"], ["Middle", "middle"], ["Ring", "ring"], ["Little", "pinky"]]:
			m[side + f[0] + "Proximal"] = f[1] + "_01_" + s
			m[side + f[0] + "Intermediate"] = f[1] + "_02_" + s
			m[side + f[0] + "Distal"] = f[1] + "_03_" + s
		m[side + "UpperLeg"] = "thigh_" + s
		m[side + "LowerLeg"] = "calf_" + s
		m[side + "Foot"] = "foot_" + s
		m[side + "Toes"] = "ball_" + s
	return m

static func set2_map() -> Dictionary:
	var m := {"Root": "B-root", "Hips": "B-hips", "Spine": "B-spine", "Chest": "B-chest", "Neck": "B-neck", "Head": "B-head", "Jaw": "B-jaw"}
	for side in ["Left", "Right"]:
		var s := "L" if side == "Left" else "R"
		m[side + "Shoulder"] = "B-shoulder." + s
		m[side + "UpperArm"] = "B-upperArm." + s
		m[side + "LowerArm"] = "B-forearm." + s
		m[side + "Hand"] = "B-hand." + s
		m[side + "ThumbMetacarpal"] = "B-thumb01." + s
		m[side + "ThumbProximal"] = "B-thumb02." + s
		m[side + "ThumbDistal"] = "B-thumb03." + s
		for f in [["Index", "indexFinger"], ["Middle", "middleFinger"], ["Ring", "ringFinger"], ["Little", "pinky"]]:
			m[side + f[0] + "Proximal"] = "B-" + f[1] + "01." + s
			m[side + f[0] + "Intermediate"] = "B-" + f[1] + "02." + s
			m[side + f[0] + "Distal"] = "B-" + f[1] + "03." + s
		m[side + "UpperLeg"] = "B-thigh." + s
		m[side + "LowerLeg"] = "B-shin." + s
		m[side + "Foot"] = "B-foot." + s
		m[side + "Toes"] = "B-toe." + s
	return m

static func make_bone_map(m: Dictionary) -> BoneMap:
	var bm := BoneMap.new()
	bm.profile = SkeletonProfileHumanoid.new()
	for k in m:
		bm.set_skeleton_bone_name(StringName(k), StringName(m[k]))
	return bm

## kind: "mixamo" | "ual" | "set2"; skel_path: node path of the Skeleton3D in the imported scene.
static func configure(res_path: String, kind: String, skel_path: String, keep_anims: bool) -> void:
	var imp := res_path + ".import"
	var cf := ConfigFile.new()
	if FileAccess.file_exists(imp):
		cf.load(imp)
	else:
		cf.set_value("remap", "importer", "scene")
		cf.set_value("remap", "type", "PackedScene")
		cf.set_value("deps", "source_file", res_path)
	var m: Dictionary = {"mixamo": mixamo_map(), "ual": ual_map(), "set2": set2_map()}[kind]
	var subs: Dictionary = cf.get_value("params", "_subresources", {})
	var nodes: Dictionary = subs.get("nodes", {})
	nodes["PATH:" + skel_path] = {
		"retarget/bone_map": make_bone_map(m),
		"retarget/bone_renamer/rename_bones": true,
		"retarget/bone_renamer/unique_node/make_unique": true,
		"retarget/bone_renamer/unique_node/skeleton_name": "GeneralSkeleton",
		"retarget/rest_fixer/apply_node_transforms": true,
		"retarget/rest_fixer/normalize_position_tracks": true,
		"retarget/rest_fixer/reset_all_bone_poses_after_import": true,
		"retarget/rest_fixer/retarget_method": 1,
		"retarget/rest_fixer/keep_global_rest_on_leftovers": true,
		"retarget/rest_fixer/fix_silhouette/enable": true,
		"retarget/rest_fixer/fix_silhouette/threshold": 15.0,
		"retarget/rest_fixer/fix_silhouette/base_height_adjustment": 0.0,
		"retarget/remove_tracks/except_bone_transform": false,
		"retarget/remove_tracks/unimportant_positions": false,
		"retarget/remove_tracks/unmapped_bones": false,
	}
	subs["nodes"] = nodes
	cf.set_value("params", "_subresources", subs)
	cf.set_value("params", "animation/import", keep_anims)
	cf.set_value("params", "animation/fps", 30)
	cf.save(imp)
	print("configured ", res_path)

const SET2_FILES := [
	"Movement/Walk/HumanM@Walk01_Backward.fbx", "Movement/Walk/HumanM@Walk01_Left.fbx", "Movement/Walk/HumanM@Walk01_Right.fbx",
	"Movement/Walk/HumanM@Walk01_ForwardLeft.fbx", "Movement/Walk/HumanM@Walk01_ForwardRight.fbx",
	"Movement/Walk/HumanM@Walk01_BackwardLeft.fbx", "Movement/Walk/HumanM@Walk01_BackwardRight.fbx",
	"Movement/Walk/HumanM@Walk01_Forward.fbx",
	"Movement/Run/HumanM@Run01_Backward.fbx", "Movement/Run/HumanM@Run01_Left.fbx", "Movement/Run/HumanM@Run01_Right.fbx",
	"Movement/Run/HumanM@Run01_ForwardLeft.fbx", "Movement/Run/HumanM@Run01_ForwardRight.fbx",
	"Movement/Run/HumanM@Run01_BackwardLeft.fbx", "Movement/Run/HumanM@Run01_BackwardRight.fbx",
	"Movement/Run/HumanM@Run01_Forward.fbx",
	"Movement/Sprint/HumanM@Sprint01_Forward.fbx", "Movement/Sprint/HumanM@Sprint01_Left.fbx", "Movement/Sprint/HumanM@Sprint01_Right.fbx",
	"Movement/Jump/HumanM@Fall01.fbx", "Movement/Jump/HumanM@Jump01 - Begin.fbx", "Movement/Jump/HumanM@Jump01 - Land.fbx",
	"Idles/HumanM@Idle01.fbx",
]

static func configure_all() -> void:
	for f in ["res://myassets/animations/Set1/UAL1_Standard.glb", "res://myassets/animations/Set1/UAL2_Standard.glb"]:
		configure(f, "ual", "Armature/Skeleton3D", true)
	for f in SET2_FILES:
		configure("res://myassets/animations/Set2/Male/" + f, "set2", "Skeleton3D", true)
	for f in ["Human@ObjectGripHands01.fbx", "Human@HandsClosed01.fbx"]:
		configure("res://myassets/animations/Set2/Masked Poses/" + f, "set2", "Skeleton3D", true)
	var cat: Array = JSON.parse_string(FileAccess.get_file_as_string("res://characters/catalog.json"))
	for e in cat:
		configure(e["path"], "mixamo", "Skeleton3D", false)

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0 and a[0] == "all":
		configure_all()
		quit()
		return
	# args: kind skel_path keep_anims file...
	var kind := a[0]
	var skel := a[1]
	var keep := a[2] == "1"
	for i in range(3, a.size()):
		configure(a[i], kind, skel, keep)
	quit()
