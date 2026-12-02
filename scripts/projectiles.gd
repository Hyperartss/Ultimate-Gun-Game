## Server-simulated projectiles: Needler needles (homing, supercombine) and Halo grenades
## (frag: bounces, explodes shortly after first impact; plasma: sticks to whatever it hits).
## Plus the generic shots of the fiction weapons (see KINDS): Mega Buster pellets and charge shots,
## Fire Flower fireballs, arrows, Master Sword beams and the BFG ball.
## The host simulates and sends spawn / position / detonate events to joined clients.
extends Node3D

const NEEDLE_SCENE := preload("res://assets/weapons/props/needle.glb")
const FRAG_SCENE := preload("res://assets/weapons/props/frag_grenade.glb")
const PLASMA_SCENE := preload("res://assets/weapons/props/plasma_grenade.glb")
const GRAVITY := 14.0
const SYNC_RATE := 20.0
const SUPERCOMBINE_WINDOW := 2.5

## Generic shots. speed: x projectile_speed | grav: x GRAVITY | life: seconds | radius: hit radius
## (0 = ray only) | mult: x weapon damage | pierce: keeps going through players | bounce: floor
## bounces before it dies | col: glow colour | size: visual size
## Projectiles that explode: a direct-hit kill gibs like a blast kill (the Ray Gun's little splash isn't one).
const EXPLOSIVE := ["rocket", "cricket"]
const KINDS := {
	"buster": {"speed": 1.0, "grav": 0.0, "life": 1.1, "radius": 0.0, "mult": 1.0, "col": Color(1.0, 0.95, 0.35), "size": 0.09},
	"charged": {"speed": 1.15, "grav": 0.0, "life": 1.4, "radius": 0.35, "mult": 1.0, "pierce": true, "col": Color(0.4, 0.9, 1.0), "size": 0.3},
	"fireball": {"speed": 1.0, "grav": 1.3, "life": 2.6, "radius": 0.2, "mult": 1.0, "bounce": 6, "col": Color(1.0, 0.45, 0.1), "size": 0.13},
	"arrow": {"speed": 1.0, "grav": 0.85, "life": 4.0, "radius": 0.0, "mult": 1.0, "col": Color(0.9, 0.9, 0.85), "size": 0.0},
	"beam": {"speed": 1.0, "grav": 0.0, "life": 0.9, "radius": 0.3, "mult": 0.6, "col": Color(0.55, 0.85, 1.0), "size": 0.25},
	"raygun": {"speed": 1.0, "grav": 0.0, "life": 1.5, "radius": 0.15, "mult": 1.0, "splash": true, "col": Color(0.35, 1.0, 0.3), "size": 0.12},
	"spell": {"speed": 1.0, "grav": 0.0, "life": 1.2, "radius": 0.25, "mult": 1.0, "col": Color(0.2, 1.0, 0.35), "size": 0.08},
	"rocket": {"speed": 1.0, "grav": 0.0, "life": 4.0, "radius": 0.2, "mult": 1.0, "splash": true, "col": Color(1.0, 0.6, 0.2), "size": 0.1},
	"flak": {"speed": 1.0, "grav": 0.35, "life": 1.3, "radius": 0.0, "mult": 1.0, "bounce_any": 2, "col": Color(1.0, 0.75, 0.3), "size": 0.04},
	"cricket": {"speed": 1.0, "grav": 0.0, "life": 2.0, "radius": 0.3, "mult": 1.0, "splash": true, "col": Color(0.4, 0.8, 1.0), "size": 0.22},
	"bolt": {"speed": 1.0, "grav": 0.0, "life": 1.5, "radius": 0.15, "mult": 1.0, "col": Color(1.0, 0.15, 0.1), "size": 0.06, "stretch": 6.0},
	"bfg": {"speed": 1.0, "grav": 0.0, "life": 6.0, "radius": 0.5, "mult": 1.0, "col": Color(0.35, 1.0, 0.35), "size": 0.45},
}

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
	var power := 1.0        # charge / draw fraction (scales damage, and an arrow's speed)
	var bounces := 0
	var hit_names := {}     # piercing shots hurt each player once
	var tick := 0.0
	var node: Node3D

# ---------------------------------------------------------------- spawning

## Called on the host. kind: needle | frag | plasma
func server_spawn(kind: String, owner: String, weapon: WeaponData, pos: Vector3, vel: Vector3, target: String = "", power: float = 1.0) -> void:
	var p := Proj.new()
	p.id = _next_id
	_next_id += 1
	p.kind = kind
	p.owner = owner
	p.weapon = weapon
	p.pos = pos
	p.vel = vel
	p.target = target
	p.power = power
	if kind == "frag" or kind == "plasma":
		p.fuse = weapon.max_fuse
	elif KINDS.has(kind):
		p.bounces = int(KINDS[kind].get("bounce", KINDS[kind].get("bounce_any", 0)))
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
			n = _generic_visual(kind)
	return n

