class_name GhostRider
extends Node3D
## A see-through copy of the bike and rider that plays back a ghost, built to be cheap:
## the bike's ~160 meshes are merged into one mesh per moving part at a lower LOD, the spoked
## wheels become a tyre ring and disc, the rider's body is one surface, helmet padding is
## dropped, one unlit see-through material, no shadows, not drawn past FAR, limbs re-posed
## only within LIMBS, and it fades out when it is right on top of you. About 25 draw calls and
## ~25k triangles, against ~145 and ~60k for a plain copy of the bike and rider.
##
## Race mode plays your best run (or the leader's) through one of these. RemoteRider also uses
## merge_surfaces() and lod_indices() for other players' bikes.

const TINT := Color(0.70, 0.86, 1.0, 0.42)
const FAR := 160.0              # metres from the camera: not drawn beyond this
const LIMBS := 40.0             # beyond this only the bike and rider bodies move
const NEAR_FADE := Vector2(1.2, 4.0)   # fully faded at the first distance, solid at the second
const KEEP_TRIS := 0.3          # share of the triangles kept (from the imported LODs)
var _bike: Node3D
var _rider: RiderSkin
var _parts: Array[Node3D] = []
var _data: Dictionary = {}
var _mat: StandardMaterial3D
var _alpha := TINT.a
var _faint: Array[StandardMaterial3D] = []

func build(src: Bike) -> void:
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = TINT
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_BACK
	_mat.disable_receive_shadows = true
	_bike = src.model.root.duplicate(0)
	_bike.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_bike)
	for part in src.model.moving_parts():
		_parts.append(_bike.get_node(src.model.root.get_path_to(part)))
	_merge_bike()
	_rider = RiderSkin.new()
	_rider.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_rider)
	_tint.call_deferred()

## One mesh per rigid group: the frame (everything not under a moving part) and each moving
## part. Positions and normals only (the material is unlit and untextured).
func _merge_bike() -> void:
	var groups: Array[Node3D] = [_bike]
	groups.append_array(_parts)
	var verts := {}
	var normals := {}
	var indices := {}
	for g in groups:
		verts[g] = PackedVector3Array()
		normals[g] = PackedVector3Array()
		indices[g] = PackedInt32Array()
	var meshes := _bike.find_children("*", "MeshInstance3D", true, false)
	if _bike is MeshInstance3D:
		meshes.append(_bike)
	for n in meshes:
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var owner_group := _bike
		var walk: Node = mi
		while walk != null and walk != _bike:
			if walk in _parts:
				owner_group = walk
				break
			walk = walk.get_parent()
		var rel := Transform3D()      # mesh -> group, from local transforms (not in the tree yet)
		walk = mi
		while walk != owner_group and walk is Node3D:
			rel = (walk as Node3D).transform * rel
			walk = walk.get_parent()
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nrm: Variant = arr[Mesh.ARRAY_NORMAL]
			var idx: Variant = lod_indices(mi.mesh, si, arr[Mesh.ARRAY_INDEX])
			var base: int = (verts[owner_group] as PackedVector3Array).size()
			var basis := rel.basis.inverse().transposed()
			for k in v.size():
				verts[owner_group].append(rel * v[k])
				normals[owner_group].append((basis * (nrm[k] if nrm is PackedVector3Array and k < nrm.size() else Vector3.UP)).normalized())
			if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
				for x: int in idx:
					indices[owner_group].append(base + x)
			else:
				for k in v.size():
					indices[owner_group].append(base + k)
		mi.mesh = null
	for g in groups:
		var v: PackedVector3Array = verts[g]
		if v.is_empty():
			continue
		if String(g.name).ends_with("Spin"):
			_stand_in_wheel(g, v)
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = normals[g]
		arrays[Mesh.ARRAY_INDEX] = indices[g]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var merged := MeshInstance3D.new()
		merged.mesh = mesh
		merged.name = "GhostMerged"
		g.add_child(merged)

## A wheel is hundreds of spoke meshes (~10k triangles): for a see-through ghost a tyre
## ring and a faint disc read the same at ~600 triangles.
func _stand_in_wheel(g: Node3D, v: PackedVector3Array) -> void:
	var box := AABB(v[0], Vector3.ZERO)
	for p in v:
		box = box.expand(p)
	var axis := 0                   # the thin side is the axle
	for k in 3:
		if box.size[k] < box.size[axis]:
			axis = k
	var r := 0.0
	for k in 3:
		if k != axis:
			r = maxf(r, box.size[k] * 0.5)
	var turn := Basis()             # Torus / Cylinder axes are Y; point Y along the axle
	if axis == 0:
		turn = Basis(Vector3.BACK, PI / 2)
	elif axis == 2:
		turn = Basis(Vector3.RIGHT, PI / 2)
	var tyre := TorusMesh.new()
	tyre.outer_radius = r
	tyre.inner_radius = r - 0.06
	tyre.rings = 40
	tyre.ring_segments = 8
	var disc := CylinderMesh.new()
	disc.top_radius = r - 0.05
	disc.bottom_radius = r - 0.05
	disc.height = 0.01
	disc.radial_segments = 24
	disc.rings = 1
	var faint := _mat.duplicate() as StandardMaterial3D
	faint.albedo_color.a *= 0.35
	faint.cull_mode = BaseMaterial3D.CULL_DISABLED
	for e: Array in [[tyre, null], [disc, faint]]:
		var mi := MeshInstance3D.new()
		mi.mesh = e[0]
		mi.transform = Transform3D(turn, box.get_center())
		mi.name = "GhostWheel"
		if e[1]:
			mi.set_meta("ghost_material", e[1])
			_faint.append(e[1])
		g.add_child(mi)

