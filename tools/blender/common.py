"""Shared helpers for the IceRise asset scripts (Blender 3.6+ / 4.x / 5.x).

All builder code is written in *Godot* coordinates so it matches the game:
  x = right, y = up, z = back (forward / barrel direction is -z).
The helpers convert to Blender's Z-up space; the glTF exporter (+Y up) turns it
back into Godot space on export, so positions in the scripts and in GDScript line up.
"""
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector


# ---------------------------------------------------------------- coordinates
def g2b(v):
    """Godot position (x, y-up, z-back) -> Blender (x, y-forward, z-up)."""
    x, y, z = v
    return Vector((x, -z, y))


def gsize(s):
    x, y, z = s
    return Vector((x, z, y))


# ---------------------------------------------------------------- scene
def reset():
    """Start every asset from an empty scene (also drops old materials)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)


# ---------------------------------------------------------------- materials
def mat(name, color, metallic=0.0, roughness=0.6, emission=0.0):
    """Principled material, reused by name within one asset.

    Material names are part of the contract with the game: surfaces called
    "Accent" are re-tinted at runtime by item rarity, "Glow" stays as authored.
    """
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*color, 1.0)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = roughness
    if emission > 0.0:
        key = "Emission Color" if "Emission Color" in b.inputs else "Emission"  # 4.x vs 3.x
        b.inputs[key].default_value = (*color, 1.0)
        b.inputs["Emission Strength"].default_value = emission
    m.diffuse_color = (*color, 1.0)
    return m


# Shared palette (muted, readable from third-person distance).
def body():   return mat("Body", (0.13, 0.13, 0.15), 0.4, 0.45)
def grip():   return mat("Grip", (0.22, 0.17, 0.12), 0.0, 0.8)
def metal():  return mat("Metal", (0.45, 0.46, 0.48), 0.8, 0.35)
def accent(): return mat("Accent", (0.9, 0.9, 0.9), 0.2, 0.4, emission=1.2)
def wood():   return mat("Wood", (0.36, 0.25, 0.15), 0.0, 0.85)
def canvas(): return mat("Canvas", (0.48, 0.42, 0.3), 0.0, 0.9)
def stone():  return mat("Stone", (0.4, 0.39, 0.37), 0.0, 0.95)
def paint():  return mat("Paint", (0.62, 0.42, 0.16), 0.3, 0.55)
def glow(c=(1.0, 0.55, 0.15), e=4.0): return mat("Glow", c, 0.0, 0.5, emission=e)


# ---------------------------------------------------------------- primitives
def _obj(name, bm, material, matrix):
    bm.transform(matrix)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(material)
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


def _place(pos, rot_deg=(0, 0, 0)):
    """Godot position + Godot euler degrees (x, y, z) -> Blender matrix."""
    rx, ry, rz = (math.radians(a) for a in rot_deg)
    # Godot rotation about its y (up) is Blender's z, about its z is Blender's -y.
    r = (Matrix.Rotation(ry, 4, "Z") @ Matrix.Rotation(rx, 4, "X") @ Matrix.Rotation(-rz, 4, "Y"))
    return Matrix.Translation(g2b(pos)) @ r


def box(size, pos, material, rot=(0, 0, 0), name="box"):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    s = gsize(size)
    bm.transform(Matrix.Diagonal((s.x, s.y, s.z, 1.0)))
    return _obj(name, bm, material, _place(pos, rot))


def cyl(radius, length, pos, material, axis="y", segments=12, radius2=None, rot=(0, 0, 0), name="cyl"):
    """Cylinder (or cone with radius2) along a Godot axis: "x", "y" (up) or "z" (barrel).
    For cones, radius is at the -axis end and radius2 at the +axis end."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments,
                          radius1=radius, radius2=radius if radius2 is None else radius2, depth=length)
    # Built along Blender +Z (= Godot +y). Re-aim for the other axes.
    pre = {
        "y": Matrix.Identity(4),
        "z": Matrix.Rotation(math.radians(90), 4, "X"),  # Blender +Z -> -Y (= Godot +z)
        "x": Matrix.Rotation(math.radians(90), 4, "Y"),
    }[axis]
    bm.transform(pre)
    return _obj(name, bm, material, _place(pos, rot))


def sphere(radius, pos, material, subdiv=2, scale=(1, 1, 1), name="sphere"):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
    s = gsize(scale)
    bm.transform(Matrix.Diagonal((s.x, s.y, s.z, 1.0)))
    return _obj(name, bm, material, _place(pos))


def ring(radius, thickness, pos, material, segments=24, name="ring"):
    """Horizontal torus (lies flat, Godot y up)."""
    bpy.ops.mesh.primitive_torus_add(major_radius=radius, minor_radius=thickness,
                                     major_segments=segments, minor_segments=8,
                                     location=g2b(pos))
    ob = bpy.context.active_object
    ob.name = name
    ob.data.materials.append(material)
    return ob


# ---------------------------------------------------------------- finishing
def finish(name, parts, markers=None, bevel=0.0, smooth=False):
    """Join parts into one mesh named `name` with its origin at world 0,
    add an optional bevel, and attach named empties (e.g. "Muzzle")."""
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    # Merge the duplicate material slots join() leaves behind.
    _merge_material_slots(ob)
    if bevel > 0.0:
        mod = ob.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 1
        mod.limit_method = "ANGLE"
    for poly in ob.data.polygons:
        poly.use_smooth = smooth
    for mname, pos in (markers or {}).items():
        e = bpy.data.objects.new(mname, None)
        bpy.context.collection.objects.link(e)
        e.empty_display_size = 0.05
        e.location = g2b(pos)
        e.parent = ob
    return ob


def _merge_material_slots(ob):
    me = ob.data
    unique = []
    remap = {}
    for i, m in enumerate(me.materials):
        if m not in unique:
            unique.append(m)
        remap[i] = unique.index(m)
    if len(unique) == len(me.materials):
        return
    for poly in me.polygons:
        poly.material_index = remap[poly.material_index]
    me.materials.clear()
    for m in unique:
        me.materials.append(m)


def export_glb(path, save_blend=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True)
    if save_blend:
        blend = os.path.splitext(path)[0] + ".blend"
        bpy.ops.wm.save_as_mainfile(filepath=blend, check_existing=False)
