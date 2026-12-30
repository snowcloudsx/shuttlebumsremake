extends RefCounted
## Independent position-based fabric. Stitch constraints are hard, coincident
## particle pairs (one solver DOF at a sewn edge, separate render vertices).
## Only the collar and a narrow shoulder strip use body targets. No spring to
## the skinned mesh on the free fabric. The solver is visual-only.
const Pattern = preload("res://scripts/sewn_pattern.gd")
const STEP := 1.0 / 60.0
const ITERATIONS := 3
const B := RiderSkin.B
var pattern: Pattern
var map := PackedInt32Array()
var p := PackedVector3Array()
var last := PackedVector3Array()
var goals := PackedVector3Array()
var hem_slack := PackedFloat32Array()
var anchor := PackedFloat32Array()
var counts := PackedFloat32Array()
var lo := PackedInt32Array()
var hi := PackedInt32Array()
var lengths := PackedFloat32Array()
var strength := PackedFloat32Array()
var body_boxes: Array[Transform3D] = []
var body_inverses: Array[Transform3D] = []
var body_bounds := PackedFloat32Array()
var cap_a := PackedVector3Array()
var cap_b := PackedVector3Array()
var cap_r := PackedFloat32Array()
var cap_mid := PackedVector3Array()
var cap_bound := PackedFloat32Array()
var cap_inv := PackedFloat32Array()
var skin: Array[Transform3D] = []
var rests := RiderSkin.rest_poses()
var carry := 0.0
var clock := 0.0
var ready := false
var mesh := ArrayMesh.new()
var render_positions := PackedVector3Array()
var render_normals := PackedVector3Array()
var uv := PackedVector2Array()
var uv2 := PackedVector2Array()
var atlas_colors := PackedColorArray()
var material: Material
var clearance: float
var give: float
var max_stretch := 0.0
var _parents := PackedInt32Array()
var cuff_ids: Array[PackedInt32Array] = []
var cuff_vertices: Array[PackedInt32Array] = []
var cuff_targets: Array[PackedVector3Array] = []
var cuff_centres := PackedVector3Array()
var cuff_axes := PackedVector3Array()
var cuff_radius := PackedFloat32Array()
var trim := []
var trim_rest := PackedVector3Array()
var trim_normals := PackedVector3Array()

func _init(template: Pattern, mat: Material = null) -> void:
	pattern = template
	clearance = float(pattern.settings.thickness_mm) * 0.001
	give = float(pattern.settings.stretch)
	material = mat
	if pattern.settings.top == 3:
		_prepare_trim()
	var n := pattern.rest.size()
	_parents.resize(n)
	map.resize(n)
	for i in n: _parents[i] = i
	for seam in pattern.seams:
		if seam.closed:
			for k in seam.a.size():
				var a := _root(seam.a[k])
				var b := _root(seam.b[k])
				_parents[b] = a
	var groups := {}
	for i in n:
		var root_id := _root(i)
		if not groups.has(root_id):
			groups[root_id] = groups.size()
		map[i] = groups[root_id]
	var count := groups.size()
	p.resize(count)
	last.resize(count)
	goals.resize(count)
	hem_slack.resize(count)
	hem_slack.fill(0.0)
	anchor.resize(count)
	counts.resize(count)
	for i in n:
		anchor[map[i]] = maxf(anchor[map[i]], pattern.pin[i])
		if pattern.part[i] < 2:
			# Use rest height so the hem stays free when the rider crouches.
			hem_slack[map[i]] = 0.018 * (1.0 - smoothstep(1.0, 1.22, pattern.rest[i].y))
		counts[map[i]] += 1.0
		uv.append(Vector2(pattern.uv_rest[i].x, pattern.uv_rest[i].y))
		uv2.append(Vector2(pattern.uv_rest[i].z, 10.0 if pattern.part[i] < 2 else 11.0))
	var atlas := pattern.atlas()
	for i in atlas.size():
		var q := atlas[i]

		atlas_colors.append(Color(q.x, q.y, 1.0 if counts[map[i]] > 1 else 0.0, 1))
	render_positions.resize(n)
	render_normals.resize(n)
	for i in pattern.links_a.size():
		var a := map[pattern.links_a[i]]
		var b := map[pattern.links_b[i]]
		if a == b:
			continue
		lo.append(a)
		hi.append(b)
		lengths.append(pattern.links_length[i])
		var kind := pattern.links_kind[i]
		strength.append(0.94 if kind == 0 else (0.65 if kind == 1 else float(pattern.settings.bend)))
	skin.resize(rests.size())
	for side in 2:
		var edge: PackedInt32Array = pattern.panels[side + 2].edges.cuff
		var ids := PackedInt32Array()
		for i in edge:
			if not ids.has(map[i]): ids.append(map[i])
		cuff_ids.append(ids)
		cuff_vertices.append(edge)
		cuff_targets.append(PackedVector3Array())
		cuff_centres.append(Vector3.ZERO)
		cuff_axes.append(Vector3.ZERO)
		cuff_radius.append(0.0)

