"""Bake + export the Retro Weapons Pack first-person arms+gun animations to GLB.
usage: python3 export_fp.py <blend> <out.glb> <gun_key> <arms_texture>"""
import bpy, sys, os

blend, out, gun_key, arms_tex, tp_out = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.open_mainfile(filepath=blend)
scn = bpy.context.scene

# game anim name -> {object name: [base action(s)..., top action]}
TABLES = {
 "pistol": {"gun": "Pistol_01_Armature", "anims": {
   "idle":        {"A": ["Arms_BasePose"], "G": ["Pistol_IdlePose", "Pistol_Breathing"]},
   "fire":        {"A": ["Arms_Fire"], "G": ["Pistol_IdlePose", "Pistol_Fire"]},
   "ads_in":      {"A": ["Arms_AimPose"], "G": ["Pistol_IdlePose", "Pistol_AimStart"]},
   "ads_idle":    {"A": ["Arms_AimPose"], "G": ["Pistol_IdlePose", "Pistol_Breathing_Aiming"]},
   "ads_fire":    {"A": ["Arms_FireAiming"], "G": ["Pistol_IdlePose", "Pistol_Aiming_Fire"]},
   "ads_out":     {"A": ["Arms_BasePose"], "G": ["Pistol_IdlePose", "Pistol_AimEnd"]},
   "reload":      {"A": ["Arms_Reload"], "G": ["Pistol_IdlePose", "Pistol_Reload"]},
   "draw":        {"A": ["Arms_Draw"], "G": ["Pistol_IdlePose", "Pistol_Draw"]},
   "hide":        {"A": ["Arms_Hide"], "G": ["Pistol_IdlePose", "Pistol_Hide"]},
   "walk":        {"A": ["Arms_BasePose"], "G": ["Pistol_IdlePose", "Pistol_Walk"]},
   "ads_walk":    {"A": ["Arms_AimPose"], "G": ["Pistol_IdlePose", "Pistol_Walk_Aiming"]},
   "sprint":      {"A": ["Arms_BasePose"], "G": ["Pistol_IdlePose", "Pistol_Run"]},
   "crouch_idle": {"A": ["Arms_BasePose"], "G": ["Pistol_IdlePose", "Pistol_Breathing_Crouching"]},
   "crouch_walk": {"A": ["Arms_BasePose"], "G": ["Pistol_IdlePose", "Pistol_Walk_Crouching"]},
   "melee":       {"A": ["Arms_BasePose"], "G": ["Pistol_IdlePose", "Pistol_Interaction"]},
 }},
 "rifle": {"gun": "Rifle_01_Armature", "anims": {
   "idle":        {"A": ["Arms_BasePose"], "G": ["Rifle_BasePose", "Rifle_Breathing"]},
   "fire":        {"A": ["Arms_Fire"], "G": ["Rifle_BasePose", "Rifle_Fire"]},
   "ads_in":      {"A": ["Arms_AimStart"], "G": ["Rifle_BasePose", "Rifle_AimStart"]},
   "ads_idle":    {"A": ["Arms_AimPose"], "G": ["Rifle_BasePose", "Rifle_AimPose", "Rifle_Breathing_Aiming"]},
   "ads_fire":    {"A": ["Arms_AimFireAiming"], "G": ["Rifle_BasePose", "Rifle_AimPose", "Rifle_AimFire"]},
   "ads_out":     {"A": ["Arms_AimEnd"], "G": ["Rifle_BasePose", "Rifle_AimEnd"]},
   "reload":      {"A": ["Arms_Reload"], "G": ["Rifle_BasePose", "Rifle_Reload"]},
   "draw":        {"A": ["Arms_Draw"], "G": ["Rifle_BasePose", "Rifle_Draw"]},
   "hide":        {"A": ["Arms_Hide"], "G": ["Rifle_BasePose", "Rifle_Hide"]},
   "walk":        {"A": ["Arms_BasePose"], "G": ["Rifle_BasePose", "Rifle_Walk"]},
   "ads_walk":    {"A": ["Arms_AimPose"], "G": ["Rifle_BasePose", "Rifle_Walk_Aiming"]},
   "sprint":      {"A": ["Arms_BasePose"], "G": ["Rifle_BasePose", "Rifle_Run"]},
   "crouch_idle": {"A": ["Arms_BasePose"], "G": ["Rifle_BasePose", "Rifle_Breathing_Crouching"]},
   "crouch_walk": {"A": ["Arms_BasePose"], "G": ["Rifle_BasePose", "Rifle_Walk_Crouching"]},
   "melee":       {"A": ["Arms_BasePose"], "G": ["Rifle_BasePose", "Rifle_Interact"]},
 }},
 "shotgun": {"gun": "Shotgun_01_Armature", "anims": {
   "idle":          {"A": ["arms_basePose"], "G": ["shotgun01_BasePose"], "E": ["movement_basePose", "movement_breathing"]},
   "fire":          {"A": ["arms_Fire"], "G": ["shotgun01_BasePose", "shotgun01_fire"], "E": ["movement_basePose", "movement_Fire"]},
   "ads_in":        {"A": ["arms_basePose"], "G": ["shotgun01_AimStart"], "E": ["movement_basePose"]},
   "ads_idle":      {"A": ["arms_basePose"], "G": ["shotgun01_AimPose"], "E": ["movement_basePose", "movement_breathing"]},
   "ads_fire":      {"A": ["arms_Fire"], "G": ["shotgun01_AimPose", "shotgun01_fire_Aiming"], "E": ["movement_basePose", "movement_Fire_Aiming"]},
   "ads_out":       {"A": ["arms_basePose"], "G": ["shotgun01_AimEnd"], "E": ["movement_basePose"]},
   "reload_start":  {"A": ["arms_ReloadStart"], "G": ["shotgun01_BasePose", "shotgun01_ReloadStart"], "E": ["movement_basePose", "movement_ReloadStart"]},
   "reload_step":   {"A": ["arms_ReloadStep"], "G": ["shotgun01_BasePose", "shotgun01_ReloadStep"], "E": ["movement_basePose", "movement_ReloadStep"]},
   "reload_end":    {"A": ["arms_ReloadEnd"], "G": ["shotgun01_BasePose", "shotgun01_ReloadEnd"], "E": ["movement_basePose", "movement_ReloadEnd"]},
   "draw":          {"A": ["arms_DrawWeapon"], "G": ["shotgun01_BasePose"], "E": ["movement_basePose", "movement_DrawWeapon"]},
   "hide":          {"A": ["arms_HideWeapon"], "G": ["shotgun01_BasePose"], "E": ["movement_basePose", "movement_hideWeapon"]},
   "walk":          {"A": ["arms_basePose"], "G": ["shotgun01_BasePose"], "E": ["movement_basePose", "movement_walking"]},
   "ads_walk":      {"A": ["arms_basePose"], "G": ["shotgun01_AimPose"], "E": ["movement_basePose", "movement_walking_Aiming"]},
   "sprint":        {"A": ["arms_basePose"], "G": ["shotgun01_BasePose"], "E": ["movement_basePose", "movement_running"]},
   "crouch_idle":   {"A": ["arms_basePose"], "G": ["shotgun01_CrouchPose"], "E": ["movement_basePose", "movement_breathing"]},
   "melee":         {"A": ["arms_basePose"], "G": ["shotgun01_BasePose"], "E": ["movement_basePose", "movement_Interaction"]},
 }},
 "smg": {"gun": "SMG_01_Armature", "anims": {
   "idle":        {"A": ["Arms_BasePose"], "G": ["Smg_BasePose", "Smg_Breathing"], "E": ["BasePose"]},
   "fire":        {"A": ["Arms_Fire"], "G": ["Smg_BasePose", "Smg_Fire"], "E": ["BasePose"]},
   "ads_in":      {"A": ["Arms_BasePose"], "G": ["Smg_BasePose"], "E": ["BasePose", "AimStart"]},
   "ads_idle":    {"A": ["Arms_BasePose"], "G": ["Smg_BasePose", "Smg_BreathingAiming"], "E": ["AimPose"]},
   "ads_fire":    {"A": ["Arms_Fire"], "G": ["Smg_BasePose", "Smg_FireAiming"], "E": ["AimPose"]},
   "ads_out":     {"A": ["Arms_BasePose"], "G": ["Smg_BasePose"], "E": ["BasePose", "AimEnd"]},
   "reload":      {"A": ["Arms_Reload"], "G": ["Smg_BasePose", "Smg_Reload"], "E": ["BasePose"]},
   "draw":        {"A": ["Arms_Draw"], "G": ["Smg_BasePose", "Smg_Draw"], "E": ["BasePose"]},
   "hide":        {"A": ["Arms_Hide"], "G": ["Smg_BasePose", "Smg_Hide"], "E": ["BasePose"]},
   "walk":        {"A": ["Arms_BasePose"], "G": ["Smg_BasePose", "Smg_Walk"], "E": ["BasePose"]},
   "ads_walk":    {"A": ["Arms_BasePose"], "G": ["Smg_BasePose", "Smg_WalkAiming"], "E": ["AimPose"]},
   "sprint":      {"A": ["Arms_BasePose"], "G": ["Smg_BasePose", "Smg_Run"], "E": ["BasePose"]},
   "crouch_idle": {"A": ["Arms_BasePose"], "G": ["Smg_BasePose", "Smg_Breathing"], "E": ["CrouchPose"]},
   "melee":       {"A": ["Arms_BasePose"], "G": ["Smg_BasePose", "Smg_Interaction"], "E": ["BasePose"]},
 }},
}
T = TABLES[gun_key]
arms = bpy.data.objects["Arms_Armature"]
gun = bpy.data.objects[T["gun"]]
empty = bpy.data.objects.get("Empty")
objs = {"A": arms, "G": gun}
if empty is not None:
    objs["E"] = empty

