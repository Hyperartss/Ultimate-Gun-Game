## A combatant (res://scenes/player/player.tscn): local human, remote human, or bot.
## Humans simulate their own movement + hit detection and report hits to the host; the host
## owns health, kills, levels, respawns, projectiles, physics props and bots.
##
## Visuals:
##  * CharacterModel (built under ModelRoot from the chosen catalog character)
##  * WeaponData.world_model on the character's right-hand socket
##  * WeaponData.view_model in a separate overlay viewport (own FOV, never clips into walls)
extends CharacterBody3D

const WALK_SPEED := 5.5
const SPRINT_SPEED := 8.2
const CROUCH_SPEED := 2.8
const ADS_SPEED := 3.3
const JUMP_VELOCITY := 5.4
const GRAVITY := 16.0
const MAX_HEALTH := 100.0
const EYE_HEIGHT := 1.6
const CROUCH_EYE := 1.05
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.25
const MELEE_RANGE := 2.3
const BASH_DAMAGE := 100.0
const VIEWMODEL_FOV := 58.7
const GRENADE_MAX := 2
const GRENADE_REGEN := 4.0
const HIT_MASK := 1 | 2 | 4

@onready var col_shape: CollisionShape3D = $CollisionShape3D
@onready var model_root: Node3D = $ModelRoot
@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var name_tag: Label3D = $NameTag
@onready var nav: NavigationAgent3D = $NavigationAgent3D

var world: Node = null
var peer_id := 1
var is_bot := false
var display_name := "Player"
var character := ""

var health := MAX_HEALTH
var alive := true
var level := 0
var kills := 0
var deaths := 0
var last_hurt := -100.0

var model: CharacterModel
var tp_weapon: Node3D
var viewmodel: WeaponModel
var viewmodel_pivot: Node3D
var vm_camera: Camera3D
var capsule: CapsuleShape3D

# weapon state
var ammo := 0
var reload_t := 0.0
var reload_phase := &""      # shell reload: start | step | end
var fire_cd := 0.0
var melee_cd := 0.0
var melee_anim := 0.0
var ads := false
var ads_blend := 0.0
var recoil := 0.0
var bob_t := 0.0
# view-model walk/idle state with hysteresis (see _update_view)
var vm_moving := false
var vm_move_t := 0.0
var crouching := false
var sprinting := false
var grenades := GRENADE_MAX
var grenade_regen_t := 0.0
var battery := 100.0
var grav_holding := false
var swing_alt := false
var lunge_t := 0.0
var lunge_target: Node = null
var shake := 0.0
var _sway := Vector2.ZERO
var _was_ads := false

# networking
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_pitch := 0.0
var net_crouch := false
var net_sprint := false
var has_net := false
var send_t := 0.0
var _last_pos := Vector3.ZERO
var _vis_vel := Vector3.ZERO

# bot
var bot_skill := 1
var bot_target: Node = null
var bot_think_t := 0.0
var bot_react_t := 0.0
var bot_goal := Vector3.ZERO
var bot_goal_t := 0.0
var bot_strafe := 1.0
var bot_strafe_t := 0.0
var bot_stuck_t := 0.0
var bot_aim_t := 0.0
var bot_burst_left := 5
var bot_pause_t := 0.0

## How far a bot's aim wanders off the target (metres at 10 m, scaled with range) per skill.
const BOT_AIM_SLOP := [1.3, 0.65, 0.3]
## Shots per burst, then the pause after it, per skill: they stop shooting instead of tracking
## like a laser.
const BOT_BURST := [[3, 0.55], [5, 0.35], [8, 0.2]]

func is_entity() -> bool:
	return true

func setup(data: Dictionary) -> void:
	name = String(data["name"])
	peer_id = int(data["peer"])
	is_bot = bool(data["bot"])
	display_name = String(data["dname"])
	character = String(data.get("char", ""))
	level = int(data.get("level", 0))
	kills = int(data.get("kills", 0))
	deaths = int(data.get("deaths", 0))
	alive = bool(data.get("alive", true))
	health = float(data.get("health", MAX_HEALTH))
	bot_skill = int(data.get("skill", 1))
	position = data["pos"]
	net_pos = data["pos"]
	rotation.y = float(data.get("yaw", 0.0))
	net_yaw = rotation.y

func to_data() -> Dictionary:
	return {"name": String(name), "peer": peer_id, "bot": is_bot, "dname": display_name, "char": character,
		"level": level, "kills": kills, "deaths": deaths, "alive": alive, "health": health,
		"skill": bot_skill, "pos": global_position, "yaw": rotation.y}

func is_local_human() -> bool:
	return not is_bot and peer_id == multiplayer.get_unique_id()

func is_sim() -> bool:
	return is_local_human() or (is_bot and multiplayer.is_server())

func weapon() -> WeaponData:
	return Weapons.get_weapon(level)

func _ready() -> void:
	set_multiplayer_authority(1 if is_bot else peer_id)
	collision_layer = 2 if alive else 0
	collision_mask = 1 | 4
	capsule = (col_shape.shape as CapsuleShape3D).duplicate()
	col_shape.shape = capsule
	_last_pos = global_position

	model = CharacterModel.new()
	model.name = "Character"
	model_root.add_child(model)
	if not model.setup(Game.resolve_character(character)):
		model.setup(Game.random_character())

	if is_local_human():
		camera.current = true
		camera.fov = Game.fov
		_hide_from_own_camera(model_root)
		name_tag.visible = false
		_build_viewmodel_overlay()
	else:
		camera.queue_free()
		camera = null
		name_tag.text = display_name
	if not (is_bot and multiplayer.is_server()):
		nav.queue_free()
		nav = null
	_refresh_weapon()
	if not alive:
		_set_visible_alive(false)

## Own body/weapon render on layer 2, which the local camera doesn't draw.
func _hide_from_own_camera(n: Node) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = 2
	for c in n.get_children():
		_hide_from_own_camera(c)