func _root(i: int) -> int:
	while _parents[i] != i:
		i = _parents[i]
	return i

func _body(v: Vector3) -> Vector3:
	var a := smoothstep(0.97, 1.15, v.y)
	var b := smoothstep(1.13, 1.33, v.y)
	return (skin[B.PELVIS] * v).lerp((skin[B.SPINE] * v).lerp(skin[B.CHEST] * v, b), a)

func _posed(i: int) -> Vector3:
	var v := pattern.rest[i]
	var id := pattern.part[i]
	if id < 2:
		return _body(v)
	var s := -1.0 if id == 2 else 1.0
	var arm := B.UA_L if id == 2 else B.UA_R
	var down := pattern.uv_rest[i]
	var source := (skin[arm] * down).lerp(skin[arm + 1] * down, smoothstep(1.20, 1.10, down.y))
	var t := smoothstep(0.20, 0.255, absf(v.x))
	# Armhole belongs partly to the torso during initial placement.
	return _body(Vector3(s * absf(v.x), v.y, v.z)).lerp(source, t)

func _ellipsoid(bone: int, centre: Vector3, rad: Vector3) -> void:
	var box := skin[bone] * Transform3D(Basis.from_scale(rad), centre)
	body_boxes.append(box)
	body_inverses.append(box.affine_inverse())
	body_bounds.append(pow(maxf(rad.x, maxf(rad.y, rad.z)), 2.0))

func _body_volume(c: Vector3, rad: Vector3) -> void:
	rad += Vector3.ONE * clearance
	var o := _body(c)
	var b := Basis((_body(c + Vector3.RIGHT * 0.04) - o).normalized(),
		(_body(c + Vector3.UP * 0.04) - o).normalized(),
		(_body(c + Vector3.BACK * 0.04) - o).normalized()).orthonormalized()
	var box := Transform3D(b * Basis.from_scale(rad), o)
	body_boxes.append(box)
	body_inverses.append(box.affine_inverse())
	body_bounds.append(pow(maxf(rad.x, maxf(rad.y, rad.z)), 2.0))

func _capsule(a: Vector3, b: Vector3, r: float) -> void:
	r += clearance
	cap_a.append(a)
	cap_b.append(b - a)
	cap_r.append(r)
	cap_mid.append((a + b) * 0.5)
	cap_bound.append(pow(a.distance_to(b) * 0.5 + r, 2.0))
	cap_inv.append(1.0 / maxf((b - a).length_squared(), 0.000001))

