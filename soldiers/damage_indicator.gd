extends Control
## Soldiers (Test) mode: red arrows round the crosshair pointing to where the
## shots that hit the player came from. They follow the source as the player
## turns and fade out over INDICATOR_TIME. Several shots from one soldier
## refresh one arrow. A soldier's grenade (soldiers/enemy_grenade.gd) within
## GRENADE_WARN_RANGE m shows a blinking yellow grenade marker on the same
## ring, pointing at it, until it goes off.

const Cfg := preload("res://soldiers/soldiers_config.gd")
const EnemyGrenade := preload("res://soldiers/enemy_grenade.gd")
const COLOR := Color(1.0, 0.08, 0.04)
const GRENADE_COLOR := Color(1.0, 0.82, 0.1)

var _hits: Array[Dictionary] = []   # {pos: Vector3, age: float}
var _grenades: Array[Vector3] = []  # soldiers' grenades close to the player now
var _blink := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_meta("safe_ignore", true)  # full-screen directional markers
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## A shot from `from` (world position) hit the player.
func add_hit(from: Vector3) -> void:
	for h in _hits:
		if (h.pos as Vector3).distance_to(from) < 1.5:
			h.pos = from
			h.age = 0.0
			queue_redraw()
			return
	_hits.append({"pos": from, "age": 0.0})
	queue_redraw()


## Arrows on screen now (for tests).
func active_count() -> int:
	return _hits.size()


## Grenade warnings on screen now (for tests).
func grenade_warnings() -> int:
	return _grenades.size()


## Screen angle of a world position: 0 = straight ahead (top of the screen),
## positive = to the right, PI = behind (bottom).
func angle_to(from: Vector3) -> float:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return 0.0
	var local := cam.global_basis.inverse() * (from - cam.global_position)
	return atan2(local.x, -local.z)


func _process(delta: float) -> void:
	var had := not _grenades.is_empty()
	_grenades.clear()
	var cam := get_viewport().get_camera_3d()
	if cam:
		for g: Node3D in get_tree().get_nodes_in_group(EnemyGrenade.GROUP):
			if g.global_position.distance_to(cam.global_position) <= Cfg.GRENADE_WARN_RANGE:
				_grenades.append(g.global_position)
	if not _grenades.is_empty():
		_blink += delta
	if _hits.is_empty() and _grenades.is_empty():
		if had:
			queue_redraw()
		return
	for h in _hits:
		h.age += delta
	_hits = _hits.filter(func(h: Dictionary) -> bool: return h.age < Cfg.INDICATOR_TIME)
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := Cfg.INDICATOR_RADIUS
	for h in _hits:
		var a := angle_to(h.pos)
		var fade := clampf(1.0 - h.age / Cfg.INDICATOR_TIME, 0.0, 1.0)
		var col := Color(COLOR, 0.85 * fade)
		var dir := Vector2(sin(a), -cos(a))
		var mid := dir.angle()
		draw_arc(c, r, mid - 0.32, mid + 0.32, 18, col, 9.0, true)
		var perp := Vector2(-dir.y, dir.x)
		var tip := c + dir * (r + 28.0)
		var base := c + dir * (r + 7.0)
		draw_colored_polygon(PackedVector2Array([tip, base + perp * 14.0, base - perp * 14.0]), col)
	# Grenade: a blinking yellow disc with a "!" on the ring, an arc under it.
	var alpha := 0.55 + 0.4 * absf(sin(_blink * 9.0))
	var font := get_theme_default_font()
	for g in _grenades:
		var a := angle_to(g)
		var dir := Vector2(sin(a), -cos(a))
		var col := Color(GRENADE_COLOR, alpha)
		draw_arc(c, r - 14.0, dir.angle() - 0.22, dir.angle() + 0.22, 14, col, 6.0, true)
		var at := c + dir * (r + 44.0)
		draw_circle(at, 22.0, Color(0.1, 0.1, 0.05, 0.6 * alpha))
		draw_arc(at, 22.0, 0.0, TAU, 24, col, 4.0, true)
		draw_string(font, at + Vector2(-6.0, 11.0), "!", HORIZONTAL_ALIGNMENT_CENTER, -1, 30, col)