## First-person weapon in its own transparent viewport on top of the world.
func _build_viewmodel_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ViewmodelLayer"
	layer.layer = 1
	add_child(layer)
	var container := SubViewportContainer.new()
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(container)
	var sv := SubViewport.new()
	sv.transparent_bg = true
	sv.own_world_3d = true
	sv.msaa_3d = Viewport.MSAA_2X
	container.add_child(sv)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.75, 0.8)
	env.ambient_light_energy = 0.9
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -30, 0)
	sun.light_energy = 0.9
	sv.add_child(sun)
	vm_camera = Camera3D.new()
	vm_camera.fov = VIEWMODEL_FOV
	vm_camera.near = 0.01
	vm_camera.far = 20.0
	sv.add_child(vm_camera)
	vm_camera.current = true
	viewmodel_pivot = Node3D.new()
	viewmodel_pivot.name = "ViewmodelPivot"
	vm_camera.add_child(viewmodel_pivot)

func _refresh_weapon() -> void:
	var w := weapon()
	ammo = w.magazine
	reload_t = 0.0
	reload_phase = &""
	fire_cd = 0.25
	grav_holding = false
	battery = 100.0
	if tp_weapon:
		tp_weapon.queue_free()
		tp_weapon = null
	if w.world_model and model:
		tp_weapon = w.world_model.instantiate()
		model.get_weapon_socket().add_child(tp_weapon)
		model.refresh_weapon_socket()
		if is_local_human():
			_hide_from_own_camera(tp_weapon)
	var prof := WeaponAnimProfile.for_weapon(w)
	if tp_weapon is WeaponModel:
		(tp_weapon as WeaponModel).apply_profile(prof, false, hold_slot(w))
	if model:
		model.set_bone_source(tp_weapon if tp_weapon is WeaponModel else null)
		model.set_weapon_clips(prof.tp_clips, prof.tp_speed)
		model.set_hold(StringName(w.hold_pose))
	if viewmodel_pivot:
		if viewmodel:
			viewmodel.queue_free()
			viewmodel = null
		if w.view_model:
			viewmodel = w.view_model.instantiate() as WeaponModel
			viewmodel_pivot.add_child(viewmodel)
			viewmodel.apply_profile(prof, true)

## Third-person hold slot used by a weapon (its keys play while the weapon is held).
static func hold_slot(w: WeaponData) -> String:
	match w.hold_pose:
		"melee":
			return "hold_melee"
		"throwable":
			return "hold_throwable"
	return "aim"

## Third-person one-shot: character clip + the held weapon's keyframes.
func _tp_action(action: StringName, duration: float = 0.0) -> void:
	if model:
		model.play_action(action, duration)
	if tp_weapon is WeaponModel:
		(tp_weapon as WeaponModel).play_action(action, duration)

func set_stats(new_level: int, k: int, d: int) -> void:
	kills = k
	deaths = d
	if new_level != level:
		level = new_level
		_refresh_weapon()

func add_shake(amount: float) -> void:
	shake = minf(1.0, shake + amount)

# ---------------------------------------------------------------- per frame

func _physics_process(delta: float) -> void:
	_tick_weapon(delta)
	if is_sim():
		if is_bot:
			_bot_physics(delta)
		else:
			_human_physics(delta)
		_apply_crouch(delta)
		send_t -= delta
		if send_t <= 0.0 and world.has_peers():
			send_t = 1.0 / 30.0
			_net_send(&"net_state", [global_position, rotation.y, head.rotation.x, crouching, sprinting])

func _process(delta: float) -> void:
	if not is_sim() and has_net:
		if global_position.distance_to(net_pos) > 6.0:
			global_position = net_pos
		var k := minf(1.0, delta * 15.0)
		global_position = global_position.lerp(net_pos, k)
		rotation.y = lerp_angle(rotation.y, net_yaw, k)
		head.rotation.x = lerpf(head.rotation.x, net_pitch, k)
		crouching = net_crouch
		sprinting = net_sprint
		_apply_crouch(delta)
	if is_local_human():
		_update_view(delta)
	_update_model(delta)

func _update_model(delta: float) -> void:
	if delta > 0.0:
		var v := (global_position - _last_pos) / delta
		_vis_vel = _vis_vel.lerp(v, minf(1.0, delta * 12.0))
	_last_pos = global_position
	if model == null:
		return
	var vel := velocity if is_sim() else _vis_vel
	var grounded := is_on_floor() if is_sim() else absf(_vis_vel.y) < 1.5
	var local_vel := global_transform.basis.inverse() * vel
	model.update_locomotion(local_vel, grounded, crouching, sprinting)
	model.set_aim_pitch(head.rotation.x)
	model.set_aim_world_dir(-head.global_transform.basis.z)

func _tick_weapon(delta: float) -> void:
	fire_cd -= delta
	melee_cd -= delta
	melee_anim -= delta
	recoil = move_toward(recoil, 0.0, delta * 12.0)
	shake = move_toward(shake, 0.0, delta * 1.5)
	var w := weapon()
	if w.behavior == "grenade" and grenades < GRENADE_MAX:
		grenade_regen_t -= delta
		if grenade_regen_t <= 0.0:
			grenades += 1
			grenade_regen_t = GRENADE_REGEN
	if reload_t > 0.0:
		reload_t -= delta
		if reload_t <= 0.0:
			_reload_phase_done()

func _apply_crouch(delta: float) -> void:
	head.position.y = lerpf(head.position.y, CROUCH_EYE if crouching else EYE_HEIGHT, minf(1.0, delta * 12.0))
	var h := CROUCH_HEIGHT if crouching else STAND_HEIGHT
	if absf(capsule.height - h) > 0.01:
		capsule.height = h
		col_shape.position.y = h * 0.5

