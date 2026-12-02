extends "res://main.gd"
## Combat mode (Play > Combat > a map): any of the 3 maps against soldiers
## only, who fight from cover (tactical_soldier.gd). Each map's Combat scene
## is maps/combat_<map id>.tscn: the map's scene with this script. The zombie
## mode (main.gd) is unchanged; this only replaces what differs:
##  - waves: START_SOLDIERS, +SOLDIERS_PER_WAVE each wave, MAX_ALIVE at once
##  - spawns at least SPAWN_MIN_DISTANCE m from the player, out of sight if possible
##  - cover points round the map's tall and low objects (get_cover_points)
##  - soldiers start unaware (tactical_soldier.gd perception): they sweep the
##    area round a guess of where the player is, hear the player's shots
##    (_on_player_fired) and see less far in the dark and fog (visibility_at)
##  - the player: a red damage direction indicator (damage_indicator.gd) and
##    health regen after REGEN_DELAY s without damage
## Cash, the shop, XP, missions and achievements count as normal. Best score,
## stars and "reach wave" missions are saved under "combat_<map id>"
## (maps.gd save_key), apart from the map's zombie ones.
## Balance numbers: soldiers_config.gd.

const Cfg := preload("res://soldiers/soldiers_config.gd")
const SOLDIER_SCENE := preload("res://soldiers/tactical_soldier.tscn")
const TacticalSoldier := preload("res://soldiers/tactical_soldier.gd")
const DamageIndicator := preload("res://soldiers/damage_indicator.gd")
const SoldiersDemo := preload("res://soldiers/soldiers_demo.gd")
const WeaponDrop := preload("res://soldiers/weapon_drop.gd")
const DropPool := preload("res://soldiers/drop_pool.gd")
const SoldierPool := preload("res://soldiers/soldier_pool.gd")
const AntiCamp := preload("res://soldiers/anti_camp.gd")
const ExposureMap := preload("res://soldiers/exposure_map.gd")
const AttachmentPickup := preload("res://soldiers/attachment_pickup.gd")
const AttCfg := preload("res://attachments_config.gd")
const Weapons := preload("res://weapon_stats.gd")
const MapList := preload("res://maps.gd")
## Combat has its own music (every map and mission), not the map's track.
const COMBAT_TRACK := preload("res://assets/music/combat_the_rush.mp3")
## Far-off firefights over the wind: bursts of these, quiet and pitched down.
const DISTANT_SHOTS: Array[AudioStream] = [
	preload("res://assets/sounds/guns/ak_shot.wav"),
	preload("res://assets/sounds/guns/lmg_shot.wav"),
	preload("res://assets/sounds/guns/rifle_shot.wav"),
]

## The map's own id ("yard", "town", "warehouse"); map_id becomes the save key.
var base_map_id := ""
## Cover spots: {pos, peek, normal (away from the object), object, low
## (crouch behind it, stand up to fire over it), eye (eye height hidden
## there), owner (the soldier using it, or null)}. Built once the navmesh is ready.
var cover_points: Array[Dictionary] = []
var indicator: DamageIndicator
var _since_hit := 0.0
var _regen_left := 0.0
var _last_health := 0
var _lamps: Array[Vector4] = []  # lit spots: position + reach (visibility_at)
var _lamps_found := false
var distant_fire: AudioStreamPlayer
var _distant_wait := 4.0   # s until the next far-off shot
var _distant_shots := 0    # shots left in the burst
## Bonus attachments (attachments_config.gd): the chance a killed soldier
## drops one (tests set it), and a crate waiting for the cover spots.
var attachment_drop_chance: float = AttCfg.SOLDIER_DROP_CHANCE
var _crate_pending := false
## Parked weapon pickups (soldiers/drop_pool.gd).
var drop_pool: DropPool
## Soldiers are reused, not made mid-fight (soldiers/soldier_pool.gd).
var soldier_pool: SoldierPool
## Camping detection and the soldiers' answer to it (soldiers/anti_camp.gd).
var anti_camp: AntiCamp
## What the player can see from where the team thinks they are (soldiers/exposure_map.gd).
var exposure: ExposureMap
## Entrances (Combat waves): spawn points grouped by ENTRANCE_MERGE, built
## once the navmesh is ready (_entrance_list).
var entrances: Array = []
## Every squad spawned (tests): {wave, squad, entrance, behind, positions}.
var squad_log: Array[Dictionary] = []
var _wave_entrances: Array[int] = []
var _last_wave_entrances: Array[int] = []
var _squad_left := 0      # members of the squad coming in still to spawn
var _squad_entrance := -1
var _squad_slot := 0
var _squad_positions: Array[Vector3] = []
var _squad_id := 0
var _next_squad := 0


