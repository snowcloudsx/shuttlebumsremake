class_name CareerTraffic
extends Node3D
## Chapter 2's traffic: "Main Street has traffic. That's three cars." Out-of-towners in a line, crawling
## past the shop because the one in front is looking for somewhere to stop, then off down the road and,
## a while later, back the other way. Flag `traffic`: how many (0..3; none without it).
## They keep their lane, keep off each other's bumpers, and stop for you, whoever's riding with you and
## anybody on foot; keep one waiting and it sounds its horn. CareerGate makes this.
## Test: `-- --pit --season dry --land "traffic=3"`.

const CARS := [["wagon", "#7d8a86", "ny", "KBD-2217"], ["pickup", "#8c2f2a", "ma", "7TRL 40"], ["wagon", "#d9d6cc", "ct", "BM 40713"]]
const TOP := 10.5                     # m/s on the open road
const CRAWL := 3.1                    # and past the shops
const SHOPS := [-206.0, -126.0]       # (z)
const STOP_Z := -147.0                # where the one in front stops to look
const SOUTH := 70.0                   # south of this z they may go once nobody's looking
const GAP := 2.6                      # m between bumpers, standing
const LANE := 1.72

var world: CareerWorld
var count := 0
var cars: Array[Car] = []
var _pts: PackedVector3Array
var _len := PackedFloat32Array([0.0])
var _dir := 1.0                       # 1: south
var _rest := 0.0                      # s until they come back
var _looked := false
var _look := 0.0
var _buddies: Array = []
var _scan := 0.0

static var _engine: AudioStreamWAV
static var _tyres: AudioStreamWAV
static var _horn: AudioStreamWAV


class Car extends AnimatableBody3D:
	var body: Node3D                  # what leans as it brakes
	var wheels: Array[MeshInstance3D] = []
	var brake: MeshInstance3D
	var half := 2.25
	var radius := 0.32
	var s := 0.0
	var v := 0.0
	var a := 0.0
	var out := false                  # gone round the bend, till they come back
	var held := 0.0                   # s it's been standing behind somebody
	var next_horn := 0.0
	var wander := 0.0
	var engine: AudioStreamPlayer3D
	var tyres: AudioStreamPlayer3D
	var horn: AudioStreamPlayer3D


static func create(w: CareerWorld, n: int) -> CareerTraffic:
	var t := CareerTraffic.new()
	t.name = "CareerTraffic"
	t.world = w
	t.count = n
	return t


func _ready() -> void:
	_pts = CareerMap.line(CareerMap.ROAD)
	for k in range(1, _pts.size()):
		_len.append(_len[k - 1] + Vector2(_pts[k].x - _pts[k - 1].x, _pts[k].z - _pts[k - 1].z).length())
	if _engine == null:
		_engine = _engine_loop()
		_tyres = _tyre_loop()
		_horn = _horn_note()
	for k in mini(count, CARS.size()):
		var c := _make(CARS[k], k)
		# (already there: coming into the street from the north as you get to it)
		c.s = _s_at(-214.0) - 9.0 * k
		c.v = 5.0
		cars.append(c)
		_put(c, 0.0)
		c.reset_physics_interpolation()


func _s_at(z: float) -> float:
	for k in _pts.size():
		if _pts[k].z >= z:
			return _len[k]
	return _len[-1]


## The road at s: [point, the way it runs].
func _at(s: float) -> Array:
	var k := clampi(_len.bsearch(clampf(s, 0.0, _len[-1])) - 1, 0, _pts.size() - 2)
	var u := (s - _len[k]) / maxf(_len[k + 1] - _len[k], 0.01)
	var f := (_pts[k + 1] - _pts[k]) * Vector3(1, 0, 1)
	return [_pts[k].lerp(_pts[k + 1], u), f.normalized()]


