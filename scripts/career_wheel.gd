class_name CareerWheel
extends Node3D
## A bicycle wheel you can take apart, for Evan's stand (career_repair.gd): rim, spokes, hub, a tube
## and a tyre whose near side comes off over the rim a bit at a time. The wheel's in the xy plane,
## its near side toward -z. Angles are clockwise from the top as you look at it (from -z).
##
## What bends does it in the vertex shader from two short arrays, so nothing's rebuilt:
##   open[]  0..1 the near bead lifted off, all the way round
##   side[]  m the rim runs out of true, + away from you

const N := 24                      # numbers round the wheel in each array
const RIM_R := 0.292               # the bead's seat
const MAJOR := 0.322               # the middle of the tyre's section
const TUBE_R := 0.0215
const WIDE := 0.0295               # half the tyre's width, half its height
const HIGH := 0.0335
const BEAD := 140.0                # degrees round the section from the tread to each bead

const SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform int kind = 0;              // 0 metal, 1 tyre, 2 tube
uniform vec3 col : source_color = vec3(0.5);
uniform float rough = 0.4;
uniform float metal = 0.0;
uniform float open[24];
uniform float side[24];
uniform float out_k = 0.0;         // tube: 0 in the tyre .. 1 hanging out of it
uniform float firm = 0.0;          // 0 no air .. 1 hard
varying vec3 lp;
varying float bead;

float at(float a, int which) {
	float x = fract(a / 6.2831853) * 24.0;
	int i = int(floor(x)) % 24;
	int j = (i + 1) % 24;
	float f = smoothstep(0.0, 1.0, fract(x));
	return which == 0 ? mix(open[i], open[j], f) : mix(side[i], side[j], f);
}

float hash(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	float r = length(VERTEX.xy);
	float a = atan(-VERTEX.x, VERTEX.y);
	vec2 o = r > 0.0001 ? VERTEX.xy / r : vec2(0.0, 1.0);
	lp = VERTEX;
	bead = UV2.x;                  // tyre: -1 the near bead .. 0 the tread .. 1 the far one
	float s = at(a, 1) * smoothstep(0.03, 0.29, r);
	VERTEX.z += s;
	VERTEX.xy -= o * abs(s) * 0.7;     // (where it's kinked sideways it's flat too)
	if (kind == 1) {
		float k = at(a, 0) * smoothstep(0.30, 1.0, -bead);
		VERTEX.xy += o * 0.036 * k;
		VERTEX.z -= 0.034 * k * (1.0 + 0.3 * sin(a * 9.0));
		VERTEX.z *= mix(0.94, 1.03, firm);
	} else if (kind == 2) {
		float limp = 1.0 - firm;
		vec2 c = o * 0.322;
		VERTEX.xy = mix(VERTEX.xy, c, 0.35 * limp + 0.06 * limp * sin(a * 13.0));
		VERTEX.z = VERTEX.z * mix(1.0, 0.8, limp) - 0.075 * out_k * (1.0 + 0.35 * sin(a * 3.0 + 1.0));
		VERTEX.y -= 0.10 * out_k * out_k * (0.6 + 0.4 * cos(a));
	}
}

