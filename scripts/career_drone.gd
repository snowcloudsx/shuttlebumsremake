class_name CareerDrone
extends Node3D
## "theres a guy here with a DRONE": a camera drone over the Pit (flag `drone`). It hangs over the start
## while nobody's going, then follows you down the line, off to one side and above, never lower than the
## trees allow, and drifts back up after. You hear it before you find it. CareerGate makes this.
## Test: `-- --pit --season dry --land "drone=1"`.

const OVER := 7.5                     # m over whatever's under it, at least
const SIDE := 9.0
const FAST := 13.0

var world: CareerWorld
var _v := Vector3.ZERO
var _t := 0.0
var _rotors: Array[Node3D] = []
var _gimbal: Node3D
var _lamp: MeshInstance3D
var _hum: AudioStreamPlayer3D
var _wash: AudioStreamPlayer3D
var _want := Vector3.ZERO
var _yaw := 0.0


static func create(w: CareerWorld) -> CareerDrone:
	var d := CareerDrone.new()
	d.name = "CareerDrone"
	d.world = w
	return d


func _ready() -> void:
	_build()
	global_position = _hang()
	_want = global_position
	_hum = _voice(_buzz(), -4.0)
	_wash = _voice(CareerTraffic._tyre_loop(), -20.0)
	_wash.pitch_scale = 1.9


func _voice(s: AudioStreamWAV, db: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = s
	a.volume_db = db
	a.unit_size = 5.5
	a.max_distance = 95.0
	a.attenuation_filter_cutoff_hz = 11000.0
	a.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	add_child(a)
	a.play()
	return a


func _build() -> void:
	var grey := Color("#c4c6c8")
	var dark := Color("#26282a")
	var k := CareerKit.new()
	k.box("in_paint", grey, Vector3(-0.055, -0.03, -0.11), Vector3(0.055, 0.03, 0.10))
	k.box("in_paint", grey.darkened(0.12), Vector3(-0.042, 0.03, -0.08), Vector3(0.042, 0.045, 0.07))
	k.box("in_paint", dark, Vector3(-0.045, -0.018, 0.10), Vector3(0.045, 0.02, 0.112))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var tip := Vector3(sx * 0.155, 0.018, sz * 0.135)
			k.rod("in_paint", grey, Vector3(sx * 0.045, 0.0, sz * 0.07), tip, 0.011, 8, 0.009)
			k.rod("in_paint", dark, tip + Vector3(0, -0.02, 0), tip + Vector3(0, 0.022, 0), 0.016, 12)
			k.rod("in_paint", dark, tip + Vector3(0, -0.02, 0), tip + Vector3(0, -0.07, 0), 0.006, 6)
			var r := Node3D.new()
			r.position = tip + Vector3(0, 0.026, 0)
			add_child(r)
			_rotors.append(r)
			var blade := CareerKit.new()
			blade.bar("in_paint", dark, Vector3.ZERO, Vector3(0.24, 0.003, 0.018), Basis(Vector3.RIGHT, 0.12 * sx))
			blade.finish(r, "Blade", Transform3D.IDENTITY, 25.0)
			var disc := MeshInstance3D.new()            # the blur of it
			var c := CylinderMesh.new()
			c.top_radius = 0.12
			c.bottom_radius = 0.12
			c.height = 0.002
			c.radial_segments = 20
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.12, 0.125, 0.13, 0.26)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			c.material = m
			disc.mesh = c
			disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			r.add_child(disc)
	k.finish(self, "Body")
	_gimbal = Node3D.new()
	_gimbal.position = Vector3(0, -0.035, -0.10)
	add_child(_gimbal)
	var g := CareerKit.new()
	g.box("in_paint", dark, Vector3(-0.022, -0.022, -0.022), Vector3(0.022, 0.022, 0.022))
	g.rod("glass", Color("#0b0d10"), Vector3(0, 0, -0.022), Vector3(0, 0, -0.034), 0.014, 14)
	g.finish(_gimbal, "Camera")
	_lamp = MeshInstance3D.new()
	var b := SphereMesh.new()
	b.radius = 0.011
	b.height = 0.022
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(1.0, 0.18, 0.12)
	b.material = lm
	_lamp.mesh = b
	_lamp.position = Vector3(0, 0.0, 0.115)
	add_child(_lamp)


