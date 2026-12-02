extends SceneTree
## Renders the minimap pictures: each map from straight above with an
## orthographic camera (north = -Z up), into ui/minimap/<id>.webp (lossy,
## RES px) and their world rectangles into ui/minimap/map_bounds.gd.
## The rectangle is the map's navmesh (where anyone can walk) plus PAD m,
## made square. Maps with a CUT height are seen from just under it (the
## warehouse roof, the yard depot's): walls taller than it get a dark cap
## so they still show.
## Needs a renderer (Godot's --headless has none, the picture would be
## empty), so it opens a window:
##   godot --path . --script res://tools/make_minimaps.gd [-- --only <id>]
## then `godot --headless --import` (or open the editor) to import them.

const Maps := preload("res://maps.gd")
const RENDER := 1280
const RES := 640
const PAD := 4.0
## Camera height (m) per map: under the roofs that would hide the inside.
const CUT := {"yard": 6.2, "warehouse": 6.2}
const HIGH := 80.0
const WALL_CAP := Color(0.16, 0.17, 0.19)
const OUTSIDE := Color(0.035, 0.04, 0.045)
## Night maps: a gamma lift after the levels so dark floors read.
const GAMMA := {"warehouse": 0.7}
const OUT_DIR := "res://ui/minimap"
const BOUNDS_PATH := "res://ui/minimap/map_bounds.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	root.get_node("Settings").quality = 2  # High: full detail, no dynamic resolution
	var args := OS.get_cmdline_user_args()
	var at := args.find("--only")
	var only: String = args[at + 1] if at >= 0 and at + 1 < args.size() else ""
	var all := _old_bounds()
	for m: Dictionary in Maps.LIST:
		if only != "" and m.id != only:
			continue
		all[m.id] = await _render(m)
	_write_bounds(all)
	quit()


func _old_bounds() -> Dictionary:
	if not FileAccess.file_exists(BOUNDS_PATH):
		return {}
	var s := GDScript.new()
	s.source_code = FileAccess.get_file_as_string(BOUNDS_PATH)
	if s.reload() != OK:
		return {}
	return (s.get("BOUNDS") as Dictionary).duplicate() if s.get("BOUNDS") is Dictionary else {}


func _render(m: Dictionary) -> Rect2:
	change_scene_to_file(m.scene)
	for i in 600:
		await process_frame
		if current_scene != null and current_scene.has_method("navmesh_ready"):
			break
	for i in 10:
		await process_frame
	var main := current_scene
	main.get_node("SpawnTimer").stop()
	main.set_process(false)
	for e in main.get_node("Enemies").get_children():
		e.queue_free()
	main.get_node("HUD").visible = false
	var player: Node3D = main.get_node("Player")
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.visible = false
	var atmo: Variant = main.get("atmosphere")
	if atmo is Node3D:
		(atmo as Node3D).visible = false  # dust, light shafts
	var env: Environment = main.environment
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	env.glow_enabled = false
	var sun: DirectionalLight3D = main.sun
	sun.directional_shadow_max_distance = 250.0

	# The playable area: every navmesh's vertices.
	var box := Rect2()
	var first := true
	for n in main.find_children("*", "NavigationRegion3D", true, false):
		var nm: NavigationMesh = (n as NavigationRegion3D).navigation_mesh
		if nm == null:
			continue
		for v in nm.get_vertices():
			var w: Vector3 = (n as Node3D).global_transform * v
			var p := Vector2(w.x, w.z)
			if first:
				box = Rect2(p, Vector2.ZERO)
				first = false
			else:
				box = box.expand(p)
	box = box.grow(PAD)
	var side := maxf(box.size.x, box.size.y)
	box = Rect2(box.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side)
	box.position = box.position.snapped(Vector2(0.01, 0.01))
	box.size = box.size.snapped(Vector2(0.01, 0.01))

	var cut: float = CUT.get(m.id, HIGH)
	if CUT.has(m.id):
		_add_wall_caps(main, cut)
	# Dark ground round the map instead of the sky.
	var under := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(600, 600)
	under.mesh = plane
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = OUTSIDE
	under.material_override = dark
	main.add_child(under)
	under.global_position = Vector3(box.get_center().x, -0.4, box.get_center().y)

	var vp := SubViewport.new()
	vp.size = Vector2i(RENDER, RENDER)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	main.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = side
	cam.near = 0.05
	cam.far = cut + 20.0
	vp.add_child(cam)
	cam.global_position = Vector3(box.get_center().x, cut, box.get_center().y)
	cam.global_rotation = Vector3(-PI * 0.5, 0.0, 0.0)  # looking down, -Z up in the picture
	cam.current = true
	for i in 90:
		await process_frame
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.resize(RES, RES, Image.INTERPOLATE_LANCZOS)
	_level(img, GAMMA.get(m.id, 1.0))
	var path := "%s/%s.webp" % [OUT_DIR, m.id]
	img.save_webp(ProjectSettings.globalize_path(path), true, 0.8)
	_write_import(path)
	print("saved %s  bounds %s" % [path, box])
	vp.queue_free()
	return box


