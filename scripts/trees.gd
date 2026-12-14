class_name Trees
## Low-poly trees for the trail sides, the Workshop "pine" object and the physics park.
##
## Pine: a tapering trunk with a root flare and 5-9 tiers of branches; each tier is a jagged,
## drooping star (branch tips out and down, notches between them) rather than a smooth cone, so
## the silhouette reads as needles. Tips are sunlit, the inside and the underside shaded, upper
## tiers lighter; every tree gets its own green (blue-green to yellow-green). Spruce = the same,
## narrower and denser. Broadleaf: trunk, two or three limbs and a crown of lumpy leaf clusters.
##
## Everything goes into TrailRocks.Geo (vertex coloured, one mesh per batch). Vertex alpha is the
## sway weight for the wind shader (material()): 0 at the trunk base, ~1 at branch tips.

enum Kind { PINE, SPRUCE, BROADLEAF }

const BARK := Color(0.30, 0.21, 0.15)
const BARK_DARK := Color(0.19, 0.13, 0.10)
const PINE_BLUE := Color(0.13, 0.29, 0.19)
const PINE_YELLOW := Color(0.22, 0.36, 0.13)
const LEAF := Color(0.27, 0.42, 0.15)
const LEAF_DRY := Color(0.42, 0.45, 0.17)

const WIND_SHADER := """
shader_type spatial;
render_mode cull_back;
// vertex colour = albedo (sRGB), vertex alpha = how much the vertex sways (0 trunk base, 1 tips)
uniform float wind = 1.0;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float realism = 0.0;       // Graphics style: 1 = Realistic
// Graphics style Real life: photographed pine bark on the trunks and branches (Poly Haven, CC0)
uniform float photo = 0.0;
uniform sampler2D bark_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D bark_n : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 tree_n;
global uniform float weather_wet;
global uniform float weather_snow;
varying vec3 tree_wp;


void vertex() {
	float w = COLOR.a;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tree_wp = wp;
	tree_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float ph = dot(wp.xz, vec2(0.11, 0.07));
	float sway = sin(TIME * 1.1 + ph) * 0.65 + sin(TIME * 2.3 + ph * 1.7) * 0.35;
	float flutter = sin(TIME * 6.5 + dot(wp, vec3(1.9, 2.7, 1.3)));
	vec2 d = normalize(wind_dir);
	vec3 off = vec3(d.x, 0.0, d.y) * (sway * w * w * 0.09 + flutter * w * 0.025) * wind;
	off.y = -abs(sway) * w * w * 0.02 * wind;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(off, 0.0)).xyz;
}

void fragment() {
	// a soft curve, not the full sRGB->linear one: that crushes these dark greens to black
	vec3 c = pow(COLOR.rgb, vec3(1.45));
	if (realism > 0.0) {
		// Realistic: patchy needles (lighter tips, darker clumps), a little less saturated
		vec3 p = tree_wp * vec3(2.3, 1.7, 2.1);
		float n = sin(p.x + 1.7 * sin(p.y * 1.3)) * sin(p.z + 1.3 * sin(p.x * 0.9 + p.y));
		n += 0.5 * sin(p.x * 3.1 + p.z * 2.3 + p.y * 2.9);
		vec3 v = c * (0.92 + 0.14 * n);
		v = mix(vec3(dot(v, vec3(0.3, 0.55, 0.15))), v, 0.85);
		c = mix(c, v, realism);
	}
	float rough = 0.92;
	// the wood: brown vertex colours (red over green), not the needles
	float wood = photo * smoothstep(-0.01, 0.03, COLOR.r - COLOR.g) * (1.0 - smoothstep(0.35, 0.6, COLOR.a));
	if (wood > 0.0) {
		// bark wrapped round the trunk: projected from the sides, stretched up the grain
		vec3 an = abs(tree_n);
		vec2 uv = (an.x > an.z ? tree_wp.zy : tree_wp.xy) * vec2(2.4, 0.9);
		// the photo itself, shifted toward this tree's own brown (the photo's average, linear)
		vec3 bk = texture(bark_tex, uv).rgb;
		vec3 bark = bk * clamp(c / vec3(0.14, 0.088, 0.055), vec3(0.5), vec3(1.8)) * 1.15;
		c = mix(c, bark, wood);
		NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), texture(bark_n, uv).rgb, wood);
		NORMAL_MAP_DEPTH = 1.4;
		rough = mix(rough, 0.95, wood);
	}
	if (weather_wet > 0.001) {
		c *= 1.0 - 0.18 * weather_wet;
		rough = mix(0.92, 0.55, weather_wet);
	}
	if (weather_snow > 0.001) {
		// snow on the upper side of each bough (and less low down, under the crown)
		vec3 wn = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
		float jitter = fract(sin(dot(floor(tree_wp * 4.0), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		// far trees are plain steep cones (little faces up): dust them evenly instead
		float far = smoothstep(45.0, 90.0, length(VERTEX));
		float cover = smoothstep(0.4, 0.85, wn.y + (jitter - 0.5) * 0.3 + far * 0.45 - (1.0 - weather_snow) * 0.8);
		c = mix(c, vec3(0.88, 0.91, 0.97), cover * (0.45 + 0.35 * COLOR.a) * mix(1.0, 0.75, far));
		rough = mix(rough, 0.8, cover);
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = 0.2;
}
"""

