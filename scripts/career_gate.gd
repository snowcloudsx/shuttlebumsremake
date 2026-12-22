class_name CareerGate
extends Node3D
## What chapter 2 leaves lying about the land, each on its own flag, none of it there without one:
##   gate_cars  how many cars are parked at the farm gate (0..6)
##   notice     the state's notice on the gate's post, and tape across the gate
##   bar_end    "berm" (chapter 1's) | "gone": a hole the size of a fist where it was
##   can        the can in the cane at the Pit's run-out: the next back tyre through there finds it
##   lip        "rutted" on dry ground: other people's ruts in it too
##   traffic    how many cars drive Main Street (0..3, CareerTraffic)
##   drone      a camera drone over the Pit (CareerDrone)
##   worn       strangers have found Unit Nine: trodden paths, the rise sat bare, what they left there
##   rained     it rained in the night: the lip's wet, the rest is drying
## CareerLandProps makes it. Four times a second it looks at the flags and remakes what changed.
## Tests, with or without the story: `-- --pit --season dry --land "gate_cars=6,notice=1,can=1"`.

const PLATES := {                     # [ground, band] : told apart by colour (their words: CareerSeason.SCRIPT)
	"ma": [Color("#e4e3dd"), Color("#a3282a")], "ny": [Color("#e9e6da"), Color("#1f3563")],
	"ct": [Color("#a9c3da"), Color("#27406e")], "vt": [Color("#2f6b45"), Color("#e6e9e2")]}
const CAN_NEAR := 2.4                 # m from it, across the run-out, a back wheel picks it up

var props: CareerLandProps
var world: CareerWorld
var _shown := {}
var _made := {}                       # flag -> what stands for it
var _poll := 0.0
var _args := {}
var _can_at := Vector3.ZERO
var _ruts_due := false              # (the ground only takes ruts near the rider: RutField's window)
var _was := {}                        # cell -> its [height, dirt] before it was worn


static func create(p: CareerLandProps) -> CareerGate:
	var g := CareerGate.new()
	g.name = "CareerGate"
	g.props = p
	return g


func _ready() -> void:
	world = props.get_parent() as CareerWorld
	var a := OS.get_cmdline_user_args()
	if a.has("--land"):
		for f in a[a.find("--land") + 1].split(","):
			var kv := f.split("=")
			_args[kv[0]] = kv[1] if kv.size() > 1 else "1"


func _flag(k: String, none: Variant) -> Variant:
	return _args[k] if _args.has(k) else Career.flag(k, none)


static func _on(v: Variant) -> bool:
	return str(v) in ["1", "true"]


func _process(dt: float) -> void:
	_poll -= dt
	if _poll > 0.0:
		return
	_poll = 0.25
	if _ruts_due and world and Vector2(world.bike.global_position.x - CareerPit.X, world.bike.global_position.z - CareerPit.at(float(CareerPit.jump("pit_stepdown")["lip"])).y).length() < 21.0:
		_ruts_due = false
		_ruts()
	var want := {
		"gate_cars": clampi(int(str(_flag("gate_cars", 0))), 0, CareerMap.GATE_CARS.size()) if CareerSeason.dry() else 0,
		"notice": _on(_flag("notice", false)),
		"bar_end": str(_flag("bar_end", "berm")),
		"can": _on(_flag("can", false)),
		"lip": CareerSeason.dry() and str(_flag("lip", "")) == "rutted" and int(str(_flag("dig_cuts", 0))) < CareerDig.CUTS,
		"traffic": clampi(int(str(_flag("traffic", 0))), 0, 3),
		"drone": _on(_flag("drone", false)),
		"worn": CareerSeason.dry() and _on(_flag("worn", false)),
		"rained": CareerSeason.rained()}
	for k: String in want:
		if _shown.get(k, _none(k)) == want[k]:
			continue
		_shown[k] = want[k]
		if k == "lip":
			_ruts_due = want[k]
			if not want[k]:
				_fill_ruts()
			continue
		if k == "worn" and not want[k]:
			_unwear()
		if _made.has(k):
			(_made[k] as Node).queue_free()
			_made.erase(k)
		_show(k, want[k])


static func _none(k: String) -> Variant:
	return {"gate_cars": 0, "traffic": 0, "bar_end": "berm"}.get(k, false)


func _show(k: String, v: Variant) -> void:
	if k == "rained" and world:                        # (the lip's wet or it isn't, and so's the sky)
		world._show_wet()
		world._show_sky()
		return
	if k == "bar_end":
		props.bar_end.visible = str(v) == "berm"
	if typeof(v) == TYPE_BOOL and not v or typeof(v) == TYPE_INT and v == 0 or str(v) == "berm":
		return
	var root := Node3D.new()
	root.name = k
	match k:
		"gate_cars":
			for i in int(v):
				_car(root, CareerMap.GATE_CARS[i])
		"notice": _notice(root)
		"bar_end": _hole(root)
		"can": _can(root)
		"traffic": root.add_child(CareerTraffic.create(world, int(v)))
		"drone": root.add_child(CareerDrone.create(world))
		"worn": _worn(root)
	add_child(root)
	_made[k] = root


