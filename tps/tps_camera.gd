extends RefCounted
## Third-person camera: behind and above the player's Head node (which
## keeps the yaw / pitch and the shake, so aiming feels the same as in first
## person). player.gd calls update() every frame after its own feel effects.
##  - the pivot (the head) follows with a short lag (CAM_FOLLOW);
##  - offset from Settings (defaults CAM_OFFSET), AIM blends to the aim one;
##  - a sphere cast from the pivot keeps the camera out of walls: it pulls
##    in at once and eases back out (CAM_RETURN); enemies don't push it;
##  - shoulder swap slides x to the other side;
##  - sniper scope: first person at the head, body hidden;
##  - sight attachments: the sight view glides to the eyes, then the body
##    hides and the first-person view model is shown (player.fp_sight_model).

const Cfg := preload("res://tps/tps_config.gd")

var side := 1.0            # 1 = right shoulder, -1 = left
var _side := 1.0
var _pivot := Vector3.INF
var _frac := 1.0
var _sphere := SphereShape3D.new()
var _exclude: Array[RID] = []
var _exclude_age := INF


func _init() -> void:
	_sphere.radius = Cfg.CAM_RADIUS


func swap_shoulder() -> void:
	side = -side


func reset() -> void:
	_pivot = Vector3.INF
	_frac = 1.0


## Where the camera is relative to the head (for tests).
func distance(player: Node3D) -> float:
	return player.camera.global_position.distance_to(player.head.global_position)


func update(player: Node3D, delta: float) -> void:
	var cam: Camera3D = player.camera
	var head: Node3D = player.head
	var body: Node3D = player.tps_character()
	if player.is_scoped():
		# The scope view looks from the body's eyes too (body hidden under
		# the overlay; the eye position keeps updating while hidden).
		cam.global_position = _eye(player, body)
		if body:
			body.set_body_visible(false)
		_pivot = head.global_position
		return
	_side = move_toward(_side, side, Cfg.CAM_SWAP * delta * 2.0)
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	_exclude_age += delta
	if _exclude_age > 0.25:
		_exclude_age = 0.0
		_exclude = [player.get_rid()]
		for e: Node in player.get_tree().get_nodes_in_group("enemies"):
			if e is CollisionObject3D:
				_exclude.append((e as CollisionObject3D).get_rid())

	# The pivot lags a little behind the head, never through a wall.
	var real := head.global_position
	if _pivot == Vector3.INF or _pivot.distance_to(real) > 2.0:
		_pivot = real
	_pivot = _pivot.lerp(real, clampf(1.0 - exp(-Cfg.CAM_FOLLOW * delta), 0.0, 1.0))
	if _pivot.distance_squared_to(real) > 1e-6:
		var q := PhysicsRayQueryParameters3D.create(real, _pivot, Cfg.CAM_MASK, _exclude)
		if not space.intersect_ray(q).is_empty():
			_pivot = real

	var basis := head.global_basis
	var hip := Vector3(Settings.tps_camera_value("side"), Settings.tps_camera_value("height"),
			Settings.tps_camera_value("distance"))
	var aim := Vector3(Cfg.CAM_AIM_OFFSET.x, Cfg.CAM_AIM_OFFSET.y, Settings.tps_camera_value("aim_distance"))
	var off := hip.lerp(aim, player.aim_blend())
	off.x *= smoothstep(-1.0, 1.0, _side) * 2.0 - 1.0
	var want := _pivot + basis * off
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _sphere
	params.transform = Transform3D(Basis(), _pivot)
	params.motion = want - _pivot
	params.collision_mask = Cfg.CAM_MASK
	params.exclude = _exclude
	var safe := space.cast_motion(params)[0]
	if safe < _frac:
		_frac = safe
	else:
		_frac = move_toward(_frac, safe, Cfg.CAM_RETURN * delta)
	var pos := _pivot + (want - _pivot) * _frac
	# Sight view: the camera glides to the body's eyes (its head and gear
	# hide on the way, tps_character.gd; the arms and gun stay).
	var sight: float = player.sight_blend()
	if body:
		pos.y -= body.cam_dip  # Animations New: a dip on landing
	pos = pos.lerp(_eye(player, body), sight)
	var shake := cam.rotation  # set by player.gd's feel effects
	cam.global_position = pos
	cam.rotation = shake
	if body:
		# A sight attachment: the first-person view model takes over at the eyes.
		body.set_body_visible((sight > 0.001 or pos.distance_to(real) > Cfg.CAM_MIN_DISTANCE)
				and not player.fp_sight_model())


## The body's eyes (from its posed Head bone), or the Head node without a body.
static func _eye(player: Node3D, body: Node3D) -> Vector3:
	if body and body.posed.has("Eye"):
		return body.posed.Eye
	return player.head.global_position
