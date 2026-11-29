extends RefCounted
## Puts weapon attachments (attachments_config.gd) on a gun model: the
## first-person and third-person guns (weapon_view.gd) and the Armory's
## preview. The pieces come from assets/models/attachments/attachments.glb
## (tools/blender/build_attachments.py) and go where attachments_config.gd
## MOUNTS says, in gun space (+X barrel, +Y up, grip at the origin):
##  - sights on the rail (the Pistol's rides on its slide, the LMG's on its
##    feed cover); reflex sights get a see-through glass and their reticle;
##    a mounted scope hides the Sniper's own one;
##  - muzzle devices on the muzzle, foregrips under the handguard, a butt pad
##    and cheek riser on the stock;
##  - Extended Mag: the gun's magazine mesh is stretched down; Quickdraw: a
##    pull loop under it. Both ride on the magazine part (reloads).
## Everything added is named "Att_*" so clear() can take it off again.

const Cfg := preload("res://attachments_config.gd")
const SCENE := preload("res://assets/models/attachments/attachments.glb")
const PREFIX := "Att_"
## How much longer an Extended Mag looks.
const EXT_MAG_STRETCH := 1.33
const RISER_COLOR := Color(0.035, 0.037, 0.04)

static var _pieces := {}       # piece name -> Mesh (from the glb)
static var _stretched := {}    # mag mesh -> its stretched copy
static var _glass: Material
static var _reticles := {}     # "dot" / "holo" -> material
static var _riser_mat: Material
static var _sleeve: Material


## The model's parts by name (mag, slide, cover, scope...), for gun models
## that aren't a weapon_view.gd (the Armory preview).
static func parts_of(model: Node3D) -> Dictionary:
	var out := {}
	for c in model.get_children():
		if c is Node3D and c.name != "body" and not String(c.name).begins_with(PREFIX):
			out[String(c.name)] = c
	return out


## Mounts `equipped` (slot -> id) on gun `model` (stats `w`, measured muzzle
## `tip`, `parts` from the model). The model must be at rest (no reload).
## Returns {"sight_point": Vector3 (the sight line's centre, gun space) or
## null when no sight is mounted, "muzzle_ext": m the muzzle moved forward,
## "hidden": [parts hidden], "eyepiece": a scope's eyepiece centre (Node3D) or null}.
static func mount(model: Node3D, w: Dictionary, equipped: Dictionary, tip: Vector3, parts: Dictionary) -> Dictionary:
	var vm := String(w.view_model)
	var mounts: Dictionary = Cfg.MOUNTS.get(vm, {})
	var info := {"sight_point": null, "muzzle_ext": 0.0, "hidden": [], "eyepiece": null}
	for slot: String in equipped:
		var id: String = equipped[slot]
		if not Cfg.LIST.has(id) or not Cfg.fits(vm, id):
			continue
		match slot:
			"sight":
				if not mounts.has("sight"):
					continue
				var on: Node3D = parts.get(String(mounts.get("sight_on", "")), model)
				var riser: float = mounts.get("riser", 0.0)
				var base: Vector3 = mounts.sight
				var at := Transform3D(Basis(), base + Vector3(0.0, riser, 0.0))
				var node := _add(id, model, on, at)
				if riser > 0.0:
					_add_riser(node, riser)
				var line: float = Cfg.SIGHT_LINE[id]
				if Cfg.LIST[id].view == "reflex":
					_add_reticle(node, Cfg.LIST[id].reticle, line)
				info.sight_point = at * Vector3(0.0, line, 0.0)
				if Cfg.LIST[id].view == "scope":
					# The eyepiece's centre: the lens circle of the scope view.
					var eye := Node3D.new()
					eye.name = PREFIX + "eyepiece"
					eye.position = Vector3(Cfg.SIGHT_VIEW[id].at, line, 0.0)
					node.add_child(eye)
					info.eyepiece = eye
					if parts.has("scope"):
						parts.scope.visible = false
						info.hidden.append(parts.scope)
			"muzzle":
				var x: float = tip.x
				if id == "suppressor":
					x = mounts.get("suppressor_x", x)
				var s: float = mounts.get("muzzle_scale", 1.0)
				var at := Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3(x, tip.y, tip.z))
				_add(id, model, model, at)
				info.muzzle_ext = maxf(x + Cfg.MUZZLE_LENGTH[id] * s - tip.x, 0.0)
			"grip":
				if mounts.has("grip"):
					_add(id, model, model, Transform3D(Basis(), mounts.grip))
			"stock":
				if mounts.has("stock"):
					var h: float = mounts.get("stock_height", 0.12)
					_add("stock_pad", model, model, Transform3D(Basis.from_scale(Vector3(1.0, h / 0.12, 1.0)), mounts.stock))
					_add("stock_cheek", model, model, Transform3D(Basis(), mounts.cheek))
			"mag":
				var mag := parts.get("mag") as MeshInstance3D
				if mag == null:
					continue
				if id == "ext_mag":
					mag.set_meta("att_mesh", mag.mesh)
					if mounts.get("mag_plate", false):
						_extend_plate(mag)
					else:
						mag.mesh = stretched(mag.mesh)
				elif id == "quick_mag":
					var bottom := Transform3D(Basis(), _bottom_of(mag.mesh))
					_add("mag_tab", model, mag, _to_model(mag, model) * bottom)
	return info


