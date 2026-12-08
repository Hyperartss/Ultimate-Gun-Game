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
##   *_keys    action -> Array of keyframes. A key holds any of these channels:
##               "t": seconds,
##               "pos"/"rot": weapon offset (Vector3, rot in degrees),
##               "bones": {bone: {"pos": Vector3, "rot": Vector3 deg}}  (hands, fingers, gun parts)
##             Each channel blends only between the keys that contain it. Offsets are added on top
##             of the rest pose and the clip, so an action with no clip can still be animated.
##   *_bone_rest  bone -> {"pos", "rot"} offset applied in every action (e.g. fix a finger grip).
##             First-person bone names are "<skeleton path>:<bone>" (arms rig + gun parts);
##             third-person names are humanoid bones ("LeftHand", "RightIndexProximal"...) or
##             "<weapon skeleton path>:<bone>" for the held weapon's parts.
##   *_group_rest  category -> {"pos", "rot", "scale", "bones": {...}}. One rest pose for
##             every action in that category (ADS, reload...). It is layered entry by entry
##             over the plain rest pose above, so only the parts that differ are stored.
##   *_grips   "GripR"/"GripL" -> {"pos", "rot"}: moves where each hand holds the weapon (the
##             weapon's grip markers), in every action of that view. pos is in the weapon's space.
##   fp_left   action -> [{"t", "pos", "w"}]: first-person left hand for IK weapons. While the
##             action plays the left hand leaves its grip by weight w (0-1) and goes to pos, in
##             the weapon's own frame (origin = right grip, -Z = barrel, +Y = up, +X = right):
##             reaching for a magazine, feeding shells, slapping a battery in. Replaces the
##             view's built-in left-hand path for that action. Keys that replace an action
##             without an fp_left entry leave the left hand on its grip.
##   fp_mag    first-person reload prop (IK weapons): what the left hand pulls out and puts in.
##             {"kind": "mag" | "break" | "battery" | "rocket" (a label for you),
##              "shape": "box" | "cyl", "size": Vector3 (box size; cyl: x = radius, y = length),
##              "count": shells side by side, "color": Color, "mesh": "res://..." (optional
##              Mesh or PackedScene used instead of the placeholder shape),
##              "slot_pos"/"slot_rot": where it sits in the weapon (weapon frame, like fp_left),
##              "hand_pos"/"hand_rot": offset from the left-hand target while held,
##              "action": "reload", "events": [[t, what], ...] in that action's key time}
##             what: "grab" (prop leaves the slot in the hand), "drop" (falls out of the hand),
##             "new" (fresh one appears in the hand), "seat" (goes into the slot), "eject" (spent
##             ones pop out of the slot: shells, a casing), "hide".
##             "part": "<name>" uses one of fp_parts (the model's own magazine) instead of a
##             placeholder: it leaves the gun on grab / eject and is back after seat.
##             "prop_part": "<name>" makes the hand prop a copy of that part (the rocket you load
##             is the model's own rocket) without hiding the part itself.
##             "slots": [Vector3...] with [t, "seat", i] events seats each round in its own spot.
##             "parts": [names] instead of "part": one model part per round (the Super Shotgun's
##             two shells); an event's 3rd value picks which.
##             "rounds": [t0, t1, ... tN]: the reload loads N rounds one after another, round k
##             between t(k-1) and tk (t0 = when the first one starts). A partial reload skips the
##             first rounds, so with 1 of 4 missing only the last round plays (reload_plan).
##   fp_ammo_parts  [part names]: one part per round left (Quake rockets in the rack).
##   fp_parts  pieces of the first-person model that move on their own: {name: {"surfaces":
##             [...], "box": [lo, hi], "islands": [lo, hi], "pivot": Vector3, "parent": name}}
##             (weapon frame), "group": true (a pivot with no geometry that other parts hang
##             from, e.g. a rack that slides), "mirror_y": "center" / "auto" / a height (adds the missing bottom half),
##             "two_sided": true. Key them like bones as "part:<name>" (Barrels breaking open,
##             a Ray Gun's barrel flipping up); they show in the editor's target list.
##   tp_hold   third-person carry style override ("" = the weapon's own hold_style):
##             pistol | rifle | heavy | melee | throwable.
class_name WeaponAnimProfile
extends Resource

