class_name ForestPlants
extends RefCounted
## The Forest map's plants in Realistic / Real life (day2video3): tall pines with a bare, barked
## trunk and needles only high up, and the weeds, bushes, grass, ferns and saplings under them.
## Leaves are cards cut from assets/forest/foliage.png (tools/forest_atlas.py, from CC0 scans), and
## everything is instanced: a few meshes here, placed by MapScenery (trees) and ForestCover.
## The low-poly Trees stay for Stylised and the browser, where this many cut-out cards cost too much.

const ATLAS := "res://assets/forest/foliage.png"
## Where each plant sits in the atlas: x, y, width, height (0..1).
const BOUGH_A := Rect2(0.0, 0.0, 0.5, 0.5)
const BOUGH_B := Rect2(0.5, 0.0, 0.5, 0.5)
const SAPLING := Rect2(0.0, 0.5, 0.25, 0.5)
const LEAFY := Rect2(0.25, 0.5, 0.25, 0.25)
const DARK := Rect2(0.5, 0.5, 0.25, 0.25)
const FERN := Rect2(0.75, 0.5, 0.25, 0.25)
const DRY_GRASS := Rect2(0.25, 0.75, 0.25, 0.25)
const GREEN_GRASS := Rect2(0.5, 0.75, 0.25, 0.25)
const TWIGS := Rect2(0.75, 0.75, 0.25, 0.25)

const TALL := 18.0               # the pine meshes are built this tall (m) and scaled per tree
const VARIANTS := 3
const TRUNK := 0.0125            # trunk radius at the foot, per metre of height

const LEAF_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float wind = 1.0;
uniform float cut = 0.45;
uniform float gain = 0.05;
global uniform float weather_wet;
global uniform float weather_snow;
varying vec3 leaf_n;
varying float up_n;
varying float seed;

