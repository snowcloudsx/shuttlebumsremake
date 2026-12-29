class_name HouseBuild
extends RefCounted
## Builds what's in the house (house.gd): walls, furniture, yard, pictures and lights, with the
## seats and the things you can use next to the furniture they belong to. House space: the floor is
## y = 0, the front door faces +Z. Furniture is written with its front toward -Z and turned by at().

const LAWN := -0.30                        # the yard, under the floor's 0
const CEIL := 2.7
const F := 2.95                            # the upstairs floor
const TOP := 5.45                          # the upstairs ceiling
const SHOP := 1 << 11                       # and the workshop's: the living room's lamps and fire don't shine through the wall into it
const UP := 1 << 10                        # visual layer upstairs: its lamps light only that (and the downstairs ones don't)
# the stairs, along the workshop wall from the kitchen end up toward the front
const ST_X0 := 0.55
const ST_X1 := 1.42
const ST_Z0 := -4.10                       # the first riser
const ST_Z1 := -0.74                       # the top: the upstairs floor's edge
const ST_N := 15                           # risers
const WELL_Z := -3.40                      # the stairwell opens from here to ST_Z1

const WALL := Color("#e2dacb")
const ACCENT := Color("#56665a")
const TRIM := Color("#efe7d8")
const FLOOR := Color("#ffffff")                 # (times the photo of the boards)
const DARK := Color("#2b2522")
const OAK := Color("#c79c6a")
const WALNUT := Color("#7a5236")
const STEEL := Color("#8d9094")
const BRASS := Color("#c9a35a")
const CLAY := Color("#c4673a")
const CREAM := Color("#e6dac2")
const CONCRETE := Color("#a8a6a1")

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
	var w := HouseKit.new()             # the workshop (its own light layer too)
	_shell(k, u, w)
	_living(k)
	_fireplace(k)
	_kitchen(k)
	_workshop(w)
	_porch(k)
	_stairs(k, s, u, us)
	_upstairs(u, us)
	_creases(k, u, w)
	_add(k, "Inside", 1)
	_add(w, "Workshop", 1, SHOP)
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
	body.set_meta("audio_surface", "concrete" if title == "Yard" else "wood")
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
	var boards := _laid("floor", 1.9, 0.5, "grain", 0.3)
	boards.albedo_color = Color(1.36, 1.45, 1.5)                          # (the photo is darker and redder than the room wants)
	var siding := _laid("siding", 1.7, 0.8, "flat", 0.2)
	siding.albedo_color = Color(1.45, 1.42, 1.4)
	var shade := StandardMaterial3D.new()                                 # (HouseKit.shade, crease)
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.vertex_color_use_as_albedo = true
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.cull_mode = BaseMaterial3D.CULL_DISABLED
	shade.disable_receive_shadows = true
	_mats = {
		"paint": _material(null, 1.0, 0.95),
		"stone": _material(speck, 0.35, 0.95),
		"wood": _laid("wood", 1.4, 0.55, "grain"),
		"floor": boards,
		"concrete": _laid("concrete", 3.0, 0.6, "flat"),
		"stack": _laid("stack", 1.9, 0.9, "flat"),
		"siding": siding,
		"shade": shade,
		"planks": _material(UrbanSpot._plank_texture(), 0.5, 0.55),
		"fabric": _laid("linen", 0.42, 1.0, "flat", 0.12),
		"plain": _material(null, 1.0, 0.75),
		"metal": _material(null, 1.0, 0.4, 0.7),
		"grass": _material(weave, 0.35, 1.0),
		"rock": _photo("rock", "rock_n", 0.45, Color("#a39d93") if not Graphics.has_photos() else Color(1.05, 1.02, 0.98), 0.9),
		"gravel": _photo("sand", "sand_n", 0.4, Color("#a59b88") if not Graphics.has_photos() else Color(0.92, 0.93, 0.95), 0.95),
		"timber": _photo("bark", "bark_n", 1.1, Color("#7a5a3c") if not Graphics.has_photos() else Color(0.95, 0.85, 0.75), 0.85),
		"glow": glow,
		"glass": glass,
	}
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


