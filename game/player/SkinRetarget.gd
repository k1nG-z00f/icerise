class_name SkinRetarget
extends SkeletonModifier3D
## Copies the pose of the hidden Quaternius mannequin (the "driver", which plays the game's
## animation library) onto a Meshy-rigged character skeleton every frame.
##
## Rests differ (Meshy rigs come in an A-pose, bones point along different local axes), so
## each bone is matched by its *world-space change from rest* plus a one-time swing that
## first lines the target's rest bone up with the driver's rest bone. Hips height follows
## the driver, scaled by leg length. Fingers have no counterpart and stay at rest.

## Meshy bone -> mannequin bone. Parents come before children.
const MAP := [
	["Hips", "DEF-hips"], ["Spine02", "DEF-spine.001"], ["Spine01", "DEF-spine.002"],
	["Spine", "DEF-spine.003"], ["neck", "DEF-neck"], ["Head", "DEF-head"],
	["LeftShoulder", "DEF-shoulder.L"], ["LeftArm", "DEF-upper_arm.L"],
	["LeftForeArm", "DEF-forearm.L"], ["LeftHand", "DEF-hand.L"],
	["RightShoulder", "DEF-shoulder.R"], ["RightArm", "DEF-upper_arm.R"],
	["RightForeArm", "DEF-forearm.R"], ["RightHand", "DEF-hand.R"],
	["LeftUpLeg", "DEF-thigh.L"], ["LeftLeg", "DEF-shin.L"], ["LeftFoot", "DEF-foot.L"],
	["LeftToeBase", "DEF-toe.L"],
	["RightUpLeg", "DEF-thigh.R"], ["RightLeg", "DEF-shin.R"], ["RightFoot", "DEF-foot.R"],
	["RightToeBase", "DEF-toe.R"],
]

var source: Skeleton3D          # the mannequin's skeleton
var frame: Node3D               # common space both skeletons are measured in (the CharacterModel)
## Optional: placed at the target's right hand, rotated like the driver's hand (gun mount).
var hand_follower: Node3D

var debug_angles := false       # SkinCheck: record each bone's turn from rest in `debug`
var debug := {}
var _pairs := []                # [t_idx, s_idx, t_parent_idx, swing: Quaternion]
var _ms: Quaternion             # source skeleton -> frame rotation
var _mt: Quaternion             # target skeleton -> frame rotation
var _ms_x := Transform3D()
var _mt_x := Transform3D()
var _hips_t := -1
var _hips_s := -1
var _hips_ratio := 1.0
var _t_hand := -1
var _s_hand := -1


func setup(p_source: Skeleton3D, p_frame: Node3D) -> bool:
	source = p_source
	frame = p_frame
	var target := get_skeleton()
	if target == null or source == null:
		return false
	_ms_x = frame.global_transform.affine_inverse() * source.global_transform
	_mt_x = frame.global_transform.affine_inverse() * target.global_transform
	_ms = _ms_x.basis.get_rotation_quaternion()
	_mt = _mt_x.basis.get_rotation_quaternion()
	var t_of := {}
	for pr in MAP:
		var ti := target.find_bone(pr[0])
		var si := source.find_bone(pr[1])
		if ti < 0 or si < 0:
			push_warning("SkinRetarget: missing bone %s / %s" % pr)
			continue
		t_of[pr[0]] = ti
		_pairs.append([ti, si, target.get_bone_parent(ti), _swing(target, ti, si)])
	_hips_t = target.find_bone("Hips")
	_hips_s = source.find_bone("DEF-hips")
	_t_hand = target.find_bone("RightHand")
	_s_hand = source.find_bone("DEF-hand.R")
	if _hips_t >= 0 and _hips_s >= 0:
		var ht := (_mt_x * target.get_bone_global_rest(_hips_t).origin).y
		var hs := (_ms_x * source.get_bone_global_rest(_hips_s).origin).y
		if hs > 0.01:
			_hips_ratio = ht / hs
	return not _pairs.is_empty()


