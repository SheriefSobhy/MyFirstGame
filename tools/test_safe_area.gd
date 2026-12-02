extends SceneTree
## Safe area (safe_area.gd): with a notch on the left or right, a custom
## Customize Controls layout and the HUD edge margin slider, every HUD element,
## button and the joystick stays inside the safe area, nothing sits in the
## minimap corners, layouts are measured from the safe area edges, and the
## debug "Simulate notch" works.
##   godot --headless --path . --script res://tools/test_safe_area.gd
## Prints PASS/FAIL per check and exits with code 1 if anything failed.

const EPS := 0.75

var failures := 0
var main: Node
var hud: CanvasLayer
var touch: Control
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


func _inside(r: Rect2, area: Rect2) -> bool:
	return r.position.x >= area.position.x - EPS and r.position.y >= area.position.y - EPS \
			and r.end.x <= area.end.x + EPS and r.end.y <= area.end.y + EPS


## Applies raw insets (l, t, r, b), the slider and the hand, then lets the HUD settle.
func _setup(insets: Vector4, margin: float, left_handed := false) -> void:
	SA.override = insets
	ST.hud_edge_margin = margin
	ST.left_handed = left_handed
	SA.refresh()
	await frames(3)


# HUD elements that are placed on their own (not full-screen overlays, not the
# aim point): collected like safe_area.gd would handle them.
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


func _check_layout(what: String) -> void:
	var area: Rect2 = SA.rect()
	# HUD elements.
	var els: Array = []
	_elements(hud, els)
	var bad: Array = []
	for c: Control in els:
		if c == touch or not c.is_visible_in_tree():
			continue
		if not _inside(c.get_global_rect(), area):
			bad.append("%s %s" % [c.name, c.get_global_rect()])
	check(bad.is_empty(), "%s: HUD elements inside the safe area %s %s" % [what, area, bad])
	# Minimap corners stay free.
	var busy: Array = []
	for c: Control in els:
		# The minimap itself, and an open menu (it covers the HUD), don't count.
		if c == touch or c == hud.minimap or not c.is_visible_in_tree() or hud.settings_menu.is_ancestor_of(c):
			continue
		for right in [false, true]:
			if c.get_global_rect().intersects(SA.minimap_rect(right)):
				busy.append("%s/%s" % [c.name, "R" if right else "L"])
	check(busy.is_empty(), "%s: minimap corners free %s" % [what, busy])
	# Touch controls.
	check(_inside(touch.get_global_rect(), area), "%s: touch controls node = the safe area" % what)
	var off: Vector2 = touch.global_position
	var out_buttons: Array = []
	for b: String in touch.BUTTONS:
		var c: Vector2 = touch._button_center(b) + off
		var r: float = touch._button_radius(b)
		if not _inside(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), area):
			out_buttons.append(b)
	var joy: Vector2 = touch._joy_home() + off
	if not _inside(Rect2(joy - Vector2.ONE * touch.JOY_RADIUS, Vector2.ONE * touch.JOY_RADIUS * 2.0), area):
		out_buttons.append("joystick")
	check(out_buttons.is_empty(), "%s: buttons and joystick inside %s" % [what, out_buttons])


