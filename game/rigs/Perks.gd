class_name Perks
extends RefCounted
## Specialization perks and post-cap Rime Ranks (data + rules; owner-side only).
##
## Each specialization has 9 perks in 3 tiers costing 1 / 3 / 6 points. Points come from
## specialization levels (fewer than the 30 it takes to buy everything) plus Rime Rank cards.
## A perk has an effect id and a value. "Stat" effects add to the same stat table as gear
## (Gear.STATS names); the rest are triggered in Player (see Player.perk()).
##
## Rime Ranks: after a specialization hits Rig.SPEC_CAP, its XP fills account-wide ranks.
## Each rank offers 4 random cards, the player keeps 1; every 10th rank draws from the rare pool.

const TIER_COST := [0, 1, 3, 6]

## Triggered effects (value meaning in brackets):
##  kill_heal [hp]          heal on kill
##  kill_shield [shield]    restore shield on kill
##  kill_ult [charge]       ultimate charge on kill
##  hit_resist [max frac]   each hit taken adds 1/4 of value as resist for 4 s, up to value
##  jet_on_hit [fuel]       regain jet fuel when hit
##  low_hp_dmg [frac]       bonus damage vs raiders below 35% health
##  close_dmg [frac]        bonus damage within 8 m
##  far_dmg [frac]          bonus damage beyond 30 m
##  desperate_dmg [frac]    bonus damage while below 40% of your own health
##  crit_reset [chance]     a crit may reset your F cooldown
const TRIGGERED := ["kill_heal", "kill_shield", "kill_ult", "hit_resist", "jet_on_hit", "low_hp_dmg",
	"close_dmg", "far_dmg", "desperate_dmg", "crit_reset"]

