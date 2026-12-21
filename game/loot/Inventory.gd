class_name Inventory
extends RefCounted
## Per-player loadout: two weapon slots, a backpack, ammo reserves, cash, XP.
## Owned and saved by the local client (user://).

signal changed

const BACKPACK_SIZE := 20
const MAX_AMMO := {"pistol": 180, "smg": 400, "rifle": 300, "shotgun": 80}

var slots: Array = [{}, {}]
var active := 0
var backpack: Array = []
## Equipped gear by slot (see Gear.SLOTS). Empty dict = nothing equipped.
var gear := {"core": {}, "plating": {}, "thrusters": {}, "module": {}, "helm": {}, "medkit": {}, "trinket": {}}
var parts := 0   # salvage currency
var heatcore := 0   # rare resource from heat vents, captains and camps; spent on infusion
## Heat vents this player has tapped: vent id (String) -> unix time it is ready again.
var vent_ready := {}
## Contracts from the Quartermaster: {kind, title, goal, progress, reward_cash, reward_parts, reward_xp}.
var contracts: Array = []        # accepted (max MAX_CONTRACTS)
var contract_offers: Array = []  # on the board

const MAX_CONTRACTS := 3
const CONTRACT_KINDS := {
	"kill":    {"title": "Thin the raiders",    "fmt": "Defeat %d raiders",           "min": 10, "max": 18, "weight": 1.0},
	"camp":    {"title": "Break their camps",   "fmt": "Clear %d raider camps",       "min": 2,  "max": 3,  "weight": 3.5},
	"event":   {"title": "Answer the call",     "fmt": "Complete %d world event(s)",  "min": 1,  "max": 2,  "weight": 6.0},
	"captain": {"title": "Wanted: a captain",   "fmt": "Defeat %d Raider Captain(s)", "min": 1,  "max": 1,  "weight": 8.0},
	"salvage": {"title": "Scrap drive",         "fmt": "Salvage %d items",            "min": 4,  "max": 6,  "weight": 0.8},
	"wolf":    {"title": "Cull the ice-wolves", "fmt": "Defeat %d ice-wolves",        "min": 6,  "max": 10, "weight": 1.3},
}
var ammo := {"pistol": 60, "smg": 120, "rifle": 90, "shotgun": 24}
var cash := 0
var xp := 0
var level := 1
var save_name := "Player"


func active_weapon() -> Dictionary:
	return slots[active]


func xp_to_next() -> int:
	return 100 + (level - 1) * 75


## Returns true if the player levelled up.
func add_xp(amount: int) -> bool:
	xp += amount
	var leveled := false
	while xp >= xp_to_next():
		xp -= xp_to_next()
		level += 1
		leveled = true
	changed.emit()
	return leveled


## Puts a weapon in an empty slot, else the backpack. Returns false if there is no room.
func add_weapon(w: Dictionary) -> bool:
	if not w.has("in_mag"):
		w.in_mag = w.mag
	for i in slots.size():
		if slots[i].is_empty():
			slots[i] = w
			changed.emit()
			return true
	if backpack.size() >= BACKPACK_SIZE:
		return false
	backpack.append(w)
	changed.emit()
	return true


## Weapons or gear. Gear goes straight into an empty gear slot, else the backpack.
func add_item(item: Dictionary) -> bool:
	if not Gear.is_gear(item):
		return add_weapon(item)
	if gear.get(item.slot, {}).is_empty():
		gear[item.slot] = item
		changed.emit()
		return true
	if backpack.size() >= BACKPACK_SIZE:
		return false
	backpack.append(item)
	changed.emit()
	return true


func has_room() -> bool:
	return backpack.size() < BACKPACK_SIZE or slots.has({})


## Every equipped item (both weapon slots and all gear slots).
func equipped() -> Array:
	var out: Array = [slots[0], slots[1]]
	for s in Gear.SLOTS:
		out.append(gear.get(s, {}))
	return out


## Average Power of the equipment slots (two weapons + every gear slot).
func power() -> int:
	var total := 0
	var eq := equipped()
	for item in eq:
		total += Gear.power(item)
	return roundi(float(total) / eq.size())


