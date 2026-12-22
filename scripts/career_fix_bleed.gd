extends CareerFix
## Air in a brake: the lever comes all the way back to the bar. A cup of fluid screwed on the lever, and you
## pump it: the air comes up through the cup, less each time, and the lever gets firm. Then the cup's off again.

const COST := 6
const PULLS := 6

var _at := Vector3.ZERO            # the lever's cap
var _side := 1.0                   # which end of the bars (the back brake's on your right)
var _cup: Node3D
var _fluid: MeshInstance3D
var _beads: Array = []             # [mesh, how far up, speed, across]
var _air := 1.0
var _pulls := 0
var _was := false


static func problems(d: BikeDamage) -> Array:
	var out := []
	for w: String in ["r", "f"]:
		var a := float(d.s["air_" + w])
		if a >= BikeDamage.SPONGY * 0.6:
			out.append({"name": "Back brake lever" if w == "r" else "Front brake lever", "wheel": w, "cost": COST, "for": "brake fluid",
				"what": "Comes back to the bar. There's air in it." if a > 0.6 else "Spongy. There's air in it."})
	return out


func begin() -> void:
	_side = 1.0 if wheel == "r" else -1.0
	_air = float(damage().s["air_" + wheel])
	var e := bar_end(_side)
	var near := e + Vector3(-_side * 0.19, 0.0, 0.0)
	_at = part_at("levers", near, 0.075)
	if not _at.is_finite():
		_at = part_at("levers", near, 0.16)
	_at = Vector3(_at.x, _at.y + 0.014, _at.z) if _at.is_finite() else near + Vector3(0, 0.02, -0.03)
	_cup = Node3D.new()
	add_child(_cup)
	var k := CareerKit.new()
	k.rod("in_paint", Color("#1c1d1f"), Vector3(0, 0, 0), Vector3(0, 0.014, 0), 0.0055, 12)
	k.rod("in_paint", Color("#1c1d1f"), Vector3(0, 0.014, 0), Vector3(0, 0.022, 0), 0.0075, 14, 0.0200)
	k.finish(_cup, "Foot", Transform3D.IDENTITY, 12.0)
	_fluid = _tub(0.0185, 0.026, Color(0.78, 0.16, 0.12, 0.62))
	_fluid.position.y = 0.036
	_tub(0.0205, 0.050, Color(0.85, 0.92, 0.95, 0.22)).position.y = 0.047
	for i in 14:
		var b := MeshInstance3D.new()
		var m := SphereMesh.new()
		m.radius = 0.0011 + 0.0010 * fmod(i * 0.37, 1.0)
		m.height = m.radius * 2.0
		m.radial_segments = 8
		m.rings = 4
		b.mesh = m
		b.material_override = _clear(Color(1.0, 0.93, 0.90, 0.9))
		b.visible = false
		_cup.add_child(b)
		_beads.append([b, -1.0, 0.0, Vector2.ZERO])
	step = "cup"
	_put(0.0)