func _make(c: Array, k: int) -> Car:
	var car := Car.new()
	car.name = "Traffic%d" % k
	car.sync_to_physics = false
	car.collision_layer = 1
	car.collision_mask = 0
	car.set_meta("surface", "metal")
	add_child(car)
	car.half = 2.55 if c[0] == "pickup" else 2.25
	car.radius = 0.37 if c[0] == "pickup" else 0.32
	var kit := CareerKit.new()
	CareerTown.car(kit, c[0], Color(str(c[1])), CareerGate.PLATES[c[2]], false)
	for s: Array in kit._shapes:
		var cs := CollisionShape3D.new()
		cs.shape = s[0]
		cs.transform = s[1]
		car.add_child(cs)
	kit._shapes = []
	car.body = kit.finish(car, "Body", Transform3D.IDENTITY, 320.0)
	CareerGate.plate_words(car.body, c[0], c[2], c[3])
	var w := 0.93 if c[0] == "pickup" else 0.86
	for z: float in [-car.half + 0.88, car.half - 0.92]:
		for s: float in [-1.0, 1.0]:
			var mi := MeshInstance3D.new()
			mi.mesh = _wheel(car.radius, s)
			mi.position = Vector3(s * (w - 0.10), car.radius, z)
			mi.visibility_range_end = 200.0
			car.add_child(mi)
			car.wheels.append(mi)
	var kb := CareerKit.new()
	for s: float in [-1.0, 1.0]:
		kb.bar("in_paint", Color.WHITE, Vector3(s * (w - 0.2), (1.10 if c[0] == "pickup" else 0.92) - 0.33, car.half + 0.03), Vector3(0.26, 0.13, 0.012))
	var lit := kb.finish(car.body, "BrakeLights", Transform3D.IDENTITY, 200.0)
	car.brake = lit.get_child(0)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.9, 0.08, 0.05)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.06, 0.03)
	m.emission_energy_multiplier = 2.4
	car.brake.material_override = m
	car.wander = k * 2.1
	car.engine = _voice(car, _engine, -7.0, Vector3(0, 0.6, -car.half + 0.6))
	car.tyres = _voice(car, _tyres, -60.0, Vector3(0, 0.1, 0))
	car.horn = _voice(car, _horn, 0.0, Vector3(0, 0.7, -car.half), false)
	return car


## A steel wheel, five holes round its cap, so you can see it turn.
static func _wheel(r: float, side: float) -> ArrayMesh:
	var k := CareerKit.new()
	k.rod("in_paint", Color("#1d1d1e"), Vector3(-0.12, 0, 0), Vector3(0.12, 0, 0), r, 22)
	k.rod("in_paint", Color("#8e8f8c"), Vector3(0, 0, 0), Vector3(side * 0.128, 0, 0), r * 0.62, 18)
	k.rod("in_paint", Color("#b9bab6"), Vector3(0, 0, 0), Vector3(side * 0.142, 0, 0), r * 0.20, 10)
	for n in 5:
		var a := TAU * n / 5.0
		var at := Vector3(0, cos(a), sin(a)) * r * 0.42
		k.rod("in_paint", Color("#1a1a1b"), at, at + Vector3(side * 0.131, 0, 0), r * 0.095, 8)
	var holder := Node3D.new()
	var root := k.finish(holder, "w")
	var mesh: ArrayMesh = (root.get_child(0) as MeshInstance3D).mesh
	holder.free()
	return mesh


func _voice(to: Node3D, stream: AudioStreamWAV, db: float, at: Vector3, play := true) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = stream
	a.volume_db = db
	a.unit_size = 5.0
	a.max_distance = 110.0
	a.attenuation_filter_cutoff_hz = 9000.0
	a.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	a.position = at
	to.add_child(a)
	if play:
		a.play(randf() * stream.get_length())
	return a


func _unseen(p: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	return cam == null or cam.global_position.distance_to(p) > 170.0 \
		or (not cam.is_position_in_frustum(p + Vector3.UP) and world.where().distance_to(p) > 45.0)


func _physics_process(dt: float) -> void:
	if world.busy() or cars.is_empty():
		return
	_scan -= dt
	if _scan <= 0.0:
		_scan = 3.0
		_buddies = world.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return n is CareerBuddy)
	if _rest > 0.0:
		_rest -= dt
		if _rest <= 0.0:
			_come_back()
		return
	var people: Array[Vector3] = [world.where()]
	for b in _buddies:
		if is_instance_valid(b) and b.here:
			people.append(b.global_position)
	var gone := 0
	for k in cars.size():
		var c := cars[k]
		if c.out:
			gone += 1
			continue
		_drive(c, cars[k - 1] if k > 0 and not cars[k - 1].out else null, k == 0, people, dt)
		var z: float = (_at(c.s)[0] as Vector3).z
		if c.s <= 1.0 and _dir < 0.0 or c.s >= _len[-1] - 1.0 or (_dir > 0.0 and z > SOUTH and _unseen(c.global_position)):
			_hide(c, true)
	if gone == cars.size():
		_rest = randf_range(9.0, 22.0)
		_dir = -_dir
		_looked = false


