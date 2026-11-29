extends SceneTree
## The HUD's attachment icons (ui/weapon_panel.gd): a white side silhouette
## of every attachment (attachments_config.gd), rendered from its model
## (attachment_visuals.gd piece(); needs a window):
##   godot --path . --script res://tools/make_attachment_icons.gd
## Writes ui/attachment_icons/<id>.png, each filling its picture.

const Cfg := preload("res://attachments_config.gd")
const Visuals := preload("res://attachment_visuals.gd")
const OUT := "res://ui/attachment_icons/"
const SIZE := Vector2i(48, 32)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var vp := SubViewport.new()
	vp.size = SIZE * 4
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.position = Vector3(0, 0, 3)
	vp.add_child(cam)
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for id: String in Cfg.LIST:
		var piece := Visuals.piece(id)
		vp.add_child(piece)
		var box := AABB()
		var first := true
		for mi: MeshInstance3D in piece.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = white
			if mi.name.ends_with("_glass") or mi.name.ends_with("reticle"):
				mi.visible = false
			var b: AABB = mi.transform * mi.mesh.get_aabb()
			var p := mi.get_parent() as Node3D
			while p != piece and p != null:
				b = p.transform * b
				p = p.get_parent() as Node3D
			box = b if first else box.merge(b)
			first = false
		# Fill the picture (with a margin), whichever way is longer.
		var aspect := float(SIZE.x) / SIZE.y
		cam.size = maxf(box.size.x, box.size.y * aspect) * 1.12
		cam.position = Vector3(box.get_center().x, box.get_center().y, 3)
		for i in 4:
			await process_frame
		var img := vp.get_texture().get_image()
		img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
		img.save_png(OUT + "%s.png" % id)
		print("icon ", id, " ", box.size)
		piece.queue_free()
		await process_frame
	quit()
