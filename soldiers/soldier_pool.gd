extends Node
## Combat soldiers (tactical_soldier.gd, Waves and Missions) are reused
## instead of made new: making one (model, skeleton, animation tree, gun,
## effects) cost a 60-150 ms frame on a phone mid-fight. fill() builds them
## while the level loads; take() gives a parked one back as a new soldier
## (tactical_soldier.gd prepare_reuse; its _ready_again redoes what a new
## one's _ready does); its corpse comes back here when it would have been
## freed (enemy.gd CORPSE_TIME, release()), cleaned up (recycle_cleanup).
## A soldier built for other settings (graphics quality: model LOD and foot
## IK; Settings > Animations) is never reused: freed, and a new one made.

## A soldier went back into the pool (missions forget it, as if freed).
signal recycled(soldier: Node)

const SOLDIER_SCENE := preload("res://soldiers/tactical_soldier.tscn")
const TacticalSoldier := preload("res://soldiers/tactical_soldier.gd")

## Guns every pooled soldier has mounted (soldiers_config.gd DROP_GUNS).
var guns: Array = []
## For tests: soldiers made, spawns served by a parked one.
var made := 0
var reused := 0
var _parked: Array[Node] = []
var _rebuild := 0   # stale soldiers still to rebuild (refresh)
var _stale: Array[Node] = []   # built for another quality, to free (refresh)


## The settings a soldier is built for.
static func key() -> String:
	return "%d:%s" % [Settings.effective_quality(), Settings.new_animations()]


## Builds `count` soldiers (each enters the tree once, disabled and far
## below the map, for its _ready) and parks them.
func fill(count: int) -> void:
	for i in count:
		var s := _make()
		s.process_mode = Node.PROCESS_MODE_DISABLED
		s.position = Vector3(0.0, -500.0, 0.0)
		s.remove_from_group("enemies")
		add_child(s)
		s.mount_guns(guns)
		remove_child(s)
		_parked.append(s)


## How many are parked now.
func parked() -> int:
	return _parked.size()


## The graphics quality or animation set changed (Graphics Auto's pick ~10 s
## into the first match, or Settings): parked soldiers built for the old one
## are freed and rebuilt, one a frame, while the renderer is still busy with
## the switch, instead of one per spawn later.
func refresh() -> void:
	var k := key()
	for s: Node in _parked.filter(func(p: Node) -> bool: return p.pool_key != k):
		_parked.erase(s)
		_stale.append(s)


# One stale soldier freed or one new one built a frame (freeing all 8 at
# once added ~150 ms to the frame of the quality switch on an A24).
func _process(_delta: float) -> void:
	if not _stale.is_empty():
		_stale.pop_back().free()
		_rebuild += 1
	elif _rebuild > 0:
		_rebuild -= 1
		fill(1)


## A soldier to set up and add to the scene, like a new one from the scene.
func take() -> Node:
	var k := key()
	while not _parked.is_empty():
		var s: Node = _parked.pop_back()
		if s.pool_key == k:
			s.prepare_reuse()
			reused += 1
			return s
		s.free()
	return _make()


## Its corpse is done: cleaned up and parked at the end of the frame (when
## it would have been freed).
func release(s: Node) -> void:
	s.set_physics_process(false)
	s.set_process(false)
	_park.call_deferred(s)


func _park(s: Node) -> void:
	if not is_instance_valid(s):
		return
	s.recycle_cleanup()
	var parent := s.get_parent()
	if parent:
		parent.remove_child(s)
	s.set_physics_process(true)
	s.set_process(true)
	recycled.emit(s)
	if s.pool_key == key():
		_parked.append(s)
	else:
		s.free()


func _make() -> Node:
	var s: Node = SOLDIER_SCENE.instantiate()
	TacticalSoldier.capture_defaults(s)
	s.pool = self
	s.pool_key = key()
	made += 1
	return s


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for s in _parked + _stale:
			if is_instance_valid(s):
				s.free()
		_parked.clear()
		_stale.clear()
