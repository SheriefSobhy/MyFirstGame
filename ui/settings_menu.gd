extends Control
## Settings screen, shared by the main menu and the pause menu.
## Changes apply right away; they are saved when the screen closes.
## The frame rate row, Left-handed, Customize Controls and Replay Tutorial
## are built in code (under the on/off toggles).

signal closed

const ControlsEditor := preload("res://ui/controls_editor.gd")
const CameraTuning := preload("res://ui/camera_tuning.gd")

var _reset_armed := false
## Customize Controls (made the first time it opens).
var controls_editor: ControlsEditor
var fps_buttons: Array[Button] = []
var camera_buttons: Array[Button] = []   # FPP, TPP
var anim_buttons: Array[Button] = []     # New, Classic
var tuning_button: Button                # debug option, third person only
var camera_tuning: CameraTuning          # made the first time it opens
var left_handed_button: CheckButton
var customize_button: Button
var tutorial_button: Button
var margin_slider: HSlider
var margin_value: Label
var notch_button: Button
var minimap_size_buttons: Array[Button] = []   # S, M, L
var minimap_opacity_slider: HSlider
var minimap_opacity_value: Label

const SafeAreaCfg := preload("res://safe_area.gd")
const MinimapCfg := preload("res://ui/minimap_config.gd")
const QUALITY_HINTS := [
	"No shadows, no fog, half resolution. Fastest.",
	"Hard shadows, fog, reduced resolution.",
	"Soft shadows, fog, glow, full resolution.",
	"Picks Low, Medium or High from your frame rate when a match starts.",
]

@onready var master_slider: HSlider = %MasterSlider
@onready var music_slider: HSlider = %MusicSlider
@onready var sensitivity_slider: HSlider = %SensitivitySlider
@onready var master_value: Label = %MasterValue
@onready var music_value: Label = %MusicValue
@onready var sensitivity_value: Label = %SensitivityValue
@onready var quality_hint: Label = %QualityHint
@onready var back_button: Button = %BackButton
## Index = Settings.Quality (Low, Medium, High, Auto).
@onready var quality_buttons: Array[Button] = [%Low, %Medium, %High, %Auto]
## On/off settings: the button and the Settings variable it switches.
@onready var toggles := {
	"damage_numbers": %DamageNumbers as CheckButton,
	"haptics": %Vibration as CheckButton,
	"aim_assist": %AimAssist as CheckButton,
	"debug_unlock_all": %DebugUnlock as CheckButton,
}


func _ready() -> void:
	_build_extra_rows()
	sensitivity_slider.min_value = Settings.MIN_SENSITIVITY
	sensitivity_slider.max_value = Settings.MAX_SENSITIVITY
	var group := ButtonGroup.new()
	for i in quality_buttons.size():
		quality_buttons[i].button_group = group
		quality_buttons[i].pressed.connect(_on_quality.bind(i))
	master_slider.value_changed.connect(func(v: float) -> void:
		Settings.set_value("master_volume", v / 100.0)
		_refresh_labels())
	music_slider.value_changed.connect(func(v: float) -> void:
		Settings.set_value("music_volume", v / 100.0)
		_refresh_labels())
	sensitivity_slider.value_changed.connect(func(v: float) -> void:
		Settings.set_value("look_sensitivity", v)
		_refresh_labels())
	for key: String in toggles:
		var button: CheckButton = toggles[key]
		button.toggled.connect(func(on: bool) -> void: Settings.set_value(key, on))
	%AimAssist.tooltip_text = "Touch controls only: slower turning over enemies, and a gentle pull towards them when you aim"
	%DebugUnlock.tooltip_text = "For testing: start the next match with every weapon, and every level unlock (weapons, maps)"
	%DebugReset.tooltip_text = "For testing: back to level 1 with no coins, upgrades, skins, stars, achievements or best scores"
	%DebugReset.pressed.connect(_on_debug_reset)
	back_button.pressed.connect(close)
	visibility_changed.connect(func() -> void:
		if visible:
			_refresh())
	_refresh()


