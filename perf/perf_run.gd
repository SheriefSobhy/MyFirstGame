extends Node
## Debug builds only: a phone performance run (tools/device_bench.ps1 drives it).
## If user://perf_run exists, the main menu reads one spec line from it,
##   <mode> <map> <quality> <camera> [scope] [secs=<n>] [classic] [cap=<n>] [dynres=on|off]
##   mode: zombies / combat / mission / training; map: yard / town / warehouse
##   quality: low / medium / high / auto; camera: fpp / tpp
## deletes the flag, loads the match and adds this node to the root (so it
## survives the scene change). It plays like soldiers_demo.gd (walks round,
## turns to the nearest enemy or target it can see, fires; invincible), aims
## through a 4x scope on the AK now and then ("scope"), sprints, throws
## grenades, and measures every frame for `secs` seconds after a warm-up.
## Then it writes user://perf_report.txt (a JSON line first) and quits.
## Progress goes to the test save (progress_test.cfg) during the run.
##   adb shell "run-as <package> sh -c 'echo combat yard medium fpp scope > files/perf_run'"

const FLAG := "user://perf_run"
const REPORT := "user://perf_report.txt"
const Maps := preload("res://maps.gd")
const Missions := preload("res://missions/missions_config.gd")
const LoadingScreen := preload("res://ui/loading_screen.gd")
const RIFLE := 5        # weapon_stats.gd LIST: the AK Rifle
const WARMUP := 3.0     # s after the match appears: load frames don't count
const HITCH_MS := 50.0  # frames longer than this are listed with what was going on
## The mission played per map ("one mission per map"): none of these can be
## lost by an autopilot that ignores the objective.
const MISSION := {"yard": "yard_extraction", "town": "town_sabotage", "warehouse": "warehouse_extraction"}
const SCOPE_TIMES := [[18.0, 30.0], [42.0, 50.0]]   # s into the measured part: aimed in
const SPRINT_TIMES := [[8.0, 11.0], [34.0, 37.0]]
const GRENADE_TIMES := [14.0, 39.0, 55.0]

var spec := {}
var _main: Node
var _player: Node
var _phase := "load"    # load -> warmup -> measure -> done
var _t := 0.0           # s in the current phase
var _last_us := 0
var _times := PackedFloat32Array()
var _per_second: Array = []   # [fps, worst ms, render scale] per measured second
var _sec_frames := 0
var _sec_time := 0.0
var _sec_worst := 0.0
var _hitches: Array = []
var _pending_hitch := ""
var _pipelines := 0.0         # pipeline compilations so far
var _objects_now := 0.0
var _events: Array = []       # [usec, text] recent things that happened
var _warm_worst := 0.0   # worst visible frame before the measured part
var _curtain := 0.0      # s the loading curtain stayed up
var _draws := 0.0
var _prims := 0.0
var _objects := 0.0
var _scale_sum := 0.0
var _parts := Vector4.ZERO    # process, physics, render CPU, GPU ms (sums)
var _max_alive := 0
var _target: Node3D
var _pick_timer := 0.0
var _waypoints: Array = []
var _waypoint := 0
var _leg_time := 0.0
var _hold := 0.0


static func requested() -> bool:
	return OS.is_debug_build() and FileAccess.file_exists(FLAG)


static func parse(line: String) -> Dictionary:
	var s := {"mode": "combat", "map": "yard", "quality": "medium", "camera": "fpp", "scope": false,
			"secs": 60.0, "anims": "new", "cap": 60, "dynres": "", "haptics": true, "probe": false, "gprobe": false}
	var words := line.strip_edges().split(" ", false)
	for i in words.size():
		var w := words[i]
		if i == 0:
			s.mode = w
		elif i == 1:
			s.map = w
		elif w in ["low", "medium", "high", "auto"]:
			s.quality = w
		elif w in ["fpp", "tpp"]:
			s.camera = w
		elif w == "scope":
			s.scope = true
		elif w == "classic":
			s.anims = "classic"
		elif w.begins_with("secs="):
			s.secs = float(w.trim_prefix("secs="))
		elif w.begins_with("cap="):
			s.cap = int(w.trim_prefix("cap="))
		elif w.begins_with("dynres="):
			s.dynres = w.trim_prefix("dynres=")
		elif w == "haptics=off":
			s.haptics = false
		elif w == "probe":
			s.probe = true
		elif w == "gprobe":
			s.probe = true
			s.gprobe = true
	return s


