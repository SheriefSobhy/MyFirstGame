extends Control
## Debug: Settings > "Debug: camera tuning" (shown with "Debug: all weapons & attachments"
## on, third person only). Sliders for the
## numbers in tps_config.gd TUNING; applied live (the paused game's camera is
## moved from here), saved with the settings. The panel sits on the right so
## the character stays in view.

signal closed

const TpsCfg := preload("res://tps/tps_config.gd")

var sliders := {}          # key -> HSlider
var numbers: Label         # the line to report back
var _values := {}          # key -> Label


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	var panel := PanelContainer.new()
	add_child(panel)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -430.0
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	scroll.add_child(box)
	box.add_child(_label("Camera Tuning", 30))
	for key: String in TpsCfg.TUNING:
		var t: Array = TpsCfg.TUNING[key]
		var value := _label("", 22)
		box.add_child(value)
		_values[key] = value
		var s := HSlider.new()
		s.min_value = t[1]
		s.max_value = t[2]
		s.step = 1.0 if key == "fov" else 0.05
		s.custom_minimum_size = Vector2(0, 36)
		s.value_changed.connect(func(v: float) -> void:
			Settings.set_tps_camera_value(key, v)
			_refresh())
		box.add_child(s)
		sliders[key] = s
	numbers = _label("", 20)
	numbers.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(numbers)
	var reset := Button.new()
	reset.name = "Reset"
	reset.text = "Reset to default"
	reset.custom_minimum_size = Vector2(0, 56)
	reset.pressed.connect(func() -> void:
		Settings.reset_tps_camera()
		_refresh())
	box.add_child(reset)
	var done := Button.new()
	done.name = "Done"
	done.text = "Done"
	done.custom_minimum_size = Vector2(0, 56)
	done.pressed.connect(close)
	box.add_child(done)
	_refresh()


func open() -> void:
	visible = true
	_refresh()


func close() -> void:
	if not visible:
		return
	Settings.save_settings()
	visible = false
	closed.emit()


# The game is paused behind this screen: keep its camera following the sliders.
func _process(delta: float) -> void:
	if not visible or not get_tree().paused:
		return
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		player.refresh_third_person_camera(delta)


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l


func _refresh() -> void:
	var line: PackedStringArray = []
	for key: String in sliders:
		var t: Array = TpsCfg.TUNING[key]
		var v := Settings.tps_camera_value(key)
		(sliders[key] as HSlider).set_value_no_signal(v)
		var shown := "%d" % roundi(v) if key == "fov" else "%.2f" % v
		(_values[key] as Label).text = "%s: %s %s" % [t[0], shown, t[4]]
		line.append("%s %s" % [key, shown])
	numbers.text = "  |  ".join(line)
