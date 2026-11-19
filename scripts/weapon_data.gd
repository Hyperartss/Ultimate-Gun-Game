## One weapon: behavior, stats, models and sounds. Each weapon is a .tres in res://weapons/data/.
## The ladder order lives in res://weapons/gun_game_ladder.tres.
class_name WeaponData
extends Resource

@export var display_name := "Weapon"
## gun = hitscan firearm | needler = homing needles + supercombine | gravity = Zero-Point Energy Field
## Manipulator | grenade = thrown explosive | melee = crowbar / energy sword
@export_enum("gun", "needler", "gravity", "grenade", "melee") var behavior: String = "gun"

@export_group("Models")
## First-person scene. Root should have weapon_model.gd.
@export var view_model: PackedScene
## Third-person scene, parented to the character's right-hand socket. Root should have weapon_model.gd.
@export var world_model: PackedScene
## Third-person upper-body pose: gun | melee | throwable
@export_enum("gun", "melee", "throwable") var hold_pose: String = "gun"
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
@export var zoom_fov := 55.0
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

@export_group("Melee")
@export var melee_range := 2.0
## Energy sword lunge distance (0 = no lunge).
@export var lunge_range := 0.0
## Battery used per lunge (energy sword has 100).
@export var battery_per_lunge := 0.0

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
@export_enum("shot", "heavy", "laser", "rail", "boom", "swing") var fallback_sound: String = "shot"
@export var sound_pitch := 1.0

@export_group("FX")
@export var tracer_color := Color(1.0, 0.85, 0.5)
@export var show_tracer := true
@export var thick_tracer := false

@export_group("AI")
## Distance bots try to fight at with this weapon.
@export var bot_range := 14.0

func is_melee() -> bool:
	return behavior == "melee"

func uses_ammo() -> bool:
	return behavior == "gun" or behavior == "needler"
