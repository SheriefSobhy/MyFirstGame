extends SceneTree
## Minimap (ui/minimap.gd, ui/full_map.gd): placed under the pause button
## inside the safe area at every size, nothing else on the HUD (labels,
## buttons, touch buttons, phone and PC) overlaps it, the top-left corner
## stays free; size / opacity are saved (Sandbox.path); gunshots and
## footsteps show in the right direction and fade, nothing without a sound
## (no enemy radar); grenades and the objective; the full map opens (tap, M)
## without pausing; real Combat soldiers' shots reach it.
##   godot --headless --path . --script res://tools/test_minimap.gd
## Prints PASS/FAIL per check and exits with code 1 if anything failed.

const Cfg := preload("res://ui/minimap_config.gd")
const Sandbox := preload("res://test_sandbox.gd")
# ui/minimap.gd uses autoloads: not preloaded by a SceneTree script (it would
# compile before they exist). Its Kind values:
const SHOT := 1
const STEP := 2
const GRENADE_GROUP := "enemy_grenades"
const EPS := 0.75

var failures := 0
var main: Node
var hud: CanvasLayer
var touch: Control
var mm: Control
var SA: Node
var ST: Node


func _initialize() -> void:
	SA = root.get_node("SafeArea")
	ST = root.get_node("Settings")
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func frames(n: int) -> void:
	for i in n:
		await physics_frame
		await process_frame


func wait(seconds: float) -> void:
	await create_timer(seconds).timeout
	await process_frame


func _load(scene: String) -> void:
	change_scene_to_file(scene)
	for i in 900:
		await process_frame
		if current_scene != null and current_scene.name == "Main" and current_scene.is_node_ready():
			break
	await frames(10)
	main = current_scene
	hud = main.hud
	touch = hud.touch_controls
	mm = hud.minimap


func _inside(r: Rect2, area: Rect2) -> bool:
	return r.position.x >= area.position.x - EPS and r.position.y >= area.position.y - EPS \
			and r.end.x <= area.end.x + EPS and r.end.y <= area.end.y + EPS


# Placed HUD elements, as safe_area.gd sees them.
func _elements(node: Node, out: Array, depth := 0) -> void:
	for child in node.get_children():
		if not child is Control or child.has_meta("safe_ignore"):
			continue
		var c := child as Control
		var full := c.anchor_left == 0.0 and c.anchor_top == 0.0 and c.anchor_right == 1.0 and c.anchor_bottom == 1.0
		if full and not c.has_meta("safe_shrink") and not c is Container:
			if not (c is ColorRect or c is TextureRect) and depth < 4:
				_elements(c, out, depth + 1)
			continue
		out.append(c)


func _layout(what: String, phone: bool) -> void:
	var r: Rect2 = mm.get_global_rect()
	var area: Rect2 = SA.rect()
	check(r.size.is_equal_approx(Vector2.ONE * Cfg.size_px(ST.minimap_size)), "%s: size %s" % [what, r.size])
	check(r.is_equal_approx(SA.minimap_rect(true)), "%s: at SafeArea.minimap_rect(true) %s" % [what, r])
	check(_inside(r, area), "%s: inside the safe area" % what)
	var pause: Rect2 = hud.pause_button.get_global_rect()
	check(r.position.y >= pause.end.y and r.position.y - pause.end.y < 16.0 and absf(r.end.x - pause.end.x) < 1.0,
			"%s: just under the pause button (pause %s)" % [what, pause])
	check(not r.intersects(SA.minimap_rect(false)), "%s: top-left corner free" % what)
	var els: Array = []
	_elements(hud, els)
	var busy: Array = []
	for c: Control in els:
		if c == mm or c == touch or not c.is_visible_in_tree():
			continue
		if c.get_global_rect().intersects(r):
			busy.append("%s %s" % [c.name, c.get_global_rect()])
	check(busy.is_empty(), "%s: no HUD element overlaps it %s" % [what, busy])
	if phone:
		var hit: Array = []
		for b: String in touch.BUTTONS:
			var c: Vector2 = touch._button_center(b) + touch.global_position
			var rad: float = touch._button_radius(b)
			if Rect2(c - Vector2(rad, rad), Vector2(rad, rad) * 2.0).intersects(r):
				hit.append(b)
		var joy: Vector2 = touch._joy_home() + touch.global_position
		if Rect2(joy - Vector2.ONE * touch.JOY_RADIUS, Vector2.ONE * touch.JOY_RADIUS * 2.0).intersects(r):
			hit.append("joystick")
		check(hit.is_empty(), "%s: no touch button under it %s" % [what, hit])


