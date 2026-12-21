class_name TerrainBuilder
extends RefCounted
## Builds the open world deterministically from a seed, so every client generates
## the same terrain, trees, rocks and camp sites without sending any of it over the network.

const WORLD_SIZE := 3072.0          # metres, centred on the origin
const HEIGHT_RES := 1536            # noise samples per side (upscaled to 1 m for Terrain3D)
## Terrain3D regions are 1024 m and grid-aligned, so the heightmap is padded out to this
## with border mountains (and snow) around the 3072 m world.
const TERRAIN_SIZE := 4096
const BORDER_HEIGHT := 190.0
const WATER_LEVEL := 6.0
const SPAWN_FLAT_RADIUS := 60.0
const SPAWN_HEIGHT := 22.0

var seed_value: int
var _base := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _forest := FastNoiseLite.new()
var terrain: Terrain3D
## Planned settlements (Settlements.plan): the ground is flattened under each.
var sites: Array = []
var _site_grid := {}
const SITE_CELL := 256.0


func _init(p_seed: int) -> void:
	seed_value = p_seed
	_base.seed = p_seed
	_base.frequency = 0.0009
	_base.fractal_octaves = 4
	_ridge.seed = p_seed + 1
	_ridge.frequency = 0.0018
	_ridge.fractal_octaves = 3
	_detail.seed = p_seed + 2
	_detail.frequency = 0.012
	_forest.seed = p_seed + 3
	_forest.frequency = 0.004
	sites = Settlements.plan(p_seed, _raw_height, slope_at)
	for i in sites.size():
		var s: Dictionary = sites[i]
		var reach := float(s.radius) * 1.8
		for cx in range(floori((s.pos.x - reach) / SITE_CELL), floori((s.pos.x + reach) / SITE_CELL) + 1):
			for cz in range(floori((s.pos.z - reach) / SITE_CELL), floori((s.pos.z + reach) / SITE_CELL) + 1):
				var key := Vector2i(cx, cz)
				if not _site_grid.has(key):
					_site_grid[key] = []
				_site_grid[key].append(i)


## Analytic height in metres. Matches the generated terrain closely (before upscaling).
## Settlements sit on plateaus blended into the surrounding ground.
func height_at(x: float, z: float) -> float:
	var h := _raw_height(x, z)
	var cell: Variant = _site_grid.get(Vector2i(floori(x / SITE_CELL), floori(z / SITE_CELL)))
	if cell != null:
		for i in cell:
			var s: Dictionary = sites[i]
			var d := Vector2(x - s.pos.x, z - s.pos.z).length()
			var r := float(s.radius)
			if d < r * 1.8:
				h = lerpf(s.pos.y, h, smoothstep(r * 1.05, r * 1.8, d))
	return h


## The settlement (if any) covering this point, with `margin` metres of slack.
func site_at(x: float, z: float, margin := 0.0) -> Dictionary:
	var cell: Variant = _site_grid.get(Vector2i(floori(x / SITE_CELL), floori(z / SITE_CELL)))
	if cell != null:
		for i in cell:
			var s: Dictionary = sites[i]
			if Vector2(x - s.pos.x, z - s.pos.z).length() < float(s.radius) + margin:
				return s
	return {}


func _raw_height(x: float, z: float) -> float:
	var base := _base.get_noise_2d(x, z)
	var r := 1.0 - absf(_ridge.get_noise_2d(x, z))
	r *= r
	var mountains := smoothstep(0.05, 0.55, base)
	var h := 20.0 + base * 34.0 + r * mountains * 115.0 + _detail.get_noise_2d(x, z) * 2.5
	# Raise the world border into mountains so players stay inside.
	var edge := smoothstep(WORLD_SIZE * 0.40, WORLD_SIZE * 0.49, maxf(absf(x), absf(z)))
	h = lerpf(h, BORDER_HEIGHT, edge)
	# Flat-ish starting plateau around the origin.
	var flat := smoothstep(SPAWN_FLAT_RADIUS, SPAWN_FLAT_RADIUS * 2.6, Vector2(x, z).length())
	h = lerpf(SPAWN_HEIGHT, h, flat)
	# Keep lakes shallow.
	if h < WATER_LEVEL - 2.5:
		h = WATER_LEVEL - 2.5 + (h - (WATER_LEVEL - 2.5)) * 0.15
	return h


