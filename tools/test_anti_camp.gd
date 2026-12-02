extends SceneTree
## Anti-camping in Combat (soldiers/anti_camp.gd, tactical_soldier.gd "Danger
## zones" / "Squads", soldiers_mode.gd entrances) on all 3 maps:
##   godot --headless --path . --script res://tools/test_anti_camp.gd [-- --map town]
## Prints PASS/FAIL per check and exits with code 1 if anything failed.
##
##  - danger zones: a death marks a zone for the soldiers within radio
##    range only; it expires; crossing it costs more; no cover inside it; a
##    soldier walks round it (detour) to its cover
##  - camping: staying put while killing = escalation (one suppressor, the
##    rest flank off the kill line), a grenade lands at the spot (HUD
##    warning, hurts the player), at most one per GRENADE_COOLDOWN s;
##    moving away resets it
##  - spawns: squads come in at several entrances per wave, never in sight
##    or closer than SPAWN_MIN_DISTANCE, sometimes (not mostly) behind, and
##    the entrances change from wave to wave
##  - squads: spawn side by side, cover apart, mission soldiers get paired,
##    a soldier waits at a doorway until a mate covers it

const Cfg := preload("res://soldiers/soldiers_config.gd")
const Maps := preload("res://maps.gd")
const Progression := preload("res://progression_config.gd")
var Tactical: GDScript

var failures := 0
var main: Node
var player: Node
var map_id := ""
var _backup := {}


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + ("[%s] " % map_id if map_id != "" else "") + what)
	if not ok:
		failures += 1


func frames(n: int) -> void:
	for i in n:
		await physics_frame
		await process_frame