func _ready() -> void:
	if SoldiersDemo.requested():
		Settings.tutorial_done = true  # the recorded demo plays straight away (not saved)
	# The scene's map_id ("town") picks the map's lighting mood in main.gd;
	# the scores are saved under the Combat key from here on.
	base_map_id = map_id
	music = COMBAT_TRACK
	$Enemies.child_entered_tree.connect(_arm_soldier)  # before any soldier spawns
	for gun: String in Cfg.DROP_GUNS:
		WeaponDrop.model_for(gun, Settings.effective_quality())
	# Dropped guns come from a pool built now (a death builds nothing).
	drop_pool = DropPool.new()
	drop_pool.name = "WeaponDropPool"
	add_child(drop_pool)
	drop_pool.fill(Cfg.DROP_GUNS)
	TacticalSoldier.prewarm()
	soldier_pool = SoldierPool.new()
	soldier_pool.name = "SoldierPool"
	soldier_pool.guns = Cfg.DROP_GUNS.keys()
	add_child(soldier_pool)
	soldier_pool.fill(Cfg.MAX_ALIVE)
	anti_camp = AntiCamp.new()
	anti_camp.name = "AntiCamp"
	anti_camp.mode = self
	add_child(anti_camp)
	exposure = ExposureMap.new()
	exposure.name = "ExposureMap"
	exposure.mode = self
	add_child(exposure)
	super._ready()
	distant_fire = AudioStreamPlayer.new()
	distant_fire.name = "DistantFire"
	distant_fire.max_polyphony = 4
	add_child(distant_fire)
	map_id = MapList.save_key(base_map_id, MapList.COMBAT)
	max_enemies = Cfg.MAX_ALIVE
	spawn_timer.wait_time = Cfg.SPAWN_INTERVAL
	indicator = DamageIndicator.new()
	indicator.name = "DamageIndicator"
	hud.add_child(indicator)
	hud.move_child(indicator, hud.get_node("DamageFlash").get_index() + 1)
	_last_health = player.health
	player.health_changed.connect(_on_health_changed)
	player.hit_taken.connect(func() -> void: _since_hit = 0.0)
	player.fired.connect(_on_player_fired)
	Progress.attachment_unlocked.connect(_on_attachment_unlocked)
	_prewarm_soldier_fx()
	if SoldiersDemo.requested():
		add_child(SoldiersDemo.new())


func _setup_progress() -> void:
	Progress.start_match(MapList.save_key(base_map_id, MapList.COMBAT))
	Progress.leveled_up.connect(hud.show_level_up)
	Progress.mission_completed.connect(hud.on_mission_completed)
	Progress.achievement_unlocked.connect(hud.on_achievement)
	Progress.star_earned.connect(hud.on_star_earned)


func _process(delta: float) -> void:
	super._process(delta)
	_update_regen(delta)
	_update_distant_fire(delta)
	if _crate_pending:
		_try_spawn_crate()


func _update_distant_fire(delta: float) -> void:
	_distant_wait -= delta
	if _distant_wait > 0.0:
		return
	if _distant_shots <= 0:  # a new burst, from another gun and distance
		_distant_shots = randi_range(2, 7)
		distant_fire.stream = DISTANT_SHOTS.pick_random()
		distant_fire.volume_db = randf_range(-28.0, -21.0)
	distant_fire.pitch_scale = randf_range(0.55, 0.65)
	distant_fire.play()
	_distant_shots -= 1
	_distant_wait = randf_range(0.09, 0.14) if _distant_shots > 0 else randf_range(3.0, 9.0)


