## One weapon: behavior, stats, models and sounds. Each weapon is a .tres in res://weapons/data/.
## The ladder order lives in res://weapons/gun_game_ladder.tres.
class_name WeaponData
extends Resource

@export var display_name := "Weapon"
## gun = hitscan firearm | needler = homing needles + supercombine | gravity = Zero-Point Energy Field
## Manipulator | grenade = thrown explosive | melee = crowbar / swords | projectile = fires a
## simulated projectile (projectile_kind) | charge = hold to charge / draw, release to fire (Mega
## Buster, bow) | portal = blue / orange portals (LMB / RMB)
@export_enum("gun", "needler", "gravity", "grenade", "melee", "projectile", "charge", "portal") var behavior: String = "gun"
## Right mouse instead of aiming down sights: chainsaw = Lancer chainsaw bayonet (hold to rev, kills
## up close) | block = lightsaber block (frontal shots and swings do nothing while held)
@export_enum("none", "chainsaw", "block") var alt_attack: String = "none"

@export_group("Models")
## First-person scene. Root should have weapon_model.gd.
@export var view_model: PackedScene
## Third-person scene, parented to the character's right-hand socket. Root should have weapon_model.gd.
@export var world_model: PackedScene
## Third-person upper-body pose: gun | melee | throwable
@export_enum("gun", "melee", "throwable") var hold_pose: String = "gun"
## How the third-person character carries it: pistol (arms' length, two hands), rifle (shouldered,
## hand on the foregrip), heavy (hip), melee / throwable (hangs from the animated right hand).
## The weapon model's GripR / GripL markers decide exactly where the hands go.
@export_enum("pistol", "rifle", "heavy", "melee", "throwable") var hold_style: String = "rifle"
## Game the weapon comes from (shown on the HUD when you get it).
@export var source_game := ""
## Third-person action played when attacking: shoot | sword_attack | melee_hook | punch | throw
@export var tp_attack_action := "shoot"

@export_group("Firearm")
@export var damage := 25.0
## Shots per second.
@export var fire_rate := 8.0
@export var automatic := false
## Hip-fire cone in degrees.
@export var spread := 2.0
@export var ads_spread_mult := 0.3
@export var pellets := 1
@export var magazine := 30
## Seconds. 0 = use the reload animation's length.
@export var reload_time := 0.0
## Shotgun-style one shell at a time (uses reload_start / reload_step / reload_end anims).
@export var shell_reload := false
@export var max_range := 120.0
## Camera kick per shot, degrees.
@export var recoil := 1.0
@export var headshot_mult := 1.5
## Only headshots kill outright: a body hit big enough to kill from full health is cut to
## BODY_HIT, so the body takes two. Set for shotguns and explosives, which keep one-hit kills
## (melee always does).
@export var body_one_shot := false
## body_one_shot only within this many metres (0 = any range): the super shotgun up close.
@export var one_shot_range := 0.0
@export var zoom_fov := 55.0
## HUD skin while this weapon is held (halo, doom, minecraft, zelda, megaman, mario, halflife,
## portal, cs, codz, goldeneye, gears, starwars, wand, cod). Empty = pick from source_game.
@export var hud_style := ""
## Kick the shooter gets per shot, m/s backwards (Noisy Cricket).
@export var self_push := 0.0
## Sniper scope: aiming hides the weapon and shows a scope overlay (AWP).
@export var scoped := false
@export var can_aim := true

@export_group("Projectile")
@export var projectile_speed := 30.0
## Homing turn rate (radians/s) toward a locked target. 0 = none.
@export var homing := 0.0
## Grenades: seconds after first impact (frag) or after sticking (plasma).
@export var fuse_time := 2.0
@export var max_fuse := 4.0
@export var sticky := false
@export var splash_radius := 0.0
@export var splash_damage := 0.0
## Needler: needles in a target within the window that trigger a supercombine explosion.
@export var supercombine_count := 7
@export var supercombine_damage := 150.0

