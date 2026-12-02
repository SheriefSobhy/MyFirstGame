extends SceneTree
## Settings > Animations: New (anim/), on the Combat Yard, on platforms built
## high above the map:
##   godot --headless --path . --script res://tools/test_motion.gd [-- --shots <dir>]
## Deaths by hit direction (front / back / right / left, headshots, crouched
## headshot), ragdolls (High only, visual only, at most 3, gone with the
## body), foot IK on a slope (third-person player and soldier), and the
## Classic fallback. With --shots (and a window): pictures of the deaths.
## Prints PASS/FAIL per check and exits with code 1 if anything failed.

const MCfg := preload("res://anim/motion_config.gd")
const Progression := preload("res://progression_config.gd")
const Ragdoll := preload("res://anim/ragdoll.gd")
const PLATFORM := Vector3(0, 80, 0)
const SLOPE := Vector3(40, 80, 0)
const SLOPE_DEG := 20.0

var main: Node
var player: Node
var settings: Node
var failures := 0
var shots_dir := ""
var _backup := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--shots")
	if i >= 0 and i + 1 < args.size():
		shots_dir = args[i + 1]
		DirAccess.make_dir_recursive_absolute(shots_dir)
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func frames(n: int) -> void:
	for i in n:
		_quiet()
		await physics_frame
	await process_frame


func seconds(t: float) -> void:
	var end := Time.get_ticks_msec() + int(t * 1000.0)
	while Time.get_ticks_msec() < end:
		await frames(1)


func _quiet() -> void:
	if main == null or not is_instance_valid(main):
		return
	main.spawn_timer.stop()
	if "_spawn_queue" in main:
		main._spawn_queue.clear()
	if paused and not player.is_dead:
		paused = false
		main.hud.pause_menu.visible = false