# Frame rate cap + Left-handed, then Customize Controls + Replay Tutorial.
func _build_extra_rows() -> void:
	var box: VBoxContainer = %QualityHint.get_parent()
	var fps_row := HBoxContainer.new()
	fps_row.name = "FpsRow"
	fps_row.add_theme_constant_override("separation", 14)
	var fps_label := Label.new()
	fps_label.text = "Frame Rate"
	fps_label.size_flags_horizontal = SIZE_EXPAND_FILL
	fps_row.add_child(fps_label)
	var group := ButtonGroup.new()
	for cap: int in Settings.FPS_CAPS:
		var b := Button.new()
		b.text = "%d FPS" % cap
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(130, 60)
		b.tooltip_text = "Steadier, cooler, saves battery (default)" if cap == 30 else "Smoother on fast phones"
		b.pressed.connect(func() -> void: Settings.set_value("fps_cap", cap))
		fps_row.add_child(b)
		fps_buttons.append(b)
	var dyn := CheckButton.new()
	dyn.name = "DynamicRes"
	dyn.text = "Dynamic Res"
	dyn.custom_minimum_size = Vector2(0, 56)
	dyn.add_theme_font_size_override("font_size", 24)
	dyn.tooltip_text = "Lowers the 3D resolution in busy moments to keep the frame rate steady (the HUD stays sharp)"
	fps_row.add_child(dyn)
	toggles["dynamic_resolution"] = dyn   # connected and refreshed with the other toggles
	left_handed_button = CheckButton.new()
	left_handed_button.text = "Left-handed"
	left_handed_button.custom_minimum_size = Vector2(0, 56)
	left_handed_button.add_theme_font_size_override("font_size", 24)
	left_handed_button.tooltip_text = "Touch controls mirrored: joystick on the right, buttons on the left"
	left_handed_button.toggled.connect(func(on: bool) -> void: Settings.set_value("left_handed", on))
	fps_row.add_child(left_handed_button)
	box.add_child(fps_row)
	box.move_child(fps_row, box.get_node("ToggleRow").get_index() + 1)

	# Camera: first person / third person (over the shoulder).
	var cam_row := HBoxContainer.new()
	cam_row.name = "CameraRow"
	cam_row.add_theme_constant_override("separation", 14)
	var cam_label := Label.new()
	cam_label.text = "Camera"
	cam_label.size_flags_horizontal = SIZE_EXPAND_FILL
	cam_row.add_child(cam_label)
	var cam_group := ButtonGroup.new()
	for mode: String in ["fpp", "tpp"]:
		var b := Button.new()
		b.name = mode.to_upper()
		b.text = mode.to_upper()
		b.toggle_mode = true
		b.button_group = cam_group
		b.custom_minimum_size = Vector2(130, 60)
		b.tooltip_text = "First person" if mode == "fpp" else "Third person, over the shoulder (swap shoulders with V or the touch button)"
		b.pressed.connect(func() -> void:
			Settings.set_value("camera_mode", mode)
			_refresh_tuning_button())
		cam_row.add_child(b)
		camera_buttons.append(b)
	# Animations: New (Pro Rifle Pack motion) / Classic (the earlier setup).
	var anim_label := Label.new()
	anim_label.text = "Animations"
	anim_label.size_flags_horizontal = SIZE_EXPAND_FILL
	anim_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cam_row.add_child(anim_label)
	var anim_group := ButtonGroup.new()
	for style: String in ["new", "classic"]:
		var b := Button.new()
		b.name = "Anim" + style.capitalize()
		b.text = style.capitalize()
		b.toggle_mode = true
		b.button_group = anim_group
		b.custom_minimum_size = Vector2(130, 60)
		b.tooltip_text = "Smoother movement, turns, jumps and deaths" if style == "new" else "The earlier animations"
		b.pressed.connect(func() -> void: Settings.set_value("animations", style))
		cam_row.add_child(b)
		anim_buttons.append(b)
	box.add_child(cam_row)
	box.move_child(cam_row, fps_row.get_index() + 1)

	var controls_row := HBoxContainer.new()
	controls_row.name = "ControlsRow"
	controls_row.alignment = BoxContainer.ALIGNMENT_CENTER
	controls_row.add_theme_constant_override("separation", 18)
	customize_button = Button.new()
	customize_button.text = "Customize Controls"
	customize_button.custom_minimum_size = Vector2(300, 60)
	customize_button.tooltip_text = "Move and resize the touch buttons, change their opacity"
	customize_button.pressed.connect(open_controls_editor)
	controls_row.add_child(customize_button)
	tutorial_button = Button.new()
	tutorial_button.custom_minimum_size = Vector2(300, 60)
	tutorial_button.pressed.connect(_on_replay_tutorial)
	controls_row.add_child(tutorial_button)
	box.add_child(controls_row)
	box.move_child(controls_row, cam_row.get_index() + 1)

	# HUD edge margin: extra room on every screen edge (curved screen edges).
	var margin_row := HBoxContainer.new()
	margin_row.name = "HudMarginRow"
	margin_row.add_theme_constant_override("separation", 14)
	var margin_label := Label.new()
	margin_label.text = "HUD edge margin"
	margin_label.custom_minimum_size = Vector2(230, 0)
	margin_row.add_child(margin_label)
	margin_slider = HSlider.new()
	margin_slider.name = "HudMarginSlider"
	margin_slider.min_value = 0.0
	margin_slider.max_value = SafeAreaCfg.MAX_EDGE_MARGIN * 100.0
	margin_slider.step = 0.5
	margin_slider.custom_minimum_size = Vector2(0, 44)
	margin_slider.size_flags_horizontal = SIZE_EXPAND_FILL
	margin_slider.size_flags_vertical = SIZE_SHRINK_CENTER
	margin_slider.tooltip_text = "Moves the buttons and HUD away from the screen edges (for curved screens). The notch is avoided on its own."
	margin_slider.value_changed.connect(func(v: float) -> void:
		Settings.set_value("hud_edge_margin", v / 100.0)
		margin_value.text = "%d%%" % roundi(v))
	margin_row.add_child(margin_slider)
	margin_value = Label.new()
	margin_value.custom_minimum_size = Vector2(60, 0)
	margin_row.add_child(margin_value)
	box.add_child(margin_row)
	box.move_child(margin_row, controls_row.get_index() + 1)

	# Minimap: size S / M / L and opacity.
	var map_row := HBoxContainer.new()
	map_row.name = "MinimapRow"
	map_row.add_theme_constant_override("separation", 14)
	var map_label := Label.new()
	map_label.text = "Minimap"
	map_label.custom_minimum_size = Vector2(150, 0)
	map_row.add_child(map_label)
	var size_group := ButtonGroup.new()
	for s: String in MinimapCfg.SIZE_NAMES:
		var b := Button.new()
		b.name = "Minimap" + s
		b.text = s
		b.toggle_mode = true
		b.button_group = size_group
		b.custom_minimum_size = Vector2(70, 56)
		b.tooltip_text = "Minimap size"
		b.pressed.connect(func() -> void: Settings.set_value("minimap_size", s))
		map_row.add_child(b)
		minimap_size_buttons.append(b)
	var op_label := Label.new()
	op_label.text = "Opacity"
	map_row.add_child(op_label)
	minimap_opacity_slider = HSlider.new()
	minimap_opacity_slider.name = "MinimapOpacity"
	minimap_opacity_slider.min_value = MinimapCfg.MIN_OPACITY * 100.0
	minimap_opacity_slider.max_value = 100.0
	minimap_opacity_slider.step = 5.0
	minimap_opacity_slider.custom_minimum_size = Vector2(0, 44)
	minimap_opacity_slider.size_flags_horizontal = SIZE_EXPAND_FILL
	minimap_opacity_slider.size_flags_vertical = SIZE_SHRINK_CENTER
	minimap_opacity_slider.value_changed.connect(func(v: float) -> void:
		Settings.set_value("minimap_opacity", v / 100.0)
		minimap_opacity_value.text = "%d%%" % roundi(v))
	map_row.add_child(minimap_opacity_slider)
	minimap_opacity_value = Label.new()
	minimap_opacity_value.custom_minimum_size = Vector2(60, 0)
	map_row.add_child(minimap_opacity_value)
	box.add_child(map_row)
	box.move_child(map_row, margin_row.get_index() + 1)

	# A debug option under the others: only shown with "Debug: all weapons & attachments" on.
	tuning_button = Button.new()
	tuning_button.name = "DebugCameraTuning"
	tuning_button.text = "Debug: camera tuning"
	tuning_button.size_flags_horizontal = SIZE_SHRINK_CENTER
	tuning_button.custom_minimum_size = Vector2(300, 56)
	tuning_button.add_theme_font_size_override("font_size", 20)
	tuning_button.pressed.connect(open_camera_tuning)
	box.add_child(tuning_button)
	box.move_child(tuning_button, box.get_node("BottomRow").get_index() + 1)
	(%DebugUnlock as CheckButton).toggled.connect(func(_on: bool) -> void:
		_refresh_tuning_button.call_deferred())
	# Debug: AI view (each soldier's state over its head, team info on the HUD).
	var ai_row := HBoxContainer.new()
	ai_row.name = "DebugAIRow"
	ai_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var ai := CheckButton.new()
	ai.name = "DebugAI"
	ai.text = "Debug: AI view (soldier states, camping / danger info)"
	ai.custom_minimum_size = Vector2(0, 56)
	ai.add_theme_font_size_override("font_size", 20)
	ai.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	ai_row.add_child(ai)
	box.add_child(ai_row)
	box.move_child(ai_row, box.get_node("BottomRow").get_index() + 1)
	toggles["debug_ai"] = ai
	# Debug: Simulate notch (a fake safe area on one side, for the PC / phones without a notch).
	var notch_row := HBoxContainer.new()
	notch_row.name = "DebugNotchRow"
	notch_row.alignment = BoxContainer.ALIGNMENT_CENTER
	notch_button = Button.new()
	notch_button.name = "DebugNotch"
	notch_button.custom_minimum_size = Vector2(420, 56)
	notch_button.add_theme_font_size_override("font_size", 20)
	notch_button.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	notch_button.pressed.connect(func() -> void:
		var modes: Array = ["off", "left", "right"]
		Settings.set_value("debug_notch", modes[(modes.find(Settings.debug_notch) + 1) % modes.size()])
		_refresh_notch_button())
	notch_row.add_child(notch_button)
	box.add_child(notch_row)
	box.move_child(notch_row, ai_row.get_index() + 1)