func _shell(k: HouseKit, u: HouseKit, w: HouseKit) -> void:
	var inn := ["paint", WALL]
	var out := ["siding", Color("#fff4e8")]
	var shop := ["paint", Color("#d2cec4")]
	k.box("floor", Vector3(-2.75, -0.15, 0), Vector3(8.5, 0.3, 10), FLOOR)
	w.box("concrete", Vector3(4.25, -0.15, 0), Vector3(5.5, 0.3, 10), CONCRETE)
	k.solid(Vector3(0, -0.5, 0), Vector3(14.16, 1.0, 10.16))
	k.solid(Vector3(-2.75, -0.5, 5.8), Vector3(8.66, 1.0, 3.72))         # (the porch, running on from it)
	# front: living room window, front door, the workshop's big door
	_wall(k, at(-7, 5), 14, [[1.2, 3.6, 0.85, 2.15, "window"], [6.3, 7.4, 0.0, 2.1, "door"],
		[9.9, 12.9, 0.0, 2.35, "door"]], inn, out)
	# (the workshop's side of the long walls has its own grey)
	for e: Array in [[8.58, 9.83, 0.1, CEIL], [12.97, 13.92, 0.1, CEIL], [9.83, 12.97, 2.45, CEIL]]:
		w.box("paint", Vector3(-7 + (e[0] + e[1]) * 0.5, (e[2] + e[3]) * 0.5, 4.915), Vector3(e[1] - e[0], e[3] - e[2], 0.012), shop[1])
	# back: workshop window, kitchen window
	_wall(k, at(7, -5, 180), 14, [[1.6, 3.4, 1.35, 2.15, "window"], [9.0, 11.2, 1.15, 2.1, "window"]], inn, out)
	for e: Array in [[0.08, 1.53, 0.1, CEIL], [3.47, 5.42, 0.1, CEIL], [1.53, 3.47, 0.1, 1.30], [1.53, 3.47, 2.24, CEIL]]:
		w.box("paint", Vector3(7 - (e[0] + e[1]) * 0.5, (e[2] + e[3]) * 0.5, -4.915), Vector3(e[1] - e[0], e[3] - e[2], 0.012), ACCENT)
	# west (the TV wall, green), east, and between the living room and the workshop
	_wall(k, at(-7, -5, -90), 10, [[1.2, 2.8, 1.15, 2.1, "window"]], ["paint", ACCENT], out)
	_wall(w, at(7, 5, 90), 10, [[3.4, 5.4, 1.1, 2.1, "window"]], shop, out)
	_wall(k, at(1.5, 5, 90), 10, [[2.65, 3.7, 0.0, 2.1, "door"]], inn, shop)
	# ceilings: the workshop's, and the living room's round the stairwell with the upstairs floor on it
	w.box("paint", Vector3(4.29, CEIL + 0.05, 0), Vector3(5.58, 0.1, 10.16), CREAM)
	k.solid(Vector3(4.29, CEIL + 0.25, 0), Vector3(5.58, 0.5, 10.16))
	for r: Rect2 in [Rect2(-7.08, -5.08, 7.63, 10.16), Rect2(ST_X0, -5.08, 1.5 - ST_X0, WELL_Z + 5.08),
			Rect2(ST_X0, ST_Z1, 1.5 - ST_X0, 5.08 - ST_Z1)]:
		var c := Vector3(r.get_center().x, 0, r.get_center().y)
		k.box("paint", c + Vector3(0, CEIL + 0.05, 0), Vector3(r.size.x, 0.1, r.size.y), CREAM)
		u.grain = Vector3.BACK
		u.box("floor", c + Vector3(0, F - 0.075, 0), Vector3(r.size.x, 0.15, r.size.y), FLOOR)
		u.grain = Vector3.ZERO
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
	u.tri("siding", Vector3(-7.08, TOP, -5.08), Vector3(-7.08, TOP, 5.08), Vector3(-7.08, TOP + 2.3, 0), n, n, n, Color("#fff4e8"))
	n = Vector3.RIGHT
	u.tri("siding", Vector3(1.58, TOP, -5.08), Vector3(1.58, TOP, 5.08), Vector3(1.58, TOP + 2.3, 0), n, n, n, Color("#fff4e8"))
	k.tri("siding", Vector3(7.08, CEIL, -5.08), Vector3(7.08, CEIL, 5.08), Vector3(7.08, CEIL + 1.66, 0), n, n, n, Color("#fff4e8"))
	u.box("paint", Vector3(1.05, TOP + 1.9, 0.2), Vector3(0.62, 3.6, 0.8), Color("#7d756b"))
	u.box("paint", Vector3(1.05, TOP + 3.72, 0.2), Vector3(0.72, 0.08, 0.9), Color("#5d574f"))
	# the front door stands open against the outside wall; the workshop's is rolled up
	k.box("wood", Vector3(-1.30, 1.04, 5.16), Vector3(1.05, 2.04, 0.05), Color("#7a3524"))
	k.ball("metal", Vector3(-1.72, 1.0, 5.22), Vector3.ONE * 0.035, BRASS)
	w.box("metal", Vector3(4.4, 2.52, 4.45), Vector3(3.1, 0.04, 0.8), Color("#3a3c40"))
	for x: float in [2.86, 5.94]:
		w.box("metal", Vector3(x, 2.5, 3.6), Vector3(0.05, 0.05, 2.5), Color("#3a3c40"))


# ---------------------------------------------------------------- living room

## The living room: a sofa and a leather chair round a low table, the TV over a long cabinet, a lamp, a plant
## and the map board. Everything else is floor.
func _living(k: HouseKit) -> void:
	k.xf = Transform3D()
	for e: Array in [[3.3, 2.9, 0.006, "#6f6a5e"], [3.18, 2.78, 0.010, "#cdc3b0"]]:
		k.box("fabric", Vector3(-4.35, e[2], 1.8), Vector3(e[0], 0.012, e[1]), Color(String(e[3])))
	# the sofa, facing the TV
	k.xf = at(-2.65, 1.8, 90)
	k.shade(Vector3(0, 0.018, 0), Vector2(2.5, 1.0), 0.28, 0.5)
	var sofa := Color("#d3c9b8")
	k.rbox("fabric", Vector3(0, 0.21, 0.02), Vector3(2.46, 0.22, 0.94), 0.05, sofa.darkened(0.12), Basis(), 3)
	for x: float in [-0.56, 0.56]:
		k.rbox("fabric", Vector3(x, 0.385, -0.07), Vector3(1.105, 0.18, 0.78), 0.07, sofa, Basis(), 4)
		k.rbox("fabric", Vector3(x, 0.66, 0.29), Vector3(1.09, 0.46, 0.21), 0.09, sofa.lightened(0.04), Basis(Vector3.RIGHT, 0.20), 4)
	k.rbox("fabric", Vector3(0, 0.48, 0.44), Vector3(2.46, 0.58, 0.14), 0.06, sofa.darkened(0.06), Basis(), 3)
	for s: float in [-1.0, 1.0]:
		k.rbox("fabric", Vector3(s * 1.19, 0.36, 0.0), Vector3(0.17, 0.50, 0.98), 0.07, sofa.darkened(0.05), Basis(), 4)
		for z: float in [-0.38, 0.42]:
			k.cyl("wood", Vector3(s * 1.12, 0, z), Vector3(s * 1.09, 0.11, z), 0.014, 0.024, WALNUT, 12)
		k.rbox("fabric", Vector3(s * 0.88, 0.63, 0.10), Vector3(0.44, 0.42, 0.15), 0.07,
			Color("#5f7059") if s < 0.0 else Color("#a9673f"), Basis(Vector3.UP, -0.22 * s) * Basis(Vector3.RIGHT, 0.38), 4)
	k.solid(Vector3(0, 0.23, 0), Vector3(2.52, 0.46, 0.98))
	k.solid(Vector3(0, 0.42, 0.40), Vector3(2.52, 0.84, 0.20))
	for z: float in [1.09, 1.8, 2.51]:
		_seat(-2.62, z, 90, 0.46, "Sit down", {"recline": 17.0})
	# the low table
	k.xf = at(-4.45, 1.8, 90)
	k.shade(Vector3(0, 0.018, 0), Vector2(1.2, 0.6), 0.22, 0.35)
	k.solid(Vector3(0, 0.20, 0), Vector3(1.22, 0.40, 0.62))
	_model("modern_coffee_table_01", k.xf)
	# the TV on the wall over a long cabinet
	k.xf = at(-6.66, 1.8, -90)
	k.shade(Vector3(0, 0.004, 0), Vector2(2.44, 0.52), 0.22, 0.5)
	k.solid(Vector3(0, 0.35, 0), Vector3(2.46, 0.70, 0.54))
	_model("modern_wooden_cabinet", k.xf)
	k.rbox("plain", Vector3(0, 1.46, 0.225), Vector3(1.92, 1.10, 0.05), 0.012, Color("#0d0d0f"), Basis(), 1)
	k.solid(Vector3(0, 1.46, 0.22), Vector3(1.92, 1.10, 0.06))
	_thing(Vector3(-6.45, 1.1, 1.8), "TV", house.toggle_tv, 0.7)
	# the leather chair by the window
	k.xf = at(-5.35, 4.0, -28)
	k.shade(Vector3(0, 0.004, 0), Vector2(0.7, 0.7), 0.3, 0.42)
	k.solid_cyl(Vector3(0, 0.22, 0), 0.44, 0.44)
	k.solid(Vector3(0, 0.55, 0.36), Vector3(0.7, 1.1, 0.22))
	_model("mid_century_lounge_chair", k.xf)
	_seat(-5.35, 4.0, -28, 0.42, "Sit down", {"recline": 20.0})
	# a plant in the corner
	k.xf = at(-6.5, -0.55)
	k.shade(Vector3(0, 0.004, 0), Vector2(0.42, 0.42), 0.22, 0.5)
	k.solid_cyl(Vector3(0, 0.5, 0), 0.27, 1.0)
	_model("potted_plant_02", k.xf, 1, false, 1.15)
	# the map board next to the workshop door
	k.xf = at(1.40, 3.15, 90)
	k.box("wood", Vector3(0, 1.50, 0), Vector3(1.24, 0.94, 0.03), WALNUT)
	k.box("paint", Vector3(0, 1.50, -0.012), Vector3(1.16, 0.86, 0.02), Color("#26221e"))
	_thing(Vector3(1.25, 1.45, 3.15), "Pick a map", "maps")
	k.xf = Transform3D()


