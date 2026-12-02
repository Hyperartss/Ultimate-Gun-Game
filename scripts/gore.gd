## Blood and gibs, PSX style: square pixel droplets, hard-edged splats, chunky low-poly gibs.
## Purely cosmetic and local: each player picks their own level in Options (Game.gore:
## 0 off, 1 blood only, 2 full: head pops and gibs). The server says what happened
## (world.cl_gore); this decides what to draw.
##   hit       - a burst out of the far side of the wound, splats on the wall/floor behind
##   kill      - a pool under the body
##   head pop  - heavy headshot: the head is gone, the neck fountains (full gore)
##   gib       - explosions and huge hits: the body bursts into bouncing chunks (full gore)
class_name Gore
extends Node3D

const MAX_SPLATS := 90
const GIB_LIFE := 9.0
const GIB_CHUNKS := 10
const MAX_GIBS := 40          # chunks alive at once (several explosions): the oldest go first
const POOL := 24              # spray emitters, reused round-robin instead of made per hit
const TRAILS := 4             # chunks per gib that trail blood
const BLOOD := Color(0.42, 0.0, 0.0)
const BLOOD_DARK := Color(0.22, 0.0, 0.0)

var _splats: Array = []
var _gibs: Array = []
var _pool: Array = []
var _pool_i := 0
var _warm := 0
static var _splat_tex: Array = []
static var _drop_mat: StandardMaterial3D
static var _drop_mesh: QuadMesh
static var _unit_quad: QuadMesh
static var _unit_box: BoxMesh
static var _gib_mats: Array = []

## Everything is made up front, so the first blood of a match doesn't hitch: the splat
## textures, the materials, one shared mesh per shape, and a pool of spray emitters.
func _ready() -> void:
	_splat_material()
	_gib_mat(false)
	_drop_material()
	for i in POOL:
		var p := _drops(8, 0.75, 3.0)
		p.one_shot = true
		p.explosiveness = 0.92
		p.spread = 32.0
		p.emitting = false
		add_child(p)
		_pool.append(p)

