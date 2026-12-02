extends SceneTree
## Performance features: dynamic resolution (dynamic_resolution.gd), the 30 FPS
## default, the Settings toggle, the phone autopilot's spec parsing
## (perf/perf_run.gd), the load-time prewarms that keep first spawns / shots
## from hitching, and (optionally) a regression check of two phone tables
## written by tools/device_bench.ps1.
##   godot --headless --path . --script res://tools/test_perf.gd
##   ... -- --compare builds/perf/baseline.md --with builds/perf/after.md
## Prints PASS/FAIL per check and exits with code 1 if anything failed.
## Your saved settings are backed up and restored afterwards.

const Maps := preload("res://maps.gd")
const Cfg := preload("res://perf_config.gd")
var DynRes: GDScript
var PerfRun: GDScript
var AutoQuality: GDScript

var failures := 0
var settings: Node
var _backup := {}


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame
		await physics_frame


func _run() -> void:
	_backup_saves()
	settings = root.get_node("Settings")
	DynRes = load("res://dynamic_resolution.gd")
	PerfRun = load("res://perf/perf_run.gd")
	AutoQuality = load("res://auto_quality.gd")
	_test_defaults()
	_test_dynamic_resolution()
	_test_auto_pick()
	_test_perf_run_spec()
	await _test_settings_menu()
	await _test_match(Maps.for_mode("yard", Maps.ZOMBIES))
	await _test_match(Maps.for_mode("town", Maps.COMBAT))
	var args := OS.get_cmdline_user_args()
	var i := args.find("--compare")
	var j := args.find("--with")
	if i >= 0 and j >= 0:
		_compare_tables(args[i + 1], args[j + 1])
	_restore_saves()
	print("\n%s: %d failure(s)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)


func _test_defaults() -> void:
	print("--- Defaults")
	var fresh: Node = load("res://settings.gd").new()
	check(fresh.fps_cap == 30, "frame cap defaults to 30 FPS")
	check(fresh.dynamic_resolution, "dynamic resolution is on by default")
	check(30 in fresh.FPS_CAPS and 60 in fresh.FPS_CAPS, "30 and 60 FPS are the choices")
	fresh.free()
	settings.set_value("dynamic_resolution", false)
	settings.save_settings()
	settings.dynamic_resolution = true
	settings._load()
	check(not settings.dynamic_resolution, "the dynamic resolution choice is saved and loaded")
	settings.set_value("dynamic_resolution", true)


# A DynamicResolution node fed made-up GPU timings.
func _dyn(quality: int, base: float) -> Node:
	var d: Node = DynRes.new()
	root.add_child(d)
	d.configure(quality, base, true)
	d.enabled = true   # configure() keeps it off in headless runs
	d.process_mode = Node.PROCESS_MODE_DISABLED  # only fed by hand
	return d


func _feed(d: Node, gpu_ms: float, seconds: float, fps := 30.0) -> void:
	for i in int(seconds * fps):
		d.feed(gpu_ms, 1.0 / fps)


func _test_dynamic_resolution() -> void:
	print("--- Dynamic resolution")
	var saved_cap := Engine.max_fps
	Engine.max_fps = 30
	check(is_equal_approx(DynRes.target_fps(), 30.0), "tuned for the frame cap (30)")
	var budget := 1000.0 / 30.0 * Cfg.DYN_HEADROOM
	var d := _dyn(Settings.Quality.MEDIUM, 0.6)
	check(is_equal_approx(d.scale, 0.6) and is_equal_approx(d.min_scale, 0.6) and is_equal_approx(d.max_scale, 1.0),
			"Medium starts at 0.6 and moves within 0.6-1.0")
	d.configure(Settings.Quality.HIGH, 0.8, true)
	d.enabled = true
	_feed(d, budget * 3.0, Cfg.DYN_SETTLE * 0.9)
	check(is_equal_approx(d.scale, 0.8), "loading frames (the settle time) change nothing")
	d.configure(Settings.Quality.MEDIUM, 0.6, true)
	d.enabled = true
	_feed(d, budget * 0.3, Cfg.DYN_SETTLE + 12.0)
	check(d.scale > 0.6, "a light GPU load raises the scale (%.2f)" % d.scale)
	_feed(d, budget * 0.3, 60.0)
	check(is_equal_approx(d.scale, 1.0), "...up to 1.0 at most")
	_feed(d, budget * 2.0, 1.0)
	check(d.scale < 1.0 and d.scale >= 1.0 - Cfg.DYN_MAX_DROP - 0.001,
			"a heavy GPU load lowers it, one limited step at a time (%.2f)" % d.scale)
	var after_drop: float = d.scale
	_feed(d, budget * 0.3, Cfg.DYN_RAISE_COOLDOWN * 0.8)
	check(is_equal_approx(d.scale, after_drop), "no raise right after a drop (no ping-pong)")
	_feed(d, budget * 3.0, 20.0)
	check(is_equal_approx(d.scale, 0.6), "never below the quality's minimum (0.6)")
	check(is_equal_approx(root.get_viewport().scaling_3d_scale, 0.6), "the viewport follows the scale")
	_feed(d, budget * 0.75, 30.0)
	check(is_equal_approx(d.scale, 0.6), "a load between the raise and drop limits holds the scale")
	var steps_ok := true
	for s in [0.6, 0.65, 0.7, 0.75]:
		steps_ok = steps_ok and is_equal_approx(snappedf(s / Cfg.DYN_STEP, 1.0) * Cfg.DYN_STEP, s)
	check(steps_ok, "scales move in %.2f steps" % Cfg.DYN_STEP)
	d.hold = true
	d.scale = 0.8
	d._process(0.033)
	check(is_equal_approx(d.scale, 0.6), "held (Graphics Auto measuring): back to the quality's scale")
	d.hold = false
	d.configure(Settings.Quality.MEDIUM, 0.6, false)
	d._process(0.033)
	check(is_equal_approx(d.scale, 0.6) and not d.enabled, "switched off: the quality's own scale")
	# Without GPU timings (web): the frame time against the cap.
	d.configure(Settings.Quality.MEDIUM, 0.6, true)
	d.enabled = true
	_feed(d, 0.0, Cfg.DYN_SETTLE + 2.0, 30.0)
	_feed(d, 0.0, 3.0, 20.0)   # 50 ms frames under a 33 ms cap
	check(is_equal_approx(d.scale, 0.6), "no GPU timings + slow frames: stays at the minimum")
	var low := _dyn(Settings.Quality.LOW, 0.5)
	check(is_equal_approx(low.min_scale, 0.5) and low.max_scale <= 0.75 + 0.001, "Low moves within 0.5-0.75")
	var high := _dyn(Settings.Quality.HIGH, 0.8)
	check(is_equal_approx(high.min_scale, 0.6) and is_equal_approx(high.scale, 0.8), "High (phone) starts at 0.8, can drop to 0.6")
	for n: Node in [d, low, high]:
		n.free()
	Engine.max_fps = saved_cap
	root.get_viewport().scaling_3d_scale = 1.0


# Graphics Auto on a phone like the A24: what it measures at Medium (cap
# lifted, 0.6 scale) and what that picks.
func _test_auto_pick() -> void:
	print("--- Auto quality picks")
	var M: int = Settings.Quality.MEDIUM
	check(AutoQuality.pick(36.0, M, 30.0) == Settings.Quality.MEDIUM, "30 FPS cap: 36 FPS measured at Medium keeps Medium")
	check(AutoQuality.pick(31.0, M, 30.0) == Settings.Quality.LOW, "30 FPS cap: 31 FPS at Medium (no headroom) drops to Low")
	check(AutoQuality.pick(55.0, M, 30.0) == Settings.Quality.HIGH, "30 FPS cap: 55 FPS at Medium goes to High")
	check(AutoQuality.pick(40.0, Settings.Quality.HIGH, 30.0) == Settings.Quality.HIGH, "30 FPS cap: 40 FPS at High stays High")
	check(AutoQuality.pick(36.0, M) == Settings.Quality.LOW, "60 FPS cap: 36 FPS at Medium is Low (as before)")


func _test_perf_run_spec() -> void:
	print("--- Phone autopilot specs")
	var s: Dictionary = PerfRun.parse("mission town high tpp scope secs=600 cap=30 dynres=off")
	check(s.mode == "mission" and s.map == "town" and s.quality == "high" and s.camera == "tpp"
			and s.scope and s.secs == 600.0 and s.cap == 30 and s.dynres == "off", "a full spec line")
	s = PerfRun.parse("training yard")
	check(s.quality == "medium" and s.camera == "fpp" and not s.scope and s.secs == 60.0 and s.cap == 60,
			"defaults: Medium, first person, 60 s, cap 60 (as the baseline)")
	check(not PerfRun.requested(), "no autopilot without the flag file")


func _test_settings_menu() -> void:
	print("--- Settings menu")
	var menu: Control = load("res://ui/settings_menu.tscn").instantiate()
	root.add_child(menu)
	await frames(2)
	var dyn: CheckButton = menu.find_child("DynamicRes", true, false)
	check(dyn != null, "Settings has a Dynamic Res toggle")
	if dyn:
		settings.set_value("dynamic_resolution", true)
		menu._refresh()
		check(dyn.button_pressed, "it shows the setting")
		dyn.button_pressed = false
		check(not settings.dynamic_resolution, "turning it off changes the setting")
		dyn.button_pressed = true
		check(settings.dynamic_resolution, "and on again")
	menu.free()


func _load(m: Dictionary) -> Node:
	change_scene_to_file(m.scene)
	for i in 8:
		await process_frame
		await physics_frame
	return current_scene


func _test_match(m: Dictionary) -> void:
	print("--- In a match: %s %s" % [m.id, m.get("mode", "")])
	settings.quality = Settings.Quality.MEDIUM
	var main := await _load(m)
	main.spawn_timer.stop()
	if m.get("mode", "") == Maps.COMBAT:
		var TS: GDScript = load("res://soldiers/tactical_soldier.gd")
		check(TS._shared_tree_new != null and TS._pro_lib != null,
				"Combat: the soldiers' animation tree and library are built while loading (not at the first spawn)")
	# A 4x scope attached mid-match: its materials' see-through copies exist
	# already (made by the load-time prewarm), so the first aim compiles nothing.
	var player: Node = main.player
	var piece: Node3D = load("res://attachment_visuals.gd").piece("x4")
	var missing := 0
	for mi: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
		if mi.material_override != null:
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s) as BaseMaterial3D
			if mat != null and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and not player._lens_view._copies.has(mat):
				missing += 1
	piece.free()
	check(missing == 0, "a scope's lens-view material copies are made while loading (%d missing)" % missing)
	check(player._prewarm_scope == null, "the prewarm's scope model is gone again")
	check(main.dyn_res != null and is_equal_approx(main.dyn_res.base_scale, 0.6), "Medium: dynamic resolution from 0.6")
	check(not main.dyn_res.enabled, "inert in headless runs (nothing is drawn)")
	settings.set_value("quality", Settings.Quality.HIGH)
	check(is_equal_approx(main.dyn_res.base_scale, 1.0) and is_equal_approx(main.get_viewport().scaling_3d_scale, 1.0),
			"changing the quality re-bases it (High on a computer: 1.0)")
	settings.set_value("quality", Settings.Quality.MEDIUM)
	main.queue_free()
	await frames(2)