func _run() -> void:
	Tactical = load("res://soldiers/tactical_soldier.gd")
	_backup_saves()
	root.get_node("Progress").xp = Progression.xp_for_level(15)
	var only := ""
	var args := OS.get_cmdline_user_args()
	if args.has("--map"):
		only = args[args.find("--map") + 1]
	for m: Dictionary in Maps.LIST:
		if only != "" and m.id != only:
			continue
		map_id = m.id
		if not args.has("alley"):
			if not await _load(m.id):
				continue
			await _test_spawns()
			await _test_squads()
			await _test_danger()
			await _test_choke()
			await _test_camping()
		if m.id == "yard" and await _load(m.id):
			await _test_alley_camp()
	map_id = ""
	_restore_saves()
	print("\n%s: %d failure(s)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)


func _load(id: String) -> bool:
	change_scene_to_file(Maps.for_mode(id, Maps.COMBAT).scene)
	main = null
	for i in 1800:
		await frames(1)
		if current_scene and current_scene.name == "Main" and current_scene.has_method("navmesh_ready") \
				and current_scene.navmesh_ready():
			main = current_scene
			break
	check(main != null and main.anti_camp != null, "the Combat map loads with the anti-camping controller")
	if main == null:
		return false
	player = main.player
	player.invincible = true
	main.revives_left = 0
	return true


func _soldiers() -> Array:
	return main.enemies.get_children().filter(func(e: Node) -> bool: return e.state != e.State.DEAD)


func _region() -> RID:
	return main.nav_region(1).get_rid()


func _snap(p: Vector3) -> Vector3:
	return NavigationServer3D.region_get_closest_point(_region(), p)


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _path(a: Vector3, b: Vector3) -> PackedVector3Array:
	return NavigationServer3D.map_get_path(main.get_world_3d().navigation_map, a, b, true, 1)


func _path_len(p: PackedVector3Array) -> float:
	var l := 0.0
	for i in range(1, p.size()):
		l += p[i - 1].distance_to(p[i])
	return l


# Navmesh points over the map (from its cover points' area, 2 m grid).
func _grid() -> Array[Vector3]:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c: Dictionary in main.get_cover_points():
		lo = Vector2(minf(lo.x, c.pos.x), minf(lo.y, c.pos.z))
		hi = Vector2(maxf(hi.x, c.pos.x), maxf(hi.y, c.pos.z))
	var list: Array[Vector3] = []
	var x := lo.x
	while x <= hi.x:
		var z := lo.y
		while z <= hi.y:
			var want := Vector3(x, 0.0, z)
			var p := _snap(want)
			if _flat(p, want) < 0.2:
				list.append(p)
			z += 2.0
		x += 2.0
	return list


# Moves the player (on the floor, still).
func _put_player(p: Vector3) -> void:
	player.global_position = p + Vector3.UP * 0.1
	player.velocity = Vector3.ZERO
	await frames(3)


# A pooled soldier at `pos`, in combat or not, in squad `squad`.
func _add_soldier(pos: Vector3, squad: int, combat: bool) -> Node:
	var s: Node = main.soldier_pool.take()
	s.kind = "soldier"
	s.alert = combat
	s.squad_id = squad
	s.killed_by_player = false  # test kills: the team learns nothing from them
	s.position = pos + Vector3.UP * 0.1
	main.enemies.add_child(s)
	main._alive += 1
	return s


# Every soldier gone (killed by the test, not by the player: no rewards).
func _clear() -> void:
	main._to_spawn = 0
	main._squad_left = 0
	main.spawn_timer.stop()
	for s: Node in _soldiers():
		s.killed_by_player = false
		s.no_reward = true
		s.take_damage(100)
	for i in 600:
		await frames(1)
		if main.enemies.get_child_count() == 0:
			break


# --- Spawns ----------------------------------------------------------------------

func _test_spawns() -> void:
	for i in 1800:
		await frames(1)
		if _soldiers().size() >= 3:
			break
	var log: Array = main.squad_log
	check(not log.is_empty() and log[0].wave == 1 and log[0].positions.size() >= 2,
			"wave 1 comes in as a squad (%s)" % [log.map(func(e: Dictionary) -> int: return e.positions.size())])
	var gaps_ok := true
	var gaps: Array = []
	for e: Dictionary in log:
		var pos: Array = e.positions
		for a in pos.size():
			for b in range(a + 1, pos.size()):
				var d: float = _flat(pos[a], pos[b])
				gaps.append(snappedf(d, 0.1))
				gaps_ok = gaps_ok and d >= 1.5 and d <= 12.0
	check(gaps_ok, "squad mates spawn side by side, 1.5-12 m apart (%s)" % [gaps])
	var entrances: Array = main.entrances
	check(entrances.size() >= 4, "the map has several entrances (%d)" % entrances.size())
	# Squads of a few waves, the player at different spots and facing different ways.
	var grid := _grid()
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var multi := 0
	var waves := 0
	var changed := 0
	var picks := 0
	var unsafe := 0
	var behind := 0
	var behind_possible := 0
	var prev: Array[int] = []
	main._wave_entrances.clear()
	for w in 24:
		await _put_player(grid[(w * 37) % grid.size()])
		player.rotation.y = w * 1.3
		await frames(1)
		main._last_wave_entrances = main._wave_entrances.duplicate()
		main._wave_entrances.clear()
		var options := 0
		var any_behind := false
		for i in entrances.size():
			if main._entrance_ok(i, 1):
				options += 1
				any_behind = any_behind or main._is_behind(main._entrance_center(i))
		for sq in 3:
			var e: int = main._pick_entrance(1)
			main._wave_entrances.append(e)
			if options == 0:
				continue
			picks += 1
			if any_behind:
				behind_possible += 1
				if main._is_behind(main._entrance_center(e)):
					behind += 1
			for p: Node3D in entrances[e]:
				var q := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP * 1.6,
						p.global_position + Vector3.UP * 1.5, 1, [player.get_rid()])
				if space.intersect_ray(q).is_empty() or _flat(p.global_position, player.global_position) < Cfg.SPAWN_MIN_DISTANCE:
					unsafe += 1
		if options >= 2:
			waves += 1
			var distinct := {}
			for e: int in main._wave_entrances:
				distinct[e] = true
			if distinct.size() >= 2:
				multi += 1
			if not prev.is_empty() and main._wave_entrances != prev:
				changed += 1
		prev = main._wave_entrances.duplicate()
	print("  %d picks, %d waves with 2+ options, %d behind of %d possible" % [picks, waves, behind, behind_possible])
	check(picks > 0 and unsafe == 0, "squads never spawn in sight or closer than %.0f m (%d bad)" % [Cfg.SPAWN_MIN_DISTANCE, unsafe])
	check(waves > 0 and multi >= waves * 0.8, "a wave's squads come from several entrances (%d/%d waves)" % [multi, waves])
	check(waves > 0 and changed >= waves * 0.6, "the entrances change from wave to wave (%d)" % changed)
	check(behind_possible == 0 or (behind > 0 and behind <= behind_possible * 0.45),
			"sometimes, not mostly, from behind the player (%d/%d)" % [behind, behind_possible])


