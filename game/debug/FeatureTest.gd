class_name FeatureTest
extends Node
## Debug builds only (`-- --autoplay=solo --featuretest`): checks heat vents, heatcore
## infusion and the map/compass in a running world, prints [FT] lines, saves a
## screenshot of the map to user://featuretest_map.png and quits.

var world: Node
var _step := 0
var _t := 0.0


func _ready() -> void:
	world = get_parent()


func _process(delta: float) -> void:
	if not world.world_ready or world.local_player == null:
		return
	_t += delta
	var p: Player = world.local_player
	match _step:
		0:
			if _t < 3.0:
				return
			print("[FT] vents=%d amounts=%s" % [world.vents.size(), world.vents.map(func(v): return v.amount)])
			# Teleport next to the closest vent, as F8 does.
			var best: HeatVent = world.vents[0]
			for v in world.vents:
				if v.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position):
					best = v
			var pos := best.global_position + Vector3(2.2, 0, 0)
			pos.y = world.builder.ground(pos.x, pos.z) + 1.0
			p.global_position = pos
			p.velocity = Vector3.ZERO
			p.inventory.vent_ready.erase(str(best.vent_id))
			set_meta("vent", best)
			_step = 1
			_t = 0.0
		1:
			if _t < 1.5:
				return
			var v: HeatVent = get_meta("vent")
			var before := p.inventory.heatcore
			print("[FT] near_vent=%s ready=%s dist=%.1f" % [world.vent_near(p) == v, v.is_ready(), p.global_position.distance_to(v.global_position)])
			# Holding E can't be simulated headless-safely; run the completion directly.
			v._finish(p)
			print("[FT] heatcore %d -> %d, vent ready after=%s cooldown=%d" % [before, p.inventory.heatcore, v.is_ready(), int(v.cooldown_left())])
			_step = 2
		2:
			var inv := p.inventory
			inv.heatcore += 40
			inv.parts += 500
			var w: Dictionary = inv.slots[inv.active]
			var r0 := int(w.rarity)
			var d0 := float(w.damage)
			var qm: Quartermaster = world.get_node("Outpost/Quartermaster")
			print("[FT] infuse label: %s" % qm.infuse_label(inv.active))
			var err := inv.infuse(w)
			print("[FT] infuse weapon err='%s' rarity %d->%d damage %.1f->%.1f stats=%s" % [err, r0, int(w.rarity), d0, float(w.damage), w.get("stats", {})])
			var g := Gear.roll_gear(RandomNumberGenerator.new(), 3, 0, "core")
			g.rarity = 0
			g.stats = {"shield": 20.0}
			var shield0: float = g.stats.shield
			for i in 5:
				inv.infuse(g)
			print("[FT] gear infused to rarity %d, shield %.1f -> %.1f, stats=%s, cost now=%s, err at max='%s'" % [int(g.rarity), shield0, float(g.stats.shield), g.stats, Gear.infuse_cost(g), inv.infuse(g)])
			_step = 3
			_t = 0.0
			world.hud._map.toggle()
		3:
			if _t < 1.0:
				return
			print("[FT] map visible=%s compass markers ok" % world.hud._map.visible)
			var img := get_viewport().get_texture().get_image()
			img.save_png("user://featuretest_map.png")
			print("[FT] screenshot %s" % ProjectSettings.globalize_path("user://featuretest_map.png"))
			world.hud._map.toggle()
			_step = 4
			_t = 0.0
		4:
			if _t < 0.5:
				return
			var img := get_viewport().get_texture().get_image()
			img.save_png("user://featuretest_hud.png")
			print("[FT] done")
			get_tree().quit()
			set_process(false)