## Stacked stone from floor to ceiling against the workshop wall, a thick walnut mantel, a raised hearth.
func _fireplace(k: HouseKit) -> void:
	k.xf = at(1.18, 0.2, 90)
	var tone := Color("#e9e4dc")
	k.shade(Vector3(0, 0.004, -0.30), Vector2(1.9, 0.75), 0.25, 0.45)
	for s: float in [-1.0, 1.0]:
		k.box("stack", Vector3(s * 0.66, 0.44, 0), Vector3(0.40, 0.88, 0.48), tone)
	k.box("stack", Vector3(0, (0.88 + CEIL) * 0.5, 0), Vector3(1.72, CEIL - 0.88, 0.48), tone)
	var soot := Color("#171311")
	k.box("plain", Vector3(0, 0.44, 0.21), Vector3(0.94, 0.88, 0.02), soot)
	for s: float in [-1.0, 1.0]:
		k.box("plain", Vector3(s * 0.462, 0.44, 0.0), Vector3(0.006, 0.88, 0.42), soot.lightened(0.05))
	k.box("plain", Vector3(0, 0.872, 0.0), Vector3(0.92, 0.012, 0.42), soot)
	k.rbox("wood", Vector3(0, 1.22, -0.13), Vector3(1.9, 0.13, 0.50), 0.012, WALNUT, Basis(), 1)
	k.rbox("concrete", Vector3(0, 0.05, -0.32), Vector3(1.86, 0.10, 0.62), 0.012, Color("#8b8781"), Basis(), 1)
	_logs(k, Vector3(0, 0.09, -0.04), 0.62)
	k.solid(Vector3(0, 1.35, 0), Vector3(1.74, 2.7, 0.5))
	k.solid(Vector3(0, 0.36, -0.42), Vector3(1.8, 0.72, 0.5))
	k.xf = Transform3D()


func _logs(k: HouseKit, p: Vector3, l: float) -> void:
	for e: Array in [[-0.09, 0.06, 0.1], [0.09, 0.06, -0.12], [0.0, 0.16, 0.3]]:
		var d := Vector3(cos(e[2]), 0, sin(e[2])) * l * 0.5
		var c := p + Vector3(0, e[1], e[0])
		k.cyl("timber", c - d, c + d, 0.055, 0.05, Color("#8a7768"), 14)


# ---------------------------------------------------------------- kitchen and desk

