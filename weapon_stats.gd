extends RefCounted
## Every weapon's stats in one place. Tweak the numbers here; nothing else
## needs to change. The order of LIST is the weapon slot order (keys 1-8).
##
## Fields:
##  name            shown on the HUD and in pickup messages
##  model           the gun model for pickups, the rack and the Armory (Medium detail;
##                  barrel along +X, grip at the origin, real size in metres)
##  view_model      first-person model: assets/models/guns/<view_model>_<low|med|high>.glb,
##                  picked by graphics quality (tools/blender/build_guns.py)
##  hold            hand poses (weapon_view.gd HOLDS): "pistol" / "handgun" (both hands on the
##                  grip), "rifle" (left hand under the handguard), "shotgun" (pump)
##  left_hand       where the left palm holds the gun, gun space (m: +X barrel, +Y up, +Z right)
##  hip             where the grip sits at the hip, view space (m, before
##                  player.gd VIEW_SCALE; +X right, -Z forward)
##  ads_distance    eye to grip (m) while aiming down the sights
##  sight_height    sight line above the grip (m); 0 = measured from the model at sight_at
##  port            ejection port, gun space (spent casings come out here)
##  casing          spent casing: "pistol", "rifle", "shell" or "" (none)
##  pickup_length   size of the floating pickup in the arena, in metres
##  (which weapons you start with, and the others' shop prices, are in economy.gd)
##  move_scale      walking / running speed while holding it (1 = normal)
##  automatic       true = hold to keep firing, false = one shot per press
##  damage          per bullet (enemies have 3 HP)
##  pellets         bullets per shot (shotgun > 1)
##  spread          random spread cone in degrees (always applied)
##  spread_per_shot extra spread added by each shot while firing (recoil bloom)
##  max_spread      cap for that extra spread
##  spread_recovery how fast the extra spread shrinks again, degrees per second
##  range           how far bullets reach, metres
##  mag_size        rounds per magazine
##  reserve         spare rounds you get with the weapon (-1 = unlimited)
##  max_reserve     most spare rounds you can carry (-1 = unlimited)
##  ammo_box        spare rounds one ammo box gives this weapon
##  fire_delay      seconds between shots (includes the pump / bolt time)
##  cycle_sound     pump or bolt sound played after each shot (null = none)
##  cycle_delay     seconds after the shot before the pump / bolt sound
##  reload_time     seconds
##  reload_sounds   [[seconds after reload starts, sound], ...]
##  shot_sound, shot_volume_db
##  shot_pitch      base pitch of the shot sound (1 = as recorded)
##  recoil          how hard the gun model kicks back
##  view_kick       how many degrees the view climbs per shot
##  shake           camera shake per shot (0..1)
##  flash_size      muzzle flash scale
##  zoom_fov        scope field of view while aiming (0 = no scope)
##  scoped_spread   spread while scoped (replaces `spread`)
##  sight           what aiming looks through: "iron" (the top of the gun),
##                  "red_dot" (a reflex sight added on top) or "scope" (the
##                  sniper: full-screen scope overlay, uses zoom_fov)
##  ads_fov         field of view while aiming down the sights (not "scope")
##  ads_spread      spread multiplier while aiming down the sights (0.5 = half)
##  sight_at        where along the gun the front sight sits, 0 = back .. 1 = muzzle
##  ads_offset      extra nudge (m) for the gun while aiming, if a hand is in the way
##  tpp_spread      optional: third person's share of the spread (tps_config.gd SPREAD)
##  tracer_every    optional: third person draws a tracer every Nth shot (TRACER_EVERY)
##
## Optional first-person fields (only the Pistol sets them; see player.gd):
##  arms            fp_arms.gd model: "arms" (default) or "gloves" (hands + short sleeves)
##  arms_scale      size of that model; arms_shoulders: where its shoulders sit (fp_arms.gd)
##  view_scale      player.gd ViewModel scale (default VIEW_SCALE): smaller = less wall clipping
##  view_fov        FOV the gun and arms are drawn with; ads_view_fov while aiming
##  ads_drop        sights this far (m) below the screen centre (default ADS_SIGHT_DROP)
##  breath          idle breathing sway / walk roll amount (0 = none)
##  recoil_spring   true = the kick springs back (snappy) instead of fading out
##  recoil_back, recoil_pitch   kick per unit of recoil (default RECOIL_BACK / RECOIL_PITCH)
##  holster         [position, rotation in degrees] of WeaponReload when switched out / in
##  reload_sounds entries may end with "empty": only played when reloading an empty gun
##  recoil_drift    random sideways climb per shot, degrees (the player pulls it back)
##  recoil_settle   how fast the climb the player did not pull back eases away, 1/s
##  aim_breath      breathing sway while aiming, degrees (the sniper sways most)