func _pose(sk: Skeleton3D) -> void:
	for i in skin.size():
		skin[i] = sk.get_bone_pose(i) * rests[i].affine_inverse()
	body_boxes.clear()
	body_inverses.clear()
	body_bounds.clear()
	cap_a.clear()
	cap_b.clear()
	cap_r.clear()
	cap_mid.clear()
	cap_bound.clear()
	cap_inv.clear()
	# Conservative local-space volumes follow the existing rig. Elliptical
	# trunk volumes preserve natural front-to-back depth, unlike spheres.
	_body_volume(Vector3(0, 0.99, 0.018), Vector3(0.184, 0.14, 0.158))
	_body_volume(Vector3(0, 1.10, 0), Vector3(0.179, 0.13, 0.126))
	_body_volume(Vector3(0, 1.22, 0), Vector3(0.180, 0.145, 0.132))
	_body_volume(Vector3(0, 1.34, 0), Vector3(0.187, 0.145, 0.142))
	# Upper chest and shoulders overlap the neighbouring volumes so a
	# triangle cannot bridge through the skin in a deep crouch.
	_body_volume(Vector3(0, 1.412, 0), Vector3(0.177, 0.096, 0.115))
	_capsule(_body(Vector3(0, 1.458, 0)), skin[B.HEAD] * Vector3(0, 1.53, 0), 0.055)
	for side in 2:
		var s := -1.0 if side == 0 else 1.0
		var b := B.UA_L + side * 3
		var a0 := Vector3(s * 0.19, 1.44, 0)
		var a1 := Vector3(s * 0.19, 1.14, 0)
		var a2 := Vector3(s * 0.19, 0.84, 0)
		_capsule(skin[b] * a0, skin[b] * a1, 0.071)
		_capsule(skin[b + 1] * a1, skin[b + 1] * a2, 0.054)
		# Cuff guide: a loose moving ring, not a fully skinned sleeve.
		var edge := cuff_vertices[side]
		var ring := PackedVector3Array()
		var centre := Vector3.ZERO
		for i in range(edge.size() - 1):
			var v := pattern.uv_rest[edge[i]]
			var g := (skin[b] * v).lerp(skin[b + 1] * v, smoothstep(1.20, 1.10, v.y))
			ring.append(g)
			centre += g
		centre /= ring.size()
		cuff_targets[side] = ring
		cuff_centres[side] = centre
		cuff_axes[side] = (skin[b + (1 if pattern.long_sleeves() else 0)].basis * Vector3.DOWN).normalized()
		cuff_radius[side] = 0.061 if pattern.long_sleeves() else 0.085
		var leg := skin[B.TH_L + side * 3]
		_capsule(leg * Vector3(s * 0.095, 0.99, 0), leg * Vector3(s * 0.095, 0.76, 0), 0.102)
	# Move both Verlet samples with the posed garment so a whip or landing
	# cannot inject the skeleton displacement as fabric velocity.
	var previous := goals.duplicate()
	goals.fill(Vector3.ZERO)
	for i in pattern.rest.size():
		var g := map[i]
		goals[g] += _posed(i) / counts[g]

	for i in anchor.size():
		if anchor[i] > 0.0:
			goals[i] = contact(goals[i])
		if ready:
			var shift := goals[i] - previous[i]
			p[i] += shift
			last[i] += shift

func contact(v: Vector3) -> Vector3:
	for j in body_boxes.size():
		if v.distance_squared_to(body_boxes[j].origin) > body_bounds[j]:
			continue
		var q := body_inverses[j] * v
		var d := q.length_squared()
		if d < 1.0:
			v = body_boxes[j] * (q / sqrt(d) if d > 0.000001 else Vector3.FORWARD)
	for j in cap_a.size():
		if v.distance_squared_to(cap_mid[j]) > cap_bound[j]:
			continue
		var a := cap_a[j]
		var axis := cap_b[j]
		var q := v - a
		var nearest := a + axis * clampf(q.dot(axis) * cap_inv[j], 0, 1)
		var off := v - nearest
		var d := off.length_squared()
		var r := cap_r[j]
		if d < r * r:
			v = nearest + (off / sqrt(d) if d > 0.000001 else Vector3.FORWARD) * r
	return v

func reset() -> void:
	ready = false
	carry = 0.0
	clock = 0.0

func advance(dt: float, sk: Skeleton3D, wind: Vector3, gravity: Vector3, inertia: Vector3 = Vector3.ZERO) -> bool:
	carry += clampf(dt, 0.0, STEP * 3.0)
	_pose(sk)
	if ready and carry < STEP - 0.000001:
		# Render the current pose even between fixed physics steps.
		for i in p.size():
			var corrected := goals[i] if anchor[i] >= 1.0 else contact(p[i])
			last[i] += corrected - p[i]
			p[i] = corrected
		return true
	if not ready:
		for i in p.size():
			p[i] = contact(goals[i])
			last[i] = p[i]
		ready = true
	while carry >= STEP - 0.000001:
		carry -= STEP
		_step(wind, gravity, inertia.limit_length(22.0))
	return true

