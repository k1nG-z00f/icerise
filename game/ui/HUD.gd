@icon("res://addons/at-icons/control/controller.svg")
class_name HUD
extends CanvasLayer
## In-game UI: crosshair, hit markers, health/shield/XP, ammo, cash, feed, loot
## compare card, inventory screen (Tab) and pause menu (Esc). Built in code.

const RIG_SWAP_CALM := 6.0   # seconds without firing or being hit before the rig can change

var player: Player
var world: Node

var _crosshair: Crosshair
var _hp_bar: ProgressBar
var _shield_bar: ProgressBar
var _xp_bar: ProgressBar
var _level_label: Label
var _hp_label: Label
var _weapon_label: Label
var _ammo_label: Label
var _slots_label: Label
var _cash_label: Label
var _info_label: Label
var _zone_id := ""
var _place_name := ""
var _feed: VBoxContainer
var _banner: VBoxContainer
var _banner_title: Label
var _banner_sub: Label
var _banner_tween: Tween
var _prompt: PanelContainer
var _prompt_label: RichTextLabel
var _damage_flash: ColorRect
var _inv_panel: PanelContainer
var _inv_slots: GridContainer
var _inv_grid: GridContainer
var _inv_detail: RichTextLabel
var _pause_panel: PanelContainer
var _pause_center: CenterContainer
var _pause_card: PanelContainer
var _pause_info: Label
var _dead_label: Label
var _ability_bar: AbilityBar
var _rig_picker: RigPicker
var _perks: PerkPanel
var _shards: ShardPanel
var _white_flash: ColorRect
var _event_box: VBoxContainer
var _event_title: Label
var _event_goal: Label
var _event_bar: ProgressBar
var _event_meta: Label
var _contracts_label: Label
var _compass: Compass
var _map: WorldMap


