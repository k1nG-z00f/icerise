@icon("res://addons/at-icons/node3d/person.svg")
class_name Player
extends CharacterBody3D
## Third-person player. The owning client simulates it (movement, shooting, health);
## everyone else sees an interpolated copy driven by network state.

const WALK_SPEED := 3.0
const JOG_SPEED := 5.6
const SPRINT_SPEED := 8.8
const CROUCH_SPEED := 2.2
const JUMP_VELOCITY := 5.2
const ACCEL := 12.0
const MOUSE_SENS := 0.0028
const MAX_HEALTH := 100.0   # base values; the active rig sets max_health / max_shield
const MAX_SHIELD := 50.0
const SETTINGS := "user://icerise_settings.cfg"
const SHIELD_DELAY := 4.0
const SHIELD_REGEN := 15.0
const NET_RATE := 1.0 / 15.0
const RESPAWN_TIME := 5.0

var peer_id := 1
var is_local := false
var display_name := "Player"

var health := MAX_HEALTH
var shield := MAX_SHIELD
var dead := false
var inventory := Inventory.new()
var max_health := MAX_HEALTH
var max_shield := MAX_SHIELD
var rig: Rig
var jetpack: Jetpack
var _rig_sync_timer := 0.0

var model: CharacterModel
var cam_yaw: Node3D
var cam_pitch: Node3D
var spring: SpringArm3D
var camera: Camera3D
var name_label: Label3D

var world: Node
var aiming := false
var crouching := false
var ui_open := false
var shoulder := 1.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _next_fire := 0.0
var _reload_until := 0.0
var _last_fire := -10.0
var _last_damage := -10.0
var _net_timer := 0.0
var _respawn_at := 0.0
var _trigger_released := true
var _recoil := 0.0
## Set each frame by the EventDirector (deep snow around a downed sled slows you).
var env_speed_mult := 1.0
var glider: Glider
## Vehicle this player sits in (set from Transit seat messages) and which seat (0 drives).
var vehicle: Vehicle
var seat := -1
## Deep water: standing this far under the water line starts draining shield, then health.
const WATER_DEEP := 0.9
var _water_time := 0.0
var _water_warn := 0.0

# Remote interpolation
var _net_pos := Vector3.ZERO
var _net_yaw := 0.0
var _net_anim := "idle"
var _gun_key := ""


func setup(p_peer: int, p_name: String, p_local: bool) -> void:
	peer_id = p_peer
	display_name = p_name
	is_local = p_local
	name = "P_%d" % p_peer


func _ready() -> void:
	world = get_tree().current_scene
	collision_layer = 2
	collision_mask = 1 | 2
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	model = CharacterModel.new()
	model.name = "Model"
	model.skin = "player"
	add_child(model)
	name_label = Label3D.new()
	name_label.text = display_name
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.position.y = 2.15
	name_label.font_size = 36
	name_label.outline_size = 8
	name_label.pixel_size = 0.004
	name_label.visible = not is_local
	add_child(name_label)
	add_to_group("players")
	Net.expose([_net_state, _net_gun, _net_fire, _net_died, take_damage, grant_xp, _net_rig])
	jetpack = Jetpack.new()
	add_child(jetpack)
	glider = Glider.new()
	add_child(glider)
	if is_local:
		_build_camera()
		inventory.save_name = display_name
		inventory.changed.connect(_on_inventory_changed)
		inventory.load_or_default()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		set_rig(_load_rig_id(), false)
		health = max_health
		shield = max_shield
	else:
		set_rig(Rig.DEFAULT_RIG, false)
	_net_pos = global_position


# ---------------------------------------------------------------- stats
## Equipped gear bonuses (local player only; see Gear.totals).
var stats := {}


func stat(stat_name: String) -> float:
	return stats.get(stat_name, 0.0)


## Chosen perks of the active specialization: {effect: value} (see Perks).
var perk_fx := {}
var _hit_resist := 0.0
var _hit_resist_until := 0.0


func perk(effect: String) -> float:
	return perk_fx.get(effect, 0.0)


