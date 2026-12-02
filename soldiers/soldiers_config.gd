extends RefCounted
## Combat mode: every balance number in one place (like economy.gd).
## The mode itself is soldiers/soldiers_mode.gd (all 3 maps, scenes
## maps/combat_<map>.tscn), the cover-to-cover AI is soldiers/tactical_soldier.gd.

# --- Waves --------------------------------------------------------------------
const START_SOLDIERS := 3       # wave 1
const SOLDIERS_PER_WAVE := 1    # extra soldiers each wave
const MAX_ALIVE := 8            # at once (bodies count until they sink away)
const SPAWN_INTERVAL := 1.5     # seconds between spawns within a wave

# --- Cover --------------------------------------------------------------------
## Cover is found on every map (soldiers_mode.gd _build_cover) from the box
## colliders of the level (NavigationRegion3D/Level, sight-blocking layer 1)
## that stand on the ground: houses, containers, cars, racks, forklifts,
## crates, dumpsters, short walls. Each side gets a point near both ends
## (COVER_EDGE_IN from the corner, COVER_OUT off the face):
##  - tall (top >= TALL_COVER m): the soldier stands behind it and peeks out
##    PEEK_OUT m past the corner;
##  - low (LOW_COVER..TALL_COVER m: cars, crates, dumpsters): it crouches
##    behind it (CROUCH_*) and stands up on the spot to fire over the top.
## Thin things (poles: a side under MIN_COVER_SIDE m) and the long outer walls
## (a side over MAX_COVER_SIDE m) are skipped, and so are points the navmesh
## doesn't reach. COVER_SKIP: collider names never used (per map id).
const TALL_COVER := 1.75
const LOW_COVER := 1.0
const MIN_COVER_SIDE := 0.9
const MAX_COVER_SIDE := 20.0
const COVER_SKIP := {
	"yard": [],
	"town": [],
	"warehouse": ["DoorHeader"],
}
const COVER_OUT := 0.75         # m off the face
const COVER_EDGE_IN := 0.7      # m in from the corner
const COVER_SLIDE := [0.0, 0.6, 1.2]  # m further in tried when that spot is blocked
const PEEK_OUT := 1.1           # m past the corner
const COVER_SNAP := 0.35        # m: a point further than this from the navmesh is dropped
const COVER_MERGE := 0.9        # m: points closer than this are one point
const EYE_HEIGHT := 1.55        # soldier's eyes above the ground (cover checks)
const CROUCH_EYE_HEIGHT := 0.95 # ... crouched behind low cover
const CROUCH_DROP := 0.5        # m the hips go down (the hostage's procedural crouch_modifier.gd)
const CROUCH_LEAN := 18.0       # degrees the upper body leans forward (same)
const CROUCH_TIME := 0.25       # s to crouch / stand up (the "Idle Crouching" clip blends in)
const CROUCH_HEIGHT := 1.2      # m: the body's hit capsule while crouched

# --- Spawns -------------------------------------------------------------------
## Soldiers come in at the map's spawn points at least this far from the
## player, preferring points the player can't see (else the farthest ones).
const SPAWN_MIN_DISTANCE := 16.0

## Entrances (Combat waves, soldiers_mode.gd _pick_entrance): spawn points
## closer than ENTRANCE_MERGE m are one entrance. Each squad comes in at an
## entrance SPAWN_MIN_DISTANCE m or more from the player that the player
## can't see; entrances other squads of this wave (or the last wave) used
## weigh less, so they come from several sides and change every wave.
## BEHIND_CHANCE: a squad prefers a (hidden, far) entrance behind the
## player's view direction.
const ENTRANCE_MERGE := 7.0
const ENTRANCE_USED_WAVE := 0.15  # weight of an entrance a squad of this wave already used
const ENTRANCE_USED_LAST := 0.35  # ... one the last wave used
const BEHIND_CHANCE := 0.2
const BEHIND_DOT := -0.3          # view direction . direction to the entrance below this = behind

