extends Node
## Safe area for the HUD (autoload `SafeArea`): the part of the screen that is
## not under a notch, camera hole, rounded corner or gesture bar, plus the
## player's "HUD edge margin" (Settings, for curved edges).
##
## Everything is in viewport units (the 1280x720-based canvas, wider on tall
## phones), so it lines up with Control offsets. `insets` = (left, top, right,
## bottom) distances from the screen edges, `rect()` = what is left.
##
## UI roots call `watch(root)`: each direct child Control gets its anchored
## offsets shifted by the insets (a left-anchored element moves right by the
## left inset, a right-anchored one left by the right inset, a centred one to
## the middle of the safe area), re-done whenever the insets change (rotation,
## notch on the other side, the slider) and for children added later.
##  - A full-rect Control (a menu / overlay with its own Dim) is not shrunk:
##    its children are handled instead, so the dim still covers the screen.
##    Full-rect ColorRect / TextureRect (flashes, vignettes) are left alone,
##    and so is anything with the meta "safe_ignore" (the crosshair: it must
##    stay on the screen centre). Meta "safe_shrink" shrinks a full-rect
##    Control itself (the touch controls: their positions are measured from
##    the safe area edges, so Customize Controls layouts follow it).
## Settings > Debug: "Simulate notch" fakes a notch on one side (PC, phones
## without one). Tests may set `override` (a Vector4 of insets).

signal changed

const MAX_EDGE_MARGIN := 0.05       # of the screen: Settings.hud_edge_margin
const SIM_SIDE := 0.06              # fake notch side, share of the width
const SIM_BOTTOM := 0.03            # fake gesture bar, share of the height
## Room kept free in the top-left corner (viewport units). The minimap itself
## is top right, under the pause button (ui/minimap_config.gd).
const MINIMAP_SIZE := 190.0
const MINIMAP_GAP := 16.0
const PAUSE_BUTTON_SPACE := 106.0   # the pause / train button in the top right
const MinimapCfg := preload("res://ui/minimap_config.gd")

## Left, top, right, bottom (viewport units), the slider included.
var insets := Vector4.ZERO
## Tests: fixed raw insets (Vector4) instead of the device / simulation.
var override: Variant = null

var _roots: Array = []
var _key := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.changed.connect(refresh)
	refresh()


func _process(_delta: float) -> void:
	if _compute_key() != _key:
		refresh()


## The usable screen area, viewport coordinates.
func rect() -> Rect2:
	var vp := _viewport_size()
	return Rect2(insets.x, insets.y, maxf(vp.x - insets.x - insets.z, 1.0), maxf(vp.y - insets.y - insets.w, 1.0))


## right = true: the minimap (top right, under the pause button, at the
## Settings size). right = false: the top-left corner kept free. Inside the
## safe area.
func minimap_rect(right: bool) -> Rect2:
	var r := rect()
	if right:
		var side := MinimapCfg.size_px(Settings.minimap_size)
		return Rect2(Vector2(r.end.x - MinimapCfg.RIGHT - side, r.position.y + MinimapCfg.TOP), Vector2(side, side))
	return Rect2(r.position + Vector2(MINIMAP_GAP, MINIMAP_GAP), Vector2(MINIMAP_SIZE, MINIMAP_SIZE))


func _viewport_size() -> Vector2:
	return get_tree().root.get_visible_rect().size


func _compute_key() -> String:
	return "%s|%s|%s|%s|%s" % [_viewport_size(), str(_raw_insets()), Settings.hud_edge_margin,
			Settings.debug_notch, DisplayServer.window_get_size()]


# Raw insets in viewport units, before the slider.
func _raw_insets() -> Vector4:
	var vp := _viewport_size()
	if override != null:
		return override
	if Settings.debug_notch == "left":
		return Vector4(vp.x * SIM_SIDE, 0.0, 0.0, vp.y * SIM_BOTTOM)
	if Settings.debug_notch == "right":
		return Vector4(0.0, 0.0, vp.x * SIM_SIDE, vp.y * SIM_BOTTOM)
	return _device_insets(vp)


