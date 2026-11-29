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
    "anodized": ((0.05, 0.053, 0.058), 0.25, 0.5),
    "polymer": ((0.07, 0.07, 0.073), 0.0, 0.65),
    "rubber": ((0.026, 0.026, 0.027), 0.0, 0.9),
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


# --- Sights (sight line heights: attachments_config.gd SIGHT_LINE; the rear
# frame / eyepiece sizes the aimed view is laid out from: SIGHT_VIEW) ---------------
# Seen from the eye while aiming (PUBG Mobile look): the reflex sights' rear
# frame and the scopes' eyepiece are what the game sizes on the screen. The
# scopes are hollow (lathe profiles), so nothing closes the line of sight.

def rrect(hw, hh, r, n=5):
    """A rounded rectangle round the origin, [(y, z), ...] (hw = hh = r: a circle)."""
    pts = []
    for cy, cz, a0 in [(hw - r, hh - r, 0.0), (-hw + r, hh - r, 90.0), (-hw + r, -hh + r, 180.0), (hw - r, -hh + r, 270.0)]:
        for i in range(n + 1):
            a = math.radians(a0 + 90.0 * i / n)
            pts.append((cy + r * math.cos(a), cz + r * math.sin(a)))
    return pts


def _mesh_object(bm, name, mat, bevel=0.0):
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return _finish(o, mat, bevel)


def frame(outer, inner, x0, x1, z, mat="anodized", n=5, inner_front=None):
    """A ring round the sight line from x0 to x1 (outer / inner: (half-width,
    half-height, corner radius); inner_front: a wider front opening, so its
    inside isn't a tunnel seen from the eye): a reflex sight's window frame."""
    bm = bmesh.new()
    o, i = rrect(*outer, n), rrect(*inner, n)
    i_f = rrect(*inner_front, n) if inner_front else i
    loop = lambda pts, x: [bm.verts.new((x, y, z + dz)) for y, dz in pts]
    o0, o1, i0, i1 = loop(o, x0), loop(o, x1), loop(i, x0), loop(i_f, x1)
    m = len(o)
    for k in range(m):
        j = (k + 1) % m
        bm.faces.new([o0[k], o0[j], o1[j], o1[k]])
        bm.faces.new([i0[k], i1[k], i1[j], i0[j]])
        bm.faces.new([o0[k], i0[k], i0[j], o0[j]])
        bm.faces.new([o1[k], o1[j], i1[j], i1[k]])
    return _mesh_object(bm, "frame", mat)


def plate(pts, x, z, mat="glass"):
    """A flat polygon [(y, z), ...] across the sight line at x (glass)."""
    bm = bmesh.new()
    bm.faces.new([bm.verts.new((x, y, z + dz)) for y, dz in pts])
    return _mesh_object(bm, "plate", mat)


def lathe(poly, z, mat="anodized", segs=36):
    """A closed (x, r) profile spun round the sight line (along X, at height z):
    hollow scope bodies, eyecups."""
    bm = bmesh.new()
    rings = []
    for s in range(segs):
        a = 2.0 * math.pi * s / segs
        rings.append([bm.verts.new((x, r * math.cos(a), z + r * math.sin(a))) for x, r in poly])
    n = len(poly)
    for s in range(segs):
        t = (s + 1) % segs
        for k in range(n):
            j = (k + 1) % n
            bm.faces.new([rings[s][k], rings[s][j], rings[t][j], rings[t][k]])
    return _mesh_object(bm, "lathe", mat)


def flip_cap(x, z, r, angle, mat="polymer"):
    """A flip-up lens cover hinged at the top of the rim at x, opened by `angle`
    (rad, about +Y: negative = it swings up and forward)."""
    import mathutils
    o = cone(r, r, x - 0.0015, 0.003, z=z, mat=mat, verts=24)
    tab = box((0.003, 0.008, 0.006), (x, 0.0, z - r - 0.002), mat=mat, bevel=0.0)
    cap = join([o, tab], "cap")
    bpy.ops.object.select_all(action="DESELECT")
    cap.select_set(True)
    bpy.context.view_layer.objects.active = cap
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    rot =mathutils.Matrix.Translation((x, 0.0, z + r)) @ mathutils.Matrix.Rotation(angle, 4, "Y") \
        @ mathutils.Matrix.Translation((-x, 0.0, -z - r))
    cap.data.transform(rot)
    hinge = cone(0.0025, 0.0025, x, 0.012, z=z + r + 0.0008, verts=10, axis="y")
    return [cap, hinge]


