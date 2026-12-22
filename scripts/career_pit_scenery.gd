class_name CareerPitScenery
extends Node3D
## What's lying about in the Pit: slash piles (the limbs a logging crew left, ten years grey),
## stumps, and raspberry cane at the edges. Merged into a few meshes; piles and stumps are solid.

const PILES := 26
const STUMPS := 70
const CANES := 560
const CLEAR := 6.5                 # m from the line's centre nothing solid comes nearer than

static var _mat: StandardMaterial3D

var terrain: Terrain


static func create(t: Terrain) -> CareerPitScenery:
	var c := CareerPitScenery.new()
	c.name = "PitScenery"
	c.terrain = t
	c._build()
	return c


static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
		_mat.roughness = 0.94
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		Graphics.style_material(_mat)
		WeatherGround.register(_mat)
	return _mat


func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1979
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var end := float(CareerPit.layout()["end"]) + CareerPit.RUN_OUT
	var piles: Array = []
	var wood := TrailRocks.Geo.new()
	wood.collide = false
	var tries := 0
	while piles.size() < PILES and tries < 900:
		tries += 1
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var size := rng.randf_range(1.3, 2.6)
		var far := rng.randf_range(CLEAR + size, 46.0) * (1.0 if rng.randf() < 0.5 else 0.6)
		var p := CareerPit.at(rng.randf_range(16.0, end + 18.0), side * far)
		if far < CLEAR + size or _near(piles, p, size + 1.5) or CareerLand.road_off(p.x, p.y) < size + 1.2 or _kept(p) < size + 0.9:
			continue
		piles.append(Vector3(p.x, p.y, size))
		_pile(wood, body, rng, p, size)
	var n := 0
	tries = 0
	while n < STUMPS and tries < 900:
		tries += 1
		var p := CareerPit.at(rng.randf_range(-6.0, end + 26.0), rng.randf_range(-52.0, 52.0))
		if absf(p.x - CareerPit.X) < CLEAR or _near(piles, p, 0.8) or CareerLand.road_off(p.x, p.y) < 1.2 or _kept(p) < 0.9:
			continue
		n += 1
		_stump(wood, body, rng, p)
	_add(wood, 340.0)
	var cane := TrailRocks.Geo.new()
	cane.collide = false
	for k in CANES:
		var side := 1.0 if k % 2 == 0 else -1.0
		_cane(cane, rng, CareerPit.at(rng.randf_range(6.0, end + 24.0), side * rng.randf_range(5.0, 50.0)))
	_add(cane, 210.0)


## m to where people stand and walk down here (CareerPeople), and to the dig's dirt and water.
static func _kept(p: Vector2) -> float:
	var foot := float(CareerPit.jump("pit_stepdown")["foot"])
	var way := [CareerPit.at(foot - 70.0, -30.0), CareerPit.at(foot - 26.0, -11.0), CareerPit.at(foot + 3.0, -3.0)]
	var d := INF
	for k in way.size() - 1:
		d = minf(d, Geometry2D.get_closest_point_to_segment(p, way[k], way[k + 1]).distance_to(p))
	for q: Vector2 in [CareerPit.at(float(CareerPit.jump("pit_stepdown")["knuckle"]) + 17.0, 7.6),
			CareerPit.at(float(CareerPit.jump("pit_table")["knuckle"]) + 7.0, 5.6), Vector2(CareerLand.SEEP[0], CareerLand.SEEP[1])]:
		d = minf(d, q.distance_to(p) - 1.5)
	return d


## Not on the dig's pile, bucket and the lip's sides, nor in the seep.
static func clear_of_dig(p: Vector2) -> bool:
	var lip := float(CareerPit.jump("pit_stepdown")["lip"])
	return CareerPit.at(lip - 2.0, -4.0).distance_to(p) > 7.0 and Vector2(CareerLand.SEEP[0], CareerLand.SEEP[1]).distance_to(p) > 7.0


static func _near(piles: Array, p: Vector2, gap: float) -> bool:
	for q: Vector3 in piles:
		if Vector2(q.x, q.y).distance_to(p) < q.z + gap:
			return true
	return false


