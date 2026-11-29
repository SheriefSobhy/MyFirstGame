extends SkeletonModifier3D
## Settings > Animations: New, the Combat soldier (tactical_soldier.gd sets
## the inputs every frame):
##  - a small lean of the spine with the acceleration (forwards when setting
##    off, back when stopping, into the side it speeds up towards);
##  - foot IK on stairs and slopes (anim/foot_ik.gd; Medium / High quality,
##    within FOOT_RANGE of the camera).
## Skeleton space, so the model's scale and facing don't matter.

const Cfg := preload("res://anim/motion_config.gd")

## The soldier's facing (world, flat).
var forward := Vector3.FORWARD
## rad: x = towards its right, y = forwards (motion_config.gd LEAN_*).
var lean := Vector2.ZERO
## Foot IK (null on Low): the feet's ground (world y), on (alive, on the
## floor, near), the frame's delta, what the rays skip (its own body).
var foot_ik: RefCounted
var foot_ground := 0.0
var foot_on := false
var foot_delta := 0.016
var foot_exclude: Array[RID] = []
var _spine := -1


func _ready() -> void:
	var skel := get_skeleton()
	if skel:
		_spine = skel.find_bone("Spine")


func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	if foot_ik:
		foot_ik.apply(skel, foot_ground, foot_exclude, foot_delta, foot_on)
	if _spine < 0 or lean.length_squared() < 1e-8:
		return
	var to_skel := skel.global_basis.inverse()
	var up := (to_skel * Vector3.UP).normalized()
	var fwd := to_skel * forward
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var right := fwd.cross(up).normalized()
	var g := skel.get_bone_global_pose(_spine)
	g.basis = Basis(up.cross(fwd).normalized(), lean.y) * Basis(up.cross(right).normalized(), lean.x) * g.basis
	skel.set_bone_global_pose(_spine, g)