## Rig base stats + gear + perks + Rime Rank power. Health and shield keep their current fraction.
func _apply_stats() -> void:
	if rig == null:
		return
	stats = Gear.totals(inventory.equipped()) if is_local else {}
	perk_fx = Perks.effects(rig.id, inventory.chosen_perks(rig.id)) if is_local else {}
	for k in perk_fx:
		if Gear.STATS.has(k) and not k in Gear.TRIGGERS:
			stats[k] = stats.get(k, 0.0) + perk_fx[k]
	# Trinket triggers work like perks.
	for k in Gear.TRIGGERS:
		if stats.has(k):
			perk_fx[k] = perk_fx.get(k, 0.0) + stats[k]
			stats.erase(k)
	if is_local:
		stats["weapon_damage"] = stats.get("weapon_damage", 0.0) + float(inventory.rime.get("power", 0.0))
		# Frost shards in the rig's ability harness shorten cooldowns.
		var frost := inventory.rig_shard_bonus(rig.id, "frost")
		if frost > 0.0:
			stats["cooldown"] = stats.get("cooldown", 0.0) + Shards.A_COOLDOWN * frost
	stats["damage_resist"] = minf(stats.get("damage_resist", 0.0), 0.6)
	stats["cooldown"] = minf(stats.get("cooldown", 0.0), 0.6)
	var hp_frac := health / max_health
	var sh_frac := shield / max_shield
	max_health = rig.max_health + rig.level_health() + stat("health")
	max_shield = rig.max_shield + stat("shield")
	health = clampf(hp_frac, 0.0, 1.0) * max_health
	shield = clampf(sh_frac, 0.0, 1.0) * max_shield
	jetpack.set_max_fuel(rig.max_fuel + stat("fuel"))


# ---------------------------------------------------------------- rigs
## Swap the active rig. Health and shield keep their current fraction.
func set_rig(rig_id: String, announce := true) -> void:
	if rig and rig.id == rig_id:
		return
	var hp_frac := health / max_health
	var sh_frac := shield / max_shield
	if rig:
		remove_child(rig)
		rig.free()
	rig = Rig.create(rig_id)
	if is_local:
		rig.level = inventory.rig_level(rig.id)
	add_child(rig)
	_apply_stats()
	health = clampf(hp_frac, 0.0, 1.0) * max_health
	shield = clampf(sh_frac, 0.0, 1.0) * max_shield
	model.tint(rig.color.lerp(Color(0.6, 0.6, 0.6), 0.35) if is_local else rig.color.lerp(Color(0.55, 0.7, 0.95), 0.4))
	if is_local:
		var cfg := ConfigFile.new()
		cfg.load(SETTINGS)
		cfg.set_value("player", "rig", rig.id)
		cfg.save(SETTINGS)
		if inventory.rig_id != rig.id:
			inventory.rig_id = rig.id
			if announce:
				inventory.save()
		Net.others(_net_rig, [rig.id])
		if announce and world.hud:
			world.hud.message("Rig changed to %s." % rig.title, rig.color)
			GameData.play_ui("pickup_weapon", -4.0)


func _load_rig_id() -> String:
	if Rig.RIGS.has(inventory.rig_id) and inventory.spec_unlocked(inventory.rig_id):
		return inventory.rig_id
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		var r: String = cfg.get_value("player", "rig", Rig.DEFAULT_RIG)
		if Rig.RIGS.has(r) and inventory.spec_unlocked(r):
			return r
	return Rig.DEFAULT_RIG


## Seconds since this player last fired or took damage.
func out_of_combat_for() -> float:
	return Time.get_ticks_msec() / 1000.0 - maxf(_last_damage, _last_fire)


func _net_rig(rig_id: String) -> void:
	if Rig.RIGS.has(rig_id):
		set_rig(rig_id, false)


func _build_camera() -> void:
	cam_yaw = Node3D.new()
	cam_yaw.name = "CamYaw"
	cam_yaw.top_level = true
	# The rig is moved every rendered frame in _process, so it must not be physics-interpolated.
	cam_yaw.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam_yaw)
	cam_pitch = Node3D.new()
	cam_yaw.add_child(cam_pitch)
	spring = SpringArm3D.new()
	spring.spring_length = 3.4
	spring.margin = 0.2
	spring.collision_mask = 1
	spring.add_excluded_object(get_rid())
	cam_pitch.add_child(spring)
	camera = Camera3D.new()
	camera.fov = 72.0
	camera.current = true
	camera.far = 1600.0
	spring.add_child(camera)
	cam_yaw.global_position = global_position + Vector3(0, 1.55, 0)


