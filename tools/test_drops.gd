extends SceneTree
## Combat's dropped weapons (soldiers/weapon_drop.gd):
##   godot --headless --path . --script res://tools/test_drops.gd
## A dead soldier drops its gun; walking over takes ammo or swaps guns; the
## swapped gun can be taken back; handguns are kept; Zombies drop nothing.

const Maps := preload("res://maps.gd")
const Weapons := preload("res://weapon_stats.gd")
const Cfg := preload("res://soldiers/soldiers_config.gd")
const Progression := preload("res://progression_config.gd")

var failures := 0
var main: Node
var player: CharacterBody3D


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		failures += 1


func seconds(t: float) -> void:
	await create_timer(t).timeout
	await physics_frame
	await process_frame


func _load(mode: String) -> void:
	change_scene_to_file(Maps.for_mode("yard", mode).scene)
	for i in 10:
		await process_frame
		await physics_frame
	main = current_scene
	main.spawn_timer.stop()
	main.revives_left = 0
	player = main.player
	player.invincible = true
	while not main.navmesh_ready():
		await physics_frame
		await process_frame
	for e in main.enemies.get_children():
		e.free()


func _index(view_model: String) -> int:
	for i in Weapons.LIST.size():
		if Weapons.LIST[i].view_model == view_model:
			return i
	return -1


func _drops() -> Array:
	return get_nodes_in_group("weapon_drops")


# A soldier 4 m ahead of the player, killed; returns it.
func _kill_one() -> Node3D:
	main._spawn_queue.append("soldier")
	main._to_spawn = 100
	main.spawn_enemy()
	var s: Node3D = main.enemies.get_child(main.enemies.get_child_count() - 1)
	s.global_position = player.global_position + Vector3(0, 0, -4.0)
	await physics_frame
	s.take_damage(999, s.global_position + Vector3.UP, Vector3.BACK, false)
	return s


func _step_to(pos: Vector3) -> void:
	player.global_position = Vector3(pos.x, player.global_position.y, pos.z)
	player.velocity = Vector3.ZERO
	await seconds(Cfg.DROP_DELAY + 0.3)