func _setup(insets: Vector4, margin: float, size_name: String) -> void:
	SA.override = insets
	ST.hud_edge_margin = margin
	ST.set_value("minimap_size", size_name)
	SA.refresh()
	await frames(3)


func _run() -> void:
	await _load("res://main.tscn")
	main.set_process(false)
	main.spawn_timer.stop()
	for e in main.enemies.get_children():
		e.queue_free()
	var player: CharacterBody3D = main.player
	player.invincible = true
	print("viewport ", root.get_visible_rect().size)
	check(mm != null and mm.visible and mm.has_map(), "the Yard has a minimap with its picture")

	print("--- Layout: every busy HUD element shown")
	hud.shop_button.visible = true
	hud.show_boss("Brute", 50, 100)
	hud.set_armor(50)
	hud.update_powerups({"double_points": 9.0, "insta_kill": 9.0})
	hud.show_toast("Mission complete: test   +10 coins")
	hud.set_cash(500, 20)
	for phone in [true, false]:
		touch.force_show = phone
		touch.visible = phone
		touch.edit_mode = phone  # every button, the shoulder swap too
		var kind := "phone" if phone else "PC"
		for s: String in Cfg.SIZE_NAMES:
			await _setup(Vector4.ZERO, 0.0, s)
			await _layout("%s %s" % [kind, s], phone)
		var side: float = root.get_visible_rect().size.x * 0.06
		await _setup(Vector4(side, 0, 0, 20), 0.05, "L")
		await _layout("%s L, left notch + 5%% margin" % kind, phone)
		await _setup(Vector4(0, 12, side, 20), 0.05, "L")
		await _layout("%s L, right notch + top + 5%% margin" % kind, phone)
	ST.left_handed = true
	touch.force_show = true
	touch.visible = true
	await _setup(Vector4.ZERO, 0.0, "L")
	await _layout("phone left-handed L", true)
	ST.left_handed = false
	touch.edit_mode = false
	hud.shop_button.visible = false
	hud.hide_boss()
	SA.override = null
	ST.hud_edge_margin = 0.0
	SA.refresh()

	print("--- Settings: size and opacity, saved")
	var sm: Control = hud.settings_menu
	sm.open()
	await frames(2)
	check(sm.minimap_size_buttons.size() == 3 and sm.minimap_opacity_slider != null, "Settings has the Minimap row (S / M / L, opacity)")
	check(ST.minimap_size == "L", "set by the layout checks")
	sm.minimap_size_buttons[0].pressed.emit()
	sm.minimap_opacity_slider.value = 60.0
	await frames(2)
	check(ST.minimap_size == "S" and is_equal_approx(ST.minimap_opacity, 0.6), "the buttons / slider set it")
	check(is_equal_approx(mm.size.x, Cfg.SIZES.S) and is_equal_approx(mm.modulate.a, 0.6), "the minimap follows at once")
	sm.close()  # saves
	var cfg := ConfigFile.new()
	var path := Sandbox.path("user://settings.cfg")
	check(path != "user://settings.cfg" and cfg.load(path) == OK, "settings saved to the sandbox %s" % path)
	check(cfg.get_value("hud", "minimap_size", "") == "S" and is_equal_approx(float(cfg.get_value("hud", "minimap_opacity", 0.0)), 0.6),
			"saved: size S, opacity 0.6")
	ST.set_value("minimap_size", Cfg.DEFAULT_SIZE)
	ST.set_value("minimap_opacity", Cfg.DEFAULT_OPACITY)
	ST.save_settings()
	await frames(2)

	print("--- Markers")
	player.global_position = Vector3(0, 0.1, 0)
	player.velocity = Vector3.ZERO
	await frames(3)
	var me := player.global_position
	var c: Vector2 = mm.size * 0.5
	mm.on_enemy_shot(me + Vector3(40, 1, 0))
	await frames(2)
	check(mm.count(SHOT) == 1, "a gunshot 40 m away: a marker")
	var east: Vector2 = mm.minimap_point(me + Vector3(40, 1, 0))
	check(east.x > mm.size.x - 12.0 and absf(east.y - c.y) < 1.0, "east shot on the right edge %s" % east)
	var north: Vector2 = mm.minimap_point(me + Vector3(0, 0, -60))
	check(north.y < 12.0 and absf(north.x - c.x) < 1.0, "north (-Z) shot on the top edge %s" % north)
	var sw: Vector2 = mm.minimap_point(me + Vector3(-30, 0, 30))
	check(sw.x < c.x and sw.y > c.y, "south-west shot bottom left %s" % sw)
	mm.on_enemy_shot(me + Vector3(0, 0, Cfg.SHOT_RANGE + 10.0))
	mm.on_enemy_shot(me + Vector3(0, 0, Cfg.SUPPRESSED_RANGE + 10.0), true)
	await frames(2)
	check(mm.count(SHOT) == 1, "too far (and a suppressed one past its range): no marker")
	mm.on_enemy_shot(me + Vector3(0, 0, Cfg.SUPPRESSED_RANGE - 5.0), true)
	check(mm.count(SHOT) == 2, "a suppressed shot close by: a marker")
	var shooter := Node.new()
	root.add_child(shooter)
	for i in 4:
		mm.on_enemy_shot(me + Vector3(-20, 0, -20 + i * 0.3), false, shooter)
	check(mm.count(SHOT) == 3, "a burst from one shooter: one marker")
	shooter.queue_free()
	await wait(Cfg.SHOT_FADE * 0.5)
	var ages: Array = mm.markers().map(func(m: Dictionary) -> float: return m.age)
	check(not ages.is_empty() and ages.max() > Cfg.SHOT_FADE * 0.35 and ages.max() < Cfg.SHOT_FADE, "fading (ages %s)" % [ages])
	await wait(Cfg.SHOT_FADE * 0.5 + 0.4)
	check(mm.count(SHOT) == 0, "gone after %.1f s" % Cfg.SHOT_FADE)

	print("--- Footsteps: moving, standing enemies within %d m" % Cfg.STEP_RANGE)
	var fake_script := GDScript.new()
	fake_script.source_code = "extends CharacterBody3D\nvar _crouch_amount := 0.0\nvar dummy := false\n" \
			+ "func _physics_process(_d: float) -> void:\n\tpass\n"
	fake_script.reload()
	var foe: CharacterBody3D = fake_script.new()
	foe.add_to_group("enemies")
	main.add_child(foe)
	foe.global_position = me + Vector3(0, 0, 10)   # south
	foe.velocity = Vector3.ZERO
	await wait(1.0)
	check(mm.count(STEP) == 0 and mm.count(SHOT) == 0, "an enemy standing still 10 m away: nothing (no radar)")
	foe.velocity = Vector3(2.5, 0, 0)
	await wait(0.3)
	check(mm.count(STEP) >= 1, "walking 10 m away: footstep marks")
	var step: Vector2 = mm.minimap_point(foe.global_position, Cfg.STEP_RING)
	check(step.y > c.y + 20.0 and absf(step.x - c.x) < 2.0, "south of the player: below the arrow %s" % step)
	await wait(1.0)
	check(mm.count(STEP) >= 2, "a trail while it keeps walking (%d)" % mm.count(STEP))
	foe.set("_crouch_amount", 1.0)
	await wait(Cfg.STEP_FADE + 0.3)
	check(mm.count(STEP) == 0, "crouched: silent, the marks faded in %.1f s" % Cfg.STEP_FADE)
	foe.set("_crouch_amount", 0.0)
	foe.global_position = me + Vector3(0, 0, Cfg.STEP_RANGE + 5.0)
	await wait(1.0)
	check(mm.count(STEP) == 0, "walking %d m away: too far to hear" % int(Cfg.STEP_RANGE + 5.0))
	foe.queue_free()

	print("--- Grenades and the objective")
	var g := Node3D.new()
	g.add_to_group(GRENADE_GROUP)
	main.add_child(g)
	g.global_position = me + Vector3(6, 0, 0)
	await wait(0.3)
	check(mm.grenade_count() == 1, "a thrown grenade 6 m away: a warning")
	g.global_position = me + Vector3(Cfg.GRENADE_RANGE + 10.0, 0, 0)
	await wait(0.3)
	check(mm.grenade_count() == 0, "far away: none")
	g.queue_free()
	var ui_script := GDScript.new()
	ui_script.source_code = "extends Node\nvar ui: Object\n"
	ui_script.reload()
	var mission_ui_script := GDScript.new()
	mission_ui_script.source_code = "extends Node\nvar marker_pos := Vector3.INF\n"
	mission_ui_script.reload()
	var fake_main: Node = ui_script.new()
	var fake_ui: Node = mission_ui_script.new()
	fake_main.ui = fake_ui
	root.add_child(fake_main)
	fake_main.add_child(fake_ui)
	var real_main: Node = mm.main
	mm.main = fake_main
	fake_ui.marker_pos = me + Vector3(0, 0, -200)
	await wait(0.3)
	check(mm.objective == fake_ui.marker_pos, "the mission objective is followed")
	mm.main = real_main
	fake_main.queue_free()
	await wait(0.3)
	check(mm.objective == Vector3.INF, "no mission: no objective")

	print("--- Full map")
	var fm: Control = hud.full_map
	mm.tapped.emit()
	await frames(2)
	check(fm.visible and not paused, "tapping the minimap opens the full map, the game keeps running")
	check(touch.blockers.has(fm) and touch.blockers.has(mm), "touches on them don't turn the view")
	var t0: int = Engine.get_physics_frames()
	await frames(5)
	check(Engine.get_physics_frames() > t0, "physics runs while it is open")
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = fm.get_global_rect().get_center()
	# A phone tap = a touch + the mouse click emulated from it, right after.
	root.push_input(tap, true)
	await frames(2)
	check(fm.visible, "the tap's emulated mouse click doesn't close it straight away")
	await wait(0.35)
	root.push_input(tap, true)
	await frames(2)
	check(not fm.visible, "a tap closes it")
	mm.tapped.emit()
	await frames(2)
	check(not fm.visible, "and that same tap landing on the minimap doesn't reopen it")
	await wait(0.35)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_M
	key.keycode = KEY_M
	key.pressed = true
	root.push_input(key)
	await frames(2)
	check(fm.visible, "M opens it")
	key = key.duplicate()
	root.push_input(key)
	await frames(2)
	check(not fm.visible, "M again closes it")
	fm.open()
	hud.pause()
	await frames(2)
	check(not fm.visible, "pausing closes it")
	hud.resume()

	print("--- Combat: real soldiers' shots")
	await _load("res://maps/combat_yard.tscn")
	main.player.invincible = true
	check(mm.visible and mm.has_map(), "Combat on the Yard has the minimap")
	var got := false
	for i in 120:
		await wait(0.5)
		if mm.count(SHOT) > 0:
			got = true
			break
	check(got, "a soldier's gunshot shows on the minimap")
	print("\n%s: %d failure(s)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)
