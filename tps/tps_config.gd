extends RefCounted
## Third-person camera mode (Settings > Camera: TPP): every number in one
## place. The character is tps/tps_character.gd, its procedural upper body
## (aim, gun, hand IK) tps/tps_rig.gd, the camera tps/tps_camera.gd.

# --- Character ---------------------------------------------------------------

## The Mixamo soldier's mesh (same LODs as the enemy soldier:
## assets/models/enemies/soldier_<lod>.glb) with the player's own animation
## library (player_anims.res, tools/mixamo_anims.gd PLAYER_SET).
const MESH := "soldier"
const ANIMS := "res://assets/models/enemies/player_anims.res"
const MODEL_SCALE := 0.96
## The player's look: a cool blue-grey tint (enemy soldiers are untinted
## tan), a dark helmet, a backpack and a bright armband (see tps_character.gd).
const TINT := Color(0.62, 0.74, 0.95)
const HELMET_COLOR := Color(0.16, 0.2, 0.24)
const BAND_COLOR := Color(0.1, 0.75, 1.0)
## Backpack: CGTrader "Militaly Bag Low-poly FREE" (CREDITS.md), built by
## tools/blender/build_backpack.bat into assets/models/gear/backpack_<lod>.glb
## (back panel at z = 0, the bag behind it, real size). It rides on the chest
## bone (Spine2), so it moves with the body; where its back panel sits from
## that bone at rest, skeleton space (x = left, y = up, z = forward, metres),
## and its tilt (degrees, + = top away from the back).
const PACK_SCENE := "res://assets/models/gear/backpack_%s.glb"
const PACK_OFFSET := Vector3(0.0, -0.13, -0.07)
const PACK_TILT := 5.0
const PACK_SIZE := 0.92       # x the model's real size

# --- Locomotion (lower body) ------------------------------------------------------

## One clip at a time per gait: blending different directional clips (their
## steps are out of phase) crossed and wobbled the legs on diagonals. The
## legs (hips) turn to the way they move instead: forward gait = walk / run
## with the legs along the movement, back gait = walk back / the run played
## backwards with the legs along the opposite way. Each move picks the gait
## that keeps the legs closest to the chest (the rifle stance turns the chest
## right of the aim); GAIT_HYSTERESIS keeps it from flipping at the border.
const GAIT_HYSTERESIS := deg_to_rad(25.0)
## Walk -> run cross-fade by ground speed (m/s), and each clip's playback
## rate limits (rate = ground speed / the clip's own ground speed, so the
## planted foot stays put inside the limits).
const WALK_RUN := Vector2(1.9, 3.1)
const WALK_RATE := Vector2(0.55, 1.7)
const RUN_RATE := Vector2(0.55, 2.2)
const BACK_RATE := Vector2(0.55, 2.8)
## Fast backwards: the forward run played in reverse (true: looks like a
## moonwalk from the side) or the walk-back clip sped up (false).
const BACK_RUN := false
const LEG_SLEW := 9.0          # rad/s, how fast the legs turn to a new direction
const GAIT_FADE := 0.26        # s, cross-fade between idle / forward / back
## Standing still, turning the camera: the legs keep their direction until
## the aim is this far from them, then step round at LEG_TURN_RATE.
const LEG_TURN_START := deg_to_rad(60.0)
const LEG_TURN_RATE := 6.0     # rad/s
const LEG_TURN_STEP := 0.55    # side-step blend while the legs turn
## Jump clip ("Rifle Jump", in place): takeoff, the highest point, held while
## in the air.
const JUMP_TAKEOFF := 0.85
const JUMP_TOP := 1.25
const JUMP_RATE := 0.6         # clip seconds per second in the air
const AIR_DELAY := 0.12        # s off the floor before the jump pose shows
## Landing: after at least LAND_AIR s in the air, standing still, the legs
## give for LAND_TIME s (a short blend into the crouch and back out).
const LAND_AIR := 0.35
const LAND_TIME := 0.14

# --- Upper body ---------------------------------------------------------------

## The upper body keeps the upper clip's own posture (aim idle, pistol,
## reload, grenade) relative to the aim, whatever the legs' clip does with
## the hips: layering the clip's spine onto the run's leaning hips stacked
## both leans (the hunch) and its turned stance (the twist). The chest may
## turn at most CHEST_TWIST from the hips; past that it turns with them (the
## arms keep the gun on the aim).
const CHEST_TWIST := deg_to_rad(60.0)
## Running (walk -> run blend) leans the upper body forward this much.
const RUN_LEAN := deg_to_rad(9.0)
## Share of the camera's pitch taken by Spine, Spine1, Spine2 (the rest is the
## gun pointing at the aim point by itself); limit of the spine's bend.
const SPINE_PITCH := [0.15, 0.2, 0.25]
const SPINE_PITCH_MAX := deg_to_rad(45.0)
## Where the gun's grip sits, from the chest bone (Spine2), in the
## character's frame (x = right, y = up, z = forward, metres), per weapon
## "hold" (weapon_stats.gd). The barrel points at the aim point from there.
const GRIP := {
	"rifle": Vector3(0.17, 0.02, 0.24),
	"shotgun": Vector3(0.17, 0.0, 0.22),
	"handgun": Vector3(0.1, 0.1, 0.42),
	"pistol": Vector3(0.1, 0.1, 0.42),
}
## Aiming (AIM held): the gun comes up a little closer to the eye.
const GRIP_AIM := Vector3(-0.03, 0.05, 0.0)
## Sprinting: the whole body plays the run clip (legs and chest along the
## run, the rifle low across the chest in both hands: the gun goes from the
## right palm, the barrel along SPRINT_DIR in the chest's frame (x = right,
## y = up, z = forward): low across the body),
## nothing aimed.
const SPRINT_DIR := Vector3(-0.5, -0.42, 0.76)
## Switching weapons: the gun goes down this far (degrees) and comes back up.
const LOWER_TURN := 55.0
## Recoil: per unit of the weapon's recoil, the gun kicks back (m; it never
## tips off the aim point) and the chest rocks back (rad).
const RECOIL_BACK := 0.06
const RECOIL_CHEST := 0.05
const IK_BLEND := 9.0          # 1/s, hands onto / off the gun
## Reload clip ("Reloading"): the part that matters ends here (s); it is
## played to fit the weapon's reload time.
const RELOAD_CLIP := 2.6
## Grenade clip ("Toss Grenade"): held cocked at GRENADE_HOLD while the arc
## is shown, thrown from GRENADE_THROW at GRENADE_RATE, faded out at GRENADE_END.
const GRENADE_HOLD := 1.55
const GRENADE_THROW := 1.6
const GRENADE_RATE := 1.6
const GRENADE_END := 2.6