func unequip_gear(slot: String) -> bool:
	if gear.get(slot, {}).is_empty() or backpack.size() >= BACKPACK_SIZE:
		return false
	backpack.append(gear[slot])
	gear[slot] = {}
	changed.emit()
	return true


func salvage(index: int) -> int:
	if index < 0 or index >= backpack.size():
		return 0
	var value := Gear.salvage_value(backpack[index])
	# Shards come back out of a salvaged weapon.
	for k in Shards.weapon_socketed(backpack[index]):
		if k != "":
			add_shard(k)
	backpack.remove_at(index)
	parts += value
	contract_progress("salvage")
	changed.emit()
	return value


# ---------------------------------------------------------------- contracts
func _roll_contract(rng: RandomNumberGenerator) -> Dictionary:
	var kind: String = CONTRACT_KINDS.keys()[rng.randi() % CONTRACT_KINDS.size()]
	var k: Dictionary = CONTRACT_KINDS[kind]
	var goal := rng.randi_range(k.min, k.max)
	var value: float = goal * k.weight * (1.0 + 0.15 * (level - 1))
	return {
		"kind": kind, "title": k.title, "goal": goal, "progress": 0,
		"text": k.fmt % goal,
		"reward_cash": int(10.0 * value), "reward_parts": int(3.0 * value), "reward_xp": int(12.0 * value),
	}


## Fill the board up to three offers.
func refresh_offers() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	while contract_offers.size() < 3:
		contract_offers.append(_roll_contract(rng))
	changed.emit()


func accept_contract(index: int) -> bool:
	if index < 0 or index >= contract_offers.size() or contracts.size() >= MAX_CONTRACTS:
		return false
	contracts.append(contract_offers[index])
	contract_offers.remove_at(index)
	refresh_offers()
	return true


## Daily/weekly bounty board state (see Bounties): {day, week, daily: [...], weekly: [...]}.
var bounties := {}


## Roll the board over if the day or week changed (server clock when online).
func refresh_bounties() -> void:
	if Bounties.refresh(bounties, Net.server_time()):
		changed.emit()


## Pays out one finished bounty. Returns the reward, or {} if it isn't claimable.
func claim_bounty(b: Dictionary) -> Dictionary:
	if b.claimed or int(b.progress) < int(b.goal):
		return {}
	var r := Bounties.reward(b, level)
	b.claimed = true
	cash += int(r.cash)
	parts += int(r.parts)
	heatcore += int(r.heatcore)
	catalysts += int(r.catalysts)
	r.leveled = add_xp(int(r.xp))
	changed.emit()
	return r


## Called by gameplay hooks. Returns contracts and bounties that just became complete.
func contract_progress(kind: String, amount := 1) -> Array:
	refresh_bounties()
	var done := Bounties.progress(bounties, kind, amount)
	for c in contracts:
		if c.kind == kind and int(c.progress) < int(c.goal):
			c.progress = mini(int(c.goal), int(c.progress) + amount)
			if int(c.progress) >= int(c.goal):
				done.append(c)
	if not done.is_empty() or contracts.any(func(c): return c.kind == kind):
		changed.emit()
	return done


func claimable() -> Array:
	return contracts.filter(func(c): return int(c.progress) >= int(c.goal))


## Pays out every completed contract. Returns [cash, parts, xp, count, leveled_up].
func claim_contracts() -> Array:
	var cash_sum := 0
	var parts_sum := 0
	var xp_sum := 0
	var n := 0
	for c in claimable():
		cash_sum += int(c.reward_cash)
		parts_sum += int(c.reward_parts)
		xp_sum += int(c.reward_xp)
		n += 1
		contracts.erase(c)
	cash += cash_sum
	parts += parts_sum
	var leveled := add_xp(xp_sum) if xp_sum > 0 else false
	changed.emit()
	return [cash_sum, parts_sum, xp_sum, n, leveled]


## Raise an item one rarity with heatcore. Returns "" on success, else the reason.
func infuse(item: Dictionary) -> String:
	var cost := Gear.infuse_cost(item)
	if cost.is_empty():
		return "It's already Legendary. Nothing left to burn into it."
	if heatcore < int(cost[0]) or parts < int(cost[1]):
		return "That takes %d heatcore and %d parts. You have %d and %d." % [cost[0], cost[1], heatcore, parts]
	heatcore -= int(cost[0])
	parts -= int(cost[1])
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	Gear.apply_infusion(item, rng)
	changed.emit()
	return ""


