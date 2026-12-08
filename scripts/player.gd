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
const NOISE_SHOT := 45.0     # how far bots hear things (m)
const NOISE_SWING := 9.0
const NOISE_SPRINT := 14.0
const NOISE_WALK := 7.0      # crouch-walking is silent
const QUICK_MELEE_CD := 1.15      # seconds between quick melees (bots wait 1.5x)
const QUICK_MELEE_WINDUP := 0.22  # press to hit
const QUICK_MELEE_ANIM := 0.6     # the swing never plays faster than this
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
## Server: grenade kills toward the next level (it takes world.GRENADE_KILLS_TO_PROMOTE).
var nade_kills := 0
var deaths := 0
var last_hurt := -100.0
## Weapon level the current view/world models were built for (not always == level, see set_stats).
var _shown_level := -1

var model: CharacterModel
var tp_weapon: Node3D
var viewmodel: WeaponModel
var viewmodel_pivot: Node3D
var vm_camera: Camera3D
var capsule: CylinderShape3D   # the body: flat-bottomed, so it stands square on a stair step

# weapon state
var ammo := 0
var reload_t := 0.0
var reload_phase := &""      # shell reload: start | step | end
var fire_cd := 0.0
var melee_cd := 0.0
var melee_anim := 0.0
var _bash_t := -1.0          # quick melee wind-up: the hit lands when this runs out
var bot_close_t := 0.0
var bot_crouch_left := 0.0   # seconds left in a crouch-peek
var bot_heard := Vector3.INF # where a bot heard something it hasn't seen yet
var bot_nemesis: Node = null # overkill: who this bot is out to get
var bot_angry_at: Node = null # friendlies fight back against whoever shot them
var bot_afk_wake := 0.0      # an AFK bot is "back at the keyboard" while this runs
var bot_away := 0.0          # said "brb": away from the keyboard for this long
var death_streak := 0        # deaths since this player's last kill (bots rage at 3+)
var bot_camp := Vector3.INF  # camper / spawncamper's spot
var bot_camp_t := 0.0
var bot_heard_t := 0.0       # how long a bot has been in bash range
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
## Offhand grenade (G): every life rolls a kind, frag or plasma.
var grenade_kind := "frag"
var grenade_cd := 0.0
var nade_anim := 0.0
var bot_nade_t := 4.0
## Flashlight (F), on the head so everyone sees where it points.
var flashlight: SpotLight3D
var flashlight_on := false
var battery := 100.0
var grav_holding := false
var swing_alt := false
var lunge_t := 0.0
var lunge_target: Node = null
var shake := 0.0
var _sway := Vector2.ZERO
var _was_ads := false
# fiction weapons
## Mega Buster / bow: seconds the trigger has been held (charging = trigger is down).
var charge := 0.0
var charging := false
var _charge_full_sfx := false
# weapon sounds that last (see _weapon_audio): the hum / hold / charge loop, a held beam
var _loop: AudioStreamPlayer3D
var _beam: AudioStreamPlayer3D
var _beam_t := 0.0            # since the beam weapon last fired
var _audio_w: WeaponData      # the weapon the sounds were last set up for (draw sound on change)
var _fire_big := false        # the next fire sound is the charged one
## Lancer chainsaw: seconds until the revving saw bites.
var saw_t := 0.0
## BFG spin-up: seconds until the queued shot leaves.
var fire_delay_t := 0.0
## Lightsaber block (synced through world.request_alt so the host can honour it).
var blocking := false
const FALL_SAFE_SPEED := 13.0
const FALL_DAMAGE_PER_MS := 10.0
var _portal_skip := {}
var _portal_skip_t := 0.0
# portal transit: sinking into one portal before popping out of the other
var _transit_t := 0.0
var _transit_owner := ""
var _transit_exit := 0
var _transit_to := {}
var _transit_speed := 0.0
var _transit_sink := Vector3.DOWN
var _transit_start := Vector3.ZERO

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
## The original (pre-humanised) bot AI: snaps on, no reaction lag or settling. Only "Havoc".
var bot_classic := false
var title := ""      # shown under the name on the nameplate and scoreboard
var plate := 0       # nameplate colour (Game.PLATE_COLORS)
var bot_quirk := ""  # newbie | demote | friendly | afk | bhop | camper | spawncamp (vote result)
var bot_temper := "neutral"  # chat (server): rager (trash talk, tilts) | nice (good sport) | neutral (most)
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
var bot_charge_goal := 1.0
var bot_portal_t := -100.0
# human-ish aim: the view turns on a damped spring with a top speed (a mouse flick), lands
# off-target by an amount that grows with how far it had to turn, then settles in
var bot_yaw_vel := 0.0
var bot_pitch_vel := 0.0
var bot_aim_err := Vector3.ZERO
var bot_notice_t := 0.0
var bot_last_seen := Vector3.ZERO
var bot_lost_t := 0.0
var bot_glance_t := 2.0
var bot_glance := 0.0
var bot_crouch_t := 0.0

## How far a bot's aim wanders off the target (metres at 10 m, scaled with range) per skill.
const BOT_AIM_SLOP := [1.3, 0.65, 0.3]
## Shots per burst, then the pause after it, per skill: they stop shooting instead of tracking
## like a laser.
const BOT_BURST := [[3, 0.55], [5, 0.35], [8, 0.2]]

## Bot skill as a smooth value: the chosen tier plus the match's difficulty ramp (world.heat),
## so an Easy bot ends a long match playing like a Normal one, and Hard bots get very sharp.
static var _nade_cache := {}

## Weapon data for an offhand grenade kind ("frag" / "plasma").
static func grenade_data(kind: String) -> WeaponData:
	if not _nade_cache.has(kind):
		_nade_cache[kind] = load("res://weapons/data/%s_grenade.tres" % ("plasma" if kind == "plasma" else "frag"))
	return _nade_cache[kind]

func _skill_f() -> float:
	return float(bot_skill) + (world.heat * 1.25 if world else 0.0)

## Like _sk, but match heat can't push it past a little above Hard: how fast a bot can swing its
## view stays human however the match is going.
func _sk_turn(table: Array) -> float:
	var f := minf(_skill_f(), 2.3)
	var i := clampi(int(floor(f)), 0, table.size() - 2)
	return lerpf(float(table[i]), float(table[i + 1]), f - i)

## Picks a value from a per-tier table [easy, normal, hard] at the current skill, carrying the
## last step on past Hard.
func _sk(table: Array) -> float:
	var f := _skill_f()
	var i := clampi(int(floor(f)), 0, table.size() - 2)
	return lerpf(float(table[i]), float(table[i + 1]), f - i)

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
	# the cheater bot runs the original snap-aim AI (none of the later fixes)
	bot_classic = is_bot and bool(data.get("classic", false))
	bot_quirk = String(data.get("quirk", ""))
	title = String(data.get("title", ""))
	plate = int(data.get("plate", 0))
	position = data["pos"]
	net_pos = data["pos"]
	rotation.y = float(data.get("yaw", 0.0))
	net_yaw = rotation.y

func to_data() -> Dictionary:
	return {"name": String(name), "peer": peer_id, "bot": is_bot, "dname": display_name, "char": character,
		"level": level, "kills": kills, "deaths": deaths, "alive": alive, "health": health,
		"skill": bot_skill, "pos": global_position, "yaw": rotation.y, "classic": bot_classic,
		"quirk": bot_quirk, "title": title, "plate": plate}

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
	# a round-bottomed capsule wider than a stair is deep rocks on step edges and slides back;
	# a cylinder of the same size stands flat on each step
	var cap := col_shape.shape as CapsuleShape3D
	capsule = CylinderShape3D.new()
	capsule.radius = cap.radius if cap else 0.4
	capsule.height = cap.height if cap else STAND_HEIGHT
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
		_refresh_name_tag()
	if not (is_bot and multiplayer.is_server()):
		nav.queue_free()
		nav = null
	_refresh_weapon()
	_build_flashlight()
	if is_local_human() and OS.get_environment("GG_FLASH") != "":
		set_flashlight(true)   # dev: screenshots with the light on
	_pick_grenade()
	if not alive:
		_set_visible_alive(false)

## The vote's result lands on every bot (bar the cheater).
func set_quirk(q: String) -> void:
	bot_quirk = q
	bot_camp = Vector3.INF
	bot_afk_wake = 0.0
	if not has_meta("base_skill"):
		set_meta("base_skill", bot_skill)
	bot_skill = 0 if q == "newbie" else int(get_meta("base_skill"))

## Your chosen grenade if the host allows picks, otherwise a random one each life.
func _pick_grenade() -> void:
	if is_local_human() and world and world.rule_grenade_choice and Game.grenade in ["frag", "plasma"]:
		grenade_kind = Game.grenade
	else:
		grenade_kind = "plasma" if randf() < 0.5 else "frag"

