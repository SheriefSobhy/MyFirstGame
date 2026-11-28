"""The third-person player's backpack (tps/tps_character.gd) from CGTrader's
"Militaly Bag Low-poly FREE" (art_source/backpack/BagFree.rar, extracted to
art_source/backpack/extracted/; git-ignored). build_backpack.bat runs this,
then Godot.

Writes assets/models/gear/backpack_<lod>.glb:
  - upright (+Y up in glTF), real size (BAG_HEIGHT), the back panel (the side
    without the flap pocket) at z = 0 and the bag behind it (-Z), centred in
    x and y; the source mesh is turned straight first (it lies at ~45 deg);
  - the olive texture set: colour (x ambient occlusion) for every LOD, normal
    map for High / Med, constant roughness, no metal;
  - decimated to LODS triangles; colour 512 / 256 / 128 px WebP.

    blender -b --factory-startup --python tools/blender/build_backpack.py
"""

import math
import os

import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "art_source", "backpack", "extracted")
TEX = os.path.join(SRC, "textures", "oliva")
OUT = os.path.join(ROOT, "assets", "models", "gear")

BAG_HEIGHT = 0.44      # m
ROUGHNESS = 0.85
# name, share of the source triangles, colour map size (normal map: half)
LODS = [("high", 1.0, 512), ("med", 0.55, 256), ("low", 0.3, 128)]


def tris(o):
    o.data.calc_loop_triangles()
    return len(o.data.loop_triangles)


def load():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, "bagFree.fbx"))
    for o in [o for o in bpy.context.scene.objects if o.type != "MESH"]:
        bpy.data.objects.remove(o)
    o = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
    o.name = "backpack"
    # Straighten (principal axes in the ground plane), then size and place.
    v = np.array([o.matrix_world @ p.co for p in o.data.vertices])
    c = v.mean(axis=0)
    _, vec = np.linalg.eigh(np.cov((v[:, :2] - c[:2]).T))
    ang = math.atan2(vec[1, 1], vec[0, 1])
    m = Matrix.Rotation(-ang, 4, "Z") @ Matrix.Translation(Vector(-c)) @ o.matrix_world
    o.matrix_world = m
    bpy.context.view_layer.update()
    v = np.array([o.matrix_world @ p.co for p in o.data.vertices])
    lo, hi = v.min(axis=0), v.max(axis=0)
    s = BAG_HEIGHT / (hi[2] - lo[2])
    # Blender +Y (the flap pocket) = the bag's outside = glTF -Z.
    shift = Vector((-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2))
    o.matrix_world = Matrix.Scale(s, 4) @ Matrix.Translation(shift) @ o.matrix_world
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return o


def image(name, size, ao=False):
    img = bpy.data.images.load(os.path.join(TEX, name))
    if ao:
        # Colour x ambient occlusion: the crevices stay dark without an AO map.
        occ = bpy.data.images.load(os.path.join(TEX, "pounch_Mixed_AO.tga"))
        a = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
        b = np.empty_like(a)
        img.pixels.foreach_get(a)
        occ.pixels.foreach_get(b)
        a = a.reshape(-1, 4)
        a[:, :3] *= b.reshape(-1, 4)[:, :1] * 0.8 + 0.2
        img.pixels.foreach_set(a.ravel())
    img.scale(size, size)
    img.pack()
    return img


def material(lod, size):
    mat = bpy.data.materials.new("backpack")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = ROUGHNESS
    bsdf.inputs["Metallic"].default_value = 0.0
    col = nt.nodes.new("ShaderNodeTexImage")
    col.image = image("pounch_Base_color.tga", size, ao=True)
    col.image.name = "backpack_%s_albedo" % lod
    nt.links.new(col.outputs["Color"], bsdf.inputs["Base Color"])
    if lod != "low":
        nrm = nt.nodes.new("ShaderNodeTexImage")
        nrm.image = image("pounch_Normal.tga", size // 2)
        nrm.image.name = "backpack_%s_normal" % lod
        nrm.image.colorspace_settings.name = "Non-Color"
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(nrm.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build(lod, share, size):
    o = load()
    before = tris(o)
    if share < 0.999:
        mod = o.modifiers.new("decimate", "DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = share
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.ops.object.shade_smooth()
    o.data.materials.clear()
    o.data.materials.append(material(lod, size))
    path = os.path.join(OUT, "backpack_%s.glb" % lod)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_animations=False,
        export_skins=False,
        export_morph=False,
        export_image_format="WEBP",
        export_image_quality=85,
        export_yup=True,
        export_apply=True,
    )
    v = np.array([p.co for p in o.data.vertices])
    print("BACKPACK %-4s %4d -> %4d tris, %.0f KB, size %.2f x %.2f x %.2f m" % (
        lod, before, tris(o), os.path.getsize(path) / 1024, *(v.max(axis=0) - v.min(axis=0))))


def main():
    os.makedirs(OUT, exist_ok=True)
    for lod, share, size in LODS:
        build(lod, share, size)


main()