static var _mat: ShaderMaterial


## The shared tree material (vertex colours + wind sway).
static func material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = WIND_SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		_mat.set_meta("real_kind", "tree")
		Graphics.style_material(_mat)
	return _mat


## A conifer: kind PINE (wider, airier) or SPRUCE (narrow, dense). height in metres.
static func pine(trunks: TrailRocks.Geo, foliage: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3,
		height: float, kind := Kind.PINE) -> void:
	var spruce := kind == Kind.SPRUCE
	var lean := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * 0.025 * height
	var green := PINE_BLUE.lerp(PINE_YELLOW, rng.randf()) * rng.randf_range(0.92, 1.1)
	if spruce:
		green = green.lerp(PINE_BLUE, 0.4)
	var r0 := 0.06 + height * 0.02
	var bark := BARK * rng.randf_range(0.85, 1.12)
	# trunk with a little root flare, up into the crown
	_trunk(trunks, base - Vector3.UP * 0.3, base + Vector3.UP * 0.45 + lean * 0.45 / height, r0 * 1.7, r0,
		7, BARK_DARK, bark, 0.0, 0.0)
	_trunk(trunks, base + Vector3.UP * 0.45 + lean * 0.45 / height, base + Vector3.UP * height * 0.9 + lean * 0.9,
		r0, r0 * 0.2, 7, bark, bark.darkened(0.1), 0.0, 0.35)
	var y0 := height * (rng.randf_range(0.3, 0.42) if not spruce else rng.randf_range(0.1, 0.2))
	var tiers := clampi(int(4.5 + height * (0.55 if not spruce else 0.8)), 5, 10)
	var width := height * (0.33 if not spruce else 0.24)
	var span := height * 0.97 - y0
	for i in tiers:
		var f := float(i) / float(tiers - 1)
		var y := y0 + span * f * 0.86
		var th := span / tiers * (2.0 if not spruce else 2.3)
		var r := (width * pow(1.0 - f * 0.92, 0.9) + 0.18) * rng.randf_range(0.86, 1.14)
		var c := base + lean * (y / height) + Vector3.UP * y
		var tint := green.darkened(lerpf(0.22, 0.0, f)).lightened(lerpf(0.0, 0.1, f))
		_tier(foliage, rng, c, r, th, (9 if not spruce else 8) + (1 if r > 1.2 else 0), tint, lerpf(0.45, 0.9, f))
	# leader at the very top
	var top := base + lean + Vector3.UP * height
	_tier(foliage, rng, top - Vector3.UP * height * 0.09, 0.22, height * 0.14, 5, green.lightened(0.12), 1.0)


## A broadleaf tree: trunk, limbs, and a crown of leaf clusters.
static func broadleaf(trunks: TrailRocks.Geo, foliage: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3,
		height: float) -> void:
	var lean := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * 0.04 * height
	var r0 := 0.08 + height * 0.025
	var fork := base + Vector3.UP * height * rng.randf_range(0.42, 0.52) + lean * 0.5
	var bark := BARK.lerp(Color(0.38, 0.33, 0.27), rng.randf() * 0.6)
	_trunk(trunks, base - Vector3.UP * 0.3, base + Vector3.UP * 0.4, r0 * 1.6, r0, 7, BARK_DARK, bark, 0.0, 0.0)
	_trunk(trunks, base + Vector3.UP * 0.4, fork, r0, r0 * 0.75, 7, bark, bark, 0.0, 0.15)
	var green := LEAF.lerp(LEAF_DRY, rng.randf() * 0.45) * rng.randf_range(0.9, 1.08)
	var crown_c := base + Vector3.UP * height * 0.68 + lean
	var crown_r := height * rng.randf_range(0.28, 0.36)
	var limbs := rng.randi_range(2, 3)
	var a0 := rng.randf() * TAU
	for l in limbs:
		var a := a0 + TAU * l / limbs + rng.randf_range(-0.4, 0.4)
		var tip := crown_c + Vector3(cos(a), rng.randf_range(0.1, 0.5), sin(a)) * crown_r * 0.65
		_trunk(trunks, fork, tip, r0 * 0.6, r0 * 0.2, 5, bark, bark, 0.15, 0.5)
	var clusters := rng.randi_range(6, 9)
	for k in clusters:
		var a := a0 + TAU * k / clusters + rng.randf_range(-0.3, 0.3)
		var up := rng.randf_range(-0.35, 0.75)
		var off := Vector3(cos(a) * (1.0 - absf(up) * 0.5), up, sin(a) * (1.0 - absf(up) * 0.5)) * crown_r * 0.62
		_lump(foliage, rng, crown_c + off, crown_r * rng.randf_range(0.5, 0.68), crown_c, green)
	_lump(foliage, rng, crown_c + Vector3.UP * crown_r * 0.35, crown_r * 0.62, crown_c, green.lightened(0.05))


# ------------------------------------------------------------------ parts

