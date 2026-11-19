"""Convert the Halo / Half-Life OBJ weapons to self-contained GLBs with textures, metres, forward = Godot -Z.
usage: python3 convert_obj.py -- <src_root> <out_dir> [names...]"""
import bpy, sys, os, math
from mathutils import Vector, Matrix, Euler

args = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = args[0], args[1]
only = set(args[2:])

# rot = Euler degrees applied after import (Blender space: +Y becomes Godot -Z forward, +Z up)
MODELS = {
 "needler": {"obj": "halo guns/Needler/Needler.obj", "scale": 0.026, "rot": (90, 0, -90),
    "mats": {"needler_gun": ("halo guns/Needler/needler.png", 0), "needler_dull": ("halo guns/Needler/needler.png", 0),
             "needles": ("halo guns/Needler/needler needles.png", 2.5), "*": ("halo guns/Needler/needler.png", 0)}},
 "needler_fp": {"obj": "halo guns/Needler/FPNeedler.obj", "scale": 0.026, "rot": (90, 0, -90),
    "mats": {"needler_gun": ("halo guns/Needler/needler.png", 0), "needler_dull": ("halo guns/Needler/needler.png", 0),
             "needles": ("halo guns/Needler/needler needles.png", 2.5), "*": ("halo guns/Needler/needler.png", 0)}},
 "needle": {"obj": "halo guns/Needler/Needle projectile.obj", "scale": 0.012, "rot": (0, 0, 90),
    "mats": {"*": ("halo guns/Needler/needle plasma mask.png", 3.0)}},
 "energy_sword": {"obj": "halo guns/Energy Sword/Energy Sword.obj", "scale": 0.025, "rot": (0, 0, 90),
    "mats": {"es_blade_top": ("halo guns/Energy Sword/energy sword.png", 2.0), "*": ("halo guns/Energy Sword/energy sword.png", 0)}},
 "frag_grenade": {"obj": "halo guns/Grenades/frag grenade.obj", "scale": 0.016, "rot": (0, 0, 0),
    "mats": {"*": ("halo guns/Grenades/frag grenade.png", 0)}},
 "plasma_grenade": {"obj": "halo guns/Grenades/plasma grenade.obj", "scale": 0.02, "rot": (0, 0, 0),
    "mats": {"*": ("halo guns/Grenades/plasma grenade.png", 0.6)}},
 "crowbar": {"obj": "half life guns/crowbar/w_crowbar.obj", "scale": 0.0254, "rot": (0, 0, 0),
    "mats": {"crowbar_cyl": ("half life guns/crowbar/crowbar_cyl.png", 0), "head_uvw": ("half life guns/crowbar/head.png", 0)}},
 "gravity_gun": {"obj": "half life guns/Gravity Gun/gravity_gun.obj", "scale": 1.0, "rot": (-90, 0, 0),
    "mats": {"*": ("half life guns/Gravity Gun/w_physics_sheet.png", 0)}, "emit": "half life guns/Gravity Gun/w_physics_sheet_emissive.png"},
}

def make_mat(name, tex_path, emission, emit_tex=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    img = bpy.data.images.load(os.path.join(SRC, tex_path), check_existing=True)
    img.pack()
    t = nt.nodes.new("ShaderNodeTexImage"); t.image = img
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    if img.channels == 4 and "needles" in tex_path or "mask" in tex_path:
        nt.links.new(t.outputs["Alpha"], bsdf.inputs["Alpha"])
    bsdf.inputs["Roughness"].default_value = 0.7
    if emission > 0:
        nt.links.new(t.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emission
    if emit_tex:
        e = bpy.data.images.load(os.path.join(SRC, emit_tex), check_existing=True); e.pack()
        et = nt.nodes.new("ShaderNodeTexImage"); et.image = e
        nt.links.new(et.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 1.0
    return m

for key, cfg in MODELS.items():
    if only and key not in only:
        continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.obj_import(filepath=os.path.join(SRC, cfg["obj"]))
    objs = [o for o in bpy.data.objects if o.type == 'MESH']
    for o in objs:
        bpy.context.view_layer.objects.active = o
        o.select_set(True)
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = key
    # drop helper geometry (bounding spheres etc. on "wire_" materials)
    import bmesh
    bm = bmesh.new(); bm.from_mesh(o.data)
    junk = {i for i, sl in enumerate(o.material_slots) if sl.material and sl.material.name.startswith("wire_")}
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in junk], context='FACES')
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    bm.to_mesh(o.data); bm.free()
    # remove unused material slots / faces with "wire_" materials kept but textured
    for i, slot in enumerate(o.material_slots):
        mname = slot.material.name if slot.material else ""
        spec = cfg["mats"].get(mname, cfg["mats"].get("*"))
        if spec:
            slot.material = make_mat(f"{key}_{mname}", spec[0], spec[1], cfg.get("emit"))
    # transform: scale + rotate, then centre bbox on origin
    o.scale = (cfg["scale"],) * 3
    o.rotation_euler = Euler([math.radians(v) for v in cfg["rot"]])
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
    mn = Vector([min(v[i] for v in bb) for i in range(3)]); mx = Vector([max(v[i] for v in bb) for i in range(3)])
    centre = (mn + mx) / 2
    o.data.transform(Matrix.Translation(-centre))
    o.location = (0, 0, 0)
    print(f"{key}: size(x,y,z)=({mx.x-mn.x:.3f},{mx.y-mn.y:.3f},{mx.z-mn.z:.3f})")
    out = os.path.join(OUT, key + ".glb")
    bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_yup=True, export_image_format='AUTO')
    print("wrote", out)
