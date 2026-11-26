## Auto PSX-ify: turns any imported weapon model (OBJ / FBX / DAE / GLB) into one small ArrayMesh in
## the PS1 style the rest of the game uses.
##   - Everything is merged into one mesh, one surface per texture, rotated and scaled to a set size
##     and centred on its bounding box.
##   - Heavy / modern meshes (over `max_tris`) are decimated by vertex clustering: every vertex snaps
##     to the average of its cell on a coarse 3D grid and triangles that collapse are dropped. The grid
##     is made coarser until the triangle budget fits, which also gives the wobbly, faceted PS1 look.
##   - Textures are shrunk (128 px on decimated models, 256 max otherwise), cut to 15-bit colour and
##     drawn with nearest filtering. No normal / roughness maps.
## Called by tools/build_assets.gd; the result is saved to res://weapons/models/src/<id>.res.
class_name PsxBake

const OUT := "res://weapons/models/src/"

## opt keys:
##   rot        Vector3 deg, applied first so the barrel / blade points along -Z and up is +Y
##   length     size of the result along Z in metres (or `height` along Y for upright models)
##   tex        String (every surface) or {substring of surface name: path}; overrides the model's own
##   emit       {substring: path} emission maps (or String)
##   color      {substring: Color} flat colours for surfaces without a texture
##   unshaded   [substrings] surfaces drawn unshaded (glows, blades)
##   drop       [substrings] surfaces / nodes to leave out (lods, collision, extra copies)
##   max_tris   decimation budget (default 1800). psx: true forces the PSX pass, false skips it.
##   tex_size   texture cap in px
static func bake(id: String, src: String, opt: Dictionary = {}) -> ArrayMesh:
	var groups := _collect(src, opt)          # key -> {pos: PackedVector3Array, uv: PackedVector2Array, nrm, mat}
	if opt.has("clip"):
		_clip(groups, opt["clip"])
	if opt.get("center_parts", false):
		_center_parts(groups)
	# orient + normalise: `dir` = the model's barrel / blade direction, `up` = its top (or Euler `rot`)
	var r: Vector3 = opt.get("rot", Vector3.ZERO)
	var rot := Basis.from_euler(Vector3(deg_to_rad(r.x), deg_to_rad(r.y), deg_to_rad(r.z)))
	if opt.has("dir"):
		var d := (opt["dir"] as Vector3).normalized()
		var u: Vector3 = opt.get("up", Vector3.UP)
		u = (u - d * u.dot(d)).normalized()
		# rows: where the model's axes go. model d -> -Z, model u -> +Y
		var from := Basis(d.cross(u), u, -d)        # columns: right, up, back in model space
		rot = from.inverse()
		if r != Vector3.ZERO:
			rot = Basis.from_euler(Vector3(deg_to_rad(r.x), deg_to_rad(r.y), deg_to_rad(r.z))) * rot
	var bb := AABB()
	var first := true
	var tris := 0
	for k in groups:
		var g: Dictionary = groups[k]
		var pos: PackedVector3Array = g["pos"]
		var nrm: PackedVector3Array = g["nrm"]
		for i in pos.size():
			pos[i] = rot * pos[i]
			if i < nrm.size():
				nrm[i] = rot * nrm[i]
			if first:
				bb = AABB(pos[i], Vector3.ZERO)
				first = false
			else:
				bb = bb.expand(pos[i])
		g["pos"] = pos
		g["nrm"] = nrm
		tris += pos.size() / 3
	var s := 1.0
	if opt.has("height"):
		s = float(opt["height"]) / maxf(bb.size.y, 1e-6)
	elif opt.has("width"):
		s = float(opt["width"]) / maxf(bb.size.x, 1e-6)
	else:
		s = float(opt.get("length", 0.5)) / maxf(bb.size.z, 1e-6)
	var centre := bb.get_center()
	for k in groups:
		var pos: PackedVector3Array = groups[k]["pos"]
		for i in pos.size():
			pos[i] = (pos[i] - centre) * s
		groups[k]["pos"] = pos
	var size := bb.size * s
	var budget: int = opt.get("max_tris", 1800)
	var psx: bool = opt.get("psx", tris > budget)
	if psx and tris > budget:
		_decimate(groups, size, budget)
	var mesh := ArrayMesh.new()
	var cap: int = opt.get("tex_size", 128 if psx else 256)
	var keys := groups.keys()
	keys.sort()
	for k in keys:
		var g: Dictionary = groups[k]
		var pos: PackedVector3Array = g["pos"]
		if pos.size() < 3:
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos
		arrays[Mesh.ARRAY_TEX_UV] = g["uv"]
		var nrm: PackedVector3Array = g["nrm"]
		if g.get("flat", false) or nrm.size() != pos.size():
			nrm = _flat_normals(pos)
		arrays[Mesh.ARRAY_NORMAL] = nrm
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _material(k, g, opt, cap))
		mesh.surface_set_name(mesh.get_surface_count() - 1, k)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var path := OUT + id + ".res"
	ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)
	var out_tris := 0
	for i in mesh.get_surface_count():
		out_tris += mesh.surface_get_array_len(i) / 3
	print("  psx_bake %s: %d -> %d tris%s, %s m" % [id, tris, out_tris, " (PSX pass)" if psx else "", str(size.snapped(Vector3.ONE * 0.001))])
	return load(path)

