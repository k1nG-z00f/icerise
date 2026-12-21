class_name TerrainBuilder
extends RefCounted
## Builds the open world deterministically from a seed, so every client generates
## the same terrain, trees, rocks and camp sites without sending any of it over the network.

const WORLD_SIZE := 2048.0          # metres, centred on the origin
const HEIGHT_RES := 1024            # noise samples per side (upscaled to 2048 for Terrain3D)
const WATER_LEVEL := 6.0
const SPAWN_FLAT_RADIUS := 60.0
const SPAWN_HEIGHT := 22.0

var seed_value: int
var _base := FastNoiseLite.new()
var _ridge := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _forest := FastNoiseLite.new()
var terrain: Terrain3D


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


## Analytic height in metres. Matches the generated terrain closely (before upscaling).
func height_at(x: float, z: float) -> float:
	var base := _base.get_noise_2d(x, z)
	var r := 1.0 - absf(_ridge.get_noise_2d(x, z))
	r *= r
	var mountains := smoothstep(0.05, 0.55, base)
	var h := 20.0 + base * 34.0 + r * mountains * 115.0 + _detail.get_noise_2d(x, z) * 2.5
	# Raise the world border into mountains so players stay inside.
	var edge := smoothstep(WORLD_SIZE * 0.40, WORLD_SIZE * 0.49, maxf(absf(x), absf(z)))
	h = lerpf(h, 190.0, edge)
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


# ---------------------------------------------------------------- build
func build(parent: Node3D) -> void:
	var img := await _generate_heightmap(parent)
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
	terrain.assets.set_texture_asset(0, grass_tex)
	terrain.assets.set_texture_asset(1, rock_tex)
	terrain.assets.set_mesh_asset(0, _grass_asset())
	terrain.region_size = Terrain3D.SIZE_1024
	terrain.data.import_images([img, null, null], Vector3(-WORLD_SIZE * 0.5, 0, -WORLD_SIZE * 0.5), 0.0, 1.0)
	# Full collision so enemies anywhere in the world stand on solid ground.
	terrain.collision.mode = Terrain3DCollision.FULL_GAME
	await parent.get_tree().process_frame
	_add_water(parent)
	_scatter_grass()
	_scatter_trees(parent)
	_scatter_rocks(parent)


var _heights := PackedFloat32Array()


func _fill_heights() -> void:
	var step := WORLD_SIZE / HEIGHT_RES
	var half := WORLD_SIZE * 0.5
	var out := PackedFloat32Array()
	out.resize(HEIGHT_RES * HEIGHT_RES)
	for py in HEIGHT_RES:
		var z := py * step - half
		for px in HEIGHT_RES:
			out[py * HEIGHT_RES + px] = height_at(px * step - half, z)
	_heights = out


func _generate_heightmap(node: Node) -> Image:
	var id := WorkerThreadPool.add_task(_fill_heights, true, "Heightmap")
	while not WorkerThreadPool.is_task_completed(id):
		await node.get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(id)
	var img := Image.create_from_data(HEIGHT_RES, HEIGHT_RES, false, Image.FORMAT_RF, _heights.to_byte_array())
	img.resize(int(WORLD_SIZE), int(WORLD_SIZE), Image.INTERPOLATE_CUBIC)
	return img


func _texture_asset(n: String, albedo: String, normal: String, uv: float) -> Terrain3DTextureAsset:
	var ta := Terrain3DTextureAsset.new()
	ta.name = n
	ta.albedo_texture = load(albedo)
	ta.normal_texture = load(normal)
	ta.uv_scale = uv
	return ta


