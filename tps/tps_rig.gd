extends SkeletonModifier3D
## Third-person player: the procedural part of the pose, on top of the
## AnimationTree (tps_character.gd sets the inputs every frame):
##  1. leg_yaw: the hips (and legs) turned to the way they walk (or kept
##     while the camera turns on the spot);
##  2. the upper body: the spine gets the upper clip's own posture relative to
##     the aim (upper_hips = that clip's hips, so the legs' hips don't add
##     their lean / turn to it), then the chest turns back towards the legs
##     if it is more than CHEST_TWIST from them, then bends with the camera's
##     pitch (shared over 3 bones). upper = 0 (sprint, death): the clip as is;
##  3. the gun: its grip at a spot in front of the chest (Cfg.GRIP per hold),
##     the barrel's line through aim_point (the crosshair's hit point), lowered
##     for switching, kicked by recoil. Sprinting (rifles): from the right
##     palm towards the left one (the run clip's hands), not aimed. While a
##     clip moves the hands (reload, grenade, death) it follows the hand
##     holding it instead (gun_aim -> 0, the hand -> gun offset it had last);
##  4. two-bone IK of each arm to the gun's hand targets (weapon_view.gd
##     right_target / left_target, so the left hand follows the magazine
##     during reloads), with the finger curls of the target.
## All in skeleton space (the model faces +Z, +X is its left), so the model's
## scale and facing don't matter.

const Cfg := preload("res://tps/tps_config.gd")
const FINGERS := ["Index", "Middle", "Ring", "Pinky"]
const FINGER_BEND := [75.0, 95.0, 65.0]
const THUMB_BEND := [25.0, 35.0, 40.0]
const MAX_COLLARBONE := deg_to_rad(28.0)

# Inputs (world space unless noted).
var frame := Basis()          # the body: x = right, y = up, z = forward
var leg_yaw := 0.0            # rad, legs' direction - body's (+ = left)
var upper_hips := Quaternion.IDENTITY  # the upper clip's hips (skeleton space)
var upper := 1.0              # 0..1, how much of 2. applies
var pitch := 0.0              # rad, camera pitch (+ = up)
var lean := 0.0               # 0..1, running (Cfg.RUN_LEAN)
## Settings > Animations: New: acceleration lean (rad; x = towards the right,
## y = forwards), on the lowest spine bone.
var accel_lean := Vector2.ZERO
## ... and foot IK (anim/foot_ik.gd, Medium / High), after the legs' turn and
## before the gun and hands are placed: the feet's ground (world y), on
## (standing on the floor, alive), the frame's delta, what the rays skip.
var foot_ik: RefCounted
var foot_ground := 0.0
var foot_on := false
var foot_delta := 0.016
var foot_exclude: Array[RID] = []
var aim_point := Vector3.ZERO
var hold := "rifle"
var aiming := 0.0             # 0..1
var sprint := 0.0             # 0..1
var lower := 0.0              # 0..1 (switching)
var recoil := 0.0
## Sight view (player.gd sight_blend): 0 = shoulder aim, 1 = the gun at
## `camera` * `sight_local` (the first-person line-up), the head collapsed
## once over Cfg.SIGHT_HIDE.
var sight := 0.0
var sight_local := Transform3D()
var camera: Camera3D
## Output: the eyes (world), from the posed Head bone before it is hidden.
var eye := Vector3.ZERO
var gun_aim := 1.0            # 1 = aimed, 0 = follows `follow_hand`
var follow_hand := "Right"
var ik := {"Right": 1.0, "Left": 1.0}
## The current gun: its holder (top_level, placed here) and view (weapon_view.gd).
var gun: Node3D
var view: Node3D
## Output (tests): the chest's turn from the hips after the limit, rad.
var twist := 0.0

var _hips := -1
var _head := -1
var _eye_local := Vector3.ZERO  # the eyes in the Head bone's rest frame
var _spine: Array[int] = []
var _sides := {}
var _hand_to_gun := {}        # "Right"/"Left" -> Transform3D (world, hand -> gun)