# Phone tables (tools/device_bench.ps1): every spec in both whose average or
# 1% low frame rate is more than 10% lower in `after` is a failure.
func _compare_tables(before_path: String, after_path: String) -> void:
	print("--- Phone tables: %s -> %s" % [before_path, after_path])
	var before := _read_table(before_path)
	var after := _read_table(after_path)
	check(not before.is_empty() and not after.is_empty(), "both tables read")
	for spec: String in after:
		if not before.has(spec):
			continue
		var b: Vector2 = before[spec]
		var a: Vector2 = after[spec]
		check(a.x >= b.x * 0.9 and a.y >= b.y * 0.9, "%s: avg %.1f -> %.1f, 1%% low %.1f -> %.1f" % [spec, b.x, a.x, b.y, a.y])


# spec -> Vector2(avg fps, 1% low) from a device_bench.ps1 table.
func _read_table(path: String) -> Dictionary:
	var out := {}
	if not FileAccess.file_exists(path):
		return out
	for line in FileAccess.get_file_as_string(path).split("\n"):
		var c := line.split("|")
		if c.size() < 6 or not c[1].strip_edges().contains(" ") or not c[3].strip_edges().is_valid_float():
			continue
		out[c[1].strip_edges()] = Vector2(c[3].strip_edges().to_float(), c[4].strip_edges().to_float())
	return out


func _backup_saves() -> void:
	for path: String in ["user://test_sandbox/settings.cfg", "user://test_sandbox/save.cfg"]:
		_backup[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null


func _restore_saves() -> void:
	for path: String in _backup:
		if _backup[path] == null:
			DirAccess.remove_absolute(path)
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(_backup[path])