# --- Squads ------------------------------------------------------------------------

func _test_squads() -> void:
	main.anti_camp.reset_team()  # a clean start: nothing known from the cases before
	var list := _soldiers()
	var squad: int = list[0].squad_id if not list.is_empty() else 0
	var mates := list.filter(func(s: Node) -> bool: return s.squad_id == squad)
	check(squad > 0 and mates.size() >= 2 and list[0].mates().size() == mates.size() - 1, "soldiers know their squad mates")
	await _put_player(main._player_start)  # (the spawn checks moved the player all over)
	for s: Node in list:
		s.raise_alert()
	var apart := false
	var ok := true
	for i in 1800:
		await frames(1)
		var held := list.filter(func(s: Node) -> bool:
			return s.state != s.State.DEAD and not s.cover.is_empty() and s.tac == Tactical.Tac.HIDE)
		if held.size() >= 2:
			for a in held.size():
				for b in range(a + 1, held.size()):
					if held[a].squad_id == held[b].squad_id:
						var gap := _flat(held[a].cover.pos, held[b].cover.pos)
						if gap < Cfg.SQUAD_SPACING:
							print("  too close: %.1f m, %s / %s, owners %s %s" % [gap, held[a].cover.object, held[b].cover.object, held[a].cover.owner == held[a], held[b].cover.owner == held[b]])
						ok = ok and gap >= Cfg.SQUAD_SPACING
			apart = true
			break
	if not apart:
		for s: Node in list:
			print("  debug: %s %s tac %s cover %s" % [s.ai_state_name(), s.global_position.snapped(Vector3.ONE * 0.1), Tactical.Tac.keys()[s.tac], s.cover.get("object", "-")])
	check(apart and ok, "squad mates hold cover %.0f m or more apart" % Cfg.SQUAD_SPACING)
	# A mate's cover rules out the points next to it.
	var a: Node = null
	for s: Node in list:
		if s.state != s.State.DEAD and not s.cover.is_empty() and s.mates().size() > 0:
			a = s
			break
	if a:
		var b: Node = a.mates()[0]
		var near := (b._cover_candidates(false) as Array).filter(func(c: Array) -> bool:
			return _flat(c[1].pos, a.cover.pos) < Cfg.SQUAD_SPACING)
		check(near.is_empty(), "no cover candidates within %.0f m of a mate's cover" % Cfg.SQUAD_SPACING)
	await _clear()
	# Mission soldiers (no squad when they spawn) are paired.
	var grid := _grid()
	var p0: Vector3 = grid[grid.size() / 3]
	var s1 := _add_soldier(p0, 0, false)
	await frames(1)
	var s2 := _add_soldier(_snap(p0 + Vector3(3, 0, 0)), 0, false)
	await frames(1)
	check(s1.squad_id != 0 and s1.squad_id == s2.squad_id, "soldiers spawned on their own get paired")
	await _clear()


# --- Danger zones --------------------------------------------------------------------