## First-person actions (WeaponModel names). Loops first.
const FP_ACTIONS := ["idle", "walk", "sprint", "crouch_idle", "crouch_walk", "ads_idle", "ads_walk",
	"draw", "fire", "ads_fire", "ads_in", "ads_out", "reload", "reload_start", "reload_step", "reload_end",
	"melee", "throw", "swing", "swing_alt", "lunge",
	# fiction weapons: Lancer chainsaw, Buster / BFG charge (one-shot) and charge_hold (held while
	# charging or drawing a bow), lightsaber block (held) and deflect
	"chainsaw", "charge", "charge_hold", "block", "deflect"]
const FP_LOOPS := ["idle", "walk", "sprint", "crouch_idle", "crouch_walk", "ads_idle", "ads_walk", "charge_hold", "block"]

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

## Rest pose categories: one rest pose covers every action in the group, so a grip or weapon
## offset can be set once for ADS, reload, melee... instead of once per action. The plain rest
## pose above still covers every action that is not listed here.
const FP_CATEGORIES := {
	"ADS": ["ads_idle", "ads_walk", "ads_in", "ads_out", "ads_fire"],
	"Reload": ["reload", "reload_start", "reload_step", "reload_end"],
	"Melee": ["melee", "throw", "swing", "swing_alt", "lunge"],
}
const TP_CATEGORIES := {
	"Aim": ["aim", "aim_up", "aim_down", "shoot"],
	"Reload": ["reload"],
	"Melee": ["hold_melee", "sword_attack", "melee_hook", "punch"],
	"Throw": ["hold_throwable", "throw"],
}

@export var fp_pos := Vector3.ZERO
@export var fp_rot := Vector3.ZERO
@export var fp_scale := 1.0
@export var fp_clips: Dictionary = {}
@export var fp_speed: Dictionary = {}
@export var fp_keys: Dictionary = {}

@export var fp_bone_rest: Dictionary = {}
@export var fp_group_rest: Dictionary = {}

@export var tp_pos := Vector3.ZERO
@export var tp_rot := Vector3.ZERO
@export var tp_scale := 1.0
@export var tp_clips: Dictionary = {}
@export var tp_speed: Dictionary = {}
@export var tp_keys: Dictionary = {}
@export var tp_bone_rest: Dictionary = {}
@export var tp_group_rest: Dictionary = {}
@export var fp_grips: Dictionary = {}
@export var tp_grips: Dictionary = {}
## First-person left-hand keys per action (see the header).
@export var fp_left: Dictionary = {}
## First-person reload prop: magazine / shells / battery (see the header).
@export var fp_mag: Dictionary = {}
## First-person weapon parts split off the model (see the header).
@export var fp_parts: Dictionary = {}
## fp_parts that show the rounds left, one each (rockets in a rack): part i shows while the gun
## holds more than i rounds, and during the reload each "seat" event brings one back.
@export var fp_ammo_parts: Array = []
## "" or one of HOLD_STYLES (see the header).
@export var tp_hold := ""

const HOLD_STYLES := ["pistol", "rifle", "heavy", "melee", "throwable"]
const GRIPS := ["GripR", "GripL"]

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

func grips(fp: bool) -> Dictionary:
	return fp_grips if fp else tp_grips

## Third-person carry style for a weapon: the profile's override, else the weapon's own.
func hold_style_for(w: WeaponData) -> String:
	return tp_hold if tp_hold in HOLD_STYLES else w.hold_style