def clear_anim(o):
    if o.animation_data is None:
        o.animation_data_create()
    ad = o.animation_data
    ad.action = None
    for t in list(ad.nla_tracks):
        ad.nla_tracks.remove(t)

def set_layers(o, names):
    """Base actions go into NLA tracks (bottom-up), the last one becomes the active action."""
    clear_anim(o)
    ad = o.animation_data
    for nm in names[:-1]:
        tr = ad.nla_tracks.new()
        st = tr.strips.new(nm, 1, bpy.data.actions[nm])
        st.blend_type = 'REPLACE'
        st.extrapolation = 'HOLD'
    top = bpy.data.actions[names[-1]]
    ad.action = top
    ad.action_extrapolation = 'HOLD'
    ad.action_blend_type = 'REPLACE'

def length_of(spec):
    n = 1
    for key, names in spec.items():
        for nm in names:
            a = bpy.data.actions[nm]
            n = max(n, int(round(a.frame_range[1])))
    return n

# Pose/constraint state to start every clip from. Baking a clip leaves the rig on that clip's
# last frame, so without this anything the next clip does not animate (constraint influences,
# unkeyed bones) is inherited from the previous clip - which is what baked a dead-straight left
# arm into the shotgun's draw even though that clip is fine on its own.
SAVED_POSE = {}
SAVED_CONS = {}