# The phone's own safe area (landscape: the notch is a side inset). A PC window
# isn't the whole screen, so only mobile devices report one.
func _device_insets(vp: Vector2) -> Vector4:
	if not OS.has_feature("mobile"):
		return Vector4.ZERO
	var screen := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	var sa := DisplayServer.get_display_safe_area()
	if screen.x <= 0 or screen.y <= 0 or sa.size.x <= 0 or sa.size.y <= 0:
		return Vector4.ZERO
	var k := vp.x / float(screen.x)
	return Vector4(maxf(sa.position.x, 0), maxf(sa.position.y, 0),
			maxf(screen.x - sa.end.x, 0), maxf(screen.y - sa.end.y, 0)) * k


## Recomputes the insets and re-applies them (call after changing `override`).
func refresh() -> void:
	_key = _compute_key()
	var vp := _viewport_size()
	var m := clampf(Settings.hud_edge_margin, 0.0, MAX_EDGE_MARGIN)
	insets = _raw_insets() + Vector4(m * vp.x, m * vp.y, m * vp.x, m * vp.y)
	for root: Variant in _roots.duplicate():
		if is_instance_valid(root):
			_apply_children(root)
		else:
			_roots.erase(root)
	changed.emit()


## Keeps the direct children of `root` (a Control or the HUD CanvasLayer)
## inside the safe area.
func watch(root: Node) -> void:
	if root.has_meta("_sa_watched"):
		return
	root.set_meta("_sa_watched", true)
	_roots.append(root)
	root.child_entered_tree.connect(func(child: Node) -> void:
		if child is Control:
			_handle.call_deferred(child, 0))
	_apply_children.call_deferred(root)


func _apply_children(root: Node) -> void:
	if not is_instance_valid(root):
		return
	for child in root.get_children():
		if child is Control:
			_handle(child, 0)


func _is_full_rect(c: Control) -> bool:
	return c.anchor_left == 0.0 and c.anchor_top == 0.0 and c.anchor_right == 1.0 and c.anchor_bottom == 1.0


func _handle(c: Control, depth: int) -> void:
	if not is_instance_valid(c) or c.has_meta("safe_ignore") or depth > 4:
		return
	if _is_full_rect(c) and not c.has_meta("safe_shrink") and not c is Container:
		if c is ColorRect or c is TextureRect:
			return
		# An overlay / menu: its children are the elements.
		if not c.has_meta("_sa_watched"):
			c.set_meta("_sa_watched", true)
			c.child_entered_tree.connect(func(child: Node) -> void:
				if child is Control:
					_handle.call_deferred(child, depth + 1))
		for child in c.get_children():
			if child is Control:
				_handle(child, depth + 1)
		return
	shift(c)


## Moves `c` by the insets according to its anchors (remembers where the
## scene put it, so a script that moves it later is respected).
func shift(c: Control) -> void:
	var cur := [c.offset_left, c.offset_top, c.offset_right, c.offset_bottom]
	var base: Array = cur
	var state: Variant = c.get_meta("_sa") if c.has_meta("_sa") else null
	if state != null and state.applied == cur:
		base = state.base
	var ins := insets
	var sh := [lerpf(ins.x, -ins.z, c.anchor_left), lerpf(ins.y, -ins.w, c.anchor_top),
			lerpf(ins.x, -ins.z, c.anchor_right), lerpf(ins.y, -ins.w, c.anchor_bottom)]
	# Grow side first so the size never dips below the minimum while moving.
	if sh[0] > 0.0:
		c.offset_right = base[2] + sh[2]
		c.offset_left = base[0] + sh[0]
	else:
		c.offset_left = base[0] + sh[0]
		c.offset_right = base[2] + sh[2]
	if sh[1] > 0.0:
		c.offset_bottom = base[3] + sh[3]
		c.offset_top = base[1] + sh[1]
	else:
		c.offset_top = base[1] + sh[1]
		c.offset_bottom = base[3] + sh[3]
	c.set_meta("_sa", {"base": base, "applied": [c.offset_left, c.offset_top, c.offset_right, c.offset_bottom]})