# --- Waves -------------------------------------------------------------------

static func soldiers_in_wave(n: int) -> int:
	return Cfg.START_SOLDIERS + Cfg.SOLDIERS_PER_WAVE * (n - 1)


func start_wave(n: int) -> void:
	wave = n
	phase = Phase.FIGHT
	_spawn_queue.clear()
	for i in soldiers_in_wave(n):
		_spawn_queue.append("soldier")
	_to_spawn = _spawn_queue.size()
	_last_wave_entrances = _wave_entrances
	_wave_entrances = []
	_squad_left = 0
	hud.show_banner("Wave %d" % n, "%d soldiers" % _to_spawn)
	hud.set_wave(wave, _to_spawn + _alive)
	spawn_timer.start()
	hud.set_shop_available(false)
	economy.new_wave()
	Progress.on_wave_started(n)
	get_tree().call_group("explosive_barrels", "respawn")
	if n >= AttCfg.CRATE_FROM_WAVE and randf() < AttCfg.CRATE_WAVE_CHANCE:
		request_crate()


# A squad comes in together: the rest of it in the same tick while there is room.
func _on_spawn_tick() -> void:
	super._on_spawn_tick()
	while _squad_left > 0 and _to_spawn > 0 and enemies.get_child_count() < max_enemies:
		spawn_enemy()


## One soldier of the current squad (a new squad, with its entrance, when
## the last one is complete): side by side at the entrance.
func spawn_enemy() -> void:
	var soldier := soldier_pool.take()
	soldier.kind = "soldier"
	soldier.alert = false  # unaware: sweeps round a guess of where the player is
	if not _spawn_queue.is_empty():
		_spawn_queue.pop_front()
	var layer := EnemyTypes.nav_layer(soldier.kind)
	if _squad_left <= 0 or not _entrance_ok(_squad_entrance, layer):
		if _squad_left <= 0:
			_start_squad()
		_squad_entrance = _pick_entrance(layer)
		_squad_positions.clear()
		_wave_entrances.append(_squad_entrance)
		squad_log.append({"wave": wave, "squad": _squad_id, "entrance": _squad_entrance,
				"behind": _is_behind(_entrance_center(_squad_entrance)), "positions": []})
	var pos := _squad_spawn_pos(_squad_entrance, _squad_slot, layer)
	_squad_slot += 1
	_squad_left -= 1
	soldier.squad_id = _squad_id
	soldier.position = pos
	if not squad_log.is_empty():
		squad_log[-1].positions.append(pos)
	soldier.died.connect(_on_enemy_died.bind(soldier))
	soldier.stuck.connect(_on_enemy_stuck.bind(soldier))
	soldier.shot_at_player.connect(_on_soldier_shot)
	enemies.add_child(soldier)
	_to_spawn -= 1
	_alive += 1


# SQUAD_SIZE soldiers (never one left over on its own if it can be helped).
func _start_squad() -> void:
	_next_squad += 1
	_squad_id = _next_squad
	_squad_slot = 0
	var size := mini(randi_range(Cfg.SQUAD_SIZE.x, Cfg.SQUAD_SIZE.y), _to_spawn)
	if _to_spawn - size == 1:
		size = size + 1 if size < Cfg.SQUAD_SIZE.y else size - 1
	_squad_left = maxi(size, 1)


## The entrances: usable spawn points closer than ENTRANCE_MERGE m together
## are one (a list of Arrays of points). Empty until the navmesh is ready.
func _entrance_list(layer: int) -> Array:
	if not entrances.is_empty() or not navmesh_ready():
		return entrances
	for p: Node3D in _spawn_points_for(layer):
		var joined := false
		for e: Array in entrances:
			for q: Node3D in e:
				if q.global_position.distance_to(p.global_position) < Cfg.ENTRANCE_MERGE:
					joined = true
					break
			if joined:
				e.append(p)
				break
		if not joined:
			entrances.append([p])
	return entrances


func _entrance_center(i: int) -> Vector3:
	if i < 0 or i >= entrances.size():
		return player.global_position
	var sum := Vector3.ZERO
	for p: Node3D in entrances[i]:
		sum += p.global_position
	return sum / float(entrances[i].size())