## A coarser index list for surface `si` from the LODs the importer generated: the one
## nearest KEEP_TRIS of the full count (the full list when there are none).
static func lod_indices(mesh: Mesh, si: int, full: Variant) -> Variant:
	if full is not PackedInt32Array or (full as PackedInt32Array).size() < 600:
		return full
	var surf := RenderingServer.mesh_get_surface(mesh.get_rid(), si)
	var vcount: int = surf.get("vertex_count", 0)
	var best: PackedByteArray = PackedByteArray()
	var want := (full as PackedInt32Array).size() * KEEP_TRIS
	var best_err := INF
	for lod: Dictionary in surf.get("lods", []):
		var data: PackedByteArray = lod.get("index_data", PackedByteArray())
		var n := data.size() / (4 if vcount > 65535 else 2)
		if n < 3:
			continue
		var err := absf(n - want)
		if err < best_err:
			best_err = err
			best = data
	if best.is_empty():
		return full
	var out := PackedInt32Array()
	if vcount > 65535:
		out = best.to_int32_array()
	else:
		out.resize(best.size() / 2)
		for k in out.size():
			out[k] = best.decode_u16(k * 2)
	return out

## The rider's body as one surface (one draw call instead of one per material), at a LOD.
static func merge_surfaces(mi: MeshInstance3D) -> void:
	var src := mi.mesh
	if src == null or src.get_surface_count() < 2:
		return
	var keys := [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]
	var merged := []
	merged.resize(Mesh.ARRAY_MAX)
	var idx := PackedInt32Array()
	var base := 0
	var eight := false
	for si in src.get_surface_count():
		var a := src.surface_get_arrays(si)
		if a[Mesh.ARRAY_BONES] == null:
			return          # not skinned the way we expect: leave it alone
		var n: int = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		eight = eight or (a[Mesh.ARRAY_BONES] as PackedInt32Array).size() == n * 8
		for k in keys:
			if merged[k] == null:
				merged[k] = a[k].duplicate()
			else:
				merged[k].append_array(a[k])
		var part: Variant = lod_indices(src, si, a[Mesh.ARRAY_INDEX])
		for x: int in part:
			idx.append(base + x)
		base += n
	merged[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, merged, [], {},
		Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if eight else 0)
	mi.mesh = mesh

func _tint() -> void:
	for n in find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.visibility_range_end = FAR
		if g is MeshInstance3D and String(g.name).contains("cushion"):
			g.visible = false       # helmet padding: inside the shell
		elif g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
			if g is MeshInstance3D and (g as MeshInstance3D).skin != null or g.get_parent() is Skeleton3D:
				merge_surfaces(g as MeshInstance3D)
			(g as MeshInstance3D).material_override = g.get_meta("ghost_material", _mat)
		else:
			g.visible = false

func set_poses(data: Dictionary) -> void:
	_data = data
	_tint()
	pose_at(0.0, Vector3.INF, Vector3.INF)

## `eye` is the camera, `player` the real bike (for the near fade).
func pose_at(t: float, eye: Vector3, player: Vector3) -> void:
	var frames: Array = _data.get("frames", [])
	if frames.is_empty():
		return
	var x := t * float(_data.hz)
	var i := clampi(floori(x), 0, frames.size() - 1)
	var j := mini(i + 1, frames.size() - 1)
	var w := clampf(x - i, 0.0, 1.0)
	var a: Array = frames[i]
	var b: Array = frames[j]
	var bike_pose := (a[0] as Transform3D).interpolate_with(b[0], w)
	var far := eye != Vector3.INF and bike_pose.origin.distance_squared_to(eye) > FAR * FAR
	if far:
		return                  # not drawn anyway (visibility range); skip the work
	_bike.global_transform = bike_pose
	_rider.global_transform = (a[1] as Transform3D).interpolate_with(b[1], w)
	if player != Vector3.INF:
		var fade := smoothstep(NEAR_FADE.x, NEAR_FADE.y, bike_pose.origin.distance_to(player))
		var alpha := TINT.a * fade
		if absf(alpha - _alpha) > 0.01:
			_alpha = alpha
			_mat.albedo_color.a = alpha
			for m in _faint:
				m.albedo_color.a = alpha * 0.35
	if eye != Vector3.INF and bike_pose.origin.distance_squared_to(eye) > LIMBS * LIMBS:
		return
	for k in mini(_parts.size(), (a[2] as Array).size()):
		_parts[k].transform = (a[2][k] as Transform3D).interpolate_with(b[2][k], w)
	var sk := _rider.skeleton
	for k in mini(sk.get_bone_count(), (a[3] as Array).size()):
		sk.set_bone_pose(k, (a[3][k] as Transform3D).interpolate_with(b[3][k], w))
