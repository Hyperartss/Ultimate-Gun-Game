"""Convert the source map OBJ exports (Halo CE / Source rips) into self-contained GLB meshes
in metres, Y up, -Z forward, sitting on y = 0 so a map scene can drop them at the origin.

usage: blender -b --python tools/blender/convert_map.py -- [map_key ...]

The source sets are not in a common unit or up-axis, so each map carries its own:
  up    = the OBJ's up axis (Y for most exports, Z for the 3ds Max / Hammer ones)
  scale = metres per source unit, so a converted map comes out life sized
Textures are resolved from the OBJ's .mtl (paths in those files are Windows style and often
absolute), packed into the GLB, and materials whose name or .mtl `d` say they are alpha get a
transparent blend.
"""
import bpy, os, re, sys
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(ROOT, "assets", "maps")

MAPS = {
	# Halo CE rips: 1 world unit ~= 3.05 cm, exported Y up
	"beaver_creek": {"obj": "myassets/maps/Beaver Creek/Beaver Creek.obj", "up": "y", "scale": 0.0305},
	"snark_pit": {"obj": "myassets/maps/Snark_pit_map/Snark_Pit.obj", "up": "y", "scale": 0.0254},
	# export is a tenth of the other Halo rips (a ladder is 2670 units here, 376 on Beaver Creek), so
	# 0.00305 makes it a ~400 m outdoor map with 8 m ladders instead of a 4 km one.
	"ice_fields": {"obj": "myassets/maps/Ice Fields/Icefields.obj", "up": "y", "scale": 0.00305},
	# 3ds Max / Hammer rips: Z up
	"ratrace": {"obj": "myassets/maps/ratrace/ratrace.obj", "up": "z", "scale": 0.0254},
	"dust2": {"obj": "myassets/maps/Dust 2/Dust2.obj", "up": "z", "scale": 1.0},
}


def parse_mtl(path):
	"""newmtl name -> {tex, kd, alpha}"""
	out = {}
	cur = None
	for line in open(path, encoding="utf8", errors="ignore"):
		line = line.strip()
		if not line or line.startswith("#"):
			continue
		low = line.lower()
		if low.startswith("newmtl"):
			cur = line.split(None, 1)[1].strip()
			out[cur] = {"tex": None, "kd": (1.0, 1.0, 1.0), "alpha": 1.0}
		elif cur is None:
			continue
		elif low.startswith("map_kd"):
			out[cur]["tex"] = line.split(None, 1)[1].strip()
		elif low.startswith("kd "):
			try:
				v = [float(x) for x in line.split()[1:4]]
				out[cur]["kd"] = tuple(v) if len(v) == 3 else (1.0, 1.0, 1.0)
			except ValueError:
				pass
		elif low.startswith("d "):
			try:
				out[cur]["alpha"] = float(line.split()[1])
			except ValueError:
				pass
	return out


def norm(s):
	return "".join(c for c in s.lower() if c.isalnum())


def find_tex(folder, raw):
	if not raw:
		return None
	rel = raw.replace("\\", "/").strip().strip('"')
	cands = [os.path.join(folder, rel), os.path.join(folder, os.path.basename(rel))]
	for c in cands:
		if os.path.isfile(c):
			return c
	base = os.path.basename(rel).lower()
	for dp, _, fs in os.walk(folder):
		for f in fs:
			if f.lower() == base:
				return os.path.join(dp, f)
	return None


def make_mat(name, spec, folder):
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	nt = m.node_tree
	bsdf = nt.nodes.get("Principled BSDF")
	bsdf.inputs["Roughness"].default_value = 0.85
	bsdf.inputs["Metallic"].default_value = 0.0
	bsdf.inputs["Base Color"].default_value = (*spec["kd"], 1.0)
	tex = find_tex(folder, spec["tex"])
	blend = spec["alpha"] < 1.0 or "alpha" in name.lower()
	if tex:
		img = bpy.data.images.load(tex, check_existing=True)
		img.pack()
		t = nt.nodes.new("ShaderNodeTexImage")
		t.image = img
		t.location = (-400, 200)
		nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
		if blend:
			nt.links.new(t.outputs["Alpha"], bsdf.inputs["Alpha"])
	if blend:
		# Blender 4.2+ replaced blend_method with surface_render_method
		try:
			m.surface_render_method = 'DITHERED'
		except AttributeError:
			pass
		try:
			m.blend_method = 'BLEND'
		except (AttributeError, TypeError):
			pass
	return m, tex is not None


