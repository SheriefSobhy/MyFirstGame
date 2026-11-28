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
