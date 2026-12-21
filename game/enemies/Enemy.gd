@icon("res://addons/at-icons/node3d/skull.svg")
class_name Enemy
extends CharacterBody3D
## Camp raider or ice-wolf (`kind`). The host runs the AI and owns health; other
## clients interpolate the broadcast state. Sleeps (no AI, no physics) when no player
## is nearby. Raiders keep their distance and shoot; wolves run you down and bite.

const AGGRO_RANGE := 34.0
const ALERT_RANGE := 75.0
const LEASH_RANGE := 90.0
const SLEEP_RANGE := 170.0
## Beyond this from the camera the model is hidden and its animation paused (CPU: the
## expanded world has ~200 enemies, each with a skeleton).
const DRAW_RANGE := 220.0
var _cull_check := randf() * 0.5
var _culled := false
const PREFERRED_RANGE := 13.0
const NET_RATE := 1.0 / 10.0
const SPEED := 4.2

var enemy_id := 0
var camp_id := 0
var level := 1
var home := Vector3.ZERO
var max_health := 60.0
var health := 60.0
var dead := false
var weapon := {}
var blind_until := 0.0   # host: flashbanged raiders mostly miss until this time
var marked_until := 0.0  # all clients: marked raiders take extra damage and show a marker
const MARK_DAMAGE_MULT := 1.2
var _mark_icon: Label3D
var elite := false       # event bosses / pack alphas: more health, bigger
const ELITE_HEALTH_MULT := 5.0
var kind := "raider"     # "raider", "wolf", or one of STRUCTURES
## Event structures: shootable, synced like enemies, but they don't move or attack.
const STRUCTURES := ["beacon", "ice_shard", "anomaly_core", "rimewyrm", "siphon"]
const SHARD_ORBIT := 9.0
const SHARD_SPIN := 0.35   # rad/s; every client computes the orbit from the shared clock
## Host only: an event structure (drill rig, settlers' heater) this enemy attacks when it
## has no player to fight. Set by EventDirector each update, so it survives host changes.
var siege_event := 0
var siege_pos := Vector3.ZERO
const SIEGE_REACH := 1.8   # structure radius
const SIEGE_AGGRO := 12.0  # siege enemies only turn on players this close
const WOLF_SPEED := 7.6
const WOLF_AGGRO := 26.0
const BITE_RANGE := 2.1
const BITE_DELAY := 1.35

## CharacterModel (raiders) or WolfModel (wolves); both expose the same methods.
var model
var _one_shots: Array = CharacterModel.ONE_SHOTS
var label: Label3D
var bar_fg: MeshInstance3D
var bar_bg: MeshInstance3D
var world: Node

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _target: Player = null
var _alerted_until := 0.0
var _next_shot := 0.0
var _strafe_dir := 1.0
var _strafe_switch := 0.0
var _net_timer := 0.0
var _wander_target := Vector3.ZERO
var _next_wander := 0.0
var _net_pos := Vector3.ZERO
var _net_yaw := 0.0
var _net_anim := "idle"


func setup(p_id: int, p_camp: int, p_level: int, p_home: Vector3, p_elite := false, p_kind := "raider") -> void:
	enemy_id = p_id
	camp_id = p_camp
	level = p_level
	home = p_home
	elite = p_elite
	kind = p_kind
	name = "E_%d" % p_id
	if is_structure():
		max_health = {"beacon": 300.0 + 90.0 * level, "ice_shard": 50.0 + 18.0 * level,
			"anomaly_core": 400.0 + 120.0 * level, "rimewyrm": 3000.0 + 350.0 * level, "siphon": 500.0 + 100.0 * level}[kind]
		health = max_health
		weapon = {}
		return
	if kind == "wolf":
		max_health = (28.0 + 13.0 * level) * (3.5 if elite else 1.0)
		health = max_health
		weapon = {}
		return
	max_health = (45.0 + 22.0 * level) * (ELITE_HEALTH_MULT if elite else 1.0)
	health = max_health
	var t := "pistol"
	if level >= 7:
		t = "rifle"
	elif level >= 4:
		t = "smg"
	if p_id % 5 == 0:
		t = "shotgun"
	weapon = {"type": t, "rarity": clampi(level / 3, 0, 4)}