func add_heatcore(amount: int) -> void:
	heatcore += amount
	changed.emit()


## Drill rig kits by size ("small", "large"); deployed with J / Shift+J.
var drills := {"small": 1, "large": 0}


func add_drill(size: String, n := 1) -> void:
	if drills.has(size):
		drills[size] = int(drills[size]) + n
		changed.emit()


## Glider pad kits (L sets one down for ten minutes).
var pads := 2


func take_drill(size: String) -> bool:
	if int(drills.get(size, 0)) <= 0:
		return false
	drills[size] = int(drills[size]) - 1
	changed.emit()
	return true


## True if the last successful upgrade() hit a frostmark (two steps for one).
var last_frostmark := false
## Frostmark catalysts: burn one on an upgrade to raise the frostmark chance.
var catalysts := 0


## Upgrade an equipped item (by reference) at a bench. Never fails once paid; with luck
## (a frostmark) it takes an extra step. Returns "" on success, else the reason.
func upgrade(item: Dictionary, use_catalyst := false, rng: RandomNumberGenerator = null) -> String:
	last_frostmark = false
	var cost := Gear.upgrade_cost(item)
	if cost.is_empty():
		return "Already at max upgrade (+%d)." % Gear.MAX_UPGRADES
	if parts < int(cost[0]) or cash < int(cost[1]):
		return "Need %d parts and $%d." % [cost[0], cost[1]]
	if use_catalyst and catalysts <= 0:
		return "You have no frostmark catalysts."
	parts -= int(cost[0])
	cash -= int(cost[1])
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var chance := Gear.CATALYST_CHANCE if use_catalyst else Gear.FROSTMARK_CHANCE
	if use_catalyst:
		catalysts -= 1
	Gear.apply_upgrade(item)
	if Gear.upgrades(item) < Gear.MAX_UPGRADES and rng.randf() < chance:
		Gear.apply_upgrade(item)
		last_frostmark = true
	changed.emit()
	return ""


# ---------------------------------------------------------------- shards
## Loose shards: key (see Shards) -> count.
var shards := {}
## Rig ability harness: rig id -> [key, key] ("" = empty socket).
var rig_shards := {}


func shard_count(key: String) -> int:
	return int(shards.get(key, 0))


func add_shard(key: String, n := 1) -> void:
	if not Shards.valid(key):
		return
	shards[key] = shard_count(key) + n
	changed.emit()


func _take_shard(key: String, n := 1) -> bool:
	if shard_count(key) < n:
		return false
	shards[key] = shard_count(key) - n
	if int(shards[key]) <= 0:
		shards.erase(key)
	return true


## Loose shard keys, strongest first.
func shard_keys() -> Array:
	var keys := shards.keys()
	keys.sort_custom(func(a, b): return Shards.rank_of(a) > Shards.rank_of(b) or (Shards.rank_of(a) == Shards.rank_of(b) and a < b))
	return keys


## Three of a kind -> one of the next rank. Returns "" or the reason.
func merge_shards(key: String) -> String:
	var r := Shards.rank_of(key)
	if r >= Shards.MAX_RANK:
		return "%s is already the top rank." % Shards.name_of(key)
	if shard_count(key) < 3:
		return "Merging takes 3 of the same shard (you have %d)." % shard_count(key)
	if parts < Shards.merge_cost(r):
		return "Merging costs %d parts." % Shards.merge_cost(r)
	parts -= Shards.merge_cost(r)
	_take_shard(key, 3)
	add_shard(Shards.make(Shards.colors_of(key), r + 1))
	return ""


