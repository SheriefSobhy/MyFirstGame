extends RefCounted
## Weapon attachments (PUBG style): every number in one place.
## Owned for good (bought in the Armory's Attachments tab, or a rare Combat
## drop / crate), equipped per weapon and slot; every match in every mode
## starts with the equipped ones. State: progress.gd (attachments_owned,
## attachments_equipped). Effects: player.gd (att_mult, optic). Models:
## attachment_visuals.gd (tools/blender/build_attachments.py).

const SLOTS := ["sight", "muzzle", "grip", "mag", "stock"]
const SLOT_NAMES := {"sight": "Sight", "muzzle": "Muzzle", "grip": "Grip", "mag": "Magazine", "stock": "Stock"}

## Field of view the zoom of an optic is measured from (player.gd BASE_FOV).
const BASE_FOV := 75.0

## id -> attachment. price: coins (Armory); level: the player level it can be
## bought from (drops ignore it); weight: how often a drop / crate holds it.
## Effects are multipliers (1 = no change), applied in player.gd:
##  kick        the view's climb per shot and the gun's kick back (vertical recoil)
##  drift       the random sideways climb per shot (horizontal recoil)
##  ads_time    time to aim in / out
##  sway        sway, bob and breathing while aiming
##  mag         magazine size (rounded up)
##  reload      reload time
##  hear        the range soldiers hear your shots from
##  volume_db   added to the shot's volume (and its echo)
##  flash       false = no muzzle flash
## Sights (PUBG Mobile look, every one a 3D model in front of the eye, sized
## on the screen by SIGHT_VIEW): view "reflex" (1x: look through the glass at
## the reticle on it) or "scope" (the view zooms; outside the lens it is
## blurred / darkened, inside it the reticle is drawn on the screen centre:
## effects/lens_view.gdshader); zoom: magnification; reticle: its style.
const LIST := {
	"red_dot": {"name": "Red Dot Sight", "short": "Red Dot", "slot": "sight", "price": 200, "level": 1, "weight": 5.0,
			"view": "reflex", "zoom": 0.0, "reticle": "dot", "ads_time": 1.0},
	"holo": {"name": "Holographic Sight", "short": "Holo", "slot": "sight", "price": 350, "level": 3, "weight": 4.0,
			"view": "reflex", "zoom": 0.0, "reticle": "holo", "ads_time": 1.0},
	"x2": {"name": "2x Scope", "short": "2x", "slot": "sight", "price": 500, "level": 5, "weight": 3.0,
			"view": "scope", "zoom": 2.0, "reticle": "x2", "ads_time": 1.1},
	"x4": {"name": "4x Scope", "short": "4x", "slot": "sight", "price": 800, "level": 8, "weight": 2.0,
			"view": "scope", "zoom": 4.0, "reticle": "x4", "ads_time": 1.25},
	"x8": {"name": "8x Scope", "short": "8x", "slot": "sight", "price": 1300, "level": 12, "weight": 1.0,
			"view": "scope", "zoom": 8.0, "reticle": "x8", "ads_time": 1.4},
	"suppressor": {"name": "Suppressor", "short": "Suppressor", "slot": "muzzle", "price": 700, "level": 6, "weight": 2.0,
			"hear": 0.3, "volume_db": -11.0, "flash": false},
	"compensator": {"name": "Compensator", "short": "Comp", "slot": "muzzle", "price": 300, "level": 2, "weight": 4.0,
			"kick": 0.75, "drift": 0.8},
	"vgrip": {"name": "Vertical Grip", "short": "V. Grip", "slot": "grip", "price": 300, "level": 2, "weight": 4.0,
			"kick": 0.8},
	"agrip": {"name": "Angled Grip", "short": "A. Grip", "slot": "grip", "price": 350, "level": 4, "weight": 3.0,
			"ads_time": 0.7, "drift": 0.7},
	"ext_mag": {"name": "Extended Mag", "short": "Ext. Mag", "slot": "mag", "price": 400, "level": 3, "weight": 4.0,
			"mag": 1.4},
	"quick_mag": {"name": "Quickdraw Mag", "short": "Quickdraw", "slot": "mag", "price": 400, "level": 4, "weight": 4.0,
			"reload": 0.75},
	"stock": {"name": "Tactical Stock", "short": "Stock", "slot": "stock", "price": 450, "level": 6, "weight": 3.0,
			"sway": 0.55, "kick": 0.9, "drift": 0.85},
}