func _ready() -> void:
	world = get_tree().current_scene
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(55)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	var wolf := kind == "wolf"
	cap.radius = 0.42 if wolf else 0.38
	cap.height = 1.1 if wolf else 1.85
	cs.shape = cap
	cs.position.y = cap.height * 0.5
	if is_structure():
		cap.radius = {"beacon": 0.8, "ice_shard": 0.55, "anomaly_core": 1.3, "rimewyrm": 3.6, "siphon": 0.9}[kind]
		cap.height = {"beacon": 4.6, "ice_shard": 1.9, "anomaly_core": 3.4, "rimewyrm": 17.0, "siphon": 3.6}[kind]
		cs.position.y = cap.height * 0.5 + (0.0 if kind == "beacon" else -0.3)
	add_child(cs)
	var tier := clampf(level / 10.0, 0.0, 1.0)
	if is_structure():
		model = StructureModel.new(kind)
		_one_shots = StructureModel.ONE_SHOTS
		add_child(model)
		if kind == "rimewyrm":
			model.scale = Vector3.ONE * 1.6
	elif wolf:
		model = WolfModel.new()
		_one_shots = WolfModel.ONE_SHOTS
		add_child(model)
		model.tint(Color(0.55, 0.58, 0.64) if elite else Color(0.82, 0.86, 0.9).lerp(Color(0.5, 0.55, 0.62), tier))
		model.set_alpha(elite)
		model.scale = Vector3.ONE * (1.35 if elite else 1.0)
	else:
		model = CharacterModel.new()
		model.skin = "warden" if elite else "raider"
		add_child(model)
		model.tint(Color(0.85, 0.65, 0.15) if elite else Color(0.75, 0.22, 0.18).lerp(Color(0.25, 0.08, 0.3), tier))
		model.set_gun(weapon)
		if elite:
			model.scale = Vector3.ONE * 1.25
	label = Label3D.new()
	if is_structure():
		label.text = "Lv %d %s" % [level, {"beacon": "Raider Drop Beacon", "ice_shard": "Ice Shard", "anomaly_core": "Anomaly Core", "rimewyrm": "Rimewyrm", "siphon": "Siphon"}[kind]]
	elif wolf:
		label.text = ("Lv %d Pack Alpha" if elite else "Lv %d Ice-wolf") % level
	else:
		label.text = ("Lv %d Raider Captain" if elite else "Lv %d Raider") % level
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = (1.9 if elite else 1.6) if wolf else 2.35
	if is_structure():
		label.position.y = {"beacon": 5.2, "ice_shard": 2.1, "anomaly_core": 4.0, "rimewyrm": 19.5, "siphon": 4.4}[kind]
	label.font_size = 32
	label.outline_size = 8
	label.pixel_size = 0.004
	label.modulate = Color(1, 0.55, 0.5)
	add_child(label)
	_build_bar()
	if wolf or is_structure():
		bar_fg.position.y = label.position.y - 0.2
		bar_bg.position.y = label.position.y - 0.2
	add_to_group("enemies")
	Net.expose([_net_state, _net_hp, _net_die, _net_fire, _net_marked, _net_bite])
	_net_pos = global_position
	_net_yaw = rotation.y
	_wander_target = home


func _build_bar() -> void:
	bar_bg = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 0.09)
	bar_bg.mesh = q
	bar_bg.material_override = _bar_mat(Color(0, 0, 0, 0.6), 0)
	bar_bg.position.y = 2.15
	bar_bg.visible = false
	add_child(bar_bg)
	bar_fg = MeshInstance3D.new()
	var q2 := QuadMesh.new()
	q2.size = Vector2(0.96, 0.06)
	bar_fg.mesh = q2
	bar_fg.material_override = _bar_mat(Color(0.9, 0.2, 0.15), 1)
	bar_fg.position.y = 2.15
	add_child(bar_fg)


