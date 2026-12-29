class_name HouseKit
extends RefCounted
## Mesh + collision builder for the house (house.gd): boxes, rounded boxes (cushions), cylinders and
## balls, one surface per material key with vertex colours. Everything goes through `xf`, so a piece
## of furniture is written in its own space (front toward -Z) and placed by setting it.
## solid() / solid_cyl() add plain collision shapes: what you bump into is always a simple, smooth
## shape, never the detailed mesh.

var xf := Transform3D()
var surf := {}                       # material key -> {v, n, c, g}
var grain := Vector3.ZERO            # which way the wood runs in what's being added (ZERO: a box's and a bar's long way)
var solids: Array = []               # [Shape3D, Transform3D]


func _s(key: String) -> Dictionary:
	if not surf.has(key):
		surf[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "g": PackedVector3Array()}
	return surf[key]


## Clockwise seen from outside (Godot's front face), whichever way it was given.
func tri(key: String, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
	fade(key, a, b, c, na, nb, nc, col, col, col)


## A triangle with a colour at each corner.
func fade(key: String, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	if (b - a).cross(c - a).length_squared() < 1e-12:
		return
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		var t := b; b = c; c = t
		t = nb; nb = nc; nc = t
		var tc := cb; cb = cc; cc = tc
	var d: Dictionary = _s(key)          # (appended through the dictionary: a typed local would be a copy)
	d["v"].append_array([xf * a, xf * b, xf * c])
	d["n"].append_array([xf.basis * na, xf.basis * nb, xf.basis * nc])
	d["c"].append_array([ca, cb, cc])
	var g := xf.basis * grain
	d["g"].append_array([g, g, g])


## The soft shadow under a thing standing at `at`, `size` big on the floor (x, z): dark under it, gone `soft` m out.
func shade(at: Vector3, size: Vector2, soft := 0.22, dark := 0.5) -> void:
	var c := Color(0, 0, 0, dark)
	var o := Color(0, 0, 0, 0)
	var up := Vector3.UP
	var h := Vector2(maxf(size.x * 0.5 - 0.02, 0.01), maxf(size.y * 0.5 - 0.02, 0.01))
	var q: Array[Vector3] = [Vector3(-h.x, 0, -h.y), Vector3(h.x, 0, -h.y), Vector3(h.x, 0, h.y), Vector3(-h.x, 0, h.y)]
	fade("shade", at + q[0], at + q[1], at + q[2], up, up, up, c, c, c)
	fade("shade", at + q[0], at + q[2], at + q[3], up, up, up, c, c, c)
	for i in 4:
		var a := q[i]
		var b := q[(i + 1) % 4]
		var out := (b - a).normalized().cross(Vector3.UP) * soft
		if out.dot(a + b) < 0.0:
			out = -out
		fade("shade", at + a, at + b, at + b + out, up, up, up, c, c, o)
		fade("shade", at + a, at + b + out, at + a + out, up, up, up, c, o, o)
		var d0 := out
		var next := q[(i + 2) % 4] - b
		var d1 := next.normalized().cross(Vector3.UP) * soft
		if d1.dot(b + q[(i + 2) % 4]) < 0.0:
			d1 = -d1
		for j in 4:                       # (round the corner)
			fade("shade", at + b, at + b + d0.slerp(d1, j / 4.0), at + b + d0.slerp(d1, (j + 1) / 4.0), up, up, up, c, o, o)


## Where two surfaces meet: a strip along a - b, dark at the line and gone at `out` from it (its face: n).
func crease(a: Vector3, b: Vector3, out: Vector3, n: Vector3, dark := 0.3) -> void:
	var c := Color(0, 0, 0, dark)
	var o := Color(0, 0, 0, 0)
	fade("shade", a, b, b + out, n, n, n, c, c, o)
	fade("shade", a, b + out, a + out, n, n, n, c, o, o)


func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, col: Color) -> void:
	tri(key, a, b, c, out, out, out, col)
	tri(key, a, c, d, out, out, out, col)


const FACES := [[4, 5, 6, 7, Vector3.UP], [0, 1, 2, 3, Vector3.DOWN], [0, 1, 5, 4, Vector3.FORWARD],
	[1, 2, 6, 5, Vector3.RIGHT], [2, 3, 7, 6, Vector3.BACK], [3, 0, 4, 7, Vector3.LEFT]]


## cols: {face normal: [material, colour]} for sides that differ (a wall: paint inside, boards outside).
func box(key: String, at: Vector3, size: Vector3, col: Color, b := Basis(), cols := {}) -> void:
	var h := size * 0.5
	var was := grain
	if grain == Vector3.ZERO:
		grain = b * _long(size)
	var p := []
	for c: Vector3 in [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, -1, 1), Vector3(-1, -1, 1),
			Vector3(-1, 1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]:
		p.append(at + b * (c * h))
	for f: Array in FACES:
		var k := key
		var cc := col
		if cols.has(f[4]):
			k = cols[f[4]][0]
			cc = cols[f[4]][1]
		quad(k, p[f[0]], p[f[1]], p[f[2]], p[f[3]], b * (f[4] as Vector3), cc)
	grain = was


static func _long(size: Vector3) -> Vector3:
	if size.y > size.x and size.y > size.z:
		return Vector3.UP
	return Vector3.RIGHT if size.x >= size.z else Vector3.BACK


## A box with rounded edges and corners (cushions, mattresses, sofa arms).
func rbox(key: String, at: Vector3, size: Vector3, r: float, col: Color, b := Basis(), seg := 2) -> void:
	r = minf(r, minf(size.x, minf(size.y, size.z)) * 0.499)
	var was := grain
	if grain == Vector3.ZERO:
		grain = b * _long(size)
	var inner := size * 0.5 - Vector3.ONE * r
	var steps: Array[float] = []          # along an edge: round, flat, round
	for i in seg + 1:
		steps.append(-1.0 - tan(PI / 4.0 * (1.0 - float(i) / seg)))
	for i in seg + 1:
		steps.append(1.0 + tan(PI / 4.0 * float(i) / seg))
	for f: Array in FACES:
		var n: Vector3 = f[4]
		var u := Vector3(n.y, n.z, n.x)
		var w := n.cross(u)
		var pts := []
		var nor := []
		for i in steps.size():
			for j in steps.size():
				var su: float = steps[i]
				var sw: float = steps[j]
				var core := (n + u * signf(su) + w * signf(sw)) * inner
				var dir := (n + u * (su - signf(su)) + w * (sw - signf(sw))).normalized()
				pts.append(at + b * (core + dir * r))
				nor.append(b * dir)
		var m := steps.size()
		for i in m - 1:
			for j in m - 1:
				var q := [i * m + j, (i + 1) * m + j, (i + 1) * m + j + 1, i * m + j + 1]
				tri(key, pts[q[0]], pts[q[1]], pts[q[2]], nor[q[0]], nor[q[1]], nor[q[2]], col)
				tri(key, pts[q[0]], pts[q[2]], pts[q[3]], nor[q[0]], nor[q[2]], nor[q[3]], col)
	grain = was


## Round bar, leg, lampshade, cone: a -> b, radius r0 -> r1.
func cyl(key: String, a: Vector3, b: Vector3, r0: float, r1: float, col: Color, sides := 14, caps := true) -> void:
	var bs := U.basis_from_y(b - a)
	var slope := (r0 - r1) / maxf(a.distance_to(b), 0.001)
	var was := grain
	if grain == Vector3.ZERO:
		grain = bs.y
	for i in sides:
		var d0 := bs * Vector3(cos(TAU * i / sides), 0, sin(TAU * i / sides))
		var d1 := bs * Vector3(cos(TAU * (i + 1) / sides), 0, sin(TAU * (i + 1) / sides))
		var n0 := (d0 + bs.y * slope).normalized()
		var n1 := (d1 + bs.y * slope).normalized()
		tri(key, a + d0 * r0, b + d0 * r1, b + d1 * r1, n0, n0, n1, col)
		tri(key, a + d0 * r0, b + d1 * r1, a + d1 * r0, n0, n1, n1, col)
		if caps:
			tri(key, a, a + d0 * r0, a + d1 * r0, -bs.y, -bs.y, -bs.y, col)
			tri(key, b, b + d0 * r1, b + d1 * r1, bs.y, bs.y, bs.y, col)
	grain = was


func ball(key: String, at: Vector3, r: Vector3, col: Color, rings := 7, sides := 12) -> void:
	var p := func(i: int, j: int) -> Vector3:
		var la := PI * i / rings - PI * 0.5
		var lo := TAU * j / sides
		return Vector3(cos(la) * cos(lo), sin(la), cos(la) * sin(lo))
	for i in rings:
		for j in sides:
			var q: Array[Vector3] = [p.call(i, j), p.call(i + 1, j), p.call(i + 1, j + 1), p.call(i, j + 1)]
			var nn: Array[Vector3] = []
			for v in q:
				nn.append((v / r).normalized())
			tri(key, at + q[0] * r, at + q[1] * r, at + q[2] * r, nn[0], nn[1], nn[2], col)
			tri(key, at + q[0] * r, at + q[2] * r, at + q[3] * r, nn[0], nn[2], nn[3], col)


func solid(at: Vector3, size: Vector3, b := Basis()) -> void:
	var s := BoxShape3D.new()
	s.size = size
	solids.append([s, xf * Transform3D(b, at)])


func solid_cyl(at: Vector3, r: float, h: float) -> void:
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	solids.append([s, xf * Transform3D(Basis(), at)])


## Texture coordinates in metres (a material with the meta "uv"), laid flat on every face: down the wall, or along
## the grain where there is one. Cheaper to draw than the triplanar materials: one look-up instead of three.
static func _lay(arr: Array, along: PackedVector3Array) -> void:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uv := PackedVector2Array()
	var tan := PackedFloat32Array()
	uv.resize(v.size())
	tan.resize(v.size() * 4)
	for i in range(0, v.size(), 3):
		var f := (v[i + 1] - v[i]).cross(v[i + 2] - v[i]).normalized()
		if f.dot(n[i]) < 0.0:
			f = -f
		var down := Vector3.BACK if absf(f.y) > 0.7 else Vector3.DOWN
		if not along.is_empty() and along[i] != Vector3.ZERO and absf(along[i].normalized().dot(f)) < 0.8:
			down = along[i]
		down = (down - f * down.dot(f)).normalized()
		var u := f.cross(down)
		for j in range(i, i + 3):
			uv[j] = Vector2(v[j].dot(u), v[j].dot(down))
			tan[j * 4] = u.x
			tan[j * 4 + 1] = u.y
			tan[j * 4 + 2] = u.z
			tan[j * 4 + 3] = 1.0
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TANGENT] = tan


