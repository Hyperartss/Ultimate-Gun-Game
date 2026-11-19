## Static access to the gun game ladder resource.
class_name Weapons
extends RefCounted

const LADDER_PATH := "res://weapons/gun_game_ladder.tres"

static var _ladder: WeaponLadder

static func ladder() -> WeaponLadder:
	if _ladder == null:
		_ladder = load(LADDER_PATH)
	return _ladder

static func count() -> int:
	return ladder().weapons.size()

static func get_weapon(level: int) -> WeaponData:
	return ladder().weapons[clampi(level, 0, count() - 1)]
