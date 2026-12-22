class_name CareerKit
extends RefCounted
## Builds career mode's buildings out of boxes, walls with openings, roofs and windows: everything
## of one material in one building is one draw. Local space: x along the street, y up (0 = the lot's
## ground), -z the front. finish() makes the meshes and the solid shapes.

const SHADER := preload("res://scripts/career_kit.gdshader")
## name -> [shader kind, wear]
const MATS := {
	"paint": [0, 0.3], "clap": [1, 0.35], "clap_old": [1, 0.75], "brick": [2, 0.3], "shingle": [3, 0.6],
	"glass": [4, 0.0], "lit": [8, 0.0], "tin": [5, 0.35], "rust": [5, 0.72], "wood": [6, 0.4], "stone": [7, 0.5],
	"in_paint": [0, 0.0], "in_wood": [6, 0.0], "in_oak": [9, 0.0], "in_stone": [7, 0.0],
}
const TRIM := Color("#d9d5ca")
const DARK := Color("#1b1f22")

static var _mats := {}

var xf := Transform3D.IDENTITY         # everything after this is placed by it
var _st := {}
var _shapes: Array = []                # [Shape3D, Transform3D]


static func material(id: String) -> ShaderMaterial:
	if not _mats.has(id):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("kind", MATS[id][0])
		m.set_shader_parameter("wear", MATS[id][1])
		m.set_shader_parameter("glow", 0.0)
		_mats[id] = m
	return _mats[id]


## The windows somebody's home behind: 0 by day .. 1 at dusk.
static func set_glow(k: float) -> void:
	material("lit").set_shader_parameter("glow", 1.9 * k)


func _tool(mat: String) -> SurfaceTool:
	if not _st.has(mat):
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[mat] = s
	return _st[mat]


## a b c d: counterclockwise seen from outside, a the lower left. uv in metres from `o`.
func quad(mat: String, col: Color, a: Vector3, b: Vector3, c: Vector3, d: Vector3, o := Vector2.ZERO) -> void:
	var s := _tool(mat)
	var u := (b - a).normalized()
	var n := (b - a).cross(d - a).normalized()
	var v := n.cross(u)
	var p := [a, b, c, d]
	var wn := (xf.basis * n).normalized()
	for i in [0, 2, 1, 0, 3, 2]:
		var q: Vector3 = p[i]
		s.set_color(col)
		s.set_normal(wn)
		s.set_uv(o + Vector2((q - a).dot(u), (q - a).dot(v)))
		s.set_uv2(Vector2(0, q.y if not mat.begins_with("in_") else -99.0))
		s.add_vertex(xf * q)


func tri(mat: String, col: Color, a: Vector3, b: Vector3, c: Vector3, o := Vector2.ZERO) -> void:
	var s := _tool(mat)
	var u := (b - a).normalized()
	var n := (b - a).cross(c - a).normalized()
	var v := n.cross(u)
	for q: Vector3 in [a, c, b]:
		s.set_color(col)
		s.set_normal((xf.basis * n).normalized())
		s.set_uv(o + Vector2((q - a).dot(u), (q - a).dot(v)))
		s.set_uv2(Vector2(0, q.y))
		s.add_vertex(xf * q)