# ------------------------------------------------------------------ the cars

## One of CareerMap.GATE_CARS: [x, z, yaw, kind, colour, state, a bike rack on the back].
func _car(root: Node3D, c: Array) -> void:
	var k := CareerKit.new()
	var state: String = c[5]
	CareerTown.car(k, c[3], Color(str(c[4])), PLATES[state])
	if c[6]:
		_rack(k, 2.55 if c[3] == "pickup" else 2.25)
	var at := props._ground(c[0], c[1])
	var b := Basis(Vector3.UP, c[2])
	# (tilted with the ground it stands on)
	var n := Vector3.UP
	var nose := props._ground(c[0] - b.z.x * 1.4, c[1] - b.z.z * 1.4)
	var tail := props._ground(c[0] + b.z.x * 1.4, c[1] + b.z.z * 1.4)
	var left := props._ground(c[0] - b.x.x * 0.75, c[1] - b.x.z * 0.75)
	var right := props._ground(c[0] + b.x.x * 0.75, c[1] + b.x.z * 0.75)
	n = (tail - nose).cross(right - left).normalized()
	var z := (tail - nose).normalized()
	var car := k.finish(root, "Car", Transform3D(Basis(n.cross(z).normalized(), n, z).orthonormalized(),
		(nose + tail + left + right) * 0.25 - Vector3.UP * 0.015), 260.0)
	plate_words(car, c[3], state, c[7])
	if state == "vt":                                  # "and it belongs to a rental": the lot's bar code in its back glass
		_barcode(car)


## A car's two plates: its state along the top, its number.
static func plate_words(car: Node3D, kind: String, state: String, number: String) -> void:
	var l := 2.55 if kind == "pickup" else 2.25
	var y := (0.42 if kind == "pickup" else 0.32) + 0.09
	for e: float in [-1.0, 1.0]:
		var face := Transform3D(Basis(Vector3.UP, PI if e < 0.0 else 0.0), Vector3(0, y, e * (l + 0.0985)))
		_fit(car, str(CareerSeason.SCRIPT["plates"][state]), face * Transform3D(Basis(), Vector3(0, 0.055, 0)), 0.2, 0.017, PLATES[state][0])
		_fit(car, number, face * Transform3D(Basis(), Vector3(0, -0.006, 0)), 0.25, 0.066, PLATES[state][1])


## The rental lot's sticker, low in the corner of a wagon's back glass and of its rear side window.
func _barcode(car: Node3D) -> void:
	var g := CareerLandProps._geo()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var a := Vector3(0.70, 1.44, 1.75)                   # (the back glass: CareerTown.car's C and D)
	var b := Vector3(0.81, 0.92, 2.15)
	var down := (b - a).normalized()
	var out := Vector3(0, 0.4, 0.52).normalized()
	for spot: Transform3D in [Transform3D(Basis(Vector3.RIGHT, out.cross(Vector3.RIGHT).normalized(), out), Vector3(-0.52, 1.00, 2.09) + out * 0.006),
			Transform3D(Basis(Vector3(0, 0, -1), Vector3(-0.2, 0.98, 0).normalized(), Vector3(0.98, 0.2, 0).normalized()), Vector3(0.80, 1.02, 1.72) + Vector3(0.012, 0, 0))]:
		_sheet(g, spot, Vector2(0.15, 0.065), Color(0.93, 0.93, 0.91))
		var x := -0.062
		while x < 0.06:
			var w := rng.randf_range(0.0016, 0.006)
			_sheet(g, spot * Transform3D(Basis(), Vector3(x + w * 0.5, 0.006, 0.001)), Vector2(w, 0.038), Color(0.07, 0.07, 0.08))
			x += w + rng.randf_range(0.002, 0.006)
	car.add_child(_instance(g.mesh(CareerLandProps.flat_material(0.6)), 40.0))


## A hitch rack folded out behind, its trays empty: their bikes are in the Pit.
static func _rack(k: CareerKit, l: float) -> void:
	var c := Color("#1c1d1f")
	k.rod("in_paint", c, Vector3(0, 0.25, l - 0.2), Vector3(0, 0.25, l + 0.80), 0.03, 6)          # (low: the plate's over it)
	for z: float in [0.40, 0.74]:
		k.box("in_paint", c, Vector3(-0.74, 0.25, l + z - 0.05), Vector3(0.74, 0.29, l + z + 0.05))
		for s: float in [-1.0, 1.0]:
			k.ring("in_paint", c, Vector3(s * 0.57, 0.40, l + z), Vector3(1, 0, 0), 0.13, 0.012, 12, 4)
			k.box("in_paint", Color("#8d1f1a"), Vector3(s * 0.74 - 0.012, 0.25, l + z - 0.05), Vector3(s * 0.74 + 0.012, 0.29, l + z + 0.05))


