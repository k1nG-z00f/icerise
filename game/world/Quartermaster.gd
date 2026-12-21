@icon("res://addons/at-icons/node3d/person.svg")
class_name Quartermaster
extends Node3D
## Outpost NPC. Talking (E) opens a Dialogue Manager conversation
## (game/dialogue/quartermaster.dialogue) that calls back into this node for
## contracts and the gear shop. Everything acts on the local player only.

const DIALOGUE := "res://game/dialogue/quartermaster.dialogue"
const BALLOON := "res://game/dialogue/outpost_balloon.tscn"
const TALK_RANGE := 3.2
const REROLL_COST := 20

var model: CharacterModel
var last_result := ""
var _talking := false


func _ready() -> void:
	add_to_group("npcs")
	model = CharacterModel.new()
	add_child(model)
	model.tint(Color(0.85, 0.75, 0.5))
	model.play("idle")
	var label := Label3D.new()
	label.text = "Ilse Varga - Quartermaster\n[E] talk"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 2.3
	label.font_size = 30
	label.outline_size = 8
	label.pixel_size = 0.004
	label.modulate = Color(1.0, 0.9, 0.55)
	label.visibility_range_end = 30.0
	add_child(label)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	body.add_child(cs)
	add_child(body)


func _process(_delta: float) -> void:
	# Turn to face the local player when they come close.
	var p := _player()
	if p and p.global_position.distance_to(global_position) < 8.0:
		var to := p.global_position - global_position
		rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), 0.08)


func _player() -> Player:
	return get_tree().current_scene.local_player


func in_range(p: Player) -> bool:
	return p.global_position.distance_to(global_position) <= TALK_RANGE


func talk() -> void:
	var p := _player()
	if _talking or p == null or p.dead:
		return
	_talking = true
	p.inventory.refresh_offers()
	p.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var res: Resource = load(DIALOGUE)
	DialogueManager.show_dialogue_balloon_scene(BALLOON, res, "start", [self])
	if not DialogueManager.dialogue_ended.is_connected(_on_dialogue_ended):
		DialogueManager.dialogue_ended.connect(_on_dialogue_ended)


func _on_dialogue_ended(_res: Resource) -> void:
	_talking = false
	var p := _player()
	if p:
		p.ui_open = false
		p.inventory.save()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------------------------------------------------------------- dialogue API
func player_name() -> String:
	return _player().display_name


func power() -> int:
	return _player().inventory.power()


func cash() -> int:
	return _player().inventory.cash


func parts() -> int:
	return _player().inventory.parts


func contracts_text() -> String:
	var inv := _player().inventory
	if inv.contracts.is_empty():
		return "You have no contracts. Take one from the board."
	var lines := []
	for c in inv.contracts:
		lines.append("%s: %s (%d/%d)" % [c.title, c.text, int(c.progress), int(c.goal)])
	return "Your contracts:\n" + "\n".join(lines)


func can_take_more() -> bool:
	return _player().inventory.contracts.size() < Inventory.MAX_CONTRACTS


func offer_text(i: int) -> String:
	var offers: Array = _player().inventory.contract_offers
	if i >= offers.size():
		return "-"
	var c: Dictionary = offers[i]
	return "%s: %s  ($%d, %d parts, %d XP)" % [c.title, c.text, c.reward_cash, c.reward_parts, c.reward_xp]


func accept(i: int) -> void:
	var inv := _player().inventory
	var title: String = inv.contract_offers[i].title if i < inv.contract_offers.size() else "?"
	last_result = ("Contract taken: %s. Good hunting." % title) if inv.accept_contract(i) else "You can't take more contracts right now."
	inv.save()


func claimable_count() -> int:
	return _player().inventory.claimable().size()


func claim() -> void:
	var p := _player()
	var r: Array = p.inventory.claim_contracts()
	last_result = "Paid out %d contract(s): $%d, %d parts and %d XP." % [r[3], r[0], r[1], r[2]]
	if r[4]:
		p.health = p.max_health
		last_result += " And you've earned a promotion - level %d." % p.inventory.level
		GameData.play_ui("level_up", 0.0)
	GameData.play_ui("pickup_cash", -4.0)
	p.inventory.save()


func reroll_offers() -> void:
	var inv := _player().inventory
	if inv.cash < REROLL_COST:
		last_result = "New postings cost $%d. Come back with cash." % REROLL_COST
		return
	inv.cash -= REROLL_COST
	inv.contract_offers.clear()
	inv.refresh_offers()
	last_result = "Fresh postings are up."
	inv.save()


# ---------------------------------------------------------------- heatcore infusion
func heatcore() -> int:
	return _player().inventory.heatcore


## Equipped item `i` (0-1 weapons, then the gear slots in Gear.SLOTS order), or {}.
func _equipped(i: int) -> Dictionary:
	var eq: Array = _player().inventory.equipped()
	return eq[i] if i < eq.size() else {}