## Called by the main menu: settings for this run (not saved), then the match.
static func launch(tree: SceneTree) -> void:
	var s := parse(FileAccess.get_file_as_string(FLAG))
	DirAccess.remove_absolute(FLAG)
	Progress.save_path = Progress.TEST_SAVE_PATH
	DirAccess.make_dir_recursive_absolute(Progress.TEST_SAVE_PATH.get_base_dir())
	Settings.tutorial_done = true
	Settings.camera_mode = s.camera
	Settings.animations = s.anims
	Settings.quality = ["low", "medium", "high", "auto"].find(s.quality)
	if s.quality == "auto":
		Settings.auto_quality = -1
	Settings.fps_cap = s.cap
	if not s.haptics:
		Settings.haptics = false
	if s.dynres != "" and "dynamic_resolution" in Settings:
		Settings.set("dynamic_resolution", s.dynres == "on")
	Settings._apply_fps_cap()
	var runner: Node = load("res://perf/perf_run.gd").new()
	runner.spec = s
	runner.name = "PerfRun"
	tree.root.add_child.call_deferred(runner)
	var map: Dictionary
	match s.mode:
		"training":
			map = Maps.TRAINING
		"mission":
			var id: String = MISSION.get(s.map, MISSION.yard)
			Missions.pending = id
			map = Maps.for_mission(s.map, Missions.find(id).name)
		"zombies":
			map = Maps.for_mode(s.map, Maps.ZOMBIES)
		_:
			map = Maps.for_mode(s.map, Maps.COMBAT)
	LoadingScreen.go.call_deferred(tree, map)


## Per-frame script time: Clock runs first in the process and physics
## steps, PhysEnd last in physics, this node last in process (Performance's
## TIME_PROCESS / TIME_PHYSICS_PROCESS are the worst of the last second).
class Clock extends Node:
	var process_start := 0
	var physics_start := 0
	var physics_sum := 0

	func _process(_delta: float) -> void:
		process_start = Time.get_ticks_usec()

	func _physics_process(_delta: float) -> void:
		physics_start = Time.get_ticks_usec()


class PhysEnd extends Node:
	var clock: Clock

	func _physics_process(_delta: float) -> void:
		clock.physics_sum += Time.get_ticks_usec() - clock.physics_start


var _clock: Clock
var _script_process := 0.0   # ms this frame: every node's _process
var _script_physics := 0.0   # ms this frame: every node's _physics_process (all ticks)


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = 1000000
	_clock = Clock.new()
	_clock.process_mode = PROCESS_MODE_ALWAYS
	_clock.process_priority = -1000000
	_clock.process_physics_priority = -1000000
	add_child(_clock)
	var end := PhysEnd.new()
	end.clock = _clock
	end.process_mode = PROCESS_MODE_ALWAYS
	end.process_physics_priority = 1000000
	add_child(end)
	_last_us = Time.get_ticks_usec()


func _note(text: String) -> void:
	_events.append([Time.get_ticks_usec(), text])
	if _events.size() > 40:
		_events.pop_front()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0
	_last_us = now
	_script_process = (now - _clock.process_start) / 1000.0
	_script_physics = _clock.physics_sum / 1000.0
	_clock.physics_sum = 0
	match _phase:
		"load":
			_wait_for_match()
		"warmup":
			# Frames under the loading curtain (loading_screen.gd) aren't seen.
			if get_tree().root.has_node("LoadCurtain"):
				_curtain += ms / 1000.0
				return
			_t += ms / 1000.0
			_warm_worst = maxf(_warm_worst, ms)
			if _t >= WARMUP - minf(_curtain, 2.0):
				_phase = "measure"
				_t = 0.0
		"measure":
			_measure(ms)


