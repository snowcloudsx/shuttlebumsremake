class_name CareerTrees
extends Node3D
## Vermont in mud season: bare grey maples over the hills, second-growth birch round the Dunmore Cut
## and along the woods road. Built from limbs like the slash piles, a few shapes each, drawn as
## multimeshes in 64 m squares: every twig near, the branches alone further off. Trunks are solid.

const SQUARE := 64.0
const STEP := 5.6
const NEAR := 62.0
const FAR := 430.0
const YOUNG_NEAR := 40.0           # the Pit's young trees: every twig only this close (there are many)

static var _shapes := {}

var terrain: Terrain
var _bodies: Array[RID] = []
var _cyl: Array[RID] = []


static func create(t: Terrain) -> CareerTrees:
	var c := CareerTrees.new()
	c.name = "CareerTrees"
	c.terrain = t
	c._build()
	return c


func _enter_tree() -> void:
	for b in _bodies:
		PhysicsServer3D.body_set_space(b, get_world_3d().space)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for r in _bodies + _cyl:
			PhysicsServer3D.free_rid(r)


func _build() -> void:
	var t0 := Time.get_ticks_msec()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1777
	var wood := FastNoiseLite.new()
	wood.seed = 12
	wood.frequency = 0.02
	var squares := {}                  # square -> {shape key: [Transform3D]}
	var trunks: Array = []             # [Vector3, radius]
	var step := STEP * (1.35 if OS.has_feature("web") else 1.0)
	var z := -Terrain.HALF + 5.0
	while z < Terrain.HALF - 5.0:
		var x := -Terrain.HALF + 5.0
		while x < Terrain.HALF - 5.0:
			var px := x + rng.randf_range(-0.45, 0.45) * step
			var pz := z + rng.randf_range(-0.45, 0.45) * step
			var roll := rng.randf()
			var kind := rng.randf()
			var size := rng.randf()
			var yaw := rng.randf() * TAU
			var v := rng.randi() % 4
			x += step
			if roll > 0.60 + wood.get_noise_2d(px, pz) * 0.55 or not stands(px, pz) or CareerLand.in_the_way(px, pz, 0.9):
				continue
			var y := terrain.get_height(px, pz)
			if y < terrain.water_level + 1.0 or _steep(px, pz) > 1.25:
				continue
			var birchy := 0.12 + 0.62 * smoothstep(-128.0, -88.0, px) * (1.0 - smoothstep(130.0, 170.0, px))
			var birch := kind < birchy
			var s := lerpf(0.55, 1.12, size) * (0.92 if birch else 1.0)
			var key := ("b" if birch else "m") + str(v)
			var sq := Vector2i(floori(px / SQUARE), floori(pz / SQUARE))
			if not squares.has(sq):
				squares[sq] = {}
			if not squares[sq].has(key):
				squares[sq][key] = []
			var b := Basis(Vector3.UP, yaw).scaled(Vector3(s, s * lerpf(0.9, 1.12, kind), s))
			squares[sq][key].append(Transform3D(b, Vector3(px, y - 0.12, pz)))
			trunks.append([Vector3(px, y, pz), (0.10 if birch else 0.17) * s])
		z += step
	var young := {}
	_regrowth(rng, young, trunks)
	var mat := bark()
	for set_i in 2:
		var sqs: Dictionary = squares if set_i == 0 else young
		for sq: Vector2i in sqs:
			var mid := Vector3((sq.x + 0.5) * SQUARE, 0.0, (sq.y + 0.5) * SQUARE)
			mid.y = terrain.get_height(clampf(mid.x, -250.0, 250.0), clampf(mid.z, -250.0, 250.0))
			for key: String in sqs[sq]:
				var xs: Array = sqs[sq][key]
				for far: bool in [false, true]:
					add_child(_square(xs, mid, shape(key, far), mat, far, NEAR if set_i == 0 else YOUNG_NEAR))
	_trunks(trunks)
	print("career trees: %d in %d squares, %d ms" % [trunks.size(), squares.size(), Time.get_ticks_msec() - t0])