void vertex() {
	// ground cover: one card mesh, each plant picks its picture with INSTANCE_CUSTOM (x, y, w, h)
	if (INSTANCE_CUSTOM.z > 0.0) {
		UV = INSTANCE_CUSTOM.xy + UV * INSTANCE_CUSTOM.zw;
	}
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = COLOR.a;
	float ph = dot(wp.xz, vec2(0.11, 0.07));
	float sway = sin(TIME * 1.1 + ph) * 0.65 + sin(TIME * 2.3 + ph * 1.7) * 0.35;
	float flutter = sin(TIME * 5.5 + dot(wp, vec3(1.9, 2.7, 1.3)));
	vec3 off = vec3(0.8, 0.0, 0.6) * (sway * w * w * 0.12 + flutter * w * 0.018) * wind;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * off;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	leaf_n = normalize(mat3(VIEW_MATRIX) * n);
	up_n = n.y;
	seed = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec4 t = texture(atlas, UV);
	// far away the cut-out would thin to nothing as the mipmaps average it: let more through
	vec2 px = fwidth(UV) * 1024.0;
	float mip = max(0.0, log2(max(px.x, px.y)));
	ALPHA = t.a * (1.0 + mip * gain);
	ALPHA_SCISSOR_THRESHOLD = cut;
	vec3 c = t.rgb * COLOR.rgb;
	float rough = 0.85;
	if (weather_wet > 0.001) {
		c *= 1.0 - 0.2 * weather_wet;
		rough = mix(0.85, 0.5, weather_wet);
	}
	if (weather_snow > 0.001) {
		float cover = smoothstep(0.15, 0.75, up_n + (seed - 0.5) * 0.3 - (1.0 - weather_snow) * 0.8);
		c = mix(c, vec3(0.86, 0.9, 0.96), cover * 0.75);
	}
	ALBEDO = c;
	NORMAL = leaf_n;                   // the crown's own roundness, not the flat card's
	ROUGHNESS = rough;
	SPECULAR = 0.15;
	BACKLIGHT = c * 0.35;              // sun through the needles
}
"""

const BARK_SHADER := """
shader_type spatial;
uniform sampler2D bark : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float weather_wet;
void fragment() {
	vec3 b = texture(bark, UV).rgb;
	ALBEDO = b * COLOR.rgb * (1.0 - 0.25 * weather_wet);
	NORMAL_MAP = texture(bark_n, UV).rgb;
	NORMAL_MAP_DEPTH = 1.3;
	ROUGHNESS = mix(0.95, 0.6, weather_wet);
	SPECULAR = 0.2;
}
"""

static var _leaf: ShaderMaterial
static var _bark: ShaderMaterial
static var _pines: Array[ArrayMesh] = []
static var _far: ArrayMesh
static var _junipers: Array[ArrayMesh] = []
static var _cards: ArrayMesh


## Are these the plants to draw right now? (the graphics style can change while playing)
static func on() -> bool:
	return Graphics.realism > 0.5 and Graphics.forest_detail > 0


static func leaf_material() -> ShaderMaterial:
	if _leaf == null:
		var sh := Shader.new()
		sh.code = LEAF_SHADER
		_leaf = ShaderMaterial.new()
		_leaf.shader = sh
		_leaf.set_shader_parameter("atlas", load(ATLAS))
	return _leaf


static func bark_material() -> ShaderMaterial:
	if _bark == null:
		var sh := Shader.new()
		sh.code = BARK_SHADER
		_bark = ShaderMaterial.new()
		_bark.shader = sh
		_bark.set_shader_parameter("bark", Graphics.real_more("bark"))
		_bark.set_shader_parameter("bark_n", Graphics.real_more("bark_n"))
	return _bark


## One mesh being put together: positions, normals, colours (alpha = sway), uvs.
class Part:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var t := PackedVector2Array()

	func tri(p: Array, nn: Array, cc: Array, uv: Array) -> void:
		for k in 3:
			v.append(p[k])
			n.append(nn[k])
			c.append(cc[k])
			t.append(uv[k])

	func quad(p: Array, nn: Array, cc: Array, uv: Array) -> void:
		for tr: Array in [[0, 1, 2], [0, 2, 3]]:
			tri([p[tr[0]], p[tr[1]], p[tr[2]]], [nn[tr[0]], nn[tr[1]], nn[tr[2]]],
				[cc[tr[0]], cc[tr[1]], cc[tr[2]]], [uv[tr[0]], uv[tr[1]], uv[tr[2]]])

	func add_to(m: ArrayMesh, mat: Material) -> void:
		if v.is_empty():
			return
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = t
		var st := SurfaceTool.new()
		st.create_from_arrays(arr)
		st.index()
		st.generate_tangents()
		st.commit(m)
		m.surface_set_material(m.get_surface_count() - 1, mat)


## A tapered, slightly bent trunk or branch through `pts` with radii `r`, barked.
static func _limb(p: Part, pts: Array, r: Array, sides: int, col: Array) -> void:
	var along := 0.0
	for k in pts.size() - 1:
		var a: Vector3 = pts[k]
		var b: Vector3 = pts[k + 1]
		var ax := (b - a).normalized()
		var x := ax.cross(Vector3.FORWARD if absf(ax.z) < 0.9 else Vector3.RIGHT).normalized()
		var z := ax.cross(x)
		var v0 := along
		along += a.distance_to(b) / 1.7
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var d0 := x * cos(a0) + z * sin(a0)
			var d1 := x * cos(a1) + z * sin(a1)
			var u0 := float(s) / sides
			var u1 := float(s + 1) / sides
			var q := [a + d0 * float(r[k]), a + d1 * float(r[k]), b + d1 * float(r[k + 1]), b + d0 * float(r[k + 1])]
			var nn := [d0, d1, d1, d0]
			var cc := [col[k], col[k], col[k + 1], col[k + 1]]
			var uv := [Vector2(u0, -v0), Vector2(u1, -v0), Vector2(u1, -along), Vector2(u0, -along)]
			# wound so the outside is the front
			if ((q[1] as Vector3) - q[0]).cross((q[2] as Vector3) - q[0]).dot(d0) > 0.0:
				q = [q[1], q[0], q[3], q[2]]
				nn = [d1, d0, d0, d1]
				uv = [uv[1], uv[0], uv[3], uv[2]]
			p.quad(q, nn, cc, uv)


## A needle bough: a card from `a` along `dir`, bending down, twisted by `roll` round its length.
static func _bough(p: Part, a: Vector3, dir: Vector3, length: float, roll: float, cell: Rect2, heart: Vector3,
		shade: float, sway: float, pieces := 2) -> void:
	var side := dir.cross(Vector3.UP).normalized().rotated(dir.normalized(), roll)
	var pos := a
	var d := dir.normalized()
	var w := length * 0.5
	var step := length / pieces
	for k in pieces:
		var nxt := pos + d * step
		var f0 := float(k) / pieces
		var f1 := float(k + 1) / pieces
		var q := [pos - side * w, pos + side * w, nxt + side * w, nxt - side * w]
		var nn := []
		var cc := []
		for e in 4:
			var out := ((q[e] as Vector3) - heart).normalized()
			nn.append((out + Vector3.UP * 0.45).normalized())
			var f := f0 if e < 2 else f1
			# deep in the crown and underneath it's dark, the outer tips catch the light
			var s := shade * lerpf(0.62, 1.12, f) * lerpf(0.75, 1.08, clampf(out.y * 0.5 + 0.5, 0.0, 1.0))
			cc.append(Color(s, s, s, sway * (0.4 + 0.6 * f)))
		var y0 := cell.position.y + cell.size.y * (1.0 - f0)
		var y1 := cell.position.y + cell.size.y * (1.0 - f1)
		var x0 := cell.position.x
		var x1 := cell.position.x + cell.size.x
		p.quad(q, nn, cc, [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])
		pos = nxt
		d = (d + Vector3.DOWN * 0.22).normalized()


static func pine(variant: int) -> ArrayMesh:
	if _pines.is_empty():
		for k in VARIANTS:
			_pines.append(_build_pine(k, false))
	return _pines[posmod(variant, VARIANTS)]


## A desert juniper, 1 m tall: a few twisted grey stems under dense dark clumps down to the ground.
static func juniper(variant: int) -> ArrayMesh:
	if _junipers.is_empty():
		for k in VARIANTS:
			var rng := RandomNumberGenerator.new()
			rng.seed = 400 + k * 31
			var bark := Part.new()
			var leaf := Part.new()
			for q in 4:
				var a := TAU * q / 4.0 + rng.randf()
				var foot := Vector3(cos(a), 0, sin(a)) * 0.05 - Vector3.UP * 0.12
				var tip := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.15, 0.35) + Vector3.UP * rng.randf_range(0.45, 0.75)
				var w := Vector3(-sin(a), 0, cos(a)) * 0.03
				for side: Vector3 in [w, w.cross(Vector3.UP)]:
					var c := Color(0.62, 0.56, 0.5, 0.0)
					var out := Vector3(cos(a), 0.2, sin(a))
					bark.quad([foot - side, foot + side, tip + side * 0.4, tip - side * 0.4], [out, out, out, out], [c, c, c, c],
						[Vector2(0, 0), Vector2(0.1, 0), Vector2(0.1, 0.6), Vector2(0, 0.6)])
			var lumps := []
			for q in 15:
				var a := q * 2.4 + rng.randf() * 0.6
				var y := 0.1 + 0.7 * float(q) / 14.0
				var r := rng.randf_range(0.2, 0.55) * (1.1 - y)
				lumps.append([Vector3(cos(a) * r, y, sin(a) * r), rng.randf_range(0.17, 0.27)])
			for l: Array in lumps:
				for q in 22:
					var d := Vector3(rng.randfn(), rng.randfn() * 0.8 + 0.25, rng.randfn()).normalized()
					var at: Vector3 = l[0] + d * float(l[1]) * rng.randf_range(0.35, 1.0)
					var x := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).cross(d).normalized()
					var y := d.cross(x).normalized()
					var s := rng.randf_range(0.05, 0.085)
					var tone := lerpf(0.42, 1.0, clampf(at.y * 0.75 + d.y * 0.25, 0.0, 1.0))
					var cc := Color(tone * 0.5, tone * 0.44, tone * 0.5, 0.2 * at.y)
					var n := (d + Vector3.UP * 0.4).normalized()
					var cell := DARK if rng.randf() < 0.8 else LEAFY
					leaf.quad([at - x * s - y * s, at + x * s - y * s, at + x * s + y * s, at - x * s + y * s], [n, n, n, n], [cc, cc, cc, cc],
						[cell.position + Vector2(0, cell.size.y), cell.end, cell.position + Vector2(cell.size.x, 0), cell.position])
			var m := ArrayMesh.new()
			bark.add_to(m, bark_material())
			leaf.add_to(m, leaf_material())
			_junipers.append(m)
	return _junipers[posmod(variant, VARIANTS)]


static func juniper_transform(base: Vector3, size: float, seed: int) -> Transform3D:
	var k := size * (1.0 + 0.5 * float((seed / 11) % 100) / 100.0)
	var b := Basis(Vector3.UP, float(seed % 6283) * 0.001)
	return Transform3D(b.scaled(Vector3(k * 1.15, k, k * 1.15)), base)


static func far_pine() -> ArrayMesh:
	if _far == null:
		_far = _build_pine(0, true)
	return _far


static func _build_pine(variant: int, far: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 90 + variant * 17
	var bark := Part.new()
	var leaf := Part.new()
	var h := TALL
	var bend := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * 0.35
	var at := func(f: float) -> Vector3:
		return Vector3.UP * h * f + bend * sin(f * PI) + bend * f * 0.6
	var r0 := h * TRUNK
	# grey-brown and rough low down, orange and smoother towards the crown, as Scots pines are
	var low := Color(0.92, 0.86, 0.82, 0.0)
	var high := Color(1.5, 1.12, 0.86, 0.0)
	var pts := []
	var rr := []
	var cc := []
	for f: float in ([-0.02, 0.5, 0.97] if far else [-0.02, 0.025, 0.2, 0.42, 0.62, 0.82, 0.97]):
		pts.append(at.call(f))
		rr.append(r0 * (1.45 if f < 0.0 else lerpf(1.0, 0.22, pow(f, 1.3))))
		cc.append(low.lerp(high, smoothstep(0.25, 0.75, f)))
	_limb(bark, pts, rr, 4 if far else 9, cc)
	var crown: float = [0.52, 0.6, 0.45][variant]          # where the needles start
	var heart: Vector3 = at.call(lerpf(crown, 1.0, 0.45))
	if not far:
		# dead stubs and bare branches on the trunk below the crown
		for k in rng.randi_range(5, 9):
			var f := rng.randf_range(0.2, crown)
			var a := rng.randf() * TAU
			var o: Vector3 = at.call(f)
			var d := Vector3(cos(a), rng.randf_range(-0.1, 0.35), sin(a))
			var l := rng.randf_range(0.25, 1.5)
			var grey := Color(1.0, 0.95, 0.9, 0.0)
			_limb(bark, [o, o + d * l * 0.6, o + d * l + Vector3.UP * l * 0.12], [0.035, 0.022, 0.008], 3, [grey, grey, grey])
	var n := 16 if far else 34
	var gold := 2.39996
	var a0 := rng.randf() * TAU
	for k in n:
		var t := float(k) / (n - 1)
		var f := lerpf(crown, 0.955, pow(t, 0.9)) + rng.randf_range(-0.012, 0.012)
		var a := a0 + gold * k + rng.randf_range(-0.3, 0.3)
		# widest a third of the way up the crown, flat-topped like an old pine
		var reach := lerpf(0.62, 1.0, smoothstep(0.0, 0.3, t)) * lerpf(1.0, 0.5, smoothstep(0.45, 1.0, t))
		var l := reach * rng.randf_range(2.2, 3.4) * (1.35 if far else 1.0)
		var d := Vector3(cos(a), lerpf(0.1, 0.85, t * t) + rng.randf_range(-0.15, 0.2), sin(a)).normalized()
		var o: Vector3 = at.call(f)
		var cell := BOUGH_A if rng.randf() < 0.5 else BOUGH_B
		var sh := rng.randf_range(0.82, 1.1)
		if far:
			_bough(leaf, o - d * 0.5, d, l, rng.randf_range(0.5, 1.0) * (1 if k % 2 else -1), cell, heart, sh, 0.5, 1)
			continue
		if l > 1.8:
			_limb(bark, [o, o + d * l * 0.45], [0.045, 0.02], 3, [high, high])
		_bough(leaf, o, d, l, rng.randf_range(-0.35, 0.35), cell, heart, sh, 0.8)
		_bough(leaf, o + d * l * 0.12, d, l * 0.88, PI * 0.5 + rng.randf_range(-0.4, 0.4), cell, heart, sh, 0.8)
	var m := ArrayMesh.new()
	bark.add_to(m, bark_material())
	leaf.add_to(m, leaf_material())
	return m


## The ground cover mesh: three crossed cards, 1 x 1 m, standing on the origin.
static func cards() -> ArrayMesh:
	if _cards == null:
		var p := Part.new()
		for k in 3:
			var a := PI * k / 3.0 + 0.2
			var s := Vector3(cos(a), 0, sin(a)) * 0.5
			var lean := Vector3(-sin(a), 0, cos(a)) * 0.07
			var q := [-s - lean, s - lean, s + lean + Vector3.UP, -s + lean + Vector3.UP]
			var nn := []
			for e: Vector3 in q:
				nn.append((Vector3(e.x, 0, e.z) * 0.8 + Vector3.UP).normalized())
			var foot := Color(0.55, 0.55, 0.55, 0.0)
			var tip := Color(1.08, 1.08, 1.08, 0.55)
			p.quad(q, nn, [foot, foot, tip, tip], [Vector2(0, 0.985), Vector2(1, 0.985), Vector2(1, 0), Vector2(0, 0)])
		_cards = ArrayMesh.new()
		p.add_to(_cards, leaf_material())
	return _cards


static func multimesh(mesh: ArrayMesh, xf: Array[Transform3D], tint: PackedColorArray, cells: PackedColorArray) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = not cells.is_empty()
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for k in xf.size():
		mm.set_instance_transform(k, xf[k])
		mm.set_instance_color(k, tint[k])
		if not cells.is_empty():
			mm.set_instance_custom_data(k, cells[k])
	return mm


## How tall a map tree stands here (MapScenery's items were sized for the low-poly trees).
static func tree_height(h: float) -> float:
	return 9.5 + h * 0.62


static func tree_transform(base: Vector3, h: float, seed: int) -> Transform3D:
	var k := tree_height(h) / TALL
	var a := float(seed % 6283) * 0.001
	var b := Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, (float((seed / 7) % 100) / 100.0 - 0.5) * 0.045)
	return Transform3D(b.scaled(Vector3(k, k, k)), base)


static func tree_tint(seed: int) -> Color:
	var v := 0.8 + 0.35 * float((seed / 13) % 100) / 100.0
	var y := float((seed / 31) % 100) / 100.0
	return Color(v * lerpf(0.9, 1.12, y), v, v * lerpf(1.02, 0.85, y))


## Trunk collision (the first 6 m: nobody meets more of it).
static func trunk_faces(base: Vector3, h: float) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var r := tree_height(h) * TRUNK
	for s in 6:
		var a := TAU * s / 6
		var b := TAU * (s + 1) / 6
		var p := base + Vector3(cos(a), 0, sin(a)) * r - Vector3.UP * 0.3
		var q := base + Vector3(cos(b), 0, sin(b)) * r - Vector3.UP * 0.3
		var u := Vector3.UP * 6.3
		faces.append_array([p, p + u, q, q, p + u, q + u])
	return faces


## A pine on its own (the Workshop's "tall pine"): its mesh as plain geometry.
static func geo(mesh: ArrayMesh, xf: Transform3D, col: Color) -> TrailRocks.Geo:
	var g := TrailRocks.Geo.new()
	g.collide = false
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for k in range(0, idx.size(), 3):
			g.flat(xf * v[idx[k]], xf * v[idx[k + 1]], xf * v[idx[k + 2]], Vector3.UP, col, col, col)
	return g
