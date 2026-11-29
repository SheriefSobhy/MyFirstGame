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

var player: CharacterBody3D
var index := 0          # weapon_stats.gd LIST
var rounds := 0         # in its magazine
var spare := 0
var lifetime := 0.0     # s left; 0 = stays (the player's own gun)

var _armed := true      # false until the player has stepped off it
var _model: Node3D
var _age := 0.0


## The pickup model of a gun (medium detail at most: it lies on the floor).
static func model_for(view_model: String, quality: int) -> PackedScene:
	if not _models.has(view_model):
		_models[view_model] = load("res://assets/models/guns/%s_%s.glb" % [view_model, Types.LODS[mini(quality, 1)]])
	return _models[view_model]


func _ready() -> void:
	add_to_group(GROUP)
	var w: Dictionary = Weapons.LIST[index]
	_model = model_for(w.view_model, Settings.effective_quality()).instantiate()
	add_child(_model)
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Lying on its side, turned any way.
	_model.rotation = Vector3(PI * 0.5, randf() * TAU, 0.0)
	_model.position.y = 0.05
	var ring := MeshInstance3D.new()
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
	ring.mesh = torus
	ring.scale.y = 0.2
	ring.position.y = 0.03
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)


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
			queue_free()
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
		queue_free()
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
		var left: Node3D = (get_script() as GDScript).new()
		left.player = player
		left.index = old.index
		left.rounds = old.rounds
		left.spare = old.spare
		left.set_disarmed()
		left.position = position
		get_parent().add_child(left)
	queue_free()
