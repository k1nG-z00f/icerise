class_name Gear
extends RefCounted
## Equipment rules: seven gear slots, makers, bonus stats, Power, salvage and upgrades.
## Items (weapons and gear) are plain Dictionaries so they save in ConfigFile and
## travel over the network unchanged. Gear items have a "slot" key; weapons a "type".

const SLOTS := ["core", "plating", "thrusters", "module", "helm", "medkit", "trinket"]
const SLOT_NAMES := {"core": "Power Core", "plating": "Plating", "thrusters": "Thrusters", "module": "Ability Module",
	"helm": "Helm", "medkit": "Medkit", "trinket": "Trinket"}
## Every piece of gear in a slot always rolls these stats.
const SLOT_PRIMARY := {
	"core": ["shield"],
	"plating": ["health"],
	"thrusters": ["fuel", "move_speed"],
	"module": ["cooldown"],
	"helm": [],
	"medkit": ["heal_power", "health_regen"],
	"trinket": [],
}
## Slots whose primary stat is one picked at random from a list.
const SLOT_PRIMARY_ONE_OF := {
	"helm": ["resist_kinetic", "resist_heat", "resist_shock", "resist_frost", "resist_toxin"],
	"trinket": ["kill_heal", "kill_shield", "kill_ult", "low_hp_dmg", "desperate_dmg", "crit_reset", "jet_on_hit"],
}
## Trinket triggers: they feed the same effects as perks (Player.perk) instead of plain stats.
const TRIGGERS := ["kill_heal", "kill_shield", "kill_ult", "low_hp_dmg", "desperate_dmg", "crit_reset", "jet_on_hit"]
## Stats that only their own slot rolls (never a random bonus).
const SLOT_ONLY := ["heal_power", "kill_heal", "kill_shield", "kill_ult", "low_hp_dmg", "desperate_dmg", "crit_reset", "jet_on_hit"]

## Stat catalogue. `flat` stats scale with item level; percentages barely do.
## `cap` limits the player's total.
const STATS := {
	"health":        {"name": "Max health",         "base": 12.0, "flat": true,  "cap": 400.0},
	"shield":        {"name": "Max shield",         "base": 10.0, "flat": true,  "cap": 300.0},
	"fuel":          {"name": "Jet fuel",           "base": 10.0, "flat": true,  "cap": 150.0},
	"shield_regen":  {"name": "Shield regen",       "base": 0.08, "flat": false, "cap": 1.0},
	"damage_resist": {"name": "Damage resist",      "base": 0.03, "flat": false, "cap": 0.35},
	"move_speed":    {"name": "Move speed",         "base": 0.03, "flat": false, "cap": 0.25},
	"cooldown":      {"name": "Cooldown reduction", "base": 0.04, "flat": false, "cap": 0.40},
	"ult_charge":    {"name": "Ultimate charge",    "base": 0.06, "flat": false, "cap": 1.0},
	"weapon_damage": {"name": "Weapon damage",      "base": 0.03, "flat": false, "cap": 0.6},
	"crit_damage":   {"name": "Crit damage",        "base": 0.10, "flat": false, "cap": 1.5},
	"reload_speed":  {"name": "Reload speed",       "base": 0.05, "flat": false, "cap": 0.5},
	# Per-type resists (added to Damage resist against that type; see DamageType).
	"resist_kinetic": {"name": "Kinetic resist",    "base": 0.05, "flat": false, "cap": 0.5},
	"resist_heat":   {"name": "Heat resist",        "base": 0.05, "flat": false, "cap": 0.5},
	"resist_shock":  {"name": "Shock resist",       "base": 0.05, "flat": false, "cap": 0.5},
	"resist_frost":  {"name": "Frost resist",       "base": 0.05, "flat": false, "cap": 0.5},
	"resist_toxin":  {"name": "Toxin resist",       "base": 0.05, "flat": false, "cap": 0.5},
	# Medkit.
	"heal_power":    {"name": "Medkit heal",        "base": 8.0,  "flat": true,  "cap": 200.0},
	"health_regen":  {"name": "Health regen",       "base": 0.4,  "flat": false, "cap": 8.0, "fmt": "+%.1f health/s"},
	# Trinket triggers.
	"kill_heal":     {"name": "Health on kill",     "base": 6.0,  "flat": true,  "cap": 80.0},
	"kill_shield":   {"name": "Shield on kill",     "base": 6.0,  "flat": true,  "cap": 80.0},
	"kill_ult":      {"name": "Ultimate % on kill", "base": 1.5,  "flat": true,  "cap": 15.0},
	"low_hp_dmg":    {"name": "Damage vs raiders under 35% health", "base": 0.06, "flat": false, "cap": 0.5},
	"desperate_dmg": {"name": "Damage while under 40% health", "base": 0.06, "flat": false, "cap": 0.5},
	"crit_reset":    {"name": "Chance a crit resets your F ability", "base": 0.05, "flat": false, "cap": 0.5},
	"jet_on_hit":    {"name": "Jet fuel when hit",  "base": 3.0,  "flat": true,  "cap": 30.0},
}
const WEAPON_BONUS_POOL := ["weapon_damage", "crit_damage", "reload_speed"]

