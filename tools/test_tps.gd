extends SceneTree
## Third-person mode (Settings > Camera: TPP, tps/), on the Combat Yard:
##   godot --headless --path . --script res://tools/test_tps.gd [-- --shots <dir>]
## The checks run on a platform built high above the map (nothing else in
## the way), with the map's soldiers kept from spawning. With --shots (and a
## window) it also saves pictures of the body, aiming, pistol, reload,
## crouch, the swapped shoulder and the scope.
## Prints PASS/FAIL per check and exits with code 1 if anything failed.

const Weapons := preload("res://weapon_stats.gd")
const Cfg := preload("res://tps/tps_config.gd")
const MCfg := preload("res://anim/motion_config.gd")
const Progression := preload("res://progression_config.gd")
const SETTINGS_PATH := "user://test_sandbox/settings.cfg"
const PLATFORM := Vector3(0, 60, 0)

var main: Node
var player: Node
var hud: Node
var settings: Node
var failures := 0
var shots_dir := ""
var _settings_backup := PackedByteArray()
var _had_settings := false
var _hits: Array = []
var _let_pause := false   # the tuning test pauses on purpose
var _flash_seen := false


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


# No soldiers spawning in the middle of the checks.
func _quiet() -> void:
	if main == null or not is_instance_valid(main):
		return
	main.spawn_timer.stop()
	if "_spawn_queue" in main:
		main._spawn_queue.clear()
	# A window that isn't focused pauses the game (hud.gd): keep it running.
	if paused and not player.is_dead and not _let_pause:
		paused = false
		hud.pause_menu.visible = false


func _run() -> void:
	settings = root.get_node("Settings")
	_had_settings = FileAccess.file_exists(SETTINGS_PATH)
	if _had_settings:
		_settings_backup = FileAccess.get_file_as_bytes(SETTINGS_PATH)
	root.get_node("Progress").xp = Progression.xp_for_level(15)
	check(settings.camera_mode == "fpp", "default camera is first person")
	change_scene_to_file("res://maps/combat_yard.tscn")
	await frames(10)
	main = current_scene
	player = main.player
	hud = main.hud
	for e in main.enemies.get_children():
		e.free()
	_build_platform()
	player.enemy_hit.connect(func(e: Node3D, dmg: int, _p: Vector3, head: bool, _k: bool) -> void:
		_hits.append({"enemy": e, "damage": dmg, "head": head})
		if player.tps_character():
			_flash_seen = player.muzzle_flash.visible and player.tps_character()._tracer.visible)
	await frames(5)

	_test_first_person_default()
	await _test_switch_on()
	await _test_camera()
	await _test_collision()
	await _test_aim_and_scope()
	await _test_gun_and_hands()
	await _test_barrels()
	await _test_effects()
	await _test_shooting()
	await _test_muzzle_blocked()
	await _test_aim_assist()
	# Settings > Animations: the classic legs, then the New ones (the body is
	# rebuilt when the setting changes).
	settings.animations = "classic"
	settings.changed.emit()
	await frames(3)
	check(not player.tps_character().new_anims, "Animations: Classic rebuilds the body with the classic tree")
	await _test_locomotion()
	settings.animations = "new"
	settings.changed.emit()
	await frames(3)
	check(player.tps_character().new_anims, "Animations: New (the default) rebuilds it with the Pro Rifle Pack")
	await _test_locomotion_new()
	await _test_actions()
	await _test_touch()
	await _test_tuning()
	await _test_back_to_fpp()
	_test_saved()
	await _test_death()
	_finish()