func _refresh_name_tag() -> void:
	name_tag.text = display_name + ("\n" + title if title != "" else "")
	name_tag.modulate = Game.PLATE_COLORS[clampi(plate, 0, Game.PLATE_COLORS.size() - 1)]

func _build_flashlight() -> void:
	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.position = Vector3(0.18, -0.12, -0.1)
	flashlight.light_color = Color(1.0, 0.95, 0.82)
	flashlight.light_energy = 3.0
	flashlight.spot_range = 24.0
	flashlight.spot_angle = 26.0
	flashlight.spot_angle_attenuation = 0.6
	flashlight.spot_attenuation = 0.8
	# one shadowed light (yours) keeps it cheap with a full lobby
	flashlight.shadow_enabled = is_local_human()
	flashlight.visible = false
	head.add_child(flashlight)

func set_flashlight(on: bool) -> void:
	flashlight_on = on
	if flashlight:
		flashlight.visible = on and alive

func toggle_flashlight() -> void:
	world.request_alt(String(name), "flash_off" if flashlight_on else "flash_on")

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
	_shown_level = level
	ammo = w.magazine
	reload_t = 0.0
	reload_phase = &""
	fire_cd = 0.25
	grav_holding = false
	battery = 100.0
	_reset_specials()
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
		model.set_weapon_hold(prof.hold_style_for(w), tp_weapon)
	if viewmodel_pivot:
		if viewmodel:
			viewmodel.queue_free()
			viewmodel = null
		if w.view_model:
			viewmodel = w.view_model.instantiate() as WeaponModel
			viewmodel_pivot.add_child(viewmodel)
			viewmodel.apply_profile(prof, true)

func _reset_specials() -> void:
	_transit_t = 0.0
	charge = 0.0
	charging = false
	saw_t = 0.0
	fire_delay_t = 0.0
	if blocking:
		blocking = false
		if is_sim() and world:
			world.request_alt(String(name), "block_off")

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
	level = new_level
	# A humiliation writes the victim's lower level straight onto this node before cl_stats
	# arrives, and on the host that is the very node the call lands on, so comparing against
	# the previous value skipped the swap and the demoted player kept the old gun in hand.
	if level != _shown_level:
		_refresh_weapon()

func add_shake(amount: float) -> void:
	shake = minf(1.0, shake + amount)

# ---------------------------------------------------------------- per frame

func _physics_process(delta: float) -> void:
	_tick_weapon(delta)
	if is_sim():
		if _transit_t > 0.0:
			_tick_transit(delta)
		elif is_bot:
			_bot_physics(delta)
		else:
			_human_physics(delta)
		_apply_crouch(delta)
		if alive and _transit_t <= 0.0:
			_check_portals(delta)
		send_t -= delta
		if send_t <= 0.0 and world.has_peers():
			send_t = 1.0 / 30.0
			_net_send(&"net_state", [global_position, rotation.y, head.rotation.x, crouching, sprinting])

func _process(delta: float) -> void:
	_weapon_audio(delta)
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
	_turn_body(delta, vel)
	var local_vel := model_root.global_transform.basis.orthonormalized().inverse() * vel
	_footsteps(delta, vel, grounded)
	model.update_locomotion(local_vel, grounded, crouching, sprinting)
	model.set_aim_pitch(head.rotation.x)
	if tp_weapon is WeaponModel:
		(tp_weapon as WeaponModel).set_base(&"block" if blocking else (&"charge_hold" if charging else &"idle"))
	model.set_aim_world_dir(-head.global_transform.basis.z)

var _step_dist := 0.0
## World yaw of the hips/legs. The aim (head, chest, gun) turns at once; the hips follow a beat
## later, like a person turning, so a turn reads as a turn instead of the whole model swivelling.
var _body_yaw := NAN
const BODY_LAG_MAX := deg_to_rad(55.0)
const BODY_LAG_STEP := deg_to_rad(35.0)
var _feet_turning := false

func _turn_body(delta: float, vel: Vector3) -> void:
	var aim_yaw := rotation.y
	if is_nan(_body_yaw) or not alive or model == null:
		_body_yaw = aim_yaw
	var diff := wrapf(aim_yaw - _body_yaw, -PI, PI)
	var moving := Vector2(vel.x, vel.z).length() > 1.0
	# moving: the legs line up with the aim quickly; standing: they stay planted until the twist
	# gets big, then step round
	if absf(diff) > BODY_LAG_STEP:
		_feet_turning = true
	elif absf(diff) < deg_to_rad(4.0):
		_feet_turning = false
	var rate := 10.0 if moving else (7.0 if _feet_turning else 0.0)
	diff -= diff * minf(1.0, delta * rate)
	diff = clampf(diff, -BODY_LAG_MAX, BODY_LAG_MAX)
	_body_yaw = wrapf(aim_yaw - diff, -PI, PI)
	model_root.rotation.y = -diff
	model.body_twist = diff

## Footsteps for everyone (heard in 3D), quieter when crouched, none in the air.
func _footsteps(delta: float, vel: Vector3, grounded: bool) -> void:
	if not alive or not grounded:
		return
	var sp := Vector2(vel.x, vel.z).length()
	if sp < 1.2:
		_step_dist = 0.0
		return
	_step_dist += sp * delta
	var stride := 2.6 if sprinting else 2.1
	if _step_dist >= stride:
		_step_dist = 0.0
		var me := is_local_human()
		if not crouching:
			world.noise(global_position, NOISE_SPRINT if sprinting else NOISE_WALK, self)
		var db := (-20.0 if crouching else -9.0) + (-3.0 if me else 0.0)
		Sfx.step(world, world.step_surface, global_position, me, db)

func _tick_weapon(delta: float) -> void:
	fire_cd -= delta
	melee_cd -= delta
	melee_anim -= delta
	if _bash_t > 0.0:
		_bash_t -= delta
		if _bash_t <= 0.0 and alive:
			_melee_hit(MELEE_RANGE, BASH_DAMAGE, true)
	recoil = move_toward(recoil, 0.0, delta * 12.0)
	shake = move_toward(shake, 0.0, delta * 1.5)
	var w := weapon()
	grenade_cd -= delta
	nade_anim -= delta
	if grenades < GRENADE_MAX:
		grenade_regen_t -= delta
		if grenade_regen_t <= 0.0:
			grenades += 1
			grenade_regen_t = GRENADE_REGEN
	if reload_t > 0.0:
		reload_t -= delta
		if reload_t <= 0.0:
			_reload_phase_done()
	if saw_t > 0.0:
		saw_t -= delta
		if saw_t <= 0.0 and is_sim() and alive:
			# the Lancer's chainsaw bayonet: whoever is in front gets cut in half
			_melee_hit(2.6, 400.0, false)
	if fire_delay_t > 0.0:
		fire_delay_t -= delta
		if fire_delay_t <= 0.0 and is_sim() and alive:
			_launch_projectile(w.projectile_kind, 1.0)
	if charging:
		charge = minf(charge + delta, w.charge_time)
		if charge >= w.charge_time and not _charge_full_sfx:
			_charge_full_sfx = true
			if w.snd("charge_full"):
				Sfx.play_stream(world, w.snd("charge_full"), head.global_position, 1.0, is_local_human(), -4.0 + w.db("charge_full"))
			elif is_local_human():
				Sfx.play(world, "charge", head.global_position, 1.6, true, -8.0)

## Sounds that last while you hold a weapon: its hum (lightsaber, energy sword, railgun), the
## gravity gun's hold, the Mega Buster's charge; the draw sound when you get a new weapon; and the
## Proton Pack's held beam.
func _weapon_audio(delta: float) -> void:
	if world == null:
		return
	var w: WeaponData = weapon() if alive else null
	if w != _audio_w:
		_audio_w = w
		if w and w.snd("draw"):
			Sfx.play_stream(world, w.snd("draw"), head.global_position, 1.0, is_local_human(), -4.0 + w.db("draw"))
	var want: AudioStream = null
	if w:
		if charging and w.snd("charge_low") and charge > 0.2:
			want = w.snd("charge_high") if charge >= w.charge_time * 0.6 else w.snd("charge_low")
		elif grav_holding and w.snd("hold_loop"):
			want = w.snd("hold_loop")
		elif w.snd("loop"):
			want = w.snd("loop")
	if _loop == null and want:
		_loop = Sfx.loop_player(head, -10.0 if is_local_human() else -6.0, 3.0, 35.0)
	if _loop and _loop.stream != want:
		_loop.stream = want
		if want:
			var ev := "loop"
			for k in ["charge_low", "charge_high", "hold_loop"]:
				if w.snd(k) == want:
					ev = k
			_loop.volume_db = (-10.0 if is_local_human() else -6.0) + w.db(ev)
			_loop.play()
		else:
			_loop.stop()
	# the beam: hold = loop the middle, let go = jump to the power-down
	if _beam and _beam.playing and w and _beam.stream == w.snd("fire_loop"):
		_beam_t += delta
		var at := _beam.get_playback_position()
		var held := _beam_t < 0.15
		if held and at >= float(w.sounds.get("beam_to", 9.0)):
			_beam.seek(float(w.sounds.get("beam_from", 1.3)))
		elif not held and at < float(w.sounds.get("beam_end", 10.3)):
			_beam.seek(float(w.sounds.get("beam_end", 10.3)))
	elif _beam and _beam.playing and (w == null or _beam.stream != w.snd("fire_loop")):
		_beam.stop()