func bind(p: Player, w: Node) -> void:
	player = p
	world = w
	player.inventory.changed.connect(_refresh_inventory_bits)
	_refresh_inventory_bits()
	_ability_bar.player = p
	_compass.player = p
	_compass.world = w
	_map.player = p
	_map.world = w


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_damage_flash = ColorRect.new()
	_damage_flash.color = Color(0.8, 0.05, 0.05, 0.0)
	_damage_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_damage_flash)

	_crosshair = Crosshair.new()
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_crosshair)

	# Bottom-left: vitals
	var vitals := VBoxContainer.new()
	vitals.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	vitals.position = Vector2(24, -150)
	vitals.grow_vertical = Control.GROW_DIRECTION_BEGIN
	vitals.custom_minimum_size = Vector2(300, 0)
	root.add_child(vitals)
	_level_label = _label(vitals, "Level 1", 18)
	_xp_bar = _bar(vitals, Color(0.95, 0.8, 0.2), 6)
	_shield_bar = _bar(vitals, Color(0.3, 0.65, 1.0), 12)
	_hp_bar = _bar(vitals, Color(0.85, 0.2, 0.2), 18)
	_hp_label = _label(vitals, "100 / 100", 14)

	# Bottom-right: weapon
	var weapon_box := VBoxContainer.new()
	weapon_box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	weapon_box.position = Vector2(-344, -130)
	weapon_box.custom_minimum_size = Vector2(320, 0)
	weapon_box.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(weapon_box)
	_weapon_label = _label(weapon_box, "", 20)
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label = _label(weapon_box, "", 34)
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_slots_label = _label(weapon_box, "", 14)
	_slots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# Top-right: cash and world info
	var top_right := VBoxContainer.new()
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.position = Vector2(-324, 16)
	top_right.custom_minimum_size = Vector2(300, 0)
	root.add_child(top_right)
	_cash_label = _label(top_right, "$0", 24)
	_cash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cash_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	_info_label = _label(top_right, "", 14)
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Event tracker (closest active world event)
	_event_box = VBoxContainer.new()
	_event_box.add_theme_constant_override("separation", 2)
	_event_box.visible = false
	top_right.add_child(_event_box)
	_label(_event_box, "", 6)  # spacer
	_event_title = _label(_event_box, "", 20)
	_event_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_event_goal = _label(_event_box, "", 14)
	_event_goal.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_event_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_event_bar = _bar(_event_box, Color.WHITE, 8)
	_event_bar.max_value = 1.0
	_event_bar.step = 0.0
	_event_meta = _label(_event_box, "", 14)
	_event_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Contract tracker
	_contracts_label = _label(top_right, "", 14)
	_contracts_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_contracts_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))

	# Top-centre: compass strip
	_compass = Compass.new()
	root.add_child(_compass)

	# Top-left: feed (starts below the compass so narrow windows don't overlap it)
	_feed = VBoxContainer.new()
	_feed.position = Vector2(20, 76)
	_feed.custom_minimum_size = Vector2(520, 0)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)

	# Upper centre: zone / settlement banner
	_banner = VBoxContainer.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.position.y = 120
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.modulate.a = 0.0
	root.add_child(_banner)
	_banner_title = _label(_banner, "", 34)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_constant_override("outline_size", 8)
	_banner_sub = _label(_banner, "", 17)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_constant_override("outline_size", 6)

	# Centre-bottom: loot prompt / compare card
	_prompt = PanelContainer.new()
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.position = Vector2(-170, -250)
	_prompt.custom_minimum_size = Vector2(340, 0)
	_prompt.visible = false
	root.add_child(_prompt)
	_prompt_label = RichTextLabel.new()
	_prompt_label.bbcode_enabled = true
	_prompt_label.fit_content = true
	_prompt_label.scroll_active = false
	_prompt_label.custom_minimum_size = Vector2(320, 0)
	_prompt.add_child(_prompt_label)

	_dead_label = _label(root, "YOU DIED", 64)
	_dead_label.anchor_left = 0.0
	_dead_label.anchor_right = 1.0
	_dead_label.anchor_top = 0.5
	_dead_label.anchor_bottom = 0.5
	_dead_label.offset_top = -44
	_dead_label.offset_bottom = 44
	_dead_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dead_label.add_theme_color_override("font_color", Color(0.9, 0.2, 0.2))
	_dead_label.visible = false

	_ability_bar = AbilityBar.new()
	root.add_child(_ability_bar)

	_white_flash = ColorRect.new()
	_white_flash.color = Color(1, 1, 1, 0)
	_white_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_white_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_white_flash)

	_map = WorldMap.new()
	root.add_child(_map)
	_build_inventory(root)
	_build_pause(root)
	_rig_picker = RigPicker.new()
	root.add_child(_rig_picker)
	_rig_picker.picked.connect(_on_rig_picked)
	_perks = PerkPanel.new()
	root.add_child(_perks)
	_shards = ShardPanel.new()
	root.add_child(_shards)
	_bounties = BountyPanel.new()
	root.add_child(_bounties)


var _bounties: BountyPanel


func bounties_open() -> bool:
	return _bounties.visible


func toggle_bounties() -> void:
	if _bounties.visible:
		_bounties.visible = false
		player.ui_open = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if _inv_panel.visible or _pause_panel.visible or _rig_picker.visible or _perks.visible or _shards.visible or player.dead:
		return
	_bounties.open(player)
	player.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameData.play_ui("ui_open", -10.0)


