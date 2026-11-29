extends Node3D
## The player's body in third person (Settings > Camera: TPP). player.gd
## makes it (child of the player, so it turns with the view) and calls the
## API below; every frame it reads the player's state.
##
## Model: the Mixamo soldier (enemy soldier LODs, by graphics quality) with
## the player's look (tint, helmet, backpack, armband: tps_config.gd).
## Animation (AnimationTree built here, clips from player_anims.res):
##   legs   Transition: idle (aim idle; strafe clips for the turn-in-place
##          step), fwd (walk -> run by speed), back (walk back -> the run
##          backwards), crouch (crouch idle .. crouched walk), air (the jump
##          clip held by seek), death. One clip per direction: the legs turn
##          to the way they move (tps_rig.gd leg_yaw), each clip playing at
##          ground speed / its own speed (no foot sliding)
##   upper  Transition rifle (aim idle) | pistol (Pistol Idle .. Pistol Walk),
##          then Blend2 mixes for the reload and grenade clips
##   layer  Blend2 filtered to Spine and everything above: upper over legs
##          (off while sprinting: the whole run clip, rifle carried low)
## tps_rig.gd adds the procedural part (upper posture, twist limit, aim, gun,
## hands, recoil, leg turn).
## Guns: one weapon_view.gd per weapon (a detail level below the first-person
## one), in a top_level holder the rig places; muzzle and port come from it.

const Cfg := preload("res://tps/tps_config.gd")
const Rig := preload("res://tps/tps_rig.gd")
const Types := preload("res://enemy_types.gd")
const Weapons := preload("res://weapon_stats.gd")
const WeaponView := preload("res://weapon_view.gd")
const WeaponModel := preload("res://weapon_model.gd")

const P_LEGS := &"parameters/legs/transition_request"
const P_TURN := &"parameters/idle/blend_position"
const P_CROUCH := &"parameters/crouch/blend_position"
const P_CROUCH_SPEED := &"parameters/crouch_speed/scale"
const P_JUMP_SEEK := &"parameters/jump_seek/seek_request"
const P_UPPER := &"parameters/upper/transition_request"
const P_PISTOL := &"parameters/pistol/blend_position"
const P_RELOAD := &"parameters/reload_mix/blend_amount"
const P_RELOAD_SEEK := &"parameters/reload_seek/seek_request"
const P_RELOAD_SPEED := &"parameters/reload_speed/scale"
const P_GRENADE := &"parameters/grenade_mix/blend_amount"
const P_GRENADE_SEEK := &"parameters/grenade_seek/seek_request"
const P_GRENADE_SPEED := &"parameters/grenade_speed/scale"
const P_LAYER := &"parameters/layer/blend_amount"

var player: Node3D
var model: Node3D
var skel: Skeleton3D
var rig: Node
var tree: AnimationTree
var muzzle_flash_scale := 1.0

var _views: Array[Node3D] = []      # weapon_view.gd per weapon (TPP copies)
var _holders: Array[Node3D] = []
var _muzzles: Array[Node3D] = []
var _index := -1
var _tilt: Node3D                    # weapon_view.reload's tilt node (unused here)
var _clip_speed := {}
var _legs := ""
var _upper := ""
var _gait := "fwd"                   # last moving gait: "fwd" / "back"
var _run_mix := 0.0                  # walk (0) .. run (1)
var _turn_step := 0.0                # side-step blend while turning on the spot
var _crouch_blend := 0.0
var _anim_scale := 1.0
var _leg_offset := 0.0               # rad, legs' yaw - body's (+ = left)
var _leg_turning := false
var _air_time := 0.0
var _land_left := 0.0                # s of the landing knee bend still to play
var _last_yaw := 0.0
## The rifle stance's chest yaw from the aim (skeleton yaw, + = left: the
## Mixamo aim turns it right), from the aim clip; picks the gait.
var chest_yaw := 0.0
var _hips_track := {}                # clip -> Hips rotation track
var _reload_time := 1.0
var _reload_left := 0.0              # s of the reload clip still to play
var _reload_mix := 0.0
var _grenade := ""                   # "", "hold", "throw"
var _grenade_left := 0.0
var _grenade_mix := 0.0
var _lower := 0.0
var _weights := {"gun": 1.0, "Right": 1.0, "Left": 1.0}
var _tracer: MeshInstance3D
var _tracer_mat: StandardMaterial3D
var _tracer_from := Vector3.ZERO
var _tracer_to := Vector3.ZERO
var _tracer_head := 0.0              # m flown by the streak's front
var _tracer_age := 0.0
var _shots := 0                      # since the weapon came out (tracer every Nth)
var _body_visible := true
var _head_gear: Array[Node3D] = []   # helmet, backpack: hidden in the sight view
var _sight_arms: Array[Node3D] = []  # high-detail arms: shown in the sight view
var _bodies: Array = []              # [mesh instance, full mesh, mesh without arms]
var _sight_look := false
var aim_point := Vector3.ZERO
## Bone positions (world) with the rig applied: the modified pose only
## exists during skeleton_updated, so it is read there (feet, hands; tests).
var posed := {}
const POSED_BONES := ["RightHand", "LeftHand", "LeftToeBase", "RightToeBase", "Hips", "Neck"]


