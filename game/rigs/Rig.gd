@icon("res://addons/at-icons/node3d/armor_chestplate.svg")
class_name Rig
extends Node3D
## Base class for rigs (player classes). A rig sets base stats and owns two abilities
## (Q, F) plus an ultimate (G) that charges from damage dealt.
##
## Every player node has exactly one child named "Rig". The owner runs the abilities;
## the visible effects go through the _net_* functions below, which live on the base
## class so any client can draw any rig's effects.

const ULT_MAX := 100.0
const ULT_PER_DAMAGE := 0.5        # ~200 damage dealt fills the ultimate
const KEYS := ["Q", "F", "G"]

## Registry: id -> script path. Add new rigs here. Base rigs first, then specializations.
const RIGS := {
	"bulwark": "res://game/rigs/Bulwark.gd",
	"skirmisher": "res://game/rigs/Skirmisher.gd",
	"marksman": "res://game/rigs/Marksman.gd",
	"fieldwright": "res://game/rigs/Fieldwright.gd",
	"vaultrunner": "res://game/rigs/specs/Vaultrunner.gd",
	"emberwing": "res://game/rigs/specs/Emberwing.gd",
	"glacier": "res://game/rigs/specs/Glacier.gd",
	"ram": "res://game/rigs/specs/Ram.gd",
	"longwatch": "res://game/rigs/specs/Longwatch.gd",
	"stormline": "res://game/rigs/specs/Stormline.gd",
	"warden": "res://game/rigs/specs/Warden.gd",
	"sparkwright": "res://game/rigs/specs/Sparkwright.gd",
}
const DEFAULT_RIG := "skirmisher"

## Base rig -> its two specializations (unlocked when the base rig reaches BASE_CAP).
const SPECS := {
	"skirmisher": ["vaultrunner", "emberwing"],
	"bulwark": ["glacier", "ram"],
	"marksman": ["longwatch", "stormline"],
	"fieldwright": ["warden", "sparkwright"],
}
const BASE_CAP := 15
const SPEC_CAP := 40
## Level each ability slot (Q, F, G) unlocks at on a base rig. Specializations have all three.
const SLOT_LEVEL := [1, 3, 6]
const LEVEL_DAMAGE := 0.01     # +1% weapon damage per rig level above 1
const LEVEL_HEALTH := 1.5      # +1.5 max health per rig level above 1

# --- stats (subclasses set these in _init) ---
var id := ""
var title := ""
var tagline := ""
var color := Color.WHITE
var max_health := 100.0
var max_shield := 50.0
var speed_mult := 1.0
var max_fuel := 100.0
var weapon_bonus_type := ""
var weapon_bonus := 0.10
## Damage type of this rig's abilities (see DamageType).
var dtype := "kinetic"

## Ability slots: [{name, desc, cooldown}] for Q and F, then the ultimate in slot 2.
var abilities: Array[Dictionary] = []

var player: Player
var ult_charge := 0.0
var _ready_at := [0.0, 0.0, 0.0]
var _pending: Array[int] = []


const ULT_DECAY := 1.0           # % per second while charging and out of combat
const ULT_DECAY_DELAY := 8.0     # seconds without firing or being hit before decay starts


func _physics_process(delta: float) -> void:
	while not _pending.is_empty():
		try_use(_pending.pop_front())
	if ult_decaying():
		ult_charge = maxf(0.0, ult_charge - ULT_DECAY * delta)


## A charging (not yet ready) ultimate slowly bleeds out when you leave the fight.
func ult_decaying() -> bool:
	return player != null and player.is_local and not player.dead and ult_charge > 0.0 \
		and ult_charge < ULT_MAX and player.out_of_combat_for() > ULT_DECAY_DELAY


static func create(rig_id: String) -> Rig:
	var path: String = RIGS.get(rig_id, RIGS[DEFAULT_RIG])
	var r: Rig = load(path).new()
	r.name = "Rig"
	return r


static func ids() -> Array:
	return RIGS.keys()


static func title_of(rig_id: String) -> String:
	var r := create(rig_id)
	var t := r.title
	r.free()
	return t