## spec id -> [[id, name, tier, effect, value, desc], ...]
const PERKS := {
	"vaultrunner": [
		["vr_lightfoot", "Light Feet", 1, "move_speed", 0.06, "+6% move speed."],
		["vr_spare_tank", "Spare Tank", 1, "fuel", 25.0, "+25 jet fuel."],
		["vr_quickdraw", "Quickdraw", 1, "reload_speed", 0.12, "+12% reload speed."],
		["vr_slipstream", "Slipstream", 2, "jet_on_hit", 12.0, "Regain 12 jet fuel whenever you're hit."],
		["vr_finisher", "Finisher", 2, "low_hp_dmg", 0.2, "+20% damage to raiders below 35% health."],
		["vr_second_wind", "Second Wind", 2, "kill_heal", 12.0, "Heal 12 on every kill."],
		["vr_perfect_line", "Perfect Line", 3, "crit_reset", 0.3, "Crits have a 30% chance to reset Vault."],
		["vr_redline", "Redline", 3, "desperate_dmg", 0.3, "+30% damage while you're below 40% health."],
		["vr_afterburn", "Afterburn", 3, "cooldown", 0.15, "15% shorter cooldowns."],
	],
	"emberwing": [
		["ew_coalbed", "Coal Bed", 1, "shield", 15.0, "+15 max shield."],
		["ew_fuel_cell", "Fuel Cell", 1, "fuel", 20.0, "+20 jet fuel."],
		["ew_hot_hands", "Hot Hands", 1, "reload_speed", 0.12, "+12% reload speed."],
		["ew_stoke", "Stoke", 2, "kill_ult", 8.0, "+8% ultimate charge on every kill."],
		["ew_close_heat", "Close Heat", 2, "close_dmg", 0.18, "+18% damage within 8 m."],
		["ew_warm_core", "Warm Core", 2, "kill_shield", 15.0, "Restore 15 shield on every kill."],
		["ew_flashover", "Flashover", 3, "ult_charge", 0.35, "+35% ultimate charge gain."],
		["ew_bellows", "Bellows", 3, "cooldown", 0.18, "18% shorter cooldowns."],
		["ew_cinderheart", "Cinderheart", 3, "weapon_damage", 0.15, "+15% weapon damage."],
	],
	"glacier": [
		["gl_permafrost", "Permafrost", 1, "health", 30.0, "+30 max health."],
		["gl_hoarfrost", "Hoarfrost", 1, "shield", 20.0, "+20 max shield."],
		["gl_packed_snow", "Packed Snow", 1, "damage_resist", 0.04, "4% damage resist."],
		["gl_rimeskin", "Rimeskin", 2, "hit_resist", 0.2, "Each hit you take adds 5% resist for 4 s (up to 20%)."],
		["gl_thaw", "Thaw", 2, "kill_heal", 18.0, "Heal 18 on every kill."],
		["gl_bulk", "Bulk", 2, "health", 50.0, "+50 max health."],
		["gl_glacial_will", "Glacial Will", 3, "kill_shield", 35.0, "Restore 35 shield on every kill."],
		["gl_deep_cold", "Deep Cold", 3, "cooldown", 0.2, "20% shorter cooldowns."],
		["gl_ice_age", "Ice Age", 3, "damage_resist", 0.1, "10% damage resist."],
	],
	"ram": [
		["rm_plating", "Thick Plating", 1, "health", 25.0, "+25 max health."],
		["rm_stride", "Long Stride", 1, "move_speed", 0.05, "+5% move speed."],
		["rm_shell_feed", "Shell Feed", 1, "reload_speed", 0.12, "+12% reload speed."],
		["rm_point_blank", "Point Blank", 2, "close_dmg", 0.2, "+20% damage within 8 m."],
		["rm_bloodrush", "Bloodrush", 2, "kill_heal", 15.0, "Heal 15 on every kill."],
		["rm_momentum", "Iron Momentum", 2, "kill_ult", 7.0, "+7% ultimate charge on every kill."],
		["rm_wrecker", "Wrecker", 3, "low_hp_dmg", 0.3, "+30% damage to raiders below 35% health."],
		["rm_last_stand", "Last Stand", 3, "desperate_dmg", 0.35, "+35% damage while you're below 40% health."],
		["rm_unstoppable", "Unstoppable", 3, "hit_resist", 0.3, "Each hit you take adds 7.5% resist for 4 s (up to 30%)."],
	],
	"longwatch": [
		["lw_steady", "Steady Hands", 1, "reload_speed", 0.12, "+12% reload speed."],
		["lw_scope_tune", "Scope Tune", 1, "crit_damage", 0.25, "+0.25 crit damage."],
		["lw_hide", "Hide", 1, "shield", 15.0, "+15 max shield."],
		["lw_long_shot", "Long Shot", 2, "far_dmg", 0.2, "+20% damage beyond 30 m."],
		["lw_clean_kill", "Clean Kill", 2, "kill_shield", 20.0, "Restore 20 shield on every kill."],
		["lw_patience", "Patience", 2, "ult_charge", 0.25, "+25% ultimate charge gain."],
		["lw_one_breath", "One Breath", 3, "crit_reset", 0.35, "Crits have a 35% chance to reset Hold Breath."],
		["lw_heartseeker", "Heartseeker", 3, "crit_damage", 0.6, "+0.6 crit damage."],
		["lw_cold_eye", "Cold Eye", 3, "far_dmg", 0.25, "+25% more damage beyond 30 m."],
	],
	"stormline": [
		["sl_capacitor", "Capacitor", 1, "ult_charge", 0.15, "+15% ultimate charge gain."],
		["sl_insulation", "Insulation", 1, "shield", 15.0, "+15 max shield."],
		["sl_quick_cycle", "Quick Cycle", 1, "reload_speed", 0.12, "+12% reload speed."],
		["sl_overcharge", "Overcharge", 2, "crit_reset", 0.25, "Crits have a 25% chance to reset Arc Rounds."],
		["sl_ground", "Grounding", 2, "hit_resist", 0.16, "Each hit you take adds 4% resist for 4 s (up to 16%)."],
		["sl_feedback", "Feedback", 2, "kill_ult", 8.0, "+8% ultimate charge on every kill."],
		["sl_thunderhead", "Thunderhead", 3, "cooldown", 0.2, "20% shorter cooldowns."],
		["sl_high_voltage", "High Voltage", 3, "weapon_damage", 0.15, "+15% weapon damage."],
		["sl_static_skin", "Static Skin", 3, "kill_shield", 30.0, "Restore 30 shield on every kill."],
	],
	"warden": [
		["wd_sandbags", "Sandbags", 1, "health", 20.0, "+20 max health."],
		["wd_toolbelt", "Toolbelt", 1, "cooldown", 0.06, "6% shorter cooldowns."],
		["wd_brace_up", "Brace Up", 1, "damage_resist", 0.03, "3% damage resist."],
		["wd_dug_in", "Dug In", 2, "hit_resist", 0.18, "Each hit you take adds 4.5% resist for 4 s (up to 18%)."],
		["wd_salvage_kill", "Field Salvage", 2, "kill_shield", 20.0, "Restore 20 shield on every kill."],
		["wd_overwatch", "Overwatch Grid", 2, "ult_charge", 0.25, "+25% ultimate charge gain."],
		["wd_fortress", "Fortress", 3, "health", 60.0, "+60 max health."],
		["wd_quick_build", "Quick Build", 3, "cooldown", 0.2, "20% shorter cooldowns."],
		["wd_hold_ground", "Hold Ground", 3, "damage_resist", 0.08, "8% damage resist."],
	],
	"sparkwright": [
		["sw_coil", "Spare Coil", 1, "shield", 20.0, "+20 max shield."],
		["sw_wiring", "Clean Wiring", 1, "cooldown", 0.06, "6% shorter cooldowns."],
		["sw_light_kit", "Light Kit", 1, "move_speed", 0.05, "+5% move speed."],
		["sw_arc_return", "Arc Return", 2, "crit_reset", 0.25, "Crits have a 25% chance to reset Shock Lance."],
		["sw_recharge", "Recharge", 2, "kill_shield", 25.0, "Restore 25 shield on every kill."],
		["sw_dynamo", "Dynamo", 2, "kill_ult", 8.0, "+8% ultimate charge on every kill."],
		["sw_grid_master", "Grid Master", 3, "ult_charge", 0.4, "+40% ultimate charge gain."],
		["sw_live_wire", "Live Wire", 3, "close_dmg", 0.25, "+25% damage within 8 m."],
		["sw_superconductor", "Superconductor", 3, "cooldown", 0.2, "20% shorter cooldowns."],
	],
}