func setup(p: Node3D) -> void:
	player = p
	name = "TpsCharacter"
	var q: int = Settings.effective_quality()
	model = load("%s%s_%s.glb" % [Types.MODEL_DIR, Cfg.MESH, Types.LODS[clampi(q, 0, 2)]]).instantiate()
	model.name = "Model"
	add_child(model)
	model.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * Cfg.MODEL_SCALE), Vector3.ZERO)
	skel = model.find_children("*", "Skeleton3D", true, false)[0]
	_recolor()
	_add_gear()
	var lib: AnimationLibrary = load(Cfg.ANIMS)
	for k: String in ["walk", "walk_back", "walk_left", "walk_right", "run", "crouch_walk"]:
		_clip_speed[k] = maxf(lib.get_animation(k).get_meta("ground_speed", 1.0), 0.1) * Cfg.MODEL_SCALE
	for k: String in ["aim", "pistol_idle", "pistol_walk", "reload", "grenade"]:
		var a := lib.get_animation(k)
		_hips_track[k] = [a, a.find_track(NodePath("Skeleton3D:Hips"), Animation.TYPE_ROTATION_3D)]
	chest_yaw = _stance_yaw(lib.get_animation("aim"))
	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	model.add_child(tree)
	tree.root_node = tree.get_path_to(skel.get_parent())
	tree.add_animation_library(&"", lib)
	tree.tree_root = _build_tree()
	tree.active = true
	_set_legs("idle")
	_set_upper("rifle")
	tree.set(P_LAYER, 1.0)
	tree.set(P_JUMP_SEEK, Cfg.JUMP_TAKEOFF)
	tree.set(&"parameters/jump_hold/scale", 0.0)
	_last_yaw = player.global_rotation.y
	rig = Rig.new()
	rig.name = "TpsRig"
	skel.add_child(rig)
	skel.skeleton_updated.connect(_on_skeleton_updated)
	_tilt = Node3D.new()
	_tilt.name = "ReloadTilt"
	add_child(_tilt)
	# The first-person detail level: the sight view shows these guns up close.
	for i in Weapons.LIST.size():
		_add_gun(Weapons.LIST[i], q, i)
	_add_sight_arms(q)
	_tracer = _beam()


# --- Look ----------------------------------------------------------------------

func _recolor() -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if src == null:
				continue
			var m := src.duplicate() as BaseMaterial3D
			m.albedo_color = src.albedo_color * Cfg.TINT
			mi.set_surface_override_material(s, m)


static func _mat(c: Color, rough := 0.7) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


# Helmet on the head, a backpack on the chest bone, an armband on the left
# arm (bone space: y along the bone).
func _add_gear() -> void:
	var helmet := SphereMesh.new()
	helmet.radius = 0.135
	helmet.height = 0.135
	helmet.is_hemisphere = true
	helmet.radial_segments = 16
	helmet.rings = 4
	helmet.material = _mat(Cfg.HELMET_COLOR, 0.82)  # matte paint, no plastic shine
	_head_gear.append(_attach("Head", helmet, Vector3(0.0, 0.1, 0.01), Vector3(0.92, 0.8, 1.02)))
	_add_backpack()
	var band := CylinderMesh.new()
	band.top_radius = 0.058
	band.bottom_radius = 0.058
	band.height = 0.05
	band.radial_segments = 10
	band.rings = 1
	var band_mat := _mat(Cfg.BAND_COLOR, 0.4)
	band_mat.emission_enabled = true
	band_mat.emission = Cfg.BAND_COLOR * 0.4
	band.material = band_mat
	_attach("LeftArm", band, Vector3(0.0, 0.1, 0.0), Vector3.ONE)


# The backpack model (detail level by graphics quality) on the chest bone,
# placed from the bone's rest pose (Cfg.PACK_OFFSET is skeleton space).
func _add_backpack() -> void:
	var q := clampi(Settings.effective_quality(), 0, 2)
	var pack: Node3D = load(Cfg.PACK_SCENE % Types.LODS[q]).instantiate()
	pack.name = "Backpack"
	var b := BoneAttachment3D.new()
	b.name = "Gear_Spine2"
	b.bone_name = "Spine2"
	skel.add_child(b)
	b.add_child(pack)
	_head_gear.append(pack)
	var rest := skel.get_bone_global_rest(skel.find_bone("Spine2"))
	var at := Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(Cfg.PACK_TILT)), rest.origin + Cfg.PACK_OFFSET)
	pack.transform = rest.affine_inverse() * at.scaled_local(Vector3.ONE * Cfg.PACK_SIZE)