def save_pose():
    for o in objs.values():
        if o.type != 'ARMATURE':
            continue
        SAVED_POSE[o.name] = {pb.name: (tuple(pb.location), tuple(pb.rotation_quaternion),
                                        tuple(pb.rotation_euler), tuple(pb.scale))
                              for pb in o.pose.bones}
        SAVED_CONS[o.name] = {(pb.name, c.name): (c.influence, c.mute)
                              for pb in o.pose.bones for c in pb.constraints}


def restore_pose():
    for o in objs.values():
        if o.type != 'ARMATURE':
            continue
        bones = SAVED_POSE.get(o.name, {})
        for pb in o.pose.bones:
            v = bones.get(pb.name)
            if v is not None:
                pb.location, pb.rotation_quaternion, pb.rotation_euler, pb.scale = v
        cons = SAVED_CONS.get(o.name, {})
        for pb in o.pose.bones:
            for c in pb.constraints:
                v = cons.get((pb.name, c.name))
                if v is not None:
                    c.influence, c.mute = v


# The left-hand IK control has two "Child Of" gun-parent constraints and the pack's clips animate
# them inconsistently. arms_ReloadStep animates only "Child Of.001", so "Child Of" keeps the
# default (1.0), the gun transform is applied twice, the control lands ~87 cm from the shoulder
# and the IK chain bakes a dead-straight arm (the pump reload). Only that clip needs the fix.
ARM_CONSTRAINT_FIX = {"arms_ReloadStep": {"Child Of": 0.0}}


def apply_constraint_fix():
    ad = arms.animation_data
    if ad is None or ad.action is None:
        return
    fix = ARM_CONSTRAINT_FIX.get(ad.action.name)
    if not fix:
        return
    pb = arms.pose.bones.get("ctrl_HandIK_l")
    if pb is None:
        return
    for cname, value in fix.items():
        c = pb.constraints.get(cname)
        if c is not None:
            c.influence = value