func _step(wind: Vector3, gravity: Vector3, inertia: Vector3) -> void:
	clock += STEP
	var pressure := minf(wind.length_squared() / 180.0, 2.4) * float(pattern.settings.wind)
	var flow := wind.normalized()
	var damp := 1.0 - clampf(float(pattern.settings.damping) * 0.20, 0.015, 0.16)
	for i in p.size():
		if anchor[i] >= 1.0:
			p[i] = goals[i]
			last[i] = p[i]
			continue
		var pos := p[i]
		var vel := (pos - last[i]).limit_length(STEP * 6.0) * damp
		var gust := sin(clock * 10.1 + pos.y * 22.0 + pos.x * 17.0)
		var drag := flow * (6.0 + 2.8 * gust)
		# Uneven pressure and vertical eddies cause the free fabric to billow.
		var swirl := Vector3(sin(clock * 8.7 + pos.y * 15.0), 2.5 * gust, cos(clock * 11.6 + pos.x * 19.0))
		p[i] += vel + (gravity + inertia + pressure * (drag + swirl)) * STEP * STEP
		last[i] = pos
	for iteration in ITERATIONS:
		# Alternating direction reduces the directional bias of relaxation.
		for index in lo.size():
			var k := index if iteration % 2 == 0 else lo.size() - index - 1
			var a := lo[k]
			var b := hi[k]
			var wa := 1.0 - anchor[a]
			var wb := 1.0 - anchor[b]
			if wa + wb < 0.0001:
				continue
			var d := p[b] - p[a]
			var dist := d.length()
			if dist < 0.00001:
				continue
			var stiffness := strength[k]
			if dist > lengths[k] and stiffness > 0.5:
				stiffness *= 1.0 - 0.72 * give
			var corr := d * ((1.0 - lengths[k] / dist) * stiffness / (wa + wb))
			p[a] += corr * wa
			p[b] -= corr * wb
		for i in p.size():
			if anchor[i] > 0.0:
				p[i] = p[i].lerp(goals[i], anchor[i])
			if anchor[i] < 1.0 and (iteration == ITERATIONS - 1 or iteration == 0):
				# Limit travel before projection so a panel cannot flip through
				# the torso or fly away from the waistband under strong airflow.
				var slack := 0.085 + 0.025 * give + hem_slack[i]
				p[i] = contact(goals[i] + (p[i] - goals[i]).limit_length(slack))
		_guide_cuffs()

func _guide_cuffs() -> void:
	for side in 2:
		var centre := cuff_centres[side]
		var axis := cuff_axes[side]
		var r := cuff_radius[side]
		var ids := cuff_ids[side]
		for k in ids.size():
			var i := ids[k]
			var off := p[i] - centre
			var along := off.dot(axis)
			var radial := off - axis * along
			var expected := cuff_targets[side][k] - centre
			var dir := (expected - axis * expected.dot(axis)).normalized()
			# Rings may slide along the arm and flare; constrain the angle
			# sector so the sleeve cannot turn inside out at its opening.
			var long: bool = pattern.long_sleeves()
			var slide := clampf(along, -0.042, 0.045)
			var length := clampf(radial.length(), r * 0.85, r * (1.35 if long else 1.70))
			var radial_dir := radial.normalized() if radial.length_squared() > 0.000001 else dir
			var twist := atan2(axis.dot(dir.cross(radial_dir)), dir.dot(radial_dir))
			radial_dir = Basis(axis, clampf(twist, -0.40 if long else -0.70, 0.40 if long else 0.70)) * dir
			p[i] = centre + axis * slide + radial_dir * length
			p[i] = contact(p[i])

func layout_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in pattern.rest.size():
		var id := pattern.part[i]
		var offset := Vector3(0, 0, -0.13 if id == 0 else 0.13) if id < 2 else Vector3(-0.15 if id == 2 else 0.15, 0, 0)
		out.append(pattern.rest[i] + offset)
	return out

func update_mesh(layout := false) -> ArrayMesh:
	if layout:
		render_positions = layout_positions()
	else:
		for i in map.size(): render_positions[i] = p[map[i]]
	# Recompute normals from the live cloth; share normals across closed
	# seams to keep the surface smooth while retaining distinct panel UVs.
	render_normals.fill(Vector3.ZERO)
	var idx := pattern.triangles
	var normals := PackedVector3Array()
	normals.resize(p.size() if not layout else map.size())
	for i in range(0, idx.size(), 3):
		var a := idx[i]
		var b := idx[i + 1]
		var c := idx[i + 2]
		var norm := (render_positions[c] - render_positions[a]).cross(render_positions[b] - render_positions[a])
		normals[a if layout else map[a]] += norm
		normals[b if layout else map[b]] += norm
		normals[c if layout else map[c]] += norm
	for i in render_normals.size():
		render_normals[i] = normals[i if layout else map[i]].normalized()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = render_positions
	arr[Mesh.ARRAY_NORMAL] = render_normals
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_COLOR] = atlas_colors
	arr[Mesh.ARRAY_INDEX] = idx
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	if material:
		mesh.surface_set_material(0, material)
	if not layout and not trim.is_empty():
		_draw_trim()
	return mesh

