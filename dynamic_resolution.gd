extends Node
## Dynamic resolution (Settings.dynamic_resolution, on by default): moves the
## 3D render scale (viewport scaling_3d_scale; the HUD is drawn at full
## resolution on top) within the quality's range (perf_config.gd DYN_RANGE)
## so the GPU keeps up with the frame cap. main.gd _apply_quality makes it and
## calls configure() with the quality's own scale.
##
## It reads the viewport's measured GPU time: the frame time itself can't
## show headroom while the frame cap holds it at 33 ms. Where the GPU time
## isn't available (web) it falls back to the frame time.

const Cfg := preload("res://perf_config.gd")

var enabled := true
var base_scale := 0.6
var min_scale := 0.6
var max_scale := 1.0
## Hold the base scale (Graphics Auto measures meanwhile).
var hold := false
## The scale in use (tests read it).
var scale := 0.6

var _vp_rid: RID
var _gpu_sum := 0.0
var _frame_sum := 0.0
var _frames := 0
var _since_decision := 0.0
var _since_drop := 100.0
var _settle := Cfg.DYN_SETTLE
var _no_gpu_frames := 0


func _ready() -> void:
	process_mode = PROCESS_MODE_PAUSABLE
	_vp_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)


func _exit_tree() -> void:
	RenderingServer.viewport_set_measure_render_time(_vp_rid, false)


## The quality's scale and range; starts at the base scale.
func configure(quality: int, base: float, on: bool) -> void:
	var r: Array = Cfg.DYN_RANGE.get(quality, [base, base])
	base_scale = base
	min_scale = minf(r[0], base)
	max_scale = maxf(r[1], base)
	# Headless runs (tests) draw nothing: keep the quality's scale.
	enabled = on and DisplayServer.get_name() != "headless"
	_settle = Cfg.DYN_SETTLE
	_reset_window()
	_set_scale(base)


## Frames per second the scale is tuned for: the frame cap.
static func target_fps() -> float:
	return float(Engine.max_fps) if Engine.max_fps > 0 else 60.0


func _process(delta: float) -> void:
	if not enabled or hold:
		if not is_equal_approx(scale, base_scale):
			_set_scale(base_scale)
		return
	feed(RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid), delta)


## One frame's GPU time (ms, 0 = unknown) and length (s). Tests call this.
func feed(gpu: float, delta: float) -> void:
	if _settle > 0.0:
		_settle -= delta
		return
	if gpu <= 0.0:
		_no_gpu_frames += 1
	_gpu_sum += gpu
	_frame_sum += delta * 1000.0
	_frames += 1
	_since_decision += delta
	_since_drop += delta
	if _since_decision >= Cfg.DYN_INTERVAL:
		_decide()


func _decide() -> void:
	var budget := 1000.0 / target_fps()
	var want := scale
	if _no_gpu_frames * 2 > _frames:
		# No GPU timings: judge by the frame time against the cap.
		var frame := _frame_sum / _frames
		if frame > budget * Cfg.DYN_CPU_SLOW:
			want = scale - Cfg.DYN_STEP
		elif frame < budget * 1.03 and _since_drop > Cfg.DYN_RAISE_COOLDOWN * 3.0:
			want = scale + Cfg.DYN_STEP
	else:
		var gpu := _gpu_sum / _frames
		var goal := budget * Cfg.DYN_HEADROOM
		if gpu > goal:
			# GPU time ~ pixels ~ scale^2.
			want = maxf(scale * sqrt(goal / gpu), scale - Cfg.DYN_MAX_DROP)
			want = floorf(want / Cfg.DYN_STEP) * Cfg.DYN_STEP
		elif gpu < goal * Cfg.DYN_RAISE_SHARE and _since_drop > Cfg.DYN_RAISE_COOLDOWN:
			want = scale + Cfg.DYN_STEP
	want = clampf(snappedf(want, 0.01), min_scale, max_scale)
	if want < scale - 0.001:
		_since_drop = 0.0
	if not is_equal_approx(want, scale):
		_set_scale(want)
	_reset_window()


func _reset_window() -> void:
	_gpu_sum = 0.0
	_frame_sum = 0.0
	_frames = 0
	_no_gpu_frames = 0
	_since_decision = 0.0


func _set_scale(s: float) -> void:
	scale = s
	get_viewport().scaling_3d_scale = s
