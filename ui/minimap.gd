extends Control
## PUBG-style minimap, top right under the pause button (hud.gd makes it,
## main.gd calls setup()). North up, never rotates: the map picture
## (pre-rendered by tools/make_minimaps.gd) scrolls under the player arrow,
## which turns with the view and has a faint view cone.
##
## No enemy radar: enemies are never drawn where they are. Only what the
## player would hear:
##  - gunshots (enemy.gd / tactical_soldier.gd _fire -> on_enemy_shot) within
##    SHOT_RANGE (SUPPRESSED_RANGE if suppressed): a red mark on the edge in
##    their direction, fading over SHOT_FADE;
##  - footsteps: enemies within STEP_RANGE, moving and not crouched: small
##    marks in their direction (not at their spot), fading over STEP_FADE;
##  - thrown enemy grenades near the player: a warning icon;
##  - the mission objective (mission_ui.marker_pos), clamped to the edge.
## Markers update every TICK s (fixed slots in packed arrays, nothing is
## allocated per frame); the picture and the arrow are redrawn when the
## player moves or turns. Tap (or M on a keyboard) opens the full map
## (ui/full_map.gd), which draws the same markers; the game keeps running.

signal tapped

const Cfg := preload("res://ui/minimap_config.gd")
const EnemyGrenade := preload("res://soldiers/enemy_grenade.gd")
const BOUNDS_SCRIPT := "res://ui/minimap/map_bounds.gd"
const GROUP := &"minimap"

enum Kind { NONE, SHOT, STEP }

## The map picture and the world rectangle (x, z) it covers.
var texture: Texture2D
var bounds := Rect2()
var player: Node3D
## The scene (main.gd): mission objective through its `ui` (mission_ui.gd).
var main: Node

# Marker slots: kind, world position, age, source (instance id).
var _kind := PackedInt32Array()
var _pos := PackedVector3Array()
var _age := PackedFloat32Array()
var _src := PackedInt64Array()
var _next := 0
var _last_step := {}           # enemy instance id -> time of its last footstep mark
var _grenades := PackedVector3Array()
var _grenade_count := 0
var objective := Vector3.INF
var _tick := 0.0
var _time := 0.0
var _drawn_key := Vector3.INF  # player x, z, yaw at the last redraw
# Polygon buffers reused by every redraw.
var _cone := PackedVector2Array()
var _quad := PackedVector2Array()
var _quad_fill := PackedVector2Array()
var _tri := PackedVector2Array()


func _init() -> void:
	name = "Minimap"
	_cone.resize(10)
	_quad.resize(5)
	_quad_fill.resize(4)
	_tri.resize(3)
	_kind.resize(Cfg.MAX_MARKERS)
	_pos.resize(Cfg.MAX_MARKERS)
	_age.resize(Cfg.MAX_MARKERS)
	_src.resize(Cfg.MAX_MARKERS)
	_grenades.resize(8)
	anchor_left = 1.0
	anchor_right = 1.0
	clip_contents = true
	mouse_filter = MOUSE_FILTER_STOP
	process_mode = PROCESS_MODE_PAUSABLE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_to_group(GROUP)
	visible = false


func _ready() -> void:
	apply_settings()
	Settings.changed.connect(apply_settings)


## The map picture for a map id ("yard", "town", "warehouse"); false = none
## (the Training Arena): the minimap stays hidden.
func setup(map_id: String, p: Node3D, scene: Node) -> bool:
	player = p
	main = scene
	var path := "res://ui/minimap/%s.webp" % map_id
	if not ResourceLoader.exists(path) or not ResourceLoader.exists(BOUNDS_SCRIPT):
		return false
	var all: Dictionary = load(BOUNDS_SCRIPT).BOUNDS
	if not all.has(map_id):
		return false
	texture = load(path)
	bounds = all[map_id]
	visible = true
	return true


func has_map() -> bool:
	return texture != null


