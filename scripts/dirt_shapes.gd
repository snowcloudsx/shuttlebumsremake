class_name DirtShapes
extends RefCounted
## Built dirt features (kickers and landings) as their own meshes with trimesh collision.
## The terrain heightfield is 1 m per cell, so it can only make round humps; a real jump needs a
## circular-arc transition that ends in a sharp lip, steep packed sides and a steep back.
##
## Profiles are lists of Vector3(x along the run, height above ground, smooth group). They are
## lofted along a straight run that follows the ground under its centre line.
##   make_kicker(terrain, lip, forward, height, angle_deg, width, deck) -> StaticBody3D
##   make_landing(terrain, knuckle, forward, height, angle_deg, width, deck) -> StaticBody3D
## lip / knuckle: ground point under the lip edge / landing knuckle. forward: direction of travel.

const SIDE_ANGLE := 52.0      # packed side walls and backs (deg)
const BACK_ANGLE := 55.0
const SKIRT := 0.30           # sides and ends tuck this far under the ground
const DIRT := Color(0.66, 0.50, 0.38)
const DIRT_SIDE := Color(0.53, 0.40, 0.29)

static var _mat: StandardMaterial3D


## Run-in length a kicker of this height and lip angle needs (circular transition).
static func kicker_length(height: float, angle_deg: float) -> float:
	var t := deg_to_rad(clampf(angle_deg, 8.0, 70.0))
	return height / (1.0 - cos(t)) * sin(t)


static func kicker_profile(height: float, angle_deg: float, deck: float) -> PackedVector3Array:
	var t := deg_to_rad(clampf(angle_deg, 8.0, 70.0))
	var r := height / (1.0 - cos(t))
	var length := r * sin(t)
	var p := PackedVector3Array()
	var n := maxi(8, ceili(length / 0.2))
	for i in n + 1:
		var a := t * i / n
		p.append(Vector3(r * sin(a), r * (1.0 - cos(a)), 0))
	if deck > 0.05:
		p.append(Vector3(length + deck, height, 1))
	var end := length + maxf(deck, 0.0)
	p.append(Vector3(end + height / tan(deg_to_rad(BACK_ANGLE)), -0.05, 2))
	p[0].y = -0.05
	return p


## x = 0 is the start of the steep back; the knuckle sits at back + deck.
static func landing_profile(height: float, angle_deg: float, deck: float) -> PackedVector3Array:
	var a := deg_to_rad(clampf(angle_deg, 10.0, 55.0))
	var p := PackedVector3Array()
	var back := height / tan(deg_to_rad(BACK_ANGLE))
	p.append(Vector3(0, -0.05, 0))
	p.append(Vector3(back, height, 1))
	var x0 := back + maxf(deck, 0.3)
	p.append(Vector3(x0, height, 1))
	# rounded knuckle, straight slope, then a long transition back to the ground
	var rk := clampf(height * 0.9, 1.0, 3.5)
	var rb := clampf(height * 2.2, 2.5, 9.0)
	var drop_k := rk * (1.0 - cos(a))
	var drop_b := rb * (1.0 - cos(a))
	var s := minf(1.0, height / maxf(drop_k + drop_b, 0.01))
	rk *= s
	rb *= s
	drop_k *= s
	drop_b *= s
	for i in range(1, 7):
		var f := a * i / 6.0
		p.append(Vector3(x0 + rk * sin(f), height - rk * (1.0 - cos(f)), 1))
	var xk := x0 + rk * sin(a)
	var yk := height - drop_k
	var xs := xk + (yk - drop_b) / tan(a)
	var xc := xs + rb * sin(a)
	for i in range(0, 9):
		var f := a * (1.0 - i / 8.0)
		p.append(Vector3(xc - rb * sin(f), rb * (1.0 - cos(f)), 1))
	p[-1].y = -0.05
	return p


## Riding line over a profile (world points), for the editor preview and flight prediction.
static func profile_line(terrain: Terrain, start: Vector3, forward: Vector3, prof: PackedVector3Array) -> PackedVector3Array:
	var f := Vector3(forward.x, 0, forward.z).normalized()
	var line := PackedVector3Array()
	for p in prof:
		var c := start + f * p.x
		line.append(Vector3(c.x, _ground(terrain, c) + maxf(p.y, 0.0), c.z))
	return line