func _label(parent: Control, text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _bar(parent: Control, c: Color, h: int) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(300, h)
	var fill := UITheme.box(c, c.lightened(0.35), 0, 3, 0.0)
	fill.border_width_top = 1
	var bg := UITheme.box(Color(0.02, 0.03, 0.05, 0.6), Color(1, 1, 1, 0.12), 1, 3, 0.0)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", bg)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(b)
	return b


# ---------------------------------------------------------------- per-frame
func _process(delta: float) -> void:
	if player == null:
		return
	_hp_bar.max_value = player.max_health
	_hp_bar.value = player.health
	_shield_bar.max_value = player.max_shield
	_shield_bar.value = player.shield
	_hp_label.text = "%d HP   %d Shield" % [ceili(player.health), ceili(player.shield)]
	_dead_label.visible = player.dead
	_damage_flash.color.a = maxf(0.0, _damage_flash.color.a - delta * 1.5)
	_white_flash.color.a = maxf(0.0, _white_flash.color.a - delta * 1.2)
	var w := player.inventory.active_weapon()
	if not w.is_empty():
		var reserve := int(player.inventory.ammo.get(w.type, 0))
		_ammo_label.text = "RELOADING" if player.is_reloading() else "%d / %d" % [int(w.in_mag), reserve]
	_crosshair.aiming = player.aiming
	_crosshair.visible = not _inv_panel.visible and not player.dead
	var online := "Solo" if not Net.is_online() else "%s  -  %d players%s" % [Net.world_name(), get_tree().get_nodes_in_group("players").size(), "  (host)" if Net.is_host() else ""]
	var p := player.global_position
	var zone := Zones.at(p.x, p.z)
	var place: Dictionary = world.builder.site_at(p.x, p.z) if world and world.builder and Net.instance == "" else {}
	_info_label.text = "%s\n%s%s\n%d, %d  alt %dm" % [online, Zones.label(zone),
		("\n" + str(place.name)) if not place.is_empty() else "", p.x, p.z, p.y]
	if zone.id != _zone_id and Net.instance == "":
		if true:
			banner(zone.name, "Recommended level %d-%d" % [int(zone.min), int(zone.max)], zone.color)
		_zone_id = zone.id
	var place_name: String = place.get("name", "")
	if place_name != _place_name:
		if place_name != "":
			banner(place_name, Settlements.KINDS[place.kind].label, Color(1.0, 0.88, 0.6))
		_place_name = place_name
	_update_prompt()
	_update_event_tracker()


const _COMPASS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]


func _update_event_tracker() -> void:
	var dir: EventDirector = world.events
	var ev: Dictionary = dir.tracked() if dir else {}
	_event_box.visible = not ev.is_empty()
	if ev.is_empty():
		return
	var k: Dictionary = dir.info(ev)
	_event_title.text = "%s  (Lv %d)" % [dir.title_of(ev), int(ev.level)]
	_event_title.add_theme_color_override("font_color", k.color)
	_event_goal.text = dir.goal_of(ev)
	_event_bar.value = float(ev.progress)
	(_event_bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = k.color
	var to: Vector3 = ev.pos - player.global_position
	# -Z is north; compass bearing clockwise from north.
	var bearing := fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0)
	var secs := int(dir.remaining(ev))
	_event_meta.text = dir.status_text(ev) + "%d%%   %d m %s   %d:%02d left" % [int(ev.progress * 100.0), int(Vector2(to.x, to.z).length()), _COMPASS[int(round(bearing / 45.0)) % 8], secs / 60, secs % 60]


func _update_prompt() -> void:
	var l: LootDrop = world.loot_near(player.global_position, 2.6, true) if not player.dead else null
	if l == null and not player.dead and not _inv_panel.visible:
		var v: HeatVent = world.vent_near(player)
		if v:
			_prompt.visible = true
			if v.is_extracting():
				_prompt_label.text = "[center][color=#fa5]Extracting heatcore... %d%%[/color][/center]" % int(v.progress() * 100.0)
			elif v.is_ready():
				_prompt_label.text = "[center][b]Hold E[/b] to extract %d heatcore[/center]" % v.amount
			else:
				var left := int(v.cooldown_left())
				_prompt_label.text = "[center][color=#aaa]Vent recovering: %d:%02d[/color][/center]" % [left / 60, left % 60]
			var inv := player.inventory
			if int(inv.drills.small) + int(inv.drills.large) > 0:
				_prompt_label.text += "\n[center][color=#fb6]Step back and press [b]J[/b] for a drill rig[/color] (%d small, %d large: Shift+J)[/center]" % [int(inv.drills.small), int(inv.drills.large)]
			return
	if l == null or _inv_panel.visible:
		_prompt.visible = false
		return
	_prompt.visible = true
	var item: Dictionary = l.data.weapon if l.data.kind == "weapon" else l.data.item
	_prompt_label.text = "[center][b]E[/b] to pick up[/center]\n" + item_card(item, _equipped_counterpart(item))