## Size and opacity from Settings; the HUD's safe area shift is kept.
func apply_settings() -> void:
	var side := Cfg.size_px(Settings.minimap_size)
	offset_left = -Cfg.RIGHT - side
	offset_right = -Cfg.RIGHT
	offset_top = Cfg.TOP
	offset_bottom = Cfg.TOP + side
	SafeArea.shift(self)
	modulate.a = Settings.minimap_opacity
	_drawn_key = Vector3.INF
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var tap: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.pressed)
	if tap:
		accept_event()
		tapped.emit()


# --- Markers -------------------------------------------------------------------

## An enemy fired at `from`. Heard within SHOT_RANGE (SUPPRESSED_RANGE when
## suppressed): one mark per shooter, refreshed by each shot of a burst.
func on_enemy_shot(from: Vector3, suppressed := false, shooter: Object = null) -> void:
	if player == null or not visible:
		return
	var reach := Cfg.SUPPRESSED_RANGE if suppressed else Cfg.SHOT_RANGE
	if _flat(from - player.global_position).length() > reach:
		return
	var id := shooter.get_instance_id() if shooter != null else 0
	if id != 0:
		for i in Cfg.MAX_MARKERS:
			if _kind[i] == Kind.SHOT and _src[i] == id:
				_pos[i] = from
				_age[i] = 0.0
				return
	_add(Kind.SHOT, from, id)


func _add(kind: int, at: Vector3, id: int) -> void:
	# A free slot, else the oldest-started one round-robin.
	var slot := -1
	for i in Cfg.MAX_MARKERS:
		if _kind[i] == Kind.NONE:
			slot = i
			break
	if slot < 0:
		slot = _next
		_next = (_next + 1) % Cfg.MAX_MARKERS
	_kind[slot] = kind
	_pos[slot] = at
	_age[slot] = 0.0
	_src[slot] = id
	queue_redraw()


## Live markers of a kind (tests).
func count(kind: int) -> int:
	var n := 0
	for i in Cfg.MAX_MARKERS:
		if _kind[i] == kind:
			n += 1
	return n


## {kind, pos, age} of every live marker (tests).
func markers() -> Array:
	var out := []
	for i in Cfg.MAX_MARKERS:
		if _kind[i] != Kind.NONE:
			out.append({"kind": _kind[i], "pos": _pos[i], "age": _age[i]})
	return out


func grenade_count() -> int:
	return _grenade_count


func _process(delta: float) -> void:
	if not visible or player == null:
		return
	_time += delta
	_tick += delta
	if _tick >= Cfg.TICK:
		_update_markers(_tick)
		_tick = 0.0
	# Scroll / turn: redraw only when the player moved or turned a little.
	var p := player.global_position
	var key := Vector3(p.x, p.z, _yaw())
	if _drawn_key == Vector3.INF or Vector2(key.x - _drawn_key.x, key.y - _drawn_key.y).length() > 0.03 \
			or absf(angle_difference(key.z, _drawn_key.z)) > 0.01:
		_drawn_key = key
		queue_redraw()


func _update_markers(dt: float) -> void:
	var changed := false
	for i in Cfg.MAX_MARKERS:
		if _kind[i] == Kind.NONE:
			continue
		_age[i] += dt
		var life := Cfg.SHOT_FADE if _kind[i] == Kind.SHOT else Cfg.STEP_FADE
		if _age[i] >= life:
			_kind[i] = Kind.NONE
		changed = true
	var me := player.global_position
	# Footsteps: moving, standing enemies close by.
	for e: Node in get_tree().get_nodes_in_group("enemies"):
		var body := e as CharacterBody3D
		if body == null or body.get("dummy") == true:
			continue
		if _flat(body.global_position - me).length() > Cfg.STEP_RANGE:
			continue
		if _flat(body.velocity).length() < Cfg.STEP_MIN_SPEED:
			continue
		var crouch: Variant = body.get("_crouch_amount")
		if crouch is float and crouch > Cfg.STEP_CROUCH:
			continue
		var id := body.get_instance_id()
		if _time - float(_last_step.get(id, -100.0)) < Cfg.STEP_INTERVAL:
			continue
		_last_step[id] = _time
		_add(Kind.STEP, body.global_position, id)
	if _last_step.size() > 64:
		_last_step.clear()
	# Thrown enemy grenades near the player.
	var had := _grenade_count
	_grenade_count = 0
	for g: Node in get_tree().get_nodes_in_group(EnemyGrenade.GROUP):
		var n := g as Node3D
		if n and _grenade_count < _grenades.size() and n.global_position.distance_to(me) <= Cfg.GRENADE_RANGE:
			_grenades[_grenade_count] = n.global_position
			_grenade_count += 1
	# The mission objective.
	var obj := Vector3.INF
	var ui: Variant = main.get("ui") if main != null else null
	if ui is Object and is_instance_valid(ui) and ui.get("marker_pos") is Vector3:
		obj = ui.marker_pos
	if changed or had != _grenade_count or _grenade_count > 0 or obj != objective:
		objective = obj
		queue_redraw()


