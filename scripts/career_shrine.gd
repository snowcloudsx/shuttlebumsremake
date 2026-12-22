extends Node3D
## The shrine nobody tells you about: out on the end of the point in the lake behind Unit Nine, 120 m from any way
## on the map. Two standing stones like ears, a mossy slab, carrots, candles that light as you come up. Being there
## once unlocks the bunny (rider_bunny.gd) for good and puts it on; Settings > Misc turns it off and on.
##
## It only stands on the ground: no heights and no trees are different because of it, in either chapter.

const AT := Vector2(229.0, -141.5)
const FACES := Vector2(-0.45, 0.9)       # it looks back down the point, the way you come
const NEAR := 2.6                        # m: you've found it
const LIT := 9.0                         # m: the candles

var world: Node                          # CareerWorld
var _rng := RandomNumberGenerator.new()
var _light: OmniLight3D
var _flames: Array[MeshInstance3D] = []
var _chime: AudioStreamPlayer
var _glow := 0.0
var _d := INF
var _poll := 0.0
var _there := 0.0


static func create(w: Node) -> Node3D:
	var s: Node3D = load("res://scripts/career_shrine.gd").new()
	s.name = "CareerShrine"
	s.world = w
	return s


func _ready() -> void:
	_rng.seed = 4114
	var ground: float = world.terrain.get_height(AT.x, AT.y)
	global_transform = Transform3D(Basis.looking_at(Vector3(FACES.x, 0, FACES.y).normalized()), Vector3(AT.x, ground, AT.y))
	_build()


func _floor(p: Vector3) -> float:
	var w := global_transform * p
	return (world.terrain.get_height(w.x, w.z) as float) - global_position.y


func _build() -> void:
	var g := CareerLandProps._geo()
	# a ring of stones let into the ground, open at the front
	for k in 11:
		var a := lerpf(0.62, TAU - 0.62, k / 10.0) + PI * 1.5
		var p := Vector3(cos(a) * 1.55, 0, sin(a) * 1.45 + 0.1)
		var s := _rng.randf_range(0.24, 0.40)
		p.y = _floor(p) + s * 0.12
		CareerLandProps.stone(g, _rng, p, Vector3(s, s * 0.8, s * 0.9), _rng.randf() * TAU, 0.75)
	# the slab on its two blocks
	var y := _floor(Vector3(0, 0, 0.2))
	for side: float in [-1.0, 1.0]:
		CareerLandProps.stone(g, _rng, Vector3(0.30 * side, y + 0.12, 0.22), Vector3(0.26, 0.40, 0.40), _rng.randf_range(-0.1, 0.1), 0.5)
	CareerLandProps.stone(g, _rng, Vector3(0, y + 0.37, 0.2), Vector3(1.02, 0.13, 0.62), 0.03, 0.55)
	# the ears
	_ear(g, Vector3(-0.24, y - 0.15, 0.78), 1.62, -0.13, 0.0)
	_ear(g, Vector3(0.25, y - 0.15, 0.80), 1.50, 0.17, 0.34)
	# what's been left on it
	for k in 4:
		var at := Vector3(-0.10 + 0.085 * k + _rng.randf_range(-0.02, 0.02), y + 0.455, 0.06 + _rng.randf_range(-0.03, 0.03))
		_carrot(g, at, _rng.randf_range(-0.5, 0.5) + (PI if k == 2 else 0.0))
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(CareerPitScenery.material())
	mi.visibility_range_end = 160.0
	add_child(mi)
	for c: Array in [[-0.37, 0.10, 0.11], [0.36, 0.05, 0.07], [0.41, 0.24, 0.14]]:
		_candle(Vector3(c[0], y + 0.435, c[1]), c[2])
	_light = OmniLight3D.new()
	_light.position = Vector3(0, y + 0.85, -0.1)
	_light.light_color = Color(1.0, 0.70, 0.36)
	_light.omni_range = 4.0
	_light.light_energy = 0.0
	_light.visible = false
	add_child(_light)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", "rock")
	for b: Array in [[Vector3(0, y + 0.22, 0.2), Vector3(0.98, 0.46, 0.58)], [Vector3(-0.27, y + 0.7, 0.8), Vector3(0.36, 1.5, 0.2)], [Vector3(0.30, y + 0.65, 0.8), Vector3(0.36, 1.4, 0.2)]]:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b[1]
		cs.shape = box
		cs.position = b[0]
		body.add_child(cs)
	add_child(body)
	_chime = AudioStreamPlayer.new()
	_chime.stream = _bells()
	_chime.volume_db = -9.0
	add_child(_chime)