# --- Camera -------------------------------------------------------------------

## Behind and above the head pivot (Head node, 1.6 m), in the view's frame:
## x = towards the shoulder, y = up, z = back. PUBG Mobile style: close behind,
## the character about half the screen height, left of the crosshair.
## These are the defaults: the debug Camera Tuning panel overrides them
## (Settings.tps_cam), so use Settings.tps_camera_value() in game code.
const CAM_OFFSET := Vector3(0.45, 0.35, 1.6)
## Third-person field of view (first person stays at player.gd BASE_FOV).
const CAM_FOV := 70.0
## AIM held (not the sniper: its scope view is first-person).
const CAM_AIM_OFFSET := Vector3(0.62, 0.06, 1.05)
## Field of view while aiming: this share of the way from CAM_FOV to the weapon's ads_fov.
const AIM_FOV_SHARE := 0.5
const CAM_FOLLOW := 18.0       # 1/s, the pivot's position lag
const CAM_SWAP := 8.0          # 1/s, shoulder swap slide
const CAM_RADIUS := 0.2        # m, the camera's collision sphere
const CAM_RETURN := 5.0        # 1/s, back out after a wall (pulling in is instant)
## Pitch limits in third person and in every sight / scope view (degrees,
## PUBG-like): the shoulder camera never swings under or over the character.
const PITCH_UP := 70.0
const PITCH_DOWN := 75.0
const CAM_MIN_DISTANCE := 0.35 # closer than this the character is hidden
const CAM_MASK := 1            # what the camera can't go through (enemies excluded)
## Camera Tuning sliders: key -> [label, min, max, default, unit].
const TUNING := {
	"distance": ["Distance", 1.2, 4.0, CAM_OFFSET.z, "m"],
	"height": ["Height", -0.3, 1.0, CAM_OFFSET.y, "m"],
	"side": ["Side offset", 0.0, 1.2, CAM_OFFSET.x, "m"],
	"fov": ["FOV", 60.0, 100.0, CAM_FOV, "deg"],
	"aim_distance": ["AIM distance", 0.5, 2.5, CAM_AIM_OFFSET.z, "m"],
}

# --- Shooting -----------------------------------------------------------------

## Bullets go along the camera's crosshair ray from the point nearest the
## head (nothing between the camera and the player counts), then a ray from
## the muzzle checks the gun has a clear line to that point.
const MUZZLE_CLEARANCE := 0.08  # m short of the aim point that still counts as clear
const AIM_RANGE := 120.0        # m, crosshair ray for the aim point
## Tracers: only every Nth shot (weapon_stats.gd "tracer_every" overrides), a
## short thin streak flying from the muzzle to the hit, fading as it goes.
const TRACER_EVERY := 3
const TRACER_LENGTH := 1.8      # m
const TRACER_SPEED := 160.0     # m/s
const TRACER_MAX_TIME := 0.12   # s, gone by then however far the hit is
const TRACER_WIDTH := 0.01
const TRACER_COLOR := Color(1.4, 1.15, 0.7, 0.55)
## Hip and aimed spread are this share of first person's (so aiming stays the
## tighter one); weapon_stats.gd "tpp_spread" overrides. Scoped: unchanged.
const SPREAD := 0.6
## Muzzle flash light (first person: player.tscn, player.gd FLASH_TIME).
const FLASH_ENERGY := 0.8
const FLASH_RANGE := 1.8
const FLASH_TIME := 0.03

# --- Sight view (aiming down the sights in third person) --------------------------

## PUBG way: the camera moves to the character's eyes (player.gd ADS_TIME)
## and the body's own gun is placed in front of them exactly as the
## first-person gun would be (player.gd sight_transform: line-up, sway,
## breathing, recoil, real size), so iron sights / red dot / scope line up at
## the screen centre. The arms stay (two-bone IK onto the gun); the head,
## helmet and backpack hide. Eyes: this far up / forward of the Head bone
## (skeleton space at rest, metres).
const EYE_OFFSET := Vector3(0.0, 0.095, 0.1)
## The head and gear hide (and the sight arms show) past this sight blend.
const SIGHT_HIDE := 0.3
## In the sight view the body's arms are swapped for the first-person arms
## (assets/models/arms/arms_<lod>.glb, build_arms.py), skinned onto the same
## skeleton: sharp sleeves and hands up close.
const SIGHT_ARMS := "res://assets/models/arms/arms_%s.glb"
## Eye to grip (m) in the sight view where it differs from the first-person
## ads_distance, per hold: handguns at arm's length (isosceles stance; at the
## first-person 0.4 m the elbows came up beside the camera). The gun moves
## along the view line, so the sights stay on the centre.
const SIGHT_GRIP := {"handgun": 0.36, "pistol": 0.36}
