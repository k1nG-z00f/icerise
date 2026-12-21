"""World props for camps, the outpost and world events. Origin at ground level, sizes in metres."""
import math

from common import (accent, body, box, canvas, cyl, finish, glow, metal, paint, ring, sphere,
                    stone, wood)


def crate():
    w, m = wood(), metal()
    parts = [box((0.9, 0.7, 0.7), (0, 0.35, 0), w)]
    for y in (0.05, 0.65):  # metal edge bands
        parts.append(box((0.94, 0.06, 0.74), (0, y, 0), m))
    parts.append(box((0.06, 0.6, 0.74), (0, 0.35, 0), m))
    finish("crate", parts, bevel=0.01)


def supply_crate():
    p, m, a = paint(), metal(), accent()
    parts = [
        box((1.2, 0.6, 0.8), (0, 0.3, 0), p),
        box((1.24, 0.08, 0.84), (0, 0.62, 0), m),                        # lid
        box((1.19, 0.06, 0.81), (0, 0.054, 0), body()),
        box((0.48, 0.13, 0.055), (0, 0.39, 0.408), body()),
    ]
    for x in (-0.46, 0.46):
        for z in (-0.34, 0.34):
            parts.append(box((0.16, 0.07, 0.14), (x, 0.035, z), body()))
        for z in (-0.409, 0.409):
            parts.append(box((0.11, 0.43, 0.039), (x, 0.32, z), m))
            parts.append(box((0.13, 0.14, 0.052), (x, 0.55, z), body()))
    for x in (-0.13, 0.0, 0.13):
        parts.append(box((0.082, 0.025, 0.023), (x, 0.39, 0.443), a))
    finish("supply_crate", parts, bevel=0.012)


def workbench():
    w, m, b = wood(), metal(), body()
    parts = [box((1.8, 0.08, 0.8), (0, 0.9, 0), w)]                      # top
    for x in (-0.8, 0.8):
        for z in (-0.32, 0.32):
            parts.append(box((0.08, 0.9, 0.08), (x, 0.45, z), m))
    parts += [
        box((1.7, 0.04, 0.7), (0, 0.25, 0), w),                          # lower shelf
        box((1.8, 0.7, 0.05), (0, 1.3, -0.38), b),
        box((1.78, 0.075, 0.06), (0, 1.62, -0.35), m),
        box((1.77, 0.08, 0.042), (0, 0.87, 0.405), m),
        box((0.35, 0.18, 0.3), (-0.55, 1.03, 0.05), b),                  # vice
        cyl(0.05, 0.2, (0.5, 1.04, 0.1), b, segments=10),                # parts canister
    ]
    for x in (-0.58, 0.0, 0.58):
        parts.append(box((0.53, 0.16, 0.52), (x, 0.76, 0.08), b))
        parts.append(box((0.16, 0.032, 0.044), (x, 0.77, 0.35), m))
    parts += [
        box((0.43, 0.24, 0.17), (0.58, 1.40, -0.29), paint()),
        box((0.31, 0.15, 0.027), (0.58, 1.41, -0.20), b),
        box((0.19, 0.025, 0.012), (0.58, 1.43, -0.183), glow((0.2, 0.75, 0.9), 1.6)),
        cyl(0.025, 0.32, (-0.55, 1.39, -0.33), m, segments=8, rot=(0, 0, -24)),
        box((0.19, 0.07, 0.053), (-0.61, 1.53, -0.33), m),
    ]
    finish("workbench", parts, markers={"UsePoint": (0, 0, 0.8)}, bevel=0.008)


def campfire():
    w, s = wood(), stone()
    parts = []
    for i in range(8):  # stone ring
        a = i / 8.0 * math.tau
        parts.append(sphere(0.14, (math.cos(a) * 0.55, 0.06, math.sin(a) * 0.55), s, subdiv=1,
                            scale=(1.2, 0.7, 1.0)))
    for i in range(4):  # crossed logs
        parts.append(cyl(0.06, 0.8, (0, 0.1 + i * 0.02, 0), w, axis="x", segments=8, rot=(0, i * 45, 0)))
    parts.append(cyl(0.22, 0.45, (0, 0.32, 0), glow(), segments=7, radius2=0.0))  # flame cone
    finish("campfire", parts, markers={"FirePoint": (0, 0.4, 0)})


def tent():
    c, w = canvas(), wood()
    parts = [
        box((2.2, 0.05, 1.8), (0, 1.0, -0.62), c, rot=(-36, 0, 0)),     # canvas sheets
        box((2.2, 0.05, 1.8), (0, 1.0, 0.62), c, rot=(36, 0, 0)),
        cyl(0.04, 2.4, (0, 1.52, 0), w, axis="x", segments=8),           # ridge pole
        cyl(0.04, 1.55, (-1.1, 0.78, 0), w, segments=8),
        cyl(0.04, 1.55, (1.1, 0.78, 0), w, segments=8),
    ]
    finish("tent", parts)


def barricade():
    m, b = metal(), body()
    parts = []
    for i, x in enumerate((-0.9, -0.3, 0.3, 0.9)):  # uneven scrap panels
        h = (1.1, 1.3, 1.0, 1.25)[i]
        parts.append(box((0.62, h, 0.08), (x, h / 2.0, 0.02 * i), m if i % 2 else b, rot=(0, 0, (i - 1.5) * 3)))
    for x in (-1.0, 1.0):
        parts.append(box((0.08, 0.6, 0.5), (x, 0.3, 0.25), b, rot=(-35, 0, 0)))  # braces
    finish("barricade", parts, bevel=0.01)