func _move(dir: Vector3, speed: float, jump: bool, delta: float) -> void:
	if lunge_t > 0.0:
		_lunge_step(delta)
		return
	if is_on_floor():
		if jump:
			velocity.y = JUMP_VELOCITY
	else:
		velocity.y -= GRAVITY * delta
	var accel := 11.0 if is_on_floor() else 2.5
	var target := dir * speed
	velocity.x = lerpf(velocity.x, target.x, minf(1.0, accel * delta))
	velocity.z = lerpf(velocity.z, target.z, minf(1.0, accel * delta))
	move_and_slide()

# ---------------------------------------------------------------- local human

func _unhandled_input(event: InputEvent) -> void:
	if not is_local_human() or not alive:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s: float = Game.mouse_sens * (camera.fov / Game.fov)
		rotate_y(-event.relative.x * s)
		head.rotate_x(-event.relative.y * s)
		head.rotation.x = clampf(head.rotation.x, -1.5, 1.5)
		_sway += event.relative * 0.0004

func _human_physics(delta: float) -> void:
	var blocked: bool = world.input_blocked() or not alive
	var inp := Vector2.ZERO
	if not blocked:
		inp = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var w := weapon()
	crouching = not blocked and Input.is_action_pressed("crouch")
	var want_ads := not blocked and Input.is_action_pressed("aim") and w.can_aim and w.behavior == "gun" and reload_t <= 0.0
	ads = want_ads
	sprinting = not blocked and Input.is_action_pressed("sprint") and inp.y < -0.2 and not ads and not crouching
	var speed := WALK_SPEED
	if crouching:
		speed = CROUCH_SPEED
	elif ads:
		speed = ADS_SPEED
	elif sprinting:
		speed = SPRINT_SPEED
	var dir := global_transform.basis * Vector3(inp.x, 0, inp.y)
	dir.y = 0
	_move(dir, speed, not blocked and Input.is_action_just_pressed("jump"), delta)
	if blocked:
		return
	if ads != _was_ads and viewmodel:
		viewmodel.play_action(&"ads_in" if ads else &"ads_out")
	_was_ads = ads
	if Input.is_action_just_pressed("melee"):
		try_melee()
	elif w.behavior == "gravity":
		if Input.is_action_just_pressed("fire"):
			gravity_primary()
		if Input.is_action_just_pressed("aim"):
			gravity_secondary()
	elif (Input.is_action_pressed("fire") if w.automatic else Input.is_action_just_pressed("fire")):
		sprinting = false
		try_fire()
	if Input.is_action_just_pressed("reload"):
		start_reload()

## Procedural sway / bob / recoil on the pivot; the view model plays its own animations underneath.
func _update_view(delta: float) -> void:
	var w := weapon()
	ads_blend = move_toward(ads_blend, 1.0 if ads else 0.0, delta * 6.0)
	camera.fov = lerpf(Game.fov, w.zoom_fov, ads_blend)
	var t := Time.get_ticks_msec() * 0.001
	camera.h_offset = (sin(t * 37.0) * 0.5) * shake * 0.08
	camera.v_offset = (cos(t * 41.0) * 0.5) * shake * 0.08
	if viewmodel == null:
		return
	var hspeed := Vector2(velocity.x, velocity.z).length()
	# Hysteresis: with a single speed threshold the base state flaps between walk and idle every
	# few frames while you creep or push against something, and each flap crossfades the hand
	# clips, which reads as the fingers twitching.
	vm_move_t -= delta
	var want_move := vm_moving
	if is_on_floor():
		if vm_moving and hspeed < 0.45:
			want_move = false
		elif not vm_moving and hspeed > 0.95:
			want_move = true
	if want_move != vm_moving and vm_move_t <= 0.0:
		vm_moving = want_move
		vm_move_t = 0.15
	var moving := vm_moving and is_on_floor()
	if moving:
		bob_t += delta * hspeed * 1.4
	var base := &"idle"
	if ads:
		base = &"ads_walk" if moving else &"ads_idle"
	elif sprinting and moving:
		base = &"sprint"
	elif crouching:
		base = &"crouch_walk" if moving else &"crouch_idle"
	elif moving:
		base = &"walk"
	viewmodel.set_base(base)
	_sway = _sway.lerp(Vector2.ZERO, minf(1.0, delta * 8.0))
	var bob := Vector3.ZERO
	if viewmodel.procedural_bob or not viewmodel.has_action(&"walk"):
		bob = Vector3(sin(bob_t) * 0.01, absf(cos(bob_t)) * 0.01, 0) * (1.0 - ads_blend * 0.8) * (1.0 if moving else 0.0)
	var pos := bob + Vector3(-_sway.x, _sway.y, 0) * (1.0 - ads_blend * 0.7)
	pos.z += recoil * 0.004
	var rot := Vector3(recoil * 0.006, -_sway.x * 2.0, 0)
	if melee_anim > 0.0 and not viewmodel.has_action(&"melee"):
		var m := melee_anim / 0.3
		pos += Vector3(-0.05, 0.0, -0.15 * m)
	viewmodel_pivot.position = viewmodel_pivot.position.lerp(pos, minf(1.0, delta * 18.0))
	viewmodel_pivot.rotation = viewmodel_pivot.rotation.lerp(rot, minf(1.0, delta * 14.0))
	viewmodel_pivot.visible = alive

# ---------------------------------------------------------------- firearms

func try_fire(extra_spread: float = 0.0) -> void:
	var w := weapon()
	if not alive or fire_cd > 0.0 or melee_anim > 0.0 or lunge_t > 0.0:
		return
	match w.behavior:
		"melee":
			melee_attack()
			return
		"grenade":
			throw_grenade()
			return
		"gravity":
			gravity_primary()
			return
	if reload_t > 0.0:
		if w.shell_reload and ammo > 0:
			_cancel_reload()
		else:
			return
	if ammo <= 0:
		start_reload()
		return
	if w.behavior == "needler":
		fire_needle(extra_spread)
	else:
		fire_hitscan(extra_spread)