## Makers: who built the item. Each leans toward certain bonus stats.
const MAKERS := {
	"halvard": {"name": "Halvard Works",    "short": "Halvard", "bias": ["health", "damage_resist", "shield"]},
	"kestrel": {"name": "Kestrel Dynamics", "short": "Kestrel", "bias": ["move_speed", "fuel", "reload_speed"]},
	"ostrava": {"name": "Ostrava Arms",     "short": "Ostrava", "bias": ["weapon_damage", "crit_damage"]},
	"lumen":   {"name": "Lumen Systems",    "short": "Lumen",   "bias": ["cooldown", "ult_charge", "shield_regen"]},
}
## Number of bonus stats by rarity (Common .. Legendary).
const GEAR_BONUS_COUNT := [0, 1, 2, 2, 3]
const WEAPON_BONUS_COUNT := [0, 0, 1, 1, 2]

const MAX_UPGRADES := 7
const UPGRADE_STEP := 0.08            # +8% to the item's stats per upgrade
const WEAPON_UPGRADE_DAMAGE := 1.06   # weapons also gain 6% base damage per upgrade
## Bench "frostmark": a lucky upgrade takes two steps for the price of one.
const FROSTMARK_CHANCE := 0.10
const CATALYST_CHANCE := 0.50         # chance when a frostmark catalyst is burned on the upgrade


## Stats that can roll as a random bonus on gear.
static func bonus_pool() -> Array:
	return STATS.keys().filter(func(s): return not s in SLOT_ONLY)


# ---------------------------------------------------------------- classification
static func is_gear(item: Dictionary) -> bool:
	return item.has("slot")


static func item_rarity(item: Dictionary) -> int:
	return int(item.get("rarity", 0))


static func upgrades(item: Dictionary) -> int:
	return int(item.get("upgrades", 0))


static func maker_name(item: Dictionary) -> String:
	var m: Dictionary = MAKERS.get(item.get("maker", ""), {})
	return m.get("name", "Unknown maker")


# ---------------------------------------------------------------- rolls
static func _roll_stat(rng: RandomNumberGenerator, stat: String, level: int, rarity: int, weight := 1.0) -> float:
	var s: Dictionary = STATS[stat]
	var lvl_scale := (1.0 + 0.10 * (level - 1)) if s.flat else (1.0 + 0.02 * (level - 1))
	var v: float = s.base * weight * lvl_scale * GameData.RARITIES[rarity].mult * rng.randf_range(0.85, 1.15)
	return snappedf(v, 1.0 if s.flat else 0.001)


