## Writes first-person animations modelled on each fiction gun's own game (or film) into its
## animation profile, weapons/anim/<weapon>.tres, as plain keys you can clean up in the
## Animation Editor (main menu -> ANIMATION EDITOR) like any other edit.
##
##   godot --headless --path . --script tools/game_anims.gd            add what's missing
##   godot --headless --path . --script tools/game_anims.gd -- --force overwrite these actions
##   godot --headless --path . --script tools/game_anims.gd -- ray_gun needler   only these
##
## Without --force an action you have already keyed in a profile is left alone, so re-running
## never eats your edits. Every action here replaces the view's built-in keys for that action.
##
## Conventions (same as the editor's keys):
##   weapon keys  [t, pos, rot]: offsets from the rest pose in the view's space (x right, y up,
##                -z ahead, metres); rot in degrees. +x pitches the muzzle up, +y yaws it left,
##                +z rolls the top to the left. The hands follow the weapon (HandIK).
##   left hand    [t, pos, w]: fp_left. pos in the weapon's own frame (origin = right grip,
##                -z = barrel, +y = up); w = how far the hand leaves its grip (0 = on the grip).
## Reloads are stretched to the weapon's reload_time in game, so their timing here is relative.
##
## Each entry notes what it is based on. "basic" = the source has no such animation (light-gun
## Zapper, Quake's no-reload guns...), so it's a plain placeholder in the spirit of that game.
extends SceneTree

const DIR := "res://weapons/anim/"
const Z := Vector3.ZERO

## A shared "comes up from below the screen" draw (Doom / Quake / N64 weapon raise).
static func _rise(from := Vector3(0, -0.3, 0.05), tilt := Vector3(-25, 0, 0), len := 0.4) -> Array:
	return [[0.0, from, tilt], [snappedf(len * 0.75, 0.01), Vector3(0, 0.005, 0), Vector3(1, 0, 0)], [len, Z, Z]]

## Quake-era "reload": the weapon drops off the bottom of the screen and comes back.
static func _dip(hold := 1.0, depth := 0.3, tilt := -25.0) -> Array:
	return [[0.0, Z, Z], [0.3, Vector3(0, -depth, 0.05), Vector3(tilt, 0, 0)],
		[0.3 + hold, Vector3(0, -depth, 0.05), Vector3(tilt, 0, 0)], [0.6 + hold, Z, Z]]

## Aim-down-sights: the sight line brought onto the screen centre. pos / rot are offsets from
## the hip pose (rot cancels the hip tilt), kick is how far the gun recoils while aimed.
## ads_walk sways gently around the aim pose; ads_in / ads_out aren't keyed, so the gun glides
## into and out of it (WeaponModel._skip_raw_ads).
static func _ads(pos: Vector3, rot: Vector3, kick := 1.0, fire_len := 0.16) -> Dictionary:
	var sway := func(dx: float, dy: float) -> Vector3: return pos + Vector3(dx, dy, 0)
	return {
		"ads_idle": [[0.0, pos, rot]],
		"ads_walk": [[0.0, pos, rot], [0.18, sway.call(0.004, -0.004), rot + Vector3(-0.4, 0.3, 0)],
			[0.36, pos, rot], [0.54, sway.call(-0.004, -0.004), rot + Vector3(-0.4, -0.3, 0)], [0.72, pos, rot]],
		"ads_fire": [[0.0, pos, rot], [0.03, pos + Vector3(0, 0.004, 0.03) * kick, rot + Vector3(3, 0, 0) * kick],
			[fire_len, pos, rot]],
	}