func start_reload() -> void:
	var w := weapon()
	if not w.uses_ammo() or reload_t > 0.0 or ammo >= w.magazine or not alive:
		return
	if w.shell_reload:
		_begin_reload_phase(&"reload_start")
	else:
		var dur := w.reload_time if w.reload_time > 0.0 else _anim_len(&"reload", 2.0)
		reload_t = dur
		reload_phase = &"reload"
		play_reload_fx(is_local_human(), &"reload", dur)
		if world.has_peers():
			_net_send(&"net_reload", [&"reload", dur])

func _anim_len(action: StringName, fallback: float) -> float:
	if viewmodel and viewmodel.has_action(action):
		return viewmodel.action_length(action)
	if tp_weapon is WeaponModel and (tp_weapon as WeaponModel).has_action(action):
		return (tp_weapon as WeaponModel).action_length(action)
	var w := weapon()
	if w.view_model:
		var tmp := w.view_model.instantiate() as WeaponModel
		var l := fallback
		if tmp:
			var prof := WeaponAnimProfile.for_weapon(w)
			var a := String(action)
			var ap := tmp.find_child("AnimationPlayer", true, false) as AnimationPlayer
			var clip := String(prof.fp_clips.get(a, ""))
			if clip == "":
				clip = String(tmp.anim_map.get(a, ""))
			var nat := 0.0
			if clip != "-" and ap and clip != "" and ap.has_animation(clip):
				nat = ap.get_animation(clip).length
			nat = maxf(nat, WeaponAnimProfile.keys_length(prof.keys_of(true, a)))
			if nat > 0.0:
				l = nat / prof.speed_of(true, a)
		tmp.free()
		return l
	return fallback

func _begin_reload_phase(phase: StringName) -> void:
	reload_phase = phase
	var fallback := {&"reload_start": 0.35, &"reload_step": 0.6, &"reload_end": 0.9}
	reload_t = _anim_len(phase, fallback.get(phase, 0.6))
	play_reload_fx(is_local_human(), phase, reload_t)
	if world.has_peers():
		_net_send(&"net_reload", [phase, reload_t])

func _reload_phase_done() -> void:
	var w := weapon()
	match reload_phase:
		&"reload":
			ammo = w.magazine
			reload_phase = &""
		&"reload_start":
			_begin_reload_phase(&"reload_step")
		&"reload_step":
			ammo = mini(ammo + 1, w.magazine)
			if ammo < w.magazine:
				_begin_reload_phase(&"reload_step")
			else:
				_begin_reload_phase(&"reload_end")
		&"reload_end":
			reload_phase = &""
		_:
			reload_phase = &""

func _cancel_reload() -> void:
	reload_t = 0.0
	reload_phase = &""
	if viewmodel:
		viewmodel.cancel_action()

func _ray(from: Vector3, to: Vector3, exclude: Array[RID], mask: int = HIT_MASK) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask, exclude)
	return get_world_3d().direct_space_state.intersect_ray(q)

func _spread_dir(b: Basis, deg: float) -> Vector3:
	var r := tan(deg_to_rad(deg) * sqrt(randf()))
	var a := randf() * TAU
	return (-b.z + b.x * (r * cos(a)) + b.y * (r * sin(a))).normalized()

func _current_spread(extra: float) -> float:
	var w := weapon()
	var spread := w.spread
	if ads:
		spread *= w.ads_spread_mult
	if crouching:
		spread *= 0.7
	spread *= 1.0 + Vector2(velocity.x, velocity.z).length() / 10.0
	if not is_on_floor():
		spread *= 1.6
	return spread + extra

func fire_hitscan(extra_spread: float = 0.0) -> void:
	var w := weapon()
	fire_cd = 1.0 / w.fire_rate
	ammo -= 1
	var origin := head.global_position
	var b := head.global_transform.basis
	var spread := _current_spread(extra_spread)
	var ends := PackedVector3Array()
	var hits := {}
	var heads := {}
	var prop_hits := {}
	for i in w.pellets:
		var dir := _spread_dir(b, spread)
		var to := origin + dir * w.max_range
		var exclude: Array[RID] = [get_rid()]
		var end := to
		var res := _ray(origin, to, exclude)
		if not res.is_empty():
			end = res["position"]
			var c: Object = res["collider"]
			if c.has_method("is_entity"):
				var dmg := w.damage
				var head_line: float = 0.85 if c.crouching else 1.42
				if end.y - c.global_position.y > head_line:
					dmg *= w.headshot_mult
					heads[c.name] = true
				hits[c.name] = float(hits.get(c.name, 0.0)) + dmg
			elif world.props.index_of(c) >= 0:
				var pi: int = world.props.index_of(c)
				prop_hits[pi] = float(prop_hits.get(pi, 0.0)) + w.damage
		ends.append(end)
	recoil += w.recoil
	if is_local_human():
		head.rotate_x(deg_to_rad(w.recoil * 0.35))
		rotate_y(deg_to_rad(randf_range(-0.25, 0.25) * w.recoil))
		if not hits.is_empty():
			world.hud.hitmarker()
	play_fire_fx(ends, is_local_human())
	if world.has_peers():
		_net_send(&"net_fire", [ends])
	for tname in hits:
		world.request_damage(String(tname), hits[tname], String(name), false, heads.has(tname))
	for pi in prop_hits:
		world.request_prop_hit(pi, prop_hits[pi], -b.z, String(name))

## Needler: needles home in on whoever is under the reticle (Halo lock-on).
func fire_needle(extra_spread: float = 0.0) -> void:
	var w := weapon()
	fire_cd = 1.0 / w.fire_rate
	ammo -= 1
	var b := head.global_transform.basis
	var dir := _spread_dir(b, _current_spread(extra_spread))
	var target := _lock_target(40.0, 10.0)
	var muzzle := _muzzle_world()
	recoil += w.recoil
	if is_local_human():
		head.rotate_x(deg_to_rad(w.recoil * 0.3))
	play_fire_fx(PackedVector3Array(), is_local_human())
	if world.has_peers():
		_net_send(&"net_fire", [PackedVector3Array()])
	world.request_projectile("needle", String(name), muzzle, dir, String(target.name) if target else "")

