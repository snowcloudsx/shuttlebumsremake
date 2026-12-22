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
var gate_posts: Array[Vector3] = []    # the farm gate's two posts' feet, and the way through it
var gate_way := Vector3.FORWARD
var bar_end: MeshInstance3D
var bar_end_at := Vector3.ZERO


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
	_slush(not CareerSeason.dry())     # (worked out in the dry too: the random numbers after it, so the wall
	if CareerSeason.dry():             # and the woods, are the same stones in both chapters)
		_grit()
	_stone_wall()
	_gate()
	_water()
	_big_stump()
	_bar_end()
	_woods_floor()
	if CareerSeason.dry():
		_log_ride()
		_stump_back()
	add_child(CareerGate.create(self))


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
func _slush(lying: bool) -> void:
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
	if lying:
		_mesh(g, slush_material(), 200.0, false)


## Road dust: the sand the plough trucks spread all winter, dry now and swept to the shoulders.
func _grit() -> void:
	var g := _geo()
	var n := FastNoiseLite.new()
	n.seed = 31
	n.frequency = 0.03
	n.fractal_octaves = 3
	var fr := _road_frames()
	for side: float in [-1.0, 1.0]:
		var last: Array = []
		for k in fr.size():
			var p: Vector3 = fr[k][0]
			var r: Vector3 = (fr[k][1] as Vector3) * side
			var amt := clampf(0.55 + n.get_noise_2d(k, side * 60.0) * 1.5, 0.12, 1.0)
			var half := street_half(p.z)
			var row: Array = []
			for c: Array in [[-0.75 - amt * 0.7, 0.0], [-0.45, 0.45], [-0.12, 1.0], [0.22, 0.8], [0.5, 0.0]]:
				var q := p + r * (half + float(c[0]))
				q.y = maxf(terrain.get_height(q.x, q.z), p.y - 0.05) + 0.055
				row.append([q, Color(0.60, 0.52, 0.40, float(c[1]) * amt)])
			if not last.is_empty():
				for i in 4:
					_quad(g, last[i], last[i + 1], row[i + 1], row[i])
			last = row
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = GRIT
	m.shader = sh
	_mesh(g, m, 220.0, false)


## Sand on asphalt: thick where it's drifted, single grains where it thins out.
const GRIT := """shader_type spatial;
render_mode blend_mix, depth_draw_never;
varying vec3 w;
float h2(vec2 p) { uvec2 q = uvec2(ivec2(p) + 4096) * uvec2(1597334673u, 3812015801u); return float((q.x ^ q.y) * 1597334673u) / 4294967295.0; }
float ns(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1.0, 0.0)), f.x), mix(h2(i + vec2(0.0, 1.0)), h2(i + vec2(1.0, 1.0)), f.x), f.y); }
void vertex() {
	w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// (a hair nearer than it is, more so far off: it lies on the asphalt and mustn't fight with it)
	vec3 to = CAMERA_POSITION_WORLD - w;
	VERTEX += to * 0.006;
}
void fragment() {
	float big = ns(w.xz * 1.3) * 0.6 + ns(w.xz * 4.7) * 0.4;
	float near = 1.0 - smoothstep(2.5, 11.0, -VERTEX.z);
	float grain = mix(0.5, ns(w.xz * 61.0), near);
	ALBEDO = COLOR.rgb * COLOR.rgb * (0.82 + 0.36 * grain);
	ROUGHNESS = 0.97;
	SPECULAR = 0.1;
	ALPHA = clamp(smoothstep(0.30, 0.95, COLOR.a * (0.55 + 0.9 * big)) + (grain - 0.72) * 1.4 * COLOR.a * near, 0.0, 0.92);
}"""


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
	var gone := _geo()                 # (the stones that aren't there any more: chapter 2's way over)
	var over := Vector2(CareerMap.OLD_WALL[0], CareerMap.OLD_WALL[1])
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
				var missing := CareerSeason.dry() and layer > 0 and p.distance_to(over) < 0.75
				stone(gone if missing else g, _rng, _ground(q.x, q.y, (0.05 + layer * 0.21) * (1.0 - fallen * 0.7)), size,
					atan2(-f.y, f.x) + _rng.randf_range(-0.35, 0.35))
		if k % 4 == 0 and k + 4 < pts.size():
			var a3 := _ground(p.x, p.y)
			var b3 := _ground(pts[k + 4].x, pts[k + 4].y)
			var box := BoxShape3D.new()
			box.size = Vector3(0.7, 1.1, a3.distance_to(b3) + 0.1)
			var xf := Transform3D(Basis.looking_at(b3 - a3), (a3 + b3) * 0.5 + Vector3.UP * 0.22)
			if CareerSeason.dry() and Vector2(xf.origin.x, xf.origin.z).distance_to(over) < 2.2:
				_wall_gap(xf, box.size, over)
			else:
				_solid(box, xf, true)
	if CareerSeason.dry():                                # it's lying where it rolled, moss side down
		var at := c.get_closest_offset(over)
		_wall_sill(over, (c.sample_baked(at + 0.4) - c.sample_baked(at - 0.4)).normalized())
		var q := over + Vector2(1.7, 1.5)
		var own := RandomNumberGenerator.new()
		own.seed = 5
		stone(g, own, _ground(q.x, q.y, 0.10), Vector3(0.66, 0.25, 0.44), 0.5)
	_mesh(g, CareerPitScenery.material(), 260.0)