func forest_density(x: float, z: float) -> float:
	return _forest.get_noise_2d(x, z)


## Returns the real terrain height once the terrain exists, otherwise the analytic one.
func ground(x: float, z: float) -> float:
	if terrain and terrain.data:
		var h: float = terrain.data.get_height(Vector3(x, 0, z))
		if not is_nan(h):
			return h
	return height_at(x, z)


func slope_at(x: float, z: float) -> float:
	var e := 2.0
	var dx := height_at(x + e, z) - height_at(x - e, z)
	var dz := height_at(x, z + e) - height_at(x, z - e)
	return Vector2(dx, dz).length() / (2.0 * e)



# ---------------------------------------------------------------- snow and the ice edge
## The Greenmelt is a thawed pocket: snow covers high ground and the mountains at the
## world border. rock.gdshader uses the same numbers (without the noise).
const SNOW_LOW := 80.0
const SNOW_HIGH := 115.0
const EDGE_START := WORLD_SIZE * 0.40
const EDGE_END := WORLD_SIZE * 0.47

const NATURE := "res://assets/models/nature/%s.glb"
const TREE_KINDS := ["pine_a", "pine_b", "pine_snow", "dead_tree"]
const ROCK_KINDS := ["rock_boulder", "rock_slab", "rock_spire", "rock_round", "rock_jagged"]
## Scattered trees and rocks are drawn in square chunks so off-screen ones are culled.
const CHUNK := 256.0
const FAR := 1100.0

## Grass and flower density, 0.25..1: `--low-detail` on the command line, or
## `[graphics] detail=0.5` in user://settings.cfg, turns it down for slower PCs.
var detail := 1.0
## False on the headless dedicated server: it only needs heights and colliders.
var visuals := true


## 0 = green, 1 = deep snow.
func snow_amount(x: float, z: float) -> float:
	return _snow_from(x, z, height_at(x, z))


func _snow_from(x: float, z: float, h: float) -> float:
	var n := _detail.get_noise_2d(x * 0.3, z * 0.3) * 10.0
	var edge := smoothstep(EDGE_START, EDGE_END, maxf(absf(x), absf(z)) + n * 2.0)
	var low := SNOW_LOW - cold_at(z)
	return clampf(maxf(smoothstep(low, low + SNOW_HIGH - SNOW_LOW, h + n), edge), 0.0, 1.0)


## The north (-Z) is colder: its snow line sits up to COLD_DROP metres lower.
## rock.gdshader repeats this.
const COLD_DROP := 45.0
func cold_at(z: float) -> float:
	return COLD_DROP * smoothstep(300.0, 1100.0, -z)


# ---------------------------------------------------------------- build
func build(parent: Node3D) -> void:
	visuals = DisplayServer.get_name() != "headless"
	detail = _read_detail()
	_step(parent, "Shaping the land", 0.05)
	var maps := await _generate_maps(parent)
	_step(parent, "Laying snow and stone", 0.45)
	terrain = Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.free_editor_textures = false
	parent.add_child(terrain)
	terrain.material.world_background = Terrain3DMaterial.NONE
	terrain.material.auto_shader_enabled = true
	terrain.material.set_shader_param("auto_slope", 10.0)
	terrain.material.set_shader_param("blend_sharpness", 0.975)
	var grass_tex := _texture_asset("Grass", "res://demo/assets/textures/ground037_alb_ht.png", "res://demo/assets/textures/ground037_nrm_rgh.png", 0.12)
	grass_tex.albedo_color = Color(0.48, 0.62, 0.32)
	var rock_tex := _texture_asset("Rock", "res://demo/assets/textures/rock023_alb_ht.png", "res://demo/assets/textures/rock023_nrm_rgh.png", 0.06)
	rock_tex.albedo_color = Color(0.62, 0.58, 0.54)
	var snow_tex := _texture_asset("Snow", "res://assets/textures/terrain/snow02_alb_ht.png", "res://assets/textures/terrain/snow02_nrm_rgh.png", 0.1)
	snow_tex.albedo_color = Color(0.93, 0.96, 1.0)
	terrain.assets.set_texture_asset(0, grass_tex)
	terrain.assets.set_texture_asset(1, rock_tex)
	terrain.assets.set_texture_asset(2, snow_tex)
	terrain.assets.set_mesh_asset(0, _card_asset("Grass", _grass_blades_texture(), Color(0.55, 0.75, 0.35), 0.25, 70.0, 0.12))
	terrain.assets.set_mesh_asset(1, _card_asset("Flowers", _flowers_texture(), Color(1, 1, 1), 0.2, 55.0, 0.09))
	terrain.region_size = Terrain3D.SIZE_1024
	terrain.data.import_images([maps[0], maps[1], null], Vector3(-TERRAIN_SIZE * 0.5, 0, -TERRAIN_SIZE * 0.5), 0.0, 1.0)
	# Full collision so enemies anywhere in the world stand on solid ground.
	terrain.collision.mode = Terrain3DCollision.FULL_GAME
	await parent.get_tree().process_frame
	if visuals:
		_add_water(parent)
		_step(parent, "Growing grass", 0.55)
		await _scatter_grass(parent)
	_step(parent, "Planting forests", 0.7)
	await parent.get_tree().process_frame
	_scatter_trees(parent)
	_scatter_rocks(parent)
	_scatter_ice(parent)


