"""PBR textures for the guns whose Sketchfab model has flat colours only
(Assault Rifle, AK Rifle, SMG). build_guns.py calls it for them.

Each face gets a surface type (steel, anodised aluminium, polymer, rubber,
wood, magazine steel, brass), by source material or by position (SURFACES).
The gun is unwrapped into one atlas and baked in Cycles from CC0 ambientCG
textures (art_source/ambientcg/, git-ignored), projected in 3D so there are
no seams:
  - colour: the surface's tone and grain, darkened in the crevices (ambient
    occlusion) and worn bright along the edges;
  - metal / roughness map (glTF: G rough, B metal), smoother where worn;
  - normal map: rounded edges (the low-poly corners catch light like a real
    chamfer) plus the material's grain.
Same sizes as the LMG: colour 1024 / 512 / 256 px, the other maps half.
"""

import math
import os

import bmesh
import bpy

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CC0 = os.path.join(ROOT, "art_source", "ambientcg")
BAKE_SIZE = 1024

# type: colour (linear; None = from the texture), metal, rough, ambientCG set,
# its projection scale (repeats per metre), grain (bump strength),
# wear: (colour, roughness, metal, amount) along the edges.
TYPES = {
    "steel": {"colour": (0.052, 0.055, 0.060), "metal": 0.82, "rough": 0.36, "tex": "Metal009", "scale": 5.0,
              "grain": 0.06, "wear": ((0.30, 0.30, 0.31), 0.26, 0.95, 0.75)},
    "alum": {"colour": (0.033, 0.035, 0.038), "metal": 0.55, "rough": 0.46, "tex": "Metal032", "scale": 4.0,
             "grain": 0.05, "wear": ((0.17, 0.17, 0.18), 0.34, 0.8, 0.6)},
    "polymer": {"colour": (0.024, 0.024, 0.025), "metal": 0.0, "rough": 0.58, "tex": "Plastic010", "scale": 9.0,
                "grain": 0.35, "wear": ((0.085, 0.083, 0.08), 0.45, 0.0, 0.45)},
    "rubber": {"colour": (0.013, 0.013, 0.013), "metal": 0.0, "rough": 0.85, "tex": "Plastic008", "scale": 14.0,
               "grain": 0.5, "wear": ((0.04, 0.04, 0.04), 0.8, 0.0, 0.2)},
    "wood": {"colour": None, "gain": (2.0, 1.45, 1.2), "metal": 0.0, "rough": 0.40, "tex": "Wood027", "scale": 2.4,
             "grain": 0.12, "wear": ((0.30, 0.14, 0.055), 0.55, 0.0, 0.5)},
    "magsteel": {"colour": (0.060, 0.057, 0.052), "metal": 0.72, "rough": 0.44, "tex": "Metal032", "scale": 6.0,
                 "grain": 0.08, "wear": ((0.24, 0.23, 0.21), 0.32, 0.9, 0.7)},
    "bright": {"colour": (0.20, 0.20, 0.21), "metal": 0.95, "rough": 0.30, "tex": "Metal009", "scale": 8.0,
               "grain": 0.05, "wear": ((0.35, 0.35, 0.36), 0.22, 1.0, 0.4)},
    "brass": {"colour": (0.56, 0.37, 0.12), "metal": 1.0, "rough": 0.32, "tex": "Metal009", "scale": 12.0,
              "grain": 0.03, "wear": ((0.7, 0.5, 0.2), 0.24, 1.0, 0.3)},
}


def surface_ak(part, material, p):
    if material in ("Material.008", "Material.007"):
        return "wood"
    if material in ("Material.003", "Material.002"):
        return "brass"
    if part == "bolt":
        return "bright"
    if material == "Material.004" and part == "mag":
        return "magsteel"
    return "steel"


