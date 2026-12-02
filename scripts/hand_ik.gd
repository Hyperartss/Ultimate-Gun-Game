## Puts hands on a weapon's grips and closes the fingers around them.
##
## Every weapon model carries two markers:
##   GripR / GripL  - where that fist goes. Marker -Z = the way the knuckles point (wrist to
##                    middle knuckle), marker +X = the way the palm faces. Origin = fist centre.
##                    Missing GripL = one-handed weapon (the left arm keeps its animation).
## Optional marker metadata: "curl" (0..1, fingers) and "thumb" (0..1).
##
## Each arm is a two-bone IK (upper arm + forearm) with an elbow hint, then the hand is turned
## onto the grip and the fingers curl from their straight rest pose. How a hand is built (which
## way it points, which way its palm faces, which way fingers bend) is *measured from the rig's
## own rest pose* - so fingers can never bend backwards, whatever the rig's bone axes are.
##
## `place_weapon` (optional) runs first every frame so the weapon can be put on the aim line
## before the hands are solved onto it - the gun and the hands always line up.
class_name HandIK
extends SkeletonModifier3D

const RIGS := {
	"humanoid": {
		"R": {"arm": ["RightUpperArm", "RightLowerArm", "RightHand"],
			"fingers": [["RightIndexProximal", "RightIndexIntermediate", "RightIndexDistal"],
				["RightMiddleProximal", "RightMiddleIntermediate", "RightMiddleDistal"],
				["RightRingProximal", "RightRingIntermediate", "RightRingDistal"],
				["RightLittleProximal", "RightLittleIntermediate", "RightLittleDistal"]],
			"thumb": ["RightThumbMetacarpal", "RightThumbProximal", "RightThumbDistal"]},
		"L": {"arm": ["LeftUpperArm", "LeftLowerArm", "LeftHand"],
			"fingers": [["LeftIndexProximal", "LeftIndexIntermediate", "LeftIndexDistal"],
				["LeftMiddleProximal", "LeftMiddleIntermediate", "LeftMiddleDistal"],
				["LeftRingProximal", "LeftRingIntermediate", "LeftRingDistal"],
				["LeftLittleProximal", "LeftLittleIntermediate", "LeftLittleDistal"]],
			"thumb": ["LeftThumbMetacarpal", "LeftThumbProximal", "LeftThumbDistal"]},
	},
	"fparms": {
		"R": {"arm": ["upper_arm.R", "forearm.R", "hand.R"],
			"fingers": [["f_index.01.R", "f_index.02.R", "f_index.03.R"],
				["f_middle.01.R", "f_middle.02.R", "f_middle.03.R"],
				["f_ring.01.R", "f_ring.02.R", "f_ring.03.R"],
				["f_pinky.01.R", "f_pinky.02.R", "f_pinky.03.R"]],
			"thumb": ["thumb.01.R", "thumb.02.R", "thumb.03.R"]},
		"L": {"arm": ["upper_arm.L", "forearm.L", "hand.L"],
			"fingers": [["f_index.01.L", "f_index.02.L", "f_index.03.L"],
				["f_middle.01.L", "f_middle.02.L", "f_middle.03.L"],
				["f_ring.01.L", "f_ring.02.L", "f_ring.03.L"],
				["f_pinky.01.L", "f_pinky.02.L", "f_pinky.03.L"]],
			"thumb": ["thumb.01.L", "thumb.02.L", "thumb.03.L"]},
	},
}

## Finger joint bend per unit of curl (proximal, middle, distal), degrees. A full fist ~ 1.0.
const CURL_DEG := [62.0, 88.0, 55.0]
const THUMB_DEG := [18.0, 28.0, 30.0]

var rig := "humanoid"
var target_r: Node3D
var target_l: Node3D
## 0..1 blend of each arm onto its grip (fades in/out instead of snapping).
var weight_r := 1.0
var weight_l := 1.0
## Solve the arm (true) or only turn the hand and close the fingers (false: the animation keeps
## the arm, e.g. a sword swing - the weapon follows the hand instead).
var solve_arm_r := true
var solve_arm_l := true
## Elbow hints, world space (where the elbow should point).
var pole_r := Vector3(0.4, -1.0, 0.2)
var pole_l := Vector3(-0.4, -1.0, 0.2)
## Called first each frame with the skeleton: put the weapon where it belongs.
var place_weapon: Callable
## First-person arms only: how far (m) a shoulder may slide toward a grip it can't reach. The
## shoulders sit below and behind the camera, so the stretch is never on screen, and long guns'
## foregrips stay reachable without bending the gun toward the player.
var max_shoulder_slide := 0.0
## Close the fingers of a hand that has no grip (a relaxed half-fist instead of the clip's).
var idle_curl_l := -1.0

