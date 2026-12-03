# Dead Perimeter — project notes

A first-person wave-survival shooter in Godot 4.7 (GDScript). Ships to the web
(GitHub Pages from `docs/`), Android (debug APK) and Windows.

- Godot: `C:\Godot\Godot_v4.7.2-stable_win64_console.exe`
- adb: `C:\Users\ssobhy\AppData\Local\Android\Sdk\platform-tools\adb.exe` (not on
  PATH; the A24 shows up as `RK8W503KZPZ` in `adb devices`)
- Renderer: GL Compatibility (web/desktop), Mobile on Android. Keep every
  effect working in Compatibility. Third-party assets are CC0, except the
  Mixamo characters/arms, the CC BY 4.0 Sketchfab guns and the CGTrader backpack (CREDITS.md). Raw art goes in `art_source/`
  (git-ignored: some FBX files are over 100 MB). Never commit raw FBX.
- **Never launch the game in a window on the laptop** (no windowed tool
  scripts, `--shots`, lab tools, editor runs of the game). Headless tests are
  fine. Screenshots / visual checks are done on the A24: build + install the
  APK, start it with adb, capture with `adb exec-out screencap -p > shot.png`.
- Style: plain GDScript, `preload()` constants instead of `class_name`,
  UI mostly built in code, every balance number in a config script.

## Layout

| What | Where |
|---|---|
| Main menu → Play: mode → map → match | `ui/main_menu.*`, `ui/map_select.*` (mode step, then map cards), `ui/loading_screen.*` (tip + progress bar, threaded load), a map scene (`main.tscn`, `maps/*.tscn`, `maps/combat_*.tscn`) |
| Match flow (waves, score, spawns, Game Over) | `main.gd` (every map scene runs it; `map_id` picks the save key) |
| Player, weapons, upgrades, skins on the view models | `player.gd`, `weapon_stats.gd`, `weapon_view.gd`, `weapon_model.gd`, `fp_arms.gd`, `effects/casings.gd` (see "First-person weapons") |
| Enemies | `enemy.gd`, `enemy_types.gd`, models in `assets/models/enemies/` (see "Enemy models") |
| HUD, pause, Game Over, level-up popup, toasts | `hud.gd` / `hud.tscn`, `combat_feedback.gd`, `touch_controls.gd` |
| **Minimap** (top right under pause; tap / M = full map, not paused) | config `ui/minimap_config.gd`, `ui/minimap.gd`, `ui/full_map.gd`, pictures `ui/minimap/<map>.webp` + `map_bounds.gd` from `tools/make_minimaps.gd` (needs a renderer = a window: ask before re-running it, see the rule above). No enemy radar: only gunshots (`_fire` -> group `minimap` `on_enemy_shot`), footsteps (moving, not crouched, 15 m), enemy grenades, the mission objective. Settings: size S/M/L, opacity ([hud] in settings.cfg). Test `test_minimap` |
| Weapon slot panel (bottom centre) + gun icons | `ui/weapon_panel.gd`; icons `ui/weapon_icons/` from `tools/make_weapon_icons.gd` (re-run after changing a gun model) |
| First-match tutorial | `tutorial.gd` (added to the HUD by `main.gd`) |
| Revive ("Watch ad to revive", placeholder ad) | `ui/revive_screen.gd`, `main.gd` `_on_player_died` |
| Customize Controls (touch layout editor) | `ui/controls_editor.gd` (opened from Settings) |
| Graphics Auto (FPS-measured quality) | `auto_quality.gd` |
| In-match economy (cash, shop, power-ups, barrels) | config `economy.gd`, state `match_economy.gd`, UI `ui/shop_menu.gd` |
| **Persistent progression** | config `progression_config.gd`, state `progress.gd` (autoload `Progress`) |
| Armory / Achievements screens | `ui/armory_menu.gd`, `ui/achievements_menu.gd` (overlays on the main menu) |
| Weapon skins (material tint / camo) | `weapon_skins.gd` |
| **Weapon attachments** (sights, muzzle, grip, mag, stock) | config `attachments_config.gd`, models `attachment_visuals.gd` (see "Attachments") |
| **Third-person camera** (Settings > Camera: FPP / TPP) | `tps/` (see "Third person") |
| **Lighting mood** (3 maps, not Training) | config `atmosphere_config.gd`, builder `atmosphere.gd` (created by `main.gd`), shader `effects/light_shaft.gdshader` |
| Maps list, modes | `maps.gd` (`LIST` for map select, `MODES`, `save_key`, `for_mode`, `TRAINING` for the arena) |
| **Training Arena** (main menu > Training) | scene `maps/training.tscn` (built by `build_maps.gd`), `training/training.gd` (extends `main.gd`), `training/target.gd`, `training/weapon_rack.gd`, `training/training_ui.gd`, config `training_config.gd` |
| **Combat mode** (Play > Combat > map) | see "Game modes" |
| Settings + best scores | `settings.gd` (autoload `Settings`), `ui/settings_menu.*` |
| Music | `music.gd` (autoload `Music`) |
| Level kit (Blender-made walls, frames, roofs, pipes, signs...) | `tools/blender/build_kit.py` → `assets/models/kit/kit.glb` + `assets/textures/kit/`, placed by `tools/kit_builder.gd`, material `materials/kit.tres` (`kit_surface.gdshader`) |
| Build / bake / test scripts | `tools/` |

## Balance numbers

- In-match (cash, shop prices, 3-level match upgrades, power-ups, revive): `economy.gd`.
- Persistent (XP curve, level unlocks, coins, Armory prices and bonuses,
  skins, daily mission pool, login rewards, map star waves, achievements):
  `progression_config.gd`. Change numbers there only.
- Weapon stats: `weapon_stats.gd`. Enemy stats: `enemy_types.gd`.
- Training Arena (target/dummy/challenge layout and numbers): `training_config.gd`.

## Training Arena (`training/`)

Always unlocked, opened from the main menu's Training button through the
loading screen (`Maps.TRAINING`, not in `Maps.LIST`). Nothing is earned:
`training.gd` never calls `Progress.start_match`/`on_kill`/..., so no XP,
coins, missions, achievements or best scores (a test checks this).

- `training.gd` extends `main.gd` (graphics quality, navmeshes, prewarm) and
  replaces `_ready`/`_process`; no waves. Player: `invincible`,
  `own_all_weapons()`, `set_infinite_ammo()` (reserve -1, reloads stay),
  `infinite_grenades`. Armory upgrades/skins apply as in a match.
