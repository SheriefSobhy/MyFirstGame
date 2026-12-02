extends Node
## The soldiers' team brain (Combat waves and missions; made by
## soldiers_mode.gd). Numbers: soldiers_config.gd "Team knowledge",
## "Exposure", "Stationary player", "Anti-camping".
##
## Team knowledge: a soldier's death, or a player gunshot any soldier hears
## (report_player), gives EVERY soldier on the map a rough player position
## (INTEL_ERROR m off): unaware / searching soldiers go into combat. Danger
## zones (where soldiers fell or took heavy fire) are shared map-wide
## (share_danger; late arrivals get the ones still running). The team's
## estimate feeds exposure_map.gd: soldiers keep off routes in sight.
##
## Hold and push: a soldier whose only way on is in sight holds at the last
## hidden spot before it (tactical_soldier.gd "hold"), peeking out to
## return fire. The holders push together (push_left) once HOLD_MIN s have
## passed with 2+ holding, a flanker got a shot at the player, or HOLD_MAX s.
## Holders (and, when camping, everyone) throw grenades at the player: one
## every GRENADE_COOLDOWN s for the whole team.
##
## Camping: within CAMP_RADIUS m of one spot for CAMP_TIME s while killing
## CAMP_KILLS soldiers from there = one "suppress" role, the rest "flank"
## (cover off the line the kills came from). Moving away resets it.
##
## Stationary player: standing still and firing raises the soldiers' hit
## chance over STILL_RAMP s (still_bonus); moving resets it.

const Cfg := preload("res://soldiers/soldiers_config.gd")

## The soldiers' mode (soldiers_mode.gd or mission_mode.gd).
var mode: Node
## The spot the player keeps to (INF = not measured yet).
var anchor := Vector3.INF
## Seconds the player has stayed within CAMP_RADIUS of the anchor.
var camp_time := 0.0
## Soldiers the player killed from there.
var kills := 0
## True while escalating.
var active := false
## Times camping was detected, grenades thrown, team pushes (tests, debug).
var escalations := 0
var grenades_thrown := 0
var pushes := 0
var intel_reports := 0
## Seconds until a grenade may be thrown (shared by every soldier).
var grenade_wait := 0.0
## Danger zones every soldier knows: {pos, left}.
var zones: Array[Dictionary] = []
## Seconds the player has stood still while firing (still_bonus).
var still_time := 0.0
var _kill_dirs: Array[Vector3] = []
var _tick := 0.0
var _suppressor: Node = null
var _intel := Vector3.INF
var _intel_age := 99.0
var _intel_wait := 0.0
var _since_fired := 99.0
var _push_cooldown := 0.0
var _flank_shot := 99.0   # s since a soldier off the holders' line shot at the player
var _debug: Label
var _debug_rings: Array[MeshInstance3D] = []


func _ready() -> void:
	if mode and mode.player:
		mode.player.fired.connect(func() -> void: _since_fired = 0.0)


func _physics_process(delta: float) -> void:
	grenade_wait -= delta
	_intel_age += delta
	_intel_wait -= delta
	_since_fired += delta
	_push_cooldown -= delta
	_flank_shot += delta
	_age_zones(delta)
	var player: Node3D = mode.player if mode else null
	if player == null or player.is_dead:
		return
	_update_still(player, delta)
	var p := player.global_position
	if anchor == Vector3.INF or _flat(p, anchor) > Cfg.CAMP_RADIUS:
		reset(p)
	else:
		camp_time += delta
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = Cfg.CAMP_TICK
	if not active and camp_time >= Cfg.CAMP_TIME and kills >= Cfg.CAMP_KILLS:
		_start()
	if active:
		_assign_roles()
	_update_holds()
	if grenade_wait <= 0.0:
		_try_grenade(p)


func _process(_delta: float) -> void:
	_update_debug()


## The player left the spot (or a new match): counting starts again at `pos`.
func reset(pos: Vector3) -> void:
	anchor = pos
	camp_time = 0.0
	kills = 0
	_kill_dirs.clear()
	if active:
		active = false
		_suppressor = null
		for s: Node in _soldiers():
			s.set_role("")


