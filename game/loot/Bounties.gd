class_name Bounties
extends RefCounted
## The Kettle bounty board: 5 daily and 3 weekly bounties on top of the quick contracts.
## The day's and week's bounties come from the date alone, so everybody sees the same board.
## Days roll over at 00:00 UTC and weeks on Monday, on the server's clock (Net.server_time).
## Progress is tracked per player in Inventory.bounties; nothing has to be accepted.

const DAY := 86400.0
const WEEK := 604800.0
const WEEK_SHIFT := 3.0 * DAY      # unix day 0 was a Thursday: shift so weeks start Monday

## kind -> [title, text format, min goal, max goal, value per unit]
const DAILY := {
	"kill":    ["Raider sweep",      "Defeat %d raiders",              15, 25, 1.0],
	"wolf":    ["Pack pressure",     "Defeat %d ice-wolves",           8,  12, 1.3],
	"camp":    ["Burn the camps",    "Clear %d raider camps",          2,  3,  3.5],
	"event":   ["First responder",   "Complete %d world events",       2,  2,  6.0],
	"captain": ["Captain's bounty",  "Defeat %d Raider Captain",       1,  1,  8.0],
	"salvage": ["Scrap run",         "Salvage %d items",               5,  8,  0.8],
	"drill":   ["Deep tap",          "Fill %d drill rig",              1,  1,  10.0],
	"vent":    ["Vent tapper",       "Tap %d heat vents",              2,  3,  3.0],
	"glide":   ["Wind rider",        "Glide %d00 m",                   5,  8,  1.2],
	"ride":    ["Long haul",         "Travel %d00 m by shuttle or vehicle", 10, 15, 0.6],
}
const WEEKLY_FIXED := {
	"boss":     ["The Lake Wakes",    "Help bring down %d Rimewyrm",          1, 1, 40.0],
	"instance": ["Into the Reactor",  "Clear The Sunk Reactor %d time",      1, 1, 40.0],
}
const WEEKLY_EXTRA := {
	"event": ["Week of calls",   "Complete %d world events",  8,  10,  6.0],
	"drill": ["Drill boss",      "Fill %d drill rigs",        4,  5,   10.0],
	"camp":  ["Scorched earth",  "Clear %d raider camps",     8,  12,  3.5],
	"wolf":  ["The long cull",   "Defeat %d ice-wolves",      40, 60,  1.3],
}


static func day_index(t: float) -> int:
	return int(floor(t / DAY))


static func week_index(t: float) -> int:
	return int(floor((t - WEEK_SHIFT) / WEEK))


## Seconds until the next daily / weekly reset.
static func daily_left(t: float) -> float:
	return (day_index(t) + 1) * DAY - t


static func weekly_left(t: float) -> float:
	return (week_index(t) + 1) * WEEK + WEEK_SHIFT - t


static func _entry(kind: String, spec: Array, rng: RandomNumberGenerator, tier: String) -> Dictionary:
	var goal := rng.randi_range(int(spec[2]), int(spec[3]))
	return {"kind": kind, "tier": tier, "title": spec[0], "text": spec[1] % goal, "goal": goal,
		"progress": 0, "claimed": false, "value": float(spec[4]) * goal}


static func roll_daily(day: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("icerise-daily-%d" % day)
	var kinds: Array = DAILY.keys()
	# Shuffle with our own rng so every client gets the same order.
	for i in range(kinds.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = kinds[i]
		kinds[i] = kinds[j]
		kinds[j] = tmp
	var out := []
	for k in kinds.slice(0, 5):
		out.append(_entry(k, DAILY[k], rng, "daily"))
	return out


static func roll_weekly(week: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("icerise-weekly-%d" % week)
	var out := []
	for k in WEEKLY_FIXED:
		out.append(_entry(k, WEEKLY_FIXED[k], rng, "weekly"))
	var extra: Array = WEEKLY_EXTRA.keys()
	var k2: String = extra[rng.randi() % extra.size()]
	out.append(_entry(k2, WEEKLY_EXTRA[k2], rng, "weekly"))
	return out


## Bring a player's bounty state up to the current day/week (resets progress on rollover).
## Returns true if anything was rolled.
static func refresh(state: Dictionary, t: float) -> bool:
	var rolled := false
	var d := day_index(t)
	if int(state.get("day", -1)) != d:
		state.day = d
		state.daily = roll_daily(d)
		rolled = true
	var w := week_index(t)
	if int(state.get("week", -1)) != w:
		state.week = w
		state.weekly = roll_weekly(w)
		rolled = true
	return rolled


## Advance every open bounty of `kind`. Returns the ones that just completed.
static func progress(state: Dictionary, kind: String, amount: int) -> Array:
	var done := []
	for tier in ["daily", "weekly"]:
		for b in state.get(tier, []):
			if b.kind == kind and not b.claimed and int(b.progress) < int(b.goal):
				b.progress = mini(int(b.goal), int(b.progress) + amount)
				if int(b.progress) >= int(b.goal):
					done.append(b)
	return done


static func claimable(state: Dictionary) -> Array:
	var out := []
	for tier in ["daily", "weekly"]:
		for b in state.get(tier, []):
			if not b.claimed and int(b.progress) >= int(b.goal):
				out.append(b)
	return out


## Reward for one bounty at the player's level: {cash, parts, xp, heatcore, catalysts}.
static func reward(b: Dictionary, level: int) -> Dictionary:
	var scale := (1.0 + 0.15 * (level - 1)) * float(b.value)
	var weekly: bool = b.tier == "weekly"
	var mult := 2.5 if weekly else 1.6
	return {
		"cash": int(12.0 * scale * mult), "parts": int(3.0 * scale * mult), "xp": int(14.0 * scale * mult),
		"heatcore": 2 if weekly else (1 if float(b.value) >= 6.0 else 0),
		"catalysts": 1 if weekly else 0,
	}
