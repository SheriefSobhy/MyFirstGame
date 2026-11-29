"""Weapon attachments (attachments_config.gd), modelled from primitives for
this project (no third-party source). build_attachments.bat runs this:

    blender -b --factory-startup --python tools/blender/build_attachments.py

Writes assets/models/attachments/attachments.glb: one object per piece,
named like attachment_visuals.gd expects, in gun space (barrel +X, up +Y in
glTF = +Z here, real metres):
  sights      red_dot, holo, x2, x4, x8: origin at the bottom centre of the
              mount (sits on the gun's rail), the sight line along +X at
              attachments_config.gd SIGHT_LINE above it
  muzzle      suppressor, compensator: origin on the bore axis at the rear
  grips       vgrip, agrip: origin at the top centre (the rail), hang down
  stock       stock_pad (butt pad: origin at its front face, goes -X),
              stock_cheek (cheek riser: origin at the bottom centre)
  magazine    mag_tab (Quickdraw pull loop: origin at the top centre)
Materials: "anodized", "polymer", "rubber", "lens", "accent" and "glass"
(the game swaps glass for its own see-through material and adds the reticle).
"""

import math
import os

import bpy
import bmesh

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "models", "attachments", "attachments.glb")

MATS = {
    "anodized": ((0.032, 0.034, 0.038), 0.55, 0.4),
    "polymer": ((0.05, 0.05, 0.052), 0.0, 0.72),
    "rubber": ((0.025, 0.025, 0.025), 0.0, 0.92),
    "lens": ((0.04, 0.09, 0.16), 0.85, 0.06),
    "accent": ((0.85, 0.32, 0.06), 0.0, 0.6),
    "glass": ((0.6, 0.85, 1.0), 0.0, 0.05),
}


def material(name):
    m = bpy.data.materials.get(name)
    if m:
        return m
    col, metal, rough = MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (*col, 1.0)
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    return m


def _finish(o, mat, bevel):
    o.data.materials.clear()
    o.data.materials.append(material(mat))
    if bevel > 0.0:
        b = o.modifiers.new("bevel", "BEVEL")
        b.width = bevel
        b.segments = 1
        b.limit_method = "ANGLE"
    return o


def box(size, center, mat="anodized", bevel=0.0012):
    """size (x along the barrel, y across, z up), centre."""
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=center)
    o = bpy.context.active_object
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    return _finish(o, mat, bevel)


def cone(r_back, r_front, x0, length, y=0.0, z=0.0, mat="anodized", verts=20, bevel=0.0, axis="x"):
    """A (truncated) cone along +X from x0, along -Z (down) from z when axis = "z",
    or a short cylinder sideways (across the gun) centred at (x0, y, z) when axis = "y"."""
    if axis == "x":
        bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r_back, radius2=r_front, depth=length,
                                        location=(x0 + length / 2.0, y, z), rotation=(0.0, math.pi / 2.0, 0.0))
    elif axis == "y":
        bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r_back, radius2=r_front, depth=length,
                                        location=(x0, y, z), rotation=(math.pi / 2.0, 0.0, 0.0))
    else:
        bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r_front, radius2=r_back, depth=length,
                                        location=(x0, y, z - length / 2.0))
    return _finish(bpy.context.active_object, mat, bevel)


def tube(r, x0, length, wall, z, mat="anodized", verts=28):
    """A hollow tube along +X (open both ends)."""
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=length, end_fill_type="NOTHING",
                                        location=(x0 + length / 2.0, 0.0, z), rotation=(0.0, math.pi / 2.0, 0.0))
    o = bpy.context.active_object
    s = o.modifiers.new("wall", "SOLIDIFY")
    s.thickness = wall
    s.offset = -1.0
    return _finish(o, mat, 0.0)


def disc(r, x, z, mat, verts=24):
    """A flat disc facing along X (lens / glass)."""
    bpy.ops.mesh.primitive_circle_add(vertices=verts, radius=r, fill_type="NGON",
                                      location=(x, 0.0, z), rotation=(0.0, math.pi / 2.0, 0.0))
    return _finish(bpy.context.active_object, mat, 0.0)


def quad(w, h, x, z, mat):
    """A flat rectangle facing along X (w across, h up)."""
    bpy.ops.mesh.primitive_plane_add(size=1.0, location=(x, 0.0, z), rotation=(0.0, math.pi / 2.0, 0.0))
    o = bpy.context.active_object
    o.scale = (h, w, 1.0)
    bpy.ops.object.transform_apply(scale=True)
    return _finish(o, mat, 0.0)


def prism(profile, width, mat="polymer", bevel=0.0015):
    """A profile in the XZ plane [(x, z), ...] extruded `width` across (Y)."""
    bm = bmesh.new()
    front = [bm.verts.new((x, -width / 2.0, z)) for x, z in profile]
    back = [bm.verts.new((x, width / 2.0, z)) for x, z in profile]
    bm.faces.new(front)
    bm.faces.new(list(reversed(back)))
    n = len(profile)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([front[j], front[i], back[i], back[j]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("prism")
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new("prism", me)
    bpy.context.collection.objects.link(o)
    return _finish(o, mat, bevel)


def join(objs, name):
    for o in objs:
        bpy.context.view_layer.objects.active = o
        for m in list(o.modifiers):
            bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.active_object
    o.name = name
    o.data.name = name
    try:
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35))
    except Exception:
        bpy.ops.object.shade_smooth()
    return o


