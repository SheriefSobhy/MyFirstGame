extends Node3D
## The scope attachments' aimed view (2x / 4x / 8x), PUBG Mobile style, in
## one camera (no second scene render): the whole view zooms, the scope and
## gun are drawn at their normal size (player.gd scales the view model like a
## second projection), and two quads just past the camera's near plane do
## the rest, in the transparent pass:
##  - outside the lens (priority 99): High blurs the world round the scope
##    (lens_outside.gdshader, one screen copy), Low / Medium darken it with a
##    soft vignette (lens_vignette.gdshader);
##  - the lens (priority 100, lens_view.gdshader): writes depth inside the
##    lens circle, darkens its edge and draws the reticle on the screen centre.
## While it is on, every material of the first-person view model (gun,
## attachments, arms) is swapped for a transparent-pass copy at priority 101
## (alpha blend, depth written, alpha 1: looks opaque), so it is drawn after
## the lens and nothing of it shows inside the lens. player.gd shows it and
## sets the lens circle every frame (the scope's eyepiece, on the screen).

const LENS_SHADER := preload("res://effects/lens_view.gdshader")
const BLUR_SHADER := preload("res://effects/lens_outside.gdshader")
const VIGNETTE_SHADER := preload("res://effects/lens_vignette.gdshader")
const AttCfg := preload("res://attachments_config.gd")
const PRIORITY_OUTSIDE := 99
const PRIORITY_LENS := 100
const PRIORITY_MODEL := 101
## lens_view.gdshader `reticle` per scope.
const RETICLES := {"x2": 1, "x4": 2, "x8": 3}

var lens: MeshInstance3D
var outside: MeshInstance3D
var active := false
var _lens_mat: ShaderMaterial
var _blur_mat: ShaderMaterial
var _vignette_mat: ShaderMaterial
var _swapped: Array = []    # [mesh, surface, its own override] while on
var _copies := {}           # material -> its transparent-pass copy


func _ready() -> void:
	_lens_mat = _material(LENS_SHADER, PRIORITY_LENS)
	_lens_mat.set_shader_parameter("edge", AttCfg.LENS_EDGE)
	_lens_mat.set_shader_parameter("red", AttCfg.RETICLE_RED)
	_lens_mat.set_shader_parameter("green", AttCfg.RETICLE_GREEN)
	_blur_mat = _material(BLUR_SHADER, PRIORITY_OUTSIDE)
	_blur_mat.set_shader_parameter("blur_px", AttCfg.LENS_BLUR_PX)
	_blur_mat.set_shader_parameter("dark", AttCfg.LENS_BLUR_DARK)
	_vignette_mat = _material(VIGNETTE_SHADER, PRIORITY_OUTSIDE)
	_vignette_mat.set_shader_parameter("vignette", AttCfg.LENS_VIGNETTE)
	lens = _quad("Lens", _lens_mat)
	outside = _quad("OutsideLens", _vignette_mat)


static func _material(shader: Shader, priority: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.render_priority = priority
	return m


func _quad(node_name: String, mat: Material) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2(2.0, 2.0)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = q
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))  # never culled
	mi.visible = false
	add_child(mi)
	return mi


## High: the blur outside the lens; otherwise the vignette.
func set_blur(on: bool) -> void:
	var m: Material = _blur_mat if on else _vignette_mat
	if outside.material_override != m:
		outside.material_override = m


func uses_blur() -> bool:
	return outside.material_override == _blur_mat


## On / off for scope `id` ("x2", "x4", "x8"); `model` = the view model whose
## materials move behind the lens.
func set_active(on: bool, model: Node3D, id := "") -> void:
	if on:
		_lens_mat.set_shader_parameter("reticle", RETICLES.get(id, 1))
	if on == active:
		return
	active = on
	lens.visible = on
	outside.visible = on
	_swap(model, on)


## The lens circle: centre (screen UV), radius (share of the screen height),
## `strength` 0..1 (fades in while aiming in), `depth` (m past the camera).
func update(center: Vector2, radius: float, strength: float, depth: float) -> void:
	for m: ShaderMaterial in [_lens_mat, _blur_mat, _vignette_mat]:
		m.set_shader_parameter("center", center)
		m.set_shader_parameter("radius", radius)
		m.set_shader_parameter("depth", depth)
	_lens_mat.set_shader_parameter("strength", strength)
	_blur_mat.set_shader_parameter("strength", strength)
	_vignette_mat.set_shader_parameter("strength", strength)


## The materials of `model` (gun, attachments, arms) as transparent-pass
## copies (on) or back to their own (off).
func _swap(model: Node3D, on: bool) -> void:
	if not on:
		for e: Array in _swapped:
			var mi: MeshInstance3D = e[0]
			if not is_instance_valid(mi):
				continue
			if e[1] < 0:
				mi.visible = true   # a scope's glass
			elif e[1] < mi.get_surface_override_material_count():
				mi.set_surface_override_material(e[1], e[2])
		_swapped.clear()
		return
	if model == null:
		return
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.material_override != null:
			# The scope's glass would tint the lens; the muzzle flash stays.
			if mi.visible and String(mi.name).ends_with("_glass"):
				mi.visible = false
				_swapped.append([mi, -1, null])
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m == null or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			_swapped.append([mi, s, mi.get_surface_override_material(s)])
			mi.set_surface_override_material(s, behind_lens(m))


## The transparent-pass copy of `m` (cached).
func behind_lens(m: BaseMaterial3D) -> BaseMaterial3D:
	if not _copies.has(m):
		var c := m.duplicate() as BaseMaterial3D
		c.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		c.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		c.render_priority = PRIORITY_MODEL
		_copies[m] = c
	return _copies[m]