func _run() -> void:
	settings = root.get_node("Settings")
	for path: String in ["user://test_sandbox/settings.cfg", "user://test_sandbox/save.cfg"]:
		_backup[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	root.get_node("Progress").xp = Progression.xp_for_level(15)
	check(settings.new_animations(), "Animations: New is the default")
	settings.quality = settings.Quality.HIGH
	change_scene_to_file("res://maps/combat_yard.tscn")
	await frames(10)
	main = current_scene
	player = main.player
	player.invincible = true
	for e in main.enemies.get_children():
		e.queue_free()
	_build_platforms()
	await frames(3)
	await _test_deaths()
	await _test_ragdolls()
	await _test_foot_ik()
	await _test_classic()
	_finish()


func _finish() -> void:
	settings.animations = "new"
	for path: String in _backup:
		if _backup[path] == null:
			DirAccess.remove_absolute(path)
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(_backup[path])
	print("\n%s: %d failure(s)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)


# A flat floor, and a slope tilted sideways (x) next to it.
func _build_platforms() -> void:
	var floor := _box(Vector3(30, 1, 30), PLATFORM - Vector3(0, 0.5, 0), Basis())
	floor.name = "TestFloor"
	var slope := _box(Vector3(12, 1, 12), SLOPE - Vector3(0, 0.5, 0), Basis(Vector3.BACK, deg_to_rad(SLOPE_DEG)))
	slope.name = "TestSlope"


func _box(size: Vector3, at: Vector3, basis: Basis) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	body.add_child(mesh)
	main.add_child(body)
	body.global_transform = Transform3D(basis, at)
	return body


func _soldier(at: Vector3, yaw_deg: float) -> Node:
	var s: Node = main.SOLDIER_SCENE.instantiate()
	s.kind = "soldier"
	s.alert = false
	s.guard_post = at
	s.guard_yaw = yaw_deg
	s.rotation.y = deg_to_rad(yaw_deg)
	s.position = at + Vector3.UP * 0.05
	main.enemies.add_child(s)
	s._route.assign([at])
	return s


# Kills `s` with a hit coming from `from_dir` (world, flat), like the gun
# does (the hit point on that side; take_damage pushes it the other way).
func _kill(s: Node, from_dir: Vector3, headshot := false) -> void:
	var at: Vector3 = s.global_position + Vector3.UP * 1.2 + from_dir.normalized() * 0.3
	s.take_damage(999, at, from_dir.normalized(), headshot)


func _look_at(target: Vector3, from: Vector3) -> void:
	player.global_position = from
	player.velocity = Vector3.ZERO
	var d := target - from
	player.rotation.y = atan2(-d.x, -d.z)
	player.head.rotation.x = -0.25


func _shot(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shots_dir.path_join(name + ".png"))


func _test_deaths() -> void:
	# The soldier faces -Z (yaw 0); "from" = where the shot comes from.
	var cases := [[Vector3(0, 0, -1), false, false, "death_front", "front"],
			[Vector3(0, 0, 1), false, false, "death_back", "back"],
			[Vector3(1, 0, 0), false, false, "death_right", "right"],
			[Vector3(-1, 0, 0), false, false, "death_left", "left"],
			[Vector3(0, 0, -1), true, false, "death_head_front", "headshot_front"],
			[Vector3(0, 0, 1), true, false, "death_head_back", "headshot_back"],
			[Vector3(0, 0, -1), true, true, "death_crouch_head", "crouched_headshot"]]
	settings.quality = settings.Quality.MEDIUM  # clips only (pictures of the clip)
	for c: Array in cases:
		var at := PLATFORM + Vector3(0, 0, -6)
		var s := _soldier(at, 0.0)
		await frames(5)
		var yaw0: float = s.rotation.y
		if c[2]:
			s._crouch_amount = 1.0
		_look_at(at + Vector3.UP, at + Vector3(4.0, 1.0, 3.0) if c[4] != "left" else at + Vector3(-4.0, 1.0, 3.0))
		_kill(s, c[0], c[1])
		await frames(2)
		check(s.death_clip == c[3] and absf(wrapf(s.rotation.y - yaw0, -PI, PI)) < 0.5,
				"shot from the %s: %s, no turn round (%s)" % [c[4], c[3], s.death_clip])
		await seconds(0.9)
		await _shot("death_" + String(c[4]))
		await seconds(0.4)
		s.queue_free()
		await frames(2)


func _test_ragdolls() -> void:
	# High: at most RAGDOLL_MAX at once, visual only.
	settings.quality = settings.Quality.HIGH
	var list := []
	for i in 5:
		list.append(_soldier(PLATFORM + Vector3(-6.0 + i * 3.0, 0, -8), 0.0))
	await frames(5)
	_look_at(PLATFORM + Vector3(0, 1, -8), PLATFORM + Vector3(0, 1.5, 0))
	for s: Node in list:
		_kill(s, Vector3(0, 0, -1))
	await seconds(MCfg.RAGDOLL_DELAY + 0.2)
	var with := list.filter(func(s: Node) -> bool: return s.ragdoll != null)
	check(with.size() == MCfg.RAGDOLL_MAX and Ragdoll.active_count() == MCfg.RAGDOLL_MAX,
			"High: %d of 5 deaths go ragdoll (at most %d at once)" % [with.size(), MCfg.RAGDOLL_MAX])
	var visual := true
	for s: Node in with:
		for b: PhysicalBone3D in s.ragdoll.bones:
			visual = visual and b.collision_layer == 0 and b.collision_mask == MCfg.RAGDOLL_LAYER_MASK
	check(visual and not with.is_empty() and with[0].ragdoll.bones.size() >= 10,
			"ragdolls are visual only (no collision layer; they land on the level)")
	await _shot("ragdoll_fall")
	await seconds(1.5)
	var settled := true
	for s: Node in with:
		var hips: Vector3 = s.ragdoll.bones[0].global_position
		settled = settled and hips.distance_to(s.global_position) < 2.5 and hips.y > PLATFORM.y - 0.2 and hips.y < PLATFORM.y + 0.6
	check(settled, "each ragdoll lies where it fell, on the floor (no explosions, no falling through)")
	await _shot("ragdoll_down")
	# Gone with the body.
	await seconds(2.6)
	var gone := list.all(func(s: Variant) -> bool: return not is_instance_valid(s))
	check(gone and Ragdoll.active_count() == 0, "corpses and ragdolls are cleaned up (%d left)" % Ragdoll.active_count())
	# Medium: the clip only.
	settings.quality = settings.Quality.MEDIUM
	var m := _soldier(PLATFORM + Vector3(0, 0, -8), 0.0)
	await frames(5)
	_kill(m, Vector3(0, 0, -1))
	await seconds(MCfg.RAGDOLL_DELAY + 0.2)
	check(m.ragdoll == null and m.death_clip == "death_front", "Medium: no ragdoll, the death clip")
	m.queue_free()
	await frames(2)


# Each toe's height above the ground straight under it (m), as posed (the
# modifiers' pose only exists during skeleton_updated).
func _toe_gaps(skel: Skeleton3D, exclude: Array[RID]) -> Array:
	var toes := []
	var grab := func() -> void:
		if toes.is_empty():
			for b: String in ["LeftToeBase", "RightToeBase"]:
				toes.append(skel.global_transform * skel.get_bone_global_pose(skel.find_bone(b)).origin)
	skel.skeleton_updated.connect(grab)
	await frames(3)
	skel.skeleton_updated.disconnect(grab)
	var gaps := []
	for p: Vector3 in toes:
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN * 2.0, 1, exclude)
		var hit := skel.get_world_3d().direct_space_state.intersect_ray(q)
		gaps.append(INF if hit.is_empty() else p.y - (hit.position as Vector3).y)
	return gaps


# How far the toes are from where they sit on flat ground (m, worst one).
static func _off_flat(gaps: Array, flat: Array) -> float:
	if gaps.size() < 2 or flat.size() < 2:
		return INF
	return maxf(absf(gaps[0] - flat[0]), absf(gaps[1] - flat[1]))


func _test_foot_ik() -> void:
	# Third person, flat floor then the slope (across the body: one foot uphill).
	settings.camera_mode = "tpp"
	player.set_third_person(true)
	await frames(3)
	var body: Node3D = player.tps_character()
	check(body.new_anims and body.foot_ik != null, "third person: foot IK on (High)")
	var ex: Array[RID] = [player.get_rid()]
	player.global_position = PLATFORM + Vector3(0, 0.2, 4)
	player.rotation.y = 0.0
	player.velocity = Vector3.ZERO
	await seconds(1.0)
	var ik: RefCounted = body.foot_ik
	var flat: Array = await _toe_gaps(body.skel, ex)
	check(absf(ik.offsets[0]) < 0.01 and absf(ik.offsets[1]) < 0.01 and absf(ik.hip_drop) < 0.01, "flat floor: no change")
	player.global_position = SLOPE + Vector3(0, 1.0, 0)
	await seconds(1.5)
	var gaps: Array = await _toe_gaps(body.skel, ex)
	check(ik.offsets[0] * ik.offsets[1] < 0.0 and ik.hip_drop < -0.015,
			"slope: one foot's ground higher, one lower (%.2f, %.2f m), the hips drop %.2f m" % [ik.offsets[0], ik.offsets[1], ik.hip_drop])
	check(_off_flat(gaps, flat) < 0.04,
			"slope: neither foot floats nor sinks (toes %.2f / %.2f m above the ground, %.2f / %.2f on flat)" % [gaps[0], gaps[1], flat[0], flat[1]])
	await _shot("foot_ik_player_slope")
	settings.camera_mode = "fpp"
	player.set_third_person(false)
	# Soldiers: one on the flat floor, one on the slope (the camera near both).
	var sf := _soldier(PLATFORM + Vector3(6, 0, 4), 0.0)
	var s := _soldier(SLOPE + Vector3(0, 0.6, 2.0), 0.0)
	_look_at(s.global_position + Vector3.UP * 0.6, s.global_position + Vector3(0, 1.0, 4.0))
	await seconds(1.5)
	var sik: RefCounted = s._motion.foot_ik
	var sfx: Array[RID] = [sf.get_rid()]
	var sx: Array[RID] = [s.get_rid()]
	var sflat: Array = await _toe_gaps(sf._skel, sfx)
	var sg: Array = await _toe_gaps(s._skel, sx)
	check(sik != null and absf(sik.offsets[0] - sik.offsets[1]) > 0.05 and _off_flat(sg, sflat) < 0.04,
			"soldier on the slope: feet on the ground (offsets %.2f / %.2f, toes %.2f / %.2f, flat %.2f / %.2f)"
			% [sik.offsets[0], sik.offsets[1], sg[0], sg[1], sflat[0], sflat[1]])
	await _shot("foot_ik_soldier_slope")
	s.queue_free()
	sf.queue_free()
	# Low: no foot IK.
	settings.quality = settings.Quality.LOW
	var low := _soldier(PLATFORM + Vector3(5, 0, -4), 0.0)
	await frames(3)
	check(low._motion != null and low._motion.foot_ik == null, "Low: soldiers skip foot IK")
	low.queue_free()
	settings.quality = settings.Quality.HIGH
	await frames(2)


func _test_classic() -> void:
	settings.animations = "classic"
	var s := _soldier(PLATFORM + Vector3(0, 0, -6), 0.0)
	await frames(5)
	check(not s.new_anims and s._motion == null and not s._tree.has_animation_library(&"pro"),
			"Classic: the soldier gets the earlier tree")
	_kill(s, Vector3(0, 0, 1))
	await seconds(MCfg.RAGDOLL_DELAY + 0.2)
	check(s.death_clip == "" and s.ragdoll == null, "Classic: the classic death (spun round, no ragdoll)")
	s.queue_free()
	settings.camera_mode = "tpp"
	settings.changed.emit()
	await frames(3)
	check(not player.tps_character().new_anims and player.tps_character().foot_ik == null, "Classic: the third-person body too")
	settings.camera_mode = "fpp"
	settings.animations = "new"
	settings.changed.emit()
	await frames(3)
	check(player._tps.new_anims, "back to New: the body is rebuilt")
