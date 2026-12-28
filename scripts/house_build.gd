class_name HouseBuild
extends RefCounted
## Builds what's in the house (house.gd): walls, furniture, yard, pictures and lights, with the
## seats and the things you can use next to the furniture they belong to. House space: the floor is
## y = 0, the front door faces +Z. Furniture is written with its front toward -Z and turned by at().

const LAWN := -0.30                        # the yard, under the floor's 0
const CEIL := 2.7
const F := 2.95                            # the upstairs floor
const TOP := 5.45                          # the upstairs ceiling
const UP := 1 << 10                        # visual layer upstairs: its lamps light only that (and the downstairs ones don't)
# the stairs, along the workshop wall from the kitchen end up toward the front
const ST_X0 := 0.55
const ST_X1 := 1.42
const ST_Z0 := -4.10                       # the first riser
const ST_Z1 := -0.74                       # the top: the upstairs floor's edge
const ST_N := 15                           # risers
const WELL_Z := -3.40                      # the stairwell opens from here to ST_Z1

const WALL := Color("#d9cdb8")
const ACCENT := Color("#5f6f5c")
const BOARDS := Color("#6b4a33")
const TRIM := Color("#efe7d8")
const FLOOR := Color("#a9794c")
const DARK := Color("#2b2522")
const OAK := Color("#b98a57")
const WALNUT := Color("#6d4a31")
const STEEL := Color("#8d9094")
const BRASS := Color("#c9a35a")
const CLAY := Color("#c4673a")
const CREAM := Color("#e6dac2")
const CONCRETE := Color("#8f8d88")

var house: House
var _mats := {}


func _init(h: House) -> void:
	house = h


func run() -> void:
	_make_materials()
	var k := HouseKit.new()
	var s := HouseKit.new()             # thin things: you bump into them, the camera doesn't
	var u := HouseKit.new()             # upstairs (its own light layer)
	var us := HouseKit.new()
	_shell(k, u)
	_living(k)
	_fireplace(k)
	_kitchen(k)
	_workshop(k)
	_porch(k)
	_stairs(k, s, u, us)
	_upstairs(u, us)
	_add(k, "Inside", 1)
	_thin(s)
	_add(s, "Small", House.SMALL)
	_add(u, "Upstairs", 1, UP)
	_add(us, "UpstairsSmall", House.SMALL, UP)
	var y := HouseKit.new()
	_yard(y)
	_add(y, "Yard", 1)
	_pictures()
	_lights()


func _add(k: HouseKit, title: String, layer: int, vis := 1) -> void:
	var mi := MeshInstance3D.new()
	mi.name = title
	mi.mesh = k.mesh(_mats)
	mi.layers = vis
	house.add_child(mi)
	if k.solids.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = title + "Solid"
	body.collision_layer = layer
	body.collision_mask = 0
	body.set_meta("surface", "rock")           # (no dust off floors and boards)
	for e: Array in k.solids:
		var cs := CollisionShape3D.new()
		cs.shape = e[0]
		cs.transform = e[1]
		body.add_child(cs)
	house.add_child(body)