func _beam_fire(w: WeaponData) -> void:
	if _beam == null:
		_beam = AudioStreamPlayer3D.new()
		_beam.unit_size = 8.0
		_beam.max_distance = 120.0
		head.add_child(_beam)
	_beam.volume_db = (-4.0 if is_local_human() else 0.0) + w.db("fire_loop")
	_beam_t = 0.0
	if not _beam.playing or _beam.stream != w.snd("fire_loop") or _beam.get_playback_position() >= float(w.sounds.get("beam_end", 10.3)) - 0.05:
		_beam.stream = w.snd("fire_loop")
		_beam.play()

var _eye := EYE_HEIGHT        # eye height (crouch eases it)
var _step_off := 0.0          # view lag after stepping up stairs: catches up smoothly

func _apply_crouch(delta: float) -> void:
	_eye = lerpf(_eye, CROUCH_EYE if crouching else EYE_HEIGHT, minf(1.0, delta * 12.0))
	# a flight of stairs reads as one steady climb, not a bump per step
	_step_off = move_toward(_step_off, 0.0, delta * (0.8 + absf(_step_off) * 10.0))
	head.position.y = _eye + _step_off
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
	if saw_t > 0.0 or blocking:
		speed *= 0.45
	var target := dir * speed
	velocity.x = lerpf(velocity.x, target.x, minf(1.0, accel * delta))
	velocity.z = lerpf(velocity.z, target.z, minf(1.0, accel * delta))
	var vy := velocity.y
	var was_air := not is_on_floor()
	var want_h := Vector3(velocity.x, 0.0, velocity.z) * delta
	var pre := global_position
	var pre_v := velocity
	# stairs: look before walking into the lip, so a flight is climbed at full pace
	if not was_air and want_h.length() > 0.0005 and _step_ahead(want_h):
		return
	move_and_slide()
	# blocked anyway (the capsule's round bottom meets a stair lip as a slope, not a wall, so go
	# by how much of the move actually happened)
	if not was_air and want_h.length() > 0.0005:
		var got := Vector3(global_position.x - pre.x, 0, global_position.z - pre.z)
		if got.dot(want_h.normalized()) < want_h.length() * 0.6 and _step_up(want_h, pre):
			# the stair lip ate the speed: keep walking at the same pace
			velocity.x = pre_v.x
			velocity.z = pre_v.z
	# fall damage (Portal flings kill: see world.request_fall)
	if was_air and is_on_floor() and alive and -vy > FALL_SAFE_SPEED:
		world.request_fall(String(name), (-vy - FALL_SAFE_SPEED) * FALL_DAMAGE_PER_MS)