## A stand-alone model of attachment `id`, centred on the origin (Combat
## drops, the icon renderer). Magazines are shown as a plain magazine.
static func piece(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Attachment_" + id
	match id:
		"stock":
			_add("stock_pad", root, root, Transform3D(Basis(), Vector3(-0.07, 0.0, 0.0)))
			_add("stock_cheek", root, root, Transform3D(Basis(), Vector3(0.0, 0.062, 0.0)))
		"ext_mag", "quick_mag":
			var mag := MeshInstance3D.new()
			mag.name = PREFIX + "mag"
			var box := BoxMesh.new()
			box.size = Vector3(0.06, 0.2 if id == "ext_mag" else 0.14, 0.024)
			mag.mesh = box
			mag.material_override = _sleeve_material()
			mag.rotation.z = 0.12
			root.add_child(mag)
			if id == "quick_mag":
				_add("mag_tab", root, root, Transform3D(Basis(), Vector3(0.008, -0.07, 0.0)))
		_:
			_add(id, root, root, Transform3D())
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = _to_model(mi, root) * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	for c: Node3D in root.get_children():
		c.position -= box.get_center()
	return root


## Takes every attachment off `model` again.
static func clear(model: Node3D, parts: Dictionary) -> void:
	for n in model.find_children(PREFIX + "*", "", true, false):
		n.get_parent().remove_child(n)
		n.queue_free()
	var mag := parts.get("mag") as MeshInstance3D
	if mag != null and mag.has_meta("att_mesh"):
		mag.mesh = mag.get_meta("att_mesh")
		mag.remove_meta("att_mesh")
	if parts.has("scope"):
		parts.scope.visible = true


# A piece from the glb, placed at `at` (gun space) under `parent` (the model
# or one of its parts, whose rest transform is undone).
static func _add(piece: String, model: Node3D, parent: Node3D, at: Transform3D) -> Node3D:
	var root := Node3D.new()
	root.name = PREFIX + piece
	root.transform = _to_model(parent, model).affine_inverse() * at
	parent.add_child(root)
	for p in [piece, piece + "_glass", piece + "_lens"]:
		var mesh := _mesh(p)
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = PREFIX + p
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if p.ends_with("_glass"):
			mi.material_override = glass_material()
		root.add_child(mi)
	return root


# `node`'s transform in `model`'s space (through its parents).
static func _to_model(node: Node3D, model: Node3D) -> Transform3D:
	var xf := Transform3D()
	var n := node
	while n != null and n != model:
		xf = n.transform * xf
		n = n.get_parent() as Node3D
	return xf


static func _mesh(piece: String) -> Mesh:
	if _pieces.is_empty():
		var scene := SCENE.instantiate()
		for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			_pieces[String(mi.name)] = mi.mesh
			# Little specular: seen edge-on from the eye (the scopes' eyecups
			# while aiming), Fresnel made dark rubber shine like the ground.
			for s in mi.mesh.get_surface_count():
				var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
				if m != null:
					m.metallic_specular = 0.12
		scene.free()
	return _pieces.get(piece)


static func _add_riser(sight: Node3D, height: float) -> void:
	if _riser_mat == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = RISER_COLOR
		m.metallic = 0.5
		m.roughness = 0.45
		_riser_mat = m
	var box := BoxMesh.new()
	box.size = Vector3(0.036, height, 0.022)
	var mi := MeshInstance3D.new()
	mi.name = PREFIX + "riser"
	mi.mesh = box
	mi.material_override = _riser_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, -height * 0.5, 0.0)
	sight.add_child(mi)


# The reflex sight's reticle: a small glowing quad on its sight line, facing
# the eye (red dot, or the holographic ring and dot).
static func _add_reticle(sight: Node3D, kind: String, line: float) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (0.004 if kind == "holo" else 0.0035)
	var mi := MeshInstance3D.new()
	mi.name = PREFIX + "reticle"
	mi.mesh = quad
	mi.material_override = reticle_material(kind)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, line, 0.0)
	mi.rotation.y = PI / 2.0  # faces along the barrel
	sight.add_child(mi)