## Loading-screen progress, if the parent shows one.
func _step(parent: Node, text: String, frac: float) -> void:
	if parent.has_method("loading_step"):
		parent.loading_step(text, frac)


func _read_detail() -> float:
	var d := 1.0
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		d = float(cfg.get_value("graphics", "detail", 1.0))
	if "--low-detail" in OS.get_cmdline_user_args() or "--low-detail" in OS.get_cmdline_args():
		d = 0.4
	return clampf(d, 0.25, 1.0)


var _heights := PackedFloat32Array()
var _rows: Array = []
var _ctrl_rows: Array = []


## One heightmap row (worker threads run many at once).
func _height_row(py: int) -> void:
	var step := WORLD_SIZE / HEIGHT_RES
	var half := WORLD_SIZE * 0.5
	var z := py * step - half
	var row := PackedFloat32Array()
	row.resize(HEIGHT_RES)
	for px in HEIGHT_RES:
		row[px] = height_at(px * step - half, z)
	_rows[py] = row


## Terrain3D control map (one uint per pixel, stored in a float image): auto-shaded grass
## and rock where there is no snow; elsewhere snow over grass (or over rock on steep ground).
## Bits: base texture << 27, overlay << 22, blend << 14, autoshader = bit 0.
func _control_row(py: int) -> void:
	var step := WORLD_SIZE / HEIGHT_RES
	var half := WORLD_SIZE * 0.5
	var n := HEIGHT_RES
	var z := py * step - half
	var y0 := maxi(py - 1, 0) * n
	var y1 := mini(py + 1, n - 1) * n
	var out := PackedInt32Array()
	out.resize(n)
	for px in n:
		var i := py * n + px
		var h := _heights[i]
		var s := _snow_from(px * step - half, z, h)
		if s < 0.05:
			out[px] = 1
			continue
		var dx := _heights[py * n + mini(px + 1, n - 1)] - _heights[py * n + maxi(px - 1, 0)]
		var dz := _heights[y1 + px] - _heights[y0 + px]
		var slope := Vector2(dx, dz).length() / (4.0 * step)
		var base := 1 if slope > 0.85 else 0
		var blend := s * (0.7 if base == 1 else 1.0)
		out[px] = (base << 27) | (2 << 22) | (int(blend * 255.0) << 14)
	_ctrl_rows[py] = out


func _await_group(node: Node, fn: Callable, count: int, label: String) -> void:
	var id := WorkerThreadPool.add_group_task(fn, count, -1, true, label)
	while not WorkerThreadPool.is_group_task_completed(id):
		await node.get_tree().process_frame
	WorkerThreadPool.wait_for_group_task_completion(id)