## The Pit was cut ten years ago: young birch and popple have come up thick over it, 3 to 6 m tall,
## leaving the line and the climb open, and the places people stand, the dig, the holes, and the
## way Lucas rides round the table and the step-down.
func _regrowth(rng: RandomNumberGenerator, squares: Dictionary, trunks: Array) -> void:
	var l := CareerPit.layout()
	var kick: Dictionary = (l["jumps"] as Array)[0]
	var last: Dictionary = (l["jumps"] as Array)[2]
	var lucas := [float(kick["end"]), float(last["knuckle"]) + 22.0]
	var thick := FastNoiseLite.new()
	thick.seed = 31
	thick.frequency = 0.035
	var step := 3.3 * (1.35 if OS.has_feature("web") else 1.0)
	var n := 0
	var z := CareerPit.Z0 + 20.0
	while z > CareerPit.Z0 - float(l["end"]) - 60.0:
		var x := CareerPit.X - 70.0
		while x < CareerPit.X + 70.0:
			var px := x + rng.randf_range(-0.45, 0.45) * step
			var pz := z + rng.randf_range(-0.45, 0.45) * step
			var roll := rng.randf()
			var kind := rng.randf()
			var size := rng.randf()
			var yaw := rng.randf() * TAU
			var v := rng.randi() % 4
			x += step
			var o := CareerPit._outside(px, pz)
			if o > 3.0 or roll > 0.30 + thick.get_noise_2d(px, pz) * 0.35:
				continue
			var s := CareerPit.s_of(Vector3(px, 0, pz))
			var lat := px - CareerPit.X
			var clear := 7.0 if s < float(l["end"]) + CareerPit.RUN_OUT else 5.0
			if lat > 0.0 and s > lucas[0] and s < lucas[1]:
				clear = 12.5
			if absf(lat) < clear + size * 2.0 or CareerPitScenery._kept(Vector2(px, pz)) < 4.0 \
					or CareerLand.road_off(px, pz) < 2.6 or not CareerPitScenery.clear_of_dig(Vector2(px, pz)):
				continue
			var y := terrain.get_height(px, pz)
			if y < terrain.water_level + 0.8 or _steep(px, pz) > 1.1:
				continue
			var birch := kind < 0.35                 # (some birch; most of it grey popple and maple)
			var sc := lerpf(0.34, 0.6, size * size) * (1.0 if birch else 0.8)
			var key := ("b" if birch else "m") + str(v)
			var sq := Vector2i(floori(px / SQUARE), floori(pz / SQUARE))
			if not squares.has(sq):
				squares[sq] = {}
			if not squares[sq].has(key):
				squares[sq][key] = []
			var b := Basis(Vector3.UP, yaw).scaled(Vector3(sc * 0.8, sc * lerpf(0.95, 1.15, kind), sc * 0.8))
			squares[sq][key].append(Transform3D(b, Vector3(px, y - 0.1, pz)))
			trunks.append([Vector3(px, y, pz), 0.09 * sc + 0.02])
			n += 1
		z -= step
	print("career trees: %d young ones in the Pit" % n)


func _square(xs: Array, mid: Vector3, mesh: ArrayMesh, mat: Material, far: bool, near := NEAR) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xs.size()
	for k in xs.size():
		var xf: Transform3D = xs[k]
		var tone := fposmod(xf.origin.x * 3.7 + xf.origin.z * 1.9, 1.0) * 0.28 - 0.14
		xf.origin -= mid
		mm.set_instance_transform(k, xf)
		mm.set_instance_color(k, Color(1.0 + tone, 1.0 + tone, 1.0 + tone * 0.8))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.position = mid
	var edge := near + SQUARE * 0.5 if near == NEAR else near
	if far:
		mi.visibility_range_begin = edge
		mi.visibility_range_end = FAR
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		mi.visibility_range_end = edge
	return mi


## May a maple or birch stand here? (Not in the town, the clear-cut, on a road, or on Unit Nine.)
static func stands(x: float, z: float) -> bool:
	if CareerLand.in_town(x, z) or CareerLand.road_off(x, z) < 1.7 or CareerPit._outside(x, z) < 3.0:
		return false
	return not (absf(x - CareerUnit9.X) < 7.5 and z > CareerUnit9.Z0 - 10.0 \
		and z < CareerUnit9.Z0 + float(CareerUnit9.layout()["end"]) + 34.0)


func _steep(x: float, z: float) -> float:
	return Vector2(terrain.get_height(x + 1, z) - terrain.get_height(x - 1, z),
		terrain.get_height(x, z + 1) - terrain.get_height(x, z - 1)).length() * 0.5


