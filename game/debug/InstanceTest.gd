extends Node
## Debug builds only (`-- --autoplay=solo --instancetest`): walks to the Reactor Gate at
## Kettle Outpost, descends into a solo Sunk Reactor run, plays it through (heater, three
## siphons, Warden + lift pad), checks the loot, rides home and checks the weekly instance
## bounty. The World scene reloads twice, so progress lives in an Engine meta. Prints [IT].

const META := "instancetest"

## Longest each stage may take before the watchdog fails the run and quits (instead of hanging
## until an outer timeout kills the process and loses the buffered output).
const STAGE_LIMIT := {"gate": 60.0, "inside": 240.0, "home": 60.0}

var world: Node
var p: Player
var _fails := 0
var _stage := ""
var _step := "start"


func _ready() -> void:
	world = get_parent()
	var st: Dictionary = Engine.get_meta(META, {"stage": "gate", "fails": 0})
	_fails = int(st.fails)
	_stage = str(st.stage)
	# A SceneTreeTimer outlives the World reload; its signal drops this node when it's freed.
	get_tree().create_timer(STAGE_LIMIT.get(_stage, 120.0)).timeout.connect(_on_watchdog)
	match st.stage:
		"gate":
			_gate()
		"inside":
			_inside()
		"home":
			_home(st)


func _process(_d: float) -> void:
	if p and not p.dead:
		p.health = p.max_health
		p.shield = p.max_shield


