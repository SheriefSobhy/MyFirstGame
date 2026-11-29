extends SceneTree
## The HUD's weapon icons: a white side silhouette of every gun, rendered
## from its model (needs a window):
##   godot --path . --script res://tools/make_weapon_icons.gd
## Writes ui/weapon_icons/<view_model>.png (all at the same scale, so a
## pistol icon is smaller than a rifle's).

const Weapons := preload("res://weapon_stats.gd")
const WeaponModel := preload("res://weapon_model.gd")
const OUT := "res://ui/weapon_icons/"
const SIZE := Vector2i(256, 96)
const METRES := 1.2          # width of the picture


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var vp := SubViewport.new()
	vp.size = SIZE * 2
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.size = METRES
	cam.position = Vector3(0, 0, 3)
	vp.add_child(cam)
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for w: Dictionary in Weapons.LIST:
		var gun: Node3D = load("res://assets/models/guns/%s_high.glb" % w.view_model).instantiate()
		vp.add_child(gun)
		for mi: MeshInstance3D in gun.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = white
		var box: AABB = WeaponModel.measure(gun).aabb
		gun.position = -Vector3(box.get_center().x, box.get_center().y, 0)
		for i in 4:
			await process_frame
		var img := vp.get_texture().get_image()
		img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
		img.save_png(OUT + "%s.png" % w.view_model)
		print("icon ", w.view_model, " ", box.size)
		gun.queue_free()
		await process_frame
	quit()
