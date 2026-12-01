extends Node3D
## A bonus weapon attachment in Combat (waves and missions): a rare drop
## from a killed soldier (the attachment itself, floating and turning) or a
## crate somewhere on the map. Walking over it unlocks the attachment for
## good (Progress.unlock_attachment); soldiers_mode.gd shows the popup and
## puts it on the gun in hand if that slot is empty. Numbers:
## attachments_config.gd "Bonus unlocks".

const Cfg := preload("res://attachments_config.gd")
const Visuals := preload("res://attachment_visuals.gd")
const GROUP := "attachment_pickups"
const CRATE_COLOR := Color(0.24, 0.27, 0.18)
const BAND_COLOR := Color(0.2, 0.6, 0.85)

var player: CharacterBody3D
var id := ""            # attachments_config.gd LIST
var crate := false      # a crate (stays) or a loose drop (goes after DROP_LIFETIME)

static var _rings: Array = [null, null]   # loose drop, crate (_ring)

var _lifetime := 0.0
var _item: Node3D
var _t := 0.0


func _ready() -> void:
	add_to_group(GROUP)
	name = "AttachmentCrate" if crate else "AttachmentDrop"
	_lifetime = 0.0 if crate else Cfg.DROP_LIFETIME
	if crate:
		_build_crate()
	else:
		_item = Visuals.piece(id)
		_item.scale = Vector3.ONE * 4.0   # life size is a few cm: big enough to spot
		_item.position.y = 0.55
		add_child(_item)
	var ring := MeshInstance3D.new()
	ring.mesh = _ring(crate)
	ring.scale.y = 0.2
	ring.position.y = 0.03
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)


# The glowing ring round it (one mesh and material each for loose drops and
# crates, shared: a drop builds no new material mid-fight).
static func _ring(for_crate: bool) -> TorusMesh:
	var key := int(for_crate)
	if _rings[key] == null:
		var torus := TorusMesh.new()
		torus.inner_radius = 0.5 if for_crate else 0.4
		torus.outer_radius = torus.inner_radius + 0.05
		torus.rings = 24
		torus.ring_segments = 3
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Cfg.DROP_RING
		torus.material = m
		_rings[key] = torus
	return _rings[key]


# An olive crate with a blue band and a lid.
func _build_crate() -> void:
	var body := _box(Vector3(0.62, 0.32, 0.4), Vector3(0, 0.16, 0), CRATE_COLOR)
	_box(Vector3(0.66, 0.06, 0.44), Vector3(0, 0.35, 0), CRATE_COLOR.darkened(0.25))
	_box(Vector3(0.1, 0.33, 0.41), Vector3(0, 0.165, 0), BAND_COLOR)
	_box(Vector3(0.05, 0.03, 0.12), Vector3(0.24, 0.39, 0), Color(0.08, 0.08, 0.08))
	body.name = "CrateBody"


func _box(size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	mi.material_override = m
	mi.position = at
	add_child(mi)
	return mi


func _physics_process(delta: float) -> void:
	_t += delta
	if _item:
		_item.rotation.y = _t * 1.6
		_item.position.y = 0.55 + sin(_t * 2.5) * 0.06
	if _lifetime > 0.0:
		_lifetime -= delta
		if _lifetime <= 0.0:
			queue_free()
			return
		visible = _lifetime > 5.0 or fmod(_lifetime, 0.4) > 0.15
	if player == null or not is_instance_valid(player) or player.is_dead:
		return
	var to := player.global_position - global_position
	if Vector2(to.x, to.z).length() < Cfg.PICKUP_RADIUS and absf(to.y) < 1.6:
		_take()


func _take() -> void:
	if not Progress.unlock_attachment(id):
		player.message.emit("%s (already owned)" % Cfg.display_name(id))
	queue_free()