func _lock_target(max_dist: float, cone_deg: float) -> Node:
	var best: Node = null
	var best_a := deg_to_rad(cone_deg)
	var fwd := -head.global_transform.basis.z
	for e in world.get_entities():
		if e == self or not e.alive:
			continue
		var to: Vector3 = (e.global_position + Vector3(0, 1.1, 0)) - head.global_position
		if to.length() > max_dist:
			continue
		var a := fwd.angle_to(to)
		if a < best_a and world.has_los(head.global_position, e.global_position + Vector3(0, 1.1, 0)):
			best_a = a
			best = e
	return best

## World-space point in front of the eyes matching the view model's muzzle.
func _muzzle_world() -> Vector3:
	if is_local_human() and viewmodel and vm_camera:
		var local := vm_camera.global_transform.affine_inverse() * viewmodel.get_muzzle_position()
		return head.global_transform * Vector3(local.x, local.y, minf(local.z, -0.4))
	if tp_weapon is WeaponModel:
		return (tp_weapon as WeaponModel).get_muzzle_position()
	return head.global_position - head.global_transform.basis.z * 0.5

# ---------------------------------------------------------------- grenades

func throw_grenade() -> void:
	var w := weapon()
	if grenades <= 0:
		return
	grenades -= 1
	if grenade_regen_t <= 0.0:
		grenade_regen_t = GRENADE_REGEN
	fire_cd = 1.0 / w.fire_rate
	var b := head.global_transform.basis
	var dir := (-b.z + b.y * 0.15).normalized()
	var origin := head.global_position + b.x * 0.25 - b.z * 0.3
	play_fire_fx(PackedVector3Array(), is_local_human())
	if world.has_peers():
		_net_send(&"net_fire", [PackedVector3Array()])
	world.request_projectile("plasma" if w.sticky else "frag", String(name), origin, dir, "")

# ---------------------------------------------------------------- gravity gun

## Primary: launch the held prop, or punt whatever is in front (props fly, players get shoved).
func gravity_primary() -> void:
	var w := weapon()
	if fire_cd > 0.0 or not alive:
		return
	fire_cd = 0.5
	var b := head.global_transform.basis
	var fwd := -b.z
	play_fire_fx(PackedVector3Array(), is_local_human())
	if world.has_peers():
		_net_send(&"net_fire", [PackedVector3Array()])
	if grav_holding:
		world.request_gravity("launch", String(name), -1, fwd)
		return
	var exclude: Array[RID] = [get_rid()]
	var res := _ray(head.global_position, head.global_position + fwd * w.punt_range, exclude, HIT_MASK)
	if res.is_empty():
		return
	var c: Object = res["collider"]
	var pi: int = world.props.index_of(c)
	if pi >= 0:
		world.request_gravity("punt", String(name), pi, fwd)
	elif c.has_method("is_entity"):
		world.request_knockback(String(c.name), fwd * 9.0 + Vector3.UP * 3.0, String(name))

## Secondary: pull / pick up a prop, or drop the one you're holding.
func gravity_secondary() -> void:
	var w := weapon()
	if not alive:
		return
	if grav_holding:
		world.request_gravity("drop", String(name), -1, Vector3.ZERO)
		return
	var pi := _find_prop(w.pull_range, 14.0)
	if pi >= 0:
		world.request_gravity("grab", String(name), pi, Vector3.ZERO)

func _find_prop(max_dist: float, cone_deg: float) -> int:
	var best := -1
	var best_score := 1e9
	var fwd := -head.global_transform.basis.z
	for p in world.props.props:
		var to: Vector3 = p.global_position - head.global_position
		var d := to.length()
		if d > max_dist or d < 0.1:
			continue
		var a := fwd.angle_to(to)
		if a > deg_to_rad(cone_deg):
			continue
		var exclude: Array[RID] = [get_rid(), p.get_rid()]
		if not _ray(head.global_position, p.global_position, exclude, 1).is_empty():
			continue
		var score := a * 10.0 + d
		if score < best_score:
			best_score = score
			best = p.get_meta("index")
	return best

func on_gravity_fx(action: String) -> void:
	match action:
		"grab":
			grav_holding = true
			Sfx.play(world, "laser", head.global_position, 0.5, is_local_human(), -6.0)
		"drop":
			grav_holding = false
		"launch", "punt":
			grav_holding = false
			Sfx.play(world, "heavy", head.global_position, 1.6, is_local_human(), 0.0)
			if is_local_human():
				add_shake(0.25)

# ---------------------------------------------------------------- melee

## Weapon attack for crowbar / energy sword. The sword lunges at a target in range (Halo).
func melee_attack() -> void:
	var w := weapon()
	fire_cd = 1.0 / w.fire_rate
	if w.lunge_range > 0.0 and battery >= w.battery_per_lunge:
		var t := _lock_target(w.lunge_range, 14.0)
		if t and t.global_position.distance_to(global_position) > w.melee_range * 0.8:
			battery -= w.battery_per_lunge
			lunge_t = 0.3
			lunge_target = t
			play_melee_fx(is_local_human(), true)
			if world.has_peers():
				_net_send(&"net_melee", [true])
			return
	play_melee_fx(is_local_human(), true)
	if world.has_peers():
		_net_send(&"net_melee", [true])
	_melee_hit(w.melee_range, w.damage, true)