func _bar_mat(c: Color, prio: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.no_depth_test = true
	m.render_priority = prio
	return m


func _update_bar() -> void:
	var f := clampf(health / max_health, 0.0, 1.0)
	bar_fg.scale.x = maxf(f, 0.001)
	var show := (f < 0.999 or is_marked()) and not dead
	bar_fg.visible = show
	bar_bg.visible = show


func _update_cull() -> void:
	if model == null or not (model is Node3D):
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var far := cam.global_position.distance_to(global_position) > DRAW_RANGE
	if far != _culled:
		_culled = far
		model.visible = not far
		model.process_mode = Node.PROCESS_MODE_DISABLED if far else Node.PROCESS_MODE_INHERIT


# ---------------------------------------------------------------- simulation
func _physics_process(delta: float) -> void:
	_cull_check -= delta
	if _cull_check <= 0.0:
		_cull_check = 0.5
		_update_cull()
	if dead:
		return
	if is_structure():
		_structure_update()
		return
	if not Net.is_host():
		_remote_update(delta)
		return
	var now := Time.get_ticks_msec() / 1000.0
	var nearest := _nearest_player()
	if nearest == null or nearest.global_position.distance_to(global_position) > SLEEP_RANGE:
		return  # asleep
	if not is_on_floor():
		velocity.y -= _gravity * delta
	_pick_target(nearest, now)
	var move := Vector3.ZERO
	var face_dir := Vector3.ZERO
	if _target:
		var to_t := _target.global_position - global_position
		to_t.y = 0
		var dist := to_t.length()
		face_dir = to_t.normalized()
		if kind == "wolf":
			# Run straight in, circle a little when close, bite on cooldown.
			if dist > BITE_RANGE * 0.8:
				move = face_dir
				if dist < 7.0:
					move = (face_dir + face_dir.cross(Vector3.UP) * _strafe_dir * 0.35).normalized()
			if now > _strafe_switch:
				_strafe_switch = now + randf_range(1.5, 3.0)
				_strafe_dir = -_strafe_dir
			if dist <= BITE_RANGE and now >= _next_shot:
				_bite(now)
		elif dist > PREFERRED_RANGE + 3.0:
			move = face_dir
		elif dist < PREFERRED_RANGE - 5.0:
			move = -face_dir * 0.7
		else:
			if now > _strafe_switch:
				_strafe_switch = now + randf_range(1.2, 2.8)
				_strafe_dir = -_strafe_dir
			move = face_dir.cross(Vector3.UP) * _strafe_dir * 0.6
		if kind != "wolf" and now >= _next_shot:
			_shoot(now, dist)
	elif siege_event != 0:
		# Go for the structure: wolves gnaw at it, raiders shoot it from range.
		var to_s := siege_pos - global_position
		to_s.y = 0
		var sd := to_s.length()
		face_dir = to_s.normalized()
		var reach := (BITE_RANGE + SIEGE_REACH) if kind == "wolf" else PREFERRED_RANGE
		if sd > reach:
			move = face_dir * (1.0 if kind == "wolf" else 0.8)
		if sd <= reach + (0.3 if kind == "wolf" else 4.0) and now >= _next_shot:
			_hit_structure(now)
	else:
		# Wander around camp
		if now > _next_wander or global_position.distance_to(_wander_target) < 1.5:
			_next_wander = now + randf_range(4.0, 9.0)
			var a := randf() * TAU
			_wander_target = home + Vector3(cos(a), 0, sin(a)) * randf_range(2.0, 10.0)
		var to_w := _wander_target - global_position
		to_w.y = 0
		if to_w.length() > 1.5:
			move = to_w.normalized() * 0.4
			face_dir = to_w.normalized()
	if is_on_wall() and move.length() > 0.1:
		move = (move + get_wall_normal().cross(Vector3.UP) * _strafe_dir).normalized()
	var top_speed := (WOLF_SPEED * (1.1 if elite else 1.0)) if kind == "wolf" else SPEED
	velocity.x = lerpf(velocity.x, move.x * top_speed, clampf(8.0 * delta, 0, 1))
	velocity.z = lerpf(velocity.z, move.z * top_speed, clampf(8.0 * delta, 0, 1))
	move_and_slide()
	if world.builder:
		var g: float = world.builder.ground(global_position.x, global_position.z)
		if global_position.y < g - 1.0:
			global_position.y = g + 0.2
	if face_dir.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-face_dir.x, -face_dir.z), clampf(8.0 * delta, 0, 1))
	var speed := Vector2(velocity.x, velocity.z).length()
	if _target and speed < 1.0:
		model.play("aim")
	elif kind == "wolf" and speed > 5.0:
		model.play("sprint")
	elif speed > 3.0:
		model.play("jog")
	elif speed > 0.4:
		model.play("walk")
	else:
		model.play("idle")
	_net_timer += delta
	if _net_timer >= NET_RATE and Net.is_online():
		_net_timer = 0.0
		Net.others(_net_state, [global_position, rotation.y, model.state], false)