## A box from its lowest corner `lo` to `hi` (local). faces: which sides to draw ("fblrtd").
func box(mat: String, col: Color, lo: Vector3, hi: Vector3, solid := false, faces := "fblrtd") -> void:
	var a := lo
	var b := hi
	if "f" in faces:         # -z
		quad(mat, col, Vector3(b.x, a.y, a.z), Vector3(a.x, a.y, a.z), Vector3(a.x, b.y, a.z), Vector3(b.x, b.y, a.z), Vector2(-b.x, a.y))
	if "b" in faces:         # +z
		quad(mat, col, Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z), Vector3(b.x, b.y, b.z), Vector3(a.x, b.y, b.z), Vector2(a.x, a.y))
	if "l" in faces:         # -x
		quad(mat, col, Vector3(a.x, a.y, a.z), Vector3(a.x, a.y, b.z), Vector3(a.x, b.y, b.z), Vector3(a.x, b.y, a.z), Vector2(a.z, a.y))
	if "r" in faces:         # +x
		quad(mat, col, Vector3(b.x, a.y, b.z), Vector3(b.x, a.y, a.z), Vector3(b.x, b.y, a.z), Vector3(b.x, b.y, b.z), Vector2(-b.z, a.y))
	if "t" in faces:
		quad(mat, col, Vector3(a.x, b.y, b.z), Vector3(b.x, b.y, b.z), Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, a.z), Vector2(a.x, a.z))
	if "d" in faces:
		quad(mat, col, Vector3(a.x, a.y, a.z), Vector3(b.x, a.y, a.z), Vector3(b.x, a.y, b.z), Vector3(a.x, a.y, b.z), Vector2(a.x, a.z))
	if solid:
		block(lo, hi)


## Box by its middle and size, turned by `b`.
func bar(mat: String, col: Color, at: Vector3, size: Vector3, b := Basis.IDENTITY) -> void:
	var was := xf
	xf = xf * Transform3D(b, at)
	box(mat, col, -size * 0.5, size * 0.5)
	xf = was


## A round bar from p to q.
func rod(mat: String, col: Color, p: Vector3, q: Vector3, r: float, sides := 8, r2 := -1.0) -> void:
	var d := (q - p).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
	var v := d.cross(u)
	if r2 < 0.0:
		r2 = r
	var s := _tool(mat)
	for k in sides:
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var n0 := u * cos(a0) + v * sin(a0)
		var n1 := u * cos(a1) + v * sin(a1)
		var pts := [[p + n0 * r, n0], [p + n1 * r, n1], [q + n1 * r2, n1], [q + n0 * r2, n0]]
		for i in [0, 2, 1, 0, 3, 2]:
			s.set_color(col)
			s.set_normal((xf.basis * (pts[i][1] as Vector3)).normalized())
			s.set_uv(Vector2(float(k) * 0.05, 0))
			s.set_uv2(Vector2(0, -99.0))
			s.add_vertex(xf * (pts[i][0] as Vector3))
		if r2 > 0.004:
			for e in [[q, d, n0, n1, r2], [p, -d, n1, n0, r]]:
				for w: Vector3 in [e[0], e[0] + e[3] * e[4], e[0] + e[2] * e[4]]:
					s.set_color(col)
					s.set_normal((xf.basis * (e[1] as Vector3)).normalized())
					s.set_uv(Vector2.ZERO)
					s.set_uv2(Vector2(0, -99.0))
					s.add_vertex(xf * w)


## A ring (a tyre, a rim): round `at`, facing along `axis`.
func ring(mat: String, col: Color, at: Vector3, axis: Vector3, r: float, thick: float, seg := 24, sides := 6) -> void:
	var d := axis.normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
	var v := d.cross(u)
	for k in seg:
		var a0 := TAU * k / seg
		var a1 := TAU * (k + 1) / seg
		rod(mat, col, at + (u * cos(a0) + v * sin(a0)) * r, at + (u * cos(a1) + v * sin(a1)) * r, thick, sides)


func block(lo: Vector3, hi: Vector3) -> void:
	var s := BoxShape3D.new()
	s.size = (hi - lo).abs()
	_shapes.append([s, xf * Transform3D(Basis(), (lo + hi) * 0.5)])


## A wall along x from x0 to x1 (z0..z1 thick, y0..y1 high) with holes [[x0, x1, y0, y1], ...] in
## order along x. `inner`: the material and colour of its inside face (+z), "" = the same.
func wall(mat: String, col: Color, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float,
		holes := [], inner := "", inner_col := Color.WHITE) -> void:
	var cols: Array = []
	var x := x0
	for h: Array in holes:
		if h[0] > x:
			cols.append([x, h[0], y0, y1])
		if h[2] > y0:
			cols.append([h[0], h[1], y0, h[2]])
		if h[3] < y1:
			cols.append([h[0], h[1], h[3], y1])
		x = h[1]
	if x < x1:
		cols.append([x, x1, y0, y1])
	for c: Array in cols:
		var lo := Vector3(c[0], c[2], z0)
		var hi := Vector3(c[1], c[3], z1)
		if inner == "":
			box(mat, col, lo, hi, true)
		else:
			box(mat, col, lo, hi, true, "flrtd")
			box(inner, inner_col, lo, hi, false, "b")