func _generate_maps(node: Node) -> Array:
	var t0 := Time.get_ticks_msec()
	_rows.resize(HEIGHT_RES)
	await _await_group(node, _height_row, HEIGHT_RES, "Heightmap")
	var hb := PackedByteArray()
	for r in _rows:
		hb.append_array((r as PackedFloat32Array).to_byte_array())
	_rows = []
	_heights = hb.to_float32_array()
	var core := Image.create_from_data(HEIGHT_RES, HEIGHT_RES, false, Image.FORMAT_RF, hb)
	core.resize(int(WORLD_SIZE), int(WORLD_SIZE), Image.INTERPOLATE_CUBIC)
	var img := _padded(core, Color(BORDER_HEIGHT, 0, 0, 0))
	var ctrl: Image = null
	if visuals:
		_ctrl_rows.resize(HEIGHT_RES)
		await _await_group(node, _control_row, HEIGHT_RES, "Control map")
		var cb := PackedByteArray()
		for r in _ctrl_rows:
			cb.append_array((r as PackedInt32Array).to_byte_array())
		_ctrl_rows = []
		var cimg := Image.create_from_data(HEIGHT_RES, HEIGHT_RES, false, Image.FORMAT_RF, cb)
		# Nearest keeps the packed bits intact.
		cimg.resize(int(WORLD_SIZE), int(WORLD_SIZE), Image.INTERPOLATE_NEAREST)
		var snow_bits := PackedInt32Array([(0 << 27) | (2 << 22) | (255 << 14)]).to_byte_array().to_float32_array()[0]
		ctrl = _padded(cimg, Color(snow_bits, 0, 0, 0))
	print("[World] heightmap %d m (%d samples/side) in %.1f s, %d settlements" % [int(WORLD_SIZE), HEIGHT_RES,
		(Time.get_ticks_msec() - t0) / 1000.0, sites.size()])
	return [img, ctrl]


## Centres the world image in a TERRAIN_SIZE square filled with `fill`.
func _padded(core: Image, fill: Color) -> Image:
	var img := Image.create_empty(TERRAIN_SIZE, TERRAIN_SIZE, false, Image.FORMAT_RF)
	img.fill(fill)
	var off := (TERRAIN_SIZE - int(WORLD_SIZE)) / 2
	img.blit_rect(core, Rect2i(0, 0, int(WORLD_SIZE), int(WORLD_SIZE)), Vector2i(off, off))
	return img