func _attach(bone: String, mesh: Mesh, at: Vector3, scale: Vector3) -> MeshInstance3D:
	var b := BoneAttachment3D.new()
	b.name = "Gear_" + bone
	b.bone_name = bone
	skel.add_child(b)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.scale = scale
	b.add_child(mi)
	return mi


# The first-person arms (assets/models/arms/arms_<lod>.glb, build_arms.py:
# their own 2K / 1K colour and normal map, so the sleeves and hands are sharp
# up close), skinned onto this skeleton by bone name: same source mesh, so
# they sit exactly where the body's arms are. Shown only in the sight view,
# with the body's own (low resolution) arm faces taken out, so nothing
# intersects.
func _add_sight_arms(q: int) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.skin != null and mi.mesh is ArrayMesh:
			_bodies.append([mi, mi.mesh, _without_arms(mi.mesh, mi.skin)])
	var lod: String = Types.LODS[clampi(q, 0, 2)]
	var src: Node3D = load(Cfg.SIGHT_ARMS % lod).instantiate()
	for mi: MeshInstance3D in src.find_children("*", "MeshInstance3D", true, false):
		mi.get_parent().remove_child(mi)
		mi.owner = null
		skel.add_child(mi)
		mi.transform = Transform3D.IDENTITY
		mi.skeleton = NodePath("..")
		mi.custom_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
		for s in mi.mesh.get_surface_count():
			var m := (mi.get_active_material(s) as BaseMaterial3D).duplicate() as BaseMaterial3D
			m.albedo_color = m.albedo_color * Cfg.TINT
			mi.set_surface_override_material(s, m)
		mi.visible = false
		_sight_arms.append(mi)
	src.free()


# A copy of a body mesh without the triangles skinned to the arms (all three
# vertices mostly on upper arm / forearm / hand bones, the same rule
# build_arms.py uses to cut the arms out).
func _without_arms(mesh: ArrayMesh, skin: Skin) -> ArrayMesh:
	var arm_binds := {}
	for i in skin.get_bind_count():
		var bone := String(skin.get_bind_name(i))
		if bone == "":
			bone = skel.get_bone_name(skin.get_bind_bone(i))
		for prefix: String in ["LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm", "RightHand"]:
			if bone.begins_with(prefix):
				arm_binds[i] = true
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var per := bones.size() / maxi(count, 1)
		var on_arm := PackedByteArray()
		on_arm.resize(count)
		for v in count:
			var w := 0.0
			for k in per:
				if arm_binds.has(bones[v * per + k]):
					w += weights[v * per + k]
			on_arm[v] = 1 if w > 0.5 else 0
		var kept := PackedInt32Array()
		for t in range(0, indices.size(), 3):
			if on_arm[indices[t]] + on_arm[indices[t + 1]] + on_arm[indices[t + 2]] < 3:
				kept.append(indices[t])
				kept.append(indices[t + 1])
				kept.append(indices[t + 2])
		arrays[Mesh.ARRAY_INDEX] = kept
		var flags := mesh.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
	return out


## Sight view: head, helmet and backpack hidden (the rig collapses the head
## bone), the high-detail arms on in place of the body's.
func _set_sight_look(on: bool) -> void:
	if on == _sight_look:
		return
	_sight_look = on
	for n: Node3D in _head_gear:
		n.visible = not on
	for b: Array in _bodies:
		_swap_mesh(b[0], b[2] if on else b[1])
	for g: Node3D in _sight_arms:
		g.visible = on


# Changing the mesh drops the per-surface overrides (the tint): put them back.
func _swap_mesh(mi: MeshInstance3D, mesh: Mesh) -> void:
	var mats: Array[Material] = []
	for s in mi.get_surface_override_material_count():
		mats.append(mi.get_surface_override_material(s))
	mi.mesh = mesh
	for s in mi.get_surface_override_material_count():
		mi.set_surface_override_material(s, mats[s])


# --- Guns ------------------------------------------------------------------------

func _add_gun(w: Dictionary, quality: int, index: int) -> void:
	var holder := Node3D.new()
	holder.name = "Gun_" + str(w.view_model)
	holder.top_level = true
	holder.visible = false
	add_child(holder)
	var view: Node3D = WeaponView.new()
	holder.add_child(view)
	# The same attachments as the first-person gun (sights, muzzle, grip...).
	view.setup(w, quality, player.attachments_of(index))
	var m := Node3D.new()
	m.name = "Muzzle"
	m.position = view.muzzle_point
	view.add_child(m)
	_holders.append(holder)
	_views.append(view)
	_muzzles.append(m)