## Every finger and thumb bone name of a rig, as a set.
static func hand_bones(rig_name: String) -> Dictionary:
	var out := {}
	var def: Dictionary = RIGS.get(rig_name, {})
	for side in def:
		for chain in def[side].get("fingers", []):
			for b in chain:
				out[String(b)] = true
		for b in def[side].get("thumb", []):
			out[String(b)] = true
	return out

var _cal := {}
## Debug: per side [distance to wrist goal, arm length, shoulder (skeleton space)].
var last_reach := {}
var _idx := {}

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _cal.is_empty():
		_calibrate(sk)
		if _cal.is_empty():
			return
	if place_weapon.is_valid():
		place_weapon.call(sk)
	if target_r != null and is_instance_valid(target_r) and weight_r > 0.001:
		_solve(sk, "R", target_r, weight_r, solve_arm_r, pole_r)
	if target_l != null and is_instance_valid(target_l) and weight_l > 0.001:
		_solve(sk, "L", target_l, weight_l, solve_arm_l, pole_l)
	elif idle_curl_l >= 0.0 and _cal.has("L"):
		_curl(sk, "L", _hand_global(sk, "L"), idle_curl_l, idle_curl_l * 0.6, 1.0)

## World transform the fist would have if the hand were exactly on `grip` - used to hang a weapon
## from an animated hand (melee): weapon = fist_frame * grip_local.inverse().
func hand_grip_frame(sk: Skeleton3D, side: String) -> Transform3D:
	if _cal.is_empty():
		_calibrate(sk)
	if not _cal.has(side):
		return Transform3D()
	var c: Dictionary = _cal[side]
	var gh := _hand_global(sk, side)
	var p: Vector3 = (gh.basis * c["p"]).normalized()
	var n: Vector3 = (gh.basis * c["n"]).normalized()
	var fist := gh * (c["c"] as Vector3)
	var b := _frame(p, n) * _marker_k()
	return sk.global_transform * Transform3D(b.orthonormalized(), fist)

## Marker convention: -Z = pointing, +X = palm. _frame(p, n) = (x: p, y: n, z: p x n); the marker
## basis is (x: n, y: -(p x n), z: -p) = _frame(p, n) * K.
static func _marker_k() -> Basis:
	return Basis(Vector3(0, 1, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0))

# ------------------------------------------------------------------ calibration (from rest)

func _calibrate(sk: Skeleton3D) -> void:
	_cal = {}
	_idx = {}
	var def: Dictionary = RIGS.get(rig, {})
	for side in ["R", "L"]:
		if not def.has(side):
			continue
		var d: Dictionary = def[side]
		var ids := {}
		var arm := []
		for b in d["arm"]:
			arm.append(sk.find_bone(b))
		if -1 in arm:
			continue
		ids["arm"] = arm
		var fingers := []
		for chain in d["fingers"]:
			var c := []
			for b in chain:
				var i := sk.find_bone(b)
				if i >= 0:
					c.append(i)
			if not c.is_empty():
				fingers.append(c)
		ids["fingers"] = fingers
		var thumb := []
		for b in d["thumb"]:
			var i := sk.find_bone(b)
			if i >= 0:
				thumb.append(i)
		ids["thumb"] = thumb
		var gh := sk.get_bone_global_rest(arm[2])
		var wrist := gh.origin
		var p := Vector3.ZERO
		var n := Vector3.ZERO
		var length := 0.0
		var full := fingers.size() >= 4
		if full:
			var mid := sk.get_bone_global_rest(fingers[1][0]).origin
			var idx := sk.get_bone_global_rest(fingers[0][0]).origin
			var pinky := sk.get_bone_global_rest(fingers[3][0]).origin
			p = (mid - wrist).normalized()
			var lat := (idx - pinky)
			lat = (lat - p * lat.dot(p)).normalized()
			n = p.cross(lat).normalized()
			# palm side = where the thumb tip sits relative to the back of the hand
			if not thumb.is_empty():
				var tt := sk.get_bone_global_rest(thumb[thumb.size() - 1]).origin
				if n.dot(tt - wrist) < 0.0:
					n = -n
			length = (mid - wrist).length()
		else:
			# mitten hands (one finger chain or none): point at the first finger (or along the
			# forearm), palm down - these rigs rest in a T-pose with the palms facing the floor
			var tip := wrist + (wrist - sk.get_bone_global_rest(arm[1]).origin) * 0.5
			if not fingers.is_empty():
				tip = sk.get_bone_global_rest(fingers[0][0]).origin
			p = (tip - wrist).normalized()
			var down: Vector3 = d.get("palm_rest", Vector3(0, -1, 0))
			n = (down - p * down.dot(p)).normalized()
			length = (tip - wrist).length() * 1.15
		if length < 0.0001 or p.length() < 0.5 or n.length() < 0.5:
			continue
		var inv := gh.basis.inverse()
		_cal[side] = {
			"p": (inv * p).normalized(),
			"n": (inv * n).normalized(),
			"c": inv * (p * length * 0.72 + n * length * 0.32),
		}
		# Elbow hinge, measured from the rest pose: the bone directions and the way the forearm
		# folds (flexion). A straight rest arm (T-pose) folds toward the character's front.
		var gu_r := sk.get_bone_global_rest(arm[0])
		var gl_r := sk.get_bone_global_rest(arm[1])
		var ud := (gl_r.origin - gu_r.origin).normalized()
		var ld := (gh.origin - gl_r.origin).normalized()
		var flex := ld - ud * ld.dot(ud)
		if flex.length() < 0.05:
			flex = d.get("front", Vector3(0, 0, 1))
			flex = flex - ud * flex.dot(ud)
		flex = flex.normalized()
		var hinge := ud.cross(flex).normalized()
		var iu := gu_r.basis.inverse()
		var il := gl_r.basis.inverse()
		# palm reference on the forearm (for sharing the wrist twist with the forearm)
		var pf := n - ld * n.dot(ld)
		_cal[side]["u_axis"] = (iu * ud).normalized()
		_cal[side]["u_flex"] = (iu * flex).normalized()
		_cal[side]["l_axis"] = (il * ld).normalized()
		_cal[side]["l_hinge"] = (il * hinge).normalized()
		_cal[side]["l_palm"] = (il * pf.normalized()).normalized() if pf.length() > 0.05 else Vector3.ZERO
		_idx[side] = ids