func _wait_for_match() -> void:
	var scene := get_tree().current_scene
	if scene == null or not "player" in scene or scene.player == null or not scene.is_node_ready():
		return
	_main = scene
	_player = scene.player
	_player.invincible = true
	_player.give_weapon(RIFLE)
	_player.switch_to(RIFLE)
	_player.set_infinite_ammo(true)
	_player.infinite_grenades = true
	if spec.scope:
		_player.set_attachment(RIFLE, "sight", "x4")
	if spec.mode == "mission" and _main.has_method("_on_start"):
		_main._on_start.call_deferred()
	if _main.has_node("Enemies"):
		_main.get_node("Enemies").child_entered_tree.connect(_on_enemy_entered)
	get_tree().node_added.connect(_on_node_added)
	_pipelines = _pipeline_count()
	_objects_now = Performance.get_monitor(Performance.OBJECT_COUNT)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_phase = "warmup"
	_t = 0.0


func _on_enemy_entered(n: Node) -> void:
	_note("spawn " + str(n.get("kind")))
	if n.has_signal("died") and not n.is_connected("died", _on_enemy_died):
		n.connect("died", _on_enemy_died)


func _on_enemy_died() -> void:
	_note("death")


func _on_node_added(n: Node) -> void:
	if _phase != "measure":
		return
	# Only the interesting ones (cheap checks).
	var s: Script = n.get_script()
	var parent := n.get_parent()
	if s != null and parent == _main:
		var f := s.resource_path.get_file()
		if f.contains("pickup") or f.contains("drop"):
			_note("drop " + f)
		elif f.contains("explosion") or f.contains("blast") or f.contains("grenade") or f.contains("impact"):
			_note("effect " + f)
		else:
			_note("add " + f)
	elif n is PhysicalBoneSimulator3D and n.name == "PhysicalBones":   # anim/ragdoll.gd
		_note("ragdoll")
	elif n is GPUParticles3D or n is CPUParticles3D:
		if parent == _main or (parent and parent.get_parent() == _main):
			_note("effect particles")
	elif n is Control and parent != null and is_instance_valid(_main) and "hud" in _main and parent == _main.hud:
		_note("ui " + n.get_class())
	elif n is AudioStreamPlayer3D or n is AudioStreamPlayer:
		_note("audio player")


# Pipeline (shader) compilations so far; the RD renderers count them (0 on
# Compatibility).
func _pipeline_count() -> float:
	var total := 0.0
	for m: int in [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH,
			Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_DRAW,
			Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]:
		total += Performance.get_monitor(m)
	return total


