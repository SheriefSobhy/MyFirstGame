extends SceneTree
## Raw Mixamo clips next to what the game plays (needs a window):
##   godot --path . --script res://tools/tps_anim_lab.gd -- --out <dir> [--at 0.3] [--clips aim,walk]
## Per clip: the source FBX skeleton (sticks, left) and the player_anims.res
## clip on the soldier mesh (right), front and side views.

const SRC := "res://art_source/mixamo/"
const SET := preload("res://tools/mixamo_anims.gd")

var out := ""
var at := 0.3
var clips := ["aim", "walk", "walk_left", "walk_right", "walk_back", "run", "pistol_idle", "crouch"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--out")
	out = args[i + 1] if i >= 0 else "user://lab"
	DirAccess.make_dir_recursive_absolute(out)
	i = args.find("--at")
	if i >= 0:
		at = float(args[i + 1])
	i = args.find("--clips")
	if i >= 0:
		clips = Array(args[i + 1].split(","))
	_run.call_deferred()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.6, 0.65)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0)
	world.add_child(sun)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = 40
	var lib: AnimationLibrary = load("res://assets/models/enemies/player_anims.res")
	for clip: String in clips:
		var def: Array = SET.PLAYER_SET[clip]
		var doc := FBXDocument.new()
		var state := FBXState.new()
		doc.append_from_file(ProjectSettings.globalize_path(SRC + def[0] + ".fbx"), state)
		var raw: Node3D = doc.generate_scene(state)
		world.add_child(raw)
		raw.position = Vector3(-0.8, 0, 0)
		var rskel: Skeleton3D = raw.find_children("*", "Skeleton3D", true, false)[0]
		var rap: AnimationPlayer = raw.find_children("*", "AnimationPlayer", true, false)[0]
		var an: String = rap.get_animation_list()[0]
		var hips := rskel.find_bone("mixamorig_Hips")
		if hips < 0:
			hips = rskel.find_bone("Hips")
		var sticks := MeshInstance3D.new()
		var im := ImmediateMesh.new()
		sticks.mesh = im
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.9, 0.1, 0.1)
		m.no_depth_test = true
		sticks.material_override = m
		world.add_child(sticks)

		var soldier: Node3D = load("res://assets/models/enemies/soldier_high.glb").instantiate()
		world.add_child(soldier)
		soldier.position = Vector3(0.8, 0, 0)
		var sskel: Skeleton3D = soldier.find_children("*", "Skeleton3D", true, false)[0]
		var ap := AnimationPlayer.new()
		soldier.add_child(ap)
		ap.root_node = ap.get_path_to(sskel.get_parent())
		ap.add_animation_library(&"", lib)
		var a: Animation = lib.get_animation(clip)
		var t := a.length * at
		ap.play(clip, 0.0, 0.0)
		ap.seek(t, true)
		rap.play(an, 0.0, 0.0)
		rap.seek(minf(t, rap.get_animation(an).length), true)
		for view: String in ["front", "side"]:
			var yaw := 0.0 if view == "front" else PI / 2.0
			cam.global_position = Vector3(sin(yaw) * 5.0, 1.0, cos(yaw) * 5.0)
			cam.look_at(Vector3(0, 0.9, 0))
			for n in 4:
				await process_frame
			im.clear_surfaces()
			im.surface_begin(Mesh.PRIMITIVE_LINES)
			var sc := rskel.global_transform
			# Raw skeleton: hips kept in place (root motion) like the retarget.
			var off := sc * rskel.get_bone_global_pose(hips).origin
			off = Vector3(off.x - raw.global_position.x, 0, off.z - raw.global_position.z)
			for b in rskel.get_bone_count():
				var p := rskel.get_bone_parent(b)
				if p < 0:
					continue
				im.surface_add_vertex(sc * rskel.get_bone_global_pose(p).origin - off)
				im.surface_add_vertex(sc * rskel.get_bone_global_pose(b).origin - off)
			im.surface_end()
			await process_frame
			await process_frame
			root.get_texture().get_image().save_png(out.path_join("%s_%s.png" % [clip, view]))
		raw.queue_free()
		soldier.queue_free()
		await process_frame
	print("lab done")
	quit(0)
