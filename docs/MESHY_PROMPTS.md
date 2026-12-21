# Meshy prompts: next IceRise models

These are the objects still drawn with primitives in code (boxes, spheres, cylinders).
Every prompt ends with the shared **style line** so new models match the 36 already in
`assets/meshy/`:

> stylized sci-fi game asset for a frozen frontier world, hand-painted PBR textures, chunky readable silhouette, worn painted metal with frost and teal accent lights

## Settings (Meshy's game-asset recipe)

| Setting | Value | Why |
|---|---|---|
| Geometry model | `meshy-smart-topology-latest`, topology **triangle** | Builds at the target face count, so no local decimation is needed (the 2026-12-20 batch had to be cut down from as much as 1.1 M triangles) |
| Target polycount | per item below | Loot is seen small; world pieces up close |
| Texture model | `meshy-7` at **2k**, from the prompt | `meshy-n1` needs a reference picture (+9 credits for a text-to-image) |
| Cost | **~20 credits per model** (10 geometry + 10 texture) | Prices from Meshy's `get_balance`, 2026-12-20 |

Total for everything below: **13 models, ~260 credits.**

## 1. Loot pickups (`game/loot/LootDrop.gd`), seen at ~0.3-0.5 m

| File (`assets/meshy/loot/`) | Kind | Polycount | Prompt (+ style line) |
|---|---|---|---|
| `ammo.glb` | ammo | 1500 | small olive-green metal ammo box with a latched lid, stencilled bullet icon, carry handle, loot pickup |
| `cash.glb` | cash | 1000 | stack of three thick frontier credit coins, hexagonal, stamped snowflake emblem, brass and teal, loot pickup |
| `health.glb` | health | 1500 | compact white field medkit case with a red cross panel, rubberised corners and a clasp, loot pickup |
| `heatcore.glb` | heatcore | 2000 | glowing orange heatcore crystal set in a small cracked metal cradle, warm ember light, loot pickup |
| `parts.glb` | parts | 2000 | small pile of salvaged machine parts: gears, a bent pipe, bolts and a circuit board, loot pickup |
| `shard.glb` | shard | 1500 | single faceted elemental crystal shard, five-sided, pointed top, standing upright, loot pickup |

Integration: add each case like `"drill"` / `"crate"` already do (`_model("loot", ...)` with the
primitive build kept as the fallback). The beam, light and label stay. `shard` and `heatcore`
should keep their tint, so let `_model` re-colour them.

## 2. Event structures (`game/enemies/StructureModel.gd`, `game/world/EventSite.gd`)

| File (`assets/meshy/world/`) | Where | Polycount | Prompt (+ style line) |
|---|---|---|---|
| `siphon.glb` | Sunk Reactor siphon | 8000 | squat industrial heat siphon pump on three splayed legs, a pulsing amber glass bulb on top, thick hose trailing to one side, riveted dark steel |
| `ice_shard.glb` | Whiteout Anomaly orbiting shard | 3000 | tall jagged pale-blue ice crystal spike, double-ended, translucent frosted facets, magical frost artifact |
| `camp_heater.glb` | Camp Siege heater | 8000 | settlers' boxy space heater, chunky steel cabinet with a glowing orange grille on the front, tall exhaust chimney, fuel can strapped to the side |
| `cargo_sled.glb` | Downed Sled | 8000 | wooden cargo sled tipped on its side, metal runners, broken tow bar, a few crates still strapped to the deck, half buried in snow |

Integration notes:
- **Siphon / ice shard:** keep `_glow` meshes (the bulb, the shard glow) for the hit flash, same as the beacon.
- **Heater:** the settlers' tents can reuse `props/tent.glb`, which already exists.
- **Sled:** the loose crates already use `props/supply_crate.glb`.

## 3. Travel (`game/world/Transit.gd`)

| File (`assets/meshy/world/`) | Where | Polycount | Prompt (+ style line) |
|---|---|---|---|
| `glider_pad.glb` | glider pad | 6000 | round launch pad for gliders, metal disc platform with a glowing teal ring and upward-pointing chevrons, short fan vents around the rim |
| `stop_board.glb` | shuttle stop sign | 5000 | shuttle stop departure board on a post, small roofed sign with a digital countdown screen, frosted metal frame and a warm lamp |
| `stop_shelter.glb` | shuttle stop | 8000 | small open waiting shelter for a shuttle stop, slanted metal roof, a bench, a windbreak panel and a hanging lamp |

Integration notes:
- **Glider pad:** keep the existing ring mesh; it shows the 10-minute timer.
- **Stop board:** the countdown is a `Label3D`, so keep it and place it in front of the screen.

## After generating

1. Download each GLB into the folder named in its table.
2. Run Godot once (or `--headless --import`) and set the extracted textures to
   **VRAM Compressed**. Set `_2` (normal maps) to normal-map mode, and cap loot at 512 and the rest at 1024.
   These are the same import settings as the models already in the game.
3. Hook the models up with `Models.meshy_fit()` (see `game/visuals/Models.gd`), keeping the
   primitive build as the fallback.
4. Add them to `game/debug/MeshyWorldCheck.gd` and render it to check facing and fit.
