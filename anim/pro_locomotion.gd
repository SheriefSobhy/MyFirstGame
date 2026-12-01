extends RefCounted
## Settings > Animations: New. 8-direction locomotion from the Pro Rifle Pack
## (library "pro" in the AnimationTree, anim/motion_config.gd LIBRARY), for
## the third-person player (tps_character.gd) and the Combat soldier
## (tactical_soldier.gd).
##
## Tree part (add_moving): <name>_gaits, a BlendSpace1D over the gait level
## (1 = walk, 2 = run, 3 = sprint...; one point per gait), each point a
## BlendSpace1D over the move direction (degrees, 0 = forward, 90 = right,
## +-180 = back: 8 clips, two neighbours blend). Every clip is stretched to
## Cfg.CYCLE and the import started each loop at the same step, so gaits and
## directions blend in step (sync on); <name>_speed (TimeScale) sets the
## cycle rate from the ground speed. drive() turns a velocity into those
## parameters (an instance per character: the clips' speeds and strides).

const Cfg := preload("res://anim/motion_config.gd")
const LIB := "pro"
## Blend points: angle (degrees) -> clip suffix; back twice (both ends).
const POINTS := [[-180.0, "b"], [-135.0, "bl"], [-90.0, "l"], [-45.0, "fl"], [0.0, "f"],
		[45.0, "fr"], [90.0, "r"], [135.0, "br"], [180.0, "b"]]

var gaits: Array = []
var _speed: Array = []   # per gait: 9 ground speeds (m/s), one per point
var _stride: Array = []  # per gait: 9 strides (m per clip loop)
var _length: Array = []  # per gait: 9 clip lengths (s)
var _switch := PackedFloat32Array()  # speed (m/s) where gait i gives way to i + 1


## `scale` = the model's scale (clip speeds are at scale 1).
func _init(lib: AnimationLibrary, gait_list: Array, scale: float) -> void:
	gaits = gait_list
	for g: String in gaits:
		var sp := PackedFloat32Array()
		var st := PackedFloat32Array()
		var ln := PackedFloat32Array()
		for p: Array in POINTS:
			var a := lib.get_animation(g + "_" + p[1])
			var v := maxf(float(a.get_meta("ground_speed", 1.0)), 0.1) * scale
			sp.append(v)
			st.append(v * a.length * float(Cfg.STRIDE_TRIM.get(g + "_" + p[1], 1.0)))
			ln.append(a.length)
		_speed.append(sp)
		_stride.append(st)
		_length.append(ln)
	# One switch speed for every direction, from each gait's average over the
	# 8: a slow clip (run / sprint back-right) must not pull its own direction
	# into the next gait at a speed the others still run at.
	for i in gaits.size() - 1:
		_switch.append(sqrt(_mean(_speed[i]) * _mean(_speed[i + 1])))


# Over the 8 directions (the last point repeats the first: back).
static func _mean(arr: PackedFloat32Array) -> float:
	var total := 0.0
	for i in 8:
		total += arr[i]
	return total / 8.0


static func _at(arr: PackedFloat32Array, angle: float) -> float:
	var x := clampf((angle + 180.0) / 45.0, 0.0, 8.0)
	var i := mini(int(x), 7)
	return lerpf(arr[i], arr[i + 1], x - i)


## The slowest gait's speed in this direction (m/s).
func base_speed(angle: float) -> float:
	return _at(_speed[0], angle)


## For ground speed `speed` (m/s) towards `angle` (degrees, 0 = forward,
## 90 = right): Vector3(gait level (1..gaits), how much of the moving clips
## (0 = idle .. 1), cycle rate for <name>_speed).
func drive(speed: float, angle: float) -> Vector3:
	var n := gaits.size()
	var level := 1.0
	var v0 := _at(_speed[0], angle)
	# Each gait alone (sped up or slowed down) except in a narrow band where
	# one clip would play as much too fast as the next one too slow.
	level = float(n)
	for i in n - 1:
		var c := _switch[i]
		if speed < c * (1.0 + Cfg.GAIT_BAND):
			level = 1.0 + i + smoothstep(c * (1.0 - Cfg.GAIT_BAND), c * (1.0 + Cfg.GAIT_BAND), speed)
			break
	var lo := clampi(int(level) - 1, 0, n - 1)
	var hi := mini(lo + 1, n - 1)
	var frac := clampf(level - 1.0 - lo, 0.0, 1.0)
	# One step cycle for every clip: the blended stride, covered at `speed`.
	var stride := lerpf(_at(_stride[lo], angle), _at(_stride[hi], angle), frac)
	# The limits are x the clips' own speed (a 0.5 s run loop stretched to a
	# 1 s cycle plays at rate 2 to look as recorded).
	var natural := Cfg.CYCLE / maxf(lerpf(_at(_length[lo], angle), _at(_length[hi], angle), frac), 0.05)
	var rate := clampf(speed / maxf(stride, 0.01) * Cfg.CYCLE, natural * Cfg.RATE.x, natural * Cfg.RATE.y)
	var move := clampf(speed / maxf(Cfg.START_SHARE * v0, 0.01), 0.0, 1.0)
	return Vector3(level, move, rate)