def cargo_pod():
    b, m, a = body(), metal(), accent()
    parts = [
        cyl(0.7, 1.8, (0, 1.1, 0), paint(), segments=10),               # hull
        cyl(0.7, 0.5, (0, 2.25, 0), b, segments=10, radius2=0.25),      # nose cone
        cyl(0.75, 0.2, (0, 0.2, 0), m, segments=10),                    # landing ring
        cyl(0.71, 0.12, (0, 1.98, 0), m, segments=10),
        cyl(0.72, 0.09, (0, 0.39, 0), b, segments=10),
        box((0.53, 1.23, 0.10), (0, 1.1, 0.663), b),
        box((0.45, 1.10, 0.07), (0, 1.1, 0.724), m),
        box((0.04, 0.76, 0.022), (0.14, 1.1, 0.765), a),
        box((0.14, 0.048, 0.07), (-0.094, 1.1, 0.773), b),
    ]
    for i in range(4):  # fins
        ang = i * 90 + 45
        x, z = math.cos(math.radians(ang)) * 0.75, math.sin(math.radians(ang)) * 0.75
        parts.append(box((0.08, 0.8, 0.5), (x, 0.5, z), m, rot=(0, -ang, 0)))
    finish("cargo_pod", parts, markers={"Beacon": (0, 2.6, 0)}, bevel=0.015)


def relay_mast():
    m, b = metal(), body()
    parts = [
        cyl(0.9, 0.3, (0, 0.15, 0), b, segments=8),                     # base pad
        cyl(0.18, 5.0, (0, 2.8, 0), m, segments=8, radius2=0.08),        # mast
        cyl(0.6, 0.12, (0, 5.0, 0), m, segments=12, radius2=0.1, rot=(30, 0, 0)),  # dish
        sphere(0.12, (0, 5.5, 0), glow((0.3, 0.8, 1.0), 6.0)),           # beacon light
    ]
    for i in range(3):  # guy struts
        ang = i * 120
        x, z = math.cos(math.radians(ang)) * 0.6, math.sin(math.radians(ang)) * 0.6
        parts.append(box((0.06, 2.0, 0.06), (x * 0.6, 1.0, z * 0.6), m, rot=(0, -ang, 15)))
    finish("relay_mast", parts, markers={"Beacon": (0, 5.5, 0)}, bevel=0.01)


def turret():
    m, b, a = metal(), body(), accent()
    parts = []
    for i in range(3):  # tripod legs
        ang = i * 120
        x, z = math.cos(math.radians(ang)) * 0.25, math.sin(math.radians(ang)) * 0.25
        parts.append(box((0.05, 0.7, 0.05), (x, 0.32, z), m, rot=(0, -ang, 18)))
    parts += [
        cyl(0.12, 0.12, (0, 0.7, 0), b, segments=10),                   # swivel
        box((0.3, 0.22, 0.4), (0, 0.86, -0.02), b),                     # head
        box((0.31, 0.04, 0.2), (0, 0.92, -0.1), a),                      # sensor strip
        cyl(0.035, 0.45, (0.07, 0.86, -0.4), m, axis="z", segments=8),   # twin barrels
        cyl(0.035, 0.45, (-0.07, 0.86, -0.4), m, axis="z", segments=8),
    ]
    finish("turret", parts, markers={"Muzzle": (0, 0.86, -0.64), "Pivot": (0, 0.7, 0)}, bevel=0.005)


def mend_beacon():
    m, b = metal(), body()
    g = glow((0.3, 1.0, 0.5), 5.0)
    parts = [
        cyl(0.22, 0.1, (0, 0.05, 0), b, segments=8),
        cyl(0.05, 1.0, (0, 0.55, 0), m, segments=8),
        sphere(0.1, (0, 1.1, 0), g),
        ring(0.25, 0.025, (0, 0.8, 0), g),
    ]
    finish("mend_beacon", parts)


def barrier_emitter():
    b, a = body(), accent()
    parts = [
        box((0.4, 0.12, 0.3), (0, 0.06, 0), b),
        cyl(0.05, 0.4, (-0.12, 0.3, 0), b, segments=8),
        cyl(0.05, 0.4, (0.12, 0.3, 0), b, segments=8),
        box((0.36, 0.04, 0.06), (0, 0.5, 0), a),
    ]
    finish("barrier_emitter", parts, bevel=0.004)


def lamp_post():
    m = metal()
    parts = [
        cyl(0.18, 0.1, (0, 0.05, 0), m, segments=8),
        cyl(0.05, 3.0, (0, 1.55, 0), m, segments=8),
        box((0.6, 0.05, 0.05), (0.25, 3.0, 0), m),
        cyl(0.12, 0.15, (0.5, 2.9, 0), m, segments=8, radius2=0.05),
        sphere(0.07, (0.5, 2.82, 0), glow((1.0, 0.85, 0.55), 5.0)),
    ]
    finish("lamp_post", parts, markers={"Light": (0.5, 2.75, 0)})


BUILDERS = {
    "crate": crate, "supply_crate": supply_crate, "workbench": workbench, "campfire": campfire,
    "tent": tent, "barricade": barricade, "cargo_pod": cargo_pod, "relay_mast": relay_mast,
    "turret": turret, "mend_beacon": mend_beacon, "barrier_emitter": barrier_emitter,
    "lamp_post": lamp_post,
}