func mesh(mats: Dictionary) -> ArrayMesh:
	var m := ArrayMesh.new()
	for key: String in surf:
		var d: Dictionary = surf[key]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = d["v"]
		arr[Mesh.ARRAY_NORMAL] = d["n"]
		arr[Mesh.ARRAY_COLOR] = d["c"]
		if (mats[key] as Material).has_meta("uv"):
			_lay(arr, d["g"] if (mats[key] as Material).get_meta("uv") == "grain" else PackedVector3Array())
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(m.get_surface_count() - 1, mats[key])
	return m


## A flat cut-out with thickness (clothes on hangers, signs): `outline` in the X / Y plane of
## `b` (counter-clockwise or not), `thick` along its Z. The edge normals lean out a little so cloth reads soft.
func slab(key: String, at: Vector3, outline: PackedVector2Array, thick: float, col: Color, b := Basis()) -> void:
	var tris := Geometry2D.triangulate_polygon(outline)
	if tris.is_empty():
		return
	var h := thick * 0.5
	for side: float in [-1.0, 1.0]:
		var n := b * Vector3(0, 0, side)
		for i in range(0, tris.size(), 3):
			var p := [] as Array[Vector3]
			for j in 3:
				var q := outline[tris[i + j]]
				p.append(at + b * Vector3(q.x, q.y, h * side))
			tri(key, p[0], p[1], p[2], n, n, n, col)
	var m := outline.size()
	var c := Vector2.ZERO
	for q in outline:
		c += q / m
	for i in m:
		var a2 := outline[i]
		var b2 := outline[(i + 1) % m]
		var e := b2 - a2
		var out2 := Vector2(e.y, -e.x).normalized()
		if out2.dot((a2 + b2) * 0.5 - c) < 0.0:
			out2 = -out2
		var n := b * Vector3(out2.x, out2.y, 0)
		quad(key, at + b * Vector3(a2.x, a2.y, -h), at + b * Vector3(b2.x, b2.y, -h),
			at + b * Vector3(b2.x, b2.y, h), at + b * Vector3(a2.x, a2.y, h), n, col)


