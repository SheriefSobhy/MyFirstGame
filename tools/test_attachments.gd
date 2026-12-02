extends SceneTree
## Weapon attachments (attachments_config.gd, attachment_visuals.gd):
##   godot --headless --path . --script res://tools/test_attachments.gd [-- --shots <dir>]
## What fits which gun; buying / equipping / saving (progress.gd); a match
## starts with the equipped ones (Zombies, Combat, Training) in first and
## third person; their effects (recoil, sway, aim time, magazine, reload,
## suppressor: flash, sound, soldiers' hearing); every reflex sight lines up
## with the screen centre on every gun (first and third person); scopes zoom
## and draw their reticle; Combat drops and crates unlock and auto-equip;
## the Training panel and the Armory tab; the in-match attachment panel (tap
## on the weapon panel or the pause menu) in Zombies, Combat, a mission and
## Training, first and third person. With --shots (and a window) it saves
## sight pictures.
## Prints PASS/FAIL per check and exits with code 1 if anything failed.

const Weapons := preload("res://weapon_stats.gd")
const Cfg := preload("res://attachments_config.gd")
const Progression := preload("res://progression_config.gd")
const SETTINGS_PATH := "user://test_sandbox/settings.cfg"
const PLATFORM := Vector3(0, 60, 0)
## Reflex sights: the reticle within this of the screen centre (degrees).
const ALIGN_FP := 0.25   # (the Pistol keeps its idle breathing)
const ALIGN_TPP := 0.8   # the body's gun keeps its breathing sway

var progress: Node
var settings: Node
var main: Node
var player: Node
var hud: Node
var failures := 0
var shots_dir := ""
var _settings_backup := PackedByteArray()
var _had_settings := false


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
	if main == null or not is_instance_valid(main) or not "spawn_timer" in main:
		return
	main.spawn_timer.stop()
	if "_spawn_queue" in main:
		main._spawn_queue.clear()
	if paused and player and not player.is_dead and hud and not hud.is_game_over:
		paused = false
		hud.pause_menu.visible = false


func _index(view_model: String) -> int:
	for i in Weapons.LIST.size():
		if Weapons.LIST[i].view_model == view_model:
			return i
	return -1


