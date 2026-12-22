class_name CareerLandProps
extends Node3D
## What stands on career mode's land (career_land.gd) that isn't a building or a tree: the asphalt and
## sidewalks, the slush, the stone wall, the farm gate and its sign, the brook, the seep, Unit Nine's
## stump with the painted 9, the bar end in the berm. Positions: CareerMap.

var terrain: Terrain
var floor_y := 0.0
var _rng := RandomNumberGenerator.new()
var _body: StaticBody3D
var _rock: StaticBody3D


static func create(t: Terrain) -> CareerLandProps:
	var c := CareerLandProps.new()
	c.name = "CareerLandProps"
	c.terrain = t
	c.floor_y = Terrain.career_floor
	c._build()
	return c


func _build() -> void:
	_rng.seed = 802
	_body = _static()
	_rock = _static()
	_rock.set_meta("surface", "rock")
	_asphalt()
	_sidewalks()
	_slush()
	_stone_wall()
	_gate()
	_water()
	_big_stump()
	_bar_end()
	_woods_floor()


func _static() -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	add_child(b)
	return b


func _solid(shape: Shape3D, xf: Transform3D, rock := false) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	(_rock if rock else _body).add_child(cs)


func _mesh(g: TrailRocks.Geo, mat: Material, far := 0.0, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(mat)
	mi.visibility_range_end = far
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


static func _geo() -> TrailRocks.Geo:
	var g := TrailRocks.Geo.new()
	g.collide = false
	return g


static func flat_material(rough: float, spec := 0.3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic_specular = spec
	return m


static func _noise_normal(freq: float, strength: float) -> NoiseTexture2D:
	var nt := NoiseTexture2D.new()
	nt.seamless = true
	nt.width = 256
	nt.height = 256
	nt.as_normal_map = true
	nt.bump_strength = strength
	var fn := FastNoiseLite.new()
	fn.frequency = freq
	fn.fractal_octaves = 3
	nt.noise = fn
	return nt


func _ground(x: float, z: float, up := 0.0) -> Vector3:
	return Vector3(x, terrain.get_height(x, z) + up, z)


# ------------------------------------------------------------------ the street

static func street_half(z: float) -> float:
	if z > 0.0:
		return CareerMap.ROAD_HALF
	return lerpf(CareerMap.STREET_HALF, CareerMap.ROAD_HALF, smoothstep(CareerMap.SHOPS_END - 4.0, CareerMap.SHOPS_END + 14.0, z))


## [point, right] along the road, a step about every metre.
func _road_frames() -> Array:
	var pts := CareerMap.line(CareerMap.ROAD)
	var out: Array = []
	for k in pts.size():
		var a := pts[maxi(k - 2, 0)]
		var b := pts[mini(k + 2, pts.size() - 1)]
		var f := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
		out.append([Vector3(pts[k].x, pts[k].y + floor_y, pts[k].z), Vector3(-f.z, 0.0, f.x)])
	return out


## Patched, frost-heaved asphalt: grey, darker in the wheel tracks, mud at the edges, a double yellow
## line worn thin. Main Street has parking lines and one crosswalk, by Evan's.
func _asphalt() -> void:
	var fr := _road_frames()
	var g := _geo()
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 0.09
	n.fractal_octaves = 3
	var cols := [-1.0, -0.94, -0.7, -0.45, -0.2, 0.0, 0.2, 0.45, 0.7, 0.94, 1.0]
	var rows: Array = []
	for f: Array in fr:
		var p: Vector3 = f[0]
		var r: Vector3 = f[1]
		var w := street_half(p.z)
		var row: Array = []
		for c: float in cols:
			var q := p + r * (c * w)
			q.y = maxf(terrain.get_height(q.x, q.z), p.y - 0.05) + 0.035 - 0.05 * maxf(absf(c) - 0.94, 0.0) / 0.06
			var v := n.get_noise_2d(q.x * 2.0, q.z * 0.8)
			var track := exp(-pow((absf(c) - 0.45) / 0.16, 2.0))
			var col := Color(0.30, 0.295, 0.29).lerp(Color(0.20, 0.195, 0.19), clampf(0.35 + v * 0.9 + track * 0.35, 0.0, 1.0))
			if absf(c) > 0.9:
				col = col.lerp(Color(0.27, 0.215, 0.16), 0.75)
			row.append([q, col])
		rows.append(row)
	for k in rows.size() - 1:
		for i in cols.size() - 1:
			_quad(g, rows[k][i], rows[k][i + 1], rows[k + 1][i + 1], rows[k + 1][i])
	var m := flat_material(0.72, 0.4)
	m.normal_enabled = true
	m.normal_texture = _noise_normal(0.12, 3.0)
	m.normal_scale = 0.5
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.9
	WeatherGround.register(m)
	_mesh(g, m, 0.0, false)
	# paint
	var pg := _geo()
	var yellow := Color(0.62, 0.50, 0.20)
	var white := Color(0.62, 0.61, 0.58)
	for k in fr.size() - 1:
		var wear := n.get_noise_2d(k * 3.0, 77.0)
		if wear > 0.22:
			continue
		for s: float in [-0.13, 0.13]:
			_paint(pg, fr[k][0] + fr[k][1] * s, fr[k + 1][0] + fr[k + 1][1] * s, 0.05,
				yellow.lerp(Color(0.33, 0.31, 0.27), clampf(0.35 + wear * 2.0, 0.0, 0.85)))
	for side: float in [-1.0, 1.0]:                  # parking stalls, along the kerb
		var z := -183.0
		while z < -138.0:
			if absf(z + 152.0) > 3.6:
				var a := Vector3(CareerMap.STREET_X + side * 4.4, floor_y + CareerMap.road_y(z), z)
				_paint(pg, a, a - Vector3(side * 2.1, 0, 0), 0.05, white.darkened(_rng.randf_range(0.0, 0.35)))
			z += 6.2
	for k in 8:
		var a := Vector3(CareerMap.STREET_X - 3.85 + k * 1.1, floor_y + CareerMap.road_y(-153.4), -153.4)
		_paint(pg, a, a + Vector3(0, 0, 2.6), 0.22, white.darkened(_rng.randf_range(0.0, 0.4)))
	_mesh(pg, flat_material(0.8), 160.0, false)


## Four [point, colour] corners, facing up.
static func _quad(g: TrailRocks.Geo, a: Array, b: Array, c: Array, d: Array) -> void:
	g.flat(a[0], b[0], c[0], Vector3.UP, a[1], b[1], c[1])
	g.flat(a[0], c[0], d[0], Vector3.UP, a[1], c[1], d[1])


func _paint(g: TrailRocks.Geo, a: Vector3, b: Vector3, half: float, col: Color) -> void:
	var f := (b - a).normalized()
	var r := Vector3(-f.z, 0, f.x) * half
	var up := Vector3.UP * 0.047
	_quad(g, [a - r + up, col], [a + r + up, col], [b + r + up, col], [b - r + up, col])


## Concrete sidewalks along the shops, a kerb high (0.12 m), in slabs that have shifted a little.
func _sidewalks() -> void:
	var g := _geo()
	var hs := CareerMap.STREET_HALF
	var half := CareerMap.WALK_W * 0.5
	for side: float in [-1.0, 1.0]:
		var z: float = CareerMap.TOWN_Z[0] + 18.0
		while z < CareerMap.SHOPS_END:
			var y0 := floor_y + CareerMap.road_y(z)
			var y1 := floor_y + CareerMap.road_y(z + 1.5)
			for part: Array in [[0.0, 0.16], [0.17, half], [half + 0.015, CareerMap.WALK_W]]:
				var kerb := float(part[0]) == 0.0
				var tone := _rng.randf_range(-0.05, 0.04)
				var col := (Color(0.55, 0.54, 0.52) if kerb else Color(0.50, 0.485, 0.45)) + Color(tone, tone, tone, 0.0)
				var up := 0.12 + _rng.randf_range(-0.004, 0.004)
				var xa := CareerMap.STREET_X + side * (hs + float(part[0]))
				var xb := CareerMap.STREET_X + side * (hs + float(part[1]))
				var za := z + 0.008
				var zb := z + 1.492
				var q := [Vector3(xa, y0 + up, za), Vector3(xb, y0 + up, za), Vector3(xb, y1 + up, zb), Vector3(xa, y1 + up, zb)]
				_quad(g, [q[0], col], [q[1], col], [q[2], col], [q[3], col])
				if kerb:
					var dn := Vector3.DOWN * 0.3
					var kc := col.darkened(0.25)
					g.flat(q[0], q[3], q[3] + dn, Vector3(-side, 0, 0), kc, kc, kc)
					g.flat(q[0], q[3] + dn, q[0] + dn, Vector3(-side, 0, 0), kc, kc, kc)
			z += 1.5
		# what you ride on: long flat boxes, tilted with the street
		z = CareerMap.TOWN_Z[0] + 18.0
		while z < CareerMap.SHOPS_END:
			var a := Vector3(CareerMap.STREET_X + side * (hs + half), floor_y + CareerMap.road_y(z), z)
			var b := Vector3(a.x, floor_y + CareerMap.road_y(z + 9.0), z + 9.0)
			var box := BoxShape3D.new()
			box.size = Vector3(CareerMap.WALK_W, 0.4, 9.0)
			var tilt := Basis(Vector3.RIGHT, -atan2(b.y - a.y, 9.0))
			_solid(box, Transform3D(tilt, (a + b) * 0.5 + Vector3.UP * (0.12 - 0.2)))
			# the kerb's edge is a short ramp underneath, so feet and tyres get up it
			var ramp := BoxShape3D.new()
			ramp.size = Vector3(0.36, 0.06, 9.0)
			var edge := (a + b) * 0.5 - Vector3(side * (half + 0.14), 0, 0)
			_solid(ramp, Transform3D(tilt * Basis(Vector3.BACK, side * 0.40), edge + Vector3.UP * 0.035))
			z += 9.0
	_mesh(g, flat_material(0.9), 260.0)


## Brown slush: what's left of the winter, ploughed to the shoulders and rotting.
func _slush() -> void:
	var g := _geo()
	var n := FastNoiseLite.new()
	n.seed = 31
	n.frequency = 0.035
	n.fractal_octaves = 3
	var fr := _road_frames()
	for side: float in [-1.0, 1.0]:
		var last: Array = []
		for k in fr.size():
			var p: Vector3 = fr[k][0]
			var r: Vector3 = (fr[k][1] as Vector3) * side
			var town: bool = p.z > CareerMap.TOWN_Z[0] + 16.0 and p.z < CareerMap.SHOPS_END + 1.0
			var amt := n.get_noise_2d(k, side * 60.0) + (0.0 if town else 0.16)
			if amt < 0.02:
				last = []
				continue
			var wide := clampf(amt * 3.2, 0.2, 1.0) * (0.55 if town else 1.25)
			var high := clampf(amt * 0.8, 0.04, 0.17) * (0.6 if town else 1.0) * _rng.randf_range(0.8, 1.2)
			var at := street_half(p.z) - (wide * 1.05 if town else 0.45)
			var row: Array = []
			for c: Array in [[0.0, -0.02], [0.2, 0.55], [0.5, 1.0], [0.8, 0.6], [1.0, -0.05]]:
				var q := p + r * (at + wide * (float(c[0]) + _rng.randf_range(-0.05, 0.05)))
				q.y = terrain.get_height(q.x, q.z) + 0.03 + high * float(c[1])
				var dirty := clampf(0.55 - float(c[1]) * 0.35 + _rng.randf_range(-0.15, 0.2), 0.0, 1.0)
				row.append([q, Color(0.47, 0.42, 0.36).lerp(Color(0.24, 0.19, 0.14), dirty)])
			if not last.is_empty():
				for i in 4:
					_quad(g, last[i], last[i + 1], row[i + 1], row[i])
			last = row
	_mesh(g, slush_material(), 200.0, false)


static func slush_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = SLUSH
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


## Grey ice under sand and road mud, its edges eaten away.
const SLUSH := """shader_type spatial;
varying vec3 w;
float h2(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float ns(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1.0, 0.0)), f.x), mix(h2(i + vec2(0.0, 1.0)), h2(i + vec2(1.0, 1.0)), f.x), f.y); }
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float a = ns(w.xz * 2.1) * 0.5 + ns(w.xz * 6.3) * 0.3 + ns(w.xz * 23.0) * 0.2;
	float edge = 1.0 - smoothstep(0.25, 0.45, COLOR.r);
	if (a < 0.30 + edge * 0.22) { discard; }
	float grit = ns(w.xz * 61.0);
	vec3 ice = vec3(0.30, 0.28, 0.255);
	vec3 mud = vec3(0.095, 0.068, 0.046);
	vec3 c = mix(mud, ice, smoothstep(0.42, 0.72, a) * (0.35 + 0.65 * smoothstep(0.25, 0.45, COLOR.r)));
	ALBEDO = c * (0.75 + 0.4 * grit);
	ROUGHNESS = mix(0.35, 0.8, a);
	SPECULAR = 0.45;
	vec2 g = vec2(ns(w.xz * 6.3 + vec2(0.06, 0.0)) - ns(w.xz * 6.3), ns(w.xz * 6.3 + vec2(0.0, 0.06)) - ns(w.xz * 6.3));
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(-g.x * 5.0, 0.0, -g.y * 5.0, 0.0)).xyz);
}"""


# ------------------------------------------------------------------ the woods road

const WALL := [[-101.0, 191.5], [-84.0, 187.0], [-70.0, 181.0], [-62.0, 166.0], [-66.0, 146.0], [-78.0, 126.0],
	[-84.0, 104.0], [-80.0, 80.0]]

## A field wall from when all this was pasture: it follows the woods road a little way, then runs off
## into the trees.
func _stone_wall() -> void:
	var c := Curve2D.new()
	c.bake_interval = 0.5
	for k in WALL.size():
		var a := Vector2(WALL[maxi(k - 1, 0)][0], WALL[maxi(k - 1, 0)][1])
		var b := Vector2(WALL[mini(k + 1, WALL.size() - 1)][0], WALL[mini(k + 1, WALL.size() - 1)][1])
		c.add_point(Vector2(WALL[k][0], WALL[k][1]), (a - b) / 6.0, (b - a) / 6.0)
	var g := _geo()
	var pts := c.get_baked_points()
	for k in range(0, pts.size() - 1):
		var p := pts[k]
		var f := (pts[k + 1] - p).normalized()
		var side := Vector2(-f.y, f.x)
		var fallen := smoothstep(0.86, 0.98, _rng.randf())
		for layer in 4:
			if layer == 3 and _rng.randf() < 0.45 + fallen:
				continue
			for s: float in [-1.0, 1.0]:
				var q := p + side * s * (0.24 - layer * 0.035 + _rng.randf_range(-0.05, 0.05)) + f * _rng.randf_range(-0.12, 0.12)
				var size := Vector3(_rng.randf_range(0.34, 0.68), _rng.randf_range(0.14, 0.26), _rng.randf_range(0.26, 0.46))
				if fallen > 0.5:
					q += side * s * _rng.randf_range(0.1, 0.7)
				stone(g, _rng, _ground(q.x, q.y, (0.05 + layer * 0.21) * (1.0 - fallen * 0.7)), size,
					atan2(-f.y, f.x) + _rng.randf_range(-0.35, 0.35))
		if k % 4 == 0 and k + 4 < pts.size():
			var a3 := _ground(p.x, p.y)
			var b3 := _ground(pts[k + 4].x, pts[k + 4].y)
			var box := BoxShape3D.new()
			box.size = Vector3(0.7, 1.1, a3.distance_to(b3) + 0.1)
			_solid(box, Transform3D(Basis.looking_at(b3 - a3), (a3 + b3) * 0.5 + Vector3.UP * 0.22), true)
	_mesh(g, CareerPitScenery.material(), 260.0)


## One fieldstone: a box with its corners knocked about, granite with some lichen.
static func stone(g: TrailRocks.Geo, rng: RandomNumberGenerator, at: Vector3, size: Vector3, yaw: float, moss := 0.0) -> void:
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, rng.randfn(0.0, 0.10)) * Basis(Vector3.BACK, rng.randfn(0.0, 0.10))
	var p: Array[Vector3] = []
	for c: Vector3 in [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, -1, 1), Vector3(-1, -1, 1),
			Vector3(-1, 1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]:
		var k := c * size * 0.5
		p.append(at + b * Vector3(k.x * rng.randf_range(0.66, 1.05), k.y * rng.randf_range(0.75, 1.05), k.z * rng.randf_range(0.66, 1.05)))
	var grey := Color(0.47, 0.465, 0.45).darkened(rng.randf_range(0.0, 0.38))
	if rng.randf() < 0.2:
		grey = grey.lerp(Color(0.47, 0.50, 0.38), 0.5)
	for f: Array in HouseKit.FACES:
		var n: Vector3 = b * (f[4] as Vector3)
		var col := grey.darkened(0.25 if n.y < -0.3 else (0.0 if n.y > 0.5 else 0.12))
		if moss > 0.0 and n.y > -0.2:                 # (moss on the tops and the shaded sides)
			col = col.lerp(Color(0.27, 0.33, 0.13), moss * (0.85 if n.y > 0.5 else 0.45))
		g.flat(p[f[0]], p[f[1]], p[f[2]], n, col, col, col)
		g.flat(p[f[0]], p[f[2]], p[f[3]], n, col, col, col)


## The farm gate where the woods road leaves the pavement, standing open, and the state's sign.
func _gate() -> void:
	var pts := CareerMap.line(CareerMap.WOODS)
	var want := Vector2(CareerMap.GATE[0], CareerMap.GATE[1])
	var best := 3
	for k in range(3, pts.size() - 3):
		if Vector2(pts[k].x, pts[k].z).distance_to(want) < Vector2(pts[best].x, pts[best].z).distance_to(want):
			best = k
	var p := pts[best]
	var f := pts[best + 3] - pts[best - 3]
	f = Vector3(f.x, 0, f.z).normalized()
	var r := Vector3(-f.z, 0, f.x)
	var wood := _geo()
	var posts: Array[Vector3] = []
	for s: float in [-1.0, 1.0]:
		var q := p + r * s * 2.5
		posts.append(_ground(q.x, q.z))
		CareerPitScenery.limb(wood, posts[-1] - Vector3.UP * 0.3, posts[-1] + Vector3.UP * 1.45, 0.11, 0.10, Color(0.40, 0.36, 0.31), Color(0.50, 0.45, 0.38))
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.11
		cyl.height = 1.6
		_solid(cyl, Transform3D(Basis(), posts[-1] + Vector3.UP * 0.7))
	for s: float in [-1.0, 1.0]:                        # old wire fence off to both sides
		var last := posts[0] if s < 0.0 else posts[1]
		for k in range(1, 7):
			var q := p + r * s * (2.5 + k * 2.6)
			if CareerLand.road_off(q.x, q.z) < 0.4:
				break
			var b := _ground(q.x, q.z)
			CareerPitScenery.limb(wood, b - Vector3.UP * 0.3, b + Vector3(_rng.randfn(0, 0.05), 1.15, _rng.randfn(0, 0.05)), 0.05, 0.045, Color(0.42, 0.39, 0.34))
			for hh: float in [0.45, 0.75, 1.05]:
				CareerPitScenery.limb(wood, last + Vector3.UP * hh, b + Vector3.UP * hh, 0.004, 0.004, Color(0.33, 0.25, 0.19))
			last = b
	_mesh(wood, CareerPitScenery.material(), 200.0)
	# the gate itself, galvanised tube, swung back along the road
	var tube := _geo()
	var hinge := posts[0]
	var out := (f * 0.93 - r * 0.36).normalized()
	var zinc := Color(0.55, 0.56, 0.56)
	for hh: float in [0.35, 0.55, 0.76, 0.98, 1.22]:
		CareerPitScenery.limb(tube, hinge + Vector3.UP * hh + out * 0.15, hinge + Vector3.UP * hh + out * 4.0, 0.021, 0.021, zinc)
	for u: float in [0.15, 1.45, 2.75, 4.0]:
		CareerPitScenery.limb(tube, hinge + out * u + Vector3.UP * 0.35, hinge + out * u + Vector3.UP * 1.22, 0.02, 0.02, zinc.darkened(0.12))
	var metal := flat_material(0.45, 0.6)
	metal.metallic = 0.55
	_mesh(tube, metal, 200.0)
	var gb := BoxShape3D.new()
	gb.size = Vector3(0.08, 0.95, 3.9)
	_solid(gb, Transform3D(Basis.looking_at(out), hinge + out * 2.05 + Vector3.UP * 0.78))
	# the sign, on the right-hand post, facing the road
	var at := posts[1] - f * 0.13 + Vector3.UP * 1.22
	var facing := Basis.looking_at(f)                 # (a Label3D reads from its +z side)
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.92, 0.62, 0.02)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.78, 0.77, 0.70)
	paint.roughness = 0.7
	bm.material = paint
	board.mesh = bm
	board.transform = Transform3D(facing, at)
	add_child(board)
	for row: Array in [["STATE LAND", 0.17, 46], ["NO MOTOR VEHICLES", -0.03, 27], ["BEYOND THIS POINT", -0.15, 27]]:
		text(self, row[0], Transform3D(facing, at + Vector3.UP * float(row[1]) + facing.z * 0.013), int(row[2]), Color(0.13, 0.22, 0.15))