func _test_danger() -> void:
	main.anti_camp.reset_team()  # a clean start: nothing known from the cases before
	var grid := _grid()
	# Two soldiers near each other, one far away.
	var a_pos: Vector3 = grid[0]
	var near_pos := Vector3.INF
	var far_pos := Vector3.INF
	for p in grid:
		var d := _flat(p, a_pos)
		if near_pos == Vector3.INF and d > 4.0 and d < 10.0:
			near_pos = p
		if far_pos == Vector3.INF and d > Cfg.RADIO_RANGE + 3.0:
			far_pos = p
	await _put_player(grid[grid.size() / 2])
	var victim := _add_soldier(a_pos, 0, false)
	var near := _add_soldier(near_pos, 0, false)
	var far := _add_soldier(far_pos, 0, false)
	await frames(2)
	victim.take_damage(100)
	await frames(1)
	check(near.danger_zones().size() == 1 and _flat(near.danger_zones()[0], victim.global_position) < 0.5,
			"a death marks a danger zone for a soldier nearby")
	check(far_pos != Vector3.INF and far.danger_zones().size() == 1, "... and for one across the map (shared map-wide, %.0f m away)" % _flat(far_pos, a_pos))
	check(main.anti_camp.zones.size() == 1, "the team remembers the zone for soldiers coming in later")
	near._age_danger(Cfg.DANGER_TIME + 1.0)
	check(near.danger_zones().is_empty(), "the zone is forgotten after %.0f s" % Cfg.DANGER_TIME)
	# A heavy hit marks one too.
	var hp_before: int = near.hp
	near.take_damage(1)
	near.take_damage(1)
	check(near.hp > 0 and near.danger_zones().size() == 1, "heavy fire (2 hits in %.1f s) marks a zone (hp %d)" % [Cfg.DANGER_HEAVY_WINDOW, hp_before])
	await _clear()
	# A straight way across the open with room round its middle.
	var from := Vector3.INF
	var to := Vector3.INF
	var mid := Vector3.INF
	var s := _add_soldier(grid[0], 0, true)
	await frames(2)
	s.process_mode = Node.PROCESS_MODE_DISABLED
	var tries := 0
	for p in grid:
		for q in grid:
			var d := _flat(p, q)
			if d < 14.0 or d > 20.0 or tries > 400:
				continue
			var path := _path(p, q)
			if path.is_empty() or _path_len(path) > d * 1.08:
				continue
			# Room to go round the middle?
			tries += 1
			var m := _snap((p + q) * 0.5)
			s._danger.clear()
			s._danger.append({"pos": m, "left": 45.0})
			if s._plan_detour(p, q) != Vector3.INF:
				from = p
				to = q
				mid = m
				break
		if from != Vector3.INF:
			break
	s._danger.clear()
	if from == Vector3.INF:
		check(false, "an open stretch with a way round its middle (%d tried)" % tries)
		return
	s.relocate(from)
	s.process_mode = Node.PROCESS_MODE_INHERIT
	# The player out of the way, out of sight.
	var hide_spot: Vector3 = grid[0]
	var best := 0.0
	for p in grid:
		var d := minf(_flat(p, from), _flat(p, to))
		if d > best:
			best = d
			hide_spot = p
	await _put_player(hide_spot)
	var plain: float = s.path_cost(from, to)
	s.mark_danger(mid)
	check(s.path_cost(from, to) > plain + 5.0, "a path through a danger zone costs more (%.0f > %.0f)" % [s.path_cost(from, to), plain])
	var bad := (s._cover_candidates(false) as Array).filter(func(c: Array) -> bool: return s.in_danger(c[1].pos))
	check(bad.is_empty(), "no cover point inside a danger zone is a candidate")
	var detour: Vector3 = s._plan_detour(from, to)
	check(detour != Vector3.INF and not s.in_danger(detour), "a detour waypoint outside the zone")
	# Walk there as to a cover point.
	var fake := {"pos": to, "peek": to, "normal": Vector3.RIGHT, "object": "test", "low": false,
			"eye": Cfg.EYE_HEIGHT, "owner": s}
	s.cover = fake
	s._go(Tactical.Tac.MOVE)
	var inside := 0.0
	var last: Vector3 = s.global_position
	var arrived := false
	for i in 60 * 20:
		await frames(1)
		s._contact_time = 0.0
		s._shot_cooldown = 99.0
		if s.tac != Tactical.Tac.MOVE and s.tac != Tactical.Tac.HIDE:
			fake.owner = s
			s.cover = fake
			s._go(Tactical.Tac.MOVE)
		var now: Vector3 = s.global_position
		inside += s.danger_length(last, now)
		last = now
		if _flat(now, to) < 1.0:
			arrived = true
			break
	check(arrived and inside < 1.0, "the soldier walks round the zone to its cover (%.1f m inside, arrived %s)" % [inside, arrived])
	await _clear()


# --- Chokepoints ---------------------------------------------------------------------