# Behind the player's view direction (flat).
func _is_behind(pos: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	var fwd := -cam.global_basis.z if cam else -player.global_basis.z
	fwd.y = 0.0
	var to := pos - player.global_position
	to.y = 0.0
	return fwd.normalized().dot(to.normalized()) < Cfg.BEHIND_DOT


# Every point of the entrance SPAWN_MIN_DISTANCE m or more away and hidden
# from the player's eyes (whichever way they look: never in sight).
func _entrance_ok(i: int, _layer: int) -> bool:
	if i < 0 or i >= entrances.size():
		return false
	var space := get_world_3d().direct_space_state
	var eye := player.global_position + Vector3.UP * 1.6
	var exclude: Array[RID] = [player.get_rid()]
	for p: Node3D in entrances[i]:
		if p.global_position.distance_to(player.global_position) < Cfg.SPAWN_MIN_DISTANCE:
			return false
		var q := PhysicsRayQueryParameters3D.create(eye, p.global_position + Vector3.UP * 1.5, 1, exclude)
		q.collide_with_bodies = true
		var hit := space.intersect_ray(q)
		if hit.is_empty() or hit.collider is CharacterBody3D:
			return false
	return true


## The entrance for a new squad: far and hidden (_entrance_ok); weighted
## away from the ones this wave's other squads and the last wave used; now
## and then (BEHIND_CHANCE) one behind the player, otherwise not behind.
## None: the old spawn point choice (_pick_spawn_point), as an entrance.
func _pick_entrance(layer: int) -> int:
	var list := _entrance_list(layer)
	var options: Array = []  # [weight, index, behind]
	for i in list.size():
		if not _entrance_ok(i, layer):
			continue
		var w := 1.0
		for used: int in _wave_entrances:
			if used == i:
				w *= Cfg.ENTRANCE_USED_WAVE
		if i in _last_wave_entrances:
			w *= Cfg.ENTRANCE_USED_LAST
		options.append([w, i, _is_behind(_entrance_center(i))])
	if options.is_empty():
		var point: Node3D = _pick_spawn_point(layer)
		for i in list.size():
			if point in list[i]:
				return i
		return -1
	var want_behind := randf() < Cfg.BEHIND_CHANCE
	var pick := options.filter(func(o: Array) -> bool: return o[2] == want_behind)
	if pick.is_empty():
		pick = options
	# Among those, one no squad of this wave used yet, while there is one.
	var fresh := pick.filter(func(o: Array) -> bool: return not (o[1] in _wave_entrances))
	if not fresh.is_empty():
		pick = fresh
	var total := 0.0
	for o: Array in pick:
		total += o[0]
	var r := randf() * total
	for o: Array in pick:
		r -= o[0]
		if r <= 0.0:
			return o[1]
	return pick[-1][1]


# Squad member `slot` at entrance `i`: beside the squad's first one, across
# the way to the player (SQUAD_SPAWN_GAP m steps, then the entrance's other
# points), on the navmesh, SQUAD_MIN_GAP m or more from the mates placed
# already and no nearer the player than SPAWN_MIN_DISTANCE.
func _squad_spawn_pos(i: int, slot: int, layer: int) -> Vector3:
	if slot == 0:
		_squad_positions.clear()
	var pts: Array = entrances[i] if i >= 0 and i < entrances.size() else [_pick_spawn_point(layer)]
	var base: Vector3 = _squad_positions[0] if not _squad_positions.is_empty() \
			else (pts.pick_random() as Node3D).global_position
	var to := player.global_position - base
	to.y = 0.0
	var side := Vector3(-to.z, 0.0, to.x).normalized() if to.length_squared() > 0.01 else Vector3.RIGHT
	var tries: Array[Vector3] = []
	for k: float in [0.0, 1.0, -1.0, 2.0, -2.0, 0.6, -0.6, 1.5, -1.5, 3.0, -3.0]:
		tries.append(base + side * k * Cfg.SQUAD_SPAWN_GAP)
	for p: Node3D in pts:
		tries.append(p.global_position)
	# The first spot clear of the mates placed already; else the one furthest from them.
	var fallback := Vector3.INF
	var fallback_gap := -1.0
	for t in tries:
		var pos := _on_navmesh(t, layer)
		if off_navmesh(pos, layer) > SPAWN_OFF_MESH or pos.distance_to(player.global_position) < Cfg.SPAWN_MIN_DISTANCE:
			continue
		var gap := INF
		var far := 0.0
		for q in _squad_positions:
			var d := Vector2(q.x - pos.x, q.z - pos.z).length()
			gap = minf(gap, d)
			far = maxf(far, d)
		if gap >= Cfg.SQUAD_MIN_GAP and far <= Cfg.SQUAD_SPAWN_GAP * 4.0:
			_squad_positions.append(pos)
			return pos
		if gap > fallback_gap:
			fallback_gap = gap
			fallback = pos
	var pos := fallback if fallback != Vector3.INF else _on_navmesh(base, layer)
	_squad_positions.append(pos)
	return pos


# Soldiers come in far from the player: spawn points SPAWN_MIN_DISTANCE m
# away or more that the player can't see, else any of those, else one of
# the 2 farthest.
func _pick_spawn_point(layer := EnemyTypes.NAV_SMALL) -> Node3D:
	var usable := _spawn_points_for(layer)
	var player_pos := player.global_position
	var far := usable.filter(func(p: Node3D) -> bool:
		return p.global_position.distance_to(player_pos) >= Cfg.SPAWN_MIN_DISTANCE)
	if far.is_empty():
		var sorted := usable.duplicate()
		sorted.sort_custom(func(a: Node3D, b: Node3D) -> bool:
			return a.global_position.distance_to(player_pos) > b.global_position.distance_to(player_pos))
		return sorted.slice(0, 2).pick_random()
	var space := get_world_3d().direct_space_state
	var eye := player_pos + Vector3.UP * 1.6
	var exclude: Array[RID] = [player.get_rid()]
	var hidden := far.filter(func(p: Node3D) -> bool:
		var q := PhysicsRayQueryParameters3D.create(eye, p.global_position + Vector3.UP * 1.5, 1, exclude)
		return not space.intersect_ray(q).is_empty())
	return (hidden if not hidden.is_empty() else far).pick_random()


func _on_soldier_shot(from: Vector3, hit: bool) -> void:
	if hit:
		indicator.add_hit(from)


# Every shot of the player's: the soldiers in earshot hear it (much less far
# with a suppressor).
func _on_player_fired() -> void:
	var pos := player.global_position
	var loud: float = player.gunshot_noise()
	for e in enemies.get_children():
		if e.has_method("hear_gunshot"):
			e.hear_gunshot(pos, loud)


## How well the player can be seen at `pos` (0..1, x the soldiers' sight
## range): the map's light and fog (soldiers_config.gd VISIBILITY), at least
## LAMP_VISIBILITY near a lamp.
func visibility_at(pos: Vector3) -> float:
	var base: float = Cfg.VISIBILITY.get(base_map_id, 1.0)
	if base >= Cfg.LAMP_VISIBILITY:
		return base
	if not _lamps_found:
		_lamps_found = true
		for n in find_children("*", "Light3D", true, false):
			var l := n as Light3D
			var reach := 0.0
			if l is OmniLight3D:
				reach = (l as OmniLight3D).omni_range
			elif l is SpotLight3D:
				reach = (l as SpotLight3D).spot_range
			if reach > 0.0 and l.light_energy > 0.3:
				var p := l.global_position
				_lamps.append(Vector4(p.x, p.y, p.z, reach * Cfg.LAMP_REACH))
	for l in _lamps:
		if pos.distance_to(Vector3(l.x, l.y, l.z)) < l.w:
			return Cfg.LAMP_VISIBILITY
	return base


# --- Cover -------------------------------------------------------------------

## The cover points (built on the first call once the navmesh is ready;
## empty before that, and soldiers fight in the open meanwhile).
func get_cover_points() -> Array[Dictionary]:
	if cover_points.is_empty() and navmesh_ready():
		_build_cover()
	return cover_points


## The level's box colliders that can hide a soldier (soldiers_config.gd
## "Cover"): [{name, center, axes [x, z] (flat unit vectors), half (x, z
## half sizes), top}], tallest first.
func cover_objects() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var skip: Array = Cfg.COVER_SKIP.get(base_map_id, [])
	var level := get_node_or_null("NavigationRegion3D")
	if level == null:
		return list
	for shape_node: Node in level.find_children("*", "CollisionShape3D", true, false):
		var cs := shape_node as CollisionShape3D
		var body := cs.get_parent() as StaticBody3D
		if body == null or not (cs.shape is BoxShape3D) or (body.collision_layer & 1) == 0 or skip.has(String(body.name)):
			continue
		var xf := cs.global_transform
		if absf(xf.basis.y.normalized().y) < 0.95:
			continue  # tilted
		var size: Vector3 = (cs.shape as BoxShape3D).size
		var hy := size.y * xf.basis.y.length() * 0.5
		var top := xf.origin.y + hy
		if xf.origin.y - hy > 0.5 or top < Cfg.LOW_COVER:
			continue  # off the ground, or too low
		var ax := Vector3(xf.basis.x.x, 0.0, xf.basis.x.z)
		var az := Vector3(xf.basis.z.x, 0.0, xf.basis.z.z)
		var half := Vector2(size.x * ax.length(), size.z * az.length()) * 0.5
		if minf(half.x, half.y) * 2.0 < Cfg.MIN_COVER_SIDE or maxf(half.x, half.y) * 2.0 > Cfg.MAX_COVER_SIDE:
			continue  # a pole, or a long outer wall
		list.append({"name": String(body.name), "center": Vector3(xf.origin.x, 0.0, xf.origin.z),
				"axes": [ax.normalized(), az.normalized()], "half": half, "top": top})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.top > b.top)
	return list


