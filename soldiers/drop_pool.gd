extends Node3D
## Pickup pool for dropped guns (soldiers/weapon_drop.gd). Every drop a
## soldier can carry (soldiers_config.gd DROP_GUNS) is built while the level
## loads, drawn once (prewarm: materials and their GPU pipelines), then
## parked. A death takes a parked one and moves it into place: no scene
## instancing, mesh or material building mid-fight. Taken / expired drops
## come back. Other guns (the player's own, swapped away) are built on first
## use and pooled from then on. Numbers: soldiers_config.gd DROP_POOL.

const WeaponDrop := preload("res://soldiers/weapon_drop.gd")
const Weapons := preload("res://weapon_stats.gd")
const Cfg := preload("res://soldiers/soldiers_config.gd")

var _idle := {}   # view_model -> Array of parked drops


## Builds the drops of `weights` (view_model -> weight: DROP_GUNS), parked:
## DROP_POOL in all, split by weight, at least 2 of each.
func fill(weights: Dictionary) -> void:
	var total := 0.0
	for w: float in weights.values():
		total += w
	for gun: String in weights:
		var i := _index_of(gun)
		if i < 0:
			continue
		var n := maxi(roundi(Cfg.DROP_POOL * weights[gun] / maxf(total, 0.001)), 2)
		for k in n:
			give_back(_make(i))


## Parked drops, shown tiny at `spot` for the prewarm (`on`), or parked again.
func show_for_prewarm(on: bool, spot := Vector3.ZERO) -> void:
	for list: Array in _idle.values():
		for d: Node3D in list:
			if not is_instance_valid(d):
				continue
			d.visible = on
			d.scale = Vector3.ONE * (0.01 if on else 1.0)
			if on:
				d.global_position = spot


## A parked drop of gun `index` (built if none is left), not live yet: set
## its fields, then WeaponDrop.activate(pos).
func take(index: int) -> Node3D:
	var gun: String = Weapons.LIST[index].view_model
	var list: Array = _idle.get(gun, [])
	while not list.is_empty():
		var d: Node3D = list.pop_back()
		if is_instance_valid(d) and not d.is_queued_for_deletion():
			d.index = index
			return d
	var made := _make(index)
	return made


## A drop goes back (WeaponDrop.release).
func give_back(d: Node3D) -> void:
	d.park()
	var gun: String = d.model_gun()
	if not _idle.has(gun):
		_idle[gun] = []
	if not (_idle[gun] as Array).has(d):
		(_idle[gun] as Array).append(d)


## Parked drops of `gun` (tests).
func idle_count(gun: String) -> int:
	return (_idle.get(gun, []) as Array).filter(func(d: Node) -> bool: return is_instance_valid(d)).size()


func _make(index: int) -> Node3D:
	var d: Node3D = WeaponDrop.new()
	d.pool = self
	d.index = index
	add_child(d)   # _ready builds the model and the ring
	d.park()
	return d


static func _index_of(view_model: String) -> int:
	for i in Weapons.LIST.size():
		if Weapons.LIST[i].view_model == view_model:
			return i
	return -1