func _test_choke() -> void:
	main.anti_camp.reset_team()  # a clean start: nothing known from the cases before
	var grid := _grid()
	var probe := _add_soldier(grid[0], 0, false)
	await frames(2)
	var door := Vector3.INF
	var dir := Vector3.ZERO
	for p in grid:
		for d: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
			for off: float in [0.0, 1.0]:
				var c := _snap(p + d * off)
				if not probe.choke_at(c, d):
					continue
				var a := _snap(c - d * 5.0)
				var b := _snap(c + d * 5.0)
				if _flat(a, c - d * 5.0) > 0.3 or _flat(b, c + d * 5.0) > 0.3:
					continue
				if probe.choke_at(a, d) or probe.choke_at(b, d):
					continue
				var path := _path(a, b)
				if path.is_empty() or _path_len(path) > 11.0:
					continue
				door = c
				dir = d
				break
			if door != Vector3.INF:
				break
		if door != Vector3.INF:
			break
	await _clear()
	if door == Vector3.INF:
		print("  no doorway found on this map: skipped")
		return
	print("  doorway at %s" % door)
	var start := _snap(door - dir * 5.0)
	var goal := _snap(door + dir * 5.0)
	# The player beyond the doorway, within range, not too close to the goal.
	var spot := Vector3.INF
	for p in grid:
		var d := _flat(p, door)
		if d > 9.0 and d < 25.0 and (p - door).dot(dir) > 4.0:
			spot = p
			break
	if spot == Vector3.INF:
		spot = _snap(door + dir * 12.0)
	await _put_player(spot)
	var a := _add_soldier(start, 77, true)
	var far_spot: Vector3 = grid[0]
	for p in grid:
		if _flat(p, door) > _flat(far_spot, door):
			far_spot = p
	var b := _add_soldier(far_spot, 77, true)
	await frames(2)
	b.process_mode = Node.PROCESS_MODE_DISABLED  # the mate is busy elsewhere (not covering)
	b.tac = Tactical.Tac.MOVE
	var fake := {"pos": goal, "peek": goal, "normal": dir, "object": "test", "low": false, "eye": Cfg.EYE_HEIGHT, "owner": a}
	a.cover = fake
	a._go(Tactical.Tac.MOVE)
	var held := false
	var crossed_early := false
	for i in 60 * 3:
		await frames(1)
		a._contact_time = 0.0
		a._shot_cooldown = 99.0
		if (a.global_position - door).dot(dir) > 0.5:
			crossed_early = true
		if a.is_holding_choke():
			held = true
	check(held and not crossed_early, "a soldier waits at a doorway while no squad mate covers")
	b.tac = Tactical.Tac.HIDE  # the mate covers now
	var crossed := false
	for i in 60 * 6:
		await frames(1)
		a._contact_time = 0.0
		a._shot_cooldown = 99.0
		if a.tac != Tactical.Tac.MOVE and a.tac != Tactical.Tac.HIDE:
			fake.owner = a
			a.cover = fake
			a._go(Tactical.Tac.MOVE)
		if (a.global_position - door).dot(dir) > 1.0:
			crossed = true
			break
	check(crossed, "... and goes through once a mate covers")
	b.process_mode = Node.PROCESS_MODE_INHERIT
	await _clear()


# --- Camping ---------------------------------------------------------------------------

