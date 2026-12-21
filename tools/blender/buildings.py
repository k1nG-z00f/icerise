"""Settlement buildings: timber and stone with metal roofs, snow on the ridges and warm
heat-lit windows. Godot coordinates; origin at ground centre; the door faces +z.

Each building also gets a stone plinth that reaches 1.5 m below ground, so it can sit
on gentle slopes. Material names: Wood, Stone, Roof, Snow, Glow, Canvas, Metal.
"""
import math

import bmesh
from mathutils import Matrix

from common import _obj, _place, box, cyl, finish, mat


def wood():   return mat("Wood", (0.33, 0.22, 0.13), 0.0, 0.85)
def plank():  return mat("Plank", (0.42, 0.3, 0.19), 0.0, 0.85)
def stone():  return mat("Stone", (0.42, 0.41, 0.4), 0.0, 0.95)
def roof():   return mat("Roof", (0.3, 0.33, 0.36), 0.6, 0.45)
def snow():   return mat("Snow", (0.92, 0.95, 1.0), 0.0, 0.7)
def glow():   return mat("Glow", (1.0, 0.68, 0.32), 0.0, 0.5, emission=3.0)
def canvas(): return mat("Canvas", (0.62, 0.3, 0.2), 0.0, 0.9)
def metal():  return mat("Metal", (0.38, 0.4, 0.42), 0.8, 0.35)
def banner(): return mat("Banner", (0.2, 0.45, 0.7), 0.0, 0.8)