# ---------------------------------------------------------------- input
func _unhandled_input(event: InputEvent) -> void:
	if not is_local:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := MOUSE_SENS * Settings.sensitivity * (0.55 if aiming else 1.0)
		cam_yaw.rotation.y -= event.relative.x * sens
		cam_pitch.rotation.x = clampf(cam_pitch.rotation.x - event.relative.y * sens, deg_to_rad(-70), deg_to_rad(55))
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not ui_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("rig_menu") and world.hud:
		world.hud.toggle_rig_picker()
		return
	if event.is_action_pressed("perks") and world.hud:
		world.hud.toggle_perks()
		return
	if event.is_action_pressed("shards") and world.hud:
		world.hud.toggle_shards()
		return
	if event.is_action_pressed("interact") and world.hud and world.hud.bounties_open():
		world.hud.toggle_bounties()
		return
	if ui_open or dead:
		return
	if vehicle:
		# Seated: E gets out; riders (not the driver) can still reload and swap guns.
		if event.is_action_pressed("interact"):
			world.try_interact(self)
		elif seat > 0 and event.is_action_pressed("reload"):
			_start_reload()
		elif seat > 0 and event.is_action_pressed("swap_weapon"):
			_select_slot(1 - inventory.active)
		return
	if event.is_action_pressed("glide"):
		glider.toggle()
		return
	if event.is_action_pressed("glider_pad") and world.transit:
		world.transit.request_pad(self)
		return
	if rig and rig.handle_input(event):
		return
	if event.is_action_pressed("shoulder_swap"):
		shoulder = -shoulder
	elif event.is_action_pressed("reload"):
		_start_reload()
	elif event.is_action_pressed("slot_1"):
		_select_slot(0)
	elif event.is_action_pressed("slot_2"):
		_select_slot(1)
	elif event.is_action_pressed("swap_weapon"):
		_select_slot(1 - inventory.active)
	elif event.is_action_pressed("crouch"):
		crouching = not crouching
	elif event.is_action_pressed("interact"):
		world.try_interact(self)
	elif event.is_action_pressed("medkit"):
		use_medkit()
	elif event.is_action_pressed("deploy_drill") and world.events:
		# J: small drill rig; Shift+J: large one.
		world.events.request_drill(self, "large" if Input.is_key_pressed(KEY_SHIFT) else "small")


func _select_slot(i: int) -> void:
	if inventory.slots[i].is_empty() or i == inventory.active:
		return
	inventory.active = i
	_reload_until = 0.0
	inventory.changed.emit()
	GameData.play_ui("UI & Menus/Equip.wav", -8.0)


# ---------------------------------------------------------------- simulation
func _physics_process(delta: float) -> void:
	if not is_local:
		_remote_update(delta)
		return
	var now := Time.get_ticks_msec() / 1000.0
	if not is_on_floor():
		velocity.y -= _gravity * delta
	if dead:
		velocity.x = move_toward(velocity.x, 0, ACCEL * delta)
		velocity.z = move_toward(velocity.z, 0, ACCEL * delta)
		move_and_slide()
		if now >= _respawn_at:
			_respawn()
		_send_state(delta)
		return
	if vehicle:
		_vehicle_step(delta, now)
		return

	var can_act := not ui_open
	aiming = can_act and Input.is_action_pressed("aim")
	var input := Vector2.ZERO
	if not ui_open:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var sprinting := not ui_open and Input.is_action_pressed("sprint") and input.y < -0.1 and not aiming
	if sprinting:
		crouching = false
	var speed := JOG_SPEED
	if crouching:
		speed = CROUCH_SPEED
	elif aiming:
		speed = WALK_SPEED
	elif sprinting:
		speed = SPRINT_SPEED
	speed *= rig.speed_mult * (1.0 + stat("move_speed")) * env_speed_mult
	var basis_yaw := Basis(Vector3.UP, cam_yaw.rotation.y)
	var dir := (basis_yaw * Vector3(input.x, 0, input.y))
	if dir.length() > 1.0:
		dir = dir.normalized()
	# Less steering in the air so jetpack momentum carries.
	var accel := ACCEL if is_on_floor() else ACCEL * 0.35
	velocity.x = lerpf(velocity.x, dir.x * speed, clampf(accel * delta, 0, 1))
	velocity.z = lerpf(velocity.z, dir.z * speed, clampf(accel * delta, 0, 1))
	if not ui_open and Input.is_action_just_pressed("jump"):
		if is_on_floor():
			velocity.y = JUMP_VELOCITY
			crouching = false
		else:
			glider.try_open()
	if not glider.physics_step(delta, can_act):
		jetpack.physics_step(delta, dir, can_act)
	rig.physics_tick(delta)
	move_and_slide()
	_keep_above_ground()
	_water_tick(delta, now)
	_travel_tick()

	# Facing: toward camera when aiming/shooting, else toward movement (the glider steers itself).
	var combat := aiming or now - _last_fire < 1.0
	if glider.gliding:
		pass
	elif combat:
		rotation.y = lerp_angle(rotation.y, cam_yaw.rotation.y, clampf(18.0 * delta, 0, 1))
	elif dir.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(10.0 * delta, 0, 1))

	_combat_tick(delta, now, can_act)
	_update_anim(dir.length(), sprinting, combat, now)
	_send_state(delta)


