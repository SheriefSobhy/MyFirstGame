extends "res://enemy.gd"
## Combat mode and missions: the Mixamo soldier that has to notice the player
## before it fights, and then fights from cover. The zombie mode's soldier
## (enemy.gd) is not changed; this script replaces its senses, movement,
## shooting and animation. Health, headshots (head_sphere / is_head_hit),
## knockback + flinch, death, navigation and the stuck handling come from
## enemy.gd unchanged. Every number: soldiers_config.gd.
##
## Perception (awareness):
##   UNAWARE     mission guards patrol round their post; Combat-wave soldiers
##               sweep the area round a rough guess of where the player is
##   SUSPICIOUS  "?": heard a gunshot / sprinting / an explosion, or glimpsed
##               the player: turns, walks to the spot, looks round, calms down
##   COMBAT      "!": the cover fight below. Seeing the player (cone + clear
##               line, range shortened by darkness / fog) fills a notice
##               meter; being shot, or a squad mate's radio report, goes
##               straight here
##   SEARCH      "?": no sight or sound of the player for LOSE_CONTACT s: goes
##               to the last known position, checks the cover nearby, back to
##               UNAWARE after SEARCH_TIME s
## A soldier that goes into combat radios the player's position to the others
## within RADIO_RANGE m, RADIO_DELAY s later (not instantly, not map-wide).
##
## Cover points come from the mode (soldiers_mode.gd get_cover_points(): spots
## beside the map's houses, containers, racks, cars, crates...; tall cover
## has a peek spot just past the corner, behind low cover the soldier
## crouches and stands up to fire over it). The combat loop:
##   FIND   pick a free cover point 6-24 m from the player that hides it from
##          the player and whose peek spot can see the player (a few rays)
##   MOVE   run there (strafing, facing the player, when they are close and in view)
##   HIDE   wait 1-2 s (crouched behind low cover), checking the player can't
##          see it; if they can (they flanked it, or came too close) it looks
##          for another cover
##   PEEK   step out to the peek spot (or stand up behind low cover); with a
##          view of the player: a short burst (AIM state), then RETURN behind
##          the cover and HIDE again; after 2-3 peeks it moves to another cover
##   OPEN   no usable cover: fights in the open like the zombie mode's
##          soldier (but with bursts) and looks for cover again soon
## Each bullet's hit chance falls with distance and when the player moves
## (hit_chance). Every shot: muzzle flash, a travelling tracer, a gunshot.
##
## Animation: an AnimationTree (shared tree, see _tree_root) blends the
## locomotion clips by velocity in the soldier's frame (relaxed / aiming idle,
## walk, walk back, strafe left / right, run), at the playback speed that
## matches the ground speed; crouch idle behind low cover, aiming idle while
## firing, the jab, death, and a hit reaction over the top.

## A bullet was fired at the player (hit = it hit them; armor may still have
## taken it). The mode shows the damage direction from `from`.
signal shot_at_player(from: Vector3, hit: bool)
## It went into combat (saw the player, was shot, got a radio report...).
signal alerted
## Hunt the Commander: reached its escape spot.
signal fled

const Cfg := preload("res://soldiers/soldiers_config.gd")
const RIFLE_SHOT := preload("res://assets/sounds/guns/ak_shot.wav")
const Mission := preload("res://missions/missions_config.gd")
const Synth := preload("res://effects/synth_sounds.gd")
const MCfg := preload("res://anim/motion_config.gd")
const ProLoco := preload("res://anim/pro_locomotion.gd")
const SoldierMotion := preload("res://anim/soldier_motion.gd")
const Ragdoll := preload("res://anim/ragdoll.gd")
const FootIK := preload("res://anim/foot_ik.gd")
const EnemyGrenade := preload("res://soldiers/enemy_grenade.gd")
const MUZZLE_BLOCKED := 1.5     # m: a wall this close to the muzzle (a corner it peeks past) = shoot from the eyes' line
const LOCO_GAITS := ["walk", "run", "sprint"]
const DEATHS := ["death_front", "death_back", "death_right", "death_left", "death_head_front",
		"death_head_back", "death_crouch_head"]

enum Tac { FIND, MOVE, HIDE, PEEK, RETURN, OPEN }
enum Aware { UNAWARE, SUSPICIOUS, COMBAT, SEARCH }

# AnimationTree parameters (see _tree_root).
const P_LOCO := &"parameters/loco/blend_position"
const P_STANCE := &"parameters/loco/stand/blend_position"
const P_LOCO_SPEED := &"parameters/loco_speed/scale"
const P_ACTION := &"parameters/action/transition_request"
const P_JAB_SPEED := &"parameters/jab_speed/scale"
const P_JAB_SEEK := &"parameters/jab_seek/seek_request"
const P_DEATH_SPEED := &"parameters/death_speed/scale"
const P_FIRE := &"parameters/fire/request"
const P_HIT := &"parameters/hit/request"
const P_HIT_SPEED := &"parameters/hit_speed/scale"

## How aware of the player it is (see the top of this file).
var awareness := Aware.COMBAT
## Spawn setting, kept from before awareness existed: false = UNAWARE, true =
## COMBAT. Reads true while fighting or searching ("has noticed the player").
var alert: bool:
	get:
		return awareness == Aware.COMBAT or awareness == Aware.SEARCH
	set(value):
		awareness = Aware.COMBAT if value else Aware.UNAWARE

## Missions (missions/mission_mode.gd) only; defaults = the Waves soldier.
## Defend: a "pusher" walks to this spot in the zone and holds it (INF = no).
var push_spot := Vector3.INF
## Mission guards: their post (patrol starts and ends there) and the way they
## look while standing at it (degrees, 0 = -Z). INF = not a guard: when
## unaware it sweeps round a guess of the player's position instead.
var guard_post := Vector3.INF
var guard_yaw := 0.0
## Rescue: the hostage; a burst goes at him with this chance (if it sees him).
var alt_target: Node3D = null
var alt_chance := 0.0
var _target: Node3D = null
## Hunt the Commander: once alert, it runs to this spot (its escape vehicle)
## at flee_speed x walking speed without stopping to fight (INF = no), and
## emits fled on arrival.
var flee_to := Vector3.INF
var flee_speed := 1.5
var _fled := false
## Share of non-headshot damage it takes (the Commander's vest). Fractions
## are rolled per hit.
var armor := 1.0
## The Commander's beret (make_commander()): follows the head every frame.
var _beret: MeshInstance3D

## Where it is in the cover loop (see the top of this file).
var tac := Tac.FIND
## The cover point it is using (an entry of the mode's cover points), or {}.
var cover: Dictionary = {}
## For tests: bullets fired, how often it left a cover because the player
## could see it there, radio reports sent.
var shots_fired := 0
var flanked_count := 0
var radio_reports := 0

var _peeks_left := 0
var _hide_left := 0.0
var _check_timer := 0.0
var _tac_time := 0.0
var _shots_left := 0
var _burst_timer := 0.0
var _muzzle_flash: MeshInstance3D
var _flash_left := 0.0
var _tracers: Array[MeshInstance3D] = []
var _tracer_runs: Array[Dictionary] = []   # per tracer: from, dir, length, travelled
var _next_tracer := 0
var _gun_sfx: AudioStreamPlayer3D
var _crouch_amount := 0.0
var _crouched_capsule := false
var _no_view: Array[Dictionary] = []  # covers whose peek showed nothing: {cover, player (where they were)}

# Perception.
var _notice := 0.0               # 0..1: how close it is to noticing the player
var _percept_timer := 0.0
var _known_pos := Vector3.INF    # where it last saw / heard the player
var _contact_time := 0.0         # s since it last saw or heard the player (combat)
var _seen_time := 99.0           # s since it last saw the player
var _heard_shot_time := 99.0
var _investigate_pos := Vector3.INF
var _goal := Vector3.INF         # patrol / sweep / search point it walks to
var _wait_left := 0.0            # s it stays at the point it reached
var _look_time := 0.0
var _look_yaw := 0.0
var _mode_time := 0.0            # s in the current awareness
var _route: Array[Vector3] = []
var _route_index := 0
var _search_points: Array[Vector3] = []
var _radio_left := 0.0           # s until the pending radio report (0 = none)
var _radio_pos := Vector3.ZERO
var _radio_cooldown := 0.0
var _radio_sfx: AudioStreamPlayer3D
var _icon: Label3D
var _icon_alert_left := 0.0
# Movement and animation.
var _strafe := false             # moving while facing the player
var _strafe_timer := 0.0
var _strafe_was := false
var _turn_frame := -1
var _turn_from := 0.0
var _tree: AnimationTree
var _action := ""
var _blend := Vector2.ZERO
var _anim_scale := 1.0
var _stance := 0.0               # 0 = relaxed idle .. 1 = aiming idle
var _prev_yaw := 0.0
var _yaw_rate := 0.0
var _hit_left := 0.0

static var _tracer_material: StandardMaterial3D
static var _flash_material: StandardMaterial3D
static var _shared_tree: AnimationNodeBlendTree
static var _shared_tree_new: AnimationNodeBlendTree
static var _pro_lib: AnimationLibrary
## Settings > Animations: New when this soldier spawned (see _tree_root_new).
var new_anims := false
var _loco: RefCounted            # anim/pro_locomotion.gd
var _vel_s := Vector2.ZERO       # smoothed local velocity
var _accel_s := Vector2.ZERO     # smoothed local acceleration (lean)
var _move_angle := 0.0
var _turn_blend := 0.0           # -1 = turn left steps .. 1 = right
var _motion: SkeletonModifier3D  # anim/soldier_motion.gd (lean; foot IK)
## New: the death clip it played (tests), its ragdoll (High quality) or null.
var death_clip := ""
var ragdoll: Node = null
static var _clip_speeds := {}    # walk / back / left / right / run: m/s at model scale 1

## Pooling (soldiers/soldier_pool.gd): the pool it goes back to when its
## corpse has sunk away (null = freed, as before), and the settings it was
## built for (model LOD, foot IK, animation set).
var pool: Node = null
var pool_key := ""
## Variables built once with the soldier (its model, rig, sounds, effects,
## animation tree...), kept when it is reused; every other variable goes
## back to its declared default (prepare_reuse).
const KEEP_ON_REUSE := ["kind", "stats", "_setup_done", "_glow_materials", "_muzzle", "_gun", "_skel",
		"_hand_r", "_hand_l", "_laser", "_glint", "_tracer", "_sfx", "_head_bone", "_head_end_bone",
		"_head_length", "anim", "agent", "collision", "growl_player", "hit_player", "meshes",
		"_muzzle_flash", "_tracers", "_tracer_runs", "_gun_sfx", "_radio_sfx", "_icon", "_tree",
		"new_anims", "_loco", "_motion", "alert", "pool", "pool_key", "_reuse", "_built", "_guns", "_life"]
## Declared defaults of the other variables (read from a new soldier).
static var _defaults := {}
var _reuse := false
## Times it was reused (a timer from an earlier life checks it).
var _life := 0
## What a pooled soldier was built with: children, skeleton children, mesh
## material overrides (reuse removes anything added later: a ragdoll, the
## Commander's beret, a mission's radio...), name and collision layers.
var _built := {}
## gun (enemy.gd CARRIED_MODELS) -> [rifle, muzzle, pivot scale]: the models
## mounted in its hand so far; the carried one shows.
var _guns := {}

## Squads (see "Squads" below): soldiers with the same id (0 = none).
var squad_id := 0
## Anti-camping (soldiers/anti_camp.gd): "" / "suppress" / "flank", the line
## the player's kills came from (flat unit vector from the spot, or ZERO)
## and the camping spot.
var role := ""
var flank_axis := Vector3.ZERO
var camp_spot := Vector3.INF
## For tests: grenades thrown, times it waited at a chokepoint for a mate.
var grenades_thrown := 0
var choke_waits := 0
# Danger zones it knows: {pos, left (s)}; a change bumps _danger_rev.
var _danger: Array[Dictionary] = []
var _danger_rev := 0
var _detour := Vector3.INF       # waypoint round a danger zone (INF = none)
var _detour_for := Vector3.INF   # the target it was planned for
var _detour_rev := -1
var _detour_timer := 0.0
var _hit_times: Array[float] = []
var _heavy_left := 0.0
# Chokepoints.
var _choke := Vector3.INF        # the narrow spot ahead on its path
var _choke_timer := 0.0
var _choke_wait := 0.0           # s waited at it so far
var _pushing_left := 0.0         # s left going through one
## Hold and push (see "Hold and push"): holding before a way on that is in
## the player's sight (s so far), s left of a team push (exposure ignored),
## pushes it took part in (tests).
var holding := false
var hold_time := 0.0
var push_left := 0.0
var pushes := 0
var _throw_flight := 0.0         # the arc can_throw_at found clear (s in the air)
var _expose_check := 0.0         # s until Tac.MOVE checks its way for exposure again
var _debug_label: Label3D        # Settings > Debug: AI view
var _debug_timer := 0.0