## A soldier died (soldiers_mode.gd): counts if the player killed it while
## at the spot; the whole team learns roughly where the player is.
func on_kill(soldier: Node3D) -> void:
	if mode == null or mode.player == null:
		return
	if soldier.get("killed_by_player"):
		report_player(mode.player.global_position, true)
	if not soldier.get("killed_by_player") or anchor == Vector3.INF:
		return
	if _flat(mode.player.global_position, anchor) > Cfg.CAMP_RADIUS:
		return
	kills += 1
	var d := soldier.global_position - anchor
	d.y = 0.0
	if d.length_squared() > 0.01:
		_kill_dirs.append(d.normalized())


## Forgets everything the team knows (tests: a clean start for each case).
func reset_team() -> void:
	reset(mode.player.global_position if mode and mode.player else Vector3.INF)
	zones.clear()
	_intel = Vector3.INF
	_intel_age = 99.0
	_intel_wait = 0.0
	still_time = 0.0
	grenade_wait = 0.0
	_push_cooldown = 0.0
	_flank_shot = 99.0
	var e: Node = mode.get("exposure") if mode else null
	if e:
		e.source = Vector3.INF
		e.exposed_count = 0


## The (flat, unit) direction from the spot the kills came from; ZERO if
## they came from all round.
func threat_axis() -> Vector3:
	var sum := Vector3.ZERO
	for d in _kill_dirs:
		sum += d
	return sum.normalized() if sum.length() > 0.3 else Vector3.ZERO


func is_camping() -> bool:
	return active


# --- Team knowledge -------------------------------------------------------------------

## The player is about at `pos` (a gunshot heard, a soldier killed): every
## soldier gets a position INTEL_ERROR m off (at most every INTEL_INTERVAL s
## unless `force`).
func report_player(pos: Vector3, force := false) -> void:
	if _intel_wait > 0.0 and not force:
		return
	_intel_wait = Cfg.INTEL_INTERVAL
	# Off by up to INTEL_ERROR m, but not through a wall (same room / alley).
	var a := randf() * TAU
	var approx := pos + Vector3(cos(a), 0.0, sin(a)) * randf() * Cfg.INTEL_ERROR
	if mode and mode.is_inside_tree():
		var ex: Array[RID] = []
		if mode.player:
			ex.append(mode.player.get_rid())
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP, approx + Vector3.UP, 1, ex)
		var hit: Dictionary = mode.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			approx = pos.lerp(approx, 0.5 * pos.distance_to(hit.position - Vector3.UP) / maxf(pos.distance_to(approx), 0.01))
		if mode.has_method("navmesh_ready") and mode.navmesh_ready():
			var snapped := NavigationServer3D.map_get_closest_point(mode.get_world_3d().navigation_map, approx)
			if snapped.distance_to(approx) < 1.0:
				approx = snapped
	_intel = approx
	_intel_age = 0.0
	intel_reports += 1
	for s: Node in _soldiers():
		s.team_report(approx)


## The team's estimate of the player's position (INF = none, or older than
## INTEL_MEMORY s and the player has moved away from it since).
func intel_position() -> Vector3:
	if _intel == Vector3.INF:
		return Vector3.INF
	if _intel_age <= Cfg.INTEL_MEMORY:
		return _intel
	# Older: still good while the player hasn't left that spot (a camper).
	var p: Node3D = mode.player if mode else null
	if p and _flat(p.global_position, _intel) <= Cfg.CAMP_RADIUS + Cfg.INTEL_ERROR:
		return _intel
	return Vector3.INF


## Every soldier marks a danger zone at `pos` (remembered for late arrivals).
func share_danger(pos: Vector3) -> void:
	var known := false
	for z: Dictionary in zones:
		if _flat(z.pos, pos) < Cfg.DANGER_RADIUS * 0.5:
			z.left = Cfg.DANGER_TIME
			known = true
	if not known:
		zones.append({"pos": pos, "left": Cfg.DANGER_TIME})
		if zones.size() > Cfg.DANGER_MAX:
			zones.pop_front()
	for s: Node in _soldiers():
		s.mark_danger(pos)