## One clean run of cupboards under the window, a fridge, and an island to sit at under two lamps.
func _kitchen(k: HouseKit) -> void:
	var front := Color("#46564d")
	k.xf = at(-4.05, -4.60, 180)
	k.shade(Vector3(0, 0.004, -0.02), Vector2(5.6, 0.62), 0.2, 0.5)
	k.box("paint", Vector3(0, 0.47, 0.03), Vector3(5.6, 0.78, 0.56), front.darkened(0.45))
	k.box("plain", Vector3(0, 0.04, 0.05), Vector3(5.6, 0.08, 0.5), DARK)
	k.rbox("wood", Vector3(0, 0.90, 0), Vector3(5.64, 0.045, 0.66), 0.006, OAK, Basis(), 1)
	for i in 8:
		var x := -2.45 + i * 0.7
		if i == 6:
			continue
		k.rbox("paint", Vector3(x, 0.475, -0.262), Vector3(0.69, 0.765, 0.022), 0.004, front, Basis(), 1)
		k.box("metal", Vector3(x, 0.862, -0.276), Vector3(0.22, 0.008, 0.022), BRASS)
	# the oven, its hob and the hood
	k.rbox("metal", Vector3(1.75, 0.475, -0.262), Vector3(0.69, 0.765, 0.022), 0.004, Color("#1c1d20"), Basis(), 1)
	k.box("plain", Vector3(1.75, 0.42, -0.275), Vector3(0.54, 0.38, 0.004), Color("#08080a"))
	k.cyl("metal", Vector3(1.49, 0.69, -0.305), Vector3(2.01, 0.69, -0.305), 0.009, 0.009, STEEL, 10)
	k.box("plain", Vector3(1.75, 0.926, 0), Vector3(0.60, 0.008, 0.50), Color("#0e0e10"))
	k.box("metal", Vector3(1.75, 1.88, 0.10), Vector3(0.68, 0.06, 0.44), Color("#1f2023"))
	k.box("metal", Vector3(1.75, 2.31, 0.18), Vector3(0.26, 0.80, 0.26), Color("#1f2023"))
	# the sink under the window
	k.box("metal", Vector3(-0.95, 0.924, -0.02), Vector3(0.62, 0.006, 0.42), STEEL)
	k.box("plain", Vector3(-0.95, 0.928, -0.02), Vector3(0.55, 0.003, 0.35), Color("#3c3f41"))
	k.cyl("metal", Vector3(-0.95, 0.92, 0.22), Vector3(-0.95, 1.20, 0.22), 0.012, 0.012, BRASS, 10)
	k.cyl("metal", Vector3(-0.95, 1.20, 0.226), Vector3(-0.95, 1.20, 0.04), 0.012, 0.012, BRASS, 10)
	k.cyl("metal", Vector3(-0.95, 1.206, 0.045), Vector3(-0.95, 1.15, 0.045), 0.012, 0.012, BRASS, 10)
	k.solid(Vector3(0, 0.46, 0), Vector3(5.66, 0.92, 0.68))
	# the fridge
	k.xf = at(-0.76, -4.56, 180)
	var steel := Color("#8b8e90")
	k.shade(Vector3(0, 0.004, 0), Vector2(0.76, 0.70), 0.2, 0.5)
	k.box("metal", Vector3(0, 0.96, 0.03), Vector3(0.75, 1.86, 0.62), steel.darkened(0.35))
	k.rbox("metal", Vector3(0, 0.66, -0.31), Vector3(0.75, 1.24, 0.06), 0.012, steel, Basis(), 2)
	k.rbox("metal", Vector3(0, 1.595, -0.31), Vector3(0.75, 0.60, 0.06), 0.012, steel, Basis(), 2)
	for e: Array in [[0.78, 1.20], [1.36, 1.66]]:
		k.cyl("metal", Vector3(-0.31, e[0], -0.37), Vector3(-0.31, e[1], -0.37), 0.009, 0.009, Color("#2a2b2e"), 10)
	k.solid(Vector3(0, 0.95, 0), Vector3(0.76, 1.9, 0.70))
	# the island
	k.xf = at(-4.2, -2.35, 180)
	k.shade(Vector3(0, 0.004, -0.06), Vector2(2.9, 0.6), 0.24, 0.5)
	k.box("wood", Vector3(0, 0.45, -0.08), Vector3(2.86, 0.90, 0.56), WALNUT)
	k.box("plain", Vector3(0, 0.03, -0.08), Vector3(2.88, 0.06, 0.58), DARK)
	k.rbox("concrete", Vector3(0, 0.93, 0), Vector3(3.1, 0.055, 0.86), 0.008, Color("#d9d4ca"), Basis(), 1)
	k.solid(Vector3(0, 0.48, 0), Vector3(3.1, 0.96, 0.86))
	k.xf = Transform3D()
	for x: float in [-5.0, -4.2, -3.4]:
		_seat(x, -1.60, 0, 0.66, "Sit at the counter", {"recline": 3.0, "foot": 0.22, "reach": 0.24})
	for x: float in [-4.9, -3.5]:
		_model("modern_ceiling_lamp_01", at(x, -2.35, 0, CEIL - 0.995), 1, false, 0.85)      # (it hangs: 1.17 m tall)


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
	for e: Array in [[1.0, 4.4, 0.004, "#6f6a5e"], [0.88, 4.28, 0.008, "#cdc3b0"]]:      # the hall's runner
		u.box("fabric", Vector3(0.0, F + e[2], 2.1), Vector3(e[0], 0.010, e[1]), Color(String(e[3])))
	for e: Array in [[0.45, 1.0], [-3.0, -1.6], [-5.0, 3.0]]:             # ceiling lights
		us.cyl("metal", Vector3(e[0], TOP - 0.05, e[1]), Vector3(e[0], TOP, e[1]), 0.2, 0.2, Color("#cfc8bb"), 20)
		us.cyl("glow", Vector3(e[0], TOP - 0.07, e[1]), Vector3(e[0], TOP - 0.05, e[1]), 0.17, 0.17, Color("#ffe8c4"), 20)


## The bed between its two tables, a lamp on the left one.
func _bed(u: HouseKit, us: HouseKit) -> void:
	u.xf = at(-3.0, -3.87, 180, F)                # head to the back wall, the foot toward the room
	u.shade(Vector3(0, 0.018, 0), Vector2(1.7, 2.12), 0.3, 0.5)
	u.rbox("wood", Vector3(0, 0.22, 0), Vector3(1.68, 0.20, 2.12), 0.012, WALNUT, Basis(), 1)
	for x: float in [-0.70, 0.70]:
		for z: float in [-0.94, 0.94]:
			u.cyl("wood", Vector3(x, 0, z), Vector3(x, 0.13, z), 0.02, 0.03, WALNUT, 12)
	u.rbox("fabric", Vector3(0, 0.42, 0), Vector3(1.58, 0.22, 2.02), 0.06, Color("#efeae0"), Basis(), 4)
	u.rbox("fabric", Vector3(0, 0.545, -0.27), Vector3(1.68, 0.10, 1.50), 0.045, Color("#7d8a76"), Basis(), 4)
	u.rbox("fabric", Vector3(0, 0.575, 0.40), Vector3(1.685, 0.08, 0.26), 0.036, Color("#efeae0"), Basis(), 4)
	u.rbox("fabric", Vector3(0, 0.585, -0.80), Vector3(1.70, 0.055, 0.46), 0.026, Color("#c2ab88"), Basis(), 3)
	for x: float in [-0.39, 0.39]:
		u.rbox("fabric", Vector3(x, 0.62, 0.74), Vector3(0.70, 0.17, 0.44), 0.08, Color("#f4f0e8"), Basis(Vector3.RIGHT, -0.22), 4)
	u.rbox("wood", Vector3(0, 0.62, 1.04), Vector3(1.78, 0.96, 0.06), 0.015, WALNUT, Basis(), 1)
	u.solid(Vector3(0, 0.28, 0), Vector3(1.68, 0.56, 2.12))
	u.solid(Vector3(0, 0.6, 1.03), Vector3(1.8, 1.2, 0.12))
	u.xf = Transform3D()
	for z: float in [-3.25, -3.95]:
		_seat(-2.43, z, -90, 0.56, "Sit on the bed", {"floor": F, "recline": 6.0})
	_seat(-3.0, -3.8, 180, 0.57, "Lie down", {"floor": F, "recline": 80.0, "foot": 0.47, "reach": 0.95, "lie": true,
		"exits": [Vector3(-1.15, 0, -0.1), Vector3(1.15, 0, -0.1), Vector3(0, 0, -1.6)], "aim": Vector3(0, 0, -0.75),
		"from": Vector3(0, 0, -1.5)})
	for x: float in [-4.12, -1.88]:
		u.xf = at(x, -4.7, 180, F)
		u.shade(Vector3(0, 0.004, 0), Vector2(0.46, 0.4), 0.16, 0.4)
		u.rbox("wood", Vector3(0, 0.34, 0), Vector3(0.48, 0.34, 0.4), 0.01, WALNUT, Basis(), 1)
		u.rbox("wood", Vector3(0, 0.34, -0.204), Vector3(0.44, 0.29, 0.012), 0.004, WALNUT.lightened(0.07), Basis(), 1)
		u.ball("metal", Vector3(0, 0.34, -0.222), Vector3.ONE * 0.013, BRASS, 8, 12)
		for e: Vector2 in [Vector2(-0.2, -0.16), Vector2(0.2, -0.16), Vector2(-0.2, 0.16), Vector2(0.2, 0.16)]:
			u.cyl("wood", Vector3(e.x, 0, e.y), Vector3(e.x, 0.18, e.y), 0.011, 0.018, WALNUT, 10)
		u.solid(Vector3(0, 0.27, 0), Vector3(0.5, 0.54, 0.42))
	u.xf = Transform3D()
	us.xf = at(-4.12, -4.72, 0, F + 0.51)
	us.cyl("metal", Vector3.ZERO, Vector3(0, 0.015, 0), 0.07, 0.07, BRASS, 20)
	us.cyl("metal", Vector3.ZERO, Vector3(0, 0.2, 0), 0.008, 0.008, BRASS, 10)
	us.cyl("glow", Vector3(0, 0.17, 0), Vector3(0, 0.38, 0), 0.13, 0.10, Color("#ffe3bd"), 28, false)
	us.xf = Transform3D()


