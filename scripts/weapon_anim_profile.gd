## Per-weapon animation settings made with the in-game Animation Editor (main menu ->
## ANIMATION EDITOR). One file per weapon: res://weapons/anim/<weapon file name>.tres
## (or user://weapon_anims/ when running an exported build). You can also edit these files
## in the Godot inspector.
##
## Everything is stored separately for first person (fp_*) and third person (tp_*):
##   *_pos / *_rot / *_scale   rest offset of the weapon (rot in degrees)
##   *_clips   action -> clip name. Missing = the weapon's default, "-" = no clip.
##             First person: clips from the view model's own AnimationPlayer.
##             Third person: any clip from the animation packs (AnimLib names).
##   *_speed   action -> playback speed (1 = normal)
##   *_keys    action -> Array of keyframes {"t": seconds, "pos": Vector3, "rot": Vector3 deg}
##             Offsets added on top of the rest pose and the clip. Lets you animate a
##             weapon that has no clip for an action (e.g. a reload dip or a recoil kick).
class_name WeaponAnimProfile
extends Resource

## First-person actions (WeaponModel names). Loops first.
const FP_ACTIONS := ["idle", "walk", "sprint", "crouch_idle", "crouch_walk", "ads_idle", "ads_walk",
	"draw", "fire", "ads_fire", "ads_in", "ads_out", "reload", "reload_start", "reload_step", "reload_end",
	"melee", "throw", "swing", "swing_alt", "lunge"]
const FP_LOOPS := ["idle", "walk", "sprint", "crouch_idle", "crouch_walk", "ads_idle", "ads_walk"]

## Third-person slots (CharacterModel). Holds are loops (upper body), the rest are one-shots.
const TP_SLOTS := ["aim", "aim_up", "aim_down", "hold_melee", "hold_throwable",
	"shoot", "reload", "sword_attack", "melee_hook", "punch", "throw"]
const TP_LOOPS := ["aim", "aim_up", "aim_down", "hold_melee", "hold_throwable"]
const TP_DEFAULT_CLIPS := {
	"aim": "aim", "aim_up": "aim_up", "aim_down": "aim_down",
	"hold_melee": "sword_idle", "hold_throwable": "gun_idle",
	"shoot": "shoot", "reload": "reload", "sword_attack": "sword_attack",
	"melee_hook": "melee_hook", "punch": "punch", "throw": "throw",
}
const TP_LABELS := {
	"aim": "Hold / aim (gun)", "aim_up": "Aim up (gun)", "aim_down": "Aim down (gun)",
	"hold_melee": "Hold (melee)", "hold_throwable": "Hold (throwable)",
	"shoot": "Shoot", "reload": "Reload", "sword_attack": "Melee weapon attack",
	"melee_hook": "Melee hook", "punch": "Quick melee / punch", "throw": "Throw",
}

@export var fp_pos := Vector3.ZERO
@export var fp_rot := Vector3.ZERO
@export var fp_scale := 1.0
@export var fp_clips: Dictionary = {}
@export var fp_speed: Dictionary = {}
@export var fp_keys: Dictionary = {}

@export var tp_pos := Vector3.ZERO
@export var tp_rot := Vector3.ZERO
@export var tp_scale := 1.0
@export var tp_clips: Dictionary = {}
@export var tp_speed: Dictionary = {}
@export var tp_keys: Dictionary = {}

const RES_DIR := "res://weapons/anim/"
const USER_DIR := "user://weapon_anims/"

static var _cache := {}

static func file_name(w: WeaponData) -> String:
	if w == null:
		return ""
	var base := w.resource_path.get_file().get_basename()
	return (base if base != "" else w.display_name.to_snake_case()) + ".tres"

## Returns the saved profile for a weapon, or an empty one (never null).
static func for_weapon(w: WeaponData) -> WeaponAnimProfile:
	var f := file_name(w)
	if _cache.has(f):
		return _cache[f]
	var p: WeaponAnimProfile = null
	for dir in [USER_DIR, RES_DIR]:
		if ResourceLoader.exists(dir + f):
			p = ResourceLoader.load(dir + f, "", ResourceLoader.CACHE_MODE_IGNORE) as WeaponAnimProfile
			if p:
				break
	if p == null:
		p = WeaponAnimProfile.new()
	_cache[f] = p
	return p

## Saves into the project when running from the Godot editor, otherwise into user://.
static func save_for(w: WeaponData, p: WeaponAnimProfile) -> Error:
	var dir := RES_DIR if OS.has_feature("editor") else USER_DIR
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var err := ResourceSaver.save(p, dir + file_name(w))
	if err == OK:
		_cache[file_name(w)] = p
	return err

# ------------------------------------------------------------- accessors (fp = first person)

func rest(fp: bool) -> Array:
	return [fp_pos, fp_rot, fp_scale] if fp else [tp_pos, tp_rot, tp_scale]

func clips(fp: bool) -> Dictionary:
	return fp_clips if fp else tp_clips

func speeds(fp: bool) -> Dictionary:
	return fp_speed if fp else tp_speed

func keys(fp: bool) -> Dictionary:
	return fp_keys if fp else tp_keys

func speed_of(fp: bool, action: String) -> float:
	return maxf(0.05, float(speeds(fp).get(action, 1.0)))

func keys_of(fp: bool, action: String) -> Array:
	return keys(fp).get(action, [])

func has_keys(fp: bool, action: String) -> bool:
	return not keys_of(fp, action).is_empty()

# ------------------------------------------------------------- keyframe math

static func keys_length(k: Array) -> float:
	var l := 0.0
	for key in k:
		l = maxf(l, float(key["t"]))
	return l

static func sorted_keys(k: Array) -> Array:
	var s := k.duplicate()
	s.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
	return s

## Offset [pos, rot_degrees] at time t. Before the first key it eases in from rest,
## after the last key it holds the last key. Smooth (ease in/out) between keys.
static func sample(k: Array, t: float) -> Array:
	if k.is_empty():
		return [Vector3.ZERO, Vector3.ZERO]
	var s := sorted_keys(k)
	var prev := {"t": 0.0, "pos": Vector3.ZERO, "rot": Vector3.ZERO}
	if float(s[0]["t"]) <= 0.0:
		prev = s[0]
	for key in s:
		var kt := float(key["t"])
		if t <= kt:
			var pt := float(prev["t"])
			var f := 1.0 if kt <= pt else clampf((t - pt) / (kt - pt), 0.0, 1.0)
			f = f * f * (3.0 - 2.0 * f)
			return [(prev["pos"] as Vector3).lerp(key["pos"], f), (prev["rot"] as Vector3).lerp(key["rot"], f)]
		prev = key
	return [prev["pos"], prev["rot"]]

## Applies rest offset + key offset to a weapon's original local transform. Position offsets
## are in the parent's space; rotations turn the weapon around its own origin.
static func compose(orig: Transform3D, rest_pos: Vector3, rest_rot: Vector3, rest_scale: float,
		key_pos: Vector3, key_rot: Vector3) -> Transform3D:
	var r := Basis.from_euler(_rad(key_rot)) * Basis.from_euler(_rad(rest_rot))
	var b := r * orig.basis.scaled(Vector3.ONE * maxf(0.01, rest_scale))
	return Transform3D(b, orig.origin + rest_pos + key_pos)

static func _rad(v: Vector3) -> Vector3:
	return Vector3(deg_to_rad(v.x), deg_to_rad(v.y), deg_to_rad(v.z))