def prism(width, height, length, pos, material, name="roof"):
    """Gable roof: triangular prism along Godot z, ridge on top, base at pos.y."""
    bm = bmesh.new()
    w, h, l = width * 0.5, height, length * 0.5
    # Godot (x, y, z) -> Blender (x, -z, y)
    pts = [(-w, 0, -l), (w, 0, -l), (0, h, -l), (-w, 0, l), (w, 0, l), (0, h, l)]
    v = [bm.verts.new((x, -z, y)) for x, y, z in pts]
    for f in [(0, 2, 1), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)]:
        bm.faces.new([v[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _obj(name, bm, material, _place(pos))


def _gable(parts, w, d, wall_h, roof_h, overhang=0.35, snowy=True):
    parts.append(prism(w + overhang * 2, roof_h, d + overhang * 2, (0, wall_h, 0), roof()))
    if snowy:
        # Snow along the ridge, a thin cap following both slopes near the top.
        parts.append(prism((w + overhang * 2) * 0.45, roof_h * 0.45 + 0.06, d + overhang * 2 + 0.05,
                           (0, wall_h + roof_h * 0.55, 0), snow(), name="snowcap"))


def _windows(parts, w, d, y, count, z_front=True, side=True):
    for i in range(count):
        x = (i - (count - 1) * 0.5) * (w / max(count, 1))
        if z_front:
            parts.append(box((0.8, 0.9, 0.08), (x, y, d * 0.5 + 0.02), glow(), name="win"))
            parts.append(box((1.0, 0.12, 0.14), (x, y - 0.5, d * 0.5 + 0.05), plank(), name="sill"))
    if side:
        for sx in (-1, 1):
            parts.append(box((0.08, 0.9, 0.8), (sx * (w * 0.5 + 0.02), y, 0), glow(), name="win"))


def _house(name, w, d, wall_h, roof_h, windows, chimney=True, stone_walls=False):
    parts = [box((w + 0.4, 1.9, d + 0.4), (0, -0.55, 0), stone(), name="plinth")]
    parts.append(box((w, wall_h, d), (0, 0.4 + wall_h * 0.5, 0), stone() if stone_walls else wood(), name="walls"))
    # Corner posts and a beam band read as timber framing from a distance.
    if not stone_walls:
        for sx in (-1, 1):
            for sz in (-1, 1):
                parts.append(box((0.3, wall_h + 0.1, 0.3), (sx * w * 0.5, 0.4 + wall_h * 0.5, sz * d * 0.5), plank(), name="post"))
        parts.append(box((w + 0.1, 0.22, d + 0.1), (0, 0.4 + wall_h * 0.62, 0), plank(), name="band"))
    _gable(parts, w, d, 0.4 + wall_h, roof_h)
    parts.append(box((1.2, 2.1, 0.12), (0, 0.4 + 1.05, d * 0.5 + 0.05), plank(), name="door"))
    parts.append(box((1.6, 0.15, 1.0), (0, 0.45, d * 0.5 + 0.55), stone(), name="step"))
    _windows(parts, w * 0.8, d, 0.4 + wall_h * 0.55, windows)
    if chimney:
        parts.append(box((0.7, roof_h + 1.4, 0.7), (w * 0.28, 0.4 + wall_h + roof_h * 0.5 + 0.3, -d * 0.2), stone(), name="chimney"))
        parts.append(box((0.5, 0.12, 0.5), (w * 0.28, 0.4 + wall_h + roof_h + 1.05, -d * 0.2), glow(), name="ember"))
    finish(name, parts)


def cabin():      _house("cabin", 5.0, 4.0, 2.8, 1.8, 1)
def house():      _house("house", 7.0, 6.0, 3.4, 2.4, 2)
def longhouse():  _house("longhouse", 12.0, 6.5, 3.8, 2.8, 4)
def stonehouse(): _house("stonehouse", 8.0, 7.0, 4.2, 2.6, 2, stone_walls=True)


def hall():
    """Great hall for a capital: stone base, tall timber walls, buttresses, banners."""
    w, d, wall_h, roof_h = 18.0, 13.0, 7.0, 5.5
    parts = [box((w + 1.0, 2.4, d + 1.0), (0, -0.5, 0), stone(), name="plinth")]
    parts.append(box((w, 2.5, d), (0, 1.95, 0), stone(), name="base"))
    parts.append(box((w - 0.4, wall_h - 2.5, d - 0.4), (0, 3.2 + (wall_h - 2.5) * 0.5, 0), wood(), name="walls"))
    for i in range(5):
        x = (i - 2) * (w / 4.4)
        for sz in (-1, 1):
            parts.append(box((0.8, wall_h + 0.6, 1.0), (x, 0.7 + (wall_h + 0.6) * 0.5, sz * (d * 0.5 + 0.3)), stone(), name="buttress"))
        if i < 4:
            parts.append(box((1.2, 2.0, 0.1), (x + w / 8.8, 4.4, d * 0.5 + 0.03), glow(), name="win"))
    _gable(parts, w, d, 0.7 + wall_h, roof_h, overhang=0.6)
    parts.append(box((3.2, 4.2, 0.2), (0, 0.7 + 2.1, d * 0.5 + 0.12), plank(), name="door"))
    parts.append(box((5.0, 0.3, 2.4), (0, 0.75, d * 0.5 + 1.4), stone(), name="stairs"))
    for sx in (-1, 1):
        parts.append(box((1.2, 3.6, 0.08), (sx * 3.2, 4.6, d * 0.5 + 0.9), banner(), name="banner"))
        parts.append(cyl(0.6, 1.2, (sx * 3.2, 1.3, d * 0.5 + 2.4), metal(), segments=8, name="brazier"))
        parts.append(cyl(0.45, 0.2, (sx * 3.2, 1.95, d * 0.5 + 2.4), glow(), segments=8, name="fire"))
    finish("hall", parts)


def tower():
    parts = [box((5.0, 1.8, 5.0), (0, -0.5, 0), stone(), name="plinth")]
    parts.append(box((4.2, 10.0, 4.2), (0, 5.0, 0), stone(), name="shaft"))
    parts.append(box((5.2, 0.6, 5.2), (0, 10.3, 0), stone(), name="ledge"))
    for i in range(4):
        a = i * math.pi * 0.5
        for k in (-1, 1):
            x, z = math.cos(a) * 2.3 + math.sin(a) * k * 1.4, math.sin(a) * 2.3 - math.cos(a) * k * 1.4
            parts.append(box((0.9, 1.0, 0.9), (x, 11.1, z), stone(), name="merlon"))
    parts.append(box((1.4, 0.9, 1.4), (0, 10.9, 0), glow(), name="beacon"))
    parts.append(box((0.7, 1.0, 0.08), (0, 7.0, 2.13), glow(), name="slit"))
    finish("tower", parts)


def wall():
    """10 m wall section along x."""
    parts = [box((10.0, 5.5, 1.6), (0, 1.75, 0), stone(), name="wall")]
    for i in range(5):
        parts.append(box((1.1, 0.9, 1.6), (-4.0 + i * 2.0, 4.95, 0), stone(), name="merlon"))
    parts.append(box((10.0, 0.12, 1.7), (0, 4.5, 0), snow(), name="snow"))
    finish("wall", parts)


def gate():
    """Gatehouse spanning an 6 m opening along x (passable through the middle)."""
    parts = []
    for sx in (-1, 1):
        parts.append(box((3.0, 9.0, 3.0), (sx * 4.5, 3.5, 0), stone(), name="pillar"))
        parts.append(box((3.4, 0.6, 3.4), (sx * 4.5, 8.3, 0), stone(), name="cap"))
        parts.append(box((0.6, 0.8, 0.08), (sx * 4.5, 6.0, 1.53), glow(), name="lamp"))
    parts.append(box((12.0, 2.2, 3.0), (0, 7.9, 0), stone(), name="lintel"))
    parts.append(box((3.0, 2.0, 0.1), (0, 7.9, 1.55), banner(), name="banner"))
    finish("gate", parts)


def stall():
    parts = [box((3.0, 1.0, 1.4), (0, 0.5, 0.3), plank(), name="counter")]
    for sx in (-1, 1):
        for sz in (-1, 1):
            parts.append(box((0.15, 2.6, 0.15), (sx * 1.4, 1.3, sz * 0.9), wood(), name="pole"))
    parts.append(prism(3.4, 0.7, 2.3, (0, 2.6, 0), canvas(), name="awning"))
    parts.append(box((0.5, 0.4, 0.5), (-0.8, 1.2, 0.3), metal(), name="crate"))
    parts.append(box((0.6, 0.3, 0.4), (0.7, 1.15, 0.3), glow(), name="lantern"))
    finish("stall", parts)


def well():
    parts = [cyl(1.3, 1.0, (0, 0.5, 0), stone(), segments=12, name="ring")]
    parts.append(cyl(1.0, 0.08, (0, 0.95, 0), mat("Water", (0.1, 0.25, 0.35), 0.0, 0.1), segments=12, name="water"))
    for sx in (-1, 1):
        parts.append(box((0.2, 2.6, 0.2), (sx * 1.1, 1.3, 0), wood(), name="post"))
    parts.append(prism(2.8, 0.9, 1.8, (0, 2.6, 0), roof(), name="roof"))
    finish("well", parts)


def lamp():
    parts = [box((0.5, 0.3, 0.5), (0, 0.15, 0), stone(), name="foot"),
             cyl(0.08, 3.6, (0, 1.9, 0), metal(), segments=6, name="pole"),
             box((0.45, 0.55, 0.45), (0, 3.9, 0), glow(), name="light"),
             prism(0.7, 0.3, 0.7, (0, 4.17, 0), metal(), name="hood")]
    finish("lamp", parts)


BUILDERS = {
    "cabin": cabin,
    "house": house,
    "longhouse": longhouse,
    "stonehouse": stonehouse,
    "hall": hall,
    "tower": tower,
    "wall": wall,
    "gate": gate,
    "stall": stall,
    "well": well,
    "lamp": lamp,
}