func _bedroom(u: HouseKit, us: HouseKit) -> void:
	for e: Array in [[2.8, 2.2, 0.006, "#6f6a5e"], [2.68, 2.08, 0.010, "#cdc3b0"]]:
		u.box("fabric", Vector3(-3.0, F + e[2], -2.35), Vector3(e[0], 0.012, e[1]), Color(String(e[3])))
	# the desk and computer, against the hall wall
	u.xf = at(-1.02, -2.1, 90, F)
	u.shade(Vector3(0, 0.004, 0), Vector2(1.5, 0.6), 0.25, 0.25)
	u.rbox("wood", Vector3(0, 0.735, 0), Vector3(1.6, 0.035, 0.68), 0.006, OAK, Basis(), 1)
	var black := Color("#1a1b1d")
	for x: float in [-0.72, 0.72]:
		for z: float in [-0.29, 0.29]:
			u.box("metal", Vector3(x, 0.36, z), Vector3(0.035, 0.72, 0.035), black)
		u.box("metal", Vector3(x, 0.70, 0), Vector3(0.035, 0.035, 0.56), black)
		u.box("metal", Vector3(x, 0.018, 0), Vector3(0.035, 0.035, 0.56), black)
	var case := Color("#101013")
	u.rbox("plain", Vector3(0, 1.08, 0.16), Vector3(0.84, 0.49, 0.03), 0.01, case, Basis(), 1)
	u.box("glow", Vector3(0, 1.08, 0.143), Vector3(0.80, 0.45, 0.004), Color("#22313a"))
	for i in 4:
		u.box("glow", Vector3(-0.27 + i * 0.18, 1.05, 0.140), Vector3(0.15, 0.20, 0.004), Color("#4d7482").lightened(i * 0.06))
	u.box("glow", Vector3(-0.18, 1.225, 0.140), Vector3(0.33, 0.035, 0.004), Color("#d9d4c8"))
	u.box("metal", Vector3(0, 0.80, 0.20), Vector3(0.05, 0.12, 0.02), case)
	u.box("metal", Vector3(0, 0.757, 0.18), Vector3(0.24, 0.010, 0.16), case)
	u.rbox("plain", Vector3(0, 0.763, -0.12), Vector3(0.42, 0.018, 0.14), 0.006, Color("#232327"), Basis(), 1)
	u.rbox("plain", Vector3(0.30, 0.766, -0.12), Vector3(0.06, 0.028, 0.10), 0.012, Color("#232327"), Basis(), 2)
	u.solid(Vector3(0, 0.40, 0), Vector3(1.6, 0.80, 0.70))
	u.solid(Vector3(0, 1.07, 0.16), Vector3(0.84, 0.49, 0.06))
	u.xf = Transform3D()
	_seat(-1.86, -2.1, -90, 0.46, "Sit at the computer", {"floor": F, "recline": 8.0, "reach": 0.34,
		"use": "computer", "label_use": "Use the computer", "from": Vector3(0, 0, 0.8)})
	us.xf = at(-1.86, -2.1, -90, F)
	us.shade(Vector3(0, 0.018, 0), Vector2(0.7, 0.7), 0.25, 0.35)
	us.solid_cyl(Vector3(0, 0.25, 0), 0.25, 0.5)
	us.xf = Transform3D()
	_model("modern_arm_chair_01", at(-1.90, -2.1, -90, F), UP)


## A walk-in closet: a wall of wardrobe doors, a long mirror, a bench.
func _closet(u: HouseKit, us: HouseKit) -> void:
	u.box("fabric", Vector3(-5.1, F + 0.005, 3.0), Vector3(3.76, 0.012, 3.84), Color("#b9ad99"))
	u.xf = at(-6.60, 3.0, -90, F)
	u.shade(Vector3(0, 0.014, 0), Vector2(3.8, 0.62), 0.24, 0.5)
	u.box("wood", Vector3(0, 1.12, 0.02), Vector3(3.80, 2.24, 0.58), WALNUT.darkened(0.35))
	for i in 6:
		var x := -1.5833 + i * 0.6333
		u.rbox("wood", Vector3(x, 1.14, -0.285), Vector3(0.624, 2.12, 0.022), 0.005, WALNUT, Basis(), 1)
		u.box("metal", Vector3(x + (0.26 if i % 2 == 0 else -0.26), 1.10, -0.305), Vector3(0.012, 0.34, 0.018), BRASS)
	u.solid(Vector3(0, 1.12, 0), Vector3(3.80, 2.24, 0.62))
	u.xf = Transform3D()
	# a bench to sit and pull your boots on
	us.xf = at(-4.5, 4.62, 0, F)
	us.shade(Vector3(0, 0.014, 0), Vector2(1.3, 0.42), 0.2, 0.4)
	us.rbox("fabric", Vector3(0, 0.42, 0), Vector3(1.3, 0.09, 0.42), 0.035, Color("#8f7a62"), Basis(), 4)
	us.rbox("wood", Vector3(0, 0.355, 0), Vector3(1.28, 0.04, 0.40), 0.006, WALNUT, Basis(), 1)
	for x: float in [-0.56, 0.56]:
		for z: float in [-0.15, 0.15]:
			us.cyl("wood", Vector3(x, 0, z), Vector3(x, 0.34, z), 0.014, 0.022, WALNUT, 12)
	us.solid(Vector3(0, 0.23, 0), Vector3(1.32, 0.46, 0.44))
	us.xf = Transform3D()
	_seat(-4.5, 4.62, 0, 0.46, "Sit down", {"floor": F, "recline": 4.0})
	# the long mirror's frame (House puts the glass in it)
	u.box("wood", Vector3(-5.0, F + 1.12, 1.095), Vector3(0.90, 1.90, 0.03), WALNUT)
	house.mirror = {"at": Vector3(-5.0, F + 1.12, 1.112), "size": Vector2(0.8, 1.8), "n": Vector3.BACK,
		"room": AABB(Vector3(-7.0, F - 0.3, 1.0), Vector3(3.8, 3.0, 4.0)), "stand": Vector3(-5.0, F, 2.75)}
	_thing(Vector3(-5.0, F + 1.1, 1.2), "Change clothes", "closet", 0.6)


