class_name DamageType
extends RefCounted
## Five damage types. Weapons, abilities and enemy attacks each carry one; gear rolls a
## resist per type, and each enemy kind shrugs off or suffers from some types.

const TYPES := ["kinetic", "heat", "shock", "frost", "toxin"]
const NAMES := {"kinetic": "Kinetic", "heat": "Heat", "shock": "Shock", "frost": "Frost", "toxin": "Toxin"}
const COLORS := {
	"kinetic": Color(1, 1, 1),
	"heat": Color(1.0, 0.55, 0.2),
	"shock": Color(0.55, 0.8, 1.0),
	"frost": Color(0.7, 0.95, 1.0),
	"toxin": Color(0.6, 1.0, 0.35),
}
## Elements a Rare-or-better weapon can roll instead of plain kinetic.
const WEAPON_ELEMENTS := ["heat", "shock", "frost", "toxin"]
const WEAPON_ELEMENT_CHANCE := 0.4
## Total resist the player can reach against one type (general + per-type).
const PLAYER_RESIST_CAP := 0.75

## Enemy resists by kind (negative = weakness). "_elite" entries apply to captains/alphas.
const ENEMY_RESIST := {
	"raider": {"toxin": -0.15},
	"raider_elite": {"kinetic": 0.2, "toxin": -0.1, "shock": -0.15},
	"wolf": {"frost": 0.5, "heat": -0.3},
	"wolf_elite": {"frost": 0.65, "heat": -0.25, "kinetic": 0.15},
	# Event structures (Enemy.STRUCTURES).
	"beacon": {"shock": -0.3, "toxin": 0.6},
	"ice_shard": {"frost": 0.8, "heat": -0.4},
	"anomaly_core": {"frost": 0.6, "heat": -0.2, "toxin": 0.4},
	"rimewyrm": {"frost": 0.7, "heat": -0.3, "shock": 0.2},
	"siphon": {"shock": -0.3, "heat": 0.5},
}


static func valid(t: String) -> String:
	return t if t in TYPES else "kinetic"


static func resist_stat(t: String) -> String:
	return "resist_" + valid(t)


static func color(t: String) -> Color:
	return COLORS.get(t, Color.WHITE)


static func enemy_resist(e: Enemy, t: String) -> float:
	var key: String = e.kind + ("_elite" if e.elite else "")
	return float(ENEMY_RESIST.get(key, {}).get(valid(t), 0.0))


## Multiplier on damage of type `t` dealt to enemy `e`.
static func enemy_mult(e: Enemy, t: String) -> float:
	return 1.0 - enemy_resist(e, t)


## What an enemy hits players with: raiders shoot kinetic rounds (captains from level 5
## load heat rounds), ice-wolves bite with frost.
static func enemy_attack(kind: String, elite: bool, level: int) -> String:
	if kind == "wolf":
		return "frost"
	return "heat" if elite and level >= 5 else "kinetic"


## Damage type of a weapon dict (old saves have no element: kinetic).
static func of_weapon(w: Dictionary) -> String:
	return valid(str(w.get("element", "kinetic")))
