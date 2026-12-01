extends Node3D
## A gun lying on the ground in Combat (waves and missions): a dead soldier's,
## or the one the player just swapped for it. Walking over it (soldiers_config
## .gd "Dropped weapons"):
##  - a gun the player already has: its ammo is taken;
##  - a new one: it replaces the gun in hand, which is left in its place (a
##    handgun is never given up: the new gun is simply added).
## The swap waits while the player is aiming, firing, reloading or switching.
## No buttons: it is all by walking.

const Cfg := preload("res://soldiers/soldiers_config.gd")
const Weapons := preload("res://weapon_stats.gd")
const Types := preload("res://enemy_types.gd")
const GROUP := "weapon_drops"

static var _models := {}   # view_model -> PackedScene, kept loaded
static var _ring_mesh: TorusMesh   # shared by every drop (one material)

var player: CharacterBody3D
var index := 0          # weapon_stats.gd LIST
var rounds := 0         # in its magazine
var spare := 0
var lifetime := 0.0     # s left; 0 = stays (the player's own gun)
## soldiers/drop_pool.gd when it came from there: it goes back instead of
## being freed (a soldier's death then builds nothing).
var pool: Node

var _armed := true      # false until the player has stepped off it
var _model: Node3D
var _model_gun := ""    # the view_model _model shows
var _age := 0.0


## The pickup model of a gun (medium detail at most: it lies on the floor).
static func model_for(view_model: String, quality: int) -> PackedScene:
	if not _models.has(view_model):
		_models[view_model] = load("res://assets/models/guns/%s_%s.glb" % [view_model, Types.LODS[mini(quality, 1)]])
	return _models[view_model]


static func ring_mesh() -> TorusMesh:
	if _ring_mesh == null:
		var torus := TorusMesh.new()
		torus.inner_radius = 0.46
		torus.outer_radius = 0.5
		torus.rings = 24
		torus.ring_segments = 3
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Cfg.DROP_RING
		torus.material = m
		_ring_mesh = torus
	return _ring_mesh


func _ready() -> void:
	if pool == null:
		add_to_group(GROUP)   # made on the spot (no pool): live at once
	build(Weapons.LIST[index].view_model)
	if get_node_or_null("Ring") == null:
		var ring := MeshInstance3D.new()
		ring.name = "Ring"
		ring.mesh = ring_mesh()
		ring.scale.y = 0.2
		ring.position.y = 0.03
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
	if pool == null:
		_lie_down()   # pooled ones: when they're put in place (activate)


## The gun model for `view_model` (kept while it stays the same gun).
func build(view_model: String) -> void:
	if _model != null and _model_gun == view_model:
		return
	if _model != null:
		_model.queue_free()
	_model = model_for(view_model, Settings.effective_quality()).instantiate()
	_model_gun = view_model
	add_child(_model)
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The gun model it shows (soldiers/drop_pool.gd sorts idle drops by it).
func model_gun() -> String:
	return _model_gun


# Lying on its side, turned any way.
func _lie_down() -> void:
	if _model != null:
		_model.rotation = Vector3(PI * 0.5, randf() * TAU, 0.0)
		_model.position.y = 0.05


## A pooled drop goes live at `pos` (the fields set before this call).
func activate(pos: Vector3) -> void:
	build(Weapons.LIST[index].view_model)
	_lie_down()
	_armed = true
	_age = 0.0
	scale = Vector3.ONE
	global_position = pos
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	add_to_group(GROUP)


## Taken or gone: back to the pool (hidden, idle), or freed without one.
func release() -> void:
	if pool != null and is_instance_valid(pool):
		pool.give_back(self)
	else:
		queue_free()


## Idle in the pool: hidden, no processing, not in the group.
func park() -> void:
	remove_from_group(GROUP)
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	player = null
	lifetime = 0.0
	rounds = 0
	spare = 0


## The gun the player swapped away: not picked up again until stepped off.
func set_disarmed() -> void:
	_armed = false


func _in_reach() -> bool:
	var to := player.global_position - global_position
	return Vector2(to.x, to.z).length() < Cfg.DROP_RADIUS and absf(to.y) < 1.5


func _physics_process(delta: float) -> void:
	_age += delta
	if lifetime > 0.0:
		lifetime -= delta
		if lifetime <= 0.0:
			release()
			return
		# Blinks before it goes.
		visible = lifetime > Cfg.DROP_BLINK or fmod(lifetime, 0.4) > 0.15
	if player == null or player.is_dead:
		return
	if not _in_reach():
		_armed = true
		return
	if _armed and _age > Cfg.DROP_DELAY:
		_take()


func _take() -> void:
	var w: Dictionary = Weapons.LIST[index]
	if player.has_weapon(index):
		var got: int = player.take_rounds(index, rounds + spare)
		if got <= 0:
			return          # full: it stays
		player.message.emit("+%d %s ammo" % [got, w.name])
		release()
		return
	if not player.can_swap_weapon():
		return
	var old: Dictionary = player.swap_in_weapon(index, rounds, spare)
	# One swap per visit: other new guns underfoot wait until stepped off.
	for other: Node in get_tree().get_nodes_in_group(GROUP):
		if other != self and not player.has_weapon(other.index) and other._in_reach():
			other.set_disarmed()
	player.message.emit("Picked up %s" % w.name)
	if not old.is_empty():
		var pooled := pool != null and is_instance_valid(pool)
		var left: Node3D = pool.take(old.index) if pooled else (get_script() as GDScript).new()
		left.player = player
		left.index = old.index
		left.rounds = old.rounds
		left.spare = old.spare
		left.lifetime = 0.0
		if pooled:
			left.activate(global_position)
		else:
			left.position = position
			get_parent().add_child(left)
		left.set_disarmed()
	release()
