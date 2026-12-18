class_name HouseKit
extends RefCounted
## Mesh + collision builder for the house (house.gd): boxes, rounded boxes (cushions), cylinders and
## balls, one surface per material key with vertex colours. Everything goes through `xf`, so a piece
## of furniture is written in its own space (front toward -Z) and placed by setting it.
## solid() / solid_cyl() add plain collision shapes: what you bump into is always a simple, smooth
## shape, never the detailed mesh.

var xf := Transform3D()
var surf := {}                       # material key -> {v, n, c}
var solids: Array = []               # [Shape3D, Transform3D]


func _s(key: String) -> Dictionary:
	if not surf.has(key):
		surf[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray()}
	return surf[key]


## Clockwise seen from outside (Godot's front face), whichever way it was given.
func tri(key: String, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
	if (b - a).cross(c - a).length_squared() < 1e-12:
		return
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		var t := b; b = c; c = t
		t = nb; nb = nc; nc = t
	var d: Dictionary = _s(key)          # (appended through the dictionary: a typed local would be a copy)
	d["v"].append_array([xf * a, xf * b, xf * c])
	d["n"].append_array([xf.basis * na, xf.basis * nb, xf.basis * nc])
	d["c"].append_array([col, col, col])


func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, col: Color) -> void:
	tri(key, a, b, c, out, out, out, col)
	tri(key, a, c, d, out, out, out, col)


const FACES := [[4, 5, 6, 7, Vector3.UP], [0, 1, 2, 3, Vector3.DOWN], [0, 1, 5, 4, Vector3.FORWARD],
	[1, 2, 6, 5, Vector3.RIGHT], [2, 3, 7, 6, Vector3.BACK], [3, 0, 4, 7, Vector3.LEFT]]


## cols: {face normal: [material, colour]} for sides that differ (a wall: paint inside, boards outside).
func box(key: String, at: Vector3, size: Vector3, col: Color, b := Basis(), cols := {}) -> void:
	var h := size * 0.5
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


## A box with rounded edges and corners (cushions, mattresses, sofa arms).
func rbox(key: String, at: Vector3, size: Vector3, r: float, col: Color, b := Basis(), seg := 2) -> void:
	r = minf(r, minf(size.x, minf(size.y, size.z)) * 0.499)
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


## Round bar, leg, lampshade, cone: a -> b, radius r0 -> r1.
func cyl(key: String, a: Vector3, b: Vector3, r0: float, r1: float, col: Color, sides := 14, caps := true) -> void:
	var bs := U.basis_from_y(b - a)
	var slope := (r0 - r1) / maxf(a.distance_to(b), 0.001)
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


func mesh(mats: Dictionary) -> ArrayMesh:
	var m := ArrayMesh.new()
	for key: String in surf:
		var d: Dictionary = surf[key]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = d["v"]
		arr[Mesh.ARRAY_NORMAL] = d["n"]
		arr[Mesh.ARRAY_COLOR] = d["c"]
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(m.get_surface_count() - 1, mats[key])
	return m