## What a new item would replace: the active weapon, or the gear in the same slot.
func _equipped_counterpart(item: Dictionary) -> Dictionary:
	if Gear.is_gear(item):
		return player.inventory.gear.get(item.slot, {})
	return player.inventory.active_weapon()


## BBCode stat card for a weapon or gear piece, optionally compared with another item.
static func item_card(item: Dictionary, compare := {}) -> String:
	if item.is_empty():
		return "none"
	var c := GameData.rarity_color(int(item.rarity)).to_html(false)
	var up := Gear.upgrades(item)
	var up_txt := "  +%d" % up if up > 0 else ""
	var kind_name: String = Gear.SLOT_NAMES[item.slot] if Gear.is_gear(item) else GameData.WEAPON_TYPES[item.type].name
	var s := "[color=#%s][b]%s%s[/b][/color]\n[color=#%s]%s %s  -  Lv %d[/color]\n" % [c, item.name, up_txt, c, GameData.rarity_name(int(item.rarity)), kind_name, int(item.level)]
	s += "[color=#aaa]%s  -  Power %d[/color]\n" % [Gear.maker_name(item), Gear.power(item)]
	var cmp := not compare.is_empty() and Gear.is_gear(compare) == Gear.is_gear(item)
	if not Gear.is_gear(item):
		var el := DamageType.of_weapon(item)
		if el != "kinetic":
			s += "[color=#%s]%s rounds[/color]\n" % [DamageType.color(el).to_html(false), DamageType.NAMES[el]]
		s += _stat("Damage", item.damage * item.pellets, compare.get("damage", 0.0) * compare.get("pellets", 1) if cmp else -1.0, "%.0f")
		s += _stat("Fire rate", item.rpm, compare.get("rpm", -1.0) if cmp else -1.0, "%.0f rpm")
		s += _stat("Magazine", float(Shards.weapon_mag(item)), float(Shards.weapon_mag(compare)) if cmp else -1.0, "%.0f")
		s += _stat("Reload", item.reload, compare.get("reload", -1.0) if cmp else -1.0, "%.2fs", true)
		s += _stat("DPS", GameData.weapon_dps(item), GameData.weapon_dps(compare) if cmp else -1.0, "%.0f")
	for st in item.get("stats", {}):
		var v := Gear.stat_value(item, st)
		var line := Gear.fmt_stat(st, v)
		if cmp:
			var o := Gear.stat_value(compare, st)
			if not is_equal_approx(v, o):
				line += "  [color=%s]%s[/color]" % ["#5f5" if v > o else "#f55", "▲" if v > o else "▼"]
		s += "[color=#8cf]%s[/color]\n" % line
	if not Gear.is_gear(item):
		var sock := Shards.weapon_socketed(item)
		var names := []
		for k in sock:
			names.append("[color=#%s]%s[/color]" % [Shards.tint(k).to_html(false), Shards.name_of(k)] if k != "" else "empty")
		s += "[color=#aaa]Shard sockets (%d): [/color]%s\n" % [sock.size(), ", ".join(names)]
	if cmp:
		var dp := Gear.power(item) - Gear.power(compare)
		if dp != 0:
			s += "[color=%s]Power %+d vs equipped[/color]\n" % ["#5f5" if dp > 0 else "#f55", dp]
	return s


static func _stat(label: String, v: float, other: float, fmt: String, lower_better := false) -> String:
	var line := "%s: %s" % [label, fmt % v]
	if other >= 0.0 and not is_equal_approx(v, other):
		var better := (v < other) if lower_better else (v > other)
		line += "  [color=%s]%s[/color]" % ["#5f5" if better else "#f55", "▲" if better else "▼"]
	return line + "\n"