## The wall's solid shape where the way in goes over it: open for GAP_W either side of the middle.
const GAP_W := 0.95

func _wall_gap(xf: Transform3D, size: Vector3, over: Vector2) -> void:
	var u := (xf.affine_inverse() * Vector3(over.x, xf.origin.y, over.y)).z       # the gap's middle, along this piece
	var lo := clampf(u - GAP_W, -size.z * 0.5, size.z * 0.5)
	var hi := clampf(u + GAP_W, -size.z * 0.5, size.z * 0.5)
	for part: Array in [[-size.z * 0.5, lo], [hi, size.z * 0.5]]:
		var l := float(part[1]) - float(part[0])
		if l < 0.05:
			continue
		var box := BoxShape3D.new()
		box.size = Vector3(size.x, size.y, l)
		_solid(box, xf * Transform3D(Basis(), Vector3(0, 0, (float(part[0]) + float(part[1])) * 0.5)), true)


## What's left of the wall in the gap: its first course, with dirt trodden up against it on both sides.
## Laid on the ground as it is there (the way in is cut a little into the slope). A bike rolls over it.
func _wall_sill(over: Vector2, along: Vector2) -> void:
	var go := Vector2(-along.y, along.x)
	var rows := [[-1.25, -0.03], [-0.85, 0.045], [-0.34, 0.125], [0.0, 0.14], [0.34, 0.125], [0.85, 0.045], [1.25, -0.03]]
	var top: Array[PackedVector3Array] = []
	for row: Array in rows:
		var line := PackedVector3Array()
		for k in 5:
			var q := over + go * float(row[0]) + along * (GAP_W + 0.12) * (k * 0.5 - 1.0)
			line.append(_ground(q.x, q.y, float(row[1])))
		top.append(line)
	var faces := PackedVector3Array()
	var g := _geo()
	for i in rows.size() - 1:
		for k in 4:
			var q: Array[Vector3] = [top[i][k], top[i][k + 1], top[i + 1][k + 1], top[i + 1][k]]
			var n := (q[2] - q[0]).cross(q[1] - q[0]).normalized()
			if n.y < 0.0:
				q = [q[3], q[2], q[1], q[0]]
				n = -n
			faces.append_array([q[0], q[1], q[2], q[0], q[2], q[3]])
			var col := Color(0.40, 0.315, 0.215).darkened(0.10 * float((i * 3 + k) % 3))
			g.flat(q[0], q[1], q[2], n, col, col, col)
			g.flat(q[0], q[2], q[3], n, col, col, col)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	_solid(shape, Transform3D.IDENTITY, true)
	_mesh(g, CareerPitScenery.material(), 120.0)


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
	gate_way = f
	gate_posts = posts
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


