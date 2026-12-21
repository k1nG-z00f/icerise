class_name WolfSkin
extends RefCounted
## Turns the Meshy ice-wolf (one unrigged mesh) into a skinned mesh that WolfModel's existing
## code animation can drive. The mesh is fitted onto the primitive wolf's bounding box
## (forward -Z), then every vertex is bound by region to one of WolfModel's pivots: legs below
## the belly go to the nearest hip, the front-top to the head, the rear-top to the tail, the
## rest to the body, with soft blends at the joins. Built once and shared by every wolf.

const PATH := "res://assets/meshy/creatures/ice_wolf.glb"
## Bone order. Rest positions come from WolfModel's pivots (all children of its _root).
const BONES := ["body", "head", "tail", "leg_fl", "leg_fr", "leg_bl", "leg_br"]
## Extra bone, child of "head", hinged at the back of the Meshy wolf's mouth. WolfModel's
## _jaw pivot sits where the primitive's mouth was, so only its rotation is copied.
const JAW := 7
## Mouth, as fractions of the fitted mesh bounds (measured from a side render of ice_wolf.glb):
## the lower jaw is in front of the hinge (just behind the mouth corner), below the lip line,
## which rises LIP_SLOPE m per m towards the back, and above the throat.
const HINGE_Z := 0.096
const LIP_Y := 0.728
const LIP_SLOPE := 0.28
const THROAT_Y := 0.644

static var _mesh: ArrayMesh
static var _skin: Skin
static var _rest := {}        # bone name -> Transform3D (in _root space)
static var _jaw_rest := Transform3D()   # jaw bone, relative to the head bone
static var _tried := false


## rest: bone name -> pivot Transform3D in _root space; ref: primitive wolf bounds (_root space).
## Returns false when the Meshy wolf isn't available (WolfModel keeps its primitives).
static func ensure(rest: Dictionary, ref: AABB) -> bool:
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
	# Meshy faces +Z; the game's wolf faces -Z.
	var holder := Node3D.new()
	holder.add_child(src)
	src.rotation.y = PI
	var b := Models.bounds(holder)
	var s := ref.size.z / maxf(b.size.z, 0.001)
	src.scale = Vector3.ONE * s
	b = Models.bounds(holder)
	src.position = Vector3(ref.get_center().x - b.get_center().x, ref.position.y - b.position.y, ref.get_center().z - b.get_center().z)
	b = Models.bounds(holder)
	_rest = rest
	var belly := b.position.y + b.size.y * 0.45      # below this: legs
	var head_z := b.position.z + b.size.z * 0.28     # in front of this (more -Z): head
	var tail_z := b.position.z + b.size.z * 0.80     # behind this: tail
	var out := ArrayMesh.new()
	for mi: MeshInstance3D in src.find_children("*", "MeshInstance3D", true, false):
		var xf := Models.local_xform(holder, mi)
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var bones := PackedInt32Array()
			var weights := PackedFloat32Array()
			bones.resize(verts.size() * 4)
			weights.resize(verts.size() * 4)
			var nb := xf.basis.inverse().transposed()
			for i in verts.size():
				var p := xf * verts[i]
				verts[i] = p
				if norms.size() == verts.size():
					norms[i] = (nb * norms[i]).normalized()
				var w := _weights(p, b, belly, head_z, tail_z)
				var k := 0
				for bone in w:
					if k < 4:
						bones[i * 4 + k] = bone
						weights[i * 4 + k] = w[bone]
						k += 1
			arr[Mesh.ARRAY_VERTEX] = verts
			if norms.size() == verts.size():
				arr[Mesh.ARRAY_NORMAL] = norms
			arr[Mesh.ARRAY_TANGENT] = null   # stale after the transform; not needed for this look
			arr[Mesh.ARRAY_BONES] = bones
			arr[Mesh.ARRAY_WEIGHTS] = weights
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			out.surface_set_material(out.get_surface_count() - 1, mi.get_active_material(si))
	holder.free()
	var hinge := Transform3D(Basis(), Vector3(b.get_center().x, b.position.y + b.size.y * LIP_Y,
		b.position.z + b.size.z * HINGE_Z))
	_jaw_rest = (_rest["head"] as Transform3D).affine_inverse() * hinge
	_skin = Skin.new()
	for i in BONES.size():
		_skin.add_named_bind(BONES[i], (_rest[BONES[i]] as Transform3D).affine_inverse())
	_skin.add_named_bind("jaw", hinge.affine_inverse())
	_mesh = out
	return true


## Region weights for one vertex (bone index -> weight, summing to 1).
static func _weights(p: Vector3, b: AABB, belly: float, head_z: float, tail_z: float) -> Dictionary:
	var w := {}
	var body := 1.0
	var cx := b.get_center().x
	# Legs: fade in below the belly line; pick the hip on this side, front or back half.
	var leg := clampf((belly - p.y) / (b.size.y * 0.12), 0.0, 1.0)
	if leg > 0.0:
		var front := p.z < b.get_center().z
		var left := p.x < cx
		var idx := 3 + (0 if front else 2) + (0 if left else 1)
		w[idx] = leg
		body -= leg
	# Head and neck front, tail behind; only above the legs.
	var up := 1.0 - leg
	var head := clampf((head_z - p.z) / (b.size.z * 0.08), 0.0, 1.0) * up
	if head > 0.0:
		var hz := b.position.z + b.size.z * HINGE_Z
		var lip := b.position.y + b.size.y * LIP_Y + (p.z - hz) * LIP_SLOPE
		var throat := b.position.y + b.size.y * THROAT_Y
		var jaw := clampf((hz - p.z) / 0.04, 0.0, 1.0) * clampf((lip - p.y) / 0.012, 0.0, 1.0) \
			* clampf((p.y - throat) / 0.04, 0.0, 1.0)
		if head * (1.0 - jaw) > 0.0:
			w[1] = head * (1.0 - jaw)
		if jaw > 0.0:
			w[JAW] = head * jaw
		body -= head
	var tail := clampf((p.z - tail_z) / (b.size.z * 0.06), 0.0, 1.0) * up
	if tail > 0.0:
		w[2] = tail
		body -= tail
	if body > 0.001:
		w[0] = body
	return w


## Adds the skeleton + skinned mesh under `root`; returns the Skeleton3D.
static func attach(root: Node3D) -> Skeleton3D:
	var sk := Skeleton3D.new()
	sk.name = "WolfSkeleton"
	for n in BONES:
		var i := sk.add_bone(n)
		sk.set_bone_rest(i, _rest[n])
		sk.set_bone_pose(i, _rest[n])
	var j := sk.add_bone("jaw")
	sk.set_bone_parent(j, 1)
	sk.set_bone_rest(j, _jaw_rest)
	sk.set_bone_pose(j, _jaw_rest)
	root.add_child(sk)
	var mi := MeshInstance3D.new()
	mi.name = "WolfMesh"
	mi.mesh = _mesh
	mi.skin = _skin
	sk.add_child(mi)
	mi.skeleton = NodePath("..")
	return sk