func _ready() -> void:
	if _reuse:
		_reuse = false
		_ready_again()
		return
	super._ready()
	add_to_group("hears_noise")
	_muzzle_flash = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * Cfg.FLASH_SIZE
	quad.material = fx_materials()[1]
	_muzzle_flash.mesh = quad
	_muzzle_flash.top_level = true
	_muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_muzzle_flash.visible = false
	add_child(_muzzle_flash)
	for i in 2:
		var box := BoxMesh.new()
		box.size = Vector3(Cfg.TRACER_WIDTH, Cfg.TRACER_WIDTH, 1.0)
		box.material = fx_materials()[0]
		var t := MeshInstance3D.new()
		t.mesh = box
		t.top_level = true
		t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t.visible = false
		add_child(t)
		_tracers.append(t)
		_tracer_runs.append({})
	_gun_sfx = AudioStreamPlayer3D.new()
	_gun_sfx.stream = RIFLE_SHOT
	_gun_sfx.unit_size = 12.0
	_gun_sfx.max_distance = 70.0
	_gun_sfx.max_polyphony = 3
	_gun_sfx.volume_db = -3.0
	_gun_sfx.position.y = stats.height * 0.8
	add_child(_gun_sfx)
	_radio_sfx = AudioStreamPlayer3D.new()
	_radio_sfx.stream = Synth.radio()
	_radio_sfx.unit_size = 5.0
	_radio_sfx.max_distance = 35.0
	_radio_sfx.volume_db = -6.0
	_radio_sfx.position.y = stats.height * 0.85
	add_child(_radio_sfx)
	# No creature voice in Combat: enemy.gd's voice player holds a radio blip.
	growl_player.stream = Synth.radio_alert()
	growl_player.volume_db = -6.0
	_icon = make_icon()
	_icon.position.y = stats.height + Cfg.ICON_HEIGHT
	add_child(_icon)
	_setup_tree()
	_ready_tail()
	if pool != null:
		_remember_build()


# The end of _ready, for a new and a reused soldier alike.
func _ready_tail() -> void:
	_percept_timer = randf() * Cfg.PERCEPTION_TICK  # spread the checks over frames
	_prev_yaw = rotation.y
	if awareness == Aware.COMBAT and _player:
		_known_pos = _player.global_position  # reinforcements / pushers: told where the player is
	elif awareness == Aware.UNAWARE and guard_post != Vector3.INF:
		_wait_left = randf_range(Cfg.PATROL_WAIT.x, Cfg.PATROL_WAIT.y)


# --- Pooling (soldiers/soldier_pool.gd) -------------------------------------------

## Reads the declared defaults of the variables reuse resets, from a soldier
## that hasn't entered the tree yet (the pool calls it once).
static func capture_defaults(fresh: Node) -> void:
	if not _defaults.is_empty():
		return
	for p: Dictionary in fresh.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or p.name in KEEP_ON_REUSE:
			continue
		var v: Variant = fresh.get(p.name)
		_defaults[p.name] = v.duplicate(true) if v is Array or v is Dictionary else v


# After the first _ready of a pooled soldier: what it was built with.
func _remember_build() -> void:
	var overrides: Array = []
	for mi: MeshInstance3D in meshes:
		var mats: Array = []
		for s in mi.get_surface_override_material_count():
			mats.append(mi.get_surface_override_material(s))
		overrides.append(mats)
	_built = {"children": get_children(), "skel_children": _skel.get_children(), "meshes": meshes.duplicate(),
			"overrides": overrides, "layer": collision_layer, "mask": collision_mask}
	if _gun and _gun.get_child_count() > 0:
		_guns[carried] = [_gun.get_child(0), _muzzle, _gun.scale]


## Pool fill (at load): every gun it may carry, mounted now (hidden), so a
## reuse only switches which one shows.
func mount_guns(list: Array) -> void:
	if _gun == null:
		return
	for gun: String in list:
		if not _guns.has(gun):
			var m := _mount_rifle(gun)
			_guns[gun] = m
			(m[0] as Node3D).visible = false
	_show_carried()


func _show_carried() -> void:
	if _gun == null:
		return
	_gun.visible = true
	if not _guns.has(carried):
		_guns[carried] = _mount_rifle(carried)
	for gun: String in _guns:
		(_guns[gun][0] as Node3D).visible = gun == carried
	_muzzle = _guns[carried][1]
	_gun.scale = _guns[carried][2]


## The corpse sank away: back to the pool (or freed without one).
func _corpse_gone() -> void:
	if pool != null and is_instance_valid(pool) and pool.is_inside_tree():
		pool.release(self)
	else:
		queue_free()


## Pool: everything this soldier did since it was built is undone while it
## is still in the tree (the pool then takes it out): outside connections to
## its signals (as if it had been freed), whatever was added to it, sounds,
## effects, hit flash, tints, ragdoll, and a new animation tree (a tree keeps
## its playback state).
func recycle_cleanup() -> void:
	for sig: String in ["died", "health_changed", "stuck", "shot_at_player", "alerted", "fled"]:
		for c: Dictionary in get_signal_connection_list(sig):
			disconnect(sig, c.callable)
	_end_ghost()
	if _flinch_tween:
		_flinch_tween.kill()
	var model: Node3D = $Model
	model.rotation.x = 0.0
	model.visible = true
	for c: Node in get_children():
		if not c in _built.children:
			remove_child(c)
			c.free()
	for c: Node in _skel.get_children():
		if not c in _built.skel_children:
			_skel.remove_child(c)
			c.free()
	_skel.reset_bone_poses()
	for p: AudioStreamPlayer3D in [_sfx, hit_player, growl_player, _gun_sfx, _radio_sfx]:
		p.stop()
	_hide_laser()
	_tracer.visible = false
	_muzzle_flash.visible = false
	for i in _tracers.size():
		_tracers[i].visible = false
		_tracer_runs[i] = {}
	_icon.visible = false
	var built_meshes: Array = _built.meshes
	for m in built_meshes.size():
		var mi := built_meshes[m] as MeshInstance3D
		mi.material_overlay = null
		var mats: Array = _built.overrides[m]
		for s in mats.size():
			mi.set_surface_override_material(s, mats[s])
	if _motion:
		_motion.forward = Vector3.FORWARD
		_motion.lean = Vector2.ZERO
		_motion.foot_ground = 0.0
		_motion.foot_on = false
		_motion.foot_delta = 0.016
		if _motion.foot_ik:
			_motion.foot_ik = FootIK.new()
	if _tree:
		var old := _tree
		$Model.remove_child(old)
		old.free()
		_tree = _new_tree()


## Pool: a parked soldier made ready to be spawned again: every variable not
## in KEEP_ON_REUSE back to its default, a standing upright body with its
## full capsule, in the "enemies" group. The spawner then sets it up as a
## new one (position, alert, guard post...) and adds it to the scene; its
## _ready (_ready_again) does what a new soldier's _ready does.
func prepare_reuse() -> void:
	for k: String in _defaults:
		var v: Variant = _defaults[k]
		set(k, v.duplicate(true) if v is Array or v is Dictionary else v)
	transform = Transform3D.IDENTITY
	velocity = Vector3.ZERO
	name = "Enemy"
	process_mode = Node.PROCESS_MODE_INHERIT
	visible = true
	collision_layer = _built.layer
	collision_mask = _built.mask
	collision.disabled = false
	var capsule := collision.shape as CapsuleShape3D
	capsule.height = stats.height
	collision.position.y = stats.height * 0.5
	add_to_group("enemies")
	_life += 1
	_reuse = true
	request_ready()


func _enter_tree() -> void:
	if _reuse:
		# What enemy.gd's _enter_tree sets for a new one (the rest is built).
		max_hp = hp_override if hp_override > 0 else stats.hp
		hp = max_hp
		return
	super._enter_tree()


# A reused soldier's _ready: enemy.gd's and this script's _ready for what
# isn't built already.
func _ready_again() -> void:
	meshes = _built.meshes.duplicate()  # (@onready looked them up again, gun included)
	_player = get_tree().get_first_node_in_group("player")
	if _tree == null:
		_start_anim()
	_growl_timer = randf_range(1.0, 6.0)
	agent.navigation_layers = Types.nav_layer(kind)
	agent.max_speed = stats.speed * speed_scale * 1.2
	agent.avoidance_enabled = not silent
	agent.velocity = Vector3.ZERO
	agent.target_position = global_position
	_progress_from = global_position
	_show_carried()
	_shot_cooldown = randf_range(0.8, 1.6)
	_strafe_dir = 1.0 if randf() < 0.5 else -1.0
	health_changed.emit(hp, max_hp)
	_icon.text = "?"
	_icon.modulate = Color.WHITE
	_icon.visible = false
	_icon.position.y = stats.height + Cfg.ICON_HEIGHT
	if _tree:
		_stance = 1.0 if awareness == Aware.COMBAT else 0.0
		_set_stance()
		_tree.active = true
	_ready_tail()


## What the first soldier would otherwise build in its _ready, in the middle
## of the fight (~18 ms on a PC, a 100+ ms frame on a phone): the shared
## animation tree, the Pro Rifle Pack library, the synthesized radio sounds.
## soldiers_mode.gd calls this while the level loads.
static func prewarm() -> void:
	fx_materials()
	Synth.radio()
	Synth.radio_alert()
	if Settings.new_animations():
		if _pro_lib == null:
			_pro_lib = load(MCfg.LIBRARY)
		_tree_root_new()
	else:
		_tree_root()


## The tracer and muzzle flash materials (shared by every soldier; the mode
## draws them once at load so the first shot doesn't stall on shaders).
static func fx_materials() -> Array[StandardMaterial3D]:
	if _tracer_material == null:
		_tracer_material = StandardMaterial3D.new()
		_tracer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tracer_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tracer_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_tracer_material.albedo_color = Color(2.2, 1.6, 0.6, 1.0)
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 0.9, 1), Color(1, 0.75, 0.3, 0.8), Color(1, 0.4, 0.05, 0)])
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(0.5, 0.0)
		tex.width = 32
		tex.height = 32
		_flash_material = StandardMaterial3D.new()
		_flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flash_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_flash_material.albedo_color = Color(3.0, 2.0, 0.8, 1.0)
		_flash_material.albedo_texture = tex
	return [_tracer_material, _flash_material]


## The "?" / "!" label above a soldier's head (the mode also draws one at
## load, so its shader is ready).
static func make_icon() -> Label3D:
	var l := Label3D.new()
	l.name = "AwarenessIcon"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = 0.0011
	l.font_size = 64
	l.outline_size = 16
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.text = "?"
	l.visible = false
	return l


## Chance (0..1) that one bullet hits a player `distance` m away moving at
## `player_speed` m/s (soldiers_config.gd HIT_*, MOVING_*).
static func hit_chance(distance: float, player_speed: float) -> float:
	var t := clampf((distance - Cfg.NEAR_DISTANCE) / (Cfg.FAR_DISTANCE - Cfg.NEAR_DISTANCE), 0.0, 1.0)
	var c := lerpf(Cfg.HIT_NEAR, Cfg.HIT_FAR, t)
	return c * lerpf(1.0, Cfg.MOVING_FACTOR, clampf(player_speed / Cfg.MOVING_SPEED, 0.0, 1.0))


## True while it hides crouched behind low cover (and isn't shot, aiming or dead).
func wants_crouch() -> bool:
	return tac == Tac.HIDE and state == State.CHASE and awareness == Aware.COMBAT and cover.get("low", false)


## 0 = standing .. 1 = crouched.
func crouch_amount() -> float:
	return _crouch_amount


# The crouch clip blends in (the action transition); the hit capsule is
# shortened while crouched (bullets over the cover miss).
func _update_crouch(delta: float) -> void:
	var want := 1.0 if wants_crouch() else 0.0
	if _crouch_amount == want:
		return
	_crouch_amount = move_toward(_crouch_amount, want, delta / Cfg.CROUCH_TIME)
	var low := _crouch_amount > 0.5
	if low != _crouched_capsule and state != State.DEAD:
		_crouched_capsule = low
		var capsule := collision.shape as CapsuleShape3D
		capsule.height = Cfg.CROUCH_HEIGHT if low else stats.height
		collision.position.y = capsule.height * 0.5


func _process(delta: float) -> void:
	_update_crouch(delta)
	_update_anim(delta)
	_update_icon(delta)
	_update_debug_label(delta)
	if _beret:
		_place_beret()
	if _flash_left > 0.0:
		_flash_left -= delta
		_muzzle_flash.global_position = _muzzle.global_position
		if _flash_left <= 0.0:
			_muzzle_flash.visible = false
	for i in _tracers.size():
		var run: Dictionary = _tracer_runs[i]
		if run.is_empty():
			continue
		run.travelled += Cfg.TRACER_SPEED * delta
		var head := minf(run.travelled, run.length)
		var tail := maxf(run.travelled - Cfg.TRACER_LENGTH, 0.0)
		if tail >= run.length:
			_tracers[i].visible = false
			_tracer_runs[i] = {}
			continue
		_stretch(_tracers[i], run.from + run.dir * tail, run.from + run.dir * head)


# --- Perception -----------------------------------------------------------------

## For tests and the HUD-less demo: "?" / "!" / "" as shown above the head.
func icon_text() -> String:
	return _icon.text if _icon.visible else ""


## The notice meter (0..1, for tests).
func notice_level() -> float:
	return _notice


## Where it last saw / heard the player (INF = never).
func known_position() -> Vector3:
	return _known_pos


# Every physics frame (CHASE / AIM / HIT): timers; the sight check every
# PERCEPTION_TICK s.
func _perceive(delta: float) -> void:
	_contact_time += delta
	_seen_time += delta
	_heard_shot_time += delta
	_mode_time += delta
	_radio_cooldown -= delta
	_heavy_left -= delta
	push_left -= delta
	if holding and awareness == Aware.COMBAT:
		hold_time += delta
	if not _danger.is_empty():
		_age_danger(delta)
	if _radio_left > 0.0:
		_radio_left -= delta
		if _radio_left <= 0.0:
			_send_radio()
	_percept_timer -= delta
	if _percept_timer > 0.0 or not _player_alive():
		return
	var tick := Cfg.PERCEPTION_TICK - _percept_timer
	_percept_timer = Cfg.PERCEPTION_TICK
	var d := _flat_distance_to_player()
	if awareness == Aware.COMBAT:
		if d < Cfg.COMBAT_SIGHT_RANGE and can_see_player():
			_contact(_player.global_position, true)
		elif _contact_time > Cfg.LOSE_CONTACT and push_spot == Vector3.INF and flee_to == Vector3.INF:
			var team := _team()
			var intel: Vector3 = team.intel_position() if team else Vector3.INF
			if intel != Vector3.INF:
				_contact(intel, false)  # the team still knows where they are: stay on them
			else:
				_start_search()
		return
	if _sees_player(d):
		var near := clampf((d - Cfg.NOTICE_NEAR) / maxf(_sight_range() - Cfg.NOTICE_NEAR, 1.0), 0.0, 1.0)
		var need := lerpf(Cfg.NOTICE_TIME.x, Cfg.NOTICE_TIME.y, near)
		if awareness != Aware.UNAWARE:
			need /= Cfg.AWARE_NOTICE
		_notice += tick / need
		if d < Cfg.TOUCH_RANGE or _notice >= 1.0:
			_enter_combat(_player.global_position)
			return
		if _notice >= Cfg.SUSPECT_LEVEL:
			_suspect(_player.global_position)
	else:
		_notice = maxf(_notice - Cfg.NOTICE_DECAY * tick, 0.0)
	if d < Cfg.SPRINT_HEAR and _player_sprinting():
		hear_noise(_player.global_position)