## Weapon `index`'s attachments changed (player.gd set_attachment).
func apply_attachments(index: int) -> void:
	var view: Node3D = _views[index]
	view.apply_attachments(player.attachments_of(index))
	_muzzles[index].position = view.muzzle_point


func show_weapon(index: int) -> void:
	if _index >= 0 and _index != index:
		_views[_index].reset()
	if _index != index:
		_shots = 0
	_index = index
	for i in _holders.size():
		_holders[i].visible = i == index and _body_visible
	rig.gun = _holders[index]
	rig.view = _views[index]
	rig.hold = Weapons.LIST[index].hold


func view() -> Node3D:
	return _views[_index]


func muzzle() -> Node3D:
	return _muzzles[_index]


func port() -> Node3D:
	return _views[_index].port


func views() -> Array[Node3D]:
	return _views


## Every gun shown for a moment (shader warm-up while the level loads).
func show_all_guns(on: bool) -> void:
	for i in _holders.size():
		_holders[i].visible = (on or i == _index) and _body_visible


## The body and gun hidden (sniper scope, camera pushed into the head).
func set_body_visible(on: bool) -> void:
	if on == _body_visible:
		return
	_body_visible = on
	model.visible = on
	if _index >= 0:
		_holders[_index].visible = on


func is_body_visible() -> bool:
	return _body_visible


# --- Actions (player.gd) -----------------------------------------------------------

func fire(empty: bool) -> void:
	view().fire(empty)


func cycle(delay: float) -> void:
	view().cycle(delay)


func reload(time: float) -> void:
	view().reload(time, _tilt)
	_reload_left = time
	_reload_time = maxf(time, 0.3)
	tree.set(P_RELOAD_SEEK, 0.0)
	tree.set(P_RELOAD_SPEED, Cfg.RELOAD_CLIP / maxf(time, 0.3))


func cancel_reload() -> void:
	if _reload_left > 0.0:
		view().reset()
	_reload_left = 0.0


func grenade_hold() -> void:
	_grenade = "hold"
	tree.set(P_GRENADE_SEEK, Cfg.GRENADE_HOLD)
	tree.set(P_GRENADE_SPEED, 0.0)


func grenade_throw() -> void:
	_grenade = "throw"
	_grenade_left = (Cfg.GRENADE_END - Cfg.GRENADE_THROW) / Cfg.GRENADE_RATE
	tree.set(P_GRENADE_SEEK, Cfg.GRENADE_THROW)
	tree.set(P_GRENADE_SPEED, Cfg.GRENADE_RATE)


func grenade_cancel() -> void:
	_grenade = ""


## A shot towards `to`: every Nth one draws a tracer from the muzzle.
func tracer(to: Vector3) -> void:
	var every: int = Weapons.LIST[_index].get("tracer_every", Cfg.TRACER_EVERY)
	_shots += 1
	if (_shots - 1) % every != 0:
		return
	var from := muzzle().global_position
	if from.distance_to(to) < 0.5:
		return
	_tracer_from = from
	_tracer_to = to
	_tracer_head = Cfg.TRACER_LENGTH
	_tracer_age = 0.0
	_place_tracer()


func _update_tracer(delta: float) -> void:
	if not _tracer.visible:
		return
	_tracer_age += delta
	_tracer_head += Cfg.TRACER_SPEED * delta
	_place_tracer()


# The streak between its tail and front, gone once the tail reaches the hit.
func _place_tracer() -> void:
	var d := _tracer_from.distance_to(_tracer_to)
	var tail := maxf(_tracer_head - Cfg.TRACER_LENGTH, 0.0)
	var front := minf(_tracer_head, d)
	_tracer.visible = front - tail > 0.05 and _tracer_age < Cfg.TRACER_MAX_TIME
	if not _tracer.visible:
		return
	var dir := (_tracer_to - _tracer_from) / d
	var basis := Basis.looking_at(dir, Vector3.UP) * Basis.from_scale(Vector3(1.0, 1.0, front - tail))
	_tracer.global_transform = Transform3D(basis, _tracer_from + dir * (tail + front) * 0.5)
	_tracer_mat.albedo_color.a = Cfg.TRACER_COLOR.a * (1.0 - _tracer_age / Cfg.TRACER_MAX_TIME)


