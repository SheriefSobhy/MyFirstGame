extends Control
## The full map (tap the minimap, or M on a keyboard): the whole map picture,
## north up, the player arrow where the player is, and the minimap's markers
## (gunshots on a ring round the player, footsteps, grenades, the objective).
## The game is NOT paused. Tap anywhere (or the X) / M closes it.

const Cfg := preload("res://ui/minimap_config.gd")

const TAP_DEBOUNCE_MS := 300

var minimap: Control   # ui/minimap.gd: the picture, bounds and markers
var close_button: Button
var _changed_at := -100000   # msec of the last open / close


func _init() -> void:
	name = "FullMap"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	process_mode = PROCESS_MODE_PAUSABLE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	visible = false


func _ready() -> void:
	close_button = Button.new()
	close_button.name = "CloseButton"
	close_button.text = "X"
	close_button.focus_mode = FOCUS_NONE
	close_button.add_theme_font_size_override("font_size", 34)
	close_button.anchor_left = 1.0
	close_button.anchor_right = 1.0
	close_button.offset_left = -96
	close_button.offset_right = -16
	close_button.offset_top = 16
	close_button.offset_bottom = 96
	close_button.pressed.connect(close)
	add_child(close_button)


func open() -> void:
	if minimap == null or not minimap.has_map():
		return
	visible = true
	_changed_at = Time.get_ticks_msec()
	queue_redraw()


func close() -> void:
	if visible:
		_changed_at = Time.get_ticks_msec()
	visible = false


## A tap on the minimap. On a phone one tap arrives twice (the touch and the
## mouse click emulated from it): the second must not close the map again
## (nor a closing tap reopen it), so taps within TAP_DEBOUNCE of the last
## change are ignored.
func tap_open() -> void:
	if Time.get_ticks_msec() - _changed_at >= TAP_DEBOUNCE_MS:
		open()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func _gui_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		accept_event()
		if Time.get_ticks_msec() - _changed_at >= TAP_DEBOUNCE_MS:
			close()


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


## Where the picture is drawn: a square in the middle of the safe area.
func map_rect() -> Rect2:
	var area: Rect2 = SafeArea.rect()
	area.position -= global_position
	var side := minf(area.size.y * Cfg.FULL_SHARE, area.size.x - 220.0)
	return Rect2(area.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side)


## Screen position of a world point.
func to_screen(world: Vector3) -> Vector2:
	var r := map_rect()
	var b: Rect2 = minimap.bounds
	return r.position + (Vector2(world.x, world.z) - b.position) / b.size * r.size


func _draw() -> void:
	if minimap == null or minimap.player == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Cfg.FULL_DIM)
	var r := map_rect()
	var b: Rect2 = minimap.bounds
	draw_rect(r, Cfg.COLOR_BACK)
	minimap.draw_map_part(self, minimap.texture, b, b, r)
	# Grid: 10 m squares.
	var ppm := r.size.x / b.size.x
	var grid := Color(1, 1, 1, 0.08)
	var x := ceilf(b.position.x / 10.0) * 10.0
	while x < b.end.x:
		var sx := r.position.x + (x - b.position.x) * ppm
		draw_line(Vector2(sx, r.position.y), Vector2(sx, r.end.y), grid, 1.0)
		x += 10.0
	var z := ceilf(b.position.y / 10.0) * 10.0
	while z < b.end.y:
		var sy := r.position.y + (z - b.position.y) * ppm
		draw_line(Vector2(r.position.x, sy), Vector2(r.end.x, sy), grid, 1.0)
		z += 10.0
	var c := to_screen(minimap.player.global_position)
	# Gunshots on a ring the size of the minimap's view round the player.
	minimap.draw_markers(self, c, ppm, Cfg.VIEW_METERS * 0.5 * ppm, r.grow(-10.0), false)
	minimap.draw_player(self, c, minimap._yaw(), Cfg.VIEW_METERS * ppm * 0.7)
	draw_rect(r, Cfg.COLOR_EDGE, false, 2.0)
	var font := ThemeDB.fallback_font
	draw_string(font, r.position + Vector2(r.size.x * 0.5 - 6.0, -8.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