def surface_rifle(part, material, p):
    x, z = p.x, p.z
    if part == "mag":
        return "magsteel"
    if x < -0.068:
        return "rubber" if x < -0.232 else "polymer"     # butt pad, stock
    if -0.05 < x < 0.055 and z < 0.04:
        return "polymer"                                   # pistol grip
    if 0.10 < x < 0.20 and z < 0.02:
        return "magsteel"                                  # the magazine's upper part
    if 0.193 < x < 0.372 and 0.075 < z < 0.16:
        return "polymer"                                   # handguard
    if x >= 0.372:
        return "steel"                                     # barrel, front sight, muzzle
    if 0.04 < x < 0.08 and 0.0 < z < 0.05:
        return "steel"                                     # trigger
    return "alum"


def surface_smg(part, material, p):
    if material in ("Material.011", "Material.010", "Material.009"):
        return "brass"
    if part == "mag":
        return "magsteel"
    if part in ("bolt", "charger"):
        return "steel"
    if material == "Material.005" and p.x < -0.15:
        return "rubber"                                    # butt pad
    if material == "Material.003":
        return "polymer"                                   # grip
    if material == "Material.002":
        return "steel"                                     # buffer tube, pins, trigger
    if material == "Material" and p.x < -0.03:
        return "polymer"                                   # stock
    if material == "Material.001" and p.x > 0.40:
        return "steel"                                     # barrel
    return "alum"


SURFACES = {"ak": surface_ak, "rifle": surface_rifle, "smg": surface_smg}


def assign(gid, objs):
    """Replaces every face's source material with its surface type's."""
    mats = {k: bpy.data.materials.new("surf_" + k) for k in TYPES}
    for o in objs:
        me = o.data
        names = [m.name for m in me.materials]
        kinds = []
        for f in me.polygons:
            centre = o.matrix_world @ f.center
            kinds.append(SURFACES[gid](o.name, names[f.material_index], centre))
        used = sorted(set(kinds))
        me.materials.clear()
        for k in used:
            me.materials.append(mats[k])
        for f, k in zip(me.polygons, kinds):
            f.material_index = used.index(k)
    return mats


def weld(objs):
    """The sources split vertices all over (which would make every triangle its
    own UV island): weld them, hard edges stay by angle."""
    for o in objs:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0001)
        bm.to_mesh(o.data)
        bm.free()
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        if o.data.has_custom_normals:
            bpy.ops.mesh.customdata_custom_splitnormals_clear()
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(38))