func _beam() -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = Vector3(Cfg.TRACER_WIDTH, Cfg.TRACER_WIDTH, 1.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Cfg.TRACER_COLOR
	box.material = m
	_tracer_mat = m
	var mi := MeshInstance3D.new()
	mi.name = "Tracer"
	mi.mesh = box
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi


# --- Every frame -------------------------------------------------------------------

func _on_skeleton_updated() -> void:
	if not skel.is_inside_tree():
		return  # a scene change removes it while the last update is queued
	var xf := skel.global_transform
	for b: String in POSED_BONES:
		posed[b] = xf * skel.get_bone_global_pose(skel.find_bone(b)).origin
	posed["Eye"] = rig.eye


func _process(delta: float) -> void:
	if player == null or not visible:
		return
	_update_tracer(delta)
	_update_aim_point()
	var dead: bool = player.is_dead
	_update_legs(delta, dead)
	_update_upper(delta, dead)


func _update_aim_point() -> void:
	var cam: Camera3D = player.camera
	var from: Vector3 = player.shot_origin()
	var dir := -cam.global_basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * Cfg.AIM_RANGE, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	aim_point = hit.position if not hit.is_empty() else from + dir * Cfg.AIM_RANGE


func _update_legs(delta: float, dead: bool) -> void:
	var v: Vector3 = player.velocity
	var b := player.global_basis
	var local := Vector2(v.dot(b.x), v.dot(-b.z))
	var speed := local.length()
	var on_floor: bool = player.is_on_floor()
	_land_left = maxf(_land_left - delta, 0.0)
	if on_floor and _air_time > Cfg.LAND_AIR and not player.is_aiming():
		_land_left = Cfg.LAND_TIME  # (not while aiming: the sight view follows the head)
	_air_time = 0.0 if on_floor else _air_time + delta
	var crouch: bool = player.is_crouching()
	var moving := speed > 0.3 and on_floor
	var sprinting: bool = player.sprint_blend() > 0.5
	# The legs keep their direction in the world while the view turns.
	var yaw_delta := wrapf(player.global_rotation.y - _last_yaw, -PI, PI)
	_last_yaw = player.global_rotation.y
	_leg_offset = wrapf(_leg_offset - yaw_delta, -PI, PI)
	var k := clampf(10.0 * delta, 0.0, 1.0)
	# Legs along the movement (skeleton yaw, + = left), or the opposite way.
	var along := atan2(-local.x, local.y)
	var legs := "idle"
	var want := 0.0
	var scale := 1.0
	if dead:
		legs = "death"
	elif _air_time > Cfg.AIR_DELAY:
		legs = "air"
	elif crouch or (_land_left > 0.0 and not moving):
		legs = "crouch"
	elif moving:
		var back_yaw := wrapf(along + PI, -PI, PI)
		var df := absf(wrapf(along - chest_yaw, -PI, PI))
		var db := absf(wrapf(back_yaw - chest_yaw, -PI, PI))
		if sprinting:
			_gait = "fwd"
		elif _gait == "back":
			_gait = "back" if db < df + Cfg.GAIT_HYSTERESIS else "fwd"
		else:
			_gait = "fwd" if df < db + Cfg.GAIT_HYSTERESIS else "back"
		legs = _gait
		want = along if _gait == "fwd" else back_yaw
		var run_target := smoothstep(Cfg.WALK_RUN.x, Cfg.WALK_RUN.y, speed)
		# Setting off: start at this speed's mix, not the one it stopped with.
		_run_mix = run_target if _legs != "fwd" and _legs != "back" else lerpf(_run_mix, run_target, k)
		var run_rate := clampf(speed / _clip_speed.run, Cfg.RUN_RATE.x, Cfg.RUN_RATE.y)
		if _gait == "fwd":
			tree.set(&"parameters/fwd/blend_amount", _run_mix)
			tree.set(&"parameters/fwd_walk_speed/scale", clampf(speed / _clip_speed.walk, Cfg.WALK_RATE.x, Cfg.WALK_RATE.y))
			tree.set(&"parameters/fwd_run_speed/scale", run_rate)
		else:
			var back_rate := clampf(speed / _clip_speed.walk_back, Cfg.BACK_RATE.x, Cfg.BACK_RATE.y)
			tree.set(&"parameters/back/blend_amount", _run_mix)
			tree.set(&"parameters/back_walk_speed/scale", back_rate)
			tree.set(&"parameters/back_run_speed/scale", -run_rate if Cfg.BACK_RUN
					else clampf(speed / _clip_speed.walk_back, Cfg.BACK_RATE.x, 2.8))
	_set_legs(legs)

	var turn := 0.0
	match legs:
		"fwd", "back":
			_leg_turning = false
			_leg_offset = _turn_toward(_leg_offset, want, Cfg.LEG_SLEW * delta)
		"idle":
			# Standing: the legs stay while the camera turns, then step round.
			if absf(_leg_offset) > Cfg.LEG_TURN_START:
				_leg_turning = true
			if _leg_turning:
				_leg_offset = move_toward(_leg_offset, 0.0, Cfg.LEG_TURN_RATE * delta)
				turn = signf(_leg_offset) * Cfg.LEG_TURN_STEP
				if absf(_leg_offset) < 0.05:
					_leg_turning = false
		"crouch":
			# One forward clip: the legs turn to the way they walk (backwards =
			# the clip played in reverse), the spine turns back (tps_rig.gd).
			_leg_turning = false
			if moving:
				var ang := atan2(local.x, local.y)
				var sign := 1.0
				if absf(ang) > deg_to_rad(100.0):
					ang -= PI * signf(ang)
					sign = -1.0
				_crouch_blend = lerpf(_crouch_blend, minf(speed / (0.5 * _clip_speed.crouch_walk), 1.0), k)
				scale = sign * speed / _clip_speed.crouch_walk
				_leg_offset = move_toward(_leg_offset, -ang, 8.0 * delta)
			else:
				_crouch_blend = lerpf(_crouch_blend, 0.0, k)
				_leg_offset = move_toward(_leg_offset, 0.0, 4.0 * delta)
		_:
			_leg_turning = false
			_leg_offset = move_toward(_leg_offset, 0.0, 4.0 * delta)
	_turn_step = lerpf(_turn_step, turn, k)
	tree.set(P_TURN, _turn_step)
	var s := signf(scale) * clampf(absf(scale), Cfg.WALK_RATE.x, Cfg.RUN_RATE.y)
	_anim_scale = lerpf(_anim_scale, s, k)
	tree.set(P_CROUCH, _crouch_blend)
	tree.set(P_CROUCH_SPEED, _anim_scale if legs == "crouch" and moving else 1.0)
	if legs == "air":
		tree.set(P_JUMP_SEEK, clampf(Cfg.JUMP_TAKEOFF + (_air_time - Cfg.AIR_DELAY) * Cfg.JUMP_RATE, Cfg.JUMP_TAKEOFF, Cfg.JUMP_TOP))
	rig.leg_yaw = _leg_offset


# `from` turned towards `to` by at most `step` (rad), the short way round.
static func _turn_toward(from: float, to: float, step: float) -> float:
	var d := wrapf(to - from, -PI, PI)
	return wrapf(from + clampf(d, -step, step), -PI, PI)


# The aim stance's chest direction (Spine2, skeleton yaw) in the clip's first frame.
func _stance_yaw(a: Animation) -> float:
	var q := Quaternion.IDENTITY
	for bone_name: String in ["Hips", "Spine", "Spine1", "Spine2"]:
		var bone := skel.find_bone(bone_name)
		var t := a.find_track(NodePath("Skeleton3D:" + bone_name), Animation.TYPE_ROTATION_3D)
		q = q * (a.rotation_track_interpolate(t, 0.0) if t >= 0 else skel.get_bone_rest(bone).basis.get_rotation_quaternion())
	var rest := skel.get_bone_global_rest(skel.find_bone("Spine2")).basis.get_rotation_quaternion()
	var f := (q * rest.inverse()) * Vector3.BACK
	return atan2(f.x, f.z)


# The Hips rotation of an upper-body clip at time t.
func _clip_hips(clip: String, t: float) -> Quaternion:
	var e: Array = _hips_track[clip]
	if e[1] < 0:
		return skel.get_bone_rest(skel.find_bone("Hips")).basis.get_rotation_quaternion()
	return (e[0] as Animation).rotation_track_interpolate(e[1], t)


func _update_upper(delta: float, dead: bool) -> void:
	var w: Dictionary = player.current_weapon()
	var pistol: bool = w.hold in ["handgun", "pistol"]
	_set_upper("pistol" if pistol else "rifle")
	var v: Vector3 = player.velocity
	var walk_blend := clampf(Vector2(v.x, v.z).length() / 3.0, 0.0, 1.0)
	tree.set(P_PISTOL, walk_blend)

	# Reload / grenade clip mixes and which hands hold the gun.
	var want := {"gun": 1.0, "Right": 1.0, "Left": 1.0}
	var follow := "Right"
	var reload_on := false
	if _reload_left > 0.0:
		_reload_left -= delta
		reload_on = _reload_left > 0.15
		want = {"gun": 0.0, "Right": 0.0, "Left": 1.0}
	if _grenade == "throw":
		_grenade_left -= delta
		if _grenade_left <= 0.0:
			_grenade = ""
	if _grenade != "":
		want = {"gun": 0.0, "Right": 0.0, "Left": 0.0}
		follow = "Left"
	if dead:
		want = {"gun": 0.0, "Right": 0.0, "Left": 0.0}
		_grenade = ""
		_reload_left = 0.0
	var k := clampf(Cfg.IK_BLEND * delta, 0.0, 1.0)
	for key: String in want:
		_weights[key] = lerpf(_weights[key], want[key], k)
	_reload_mix = lerpf(_reload_mix, 1.0 if reload_on else 0.0, clampf(12.0 * delta, 0.0, 1.0))
	_grenade_mix = lerpf(_grenade_mix, 1.0 if _grenade != "" else 0.0, clampf(14.0 * delta, 0.0, 1.0))
	tree.set(P_RELOAD, _reload_mix)
	tree.set(P_GRENADE, _grenade_mix)
	_lower = move_toward(_lower, 1.0 if player.is_switching() else 0.0, delta * 8.0)

	# The upper clip's own hips (rig: its posture relative to the aim), the
	# same mix as the upper branch of the tree.
	var hips := _clip_hips("aim", 0.0)
	if pistol:
		hips = _clip_hips("pistol_idle", 0.0).slerp(_clip_hips("pistol_walk", 0.0), walk_blend)
	if _reload_mix > 0.001:
		var t := Cfg.RELOAD_CLIP * clampf(1.0 - _reload_left / _reload_time, 0.0, 1.0)
		hips = hips.slerp(_clip_hips("reload", t), _reload_mix)
	if _grenade_mix > 0.001:
		var t := Cfg.GRENADE_HOLD if _grenade != "throw" else Cfg.GRENADE_END - _grenade_left * Cfg.GRENADE_RATE
		hips = hips.slerp(_clip_hips("grenade", t), _grenade_mix)
	# Sprinting (not while reloading / throwing): the whole run clip.
	var sprint: float = player.sprint_blend() * (1.0 - maxf(_reload_mix, _grenade_mix))
	var upper := 0.0 if dead else 1.0 - sprint
	tree.set(P_LAYER, 0.0 if dead else (1.0 - sprint if not pistol else 1.0))

	rig.frame = Basis(player.global_basis.x, Vector3.UP, -player.global_basis.z)
	rig.pitch = player.head.rotation.x
	rig.lean = _run_mix if _legs == "fwd" else 0.0
	rig.aim_point = aim_point
	rig.aiming = player.aim_blend()
	rig.sprint = sprint
	rig.upper = upper
	rig.upper_hips = hips
	rig.lower = _lower
	rig.recoil = player.recoil_amount()
	# Sight view: the gun goes where the first-person one would be (its own
	# recoil and sway are in sight_transform, so the shoulder kick fades out).
	var sight: float = 0.0 if dead else player.sight_blend()
	rig.sight = sight
	rig.camera = player.camera
	rig.sight_local = Transform3D(Basis(), Vector3(0.0, 0.0, sight_pull(w))) * player.sight_transform()
	rig.recoil *= 1.0 - sight
	_set_sight_look(sight > Cfg.SIGHT_HIDE)
	rig.gun_aim = _weights.gun
	rig.follow_hand = follow if _weights.gun < 0.999 or _grenade != "" else rig.follow_hand
	rig.ik = {"Right": _weights.Right, "Left": _weights.Left}


## Sight view: how far (m, + = towards the eye) the gun sits from where the
## first-person line-up puts it (Cfg.SIGHT_GRIP per hold).
static func sight_pull(w: Dictionary) -> float:
	if not Cfg.SIGHT_GRIP.has(w.hold):
		return 0.0
	return float(w.ads_distance) - float(Cfg.SIGHT_GRIP[w.hold])


func _set_legs(state: String) -> void:
	if state != _legs:
		_legs = state
		tree.set(P_LEGS, state)


func _set_upper(state: String) -> void:
	if state != _upper:
		_upper = state
		tree.set(P_UPPER, state)


# --- The tree ---------------------------------------------------------------------

func _build_tree() -> AnimationNodeBlendTree:
	var bt := AnimationNodeBlendTree.new()
	var idle := AnimationNodeBlendSpace1D.new()
	idle.min_space = -1.0
	idle.max_space = 1.0
	idle.add_blend_point(_clip("walk_left"), -1.0, -1, &"walk_left")
	idle.add_blend_point(_clip("aim"), 0.0, -1, &"aim")
	idle.add_blend_point(_clip("walk_right"), 1.0, -1, &"walk_right")
	bt.add_node(&"idle", idle)
	_gait_node(bt, "fwd", "walk", "run")
	_gait_node(bt, "back", "walk_back", "run" if Cfg.BACK_RUN else "walk_back")
	var crouch := AnimationNodeBlendSpace1D.new()
	crouch.min_space = 0.0
	crouch.max_space = 1.0
	crouch.add_blend_point(_clip("crouch"), 0.0, -1, &"crouch")
	crouch.add_blend_point(_clip("crouch_walk"), 1.0, -1, &"crouch_walk")
	bt.add_node(&"crouch", crouch)
	bt.add_node(&"crouch_speed", AnimationNodeTimeScale.new())
	bt.connect_node(&"crouch_speed", 0, &"crouch")
	bt.add_node(&"jump_clip", _clip("jump"))
	bt.add_node(&"jump_seek", AnimationNodeTimeSeek.new())
	bt.add_node(&"jump_hold", AnimationNodeTimeScale.new())
	bt.connect_node(&"jump_hold", 0, &"jump_clip")
	bt.connect_node(&"jump_seek", 0, &"jump_hold")
	bt.add_node(&"death", _clip("death"))
	var legs := AnimationNodeTransition.new()
	legs.xfade_time = Cfg.GAIT_FADE
	var inputs := ["idle", "fwd", "back", "crouch_speed", "jump_seek", "death"]
	for i in inputs.size():
		legs.add_input(["idle", "fwd", "back", "crouch", "air", "death"][i])
	bt.add_node(&"legs", legs)
	for i in inputs.size():
		bt.connect_node(&"legs", i, StringName(inputs[i]))

	var pistol := AnimationNodeBlendSpace1D.new()
	pistol.min_space = 0.0
	pistol.max_space = 1.0
	pistol.add_blend_point(_clip("pistol_idle"), 0.0, -1, &"pistol_idle")
	pistol.add_blend_point(_clip("pistol_walk"), 1.0, -1, &"pistol_walk")
	bt.add_node(&"pistol", pistol)
	bt.add_node(&"rifle", _clip("aim"))
	var upper := AnimationNodeTransition.new()
	upper.xfade_time = 0.25
	upper.add_input("rifle")
	upper.add_input("pistol")
	bt.add_node(&"upper", upper)
	bt.connect_node(&"upper", 0, &"rifle")
	bt.connect_node(&"upper", 1, &"pistol")
	_seek_chain(bt, "reload")
	bt.add_node(&"reload_mix", AnimationNodeBlend2.new())
	bt.connect_node(&"reload_mix", 0, &"upper")
	bt.connect_node(&"reload_mix", 1, &"reload_seek")
	_seek_chain(bt, "grenade")
	bt.add_node(&"grenade_mix", AnimationNodeBlend2.new())
	bt.connect_node(&"grenade_mix", 0, &"reload_mix")
	bt.connect_node(&"grenade_mix", 1, &"grenade_seek")

	var layer := AnimationNodeBlend2.new()
	layer.filter_enabled = true
	var spine := skel.find_bone("Spine")
	for b in skel.get_bone_count():
		var p := b
		while p >= 0 and p != spine:
			p = skel.get_bone_parent(p)
		if p == spine:
			layer.set_filter_path(NodePath("Skeleton3D:" + skel.get_bone_name(b)), true)
	bt.add_node(&"layer", layer)
	bt.connect_node(&"layer", 0, &"legs")
	bt.connect_node(&"layer", 1, &"grenade_mix")
	bt.connect_node(&"output", 0, &"layer")
	return bt


# A gait: <g> = Blend2 of <g>_walk_speed (TimeScale <- walk clip) and
# <g>_run_speed (TimeScale <- run clip), each clip at its own rate.
static func _gait_node(bt: AnimationNodeBlendTree, g: String, walk: String, run: String) -> void:
	for part: Array in [["walk", walk], ["run", run]]:
		var clip := StringName("%s_%s" % [g, part[0]])
		var speed := StringName("%s_%s_speed" % [g, part[0]])
		bt.add_node(clip, _clip(part[1]))
		bt.add_node(speed, AnimationNodeTimeScale.new())
		bt.connect_node(speed, 0, clip)
	bt.add_node(StringName(g), AnimationNodeBlend2.new())
	bt.connect_node(StringName(g), 0, StringName(g + "_walk_speed"))
	bt.connect_node(StringName(g), 1, StringName(g + "_run_speed"))


# clip <- <name>_speed (TimeScale) <- <name>_seek (TimeSeek)
static func _seek_chain(bt: AnimationNodeBlendTree, clip: String) -> void:
	bt.add_node(StringName(clip + "_clip"), _clip(clip))
	bt.add_node(StringName(clip + "_speed"), AnimationNodeTimeScale.new())
	bt.add_node(StringName(clip + "_seek"), AnimationNodeTimeSeek.new())
	bt.connect_node(StringName(clip + "_speed"), 0, StringName(clip + "_clip"))
	bt.connect_node(StringName(clip + "_seek"), 0, StringName(clip + "_speed"))


static func _clip(anim_name: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = anim_name
	return a