# ---------------------------------------------------------------- workshop

## The workshop, where you start: your bike on its mat facing out of the big door, the others in the rack along the
## wall, one bench. Nothing between you and the door.
func _workshop(k: HouseKit) -> void:
	var b := House.BIKE_AT
	k.box("fabric", Vector3(b.x, 0.004, b.z), Vector3(1.05, 0.010, 2.5), Color("#26282b"))
	k.box("fabric", Vector3(b.x, 0.007, b.z), Vector3(0.99, 0.010, 2.44), Color("#34373b"))
	# the bench under the window, a tool chest on it
	k.xf = at(4.3, -4.56, 180)
	k.shade(Vector3(0, 0.004, 0), Vector2(3.4, 0.68), 0.3, 0.4)
	k.rbox("wood", Vector3(0, 0.90, 0), Vector3(3.5, 0.07, 0.72), 0.008, OAK, Basis(), 1)
	var black := Color("#1d1e21")
	for x: float in [-1.62, 0.0, 1.62]:
		for z: float in [-0.29, 0.29]:
			k.box("metal", Vector3(x, 0.432, z), Vector3(0.05, 0.865, 0.05), black)
		k.box("metal", Vector3(x, 0.17, 0), Vector3(0.05, 0.05, 0.56), black)
	k.box("wood", Vector3(0, 0.21, 0), Vector3(3.34, 0.03, 0.60), OAK.darkened(0.12))
	k.solid(Vector3(0, 0.47, 0), Vector3(3.52, 0.94, 0.74))
	k.shade(Vector3(-1.2, 0.938, 0.02), Vector2(0.66, 0.38), 0.08, 0.5)
	_model("metal_tool_chest", k.xf * Transform3D(Basis(Vector3.UP, 0.12), Vector3(-1.2, 0.935, 0.02)), SHOP)
	_thing(Vector3(4.3, 1.0, -4.3), "Work on the bike", "garage", 1.0)
	# the name on the wall
	k.xf = at(1.60, 0.05, -90)
	k.rbox("wood", Vector3(0, 1.72, 0), Vector3(1.95, 0.60, 0.035), 0.006, WALNUT.darkened(0.25), Basis(), 1)
	var sign := Label3D.new()
	sign.text = "LOAM"
	sign.font = UiStyle.wordmark_font()
	sign.font_size = 120
	sign.outline_size = 0
	sign.pixel_size = 0.0034
	sign.modulate = Color("#f3ead6")
	sign.shaded = true
	sign.transform = k.xf * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 1.72, -0.021))
	house.add_child(sign)
	# the rack: a tray for each wheel line and a hoop to hold it (the bikes in it: House._fill_rack)
	for i in House.RACK:
		k.xf = House.rack_xf(i)
		k.shade(Vector3(0, 0.004, 0), Vector2(0.4, 1.9), 0.22, 0.4)
		k.box("metal", Vector3(0, 0.012, 0), Vector3(0.13, 0.024, 1.86), black)
		for s: float in [-1.0, 1.0]:
			k.box("metal", Vector3(s * 0.062, 0.03, 0), Vector3(0.006, 0.035, 1.86), black.lightened(0.12))
			k.cyl("metal", Vector3(s * 0.05, 0.02, -0.92), Vector3(s * 0.05, 0.46, -0.98), 0.010, 0.010, black.lightened(0.12), 10)
		k.cyl("metal", Vector3(-0.05, 0.46, -0.98), Vector3(0.05, 0.46, -0.98), 0.010, 0.010, black.lightened(0.12), 10)
	k.xf = Transform3D()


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
	# a folding table and two chairs
	k.xf = at(-4.6, 6.3, 90)
	k.shade(Vector3(0, 0.004, 0), Vector2(0.7, 1.7), 0.25, 0.35)
	k.solid(Vector3(0, 0.37, 0), Vector3(0.78, 0.74, 0.70))
	_model("outdoor_table_chair_set_01", k.xf, 1, true)
	k.xf = Transform3D()
	for e: Array in [[-5.28, -90.0], [-3.92, 90.0]]:
		k.solid(Vector3(e[0], 0.22, 6.3), Vector3(0.40, 0.44, 0.42))
		_seat(e[0], 6.3, e[1], 0.44, "Sit on the porch", {"recline": 8.0, "exits": [Vector3(0.8, 0, 0), Vector3(-0.8, 0, 0)], "from": Vector3(0.75, 0, 0)})
	k.xf = Transform3D()


## An unseen slope from the floor (its top edge at `p`) down to the yard, toward +Z.
func _ramp(k: HouseKit, p: Vector3, w: float, out: float) -> void:
	var l := Vector2(out, LAWN).length()
	var b := Basis(Vector3.RIGHT, atan2(-LAWN, out))
	k.solid(p + b * Vector3(0, -0.2, l * 0.5), Vector3(w, 0.4, l + 0.06), b)


# ---------------------------------------------------------------- lamps, stools, plants