## Rest-pose world direction of a bone: towards its (first) child, else its parent's.
func _rest_dir(sk: Skeleton3D, x: Transform3D, i: int) -> Vector3:
	var kids := sk.get_bone_children(i)
	var from := x * sk.get_bone_global_rest(i).origin
	for k in kids:
		var d := x * sk.get_bone_global_rest(k).origin - from
		if d.length() > 0.001:
			return d.normalized()
	return Vector3.ZERO


## Rotation (in frame space) that turns the target's rest bone onto the driver's rest bone.
## Leaf bones (hands, head) reuse their parent's swing so wrists/neck keep their rest bend.
func _swing(target: Skeleton3D, ti: int, si: int) -> Quaternion:
	var dt := _rest_dir(target, _mt_x, ti)
	var ds := _rest_dir(source, _ms_x, si)
	var n := target.get_bone_name(ti)
	if n.ends_with("Hand") or n == "Head":
		var tp := target.get_bone_parent(ti)
		var sp := source.get_bone_parent(si)
		if tp >= 0 and sp >= 0:
			return _swing(target, tp, sp)
	if dt == Vector3.ZERO or ds == Vector3.ZERO or dt.dot(ds) > 0.99999:
		return Quaternion.IDENTITY
	if dt.dot(ds) < -0.9999:
		return Quaternion(dt.cross(Vector3.UP).normalized(), PI)
	return Quaternion(dt, ds)


func _process_modification() -> void:
	var target := get_skeleton()
	if target == null or source == null:
		return
	var glob := {}   # target bone -> new skeleton-space rotation
	for pr in _pairs:
		var ti: int = pr[0]
		var si: int = pr[1]
		var tp: int = pr[2]
		# Driver's change from rest, in frame space.
		var qs := _ms * source.get_bone_global_pose(si).basis.get_rotation_quaternion()
		var qs_rest := _ms * source.get_bone_global_rest(si).basis.get_rotation_quaternion()
		var delta := qs * qs_rest.inverse()
		var qt_rest := _mt * target.get_bone_global_rest(ti).basis.get_rotation_quaternion()
		var g := (_mt.inverse() * (delta * (pr[3] as Quaternion) * qt_rest)).normalized()
		glob[ti] = g
		var parent_g: Quaternion = glob.get(tp, Quaternion.IDENTITY) if tp >= 0 else Quaternion.IDENTITY
		if tp >= 0 and not glob.has(tp):
			parent_g = target.get_bone_global_pose(tp).basis.get_rotation_quaternion()
		target.set_bone_pose_rotation(ti, (parent_g.inverse() * g).normalized())
		if debug_angles:
			debug[target.get_bone_name(ti)] = rad_to_deg(g.angle_to(target.get_bone_global_rest(ti).basis.get_rotation_quaternion()))
	# Hips: follow the driver's crouch/bob, scaled to this character's leg length.
	if _hips_t >= 0 and _hips_s >= 0:
		var d_src := source.get_bone_global_pose(_hips_s).origin - source.get_bone_global_rest(_hips_s).origin
		var d_frame := _ms_x.basis * d_src * _hips_ratio
		var d_t := _mt_x.basis.inverse() * d_frame
		var tp := target.get_bone_parent(_hips_t)
		var rest_local := target.get_bone_rest(_hips_t).origin
		if tp >= 0:
			d_t = target.get_bone_global_pose(tp).basis.inverse() * d_t
		target.set_bone_pose_position(_hips_t, rest_local + d_t)
	if hand_follower and _t_hand >= 0 and _s_hand >= 0:
		var th := target.global_transform * target.get_bone_global_pose(_t_hand)
		var sh := source.global_transform * source.get_bone_global_pose(_s_hand)
		hand_follower.global_transform = Transform3D(sh.basis, th.origin)
