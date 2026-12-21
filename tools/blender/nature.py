"""Trees and rocks for the open world (low-poly, faceted, matching the props).

Each model's origin is at ground level. The game scatters them with MultiMesh, so every
asset is a single mesh; material names tell the game which surface is which:
  Bark, Needles, Snow (trees) and Rock (rocks). The game replaces Rock with its own
  moss/snow shader, so its colour here is only for previews.
"""
import math
import random

import bmesh
from mathutils import Matrix, Vector, noise

from common import _obj, _place, cyl, finish, mat


def bark():    return mat("Bark", (0.2, 0.13, 0.08), 0.0, 0.9)
def dead():    return mat("Bark", (0.42, 0.38, 0.34), 0.0, 0.95)
def needles(c=(0.1, 0.25, 0.08)): return mat("Needles", c, 0.0, 0.85)
def snow():    return mat("Snow", (0.92, 0.95, 1.0), 0.0, 0.7)
def rock():    return mat("Rock", (0.45, 0.44, 0.42), 0.0, 0.95)


def _jitter_cone(r_bottom, height, base_y, material, rng, segments=11, droop=0.25, jitter=0.18, name="tier"):
    """A cone whose rim is ragged and drooping, so stacked tiers read as branches."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=True, segments=segments,
                          radius1=r_bottom, radius2=0.0, depth=height)
    rot = rng.uniform(0, math.tau)
    for v in bm.verts:
        # create_cone is centred on the origin along Blender +Z.
        if v.co.z < 0.0 and (v.co.x or v.co.y):
            a = math.atan2(v.co.y, v.co.x)
            k = 1.0 + rng.uniform(-jitter, jitter) + 0.12 * math.sin(a * 3 + rot)
            v.co.x *= k
            v.co.y *= k
            v.co.z -= droop * rng.uniform(0.5, 1.0)
    bm.transform(Matrix.Rotation(rot, 4, "Z"))
    return _obj(name, bm, material, _place((0, base_y + height * 0.5, 0)))


def _pine(seed, height=11.0, width=2.8, tiers=5, snowy=False, colour=(0.1, 0.25, 0.08)):
    rng = random.Random(seed)
    parts = [cyl(0.34, height * 0.92, (0, height * 0.46, 0), bark(), radius2=0.08, segments=8, name="trunk"),
             cyl(0.58, 0.7, (0, 0.2, 0), bark(), radius2=0.3, segments=8, name="flare")]
    for i in range(tiers):
        t = i / max(1, tiers - 1)               # 0 = lowest tier
        r = width * (1.0 - 0.68 * t) * rng.uniform(0.92, 1.08)
        h = 3.4 - 1.2 * t
        y = height * 0.22 + (height * 0.78 - h) * t
        parts.append(_jitter_cone(r, h, y, needles(colour), rng))
        if snowy:
            # A white cap over the upper part of each tier, a little outside the needles.
            k = 0.78
            parts.append(_jitter_cone(r * k * 1.08, h * k, y + h * (1 - k) + 0.09, snow(), rng,
                                      droop=0.05, jitter=0.05, name="cap"))
    return parts


def pine_a():
    finish("pine_a", _pine(11))


def pine_b():
    # Taller and slimmer.
    finish("pine_b", _pine(22, height=13.5, width=2.2, tiers=6, colour=(0.08, 0.2, 0.07)))


def pine_snow():
    finish("pine_snow", _pine(33, height=11.5, width=2.6, snowy=True, colour=(0.09, 0.21, 0.1)))


def dead_tree():
    rng = random.Random(44)
    parts = [cyl(0.32, 8.0, (0, 4.0, 0), dead(), radius2=0.07, segments=7, name="trunk")]
    for i in range(7):
        y = 2.6 + i * 0.75
        length = 2.4 - i * 0.22
        yaw = i * 137.5 + rng.uniform(-20, 20)
        tilt = rng.uniform(35, 60)
        # A branch along +x, tilted up, then turned around the trunk.
        dx = math.cos(math.radians(tilt)) * length * 0.5
        dy = math.sin(math.radians(tilt)) * length * 0.5
        a = math.radians(yaw)
        pos = (math.cos(a) * dx, y + dy, -math.sin(a) * dx)
        parts.append(cyl(0.09, length, pos, dead(), axis="x", radius2=0.02, segments=5,
                         rot=(0, yaw, tilt), name="branch"))
    finish("dead_tree", parts)


def _rock(name, seed, scale, flat_bottom=-0.35, roughness=0.35, subdiv=3):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
    off = Vector((seed * 7.1, seed * 3.3, seed * 5.7))
    for v in bm.verts:
        n = noise.noise(v.co * 1.3 + off) * roughness + noise.noise(v.co * 3.1 + off) * roughness * 0.35
        v.co *= 1.0 + n
        if v.co.z < flat_bottom:
            v.co.z = flat_bottom + (v.co.z - flat_bottom) * 0.15
    sx, sy, sz = scale  # Godot axes: x, y (up), z
    bm.transform(Matrix.Diagonal((sx, sz, sy, 1.0)))
    # Sit on the ground: lowest point at y = 0 (a little sunk in by the game).
    low = min(v.co.z for v in bm.verts)
    bm.transform(Matrix.Translation((0, 0, -low)))
    ob = _obj(name, bm, rock(), Matrix.Identity(4))
    ob = finish(name, [ob])
    # Collapse back to a faceted ~450-triangle rock that keeps the finer silhouette.
    dec = ob.modifiers.new("Decimate", "DECIMATE")
    dec.ratio = 0.35


def rock_boulder():  _rock("rock_boulder", 1, (1.2, 0.9, 1.1))
def rock_slab():     _rock("rock_slab", 2, (1.6, 0.45, 1.1), flat_bottom=-0.2)
def rock_spire():    _rock("rock_spire", 3, (0.7, 1.7, 0.8), roughness=0.4)
def rock_round():    _rock("rock_round", 4, (1.0, 0.75, 1.0), roughness=0.22)
def rock_jagged():   _rock("rock_jagged", 5, (1.3, 1.0, 0.9), roughness=0.55)


BUILDERS = {
    "pine_a": pine_a,
    "pine_b": pine_b,
    "pine_snow": pine_snow,
    "dead_tree": dead_tree,
    "rock_boulder": rock_boulder,
    "rock_slab": rock_slab,
    "rock_spire": rock_spire,
    "rock_round": rock_round,
    "rock_jagged": rock_jagged,
}