# ------------------------------------------------------------------ solve

func _hand_global(sk: Skeleton3D, side: String) -> Transform3D:
	return sk.get_bone_global_pose(_idx[side]["arm"][2])

func _solve(sk: Skeleton3D, side: String, target: Node3D, w: float, solve_arm: bool, pole_world: Vector3) -> void:
	if not _cal.has(side):
		return
	var c: Dictionary = _cal[side]
	var arm: Array = _idx[side]["arm"]
	var u: int = arm[0]
	var l: int = arm[1]
	var h: int = arm[2]
	var inv_sk := sk.global_transform.affine_inverse()
	var ts := inv_sk * target.global_transform
	var p_t := (ts.basis * Vector3(0, 0, -1)).normalized()
	var n_t := (ts.basis * Vector3(1, 0, 0))
	n_t = (n_t - p_t * n_t.dot(p_t)).normalized()
	var rot := _frame(p_t, n_t) * _frame(c["p"], c["n"]).inverse()
	var gpar := sk.get_bone_global_pose(sk.get_bone_parent(u))
	if max_shoulder_slide > 0.0:
		sk.set_bone_pose_position(u, sk.get_bone_rest(u).origin)
	var gu := gpar * sk.get_bone_pose(u)
	var gl := gu * sk.get_bone_pose(l)
	var gh := gl * sk.get_bone_pose(h)
	var hscale := gh.basis.get_scale()
	var hbasis := rot.orthonormalized() * Basis.from_scale(hscale)
	var wrist_goal := ts.origin - hbasis * (c["c"] as Vector3)
	var gu2 := gu
	var gl2 := gl
	if solve_arm:
		var root := gu.origin
		var a := (gl.origin - gu.origin).length()
		var b := (gh.origin - gl.origin).length()
		var to := wrist_goal - root
		if max_shoulder_slide > 0.0 and to.length() > (a + b) * 0.93:
			var need := minf(to.length() - (a + b) * 0.93, max_shoulder_slide)
			root += to.normalized() * need
			to = wrist_goal - root
			sk.set_bone_pose_position(u, gpar.affine_inverse() * root)
			gu = Transform3D(gu.basis, root)
		last_reach[side] = [to.length(), a + b, root]
		var d := clampf(to.length(), (a + b) * 0.08, (a + b) * 0.999)
		var dir := to.normalized() if to.length() > 0.0001 else Vector3.FORWARD
		var pole := (inv_sk.basis * pole_world).normalized()
		var side_v := pole - dir * pole.dot(dir)
		if side_v.length() < 0.001:
			side_v = dir.cross(Vector3.UP)
		side_v = side_v.normalized()
		var cos_a := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
		var elbow := root + dir * (a * cos_a) + side_v * (a * sqrt(1.0 - cos_a * cos_a))
		var end := root + dir * d
		# Build both bones from the hinge so the elbow only ever bends the way an elbow bends:
		# upper arm points at the elbow with its flexion side facing the wrist; the forearm keeps
		# the same hinge axis and takes ~half of the wrist's twist (no candy-wrapper wrists).
		var u_dir := (elbow - root).normalized()
		var f := (end - elbow) - u_dir * (end - elbow).dot(u_dir)
		if f.length() < 0.001:
			f = -side_v
		f = f.normalized()
		var ub := _frame(u_dir, f) * _frame(c["u_axis"], c["u_flex"]).inverse()
		gu2 = Transform3D(ub.orthonormalized() * Basis.from_scale(gu.basis.get_scale()), root)
		var hinge := u_dir.cross(f).normalized()
		var l_dir := (end - elbow).normalized()
		var lb := _frame(l_dir, hinge) * _frame(c["l_axis"], c["l_hinge"]).inverse()
		var lp: Vector3 = c["l_palm"]
		if lp != Vector3.ZERO:
			var have := (lb * lp)
			have = (have - l_dir * have.dot(l_dir)).normalized()
			var want := n_t - l_dir * n_t.dot(l_dir)
			if want.length() > 0.05:
				want = want.normalized()
				var ang := atan2(have.cross(want).dot(l_dir), have.dot(want))
				lb = Basis(l_dir, ang * 0.55) * lb
		gl2 = Transform3D(lb.orthonormalized() * Basis.from_scale(gl.basis.get_scale()), gu2 * sk.get_bone_pose(l).origin)
	var gh2 := Transform3D(hbasis, (gl2 * sk.get_bone_pose(h)).origin)
	if solve_arm:
		_set_global(sk, u, gpar, gu2, w)
		_set_global(sk, l, gu2, gl2, w)
	_set_global(sk, h, gl2, gh2, w)
	var curl := float(target.get_meta("curl", 0.85 if side == "R" else 0.7))
	var thumb := float(target.get_meta("thumb", 0.6 if side == "R" else 0.45))
	_curl(sk, side, gh2, curl, thumb, w)