func _hide(c: Car, off: bool) -> void:
	c.out = off
	c.visible = not off
	c.collision_layer = 0 if off else 1
	for a: AudioStreamPlayer3D in [c.engine, c.tyres]:
		a.stream_paused = off


## The other way now: out of the north off the edge of the map, or up from the Pit where you can't see.
func _come_back() -> void:
	var from := 1.5
	if _dir < 0.0:
		from = _s_at(SOUTH + 5.0)
		while from < _len[-1] - 30.0 and not _unseen(_at(from)[0]):
			from += 12.0
	for k in cars.size():
		var c := cars[k]
		c.s = clampf(from - _dir * 9.5 * k, 1.2, _len[-1] - 1.2) if _dir < 0.0 else from
		c.v = 8.0
		c.held = 0.0
		_hide(c, false)
		if _dir > 0.0 and k > 0:                         # (one after another over the map's edge)
			c.s = 1.2 - 9.5 * k
		_put(c, 0.0)
		c.reset_physics_interpolation()


func _drive(c: Car, lead: Car, first: bool, people: Array[Vector3], dt: float) -> void:
	var here: Vector3 = _at(c.s)[0]
	var want := TOP
	if here.z > SHOPS[0] and here.z < SHOPS[1]:
		want = CRAWL + 0.5 * sin(c.wander)
	elif here.z > SHOPS[0] - 26.0 and here.z < SHOPS[1] + 26.0:
		want = 6.5
	c.wander += dt * 0.6
	if first and not _looked and absf(here.z - STOP_Z) < 1.2 + c.v:
		want = 0.0                                      # there it is. That's the shop.
		if c.v < 0.15:
			_look += dt
			if _look > 6.5:
				_looked = true
				_look = 0.0
	var room := INF
	var for_you := false
	if lead:
		room = absf(lead.s - c.s) - lead.half - c.half
	var f: Vector3 = (_at(c.s)[1] as Vector3) * _dir
	var r := Vector3(-f.z, 0, f.x)
	for p in people:
		var to := p - c.global_position
		var on := to.dot(f) - c.half
		if absf(to.dot(r)) < 1.55 and on > -c.half and on < room and absf(to.y) < 3.0:
			room = on - 0.8
			for_you = true
	# what it can still stop for, comfortably
	want = minf(want, sqrt(maxf(room - GAP, 0.0) * 2.0 * 2.4))
	var acc := clampf((want - c.v) * 1.6, -7.5 if for_you else -4.0, 1.7)
	if want < 0.05 and c.v < 0.25:
		acc = -c.v / dt
	c.v = maxf(c.v + acc * dt, 0.0)
	c.a = lerpf(c.a, acc, 1.0 - exp(-dt * 7.0))
	c.s += c.v * _dir * dt
	c.held = c.held + dt if c.v < 0.2 and (for_you or lead and lead.v < 0.2 and room < 5.0) else 0.0
	c.next_horn -= dt
	if c.held > (2.2 if for_you else 3.6) and c.next_horn <= 0.0:
		c.next_horn = randf_range(5.0, 9.0) if for_you else 30.0
		c.horn.pitch_scale = [1.0, 0.84, 1.12][cars.find(c)]
		c.horn.play()
	_put(c, dt)