## What fits which gun (weapon_stats.gd view_model).
const RIFLE_SET := ["red_dot", "holo", "x2", "x4", "suppressor", "compensator", "vgrip", "agrip",
		"ext_mag", "quick_mag", "stock"]
const ALLOWED := {
	"rifle": RIFLE_SET,
	"ak": RIFLE_SET,
	"smg": RIFLE_SET,
	"lmg": RIFLE_SET,
	"sniper": ["x4", "x8", "suppressor", "ext_mag"],
	"pistol": ["red_dot", "suppressor", "ext_mag"],
	"revolver": ["red_dot", "suppressor", "ext_mag"],
	"shotgun": ["red_dot"],
}

## Where the pieces go on each gun (gun space, m: +X barrel, +Y up; the
## models are the first-person ones, grip at the origin):
##  sight       the bottom of the sight's mount (on the rail); sight_on: the
##              part it rides on ("slide" moves with the pistol's slide,
##              "cover" opens with the LMG's feed cover); riser: a block under
##              it so its sight line clears the gun's own iron sights
##  muzzle      x of the muzzle devices (default: the measured muzzle tip);
##              suppressor_x overrides it for the suppressor only
##  grip        the top of the foregrip (under the handguard)
##  stock       the butt (x, centre y), its height, and the cheek riser spot
##  muzzle_scale  size of the muzzle devices (handguns: smaller)
##  mag_plate   the gun's magazine part is only its floor plate (Extended Mag:
##              the plate drops EXT_PLATE_DROP m and a sleeve fills the gap)
const MOUNTS := {
	"rifle": {"sight": Vector3(0.08, 0.152, 0.0), "suppressor_x": 0.462, "grip": Vector3(0.31, 0.089, 0.0), "mag_plate": true,
			"stock": Vector3(-0.244, 0.074, 0.0), "stock_height": 0.138, "cheek": Vector3(-0.185, 0.141, 0.0)},
	"ak": {"sight": Vector3(0.05, 0.143, 0.0), "grip": Vector3(0.32, 0.071, 0.0),
			"stock": Vector3(-0.276, 0.048, 0.0), "stock_height": 0.117, "cheek": Vector3(-0.21, 0.098, 0.0)},
	"smg": {"sight": Vector3(0.15, 0.138, 0.0), "riser": 0.012, "grip": Vector3(0.31, 0.073, 0.0),
			"stock": Vector3(-0.244, 0.058, 0.0), "stock_height": 0.117, "cheek": Vector3(-0.185, 0.117, 0.0)},
	"lmg": {"sight": Vector3(0.12, 0.145, 0.0), "sight_on": "cover", "riser": 0.012, "grip": Vector3(0.31, 0.031, 0.0),
			"stock": Vector3(-0.327, 0.062, 0.0), "stock_height": 0.125, "cheek": Vector3(-0.26, 0.119, 0.0)},
	"sniper": {"sight": Vector3(0.17, 0.116, 0.0)},
	"pistol": {"sight": Vector3(0.02, 0.0885, 0.0), "sight_on": "slide", "muzzle_scale": 0.8},
	"revolver": {"sight": Vector3(0.13, 0.1, 0.0), "muzzle_scale": 0.8},
	"shotgun": {"sight": Vector3(0.2, 0.082, 0.0), "riser": 0.008},
}
## Height of each sight's line (the centre of its glass / tube) above the
## bottom of its mount (tools/blender/build_attachments.py).
const SIGHT_LINE := {"red_dot": 0.026, "holo": 0.03, "x2": 0.034, "x4": 0.036, "x8": 0.044}
## How big each sight looks while aiming (landscape phone, as in PUBG
## Mobile): `screen` = share of the screen's width taken by the reflex
## sight's rear frame / the scope's lens, `half` = that frame's half-width /
## the lens radius (m) and `at` = how far it is along the barrel from the
## sight's mount (m, - = towards the eye; build_attachments.py). player.gd
## moves the gun so it is that size at the current screen shape: Red Dot
## frame 13%, Holo frame 22% (its window ~16%), 2x lens 25%, 4x 32% (the
## body ~55%), 8x 38%.
const SIGHT_VIEW := {
	"red_dot": {"screen": 0.13, "half": 0.0155, "at": -0.006},
	"holo": {"screen": 0.2202, "half": 0.0173, "at": -0.012},
	"x2": {"screen": 0.25, "half": 0.0155, "at": -0.05},
	"x4": {"screen": 0.32, "half": 0.0195, "at": -0.066},
	"x8": {"screen": 0.38, "half": 0.021, "at": -0.154},
}
## The field of view the gun and sight are drawn with while aiming through a
## scope (the world zooms, the model keeps this size: player.gd scales the
## view model like a second projection).
const SIGHT_MODEL_FOV := 75.0
## Scope view: outside the lens. High: the world blurred (px at 1080p, and how
## much darker at the screen edge); Low / Medium: a soft dark vignette.
const LENS_BLUR_PX := 7.0
const LENS_BLUR_DARK := 0.3
const LENS_VIGNETTE := Vector2(0.35, 0.78)   # darkness at the lens rim, at 2.2 x its radius
## Inside the lens: how dark its edge gets, from this share of its radius out.
const LENS_EDGE := Vector2(0.94, 0.5)
## Reticle colours (illuminated ink).
const RETICLE_RED := Color(1.0, 0.13, 0.06)
const RETICLE_GREEN := Color(0.25, 1.0, 0.3)
const EXT_PLATE_DROP := 0.026
## Muzzle devices' length (the muzzle flash moves to their end).
const MUZZLE_LENGTH := {"suppressor": 0.156, "compensator": 0.054}

