# Night report: overnight-polish

Screenshots are under `builds/night/` (git-ignored, on this PC only).

## Task 1: Smoothness

**Changed**
- `enemy_types.gd`: enemy models and animation libraries stay loaded once read. Before, Godot dropped them when the last enemy of a kind was freed, so the next spawn re-read the file and re-uploaded textures.
- `main.gd` prewarm: every enemy kind the mode uses is now loaded during loading, including the normal zombie (it was skipped). Combat loads only the soldier.
- The synthesized sounds (shot room tail, hit/kill/headshot, radio...) are built during loading instead of at first use.
- High quality **on phones only**: 3D resolution 0.8 (was 1.0), soft shadow filter "low". PC High is unchanged.
- Fixed a stray `!is_inside_tree()` error from the third-person body on scene change.
- New `tools/perf_probe.gd` (`--steady`, `--hitch`) to repeat these measurements.

**Hitches, PC, yard (Medium)** (raw: `builds/night/hitch_before.txt` / `hitch_after.txt`)

| Event | Before | After |
|---|---|---|
| Normal zombie spawn (worst frame) | 47-50 ms | 6 ms |
| Other enemy spawns (time in spawn call) | 10-23 ms | 1-4 ms |
| First shot of a match | 21 ms | 1 ms |
| Switch to third person (Settings) | 29-35 ms | 29 ms (not changed) |

A phone is several times slower than this PC, so the old spawn hitches would have been very visible there.

**Steady frame time, PC 1280x720, 8 enemies in view** (ms avg, draw calls, triangles)

| Map | Low | Medium | High |
|---|---|---|---|
| yard | 2.9, 102, 110k | 4.0, 210, 230k | 6.2, 223, 325k |
| town | 3.1, 109, 125k | 3.7, 181, 245k | 6.2, 188, 346k |
| warehouse | 2.8, 95, 48k | 3.5, 149, 113k | 6.1, 162, 178k |

Before and after are the same on PC (within noise). What I found: draw calls are already low, all 3D textures are already VRAM-compressed, and High's cost is mostly fill rate (resolution and MSAA 2x). Glow, probes, shafts and shadow filtering barely register on this GPU. So I did not add LODs or occlusion: there was little to gain.

**Screenshots:** no visual change on PC (`builds/night/before/maps/`).
**Size:** none. **Memory:** the enemy models now stay in memory for the session (a few MB of textures).
**Risk:** the phone High scale makes High slightly softer; set `PHONE_HIGH_SCALE` in `main.gd` to 1.0 to undo. Not measured on a phone.
**Tests:** enemies 89/0, game_loop 61/0, maps 102/0, soldiers 205/0.

## Task 2: Player character (TPP and sight view)

**Changed**
- **Sleeves re-baked** (`tools/blender/build_arms.py`): 2048 / 1024 / 512 px (was 1024 / 512 / 256). The blurry blocky camo is replaced by a crisp digital camo generated in 3D (no seams), in a similar grey-green palette. The normal map keeps the folds and adds a fine weave. This applies to the first-person arms too.
- **Sight view in TPP** now uses those arms: the body's low-res arm faces are removed while aiming and the arms are skinned onto the same skeleton. This replaces the pistol-glove overlay, and the white shards where glove and sleeve intersected are gone.
- **Backpack**: lowered, pulled against the back, stood more upright and shrunk 8% (it floated behind and reached head height). Helmet made matte.
- **Transitions**: setting off no longer starts in the previous run pose; a short knee bend on landing (not while aiming); gait cross-fade 0.22 -> 0.26 s.

**Screenshots** (`builds/night/`): sleeve `t2/sleeve_compare.png` (left before, right after); sight view `before/tps_test/tps_sight_ak.png` vs `t2/tps_test/tps_sight_ak.png`; backpack `before/tps/run_front.png` vs `t2/tps/run_front.png`, `before/tps/idle_game.png` vs `t2/tps/idle_game.png`.

**Size:** arm assets about +1 MB in the repo, about +3.5 MB of imported texture in the APK. **Perf:** TPP setup does a one-off mesh filter (a few ms); the sight view draws 6k arm triangles instead of 4k glove triangles on High.
**Not changed:** the pistol's first-person gloves with their plain green sleeve (your earlier design), and the soldier body texture itself, so the torso keeps its finer, lighter camo.
**Risk / check:** the backpack position and the landing bend are judged from stills; look at them in motion. The turning-on-the-spot behaviour was left as it was.
**Tests:** tps 108/0 (one check updated: sight arms instead of gloves), weapons 225/0.

## Task 3: Weapons (AK, Assault Rifle, SMG)

**Changed**
- New `tools/blender/gun_bake.py` (run by `build_guns.py`): each face gets a surface (blued steel, anodised aluminium, polymer, rubber, varnished wood on the AK, magazine steel, brass), the gun is UV-unwrapped, and colour, metal/roughness and normal maps are baked from CC0 ambientCG textures, with ambient occlusion in the crevices, worn bright edges and rounded edges.
- Same texture sizes as the LMG (1024 / 512 / 256, other maps half; Low keeps metal/roughness but no normal map, because these guns mix wood and metal).
- `weapon_skins.gd`: the new textures are dark, so desert and gold barely showed. Skin tints are now scaled by the texture's average brightness on these three guns only; other guns are untouched.
- The same models are used by pickups, the Training rack, the Armory and the enemy soldiers' rifle.
- CREDITS.md updated.