static func list(spec_id: String) -> Array:
	return PERKS.get(spec_id, [])


static func find(spec_id: String, perk_id: String) -> Array:
	for p in list(spec_id):
		if p[0] == perk_id:
			return p
	return []


static func cost(perk: Array) -> int:
	return TIER_COST[int(perk[2])]


## Perk points from specialization levels: 1 at level 15, +1 every 2 levels (13 at 40).
static func level_points(spec_level: int) -> int:
	if spec_level < Rig.BASE_CAP:
		return 0
	return 1 + (spec_level - Rig.BASE_CAP) / 2


## Stat totals + triggered effects of the chosen perks: {effect: value}.
static func effects(spec_id: String, chosen: Array) -> Dictionary:
	var out := {}
	for pid in chosen:
		var p := find(spec_id, str(pid))
		if not p.is_empty():
			out[p[3]] = out.get(p[3], 0.0) + float(p[4])
	return out


# ---------------------------------------------------------------- Rime Ranks
const RANK_POWER := 0.005     # +0.5% weapon damage per Power card

## {id, name, desc, rare}
const CARDS := [
	{"id": "power", "name": "Power", "desc": "+0.5% weapon damage on every rig.", "rare": false},
	{"id": "point", "name": "Perk Point", "desc": "+1 perk point for every specialization.", "rare": false},
	{"id": "cash", "name": "Salvage Cache", "desc": "+$400.", "rare": false},
	{"id": "parts", "name": "Parts Crate", "desc": "+60 parts.", "rare": false},
	{"id": "heatcore", "name": "Heatcore Shard", "desc": "+3 heatcore.", "rare": false},
	{"id": "power3", "name": "Deep Power", "desc": "+1.5% weapon damage on every rig.", "rare": true},
	{"id": "point2", "name": "Twin Points", "desc": "+2 perk points for every specialization.", "rare": true},
	{"id": "heatcore10", "name": "Heatcore Seam", "desc": "+10 heatcore.", "rare": true},
	{"id": "cash2000", "name": "Raider Hoard", "desc": "+$2000.", "rare": true},
]


## XP from one Rime Rank to the next: starts ~1.5x the last spec level, then grows.
static func rank_xp(rank: int) -> int:
	return int(Rig.xp_needed(Rig.SPEC_CAP - 1) * 1.5) + 40 * rank


## Four distinct cards for rank `rank` (rank is 1-based; every 10th uses the rare pool).
static func draw(rank: int, rng: RandomNumberGenerator) -> Array:
	var rare := rank % 10 == 0
	var pool := CARDS.filter(func(c): return c.rare == rare)
	if pool.size() < 4:
		pool += CARDS.filter(func(c): return c.rare != rare)
	var out := []
	while out.size() < 4 and not pool.is_empty():
		out.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)).id)
	return out


static func card(card_id: String) -> Dictionary:
	for c in CARDS:
		if c.id == card_id:
			return c
	return {}
