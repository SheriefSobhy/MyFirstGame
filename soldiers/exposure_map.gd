extends Node
## Which parts of the soldiers' navmesh the player can see (Combat waves and
## missions; made by soldiers_mode.gd). The navmesh is cut into EXPOSURE_CELL
## m cells once; every EXPOSURE_REFRESH s a sweep casts one ray per cell
## within EXPOSURE_RANGE m from the team's estimate of the player's eyes
## (anti_camp.gd intel_position: never the true position when they don't
## know it), EXPOSURE_BUDGET rays a physics frame, and swaps the result in
## when done. Soldiers add EXPOSED_COST per metre in sight to a route
## (tactical_soldier.gd route_cost), so they take covered approaches and
## hold before a stretch that is all in sight. Numbers: soldiers_config.gd.

const Cfg := preload("res://soldiers/soldiers_config.gd")

var mode: Node
## Where the last finished sweep looked from (INF = nothing known: no cell
## counts as exposed).
var source := Vector3.INF
var _origin := Vector2.ZERO
var _size := Vector2i.ZERO
var _cells: PackedVector3Array = PackedVector3Array()  # on the navmesh
var _index := {}                    # Vector2i -> cell index
var _exposed := PackedByteArray()   # per cell, from the last sweep
var _next := PackedByteArray()
var _sweep_from := Vector3.INF
var _sweep_at := -1
var _since := 99.0
var _built := false
var _exclude: Array[RID] = []
## For tests / the debug view: finished sweeps, cells in sight.
var sweeps := 0
var exposed_count := 0


func _physics_process(delta: float) -> void:
	_since += delta
	if not _built:
		if mode == null or not mode.navmesh_ready():
			return
		_build()
	if _sweep_at < 0:
		if _since < Cfg.EXPOSURE_REFRESH:
			return
		var from: Vector3 = mode.anti_camp.intel_position() if mode.anti_camp else Vector3.INF
		if from == Vector3.INF:
			if source != Vector3.INF:
				source = Vector3.INF
				exposed_count = 0
			return
		_since = 0.0
		_sweep_from = from + Vector3.UP * 1.6
		_sweep_at = 0
		_next.resize(_cells.size())
		_next.fill(0)
		_exclude = []
		for e in get_tree().get_nodes_in_group("enemies"):
			if e is CollisionObject3D:
				_exclude.append((e as CollisionObject3D).get_rid())
		if mode.player:
			_exclude.append(mode.player.get_rid())
	_continue_sweep()


## Sweeps now, all at once (tests): from `pos` (feet).
func sweep_now(pos: Vector3) -> void:
	if not _built:
		_build()
	_sweep_from = pos + Vector3.UP * 1.6
	_sweep_at = 0
	_next.resize(_cells.size())
	_next.fill(0)
	while _sweep_at >= 0:
		_continue_sweep(1 << 30)


func _continue_sweep(budget := Cfg.EXPOSURE_BUDGET) -> void:
	var space: PhysicsDirectSpaceState3D = mode.get_world_3d().direct_space_state
	var n := 0
	var range2 := Cfg.EXPOSURE_RANGE * Cfg.EXPOSURE_RANGE
	while _sweep_at < _cells.size() and n < budget:
		var c := _cells[_sweep_at]
		var to := c + Vector3.UP * 1.4
		if to.distance_squared_to(_sweep_from) <= range2:
			n += 1
			var q := PhysicsRayQueryParameters3D.create(_sweep_from, to, 1, _exclude)
			if space.intersect_ray(q).is_empty():
				_next[_sweep_at] = 1
		_sweep_at += 1
	if _sweep_at >= _cells.size():
		var t := _exposed
		_exposed = _next
		_next = t
		source = _sweep_from - Vector3.UP * 1.6
		_sweep_at = -1
		sweeps += 1
		exposed_count = 0
		for b in _exposed:
			exposed_count += b


func _build() -> void:
	_built = true
	var region: NavigationRegion3D = mode.nav_region(1)
	if region == null or region.navigation_mesh == null:
		return
	var verts := region.navigation_mesh.get_vertices()
	if verts.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in verts:
		var g := region.global_transform * v
		lo = Vector2(minf(lo.x, g.x), minf(lo.y, g.z))
		hi = Vector2(maxf(hi.x, g.x), maxf(hi.y, g.z))
	_origin = lo
	_size = Vector2i(ceili((hi.x - lo.x) / Cfg.EXPOSURE_CELL) + 1, ceili((hi.y - lo.y) / Cfg.EXPOSURE_CELL) + 1)
	var rid := region.get_rid()
	for x in _size.x:
		for z in _size.y:
			var want := Vector3(_origin.x + (x + 0.5) * Cfg.EXPOSURE_CELL, 0.0, _origin.y + (z + 0.5) * Cfg.EXPOSURE_CELL)
			var p := NavigationServer3D.region_get_closest_point(rid, want)
			if Vector2(p.x - want.x, p.z - want.z).length() > Cfg.EXPOSURE_CELL * 0.6:
				continue
			_index[Vector2i(x, z)] = _cells.size()
			_cells.append(p)
	_exposed.resize(_cells.size())
	_exposed.fill(0)


## True if the player (where the team thinks they are) can see a soldier at `pos`.
func is_exposed(pos: Vector3) -> bool:
	if source == Vector3.INF or _cells.is_empty():
		return false
	var k := Vector2i(floori((pos.x - _origin.x) / Cfg.EXPOSURE_CELL), floori((pos.z - _origin.y) / Cfg.EXPOSURE_CELL))
	var i: int = _index.get(k, -1)
	return i >= 0 and _exposed[i] == 1


## Metres of `path` in sight (sampled every metre).
func exposed_length(path: PackedVector3Array) -> float:
	if source == Vector3.INF:
		return 0.0
	var total := 0.0
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var l := a.distance_to(b)
		var steps := maxi(int(l), 1)
		for s in steps:
			if is_exposed(a.lerp(b, (s + 0.5) / steps)):
				total += l / steps
	return total


## Cells checked (tests).
func cell_count() -> int:
	return _cells.size()