def red_dot():
    """Small reflex sight: a thin rounded frame on a low mount."""
    z = 0.026
    o = rail_clamp(0.03, 0.008, 0.022)
    o.append(box((0.026, 0.02, 0.006), (0.003, 0.0, 0.011)))                     # riser block
    o.append(frame((0.0155, 0.0135, 0.0065), (0.0137, 0.0117, 0.0048), -0.006, 0.010, z))
    o.append(box((0.012, 0.004, 0.008), (0.002, -0.0145, 0.016)))                # turret housing (right)
    o.append(cone(0.0035, 0.0035, 0.002, 0.004, y=-0.0175, z=0.016, verts=14, axis="y"))
    o.append(cone(0.0045, 0.0045, 0.0, 0.004, y=0.0125, z=0.011, verts=14, axis="y", mat="polymer"))  # battery cap
    body = join(o, "red_dot")
    glass = plate(rrect(0.0137, 0.0117, 0.0048), 0.006, z)
    glass.name = "red_dot_glass"
    return body, glass


def holo():
    """EOTech-style holographic sight: a big boxy hood over a battery body with
    its buttons at the back."""
    z = 0.03
    o = rail_clamp(0.05, 0.006, 0.024)
    o.append(box((0.05, 0.027, 0.011), (0.003, 0.0, 0.0115), bevel=0.002))      # body
    # The hood: thick sides, its window flaring a little towards the front.
    o.append(frame((0.0173, 0.0148, 0.0035), (0.0125, 0.0105, 0.002), -0.012, 0.006, z,
                   inner_front=(0.0148, 0.0122, 0.0025)))
    o.append(frame((0.0168, 0.0143, 0.003), (0.0158, 0.0128, 0.0025), 0.006, 0.022, z))  # front of the hood
    for y in (-0.0075, 0.0075):
        o.append(box((0.007, 0.009, 0.003), (-0.016, y, 0.0185), mat="rubber", bevel=0.001))  # buttons
    o.append(box((0.01, 0.006, 0.006), (0.012, -0.0165, 0.012), bevel=0.001))   # side knob
    body = join(o, "holo")
    glass = plate(rrect(0.0148, 0.0122, 0.0025), 0.005, z)
    glass.name = "holo_glass"
    return body, glass


def rings_on(xs, tube_r, line):
    o = []
    for rx in xs:
        o.append(box((0.014, 0.024, line - tube_r + 0.002), (rx, 0.0, (line - tube_r + 0.002) / 2.0)))  # ring base
        o.append(tube(tube_r + 0.004, rx - 0.007, 0.014, 0.004, line, verts=24))  # the ring
    o.append(box((abs(xs[-1] - xs[0]) + 0.028, 0.022, 0.008), ((xs[0] + xs[-1]) / 2.0, 0.0, 0.004)))
    return o


def x2():
    """2x: a short tube with flip-up lens covers."""
    z = 0.034
    o = [lathe([(-0.047, 0.0155), (-0.047, 0.0185), (-0.027, 0.0185), (-0.022, 0.0142), (0.025, 0.0142),
                (0.032, 0.0185), (0.05, 0.0185), (0.05, 0.0165), (0.034, 0.0165), (0.027, 0.0122),
                (-0.024, 0.0122), (-0.029, 0.0155)], z)]
    o.append(lathe([(-0.047, 0.0157), (-0.05, 0.0172), (-0.05, 0.019), (-0.0485, 0.0198), (-0.045, 0.0198),
                    (-0.045, 0.0157)], z, mat="rubber"))
    o += rings_on([-0.014, 0.016], 0.0142, z)
    o += flip_cap(-0.051, z, 0.0195, -math.radians(115))
    o += flip_cap(0.051, z, 0.0185, -math.radians(105))
    body = join(o, "x2")
    glass = plate(rrect(0.0165, 0.0165, 0.0165, 6), 0.048, z)
    glass.name = "x2_glass"
    return body, glass


