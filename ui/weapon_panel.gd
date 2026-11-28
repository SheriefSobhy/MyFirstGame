extends Control
## The weapon slots at the bottom centre of the HUD: the gun in hand (its
## silhouette; hud.tscn's WeaponLabel and AmmoLabel sit on top of this) and a
## smaller slot with the gun SWITCH would change to, with its ammo. Only
## drawn, never touched: the controls are unchanged.

const Weapons := preload("res://weapon_stats.gd")
const SIZE := Vector2(400, 78)
const SPLIT := 292.0                     # x where the next-weapon slot starts
const BACK := Color(0.04, 0.05, 0.06, 0.5)
const EDGE := Color(1, 1, 1, 0.16)
const ACCENT := Color(1.0, 0.8, 0.35, 0.95)
## Icons are 256 px = 1.2 m wide (tools/make_weapon_icons.gd).
const ICON_MAIN := Vector2(160, 60)
## Handguns are drawn this much bigger (to scale they were a few pixels).
const HANDGUN_ZOOM := 2.0
const ICON_NEXT := Vector2(92, 34.5)

var player: Node

static var _icons := {}

var _state := []     # what was drawn last: [index, next, next ammo]


func _init() -> void:
	name = "WeaponPanel"
	mouse_filter = MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -SIZE.x * 0.5
	offset_right = SIZE.x * 0.5
	offset_top = -SIZE.y - 10.0
	offset_bottom = -10.0


static func icon(view_model: String) -> Texture2D:
	if not _icons.has(view_model):
		_icons[view_model] = load("res://ui/weapon_icons/%s.png" % view_model)
	return _icons[view_model]


## The next owned weapon after the one in hand (-1: there is only one).
func next_index() -> int:
	for step in range(1, Weapons.LIST.size()):
		var i := (player.weapon_index + step) % Weapons.LIST.size() as int
		if player.has_weapon(i):
			return i
	return -1


func _process(_delta: float) -> void:
	if player == null:
		return
	var n := next_index()
	var state := [player.weapon_index, n, player._mag[n] + player._reserve[n] * 1000 if n >= 0 else 0]
	if state != _state:
		_state = state
		queue_redraw()


func _draw() -> void:
	if player == null:
		return
	draw_rect(Rect2(0, 0, SPLIT - 4, SIZE.y), BACK)
	draw_rect(Rect2(0, SIZE.y - 3, SPLIT - 4, 3), ACCENT)
	draw_rect(Rect2(0, 0, SPLIT - 4, SIZE.y), EDGE, false, 1.0)
	var w: Dictionary = player.current_weapon()
	_draw_gun(w, Vector2(86, 48), ICON_MAIN, Color.WHITE)
	var n := next_index()
	if n < 0:
		return
	var slot := Rect2(SPLIT, 14, SIZE.x - SPLIT, SIZE.y - 14)
	draw_rect(slot, Color(BACK, 0.36))
	draw_rect(slot, EDGE, false, 1.0)
	var other: Dictionary = Weapons.LIST[n]
	_draw_gun(other, slot.position + Vector2(slot.size.x * 0.5, 21), ICON_NEXT, Color(1, 1, 1, 0.65))
	var reserve: int = player._reserve[n]
	draw_string(get_theme_default_font(), slot.position + Vector2(0, slot.size.y - 8),
			"%d / %s" % [player._mag[n], "∞" if reserve < 0 else str(reserve)],
			HORIZONTAL_ALIGNMENT_CENTER, slot.size.x, 15, Color(1, 1, 1, 0.75))


func _draw_gun(w: Dictionary, centre: Vector2, size: Vector2, tint: Color) -> void:
	if w.hold in ["handgun", "pistol"]:
		size *= HANDGUN_ZOOM
	draw_texture_rect(icon(w.view_model), Rect2(centre - size * 0.5, size), false, tint)