func _shot(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(shots_dir.path_join("att_%s.png" % name))


func _run() -> void:
	progress = root.get_node("Progress")
	settings = root.get_node("Settings")
	_had_settings = FileAccess.file_exists(SETTINGS_PATH)
	if _had_settings:
		_settings_backup = FileAccess.get_file_as_bytes(SETTINGS_PATH)
	progress.xp = Progression.xp_for_level(15)
	_test_config()
	_test_progress()
	await _test_match_start()
	await _test_combat()
	await _test_panel_matches()
	await _test_training()
	await _test_armory()
	await _test_debug_all()
	_finish()


func _finish() -> void:
	settings.camera_mode = "fpp"
	if _had_settings:
		var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
		f.store_buffer(_settings_backup)
		f.close()
	else:
		DirAccess.remove_absolute(SETTINGS_PATH)
	paused = false
	print("\n%s: %d failure(s)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)


# --- What fits ------------------------------------------------------------------------

func _test_config() -> void:
	print("--- What fits")
	for vm: String in ["rifle", "ak", "smg", "lmg"]:
		check(Cfg.slots_of(vm) == Cfg.SLOTS, "%s: all five slots" % vm)
		check(not Cfg.fits(vm, "x8") and Cfg.fits(vm, "x4") and Cfg.fits(vm, "stock"), "%s: up to 4x, takes a stock" % vm)
	var sniper: Array = Cfg.ALLOWED.sniper.duplicate()
	sniper.sort()
	check(sniper == ["ext_mag", "suppressor", "x4", "x8"], "sniper: 4x / 8x, suppressor, extended mag")
	for vm: String in ["pistol", "revolver"]:
		var a: Array = Cfg.ALLOWED[vm].duplicate()
		a.sort()
		check(a == ["ext_mag", "red_dot", "suppressor"], "%s: red dot, suppressor, extended mag" % vm)
	check(Cfg.ALLOWED.shotgun == ["red_dot"], "shotgun: red dot only")
	var x8_guns := Weapons.LIST.filter(func(w: Dictionary) -> bool: return Cfg.fits(w.view_model, "x8"))
	check(x8_guns.size() == 1 and x8_guns[0].view_model == "sniper", "8x: Sniper only")
	var stock_guns := Weapons.LIST.filter(func(w: Dictionary) -> bool: return Cfg.fits(w.view_model, "stock")) \
			.map(func(w: Dictionary) -> String: return w.view_model)
	stock_guns.sort()
	check(stock_guns == ["ak", "lmg", "rifle", "smg"], "Tactical Stock: rifles, SMG and LMG only (%s)" % [stock_guns])
	for id: String in Cfg.LIST:
		var a: Dictionary = Cfg.LIST[id]
		check(a.slot in Cfg.SLOTS and a.price > 0 and a.level >= 1 and a.has("name") and a.has("short"),
				"%s: slot, price, level, names" % id)
	check(absf(Cfg.zoom_fov(2.0) - 41.98) < 0.1 and absf(Cfg.zoom_fov(8.0) - 10.9) < 0.1, "zoom: 2x = 42 deg, 8x = 10.9 deg")
	check(Cfg.LIST.x4.level > 1 and Cfg.LIST.x8.level > Cfg.LIST.x4.level, "scopes are unlocked by level")


# --- Owning / equipping / saving ------------------------------------------------------

func _test_progress() -> void:
	print("--- Buying, equipping, saving")
	progress.reset_all()
	progress.coins = 1000
	progress.xp = 0
	check(not progress.can_buy_attachment("x8") and not progress.buy_attachment("x8"), "level 1 can't buy the 8x")
	check(progress.coins == 1000, "no coins taken")
	progress.xp = Progression.xp_for_level(15)
	check(progress.buy_attachment("red_dot", "AK Rifle"), "buy a Red Dot for the AK")
	check(progress.coins == 1000 - Cfg.LIST.red_dot.price and progress.owns_attachment("red_dot"), "coins spent, owned")
	check(progress.equipped_attachments("AK Rifle") == {"sight": "red_dot"}, "and it's on the AK")
	check(not progress.buy_attachment("red_dot"), "can't buy it twice")
	check(progress.equip_attachment("Pistol", "red_dot") and progress.equipped_attachments("Pistol").sight == "red_dot",
			"one Red Dot equips on every gun it fits")
	check(not progress.equip_attachment("Shotgun", "x4"), "can't equip what you don't own")
	progress.coins = 0
	check(not progress.buy_attachment("x4"), "not enough coins")
	check(progress.unlock_attachment("suppressor") and not progress.unlock_attachment("suppressor"), "a drop unlocks it once")
	check(not progress.equip_attachment("Shotgun", "suppressor"), "a suppressor doesn't fit the shotgun")
	progress.equip_attachment("AK Rifle", "suppressor")
	progress.unequip_attachment("Pistol", "sight")
	check(progress.equipped_attachments("Pistol").is_empty(), "take it off again")
	progress.save()
	progress.attachments_owned = []
	progress.attachments_equipped = {}
	progress.load_progress()
	check(progress.owns_attachment("red_dot") and progress.owns_attachment("suppressor")
			and progress.equipped_attachments("AK Rifle") == {"sight": "red_dot", "muzzle": "suppressor"},
			"owned and equipped attachments are saved")
	for id: String in Cfg.LIST:
		if not progress.owns_attachment(id):
			progress.attachments_owned.append(id)
	check(progress.pick_locked_attachment() == "", "nothing left to win when everything is owned")
	progress.attachments_owned.erase("holo")
	check(progress.pick_locked_attachment() == "holo", "drops only hold attachments not owned yet")
	progress.reset_all()
	check(progress.attachments_owned.is_empty() and progress.attachments_equipped.is_empty(), "reset clears them")
	progress.xp = Progression.xp_for_level(15)


func _own_all() -> void:
	for id: String in Cfg.LIST:
		if not progress.owns_attachment(id):
			progress.attachments_owned.append(id)


func _equip(wname: String, set: Dictionary) -> void:
	progress.attachments_equipped[wname] = set.duplicate()


# --- A match starts with them ---------------------------------------------------------

func _load(path: String) -> void:
	change_scene_to_file(path)
	for i in 12:
		await process_frame
		await physics_frame
	main = current_scene
	player = main.player
	hud = main.hud
	if "revives_left" in main:
		main.revives_left = 0
	player.invincible = true
	for e in main.enemies.get_children():
		e.free()


func _build_platform() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	body.add_child(shape)
	main.add_child(body)
	body.global_position = PLATFORM - Vector3(0, 0.5, 0)
	_put_player()


func _put_player() -> void:
	player.global_position = PLATFORM + Vector3(0, 0.1, 0)
	player.velocity = Vector3.ZERO
	player.rotation.y = 0.0
	player.head.rotation.x = 0.0


const KIT := {"sight": "red_dot", "muzzle": "suppressor", "grip": "vgrip", "mag": "ext_mag", "stock": "stock"}


func _test_match_start() -> void:
	print("--- A match starts with the equipped attachments")
	_own_all()
	_equip("AK Rifle", KIT)
	_equip("Sniper", {"sight": "x8"})
	await _load("res://main.tscn")   # Zombies, the Yard
	var ak := _index("ak")
	check(player.attachments_of(ak) == KIT, "Zombies: the AK has its kit")
	var view: Node3D = player._views[ak]
	var all := true
	for id: String in ["red_dot", "suppressor", "vgrip", "stock_pad", "stock_cheek"]:
		all = all and view.find_child("Att_" + id, true, false) != null
	check(all, "the first-person AK shows sight, suppressor, grip and stock")
	check(view.find_child("Att_reticle", true, false) != null, "the red dot has its reticle")
	check(player.mag_size(ak) == 42 and player.ammo() == 42, "Extended Mag: 30 -> 42 rounds (%d)" % player.mag_size(ak))
	check(view.parts.mag.mesh.get_aabb().size.y > 0.2, "the magazine looks longer")
	check(view.left_target.get_meta("curl") == view.HANDS.foregrip.curl, "the left hand holds the vertical grip")
	var sn := _index("sniper")
	check(not player._views[sn].parts.scope.visible and player._views[sn].find_child("Att_x8", true, false) != null,
			"Sniper: the 8x replaces its own scope")
	var tip_ext: float = player._views[ak].muzzle_point.x - player._views[ak].tip.x
	check(tip_ext > 0.1, "the muzzle moves to the suppressor's end (+%.2f m)" % tip_ext)
	# Third person: the body's gun carries the same.
	settings.set_value("camera_mode", "tpp")
	await frames(4)
	var body: Node3D = player.tps_character()
	var tview: Node3D = body.views()[ak] if body else null
	check(tview != null and tview.find_child("Att_suppressor", true, false) != null
			and tview.find_child("Att_red_dot", true, false) != null, "third person: the body's AK has them too")
	await _shot("tpp_ak_kit")
	settings.set_value("camera_mode", "fpp")
	await frames(3)
	await _shot("fpp_ak_kit")


# --- Combat: effects, sights, drops ------------------------------------------------------

func _test_combat() -> void:
	print("--- Effects (Combat, the Yard)")
	_own_all()
	_equip("AK Rifle", {})
	await _load("res://maps/combat_yard.tscn")
	_build_platform()
	player.own_all_weapons()
	await frames(5)
	await _test_effects()
	await _test_hearing()
	await _test_sights()
	await _test_drops()


func _fresh_shot() -> void:
	player._fire_cooldown = 0.0
	player._trigger_ready = true
	player._recoil = 0.0
	player._spread = 0.0
	player.head.rotation.x = 0.0
	player.shoot()


func _test_effects() -> void:
	var ak := _index("ak")
	var w: Dictionary = Weapons.LIST[ak]
	check(player.weapon_index == ak, "AK in hand")
	_fresh_shot()
	var climb0: float = player.head.rotation.x
	var recoil0: float = player._recoil
	check(player.muzzle_flash.visible and is_equal_approx(player.shoot_sound.volume_db, w.shot_volume_db),
			"no muzzle device: flash and full sound")
	player.set_attachment(ak, "muzzle", "compensator")
	await frames(10)
	_fresh_shot()
	check(absf(player.head.rotation.x - climb0 * 0.75) < 1e-4 and absf(player._recoil - recoil0 * 0.75) < 1e-4,
			"Compensator: 25%% less climb and kick (%.4f -> %.4f rad)" % [climb0, player.head.rotation.x])
	check(is_equal_approx(player.att_mult(ak, "drift"), 0.8), "Compensator: less sideways drift")
	player.set_attachment(ak, "muzzle", "suppressor")
	player.set_attachment(ak, "grip", "vgrip")
	await frames(10)
	_fresh_shot()
	check(not player.muzzle_flash.visible, "Suppressor: no muzzle flash")
	check(absf(player.shoot_sound.volume_db - (w.shot_volume_db + Cfg.LIST.suppressor.volume_db)) < 0.01,
			"Suppressor: quieter shot (%.1f dB)" % player.shoot_sound.volume_db)
	check(absf(player.head.rotation.x - climb0 * 0.8) < 1e-4, "Vertical Grip: 20% less climb")
	player.set_attachment(ak, "grip", "agrip")
	check(is_equal_approx(player.att_mult(ak, "ads_time"), 0.7) and is_equal_approx(player.att_mult(ak, "drift"), 0.7),
			"Angled Grip: faster aim, less sideways recoil")
	player.set_attachment(ak, "stock", "stock")
	check(is_equal_approx(player.att_mult(ak, "sway"), Cfg.LIST.stock.sway), "Tactical Stock: less sway")
	player.set_attachment(ak, "mag", "ext_mag")
	check(player.mag_size(ak) == 42, "Extended Mag: 42 rounds")
	player.set_attachment(ak, "mag", "quick_mag")
	check(player.mag_size(ak) == 30 and absf(player.reload_time(ak) - w.reload_time * 0.75) < 0.01,
			"Quickdraw: 25%% faster reload (%.2f s)" % player.reload_time(ak))
	check(player.ammo() <= 30, "the magazine shrinks with the extended mag off (%d)" % player.ammo())
	# Aim time: the angled grip's x0.7 against a scope's x1.25.
	player.set_attachment(ak, "sight", "x4")
	check(is_equal_approx(player.att_mult(ak, "ads_time"), 0.7 * 1.25), "a 4x is slower to raise")
	for slot: String in Cfg.SLOTS:
		player.set_attachment(ak, slot, "")
	check(player.attachments_of(ak).is_empty() and player._views[ak].find_child("Att_*", true, false) == null,
			"everything off again")


func _test_hearing() -> void:
	main._spawn_queue.append("soldier")
	main._to_spawn = 100
	main.spawn_enemy()
	var s: Node3D = main.enemies.get_child(main.enemies.get_child_count() - 1)
	s.global_position = player.global_position + Vector3(0, 0, -15.0)
	await frames(3)
	var unaware: int = s.Aware.UNAWARE
	s.awareness = unaware
	player.set_attachment(player.weapon_index, "muzzle", "suppressor")
	main._on_player_fired()
	await frames(2)
	check(s.awareness == unaware, "Suppressor: a soldier 15 m away doesn't hear the shot")
	player.set_attachment(player.weapon_index, "muzzle", "")
	main._on_player_fired()
	await frames(2)
	check(s.awareness != unaware, "without it, he does")
	s.free()


# Angle (deg) between the camera's forward and a reflex sight's reticle.
func _reticle_angle(view: Node3D) -> float:
	var r := view.find_child("Att_reticle", true, false) as Node3D
	if r == null:
		return 99.0
	var cam: Camera3D = player.camera
	return rad_to_deg((r.global_position - cam.global_position).angle_to(-cam.global_basis.z))


# Share of the screen width a reflex sight's rear frame takes (SIGHT_VIEW).
func _frame_share(view: Node3D, id: String) -> float:
	var node := view.find_child("Att_" + id, true, false) as Node3D
	if node == null:
		return 0.0
	var v: Dictionary = Cfg.SIGHT_VIEW[id]
	var cam: Camera3D = player.camera
	var line: float = Cfg.SIGHT_LINE[id]
	var a := cam.unproject_position(node.global_transform * Vector3(v.at, line, v.half))
	var b := cam.unproject_position(node.global_transform * Vector3(v.at, line, -v.half))
	return absf(a.x - b.x) / player.get_viewport().get_visible_rect().size.x


func _lens_mat() -> ShaderMaterial:
	return player.lens_view().lens.material_override


# Share of the screen width the scope's lens takes (from the lens shader's radius).
func _lens_share() -> float:
	var size: Vector2 = player.get_viewport().get_visible_rect().size
	return float(_lens_mat().get_shader_parameter("radius")) * 2.0 * size.y / size.x


# The 3D scope view of attachment `id`: zoomed, the lens on (sized and on the
# screen centre), its reticle, not the full-screen overlay.
func _lens_ok(id: String, a: Dictionary) -> bool:
	var lv: Node3D = player.lens_view()
	var c: Vector2 = _lens_mat().get_shader_parameter("center")
	return player.is_aiming() and not player.is_scoped() and not hud.scope_overlay.visible \
			and lv.active and lv.lens.visible and absf(player.camera.fov - Cfg.zoom_fov(a.zoom)) < 0.3 \
			and _lens_mat().get_shader_parameter("reticle") == lv.RETICLES[id] \
			and c.distance_to(Vector2(0.5, 0.5)) < 0.02 and absf(_lens_share() - Cfg.SIGHT_VIEW[id].screen) < 0.02 \
			and player.view_model.is_visible_in_tree()


func _steady() -> void:
	player._aim_breath_t = 0.0
	player._sway = Vector2.ZERO
	player._shake = 0.0
	player._recoil = 0.0
	player._update_feel(0.0)


func _aim(on: bool) -> void:
	player._aim_wanted = on
	await seconds(0.45)


func _test_sights() -> void:
	print("--- Sights on every gun")
	for i in Weapons.LIST.size():
		var w: Dictionary = Weapons.LIST[i]
		for slot: String in Cfg.SLOTS:
			player.set_attachment(i, slot, "")
		player.switch_to(i)
		await seconds(0.6)
		for id: String in Cfg.for_slot(w.view_model, "sight"):
			player.set_attachment(i, "sight", id)
			await frames(2)
			_put_player()
			await _aim(true)
			var a: Dictionary = Cfg.LIST[id]
			check(not hud.crosshair.visible, "%s + %s: no crosshair while aiming" % [w.name, a.short])
			if a.view == "reflex":
				_steady()
				var ang := _reticle_angle(player._views[i])
				check(player.is_aiming() and not player.is_scoped() and ang < ALIGN_FP,
						"%s + %s: the reticle is on the screen centre (%.3f deg)" % [w.name, a.short, ang])
				var frame := _frame_share(player._views[i], id)
				check(absf(frame - Cfg.SIGHT_VIEW[id].screen) < 0.01,
						"%s + %s: its frame is %.0f%% of the screen width" % [w.name, a.short, frame * 100.0])
				await _shot("fp_%s_%s" % [w.view_model, id])
			else:
				_steady()
				await frames(1)
				check(_lens_ok(id, a), "%s + %s: 3D scope, %.1f deg, lens %.0f%% of the width on the centre, its reticle"
						% [w.name, a.short, player.camera.fov, _lens_share() * 100.0])
				await _shot("fp_%s_%s" % [w.view_model, id])
			await _aim(false)
		player.set_attachment(i, "sight", "")
	# The Sniper on its own scope again.
	var sn := _index("sniper")
	player.switch_to(sn)
	await seconds(0.6)
	await _aim(true)
	var mat := hud.scope_overlay.material as ShaderMaterial
	check(player.is_scoped() and absf(player.camera.fov - Weapons.LIST[sn].zoom_fov) < 0.3
			and mat.get_shader_parameter("reticle") == 0 and player._views[sn].parts.scope.visible,
			"Sniper without a sight: its own scope (%.1f deg)" % player.camera.fov)
	await _aim(false)
	# Third person: aimed through a sight attachment, the body hides at the
	# eyes and the first-person view model is the picture (same line-up).
	settings.set_value("camera_mode", "tpp")
	await frames(4)
	for vm: String in ["ak", "rifle", "smg", "lmg", "pistol", "revolver", "shotgun"]:
		var i := _index(vm)
		player.switch_to(i)
		await seconds(0.6)
		for id: String in ["red_dot", "holo"]:
			if not Cfg.fits(vm, id):
				continue
			player.set_attachment(i, "sight", id)
			_put_player()
			await _aim(true)
			var best := 99.0
			for k in 8:   # it breathes: the best of a few frames
				best = minf(best, _reticle_angle(player._views[i]))
				await frames(1)
			check(best < ALIGN_TPP and player.fp_sight_model() and not player.tps_character().is_body_visible()
					and player.view_model.is_visible_in_tree() and not hud.crosshair.visible,
					"third person %s + %s: sight view at the eyes, reticle on the centre (%.2f deg)" % [Weapons.LIST[i].name, id, best])
			await _shot("tpp_%s_%s" % [vm, id])
			await _aim(false)
			check(player.tps_character().is_body_visible() and not player.view_model.is_visible_in_tree(),
					"third person %s + %s: aimed out, the body is back" % [Weapons.LIST[i].name, id])
		player.set_attachment(i, "sight", "")
	# A scope in third person: the same 3D scope view.
	var ak := _index("ak")
	player.switch_to(ak)
	await seconds(0.6)
	player.set_attachment(ak, "sight", "x4")
	_put_player()
	await _aim(true)
	_steady()
	await frames(1)
	check(_lens_ok("x4", Cfg.LIST.x4) and not player.tps_character().is_body_visible(),
			"third person 4x: the 3D scope view, body hidden (lens %.0f%%)" % (_lens_share() * 100.0))
	await _shot("tpp_ak_x4")
	await _aim(false)
	check(not player.lens_view().active, "aimed out: the lens is off")
	player.set_attachment(ak, "sight", "")
	settings.set_value("camera_mode", "fpp")
	await frames(3)


func _test_drops() -> void:
	print("--- Bonus unlocks in Combat")
	var ak := _index("ak")
	player.switch_to(ak)
	await seconds(0.6)
	_own_all()
	progress.attachments_owned.erase("compensator")
	_equip("AK Rifle", {"sight": "red_dot"})
	player.set_attachment(ak, "sight", "red_dot")
	main.attachment_drop_chance = 1.0
	main._spawn_queue.append("soldier")
	main._to_spawn = 100
	main.spawn_enemy()
	var s: Node3D = main.enemies.get_child(main.enemies.get_child_count() - 1)
	s.global_position = player.global_position + Vector3(0, 0, -5.0)
	await frames(2)
	s.take_damage(999, s.global_position + Vector3.UP, Vector3.BACK, false)
	await frames(4)
	var drops := get_nodes_in_group("attachment_pickups")
	check(drops.size() == 1 and drops[0].id == "compensator" and not drops[0].crate,
			"a killed soldier drops an attachment the player doesn't own")
	check(get_nodes_in_group("weapon_drops").size() >= 1, "his gun still drops as before")
	if drops.size() == 1:
		await _shot("drop")
		player.global_position = drops[0].global_position + Vector3(0, 0.1, 0)
		await frames(3)
	check(progress.owns_attachment("compensator"), "walking over it unlocks it for good")
	check(hud.message_label.text == "Unlocked: Compensator", "popup: '%s'" % hud.message_label.text)
	check(player.attachment(ak, "muzzle") == "compensator" and progress.equipped_attachments("AK Rifle").get("muzzle") == "compensator",
			"the empty muzzle slot of the gun in hand gets it")
	# A crate: the 2x (the AK's sight slot is taken: it stays).
	progress.attachments_owned.erase("x2")
	main.request_crate()
	await frames(4)
	var crates := get_nodes_in_group("attachment_pickups").filter(func(n: Node) -> bool: return n.crate)
	check(crates.size() == 1 and crates[0].id == "x2", "a crate with the 2x appears")
	if crates.size() == 1:
		var far: float = crates[0].global_position.distance_to(player.global_position)
		check(far >= Cfg.CRATE_MIN_DISTANCE, "away from the player (%.0f m)" % far)
		player.global_position = crates[0].global_position + Vector3(0, 0.3, 0)
		await frames(3)
	check(progress.owns_attachment("x2"), "the crate unlocks it")
	check(player.attachment(ak, "sight") == "red_dot", "a taken slot keeps its sight")
	# Nothing left to win: no more drops.
	main.request_crate()
	_put_player()
	main.spawn_enemy()
	var s2: Node3D = main.enemies.get_child(main.enemies.get_child_count() - 1)
	s2.global_position = player.global_position + Vector3(0, 0, -5.0)
	await frames(2)
	s2.take_damage(999, s2.global_position + Vector3.UP, Vector3.BACK, false)
	await frames(4)
	check(get_nodes_in_group("attachment_pickups").is_empty(), "everything owned: no drops, no crates")


# --- The in-match attachment panel ---------------------------------------------------

func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = pos
	ev.pressed = pressed
	root.push_input(ev, true)


func _click(pos: Vector2) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = pos
		ev.global_position = pos
		ev.pressed = pressed
		root.push_input(ev, true)
		await process_frame


# Frames without _quiet(), which would unpause the game under the panel.
func _paused_frames(n: int) -> void:
	for i in n:
		await process_frame


func _tap_weapon_panel() -> void:
	var at: Vector2 = hud.weapon_panel.get_global_rect().get_center()
	_touch(1, at, true)
	await _paused_frames(1)
	_touch(1, at, false)
	await _paused_frames(2)


func _show_touch() -> Control:
	var touch: Control = hud.touch_controls
	touch.force_show = true
	touch.visible = true
	return touch


func _test_panel_matches() -> void:
	progress.reset_all()
	progress.xp = Progression.xp_for_level(15)
	progress.attachments_owned = ["red_dot", "x4", "suppressor", "ext_mag"]
	for mode: String in ["res://main.tscn", "res://maps/combat_yard.tscn"]:
		for camera: String in ["fpp", "tpp"]:
			settings.camera_mode = camera
			progress.attachments_equipped = {"AK Rifle": {"sight": "red_dot"}}
			await _load(mode)
			await _test_panel("%s %s" % ["Zombies" if mode == "res://main.tscn" else "Combat", camera.to_upper()])
	settings.camera_mode = "fpp"
	await _test_mission_panel()


func _test_panel(where: String) -> void:
	print("--- Attachment panel, %s" % where)
	var touch := _show_touch()
	var ak := _index("ak")
	var panel: Control = hud.attachment_panel
	await frames(3)
	# A finger on the joystick while another taps the weapon panel.
	var home: Vector2 = touch._joy_home()
	_touch(0, home + Vector2(0, -60), true)
	await frames(1)
	await _tap_weapon_panel()
	check(panel.visible and paused, "%s: tapping the weapon panel opens it and pauses" % where)
	check(touch._fingers.is_empty() and player.touch_move == Vector2.ZERO, "%s: the fingers are let go" % where)
	_touch(0, home + Vector2(0, -60), false)
	check(panel.index == ak and panel.slot_buttons.values().all(func(b: Button) -> bool: return b.visible),
			"%s: the AK's five slots" % where)
	check(panel.slot_buttons.sight.text.contains("Red Dot") and panel.slot_buttons.muzzle.text.contains("None"),
			"%s: what is equipped" % where)
	check(panel.choice_buttons.keys() == ["", "red_dot", "x4"], "%s: None and the owned sights only (%s)" % [where, panel.choice_buttons.keys()])
	var view: Node3D = player.tps_character().views()[ak] if player.third_person else player._views[ak]
	panel.choice_buttons.x4.pressed.emit()
	check(player.attachment(ak, "sight") == "x4" and view.find_child("Att_x4", true, false) != null
			and player.optic(ak).reticle == "x4", "%s: the 4x is on at once (model, reticle)" % where)
	check(progress.equipped_attachments("AK Rifle").get("sight") == "x4", "%s: and saved" % where)
	panel.slot_buttons.mag.pressed.emit()
	panel.choice_buttons.ext_mag.pressed.emit()
	check(player.mag_size(ak) == 42, "%s: Extended Mag stats at once" % where)
	var spare: int = player.reserve()
	player._mag[ak] = 42
	panel.choice_buttons[""].pressed.emit()
	check(player.mag_size(ak) == 30 and player.ammo() == 30 and player.reserve() == spare + 12
			and not progress.equipped_attachments("AK Rifle").has("mag"), "%s: None takes it off, no rounds lost" % where)
	panel.slot_buttons.grip.pressed.emit()
	check(panel.choice_buttons.keys() == [""], "%s: nothing owned for the grip: only None" % where)
	panel.slot_buttons.sight.pressed.emit()
	await _shot("panel_%s" % where.replace(" ", "_").to_lower())
	panel.close_button.pressed.emit()
	await frames(2)
	check(not panel.visible and not paused and hud.pause_button.visible, "%s: Close resumes" % where)
	# A tap outside the box.
	await _tap_weapon_panel()
	await _click(panel.box.get_global_rect().position + Vector2(8, 8))
	check(panel.visible, "%s: a tap inside the box keeps it open" % where)
	await _click(Vector2(8, 360))
	await _paused_frames(2)
	check(not panel.visible and not paused, "%s: a tap outside closes it" % where)
	# A drag that starts on the weapon panel looks around instead.
	var at: Vector2 = hud.weapon_panel.get_global_rect().get_center()
	var yaw: float = player.rotation.y
	_touch(1, at, true)
	for k in 3:
		var ev := InputEventScreenDrag.new()
		ev.index = 1
		ev.position = at + Vector2(40 * (k + 1), 0)
		root.push_input(ev, true)
	_touch(1, at + Vector2(120, 0), false)
	check(not panel.visible and not is_equal_approx(player.rotation.y, yaw), "%s: a drag from the panel still looks" % where)
	# From the pause menu: closing goes back to it.
	hud.pause()
	hud.attachments_button.pressed.emit()
	check(panel.visible and not hud.pause_menu.visible and paused, "%s: opens from the pause menu" % where)
	panel.close_button.pressed.emit()
	check(not panel.visible and hud.pause_menu.visible and paused, "%s: Close goes back to the pause menu" % where)
	hud.resume()
	# Another gun shows its own slots.
	player.switch_to(_index("pistol"))
	hud.open_attachments()
	check(panel.index == _index("pistol") and not panel.slot_buttons.grip.visible and panel.slot_buttons.muzzle.visible,
			"%s: the pistol's slots (also mid-switch)" % where)
	panel.close()
	await frames(2)


func _test_mission_panel() -> void:
	print("--- Attachment panel, mission")
	change_scene_to_file("res://maps/mission_yard.tscn")
	await _paused_frames(12)
	main = current_scene
	player = main.player
	hud = main.hud
	_show_touch()
	hud.open_attachments()
	check(not hud.attachment_panel.visible, "not over the mission briefing")
	main._on_start()
	player.invincible = true
	_show_touch()
	await _paused_frames(3)
	await _tap_weapon_panel()
	check(hud.attachment_panel.visible and paused, "a mission: opens from the weapon panel")
	hud.attachment_panel.close()
	check(not paused, "a mission: closing resumes")


# --- Training panel ------------------------------------------------------------------

func _test_training() -> void:
	print("--- Training panel")
	progress.reset_all()
	progress.xp = Progression.xp_for_level(15)
	progress.attachments_owned = ["holo"]
	_equip("AK Rifle", {"sight": "holo"})
	await _load("res://maps/training.tscn")
	var ui: Node = main.ui
	var ak := _index("ak")
	player.switch_to(ak)
	await seconds(0.6)
	check(player.attachment(ak, "sight") == "holo", "the Armory's choice is on")
	ui.open_panel()
	await process_frame
	var b: Button = ui.attachment_buttons.sight
	check(b.visible and b.text.contains("Holo"), "the panel shows the sight ('%s')" % b.text.replace("\n", " "))
	b.pressed.emit()
	check(player.attachment(ak, "sight") == "x2" and b.text.contains("2x"), "tap: the next sight that fits (any, to try)")
	(ui.attachment_buttons.muzzle as Button).pressed.emit()
	check(player.attachment(ak, "muzzle") == "suppressor", "muzzle: Suppressor")
	check(progress.equipped_attachments("AK Rifle") == {"sight": "holo"}, "not saved: the Armory's choice is kept")
	player.switch_to(_index("shotgun"))
	await seconds(0.7)
	ui.refresh()
	check(not (ui.attachment_buttons.grip as Button).visible and (ui.attachment_buttons.sight as Button).visible,
			"shotgun: only the sight slot")
	await _shot("training_panel")
	ui.close_panel()
	await frames(2)
	_show_touch()
	await _tap_weapon_panel()
	check(hud.attachment_panel.visible and paused and not ui.panel.visible,
			"Training: the weapon panel opens the attachment panel too")
	check(hud.attachment_panel.choice_buttons.keys() == [""], "Training: owned ones only there (shotgun, no red dot)")
	hud.attachment_panel.close()
	check(not paused, "Training: closing resumes")


# --- Armory ---------------------------------------------------------------------------

func _test_armory() -> void:
	print("--- Armory: Attachments tab")
	progress.reset_all()
	progress.xp = Progression.xp_for_level(5)
	progress.coins = 2000
	change_scene_to_file("res://ui/main_menu.tscn")
	await frames(3)
	main = null
	var menu := current_scene
	var login: Control = menu.get("login_popup")
	if login:
		login.visible = false
	menu.armory_button.pressed.emit()
	await frames(2)
	var armory: Node = menu.armory
	armory.show_tab(2)
	armory.select_weapon(_index("ak"))
	await frames(2)
	check(armory.current_tab() == 2 and armory._att_buttons.size() == Cfg.ALLOWED.ak.size(), "AK: a button per attachment that fits")
	check(armory._att_buttons.x4.text.contains("Lv %d" % Cfg.LIST.x4.level), "4x shows the level it needs")
	armory._att_buttons.x4.pressed.emit()
	check(not progress.owns_attachment("x4") and progress.coins == 2000, "can't buy it yet")
	armory._att_buttons.holo.pressed.emit()
	await frames(2)
	check(progress.owns_attachment("holo") and progress.coins == 2000 - Cfg.LIST.holo.price
			and progress.equipped_attachments("AK Rifle").get("sight") == "holo", "buy the Holo: on the AK")
	check(armory._att_buttons.holo.text.contains("Equipped") and armory._att_buttons.holo.button_pressed, "shown as equipped")
	check(armory.preview_model().find_child("Att_holo", true, false) != null, "the turning gun wears it")
	await _shot("armory")
	armory._att_buttons.holo.pressed.emit()
	await frames(2)
	check(progress.equipped_attachments("AK Rifle").is_empty() and progress.owns_attachment("holo"), "tap again: off, still owned")
	armory.select_weapon(_index("shotgun"))
	await frames(2)
	check(armory._att_buttons.keys() == ["red_dot"] and not armory._att_rows.grip.row.visible, "shotgun: red dot only")
	armory.select_weapon(_index("sniper"))
	await frames(1)
	check(armory._att_buttons.has("x8") and not armory._att_buttons.has("red_dot"), "sniper: its own list")
	progress.reset_all()


# --- "Debug: all weapons & attachments" -------------------------------------------------

func _test_debug_all() -> void:
	print("--- Debug: all weapons & attachments")
	var was: bool = settings.debug_unlock_all
	settings.set_value("debug_unlock_all", false)
	progress.reset_all()
	progress.xp = 0
	progress.coins = 0
	progress.attachments_owned = ["red_dot"]
	progress.equip_attachment("AK Rifle", "red_dot")
	settings.set_value("debug_unlock_all", true)
	check(Cfg.LIST.keys().all(func(id: String) -> bool: return progress.owns_attachment(id)), "on: every attachment counts as owned")
	check(progress.attachments_owned == ["red_dot"], "the saved purchases are not changed")
	change_scene_to_file("res://ui/main_menu.tscn")
	await _paused_frames(4)
	var menu := current_scene
	if menu.get("login_popup"):
		menu.login_popup.visible = false
	menu.armory_button.pressed.emit()
	await _paused_frames(2)
	var armory: Node = menu.armory
	armory.show_tab(2)
	armory.select_weapon(_index("sniper"))
	await _paused_frames(2)
	armory._att_buttons.x8.pressed.emit()
	check(progress.equipped_attachments("Sniper").get("sight") == "x8" and progress.coins == 0,
			"Armory: equip the 8x at level 1 with no coins")
	await _load("res://main.tscn")
	var ak := _index("ak")
	hud.open_attachments()
	check(hud.attachment_panel.options("sight") == ["", "red_dot", "holo", "x2", "x4"], "in-match panel: every sight that fits")
	hud.attachment_panel.select_slot("muzzle")
	hud.attachment_panel.choose("suppressor")
	check(player.attachment(ak, "muzzle") == "suppressor", "and it goes on")
	settings.set_value("debug_unlock_all", false)
	check(player.attachment(ak, "muzzle") == "" and player.attachment(ak, "sight") == "red_dot",
			"off mid-match: unowned ones come off, owned ones stay")
	check(not progress.owns_attachment("suppressor") and progress.attachments_owned == ["red_dot"], "the real owned list is back")
	check(progress.attachments_equipped.get("Sniper", {}).is_empty()
			and progress.equipped_attachments("AK Rifle") == {"sight": "red_dot"}, "saved setups: unowned back to None")
	check(hud.attachment_panel.options("sight") == ["", "red_dot"], "panel: owned only again")
	hud.attachment_panel.close()
	await _load("res://maps/training.tscn")
	settings.set_value("debug_unlock_all", true)
	hud.open_attachments()
	check(hud.attachment_panel.options("sight").size() == 5, "Training: the panel offers them all too")
	hud.attachment_panel.close()
	settings.set_value("debug_unlock_all", was)
	progress.reset_all()