func _grass_asset() -> Terrain3DMeshAsset:
	var ma := Terrain3DMeshAsset.new()
	ma.name = "Grass"
	ma.set_generated_type(Terrain3DMeshAsset.TYPE_TEXTURE_CARD)
	ma.height_offset = 0.25
	ma.lod0_range = 70.0
	var mat: StandardMaterial3D = ma.material_override
	mat.albedo_texture = _grass_blades_texture()
	mat.albedo_color = Color(0.55, 0.75, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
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


func _add_water(parent: Node3D) -> void:
	var water := MeshInstance3D.new()
	water.name = "Water"
	var pm := PlaneMesh.new()
	pm.size = Vector2(WORLD_SIZE, WORLD_SIZE)
	water.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.32, 0.42, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.05
	mat.metallic = 0.3
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position.y = WATER_LEVEL
	parent.add_child(water)


func _rng(offset: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + offset
	return rng


func _scatter_grass() -> void:
	var rng := _rng(100)
	var xforms: Array[Transform3D] = []
	for i in 70000:
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * 420.0
		var x := cos(a) * d
		var z := sin(a) * d
		var h := ground(x, z)
		if h < WATER_LEVEL + 0.5 or slope_at(x, z) > 0.55:
			continue
		var s := rng.randf_range(0.45, 0.85)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
		xforms.append(Transform3D(b, Vector3(x, h, z)))
	terrain.instancer.add_transforms(0, xforms)


func _scatter_trees(parent: Node3D) -> void:
	var rng := _rng(200)
	var trunks: Array[Transform3D] = []
	var crowns: Array[Transform3D] = []
	var bodies := Node3D.new()
	bodies.name = "TreeColliders"
	parent.add_child(bodies)
	var shape := CylinderShape3D.new()
	shape.radius = 0.45
	shape.height = 6.0
	var tries := 0
	while trunks.size() < 2200 and tries < 30000:
		tries += 1
		var x := rng.randf_range(-WORLD_SIZE * 0.45, WORLD_SIZE * 0.45)
		var z := rng.randf_range(-WORLD_SIZE * 0.45, WORLD_SIZE * 0.45)
		if Vector2(x, z).length() < SPAWN_FLAT_RADIUS * 0.8:
			continue
		if forest_density(x, z) < 0.12 and rng.randf() > 0.04:
			continue
		var h := ground(x, z)
		if h < WATER_LEVEL + 1.0 or h > 120.0 or slope_at(x, z) > 0.7:
			continue
		var s := rng.randf_range(0.8, 1.6)
		var rot := Basis(Vector3.UP, rng.randf() * TAU)
		var pos := Vector3(x, h, z)
		trunks.append(Transform3D(rot.scaled(Vector3(s, s, s)), pos + Vector3.UP * 3.0 * s))
		crowns.append(Transform3D(rot.scaled(Vector3(s, s * rng.randf_range(0.9, 1.3), s)), pos + Vector3.UP * 7.5 * s))
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		body.position = pos + Vector3.UP * 3.0
		bodies.add_child(body)
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.28
	trunk_mesh.bottom_radius = 0.42
	trunk_mesh.height = 6.0
	trunk_mesh.radial_segments = 7
	trunk_mesh.material = _mat(Color(0.33, 0.22, 0.14))
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.0
	crown_mesh.bottom_radius = 2.8
	crown_mesh.height = 7.5
	crown_mesh.radial_segments = 8
	crown_mesh.material = _mat(Color(0.16, 0.34, 0.17))
	parent.add_child(_multimesh("Trunks", trunk_mesh, trunks))
	parent.add_child(_multimesh("Crowns", crown_mesh, crowns))


func _scatter_rocks(parent: Node3D) -> void:
	var scenes := [
		load("res://demo/assets/models/RockA.tscn"),
		load("res://demo/assets/models/RockB.tscn"),
		load("res://demo/assets/models/RockC.tscn"),
	]
	var rng := _rng(300)
	var holder := Node3D.new()
	holder.name = "Rocks"
	parent.add_child(holder)
	var placed := 0
	while placed < 420:
		var x := rng.randf_range(-WORLD_SIZE * 0.46, WORLD_SIZE * 0.46)
		var z := rng.randf_range(-WORLD_SIZE * 0.46, WORLD_SIZE * 0.46)
		if Vector2(x, z).length() < 25.0:
			continue
		var rock: Node3D = scenes[rng.randi() % scenes.size()].instantiate()
		var s := rng.randf_range(0.5, 2.6)
		rock.scale = Vector3(s, s * rng.randf_range(0.6, 1.2), s)
		rock.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))
		holder.add_child(rock)
		rock.position = Vector3(x, ground(x, z) - 0.6 * s, z)
		placed += 1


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
