## Physics props (crates, barrels, explosive barrels) — the gravity gun's ammo.
## The host simulates real RigidBody3Ds; clients get transforms 20x/sec and interpolate.
## Map scenes place props with Marker3D nodes in group "physics_prop" (meta "prop" = crate |
## barrel | explosive_barrel); custom maps place them in the map editor.
extends Node3D

const SCENES := {
	"crate": preload("res://scenes/props/crate.tscn"),
	"barrel": preload("res://scenes/props/barrel.tscn"),
	"explosive_barrel": preload("res://scenes/props/explosive_barrel.tscn"),
}
const SYNC_RATE := 20.0
## Minimum relative speed for a prop to hurt a player.
const HURT_SPEED := 7.0

var world: Node
var props: Array[RigidBody3D] = []
var held := {}            # prop index -> holder entity name (server)
var _sync_t := 0.0
var _targets := {}        # client: index -> [pos, quat]

func spawn_from_markers(markers: Array) -> void:
	for m in markers:
		var kind: String = m.get_meta("prop", "crate") if m is Node else m.get("prop", "crate")
		var xf: Transform3D = (m as Node3D).global_transform if m is Node3D else m["xform"]
		_spawn(kind, xf)

func _spawn(kind: String, xf: Transform3D) -> void:
	var ps: PackedScene = SCENES.get(kind, SCENES["crate"])
	var p: RigidBody3D = ps.instantiate()
	p.name = "Prop%d" % props.size()
	p.set_meta("kind", kind)
	p.set_meta("index", props.size())
	p.set_meta("thrower", "")
	p.set_meta("thrown_at", -100.0)
	add_child(p)
	p.global_transform = xf
	p.collision_layer = 4
	p.collision_mask = 1 | 2 | 4
	if multiplayer.is_server():
		p.contact_monitor = true
		p.max_contacts_reported = 4
		p.body_entered.connect(_on_prop_hit.bind(p))
	else:
		p.freeze = true
		p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	props.append(p)

func get_prop(i: int) -> RigidBody3D:
	return props[i] if i >= 0 and i < props.size() and is_instance_valid(props[i]) else null

func index_of(body: Object) -> int:
	return body.get_meta("index", -1) if body is RigidBody3D and body.has_meta("index") else -1

# ---------------------------------------------------------------- server simulation

func _physics_process(delta: float) -> void:
	if props.is_empty():
		return
	if multiplayer.is_server():
		_update_held(delta)
		_sync_t -= delta
		if _sync_t <= 0.0 and world.has_peers():
			_sync_t = 1.0 / SYNC_RATE
			var pos := PackedVector3Array()
			var rot := PackedFloat32Array()
			for p in props:
				pos.append(p.global_position)
				var q := p.global_transform.basis.get_rotation_quaternion()
				rot.append_array([q.x, q.y, q.z, q.w])
			for id in world.joined_peers:
				cl_sync.rpc_id(id, pos, rot)
	else:
		var k := minf(1.0, delta * 12.0)
		for i in _targets:
			var p := get_prop(i)
			if p:
				var t: Array = _targets[i]
				var xf := p.global_transform
				xf.origin = xf.origin.lerp(t[0], k)
				xf.basis = Basis(xf.basis.get_rotation_quaternion().slerp(t[1], k))
				p.global_transform = xf

@rpc("authority", "call_remote", "unreliable_ordered")
func cl_sync(pos: PackedVector3Array, rot: PackedFloat32Array) -> void:
	for i in mini(pos.size(), props.size()):
		_targets[i] = [pos[i], Quaternion(rot[i * 4], rot[i * 4 + 1], rot[i * 4 + 2], rot[i * 4 + 3])]