# Two spots along each side of every cover object (near each end, a little
# off the face). Tall ones get a peek spot just past that corner; behind low
# ones the soldier crouches and stands up on the spot to fire (peek = pos).
# Spots the navmesh doesn't reach (or inside other objects) are dropped.
func _build_cover() -> void:
	var region := nav_region(EnemyTypes.nav_layer("soldier"))
	if region == null:
		return
	for o: Dictionary in cover_objects():
		var low: bool = o.top < Cfg.TALL_COVER
		for axis in 2:
			for side: float in [-1.0, 1.0]:
				var n: Vector3 = o.axes[axis] * side
				var t: Vector3 = o.axes[1 - axis]
				var half_n: float = o.half[axis]
				var half_t: float = o.half[1 - axis]
				var face: Vector3 = o.center + n * (half_n + Cfg.COVER_OUT)
				for end: float in [-1.0, 1.0]:
					# Something in the way (a prop, a wall): slide in along the face.
					var pos: Variant = null
					for slide: float in Cfg.COVER_SLIDE:
						var along := half_t - Cfg.COVER_EDGE_IN - slide
						if along < 0.0 and slide > 0.0:
							break
						pos = _snap(region, face + t * end * maxf(along, 0.0))
						if pos != null:
							break
					if pos == null or _near_cover(pos):
						continue
					var peek: Variant = pos if low else null
					if not low:
						for out: float in [Cfg.PEEK_OUT, Cfg.PEEK_OUT * 0.7]:
							peek = _snap(region, face + t * end * (half_t + out))
							if peek != null:
								break
					if peek == null:
						continue
					cover_points.append({"pos": pos, "peek": peek, "normal": n, "object": o.name, "low": low,
							"eye": Cfg.CROUCH_EYE_HEIGHT if low else Cfg.EYE_HEIGHT, "owner": null})


