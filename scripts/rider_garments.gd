extends RefCounted
## The rider's modelled clothes (assets/garments, made in Loam Studio, baked by tools/bake_garments.gd):
## the Garage styles RiderSkin doesn't build itself. They come on the rider's own bones; here they get the
## Garage's bagginess, and trousers go down inside tall boots.

const DIR := "res://assets/garments/"
## Garage style number -> model (GarageLook.TOP_STYLES, BOTTOM_STYLES, SHOE_STYLES)
const TOPS := {2: "tee", 3: "hoodie"}
const BOTTOMS := {4: "ride_pants", 5: "trail_pants", 6: "shorts"}
const BOTTOMS_OVER := {4: "ride_pants_over", 5: "trail_pants_over"}      # cut wide, to go over tall boots
const SHOES := {1: "mtb_shoes", 2: "mx_boots"}
const BOOTS := 2
const JEANS := 1

## Inside of the boots' shaft: [y, half width, half depth, middle z] (measured on the model, less a
## centimetre round the shin, where the panels have gaps)
const SHAFT := [[0.10, 0.036, 0.056, -0.004], [0.14, 0.036, 0.048, 0.001], [0.185, 0.034, 0.042, 0.004],
	[0.255, 0.036, 0.045, 0.006], [0.30, 0.040, 0.052, 0.009], [0.39, 0.055, 0.071, 0.012], [0.448, 0.052, 0.066, 0.010]]
const SHAFT_TOP := 0.448

static var _read := {}           # model -> its surfaces' arrays


static func has_top(i: int) -> bool:
	return TOPS.has(i) and ResourceLoader.exists(DIR + TOPS[i] + ".res")


static func has_bottom(i: int) -> bool:
	return BOTTOMS.has(i) and ResourceLoader.exists(DIR + BOTTOMS[i] + ".res")


static func has_shoes(i: int) -> bool:
	return SHOES.has(i) and ResourceLoader.exists(DIR + SHOES[i] + ".res")


## plated: worn under the chest protector, drawn in a little there.
static func add_top(am: ArrayMesh, i: int, fit: int, plated: bool) -> void:
	var top := ArrayMesh.new()
	_add(top, TOPS[i], fit)
	var arr := top.surface_get_arrays(0)
	# Remove the baked fan spanning the waist opening on the fitted mesh.
	# Its hub is the only interior vertex at hem height on both tops.
	arr[Mesh.ARRAY_INDEX] = without(arr, func(p: Vector3) -> bool:
		return p.y < 1.05 and absf(p.x) < 0.055 and absf(p.z) < 0.05)
	if plated:
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var part: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		for n in v.size():
			if part[n].y != 1.0:
				var k := lerpf(1.0, 0.93, smoothstep(1.08, 1.18, v[n].y) * smoothstep(1.47, 1.40, v[n].y))
				v[n] = Vector3(v[n].x * k, v[n].y, v[n].z * k)
		arr[Mesh.ARRAY_VERTEX] = v
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(am.get_surface_count() - 1, RiderSkin.mat("shirt"))


## over: worn over tall boots.
static func add_bottom(am: ArrayMesh, i: int, fit: int, over: bool) -> void:
	_add(am, BOTTOMS_OVER.get(i, BOTTOMS[i]) if over else BOTTOMS[i], fit)


## low: only the foot and a hand above it (boots under trousers: the rest of the shaft would come through them).
static func add_shoes(am: ArrayMesh, i: int, low: bool) -> void:
	var part := ArrayMesh.new()
	_add(part, SHOES[i], RiderSkin.FIT_DEFAULT)
	for s in part.get_surface_count():
		var arr := part.surface_get_arrays(s)
		if low:
			arr[Mesh.ARRAY_INDEX] = without(arr, func(p: Vector3) -> bool: return p.y > 0.26)
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, part.surface_get_material(s))


## A surface's triangles without the ones that have any corner where off says so (at least one stays: a
## surface can't be empty).
static func without(arr: Array, off: Callable) -> PackedInt32Array:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
	var keep := PackedInt32Array()
	for t in range(0, idx.size() - 2, 3):
		if not (off.call(v[idx[t]]) or off.call(v[idx[t + 1]]) or off.call(v[idx[t + 2]])):
			keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
	return keep if not keep.is_empty() else PackedInt32Array([0, 0, 0])


static func _add(am: ArrayMesh, model: String, fit: int) -> void:
	if not _read.has(model):
		var src := load(DIR + model + ".res") as ArrayMesh
		var all := []
		for s in src.get_surface_count():
			all.append([src.surface_get_name(s), src.surface_get_arrays(s)])
		_read[model] = [all, src.get_meta("follow", {})]
	for s: Array in _read[model][0]:
		var arr: Array = (s[1] as Array).duplicate()
		if fit != RiderSkin.FIT_DEFAULT:
			arr[Mesh.ARRAY_VERTEX] = _fitted(arr, fit, _read[model][1])
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, RiderSkin.mat(s[0]))


