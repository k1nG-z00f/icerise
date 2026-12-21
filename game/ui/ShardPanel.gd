class_name ShardPanel
extends PanelContainer
## Shards (K). Pick a loose shard, then click a socket on a weapon or on the active rig's
## ability harness to set it; click a filled socket to take its shard back out.
## Three of the same shard merge into the next rank; two colours of one rank fuse into a
## hybrid. Like perks, sockets can't be changed mid-fight.

const CALM := 6.0

var player: Player
var _body: VBoxContainer
var _selected := ""


func _ready() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -440
	offset_right = 440
	offset_top = -290
	offset_bottom = 290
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
	_body.add_theme_constant_override("separation", 7)
	scroll.add_child(_body)


func open(p: Player) -> void:
	player = p
	if player.inventory.shard_count(_selected) <= 0:
		_selected = ""
	_rebuild()
	visible = true


func _label(parent: Control, text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_body.add_child(row)
	return row


func _button(parent: Control, text: String, size: Vector2, color: Color, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = size
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", color)
	b.tooltip_text = tip
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	var inv := player.inventory
	_label(_body, "SHARDS   (K / Esc to close)", 22)
	_label(_body, "Pick a shard below, then click an empty socket to set it. Click a filled socket to take it out. %d parts." % inv.parts, 13, Color(0.75, 0.8, 0.85))
	_label(_body, "In a weapon: Frost = damage, Ember = magazine, Gale = range & accuracy.   In the ability harness: Frost = cooldowns, Ember = ability damage, Gale = ability area.", 12, Color(0.65, 0.72, 0.8))
	_body.add_child(HSeparator.new())
	# --- sockets
	for wi in 2:
		var w: Dictionary = inv.slots[wi]
		if w.is_empty():
			continue
		var sockets := Shards.weapon_socketed(w)
		var row := _row()
		var l := _label(row, "Weapon %d: %s (%s)" % [wi + 1, w.name, DamageType.NAMES[DamageType.of_weapon(w)]], 14, GameData.rarity_color(int(w.rarity)))
		l.custom_minimum_size = Vector2(280, 0)
		for si in sockets.size():
			_socket_button(row, sockets[si], true, _on_weapon_socket.bind(wi, si))
	var rig := player.rig
	var row2 := _row()
	var l2 := _label(row2, "%s ability harness (%s abilities)" % [rig.title, DamageType.NAMES[DamageType.valid(rig.dtype)]], 14, rig.color)
	l2.custom_minimum_size = Vector2(280, 0)
	var rs := inv.rig_socketed(rig.id)
	for si in rs.size():
		_socket_button(row2, rs[si], false, _on_rig_socket.bind(si))
	_body.add_child(HSeparator.new())
	# --- stash
	var keys := inv.shard_keys()
	_label(_body, "Your shards (%d kinds)%s" % [keys.size(), "" if not keys.is_empty() else ": none yet. Raiders, captains and wolves drop them; Ilse sells caches."], 15)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	for k in keys:
		var sel: bool = k == _selected
		var b := _button(grid, "%s%s  x%d" % ["> " if sel else "", Shards.name_of(k), inv.shard_count(k)], Vector2(200, 44),
			Shards.tint(k) if not sel else Color(1, 1, 0.6), _select.bind(k),
			"Weapon: %s\nAbilities: %s" % [Shards.describe(k, true), Shards.describe(k, false)])
		if sel:
			b.add_theme_color_override("font_hover_color", Color(1, 1, 0.6))
	if _selected == "":
		return
	# --- selected shard actions
	_body.add_child(HSeparator.new())
	_label(_body, "%s  -  weapon: %s;  abilities: %s" % [Shards.name_of(_selected), Shards.describe(_selected, true), Shards.describe(_selected, false)], 14, Shards.tint(_selected))
	var act := _row()
	var r := Shards.rank_of(_selected)
	if r < Shards.MAX_RANK:
		_button(act, "Merge 3 -> %s (%d parts)" % [Shards.name_of(Shards.make(Shards.colors_of(_selected), r + 1)), Shards.merge_cost(r)],
			Vector2(300, 36), Color(0.85, 0.92, 1.0), _merge)
	if not Shards.is_hybrid(_selected):
		for k in keys:
			if k != _selected and not Shards.is_hybrid(k) and Shards.rank_of(k) == r:
				var hybrid := Shards.make(Shards.colors_of(_selected) + Shards.colors_of(k), r)
				_button(act, "Fuse with %s -> %s (%d parts)" % [Shards.name_of(k), Shards.name_of(hybrid), Shards.fuse_cost(r)],
					Vector2(300, 36), Shards.tint(hybrid), _fuse.bind(k))


func _socket_button(parent: Control, key: String, for_weapon: bool, cb: Callable) -> void:
	if key == "":
		_button(parent, "(empty socket)", Vector2(170, 40), Color(0.55, 0.55, 0.6), cb, "Select a shard, then click here.")
	else:
		_button(parent, Shards.name_of(key), Vector2(170, 40), Shards.tint(key), cb, Shards.describe(key, for_weapon) + "\nClick to take it out.")


func _hud():
	return player.world.hud


func _calm() -> bool:
	if player.out_of_combat_for() >= CALM:
		return true
	_hud().message("Can't change shards in combat.", Color(1, 0.7, 0.4))
	GameData.play_ui("empty")
	return false


func _done(err: String, ok_msg := "") -> void:
	if err != "":
		_hud().message(err, Color(1, 0.6, 0.3))
		GameData.play_ui("empty")
	else:
		if ok_msg != "":
			_hud().message(ok_msg, Color(0.7, 0.9, 1.0))
		GameData.play_ui("pickup_ammo", -6.0)
		player.inventory.save()
	if player.inventory.shard_count(_selected) <= 0:
		_selected = ""
	_rebuild()


func _select(key: String) -> void:
	_selected = "" if _selected == key else key
	GameData.play_ui("ui_click", -8.0)
	_rebuild()


func _on_weapon_socket(wi: int, si: int) -> void:
	if not _calm():
		return
	var inv := player.inventory
	var cur: String = Shards.weapon_socketed(inv.slots[wi])[si]
	if _selected != "":
		_done(inv.socket_weapon(wi, si, _selected))
	elif cur != "":
		inv.unsocket_weapon(wi, si)
		_done("")
	else:
		_done("Pick a shard first.")


func _on_rig_socket(si: int) -> void:
	if not _calm():
		return
	var inv := player.inventory
	var cur: String = inv.rig_socketed(player.rig.id)[si]
	if _selected != "":
		_done(inv.socket_rig(player.rig.id, si, _selected))
	elif cur != "":
		inv.unsocket_rig(player.rig.id, si)
		_done("")
	else:
		_done("Pick a shard first.")


func _merge() -> void:
	var next := Shards.make(Shards.colors_of(_selected), Shards.rank_of(_selected) + 1)
	var err := player.inventory.merge_shards(_selected)
	if err == "":
		_selected = next
	_done(err, "Merged into a %s." % Shards.name_of(next))


func _fuse(other: String) -> void:
	var hybrid := Shards.make(Shards.colors_of(_selected) + Shards.colors_of(other), Shards.rank_of(_selected))
	var err := player.inventory.fuse_shards(_selected, other)
	if err == "":
		_selected = hybrid
	_done(err, "Fused a %s." % Shards.name_of(hybrid))