## Editor items ({"kind": "dirt", ...}) -> body. Kickers are placed by their lip, landings by the knuckle.
static func from_item(terrain: Terrain, item: Dictionary) -> StaticBody3D:
	if item.get("role", "kicker") == "landing":
		return make_landing(terrain, item["point"], item["forward"], item["height"], item["angle"], item["width"],
			item.get("deck", 1.5))
	return make_kicker(terrain, item["point"], item["forward"], item["height"], item["angle"], item["width"],
		item.get("deck", 0.0))


## Ground-level start of an item's profile and the profile itself.
static func item_line(terrain: Terrain, item: Dictionary) -> PackedVector3Array:
	var f: Vector3 = item["forward"]
	f = Vector3(f.x, 0, f.z).normalized()
	var prof: PackedVector3Array
	var start: Vector3
	if item.get("role", "kicker") == "landing":
		prof = landing_profile(item["height"], item["angle"], item.get("deck", 1.5))
		start = (item["point"] as Vector3) - f * prof[2].x
	else:
		prof = kicker_profile(item["height"], item["angle"], item.get("deck", 0.0))
		start = (item["point"] as Vector3) - f * kicker_length(item["height"], item["angle"])
	return profile_line(terrain, start, f, prof)


static func make_kicker(terrain: Terrain, lip: Vector3, forward: Vector3, height: float, angle_deg: float,
		width: float, deck := 0.0) -> StaticBody3D:
	var f := Vector3(forward.x, 0, forward.z).normalized()
	var start := lip - f * kicker_length(height, angle_deg)
	return _loft(terrain, start, f, kicker_profile(height, angle_deg, deck), width)


static func make_landing(terrain: Terrain, knuckle: Vector3, forward: Vector3, height: float, angle_deg: float,
		width: float, deck := 1.5) -> StaticBody3D:
	var f := Vector3(forward.x, 0, forward.z).normalized()
	var prof := landing_profile(height, angle_deg, deck)
	var start := knuckle - f * prof[2].x
	return _loft(terrain, start, f, prof, width)


static func _loft(terrain: Terrain, start: Vector3, f: Vector3, prof: PackedVector3Array, width: float) -> StaticBody3D:
	var right := f.cross(Vector3.UP).normalized()
	var hw := width * 0.5
	var side_run := 1.0 / tan(deg_to_rad(SIDE_ANGLE))
	# per station: left base, left top, right top, right base
	var rings: Array[PackedVector3Array] = []
	for p in prof:
		var c := start + f * p.x
		var g := _ground(terrain, c)
		var top_y := g + p.y
		var spread := hw + maxf(p.y, 0.0) * side_run + SKIRT
		var lt := c - right * hw
		var rt := c + right * hw
		var lb := c - right * spread
		var rb := c + right * spread
		rings.append(PackedVector3Array([
			Vector3(lb.x, _ground(terrain, lb) - SKIRT, lb.z), Vector3(lt.x, top_y, lt.z),
			Vector3(rt.x, top_y, rt.z), Vector3(rb.x, _ground(terrain, rb) - SKIRT, rb.z)]))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	for i in range(1, rings.size()):
		var a := rings[i - 1]
		var b := rings[i]
		var group := int(prof[i].z)
		var shade := 0.86 + 0.03 * sin(i * 2.7)
		# riding surface (smooth inside a group, creased where the group changes, e.g. the lip)
		st.set_smooth_group(group + 1)
		_quad(st, faces, a[1], a[2], b[2], b[1], Vector3.UP, DIRT * shade)
		# side walls
		st.set_smooth_group(100)
		_quad(st, faces, a[0], a[1], b[1], b[0], -right + Vector3.UP * 0.3, DIRT_SIDE * shade)
		st.set_smooth_group(101)
		_quad(st, faces, a[2], a[3], b[3], b[2], right + Vector3.UP * 0.3, DIRT_SIDE * shade)
	st.generate_normals()
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 0.95
	st.set_material(_mat)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	body.add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	return body


static func _ground(terrain: Terrain, p: Vector3) -> float:
	return terrain.get_height(p.x, p.z) if terrain else p.y


## Two triangles a-b-c, a-c-d wound so the face points along `out` (Godot: clockwise = front).
static func _quad(st: SurfaceTool, faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		out: Vector3, col: Color) -> void:
	var tris := [[a, b, c], [a, c, d]]
	for t: Array in tris:
		var p0: Vector3 = t[0]
		var p1: Vector3 = t[1]
		var p2: Vector3 = t[2]
		if (p1 - p0).cross(p2 - p0).dot(out) > 0.0:
			var tmp := p1
			p1 = p2
			p2 = tmp
		for v: Vector3 in [p0, p1, p2]:
			st.set_color(col)
			st.add_vertex(v)
			faces.append(v)
