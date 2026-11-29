extends RefCounted
## Settings > Animations: New, Medium and High quality: the feet on stairs and
## slopes. Called from a SkeletonModifier3D (tps_rig.gd for the third-person
## player, soldier_motion.gd for the Combat soldier) with the animated pose:
##  1. a ray down under each foot (from FOOT_RAY_UP above the character's
##     ground plane): how far the ground there is above / below the plane
##     (beyond FOOT_MAX: ignored, a ledge), smoothed;
##  2. the hips go down for the lower foot (never up: the body's capsule
##     already stands on the highest point);
##  3. two-bone IK of each leg so the foot is that far up / down from where
##     the clip put it (its lift kept), the knee in the clip's own bend
##     plane; the foot tilts FOOT_TILT of the slope.
## Flat ground costs the two rays and nothing else. Skeleton space throughout.

const Cfg := preload("res://anim/motion_config.gd")
const LEGS := [["LeftUpLeg", "LeftLeg", "LeftFoot"], ["RightUpLeg", "RightLeg", "RightFoot"]]

## Output (tests): the ground offset under each foot (m) and the hip drop.
var offsets := PackedFloat32Array([0.0, 0.0])
var hip_drop := 0.0
var _normals: Array[Vector3] = [Vector3.UP, Vector3.UP]
var _legs: Array[PackedInt32Array] = []
var _hips := -1


func _setup(skel: Skeleton3D) -> void:
	_hips = skel.find_bone("Hips")
	for leg: Array in LEGS:
		var ids := PackedInt32Array()
		for bone: String in leg:
			ids.append(skel.find_bone(bone))
		if not ids.has(-1):
			_legs.append(ids)


## `ground_y` = world height of the character's feet (its origin on the
## floor); `enabled` false (in the air, dead, far away) fades it out.
func apply(skel: Skeleton3D, ground_y: float, exclude: Array[RID], delta: float, enabled: bool) -> void:
	if _hips < 0 and _legs.is_empty():
		_setup(skel)
	if _hips < 0 or _legs.size() != 2:
		return
	var k := clampf(Cfg.FOOT_SMOOTH * delta, 0.0, 1.0)
	var xf := skel.global_transform
	var feet: Array[Transform3D] = []
	for leg in _legs:
		feet.append(skel.get_bone_global_pose(leg[2]))
	var want := [0.0, 0.0]
	var nrm: Array[Vector3] = [Vector3.UP, Vector3.UP]
	if enabled and skel.is_inside_tree():
		var space := skel.get_world_3d().direct_space_state
		for i in 2:
			var w := xf * feet[i].origin
			var q := PhysicsRayQueryParameters3D.create(Vector3(w.x, ground_y + Cfg.FOOT_RAY_UP, w.z),
					Vector3(w.x, ground_y - Cfg.FOOT_MAX - 0.05, w.z), Cfg.FOOT_MASK, exclude)
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and (hit.normal as Vector3).y > 0.6:
				var d: float = (hit.position as Vector3).y - ground_y
				if absf(d) <= Cfg.FOOT_MAX:
					want[i] = d
					nrm[i] = hit.normal
	for i in 2:
		offsets[i] = lerpf(offsets[i], want[i], k)
		_normals[i] = _normals[i].lerp(nrm[i], k).normalized()
	hip_drop = minf(minf(offsets[0], offsets[1]), 0.0)
	if absf(offsets[0]) < 0.004 and absf(offsets[1]) < 0.004 \
			and _normals[0].y > 0.999 and _normals[1].y > 0.999:
		return  # flat: the clip as it is
	var to_skel := xf.basis.inverse()
	var up := (to_skel * Vector3.UP)
	var units := up.length()  # skeleton units per metre
	up = up.normalized()
	var hp := skel.get_bone_global_pose(_hips)
	hp.origin += up * hip_drop * units
	skel.set_bone_global_pose(_hips, hp)
	for i in 2:
		var target := feet[i]
		target.origin += up * offsets[i] * units
		var n := (to_skel * _normals[i]).normalized()
		var tilt := Quaternion(up, n).slerp(Quaternion.IDENTITY, 1.0 - Cfg.FOOT_TILT) if up.dot(n) < 0.9999 else Quaternion.IDENTITY
		target.basis = Basis(tilt) * target.basis
		_bend_leg(skel, _legs[i], target)


# Two-bone IK: thigh and shin turned so the ankle reaches `foot` (the knee
# in the plane the clip bent it in), the foot then takes foot's rotation.
static func _bend_leg(skel: Skeleton3D, leg: PackedInt32Array, foot: Transform3D) -> void:
	var thigh := skel.get_bone_global_pose(leg[0])
	var shin := skel.get_bone_global_pose(leg[1])
	var ankle := skel.get_bone_global_pose(leg[2])
	var a := thigh.origin
	var l1 := a.distance_to(shin.origin)
	var l2 := shin.origin.distance_to(ankle.origin)
	var to_target := foot.origin - a
	var d := clampf(to_target.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var dir := to_target.normalized()
	# The knee's side of the hip -> ankle line, as the clip has it.
	var bend := shin.origin - a
	bend = bend - dir * bend.dot(dir)
	if bend.length_squared() < 1e-8:
		bend = thigh.basis.z
		bend = bend - dir * bend.dot(dir)
	bend = bend.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var knee := a + dir * (cos_a * l1) + bend * (sqrt(1.0 - cos_a * cos_a) * l1)
	thigh.basis = _turn(shin.origin - a, knee - a) * thigh.basis
	skel.set_bone_global_pose(leg[0], thigh)
	shin = skel.get_bone_global_pose(leg[1])
	ankle = skel.get_bone_global_pose(leg[2])
	shin.basis = _turn(ankle.origin - shin.origin, foot.origin - shin.origin) * shin.basis
	skel.set_bone_global_pose(leg[1], shin)
	ankle = skel.get_bone_global_pose(leg[2])
	ankle.basis = foot.basis
	skel.set_bone_global_pose(leg[2], ankle)


static func _turn(from: Vector3, to: Vector3) -> Basis:
	if from.length_squared() < 1e-8 or to.length_squared() < 1e-8:
		return Basis.IDENTITY
	return Basis(Quaternion(from.normalized(), to.normalized()))