# Materials: arms texture + flat colours for guns (pack textures missing).
img = bpy.data.images.load(arms_tex)
for o in bpy.data.objects:
    if o.type != 'MESH':
        continue
    if o.name == "FPS_Arms_Mesh":
        m = bpy.data.materials.new("FP_Arms")
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        tex = m.node_tree.nodes.new("ShaderNodeTexImage"); tex.image = img; tex.interpolation = 'Closest'
        m.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 1.0
        o.data.materials.clear(); o.data.materials.append(m)
    else:
        for slot in o.material_slots:
            if slot.material is None:
                continue
            nm = slot.material.name.lower()
            m = slot.material
            m.use_nodes = True
            bsdf = m.node_tree.nodes.get("Principled BSDF")
            for n in list(m.node_tree.nodes):
                if n.type == 'TEX_IMAGE':
                    m.node_tree.nodes.remove(n)
            if bsdf:
                col = (0.55, 0.42, 0.18, 1) if "projectile" in nm else (0.16, 0.17, 0.19, 1)
                bsdf.inputs["Base Color"].default_value = col
                bsdf.inputs["Roughness"].default_value = 0.6 if "projectile" not in nm else 0.4
                bsdf.inputs["Metallic"].default_value = 0.6

# ---- Third-person static gun + muzzle, measured in the idle pose -------------------
from mathutils import Vector, Matrix
idle = T["anims"]["idle"]
for k, o in objs.items():
    set_layers(o, idle[k]) if idle.get(k) else clear_anim(o)
scn.frame_set(1)
dg = bpy.context.evaluated_depsgraph_get()
cam = next(o for o in bpy.data.objects if o.type == 'CAMERA')
cm = cam.matrix_world
fwd = (cm.to_3x3() @ Vector((0, 0, -1))).normalized()
up = (cm.to_3x3() @ Vector((0, 1, 0))).normalized()
right = fwd.cross(up).normalized()
arm_eval = arms.evaluated_get(dg)
grip = arm_eval.matrix_world @ arm_eval.pose.bones["hand_r"].head
gun_meshes = [o for o in bpy.data.objects if o.type == 'MESH' and o.parent == gun and o.visible_get()
              and "Magazine2" not in o.name and "MagazineEmpty" not in o.name and "OneBullet" not in o.name]
# muzzle = furthest-forward vertex of the gun (idle pose)
best, tip = -1e9, Vector()
for o in gun_meshes:
    ev = o.evaluated_get(dg)
    me = ev.to_mesh()
    for v in me.vertices:
        w = ev.matrix_world @ v.co
        d = w.dot(fwd)
        if d > best:
            best, tip = d, w
    ev.to_mesh_clear()
# centre the muzzle laterally on the barrel: average of verts within 1 unit of the tip plane
acc, n = Vector(), 0
for o in gun_meshes:
    ev = o.evaluated_get(dg); me = ev.to_mesh()
    for v in me.vertices:
        w = ev.matrix_world @ v.co
        if best - w.dot(fwd) < 1.0:
            acc += w; n += 1
    ev.to_mesh_clear()
tip = acc / max(n, 1)
basis = Matrix((right, fwd, up))          # rows: world -> (x=right, y=forward(+Y), z=up)
tp_coll = bpy.data.collections.new("TP"); scn.collection.children.link(tp_coll)
for o in gun_meshes:
    ev = o.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev)
    xf = ev.matrix_world
    for v in me.vertices:
        v.co = (basis @ ((xf @ v.co) - grip)) * 0.01
    me.update()
    so = bpy.data.objects.new("TP_" + o.name, me)
    tp_coll.objects.link(so)