# ------------------------------------------------------------------ the notice and the tape

const NOTICE := Vector2(0.38, 0.27)
const PRINTOUT := Vector2(0.36, 0.42)
const FILM := Vector2(0.43, 0.74)

## The print-out under the notice's plastic, blank paper until the story sets its picture
## (material_override's albedo_texture; PRINTOUT is its size in metres). Null while there's no notice.
var printout: MeshInstance3D


## The middle of the plastic, facing the road (its +z side is read).
func notice_at() -> Transform3D:
	return Transform3D(Basis.looking_at(props.gate_way), props.gate_posts[1] - props.gate_way * 0.128 + Vector3.UP * 0.53)


## A line of words no wider than w and no higher than h (m).
static func _fit(to: Node3D, words: String, xf: Transform3D, w: float, h: float, c: Color) -> Label3D:
	var l := CareerLandProps.text(to, words, xf, 48, c)
	var f := l.font if l.font else ThemeDB.fallback_font
	var px := f.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size).x
	l.pixel_size = minf(w / maxf(px, 1.0), h / (l.font_size * 0.72))
	return l


func _notice(root: Node3D) -> void:
	var xf := notice_at()
	var g := CareerLandProps._geo()
	# the state's notice at the top, the print-out it's about tucked behind its lower edge; a screw through
	# each corner of the plastic, and two staples in the print-out
	var top := xf * Transform3D(Basis(), Vector3(0, (FILM.y - NOTICE.y) * 0.5 - 0.02, 0.002))
	_sheet(g, top, NOTICE, Color(0.93, 0.925, 0.89))
	for y: float in [NOTICE.y * 0.5 - 0.012, -NOTICE.y * 0.5 + 0.012]:
		_sheet(g, top * Transform3D(Basis(), Vector3(0, y, 0.0008)), Vector2(NOTICE.x - 0.02, 0.006), Color(0.17, 0.27, 0.20))
	for s: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		_screw(g, xf * Transform3D(Basis(), Vector3(s.x * (FILM.x * 0.5 - 0.013), s.y * (FILM.y * 0.5 - 0.013), 0.007)))
	printout = _instance(QuadMesh.new(), 60.0)
	(printout.mesh as QuadMesh).size = PRINTOUT
	var pm := CareerLandProps.flat_material(0.85)
	pm.vertex_color_use_as_albedo = false
	pm.albedo_color = Color(0.88, 0.875, 0.85)
	printout.material_override = pm
	printout.transform = xf * Transform3D(Basis(Vector3.BACK, -0.012), Vector3(0.004, -(FILM.y - PRINTOUT.y) * 0.5 + 0.02, 0.0))
	root.add_child(printout)
	for s: float in [-0.12, 0.13]:
		_sheet(g, printout.transform * Transform3D(Basis(), Vector3(s, -PRINTOUT.y * 0.5 + 0.014, 0.0012)), Vector2(0.012, 0.0018), Color(0.62, 0.63, 0.64))
	var paper := CareerLandProps.flat_material(0.8)
	root.add_child(_instance(g.mesh(paper), 90.0))
	var film := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = FILM
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.97, 1.0, 0.13)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.08
	m.metallic_specular = 0.7
	q.material = m
	film.mesh = q
	film.transform = xf * Transform3D(Basis(), Vector3(0, 0, 0.005))
	film.visibility_range_end = 60.0
	root.add_child(film)
	var words: Array = CareerSeason.SCRIPT["notice"]
	for k in words.size():
		_fit(root, words[k], top * Transform3D(Basis(), Vector3(0, [0.075, 0.0, -0.075][k], 0.0012)), NOTICE.x - 0.04, [0.03, 0.05, 0.03][k], Color(0.10, 0.11, 0.11))
	root.add_child(_tape())


static func _screw(g: TrailRocks.Geo, xf: Transform3D) -> void:
	var c := Color(0.50, 0.50, 0.49)
	for k in 8:
		var a := TAU * k / 8.0
		var b := TAU * (k + 1) / 8.0
		g.flat(xf * Vector3(0, 0, 0.003), xf * Vector3(cos(a) * 0.008, sin(a) * 0.008, 0), xf * Vector3(cos(b) * 0.008, sin(b) * 0.008, 0), xf.basis.z, c.lightened(0.2), c, c)


static func _sheet(g: TrailRocks.Geo, xf: Transform3D, size: Vector2, c: Color) -> void:
	var h := size * 0.5
	var p := [xf * Vector3(-h.x, -h.y, 0), xf * Vector3(h.x, -h.y, 0), xf * Vector3(h.x, h.y, 0), xf * Vector3(-h.x, h.y, 0)]
	g.flat(p[0], p[1], p[2], xf.basis.z, c, c, c)
	g.flat(p[0], p[2], p[3], xf.basis.z, c, c, c)