## Closes a hand's fingers from their straight rest pose around the palm.
func _curl(sk: Skeleton3D, side: String, gh: Transform3D, curl: float, thumb: float, w: float) -> void:
	var c: Dictionary = _cal[side]
	var p: Vector3 = (gh.basis * c["p"]).normalized()
	var n: Vector3 = (gh.basis * c["n"]).normalized()
	var axis := p.cross(n).normalized()       # rotating p about this moves it toward the palm
	var fingers: Array = _idx[side]["fingers"]
	# mitten hands skin all four fingers to the one chain: a full fist would fold the mitten
	# back over the weapon, so they close about half as far
	var k := 1.0 if fingers.size() >= 3 else 0.5
	for chain in fingers:
		_bend_chain(sk, chain, axis, CURL_DEG, curl * k, w)
	var th: Array = _idx[side]["thumb"]
	if th.size() > 0:
		# the thumb folds across the palm: around the pointing axis, towards the palm side
		var tip := sk.get_bone_global_pose(th[th.size() - 1]).origin - sk.get_bone_global_pose(th[0]).origin
		var t_axis := p
		if p.cross(tip).dot(n) < 0.0:
			t_axis = -p
		_bend_chain(sk, th, t_axis.normalized(), THUMB_DEG, thumb, w)

func _bend_chain(sk: Skeleton3D, chain: Array, axis: Vector3, degs: Array, amount: float, w: float) -> void:
	if chain.is_empty():
		return
	var gp := sk.get_bone_global_pose(sk.get_bone_parent(chain[0]))
	for j in chain.size():
		var i: int = chain[j]
		var rest := sk.get_bone_rest(i)
		var local := Transform3D(rest.basis.orthonormalized() * Basis.from_scale(sk.get_bone_pose_scale(i)),
			sk.get_bone_pose_position(i))
		var g0 := gp * local
		var ang := deg_to_rad(float(degs[mini(j, degs.size() - 1)]) * amount)
		var g := Transform3D(Basis(axis, ang) * g0.basis, g0.origin)
		_set_global(sk, i, gp, g, w)
		gp = g

## Writes a bone's global transform as a local pose rotation (blended by w).
func _set_global(sk: Skeleton3D, i: int, parent_global: Transform3D, g: Transform3D, w: float) -> void:
	var local := parent_global.affine_inverse() * g
	var q := local.basis.orthonormalized().get_rotation_quaternion()
	if w < 0.999:
		q = sk.get_bone_pose_rotation(i).slerp(q, w)
	sk.set_bone_pose_rotation(i, q)

static func _frame(p: Vector3, n: Vector3) -> Basis:
	var x := p.normalized()
	var y := (n - x * n.dot(x)).normalized()
	return Basis(x, y, x.cross(y))

static func _arc(a: Vector3, b: Vector3) -> Quaternion:
	var d := clampf(a.dot(b), -1.0, 1.0)
	if d > 0.99999:
		return Quaternion()
	if d < -0.99999:
		var perp := a.cross(Vector3.RIGHT)
		if perp.length() < 0.01:
			perp = a.cross(Vector3.UP)
		return Quaternion(perp.normalized(), PI)
	return Quaternion(a.cross(b).normalized(), acos(d))