func _refresh_inventory_bits() -> void:
	if player == null:
		return
	var inv := player.inventory
	var w := inv.active_weapon()
	if not w.is_empty():
		_weapon_label.text = w.name
		_weapon_label.add_theme_color_override("font_color", GameData.rarity_color(int(w.rarity)))
	var parts := []
	for i in 2:
		var sw: Dictionary = inv.slots[i]
		var n: String = "empty" if sw.is_empty() else GameData.WEAPON_TYPES[sw.type].name
		parts.append(("[%d] %s" if i == inv.active else " %d  %s") % [i + 1, n])
	_slots_label.text = "   ".join(parts)
	_cash_label.text = "$%d   %d heatcore" % [inv.cash, inv.heatcore] if inv.heatcore > 0 else "$%d" % inv.cash
	_level_label.text = "Level %d    Power %d" % [inv.level, inv.power()]
	var lines := []
	for c in inv.contracts:
		var done: bool = int(c.progress) >= int(c.goal)
		lines.append("%s  %d/%d%s" % [c.text, int(c.progress), int(c.goal), "  DONE - claim at outpost" if done else ""])
	_contracts_label.text = ("\nCONTRACTS\n" + "\n".join(lines)) if not lines.is_empty() else ""
	_xp_bar.max_value = inv.xp_to_next()
	_xp_bar.value = inv.xp
	if _inv_panel and _inv_panel.visible:
		_rebuild_inventory()


# ---------------------------------------------------------------- feedback
func hit_marker(crit: bool) -> void:
	_crosshair.flash_hit(crit)


func show_damage_direction(_from: Vector3) -> void:
	_damage_flash.color.a = 0.35


func flash_white(strength: float) -> void:
	_white_flash.color.a = maxf(_white_flash.color.a, strength)


# ---------------------------------------------------------------- rig picker
func toggle_rig_picker() -> void:
	if _rig_picker.visible:
		_close_rig_picker()
		return
	if _inv_panel.visible or _pause_panel.visible or player.dead:
		return
	if not world.can_change_rig(player):
		message("Change rig at Kettle Outpost, the spawn area or the campfire of a cleared camp.", Color(1, 0.7, 0.4))
		GameData.play_ui("empty")
		return
	if player.out_of_combat_for() < RIG_SWAP_CALM:
		message("Can't change rig in combat. Wait %d s after your last shot or hit." % int(ceil(RIG_SWAP_CALM - player.out_of_combat_for())), Color(1, 0.7, 0.4))
		GameData.play_ui("empty")
		return
	_rig_picker.open(player.rig.id, player.inventory)
	player.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameData.play_ui("ui_open", -10.0)


func toggle_perks() -> void:
	if _perks.visible:
		_perks.visible = false
		player.ui_open = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if _inv_panel.visible or _pause_panel.visible or _rig_picker.visible or _shards.visible or player.dead:
		return
	_perks.open(player)
	player.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameData.play_ui("ui_open", -10.0)


func toggle_shards() -> void:
	if _shards.visible:
		_shards.visible = false
		player.ui_open = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if _inv_panel.visible or _pause_panel.visible or _rig_picker.visible or _perks.visible or player.dead:
		return
	_shards.open(player)
	player.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameData.play_ui("ui_open", -10.0)


func _close_rig_picker() -> void:
	_rig_picker.visible = false
	player.ui_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_rig_picked(rig_id: String) -> void:
	player.set_rig(rig_id)
	_close_rig_picker()


## Big centred title that fades in and out (entering a zone or a settlement).
func banner(title: String, sub: String, color := Color.WHITE) -> void:
	_banner_title.text = title
	_banner_title.add_theme_color_override("font_color", color)
	_banner_sub.text = sub
	if _banner_tween:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.5)
	_banner_tween.tween_interval(3.0)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 1.2)
	GameData.play_ui("ui_notify", -14.0)


func message(text: String, color := Color.WHITE) -> void:
	var l := _label(_feed, text, 16)
	l.add_theme_color_override("font_color", color)
	while _feed.get_child_count() > 7:
		_feed.get_child(0).free()
	var t := l.create_tween()
	t.tween_interval(6.0)
	t.tween_property(l, "modulate:a", 0.0, 1.0)
	t.tween_callback(l.queue_free)


