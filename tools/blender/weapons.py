"""Weapon models. Same proportions as game/weapons/WeaponMeshBuilder.gd:
grip at the origin, barrel along -z, a "Muzzle" empty at the barrel tip.
"Accent" surfaces are tinted by rarity in game."""
from common import accent, body, box, cyl, finish, grip, mat, metal


def polymer():
    return mat("Polymer", (0.045, 0.060, 0.077), roughness=0.74)


def pistol():
    b, g, m, a = body(), grip(), metal(), accent()
    parts = [
        box((0.05, 0.08, 0.24), (0, 0.03, -0.06), b),                   # frame + slide
        box((0.045, 0.12, 0.06), (0, -0.05, 0.03), g, rot=(-12, 0, 0)),  # raked grip
        box((0.052, 0.018, 0.18), (0, 0.073, -0.06), m),
        box((0.052, 0.009, 0.055), (0, 0.053, -0.10), a),
        box((0.012, 0.012, 0.06), (0, -0.025, -0.03), m),                # trigger guard
        box((0.03, 0.015, 0.012), (0, 0.095, 0.035), m),                # rear sight
        box((0.01, 0.015, 0.01), (0, 0.095, -0.15), m),                 # front sight
        cyl(0.012, 0.03, (0, 0.04, -0.19), m, axis="z", segments=10),   # barrel lip
    ]
    for z in (0.020, 0.035, 0.050):
        parts.append(box((0.056, 0.024, 0.007), (0, 0.051, z), polymer(), rot=(18, 0, 0)))
    parts.append(box((0.049, 0.016, 0.068), (0, -0.112, 0.045), polymer()))
    finish("pistol", parts, {"Muzzle": (0, 0.04, -0.2)}, bevel=0.003)


def smg():
    b, g, m, a = body(), grip(), metal(), accent()
    parts = [
        box((0.06, 0.1, 0.34), (0, 0.03, -0.1), b),
        box((0.045, 0.12, 0.06), (0, -0.06, 0.02), g, rot=(-10, 0, 0)),
        box((0.04, 0.16, 0.05), (0, -0.08, -0.12), polymer(), rot=(8, 0, 0)),
        box((0.044, 0.014, 0.054), (0, -0.146, -0.128), a),
        cyl(0.018, 0.12, (0, 0.04, -0.33), b, axis="z", segments=10),
        cyl(0.024, 0.05, (0, 0.04, -0.37), m, axis="z", segments=8),     # suppressor cap
        box((0.03, 0.03, 0.14), (0, 0.035, 0.14), m),                    # folding stock rail
        box((0.035, 0.07, 0.02), (0, 0.0, 0.21), m),                     # stock butt
        box((0.03, 0.02, 0.08), (0, 0.095, -0.08), m),                   # top rail
    ]
    for z in (-0.17, -0.195, -0.22, -0.245):
        parts.append(box((0.068, 0.032, 0.012), (0, 0.024, z), polymer()))
    parts.append(box((0.048, 0.056, 0.058), (0, 0.011, 0.166), polymer(), rot=(24, 0, 0)))
    finish("smg", parts, {"Muzzle": (0, 0.04, -0.4)}, bevel=0.003)


def rifle():
    b, g, m, a = body(), grip(), metal(), accent()
    parts = [
        box((0.06, 0.1, 0.55), (0, 0.03, -0.18), b),
        box((0.05, 0.13, 0.06), (0, -0.06, 0.02), g, rot=(-10, 0, 0)),
        box((0.05, 0.1, 0.18), (0, 0.0, 0.17), g),                        # stock
        box((0.04, 0.14, 0.05), (0, -0.07, -0.12), polymer(), rot=(10, 0, 0)),
        cyl(0.022, 0.2, (0, 0.1, -0.12), b, axis="z", segments=12),
        cyl(0.024, 0.012, (0, 0.1, -0.048), a, axis="z", segments=12),
        cyl(0.028, 0.03, (0, 0.1, -0.018), polymer(), axis="z", segments=12),
        cyl(0.013, 0.022, (0, 0.128, -0.12), m, segments=10),
        cyl(0.03, 0.03, (0, 0.1, -0.235), m, axis="z", segments=12),     # scope bell
        box((0.012, 0.03, 0.012), (0, 0.075, -0.06), m),                 # scope mounts
        box((0.012, 0.03, 0.012), (0, 0.075, -0.18), m),
        cyl(0.016, 0.22, (0, 0.04, -0.55), b, axis="z", segments=10),
        box((0.03, 0.03, 0.05), (0, 0.04, -0.66), m),                    # muzzle brake
        box((0.05, 0.06, 0.16), (0, 0.0, -0.36), g),                     # handguard
    ]
    for x in (-0.03, 0.03):
        parts.append(box((0.008, 0.026, 0.17), (x, 0.019, -0.35), polymer()))
        for z in (-0.296, -0.332, -0.368, -0.404):
            parts.append(box((0.010, 0.010, 0.023), (x, 0.019, z), m))
    parts.append(box((0.054, 0.086, 0.023), (0, -0.002, 0.256), polymer()))
    finish("rifle", parts, {"Muzzle": (0, 0.04, -0.69)}, bevel=0.003)


def shotgun():
    b, g, m, a = body(), grip(), metal(), accent()
    parts = [
        box((0.07, 0.1, 0.5), (0, 0.03, -0.15), b),
        box((0.05, 0.13, 0.06), (0, -0.06, 0.02), g, rot=(-10, 0, 0)),
        box((0.06, 0.073, 0.2), (0, -0.02, -0.3), polymer()),
        box((0.063, 0.021, 0.024), (0, -0.018, -0.218), a),
        cyl(0.03, 0.2, (0, 0.05, -0.48), b, axis="z", segments=12),
        cyl(0.02, 0.32, (0, -0.0, -0.38), m, axis="z", segments=10),     # tube magazine
        box((0.055, 0.11, 0.2), (0, -0.01, 0.17), g),                     # stock
        box((0.012, 0.012, 0.012), (0, 0.085, -0.56), m),                # bead sight
    ]
    for z in (-0.247, -0.275, -0.303, -0.331, -0.359, -0.387):
        parts.append(box((0.069, 0.069, 0.012), (0, -0.026, z), g))
    parts.append(box((0.060, 0.10, 0.022), (0, -0.01, 0.267), polymer()))
    finish("shotgun", parts, {"Muzzle": (0, 0.05, -0.58)}, bevel=0.004)


BUILDERS = {"pistol": pistol, "smg": smg, "rifle": rifle, "shotgun": shotgun}
