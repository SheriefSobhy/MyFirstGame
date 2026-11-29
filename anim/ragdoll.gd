extends Node
## Settings > Animations: New, High quality only: a dead Combat soldier goes
## limp RAGDOLL_DELAY s into its death clip (tactical_soldier.gd). Visual
## only: the physical bones are on no collision layer (bullets, the player
## and enemies never touch them) and land only on the level
## (RAGDOLL_LAYER_MASK); they never collide with each other.
## At most RAGDOLL_MAX simulate at once (the others keep the clip). After
## RAGDOLL_TIME s it counts as settled (its bodies sleep); when the corpse
## sinks (enemy.gd CORPSE_TIME) its bones lose their collision and sink
## slowly through the floor, and everything goes with the body.

const Cfg := preload("res://anim/motion_config.gd")
## Bone -> [the bone its body reaches to (length / direction), cone swing
## limit (degrees, 0 = the root), capsule radius (m)].
const BONES := {
	"Hips": ["Spine1", 0.0, 0.14],
	"Spine2": ["Neck", 25.0, 0.15],
	"Head": ["HeadTop_End", 35.0, 0.1],
	"LeftArm": ["LeftForeArm", 70.0, 0.055],
	"LeftForeArm": ["LeftHand", 60.0, 0.045],
	"RightArm": ["RightForeArm", 70.0, 0.055],
	"RightForeArm": ["RightHand", 60.0, 0.045],
	"LeftUpLeg": ["LeftLeg", 50.0, 0.075],
	"LeftLeg": ["LeftFoot", 60.0, 0.06],
	"RightUpLeg": ["RightLeg", 50.0, 0.075],
	"RightLeg": ["RightFoot", 60.0, 0.06],
}

static var _live: Array = []   # Ragdoll nodes still simulating (< RAGDOLL_TIME)

var sim: PhysicalBoneSimulator3D
var bones: Array[PhysicalBone3D] = []
var _age := 0.0
var _sink_at := INF
var _sinking := false


## How many ragdolls are simulating now.
static func active_count() -> int:
	_live = _live.filter(func(r: Variant) -> bool: return is_instance_valid(r) and r._age < Cfg.RAGDOLL_TIME)
	return _live.size()


## Whether a new one may start (High quality, fewer than RAGDOLL_MAX).
static func allowed() -> bool:
	var settings: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Settings")
	return settings != null and settings.effective_quality() == 2 and active_count() < Cfg.RAGDOLL_MAX  # 2 = High


## Makes the skeleton limp; `push` = m/s along the hit (world). `sink_in` =
## s until the corpse sinks. Returns the node (a child of `owner_body`), or
## null when not allowed.
static func start(owner_body: Node3D, skel: Skeleton3D, push: Vector3, sink_in: float) -> Node:
	if not allowed() or skel == null or not skel.is_inside_tree():
		return null
	var r: Node = load("res://anim/ragdoll.gd").new()
	r.name = "Ragdoll"
	owner_body.add_child(r)
	r._build(skel)
	r._sink_at = sink_in
	for b: PhysicalBone3D in r.bones:
		b.linear_velocity = push + Vector3.DOWN * 0.5
	_live.append(r)
	return r


func _build(skel: Skeleton3D) -> void:
	sim = PhysicalBoneSimulator3D.new()
	sim.name = "PhysicalBones"
	skel.add_child(sim)
	var units := 1.0 / maxf(skel.global_basis.get_scale().x, 0.001)  # skeleton units per metre
	for bone_name: String in BONES:
		var def: Array = BONES[bone_name]
		var b := skel.find_bone(bone_name)
		var c := skel.find_bone(def[0])
		if b < 0 or c < 0:
			continue
		# The child's offset in the bone's own frame: the body runs along it.
		var child_rest: Vector3 = skel.get_bone_global_rest(b).affine_inverse() * skel.get_bone_global_rest(c).origin
		var length := maxf(child_rest.length(), 0.02)
		var pb := PhysicalBone3D.new()
		pb.name = "PB_" + bone_name
		pb.bone_name = bone_name
		pb.collision_layer = 0
		pb.collision_mask = Cfg.RAGDOLL_LAYER_MASK
		pb.mass = 3.0 if bone_name in ["Hips", "Spine2"] else 1.2
		pb.friction = 0.9
		pb.linear_damp = 0.4
		pb.angular_damp = 2.5
		var shape := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = float(def[2]) * units
		cap.height = maxf(length, cap.radius * 2.0 + 0.01)
		shape.shape = cap
		# Capsules run along their Y; the body's -Z points down the bone.
		shape.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
		pb.add_child(shape)
		var up := Vector3.UP if absf(child_rest.normalized().dot(Vector3.UP)) < 0.95 else Vector3.BACK
		var body := Transform3D(Basis.looking_at(child_rest, up), Vector3.ZERO)
		body.origin = body.basis * Vector3(0.0, 0.0, -length * 0.5)
		pb.body_offset = body
		pb.joint_offset = Transform3D(Basis(), Vector3(0.0, 0.0, length * 0.5))
		if float(def[1]) <= 0.0:
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
		else:
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
			pb.set("joint_constraints/swing_span", float(def[1]))
			pb.set("joint_constraints/twist_span", 25.0)
		sim.add_child(pb)
		bones.append(pb)
	sim.physical_bones_start_simulation()


func _physics_process(delta: float) -> void:
	_age += delta
	if not _sinking and _age >= _sink_at:
		# The corpse sinks: through the floor, slowly.
		_sinking = true
		for b in bones:
			b.collision_mask = 0
			b.gravity_scale = 0.12
			b.linear_damp = 2.0
			b.linear_velocity = Vector3.DOWN * 0.4