func infusable(i: int) -> bool:
	var item := _equipped(i)
	return not item.is_empty() and not Gear.infuse_cost(item).is_empty()


func infuse_label(i: int) -> String:
	var item := _equipped(i)
	if item.is_empty():
		return "-"
	var cost := Gear.infuse_cost(item)
	var r := Gear.item_rarity(item)
	return "%s (%s -> %s): %d heatcore, %d parts" % [item.name, GameData.rarity_name(r), GameData.rarity_name(r + 1), cost[0], cost[1]]


func infuse(i: int) -> void:
	var p := _player()
	var item := _equipped(i)
	if item.is_empty():
		last_result = "There's nothing in that slot."
		return
	var err: String = p.inventory.infuse(item)
	if err != "":
		last_result = err
		return
	last_result = "Done. Your %s is %s now, Power %d. Careful, it's still warm." %[item.name, GameData.rarity_name(Gear.item_rarity(item)), Gear.power(item)]
	GameData.play_ui("level_up", -2.0)
	p.inventory.save()   # stats re-apply through inventory.changed


# ---------------------------------------------------------------- shop
const CATALYST_PRICE := 300


func shard_price() -> int:
	return 80 + 20 * _player().inventory.level


func catalysts() -> int:
	return _player().inventory.catalysts


func buy_shard() -> void:
	var inv := _player().inventory
	var price := shard_price()
	if inv.cash < price:
		last_result = "A shard cache is $%d. You have $%d." % [price, inv.cash]
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var key := Shards.roll(rng, 1 + inv.level / 8)
	inv.cash -= price
	inv.add_shard(key)
	last_result = "Cracked it open for you: a %s. Press K to set it in a weapon or your rig's harness." % Shards.name_of(key)
	GameData.play_ui("pickup_weapon", -2.0)
	inv.save()


func drill_price(large: bool) -> int:
	var lvl := _player().inventory.level
	return (450 + 25 * lvl) if large else (150 + 10 * lvl)


func drills_held() -> String:
	var d: Dictionary = _player().inventory.drills
	return "%d small and %d large" % [int(d.small), int(d.large)]


func buy_drill(large: bool) -> void:
	var inv := _player().inventory
	var price := drill_price(large)
	var size := "large" if large else "small"
	if inv.cash < price:
		last_result = "A %s drill rig kit is $%d. You have $%d." % [size, price, inv.cash]
		return
	inv.cash -= price
	inv.add_drill(size)
	last_result = "One %s drill rig. Set it on hot ground near a heat vent (J, or Shift+J for a large one) and guard it till the tank's full. You hold %s." % [size, drills_held()]
	GameData.play_ui("pickup_weapon", -2.0)
	inv.save()


const PAD_PRICE := 60


func pad_price() -> int:
	return PAD_PRICE


func pads() -> int:
	return int(_player().inventory.pads)


func buy_pad() -> void:
	var inv := _player().inventory
	if inv.cash < PAD_PRICE:
		last_result = "A glider pad kit is $%d. You have $%d." % [PAD_PRICE, inv.cash]
		return
	inv.cash -= PAD_PRICE
	inv.pads = int(inv.pads) + 1
	inv.changed.emit()
	last_result = "One glider pad kit. Press L on open ground to set it down, then step on it. You hold %d." % int(inv.pads)
	GameData.play_ui("pickup_weapon", -2.0)
	inv.save()


func buy_catalyst() -> void:
	var inv := _player().inventory
	if inv.cash < CATALYST_PRICE:
		last_result = "A frostmark catalyst is $%d. You have $%d." % [CATALYST_PRICE, inv.cash]
		return
	inv.cash -= CATALYST_PRICE
	inv.catalysts += 1
	inv.changed.emit()
	last_result = "One catalyst. Burn it on an upgrade (ctrl + right-click at a bench) and the frostmark comes one time in two. You hold %d." % inv.catalysts
	GameData.play_ui("pickup_ammo", -2.0)
	inv.save()


func gear_price(tier: int) -> int:
	var lvl := _player().inventory.level
	return (60 if tier == 0 else 220) * lvl


func buy_gear(tier: int) -> void:
	var p := _player()
	var inv := p.inventory
	var price := gear_price(tier)
	if inv.cash < price:
		last_result = "That's $%d. You have $%d." % [price, inv.cash]
		return
	if not inv.has_room() and inv.backpack.size() >= Inventory.BACKPACK_SIZE:
		last_result = "Your backpack is full. Salvage something first."
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var g := Gear.roll_gear(rng, inv.level, 1 if tier == 0 else 2)
	inv.cash -= price
	inv.add_item(g)
	var where := "equipped it" if inv.gear.get(g.slot, {}) == g else "it's in your backpack"
	last_result = "Here: %s, %s %s by %s. Power %d - %s." % [g.name, GameData.rarity_name(g.rarity), Gear.SLOT_NAMES[g.slot], Gear.maker_name(g), Gear.power(g), where]
	GameData.play_ui("pickup_weapon", -2.0)
	inv.save()
