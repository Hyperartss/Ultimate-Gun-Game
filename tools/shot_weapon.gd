## Renders a first-person weapon (hands + gun) under game-like lighting, to check its materials.
## godot --path . tools/shot_weapon.tscn -- rifle|pistol|shotgun
## (Deliberately does not flatten the weapon: see the note in weapon_model.gd.)
extends Node3D

const OUT := "res://tools/shots"
const SCENES := {
	"rifle": "res://weapons/models/assault_rifle_view.tscn",
	"pistol": "res://weapons/models/pistol_view.tscn",
	"shotgun": "res://weapons/models/shotgun_view.tscn",
	"smg": "res://weapons/models/smg_view.tscn",
}


func _ready() -> void:
	get_window().size = Vector2i(960, 540)
	DirAccess.make_dir_recursive_absolute(OUT)
	var args := OS.get_cmdline_user_args()
	var key := String(args[0]) if args.size() > 0 else "rifle"
	var path: String = SCENES.get(key, SCENES["rifle"])
	# Same grade the maps get: flat ambient + one hard sun, linear tonemap.
	var we := WorldEnvironment.new()
	var env := Environment.new()
	# a sky, so the metal parts have something to reflect (map environments have one)
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.38, 0.5, 0.72)
	sky_mat.sky_horizon_color = Color(0.72, 0.7, 0.64)
	sky_mat.ground_bottom_color = Color(0.32, 0.3, 0.27)
	sky_mat.ground_horizon_color = Color(0.72, 0.7, 0.64)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.35
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 0.78
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.light_energy = 1.0
	sun.light_specular = 0.0
	sun.shadow_enabled = true
	add_child(sun)

	var gun := (load(path) as PackedScene).instantiate()
	add_child(gun)
	# exactly what the player does: the weapon gets its first-person profile, then the camera sits
	# on the view-model pivot at the origin
	var w: WeaponData = Weapons.get_weapon(0)
	if w != null and gun is WeaponModel:
		(gun as WeaponModel).apply_profile(WeaponAnimProfile.for_weapon(w), true)
	# let the draw animation finish, otherwise the weapon is still below the camera
	if gun is WeaponModel:
		(gun as WeaponModel).set_base(&"idle")
	for i in 40:
		await get_tree().physics_frame
	var cam := Camera3D.new()
	cam.fov = 58.7
	cam.near = 0.01
	add_child(cam)
	cam.current = true
	for i in 8:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/wpn_%s.png" % [OUT, String(key)])
	get_tree().quit()
