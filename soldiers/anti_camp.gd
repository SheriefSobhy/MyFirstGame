extends Node
## Anti-camping (Combat waves and missions; made by soldiers_mode.gd).
## A player who stays within CAMP_RADIUS m of one spot for CAMP_TIME s while
## killing CAMP_KILLS soldiers or more from there is camping; then:
##  - one soldier in combat "suppresses" (tactical_soldier.gd role
##    "suppress": stays at its cover and keeps firing bursts at the spot),
##  - the others "flank" (cover off to the side of / behind the line the
##    kills came from, reached round the danger zones of the fallen),
##  - a soldier in range throws a grenade at the spot (the HUD warns), at
##    most one every GRENADE_COOLDOWN s for all of them together.
## Moving away from the spot ends it (roles cleared, counting starts again).
## Numbers: soldiers_config.gd "Anti-camping".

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
## Times camping was detected, grenades thrown (tests, the demo report).
var escalations := 0
var grenades_thrown := 0
## Seconds until a grenade may be thrown (shared by every soldier).
var grenade_wait := 0.0
var _kill_dirs: Array[Vector3] = []
var _tick := 0.0
var _suppressor: Node = null


func _physics_process(delta: float) -> void:
	grenade_wait -= delta
	var player: Node3D = mode.player if mode else null
	if player == null or player.is_dead:
		return
	var p := player.global_position
	if anchor == Vector3.INF or _flat(p, anchor) > Cfg.CAMP_RADIUS:
		reset(p)
		return
	camp_time += delta
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = Cfg.CAMP_TICK
	if not active:
		if camp_time >= Cfg.CAMP_TIME and kills >= Cfg.CAMP_KILLS:
			_start()
		return
	_assign_roles()
	if grenade_wait <= 0.0:
		_try_grenade(p)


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
## at the spot.
func on_kill(soldier: Node3D) -> void:
	if not soldier.get("killed_by_player") or anchor == Vector3.INF or mode == null or mode.player == null:
		return
	if _flat(mode.player.global_position, anchor) > Cfg.CAMP_RADIUS:
		return
	kills += 1
	var d := soldier.global_position - anchor
	d.y = 0.0
	if d.length_squared() > 0.01:
		_kill_dirs.append(d.normalized())


## The (flat, unit) direction from the spot the kills came from; ZERO if
## they came from all round.
func threat_axis() -> Vector3:
	var sum := Vector3.ZERO
	for d in _kill_dirs:
		sum += d
	return sum.normalized() if sum.length() > 0.3 else Vector3.ZERO


func is_camping() -> bool:
	return active


func _start() -> void:
	active = true
	escalations += 1
	_suppressor = null
	grenade_wait = maxf(grenade_wait, randf_range(Cfg.GRENADE_FIRST.x, Cfg.GRENADE_FIRST.y))
	_assign_roles()


# Soldiers that can take a role: alive, in combat, not on a mission errand
# (a Defend pusher, the fleeing Commander).
func _soldiers() -> Array:
	var list: Array = []
	for e in get_tree().get_nodes_in_group("hears_noise"):
		if e.has_method("set_role") and e.state != e.State.DEAD:
			list.append(e)
	return list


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


# The nearest soldier in range with a throw at the spot (not the suppressor
# if another can).
func _try_grenade(target: Vector3) -> void:
	var best: Node3D = null
	var best_d := INF
	for s: Node3D in _fighters():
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