## Solid trunks, straight into the physics server (it'd be thousands of nodes otherwise).
func _trunks(list: Array) -> void:
	for k in 4:
		var s := PhysicsServer3D.cylinder_shape_create()
		PhysicsServer3D.shape_set_data(s, {"radius": 0.07 + k * 0.045, "height": 4.0})
		_cyl.append(s)
	var by := {}
	for t: Array in list:
		var p: Vector3 = t[0]
		var sq := Vector2i(floori(p.x / SQUARE), floori(p.z / SQUARE))
		if not by.has(sq):
			var body := PhysicsServer3D.body_create()
			PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
			PhysicsServer3D.body_set_collision_layer(body, 1)
			PhysicsServer3D.body_set_collision_mask(body, 0)
			by[sq] = body
			_bodies.append(body)
		PhysicsServer3D.body_add_shape(by[sq], _cyl[clampi(roundi((float(t[1]) - 0.07) / 0.045), 0, 3)],
			Transform3D(Basis(), p + Vector3.UP * 1.9))


static func bark() -> StandardMaterial3D:
	return CareerLandProps.flat_material(0.95, 0.2)


## A tree's mesh, standing on the origin (maple ~13 m, birch ~11 m tall): "m0".. or "b0"..
static func shape(key: String, far: bool) -> ArrayMesh:
	var id := key + ("f" if far else "n") + ("d" if CareerSeason.dry() else "")
	if not _shapes.has(id):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(key) & 0xffff
		var g := TrailRocks.Geo.new()
		g.collide = false
		if key.begins_with("b"):
			_birch(g, rng, far)
		else:
			_maple(g, rng, far)
		_shapes[id] = g.mesh(null)
	return _shapes[id]


static func _maple(g: TrailRocks.Geo, rng: RandomNumberGenerator, far: bool) -> void:
	var grey := Color(0.40, 0.375, 0.345)
	var fork := rng.randf_range(3.2, 5.0)
	var lean := Vector3(rng.randfn(0, 0.25), 0, rng.randfn(0, 0.25))
	var last := Vector3.ZERO
	for k in 3:
		var t := (k + 1) / 3.0
		var p := Vector3(lean.x * t * t, fork * t, lean.z * t * t)
		_seg(g, last, p, 0.21 - 0.05 * k / 3.0, 0.21 - 0.05 * t, grey.darkened(0.12 * (1.0 - t)), far)
		last = p
	var limbs := rng.randi_range(4, 6)
	for k in limbs:
		var a := TAU * k / limbs + rng.randf_range(-0.4, 0.4)
		var dir := Vector3(cos(a) * 0.62, 1.0, sin(a) * 0.62) if k > 0 else Vector3(0.08, 1.0, 0.05)
		_branch(g, rng, last - Vector3.UP * rng.randf_range(0.0, 0.9), dir.normalized(), rng.randf_range(6.5, 9.0), 0.115, 0, grey, far)


static func _birch(g: TrailRocks.Geo, rng: RandomNumberGenerator, far: bool) -> void:
	var white := Color(0.80, 0.785, 0.745)
	var stems := 1 + int(rng.randf() < 0.5) + int(rng.randf() < 0.25)
	for st in stems:
		var a := rng.randf() * TAU
		var lean := Vector3(cos(a), 0, sin(a)) * (rng.randf_range(0.2, 0.7) if stems == 1 else rng.randf_range(0.9, 1.9))
		var tall := rng.randf_range(9.5, 12.5) * (1.0 if st == 0 else 0.8)
		var foot := Vector3(cos(a), 0, sin(a)) * (0.0 if stems == 1 else 0.16)
		var last := foot
		var segs := 6
		for k in segs:
			var t := float(k + 1) / segs
			var p := foot + Vector3(lean.x * t * t, tall * t, lean.z * t * t)
			var r0 := 0.12 * (1.0 - float(k) / segs * 0.88)
			_seg(g, last, p, r0, 0.12 * (1.0 - t * 0.88), white.lerp(Color(0.42, 0.33, 0.28), smoothstep(0.55, 1.0, t)), far)
			for n in (4 if t < 0.75 else 0):          # the dark scars
				var u := last.lerp(p, rng.randf())
				var b := rng.randf() * TAU
				var tick := rng.randf_range(0.03, 0.10)
				if not far:
					var out := Vector3(cos(b), 0, sin(b))
					var side := Vector3(-out.z, 0, out.x) * r0 * 0.8
					var c := u + out * r0 * 1.02
					var dk := Color(0.15, 0.135, 0.12)
					g.flat(c - side, c + side, c + Vector3.UP * tick, out, dk, dk, dk)
			for n in (2 if t > 0.3 else 0):
				var b := rng.randf() * TAU
				_branch(g, rng, last.lerp(p, rng.randf()), Vector3(cos(b) * 0.75, 0.75, sin(b) * 0.75).normalized(),
					lerpf(3.2, 1.2, t), 0.028, 1, Color(0.36, 0.27, 0.235), far)
			last = p


