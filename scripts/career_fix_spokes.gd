extends CareerFix
## A spoke that's gone: what's left of it out, a new one in through the hub, and the key on its nipple till it
## rings like the others. Two gone, twice. The wheel may still want truing after.

const EACH := 4                    # dollars. "Four for locals."

var _left := 1
var _turn := 0.0                   # round the wheel, from one to the next
var _hub := Vector3.ZERO
var _in := 0.03                    # how far out the hub's flange is, and the rim
var _rim := 0.28
var _old: Node3D
var _new: Node3D
var _key: Node3D


static func problems(d: BikeDamage) -> Array:
	var out := []
	for w: String in ["r", "f"]:
		var n := int(d.s["spoke_" + w])
		if n > 0 and not d.is_broke("rim_" + w) and absf(float(d.s["rim_" + w])) < 0.85:
			out.append({"name": "Back wheel spokes" if w == "r" else "Front wheel spokes", "wheel": w, "cost": EACH * n, "for": "a spoke" if n == 1 else "two spokes",
				"what": "One's gone. It wobbles." if n == 1 else "Two gone. It wobbles."})
	return out


func begin() -> void:
	_left = maxi(int(damage().s["spoke_" + wheel]), 1)
	_hub = hub(wheel == "f")
	_rim = r._tyre_r * 0.755
	var k := CareerKit.new()
	_old = Node3D.new()                           # hanging off its nipple, bent where it let go
	add_child(_old)
	k.rod("in_paint", Color("#9a9ea0"), Vector3(0, _rim, 0), Vector3(-0.012, _rim - 0.10, 0.016), 0.0020, 6)
	k.rod("in_paint", Color("#9a9ea0"), Vector3(-0.012, _rim - 0.10, 0.016), Vector3(-0.055, _rim - 0.17, 0.060), 0.0020, 6)
	k.finish(_old, "Old", Transform3D.IDENTITY, 12.0)
	_new = Node3D.new()
	add_child(_new)
	k = CareerKit.new()
	k.rod("in_paint", Color("#e2e6e8"), Vector3(0, _in, 0), Vector3(0, _rim, 0), 0.0021, 8)
	k.rod("in_paint", Color("#e2e6e8"), Vector3(-0.006, _in, 0), Vector3(0, _in, 0), 0.0015, 8)
	k.rod("in_paint", Color("#c9a24a"), Vector3(0, _rim - 0.012, 0), Vector3(0, _rim + 0.002, 0), 0.0030, 8)
	k.finish(_new, "New", Transform3D.IDENTITY, 12.0)
	_new.visible = false
	_key = Node3D.new()
	add_child(_key)
	k = CareerKit.new()
	k.rod("in_paint", Color("#b8322a"), Vector3(0, -0.003, 0), Vector3(0, 0.003, 0), 0.0150, 18)
	k.bar("in_paint", Color("#b9bec0"), Vector3(0, 0, 0.012), Vector3(0.006, 0.006, 0.012))
	k.finish(_key, "Key", Transform3D.IDENTITY, 10.0)
	_key.visible = false
	step = "old"


## Out from the hub, where this one is: up and away from the frame.
func _out() -> Vector3:
	var a := 0.62 + _turn
	return Vector3(0, sin(a), cos(a) * (1.0 if wheel == "r" else -1.0))


func _basis() -> Basis:
	return Basis(Vector3.RIGHT, _out(), Vector3.RIGHT.cross(_out()))


## On the wheel's left side, a little in toward the middle at the rim.
func _spot(along: float, x := 0.0) -> Vector3:
	return _hub + _out() * along + Vector3(-lerpf(0.030, 0.006, clampf(along / _rim, 0.0, 1.0)) + x, 0, 0)


func place() -> Array:
	var m := _spot(_rim * (0.72 if step == "key" else 0.60))
	return [Vector3(m.x - 0.70, 0, m.z), Vector3(1, 0, 0), m + Vector3(-0.44, 0.16, -0.04), m, 46.0, 0.24]


func where() -> Vector3:
	return _spot(_rim * 0.7)


func tick(_on: bool, _dt: float) -> void:
	var b := _basis()
	var k := smoothstep(0.0, 1.0, hold)
	match step:
		"old":
			_old.transform = Transform3D(b, _hub + Vector3(-0.006 - 0.16 * k, 0.02 * k, 0))
			_work(_old.transform * Vector3(-0.030, _rim - 0.13, 0.034), Vector3(0.75, -0.35, 0.1))
			if through(r.haul(1.0, 2.2)):
				r._play("tink")
				_old.visible = false
				_new.visible = true
				go("new")
		"new":
			_lay(1.0 - k)
			_work(_new.transform * Vector3(-0.002, lerpf(_in, _rim, 0.55), 0), Vector3(0.75, -0.35, 0.1))
			if hold > 0.0 and r._my != 0.0 and r._snd_ready("scuff", 0.2):
				r._play("scuff", 1.4)
			if through(r.haul(-1.0, 2.4)):
				_lay(0.0)
				r._play("snick", 1.2)
				_key.visible = true
				go("key")
		"key":
			var p := _spot(_rim - 0.010)
			var tilt := lerpf(-0.8, 0.8, (r._h + 1.0) * 0.5)
			_key.transform = Transform3D(Basis(_out(), tilt) * Basis(Vector3.RIGHT.cross(_out()), _out(), Vector3.RIGHT), p + Vector3(-0.012, 0, 0))
			_work(p + Vector3(-0.022, 0, 0), Basis(_out(), tilt) * Vector3.RIGHT.cross(_out()))
			var was := int(hold * 4.0)
			var there := through(r.swing(4.0))
			if int(hold * 4.0) != was:
				r._play("spoke", 0.8 + 0.12 * int(hold * 4.0))
			if there:
				_left -= 1
				if _left <= 0:
					_key.visible = false
					done()
				else:
					_turn += 0.44
					_key.visible = false
					_new.visible = false
					_old.visible = true
					go("old")


## The new one: `by` 1 still in your hand, 0 home.
func _lay(by: float) -> void:
	var lean := Basis(Vector3.RIGHT.cross(_out()).normalized(), 0.085 + 0.16 * by)
	_new.transform = Transform3D(lean * _basis(), _hub + Vector3(-0.030 - 0.10 * by, 0, 0) - _out() * 0.05 * by)


## The hand on the rim's side of it does the work, in from outside the wheel; the other has the frame, or the fork.
func _work(p: Vector3, palm: Vector3) -> void:
	if wheel == "r":                              # (you face its left side: its back's at your right)
		r._hands(CareerHands.hold(0, "flat", _hub + Vector3(-0.075, 0.0, -0.30), Vector3(0.55, 0.55, 0.35), Vector3(0.8, -0.2, 0)), "flat", "steady",
			CareerHands.hold(1, "pinch", p, Vector3(0.55, 0.30, -0.75), palm), "pinch", "work")
	else:
		r._hands(CareerHands.hold(0, "pinch", p, Vector3(0.55, 0.30, 0.75), palm), "pinch", "work",
			CareerHands.hold(1, "flat", _hub + Vector3(-0.085, 0.10, 0.10), Vector3(0.55, 0.45, -0.45), Vector3(0.8, -0.2, 0)), "flat", "steady")


func words() -> Array:
	match step:
		"old": return [["pull", "Pull the broken spoke out"]]
		"new": return [["push", "Feed a new one through the hub"]]
		"key": return [["swing", "Tighten it"]]
	return []


func finish() -> void:
	damage().s["spin_" + wheel] = 0.0
	damage().fix("spoke_" + wheel)