func _add(g: TrailRocks.Geo, far: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(material())
	mi.visibility_range_end = far
	add_child(mi)


func _ground(p: Vector2) -> Vector3:
	return Vector3(p.x, terrain.get_height(p.x, p.y), p.y)


## A straight tapered stick from a to b.
static func limb(g: TrailRocks.Geo, a: Vector3, b: Vector3, ra: float, rb: float, col: Color,
		end_col := Color(0, 0, 0, 0)) -> void:
	var d := (b - a).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := d.cross(u)
	var sides := 7 if ra > 0.06 else (5 if ra > 0.02 else 3)
	for k in sides:
		var n0 := u * cos(TAU * k / sides) + v * sin(TAU * k / sides)
		var n1 := u * cos(TAU * (k + 1) / sides) + v * sin(TAU * (k + 1) / sides)
		g.tri(a + n0 * ra, b + n0 * rb, b + n1 * rb, n0, n0, n1, col, col, col)
		g.tri(a + n0 * ra, b + n1 * rb, a + n1 * ra, n0, n1, n1, col, col, col)
		if end_col.a > 0.0:
			g.flat(a, a + n0 * ra, a + n1 * ra, -d, end_col, end_col, end_col)
			g.flat(b, b + n0 * rb, b + n1 * rb, d, end_col, end_col, end_col)


## Weathered wood: grey, some of it still brown, a birch now and then.
static func _bark(rng: RandomNumberGenerator) -> Color:
	var r := rng.randf()
	var c := Color(0.44, 0.41, 0.37) if r < 0.6 else (Color(0.36, 0.28, 0.21) if r < 0.88 else Color(0.74, 0.72, 0.67))
	return c.darkened(rng.randf_range(0.0, 0.28))


func _pile(g: TrailRocks.Geo, body: StaticBody3D, rng: RandomNumberGenerator, p: Vector2, size: float) -> void:
	var base := _ground(p)
	var high := size * 0.62
	var way := rng.randf() * TAU               # most of a pile lies the way the skidder pushed it
	for k in int(26 * size):
		var a := rng.randf() * TAU
		var r := size * sqrt(rng.randf()) * 0.75
		var q := p + Vector2(cos(a), sin(a)) * r
		var top := high * (1.0 - pow(r / size, 1.6))
		var c := _ground(q) + Vector3.UP * rng.randf_range(0.0, maxf(top, 0.1))
		var yaw := way + rng.randfn(0.0, 0.55)
		var d := Vector3(cos(yaw), rng.randfn(0.0, 0.2), sin(yaw)).normalized()
		var big := rng.randf() < 0.22
		var length := (rng.randf_range(1.6, 3.4) if big else rng.randf_range(0.8, 2.4)) * lerpf(0.7, 1.0, size / 2.6)
		var rad := rng.randf_range(0.08, 0.17) if big else rng.randf_range(0.012, 0.045)
		var cut := Color(0.60, 0.52, 0.40).darkened(rng.randf_range(0.0, 0.3)) if big else Color(0, 0, 0, 0)
		var col := _bark(rng)
		var a3 := c - d * length * 0.5
		var b3 := c + d * length * 0.5
		limb(g, a3, b3, rad, rad * rng.randf_range(0.5, 0.85), col, cut)
		if not big and rng.randf() < 0.5:          # a side branch
			var from := a3.lerp(b3, rng.randf_range(0.4, 0.8))
			var out := (d + Vector3(rng.randfn(0, 0.6), rng.randf_range(0.2, 0.9), rng.randfn(0, 0.6))).normalized()
			limb(g, from, from + out * length * 0.35, rad * 0.6, rad * 0.25, col)
	var pts := PackedVector3Array()
	for k in 8:
		var dir := Vector2(cos(TAU * k / 8.0), sin(TAU * k / 8.0))
		pts.append(_ground(p + dir * size * 0.85) - Vector3.UP * 0.2)
		pts.append(_ground(p + dir * size * 0.45) + Vector3.UP * high * 0.62)
	pts.append(base + Vector3.UP * high * 0.85)
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	var cs := CollisionShape3D.new()
	cs.shape = hull
	body.add_child(cs)


func _stump(g: TrailRocks.Geo, body: StaticBody3D, rng: RandomNumberGenerator, p: Vector2) -> void:
	var base := _ground(p)
	var r := rng.randf_range(0.14, 0.34)
	var h := rng.randf_range(0.25, 0.55)
	var col := _bark(rng).darkened(0.1)
	var tilt := Vector3(rng.randfn(0.0, 0.05), 1.0, rng.randfn(0.0, 0.05)) * h
	limb(g, base - Vector3.UP * 0.15, base + Vector3.UP * 0.12, r * 1.45, r * 1.08, col)
	limb(g, base + Vector3.UP * 0.1, base + tilt, r * 1.1, r, col, Color(0.55, 0.47, 0.36).darkened(rng.randf_range(0.0, 0.35)))
	var cyl := CylinderShape3D.new()
	cyl.radius = r * 1.1
	cyl.height = h
	var cs := CollisionShape3D.new()
	cs.shape = cyl
	cs.position = base + Vector3.UP * h * 0.5
	body.add_child(cs)


func _cane(g: TrailRocks.Geo, rng: RandomNumberGenerator, p: Vector2) -> void:
	for k in rng.randi_range(5, 10):
		var q := p + Vector2(rng.randfn(0.0, 0.5), rng.randfn(0.0, 0.5))
		if absf(q.x - CareerPit.X) < CareerPit.W * 0.5 + 1.2:
			continue
		var at := _ground(q)
		var lean := Vector3(rng.randfn(0.0, 0.5), 0.0, rng.randfn(0.0, 0.5))
		var h := rng.randf_range(0.7, 1.5)
		var col := Color(0.42, 0.24, 0.17).lerp(Color(0.52, 0.40, 0.27), rng.randf())
		var last := at
		for i in range(1, 5):
			var t := i / 4.0
			var nxt := at + lean * t * t * h + Vector3.UP * h * (t - 0.32 * t * t)
			limb(g, last, nxt, 0.008 * (1.2 - t * 0.7), 0.008 * (1.2 - (t + 0.25) * 0.7), col)
			last = nxt
