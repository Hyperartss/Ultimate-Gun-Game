## Root script for weapon model scenes (first-person view models and third-person world models).
## The player tells it what's happening (base state + one-shot actions); it plays whatever
## animation is mapped in `anim_map`. Missing animations are simply skipped, and the player
## adds procedural motion (bob/sway/recoil) on top.
class_name WeaponModel
extends Node3D

signal action_finished(action: StringName)

@export var anim_player: AnimationPlayer
## Barrel tip. Tracers and muzzle flashes start here. Auto-found by name "Muzzle" if empty.
@export var muzzle: Node3D
## game state/action -> animation name in anim_player.
## Base loops: idle, walk, sprint, crouch_idle, crouch_walk, ads_idle, ads_walk
## One-shots: fire, ads_fire, ads_in, ads_out, reload, reload_start, reload_step, reload_end,
##            draw, melee, throw, swing, swing_alt, lunge
@export var anim_map: Dictionary = {}
## Base loops that should repeat.
@export var loop_states: PackedStringArray = ["idle", "walk", "sprint", "crouch_idle", "crouch_walk", "ads_idle", "ads_walk"]
@export var blend_time := 0.12
## Adds procedural bob/sway when walking (turn off if the animations already have it).
@export var procedural_bob := false
## Nodes shown only while the weapon is "loaded" (e.g. a grenade in hand), hidden after throwing.
@export var throwable_item: Node3D

var _base := &"idle"
var _busy := &""

# --- animation profile layer (see WeaponAnimProfile / the Animation Editor)
var _orig := Transform3D.IDENTITY
var _orig_map := {}
var _rest := [Vector3.ZERO, Vector3.ZERO, 1.0]
var _keys := {}          # action -> keyframes
var _speeds := {}        # action -> speed
var _track := &""        # action whose keys are playing
var _track_t := 0.0      # time in clip/key time
var _track_rate := 1.0
var _track_len := 0.0
var _track_loop := false
var _offset := [Vector3.ZERO, Vector3.ZERO]
var _blend_from := [Vector3.ZERO, Vector3.ZERO]
var _blend_t := 1.0
var _bone_rest := {}      # bone -> [pos, rot_deg]
var _profile: WeaponAnimProfile
var _fp := true
var _base_alias := ""
var _bones := {}          # sampled key bone offsets: bone -> [pos, rot_deg]
var _bones_from := {}
var _bone_out := {}       # final: bone -> [pos, Quaternion]  (read by BoneOffsetModifier)
## When true the editor drives the pose (editor_pose) and nothing advances on its own.
var editor_mode := false

func _enter_tree() -> void:
	if _orig_map.is_empty():
		_orig = transform
		_orig_map = anim_map.duplicate()

func _ready() -> void:
	if muzzle == null:
		muzzle = find_child("Muzzle*", true, false) as Node3D
	if anim_player == null:
		anim_player = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim_player:
		for st in loop_states:
			var n := _clip(StringName(st))
			if n != &"" and anim_player.has_animation(n):
				anim_player.get_animation(n).loop_mode = Animation.LOOP_LINEAR
		anim_player.animation_finished.connect(_on_finished)
	_ensure_bone_modifiers()
	if editor_mode:
		return
	if not play_action(&"draw"):
		_play_base(true)

func _clip(key: StringName) -> StringName:
	return StringName(anim_map.get(String(key), ""))

func _has_clip(key: StringName) -> bool:
	var n := _clip(key)
	return anim_player != null and n != &"" and anim_player.has_animation(n)

func has_action(key: StringName) -> bool:
	return _has_clip(key) or _keys.has(String(key))

func _speed(key: StringName) -> float:
	return maxf(0.05, float(_speeds.get(String(key), 1.0)))

## Natural length in clip/key time (before speed).
func _natural_length(key: StringName) -> float:
	var l := 0.0
	if _has_clip(key):
		l = anim_player.get_animation(_clip(key)).length
	if _keys.has(String(key)):
		l = maxf(l, WeaponAnimProfile.keys_length(_keys[String(key)]))
	return l

## Real playback length in seconds (with the profile's speed).
func action_length(key: StringName) -> float:
	return _natural_length(key) / _speed(key) if has_action(key) else 0.0

## Clip names available in this model's AnimationPlayer.
func clip_list() -> PackedStringArray:
	var out := PackedStringArray()
	if anim_player:
		for n in anim_player.get_animation_list():
			if n != "RESET":
				out.append(n)
	return out