- Range: firing line z = 0, downrange -z to 100 m. Lanes: one per distance on
  the left (paper + 2 steel plates, `LANES`, so near targets never hide far
  ones), pop-ups and 2 moving targets in the middle, dummies on the right.
  Weapon rack on the hall's back wall (E / TAKE).
- Targets (`target.gd`) look like enemies to the gun (`take_damage`,
  `is_head_hit`, `hp`), so hit markers/damage numbers work; the silhouette's
  head is a headshot. Steel plates fall and reset after `METAL_RESET`.
- Dummies are `enemy.gd` with `dummy = true`: never chase/attack/aim, the
  exploder doesn't blow up; `set_dummy_walk()` patrols slowly along the lane.
  They come back `DUMMY_RESPAWN` s after dying; head zones show `head_sphere()`.
- Stats from `player.fired` + `enemy_hit` (one shot = one hit however many
  pellets). DPS is in damage-number units (x10).
- Challenges (`CHALLENGES`): Target Practice (time), Headshot Challenge
  (count), Reflex (accuracy %); bests in `Settings.training_bests`
  (`user://save.cfg` [training]), cleared with the best scores.
- Lit by the sun + a baked lightmap (`maps/training.lmbake/.exr`, ~0.9 MB);
  the hall lamps are `BAKE_STATIC` (no runtime cost).

## Game modes: Zombies and Combat (`soldiers/`)

Play → choose a mode (`maps.gd` `MODES`) → choose a map. Both modes on all
3 maps, same level unlocks. Zombies = the map scene (`main.gd`), unchanged.

- **Save keys** (`Maps.save_key(map, mode)`): Zombies `"town"`, Combat
  `"combat_town"`: best scores, best wave / stars and "reach wave" missions
  are per mode and map. `maps_played` counts the base map (`Maps.base_id`).
  The old `"soldiers"` key loads as `combat_yard`.
- **Scenes**: `maps/combat_<map>.tscn` = the map scene with
  `soldiers/soldiers_mode.gd` (extends `main.gd`; `base_map_id` keeps the
  map id for the lighting mood, `map_id` becomes the save key).
  `Maps.for_mode(id, mode)` gives the entry for `LoadingScreen.go`.
- **Cover** is generated at runtime from the level's ground box colliders
  (`soldiers_mode.gd` `cover_objects` / `_build_cover`, numbers in
  `soldiers_config.gd`): tall (>= 1.75 m: houses, containers, racks,
  forklifts) = stand + peek past the corner; low (1-1.75 m: cars, crates,
  dumpsters) = crouch (`crouch_modifier.gd`, procedural SkeletonModifier3D:
  hips down + leg IK; the pose only exists during `skeleton_updated`, so the
  crouched head hitbox is cached there) and stand up to fire. Poles and
  outer walls are skipped. The warehouse map has no low objects.
