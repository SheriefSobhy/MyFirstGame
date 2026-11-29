extends SceneTree
## Sight pictures (window needed, phone-shaped by default):
##   godot --path . --script res://tools/optic_shots.gd -- --shots <dir> [--size 1560x720]
##       [--guns ak,rifle] [--quality high|low|both] [--modes fpp,tpp]
## Every optic that fits each gun, aimed in, first and third person, on the
## Yard: <gun>_<optic>_<mode>_<quality>.png, plus each gun at the hip.

const Weapons := preload("res://weapon_stats.gd")
const Cfg := preload("res://attachments_config.gd")
const Progression := preload("res://progression_config.gd")
const SIGHTS := ["red_dot", "holo", "x2", "x4", "x8"]

var dir := "builds/optics"
var size := Vector2i(1560, 720)
var guns := ["ak", "rifle"]
var qualities := ["high"]
var modes := ["fpp", "tpp"]
var main: Node
var player: Node
var settings: Node


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size() - 1:
		match args[i]:
			"--shots":
				dir = args[i + 1]
			"--size":
				var p := args[i + 1].split("x")
				size = Vector2i(int(p[0]), int(p[1]))
			"--guns":
				guns = Array(args[i + 1].split(","))
			"--quality":
				qualities = ["high", "low"] if args[i + 1] == "both" else [args[i + 1]]
			"--modes":
				modes = Array(args[i + 1].split(","))
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		if main and is_instance_valid(main) and "spawn_timer" in main:
			main.spawn_timer.stop()
			main._spawn_queue.clear()
			if paused:   # the window lost focus: no pause menu in the pictures
				paused = false
				main.hud.pause_menu.visible = false
		await physics_frame
	await process_frame


func _index(vm: String) -> int:
	for i in Weapons.LIST.size():
		if Weapons.LIST[i].view_model == vm:
			return i
	return -1


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("saved ", name)


func _run() -> void:
	DisplayServer.window_set_size(size)
	root.size = size
	settings = root.get_node("Settings")
	var progress: Node = root.get_node("Progress")
	progress.xp = Progression.xp_for_level(20)
	for id: String in Cfg.LIST:
		if not progress.owns_attachment(id):
			progress.attachments_owned.append(id)
	for q: String in qualities:
		settings.quality = settings.Quality.HIGH if q == "high" else settings.Quality.LOW
		for mode: String in modes:
			settings.camera_mode = mode
			change_scene_to_file("res://main.tscn")
			for i in 15:
				await process_frame
				await physics_frame
			main = current_scene
			player = main.player
			player.invincible = true
			main.revives_left = 0
			for e in main.enemies.get_children():
				e.free()
			main.hud.touch_controls.visible = false
			player.own_all_weapons()
			# A view down the yard's long side.
			player.global_position = Vector3(0, 0.2, 9)
			player.rotation.y = 0.0
			await frames(10)
			# The wave banner and toasts fade first.
			for k in 360:
				await frames(1)
			for vm: String in guns:
				var i := _index(vm)
				player.switch_to(i)
				await frames(40)
				for id: String in SIGHTS:
					if not Cfg.fits(vm, id):
						continue
					player.set_attachment(i, "sight", id)
					await frames(3)
					player._aim_wanted = true
					await frames(45)
					player._aim_breath_t = 0.0
					player._sway = Vector2.ZERO
					player.head.rotation.x = 0.0
					var t0 := Time.get_ticks_usec()
					await frames(60)
					var fps := 60.0 / ((Time.get_ticks_usec() - t0) / 1e6)
					player.head.rotation.x = 0.0
					await _shot("%s_%s_%s_%s" % [vm, id, mode, q])
					print("   %.0f fps (aimed)" % fps)
					player._aim_wanted = false
					await frames(30)
				player.set_attachment(i, "sight", "x4" if Cfg.fits(vm, "x4") else "")
				await frames(20)
				await _shot("%s_hip_%s_%s" % [vm, mode, q])
				player.set_attachment(i, "sight", "")
	settings.camera_mode = "fpp"
	quit(0)