static func _pick_bonus(rng: RandomNumberGenerator, maker: String, pool: Array, taken: Dictionary) -> String:
	var bias: Array = []
	for b in MAKERS[maker].bias:
		if b in pool and not taken.has(b):
			bias.append(b)
	var open: Array = []
	for p in pool:
		if not taken.has(p):
			open.append(p)
	if open.is_empty():
		return ""
	if not bias.is_empty() and rng.randf() < 0.6:
		return bias[rng.randi() % bias.size()]
	return open[rng.randi() % open.size()]


static func roll_gear(rng: RandomNumberGenerator, level: int, min_rarity := 0, slot := "") -> Dictionary:
	if slot == "":
		slot = SLOTS[rng.randi() % SLOTS.size()]
	var rarity := GameData.roll_rarity(rng, level, min_rarity)
	var maker: String = MAKERS.keys()[rng.randi() % MAKERS.size()]
	var stats := {}
	var primary: Array = SLOT_PRIMARY[slot].duplicate()
	if SLOT_PRIMARY_ONE_OF.has(slot):
		var pool: Array = SLOT_PRIMARY_ONE_OF[slot]
		primary.append(pool[rng.randi() % pool.size()])
	for st in primary:
		# Two-stat slots split the primary budget.
		stats[st] = _roll_stat(rng, st, level, rarity, 1.6 / primary.size())
	for i in GEAR_BONUS_COUNT[rarity]:
		var b := _pick_bonus(rng, maker, bonus_pool(), stats)
		if b != "":
			stats[b] = _roll_stat(rng, b, level, rarity, 0.8)
	return {
		"id": GameData.new_item_id(),
		"slot": slot,
		"rarity": rarity,
		"level": level,
		"maker": maker,
		"name": "%s %s %s-%d" % [MAKERS[maker].short, SLOT_NAMES[slot], MAKERS[maker].short.left(1), 1 + rng.randi() % 9],
		"stats": stats,
		"upgrades": 0,
	}


## Adds a maker and (for better rarities) bonus stats to a freshly rolled weapon.
static func add_weapon_traits(rng: RandomNumberGenerator, w: Dictionary) -> void:
	var maker: String = MAKERS.keys()[rng.randi() % MAKERS.size()]
	w.maker = maker
	w.upgrades = 0
	var stats := {}
	for i in WEAPON_BONUS_COUNT[int(w.rarity)]:
		var b := _pick_bonus(rng, maker, WEAPON_BONUS_POOL, stats)
		if b != "":
			stats[b] = _roll_stat(rng, b, int(w.level), int(w.rarity), 0.8)
	w.stats = stats
	# Rare or better: a chance to fire an element instead of plain kinetic rounds.
	if int(w.rarity) >= 2 and rng.randf() < DamageType.WEAPON_ELEMENT_CHANCE:
		w.element = DamageType.WEAPON_ELEMENTS[rng.randi() % DamageType.WEAPON_ELEMENTS.size()]
	w.sockets = Shards.WEAPON_SOCKETS[clampi(int(w.rarity), 0, Shards.WEAPON_SOCKETS.size() - 1)]
	w.socketed = []


# ---------------------------------------------------------------- values
## Effective value of one stat on one item, including upgrades.
static func stat_value(item: Dictionary, stat: String) -> float:
	var raw: float = item.get("stats", {}).get(stat, 0.0)
	return raw * (1.0 + UPGRADE_STEP * upgrades(item))


## Sum of all equipped items' stats (gear slots and both weapon slots), capped.
static func totals(equipped: Array) -> Dictionary:
	var out := {}
	for item in equipped:
		if item.is_empty():
			continue
		for st in item.get("stats", {}):
			if STATS.has(st):
				out[st] = out.get(st, 0.0) + stat_value(item, st)
	for st in out:
		out[st] = minf(out[st], STATS[st].cap)
	return out


