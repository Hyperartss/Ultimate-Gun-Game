## Renders the third-person character from the front and a three-quarter view at several aim
## pitches, to check the chest/arm pose (stretching show up here). Needs a display.
## godot --path . tools/shot_pose.tscn
extends Node3D

const CHAR := "res://myassets/character/thirdperson/Models/Rig/Killer_M/Character_Killer_01.fbx"
const OUT := "res://tools/shots"

var _cm: CharacterModel
var _cam: Camera3D


func _ready() -> void:
	get_window().size = Vector2i(640, 640)
	DirAccess.make_dir_recursive_absolute(OUT)
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.18, 0.2, 0.24)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.9, 0.9, 0.95)
	e.ambient_light_energy = 1.4
	we.environment = e
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 20, 0)
	sun.shadow_enabled = true
	add_child(sun)

	_cm = CharacterModel.new()
	add_child(_cm)
	_cm.setup(CHAR)
	_cm.set_hold(&"gun")
	var w: WeaponData = Weapons.get_weapon(0)
	if w != null and w.world_model:
		var gun := w.world_model.instantiate() as WeaponModel
		_cm.get_weapon_socket().add_child(gun)
		_cm.refresh_weapon_socket()
		gun.apply_profile(WeaponAnimProfile.for_weapon(w), false, "aim")
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.fov = 40.0
	_cam.current = true

	for i in 16:
		_cm.set_aim_pitch(0.0)
		_cm.set_aim_world_dir(Vector3(0, 0, -1))
		await get_tree().physics_frame
	await _shot("front_neutral", 0.0, Vector3(0.0, 1.1, -3.4))
	await _shot("front_up", 0.6, Vector3(0.0, 1.1, -3.4))
	await _shot("front_down", -0.6, Vector3(0.0, 1.1, -3.4))
	await _shot("quarter_neutral", 0.0, Vector3(-2.4, 1.3, -2.4))
	await _shot("side_neutral", 0.0, Vector3(-3.0, 1.2, 0.2))
	await _shot("side_up", 0.6, Vector3(-3.0, 1.2, 0.2))
	# weapon action: the arm clip has to keep playing with the aim correction on
	_cm.play_action(&"shoot", 0.35)
	for i in 5:
		await get_tree().physics_frame
	await _snap("action_shoot", Vector3(-2.3, 1.35, -2.3))
	# death: the corpse must be the death clip, with no aim offset left in it
	_cm.die()
	for i in 35:
		await get_tree().physics_frame
	await _snap("death", Vector3(-2.4, 1.7, -2.4))
	get_tree().quit()


## Renders the current pose from `eye` without touching the aim.
func _snap(shot_name: String, eye: Vector3) -> void:
	_cam.look_at_from_position(eye, Vector3(0, 0.8, 0), Vector3.UP)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/pose_%s.png" % [OUT, shot_name])


func _shot(shot_name: String, pitch: float, eye: Vector3) -> void:
	_cm.set_aim_pitch(pitch)
	_cm.set_aim_world_dir(Vector3(0, sin(pitch), -cos(pitch)))
	for i in 20:
		await get_tree().physics_frame
	_cam.look_at_from_position(eye, Vector3(0, 1.1, 0), Vector3.UP)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/pose_%s.png" % [OUT, shot_name])