func _ready() -> void:
	var skel := get_skeleton()
	_hips = skel.find_bone("Hips")
	_head = skel.find_bone("Head")
	if _head >= 0:
		# Model faces +Z: the eyes are up and forward of the Head bone.
		var hr := skel.get_bone_global_rest(_head)
		_eye_local = hr.basis.orthonormalized().inverse() * Cfg.EYE_OFFSET
	for b in ["Spine", "Spine1", "Spine2"]:
		_spine.append(skel.find_bone(b))
	for side in ["Right", "Left"]:
		_sides[side] = _chain(skel, side)


## A bone's facing (yaw about +Y, skeleton space, + = left) from its pose.
static func bone_yaw(skel: Skeleton3D, b: int) -> float:
	var q := skel.get_bone_global_pose(b).basis.get_rotation_quaternion() \
			* skel.get_bone_global_rest(b).basis.get_rotation_quaternion().inverse()
	var f := q * Vector3.BACK
	return atan2(f.x, f.z)


func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null or gun == null or view == null or _hips < 0 or _spine.has(-1):
		return
	var sk_xf := skel.global_transform
	var to_skel := sk_xf.affine_inverse()
	var up := Vector3.UP
	var right := (to_skel.basis * frame.x).normalized()

	# 1. Hips (and legs) turned by leg_yaw.
	if absf(leg_yaw) > 1e-4:
		var hp := skel.get_bone_global_pose(_hips)
		hp.basis = Basis(up, leg_yaw) * hp.basis
		skel.set_bone_global_pose(_hips, hp)
	if foot_ik:
		foot_ik.apply(skel, foot_ground, foot_exclude, foot_delta, foot_on)

	# 2. The upper clip's posture: Spine as if the hips were the upper clip's.
	var s0 := _spine[0]
	if upper > 0.001:
		var sg := skel.get_bone_global_pose(s0)
		var want := (upper_hips * skel.get_bone_pose_rotation(s0)).normalized()
		var have := sg.basis.get_rotation_quaternion()
		sg.basis = Basis(have.slerp(want, upper))
		skel.set_bone_global_pose(s0, sg)
	# The chest no more than CHEST_TWIST from the hips (the hips' own turn
	# in the legs' clip included); the rest is shared over the spine.
	var chest := _spine[_spine.size() - 1]
	var t := wrapf(bone_yaw(skel, chest) - bone_yaw(skel, _hips), -PI, PI)
	var over := signf(t) * maxf(absf(t) - Cfg.CHEST_TWIST, 0.0)
	twist = t - over
	var total := (clampf(pitch, -Cfg.SPINE_PITCH_MAX, Cfg.SPINE_PITCH_MAX) - Cfg.RUN_LEAN * lean) * upper
	var bent := 0.0
	for i in _spine.size():
		var b := _spine[i]
		var share: float = Cfg.SPINE_PITCH[i]
		var p := total * share
		if i == _spine.size() - 1:
			p += recoil * Cfg.RECOIL_CHEST
		bent += total * share
		var g := skel.get_bone_global_pose(b)
		g.basis = Basis(right, p) * Basis(up, -over / _spine.size()) * g.basis
		if i == 0 and accel_lean.length_squared() > 1e-8:
			var fwd_s := (to_skel.basis * frame.z).normalized()
			g.basis = Basis(up.cross(fwd_s).normalized(), accel_lean.y) \
					* Basis(up.cross(right).normalized(), accel_lean.x) * g.basis
		skel.set_bone_global_pose(b, g)

	# 3. The gun.
	var chest_at := sk_xf * skel.get_bone_global_pose(chest).origin
	var pf := Basis(frame.x, bent) * frame
	var scale := sk_xf.basis.get_scale().x
	var grip: Vector3 = Cfg.GRIP.get(hold, Cfg.GRIP.rifle) + Cfg.GRIP_AIM * aiming
	var anchor := chest_at + pf * grip * scale
	var to := aim_point - anchor
	var fwd := pf.z
	if to.length() > 0.6:
		# The barrel's own line (through the muzzle, above the grip) goes
		# through the aim point. Very close aim points (a wall in the face)
		# would turn the gun sideways: blended in from 0.6 to 1 m.
		var tip: Vector3 = view.tip
		var offset: Vector3 = gun.global_transform.affine_inverse() * (view.global_transform * tip)
		offset.x = 0.0
		var dir := to.normalized()
		for i in 3:
			dir = (aim_point - (anchor + _gun_basis(dir) * offset)).normalized()
		fwd = pf.z.lerp(dir, clampf((to.length() - 0.6) / 0.4, 0.0, 1.0)).normalized()
	var aimed := _gun_basis(fwd)
	var two_hands := hold != "handgun" and hold != "pistol"
	# Switching lowers the gun; a pistol also drops a little while sprinting.
	var down := -deg_to_rad(Cfg.LOWER_TURN) * maxf(lower, 0.0 if two_hands else sprint * 0.6)
	aimed = Basis(aimed.z, down) * aimed
	var aim_xf := Transform3D(aimed, anchor - aimed.x * recoil * Cfg.RECOIL_BACK)
	if _head >= 0:
		var hp := skel.get_bone_global_pose(_head)
		eye = sk_xf * (hp.origin + hp.basis.orthonormalized() * _eye_local)
	if sight > 0.001 and camera != null:
		# Sight view: the first-person line-up from this frame's camera (set
		# before the skeleton updates), so the sights sit exactly at the centre.
		var sx := camera.global_transform * sight_local
		sx.basis = sx.basis.orthonormalized()
		aim_xf = aim_xf.interpolate_with(sx, sight)
	if two_hands and sprint > 0.001:
		# Carried low across the chest: grip in the right palm, the barrel
		# along SPRINT_DIR in the chest's frame (the way the run faces).
		var y := bone_yaw(skel, chest)
		var cf := (sk_xf.basis * Vector3(sin(y), 0.0, cos(y))).normalized()
		var cr := cf.cross(Vector3.UP).normalized()
		var dir := cr * Cfg.SPRINT_DIR.x + Vector3.UP * Cfg.SPRINT_DIR.y + cf * Cfg.SPRINT_DIR.z
		var cb := _gun_basis(dir)
		var grip_in_gun: Vector3 = gun.global_transform.affine_inverse() * view.right_target.global_position
		var carry := Transform3D(cb, sk_xf * _palm(skel, "Right") - cb * grip_in_gun)
		aim_xf = carry.interpolate_with(aim_xf, 1.0 - sprint)
	var gun_xf := aim_xf
	if gun_aim < 0.999 and _hand_to_gun.has(follow_hand):
		var hand_w := sk_xf * skel.get_bone_global_pose(_sides[follow_hand].hand)
		var follow: Transform3D = hand_w * _hand_to_gun[follow_hand]
		follow.basis = follow.basis.orthonormalized()
		gun_xf = follow.interpolate_with(aim_xf, gun_aim)
	gun.global_transform = gun_xf

	# 4. Hands on the gun.
	for side: String in ["Right", "Left"]:
		var w: float = ik[side]
		var target: Node3D = view.right_target if side == "Right" else view.left_target
		if w > 0.001 and target != null:
			var pole := frame.x * (0.6 if side == "Right" else -0.5) - Vector3.UP + frame.z * -0.2
			_solve(skel, _sides[side], to_skel * target.global_transform, to_skel.basis * pole, w, target)
		if gun_aim > 0.98 and w > 0.98 and sprint < 0.02:
			var hand_w := sk_xf * skel.get_bone_global_pose(_sides[side].hand)
			_hand_to_gun[side] = hand_w.affine_inverse() * gun_xf

	# 5. Sight view: the head out of the camera's way (its vertices collapse
	# onto the neck; the pose is rebuilt every frame).
	if sight > Cfg.SIGHT_HIDE and _head >= 0:
		skel.set_bone_pose_scale(_head, Vector3.ONE * 0.001)