## Shooting, reload and regen (shared by on-foot and vehicle riders).
func _combat_tick(delta: float, now: float, can_fire: bool) -> void:
	var w := inventory.active_weapon()
	if not Input.is_action_pressed("fire"):
		_trigger_released = true
	if can_fire and not w.is_empty() and Input.is_action_pressed("fire") and (w.auto or _trigger_released):
		_trigger_released = false
		_try_fire(w, now)
	if _reload_until > 0.0 and now >= _reload_until:
		_finish_reload()
	# Shield regen
	if now - _last_damage > SHIELD_DELAY and shield < max_shield:
		shield = minf(max_shield, shield + SHIELD_REGEN * (1.0 + stat("shield_regen")) * delta)
	# Medkit passive regen
	if stat("health_regen") > 0.0 and health < max_health:
		heal(stat("health_regen") * delta)


# ---------------------------------------------------------------- vehicles
## Local player, seated: the driver steers the vehicle; everyone is pinned to their seat.
func _vehicle_step(delta: float, now: float) -> void:
	if not is_instance_valid(vehicle):
		exit_vehicle()
		return
	var can_act := not ui_open
	if seat == 0:
		var input := Vector2.ZERO
		if can_act:
			input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		vehicle.drive(delta, input)
		aiming = false
		rotation.y = vehicle.rotation.y
	else:
		aiming = can_act and Input.is_action_pressed("aim")
		rotation.y = lerp_angle(rotation.y, cam_yaw.rotation.y, clampf(12.0 * delta, 0, 1))
	global_position = vehicle.seat_position(seat)
	velocity = Vector3.ZERO
	_travel_tick()
	rig.physics_tick(delta)
	_combat_tick(delta, now, can_act and seat > 0)
	model.play("crouch_idle")
	_send_state(delta)


## From Transit._rpc_seats: the host gave this player seat `i`.
func enter_vehicle(v: Vehicle, i: int) -> void:
	glider.fold()
	vehicle = v
	seat = i
	crouching = false
	collision_layer = 0
	collision_mask = 0
	if is_local and world.hud:
		world.hud.message("%s: %s  [E] get out" % [v.title(), "WASD to drive." if i == 0 else "you can shoot from here."], Color(0.7, 0.9, 1.0))


func exit_vehicle() -> void:
	if vehicle == null:
		return
	var v := vehicle
	vehicle = null
	seat = -1
	collision_layer = 2
	collision_mask = 1 | 2
	velocity = Vector3.ZERO
	if is_instance_valid(v) and world.builder:
		var side := v.global_basis.x * (1.6 if v.kind == "bike" else 2.2)
		var p := v.global_position + side
		p.y = world.builder.ground(p.x, p.z) + 0.3
		global_position = p


# ---------------------------------------------------------------- deep water
## Too deep in the meltwater: the cold drains shield, then health, faster the longer you stay.
func _water_tick(delta: float, now: float) -> void:
	var depth := TerrainBuilder.WATER_LEVEL - global_position.y
	if depth <= WATER_DEEP or dead:
		_water_time = maxf(0.0, _water_time - delta * 2.0)
		return
	_water_time += delta
	var drain := (6.0 + _water_time * 5.0) * delta
	_last_damage = now
	var to_shield := minf(shield, drain)
	shield -= to_shield
	health -= drain - to_shield
	velocity.x *= 0.92
	velocity.z *= 0.92
	_water_warn -= delta
	if _water_warn <= 0.0:
		_water_warn = 3.0
		print("[WATER] local player in deep water (depth %.1f)" % depth)
		if world.hud:
			world.hud.message("Freezing water! Get out (jump or jet).", Color(0.5, 0.8, 1.0))
		GameData.play_3d("hurt", global_position, -8.0)
	if health <= 0.0:
		_die()


