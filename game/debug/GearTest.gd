extends Node
## Debug builds only (`-- --autoplay=solo --name=GearTest --geartest`): checks the seven
## gear slots, damage types and resists, medkit, trinkets, the +7 bench with frostmarks,
## and shards (merge, fuse, sockets, effects). Prints [GT] lines, saves two screenshots, quits.

var world: Node
var _t := 0.0
var _step := 0


func _ready() -> void:
	world = get_parent()


func _process(delta: float) -> void:
	if not world.world_ready or world.local_player == null:
		return
	_t += delta
	var p: Player = world.local_player
	var inv := p.inventory
	match _step:
		0:
			if _t < 3.0:
				return
			_rolls()
			_combat(p, inv)
			_bench(inv)
			_shards(p, inv)
			_save_roundtrip(inv)
			world.hud.toggle_shards()
			_step = 1
			_t = 0.0
		1:
			if _t < 1.0:
				return
			get_viewport().get_texture().get_image().save_png("user://geartest_shards.png")
			print("[GT] shard panel visible=%s %s" % [world.hud._shards.visible, ProjectSettings.globalize_path("user://geartest_shards.png")])
			world.hud.toggle_shards()
			world.hud.toggle_inventory()
			_step = 2
			_t = 0.0
		2:
			if _t < 1.0:
				return
			get_viewport().get_texture().get_image().save_png("user://geartest_inventory.png")
			print("[GT] inventory %s" % ProjectSettings.globalize_path("user://geartest_inventory.png"))
			print("[GT] done")
			get_tree().quit()
			set_process(false)


func _rolls() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var by_slot := {}
	var bad := []
	for i in 700:
		var g := Gear.roll_gear(rng, 10)
		by_slot[g.slot] = by_slot.get(g.slot, 0) + 1
		var keys: Array = g.stats.keys()
		match g.slot:
			"helm":
				if not keys.any(func(k): return k.begins_with("resist_")):
					bad.append("helm without resist")
			"trinket":
				if not keys.any(func(k): return k in Gear.TRIGGERS):
					bad.append("trinket without trigger")
			"medkit":
				if not ("heal_power" in keys and "health_regen" in keys):
					bad.append("medkit missing primary")
		if g.slot != "medkit" and "heal_power" in keys:
			bad.append("heal_power on " + g.slot)
		if g.slot != "trinket" and keys.any(func(k): return k in Gear.TRIGGERS):
			bad.append("trigger on " + g.slot)
	print("[GT] gear by slot=%s problems=%s" % [by_slot, bad.slice(0, 5)])
	var elem := 0
	var rare := 0
	var sockets := {}
	for i in 400:
		var w := GameData.roll_weapon(rng, 10, 2)
		rare += 1
		if w.has("element"):
			elem += 1
		sockets[int(w.rarity)] = Shards.weapon_sockets(w)
	print("[GT] rare+ weapons with an element: %d/%d (expect ~40%%), sockets by rarity=%s starter sockets=%d element=%s" % [
		elem, rare, sockets, Shards.weapon_sockets(GameData.starter_weapon()), GameData.starter_weapon().get("element", "-")])


func _combat(p: Player, inv: Inventory) -> void:
	# Helm with frost resist.
	inv.gear["helm"] = {"id": "t_helm", "slot": "helm", "rarity": 2, "level": 10, "maker": "halvard", "name": "Test Helm", "stats": {"resist_frost": 0.3}, "upgrades": 0}
	inv.gear["trinket"] = {"id": "t_trk", "slot": "trinket", "rarity": 2, "level": 10, "maker": "lumen", "name": "Test Trinket", "stats": {"kill_heal": 20.0}, "upgrades": 0}
	inv.gear["medkit"] = {"id": "t_med", "slot": "medkit", "rarity": 2, "level": 10, "maker": "lumen", "name": "Test Medkit", "stats": {"heal_power": 15.0, "health_regen": 0.0}, "upgrades": 0}
	inv.changed.emit()
	print("[GT] resist frost=%.2f kinetic=%.2f perk kill_heal=%.1f equipped=%d power=%d" % [p.resist_vs("frost"), p.resist_vs("kinetic"), p.perk("kill_heal"), inv.equipped().size(), inv.power()])
	var losses := {}
	for t in ["kinetic", "frost"]:
		p.shield = 0.0
		p.health = p.max_health
		p.take_damage(20.0, p.global_position + Vector3(10, 0, 0), t)
		losses[t] = snappedf(p.max_health - p.health, 0.01)
	print("[GT] 20 dmg -> kinetic lost %.2f, frost lost %.2f (expect frost 30%% less), last_hit=%s" % [losses.kinetic, losses.frost, p.last_hit_type])
	p.health = 40.0
	p.grant_xp(1, 0, true)
	print("[GT] trinket kill heal: hp=%d (expect 60)" % int(p.health))
	p.health = 30.0
	var used := p.use_medkit()
	var hp1 := p.health
	var again := p.use_medkit()
	print("[GT] medkit: used=%s hp=%d (expect 80) second=%s cooldown=%.1f" % [used, int(hp1), again, p.medkit_cooldown_left()])
	# Enemy resists.
	var wolf := Enemy.new()
	wolf.kind = "wolf"
	var alpha := Enemy.new()
	alpha.kind = "wolf"
	alpha.elite = true
	var raider := Enemy.new()
	print("[GT] mult wolf frost=%.2f heat=%.2f  alpha kinetic=%.2f  raider toxin=%.2f kinetic=%.2f  attack wolf=%s captain(l6)=%s raider=%s" % [
		DamageType.enemy_mult(wolf, "frost"), DamageType.enemy_mult(wolf, "heat"), DamageType.enemy_mult(alpha, "kinetic"),
		DamageType.enemy_mult(raider, "toxin"), DamageType.enemy_mult(raider, "kinetic"),
		DamageType.enemy_attack("wolf", false, 3), DamageType.enemy_attack("raider", true, 6), DamageType.enemy_attack("raider", false, 9)])
	wolf.free()
	alpha.free()
	raider.free()


