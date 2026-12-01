extends Node
## Hit effects (bullet holes, impact sparks, blood) are reused instead of
## made per bullet: instancing a particle scene on every hit added 5-20 ms to
## busy frames on a phone. main.gd adds one per match ("EffectPool", filled
## while the level loads). spawn() gives an effect already in the scene (a
## parked one, or a new one when none is left); a finished effect calls
## release() instead of queue_free and waits hidden, not processing.

const NAME := "EffectPool"

var _idle := {}   # PackedScene or Script -> Array of parked effects


## An effect of `scene` (a PackedScene, or a script built in code like
## explosion.gd), in the current scene (moved to the end of it, as a new one
## would be). Without a pool (tests, tools): a new one.
static func spawn(tree: SceneTree, scene: Resource) -> Node3D:
	var root := tree.current_scene
	var pool: Node = root.get_node_or_null(NAME) if root else null
	if pool:
		return pool.take(scene)
	var fx: Node3D = _new(scene)
	root.add_child(fx)
	return fx


static func _new(scene: Resource) -> Node3D:
	return (scene as PackedScene).instantiate() if scene is PackedScene else (scene as GDScript).new()


## Back to its pool if it came from one; else freed.
static func release(fx: Node) -> void:
	var pool: Variant = fx.get_meta(&"effect_pool", null)
	if pool != null and is_instance_valid(pool) and (pool as Node).is_inside_tree():
		pool.give_back(fx)
	else:
		fx.queue_free()


## `count` parked effects of `scene` (at load).
func fill(scene: Resource, count: int) -> void:
	for i in count:
		give_back(_make(scene))


func take(scene: Resource) -> Node3D:
	var list: Array = _idle.get(scene, [])
	while not list.is_empty():
		var fx: Node3D = list.pop_back()
		if is_instance_valid(fx) and not fx.is_queued_for_deletion():
			fx.get_parent().move_child(fx, -1)
			fx.visible = true
			fx.process_mode = Node.PROCESS_MODE_INHERIT
			return fx
	return _make(scene)


func give_back(fx: Node) -> void:
	if fx.has_method("park"):
		fx.park()
	(fx as Node3D).visible = false
	fx.process_mode = Node.PROCESS_MODE_DISABLED
	var scene: Resource = fx.get_meta(&"effect_scene")
	if not _idle.has(scene):
		_idle[scene] = []
	if not (_idle[scene] as Array).has(fx):
		(_idle[scene] as Array).append(fx)


## Parked effects of `scene` (tests).
func idle_count(scene: Resource) -> int:
	return (_idle.get(scene, []) as Array).size()


func _make(scene: Resource) -> Node3D:
	var fx: Node3D = _new(scene)
	fx.set_meta(&"effect_pool", self)
	fx.set_meta(&"effect_scene", scene)
	get_parent().add_child(fx)
	return fx
