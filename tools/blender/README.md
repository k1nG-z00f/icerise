# Blender asset scripts

Procedural, original low-poly models for the game, written with `bpy` (Blender 3.6 to 5.3).
`tools/.gdignore` keeps Godot from scanning this folder; the output goes to `assets/models/`,
which Godot imports automatically.

## Run

```powershell
.\tools\blender\build_assets.ps1                          # build everything
.\tools\blender\build_assets.ps1 -Only rifle,turret       # just some assets
.\tools\blender\build_assets.ps1 -SaveBlend               # also write editable .blend files
```

or directly: `blender -b --factory-startup -P tools/blender/build_all.py -- --only rifle`

## Files

| Script | Assets |
|---|---|
| `weapons.py` | pistol, smg, rifle, shotgun (same proportions as `WeaponMeshBuilder.gd`) |
| `gear.py` | core, plating, thrusters, module (one per gear slot) |
| `props.py` | crate, supply_crate, workbench, campfire, tent, barricade, cargo_pod, relay_mast, turret, mend_beacon, barrier_emitter, lamp_post |
| `nature.py` | pine_a, pine_b, pine_snow, dead_tree, rock_boulder, rock_slab, rock_spire, rock_round, rock_jagged (scattered by `TerrainBuilder.gd`) |
| `common.py` | coordinate conversion, materials, primitives, join/bevel/export |

## Conventions (the game relies on these)

- Code is written in **Godot coordinates**: y up, forward/barrel is **-z**, metres. `common.py` converts to Blender's Z-up and the glTF exporter converts back.
- Origin: grip for weapons, ground level for everything else.
- Named empties become nodes in Godot: `Muzzle` (weapons, turret), `Exhaust_L/R`, `UsePoint`, `FirePoint`, `Beacon`, `Pivot`, `Light`.
- Material names: `Accent` is re-tinted by item rarity at runtime; `Glow` is emissive and kept as authored; `Body`, `Grip`, `Metal`, `Wood`, `Canvas`, `Stone`, `Paint` are plain surfaces.

## Adding an asset

Write a function in the right module that builds parts with `box` / `cyl` / `sphere` / `ring`, then calls
`finish("name", parts, markers={...})`, and register it in that module's `BUILDERS` dict.