func _nearest_player() -> Player:
	var best: Player = null
	var best_d := INF
	for p in get_tree().get_nodes_in_group("players"):
		if p.dead:
			continue
		var d: float = p.global_position.distance_squared_to(global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


func _pick_target(nearest: Player, now: float) -> void:
	if _target and (not is_instance_valid(_target) or _target.dead):
		_target = null
	var aggro := ALERT_RANGE if now < _alerted_until else (WOLF_AGGRO if kind == "wolf" else AGGRO_RANGE)
	if siege_event != 0:
		aggro = SIEGE_AGGRO
		if _target and _target.global_position.distance_to(global_position) > 25.0:
			_target = null
	if _target == null and nearest.global_position.distance_to(global_position) < aggro:
		_target = nearest
	if _target and (global_position.distance_to(home) > LEASH_RANGE or _target.global_position.distance_to(global_position) > ALERT_RANGE + 10.0):
		_target = null
		_wander_target = home


## Host: make this enemy hunt a player (e.g. after being shot or a camp-mate was).
func alert(p: Player) -> void:
	if is_structure():
		return
	# Siege attackers mostly stay on the structure; some turn on whoever shoots them.
	if siege_event != 0:
		if randf() < 0.35 and p and not p.dead and p.global_position.distance_to(global_position) < 25.0:
			_target = p
		return
	_alerted_until = Time.get_ticks_msec() / 1000.0 + 12.0
	if p and not p.dead and (_target == null or randf() < 0.3):
		_target = p


func _shoot(now: float, dist: float) -> void:
	var rpm_delay := {"pistol": 1.1, "smg": 0.45, "rifle": 0.7, "shotgun": 1.8}
	_next_shot = now + rpm_delay.get(weapon.type, 1.0) * randf_range(0.8, 1.4)
	var muzzle: Vector3 = model.muzzle_position()
	var chest := _target.global_position + Vector3(0, 1.2, 0)
	var head := global_position + Vector3(0, 1.6, 0)
	var q := PhysicsRayQueryParameters3D.create(head, chest)
	q.collision_mask = 1
	var space := get_world_3d().direct_space_state
	if space == null or space.intersect_ray(q):
		_next_shot = now + 0.5
		return  # no line of sight
	var chance := clampf(0.6 - dist / 70.0 - (0.2 if _target.velocity.length() > 6.0 else 0.0) - (0.15 if _target.crouching else 0.0), 0.08, 0.85)
	if now < blind_until:
		chance *= 0.2
	var hit := randf() < chance
	if hit and Barrier.blocks(get_tree(), muzzle, chest):
		hit = false
		chest = muzzle.lerp(chest, 0.9)   # tracer still flies at the barrier
	var end := chest if hit else chest + Vector3(randf_range(-1.5, 1.5), randf_range(-0.8, 1.2), randf_range(-1.5, 1.5))
	Net.all(_net_fire, [muzzle, end])
	if hit:
		var dmg := 2.5 + level * 1.3
		if weapon.type == "shotgun":
			dmg *= clampf(2.0 - dist / 12.0, 0.6, 2.0)
		Net.to(_target.peer_id, _target.take_damage, [dmg, global_position, attack_type()])
	if velocity.length() < 1.0:
		model.one_shot("shoot", 1.6)


## Host: wolf bite. Melee, so no line-of-sight ray; crouching doesn't help, dashing away does.
func _bite(now: float) -> void:
	_next_shot = now + BITE_DELAY * randf_range(0.85, 1.25)
	var chance := 0.7 if now >= blind_until else 0.2
	if _target.velocity.length() > 8.0:
		chance -= 0.35
	var hit := randf() < chance
	Net.all(_net_bite, [hit])
	if hit:
		var dmg := (3.5 + level * 1.5) * (1.6 if elite else 1.0)
		Net.to(_target.peer_id, _target.take_damage, [dmg, global_position, attack_type()])


## Host: damage the siege structure (no line-of-sight check: it's big).
func _hit_structure(now: float) -> void:
	var dmg := 0.0
	if kind == "wolf":
		_next_shot = now + BITE_DELAY * randf_range(0.85, 1.25)
		Net.all(_net_bite, [true])
		dmg = (3.5 + level * 1.5) * (1.6 if elite else 1.0)
	else:
		var rpm_delay := {"pistol": 1.1, "smg": 0.45, "rifle": 0.7, "shotgun": 1.8}
		_next_shot = now + rpm_delay.get(weapon.get("type", "pistol"), 1.0) * randf_range(0.9, 1.5)
		var end := siege_pos + Vector3(randf_range(-0.6, 0.6), randf_range(0.6, 2.2), randf_range(-0.6, 0.6))
		Net.all(_net_fire, [model.muzzle_position(), end])
		if randf() < 0.75:
			dmg = 2.5 + level * 1.3
		if velocity.length() < 1.0:
			model.one_shot("shoot", 1.6)
	if dmg > 0.0 and world.events:
		world.events.host_structure_hit(siege_event, dmg)


## Rimewyrm only: under the water (invulnerable) between its phases. Set on every client.
var submerged := false


func set_submerged(on: bool) -> void:
	submerged = on
	if model and model.has_method("set_submerged"):
		model.set_submerged(on)
	label.visible = not on and not dead
	bar_fg.visible = not on and not dead
	bar_bg.visible = not on and not dead


func is_structure() -> bool:
	return kind in STRUCTURES


## Ice shards circle their core (home); every client works out the same orbit from the
## shared clock, so they need no position sync.
func orbit_position() -> Vector3:
	var a := enemy_id * 1.9 + fmod(Time.get_unix_time_from_system(), 10000.0) * SHARD_SPIN
	return home + Vector3(cos(a) * SHARD_ORBIT, 3.0, sin(a) * SHARD_ORBIT)


## Ice shards still guarding this anomaly core (all clients).
func guarding_shards() -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.kind == "ice_shard" and e.camp_id == camp_id and not e.dead:
			n += 1
	return n


var _shield_check := 0.0


func _structure_update() -> void:
	if kind == "ice_shard":
		global_position = orbit_position()
	elif kind == "rimewyrm":
		# Turn to face the nearest player (every client works it out for itself).
		var np := _nearest_player()
		if np:
			var to := np.global_position - global_position
			rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), clampf(1.5 * get_physics_process_delta_time(), 0, 1))
	elif kind == "anomaly_core":
		_shield_check -= get_physics_process_delta_time()
		if _shield_check <= 0.0:
			_shield_check = 0.5
			var n := guarding_shards()
			label.text = "Lv %d Anomaly Core%s" % [level, " (shielded by %d shards)" % n if n > 0 else ""]
			label.modulate = Color(0.6, 0.8, 1.0) if n > 0 else Color(1, 0.55, 0.5)