static func base_ids() -> Array:
	return SPECS.keys()


## "" for a base rig, else the base rig a specialization grows out of.
static func parent_of(rig_id: String) -> String:
	for b in SPECS:
		if rig_id in SPECS[b]:
			return b
	return ""


static func is_spec_id(rig_id: String) -> bool:
	return parent_of(rig_id) != ""


static func cap_of(rig_id: String) -> int:
	return SPEC_CAP if is_spec_id(rig_id) else BASE_CAP


static func start_level(rig_id: String) -> int:
	return BASE_CAP if is_spec_id(rig_id) else 1


## Rig XP needed to go from `lvl` to lvl + 1.
static func xp_needed(lvl: int) -> int:
	return 30 + 15 * lvl


# Rig level of the owner (set by Player; remote copies stay at 1, only the owner uses it).
var level := 1


func slot_unlocked(slot: int) -> bool:
	return is_spec_id(id) or level >= SLOT_LEVEL[slot]


func level_health() -> float:
	return LEVEL_HEALTH * (level - 1)


func _ready() -> void:
	player = get_parent() as Player
	Net.expose([_net_wall, _net_dome, _net_burst, _net_flashbang, _net_aura,
		_net_line, _net_turret, _net_beacon, _net_overhaul, _net_surge])


# ---------------------------------------------------------------- queries
func now() -> float:
	return Time.get_ticks_msec() / 1000.0


## 0 = ready, otherwise seconds left. Slot 2 (ultimate) uses charge instead.
func cooldown_left(slot: int) -> float:
	return maxf(0.0, _ready_at[slot] - now())


func ult_ready() -> bool:
	return ult_charge >= ULT_MAX


func damage_mult(weapon_type: String) -> float:
	return 1.0 + (weapon_bonus if weapon_type == weapon_bonus_type else 0.0) + LEVEL_DAMAGE * (level - 1)


## Extra multiplier for a weapon hit on a specific raider (specializations override).
func target_mult(_e: Enemy) -> float:
	return 1.0


## Owner, after each weapon hit lands on a raider.
func on_hit(_e: Enemy, _dmg: float, _crit: bool) -> void:
	pass


## Multiplier on incoming damage (owner).
func damage_taken_mult() -> float:
	return 1.0


func fire_rate_mult() -> float:
	return 1.0


## Damage multiplier for critical (head) hits.
func crit_mult() -> float:
	return 2.0


## Owner, once per shot: true turns this shot into a critical hit.
func consume_forced_crit() -> bool:
	return false


# ---------------------------------------------------------------- owner hooks
func handle_input(event: InputEvent) -> bool:
	for slot in 3:
		if event.is_action_pressed(["ability_1", "ability_2", "ultimate"][slot]):
			# Raycasts (aim_point etc.) only work inside the physics step, so defer.
			if not _pending.has(slot):
				_pending.append(slot)
			return true
	return false


func try_use(slot: int) -> bool:
	if player.dead or player.ui_open:
		return false
	if not slot_unlocked(slot):
		GameData.play_ui("empty", -10.0)
		if player.world.hud:
			player.world.hud.message("%s unlocks at %s level %d." % [abilities[slot].name, title, SLOT_LEVEL[slot]], Color(1, 0.7, 0.4))
		return false
	if slot == 2:
		if not ult_ready():
			GameData.play_ui("empty", -10.0)
			return false
	elif cooldown_left(slot) > 0.0:
		GameData.play_ui("empty", -10.0)
		return false
	if not _activate(slot):
		return false
	if slot == 2:
		ult_charge = 0.0
	else:
		_ready_at[slot] = now() + float(abilities[slot].cooldown) * (1.0 - player.stat("cooldown"))
	return true


## Subclasses: perform the ability, return false if it could not be used.
func _activate(_slot: int) -> bool:
	return false


func add_charge(damage: float) -> void:
	ult_charge = minf(ULT_MAX, ult_charge + damage * ULT_PER_DAMAGE * (1.0 + player.stat("ult_charge")))


func on_kill() -> void:
	pass


## Owner, every physics frame (for timed effects).
func physics_tick(_delta: float) -> void:
	pass