# The baked hoodie stores its hood, rib, cords and pocket after both sleeves.
# Keep those details separate from the four editable pattern pieces.
func _prepare_trim() -> void:
	var original := load("res://assets/garments/hoodie.res") as ArrayMesh
	var src := original.surface_get_arrays(0)
	var parts: PackedVector2Array = src[Mesh.ARRAY_TEX_UV2]
	var first := parts.size()
	while first > 0 and parts[first - 1].y != 1.0:
		first -= 1
	if first == 0 or first == parts.size():
		return
	var faces := PackedInt32Array()
	var idx: PackedInt32Array = src[Mesh.ARRAY_INDEX]
	for k in range(0, idx.size(), 3):
		if mini(idx[k], mini(idx[k + 1], idx[k + 2])) >= first:
			for j in 3: faces.append(idx[k + j] - first)
	trim.resize(Mesh.ARRAY_MAX)
	trim_rest = src[Mesh.ARRAY_VERTEX].slice(first)
	trim_normals = src[Mesh.ARRAY_NORMAL].slice(first)
	trim[Mesh.ARRAY_TEX_UV] = src[Mesh.ARRAY_TEX_UV].slice(first)
	parts = parts.slice(first)
	# Project in rest space so fabric motion never slides the print.
	var ids := PackedInt32Array()
	var bounds: Array[Rect2] = []
	for i in Pattern.TRIM_BOXES.size(): bounds.append(Rect2())
	for i in parts.size():
		var v := trim_rest[i]
		var id := (2 if v.x > 0 else 3) if parts[i].y == 5.0 else (1 if v.y < 1.2 else 0)
		var point := Vector2(v.x if id == 0 else -v.x, -v.y)
		bounds[id] = bounds[id].expand(point) if ids.has(id) else Rect2(point, Vector2.ZERO)
		ids.append(id)
		parts[i].y += 20.0
	var colors := PackedColorArray()
	for i in parts.size():
		var id := ids[i]
		var v := trim_rest[i]
		var point := Vector2(v.x if id == 0 else -v.x, -v.y)
		var local := (point - bounds[id].position) / bounds[id].size.max(Vector2.ONE * 0.00001)
		var box := Rect2(Pattern.TRIM_BOXES[id])
		var coord := (box.position + local * box.size) / Vector2(2048, 3072)
		colors.append(Color(coord.x, coord.y, 0, 1))
	trim[Mesh.ARRAY_COLOR] = colors
	trim[Mesh.ARRAY_TEX_UV2] = parts
	trim[Mesh.ARRAY_INDEX] = faces

func _draw_trim() -> void:
	var verts := trim_rest.duplicate()
	var norms := trim_normals.duplicate()
	for i in verts.size():
		var v := trim_rest[i]
		if v.y < 1.2:
			# Pocket follows the front panel as it stretches and lifts.
			var col := 6.0 + v.x * 23.0
			var row := 2.0 + (v.y - 1.016) * 25.0
			var a := floori(row) * (Pattern.COLS + 1) + floori(col)
			var b := a + Pattern.COLS + 1
			var x := col - floorf(col)
			var y := row - floorf(row)
			var lower := render_positions[a].lerp(render_positions[a + 1], x)
			var upper := render_positions[b].lerp(render_positions[b + 1], x)
			var outward := (upper - lower).cross(render_positions[a + 1] - render_positions[a]).normalized()
			verts[i] = lower.lerp(upper, y) + outward * 0.008
			norms[i] = outward
		else:
			verts[i] = skin[B.CHEST] * v
			norms[i] = skin[B.CHEST].basis * norms[i]
	trim[Mesh.ARRAY_VERTEX] = verts
	trim[Mesh.ARRAY_NORMAL] = norms
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trim)
	if material: mesh.surface_set_material(1, material)