static func _has(name: String, list) -> bool:
	for sub in list:
		if name.to_lower().contains(String(sub).to_lower()):
			return true
	return false

static func _lookup(name: String, d, default = null):
	if d is String or d is Color:
		return d
	if d is Dictionary:
		for sub in d:
			if sub == "*" or name.to_lower().contains(String(sub).to_lower()):
				return d[sub]
	return default

# ---------------------------------------------------------------- gather

static func _collect(src: String, opt: Dictionary) -> Dictionary:
	var res = load(src)
	var root: Node
	if res is Mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = res
		root = mi
	else:
		root = (res as PackedScene).instantiate()
	var groups := {}
	var stack := [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var e: Array = stack.pop_back()
		var n: Node = e[0]
		var xf: Transform3D = e[1]
		if n is Node3D and n != root:
			xf = xf * (n as Node3D).transform
		if _has(String(n.name), opt.get("drop", [])):
			continue
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and (n as MeshInstance3D).visible:
			var mi := n as MeshInstance3D
			for si in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(si)
				var key: String = (mi.mesh as ArrayMesh).surface_get_name(si) if mi.mesh is ArrayMesh else ""
				if mat != null and mat.resource_name != "":
					key = mat.resource_name
				if key == "":
					key = "surface"
				if _has(key, opt.get("drop", [])):
					continue
				_append(groups, key, mi.mesh.surface_get_arrays(si), xf, mat)
		for c in n.get_children():
			stack.append([c, xf])
	root.free()
	return groups

static func _append(groups: Dictionary, key: String, arr: Array, xf: Transform3D, mat: Material) -> void:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n = arr[Mesh.ARRAY_NORMAL]
	var uv = arr[Mesh.ARRAY_TEX_UV]
	var idx = arr[Mesh.ARRAY_INDEX]
	if not groups.has(key):
		groups[key] = {"pos": PackedVector3Array(), "uv": PackedVector2Array(), "nrm": PackedVector3Array(), "mat": mat}
	var g: Dictionary = groups[key]
	var pos: PackedVector3Array = g["pos"]
	var guv: PackedVector2Array = g["uv"]
	var gn: PackedVector3Array = g["nrm"]
	var nb := xf.basis.inverse().transposed()
	var order: PackedInt32Array
	if idx != null and (idx as PackedInt32Array).size() > 0:
		order = idx
	else:
		order = PackedInt32Array(range(v.size()))
	for t in range(0, order.size() - 2, 3):
		# Godot winding is clockwise; keep it as imported
		for c in 3:
			var i: int = order[t + c]
			pos.append(xf * v[i])
			guv.append((uv as PackedVector2Array)[i] if uv != null and (uv as PackedVector2Array).size() > i else Vector2.ZERO)
			if n != null and (n as PackedVector3Array).size() > i:
				gn.append((nb * (n as PackedVector3Array)[i]).normalized())
	g["pos"] = pos
	g["uv"] = guv
	g["nrm"] = gn

## Keep only triangles whose centre is inside `box` (raw model coordinates).
static func _clip(groups: Dictionary, box: AABB) -> void:
	for k in groups:
		var g: Dictionary = groups[k]
		var pos: PackedVector3Array = g["pos"]
		var uv: PackedVector2Array = g["uv"]
		var nrm: PackedVector3Array = g["nrm"]
		var np := PackedVector3Array(); var nu := PackedVector2Array(); var nn := PackedVector3Array()
		for t in range(0, pos.size() - 2, 3):
			if box.has_point((pos[t] + pos[t + 1] + pos[t + 2]) / 3.0):
				for c in 3:
					np.append(pos[t + c]); nu.append(uv[t + c])
					if nrm.size() == pos.size(): nn.append(nrm[t + c])
		g["pos"] = np; g["uv"] = nu; g["nrm"] = nn

## Some view-model rips spread their parts out in depth (they only had to look right from the
## camera). Re-centre every connected part on z = 0.
static func _center_parts(groups: Dictionary) -> void:
	var all := []
	for k in groups:
		var pos: PackedVector3Array = groups[k]["pos"]
		for t in range(0, pos.size() - 2, 3):
			all.append([k, t])
	var par := range(all.size())
	var find := func(a: int) -> int:
		while par[a] != a:
			par[a] = par[par[a]]
			a = par[a]
		return a
	var seen := {}
	for i in all.size():
		var pos: PackedVector3Array = groups[all[i][0]]["pos"]
		for c in 3:
			var key := pos[all[i][1] + c].snapped(Vector3.ONE * 0.0001)
			if seen.has(key):
				var a: int = find.call(i)
				var b: int = find.call(seen[key])
				if a != b: par[a] = b
			else:
				seen[key] = i
	var zr := {}
	for i in all.size():
		var r: int = find.call(i)
		var pos: PackedVector3Array = groups[all[i][0]]["pos"]
		for c in 3:
			var z := pos[all[i][1] + c].z
			if zr.has(r): zr[r] = Vector2(minf(zr[r].x, z), maxf(zr[r].y, z))
			else: zr[r] = Vector2(z, z)
	var shift := {}
	for i in all.size():
		var r: int = find.call(i)
		shift[str(all[i][0]) + ":" + str(all[i][1])] = (zr[r].x + zr[r].y) * 0.5
	for k in groups:
		var pos: PackedVector3Array = groups[k]["pos"]
		for t in range(0, pos.size() - 2, 3):
			var mid: float = shift.get(str(k) + ":" + str(t), 0.0)
			for c in 3:
				pos[t + c] = pos[t + c] - Vector3(0, 0, mid)
		groups[k]["pos"] = pos

# ---------------------------------------------------------------- decimation (vertex clustering)

static func _decimate(groups: Dictionary, size: Vector3, budget: int) -> void:
	var longest := maxf(size.x, maxf(size.y, size.z))
	var orig := {}
	for k in groups:
		orig[k] = [groups[k]["pos"], groups[k]["uv"]]
	for res in [96, 80, 68, 58, 50, 44, 38, 33, 28, 24, 20]:
		var cell := longest / float(res)
		# cluster centres: average of every vertex in a cell (all surfaces share the grid so seams stay shut)
		var sums := {}
		for k in orig:
			var pos: PackedVector3Array = orig[k][0]
			for p in pos:
				var key := Vector3i((p / cell).floor())
				if sums.has(key):
					sums[key] += Vector4(p.x, p.y, p.z, 1.0)
				else:
					sums[key] = Vector4(p.x, p.y, p.z, 1.0)
		var total := 0
		var out := {}
		for k in orig:
			var pos: PackedVector3Array = orig[k][0]
			var uv: PackedVector2Array = orig[k][1]
			var np := PackedVector3Array()
			var nu := PackedVector2Array()
			var seen := {}
			for t in range(0, pos.size() - 2, 3):
				var a := Vector3i((pos[t] / cell).floor())
				var b := Vector3i((pos[t + 1] / cell).floor())
				var c := Vector3i((pos[t + 2] / cell).floor())
				if a == b or b == c or a == c:
					continue
				var sig := [a, b, c]
				sig.sort()
				var hk := str(sig)
				if seen.has(hk):
					continue
				seen[hk] = true
				for q in [[a, t], [b, t + 1], [c, t + 2]]:
					var s4: Vector4 = sums[q[0]]
					np.append(Vector3(s4.x, s4.y, s4.z) / s4.w)
					nu.append(uv[q[1]])
			out[k] = [np, nu]
			total += np.size() / 3
		if total <= budget or res == 20:
			for k in out:
				groups[k]["pos"] = out[k][0]
				groups[k]["uv"] = out[k][1]
				groups[k]["nrm"] = PackedVector3Array()
				groups[k]["flat"] = true
			return

static func _flat_normals(pos: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(pos.size())
	for t in range(0, pos.size() - 2, 3):
		# Godot front faces wind clockwise
		var nn := (pos[t + 2] - pos[t]).cross(pos[t + 1] - pos[t])
		nn = nn.normalized() if nn.length() > 1e-12 else Vector3.UP
		out[t] = nn
		out[t + 1] = nn
		out[t + 2] = nn
	return out

# ---------------------------------------------------------------- textures / materials

static func _material(key: String, g: Dictionary, opt: Dictionary, cap: int) -> StandardMaterial3D:
	var src_mat: Material = g["mat"]
	var m := StandardMaterial3D.new()
	m.resource_name = key
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.roughness = 1.0
	m.metallic_specular = 0.25
	m.set_meta("keep", true)
	var img: Image = null
	var tp = _lookup(key, opt.get("tex", null))
	if tp is String and tp != "":
		img = _load_image(tp)
	elif src_mat is BaseMaterial3D and (src_mat as BaseMaterial3D).albedo_texture != null:
		img = (src_mat as BaseMaterial3D).albedo_texture.get_image()
	var col = _lookup(key, opt.get("color", null))
	if col is Color:
		m.albedo_color = col
	elif src_mat is BaseMaterial3D and img == null:
		m.albedo_color = (src_mat as BaseMaterial3D).albedo_color
	if img != null:
		var tex := _psx_texture(img, cap)
		m.albedo_texture = tex
		if img.detect_alpha() != Image.ALPHA_NONE and opt.get("alpha", true):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if opt.get("two_sided", false):
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ep = _lookup(key, opt.get("emit", null))
	if ep is String and ep != "":
		var ei := _load_image(ep)
		if ei != null:
			m.emission_enabled = true
			m.emission_texture = _psx_texture(ei, cap)
			m.emission = Color.WHITE
			m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			m.emission_energy_multiplier = 1.5
	if _has(key, opt.get("unshaded", [])):
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m

static func _load_image(path: String) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null:
		push_warning("psx_bake: can't read " + path)
	return img

static func _psx_texture(src: Image, cap: int) -> ImageTexture:
	var img := src.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	if maxi(w, h) > cap:
		var f := float(cap) / maxi(w, h)
		img.resize(maxi(1, int(w * f)), maxi(1, int(h * f)), Image.INTERPOLATE_LANCZOS)
	# 15-bit colour (5 bits a channel), alpha cut to on / off
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			img.set_pixel(x, y, Color(roundf(c.r * 31.0) / 31.0, roundf(c.g * 31.0) / 31.0, roundf(c.b * 31.0) / 31.0, 1.0 if c.a > 0.5 else 0.0))
	return ImageTexture.create_from_image(img)