## The sight range where the player stands: SIGHT_RANGE x the map's
## visibility there (soldiers_mode.gd visibility_at: darkness, fog, lamps).
func _sight_range() -> float:
	var main := get_tree().current_scene
	var vis := 1.0
	if main and main.has_method("visibility_at"):
		vis = main.visibility_at(_player.global_position)
	return Cfg.SIGHT_RANGE * vis


# In range, in the view cone (or right next to it), and a clear line.
func _sees_player(d: float) -> bool:
	if d > _sight_range():
		return false
	if d > Cfg.TOUCH_RANGE:
		var to := _player.global_position - global_position
		to.y = 0.0
		var fwd := -global_basis.z
		fwd.y = 0.0
		if fwd.normalized().dot(to.normalized()) < cos(deg_to_rad(Cfg.SIGHT_FOV * 0.5)):
			return false
	return can_see_player()


func _player_sprinting() -> bool:
	var v: Vector3 = _player.velocity
	return Vector2(v.x, v.z).length() > Cfg.SPRINT_SPEED and _player.is_on_floor()


## The player fired at `pos` (soldiers_mode.gd, every shot): heard within
## GUNSHOT_HEAR m with a clear line, GUNSHOT_HEAR_BLOCKED x that through walls.
## loud: x those ranges (a suppressor's attachments_config.gd "hear").
func hear_gunshot(pos: Vector3, loud := 1.0) -> void:
	if state == State.DEAD:
		return
	if awareness == Aware.COMBAT and _heard_shot_time < 0.4:
		return  # a burst: once is enough
	var d := global_position.distance_to(pos)
	if d > Cfg.GUNSHOT_HEAR * loud:
		return
	if d > Cfg.GUNSHOT_HEAR * Cfg.GUNSHOT_HEAR_BLOCKED * loud:
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.5,
				global_position + Vector3.UP * stats.height * 0.85, 1, _sight_exclusions())
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			return
	_heard_shot_time = 0.0
	hear_noise(pos)
	var team := _team()
	if team:
		team.report_player(pos)  # every soldier on the map gets a rough position


## An explosion (effects/blast.gd: grenades, barrels, C4) within EXPLOSION_HEAR m.
func hear_explosion(pos: Vector3) -> void:
	if state == State.DEAD or awareness == Aware.COMBAT:
		return
	if global_position.distance_to(pos) <= Cfg.EXPLOSION_HEAR:
		hear_noise(pos)


## A noise from the player at `pos` (gunshot, sprinting, a C4 being
## planted...): in combat it tells where they are; searching, it goes
## straight back to combat; otherwise it gets suspicious and looks.
func hear_noise(pos: Vector3) -> void:
	if state == State.DEAD:
		return
	match awareness:
		Aware.COMBAT:
			_contact(pos, false)
		Aware.SEARCH:
			_enter_combat(pos)
		_:
			_suspect(pos)


## A squad mate's radio report (within RADIO_RANGE m): the player is at `pos`.
func hear_radio(pos: Vector3) -> void:
	if state == State.DEAD:
		return
	if awareness == Aware.COMBAT:
		_contact(pos, false)
	else:
		_enter_combat(pos, false)


## The player is somewhere: noticed (shot, heard, seen, told by another
## soldier, or a mission event). Goes into combat.
func raise_alert() -> void:
	if state == State.DEAD or not _player:
		return
	if awareness == Aware.COMBAT:
		_contact(_player.global_position, false)
	else:
		_enter_combat(_player.global_position)


func _contact(pos: Vector3, seen: bool) -> void:
	_known_pos = pos
	_contact_time = 0.0
	if seen:
		_seen_time = 0.0


# Into the cover fight, and radio it (unless it heard it on the radio).
func _enter_combat(pos: Vector3, radio := true) -> void:
	var seen := _player != null and pos.distance_to(_player.global_position) < 0.5 and _notice >= 1.0
	if radio:
		growl_player.play()  # spotted the player itself: a radio blip
	awareness = Aware.COMBAT
	_mode_time = 0.0
	_notice = 1.0
	_contact(pos, seen)
	_icon_alert_left = Cfg.ICON_ALERT_TIME
	_go(Tac.FIND)
	if radio and _radio_left <= 0.0 and _radio_cooldown <= 0.0:
		_radio_left = randf_range(Cfg.RADIO_DELAY.x, Cfg.RADIO_DELAY.y)
		_radio_pos = pos
	alerted.emit()


func _suspect(pos: Vector3) -> void:
	if awareness != Aware.SUSPICIOUS:
		awareness = Aware.SUSPICIOUS
		_mode_time = 0.0
		_release_cover()
	_investigate_pos = pos
	_look_time = 0.0
	_wait_left = 0.0


# Lost the player in combat: the last known position, then the cover round it.
func _start_search() -> void:
	awareness = Aware.SEARCH
	_mode_time = 0.0
	_notice = 0.0
	_release_cover()
	_search_points.clear()
	var map := get_world_3d().navigation_map
	if _known_pos != Vector3.INF:
		_search_points.append(NavigationServer3D.map_get_closest_point(map, _known_pos))
		var near: Array = []
		for c: Dictionary in _cover_points():
			var d := _flat_distance(c.pos, _known_pos)
			if d <= Cfg.SEARCH_RADIUS and (c.owner == null or not is_instance_valid(c.owner)):
				near.append([d, c.pos])
		near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for i in mini(near.size(), Cfg.SEARCH_COVERS):
			_search_points.append(near[i][1])
	_goal = Vector3.INF
	_wait_left = 0.0


# Back to normal: its patrol (guards) or the sweep (Combat waves).
func _calm_down() -> void:
	awareness = Aware.UNAWARE
	_mode_time = 0.0
	_notice = 0.0
	_goal = Vector3.INF
	_wait_left = 0.0
	_release_cover()


# enemy.gd's idle growls and death groan: soldiers have neither.
func _update_growl(_delta: float) -> void:
	pass


func _growl(_pitch: float) -> void:
	pass


func _send_radio() -> void:
	if state == State.DEAD:
		return
	_radio_cooldown = Cfg.RADIO_INTERVAL
	radio_reports += 1
	_radio_sfx.play()
	for e in get_tree().get_nodes_in_group("hears_noise"):
		if e != self and e.has_method("hear_radio") and is_instance_valid(e) \
				and (e as Node3D).global_position.distance_to(global_position) <= Cfg.RADIO_RANGE:
			e.hear_radio(_radio_pos)


func _update_icon(delta: float) -> void:
	_icon_alert_left -= delta
	var text := ""
	if state == State.DEAD:
		text = ""
	elif _icon_alert_left > 0.0 and awareness == Aware.COMBAT:
		text = "!"
	elif awareness == Aware.SUSPICIOUS or awareness == Aware.SEARCH:
		text = "?"
	_icon.visible = text != ""
	if text != "" and _icon.text != text:
		_icon.text = text
		_icon.modulate = Color(1.0, 0.25, 0.15) if text == "!" else Color(1.0, 0.85, 0.2)
	_icon.position.y = stats.height + Cfg.ICON_HEIGHT - 0.6 * _crouch_amount


# --- Unaware, suspicious, searching ---------------------------------------------

# UNAWARE. Guards: round their patrol (post first, then the other points),
# waiting at each, looking along guard_yaw at the post. Others (Combat
# waves, reinforcements that lost the player): sweep round a rough guess of
# where the player is.
func _patrol_move(delta: float) -> void:
	if guard_post != Vector3.INF:
		if _route.is_empty():
			_build_route()
		var point: Vector3 = _route[_route_index % _route.size()] if not _route.is_empty() else guard_post
		if _wait_left > 0.0 or _arrived(point):
			_stop()
			if _wait_left <= 0.0:
				_wait_left = randf_range(Cfg.PATROL_WAIT.x, Cfg.PATROL_WAIT.y)
				_look_time = 0.0
				_look_yaw = rotation.y
			_wait_left -= delta
			if _route_index % maxi(_route.size(), 1) == 0:
				var yaw := deg_to_rad(guard_yaw)
				_turn_towards(Vector3(-sin(yaw), 0.0, -cos(yaw)), delta)
			else:
				_look_around(delta)
			if _wait_left <= 0.0 and _route.size() > 1:
				_route_index = (_route_index + 1) % _route.size()
		else:
			_walk_to(point, delta, Cfg.PATROL_SPEED)
		return
	# The sweep (never into a danger zone).
	if _goal == Vector3.INF or _mode_time > 15.0 or in_danger(_goal):
		_goal = _guess_player_area()
		for i in 3:
			if not in_danger(_goal):
				break
			_goal = _guess_player_area()
		if in_danger(_goal):
			_goal = Vector3.INF
		_mode_time = 0.0
	if _wait_left > 0.0:
		_stop()
		_wait_left -= delta
		_look_around(delta)
		if _wait_left <= 0.0:
			_goal = Vector3.INF
		return
	if _goal == Vector3.INF:
		_stop()
		return
	_walk_to(_goal, delta, Cfg.HUNT_SPEED)
	if _arrived(_goal) or (not _wants_move and _mode_time > 1.0):
		_wait_left = Cfg.SEARCH_LOOK
		_look_time = 0.0
		_look_yaw = rotation.y


# A point on the navmesh about HUNT_GUESS m from the player (INF while the
# navmesh isn't ready).
func _guess_player_area() -> Vector3:
	if not _navmesh_ready():
		return Vector3.INF
	var a := randf() * TAU
	var p := _player.global_position + Vector3(cos(a), 0.0, sin(a)) * randf_range(0.3, 1.0) * Cfg.HUNT_GUESS
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, p)


# The post and PATROL_POINTS more points PATROL_RADIUS m round it that the
# navmesh reaches with a short walk (or just the post).
func _build_route() -> void:
	if not _navmesh_ready():
		return
	_route = [guard_post]
	var map := get_world_3d().navigation_map
	var tries := 0
	while _route.size() < Cfg.PATROL_POINTS + 1 and tries < 16:
		tries += 1
		var a := randf() * TAU
		var r := randf_range(Cfg.PATROL_RADIUS.x, Cfg.PATROL_RADIUS.y)
		var want := guard_post + Vector3(cos(a), 0.0, sin(a)) * r
		var path := NavigationServer3D.map_get_path(map, guard_post, want, true, agent.navigation_layers)
		if path.is_empty():
			continue
		var p: Vector3 = path[path.size() - 1]
		var length := 0.0
		for k in range(1, path.size()):
			length += path[k - 1].distance_to(path[k])
		if _flat_distance(p, guard_post) < Cfg.PATROL_RADIUS.x * 0.6 or length > r * 1.6:
			continue
		var close := false
		for q in _route:
			close = close or _flat_distance(p, q) < 2.5
		if not close:
			_route.append(p)


func _navmesh_ready() -> bool:
	var main := get_tree().current_scene
	if main and main.has_method("navmesh_ready"):
		return main.navmesh_ready()
	return NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map) > 0


# SUSPICIOUS: turn to the noise, walk there, look round, calm down.
func _investigate_move(delta: float) -> void:
	var to := _investigate_pos - global_position
	to.y = 0.0
	if _mode_time < Cfg.INVESTIGATE_TURN and _look_time == 0.0:
		_stop()
		_turn_towards(to.normalized(), delta)
		return
	if _look_time > 0.0 or _arrived(_investigate_pos) or _mode_time > 20.0:
		_stop()
		if _look_time == 0.0:
			_look_yaw = rotation.y
		_look_time += delta
		_look_around(delta)
		if _look_time > Cfg.LOOK_AROUND_TIME:
			_calm_down()
		return
	_walk_to(_investigate_pos, delta, Cfg.INVESTIGATE_SPEED)
	if not _wants_move and _mode_time > Cfg.INVESTIGATE_TURN + 0.5:
		_look_time = 0.001  # as close as it gets: look round from here


# SEARCH: the last known position, then nearby cover, looking round at each;
# back to UNAWARE after SEARCH_TIME s.
func _search_move(delta: float) -> void:
	if _mode_time > Cfg.SEARCH_TIME:
		_calm_down()
		return
	if _wait_left > 0.0:
		_stop()
		_wait_left -= delta
		_look_around(delta)
		return
	if _goal == Vector3.INF:
		while not _search_points.is_empty() and in_danger(_search_points[0]):
			_search_points.pop_front()  # where a squad mate died: not there
		if _search_points.is_empty():
			_stop()
			_look_around(delta)
			return
		_goal = _search_points.pop_front()
	_walk_to(_goal, delta, Cfg.SEARCH_SPEED)
	if _arrived(_goal) or (not _wants_move and _mode_time > 1.0):
		_goal = Vector3.INF
		_wait_left = Cfg.SEARCH_LOOK
		_look_time = 0.0
		_look_yaw = rotation.y


# Standing, turning the head and body slowly left and right.
func _look_around(delta: float) -> void:
	_look_time += delta
	var yaw := _look_yaw + sin(_look_time * 1.4) * 1.1
	_turn_towards(Vector3(-sin(yaw), 0.0, -cos(yaw)), delta)