## Lamps, stools and other thin things.
func _thin(k: HouseKit) -> void:
	k.xf = at(-2.62, 3.62)                                       # the floor lamp by the sofa
	k.shade(Vector3(0, 0.004, 0), Vector2(0.2, 0.2), 0.14, 0.35)
	k.cyl("metal", Vector3.ZERO, Vector3(0, 0.022, 0), 0.15, 0.15, Color("#1d1e21"), 28)
	k.cyl("metal", Vector3.ZERO, Vector3(0, 1.55, 0), 0.014, 0.014, BRASS, 14)
	k.cyl("glow", Vector3(0, 1.36, 0), Vector3(0, 1.66, 0), 0.21, 0.16, Color("#ffe3bd"), 32, false)
	k.solid_cyl(Vector3(0, 0.85, 0), 0.13, 1.7)
	k.xf = Transform3D()
	for x: float in [-5.0, -4.2, -3.4]:                          # stools at the island
		k.xf = at(x, -1.60)
		k.shade(Vector3(0, 0.004, 0), Vector2(0.3, 0.3), 0.16, 0.35)
		k.solid_cyl(Vector3(0, 0.33, 0), 0.19, 0.66)
		k.cyl("wood", Vector3(0, 0.615, 0), Vector3(0, 0.655, 0), 0.165, 0.175, OAK, 32)
		k.cyl("wood", Vector3(0, 0.655, 0), Vector3(0, 0.662, 0), 0.175, 0.165, OAK, 32)
		for i in 4:
			var a := TAU * (i + 0.5) / 4.0
			var d := Vector3(cos(a), 0, sin(a))
			k.cyl("metal", d * 0.20, d * 0.11 + Vector3(0, 0.62, 0), 0.010, 0.012, Color("#1d1e21"), 10)
		for i in 20:                                             # (the foot ring)
			var d0 := Vector3(cos(TAU * i / 20.0), 0, sin(TAU * i / 20.0)) * 0.170
			var d1 := Vector3(cos(TAU * (i + 1) / 20.0), 0, sin(TAU * (i + 1) / 20.0)) * 0.170
			k.cyl("metal", d0 + Vector3(0, 0.21, 0), d1 + Vector3(0, 0.21, 0), 0.008, 0.008, Color("#1d1e21"), 7, false)
	k.xf = Transform3D()
	for x: float in [3.0, 5.4]:                                  # strip lights in the workshop
		k.box("metal", Vector3(x, CEIL - 0.03, -0.3), Vector3(0.12, 0.05, 6.4), Color("#1d1e21"))
		k.box("glow", Vector3(x, CEIL - 0.06, -0.3), Vector3(0.07, 0.014, 6.3), Color("#fff6e8"))
	k.cyl("glow", Vector3(-0.1, CEIL - 0.06, 2.6), Vector3(-0.1, CEIL, 2.6), 0.15, 0.16, Color("#ffe8c8"), 28)
	k.cyl("glow", Vector3(-2.75, 2.38, 5.2), Vector3(-2.75, 2.5, 5.2), 0.05, 0.06, Color("#ffd9a0"), 16)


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
	# the fire pit, a log to sit on either side
	var pit := Vector3(-5.0, LAWN, 12.6)
	k.xf = Transform3D(Basis(), pit)
	_model("stone_fire_pit", k.xf.translated_local(Vector3(0, 0.15, 0)), 1, true)
	_logs(k, Vector3(0, 0.10, 0), 0.7)
	k.solid_cyl(Vector3(0, 0.4, 0), 0.76, 0.8)
	for a: float in [-PI * 0.5, 0.0]:
		var p := pit + Vector3(sin(a), 0, cos(a)) * 1.85
		k.xf = at(p.x, p.z, rad_to_deg(a), LAWN)
		k.cyl("timber", Vector3(-0.85, 0.20, 0.04), Vector3(0.85, 0.20, 0.04), 0.22, 0.21, Color.WHITE.darkened(0.1), 18)
		k.solid(Vector3(0, 0.2, 0.04), Vector3(1.7, 0.42, 0.42))
		for x: float in [-0.42, 0.42]:
			var q := k.xf * Vector3(x, 0, 0)
			_seat(q.x, q.z, rad_to_deg(a), 0.42, "Sit by the fire", {"recline": 4.0, "floor": LAWN})
	k.xf = Transform3D()
	_swiss(k)


# ---------------------------------------------------------------- the Swiss valley round it

## Out past the fence: an alpine meadow running to the photo's mountains (only a low swell of
## ground at 110 m, so the real peaks show), wildflowers, cows with bells, two chalets and a hay
## barn.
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
	# boulders out on the meadow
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
	for e: Array in [[at(-2.05, 4.90), 1.55, 0, 1.5]]:
		var w: float = e[3]
		k.xf = (e[0] as Transform3D) * Transform3D(Basis(), Vector3(0, e[1], 0))
		k.box("wood", Vector3.ZERO, Vector3(w + 0.07, w * 0.6 + 0.07, 0.03), DARK)
		_picture(pics[mini(e[2], pics.size() - 1)], k.xf * Transform3D(Basis(), Vector3(0, 0, -0.018)), Vector2(w, w * 0.6))
	_add(k, "Frames", House.SMALL)
	k = HouseKit.new()                          # ... and upstairs
	for e: Array in [[at(-3.0, -4.90, 180, F), 1.72, 1, 1.15]]:
		var w: float = e[3]
		k.xf = (e[0] as Transform3D) * Transform3D(Basis(), Vector3(0, e[1], 0))
		k.box("wood", Vector3.ZERO, Vector3(w + 0.07, w * 0.6 + 0.07, 0.03), DARK)
		_picture(pics[mini(e[2], pics.size() - 1)], k.xf * Transform3D(Basis(), Vector3(0, 0, -0.018)), Vector2(w, w * 0.6), false, UP)
	_add(k, "FramesUp", House.SMALL, UP)
	house.tv_mat = _picture(pics[0], at(-6.848, 1.8, -90, 1.46), Vector2(1.86, 1.046), true)