func _clear(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.12
	return m


func _tub(rad: float, high: float, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = rad
	m.bottom_radius = rad * 0.96
	m.height = high
	m.radial_segments = 24
	mi.mesh = m
	mi.material_override = _clear(c)
	_cup.add_child(mi)
	return mi


## `on` 0: just over it, 1 screwed down.
func _put(on: float) -> void:
	_cup.position = _at + Vector3(0, 0.030 * (1.0 - on), 0)
	_cup.rotation.y = on * 9.0


func place() -> Array:
	var e := bar_end(_side)
	return [Vector3(e.x - _side * 0.10, 0, e.z + 0.34), Vector3(-_side * 0.05, 0, -1), _at + Vector3(_side * 0.08, 0.30, 0.42), _at + Vector3(_side * 0.03, 0.012, 0), 44.0, 0.0]


func where() -> Vector3:
	return _at


func tick(_on: bool, dt: float) -> void:
	match step:
		"cup":
			_put(hold)
			_turn_cup()
			if through(r.swing(3.0)):
				r._play("snick", 0.8)
				go("pump")
		"pump":
			_pump()
			if _pulls >= PULLS and not _was:
				go("off")
		"off":
			_put(1.0 - hold)
			_turn_cup()
			if through(r.swing(2.0)):
				r._play("clunk", 1.5)
				_cup.visible = false
				done()
	_rise(dt)


func _pump() -> void:
	r.pump()                                      # (each pull it stops sooner)
	var far := 1.0 - 0.09 * _pulls
	r._rod = minf(r._rod, far)
	if not _was and r._rod >= far - 0.02:
		_pulls += 1
		_was = true
		_bubbles(int(lerpf(12.0, 1.0, float(_pulls - 1) / (PULLS - 1)) * lerpf(0.6, 1.0, _air)))
		r._play("knock" if _pulls >= PULLS else "squeak", 0.85 + 0.08 * _pulls)
		if _pulls >= PULLS:
			r._rumble(0.4, 0.08)
	elif _was and r._rod < 0.2:
		_was = false
	var shape := "grip" if r._rod > 0.4 else "relax"
	var i := 1 if _side > 0.0 else 0
	var x := at().basis.inverse() * (r.up() as Node3D).global_basis.x
	var g := CareerHands.on_bar(i, shape, bar_end(_side) + Vector3(-_side * 0.03, 0, 0), x, Vector3(0, -0.45, -1), Vector3.DOWN)
	var o := CareerHands.on_bar(1 - i, "grip", bar_end(_side) + Vector3(-_side * 0.30, 0.0, 0.03), Vector3.RIGHT, Vector3(0, -0.45, -1), Vector3.DOWN)
	if i == 1:
		r._hands(o, "grip", "bar", g, shape, "lever")
	else:
		r._hands(g, shape, "lever", o, "grip", "bar")


## The cup in your fingers, from the side away from the grip; the other hand has the bar.
func _turn_cup() -> void:
	var i := 0 if _side > 0.0 else 1
	var p := _cup.position + Vector3(-_side * 0.020, 0.040, 0.004)
	var h := CareerHands.hold(i, "pinch", p, Vector3(_side * 0.85, -0.25, -0.35), Basis(Vector3.UP, 0.7 * r._h) * Vector3(0.1, -0.2, -1))
	var g := CareerHands.on_bar(1 - i, "grip", bar_end(_side) + Vector3(-_side * 0.03, 0, 0), Vector3.RIGHT, Vector3(0, -0.45, -1), Vector3.DOWN)
	if i == 0:
		r._hands(h, "pinch", "cup", g, "grip", "lever")
	else:
		r._hands(g, "grip", "lever", h, "pinch", "cup")


func _bubbles(n: int) -> void:
	for b: Array in _beads:
		if n <= 0:
			return
		if b[1] < 0.0:
			b[1] = randf_range(-0.35, 0.0) + 0.001
			b[1] = maxf(b[1], 0.0)
			b[2] = randf_range(0.7, 1.5)
			b[3] = Vector2.from_angle(randf() * TAU) * randf_range(0.0, 0.013)
			n -= 1


func _rise(dt: float) -> void:
	for b: Array in _beads:
		var m: MeshInstance3D = b[0]
		if b[1] >= 0.0:
			b[1] += b[2] * dt
			if b[1] >= 1.0:
				b[1] = -1.0
		m.visible = b[1] >= 0.0
		var w: Vector2 = b[3]
		m.position = Vector3(w.x + 0.0015 * sin(b[1] * 17.0), 0.024 + 0.026 * maxf(b[1], 0.0), w.y)


func words() -> Array:
	match step:
		"cup": return [["swing", "Screw the cup of fluid on"]]
		"pump": return [["pump", "Pump the lever till no more air comes up"]]
		"off": return [["swing", "Take the cup off"]]
	return []


func finish() -> void:
	damage().fix("air_" + wheel)


## As much of the air as you got out is out.
func away() -> void:
	if step == "off":
		damage().s["air_" + wheel] = 0.0
	else:
		damage().s["air_" + wheel] = _air * (1.0 - 0.8 * float(_pulls) / PULLS)
	damage()._work_out(0.0)