# --- Squads (tactical_soldier.gd "Squads") -------------------------------------
## Combat waves come in squads of SQUAD_SIZE (same entrance, side by side
## SQUAD_SPAWN_GAP m apart); mission guards and reinforcements are paired
## with the nearest soldier without a partner (within SQUAD_PAIR_RANGE m).
const SQUAD_SIZE := Vector2i(2, 3)
const SQUAD_SPAWN_GAP := 2.5
const SQUAD_MIN_GAP := 1.5        # m at least between mates at the spawn
const SQUAD_PAIR_RANGE := 18.0
## Spacing: a cover point within SQUAD_SPACING m of a squad mate's (or on the
## same object) is avoided; walking up behind a moving mate closer than
## SQUAD_FOLLOW_GAP m it slows to SQUAD_FOLLOW_SLOW x (no single file).
const SQUAD_SPACING := 4.0
const SQUAD_SAME_OBJECT := 6.0    # cost added for a cover on a mate's object
const SQUAD_FOLLOW_GAP := 2.5
const SQUAD_FOLLOW_SLOW := 0.55
## Chokepoints (doorways, gaps, alleys): a point on its path where walls
## stand on both sides within CHOKE_HALF_WIDTH m, CHOKE_LOOKAHEAD m ahead,
## with the player within CHOKE_PLAYER_RANGE m. It goes through only while a
## mate covers (hides / peeks / fires from cover) or none is alive; else it
## waits there (up to CHOKE_WAIT s) for one, and one goes through at a time
## (CHOKE_PUSH_TIME s each).
const CHOKE_HALF_WIDTH := 1.5
const CHOKE_LOOKAHEAD := 3.5
const CHOKE_CHECK := 0.4          # s between path scans
const CHOKE_PLAYER_RANGE := 30.0
const CHOKE_WAIT := 4.0
const CHOKE_PUSH_TIME := 2.5

# --- Danger zones (tactical_soldier.gd "Danger zones") --------------------------
## Where a soldier died (or was hit DANGER_HEAVY_HITS times within
## DANGER_HEAVY_WINDOW s), every soldier within RADIO_RANGE m marks a circle
## of DANGER_RADIUS m for DANGER_TIME s: covers inside it are never picked,
## crossing it costs DANGER_COST x the length inside, so paths go round it
## (a detour waypoint DANGER_MARGIN m outside, if the way is at most
## DANGER_DETOUR x longer), and unaware / searching soldiers don't walk into it.
const DANGER_RADIUS := 5.0
const DANGER_TIME := 45.0
const DANGER_COST := 6.0
const DANGER_MARGIN := 1.5
const DANGER_DETOUR := 2.2
const DANGER_MAX := 4             # zones a soldier remembers (oldest dropped)
const DANGER_HEAVY_HITS := 2
const DANGER_HEAVY_WINDOW := 1.5
const DANGER_REMARK := 3.0        # s before the same soldier reports heavy fire again

# --- Anti-camping (soldiers/anti_camp.gd) --------------------------------------
## The player staying within CAMP_RADIUS m of one spot for CAMP_TIME s while
## killing CAMP_KILLS soldiers or more from there = camping. Then: one
## soldier suppresses the spot (stays at its cover, peeks every
## SUPPRESS_HIDE s and fires bursts at it even without a clear view: walls
## stop the bullets, accuracy rules unchanged), the others flank: cover
## FLANK_ANGLE degrees or more off the line the kills came from (sides /
## behind), and one throws a grenade at the spot (warning on the HUD; at
## most one every GRENADE_COOLDOWN s, all soldiers together). Moving away
## resets it all.
const CAMP_RADIUS := 6.0
const CAMP_TIME := 20.0
const CAMP_KILLS := 2
const CAMP_TICK := 0.5            # s between role / grenade decisions
const SUPPRESS_HIDE := Vector2(0.6, 1.2)
const FLANK_ANGLE := 70.0
const FLANK_RANGE := 30.0         # m: cover range for flankers (wider than COVER_RANGE.y)
const GRENADE_COOLDOWN := 15.0
const GRENADE_FIRST := Vector2(2.0, 4.0)  # s after camping is noticed before the first one
const GRENADE_RANGE := Vector2(6.0, 24.0) # m from the thrower to the spot
const GRENADE_FUSE := 3.0
const GRENADE_FLIGHT := Vector2(0.9, 1.6) # s in the air (short throws are flatter)
const GRENADE_RADIUS := 5.0       # m: the player is hurt inside this (falls off, walls block it)
const GRENADE_DAMAGE := 45
const GRENADE_WARN_RANGE := 9.0   # m: a soldier's grenade this close shows the HUD warning

