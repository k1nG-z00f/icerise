class_name BountyPanel
extends PanelContainer
## The Kettle bounty board (E at the board): today's 5 daily and this week's 3 weekly
## bounties with progress, reset timers and Claim buttons. Quick contracts stay with Ilse.

var player: Player
var _body: VBoxContainer
var _tick := 0.0


func _ready() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -400
	offset_right = 400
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
	_body.add_theme_constant_override("separation", 6)
	scroll.add_child(_body)


func open(p: Player) -> void:
	player = p
	player.inventory.refresh_bounties()
	_rebuild()
	visible = true


func _process(delta: float) -> void:
	if not visible:
		return
	_tick -= delta
	if _tick <= 0.0:
		_tick = 1.0
		_rebuild()


func _label(parent: Control, text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


static func _time(s: float) -> String:
	var h := int(s) / 3600
	if h >= 24:
		return "%dd %dh" % [h / 24, h % 24]
	return "%dh %02dm" % [h, (int(s) % 3600) / 60]


func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	var inv := player.inventory
	inv.refresh_bounties()
	var t := Net.server_time()
	_label(_body, "KETTLE BOUNTY BOARD   (E / Esc to close)", 22)
	_label(_body, "Everyone at Kettle works the same board. Progress counts on its own; claim here when it's done. Quick contracts: talk to Ilse.", 13, Color(0.75, 0.8, 0.85))
	_section("DAILY", inv.bounties.get("daily", []), "resets in %s" % _time(Bounties.daily_left(t)))
	_section("WEEKLY", inv.bounties.get("weekly", []), "resets in %s" % _time(Bounties.weekly_left(t)))


func _section(title: String, list: Array, reset: String) -> void:
	_body.add_child(HSeparator.new())
	_label(_body, "%s   (%s)" % [title, reset], 17, Color(0.95, 0.85, 0.5))
	for b in list:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_body.add_child(row)
		var done := int(b.progress) >= int(b.goal)
		var col := Color(0.55, 0.6, 0.6) if b.claimed else (Color(0.6, 1.0, 0.6) if done else Color.WHITE)
		var l := _label(row, "%s: %s   %d/%d" % [b.title, b.text, int(b.progress), int(b.goal)], 14, col)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var r := Bounties.reward(b, player.inventory.level)
		var extra := ""
		if int(r.heatcore) > 0:
			extra += ", %d heatcore" % int(r.heatcore)
		if int(r.catalysts) > 0:
			extra += ", %d catalyst" % int(r.catalysts)
		_label(row, "$%d, %d parts, %d XP%s" % [int(r.cash), int(r.parts), int(r.xp), extra], 12, Color(0.75, 0.8, 0.85)).custom_minimum_size = Vector2(230, 0)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(90, 0)
		btn.text = "Claimed" if b.claimed else "Claim"
		btn.disabled = b.claimed or not done
		btn.pressed.connect(_claim.bind(b))
		row.add_child(btn)


func _claim(b: Dictionary) -> void:
	var r := player.inventory.claim_bounty(b)
	if r.is_empty():
		return
	player.inventory.save()
	GameData.play_ui("Jingles & Stingers/Level Up.wav", -4.0)
	if player.world.hud:
		player.world.hud.message("Bounty paid: $%d, %d parts, %d XP%s." % [int(r.cash), int(r.parts), int(r.xp),
			(", %d heatcore" % int(r.heatcore)) if int(r.heatcore) > 0 else ""], Color(0.95, 0.85, 0.4))
		if r.leveled:
			player.world.hud.message("LEVEL UP! You are now level %d" % player.inventory.level, Color(1, 0.85, 0.2))
			SteamService.on_level(player.inventory.level)
	print("[BOUNTY] claimed %s %s" % [b.tier, b.kind])
	_rebuild()
