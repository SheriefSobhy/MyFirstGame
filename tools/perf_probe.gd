extends SceneTree
## Frame time probe (needs a window, not --headless):
##   godot --path . --script res://tools/perf_probe.gd -- --out <file> [--steady] [--hitch]
## --steady: per map and Low/Medium/High, with a group of enemies in view:
##   frame time (avg / 95th percentile), draw calls, triangles. Vsync off.
## --hitch: a scripted fight (first and second spawn of every enemy type,
##   every gun, grenade, kills) and the longest frame after each event.
## --maps yard,town: only these maps.

const Maps := preload("res://maps.gd")
const MapShots := preload("res://tools/map_shots.gd")
const WINDOW := 20            # frames watched after each event

var S: Node
var out_path := ""
var lines: Array[String] = []
var maps_arg := PackedStringArray()


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	if i >= 0:
		out_path = args[i + 1]
	i = args.find("--maps")
	if i >= 0:
		maps_arg = args[i + 1].split(",")
	S = root.get_node("Settings")
	_run.call_deferred(args)


func _run(args: PackedStringArray) -> void:
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var saved: int = S.quality
	if args.has("--hitch"):
		S.quality = 1
		for mode: String in [Maps.ZOMBIES, Maps.COMBAT]:
			for id: String in _ids(["yard"]):
				await _hitch(Maps.for_mode(id, mode), mode)
	if args.has("--steady"):
		_log("STEADY map        quality  avg_ms  p95_ms  draws   tris")
		for id: String in _ids(["yard", "town", "warehouse"]):
			for q in 3:
				S.quality = q
				await _steady(id, q)
	S.quality = saved
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
	quit()


func _ids(default_ids: Array) -> Array:
	return Array(maps_arg) if not maps_arg.is_empty() else default_ids


func _log(s: String) -> void:
	lines.append(s)
	print(s)


func _load(m: Dictionary) -> Node:
	change_scene_to_file(m.scene)
	for i in 10:
		await process_frame
		await physics_frame
	var main := current_scene
	Engine.max_fps = 0
	main.spawn_timer.stop()
	main.revives_left = 0
	main.player.invincible = true
	while not main.navmesh_ready():
		await physics_frame
		await process_frame
	return main


# Longest and average frame (ms) over the next `frames` frames.
func _frames(frames: int) -> Vector2:
	var worst := 0.0
	var sum := 0.0
	var last := Time.get_ticks_usec()
	for f in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		last = now
		worst = maxf(worst, ms)
		sum += ms
	return Vector2(worst, sum / frames)


func _event(label: String, action: Callable, frames := WINDOW) -> void:
	await process_frame
	var t0 := Time.get_ticks_usec()
	action.call()
	var call_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var r: Vector2 = await _frames(frames)
	_log("HITCH %-28s call %6.1f ms   worst frame %6.1f ms   avg %5.1f ms" % [label, call_ms, r.x, r.y])


func _spawn(main: Node, kind: String) -> void:
	main._spawn_queue.push_front(kind)
	main._to_spawn = 100
	main.spawn_enemy()


func _hitch(m: Dictionary, mode: String) -> void:
	var t0 := Time.get_ticks_usec()
	var main := await _load(m)
	_log("HITCH == %s %s (Medium), load %.0f ms" % [m.id, mode, (Time.get_ticks_usec() - t0) / 1000.0])
	main.spawn_timer.stop()
	var player: CharacterBody3D = main.player
	player.own_all_weapons()
	player.set_infinite_ammo(true)
	player.infinite_grenades = true
	for e in main.enemies.get_children():
		e.free()
	await _frames(40)
	var base: Vector2 = await _frames(60)
	_log("HITCH %-28s worst %6.1f ms  avg %5.1f ms" % ["idle", base.x, base.y])
	var kinds: Array = ["soldier"] if mode == Maps.COMBAT else ["normal", "runner", "soldier", "brute", "exploder", "boss"]
	for round_n in 2:
		for kind: String in kinds:
			await _event("spawn %s #%d" % [kind, round_n + 1], _spawn.bind(main, kind))
		await _frames(30)
		# Damage then kill everything (hit effects, blood, deaths, drops).
		for e: Node in main.enemies.get_children():
			if e.state == e.State.DEAD:
				continue
			var pos: Vector3 = e.global_position + Vector3.UP
			await _event("hit %s #%d" % [e.kind, round_n + 1], e.take_damage.bind(1, pos, Vector3.BACK, true), 6)
			await _event("kill %s #%d" % [e.kind, round_n + 1], e.take_damage.bind(9999, pos, Vector3.BACK, true), 12)
		await _frames(30)
		for e in main.enemies.get_children():
			e.free()
		await _frames(30)
	for i in player.Weapons.LIST.size():
		var name: String = player.Weapons.LIST[i].name
		await _event("switch %s" % name, player.switch_to.bind(i))
		await create_timer(1.0).timeout
		await _event("first shot %s" % name, player.shoot)
		await create_timer(1.2).timeout
		await _event("reload %s" % name, player.start_reload, 10)
		await create_timer(0.3).timeout
	for n in 2:
		await _event("grenade throw #%d" % (n + 1), func() -> void:
			player.start_grenade()
			player.throw_grenade())
		await create_timer(1.5).timeout
		await _event("grenade blast #%d" % (n + 1), func() -> void: pass, 200)
		await create_timer(2.0).timeout
	await _event("third person on", player.set_third_person.bind(true))
	await create_timer(1.0).timeout
	await _event("tps shot", player.shoot)
	await _event("third person off", player.set_third_person.bind(false))


func _steady(id: String, q: int) -> void:
	var main := await _load(Maps.for_mode(id, Maps.ZOMBIES))
	S.changed.emit()
	main.set_process(false)
	main.get_node("HUD").visible = false
	var player: Node3D = main.player
	var cam := Camera3D.new()
	cam.fov = (player.get_node("Head/Camera3D") as Camera3D).fov
	cam.far = 200.0
	main.add_child(cam)
	# A group of enemies in front of the first view, frozen.
	var views: Array = MapShots.VIEWS[id]
	var from: Vector3 = views[0][1]
	var fwd: Vector3 = ((views[0][2] - from) * Vector3(1, 0, 1)).normalized()
	var kinds := ["normal", "normal", "normal", "runner", "soldier", "brute", "exploder", "normal"]
	for i in kinds.size():
		_spawn(main, kinds[i])
		var e: Node3D = main.enemies.get_child(i)
		e.global_position = from * Vector3(1, 0, 1) + fwd * (4.0 + i * 0.9) + fwd.cross(Vector3.UP) * ((i % 3) - 1) * 1.2
		e.process_mode = Node.PROCESS_MODE_DISABLED
		e.silent = true
	player.process_mode = Node.PROCESS_MODE_DISABLED
	cam.make_current()
	var times: Array[float] = []
	var draws := 0.0
	var tris := 0.0
	for v: Array in views:
		cam.global_position = v[1]
		cam.look_at(v[2], Vector3.UP)
		await _frames(30)
		var last := Time.get_ticks_usec()
		for f in 90:
			cam.rotate_y(sin(f * 0.07) * 0.01)
			await process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			last = now
			draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			tris += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	times.sort()
	var n := times.size()
	var avg := 0.0
	for t in times:
		avg += t
	_log("STEADY %-10s %-7s %6.2f  %6.2f  %5.0f  %7.0f" % [id, ["Low", "Medium", "High"][q], avg / n,
			times[int(n * 0.95)], draws / n, tris / n])
