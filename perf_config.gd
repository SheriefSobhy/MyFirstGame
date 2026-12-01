extends RefCounted
## Performance numbers: dynamic resolution (dynamic_resolution.gd) and the
## per-quality limits used on phones. Gameplay never reads these.

## Dynamic resolution: the 3D scene's render scale (the HUD stays full
## resolution) moves between MIN and MAX per quality ([min, max]; the start
## is the quality's own scale, main.gd _apply_quality).
const DYN_RANGE := {
	0: [0.5, 0.75],   # Low (fixed 0.5 without dynamic resolution)
	1: [0.6, 1.0],    # Medium (0.6)
	2: [0.6, 1.0],    # High (0.8 on phones, 1.0 on computers)
}
## The GPU should finish a frame within this share of the frame budget
## (1000 / frame cap ms): the rest is margin for spikes and the CPU.
const DYN_HEADROOM := 0.8
## Raise the scale only while the GPU stays under this share of the budget...
const DYN_RAISE_SHARE := 0.6
## ...and not within this many seconds of lowering it (no ping-pong).
const DYN_RAISE_COOLDOWN := 4.0
## Seconds between decisions; frame times are averaged over that window.
const DYN_INTERVAL := 0.75
## Scale steps (every change reallocates the 3D buffers: keep them rare).
const DYN_STEP := 0.05
const DYN_MAX_DROP := 0.15
## Seconds after a match starts (or the quality changes) before it adjusts:
## loading frames say nothing about the scene.
const DYN_SETTLE := 3.0
## Without GPU timings (web): lower when the average frame is this much
## slower than the cap's frame time; raise (slowly) only when right at the cap.
const DYN_CPU_SLOW := 1.12

## Hit effects made while the level loads (effects/effect_pool.gd, main.gd);
## a fight that needs more makes more (they are kept for reuse).
const EFFECT_POOL := {"hole": 30, "sparks": 16, "blood": 10, "explosion": 2}