# The palm's centre (skeleton space) of a hand as the clip poses it.
func _palm(skel: Skeleton3D, side: String) -> Vector3:
	var c: Dictionary = _sides[side]
	var h := skel.get_bone_global_pose(c.hand)
	return h.origin + h.basis * (c.palm_local as Vector3)


# The gun's basis with its barrel (+X) along `fwd`, +Y up, +Z right.
static func _gun_basis(fwd: Vector3) -> Basis:
	var x := fwd.normalized()
	var z := x.cross(Vector3.UP)
	if z.length_squared() < 1e-4:
		z = x.cross(Vector3.FORWARD)
	z = z.normalized()
	return Basis(x, z.cross(x), z)


# Rest data for one arm, skeleton space (as fp_arms.gd).
func _chain(skel: Skeleton3D, side: String) -> Dictionary:
	var c := {
		"clav": skel.find_bone(side + "Shoulder"),
		"upper": skel.find_bone(side + "Arm"),
		"lower": skel.find_bone(side + "ForeArm"),
		"hand": skel.find_bone(side + "Hand"),
	}
	var g := func(b: int) -> Transform3D: return skel.get_bone_global_rest(b)
	var hand_rest: Transform3D = g.call(c.hand)
	var mid1: Vector3 = g.call(skel.find_bone(side + "HandMiddle1")).origin
	var idx1: Vector3 = g.call(skel.find_bone(side + "HandIndex1")).origin
	var pinky1: Vector3 = g.call(skel.find_bone(side + "HandPinky1")).origin
	var f := (mid1 - hand_rest.origin).normalized()
	var palm := (idx1 - pinky1).normalized().cross(f).normalized()
	if palm.y > 0.0:
		palm = -palm  # T-pose: palms face down
	palm = (palm - f * f.dot(palm)).normalized()
	c.frame_inv = Basis(f.cross(palm), f, palm).inverse()
	c.hand_rest = hand_rest.basis
	var palm_point: Vector3 = hand_rest.origin + f * hand_rest.origin.distance_to(mid1) * 0.55 + palm * 0.022
	c.palm_local = hand_rest.basis.inverse() * (palm_point - hand_rest.origin)
	var upper_rest: Transform3D = g.call(c.upper)
	var lower_rest: Transform3D = g.call(c.lower)
	c.l1 = upper_rest.origin.distance_to(lower_rest.origin)
	c.l2 = lower_rest.origin.distance_to(hand_rest.origin)
	c.upper_dir = upper_rest.basis.inverse() * (lower_rest.origin - upper_rest.origin)
	c.lower_dir = lower_rest.basis.inverse() * (hand_rest.origin - lower_rest.origin)
	c.lower_to_hand_rest = (lower_rest.basis.inverse() * hand_rest.basis).orthonormalized()
	var side_axis := f.cross(palm)
	c.fingers = []
	for fname in FINGERS:
		var chain := []
		for j in 3:
			var b := skel.find_bone("%sHand%s%d" % [side, fname, j + 1])
			if b >= 0:
				chain.append([b, skel.get_bone_rest(b).basis.get_rotation_quaternion(), (g.call(b).basis.inverse() * side_axis).normalized()])
		c.fingers.append(chain)
	var t1: Vector3 = g.call(skel.find_bone(side + "HandThumb1")).origin
	var t2: Vector3 = g.call(skel.find_bone(side + "HandThumb2")).origin
	var thumb_axis := (t2 - t1).normalized().cross(palm).normalized()
	c.thumb = []
	for j in 3:
		var b := skel.find_bone("%sHandThumb%d" % [side, j + 1])
		if b >= 0:
			c.thumb.append([b, skel.get_bone_rest(b).basis.get_rotation_quaternion(), (g.call(b).basis.inverse() * thumb_axis).normalized()])
	return c