func _test_camping() -> void:
	main.anti_camp.reset_team()  # a clean start: nothing known from the cases before
	var ac: Node = main.anti_camp
	var grid := _grid()
	# A spot with soldiers round it.
	var spot: Vector3 = grid[grid.size() / 2]
	await _put_player(spot)
	ac.reset(player.global_position)
	var ring: Array = []
	for p in grid:
		var d := _flat(p, spot)
		if d > 10.0 and d < 20.0:
			ring.append(p)
	ring.shuffle()
	var list: Array = []
	for i in mini(5, ring.size()):
		list.append(_add_soldier(ring[i], 0, true))
	await frames(3)
	# Two kills from the spot.
	for i in 2:
		list[i].killed_by_player = true
		list[i].take_damage(100)
	await frames(2)
	check(ac.kills == 2 and not ac.active, "kills from one spot are counted (%d)" % ac.kills)
	ac.camp_time = Cfg.CAMP_TIME - 0.5  # (instead of standing 20 s)
	ac.grenade_wait = 99.0  # grenades: checked below
	for i in 90:
		await frames(1)
		if ac.active:
			break
	check(ac.active, "staying put %.0f s while killing = camping" % Cfg.CAMP_TIME)
	await frames(int(Cfg.CAMP_TICK * 60.0) + 5)
	var alive := list.filter(func(s: Node) -> bool: return s.state != s.State.DEAD)
	var suppress := alive.filter(func(s: Node) -> bool: return s.role == "suppress")
	var flank := alive.filter(func(s: Node) -> bool: return s.role == "flank")
	check(suppress.size() == 1 and flank.size() == alive.size() - 1, "one soldier suppresses, the others flank (%d / %d)" % [suppress.size(), flank.size()])
	var axis: Vector3 = ac.threat_axis()
	var off_axis := 0
	var with_cover := 0
	for i in 60 * 6:
		await frames(1)
		off_axis = 0
		with_cover = 0
		for s: Node in flank:
			if s.state == s.State.DEAD or s.cover.is_empty():
				continue
			with_cover += 1
			var to: Vector3 = s.cover.pos - spot
			to.y = 0.0
			if axis == Vector3.ZERO or axis.dot(to.normalized()) <= cos(deg_to_rad(Cfg.FLANK_ANGLE)) + 0.01:
				off_axis += 1
		if off_axis >= 1:
			break
	check(flank.is_empty() or off_axis >= 1, "flankers take cover off the line the kills came from (%d of %d)" % [off_axis, with_cover])
	# A grenade at the spot: warning, lands there, hurts the player.
	var thrower: Node = null
	for s: Node in alive:
		if s.state != s.State.DEAD:
			thrower = s
			break
	if thrower:
		var side := _snap(spot + Vector3(9.0, 0.0, 0.0))
		for p in ring:
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, spot + Vector3.UP * 1.2, 1,
					[player.get_rid()])
			if _flat(p, spot) > 7.0 and _flat(p, spot) < 16.0 and main.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				side = p
				break
		thrower.relocate(side)
		await frames(2)
		player.invincible = false
		player.health = player.MAX_HEALTH
		var hp: int = player.health
		var count := get_nodes_in_group("enemy_grenades").size()
		thrower.throw_grenade(player.global_position)
		await frames(2)
		var g: Array = get_nodes_in_group("enemy_grenades")
		check(g.size() == count + 1, "a soldier throws a grenade")
		var warned := false
		var last := Vector3.INF
		for i in 60 * 4:
			await frames(1)
			if main.indicator.grenade_warnings() > 0:
				warned = true
			g = get_nodes_in_group("enemy_grenades")
			if g.is_empty():
				break
			last = g[0].global_position
		check(warned, "the HUD warns of the grenade")
		check(last != Vector3.INF and _flat(last, spot) < 3.0, "it lands at the camping spot (%.1f m off)" % (_flat(last, spot) if last != Vector3.INF else -1.0))
		check(player.health < hp and player.health > 0, "its blast hurts the player (%d -> %d)" % [hp, player.health])
		player.invincible = true
		player.health = player.MAX_HEALTH
	# The shared cooldown.
	var thrown: int = ac.grenades_thrown
	ac.grenade_wait = 0.0
	for s: Node in _soldiers():
		s.raise_alert()
	for i in 60 * 3:
		await frames(1)
	var n: int = ac.grenades_thrown - thrown
	check(n <= 1 and (n == 0 or ac.grenade_wait > Cfg.GRENADE_COOLDOWN - 3.5),
			"at most one grenade per %.0f s (%d thrown in 3 s)" % [Cfg.GRENADE_COOLDOWN, n])
	await frames(int(60 * 3.5))  # (let it go off)
	# Moving away resets everything.
	await _put_player(_snap(spot + Vector3(Cfg.CAMP_RADIUS + 3.0, 0, 0)) if _flat(_snap(spot + Vector3(Cfg.CAMP_RADIUS + 3.0, 0, 0)), spot) > Cfg.CAMP_RADIUS else ring[0])
	await frames(2)
	var roles := _soldiers().filter(func(s: Node) -> bool: return s.role != "")
	check(not ac.active and ac.kills == 0 and roles.is_empty(), "moving away resets it (roles cleared)")
	player.health = player.MAX_HEALTH
	await _clear()


# --- The playtest case: camping in the Yard's side alley -------------------------------
# The player stands at the alley's south end looking north down it (a ~26 m
# sightline into the back lot), still, aiming. A simulated sniper kills every
# soldier that stays in that view (within ALLEY_CONE degrees of the aim)
# for ALLEY_REACTION s, as the playtester did with a 2x sight. The waves run
# for ALLEY_TIME s. It fails if soldiers keep walking into the sightline one
# by one: a "lone walk-in" = killed there while walking, with no other
# soldier in view and not pushing together with its squad.
const ALLEY_SPOT := Vector3(-14.5, 0.0, 1.6)
const ALLEY_TIME := 120.0
const ALLEY_CONE := 30.0
const ALLEY_REACTION := 0.6