# --- Missions: pushers and the Commander -----------------------------------------

# Defend: walk into the zone (push_spot) and hold it, firing a burst at the
# player whenever they show (every PUSH_FIRE_COOLDOWN s at most).
func _push_move(delta: float) -> void:
	_shot_cooldown -= delta
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = 0.25
		if _shot_cooldown <= 0.0 and _flat_distance_to_player() < Cfg.SHOT_RANGE and can_see_player():
			_set_state(State.AIM)
			return
	if _arrived(push_spot):
		_stop()
		_face_player(delta)
	else:
		_strafe = _seen_time < 1.5 and _flat_distance_to_player() < Cfg.STRAFE_RANGE
		_walk_to(push_spot, delta, Cfg.STRAFE_SPEED if _strafe else Mission.PUSH_SPEED)


# Hunt: run for the escape vehicle (no cover, no shooting); fled on arrival.
func _flee_move(delta: float) -> void:
	if _fled:
		_stop()
		return
	if _arrived(flee_to):
		_fled = true
		_stop()
		fled.emit()
		return
	_walk_to(flee_to, delta, flee_speed)


## True once it reached its escape spot.
func has_fled() -> bool:
	return _fled


## Hunt the Commander: a darker red uniform (`tint` on every material), a red
## beret on the head, `armor` on body shots. Call after it entered the tree.
func make_commander(tint: Color, beret_color: Color, body_armor: float) -> void:
	armor = body_armor
	for mi: MeshInstance3D in meshes:
		for s in mi.mesh.get_surface_count():
			var src := mi.get_active_material(s) as BaseMaterial3D
			if src == null:
				continue
			var m := src.duplicate() as BaseMaterial3D
			m.albedo_color = src.albedo_color * tint
			mi.set_surface_override_material(s, m)
	_beret = MeshInstance3D.new()
	_beret.name = "Beret"
	var cap := SphereMesh.new()
	cap.radius = 0.13
	cap.height = 0.12
	cap.radial_segments = 12
	cap.rings = 4
	cap.is_hemisphere = true
	var mat := StandardMaterial3D.new()
	mat.albedo_color = beret_color
	mat.roughness = 0.9
	cap.material = mat
	_beret.mesh = cap
	_beret.top_level = true
	_beret.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beret)
	_place_beret()


# On top of the head, tilted to one side like a beret.
func _place_beret() -> void:
	if state == State.DEAD and _state_time > 0.6:
		_beret.visible = false  # the death fall would leave it floating
		return
	var head := head_sphere()
	if head.is_empty():
		return
	var top: Vector3 = _skel.global_transform * _skel.get_bone_global_pose(_head_end_bone).origin \
			if _head_end_bone >= 0 else head.center + Vector3.UP * head.radius
	var up: Vector3 = (top - head.center).normalized()
	var fwd := -global_basis.z
	var side := up.cross(fwd).normalized()
	if side.length_squared() < 0.5:
		side = global_basis.x
	var b := Basis(side, up, side.cross(up)).rotated(fwd.normalized(), 0.25)
	_beret.global_transform = Transform3D(b, head.center + up * head.radius * 0.55)


## The beret (for tests).
func beret() -> Node3D:
	return _beret

# --- Cover loop ----------------------------------------------------------------

# Called by enemy.gd every physics frame while in CHASE (its own soldier move
# when the scene has no cover points).
func _soldier_move(delta: float) -> void:
	_strafe = false
	if not _player_alive():
		_stop()
		return
	_perceive(delta)
	if flee_to != Vector3.INF:
		_flee_move(delta)
		return
	if push_spot != Vector3.INF and awareness == Aware.COMBAT:
		_push_move(delta)
		return
	match awareness:
		Aware.UNAWARE:
			_patrol_move(delta)
			return
		Aware.SUSPICIOUS:
			_investigate_move(delta)
			return
		Aware.SEARCH:
			_search_move(delta)
			return
	if _player_in_range(stats.attack_range):
		_set_state(State.ATTACK)  # rifle jab, as in enemy.gd
		return
	var points := _cover_points()
	if points.is_empty() and tac != Tac.OPEN:
		tac = Tac.OPEN
		_tac_time = 0.0
	_tac_time += delta
	_check_timer -= delta
	match tac:
		Tac.FIND:
			_stop()
			_face_player(delta)
			_find_cover()
		Tac.MOVE:
			if _arrived(cover.pos):
				_start_hide()
			elif _tac_time > 12.0 or _player_too_close():
				_go(Tac.FIND)
			elif _hold_at_choke(delta):
				pass  # waiting at a doorway for a squad mate to cover it
			elif _route_now_exposed(delta):
				_go(Tac.FIND)  # the team learned where the player is: this way is in sight
			else:
				_strafe = _should_strafe(cover.pos, delta)
				_walk_to(cover.pos, delta, Cfg.STRAFE_SPEED if _strafe else Cfg.RUN_SPEED)
		Tac.HIDE:
			_stop()
			_face_player(delta)
			_hide_left -= delta
			if _check_timer <= 0.0:
				_check_timer = Cfg.FLANK_CHECK
				if _player_too_close() or _exposed_at(cover.pos, cover.get("eye", Cfg.EYE_HEIGHT)):
					flanked_count += 1
					_go(Tac.FIND)
					return
			if _hide_left <= 0.0:
				_go(Tac.PEEK if _peeks_left > 0 else Tac.FIND)
		Tac.PEEK:
			if _check_timer <= 0.0:
				_check_timer = 0.15
				if can_see_player():
					_set_state(State.AIM)
					return
			if _arrived(cover.peek):
				_stop()
				_face_player(delta)
				if role == "suppress" and _tac_time > 0.35 and camp_spot != Vector3.INF \
						and _clear_view_to(camp_spot + Vector3.UP * 2.0):
					# Suppressing a camper: a burst at the spot even without a
					# clear view (walls stop the bullets; same accuracy).
					_set_state(State.AIM)
					return
				if _tac_time > Cfg.PEEK_WAIT:
					# No view from here: remember it and go to another cover.
					_no_view.append({"cover": cover, "player": _player.global_position})
					_peeks_left -= 1
					_go(Tac.FIND)
			else:
				_strafe = true  # side-step out, rifle on the player
				_walk_to(cover.peek, delta, Cfg.PEEK_SPEED)
				if _tac_time > 5.0:
					_go(Tac.RETURN)
		Tac.RETURN:
			if _arrived(cover.pos):
				_start_hide()
			else:
				_strafe = _seen_time < 1.5
				_walk_to(cover.pos, delta, Cfg.STRAFE_SPEED if _strafe else Cfg.RUN_SPEED)
				if _check_timer <= 0.0:
					_check_timer = Cfg.FLANK_CHECK
					if _tac_time > 5.0 or _player_too_close():
						_go(Tac.FIND)
		Tac.OPEN:
			# enemy.gd's soldier: a firing spot in the open (bursts via AIM).
			_strafe = _seen_time < 1.5 and _flat_distance_to_player() < Cfg.STRAFE_RANGE
			super._soldier_move(delta)
			if _tac_time > Cfg.SEARCH_RETRY and not points.is_empty():
				_go(Tac.FIND)


# Moving to `target` in combat: face the player (strafe / back off) when they
# are close, in view, and off to the side of the way it goes; decided every
# half second so it doesn't flip.
func _should_strafe(target: Vector3, delta: float) -> bool:
	_strafe_timer -= delta
	if _strafe_timer > 0.0:
		return _strafe_was
	_strafe_timer = 0.5
	_strafe_was = false
	if _seen_time < 1.5 and _flat_distance_to_player() < Cfg.STRAFE_RANGE:
		var way := agent.get_next_path_position() - global_position
		if way.length_squared() < 0.01:
			way = target - global_position
		way.y = 0.0
		var to := _player.global_position - global_position
		to.y = 0.0
		_strafe_was = way.normalized().dot(to.normalized()) < cos(deg_to_rad(Cfg.STRAFE_ANGLE))
	return _strafe_was


func _go(t: Tac) -> void:
	tac = t
	_tac_time = 0.0
	_check_timer = 0.0
	_strafe_timer = 0.0
	if t == Tac.FIND or t == Tac.OPEN:
		_release_cover()


func _start_hide() -> void:
	_go(Tac.HIDE)
	var t: Vector2 = Cfg.SUPPRESS_HIDE if role == "suppress" else Cfg.HIDE_TIME
	_hide_left = randf_range(t.x, t.y)
	_check_timer = Cfg.FLANK_CHECK


func _arrived(pos: Vector3) -> bool:
	return _flat_distance(global_position, pos) <= SPOT_REACHED


func _player_too_close() -> bool:
	return not cover.is_empty() and _flat_distance(cover.pos, _player.global_position) < Cfg.TOO_CLOSE


func _cover_points() -> Array:
	var main := get_tree().current_scene
	if main and main.has_method("get_cover_points"):
		return main.get_cover_points()
	return []


## Picks the cover point: free, in range, on the far side of its object from
## the player (cheap checks first), not in a danger zone nor next to a squad
## mate's cover, then by distance (crossing a danger zone costs extra); the
## best few get two rays (hidden from the player at the point, a view from
## its peek spot). Hidden-but-no-view (tall cover only) is kept as a
## fallback. A flanker (anti-camping) tries cover off to the side of /
## behind the camping spot first. Nothing found: fight in the open.
func _find_cover() -> void:
	var chosen: Dictionary = {}
	if role == "flank" and flank_axis != Vector3.ZERO:
		chosen = _pick_cover(_cover_candidates(true))
	if chosen.is_empty():
		chosen = _pick_cover(_cover_candidates(false))
	# The way there (or to the player, with no cover) mostly in sight: hold
	# before it instead (see "Hold and push").
	# No cover at all: fighting in the open means walking into sight, so it
	# holds before the sight line whatever its length (until the team pushes).
	var r := _too_exposed(chosen.pos if not chosen.is_empty() else _player.global_position, chosen.is_empty())
	if not r.is_empty():
		var hold := _hold_spot(r)
		if not hold.is_empty():
			_release_cover()
			cover = hold
			holding = true
			_peeks_left = randi_range(Cfg.PEEKS_PER_COVER.x, Cfg.PEEKS_PER_COVER.y)
			_go(Tac.HIDE if _arrived(hold.pos) else Tac.MOVE)
			if tac == Tac.HIDE:
				_start_hide()
			return
	holding = false
	hold_time = 0.0
	if chosen.is_empty():
		_go(Tac.OPEN)
		return
	_release_cover()
	cover = chosen
	cover.owner = self
	_peeks_left = randi_range(Cfg.PEEKS_PER_COVER.x, Cfg.PEEKS_PER_COVER.y)
	_go(Tac.MOVE)


# [cost, cover point] for every usable point, cheapest first. flank: only
# points off the line the camper's kills came from, up to FLANK_RANGE m.
func _cover_candidates(flank: bool) -> Array:
	var player_pos := _player.global_position
	var mate_covers: Array[Dictionary] = []
	for m: Node in mates():
		var mc: Dictionary = m.cover
		if not mc.is_empty() and mc.owner == m:
			mate_covers.append(mc)
	var far := Cfg.FLANK_RANGE if flank else Cfg.COVER_RANGE.y
	var flank_cos := cos(deg_to_rad(Cfg.FLANK_ANGLE))
	var candidates: Array = []
	for c: Dictionary in _cover_points():
		var owner_node: Variant = c.owner
		if owner_node != null and owner_node != self and is_instance_valid(owner_node):
			continue
		if _gave_no_view(c):
			continue
		var d := _flat_distance(c.pos, player_pos)
		if d < maxf(Cfg.COVER_RANGE.x, Cfg.TOO_CLOSE + 0.5) or d > far:
			continue
		var to_player := Vector3(player_pos.x - c.pos.x, 0.0, player_pos.z - c.pos.z).normalized()
		if (c.normal as Vector3).dot(to_player) > -0.2:
			continue  # the player is on this side of the object
		if in_danger(c.pos):
			continue
		if flank and flank_axis.dot(-to_player) > flank_cos:
			continue  # on the line the kills came from
		var cost := _flat_distance(global_position, c.pos) + 0.6 * absf(d - Cfg.COVER_BEST_DISTANCE)
		var next_to_mate := false
		for mc in mate_covers:
			if _flat_distance(mc.pos, c.pos) < Cfg.SQUAD_SPACING:
				next_to_mate = true
			elif mc.object == c.object:
				cost += Cfg.SQUAD_SAME_OBJECT
		if next_to_mate:
			continue
		if not _danger.is_empty():
			cost += Cfg.DANGER_COST * danger_length(global_position, c.pos)
		candidates.append([cost, c])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return candidates


# The first candidate that hides it and has a view from its peek spot (a
# hidden tall one without a view as the fallback), within the ray budget.
func _pick_cover(candidates: Array) -> Dictionary:
	var rays := 0
	var fallback: Dictionary = {}
	for entry: Array in candidates:
		if rays + 2 > Cfg.COVER_RAY_BUDGET:
			break
		var c: Dictionary = entry[1]
		rays += 1
		if _exposed_at(c.pos, c.get("eye", Cfg.EYE_HEIGHT)):
			continue
		rays += 1
		if _clear_view_from(c.peek):
			return c
		if fallback.is_empty() and not c.get("low", false):  # low cover without a view is useless
			fallback = c
	return fallback


# True if peeking from `c` showed nothing and the player hasn't moved
# NO_VIEW_RESET m since (older entries are dropped).
func _gave_no_view(c: Dictionary) -> bool:
	var player_pos := _player.global_position
	_no_view = _no_view.filter(func(e: Dictionary) -> bool:
		return _flat_distance(e.player, player_pos) < Cfg.NO_VIEW_RESET)
	for e in _no_view:
		if e.cover == c:
			return true
	return false


