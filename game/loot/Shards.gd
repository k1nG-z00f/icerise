class_name Shards
extends RefCounted
## Heatcore shards: small crystals that socket into weapons and into a rig's ability
## harness. Three colours, seven ranks. A shard is a String key, "frost|2" or
## "ember+frost|3" (a hybrid of two colours), so stacks save and compare cheaply.
##
## Weapon effects per rank: frost = damage, ember = magazine, gale = range and accuracy.
## Ability effects per rank: frost = cooldown, ember = ability damage, gale = ability area.

const COLORS := ["frost", "ember", "gale"]
const NAMES := {"frost": "Frost", "ember": "Ember", "gale": "Gale"}
const TINTS := {"frost": Color(0.6, 0.9, 1.0), "ember": Color(1.0, 0.55, 0.25), "gale": Color(0.75, 1.0, 0.6)}
const MAX_RANK := 7
const HYBRID := 0.7               # a hybrid carries 70% of each colour
const ROMAN := ["", "I", "II", "III", "IV", "V", "VI", "VII"]

## Per-rank effect sizes.
const W_DAMAGE := 0.03            # frost in a weapon: +3% damage
const W_MAG := 0.06               # ember in a weapon: +6% magazine
const W_RANGE := 0.05             # gale in a weapon: +5% range
const W_SPREAD := 0.03            # gale in a weapon: -3% spread
const A_COOLDOWN := 0.025         # frost in the harness: 2.5% cooldown reduction
const A_POWER := 0.04             # ember in the harness: +4% ability damage
const A_AREA := 0.04              # gale in the harness: +4% ability radius

## Weapon sockets by rarity; every rig's harness has two.
const WEAPON_SOCKETS := [1, 1, 2, 2, 3]
const ABILITY_SOCKETS := 2

## Parts to merge three shards of a rank into the next, and to fuse two colours.
static func merge_cost(rank: int) -> int:
	return 8 * rank


static func fuse_cost(rank: int) -> int:
	return 20 * rank


# ---------------------------------------------------------------- keys
static func make(colors: Array, rank: int) -> String:
	var c := colors.duplicate()
	c.sort()
	return "%s|%d" % ["+".join(c), clampi(rank, 1, MAX_RANK)]


static func colors_of(key: String) -> Array:
	var head := key.get_slice("|", 0)
	var out: Array = []
	for c in head.split("+"):
		if c in COLORS:
			out.append(c)
	return out


static func rank_of(key: String) -> int:
	return clampi(int(key.get_slice("|", 1)), 1, MAX_RANK)


static func valid(key: String) -> bool:
	return key.contains("|") and not colors_of(key).is_empty()


static func is_hybrid(key: String) -> bool:
	return colors_of(key).size() > 1


## {colour: strength in ranks} - a hybrid gives HYBRID x rank of each of its colours.
static func strength(key: String) -> Dictionary:
	var out := {}
	if not valid(key):
		return out
	var cs := colors_of(key)
	var mult := HYBRID if cs.size() > 1 else 1.0
	for c in cs:
		out[c] = rank_of(key) * mult
	return out


static func name_of(key: String) -> String:
	var parts := []
	for c in colors_of(key):
		parts.append(NAMES[c])
	return "%s Shard %s" % ["-".join(parts), ROMAN[rank_of(key)]]


static func tint(key: String) -> Color:
	var cs := colors_of(key)
	if cs.is_empty():
		return Color.WHITE
	var c: Color = TINTS[cs[0]]
	return c.lerp(TINTS[cs[1]], 0.5) if cs.size() > 1 else c


## One line per colour, for weapons or for abilities.
static func describe(key: String, for_weapon: bool) -> String:
	var lines := []
	var st := strength(key)
	for c in st:
		var r: float = st[c]
		match c:
			"frost":
				lines.append("+%.1f%% weapon damage" % (r * W_DAMAGE * 100.0) if for_weapon else "%.1f%% cooldown reduction" % (r * A_COOLDOWN * 100.0))
			"ember":
				lines.append("+%.0f%% magazine" % (r * W_MAG * 100.0) if for_weapon else "+%.1f%% ability damage" % (r * A_POWER * 100.0))
			"gale":
				lines.append("+%.0f%% range, %.0f%% tighter spread" % [r * W_RANGE * 100.0, r * W_SPREAD * 100.0] if for_weapon else "+%.1f%% ability area" % (r * A_AREA * 100.0))
	return ", ".join(lines)


## A new single-colour shard from a kill or a cache. Higher-level sources roll higher ranks.
static func roll(rng: RandomNumberGenerator, max_rank := 1) -> String:
	var rank := 1
	while rank < clampi(max_rank, 1, MAX_RANK) and rng.randf() < 0.3:
		rank += 1
	return make([COLORS[rng.randi() % COLORS.size()]], rank)


# ---------------------------------------------------------------- weapons
static func weapon_sockets(w: Dictionary) -> int:
	if w.is_empty() or w.has("slot"):
		return 0
	return int(w.get("sockets", WEAPON_SOCKETS[clampi(int(w.get("rarity", 0)), 0, WEAPON_SOCKETS.size() - 1)]))


## The weapon's socket list, padded to its socket count ("" = empty socket).
static func weapon_socketed(w: Dictionary) -> Array:
	var n := weapon_sockets(w)
	var s: Array = w.get("socketed", [])
	var out: Array = []
	for i in n:
		out.append(str(s[i]) if i < s.size() else "")
	return out


static func weapon_bonus(w: Dictionary, color: String) -> float:
	var total := 0.0
	for k in weapon_socketed(w):
		total += float(strength(k).get(color, 0.0))
	return total


static func weapon_damage_mult(w: Dictionary) -> float:
	return 1.0 + W_DAMAGE * weapon_bonus(w, "frost")


static func weapon_mag(w: Dictionary) -> int:
	return maxi(1, int(round(float(w.get("mag", 1)) * (1.0 + W_MAG * weapon_bonus(w, "ember")))))


static func weapon_range(w: Dictionary) -> float:
	return float(w.get("range", 50.0)) * (1.0 + W_RANGE * weapon_bonus(w, "gale"))


static func weapon_spread(w: Dictionary) -> float:
	return float(w.get("spread", 1.0)) * maxf(0.4, 1.0 - W_SPREAD * weapon_bonus(w, "gale"))