# --- Drawing -------------------------------------------------------------------

static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


## The view's heading on the map (radians, 0 = north/up, clockwise).
func _yaw() -> float:
	var cam := get_viewport().get_camera_3d()
	var fwd: Vector3 = -cam.global_basis.z if cam else -player.global_basis.z
	return atan2(fwd.x, -fwd.z)


func _draw() -> void:
	if texture == null or player == null:
		return
	var side := size.x
	var ppm := side / Cfg.VIEW_METERS
	var me := _flat(player.global_position)
	var view := Rect2(me - Vector2.ONE * Cfg.VIEW_METERS * 0.5, Vector2.ONE * Cfg.VIEW_METERS)
	draw_rect(Rect2(Vector2.ZERO, size), Cfg.COLOR_BACK)
	draw_map_part(self, texture, bounds, view, Rect2(Vector2.ZERO, size))
	var c := size * 0.5
	draw_markers(self, c, ppm, side * 0.5 - 9.0, Rect2(Vector2.ZERO, size).grow(-9.0), true)
	draw_player(self, c, _yaw(), side)
	draw_rect(Rect2(Vector2.ZERO, size), Cfg.COLOR_EDGE, false, 2.0)


## Draws the part of the map picture inside `view` (world x/z) into `dest`.
static func draw_map_part(ci: CanvasItem, tex: Texture2D, world: Rect2, view: Rect2, dest: Rect2) -> void:
	var inter := view.intersection(world)
	if not inter.has_area():
		return
	var k := dest.size / view.size
	var tk := Vector2(tex.get_size()) / world.size
	ci.draw_texture_rect_region(tex, Rect2(dest.position + (inter.position - view.position) * k, inter.size * k),
			Rect2((inter.position - world.position) * tk, inter.size * tk))