## Bagginess, as RiderSkin._fit_rings does it for the built clothes: tight takes the room between the cloth
## and the body away, baggy multiplies it and adds more toward the open end.
static func _fitted(arr: Array, fit: int, follow: Dictionary) -> PackedVector3Array:
	var v: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	var was: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var part: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var lo := {}
	var hi := {}
	for i in v.size():
		if not follow.has(i):
			var k := int(part[i].y)
			lo[k] = minf(lo.get(k, INF), v[i].y)
			hi[k] = maxf(hi.get(k, -INF), v[i].y)
	for i in v.size():
		if follow.has(i):
			continue
		var k := int(part[i].y)
		var body: Array
		var mid := Vector2.ZERO
		var extra := 0.0
		var w := Vector2.ONE             # at the open end, at the other
		match k:
			0:
				body = RiderSkin.BODY_TORSO
				extra = 0.16
				w = Vector2(1.0, 0.12)
			1:
				body = RiderSkin.BODY_ARM
				mid.x = RiderSkin.SH_X * signf(v[i].x)
				extra = 0.10
				w = Vector2(1.2, 0.35)
			2:
				body = RiderSkin.BODY_SEAT
				mid.y = 0.02
				extra = 0.13
				w = Vector2(0.9, 0.75)
			_:
				body = RiderSkin.BODY_LEG
				mid.x = RiderSkin.HIP_X * 0.95 * signf(v[i].x)
				extra = 0.20
				w = Vector2(1.2, 0.65)
		var d := Vector2(v[i].x, v[i].z) - mid
		var r := d.length()
		if r < 0.001:
			continue
		var b := _reach(RiderSkin._body_at(body, v[i].y) + Vector2(0.003, 0.003), d / r)
		if r < b * 0.6:
			continue                     # (the closed end inside a sleeve or a leg)
		var room := maxf(r - b, 0.0)
		var to: float
		if fit < RiderSkin.FIT_DEFAULT:
			var left := float(fit) / RiderSkin.FIT_DEFAULT
			if k == 0:
				left = maxf(left, 0.8 * smoothstep(1.16, 1.03, v[i].y))      # (the hem still goes round the hips)
			to = minf(b + room * left, r)
		else:
			var u := float(fit - RiderSkin.FIT_DEFAULT) / (100 - RiderSkin.FIT_DEFAULT)
			var ww := lerpf(w.x, w.y, (v[i].y - lo[k]) / maxf(hi[k] - lo[k], 0.001))
			to = maxf(r, b) + room * 1.5 * u * ww + extra * pow(u, 1.3) * ww
		d = mid + d * (to / r)
		v[i] = Vector3(d.x, v[i].y, d.y)
	for i: int in follow:
		v[i] += v[follow[i]] - was[follow[i]]
	return v


## Half width of an ellipse in a direction.
static func _reach(half: Vector2, dir: Vector2) -> float:
	return 1.0 / sqrt(pow(dir.x / half.x, 2.0) + pow(dir.y / half.y, 2.0))


## The top of the trousers, drawn in under a top that hangs over it (or the hips came through it, bent).
static func under(from: PackedVector3Array) -> PackedVector3Array:
	var v := from.duplicate()
	for i in v.size():
		var k := lerpf(1.0, 0.68, smoothstep(0.895, 0.975, v[i].y))
		# Keep the rear waistband outside the skin when the shirt lifts.
		k = lerpf(k, 1.0, smoothstep(0.01, 0.08, v[i].z))
		v[i] = Vector3(v[i].x * k, v[i].y, 0.012 + (v[i].z - 0.012) * k)
	return v


## Whose leg a point is: -1 left, 1 right. By its bones: a wide leg reaches past the middle.
static func _leg_of(arr: Array, i: int) -> float:
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var side := 0.0
	for k in per:
		match bones[i * per + k]:
			RiderSkin.B.TH_L, RiderSkin.B.SH_L, RiderSkin.B.FOOT_L: side -= w[i * per + k]
			RiderSkin.B.TH_R, RiderSkin.B.SH_R, RiderSkin.B.FOOT_R: side += w[i * per + k]
	return signf(side) if side != 0.0 else signf((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array)[i].x)


## Trouser legs over the boots: wide enough to clear them, however tight they're worn.
static func over(arr: Array) -> PackedVector3Array:
	var v: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	for i in v.size():
		if v[i].y > 0.54:
			continue
		v[i].y = maxf(v[i].y, 0.085)          # (the hem rests on the foot)
		var mid := Vector2(0.1 * _leg_of(arr, i), 0.0)
		var d := Vector2(v[i].x, v[i].z) - mid
		var r := d.length()
		if r < 0.02:
			continue
		var least := _reach(Vector2(0.088, 0.114), d / r) * smoothstep(0.54, 0.44, v[i].y)
		if r < least:
			d = mid + d * (least / r)
			v[i] = Vector3(d.x, v[i].y, d.y)
	return v


## Trouser legs inside the boots, blousing out over the top of them.
static func tucked(arr: Array) -> PackedVector3Array:
	var v: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	for i in v.size():
		if v[i].y > SHAFT_TOP + 0.08:
			continue
		var y := clampf(v[i].y, SHAFT[0][0], SHAFT_TOP)
		var k := 0
		while k < SHAFT.size() - 2 and y > SHAFT[k + 1][0]:
			k += 1
		var a: Array = SHAFT[k]
		var c: Array = SHAFT[k + 1]
		var t: float = (y - a[0]) / (c[0] - a[0])
		var mid := Vector2(0.1 * _leg_of(arr, i), lerpf(a[3], c[3], t))
		var d := Vector2(v[i].x, v[i].z) - mid
		var r := d.length()
		var most := _reach(Vector2(lerpf(a[1], c[1], t), lerpf(a[2], c[2], t)), d / maxf(r, 0.001)) + maxf(v[i].y - SHAFT_TOP, 0.0)
		if r > most:
			d = mid + d * (most / r)
			v[i] = Vector3(d.x, v[i].y, d.y)
	return v