# Two-bone IK from the animated shoulder to target `tg` (skeleton space),
# elbow towards `pole`, blended over the animation by `w`.
func _solve(skel: Skeleton3D, c: Dictionary, tg: Transform3D, pole: Vector3, w: float, target: Node3D) -> void:
	var tb := tg.basis.orthonormalized()
	var hand_basis: Basis = (Basis(tb.x, tb.y, tb.z) * (c.frame_inv as Basis) * (c.hand_rest as Basis)).orthonormalized()
	var wrist: Vector3 = tg.origin - hand_basis * (c.palm_local as Vector3)
	var l1: float = c.l1
	var l2: float = c.l2
	# Collarbone: swings forward (up to MAX_COLLARBONE) when the arm can't
	# reach (handguns at arm's length, the shotgun's pump in the sight view).
	var reach := (l1 + l2) * 0.985
	var up0 := skel.get_bone_global_pose(c.upper).origin
	if w > 0.001 and up0.distance_to(wrist) > reach and c.clav >= 0:
		var cg := skel.get_bone_global_pose(c.clav)
		var from := up0 - cg.origin
		var axis := from.cross(wrist - cg.origin)
		if axis.length_squared() > 1e-8:
			axis = axis.normalized()
			var angle := 0.0
			while angle < MAX_COLLARBONE and (cg.origin + from.rotated(axis, angle)).distance_to(wrist) > reach:
				angle += MAX_COLLARBONE / 6.0
			cg.basis = Basis(axis, angle * w) * cg.basis
			skel.set_bone_global_pose(c.clav, cg)
	var up_g := skel.get_bone_global_pose(c.upper)
	var shoulder := up_g.origin
	var d := clampf(shoulder.distance_to(wrist), absf(l1 - l2) + 0.01, l1 + l2 - 0.001)
	var dir := (wrist - shoulder).normalized()
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pv := pole - dir * pole.dot(dir)
	if pv.length_squared() < 1e-6:
		pv = Vector3.DOWN - dir * dir.y
	pv = pv.normalized()
	var elbow := shoulder + dir * a + pv * h
	var hand_at := shoulder + dir * d

	var ub := up_g.basis.orthonormalized()
	var u_new := _aim(ub, ub * (c.upper_dir as Vector3), elbow - shoulder)
	skel.set_bone_global_pose(c.upper, Transform3D(_blend(ub, u_new, w), shoulder))
	var lo_g := skel.get_bone_global_pose(c.lower)
	var lb := lo_g.basis.orthonormalized()
	var l_new := _aim(lb, lb * (c.lower_dir as Vector3), hand_at - lo_g.origin)
	# Half of the wrist's twist goes to the forearm (as fp_arms.gd): no
	# candy-wrapper wrists, which show up close in the sight view.
	var want_local: Basis = (l_new.inverse() * hand_basis) * (c.lower_to_hand_rest as Basis).inverse()
	var q := want_local.get_rotation_quaternion()
	var ax: Vector3 = (c.lower_dir as Vector3).normalized()
	var proj := ax * Vector3(q.x, q.y, q.z).dot(ax)
	var twist_q := Quaternion(proj.x, proj.y, proj.z, q.w)
	if twist_q.length_squared() > 1e-8:
		l_new = (l_new * Basis(Quaternion.IDENTITY.slerp(twist_q.normalized(), 0.5))).orthonormalized()
	skel.set_bone_global_pose(c.lower, Transform3D(_blend(lb, l_new, w), lo_g.origin))
	var ha_g := skel.get_bone_global_pose(c.hand)
	skel.set_bone_global_pose(c.hand, Transform3D(_blend(ha_g.basis.orthonormalized(), hand_basis, w), ha_g.origin))

	var curl: Array = target.get_meta("curl", [0.6, 0.7, 0.8, 0.85])
	for i in c.fingers.size():
		for j in c.fingers[i].size():
			var e: Array = c.fingers[i][j]
			var want: Quaternion = e[1] * Quaternion(e[2], deg_to_rad(FINGER_BEND[j] * float(curl[i])))
			skel.set_bone_pose_rotation(e[0], skel.get_bone_pose_rotation(e[0]).slerp(want, w))
	var thumb: float = target.get_meta("thumb", 0.4)
	for j in c.thumb.size():
		var e: Array = c.thumb[j]
		var want: Quaternion = e[1] * Quaternion(e[2], deg_to_rad(THUMB_BEND[j] * thumb))
		skel.set_bone_pose_rotation(e[0], skel.get_bone_pose_rotation(e[0]).slerp(want, w))


static func _blend(from: Basis, to: Basis, w: float) -> Basis:
	if w >= 0.999:
		return to
	return Basis(from.get_rotation_quaternion().slerp(to.get_rotation_quaternion(), w))


# Basis `b` turned (smallest rotation) so its vector `from` points along `to`.
static func _aim(b: Basis, from: Vector3, to: Vector3) -> Basis:
	var f := from.normalized()
	var t := to.normalized()
	var axis := f.cross(t)
	if axis.length_squared() < 1e-10:
		return b
	return Basis(axis.normalized(), f.angle_to(t)) * b