# --- Bonus unlocks (Combat waves and missions) --------------------------------------

## Chance a killed soldier also drops an attachment the player doesn't own.
const SOLDIER_DROP_CHANCE := 0.035
## Combat waves: chance an attachment crate appears when a wave starts
## (from CRATE_FROM_WAVE on), at a cover spot at least CRATE_MIN_DISTANCE m away.
const CRATE_WAVE_CHANCE := 0.3
const CRATE_FROM_WAVE := 2
## Missions: chance a crate is somewhere on the map.
const CRATE_MISSION_CHANCE := 0.5
const CRATE_MIN_DISTANCE := 12.0
const DROP_LIFETIME := 40.0      # s a loose drop stays on the ground (crates stay)
const PICKUP_RADIUS := 1.2       # m: walking this close takes it
const DROP_RING := Color(0.35, 0.8, 1.0, 0.6)


## The sight's field of view while aiming: `zoom` x magnification from BASE_FOV.
static func zoom_fov(zoom: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(BASE_FOV) * 0.5) / zoom))


static func fits(view_model: String, id: String) -> bool:
	return id in ALLOWED.get(view_model, [])


## Attachment ids for `slot` that fit gun `view_model`, in LIST order.
static func for_slot(view_model: String, slot: String) -> Array:
	var out := []
	for id: String in LIST:
		if LIST[id].slot == slot and fits(view_model, id):
			out.append(id)
	return out


## The slots gun `view_model` has at least one attachment for.
static func slots_of(view_model: String) -> Array:
	return SLOTS.filter(func(s: String) -> bool: return not for_slot(view_model, s).is_empty())


static func display_name(id: String) -> String:
	return LIST[id].name if LIST.has(id) else ""