## Damage type this enemy deals (see DamageType.enemy_attack).
func attack_type() -> String:
	return DamageType.enemy_attack(kind, elite, level)


## All clients: bite lunge + sound.
func _net_bite(hit: bool) -> void:
	if model:
		model.one_shot("shoot")
	GameData.play_3d("Hollywood/Deathpunch.wav" if hit else "Medieval/Arrow Hit.wav", global_position + Vector3(0, 0.8, 0), -12.0 if hit else -16.0, 1.6)


## Host only.
func apply_damage(amount: float, attacker: Player) -> void:
	if dead:
		return
	if kind == "anomaly_core" and guarding_shards() > 0:
		return   # shielded until its shards are broken
	if kind == "rimewyrm":
		if submerged:
			return   # under the water: out of reach
		if world.events:
			amount *= world.events.boss_damage_mult(self)
	if is_marked():
		amount *= MARK_DAMAGE_MULT
	health -= amount
	if attacker:
		world.alert_camp(camp_id, attacker)
	if health <= 0.0:
		health = 0.0
		Net.all(_net_die, [])
		world.on_enemy_killed(self, attacker)
	else:
		Net.all(_net_hp, [health])


func _net_state(pos: Vector3, yaw: float, anim_state: String) -> void:
	_net_pos = pos
	_net_yaw = yaw
	_net_anim = anim_state