# --- Team knowledge (anti_camp.gd "Team") ---------------------------------------
## A soldier's death, or a player gunshot any soldier hears, tells EVERY
## soldier on the map roughly where the player is (INTEL_ERROR m off, at most
## every INTEL_INTERVAL s): unaware / searching ones go into combat.
const INTEL_ERROR := 2.0
const INTEL_INTERVAL := 1.0
const INTEL_MEMORY := 30.0       # s the team's estimate is used for the exposure map

# --- Exposure (soldiers/exposure_map.gd) ----------------------------------------
## The navmesh in EXPOSURE_CELL m cells; every EXPOSURE_REFRESH s each cell
## within EXPOSURE_RANGE m is checked for a line of sight from the team's
## estimate of the player's eyes (EXPOSURE_BUDGET rays a physics frame).
## Walking a metre in sight costs EXPOSED_COST m; a route with more than
## EXPOSED_LIMIT m in sight isn't walked: the soldier holds at the last
## hidden spot before it (peeking out to return fire) until the team pushes.
const EXPOSURE_CELL := 1.5
const EXPOSURE_REFRESH := 1.0
const EXPOSURE_RANGE := 45.0
const EXPOSURE_BUDGET := 120
const EXPOSED_COST := 4.0
const EXPOSED_LIMIT := 5.0
const ROUTE_WAYPOINTS := 8       # hidden cover points tried as waypoints of a covered route
## Holding, then pushing together: holders push when HOLD_MIN s have passed
## with 2+ soldiers holding, when a soldier off the holders' line shot at the
## player within FLANK_ENGAGED s, or after HOLD_MAX s; a push lasts PUSH_TIME
## s (exposure ignored), then PUSH_COOLDOWN s before they hold again.
const HOLD_MIN := 6.0
const HOLD_MAX := 16.0
const FLANK_ENGAGED := 2.5
const PUSH_TIME := 8.0
const PUSH_COOLDOWN := 6.0
const HOLD_BACK := 1.5           # m before the first exposed point of the route
## Grenades from a hold: lobbed higher (these flight times) when the direct arc is blocked.
const GRENADE_LOBS := [1.7, 2.1]

# --- Stationary player (tactical_soldier.gd _fire) ------------------------------
## A player standing still (speed under STILL_SPEED) and firing (a shot in
## the last STILL_FIRE s) gets easier to hit: after STILL_RAMP s (x
## STILL_AIM_RATE faster while aiming) each bullet's hit chance has closed
## STILL_GAIN of the gap to HIT_NEAR. Moving faster than STILL_RESET resets it.
const STILL_SPEED := 0.6
const STILL_RESET := 1.5
const STILL_FIRE := 3.0
const STILL_RAMP := 5.0
const STILL_AIM_RATE := 1.5
const STILL_GAIN := 0.5

# --- Soldier AI ---------------------------------------------------------------
const COVER_RANGE := Vector2(6.0, 24.0)  # m from the player a cover point may be
const COVER_BEST_DISTANCE := 12.0        # preferred distance to the player
const COVER_RAY_BUDGET := 16             # raycasts per cover search (2 per candidate)
const NO_VIEW_RESET := 4.0               # m the player moves before a cover that gave no view is tried again
const RUN_SPEED := 1.5                   # x walking speed between covers
const PEEK_SPEED := 0.7                  # x walking speed stepping out / back
const HIDE_TIME := Vector2(1.0, 2.2)     # seconds behind cover between peeks
const PEEKS_PER_COVER := Vector2i(2, 3)  # peeks before moving to another cover
const PEEK_WAIT := 1.2                   # s at the peek spot without a view = go back
const FLANK_CHECK := 0.35                # s between "can the player see me?" checks
const TOO_CLOSE := 4.5                   # m: the player this close to the cover = move
const SEARCH_RETRY := 1.0                # s before searching again when no cover was found