func _lunge_step(delta: float) -> void:
	lunge_t -= delta
	var w := weapon()
	if lunge_target == null or not is_instance_valid(lunge_target) or not lunge_target.alive:
		lunge_t = 0.0
		return
	var to: Vector3 = lunge_target.global_position - global_position
	to.y = 0
	var d := to.length()
	if d < 1.4 or lunge_t <= 0.0:
		lunge_t = 0.0
		velocity = to.normalized() * 2.0
		_melee_hit(w.melee_range + 0.6, w.damage, true)
		lunge_target = null
		return
	velocity = to.normalized() * clampf(d / maxf(lunge_t, 0.05), 10.0, 28.0)
	velocity.y = 0.0
	rotation.y = atan2(-to.x, -to.z)
	move_and_slide()

## V / F: quick melee with whatever you hold (one-hit, humiliates with non-melee weapons).
func try_melee() -> void:
	if not alive or melee_cd > 0.0 or lunge_t > 0.0:
		return
	var w := weapon()
	if w.is_melee():
		melee_attack()
		return
	melee_cd = 0.9
	melee_anim = 0.3
	if reload_t > 0.0:
		_cancel_reload()
	play_melee_fx(is_local_human(), false)
	if world.has_peers():
		_net_send(&"net_melee", [false])
	_melee_hit(MELEE_RANGE, BASH_DAMAGE, true)

func _melee_hit(reach: float, dmg: float, melee: bool) -> void:
	var origin := head.global_position
	var fwd := -head.global_transform.basis.z
	var best: Node = null
	var best_d := 999.0
	for e in world.get_entities():
		if e == self or not e.alive:
			continue
		var to: Vector3 = (e.global_position + Vector3(0, 1.0, 0)) - origin
		var d := to.length()
		if d < reach and fwd.angle_to(to) < deg_to_rad(55):
			var exclude: Array[RID] = []
			if _ray(origin, origin + to, exclude, 1).is_empty() and d < best_d:
				best = e
				best_d = d
	if best:
		if is_local_human():
			world.hud.hitmarker()
		Sfx.play(world, "hit", best.global_position, 0.7, false, 0.0)
		world.request_damage(String(best.name), dmg, String(name), melee, false)
		return
	var exclude2: Array[RID] = [get_rid()]
	var res := _ray(origin, origin + fwd * reach, exclude2, HIT_MASK)
	if not res.is_empty():
		var pi: int = world.props.index_of(res["collider"])
		if pi >= 0:
			world.request_prop_hit(pi, dmg * 0.5, fwd, String(name))
		world.fx_impact(res["position"])

# ---------------------------------------------------------------- effects

func play_fire_fx(ends: PackedVector3Array, first_person: bool) -> void:
	if world == null:
		return
	var w := weapon()
	var mp := _muzzle_world()
	if w.show_tracer:
		for e in ends:
			world.fx_tracer(mp, e, w.tracer_color, w.thick_tracer)
			if mp.distance_to(e) < w.max_range - 0.5:
				world.fx_impact(e)
	if w.behavior == "gun" or w.behavior == "needler":
		if first_person and viewmodel:
			world.fx_flash(viewmodel.get_muzzle_position(), w.tracer_color, viewmodel_pivot)
		else:
			world.fx_flash(mp, w.tracer_color)
	if first_person and viewmodel:
		if w.behavior == "grenade":
			viewmodel.play_action(&"throw")
			viewmodel.set_item_visible(false)
			get_tree().create_timer(0.6).timeout.connect(func() -> void:
				if is_instance_valid(viewmodel):
					viewmodel.set_item_visible(true))
		elif not (ads and viewmodel.play_action(&"ads_fire")):
			viewmodel.play_action(&"fire")
	_tp_action(StringName(w.tp_attack_action))
	var vol := -2.0 if first_person else 0.0
	if w.fire_sound:
		Sfx.play_stream(world, w.fire_sound, mp, w.sound_pitch, first_person, vol)
	else:
		Sfx.play(world, w.fallback_sound, mp, w.sound_pitch, first_person, vol)

func play_reload_fx(first_person: bool, phase: StringName, duration: float) -> void:
	var w := weapon()
	if first_person and viewmodel:
		viewmodel.play_action(phase, duration)
	if phase == &"reload" or phase == &"reload_start":
		_tp_action(&"reload", duration if phase == &"reload" else 0.0)
	if w.reload_sound:
		Sfx.play_stream(world, w.reload_sound, head.global_position, 1.0, first_person, -4.0)
	elif first_person:
		Sfx.play(world, "reload", head.global_position, 1.0, true, -6.0)

func play_melee_fx(first_person: bool, weapon_attack: bool) -> void:
	melee_anim = 0.3
	var w := weapon()
	if first_person and viewmodel:
		if weapon_attack and w.is_melee():
			swing_alt = not swing_alt
			if lunge_t > 0.0 and viewmodel.has_action(&"lunge"):
				viewmodel.play_action(&"lunge")
			else:
				viewmodel.play_action(&"swing_alt" if swing_alt else &"swing")
		else:
			viewmodel.play_action(&"melee")
	_tp_action(StringName(w.tp_attack_action) if (weapon_attack and w.is_melee()) else &"punch")
	Sfx.play(world, "swing", head.global_position, 0.8 if w.is_melee() else 1.3, first_person)

# ---------------------------------------------------------------- networking

## Clients send to the host; the host relays to every peer that has finished joining.
func _net_send(method: StringName, args: Array) -> void:
	if multiplayer.is_server():
		for id in world.joined_peers:
			if id != peer_id or is_bot:
				callv("rpc_id", [id, method] + args)
	else:
		callv("rpc_id", [1, method] + args)

## Accepts packets only from this player's owner (or the host), relaying owner packets on.
func _net_accept(method: StringName, args: Array) -> bool:
	var sender := multiplayer.get_remote_sender_id()
	if sender != get_multiplayer_authority() and sender != 1:
		return false
	if multiplayer.is_server() and sender != 1:
		for id in world.joined_peers:
			if id != sender:
				callv("rpc_id", [id, method] + args)
	return true