func _bench(inv: Inventory) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var marks := 0
	var ups := 0
	for i in 300:
		var item := {"id": "b%d" % i, "slot": "core", "rarity": 0, "level": 1, "maker": "halvard", "name": "b", "stats": {"shield": 10.0}, "upgrades": 0}
		while Gear.upgrades(item) < Gear.MAX_UPGRADES:
			inv.cash = 1000000
			inv.parts = 1000000
			if inv.upgrade(item, false, rng) != "":
				break
			ups += 1
			if inv.last_frostmark:
				marks += 1
	var cat_marks := 0
	inv.catalysts = 200
	for i in 200:
		var item := {"id": "c%d" % i, "slot": "core", "rarity": 0, "level": 1, "maker": "halvard", "name": "c", "stats": {"shield": 10.0}, "upgrades": 0}
		inv.upgrade(item, true, rng)
		if inv.last_frostmark:
			cat_marks += 1
	var maxed := {"id": "m", "slot": "core", "rarity": 0, "level": 1, "maker": "halvard", "name": "m", "stats": {"shield": 10.0}, "upgrades": 7}
	print("[GT] bench: frostmarks %d/%d upgrades (expect ~10%%), with catalyst %d/200 (expect ~50%%), catalysts left=%d, at +7: '%s' no-catalyst: '%s'" % [
		marks, ups, cat_marks, inv.catalysts, inv.upgrade(maxed), _no_cat(inv)])
	inv.cash = 5000
	inv.parts = 500


func _no_cat(inv: Inventory) -> String:
	inv.catalysts = 0
	var item := {"id": "n", "slot": "core", "rarity": 0, "level": 1, "maker": "halvard", "name": "n", "stats": {"shield": 10.0}, "upgrades": 0}
	return inv.upgrade(item, true)


func _shards(p: Player, inv: Inventory) -> void:
	inv.shards = {}
	inv.rig_shards = {}
	inv.add_shard("frost|1", 3)
	print("[GT] merge: '%s' -> %s" % [inv.merge_shards("frost|1"), inv.shards])
	inv.add_shard("ember|2")
	print("[GT] fuse same colour: '%s'" % inv.fuse_shards("frost|2", "frost|2"))
	print("[GT] fuse: '%s' -> %s name=%s" % [inv.fuse_shards("frost|2", "ember|2"), inv.shards, Shards.name_of("ember+frost|2")])
	var w: Dictionary = inv.slots[0]
	var mag0 := Shards.weapon_mag(w)
	var dm0 := Shards.weapon_damage_mult(w)
	print("[GT] socket hybrid in weapon 1: '%s' sockets=%s dmg x%.3f -> x%.3f mag %d -> %d" % [
		inv.socket_weapon(0, 0, "ember+frost|2"), Shards.weapon_socketed(w), dm0, Shards.weapon_damage_mult(w), mag0, Shards.weapon_mag(w)])
	print("[GT] socket missing shard: '%s'" % inv.socket_weapon(0, 0, "gale|5"))
	inv.unsocket_weapon(0, 0)
	print("[GT] unsocket -> stash %s" % [inv.shards])
	inv.add_shard("frost|4")
	inv.add_shard("ember|3")
	var cd0 := p.stat("cooldown")
	var pw0 := p.rig.ability_power()
	inv.socket_rig(p.rig.id, 0, "frost|4")
	inv.socket_rig(p.rig.id, 1, "ember|3")
	print("[GT] harness %s: cooldown %.3f -> %.3f (expect +0.10) ability power %.2f -> %.2f (expect 1.12) area %.2f" % [
		inv.rig_socketed(p.rig.id), cd0, p.stat("cooldown"), pw0, p.rig.ability_power(), p.rig.ability_area()])
	print("[GT] describe weapon=%s | abilities=%s" % [Shards.describe("frost+gale|3", true), Shards.describe("frost+gale|3", false)])
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ranks := {}
	for i in 500:
		var k := Shards.roll(rng, 3)
		ranks[Shards.rank_of(k)] = ranks.get(Shards.rank_of(k), 0) + 1
	print("[GT] roll(max 3) ranks=%s" % [ranks])
	inv.add_shard("gale|1", 4)


func _save_roundtrip(inv: Inventory) -> void:
	var d := inv.to_dict()
	var copy := Inventory.new()
	copy.from_dict(d)
	print("[GT] roundtrip shards=%s rig_shards=%s catalysts=%d helm=%s gear slots=%d" % [
		copy.shards, copy.rig_shards, copy.catalysts, copy.gear.helm.get("name", "-"), copy.gear.size()])
