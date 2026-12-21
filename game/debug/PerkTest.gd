extends Node
## Debug builds only (`-- --autoplay=solo --perktest`): checks perk points, perk effects,
## Rime Ranks and ultimate decay. Prints [PT] lines, saves user://perktest_panel.png, quits.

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
			inv.perks = {}
			inv.rime = {"rank": 0, "xp": 0, "hands": [], "power": 0.0, "points": 0}
			inv.rig_xp["bulwark"] = [Rig.BASE_CAP, 0]
			inv.rig_xp["glacier"] = [Rig.BASE_CAP, 0]
			p.set_rig("glacier", false)
			print("[PT] glacier lvl=%d points=%d used=%d hp=%d resist=%.2f" % [p.rig.level, inv.perk_points("glacier"), inv.perk_points_used("glacier"), int(p.max_health), p.stat("damage_resist")])
			print("[PT] buy tier1 permafrost: '%s'" % inv.toggle_perk("glacier", "gl_permafrost"))
			print("[PT] buy tier2 rimeskin (too expensive): '%s'" % inv.toggle_perk("glacier", "gl_rimeskin"))
			print("[PT] after: hp=%d used=%d fx=%s" % [int(p.max_health), inv.perk_points_used("glacier"), p.perk_fx])
			inv.rig_xp["glacier"] = [Rig.SPEC_CAP, 0]
			p.rig.level = Rig.SPEC_CAP
			print("[PT] at cap: points=%d" % inv.perk_points("glacier"))
			for id in ["gl_rimeskin", "gl_thaw", "gl_glacial_will", "gl_ice_age"]:
				print("[PT] buy %s: '%s' used=%d" % [id, inv.toggle_perk("glacier", id), inv.perk_points_used("glacier")])
			print("[PT] fx=%s resist=%.2f hp=%d" % [p.perk_fx, p.stat("damage_resist"), int(p.max_health)])
			# hit_resist stacking: three identical hits should hurt less each time.
			p.shield = 0.0
			p.health = p.max_health
			var hp := p.health
			var losses := []
			for i in 3:
				p.take_damage(20.0, p.global_position + Vector3(10, 0, 0))
				losses.append(snappedf(hp - p.health, 0.01))
				hp = p.health
			print("[PT] hit_resist losses=%s" % [losses])
			# kill effects
			p.health = 50.0
			p.shield = 0.0
			p.grant_xp(10, 0, true)
			print("[PT] kill: hp=%d (expect +18) shield=%d (expect 35)" % [int(p.health), int(p.shield)])
			# Rime Ranks
			var need := Perks.rank_xp(0) + Perks.rank_xp(1) + 5
			p.grant_xp(need, 0, false)
			print("[PT] rime rank=%d xp=%d pending=%d hand=%s" % [int(inv.rime.rank), int(inv.rime.xp), inv.rime_pending(), inv.rime.hands[0] if inv.rime_pending() > 0 else []])
			var rare := Perks.draw(10, RandomNumberGenerator.new())
			print("[PT] rank-10 hand (rare pool)=%s" % [rare])
			var pts0 := inv.perk_points("glacier")
			var hand: Array = inv.rime.hands[0]
			var pick := hand.find("point")
			var c := inv.pick_rime_card(maxi(pick, 0))
			print("[PT] picked %s -> points %d -> %d, power=%.3f pending=%d" % [c.get("id"), pts0, inv.perk_points("glacier"), float(inv.rime.power), inv.rime_pending()])
			# ult decay: out of combat, so charge should bleed.
			p.rig.ult_charge = 50.0
			p._last_damage = -100.0
			p._last_fire = -100.0
			world.hud.toggle_perks()
			_step = 1
			_t = 0.0
		1:
			if _t < 2.0:
				return
			print("[PT] ult after 2 s out of combat: %.1f (decaying=%s)" % [p.rig.ult_charge, p.rig.ult_decaying()])
			get_viewport().get_texture().get_image().save_png("user://perktest_panel.png")
			print("[PT] panel visible=%s screenshot %s" % [world.hud._perks.visible, ProjectSettings.globalize_path("user://perktest_panel.png")])
			print("[PT] done")
			get_tree().quit()
			set_process(false)
