extends "res://effects/grenade.gd"
## A soldier's frag grenade (soldiers/anti_camp.gd: thrown at a camping
## player). The player's grenade model and bounce; it only hurts the player
## (GRENADE_DAMAGE within GRENADE_RADIUS m, falling off, walls block it),
## never other soldiers, and sets off barrels as any blast does. While it
## is in the air or on the ground the HUD warns (soldiers/damage_indicator.gd,
## group GROUP).

const Cfg := preload("res://soldiers/soldiers_config.gd")
const GROUP := &"enemy_grenades"

## The player it is meant for (hurt by the blast).
var victim: Node3D


func _ready() -> void:
	super._ready()
	fuse = Cfg.GRENADE_FUSE
	add_to_group(GROUP)


## The launch velocity that lands it at `to` from `from` after `flight` s
## (no air drag: a plain ballistic arc).
static func launch_velocity(from: Vector3, to: Vector3, flight: float, gravity: float) -> Vector3:
	var v := (to - from) / flight
	v.y += 0.5 * gravity * flight
	return v


func explode() -> void:
	set_physics_process(false)
	remove_from_group(GROUP)
	Blast.detonate(self, global_position, Cfg.GRENADE_RADIUS, 0, victim, Cfg.GRENADE_RADIUS, Cfg.GRENADE_DAMAGE)
	queue_free()