func open() -> void:
	visible = true
	if not DisplayServer.is_touchscreen_available():
		back_button.grab_focus()


func close() -> void:
	if not visible:
		return
	if controls_editor != null and controls_editor.visible:
		controls_editor.close()
	Settings.save_settings()
	if camera_tuning != null:
		camera_tuning.close()
	visible = false
	closed.emit()


# The settings screen steps aside so the game shows behind the sliders.
func open_camera_tuning() -> void:
	if camera_tuning == null:
		camera_tuning = CameraTuning.new()
		camera_tuning.name = "CameraTuning"
		add_child(camera_tuning)
		camera_tuning.closed.connect(_show_main_panel.bind(true))
	_show_main_panel(false)
	camera_tuning.open()


func _show_main_panel(on: bool) -> void:
	($Dim as Control).visible = on
	($Panel as Control).visible = on


func open_controls_editor() -> void:
	if controls_editor == null:
		controls_editor = ControlsEditor.new()
		controls_editor.name = "ControlsEditor"
		add_child(controls_editor)
		controls_editor.closed.connect(func() -> void:
			if not DisplayServer.is_touchscreen_available():
				customize_button.grab_focus())
	controls_editor.open()


# The tutorial plays again at the start of the next match.
func _on_replay_tutorial() -> void:
	Settings.set_value("tutorial_done", false)
	Settings.save_settings()
	_refresh_labels()


