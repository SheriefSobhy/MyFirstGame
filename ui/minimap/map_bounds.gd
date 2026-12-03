extends RefCounted
## Made by tools/make_minimaps.gd: the world rectangle (x, z, size) each
## minimap picture (ui/minimap/<id>.webp) covers. North (-Z) is up.

const BOUNDS := {
	"town": Rect2(-26.38, -26.38, 52.88, 52.88),
	"warehouse": Rect2(-19.38, -22.63, 45.38, 45.38),
	"yard": Rect2(-19.38, -31.38, 50.88, 50.88),
}
