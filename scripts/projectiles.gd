## Server-simulated projectiles: Needler needles (homing, supercombine) and Halo grenades
## (frag: bounces, explodes shortly after first impact; plasma: sticks to whatever it hits).
## The host simulates and sends spawn / position / detonate events to joined clients.
extends Node3D

const NEEDLE_SCENE := preload("res://assets/weapons/props/needle.glb")
const FRAG_SCENE := preload("res://assets/weapons/props/frag_grenade.glb")
const PLASMA_SCENE := preload("res://assets/weapons/props/plasma_grenade.glb")
const GRAVITY := 14.0
const SYNC_RATE := 20.0
const SUPERCOMBINE_WINDOW := 2.5

var world: Node
var _next_id := 1
var _proj := {}             # id -> Dictionary (server: full state, client: visual state)
var _needle_hits := {}      # target name -> [count, last_time, attacker]
var _sync_t := 0.0

class Proj:
	var id := 0
	var kind := ""          # needle | frag | plasma
	var owner := ""
	var weapon: WeaponData
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var target := ""        # needle homing target
	var age := 0.0
	var fuse := -1.0        # counts down once armed
	var stuck_to := ""      # plasma stuck to entity name
	var stuck_offset := Vector3.ZERO
	var stuck := false
	var node: Node3D

# ---------------------------------------------------------------- spawning

## Called on the host. kind: needle | frag | plasma
func server_spawn(kind: String, owner: String, weapon: WeaponData, pos: Vector3, vel: Vector3, target: String = "") -> void:
	var p := Proj.new()
	p.id = _next_id
	_next_id += 1
	p.kind = kind
	p.owner = owner
	p.weapon = weapon
	p.pos = pos
	p.vel = vel
	p.target = target
	if kind != "needle":
		p.fuse = weapon.max_fuse
	p.node = _make_visual(kind)
	add_child(p.node)
	p.node.global_position = pos
	_orient(p.node, vel)
	_proj[p.id] = p
	for id in world.joined_peers:
		cl_spawn.rpc_id(id, p.id, kind, pos, vel)

func _make_visual(kind: String) -> Node3D:
	var n: Node3D
	match kind:
		"needle":
			n = NEEDLE_SCENE.instantiate()
			n.scale = Vector3.ONE * 1.2
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.3, 0.9)
			l.light_energy = 0.8
			l.omni_range = 1.5
			n.add_child(l)
		"frag":
			n = FRAG_SCENE.instantiate()
		"plasma":
			n = PLASMA_SCENE.instantiate()
			var l := OmniLight3D.new()
			l.light_color = Color(0.3, 0.6, 1.0)
			l.light_energy = 1.5
			l.omni_range = 3.0
			n.add_child(l)
		_:
			n = Node3D.new()
	return n

func _orient(n: Node3D, vel: Vector3) -> void:
	if vel.length() > 0.1 and absf(vel.normalized().y) < 0.99:
		n.look_at(n.global_position + vel, Vector3.UP)

@rpc("authority", "call_remote", "reliable")
func cl_spawn(id: int, kind: String, pos: Vector3, vel: Vector3) -> void:
	var p := Proj.new()
	p.id = id
	p.kind = kind
	p.pos = pos
	p.vel = vel
	p.node = _make_visual(kind)
	add_child(p.node)
	p.node.global_position = pos
	_orient(p.node, vel)
	_proj[id] = p

@rpc("authority", "call_remote", "unreliable_ordered")
func cl_sync(ids: PackedInt32Array, pos: PackedVector3Array, vel: PackedVector3Array) -> void:
	for i in ids.size():
		var p: Proj = _proj.get(ids[i])
		if p:
			p.pos = pos[i]
			p.vel = vel[i]

@rpc("authority", "call_remote", "reliable")
func cl_remove(id: int) -> void:
	var p: Proj = _proj.get(id)
	if p:
		p.node.queue_free()
		_proj.erase(id)

# ---------------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	if _proj.is_empty():
		return
	if not multiplayer.is_server():
		for p: Proj in _proj.values():
			if p.kind != "needle":
				p.vel.y -= GRAVITY * delta
			p.pos += p.vel * delta
			p.node.global_position = p.node.global_position.lerp(p.pos, minf(1.0, delta * 20.0))
			if p.kind == "needle":
				_orient(p.node, p.vel)
		return
	var dead := []
	for p: Proj in _proj.values():
		p.age += delta
		match p.kind:
			"needle":
				if _step_needle(p, delta):
					dead.append(p.id)
			_:
				if _step_grenade(p, delta):
					dead.append(p.id)
		p.node.global_position = p.pos
	for id in dead:
		_remove(id)
	_sync_t -= delta
	if _sync_t <= 0.0 and world.has_peers() and not _proj.is_empty():
		_sync_t = 1.0 / SYNC_RATE
		var ids := PackedInt32Array()
		var pos := PackedVector3Array()
		var vel := PackedVector3Array()
		for p: Proj in _proj.values():
			ids.append(p.id)
			pos.append(p.pos)
			vel.append(p.vel)
		for peer in world.joined_peers:
			cl_sync.rpc_id(peer, ids, pos, vel)