func _test_alley_camp() -> void:
	main.anti_camp.reset_team()  # a clean start: nothing known from the cases before
	main.revives_left = 0
	await _put_player(_snap(ALLEY_SPOT))
	player.rotation.y = 0.0  # facing -Z: down the alley
	var hits := [0]
	player.hit_taken.connect(func() -> void: hits[0] += 1)
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var seen := {}
	var kills := 0
	var lone := 0
	var together := 0
	var cooldown := 0.0
	var close_calls := 0  # soldiers that got within 10 m off the sightline (flanked)
	var flanked := {}
	var t := 0.0
	while t < ALLEY_TIME:
		await frames(1)
		var dt := 1.0 / 60.0
		t += dt
		cooldown -= dt
		player.global_position = Vector3(ALLEY_SPOT.x, player.global_position.y, ALLEY_SPOT.z)
		player.rotation.y = 0.0
		player.velocity = Vector3.ZERO
		var cam: Camera3D = player.camera
		var eye := cam.global_position
		var fwd := -cam.global_basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var visible: Array = []
		for s: Node3D in _soldiers():
			var chest := s.global_position + Vector3.UP * 1.2
			var to := chest - eye
			var flat := Vector3(to.x, 0.0, to.z)
			if flat.length() < 10.0 and fwd.dot(flat.normalized()) < cos(deg_to_rad(ALLEY_CONE)) and not flanked.has(s):
				flanked[s] = true
				close_calls += 1
			if flat.length() > 45.0 or fwd.dot(flat.normalized()) < cos(deg_to_rad(ALLEY_CONE)):
				seen.erase(s)
				continue
			var q := PhysicsRayQueryParameters3D.create(eye, chest, 3, [player.get_rid(), s.get_rid()])
			if not space.intersect_ray(q).is_empty():
				seen.erase(s)
				continue
			visible.append(s)
			seen[s] = seen.get(s, 0.0) + dt
		for s: Node3D in visible:
			if seen[s] < ALLEY_REACTION or cooldown > 0.0:
				continue
			var moving := Vector2(s.velocity.x, s.velocity.z).length() > 0.8
			var pushing: bool = s.get("push_left") != null and s.push_left > 0.0
			if moving and visible.size() == 1 and not pushing:
				lone += 1
			elif visible.size() > 1 or pushing:
				together += 1
			print("  alley kill at %.0fs: %s (%s) at %s, %.0f m, moving %s, in view %d, exposure sweeps %d, intel %s" % [t, s.ai_state_name(), Tactical.Tac.keys()[s.tac], s.global_position.snapped(Vector3.ONE * 0.1), _flat(s.global_position, ALLEY_SPOT), moving, visible.size(), main.exposure.sweeps, main.anti_camp.intel_position().snapped(Vector3.ONE * 0.1)])
			s.killed_by_player = true
			s.take_damage(100, s.global_position + Vector3.UP * 1.2, -fwd, false)
			player.fired.emit()
			kills += 1
			cooldown = 0.35
			seen.erase(s)
			break
	var grenades: int = main.anti_camp.grenades_thrown
	print("  alley: %d kills (%d lone walk-ins, %d while pushing / together), %d hits on the player, %d grenades, %d flanked" \
			% [kills, lone, together, hits[0], grenades, close_calls])
	print("  alley: reached wave %d" % main.wave)
	check(kills > 0 and (lone <= 1 or lone * 2 < kills),
			"camping in the Yard alley: soldiers don't walk into the sightline one by one (%d of %d kills were lone walk-ins)" % [lone, kills])
	check(hits[0] > 0 or grenades > 0,
			"... and they fight back: hits on the player or a grenade (hits %d, grenades %d)" % [hits[0], grenades])
	main.revives_left = 0
	await _clear()


func _backup_saves() -> void:
	for path: String in ["user://test_sandbox/settings.cfg", "user://test_sandbox/save.cfg"]:
		_backup[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null


func _restore_saves() -> void:
	for path: String in _backup:
		if _backup[path] == null:
			DirAccess.remove_absolute(path)
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(_backup[path])