static func anims() -> Dictionary:
	var V := func(x: float, y: float, z: float) -> Vector3: return Vector3(x, y, z)
	return {
	# ---------------------------------------------------------------- Aliens: M41A Pulse Rifle
	"pulse_rifle": {
		"based_on": "Aliens vs. Predator (2010) marine M41A: canted mag swap from under the receiver, slap, then a tug on the bolt. Fast stuttering full-auto kick. Aim: held low so the sightline runs over the top of the rifle (the model's top would block real sights).",
		"keys": _ads(Vector3(-0.17, 0.04, 0.1), Vector3(-5, -5, 0), 0.8, 0.07).merged({
			"draw": [[0.0, V.call(0.12, -0.3, 0.08), V.call(-35, -25, -25)], [0.3, V.call(0, 0.01, 0), V.call(2, 0, 0)], [0.45, Z, Z]],
			"fire": [[0.0, Z, Z], [0.03, V.call(0, 0.004, 0.03), V.call(2.5, 0.3, 0)], [0.07, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(-0.04, -0.03, 0.04), V.call(-6, 8, -32)],
				[0.55, V.call(-0.04, -0.05, 0.04), V.call(-7, 8, -33)], [0.9, V.call(-0.04, -0.03, 0.04), V.call(-6, 8, -32)],
				[0.97, V.call(-0.04, -0.01, 0.04), V.call(-4, 8, -30)], [1.05, V.call(-0.04, -0.03, 0.04), V.call(-6, 8, -32)],
				[1.3, V.call(0, -0.02, 0.04), V.call(3, 0, -8)], [1.4, V.call(0, -0.02, 0.08), V.call(4, 0, -8)], [1.6, Z, Z]],
		}),
		"left": {
			"reload": [[0.0, V.call(0, 0, -0.27), 0.0], [0.2, V.call(0, -0.08, -0.12), 1.0], [0.55, V.call(-0.08, -0.35, 0.05), 1.0],
				[0.8, V.call(0, -0.14, -0.12), 1.0], [0.97, V.call(0, -0.07, -0.12), 1.0], [1.15, V.call(-0.05, 0.04, -0.15), 1.0],
				[1.35, V.call(-0.05, 0.04, -0.05), 1.0], [1.55, V.call(0, 0, -0.27), 0.0]],
		},
		"mag": {"kind": "mag", "shape": "box", "size": V.call(0.03, 0.14, 0.045), "color": Color(0.2, 0.22, 0.2), "slot_pos": V.call(0, -0.1, -0.12),
			"events": [[0.2, "grab"], [0.42, "drop"], [0.58, "new"], [0.97, "seat"], [1.1, "hide"]]},
	},
	# ---------------------------------------------------------------- Duck Hunt: Zapper
	"zapper": {
		"based_on": "basic - Duck Hunt is a light-gun game with no on-screen gun. Trigger snap on fire. Reload: muzzle down, the battery slides out of the bottom of the handle and a fresh one goes in (the model's battery lives inside the handle).",
		"basic": ["draw", "fire", "reload"],
		"keys": _ads(Vector3(-0.17, 0.1, 0.1), Vector3(-3, -5, 0), 1.0, 0.18).merged({
			"draw": _rise(Vector3(0.03, -0.28, 0.05), Vector3(-40, 0, -8)),
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.01, 0.02), V.call(6, 0, 0)], [0.18, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(-0.04, 0.1, -0.02), V.call(-60, 0, 10)], [0.8, V.call(-0.04, 0.1, -0.02), V.call(-60, 0, 10)],
				[1.0, V.call(0, -0.02, 0), V.call(6, 0, 0)], [1.2, Z, Z]],
		}),
		"left": {
			"reload": [[0.0, V.call(-0.03, -0.025, 0.01), 0.0], [0.25, V.call(0, -0.06, 0.025), 1.0], [0.4, V.call(0, -0.14, 0.04), 1.0], [0.48, V.call(-0.12, -0.3, 0.08), 1.0],
				[0.58, V.call(-0.02, -0.16, 0.04), 1.0], [0.72, V.call(0, -0.06, 0.025), 1.0], [0.95, V.call(-0.03, -0.025, 0.01), 0.0]],
		},
		"mag": {"kind": "battery", "part": "Battery", "events": [[0.25, "grab"], [0.4, "drop"], [0.5, "new"], [0.72, "seat"]]},
		"parts": {"Battery": {"islands": [V.call(-0.012, -0.042, -0.107), V.call(0.012, 0.006, -0.083)]}},
		"bone_rest": {"part:Battery": {"pos": V.call(0, -0.0025, 0.12), "rot": Z}},
	},
	# ---------------------------------------------------------------- Star Wars: DL-44
	"dl44": {
		"based_on": "Star Wars Battlefront: blasters overheat instead of reloading, so reload is a cooldown vent (raised, canted, shaken). Draw is Han's fast hip draw. Aim: Battlefront-style ADS through the top scope.",
		"keys": _ads(Vector3(-0.17, 0.07, 0.1), Vector3(-3, -5, 0), 1.4, 0.25).merged({
			"draw": [[0.0, V.call(0.1, -0.35, 0.1), V.call(-70, -10, -20)], [0.16, V.call(0, 0.02, -0.01), V.call(6, 0, 0)], [0.3, Z, Z]],
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.012, 0.05), V.call(9, 0, -2)], [0.25, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(0.03, 0.04, 0.04), V.call(30, -10, -35)], [0.4, V.call(0.035, 0.045, 0.04), V.call(32, -12, -38)],
				[0.55, V.call(0.025, 0.04, 0.04), V.call(28, -8, -32)], [0.7, V.call(0.035, 0.045, 0.04), V.call(32, -12, -38)],
				[0.85, V.call(0.03, 0.04, 0.04), V.call(30, -10, -35)], [1.2, Z, Z]],
		}),
		"left": {
			"reload": [[0.0, V.call(-0.03, -0.025, 0.01), 0.0], [0.2, V.call(-0.15, -0.3, 0.1), 1.0], [1.0, V.call(-0.15, -0.3, 0.1), 1.0],
				[1.2, V.call(-0.03, -0.025, 0.01), 0.0]],
		},
	},
	# ---------------------------------------------------------------- Call of Duty Zombies: Ray Gun
	"ray_gun": {
		"based_on": "CoD Zombies Ray Gun, after Aubi's 'Simple Ray Gun Reload Animation' (youtube.com/watch?v=VJ9RFc9DCSo): the barrel section in front of the cells drops straight down on its hinge, a little capsule goes into the opening, then a flick of the gun snaps the barrel shut. Heavy pistol kick.",
		"keys": _ads(Vector3(-0.17, 0.1, 0.12), Vector3(-3, -5, 0), 1.6, 0.3).merged({
			"draw": [[0.0, V.call(0.04, -0.28, 0.06), V.call(-45, 8, -10)], [0.32, V.call(0, 0.005, 0), V.call(2, 0, 0)], [0.42, Z, Z]],
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.015, 0.06), V.call(11, 0, -3)], [0.3, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(-0.08, 0.06, 0), V.call(0, 45, 5)], [1.15, V.call(-0.08, 0.06, 0), V.call(0, 45, 5)],
				[1.22, V.call(-0.08, 0.08, 0.01), V.call(25, 45, 5)], [1.4, V.call(-0.08, 0.06, 0), V.call(2, 45, 5)], [1.8, Z, Z]],
		}),
		"left": {
			"reload": [[0.0, V.call(-0.03, -0.025, 0.01), 0.0], [0.35, V.call(-0.15, -0.3, 0.05), 1.0], [0.85, V.call(-0.03, 0.12, -0.16), 1.0],
				[1.0, V.call(0, 0.08, -0.13), 1.0], [1.1, V.call(-0.05, 0.03, -0.05), 1.0], [1.4, V.call(-0.03, -0.025, 0.01), 0.0]],
		},
		"mag": {"kind": "capsule", "shape": "cyl", "size": V.call(0.008, 0.03, 0), "color": Color(0.3, 1.0, 0.9), "slot_pos": V.call(0, 0.08, -0.115), "slot_rot": V.call(90, 0, 0),
			"events": [[0.5, "new"], [1.0, "seat"], [1.05, "hide"]]},
		"parts": {"Barrel": {"box": [V.call(-0.08, 0.0, -0.32), V.call(0.08, 0.2, -0.12)], "pivot": V.call(0, 0.06, -0.12)}},
		"part_keys": {"reload": {"Barrel": [[0.1, Z], [0.3, V.call(-90, 0, 0)], [1.15, V.call(-90, 0, 0)], [1.22, Z]]}},
	},
	# ---------------------------------------------------------------- Halo: Needler
	"needler": {
		"based_on": "Halo needler: rolled over to load a fresh needle cluster into the top, jittery rapid fire, and the Halo CE / Reach melee that swipes with the needles.",
		"keys": {
			"draw": [[0.0, V.call(0.03, -0.3, 0.05), V.call(-40, 5, 30)], [0.3, V.call(0, 0.01, 0), V.call(3, 0, -4)], [0.45, Z, Z]],
			"fire": [[0.0, Z, Z], [0.025, V.call(0, 0.004, 0.025), V.call(2, 0.8, 0.5)], [0.1, Z, Z]],
			"reload": [[0.0, Z, Z], [0.3, V.call(-0.05, 0.02, 0.03), V.call(15, 10, 48)], [0.85, V.call(-0.05, 0.02, 0.03), V.call(15, 10, 48)],
				[0.95, V.call(-0.05, 0, 0.03), V.call(10, 10, 44)], [1.05, V.call(-0.05, 0.02, 0.03), V.call(15, 10, 48)],
				[1.4, Z, V.call(-4, 0, 0)], [1.6, Z, Z]],
			"melee": [[0.0, Z, Z], [0.08, V.call(0.08, 0.04, 0.04), V.call(15, -20, -35)], [0.18, V.call(-0.12, 0, -0.2), V.call(-5, 35, 40)], [0.42, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(-0.0186, -0.0155, 0.0062), 0.0], [0.25, V.call(-0.12, -0.28, 0.08), 1.0], [0.6, V.call(-0.04, 0.12, 0.05), 1.0],
				[0.9, V.call(0, 0.09, 0), 1.0], [1.0, V.call(0, 0.06, -0.01), 1.0], [1.2, V.call(-0.06, 0.1, 0.06), 1.0],
				[1.5, V.call(-0.0186, -0.0155, 0.0062), 0.0]],
		},
		"mag": {"kind": "mag", "shape": "cyl", "size": V.call(0.006, 0.09, 0), "count": 3, "color": Color(1.0, 0.3, 0.9), "slot_pos": V.call(0, 0.08, 0), "slot_rot": V.call(-30, 0, 0),
			"events": [[0.3, "new"], [0.95, "seat"], [1.05, "hide"]]},
	},
	# ---------------------------------------------------------------- Gears of War: Lancer
	"lancer": {
		"based_on": "Gears of War Lancer: tipped right, mag dropped, fresh mag from the belt and slapped home, then the charging handle racked. Swung in from the right on draw. (The chainsaw keeps its built-in keys.) The magazine is cut out of the model.",
		"keys": {
			"draw": [[0.0, V.call(0.22, -0.25, 0.08), V.call(-15, -55, -35)], [0.28, V.call(0.02, 0.01, 0.01), V.call(4, -4, -4)], [0.45, Z, Z]],
			"fire": [[0.0, Z, Z], [0.03, V.call(0, 0.006, 0.035), V.call(2.5, -0.5, 0.5)], [0.09, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(-0.05, -0.04, 0.08), V.call(-10, -8, -35)], [0.5, V.call(-0.05, -0.06, 0.08), V.call(-12, -8, -37)],
				[1.05, V.call(-0.05, -0.04, 0.08), V.call(-10, -8, -35)], [1.15, V.call(-0.05, -0.02, 0.08), V.call(-8, -8, -33)],
				[1.25, V.call(-0.05, -0.04, 0.08), V.call(-10, -8, -35)], [1.5, V.call(-0.02, -0.02, 0.1), V.call(-2, -4, -12)],
				[1.65, V.call(-0.02, -0.02, 0.13), V.call(-1, -4, -12)], [2.0, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.085, -0.3825), 0.0], [0.2, V.call(0, -0.07, -0.18), 1.0], [0.5, V.call(-0.1, -0.35, 0.05), 1.0],
				[0.85, V.call(-0.03, -0.15, -0.18), 1.0], [1.1, V.call(0, -0.06, -0.18), 1.0], [1.3, V.call(0.04, 0.08, -0.15), 1.0],
				[1.6, V.call(0.05, 0.08, -0.04), 1.0], [1.9, V.call(0, 0.085, -0.3825), 0.0]],
		},
		"mag": {"kind": "mag", "part": "Mag", "events": [[0.2, "grab"], [0.35, "drop"], [0.6, "new"], [1.1, "seat"]]},
		"parts": {"Mag": {"box": [V.call(-0.1, -0.2, -0.27), V.call(0.1, -0.004, -0.125)]}},
	},
	# ---------------------------------------------------------------- Ghostbusters: Proton Pack
	"proton_pack": {
		"based_on": "Ghostbusters: The Video Game: the pack overheats and has to be vented, so reload is the vent (thrower raised, shuddering). Fire is a light wrangling wobble on the stream.",
		"keys": {
			"draw": [[0.0, V.call(0.2, -0.35, 0.25), V.call(-20, -60, -20)], [0.3, V.call(0.01, 0, 0), V.call(2, 0, 0)], [0.45, Z, Z]],
			"fire": [[0.0, Z, Z], [0.02, V.call(0.002, 0.003, 0.01), V.call(0.6, 0.4, 0)], [0.045, Z, Z]],
			"reload": [[0.0, Z, Z], [0.3, V.call(-0.03, 0.06, -0.03), V.call(22, 6, 14)], [0.45, V.call(-0.026, 0.064, -0.03), V.call(23.5, 6, 15)], [0.60, V.call(-0.034, 0.056, -0.03), V.call(20.5, 6, 13)],
				[0.75, V.call(-0.026, 0.064, -0.03), V.call(23.5, 6, 15)], [0.90, V.call(-0.034, 0.056, -0.03), V.call(20.5, 6, 13)], [1.05, V.call(-0.026, 0.064, -0.03), V.call(23.5, 6, 15)], [1.20, V.call(-0.034, 0.056, -0.03), V.call(20.5, 6, 13)],
				[1.35, V.call(-0.026, 0.064, -0.03), V.call(23.5, 6, 15)], [1.5, V.call(-0.03, 0.06, -0.03), V.call(22, 6, 14)], [2.0, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Unreal Tournament: Flak Cannon
	"flak_cannon": {
		"based_on": "Unreal Tournament (99) flak cannon: big shove on the shot. Reload charges it: the left hand drags the front section back along its pistons and shoves it home, twice (UT loads a shell per shot, so the full reload is partly basic).",
		"basic": ["reload"],
		"keys": {
			"draw": [[0.0, V.call(-0.1, -0.35, 0.05), V.call(-30, 30, 40)], [0.35, V.call(0, 0.01, 0), V.call(2, 0, 0)], [0.5, Z, Z]],
			"fire": [[0.0, Z, Z], [0.05, V.call(0, 0.02, 0.09), V.call(9, 0, 0)], [0.18, V.call(0, 0.005, 0.03), V.call(2, 0, 0)], [0.5, Z, Z]],
			"reload": [[0.0, Z, Z], [0.2, V.call(-0.03, 0.02, 0.03), V.call(4, 8, 14)], [1.2, V.call(-0.03, 0.02, 0.03), V.call(4, 8, 14)], [1.5, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.11, -0.2), 0.0], [0.2, V.call(0, 0.14, -0.2), 1.0], [0.45, V.call(0, 0.14, -0.13), 1.0], [0.65, V.call(0, 0.14, -0.2), 1.0],
				[0.9, V.call(0, 0.14, -0.13), 1.0], [1.1, V.call(0, 0.14, -0.2), 1.0], [1.35, V.call(0, 0.11, -0.2), 0.0]],
		},
		"parts": {"Front": {"islands": [V.call(-0.1, 0.09, -0.31), V.call(0.1, 0.23, -0.055)]}},
		"part_keys": {"reload": {"Front": [[0.2, Z, Z], [0.45, V.call(0, 0, 0.07), Z], [0.65, Z, Z], [0.9, V.call(0, 0, 0.07), Z], [1.1, Z, Z]]}},
	},
	# ---------------------------------------------------------------- Counter-Strike: AWP
	"awp": {
		"based_on": "Counter-Strike AWP: kick, then the rifle cants while the bolt is worked (timed to the bolt sound at 0.5 s). Reload: mag out the bottom, new mag, bolt. Deploy ends on a bolt tug.",
		"keys": {
			"draw": [[0.0, V.call(0.04, -0.3, 0.08), V.call(-40, 10, -10)], [0.35, V.call(0, 0, 0.03), V.call(1, 0, 8)], [0.55, V.call(0, 0, 0.06), V.call(1, 0, 9)], [0.7, Z, Z]],
			"fire": [[0.0, Z, Z], [0.05, V.call(0, 0.02, 0.1), V.call(10, 0, 0)], [0.3, V.call(0, 0, 0.02), V.call(1, 0, 0)],
				[0.45, V.call(-0.01, -0.02, 0.03), V.call(-3, 0, 14)], [0.55, V.call(-0.01, -0.02, 0.06), V.call(-3, 0, 15)],
				[0.68, V.call(-0.01, -0.02, 0.03), V.call(-3, 0, 14)], [0.95, Z, Z]],
			"reload": [[0.0, Z, Z], [0.3, V.call(-0.04, -0.04, 0.06), V.call(-8, -6, -25)], [0.6, V.call(-0.04, -0.06, 0.06), V.call(-9, -6, -26)],
				[1.3, V.call(-0.04, -0.04, 0.06), V.call(-8, -6, -25)], [1.4, V.call(-0.04, -0.02, 0.06), V.call(-6, -6, -23)],
				[1.6, V.call(-0.04, -0.04, 0.06), V.call(-8, -6, -25)], [1.9, V.call(-0.01, -0.02, 0.03), V.call(-3, 0, 14)],
				[2.05, V.call(-0.01, -0.02, 0.07), V.call(-3, 0, 15)], [2.2, V.call(-0.01, -0.02, 0.03), V.call(-3, 0, 14)], [2.6, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.03, -0.39), 0.0], [0.25, V.call(0, -0.08, -0.1), 1.0], [0.6, V.call(-0.1, -0.35, 0.05), 1.0],
				[1.0, V.call(-0.02, -0.15, -0.1), 1.0], [1.35, V.call(0, -0.06, -0.1), 1.0], [1.7, V.call(0, 0.03, -0.39), 0.0]],
		},
		"mag": {"kind": "mag", "shape": "box", "size": V.call(0.03, 0.09, 0.06), "color": Color(0.15, 0.15, 0.15), "slot_pos": V.call(0, -0.08, -0.09),
			"events": [[0.25, "grab"], [0.45, "drop"], [0.7, "new"], [1.35, "seat"], [1.5, "hide"]]},
	},
	# ---------------------------------------------------------------- GoldenEye 007: Golden Gun
	"golden_gun": {
		"based_on": "GoldenEye 007 / the film: the single-shot Golden Gun loads through the hinged hatch at the back: hatch flips open, casing out, one gold round in, hatch shut. Sharp N64-style snap on the shot; no ADS.",
		"keys": {
			"draw": [[0.0, V.call(0, -0.32, 0.05), V.call(-30, 0, 0)], [0.3, Z, Z]],
			"fire": [[0.0, Z, Z], [0.03, V.call(0, 0.02, 0.04), V.call(12, 0, 0)], [0.2, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(-0.08, 0.05, 0), V.call(20, 15, 10)], [0.9, V.call(-0.08, 0.05, 0), V.call(20, 15, 10)],
				[1.0, V.call(-0.08, 0.04, 0), V.call(17, 15, 10)], [1.4, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(-0.03, -0.02, 0), 0.0], [0.3, V.call(-0.12, -0.25, 0.08), 1.0], [0.6, V.call(0, 0.075, 0.1), 1.0],
				[0.75, V.call(0, 0.07, 0.055), 1.0], [0.85, V.call(0, 0.095, 0.075), 1.0], [1.15, V.call(-0.03, -0.02, 0), 0.0]],
		},
		"mag": {"kind": "break", "shape": "cyl", "size": V.call(0.005, 0.03, 0), "color": Color(1.0, 0.8, 0.2), "slot_pos": V.call(0, 0.07, 0.045), "slot_rot": V.call(90, 0, 0),
			"events": [[0.22, "eject"], [0.4, "new"], [0.75, "seat"], [0.8, "hide"]]},
		"parts": {"Hatch": {"box": [V.call(-0.02, 0.04, 0.049), V.call(0.02, 0.11, 0.1)], "pivot": V.call(0, 0.05, 0.05)}},
		"part_keys": {"reload": {"Hatch": [[0.1, Z], [0.2, V.call(58, 0, 0)], [0.78, V.call(58, 0, 0)], [0.88, Z]]}},
		"bone_rest": {"part:Hatch": {"pos": Z, "rot": V.call(-43, 0, 0)}},
	},
	# ---------------------------------------------------------------- Quake II: Railgun
	"railgun": {
		"based_on": "Quake II railgun: hard straight recoil with a slow recovery while it cycles. Quake II has no reload animation, so the slug-pack swap is basic. No ADS.",
		"basic": ["reload"],
		"keys": {
			"draw": _rise(Vector3(0, -0.3, 0.05), Vector3(-25, 0, 0), 0.45),
			"fire": [[0.0, Z, Z], [0.05, V.call(0, 0.01, 0.12), V.call(5, 0, 0)], [0.35, V.call(0, 0.004, 0.07), V.call(2, 0, 0)],
				[0.5, V.call(0.002, 0.004, 0.07), V.call(2, 0, 0.5)], [0.65, V.call(-0.002, 0.004, 0.06), V.call(2, 0, -0.5)], [1.1, Z, Z]],
			"reload": [[0.0, Z, Z], [0.3, V.call(0.02, 0.06, 0.05), V.call(8, -6, 28)], [1.2, V.call(0.02, 0.06, 0.05), V.call(8, -6, 28)],
				[1.3, V.call(0.02, 0.07, 0.05), V.call(10, -6, 28)], [1.6, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.03, -0.35), 0.0], [0.3, V.call(0, -0.08, -0.15), 1.0], [0.55, V.call(-0.1, -0.3, 0.05), 1.0],
				[0.9, V.call(-0.03, -0.15, -0.15), 1.0], [1.05, V.call(0, -0.07, -0.15), 1.0], [1.15, V.call(0, -0.05, -0.15), 1.0], [1.45, V.call(0, 0.03, -0.35), 0.0]],
		},
		"mag": {"kind": "mag", "shape": "box", "size": V.call(0.04, 0.05, 0.1), "color": Color(0.3, 0.35, 0.4), "slot_pos": V.call(0, -0.06, -0.15),
			"events": [[0.3, "grab"], [0.45, "drop"], [0.75, "new"], [1.05, "seat"], [1.2, "hide"]]},
	},
	# ---------------------------------------------------------------- Doom: Super Shotgun
	"super_shotgun": {
		"based_on": "DOOM (2016) / Eternal super shotgun: pulled up and snapped open, the barrels hinge down, each spent shell pops out and a fresh one goes in (only the ones you fired), flicked shut. Huge kick. No ADS.",
		"keys": {
			"draw": _rise(Vector3(0, -0.32, 0.05), Vector3(-20, 0, 0)),
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.04, 0.14), V.call(20, 0, -3)], [0.35, V.call(0, 0.005, 0.02), V.call(2, 0, 0)], [0.5, Z, Z]],
			"reload": [[0.0, Z, Z], [0.1, V.call(0, 0.03, 0.04), V.call(10, 0, 4)], [0.2, V.call(-0.04, 0.15, 0.07), V.call(-4, 8, 16)],
				[0.5, V.call(-0.05, 0.15, 0.08), V.call(-5, 10, 20)], [0.6, V.call(-0.05, 0.14, 0.08), V.call(-6, 10, 20)],
				[1.08, V.call(-0.05, 0.15, 0.08), V.call(-5, 10, 20)], [1.15, V.call(0, 0.06, 0.03), V.call(14, 0, 0)], [1.4, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.01, -0.33), 0.0], [0.3, V.call(-0.08, -0.2, 0), 1.0], [0.45, V.call(-0.01, 0.07, -0.08), 1.0], [0.55, V.call(0.02, 0.05, -0.1), 1.0],
				[0.66, V.call(-0.08, -0.2, 0), 1.0], [0.82, V.call(-0.04, 0.07, -0.08), 1.0], [0.93, V.call(-0.02, 0.05, -0.1), 1.0],
				[1.05, V.call(0, 0.01, -0.33), 0.4], [1.15, V.call(0, 0.01, -0.33), 0.0]],
		},
		"mag": {"kind": "break", "parts": ["Shell1", "Shell2"], "rounds": [0.3, 0.66, 1.0],
			"events": [[0.31, "eject", 1], [0.34, "new", 1], [0.55, "seat", 1], [0.67, "eject", 0], [0.7, "new", 0], [0.93, "seat", 0]]},
		"parts": {
			"Shell1": {"islands": [V.call(-0.04, 0.035, -0.135), V.call(0.0, 0.075, -0.055)], "parent": "Barrels"},
			"Shell2": {"islands": [V.call(0.005, 0.035, -0.135), V.call(0.04, 0.075, -0.055)], "parent": "Barrels"},
			"Barrels": {"islands": [V.call(-0.06, 0.0, -0.84), V.call(0.06, 0.095, -0.06)], "pivot": V.call(0, 0.028, -0.068)},
		},
		"part_keys": {"reload": {"Barrels": [[0.12, Z], [0.2, V.call(-38, 0, 0)], [1.08, V.call(-38, 0, 0)], [1.15, Z]]}},
	},
	# ---------------------------------------------------------------- Men in Black: Noisy Cricket
	"noisy_cricket": {
		"based_on": "Men in Black (1997): the Noisy Cricket's recoil throws Agent J off his feet, so the shot flings the gun and arm up and back.",
		"keys": {
			"draw": _rise(Vector3(0.02, -0.25, 0.05), Vector3(-35, 0, 0), 0.35),
			"fire": [[0.0, Z, Z], [0.05, V.call(0.05, 0.16, 0.12), V.call(65, -10, -15)], [0.35, V.call(0.04, 0.09, 0.08), V.call(38, -6, -10)],
				[0.8, V.call(0, 0.01, 0.02), V.call(3, 0, 0)], [1.0, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Quake: Rocket Launcher
	"rocket_launcher": {
		"based_on": "Quake II rocket launcher: dead-centre, shoved back on each rocket. It holds 4: one in the tube and 3 on the side rack. After each shot the rightmost rack rocket feeds into the tube and the rack slides right. The reload loads only the rockets you fired, the model's own rocket each time: into the tube when it's empty, then onto the rack from the right (Quake has no reload animation, so this is basic). No ADS.",
		"basic": ["reload"],
		"keys": {
			"draw": _rise(Vector3(0, -0.32, 0.05), Vector3(-20, 0, 0)),
			"fire": [[0.0, Z, Z], [0.05, V.call(0, 0.03, 0.12), V.call(8, 0, 0)], [0.4, V.call(0, 0.005, 0.02), V.call(1, 0, 0)], [0.6, Z, Z]],
			"reload": [[0.0, Z, Z], [0.3, V.call(0.1, 0.12, 0.02), V.call(8, -40, -10)], [2.15, V.call(0.1, 0.12, 0.02), V.call(8, -40, -10)], [2.4, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.06, -0.32), 0.0], [0.35, V.call(-0.14, -0.3, 0.1), 1.0], [0.57, V.call(-0.0300, 0.150, 0.210), 1.0], [0.70, V.call(0.0000, 0.130, 0.080), 1.0], [0.80, V.call(-0.14, -0.3, 0.1), 1.0],
				[1.02, V.call(-0.0495, 0.172, 0.099), 1.0], [1.15, V.call(-0.0195, 0.152, -0.031), 1.0], [1.25, V.call(-0.14, -0.3, 0.1), 1.0], [1.47, V.call(-0.0965, 0.172, 0.099), 1.0],
				[1.60, V.call(-0.0665, 0.152, -0.031), 1.0], [1.70, V.call(-0.14, -0.3, 0.1), 1.0], [1.92, V.call(-0.1435, 0.172, 0.099), 1.0], [2.05, V.call(-0.1135, 0.152, -0.031), 1.0], [2.25, V.call(0, 0.06, -0.32), 0.0]],
		},
		"mag": {"kind": "rocket", "prop_part": "Rocket1", "rounds": [0.35, 0.8, 1.25, 1.7, 2.15],
			"slots": [V.call(0.0000, 0.1300, 0.080), V.call(-0.0195, 0.1525, -0.031), V.call(-0.0665, 0.1525, -0.031), V.call(-0.1135, 0.1525, -0.031)],
			"events": [[0.38, "new"], [0.70, "seat", 0], [0.72, "hide"], [0.83, "new"], [1.15, "seat", 1], [1.17, "hide"], [1.28, "new"], [1.60, "seat", 2], [1.62, "hide"], [1.73, "new"], [2.05, "seat", 3], [2.07, "hide"]]},
		"parts": {
			"Rack": {"group": true, "pivot": V.call(-0.0665, 0.15, -0.03)},
			"Rocket1": {"box": [V.call(-0.1370, 0.125, -0.125), V.call(-0.0900, 0.18, 0.06)], "parent": "Rack", "mirror_y": "center", "two_sided": true},
			"Rocket2": {"box": [V.call(-0.0900, 0.125, -0.125), V.call(-0.0430, 0.18, 0.06)], "parent": "Rack", "mirror_y": "center", "two_sided": true},
			"Rocket3": {"box": [V.call(-0.0430, 0.125, -0.125), V.call(0.0040, 0.18, 0.06)], "parent": "Rack", "mirror_y": "center", "two_sided": true},
		},
		"ammo_parts": ["", "Rocket3", "Rocket2", "Rocket1"],
		"part_keys": {"fire": {"Rack": [[0.0, V.call(-0.047, 0, 0), Z], [0.15, V.call(-0.047, 0, 0), Z], [0.4, Z, Z]]}},
	},
	# ---------------------------------------------------------------- Doom: BFG 9000
	"bfg": {
		"based_on": "DOOM BFG 9000: slow heavy raise and a big shove when the ball leaves (the wind-up keeps its built-in charge keys). DOOM has no BFG reload animation, so the cell swap is basic. No ADS.",
		"basic": ["reload"],
		"keys": {
			"draw": _rise(Vector3(0, -0.35, 0.05), Vector3(-15, 0, 0), 0.6),
			"fire": [[0.0, Z, Z], [0.06, V.call(0, 0.04, 0.15), V.call(12, 0, 0)], [0.5, V.call(0, 0.01, 0.03), V.call(2, 0, 0)], [0.8, Z, Z]],
			"reload": [[0.0, Z, Z], [0.3, V.call(-0.03, 0.04, 0.04), V.call(-4, 6, -20)], [1.25, V.call(-0.03, 0.04, 0.04), V.call(-4, 6, -20)],
				[1.32, V.call(-0.03, 0.03, 0.04), V.call(-5, 6, -21)], [1.6, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.0288, -0.288), 0.0], [0.3, V.call(-0.09, 0.02, -0.1), 1.0], [0.6, V.call(-0.15, -0.3, 0.05), 1.0],
				[1.0, V.call(-0.12, 0.02, -0.1), 1.0], [1.15, V.call(-0.09, 0.02, -0.1), 1.0], [1.5, V.call(0, 0.0288, -0.288), 0.0]],
		},
		"mag": {"kind": "battery", "shape": "box", "size": V.call(0.05, 0.06, 0.09), "color": Color(0.3, 0.7, 1.0), "slot_pos": V.call(-0.08, 0.02, -0.1),
			"events": [[0.3, "grab"], [0.5, "drop"], [0.75, "new"], [1.15, "seat"], [1.3, "hide"]]},
	},
	# ---------------------------------------------------------------- Harry Potter: Elder Wand
	"wand": {
		"based_on": "Harry Potter: the 'swish and flick' spell gesture on cast; the wand slides out of the sleeve on draw.",
		"keys": {
			"draw": [[0.0, V.call(0.02, -0.1, 0.2), V.call(-10, 0, 0)], [0.25, V.call(0, 0, -0.02), Z], [0.35, Z, Z]],
			"fire": [[0.0, Z, Z], [0.06, V.call(0.03, 0.03, 0.03), V.call(15, -15, -10)], [0.12, V.call(-0.02, 0.05, 0), V.call(25, 10, 10)],
				[0.18, V.call(-0.01, -0.01, -0.08), V.call(-20, 5, 5)], [0.45, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Half-Life 2: Gravity Gun
	"gravity_gun": {
		"based_on": "Half-Life 2 gravity gun: rolls up into view on deploy; the punt kicks it hard back and up.",
		"keys": {
			"draw": [[0.0, V.call(0.05, -0.3, 0.05), V.call(-35, 5, -15)], [0.35, V.call(0, 0.005, 0), V.call(1, 0, 0)], [0.5, Z, Z]],
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.02, 0.1), V.call(8, 0, 0)], [0.35, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Portal: Portal Gun
	"portal_gun": {
		"based_on": "Portal: a short forward-and-up push on each shot with a little settle; Portal has no deploy, so the draw is a basic raise.",
		"basic": ["draw"],
		"keys": {
			"draw": _rise(Vector3(0.04, -0.3, 0.05), Vector3(-30, 0, -10), 0.45),
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.012, 0.06), V.call(6, 0, 0)], [0.12, V.call(0, 0, -0.01), V.call(-1, 0, 0)], [0.3, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Mega Man: Mega Buster
	"mega_buster": {
		"based_on": "Mega Man: the buster arm punches forward on every shot; the draw is his teleport-in drop and bounce. (Charging keeps its built-in shake.)",
		"keys": {
			"draw": [[0.0, V.call(0, 0.4, 0), Z], [0.2, V.call(0, -0.03, 0), Z], [0.28, V.call(0, 0.01, 0), Z], [0.36, Z, Z]],
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0, -0.06), Z], [0.14, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Super Mario Bros.: Fire Flower
	"fire_flower": {
		"based_on": "Super Mario Bros.: the power-up pops up with a bounce, like it sprouting from a block. (The throw keeps its built-in flick.)",
		"keys": {
			"draw": [[0.0, V.call(0, -0.2, 0), Z], [0.18, V.call(0, 0.03, 0), Z], [0.26, V.call(0, -0.01, 0), Z], [0.34, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Minecraft: Bow
	"bow": {
		"based_on": "Minecraft bow: the item rises into the hand, is pulled in toward the camera while drawing and trembles at tension.",
		"keys": {
			"draw": [[0.0, V.call(0, -0.25, 0), Z], [0.2, Z, Z]],
			"charge_hold": [[0.0, V.call(-0.05, 0.07, 0.12), V.call(4, -6, 14)], [0.05, V.call(-0.047, 0.072, 0.12), V.call(4.6, -6, 14.4)],
				[0.1, V.call(-0.053, 0.068, 0.12), V.call(3.4, -6, 13.6)], [0.15, V.call(-0.05, 0.07, 0.12), V.call(4, -6, 14)]],
		},
	},
	}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var force := args.has("--force")
	var only := Array(args).filter(func(a): return not String(a).begins_with("--"))
	var A := anims()
	var wrote := 0
	for id in A:
		if not only.is_empty() and not only.has(id):
			continue
		var path: String = DIR + id + ".tres"
		var p: WeaponAnimProfile = null
		if ResourceLoader.exists(path):
			p = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as WeaponAnimProfile
		if p == null:
			p = WeaponAnimProfile.new()
		var e: Dictionary = A[id]
		var done := []
		var kept := []
		for act in e["keys"]:
			if not force and not (p.fp_keys.get(act, []) as Array).is_empty():
				kept.append(act)
				continue
			var keys := []
			for r in e["keys"][act]:
				keys.append({"t": float(r[0]), "pos": r[1], "rot": r[2]})
			for pn in e.get("part_keys", {}).get(act, {}):
				for r in e["part_keys"][act][pn]:
					# [t, rot] or [t, pos, rot]
					var pp: Vector3 = r[1] if r.size() > 2 else Z
					keys.append({"t": float(r[0]), "bones": {"part:" + String(pn): {"pos": pp, "rot": r[r.size() - 1]}}})
			p.fp_keys[act] = keys
			var left: Array = e.get("left", {}).get(act, [])
			if left.is_empty():
				p.fp_left.erase(act)
			else:
				var lk := []
				for r in left:
					lk.append({"t": float(r[0]), "pos": r[1], "w": float(r[2])})
				p.fp_left[act] = lk
			done.append(act)
		if e.has("parts"):
			if force or p.fp_parts.is_empty():
				p.fp_parts = (e["parts"] as Dictionary).duplicate(true)
				done.append("parts")
			else:
				kept.append("parts")
		if e.has("ammo_parts") and (force or p.fp_ammo_parts.is_empty()):
			p.fp_ammo_parts = (e["ammo_parts"] as Array).duplicate()
		if e.has("bone_rest"):
			for b in e["bone_rest"]:
				if force or not p.fp_bone_rest.has(b):
					p.fp_bone_rest[b] = (e["bone_rest"][b] as Dictionary).duplicate()
		if force and not e.has("mag"):
			p.fp_mag = {}
		if e.has("mag"):
			if force or p.fp_mag.is_empty():
				p.fp_mag = (e["mag"] as Dictionary).duplicate(true)
				p.fp_mag["action"] = p.fp_mag.get("action", "reload")
				done.append("mag")
			else:
				kept.append("mag")
		var err := ResourceSaver.save(p, path)
		wrote += 1
		print("%s %s: %s%s   [%s]" % ["saved" if err == OK else "FAILED", id, ", ".join(done),
			("  (kept your " + ", ".join(kept) + ")") if not kept.is_empty() else "", e["based_on"]])
	print("game_anims: %d profiles" % wrote)
	quit()