void fragment() {
	vec3 c = col;
	float ro = rough;
	float n = noise(lp * 160.0) * 0.6 + noise(lp * 520.0) * 0.4;
	if (kind == 1) {
		if (FRONT_FACING) {
			float r = length(lp.xy);
			c *= 0.75 + 0.5 * n;
			// the sidewall: moulded rings, and the dust of the road up near the tread
			float ring = smoothstep(0.42, 0.5, abs(bead)) * (0.5 + 0.5 * sin(r * 2600.0));
			c *= 1.0 - 0.25 * ring;
			float dust = smoothstep(0.75, 0.15, abs(bead)) * smoothstep(0.35, 0.75, noise(lp * 34.0));
			c = mix(c, vec3(0.20, 0.155, 0.11), dust * 0.55);
		} else {                       // the casing: brown threads
			float th = 0.5 + 0.5 * sin((atan(lp.x, lp.y) * 320.0 + bead * 90.0));
			c = mix(vec3(0.055, 0.042, 0.032), vec3(0.115, 0.088, 0.062), th * 0.6 + n * 0.4);
			ro = 0.95;
		}
	} else if (kind == 2) {
		c *= 0.8 + 0.4 * n;
		ro = 0.42 + 0.15 * n;
	} else {
		ro = clamp(rough + 0.25 * (noise(lp * vec3(90.0)) - 0.5), 0.05, 1.0);
		c *= 0.9 + 0.2 * n;
	}
	ALBEDO = c;
	ROUGHNESS = ro;
	METALLIC = metal;
}
"""

static var _shader: Shader

var open := PackedFloat32Array()
var side := PackedFloat32Array()
var tyre: MeshInstance3D
var tube: MeshInstance3D
var _mats: Array[ShaderMaterial] = []
var _tyre_m: ShaderMaterial
var _tube_m: ShaderMaterial


func _init() -> void:
	open.resize(N)
	side.resize(N)
	var alloy := _mat(0, Color("#1f2124"), 0.38, 0.55)
	var steel := _mat(0, Color("#a9adb0"), 0.28, 0.9)
	# ---- the rim: a channel, its walls standing up either side
	var prof := [[0.2700, -0.0125], [0.2920, -0.0150], [0.2985, -0.0150], [0.2985, -0.0128], [0.2925, -0.0118], [0.2868, -0.0045],
		[0.2868, 0.0045], [0.2925, 0.0118], [0.2985, 0.0128], [0.2985, 0.0150], [0.2920, 0.0150], [0.2700, 0.0125], [0.2655, 0.0055], [0.2655, -0.0055], [0.2700, -0.0125]]
	prof.reverse()                             # (its faces outward)
	_add("Rim", _lathe(prof, 96), alloy)
	# ---- 32 spokes, crossed, their nipples, the hub
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 32:
		var a := TAU * i / 32.0
		var s := 1.0 if i % 2 else -1.0
		var lead := (0.62 if (i / 2) % 2 else -0.62)
		var hub := Vector3(-sin(a + lead), cos(a + lead), 0) * 0.027 + Vector3(0, 0, s * 0.030)
		var rim := dir(a) * 0.268 + Vector3(0, 0, s * 0.003)
		_rod(st, hub, rim, 0.0010, 5)
		_rod(st, rim.lerp(hub, 0.055), rim, 0.0021, 6)
	for r: Array in [[-0.055, 0.055, 0.0075], [-0.034, 0.034, 0.0155], [-0.0325, -0.0285, 0.0300], [0.0285, 0.0325, 0.0300]]:
		_rod(st, Vector3(0, 0, r[0]), Vector3(0, 0, r[1]), r[2], 24)
	st.generate_normals()
	_add("Spokes", st.commit(), steel)
	# ---- the tyre: its section from bead to bead, knobs standing on it
	_tyre_m = _mat(1, Color("#1b1b1c"), 0.86, 0.0)
	tyre = _add("Tyre", _make_tyre(), _tyre_m)
	_tube_m = _mat(2, Color("#141416"), 0.5, 0.0)
	tube = _add("Tube", _make_tube(), _tube_m)
	show_now()


## The way out from the hub at angle a.
static func dir(a: float) -> Vector3:
	return Vector3(-sin(a), cos(a), 0)


func _mat(kind: int, c: Color, rough: float, metal: float) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("col", c)
	m.set_shader_parameter("rough", rough)
	m.set_shader_parameter("metal", metal)
	_mats.append(m)
	return m


func _add(id: String, mesh: Mesh, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = id
	mi.mesh = mesh
	mi.material_override = m
	mi.extra_cull_margin = 0.15
	mi.visibility_range_end = 40.0
	add_child(mi)
	return mi


## The arrays, to the shaders (after changing them).
func show_now() -> void:
	for m in _mats:
		m.set_shader_parameter("open", open)
		m.set_shader_parameter("side", side)


func set_air(k: float) -> void:
	_tyre_m.set_shader_parameter("firm", k)
	_tube_m.set_shader_parameter("firm", k)


func pull_tube(k: float) -> void:
	_tube_m.set_shader_parameter("out_k", k)


## How far out of true the rim is at its own angle a.
func side_at(a: float) -> float:
	var x := fposmod(a, TAU) / TAU * N
	var i := int(x) % N
	return lerpf(side[i], side[(i + 1) % N], smoothstep(0.0, 1.0, x - floorf(x)))


func worst() -> float:
	var w := 0.0
	for v in side:
		w = maxf(w, absf(v))
	return w


# ------------------------------------------------------------------ meshes

## A section [[r, z], ...] turned all the way round.
static func _lathe(prof: Array, seg: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in seg:
		var a := dir(TAU * k / seg)
		var b := dir(TAU * (k + 1) / seg)
		for i in prof.size() - 1:
			var p: Array = prof[i]
			var q: Array = prof[i + 1]
			var along := Vector2(q[0] - p[0], q[1] - p[1]).normalized()
			for v: Array in [[a, p], [b, p], [b, q], [a, p], [b, q], [a, q]]:
				st.set_normal((v[0] as Vector3) * -along.y + Vector3(0, 0, along.x))
				st.add_vertex((v[0] as Vector3) * float(v[1][0]) + Vector3(0, 0, v[1][1]))
	return st.commit()


static func _on_tyre(ang: float, psi: float, out := 0.0) -> Vector3:
	return dir(ang) * (MAJOR + (HIGH + out) * cos(psi)) + Vector3(0, 0, (WIDE + out) * sin(psi))


static func _make_tyre() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 96
	var rows := 22
	var lim := deg_to_rad(BEAD)
	for k in seg:
		for j in rows:
			for v: Vector2i in [Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 0), Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var ang := TAU * (k + v.x) / seg
				var b := lerpf(-1.0, 1.0, float(j + v.y) / rows)
				var psi := b * lim
				st.set_uv2(Vector2(b, 0))
				st.set_normal((dir(ang) * cos(psi) + Vector3(0, 0, sin(psi))).normalized())
				st.add_vertex(_on_tyre(ang, psi))
	# the knobs: two down the middle in turn, a pair at the shoulders, a small one between
	for i in 64:
		var a := TAU * i / 64.0
		var rows_k: Array = [[-7.0, 0.0062, 0.0105], [7.0, 0.0062, 0.0105]] if i % 2 else [[0.0, 0.0085, 0.0075]]
		rows_k += [[-50.0, 0.0072, 0.0110], [50.0, 0.0072, 0.0110]] if i % 2 else [[-29.0, 0.0056, 0.0085], [29.0, 0.0056, 0.0085]]
		for r: Array in rows_k:
			_knob(st, a, deg_to_rad(r[0]), r[1], r[2])
	return st.commit()


## A block of tread: half as wide as w, as long as l, standing 4 mm.
static func _knob(st: SurfaceTool, ang: float, psi: float, w: float, l: float) -> void:
	var dp := w / (WIDE + 0.002)
	var da := l * 0.5 / (MAJOR + HIGH)
	var c := []
	for h: Array in [[-0.001, 1.0], [0.0042, 0.84]]:
		for s: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			c.append(_on_tyre(ang + s.x * da * h[1], psi + s.y * dp * h[1], h[0]))
	var b := psi / deg_to_rad(BEAD)
	var mid := Vector3.ZERO
	for p: Vector3 in c:
		mid += p / 8.0
	for f: Array in [[4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]:
		var n: Vector3 = (c[f[1]] - c[f[0]]).cross(c[f[3]] - c[f[0]]).normalized()
		var flip: bool = n.dot((c[f[0]] + c[f[2]]) * 0.5 - mid) < 0.0
		if flip:
			n = -n
		for q in ([0, 1, 2, 0, 2, 3] if flip else [0, 2, 1, 0, 3, 2]):
			st.set_uv2(Vector2(b, 0))
			st.set_normal(n)
			st.add_vertex(c[f[q]])


static func _make_tube() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 72
	for k in seg:
		for j in 12:
			for v: Vector2i in [Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 0), Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var ang := TAU * (k + v.x) / seg
				var p := TAU * (j + v.y) / 12.0
				var n := dir(ang) * cos(p) + Vector3(0, 0, sin(p))
				st.set_normal(n)
				st.add_vertex(dir(ang) * 0.319 + n * TUBE_R)
	return st.commit()


static func _rod(st: SurfaceTool, p: Vector3, q: Vector3, r: float, sides: int) -> void:
	var d := (q - p).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
	var v := d.cross(u)
	st.set_smooth_group(-1)
	for k in sides:
		var a := u * cos(TAU * k / sides) + v * sin(TAU * k / sides)
		var b := u * cos(TAU * (k + 1) / sides) + v * sin(TAU * (k + 1) / sides)
		for w: Vector3 in [p + a * r, q + b * r, p + b * r, p + a * r, q + a * r, q + b * r, p, p + a * r, p + b * r, q, q + b * r, q + a * r]:
			st.add_vertex(w)