## Height from the generated samples (thread-safe, bilinear).
func _sample_height(x: float, z: float) -> float:
	var step := WORLD_SIZE / HEIGHT_RES
	var fx := clampf((x + WORLD_SIZE * 0.5) / step, 0.0, HEIGHT_RES - 1.001)
	var fz := clampf((z + WORLD_SIZE * 0.5) / step, 0.0, HEIGHT_RES - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * HEIGHT_RES + ix
	var a := lerpf(_heights[i], _heights[i + 1], tx)
	var b := lerpf(_heights[i + HEIGHT_RES], _heights[i + HEIGHT_RES + 1], tx)
	return lerpf(a, b, tz)


func _sample_slope(x: float, z: float) -> float:
	var e := 2.0
	var dx := _sample_height(x + e, z) - _sample_height(x - e, z)
	var dz := _sample_height(x, z + e) - _sample_height(x, z - e)
	return Vector2(dx, dz).length() / (2.0 * e)


func _texture_asset(n: String, albedo: String, normal: String, uv: float) -> Terrain3DTextureAsset:
	var ta := Terrain3DTextureAsset.new()
	ta.name = n
	ta.albedo_texture = load(albedo)
	ta.normal_texture = load(normal)
	ta.uv_scale = uv
	return ta


## An alpha-cut card instanced by Terrain3D, swaying in the wind (grass.gdshader).
func _card_asset(n: String, tex: Texture2D, tint: Color, height: float, lod_range: float, wind: float) -> Terrain3DMeshAsset:
	var ma := Terrain3DMeshAsset.new()
	ma.name = n
	ma.set_generated_type(Terrain3DMeshAsset.TYPE_TEXTURE_CARD)
	ma.height_offset = height
	ma.lod0_range = lod_range
	var mat := ShaderMaterial.new()
	mat.shader = load("res://game/world/shaders/grass.gdshader")
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("wind_strength", wind)
	ma.material_override = mat
	return ma


## Procedural alpha-cutout grass: a fan of thin tapering blades on a transparent card.
func _grass_blades_texture() -> ImageTexture:
	var w := 64
	var h := 64
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := _rng(900)
	for b in 11:
		var base_x := rng.randf_range(6, w - 6)
		var tip_x := base_x + rng.randf_range(-12, 12)
		var tip_y := rng.randf_range(4, 26)
		var half_w := rng.randf_range(1.2, 2.4)
		var shade := rng.randf_range(0.7, 1.0)
		for y in range(int(tip_y), h):
			var t := (y - tip_y) / (h - tip_y)  # 0 at tip, 1 at base
			var cx := lerpf(tip_x, base_x, t)
			var hw := half_w * t
			for x in range(int(cx - hw - 1), int(cx + hw + 2)):
				if x >= 0 and x < w and absf(x - cx) <= hw:
					img.set_pixel(x, y, Color(shade * (0.6 + 0.4 * (1.0 - t)), shade, shade * 0.6, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Procedural wildflowers: green stems with small white, yellow and violet heads.
func _flowers_texture() -> ImageTexture:
	var w := 64
	var h := 64
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := _rng(901)
	var heads := [Color(0.95, 0.95, 0.9), Color(1.0, 0.85, 0.25), Color(0.7, 0.55, 0.95), Color(0.95, 0.5, 0.6)]
	for f in 7:
		var x0 := rng.randf_range(8, w - 8)
		var top := rng.randf_range(10, 34)
		var lean := rng.randf_range(-5, 5)
		for y in range(int(top), h):
			var t := (y - top) / (h - top)
			var x := int(x0 + lean * (1.0 - t))
			for dx in [0, 1]:
				if x + dx >= 0 and x + dx < w:
					img.set_pixel(x + dx, y, Color(0.3, 0.55, 0.22, 1.0))
		var c: Color = heads[rng.randi() % heads.size()]
		var cx := x0 + lean
		var r := rng.randf_range(2.5, 4.0)
		for y in range(int(top - r), int(top + r) + 1):
			for x in range(int(cx - r), int(cx + r) + 1):
				if x >= 0 and x < w and y >= 0 and y < h and Vector2(x - cx, y - top).length() <= r:
					var centre := Vector2(x - cx, y - top).length() < r * 0.35
					img.set_pixel(x, y, Color(1.0, 0.8, 0.2, 1.0) if centre else c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _add_water(parent: Node3D) -> void:
	var water := MeshInstance3D.new()
	water.name = "Water"
	var pm := PlaneMesh.new()
	pm.size = Vector2(WORLD_SIZE, WORLD_SIZE)
	water.mesh = pm
	var mat := ShaderMaterial.new()
	mat.shader = load("res://game/world/shaders/water.gdshader")
	mat.set_shader_parameter("wave_a", _wave_texture(seed_value + 40, 0.012))
	mat.set_shader_parameter("wave_b", _wave_texture(seed_value + 41, 0.02))
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position.y = WATER_LEVEL
	parent.add_child(water)


func _wave_texture(s: int, freq: float) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = s
	n.frequency = freq
	n.fractal_octaves = 3
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.as_normal_map = true
	t.bump_strength = 6.0
	t.noise = n
	return t


func _rng(offset: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + offset
	return rng


# ---------------------------------------------------------------- grass and flowers
var _grass_xf: Array[Transform3D] = []
var _flower_xf: Array[Transform3D] = []


## Grass over the whole playable basin (not in water, on cliffs or in snow), and
## wildflowers in meadows and along lake shores. Placed on a worker thread.
func _scatter_grass(node: Node) -> void:
	var id := WorkerThreadPool.add_task(_fill_grass, true, "Grass")
	while not WorkerThreadPool.is_task_completed(id):
		await node.get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(id)
	terrain.instancer.add_transforms(0, _grass_xf)
	terrain.instancer.add_transforms(1, _flower_xf)
	print("[World] grass %d, flowers %d (detail %.2f)" % [_grass_xf.size(), _flower_xf.size(), detail])
	_grass_xf = []
	_flower_xf = []


func _fill_grass() -> void:
	var rng := _rng(100)
	var lim := EDGE_END
	var grass: Array[Transform3D] = []
	for i in int(780000 * detail):
		var x := rng.randf_range(-lim, lim)
		var z := rng.randf_range(-lim, lim)
		var h := _sample_height(x, z)
		if h < WATER_LEVEL + 0.5 or _sample_slope(x, z) > 0.55:
			continue
		if _snow_from(x, z, h) > 0.3 + rng.randf() * 0.3:
			continue
		if not site_at(x, z).is_empty() and rng.randf() < 0.75:
			continue
		var s := rng.randf_range(0.45, 0.85)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
		grass.append(Transform3D(b, Vector3(x, h, z)))
	var flowers: Array[Transform3D] = []
	for i in int(200000 * detail):
		var x := rng.randf_range(-lim, lim)
		var z := rng.randf_range(-lim, lim)
		var h := _sample_height(x, z)
		if h < WATER_LEVEL + 0.4 or h > 70.0 or _sample_slope(x, z) > 0.4:
			continue
		# Thickest along shores and in open meadows, sparse under the forest.
		var shore := 1.0 - smoothstep(WATER_LEVEL + 1.0, WATER_LEVEL + 7.0, h)
		var meadow := 1.0 - smoothstep(0.0, 0.25, forest_density(x, z))
		if rng.randf() > maxf(shore, meadow * 0.5):
			continue
		var s := rng.randf_range(0.5, 0.9)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
		flowers.append(Transform3D(b, Vector3(x, h, z)))
	_grass_xf = grass
	_flower_xf = flowers


# ---------------------------------------------------------------- trees, rocks, ice
func _mesh_of(path: String) -> Mesh:
	var ps := load(path) as PackedScene
	if ps == null:
		return null
	var n := ps.instantiate()
	var mi := n.find_children("*", "MeshInstance3D", true, false)
	var mesh: Mesh = (mi[0] as MeshInstance3D).mesh if not mi.is_empty() else null
	n.free()
	return mesh


## Adds MultiMeshes for `xforms`, one per CHUNK x CHUNK square, so the GPU can skip
## the squares out of view.
func _chunked(parent: Node3D, n: String, mesh: Mesh, xforms: Array[Transform3D], mat: Material = null) -> void:
	var cells := {}
	for t in xforms:
		var key := Vector2i(floori(t.origin.x / CHUNK), floori(t.origin.z / CHUNK))
		if not cells.has(key):
			var arr: Array[Transform3D] = []
			cells[key] = arr
		cells[key].append(t)
	for key: Vector2i in cells:
		var mmi := _multimesh("%s_%d_%d" % [n, key.x, key.y], mesh, cells[key])
		mmi.visibility_range_end = FAR
		mmi.visibility_range_end_margin = 60.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if mat:
			mmi.material_override = mat
		parent.add_child(mmi)


## Conifers in the forests, snow-laden pines up toward the snow line, and dead trees
## scattered through the thaw (more of them near the ice).
func _scatter_trees(parent: Node3D) -> void:
	var rng := _rng(200)
	var pick := _rng(250)
	var by_kind := {}
	for k in TREE_KINDS:
		var arr: Array[Transform3D] = []
		by_kind[k] = arr
	var bodies := Node3D.new()
	bodies.name = "TreeColliders"
	parent.add_child(bodies)
	var shape := CylinderShape3D.new()
	shape.radius = 0.45
	shape.height = 6.0
	var placed := 0
	var tries := 0
	while placed < 5000 and tries < 70000:
		tries += 1
		var x := rng.randf_range(-WORLD_SIZE * 0.45, WORLD_SIZE * 0.45)
		var z := rng.randf_range(-WORLD_SIZE * 0.45, WORLD_SIZE * 0.45)
		if Vector2(x, z).length() < SPAWN_FLAT_RADIUS * 0.8:
			continue
		if forest_density(x, z) < 0.12 and rng.randf() > 0.04:
			continue
		if not site_at(x, z, 10.0).is_empty():
			continue
		var h := ground(x, z)
		if h < WATER_LEVEL + 1.0 or h > 120.0 or slope_at(x, z) > 0.7:
			continue
		var s := rng.randf_range(0.8, 1.6)
		var rot := Basis(Vector3.UP, rng.randf() * TAU)
		var pos := Vector3(x, h, z)
		var sn := snow_amount(x, z)
		var r := pick.randf()
		var kind := "pine_a" if pick.randf() < 0.5 else "pine_b"
		if sn > 0.35:
			kind = "dead_tree" if r < 0.1 else "pine_snow"
		elif sn > 0.1:
			kind = "dead_tree" if r < 0.3 else ("pine_snow" if r < 0.6 else kind)
		elif r < 0.06:
			kind = "dead_tree"
		by_kind[kind].append(Transform3D(rot.scaled(Vector3(s, s, s)), pos - Vector3.UP * 0.15))
		placed += 1
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		body.position = pos + Vector3.UP * 3.0
		bodies.add_child(body)
	if not visuals:
		return
	var holder := Node3D.new()
	holder.name = "Trees"
	parent.add_child(holder)
	for k in TREE_KINDS:
		var mesh := _mesh_of(NATURE % k)
		if mesh and not by_kind[k].is_empty():
			_chunked(holder, k, mesh, by_kind[k])


## Boulders and slabs across the basin: mossy on top in the green, snowy up high.
func _scatter_rocks(parent: Node3D) -> void:
	var meshes: Array[Mesh] = []
	var hulls: Array[PackedVector3Array] = []
	for k in ROCK_KINDS:
		var m := _mesh_of(NATURE % k)
		meshes.append(m)
		var pts := PackedVector3Array()
		if m:
			pts = (m.create_convex_shape() as ConvexPolygonShape3D).points
		hulls.append(pts)
	var by_kind: Array = []
	for k in ROCK_KINDS:
		var arr: Array[Transform3D] = []
		by_kind.append(arr)
	var rng := _rng(300)
	var holder := Node3D.new()
	holder.name = "Rocks"
	parent.add_child(holder)
	var placed := 0
	while placed < 950:
		var x := rng.randf_range(-WORLD_SIZE * 0.46, WORLD_SIZE * 0.46)
		var z := rng.randf_range(-WORLD_SIZE * 0.46, WORLD_SIZE * 0.46)
		if Vector2(x, z).length() < 25.0 or not site_at(x, z, 8.0).is_empty():
			continue
		var k := rng.randi() % ROCK_KINDS.size()
		var s := rng.randf_range(0.6, 2.6)
		var sy := s * rng.randf_range(0.75, 1.2)
		var basis := Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), rng.randf() * TAU, rng.randf_range(-0.15, 0.15)))
		var pos := Vector3(x, ground(x, z) - 0.3 * sy, z)
		placed += 1
		var body := StaticBody3D.new()
		body.transform = Transform3D(basis, pos)
		var cs := CollisionShape3D.new()
		var shape := ConvexPolygonShape3D.new()
		var pts := PackedVector3Array()
		for p in hulls[k]:
			pts.append(Vector3(p.x * s, p.y * sy, p.z * s))
		shape.points = pts
		cs.shape = shape
		body.add_child(cs)
		holder.add_child(body)
		by_kind[k].append(Transform3D(basis.scaled_local(Vector3(s, sy, s)), pos))
	if not visuals:
		return
	var mat := ShaderMaterial.new()
	mat.shader = load("res://game/world/shaders/rock.gdshader")
	mat.set_shader_parameter("rock_alb", load("res://demo/assets/textures/rock023_alb_ht.png"))
	mat.set_shader_parameter("snow_low", SNOW_LOW)
	mat.set_shader_parameter("snow_high", SNOW_HIGH)
	mat.set_shader_parameter("edge_start", EDGE_START)
	mat.set_shader_parameter("edge_end", EDGE_END)
	for k in ROCK_KINDS.size():
		if meshes[k] and not by_kind[k].is_empty():
			_chunked(holder, ROCK_KINDS[k], meshes[k], by_kind[k], mat)


## Ice crystals jutting from the snow at the frozen edge of the basin.
func _scatter_ice(parent: Node3D) -> void:
	var rng := _rng(400)
	var holder := Node3D.new()
	holder.name = "IceShards"
	parent.add_child(holder)
	var placed := 0
	var tries := 0
	while placed < 160 and tries < 14000:
		tries += 1
		var x := rng.randf_range(-EDGE_END, EDGE_END)
		var z := rng.randf_range(-EDGE_END, EDGE_END)
		if snow_amount(x, z) < 0.6 or slope_at(x, z) > 0.6 or not site_at(x, z, 5.0).is_empty():
			continue
		var tall := rng.randf_range(1.6, 4.2)
		var root := Node3D.new()
		root.position = Vector3(x, ground(x, z) - 0.3, z)
		root.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))
		holder.add_child(root)
		placed += 1
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 0.18 * tall
		shape.height = tall
		cs.shape = shape
		cs.position.y = tall * 0.5
		body.add_child(cs)
		root.add_child(body)
		if visuals:
			var model := Models.meshy_fit("world", "ice_shard", Vector3(0.0, tall, 0.0))
			if model:
				root.add_child(model)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


func _multimesh(n: String, mesh: Mesh, xforms: Array[Transform3D]) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = n
	mmi.multimesh = mm
	return mmi