# Two presses: the first asks, the second (within a few seconds) resets.
func _on_debug_reset() -> void:
	var button: Button = %DebugReset
	if not _reset_armed:
		_reset_armed = true
		button.text = "Press again to reset!"
		get_tree().create_timer(3.0, true).timeout.connect(_disarm_reset)
		return
	Progress.reset_all()
	_reset_armed = false
	button.text = "Progress reset"


func _disarm_reset() -> void:
	_reset_armed = false
	if is_instance_valid(self):
		(%DebugReset as Button).text = "Debug: reset progress"


func _on_quality(index: int) -> void:
	Settings.set_value("quality", index)
	_refresh_labels()


# Shows the saved values without triggering the change handlers.
func _refresh() -> void:
	master_slider.set_value_no_signal(roundf(Settings.master_volume * 100.0))
	music_slider.set_value_no_signal(roundf(Settings.music_volume * 100.0))
	sensitivity_slider.set_value_no_signal(Settings.look_sensitivity)
	for i in quality_buttons.size():
		quality_buttons[i].set_pressed_no_signal(i == Settings.quality)
	for key: String in toggles:
		(toggles[key] as CheckButton).set_pressed_no_signal(Settings.get(key))
	for i in fps_buttons.size():
		fps_buttons[i].set_pressed_no_signal(Settings.FPS_CAPS[i] == Settings.fps_cap)
	left_handed_button.set_pressed_no_signal(Settings.left_handed)
	margin_slider.set_value_no_signal(Settings.hud_edge_margin * 100.0)
	margin_value.text = "%d%%" % roundi(margin_slider.value)
	for i in minimap_size_buttons.size():
		minimap_size_buttons[i].set_pressed_no_signal(MinimapCfg.SIZE_NAMES[i] == Settings.minimap_size)
	minimap_opacity_slider.set_value_no_signal(Settings.minimap_opacity * 100.0)
	minimap_opacity_value.text = "%d%%" % roundi(Settings.minimap_opacity * 100.0)
	_refresh_notch_button()
	camera_buttons[0].set_pressed_no_signal(Settings.camera_mode != "tpp")
	camera_buttons[1].set_pressed_no_signal(Settings.camera_mode == "tpp")
	anim_buttons[0].set_pressed_no_signal(Settings.new_animations())
	anim_buttons[1].set_pressed_no_signal(not Settings.new_animations())
	_refresh_tuning_button()
	# Resetting is for the menus, not the middle of a match.
	(%DebugReset as Button).visible = not Progress.in_match()
	_refresh_labels()


func _refresh_tuning_button() -> void:
	tuning_button.visible = Settings.debug_unlock_all and Settings.camera_mode == "tpp"


func _refresh_labels() -> void:
	master_value.text = "%d%%" % roundi(Settings.master_volume * 100.0)
	music_value.text = "%d%%" % roundi(Settings.music_volume * 100.0)
	sensitivity_value.text = "%.2fx" % Settings.look_sensitivity
	var hint: String = QUALITY_HINTS[Settings.quality]
	if Settings.quality == Settings.Quality.AUTO:
		if Settings.auto_quality >= 0:
			hint += "  Now: %s." % Settings.QUALITY_NAMES[Settings.auto_quality]
		else:
			hint += "  Measured in your next match."
	quality_hint.text = hint
	tutorial_button.text = "Tutorial: next match" if not Settings.tutorial_done else "Replay Tutorial"
	tutorial_button.disabled = not Settings.tutorial_done


func _refresh_notch_button() -> void:
	notch_button.text = "Debug: Simulate notch (%s)" % {"off": "off", "left": "left side", "right": "right side"}[Settings.debug_notch]