## One piece of clothing on a hanger, hanging from `hook` (the top of the hanger's hook), its face
## along the hanger's basis `b` (+Z out of the front). kind: tee / long / hoodie / jacket / jeans.
func garment(kind: String, hook: Vector3, b: Basis, col: Color, trim: Color) -> void:
	var y0 := -0.09                              # the shoulder line under the hook
	var wire := Color("#9a9ea3")
	if kind == "jeans":
		# a clip hanger: the bar, two clips, the jeans folded at the waist
		cyl("metal", hook, hook + b * Vector3(0, -0.07, 0), 0.004, 0.004, wire, 5)
		box("metal", hook + b * Vector3(0, -0.075, 0), Vector3(0.36, 0.014, 0.012), wire, b)
		for x: float in [-0.14, 0.14]:
			box("plain", hook + b * Vector3(x, -0.095, 0), Vector3(0.035, 0.04, 0.03), Color("#2b2522"), b)
		var w := 0.19
		slab("fabric", hook + b * Vector3(0, -0.1, 0), PackedVector2Array([Vector2(-w, 0), Vector2(w, 0), Vector2(w + 0.012, -0.78),
			Vector2(0.035, -0.78), Vector2(0, -0.30), Vector2(-0.035, -0.78), Vector2(-w - 0.012, -0.78)]), 0.035, col, b)
		box("fabric", hook + b * Vector3(0, -0.125, 0.019), Vector3(w * 2.0, 0.05, 0.004), col.darkened(0.15), b)   # the waistband
		return
	# a wire hanger: the hook, then the triangle
	cyl("metal", hook, hook + b * Vector3(0, -0.045, 0), 0.0035, 0.0035, wire, 5)
	for s: float in [-1.0, 1.0]:
		cyl("metal", hook + b * Vector3(0, -0.045, 0), hook + b * Vector3(s * 0.21, y0 + 0.005, 0), 0.0035, 0.0035, wire, 5)
	cyl("metal", hook + b * Vector3(-0.21, y0 + 0.005, 0), hook + b * Vector3(0.21, y0 + 0.005, 0), 0.0035, 0.0035, wire, 5)
	var top := hook + b * Vector3(0, y0, 0)
	var long := kind != "tee"
	var hem := -0.72 if kind != "jacket" else -0.78
	var bw := 0.21 if kind == "tee" else 0.23
	var body := PackedVector2Array([Vector2(-0.075, 0.0), Vector2(-0.2, -0.035), Vector2(-bw, -0.2), Vector2(-bw - 0.005, hem),
		Vector2(bw + 0.005, hem), Vector2(bw, -0.2), Vector2(0.2, -0.035), Vector2(0.075, 0.0), Vector2(0, -0.055)])
	if not long:
		# short sleeves out to the sides, part of the same cut-out
		body = PackedVector2Array([Vector2(-0.075, 0.0), Vector2(-0.2, -0.035), Vector2(-0.31, -0.13), Vector2(-0.27, -0.25),
			Vector2(-0.205, -0.21), Vector2(-0.21, hem), Vector2(0.21, hem), Vector2(0.205, -0.21), Vector2(0.27, -0.25),
			Vector2(0.31, -0.13), Vector2(0.2, -0.035), Vector2(0.075, 0.0), Vector2(0, -0.055)])
	var thick := 0.03 if kind == "tee" else 0.045
	slab("fabric", top, body, thick, col, b)
	# neckline
	box("fabric", top + b * Vector3(0, -0.035, thick * 0.5 + 0.002), Vector3(0.15, 0.02, 0.004), trim, b, {})
	if long:
		# sleeves hanging down the front of the body, a little apart, with cuffs
		for s: float in [-1.0, 1.0]:
			var sb := b * Basis(Vector3.BACK, s * 0.05)
			var sl := PackedVector2Array([Vector2(-0.055, 0), Vector2(0.055, 0), Vector2(0.045, -0.56), Vector2(-0.045, -0.56)])
			var at := top + b * Vector3(s * 0.205, -0.04, thick * 0.5 + 0.014)
			slab("fabric", at, sl, 0.028, col.darkened(0.06), sb)
			box("fabric", at + sb * Vector3(0, -0.545, 0), Vector3(0.095, 0.04, 0.032), trim, sb)
		box("fabric", top + b * Vector3(0, hem + 0.025, 0), Vector3(bw * 2.0 + 0.012, 0.05, thick + 0.004), trim, b)   # waistband
	match kind:
		"hoodie":
			# the hood hangs down the back; a front pocket
			rbox("fabric", top + b * Vector3(0, -0.13, -thick * 0.5 - 0.035), Vector3(0.3, 0.26, 0.07), 0.03, col.darkened(0.04), b)
			box("fabric", top + b * Vector3(0, hem + 0.17, thick * 0.5 + 0.003), Vector3(0.26, 0.14, 0.006), col.darkened(0.08), b)
		"jacket":
			box("plain", top + b * Vector3(0, (hem - 0.06) * 0.5, thick * 0.5 + 0.003), Vector3(0.012, -hem - 0.06, 0.006), trim, b)   # zip
			for s: float in [-1.0, 1.0]:                                                     # collar
				box("fabric", top + b * Vector3(s * 0.07, -0.02, thick * 0.5 + 0.006), Vector3(0.09, 0.07, 0.01), col.darkened(0.12), b * Basis(Vector3.BACK, s * 0.5))
		"long":
			# a riding jersey: a band across the chest
			box("fabric", top + b * Vector3(0, -0.24, thick * 0.5 + 0.002), Vector3(bw * 2.0, 0.07, 0.004), trim, b)