def rail_clamp(length, top, width=0.024):
    """The mount every sight sits on: a low clamp with a cross bolt."""
    return [
        box((length, width, top), (0.0, 0.0, top / 2.0)),
        box((0.007, width + 0.008, 0.007), (-length * 0.25, 0.0, top * 0.45), bevel=0.0015),
    ]


# --- Sights (sight line heights: attachments_config.gd SIGHT_LINE) ------------------

def red_dot():
    z = 0.024
    o = rail_clamp(0.03, 0.01)
    o.append(box((0.024, 0.016, 0.006), (0.0, 0.0, 0.012)))
    o.append(tube(0.0135, -0.016, 0.03, 0.0028, z))
    o.append(cone(0.0055, 0.0055, 0.0, 0.008, y=-0.0155, z=z, verts=14, axis="y"))   # windage turret (right)
    o.append(cone(0.006, 0.006, -0.004, 0.006, z=z + 0.0175, verts=14, axis="z"))  # elevation turret
    body = join(o, "red_dot")
    glass = disc(0.0108, 0.011, z, "glass")
    glass.name = "red_dot_glass"
    return body, glass


def holo():
    z = 0.027
    o = rail_clamp(0.06, 0.008, 0.028)
    o.append(box((0.07, 0.03, 0.012), (-0.004, 0.0, 0.012)))            # battery body
    o.append(box((0.008, 0.004, 0.032), (0.004, -0.0165, 0.032)))         # hood: right post
    o.append(box((0.008, 0.004, 0.032), (0.004, 0.0165, 0.032)))          # left post
    o.append(box((0.05, 0.004, 0.004), (0.0, -0.0165, 0.046)))            # side rails of the hood
    o.append(box((0.05, 0.004, 0.004), (0.0, 0.0165, 0.046)))
    o.append(box((0.008, 0.037, 0.005), (0.004, 0.0, 0.0475)))            # top bar
    o.append(box((0.008, 0.037, 0.005), (-0.02, 0.0, 0.0475)))            # rear top bar
    o.append(box((0.008, 0.004, 0.032), (-0.02, -0.0165, 0.032)))
    o.append(box((0.008, 0.004, 0.032), (-0.02, 0.0165, 0.032)))
    o.append(box((0.006, 0.012, 0.005), (-0.036, 0.0, 0.016), mat="rubber"))  # buttons
    body = join(o, "holo")
    glass = quad(0.029, 0.03, 0.004, z + 0.002, "glass")
    glass.name = "holo_glass"
    return body, glass


def scope(name, line, length, tube_r, eye_r, obj_r, bell, rings, turrets=True, acog=False):
    """A magnified optic on a mount: tube, eyepiece (rear) and objective bell (front)."""
    o = []
    if acog:
        # One-piece housing (ACOG-like) on a low mount.
        o += rail_clamp(0.06, 0.012, 0.026)
        o.append(box((0.07, 0.024, line - 0.012), (0.0, 0.0, 0.012 + (line - 0.012) / 2.0 - 0.004)))
        o.append(cone(eye_r, tube_r, -length / 2.0, 0.035, z=line))
        o.append(cone(tube_r, tube_r, -length / 2.0 + 0.035, length - 0.035 - bell, z=line))
        o.append(cone(tube_r, obj_r, length / 2.0 - bell, bell * 0.5, z=line))
        o.append(cone(obj_r, obj_r, length / 2.0 - bell * 0.5, bell * 0.5, z=line))
        o.append(box((0.05, 0.008, 0.008), (0.01, 0.0, line + tube_r + 0.003), mat="accent", bevel=0.001))
    else:
        for rx in rings:
            o.append(box((0.016, 0.024, line), (rx, 0.0, line / 2.0)))       # ring base
            o.append(tube(tube_r + 0.004, rx - 0.008, 0.016, 0.004, line, verts=20))  # the ring
        o.append(box((abs(rings[-1] - rings[0]) + 0.03, 0.022, 0.008), ((rings[0] + rings[-1]) / 2.0, 0.0, 0.004)))
        eye_len = 0.045 if length > 0.15 else 0.025
        o.append(cone(eye_r, eye_r, -length / 2.0, eye_len * 0.6, z=line))
        o.append(cone(eye_r, tube_r, -length / 2.0 + eye_len * 0.6, eye_len * 0.4, z=line))
        o.append(cone(tube_r, tube_r, -length / 2.0 + eye_len, length - eye_len - bell, z=line))
        o.append(cone(tube_r, obj_r, length / 2.0 - bell, bell * 0.45, z=line))
        o.append(cone(obj_r, obj_r, length / 2.0 - bell * 0.55, bell * 0.55, z=line))
        if turrets:
            mid = (rings[0] + rings[-1]) / 2.0
            o.append(cone(0.0085, 0.0085, mid, 0.012, z=line + tube_r + 0.012, axis="z", verts=16))
            o.append(cone(0.0085, 0.0085, mid, 0.012, y=-tube_r - 0.006, z=line, verts=16, axis="y"))
    body = join(o, name)
    lens_back = disc(eye_r * 0.82, -length / 2.0 - 0.0005, line, "lens")
    lens_front = disc(obj_r * 0.86, length / 2.0 + 0.0005, line, "lens")
    lenses = join([lens_back, lens_front], name + "_lens")
    return body, lenses