func _process(delta: float) -> void:
	if not is_local:
		return
	# Camera follow + aim zoom
	cam_yaw.global_position = cam_yaw.global_position.lerp(global_position + Vector3(0, 1.55 if not crouching else 1.15, 0), clampf(20.0 * delta, 0, 1))
	var target_len := 1.7 if aiming else 3.4
	spring.spring_length = lerpf(spring.spring_length, target_len, clampf(10.0 * delta, 0, 1))
	spring.position.x = lerpf(spring.position.x, 0.62 * shoulder, clampf(10.0 * delta, 0, 1))
	camera.fov = lerpf(camera.fov, 50.0 if aiming else 72.0, clampf(10.0 * delta, 0, 1))
	_recoil = lerpf(_recoil, 0.0, clampf(12.0 * delta, 0, 1))
	camera.rotation.x = _recoil


func _keep_above_ground() -> void:
	if world == null or world.builder == null:
		return
	var g: float = world.builder.ground(global_position.x, global_position.z)
	if global_position.y < g - 1.0:
		global_position.y = g + 0.2
		velocity.y = 0.0


func _update_anim(move_amount: float, sprinting: bool, combat: bool, now: float) -> void:
	if not is_on_floor():
		model.play("jump")
	elif crouching:
		model.play("crouch_walk" if move_amount > 0.1 else "crouch_idle")
	elif move_amount > 0.1:
		if sprinting:
			model.play("sprint")
		elif aiming:
			model.play("walk")
		else:
			model.play("jog")
	elif combat or _reload_until > now:
		if _reload_until <= now:
			model.play("aim")
	else:
		model.play("idle")


# ---------------------------------------------------------------- weapons
func _try_fire(w: Dictionary, now: float) -> void:
	if now < _next_fire or _reload_until > now:
		return
	if int(w.get("in_mag", 0)) <= 0:
		if int(inventory.ammo.get(w.type, 0)) > 0:
			_start_reload()
		else:
			GameData.play_3d("empty", global_position, -10.0)
			_next_fire = now + 0.3
		return
	_next_fire = now + 60.0 / maxf(w.rpm * rig.fire_rate_mult(), 1.0)
	_last_fire = now
	w.in_mag = int(w.in_mag) - 1
	var muzzle := model.muzzle_position()
	var spread_deg: float = Shards.weapon_spread(w) * (0.45 if aiming else 1.0) * (1.6 if velocity.length() > 4.0 else 1.0)
	var w_range := Shards.weapon_range(w)
	var w_mult := Shards.weapon_damage_mult(w)
	var dtype := DamageType.of_weapon(w)
	var space := get_world_3d().direct_space_state
	var cam_fwd := -camera.global_basis.z
	var origin := camera.global_position + cam_fwd * spring.get_hit_length()
	var ends: Array[Vector3] = []
	var forced_crit := false
	var forced_checked := false   # a forced crit (e.g. Deadeye) is spent on the first raider a shot hits
	for i in int(w.pellets):
		var dir := _spread(cam_fwd, spread_deg)
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * w_range)
		q.exclude = [get_rid()]
		q.collision_mask = 1 | 4
		var hit := space.intersect_ray(q)
		var end: Vector3 = origin + dir * w_range
		if hit:
			end = hit.position
			var target: Object = hit.collider
			if target is Enemy:
				if not forced_checked:
					forced_checked = true
					forced_crit = rig.consume_forced_crit()
				var crit: bool = forced_crit or hit.position.y > target.global_position.y + 1.45
				var dmg: float = w.damage * w_mult * ((rig.crit_mult() + stat("crit_damage")) if crit else 1.0) * _falloff(origin.distance_to(end), w_range) * rig.damage_mult(w.type) * rig.target_mult(target) * _perk_hit_mult(target, origin.distance_to(end)) * (1.0 + stat("weapon_damage"))
				world.hit_enemy(target, dmg, crit, hit.position, dtype)
				rig.add_charge(dmg)
				rig.on_hit(target, dmg, crit)
				if crit and perk("crit_reset") > 0.0 and randf() < perk("crit_reset"):
					rig.reset_cooldown(1)
			else:
				FX.impact(world, hit.position, hit.normal)
		ends.append(end)
		FX.tracer(world, muzzle, end)
	FX.flash(world, muzzle)
	GameData.play_3d(GameData.weapon_sound(w), muzzle, -6.0, randf_range(0.95, 1.05))
	_recoil += deg_to_rad(0.8 + 0.25 * w.pellets)
	if velocity.length() < 0.5 and is_on_floor() and not crouching:
		model.one_shot("shoot", 1.6)
	Net.others(_net_fire, [muzzle, ends, w.type], false)
	inventory.changed.emit()


