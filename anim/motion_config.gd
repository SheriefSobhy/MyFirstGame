extends RefCounted
## Settings > Animations: New. Every number of the Pro Rifle Pack motion
## (anim/pro_locomotion.gd, tps/tps_character.gd new tree, the Combat
## soldier's new tree in soldiers/tactical_soldier.gd, anim/foot_ik.gd,
## anim/ragdoll.gd, the sprint FOV in player.gd). Visual only: nothing here
## changes speeds, hitboxes, damage, navigation or AI.

## The library (tools/mixamo_anims.gd "rifle_pro", from
## art_source/mixamo/pro_rifle_pack/), added to the AnimationTrees as "pro".
const LIBRARY := "res://assets/models/enemies/rifle_pro_anims.res"

# --- Locomotion ---------------------------------------------------------------

## Every locomotion loop is stretched to this cycle (s) in the tree, so walk,
## run, sprint and the 8 directions stay in step (the import starts each loop
## at the left foot's swing); the speed of the cycle comes from the ground
## speed (pro_locomotion.gd drive: no foot sliding).
const CYCLE := 1.0
## Playback rate limits, x the clips' recorded speed.
const RATE := Vector2(0.4, 1.6)
## Stride trim per clip (x the calibrated stride, so a shorter one plays
## faster): the planted foot of these three still slid ~0.4 m/s in the blend
## tree with the clip's measured ground speed; ~0.1-0.2 with it. Kept here,
## not in the library, so re-running loco_calibrate keeps it.
const STRIDE_TRIM := {"run_b": 0.93, "run_bl": 0.93, "run_l": 0.93}
## Gaits blend only within this share either side of the switch speed (the
## geometric mean of the two gaits' speeds averaged over the 8 directions,
## the same for every direction); elsewhere one gait plays alone,
## time-scaled (mixing two gaits' steps slides a little).
const GAIT_BAND := 0.08
## Setting off / stopping: the moving clips fade in up to this share of the
## slowest gait's speed (idle below it, smoothed with BLEND_SMOOTH).
const START_SHARE := 0.6
## 1/s, how fast the blend follows the velocity (smooth starts and stops).
const BLEND_SMOOTH := 9.0
## Below this ground speed (m/s) the direction of the last move is kept.
const DIR_HOLD_SPEED := 0.4
## Acceleration lean: rad per m/s² (forward accel leans forward, side accel
## rolls into the turn), at most LEAN_MAX, smoothed by LEAN_SMOOTH (1/s).
const LEAN_PER_ACCEL := 0.012
const LEAN_MAX := deg_to_rad(6.0)
const LEAN_SMOOTH := 6.0
## Idle -> aiming idle (third person: while aiming or this long after a shot).
const AIM_HOLD := 1.5
const STANCE_SMOOTH := 5.0

# --- Turning on the spot (third person) ------------------------------------------

## Standing (or crouched) still while the camera turns: the legs keep their
## direction until the aim is TURN_START away, then the "turn 90" clip
## steps them round to it (the clip's own hips turn, scaled to the angle
## left). Past TURN_DOUBLE: two turns in a row, TURN_DOUBLE_RATE faster.
const TURN_START := deg_to_rad(60.0)
const TURN_DOUBLE := deg_to_rad(135.0)
const TURN_RATE := 1.35          # x the clip's speed
const TURN_DOUBLE_RATE := 1.9
const TURN_FADE := 0.15          # s, cross-fade into / out of the turn clips
## Combat soldiers turn by code (rate-limited); above this yaw rate (rad/s)
## while standing, the turn clip's steps play (in place), at the clip speed
## that matches the turn (clamped to TURN_SOLDIER_RATE).
const TURN_SOLDIER_MIN := 0.8
const TURN_SOLDIER_RATE := Vector2(0.6, 2.0)

# --- Jump (third person) ---------------------------------------------------------

## Take-off ("jump up" from JUMP_UP_START: the body is already off the
## ground, so the crouch before the spring is skipped), the in-air loop
## ("jump loop") after it, the landing ("jump down", JUMP_DOWN_TIME s) when
## the body touches down after at least LAND_AIR s in the air (moving: only
## LAND_MOVING_TIME of it, the legs blend straight back into the run).
const JUMP_UP_START := 0.18
const JUMP_UP_RATE := 1.2
const AIR_DELAY := 0.12          # s off the floor before falling shows (no jump pressed)
const LAND_AIR := 0.3
const JUMP_DOWN_START := 0.12
const JUMP_DOWN_TIME := 0.42
const LAND_MOVING_TIME := 0.12
## Third-person camera dip on landing: m per m/s of fall speed, at most
## DIP_MAX, a damped spring (DIP_SPRING 1/s², DIP_DAMP 1/s).
const DIP_PER_SPEED := 0.012
const DIP_MAX := 0.11
const DIP_SPRING := 160.0
const DIP_DAMP := 18.0

# --- Deaths ----------------------------------------------------------------------

## The clip by where the killing hit came from (in the victim's frame):
## within FRONT_CONE of straight ahead = front, of straight behind = back,
## else right / left (the mirrored "death from right"). Headshots: their own
## front / back clips; crouched (behind low cover) + headshot = the
## crouching headshot.
const FRONT_CONE := deg_to_rad(50.0)
const DEATH_SPEED := 1.0
## Ragdoll (High quality only, visual: the bones collide with the level only,
## nothing collides with them): the clip plays RAGDOLL_DELAY s, then the body
## goes limp with the clip's motion plus RAGDOLL_PUSH m/s along the hit. At
## most RAGDOLL_MAX at once (the others keep the clip); each stops after
## RAGDOLL_TIME s (frozen where it lies) and is gone with the body.
const RAGDOLL_DELAY := 0.25
const RAGDOLL_PUSH := 1.6
const RAGDOLL_MAX := 3
const RAGDOLL_TIME := 4.0
const RAGDOLL_LAYER_MASK := 1    # what the bones land on (the level)

# --- Foot IK (Medium and High) --------------------------------------------------

## A ray under each foot; the foot goes to the ground (its animated lift
## kept), the hips drop for the lower foot. Offsets beyond FOOT_MAX (m) are
## ignored (a ledge), smoothed by FOOT_SMOOTH (1/s). Feet tilt this share of
## the slope. Soldiers further than FOOT_RANGE m from the camera skip it.
const FOOT_MAX := 0.45
const FOOT_SMOOTH := 14.0
const FOOT_TILT := 0.6
const FOOT_RAY_UP := 0.5
const FOOT_RANGE := 22.0
const FOOT_MASK := 1

# --- Sprint FOV ---------------------------------------------------------------------

## Sprinting widens the view by this much (degrees, first and third person),
## in and out at SPRINT_FOV_RATE (1/s).
const SPRINT_FOV := 6.0
const SPRINT_FOV_RATE := 5.0