func _generic_visual(kind: String) -> Node3D:
	var n := Node3D.new()
	var k: Dictionary = KINDS.get(kind, {})
	var col: Color = k.get("col", Color.WHITE)
	if kind == "arrow":
		var shaft := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.025, 0.025, 0.7)
		bm.material = Psx.unshaded(Color(0.55, 0.38, 0.2))
		shaft.mesh = bm
		n.add_child(shaft)
		var tip := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.06, 0.06, 0.08)
		tm.material = Psx.unshaded(Color(0.75, 0.75, 0.8))
		tip.mesh = tm
		tip.position.z = -0.38
		n.add_child(tip)
		var fl := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.1, 0.005, 0.14)
		fm.material = Psx.unshaded(Color(0.95, 0.95, 0.95))
		fl.mesh = fm
		fl.position.z = 0.3
		n.add_child(fl)
		return n
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	var r: float = k.get("size", 0.1)
	sm.radius = r
	sm.height = r * 2.0
	if kind == "beam":
		sm.height = r * 0.5
		mi.scale = Vector3(2.4, 1.0, 1.0)
	if k.has("stretch"):
		mi.scale = Vector3(1.0, 1.0, float(k["stretch"]))
	sm.radial_segments = 10
	sm.rings = 5
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col.lightened(0.35)
	mat.emission_enabled = true
	mat.emission = col
	sm.material = mat
	mi.mesh = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 1.2 if r < 0.2 else 2.5
	l.omni_range = 1.5 + r * 8.0
	n.add_child(l)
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
			p.vel.y -= GRAVITY * delta * _grav_of(p.kind)
			p.pos += p.vel * delta
			p.node.global_position = p.node.global_position.lerp(p.pos, minf(1.0, delta * 20.0))
			if p.kind == "needle" or p.kind == "arrow" or KINDS.get(p.kind, {}).has("stretch") or p.kind == "rocket":
				_orient(p.node, p.vel)
		return
	var dead := []
	for p: Proj in _proj.values():
		p.age += delta
		match p.kind:
			"needle":
				if _step_needle(p, delta):
					dead.append(p.id)
			"frag", "plasma":
				if _step_grenade(p, delta):
					dead.append(p.id)
			_:
				if _step_generic(p, delta):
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

func _grav_of(kind: String) -> float:
	if kind == "frag" or kind == "plasma":
		return 1.0
	return float(KINDS.get(kind, {}).get("grav", 0.0))

## Buster pellets, charge shots, fireballs, arrows, sword beams, BFG ball.
func _step_generic(p: Proj, delta: float) -> bool:
	var k: Dictionary = KINDS.get(p.kind, {})
	if p.age > float(k.get("life", 2.0)):
		if p.kind == "bfg":
			_bfg_burst(p)
		return true
	var w := p.weapon
	var dmg := w.damage * float(k.get("mult", 1.0))
	if p.kind == "charged":
		dmg *= lerpf(1.0, w.charged_mult, p.power)
	elif p.kind == "arrow":
		dmg *= lerpf(0.1, 1.0, p.power * p.power)
	p.vel.y -= GRAVITY * float(k.get("grav", 0.0)) * delta
	var next := p.pos + p.vel * delta
	if p.kind == "bfg":
		_bfg_tendrils(p, delta)
	# fat shots hit players near the path, not just under the ray
	var radius := float(k.get("radius", 0.0))
	if radius > 0.0:
		for e in world.get_entities():
			if not e.alive or String(e.name) == p.owner or p.hit_names.has(String(e.name)):
				continue
			var base: Vector3 = e.global_position
			var cp := Vector3(base.x, clampf(next.y, base.y + 0.2, base.y + 1.7), base.z)
			if _seg_dist(p.pos, next, cp) < radius + 0.4:
				if _hit_entity(p, e, w.body_hit(dmg, false), next):
					return true
	var hit := _ray(p.pos, next, 1 | 2 | 4, _owner_rid(p))
	if hit.is_empty() or not (hit["collider"] as Object).has_method("is_entity"):
		# thin shots brushing past someone still hit them (generous hitboxes)
		var nm: Dictionary = world.near_miss(p.pos, hit["position"] if not hit.is_empty() else next, p.owner)
		if not nm.is_empty() and not p.hit_names.has(String(nm["e"].name)):
			hit = {"collider": nm["e"], "position": nm["pos"], "normal": Vector3.UP}
	if hit.is_empty():
		p.pos = next
		if p.kind == "arrow" or KINDS[p.kind].has("stretch") or p.kind == "rocket":
			_orient(p.node, p.vel)
		return false
	var c: Object = hit["collider"]
	var hp: Vector3 = hit["position"]
	if c.has_method("is_entity"):
		if not c.alive or String(c.name) == p.owner or p.hit_names.has(String(c.name)):
			p.pos = next
			return false
		var head_line: float = 0.85 if c.crouching else 1.42
		var headshot: bool = hp.y - c.global_position.y > head_line
		return _hit_entity(p, c, w.body_hit(dmg * (w.headshot_mult if headshot else 1.0), headshot), hp, headshot)
	if world.props and world.props.index_of(c) >= 0:
		world.props.damage_prop(world.props.index_of(c), dmg, p.owner)
	var n: Vector3 = hit["normal"]
	if KINDS[p.kind].has("bounce_any") and p.bounces > 0:
		# Flak shards ricochet off anything
		p.bounces -= 1
		p.pos = hp + n * 0.05
		p.vel = p.vel.bounce(n) * 0.7
		return false
	if p.kind == "fireball" and p.bounces > 0 and n.y > 0.45:
		# Mario fireballs hop along the floor
		p.bounces -= 1
		p.pos = hp + n * 0.08
		p.vel.y = 5.5
		return false
	world.server_fx_impact(hp, k.get("col", Color.WHITE))
	_impact_sound(p, hp)
	if k.get("splash", false):
		world.server_explosion(hp + n * 0.2, p.weapon.splash_damage, p.weapon.splash_radius, p.owner, p.weapon.display_name, true, k.get("col", Color.WHITE))
	if p.kind == "bfg":
		p.pos = hp + n * 0.2
		_bfg_burst(p)
	return true

