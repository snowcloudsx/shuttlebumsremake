extends CareerFix
## Bent bars, back where they were: a length of steel pipe over the end that's down, and you lean on it.
## Lean till it starts to give and let go before it complains too much: too far and something in it cracks.
## Aluminum takes this once. Steel takes it as often as you like. Carbon doesn't bend.

const GIVES := 0.42                # how hard you lean before it moves
const TOO_HARD := 0.80

var _side := 1.0
var _from := 0.0
var _pipe: Node3D
var _lean := 0.0
var _strain := 0.0
var _hurt := false
var _still := 1.0


static func problems(d: BikeDamage) -> Array:
	var bent := d.bend_of("bar")
	if bent < 0.08 or d.is_broke("bar"):
		return []
	var p := {"name": "Handlebar", "what": "Bent. It pulls to one side.", "cost": 0}
	if not d.can_straighten("bar"):
		p["no"] = "Straightened once already. It needs a new one." if d._of("straight", "bar") >= 1.0 else "This one can't be bent back. It needs a new one."
	return [p]


func begin() -> void:
	_from = float(damage().s["bar"])
	_side = signf(_from)
	_pipe = Node3D.new()
	add_child(_pipe)
	var k := CareerKit.new()                      # (over the grip at its origin, out along +x)
	k.rod("in_paint", Color("#8b9092"), Vector3(-0.05, 0, 0), Vector3(0.52, 0, 0), 0.0205, 18)
	k.rod("in_paint", Color("#23262a"), Vector3(0.36, 0, 0), Vector3(0.53, 0, 0), 0.0225, 18)
	k.finish(_pipe, "Pipe", Transform3D.IDENTITY, 12.0)
	step = "lean"
	_put_pipe()


## Where that end of the bars is now, and which way it points.
func _put_pipe() -> void:
	var b: Variant = r.up()
	var g: Vector3 = b.rig["grip"]
	var way := absf(damage().droop) - 0.06 * _lean
	var c := Vector3(Bike.DROOP_X * _side, g.y, g.z)
	var t := Basis(Vector3.BACK, -way * _side)
	var end := c + t * (Vector3((float(b.rig["grip_half"]) + 0.02) * _side, g.y, g.z) - c)
	var x := t * Vector3(_side, 0, 0)
	var to: Transform3D = r._x().affine_inverse() * b.global_transform
	_pipe.transform = Transform3D(Basis(to.basis * x, to.basis * Vector3.UP.slide(x).normalized(), (to.basis * x).cross(to.basis * Vector3.UP.slide(x).normalized())), to * end)


func place() -> Array:
	var e := bar_end(_side)
	return [Vector3(e.x + _side * 0.34, 0, e.z - 0.52), Vector3(0, 0, 1), e + Vector3(_side * 0.30, 0.52, -0.66), e + Vector3(_side * 0.02, -0.06, 0.0), 62.0, 0.10]


func where() -> Vector3:
	return bar_end(_side)


func tick(_on: bool, dt: float) -> void:
	# (a key or the stick: it builds while you hold it there. The mouse: as far as you pull it, and it sags back)
	var want := maxf(r._lift(), 0.0)
	var pulled := maxf(r._my - r._lift() * dt * 4.2, 0.0)
	if want > 0.05:
		_lean = move_toward(_lean, want, dt * (0.62 if want > _lean else 3.0))
	elif pulled > 0.0:
		_lean = minf(_lean + pulled * 0.22, 1.0)
		_still = 0.0
	else:
		_still += dt
		_lean = move_toward(_lean, 0.0, dt * (0.4 if _still < 0.25 else 3.5))
	var d := damage()
	var bent := absf(float(d.s["bar"]))
	if _lean > GIVES:
		bent = maxf(bent - (_lean - GIVES) * 1.1 * dt, 0.0)
		d.s["bar"] = bent * _side
		d._work_out(0.0)
	_strain = clampf(_strain + (_lean - TOO_HARD) * dt * (4.2 if _lean > TOO_HARD else 1.2), 0.0, 1.0)
	r._creak(smoothstep(GIVES, 1.0, _lean) * 0.7 + _strain * 0.5)
	r._rumble_now(_strain * 0.5)
	if _strain >= 1.0 and not _hurt:
		_hurt = true
		spoiled = true
		r._play("snap", 1.3)
		r._rumble(1.0, 0.2)
		r.world.foot.note("Something in it gave.", 4.0)
	_put_pipe()
	var x := _pipe.basis.x
	var hands := []
	for i in 2:                                   # (you face it from the front: your right hand's toward its left end)
		var far := (i == 0) == (_side > 0.0)
		hands.append(CareerHands.on_bar(i, "grip", _pipe.position + x * (0.46 if far else 0.30), x, Vector3(0, 0.5, 1), Vector3.UP))
	r._hands(hands[0], "grip", "pipe_l", hands[1], "grip", "pipe_r")
	if bent <= 0.03:
		d.s["bar"] = 0.0
		r._play("clunk", 1.2)
		done()


func words() -> Array:
	return [["pull", "Ease off" if _strain > 0.15 else "Lean on the pipe"]]


func finish() -> void:
	var d := damage()
	d.straighten("bar")
	_crack()
	Career.event("part_fixed", {"part": "bar"})


## Leaned on too hard: it's cracked now, however straight it is.
func _crack() -> void:
	if _hurt and not damage().on("bar").get("mat", "") == CareerParts.STEEL:
		damage().s["crack"]["bar"] = maxf(damage()._of("crack", "bar"), 0.14)


func away() -> void:
	_crack()
	damage()._work_out(0.0)