## up: an upstairs lamp, lighting only what's up there (floors don't stop light).
func _lamp(p: Vector3, c: Color, energy: float, reach: float, switched := true, up := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_cull_mask = (UP | House.MIRROR_LAYER | RiderSkin.POV_HIDDEN_LAYER) if up else (0xFFFFF & ~UP & ~(SHOP if p.x < 1.5 else 0))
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
	var warm := Color("#ffdcb4")
	_lamp(Vector3(-2.62, 1.75, 3.5), warm, 1.1, 5.5)
	_lamp(Vector3(-4.9, 2.25, 0.9), warm, 0.9, 6.0)
	_lamp(Vector3(-4.2, 1.75, -2.35), Color("#ffe4c0"), 1.4, 6.0)
	_lamp(Vector3(-0.2, 2.35, -1.6), warm, 0.9, 6.0)
	_lamp(Vector3(4.2, 1.95, 1.9), Color("#fff4e6"), 1.25, 6.0)
	_lamp(Vector3(4.2, 1.95, -2.2), Color("#fff4e6"), 1.15, 6.0)
	house.tv_light = _lamp(Vector3(-6.2, 1.1, 1.8), Color("#a9c4e0"), 0.5, 3.2, false)
	_fire(Vector3(1.12, 0.18, 0.2), 0.28, 1.0, 3.6, true)
	_lamp(Vector3(-3.0, TOP - 0.35, -1.6), warm, 1.0, 6.0, true, true)
	_lamp(Vector3(-4.12, F + 0.85, -4.6), warm, 0.45, 2.6, true, true)
	_lamp(Vector3(-5.0, TOP - 0.35, 3.0), Color("#fff0d8"), 0.9, 4.5, true, true)
	_lamp(Vector3(0.45, TOP - 0.35, 1.0), warm, 0.85, 5.0, true, true)
	_fire(Vector3(-5.0, LAWN + 0.1, 12.6), 0.5, 1.8, 7.0, false)
	_air(AABB(Vector3(-7.0, -0.05, -5.0), Vector3(8.5, CEIL + 0.1, 10.0)), Color("#e8d8c2"), 0.42)
	_air(AABB(Vector3(1.5, -0.05, -5.0), Vector3(5.5, CEIL + 0.1, 10.0)), Color("#e6e2da"), 0.5)
	_air(AABB(Vector3(-7.0, F - 0.05, -5.0), Vector3(8.5, TOP - F + 0.1, 10.0)), Color("#e8dcc9"), 0.42)


## A room's own light: what shines in it and what fills its shadows is the room (one picture of it, taken when the
## house is built), not the sky outside, which turned every table top and the floor blue.
func _air(room: AABB, fill: Color, energy: float) -> void:
	var p := ReflectionProbe.new()
	p.position = room.get_center()
	p.size = room.size
	p.box_projection = true
	p.interior = true
	p.blend_distance = 0.08
	p.update_mode = ReflectionProbe.UPDATE_ONCE
	p.enable_shadows = false
	p.max_distance = 14.0
	p.cull_mask = 1 | UP | SHOP
	p.ambient_mode = ReflectionProbe.AMBIENT_COLOR
	p.ambient_color = fill
	p.ambient_color_energy = energy
	p.intensity = 0.7
	house.add_child(p)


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


## A photo texture laid flat on the faces in metres (HouseKit._lay), `size` m to a repeat, times the vertex colour.
## along: "grain" (it runs the long way of every piece) or "flat" (the right way up on walls).
func _laid(tex: String, size: float, rough: float, along: String, spec := 0.35) -> StandardMaterial3D:
	var m := _material(null, 1.0, rough)
	m.albedo_texture = load("res://assets/house/tex/%s.jpg" % tex)
	var nor := "res://assets/house/tex/%s_n.jpg" % tex
	if ResourceLoader.exists(nor):
		m.normal_enabled = true
		m.normal_texture = load(nor)
	m.uv1_scale = Vector3.ONE / size
	m.metallic_specular = spec
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.set_meta("uv", along)
	return m


## A real model (Poly Haven, CC0) at `xf`, its front toward -Z like the rest of the furniture.
func _model(title: String, xf: Transform3D, vis := 1, outside := false, scale := 1.0) -> Node3D:
	var n := (load("res://assets/house/models/%s/%s.gltf" % [title, title]) as PackedScene).instantiate() as Node3D
	n.transform = xf * Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * scale), Vector3.ZERO)
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		mi.layers = vis
		mi.visibility_range_end = 60.0 if outside else 24.0
		mi.lod_bias = 0.35                   # (70,000 triangles of leaves is a lot for a pot plant)
		if not outside:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	house.add_child(n)
	return n


## Soft dark lines where floor, walls and ceiling meet: what makes a room look like a room without baked light.
func _creases(k: HouseKit, u: HouseKit, w: HouseKit) -> void:
	# [the kit, x0, x1, z0, z1, floor, ceiling]
	for e: Array in [[k, -6.92, 1.42, -4.92, 4.92, 0.0, CEIL], [w, 1.58, 6.92, -4.92, 4.92, 0.0, CEIL],
			[u, -6.92, -3.28, 1.08, 4.92, F, TOP], [u, -0.52, 1.42, -4.92, 4.92, F, TOP], [u]]:
		var q: HouseKit = e[0]
		if e.size() == 1:                                        # (the bedroom goes round the closet: an L)
			var l: Array[Vector2] = [Vector2(-6.92, -4.92), Vector2(-0.68, -4.92), Vector2(-0.68, 4.92), Vector2(-3.12, 4.92),
				Vector2(-3.12, 0.92), Vector2(-6.92, 0.92)]
			for i in l.size():
				var a := Vector3(l[i].x, 0, l[i].y)
				var b := Vector3(l[(i + 1) % l.size()].x, 0, l[(i + 1) % l.size()].y)
				_crease(q, a, b, Vector3.UP.cross(b - a).normalized() * -1.0, F, TOP)
			continue
		var c: Array[Vector3] = [Vector3(e[1], 0, e[3]), Vector3(e[2], 0, e[3]), Vector3(e[2], 0, e[4]), Vector3(e[1], 0, e[4])]
		var mid := (c[0] + c[2]) * 0.5
		for i in 4:
			var a := c[i]
			var b := c[(i + 1) % 4]
			var inn := (b - a).normalized().cross(Vector3.UP)
			# (no floor to darken over the stairwell)
			_crease(q, a, b, inn if inn.dot(mid - a) > 0.0 else -inn, float(e[5]) if e[1] != -0.52 else NAN, float(e[6]))


## One wall's: along its foot (floor NAN: none), along the ceiling, and down the wall from there.
func _crease(q: HouseKit, a: Vector3, b: Vector3, inn: Vector3, floor_y: float, top_y: float) -> void:
	var lo := Vector3(0, floor_y + 0.003, 0)
	var hi := Vector3(0, top_y - 0.003, 0)
	if not is_nan(floor_y):
		q.crease(a + lo, b + lo, inn * 0.6, Vector3.UP, 0.5)
	q.crease(a + hi, b + hi, inn * 0.6, Vector3.DOWN, 0.28)
	q.crease(a + hi + inn * 0.004, b + hi + inn * 0.004, Vector3(0, -0.45, 0), inn, 0.26)