func reset_cooldown(slot: int) -> void:
	_ready_at[slot] = 0.0


# ---------------------------------------------------------------- shared helpers
func aim_point(max_dist: float) -> Vector3:
	var cam := player.camera
	var from := cam.global_position
	var to := from - cam.global_basis.z * max_dist
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1 | 4
	q.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if hit else to


## The living raider under the crosshair (direct hit, or the closest one to the aim ray).
func aimed_enemy(max_dist: float) -> Enemy:
	var cam := player.camera
	var from := cam.global_position
	var dir := -cam.global_basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * max_dist)
	q.collision_mask = 1 | 4
	q.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit and hit.collider is Enemy and not hit.collider.dead:
		return hit.collider
	var limit: float = (hit.position as Vector3).distance_to(from) if hit else max_dist
	var best: Enemy = null
	var best_score := 0.0
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var to: Vector3 = e.global_position + Vector3(0, 1.0, 0) - from
		var d := to.length()
		if d > limit + 1.0:
			continue
		var cosang := dir.dot(to / d)
		# Within ~4 degrees, or ~1.5 m of the ray at close range.
		if cosang > 0.0 and (cosang > 0.9975 or (d * sqrt(maxf(0.0, 1.0 - cosang * cosang)) < 1.5)) and cosang > best_score:
			best_score = cosang
			best = e
	return best


func cam_forward_flat() -> Vector3:
	var f := -player.cam_yaw.global_basis.z
	f.y = 0
	return f.normalized()


## Shards in this rig's ability harness (owner only; 0 for remote copies).
func _harness(color: String) -> float:
	if player == null or not player.is_local:
		return 0.0
	return player.inventory.rig_shard_bonus(id, color)


## Ability damage multiplier from ember shards in the harness.
func ability_power() -> float:
	return 1.0 + Shards.A_POWER * _harness("ember")


## Ability radius multiplier from gale shards in the harness.
func ability_area() -> float:
	return 1.0 + Shards.A_AREA * _harness("gale")


## Owner-side area damage; each hit is applied by the host through World.hit_enemy.
func damage_area(center: Vector3, radius: float, dmg: float) -> int:
	var n := 0
	radius *= ability_area()
	dmg *= ability_power()
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		if e.global_position.distance_to(center) <= radius:
			player.world.hit_enemy(e, dmg, false, e.global_position + Vector3(0, 1.2, 0), dtype)
			add_charge(dmg)
			n += 1
	return n


## Owner: arc from `src` to up to `count` other living raiders within `radius`.
func chain_from(src: Enemy, count: int, radius: float, dmg: float, tint: Color) -> int:
	var from := src.global_position + Vector3(0, 1.2, 0)
	var n := 0
	radius *= ability_area()
	dmg *= ability_power()
	for e in get_tree().get_nodes_in_group("enemies"):
		if n >= count:
			break
		if e == src or e.dead or e.global_position.distance_to(src.global_position) > radius:
			continue
		var to: Vector3 = e.global_position + Vector3(0, 1.2, 0)
		Net.all(_net_line, [from, to, tint])
		player.world.hit_enemy(e, dmg, false, to, dtype)
		add_charge(dmg)
		n += 1
	return n


func set_aura(on: bool) -> void:
	Net.all(_net_aura, [on, color])


func world_fx_root() -> Node:
	return player.world


# ---------------------------------------------------------------- effects (all clients)
func _net_wall(pos: Vector3, yaw: float, duration: float, tint: Color) -> void:
	Barrier.spawn_wall(world_fx_root(), pos, yaw, duration, tint)


func _net_dome(pos: Vector3, r: float, duration: float, tint: Color) -> void:
	Barrier.spawn_dome(world_fx_root(), pos, r, duration, tint)


func _net_burst(pos: Vector3, r: float, tint: Color) -> void:
	_ring(pos, r, tint, 0.35)
	FX.flash(world_fx_root(), pos + Vector3(0, 0.5, 0), tint, 3.0)
	GameData.play_3d("Hollywood/Deathpunch.wav", pos, -6.0, 1.3)