## The clip mapped to an action by the weapon scene itself (before any profile).
func default_clip(key: String) -> String:
	return String(_orig_map.get(key, ""))

## Applies a WeaponAnimProfile. fp = first person view model, else third-person world model.
## base_alias: for third person, the hold slot whose keys play while idle ("aim" etc).
func apply_profile(p: WeaponAnimProfile, fp: bool, base_alias: String = "") -> void:
	if _orig_map.is_empty():
		_orig = transform
		_orig_map = anim_map.duplicate()
	anim_map = _orig_map.duplicate()
	_profile = p
	_fp = fp
	_base_alias = base_alias
	if p == null:
		_keys = {}
		_speeds = {}
	else:
		_speeds = p.speeds(fp).duplicate()
		_keys = {}
		for k in p.keys(fp):
			if not (p.keys(fp)[k] as Array).is_empty():
				_keys[k] = p.keys(fp)[k]
		if base_alias != "" and _keys.has(base_alias):
			_keys["idle"] = _keys[base_alias]
			if _speeds.has(base_alias):
				_speeds["idle"] = _speeds[base_alias]
		if fp:
			var c := p.clips(true)
			for k in c:
				if String(c[k]) == "-":
					anim_map.erase(k)
				elif String(c[k]) != "" and anim_player and anim_player.has_animation(StringName(c[k])):
					anim_map[k] = c[k]
	if anim_player:
		for st in loop_states:
			if _has_clip(StringName(st)):
				anim_player.get_animation(_clip(StringName(st))).loop_mode = Animation.LOOP_LINEAR
	_start_track(_busy if _busy != &"" else _base, 1.0, _busy == &"")
	_apply_offset()

func get_muzzle_position() -> Vector3:
	return muzzle.global_position if muzzle else global_position

func is_busy() -> bool:
	return _busy != &""

## Base loop: idle | walk | sprint | crouch_idle | crouch_walk | ads_idle | ads_walk
func set_base(state: StringName) -> void:
	if not has_action(state):
		state = &"ads_idle" if state == &"ads_walk" and has_action(&"ads_idle") else (&"idle" if not state.begins_with("ads") else state)
		if not has_action(state):
			state = &"idle"
	if state == _base:
		return
	_base = state
	if _busy == &"":
		_play_base(false)

func _play_base(instant: bool) -> void:
	if _has_clip(_base):
		anim_player.play(_clip(_base), 0.0 if instant else blend_time, _speed(_base))
	_start_track(_base, _speed(_base), true)

## Plays a one-shot. duration > 0 stretches it to that many seconds. Returns false if missing.
func play_action(action: StringName, duration: float = 0.0) -> bool:
	if not has_action(action):
		return false
	var length := _natural_length(action)
	var speed := length / duration if duration > 0.0 and length > 0.0 else _speed(action)
	if _has_clip(action):
		anim_player.stop()
		anim_player.play(_clip(action), 0.05, speed)
	_busy = action
	_start_track(action, speed, false)
	return true

func cancel_action() -> void:
	if _busy != &"":
		_busy = &""
		_play_base(false)

func _on_finished(_anim_name: StringName) -> void:
	pass  # one-shots end in _process, so clips and keyframes stay in sync

func _finish_action() -> void:
	var done := _busy
	_busy = &""
	_play_base(false)
	action_finished.emit(done)

func _start_track(action: StringName, rate: float, loop: bool) -> void:
	_blend_from = _offset.duplicate()
	# Bone offsets are attachment fixes (gun in the hands, finger grip), not motion. Start the
	# blend from the new action's own first frame: the clip switches instantly, so an offset
	# that exists on one action and not the next has to switch at the same moment or the gun
	# slides out of the hands for the length of the blend (visible on every ADS in/out).
	var keys: Array = _keys.get(String(action), [])
	_bones_from = WeaponAnimProfile.sample_bones(keys, 0.0)
	_bones = _bones_from.duplicate()
	_blend_t = 0.0 if _track != action else _blend_t
	_track = action
	_track_t = 0.0
	_track_rate = rate
	_track_loop = loop
	_track_len = _natural_length(action)
	_apply_rest(String(action))

## Picks the rest pose the action uses: its category's pose if the weapon has one for that
## category (ADS, reload, melee...), otherwise the plain rest pose.
func _apply_rest(action: String) -> void:
	_rest = [Vector3.ZERO, Vector3.ZERO, 1.0]
	_bone_rest = {}
	if _profile == null:
		return
	var a := action
	if a == "idle" and _base_alias != "":
		a = _base_alias
	_rest = _profile.rest_for(_fp, a)
	var br := _profile.bone_rest_for(_fp, a)
	for b in br:
		_bone_rest[b] = [br[b].get("pos", Vector3.ZERO), br[b].get("rot", Vector3.ZERO)]

