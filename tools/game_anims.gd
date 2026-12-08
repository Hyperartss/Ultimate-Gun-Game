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

static func anims() -> Dictionary:
	var V := func(x: float, y: float, z: float) -> Vector3: return Vector3(x, y, z)
	return {
	# ---------------------------------------------------------------- Aliens: M41A Pulse Rifle
	"pulse_rifle": {
		"based_on": "Aliens vs. Predator (2010) marine M41A: canted mag swap from under the receiver, slap, then a tug on the bolt. Fast stuttering full-auto kick.",
		"keys": {
			"draw": [[0.0, V.call(0.12, -0.3, 0.08), V.call(-35, -25, -25)], [0.3, V.call(0, 0.01, 0), V.call(2, 0, 0)], [0.45, Z, Z]],
			"fire": [[0.0, Z, Z], [0.03, V.call(0, 0.004, 0.03), V.call(2.5, 0.3, 0)], [0.07, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(-0.04, -0.03, 0.04), V.call(-6, 8, -32)],
				[0.55, V.call(-0.04, -0.05, 0.04), V.call(-7, 8, -33)], [0.9, V.call(-0.04, -0.03, 0.04), V.call(-6, 8, -32)],
				[0.97, V.call(-0.04, -0.01, 0.04), V.call(-4, 8, -30)], [1.05, V.call(-0.04, -0.03, 0.04), V.call(-6, 8, -32)],
				[1.3, V.call(0, -0.02, 0.04), V.call(3, 0, -8)], [1.4, V.call(0, -0.02, 0.08), V.call(4, 0, -8)], [1.6, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0, -0.27), 0.0], [0.2, V.call(0, -0.08, -0.12), 1.0], [0.55, V.call(-0.08, -0.35, 0.05), 1.0],
				[0.8, V.call(0, -0.14, -0.12), 1.0], [0.97, V.call(0, -0.07, -0.12), 1.0], [1.15, V.call(-0.05, 0.04, -0.15), 1.0],
				[1.35, V.call(-0.05, 0.04, -0.05), 1.0], [1.55, V.call(0, 0, -0.27), 0.0]],
		},
	},
	# ---------------------------------------------------------------- Duck Hunt: Zapper
	"zapper": {
		"based_on": "basic - Duck Hunt is a light-gun game with no on-screen gun. Trigger snap on fire; reload is a cowboy barrel-up check.",
		"basic": ["draw", "fire", "reload"],
		"keys": {
			"draw": _rise(Vector3(0.03, -0.28, 0.05), Vector3(-40, 0, -8)),
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.01, 0.02), V.call(6, 0, 0)], [0.18, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(0.02, 0.08, 0.06), V.call(55, 0, -15)], [0.7, V.call(0.02, 0.08, 0.06), V.call(55, 0, -15)],
				[0.95, V.call(0, -0.02, 0), V.call(-6, 0, 0)], [1.2, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Star Wars: DL-44
	"dl44": {
		"based_on": "Star Wars Battlefront: blasters overheat instead of reloading, so reload is a cooldown vent (raised, canted, shaken). Draw is Han's fast hip draw.",
		"keys": {
			"draw": [[0.0, V.call(0.1, -0.35, 0.1), V.call(-70, -10, -20)], [0.16, V.call(0, 0.02, -0.01), V.call(6, 0, 0)], [0.3, Z, Z]],
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.012, 0.05), V.call(9, 0, -2)], [0.25, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(0.03, 0.04, 0.04), V.call(30, -10, -35)], [0.4, V.call(0.035, 0.045, 0.04), V.call(32, -12, -38)],
				[0.55, V.call(0.025, 0.04, 0.04), V.call(28, -8, -32)], [0.7, V.call(0.035, 0.045, 0.04), V.call(32, -12, -38)],
				[0.85, V.call(0.03, 0.04, 0.04), V.call(30, -10, -35)], [1.2, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(-0.03, -0.025, 0.01), 0.0], [0.2, V.call(-0.15, -0.3, 0.1), 1.0], [1.0, V.call(-0.15, -0.3, 0.1), 1.0],
				[1.2, V.call(-0.03, -0.025, 0.01), 0.0]],
		},
	},
	# ---------------------------------------------------------------- Call of Duty Zombies: Ray Gun
	"ray_gun": {
		"based_on": "CoD Zombies Ray Gun: tip it up, flip the top open, pull the spent battery, seat a fresh one and snap the top shut. Heavy pistol kick.",
		"keys": {
			"draw": [[0.0, V.call(0.04, -0.28, 0.06), V.call(-45, 8, -10)], [0.32, V.call(0, 0.005, 0), V.call(2, 0, 0)], [0.42, Z, Z]],
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.015, 0.06), V.call(11, 0, -3)], [0.3, Z, Z]],
			"reload": [[0.0, Z, Z], [0.3, V.call(-0.06, 0.03, 0.04), V.call(35, 12, 22)], [0.5, V.call(-0.06, 0.04, 0.04), V.call(37, 12, 24)],
				[1.2, V.call(-0.06, 0.03, 0.04), V.call(35, 12, 22)], [1.35, V.call(-0.06, 0.025, 0.04), V.call(33, 12, 20)],
				[1.45, V.call(-0.05, -0.01, 0.03), V.call(10, 8, 10)], [1.5, V.call(-0.05, 0, 0.03), V.call(14, 8, 12)], [1.8, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(-0.03, -0.025, 0.01), 0.0], [0.3, V.call(0, 0.08, -0.1), 1.0], [0.5, V.call(-0.08, 0.14, 0), 1.0],
				[0.75, V.call(-0.15, -0.3, 0.05), 1.0], [1.0, V.call(-0.06, 0.15, -0.05), 1.0], [1.25, V.call(0, 0.08, -0.1), 1.0],
				[1.4, V.call(0, 0.11, -0.12), 1.0], [1.5, V.call(0, 0.07, -0.12), 1.0], [1.75, V.call(-0.03, -0.025, 0.01), 0.0]],
		},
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
	},
	# ---------------------------------------------------------------- Gears of War: Lancer
	"lancer": {
		"based_on": "Gears of War Lancer: tipped right, mag dropped, fresh mag from the belt and slapped home, then the charging handle racked. Swung in from the right on draw. (The chainsaw keeps its built-in keys.)",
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
		"based_on": "Unreal Tournament (99) flak cannon: big shove on the shot; reload works the loader on top twice. UT loads a shell per shot, so the full reload is partly a placeholder.",
		"basic": ["reload"],
		"keys": {
			"draw": [[0.0, V.call(-0.1, -0.35, 0.05), V.call(-30, 30, 40)], [0.35, V.call(0, 0.01, 0), V.call(2, 0, 0)], [0.5, Z, Z]],
			"fire": [[0.0, Z, Z], [0.05, V.call(0, 0.02, 0.09), V.call(9, 0, 0)], [0.18, V.call(0, 0.005, 0.03), V.call(2, 0, 0)], [0.5, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(-0.03, 0, 0.05), V.call(4, 6, 18)], [0.55, V.call(-0.03, 0, 0.07), V.call(3, 6, 17)],
				[0.75, V.call(-0.03, 0, 0.04), V.call(5, 6, 18)], [1.0, V.call(-0.03, 0, 0.07), V.call(3, 6, 17)],
				[1.2, V.call(-0.03, 0, 0.04), V.call(5, 6, 18)], [1.6, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.11, -0.2), 0.0], [0.25, V.call(0.05, 0.15, -0.12), 1.0], [0.55, V.call(0.05, 0.15, 0.02), 1.0],
				[0.75, V.call(0.05, 0.15, -0.12), 1.0], [1.0, V.call(0.05, 0.15, 0.02), 1.0], [1.2, V.call(0.05, 0.15, -0.12), 1.0],
				[1.5, V.call(0, 0.11, -0.2), 0.0]],
		},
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
	},
	# ---------------------------------------------------------------- GoldenEye 007: Golden Gun
	"golden_gun": {
		"based_on": "GoldenEye 007 (N64): reloads drop the gun off the bottom of the screen and bring it back; sharp snap on the shot.",
		"keys": {
			"draw": [[0.0, V.call(0, -0.32, 0.05), V.call(-30, 0, 0)], [0.3, Z, Z]],
			"fire": [[0.0, Z, Z], [0.03, V.call(0, 0.02, 0.04), V.call(12, 0, 0)], [0.2, Z, Z]],
			"reload": [[0.0, Z, Z], [0.25, V.call(0, -0.32, 0.05), V.call(-30, 0, 0)], [0.95, V.call(0, -0.32, 0.05), V.call(-30, 0, 0)], [1.2, Z, Z]],
		},
	},
	# ---------------------------------------------------------------- Quake II: Railgun
	"railgun": {
		"based_on": "Quake II railgun: hard straight recoil with a slow recovery while it cycles. Quake II has no reload, so reload is a basic weapon-switch dip.",
		"basic": ["reload"],
		"keys": {
			"draw": _rise(Vector3(0, -0.3, 0.05), Vector3(-25, 0, 0), 0.45),
			"fire": [[0.0, Z, Z], [0.05, V.call(0, 0.01, 0.12), V.call(5, 0, 0)], [0.35, V.call(0, 0.004, 0.07), V.call(2, 0, 0)],
				[0.5, V.call(0.002, 0.004, 0.07), V.call(2, 0, 0.5)], [0.65, V.call(-0.002, 0.004, 0.06), V.call(2, 0, -0.5)], [1.1, Z, Z]],
			"reload": _dip(1.0),
		},
	},
	# ---------------------------------------------------------------- Doom: Super Shotgun
	"super_shotgun": {
		"based_on": "DOOM (2016) / Eternal super shotgun: pulled up and snapped open, two shells in, flicked up to close. Timed to the open / load / close sounds (0, 40, 80 percent of the reload). Huge kick.",
		"keys": {
			"draw": _rise(Vector3(0, -0.32, 0.05), Vector3(-20, 0, 0)),
			"fire": [[0.0, Z, Z], [0.04, V.call(0, 0.04, 0.14), V.call(20, 0, -3)], [0.35, V.call(0, 0.005, 0.02), V.call(2, 0, 0)], [0.5, Z, Z]],
			"reload": [[0.0, Z, Z], [0.1, V.call(0, 0.03, 0.04), V.call(10, 0, 4)], [0.2, V.call(-0.03, 0.08, 0.1), V.call(-12, 6, 14)],
				[0.5, V.call(-0.04, 0.08, 0.11), V.call(-13, 8, 18)], [0.6, V.call(-0.04, 0.07, 0.11), V.call(-14, 8, 18)],
				[1.08, V.call(-0.04, 0.08, 0.11), V.call(-13, 8, 18)], [1.15, V.call(0, 0.06, 0.03), V.call(14, 0, 0)], [1.4, Z, Z]],
		},
		"left": {
			"reload": [[0.0, V.call(0, 0.01, -0.33), 0.0], [0.2, V.call(-0.08, -0.2, 0), 1.0], [0.4, V.call(-0.03, 0.06, -0.08), 1.0],
				[0.6, V.call(0, 0.05, -0.12), 1.0], [0.8, V.call(-0.02, 0.06, -0.08), 1.0], [1.0, V.call(0, 0.01, -0.33), 0.4],
				[1.15, V.call(0, 0.01, -0.33), 0.0]],
		},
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
		"based_on": "Quake rocket launcher: dead-centre, shoved back on each rocket. Quake has no reload, so reload is a basic weapon-switch dip.",
		"basic": ["reload"],
		"keys": {
			"draw": _rise(Vector3(0, -0.32, 0.05), Vector3(-20, 0, 0)),
			"fire": [[0.0, Z, Z], [0.05, V.call(0, 0.03, 0.12), V.call(8, 0, 0)], [0.4, V.call(0, 0.005, 0.02), V.call(1, 0, 0)], [0.6, Z, Z]],
			"reload": _dip(1.2),
		},
	},
	# ---------------------------------------------------------------- Doom: BFG 9000
	"bfg": {
		"based_on": "DOOM BFG 9000: slow heavy raise and a big shove when the ball leaves (the wind-up keeps its built-in charge keys). DOOM has no BFG reload, so reload is a basic dip.",
		"basic": ["reload"],
		"keys": {
			"draw": _rise(Vector3(0, -0.35, 0.05), Vector3(-15, 0, 0), 0.6),
			"fire": [[0.0, Z, Z], [0.06, V.call(0, 0.04, 0.15), V.call(12, 0, 0)], [0.5, V.call(0, 0.01, 0.03), V.call(2, 0, 0)], [0.8, Z, Z]],
			"reload": _dip(1.4, 0.34, -20.0),
		},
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
		var err := ResourceSaver.save(p, path)
		wrote += 1
		print("%s %s: %s%s   [%s]" % ["saved" if err == OK else "FAILED", id, ", ".join(done),
			("  (kept your " + ", ".join(kept) + ")") if not kept.is_empty() else "", e["based_on"]])
	print("game_anims: %d profiles" % wrote)
	quit()