def build(key, cfg):
	obj = os.path.join(ROOT, cfg["obj"])
	folder = os.path.dirname(obj)
	bpy.ops.wm.read_factory_settings(use_empty=True)
	if cfg["up"] == "z":
		bpy.ops.wm.obj_import(filepath=obj, forward_axis='NEGATIVE_Y', up_axis='Z')
	else:
		bpy.ops.wm.obj_import(filepath=obj, forward_axis='NEGATIVE_Z', up_axis='Y')

	meshes = [o for o in bpy.data.objects if o.type == 'MESH']
	for o in meshes:
		o.select_set(True)
	bpy.context.view_layer.objects.active = meshes[0]
	if len(meshes) > 1:
		bpy.ops.object.join()
	o = bpy.context.view_layer.objects.active
	o.name = key

	mtl = {}
	for line in open(obj, encoding="utf8", errors="ignore"):
		if line.strip().lower().startswith("mtllib"):
			p = os.path.join(folder, line.split(None, 1)[1].strip().replace("\\", "/"))
			if os.path.isfile(p):
				mtl = parse_mtl(p)
			break
	if not mtl:
		for f in os.listdir(folder):
			if f.lower().endswith(".mtl"):
				mtl = parse_mtl(os.path.join(folder, f))
				break

	# drop helper geometry the Halo exporters add (bounding spheres on "wire_" materials)
	import bmesh
	bm = bmesh.new()
	bm.from_mesh(o.data)
	junk = {i for i, sl in enumerate(o.material_slots) if sl.material and sl.material.name.startswith("wire_")}
	if junk:
		bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in junk], context='FACES')
		bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
	bm.to_mesh(o.data)
	bm.free()

	# the OBJ importer rewrites material names (spaces become underscores, a "Material_" prefix is
	# added), so match on letters and digits only
	mtl_n = {norm(k): v for k, v in mtl.items()}

	textured = 0
	total = 0
	unmatched = []
	for slot in o.material_slots:
		name = slot.material.name if slot.material else ""
		lookup = re.sub(r"\.\d{3}$", "", name)
		spec = mtl.get(lookup) or mtl.get(name) or mtl_n.get(norm(lookup))
		if spec is None:
			n = norm(lookup)
			for k in mtl_n:
				if k and (n.endswith(k) or k.endswith(n) or k in n):
					spec = mtl_n[k]
					break
		if spec is None:
			spec = {"tex": None, "kd": (0.7, 0.7, 0.7), "alpha": 1.0}
			slot.material, ok = make_mat("%s_%s" % (key, lookup), spec, folder)
			unmatched.append(lookup)
		else:
			slot.material, ok = make_mat("%s_%s" % (key, lookup), spec, folder)
		total += 1
		textured += 1 if ok else 0

	# scale to metres, then sit the map on y = 0 with its footprint centred on the origin
	o.scale = (cfg["scale"],) * 3
	bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
	bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
	mn = Vector([min(v[i] for v in bb) for i in range(3)])
	mx = Vector([max(v[i] for v in bb) for i in range(3)])
	o.data.transform(Matrix.Translation(Vector((-(mn.x + mx.x) / 2.0, -(mn.y + mx.y) / 2.0, -mn.z))))
	o.location = (0, 0, 0)
	size = mx - mn

	os.makedirs(OUT, exist_ok=True)
	out = os.path.join(OUT, key + ".glb")
	# Images end up embedded in the .glb (Blender may also drop <map>_<material>.png side-cars next
	# to it; they are duplicates and get deleted, the glb alone is enough for Godot).
	bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_yup=True,
		export_image_format='AUTO', export_apply=True, export_normals=True, export_tangents=False)
	print("MAP %-14s size=(%.1f, %.1f, %.1f) m  polys=%d  materials=%d textured=%d -> %s"
		% (key, size.x, size.y, size.z, len(o.data.polygons), total, textured, out))
	if unmatched:
		print("    no .mtl entry for:", ", ".join(unmatched[:6]))


only = set(sys.argv[sys.argv.index("--") + 1:]) if "--" in sys.argv else set()
for key, cfg in MAPS.items():
	if only and key not in only:
		continue
	build(key, cfg)