## Situational perk bonuses for one weapon hit.
func _perk_hit_mult(target: Enemy, dist: float) -> float:
	if perk_fx.is_empty():
		return 1.0
	var m := 1.0
	if target.health <= target.max_health * 0.35:
		m += perk("low_hp_dmg")
	if dist <= 8.0:
		m += perk("close_dmg")
	elif dist >= 30.0:
		m += perk("far_dmg")
	if health < max_health * 0.4:
		m += perk("desperate_dmg")
	return m


func _falloff(dist: float, max_range: float) -> float:
	return clampf(1.25 - dist / max_range, 0.4, 1.0)


func _spread(dir: Vector3, deg: float) -> Vector3:
	var r := deg_to_rad(deg) * sqrt(randf())
	var a := randf() * TAU
	var right := dir.cross(Vector3.UP).normalized()
	var up := right.cross(dir).normalized()
	return (dir + (right * cos(a) + up * sin(a)) * tan(r)).normalized()


func _start_reload() -> void:
	var w := inventory.active_weapon()
	if w.is_empty() or _reload_until > 0.0:
		return
	if int(w.in_mag) >= Shards.weapon_mag(w) or int(inventory.ammo.get(w.type, 0)) <= 0:
		return
	var reload_time := float(w.reload) * (1.0 - stat("reload_speed"))
	_reload_until = Time.get_ticks_msec() / 1000.0 + reload_time
	GameData.play_3d("reload", global_position, -8.0)
	model.one_shot("reload", 2.6 / maxf(reload_time, 0.3))


func _finish_reload() -> void:
	_reload_until = 0.0
	var w := inventory.active_weapon()
	if w.is_empty():
		return
	var need := maxi(0, Shards.weapon_mag(w) - int(w.in_mag))
	var take := mini(need, int(inventory.ammo.get(w.type, 0)))
	w.in_mag = int(w.in_mag) + take
	inventory.ammo[w.type] = int(inventory.ammo[w.type]) - take
	inventory.changed.emit()


func is_reloading() -> bool:
	return _reload_until > 0.0


func _on_inventory_changed() -> void:
	_apply_stats()
	var w := inventory.active_weapon()
	var key := "%s:%d" % [w.get("type", ""), int(w.get("rarity", 0))]
	if key != _gun_key:
		_gun_key = key
		model.set_gun(w)
		Net.others(_net_gun, [w.get("type", ""), int(w.get("rarity", 0))])


# ---------------------------------------------------------------- health
## Called on the owning client (by the host or a hazard).
func take_damage(amount: float, from_pos: Vector3, dtype := "kinetic") -> void:
	if not is_local or dead:
		return
	if Barrier.blocks(get_tree(), from_pos + Vector3(0, 1.5, 0), global_position + Vector3(0, 1.2, 0)):
		return  # a barrier between us and the shooter absorbed it
	_last_damage = Time.get_ticks_msec() / 1000.0
	last_hit_type = DamageType.valid(dtype)
	amount *= (1.0 - resist_vs(last_hit_type)) * rig.damage_taken_mult()
	var now_s := Time.get_ticks_msec() / 1000.0
	if perk("hit_resist") > 0.0:
		if now_s > _hit_resist_until:
			_hit_resist = 0.0
		amount *= 1.0 - _hit_resist
		_hit_resist = minf(perk("hit_resist"), _hit_resist + perk("hit_resist") * 0.25)
		_hit_resist_until = now_s + 4.0
	if perk("jet_on_hit") > 0.0:
		jetpack.fuel = minf(jetpack.max_fuel, jetpack.fuel + perk("jet_on_hit"))
	var to_shield := minf(shield, amount)
	shield -= to_shield
	health -= amount - to_shield
	GameData.play_3d("hurt", global_position, -6.0)
	if world.hud:
		world.hud.show_damage_direction(from_pos)
	if health <= 0.0:
		_die()


## Local player: shoved away from `from` (whiteout gusts).
func knockback(from: Vector3, force: float) -> void:
	var away := global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.1 else Vector3.FORWARD
	velocity = away * force + Vector3.UP * force * 0.4


func heal(amount: float) -> void:
	health = minf(max_health, health + amount)


## Damage type of the last hit taken (for the HUD).
var last_hit_type := "kinetic"


## Total resist against one damage type: general damage resist + that type's resist.
func resist_vs(dtype: String) -> float:
	return minf(stat("damage_resist") + stat(DamageType.resist_stat(dtype)), DamageType.PLAYER_RESIST_CAP)


