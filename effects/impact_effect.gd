extends Node3D
## One-shot impact effect (sparks/dust or blood): fires every child particle
## emitter once, plays a random sound, then removes itself (back to the
## effects/effect_pool.gd pool when it came from one).

const EffectPool := preload("res://effects/effect_pool.gd")

## Sounds to pick from at random (optional). Played by the child "Sound" node.
@export var sounds: Array = []
## Seconds before the effect node is freed (longer than the longest particle).
@export var lifetime := 1.5

var _lifetime := -1.0    # the scene's lifetime (a reused one starts over)
var _amounts := {}       # emitter -> the scene's particle amount


## Call right after adding the effect to the scene tree.
func setup(pos: Vector3, normal: Vector3) -> void:
	if _lifetime < 0.0:
		_lifetime = lifetime
	global_position = pos + normal * 0.02
	orient_to_normal(self, normal)
	var fewer := _below_high()
	for child in get_children():
		if child is CPUParticles3D:
			if not _amounts.has(child):
				_amounts[child] = child.amount
			# Below High, half the particles: sustained fire at a nearby wall
			# kept ~50 soft dust sprites on screen (GPU overdraw spikes on phones).
			var want: int = maxi(_amounts[child] / 2, 2) if fewer else _amounts[child]
			if child.amount != want:
				child.amount = want
			child.restart()
	var sound := get_node_or_null("Sound") as AudioStreamPlayer3D
	if sound and not sounds.is_empty():
		sound.stream = sounds.pick_random()
		sound.pitch_scale = randf_range(0.9, 1.1)
		sound.play()


static func _below_high() -> bool:
	# The Settings autoload looked up at run time (test scripts preload this file).
	var settings := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Settings")
	return settings != null and settings.effective_quality() < 2


func _process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0:
		EffectPool.release(self)


## Parked in the pool: its clock starts over.
func park() -> void:
	if _lifetime >= 0.0:
		lifetime = _lifetime


## Rotates a node so its +Z axis points out of the surface along `normal`.
static func orient_to_normal(node: Node3D, normal: Vector3) -> void:
	var up := Vector3.UP if absf(normal.y) < 0.99 else Vector3.RIGHT
	node.look_at(node.global_position - normal, up)