**Screenshots:** `builds/night/before/weapons/` vs `builds/night/t3_final/` (`1_assault_rifle`, `4_smg`, `5_ak_rifle`, hip / ADS / side). AK skins: `builds/night/t3_skins/strip2.png` (standard, desert, black, camo, gold). The AK wood in `t3_final` is one step more orange than what shipped.
**Size:** about 4 MB more imported texture in the APK. **Perf:** same triangle counts; one textured material per gun instead of up to a dozen flat ones, so fewer draw calls.
**Check:** under desert and gold the AK's wooden furniture stays reddish (the tint multiplies the wood grain). If you want the whole gun repainted, say so.
**Left behind:** `builds/night/t3/` holds outdated screenshots from this task. A safety check blocked my attempt to clear that folder, so I left it; delete it whenever you like.
**Tests:** weapons 225/0, progression 127/0, training 92/0, enemies 89/0.

## Task 4: Graphics

**Changed**
- Grading (`atmosphere_config.gd`): much less haze and bloom, a bit more contrast. Yard fog density 0.0085 -> 0.0038; town 0.024 -> 0.0105 with weaker bloom and lamp shafts; warehouse only slightly lifted (it already had contrast).
- Floors: the soft concrete texture is replaced by ambientCG `Concrete040` (yard, warehouse, training) and `Asphalt026C` (town road, now visibly cracked). Brightness matched to the old texture, so lightmaps and tints still fit without re-baking.
- Extra floor grime (stains, cracks, oil) placed at runtime, Medium and High only, three draw calls at most. No map rebuild or lightmap bake.

**Screenshots:** `builds/night/before/grid_maps.png` vs `t4_final_grid.png` (High: yard, town, warehouse rows); Low: `before/grid_low.png` vs `t4_low_grid.png`. Full size in `before/maps/` and `t4_final/`.
**Perf (PC):** all views still hold the 60 fps cap; draw calls 57-182, 34k-227k triangles per view set. Grime adds some alpha overdraw on Medium.
**Size:** about +1 MB of imported textures (two new sets, one removed).
**Check:** the look is a taste call. Judge town on the phone first, as it changed most. Combat soldiers' sight range is unchanged, but with less fog you can now see farther than before.
**Tests:** maps 102/0, game_loop 61/0, training 92/0.

## Task 5: HUD

**Changed**
- Crosshair: four thin ticks round an open centre with a dark edge (was a solid 20 px cross).
- New weapon panel at bottom centre: silhouette, name and ammo of the gun in hand, and a small slot showing the gun SWITCH gives next, with its ammo. Silhouettes are rendered from the real models (`tools/make_weapon_icons.gd`). It is drawn only, not tappable.
- Ammo / weapon name / grenade count moved from bottom right (where they sat under the touch buttons) into and above the panel. Smaller text and thinner outlines for health, score, wave and cash.
- No touch button moved. Health stays bottom left.

**Screenshots:** before `builds/night/before/weapons/5_ak_rifle_hip.png`; after `builds/night/t5/hud_1280_touch.png`, `hud_1560_touch.png` (phone width), `hud_1280_left_reload.png` (left-handed, reloading).
**Also fixed:** one stale check in `test_mobile` (the tutorial switched to the Assault Rifle, which you no longer start with, so five checks failed before tonight's changes).
**Size / perf:** icons 90 KB; negligible.
**Check:** that the panel doesn't feel in the way under your thumbs, and that the grenade count is readable on the phone.
**Tests:** weapons 225/0, economy 99/0, mobile 82/0, touch 37/0, game_loop 61/0, training 92/0, combat_feel 67/0, progression 127/0, tps 108/0, missions 447/0.

## Task 6: Soldiers drop their weapons (Combat only)

**Rules**
- Soldiers carry an AK (60%), SMG (20%) or Assault Rifle (20%), and only guns you have unlocked. Their behaviour and damage are unchanged; only the model in their hands differs.
- A killed soldier drops the gun (flat on the floor in a gold ring, 30 s, blinks for the last 5).
- Walk over a gun you already have: you take its rounds (25-50% of a magazine).
- Walk over a gun you don't have: it **replaces the gun in your hand**, which is left on the ground with its ammo and stays there. Step off and back to take it again.
- Pistol and revolver are never given up (the new gun is added instead).
- No swap while aiming, firing, reloading or switching. No new button, no layout change.
- Works in Combat waves and missions. Zombies and Training are unchanged. Numbers: `soldiers_config.gd` `DROP_*`.

**Choices I made for you (change if you disagree)**
- Soldiers carry three gun types; if they all carried AKs, there would never be anything to swap to.
- Swapping is automatic on walk-over, because you asked for walk-over pickup and no controls change.

**Balance (estimated, not playtested):** a soldier has 4 HP (2 AK body hits), so about 6-12 rounds per kill with misses, against 8-15 rounds on a dropped gun. Collecting every drop roughly breaks even; soldiers spawn 16 m+ away, so collecting means pushing forward.
**Biggest risk to the fun:** you can swap without meaning to, for example giving up the AK (2 damage) for an SMG (1 damage) while running past a body. It is reversible, but if it annoys you, the fix is to swap only for stronger guns, or to require standing still.

**Screenshot:** `builds/night/t6/drops.png` (new feature, so no "before").
**Size / perf:** no new assets; one small gun model and ring per drop.
**Follow-up commit:** carried and dropped gun models are now kept loaded (my first version re-read them per spawn, bringing back a hitch), and two guns lying together now cause only one swap.
**Tests:** `tools/test_drops.gd` 16/0; soldiers 205/0, missions 447/0, enemies 89/0, weapons 225/0.

## Follow-up: map pictures

The map-selection and loading-screen pictures still showed the old hazy look, so I re-rendered them with `tools/make_thumbnails.gd`. I also fixed that tool: it was putting the player's gun in the pictures. Compare `builds/night/final/thumbs.png` (top old, bottom new).