func _run() -> void:
	change_scene_to_file("res://main.tscn")
	for i in 600:
		await process_frame
		if current_scene != null and current_scene.name == "Main":
			break
	await frames(10)
	main = current_scene
	main.set_process(false)
	hud = main.hud
	touch = hud.touch_controls
	touch.force_show = true
	touch.visible = true
	touch.edit_mode = true  # every button, including the shoulder swap
	var vp: Vector2 = root.get_visible_rect().size
	print("viewport ", vp)

	print("--- No notch")
	ST.touch_layout.clear()
	await _setup(Vector4.ZERO, 0.0)
	check(SA.rect() == Rect2(Vector2.ZERO, vp), "no notch, no margin: the whole screen")
	check(is_equal_approx(touch.size.x, vp.x) and touch.global_position == Vector2.ZERO, "touch controls cover the screen")
	await _check_layout("no notch")

	print("--- Notch on the left / right")
	var side := vp.x * 0.06
	await _setup(Vector4(side, 0, 0, 20), 0.0)
	check(is_equal_approx(SA.rect().position.x, side) and is_equal_approx(SA.rect().end.y, vp.y - 20.0), "left notch rect")
	check(is_equal_approx(touch.global_position.x, side) and is_equal_approx(touch.size.x, vp.x - side), "touch controls shrink to it")
	await _check_layout("left notch")
	await _setup(Vector4(0, 0, side, 20), 0.0)
	check(is_equal_approx(touch.global_position.x, 0.0) and is_equal_approx(touch.size.x, vp.x - side), "right notch: touch controls move over")
	await _check_layout("right notch")
	await _setup(Vector4(side, 12, side, 20), 0.0)
	await _check_layout("both sides + top")

	print("--- Crosshair and flashes keep the screen centre")
	check(hud.crosshair.get_global_rect().get_center().is_equal_approx(vp * 0.5), "crosshair stays on the screen centre")
	check(hud.damage_flash.get_global_rect() == Rect2(Vector2.ZERO, vp), "damage flash still covers the screen")

	print("--- Left-handed")
	await _setup(Vector4(side, 0, 0, 20), 0.0, true)
	await _check_layout("left-handed + left notch")
	check(touch._joy_home().x > touch.size.x * 0.5, "joystick on the right")
	await _setup(Vector4(0, 0, side, 20), 0.0, true)
	await _check_layout("left-handed + right notch")

	print("--- Custom layouts are measured from the safe area edges")
	ST.left_handed = false
	await _setup(Vector4(side, 0, 0, 20), 0.0)
	touch.place_button("shoot", Vector2(300, 400), 1.4)
	touch.place_button("jump", Vector2(touch.size.x - 250, 300), 1.0)
	touch.place_button("reload", Vector2(-50, -50), 1.0)             # off screen: clamped
	touch.place_button("aim", Vector2(touch.size.x + 99, 9999), 2.0)  # off screen: clamped
	var shoot_global: Vector2 = touch._button_center("shoot") + touch.global_position
	check(shoot_global.distance_to(Vector2(300 + side, 400)) < 0.5, "a spot is relative to the safe area corner")
	check(ST.button_layout("shoot").pos.x == 300.0, "saved from the safe edge, not the screen edge")
	await _check_layout("custom layout, left notch")
	await _setup(Vector4(0, 0, side, 20), 0.0)
	shoot_global = touch._button_center("shoot") + touch.global_position
	check(shoot_global.distance_to(Vector2(300, 400)) < 0.5, "notch on the other side: same spot from the new edge")
	await _check_layout("custom layout, right notch")
	await _setup(Vector4(side, 0, side, 20), 0.05)
	await _check_layout("custom layout, notch + margin")

	print("--- Touches use the shrunk coordinates")
	touch.edit_mode = false
	var player: Node = main.player
	player.invincible = true
	await _setup(Vector4(side, 0, 0, 20), 0.0)
	var c: Vector2 = touch._button_center("shoot") + touch.global_position
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.position = c
	ev.pressed = true
	root.push_input(ev, true)
	check(player.touch_shoot, "a touch where SHOOT is drawn presses it")
	ev = InputEventScreenTouch.new()
	ev.index = 0
	ev.position = c
	ev.pressed = false
	root.push_input(ev, true)
	check(not player.touch_shoot, "and lifting lets go")
	var joy: Vector2 = touch._joy_home() + touch.global_position
	ev = InputEventScreenTouch.new()
	ev.index = 1
	ev.position = joy + Vector2(0, -60)
	ev.pressed = true
	root.push_input(ev, true)
	check(player.touch_move.y < -0.3, "a touch on the joystick moves the player")
	ev = InputEventScreenTouch.new()
	ev.index = 1
	ev.position = joy
	ev.pressed = false
	root.push_input(ev, true)
	touch.edit_mode = true
	touch.reset()

	print("--- HUD edge margin slider")
	ST.touch_layout.clear()
	SA.override = null
	ST.debug_notch = "off"
	ST.hud_edge_margin = 0.0
	SA.refresh()
	var sm: Control = hud.settings_menu
	sm.open()
	await frames(2)
	check(sm.margin_slider != null and is_equal_approx(sm.margin_slider.max_value, 5.0), "the slider goes from 0 to 5% of the screen")
	sm.margin_slider.value = 5.0
	await frames(3)
	check(is_equal_approx(ST.hud_edge_margin, 0.05), "moving it sets the setting")
	check(is_equal_approx(SA.insets.x, vp.x * 0.05) and is_equal_approx(SA.insets.y, vp.y * 0.05), "margin on every edge")
	await _check_layout("margin 5%")
	check(touch._button_center("shoot") + touch.global_position == touch.global_position + touch.size + touch.BUTTONS.shoot.offset, "buttons keep their default spot from the new edge")
	sm.margin_slider.value = 0.0
	await frames(3)
	check(SA.insets == Vector4.ZERO and touch.global_position == Vector2.ZERO, "back to 0: nothing moves")
	sm.close()

	print("--- Debug: Simulate notch")
	check(sm.notch_button != null, "the settings screen has the button")
	ST.set_value("debug_notch", "left")
	await frames(3)
	check(SA.insets.x > 0.0 and SA.insets.z == 0.0, "left: a fake notch on the left")
	await _check_layout("simulated left notch")
	sm.notch_button.pressed.emit()
	await frames(3)
	check(ST.debug_notch == "right" and SA.insets.z > 0.0 and SA.insets.x == 0.0, "the button switches it to the right")
	await _check_layout("simulated right notch")
	sm.notch_button.pressed.emit()
	await frames(3)
	check(ST.debug_notch == "off" and SA.insets == Vector4.ZERO, "and off again")

	print("--- Screen size change")
	SA.override = Vector4(side, 0, 0, 0)
	ST.hud_edge_margin = 0.03
	root.size = Vector2i(1700, 720)
	await frames(4)
	SA.refresh()
	await frames(3)
	var vp2: Vector2 = root.get_visible_rect().size
	print("viewport ", vp2)
	check(is_equal_approx(SA.insets.y, vp2.y * 0.03) and is_equal_approx(SA.insets.x, side + vp2.x * 0.03), "the margin follows the screen size")
	await _check_layout("after a size change")

	print("--- Added later")
	var late := Label.new()
	late.text = "late"
	late.anchor_left = 1.0
	late.anchor_right = 1.0
	late.offset_left = -120
	late.offset_right = -10
	late.offset_top = 300
	late.offset_bottom = 330
	hud.add_child(late)
	await frames(3)
	check(_inside(late.get_global_rect(), SA.rect()), "an element added later is moved inside too")
	late.queue_free()

	SA.override = null
	ST.hud_edge_margin = 0.0
	ST.left_handed = false
	ST.touch_layout.clear()
	print("\n%s: %d failure(s)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)