static func glass_material() -> Material:
	if _glass == null:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(0.85, 0.88, 0.9, 0.025)
		_glass = m
	return _glass


## The reticle drawn on a reflex sight's glass ("dot" or "holo").
static func reticle_material(kind: String) -> Material:
	if not _reticles.has(kind):
		var size := 64 if kind == "holo" else 32
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		var c := (size - 1) * 0.5
		for y in size:
			for x in size:
				var d := Vector2(x - c, y - c).length() / c   # 0 centre .. 1 edge
				var a := 0.0
				if kind == "holo":
					a = maxf(1.0 - smoothstep(0.12, 0.22, d), 1.0 - smoothstep(0.08, 0.16, absf(d - 0.78)))
				else:
					a = (1.0 - smoothstep(0.15, 0.45, d)) + (1.0 - smoothstep(0.0, 1.0, d)) * 0.25
				img.set_pixel(x, y, Color(1.0, 0.12, 0.06, clampf(a, 0.0, 1.0)))
		img.generate_mipmaps()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_texture = ImageTexture.create_from_image(img)
		m.render_priority = 1
		_reticles[kind] = m
	return _reticles[kind]


## A copy of magazine mesh `mesh` stretched down (about its top) by EXT_MAG_STRETCH.
static func stretched(mesh: Mesh) -> Mesh:
	if _stretched.has(mesh):
		return _stretched[mesh]
	var top := mesh.get_aabb().end.y
	var k := EXT_MAG_STRETCH
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		for a in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3,
				Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
			arrays[a] = null   # (none in use; their formats would need flags)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			verts[i].y = top - (top - verts[i].y) * k
		arrays[Mesh.ARRAY_VERTEX] = verts
		if arrays[Mesh.ARRAY_NORMAL] != null:
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in normals.size():
				normals[i] = Vector3(normals[i].x, normals[i].y / k, normals[i].z).normalized()
			arrays[Mesh.ARRAY_NORMAL] = normals
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, mesh.surface_get_material(s))
	_stretched[mesh] = out
	return out


# Extended Mag on a gun whose magazine part is only its floor plate (the
# Assault Rifle): the plate drops EXT_PLATE_DROP along the magazine and a
# sleeve fills the gap.
static func _extend_plate(mag: MeshInstance3D) -> void:
	var mesh := mag.mesh
	# The plate's ends: its front- and rear-most points near the bottom (the
	# part also holds a few stray points higher up).
	var bottom := mesh.get_aabb().position.y + 0.03
	var lo := Vector3(INF, 0, 0)
	var hi := Vector3(-INF, 0, 0)
	for s in mesh.get_surface_count():
		for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			if v.y > bottom:
				continue
			if v.x < lo.x:
				lo = v
			if v.x > hi.x:
				hi = v
	var along := Vector3(hi.x - lo.x, hi.y - lo.y, 0.0).normalized()
	var down := Vector3(along.y, -along.x, 0.0)
	if down.y > 0.0:
		down = -down
	var key := [mesh, "plate"]
	if not _stretched.has(key):
		var out := ArrayMesh.new()
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			for a in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3,
					Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
				arrays[a] = null
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i in verts.size():
				verts[i] += down * Cfg.EXT_PLATE_DROP
			arrays[Mesh.ARRAY_VERTEX] = verts
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out.surface_set_material(s, mesh.surface_get_material(s))
		_stretched[key] = out
	mag.mesh = _stretched[key]
	var aabb := mesh.get_aabb()
	var box := BoxMesh.new()
	# From just inside the magazine's bottom down to the dropped plate.
	box.size = Vector3((hi - lo).length() * 0.94, Cfg.EXT_PLATE_DROP + 0.014, aabb.size.z * 0.88)
	var sleeve := MeshInstance3D.new()
	sleeve.name = PREFIX + "mag_sleeve"
	sleeve.mesh = box
	sleeve.material_override = _sleeve_material()
	sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sleeve.transform = Transform3D(Basis(along, -down, Vector3(0, 0, 1)),
			(lo + hi) * 0.5 + Vector3(0, 0, aabb.get_center().z - (lo.z + hi.z) * 0.5) + down * (Cfg.EXT_PLATE_DROP - 0.014) * 0.5)
	mag.add_child(sleeve)


static func _sleeve_material() -> Material:
	if _sleeve == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.1, 0.1, 0.1)
		m.roughness = 0.8
		_sleeve = m
	return _sleeve


# The lowest point of a magazine mesh (its own space): the pull loop hangs there.
static func _bottom_of(mesh: Mesh) -> Vector3:
	var best := Vector3(0.0, INF, 0.0)
	var aabb := mesh.get_aabb()
	for s in mesh.get_surface_count():
		for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			if v.y < best.y:
				best = v
	return Vector3(best.x, best.y, aabb.get_center().z)