## Where it waits: over the start, out to the side, so it's in front of you as you ride in.
func _hang() -> Vector3:
	var a := CareerPit.at(CareerPit.START_S + 9.0, 7.0)
	return Vector3(a.x, _floor(a.x, a.y) + 1.5, a.y)


func _floor(x: float, z: float) -> float:
	var h := -INF
	for o: Vector2 in [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2(0, 5), Vector2(0, -5)]:
		h = maxf(h, world.terrain.get_height(x + o.x, z + o.y))
	return h + OVER


func _physics_process(dt: float) -> void:
	if world.busy():
		return
	_t += dt
	var you := world.where()
	var s := CareerPit.s_of(you)
	var riding := not world.foot.active and absf(you.x - CareerPit.X) < 14.0 and s > CareerPit.PAD - 2.0 and s < CareerPit.LEN and world.bike.speed > 2.5
	if riding:
		# beside you and a little ahead, looking back; inside the clear-cut, where there's nothing to hit
		var a := CareerPit.at(clampf(s + 5.0, 0.0, CareerPit.LEN - 25.0), SIDE)
		_want = Vector3(a.x, maxf(_floor(a.x, a.y), you.y + 5.0), a.y)
	elif _want.distance_to(_hang()) > 0.5 and world.bike.speed < 1.5 or s < CareerPit.PAD:
		_want = _hang()
	var drift := Vector3(sin(_t * 0.61) + 0.5 * sin(_t * 1.37), 0.5 * sin(_t * 0.83 + 1.0), cos(_t * 0.47)) * 0.35
	var to := _want + drift - global_position
	var go := (to * 1.1).limit_length(FAST)
	var acc := ((go - _v) * 2.2).limit_length(7.5)
	_v += acc * dt
	global_position += _v * dt
	var least := world.terrain.get_height(global_position.x, global_position.z) + 5.0
	if global_position.y < least:
		global_position.y = move_toward(global_position.y, least, 6.0 * dt)
	# it leans into where it's going; its nose is on you
	var look := you + Vector3.UP - global_position
	_yaw = lerp_angle(_yaw, atan2(-look.x, -look.z), 1.0 - exp(-dt * 2.6))
	var lean := acc * 0.045 + _v * 0.018 + Vector3(sin(_t * 7.1), 0, cos(_t * 6.3)) * 0.008
	var up := (Vector3.UP + Vector3(lean.x, 0, lean.z)).normalized()
	var face := Basis(Vector3.UP, _yaw)
	var x := face.x.slide(up).normalized()
	global_basis = Basis(x, up, x.cross(up))
	if look.length() > 0.5:
		_gimbal.global_basis = Basis.looking_at(look.normalized())
	for k in _rotors.size():
		_rotors[k].rotate_y((1.0 if k in [0, 3] else -1.0) * 61.0 * dt)
	_lamp.visible = fmod(_t, 1.1) < 0.12
	var work := acc.length() * 0.028 + maxf(acc.y, 0.0) * 0.03 + _v.length() * 0.008
	_hum.pitch_scale = lerpf(_hum.pitch_scale, 1.0 + work + 0.015 * sin(_t * 5.3) + 0.01 * sin(_t * 13.1), 1.0 - exp(-dt * 9.0))


## Four little motors, never quite in tune with each other.
static func _buzz() -> AudioStreamWAV:
	const N := 128000                                  # 4 s: every note below has whole turns in it
	var f := PackedFloat32Array()
	f.resize(N)
	var notes := [171.0, 173.25, 176.5, 179.75]
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var phase := PackedFloat32Array()
	for k in 4 * 5:
		phase.append(rng.randf() * TAU)
	for i in N:
		var t := i / 32000.0
		var x := 0.0
		for k in 4:
			var w: float = TAU * notes[k] * t
			x += 0.30 * sin(w + phase[k]) + 0.34 * sin(w * 2.0 + phase[4 + k]) + 0.20 * sin(w * 4.0 + phase[8 + k]) \
				+ 0.13 * sin(w * 6.0 + phase[12 + k]) + 0.07 * sin(w * 10.0 + phase[16 + k])
		f[i] = x * 0.21
	return CareerTraffic._loop(f)