func _instance(mesh: Mesh, far := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.visibility_range_end = far
	return mi


## Yellow tape from post to post, twice, its ends loose. It moves in the wind (UV.x: along it, UV.y:
## how free that bit is).
func _tape() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := props.gate_posts[0]
	var b := props.gate_posts[1]
	var out := -props.gate_way * 0.115
	for run: Array in [[1.04, 0.92, 0.16], [0.62, 0.78, 0.10]]:
		_strip(st, a + out + Vector3.UP * float(run[0]), b + out + Vector3.UP * float(run[1]), float(run[2]), 22, false)
	for e: Array in [[a, 1.02], [a, 0.60]]:                # (both at the far post: nothing hangs over the notice)
		var from: Vector3 = (e[0] as Vector3) + out + Vector3.UP * float(e[1])
		_strip(st, from, from - props.gate_way * 0.22 + Vector3.DOWN * 0.52, 0.0, 7, true)
	st.generate_normals()
	var mi := _instance(st.commit(), 160.0)
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = TAPE
	m.shader = sh
	mi.material_override = m
	mi.extra_cull_margin = 1.0
	return mi


static func _strip(st: SurfaceTool, a: Vector3, b: Vector3, sag: float, n: int, loose: bool) -> void:
	const H := 0.0375
	var d := (b - a).normalized()
	var up := (Vector3.UP - d * d.y).normalized() if not loose else d.cross(Vector3.UP).normalized()
	for k in n:
		var q: Array = []
		for i in 2:
			var u := float(k + i) / n
			var c := a.lerp(b, u) - Vector3.UP * sag * 4.0 * u * (1.0 - u)
			var free := u * u if loose else 4.0 * u * (1.0 - u)
			for s: float in [-1.0, 1.0]:
				q.append([c + up * s * H, Vector2(u * a.distance_to(b), free)])
		for v: int in [0, 1, 3, 0, 3, 2]:
			st.set_uv(q[v][1])
			st.add_vertex(q[v][0])


const TAPE := """shader_type spatial;
render_mode cull_disabled;
void vertex() {
	float t = TIME * 5.2 + UV.x * 2.6;
	float gust = 0.55 + 0.45 * sin(TIME * 0.7) * sin(TIME * 0.31 + 1.0);
	VERTEX += NORMAL * (sin(t) * 0.075 + sin(t * 2.3 + 1.0) * 0.03) * UV.y * gust;
	VERTEX.y += sin(t * 1.4) * 0.018 * UV.y * gust;
}
void fragment() {
	ALBEDO = vec3(0.83, 0.60, 0.035);
	ROUGHNESS = 0.42;
	BACKLIGHT = vec3(0.35, 0.25, 0.02);
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}"""


# ------------------------------------------------------------------ the hole, the can, the ruts

## A frame lying on the ground at p.
func _lying(p: Vector3) -> Transform3D:
	var t := props.terrain
	var n := Vector3(t.get_height(p.x - 0.5, p.z) - t.get_height(p.x + 0.5, p.z), 1.0, t.get_height(p.x, p.z - 0.5) - t.get_height(p.x, p.z + 0.5)).normalized()
	var x := n.cross(Vector3.BACK).normalized()
	return Transform3D(Basis(x, n, x.cross(n)), p)


## Somebody dug the bar end out: a hole you could put a fist in, the dirt thrown out round it. The
## ground can't be opened that small, so it's a patch on it that you look down into (HOLE).
func _hole(root: Node3D) -> void:
	var xf := _lying(props.bar_end_at)
	var inv := xf.affine_inverse()
	var t := props.terrain
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N := 10
	const R := 0.24
	var at := func(i: int, j: int) -> Vector3:
		var q: Vector3 = xf * Vector3((float(i) / N - 0.5) * 2.0 * R, 0.0, (float(j) / N - 0.5) * 2.0 * R)
		return inv * Vector3(q.x, t.get_height(q.x, q.z) + 0.004, q.z)
	st.set_color(Color.WHITE)
	st.set_normal(Vector3.UP)
	for j in N:
		for i in N:
			for v: Vector3 in [at.call(i, j), at.call(i + 1, j), at.call(i + 1, j + 1), at.call(i, j), at.call(i + 1, j + 1), at.call(i, j + 1)]:
				st.add_vertex(v)
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = HOLE
	for k in ["ff_sand", "ff_tread"]:
		var v: Variant = t._mat.get_shader_parameter(k)
		if v != null:
			m.set_shader_parameter(k, v)
	var patch := _instance(st.commit(), 60.0)
	patch.transform = xf
	patch.material_override = m
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(patch)
	# crumbs, most of them thrown one way
	var rng := RandomNumberGenerator.new()
	rng.seed = 408
	var g := CareerLandProps._geo()
	for k in 46:
		var a := rng.randfn(0.8, 0.85)
		var far := 0.09 + absf(rng.randfn(0.0, 0.13))
		var s := rng.randf_range(0.004, 0.011) * (1.5 if rng.randf() < 0.15 else 1.0)
		var q := xf * Vector3(cos(a) * far, 0.0, sin(a) * far)
		q.y = t.get_height(q.x, q.z) + s * 0.35
		_crumb(g, rng, q, s, Color(0.40, 0.345, 0.275).lerp(Color(0.27, 0.225, 0.175), rng.randf()))
	root.add_child(_instance(g.mesh(CareerLandProps.flat_material(0.97, 0.12)), 30.0))


## A lump of dirt: six sides, none of them true.
static func _crumb(g: TrailRocks.Geo, rng: RandomNumberGenerator, p: Vector3, s: float, c: Color) -> void:
	var top := p + Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.6, 0.95), rng.randf_range(-0.3, 0.3)) * s
	var ring: Array[Vector3] = []
	var turn := rng.randf() * TAU
	for k in 6:
		var a := turn + TAU * k / 6.0
		ring.append(p + Vector3(cos(a), rng.randf_range(-0.15, 0.35), sin(a)) * s * rng.randf_range(0.75, 1.15))
	for k in 6:
		var u := ring[k]
		var v := ring[(k + 1) % 6]
		var shade := c * rng.randf_range(0.88, 1.1)
		var out := (u + v) * 0.5 - p + Vector3.UP * s * 0.4
		g.flat(u, v, top, out, shade, shade, shade)
		var u2 := Vector3(u.x, p.y - s, u.z)
		var v2 := Vector3(v.x, p.y - s, v.z)
		g.flat(u, v, v2, out, shade * 0.8, shade * 0.8, shade * 0.6)
		g.flat(u, v2, u2, out, shade * 0.8, shade * 0.6, shade * 0.6)