# --- Perception (tactical_soldier.gd "Perception") ----------------------------
## Awareness: UNAWARE (patrol / idle) -> SUSPICIOUS (investigates a noise or a
## glimpse, "?") -> COMBAT (the cover fight, "!"); losing the player in
## combat -> SEARCH (last known position + nearby cover, "?") -> UNAWARE.
## Sight: a cone in front, up to SIGHT_RANGE x the map / spot visibility, with
## a clear line. Seeing the player fills a notice meter (faster close up and
## when already suspicious); SUSPECT_LEVEL = suspicious, 1 = combat.
const SIGHT_RANGE := 38.0       # m in full light, no fog
const SIGHT_FOV := 110.0        # degrees, the whole cone
const TOUCH_RANGE := 2.0        # m: this close it notices the player whatever way it faces
const NOTICE_TIME := Vector2(0.35, 2.0)  # s of seeing the player to notice: at NOTICE_NEAR m / at the sight range
const NOTICE_NEAR := 6.0
const AWARE_NOTICE := 2.0       # x faster while suspicious or searching
const SUSPECT_LEVEL := 0.35     # notice meter level that makes it suspicious
const NOTICE_DECAY := 0.3       # meter lost per second out of sight
const PERCEPTION_TICK := 0.2    # s between sight checks (one ray each)
const COMBAT_SIGHT_RANGE := 55.0  # m: in combat it keeps track of a player in view (no cone)
## Darkness and fog: the sight range is multiplied by the map's visibility
## where the player stands, at least LAMP_VISIBILITY within LAMP_REACH x a
## lamp's range (lit spots in dark maps).
const VISIBILITY := {"yard": 1.0, "town": 0.7, "warehouse": 0.6}
const LAMP_VISIBILITY := 0.95
const LAMP_REACH := 0.7
## Hearing. Walking (WALK_SPEED) is silent; only sprinting is heard.
const GUNSHOT_HEAR := 35.0      # m: the player's shots, with a clear line between them
const GUNSHOT_HEAR_BLOCKED := 0.55  # x that range through walls
const SPRINT_HEAR := 8.0        # m: the player sprinting
const SPRINT_SPEED := 5.5       # m/s: the player moving faster than this is sprinting
const EXPLOSION_HEAR := 45.0    # m: grenades, barrels, C4
## Suspicious, search, patrol.
const INVESTIGATE_SPEED := 0.7  # x walking speed to a noise
const INVESTIGATE_TURN := 0.6   # s it first turns towards the noise
const LOOK_AROUND_TIME := 4.0   # s it looks round where the noise was
const LOSE_CONTACT := 6.0       # s in combat without seeing / hearing the player = search
const SEARCH_TIME := 15.0       # s of searching before going back to patrol
const SEARCH_RADIUS := 10.0     # m round the last known position: cover it checks
const SEARCH_COVERS := 2        # cover points it checks
const SEARCH_SPEED := 0.8       # x walking speed
const SEARCH_LOOK := 1.5        # s looking round at each search point
const PATROL_SPEED := 0.45      # x walking speed (mission guards)
const PATROL_RADIUS := Vector2(4.0, 9.0)  # m from the post its other patrol points are
const PATROL_POINTS := 2        # points besides the post
const PATROL_WAIT := Vector2(2.0, 4.0)    # s at each point
## Combat waves: unaware soldiers sweep the area round a rough guess of where
## the player is (HUNT_GUESS m off), a new guess on arrival.
const HUNT_GUESS := 10.0
const HUNT_SPEED := 0.75
## Radio: a soldier that spots the player tells the others within RADIO_RANGE
## m, RADIO_DELAY s later (at most every RADIO_INTERVAL s).
const RADIO_RANGE := 25.0
const RADIO_DELAY := Vector2(1.0, 2.0)
const RADIO_INTERVAL := 4.0
## "?" / "!" above the head.
const ICON_ALERT_TIME := 2.0    # s the "!" shows after it goes into combat
const ICON_HEIGHT := 0.45       # m above the head

