extends SceneTree
## The third-person body from outside, per movement state (needs a window):
##   godot --path . --script res://tools/tps_lab.gd -- --out <dir> [--states idle,run] [--views side,front,game]
## On a platform above the Combat Yard: each state is held for a moment,
## then pictures from the side, the front-left and the game camera. Also
## prints the chest twist, legs' yaw and gait per state.

const Progression := preload("res://progression_config.gd")
const PLATFORM := Vector3(0, 60, 0)
const STATES := {
	"idle": [Vector2.ZERO, false, false, 0.0],
	"run": [Vector2(0, -1), false, false, 0.0],
	"walk": [Vector2(0, -0.3), false, false, 0.0],
	"strafe_r": [Vector2(1, 0), false, false, 0.0],
	"strafe_l": [Vector2(-1, 0), false, false, 0.0],
	"diag_fr": [Vector2(0.7, -0.7), false, false, 0.0],
	"diag_fl": [Vector2(-0.7, -0.7), false, false, 0.0],
	"back": [Vector2(0, 1), false, false, 0.0],
	"diag_bl": [Vector2(-0.7, 0.7), false, false, 0.0],
	"sprint": [Vector2(0, -1), true, false, 0.0],
	"aim": [Vector2.ZERO, false, true, 0.0],
	"turn50": [Vector2.ZERO, false, false, 50.0],
}

var out := ""
var states: Array = STATES.keys()
var views := ["side", "front", "game"]
var at := 1.2
var main: Node
var player: Node
var cam: Camera3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	out = args[i + 1] if i >= 0 else "user://tps_lab"
	DirAccess.make_dir_recursive_absolute(out)
	i = args.find("--states")
	if i >= 0:
		states = Array(args[i + 1].split(","))
	i = args.find("--views")
	if i >= 0:
		views = Array(args[i + 1].split(","))
	i = args.find("--at")
	if i >= 0:
		at = float(args[i + 1])
	_run.call_deferred()


func _quiet() -> void:
	main.spawn_timer.stop()
	if "_spawn_queue" in main:
		main._spawn_queue.clear()
	if paused:
		paused = false
		main.hud.pause_menu.visible = false


func _wait(t: float) -> void:
	var end := Time.get_ticks_msec() + int(t * 1000.0)
	while Time.get_ticks_msec() < end:
		_quiet()
		await physics_frame
	await process_frame


func _run() -> void:
	var settings := root.get_node("Settings")
	var had := FileAccess.file_exists("user://test_sandbox/settings.cfg")
	var backup := FileAccess.get_file_as_bytes("user://test_sandbox/settings.cfg") if had else PackedByteArray()
	root.get_node("Progress").xp = Progression.xp_for_level(15)
	settings.quality = 2
	change_scene_to_file("res://maps/combat_yard.tscn")
	while current_scene == null or not ("player" in current_scene) or current_scene.player == null:
		await process_frame
	for n in 10:
		await physics_frame
	main = current_scene
	player = main.player
	for e in main.enemies.get_children():
		e.free()
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.45, 0.45, 0.42)
	mesh.material = m
	mi.mesh = mesh
	body.add_child(mi)
	main.add_child(body)
	body.global_position = PLATFORM - Vector3(0, 0.5, 0)
	settings.set_value("camera_mode", "tpp")
	await _wait(0.3)
	cam = Camera3D.new()
	main.add_child(cam)
	cam.fov = 40.0
	for s: String in states:
		var d: Array = STATES[s]
		player.global_position = PLATFORM
		player.velocity = Vector3.ZERO
		player.rotation.y = 0.0
		player.head.rotation.x = 0.0
		player.touch_move = Vector2.ZERO
		await _wait(0.6)
		if d[3] != 0.0:
			player.rotate_y(deg_to_rad(d[3]))
		player.touch_move = d[0]
		if d[1]:
			Input.action_press("sprint")
		player._aim_wanted = d[2]
		await _wait(at)
		var tps: Node3D = player.tps_character()
		var gx: Vector3 = tps.rig.gun.global_basis.x.normalized()
		var pb: Basis = player.global_basis
		print("   barrel right %.2f up %.2f fwd %.2f" % [gx.dot(pb.x), gx.dot(pb.y), -gx.dot(pb.z)])
		print("%-9s gait %-6s leg_yaw %5.0f twist %5.0f speed %.1f" % [s, tps._legs, rad_to_deg(tps._leg_offset),
				rad_to_deg(tps.rig.twist), Vector2(player.velocity.x, player.velocity.z).length()])
		for v: String in views:
			var p: Vector3 = player.global_position
			var b: Basis = player.global_basis
			if v == "game":
				player.camera.make_current()
			else:
				var dir: Vector3 = b.x if v == "side" else (-b.z - b.x * 0.8).normalized()
				cam.global_position = p + dir * 4.0 + Vector3(0, 1.0, 0)
				cam.look_at(p + Vector3(0, 0.95, 0))
				cam.make_current()
			await process_frame
			await process_frame
			root.get_texture().get_image().save_png(out.path_join("%s_%s.png" % [s, v]))
		Input.action_release("sprint")
		player._aim_wanted = false
		player.touch_move = Vector2.ZERO
	settings.camera_mode = "fpp"
	if had:
		var f := FileAccess.open("user://test_sandbox/settings.cfg", FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	else:
		DirAccess.remove_absolute("user://test_sandbox/settings.cfg")
	quit(0)
