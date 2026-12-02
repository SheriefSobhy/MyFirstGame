extends RefCounted
## Minimap numbers (ui/minimap.gd, ui/full_map.gd, the HUD layout in
## safe_area.gd). The pictures and their world rectangles come from
## tools/make_minimaps.gd (ui/minimap/<map>.webp, ui/minimap/map_bounds.gd).

## Settings > Minimap size: side in viewport units (720 high canvas).
const SIZES := {"S": 140.0, "M": 170.0, "L": 200.0}
const SIZE_NAMES := ["S", "M", "L"]
const DEFAULT_SIZE := "M"
const DEFAULT_OPACITY := 0.8
const MIN_OPACITY := 0.3
## Placement: under the pause button (top 16, 80 high), right edge 16 in.
const TOP := 104.0
const RIGHT := 16.0

## World metres across the minimap (north up: -Z is up, +X right).
const VIEW_METERS := 36.0         # the maps are ~45-53 m across
## Markers are refreshed this often (seconds); the map and arrow every frame.
const TICK := 0.1
## Fixed marker slots (gunshots + footsteps), reused round-robin.
const MAX_MARKERS := 32

## Enemy gunshots heard within this range: a red mark on the edge, fading.
const SHOT_RANGE := 80.0
## A suppressed shot (an enemy gun with a muzzle suppressor) is heard closer.
const SUPPRESSED_RANGE := 30.0
const SHOT_FADE := 3.0
## Moving, standing enemies within this range: footstep marks in their direction.
const STEP_RANGE := 15.0
const STEP_FADE := 1.5
const STEP_INTERVAL := 0.45       # s between two marks of one enemy
const STEP_MIN_SPEED := 0.8       # m/s on the ground
const STEP_CROUCH := 0.5          # tactical_soldier _crouch_amount above this = crouched, silent
## Footstep marks sit this far out (share of the distance to the edge).
const STEP_RING := 0.55
## Thrown enemy grenades within this range get a warning icon.
const GRENADE_RANGE := 25.0

## Player arrow and the faint view cone.
const ARROW := 9.0
const CONE_ANGLE := 70.0          # degrees, full width
const CONE_LENGTH := 0.42         # share of the minimap side

const COLOR_BACK := Color(0.05, 0.06, 0.07, 0.85)
const COLOR_EDGE := Color(1, 1, 1, 0.35)
const COLOR_PLAYER := Color(1.0, 0.85, 0.3)
const COLOR_CONE := Color(1.0, 0.95, 0.75, 0.16)
const COLOR_SHOT := Color(1.0, 0.15, 0.1)
const COLOR_STEP := Color(1.0, 0.95, 0.85)
const COLOR_GRENADE := Color(1.0, 0.82, 0.1)
const COLOR_OBJECTIVE := Color(1.0, 0.8, 0.2)

## Full map: the picture fills this share of the safe area's height.
const FULL_SHARE := 0.92
const FULL_DIM := Color(0, 0, 0, 0.6)


static func size_px(name: String) -> float:
	return SIZES.get(name, SIZES[DEFAULT_SIZE])