## Looking down a hole in the ground: the eye's line is followed into it, and what it meets is lit
## as its own slope, the same dirt as round it but fresher and damper the deeper it goes.
const HOLE := """shader_type spatial;
render_mode blend_mix, depth_draw_never;
uniform sampler2D ff_sand : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 ff_tread : source_color = vec3(0.53, 0.468, 0.385);
varying vec3 at;
varying vec3 eye;
float h2(vec2 p) { uvec2 q = uvec2(ivec2(p) + 4096) * uvec2(1597334673u, 3812015801u); return float((q.x ^ q.y) * 1597334673u) / 4294967295.0; }
float ns(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1.0, 0.0)), f.x), mix(h2(i + vec2(0.0, 1.0)), h2(i + vec2(1.0, 1.0)), f.x), f.y); }
// how high the dirt is (m) at p: the hole, the scrape round it, the heap thrown out on one side
float high(vec2 p) {
	float wob = ns(p * 46.0 + 9.0) - 0.5;
	float r = length(p * vec2(1.0, 0.86)) + wob * 0.020;
	float deep = 1.0 - smoothstep(0.034, 0.064, r);
	float scrape = 1.0 - smoothstep(0.05, 0.115, r);
	vec2 q = p - vec2(0.088, 0.092);
	float heap = exp(-dot(q, q) * 190.0) * (0.6 + 0.8 * ns(p * 70.0));
	return -0.105 * deep - 0.010 * scrape + 0.020 * heap + (ns(p * 160.0) - 0.5) * 0.005 * (scrape + heap);
}
void vertex() {
	at = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	VERTEX += normalize(eye - VERTEX) * 0.006;      // (a hair nearer than it is, so it doesn't fight with the ground)
}
void fragment() {
	vec3 d = normalize(at - eye);
	float down = max(-d.y, 0.12);
	vec3 p = vec3(at.x, 0.022, at.z) - d / down * 0.022;
	vec3 st = d / down * (0.140 / 28.0);
	for (int i = 0; i < 28; i++) {
		if (p.y <= high(p.xz)) { break; }
		p += st;
	}
	vec3 over = p - st;                             // (between the last step above it and the first one under)
	for (int i = 0; i < 6; i++) {
		vec3 mid = (over + p) * 0.5;
		if (mid.y <= high(mid.xz)) { p = mid; } else { over = mid; }
	}
	const float GAP = 0.004;
	float h = high(p.xz);
	vec3 n = normalize(vec3(high(p.xz - vec2(GAP, 0.0)) - high(p.xz + vec2(GAP, 0.0)), 2.0 * GAP, high(p.xz - vec2(0.0, GAP)) - high(p.xz + vec2(0.0, GAP))));
	vec3 w = (MODEL_MATRIX * vec4(p.x, 0.0, p.z, 1.0)).xyz;
	// (down the sides the picture runs with the depth, or it would smear)
	float steep = smoothstep(0.35, 0.75, length(n.xz));
	vec3 sand = mix(texture(ff_sand, w.xz / 0.9).rgb, texture(ff_sand, vec2(atan(p.z, p.x) * 0.07, p.y * 1.6)).rgb, steep);
	vec3 avg = textureLod(ff_sand, vec2(0.5), 12.0).rgb;
	float turned = 1.0 - smoothstep(0.09, 0.19, length(p.xz - vec2(0.03, 0.03)) + (ns(p.xz * 38.0) - 0.5) * 0.09);
	float fresh = clamp(max(turned, smoothstep(0.0, -0.02, h)) + smoothstep(0.003, 0.012, h) * 0.6, 0.0, 1.0);
	float shut = exp(min(h + 0.006, 0.0) * 62.0);   // the light that gets down there
	vec3 dirt = mix(vec3(1.0), sand / max(avg, vec3(0.02)), 0.75) * ff_tread;
	ALBEDO = dirt * mix(vec3(1.0), vec3(0.56, 0.50, 0.45), fresh) * mix(0.05, 1.0, shut);
	NORMAL = normalize((VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * mix(vec3(0.0, 1.0, 0.0), n, 0.8), 0.0)).xyz);
	AO = shut;
	AO_LIGHT_AFFECT = 0.8;
	ROUGHNESS = 0.97;
	SPECULAR = 0.12;
	float r = length(at.xz) + (ns(at.xz * 60.0) - 0.5) * 0.05;
	ALPHA = clamp(max(max(1.0 - smoothstep(0.095, 0.15, r), smoothstep(0.003, 0.010, h)), turned * 0.85), 0.0, 1.0) * (1.0 - smoothstep(0.20, 0.235, length(at.xz)));
}"""