## Sets <name>'s parameters on `tree` for ground speed / direction; returns
## the move blend (0 = idle .. 1).
func apply(tree: AnimationTree, name: String, speed: float, angle: float) -> float:
	var d := drive(speed, angle)
	tree.set("parameters/%s_gaits/blend_position" % name, d.x)
	for g: String in gaits:
		tree.set("parameters/%s_gaits/%s/blend_position" % [name, g], angle)
	tree.set("parameters/%s_speed/scale" % name, d.z)
	return d.y


## Adds <name>_gaits (gait level -> direction blends) and <name>_speed
## (TimeScale over it, the node to connect) to `bt`.
static func add_moving(bt: AnimationNodeBlendTree, name: String, gait_list: Array) -> void:
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = 1.0
	space.max_space = maxf(gait_list.size(), 1.01)
	space.set_use_sync(true)
	for i in gait_list.size():
		space.add_blend_point(direction_space(gait_list[i]), 1.0 + i, -1, StringName(gait_list[i]))
	bt.add_node(StringName(name + "_gaits"), space)
	bt.add_node(StringName(name + "_speed"), AnimationNodeTimeScale.new())
	bt.connect_node(StringName(name + "_speed"), 0, StringName(name + "_gaits"))


## One gait's 8 directions (degrees, two neighbours blend).
static func direction_space(gait: String) -> AnimationNodeBlendSpace1D:
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = -180.0
	space.max_space = 180.0
	space.set_use_sync(true)
	for i in POINTS.size():
		var p: Array = POINTS[i]
		space.add_blend_point(cycle_clip(gait + "_" + p[1]), p[0], -1, StringName("%s_%d" % [p[1], i]))
	return space


## A locomotion loop stretched to Cfg.CYCLE.
static func cycle_clip(anim_name: String) -> AnimationNodeAnimation:
	var a := clip(anim_name)
	a.use_custom_timeline = true
	a.timeline_length = Cfg.CYCLE
	a.stretch_time_scale = true
	a.loop_mode = Animation.LOOP_LINEAR
	return a


static func clip(anim_name: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = StringName(LIB + "/" + anim_name)
	return a


## Two clips blended by a 0..1 parameter (idle .. aiming idle).
static func pair(a: String, b: String, a_name := &"a", b_name := &"b") -> AnimationNodeBlendSpace1D:
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = 0.0
	space.max_space = 1.0
	space.add_blend_point(clip(a), 0.0, -1, a_name)
	space.add_blend_point(clip(b), 1.0, -1, b_name)
	return space


## Direction (degrees, 0 = forward, 90 = right) of a local velocity
## (x = right, y = forward).
static func angle_of(local: Vector2) -> float:
	return rad_to_deg(atan2(local.x, local.y))


## Which death clip for a hit coming from `from_dir` (flat, world) on a
## character facing `forward`: "death_front" / back / right / left,
## "death_head_front" / back, "death_crouch_head".
static func death_clip(from_dir: Vector3, forward: Vector3, headshot: bool, crouched: bool) -> String:
	var f := Vector2(forward.x, forward.z).normalized()
	var d := Vector2(from_dir.x, from_dir.z)
	if d.length_squared() < 1e-6 or f.length_squared() < 1e-6:
		return "death_head_front" if headshot else "death_front"
	d = d.normalized()
	var ang := absf(f.angle_to(d))  # 0 = from straight ahead
	if headshot and crouched:
		return "death_crouch_head"
	if headshot:
		return "death_head_front" if ang < PI * 0.5 else "death_head_back"
	if ang < Cfg.FRONT_CONE:
		return "death_front"
	if ang > PI - Cfg.FRONT_CONE:
		return "death_back"
	return "death_right" if d.dot(_right_of(f)) > 0.0 else "death_left"


# The character's right (flat x, z) when it faces `f` (x, z): forward (0, -1)
# -> right (1, 0).
static func _right_of(f: Vector2) -> Vector2:
	return Vector2(-f.y, f.x)
