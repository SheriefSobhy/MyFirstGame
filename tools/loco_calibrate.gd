extends SceneTree
## Plays each Pro Rifle Pack locomotion loop (rifle_pro_anims.res) on the
## soldier skeleton and measures how fast the planted toe moves (in place,
## so that is the clip's real ground speed): the same rule as test_tps.gd
## _foot_slide (the lower toe, within 3 cm of the lowest it gets).
##   godot --headless --path . --script res://tools/loco_calibrate.gd [-- --write]
## --write stores it as each clip's "ground_speed" (the blend matches it to
## the movement speed), keeping the import's as "hips_speed".

const LIB := "res://assets/models/enemies/rifle_pro_anims.res"
const DIRS := ["f", "fl", "l", "bl", "b", "br", "r", "fr"]
const HZ := 120.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var write := "--write" in OS.get_cmdline_user_args()
	var scene: Node3D = load("res://assets/models/enemies/soldier_high.glb").instantiate()
	root.add_child(scene)
	var skel: Skeleton3D = scene.find_children("*", "Skeleton3D", true, false)[0]
	var lib: AnimationLibrary = load(LIB)
	var ap := AnimationPlayer.new()
	scene.add_child(ap)
	ap.root_node = ap.get_path_to(skel.get_parent())
	ap.add_animation_library(&"", lib)
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var lt := skel.find_bone("LeftToeBase")
	var rt := skel.find_bone("RightToeBase")
	for g: String in ["walk", "run", "sprint", "crouch"]:
		for d: String in DIRS:
			var n := g + "_" + d
			var a := lib.get_animation(n)
			ap.play(n)
			var samples := []
			var steps := int(a.length * HZ) * 2
			for i in steps + 1:
				ap.seek(fmod(i / HZ, a.length), true)
				skel.force_update_all_bone_transforms()
				var l := skel.get_bone_global_pose(lt).origin
				var r := skel.get_bone_global_pose(rt).origin
				samples.append([l, 0] if l.y < r.y else [r, 1])
			var low := INF
			for s: Array in samples:
				low = minf(low, (s[0] as Vector3).y)
			var total := Vector2.ZERO
			var k := 0
			for i in range(1, samples.size()):
				var p: Vector3 = samples[i - 1][0]
				var q: Vector3 = samples[i][0]
				if samples[i - 1][1] == samples[i][1] and p.y < low + 0.03 and q.y < low + 0.03 \
						and p.distance_to(q) < 0.2:
					total += Vector2(q.x - p.x, q.z - p.z) * HZ
					k += 1
			var mean := total / maxi(k, 1)
			var speed := mean.length()
			# The way the feet push the body (opposite to the planted toe's slide
			# in place), degrees: 0 = forward, 90 = right (the model faces +Z, +X
			# is its left).
			var foot_angle := rad_to_deg(atan2(mean.x, -mean.y))
			print("%-10s import %.2f  engine %.2f  feet at %6.1f deg  (%d planted samples)" % [n, a.get_meta("ground_speed", 0.0), speed, foot_angle, k])
			if write:
				if not a.has_meta("hips_speed"):
					a.set_meta("hips_speed", a.get_meta("ground_speed", 0.0))
				a.set_meta("ground_speed", speed)
	if write:
		print("save: ", error_string(ResourceSaver.save(lib, LIB, ResourceSaver.FLAG_COMPRESS)))
	quit()
