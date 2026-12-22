extends CareerFix
## New brake pads, one end of the bike at a time: the pin out, the old pair out of the caliper, the new
## pair in, the pin back, then the lever pulled till it's firm.

const WORN := 0.35
const PULLS := 4
const OUT := 0.125                 # m they come up out of it

var _cal := Vector3.ZERO
var _out := Vector3.UP             # the way they come out of it
var _pads: Node3D
var _pin: Node3D
var _old: Node3D
var _new: Node3D
var _pulls := 0
var _squeeze := 0.0
var _was := false


static func problems(d: BikeDamage) -> Array:
	var out := []
	for w: String in ["r", "f"]:
		var worn := float(d.s["brake_" + w])
		if worn >= WORN:
			out.append({"name": "Back brake pads" if w == "r" else "Front brake pads", "wheel": w, "for": "brake pads",
				"what": "Down to the metal." if worn > 0.85 else "Worn.",
				"cost": maxi(ceili(CareerParts.price("pads", d.on("pads")) * 0.5), 1)})
	return out


func begin() -> void:
	var h := hub(wheel == "f")
	_cal = part_at("caliper", h, 0.24)
	if not _cal.is_finite():
		_cal = h + Vector3(-0.05, 0.08, 0.06 if wheel == "f" else -0.06)
	var d := (_cal - h) * Vector3(0, 1, 1)
	_out = d.normalized() if d.length() > 0.02 else Vector3.UP
	_pads = Node3D.new()
	add_child(_pads)
	_old = _pair(0.0012, Color("#3a3634"))
	_new = _pair(0.0042, Color("#9a6a3c"))
	_new.visible = false
	_pin = Node3D.new()
	add_child(_pin)
	var k := CareerKit.new()
	k.rod("in_paint", Color("#b9bec0"), Vector3(-0.030, 0, 0), Vector3(0.012, 0, 0), 0.0022, 8)
	k.rod("in_paint", Color("#d8dbdc"), Vector3(-0.034, 0, 0), Vector3(-0.030, 0, 0), 0.0045, 10)
	k.finish(_pin, "Pin", Transform3D.IDENTITY, 10.0)
	_pin.position = _cal + _out * 0.018
	step = "pin"


## Two plates with the stuff on their insides, standing along `out`.
func _pair(thick: float, stuff: Color) -> Node3D:
	var n := Node3D.new()
	_pads.add_child(n)
	var z := Vector3.RIGHT.cross(_out).normalized()
	var b := Basis(Vector3.RIGHT, _out, z)
	var k := CareerKit.new()
	for s: float in [-1.0, 1.0]:
		k.bar("in_paint", Color("#8f9496"), Vector3(s * 0.0072, 0.004, 0), Vector3(0.0018, 0.036, 0.024))
		k.bar("in_paint", Color("#8f9496"), Vector3(s * 0.0072, 0.027, 0), Vector3(0.0018, 0.012, 0.009))
		k.bar("in_paint", stuff, Vector3(s * (0.0062 - thick * 0.5), -0.002, 0), Vector3(thick, 0.022, 0.021))
	k.finish(n, "Pads", Transform3D.IDENTITY, 10.0)
	n.basis = b
	n.position = _cal
	return n


func place() -> Array:
	if step == "lever":
		var side := 1.0 if wheel == "r" else -1.0       # (the back brake's on your right)
		var e := bar_end(side)
		return [Vector3(e.x - side * 0.10, 0, e.z + 0.34), Vector3(-side * 0.05, 0, -1), e + Vector3(-side * 0.06, 0.36, 0.30), e + Vector3(-side * 0.13, -0.03, -0.25), 60.0, 0.0]
	var f := 0.10 if wheel == "r" else -0.10
	return [Vector3(_cal.x - 0.66, 0, _cal.z + f), Vector3(1, 0, 0), _cal + Vector3(-0.33, 0.24, 0.10), _cal + _out * 0.045, 36.0, 0.34]


func where() -> Vector3:
	return bar_end(1.0 if wheel == "r" else -1.0) if step == "lever" else _cal