## Two single-colour shards of the same rank and different colours -> one hybrid.
func fuse_shards(a: String, b: String) -> String:
	if Shards.is_hybrid(a) or Shards.is_hybrid(b):
		return "Only single-colour shards can be fused."
	if Shards.colors_of(a) == Shards.colors_of(b):
		return "Fuse two different colours (merge three of one colour instead)."
	if Shards.rank_of(a) != Shards.rank_of(b):
		return "Both shards must be the same rank."
	if shard_count(a) < 1 or shard_count(b) < 1:
		return "You don't have both shards."
	var r := Shards.rank_of(a)
	if parts < Shards.fuse_cost(r):
		return "Fusing costs %d parts." % Shards.fuse_cost(r)
	parts -= Shards.fuse_cost(r)
	_take_shard(a)
	_take_shard(b)
	add_shard(Shards.make(Shards.colors_of(a) + Shards.colors_of(b), r))
	return ""


## Put a loose shard into weapon slot `wi` (0/1), socket `si`. A shard already there goes back
## to the stash. Returns "" or the reason.
func socket_weapon(wi: int, si: int, key: String) -> String:
	var w: Dictionary = slots[wi] if wi >= 0 and wi < slots.size() else {}
	if w.is_empty():
		return "No weapon in that slot."
	var s := Shards.weapon_socketed(w)
	if si < 0 or si >= s.size():
		return "That weapon has %d socket(s)." % s.size()
	if not _take_shard(key):
		return "You don't have that shard."
	if s[si] != "":
		add_shard(s[si])
	s[si] = key
	w.socketed = s
	changed.emit()
	return ""


func unsocket_weapon(wi: int, si: int) -> void:
	var w: Dictionary = slots[wi] if wi >= 0 and wi < slots.size() else {}
	var s := Shards.weapon_socketed(w)
	if si < 0 or si >= s.size() or s[si] == "":
		return
	add_shard(s[si])
	s[si] = ""
	w.socketed = s
	changed.emit()


func rig_socketed(rig: String) -> Array:
	var s = rig_shards.get(rig, [])
	var out: Array = []
	for i in Shards.ABILITY_SOCKETS:
		out.append(str(s[i]) if s is Array and i < s.size() else "")
	return out


func socket_rig(rig: String, si: int, key: String) -> String:
	var s := rig_socketed(rig)
	if si < 0 or si >= s.size():
		return "Bad socket."
	if not _take_shard(key):
		return "You don't have that shard."
	if s[si] != "":
		add_shard(s[si])
	s[si] = key
	rig_shards[rig] = s
	changed.emit()
	return ""


func unsocket_rig(rig: String, si: int) -> void:
	var s := rig_socketed(rig)
	if si < 0 or si >= s.size() or s[si] == "":
		return
	add_shard(s[si])
	s[si] = ""
	rig_shards[rig] = s
	changed.emit()


## Strength (in ranks) of one colour socketed in a rig's ability harness.
func rig_shard_bonus(rig: String, color: String) -> float:
	var total := 0.0
	for k in rig_socketed(rig):
		total += float(Shards.strength(k).get(color, 0.0))
	return total


func equip_from_backpack(index: int, slot := -1) -> void:
	if index < 0 or index >= backpack.size():
		return
	if Gear.is_gear(backpack[index]):
		var g: Dictionary = backpack[index]
		backpack.remove_at(index)
		if not gear.get(g.slot, {}).is_empty():
			backpack.append(gear[g.slot])
		gear[g.slot] = g
		changed.emit()
		return
	if slot < 0:
		slot = active
	var w: Dictionary = backpack[index]
	backpack.remove_at(index)
	if not slots[slot].is_empty():
		backpack.append(slots[slot])
	slots[slot] = w
	changed.emit()


func remove_backpack(index: int) -> Dictionary:
	if index < 0 or index >= backpack.size():
		return {}
	var w: Dictionary = backpack[index]
	backpack.remove_at(index)
	changed.emit()
	return w


func add_ammo(type: String, amount: int) -> void:
	ammo[type] = mini(int(ammo.get(type, 0)) + amount, MAX_AMMO.get(type, 999))
	changed.emit()


func swap() -> void:
	active = 1 - active
	if slots[active].is_empty():
		active = 1 - active
	changed.emit()


# ---------------------------------------------------------------- persistence
func _path() -> String:
	var safe := save_name.validate_filename().to_lower()
	# Signed-in accounts get their own local backup file, separate from guest saves.
	if CloudSave.active():
		return "user://icerise_acct_%s.save" % CloudSave.username.validate_filename().to_lower()
	return "user://icerise_%s.save" % safe