## Markers round the player drawn at `c`: `ppm` pixels per metre, `edge`
## = distance to the edge (gunshots; footsteps at STEP_RING of it),
## `clip` = where the objective / grenades are clamped. square: the edge is a
## square (the minimap), else a circle (the full map).
func draw_markers(ci: CanvasItem, c: Vector2, ppm: float, edge: float, clip: Rect2, square: bool) -> void:
	var me := player.global_position
	var font := ThemeDB.fallback_font
	if objective != Vector3.INF:
		var at := _clamped(c + _flat(objective - me) * ppm, clip)
		var r := 8.0
		_quad[0] = at + Vector2(0, -r)
		_quad[1] = at + Vector2(r, 0)
		_quad[2] = at + Vector2(0, r)
		_quad[3] = at + Vector2(-r, 0)
		_quad[4] = _quad[0]
		ci.draw_colored_polygon(_quad4(), Cfg.COLOR_OBJECTIVE)
		ci.draw_polyline(_quad, Color.BLACK, 1.5, true)
	for i in Cfg.MAX_MARKERS:
		var kind := _kind[i]
		if kind == Kind.NONE:
			continue
		var d := direction_to(_pos[i])
		if kind == Kind.SHOT:
			var a := clampf(1.0 - _age[i] / Cfg.SHOT_FADE, 0.0, 1.0)
			var at := mark_point(_pos[i], c, edge, square)
			var perp := Vector2(-d.y, d.x)
			var col := Color(Cfg.COLOR_SHOT, a)
			ci.draw_circle(at - d * 3.0, 6.0, col)
			_tri[0] = at + d * 6.0
			_tri[1] = at - d * 2.0 + perp * 6.0
			_tri[2] = at - d * 2.0 - perp * 6.0
			ci.draw_colored_polygon(_tri, col)
		else:
			var a := clampf(1.0 - _age[i] / Cfg.STEP_FADE, 0.0, 1.0) * 0.9
			var at := mark_point(_pos[i], c, edge, square, Cfg.STEP_RING)
			var perp := Vector2(-d.y, d.x)
			var col := Color(Cfg.COLOR_STEP, a)
			ci.draw_circle(at + perp * 3.0 + d * 2.0, 2.4, col)
			ci.draw_circle(at - perp * 3.0 - d * 2.0, 2.4, col)
	if _grenade_count > 0:
		var blink := 0.6 + 0.4 * absf(sin(_time * 9.0))
		for gi in _grenade_count:
			var at := _clamped(c + _flat(_grenades[gi] - me) * ppm, clip)
			var col := Color(Cfg.COLOR_GRENADE, blink)
			ci.draw_circle(at, 9.0, Color(0.1, 0.08, 0.0, 0.7 * blink))
			ci.draw_arc(at, 9.0, 0.0, TAU, 20, col, 2.0, true)
			ci.draw_string(font, at + Vector2(-3.0, 6.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)


## Map direction (x right = east, y down = south) from the player to `world`.
func direction_to(world: Vector3) -> Vector2:
	var d := _flat(world - player.global_position)
	return Vector2(0, -1) if d.length_squared() < 0.0001 else d.normalized()


## Where a direction-only mark (gunshot, footstep) for `world` is drawn: on
## the edge (`edge` px from `c`, a square or a circle), times `ring`.
func mark_point(world: Vector3, c: Vector2, edge: float, square: bool, ring := 1.0) -> Vector2:
	var d := direction_to(world)
	var reach := edge / maxf(absf(d.x), absf(d.y)) if square else edge
	return c + d * reach * ring


## mark_point() on this minimap (tests).
func minimap_point(world: Vector3, ring := 1.0) -> Vector2:
	return mark_point(world, size * 0.5, size.x * 0.5 - 9.0, true, ring)


static func _clamped(p: Vector2, clip: Rect2) -> Vector2:
	return p.clamp(clip.position, clip.end)


## The player arrow at `c` facing `yaw` and its faint view cone (`side` =
## the scale: the cone's length is CONE_LENGTH of it).
func draw_player(ci: CanvasItem, c: Vector2, yaw: float, side: float) -> void:
	var f := Vector2(sin(yaw), -cos(yaw))
	var half := deg_to_rad(Cfg.CONE_ANGLE * 0.5)
	var length := side * Cfg.CONE_LENGTH
	_cone[0] = c
	for i in 9:
		_cone[i + 1] = c + f.rotated(-half + half * 2.0 * i / 8.0) * length
	ci.draw_colored_polygon(_cone, Cfg.COLOR_CONE)
	var p := Vector2(-f.y, f.x)
	var r := Cfg.ARROW
	_quad[0] = c + f * r * 1.3
	_quad[1] = c - f * r * 0.8 + p * r * 0.9
	_quad[2] = c - f * r * 0.35
	_quad[3] = c - f * r * 0.8 - p * r * 0.9
	_quad[4] = _quad[0]
	ci.draw_colored_polygon(_quad4(), Cfg.COLOR_PLAYER)
	ci.draw_polyline(_quad, Color.BLACK, 1.5, true)


# The first 4 points of _quad (a closed outline needs the 5th) without a new array.
func _quad4() -> PackedVector2Array:
	for i in 4:
		_quad_fill[i] = _quad[i]
	return _quad_fill