## True if the player could see this soldier's head at `pos`, eyes `eye` m
## up (standing, or crouched behind low cover). Only walls and props block
## the view; the see-through fence doesn't.
func _exposed_at(pos: Vector3, eye_height := Cfg.EYE_HEIGHT) -> bool:
	var eye := _player.global_position + Vector3.UP * 1.6
	var cam := get_viewport().get_camera_3d()
	if cam:
		eye = cam.global_position
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * eye_height, eye, 1, _sight_exclusions())
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.collider == _player


func _release_cover() -> void:
	if not cover.is_empty() and cover.owner == self:
		cover.owner = null
	cover = {}


# --- Danger zones -----------------------------------------------------------------
# Where a soldier died or was hit hard, the soldiers within radio range keep
# away for DANGER_TIME s: no cover in it, paths round it (a detour waypoint
# when crossing it costs more than going round), sweeps / searches skip it.

## Every soldier on the map marks `pos` as dangerous (through the team brain,
## anti_camp.gd, which also tells soldiers that come in later).
func report_danger(pos: Vector3) -> void:
	var team := _team()
	if team:
		team.share_danger(pos)
		return
	for e in get_tree().get_nodes_in_group("hears_noise"):
		if e.has_method("mark_danger") and is_instance_valid(e):
			e.mark_danger(pos)


## A danger zone round `pos` for `left` s (refreshed if it knows one there already).
func mark_danger(pos: Vector3, left := Cfg.DANGER_TIME) -> void:
	if state == State.DEAD:
		return
	for z: Dictionary in _danger:
		if _flat_distance(z.pos, pos) < Cfg.DANGER_RADIUS * 0.5:
			z.left = maxf(z.left, left)
			return
	_danger.append({"pos": pos, "left": left})
	if _danger.size() > Cfg.DANGER_MAX:
		_danger.pop_front()
	_danger_rev += 1
	# On its way into it, or hiding in it: another cover.
	if awareness == Aware.COMBAT and not cover.is_empty() and (tac == Tac.MOVE or tac == Tac.HIDE) \
			and in_danger(cover.pos):
		_go(Tac.FIND)


## The danger zones it knows (centres, for tests).
func danger_zones() -> Array[Vector3]:
	var list: Array[Vector3] = []
	for z: Dictionary in _danger:
		list.append(z.pos)
	return list


func in_danger(pos: Vector3) -> bool:
	if pos == Vector3.INF:
		return false
	for z: Dictionary in _danger:
		if _flat_distance(z.pos, pos) < Cfg.DANGER_RADIUS:
			return true
	return false


func _age_danger(delta: float) -> void:
	var n := _danger.size()
	for z: Dictionary in _danger:
		z.left -= delta
	_danger = _danger.filter(func(z: Dictionary) -> bool: return z.left > 0.0)
	if _danger.size() != n:
		_danger_rev += 1


## Metres of the straight line a -> b inside its danger zones.
func danger_length(a: Vector3, b: Vector3) -> float:
	var total := 0.0
	for z: Dictionary in _danger:
		total += _inside_circle(a, b, z.pos, Cfg.DANGER_RADIUS)
	return total