## Chosen rig, saved with progress so it follows cloud accounts ("" = use local setting).
var rig_id := ""
## Per-rig progress: rig id -> [level, xp into that level]. Missing = Rig.start_level, 0 xp.
var rig_xp := {}

const SAVE_KEYS := ["slots", "active", "backpack", "ammo", "cash", "xp", "level", "gear",
	"parts", "contracts", "contract_offers", "rig_id", "heatcore", "vent_ready", "rig_xp", "perks", "rime",
	"shards", "rig_shards", "catalysts", "drills", "pads", "bounties"]


func rig_level(id: String) -> int:
	var t = rig_xp.get(id)
	return int(t[0]) if t is Array and t.size() == 2 else Rig.start_level(id)


func rig_progress(id: String) -> int:
	var t = rig_xp.get(id)
	return int(t[1]) if t is Array and t.size() == 2 else 0


func spec_unlocked(id: String) -> bool:
	var parent := Rig.parent_of(id)
	return parent == "" or rig_level(parent) >= Rig.BASE_CAP


## Adds rig XP; returns how many levels were gained (stops at the rig's cap). XP earned by
## a capped specialization goes to Rime Ranks instead (see add_rime_xp).
func add_rig_xp(id: String, amount: int) -> int:
	var lvl := rig_level(id)
	var cap := Rig.cap_of(id)
	if lvl >= cap:
		if Rig.is_spec_id(id):
			add_rime_xp(amount)
		return 0
	var cur := rig_progress(id) + amount
	var gained := 0
	while lvl < cap and cur >= Rig.xp_needed(lvl):
		cur -= Rig.xp_needed(lvl)
		lvl += 1
		gained += 1
	if lvl >= cap:
		if Rig.is_spec_id(id) and cur > 0:
			add_rime_xp(cur)
		cur = 0
	rig_xp[id] = [lvl, cur]
	return gained


# ---------------------------------------------------------------- perks
## spec id -> [perk ids]
var perks := {}


func chosen_perks(spec_id: String) -> Array:
	var a = perks.get(spec_id, [])
	return a if a is Array else []


func perk_points(spec_id: String) -> int:
	return Perks.level_points(rig_level(spec_id)) + int(rime.get("points", 0))


func perk_points_used(spec_id: String) -> int:
	var used := 0
	for pid in chosen_perks(spec_id):
		var p := Perks.find(spec_id, str(pid))
		if not p.is_empty():
			used += Perks.cost(p)
	return used


## Buys or refunds a perk. Returns "" on success, else the reason.
func toggle_perk(spec_id: String, perk_id: String) -> String:
	var p := Perks.find(spec_id, perk_id)
	if p.is_empty():
		return "Unknown perk."
	var chosen := chosen_perks(spec_id).duplicate()
	if perk_id in chosen:
		chosen.erase(perk_id)
	else:
		if perk_points_used(spec_id) + Perks.cost(p) > perk_points(spec_id):
			return "Not enough perk points (%d needed, %d free)." % [Perks.cost(p), perk_points(spec_id) - perk_points_used(spec_id)]
		chosen.append(perk_id)
	perks[spec_id] = chosen
	changed.emit()
	return ""


# ---------------------------------------------------------------- Rime Ranks
## {rank, xp, hands: [[card ids]...] waiting to be picked, power, points}
var rime := {"rank": 0, "xp": 0, "hands": [], "power": 0.0, "points": 0}


## Returns the number of ranks gained; each queues a hand of 4 cards to pick from.
func add_rime_xp(amount: int) -> int:
	var rank := int(rime.get("rank", 0))
	var cur := int(rime.get("xp", 0)) + amount
	var gained := 0
	var rng := RandomNumberGenerator.new()
	var hands: Array = rime.get("hands", [])
	while cur >= Perks.rank_xp(rank):
		cur -= Perks.rank_xp(rank)
		rank += 1
		gained += 1
		hands.append(Perks.draw(rank, rng))
	rime.rank = rank
	rime.xp = cur
	rime.hands = hands
	return gained


func rime_pending() -> int:
	return (rime.get("hands", []) as Array).size()


