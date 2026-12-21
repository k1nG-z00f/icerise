"""Gear pickups, one per slot in game/loot/Gear.gd (core, plating, thrusters, module).
Roughly 0.3-0.4 m across, origin at the base so they sit on the ground.
"Accent" is tinted by rarity in game."""
from common import accent, body, box, cyl, finish, metal, paint, sphere


def core():
    b, m, a = body(), metal(), accent()
    parts = [
        cyl(0.13, 0.04, (0, 0.02, 0), b, segments=8),                  # base plate
        cyl(0.13, 0.04, (0, 0.30, 0), b, segments=8),                  # top plate
        sphere(0.095, (0, 0.16, 0), a, subdiv=1, scale=(0.84, 1.24, 0.84)),
        cyl(0.105, 0.027, (0, 0.055, 0), m, segments=8),
        cyl(0.105, 0.024, (0, 0.268, 0), m, segments=8),
    ]
    for i in range(4):  # cage bars
        x, z = [(0.1, 0), (-0.1, 0), (0, 0.1), (0, -0.1)][i]
        parts.append(cyl(0.012, 0.26, (x, 0.16, z), m, segments=6))
        parts.append(box((0.041, 0.052, 0.041), (x, 0.255, z), paint()))
    finish("core", parts, bevel=0.003)


def plating():
    b, m, a = body(), metal(), accent()
    parts = []
    for i, (y, w) in enumerate([(0.06, 0.34), (0.16, 0.3), (0.26, 0.24)]):  # stacked plates
        parts.append(box((w, 0.07, 0.04), (0, y, -0.01 * i), b, rot=(-8, 0, 0)))
        parts.append(box((w * 0.69, 0.025, 0.024), (0, y + 0.02, -0.026 - 0.01 * i), m, rot=(-8, 0, 0)))
        for x in (-w * 0.38, w * 0.38):
            parts.append(cyl(0.01, 0.012, (x, y, -0.021 - 0.01 * i), m, axis="z", segments=6))
    parts += [
        box((0.2, 0.02, 0.045), (0, 0.16, 0.012), a, rot=(-8, 0, 0)),    # accent band
        box((0.03, 0.3, 0.03), (-0.13, 0.15, 0.03), m),                  # rear straps
        box((0.03, 0.3, 0.03), (0.13, 0.15, 0.03), m),
    ]
    finish("plating", parts, bevel=0.004)


def thrusters():
    b, m, a = body(), metal(), accent()
    parts = [box((0.26, 0.12, 0.08), (0, 0.24, 0), b)]                  # mount bracket
    for x in (-0.08, 0.08):
        parts += [
            cyl(0.05, 0.16, (x, 0.12, 0), m, segments=12),               # combustion can
            cyl(0.065, 0.07, (x, 0.0, 0), m, segments=12, radius2=0.045),  # bell (wide at bottom)
            cyl(0.035, 0.01, (x, -0.03, 0), a, segments=12),             # hot glow disc
            cyl(0.054, 0.025, (x, 0.084, 0), b, segments=12),
            cyl(0.055, 0.021, (x, 0.167, 0), paint(), segments=12),
            cyl(0.034, 0.052, (x, 0.218, 0), b, segments=8),
        ]
    finish("thrusters", parts, markers={"Exhaust_L": (-0.08, -0.04, 0), "Exhaust_R": (0.08, -0.04, 0)}, bevel=0.003)


def module():
    b, m, a = body(), metal(), accent()
    parts = [
        box((0.24, 0.05, 0.18), (0, 0.04, 0), b),                        # board
        box((0.13, 0.04, 0.09), (0, 0.08, 0), m),
        box((0.083, 0.008, 0.027), (0, 0.104, 0.022), a),
    ]
    for i in range(6):  # pins
        x = -0.1 + i * 0.04
        parts.append(box((0.01, 0.04, 0.02), (x, 0.0, 0.1), m))
        parts.append(box((0.01, 0.04, 0.02), (x, 0.0, -0.1), m))
    for x in (-0.103, 0.103):
        parts.append(box((0.026, 0.038, 0.15), (x, 0.067, 0), paint()))
        for z in (-0.057, 0.057):
            parts.append(cyl(0.008, 0.009, (x, 0.089, z), m, segments=6))
    finish("module", parts, bevel=0.002)


BUILDERS = {"core": core, "plating": plating, "thrusters": thrusters, "module": module}