func _run() -> void:
	var progress: Node = root.get_node("Progress")
	progress.xp = Progression.xp_for_level(15)
	await _load(Maps.COMBAT)
	var start := player.global_position
	var ak := _index("ak")
	var smg := _index("smg")
	var rifle := _index("rifle")
	var pistol := _index("pistol")

	# The pickups are built at load (soldiers/drop_pool.gd) and parked.
	var pool: Node3D = main.drop_pool
	var pooled := pool.get_child_count()
	check(pooled >= Cfg.DROP_GUNS.size() * 2 and _drops().is_empty(),
			"%d gun pickups built at load, parked (none in play)" % pooled)
	var s := await _kill_one()
	await seconds(0.2)
	check(_drops().size() == 1 and String(s.carried) in Cfg.DROP_GUNS, "a dead soldier drops its gun (%s)" % s.carried)
	check(not s._gun.visible, "and no longer holds it")
	var d: Node3D = _drops()[0]
	var d_gun: String = d.model_gun()
	var idle: int = pool.idle_count(d_gun)
	check(d.get_parent() == pool and pool.get_child_count() == pooled and d.visible,
			"the drop is a parked pickup put in place (nothing built: %d pickups)" % pool.get_child_count())
	var mag: int = Weapons.LIST[d.index].mag_size
	check(d.rounds >= roundi(mag * Cfg.DROP_AMMO.x) and d.rounds <= roundi(mag * Cfg.DROP_AMMO.y),
			"with a part magazine (%d of %d)" % [d.rounds, mag])
	check(d.global_position.y < 0.3 and d.global_position.distance_to(s.global_position) < 1.2, "on the floor by the body")

	# A gun the player has: its ammo.
	d.index = ak
	d.rounds = 12
	var before: int = player._reserve[ak]
	await _step_to(d.global_position)
	check(_drops().is_empty() and player._reserve[ak] == before + 12 and player.weapon_index == ak,
			"walking over a gun you have takes its ammo (%d -> %d)" % [before, player._reserve[ak]])
	check(is_instance_valid(d) and not d.visible and d.process_mode == Node.PROCESS_MODE_DISABLED
			and pool.idle_count(d_gun) == idle + 1 and pool.get_child_count() == pooled,
			"taken: the pickup goes back to the pool (parked, not freed)")

	# Full: it stays.
	await _step_to(start)
	player._reserve[ak] = Weapons.LIST[ak].max_reserve
	await _kill_one()
	await seconds(0.2)
	d = _drops()[0]
	d.index = ak
	await _step_to(d.global_position)
	check(_drops().size() == 1 and player._reserve[ak] == Weapons.LIST[ak].max_reserve, "full of ammo: it stays on the ground")

	# A new gun: swaps with the one in hand.
	await _step_to(start)
	d.index = smg
	d.rounds = 14
	d.spare = 0
	player._mag[ak] = 21
	player._reserve[ak] = 60
	await _step_to(d.global_position)
	await seconds(0.8)
	check(player.weapon_index == smg and player.has_weapon(smg) and not player.has_weapon(ak) and player._mag[smg] == 14,
			"a new gun replaces the one in hand (SMG, %d loaded)" % player._mag[smg])
	var left: Array = _drops()
	check(left.size() == 1 and left[0].index == ak and left[0].rounds == 21 and left[0].spare == 60 and left[0].lifetime == 0.0,
			"the old gun is left there with its ammo, and stays")
	await seconds(0.5)
	check(player.weapon_index == smg, "standing on it doesn't swap straight back")
	var spot: Vector3 = left[0].global_position
	await _step_to(start)
	await _step_to(spot)
	await seconds(0.8)
	check(player.weapon_index == ak and player._mag[ak] == 21 and player._reserve[ak] == 60 and not player.has_weapon(smg),
			"stepping off and back takes the old gun again")

	# Not while aiming.
	await _step_to(start)
	var other: Node3D = _drops()[0]
	spot = other.global_position
	player._aim_wanted = true
	await seconds(0.4)
	await _step_to(spot)
	check(player.weapon_index == ak and _drops().size() == 1, "no swap while aiming")
	player._aim_wanted = false
	await seconds(0.8)
	check(player.weapon_index == other.index if is_instance_valid(other) else player.weapon_index == smg,
			"it swaps once the aim is dropped")


	# Holding the pistol: kept.
	for n in _drops():
		n.free()
	await _step_to(start)
	player.switch_to(pistol)
	await seconds(0.8)
	await _kill_one()
	await seconds(0.2)
	d = _drops()[0]
	d.index = rifle
	await _step_to(d.global_position)
	await seconds(0.8)
	check(player.has_weapon(pistol) and player.has_weapon(rifle) and player.weapon_index == rifle and _drops().is_empty(),
			"the pistol is never given up: the new gun is added")

	# Two new guns in one spot: one swap, not one after the other.
	for n in _drops():
		n.free()
	await _step_to(start)
	for i in Weapons.LIST.size():
		player._owned[i] = i == ak or i == pistol
	player.switch_to(ak)
	await seconds(0.8)
	var Drop: GDScript = load("res://soldiers/weapon_drop.gd")
	for gun in [smg, rifle]:
		var extra: Node3D = Drop.new()
		extra.player = player
		extra.index = gun
		extra.rounds = 10
		extra.position = start + Vector3(0, 0, -3.0)
		main.add_child(extra)
	await _step_to(start + Vector3(0, 0, -3.0))
	await seconds(1.5)
	var new_guns := [smg, rifle].filter(func(i: int) -> bool: return player.has_weapon(i))
	check(new_guns.size() == 1 and not player.has_weapon(ak) and _drops().size() == 2,
			"two guns underfoot: one swap only (%d new, %d lying)" % [new_guns.size(), _drops().size()])

	# Soldiers' guns respect unlocks.
	progress.xp = 0
	var carried := {}
	for i in 200:
		carried[main.pick_gun()] = true
	check(not carried.has("smg") and carried.has("ak"), "locked guns aren't carried (%s)" % ", ".join(carried.keys()))

	# Zombies: nothing is dropped.
	await _load(Maps.ZOMBIES)
	main._spawn_queue.append("soldier")
	main._to_spawn = 100
	main.spawn_enemy()
	var z: Node = main.enemies.get_child(0)
	z.take_damage(999, z.global_position + Vector3.UP, Vector3.BACK, false)
	await seconds(0.3)
	check(_drops().is_empty(), "Zombies mode drops no weapons")

	print("\n%s: %d failure(s)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)
