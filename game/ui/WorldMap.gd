class_name WorldMap
extends Control
## Full-screen map (M): shaded terrain of the Greenmelt with Kettle Outpost, raider
## camps, heat vents, world events and players. North (-Z) is up. The terrain image
## is drawn once from the world's height function the first time the map opens.

const RES := 256
const HALF := TerrainBuilder.WORLD_SIZE * 0.5
const C_DEN := Color(0.7, 0.85, 1.0)

var player: Player
var world: Node
var _tex: ImageTexture


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func toggle() -> void:
	visible = not visible
	if visible and _tex == null:
		_tex = ImageTexture.create_from_image(_render_terrain())
	GameData.play_ui("ui_map", -10.0)


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _render_terrain() -> Image:
	var img := Image.create(RES, RES, false, Image.FORMAT_RGBA8)
	var b: TerrainBuilder = world.builder
	var step := TerrainBuilder.WORLD_SIZE / RES
	var water := Color(0.16, 0.3, 0.45)
	var low := Color(0.27, 0.42, 0.22)
	var mid := Color(0.45, 0.42, 0.3)
	var high := Color(0.86, 0.88, 0.9)
	for py in RES:
		var z := -HALF + (py + 0.5) * step
		for px in RES:
			var x := -HALF + (px + 0.5) * step
			var h := b.ground(x, z)
			var c: Color
			if h < TerrainBuilder.WATER_LEVEL:
				c = water
			elif h < 45.0:
				c = low.lerp(mid, clampf((h - TerrainBuilder.WATER_LEVEL) / 40.0, 0.0, 1.0))
			else:
				c = mid.lerp(high, clampf((h - 45.0) / 60.0, 0.0, 1.0))
			# Cheap hillshade from the north-west.
			var shade := clampf(1.0 + (h - b.ground(x - step, z - step)) * 0.04, 0.7, 1.25)
			# Tint by zone, with a dark line where the zone changes.
			var zi := Zones.index_at(x, z)
			c = c.lerp(Zones.LIST[zi].color, 0.14)
			if zi != Zones.index_at(x + step, z) or zi != Zones.index_at(x, z + step):
				c = c.darkened(0.45)
			var sc := c * shade
			sc.a = 1.0
			img.set_pixel(px, py, sc)
	return img


func _map_rect() -> Rect2:
	# Map square plus a 230 px legend column to its right, centred together.
	var vp := get_viewport_rect().size
	var s := minf(vp.y * 0.86, vp.x - 300.0)
	var left := (vp.x - (s + 230.0)) * 0.5
	return Rect2(Vector2(left, (vp.y - s) * 0.5 + 8.0), Vector2(s, s))


func _to_map(r: Rect2, p: Vector3) -> Vector2:
	return r.position + Vector2((p.x + HALF) / TerrainBuilder.WORLD_SIZE, (p.z + HALF) / TerrainBuilder.WORLD_SIZE) * r.size


