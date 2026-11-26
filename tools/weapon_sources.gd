## The user's weapon models (myassets/weapons/new) and how PsxBake turns each into the game frame.
## rot: degrees so the barrel / blade points along -Z with +Y up. length: metres along Z.
## Everything else is passed straight to PsxBake.bake (tex / emit / color / drop / max_tris ...).
class_name WeaponSources

const N := "res://myassets/weapons/new/"
## How the baked arrow sits on the bow (arrowhead along -Z)
const ARROW_ROT := Vector3(0, 0, 0)

static func all() -> Dictionary:
	return {
		"fork": {"src": N + "002 Fork Spear/miiWeaponSpear12.fbx", "dir": Vector3(0, 1, 0), "up": Vector3(0, 0, 1), "length": 0.55},
		"master_sword": {"src": N + "3DS - The Legend of Zelda_ Ocarina of Time 3D - Menu Items - Master Sword/Master Sword.dae", "dir": Vector3(1, 1, -1), "up": Vector3(0, 0, 1), "length": 1.065},
		"buster_sword": {"src": N + "Buster Sword/w001001.fbx", "two_sided": true, "alpha": false, "dir": Vector3(0, 0, 1), "length": 1.52},
		"awp": {"src": N + "Counter Srike GO AWP model/Model.obj", "dir": Vector3(0, 0, 1), "length": 1.27},
		"portal_gun": {"src": N + "Custom _ Edited - Portal Customs - Objects - Portal Gun (Low-Poly)/PortalGunPS1.obj", "dir": Vector3(1, 0, 0), "length": 0.67},
		"buster": {"src": N + "Mega Man Buster/Mega Man Buster U.obj", "dir": Vector3(0, 0, 1), "length": 0.34},
		"flower": {"src": N + "NSMBW-Fireflower/I_fireflower.obj", "rot": Vector3(0, 180, 0), "height": 0.32},
		"wand": {"src": N + "PC _ Computer - Harry Potter and the Chamber of Secrets - Interactive Props - Wand/skWandmesh.obj", "dir": Vector3(0, -1, 0), "up": Vector3(0, 0, 1), "length": 0.385},
		"arrow": {"src": N + "PC _ Computer - Minecraft_ Bedrock Edition - Entities - Arrow/arrow.obj", "length": 0.6, "two_sided": true},
		"lightsaber": {"src": N + "PC _ Computer - Star Wars Episode I_ The Phantom Menace - Weapons - Lightsaber/Lightsaber.obj", "dir": Vector3(-0.27, 1, 0), "up": Vector3(0, 0, 1), "length": 0.28},
		"lightsaber_blade": {"src": N + "PC _ Computer - Star Wars Episode I_ The Phantom Menace - Weapons - Lightsaber/Blade.obj", "dir": Vector3(0, 1, 0), "up": Vector3(0, 0, 1), "length": 1.0, "two_sided": true},
		"flak_cannon": {"src": N + "PC _ Computer - Unreal Tournament - Weapons - Flak Cannon/Flak.obj", "dir": Vector3(0, 0, 1), "length": 0.55},
		"rocket_launcher": {"src": N + "PlayStation - Quake II - Weapons - Rocket Launcher/RocketLauncher.obj", "length": 0.84},
		"dl44": {"src": N + "blaster_pistol/blaster_pistol_w.obj", "tex": N + "blaster_pistol/textures/blaster_pistol_inworld.png", "dir": Vector3(0, 0, 1), "length": 0.36},
		"proton": {"src": N + "ghostbusters-proton-pack/source/Proton Export.Obj", "clip": AABB(Vector3(7.6, 8.0, -1.3), Vector3(4.0, 25, 3.3)), "dir": Vector3(0, 1, 0), "up": Vector3(0, 0, 1), "length": 0.555,
			"tex": N + "ghostbusters-proton-pack/textures/Proton_Export_Albedo.tga.png"},
		"lancer": {"src": N + "lancer/source/AssaultRifle.obj", "dir": Vector3(0, 0, 1), "length": 1.1,
			"tex": {"Blades": N + "lancer/textures/COG_AssaultRifle_Blades_Tex.tga.png", "*": N + "lancer/textures/COG_AssaultRifle_II_D.tga.png"}},
		"zapper": {"src": N + "nes-zapper-pbr/source/c473a149123a437c8980ff855b744b86.obj", "dir": Vector3(0, 0, 1), "length": 0.28,
			"tex": N + "nes-zapper-pbr/textures/albedo.png"},
		"pulse_rifle": {"src": N + "pulse rifle/pulse rifle.obj", "length": 0.89},
		"bfg": {"src": N + "bfg-9000/source/BFG 9000.fbx", "length": 0.98,
			"tex": {"00066": N + "bfg-9000/textures/BFG01_d.png", "*": N + "bfg-9000/textures/BFG02_d.png"},
			"emit": {"00066": N + "bfg-9000/textures/BFG01_g.png", "*": N + "bfg-9000/textures/BFG02_g.png"}},
		"golden_gun": {"src": N + "james-bond-golden-gun/source/g_gun.fbx", "dir": Vector3(0, 0, 1), "length": 0.355, "alpha": false,
			"tex": N + "james-bond-golden-gun/textures/group2_specular.png"},
		"bow": {"src": N + "minecraft-bow/source/Bow.fbx", "rot": Vector3(0, -90, 45), "height": 0.62, "tex": N + "minecraft-bow/textures/Bow.png", "two_sided": true},
		"noisy_cricket": {"src": N + "noisy-cricket/source/model.dae", "dir": Vector3(-1, 0, 0), "length": 0.11,
			"tex": N + "noisy-cricket/textures/initialShadingGroup_albedo.jpeg", "emit": N + "noisy-cricket/textures/initialShadingGroup_emissive.jpeg"},
		"railgun": {"src": N + "rail-gun/source/rail gun.fbx", "tex": N + "rail-gun/textures/internal_ground_ao_texture.jpeg", "color": Color(0.3, 0.33, 0.4), "max_tris": 4000, "length": 0.9},
		"ray_gun": {"src": N + "ray-gun/source/RaY Gun.fbx", "dir": Vector3(0, 0, 1), "length": 0.3,
			"tex": {"plasma": N + "ray-gun/textures/RaY_Gun_plasma_in_the_middle_BaseColor.png", "glass": N + "ray-gun/textures/RaY_Gun_glass_BaseColor.png",
				"energy": N + "ray-gun/textures/RaY_Gun_energy_meter_BaseColor.png", "*": N + "ray-gun/textures/RaY_Gun_ray_gun_BaseColor.png"},
			"unshaded": ["plasma", "energy"]},
		"super_shotgun": {"src": N + "retro-super-shotgun/source/super_shotgun_psone.fbx", "dir": Vector3(0, 0, 1), "length": 1.03},
	}

## The baked mesh for a weapon, baking it on first use (or when `rebake`).
static func mesh(id: String, rebake := false) -> ArrayMesh:
	var path := PsxBake.OUT + id + ".res"
	if not rebake and ResourceLoader.exists(path):
		return load(path)
	var o: Dictionary = all()[id].duplicate()
	var src: String = o["src"]
	o.erase("src")
	return PsxBake.bake(id, src, o)