func is_marked() -> bool:
	return Time.get_ticks_msec() / 1000.0 < marked_until


## Marksman's Mark: every client shows a marker; the host applies the bonus damage.
func _net_marked(duration: float) -> void:
	marked_until = Time.get_ticks_msec() / 1000.0 + minf(duration, 12.0)
	if _mark_icon == null:
		_mark_icon = Label3D.new()
		_mark_icon.text = "▼"
		_mark_icon.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_mark_icon.no_depth_test = true
		_mark_icon.fixed_size = true
		_mark_icon.pixel_size = 0.0012
		_mark_icon.font_size = 48
		_mark_icon.outline_size = 10
		_mark_icon.modulate = Color(0.45, 1.0, 0.55)
		_mark_icon.position.y = 2.75
		add_child(_mark_icon)
	_mark_icon.visible = true
	bar_fg.visible = true
	bar_bg.visible = true
	get_tree().create_timer(minf(duration, 12.0) + 0.05).timeout.connect(_clear_mark_if_expired)


func _clear_mark_if_expired() -> void:
	if _mark_icon and not is_marked():
		_mark_icon.visible = false
		_update_bar()


func _net_hp(hp: float) -> void:
	health = hp
	_update_bar()
	if not model.is_busy() and randf() < 0.25:
		model.one_shot("hit")


func _net_fire(muzzle: Vector3, end: Vector3) -> void:
	FX.tracer(world, muzzle, end, Color(1.0, 0.4, 0.3))
	FX.flash(world, muzzle, Color(1.0, 0.5, 0.3), 2.0)
	GameData.play_3d(GameData.WEAPON_TYPES[weapon.type].sound, muzzle, -9.0, 0.85)


func _net_die() -> void:
	if dead:
		return
	dead = true
	health = 0.0
	_update_bar()
	label.visible = false
	if _mark_icon:
		_mark_icon.visible = false
	collision_layer = 0
	collision_mask = 1
	model.play("death", true)
	GameData.play_3d("death", global_position, -4.0)
	remove_from_group("enemies")
	world.on_enemy_died_locally(self)
	var t := create_tween()
	t.tween_interval(8.0)
	t.tween_property(self, "position:y", position.y - 2.0, 2.0)
	t.tween_callback(queue_free)


func _remote_update(delta: float) -> void:
	if _net_pos == Vector3.ZERO:
		return
	if global_position.distance_to(_net_pos) > 10.0:
		global_position = _net_pos
	else:
		global_position = global_position.lerp(_net_pos, clampf(10.0 * delta, 0, 1))
	rotation.y = lerp_angle(rotation.y, _net_yaw, clampf(10.0 * delta, 0, 1))
	if _net_anim in _one_shots:
		if model.state != _net_anim:
			model.one_shot(_net_anim)
	else:
		model.play(_net_anim)