## Painted lettering on a flat thing: read from xf's +z side. `px`: its size in 1/400 m.
static func text(to: Node3D, t: String, xf: Transform3D, px: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = t
	l.font = UiStyle.heavy_font()
	l.font_size = px * 2
	l.pixel_size = 0.00125
	l.outline_size = 0
	l.modulate = col
	l.shaded = true
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.visibility_range_end = 90.0
	l.transform = xf
	to.add_child(l)
	return l


# ------------------------------------------------------------------ the brook, the seep, Unit Nine's marks

const WATER_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_linear_mipmap;
uniform float flow = 0.35;
void fragment() {
	vec2 uv = UV * vec2(0.6, 0.35);
	vec3 a = texture(ripples, uv - vec2(0.0, TIME * flow)).rgb;
	vec3 b = texture(ripples, uv * 1.9 + vec2(0.3, -TIME * flow * 1.4)).rgb;
	NORMAL_MAP = mix(a, b, 0.5);
	NORMAL_MAP_DEPTH = 0.8;
	float foam = smoothstep(0.58, 0.72, a.x * 0.5 + b.y * 0.5) * smoothstep(0.1, 0.3, flow);
	ALBEDO = mix(vec3(0.05, 0.043, 0.03), vec3(0.5, 0.48, 0.43), foam * 0.5);
	ROUGHNESS = 0.06;
	SPECULAR = 0.6;
	ALPHA = mix(0.55, 0.88, COLOR.r);
}
"""

static func water_material(flow: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = WATER_SHADER
	m.shader = sh
	m.set_shader_parameter("ripples", _noise_normal(0.025, 4.0))
	m.set_shader_parameter("flow", flow)
	return m


func _water() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := CareerMap.line(CareerLand.brook_line())
	var rows := 0
	var top := INF
	for k in pts.size():
		# (it lies in its bed: never over the ground, never uphill)
		top = minf(top, minf(pts[k].y + floor_y + 0.24, terrain.get_height(pts[k].x, pts[k].z) + 0.16))
		if top < terrain.water_level - 0.4:
			break
		var f := pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]
		f = Vector3(f.x, 0, f.z).normalized()
		var r := Vector3(-f.z, 0, f.x)
		for s: float in [-1.0, 0.0, 1.0]:
			st.set_uv(Vector2(s, k * 0.98))
			st.set_normal(Vector3.UP)
			st.set_tangent(Plane(1, 0, 0, 1))
			st.set_color(Color(1.0 - absf(s), 0, 0))
			var q := Vector3(pts[k].x, top, pts[k].z) + r * s * 1.35
			q.y = minf(q.y, terrain.get_height(q.x, q.z) + 0.10)
			st.add_vertex(q)
		rows += 1
	for k in rows - 1:
		for i in 2:
			var q := k * 3 + i
			for v: int in [q, q + 1, q + 4, q, q + 4, q + 3]:
				st.add_index(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = water_material(0.35)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var g := _geo()                                      # stones in and along it
	for k in rows:
		for n in 3:
			var p := pts[k] + Vector3(_rng.randfn(0.0, 1.0), 0, _rng.randfn(0.0, 0.9))
			var big := _rng.randf_range(0.12, 0.5)
			stone(g, _rng, _ground(p.x, p.z, big * 0.15), Vector3(big, big * 0.7, big * _rng.randf_range(0.7, 1.3)), _rng.randf() * TAU)
	_mesh(g, CareerPitScenery.material(), 120.0)
	# the seep: a skin of still water in its hollow
	var disc := CylinderMesh.new()
	disc.top_radius = 2.2
	disc.bottom_radius = 2.2
	disc.height = 0.01
	disc.radial_segments = 28
	var still := MeshInstance3D.new()
	still.mesh = disc
	still.material_override = water_material(0.02)
	still.position = Vector3(CareerLand.SEEP[0], floor_y - 0.45, CareerLand.SEEP[1])
	add_child(still)


## The stump at the top of Unit Nine: a timber crew's blaze, faded, and the 9 painted on it.
func _big_stump() -> void:
	var p := CareerUnit9.at(CareerUnit9.START_S - 1.0, 3.1)
	var base := _ground(p.x, p.y)
	var g := _geo()
	var bark := Color(0.34, 0.29, 0.24)
	CareerPitScenery.limb(g, base - Vector3.UP * 0.25, base + Vector3.UP * 0.28, 1.0, 0.72, bark.darkened(0.15))
	CareerPitScenery.limb(g, base + Vector3.UP * 0.2, base + Vector3(0.05, 1.05, 0.02), 0.74, 0.66, bark, Color(0.50, 0.43, 0.33))
	for k in 9:                                           # the roots
		var a := TAU * k / 9.0 + _rng.randf_range(-0.2, 0.2)
		var dir := Vector3(cos(a), 0, sin(a))
		CareerPitScenery.limb(g, base + dir * 0.45 + Vector3.UP * 0.35, _ground(p.x + dir.x * 1.6, p.y + dir.z * 1.6, -0.12),
			0.2, 0.06, bark.darkened(_rng.randf_range(0.0, 0.2)))
	_mesh(g, CareerPitScenery.material(), 260.0)
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.74
	cyl.height = 1.1
	_solid(cyl, Transform3D(Basis(), base + Vector3.UP * 0.5))
	var to := Vector3(1.0, 0.0, -0.75).normalized()       # it faces the trail in and the start
	var face := Basis.looking_at(-to)
	var blaze := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.42, 0.56)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.70, 0.36, 0.20, 0.62)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.95
	q.material = m
	blaze.mesh = q
	blaze.transform = Transform3D(face, base + to * 0.735 + Vector3.UP * 0.66)
	add_child(blaze)
	text(self, "9", Transform3D(face, base + to * 0.745 + Vector3.UP * 0.66), 190, Color(0.86, 0.83, 0.74))


## The woods' floor between the trees: blowdowns lying where they fell years ago, mossy, bark
## coming off; boulders the glacier dropped, moss on their tops; old stumps. Not on the roads, the
## town, the Pit or Unit Nine. Big rocks and logs are solid.
func _woods_floor() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4410
	var geos := {}
	var step := 7.0
	var logs := 0
	var rocks := 0
	var z := -Terrain.HALF + 8.0
	while z < Terrain.HALF - 8.0:
		var x := -Terrain.HALF + 8.0
		while x < Terrain.HALF - 8.0:
			var p := Vector2(x + rng.randf_range(-3.0, 3.0), z + rng.randf_range(-3.0, 3.0))
			var roll := rng.randf()
			x += step
			if roll > 0.30 or not _wild(p.x, p.y, 2.6):
				continue
			var at := _ground(p.x, p.y)
			if at.y < terrain.water_level + 0.6:
				continue
			var sq := Vector2i(floori(p.x / 96.0), floori(p.y / 96.0))
			if not geos.has(sq):
				geos[sq] = _geo()
			var g: TrailRocks.Geo = geos[sq]
			if roll < 0.13:                                  # a blowdown
				var way := Vector2.from_angle(rng.randf() * TAU)
				var length := rng.randf_range(3.0, 9.5)
				var r := rng.randf_range(0.09, 0.24)
				var b2 := p + way * length
				if not _wild(b2.x, b2.y, 2.2):
					continue
				var a := at + Vector3.UP * (r * 0.6)
				var b := _ground(b2.x, b2.y, r * 0.5)
				var bark := CareerPitScenery._bark(rng).lerp(Color(0.30, 0.34, 0.16), rng.randf_range(0.15, 0.5))
				CareerPitScenery.limb(g, a, b, r, r * 0.55, bark, Color(0.56, 0.47, 0.36))
				for k in rng.randi_range(0, 3):              # a few broken-off limbs still on it
					var u := rng.randf_range(0.25, 0.85)
					var from := a.lerp(b, u)
					var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.1, 0.8), rng.randf_range(-1, 1)).normalized()
					CareerPitScenery.limb(g, from, from + off * rng.randf_range(0.4, 1.3), r * 0.3, r * 0.08, bark.darkened(0.1))
				if r > 0.14:
					var box := BoxShape3D.new()
					box.size = Vector3(r * 1.6, r * 1.6, a.distance_to(b))
					_solid(box, Transform3D(Basis.looking_at(b - a), (a + b) * 0.5))
				logs += 1
			elif roll < 0.25:                                # a boulder, or a few
				var big := rng.randf_range(0.35, 1.5)
				for k in rng.randi_range(1, 3):
					var q := p + Vector2(rng.randf_range(-1.6, 1.6), rng.randf_range(-1.6, 1.6)) * float(k > 0)
					var s := big * (1.0 if k == 0 else rng.randf_range(0.3, 0.6))
					var size := Vector3(s * rng.randf_range(0.9, 1.4), s * rng.randf_range(0.55, 0.85), s * rng.randf_range(0.8, 1.2))
					var c := _ground(q.x, q.y, size.y * 0.28)
					stone(g, rng, c, size, rng.randf() * TAU, rng.randf_range(0.3, 0.9))
					if s > 0.6:
						var box := BoxShape3D.new()
						box.size = size * 0.8
						_solid(box, Transform3D(Basis(), c), true)
				rocks += 1
			else:                                            # an old stump, soft and mossy
				var r := rng.randf_range(0.16, 0.34)
				var top := rng.randf_range(0.25, 0.6)
				CareerPitScenery.limb(g, at - Vector3.UP * 0.1, at + Vector3.UP * top, r * 1.15, r,
					Color(0.33, 0.27, 0.20).lerp(Color(0.28, 0.33, 0.15), rng.randf_range(0.2, 0.6)), Color(0.40, 0.32, 0.24))
		z += step
	for sq: Vector2i in geos:
		_mesh(geos[sq], CareerPitScenery.material(), 150.0)
	print("woods floor: %d logs, %d rock piles" % [logs, rocks])


## Woods: away from the roads, the town, the Pit and Unit Nine.
func _wild(x: float, z: float, road: float) -> bool:
	if absf(x) > Terrain.HALF - 6.0 or absf(z) > Terrain.HALF - 6.0:
		return false
	return not CareerLand.in_town(x, z) and CareerLand.road_off(x, z) > road and CareerPit._outside(x, z) > 5.0 \
		and CareerTrees.stands(x, z)


## Half-buried in the berm: a bent purple bar end.
func _bar_end() -> void:
	var j := CareerUnit9.jump("unit9_brook")
	var a := CareerUnit9.at(float(j["knuckle"]) + 1.6, 1.35)
	var p := _ground(a.x, a.y)
	var g := _geo()
	var purple := Color(0.42, 0.13, 0.60)
	CareerPitScenery.limb(g, p + Vector3(0, -0.05, 0), p + Vector3(0.02, 0.07, -0.03), 0.013, 0.013, purple)
	CareerPitScenery.limb(g, p + Vector3(0.02, 0.07, -0.03), p + Vector3(0.075, 0.105, -0.06), 0.013, 0.012, purple, purple.darkened(0.4))
	var m := flat_material(0.28, 0.7)
	m.metallic = 0.7
	_mesh(g, m, 60.0)