## A tapered piece: round near, three-sided far.
static func _seg(g: TrailRocks.Geo, a: Vector3, b: Vector3, ra: float, rb: float, col: Color, far: bool) -> void:
	if not far:
		CareerPitScenery.limb(g, a, b, ra, rb, col)
		return
	var d := (b - a).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := d.cross(u)
	for k in 3:
		var n0 := u * cos(TAU * k / 3.0) + v * sin(TAU * k / 3.0)
		var n1 := u * cos(TAU * (k + 1) / 3.0) + v * sin(TAU * (k + 1) / 3.0)
		g.tri(a + n0 * ra, b + n0 * rb, b + n1 * rb, n0, n0, n1, col, col, col)
		g.tri(a + n0 * ra, b + n1 * rb, a + n1 * ra, n0, n1, n1, col, col, col)


const BUD := Color(0.50, 0.17, 0.13)

## The first buds: red, a pair and one at the tip of every twig. (No random numbers drawn: the tree
## keeps the shape it had in mud season.)
static func _buds(g: TrailRocks.Geo, a: Vector3, b: Vector3, d: Vector3) -> void:
	var u := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	for e: Array in [[1.0, 0.0], [0.45, 1.0], [0.55, -1.0]]:
		var at := a.lerp(b, float(e[0])) + u * float(e[1]) * 0.02
		var tip := at + (d + u * float(e[1]) * 0.8).normalized() * 0.062
		var w := d.cross(u) * 0.021
		var c := BUD.lightened(0.12 * absf(float(e[1])))
		g.flat(at - w, at + w, tip, u, c, c, c)
		g.flat(at - u * 0.021, at + u * 0.021, tip, w.normalized(), c, c, c)


## A branch: two or three bends, side branches off it, twigs at the ends (near only). The far one
## draws the same random numbers down to the twigs, so a tree keeps its shape when it changes.
static func _branch(g: TrailRocks.Geo, rng: RandomNumberGenerator, from: Vector3, dir: Vector3, length: float,
		r: float, depth: int, col: Color, far: bool) -> void:
	var segs := 3 if depth == 0 else 2
	var p := from
	var d := dir
	for k in segs:
		var t0 := float(k) / segs
		var t1 := float(k + 1) / segs
		var q := p + d * length / segs
		var ra := r * (1.0 - t0 * 0.75)
		var rb := r * (1.0 - t1 * 0.75)
		if far:
			if depth < 2:
				_seg(g, p, q, maxf(ra, 0.022), maxf(rb, 0.014), col, true)
			elif k == 0:                                     # (one thick twig stands for the spray of them)
				_seg(g, p, p + d * length, 0.013, 0.005, col.lightened(0.05) if not CareerSeason.dry() else col.lerp(BUD, 0.5), true)
		else:
			_seg(g, p, q, ra, rb, col, depth > 0)
			if depth == 2 and CareerSeason.dry():
				_buds(g, p, q, d)
		if depth < 2:
			for s in 2:
				var side := Vector3(rng.randfn(0, 1), rng.randf_range(0.0, 0.7), rng.randfn(0, 1)).normalized()
				_branch(g, rng, p.lerp(q, rng.randf_range(0.35, 1.0)), (d + side * 0.95).normalized(),
					length * lerpf(0.52, 0.30, t1), r * 0.42, depth + 1, col, far)
		p = q
		d = (d + Vector3(rng.randfn(0, 0.16), 0.10, rng.randfn(0, 0.16))).normalized()