func _snap(region: NavigationRegion3D, p: Vector3) -> Variant:
	var q := NavigationServer3D.region_get_closest_point(region.get_rid(), p)
	if Vector2(q.x - p.x, q.z - p.z).length() > Cfg.COVER_SNAP:
		return null
	return q


func _near_cover(pos: Vector3) -> bool:
	for c in cover_points:
		if (c.pos as Vector3).distance_to(pos) < Cfg.COVER_MERGE:
			return true
	return false


# --- Player: regen ---------------------------------------------------------

func _on_health_changed(health: int) -> void:
	if health < _last_health:
		_since_hit = 0.0
	_last_health = health


# REGEN_RATE health a second once REGEN_DELAY s have passed since the last hit.
func _update_regen(delta: float) -> void:
	if player.is_dead or phase == Phase.OVER:
		return
	_since_hit += delta
	if _since_hit < Cfg.REGEN_DELAY or player.health >= player.MAX_HEALTH:
		_regen_left = 0.0
		return
	_regen_left += Cfg.REGEN_RATE * delta
	var amount := int(_regen_left)
	if amount > 0:
		_regen_left -= amount
		player.heal(amount)


## Seconds since the player last took damage (for tests).
func time_since_hit() -> float:
	return _since_hit


# The tracer, muzzle flash and "?" icon drawn once, tiny, in front of the camera, so
# their shaders compile now and not on the first shot.
func _prewarm_soldier_fx() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var spot := camera.global_position - camera.global_basis.z * 2.0
	var warm: Array[Node3D] = []
	var mats := TacticalSoldier.fx_materials()
	for i in 2:
		var mi := MeshInstance3D.new()
		mi.mesh = BoxMesh.new() if i == 0 else QuadMesh.new()
		mi.material_override = mats[i]
		add_child(mi)
		mi.global_position = spot
		mi.scale = Vector3.ONE * 0.01
		warm.append(mi)
	var icon := TacticalSoldier.make_icon()
	add_child(icon)
	icon.global_position = spot
	icon.visible = true
	warm.append(icon)
	# A soldier's death: the pooled gun pickups and every loose attachment
	# drop (the attachment models, the ring) are drawn now, not mid-fight.
	drop_pool.show_for_prewarm(true, spot)
	for id: String in AttCfg.LIST:
		var p := AttachmentPickup.new()
		p.id = id
		p.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(p)
		p.remove_from_group(AttachmentPickup.GROUP)
		p.global_position = spot
		p.scale = Vector3.ONE * 0.01
		warm.append(p)
	for i in 3:
		await get_tree().process_frame
	if is_instance_valid(drop_pool):
		drop_pool.show_for_prewarm(false)
	for mi in warm:
		mi.queue_free()