# ---------------------------------------------------------------- medkit
const MEDKIT_HEAL := 35.0
const MEDKIT_COOLDOWN := 24.0
var _medkit_ready_at := 0.0


func has_medkit() -> bool:
	return not inventory.gear.get("medkit", {}).is_empty()


func medkit_cooldown_left() -> float:
	return maxf(0.0, _medkit_ready_at - Time.get_ticks_msec() / 1000.0)


## H: patch yourself up with the equipped medkit.
func use_medkit() -> bool:
	if dead or not has_medkit():
		if world.hud and not has_medkit():
			world.hud.message("No medkit equipped (gear slot).", Color(1, 0.7, 0.4))
		GameData.play_ui("empty", -10.0)
		return false
	if medkit_cooldown_left() > 0.0 or health >= max_health:
		GameData.play_ui("empty", -10.0)
		return false
	heal(MEDKIT_HEAL + stat("heal_power"))
	_medkit_ready_at = Time.get_ticks_msec() / 1000.0 + MEDKIT_COOLDOWN
	GameData.play_ui("pickup_health", -4.0)
	return true


func _die() -> void:
	health = 0.0
	dead = true
	glider.fold()
	if vehicle:
		if world.transit:
			Net.to_host(world.transit._rpc_request_leave, [Net.my_id(), vehicle.vid, vehicle.global_position, vehicle.rotation.y])
		exit_vehicle()
	_respawn_at = Time.get_ticks_msec() / 1000.0 + RESPAWN_TIME
	model.play("death", true)
	GameData.play_3d("death", global_position)
	# Lose some cash on death.
	var lost := int(inventory.cash * 0.1)
	inventory.cash -= lost
	inventory.changed.emit()
	Net.others(_net_died, [])
	if world.hud:
		world.hud.message("You died. Respawning... (-$%d)" % lost, Color(1, 0.4, 0.4))


func _respawn() -> void:
	dead = false
	health = max_health
	shield = max_shield
	jetpack.refill()
	global_position = world.spawn_point()
	velocity = Vector3.ZERO
	model.play("idle", true)
	GameData.play_ui("respawn")
	inventory.save()


## Host -> owner: reward for a kill.
## Local player: advance contracts of `kind` and announce any that completed.
func contract_progress(kind: String, amount := 1) -> void:
	if not is_local:
		return
	for c in inventory.contract_progress(kind, amount):
		GameData.play_ui("Jingles & Stingers/Level Up.wav", -6.0)
		if world.hud:
			if c.has("tier"):
				world.hud.message("%s bounty complete: %s. Claim it at the Kettle bounty board." % [str(c.tier).capitalize(), c.title], Color(0.95, 0.85, 0.4))
			else:
				world.hud.message("Contract complete: %s. Claim it from the Quartermaster at the outpost." % c.title, Color(0.95, 0.85, 0.4))
	inventory.save()


var _travel_last := Vector3.INF


## Horizontal distance covered gliding, in a vehicle or on the shuttle (for bounties).
func _travel_tick() -> void:
	var here := Vector2(global_position.x, global_position.z)
	var last := _travel_last
	_travel_last = global_position
	if last == Vector3.INF:
		return
	var d := here.distance_to(Vector2(last.x, last.z))
	if d > 40.0:
		return   # teleport or respawn
	if glider.gliding:
		add_travel("glide", d)
	elif vehicle or (world.transit and world.transit.on_shuttle(self)):
		add_travel("ride", d)


## Glide / ride distance for bounties, counted in 100 m steps.
var _dist_acc := {"glide": 0.0, "ride": 0.0}


func add_travel(kind: String, metres: float) -> void:
	_dist_acc[kind] = _dist_acc.get(kind, 0.0) + metres
	if _dist_acc[kind] >= 100.0:
		var steps := int(_dist_acc[kind] / 100.0)
		_dist_acc[kind] -= steps * 100.0
		contract_progress(kind, steps)


const SHARD_DROP := 0.08
const SHARD_DROP_ELITE := 0.6


