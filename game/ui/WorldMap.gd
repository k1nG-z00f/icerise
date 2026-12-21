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
	GameData.play_ui("ui_open", -10.0)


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
			var sc := c * shade
			sc.a = 1.0
			img.set_pixel(px, py, sc)
	return img


func _map_rect() -> Rect2:
	var vp := get_viewport_rect().size
	var s := minf(vp.x, vp.y) * 0.8
	return Rect2((vp - Vector2(s, s)) * 0.5, Vector2(s, s))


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
	for v in world.vents:
		var tappable: bool = v.is_ready()
		Compass.draw_shape(self, _to_map(r, v.global_position), "diamond", Compass.C_VENT if tappable else Color(0.45, 0.4, 0.35), 5.0)
	for d in world.dens:
		var at := _to_map(r, d.pos)
		Compass.draw_shape(self, at, "dot", C_DEN if not d.alive.is_empty() else Compass.C_CLEARED, 7.0)
		_text(font, at + Vector2(9, 4), "Den Lv %d" % int(d.level), 11, Color(0.8, 0.9, 1.0))
	for c in world.camps:
		var at := _to_map(r, c.pos)
		Compass.draw_shape(self, at, "tri", Compass.C_CLEARED if c.alive.is_empty() else Compass.C_CAMP, 7.0)
		_text(font, at + Vector2(9, 4), "Lv %d" % int(c.level), 11, Color(1, 0.85, 0.8))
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
	# Legend
	var y := r.end.y + 22.0
	var x := r.position.x
	for item in [["house", Compass.C_OUTPOST, "Outpost"], ["tri", Compass.C_CAMP, "Raider camp"], ["tri", Compass.C_CLEARED, "Cleared camp"],
			["dot", C_DEN, "Wolf den"], ["diamond", Compass.C_VENT, "Heat vent"], ["star", Color(1, 0.85, 0.3), "Event"], ["dot", Compass.C_PLAYER, "Rimrunner"]]:
		Compass.draw_shape(self, Vector2(x + 7, y - 5), item[0], item[1], 6.0)
		_text(font, Vector2(x + 18, y), item[2], 13, Color.WHITE)
		x += 20.0 + font.get_string_size(item[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 18.0


func _text(font: Font, at: Vector2, s: String, fs: int, c: Color) -> void:
	draw_string_outline(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85))
	draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
