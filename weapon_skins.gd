extends RefCounted
## Weapon skins (progression_config.gd SKINS): recolours a gun model's
## materials. Each surface keeps its light and dark parts, just shifted
## towards the skin's colour; Camo adds a generated blotchy texture.
## player.gd puts the equipped skin on each first-person model.

const Config := preload("res://progression_config.gd")
const CAMO_COLORS := [Color(0.16, 0.2, 0.11), Color(0.36, 0.4, 0.22), Color(0.45, 0.36, 0.24), Color(0.08, 0.08, 0.07)]

static var _camo: Texture2D
static var _means := {}   # albedo texture -> its average linear brightness
## The baked guns' material (tools/blender/gun_bake.py names it).
const BAKED := "gun"
## A skin's colour on a baked gun: this much of its brightness.
const BAKED_SHADE := 0.62


## Puts skin `skin_id` on every mesh under `model` ("standard" = no change).
static func apply(model: Node, skin_id: String) -> void:
	var skin: Dictionary = Config.SKINS.get(skin_id, Config.SKINS.standard)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			# Back to the model's own material first, so skins don't stack.
			mi.set_surface_override_material(s, null)
			if skin.mix > 0.0 or skin.pattern != "":
				mi.set_surface_override_material(s, skinned(mi.get_active_material(s), skin))


## A copy of `source` in the skin's colours.
static func skinned(source: Material, skin: Dictionary) -> Material:
	var mat: StandardMaterial3D
	if source is StandardMaterial3D:
		mat = source.duplicate()
	else:
		mat = StandardMaterial3D.new()
	var base: Color = mat.albedo_color
	var shade := clampf(0.45 + base.get_luminance() * 1.1, 0.35, 1.4)
	var target: Color = skin.color * shade
	target.a = base.a
	mat.albedo_color = base.lerp(target, skin.mix)
	# A baked gun has its colours in a dark texture: tinting that would hardly
	# show, so the tint is scaled up by the texture's own average (the grain and
	# wear stay). The skin's metal / rough values replace the maps.
	if mat.resource_name == BAKED and mat.albedo_texture != null:
		var want := Color(skin.color.r * BAKED_SHADE, skin.color.g * BAKED_SHADE, skin.color.b * BAKED_SHADE).srgb_to_linear()
		var mean := _mean_of(mat.albedo_texture)
		var lifted := Color(want.r / mean, want.g / mean, want.b / mean).linear_to_srgb()
		mat.albedo_color = Color.WHITE.lerp(lifted, skin.mix)
		if skin.metallic >= 0.0:
			mat.metallic_texture = null
		if skin.roughness >= 0.0:
			mat.roughness_texture = null
	if skin.metallic >= 0.0:
		mat.metallic = skin.metallic
	if skin.roughness >= 0.0:
		mat.roughness = skin.roughness
	if skin.pattern == "camo":
		mat.albedo_texture = camo_texture()
		mat.albedo_color = Color(shade, shade, shade, base.a).lerp(Color.WHITE, 0.3)
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3.ONE * 2.5
	return mat


# Average linear brightness of a texture (its unused black parts left out).
static func _mean_of(tex: Texture2D) -> float:
	if not _means.has(tex):
		var sum := 0.0
		var n := 0
		var img := tex.get_image()
		if img != null and (not img.is_compressed() or img.decompress() == OK):
			img.resize(48, 48, Image.INTERPOLATE_BILINEAR)
			for y in 48:
				for x in 48:
					var l := img.get_pixel(x, y).srgb_to_linear().get_luminance()
					if l > 0.004:
						sum += l
						n += 1
		_means[tex] = maxf(sum / n, 0.01) if n > 0 else 0.05
	return _means[tex]


## 128x128 four-colour camouflage, made once.
static func camo_texture() -> Texture2D:
	if _camo:
		return _camo
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.035
	noise.fractal_octaves = 2
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var i := clampi(int((noise.get_noise_2d(x, y) + 0.5) * 4.0), 0, 3)
			img.set_pixel(x, y, CAMO_COLORS[i])
	img.generate_mipmaps()
	_camo = ImageTexture.create_from_image(img)
	return _camo