func tick(_on: bool, dt: float) -> void:
	match step:
		"pin":
			_pin.position = _cal + _out * 0.018 + Vector3(-0.05 * hold, 0, 0)
			_work(_pin.position + Vector3(-0.034, 0, 0), true)
			if through(r.swing(3.0)):
				r._play("snick")
				_pin.visible = false
				go("out")
		"out":
			_old.position = _cal + _out * (OUT * smoothstep(0.0, 1.0, hold))
			_work(_old.position + _out * 0.030 + Vector3(-0.010, 0, 0), false)
			if _slide(-1.0):
				r._play("tink")
				_old.visible = false
				_new.visible = true
				_new.position = _cal + _out * OUT
				go("in")
		"in":
			_new.position = _cal + _out * (OUT * (1.0 - smoothstep(0.0, 1.0, hold)))
			_work(_new.position + _out * 0.030 + Vector3(-0.010, 0, 0), false)
			if _slide(1.0):
				r._play("snick", 0.9)
				_pin.visible = true
				go("pin_in")
		"pin_in":
			_pin.position = _cal + _out * 0.018 + Vector3(-0.05 * (1.0 - hold), 0, 0)
			_work(_pin.position + Vector3(-0.034, 0, 0), true)
			if through(r.swing(3.0)):
				r._play("clunk", 1.3)
				go("lever")
		"lever":
			r.pump()                              # (firmer each time: it stops sooner)
			_squeeze = minf(r._rod, 1.0 - 0.14 * _pulls)
			r._rod = _squeeze
			if not _was and _squeeze >= 0.98 - 0.14 * _pulls:
				_pulls += 1
				_was = true
				r._play("knock" if _pulls >= PULLS else "squeak", 1.0 + 0.10 * _pulls)
			elif _was and _squeeze < 0.2:
				_was = false
			var side := 1.0 if wheel == "r" else -1.0
			var i := 1 if wheel == "r" else 0
			var b := (r.up() as Node3D).global_basis
			var g := CareerHands.on_bar(i, "grip" if _squeeze > 0.4 else "relax", bar_end(side) + Vector3(-side * 0.02, 0, 0), r.shop.global_basis.inverse() * b.x, Vector3(0, -0.45, -1), Vector3.DOWN)
			var o := CareerHands.on_bar(1 - i, "grip", bar_end(side) + Vector3(-side * 0.27, 0.0, 0.03), Vector3.RIGHT, Vector3(0, -0.45, -1), Vector3.DOWN)
			if i == 1:
				r._hands(o, "grip", "bar", g, "grip" if _squeeze > 0.4 else "relax", "lever")
			else:
				r._hands(g, "grip" if _squeeze > 0.4 else "relax", "lever", o, "grip", "bar")
			if _pulls >= PULLS and _was:
				done()


## The pair in your fingers, out or in.
func _slide(dir: float) -> bool:
	var was := hold
	var there := through(r.haul(dir, 2.4))
	if hold > was and r._snd_ready("scuff", 0.2):
		r._play("scuff", 0.8)
	return there


## The hand that's working is your left one, in from the side, so your arm's not over what you're doing. The
## other's on the stay (or the fork's leg) behind it.
func _work(at: Vector3, turning: bool) -> void:
	var palm := Basis(Vector3.RIGHT, 0.8 * r._h) * Vector3.DOWN if turning else Vector3(0.75, -0.35, 0.1)
	var h := CareerHands.hold(0, "pinch", at, Vector3(0.55, -0.30, 0.95), palm)
	var o := _cal + Vector3(-0.030, -0.09, 0.13)
	r._hands(h, "pinch", "work", CareerHands.hold(1, "flat", o, Vector3(0.7, 0.45, -0.5), Vector3(0.6, -0.3, 0)), "flat", "steady")


func words() -> Array:
	match step:
		"pin": return [["swing", "Undo the pin"]]
		"out": return [["push", "Lift the old pads out"]]
		"in": return [["pull", "Push the new ones in"]]
		"pin_in": return [["swing", "Put the pin back"]]
		"lever": return [["pump", "Pull the lever till it's firm"]]
	return []


func finish() -> void:
	damage().fix("brake_" + wheel)