## Gravity gun: held props float in front of the holder's eyes.
func _update_held(delta: float) -> void:
	for i in held.keys():
		var p := get_prop(i)
		var e: Node = world.get_entity(held[i])
		if p == null or e == null or not e.alive:
			release(i)
			continue
		var w: WeaponData = e.weapon()
		if w.behavior != "gravity":
			release(i)
			continue
		var head: Node3D = e.head
		var target := head.global_position - head.global_transform.basis.z * (w.hold_distance + _radius(p))
		var to := target - p.global_position
		p.linear_velocity = to * 15.0
		p.angular_velocity = p.angular_velocity.lerp(Vector3.ZERO, minf(1.0, delta * 8.0))
		p.sleeping = false

func _radius(p: RigidBody3D) -> float:
	return 0.6 if p.get_meta("kind") == "crate" else 0.45

func holder_of(entity_name: String) -> int:
	for i in held:
		if held[i] == entity_name:
			return i
	return -1

func grab(i: int, entity_name: String) -> void:
	var p := get_prop(i)
	if p == null or held.has(i):
		return
	held[i] = entity_name
	p.gravity_scale = 0.0
	p.set_meta("thrower", entity_name)

func release(i: int) -> void:
	var p := get_prop(i)
	held.erase(i)
	if p:
		p.gravity_scale = 1.0

func launch(i: int, dir: Vector3, speed: float, entity_name: String) -> void:
	var p := get_prop(i)
	if p == null:
		return
	release(i)
	p.linear_velocity = dir * speed
	p.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4))
	p.set_meta("thrower", entity_name)
	p.set_meta("thrown_at", world.clock())

func punt(i: int, dir: Vector3, impulse: float, entity_name: String) -> void:
	var p := get_prop(i)
	if p == null:
		return
	release(i)
	p.apply_central_impulse(dir * impulse * p.mass)
	p.set_meta("thrower", entity_name)
	p.set_meta("thrown_at", world.clock())

func _on_prop_hit(body: Node, p: RigidBody3D) -> void:
	if not is_instance_valid(p):
		return
	var speed := p.linear_velocity.length()
	if body.has_method("is_entity") and body.alive and speed > HURT_SPEED:
		var thrower: String = p.get_meta("thrower", "")
		if world.clock() - float(p.get_meta("thrown_at", -100.0)) > 4.0 or thrower == String(body.name):
			thrower = ""
		var dmg := clampf(p.mass * speed * 2.2, 0.0, 250.0)
		world.server_damage(String(body.name), dmg, thrower, false, false, "Gravity Gun")
		p.linear_velocity *= 0.4
	if p.get_meta("kind") == "explosive_barrel" and speed > 11.0:
		explode_barrel(p)

## Explosive barrels blow up from hard impacts or when shot.
func damage_prop(i: int, dmg: float, attacker: String) -> void:
	var p := get_prop(i)
	if p == null or p.get_meta("kind") != "explosive_barrel":
		return
	var hp: float = p.get_meta("hp", 40.0) - dmg
	p.set_meta("hp", hp)
	if attacker != "":
		p.set_meta("thrower", attacker)
		p.set_meta("thrown_at", world.clock())
	if hp <= 0.0:
		explode_barrel(p)

func explode_barrel(p: RigidBody3D) -> void:
	if p.get_meta("exploded", false):
		return
	p.set_meta("exploded", true)
	var i: int = p.get_meta("index")
	var pos := p.global_position
	var attacker: String = p.get_meta("thrower", "")
	release(i)
	world.server_explosion(pos, 140.0, 5.0, attacker, "Explosive Barrel", true)
	# respawn the barrel where it started after a while
	p.visible = false
	p.freeze = true
	p.global_position = Vector3(0, -500, 0)
	get_tree().create_timer(20.0).timeout.connect(_respawn_barrel.bind(p, p.get_meta("home", pos)))

func _respawn_barrel(p: RigidBody3D, pos: Vector3) -> void:
	if is_instance_valid(p):
		p.global_position = pos
		p.linear_velocity = Vector3.ZERO
		p.visible = true
		p.freeze = false
		p.set_meta("exploded", false)
		p.set_meta("hp", 40.0)

func remember_homes() -> void:
	for p in props:
		p.set_meta("home", p.global_position)