mz = bpy.data.objects.new("Muzzle", None); mz.location = (basis @ (tip - grip)) * 0.01; tp_coll.objects.link(mz)
print("grip", tuple(grip), "tip", tuple(tip), "muzzle_local", tuple(mz.location))
lc = bpy.context.view_layer.layer_collection.children["TP"]
bpy.context.view_layer.active_layer_collection = lc
bpy.ops.export_scene.gltf(filepath=tp_out, export_format='GLB', use_active_collection=True, export_animations=False, export_yup=True)
print("TP DONE", tp_out)
scn.collection.children.unlink(tp_coll)
# first-person muzzle empty parented to the gun's Main bone
fpm = bpy.data.objects.new("Muzzle", None)
scn.collection.objects.link(fpm)
main_bone = "Main" if "Main" in gun.data.bones else gun.data.bones[0].name
fpm.parent = gun; fpm.parent_type = 'BONE'; fpm.parent_bone = main_bone
gun_eval = gun.evaluated_get(dg)
pb = gun_eval.pose.bones[main_bone]
bone_world = gun_eval.matrix_world @ pb.matrix @ Matrix.Translation((0, pb.length, 0))
fpm.matrix_parent_inverse = bone_world.inverted()
fpm.matrix_world = Matrix.Translation(tip)
fpm.matrix_basis = bone_world.inverted() @ Matrix.Translation(tip)
fpm.matrix_parent_inverse = Matrix.Identity(4)

save_pose()

baked = {}  # anim -> {objkey: action}
for anim, spec in T["anims"].items():
    for k, o in objs.items():
        set_layers(o, spec.get(k, []) or [None]) if spec.get(k) else clear_anim(o)
    restore_pose()
    end = max(2, length_of(spec))
    apply_constraint_fix()
    scn.frame_start, scn.frame_end = 1, end
    result = {}
    for k, o in objs.items():
        bpy.ops.object.mode_set(mode='OBJECT') if bpy.context.object and bpy.context.object.mode != 'OBJECT' else None
        for ob in bpy.context.view_layer.objects:
            ob.select_set(False)
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        if o.type == 'ARMATURE':
            bpy.ops.object.mode_set(mode='POSE')
            bpy.ops.pose.select_all(action='SELECT')
        bpy.ops.nla.bake(frame_start=1, frame_end=end, step=1, only_selected=False, visual_keying=True,
                         clear_constraints=False, clear_parents=False, use_current_action=False,
                         bake_types={'POSE', 'OBJECT'} if o.type == 'ARMATURE' else {'OBJECT'})
        if o.type == 'ARMATURE':
            bpy.ops.object.mode_set(mode='OBJECT')
        act = o.animation_data.action
        act.name = f"BAKE_{anim}_{k}"
        act.use_fake_user = True
        result[k] = act
    baked[anim] = (result, end)
    print("baked", anim, end)

# Strip constraints now that everything is baked.
for o in objs.values():
    o.constraints.clear() if hasattr(o.constraints, "clear") else [o.constraints.remove(c) for c in list(o.constraints)]
    if o.type == 'ARMATURE':
        for pb in o.pose.bones:
            for c in list(pb.constraints):
                pb.constraints.remove(c)

# Put baked actions in NLA tracks named after the game anim (merged across objects on export).
for o in objs.values():
    clear_anim(o)
for anim, (res, end) in baked.items():
    for k, act in res.items():
        tr = objs[k].animation_data.nla_tracks.new()
        tr.name = anim
        st = tr.strips.new(anim, 1, act)
        tr.mute = False

# Remove everything that isn't the arms, the gun, the empty or their meshes.
keep = {arms, gun, fpm} | ({empty} if empty else set())
for o in list(bpy.data.objects):
    if o.type == 'MESH' and o.parent in (arms, gun) and "Magazine2" not in o.name and "MagazineEmpty" not in o.name and "OneBullet" not in o.name:
        keep.add(o)
for o in list(bpy.data.objects):
    if o not in keep:
        bpy.data.objects.remove(o, do_unlink=True)
for o in bpy.data.objects:
    o.hide_viewport = False
    o.hide_render = False
    try:
        o.hide_set(False)
    except Exception:
        pass
for coll in bpy.data.collections:
    coll.hide_viewport = False
    coll.hide_render = False
def unexclude(lc):
    lc.exclude = False
    lc.hide_viewport = False
    for c in lc.children:
        unexclude(c)
unexclude(bpy.context.view_layer.layer_collection)
print("exporting", [o.name for o in bpy.data.objects])
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_selection=False, use_visible=False,
    export_animation_mode='NLA_TRACKS', export_force_sampling=True, export_frame_step=1,
    export_yup=True, export_apply=True, export_def_bones=False,
    export_optimize_animation_size=False, export_anim_slide_to_zero=True, export_bake_animation=False)
print("DONE", out)