## The can: crushed flat, its torn edge up, in cane that's come up at the side of the run-out.
func _can(root: Node3D) -> void:
	var a := CareerPit.at(float(CareerPit.layout()["end"]) + 7.0, 1.5)
	_can_at = props._ground(a.x, a.y)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var cane := CareerLandProps._geo()
	for k in 5:
		_canes(cane, rng, a + Vector2(rng.randf_range(0.3, 1.9), rng.randf_range(-1.3, 1.3)))
	root.add_child(_instance(cane.mesh(CareerPitScenery.material()), 120.0))
	var g := CareerLandProps._geo()
	var xf := _lying(_can_at + Vector3.UP * 0.012) * Transform3D(Basis(Vector3.UP, 0.7), Vector3.ZERO)
	_crushed(g, xf)
	root.add_child(_instance(g.mesh(_tin()), 40.0))


static func _canes(g: TrailRocks.Geo, rng: RandomNumberGenerator, p: Vector2) -> void:
	var t: Terrain = WeatherGround.terrain
	for k in rng.randi_range(8, 13):
		var q := p + Vector2(rng.randfn(0.0, 0.26), rng.randfn(0.0, 0.26))
		var at := Vector3(q.x, t.get_height(q.x, q.y) - 0.02, q.y)
		var lean := Vector3(rng.randfn(0.0, 0.5), 0.0, rng.randfn(0.0, 0.5))
		var h := rng.randf_range(0.55, 1.25)
		var col := Color(0.44, 0.23, 0.17).lerp(Color(0.56, 0.44, 0.31), rng.randf())
		var r := rng.randf_range(0.0032, 0.0052)
		var last := at
		for i in range(1, 9):                            # (up, over, and its tip hanging)
			var u := i / 8.0
			var nxt := at + lean * u * u * h * 1.2 + Vector3.UP * h * (u - 0.42 * u * u * u)
			CareerPitScenery.limb(g, last, nxt, r * (1.25 - (u - 0.125) * 0.8), r * (1.25 - u * 0.8), col)
			if i > 2 and rng.randf() < 0.55:              # a side shoot, a bud just broken at its end
				var out := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(0.3, 0.9), rng.randf_range(-1.0, 1.0)).normalized() * rng.randf_range(0.04, 0.14)
				CareerPitScenery.limb(g, nxt, nxt + out, r * 0.6, r * 0.35, col)
				CareerPitScenery.limb(g, nxt + out, nxt + out * 1.18, 0.0042, 0.001, Color(0.47, 0.52, 0.22).lerp(Color(0.60, 0.25, 0.20), rng.randf()))
			last = nxt


# ------------------------------------------------------------------ the back of the Pit, found