## The stump's other side, the one you haven't seen: bark gone soft, moss, and a patch pared flat with
## a knife a long time ago, with what's cut into it (CareerSeason.SCRIPT "stump"). One skin laid over
## the trunk's back half; the slope falls away behind it, so the trunk's carried down into the ground.
func _stump_back() -> void:
	var p := CareerUnit9.at(CareerUnit9.START_S - 1.0, 3.1)
	var base := _ground(p.x, p.y)
	var back := -Vector3(1.0, 0.0, -0.75).normalized()
	var turn := atan2(back.x, back.z)
	var n := FastNoiseLite.new()
	n.seed = 48
	n.frequency = 1.7
	n.fractal_octaves = 3
	var fine := FastNoiseLite.new()
	fine.seed = 9
	fine.frequency = 16.0
	fine.fractal_octaves = 2
	var g := _geo()
	CareerPitScenery.limb(g, base - Vector3.UP * 1.0, base - Vector3.UP * 0.2, 1.2, 0.99, Color(0.27, 0.23, 0.19))
	const COLS := 156
	const ROWS := 102
	const WIDE := 1.5
	var pts: Array[PackedVector3Array] = []
	var cols: Array[PackedColorArray] = []
	for j in ROWS + 1:
		var h := lerpf(-0.62, 1.055, float(j) / ROWS)
		var row := PackedVector3Array()
		var crow := PackedColorArray()
		for i in COLS + 1:
			var a := lerpf(-WIDE, WIDE, float(i) / COLS)
			var v := n.get_noise_2d(a * 1.2, h * 1.6)
			var f := fine.get_noise_2d(a * 0.7, h)
			var edge := smoothstep(1.5, 1.05, absf(a))
			# the pared patch, its edge ragged; moss everywhere the knife didn't go, thickest low and at the rim
			var pared := smoothstep(0.03, -0.03, maxf(absf(a) - 0.40 - v * 0.05, maxf(0.40 + v * 0.06 - h, h - 0.90 - v * 0.05) * 1.3) + f * 0.03)
			var moss := smoothstep(-0.16, 0.14, v + f * 0.35 + 0.10 - absf(a) * 0.16 + (0.22 if h > 0.88 else 0.0) + 0.3 * smoothstep(0.4, 0.05, h)) * (1.0 - pared)
			moss = maxf(moss, pared * smoothstep(0.40, 0.54, v + f * 0.4) * 0.9)       # (some of it has crept back over)
			var ridge := absf(sin(a * 31.0 + v * 5.0))
			var bark := Color(0.37, 0.315, 0.26).darkened(0.42 * (1.0 - ridge) + 0.12 * absf(f))
			var wood := Color(0.55, 0.49, 0.395).darkened(0.16 * absf(sin(a * 83.0 + v * 6.0)) + 0.14 * clampf(v + 0.4, 0.0, 1.0))
			var green := Color(0.25, 0.32, 0.105).lerp(Color(0.42, 0.47, 0.19), clampf(0.45 + f * 1.1 + v * 0.5, 0.0, 1.0))
			crow.append(bark.lerp(wood, pared).lerp(green, moss))
			var out := lerpf(lerpf(0.004 + 0.014 * ridge, 0.004, pared), 0.024 + 0.02 * f + 0.02 * clampf(v, 0.0, 1.0), moss)
			row.append(_on_stump(base, turn, a, h, lerpf(-0.10, out, edge)))
		pts.append(row)
		cols.append(crow)
	for j in ROWS:
		for i in COLS:
			var q := [pts[j][i], pts[j][i + 1], pts[j + 1][i + 1], pts[j + 1][i]]
			var nn: Array[Vector3] = []
			for e: Array in [[j, i], [j, i + 1], [j + 1, i + 1], [j + 1, i]]:
				var dx := pts[e[0]][mini(int(e[1]) + 1, COLS)] - pts[e[0]][maxi(int(e[1]) - 1, 0)]
				var dy := pts[mini(int(e[0]) + 1, ROWS)][e[1]] - pts[maxi(int(e[0]) - 1, 0)][e[1]]
				nn.append(dx.cross(dy).normalized())
			g.tri(q[0], q[1], q[2], nn[0], nn[1], nn[2], cols[j][i], cols[j][i + 1], cols[j + 1][i + 1])
			g.tri(q[0], q[2], q[3], nn[0], nn[2], nn[3], cols[j][i], cols[j + 1][i + 1], cols[j + 1][i])
	# [across (m, + right), its foot's height, letter height, lean], one per word: five people, one knife each
	var spots := [[-0.215, 0.755, 0.088, 0.05], [-0.025, 0.775, 0.074, -0.06], [-0.205, 0.615, 0.070, -0.03], [-0.045, 0.62, 0.082, 0.04],
		[0.125, 0.69, 0.064, 0.10], [-0.115, 0.462, 0.098, -0.02]]
	var words: Array = CareerSeason.SCRIPT["stump"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 408
	for k in mini(words.size(), spots.size()):
		_carve(g, words[k], spots[k], base, turn, rng)
	_mesh(g, CareerPitScenery.material(), 70.0)


## A point on the big stump: `a` radians round from its back (+ to the right, looking at it), h up it.
static func _on_stump(base: Vector3, turn: float, a: float, h: float, out: float) -> Vector3:
	var rad := maxf(lerpf(0.75, 0.665, clampf((h - 0.2) / 0.85, 0.0, 1.0)), lerpf(1.21, 0.72, clampf((h + 0.62) / 0.90, 0.0, 1.0))) + out
	return base + Vector3(sin(turn + a) * rad + 0.05 * maxf(h, 0.0), h, cos(turn + a) * rad + 0.02 * maxf(h, 0.0))


## Letters as a pocket knife cuts them: straight strokes, x 0..0.6, y 0..1.
const CUTS := {
	"A": [[[0.0, 0.0], [0.3, 1.0], [0.6, 0.0]], [[0.12, 0.38], [0.48, 0.38]]],
	"B": [[[0.0, 0.0], [0.0, 1.0], [0.42, 0.88], [0.40, 0.62], [0.0, 0.52], [0.50, 0.34], [0.46, 0.10], [0.0, 0.0]]],
	"C": [[[0.55, 0.85], [0.28, 1.0], [0.02, 0.7], [0.02, 0.3], [0.28, 0.0], [0.55, 0.14]]],
	"D": [[[0.0, 0.0], [0.0, 1.0], [0.36, 0.90], [0.56, 0.55], [0.40, 0.12], [0.0, 0.0]]],
	"E": [[[0.54, 1.0], [0.0, 1.0], [0.0, 0.0], [0.56, 0.0]], [[0.0, 0.52], [0.42, 0.52]]],
	"F": [[[0.54, 1.0], [0.0, 1.0], [0.0, 0.0]], [[0.0, 0.52], [0.42, 0.52]]],
	"G": [[[0.55, 0.85], [0.28, 1.0], [0.02, 0.7], [0.02, 0.3], [0.28, 0.0], [0.55, 0.14], [0.55, 0.45], [0.32, 0.45]]],
	"H": [[[0.0, 0.0], [0.0, 1.0]], [[0.55, 0.0], [0.55, 1.0]], [[0.0, 0.5], [0.55, 0.5]]],
	"J": [[[0.18, 1.0], [0.58, 1.0]], [[0.44, 1.0], [0.44, 0.2], [0.26, 0.0], [0.03, 0.16]]],
	"K": [[[0.0, 0.0], [0.0, 1.0]], [[0.52, 1.0], [0.0, 0.42]], [[0.14, 0.56], [0.56, 0.0]]],
	"L": [[[0.0, 1.0], [0.0, 0.0], [0.5, 0.0]]],
	"M": [[[0.0, 0.0], [0.0, 1.0], [0.3, 0.4], [0.6, 1.0], [0.6, 0.0]]],
	"N": [[[0.0, 0.0], [0.0, 1.0], [0.54, 0.0], [0.54, 1.0]]],
	"P": [[[0.0, 0.0], [0.0, 1.0], [0.46, 0.88], [0.46, 0.60], [0.0, 0.46]]],
	"R": [[[0.0, 0.0], [0.0, 1.0], [0.46, 0.88], [0.44, 0.62], [0.0, 0.48]], [[0.16, 0.52], [0.56, 0.0]]],
	"S": [[[0.52, 0.86], [0.26, 1.0], [0.04, 0.80], [0.48, 0.36], [0.44, 0.08], [0.20, 0.0], [0.0, 0.16]]],
	"T": [[[0.0, 1.0], [0.6, 1.0]], [[0.3, 1.0], [0.3, 0.0]]],
	"V": [[[0.0, 1.0], [0.3, 0.0], [0.6, 1.0]]], "W": [[[0.0, 1.0], [0.15, 0.0], [0.3, 0.6], [0.45, 0.0], [0.6, 1.0]]],
	"0": [[[0.28, 1.0], [0.03, 0.74], [0.03, 0.26], [0.28, 0.0], [0.53, 0.26], [0.53, 0.74], [0.28, 1.0]]],
	"4": [[[0.43, 0.0], [0.43, 1.0], [0.0, 0.32], [0.6, 0.32]]],
	"8": [[[0.28, 0.54], [0.06, 0.76], [0.28, 1.0], [0.50, 0.76], [0.28, 0.54], [0.02, 0.26], [0.28, 0.0], [0.54, 0.26], [0.28, 0.54]]],
	"-": [[[0.10, 0.48], [0.50, 0.48]]],
}

## `at`: [across, foot, height, lean]. Every stroke is a V: one wall dark, the other catching light,
## its ends running out past the corner a little, as a blade does.
func _carve(g: TrailRocks.Geo, word: String, at: Array, base: Vector3, turn: float, rng: RandomNumberGenerator) -> void:
	var high: float = at[2]
	var x := 0.0
	for ch in word:
		for line: Array in CUTS.get(ch, []):
			for k in line.size() - 1:
				var p := Vector2(line[k][0], line[k][1]) * high + Vector2(x + rng.randfn(0.0, 0.0012), rng.randfn(0.0, 0.0014))
				var q := Vector2(line[k + 1][0], line[k + 1][1]) * high + Vector2(x + rng.randfn(0.0, 0.0012), rng.randfn(0.0, 0.0014))
				var d := (q - p).normalized()
				p -= d * rng.randf_range(0.001, 0.004)
				q += d * rng.randf_range(0.001, 0.004)
				var w := Vector2(-d.y, d.x) * high * rng.randf_range(0.055, 0.075)
				if w.y < 0.0:
					w = -w
				var put := func(v: Vector2, out: float) -> Vector3:
					var r := v.rotated(float(at[3])) + Vector2(at[0], at[1])
					return _on_stump(base, turn, r.x / 0.70, r.y, out)
				var mid := (p + q) * 0.5
				var out3: Vector3 = ((put.call(mid, 1.0) as Vector3) - (put.call(mid, 0.0) as Vector3)).normalized()
				var dark := Color(0.085, 0.06, 0.042)
				var lit := Color(0.33, 0.26, 0.18)
				for side: Array in [[w, dark, dark.lightened(0.05)], [-w, dark, lit]]:
					var tip: Vector2 = side[0]
					g.flat(put.call(p, 0.0065), put.call(mid + tip, 0.0095), put.call(q, 0.0065), out3, side[1], side[2], side[1])
					g.flat(put.call(p, 0.0065), put.call(p.lerp(q, 0.12) + tip * 0.9, 0.0095), put.call(mid + tip, 0.0095), out3, side[1], side[2], side[2])
					g.flat(put.call(q, 0.0065), put.call(mid + tip, 0.0095), put.call(p.lerp(q, 0.88) + tip * 0.9, 0.0095), out3, side[1], side[2], side[2])
		x += high * (0.80 if ch != "-" else 0.68)


## The log ride on the old way in: a big pine half sunk in the ground, hewn flat on top and scored with
## a saw so tyres would hold, gone soft since, moss down both sides. Solid: ride along it or beside it.
## (How high its top is over the ground there: CareerLand.log_top.)
func _log_ride() -> void:
	var on := CareerLand.log_line()
	if on.size() < 3:
		return
	var g := _geo()
	var rng := RandomNumberGenerator.new()
	rng.seed = 63
	var n := FastNoiseLite.new()
	n.seed = 21
	n.frequency = 1.3
	n.fractal_octaves = 3
	var long := on[0].distance_to(on[-1])
	var r := (on[-1] - on[0]).normalized().cross(Vector3.UP).normalized()
	# across it, from its left side in the ground over the top to its right: [across, up (1 = the top), moss]
	var ring := [[-0.47, -0.8, 1.0], [-0.45, 0.10, 0.95], [-0.39, 0.62, 0.8], [-0.29, 0.93, 0.45], [-0.20, 1.0, 0.12], [-0.10, 1.0, 0.0], [0.0, 1.0, 0.0],
		[0.10, 1.0, 0.0], [0.20, 1.0, 0.1], [0.29, 0.93, 0.4], [0.39, 0.62, 0.75], [0.45, 0.10, 0.95], [0.47, -0.8, 1.0]]
	var steps := int(long / 0.055)
	var last: Array = []
	var faces := PackedVector3Array()
	var hull_last := PackedVector3Array()
	for k in steps + 1:
		var u := float(k) / steps
		var c := on[0].lerp(on[-1], u)
		c.y = terrain.get_height(c.x, c.z)
		var high := CareerLand.log_top(c.x, c.z)
		var fat := lerpf(1.0, 0.88, u)
		var row: Array = []
		var hull := PackedVector3Array()
		var score := k % 3 == 0 and u > 0.03 and u < 0.97                  # a saw cut across the top
		for e: Array in ring:
			var v := n.get_noise_2d(u * long, float(e[0]) * 3.0)
			var lift := high * float(e[1]) if float(e[1]) > 0.0 else -0.25
			var top := absf(float(e[0])) < 0.25
			var at := c + r * float(e[0]) * fat + Vector3.UP * (lift + (0.0 if float(e[1]) < 0.0 else (v * 0.012 - (0.014 if score and top else 0.0) if top else v * 0.05)))
			var wood := Color(0.42, 0.31, 0.20).lerp(Color(0.30, 0.20, 0.13), clampf(0.5 + v, 0.0, 1.0)).darkened(0.12 * absf(sin(float(e[0]) * 71.0)))
			if score and top:
				wood = wood.darkened(0.45)
			var bark := Color(0.33, 0.28, 0.23).darkened(0.25 * absf(v))
			var moss := Color(0.26, 0.335, 0.115).lerp(Color(0.41, 0.46, 0.18), clampf(0.5 + v * 1.2, 0.0, 1.0))
			row.append([at, (wood if top else bark).lerp(moss, clampf(float(e[2]) + v * 0.9, 0.0, 1.0) * (0.75 if top else 1.0))])
			hull.append(c + r * float(e[0]) * fat + Vector3.UP * lift)
		if not last.is_empty():
			for i in row.size() - 1:
				var m := ((row[i][0] as Vector3) + (row[i + 1][0] as Vector3)) * 0.5
				var out := (m - (c - Vector3.UP * 0.18)).normalized()
				g.flat(last[i][0], last[i + 1][0], row[i + 1][0], out, last[i][1], last[i + 1][1], row[i + 1][1])
				g.flat(last[i][0], row[i + 1][0], row[i][0], out, last[i][1], row[i + 1][1], row[i][1])
		last = row
		if k % 6 == 0 or k == steps:
			if not hull_last.is_empty():
				for i in hull.size() - 1:
					faces.append_array([hull_last[i], hull_last[i + 1], hull[i + 1], hull_last[i], hull[i + 1], hull[i]])
			hull_last = hull
	for end: Array in [[on[0], -1.0, 1.0], [on[-1], 1.0, 0.88]]:              # the sawn ends, what's not in the ground of them
		var c: Vector3 = end[0]
		c.y = terrain.get_height(c.x, c.z)
		var high := CareerLand.log_top(c.x, c.z)
		for i in ring.size() - 1:
			var p: Array[Vector3] = []
			for e: Array in [ring[i], ring[i + 1]]:
				p.append(c + r * float(e[0]) * float(end[2]) + Vector3.UP * (high * float(e[1]) if float(e[1]) > 0.0 else -0.25))
			g.flat(c - Vector3.UP * 0.1, p[0], p[1], (on[-1] - on[0]).normalized() * float(end[1]), Color(0.20, 0.14, 0.09), Color(0.40, 0.32, 0.22), Color(0.40, 0.32, 0.22))
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	_solid(shape, Transform3D.IDENTITY)
	for q: Array in [[0.16, -1.0], [0.16, 1.0], [0.52, -1.0], [0.86, -1.0], [0.86, 1.0]]:      # the stakes that held it, leaning now
		var c := on[0].lerp(on[-1], q[0]) + r * float(q[1]) * 0.56
		c.y = terrain.get_height(c.x, c.z)
		CareerPitScenery.limb(g, c - Vector3.UP * 0.25, c + Vector3.UP * rng.randf_range(0.20, 0.38) + r * float(q[1]) * rng.randf_range(0.02, 0.14), 0.04, 0.034,
			Color(0.42, 0.38, 0.32), Color(0.5, 0.44, 0.35))
	_mesh(g, CareerPitScenery.material(), 130.0)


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
			var clear := CareerLand.in_the_way(p.x, p.y, 1.9)     # (chapter 2's old way: what lay on it isn't there)
			if roll < 0.13:                                  # a blowdown
				var way := Vector2.from_angle(rng.randf() * TAU)
				var length := rng.randf_range(3.0, 9.5)
				var r := rng.randf_range(0.09, 0.24)
				var b2 := p + way * length
				if not _wild(b2.x, b2.y, 2.2):
					continue
				for k in 11:
					var q := p.lerp(b2, k / 10.0)
					clear = clear or CareerLand.in_the_way(q.x, q.y, 0.7)
				if clear:
					g = _geo()
				var a := at + Vector3.UP * (r * 0.6)
				var b := _ground(b2.x, b2.y, r * 0.5)
				var bark := CareerPitScenery._bark(rng).lerp(Color(0.30, 0.34, 0.16), rng.randf_range(0.15, 0.5))
				CareerPitScenery.limb(g, a, b, r, r * 0.55, bark, Color(0.56, 0.47, 0.36))
				for k in rng.randi_range(0, 3):              # a few broken-off limbs still on it
					var u := rng.randf_range(0.25, 0.85)
					var from := a.lerp(b, u)
					var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.1, 0.8), rng.randf_range(-1, 1)).normalized()
					CareerPitScenery.limb(g, from, from + off * rng.randf_range(0.4, 1.3), r * 0.3, r * 0.08, bark.darkened(0.1))
				if r > 0.14 and not clear:
					var box := BoxShape3D.new()
					box.size = Vector3(r * 1.6, r * 1.6, a.distance_to(b))
					_solid(box, Transform3D(Basis.looking_at(b - a), (a + b) * 0.5))
				logs += 1
			elif roll < 0.25:                                # a boulder, or a few
				var big := rng.randf_range(0.35, 1.5)
				if clear:
					g = _geo()
				for k in rng.randi_range(1, 3):
					var q := p + Vector2(rng.randf_range(-1.6, 1.6), rng.randf_range(-1.6, 1.6)) * float(k > 0)
					var s := big * (1.0 if k == 0 else rng.randf_range(0.3, 0.6))
					var size := Vector3(s * rng.randf_range(0.9, 1.4), s * rng.randf_range(0.55, 0.85), s * rng.randf_range(0.8, 1.2))
					var c := _ground(q.x, q.y, size.y * 0.28)
					stone(g, rng, c, size, rng.randf() * TAU, rng.randf_range(0.3, 0.9))
					if s > 0.6 and not clear:
						var box := BoxShape3D.new()
						box.size = size * 0.8
						_solid(box, Transform3D(Basis(), c), true)
				rocks += 1
			else:                                            # an old stump, soft and mossy
				var r := rng.randf_range(0.16, 0.34)
				var top := rng.randf_range(0.25, 0.6)
				if clear:
					g = _geo()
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
	bar_end = _mesh(g, m, 60.0)
	bar_end_at = p