# --- Muzzle, grips, stock, magazine ------------------------------------------------

def suppressor():
    o = [cone(0.0125, 0.0125, 0.0, 0.016)]                  # thread collar
    o.append(cone(0.0125, 0.017, 0.016, 0.006))
    o.append(cone(0.017, 0.017, 0.022, 0.124, verts=28))
    o.append(cone(0.017, 0.0135, 0.146, 0.009))
    o.append(cone(0.0049, 0.0049, 0.152, 0.004, mat="rubber"))  # the bore at the front
    return join(o, "suppressor")


def compensator():
    o = [cone(0.0105, 0.0105, 0.0, 0.012, verts=6)]
    for i in range(3):
        x = 0.012 + i * 0.012
        o.append(cone(0.0115, 0.0115, x, 0.007, verts=6))
        o.append(box((0.005, 0.016, 0.004), (x + 0.0095, 0.0, 0.0095), mat="rubber", bevel=0.0))  # port
    o.append(cone(0.0115, 0.0095, 0.048, 0.006, verts=6))
    return join(o, "compensator")


def vgrip():
    o = [box((0.042, 0.024, 0.009), (0.0, 0.0, -0.0045))]
    o.append(cone(0.0135, 0.0128, 0.0, 0.07, z=-0.009, axis="z", mat="polymer", verts=20))
    for i in range(5):
        o.append(cone(0.0141, 0.0141, 0.0, 0.004, z=-0.022 - i * 0.011, axis="z", mat="rubber", verts=20))
    o.append(cone(0.0142, 0.0142, 0.0, 0.006, z=-0.079, axis="z", verts=20))
    return join(o, "vgrip")


def agrip():
    o = [box((0.08, 0.024, 0.008), (0.0, 0.0, -0.004))]
    o.append(prism([(0.04, -0.008), (-0.04, -0.008), (-0.042, -0.046), (-0.03, -0.05), (0.04, -0.016)], 0.022))
    return join(o, "agrip")


def stock_parts():
    pad = join([box((0.014, 0.042, 0.12), (-0.007, 0.0, 0.0), mat="rubber", bevel=0.003)], "stock_pad")
    cheek = join([box((0.12, 0.03, 0.02), (0.0, 0.0, 0.01), mat="polymer", bevel=0.005),
                  box((0.02, 0.034, 0.008), (0.035, 0.0, 0.004), mat="anodized"),
                  box((0.02, 0.034, 0.008), (-0.035, 0.0, 0.004), mat="anodized")], "stock_cheek")
    return pad, cheek


def mag_tab():
    o = [box((0.006, 0.026, 0.004), (0.0, 0.0, -0.002), mat="accent", bevel=0.0)]
    o.append(box((0.005, 0.004, 0.026), (0.0, -0.011, -0.015), mat="accent", bevel=0.0))
    o.append(box((0.005, 0.004, 0.026), (0.0, 0.011, -0.015), mat="accent", bevel=0.0))
    o.append(box((0.006, 0.026, 0.006), (0.0, 0.0, -0.029), mat="accent", bevel=0.0015))
    return join(o, "mag_tab")


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    red_dot()
    holo()
    scope("x2", 0.032, 0.09, 0.0125, 0.0155, 0.0155, 0.02, [-0.018, 0.018], turrets=False)
    scope("x4", 0.034, 0.13, 0.014, 0.0165, 0.021, 0.04, [], acog=True)
    scope("x8", 0.042, 0.28, 0.0127, 0.019, 0.025, 0.07, [-0.045, 0.04])
    suppressor()
    compensator()
    vgrip()
    agrip()
    stock_parts()
    mag_tab()
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    for o in bpy.data.objects:
        o.select_set(True)
        for m in list(o.modifiers):
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_apply(modifier=m.name)
    # Every mesh in gun space round the piece's own origin (the game reads the
    # meshes, not the nodes).
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=False, export_yup=True,
                              export_apply=True, export_animations=False)
    tris = sum(len(p.vertices) - 2 for o in bpy.data.objects for p in o.data.polygons)
    for o in bpy.data.objects:
        print("  %-14s %5d tris" % (o.name, sum(len(p.vertices) - 2 for p in o.data.polygons)))
    print("ATTACHMENTS %d objects, %d tris -> %s" % (len(bpy.data.objects), tris, OUT))


main()
