class_name PerkPanel
extends PanelContainer
## Perks and Rime Ranks (P). Top: a waiting Rime Rank hand (pick 1 of 4 cards).
## Below: the active specialization's 9 perks in 3 tiers; click to buy or refund.
## Perks can be changed anywhere, but not mid-fight.

const CALM := 6.0

var player: Player
var _body: VBoxContainer


func _ready() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -430
	offset_right = 430
	offset_top = -280
	offset_bottom = 280
	visible = false
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 14)
	add_child(m)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_body)


func open(p: Player) -> void:
	player = p
	_rebuild()
	visible = true


func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(l)
	return l


func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	var inv := player.inventory
	var rig := player.rig
	_label("PERKS & RIME RANKS   (P / Esc to close)", 22)
	# --- Rime Ranks
	var rime := inv.rime
	var next := Perks.rank_xp(int(rime.rank))
	_label("Rime Rank %d   (%d / %d xp)   Power +%.1f%% weapon damage   Bonus perk points %d" % [
		int(rime.rank), int(rime.xp), next, float(rime.power) * 100.0, int(rime.points)], 14, Color(0.7, 0.9, 1.0))
	if inv.rime_pending() > 0:
		var hand: Array = rime.hands[0]
		_label("Rank-up waiting (%d). Pick one card:" % inv.rime_pending(), 16, Color(1, 0.9, 0.5))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_body.add_child(row)
		for i in hand.size():
			var c := Perks.card(str(hand[i]))
			var b := Button.new()
			b.custom_minimum_size = Vector2(196, 74)
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.text = "%s%s\n%s" % [c.name, "  (rare)" if c.rare else "", c.desc]
			b.add_theme_color_override("font_color", Color(1, 0.8, 0.3) if c.rare else Color(0.8, 0.92, 1.0))
			b.pressed.connect(_pick_card.bind(i))
			row.add_child(b)
	elif not Rig.is_spec_id(rig.id) or inv.rig_level(rig.id) < Rig.SPEC_CAP:
		_label("Rime Ranks start once a specialization reaches level %d; its XP then earns a rank-up card each rank." % Rig.SPEC_CAP, 13, Color(0.65, 0.7, 0.75))
	_body.add_child(HSeparator.new())
	# --- Perks
	if not Rig.is_spec_id(rig.id):
		_label("Perks belong to specializations. Level %s to %d, then pick one of its specializations with B at the outpost." % [rig.title, Rig.BASE_CAP], 15, Color(1, 0.75, 0.45))
		return
	var used := inv.perk_points_used(rig.id)
	var total := inv.perk_points(rig.id)
	_label("%s perks   -   %d / %d points used   (1 point at level 15, +1 every 2 levels; tiers cost 1 / 3 / 6)" % [rig.title, used, total], 15, rig.color)
	var chosen := inv.chosen_perks(rig.id)
	for tier in [1, 2, 3]:
		_label("Tier %d  (%d point%s each)" % [tier, Perks.TIER_COST[tier], "" if tier == 1 else "s"], 13, Color(0.8, 0.8, 0.85))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_body.add_child(row)
		for pk in Perks.list(rig.id):
			if int(pk[2]) != tier:
				continue
			var owned: bool = pk[0] in chosen
			var b := Button.new()
			b.custom_minimum_size = Vector2(262, 64)
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.text = "%s %s\n%s" % ["[x]" if owned else "[  ]", pk[1], pk[5]]
			b.add_theme_color_override("font_color", rig.color if owned else Color(0.85, 0.85, 0.85))
			if not owned and used + Perks.cost(pk) > total:
				b.add_theme_color_override("font_color", Color(0.5, 0.5, 0.55))
			b.pressed.connect(_toggle.bind(str(pk[0])))
			row.add_child(b)


func _pick_card(i: int) -> void:
	var c := player.inventory.pick_rime_card(i)
	player.inventory.save()
	if player.world.hud and not c.is_empty():
		player.world.hud.message("Rime Rank card: %s (%s)" % [c.name, c.desc], Color(0.7, 0.9, 1.0))
	GameData.play_ui("pickup_weapon", -4.0)
	_rebuild()


func _toggle(perk_id: String) -> void:
	var hud = player.world.hud
	if player.out_of_combat_for() < CALM:
		hud.message("Can't change perks in combat.", Color(1, 0.7, 0.4))
		GameData.play_ui("empty")
		return
	var err := player.inventory.toggle_perk(player.rig.id, perk_id)
	if err != "":
		hud.message(err, Color(1, 0.6, 0.3))
		GameData.play_ui("empty")
		return
	player.inventory.save()
	GameData.play_ui("pickup_ammo", -6.0)
	_rebuild()