## Recoil scale while aiming down the sights / crouching (the view climbs less).
const RECOIL_AIM := 0.6
const RECOIL_CROUCH := 0.75
## Seconds after the last shot before the climb starts to settle.
const RECOIL_DELAY := 0.15

const LIST := [
	{
		"name": "Pistol",
		"model": preload("res://assets/models/guns/pistol_med.glb"),
		"view_model": "pistol",
		"hold": "handgun",
		"left_hand": Vector3(-0.002, -0.004, -0.03),
		"hip": Vector3(0.115, -0.125, -0.43),
		"ads_distance": 0.40,
		# Rear notch (x -0.014) and front post (x 0.140) tops: 0.0895 / 0.0901.
		"sight_height": 0.0898,
		"ads_drop": 0.0,
		"arms": "gloves",
		"arms_scale": 0.85,
		"arms_shoulders": Vector3(0.0, -0.25, -0.14),
		"view_scale": 0.25,
		"view_fov": 56.0,
		"ads_view_fov": 50.0,
		"breath": 1.0,
		"recoil_spring": true,
		"recoil_back": 0.07,
		"recoil_pitch": 0.16,
		"holster": [Vector3(0.05, -0.3, 0.06), Vector3(-30.0, -12.0, -25.0)],
		"port": Vector3(0.062, 0.077, 0.012),
		"casing": "pistol",
		"pickup_length": 0.35,
		"move_scale": 1.0,
		"automatic": false,
		"damage": 2,
		"pellets": 1,
		"spread": 0.0,
		"spread_per_shot": 0.0,
		"max_spread": 0.0,
		"spread_recovery": 0.0,
		"range": 100.0,
		"mag_size": 12,
		"reserve": -1,
		"max_reserve": -1,
		"ammo_box": 0,
		"fire_delay": 0.16,
		"cycle_sound": null,
		"cycle_delay": 0.0,
		"reload_time": 1.8,
		# Mag release / magazine seated / slide release (empty gun only);
		# weapon_view.gd _pistol_reload times its animation from these.
		"reload_sounds": [
			[0.26, preload("res://assets/sounds/guns/pistol_mag_out.wav")],
			[1.06, preload("res://assets/sounds/guns/pistol_mag_in.wav")],
			[1.34, preload("res://assets/sounds/guns/smg_bolt.wav"), "empty"],
		],
		"shot_sound": preload("res://assets/sounds/gunshot_pistol.wav"),
		"shot_volume_db": -4.0,
		"shot_pitch": 1.0,
		"recoil": 1.0,
		"view_kick": 0.4,
		"recoil_drift": 0.5,   # deg per shot, random sideways climb
		"recoil_settle": 6,   # per second, the climb the player did not pull back eases away
		"aim_breath": 0.3,   # deg, breathing sway while aiming
		"shake": 0.25,
		"flash_size": 0.6,
		"zoom_fov": 0.0,
		"scoped_spread": 0.0,
		"sight": "iron",
		"ads_fov": 60.0,
		"ads_spread": 0.5,
		"sight_at": 0.2,
		"ads_offset": Vector3.ZERO,
	},
	{
		"name": "Assault Rifle",
		"model": preload("res://assets/models/guns/rifle_med.glb"),
		"view_model": "rifle",
		"hold": "rifle",
		"left_hand": Vector3(0.24, 0.068, -0.006),
		"hip": Vector3(0.15, -0.21, -0.34),
		"ads_distance": 0.20,
		"sight_height": 0.0,
		"port": Vector3(0.138, 0.106, 0.02),
		"casing": "rifle",
		"pickup_length": 0.95,
		"move_scale": 1.0,
		"automatic": true,
		"damage": 1,
		"pellets": 1,
		"spread": 0.3,
		"spread_per_shot": 0.45,
		"max_spread": 3.0,
		"spread_recovery": 8.0,
		"range": 100.0,
		"mag_size": 30,
		"reserve": 90,
		"max_reserve": 180,
		"ammo_box": 30,
		"fire_delay": 0.1,
		"cycle_sound": null,
		"cycle_delay": 0.0,
		"reload_time": 2.0,
		"reload_sounds": [
			[0.1, preload("res://assets/sounds/guns/rifle_mag_out.wav")],
			[1.2, preload("res://assets/sounds/guns/rifle_mag_in.wav")],
		],
		"shot_sound": preload("res://assets/sounds/guns/rifle_shot.wav"),
		"shot_volume_db": -6.0,
		"shot_pitch": 1.0,
		"recoil": 0.45,
		"view_kick": 0.12,
		"recoil_drift": 0.3,   # deg per shot, random sideways climb
		"recoil_settle": 8,   # per second, the climb the player did not pull back eases away
		"aim_breath": 0.3,   # deg, breathing sway while aiming
		"shake": 0.15,
		"flash_size": 1.3,
		"zoom_fov": 0.0,
		"scoped_spread": 0.0,
		"sight": "red_dot",
		"ads_fov": 50.0,
		"ads_spread": 0.35,
		"sight_at": 0.3,
		"ads_offset": Vector3.ZERO,
	},
	{
		"name": "Shotgun",
		"model": preload("res://assets/models/guns/shotgun_med.glb"),
		"view_model": "shotgun",
		"hold": "shotgun",
		"left_hand": Vector3(0.34, -0.045, -0.006),
		"hip": Vector3(0.14, -0.2, -0.27),
		"ads_distance": 0.22,
		"sight_height": 0.1,
		"port": Vector3(0.174, 0.049, 0.02),
		"casing": "shell",
		"pickup_length": 1.0,
		"move_scale": 1.0,
		"automatic": false,
		"damage": 1,
		"pellets": 8,
		"tpp_spread": 0.85,
		"spread": 6.0,
		"spread_per_shot": 0.0,
		"max_spread": 0.0,
		"spread_recovery": 0.0,
		"range": 14.0,
		"mag_size": 6,
		"reserve": 18,
		"max_reserve": 36,
		"ammo_box": 6,
		"fire_delay": 0.95,
		"cycle_sound": preload("res://assets/sounds/guns/shotgun_pump.wav"),
		"cycle_delay": 0.35,
		"reload_time": 2.2,
		"reload_sounds": [
			[0.25, preload("res://assets/sounds/guns/shotgun_shell.wav")],
			[0.7, preload("res://assets/sounds/guns/shotgun_shell.wav")],
			[1.15, preload("res://assets/sounds/guns/shotgun_shell.wav")],
			[1.65, preload("res://assets/sounds/guns/shotgun_pump.wav")],
		],
		"shot_sound": preload("res://assets/sounds/guns/shotgun_shot.wav"),
		"shot_volume_db": -3.0,
		"shot_pitch": 1.0,
		"recoil": 1.8,
		"view_kick": 1.5,
		"recoil_drift": 1.0,   # deg per shot, random sideways climb
		"recoil_settle": 3,   # per second, the climb the player did not pull back eases away
		"aim_breath": 0.4,   # deg, breathing sway while aiming
		"shake": 0.6,
		"flash_size": 1.9,
		"zoom_fov": 0.0,
		"scoped_spread": 0.0,
		"sight": "iron",
		"ads_fov": 62.0,
		"ads_spread": 0.7,
		"sight_at": 0.9,
		"ads_offset": Vector3(0.0, -0.035, 0.0),
	},
	{
		"name": "Sniper",
		"model": preload("res://assets/models/guns/sniper_med.glb"),
		"view_model": "sniper",
		"hold": "rifle",
		"left_hand": Vector3(0.24, 0.048, -0.006),
		"hip": Vector3(0.15, -0.22, -0.33),
		"ads_distance": 0.20,
		"sight_height": 0.0,
		"port": Vector3(0.047, 0.082, 0.02),
		"casing": "rifle",
		"pickup_length": 1.15,
		"move_scale": 1.0,
		"automatic": false,
		"damage": 6,
		"pellets": 1,
		"spread": 2.0,
		"spread_per_shot": 0.0,
		"max_spread": 0.0,
		"spread_recovery": 0.0,
		"range": 150.0,
		"mag_size": 5,
		"reserve": 15,
		"max_reserve": 25,
		"ammo_box": 5,
		"fire_delay": 1.4,
		"cycle_sound": preload("res://assets/sounds/guns/sniper_bolt.wav"),
		"cycle_delay": 0.45,
		"reload_time": 2.5,
		"reload_sounds": [
			[0.15, preload("res://assets/sounds/guns/sniper_mag_out.wav")],
			[1.3, preload("res://assets/sounds/guns/sniper_mag_in.wav")],
			[1.85, preload("res://assets/sounds/guns/sniper_bolt.wav")],
		],
		"shot_sound": preload("res://assets/sounds/guns/sniper_shot.wav"),
		"shot_volume_db": -2.0,
		"shot_pitch": 1.0,
		"recoil": 2.2,
		"view_kick": 2.0,
		"recoil_drift": 0.6,   # deg per shot, random sideways climb
		"recoil_settle": 3,   # per second, the climb the player did not pull back eases away
		"aim_breath": 1.2,   # deg, breathing sway while aiming
		"shake": 0.8,
		"flash_size": 1.7,
		"zoom_fov": 18.0,
		"scoped_spread": 0.0,
		"sight": "scope",
		"ads_fov": 0.0,
		"ads_spread": 1.0,
		"sight_at": 0.0,
		"ads_offset": Vector3.ZERO,
	},
	{
		"name": "SMG",
		"model": preload("res://assets/models/guns/smg_med.glb"),
		"view_model": "smg",
		"hold": "rifle",
		"left_hand": Vector3(0.24, 0.058, -0.006),
		"hip": Vector3(0.15, -0.21, -0.34),
		"ads_distance": 0.20,
		"sight_height": 0.163,
		"port": Vector3(0.127, 0.099, 0.02),
		"casing": "rifle",
		"pickup_length": 0.7,
		"move_scale": 1.05,
		"automatic": true,
		"damage": 1,
		"pellets": 1,
		"spread": 0.6,
		"spread_per_shot": 0.3,
		"max_spread": 3.5,
		"spread_recovery": 9.0,
		"range": 60.0,
		"mag_size": 35,
		"reserve": 140,
		"max_reserve": 280,
		"ammo_box": 35,
		"fire_delay": 0.055,
		"cycle_sound": null,
		"cycle_delay": 0.0,
		"reload_time": 1.8,
		"reload_sounds": [
			[0.1, preload("res://assets/sounds/guns/smg_mag_out.wav")],
			[0.9, preload("res://assets/sounds/guns/smg_mag_in.wav")],
			[1.35, preload("res://assets/sounds/guns/smg_bolt.wav")],
		],
		"shot_sound": preload("res://assets/sounds/guns/smg_shot.wav"),
		"shot_volume_db": -8.0,
		"shot_pitch": 1.05,
		"recoil": 0.3,
		"view_kick": 0.08,
		"recoil_drift": 0.3,   # deg per shot, random sideways climb
		"recoil_settle": 8,   # per second, the climb the player did not pull back eases away
		"aim_breath": 0.3,   # deg, breathing sway while aiming
		"shake": 0.1,
		"flash_size": 1.0,
		"zoom_fov": 0.0,
		"scoped_spread": 0.0,
		"sight": "iron",
		"ads_fov": 58.0,
		"ads_spread": 0.5,
		"sight_at": 0.45,
		"ads_offset": Vector3.ZERO,
	},
	{
		"name": "AK Rifle",
		"model": preload("res://assets/models/guns/ak_med.glb"),
		"view_model": "ak",
		"hold": "rifle",
		"left_hand": Vector3(0.25, 0.058, -0.006),
		"hip": Vector3(0.15, -0.21, -0.34),
		"ads_distance": 0.20,
		"sight_height": 0.155,
		"port": Vector3(0.164, 0.095, 0.02),
		"casing": "rifle",
		"pickup_length": 0.95,
		"move_scale": 0.95,
		"automatic": true,
		"damage": 2,
		"pellets": 1,
		"spread": 0.4,
		"spread_per_shot": 0.7,
		"max_spread": 4.5,
		"spread_recovery": 7.0,
		"range": 100.0,
		"mag_size": 30,
		"reserve": 90,
		"max_reserve": 180,
		"ammo_box": 30,
		"fire_delay": 0.11,
		"cycle_sound": null,
		"cycle_delay": 0.0,
		"reload_time": 2.3,
		"reload_sounds": [
			[0.1, preload("res://assets/sounds/guns/ak_mag_out.wav")],
			[1.1, preload("res://assets/sounds/guns/ak_mag_in.wav")],
			[1.6, preload("res://assets/sounds/guns/ak_bolt.wav")],
		],
		"shot_sound": preload("res://assets/sounds/guns/ak_shot.wav"),
		"shot_volume_db": -5.0,
		"shot_pitch": 1.0,
		"recoil": 0.9,
		"view_kick": 0.45,
		"recoil_drift": 0.5,   # deg per shot, random sideways climb
		"recoil_settle": 6,   # per second, the climb the player did not pull back eases away
		"aim_breath": 0.4,   # deg, breathing sway while aiming
		"shake": 0.3,
		"flash_size": 1.5,
		"zoom_fov": 0.0,
		"scoped_spread": 0.0,
		"sight": "iron",
		"ads_fov": 60.0,
		"ads_spread": 0.45,
		"sight_at": 0.95,
		"ads_offset": Vector3.ZERO,
	},
	{
		"name": "LMG",
		"tpp_spread": 0.4,
		"tracer_every": 4,
		"model": preload("res://assets/models/guns/lmg_med.glb"),
		"view_model": "lmg",
		"hold": "rifle",
		"left_hand": Vector3(0.24, 0.018, -0.006),
		"hip": Vector3(0.16, -0.23, -0.33),
		"ads_distance": 0.22,
		"sight_height": 0.167,
		"port": Vector3(0.07, 0.02, 0.0),
		"casing": "rifle",
		"pickup_length": 1.05,
		"move_scale": 0.72,
		"automatic": true,
		"damage": 2,
		"pellets": 1,
		"spread": 0.9,
		"spread_per_shot": 0.3,
		"max_spread": 4.0,
		"spread_recovery": 5.0,
		"range": 100.0,
		"mag_size": 100,
		"reserve": 200,
		"max_reserve": 300,
		"ammo_box": 50,
		"fire_delay": 0.09,
		"cycle_sound": null,
		"cycle_delay": 0.0,
		"reload_time": 4.5,
		"reload_sounds": [
			[0.3, preload("res://assets/sounds/guns/ak_mag_out.wav")],
			[2.3, preload("res://assets/sounds/guns/ak_mag_in.wav")],
			[3.5, preload("res://assets/sounds/guns/ak_bolt.wav")],
		],
		"shot_sound": preload("res://assets/sounds/guns/lmg_shot.wav"),
		"shot_volume_db": -5.0,
		"shot_pitch": 0.88,
		"recoil": 0.7,
		"view_kick": 0.3,
		"recoil_drift": 0.4,   # deg per shot, random sideways climb
		"recoil_settle": 5,   # per second, the climb the player did not pull back eases away
		"aim_breath": 0.4,   # deg, breathing sway while aiming
		"shake": 0.3,
		"flash_size": 1.6,
		"zoom_fov": 0.0,
		"scoped_spread": 0.0,
		"sight": "iron",
		"ads_fov": 60.0,
		"ads_spread": 0.4,
		"sight_at": 0.95,
		"ads_offset": Vector3.ZERO,
	},
	{
		"name": "Revolver",
		"model": preload("res://assets/models/guns/revolver_med.glb"),
		"view_model": "revolver",
		"hold": "pistol",
		"left_hand": Vector3(-0.002, -0.004, -0.03),
		"hip": Vector3(0.14, -0.17, -0.42),
		"ads_distance": 0.40,
		"sight_height": 0.099,
		"port": Vector3.ZERO,
		"casing": "",
		"pickup_length": 0.4,
		"move_scale": 1.0,
		"automatic": false,
		"damage": 6,
		"pellets": 1,
		"spread": 0.0,
		"spread_per_shot": 0.0,
		"max_spread": 0.0,
		"spread_recovery": 0.0,
		"range": 100.0,
		"mag_size": 6,
		"reserve": 24,
		"max_reserve": 48,
		"ammo_box": 6,
		"fire_delay": 0.5,
		"cycle_sound": null,
		"cycle_delay": 0.0,
		"reload_time": 2.6,
		"reload_sounds": [
			[0.1, preload("res://assets/sounds/guns/revolver_open.wav")],
			[0.5, preload("res://assets/sounds/guns/revolver_eject.wav")],
			[1.2, preload("res://assets/sounds/guns/revolver_load.wav")],
			[2.1, preload("res://assets/sounds/guns/revolver_close.wav")],
		],
		"shot_sound": preload("res://assets/sounds/guns/revolver_shot.wav"),
		"shot_volume_db": -3.0,
		"shot_pitch": 1.0,
		"recoil": 2.0,
		"view_kick": 2.2,
		"recoil_drift": 0.8,   # deg per shot, random sideways climb
		"recoil_settle": 4,   # per second, the climb the player did not pull back eases away
		"aim_breath": 0.4,   # deg, breathing sway while aiming
		"shake": 0.5,
		"flash_size": 1.4,
		"zoom_fov": 0.0,
		"scoped_spread": 0.0,
		"sight": "iron",
		"ads_fov": 60.0,
		"ads_spread": 0.5,
		"sight_at": 0.25,
		"ads_offset": Vector3.ZERO,
	},
]