# --- Dropped weapons ----------------------------------------------------------

# Every soldier entering the fight (waves and missions): which gun it carries,
# and what happens to it when the soldier dies.
func _arm_soldier(node: Node) -> void:
	if not "carried" in node or not node.has_signal("died") or not node.has_method("hide_gun"):
		return
	node.carried = pick_gun()
	node.died.connect(_drop_weapon.bind(node), CONNECT_ONE_SHOT)
	if "squad_id" in node:
		node.died.connect(func() -> void: anti_camp.on_kill(node), CONNECT_ONE_SHOT)
		anti_camp.brief(node)  # the danger zones still running
		if node.squad_id == 0:
			_pair_squad(node)


## A soldier that didn't come in with a squad (mission guards and
## reinforcements): paired with the nearest one without a partner within
## SQUAD_PAIR_RANGE m.
func _pair_squad(node: Node3D) -> void:
	var counts := {}
	for e: Node in enemies.get_children():
		if e != node and "squad_id" in e and e.state != e.State.DEAD and e.squad_id != 0:
			counts[e.squad_id] = counts.get(e.squad_id, 0) + 1
	var best: Node3D = null
	var best_d := Cfg.SQUAD_PAIR_RANGE
	for e: Node in enemies.get_children():
		if e == node or not "squad_id" in e or e.state == e.State.DEAD or e.flee_to != Vector3.INF:
			continue
		if e.squad_id != 0 and counts.get(e.squad_id, 0) >= 2:
			continue
		var d: float = (e as Node3D).position.distance_to(node.position)
		if d < best_d:
			best_d = d
			best = e
	if best == null:
		return
	if best.squad_id == 0:
		_next_squad += 1
		best.squad_id = _next_squad
	node.squad_id = best.squad_id