## Single number for how strong an item is.
static func power(item: Dictionary) -> int:
	if item.is_empty():
		return 0
	var r := item_rarity(item)
	return int((8.0 + 6.0 * int(item.get("level", 1))) * GameData.RARITIES[r].mult * (1.0 + UPGRADE_STEP * upgrades(item)))


static func fmt_stat(stat: String, v: float) -> String:
	if STATS[stat].has("fmt"):
		return STATS[stat].fmt % v
	if STATS[stat].flat:
		return "+%d %s" % [roundi(v), STATS[stat].name]
	return "+%.1f%% %s" % [v * 100.0, STATS[stat].name]


# ---------------------------------------------------------------- salvage & upgrade
static func salvage_value(item: Dictionary) -> int:
	return int((2 + int(item.get("level", 1))) * (1.0 + 1.5 * item_rarity(item))) + 3 * upgrades(item)


## [parts, cash] needed for the next upgrade, or [] at max.
static func upgrade_cost(item: Dictionary) -> Array:
	var u := upgrades(item)
	if u >= MAX_UPGRADES:
		return []
	var lvl := int(item.get("level", 1))
	var parts := int((5 + 2 * lvl) * (u + 1) * (1.0 + 0.5 * item_rarity(item)))
	var cash := 10 * lvl * (u + 1)
	return [parts, cash]


## Applies one upgrade in place (cost already paid).
static func apply_upgrade(item: Dictionary) -> void:
	item.upgrades = upgrades(item) + 1
	if not is_gear(item):
		item.damage = snappedf(float(item.damage) * WEAPON_UPGRADE_DAMAGE, 0.1)


# ---------------------------------------------------------------- heatcore infusion
## Heatcore needed to raise an item one rarity (index = current rarity).
const INFUSE_HEATCORE := [2, 4, 8, 14]


## [heatcore, parts] to raise the item to the next rarity, or [] if it is Legendary.
static func infuse_cost(item: Dictionary) -> Array:
	var r := item_rarity(item)
	if r >= GameData.RARITIES.size() - 1:
		return []
	return [INFUSE_HEATCORE[r], int((4 + 2 * int(item.get("level", 1))) * (r + 1))]


## Raises the item one rarity in place (cost already paid): stats scale to the new
## rarity's multiplier and it gains bonus stats if the new rarity has more of them.
static func apply_infusion(item: Dictionary, rng: RandomNumberGenerator) -> void:
	var r := item_rarity(item)
	var nr := mini(r + 1, GameData.RARITIES.size() - 1)
	var ratio: float = GameData.RARITIES[nr].mult / GameData.RARITIES[r].mult
	var stats: Dictionary = item.get("stats", {})
	for st in stats:
		stats[st] = snappedf(float(stats[st]) * ratio, 1.0 if STATS[st].flat else 0.001)
	var maker: String = item.get("maker", MAKERS.keys()[0])
	var gear := is_gear(item)
	var want: int = (GEAR_BONUS_COUNT if gear else WEAPON_BONUS_COUNT)[nr]
	var have: int = (GEAR_BONUS_COUNT if gear else WEAPON_BONUS_COUNT)[r]
	for i in maxi(0, want - have):
		var b := _pick_bonus(rng, maker, bonus_pool() if gear else WEAPON_BONUS_POOL, stats)
		if b != "":
			stats[b] = _roll_stat(rng, b, int(item.get("level", 1)), nr, 0.8)
	item.stats = stats
	item.rarity = nr
	if not gear:
		item.damage = snappedf(float(item.damage) * ratio, 0.1)
		item.sockets = maxi(Shards.weapon_sockets(item), Shards.WEAPON_SOCKETS[nr])
		if nr == 2 and not item.has("element") and rng.randf() < DamageType.WEAPON_ELEMENT_CHANCE:
			item.element = DamageType.WEAPON_ELEMENTS[rng.randi() % DamageType.WEAPON_ELEMENTS.size()]