func _finish() -> void:
	settings.camera_mode = "fpp"
	if _had_settings:
		var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
		f.store_buffer(_settings_backup)
		f.close()
	else:
		DirAccess.remove_absolute(SETTINGS_PATH)
	print("\n%s: %d failure(s)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)


# A 40 x 40 m floor high above the map.
func _build_platform() -> void:
	var body := StaticBody3D.new()
	body.name = "TestPlatform"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
	mi.mesh = mesh
	body.add_child(mi)
	main.add_child(body)
	body.global_position = PLATFORM - Vector3(0, 0.5, 0)
	_put_player(Vector3.ZERO)


func _wall(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	body.add_child(mi)
	main.add_child(body)
	body.global_position = at
	return body


func _put_player(local: Vector3) -> void:
	player.global_position = PLATFORM + local
	player.velocity = Vector3.ZERO
	player.rotation.y = 0.0
	player.head.rotation.x = 0.0
	player.touch_move = Vector2.ZERO


func _shot(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(shots_dir.path_join("tps_%s.png" % name))


func _test_first_person_default() -> void:
	check(not player.third_person and player.tps_character() == null and player.view_model.visible,
			"first person: no body, the first-person gun shows")


func _test_switch_on() -> void:
	settings.set_value("camera_mode", "tpp")
	await frames(3)
	var body: Node3D = player.tps_character()
	check(player.third_person and body != null and body.visible and not player.view_model.visible,
			"Settings camera TPP: the body shows, the first-person gun is hidden")
	check(body != null and body.model.find_children("*", "MeshInstance3D", true, false).size() > 0
			and body.skel.find_bone("RightHand") >= 0, "body = the Mixamo soldier")
	var tinted := false
	for mi: MeshInstance3D in body.model.find_children("*", "MeshInstance3D", true, false):
		var m := mi.get_surface_override_material(0) as BaseMaterial3D
		if m and not m.albedo_color.is_equal_approx(Color.WHITE):
			tinted = true
	check(tinted and body.skel.find_child("Gear_Head", true, false) != null
			and body.skel.find_child("Gear_Spine2", true, false) != null,
			"the player's own look: tint, helmet, backpack (enemy soldiers are untinted)")
	var pack: Node3D = body.skel.find_child("Backpack", true, false)
	var pack_mesh: MeshInstance3D = null if pack == null else pack.find_children("*", "MeshInstance3D", true, false).front()
	var pack_ok := false
	if pack_mesh != null:
		var mat := pack_mesh.mesh.surface_get_material(0) as BaseMaterial3D
		var box: AABB = pack_mesh.global_transform * pack_mesh.get_aabb()
		var chest: Vector3 = body.skel.global_transform * body.skel.get_bone_global_pose(body.skel.find_bone("Spine2")).origin
		var behind: float = (box.get_center() - chest).dot(player.global_basis.z)
		pack_ok = mat != null and mat.albedo_texture != null and box.size.y > 0.35 and box.size.y < 0.55 and behind > 0.08
		check(pack_ok and pack.get_parent() is BoneAttachment3D and (pack.get_parent() as BoneAttachment3D).bone_name == "Spine2",
				"backpack: the textured model (%.2f m tall, %.2f m behind the chest) on the chest bone" % [box.size.y, behind])
	else:
		check(false, "backpack: the textured model on the chest bone")
	check(player.muzzle_flash.get_parent() == body.muzzle(), "muzzle flash moved onto the body's gun")


func _test_camera() -> void:
	_put_player(Vector3.ZERO)
	await seconds(0.6)
	var cam: Camera3D = player.camera
	var rel: Vector3 = cam.global_position - player.head.global_position
	var fwd: Vector3 = -player.global_basis.z
	var right: Vector3 = player.global_basis.x
	check(absf(rel.dot(fwd) + 1.6) < 0.2 and absf(rel.dot(right) - 0.45) < 0.15 and absf(rel.y - 0.35) < 0.12
			and absf(cam.fov - 70.0) < 0.5,
			"default camera: %.2f back, %.2f right, %.2f up, fov %.0f" % [-rel.dot(fwd), rel.dot(right), rel.y, cam.fov])
	# Close PUBG-style framing (feet below the screen), left of the crosshair.
	var size: Vector2 = cam.get_viewport().get_visible_rect().size
	var body: Node3D = player.tps_character()
	var feet: Vector2 = cam.unproject_position((body.posed.LeftToeBase + body.posed.RightToeBase) * 0.5)
	var top: Vector2 = cam.unproject_position(player.head.global_position + Vector3.UP * 0.15)
	var tall := (feet.y - top.y) / size.y
	check(tall > 0.5 and tall < 0.75 and (feet.x + top.x) * 0.5 < size.x * 0.48
			and (feet.x + top.x) * 0.5 > size.x * 0.25,
			"framing: %.0f%% of the screen tall (feet %.0f%% down), %.0f%% across"
			% [tall * 100.0, feet.y / size.y * 100.0, (feet.x + top.x) * 50.0 / size.x])
	await _shot("1_idle")
	player.swap_shoulder()
	await seconds(0.8)
	rel = cam.global_position - player.head.global_position
	check(rel.dot(right) < -0.3, "shoulder swap: over the left shoulder (%.2f)" % rel.dot(right))
	await _shot("2_left_shoulder")
	player.swap_shoulder()
	await seconds(0.8)
	rel = cam.global_position - player.head.global_position
	# Smooth follow: right after a jump in position the camera lags, then catches up.
	player.global_position += Vector3(0.0, 0.0, -0.5)
	await frames(1)
	var lag: float = (cam.global_position - player.head.global_position - rel).length()
	await seconds(0.5)
	var settled: float = (cam.global_position - player.head.global_position - rel).length()
	check(lag > 0.05 and settled < 0.03, "smooth follow (lag %.2f m, then %.3f m)" % [lag, settled])


func _test_collision() -> void:
	_put_player(Vector3.ZERO)
	var wall := _wall(PLATFORM + Vector3(0, 1.5, 1.2), Vector3(6, 3, 0.3))
	await seconds(0.3)
	var cam: Camera3D = player.camera
	var d: float = cam.global_position.distance_to(player.head.global_position)
	var inside := cam.global_position.z > wall.global_position.z - 0.15 - Cfg.CAM_RADIUS * 0.5
	check(d < 1.2 and not inside, "camera never goes into the wall behind (%.2f m from the head)" % d)
	wall.free()
	await seconds(1.0)
	d = cam.global_position.distance_to(player.head.global_position)
	check(d > 1.5, "and eases back out once it's gone (%.2f m)" % d)
	# An enemy right behind doesn't push the camera in.
	var e := _enemy(Vector3(0.4, 0, 1.6))
	await seconds(0.5)
	d = cam.global_position.distance_to(player.head.global_position)
	check(d > 1.5, "an enemy behind doesn't push the camera (%.2f m)" % d)
	e.free()


func _test_aim_and_scope() -> void:
	_put_player(Vector3.ZERO)
	player.switch_to(_index_of("AK Rifle"))
	await seconds(0.6)
	var cam: Camera3D = player.camera
	player._aim_wanted = true
	await seconds(0.5)
	var body: Node3D = player.tps_character()
	var d: float = cam.global_position.distance_to(body.posed.Eye)
	var w: Dictionary = player.current_weapon()
	var want: float = w.ads_fov
	check(player.is_aiming() and d < 0.03 and absf(cam.fov - want) < 0.5 and body.is_body_visible() and not player.view_model.visible,
			"AIM: sight view at the body's eyes (%.3f m), fov %.0f, the body's own gun and arms (no first-person model)" % [d, cam.fov])
	check(not body._head_gear[0].visible and not body._head_gear[1].visible and body._sight_arms.size() > 0 and body._sight_arms[0].visible
			and body.skel.get_bone_pose_scale(body.skel.find_bone("Head")).x > 0.5,
			"sight view: helmet and backpack hidden, high-detail arms on (head collapsed only in the rig's pass)")
	check(not hud.crosshair.visible and hud.aim_dot.visible,
			"aiming in third person: the sights replace the crosshair (iron sights: the aim dot)")
	await _shot("3_aim")
	await _test_sight_view_all()
	player.switch_to(_index_of("AK Rifle"))
	await seconds(0.6)
	player._aim_wanted = false
	await seconds(0.4)
	check(body._head_gear[0].visible and not body._sight_arms[0].visible, "out of the sight view: helmet back, sight arms off")
	player.give_weapon(_index_of("Sniper"))
	player.switch_to(_index_of("Sniper"))
	await seconds(0.6)
	player._aim_wanted = true
	await seconds(0.4)
	d = cam.global_position.distance_to(body.posed.Eye)
	check(player.is_scoped() and d < 0.03 and not player.tps_character().is_body_visible() and absf(cam.fov - 18.0) < 0.5,
			"sniper: scope view from the body's eyes (%.3f m), fov %.0f" % [d, cam.fov])
	await _shot("4_scope")
	player._aim_wanted = false
	await seconds(0.4)
	check(player.tps_character().is_body_visible() and cam.global_position.distance_to(player.head.global_position) > 1.5,
			"out of the sight view: back over the shoulder")


# Every weapon's sight view: the body's gun sits where the first-person
# line-up puts it (so the sights are on the centre), hands on it; a picture
# each, then straight up / down (pitch limits) and the recoil settle.
func _test_sight_view_all() -> void:
	var body: Node3D = player.tps_character()
	var cam: Camera3D = player.camera
	player.own_all_weapons()
	var centre: Vector2 = player.get_viewport().get_visible_rect().size * 0.5
	for i in Weapons.LIST.size():
		var w: Dictionary = Weapons.LIST[i]
		player._aim_wanted = false
		player.switch_to(i)
		await seconds(0.6)
		player.head.rotation.x = 0.0
		player._aim_wanted = true
		await seconds(0.45)
		if player.is_scoped():
			check(cam.global_position.distance_to(body.posed.Eye) < 0.03, "%s: scope from the eyes" % w.name)
			await _shot("sight_%s" % w.view_model)
			continue
		var gun: Node3D = body.rig.gun
		var pull: float = body.sight_pull(w)
		var want: Transform3D = cam.global_transform * Transform3D(Basis(), Vector3(0, 0, pull)) * player.sight_transform()
		var off := gun.global_position.distance_to(want.origin)
		var turn := rad_to_deg(gun.global_basis.x.normalized().angle_to(want.basis.x.normalized()))
		# The sight point lands where the first-person gun's does (that one is
		# lined up by test_weapons); handguns (pulled closer / own view FOV): at the centre.
		var sp: Vector2 = cam.unproject_position(body.view().global_transform * player.sight_points[i])
		var ref := centre
		var tol := 12.0  # handguns: the iron-sight drop at their own grip distance
		if pull == 0.0 and not w.has("view_fov"):
			ref = cam.unproject_position(player._views[i].global_transform * player.sight_points[i])
			tol = 6.0
		var px := sp.distance_to(ref)
		var hand: float = body.posed.RightHand.distance_to(body.view().right_target.global_position)
		var left: float = body.posed.LeftHand.distance_to(body.view().left_target.global_position)
		check(off < 0.003 and turn < 0.5 and px < tol and cam.global_position.distance_to(body.posed.Eye) < 0.03
				and hand < 0.12 and left < 0.12,
				"%s: body's gun on the sight line (%.1f mm, %.2f deg; sight %.1f px off), camera at the eyes, hands on the gun (%.2f / %.2f m)"
				% [w.name, off * 1000.0, turn, px, hand, left])
		await _shot("sight_%s" % w.view_model)

	# Straight up / down: clamped (70 / 75 deg), never past.
	player.switch_to(_index_of("AK Rifle"))
	await seconds(0.6)
	player._aim_wanted = false
	await seconds(0.3)
	player.look(Vector2(0.0, -20000.0))
	await seconds(0.3)
	var up := rad_to_deg(player.head.rotation.x)
	var cam_up: Vector3 = cam.global_basis.y
	check(absf(up - Cfg.PITCH_UP) < 0.5 and cam_up.y > 0.2, "TPP looking up stops at %.1f deg, camera upright (up.y %.2f)" % [up, cam_up.y])
	await _shot("look_up")
	player.look(Vector2(0.0, 40000.0))
	await seconds(0.3)
	var down := rad_to_deg(player.head.rotation.x)
	check(absf(down + Cfg.PITCH_DOWN) < 0.5 and cam.global_basis.y.y > 0.2, "TPP looking down stops at %.1f deg" % down)
	await _shot("look_down")
	player._aim_wanted = true
	await seconds(0.4)
	player.look(Vector2(0.0, -20000.0))
	await seconds(0.1)
	check(rad_to_deg(player.head.rotation.x) < Cfg.PITCH_UP + 0.5, "sight view: same limit up")
	await _shot("sight_look_up")
	player.look(Vector2(0.0, 40000.0))
	await seconds(0.1)
	await _shot("sight_look_down")

	# Recoil settle: fires a burst, then the player looks up: no pull down.
	player.head.rotation.x = 0.0
	await seconds(0.2)
	player._climb = 0.0
	for k in 6:
		player._fire_cooldown = 0.0
		player.shoot()
		await frames(3)
	check(player._climb > 0.0, "a burst climbs (%.2f deg owed)" % rad_to_deg(player._climb))
	player.look(Vector2(0.0, -30.0))
	var held: float = player.head.rotation.x
	await seconds(1.0)
	check(player._climb == 0.0 and absf(player.head.rotation.x - held) < 0.001,
			"looking up after the burst cancels the settle (the view stays put)")
	player._climb = 0.0
	for k in 6:
		player._fire_cooldown = 0.0
		player.shoot()
		await frames(3)
	var top: float = player.head.rotation.x
	var owed: float = player._climb
	player.look(Vector2(0.0, 10.0))  # pulls down part of it
	var pulled: float = top - player.head.rotation.x
	await seconds(1.5)
	var settled: float = top - pulled - player.head.rotation.x
	check(settled > 0.0 and settled < owed - pulled * 0.5 + 0.001,
			"pulling down pays off the climb: only the rest settles (%.2f of %.2f deg)" % [rad_to_deg(settled), rad_to_deg(owed)])
	player.head.rotation.x = 0.0


func _test_gun_and_hands() -> void:
	_put_player(Vector3.ZERO)
	var body: Node3D = player.tps_character()
	for wname: String in ["AK Rifle", "Pistol", "Shotgun"]:
		player.give_weapon(_index_of(wname))
		player.switch_to(_index_of(wname))
		await seconds(0.7)

		var view: Node3D = body.view()
		var rh: Vector3 = body.posed.RightHand
		var lh: Vector3 = body.posed.LeftHand
		var grip: Vector3 = view.global_position
		var support: Vector3 = view.left_target.global_position
		check(view.stats.name == wname and view.is_visible_in_tree(), "%s: the body holds the current gun" % wname)
		check(rh.distance_to(grip) < 0.12 and lh.distance_to(support) < 0.12,
				"%s: right hand on the grip (%.2f m), left hand on the gun (%.2f m)" % [wname, rh.distance_to(grip), lh.distance_to(support)])
		var to: Vector3 = body.aim_point - view.global_position
		var barrel: Vector3 = view.global_basis.x.normalized()
		check(rad_to_deg(barrel.angle_to(to.normalized())) < 4.0,
				"%s: barrel points at the crosshair's aim point (%.1f deg)" % [wname, rad_to_deg(barrel.angle_to(to.normalized()))])
		if wname == "Pistol":
			check(body._upper == "pistol", "pistol: the pistol clips")
			await _shot("5_pistol")
	# Looking up / down bends the spine and the gun follows.
	player.switch_to(_index_of("AK Rifle"))
	await seconds(0.6)
	player.head.rotation.x = deg_to_rad(35)
	await seconds(0.3)
	var v: Node3D = body.view()
	check(v.global_basis.x.normalized().y > 0.45, "looking up: the gun points up (%.2f)" % v.global_basis.x.normalized().y)
	player.head.rotation.x = 0.0
	await frames(5)


# Every weapon, standing / moving / crouched: the barrel's line through the
# muzzle goes to the crosshair's hit point.
func _test_barrels() -> void:
	var body: Node3D = player.tps_character()
	for w: Dictionary in Weapons.LIST:
		player.give_weapon(_index_of(w.name))
		player.switch_to(_index_of(w.name))
		var errors: PackedStringArray = []
		var worst := 0.0
		for state: String in ["standing", "moving", "crouched"]:
			_put_player(Vector3.ZERO)
			player.head.rotation.x = deg_to_rad(-4.0)
			if state == "moving":
				player.touch_move = Vector2(0.7, -0.7)
			elif state == "crouched":
				Input.action_press("crouch")
			await seconds(0.8)
			var m: Node3D = body.muzzle()
			var off := rad_to_deg(m.global_basis.x.normalized().angle_to((body.aim_point - m.global_position).normalized()))
			worst = maxf(worst, off)
			errors.append("%s %.2f" % [state, off])
			player.touch_move = Vector2.ZERO
			Input.action_release("crouch")
		check(worst < 1.0, "%s: barrel on the crosshair's point (deg: %s)" % [w.name, ", ".join(errors)])
	_put_player(Vector3.ZERO)
	await seconds(0.5)


func _test_effects() -> void:
	var body: Node3D = player.tps_character()
	for pair: Array in [["AK Rifle", 3], ["LMG", 4]]:
		player.switch_to(_index_of("Pistol"))
		await seconds(0.5)
		player.give_weapon(_index_of(pair[0]))
		player.switch_to(_index_of(pair[0]))
		await seconds(0.7)
		var drawn: Array[int] = []
		for i in 9:
			body._tracer.visible = false
			body.tracer(body.muzzle().global_position - player.global_basis.z * 30.0)
			if body._tracer.visible:
				drawn.append(i)
		var want: Array[int] = []
		want.assign(range(0, 9, pair[1]))
		check(drawn == want, "%s: a tracer every %d shots %s" % [pair[0], pair[1], drawn])
	var light: OmniLight3D = player.muzzle_flash.get_node("FlashLight")
	check(light.light_energy < 1.0 and light.omni_range < 2.0, "third person: weak, small muzzle flash light")


func _test_shooting() -> void:
	_put_player(Vector3.ZERO)
	player.switch_to(_index_of("Pistol"))
	player.set_infinite_ammo(true)
	await seconds(0.6)
	var e := _enemy(Vector3(0, 0, -8))
	await frames(3)
	var head: Dictionary = e.head_sphere()
	player._turn_towards(head.center, 1.0)
	for i in 4:
		player._turn_towards(head.center, 1.0)
		await frames(1)
	_hits.clear()
	await _tap()
	check(_hits.size() == 1 and _hits[0].enemy == e and _hits[0].head,
			"crosshair on the head: a headshot (hit markers / damage numbers get it)")
	check(_flash_seen,
			"muzzle flash and tracer from the gun")
	var m: Vector3 = player.tps_character().muzzle().global_position
	check(player.muzzle_flash.global_position.distance_to(m) < 0.01, "the flash is at the gun's muzzle")
	await seconds(0.3)
	# Body shot.
	player._turn_towards(e.global_position + Vector3.UP * 1.0, 1.0)
	for i in 4:
		player._turn_towards(e.global_position + Vector3.UP * 1.0, 1.0)
		await frames(1)
	_hits.clear()
	await _tap()
	check(_hits.size() == 1 and not _hits[0].head, "crosshair on the body: a body hit")
	e.free()
	await frames(2)


# Something in front of the gun but not on the crosshair's line: the bullet
# hits it.
func _test_muzzle_blocked() -> void:
	_put_player(Vector3.ZERO)
	player.switch_to(_index_of("AK Rifle"))
	await seconds(0.6)
	var body: Node3D = player.tps_character()
	var m: Vector3 = body.muzzle().global_position
	var fwd: Vector3 = -player.global_basis.z
	var post := _wall(m + fwd * 0.45, Vector3(0.12, 0.12, 0.12))
	await frames(2)
	var origin: Vector3 = player.shot_origin()
	var cam_ray := PhysicsRayQueryParameters3D.create(origin, origin - player.camera.global_basis.z * 50.0, 1, [player.get_rid()])
	var cam_hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(cam_ray)
	var hit: Dictionary = player._fire_ray(-player.camera.global_basis.z, 50.0)
	check(cam_hit.is_empty() or cam_hit.collider != post, "the box isn't on the crosshair line")
	check(not hit.is_empty() and hit.collider == post, "but it blocks the gun: the bullet hits it")
	post.free()
	await frames(2)
	hit = player._fire_ray(-player.camera.global_basis.z, 50.0)
	check(hit.is_empty() or hit.collider != post, "clear line: the bullet goes where the crosshair is")


func _test_aim_assist() -> void:
	_put_player(Vector3.ZERO)
	var e := _enemy(Vector3(1.0, 0, -10))
	await frames(3)
	settings.aim_assist = true
	player.touch_active = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	player._aim_wanted = true
	await seconds(0.4)
	check(player.assist_target() == e, "aim assist pulls towards the enemy in third person")
	player._aim_wanted = false
	player.touch_active = false
	e.free()
	await seconds(0.3)


func _test_locomotion() -> void:
	_put_player(Vector3.ZERO)
	var body: Node3D = player.tps_character()
	await seconds(0.5)
	check(body._legs == "idle" and absf(body._leg_offset) < 0.1, "standing: idle")
	player.touch_move = Vector2(0, -1)
	await seconds(1.0)
	check(body._legs == "fwd" and body._run_mix > 0.9 and absf(body._leg_offset) < 0.1,
			"walking forward at 5 m/s: the run clip, legs straight (run %.2f)" % body._run_mix)
	var slide := await _foot_slide(body)
	check(slide < 0.5, "no foot sliding: the planted foot moves %.2f m/s while the body runs %.1f m/s" % [slide, Vector2(player.velocity.x, player.velocity.z).length()])
	var lean: float = await _lean(body)
	check(lean < deg_to_rad(25.0), "running: no hunch, the back stays upright (%.0f deg)" % rad_to_deg(lean))
	check(absf(body.rig.twist) <= Cfg.CHEST_TWIST + 0.01, "running: chest within %.0f deg of the legs (%.0f)" % [rad_to_deg(Cfg.CHEST_TWIST), rad_to_deg(body.rig.twist)])
	await _shot("6_run")
	# Diagonals: one clip, the legs turned the way they go (no crossed legs).
	for d: Array in [[Vector2(0.7, -0.7), -45.0, "forward-right"], [Vector2(-0.7, -0.7), 45.0, "forward-left"]]:
		_put_player(Vector3.ZERO)
		player.touch_move = d[0]
		await seconds(0.8)
		check(body._legs == "fwd" and absf(rad_to_deg(body._leg_offset) - d[1]) < 8.0 and absf(body.rig.twist) <= Cfg.CHEST_TWIST + 0.01,
				"diagonal %s: run clip, legs turned %.0f deg, chest twist %.0f" % [d[2], rad_to_deg(body._leg_offset), rad_to_deg(body.rig.twist)])
		slide = await _foot_slide(body)
		check(slide < 0.5, "diagonal %s: the planted foot moves %.2f m/s" % [d[2], slide])
	_put_player(Vector3.ZERO)
	player.touch_move = Vector2(1, 0)
	await seconds(0.8)
	check(body._legs == "fwd" and absf(rad_to_deg(body._leg_offset) + 90.0) < 8.0 and absf(body.rig.twist) <= Cfg.CHEST_TWIST + 0.01,
			"strafing right: legs along the strafe (%.0f deg), chest twist %.0f" % [rad_to_deg(body._leg_offset), rad_to_deg(body.rig.twist)])
	slide = await _foot_slide(body)
	check(slide < 0.5, "strafing: the planted foot moves %.2f m/s" % slide)
	_put_player(Vector3.ZERO)
	player.touch_move = Vector2(-1, 0)
	await seconds(0.8)
	check(body._legs == "back" and absf(body.rig.twist) <= Cfg.CHEST_TWIST + 0.01,
			"strafing left: steps back towards the left (legs %.0f deg), chest twist %.0f" % [rad_to_deg(body._leg_offset), rad_to_deg(body.rig.twist)])
	_put_player(Vector3.ZERO)
	player.touch_move = Vector2(0, 1)
	await seconds(0.8)
	check(body._legs == "back" and absf(body._leg_offset) < 0.15, "walking back: walk back clip (legs %.0f deg)" % rad_to_deg(body._leg_offset))
	slide = await _foot_slide(body)
	check(slide < 0.5, "walking back: the planted foot moves %.2f m/s" % slide)
	# Sprint: the whole run clip, the rifle carried low (not aimed).
	_put_player(Vector3(0, 0, 12))
	player.touch_move = Vector2(0, -1)
	Input.action_press("sprint")
	await seconds(1.0)
	var gx: Vector3 = body.rig.gun.global_basis.x.normalized()
	check(body.rig.upper < 0.05 and gx.dot(Vector3.UP) < -0.2 and gx.dot(-player.global_basis.z) < 0.95,
			"sprinting: run clip, the rifle lowered across the body (barrel %.2f down)" % -gx.dot(Vector3.UP))
	slide = await _foot_slide(body)
	check(slide < 0.6, "sprinting: the planted foot moves %.2f m/s at %.1f m/s" % [slide, Vector2(player.velocity.x, player.velocity.z).length()])
	await _shot("6b_sprint")
	Input.action_release("sprint")
	player.touch_move = Vector2.ZERO
	player.touch_move = Vector2.ZERO
	_put_player(Vector3.ZERO)
	Input.action_press("crouch")
	await seconds(0.6)
	check(body._legs == "crouch" and player.is_crouching() and player.head.position.y < 1.4, "crouch (C): crouch pose, eyes lower")
	player.touch_move = Vector2(0, -1)
	await seconds(0.6)
	var sp := Vector2(player.velocity.x, player.velocity.z).length()
	check(body._crouch_blend > 0.7 and sp <= player.CROUCH_SPEED + 0.01, "crouched walking (%.1f m/s)" % sp)
	await _shot("7_crouch_walk")
	player.touch_move = Vector2(1, 0)
	await seconds(0.8)
	check(absf(body._leg_offset + PI / 2.0) < 0.3, "crouch strafe: legs turn the way they walk (%.0f deg)" % rad_to_deg(body._leg_offset))
	player.touch_move = Vector2.ZERO
	Input.action_release("crouch")
	await seconds(0.6)
	# Turning on the spot: the legs stay while the aim is within 60 deg
	# (the chest turns), past that they step round.
	player.rotate_y(deg_to_rad(45))
	await seconds(0.5)
	var held: float = body._leg_offset
	check(absf(rad_to_deg(held) + 45.0) < 5.0 and absf(rad_to_deg(body.rig.twist)) > 30.0,
			"turning 45 deg on the spot: the legs stay (%.0f deg), the chest turns (%.0f)" % [rad_to_deg(held), rad_to_deg(body.rig.twist)])
	player.rotate_y(deg_to_rad(35))
	await frames(2)
	var offset: float = body._leg_offset
	await seconds(1.2)
	check(absf(offset) > deg_to_rad(60) and absf(body._leg_offset) < 0.1,
			"past 60 deg: the legs step round (%.0f deg -> %.0f)" % [rad_to_deg(offset), rad_to_deg(body._leg_offset)])
	player.request_jump()
	await seconds(0.3)
	check(body._legs == "air", "jump: the jump clip")
	await seconds(1.2)
	check(body._legs == "idle", "landed: back to locomotion")


# Settings > Animations: New (anim/pro_locomotion.gd): 8 directions per gait,
# the legs facing the body, the planted foot still at every speed.
func _test_locomotion_new() -> void:
	_put_player(Vector3.ZERO)
	var body: Node3D = player.tps_character()
	await seconds(2.0)  # (placing the player turned it: the legs turn round first)
	check(body.new_legs == "move" and body.tree.get("parameters/move/blend_amount") < 0.05,
			"New: standing = idle (%s, move %.2f)" % [body.new_legs, body.tree.get("parameters/move/blend_amount")])
	player.touch_move = Vector2(0, -1)
	await seconds(0.25)
	check(body.rig.accel_lean.y > 0.01, "New: setting off leans forward a little (%.1f deg)" % rad_to_deg(body.rig.accel_lean.y))
	await seconds(0.75)
	var lv: Vector3 = body._loco.drive(Vector2(player.velocity.x, player.velocity.z).length(), 0.0)
	check(lv.x > 1.95 and lv.x < 2.05 and body.tree.get("parameters/move/blend_amount") > 0.95,
			"New: 5 m/s forward = the run gait (level %.2f)" % lv.x)
	var slide := await _foot_slide(body)
	check(slide < 0.5, "New: running forward, the planted foot moves %.2f m/s" % slide)
	await _shot("m1_run_forward")
	var dirs := [[Vector2(0.7, -0.7), "forward-right"], [Vector2(-0.7, -0.7), "forward-left"],
			[Vector2(1, 0), "right"], [Vector2(-1, 0), "left"], [Vector2(0.7, 0.7), "back-right"],
			[Vector2(-0.7, 0.7), "back-left"], [Vector2(0, 1), "back"]]
	for d: Array in dirs:
		_put_player(Vector3.ZERO)
		player.touch_move = d[0]
		await seconds(0.8)
		check(body.new_legs == "move" and absf(body._leg_offset) < 0.1 and absf(body.rig.twist) <= Cfg.CHEST_TWIST + 0.01,
				"New: %s: legs face the body (%.0f deg), the %s clips (angle %.0f)" % [d[1], rad_to_deg(body._leg_offset), d[1], body._move_angle])
		slide = await _foot_slide(body)
		check(slide < 0.5, "New: %s: the planted foot moves %.2f m/s" % [d[1], slide])
		await _shot("m2_" + String(d[1]).replace("-", "_"))
	# Sprint: the sprint gait (any direction), the rifle carried low.
	_put_player(Vector3(0, 0, 12))
	player.touch_move = Vector2(0, -1)
	Input.action_press("sprint")
	await seconds(1.0)
	var sp := Vector2(player.velocity.x, player.velocity.z).length()
	check(body._loco.drive(sp, 0.0).x > 2.9, "New: sprinting at %.1f m/s = the sprint gait" % sp)
	slide = await _foot_slide(body)
	check(slide < 0.6, "New: sprinting, the planted foot moves %.2f m/s" % slide)
	await _shot("m3_sprint")
	var base_fov: float = settings.tps_camera_value("fov")
	check(player.sprint_fov() > MCfg.SPRINT_FOV * 0.8 and absf(player.camera.fov - base_fov - player.sprint_fov()) < 0.1,
			"New: sprinting widens the view by %.1f deg" % player.sprint_fov())
	Input.action_release("sprint")
	player.touch_move = Vector2.ZERO
	_put_player(Vector3.ZERO)
	await seconds(0.12)
	check(player.sprint_fov() > 0.5, "New: and eases back (%.1f deg after 0.1 s)" % player.sprint_fov())
	await seconds(0.8)
	check(player.sprint_fov() < 0.05 and absf(player.camera.fov - base_fov) < 0.1, "New: back to the normal view")
	# Crouched: idle, then the crouch walk in 8 directions.
	Input.action_press("crouch")
	await seconds(0.6)
	check(body.new_legs == "crouch", "New: crouch idle")
	for d: Array in [[Vector2(0, -1), "forward"], [Vector2(0.7, 0.7), "back-right"], [Vector2(-1, 0), "left"]]:
		player.touch_move = d[0]
		await seconds(0.7)
		slide = await _foot_slide(body)
		check(body.new_legs == "crouch" and slide < 0.45, "New: crouch walk %s, the planted foot moves %.2f m/s" % [d[1], slide])
	await _shot("m4_crouch_walk")
	player.touch_move = Vector2.ZERO
	Input.action_release("crouch")
	await seconds(0.6)
	# Turning on the spot: the legs stay within 60 deg, then turn 90 steps
	# them round; 180 = a faster double turn; crouched = the crouching turn.
	_put_player(Vector3.ZERO)
	await seconds(0.5)
	player.rotate_y(deg_to_rad(45))
	await seconds(0.4)
	check(body.turning().is_empty() and absf(rad_to_deg(body._leg_offset) + 45.0) < 5.0,
			"New: aim 45 deg off: the legs stay (%.0f deg)" % rad_to_deg(body._leg_offset))
	player.rotate_y(deg_to_rad(35))
	await frames(3)
	var t: Array = body.turning()
	check(t.size() == 2 and t[0] == "turn_l" and t[1] == 1 and body.new_legs == "turn",
			"New: past 60 deg: the turn 90 left clip (%s)" % [t])
	await frames(12)
	await _shot("m5_turn_left")
	await seconds(1.0)
	check(body.turning().is_empty() and absf(body._leg_offset) < 0.05, "New: turned: the legs face the aim again")
	player.rotate_y(deg_to_rad(-170))
	await frames(3)
	t = body.turning()
	check(t.size() == 2 and t[0] == "turn_r" and t[1] == 2, "New: 170 deg the other way: a double turn right (%s)" % [t])
	var t0 := Time.get_ticks_msec()
	while not body.turning().is_empty() and Time.get_ticks_msec() - t0 < 3000:
		await frames(1)
	var took := (Time.get_ticks_msec() - t0) / 1000.0
	check(body.turning().is_empty() and absf(body._leg_offset) < 0.05 and took < 2.0 / MCfg.TURN_RATE,
			"New: the double turn takes %.2f s (two single turns: %.2f)" % [took, 2.0 / MCfg.TURN_RATE])
	Input.action_press("crouch")
	await seconds(0.5)
	player.rotate_y(deg_to_rad(80))
	await frames(3)
	check(body.new_legs == "crouch_turn" and body.turning()[0] == "crouch_turn_l", "New: crouched: the crouching turn")
	await frames(12)
	await _shot("m5b_crouch_turn")
	await seconds(1.2)
	Input.action_release("crouch")
	await seconds(0.5)
	# Jump: take-off, the in-air loop, the landing and a camera dip.
	_put_player(Vector3.ZERO)
	await seconds(0.4)
	player.request_jump()
	await seconds(0.12)
	check(body.new_legs == "jump", "New: jump: the take-off clip")
	await _shot("m6_jump_takeoff")
	await seconds(0.35)
	check(body.new_legs == "air", "New: in the air: the jump loop")
	await _shot("m6b_jump_air")
	t0 = Time.get_ticks_msec()
	while not player.is_on_floor() and Time.get_ticks_msec() - t0 < 2000:
		await frames(1)
	await frames(2)
	check(body.new_legs == "land", "New: touching down: the landing clip")
	var dip := 0.0
	for i in 20:
		await frames(1)
		dip = maxf(dip, body.cam_dip)
	check(dip > 0.02 and dip <= MCfg.DIP_MAX + 0.02, "New: the camera dips on landing (%.2f m)" % dip)
	await _shot("m6c_jump_land")
	await seconds(0.8)
	check(body.new_legs == "move" and absf(body.cam_dip) < 0.01, "New: then back to locomotion, the camera back up")


# How far the back leans from upright (hips -> neck, as posed), rad.
func _lean(body: Node3D) -> float:
	await physics_frame
	await process_frame
	var back: Vector3 = body.posed.Neck - body.posed.Hips
	return back.angle_to(Vector3.UP)


# Ground speed of the planted foot (whichever is lower) over two seconds of
# running (a few full strides): its mean velocity while it's down. It
# should stay put while the body moves on at 5 m/s.
#
# Only intervals with the same foot planted at both ends count. Judging by the
# end alone also took in each touchdown (the foot still swinging at the start):
# at 30 FPS a contact is only 3-4 samples, so those read as up to 1 m/s of
# slide that isn't there.
#
# Sampled at one frame per physics tick (headless runs are otherwise
# uncapped): the body moves per physics tick but the pose per rendered frame,
# so at ~120 uncapped frames a second each sample caught the pose 0-2 frames
# past the tick. Not at the 30 FPS default cap: a 0.4 s run cycle is then
# exactly 12 frames, every cycle is sampled at the same 12 poses and one
# 2 s window read 0.23-0.62 m/s for a slide that averages 0.26.
func _foot_slide(body: Node3D) -> float:
	var cap := Engine.max_fps
	Engine.max_fps = Engine.physics_ticks_per_second
	await frames(2)
	var prev := {}
	var samples := []  # [lower foot, its height before, after, its ground velocity]
	# Physics ticks since the last sample: a frame can carry several (the
	# cap, or a slow frame when the machine is busy), and the feet move that
	# many ticks' worth: the speed is per tick, not per sample.
	var ticks := [0]
	var count := func() -> void: ticks[0] += 1
	physics_frame.connect(count)
	var elapsed := 0
	while elapsed < Engine.physics_ticks_per_second * 2:
		ticks[0] = 0
		await physics_frame
		await process_frame
		elapsed += ticks[0]
		var now := {"LeftFoot": body.posed.LeftToeBase, "RightFoot": body.posed.RightToeBase}
		# A frame that hit the step limit lost time (the animation ran on, the
		# body didn't): no ground speed to read from it.
		if not prev.is_empty() and ticks[0] < Engine.max_physics_steps_per_frame:
			var low: String = "LeftFoot" if now.LeftFoot.y < now.RightFoot.y else "RightFoot"
			var d: Vector3 = now[low] - prev[low]
			samples.append([prev[low].y, now[low].y, Vector2(d.x, d.z) * Engine.physics_ticks_per_second / maxi(ticks[0], 1)])
		prev = now
	physics_frame.disconnect(count)
	Engine.max_fps = cap
	# Planted = within 3 cm of the lowest the feet get (not the running
	# clip's flight phase, when neither foot is down).
	var floor_y := INF
	for s: Array in samples:
		floor_y = minf(floor_y, s[1])
	var total := Vector2.ZERO
	var n := 0
	for s: Array in samples:
		if s[0] < floor_y + 0.03 and s[1] < floor_y + 0.03:
			total += s[2]
			n += 1
	if n == 0:
		return INF  # never planted: nothing measured, so don't pass
	return (total / n).length()


func _test_actions() -> void:
	_put_player(Vector3.ZERO)
	player.switch_to(_index_of("AK Rifle"))
	player.set_infinite_ammo(true)
	await seconds(0.6)
	var body: Node3D = player.tps_character()
	player.touch_shoot = true
	await frames(2)
	player.touch_shoot = false
	await frames(2)
	check(player.recoil_amount() > 0.1 and body.rig.recoil > 0.1, "firing: recoil on the body")
	await seconds(0.5)
	player.start_reload()
	await seconds(0.5)
	check(body._reload_mix > 0.8 and body.rig.gun_aim < 0.3 and body.rig.ik.Left > 0.8,
			"reload: the reload clip, the gun in the right hand, the left hand on the magazine")
	await _shot("8_reload")
	await seconds(2.8)
	check(body._reload_mix < 0.2 and body.rig.gun_aim > 0.8, "reload done: aiming again")
	player.start_grenade()
	await seconds(0.3)
	check(body._grenade == "hold" and body._grenade_mix > 0.8 and body.rig.follow_hand == "Left",
			"grenade held: toss clip cocked, the rifle in the left hand")
	await _shot("9_grenade")
	player.throw_grenade()
	await seconds(0.2)
	check(body._grenade == "throw", "grenade thrown: the toss plays")
	await seconds(1.0)
	check(body._grenade == "" and body.rig.gun_aim > 0.7, "and back to the gun")
	var before: int = body._index
	player.switch_to(_index_of("Pistol"))
	await frames(4)
	check(body._lower > 0.2, "switching weapons lowers the gun")
	await seconds(0.6)
	check(body._index != before and body.view().stats.name == "Pistol", "and the body's gun changes with the weapon")


func _test_touch() -> void:
	var touch: Control = hud.touch_controls
	touch.size = Vector2(1280, 720)
	touch.visible = true
	check(touch._button_shown("shoulder"), "touch: SWAP button in third person")
	var side: float = player.shoulder_side()
	touch._touch_down(5, touch._button_center("shoulder"))
	touch._touch_up(5, touch._button_center("shoulder"))
	check(player.shoulder_side() == -side, "touch SWAP swaps the shoulder")
	player.swap_shoulder()
	var names: Array = touch.BUTTONS.keys()
	var overlap := false
	for i in names.size():
		for j in range(i + 1, names.size()):
			var d: float = touch._button_center(names[i]).distance_to(touch._button_center(names[j]))
			if d < touch.BUTTONS[names[i]].radius + touch.BUTTONS[names[j]].radius + 4.0:
				overlap = true
	check(not overlap, "touch buttons don't overlap (with SWAP)")
	await frames(1)


# Settings > Camera Tuning: live while paused, saved, resettable.
func _test_tuning() -> void:
	_put_player(Vector3.ZERO)
	await seconds(0.5)
	var cam: Camera3D = player.camera
	_let_pause = true
	hud.pause()
	hud._open_settings()
	var menu: Control = hud.settings_menu
	var debug_was: bool = settings.debug_unlock_all
	settings.debug_unlock_all = false
	menu._refresh()
	check(not menu.tuning_button.visible, "Camera Tuning is hidden from normal players")
	settings.debug_unlock_all = true
	menu._refresh()
	check(menu.tuning_button.visible, "with the debug option on, pause > Settings has Camera Tuning")
	menu.tuning_button.pressed.emit()
	var panel: Control = menu.camera_tuning
	panel.sliders.distance.value = 3.5
	panel.sliders.fov.value = 90.0
	await seconds(0.5)
	var back: float = (cam.global_position - player.head.global_position).dot(player.global_basis.z)
	check(paused and absf(back - 3.5) < 0.2 and absf(cam.fov - 90.0) < 0.5 and panel.numbers.text.contains("distance 3.50"),
			"sliders apply live while paused (%.2f m, fov %.0f)" % [back, cam.fov])
	await _shot("5_tuning")
	panel.close()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	check(is_equal_approx(cfg.get_value("tps_camera_debug", "distance", 0.0), 3.5), "tuning values saved")
	menu.tuning_button.pressed.emit()
	(panel.find_child("Reset", true, false) as Button).pressed.emit()
	await seconds(0.5)
	check(settings.tps_cam.is_empty() and absf(cam.fov - Cfg.CAM_FOV) < 0.5, "Reset to default")
	settings.debug_unlock_all = debug_was
	menu.close()
	hud.resume()
	_let_pause = false
	await frames(3)


func _test_back_to_fpp() -> void:
	settings.set_value("camera_mode", "fpp")
	await frames(3)
	check(not player.third_person and player.view_model.visible and not player._tps.visible
			and player.camera.position.length() < 0.1 and player.muzzle_flash.get_parent() == player.muzzle,
			"back to first person: first-person gun, camera at the eyes, body hidden")
	check(not hud.touch_controls._button_shown("shoulder"), "no SWAP button in first person")
	_hits.clear()
	_put_player(Vector3.ZERO)
	player.switch_to(_index_of("AK Rifle"))
	await seconds(0.6)
	var e := _enemy(Vector3(0, 0, -6))
	await frames(2)
	player._turn_towards(e.global_position + Vector3.UP * 1.0, 1.0)
	await frames(2)
	await _tap()
	check(_hits.size() == 1, "first person still shoots through the crosshair")
	e.free()
	settings.set_value("camera_mode", "tpp")
	await frames(3)


func _test_saved() -> void:
	settings.save_settings()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	check(cfg.get_value("controls", "camera", "") == "tpp", "camera mode saved in settings.cfg")


func _test_death() -> void:
	main.revives_left = 0
	player.take_damage(1000)
	await seconds(0.5)
	check(player.tps_character()._legs == "death", "dying: the death clip")


func _tap() -> void:
	while player._fire_cooldown > 0.0:
		await physics_frame
	player.touch_shoot = true
	await frames(2)
	player.touch_shoot = false
	await frames(1)


func _enemy(local: Vector3) -> Node3D:
	var e: Node3D = load("res://enemy.tscn").instantiate()
	e.kind = "soldier"
	e.hp_override = 500
	e.dummy = true
	main.enemies.add_child(e)
	e.global_position = PLATFORM + local
	e.set_physics_process(false)
	return e


func _index_of(wname: String) -> int:
	for i in Weapons.LIST.size():
		if Weapons.LIST[i].name == wname:
			return i
	return -1