func _remove(id: int) -> void:
	var p: Proj = _proj.get(id)
	if p == null:
		return
	p.node.queue_free()
	_proj.erase(id)
	for peer in world.joined_peers:
		cl_remove.rpc_id(peer, id)

func _ray(from: Vector3, to: Vector3, mask: int, exclude: Array[RID] = []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask, exclude)
	return get_world_3d().direct_space_state.intersect_ray(q)

func _owner_rid(p: Proj) -> Array[RID]:
	var out: Array[RID] = []
	var e: Node = world.get_entity(p.owner)
	if e and p.age < 0.25:
		out.append(e.get_rid())
	return out

## Needles home in on a locked target, hurt a little, and 7 in one target within a short
## window cause a supercombine explosion (Halo).
func _step_needle(p: Proj, delta: float) -> bool:
	if p.age > 3.0:
		return true
	var t: Node = world.get_entity(p.target)
	if t and t.alive and p.weapon.homing > 0.0:
		var to: Vector3 = (t.global_position + Vector3(0, 1.1, 0)) - p.pos
		var desired := to.normalized() * p.vel.length()
		p.vel = p.vel.lerp(desired, minf(1.0, p.weapon.homing * delta)).normalized() * p.vel.length()
	var next := p.pos + p.vel * delta
	var hit := _ray(p.pos, next, 1 | 2 | 4, _owner_rid(p))
	if hit.is_empty():
		p.pos = next
		_orient(p.node, p.vel)
		return false
	var c: Object = hit["collider"]
	world.server_fx_impact(hit["position"], Color(1.0, 0.35, 0.9))
	if c.has_method("is_entity") and c.alive and String(c.name) != p.owner:
		var tn := String(c.name)
		var rec: Array = _needle_hits.get(tn, [0, -100.0, ""])
		if world.clock() - rec[1] > SUPERCOMBINE_WINDOW:
			rec[0] = 0
		rec[0] += 1
		rec[1] = world.clock()
		rec[2] = p.owner
		_needle_hits[tn] = rec
		if rec[0] >= p.weapon.supercombine_count:
			_needle_hits.erase(tn)
			world.server_explosion(c.global_position + Vector3(0, 1.0, 0), p.weapon.supercombine_damage, 2.2, p.owner, "Needler (Supercombine)", false)
		else:
			world.server_damage(tn, p.weapon.damage, p.owner, false, false, p.weapon.display_name)
	elif world.props and world.props.index_of(c) >= 0:
		world.props.damage_prop(world.props.index_of(c), p.weapon.damage, p.owner)
	return true

func _step_grenade(p: Proj, delta: float) -> bool:
	p.fuse -= delta
	if p.fuse <= 0.0:
		_detonate(p)
		return true
	if p.stuck:
		if p.stuck_to != "":
			var e: Node = world.get_entity(p.stuck_to)
			if e and e.alive:
				p.pos = e.global_position + p.stuck_offset
			else:
				p.stuck_to = ""
		return false
	p.vel.y -= GRAVITY * delta
	var next := p.pos + p.vel * delta
	var hit := _ray(p.pos, next, 1 | 2 | 4, _owner_rid(p))
	if hit.is_empty():
		p.pos = next
		return false
	var c: Object = hit["collider"]
	var n: Vector3 = hit["normal"]
	if p.kind == "plasma":
		p.stuck = true
		p.pos = hit["position"] + n * 0.04
		p.vel = Vector3.ZERO
		p.fuse = minf(p.fuse, p.weapon.fuse_time)
		if c.has_method("is_entity") and c.alive:
			p.stuck_to = String(c.name)
			p.stuck_offset = p.pos - c.global_position
			world.server_feed("%s was stuck!" % c.display_name)
		return false
	# frag: bounce, arm fuse on first impact
	if p.fuse > p.weapon.fuse_time:
		p.fuse = p.weapon.fuse_time
	p.pos = hit["position"] + n * 0.06
	p.vel = p.vel.bounce(n) * 0.45
	if p.vel.length() < 1.0 and n.y > 0.6:
		p.vel = Vector3.ZERO
		p.stuck = true
	return false

func _detonate(p: Proj) -> void:
	world.server_explosion(p.pos + Vector3(0, 0.15, 0), p.weapon.splash_damage, p.weapon.splash_radius, p.owner, p.weapon.display_name,
		true, Color(0.4, 0.7, 1.0) if p.kind == "plasma" else Color(1.0, 0.55, 0.15))

func clear_all() -> void:
	for id in _proj.keys():
		_remove(id)