## This frame's move would hit a step: if there is flat floor on top within STEP_HEIGHT, go up and
## over in one go, keeping the speed. Feet land on the step's flat top, not on its edge (a round
## bottom left on the edge slides back off). False = nothing to climb, walk as normal.
func _step_ahead(m: Vector3) -> bool:
	var xf := global_transform
	var col := KinematicCollision3D.new()
	if not test_move(xf, m, col) or col.get_normal().y > 0.7:
		return false   # free, or plain floor / walkable slope
	var up := STEP_HEIGHT
	if test_move(xf, Vector3(0, up, 0), col):
		up = col.get_travel().y - 0.01
		if up < 0.15:
			return false
	var t := xf.translated(Vector3(0, up, 0))
	if test_move(t, m):
		return false   # taller than a step: a wall
	t = t.translated(m)
	# flat floor just past the body's front edge: the step the flat bottom will stand on
	var dir := m.normalized()
	var probe := t.origin + dir * (capsule.radius + 0.06)
	var q := PhysicsRayQueryParameters3D.create(probe, probe + Vector3(0, -up - 0.1, 0), 1 | 4, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or (hit["normal"] as Vector3).y < 0.7:
		return false
	var rise: float = (hit["position"] as Vector3).y - xf.origin.y
	if rise < 0.03 or rise > STEP_HEIGHT + 0.01:
		return false
	t.origin.y = xf.origin.y + rise + 0.002
	if test_move(t, Vector3(0, 0.01, 0)):
		return false   # no room up there
	global_transform = t
	velocity.y = 0.0
	_step_off = maxf(_step_off - rise, -0.6)   # the view stays put and catches up
	return true

## Stairs: walked into something knee high with floor on top, so climb it like Half-Life does
## (lift, slide over, settle down) instead of stopping dead. The view eases up after it.
const STEP_HEIGHT := 0.5
func _step_up(want_h: Vector3, pre: Vector3) -> bool:
	var xf := global_transform
	# the bit of the move the wall swallowed
	var moved := Vector3(global_position.x - pre.x, 0, global_position.z - pre.z)
	var rest := want_h - moved
	if rest.length() < 0.002:
		rest = want_h
	rest = rest.normalized() * maxf(rest.length(), 0.06)
	var col := KinematicCollision3D.new()
	var up := STEP_HEIGHT
	if test_move(xf, Vector3(0, up, 0), col):
		up = col.get_travel().y - 0.01
		if up < 0.15:
			return false
	var t := xf.translated(Vector3(0, up, 0))
	if test_move(t, rest):
		return false
	t = t.translated(rest)
	if not test_move(t, Vector3(0, -up - 0.05, 0), col):
		return false
	t = t.translated(col.get_travel())
	if col.get_normal().y < 0.7:
		# the round bottom sits on the stair's edge: what matters is flat floor under the feet
		var q := PhysicsRayQueryParameters3D.create(t.origin + Vector3(0, 0.1, 0) + rest.normalized() * 0.1,
			t.origin + Vector3(0, -0.3, 0) + rest.normalized() * 0.1, 1 | 4, [get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() or (hit["normal"] as Vector3).y < 0.7:
			return false
	var rise := t.origin.y - xf.origin.y
	if rise < 0.03:
		return false
	global_transform = t
	velocity.y = 0.0
	_step_off = maxf(_step_off - rise, -0.6)   # the view stays put and catches up
	apply_floor_snap()
	return true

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
	var want_ads := not blocked and Input.is_action_pressed("aim") and w.can_aim and w.behavior in ["gun", "projectile"] and w.alt_attack == "none" and reload_t <= 0.0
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
	if w.alt_attack == "block":
		var want_block := Input.is_action_pressed("aim") and alive and lunge_t <= 0.0
		if want_block != blocking:
			blocking = want_block
			world.request_alt(String(name), "block_on" if blocking else "block_off")
	if Input.is_action_just_pressed("flashlight"):
		toggle_flashlight()
	if Input.is_action_just_pressed("grenade"):
		throw_grenade()
	if Input.is_action_just_pressed("melee"):
		try_melee()
	elif w.alt_attack == "chainsaw" and Input.is_action_just_pressed("aim"):
		start_saw()
	elif w.behavior == "portal":
		if Input.is_action_just_pressed("fire"):
			portal_shot(0)
		if Input.is_action_just_pressed("aim"):
			portal_shot(1)
	elif w.behavior == "charge":
		if Input.is_action_just_pressed("fire"):
			charge_press()
		elif charging and not Input.is_action_pressed("fire"):
			charge_release()
	elif blocking:
		pass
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
	# held poses: bow at full draw, Mega Buster charging, lightsaber guard
	if blocking and viewmodel.has_action(&"block"):
		base = &"block"
	elif charging and viewmodel.has_action(&"charge_hold"):
		base = &"charge_hold"
	viewmodel.ammo = ammo
	viewmodel.set_base(base)
	_sway = _sway.lerp(Vector2.ZERO, minf(1.0, delta * 8.0))
	var bob := Vector3.ZERO
	if viewmodel.procedural_bob or not viewmodel.has_action(&"walk"):
		bob = Vector3(sin(bob_t) * 0.01, absf(cos(bob_t)) * 0.01, 0) * (1.0 - ads_blend * 0.8) * (1.0 if moving else 0.0)
	var pos := bob + Vector3(-_sway.x, _sway.y, 0) * (1.0 - ads_blend * 0.7)
	pos.z += recoil * 0.004
	var rot := Vector3(recoil * 0.006, -_sway.x * 2.0, 0)
	if nade_anim > 0.0:
		# offhand throw: the weapon ducks out of the way while the other arm throws
		var k := sin(clampf(nade_anim / 0.5, 0.0, 1.0) * PI)
		pos += Vector3(0.04, -0.12, 0.05) * k
		rot += Vector3(-0.35, 0.0, -0.25) * k
	if melee_anim > 0.0 and not viewmodel.has_action(&"melee"):
		var m := clampf(melee_anim / (QUICK_MELEE_ANIM * 0.8), 0.0, 1.0)
		pos += Vector3(-0.05, 0.0, -0.15 * m)
	viewmodel_pivot.position = viewmodel_pivot.position.lerp(pos, minf(1.0, delta * 18.0))
	viewmodel_pivot.rotation = viewmodel_pivot.rotation.lerp(rot, minf(1.0, delta * 14.0))
	viewmodel_pivot.visible = alive and not (weapon().scoped and ads_blend > 0.85)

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
		"portal":
			portal_shot(0)
			return
		"charge":
			return
	if saw_t > 0.0 or fire_delay_t > 0.0 or blocking:
		return
	if reload_t > 0.0:
		if w.shell_reload and ammo > 0:
			_cancel_reload()
		else:
			return
	if w.uses_ammo() and ammo <= 0:
		start_reload()
		return
	if w.behavior == "needler":
		fire_needle(extra_spread)
	elif w.behavior == "projectile":
		fire_projectile()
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
		# guns that load round by round (rockets, the Super Shotgun's shells) only load what's missing
		var plan := WeaponAnimProfile.for_weapon(w).reload_plan(w.magazine - ammo, w.magazine)
		dur *= float(plan[0])
		_reload_skip = plan[1]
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
		if res.is_empty() or not (res["collider"] as Object).has_method("is_entity"):
			# a near miss on someone still counts (generous hitboxes)
			var nm: Dictionary = world.near_miss(origin, res["position"] if not res.is_empty() else to, String(name))
			if not nm.is_empty():
				res = {"collider": nm["e"], "position": nm["pos"]}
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
		var te: Node = world.get_entity(String(tname))
		var tdist: float = te.global_position.distance_to(global_position) if te else 0.0
		world.request_damage(String(tname), w.body_hit(hits[tname], heads.has(tname), tdist), String(name), false, heads.has(tname))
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

# ---------------------------------------------------------------- fiction weapons

## Fire Flower / BFG: one projectile per shot (the BFG spins up first, like Doom's).
func fire_projectile() -> void:
	var w := weapon()
	fire_cd = 1.0 / w.fire_rate
	if w.uses_ammo():
		ammo -= 1
	recoil += w.recoil
	if w.fire_delay > 0.0:
		fire_delay_t = w.fire_delay
		# the BFG's sound is its wind-up: it plays on the trigger, not when the ball leaves
		if w.fire_sound:
			Sfx.play_stream(world, w.fire_sound, head.global_position, w.sound_pitch, is_local_human(), -2.0 + w.db("fire"))
		else:
			Sfx.play(world, "bfg", head.global_position, 1.0, is_local_human(), -2.0)
		if viewmodel:
			viewmodel.play_action(&"charge")
		return
	_launch_projectile(w.projectile_kind, 1.0)

## Where a shot from the muzzle should fly so it lands under the crosshair.
func _aim_dir_from(muzzle: Vector3) -> Vector3:
	var fwd := -head.global_transform.basis.z
	var exclude: Array[RID] = [get_rid()]
	var res := _ray(head.global_position, head.global_position + fwd * 200.0, exclude)
	var point: Vector3 = res["position"] if not res.is_empty() else head.global_position + fwd * 200.0
	if point.distance_to(head.global_position) < 2.0:
		return fwd
	return (point - muzzle).normalized()

func _launch_projectile(kind: String, power: float) -> void:
	var w := weapon()
	var muzzle := _muzzle_world()
	var dir := _aim_dir_from(muzzle)
	if kind == "fireball":
		dir = (dir + Vector3.DOWN * 0.12).normalized()
	if w.self_push > 0.0 and is_sim():
		# Noisy Cricket: the tiny gun throws you across the room
		velocity += -dir * w.self_push + Vector3.UP * w.self_push * 0.25
	if is_local_human():
		head.rotate_x(deg_to_rad(w.recoil * 0.3))
		add_shake(0.05 * w.recoil)
	play_fire_fx(PackedVector3Array(), is_local_human())
	if world.has_peers():
		_net_send(&"net_fire", [PackedVector3Array()])
	if w.pellets > 1:
		# Flak Cannon: a fistful of shards in a cone
		var b := Basis.looking_at(dir)
		for i in w.pellets:
			var a := randf() * TAU
			var r := deg_to_rad(w.spread) * sqrt(randf())
			var d2 := (b * Vector3(sin(r) * cos(a), sin(r) * sin(a), -cos(r))).normalized()
			world.request_projectile(kind, String(name), muzzle, d2, "", power)
		return
	world.request_projectile(kind, String(name), muzzle, dir, "", power)

## Mega Buster: tap = lemon shot, hold = charge shot. Bow: hold to draw, release to loose.
func charge_press() -> void:
	var w := weapon()
	if not alive or fire_cd > 0.0 or melee_anim > 0.0 or lunge_t > 0.0:
		return
	if w.min_charge <= 0.0:
		fire_cd = 1.0 / w.fire_rate
		_launch_projectile(w.projectile_kind, 0.0)
	charging = true
	charge = 0.0
	_charge_full_sfx = false
	if w.min_charge > 0.0:
		Sfx.play(world, "bow", head.global_position, 0.6, is_local_human(), -10.0)

func charge_release() -> void:
	var w := weapon()
	if not charging:
		return
	charging = false
	var frac := charge / maxf(0.01, w.charge_time)
	charge = 0.0
	if not alive:
		return
	if w.min_charge <= 0.0:
		# Buster: only a real charge makes the big shot
		if frac >= 0.45:
			fire_cd = 0.35
			_fire_big = true
			_launch_projectile("charged", frac)
	elif frac >= w.min_charge:
		fire_cd = 1.0 / w.fire_rate
		_launch_projectile(w.projectile_kind, frac)

## 0..1 for the HUD meter.
func charge_frac() -> float:
	var w := weapon()
	if charging:
		return clampf(charge / maxf(0.01, w.charge_time), 0.0, 1.0)
	if fire_delay_t > 0.0:
		return 1.0 - fire_delay_t / maxf(0.01, w.fire_delay)
	if saw_t > 0.0:
		return 1.0 - saw_t / 0.55
	return 0.0

## Lancer (Gears of War): rev the chainsaw bayonet, cut whoever is in front.
func start_saw() -> void:
	if not alive or saw_t > 0.0 or fire_cd > 0.0 or lunge_t > 0.0:
		return
	if reload_t > 0.0:
		_cancel_reload()
	saw_t = 0.55
	fire_cd = 0.9
	world.request_alt(String(name), "saw")

## Right-mouse specials seen by everyone (and the host's copy of the block state).
func on_alt(what: String) -> void:
	var fp := is_local_human()
	match what:
		"saw":
			if not is_sim():
				saw_t = 0.55
			if fp and viewmodel:
				viewmodel.play_action(&"chainsaw")
			_tp_action(&"chainsaw")
			if weapon().snd("saw"):
				Sfx.play_stream(world, weapon().snd("saw"), head.global_position, 1.0, fp, -2.0 + weapon().db("saw"))
			else:
				Sfx.play(world, "saw", head.global_position, 1.0, fp, 0.0)
			if fp:
				add_shake(0.35)
		"block_on":
			blocking = true
			Sfx.play(world, "saber", head.global_position, 0.7, fp, -6.0)
		"block_off":
			blocking = false
		"throw":
			nade_anim = 0.5
			_tp_action(&"throw")
			Sfx.play(world, "swing", head.global_position, 1.1, fp, -2.0)
		"flash_on", "flash_off":
			set_flashlight(what == "flash_on")
			Sfx.play(world, "click", head.global_position, 1.6, fp, -10.0)
		"deflect":
			if weapon().snd("block"):
				Sfx.play_stream(world, weapon().snd("block"), head.global_position, randf_range(0.95, 1.1), fp, -2.0 + weapon().db("block"))
			else:
				Sfx.play(world, "saber", head.global_position, 1.6, fp, -2.0)
			if fp and viewmodel:
				viewmodel.play_action(&"deflect")

## Portal gun: LMB blue, RMB orange. Shooting a player opens the portal on the floor under them.
func portal_shot(idx: int) -> void:
	if not alive or fire_cd > 0.0 or melee_anim > 0.0:
		return
	fire_cd = 0.25
	var fwd := -head.global_transform.basis.z
	var exclude: Array[RID] = [get_rid()]
	var res := _ray(head.global_position, head.global_position + fwd * 90.0, exclude, 1 | 2 | 4)
	var col := Color(0.2, 0.6, 1.0) if idx == 0 else Color(1.0, 0.55, 0.1)
	var mp := _muzzle_world()
	world.fx_beam(mp, res["position"] if not res.is_empty() else head.global_position + fwd * 90.0, col, 0.04, 0.2)
	play_fire_fx(PackedVector3Array(), is_local_human())
	if weapon().snd("fire_blue"):
		world.weapon_sound(mp, weapon().display_name, "fire_blue" if idx == 0 else "fire_orange", -2.0)
	if world.has_peers():
		_net_send(&"net_fire", [PackedVector3Array()])
	if res.is_empty():
		return
	var c: Object = res["collider"]
	var pos: Vector3 = res["position"]
	var n: Vector3 = res["normal"]
	var mine: Array = world.portals.get(String(name), [{}, {}])
	if c.has_method("is_entity") and not mine[1 - idx].is_empty():
		# zap a player: they're pulled through and come out of your other portal
		if is_local_human():
			world.hud.hitmarker()
		world.request_portal_pull(String(c.name), String(name), idx)
		return
	if c.has_method("is_entity"):
		var ex2: Array[RID] = [get_rid(), (c as CollisionObject3D).get_rid()]
		var down := _ray(c.global_position + Vector3(0, 0.3, 0), c.global_position + Vector3(0, -3.0, 0), ex2, 1)
		if down.is_empty():
			return
		pos = down["position"]
		n = down["normal"]
	elif world.props and world.props.index_of(c) >= 0:
		return   # portals don't stick to loose props
	if absf(n.y) < 0.7:
		# stand wall portals on the floor so you can walk through them
		var ex3: Array[RID] = []
		var fl := _ray(pos + n * 0.35, pos + n * 0.35 + Vector3.DOWN * 1.9, ex3, 1)
		if not fl.is_empty():
			pos.y = (fl["position"] as Vector3).y + 1.0
	world.request_portal(String(name), idx, pos, n)

## Zapped by someone's portal gun: sink into the floor and come out of their other portal.
func portal_pull(owner_name: String, exit_idx: int) -> void:
	Sfx.play(world, "portal", global_position, 0.7, is_local_human(), 0.0)
	if not is_sim() or not alive:
		return
	var pair: Array = world.portals.get(owner_name, [{}, {}])
	if pair[exit_idx].is_empty():
		return
	_begin_transit(owner_name, exit_idx, Vector3.DOWN, 4.0, false)

## Walk / fall into a portal: you sink through it for PORTAL_TRANSIT seconds (move a portal
## now and whoever is inside is cut in half), then come out of its partner with your speed.
func _check_portals(delta: float) -> void:
	_portal_skip_t -= delta
	if world.portals.is_empty():
		return
	var skip: Dictionary = _portal_skip if _portal_skip_t > 0.0 else {}
	var hit: Dictionary = world.portal_entry(global_position + Vector3(0, 0.9, 0), global_position, head.global_position, velocity, skip)
	if hit.is_empty():
		return
	var owner_name := String(hit["owner"])
	var pair: Array = world.portals.get(owner_name, [{}, {}])
	var exit_idx := 0 if pair[0] == hit["to"] else 1
	_begin_transit(owner_name, exit_idx, -(hit["from"]["normal"] as Vector3), maxf(velocity.length(), 3.0), true)

func _begin_transit(owner_name: String, exit_idx: int, sink: Vector3, speed: float, report: bool) -> void:
	var pair: Array = world.portals.get(owner_name, [{}, {}])
	_transit_t = world.PORTAL_TRANSIT
	_transit_owner = owner_name
	_transit_exit = exit_idx
	_transit_to = pair[exit_idx]
	_transit_speed = speed
	_transit_sink = sink.normalized()
	_transit_start = global_position
	velocity = Vector3.ZERO
	Sfx.play(world, "portal", global_position, 1.1, is_local_human(), -4.0)
	if report:
		world.request_portal_enter(String(name), owner_name)

func _tick_transit(delta: float) -> void:
	velocity = Vector3.ZERO
	if not alive:
		_transit_t = 0.0
		return
	var pair: Array = world.portals.get(_transit_owner, [{}, {}])
	if pair[_transit_exit].is_empty() or not is_same(pair[_transit_exit], _transit_to):
		# the portal moved under us: the host cuts us in half; just stop where we were
		_transit_t = 0.0
		global_position = _transit_start
		return
	_transit_t -= delta
	global_position += _transit_sink * (2.0 / world.PORTAL_TRANSIT) * delta
	if _transit_t <= 0.0:
		_portal_exit()

func _portal_exit() -> void:
	var to := _transit_to
	var n2: Vector3 = to["normal"]
	var feet: Vector3
	if n2.y > 0.7:
		feet = to["pos"] + n2 * 0.15
	elif n2.y < -0.7:
		feet = to["pos"] + Vector3(0, -2.0, 0)
	else:
		feet = to["pos"] + n2 * 0.6 + Vector3(0, -0.95, 0)
	global_position = feet
	net_pos = feet
	velocity = n2 * _transit_speed
	if absf(n2.y) < 0.7:
		velocity.y += 1.5
		rotation.y = atan2(-n2.x, -n2.z)
	_portal_skip = to
	_portal_skip_t = 0.4
	Sfx.play(world, "portal", feet, 1.3, is_local_human(), -4.0)
	world.request_portal_used(String(name), _transit_owner, feet + Vector3(0, 0.9, 0))

# ---------------------------------------------------------------- grenades

## Offhand throw on G: any weapon, any time (a short cooldown), the kind rolled at spawn.
func throw_grenade() -> void:
	if not alive or grenades <= 0 or grenade_cd > 0.0 or _transit_t > 0.0:
		return
	grenades -= 1
	grenade_cd = 0.9
	if grenade_regen_t <= 0.0:
		grenade_regen_t = GRENADE_REGEN
	var b := head.global_transform.basis
	var dir := (-b.z + b.y * 0.15).normalized()
	var origin := head.global_position - b.x * 0.2 - b.z * 0.3
	world.request_alt(String(name), "throw")
	world.request_projectile(grenade_kind, String(name), origin, dir, "")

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
	var c: Object = null if res.is_empty() else res["collider"]
	var pi: int = world.props.index_of(c) if c else -1
	if pi >= 0:
		world.request_gravity("punt", String(name), pi, fwd)
	elif c and c.has_method("is_entity"):
		world.request_knockback(String(c.name), fwd * 9.0 + Vector3.UP * 3.0, String(name))
		if w.snd("launch"):
			world.weapon_sound(head.global_position, w.display_name, "launch")
	elif w.snd("dry"):
		world.weapon_sound(head.global_position, w.display_name, "dry", -4.0)   # nothing to punt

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
	elif w.snd("dry"):
		world.weapon_sound(head.global_position, w.display_name, "dry", -4.0)   # nothing to grab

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
	var w := weapon()
	var fp := is_local_human()
	match action:
		"grab":
			grav_holding = true
			if w.snd("grab"):
				Sfx.play_stream(world, w.snd("grab"), head.global_position, 1.0, fp, -4.0 + w.db("grab"))
			else:
				Sfx.play(world, "laser", head.global_position, 0.5, fp, -6.0)
		"drop":
			grav_holding = false
			if w.snd("drop"):
				Sfx.play_stream(world, w.snd("drop"), head.global_position, 1.0, fp, -4.0 + w.db("drop"))
		"launch", "punt":
			grav_holding = false
			if w.snd("launch"):
				Sfx.play_stream(world, w.snd("launch"), head.global_position, 1.0, fp, w.db("launch"))
			else:
				Sfx.play(world, "heavy", head.global_position, 1.6, fp, 0.0)
			if is_local_human():
				add_shake(0.25)

# ---------------------------------------------------------------- melee

## Weapon attack for crowbar / energy sword. The sword lunges at a target in range (Halo).
func melee_attack() -> void:
	var w := weapon()
	if blocking:
		return
	fire_cd = 1.0 / w.fire_rate
	if is_bot:
		# bots swung melee weapons at the weapon's full rate every time; people don't
		fire_cd *= randf_range(1.3, 1.8)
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
	# Zelda: at full hearts the Master Sword throws a beam
	if w.sword_beam and health >= MAX_HEALTH - 0.5:
		var muzzle := head.global_position - head.global_transform.basis.z * 0.6 - head.global_transform.basis.y * 0.15
		world.request_projectile("beam", String(name), muzzle, _aim_dir_from(muzzle), "", 1.0)
		if w.snd("beam"):
			world.weapon_sound(muzzle, w.display_name, "beam", -2.0)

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
	rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), minf(1.0, delta * 16.0))
	move_and_slide()

## V / F: quick melee with whatever you hold (one-hit, humiliates with non-melee weapons).
func try_melee() -> void:
	if not alive or melee_cd > 0.0 or lunge_t > 0.0:
		return
	var w := weapon()
	if w.is_melee():
		return   # no quick melee with a melee weapon out: it already is one (swing with LMB)
	# a proper swing: wind up, connect, recover (it used to hit the instant V went down)
	melee_cd = QUICK_MELEE_CD * (1.5 if is_bot else 1.0)
	if reload_t > 0.0:
		_cancel_reload()
	play_melee_fx(is_local_human(), false)
	if world.has_peers():
		_net_send(&"net_melee", [false])
	_bash_t = QUICK_MELEE_WINDUP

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
		var mw := weapon()
		if mw.is_melee() and mw.snd("hit"):
			world.weapon_sound(best.global_position + Vector3(0, 1.0, 0), mw.display_name, "hit")
		else:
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
		var ow := weapon()
		if ow.is_melee() and ow.snd("hit_object"):
			world.weapon_sound(res["position"], ow.display_name, "hit_object", -2.0)

# ---------------------------------------------------------------- effects

func play_fire_fx(ends: PackedVector3Array, first_person: bool) -> void:
	if world == null:
		return
	var w := weapon()
	world.noise(global_position, NOISE_SHOT, self)
	var mp := _muzzle_world()
	if w.show_tracer:
		for e in ends:
			if w.rail_trail:
				world.fx_rail(mp, e, w.tracer_color)
			else:
				world.fx_tracer(mp, e, w.tracer_color, w.thick_tracer)
			if mp.distance_to(e) < w.max_range - 0.5:
				world.fx_impact(e)
	if w.behavior in ["gun", "needler", "projectile", "charge"]:
		if first_person and viewmodel:
			world.fx_flash(viewmodel.get_muzzle_position(), w.tracer_color, viewmodel_pivot, w.rail_trail)
		else:
			world.fx_flash(mp, w.tracer_color, null, w.rail_trail)
	if first_person and viewmodel:
		if w.behavior == "grenade":
			viewmodel.play_action(&"throw")
			viewmodel.set_item_visible(false)
			get_tree().create_timer(0.6).timeout.connect(func() -> void:
				if is_instance_valid(viewmodel):
					viewmodel.set_item_visible(true))
		elif w.behavior == "projectile" and w.fire_delay > 0.0:
			viewmodel.play_action(&"fire")
		elif not (ads and viewmodel.play_action(&"ads_fire")):
			viewmodel.play_action(&"fire")
	_tp_action(StringName(w.tp_attack_action))
	var vol := -2.0 if first_person else 0.0
	var big := _fire_big
	_fire_big = false
	if w.snd("fire_loop"):
		_beam_fire(w)                 # Proton Pack: one held beam, not a sound per shot
		return
	if w.behavior == "gravity" or w.snd("fire_blue") or (w.fire_delay > 0.0 and is_sim() and w.fire_sound):
		return                        # these play their own (gravity_fx, portal colour, BFG wind-up)
	if big and w.snd("fire_big"):
		Sfx.play_stream(world, w.snd("fire_big"), mp, 1.0, first_person, vol + w.db("fire_big"))
	elif w.fire_sound:
		Sfx.play_stream(world, w.fire_sound, mp, w.sound_pitch, first_person, vol + w.db("fire"))
	else:
		Sfx.play(world, w.fallback_sound, mp, w.sound_pitch, first_person, vol)
	if w.snd("bolt"):
		# AWP: work the bolt after the shot
		var bolt := w.snd("bolt")
		get_tree().create_timer(0.5).timeout.connect(func() -> void:
			if is_instance_valid(self) and alive and weapon() == w:
				Sfx.play_stream(world, bolt, head.global_position, 1.0, first_person, -4.0 + w.db("bolt")))

var _reload_skip := Vector2.ZERO
func play_reload_fx(first_person: bool, phase: StringName, duration: float) -> void:
	var w := weapon()
	if first_person and viewmodel:
		viewmodel.play_action(phase, duration, _reload_skip if phase == &"reload" else Vector2.ZERO)
		_reload_skip = Vector2.ZERO
	if phase == &"reload" or phase == &"reload_start":
		_tp_action(&"reload", duration if phase == &"reload" else 0.0)
	if w.snd("reload_open"):
		# break action: open, shells in, snap shut, spread over the reload
		var steps := [[0.0, "reload_open"], [0.4, "reload_load"], [0.8, "reload_close"]]
		for st in steps:
			var s := w.snd(st[1])
			var sdb := w.db(st[1])
			get_tree().create_timer(maxf(0.01, duration * float(st[0]))).timeout.connect(func() -> void:
				if is_instance_valid(self) and alive and weapon() == w:
					Sfx.play_stream(world, s, head.global_position, 1.0, first_person, -2.0 + sdb))
	elif w.reload_sound:
		Sfx.play_stream(world, w.reload_sound, head.global_position, 1.0, first_person, -4.0 + w.db("reload"))
	elif first_person:
		Sfx.play(world, "reload", head.global_position, 1.0, true, -6.0)

func play_melee_fx(first_person: bool, weapon_attack: bool) -> void:
	if world:
		world.noise(global_position, NOISE_SWING, self)
	melee_anim = 0.3 if weapon_attack else QUICK_MELEE_ANIM * 0.8
	var w := weapon()
	if first_person and viewmodel:
		if weapon_attack and w.is_melee():
			swing_alt = not swing_alt
			if lunge_t > 0.0 and viewmodel.has_action(&"lunge"):
				viewmodel.play_action(&"lunge")
			else:
				viewmodel.play_action(&"swing_alt" if swing_alt else &"swing")
		else:
			viewmodel.play_action(&"melee", maxf(QUICK_MELEE_ANIM, viewmodel.action_length(&"melee")))
	_tp_action(StringName(w.tp_attack_action) if (weapon_attack and w.is_melee()) else &"punch")
	if weapon_attack and w.snd("miss"):
		Sfx.play_stream(world, w.snd("miss"), head.global_position, 1.0, first_person, -2.0 + w.db("miss"))
	else:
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
	_reset_specials()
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
	_pick_grenade()
	bot_nade_t = randf_range(3.0, 8.0)
	if is_bot and multiplayer.is_server() and not flashlight_on and randf() < 0.4:
		world.request_alt(String(name), "flash_on")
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
		Gore.restore(self)   # a head popped off last life comes back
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
	if flashlight:
		flashlight.visible = v and flashlight_on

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

## Turn the view toward `point` like a hand on a mouse: a damped spring (slight overshoot) with a
## top turn speed, so a target behind you takes a visible swing instead of a snap.
func _aim_human(point: Vector3, delta: float, turn: float, extra_pitch: float = 0.0, top_mul: float = 1.0) -> void:
	var to := point - head.global_position
	var want_yaw := atan2(-to.x, -to.z)
	var want_pitch := atan2(to.y, Vector2(to.x, to.z).length()) + extra_pitch
	var w := turn
	var k := w * w
	var c := 2.0 * w * 0.8
	var top := deg_to_rad(_sk_turn([200.0, 300.0, 420.0])) * top_mul
	var ey := wrapf(want_yaw - rotation.y, -PI, PI)
	bot_yaw_vel = clampf(bot_yaw_vel + (k * ey - c * bot_yaw_vel) * delta, -top, top)
	rotation.y = wrapf(rotation.y + bot_yaw_vel * delta, -PI, PI)
	var ep := want_pitch - head.rotation.x
	bot_pitch_vel = clampf(bot_pitch_vel + (k * ep - c * bot_pitch_vel) * delta, -top * 0.6, top * 0.6)
	head.rotation.x = clampf(head.rotation.x + bot_pitch_vel * delta, -1.4, 1.4)

## No target: look where we're walking, with the odd glance to the side, eyes near the horizon.
func _bot_look_around(delta: float, move_dir: Vector3, turn: float) -> void:
	bot_glance_t -= delta
	if bot_glance_t <= 0.0:
		bot_glance_t = randf_range(1.5, 4.5)
		bot_glance = 0.0 if randf() < 0.5 else randf_range(-0.9, 0.9)
	var base := -global_transform.basis.z
	if move_dir.length() > 0.1:
		base = Vector3(move_dir.x, 0, move_dir.z).normalized()
	var look := base.rotated(Vector3.UP, bot_glance)
	_aim_human(head.global_position + look * 10.0 + Vector3(0, sin(bot_aim_t * 0.7) * 0.6, 0), delta, turn * 0.55, 0.0, 0.55)

## Launch angle to hit a point with a lobbed projectile (speed v, gravity g). 0.6 rad if out of range.
func _lob_pitch(to: Vector3, v: float, g: float = 14.0) -> float:
	var x := Vector2(to.x, to.z).length()
	var y := to.y
	var disc := v * v * v * v - g * (g * x * x + 2.0 * y * v * v)
	if disc < 0.0 or x < 0.1:
		return 0.6
	return atan((v * v - sqrt(disc)) / (g * x))

func _bot_physics(delta: float) -> void:
	if not alive or world.match_over:
		_move(Vector3.ZERO, 0.0, false, delta)
		return
	var w := weapon()
	if bot_away > 0.0:
		# said brb: standing there until they're back
		bot_away -= delta
		if bot_away <= 0.0:
			set_meta("chat_next", 0.0)
			world.bot_say(self, "back", "", 1.0)
		else:
			crouching = false
			sprinting = false
			bot_target = null
			_move(Vector3.ZERO, 0.0, false, delta)
			return
	if bot_quirk == "afk":
		bot_afk_wake -= delta
		if bot_afk_wake < -randf_range(60.0, 100.0):
			bot_afk_wake = 20.0   # back for a bit, then off again
			set_meta("chat_next", 0.0)
			world.bot_say(self, "back", "", 0.6)
		if bot_afk_wake <= 0.0:
			# away from keyboard: standing there, the view drifting a little
			crouching = false
			sprinting = false
			bot_target = null
			_move(Vector3.ZERO, 0.0, false, delta)
			return
	bot_pause_t -= delta
	bot_aim_t += delta
	bot_think_t -= delta
	if bot_think_t <= 0.0:
		bot_think_t = 0.2
		var t: Node = world.bot_find_target(self, bot_quirk == "demote")
		if bot_nemesis != null and is_instance_valid(bot_nemesis) and bot_nemesis.alive and world.bot_can_see(self, bot_nemesis):
			t = bot_nemesis
		if t != null and t != bot_target and bot_classic:
			bot_target = t
			bot_notice_t = 0.0
			bot_react_t = maxf(0.08, _sk([0.65, 0.4, 0.2])) + randf() * 0.2
			bot_burst_left = int(round(_sk([BOT_BURST[0][0], BOT_BURST[1][0], BOT_BURST[2][0]])))
			bot_aim_err = Vector3.ZERO
		elif t != null and t != bot_target:
			bot_target = t
			bot_heard = Vector3.INF
			# time to notice, then to start shooting once the crosshair is near
			bot_notice_t = maxf(0.06, _sk([0.42, 0.28, 0.16])) + randf() * 0.18
			bot_react_t = bot_notice_t + maxf(0.05, _sk([0.35, 0.22, 0.1])) + randf() * 0.15
			bot_burst_left = int(round(_sk([BOT_BURST[0][0], BOT_BURST[1][0], BOT_BURST[2][0]])))
			# the first flick misses by more the further it has to swing
			var to_t: Vector3 = t.global_position - global_position
			var swing := (-global_transform.basis.z).angle_to(Vector3(to_t.x, 0, to_t.z))
			var miss := to_t.length() * swing * maxf(0.05, _sk([0.32, 0.2, 0.1]))
			bot_aim_err = Vector3(randf_range(-1, 1), randf_range(-0.4, 0.6), randf_range(-1, 1)).normalized() * minf(miss, 3.0)
			bot_last_seen = t.global_position
			bot_lost_t = 0.0
		elif t == null and bot_target == null and not bot_classic:
			# nobody in view: listen. A shot or footsteps turn the bot toward them; it walks over
			# to look, but it only knows roughly where (more roughly the further it was)
			var h: Dictionary = world.bot_hear(self)
			if not h.is_empty():
				var d: float = global_position.distance_to(h["pos"])
				var fuzz := minf(d * 0.12, 4.0)
				bot_heard = (h["pos"] as Vector3) + Vector3(randf_range(-fuzz, fuzz), 0, randf_range(-fuzz, fuzz))
				bot_heard_t = randf_range(3.0, 5.0)
		elif t == null and bot_target != null:
			if not is_instance_valid(bot_target) or not bot_target.alive or bot_lost_t > 4.0 \
					or (bot_classic and global_position.distance_to(bot_target.global_position) > 35.0):
				bot_target = null
	var move_dir := Vector3.ZERO
	var speed := WALK_SPEED
	var jump := false
	crouching = false
	sprinting = false
	var turn: float = _sk([4.5, 7.0, 12.0]) if bot_classic else _sk_turn([4.0, 5.5, 7.5])
	bot_notice_t -= delta
	if w.behavior == "gravity" and not grav_holding and (bot_target == null or randf() < 0.02):
		move_dir = _bot_seek_prop(delta, turn)
	elif bot_target != null and is_instance_valid(bot_target) and bot_target.alive:
		var aim_h: float = 0.9 if bot_target.crouching else 1.2
		var sees_now: bool = world.has_los(head.global_position, bot_target.global_position + Vector3(0, aim_h, 0))
		if sees_now:
			bot_last_seen = bot_target.global_position
			bot_lost_t = 0.0
		else:
			bot_lost_t += delta
		# humans track a moving target a beat late
		var lag: float = maxf(0.03, _sk([0.2, 0.13, 0.07]))
		var tv: Vector3 = bot_target._vis_vel if "_vis_vel" in bot_target else Vector3.ZERO
		var aim: Vector3 = (bot_target.global_position - tv * lag if sees_now else bot_last_seen) + Vector3(0, aim_h, 0)
		if bot_classic:
			aim = bot_target.global_position + Vector3(0, aim_h, 0)
			bot_last_seen = bot_target.global_position
		bot_aim_err = bot_aim_err.lerp(Vector3.ZERO, minf(1.0, delta * _sk([1.6, 2.6, 4.0])))
		aim += bot_aim_err
		var dist := aim.distance_to(head.global_position)
		# Not an aimbot: the aim point wanders off by a skill-sized amount, and the wander grows
		# with range, so close fights stay lethal while long shots miss like a human's would.
		var slop: float = maxf(0.12, _sk(BOT_AIM_SLOP)) * clampf(dist / 10.0, 1.0, 2.2)
		if bot_quirk == "newbie":
			slop *= 1.9
		aim += Vector3(sin(bot_aim_t * 2.3) * 0.7, sin(bot_aim_t * 1.7) * 0.35, cos(bot_aim_t * 2.9) * 0.7) * slop
		var to := aim - head.global_position
		var extra := 0.0
		if w.behavior == "grenade":
			extra = _lob_pitch(to, w.projectile_speed) - atan2(to.y, Vector2(to.x, to.z).length())
		elif w.projectile_kind == "arrow" and dist > 8.0:
			extra = _lob_pitch(to, w.projectile_speed, 14.0 * 0.85) - atan2(to.y, Vector2(to.x, to.z).length())
		if bot_classic:
			_aim_at(aim, delta, turn, extra)
		elif bot_notice_t <= 0.0:
			_aim_human(aim, delta, turn, extra)
		else:
			_bot_look_around(delta, Vector3.ZERO, turn)
		var pref := w.bot_range
		var flat := Vector3(to.x, 0, to.z).normalized()
		var side := Vector3(-flat.z, 0, flat.x)
		bot_strafe_t -= delta
		if bot_strafe_t <= 0.0:
			bot_strafe_t = randf_range(0.5, 1.6)
			bot_strafe = -1.0 if randf() < 0.5 else 1.0
		var sees: bool = sees_now and world.has_los(head.global_position, aim)
		if not sees or dist > pref:
			# chase where they were last seen, not where they secretly are
			move_dir = _nav_dir(bot_last_seen) + side * bot_strafe * 0.3
			if w.is_melee() or not sees:
				speed = SPRINT_SPEED
				sprinting = true
		elif dist < pref * 0.4 and not w.is_melee():
			move_dir = -flat * 0.7 + side * bot_strafe
		else:
			move_dir = side * bot_strafe * 0.8
		# quirks change how the fight is played
		var hold_fire := false
		match bot_quirk:
			"demote":
				# rush in for the knife: a melee kill demotes them
				if not w.is_melee():
					move_dir = _nav_dir(bot_target.global_position)
					speed = SPRINT_SPEED
					sprinting = true
					hold_fire = dist < 18.0
					if sees and dist < 1.7:
						try_melee()
			"friendly":
				if bot_target != bot_angry_at:
					hold_fire = true
					move_dir = flat * (1.0 if dist > 3.5 else 0.0)
					crouching = fmod(bot_aim_t, 0.5) < 0.25   # the universal "friendly" signal
			"camper":
				# hold the spot; don't chase
				if bot_camp != Vector3.INF and global_position.distance_to(bot_camp) < 3.0:
					move_dir = Vector3.ZERO
					crouching = true
			"bhop":
				if move_dir.length() > 0.2:
					jump = true
					speed = SPRINT_SPEED * 1.15
			"newbie":
				if randf() < delta * 0.5:
					jump = true
		# fights get the odd crouch-peek and hop
		# (the crouch used to be a negative timer that only ever counted further down, so a bot
		# that lost sight mid-peek stayed crouched until it saw someone again)
		bot_crouch_t -= delta
		bot_crouch_left -= delta
		if sees and bot_crouch_t <= 0.0 and not bot_classic:
			bot_crouch_t = randf_range(2.0, 6.0)
			if randf() < 0.3 and not w.is_melee():
				bot_crouch_left = randf_range(0.4, 1.0)
			elif randf() < 0.15 * float(bot_skill):
				jump = true
		if bot_crouch_left > 0.0 and sees:
			crouching = true
			speed = CROUCH_SPEED
		bot_react_t -= delta
		var fwd := -head.global_transform.basis.z
		var aim_dir := fwd.rotated(head.global_transform.basis.x, -extra) if extra != 0.0 else fwd
		bot_nade_t -= delta
		if sees and bot_nade_t <= 0.0 and grenades > 0 and dist > 6.0 and dist < 14.0 and bot_react_t <= 0.0:
			throw_grenade()
			bot_nade_t = randf_range(5.0, 12.0) / (1.0 + world.heat)
		if sees and not hold_fire and bot_react_t <= 0.0 and bot_pause_t <= 0.0 and aim_dir.angle_to(to) < deg_to_rad(12):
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
				"charge":
					if not charging:
						charge_press()
					elif charge >= w.charge_time * (0.98 if w.min_charge > 0.0 else bot_charge_goal):
						charge_release()
						bot_charge_goal = 0.0 if randf() < 0.5 else 1.0
				"portal":
					_bot_portal(dist)
				_:
					if w.alt_attack == "chainsaw" and dist < 2.4:
						start_saw()
					elif dist < 1.6:
						bot_close_t += delta
						if bot_close_t > _sk([0.75, 0.5, 0.3]):
							try_melee()
							bot_close_t = 0.0
					else:
						bot_close_t = 0.0
						# snipers scope in for the shot
						ads = w.scoped and dist > 5.0
						# far shots are sprayed wider, and every burst ends in a pause
						try_fire(maxf(0.8, _sk([5.0, 3.0, 1.6])) + maxf(0.0, dist - 12.0) * 0.12)
						bot_burst_left -= 1
						if bot_burst_left <= 0:
							bot_burst_left = int(round(_sk([BOT_BURST[0][0], BOT_BURST[1][0], BOT_BURST[2][0]])))
							bot_pause_t = maxf(0.08, _sk([BOT_BURST[0][1], BOT_BURST[1][1], BOT_BURST[2][1]]))
	else:
		if charging:
			charge_release()
		bot_goal_t -= delta
		if bot_goal_t <= 0.0 or global_position.distance_to(bot_goal) < 2.0:
			bot_goal = world.random_patrol_point()
			bot_goal_t = 15.0
		match bot_quirk:
			"camper", "spawncamp":
				bot_camp_t -= delta
				if bot_camp == Vector3.INF or bot_camp_t <= 0.0:
					bot_camp = world.recent_spawn() if bot_quirk == "spawncamp" else world.random_patrol_point()
					bot_camp_t = randf_range(25.0, 45.0)
				bot_goal = bot_camp
				bot_goal_t = 1.0
		# overkill: hunting whoever kept killing it (it knows roughly where they are)
		if bot_nemesis != null and is_instance_valid(bot_nemesis) and bot_nemesis.alive:
			if bot_goal_t <= 0.0 or randf() < delta * 0.3:
				bot_goal = bot_nemesis.global_position + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
				bot_goal_t = 4.0
		# hurt and nobody around: go grab a medkit
		if health < 60.0:
			var mk: Vector3 = world.nearest_medkit(global_position, 35.0)
			if mk != Vector3.INF:
				bot_goal = mk
				bot_goal_t = 6.0
		move_dir = _nav_dir(bot_goal)
		if (bot_quirk == "camper" or bot_quirk == "spawncamp") and global_position.distance_to(bot_camp) < 2.0:
			move_dir = Vector3.ZERO
			crouching = bot_quirk == "camper"
		if bot_quirk == "bhop" and move_dir.length() > 0.2:
			jump = true
			speed = SPRINT_SPEED * 1.15
		bot_heard_t -= delta
		if bot_heard != Vector3.INF and bot_heard_t > 0.0:
			# heard something: face it, and go check it out
			var to_h := bot_heard - global_position
			if to_h.length() > 3.0:
				move_dir = _nav_dir(bot_heard)
			if not bot_classic:
				_aim_human(bot_heard + Vector3(0, 1.3, 0), delta, turn * 0.8, 0.0, 0.8)
		elif bot_heard != Vector3.INF:
			bot_heard = Vector3.INF
		if bot_classic:
			if move_dir.length() > 0.1:
				rotation.y = lerp_angle(rotation.y, atan2(-move_dir.x, -move_dir.z), minf(1.0, delta * 5.0))
			head.rotation.x = lerpf(head.rotation.x, 0.0, minf(1.0, delta * 3.0))
		elif bot_heard == Vector3.INF:
			_bot_look_around(delta, move_dir, turn)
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

## Portal gun bot: hang the orange portal high on a ceiling, then drop the target into it by
## opening the blue one under their feet (the fall does the rest). Too close: melee.
func _bot_portal(dist: float) -> void:
	if dist < 1.8:
		try_melee()
		return
	# someone's inside our portals: move one to cut them in half
	if bot_target and world.in_transit(String(bot_target.name)) == String(name):
		if fire_cd <= 0.0 and randf() < _sk([0.04, 0.12, 0.3]):
			_bot_place_orange(true)
		return
	var mine: Array = world.portals.get(String(name), [{}, {}])
	if mine[1].is_empty() or world.clock() - bot_portal_t > 12.0:
		_bot_place_orange(false)
		return
	portal_shot(0)

## Orange portal on a high ceiling (so pulled players fall) or on the floor nearby.
func _bot_place_orange(anywhere: bool) -> void:
	var exclude: Array[RID] = [get_rid()]
	var up := _ray(head.global_position, head.global_position + Vector3.UP * 40.0, exclude, 1)
	var spot: Dictionary = up if not up.is_empty() and (up["position"] as Vector3).y - global_position.y > 7.0 and not anywhere else {}
	if spot.is_empty():
		var side := global_transform.basis.x * randf_range(-5.0, 5.0) + global_transform.basis.z * randf_range(1.0, 4.0)
		spot = _ray(global_position + side + Vector3.UP, global_position + side + Vector3.DOWN * 3.0, exclude, 1)
	if not spot.is_empty():
		bot_portal_t = world.clock()
		world.request_portal(String(name), 1, spot["position"], spot["normal"])
		fire_cd = 0.25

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

## A ledge walking can't take (taller than STEP_HEIGHT, up to what a jump clears) right ahead: hop
## it, when there is head room above. Stairs and kerbs are just walked up (_step_ahead), so this
## measures each rise on its own (a flight of steps adds up but is never one tall lip). Taller
## things (crates are 1.1 m) are left alone - those get steered around by _bot_avoid_props instead.
func _bot_should_hop(dir: Vector3) -> bool:
	if not is_on_floor() or dir.length_squared() < 0.04:
		return false
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var space := get_world_3d().direct_space_state
	var prev := global_position.y
	for d in [0.5, 0.65, 0.8, 0.95]:
		var ahead: Vector3 = global_position + flat * float(d)
		var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(ahead + Vector3(0, 1.5, 0), ahead + Vector3(0, -0.3, 0), 1 | 4))
		if down.is_empty():
			return false
		var h: float = float(down["position"].y)
		if h - prev > STEP_HEIGHT + 0.02:
			# jump apex is ~0.9 m, so only a ledge lower than that is worth hopping
			if h - global_position.y > 0.8:
				return false
			var top: Vector3 = down["position"]
			return space.intersect_ray(PhysicsRayQueryParameters3D.create(top + Vector3(0, 0.2, 0), top + Vector3(0, 1.9, 0), 1)).is_empty()
		prev = maxf(prev, h)
	return false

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