func _age_zones(delta: float) -> void:
	if zones.is_empty():
		return
	for z: Dictionary in zones:
		z.left -= delta
	zones = zones.filter(func(z: Dictionary) -> bool: return z.left > 0.0)


## A soldier entering the fight learns the zones still running.
## ... and, while the team knows roughly where the player is, comes in
## already in combat (not sweeping into them unaware).
func brief(soldier: Node) -> void:
	for z: Dictionary in zones:
		soldier.mark_danger(z.pos, z.left)
	if intel_position() != Vector3.INF and soldier.flee_to == Vector3.INF:
		soldier.alert = true


# --- Stationary player ------------------------------------------------------------------

func _update_still(player: Node3D, delta: float) -> void:
	var v: Vector3 = player.velocity
	var speed := Vector2(v.x, v.z).length()
	if speed > Cfg.STILL_RESET:
		still_time = 0.0
	elif speed < Cfg.STILL_SPEED and _since_fired <= Cfg.STILL_FIRE:
		var aiming: bool = player.has_method("is_aiming") and player.is_aiming()
		still_time += delta * (Cfg.STILL_AIM_RATE if aiming else 1.0)
	else:
		still_time = maxf(still_time - delta, 0.0)


## 0..1: how far the stationary-player accuracy bonus has built up.
func still_bonus() -> float:
	return clampf(still_time / Cfg.STILL_RAMP, 0.0, 1.0)


# --- Hold and push ----------------------------------------------------------------------

## A soldier fired at the player (tactical_soldier.gd): a shot from off the
## holders' line counts as a flanker in position.
func on_soldier_fired(soldier: Node3D) -> void:
	var holders := _soldiers().filter(func(s: Node) -> bool: return s.holding)
	if holders.is_empty() or soldier.holding or mode.player == null:
		return
	var p: Vector3 = mode.player.global_position
	var line := Vector3.ZERO
	for h: Node3D in holders:
		line += (h.global_position - p).normalized()
	line.y = 0.0
	var to := soldier.global_position - p
	to.y = 0.0
	if line.length() < 0.1 or line.normalized().dot(to.normalized()) < cos(deg_to_rad(Cfg.FLANK_ANGLE)):
		_flank_shot = 0.0


func _update_holds() -> void:
	if _push_cooldown > 0.0:
		return
	var all := _soldiers()
	var holders := all.filter(func(s: Node) -> bool: return s.holding and s.state != s.State.DEAD)
	if holders.is_empty():
		return
	var longest := 0.0
	var ready := 0
	for h: Node in holders:
		longest = maxf(longest, h.hold_time)
		if h.hold_time >= Cfg.HOLD_MIN:
			ready += 1
	var fighting := all.filter(func(s: Node) -> bool: return s.awareness == s.Aware.COMBAT)
	var go := (ready >= 2) or _flank_shot <= Cfg.FLANK_ENGAGED or longest >= Cfg.HOLD_MAX
	# Only one soldier left in the fight: it waits the whole HOLD_MAX.
	if fighting.size() < 2 and longest < Cfg.HOLD_MAX:
		go = false
	if not go:
		return
	pushes += 1
	_push_cooldown = Cfg.PUSH_TIME + Cfg.PUSH_COOLDOWN
	for s: Node in fighting:
		if s.holding or s.hold_time > 0.0 or s.role != "suppress":
			s.start_push(Cfg.PUSH_TIME)


# --- Camping roles and grenades ---------------------------------------------------------

func _start() -> void:
	active = true
	escalations += 1
	_suppressor = null
	grenade_wait = maxf(grenade_wait, randf_range(Cfg.GRENADE_FIRST.x, Cfg.GRENADE_FIRST.y))
	_assign_roles()