## Metres of `path` inside its danger zones.
func path_danger(path: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(1, path.size()):
		total += danger_length(path[i - 1], path[i])
	return total


# --- Team knowledge and exposure ----------------------------------------------------

# The team brain (soldiers/anti_camp.gd) and the exposure map, if the mode has them.
func _team() -> Node:
	var main := get_tree().current_scene if is_inside_tree() else null
	return main.get("anti_camp") if main and "anti_camp" in main else null


func _exposure() -> Node:
	var main := get_tree().current_scene if is_inside_tree() else null
	var e: Node = main.get("exposure") if main and "exposure" in main else null
	return e if e and e.source != Vector3.INF else null


## The team says the player is about at `pos` (anti_camp.gd report_player):
## in combat it updates where it thinks they are; otherwise it goes into
## combat (no radio: everyone heard it).
func team_report(pos: Vector3) -> void:
	if state == State.DEAD or flee_to != Vector3.INF:
		return
	if awareness == Aware.COMBAT:
		if _seen_time > 1.0:
			_known_pos = pos
		_contact_time = 0.0
	else:
		_enter_combat(pos, false)


## Metres of `path` the player can see (0 while pushing or nothing is known).
func path_exposure(path: PackedVector3Array) -> float:
	var e := _exposure()
	return e.exposed_length(path) if e and push_left <= 0.0 else 0.0


# What walking `path` costs on top of its length: danger zones and exposure.
func _hazard(path: PackedVector3Array) -> float:
	var h := 0.0
	if not _danger.is_empty():
		h += Cfg.DANGER_COST * path_danger(path)
	h += Cfg.EXPOSED_COST * path_exposure(path)
	return h


## The cost of walking from `from` to `to` on its navmesh: the length, plus
## DANGER_COST x the part inside danger zones and EXPOSED_COST x the part in
## the player's sight (INF = no path).
func path_cost(from: Vector3, to: Vector3) -> float:
	var path := NavigationServer3D.map_get_path(get_world_3d().navigation_map, from, to, true, agent.navigation_layers)
	if path.is_empty():
		return INF
	return _path_length(path) + _hazard(path)


# Flat length of the segment a-b inside the circle (c, r).
static func _inside_circle(a: Vector3, b: Vector3, c: Vector3, r: float) -> float:
	var d := Vector2(b.x - a.x, b.z - a.z)
	var f := Vector2(a.x - c.x, a.z - c.z)
	var qa := d.dot(d)
	if qa < 1e-6:
		return 0.0
	var qb := 2.0 * f.dot(d)
	var qc := f.dot(f) - r * r
	var disc := qb * qb - 4.0 * qa * qc
	if disc <= 0.0:
		return 0.0
	var s := sqrt(disc)
	var t1 := clampf((-qb - s) / (2.0 * qa), 0.0, 1.0)
	var t2 := clampf((-qb + s) / (2.0 * qa), 0.0, 1.0)
	return maxf(t2 - t1, 0.0) * sqrt(qa)


static func _path_length(path: PackedVector3Array) -> float:
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	return length


# Where to walk for `target`: a waypoint while the way there crosses a
# danger zone or the player's sight and another way is cheaper, else the
# target itself (re-planned every 2 s).
func _safe_target(target: Vector3) -> Vector3:
	if (_danger.is_empty() and (_exposure() == null or push_left > 0.0)) or not _navmesh_ready():
		_detour = Vector3.INF
		return target
	_detour_timer -= get_physics_process_delta_time()
	if _flat_distance(target, _detour_for) > 1.0 or _detour_rev != _danger_rev or _detour_timer <= 0.0:
		_detour_for = target
		_detour_rev = _danger_rev
		_detour_timer = 2.0
		_detour = _plan_detour(global_position, target)
	if _detour != Vector3.INF:
		if _flat_distance(global_position, _detour) < 1.2:
			_detour = Vector3.INF  # there: on to the target (re-planned in 2 s)
		else:
			return _detour
	return target


## The best route from `from` to `to`: {waypoint (INF = straight there),
## cost, exposed (m in the player's sight), path (the whole way)}.
func route(from: Vector3, to: Vector3) -> Dictionary:
	var map := get_world_3d().navigation_map
	var layers := agent.navigation_layers
	var direct := NavigationServer3D.map_get_path(map, from, to, true, layers)
	if direct.is_empty():
		return {"waypoint": Vector3.INF, "cost": INF, "exposed": 0.0, "path": direct}
	var length := _path_length(direct)
	var best := {"waypoint": Vector3.INF, "cost": length + _hazard(direct), "exposed": path_exposure(direct), "path": direct}
	if best.cost - length < 1.0:
		return best
	var inside := path_danger(direct)
	var limit := length * Cfg.DANGER_DETOUR + 4.0
	for w: Vector3 in _waypoints(from, to, direct, limit):
		var p1 := NavigationServer3D.map_get_path(map, from, w, true, layers)
		var p2 := NavigationServer3D.map_get_path(map, w, to, true, layers)
		if p1.is_empty() or p2.is_empty() or _flat_distance(p1[p1.size() - 1], w) > 0.5:
			continue
		var way := _path_length(p1) + _path_length(p2)
		if way > limit:
			continue
		if inside > 0.3 and path_danger(p1) + path_danger(p2) > inside * 0.3:
			continue  # the far side of the zone, reached through it: no detour
		var cost := way + _hazard(p1) + _hazard(p2)
		if cost < best.cost - 0.5:
			var whole := p1.duplicate()
			whole.append_array(p2)
			best = {"waypoint": w, "cost": cost, "exposed": path_exposure(p1) + path_exposure(p2), "path": whole}
	return best


# Waypoints worth trying: round the danger zone the direct path crosses most,
# and hidden cover points not far off the way (covered approaches, flanks).
func _waypoints(from: Vector3, to: Vector3, direct: PackedVector3Array, limit: float) -> Array[Vector3]:
	var list: Array[Vector3] = []
	var map := get_world_3d().navigation_map
	if path_danger(direct) > 0.3:
		var zone := Vector3.INF
		var most := 0.0
		for z: Dictionary in _danger:
			var part := 0.0
			for i in range(1, direct.size()):
				part += _inside_circle(direct[i - 1], direct[i], z.pos, Cfg.DANGER_RADIUS)
			if part > most:
				most = part
				zone = z.pos
		var r := Cfg.DANGER_RADIUS + Cfg.DANGER_MARGIN
		for k in 8:
			var a := TAU * k / 8.0
			var want := zone + Vector3(cos(a), 0.0, sin(a)) * r
			var w := NavigationServer3D.map_get_closest_point(map, want)
			if _flat_distance(w, want) <= 1.5 and not in_danger(w):
				list.append(w)
	var e := _exposure()
	if e and push_left <= 0.0:
		var near: Array = []
		for c: Dictionary in _cover_points():
			var p: Vector3 = c.pos
			var around := _flat_distance(from, p) + _flat_distance(p, to)
			if around > limit or e.is_exposed(p) or in_danger(p) or _flat_distance(p, to) < 2.0:
				continue
			near.append([around, p])
		near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for i in mini(near.size(), Cfg.ROUTE_WAYPOINTS):
			list.append(near[i][1])
	return list


## The detour waypoint for walking from `from` to `to` (INF = the direct way
## is fine; see route()).
func _plan_detour(from: Vector3, to: Vector3) -> Vector3:
	return route(from, to).waypoint


# --- Hold and push ----------------------------------------------------------------------
# A way on with more than EXPOSED_LIMIT m in the player's sight isn't walked
# (unless the team pushes): the soldier holds at the last hidden spot before
# it, peeking out to the edge of the sight line to return fire, until the
# team brain (anti_camp.gd) orders a push together.

## The team pushes: exposure ignored for `t` s.
func start_push(t: float) -> void:
	if state == State.DEAD:
		return
	push_left = t
	holding = false
	hold_time = 0.0
	pushes += 1
	if awareness == Aware.COMBAT and push_spot == Vector3.INF and flee_to == Vector3.INF and state != State.AIM:
		_go(Tac.FIND)


# Tac.MOVE, once a second: the way on to its cover has become too exposed
# (new intel, a new exposure sweep) and it isn't holding or pushing.
func _route_now_exposed(delta: float) -> bool:
	_expose_check -= delta
	if _expose_check > 0.0:
		return false
	_expose_check = 1.0
	if holding or cover.is_empty():
		return false
	return not _too_exposed(cover.pos).is_empty()


## For the cover search: the way to `to` is too much in sight (and not pushing).
func _too_exposed(to: Vector3, any := false) -> Dictionary:
	if push_left > 0.0 or _exposure() == null or push_spot != Vector3.INF or flee_to != Vector3.INF:
		return {}
	var r := route(global_position, to)
	return r if r.exposed > (0.5 if any else Cfg.EXPOSED_LIMIT) else {}


## A hold spot for the route (route()): HOLD_BACK m before its first point in
## sight, peeking out just past it; already in sight: the nearest hidden
## cover point. {} = none.
func _hold_spot(r: Dictionary) -> Dictionary:
	var e := _exposure()
	var path: PackedVector3Array = r.path
	if e == null or path.size() < 2:
		return {}
	var walked := 0.0
	var first := -1.0
	var samples: Array[Vector3] = []
	var dists: Array[float] = []
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var l := a.distance_to(b)
		var steps := maxi(ceili(l / 0.5), 1)
		for s in steps + 1:
			var p := a.lerp(b, float(s) / steps)
			var d := walked + l * s / steps
			samples.append(p)
			dists.append(d)
			if first < 0.0 and e.is_exposed(p):
				first = d
		walked += l
		if first >= 0.0:
			break
	if first < 0.0:
		return {}
	var map := get_world_3d().navigation_map
	if first < 0.75:
		# Already in sight: back to the nearest hidden cover point.
		var best: Dictionary = {}
		var best_d := 14.0
		for c: Dictionary in _cover_points():
			var owner_node: Variant = c.owner
			if (owner_node != null and owner_node != self and is_instance_valid(owner_node)) or e.is_exposed(c.pos):
				continue
			var crowded := false
			for m: Node in mates():
				var mc: Dictionary = m.cover
				crowded = crowded or (not mc.is_empty() and mc.owner == m and _flat_distance(mc.pos, c.pos) < Cfg.SQUAD_SPACING)
			if crowded:
				continue
			var d := _flat_distance(global_position, c.pos)
			if d < best_d:
				best_d = d
				best = c
		if best.is_empty():
			return {}
		return {"pos": best.pos, "peek": best.peek, "normal": best.normal, "object": "hold", "low": best.low,
				"eye": best.eye, "owner": self, "hold": true}
	var hold_k := 0
	var peek := samples[samples.size() - 1]
	for k in samples.size():
		if dists[k] <= first - Cfg.HOLD_BACK:
			hold_k = k
		if dists[k] >= first + 0.6 and peek == samples[samples.size() - 1]:
			peek = samples[k]
	# Not on top of a squad mate's spot: further back along the way.
	var mate_spots: Array[Vector3] = []
	for m: Node in mates():
		var mc: Dictionary = m.cover
		if not mc.is_empty() and mc.owner == m:
			mate_spots.append(mc.pos)
	while hold_k > 0:
		var clear := true
		for q in mate_spots:
			clear = clear and _flat_distance(q, samples[hold_k]) >= Cfg.SQUAD_SPACING
		if clear:
			break
		hold_k -= 1
	var hold := samples[hold_k]
	hold = NavigationServer3D.map_get_closest_point(map, hold)
	peek = NavigationServer3D.map_get_closest_point(map, peek)
	var away := hold - peek
	away.y = 0.0
	return {"pos": hold, "peek": peek, "normal": away.normalized() if away.length() > 0.01 else Vector3.FORWARD,
			"object": "hold", "low": false, "eye": Cfg.EYE_HEIGHT, "owner": self, "hold": true}


## Every walk goes round the danger zones it knows (not the Commander's run
## for his car), and doesn't tread on a squad mate's heels.
func _walk_to(target: Vector3, delta: float, speed_mult := 1.0) -> void:
	if flee_to == Vector3.INF:
		target = _safe_target(target)
		speed_mult *= _spacing_factor()
	super._walk_to(target, delta, speed_mult)


## The detour waypoint it is walking to (INF = none; tests).
func detour_point() -> Vector3:
	return _detour


# --- Squads -------------------------------------------------------------------------
# Combat waves come in squads (soldiers_mode.gd); mission soldiers are paired
# when they spawn. Mates keep apart (cover SQUAD_SPACING m apart, no walking
# on each other's heels), and at a chokepoint towards the player one goes
# through while a mate covers.

## Its living squad mates.
func mates() -> Array:
	var list: Array = []
	if squad_id == 0:
		return list
	for e in get_tree().get_nodes_in_group("hears_noise"):
		if e != self and e.get("squad_id") == squad_id and e.state != State.DEAD:
			list.append(e)
	return list


# Slower right behind a mate walking the same way (no single file).
func _spacing_factor() -> float:
	if squad_id == 0:
		return 1.0
	var fwd := Vector3(velocity.x, 0.0, velocity.z)
	if fwd.length_squared() < 0.25:
		fwd = -global_basis.z
		fwd.y = 0.0
	fwd = fwd.normalized()
	for m: Node3D in mates():
		var mv: Vector3 = m.velocity
		if Vector2(mv.x, mv.z).length() < 0.5:
			continue
		var to := m.global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d > 0.01 and d < Cfg.SQUAD_FOLLOW_GAP and fwd.dot(to / d) > 0.6:
			return Cfg.SQUAD_FOLLOW_SLOW
	return 1.0


## True if `pos` is a narrow spot for walking along `dir`: walls on both
## sides within CHOKE_HALF_WIDTH m (a doorway, a gap, an alley).
func choke_at(pos: Vector3, dir: Vector3, exclude: Array[RID] = []) -> bool:
	var side := Vector3(-dir.z, 0.0, dir.x).normalized()
	var from := pos + Vector3.UP * 1.0
	var space := get_world_3d().direct_space_state
	for s: float in [1.0, -1.0]:
		var q := PhysicsRayQueryParameters3D.create(from, from + side * s * Cfg.CHOKE_HALF_WIDTH, 1, exclude)
		if space.intersect_ray(q).is_empty():
			return false
	return true


# The first narrow spot on its path, 0.75..CHOKE_LOOKAHEAD m ahead (INF = none).
func _choke_ahead() -> Vector3:
	var path := agent.get_current_navigation_path()
	if path.is_empty():
		return Vector3.INF
	var exclude := _sight_exclusions()
	var prev := global_position
	var walked := 0.0
	var next_sample := 0.75
	for k in range(agent.get_current_navigation_path_index(), path.size()):
		var p := path[k]
		var seg := Vector3(p.x - prev.x, 0.0, p.z - prev.z)
		var length := seg.length()
		if length < 0.01:
			continue
		var dir := seg / length
		while next_sample <= walked + length:
			if next_sample > Cfg.CHOKE_LOOKAHEAD:
				return Vector3.INF
			var at := prev + dir * (next_sample - walked)
			if choke_at(at, dir, exclude):
				return at
			next_sample += 0.75
		walked += length
		prev = p
	return Vector3.INF


## True if it may go through a chokepoint now: no mate alive, or one covers
## (behind cover, peeking or firing, or waiting at a chokepoint of its own
## with the right of way given to this one), and none is going through one.
func push_ready() -> bool:
	var list := mates()
	if list.is_empty():
		return true
	for m: Node in list:
		if m._pushing_left > 0.0:
			return false
	for m: Node in list:
		if m.awareness != Aware.COMBAT:
			continue
		if m.state == State.AIM or m.tac == Tac.HIDE or m.tac == Tac.PEEK:
			return true
		if m._choke_wait > 0.0 and get_instance_id() < m.get_instance_id():
			return true
	return false


## True while it is waiting at a chokepoint (tests).
func is_holding_choke() -> bool:
	return _choke_wait > 0.0 and _choke != Vector3.INF


# Tac.MOVE: a chokepoint ahead and the player within CHOKE_PLAYER_RANGE m:
# wait (facing the player) until push_ready() or CHOKE_WAIT s, then go
# through (CHOKE_PUSH_TIME s without checking). True while waiting.
func _hold_at_choke(delta: float) -> bool:
	if squad_id == 0 or push_left > 0.0:
		return false
	if _pushing_left > 0.0:
		_pushing_left -= delta
		return false
	_choke_timer -= delta
	if _choke_timer <= 0.0:
		_choke_timer = Cfg.CHOKE_CHECK
		_choke = _choke_ahead() if _flat_distance_to_player() < Cfg.CHOKE_PLAYER_RANGE else Vector3.INF
	if _choke == Vector3.INF:
		_choke_wait = 0.0
		return false
	if _choke_wait >= Cfg.CHOKE_WAIT or push_ready():
		_pushing_left = Cfg.CHOKE_PUSH_TIME
		_choke_wait = 0.0
		_choke = Vector3.INF
		return false
	if _choke_wait == 0.0:
		choke_waits += 1
	_choke_wait += delta
	_tac_time -= delta  # waiting doesn't count towards giving up on the cover
	_stop()
	_face_player(delta)
	if _check_timer <= 0.0:
		_check_timer = 0.25
		if _shot_cooldown <= 0.0 and can_see_player():
			_set_state(State.AIM)  # the player shows: fire from here
	_shot_cooldown -= delta
	return true


# --- Anti-camping (soldiers/anti_camp.gd) -------------------------------------------

## Its anti-camping role: "suppress", "flank" or "" (none); `axis` = where
## the player's kills came from (flat, from the spot), `spot` = the camping
## spot. A new flanker looks for flanking cover at once.
func set_role(r: String, axis := Vector3.ZERO, spot := Vector3.INF) -> void:
	var changed := r != role
	role = r
	flank_axis = axis
	camp_spot = spot
	if changed and r == "flank" and state != State.DEAD and awareness == Aware.COMBAT \
			and push_spot == Vector3.INF and flee_to == Vector3.INF and tac != Tac.FIND:
		_go(Tac.FIND)


## True if it could lob a grenade at `spot` now: in combat, not busy firing,
## GRENADE_RANGE m away, a clear line to a point above it.
func can_throw_at(spot: Vector3) -> bool:
	_throw_flight = 0.0
	if state != State.CHASE or awareness != Aware.COMBAT or not _player_alive():
		return false
	var d := _flat_distance(global_position, spot)
	if d < Cfg.GRENADE_RANGE.x or d > Cfg.GRENADE_RANGE.y:
		return false
	# The normal arc, else higher lobs (over a wall, round a corner).
	var flights: Array[float] = [_default_flight(d)]
	for t: float in Cfg.GRENADE_LOBS:
		flights.append(t)
	var exclude := _sight_exclusions()
	if _player:
		exclude.append(_player.get_rid())
	for t in flights:
		if _arc_clear(_throw_from(spot), spot, t, exclude):
			_throw_flight = t
			return true
	return false


func _default_flight(d: float) -> float:
	return lerpf(Cfg.GRENADE_FLIGHT.x, Cfg.GRENADE_FLIGHT.y, clampf(d / Cfg.GRENADE_RANGE.y, 0.0, 1.0))


func _throw_from(spot: Vector3) -> Vector3:
	var to := spot - global_position
	to.y = 0.0
	return global_position + Vector3.UP * stats.height * 0.9 + to.normalized() * 0.45


# Nothing solid along the arc from `from` to `to` taking `flight` s (8 steps,
# the last tenth left out: it comes down on the floor there).
func _arc_clear(from: Vector3, to: Vector3, flight: float, exclude: Array[RID]) -> bool:
	var g: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	var v := EnemyGrenade.launch_velocity(from, to + Vector3.UP * 0.1, flight, g)
	var space := get_world_3d().direct_space_state
	var prev := from
	for i in range(1, 9):
		var t := flight * 0.9 * i / 8.0
		var p := from + v * t + Vector3.DOWN * 0.5 * g * t * t
		var q := PhysicsRayQueryParameters3D.create(prev, p, 1, exclude)
		if not space.intersect_ray(q).is_empty():
			return false
		prev = p
	return true


## Throws a grenade that lands at `spot` (anti_camp.gd decides when, after
## can_throw_at found a clear arc). A radio blip goes with it.
func throw_grenade(spot: Vector3) -> bool:
	var main := get_tree().current_scene
	if main == null or state == State.DEAD:
		return false
	var to := spot - global_position
	to.y = 0.0
	var from := _throw_from(spot)
	var flight := _throw_flight if _throw_flight > 0.0 else _default_flight(to.length())
	_throw_flight = 0.0
	var g := EnemyGrenade.new()
	g.thrower = self
	g.victim = _player
	g.position = from
	g.linear_velocity = EnemyGrenade.launch_velocity(from, spot + Vector3.UP * 0.1, flight,
			ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	main.add_child(g)
	grenades_thrown += 1
	rotation.y = atan2(-to.x, -to.z)
	_prev_yaw = rotation.y
	growl_player.play()
	if _tree:
		_tree.set(P_FIRE, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	return true


# --- Debug view (Settings > Debug: AI view) ---------------------------------------

## What it is doing, in a word (the debug label; tests).
func ai_state_name() -> String:
	if state == State.DEAD:
		return ""
	if flee_to != Vector3.INF:
		return "flee"
	match awareness:
		Aware.UNAWARE:
			return "patrol"
		Aware.SUSPICIOUS:
			return "investigate"
		Aware.SEARCH:
			return "search"
	if push_spot != Vector3.INF:
		return "push (zone)"
	if push_left > 0.0:
		return "push"
	if holding:
		return "hold"
	if role != "":
		return role
	if is_holding_choke():
		return "wait (door)"
	return "fight"


func _update_debug_label(delta: float) -> void:
	if not Settings.debug_ai:
		if _debug_label:
			_debug_label.visible = false
		return
	_debug_timer -= delta
	if _debug_timer > 0.0 and _debug_label:
		return
	_debug_timer = 0.25
	if _debug_label == null:
		_debug_label = make_icon()
		_debug_label.name = "AIDebugLabel"
		_debug_label.font_size = 36
		_debug_label.modulate = Color(0.6, 1.0, 0.7)
		add_child(_debug_label)
	var text := ai_state_name()
	if text != "" and awareness == Aware.COMBAT:
		text += " · %s" % Tac.keys()[tac].to_lower()
		if squad_id != 0:
			text += " · sq%d" % squad_id
	_debug_label.text = text
	_debug_label.visible = text != ""
	_debug_label.position.y = stats.height + Cfg.ICON_HEIGHT + 0.3 - 0.6 * _crouch_amount



# --- Turning --------------------------------------------------------------------

# Turns at most TURN_RATE degrees/s, easing in at the end (no snapping).
# While strafing it keeps facing the player whichever way it walks. Called
# twice in a physics frame (walk, then face the player), the last one wins:
# one step a frame.
func _turn_towards(dir: Vector3, delta: float) -> void:
	var frame := Engine.get_physics_frames()
	if frame != _turn_frame:
		_turn_frame = frame
		_turn_from = rotation.y
	if _strafe and _player:
		dir = _player.global_position - global_position
		dir.y = 0.0
		dir = dir.normalized()
	if dir.length_squared() < 0.001:
		return
	var diff := wrapf(atan2(-dir.x, -dir.z) - _turn_from, -PI, PI)
	var rate := minf(deg_to_rad(Cfg.TURN_RATE), absf(diff) * Cfg.TURN_GAIN)
	rotation.y = _turn_from + signf(diff) * minf(absf(diff), rate * delta)


# --- Animation --------------------------------------------------------------------

## The tree every soldier shares (the playback state lives in each
## AnimationTree):
##   loco        BlendSpace2D by velocity (x = right, y = forward; 1 = walking,
##               2 = running): centre = "stand" (BlendSpace1D relaxed .. aim),
##               walk, walk_back, walk_left, walk_right, run
##   loco_speed  TimeScale (ground speed / the clips' speed)
##   action      Transition: loco | crouch | aim | jab | death
##   fire        OneShot: the firing clip on each shot
##   hit         OneShot: the hit reaction, blended out after HIT_REACT_TIME
static func _tree_root() -> AnimationNodeBlendTree:
	if _shared_tree:
		return _shared_tree
	var bt := AnimationNodeBlendTree.new()
	var stand := AnimationNodeBlendSpace1D.new()
	stand.add_blend_point(_clip("relaxed"), 0.0, -1, &"relaxed")
	stand.add_blend_point(_clip("aim"), 1.0, -1, &"aim")
	stand.min_space = 0.0
	stand.max_space = 1.0
	var loco := AnimationNodeBlendSpace2D.new()
	loco.min_space = Vector2(-1.0, -1.0)
	loco.max_space = Vector2(1.0, 2.0)
	loco.add_blend_point(stand, Vector2.ZERO, -1, &"stand")
	loco.add_blend_point(_clip("walk"), Vector2(0.0, 1.0), -1, &"walk")
	loco.add_blend_point(_clip("walk_back"), Vector2(0.0, -1.0), -1, &"walk_back")
	loco.add_blend_point(_clip("walk_left"), Vector2(-1.0, 0.0), -1, &"walk_left")
	loco.add_blend_point(_clip("walk_right"), Vector2(1.0, 0.0), -1, &"walk_right")
	loco.add_blend_point(_clip("run"), Vector2(0.0, 2.0), -1, &"run")
	bt.add_node(&"loco", loco)
	bt.add_node(&"loco_speed", AnimationNodeTimeScale.new())
	bt.connect_node(&"loco_speed", 0, &"loco")
	bt.add_node(&"crouch", _clip("crouch"))
	bt.add_node(&"aim", _clip("aim"))
	bt.add_node(&"jab_clip", _clip("shoot"))
	bt.add_node(&"jab_speed", AnimationNodeTimeScale.new())
	bt.add_node(&"jab_seek", AnimationNodeTimeSeek.new())
	bt.connect_node(&"jab_speed", 0, &"jab_clip")
	bt.connect_node(&"jab_seek", 0, &"jab_speed")
	bt.add_node(&"death_clip", _clip("death"))
	bt.add_node(&"death_speed", AnimationNodeTimeScale.new())
	bt.connect_node(&"death_speed", 0, &"death_clip")
	var action := AnimationNodeTransition.new()
	action.xfade_time = 0.2
	for n: String in ["loco", "crouch", "aim", "jab", "death"]:
		action.add_input(n)
	bt.add_node(&"action", action)
	bt.connect_node(&"action", 0, &"loco_speed")
	bt.connect_node(&"action", 1, &"crouch")
	bt.connect_node(&"action", 2, &"aim")
	bt.connect_node(&"action", 3, &"jab_seek")
	bt.connect_node(&"action", 4, &"death_speed")
	var fire := AnimationNodeOneShot.new()
	fire.fadein_time = 0.02
	fire.fadeout_time = 0.08
	bt.add_node(&"fire", fire)
	bt.add_node(&"fire_clip", _clip("shoot"))
	bt.connect_node(&"fire", 0, &"action")
	bt.connect_node(&"fire", 1, &"fire_clip")
	var hit := AnimationNodeOneShot.new()
	hit.fadein_time = 0.08
	hit.fadeout_time = 0.3
	bt.add_node(&"hit", hit)
	bt.add_node(&"hit_clip", _clip("hit"))
	bt.add_node(&"hit_speed", AnimationNodeTimeScale.new())
	bt.connect_node(&"hit_speed", 0, &"hit_clip")
	bt.connect_node(&"hit", 0, &"fire")
	bt.connect_node(&"hit", 1, &"hit_speed")
	bt.connect_node(&"output", 0, &"hit")
	_shared_tree = bt
	return bt


static func _clip(anim_name: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = anim_name
	return a


## Settings > Animations: New. The same layout as _tree_root with the Pro
## Rifle Pack ("pro/..." clips):
##   loco      Blend2 "move": still (idle .. aiming idle by stance) |
##             loco_speed (8 directions x walk / run / sprint, matched to
##             the ground speed: anim/pro_locomotion.gd)
##   crouch    crouch idle .. crouching aiming idle (stance)
##   aim       aiming idle; jab, fire and hit: the classic clips
##   death     death_pick: the clip for the killing hit's direction
static func _tree_root_new() -> AnimationNodeBlendTree:
	if _shared_tree_new:
		return _shared_tree_new
	var bt := AnimationNodeBlendTree.new()
	# Standing: turning on the spot steps the feet (the turn clips in place,
	# looped, at the speed of the turn), else idle .. aiming idle.
	var still := AnimationNodeBlendSpace1D.new()
	still.min_space = -1.0
	still.max_space = 1.0
	still.add_blend_point(_turn_steps("turn_l"), -1.0, -1, &"tl")
	still.add_blend_point(ProLoco.pair("idle", "idle_aim"), 0.0, -1, &"still")
	still.add_blend_point(_turn_steps("turn_r"), 1.0, -1, &"tr")
	bt.add_node(&"still_turn", still)
	ProLoco.add_moving(bt, "loco", LOCO_GAITS)
	var move := AnimationNodeBlend2.new()
	move.set_use_sync(true)
	bt.add_node(&"move", move)
	bt.connect_node(&"move", 0, &"still_turn")
	bt.connect_node(&"move", 1, &"loco_speed")
	bt.add_node(&"crouch", ProLoco.pair("crouch_idle", "crouch_aim"))
	bt.add_node(&"aim", ProLoco.clip("idle_aim"))
	bt.add_node(&"jab_clip", _clip("shoot"))
	bt.add_node(&"jab_speed", AnimationNodeTimeScale.new())
	bt.add_node(&"jab_seek", AnimationNodeTimeSeek.new())
	bt.connect_node(&"jab_speed", 0, &"jab_clip")
	bt.connect_node(&"jab_seek", 0, &"jab_speed")
	var deaths := AnimationNodeTransition.new()
	deaths.xfade_time = 0.0
	for i in DEATHS.size():
		deaths.add_input(DEATHS[i])
		bt.add_node(StringName("d_" + DEATHS[i]), ProLoco.clip(DEATHS[i]))
	bt.add_node(&"death_pick", deaths)
	for i in DEATHS.size():
		bt.connect_node(&"death_pick", i, StringName("d_" + DEATHS[i]))
	bt.add_node(&"death_speed", AnimationNodeTimeScale.new())
	bt.connect_node(&"death_speed", 0, &"death_pick")
	var action := AnimationNodeTransition.new()
	action.xfade_time = 0.2
	for n: String in ["loco", "crouch", "aim", "jab", "death"]:
		action.add_input(n)
	bt.add_node(&"action", action)
	bt.connect_node(&"action", 0, &"move")
	bt.connect_node(&"action", 1, &"crouch")
	bt.connect_node(&"action", 2, &"aim")
	bt.connect_node(&"action", 3, &"jab_seek")
	bt.connect_node(&"action", 4, &"death_speed")
	var fire := AnimationNodeOneShot.new()
	fire.fadein_time = 0.02
	fire.fadeout_time = 0.08
	bt.add_node(&"fire", fire)
	bt.add_node(&"fire_clip", _clip("shoot"))
	bt.connect_node(&"fire", 0, &"action")
	bt.connect_node(&"fire", 1, &"fire_clip")
	var hit := AnimationNodeOneShot.new()
	hit.fadein_time = 0.08
	hit.fadeout_time = 0.3
	bt.add_node(&"hit", hit)
	bt.add_node(&"hit_clip", _clip("hit"))
	bt.add_node(&"hit_speed", AnimationNodeTimeScale.new())
	bt.connect_node(&"hit_speed", 0, &"hit_clip")
	bt.connect_node(&"hit", 0, &"fire")
	bt.connect_node(&"hit", 1, &"hit_speed")
	bt.connect_node(&"output", 0, &"hit")
	_shared_tree_new = bt
	return bt


# A turn clip looped (its hips' turn was taken out at import: it steps in
# place), with its own speed ("speed" TimeScale).
static func _turn_steps(anim_name: String) -> AnimationNodeBlendTree:
	var bt := AnimationNodeBlendTree.new()
	var c := ProLoco.clip(anim_name)
	c.use_custom_timeline = true
	c.timeline_length = 1.0
	c.stretch_time_scale = true
	c.loop_mode = Animation.LOOP_LINEAR
	bt.add_node(&"clip", c)
	bt.add_node(&"speed", AnimationNodeTimeScale.new())
	bt.connect_node(&"speed", 0, &"clip")
	bt.connect_node(&"output", 0, &"speed")
	return bt


# The AnimationPlayer from enemy.gd keeps the clips but stops driving the
# skeleton; the tree does.
func _setup_tree() -> void:
	var lib := Types.anim_library(kind)
	if not lib.has_animation("walk_left"):
		return  # an old library: enemy.gd's AnimationPlayer keeps playing
	if _clip_speeds.is_empty():
		var clips := {"walk": "walk", "back": "walk_back", "left": "walk_left", "right": "walk_right", "run": "run"}
		for k: String in clips:
			var clip: String = clips[k]
			_clip_speeds[k] = maxf(lib.get_animation(clip).get_meta("ground_speed", 1.0), 0.1)
	anim.stop()
	anim.active = false
	new_anims = Settings.new_animations()
	if new_anims and _pro_lib == null:
		_pro_lib = load(MCfg.LIBRARY)
	_tree = _new_tree()
	if new_anims:
		_loco = ProLoco.new(_pro_lib, LOCO_GAITS, stats.model_scale)
		_motion = SoldierMotion.new()
		_motion.name = "SoldierMotion"
		if Settings.effective_quality() > Settings.Quality.LOW:
			_motion.foot_ik = FootIK.new()
			_motion.foot_exclude.assign([get_rid()])
		_skel.add_child(_motion)
	_stance = 1.0 if awareness == Aware.COMBAT else 0.0
	_set_stance()
	_tree.active = true


# The AnimationTree (on the model, inactive) with its libraries, the shared
# tree and the fixed speeds.
func _new_tree() -> AnimationTree:
	var t := AnimationTree.new()
	t.name = "AnimationTree"
	t.active = false
	$Model.add_child(t)
	t.root_node = t.get_path_to(_skel.get_parent())
	t.add_animation_library(&"", Types.anim_library(kind))
	if new_anims:
		t.add_animation_library(&"pro", _pro_lib)
		t.tree_root = _tree_root_new()
	else:
		t.tree_root = _tree_root()
	t.set(P_LOCO_SPEED, 1.0)
	t.set(P_JAB_SPEED, stats.anim_speed.attack)
	t.set(P_DEATH_SPEED, stats.anim_speed.death)
	t.set(P_HIT_SPEED, Cfg.HIT_REACT_SPEED)
	return t


## The clip blend the tree is in ("loco", "crouch", "aim", "jab", "death"; for tests).
func anim_action() -> String:
	return _action


## The locomotion blend position (x = right, y = forward) and its playback speed (for tests).
func anim_blend() -> Vector3:
	return Vector3(_blend.x, _blend.y, _anim_scale)


# Every frame: the clip blend for the state, and the locomotion blend from
# the velocity in the soldier's own frame (x = its right, y = forward).
func _update_anim(delta: float) -> void:
	if _tree == null:
		return
	var action := "loco"
	match state:
		State.DEAD:
			action = "death"
		State.ATTACK:
			action = "jab"
		State.AIM:
			action = "aim"
		_:
			if wants_crouch():
				action = "crouch"
	if action != _action:
		_action = action
		_tree.set(P_ACTION, action)
	if _hit_left > 0.0:
		_hit_left -= delta
		if _hit_left <= 0.0:
			_tree.set(P_HIT, AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
	var aiming := awareness == Aware.COMBAT or awareness == Aware.SEARCH
	_stance = move_toward(_stance, 1.0 if aiming else 0.0, Cfg.STANCE_SMOOTH * delta)
	_set_stance()
	var yaw_rate := wrapf(rotation.y - _prev_yaw, -PI, PI) / maxf(delta, 0.0001)
	_prev_yaw = rotation.y
	_yaw_rate = lerpf(_yaw_rate, yaw_rate, clampf(10.0 * delta, 0.0, 1.0))
	var ms: float = stats.model_scale
	var v := Vector3(velocity.x, 0.0, velocity.z) if state == State.CHASE else Vector3.ZERO
	var local := Vector2(v.dot(global_basis.x), v.dot(-global_basis.z))
	if new_anims:
		_update_loco_new(delta, local)
		return
	var speed := local.length()
	var target := Vector2.ZERO
	var scale := 1.0
	if speed > 0.15:
		var dir := local / speed
		if dir.y > 0.7 and speed > _clip_speeds.walk * ms * Cfg.RUN_FORWARD:
			target = Vector2(dir.x, 2.0 * dir.y)
			scale = speed / (_clip_speeds.run * ms)
		else:
			var along: float = _clip_speeds.walk if dir.y >= 0.0 else _clip_speeds.back
			var side: float = _clip_speeds.right if dir.x >= 0.0 else _clip_speeds.left
			var ref := (along * dir.y * dir.y + side * dir.x * dir.x) * ms
			target = dir * minf(speed / (0.5 * ref), 1.0)
			scale = speed / ref
	elif absf(_yaw_rate) > 0.8 and state == State.CHASE and not wants_crouch():
		# Turning on the spot: small side steps so the feet move with it.
		target = Vector2(-signf(_yaw_rate) * minf(absf(_yaw_rate) * Cfg.TURN_STEP, 0.6), 0.0)
	var k := clampf(Cfg.BLEND_SMOOTH * delta, 0.0, 1.0)
	_blend = _blend.lerp(target, k)
	_anim_scale = lerpf(_anim_scale, clampf(scale, Cfg.ANIM_SCALE.x, Cfg.ANIM_SCALE.y), k)
	_tree.set(P_LOCO, _blend)
	_tree.set(P_LOCO_SPEED, _anim_scale)


func _set_stance() -> void:
	if new_anims:
		_tree.set(&"parameters/still_turn/still/blend_position", _stance)
		_tree.set(&"parameters/crouch/blend_position", _stance)
	else:
		_tree.set(P_STANCE, _stance)


# New: the 8-direction blend from the smoothed velocity in the soldier's
# frame (x = right, y = forward), at the cycle rate of its ground speed.
func _update_loco_new(delta: float, local: Vector2) -> void:
	var k := clampf(MCfg.BLEND_SMOOTH * delta, 0.0, 1.0)
	var prev := _vel_s
	_vel_s = _vel_s.lerp(local, k)
	if delta > 0.0:
		_accel_s = _accel_s.lerp((_vel_s - prev) / delta, clampf(MCfg.LEAN_SMOOTH * delta, 0.0, 1.0))
	if _motion:
		_motion.forward = -global_basis.z
		_motion.lean = (_accel_s * MCfg.LEAN_PER_ACCEL).limit_length(MCfg.LEAN_MAX) \
				if state == State.CHASE and not wants_crouch() else Vector2.ZERO
		if _motion.foot_ik:
			var cam := get_viewport().get_camera_3d()
			_motion.foot_ground = global_position.y
			_motion.foot_delta = delta
			_motion.foot_on = state != State.DEAD and is_on_floor() and (cam == null
					or cam.global_position.distance_squared_to(global_position) < MCfg.FOOT_RANGE * MCfg.FOOT_RANGE)
	# Turning on the spot (the yaw is code-driven, rate-limited): the turn
	# clips' steps, at the clip speed of the turn.
	var turn := 0.0
	var turn_rate := 1.0
	if local.length() < 0.15 and state == State.CHASE and not wants_crouch() \
			and absf(_yaw_rate) > MCfg.TURN_SOLDIER_MIN:
		turn = -signf(_yaw_rate) * smoothstep(MCfg.TURN_SOLDIER_MIN, MCfg.TURN_SOLDIER_MIN * 2.0, absf(_yaw_rate))
		# The clip turns 90 deg per second (its loop stretched to 1 s).
		turn_rate = clampf(absf(_yaw_rate) / (PI * 0.5), MCfg.TURN_SOLDIER_RATE.x, MCfg.TURN_SOLDIER_RATE.y)
	_turn_blend = lerpf(_turn_blend, turn, k)
	_tree.set(&"parameters/still_turn/blend_position", _turn_blend)
	_tree.set(&"parameters/still_turn/tl/speed/scale", turn_rate)
	_tree.set(&"parameters/still_turn/tr/speed/scale", turn_rate)
	var speed := _vel_s.length()
	if speed > MCfg.DIR_HOLD_SPEED:
		_move_angle = ProLoco.angle_of(_vel_s)
	var mv: float = _loco.apply(_tree, "loco", speed, _move_angle)
	_tree.set(&"parameters/move/blend_amount", mv)
	var d: Vector3 = _loco.drive(speed, _move_angle)
	# anim_blend() (tests): direction x gait level, like the classic blend.
	var dir := _vel_s / speed if speed > 0.01 else Vector2.ZERO
	_blend = dir * d.x * mv
	_anim_scale = d.z


## New: the cycle rate the locomotion plays at for this ground speed and
## direction (tests compare it with anim_blend().z).
func loco_rate(speed: float, local: Vector2) -> float:
	return _loco.drive(speed, ProLoco.angle_of(local)).z if _loco else 0.0


# enemy.gd's clip per state, through the tree (only what the action blend
# in _update_anim doesn't cover).
func _play_state_anim(new_state: State) -> void:
	if _tree == null:
		super._play_state_anim(new_state)
		return
	match new_state:
		State.ATTACK:
			var rate: float = stats.anim_speed.attack
			var strike: float = anim.get_animation(stats.anims.attack).get_meta("hit_time", 0.0)
			_tree.set(P_JAB_SPEED, rate)
			_tree.set(P_JAB_SEEK, maxf(strike - stats.attack_hit_time * rate, 0.0))
		State.DEAD:
			var quick := 1.25 if _last_headshot or _last_hit_force > 2.5 else 1.0
			_tree.set(P_DEATH_SPEED, (MCfg.DEATH_SPEED if new_anims else stats.anim_speed.death) * quick)
			_tree.set(P_HIT, AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
			_hit_left = 0.0
			if new_anims:
				_start_death_new()
	_update_anim(0.0)


## New: the death clip for where the killing hit came from (front, back,
## right, left; headshots front / back; crouched + headshot), then on High
## quality a ragdoll (anim/ragdoll.gd) a moment into it.
func _start_death_new() -> void:
	var from := -_last_hit_dir  # the hit pushed along _last_hit_dir: it came from the other way
	if from.length_squared() < 1e-6 and _player:
		from = _player.global_position - global_position
	death_clip = ProLoco.death_clip(from, -global_basis.z, _last_headshot, _crouch_amount > 0.5)
	_tree.set(&"parameters/death_pick/transition_request", death_clip)
	if _motion:
		_motion.lean = Vector2.ZERO
	if not Ragdoll.allowed():
		return
	var push := _last_hit_dir * MCfg.RAGDOLL_PUSH
	var life := _life
	get_tree().create_timer(MCfg.RAGDOLL_DELAY, false).timeout.connect(func() -> void:
		if is_instance_valid(self) and is_inside_tree() and state == State.DEAD and _life == life:
			ragdoll = Ragdoll.start(self, _skel, push, CORPSE_TIME - 1.0 - MCfg.RAGDOLL_DELAY)
			if ragdoll and _tree:
				_tree.active = false)


func _spins_on_death() -> bool:
	return not new_anims


# --- Bursts --------------------------------------------------------------------

func _set_state(new_state: State) -> void:
	if new_state != State.AIM:
		super._set_state(new_state)
		return
	# Raise the rifle (no warning laser in this mode), then a burst.
	state = State.AIM
	_state_time = 0.0
	_shots_left = randi_range(Cfg.BURST.x, Cfg.BURST.y)
	_burst_timer = 0.0
	if _tree == null:
		_play_from_start(stats.anims.shoot, 0.15)
		anim.seek(AIM_POSE_TIME, true)
		anim.pause()
	# Rescue missions: some bursts go at the hostage (when it can see him).
	_target = _player
	if is_instance_valid(alt_target) and alt_chance > 0.0 and randf() < alt_chance \
			and alt_target.has_method("is_targetable") and alt_target.call("is_targetable") \
			and _clear_view_to(alt_target.global_position + Vector3.UP * 0.9):
		_target = alt_target


## What the current burst is aimed at (the player unless it chose the hostage).
func _burst_target() -> Node3D:
	return _target if is_instance_valid(_target) else _player


## True if nothing solid is between the soldier's eyes and `point`.
func _clear_view_to(point: Vector3) -> bool:
	var from: Vector3 = global_position + Vector3.UP * stats.height * 0.85
	var q := PhysicsRayQueryParameters3D.create(from, point, SIGHT_MASK, _sight_exclusions())
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# AIM state: raise, then fire _shots_left bullets BURST_INTERVAL apart.
func _aim(delta: float) -> void:
	_stop()
	_perceive(delta)
	var tgt := _burst_target()
	var to := tgt.global_position - global_position
	to.y = 0.0
	_turn_towards(to.normalized(), delta)
	if not _player_alive() or (tgt != _player and not tgt.call("is_targetable")):
		_end_burst()
		return
	if _state_time < Cfg.AIM_TIME:
		return
	if _tree == null and not anim.is_playing():
		anim.play()  # the firing motion of the clip
	_burst_timer -= delta
	if _burst_timer > 0.0:
		return
	if _shots_left <= 0:
		_end_burst()
		return
	_fire()
	_shots_left -= 1
	_burst_timer = Cfg.BURST_INTERVAL


func _end_burst() -> void:
	_shot_cooldown = randf_range(SHOT_COOLDOWN.x, SHOT_COOLDOWN.y)
	_set_state(State.CHASE)
	if push_spot != Vector3.INF:
		_shot_cooldown = randf_range(Mission.PUSH_FIRE_COOLDOWN.x, Mission.PUSH_FIRE_COOLDOWN.y)
		return
	if tac == Tac.OPEN:
		return
	_peeks_left -= 1
	if role == "suppress":
		_peeks_left = maxi(_peeks_left, 1)  # keeps the spot under fire from this cover
	_go(Tac.RETURN if not cover.is_empty() and _peeks_left > 0 else Tac.FIND)


## One bullet at the burst's target (the player, or the hostage in a Rescue
## mission): hits with hit_chance(), otherwise goes past. Walls and props stop it.
func _fire() -> void:
	var tgt := _burst_target()
	var from := _muzzle.global_position
	var chest := tgt.global_position + Vector3.UP * (1.2 if tgt == _player else 0.9)
	var tv: Vector3 = tgt.get("velocity") if tgt.get("velocity") is Vector3 else Vector3.ZERO
	var speed := Vector2(tv.x, tv.z).length()
	var target := chest
	var chance := hit_chance(_flat_distance(global_position, tgt.global_position), speed)
	var team := _team()
	if tgt == _player and team:
		# A player standing still and firing gets easier to hit (anti_camp.gd still_bonus).
		chance += maxf(Cfg.HIT_NEAR - chance, 0.0) * Cfg.STILL_GAIN * team.still_bonus()
		team.on_soldier_fired(self)
	if randf() > chance:
		var side := (chest - from).cross(Vector3.UP).normalized()
		target += side * randf_range(Cfg.MISS_OFFSET.x, Cfg.MISS_OFFSET.y) * (1.0 if randf() < 0.5 else -1.0) \
				+ Vector3.UP * randf_range(-0.3, 0.6)
	var dir := (target - from).normalized()
	var mask := SIGHT_MASK
	if tgt != _player and tgt is CollisionObject3D:
		mask |= (tgt as CollisionObject3D).collision_layer
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * Cfg.SHOT_RANGE, mask, _sight_exclusions())
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider is StaticBody3D and from.distance_to(hit.position) < MUZZLE_BLOCKED:
		# Peeking at a corner, the eyes see past it but the muzzle is still
		# behind it: the bullet goes from the eyes' line instead (same aim).
		var eye: Vector3 = global_position + Vector3.UP * stats.height * 0.85
		var eye_dir := (target - eye).normalized()
		var q2 := PhysicsRayQueryParameters3D.create(eye, eye + eye_dir * Cfg.SHOT_RANGE, mask, _sight_exclusions())
		var hit2 := get_world_3d().direct_space_state.intersect_ray(q2)
		if hit2.is_empty() or eye.distance_to(hit2.position) > MUZZLE_BLOCKED:
			hit = hit2
			dir = eye_dir
			from = eye
	var end := from + dir * Cfg.SHOT_RANGE
	var hit_player := false
	if not hit.is_empty():
		end = hit.position
		if hit.collider == _player:
			hit_player = true
			_player.take_damage(Cfg.SHOT_DAMAGE)
			end -= dir * minf(Cfg.TRACER_HIT_SHORT, from.distance_to(end) * 0.5)
		elif hit.collider == tgt and tgt.has_method("take_bullet"):
			tgt.call("take_bullet", global_position)
	if is_instance_valid(alt_target) and alt_target.has_method("bullet_passed"):
		alt_target.call("bullet_passed", from, end)  # the hostage ducks when bullets fly close
	shots_fired += 1
	get_tree().call_group(&"minimap", &"on_enemy_shot", _muzzle.global_position, false, self)  # ui/minimap.gd
	if _tree:
		_tree.set(P_FIRE, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	_launch_tracer(_muzzle.global_position, end)
	_muzzle_flash.global_position = _muzzle.global_position
	_muzzle_flash.scale = Vector3.ONE * randf_range(0.8, 1.2)
	_muzzle_flash.visible = true
	_flash_left = Cfg.FLASH_TIME
	_gun_sfx.pitch_scale = randf_range(0.93, 1.07)
	_gun_sfx.play()
	if tgt == _player:
		shot_at_player.emit(global_position, hit_player)


func _launch_tracer(from: Vector3, to: Vector3) -> void:
	var i := _next_tracer
	_next_tracer = (_next_tracer + 1) % _tracers.size()
	var length := from.distance_to(to)
	if length < 0.5:
		return
	# Starts half a streak out of the muzzle, so it shows on the first frame.
	_tracer_runs[i] = {"from": from, "dir": (to - from) / length, "length": length,
			"travelled": Cfg.TRACER_LENGTH * 0.5}
	_stretch(_tracers[i], from, from + (to - from) / length * minf(Cfg.TRACER_LENGTH * 0.5, length))
	_tracers[i].visible = true


## True while a tracer or the muzzle flash is on screen (for tests).
func fx_visible() -> bool:
	if _muzzle_flash.visible:
		return true
	for t in _tracers:
		if t.visible:
			return true
	return false


func is_gun_sound_playing() -> bool:
	return _gun_sfx.playing


# --- Hits, death, relocation ---------------------------------------------------

func take_damage(amount: int, hit_position := Vector3.ZERO, hit_normal := Vector3.UP, headshot := false) -> void:
	if armor < 1.0 and not headshot:
		# The vest: body hits lose part of their damage (fractions rolled).
		var scaled := amount * armor
		amount = int(scaled) + (1 if randf() < scaled - int(scaled) else 0)
	super.take_damage(amount, hit_position, hit_normal, headshot)
	if state == State.DEAD:
		return
	# Heavy fire: the squad keeps away from here for a while.
	var now := Time.get_ticks_msec() / 1000.0
	_hit_times.append(now)
	_hit_times = _hit_times.filter(func(t: float) -> bool: return now - t <= Cfg.DANGER_HEAVY_WINDOW)
	if _hit_times.size() >= Cfg.DANGER_HEAVY_HITS and _heavy_left <= 0.0:
		_heavy_left = Cfg.DANGER_REMARK
		report_danger(global_position)
	raise_alert()
	if _tree:
		_tree.set(P_HIT, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		_hit_left = Cfg.HIT_REACT_TIME
	# Shot while out: duck back behind the cover.
	if not cover.is_empty() and tac == Tac.PEEK:
		_go(Tac.RETURN)


func _die() -> void:
	super._die()
	report_danger(global_position)
	_release_cover()
	_muzzle_flash.visible = false
	_radio_left = 0.0


func relocate(pos: Vector3) -> void:
	super.relocate(pos)
	_go(Tac.FIND)