- **Soldier pool** (`soldiers/soldier_pool.gd`): soldiers are reused, never
  instanced mid-fight (`MAX_ALIVE` built at load, every DROP_GUNS gun
  mounted). A sunk corpse is `recycle_cleanup`ed (outside signal links cut,
  added children such as the ragdoll / beret / hunt radio freed, a new
  AnimationTree: a tree keeps its playback state) and parked;
  `take()` -> `prepare_reuse()` resets every variable not in
  `KEEP_ON_REUSE` to its declared default, then `_ready_again`. Missions
  forget a recycled soldier (`objective.forget`, as if freed). Built for
  another quality / animation set = freed (Auto's pick rebuilds them).
  New variables are reset automatically; add built-once ones to KEEP_ON_REUSE.
- Soldier AI `tactical_soldier.gd` (extends `enemy.gd`); a cover whose peek
  showed nothing is skipped until the player moves. Spawns >= 16 m from the
  player, out of sight if possible. Damage indicator + regen.
- **Perception** (numbers in `soldiers_config.gd` "Perception"): `awareness`
  UNAWARE (guards patrol round `guard_post`; wave soldiers sweep round a
  guess of the player's position) -> SUSPICIOUS "?" (investigates a noise)
  -> COMBAT "!" (the cover loop) -> SEARCH "?" (lost contact 6 s: last known
  position + nearby cover, 15 s) -> UNAWARE. Sight = cone + ray, range x
  `soldiers_mode.visibility_at()` (map light/fog, lamps). Hearing: player
  shots (`player.fired` -> `hear_gunshot`), sprinting, `Blast` explosions
  (group `hears_noise`). Radio: going into combat tells soldiers within 25 m
  1-2 s later. `alert` is a bool view of `awareness` (false = UNAWARE).
- **Animation**: an `AnimationTree` per soldier (shared tree, `_tree_root`)
  replaces enemy.gd's AnimationPlayer: velocity BlendSpace2D (relaxed / aim
  idle, walk, back, strafe L/R, run) at ground-speed playback, crouch / aim /
  jab / death transition, fire + hit OneShots. Clips from
  `mixamo_anims.gd -- --only soldier` (`ground_dir` metadata). Turning is
  rate-limited (one step per physics frame). `tools/soldier_anim_shots.gd`
  shows every clip.
- Phone demo: `adb shell "run-as <package> sh -c 'echo town > files/soldiers_demo'"`
  (`soldiers_demo.gd` autopilot, 75 s, FPS report in `files/soldiers_demo.txt`).
- `test_soldiers` runs all 3 maps (`-- --map town` for one).

- **Anti-camping** (numbers in `soldiers_config.gd` "Entrances", "Squads",
  "Danger zones", "Anti-camping"; test `test_anti_camp`):
  - Team brain `soldiers/anti_camp.gd` (`mode.anti_camp`, missions too):
    a death or a heard player gunshot gives EVERY soldier a rough position
    (`report_player`, INTEL_ERROR, not through walls); unaware ones go into
    combat, later arrivals are `brief`ed (zones + combat) while the intel is
    valid (30 s, or as long as the player stays at that spot).
  - Danger zones: a death or heavy fire marks a circle map-wide (45 s,
    `share_danger`): no cover in it, sweeps / searches skip it.
  - Exposure (`soldiers/exposure_map.gd`, `mode.exposure`): navmesh cells
    in sight of the team's estimate, re-swept every 1 s (120 rays / frame).
    `tactical_soldier.gd route()` = length + danger + exposure cost, via a
    waypoint (danger ring or hidden cover point) when cheaper.
  - Hold and push: a way on with > EXPOSED_LIMIT m in sight isn't walked;
    the soldier holds HOLD_BACK m before it (`holding`, synthetic cover
    whose peek is the edge of the sight line), returns fire, throws
    grenades (arc or higher lobs, `can_throw_at`); the team pushes together
    (`start_push`, `push_left`) after HOLD_MIN with 2+ holders, a flanker's
    shot, or HOLD_MAX.
  - Stationary player: still + firing ramps the hit chance over STILL_RAMP s
    (`still_bonus`, x1.5 aiming) towards HIT_NEAR; moving resets it.
  - Camping (same node): within 6 m
    for 20 s + 2 kills = one `role` "suppress" (bursts at the spot from its
    cover, walls stop them), the rest "flank" (cover off the kill line), a
    grenade (`soldiers/enemy_grenade.gd`, HUD warning in
    `damage_indicator.gd`, one per 15 s overall). Moving away resets.
  - Waves spawn squads (`soldiers_mode.gd` `_pick_entrance`: spawn points
    merged into entrances, hidden + far, weighted away from this / last
    wave's, BEHIND_CHANCE behind). Mission soldiers are paired on spawn
    (`_pair_squad`). Mates: cover SQUAD_SPACING apart, no single file, at a
    chokepoint (`choke_at`) one goes through while a mate covers (`push_ready`).
  - Settings > "Debug: AI view" (`Settings.debug_ai`): each soldier's
    `ai_state_name()` over its head, team / camping / danger text on the
    HUD and red rings on the danger zones.
  - `test_anti_camp -- --map yard alley` runs only the playtest case: the
    player still in the Yard side alley, a simulated sniper; fails on
    soldiers walking into the sightline one by one.
- **Dropped weapons** (Combat waves and missions): soldiers carry an AK, SMG
  or Assault Rifle (`soldiers_config.gd` DROP_*, unlocked ones only) and drop
  it on death (`soldiers/weapon_drop.gd`). Walking over: ammo if owned, else it
  replaces the gun in hand, which is left there; handguns are never given up.
  Pickups come from a pool (`soldiers/drop_pool.gd`, `DROP_POOL`) built and
  drawn once at load (with every loose attachment drop): a death builds nothing.
  Test: `test_drops`.

## Attachments (`attachments_config.gd`)

PUBG-style, every number in `attachments_config.gd` (effects, prices, unlock
levels, what fits which gun, mount points per gun, drop chances).

- **Owned** once for every gun (`Progress.attachments_owned`), **equipped**
  per gun and slot (`attachments_equipped`, progress.cfg [armory]). Armory >
  Attachments tab buys (coins, some need a level) and equips / unequips.
  `player.gd` reads them in `_ready` (every mode) into `_attach`;
  `set_attachment()` changes one live (models, sights line-up, magazine).
- Effects: `player.att_mult(index, key)` (kick, drift, ads_time, sway, mag,
  reload, hear), `att_volume_db()`, `att_flash()`, `gunshot_noise()` (soldiers'
  `hear_gunshot(pos, loud)`), `optic()` (sight type, zoom, reticle).
- Sights (PUBG Mobile look): every optic is a 3D model close to the eye,
  sized on screen by `SIGHT_VIEW` (share of the screen width at the current
  aspect: `player._optic_distance`, the grip may end up behind the eye);
  ViewModel goes to life size while aimed (near plane). Red Dot / Holo are
  1x reflex (reticle quad on the sight line, `sight_point` / `sight_window`;
  every glass sight locks the gun to the camera once aimed in). 2x / 4x / 8x ("lens", aim signal
  `"lens:<id>"`): the whole view zooms, the model is drawn at
  `SIGHT_MODEL_FOV` (ViewModel x/y scale), and `effects/lens_view.gd` adds two
  near-plane quads in the transparent pass: outside the lens blur (High,
  `lens_outside.gdshader`, one screen copy) or vignette (Low/Medium); the lens
  (`lens_view.gdshader`) writes depth inside the eyepiece circle (the view
  model's materials are swapped for transparent-pass copies at priority 101,
  so nothing of the gun shows in the lens), darkens its edge and draws the
  reticle on the screen centre. No second camera. Only the Sniper's own scope
  keeps the full-screen overlay (`scope_overlay.gdshader`). A mounted scope
  hides the Sniper's own (its `scope` part). Third person: past
  `TPP_FP_SIGHT` aim blend the body hides and the first-person view model is
  the picture (`player.fp_sight_model()`). No crosshair while aiming (both
  modes). Pictures: `tools/optic_shots.gd -- --shots <dir>` (window).
- Models: `tools/blender/build_attachments.bat` -> `assets/models/attachments/
  attachments.glb`; `attachment_visuals.gd` mounts them (`Att_*` nodes; the
  Pistol's sight rides its slide, the LMG's its cover; Extended Mag stretches
  the magazine mesh, the Assault Rifle's mag part is only its floor plate:
  `mag_plate`). A vertical grip moves the left hand onto it (`foregrip`).
  Icons: `tools/make_attachment_icons.gd` -> `ui/attachment_icons/` (weapon panel).
- Bonus unlocks (Combat waves and missions, `soldiers_mode.gd`): a soldier
  sometimes drops one not owned yet, crates appear on cover spots
  (`request_crate`); walking over unlocks it, popup, auto-equips if that slot
  of the gun in hand is empty. Training panel: try any that fits (not saved).
- In-match panel `ui/attachment_panel.gd`: tap the HUD weapon panel (a `panel`
  finger role in `touch_controls.gd`; a drag from there still looks) or the
  pause menu; `hud.open_attachments()`. Owned ones only; saves like the Armory.
- `test_attachments` (with `-- --shots <dir>`: every sight picture) checks
  that every reflex sight's reticle is on the screen centre, first and third person.

## Combat missions (`missions/`)

Play → Combat → Waves (the mode above) or Missions → map → 5 slots
(`missions_config.gd` `SLOTS`; an empty slot would say "Coming soon"). Slot n
unlocks when slot n-1 is cleared (`Progress.is_mission_unlocked`).

- Data + every number: `missions_config.gd` (`LIST`: 15 missions, slots
  1-5 = Defend, Rescue, Sabotage, Extraction, Hunt on each map, positions in
  map metres, yaw 0 = facing -Z). `Missions.pending` = the mission to load;
  scenes `maps/mission_<map>.tscn` run `mission_mode.gd` (extends
  `soldiers_mode.gd`; no waves/shop/score/Waves progress; `_end_progress`
  returns {}).
- Framework: briefing (paused) → START → objective → `finish()` → result
  screen (Retry / Next / Missions / Menu). Objective types extend
  `objective.gd` (`setup/begin/tick/star2`; guards: `spawn_guard(s)`,
  alert spreading, `listen_for_gunshots`), registered in `mission_mode.gd`
  `TYPES`. Helpers: `snap`, `spawn_soldier_at`, `queue_soldier`,
  `add_interactable` (USE button / hold E, `mission_ui.gd`, optional reach).
  Stars: complete / `star2()` (par time for all but Defend) / health > 50%;
  `Progress.complete_mission` keeps the best and pays first-clear or repeat
  rewards (`mission_stars` in progress.cfg [missions]).
- Defend (`defend.gd`): `zone_ring.gd`; pushers (`tactical_soldier.gd`
  `push_spot`) walk in; capture fills only without the player inside.
  Star 2 = capture never above 50% (the timer is fixed).
- Rescue (`rescue.gd`, `hostage.gd`): guards (`alert = false`, `guard_post`)
  wake on sight/sound/shots; hold USE 3 s; the hostage follows on the small
  navmesh, ducks (crouch_modifier), is on physics layer 4 (player bullets
  pass through); soldiers aim bursts at him (`alt_target`, `alt_chance`).
  Mesh = Exploder (Ch35 officer); anims `hostage_anims.res` from
  `mixamo_anims.gd -- --only hostage` (`HOSTAGE_SET`: placeholders until
  Terrified / Walking / Running are downloaded).
- Sabotage (`sabotage.gd`, `sabotage_target.gd`): generator / fuel tank
  (primitives) / Kenney truck, box collider + NavigationObstacle3D (the
  baked navmesh doesn't know them). Hold USE 4 s to plant (guards within
  PLANT_NOISE hear it), reinforcements per charge, countdown + exit zone;
  blasts = `Blast.detonate` + extra fireballs + a burning wreck. In the exit
  zone when they blow = win.
- Extraction (`extraction.gd`, `helicopter.gd`): reach the LZ, hold it 30 s
  (the clock stops outside), waves; the helicopter's approach is driven by
  the hold clock (`driven`, last HELI_APPROACH s), it lands, stepping within
  BOARD_RADIUS = win. Model `assets/models/vehicles/helicopter.glb` from
  `tools/blender/build_helicopter.py` (CC0 source in `art_source/opengameart/`).
- Hunt (`hunt.gd`, `escape_vehicle.gd`): Commander = guard with
  `make_commander()` (tint, beret, `armor` 0.5 on non-headshots, more hp);
  random spot (`Hunt.force_spot` for tests), intel ring; alerted = `flee_to`
  the car's door spot (picked when spotted: the navmesh must be ready),
  radio after RADIO_DELAY → backup; reaches the car = fail, killed = win.
- Rotor / engine / C4 / radio sounds are synthesized (`synth_sounds.gd`).
- `test_missions` runs all 5 types on all 3 maps (`-- --map town` for one);
  path checks wait for `navmesh_ready()` after START (not during the paused
  briefing). test_soldiers' town "damage direction indicator" check is
  flaky (~1 in 3).

## Persistent progression (`progress.gd`)

Saved to `user://progress.cfg` (browser storage on the web) after every wave,
at match end, after each Armory purchase/login claim, and on app close/pause.
Best scores stay in `user://save.cfg` (Settings).

- **XP / level 1-50**: kills (per enemy type, + headshot), wave clears, match
  end. XP counts immediately, so level-ups pop up mid-match (`hud.show_level_up`).
  Each level-up also pays `LEVEL_UP_COINS`.
- **Start loadout** (every mode): AK Rifle in hand + Pistol (`economy.gd`
  START_WEAPONS / START_PRIMARY); the Assault Rifle is sold in the shop.
- **Unlocks**: shop weapons by level (SMG 2, Shotgun 3, Revolver 5,
  Sniper 10, LMG 15; AK, Pistol, Assault Rifle from level 1); maps (Town 4, Warehouse 8). Locked items show the level.
  `Settings.debug_unlock_all` ("Debug: all weapons & attachments") gives every weapon and
  unlocks every weapon and map.
- **Coins**: match end (`match_coins(waves, kills)`), missions, login streak,
  achievements, level-ups. Spent in the Armory.
- **Armory**: per weapon, permanent damage (+8%/lvl), mag (+10%/lvl), reload
  (-6%/lvl), 5 levels; they stack with the match shop's upgrades via
  `player.stat_value()`. Fractional damage is rolled per bullet
  (`player.roll_damage()`). Skins: Standard, Desert, Black, Camo, Gold.
- **Daily missions**: 3 per local day, seeded by the date, progress carried
  across matches, auto-paid on completion. New set after local midnight.
- **Login reward**: popup on the first main-menu visit of the day; 7-day
  streak, a missed day restarts at day 1.
- **Map stars**: 1 each for reaching wave 5 / 10 / 15 (highest wave
  *started*, `Progress.best_wave`), shown on the map cards.
- **Achievements**: 18, checked against `Progress.stat_value()`.
- `main.gd` drives it: `start_match` → `on_wave_started` / `on_kill` /
  `on_wave_cleared` → `end_match` (Game Over, or Main Menu from pause;
  idempotent per match).
- "Debug: reset progress" (Settings, hidden mid-match, press twice) calls
  `Progress.reset_all()`, which also clears the best scores.

## Mobile / first impression

- **Tutorial**: plays while `Settings.tutorial_done` is false (new players;
  Settings > Replay Tutorial). Wave 1 waits until the basics (move, look,
  shoot, aim, switch, grenade) are done or skipped; the shop tip shows at the
  first break. Touch tips point at the button (`touch_controls.highlight`).
- **Touch layout**: `Settings.touch_layout` {name: {pos, scale}} overrides
  `touch_controls.gd` BUTTONS. `pos.x >= 0` is from the left edge, `< 0` from
  the right; `pos.y` from the bottom. Saved unmirrored; `left_handed` mirrors
  at draw/hit time (joystick too). `touch_opacity` fades buttons + stick.
  Always go through `_button_center()` / `_button_radius()`.
- **Quality**: `Settings.quality` may be `AUTO`; everything reads
  `Settings.effective_quality()`. Auto measures once (first 10 s of a match,
  FPS cap lifted meanwhile), saves `auto_quality`; re-picking Auto measures again.
- **FPS cap**: `Settings.fps_cap` 30/60 → `Engine.max_fps` (never in headless).
- **Revive**: once per match (`economy.gd` REVIVE_*). The ad is a placeholder in
  `ui/revive_screen.gd` `_play_ad()`: hook the real rewarded-ad SDK there.
- **Loading screen**: map select calls `LoadingScreen.go(tree, map)`.
  The single-threaded web build loads in one go (the bar jumps).

## Testing

Each test is a SceneTree script that prints PASS/FAIL and exits 1 on failure:

```
"C:\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --script res://tools/test_progression.gd
```

Tests: `test_progression`, `test_economy`, `test_game_loop`, `test_maps`,
`test_weapons`, `test_perf`, `test_combat_feel`, `test_enemies`, `test_mobile`,
`test_training`, `test_touch`, `test_soldiers`, `test_missions`, `test_drops`, `test_tps`, `test_attachments`, `test_motion`, `test_anti_camp`, `test_navigation` (run that one with `--fixed-fps 60`). Most accept `-- --shots <folder>`
(without `--headless`) to save screenshots for a visual check.

- **Known intermittent failures** (not caused by settings; also seen before the
  perf pass): `test_navigation` "no enemy stuck" at far-corner player spots
  (yard 26,-23; town 22.5,-22.4; warehouse -15.4,+-12.5): bosses too wide for a
  gap wait and enemies jam behind them (~1 run in 3 with defaults, more often
  with this PC's settings); `test_motion` "soldier on the slope: feet on the
  ground" (toes ~5 cm high, rare); `test_soldiers` damage direction indicator
  (town); `test_anti_camp` warehouse "from behind" ratio. Re-run before
  assuming a regression. Tests read saves through `Sandbox.path()`, never the
  raw `user://` path.
- **Test sandbox** (`test_sandbox.gd`): under a tool script every save
  goes to `user://test_sandbox/` (settings.cfg, save.cfg,
  progress_test.cfg), never the real files, even if a test is killed.
  At start the real settings.cfg is copied in (read only); with the
  environment variable `DP_TEST_DEFAULTS=1` it isn't (default settings).
  Tests' own backups use the sandbox paths too.
- Under a tool script, `Progress` starts empty (sandbox progress_test.cfg).
  `Settings` also skips the tutorial, Auto measuring and the saved touch
  layout / left-handed / opacity under a tool script (a test can turn the
  tutorial on with `Settings.tutorial_done = false`). Dying offers a revive
  first: set `main.revives_left = 0` to go straight to Game Over. Entering a
  map from map select goes through the loading screen (wait for the scene
  by name, not a fixed number of frames). Tests that
  need weapons/maps unlocked set `Progress.xp` (e.g. `xp_for_level(15)`).
- Tests that write best scores back up and restore the sandbox save.cfg.
- In test helpers, wait for `process_frame` as well as `physics_frame` after
  a scene change (it completes at the end of a process frame).
- The navigation map belongs to the window, so a new map scene (or Retry)
  inherits a non-zero iteration id from the previous one. Only trust path /
  closest-point queries once `main.navmesh_ready()` is true (it compares
  against the id recorded when the scene loaded). Getting this wrong made
  Bosses spawn off their navmesh in a too-narrow gap on the Town map.
- `test_navigation` counts an enemy as stuck as soon as its own 2 s stuck
  check fires; enemies that can't reach the player (too tight for their size)
  must *wait* at the end of their path, or behind one already waiting there.

## Industrial Yard (`main.tscn`, built by `tools/build_level.gd`)

About 2.3x the old 24x24 m yard. `_build_expansion` makes everything but the
hand-placed centre: the centre yard (gate north, alley gap west, depot door
east), the storage depot (east, 7 m walls, racks, roof outside the navmesh
region, bake-only lamps), the back lot (north: trucks, containers, a 44 m
lane) with the blockhouse (roof at 2.8 m, stairs = wedge collider), the side
alley (west). Box occluders (`Occluders`, occlusion culling is on in
project.godot), zones (`Zones`: rect + neighbours; `main.gd _near_player`
spawns zombies near the player's zone; soldiers still spawn >= 16 m away).

- Yard navmeshes: one cell of climb and no ledge filter (`bake_navmesh.gd`
  MAX_CLIMB) so the stairs connect; props under 0.3 m get a navmesh-only box
  (layer 20, `_nav_blocks`). Enemies treat walkable slopes as floor
  (`enemy.gd` WALKABLE_NORMAL_Y). Other maps keep climb 0.
- Missions may use the roof: positions with y > 0.5 keep their height (`snap`).
- Lightmap `texel_scale 0.7` (main.exr ~3.9 MB). build_level keeps
  `main.lmbake` on the LightmapGI so `rebake.bat yard` bakes in place.
- Phone FPS: `adb shell run-as <package> touch files/map_bench`, start the app:
  `map_bench.gd` holds the player in each zone at Low/Medium/High, writes
  `files/map_bench.txt` and zone screenshots to `files/bench/`, then quits.

## Level kit (Blender)

Blender 5.3 is at `C:Program FilesBlender FoundationBlender 5.3lender.exe`,
used headless only (`blender -b --factory-startup --python ...`).

- `tools/blender/build_kit.bat` runs `build_kit.py`: composes the 1024 texture
  atlas (brick, concrete, corrugated, metal, wood cells + 8 rendered signs)
  from the CC0 textures, models every piece (LOD0 with bevels/trims/small
  parts, `<name>_lod1` without), bakes AO with Cycles into `kit_ao.png`, and
  exports `kit.glb` (build-time only: excluded from exports).
- Vertex data the shader relies on: UV = cell-local repeating UV, UV2 = AO
  atlas UV, COLOR.a = (cell + 8 * palette index + 0.5) / 128. Keep `CELLS` and
  `PAL` in `build_kit.py` in sync with `CELLS` / `PALETTE` in
  `kit_surface.gdshader`. glTF import mangles vertex RGB, so per-instance
  tints are written by `kit_builder.gd` (rgb = tint / 2).
- `kit_builder.gd` merges placed pieces into 14 m chunks (one draw call each,
  one material), moves the AO UV to CUSTOM0 (UV2 stays free for the yard
  lightmap), and adds LOD1 chunks with visibility ranges (town 24 m,
  warehouse 22 m; the yard has no LOD1). Wall details (signs, pipes, AC
  units, lamps) only exist in LOD0.
- Kit visuals never collide: the box colliders stay where they were (walls
  keep full-height colliders, so broken tops are kept under ~0.9 m deep).
- After changing the kit: `build_kit.bat`, then `build_level.gd` and
  `build_maps.gd`, then `tools/rebake.bat`.
- `build_maps.gd -- --only training` (or town / warehouse) rebuilds one map;
  `rebake.bat training` (or yard) bakes one lightmap (the autobake plugin
  bakes `main.tscn` and `maps/training.tscn`). The editor run re-serializes
  `project.godot` and `ui/theme.tres`: revert those (`git checkout`).
- `make_thumbnails.gd -- --only <id>` (with a window) renders one picture.
- `rebake.bat` imports headless first: the editor crashed (signal 11) when it
  had to VRAM-compress new textures itself (GPU compressor on this Intel GPU).
- Size: the kit added ~5 MB to the APK (atlas textures ~2.8 MB, merged meshes
  ~1.7 MB, a larger yard lightmap).
- `tools/map_shots.gd -- --shots <dir> --bench` (with a window): screenshots
  from fixed views per map, and FPS / draw calls / triangles per quality.

## First-person weapons

Sources (git-ignored): `art_source/sketchfab/*.zip` (CC BY 4.0) and
`art_source/mixamo/soldier.fbx`. `tools/blender/build_guns.bat` rebuilds
everything: `build_guns.py` -> `assets/models/guns/<id>_high/med/low.glb`
(barrel +X, grip at origin, real metres; parts named `mag`, `slide`, `bolt`,
`charger`, `pump`, `cover`, `cylinder`, `trigger`, rest `body`),
`build_arms.py` -> `assets/models/arms/arms_<lod>.glb`, then
`tools/gun_imports.gd` sets import options (no auto LODs/shadow meshes, VRAM
textures). Colour maps 1024/512/256 px, normal + metal/rough maps half that
(Low: colour only).

- The Assault Rifle, AK and SMG sources have no textures: `gun_bake.py`
  (called by build_guns.py) gives each face a surface (steel, aluminium,
  polymer, rubber, wood, brass), unwraps and bakes colour / metal-rough /
  normal from ambientCG sets in `art_source/ambientcg/<id>/` (1K JPG).
  Their material is named "gun": `weapon_skins.gd` lifts skin tints on it.
- `Camera3D/ViewModel` is scaled 0.5 (`player.gd` VIEW_SCALE) about the eye:
  life-size picture, half the wall clipping. View-space numbers
  (`hip`, `ads_distance`, sway, recoil) are in its unscaled metres.
- `weapon_view.gd` (one per weapon, model LOD = graphics quality): part
  animations (slide/bolt kick, pump, sniper bolt, revolver cylinder; reloads
  with the left hand on the magazine, LMG cover, revolver swing-out, shotgun
  shells), hand targets (`HANDS` shapes per `hold`), ejection port.
- `fp_arms.gd`: per-frame two-bone IK of the Mixamo arms to the hand
  targets (collarbone reach, forearm twist, finger curls from target meta).
  Re-parenting a target onto a part makes the hand follow it.
- `effects/casings.gd`: pooled MultiMesh casings, no physics bodies.
- Pistol only (optional keys in `weapon_stats.gd`, others keep defaults):
  `gloves_<lod>.glb` (`build_gloves.py`: hands + short plain sleeve, 2K bake),
  `view_scale` 0.25 (no wall clipping), `view_fov` (ViewModel scaled in X/Y,
  no extra pass), spring recoil, breathing, holster switch, 1.8 s reload with
  a falling magazine copy (`_pistol_reload`). On the phone, `touch
  files/pistol_test` instead of `weapon_tour` runs a pistol-only pass with
  per-step frame times (record it with `adb shell screenrecord`).
- The first Android vibration costs ~80 ms: `Haptics.warm_up()` runs in
  `main._prewarm_effects`.
- ADS: `sight_height` (m above the grip; 0 = measured) on the camera axis;
  the rifle gets the procedural reflex sight (`RedDotSight`).
- Tuning tools (window needed): `tools/viewmodel_lab.gd -- --out <dir>
  [--weapon 1] [--ads] [--reload 0.4] [--views fp,side,top,front]` (arms + gun
  alone, from outside too), `tools/weapon_shots.gd -- --shots <dir>`.
- On a phone (debug APK): `adb shell run-as <package> touch files/weapon_tour`
  then start the app: `weapon_tour.gd` screenshots every gun (hip / ADS /
  fire / reload) into `files/tour/` with an FPS report, then quits. Pull with
  `adb exec-out run-as <package> tar c files/tour > tour.tar`.

## Third person (`tps/`)

`Settings.camera_mode` "fpp" (default) / "tpp", saved in settings.cfg
[controls] camera (not loaded under a tool script); `player.set_third_person()`
switches live (pause menu Settings). Every number: `tps/tps_config.gd`.

- Body `tps_character.gd` (made the first time TPP is on, child of the
  player): soldier_<lod>.glb + tint, helmet, armband, backpack
  (`assets/models/gear/backpack_<lod>.glb` on a Spine2 BoneAttachment3D,
  `PACK_OFFSET`; built by `tools/blender/build_backpack.bat` from
  `art_source/backpack/BagFree.rar`, CGTrader). Anims `player_anims.res`
  (`mixamo_anims.gd -- --only player`, PLAYER_SET; "inplace" jump).
- Legs: one clip per gait, never a 2-D blend of directional clips (out of
  phase: crossed / wobbly legs on diagonals). The hips turn to the movement
  (`leg_yaw`): gait "fwd" = walk -> run, "back" = walk back (sped up; the
  reversed run looked like a moonwalk), picked to keep the legs nearest the
  chest (the Mixamo rifle stance turns the chest ~40 deg right), with
  hysteresis. Each clip plays at ground speed / its own speed. Idle: legs
  stay until the aim is 60 deg off, then step round (strafe clips).
- Upper body (`tps_rig.gd`): the spine gets the upper clip's posture relative
  to the aim (`upper_hips` = that clip's own Hips; layering it on the run's
  leaning hips caused the hunch), chest twist capped at `CHEST_TWIST` (60)
  from the hips, small run lean, spine pitch. Sprint = the whole run clip
  (layer off), rifle carried low (`SPRINT_DIR`) from the right palm. Gun grip
  at `GRIP[hold]` aimed at the crosshair's hit point, two-bone IK of both
  hands (left hand follows the magazine on reloads). Reload: gun follows the
  right hand; grenade: the left. The rigged pose only exists during
  `skeleton_updated`: read hands / feet / hips / neck from `tps_character.posed`.
- `tps_camera.gd`: PUBG-style, 1.6 m behind, 0.35 m above Head, 0.45 m to the
  shoulder side, FOV 70 (keeps yaw / pitch / shake): close (feet below the screen),
  left of the crosshair. Lagged pivot, sphere cast (enemies excluded),
  shoulder swap (V / touch SWAP); sniper scope from the body's eyes.
- Sight view (AIM, PUBG way): the camera glides (ADS_TIME 0.15 s) to the
  body's eyes (`posed.Eye`, Head bone + `EYE_OFFSET`); the rig puts the body's
  gun at `camera * player.sight_transform()` (the first-person line-up, sway,
  recoil at real size; handguns at `SIGHT_GRIP`), arms IK onto it (forearm
  twist, collarbone reach). Head collapsed (bone scale in the rig), helmet +
  backpack hidden, the body's arm faces swapped for the first-person arms
  (`arms_<lod>`, own 2K textures) skinned onto the same skeleton. Pitch is
  clamped to `PITCH_UP` / `PITCH_DOWN` in TPP and every sight view.
- Recoil settle (`player._update_climb`) waits while the player looks; looking
  up cancels it, pulling down pays it off.
- Shots: `player.shot_origin()` (crosshair ray point nearest the head), then
  `_fire_ray` checks muzzle -> hit point and hits whatever blocks the gun.
  Muzzle flash is reparented onto the body's gun; tracers, casings from it.
- Crouch (hold C, both modes, no touch button): slower, eyes lower, same capsule.
- Phone: soldiers demo flag takes options (`echo yard tpp medium`; TPP adds
  sprint stretches; `shots` = 3 close pictures idle / running / aiming in
  `files/tps_shots/`, then quits). Lab tools (window): `tools/tps_lab.gd`
  (body from outside per move state), `tools/tps_anim_lab.gd` (raw FBX vs clip).
  A24 Medium, Yard Combat: TPP ~37 fps, FPP ~39.

## Motion: Settings > Animations New / Classic (`anim/`)

`Settings.animations` "new" (default) / "classic" (settings.cfg [graphics]
animations; `Settings.new_animations()`). Classic = the earlier trees,
untouched. The TPP body rebuilds at once (`player._rebuild_third_person_body`);
soldiers take it when they spawn. Zombies never change. Visual only: no
speed, hitbox, damage, navigation, AI or control changes. Numbers:
`anim/motion_config.gd`.

- Clips: Mixamo Pro Rifle Pack (`art_source/mixamo/pro_rifle_pack/`) ->
  `mixamo_anims.gd -- --only rifle_pro` -> `rifle_pro_anims.res` (added to
  the trees as library "pro"), then `tools/loco_calibrate.gd -- --write`
  (planted-toe speed measured in engine at 120 Hz -> `ground_speed`; the
  30 fps import estimate was off for the back/left runs). Specials: "loco"
  (in place, loop starts at the left foot's swing so every loop is in
  step), "turn" (hips yaw stripped -> `turn_curve` / `turn_total` meta),
  "inplace" (jump), "mirror" (death_left from "death from right").
- `anim/pro_locomotion.gd`: per gait a BlendSpace1D over the move angle
  (8 clips, back at both ends), gaits in a BlendSpace1D by level, every clip
  stretched to `CYCLE` (sync on), one TimeScale = cycle rate from the ground
  speed. A gait plays alone (time-scaled) except within `GAIT_BAND` of the
  geometric mean of two gaits' speeds, averaged over the 8 directions (one
  switch speed for all: a slow clip like `run_br` must not pull its direction
  into sprint). Player 5 m/s = run, sprint = sprint. Strides come straight from the
  calibrated clips (no per-clip trim).
- TPP (`tps_character.gd` `_build_tree_new` / `_update_legs_new`): legs
  face the body; standing, they keep their world yaw until 60 deg off, then
  turn 90 (seeked; leg_yaw follows the clip's turn curve scaled to the
  angle), > 135 = double turn, faster; crouch versions. Jump: take-off from
  `JUMP_UP_START`, air loop, landing (shorter when moving), `cam_dip`
  spring read by `tps_camera.gd`. Acceleration lean on Spine (`rig.accel_lean`).
- Soldier (`tactical_soldier.gd` `_tree_root_new`): same locomotion; turning
  on the spot loops the stripped turn clips at the yaw rate; lean + foot IK
  in `anim/soldier_motion.gd`. Deaths: `ProLoco.death_clip` by the hit's
  direction (no spin round, `_spins_on_death`). High quality: `anim/ragdoll.gd`
  0.25 s into the clip (layer 0 / mask 1: visual only, max 3, bones sink
  with the corpse).
- Foot IK (`anim/foot_ik.gd`, Medium/High): 2 rays per character, hips drop,
  leg IK; TPP inside the rig (after leg_yaw, before the gun), soldiers within
  22 m of the camera. Flat ground = no change.
- Sprint FOV (`player._update_sprint_fov`): +6 deg added on top of whatever
  set `camera.fov`; look speed ignores it.
- Tests: `test_motion` (deaths, ragdolls, foot IK on a slope, Classic),
  test_tps (Classic legs, then New: 8 directions' foot slip, sprint FOV,
  turns, jump). PC bench: soldiers demo flag option `bench` (uncapped,
  fixed seed), e.g. `yard tpp medium bench`.

## Enemy models (Mixamo)

Source: `art_source/mixamo/` (characters with skin + animations without,
all on the Mixamo skeleton; not in git, `.gdignore`d). `tools/blender/build_enemies.bat`
rebuilds everything: `tools/mixamo_export.gd` (Godot reads the FBX, incl.
FBX 6.1 that Blender can't; bones lose the `mixamorig_` prefix) ->
`build_enemies.py` (Blender: `<id>_high/med/low.glb`, ~15k/7k/3k tris,
1024/512/256 px WebP; Blender JPEGs fail in Godot's loader) ->
`tools/mixamo_anims.gd` (VRAM compression on the extracted textures, then
`<id>_anims.res`).

- `enemy_types.gd` `model_scene(kind, quality)` loads only the LOD for
  `Settings.effective_quality()`; enemy.gd adds an AnimationPlayer with the
  library (tracks `Skeleton3D:<bone>`, root = the skeleton's parent).
- Retargeting is a world-space delta from the T-pose per bone (the anim
  rigs' rests differ). Looping clips have forward root motion removed;
  metadata: `ground_speed` (walk playback, capped by `anim_speed.walk_max`),
  `steps` (footstep thuds), `hit_time` (attack starts so the strike lands at
  `attack_hit_time`).
- Death clips fall backwards: shot from behind, the body spins to face the
  shot first. No hit clip: HIT plays idle + the procedural flinch.
- Head hitbox: `Head` -> `HeadTop_End`. Soldier rifle on `RightHand`,
  aimed towards `LeftHand`. Boss = Brute mesh, bigger, `tint` darker.
- Size: ~11 MB of glb/webp in the repo; ~1.4 MB of animation libraries.
- `tools/enemy_shots.gd -- --shots <dir> [--maps]` (with a window): each type
  close up, a line-up, and a gameplay shot per map.

## Phone performance (`perf/`, `dynamic_resolution.gd`, `perf_config.gd`)

Target: steady 30 FPS on Medium (Galaxy A24: Medium is GPU-bound, ~21 ms
GPU at 0.6 scale, CPU floor ~22 ms; High ~43 ms GPU = too heavy for it).

- **Frame cap** defaults to 30 (`Settings.fps_cap`, 60 in Settings). Auto
  judges against the cap (`auto_quality.gd` SHARES_30 for 30).
- **Dynamic resolution** (`Settings.dynamic_resolution`, on; Settings >
  Dynamic Res): `dynamic_resolution.gd`, made by `main._apply_quality`,
  moves `scaling_3d_scale` within `perf_config.gd` DYN_RANGE from the
  viewport's measured GPU time (frame time when unavailable, web); held
  while Auto measures, inert in headless runs. The HUD stays full res.
- Hitch guards: `TacticalSoldier.prewarm()` (tree, Pro library, radio
  sounds) at load; `player.show_all_view_models` always prewarms the lens
  view with a 4x model mounted; `loading_screen.gd` Curtain covers the
  match's first frames until they settle; DamageFlash hidden when clear;
  explosions / impacts draw fewer particles below High (overdraw).
- Phone runs: `perf/perf_run.gd` (flag `files/perf_run`: `<mode> <map>
  <quality> <camera> [scope] [secs=] [cap=] [dynres=] [haptics=off]
  [probe|gprobe]`), driven by `tools/device_bench.ps1` (`-Suite full |
  quick | defaults | heat`, `-Compare builds/perf/baseline.md` flags >10%
  drops, exit 2). Tables in `builds/perf/` (baseline.md, after*.md).
  `probe` / `gprobe` price subsystems / GPU features by switching them off
  in turn (toggling fog / MSAA live recompiles: ignore those spikes).
- `test_perf` (+ `-- --compare a.md --with b.md`).
- **Hitches**: `device_bench.ps1 -Suite hitches -Fresh -Hitches -Out
  builds/perf/hitches_after.md` (fresh save: Auto + High, TPP); every frame
  over 50 ms with what happened and per-frame script time, sorted by
  `tools/hitch_report.ps1`. Hit effects and explosions are pooled
  (`effects/effect_pool.gd`, sizes `perf_config.gd` EFFECT_POOL: release
  instead of queue_free); `main._apply_quality` does nothing when the
  quality didn't change (re-setting shadows recompiled ~70 pipelines).

## Build and publish

- `build_all.bat`: Android APK → `builds/DeadPerimeter.apk`, Windows →
  `builds/windows/DeadPerimeter.exe` (git-ignored). No commit.
- `publish.bat`: web export to `docs/`, commit everything, push (GitHub Pages).
- `tools/rebake.bat`: lightmaps + navmeshes after level geometry changes.
- Build label (main menu, bottom right): `build_info.gd` LABEL, "dev" in git;
  `tools/stamp_build.bat` writes "<date> <short commit>[*]" before an export
  (build_all.bat, publish.bat), which then put "dev" back.

## Lighting and atmosphere (yard, town, warehouse)

- **Baked**: every map has a LightmapGI (HIGH quality, 6 bounces, denoiser,
  soft sun via `light_angular_distance`). Direct light stays real-time, the
  lightmap holds bounce light only; extra lamps are `BAKE_STATIC` (no runtime
  cost). Town/warehouse: houses, floor tiles and kit LOD0 chunks are baked
  (`BAKE_TEXEL`, `texel_scale 0.4`); cars, racks, props and kit LOD1 are lit by
  the probes. Lightmaps: yard 2.9 MB, town 1.0, warehouse 0.75 (EXR, stored
  uncompressed by `rebake.bat`). After level changes: `build_maps.gd -- --only
  town` (or warehouse), then `rebake.bat town` (or warehouse / yard).
- **Floor grime** (atmosphere.gd, `grime` in the config, Medium up): stains,
  cracks and oil placed at runtime on flat floor (seeded per map), one mesh each.
- **Mood** (`atmosphere_config.gd` -> `atmosphere.gd`, applied at runtime so a
  map rebuild never loses it): per-map tonemap + adjustments + 1D colour curve
  + glow, fog, CPU dust around the camera, additive light shaft cylinders
  (`light_shaft.gdshader`: cones under lamps, beams along the sun/moon),
  ReflectionProbes (update once), flickering lamps, emergency lights (police
  car, warehouse red beacons).
- **Quality** (`Atmosphere.apply_quality`, called from `main._apply_quality`):
  Low = baked light + grade; Medium = + fog, dust, flickering lamps; High = +
  probes, shafts, glow, emergency lights. Auto uses the same switch.
- **Draw calls**: the atmosphere stays <= 12 visible meshes per map at High
  (`test_maps`); `merge_shafts` (warehouse) joins same-looking shafts.
- Tests read (a sandbox copy of) this PC's `settings.cfg` (quality, FPS
  cap), which can hide failures: also run with `DP_TEST_DEFAULTS=1`
  (defaults: High, 30 FPS).
- `map_shots.gd -- --shots <dir>` saves High and Low pictures per view.
