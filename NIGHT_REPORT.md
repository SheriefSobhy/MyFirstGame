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
