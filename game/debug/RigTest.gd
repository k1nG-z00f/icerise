extends Node
## Debug builds only (`-- --autoplay=solo --rigtest`): checks rig levels and every
## specialization. Levels the Skirmisher to the cap through the XP path, then switches
## through all rigs next to a raider camp and fires Q, F and G on each, logging
## [RT] lines (damage dealt, cooldowns, resist). Saves the rig picker to
## user://rigtest_picker.png and quits.

var world: Node
var _t := 0.0
var _step := 0
var _queue: Array = []
var _cur := ""
var _hp0 := 0.0


func _ready() -> void:
	world = get_parent()


func _enemy_hp() -> float:
	var s := 0.0
	for e in get_tree().get_nodes_in_group("enemies"):
		if not e.dead:
			s += e.health
	return s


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
			inv.rig_xp = {}
			p.set_rig("skirmisher", false)
			p.rig.level = inv.rig_level("skirmisher")
			print("[RT] start lvl=%d slots=%s spec_unlocked(vaultrunner)=%s" % [p.rig.level,
				[p.rig.slot_unlocked(0), p.rig.slot_unlocked(1), p.rig.slot_unlocked(2)], inv.spec_unlocked("vaultrunner")])
			# Earn XP through the normal kill path until the cap.
			var kills := 0
			while inv.rig_level("skirmisher") < Rig.BASE_CAP and kills < 1000:
				p.grant_xp(40, 0, false)
				kills += 1
			print("[RT] after %d grants: lvl=%d rig.level=%d slots=%s maxhp=%.1f spec_unlocked(vaultrunner)=%s overflow_xp=%d" % [kills,
				inv.rig_level("skirmisher"), p.rig.level, [p.rig.slot_unlocked(0), p.rig.slot_unlocked(1), p.rig.slot_unlocked(2)],
				p.max_health, inv.spec_unlocked("vaultrunner"), inv.rig_progress("skirmisher")])
			p.grant_xp(500, 0, false)
			print("[RT] capped grant keeps lvl=%d" % inv.rig_level("skirmisher"))
			for b in Rig.SPECS:
				inv.rig_xp[b] = [Rig.BASE_CAP, 0]
			world.hud.toggle_rig_picker()
			_step = 1
			_t = 0.0
		1:
			if _t < 0.8:
				return
			get_viewport().get_texture().get_image().save_png("user://rigtest_picker.png")
			print("[RT] picker visible=%s screenshot %s" % [world.hud._rig_picker.visible, ProjectSettings.globalize_path("user://rigtest_picker.png")])
			world.hud.toggle_rig_picker()
			world.debug_teleport_to_camp()
			_queue = Rig.ids()
			if "--rigtest-reverse" in OS.get_cmdline_user_args():
				_queue.reverse()
			_step = 2
			_t = 0.0
		2:
			if _t < 2.5:
				return
			if _queue.is_empty():
				print("[RT] done")
				get_tree().quit()
				set_process(false)
				return
			_cur = _queue.pop_front()
			p.set_rig(_cur, false)
			p.health = p.max_health
			p.dead = false
			var e := _nearest(p)
			if e:
				# Stand 14 m from the raider and aim the camera straight at its chest.
				var away := (p.global_position - e.global_position)
				away.y = 0
				var pos := e.global_position + away.normalized() * 14.0
				pos.y = world.builder.ground(pos.x, pos.z) + 0.2
				p.global_position = pos
				p.velocity = Vector3.ZERO
				var to := e.global_position - p.global_position
				p.cam_yaw.rotation.y = atan2(-to.x, -to.z)
				p.cam_pitch.rotation.x = atan2(to.y - 0.4, Vector2(to.x, to.z).length())
			_step = 5
			_t = 0.0
		5:
			# Let the camera rig catch up with the teleport before aiming abilities.
			if _t < 0.4:
				return
			var e := _nearest(p)
			if e:
				var to := e.global_position - p.global_position
				p.cam_yaw.rotation.y = atan2(-to.x, -to.z)
				p.cam_pitch.rotation.x = atan2(to.y - 0.4, Vector2(to.x, to.z).length())
			_hp0 = _enemy_hp()
			p.rig.ult_charge = Rig.ULT_MAX
			for s in 3:
				p.rig._pending.append(s)
			_step = 3
			_t = 0.0
		3:
			if _t < 1.5:
				return
			var r := p.rig
			var dmg_before_mult := r.damage_taken_mult()
			print("[RT] %-12s lvl=%d hp=%d sh=%d cd=[%.1f, %.1f] ult=%d enemy_hp_lost=%d taken_mult=%.2f dmg_mult(%s)=%.2f" % [
				_cur, r.level, int(p.max_health), int(p.max_shield), r.cooldown_left(0), r.cooldown_left(1), int(r.ult_charge),
				int(_hp0 - _enemy_hp()), dmg_before_mult, r.weapon_bonus_type, r.damage_mult(r.weapon_bonus_type)])
			_step = 2
			_t = 0.0


func _nearest(p: Player) -> Enemy:
	var best: Enemy = null
	var bd := 200.0
	for e in get_tree().get_nodes_in_group("enemies"):
		var d: float = e.global_position.distance_to(p.global_position)
		if not e.dead and d < bd:
			bd = d
			best = e
	return best