func _draw() -> void:
	if player == null or world == null or _tex == null:
		return
	var font := get_theme_default_font()
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0, 0, 0, 0.55))
	var r := _map_rect()
	draw_texture_rect(_tex, r, false)
	draw_rect(r, Color(0.8, 0.9, 1.0, 0.6), false, 2.0)
	_text(font, r.position + Vector2(0, -10), "THE GREENMELT   (M to close)", 18, Color(0.75, 0.9, 1.0))
	# Zone names with their level ranges.
	var centres := [Vector3(-40, 0, 250), Vector3(700, 0, -130), Vector3(120, 0, 700), Vector3(-700, 0, -130), Vector3(-120, 0, -700),
		Vector3(780, 0, 780), Vector3(-780, 0, -780)]
	for zi in Zones.LIST.size():
		var zd: Dictionary = Zones.LIST[zi]
		var at := _to_map(r, centres[zi])
		_text_c(font, at + Vector2(0, -16), zd.name.to_upper(), 14, Color(zd.color.lightened(0.2), 0.75))
		_text_c(font, at + Vector2(0, 0), "Lv %d-%d" % [int(zd.min), int(zd.max)], 12, Color(1, 1, 1, 0.65))
	if world.settlements:
		for st in world.builder.sites:
			var at := _to_map(r, st.pos)
			var big: bool = st.kind in ["city", "capital"]
			Compass.draw_shape(self, at, "house", Color(1.0, 0.85, 0.55) if big else Color(0.95, 0.9, 0.75), 11.0 if st.kind == "capital" else (9.0 if big else 6.0))
			if st.kind != "village":
				_text(font, at + Vector2(11, 4), st.name + (" *" if st.kind == "capital" else ""), 13 if big else 11, Color(1.0, 0.9, 0.65))
	for v in world.vents:
		var tappable: bool = v.is_ready()
		Compass.draw_shape(self, _to_map(r, v.global_position), "diamond", Compass.C_VENT if tappable else Color(0.45, 0.4, 0.35), 5.0)
	for d in world.dens:
		var at := _to_map(r, d.pos)
		Compass.draw_shape(self, at, "dot", C_DEN if not d.alive.is_empty() else Compass.C_CLEARED, 7.0)
		_text(font, at + Vector2(7, 4), str(int(d.level)), 10, Color(0.8, 0.9, 1.0))
	for c in world.camps:
		var at := _to_map(r, c.pos)
		Compass.draw_shape(self, at, "tri", Compass.C_CLEARED if c.alive.is_empty() else Compass.C_CAMP, 7.0)
		_text(font, at + Vector2(7, 4), str(int(c.level)), 10, Color(1, 0.85, 0.8))
	var kettle := _to_map(r, Compass.OUTPOST)
	Compass.draw_shape(self, kettle, "house", Compass.C_OUTPOST, 9.0)
	_text(font, kettle + Vector2(11, 4), "Kettle Outpost", 13, Compass.C_OUTPOST)
	if world.events:
		for ev in world.events.events.values():
			var k: Dictionary = world.events.info(ev)
			var at := _to_map(r, ev.pos)
			Compass.draw_shape(self, at, "star", k.color, 10.0)
			_text(font, at + Vector2(12, 4), k.title, 13, k.color)
	for p in get_tree().get_nodes_in_group("players"):
		if p == player:
			continue
		var at := _to_map(r, p.global_position)
		Compass.draw_shape(self, at, "dot", Compass.C_PLAYER, 7.0)
		_text(font, at + Vector2(8, 4), p.display_name, 12, Compass.C_PLAYER)
	# Local player: an arrow along the camera heading.
	var me := _to_map(r, player.global_position)
	var yaw: float = player.cam_yaw.global_rotation.y
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var side := Vector2(-fwd.y, fwd.x)
	var arrow := PackedVector2Array([me + fwd * 11.0, me - fwd * 7.0 + side * 7.0, me - fwd * 3.0, me - fwd * 7.0 - side * 7.0])
	draw_colored_polygon(arrow, Color(1, 0.95, 0.4))
	var outline := arrow.duplicate()
	outline.append(arrow[0])
	draw_polyline(outline, Color(0, 0, 0, 0.9), 1.5, true)
	# Legend: a column right of the map.
	var lx := r.end.x + 22.0
	var ly := r.position.y + 14.0
	_text(font, Vector2(lx, ly), "LEGEND", 14, Color(0.55, 0.85, 1.0))
	ly += 26.0
	for item in [["house", Compass.C_OUTPOST, "Kettle Outpost"], ["house", Color(1.0, 0.85, 0.55), "Settlement (* capital)"],
			["tri", Compass.C_CAMP, "Raider camp (level)"], ["tri", Compass.C_CLEARED, "Cleared camp"],
			["dot", C_DEN, "Wolf den (level)"], ["diamond", Compass.C_VENT, "Heat vent"], ["star", Color(1, 0.85, 0.3), "World event"],
			["dot", Compass.C_PLAYER, "Rimrunner"]]:
		Compass.draw_shape(self, Vector2(lx + 7, ly - 5), item[0], item[1], 6.0)
		_text(font, Vector2(lx + 20, ly), item[2], 13, Color.WHITE)
		ly += 22.0
	ly += 14.0
	_text(font, Vector2(lx, ly), "REGIONS", 14, Color(0.55, 0.85, 1.0))
	ly += 24.0
	for zd in Zones.LIST:
		draw_rect(Rect2(lx + 2, ly - 10, 10, 10), zd.color)
		_text(font, Vector2(lx + 20, ly), "%s  %d-%d" % [zd.name, int(zd.min), int(zd.max)], 12, Color(1, 1, 1, 0.85))
		ly += 20.0
	if player:
		var here := Zones.at(player.global_position.x, player.global_position.z)
		ly += 12.0
		_text(font, Vector2(lx, ly), "You are in", 12, Color(1, 1, 1, 0.6))
		_text(font, Vector2(lx, ly + 18), here.name, 15, here.color)


func _text(font: Font, at: Vector2, s: String, fs: int, c: Color) -> void:
	draw_string_outline(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85))
	draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func _text_c(font: Font, at: Vector2, s: String, fs: int, c: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_text(font, at - Vector2(w * 0.5, 0), s, fs, c)
