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

## The ladder weapon called `display_name` (sounds sent over the network by name), or null.
static func by_name(display_name: String) -> WeaponData:
	for w in ladder().weapons:
		if w.display_name == display_name:
			return w
	return null

## The first ladder weapon with this behavior (the portal gun's portals), or null.
static func by_behavior(behavior: String) -> WeaponData:
	for w in ladder().weapons:
		if w.behavior == behavior:
			return w
	return null