## projectile / charge weapons: buster | charged | fireball | arrow | beam | bfg
@export var projectile_kind := ""
## Seconds the trigger is held before the shot leaves (BFG spin-up).
@export var fire_delay := 0.0
## charge: seconds to full charge / full draw.
@export var charge_time := 1.0
## charge: damage multiplier of a fully charged shot (Mega Buster charge shot).
@export var charged_mult := 4.0
## charge: shots tapped below this charge fire the small shot (Buster) or nothing (bow: 0.15).
@export var min_charge := 0.0

@export_group("Melee")
@export var melee_range := 2.0
## Energy sword lunge distance (0 = no lunge).
@export var lunge_range := 0.0
## Battery used per lunge (energy sword has 100).
@export var battery_per_lunge := 0.0

## Master Sword: swinging at full health also throws a sword beam (projectile_kind "beam").
@export var sword_beam := false

@export_group("Gravity Gun")
@export var punt_range := 7.0
@export var pull_range := 14.0
@export var punt_impulse := 18.0
@export var launch_speed := 28.0
@export var hold_distance := 1.6

@export_group("Audio")
## Leave empty to use the procedural fallback sound below.
@export var fire_sound: AudioStream
@export var reload_sound: AudioStream
@export_enum("shot", "heavy", "laser", "rail", "boom", "swing", "saw", "buster", "charge", "fireball", "bow", "portal", "bfg", "saber") var fallback_sound: String = "shot"
@export var sound_pitch := 1.0
## Every other moment that has its own sound (filled from SOUNDS in tools/build_assets.gd):
##   melee: miss (the swing), hit (someone), hit_object (a prop or wall)
##   held:  loop (hum while it's out), draw (when you get it)
##   projectiles: impact (it lands), explode (its blast)
##   charge (Mega Buster): charge_low / charge_high (looped while charging), charge_full, fire_big
##   bolt (after each shot) | reload_open / reload_load / reload_close (break-action reload)
##   portal gun: fire_blue / fire_orange, open_blue / open_orange, close, portal_loop
##   gravity gun: grab, hold_loop, drop, launch, dry (nothing to grab or punt)
##   saw (Lancer) | block (lightsaber deflect)
##   fire_loop: a held beam (Proton Pack): starts at 0, loops beam_from..beam_to while the trigger
##   is down, jumps to beam_end (the power-down) when it's let go
@export var sounds := {}
## Volume fix per moment in dB ("fire", "reload" and the keys above), so files recorded loud or
## quiet all sit at about the same level (SOUND_DB in tools/build_assets.gd).
@export var sound_db := {}

## The volume fix for `event`.
func db(event: String) -> float:
	return float(sound_db.get(event, 0.0))

## The sound for `event`, or null.
func snd(event: String) -> AudioStream:
	var s: Variant = sounds.get(event)
	return s if s is AudioStream else null

@export_group("FX")
@export var tracer_color := Color(1.0, 0.85, 0.5)
@export var show_tracer := true
## Railgun: each shot leaves a thick glowing trail that hangs and fades (instead of a quick tracer),
## with a bigger, longer muzzle flash.
@export var rail_trail := false
@export var thick_tracer := false

@export_group("AI")
## Distance bots try to fight at with this weapon.
@export var bot_range := 14.0

func is_melee() -> bool:
	return behavior == "melee"

func uses_ammo() -> bool:
	return magazine > 0 and behavior in ["gun", "needler", "projectile", "charge"]

const ONE_SHOT_DAMAGE := 100.0
const BODY_HIT := 55.0

## Damage of one shot's hit on one player (all its pellets together), after the headshot rule.
func body_hit(dmg: float, headshot: bool, dist: float = 0.0) -> float:
	if headshot or dmg < ONE_SHOT_DAMAGE:
		return dmg
	if body_one_shot and (one_shot_range <= 0.0 or dist <= one_shot_range):
		return dmg
	return BODY_HIT