## Unit Nine a couple of weeks after everybody heard: a path trodden in from the start down the side of
## the line to the rise, the rise sat bare where they hang their feet over, a push-up track on the other
## side, and what they couldn't be bothered to carry out.
func _worn(root: Node3D) -> void:
	var gap := CareerUnit9.jump("unit9_brook")
	var lip := float(gap["lip"])
	var rng := RandomNumberGenerator.new()
	rng.seed = 41000
	var ways: Array = []                               # [points, m wide each side, how bare]
	var down := PackedVector2Array()
	var s := 3.0
	while s < lip + 3.0:
		down.append(CareerUnit9.at(s, lerpf(3.4, 7.7, smoothstep(6.0, 40.0, s)) + 0.45 * sin(s * 0.21) + 0.25 * sin(s * 0.53)))
		s += 0.6
	ways.append([down, 0.55, 0.62])
	var up := PackedVector2Array()
	s = float(gap["end"]) + 9.0
	while s > lip + 6.0:                                # round the end of the landing and back over the brook's narrow bit
		up.append(CareerUnit9.at(s, 5.6 + 0.4 * sin(s * 0.4)))
		s -= 0.6
	ways.append([up, 0.45, 0.5])
	var back := PackedVector2Array()
	s = lip - 4.0
	while s > 12.0:
		back.append(CareerUnit9.at(s, -(4.1 + 0.5 * sin(s * 0.17) + 0.2 * sin(s * 0.6))))
		s -= 0.6
	ways.append([back, 0.4, 0.45])
	var sat := PackedVector2Array()                    # where they sit (CareerCast._rise)
	for i in 5:
		sat.append(CareerUnit9.at(lip - 7.5 + 2.1 * i + 0.5 * sin(i * 2.3), 6.9))
	ways.append([sat, 0.9, 0.72])
	_wear(ways)
	var bits := CareerLandProps._geo()
	for k in 7:                                        # two more cans, wrappers, a bottle cap or three
		var p := CareerUnit9.at(lip - 9.0 + k * 1.75 + rng.randf_range(-0.5, 0.5), 7.9 + rng.randf_range(-0.7, 1.1))
		var at := _lying(props._ground(p.x, p.y, 0.012)) * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3.ZERO)
		match k % 3:
			0: _crushed(bits, at, k)
			1:
				var foil: Color = [Color(0.72, 0.24, 0.16), Color(0.75, 0.70, 0.22), Color(0.20, 0.36, 0.55)][k % 3]
				for q in 3:
					_sheet(bits, at * Transform3D(Basis(Vector3.RIGHT, -PI / 2 + rng.randf_range(-0.3, 0.3)) * Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)),
						Vector3((q - 1) * 0.03, 0.012, 0)), Vector2(0.034, 0.055), foil.lightened(0.12 * q))
			2:
				for q in 8:
					var u := TAU * q / 8.0
					var u1 := TAU * (q + 1) / 8.0
					bits.flat(at * Vector3(0, 0.008, 0), at * Vector3(cos(u) * 0.016, 0.004, sin(u) * 0.016), at * Vector3(cos(u1) * 0.016, 0.004, sin(u1) * 0.016), at.basis.y,
						Color(0.80, 0.80, 0.78), Color(0.55, 0.12, 0.10), Color(0.55, 0.12, 0.10))
	root.add_child(_instance(bits.mesh(_tin()), 45.0))


## Trodden bare, in the ground itself (its dirt, as the old way in has it): patchy, as feet leave it.
func _wear(ways: Array) -> void:
	var t := props.terrain
	var n := FastNoiseLite.new()
	n.seed = 77
	n.frequency = 0.16
	var bare := {}
	for w: Array in ways:
		var pts: PackedVector2Array = w[0]
		for k in pts.size():
			for j in range(roundi(pts[k].y) - 2, roundi(pts[k].y) + 3):
				for i in range(roundi(pts[k].x) - 2, roundi(pts[k].x) + 3):
					var off := maxf(Vector2(i, j).distance_to(pts[k]) - float(w[1]), 0.0)
					var amt := float(w[2]) * (1.0 - smoothstep(0.0, 0.75, off)) * (0.84 + 0.5 * n.get_noise_2d(i, j))
					var idx := (j + int(Terrain.HALF)) * Terrain.N + i + int(Terrain.HALF)
					bare[idx] = maxf(float(bare.get(idx, 0.0)), amt)
	for idx: int in bare:
		if float(bare[idx]) > t.dirt[idx] + 0.02:
			_was[idx] = t.dirt[idx]
			t.set_cell(idx, t.heights[idx], bare[idx])
	world._refresh_ground()


func _unwear() -> void:
	for idx: int in _was:
		props.terrain.set_cell(idx, props.terrain.heights[idx], _was[idx])
	_was = {}
	world._refresh_ground()


static func _tin() -> StandardMaterial3D:
	var m := CareerLandProps.flat_material(0.3, 0.7)
	m.metallic = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## An energy drink can stamped flat at xf, lying on its +y, long way along z: black, a slash of colour