func grant_xp(amount: int, cash: int, from_kill := true, elite := false, kind := "raider") -> void:
	if not is_local:
		return
	inventory.cash += cash
	if from_kill:
		rig.on_kill()
		heal(perk("kill_heal"))
		shield = minf(max_shield, shield + perk("kill_shield"))
		rig.ult_charge = minf(Rig.ULT_MAX, rig.ult_charge + perk("kill_ult"))
		# Raiders carry the odd shard; captains and alphas usually do.
		if randf() < (SHARD_DROP_ELITE if elite else SHARD_DROP):
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			var key := Shards.roll(rng, 1 + inventory.level / 8 + (1 if elite else 0))
			inventory.add_shard(key)
			if world.hud:
				world.hud.message("Found a %s. (K: shards)" % Shards.name_of(key), Shards.tint(key))
		if kind == "wolf":
			contract_progress("wolf")
		else:
			contract_progress("kill")
			if elite:
				contract_progress("captain")
	if inventory.add_xp(amount):
		GameData.play_ui("level_up", 0.0)
		health = max_health
		if world.hud:
			world.hud.message("LEVEL UP! You are now level %d" % inventory.level, Color(1, 0.85, 0.2))
		SteamService.on_level(inventory.level)
	_add_rig_xp(amount)
	inventory.save()


## The active rig earns the same XP on its own track (1-15 for base rigs, 15-40 for specializations).
func _add_rig_xp(amount: int) -> void:
	var pending0 := inventory.rime_pending()
	var gained := inventory.add_rig_xp(rig.id, amount)
	if inventory.rime_pending() > pending0 and world.hud:
		GameData.play_ui("level_up", -2.0)
		world.hud.message("RIME RANK %d! Press P to pick an upgrade card." % int(inventory.rime.rank), Color(0.7, 0.9, 1.0))
	if gained <= 0:
		return
	rig.level = inventory.rig_level(rig.id)
	_apply_stats()
	GameData.play_ui("Jingles & Stingers/Level Up.wav", -4.0)
	if world.hud == null:
		return
	world.hud.message("%s reached rig level %d." % [rig.title, rig.level], rig.color)
	if Rig.is_spec_id(rig.id) and Perks.level_points(rig.level) > Perks.level_points(rig.level - gained):
		world.hud.message("New perk point. Press P to spend it.", rig.color)
	for slot in 3:
		if Rig.SLOT_LEVEL[slot] > rig.level - gained and Rig.SLOT_LEVEL[slot] <= rig.level and not Rig.is_spec_id(rig.id):
			world.hud.message("New ability unlocked: [%s] %s" % [Rig.KEYS[slot], rig.abilities[slot].name], rig.color)
	if rig.level >= Rig.BASE_CAP and Rig.SPECS.has(rig.id):
		var names := []
		for s in Rig.SPECS[rig.id]:
			names.append(Rig.title_of(s))
		world.hud.message("Specializations unlocked: %s. Change rig (B) to pick one." % " / ".join(names), Color(1, 0.85, 0.2))


# ---------------------------------------------------------------- network
func _send_state(delta: float) -> void:
	if not Net.is_online():
		return
	_net_timer += delta
	if _net_timer < NET_RATE:
		return
	_net_timer = 0.0
	_rig_sync_timer -= NET_RATE
	if _rig_sync_timer <= 0.0:
		_rig_sync_timer = 3.0   # lets late joiners pick up our rig
		Net.others(_net_rig, [rig.id])
	Net.others(_net_state, [global_position, rotation.y, model.state, health, dead, display_name], false)


func _net_state(pos: Vector3, yaw: float, anim_state: String, hp: float, is_dead: bool, p_name: String) -> void:
	_net_pos = pos
	_net_yaw = yaw
	_net_anim = anim_state
	health = hp
	dead = is_dead
	if p_name != display_name:
		display_name = p_name
		name_label.text = p_name


func _net_gun(type: String, rarity: int) -> void:
	if type == "":
		model.set_gun({})
	else:
		model.set_gun({"type": type, "rarity": rarity})


func _net_fire(muzzle: Vector3, ends: Array, type: String) -> void:
	for e in ends:
		FX.tracer(world, muzzle, e)
	FX.flash(world, muzzle)
	GameData.play_3d(GameData.WEAPON_TYPES.get(type, GameData.WEAPON_TYPES.pistol).sound, muzzle, -6.0)


func _net_died() -> void:
	dead = true
	model.play("death", true)


func _remote_update(delta: float) -> void:
	if global_position.distance_to(_net_pos) > 12.0:
		global_position = _net_pos
	else:
		global_position = global_position.lerp(_net_pos, clampf(14.0 * delta, 0, 1))
	rotation.y = lerp_angle(rotation.y, _net_yaw, clampf(14.0 * delta, 0, 1))
	if _net_anim in CharacterModel.ONE_SHOTS:
		if model.state != _net_anim:
			model.one_shot(_net_anim)
	else:
		model.play(_net_anim, _net_anim == "death")
