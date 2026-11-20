## Renders the third-person character from the side at several aim pitches and prints where the
## gun actually points (taken from the weapon's muzzle, not from bone axes). Needs a display.
## godot --path . tools/shot_aim.tscn
extends Node3D

const CHAR := "res://myassets/character/thirdperson/Models/Rig/Killer_M/Character_Killer_01.fbx"
const OUT := "res://tools/shots"

var _cm: CharacterModel
var _gun: WeaponModel


func _ready() -> void:
	get_window().size = Vector2i(700, 500)
	DirAccess.make_dir_recursive_absolute(OUT)
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.18, 0.22)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.85, 0.92)
	e.ambient_light_energy = 1.5
	we.environment = e
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 40, 0)
	add_child(sun)

	_cm = CharacterModel.new()
	add_child(_cm)
	_cm.setup(CHAR)
	_cm.set_hold(&"gun")
	var w: WeaponData = Weapons.get_weapon(0)
	if w != null and w.world_model:
		_gun = w.world_model.instantiate() as WeaponModel
		_cm.get_weapon_socket().add_child(_gun)
		_cm.refresh_weapon_socket()
		_gun.apply_profile(WeaponAnimProfile.for_weapon(w), false, "aim")
	# side view: the character faces -Z, so stand on its left and look at its profile
	var cam := Camera3D.new()
	add_child(cam)
	cam.fov = 45.0
	cam.look_at_from_position(Vector3(-3.0, 1.35, 0.1), Vector3(0, 1.15, 0), Vector3.UP)
	cam.current = true

	# warm up like the game does (set_aim_pitch runs every frame there, and the model needs a few
	# frames of settled hold pose before it can calibrate)
	for i in 16:
		_cm.set_aim_pitch(0.0)
		_cm.set_aim_world_dir(Vector3(0, 0, -1))
		await get_tree().physics_frame
	print("calibrated=%s barrel_local=%s"
		% [str(_cm.aim_mod.enabled), str(_cm.aim_mod.barrel_local)])

	await _shot("side_neutral", 0.0)
	await _shot("side_up", 0.9)
	await _shot("side_down", -0.9)
	await _shot("side_up_small", 0.3)
	await _shot("side_down_small", -0.3)
	get_tree().quit()


## Barrel direction in character space (x = right, y = up, z = back).
func _gun_dir() -> Vector3:
	if _gun == null:
		return Vector3.ZERO
	var d := (_gun.get_muzzle_position() - _gun.global_position).normalized()
	return (_cm.global_transform.basis.inverse() * d).normalized()


func _shot(shot_name: String, pitch: float) -> void:
	_cm.set_aim_pitch(pitch)
	# where the shots go: straight ahead, tilted by the pitch
	_cm.set_aim_world_dir(Vector3(0, sin(pitch), -cos(pitch)))
	for i in 24:
		await get_tree().physics_frame
	var d := _gun_dir()
	print("%-14s aim=%+5.1f deg  barrel pitch=%+6.1f  yaw=%+6.1f deg"
		% [shot_name, rad_to_deg(pitch), rad_to_deg(asin(clampf(d.y, -1, 1))),
			rad_to_deg(atan2(-d.x, -d.z))])
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [OUT, shot_name])