## A window on a wall facing -z whose face is at z: frame, sill, a cross of glazing bars, glass.
func window(x: float, y: float, w: float, h: float, z: float, lit := false, trim := TRIM, bars := Vector2i(2, 2), glass := Color("#20282c")) -> void:
	var t := 0.09
	var l := x - w * 0.5
	var r := x + w * 0.5
	box("paint", trim, Vector3(l - t, y - t, z - 0.045), Vector3(l, y + h + t, z), false, "flrtd")
	box("paint", trim, Vector3(r, y - t, z - 0.045), Vector3(r + t, y + h + t, z), false, "flrtd")
	box("paint", trim, Vector3(l, y + h, z - 0.045), Vector3(r, y + h + t, z), false, "flrtd")
	box("paint", trim, Vector3(l - t - 0.04, y - t, z - 0.09), Vector3(r + t + 0.04, y, z), false, "flrtd")
	quad("lit" if lit else "glass", Color("#c98d45") if lit else glass,
		Vector3(r, y, z - 0.008), Vector3(l, y, z - 0.008), Vector3(l, y + h, z - 0.008), Vector3(r, y + h, z - 0.008))
	for k in range(1, bars.x):
		var bx := lerpf(l, r, float(k) / bars.x)
		box("paint", trim, Vector3(bx - 0.018, y, z - 0.03), Vector3(bx + 0.018, y + h, z - 0.01), false, "flr")
	for k in range(1, bars.y):
		var by := lerpf(y, y + h, float(k) / bars.y)
		box("paint", trim, Vector3(l, by - 0.022, z - 0.032), Vector3(r, by + 0.022, z - 0.01), false, "ftd")


func door(x: float, y: float, w: float, h: float, z: float, col: Color, trim := TRIM, glass := true) -> void:
	var l := x - w * 0.5
	var r := x + w * 0.5
	box("paint", trim, Vector3(l - 0.11, y, z - 0.05), Vector3(l, y + h + 0.11, z), false, "flrt")
	box("paint", trim, Vector3(r, y, z - 0.05), Vector3(r + 0.11, y + h + 0.11, z), false, "flrt")
	box("paint", trim, Vector3(l, y + h, z - 0.05), Vector3(r, y + h + 0.11, z), false, "ftd")
	box("paint", col, Vector3(l, y, z - 0.03), Vector3(r, y + h, z), false, "f")
	if glass:
		quad("glass", Color("#20282c"), Vector3(r - 0.14, y + h * 0.5, z - 0.036), Vector3(l + 0.14, y + h * 0.5, z - 0.036),
			Vector3(l + 0.14, y + h - 0.16, z - 0.036), Vector3(r - 0.14, y + h - 0.16, z - 0.036))
	for k in 2:
		var px := lerpf(l + 0.12, r - 0.12, k * 0.5) + 0.02
		box("paint", col.darkened(0.18), Vector3(px, y + 0.18, z - 0.036), Vector3(px + (w - 0.32) * 0.5, y + h * 0.44, z - 0.03), false, "f")
	bar("paint", Color("#8b7a4c"), Vector3(r - 0.09, y + 1.0, z - 0.075), Vector3(0.05, 0.05, 0.07))