## across it, bare metal where the print's cracked, and one side torn open with its edge standing up.
static func _crushed(g: TrailRocks.Geo, xf: Transform3D, kind := 0) -> void:
	const NX := 20
	const NZ := 34
	const L := 0.128
	const W := 0.088
	var n := FastNoiseLite.new()
	n.seed = 30 + kind
	n.frequency = 34.0
	var print_col: Color = [Color(0.42, 0.72, 0.13), Color(0.78, 0.16, 0.10), Color(0.16, 0.42, 0.74)][kind % 3]
	var pts: Array[Vector3] = []
	var cols: Array[Color] = []
	for j in NZ + 1:
		for i in NX + 1:
			var u := (float(i) / NX - 0.5) * 2.0
			var v := (float(j) / NZ - 0.5) * 2.0
			var pinch := 1.0 - 0.20 * exp(-pow((v + 0.08) * 3.0, 2.0)) - 0.10 * v * v      # (stamped in the middle)
			var x := u * W * 0.5 * pinch + 0.004 * v
			var z := v * L * 0.5 + 0.005 * sin(u * 2.4)
			var y := 0.007 * (1.0 - u * u) + 0.0065 * n.get_noise_2d(x, z) + 0.004 * absf(sin(v * 7.0 + u * 2.0)) * (1.0 - absf(u))
			var torn := smoothstep(0.55, 1.0, u) * smoothstep(0.75, 0.25, absf(v - 0.12))
			y += torn * (0.027 + 0.011 * sin(v * 21.6) + 0.006 * sin(v * 40.8))            # its torn edge, facing up
			pts.append(xf * Vector3(x - torn * 0.012, y + 0.002, z))
			var c := Color(0.055, 0.058, 0.064)
			c = c.lerp(print_col, smoothstep(0.30, 0.22, absf(u * 0.9 + v * 0.75 + 0.12 * sin(v * 9.0))))
			c = c.lerp(Color(0.70, 0.71, 0.72), maxf(smoothstep(0.30, 0.42, n.get_noise_2d(u * 0.06 + 3.0, v * 0.06)),
				smoothstep(0.66, 0.78, u) * smoothstep(0.66, 0.54, absf(v - 0.12))))
			c = c.lerp(Color(0.62, 0.63, 0.64), smoothstep(0.84, 0.90, absf(v)))           # the rim at each end
			cols.append(c)
	for j in NZ:
		for i in NX:
			var q := [j * (NX + 1) + i, j * (NX + 1) + i + 1, (j + 1) * (NX + 1) + i + 1, (j + 1) * (NX + 1) + i]
			g.flat(pts[q[0]], pts[q[1]], pts[q[2]], xf.basis.y, cols[q[0]], cols[q[1]], cols[q[2]])
			g.flat(pts[q[0]], pts[q[2]], pts[q[3]], xf.basis.y, cols[q[0]], cols[q[2]], cols[q[3]])


func _physics_process(_dt: float) -> void:
	if not _made.has("can") or world == null or world.bike.is_crashed or not world.bike.grounded[0] or world.bike.speed < 1.5:
		return
	var w := world.bike.global_transform * Vector3(0.0, 0.0, CareerWorld.WHEEL_BACK)
	if absf(w.z - _can_at.z) > 0.35 or absf(w.x - _can_at.x) > CAN_NEAR:
		return
	(_made["can"] as Node3D).get_child(1).global_position += Vector3(w.x - _can_at.x, 0.0, 0.0)     # (it was under the tyre)
	_made["can_hit"] = _made["can"]
	_made.erase("can")
	if world.bike.damage:
		world.bike.damage.puncture(false)
	world._raise("hit_can", {})


## Three ruts over the step-down's lip, none of them yours.
func _ruts() -> void:
	if world == null or world.main.ruts == null:
		return
	var lip := float(CareerPit.jump("pit_stepdown")["lip"])
	for r: Array in [[-0.9, -0.55, 1.0], [0.15, 0.35, 0.8], [1.25, 0.85, 1.15]]:
		var a := CareerPit.at(lip - 4.2, float(r[0]))
		var b := CareerPit.at(lip, float(r[1]))
		for k in 5:
			world.main.ruts._dig(Vector3(a.x, 0.0, a.y), Vector3(b.x, 0.0, b.y), 1.2 * float(r[2]), 0.7, Vector3.RIGHT, 0.0)


## The lip's cut out and built up again: what was rutted in it is gone, wherever you are.
func _fill_ruts() -> void:
	var f: RutField = world.main.ruts if world else null
	if f == null:
		return
	var lip := float(CareerPit.jump("pit_stepdown")["lip"])
	var a := CareerPit.at(lip - 4.6, -3.0)
	var b := CareerPit.at(lip + 0.3, 3.0)
	var lo := Vector2i(floori(minf(a.x, b.x) / RutField.CELL), floori(minf(a.y, b.y) / RutField.CELL))
	var hi := Vector2i(ceili(maxf(a.x, b.x) / RutField.CELL), ceili(maxf(a.y, b.y) / RutField.CELL))
	const C := RutField.CHUNK
	for k: Vector2i in f._world:
		if (k.x + 1) * C <= lo.x or k.x * C >= hi.x or (k.y + 1) * C <= lo.y or k.y * C >= hi.y:
			continue
		var cells: PackedByteArray = f._world[k]
		for z in range(maxi(lo.y, k.y * C), mini(hi.y, k.y * C + C)):
			for x in range(maxi(lo.x, k.x * C), mini(hi.x, k.x * C + C)):
				cells[(z - k.y * C) * C + x - k.x * C] = 128
		f._world[k] = cells
	var o := RutField._origin
	f._load_rect(maxi(lo.x, o.x), maxi(lo.y, o.y), mini(hi.x, o.x + RutField._n), mini(hi.y, o.y + RutField._n))
	f._dirty = true