# --- Movement and animation (tactical_soldier.gd "Animation") ------------------
## Locomotion is a blend by velocity in the soldier's frame (idle / walk /
## strafe left / right / walk back / run), played at the speed that matches
## the ground speed (no foot sliding).
const TURN_RATE := 300.0        # degrees/s at most when turning
const TURN_GAIN := 7.0          # turn speed per radian left (eases in)
const STRAFE_RANGE := 18.0      # m: moving in combat this close to a player in view, it faces them
const STRAFE_ANGLE := 60.0      # degrees between the way it moves and the player before it strafes
const STRAFE_SPEED := 0.9       # x walking speed while strafing / backing
const RUN_FORWARD := 1.75       # x the walk clip's speed: faster (forwards) = the run clip
const ANIM_SCALE := Vector2(0.5, 1.8)  # playback speed limits
const BLEND_SMOOTH := 9.0       # blend position follow rate (1/s)
const STANCE_SMOOTH := 4.0      # relaxed <-> aiming idle blend rate (1/s)
const TURN_STEP := 0.35         # standing and turning: sideways step per rad/s
const HIT_REACT_TIME := 0.6     # s of the "Hit Reaction" clip before it blends out
const HIT_REACT_SPEED := 1.4

# --- Shooting -----------------------------------------------------------------
const AIM_TIME := 0.35                   # s of raising the rifle before a burst
const BURST := Vector2i(3, 5)            # shots per burst
const BURST_INTERVAL := 0.12             # s between shots
const SHOT_DAMAGE := 4
const SHOT_RANGE := 45.0
## Hit chance per bullet: HIT_NEAR at NEAR_DISTANCE or closer, falling to
## HIT_FAR at FAR_DISTANCE; a moving player is harder to hit (x MOVING_FACTOR
## at MOVING_SPEED m/s or faster, scaled down from there).
const HIT_NEAR := 0.6
const HIT_FAR := 0.1
const NEAR_DISTANCE := 5.0
const FAR_DISTANCE := 28.0
const MOVING_FACTOR := 0.45
const MOVING_SPEED := 4.0
const MISS_OFFSET := Vector2(0.6, 1.5)   # m beside the player a miss goes
const TRACER_SPEED := 160.0              # m/s
const TRACER_LENGTH := 2.2               # m
const TRACER_WIDTH := 0.025              # m
const TRACER_HIT_SHORT := 1.2            # m: a hit's tracer stops this far before the player (not across the camera)
const FLASH_TIME := 0.05                 # s the muzzle flash shows
const FLASH_SIZE := 0.45                 # m

# --- Player in this mode ------------------------------------------------------
const REGEN_DELAY := 4.0        # s without damage before health comes back
const REGEN_RATE := 15.0        # health per second
const INDICATOR_TIME := 1.3     # s a damage direction arrow stays on screen
const INDICATOR_RADIUS := 150.0 # px from the screen centre

# --- Dropped weapons (soldiers/weapon_drop.gd) ---------------------------------
## What a soldier carries (and drops when killed): view_model -> weight. Guns
## the player hasn't unlocked yet are not carried.
const DROP_GUNS := {"ak": 6.0, "smg": 2.0, "rifle": 2.0}
## Rounds on a dead soldier's gun, as a share of its magazine (min, max).
const DROP_AMMO := Vector2(0.25, 0.5)
const DROP_LIFETIME := 30.0    # s on the ground, then gone
const DROP_BLINK := 5.0        # blinks for the last seconds
const DROP_RADIUS := 1.1       # m: walking this close picks it up
const DROP_DELAY := 0.6        # s after landing before it can be taken
const DROP_RING := Color(1.0, 0.82, 0.35, 0.55)
## Pickups built at load (soldiers/drop_pool.gd), split by the DROP_GUNS
## weights (at least 2 of each); more only if that many lie around at once.
const DROP_POOL := 10