func _net_flashbang(pos: Vector3, r: float) -> void:
	_ring(pos, r, Color(1, 1, 0.85), 0.25)
	FX.flash(world_fx_root(), pos + Vector3(0, 0.6, 0), Color(1, 1, 0.9), 6.0)
	GameData.play_3d("Hollywood/Mini Rocket Shot.wav", pos, -4.0, 1.6)
	# Players caught close to the blast get a brief white-out on their own screen.
	var lp: Player = player.world.local_player
	if lp and lp.global_position.distance_to(pos) < r * 0.6 and lp.world.hud and lp.world.hud.has_method("flash_white"):
		lp.world.hud.flash_white(0.5)


func _net_aura(on: bool, tint: Color) -> void:
	# Simple glow around the player while a buff is active.
	var a := get_node_or_null("Aura") as OmniLight3D
	if on and a == null:
		a = OmniLight3D.new()
		a.name = "Aura"
		a.light_color = tint
		a.light_energy = 2.0
		a.omni_range = 3.0
		a.position.y = 1.0
		add_child(a)
	elif not on and a:
		a.queue_free()


## A short-lived beam between two points (grapple line).
func _net_line(from: Vector3, to: Vector3, tint: Color) -> void:
	FX.tracer(world_fx_root(), from, to, tint)
	GameData.play_3d("Sci-Fi/Turret Reload.wav", from, -6.0, 1.5)


func _net_turret(pos: Vector3, tag: String, owner_peer: int, duration: float) -> void:
	var t := Turret.new()
	t.name = "Turret_" + tag
	t.owner_peer = owner_peer
	t.lifetime = minf(duration, 30.0)
	world_fx_root().add_child(t)
	t.global_position = pos


func _net_beacon(pos: Vector3, r: float, duration: float) -> void:
	var b := MendBeacon.new()
	b.radius = minf(r, 10.0)
	b.lifetime = minf(duration, 10.0)
	world_fx_root().add_child(b)
	b.global_position = pos


## Every client restocks its own player if it is within range.
func _net_overhaul(pos: Vector3, r: float) -> void:
	_ring(pos, minf(r, 20.0), Color(0.95, 0.85, 0.3), 0.5)
	GameData.play_3d("pickup_ammo", pos, -2.0, 0.8)
	var lp: Player = player.world.local_player
	if lp == null or lp.dead or lp.global_position.distance_to(pos) > minf(r, 20.0):
		return
	lp.shield = lp.max_shield
	for t in lp.inventory.ammo:
		lp.inventory.add_ammo(t, int(Inventory.MAX_AMMO.get(t, 100)) / 2)
	if lp.world.hud:
		lp.world.hud.message("Restocked: shields full, ammo topped up.", Color(0.95, 0.85, 0.3))


## Sparkwright's Surge Field: every client tops up its own player if it is within range.
func _net_surge(pos: Vector3, r: float) -> void:
	var rr := minf(r, 20.0)
	_ring(pos, rr, Color(0.55, 0.8, 1.0), 0.45)
	FX.flash(world_fx_root(), pos + Vector3(0, 1.0, 0), Color(0.55, 0.8, 1.0), 5.0)
	GameData.play_3d("Hollywood/Mini Rocket Shot.wav", pos, -6.0, 0.7)
	var lp: Player = player.world.local_player
	if lp == null or lp.dead or lp.global_position.distance_to(pos) > rr:
		return
	lp.shield = lp.max_shield
	lp.heal(25.0)
	if lp.world.hud:
		lp.world.hud.message("Surge Field: shields full.", Color(0.55, 0.8, 1.0))


func _ring(pos: Vector3, r: float, tint: Color, dur: float) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.85
	tm.outer_radius = 1.0
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(tint, 0.8)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world_fx_root().add_child(mi)
	mi.global_position = pos + Vector3(0, 0.3, 0)
	mi.scale = Vector3(0.3, 1, 0.3)
	var t := mi.create_tween().set_parallel()
	t.tween_property(mi, "scale", Vector3(r, 1, r), dur)
	t.tween_property(m, "albedo_color:a", 0.0, dur)
	t.chain().tween_callback(mi.queue_free)
