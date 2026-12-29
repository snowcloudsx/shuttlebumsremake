class_name CanopyLight
extends Node
## Dappled canopy light (day2video4): sun flecks and leaf shade that drift over the ground under
## trees, swaying with the wind. Only where trees are: a low-res shade mask (2 m per texel over
## the terrain) is painted from the Workshop's Pine props and TrailGround's pines, and sampled by
## terrain_ground.gdshader (canopy_tex / canopy_amt / canopy_wind / canopy_time). Strength follows
## the sun: full in clear daylight, fading with cloud, rain and dusk, off at night.
## Rebuilds the mask when the Workshop's objects change (polled, cheap).

const RES := 256                 # texels across the terrain (512 m -> 2 m per texel)
const PINE_PROP_RADIUS := 3.0    # crown radius (m) per unit of a Workshop pine's size
const POLL := 1.5

var terrain: Terrain
var weather: Weather
var trail_ground: Node
var air := preload("res://scripts/trail_air.gd").new()
var _tex: ImageTexture
var _time := 0.0
var _poll := 0.0
var _sig := -1


## MapScenery (Forest): its trees shade the ground too.
var scenery: Node


static func create(t: Terrain, w: Weather, tg: Node) -> CanopyLight:
	var c := CanopyLight.new()
	c.name = "CanopyLight"
	c.terrain = t
	c.weather = w
	c.trail_ground = tg
	return c


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(air)
	_rebuild()


func _mat() -> ShaderMaterial:
	return terrain.get("_mat") as ShaderMaterial if terrain else null


func _signature() -> int:
	var objects: Array = terrain.editor_data.get("objects", [])
	var h := objects.size()
	for item: Dictionary in objects:
		if item.get("kind", "") == "prop" and int(item.get("type", 0)) == 1:
			var p: Vector3 = item["point"]
			h = hash([h, roundi(p.x * 4.0), roundi(p.z * 4.0), item.get("size", 1.0)])
	return h


func _trees() -> Array:
	var out: Array = []
	if trail_ground and trail_ground.has_method("tree_points"):
		out.append_array(trail_ground.tree_points())
	if scenery and scenery.has_method("tree_points"):
		out.append_array(scenery.tree_points())
	for item: Dictionary in terrain.editor_data.get("objects", []):
		if item.get("kind", "") == "prop" and int(item.get("type", 0)) == 1:
			var p: Vector3 = item["point"]
			out.append(Vector3(p.x, p.z, float(item.get("size", 1.0)) * PINE_PROP_RADIUS))
	return out


func _rebuild() -> void:
	_sig = _signature()
	var shade := PackedFloat32Array()
	shade.resize(RES * RES)
	var texel := float(Terrain.N - 1) / RES
	for t: Vector3 in _trees():
		# shade spreads a little past the crown (the sun is not overhead)
		var r := t.z * 1.0 + 0.5
		var cx := (t.x + Terrain.HALF) / texel
		var cz := (t.y + Terrain.HALF) / texel
		var rr := r / texel
		for j in range(maxi(0, floori(cz - rr)), mini(RES, ceili(cz + rr) + 1)):
			for i in range(maxi(0, floori(cx - rr)), mini(RES, ceili(cx + rr) + 1)):
				var d := Vector2(i + 0.5 - cx, j + 0.5 - cz).length() / rr
				if d < 1.0:
					var k := j * RES + i
					var w := 1.0 - d * d
					shade[k] = 1.0 - (1.0 - shade[k]) * (1.0 - w * 0.6)    # overlapping crowns add up
	# Convert in native code instead of calling set_pixel 65,536 times.
	var img := Image.create_from_data(RES, RES, false, Image.FORMAT_RF, shade.to_byte_array())
	img.convert(Image.FORMAT_R8)
	air.set_canopy(img)
	if _tex == null:
		_tex = ImageTexture.create_from_image(img)
	else:
		_tex.update(img)
	var m := _mat()
	if m:
		m.set_shader_parameter("canopy_tex", _tex)


func _process(delta: float) -> void:
	_time += delta
	_poll += delta
	if _poll > POLL:
		_poll = 0.0
		if _signature() != _sig:
			_rebuild()
	var m := _mat()
	if m == null:
		return
	var amt := 0.0
	var wind := 0.15
	if weather and weather.sun:
		var s := weather.state()
		wind = float(s.get("w_wind", 0.15))
		# sun flecks need direct sun: light energy is 0.85 in clear day, low at dusk, tiny at night
		var sun_e := weather.sun.light_energy / 0.85 if weather.time > 6.0 and weather.time < 19.5 else 0.0
		amt = smoothstep(0.25, 0.8, sun_e) * (1.0 - smoothstep(0.35, 0.8, float(s.get("w_clouds", 0.0))))
	air.update_air(delta, terrain, weather, amt)
	m.set_shader_parameter("canopy_amt", amt)
	m.set_shader_parameter("canopy_time", _time)
	m.set_shader_parameter("canopy_wind", 0.2 + wind * 1.6)