# ---------------------------------------------------------------- inventory screen
func _build_inventory(root: Control) -> void:
	_inv_panel = PanelContainer.new()
	_inv_panel.set_anchors_preset(Control.PRESET_CENTER)
	_inv_panel.custom_minimum_size = Vector2(980, 600)
	_inv_panel.position = Vector2(-490, -300)
	_inv_panel.visible = false
	root.add_child(_inv_panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	_inv_panel.add_child(margin)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	margin.add_child(h)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(left)
	var title := Label.new()
	title.text = "EQUIPPED   (click weapon: active · click gear: unequip · right-click: upgrade · ctrl+right-click: upgrade with catalyst)"
	title.add_theme_font_size_override("font_size", 13)
	left.add_child(title)
	_inv_slots = GridContainer.new()
	_inv_slots.columns = 3
	_inv_slots.add_theme_constant_override("h_separation", 8)
	_inv_slots.add_theme_constant_override("v_separation", 8)
	left.add_child(_inv_slots)
	var bp := Label.new()
	bp.text = "BACKPACK   (click: equip · right-click: drop · shift-click: salvage)"
	bp.add_theme_font_size_override("font_size", 13)
	left.add_child(bp)
	_inv_grid = GridContainer.new()
	_inv_grid.columns = 5
	left.add_child(_inv_grid)
	_inv_detail = RichTextLabel.new()
	_inv_detail.bbcode_enabled = true
	_inv_detail.custom_minimum_size = Vector2(300, 0)
	_inv_detail.fit_content = true
	h.add_child(_inv_detail)


func toggle_inventory() -> void:
	_inv_panel.visible = not _inv_panel.visible
	player.ui_open = _inv_panel.visible or _pause_panel.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if player.ui_open else Input.MOUSE_MODE_CAPTURED
	GameData.play_ui("ui_open", -10.0)
	if _inv_panel.visible:
		_rebuild_inventory()


func _rebuild_inventory() -> void:
	for c in _inv_slots.get_children():
		c.queue_free()
	for c in _inv_grid.get_children():
		c.queue_free()
	var inv := player.inventory
	for i in 2:
		var w: Dictionary = inv.slots[i]
		var b := _item_button(w, "Weapon %d%s" % [i + 1, " (active)" if i == inv.active else ""], Vector2(196, 60))
		b.gui_input.connect(_on_equipped_input.bind(w, func(): _select_slot(i)))
		_inv_slots.add_child(b)
	for s in Gear.SLOTS:
		var g: Dictionary = inv.gear.get(s, {})
		var b := _item_button(g, Gear.SLOT_NAMES[s], Vector2(196, 60))
		b.gui_input.connect(_on_equipped_input.bind(g, func(): _unequip(s)))
		_inv_slots.add_child(b)
	for i in inv.backpack.size():
		var w: Dictionary = inv.backpack[i]
		var b := _item_button(w, "", Vector2(118, 54))
		b.gui_input.connect(_on_backpack_input.bind(i))
		_inv_grid.add_child(b)
	_inv_detail.text = _summary_text()


## Right-hand panel when nothing is hovered: Power, parts, gear totals, ammo.
func _summary_text() -> String:
	var inv := player.inventory
	var s := "[b]Power %d[/b]    Level %d\n$%d    [color=#8cf]%d parts[/color]    [color=#fa5]%d heatcore[/color]\n" % [inv.power(), inv.level, inv.cash, inv.parts, inv.heatcore]
	s += "[color=#aaa]Ilse at Kettle Outpost infuses heatcore to raise an item's rarity.[/color]\n"
	s += "[color=#aaa]Upgrade (to +%d) at a bench: the outpost, spawn area or a cleared camp. Each upgrade has a %d%% frostmark chance of a free extra step; a catalyst (%d held) makes it %d%%.[/color]\n" % [
		Gear.MAX_UPGRADES, int(Gear.FROSTMARK_CHANCE * 100), inv.catalysts, int(Gear.CATALYST_CHANCE * 100)]
	s += "[color=#fb6]Drill rig kits: %d small, %d large[/color] [color=#aaa](J / Shift+J on hot ground near a heat vent)[/color]\n" % [int(inv.drills.small), int(inv.drills.large)]
	s += "[color=#aaa]K: shards (%d loose).  H: medkit.[/color]\n\n[b]Resists[/b]\n" % inv.shards.values().reduce(func(a, b): return a + int(b), 0)
	var res := []
	for t in DamageType.TYPES:
		res.append("%s %d%%" % [DamageType.NAMES[t], roundi(player.resist_vs(t) * 100.0)])
	s += "  ".join(res) + "\n\n[b]Gear bonuses[/b]\n"
	if player.stats.is_empty():
		s += "none\n"
	for st in player.stats:
		if Gear.STATS.has(st) and not is_zero_approx(float(player.stats[st])):
			s += "[color=#8cf]%s[/color]\n" % Gear.fmt_stat(st, player.stats[st])
	for st in Gear.TRIGGERS:
		if player.perk(st) > 0.0:
			s += "[color=#fc8]%s[/color]\n" % Gear.fmt_stat(st, player.perk(st))
	s += "\n[b]Ammo[/b]\n"
	for t in inv.ammo:
		s += "%s: %d\n" % [GameData.WEAPON_TYPES[t].name, inv.ammo[t]]
	return s


func _select_slot(i: int) -> void:
	player.inventory.active = i
	player.inventory.changed.emit()


func _unequip(slot: String) -> void:
	if player.inventory.unequip_gear(slot):
		GameData.play_ui("UI & Menus/Equip.wav", -6.0)
		player.inventory.save()
	else:
		message("Backpack full.", Color(1, 0.6, 0.3))


func _on_equipped_input(event: InputEvent, item: Dictionary, on_click: Callable) -> void:
	if not (event is InputEventMouseButton and event.pressed) or item.is_empty():
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		on_click.call()
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		try_upgrade(item, event.ctrl_pressed)


## Upgrade an equipped item at a bench (Kettle Outpost, the spawn area or a cleared camp).
## Each upgrade can hit a frostmark and take a second step; a catalyst raises that chance.
func try_upgrade(item: Dictionary, use_catalyst := false) -> bool:
	if not world.can_change_rig(player):
		message("Upgrade at a bench: Kettle Outpost, the spawn area or the campfire of a cleared camp.", Color(1, 0.7, 0.4))
		GameData.play_ui("empty")
		return false
	var err := player.inventory.upgrade(item, use_catalyst)
	if err != "":
		message(err, Color(1, 0.6, 0.3))
		GameData.play_ui("empty")
		return false
	if player.inventory.last_frostmark:
		message("FROSTMARK! %s jumps to +%d." % [item.name, Gear.upgrades(item)], Color(0.6, 0.95, 1.0))
		GameData.play_ui("legendary", -6.0)
	else:
		message("Upgraded %s to +%d." % [item.name, Gear.upgrades(item)], GameData.rarity_color(int(item.rarity)))
		GameData.play_ui("level_up", -8.0)
	player.inventory.save()
	return true


func _item_button(w: Dictionary, prefix: String, size: Vector2) -> Button:
	var b := Button.new()
	b.custom_minimum_size = size
	b.clip_text = true
	if w.is_empty():
		b.text = prefix + "\n(empty)"
		b.disabled = true
		return b
	var up := Gear.upgrades(w)
	b.text = (prefix + "\n" if prefix != "" else "") + w.name + (" +%d" % up if up > 0 else "")
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", GameData.rarity_color(int(w.rarity)))
	b.add_theme_color_override("font_hover_color", GameData.rarity_color(int(w.rarity)).lightened(0.3))
	b.mouse_entered.connect(func(): _inv_detail.text = _hover_text(w))
	b.mouse_exited.connect(func(): _inv_detail.text = _summary_text())
	return b


func _hover_text(item: Dictionary) -> String:
	var other := _equipped_counterpart(item)
	var s := item_card(item, other if other != item else {})
	var cost := Gear.upgrade_cost(item)
	s += "\n[color=#aaa]Salvage: %d parts[/color]\n" % Gear.salvage_value(item)
	if cost.is_empty():
		s += "[color=#aaa]Fully upgraded[/color]\n"
	else:
		s += "[color=#aaa]Next upgrade: %d parts, $%d[/color]\n" % [cost[0], cost[1]]
	return s


func _on_backpack_input(event: InputEvent, index: int) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return
	var inv := player.inventory
	if event.button_index == MOUSE_BUTTON_LEFT and event.shift_pressed:
		var item: Dictionary = inv.backpack[index]
		var got := inv.salvage(index)
		if got > 0:
			message("Salvaged %s for %d parts." % [item.name, got], Color(0.55, 0.8, 1.0))
			GameData.play_ui("Medieval/Loot Gold.wav", -8.0)
	elif event.button_index == MOUSE_BUTTON_LEFT:
		inv.equip_from_backpack(index)
		GameData.play_ui("UI & Menus/Equip.wav", -6.0)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		var w := inv.remove_backpack(index)
		if not w.is_empty():
			world.drop_weapon(w)
	inv.save()


# ---------------------------------------------------------------- pause
func _build_pause(root: Control) -> void:
	# Full-screen dim layer; the card (or the settings panel) sits centred on it.
	_pause_panel = PanelContainer.new()
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.add_theme_stylebox_override("panel", UITheme.box(Color(0.01, 0.02, 0.04, 0.6), Color(0, 0, 0, 0), 0, 0, 0.0))
	_pause_panel.visible = false
	root.add_child(_pause_panel)
	_pause_center = CenterContainer.new()
	_pause_panel.add_child(_pause_center)
	_pause_card = PanelContainer.new()
	_pause_card.custom_minimum_size = Vector2(340, 0)
	_pause_center.add_child(_pause_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_pause_card.add_child(v)
	var t := Label.new()
	t.text = "Paused"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 30)
	v.add_child(t)
	_pause_info = UITheme.dim("", 14)
	_pause_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_pause_info)
	v.add_child(HSeparator.new())
	for spec in [["Resume", toggle_pause], ["Settings", _pause_settings], ["World map", func():
			toggle_pause()
			_map.toggle()], ["Quit to menu", func(): world.quit_to_menu()]]:
		var b := Button.new()
		b.text = spec[0]
		b.custom_minimum_size = Vector2(0, 42)
		b.pressed.connect(spec[1])
		v.add_child(b)
	UITheme.wire_sounds(_pause_panel)