## Deep copy (Arrays / Dictionaries included), for undo snapshots and saving.
func clone() -> WeaponAnimProfile:
	var c := WeaponAnimProfile.new()
	for prop in get_property_list():
		if not (prop["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (prop["usage"] & PROPERTY_USAGE_STORAGE):
			continue
		var v = get(prop["name"])
		c.set(prop["name"], v.duplicate(true) if v is Array or v is Dictionary else v)
	return c

func bone_rest(fp: bool) -> Dictionary:
	return fp_bone_rest if fp else tp_bone_rest

## Rest pose categories for a view: category name -> the actions it covers.
static func categories(fp: bool) -> Dictionary:
	return FP_CATEGORIES if fp else TP_CATEGORIES

## Category an action belongs to. "" = the plain rest pose (all other actions).
static func category_of(fp: bool, action: String) -> String:
	var cats := categories(fp)
	for cat in cats:
		if action in (cats[cat] as Array):
			return cat
	return ""

func group_rest(fp: bool) -> Dictionary:
	return fp_group_rest if fp else tp_group_rest

## Category pose data (created on demand when editing).
func group_data(fp: bool, group: String) -> Dictionary:
	var d := group_rest(fp)
	if not d.has(group):
		d[group] = {}
	return d[group]

## Weapon rest offset [pos, rot, scale] used by an action: its category's pose where it has
## one, otherwise the plain rest pose.
func rest_for(fp: bool, action: String) -> Array:
	var r := rest(fp)
	var g := category_of(fp, action)
	if g == "":
		return r
	var d: Dictionary = group_rest(fp).get(g, {})
	return [d.get("pos", r[0]), d.get("rot", r[1]), float(d.get("scale", r[2]))]

## Bone rest pose used by an action: the plain rest pose with the category's bones on top.
func bone_rest_for(fp: bool, action: String) -> Dictionary:
	var out: Dictionary = bone_rest(fp).duplicate()
	var g := category_of(fp, action)
	if g == "":
		return out
	var d: Dictionary = group_rest(fp).get(g, {})
	var b: Dictionary = d.get("bones", {})
	for n in b:
		out[n] = b[n]
	return out

## Partial reload: [fraction of the full reload time it takes, skip window (x = from,
## y = to, in key time)] when `missing` of `magazine` rounds are gone. Needs fp_mag "rounds";
## other weapons always do the full reload ([1.0, Vector2.ZERO]).
func reload_plan(missing: int, magazine: int) -> Array:
	var r: Array = fp_mag.get("rounds", [])
	if r.size() < 2 or magazine <= 0 or missing >= magazine:
		return [1.0, Vector2.ZERO]
	var n := r.size() - 1
	var need := clampi(ceili(float(missing) * float(n) / float(magazine)), 1, n)
	if need >= n:
		return [1.0, Vector2.ZERO]
	var skip := Vector2(float(r[0]), float(r[n - need]))
	var total := keys_length(keys_of(true, String(fp_mag.get("action", "reload"))))
	if total <= 0.0:
		return [1.0, Vector2.ZERO]
	return [clampf((total - (skip.y - skip.x)) / total, 0.1, 1.0), skip]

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

## Weapon offset [pos, rot_degrees] at time t (only keys that have a weapon channel count).
static func sample(k: Array, t: float) -> Array:
	return _sample_track(k.filter(func(key): return key.has("pos")), t)

## Bone offsets at time t: {bone: [pos, rot_degrees]} for every bone keyed in this action.
static func sample_bones(k: Array, t: float) -> Dictionary:
	var names := {}
	for key in k:
		if key.has("bones"):
			for b in key["bones"]:
				names[b] = true
	var out := {}
	for b in names:
		var track := []
		for key in k:
			if key.has("bones") and key["bones"].has(b):
				track.append({"t": key["t"], "pos": key["bones"][b].get("pos", Vector3.ZERO),
					"rot": key["bones"][b].get("rot", Vector3.ZERO)})
		out[b] = _sample_track(track, t)
	return out

## Smooth interpolation over {"t","pos","rot"} keys. Eases in from zero before the first key
## and holds the last key after it.
static func _sample_track(k: Array, t: float) -> Array:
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
			return [(prev["pos"] as Vector3).lerp(key["pos"], f), _slerp_euler(prev["rot"], key["rot"], f)]
		prev = key
	return [prev["pos"], prev["rot"]]

## Rotation keys are Euler degrees, but they're blended along the shortest arc so big swings
## (a sword slash) sweep cleanly instead of tumbling through every axis.
static func _slerp_euler(a: Vector3, b: Vector3, f: float) -> Vector3:
	if a == b or f <= 0.0:
		return a
	if f >= 1.0:
		return b
	var q := euler_quat(a).slerp(euler_quat(b), f)
	var e := Basis(q).get_euler()
	return Vector3(rad_to_deg(e.x), rad_to_deg(e.y), rad_to_deg(e.z))

## Applies rest offset + key offset to a weapon's original local transform. Position offsets
## are in the parent's space; rotations turn the weapon around its own origin.
static func compose(orig: Transform3D, rest_pos: Vector3, rest_rot: Vector3, rest_scale: float,
		key_pos: Vector3, key_rot: Vector3) -> Transform3D:
	var r := Basis.from_euler(_rad(key_rot)) * Basis.from_euler(_rad(rest_rot))
	var b := r * orig.basis.scaled(Vector3.ONE * maxf(0.01, rest_scale))
	return Transform3D(b, orig.origin + rest_pos + key_pos)

static func euler_quat(deg: Vector3) -> Quaternion:
	return Quaternion.from_euler(_rad(deg))

static func _rad(v: Vector3) -> Vector3:
	return Vector3(deg_to_rad(v.x), deg_to_rad(v.y), deg_to_rad(v.z))
