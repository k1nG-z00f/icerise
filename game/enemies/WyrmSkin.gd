class_name WyrmSkin
extends RefCounted
## Turns the Meshy Rimewyrm (one unrigged mesh) into a skinned mesh with a spine, so
## StructureModel can bend its neck instead of tilting the whole model. The mesh is fitted to
## HEIGHT m with its base at BASE_Y (the same footprint as before), then cut into BONES
## height bands. Each bone sits at the centre of its band, so the chain follows the model's
## S-curve. Each vertex blends linearly between the two nearest bones. Built once and shared.

const PATH := "res://assets/meshy/creatures/rimewyrm.glb"
const HEIGHT := 12.5
const BASE_Y := -1.5
const BONES := 9

static var _mesh: ArrayMesh
static var _skin: Skin
static var _local: Array[Transform3D] = []   # bone i relative to bone i-1 (bone 0: skeleton space)
static var _tried := false


static func ensure() -> bool:
	if _mesh:
		return true
	if _tried:
		return false
	_tried = true
	if not ResourceLoader.exists(PATH):
		return false
	var ps := load(PATH) as PackedScene
	if ps == null:
		return false
	var src := ps.instantiate() as Node3D
	src.rotation.y = PI   # Meshy faces +Z; enemies face -Z
	var holder := Node3D.new()
	holder.add_child(src)
	var b := Models.bounds(holder)
	src.scale = Vector3.ONE * (HEIGHT / maxf(b.size.y, 0.001))
	b = Models.bounds(holder)
	src.position = Vector3(-b.get_center().x, BASE_Y - b.position.y, -b.get_center().z)
	b = Models.bounds(holder)
	var step := b.size.y / (BONES - 1)
	# Gather the mesh in holder space and find each band's centre.
	var surfaces := []
	var sums: Array[Vector3] = []
	var counts: Array[int] = []
	sums.resize(BONES)
	counts.resize(BONES)
	for mi: MeshInstance3D in src.find_children("*", "MeshInstance3D", true, false):
		var xf := Models.local_xform(holder, mi)
		var nb := xf.basis.inverse().transposed()
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			for i in verts.size():
				verts[i] = xf * verts[i]
				if norms.size() == verts.size():
					norms[i] = (nb * norms[i]).normalized()
				var k := clampi(roundi((verts[i].y - b.position.y) / step), 0, BONES - 1)
				sums[k] += verts[i]
				counts[k] += 1
			arr[Mesh.ARRAY_VERTEX] = verts
			if norms.size() == verts.size():
				arr[Mesh.ARRAY_NORMAL] = norms
			surfaces.append([arr, mi.get_active_material(si)])
	holder.free()
	# Bone k: at height b.y + k*step, horizontally at its band's centre.
	var pos: Array[Vector3] = []
	for k in BONES:
		var c := sums[k] / counts[k] if counts[k] > 0 else (pos[k - 1] if k > 0 else b.get_center())
		pos.append(Vector3(c.x, b.position.y + k * step, c.z))
	_local.clear()
	_skin = Skin.new()
	for k in BONES:
		_local.append(Transform3D(Basis(), pos[k] - (pos[k - 1] if k > 0 else Vector3.ZERO)))
		_skin.add_bind(k, Transform3D(Basis(), pos[k]).affine_inverse())
	_mesh = ArrayMesh.new()
	for s in surfaces:
		var arr: Array = s[0]
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		bones.resize(verts.size() * 4)
		weights.resize(verts.size() * 4)
		for i in verts.size():
			var f := clampf((verts[i].y - b.position.y) / step, 0.0, BONES - 1.0)
			var lo := mini(int(f), BONES - 2)
			var w := f - lo
			bones[i * 4] = lo
			bones[i * 4 + 1] = lo + 1
			weights[i * 4] = 1.0 - w
			weights[i * 4 + 1] = w
		arr[Mesh.ARRAY_TANGENT] = null   # stale after the transform; not needed for this look
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = weights
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		_mesh.surface_set_material(_mesh.get_surface_count() - 1, s[1])
	return true


## Adds the spine + skinned mesh under `root`; returns the Skeleton3D (bone 0 at the base).
static func attach(root: Node3D) -> Skeleton3D:
	var sk := Skeleton3D.new()
	sk.name = "WyrmSkeleton"
	for k in BONES:
		var i := sk.add_bone("spine_%d" % k)
		if k > 0:
			sk.set_bone_parent(i, k - 1)
		sk.set_bone_rest(i, _local[k])
		sk.set_bone_pose(i, _local[k])
	root.add_child(sk)
	var mi := MeshInstance3D.new()
	mi.name = "WyrmMesh"
	mi.mesh = _mesh
	mi.skin = _skin
	sk.add_child(mi)
	mi.skeleton = NodePath("..")
	return sk


## Bends the spine: a slow wave runs up the neck (stronger towards the head), the head nods,
## and `flinch` (0..1, from a hit) rears the upper neck back.
static func pose(sk: Skeleton3D, t: float, flinch: float) -> void:
	for k in range(1, BONES):
		var up := float(k) / (BONES - 1)
		var side := sin(t * 0.9 - k * 0.5) * 0.09 * up
		var fore := sin(t * 0.6 - k * 0.4) * 0.04 * up + flinch * 0.14 * up * up
		if k == BONES - 1:
			fore += sin(t * 0.7) * 0.1
		sk.set_bone_pose(k, Transform3D(Basis.from_euler(Vector3(fore, 0.0, side)), _local[k].origin))