@rpc("any_peer", "call_remote", "unreliable_ordered")
func net_state(p: Vector3, yaw: float, pitch: float, crouch: bool, sprint: bool) -> void:
	if not _net_accept(&"net_state", [p, yaw, pitch, crouch, sprint]):
		return
	net_pos = p
	net_yaw = yaw
	net_pitch = pitch
	net_crouch = crouch
	net_sprint = sprint
	has_net = true

@rpc("any_peer", "call_remote", "unreliable")
func net_fire(ends: PackedVector3Array) -> void:
	if _net_accept(&"net_fire", [ends]):
		play_fire_fx(ends, false)

@rpc("any_peer", "call_remote", "unreliable")
func net_melee(weapon_attack: bool) -> void:
	if _net_accept(&"net_melee", [weapon_attack]):
		play_melee_fx(false, weapon_attack)

@rpc("any_peer", "call_remote", "unreliable")
func net_reload(phase: StringName, duration: float) -> void:
	if _net_accept(&"net_reload", [phase, duration]):
		play_reload_fx(false, phase, duration)

# ---------------------------------------------------------------- life cycle

func die() -> void:
	if not alive:
		return
	alive = false
	collision_layer = 0
	ads = false
	lunge_t = 0.0
	grav_holding = false
	bot_target = null
	name_tag.visible = false
	if viewmodel_pivot:
		viewmodel_pivot.visible = false
	if tp_weapon:
		tp_weapon.visible = false
	if model == null or not model.die():
		model_root.visible = false

func respawn_at(pos: Vector3) -> void:
	alive = true
	health = MAX_HEALTH
	collision_layer = 2
	global_position = pos
	net_pos = pos
	_last_pos = pos
	velocity = Vector3.ZERO
	ammo = weapon().magazine
	reload_t = 0.0
	reload_phase = &""
	fire_cd = 0.3
	grenades = GRENADE_MAX
	battery = 100.0
	grav_holding = false
	bot_target = null
	bot_goal_t = 0.0
	var to := Vector3(0, pos.y, 0) - pos
	if to.length() > 1.0:
		rotation.y = atan2(-to.x, -to.z)
		net_yaw = rotation.y
	head.rotation.x = 0.0
	if model:
		model.revive()
	_set_visible_alive(true)
	if viewmodel:
		viewmodel.play_action(&"draw")

func _set_visible_alive(v: bool) -> void:
	model_root.visible = v
	if tp_weapon:
		tp_weapon.visible = v
	name_tag.visible = v and not is_local_human()
	if viewmodel_pivot:
		viewmodel_pivot.visible = v

# ---------------------------------------------------------------- bot AI (host)

func _nav_dir(target: Vector3) -> Vector3:
	if nav and NavigationServer3D.map_get_iteration_id(nav.get_navigation_map()) > 0:
		if nav.target_position.distance_to(target) > 1.0:
			nav.target_position = target
		var d := nav.get_next_path_position() - global_position
		d.y = 0
		if d.length() > 0.1:
			return d.normalized()
	var d2 := target - global_position
	d2.y = 0
	return d2.normalized() if d2.length() > 0.6 else Vector3.ZERO

func _aim_at(point: Vector3, delta: float, turn: float, extra_pitch: float = 0.0) -> Vector3:
	var to := point - head.global_position
	rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), minf(1.0, delta * turn))
	head.rotation.x = lerpf(head.rotation.x, atan2(to.y, Vector2(to.x, to.z).length()) + extra_pitch, minf(1.0, delta * turn))
	return to

## Launch angle to hit a point with a lobbed projectile (speed v, gravity g). 0.6 rad if out of range.
func _lob_pitch(to: Vector3, v: float) -> float:
	var x := Vector2(to.x, to.z).length()
	var y := to.y
	var g := 14.0
	var disc := v * v * v * v - g * (g * x * x + 2.0 * y * v * v)
	if disc < 0.0 or x < 0.1:
		return 0.6
	return atan((v * v - sqrt(disc)) / (g * x))