# A dark flat cap on every box collider cut by the camera height, so walls
# (seen from above without their top) still show.
func _add_wall_caps(main: Node, cut: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = WALL_CAP
	for s in main.find_children("*", "CollisionShape3D", true, false):
		var cs := s as CollisionShape3D
		if not cs.shape is BoxShape3D or not cs.get_parent() is StaticBody3D:
			continue
		var ext: Vector3 = (cs.shape as BoxShape3D).size
		var t := cs.global_transform
		var aabb := t * AABB(-ext * 0.5, ext)
		if aabb.position.y >= cut or aabb.end.y <= cut:
			continue
		var cap := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(ext.x, 0.05, ext.z)
		cap.mesh = mesh
		cap.material_override = mat
		cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		main.add_child(cap)
		# Keep the yaw (and scale) only, at just under the cut.
		var flat := t.basis
		var yaw := atan2(flat.x.z, flat.x.x)
		cap.global_transform = Transform3D(Basis(Vector3.UP, -yaw).scaled(Vector3(flat.x.length(), 1.0, flat.z.length())),
				Vector3(t.origin.x, cut - 0.2, t.origin.z))


# Night maps come out dark: stretch so the bright end sits near white.
func _level(img: Image, gamma: float) -> void:
	var lum := PackedFloat32Array()
	var step := 7
	for y in range(0, img.get_height(), step):
		for x in range(0, img.get_width(), step):
			lum.append(img.get_pixel(x, y).get_luminance())
	lum.sort()
	var hi := lum[int(lum.size() * 0.97)]
	var gain := clampf(0.85 / maxf(hi, 0.01), 1.0, 3.5)
	if gain <= 1.02 and gamma == 1.0:
		return
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			img.set_pixel(x, y, Color(pow(minf(c.r * gain, 1.0), gamma), pow(minf(c.g * gain, 1.0), gamma),
					pow(minf(c.b * gain, 1.0), gamma)))


# Imported lossy, with mipmaps (the minimap shrinks it).
func _write_import(path: String) -> void:
	var f := FileAccess.open(ProjectSettings.globalize_path(path + ".import"), FileAccess.READ)
	if f != null:
		f.close()
		return  # keep Godot's own file (same settings, set the first time)
	var w := FileAccess.open(ProjectSettings.globalize_path(path + ".import"), FileAccess.WRITE)
	w.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n\n"
			+ "compress/mode=1\ncompress/lossy_quality=0.8\nmipmaps/generate=true\n")
	w.close()


func _write_bounds(all: Dictionary) -> void:
	var lines := ["extends RefCounted", "## Made by tools/make_minimaps.gd: the world rectangle (x, z, size) each",
			"## minimap picture (ui/minimap/<id>.webp) covers. North (-Z) is up.", "", "const BOUNDS := {"]
	var ids := all.keys()
	ids.sort()
	for id: String in ids:
		var r: Rect2 = all[id]
		lines.append("\t\"%s\": Rect2(%.2f, %.2f, %.2f, %.2f)," % [id, r.position.x, r.position.y, r.size.x, r.size.y])
	lines.append("}")
	var f := FileAccess.open(ProjectSettings.globalize_path(BOUNDS_PATH), FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("saved ", BOUNDS_PATH)