def x4():
    """4x (ACOG-like): a big eyepiece bell and housing, low mount."""
    z = 0.036
    o = rail_clamp(0.06, 0.012, 0.026)
    o.append(lathe([(-0.062, 0.0196), (-0.062, 0.031), (-0.058, 0.033), (-0.044, 0.033), (-0.036, 0.024),
                    (-0.03, 0.0185), (0.045, 0.0185), (0.052, 0.025), (0.072, 0.025), (0.072, 0.022),
                    (0.05, 0.022), (0.044, 0.0155), (-0.028, 0.0155), (-0.04, 0.0196)], z))
    # Eyecup: its rear face slopes, with a rib, so it catches the light.
    o.append(lathe([(-0.061, 0.0198), (-0.066, 0.0235), (-0.066, 0.0262), (-0.0648, 0.0272), (-0.066, 0.0285),
                    (-0.066, 0.031), (-0.0642, 0.0328), (-0.06, 0.0328), (-0.058, 0.0198)], z, mat="rubber"))
    o.append(box((0.1, 0.012, 0.016), (-0.008, 0.0, z + 0.04), bevel=0.003))         # top fin (backup sight)
    o.append(box((0.07, 0.004, 0.004), (-0.004, 0.0, z + 0.0495), mat="accent", bevel=0.001))
    o.append(box((0.07, 0.042, 0.026), (0.008, 0.0, z - 0.008), bevel=0.004))      # housing
    o.append(box((0.05, 0.03, 0.012), (0.008, 0.0, 0.016), bevel=0.002))           # neck to the mount
    o.append(box((0.05, 0.008, 0.005), (0.008, 0.0, z + 0.0075), mat="accent", bevel=0.001))  # fibre optic
    o.append(cone(0.007, 0.007, 0.01, 0.01, y=-0.024, z=z - 0.004, verts=16, axis="y"))       # windage cap
    o.append(cone(0.007, 0.007, 0.01, 0.01, z=z + 0.016, verts=16, axis="z"))                 # elevation cap
    body = join(o, "x4")
    glass = plate(rrect(0.022, 0.022, 0.022, 6), 0.07, z)
    glass.name = "x4_glass"
    return body, glass


def x8():
    """8x (Sniper only): a long tube, big eyepiece and objective, turrets."""
    z = 0.044
    o = [lathe([(-0.15, 0.0211), (-0.15, 0.0275), (-0.142, 0.0285), (-0.11, 0.0285), (-0.098, 0.016),
                (0.06, 0.016), (0.09, 0.0265), (0.15, 0.0265), (0.15, 0.0235), (0.09, 0.0235), (0.06, 0.013),
                (-0.096, 0.013), (-0.11, 0.0211)], z)]
    o.append(lathe([(-0.149, 0.0212), (-0.154, 0.0245), (-0.154, 0.0272), (-0.1525, 0.029), (-0.149, 0.029),
                    (-0.147, 0.0212)], z, mat="rubber"))
    o += rings_on([-0.06, 0.035], 0.016, z)
    o.append(cone(0.0095, 0.0095, -0.012, 0.014, z=z + 0.016 + 0.014, axis="z", verts=20))   # elevation turret
    o.append(cone(0.0095, 0.0095, -0.012, 0.014, y=-0.016 - 0.007, z=z, verts=20, axis="y"))  # windage
    o.append(cone(0.007, 0.007, -0.012, 0.01, y=0.016 + 0.005, z=z, verts=20, axis="y"))       # parallax
    body = join(o, "x8")
    glass = plate(rrect(0.0235, 0.0235, 0.0235, 6), 0.148, z)
    glass.name = "x8_glass"
    return body, glass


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
    x2()
    x4()
    x8()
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