## A standing stone like a rabbit's ear: broad in the middle, hollow down the front, `fold` of its tip bent over.
func _ear(g: TrailRocks.Geo, foot: Vector3, high: float, lean: float, fold: float) -> void:
	const ROWS := 14
	const SIDES := 12
	var rings := []
	var tints := []
	for r in ROWS + 1:
		var t := float(r) / ROWS
		var wide := 0.075 + 0.125 * sin(PI * pow(t, 0.8)) if t < 0.98 else 0.02
		if t > 0.72:
			wide *= lerpf(1.0, 0.30, (t - 0.72) / 0.28)
		var over := maxf(t - 0.70, 0.0) / 0.30 * fold
		var mid := foot + Vector3(lean * high * t * 1.1, high * (t - over * 0.22), -over * 0.75)
		var ring := PackedVector3Array()
		var tint := PackedColorArray()
		for k in SIDES:
			var a := TAU * k / SIDES
			var p := Vector3(cos(a) * wide, 0, sin(a) * (0.075 + 0.02 * (1.0 - t)))
			var front := maxf(-sin(a), 0.0)
			p.z += front * front * 0.075 * sin(PI * clampf(t * 1.15 - 0.12, 0.0, 1.0))      # (the hollow)
			p += Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * 0.007
			ring.append(mid + p)
			var grey := Color(0.49, 0.48, 0.46).darkened(_rng.randf_range(0.0, 0.16))
			if front > 0.45 and t > 0.12 and t < 0.92:
				grey = grey.lerp(Color(0.52, 0.36, 0.31), 0.45)                   # (somebody rubbed it red once)
			var moss := clampf(1.0 - t * 3.2, 0.0, 1.0) * 0.8 + (0.35 if sin(a) > 0.3 else 0.0) * _rng.randf()
			tint.append(grey.lerp(Color(0.27, 0.33, 0.13), clampf(moss, 0.0, 0.85)))
		rings.append(ring)
		tints.append(tint)
	for r in ROWS:
		var c := (_mid(rings[r]) + _mid(rings[r + 1])) * 0.5
		for k in SIDES:
			var j := (k + 1) % SIDES
			var out: Vector3 = ((rings[r][k] as Vector3) + (rings[r][j] as Vector3)) * 0.5 - c
			if out.z < 0.0:
				out.z -= 0.1
			g.flat(rings[r][k], rings[r][j], rings[r + 1][j], out, tints[r][k], tints[r][j], tints[r + 1][j])
			g.flat(rings[r][k], rings[r + 1][j], rings[r + 1][k], out, tints[r][k], tints[r + 1][j], tints[r + 1][k])


static func _mid(ring: PackedVector3Array) -> Vector3:
	var m := Vector3.ZERO
	for p in ring:
		m += p
	return m / ring.size()


func _carrot(g: TrailRocks.Geo, at: Vector3, yaw: float) -> void:
	var d := Basis(Vector3.UP, yaw) * Vector3(0, 0, 1)
	var col := Color(0.80, 0.37, 0.09).darkened(_rng.randf_range(0.0, 0.2))
	CareerPitScenery.limb(g, at - d * 0.085, at + d * 0.01, 0.006, 0.019, col)
	CareerPitScenery.limb(g, at + d * 0.01, at + d * 0.07, 0.019, 0.021, col, col.darkened(0.2))
	for k in 4:
		var e := d * 0.085 + Vector3(_rng.randf_range(-0.03, 0.03), _rng.randf_range(0.0, 0.03), _rng.randf_range(-0.03, 0.03))
		CareerPitScenery.limb(g, at + d * 0.065, at + d * 0.065 + e, 0.004, 0.002, Color(0.25, 0.40, 0.14))


func _candle(at: Vector3, high: float) -> void:
	var c := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.021
	cy.bottom_radius = 0.026
	cy.height = high
	cy.radial_segments = 10
	var wax := StandardMaterial3D.new()
	wax.albedo_color = Color(0.86, 0.80, 0.66)
	wax.roughness = 0.55
	cy.material = wax
	c.mesh = cy
	c.position = at + Vector3.UP * high * 0.5
	c.visibility_range_end = 60.0
	add_child(c)
	var f := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.010
	s.height = 0.046
	s.radial_segments = 8
	s.rings = 5
	var fire := StandardMaterial3D.new()
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.albedo_color = Color(1.0, 0.80, 0.42)
	s.material = fire
	f.mesh = s
	f.position = at + Vector3.UP * (high + 0.026)
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.visible = false
	add_child(f)
	_flames.append(f)


func _process(dt: float) -> void:
	_poll -= dt
	if _poll <= 0.0:
		_poll = 0.2
		_d = (world.where() as Vector3).distance_to(global_position)
	if _d > LIT * 2.0 and _glow <= 0.0:
		return
	_glow = move_toward(_glow, 1.0 if _d < LIT else 0.0, dt * 0.8)
	var t := Time.get_ticks_msec() * 0.001
	for i in _flames.size():
		var on := clampf(_glow * 3.0 - i * 0.8, 0.0, 1.0)          # (one after the other)
		_flames[i].visible = on > 0.0
		_flames[i].scale = Vector3(1.0, 1.0 + 0.16 * sin(t * 11.0 + i * 2.1) + 0.08 * sin(t * 23.0 + i), 1.0) * maxf(on, 0.01)
	_light.visible = _glow > 0.0
	_light.light_energy = 1.1 * _glow * (1.0 + 0.10 * sin(t * 9.0) + 0.05 * sin(t * 21.0))
	_there = _there + dt if _d < NEAR and not world.busy() else 0.0
	if _there > 0.7:
		_there = -INF
		find()


## You're here. The first time, it's yours.
func find() -> void:
	var hud: Node = world.main.hud
	if bool(hud.settings.get("bunny_found", false)):
		return
	hud.found_bunny()
	_chime.play()
	world.foot.note("You found the bunny. It's in Settings from now on, under Misc.", 7.0)
	print("career: the shrine: bunny found")


## Five small bells going up.
static func _bells() -> AudioStreamWAV:
	const RATE := 22050
	var n := int(RATE * 2.6)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var at := 0.0
	for f: float in [659.3, 784.0, 987.8, 1174.7, 1568.0]:
		var from := int(at * RATE)
		for i in range(from, n):
			var t := float(i - from) / RATE
			mix[i] += (sin(TAU * f * t) + 0.35 * sin(TAU * f * 2.76 * t) * exp(-t * 5.0)) * exp(-t * 2.6) * minf(t * 400.0, 1.0) * 0.16
		at += 0.14
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(mix[i] * minf((n - i) / 2000.0, 1.0), -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w