func _measure(ms: float) -> void:
	_t += ms / 1000.0
	_times.append(ms)
	# Where the time went (the last frame's numbers, ms).
	var vp_rid := get_viewport().get_viewport_rid()
	var parts := Vector4(_script_process, _script_physics,
			RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu(),
			RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
	_parts += parts
	# GPU timings can arrive a frame late: the next frame's numbers are listed
	# too (tools/hitch_report.ps1 sorts the hitches by cause).
	var pipes := _pipeline_count()
	var compiles := pipes - _pipelines
	_pipelines = pipes
	var objs := Performance.get_monitor(Performance.OBJECT_COUNT)
	var freed := _objects_now - objs
	_objects_now = objs
	if _pending_hitch != "":
		_hitches.append(_pending_hitch + "  next[proc %.0f phys %.0f render %.0f gpu %.0f]" % [parts.x, parts.y, parts.z, parts.w])
		_pending_hitch = ""
	_draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	_prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	_objects += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	var scale := get_viewport().scaling_3d_scale
	_scale_sum += scale
	if is_instance_valid(_main) and _main.has_node("Enemies"):
		_max_alive = maxi(_max_alive, _main.get_node("Enemies").get_child_count())
	_sec_frames += 1
	_sec_time += ms
	_sec_worst = maxf(_sec_worst, ms)
	if spec.probe:
		_probe_tick(ms, parts)
	if _sec_time >= 1000.0:
		_per_second.append([snappedf(1000.0 * _sec_frames / _sec_time, 0.1), snappedf(_sec_worst, 0.1), snappedf(scale, 0.01)])
		_sec_frames = 0
		_sec_time = 0.0
		_sec_worst = 0.0
	if ms > HITCH_MS:
		var now := Time.get_ticks_usec()
		var what := PackedStringArray()
		# What happened during this long frame (and just before it).
		var since := now - int(ms * 1000.0) - 40000
		for e: Array in _events:
			if int(e[0]) >= since:
				what.append(e[1])
		if _player and _player._aiming:
			what.append("aiming")
		if compiles > 0.0:
			what.append("pipelines +%d" % compiles)
		if freed > 50.0:
			what.append("objects -%d" % freed)
		_pending_hitch = "%.1f s  %.0f ms  %s  [proc %.0f phys %.0f render %.0f gpu %.0f]" % [_t, ms,
				", ".join(what), parts.x, parts.y, parts.z, parts.w]
	if _t >= spec.secs:
		_finish()


# "probe" (diagnosis only): from 8 s on, each subsystem in turn stops
# processing for 2 s (0.5 s settle, then measured); the frame time it saves
# is its cost. States: all on, enemies, HUD, atmosphere, player.
const PROBE_STATES := ["all", "enemies", "hud", "atmosphere", "player", "enemies_hidden"]
const GPU_STATES := ["all", "shadows", "fog", "msaa", "hud_hidden", "scale_half", "atmos_hidden", "lights"]
var _probe_scale := 0.6
var _light_vis := {}
var _probe_state := -1
var _probe_t := 0.0
var _probe_sum := {}     # state -> [frames, ms sum, gpu sum]


func _probe_nodes(state: String) -> Array:
	match state:
		"enemies", "enemies_hidden":
			return _main.get_node("Enemies").get_children() if _main.has_node("Enemies") else []
		"hud":
			return [_main.hud]
		"atmosphere":
			return [_main.atmosphere] if _main.atmosphere else []
		"player":
			return [_player]
	return []


func _probe_set(state: String, on: bool) -> void:
	var vp := get_viewport()
	match state:
		"shadows":
			_main.sun.shadow_enabled = on
			return
		"fog":
			_main.environment.fog_enabled = on
			return
		"msaa":
			vp.msaa_3d = Viewport.MSAA_2X if on else Viewport.MSAA_DISABLED
			return
		"hud_hidden":
			_main.hud.visible = on
			return
		"scale_half":
			vp.scaling_3d_scale = _probe_scale if on else _probe_scale * 0.5
			return
		"atmos_hidden":
			if _main.atmosphere:
				_main.atmosphere.visible = on
			return
		"lights":
			for l: Node in _main.find_children("*", "OmniLight3D", true, false) + _main.find_children("*", "SpotLight3D", true, false):
				if on:
					(l as Light3D).visible = _light_vis.get(l, (l as Light3D).visible)
				else:
					_light_vis[l] = (l as Light3D).visible
					(l as Light3D).visible = false
			return
	for n: Node in _probe_nodes(state):
		if not is_instance_valid(n):
			continue
		n.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
		if state == "enemies_hidden" and n is Node3D:
			(n as Node3D).visible = on


func _probe_tick(ms: float, parts: Vector4) -> void:
	if _t < 8.0:
		return
	_probe_t += ms / 1000.0
	var states: Array = GPU_STATES if spec.gprobe else PROBE_STATES
	if _probe_state < 0:
		_probe_scale = get_viewport().scaling_3d_scale
		_light_vis.clear()
	if _probe_state < 0 or _probe_t >= 2.0:
		if _probe_state >= 0:
			_probe_set(states[_probe_state], true)
		_probe_state = (_probe_state + 1) % states.size()
		_probe_set(states[_probe_state], false)
		_probe_t = 0.0
		return
	if _probe_t < 0.5:
		return
	var key: String = states[_probe_state]
	var a: Array = _probe_sum.get(key, [0, 0.0, 0.0])
	a[0] += 1
	a[1] += ms
	a[2] += parts.w
	_probe_sum[key] = a


func _physics_process(delta: float) -> void:
	if _phase != "measure" and _phase != "warmup":
		return
	if not is_instance_valid(_player) or _player.is_dead or get_tree().paused:
		return
	_scripted()
	_pick_timer -= delta
	if _pick_timer <= 0.0:
		_pick_timer = 0.2
		_target = _nearest(true)
	var cam: Camera3D = _player.camera
	if _target and is_instance_valid(_target) and _alive(_target):
		var aim := _aim_point(_target)
		_player._turn_towards(aim, 0.14)
		var off := (-cam.global_basis.z).angle_to((aim - cam.global_position).normalized())
		_player.touch_shoot = off < deg_to_rad(2.5)
	else:
		_player.touch_shoot = false
		var near := _nearest(false)
		if near:
			_player._turn_towards(_aim_point(near), 0.04)
	_move(delta)


# Timed extras in the measured part: 4x scope, sprints, grenades.
func _scripted() -> void:
	if _phase != "measure":
		return
	var t := _t
	var prev := t - get_physics_process_delta_time()
	var at := func(s: float) -> bool: return prev < s and t >= s
	if spec.scope:
		for w: Array in SCOPE_TIMES:
			if at.call(w[0]):
				_note("scope in")
				_player._aim_wanted = true
			if at.call(w[1]):
				_player._aim_wanted = false
	for w: Array in SPRINT_TIMES:
		if at.call(w[0]):
			_player._aim_wanted = false
			Input.action_press("sprint")
		if at.call(w[1]):
			Input.action_release("sprint")
	for g: float in GRENADE_TIMES:
		if at.call(g):
			_note("grenade")
			_player.start_grenade()
		if at.call(g + 0.6):
			_player.throw_grenade()


func _sprinting() -> bool:
	for w: Array in SPRINT_TIMES:
		if _t >= w[0] and _t < w[1] and _phase == "measure":
			return true
	return false


func _move(delta: float) -> void:
	_leg_time += delta
	if _waypoints.is_empty():
		_make_waypoints()
		if _waypoints.is_empty():
			return
	var wp: Vector3 = _waypoints[_waypoint]
	var to: Vector3 = wp - _player.global_position
	to.y = 0.0
	if to.length() < 1.0 or _leg_time > 9.0:
		_waypoint = (_waypoint + 1) % _waypoints.size()
		_leg_time = 0.0
		_hold = randf_range(0.5, 2.0)
	if _sprinting():
		_player.touch_shoot = false
		_player._turn_towards(wp + Vector3.UP * 1.5, 0.12)
		_player.touch_move = Vector2(0, -1)
		return
	if _hold > 0.0 and _player.touch_shoot:
		_hold -= delta
		_player.touch_move = Vector2.ZERO
		return
	var local: Vector3 = _player.global_basis.inverse() * to
	_player.touch_move = Vector2(local.x, local.z).normalized() * 0.85


# 8 random navmesh points near the start (once the navmesh is ready).
func _make_waypoints() -> void:
	if not _main.navmesh_ready():
		return
	var region: NavigationRegion3D = _main.nav_region(1)
	if region == null:
		return
	var start: Vector3 = _main._player_start
	var radius := 6.0 if spec.mode == "training" else 12.0
	for i in 300:
		var p := NavigationServer3D.region_get_random_point(region.get_rid(), 1, true)
		if Vector2(p.x - start.x, p.z - start.z).length() < radius:
			_waypoints.append(p)
			if _waypoints.size() >= 8:
				break


func _alive(n: Node) -> bool:
	if "is_up" in n:
		return n.is_up
	if "state" in n:
		return n.state != n.State.DEAD
	return true


func _aim_point(n: Node3D) -> Vector3:
	return n.global_position + (Vector3.UP * 1.25 if n.is_in_group("enemies") else Vector3.ZERO)


func _nearest(visible_only: bool) -> Node3D:
	var cam: Camera3D = _player.camera
	var best: Node3D = null
	var best_d := INF
	var list := get_tree().get_nodes_in_group("enemies") + get_tree().get_nodes_in_group("training_targets")
	for e: Node3D in list:
		if not e.is_visible_in_tree() or not _alive(e):
			continue
		var d := e.global_position.distance_to(_player.global_position)
		if d >= best_d or d > 60.0:
			continue
		if visible_only:
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, _aim_point(e), 0xFFFFFFFF, [_player.get_rid()])
			var hit: Dictionary = _player.get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and hit.collider != e and not e.is_ancestor_of(hit.collider):
				continue
		best = e
		best_d = d
	return best