func _bot_physics(delta: float) -> void:
	if not alive or world.match_over:
		_move(Vector3.ZERO, 0.0, false, delta)
		return
	var w := weapon()
	bot_pause_t -= delta
	bot_aim_t += delta
	bot_think_t -= delta
	if bot_think_t <= 0.0:
		bot_think_t = 0.2
		var t: Node = world.bot_find_target(self)
		if t != null and t != bot_target:
			bot_target = t
			bot_react_t = [0.65, 0.4, 0.2][bot_skill] + randf() * 0.2
			bot_burst_left = int(BOT_BURST[bot_skill][0])
		elif t == null and bot_target != null:
			if not is_instance_valid(bot_target) or not bot_target.alive or global_position.distance_to(bot_target.global_position) > 35.0:
				bot_target = null
	var move_dir := Vector3.ZERO
	var speed := WALK_SPEED
	var jump := false
	crouching = false
	sprinting = false
	var turn: float = [4.5, 7.0, 12.0][bot_skill]
	if w.behavior == "gravity" and not grav_holding and (bot_target == null or randf() < 0.02):
		move_dir = _bot_seek_prop(delta, turn)
	elif bot_target != null and is_instance_valid(bot_target) and bot_target.alive:
		var aim_h: float = 0.9 if bot_target.crouching else 1.2
		var aim: Vector3 = bot_target.global_position + Vector3(0, aim_h, 0)
		var dist := aim.distance_to(head.global_position)
		# Not an aimbot: the aim point wanders off by a skill-sized amount, and the wander grows
		# with range, so close fights stay lethal while long shots miss like a human's would.
		var slop: float = BOT_AIM_SLOP[bot_skill] * clampf(dist / 10.0, 1.0, 2.2)
		aim += Vector3(sin(bot_aim_t * 2.3) * 0.7, sin(bot_aim_t * 1.7) * 0.35, cos(bot_aim_t * 2.9) * 0.7) * slop
		var to := aim - head.global_position
		var extra := 0.0
		if w.behavior == "grenade":
			extra = _lob_pitch(to, w.projectile_speed) - atan2(to.y, Vector2(to.x, to.z).length())
		_aim_at(aim, delta, turn, extra)
		var pref := w.bot_range
		var flat := Vector3(to.x, 0, to.z).normalized()
		var side := Vector3(-flat.z, 0, flat.x)
		bot_strafe_t -= delta
		if bot_strafe_t <= 0.0:
			bot_strafe_t = randf_range(0.5, 1.6)
			bot_strafe = -1.0 if randf() < 0.5 else 1.0
		var sees: bool = world.has_los(head.global_position, aim)
		if not sees or dist > pref:
			move_dir = _nav_dir(bot_target.global_position) + side * bot_strafe * 0.3
			if w.is_melee() or not sees:
				speed = SPRINT_SPEED
				sprinting = true
		elif dist < pref * 0.4 and not w.is_melee():
			move_dir = -flat * 0.7 + side * bot_strafe
		else:
			move_dir = side * bot_strafe * 0.8
		bot_react_t -= delta
		var fwd := -head.global_transform.basis.z
		var aim_dir := fwd.rotated(head.global_transform.basis.x, -extra) if extra != 0.0 else fwd
		if sees and bot_react_t <= 0.0 and bot_pause_t <= 0.0 and aim_dir.angle_to(to) < deg_to_rad(12):
			match w.behavior:
				"melee":
					if dist < w.melee_range + 0.3 or (w.lunge_range > 0.0 and dist < w.lunge_range):
						try_fire()
				"grenade":
					if dist > 5.0 and dist < 30.0:
						try_fire()
				"gravity":
					if grav_holding and dist < 25.0:
						gravity_primary()
				_:
					if dist < 1.6:
						try_melee()
					else:
						# far shots are sprayed wider, and every burst ends in a pause
						try_fire([5.0, 3.0, 1.6][bot_skill] + maxf(0.0, dist - 12.0) * 0.12)
						bot_burst_left -= 1
						if bot_burst_left <= 0:
							bot_burst_left = int(BOT_BURST[bot_skill][0])
							bot_pause_t = float(BOT_BURST[bot_skill][1])
	else:
		bot_goal_t -= delta
		if bot_goal_t <= 0.0 or global_position.distance_to(bot_goal) < 2.0:
			bot_goal = world.random_patrol_point()
			bot_goal_t = 15.0
		move_dir = _nav_dir(bot_goal)
		if move_dir.length() > 0.1:
			rotation.y = lerp_angle(rotation.y, atan2(-move_dir.x, -move_dir.z), minf(1.0, delta * 5.0))
		head.rotation.x = lerpf(head.rotation.x, 0.0, minf(1.0, delta * 3.0))
		if w.uses_ammo() and ammo < w.magazine:
			start_reload()
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	move_dir = _bot_avoid_props(move_dir)
	if not jump and _bot_should_hop(move_dir):
		jump = true
	if move_dir.length() > 0.3 and Vector2(velocity.x, velocity.z).length() < 0.6 and is_on_floor():
		bot_stuck_t += delta
		if bot_stuck_t > 0.35:
			jump = true
			bot_stuck_t = 0.0
			if bot_target == null:
				bot_goal_t = 0.0
	else:
		bot_stuck_t = 0.0
	_move(move_dir, speed, jump, delta)

## Props are easy to slide past but hard to walk through, so bots steer around them instead of
## leaning on a crate for the rest of the round.
func _bot_avoid_props(dir: Vector3) -> Vector3:
	if world == null or dir.length_squared() < 0.04:
		return dir
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var push := Vector3.ZERO
	for p in world.props.props:
		if p == null or not is_instance_valid(p) or p.global_position.y < -100.0:
			continue
		var away: Vector3 = global_position - p.global_position
		away.y = 0.0
		var d := away.length()
		if d < 0.01 or d > 2.6 or away.dot(flat) > -0.05:
			continue  # behind us, or far enough out of the way
		var side := Vector3(-away.z, 0.0, away.x).normalized()
		if side.dot(flat) < 0.0:
			side = -side
		push += side * (1.0 - d / 2.6) * 1.5
	return (flat + push).normalized()

## Kerbs, stair lips and low ledges stop a capsule dead: measure the lip ahead and hop it when the
## jump can actually clear it and there is head room above. Taller things (crates are 1.1 m) are
## left alone - those get steered around by _bot_avoid_props instead.
func _bot_should_hop(dir: Vector3) -> bool:
	if not is_on_floor() or dir.length_squared() < 0.04:
		return false
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var space := get_world_3d().direct_space_state
	var ahead := global_position + flat * 0.8
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(ahead + Vector3(0, 1.5, 0), ahead, 1 | 4))
	if down.is_empty():
		return false
	var lip: float = float(down["position"].y) - global_position.y
	# jump apex is ~0.9 m, so only a real step-up lower than that is worth hopping
	if lip < 0.25 or lip > 0.8:
		return false
	var top: Vector3 = down["position"]
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(top + Vector3(0, 0.2, 0), top + Vector3(0, 1.9, 0), 1)).is_empty()

## Gravity-gun bots walk to the nearest prop and pick it up.
func _bot_seek_prop(delta: float, turn: float) -> Vector3:
	var best: RigidBody3D = null
	var bd := 1e9
	for p in world.props.props:
		if world.props.held.has(p.get_meta("index")) or p.global_position.y < -100.0:
			continue
		var d := global_position.distance_to(p.global_position)
		if d < bd:
			bd = d
			best = p
	if best == null:
		return Vector3.ZERO
	_aim_at(best.global_position, delta, turn)
	if bd < weapon().pull_range * 0.7 and fire_cd <= 0.0:
		var exclude: Array[RID] = [get_rid(), best.get_rid()]
		if _ray(head.global_position, best.global_position, exclude, 1).is_empty():
			fire_cd = 0.5
			world.request_gravity("grab", String(name), best.get_meta("index"), Vector3.ZERO)
			return Vector3.ZERO
	return _nav_dir(best.global_position)