func _process(delta: float) -> void:
	if editor_mode:
		return
	_track_t += delta * _track_rate
	if _busy != &"" and _track_t >= _track_len:
		_finish_action()
	elif _track_loop and _track_len > 0.0 and _track_t > _track_len:
		_track_t = fmod(_track_t, _track_len)
	_blend_t = minf(1.0, _blend_t + delta / 0.12)
	var k: Array = _keys.get(String(_track), [])
	var target: Array = WeaponAnimProfile.sample(k, _track_t)
	var bones := WeaponAnimProfile.sample_bones(k, _track_t)
	if _blend_t < 1.0:
		var f := _blend_t * _blend_t * (3.0 - 2.0 * _blend_t)
		target = [(_blend_from[0] as Vector3).lerp(target[0], f), (_blend_from[1] as Vector3).lerp(target[1], f)]
		var mixed := {}
		for b in bones.keys() + _bones_from.keys():
			var a: Array = _bones_from.get(b, [Vector3.ZERO, Vector3.ZERO])
			var c: Array = bones.get(b, [Vector3.ZERO, Vector3.ZERO])
			mixed[b] = [(a[0] as Vector3).lerp(c[0], f), (a[1] as Vector3).lerp(c[1], f)]
		bones = mixed
	_offset = target
	_bones = bones
	_apply_offset()

func _apply_offset() -> void:
	transform = WeaponAnimProfile.compose(_orig, _rest[0], _rest[1], _rest[2], _offset[0], _offset[1])
	var out := {}
	for b in _bone_rest.keys() + _bones.keys():
		if out.has(b):
			continue
		var r: Array = _bone_rest.get(b, [Vector3.ZERO, Vector3.ZERO])
		var k: Array = _bones.get(b, [Vector3.ZERO, Vector3.ZERO])
		out[b] = [(r[0] as Vector3) + (k[0] as Vector3),
			WeaponAnimProfile.euler_quat(r[1]) * WeaponAnimProfile.euler_quat(k[1])]
	_bone_out = out

## Current bone offsets {bone: [pos, Quaternion]} (used by BoneOffsetModifier).
func get_bone_offsets() -> Dictionary:
	return _bone_out

## Every skeleton in this model gets a modifier that applies bone offsets keyed as "<path>:<bone>".
func _ensure_bone_modifiers() -> void:
	for sk in find_children("*", "Skeleton3D", true, false):
		var has_mod := false
		for c in sk.get_children():
			if c is BoneOffsetModifier:
				has_mod = true
		if not has_mod:
			var m := BoneOffsetModifier.new()
			m.source = self
			m.prefix = str(get_path_to(sk)) + ":"
			sk.add_child(m)

## Bone names this model can pose: ["<path>:<bone>", ...] (IK helper bones skipped).
func bone_names() -> PackedStringArray:
	var out := PackedStringArray()
	for sk in find_children("*", "Skeleton3D", true, false):
		var pre := str(get_path_to(sk)) + ":"
		for i in (sk as Skeleton3D).get_bone_count():
			var n := (sk as Skeleton3D).get_bone_name(i)
			if n.begins_with("ctrl_") or n == "camera" or n == "root":
				continue
			out.append(pre + n)
	return out

## Editor: show `action` frozen at time t (clip time). Pass a profile to preview unsaved edits.
func editor_pose(action: StringName, t: float, p: WeaponAnimProfile, fp: bool, base_alias: String = "") -> void:
	editor_mode = true
	apply_profile(p, fp, base_alias)
	_apply_rest(String(action))
	var key := action
	if base_alias != "" and action == StringName(base_alias):
		key = &"idle"
	if anim_player:
		if _has_clip(key):
			anim_player.play(_clip(key), 0.0, 1.0)
			anim_player.seek(t, true)
			anim_player.pause()
		else:
			anim_player.stop()
	_offset = WeaponAnimProfile.sample(_keys.get(String(key), []), t)
	_bones = WeaponAnimProfile.sample_bones(_keys.get(String(key), []), t)
	_apply_offset()

## Editor: length of an action in clip/key time.
func editor_length(action: StringName) -> float:
	return _natural_length(action)

func set_item_visible(v: bool) -> void:
	if throwable_item:
		throwable_item.visible = v