## Tapered n-sided trunk / limb from a to b. wa / wb: sway weight at each end.
static func _trunk(g: TrailRocks.Geo, a: Vector3, b: Vector3, ra: float, rb: float, sides: int, ca: Color,
		cb: Color, wa: float, wb: float) -> void:
	var axis := (b - a).normalized()
	var x := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized()
	var y := axis.cross(x)
	ca.a = wa
	cb.a = wb
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var d0 := x * cos(a0) + y * sin(a0)
		var d1 := x * cos(a1) + y * sin(a1)
		g.tri(a + d0 * ra, a + d1 * ra, b + d1 * rb, d0, d1, d1, ca, ca, cb)
		g.tri(a + d0 * ra, b + d1 * rb, b + d0 * rb, d0, d1, d0, ca, cb, cb)


## One tier of branches: a star of drooping tips around c, peaking th above it.
static func _tier(g: TrailRocks.Geo, rng: RandomNumberGenerator, c: Vector3, r: float, th: float, n: int,
		col: Color, sway: float) -> void:
	var apex := c + Vector3.UP * th * 0.72
	var core := c + Vector3.UP * th * 0.08
	var tips := PackedVector3Array()
	var notches := PackedVector3Array()
	var a0 := rng.randf() * TAU
	for k in n:
		var a := a0 + TAU * (k + rng.randf_range(-0.18, 0.18)) / n
		var rr := r * rng.randf_range(0.82, 1.12)
		tips.append(c + Vector3(cos(a) * rr, -th * rng.randf_range(0.18, 0.32), sin(a) * rr))
		var an := a + PI / n
		notches.append(c + Vector3(cos(an) * r * 0.5, th * 0.06, sin(an) * r * 0.5))
	var tip_c := col.lightened(0.2)
	var notch_c := col.darkened(0.25)
	var apex_c := col.darkened(0.05)
	var under_c := col.darkened(0.5)
	tip_c.a = sway
	notch_c.a = sway * 0.6
	apex_c.a = sway * 0.5
	under_c.a = sway * 0.6
	var n_apex := Vector3.UP
	for k in n:
		var t0 := tips[k]
		var nt := notches[k]
		var t1 := tips[(k + 1) % n]
		var o0 := Vector3(t0.x - c.x, 0.0, t0.z - c.z).normalized()
		var o1 := Vector3(t1.x - c.x, 0.0, t1.z - c.z).normalized()
		var on := Vector3(nt.x - c.x, 0.0, nt.z - c.z).normalized()
		var nt0 := (o0 * 0.7 + Vector3.UP * 0.75).normalized()
		var nt1 := (o1 * 0.7 + Vector3.UP * 0.75).normalized()
		var nn := (on * 0.5 + Vector3.UP * 0.85).normalized()
		# top: tip -> notch -> apex, notch -> next tip -> apex
		g.tri(t0, nt, apex, nt0, nn, n_apex, tip_c, notch_c, apex_c)
		g.tri(nt, t1, apex, nn, nt1, n_apex, notch_c, tip_c, apex_c)
		# underside, shaded: keeps the silhouette from below
		var d0 := (o0 * 0.5 + Vector3.DOWN * 0.85).normalized()
		var d1 := (o1 * 0.5 + Vector3.DOWN * 0.85).normalized()
		g.tri(t0, t1, core, d0, d1, Vector3.DOWN, under_c, under_c, under_c)


## A lumpy leaf cluster (low-poly sphere, jittered), lit from the top, shaded toward the crown core.
static func _lump(g: TrailRocks.Geo, rng: RandomNumberGenerator, o: Vector3, r: float, crown: Vector3,
		col: Color) -> void:
	var rings := 4
	var sides := 7
	var pts: Array[PackedVector3Array] = []
	var a0 := rng.randf() * TAU
	for i in rings + 1:
		var row := PackedVector3Array()
		var lat := PI * (float(i) / rings - 0.5)
		for s in sides:
			var a := a0 + TAU * s / sides
			var j := 1.0 if i == 0 or i == rings else rng.randf_range(0.82, 1.15)
			row.append(o + Vector3(cos(lat) * cos(a) * j, sin(lat) * 0.85, cos(lat) * sin(a) * j) * r)
		pts.append(row)
	for i in rings:
		for s in sides:
			var k := (s + 1) % sides
			var q := [pts[i][s], pts[i][k], pts[i + 1][k], pts[i + 1][s]]
			var cols := []
			var nrm := []
			for p: Vector3 in q:
				var nv := (p - o).normalized()
				nrm.append(nv)
				var shade := clampf(0.5 + nv.y * 0.35 + (p - crown).normalized().dot(nv) * 0.25, 0.0, 1.0)
				var cc := col.darkened(0.45).lerp(col.lightened(0.18), shade)
				cc.a = clampf(0.55 + (p.y - crown.y) / (r * 3.0), 0.3, 1.0)
				cols.append(cc)
			g.tri(q[0], q[1], q[2], nrm[0], nrm[1], nrm[2], cols[0], cols[1], cols[2])
			g.tri(q[0], q[2], q[3], nrm[0], nrm[2], nrm[3], cols[0], cols[2], cols[3])