func _pause_settings() -> void:
	GameData.play_ui("ui_click")
	_pause_card.visible = false
	var holder := [null]
	holder[0] = Settings.make_panel(func():
		holder[0].queue_free()
		_pause_card.visible = true)
	_pause_center.add_child(holder[0])


func toggle_pause() -> void:
	if _inv_panel.visible:
		toggle_inventory()
		return
	_pause_panel.visible = not _pause_panel.visible
	if _pause_panel.visible:
		for c in _pause_center.get_children():
			if c != _pause_card:
				c.queue_free()
		_pause_card.visible = true
		var p := player.global_position
		_pause_info.text = "%s\n%s" % [Net.world_name() if Net.is_online() else "Solo world",
			Zones.label(Zones.at(p.x, p.z)) if Net.instance == "" else "Instance"]
		GameData.play_ui("ui_open", -12.0)
	player.ui_open = _pause_panel.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if player.ui_open else Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if player == null:
		return
	# The Quartermaster's dialogue box owns Esc/Tab while it is open.
	for n in get_tree().get_nodes_in_group("npcs"):
		if n._talking:
			return
	if event.is_action_pressed("map") and not _pause_panel.visible and not _inv_panel.visible:
		_map.toggle()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		if _map.visible:
			_map.toggle()
		elif _rig_picker.visible:
			_close_rig_picker()
		elif _perks.visible:
			toggle_perks()
		elif _shards.visible:
			toggle_shards()
		elif _bounties.visible:
			toggle_bounties()
		else:
			toggle_pause()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory") and not _pause_panel.visible:
		toggle_inventory()
		get_viewport().set_input_as_handled()