## The first frames with a camera: draw each gore material once, tiny, right in front of it,
## so the renderer compiles their shaders now and not in the middle of a fight.
func _process(_d: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _warm == 0:
		var root := Node3D.new()
		root.name = "GoreWarmup"
		add_child(root)
		root.global_transform = cam.global_transform.translated_local(Vector3(0, 0, -0.5)).scaled_local(Vector3.ONE * 0.002)
		for m in _gib_mats + _splat_tex:
			var mi := MeshInstance3D.new()
			mi.mesh = _unit_box if m in _gib_mats else _unit_quad
			mi.material_override = m
			root.add_child(mi)
		var p := _drops(4, 0.5, 0.1)
		root.add_child(p)
		p.emitting = true
	_warm += 1
	if _warm > 4:
		var r := get_node_or_null("GoreWarmup")
		if r:
			r.queue_free()
		set_process(false)

static func level() -> int:
	return Game.gore

# ---------------------------------------------------------------- hits

## A bullet/blade went into `pos`, coming from `from`.
func hit(pos: Vector3, from: Vector3, amount: float) -> void:
	if level() < 1:
		return
	var dir := (pos - from).normalized() if pos.distance_to(from) > 0.01 else Vector3.UP
	var n := clampi(int(amount / 6.0) + 6, 6, 26)
	burst(pos, dir, n, 3.5)
	burst(pos, -dir, n / 3, 1.5)   # a little back toward the shooter
	# the spray lands on whatever is behind them, and drips below
	_splat_ray(pos, dir * 3.5, randf_range(0.35, 0.6) * clampf(amount / 40.0, 0.7, 1.6))
	if randf() < 0.6:
		_splat_ray(pos + dir * 0.3, Vector3(0, -3, 0), randf_range(0.25, 0.45))

## Somebody died here (any way but a fall).
func kill(pos: Vector3, from: Vector3) -> void:
	if level() < 1:
		return
	var dir := (pos - from).normalized() if pos.distance_to(from) > 0.01 else Vector3.UP
	burst(pos + Vector3(0, 1.0, 0), dir, 18, 3.0)
	# a pool under the body, where it falls (a little behind)
	var at := pos + Vector3(dir.x, 0, dir.z).normalized() * 0.5
	_splat_ray(at + Vector3(0, 1.0, 0), Vector3(0, -3, 0), randf_range(1.0, 1.4))

# ---------------------------------------------------------------- head pop

## A heavy headshot: the head goes, the neck fountains.
func head_pop(e: Node, from: Vector3) -> void:
	var head_pos: Vector3 = e.global_position + Vector3(0, 1.65, 0)
	if level() < 2 or e.model == null or e.model.skeleton == null:
		hit(head_pos, from, 60.0)
		return
	var sk: Skeleton3D = e.model.skeleton
	var hb := _find_bone(sk, ["head"])
	if hb < 0:
		hit(head_pos, from, 60.0)
		return
	head_pos = (sk.global_transform * sk.get_bone_global_pose(hb)).origin
	var dir := (head_pos - from).normalized()
	burst(head_pos, dir, 34, 5.0)
	burst(head_pos, Vector3.UP, 16, 3.0)
	for i in 4:
		_gib(head_pos, dir * 3.0 + Vector3(randf_range(-2, 2), randf_range(2, 4), randf_range(-2, 2)), 0.07 + randf() * 0.05, i == 0, i == 0)
	_splat_ray(head_pos, dir * 4.0, randf_range(0.6, 0.9))
	# hide the head (scaled to nothing on top of whatever pose plays) and let the neck pump
	var m := Headless.new()
	m.bone = hb
	m.name = "GoreHeadless"
	sk.add_child(m)
	var att := BoneAttachment3D.new()
	att.name = "GoreNeck"
	att.bone_idx = hb
	sk.add_child(att)
	var f := _drops(22, 0.9, 2.6)
	f.one_shot = false
	f.direction = Vector3.UP
	f.spread = 18.0
	att.add_child(f)
	f.emitting = true
	get_tree().create_timer(1.6).timeout.connect(func() -> void:
		if is_instance_valid(f):
			f.emitting = false)

## Respawned: give them their head back.
static func restore(e: Node) -> void:
	if e.model == null or e.model.skeleton == null:
		return
	for n in ["GoreHeadless", "GoreNeck"]:
		var c: Node = e.model.skeleton.get_node_or_null(n)
		if c:
			c.queue_free()

## Scales one bone (and everything under it) to nothing after the animation has posed it.
class Headless extends SkeletonModifier3D:
	var bone := -1
	func _process_modification() -> void:
		var sk := get_skeleton()
		if sk and bone >= 0:
			sk.set_bone_pose_scale(bone, Vector3.ONE * 0.001)

# ---------------------------------------------------------------- gibs

## Explosions and huge hits: the body is gone, in pieces.
func gib(e: Node, from: Vector3) -> void:
	var c: Vector3 = e.global_position + Vector3(0, 1.0, 0)
	if level() < 2:
		kill(e.global_position, from)
		return
	e.model_root.visible = false
	if e.tp_weapon:
		e.tp_weapon.visible = false
	var dir := (c - from).normalized() if c.distance_to(from) > 0.01 else Vector3.UP
	burst(c, Vector3.UP, 40, 5.5)
	burst(c, dir, 30, 6.0)
	for i in GIB_CHUNKS:
		var v := dir * randf_range(2.5, 6.0) + Vector3(randf_range(-3.5, 3.5), randf_range(3.5, 7.5), randf_range(-3.5, 3.5))
		_gib(c + Vector3(randf_range(-0.25, 0.25), randf_range(-0.6, 0.6), randf_range(-0.25, 0.25)), v,
			randf_range(0.1, 0.24), i < 2, i < TRAILS)
	for i in 4:
		var a := randf() * TAU
		_splat_ray(c, Vector3(cos(a) * 2.5, -2.0, sin(a) * 2.5), randf_range(0.6, 1.1))
	_splat_ray(c, Vector3(0, -3, 0), randf_range(1.3, 1.8))

func _gib(at: Vector3, vel: Vector3, size: float, bone_white: bool, trail_on: bool) -> void:
	while _gibs.size() >= MAX_GIBS:
		var old: Node = _gibs.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var b := RigidBody3D.new()
	b.collision_layer = 0
	b.collision_mask = 1          # the map only: never in the way of players or shots
	b.mass = 0.6
	b.angular_damp = 1.5          # settles (and sleeps) sooner
	b.contact_monitor = true
	b.max_contacts_reported = 1
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	var s := Vector3(size, size * randf_range(0.6, 1.0), size * randf_range(0.7, 1.3))
	bs.size = s
	shape.shape = bs
	b.add_child(shape)
	var mi := MeshInstance3D.new()
	mi.mesh = _unit_box           # one shared mesh, sized by the node
	mi.scale = s
	mi.material_override = _gib_mat(bone_white)
	b.add_child(mi)
	add_child(b)
	_gibs.append(b)
	b.global_position = at
	b.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	b.linear_velocity = vel
	b.angular_velocity = Vector3(randf_range(-12, 12), randf_range(-12, 12), randf_range(-12, 12))
	# a red trail while it flies (a few chunks), and a splat where it lands (a couple of times)
	if trail_on:
		var trail := _drops(10, 0.5, 0.4)
		trail.one_shot = false
		trail.local_coords = false
		b.add_child(trail)
		trail.emitting = true
		get_tree().create_timer(1.2).timeout.connect(func() -> void:
			if is_instance_valid(trail):
				trail.emitting = false)
	var hits := [0]
	b.body_entered.connect(func(_o: Node) -> void:
		if hits[0] < 2 and b.linear_velocity.length() > 2.0:
			hits[0] += 1
			_splat_ray(b.global_position + Vector3(0, 0.3, 0), Vector3(0, -1.2, 0), randf_range(0.3, 0.55)))
	# sit there a while, then shrink away
	get_tree().create_timer(GIB_LIFE).timeout.connect(func() -> void:
		if not is_instance_valid(b):
			return
		var tw := b.create_tween()
		tw.tween_property(mi, "scale", s * 0.01, 0.8)
		tw.tween_callback(func() -> void:
			_gibs.erase(b)
			b.queue_free()))

static func _gib_mat(bone_white: bool) -> StandardMaterial3D:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	if _gib_mats.is_empty():
		for c in [Color(0.5, 0.05, 0.05), Color(0.36, 0.02, 0.03), Color(0.6, 0.15, 0.13), Color(0.85, 0.8, 0.68)]:
			var m := StandardMaterial3D.new()
			m.albedo_color = c
			m.roughness = 0.6
			m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			_gib_mats.append(m)
	return _gib_mats[3] if bone_white else _gib_mats[randi() % 3]

# ---------------------------------------------------------------- particles

## A one-shot spray of square droplets along `dir`.
func burst(pos: Vector3, dir: Vector3, n: int, speed: float) -> void:
	if n <= 0 or _pool.is_empty():
		return
	var p: CPUParticles3D = _pool[_pool_i]
	_pool_i = (_pool_i + 1) % _pool.size()
	if p.amount != n:
		p.amount = n
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	p.direction = dir
	p.global_position = pos
	p.restart()

func _drops(n: int, life: float, speed: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -12.0, 0)
	# droplet size lives in the mesh: the Compatibility renderer drew per-particle scale on a
	# billboarded quad as a metre-wide square
	p.scale_amount_min = 0.55
	p.scale_amount_max = 1.3
	p.color = BLOOD
	p.mesh = _drop_mesh_get()
	return p

static func _drop_mesh_get() -> QuadMesh:
	if _drop_mesh == null:
		_drop_mesh = QuadMesh.new()
		_drop_mesh.size = Vector2(0.06, 0.06)
		_drop_mesh.material = _drop_material()
	return _drop_mesh

static func _drop_material() -> StandardMaterial3D:
	if _drop_mat == null:
		_drop_mat = StandardMaterial3D.new()
		_drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_drop_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_drop_mat.vertex_color_use_as_albedo = true
	return _drop_mat

# ---------------------------------------------------------------- splats

## Cast from `from` along `ray`; where it meets the map, leave a splat `size` across.
func _splat_ray(from: Vector3, ray: Vector3, size: float) -> void:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + ray, 1)
	var r := space.intersect_ray(q)
	if r.is_empty():
		return
	splat(r["position"], r["normal"], size)