func _finish() -> void:
	_phase = "done"
	set_physics_process(false)
	if is_instance_valid(_player):
		_player.touch_shoot = false
		_player.touch_move = Vector2.ZERO
	var sorted := _times.duplicate()
	sorted.sort()
	var n := maxi(sorted.size(), 1)
	var total := 0.0
	for t in sorted:
		total += t
	# 1% low: the frame rate of the slowest 1% of frames (their average time).
	var worst_n := maxi(n / 100, 1)
	var worst_sum := 0.0
	for i in worst_n:
		worst_sum += sorted[n - 1 - i]
	var over50 := 0
	var over33 := 0
	for t in sorted:
		if t > 50.0:
			over50 += 1
		if t > 34.0:
			over33 += 1
	var q_name: String = Settings.QUALITY_NAMES[Settings.effective_quality()]
	var r := {
		"spec": "%s %s %s %s%s" % [spec.mode, spec.map, spec.quality, spec.camera, " scope" if spec.scope else ""],
		"quality": q_name,
		"frames": sorted.size(),
		"avg_fps": snappedf(1000.0 * n / maxf(total, 1.0), 0.1),
		"low1_fps": snappedf(1000.0 / (worst_sum / worst_n), 0.1),
		"worst_ms": snappedf(sorted[n - 1], 0.1),
		"median_ms": snappedf(sorted[n / 2], 0.1),
		"p99_ms": snappedf(sorted[n * 99 / 100], 0.1),
		"over34": over33,
		"over50": over50,
		"warmup_worst_ms": snappedf(_warm_worst, 0.1),
		"curtain_s": snappedf(_curtain, 0.1),
		"draws": roundi(_draws / n),
		"prims": roundi(_prims / n),
		"objects": roundi(_objects / n),
		"scale": snappedf(_scale_sum / n, 0.01),
		"process_ms": snappedf(_parts.x / n, 0.1),
		"physics_ms": snappedf(_parts.y / n, 0.1),
		"render_cpu_ms": snappedf(_parts.z / n, 0.1),
		"gpu_ms": snappedf(_parts.w / n, 0.1),
		"max_enemies": _max_alive,
		"hitches_per_min": snappedf(over50 * 60.0 / maxf(total / 1000.0, 1.0), 0.1),
		"cap": Engine.max_fps,
		"model": OS.get_model_name(),
		"screen": str(DisplayServer.window_get_size()),
	}
	var lines := PackedStringArray([JSON.stringify(r)])
	lines.append("per_second " + JSON.stringify(_per_second))
	for key: String in _probe_sum:
		var a: Array = _probe_sum[key]
		lines.append("probe %-15s off: frame %.1f ms, gpu %.1f ms (%d frames)" % [key, a[1] / a[0], a[2] / a[0], a[0]])
	for h: String in _hitches.slice(0, 200):
		lines.append("hitch " + h)
	var f := FileAccess.open(REPORT, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines) + "\n")
		f.close()
	print("\n".join(lines))
	get_tree().quit()