## One of Cfg.DROP_GUNS, by weight, among the unlocked ones.
static func pick_gun() -> String:
	var total := 0.0
	var open := {}
	for gun: String in Cfg.DROP_GUNS:
		var i := gun_index(gun)
		if i >= 0 and Progress.is_weapon_unlocked(Weapons.LIST[i].name):
			open[gun] = Cfg.DROP_GUNS[gun]
			total += Cfg.DROP_GUNS[gun]
	var r := randf() * total
	for gun: String in open:
		r -= open[gun]
		if r <= 0.0:
			return gun
	return "ak"


static func gun_index(view_model: String) -> int:
	for i in Weapons.LIST.size():
		if Weapons.LIST[i].view_model == view_model:
			return i
	return -1


func _drop_weapon(soldier: Node3D) -> void:
	var index := gun_index(soldier.carried)
	if index < 0 or not is_inside_tree():
		return
	soldier.hide_gun()
	# On the floor beside the body (not inside a wall).
	var from := soldier.global_position + Vector3.UP * 1.0
	var side := soldier.global_basis.x * 0.45
	var space := get_world_3d().direct_space_state
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + side, 1)).is_empty():
		side = Vector3.ZERO
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(from + side, from + side + Vector3.DOWN * 4.0, 1))
	var pos: Vector3 = down.position if not down.is_empty() else soldier.global_position
	# A parked pickup from the pool (built at load), moved into place.
	var drop: Node3D = drop_pool.take(index)
	drop.player = player
	drop.index = index
	var mag: int = Weapons.LIST[index].mag_size
	drop.rounds = roundi(mag * randf_range(Cfg.DROP_AMMO.x, Cfg.DROP_AMMO.y))
	drop.spare = 0
	drop.lifetime = Cfg.DROP_LIFETIME
	drop.activate.call_deferred(pos)
	# Now and then an attachment the player doesn't own yet, on the other side.
	if randf() < attachment_drop_chance:
		var id: String = Progress.pick_locked_attachment()
		if id != "":
			var at: Vector3 = pos - side * 1.6 if side != Vector3.ZERO else pos + Vector3(0.6, 0, 0)
			spawn_attachment.call_deferred(id, at, false)


# --- Bonus attachments (attachments_config.gd) -----------------------------------

## Puts attachment `id` on the ground at `pos` (crate = in a crate, else loose).
func spawn_attachment(id: String, pos: Vector3, crate: bool) -> Node3D:
	var p := AttachmentPickup.new()
	p.player = player
	p.id = id
	p.crate = crate
	p.position = pos
	add_child(p)
	return p


## A crate with an attachment the player doesn't own goes on a cover spot
## (out in the map, CRATE_MIN_DISTANCE m or more away) once those exist.
func request_crate() -> void:
	_crate_pending = true


func _try_spawn_crate() -> void:
	if not navmesh_ready():
		return
	_crate_pending = false
	var id: String = Progress.pick_locked_attachment()
	if id == "":
		return
	var spots := get_cover_points().filter(func(c: Dictionary) -> bool:
		return c.pos.distance_to(player.global_position) >= AttCfg.CRATE_MIN_DISTANCE)
	if spots.is_empty():
		return
	var at: Vector3 = spots.pick_random().pos
	spawn_attachment(id, at, true)


# Unlocked by a drop or a crate: the popup, and onto the gun in hand if that
# slot is free and it fits.
func _on_attachment_unlocked(id: String) -> void:
	var a: Dictionary = AttCfg.LIST[id]
	player.message.emit("Unlocked: %s" % a.name)
	hud.show_toast("New attachment: %s (Armory)" % a.name, Color(0.45, 0.85, 1.0))
	var i: int = player.weapon_index
	var w: Dictionary = Weapons.LIST[i]
	if AttCfg.fits(w.view_model, id) and player.attachment(i, a.slot) == "":
		Progress.equip_attachment(w.name, id)
		player.set_attachment(i, a.slot, id)



func _apply_quality() -> void:
	super._apply_quality()
	if soldier_pool:
		soldier_pool.refresh()  # parked soldiers built for another quality


# Combat only fields soldiers: nothing else to load up front.
func _prewarm_kinds() -> Array:
	return ["soldier"]


func _prewarm_sounds() -> void:
	super._prewarm_sounds()
	Synth.radio()
	Synth.radio_alert()