def unwrap(objs):
    """One atlas for all the parts."""
    weld(objs)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        for layer in list(o.data.uv_layers):
            o.data.uv_layers.remove(layer)
        o.data.uv_layers.new(name="UVMap")
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(72), island_margin=0.002)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(rotate=True, margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")


def _image(nt, tex, kind, coords, non_color):
    path = os.path.join(CC0, tex, "%s_1K-JPG_%s.jpg" % (tex, kind))
    img = bpy.data.images.load(path, check_existing=True)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    n = nt.nodes.new("ShaderNodeTexImage")
    n.image = img
    n.projection = "BOX"
    n.projection_blend = 0.25
    nt.links.new(coords, n.inputs["Vector"])
    return n.outputs["Color"]


class Graph:
    """Small helper to write node math."""

    def __init__(self, nt):
        self.nt = nt

    def math(self, op, a, b=None):
        n = self.nt.nodes.new("ShaderNodeMath")
        n.operation = op
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                self.nt.links.new(v, n.inputs[i])
        return n.outputs[0]

    def remap(self, value, a0, a1, b0, b1):
        n = self.nt.nodes.new("ShaderNodeMapRange")
        n.clamp = True
        self.nt.links.new(value, n.inputs["Value"])
        for k, v in (("From Min", a0), ("From Max", a1), ("To Min", b0), ("To Max", b1)):
            n.inputs[k].default_value = v
        return n.outputs[0]

    def mix(self, factor, a, b, blend="MIX"):
        n = self.nt.nodes.new("ShaderNodeMix")
        n.data_type = "RGBA"
        n.blend_type = blend
        for sock, v in ((n.inputs[0], factor), (n.inputs[6], a), (n.inputs[7], b)):
            if isinstance(v, (int, float)):
                sock.default_value = v
            elif isinstance(v, tuple):
                sock.default_value = (*v, 1.0)
            else:
                self.nt.links.new(v, sock)
        return n.outputs[2]

    def rgb(self, r, g, b):
        n = self.nt.nodes.new("ShaderNodeCombineColor")
        for i, v in enumerate((r, g, b)):
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                self.nt.links.new(v, n.inputs[i])
        return n.outputs[0]


def surface_nodes(mat, kind):
    """Builds the bake graph; returns the sockets for the three bake passes."""
    t = TYPES[kind]
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    g = Graph(nt)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    scale = nt.nodes.new("ShaderNodeVectorMath")
    scale.operation = "MULTIPLY"
    s = t["scale"]
    # Wood grain runs along the gun (X): stretched across it.
    scale.inputs[1].default_value = (s, s * 2.5, s * 2.5) if kind == "wood" else (s, s, s)
    nt.links.new(geo.outputs["Position"], scale.inputs[0])
    coords = scale.outputs[0]
    colour_tex = _image(nt, t["tex"], "Color", coords, False)
    rough_tex = _image(nt, t["tex"], "Roughness", coords, True)
    # Luminance of the texture around its own mean: mottling for the tones.
    lum = nt.nodes.new("ShaderNodeRGBToBW")
    nt.links.new(colour_tex, lum.inputs[0])

    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 0.018
    shade = g.remap(ao.outputs["AO"], 0.35, 1.0, 0.45, 1.0)

    # Edges: where a rounded normal differs from the face's own.
    bevel = nt.nodes.new("ShaderNodeBevel")
    bevel.samples = 8
    bevel.inputs["Radius"].default_value = 0.0022
    dot = nt.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    nt.links.new(bevel.outputs["Normal"], dot.inputs[0])
    nt.links.new(geo.outputs["True Normal"], dot.inputs[1])
    edge = g.remap(g.math("SUBTRACT", 1.0, dot.outputs["Value"]), 0.015, 0.14, 0.0, 1.0)
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 55.0
    noise.inputs["Detail"].default_value = 5.0
    noise.inputs["Roughness"].default_value = 0.7
    nt.links.new(geo.outputs["Position"], noise.inputs["Vector"])
    broken = g.remap(noise.outputs["Fac"], 0.42, 0.62, 0.0, 1.0)
    wear_colour, wear_rough, wear_metal, amount = t["wear"]
    wear = g.math("MULTIPLY", g.math("MULTIPLY", edge, broken), amount)
    # A few scuffs on the flat faces too.
    big = nt.nodes.new("ShaderNodeTexNoise")
    big.inputs["Scale"].default_value = 14.0
    big.inputs["Detail"].default_value = 6.0
    big.inputs["Roughness"].default_value = 0.75
    nt.links.new(geo.outputs["Position"], big.inputs["Vector"])
    scuff = g.remap(big.outputs["Fac"], 0.60, 0.72, 0.0, 0.18)
    wear = g.math("MINIMUM", g.math("ADD", wear, scuff), 1.0)

    if t["colour"] is None:
        base = g.mix(1.0, colour_tex, t["gain"], "MULTIPLY")
    else:
        # The tone, +-20% with the texture's mottling and a slow variation.
        mottle = g.remap(lum.outputs[0], 0.12, 0.55, 0.82, 1.18)
        slow = g.remap(big.outputs["Fac"], 0.3, 0.7, 0.85, 1.15)
        tone = g.math("MULTIPLY", mottle, slow)
        base = g.mix(1.0, t["colour"], g.rgb(tone, tone, tone), "MULTIPLY")
    colour = g.mix(wear, base, wear_colour)
    colour = g.mix(1.0, colour, g.rgb(shade, shade, shade), "MULTIPLY")

    rough = g.math("ADD", t["rough"], g.remap(rough_tex, 0.0, 1.0, -0.12, 0.12))
    rough = g.math("ADD", rough, g.math("MULTIPLY", wear, wear_rough - t["rough"]))
    metal = g.math("ADD", t["metal"], g.math("MULTIPLY", wear, wear_metal - t["metal"]))

    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = t["grain"]
    bump.inputs["Distance"].default_value = 0.0012
    nt.links.new(rough_tex, bump.inputs["Height"])
    nt.links.new(bevel.outputs["Normal"], bump.inputs["Normal"])

    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    emit = nt.nodes.new("ShaderNodeEmission")
    target = nt.nodes.new("ShaderNodeTexImage")
    nt.nodes.active = target
    return {"out": out, "bsdf": bsdf, "emit": emit, "target": target,
            "albedo": colour, "mr": g.rgb(1.0, rough, metal)}


def bake(gid, objs):
    """Assigns surface types, unwraps and bakes. Returns the three images and
    leaves every object with one plain material using them."""
    mats = assign(gid, objs)
    unwrap(objs)
    graphs = {k: surface_nodes(m, k) for k, m in mats.items() if m.users > 0}
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.render.bake.margin = 8
    images = {}
    for name, non_color in (("albedo", False), ("mr", True), ("normal", True)):
        img = bpy.data.images.new("%s_%s" % (gid, name), BAKE_SIZE, BAKE_SIZE, alpha=False)
        if non_color:
            img.colorspace_settings.name = "Non-Color"
        for k, gr in graphs.items():
            nt = mats[k].node_tree
            gr["target"].image = img
            nt.nodes.active = gr["target"]
            if name == "normal":
                nt.links.new(gr["bsdf"].outputs[0], gr["out"].inputs["Surface"])
            else:
                nt.links.new(gr[name], gr["emit"].inputs["Color"])
                nt.links.new(gr["emit"].outputs[0], gr["out"].inputs["Surface"])
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        sc.cycles.samples = 24 if name == "albedo" else 8
        if name == "normal":
            bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", use_clear=True)
        else:
            bpy.ops.object.bake(type="EMIT", use_clear=True)
        img.pack()
        img.use_fake_user = True
        images[name] = img

    final = bpy.data.materials.new("gun")
    final.use_nodes = True
    nt = final.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    albedo = nt.nodes.new("ShaderNodeTexImage")
    albedo.image = images["albedo"]
    nt.links.new(albedo.outputs["Color"], bsdf.inputs["Base Color"])
    normal = nt.nodes.new("ShaderNodeTexImage")
    normal.image = images["normal"]
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(normal.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    mr = nt.nodes.new("ShaderNodeTexImage")
    mr.image = images["mr"]
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(mr.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    for o in objs:
        o.data.materials.clear()
        o.data.materials.append(final)
        for f in o.data.polygons:
            f.material_index = 0
    return images


def finish_lod(gid, lod, size):
    """Scales the baked maps for one detail level (Low: no normal map)."""
    mat = bpy.data.materials["gun"]
    nt = mat.node_tree
    for node in [n for n in nt.nodes if n.type == "TEX_IMAGE"]:
        kind = node.image.name[len(gid) + 1:].split(".")[0]
        if lod == "low" and kind == "normal":
            for link in list(node.outputs["Color"].links):
                nt.links.remove(link)
            for n in [n for n in nt.nodes if n.type == "NORMAL_MAP"]:
                nt.nodes.remove(n)
            nt.nodes.remove(node)
            continue
        px = size if kind == "albedo" else size // 2
        img = node.image.copy()
        img.scale(px, px)
        img.name = "%s_%s_%s" % (gid, lod, kind)
        img.pack()
        node.image = img