## A gable roof over x0..x1, z0..z1 from y up to y + rise; the ridge runs along x, or along z.
func gable(col: Color, x0: float, x1: float, z0: float, z1: float, y: float, rise: float, along_z := false,
		over := 0.45, wall_mat := "clap", wall_col := Color.WHITE, trim := TRIM, roof := "shingle") -> void:
	var was := xf
	if along_z:                       # turn it a quarter: its x is our z
		xf = xf * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3((x0 + x1) * 0.5, 0, (z0 + z1) * 0.5))
		var w := x1 - x0
		var d := z1 - z0
		x0 = -d * 0.5
		x1 = d * 0.5
		z0 = -w * 0.5
		z1 = w * 0.5
	var zm := (z0 + z1) * 0.5
	var run := (z1 - z0) * 0.5
	var drop := rise / run * over
	var top := y + rise + 0.10
	var a := x0 - over
	var b := x1 + over
	# the two slopes, their undersides, the edge boards, the ends' triangles
	quad(roof, col, Vector3(b, y - drop + 0.10, z0 - over), Vector3(a, y - drop + 0.10, z0 - over), Vector3(a, top, zm), Vector3(b, top, zm))
	quad(roof, col, Vector3(a, y - drop + 0.10, z1 + over), Vector3(b, y - drop + 0.10, z1 + over), Vector3(b, top, zm), Vector3(a, top, zm))
	quad("paint", trim.darkened(0.25), Vector3(a, y - drop - 0.06, z0 - over), Vector3(b, y - drop - 0.06, z0 - over), Vector3(b, top - 0.16, zm), Vector3(a, top - 0.16, zm))
	quad("paint", trim.darkened(0.25), Vector3(b, y - drop - 0.06, z1 + over), Vector3(a, y - drop - 0.06, z1 + over), Vector3(a, top - 0.16, zm), Vector3(b, top - 0.16, zm))
	for s: float in [-1.0, 1.0]:
		var ze := zm + s * (run + over)
		var e0 := Vector3(a, y - drop - 0.06, ze)
		var e1 := Vector3(b, y - drop - 0.06, ze)
		var up := Vector3(0, 0.16, 0)
		if s < 0.0:
			quad("paint", trim, e1, e0, e0 + up, e1 + up)
		else:
			quad("paint", trim, e0, e1, e1 + up, e0 + up)
		for ex: float in [a, b]:
			var p := Vector3(ex, y - drop - 0.06, ze)
			var q := Vector3(ex, top - 0.16, zm)
			if (s < 0.0) == (ex == a):
				quad("paint", trim, p, q, q + up, p + up)
			else:
				quad("paint", trim, q, p, p + up, q + up)
	tri(wall_mat, wall_col, Vector3(x0, y, z0), Vector3(x0, y, z1), Vector3(x0, y + rise, zm), Vector2(0, y))
	tri(wall_mat, wall_col, Vector3(x1, y, z1), Vector3(x1, y, z0), Vector3(x1, y + rise, zm), Vector2(0, y))
	xf = was


func chimney(x: float, z: float, y0: float, y1: float, col := Color("#7a4034")) -> void:
	box("brick", col, Vector3(x - 0.38, y0, z - 0.3), Vector3(x + 0.38, y1, z + 0.3), false, "fblr")
	box("stone", Color("#77726a"), Vector3(x - 0.45, y1, z - 0.37), Vector3(x + 0.45, y1 + 0.12, z + 0.37))
	rod("paint", Color("#4a2c22"), Vector3(x, y1 + 0.1, z), Vector3(x, y1 + 0.5, z), 0.12, 8, 0.1)


## Everything built so far as one mesh and one body under `to`.
func finish(to: Node3D, id: String, at := Transform3D.IDENTITY, far := 0.0) -> Node3D:
	var root := Node3D.new()
	root.name = id
	root.transform = at
	to.add_child(root)
	var mesh := ArrayMesh.new()
	for m: String in _st:
		(_st[m] as SurfaceTool).index()
		(_st[m] as SurfaceTool).commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(m))
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	mi.visibility_range_end = far
	root.add_child(mi)
	if not _shapes.is_empty():
		var body := StaticBody3D.new()
		body.name = "Body"
		body.collision_layer = 1
		root.add_child(body)
		for s: Array in _shapes:
			var cs := CollisionShape3D.new()
			cs.shape = s[0]
			cs.transform = s[1]
			body.add_child(cs)
	_st = {}
	_shapes = []
	xf = Transform3D.IDENTITY
	return root