## Flak: the shards of one shot count as one hit on a body (max one body shot's worth), so a
## point-blank blast takes two, like the pump. Headshot shards aren't capped.
var _volleys := {}   # "owner>target" -> [time, damage so far]
## Arrows thunk, wand bolts crackle where they land (weapons with an "impact" sound).
func _impact_sound(p: Proj, at: Vector3) -> void:
	if p.weapon and p.weapon.snd("impact"):
		world.weapon_sound(at, p.weapon.display_name, "impact", -2.0)

func _volley_cap(p: Proj, e: Node, dmg: float) -> float:
	if p.weapon.body_one_shot:
		return dmg
	var key := "%s>%s" % [p.owner, e.name]
	var now: float = world.clock()
	var v: Array = _volleys.get(key, [-10.0, 0.0])
	if now - float(v[0]) > 0.35:
		v = [now, 0.0]
	var allowed := maxf(0.0, WeaponData.BODY_HIT - float(v[1]))
	dmg = minf(dmg, allowed)
	v[1] = float(v[1]) + dmg
	_volleys[key] = v
	return dmg

func _hit_entity(p: Proj, e: Node, dmg: float, at: Vector3, headshot: bool = false) -> bool:
	var k: Dictionary = KINDS.get(p.kind, {})
	world.server_fx_impact(at, k.get("col", Color.WHITE))
	_impact_sound(p, at)
	if p.kind == "bfg":
		p.pos = at
		_bfg_burst(p)
		return true
	if p.weapon.pellets > 1 and not headshot:
		dmg = _volley_cap(p, e, dmg)
		if dmg <= 0.0:
			return true
	if p.kind in EXPLOSIVE:
		world.server_blast_hit(String(e.name), dmg, p.owner, at, p.weapon.display_name)
	else:
		world.server_damage(String(e.name), dmg, p.owner, false, headshot, p.weapon.display_name)
	if k.get("splash", false):
		world.server_explosion(at, p.weapon.splash_damage, p.weapon.splash_radius, p.owner, p.weapon.display_name, true, k.get("col", Color.WHITE))
	if k.get("pierce", false):
		p.hit_names[String(e.name)] = true
		return false
	return true

static func _seg_dist(a: Vector3, b: Vector3, pt: Vector3) -> float:
	var ab := b - a
	var t := 0.0
	if ab.length_squared() > 0.000001:
		t = clampf((pt - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return (a + ab * t).distance_to(pt)

## BFG ball in flight zaps whoever it passes near.
func _bfg_tendrils(p: Proj, delta: float) -> void:
	p.tick -= delta
	if p.tick > 0.0:
		return
	p.tick = 0.3
	for e in world.get_entities():
		if not e.alive or String(e.name) == p.owner:
			continue
		var c: Vector3 = e.global_position + Vector3(0, 1.0, 0)
		if c.distance_to(p.pos) < 7.0 and world.has_los(p.pos, c):
			world.server_beam(p.pos, c, Color(0.4, 1.0, 0.4))
			world.server_damage(String(e.name), 14.0, p.owner, false, false, p.weapon.display_name)

## Impact: the big green blast, then (like Doom) tracers from the shooter's view hit everyone
## in front of them.
func _bfg_burst(p: Proj) -> void:
	world.server_explosion(p.pos, p.weapon.splash_damage, p.weapon.splash_radius, p.owner, p.weapon.display_name, true, Color(0.35, 1.0, 0.35))
	var o: Node = world.get_entity(p.owner)
	if o == null or not o.alive:
		return
	var eye: Vector3 = o.head.global_position
	var fwd: Vector3 = -o.head.global_transform.basis.z
	for e in world.get_entities():
		if e == o or not e.alive:
			continue
		var c: Vector3 = e.global_position + Vector3(0, 1.0, 0)
		var to := c - eye
		if to.length() < 40.0 and fwd.angle_to(to) < deg_to_rad(45) and world.has_los(eye, c):
			world.server_beam(eye - Vector3(0, 0.3, 0), c, Color(0.4, 1.0, 0.4))
			world.server_damage(String(e.name), 49.0, p.owner, false, false, p.weapon.display_name)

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
			world.weapon_sound(c.global_position + Vector3(0, 1.0, 0), p.weapon.display_name, "explode", 2.0)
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