func _on_watchdog() -> void:
	_check(false, "stage '%s' finished within %.0f s (stuck at: %s)" % [_stage, STAGE_LIMIT.get(_stage, 120.0), _step])
	_finish()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _check(ok: bool, what: String) -> void:
	print("[IT] %s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _shot(n: String) -> void:
	var path := "user://instancetest_%s.png" % n
	get_viewport().get_texture().get_image().save_png(path)
	print("[IT] screenshot %s" % ProjectSettings.globalize_path(path))


func _instance_bounty() -> int:
	p.inventory.refresh_bounties()
	for b in p.inventory.bounties.weekly:
		if b.kind == "instance":
			return int(b.progress)
	return -1


func _finish() -> void:
	print("[IT] done, %d failures" % _fails)
	Engine.remove_meta(META)
	get_tree().quit()


# ---------------------------------------------------------------- 1: open world
func _gate() -> void:
	await _wait(3.0)
	p = world.local_player
	_check(Net.instance == "" and world.instance == null, "starts in the open world")
	var gate: Vector3 = world.reactor_gate_pos
	_check(gate.is_finite(), "Reactor Gate built at %s" % [gate])
	var before := _instance_bounty()
	print("[IT] weekly instance bounty before: %d" % before)
	p.global_position = gate + Vector3(1.0, 1.0, 0)
	p.velocity = Vector3.ZERO
	await _wait(1.0)
	_shot("gate")
	Engine.set_meta(META, {"stage": "inside", "fails": _fails, "before": before})
	world.try_interact(p)   # the World reloads; stage 2 picks up from the meta


# ---------------------------------------------------------------- 2: the run
func _inside() -> void:
	var st: Dictionary = Engine.get_meta(META)
	await _wait(3.0)
	p = world.local_player
	var inst: Instance = world.instance
	_check(Net.instance == "reactor" and inst != null, "arrived in the Sunk Reactor")
	if inst == null:
		_finish()
		return
	_check(p.global_position.distance_to(inst.spawn) < 8.0, "spawned by the lift pad")
	_check(world.camps.is_empty() and world.dens.is_empty(), "no open-world camps or dens in the instance")
	inst.speed = 5.0
	var dir: EventDirector = world.events
	# Lobby -> heater.
	var t := 0.0
	while inst.phase == "lobby" and t < 15.0:
		await _wait(0.5)
		t += 0.5
	_check(inst.phase == "heater", "run started (phase %s)" % inst.phase)
	var ev: Dictionary = dir.events.get(inst.ev_id, {})
	_check(not ev.is_empty() and ev.kind == "reactor", "reactor event running (hp %s)" % [ev.get("hp", "?")])
	print("[IT] goal: %s" % dir.goal_of(ev))
	p.global_position = inst.heater_pos + Vector3(3.0, 1.0, 3.0)
	await _wait(2.0)
	_shot("heater")
	var attackers_seen := 0
	var sieged := false
	t = 0.0
	while inst.phase == "heater" and t < 60.0:
		for e in dir._attackers(ev):
			attackers_seen = maxi(attackers_seen, dir._attackers(ev).size())
			if e.siege_event == ev.id:
				sieged = true
			if e.global_position.distance_to(inst.heater_pos) < 18.0:
				world.hit_enemy(e, 2000.0, false, e.global_position + Vector3(0, 1, 0))
		await _wait(0.5)
		t += 0.5
	print("[IT] heater phase took %.0f s, attackers seen %d" % [t, attackers_seen])
	_check(attackers_seen > 0 and sieged, "waves came through the gates for the heater")
	_check(inst.phase == "siphons", "heater held -> siphons (phase %s)" % inst.phase)
	await _wait(1.0)
	var siphons: Array = dir._event_enemies(ev).filter(func(e): return e.kind == "siphon")
	_check(siphons.size() == 3, "three siphons spawned (%d)" % siphons.size())
	var hp0 := float(ev.hp)
	await _wait(3.0)
	_check(float(ev.hp) < hp0, "siphons drain the heater (%.0f -> %.0f)" % [hp0, float(ev.hp)])
	_shot("siphons")
	for s in siphons:
		p.global_position = s.global_position + Vector3(4.0, 1.0, 0)
		await _wait(0.6)
		var sip_t := 0.0
		while is_instance_valid(s) and not s.dead and sip_t < 30.0:
			world.hit_enemy(s, 400.0, false, s.global_position + Vector3(0, 2, 0))
			await _wait(0.2)
			sip_t += 0.2
	t = 0.0
	while inst.phase == "siphons" and t < 10.0:
		await _wait(0.5)
		t += 0.5
	_check(inst.phase == "extract", "siphons down -> extract (phase %s)" % inst.phase)
	var warden: Enemy = dir._enemy(inst._warden)
	_check(warden != null and warden.elite, "the Warden spawned")
	p.global_position = inst.pad + Vector3(0, 1.0, 0)
	await _wait(2.0)
	_shot("pad")
	# Hold the pad for a bit with the Warden up: no extraction yet.
	await _wait(5.0)
	_check(inst.phase == "extract" and inst._hold > 0.0, "pad hold counts while standing on it (%.1f s)" % inst._hold)
	# Stand next to the Warden so the hits pass the host's range/LOS checks; give up after 40 s.
	var wt := 0.0
	while warden and is_instance_valid(warden) and not warden.dead and wt < 40.0:
		p.global_position = warden.global_position + Vector3(3.0, 1.0, 0)
		p.velocity = Vector3.ZERO
		world.hit_enemy(warden, 500.0, false, warden.global_position + Vector3(0, 1, 0))
		await _wait(0.2)
		wt += 0.2
	_check(warden == null or not is_instance_valid(warden) or warden.dead, "the Warden went down (%.1f s)" % wt)
	p.global_position = inst.pad + Vector3(0, 1.0, 0)
	p.velocity = Vector3.ZERO
	t = 0.0
	while inst.phase == "extract" and t < 30.0:
		p.global_position = inst.pad + Vector3(0, 1.0, 0)
		for e in dir._attackers(ev):
			world.hit_enemy(e, 2000.0, false, e.global_position + Vector3(0, 1, 0))
		await _wait(0.5)
		t += 0.5
	_check(inst.phase == "done", "lift rose, run complete (phase %s)" % inst.phase)
	await _wait(1.0)
	var loot := 0
	for l in get_tree().get_nodes_in_group("loot"):
		if l.global_position.distance_to(inst.pad) < 6.0:
			loot += 1
	# 5 drops per share; the player stands on the pad and auto-picks parts/heatcore, so a
	# couple may already be gone.
	_check(loot >= 3, "run rewards on the pad (%d left of 5)" % loot)
	_shot("done")
	var now_b := _instance_bounty()
	_check(now_b == mini(int(st.before) + 1, 1), "weekly instance bounty %d -> %d" % [int(st.before), now_b])
	Engine.set_meta(META, {"stage": "home", "fails": _fails, "before": st.before})
	inst.go_home()


# ---------------------------------------------------------------- 3: back home
func _home(st: Dictionary) -> void:
	await _wait(3.0)
	p = world.local_player
	_check(Net.instance == "" and world.instance == null, "back in the open world")
	_check(not world.camps.is_empty(), "camps are back")
	var b := _instance_bounty()
	_check(b == mini(int(st.before) + 1, 1), "bounty progress survived the trip (%d)" % b)
	_finish()