func _material(tex: Texture2D, per_m: float, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.35
	if tex:
		m.albedo_texture = tex
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * per_m
	return m


## The yard's ground: photographed grass (Poly Haven, as Real life's) at two scales so it doesn't
## tile, its colour steered by the vertex colours (lush and dry patches, the mown yard) relative to
## the photo's own average; the browser (no photos) gets the plain textured grass instead.
const MEADOW_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D nor : hint_normal, filter_linear_mipmap_anisotropic;
uniform vec3 avg = vec3(0.3);
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 a = wp.xz / 3.2;
	vec2 b = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * wp.xz / 11.0;
	float m = 0.5 + 0.35 * sin(wp.x * 0.07 + 1.0) * sin(wp.z * 0.05);
	vec3 t = mix(texture(tex, a).rgb, texture(tex, b).rgb, m);
	// the photo's detail (its light and dark), the colour mostly from the vertex colours
	vec3 lw = vec3(0.2126, 0.7152, 0.0722);
	vec3 detail = mix(t / avg, vec3(dot(t, lw) / dot(avg, lw)), 0.65);
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * detail;       // (they're picked as screen colours)
	NORMAL_MAP = mix(texture(nor, a), texture(nor, b), m).rgb;
	NORMAL_MAP_DEPTH = 0.8;
	ROUGHNESS = 0.95;
	SPECULAR = 0.25;
}
"""


## A photo's average colour, linear (a photo divided by it is only its light and dark).
static func average(t: Texture2D) -> Color:
	var img := t.get_image()
	if img.is_compressed():
		img.decompress()
	var sum := Color(0, 0, 0)
	for i in 24:
		for j in 24:
			sum += img.get_pixel(int((i + 0.5) / 24.0 * img.get_width()), int((j + 0.5) / 24.0 * img.get_height())).srgb_to_linear()
	return sum / 576.0


func _meadow_material() -> Material:
	if not Graphics.has_photos():
		return _mats["grass"]
	var c := average(load(Graphics.REAL_DIR + "grass_ground_diff.jpg"))
	var sh := Shader.new()
	sh.code = MEADOW_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("tex", load(Graphics.REAL_DIR + "grass_ground_diff.jpg"))
	m.set_shader_parameter("nor", load(Graphics.REAL_DIR + "grass_ground_nor.jpg"))
	m.set_shader_parameter("avg", Vector3(c.r, c.g, c.b))
	return m


## A photo texture laid on from above and the sides (rock, gravel), tinted `col`; without the
## photos it's that colour on the speckled paint.
func _photo(diff: String, nor: String, per_m: float, col: Color, rough: float) -> StandardMaterial3D:
	var m := _material(UrbanSpot._noise_texture(0.10) if not Graphics.has_photos() else Graphics.real_more(diff), per_m, rough)
	if not Graphics.has_photos():
		m.uv1_scale = Vector3.ONE * 0.5
		m.albedo_color = col
		return m
	m.albedo_color = col
	m.normal_enabled = true
	m.normal_texture = Graphics.real_more(nor)
	return m


func _make_materials() -> void:
	var speck := UrbanSpot._noise_texture(0.10)
	var weave := UrbanSpot._noise_texture(0.22)
	var glow := _material(null, 1.0, 1.0)
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	house.glow = glow
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.75, 0.85, 0.9, 0.10)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.05
	_mats = {
		"paint": _material(null, 1.0, 0.95),
		"stone": _material(speck, 0.35, 0.95),
		"wood": _material(speck, 1.6, 0.6),
		"planks": _material(UrbanSpot._plank_texture(), 0.5, 0.55),
		"fabric": _material(weave, 5.0, 1.0),
		"plain": _material(null, 1.0, 0.75),
		"metal": _material(null, 1.0, 0.4, 0.7),
		"grass": _material(weave, 0.35, 1.0),
		"rock": _photo("rock", "rock_n", 0.45, Color("#a39d93") if not Graphics.has_photos() else Color(1.05, 1.02, 0.98), 0.9),
		"gravel": _photo("sand", "sand_n", 0.4, Color("#a59b88") if not Graphics.has_photos() else Color(0.92, 0.93, 0.95), 0.95),
		"timber": _photo("bark", "bark_n", 1.1, Color("#7a5a3c") if not Graphics.has_photos() else Color(0.95, 0.85, 0.75), 0.85),
		"glow": glow,
		"glass": glass,
	}
	(_mats["fabric"] as StandardMaterial3D).metallic_specular = 0.12      # (cloth: matte)
	_mats["meadow"] = _meadow_material()
	house.mats = _mats


## Placed at x, z (y up), front turned `face` degrees from -Z (90: toward -X, 180: +Z, -90: +X).
static func at(x: float, z: float, face := 0.0, y := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(face)), Vector3(x, y, z))


func _seat(x: float, z: float, face: float, h: float, label: String, extra := {}) -> void:
	var s := {"xf": at(x, z, face, float(extra.get("floor", 0.0))), "h": h, "label": label,
		"recline": 14.0, "foot": 0.0, "reach": 0.42}
	s.merge(extra, true)
	house.seats.append(s)


## near: how far from its middle the thing itself may block the view of it.
func _thing(p: Vector3, label: String, use: Variant, near := 0.5) -> void:
	house.things.append({"at": p, "label": label, "use": use, "near": near})


# ---------------------------------------------------------------- walls, floor, roof

## A wall `length` m along +X of `xf`; its front (-Z of xf) is side `a`, its back `b`
## ([material, colour]). openings: [x0, x1, y0, y1, "door" / "window"], left to right.
## y0 .. y1: its foot and top; fy: the floor it stands on (for the skirting board).
func _wall(k: HouseKit, xf: Transform3D, length: float, openings: Array, a: Array, b: Array,
		y0 := LAWN, y1 := CEIL, fy := 0.0) -> void:
	const T := 0.16
	k.xf = xf
	var cols := {Vector3.FORWARD: a, Vector3.BACK: b}
	var part := func(x0: float, x1: float, y0: float, y1: float) -> void:
		if x1 - x0 > 0.001 and y1 - y0 > 0.001:
			k.box("paint", Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, 0), Vector3(x1 - x0, y1 - y0, T), TRIM, Basis(), cols)
	var solid := func(x0: float, x1: float, y0: float, y1: float) -> void:
		if x1 - x0 > 0.001:
			k.solid(Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, 0), Vector3(x1 - x0, y1 - y0, T))
	var x := 0.0
	var sx := 0.0                       # (a window is solid wall to you; a door is a gap)
	for o: Array in openings:
		part.call(x, o[0], y0, y1)
		part.call(o[0], o[1], o[3], y1)
		part.call(o[0], o[1], y0, float(o[2]) - 0.01 if o[4] == "door" else o[2])
		x = o[1]
		var w: float = o[1] - o[0]
		var mx: float = (o[0] + o[1]) * 0.5
		var h: float = o[3] - o[2]
		var my: float = (o[2] + o[3]) * 0.5
		for side: float in [-1.0, 1.0]:
			k.box("paint", Vector3(mx + side * (w * 0.5 + 0.03), my, 0), Vector3(0.08, h, T + 0.05), TRIM)
		k.box("paint", Vector3(mx, o[3] + 0.04, 0), Vector3(w + 0.14, 0.10, T + 0.05), TRIM)
		if o[4] == "window":
			k.box("paint", Vector3(mx, o[2] - 0.02, -0.03), Vector3(w + 0.2, 0.05, T + 0.14), TRIM)
			k.box("paint", Vector3(mx, my, 0), Vector3(0.035, h, 0.05), TRIM)
			k.box("paint", Vector3(mx, my, 0), Vector3(w, 0.035, 0.05), TRIM)
			for z: float in [-0.005, 0.005]:
				k.quad("glass", Vector3(o[0], o[2], z), Vector3(o[1], o[2], z), Vector3(o[1], o[3], z),
					Vector3(o[0], o[3], z), Vector3(0, 0, signf(z)), Color.WHITE)
		else:
			solid.call(sx, o[0], y0, y1)
			solid.call(o[0], o[1], o[3], y1)
			sx = o[1]
	part.call(x, length, y0, y1)
	solid.call(sx, length, y0, y1)
	# skirting board along the inside, between the doors
	var s0 := 0.08
	for o: Array in openings + [[length - 0.08, 0.0, 0.0, 0.0, "door"]]:
		if o[4] == "door":
			var l := float(o[0]) - 0.07 - s0
			if l > 0.1:
				k.box("paint", Vector3(s0 + l * 0.5, fy + 0.05, -T * 0.5 - 0.008), Vector3(l, 0.10, 0.016), TRIM)
			s0 = float(o[1]) + 0.07
	k.xf = Transform3D()


func _shell(k: HouseKit, u: HouseKit) -> void:
	var inn := ["paint", WALL]
	var out := ["planks", BOARDS]
	var shop := ["paint", Color("#d2cec4")]
	k.box("planks", Vector3(-2.75, -0.15, 0), Vector3(8.5, 0.3, 10), FLOOR)
	k.box("stone", Vector3(4.25, -0.15, 0), Vector3(5.5, 0.3, 10), CONCRETE.lightened(0.22))
	k.solid(Vector3(0, -0.5, 0), Vector3(14.16, 1.0, 10.16))
	k.solid(Vector3(-2.75, -0.5, 5.8), Vector3(8.66, 1.0, 3.72))         # (the porch, running on from it)
	# front: living room window, front door, the workshop's big door
	_wall(k, at(-7, 5), 14, [[1.2, 3.6, 0.85, 2.15, "window"], [6.3, 7.4, 0.0, 2.1, "door"],
		[9.9, 12.9, 0.0, 2.35, "door"]], inn, out)
	# (the workshop's side of the long walls has its own grey)
	for e: Array in [[8.58, 9.83, 0.1, CEIL], [12.97, 13.92, 0.1, CEIL], [9.83, 12.97, 2.45, CEIL]]:
		k.box("paint", Vector3(-7 + (e[0] + e[1]) * 0.5, (e[2] + e[3]) * 0.5, 4.915), Vector3(e[1] - e[0], e[3] - e[2], 0.012), shop[1])
	# back: workshop window, kitchen window
	_wall(k, at(7, -5, 180), 14, [[1.6, 3.4, 1.35, 2.15, "window"], [9.0, 11.2, 1.15, 2.1, "window"]], inn, out)
	for e: Array in [[0.08, 1.53, 0.1, CEIL], [3.47, 5.42, 0.1, CEIL], [1.53, 3.47, 0.1, 1.30], [1.53, 3.47, 2.24, CEIL]]:
		k.box("paint", Vector3(7 - (e[0] + e[1]) * 0.5, (e[2] + e[3]) * 0.5, -4.915), Vector3(e[1] - e[0], e[3] - e[2], 0.012), shop[1])
	# west (the TV wall, green), east, and between the living room and the workshop
	_wall(k, at(-7, -5, -90), 10, [[1.2, 2.8, 1.15, 2.1, "window"]], ["paint", ACCENT], out)
	_wall(k, at(7, 5, 90), 10, [[3.4, 5.4, 1.1, 2.1, "window"]], shop, out)
	_wall(k, at(1.5, 5, 90), 10, [[2.65, 3.7, 0.0, 2.1, "door"]], inn, shop)
	# ceilings: the workshop's, and the living room's round the stairwell with the upstairs floor on it
	k.box("paint", Vector3(4.29, CEIL + 0.05, 0), Vector3(5.58, 0.1, 10.16), CREAM)
	k.solid(Vector3(4.29, CEIL + 0.25, 0), Vector3(5.58, 0.5, 10.16))
	for r: Rect2 in [Rect2(-7.08, -5.08, 7.63, 10.16), Rect2(ST_X0, -5.08, 1.5 - ST_X0, WELL_Z + 5.08),
			Rect2(ST_X0, ST_Z1, 1.5 - ST_X0, 5.08 - ST_Z1)]:
		var c := Vector3(r.get_center().x, 0, r.get_center().y)
		k.box("paint", c + Vector3(0, CEIL + 0.05, 0), Vector3(r.size.x, 0.1, r.size.y), CREAM)
		u.box("planks", c + Vector3(0, F - 0.075, 0), Vector3(r.size.x, 0.15, r.size.y), FLOOR)
		k.solid(c + Vector3(0, (CEIL + F) * 0.5, 0), Vector3(r.size.x, F - CEIL, r.size.y))
	for x: float in [-5.3, -3.2, -1.1]:
		k.box("wood", Vector3(x, CEIL - 0.08, 0), Vector3(0.16, 0.16, 9.8), WALNUT)
	# upstairs: outside walls (windows: bedroom front, hall front, bedroom back, bedroom west, hall east)
	_wall(u, at(-7, 5), 8.5, [[4.4, 5.6, F + 0.9, F + 2.1, "window"], [7.25, 8.0, F + 1.0, F + 2.0, "window"]], inn, out, CEIL, TOP, F)
	_wall(u, at(1.5, -5, 180), 8.5, [[6.7, 7.9, F + 0.9, F + 2.1, "window"]], inn, out, CEIL, TOP, F)
	_wall(u, at(-7, -5, -90), 10, [[2.4, 4.0, F + 0.9, F + 2.1, "window"]], ["paint", Color("#c9d3c6")], out, CEIL, TOP, F)
	_wall(u, at(1.5, 5, 90), 10, [[2.0, 3.5, F + 1.1, F + 2.1, "window"]], inn, out, CEIL, TOP, F)
	u.box("paint", Vector3(-2.75, TOP + 0.05, 0), Vector3(8.66, 0.1, 10.16), CREAM)
	u.solid(Vector3(-2.75, TOP + 0.25, 0), Vector3(8.66, 0.5, 10.16))
	# roofs: the house's over the upstairs, a lower one over the workshop, a chimney over the fire
	var tiles := Color("#4a4440")
	var n := Vector3.LEFT
	for s: float in [-1.0, 1.0]:
		u.box("planks", Vector3(-2.75, TOP + 1.28, s * 2.72), Vector3(9.4, 0.14, 6.4), tiles, Basis(Vector3.RIGHT, s * deg_to_rad(24.0)))
		k.box("planks", Vector3(4.48, CEIL + 0.86, s * 2.62), Vector3(5.8, 0.12, 5.75), tiles, Basis(Vector3.RIGHT, s * deg_to_rad(18.0)))
	u.tri("planks", Vector3(-7.08, TOP, -5.08), Vector3(-7.08, TOP, 5.08), Vector3(-7.08, TOP + 2.3, 0), n, n, n, BOARDS)
	n = Vector3.RIGHT
	u.tri("planks", Vector3(1.58, TOP, -5.08), Vector3(1.58, TOP, 5.08), Vector3(1.58, TOP + 2.3, 0), n, n, n, BOARDS)
	k.tri("planks", Vector3(7.08, CEIL, -5.08), Vector3(7.08, CEIL, 5.08), Vector3(7.08, CEIL + 1.66, 0), n, n, n, BOARDS)
	u.box("paint", Vector3(1.05, TOP + 1.9, 0.2), Vector3(0.62, 3.6, 0.8), Color("#7d756b"))
	u.box("paint", Vector3(1.05, TOP + 3.72, 0.2), Vector3(0.72, 0.08, 0.9), Color("#5d574f"))
	# the front door stands open against the outside wall; the workshop's is rolled up
	k.box("wood", Vector3(-1.30, 1.04, 5.16), Vector3(1.05, 2.04, 0.05), Color("#7a3524"))
	k.ball("metal", Vector3(-1.72, 1.0, 5.22), Vector3.ONE * 0.035, BRASS)
	k.box("metal", Vector3(4.4, 2.52, 4.45), Vector3(3.1, 0.04, 0.8), Color("#a7a9aa"))
	for x: float in [2.86, 5.94]:
		k.box("metal", Vector3(x, 2.5, 3.6), Vector3(0.05, 0.05, 2.5), STEEL)


# ---------------------------------------------------------------- living room

func _living(k: HouseKit) -> void:
	# rug
	for e: Array in [[3.4, 3.2, 0.006, "#8c4a35"], [3.1, 2.9, 0.009, "#d8c6a4"], [2.8, 2.6, 0.012, "#8c4a35"]]:
		k.box("fabric", Vector3(-4.3, e[2], 1.8), Vector3(e[0], 0.012, e[1]), Color(String(e[3])))
	# sofa, facing the TV
	k.xf = at(-2.65, 1.8, 90)
	var sofa := Color("#4f6472")
	k.rbox("fabric", Vector3(0, 0.22, 0.02), Vector3(2.5, 0.26, 0.92), 0.05, sofa.darkened(0.15))
	for x: float in [-0.71, 0.0, 0.71]:
		k.rbox("fabric", Vector3(x, 0.385, -0.08), Vector3(0.70, 0.17, 0.74), 0.06, sofa)
		k.rbox("fabric", Vector3(x, 0.66, 0.29), Vector3(0.70, 0.48, 0.20), 0.08, sofa.lightened(0.04), Basis(Vector3.RIGHT, 0.20))
	k.rbox("fabric", Vector3(0, 0.50, 0.42), Vector3(2.5, 0.62, 0.16), 0.06, sofa.darkened(0.1))
	for s: float in [-1.0, 1.0]:
		k.rbox("fabric", Vector3(s * 1.17, 0.36, 0.0), Vector3(0.18, 0.54, 0.96), 0.07, sofa.darkened(0.06))
		for z: float in [-0.36, 0.40]:
			k.cyl("wood", Vector3(s * 1.1, 0, z), Vector3(s * 1.1, 0.1, z), 0.02, 0.03, WALNUT, 8)
		k.rbox("fabric", Vector3(s * 0.93, 0.60, 0.12), Vector3(0.40, 0.38, 0.13), 0.06,
			CLAY if s < 0.0 else Color("#d9b36a"), Basis(Vector3.UP, -0.25 * s) * Basis(Vector3.RIGHT, 0.4))
	k.solid(Vector3(0, 0.23, 0), Vector3(2.52, 0.46, 0.98))
	k.solid(Vector3(0, 0.42, 0.40), Vector3(2.52, 0.84, 0.20))
	for z: float in [1.09, 1.8, 2.51]:
		_seat(-2.62, z, 90, 0.46, "Sit down", {"recline": 17.0})
	# coffee table: two mugs, a magazine, the remote
	k.xf = at(-4.55, 1.8, 90)
	k.rbox("wood", Vector3(0, 0.40, 0), Vector3(1.25, 0.05, 0.62), 0.02, OAK)
	k.box("wood", Vector3(0, 0.16, 0), Vector3(1.05, 0.025, 0.46), OAK.darkened(0.1))
	for x: float in [-0.55, 0.55]:
		for z: float in [-0.25, 0.25]:
			k.cyl("wood", Vector3(x * 1.02, 0, z * 1.05), Vector3(x, 0.38, z), 0.018, 0.028, WALNUT, 8)
	_mug(k, Vector3(-0.35, 0.425, 0.12), CREAM)
	_mug(k, Vector3(0.30, 0.425, -0.14), CLAY)
	k.box("plain", Vector3(0.02, 0.43, 0.06), Vector3(0.21, 0.008, 0.28), Color("#3c6e71"), Basis(Vector3.UP, 0.3))
	k.box("plain", Vector3(0.48, 0.433, 0.12), Vector3(0.045, 0.018, 0.17), DARK, Basis(Vector3.UP, -0.4))
	k.solid(Vector3(0, 0.21, 0), Vector3(1.25, 0.43, 0.62))
	# TV on its stand
	k.xf = at(-6.68, 1.8, -90)
	k.rbox("wood", Vector3(0, 0.30, 0), Vector3(2.0, 0.36, 0.42), 0.015, WALNUT)
	for x: float in [-0.66, 0.0, 0.66]:
		k.box("wood", Vector3(x, 0.30, -0.212), Vector3(0.63, 0.30, 0.012), WALNUT.lightened(0.08))
		k.cyl("metal", Vector3(x - 0.05, 0.36, -0.228), Vector3(x + 0.05, 0.36, -0.228), 0.006, 0.006, BRASS, 6)
	for x: float in [-0.9, 0.9]:
		for z: float in [-0.15, 0.15]:
			k.cyl("wood", Vector3(x, 0, z), Vector3(x, 0.13, z), 0.016, 0.022, DARK, 8)
	var black := Color("#0d0d0f")
	k.box("plain", Vector3(0, 1.10, 0.14), Vector3(1.62, 0.93, 0.05), black)
	k.box("plain", Vector3(0, 0.56, 0.10), Vector3(0.10, 0.18, 0.04), black)
	k.box("plain", Vector3(0, 0.487, 0.06), Vector3(0.5, 0.012, 0.22), black)
	k.box("plain", Vector3(0.72, 0.52, 0.0), Vector3(0.26, 0.07, 0.24), Color("#1b1b1f"))
	k.solid(Vector3(0, 0.24, 0), Vector3(2.0, 0.48, 0.44))
	k.solid(Vector3(0, 1.1, 0.14), Vector3(1.62, 0.93, 0.07))
	_thing(Vector3(-6.45, 0.95, 1.8), "TV", house.toggle_tv, 0.7)
	# armchair by the window
	k.xf = at(-5.35, 4.28, 0)
	var chair := Color("#b5763c")
	k.rbox("fabric", Vector3(0, 0.22, 0), Vector3(0.86, 0.24, 0.84), 0.06, chair.darkened(0.12))
	k.rbox("fabric", Vector3(0, 0.39, -0.05), Vector3(0.58, 0.16, 0.66), 0.06, chair)
	k.rbox("fabric", Vector3(0, 0.66, 0.33), Vector3(0.80, 0.66, 0.20), 0.09, chair, Basis(Vector3.RIGHT, 0.14))
	for s: float in [-1.0, 1.0]:
		k.rbox("fabric", Vector3(s * 0.38, 0.40, -0.02), Vector3(0.16, 0.44, 0.80), 0.07, chair.darkened(0.05))
		for z: float in [-0.34, 0.34]:
			k.cyl("wood", Vector3(s * 0.34, 0, z), Vector3(s * 0.34, 0.11, z), 0.018, 0.028, WALNUT, 8)
	k.solid(Vector3(0, 0.23, 0), Vector3(0.94, 0.46, 0.88))
	k.solid(Vector3(0, 0.5, 0.36), Vector3(0.94, 1.0, 0.18))
	_seat(-5.35, 4.22, 0, 0.46, "Sit down", {"recline": 17.0})
	# bean bag
	k.xf = at(-5.1, -0.35, 180)
	k.ball("fabric", Vector3(0, 0.22, 0), Vector3(0.50, 0.24, 0.50), Color("#7b4b6b"), 9, 18)
	k.ball("fabric", Vector3(0, 0.44, 0.24), Vector3(0.40, 0.32, 0.25), Color("#84527a"), 9, 18)
	k.solid_cyl(Vector3(0, 0.25, 0.04), 0.46, 0.5)
	_seat(-5.1, -0.33, 180, 0.34, "Flop down", {"recline": 32.0, "reach": 0.52})
	# sideboard with the record player, a speaker either side
	k.xf = at(-2.4, 4.70, 0)
	k.rbox("wood", Vector3(0, 0.40, 0), Vector3(1.5, 0.56, 0.42), 0.015, OAK)
	for s: float in [-1.0, 1.0]:
		k.box("wood", Vector3(s * 0.37, 0.40, -0.213), Vector3(0.70, 0.48, 0.012), OAK.lightened(0.08))
		k.ball("metal", Vector3(s * 0.09, 0.42, -0.23), Vector3.ONE * 0.013, DARK, 5, 8)
		for z: float in [-0.14, 0.14]:
			k.cyl("wood", Vector3(s * 0.66, 0, z), Vector3(s * 0.66, 0.13, z), 0.015, 0.022, DARK, 8)
		k.box("wood", Vector3(s * 0.61, 0.86, 0.03), Vector3(0.21, 0.36, 0.24), WALNUT)
		for e: Array in [[0.79, 0.075], [0.96, 0.035]]:
			k.cyl("plain", Vector3(s * 0.61, e[0], -0.085), Vector3(s * 0.61, e[0], -0.094), e[1], e[1], Color("#17171a"), 18)
	k.rbox("wood", Vector3(0, 0.725, 0), Vector3(0.46, 0.09, 0.36), 0.012, WALNUT.darkened(0.1))
	k.cyl("metal", Vector3(0.18, 0.77, 0.12), Vector3(0.18, 0.80, 0.12), 0.022, 0.022, STEEL, 10)
	k.cyl("metal", Vector3(0.18, 0.80, 0.12), Vector3(0.10, 0.79, -0.09), 0.005, 0.005, STEEL, 6)
	k.solid(Vector3(0, 0.53, 0), Vector3(1.5, 1.06, 0.44))
	_thing(Vector3(-2.4, 0.9, 4.55), "Record player", house.toggle_radio, 0.8)
	# bookshelf, and the map board next to the workshop door
	k.xf = at(1.22, 4.35, 90)
	_shelf(k, 1.1, 2.0, 0.30, OAK, 11)
	k.solid(Vector3(0, 1.0, 0), Vector3(1.1, 2.0, 0.34))
	k.xf = at(1.40, 3.15, 90)
	k.box("wood", Vector3(0, 1.50, 0), Vector3(1.24, 0.94, 0.03), WALNUT)
	k.box("paint", Vector3(0, 1.50, -0.012), Vector3(1.14, 0.84, 0.02), Color("#c9a877"))
	_thing(Vector3(1.25, 1.45, 3.15), "Pick a map", "maps")
	k.xf = Transform3D()


## Stacked stone with a raised hearth, against the workshop wall.
func _fireplace(k: HouseKit) -> void:
	k.xf = at(1.18, 0.2, 90)
	var stone := Color("#8d857a")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for row in 11:
		var x := -0.85 if row % 2 == 0 else -0.98
		var cy := row * 0.245 + 0.122
		while x < 0.85:
			var w := rng.randf_range(0.26, 0.42)
			var x0 := maxf(x, -0.85)
			var x1 := minf(x + w, 0.85)
			x += w
			if cy < 0.85 and x1 > -0.46 and x0 < 0.46:        # the firebox stays open
				if x0 < -0.46:
					x1 = -0.46
				elif x1 > 0.46:
					x0 = 0.46
				else:
					continue
			if x1 - x0 < 0.04:
				continue
			var tone := stone.darkened(rng.randf_range(0.0, 0.25)).lerp(Color("#9a7f66"), rng.randf() * 0.35)
			k.rbox("paint", Vector3((x0 + x1) * 0.5, cy, rng.randf_range(-0.012, 0.0)), Vector3(x1 - x0 - 0.012, 0.234, 0.46), 0.02, tone, Basis(), 1)
	k.box("paint", Vector3(0, 1.35, 0.03), Vector3(1.68, 2.68, 0.40), Color("#5d574f"))
	k.box("plain", Vector3(0, 0.43, -0.172), Vector3(0.92, 0.86, 0.006), Color("#14100e"))
	k.box("wood", Vector3(0, 1.22, -0.10), Vector3(1.9, 0.10, 0.50), WALNUT)
	k.rbox("paint", Vector3(0, 0.04, -0.45), Vector3(1.8, 0.08, 0.46), 0.02, stone.darkened(0.2))
	_logs(k, Vector3(0, 0.08, -0.36), 0.62)
	for x: float in [-0.46, 0.46]:
		k.cyl("metal", Vector3(x, 0.08, -0.62), Vector3(x, 0.62, -0.62), 0.008, 0.008, DARK, 6)
	for i in 4:
		k.cyl("metal", Vector3(-0.46, 0.14 + i * 0.15, -0.62), Vector3(0.46, 0.14 + i * 0.15, -0.62), 0.005, 0.005, DARK, 5)
	for e: Array in [[-0.72, -0.2, 0.16], [-0.60, -0.14, 0.10]]:
		var p := Vector3(e[0], 1.27, e[1])
		k.cyl("plain", p, p + Vector3(0, e[2], 0), 0.03, 0.03, CREAM, 10)
		k.ball("glow", p + Vector3(0, e[2] + 0.02, 0), Vector3(0.007, 0.018, 0.007), Color(1.0, 0.75, 0.35), 5, 6)
	k.ball("plain", Vector3(0.66, 1.36, -0.16), Vector3(0.08, 0.10, 0.08), Color("#3c6e71"), 7, 12)
	k.solid(Vector3(0, 1.35, 0), Vector3(1.72, 2.7, 0.5))
	k.solid(Vector3(0, 0.36, -0.42), Vector3(1.8, 0.72, 0.5))
	k.xf = Transform3D()


func _mug(k: HouseKit, p: Vector3, c: Color) -> void:
	k.cyl("plain", p, p + Vector3(0, 0.09, 0), 0.036, 0.040, c, 14, false)
	k.cyl("plain", p + Vector3(0, 0.075, 0), p + Vector3(0, 0.076, 0), 0.038, 0.038, Color("#3a2418"), 14)
	for i in 5:
		var a0 := -PI * 0.5 + PI * i / 5.0
		var a1 := a0 + PI / 5.0
		k.cyl("plain", p + Vector3(0.036 + cos(a0) * 0.026, 0.045 + sin(a0) * 0.026, 0),
			p + Vector3(0.036 + cos(a1) * 0.026, 0.045 + sin(a1) * 0.026, 0), 0.006, 0.006, c, 6)


func _logs(k: HouseKit, p: Vector3, l: float) -> void:
	for e: Array in [[-0.09, 0.06, 0.1], [0.09, 0.06, -0.12], [0.0, 0.16, 0.3]]:
		var d := Vector3(cos(e[2]), 0, sin(e[2])) * l * 0.5
		var c := p + Vector3(0, e[1], e[0])
		k.cyl("wood", c - d, c + d, 0.055, 0.05, Color("#4a3324"), 9)


## Open shelves with books and a few odds and ends.
func _shelf(k: HouseKit, w: float, h: float, d: float, c: Color, sd: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	for s: float in [-1.0, 1.0]:
		k.box("wood", Vector3(s * (w * 0.5 - 0.015), h * 0.5, 0), Vector3(0.03, h, d), c)
	k.box("wood", Vector3(0, h * 0.5, d * 0.5 - 0.008), Vector3(w, h, 0.016), c.darkened(0.2))
	var rows := 5
	for i in rows + 1:
		k.box("wood", Vector3(0, 0.06 + (h - 0.075) * i / rows, 0), Vector3(w - 0.04, 0.026, d), c)
	var covers: Array[Color] = [Color("#7d2f27"), Color("#2f4d5c"), BRASS, Color("#445a43"), Color("#d8cfbd"), Color("#34302e"), Color("#a05a34")]
	for i in rows:
		var y := 0.073 + (h - 0.075) * i / rows
		var x := -w * 0.5 + 0.05
		var stop := w * 0.5 - (0.06 if i % 2 == 0 else 0.34)
		while x < stop:
			var bw := rng.randf_range(0.022, 0.052)
			var bh := rng.randf_range(0.20, 0.30)
			var bd := rng.randf_range(0.15, 0.21)
			k.box("plain", Vector3(x + bw * 0.5, y + bh * 0.5, d * 0.5 - 0.03 - bd * 0.5), Vector3(bw - 0.002, bh, bd),
				covers[rng.randi() % covers.size()].darkened(rng.randf() * 0.2))
			x += bw
		var vx := w * 0.5 - 0.18
		if i == 1:
			_plant(k, Vector3(vx, y, 0), 0.07, 0.13, rng)
		elif i == 3:                    # a trophy cup
			var gold := Color("#d3a640")
			k.cyl("metal", Vector3(vx, y, 0), Vector3(vx, y + 0.03, 0), 0.05, 0.04, DARK, 12)
			k.cyl("metal", Vector3(vx, y + 0.03, 0), Vector3(vx, y + 0.10, 0), 0.012, 0.012, gold, 8)
			k.cyl("metal", Vector3(vx, y + 0.10, 0), Vector3(vx, y + 0.21, 0), 0.025, 0.065, gold, 14)


func _plant(k: HouseKit, p: Vector3, r: float, h: float, rng: RandomNumberGenerator) -> void:
	k.cyl("paint", p, p + Vector3(0, r * 1.5, 0), r * 0.75, r, CLAY, 14)
	for i in 16:
		var a := TAU * i / 16.0 + rng.randf() * 0.4
		var tall := h * rng.randf_range(0.55, 1.15)
		var out := r * rng.randf_range(1.0, 2.3)
		var d := Vector3(cos(a), 0, sin(a))
		var p0 := p + Vector3(0, r * 1.4, 0)
		var p1 := p0 + d * out * 0.45 + Vector3(0, tall * 0.75, 0)
		var p2 := p0 + d * out + Vector3(0, tall * (0.6 if i % 2 == 0 else 0.95), 0)
		var side := d.cross(Vector3.UP) * h * 0.075
		var leaf := Color("#4e7443").lerp(Color("#7d9a58"), rng.randf())
		for n: float in [-1.0, 1.0]:
			var up := (d * -0.4 + Vector3.UP).normalized() * n
			k.tri("plain", p0, p1 - side, p1 + side, up, up, up, leaf)
			k.tri("plain", p1 - side, p2, p1 + side, up, up, up, leaf)


# ---------------------------------------------------------------- kitchen and desk

func _kitchen(k: HouseKit) -> void:
	var front := Color("#51685f")
	# counters along the back wall: sink under the window, stove at the end
	k.xf = at(-4.05, -4.60, 180)
	k.box("wood", Vector3(0, 0.47, 0.02), Vector3(5.6, 0.78, 0.58), front)
	k.box("plain", Vector3(0, 0.04, 0.05), Vector3(5.6, 0.08, 0.5), DARK)
	k.rbox("wood", Vector3(0, 0.885, 0), Vector3(5.64, 0.05, 0.66), 0.01, OAK)
	for i in 8:
		var x := -2.45 + i * 0.7
		if i == 6:
			continue
		k.box("wood", Vector3(x, 0.46, -0.275), Vector3(0.66, 0.70, 0.018), front.lightened(0.07))
		k.cyl("metal", Vector3(x - 0.07, 0.74, -0.30), Vector3(x + 0.07, 0.74, -0.30), 0.006, 0.006, BRASS, 6)
	k.box("metal", Vector3(1.75, 0.46, -0.28), Vector3(0.66, 0.72, 0.03), Color("#b9babb"))
	k.box("plain", Vector3(1.75, 0.42, -0.297), Vector3(0.5, 0.36, 0.008), Color("#101012"))
	k.cyl("metal", Vector3(1.48, 0.68, -0.33), Vector3(2.02, 0.68, -0.33), 0.011, 0.011, STEEL, 8)
	k.box("plain", Vector3(1.75, 0.915, 0), Vector3(0.62, 0.014, 0.5), Color("#151517"))
	for x: float in [1.6, 1.9]:
		for z: float in [-0.12, 0.12]:
			k.cyl("plain", Vector3(x, 0.922, z), Vector3(x, 0.926, z), 0.085, 0.085, Color("#2b2b2f"), 18)
	k.cyl("metal", Vector3(1.9, 0.926, 0.12), Vector3(1.9, 1.06, 0.12), 0.09, 0.10, Color("#a33d2a"), 16)
	k.ball("metal", Vector3(1.9, 1.07, 0.12), Vector3(0.10, 0.03, 0.10), Color("#a33d2a"), 6, 16)
	k.box("metal", Vector3(1.75, 2.05, 0.08), Vector3(0.66, 0.10, 0.46), STEEL)
	k.box("metal", Vector3(1.75, 2.4, 0.16), Vector3(0.28, 0.6, 0.28), STEEL)
	k.box("metal", Vector3(-0.95, 0.905, -0.02), Vector3(0.60, 0.012, 0.42), STEEL)
	k.box("plain", Vector3(-0.95, 0.912, -0.02), Vector3(0.52, 0.006, 0.34), Color("#4d5052"))
	k.cyl("metal", Vector3(-0.95, 0.91, 0.22), Vector3(-0.95, 1.18, 0.22), 0.013, 0.013, STEEL, 8)
	k.cyl("metal", Vector3(-0.95, 1.18, 0.22), Vector3(-0.95, 1.15, 0.03), 0.013, 0.011, STEEL, 8)
	_mug(k, Vector3(0.1, 0.91, 0.05), Color("#3c6e71"))
	k.rbox("plain", Vector3(0.75, 1.07, 0.1), Vector3(0.22, 0.32, 0.26), 0.02, Color("#1d1d20"))
	k.box("wood", Vector3(-2.25, 1.06, 0.25), Vector3(0.28, 0.32, 0.02), OAK.darkened(0.1), Basis(Vector3.RIGHT, 0.15))
	for e: Array in [[-2.35, 0.9], [0.75, 1.0]]:
		k.box("wood", Vector3(e[0], 1.95, 0.14), Vector3(e[1], 0.66, 0.34), front)
		for s: float in [-0.25, 0.25]:
			k.box("wood", Vector3(e[0] + s * e[1], 1.95, -0.037), Vector3(e[1] * 0.48, 0.62, 0.016), front.lightened(0.07))
		k.solid(Vector3(e[0], 1.95, 0.14), Vector3(e[1], 0.66, 0.36))
	k.solid(Vector3(0, 0.46, 0), Vector3(5.66, 0.92, 0.68))
	# fridge (HouseProps builds it, its door opens); you bump into its box
	k.xf = at(-0.76, -4.56, 180)
	k.solid(Vector3(0, 0.95, 0), Vector3(0.76, 1.9, 0.70))
	# island, with a bowl of fruit
	k.xf = at(-4.2, -2.35, 180)
	k.box("wood", Vector3(0, 0.45, -0.08), Vector3(2.9, 0.90, 0.56), WALNUT)
	k.rbox("wood", Vector3(0, 0.925, 0), Vector3(3.1, 0.05, 0.86), 0.012, OAK)
	k.ball("paint", Vector3(0.3, 0.985, 0), Vector3(0.17, 0.05, 0.17), CREAM, 6, 16)
	for e: Array in [[0.24, 0.05, "#c8482f"], [0.37, 0.04, "#d9b36a"], [0.31, -0.06, "#7d9a58"]]:
		k.ball("plain", Vector3(e[0], 1.05, e[1]), Vector3.ONE * 0.048, Color(String(e[2])), 7, 10)
	k.solid(Vector3(0, 0.475, 0), Vector3(3.1, 0.95, 0.86))
	for x: float in [-5.2, -4.2, -3.2]:
		_seat(x, -1.60, 0, 0.66, "Sit at the counter", {"recline": 3.0, "foot": 0.22, "reach": 0.24})
	k.xf = Transform3D()


# ---------------------------------------------------------------- stairs

## Straight stairs up the workshop wall: steps you see, one smooth slope you walk on (no snagging on
## the nosings), a half wall on the open side and a balustrade round the stairwell upstairs.
func _stairs(k: HouseKit, s: HouseKit, u: HouseKit, us: HouseKit) -> void:
	var w := ST_X1 - ST_X0
	var xc := (ST_X0 + ST_X1) * 0.5
	var rise := F / ST_N
	var tread := (ST_Z1 - ST_Z0) / (ST_N - 1)
	for i in ST_N - 1:
		var z0 := ST_Z0 + tread * i
		var top := rise * (i + 1)
		k.box("paint", Vector3(xc, top * 0.5, z0 + tread * 0.5), Vector3(w, top, tread), TRIM)
		k.box("wood", Vector3(xc, top - 0.012, z0 + tread * 0.5 - 0.02), Vector3(w + 0.01, 0.03, tread + 0.04), OAK)
		var sh := maxf(top - 0.14, 0.02)
		k.solid(Vector3(xc, sh * 0.5, z0 + tread * 0.5), Vector3(w, sh, tread))
	var a := Vector3(xc, 0, ST_Z0 - 0.12)
	var b := Vector3(xc, F, ST_Z1)
	var ang := atan2(F, ST_Z1 - a.z)
	var bs := Basis(Vector3.RIGHT, -ang)
	k.solid((a + b) * 0.5 + bs * Vector3(0, -0.15, 0), Vector3(w, 0.3, a.distance_to(b) + 0.02), bs)
	# the open side: closed below the steps, a stringer, then balusters and a handrail on the slope
	# up to where it meets the ceiling (above that the stairs go up through the stairwell)
	var x0 := ST_X0 - 0.10
	var zc := a.z + (CEIL - 1.0) / tan(ang)
	var zt := a.z + CEIL / tan(ang)                 # where the steps go into the ceiling
	for e: Array in [[x0, Vector3.LEFT], [ST_X0, Vector3.RIGHT]]:
		var x: float = e[0]
		var n: Vector3 = e[1]
		k.tri("paint", Vector3(x, 0, a.z), Vector3(x, 0, zt), Vector3(x, CEIL, zt), n, n, n, WALL)
		k.quad("paint", Vector3(x, 0, zt), Vector3(x, 0, ST_Z1), Vector3(x, CEIL, ST_Z1), Vector3(x, CEIL, zt), n, WALL)
	var lift := func(z: float, up: float) -> Vector3: return Vector3(ST_X0 - 0.05, (z - a.z) * tan(ang) + up, z)
	var s0: Vector3 = lift.call(a.z, 0.06)
	var s1: Vector3 = lift.call(zt, 0.06)
	k.box("paint", (s0 + s1) * 0.5, Vector3(0.12, 0.22, s0.distance_to(s1)), TRIM, bs)
	var h0: Vector3 = lift.call(a.z + 0.05, 0.95)
	var h1: Vector3 = lift.call(zc, 0.95)
	k.box("wood", (h0 + h1) * 0.5, Vector3(0.075, 0.06, h0.distance_to(h1)), OAK, bs)
	var z := a.z + 0.16
	while z < zc - 0.05:
		var lo: Vector3 = lift.call(z, 0.16)
		k.box("paint", lo + Vector3(0, 0.39, 0), Vector3(0.035, 0.80, 0.035), TRIM)
		z += 0.13
	k.box("wood", Vector3(ST_X0 - 0.05, 0.58, a.z + 0.02), Vector3(0.12, 1.16, 0.12), OAK.darkened(0.1))
	k.box("wood", Vector3(ST_X0 - 0.05, 1.18, a.z + 0.02), Vector3(0.15, 0.05, 0.15), OAK)
	for i in 10:                         # (upright boxes, stepping up with it: nothing juts out at the foot)
		var za := lerpf(a.z, zc, i / 10.0)
		var zb := lerpf(a.z, zc, (i + 1) / 10.0)
		var hb := minf((zb - a.z) * tan(ang) + 1.0, CEIL)
		k.solid(Vector3(ST_X0 - 0.05, hb * 0.5, (za + zb) * 0.5), Vector3(0.1, hb, zb - za))
	k.solid(Vector3(ST_X0 - 0.05, CEIL * 0.5, (zc + ST_Z1) * 0.5), Vector3(0.1, CEIL, ST_Z1 - zc))
	# upstairs: a balustrade along the stairwell's open sides
	for e: Array in [[Vector3(ST_X0 - 0.04, F, WELL_Z), Vector3(ST_X0 - 0.04, F, ST_Z1)], [Vector3(ST_X0 - 0.04, F, WELL_Z), Vector3(ST_X1, F, WELL_Z)]]:
		var q0: Vector3 = e[0]
		var q1: Vector3 = e[1]
		var d := q1 - q0
		var l := d.length()
		var rb := Basis.looking_at(d.normalized(), Vector3.UP)
		var c := (q0 + q1) * 0.5
		us.box("wood", c + Vector3(0, 0.96, 0), Vector3(0.09, 0.05, l + 0.09), OAK, rb)
		us.box("paint", c + Vector3(0, 0.06, 0), Vector3(0.07, 0.05, l), TRIM, rb)
		var m := int(l / 0.12)
		for i in m + 1:
			var p := q0 + d * (float(i) / m)
			us.box("paint", p + Vector3(0, 0.5, 0), Vector3(0.035, 0.88, 0.035), TRIM)
		us.solid(c + Vector3(0, 0.5, 0), Vector3(0.1, 1.0, l + 0.1), rb)
	us.box("wood", Vector3(ST_X0 - 0.04, F + 0.55, ST_Z1), Vector3(0.11, 1.1, 0.11), OAK.darkened(0.1))
	us.box("wood", Vector3(ST_X0 - 0.04, F + 0.55, WELL_Z), Vector3(0.11, 1.1, 0.11), OAK.darkened(0.1))


# ---------------------------------------------------------------- upstairs

## The hall at the top of the stairs (over the stairs' side of the house), the bedroom, and a walk-in
## closet in the bedroom's front corner where you change clothes (the mirror is House's).
func _upstairs(u: HouseKit, us: HouseKit) -> void:
	var inn := ["paint", WALL]
	var blue := ["paint", Color("#c9d3c6")]
	_wall(u, at(-0.6, 5, 90), 10, [[3.8, 4.7, F, F + 2.05, "door"]], blue, inn, F, TOP, F)
	_wall(u, at(-7, 1.0), 3.8, [], blue, inn, F, TOP, F)
	_wall(u, at(-3.2, 1.0, -90), 4.0, [[0.45, 1.35, F, F + 2.05, "door"]], blue, inn, F, TOP, F)
	_bed(u, us)
	_bedroom(u, us)
	_closet(u, us)
	# the hall: a runner, a bench under the window, a plant in the corner by the stairwell
	for e: Array in [[1.0, 4.4, 0.004, "#7d2f27"], [0.86, 4.26, 0.007, "#d8c6a4"]]:
		u.box("fabric", Vector3(0.0, F + e[2], 2.1), Vector3(e[0], 0.008, e[1]), Color(String(e[3])))
	u.xf = at(1.2, 2.25, 90, F)
	u.box("wood", Vector3(0, 0.21, 0.02), Vector3(1.3, 0.42, 0.42), WALNUT)
	u.rbox("fabric", Vector3(0, 0.45, 0.02), Vector3(1.26, 0.08, 0.4), 0.03, Color("#8c4a35"))
	for x: float in [-0.35, 0.35]:
		u.rbox("fabric", Vector3(x, 0.62, 0.17), Vector3(0.36, 0.3, 0.12), 0.05, Color("#d9b36a"), Basis(Vector3.RIGHT, 0.25))
	u.solid(Vector3(0, 0.25, 0.02), Vector3(1.32, 0.5, 0.44))
	u.xf = Transform3D()
	_seat(1.2, 2.25, 90, 0.47, "Sit by the window", {"floor": F, "recline": 10.0})
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	_plant(us, Vector3(1.0, F, -4.45), 0.17, 0.95, rng)
	us.solid_cyl(Vector3(1.0, F + 0.5, -4.45), 0.21, 1.0)
	for e: Array in [[0.45, 1.0], [-3.0, -1.6], [-5.0, 3.0]]:             # ceiling lights
		us.cyl("metal", Vector3(e[0], TOP - 0.05, e[1]), Vector3(e[0], TOP, e[1]), 0.2, 0.2, Color("#cfc8bb"), 20)
		us.cyl("glow", Vector3(e[0], TOP - 0.07, e[1]), Vector3(e[0], TOP - 0.05, e[1]), 0.17, 0.17, Color("#ffe8c4"), 20)


func _bed(u: HouseKit, us: HouseKit) -> void:
	u.xf = at(-3.0, -3.87, 180, F)                # head to the back wall, the foot toward the room
	u.box("wood", Vector3(0, 0.2, 0), Vector3(1.64, 0.28, 2.12), WALNUT)
	for x: float in [-0.74, 0.74]:
		for z: float in [-0.98, 0.98]:
			u.box("wood", Vector3(x, 0.03, z), Vector3(0.08, 0.06, 0.08), DARK)
	u.rbox("fabric", Vector3(0, 0.44, 0), Vector3(1.56, 0.2, 2.02), 0.05, Color("#efe9dc"))
	u.rbox("fabric", Vector3(0, 0.56, -0.28), Vector3(1.62, 0.07, 1.46), 0.03, Color("#39536b"))
	u.rbox("fabric", Vector3(0, 0.605, -0.82), Vector3(1.66, 0.07, 0.38), 0.03, CLAY)
	for x: float in [-0.37, 0.37]:
		u.rbox("fabric", Vector3(x, 0.61, 0.72), Vector3(0.64, 0.13, 0.38), 0.06, Color("#f4f1ea"), Basis(Vector3.RIGHT, -0.18))
	u.box("wood", Vector3(0, 0.62, 1.03), Vector3(1.74, 1.04, 0.08), WALNUT.darkened(0.1))
	u.box("wood", Vector3(0, 1.15, 1.03), Vector3(1.8, 0.05, 0.12), WALNUT)
	u.solid(Vector3(0, 0.28, 0), Vector3(1.64, 0.56, 2.12))
	u.solid(Vector3(0, 0.6, 1.03), Vector3(1.8, 1.2, 0.12))
	u.xf = Transform3D()
	for z: float in [-3.25, -3.95]:
		_seat(-2.43, z, -90, 0.56, "Sit on the bed", {"floor": F, "recline": 6.0})
	_seat(-3.0, -3.8, 180, 0.57, "Lie down", {"floor": F, "recline": 80.0, "foot": 0.47, "reach": 0.95, "lie": true,
		"exits": [Vector3(-1.15, 0, -0.1), Vector3(1.15, 0, -0.1), Vector3(0, 0, -1.6)], "aim": Vector3(0, 0, -0.75),
		"from": Vector3(0, 0, -1.5)})
	# a bedside table either side, a lamp on the left one
	for x: float in [-4.07, -1.93]:
		u.xf = at(x, -4.7, 180, F)
		u.rbox("wood", Vector3(0, 0.27, 0), Vector3(0.44, 0.5, 0.4), 0.015, OAK)
		u.box("wood", Vector3(0, 0.36, -0.203), Vector3(0.38, 0.16, 0.01), OAK.lightened(0.08))
		u.cyl("metal", Vector3(-0.05, 0.36, -0.212), Vector3(0.05, 0.36, -0.212), 0.006, 0.006, BRASS, 6)
		u.solid(Vector3(0, 0.27, 0), Vector3(0.46, 0.54, 0.42))
	u.xf = Transform3D()
	us.xf = at(-4.07, -4.72, 0, F + 0.52)
	us.cyl("paint", Vector3.ZERO, Vector3(0, 0.16, 0), 0.07, 0.05, Color("#3c6e71"), 14)
	us.cyl("glow", Vector3(0, 0.14, 0), Vector3(0, 0.34, 0), 0.13, 0.09, Color("#ffd9a0"), 18, false)
	us.xf = Transform3D()
	_thing(Vector3(-4.07, F + 0.75, -4.65), "Lamps", house.toggle_lamps)
	_mug(u, Vector3(-1.85, F + 0.52, -4.75), CREAM)


func _bedroom(u: HouseKit, us: HouseKit) -> void:
	for e: Array in [[2.7, 2.1, 0.005, "#3c6e71"], [2.45, 1.85, 0.008, "#d8cfbd"]]:
		u.box("fabric", Vector3(-3.0, F + e[2], -2.35), Vector3(e[0], 0.01, e[1]), Color(String(e[3])))
	# desk and computer, against the hall wall
	u.xf = at(-1.02, -2.1, 90, F)
	u.rbox("wood", Vector3(0, 0.735, 0), Vector3(1.5, 0.04, 0.68), 0.01, OAK)
	for x: float in [-0.70, 0.70]:
		u.box("wood", Vector3(x, 0.36, 0), Vector3(0.04, 0.72, 0.6), OAK.darkened(0.1))
	var case := Color("#101013")
	u.box("plain", Vector3(0, 1.07, 0.16), Vector3(0.74, 0.44, 0.03), case)
	u.box("glow", Vector3(0, 1.07, 0.143), Vector3(0.70, 0.40, 0.004), Color("#24404a"))
	u.box("glow", Vector3(0, 1.20, 0.140), Vector3(0.30, 0.05, 0.004), Color("#d4743c"))
	for i in 4:
		u.box("glow", Vector3(-0.24 + i * 0.16, 1.02, 0.140), Vector3(0.14, 0.18, 0.004), Color("#4d7482").lightened(i * 0.06))
	u.box("plain", Vector3(0, 0.80, 0.20), Vector3(0.06, 0.12, 0.03), case)
	u.box("plain", Vector3(0, 0.76, 0.18), Vector3(0.24, 0.012, 0.16), case)
	u.rbox("plain", Vector3(0, 0.767, -0.12), Vector3(0.42, 0.02, 0.14), 0.006, Color("#232327"), Basis(), 1)
	u.rbox("plain", Vector3(0.30, 0.77, -0.12), Vector3(0.06, 0.03, 0.10), 0.012, Color("#232327"), Basis(), 1)
	_mug(u, Vector3(-0.5, 0.755, 0.0), Color("#d9b36a"))
	u.box("plain", Vector3(0.55, 0.88, 0.1), Vector3(0.12, 0.26, 0.24), Color("#1b1b1f"))
	u.solid(Vector3(0, 0.40, 0), Vector3(1.5, 0.80, 0.70))
	u.solid(Vector3(0, 1.07, 0.16), Vector3(0.74, 0.44, 0.06))
	u.xf = Transform3D()
	_seat(-1.86, -2.1, -90, 0.48, "Sit at the computer", {"floor": F, "recline": 8.0, "reach": 0.34,
		"use": "computer", "label_use": "Use the computer", "from": Vector3(0, 0, 0.8)})
	_desk_chair(us, at(-1.86, -2.1, -90, F))
	# an armchair by the west window
	_armchair(u, at(-6.3, -1.8, -90, F), Color("#7b4b6b"))
	_seat(-6.24, -1.8, -90, 0.46, "Sit down", {"floor": F, "recline": 17.0})
	# a chest of drawers against the closet, a bean bag in the corner
	u.xf = at(-2.88, 3.6, -90, F)
	u.rbox("wood", Vector3(0, 0.45, 0), Vector3(1.2, 0.86, 0.48), 0.015, WALNUT)
	for i in 3:
		for x: float in [-0.29, 0.29]:
			u.box("wood", Vector3(x, 0.2 + i * 0.26, -0.243), Vector3(0.54, 0.22, 0.012), WALNUT.lightened(0.1))
			u.cyl("metal", Vector3(x - 0.06, 0.24 + i * 0.26, -0.255), Vector3(x + 0.06, 0.24 + i * 0.26, -0.255), 0.006, 0.006, BRASS, 6)
	u.solid(Vector3(0, 0.45, 0), Vector3(1.22, 0.9, 0.5))
	var gold := Color("#d3a640")
	u.cyl("metal", Vector3(0.3, 0.88, 0), Vector3(0.3, 0.92, 0), 0.07, 0.06, DARK, 12)
	u.cyl("metal", Vector3(0.3, 0.92, 0), Vector3(0.3, 1.02, 0), 0.015, 0.015, gold, 8)
	u.cyl("metal", Vector3(0.3, 1.02, 0), Vector3(0.3, 1.18, 0), 0.03, 0.08, gold, 14)
	u.xf = Transform3D()
	u.xf = at(-1.45, 3.75, 25, F)
	u.ball("fabric", Vector3(0, 0.22, 0), Vector3(0.50, 0.24, 0.50), Color("#c99a3d"), 9, 18)
	u.ball("fabric", Vector3(0, 0.44, 0.24), Vector3(0.40, 0.32, 0.25), Color("#d2a647"), 9, 18)
	u.solid_cyl(Vector3(0, 0.25, 0.04), 0.46, 0.5)
	u.xf = Transform3D()
	_seat(-1.45, 3.77, 25, 0.34, "Flop down", {"floor": F, "recline": 32.0, "reach": 0.52})


## Walk-in closet: clothes on a rail, shelves of folded things, shoes and helmets, a bench and a long mirror.
func _closet(u: HouseKit, us: HouseKit) -> void:
	u.box("fabric", Vector3(-5.1, F + 0.005, 3.0), Vector3(3.76, 0.01, 3.84), Color("#b8ab95"))
	# the rail along the west wall
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var cloth: Array[Color] = [Color("#2f4d5c"), Color("#c8482f"), Color("#e6dac2"), Color("#445a43"), Color("#1d1d20"),
		Color("#d9b36a"), Color("#7b4b6b"), Color("#5a6f8a"), Color("#8c4a35"), Color("#a7a9aa")]
	u.cyl("metal", Vector3(-6.62, F + 1.82, 1.25), Vector3(-6.62, F + 1.82, 4.75), 0.014, 0.014, STEEL, 8)
	for z: float in [1.25, 4.75]:
		u.cyl("metal", Vector3(-6.92, F + 1.82, z), Vector3(-6.62, F + 1.82, z), 0.012, 0.012, STEEL, 6)
	# real clothes on hangers: tees, jerseys, hoodies, jackets, jeans (HouseKit.garment), facing along the rail
	var kinds := ["tee", "long", "hoodie", "jacket", "tee", "jeans", "long", "hoodie"]
	var z := 1.45
	var gi := 0
	while z < 4.6:
		var kind: String = kinds[(gi * 5 + rng.randi_range(0, 2)) % kinds.size()]
		var c := cloth[rng.randi() % cloth.size()]
		var trim := cloth[rng.randi() % cloth.size()] if kind == "long" else c.darkened(0.25)
		if kind == "jeans":
			c = [Color("#2f4a6b"), Color("#3b5577"), Color("#22252b"), Color("#6b6355")][rng.randi() % 4]
		var b := Basis(Vector3.UP, rng.randf_range(-0.12, 0.12))      # (width out from the wall, like on a real rail)
		u.garment(kind, Vector3(-6.62, F + 1.835, z), b, c, trim)
		z += rng.randf_range(0.10, 0.15) + (0.04 if kind == "hoodie" or kind == "jacket" else 0.0)
		gi += 1
	u.solid(Vector3(-6.62, F + 1.0, 3.0), Vector3(0.62, 2.0, 3.7))
	# shelves along the front wall: folded clothes, shoes below, helmets on top
	u.xf = at(-4.8, 4.71, 180, F)
	var sw := 2.8
	for s: float in [-1.0, 1.0]:
		u.box("wood", Vector3(s * sw * 0.5, 1.1, 0), Vector3(0.03, 2.2, 0.42), OAK)
	for i in 5:
		u.box("wood", Vector3(0, 0.08 + i * 0.5, 0), Vector3(sw, 0.03, 0.42), OAK)
	u.box("wood", Vector3(0, 1.1, 0.2), Vector3(sw, 2.2, 0.012), OAK.darkened(0.2))
	for i in 7:                                        # shoes
		var x := -1.25 + i * 0.36
		for side: float in [-0.055, 0.055]:
			u.rbox("plain", Vector3(x + side, 0.14, -0.03), Vector3(0.1, 0.09, 0.27), 0.035, cloth[(i * 3) % cloth.size()].darkened(0.2))
	for row in [1, 2]:                                 # folded stacks
		var x := -1.2
		while x < 1.2:
			var c := cloth[rng.randi() % cloth.size()]
			var n := rng.randi_range(2, 5)
			for j in n:
				u.rbox("fabric", Vector3(x + 0.15, 0.08 + row * 0.5 + 0.035 + j * 0.06, 0.0), Vector3(0.3, 0.055, 0.3), 0.02, c.lightened(j * 0.03))
			x += 0.38
	for i in 4:                                        # helmets and goggles
		var x := -1.05 + i * 0.7
		var c := cloth[(i * 7 + 1) % cloth.size()]
		u.ball("paint", Vector3(x, 1.6, 0), Vector3(0.15, 0.13, 0.17), c, 8, 14)
		u.box("paint", Vector3(x, 1.6, -0.17), Vector3(0.22, 0.035, 0.05), c.darkened(0.3))
		u.rbox("plain", Vector3(x + 0.33, 1.66, -0.05), Vector3(0.18, 0.06, 0.05), 0.02, Color("#d4743c"))
	u.solid(Vector3(0, 1.1, 0), Vector3(sw + 0.04, 2.2, 0.44))
	u.xf = Transform3D()
	# a bench to sit and pull your boots on (the camera can pass it)
	us.xf = at(-4.6, 4.0, 0, F)
	us.rbox("fabric", Vector3(0, 0.40, 0), Vector3(1.0, 0.1, 0.4), 0.04, Color("#4f6472"))
	for x: float in [-0.44, 0.44]:
		for zz: float in [-0.15, 0.15]:
			us.cyl("wood", Vector3(x, 0, zz), Vector3(x, 0.35, zz), 0.02, 0.02, WALNUT, 8)
	us.solid(Vector3(0, 0.22, 0), Vector3(1.02, 0.45, 0.42))
	us.xf = Transform3D()
	_seat(-4.6, 4.02, 0, 0.45, "Sit down", {"floor": F, "recline": 4.0})
	# the long mirror's frame (House puts the glass in it)
	u.box("wood", Vector3(-5.0, F + 1.12, 1.095), Vector3(0.92, 1.92, 0.03), WALNUT)
	house.mirror = {"at": Vector3(-5.0, F + 1.12, 1.112), "size": Vector2(0.8, 1.8), "n": Vector3.BACK,
		"room": AABB(Vector3(-7.0, F - 0.3, 1.0), Vector3(3.8, 3.0, 4.0)), "stand": Vector3(-5.0, F, 2.75)}
	_thing(Vector3(-5.0, F + 1.1, 1.2), "Change clothes", "closet", 0.6)


func _desk_chair(k: HouseKit, xf: Transform3D) -> void:
	k.xf = xf
	var seat := Color("#2f3237")
	k.rbox("fabric", Vector3(0, 0.45, 0), Vector3(0.48, 0.08, 0.46), 0.035, seat)
	k.rbox("fabric", Vector3(0, 0.80, 0.24), Vector3(0.44, 0.50, 0.07), 0.03, seat, Basis(Vector3.RIGHT, 0.12))
	k.cyl("metal", Vector3(0, 0.10, 0), Vector3(0, 0.42, 0), 0.025, 0.025, STEEL, 10)
	k.cyl("metal", Vector3(0, 0.40, 0.18), Vector3(0, 0.62, 0.25), 0.016, 0.016, STEEL, 8)
	for i in 5:
		var d := Vector3(cos(TAU * i / 5.0), 0, sin(TAU * i / 5.0))
		k.cyl("metal", Vector3(0, 0.11, 0), d * 0.26 + Vector3(0, 0.065, 0), 0.016, 0.012, STEEL, 7)
		k.ball("plain", d * 0.26 + Vector3(0, 0.03, 0), Vector3.ONE * 0.03, DARK, 6, 8)
	k.solid_cyl(Vector3(0, 0.25, 0), 0.25, 0.5)
	k.xf = Transform3D()


func _armchair(k: HouseKit, xf: Transform3D, chair: Color) -> void:
	k.xf = xf
	k.rbox("fabric", Vector3(0, 0.22, 0), Vector3(0.86, 0.24, 0.84), 0.06, chair.darkened(0.12))
	k.rbox("fabric", Vector3(0, 0.39, -0.05), Vector3(0.58, 0.16, 0.66), 0.06, chair)
	k.rbox("fabric", Vector3(0, 0.66, 0.33), Vector3(0.80, 0.66, 0.20), 0.09, chair, Basis(Vector3.RIGHT, 0.14))
	for s: float in [-1.0, 1.0]:
		k.rbox("fabric", Vector3(s * 0.38, 0.40, -0.02), Vector3(0.16, 0.44, 0.80), 0.07, chair.darkened(0.05))
		for z: float in [-0.34, 0.34]:
			k.cyl("wood", Vector3(s * 0.34, 0, z), Vector3(s * 0.34, 0.11, z), 0.018, 0.028, WALNUT, 8)
	k.solid(Vector3(0, 0.23, 0), Vector3(0.94, 0.46, 0.88))
	k.solid(Vector3(0, 0.5, 0.36), Vector3(0.94, 1.0, 0.18))
	k.xf = Transform3D()


# ---------------------------------------------------------------- workshop

func _workshop(k: HouseKit) -> void:
	# the bike's mat; Main stands your real bike on it
	var b := House.BIKE_AT
	k.box("fabric", Vector3(b.x, 0.006, b.z), Vector3(0.95, 0.012, 2.3), Color("#33363a"))
	k.box("fabric", Vector3(b.x, 0.009, b.z), Vector3(0.85, 0.012, 2.2), Color("#4a4e53"))
	# (it hangs in a work stand by the seat post: House builds that to fit the bike)
	k.solid(Vector3(b.x + 0.52, 0.7, b.z - 0.2), Vector3(0.36, 1.4, 0.36))      # the stand's mast (the bike's own solids: House)
	# workbench with a vice and bottles
	k.xf = at(4.0, -4.56, 180)
	k.rbox("wood", Vector3(0, 0.90, 0), Vector3(3.2, 0.07, 0.70), 0.01, OAK.darkened(0.12))
	for x: float in [-1.5, 1.5]:
		for z: float in [-0.28, 0.28]:
			k.box("wood", Vector3(x, 0.43, z), Vector3(0.09, 0.87, 0.09), OAK.darkened(0.25))
	k.box("wood", Vector3(0, 0.24, 0), Vector3(3.0, 0.03, 0.56), OAK.darkened(0.2))
	k.box("metal", Vector3(-1.05, 0.60, -0.02), Vector3(0.62, 0.50, 0.52), Color("#8f2f22"))
	for i in 4:
		k.cyl("metal", Vector3(-1.25, 0.43 + i * 0.12, -0.29), Vector3(-0.85, 0.43 + i * 0.12, -0.29), 0.007, 0.007, STEEL, 6)
	k.rbox("metal", Vector3(0.1, 0.41, 0), Vector3(0.50, 0.30, 0.30), 0.02, Color("#39536b"))
	k.rbox("plain", Vector3(0.85, 0.40, 0.02), Vector3(0.46, 0.28, 0.36), 0.02, Color("#c99a3d"))
	k.rbox("metal", Vector3(1.25, 1.0, -0.2), Vector3(0.14, 0.14, 0.26), 0.02, Color("#4b6478"))
	k.cyl("metal", Vector3(1.25, 0.97, -0.34), Vector3(1.25, 0.97, -0.42), 0.012, 0.012, STEEL, 8)
	for e: Array in [[-0.3, "#c8482f", 0.19], [-0.2, "#dccf9d", 0.15], [-0.1, "#3c6e71", 0.21]]:
		k.cyl("plain", Vector3(e[0], 0.935, 0.18), Vector3(e[0], 0.935 + e[2], 0.18), 0.033, 0.033, Color(String(e[1])), 12)
		k.cyl("plain", Vector3(e[0], 0.935 + e[2], 0.18), Vector3(e[0], 0.975 + e[2], 0.18), 0.012, 0.010, DARK, 8)
	k.solid(Vector3(0, 0.47, 0), Vector3(3.22, 0.94, 0.72))
	_thing(Vector3(4.0, 1.0, -4.3), "Work on the bike", "garage", 1.0)
	# tools hang either side of the window
	for s: float in [-1.0, 1.0]:
		k.box("wood", Vector3(s * 1.45, 1.65, 0.33), Vector3(0.78, 0.90, 0.02), Color("#b79a6f"))
		for i in 5:
			var x := s * 1.45 - 0.28 + i * 0.14
			k.cyl("metal", Vector3(x, 1.95, 0.31), Vector3(x, 1.81 - 0.03 * i, 0.31), 0.010, 0.008, STEEL, 6)
			k.cyl("metal", Vector3(x, 1.97, 0.316), Vector3(x, 1.97, 0.302), 0.022, 0.022, STEEL, 10)
			k.cyl("plain", Vector3(x, 1.60, 0.31), Vector3(x, 1.48, 0.31), 0.015, 0.013, CLAY if i % 2 == 0 else Color("#2f4d5c"), 8)
			k.cyl("metal", Vector3(x, 1.48, 0.31), Vector3(x, 1.36, 0.31), 0.005, 0.005, STEEL, 6)
	# steel shelves with boxes, tyres on the wall and in the corner
	k.xf = at(6.66, -2.5, 90)
	for x: float in [-0.78, 0.78]:
		for z: float in [-0.2, 0.2]:
			k.box("metal", Vector3(x, 0.95, z), Vector3(0.04, 1.9, 0.04), STEEL.darkened(0.3))
	for i in 4:
		k.box("metal", Vector3(0, 0.15 + i * 0.56, 0), Vector3(1.62, 0.03, 0.44), STEEL.darkened(0.1))
	for e: Array in [[-0.5, 0, 0.42, "#a37c4f"], [0.1, 0, 0.5, "#8a6841"], [0.56, 0, 0.30, "#39536b"],
			[-0.42, 1, 0.52, "#a37c4f"], [0.35, 1, 0.60, "#4f5a4c"], [-0.2, 2, 0.7, "#8a6841"], [0.5, 2, 0.36, "#8f2f22"]]:
		k.rbox("paint", Vector3(e[0], 0.295 + e[1] * 0.56, 0), Vector3(e[2], 0.26, 0.34), 0.012, Color(String(e[3])), Basis(), 1)
	k.solid(Vector3(0, 0.96, 0), Vector3(1.64, 1.92, 0.48))
	k.xf = at(6.86, 3.6, 90)
	for x: float in [-0.75, 0.0]:
		_tyre(k, Vector3(x, 1.86, 0), Basis(Vector3.RIGHT, PI * 0.5), 0.36)
	k.xf = at(2.0, 4.35)
	for i in 4:
		_tyre(k, Vector3(0.02 * (i % 2), 0.035 + i * 0.066, 0.02 * ((i + 1) % 2)), Basis(), 0.35)
	k.solid_cyl(Vector3(0, 0.17, 0), 0.37, 0.34)
	# an old couch
	k.xf = at(2.12, -2.1, -90)
	var old := Color("#6f5a46")
	k.rbox("fabric", Vector3(0, 0.24, 0), Vector3(1.7, 0.40, 0.84), 0.07, old)
	for x: float in [-0.36, 0.36]:
		k.rbox("fabric", Vector3(x, 0.39, -0.06), Vector3(0.70, 0.15, 0.66), 0.06, old.lightened(0.08))
	k.rbox("fabric", Vector3(0, 0.60, 0.31), Vector3(1.7, 0.60, 0.22), 0.09, old.darkened(0.05))
	for s: float in [-1.0, 1.0]:
		k.rbox("fabric", Vector3(s * 0.80, 0.38, 0), Vector3(0.18, 0.46, 0.82), 0.08, old.darkened(0.08))
	k.solid(Vector3(0, 0.23, 0), Vector3(1.76, 0.46, 0.88))
	k.solid(Vector3(0, 0.45, 0.33), Vector3(1.76, 0.90, 0.22))
	for z: float in [-2.46, -1.74]:
		_seat(2.16, z, -90, 0.46, "Sit down", {"recline": 17.0})
	# a red tool chest in the corner, a compressor in the other
	k.xf = at(6.35, -4.55, 180)
	var red := Color("#b3262c")
	k.rbox("metal", Vector3(0, 0.55, 0), Vector3(0.86, 0.86, 0.52), 0.02, red, Basis(), 1)
	for i in 5:
		k.box("metal", Vector3(0, 0.25 + i * 0.15, -0.265), Vector3(0.78, 0.13, 0.012), red.lightened(0.08))
		k.cyl("metal", Vector3(-0.28, 0.29 + i * 0.15, -0.283), Vector3(0.28, 0.29 + i * 0.15, -0.283), 0.007, 0.007, STEEL, 6)
	for x: float in [-0.36, 0.36]:
		for z: float in [-0.18, 0.18]:
			k.cyl("plain", Vector3(x - 0.02, 0.06, z), Vector3(x + 0.02, 0.06, z), 0.06, 0.06, DARK, 12)
	k.rbox("plain", Vector3(-0.18, 1.02, 0.02), Vector3(0.34, 0.06, 0.24), 0.02, DARK, Basis(Vector3.UP, 0.3), 1)
	k.solid(Vector3(0, 0.5, 0), Vector3(0.9, 1.0, 0.56))
	k.xf = at(2.05, -4.45, 180)
	k.cyl("metal", Vector3(-0.38, 0.34, 0), Vector3(0.38, 0.34, 0), 0.19, 0.19, red, 18)
	k.ball("metal", Vector3(-0.38, 0.34, 0), Vector3(0.07, 0.19, 0.19), red, 6, 14)
	k.ball("metal", Vector3(0.38, 0.34, 0), Vector3(0.07, 0.19, 0.19), red, 6, 14)
	k.rbox("metal", Vector3(-0.08, 0.63, 0), Vector3(0.36, 0.22, 0.24), 0.03, DARK, Basis(), 1)
	k.cyl("metal", Vector3(0.22, 0.52, 0), Vector3(0.22, 0.72, 0), 0.055, 0.055, STEEL, 12)
	for x: float in [-0.3, 0.3]:
		k.cyl("plain", Vector3(x, 0.08, -0.17), Vector3(x, 0.08, -0.12), 0.08, 0.08, DARK, 14)
		k.box("metal", Vector3(x, 0.1, 0.1), Vector3(0.03, 0.2, 0.03), DARK)
	k.solid(Vector3(0, 0.38, 0), Vector3(0.96, 0.76, 0.42))
	# the name over the couch's end of the wall
	k.xf = at(1.60, 0.05, -90)
	k.box("planks", Vector3(0, 1.72, 0), Vector3(1.75, 0.52, 0.035), Color("#6b4a30"))
	for y: float in [1.45, 1.99]:
		k.box("wood", Vector3(0, y, -0.004), Vector3(1.81, 0.035, 0.05), DARK)
	var sign := Label3D.new()
	sign.text = "LOAM"
	sign.font = UiStyle.wordmark_font()
	sign.font_size = 120
	sign.outline_size = 0
	sign.pixel_size = 0.0031
	sign.modulate = Color("#f3ead6")
	sign.shaded = true
	sign.transform = k.xf * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 1.72, -0.021))
	house.add_child(sign)
	# the rack: a tray for each wheel line and a hoop to hold it (the bikes in it: House._fill_rack)
	for i in House.RACK:
		k.xf = House.rack_xf(i)
		k.box("metal", Vector3(0, 0.012, 0), Vector3(0.13, 0.024, 1.86), DARK.lightened(0.06))
		for s: float in [-1.0, 1.0]:
			k.box("metal", Vector3(s * 0.062, 0.035, 0), Vector3(0.008, 0.045, 1.86), red)
			k.cyl("metal", Vector3(s * 0.05, 0.02, -0.92), Vector3(s * 0.05, 0.46, -0.98), 0.010, 0.010, STEEL, 7)
		k.cyl("metal", Vector3(-0.05, 0.46, -0.98), Vector3(0.05, 0.46, -0.98), 0.010, 0.010, STEEL, 7)
	k.xf = Transform3D()


func _tyre(k: HouseKit, p: Vector3, b: Basis, r: float) -> void:
	const N := 28
	const M := 8
	var c := Color("#1b1b1d")
	for i in N:
		for j in M:
			var q := []
			for e: Array in [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]]:
				var a: float = TAU * e[0] / N
				var t: float = TAU * e[1] / M
				var d := Vector3(cos(a), 0, sin(a))
				var n := d * cos(t) + Vector3.UP * sin(t)
				q.append([p + b * (d * (r - 0.032) + n * 0.032), b * n])
			k.tri("plain", q[0][0], q[1][0], q[2][0], q[0][1], q[1][1], q[2][1], c)
			k.tri("plain", q[0][0], q[2][0], q[3][0], q[0][1], q[2][1], q[3][1], c)


# ---------------------------------------------------------------- porch

func _porch(k: HouseKit) -> void:
	var deck := Color("#8b6a49")
	k.box("planks", Vector3(-2.75, -0.15, 6.3), Vector3(8.5, 0.3, 2.6), deck)
	k.box("planks", Vector3(-2.75, 2.62, 6.46), Vector3(8.9, 0.08, 2.9), Color("#4a4440"), Basis(Vector3.RIGHT, deg_to_rad(6.0)))
	for x: float in [-6.9, -4.0, -1.0, 1.4]:
		k.box("paint", Vector3(x, 1.24, 7.5), Vector3(0.12, 2.5, 0.12), TRIM)
	# rails, open at the steps
	for y: Array in [[0.92, 0.06, 0.09], [0.12, 0.05, 0.06]]:
		k.box("paint", Vector3(-3.95, y[0], 7.5), Vector3(5.9, y[1], y[2]), TRIM)
		for x: float in [-6.9, 1.4]:
			k.box("paint", Vector3(x, y[0], 6.3), Vector3(y[2], y[1], 2.4), TRIM)
	for i in 41:
		k.box("paint", Vector3(-6.76 + i * 0.14, 0.52, 7.5), Vector3(0.035, 0.78, 0.035), TRIM)
	for i in 16:
		for x: float in [-6.9, 1.4]:
			k.box("paint", Vector3(x, 0.52, 5.25 + i * 0.14), Vector3(0.035, 0.78, 0.035), TRIM)
	for x: float in [-6.9, 1.4]:
		k.solid(Vector3(x, 1.25, 6.32), Vector3(0.12, 2.5, 2.48))
	k.solid(Vector3(-3.95, 1.25, 7.5), Vector3(6.02, 2.5, 0.12))
	# steps down to the yard; you walk on a smooth slope over them
	k.box("planks", Vector3(0.2, -0.20, 7.78), Vector3(2.25, 0.20, 0.36), deck.darkened(0.1))
	k.box("planks", Vector3(0.2, -0.27, 8.1), Vector3(2.25, 0.10, 0.36), deck.darkened(0.15))
	_ramp(k, Vector3(0.2, 0, 7.66), 2.3, 0.75)
	# the drive out of the workshop
	var out := 1.7
	k.box("paint", Vector3(4.4, LAWN * 0.5 - 0.05, 5.08 + out * 0.5), Vector3(3.3, 0.1, Vector2(out, LAWN).length()),
		CONCRETE.darkened(0.05), Basis(Vector3.RIGHT, atan2(-LAWN, out)))
	_ramp(k, Vector3(4.4, 0, 5.08), 3.3, out)
	k.box("gravel", Vector3(4.4, LAWN - 0.035, 12.8), Vector3(3.3, 0.1, 12.2), Color(0.85, 0.82, 0.78))
	# two porch chairs, a small table between
	var c := Color("#4f7a74")
	for x: float in [-5.4, -3.6]:
		k.xf = at(x, 5.75, 180)
		for i in 5:
			k.box("wood", Vector3(-0.24 + i * 0.12, 0.68, 0.30), Vector3(0.10, 0.80, 0.022), c, Basis(Vector3.RIGHT, 0.34))
			k.box("wood", Vector3(0, 0.39 - i * 0.012, 0.16 - i * 0.11), Vector3(0.58, 0.022, 0.10), c)
		for s: float in [-1.0, 1.0]:
			k.box("wood", Vector3(s * 0.35, 0.58, -0.05), Vector3(0.13, 0.025, 0.72), c)
			for z: float in [-0.34, 0.24]:
				k.box("wood", Vector3(s * 0.33, 0.285, z), Vector3(0.035, 0.57, 0.08), c.darkened(0.08))
		k.solid(Vector3(0, 0.20, 0), Vector3(0.84, 0.40, 0.80))
		k.solid(Vector3(0, 0.50, 0.40), Vector3(0.84, 1.0, 0.16))
		_seat(x, 5.72, 180, 0.40, "Sit on the porch", {"recline": 22.0, "reach": 0.48})
	k.xf = at(-4.5, 5.7)
	k.cyl("wood", Vector3(0, 0.46, 0), Vector3(0, 0.49, 0), 0.24, 0.24, OAK, 20)
	k.cyl("wood", Vector3.ZERO, Vector3(0, 0.46, 0), 0.05, 0.03, WALNUT, 10)
	k.cyl("wood", Vector3.ZERO, Vector3(0, 0.02, 0), 0.16, 0.16, WALNUT, 16)
	_mug(k, Vector3(0.06, 0.49, 0.04), CREAM)
	k.solid(Vector3(0, 0.25, 0), Vector3(0.98, 0.5, 0.40))
	k.xf = Transform3D()


## An unseen slope from the floor (its top edge at `p`) down to the yard, toward +Z.
func _ramp(k: HouseKit, p: Vector3, w: float, out: float) -> void:
	var l := Vector2(out, LAWN).length()
	var b := Basis(Vector3.RIGHT, atan2(-LAWN, out))
	k.solid(p + b * Vector3(0, -0.2, l * 0.5), Vector3(w, 0.4, l + 0.06), b)


# ---------------------------------------------------------------- lamps, stools, plants

func _thin(k: HouseKit) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for e: Array in [[-2.55, 3.35], [-6.5, 0.2]]:               # floor lamps
		k.xf = at(e[0], e[1])
		k.cyl("metal", Vector3.ZERO, Vector3(0, 0.025, 0), 0.15, 0.15, DARK, 18)
		k.cyl("metal", Vector3.ZERO, Vector3(0, 1.55, 0), 0.012, 0.012, DARK, 8)
		k.cyl("glow", Vector3(0, 1.38, 0), Vector3(0, 1.66, 0), 0.20, 0.13, Color("#ffd9a0"), 20, false)
		k.solid_cyl(Vector3(0, 0.85, 0), 0.13, 1.7)
		_thing(Vector3(e[0], 1.15, e[1]), "Lamps", house.toggle_lamps)
	k.xf = Transform3D()
	for e: Array in [[-6.55, 3.6, 0.17, 0.95], [-6.55, -0.85, 0.13, 0.6], [-6.45, 6.95, 0.16, 0.7]]:
		_plant(k, Vector3(e[0], 0, e[1]), e[2], e[3], rng)
		k.solid_cyl(Vector3(e[0], 0.5, e[1]), float(e[2]) + 0.04, 1.0)
	for x: float in [-5.2, -4.2, -3.2]:                          # stools at the island
		k.xf = at(x, -1.60)
		k.cyl("wood", Vector3(0, 0.62, 0), Vector3(0, 0.66, 0), 0.17, 0.18, OAK, 20)
		for i in 4:
			var d := Vector3(cos(TAU * (i + 0.5) / 4.0), 0, sin(TAU * (i + 0.5) / 4.0))
			var n := Vector3(cos(TAU * (i + 1.5) / 4.0), 0, sin(TAU * (i + 1.5) / 4.0))
			k.cyl("metal", d * 0.19, d * 0.12 + Vector3(0, 0.62, 0), 0.011, 0.011, DARK, 7)
			k.cyl("metal", d * 0.168 + Vector3(0, 0.22, 0), n * 0.168 + Vector3(0, 0.22, 0), 0.008, 0.008, DARK, 6)
		k.solid_cyl(Vector3(0, 0.33, 0), 0.19, 0.66)
	for x: float in [-5.1, -4.2, -3.3]:                          # hanging lamps over the island
		k.cyl("plain", Vector3(x, 1.95, -2.35), Vector3(x, CEIL, -2.35), 0.004, 0.004, DARK, 5)
		k.cyl("metal", Vector3(x, 1.78, -2.35), Vector3(x, 1.95, -2.35), 0.13, 0.03, Color("#26302c"), 18, false)
		k.ball("glow", Vector3(x, 1.82, -2.35), Vector3.ONE * 0.042, Color("#ffe2b0"), 7, 10)
	for z: float in [-2.4, 2.2]:                                 # strip lights in the workshop
		k.box("metal", Vector3(4.3, CEIL - 0.03, z), Vector3(0.14, 0.05, 1.5), Color("#cfd2d4"))
		k.box("glow", Vector3(4.3, CEIL - 0.065, z), Vector3(0.07, 0.03, 1.44), Color("#fff4e0"))
	k.cyl("glow", Vector3(-0.1, CEIL - 0.07, 2.6), Vector3(-0.1, CEIL, 2.6), 0.13, 0.15, Color("#ffe2b0"), 20)
	k.cyl("glow", Vector3(-2.75, 2.38, 5.2), Vector3(-2.75, 2.5, 5.2), 0.05, 0.06, Color("#ffd9a0"), 12)


# ---------------------------------------------------------------- yard

func _yard(k: HouseKit) -> void:
	const X := 14.0
	const Z0 := -11.0
	const Z1 := 19.0
	# fence behind the house and round the fire pit's side; the front right is open to the tracks (home_yard.gd)
	var rail := Color("#7a5a3c")
	for e: Array in [[Vector3(-X, LAWN, Z0), Vector3(8.0, LAWN, Z0)], [Vector3(1.0, LAWN, Z1), Vector3(-X, LAWN, Z1)], [Vector3(-X, LAWN, Z1), Vector3(-X, LAWN, Z0)]]:
		var a: Vector3 = e[0]
		var d: Vector3 = (e[1] as Vector3) - a
		var l := d.length()
		k.xf = Transform3D(Basis(Vector3.UP, atan2(-d.z, d.x)), a)
		var n := roundi(l / 2.0)
		for i in n + 1:
			k.box("timber", Vector3(l * i / n, 0.55, 0), Vector3(0.11, 1.1, 0.11), Color.WHITE.darkened(0.12) if Graphics.has_photos() else rail.darkened(0.1))
		for y: float in [0.45, 0.9]:
			k.box("timber", Vector3(l * 0.5, y, 0), Vector3(l, 0.11, 0.045), Color.WHITE if Graphics.has_photos() else rail)
		k.solid(Vector3(l * 0.5, 0.5, 0), Vector3(l + 0.2, 1.2, 0.2))
	# fire pit, four camp chairs round it
	var pit := Vector3(-5.0, LAWN, 12.6)
	k.xf = Transform3D(Basis(), pit)
	for i in 14:
		var a := TAU * i / 14.0
		k.rbox("rock", Vector3(cos(a) * 0.62, 0.11, sin(a) * 0.62), Vector3(0.22, 0.24, 0.26), 0.05,
			Color.WHITE.darkened(0.08 * (i % 4)), Basis(Vector3.UP, -a), 1)
	k.cyl("plain", Vector3.ZERO, Vector3(0, 0.03, 0), 0.55, 0.55, Color("#2a2320"), 18)
	_logs(k, Vector3(0, 0.02, 0), 0.7)
	k.solid_cyl(Vector3(0, 0.4, 0), 0.76, 0.8)
	var cloths: Array[Color] = [Color("#9c4431"), Color("#39536b"), Color("#c99a3d"), Color("#4f6b4a")]
	for i in 4:
		var a := PI * 0.25 + PI * 0.5 * i
		var p := pit + Vector3(sin(a), 0, cos(a)) * 1.95
		k.xf = at(p.x, p.z, rad_to_deg(a), LAWN)
		k.rbox("fabric", Vector3(0, 0.42, 0), Vector3(0.54, 0.05, 0.50), 0.02, cloths[i])
		k.rbox("fabric", Vector3(0, 0.72, 0.27), Vector3(0.54, 0.56, 0.05), 0.02, cloths[i], Basis(Vector3.RIGHT, 0.22))
		for s: float in [-1.0, 1.0]:
			k.cyl("metal", Vector3(s * 0.29, 0, 0.24), Vector3(s * 0.29, 0.64, -0.24), 0.012, 0.012, DARK, 7)
			k.cyl("metal", Vector3(s * 0.29, 0, -0.24), Vector3(s * 0.29, 1.0, 0.33), 0.012, 0.012, DARK, 7)
			k.box("wood", Vector3(s * 0.30, 0.645, -0.06), Vector3(0.07, 0.025, 0.42), OAK)
		k.solid(Vector3(0, 0.22, 0), Vector3(0.68, 0.45, 0.56))
		k.solid(Vector3(0, 0.50, 0.30), Vector3(0.68, 1.0, 0.12))
		_seat(p.x, p.z, rad_to_deg(a), 0.44, "Sit by the fire", {"recline": 15.0, "floor": LAWN})
	k.xf = Transform3D()
	_swiss(k)


# ---------------------------------------------------------------- the Swiss valley round it

## Out past the fence: an alpine meadow running to the photo's mountains (only a low swell of
## ground at 110 m, so the real peaks show), wildflowers, cows with bells, two chalets and a hay
## barn, a wooden water trough and a flag in the yard, geraniums under the front windows.
func _swiss(k: HouseKit) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	_meadow()
	# wildflowers: patches, thick near the house and thinning out. A few triangles each, in seven meshes (round the
	# house and six ways out) without shadows: thousands of them in little boxes were most of what home cost to draw.
	var flower: Array[Color] = [Color("#f2d64b"), Color("#f4f1ea"), Color("#8f6bc4"), Color("#d8473a"), Color("#e9a23b"), Color("#6f8fd9")]
	var beds: Array[HouseKit] = []
	for i in 7:
		beds.append(HouseKit.new())
	for patch in 70:
		var a := rng.randf() * TAU
		var r := rng.randf_range(5.0, 70.0)
		var c0 := Vector3(cos(a) * r, LAWN, 4.0 + sin(a) * r)
		var col := flower[rng.randi() % flower.size()]
		var bed := beds[0 if r < 20.0 else 1 + mini(int(a / TAU * 6.0), 5)]
		for j in rng.randi_range(60, 110):
			var p := c0 + Vector3(rng.randf_range(-2.0, 2.0), 0, rng.randf_range(-2.0, 2.0)) * rng.randf()
			if absf(p.x) < 7.6 and p.z > -5.6 and p.z < 7.0:
				continue                          # (not in the house or on the porch)
			if not HomeYard.clear_at(p.x, p.z):
				continue                          # (the drive, the tracks, the barn)
			p.y = LAWN + ground(p.x, p.z)
			var h := rng.randf_range(0.06, 0.18)
			var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.25))
			var top := p + lean * Vector3(0, h, 0)
			_blade(bed, p, top, 0.009, Color("#628c36"))
			# a bloom: two crossed petals round a lighter heart, tipped a little to the sun
			var b := Basis(Vector3.UP, rng.randf() * PI) * Basis(Vector3.RIGHT, rng.randf_range(-0.4, 0.4))
			var pc := col.lightened(rng.randf() * 0.15)
			for e: Array in [[b.x, b.z, 0.0], [b.z, b.x, 0.002]]:
				var u: Vector3 = e[0] * 0.029
				var w: Vector3 = e[1] * 0.012
				var o: Vector3 = top + b.y * float(e[2])
				bed.quad("plain", o - u - w, o + u - w, o + u + w, o - u + w, b.y, pc)
			var heart := top + b.y * 0.006
			bed.quad("plain", heart - b.x * 0.009, heart - b.z * 0.009, heart + b.x * 0.009, heart + b.z * 0.009, b.y,
				Color("#f3d24a") if col != flower[0] else Color("#c9862a"))
			if j % 6 == 0:
				# a tuft of longer grass among them
				for gi in 3:
					var gb := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(0.2, 0.5))
					var gh := rng.randf_range(0.18, 0.3)
					_blade(bed, p, p + gb * Vector3(0, gh, 0), 0.014, Color("#5d7d30").lightened(rng.randf() * 0.12))
	for bed in beds:
		if bed.surf.is_empty():
			continue
		var fm := MeshInstance3D.new()
		fm.name = "Flowers"
		fm.mesh = bed.mesh(_mats)
		fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		house.add_child(fm)
	# geraniums in boxes under the front windows (living room, bedroom, hall)
	for e: Array in [[-4.6, 0.85, 2.4], [-2.0, F + 0.9, 1.2], [0.62, F + 1.0, 0.75]]:
		var y: float = e[1]
		var x: float = e[0]
		var w: float = e[2]
		k.box("wood", Vector3(x, y - 0.12, 5.24), Vector3(w + 0.1, 0.2, 0.26), WALNUT)
		for i in int(w / 0.12):
			var fx := x - w * 0.5 + 0.06 + i * 0.12
			k.ball("fabric", Vector3(fx, y + 0.02, 5.25), Vector3(0.09, 0.07, 0.1), Color("#3f6b2a"), 4, 7)
			k.ball("plain", Vector3(fx + rng.randf_range(-0.03, 0.03), y + 0.09, 5.26 + rng.randf_range(-0.04, 0.04)), Vector3.ONE * 0.045,
				Color("#d42a2a") if i % 3 != 2 else Color("#f07aa8"), 4, 7)
	# a wooden water trough with a spout, in the yard
	_woodpile(k, at(-7.55, 2.3, 90, LAWN))
	# a bench by the west fence, looking out at the mountains
	k.xf = at(-12.2, 3.0, 90, LAWN)
	var bw := Color("#8a6643")
	for s: float in [-0.75, 0.75]:
		k.box("wood", Vector3(s, 0.22, 0.0), Vector3(0.09, 0.44, 0.42), bw.darkened(0.15))
		k.box("wood", Vector3(s, 0.68, 0.24), Vector3(0.08, 0.5, 0.07), bw.darkened(0.15), Basis(Vector3.RIGHT, -0.18))
	for i in 3:
		k.box("wood", Vector3(0, 0.46, -0.14 + i * 0.14), Vector3(1.8, 0.04, 0.12), bw)
	for i in 2:
		k.box("wood", Vector3(0, 0.66 + i * 0.2, 0.27 + i * 0.035), Vector3(1.8, 0.12, 0.035), bw, Basis(Vector3.RIGHT, -0.18))
	k.solid(Vector3(0, 0.25, 0.0), Vector3(1.8, 0.5, 0.45))
	k.solid(Vector3(0, 0.75, 0.28), Vector3(1.8, 0.6, 0.1))
	_seat(-12.2, 3.0, 90, 0.48, "Sit on the bench", {"recline": 10.0, "floor": LAWN})
	# a mailbox at the gate
	k.xf = at(1.7, 17.6, 180, LAWN)
	k.box("wood", Vector3(0, 0.55, 0), Vector3(0.09, 1.1, 0.09), bw.darkened(0.2))
	k.rbox("paint", Vector3(0, 1.22, 0), Vector3(0.34, 0.3, 0.42), 0.05, Color("#c8322a"))
	k.box("plain", Vector3(0, 1.28, -0.215), Vector3(0.2, 0.03, 0.01), Color("#1e1a16"))
	k.box("paint", Vector3(0, 1.08, -0.215), Vector3(0.16, 0.06, 0.01), Color("#f2ede2"))
	k.solid(Vector3(0, 0.7, 0), Vector3(0.36, 1.4, 0.44))
	k.xf = Transform3D()
	# round hay bales on a mown patch, and boulders out on the meadow
	for i in 7:
		var p := Vector3(-54.0 + rng.randf_range(-9.0, 9.0), 0, 20.0 + rng.randf_range(-7.0, 7.0))
		p.y = LAWN + ground(p.x, p.z) + 0.62
		k.solid(p, Vector3(1.25, 1.25, 1.25))
		var ax := Basis(Vector3.UP, rng.randf() * PI) * Vector3.RIGHT * 0.6
		k.cyl("fabric", p - ax, p + ax, 0.66, 0.66, Color("#c7b16a").darkened(rng.randf() * 0.12), 16)
	for i in 26:
		var a := rng.randf() * TAU
		var rr := rng.randf_range(32.0, 110.0)
		var p := Vector3(cos(a) * rr, 0, 4.0 + sin(a) * rr)
		var s := rng.randf_range(0.5, 1.6) * (1.0 + rr / 110.0)
		if not HomeYard.clear_at(p.x, p.z, s * 1.5 + 1.0):
			continue
		p.y = LAWN + ground(p.x, p.z) - s * 0.25
		k.solid_cyl(p, s * 1.05, s * 0.95)
		k.ball("rock", p, Vector3(s * rng.randf_range(1.0, 1.5), s * 0.6, s), Color.WHITE.darkened(rng.randf() * 0.3), 5, 9)
	# the flag on a pole by the gate
	k.xf = at(-1.6, 18.2, 0, LAWN)
	k.cyl("metal", Vector3.ZERO, Vector3(0, 7.0, 0), 0.05, 0.035, Color("#e8e8e6"), 10)
	k.ball("metal", Vector3(0, 7.04, 0), Vector3.ONE * 0.07, BRASS, 5, 8)
	k.box("plain", Vector3(0.62, 6.35, 0), Vector3(1.2, 1.2, 0.02), Color("#d52b1e"))
	k.box("plain", Vector3(0.62, 6.35, 0), Vector3(0.75, 0.23, 0.03), Color.WHITE)
	k.box("plain", Vector3(0.62, 6.35, 0), Vector3(0.23, 0.75, 0.03), Color.WHITE)
	k.solid_cyl(Vector3(0, 1.5, 0), 0.08, 3.0)
	k.xf = Transform3D()
	# neighbours: two chalets and a hay barn out on the meadow, a gravel track to them
	_chalet(k, at(-46.0, 52.0, 160, LAWN + ground(-46.0, 52.0)), 1.0, rng)
	_chalet(k, at(58.0, -38.0, -60, LAWN + ground(58.0, -38.0)), 0.85, rng)
	_chalet(k, at(22.0, 84.0, 185, LAWN + ground(22.0, 84.0)), 1.25, rng, true)
	# a gravel track from the drive out to the chalet: one smooth strip, wheel ruts either side of a grassy middle
	var pts := track()
	for i in 60:
		var a := pts[i]
		var b := pts[i + 1]
		var sa := (pts[mini(i + 1, 60)] - pts[maxi(i - 1, 0)]).cross(Vector3.UP).normalized()
		var sb := (pts[mini(i + 2, 60)] - pts[i]).cross(Vector3.UP).normalized()
		var g := Color.WHITE.darkened(rng.randf() * 0.06)
		for lane: Array in [[-1.15, -0.3, g, "gravel"], [-0.3, 0.3, Color("#6a8c3c"), "meadow"], [0.3, 1.15, g, "gravel"]]:
			var u0: float = lane[0]
			var u1: float = lane[1]
			var lift := 0.004 if u0 == -0.3 else 0.0
			k.quad(lane[3], a + sa * u0 + Vector3.UP * lift, b + sb * u0 + Vector3.UP * lift, b + sb * u1 + Vector3.UP * lift, a + sa * u1 + Vector3.UP * lift, Vector3.UP, lane[2])
	# (the cows are real models, placed by House._cows)


## A stem or a blade of grass, tapering to its tip: one triangle seen from the front, one from behind.
static func _blade(k: HouseKit, a: Vector3, b: Vector3, w: float, col: Color) -> void:
	var side := (b - a).cross(Vector3(0.7, 0.0, 0.7)).normalized() * w * 0.8
	var out := side.cross(b - a).normalized()
	for n: Vector3 in [out, -out]:
		var lit := (n + Vector3.UP * 1.5).normalized()       # (lit like the grass it stands in)
		k.tri("plain", a - side, a + side, b, n, n, n, col)
		var d: Dictionary = k.surf["plain"]
		var c: int = (d["n"] as PackedVector3Array).size()
		for i in 3:
			d["n"][c - 1 - i] = lit


## Split firewood stacked against a wall under a small shed roof: the ends face -Z, the wall is behind (+Z).
func _woodpile(k: HouseKit, xf: Transform3D) -> void:
	k.xf = xf
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	const L := 3.2
	k.box("wood", Vector3(0, 0.06, 0), Vector3(L, 0.12, 0.6), Color("#4f3a28"))
	for row in 7:
		for i in 13:
			var x := -L * 0.5 + 0.13 + i * 0.24 + (0.12 if row % 2 else 0.0)
			if x > L * 0.5 - 0.1:
				continue
			var y := 0.24 + row * 0.2
			var c := Color("#a27b52").darkened(rng.randf() * 0.25)
			k.cyl("timber", Vector3(x, y, -0.3), Vector3(x, y, 0.3), 0.11, 0.11, Color.WHITE.darkened(rng.randf() * 0.25) if Graphics.has_photos() else c, 8)
			k.cyl("plain", Vector3(x, y, -0.302), Vector3(x, y, -0.3), 0.095, 0.095, Color("#d8b98a").darkened(rng.randf() * 0.15), 8)
	for s: float in [-1.0, 1.0]:
		k.box("wood", Vector3(s * (L * 0.5 + 0.05), 0.95, -0.15), Vector3(0.1, 1.9, 0.1), Color("#5d4430"))
	k.box("planks", Vector3(0, 1.95, 0.0), Vector3(L + 0.4, 0.06, 1.0), Color("#4a4440"), Basis(Vector3.RIGHT, -0.25))
	k.solid(Vector3(0, 0.8, 0), Vector3(L + 0.2, 1.6, 0.7))
	k.xf = Transform3D()


## The gravel track's middle line, drive to chalet (61 points, on the ground).
static func track() -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for i in 61:
		var p := track_at(i / 60.0)
		p.y = LAWN + ground(p.x, p.z) + 0.02
		pts.append(p)
	return pts


static func track_at(t: float) -> Vector3:
	return Vector3(4.4, 0, 18.6).bezier_interpolate(Vector3(4.4, 0, 27.0), Vector3(-16.0, 0, 26.0), Vector3(-42.0, 0, 46.0), t)


## Height of the meadow above LAWN at x, z (house space): flat round the house and yard, rolling
## gently further out, rising into a swell at ~125 m that hides the photo's own hazy foot, low again
## behind it. Things out on the meadow (trees, cows, chalets, flowers) stand on this.
static func ground(x: float, z: float) -> float:
	var d := Vector2(x, z - 4.0)
	var r := d.length()
	if r < 28.0:
		return 0.0
	var roll := 1.5 * sin(x * 0.043 + 1.3) * sin(z * 0.037 + 0.4) + 0.8 * sin(x * 0.10 - z * 0.071 + 2.0) \
		+ 0.3 * sin(x * 0.23 + z * 0.19)
	var level := HomeYard.level(x, z)          # (the tracks lie flat)
	roll = (roll + 1.0) * smoothstep(28.0, 62.0, r) * (1.0 - level)
	var t := atan2(d.y, d.x)
	var swell := 4.6 + 1.6 * sin(t * 2.0 + 1.0) + 0.9 * sin(t * 5.0 + 2.0) + 0.4 * sin(t * 13.0)
	var up := smoothstep(80.0, 125.0, r) * (1.0 - smoothstep(130.0, 185.0, r)) * (1.0 - level)
	return lerpf(roll, swell + roll * 0.4, up)


## The ground all round, one smooth mesh out to 600 m: mown green by the house, patchy with longer
## and drier grass further out (the haze in Weather takes it the rest of the way into the photo).
func _meadow() -> void:
	var near := Color("#6b8b43")
	var lush := Color("#537d3a")
	var dry := Color("#8f9854")
	var radii: Array[float] = [0.0]
	var r := 0.0
	while r < 600.0:
		r += clampf(r * 0.06, 1.5, 40.0)
		radii.append(r)
	const N := 180
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	var o := Vector3(0, LAWN, 4.0)
	for ri in radii.size():
		for i in N:
			var t := TAU * i / N
			var x := cos(t) * radii[ri]
			var z := 4.0 + sin(t) * radii[ri]
			var h := ground(x, z)
			v.append(Vector3(x, LAWN + h, z))
			const E := 0.6
			n.append(Vector3(ground(x - E, z) - ground(x + E, z), 2.0 * E, ground(x, z - E) - ground(x, z + E)).normalized())
			# patches: long lush grass and drier, yellower slopes, more of both further out
			var p := sin(x * 0.09 + 0.7) * sin(z * 0.075 + 2.1) + 0.6 * sin(x * 0.21 - z * 0.17) + 0.3 * sin(x * 0.53 + z * 0.41)
			var out := smoothstep(16.0, 60.0, radii[ri])
			var col := near.lerp(lush, clampf(-p, 0.0, 1.0) * (0.3 + 0.5 * out))
			col = col.lerp(dry, clampf(p - 0.2, 0.0, 1.0) * (0.15 + 0.55 * out))
			c.append(col.darkened(0.04 * clampf(h - 2.0, 0.0, 3.0) / 3.0))
			if ri == 0:
				continue
			var a := (ri - 1) * N + i
			var b := (ri - 1) * N + (i + 1) % N
			var a2 := ri * N + i
			var b2 := ri * N + (i + 1) % N
			idx.append_array([a, a2, b2, a, b2, b])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_COLOR] = c
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, _mats["meadow"])
	var mi := MeshInstance3D.new()
	mi.name = "Meadow"
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	house.add_child(mi)
	# you walk and ride on that same mesh, as far as the fence and a bit
	var rings := 0
	while radii[rings] < HomeYard.EDGE + 25.0:
		rings += 1
	var faces := PackedVector3Array()
	for i in rings * N * 6:
		faces.append(v[idx[i]])
	var body := StaticBody3D.new()
	body.name = "MeadowSolid"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", HomeYard.GRASS)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	house.add_child(body)


## A chalet: a stone ground floor, dark timber above, a balcony with geraniums, a wide low roof.
## barn: one plain big timber hay barn instead.
func _chalet(k: HouseKit, xf: Transform3D, sc: float, rng: RandomNumberGenerator, barn := false) -> void:
	var w := 9.0 if barn else 8.0
	var d := 12.0 if barn else 9.0
	k.xf = xf                                       # (a solid can't be scaled by its transform)
	k.solid(Vector3(0, 2.5, 0) * sc, Vector3(w, 7.0, d) * sc)
	k.xf = xf * Transform3D(Basis().scaled(Vector3.ONE * sc), Vector3.ZERO)
	var timber := Color("#5a3a22") if not barn else Color("#6e5038")
	var stone := Color("#bdb6aa")
	k.box("rock", Vector3(0, -1.4, 0), Vector3(w + 0.3, 2.9, d + 0.3), Color.WHITE.darkened(0.2))   # (a footing: the meadow slopes under it)
	if not barn:
		k.box("rock", Vector3(0, 1.4, 0), Vector3(w, 2.8, d), Color.WHITE)
		k.box("planks", Vector3(0, 4.3, 0), Vector3(w - 0.1, 3.0, d - 0.1), timber)
	else:
		k.box("rock", Vector3(0, 0.5, 0), Vector3(w, 1.0, d), Color.WHITE.darkened(0.1))
		k.box("planks", Vector3(0, 3.5, 0), Vector3(w - 0.1, 5.0, d - 0.1), timber)
	var eave := 5.8 if not barn else 6.0
	var ridge := eave + w * 0.42
	var ow := w * 0.5 + 1.3
	var od := d * 0.5 + 1.4
	var roof := Color("#4a4440")
	# gables (timber) and the two roof slopes
	for s: float in [-1.0, 1.0]:
		k.tri("planks", Vector3(-w * 0.5, eave, s * d * 0.5), Vector3(w * 0.5, eave, s * d * 0.5), Vector3(0, ridge, s * d * 0.5),
			Vector3(0, 0, s), Vector3(0, 0, s), Vector3(0, 0, s), timber.lightened(0.05))
		var n := Vector3(s * (ridge - eave), ow, 0).normalized()
		var lo := eave - (ridge - eave) * (ow - w * 0.5) / (w * 0.5)
		k.quad("paint", Vector3(s * ow, lo, -od), Vector3(s * ow, lo, od), Vector3(0, ridge + 0.05, od), Vector3(0, ridge + 0.05, -od), n, roof)
		k.quad("paint", Vector3(s * ow, lo - 0.18, -od), Vector3(s * ow, lo - 0.18, od), Vector3(0, ridge - 0.13, od), Vector3(0, ridge - 0.13, -od), -n, timber.darkened(0.3))
	if not barn:
		# windows with red-and-white shutters, a balcony along the front gable
		for fy: float in [1.4, 4.3]:
			for fx: float in [-2.4, 0.0, 2.4]:
				k.box("plain", Vector3(fx, fy, -d * 0.5 - 0.02), Vector3(0.9, 1.1, 0.04), Color("#20303a"))
				k.box("paint", Vector3(fx, fy, -d * 0.5 - 0.04), Vector3(1.0, 0.08, 0.04), TRIM)
				for s: float in [-1.0, 1.0]:
					k.box("wood", Vector3(fx + s * 0.68, fy, -d * 0.5 - 0.05), Vector3(0.42, 1.12, 0.04), Color("#a8322a"))
		k.box("wood", Vector3(0, 3.0, -d * 0.5 - 0.7), Vector3(w + 0.4, 0.12, 1.4), timber)
		for i in 26:
			k.box("wood", Vector3(-w * 0.5 + 0.1 + i * (w / 25.0), 3.5, -d * 0.5 - 1.35), Vector3(0.12, 0.9, 0.05), timber.lightened(0.1))
		k.box("wood", Vector3(0, 3.98, -d * 0.5 - 1.35), Vector3(w + 0.4, 0.08, 0.1), timber)
		for i in 22:
			var fx := -w * 0.5 + 0.3 + i * (w - 0.6) / 21.0
			k.ball("plain", Vector3(fx, 4.12, -d * 0.5 - 1.38), Vector3(0.18, 0.14, 0.16), Color("#d42a2a") if i % 4 else Color("#f07aa8"), 4, 6)
		k.box("wood", Vector3(0, 1.1, -d * 0.5 - 0.03), Vector3(1.1, 2.2, 0.06), timber.darkened(0.2))
		k.cyl("paint", Vector3(2.2, ridge - 1.0, d * 0.25), Vector3(2.2, ridge + 1.2, d * 0.25), 0.3, 0.3, stone, 8)
		# a woodpile along the side
		for i in 30:
			k.cyl("wood", Vector3(w * 0.5 + 0.35, 0.15 + (i / 10) * 0.28, -3.0 + (i % 10) * 0.6), Vector3(w * 0.5 + 0.85, 0.15 + (i / 10) * 0.28, -3.0 + (i % 10) * 0.6),
				0.13, 0.13, Color("#9a7450").darkened(rng.randf() * 0.2), 7)
	else:
		k.box("wood", Vector3(0, 2.2, -d * 0.5 - 0.04), Vector3(3.4, 3.4, 0.06), timber.darkened(0.25))
		k.box("plain", Vector3(0, 5.6, -d * 0.5 - 0.04), Vector3(1.2, 0.9, 0.06), Color("#1e1a16"))
		for i in 6:
			k.ball("fabric", Vector3(-w * 0.5 - 1.2, 0.5, -4.0 + i * 1.6), Vector3(0.6, 0.55, 0.6), Color("#c9b56a").darkened(rng.randf() * 0.12), 5, 8)
	k.xf = Transform3D()


# ---------------------------------------------------------------- pictures, TV, light

func _picture(tex: Texture2D, xf: Transform3D, size: Vector2, unlit := false, vis := 1) -> StandardMaterial3D:
	var mi := MeshInstance3D.new()
	mi.layers = vis
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 0.8
	if unlit:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = xf * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)      # (a quad faces +Z)
	house.add_child(mi)
	return m


func _pictures() -> void:
	var pics := house.tv_pics
	for key: String in Terrain.STYLE_KEYS:
		var path := "res://assets/loading/%s.jpg" % key
		if ResourceLoader.exists(path):
			pics.append(load(path))
	if pics.is_empty():
		return
	for i in mini(4, pics.size()):              # the maps on the board
		_picture(pics[i], at(1.372, 3.15, 90) * Transform3D(Basis(), Vector3(-0.28 + 0.56 * (i % 2), 1.70 - 0.40 * (i / 2), 0)), Vector2(0.52, 0.33))
	var k := HouseKit.new()                     # framed prints
	for e: Array in [[at(-2.4, 4.90), 1.65, 0, 0.9], [at(0.75, -4.90, 180), 1.7, 2, 0.6], [at(1.60, -2.1, -90), 1.65, 3, 1.0]]:
		var w: float = e[3]
		k.xf = (e[0] as Transform3D) * Transform3D(Basis(), Vector3(0, e[1], 0))
		k.box("wood", Vector3.ZERO, Vector3(w + 0.07, w * 0.6 + 0.07, 0.03), DARK)
		_picture(pics[mini(e[2], pics.size() - 1)], k.xf * Transform3D(Basis(), Vector3(0, 0, -0.018)), Vector2(w, w * 0.6))
	_add(k, "Frames", House.SMALL)
	k = HouseKit.new()                          # ... and upstairs
	for e: Array in [[at(-3.0, -4.90, 180, F), 1.6, 1, 1.0], [at(-0.69, -2.1, 90, F), 1.65, 2, 0.8], [at(-5.1, 0.91, 0, F), 1.5, 0, 1.1],
			[at(-0.25, 4.91, 0, F), 1.6, 3, 0.55]]:     # (left of the hall window: x 0.25 - 1.0)
		var w: float = e[3]
		k.xf = (e[0] as Transform3D) * Transform3D(Basis(), Vector3(0, e[1], 0))
		k.box("wood", Vector3.ZERO, Vector3(w + 0.07, w * 0.6 + 0.07, 0.03), DARK)
		_picture(pics[mini(e[2], pics.size() - 1)], k.xf * Transform3D(Basis(), Vector3(0, 0, -0.018)), Vector2(w, w * 0.6), false, UP)
	_add(k, "FramesUp", House.SMALL, UP)
	house.tv_mat = _picture(pics[0], at(-6.788, 1.8, -90, 1.10), Vector2(1.56, 0.87), true)


## up: an upstairs lamp, lighting only what's up there (floors don't stop light).
func _lamp(p: Vector3, c: Color, energy: float, reach: float, switched := true, up := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_cull_mask = (UP | House.MIRROR_LAYER | RiderSkin.POV_HIDDEN_LAYER) if up else (0xFFFFF & ~UP)
	l.position = p
	l.light_color = c
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.2
	l.light_specular = 0.25
	l.shadow_enabled = false
	house.add_child(l)
	if switched:
		house.lamps.append(l)
	return l


## (8 lights at most reach any one mesh on the web: keep it to that.)
func _lights() -> void:
	var warm := Color("#ffcf94")
	_lamp(Vector3(-2.6, 1.75, 3.2), warm, 1.1, 5.5)
	_lamp(Vector3(-6.3, 1.75, 0.3), warm, 1.0, 5.0)
	_lamp(Vector3(-4.2, 1.75, -2.35), Color("#ffdcae"), 1.4, 6.0)
	_lamp(Vector3(-0.2, 2.35, -1.6), warm, 1.0, 6.0)
	_lamp(Vector3(4.3, 2.2, 0.4), Color("#fff4e4"), 2.6, 8.5)
	house.tv_light = _lamp(Vector3(-6.2, 1.1, 1.8), Color("#a9c4e0"), 0.5, 3.2, false)
	_fire(Vector3(0.82, 0.16, 0.2), 0.28, 1.0, 3.6, true)
	_lamp(Vector3(-3.0, TOP - 0.35, -1.6), warm, 1.0, 6.0, true, true)
	_lamp(Vector3(-4.07, F + 0.85, -4.65), warm, 0.45, 2.6, true, true)
	_lamp(Vector3(-5.0, TOP - 0.35, 3.0), Color("#fff0d8"), 0.9, 4.5, true, true)
	_lamp(Vector3(0.45, TOP - 0.35, 1.0), warm, 0.85, 5.0, true, true)
	_fire(Vector3(-5.0, LAWN + 0.1, 12.6), 0.5, 1.8, 7.0, false)
	# the record on the player
	var rec := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.145
	disc.bottom_radius = 0.145
	disc.height = 0.006
	disc.radial_segments = 32
	rec.mesh = disc
	rec.material_override = U.mat(Color("#141416"), 0.35)
	rec.position = Vector3(-2.46, 0.776, 4.70)
	var label := MeshInstance3D.new()
	var inner := BoxMesh.new()
	inner.size = Vector3(0.07, 0.008, 0.045)
	label.mesh = inner
	label.material_override = U.mat(CLAY)
	rec.add_child(label)
	house.add_child(rec)
	house.record = rec


## Flames: a few soft cards that House makes lick and sway, and a light that flickers with them.
func _fire(p: Vector3, size: float, energy: float, reach: float, in_row: bool) -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.billboard_keep_scale = true
	m.albedo_texture = _flame_texture()
	var flames: Array[Node3D] = []
	for i in 5:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(size * 0.75, size * 1.5)
		q.center_offset = Vector3(0, size * 0.72, 0)
		mi.mesh = q
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = p + (Vector3((i % 2) * -0.05, 0, (i - 2) * size * 0.34) if in_row
			else Vector3(cos(i * 1.257), 0, sin(i * 1.257)) * size * 0.22)
		house.add_child(mi)
		flames.append(mi)
	var light := _lamp(p + Vector3(-0.25 if in_row else 0.0, size * 1.4, 0), Color("#ff9a4a"), energy, reach, false)
	house.fires.append({"light": light, "flames": flames, "energy": energy})


static func _flame_texture() -> ImageTexture:
	var img := Image.create_empty(48, 96, false, Image.FORMAT_RGBA8)
	for y in 96:
		for x in 48:
			var v := 1.0 - y / 95.0                         # 0 at the foot .. 1 at the tip
			var w := 0.95 * sin(PI * pow(clampf(v * 0.92 + 0.08, 0.0, 1.0), 0.55))
			var d := absf(x / 23.5 - 1.0) / maxf(w, 0.01)
			var a := (1.0 - smoothstep(0.25, 1.0, d)) * (1.0 - smoothstep(0.55, 1.0, v)) * smoothstep(0.0, 0.06, v)
			var hot := clampf((1.0 - d) * 1.3 * (1.0 - v), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.32 + 0.55 * hot, 0.06 + 0.45 * hot * hot, a * 0.75))
	return ImageTexture.create_from_image(img)