# Living soldiers.
func _soldiers() -> Array:
	var list: Array = []
	for e in get_tree().get_nodes_in_group("hears_noise"):
		if e.has_method("set_role") and e.state != e.State.DEAD:
			list.append(e)
	return list


# Soldiers that can take a role: in combat, not on a mission errand (a
# Defend pusher, the fleeing Commander).
func _fighters() -> Array:
	return _soldiers().filter(func(s: Node) -> bool:
		return s.awareness == s.Aware.COMBAT and s.push_spot == Vector3.INF and s.flee_to == Vector3.INF)


# One suppressor (the one most in front, along the line the kills came
# from), the rest flank.
func _assign_roles() -> void:
	var fighters := _fighters()
	if fighters.is_empty():
		return
	var axis := threat_axis()
	if not (is_instance_valid(_suppressor) and _suppressor in fighters):
		_suppressor = null
		var best := -INF
		for s: Node3D in fighters:
			var to := s.global_position - anchor
			to.y = 0.0
			var score := (axis.dot(to.normalized()) if axis != Vector3.ZERO else 0.0) * 10.0 - to.length() * 0.1
			if score > best:
				best = score
				_suppressor = s
	for s: Node in fighters:
		s.set_role("suppress" if s == _suppressor else "flank", axis, anchor)


# The nearest soldier with a throw at the player: anyone while camping,
# else holders only (the way on is in sight).
func _try_grenade(target: Vector3) -> void:
	var best: Node3D = null
	var best_d := INF
	for s: Node3D in _fighters():
		if not active and not s.holding:
			continue
		if not s.can_throw_at(target):
			continue
		var d := _flat(s.global_position, target) + (50.0 if s == _suppressor else 0.0)
		if d < best_d:
			best_d = d
			best = s
	if best and best.throw_grenade(target):
		grenades_thrown += 1
		grenade_wait = Cfg.GRENADE_COOLDOWN


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Debug view (Settings > Debug: AI view) ---------------------------------------------

func _update_debug() -> void:
	var on := Settings.debug_ai
	if not on:
		if _debug:
			_debug.visible = false
		for r in _debug_rings:
			r.visible = false
		return
	if _debug == null and mode and mode.get("hud"):
		_debug = Label.new()
		_debug.name = "AIDebug"
		_debug.position = Vector2(12, 150)
		_debug.add_theme_font_size_override("font_size", 15)
		_debug.add_theme_color_override("font_outline_color", Color.BLACK)
		_debug.add_theme_constant_override("outline_size", 5)
		_debug.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mode.hud.add_child(_debug)
	if _debug == null:
		return
	_debug.visible = true
	var holders := _soldiers().filter(func(s: Node) -> bool: return s.holding).size()
	var exposure: Node = mode.get("exposure")
	_debug.text = "\n".join([
		"camp %.0f/%.0fs  kills %d/%d  %s" % [camp_time, Cfg.CAMP_TIME, kills, Cfg.CAMP_KILLS, "CAMPING" if active else ""],
		"still bonus %d%%" % roundi(still_bonus() * 100.0),
		"intel %s" % ("%.0fs old" % _intel_age if intel_position() != Vector3.INF else "none"),
		"danger zones %d   holders %d   pushes %d" % [zones.size(), holders, pushes],
		"grenade in %.0fs   thrown %d" % [maxf(grenade_wait, 0.0), grenades_thrown],
		"exposed cells %d" % (exposure.exposed_count if exposure else 0),
	])
	# A red ring on the ground per danger zone.
	while _debug_rings.size() < zones.size():
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = Cfg.DANGER_RADIUS - 0.08
		torus.outer_radius = Cfg.DANGER_RADIUS
		torus.rings = 48
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1, 0.1, 0.05)
		torus.material = m
		ring.mesh = torus
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
		_debug_rings.append(ring)
	for i in _debug_rings.size():
		var r := _debug_rings[i]
		r.visible = i < zones.size()
		if r.visible:
			r.global_position = zones[i].pos + Vector3.UP * 0.05