## Stands it on the road, in its lane, tilted with it.
func _put(c: Car, dt: float) -> void:
	var q := _at(c.s)
	var f: Vector3 = (q[1] as Vector3) * _dir
	var r := Vector3(-f.z, 0, f.x)
	var p: Vector3 = q[0]
	if c.s < 0.0:                                       # (not over the map's edge yet)
		p += (q[1] as Vector3) * c.s
	var lane := lerpf(1.12, LANE, smoothstep(SHOPS[1] - 6.0, SHOPS[1] + 14.0, p.z))      # (cars parked both sides by the shops)
	p += r * lane
	var t := world.terrain
	var edge := Terrain.HALF - 1.5
	var y := func(o: Vector3) -> float: return t.get_height(clampf(o.x, -edge, edge), clampf(o.z, -edge, edge))
	var hf: float = y.call(p + f * 1.4)
	var hb: float = y.call(p - f * 1.4)
	var z := Vector3(-f.x * 2.8, hb - hf, -f.z * 2.8).normalized()
	c.global_transform = Transform3D(Basis(Vector3.UP.cross(z).normalized(), z.cross(Vector3.UP.cross(z).normalized()), z), Vector3(p.x, (hf + hb) * 0.5 + 0.02, p.z))
	c.body.transform = Transform3D(Basis(Vector3.RIGHT, clampf(c.a * 0.0075, -0.03, 0.02)), Vector3(0, 0.006 * sin(c.wander * 9.0) * minf(c.v, 1.0), 0))
	for w in c.wheels:
		w.rotate_x(-c.v * dt / c.radius)
	c.brake.visible = c.a < -0.35 or c.v < 0.1
	# four gears' worth of engine, and the tyres over it
	var gear := 0
	for g: float in [3.6, 6.8, 10.0]:
		if c.v > g:
			gear += 1
	var revs := clampf(c.v / [4.4, 8.0, 11.6, 16.0][gear], 0.0, 1.0)
	var pitch := lerpf(1.0, 2.7, revs) + 0.10 * clampf(c.a, 0.0, 1.5) + 0.012 * sin(c.wander * 3.3)
	c.engine.pitch_scale = lerpf(c.engine.pitch_scale, pitch, 1.0 - exp(-maxf(dt, 0.001) * 6.0))
	c.engine.volume_db = -9.0 + 4.0 * clampf(c.a, 0.0, 1.5) + 2.0 * revs
	c.tyres.volume_db = linear_to_db(clampf(c.v / 14.0, 0.0001, 1.0)) - 4.0
	c.tyres.pitch_scale = 0.75 + c.v * 0.035


# ------------------------------------------------------------------ their sounds

const RATE := 32000.0

static func _loop(f: PackedFloat32Array) -> AudioStreamWAV:
	var w := CareerWorld._wav(f)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = f.size()
	return w


## A tired four-cylinder at idle: a thump per firing, no two alike, and the rattle over it. Its length
## is a whole number of turns, so its ends meet.
static func _engine_loop() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 440
	const FIRE := 24.0
	const TURNS := 60
	var n := int(RATE * TURNS / FIRE)
	var f := PackedFloat32Array()
	f.resize(n)
	var hit := PackedFloat32Array()
	for k in TURNS:
		hit.append((1.0 if k % 4 != 2 else 0.74) * rng.randf_range(0.88, 1.08))
	var low := 0.0
	for i in n:
		var u := i * FIRE / RATE
		var k := int(u) % TURNS
		var ph := u - floorf(u)
		var env := exp(-ph * 4.2) * hit[k] + exp(-(ph + 1.0) * 4.2) * hit[(k + TURNS - 1) % TURNS]
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.16)
		f[i] = 0.42 * env * sin(TAU * ph * 1.0) + 0.24 * env * sin(TAU * ph * 3.0 + 0.7) + 0.13 * env * sin(TAU * ph * 6.0 + 1.9) \
			+ 0.05 * sin(TAU * ph * 11.0) * env + low * (0.10 + 0.32 * env)
	return _loop(f)


## Rubber on old asphalt: a wide hush, its end faded into its start.
static func _tyre_loop() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	const N := 96000
	const FADE := 12000
	var raw := PackedFloat32Array()
	raw.resize(N + FADE)
	var a := 0.0
	var b := 0.0
	for i in raw.size():
		var w := rng.randf_range(-1.0, 1.0)
		a = lerpf(a, w, 0.22)
		b = lerpf(b, w, 0.03)
		raw[i] = (a - b) * 1.5
	var f := raw.slice(0, N)
	for i in FADE:
		var u := float(i) / FADE
		f[i] = raw[i] * sqrt(u) + raw[N + i] * sqrt(1.0 - u)
	return _loop(f)


## Two notes at once, short: not angry. Yet.
static func _horn_note() -> AudioStreamWAV:
	var f := PackedFloat32Array()
	f.resize(int(RATE * 0.34))
	for i in f.size():
		var t := i / RATE
		var env := smoothstep(0.0, 0.012, t) * (1.0 - smoothstep(0.27, 0.34, t))
		var x := 0.0
		for h in range(1, 7):
			x += (sin(TAU * 415.0 * h * t) + sin(TAU * 523.0 * h * t + 0.4)) / (h * 1.25)
		f[i] = clampf(x * 0.24, -0.8, 0.8) * env
	return CareerWorld._wav(f)