func splat(pos: Vector3, normal: Vector3, size: float) -> void:
	if level() < 1:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _unit_quad
	mi.material_override = _splat_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var up := Vector3.FORWARD if absf(normal.y) > 0.9 else Vector3.UP
	# the quad faces +Z: point that along the surface normal, then spin it at random
	var bz := Basis.looking_at(-normal, up).rotated(normal, randf() * TAU)
	mi.global_transform = Transform3D(bz * Basis.from_scale(Vector3(size, size, 1.0)), pos + normal * (0.012 + 0.0004 * float(_splats.size() % 20)))
	_splats.append(mi)
	while _splats.size() > MAX_SPLATS:
		var old: Node = _splats.pop_front()
		if is_instance_valid(old):
			old.queue_free()

## Clean the map (a new match).
func clear() -> void:
	for s in _splats + _gibs:
		if is_instance_valid(s):
			s.queue_free()
	_splats.clear()
	_gibs.clear()

static func _splat_material() -> StandardMaterial3D:
	if _unit_quad == null:
		_unit_quad = QuadMesh.new()
	if _splat_tex.is_empty():
		for k in 4:
			var m := StandardMaterial3D.new()
			m.albedo_texture = _make_splat(k)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			m.roughness = 0.35
			_splat_tex.append(m)
	return _splat_tex[randi() % _splat_tex.size()]

## A 32 px splat: a blob with lumpy edges, satellite drops and a darker middle, hard alpha.
static func _make_splat(seed_i: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337 + seed_i * 97
	var sz := 32
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var blobs: Array = [[Vector2(16, 16), rng.randf_range(6.0, 8.5)]]
	for i in rng.randi_range(5, 9):
		var a := rng.randf() * TAU
		var d := rng.randf_range(6.0, 13.0)
		blobs.append([Vector2(16, 16) + Vector2(cos(a), sin(a)) * d, rng.randf_range(1.0, 3.2)])
	for y in sz:
		for x in sz:
			var p := Vector2(x + 0.5, y + 0.5)
			var inside := 0.0
			for b in blobs:
				inside = maxf(inside, 1.0 - p.distance_to(b[0]) / float(b[1]))
			if inside > 0.0:
				var c := BLOOD.lerp(BLOOD_DARK, clampf(inside * 1.4, 0.0, 1.0))
				img.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0))
	return ImageTexture.create_from_image(img)

static func _find_bone(sk: Skeleton3D, keys: Array) -> int:
	for i in sk.get_bone_count():
		var n := sk.get_bone_name(i).to_lower()
		for k in keys:
			if n.contains(k) and not n.contains("end") and not n.contains("top") and not n.contains("_0"):
				return i
	return -1