## Keep card `index` of the oldest waiting hand. Returns the card dict ({} if none).
func pick_rime_card(index: int) -> Dictionary:
	var hands: Array = rime.get("hands", [])
	if hands.is_empty():
		return {}
	var hand: Array = hands.pop_front()
	var c := Perks.card(str(hand[clampi(index, 0, hand.size() - 1)]))
	match c.get("id", ""):
		"power": rime.power = float(rime.get("power", 0.0)) + Perks.RANK_POWER
		"power3": rime.power = float(rime.get("power", 0.0)) + Perks.RANK_POWER * 3.0
		"point": rime.points = int(rime.get("points", 0)) + 1
		"point2": rime.points = int(rime.get("points", 0)) + 2
		"cash": cash += 400
		"cash2000": cash += 2000
		"parts": parts += 60
		"heatcore": heatcore += 3
		"heatcore10": heatcore += 10
	rime.hands = hands
	changed.emit()
	return c


## Everything that is saved, as one Dictionary (local file and cloud use the same shape).
func to_dict() -> Dictionary:
	var d := {"saved_at": Time.get_unix_time_from_system()}
	for k in SAVE_KEYS:
		d[k] = get(k)
	return d.duplicate(true)


func from_dict(d: Dictionary) -> void:
	slots = d.get("slots", slots)
	active = int(d.get("active", 0))
	backpack = d.get("backpack", [])
	ammo = d.get("ammo", ammo)
	cash = int(d.get("cash", 0))
	xp = int(d.get("xp", 0))
	level = int(d.get("level", 1))
	parts = int(d.get("parts", 0))
	heatcore = int(d.get("heatcore", 0))
	vent_ready = d.get("vent_ready", {})
	contracts = d.get("contracts", [])
	contract_offers = d.get("contract_offers", [])
	rig_id = str(d.get("rig_id", ""))
	var rx = d.get("rig_xp", {})
	rig_xp = rx if rx is Dictionary else {}
	var pk = d.get("perks", {})
	perks = pk if pk is Dictionary else {}
	var sh = d.get("shards", {})
	shards = {}
	if sh is Dictionary:
		for k in sh:
			if Shards.valid(str(k)) and int(sh[k]) > 0:
				shards[str(k)] = int(sh[k])
	var rs = d.get("rig_shards", {})
	rig_shards = rs if rs is Dictionary else {}
	catalysts = int(d.get("catalysts", 0))
	var dr = d.get("drills", null)
	drills = {"small": 1, "large": 0}   # saves from before drills get one starter kit
	if dr is Dictionary:
		for k in drills:
			drills[k] = maxi(0, int(dr.get(k, 0)))
	pads = maxi(0, int(d.get("pads", 2)))   # older saves get the two starter kits
	var bo = d.get("bounties", {})
	bounties = bo if bo is Dictionary else {}
	var rm = d.get("rime", {})
	rime = {"rank": 0, "xp": 0, "hands": [], "power": 0.0, "points": 0}
	if rm is Dictionary:
		rime.merge(rm, true)
	# Saves from before rig levels: start each base rig near the player's level so nobody
	# loses abilities they already had (specializations still have to be earned).
	if not d.has("rig_xp") and level > 1:
		for b in Rig.SPECS:
			rig_xp[b] = [clampi(level, 1, Rig.BASE_CAP - 1), 0]
	var g: Dictionary = d.get("gear", {})
	for s in Gear.SLOTS:
		gear[s] = g.get(s, {})


## Saves locally, and queues a cloud save when signed in online.
func save() -> void:
	var d := to_dict()
	var cfg := ConfigFile.new()
	for k in d:
		cfg.set_value("inv", k, d[k])
	cfg.save(_path())
	CloudSave.queue(d)


func _load_local() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(_path()) != OK:
		return {}
	var d := {}
	for k in cfg.get_section_keys("inv"):
		d[k] = cfg.get_value("inv", k)
	return d


func load_or_default() -> void:
	var local := _load_local()
	var d: Dictionary = CloudSave.choose(local) if CloudSave.active() else local
	if not d.is_empty():
		from_dict(d)
	if slots[0].is_empty() and slots[1].is_empty():
		add_weapon(GameData.starter_weapon())
	changed.emit()
