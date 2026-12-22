extends CareerFix
## A bent hanger, by hand, the bike on its back: hold of the derailleur and pull it out toward you. It gives
## a little at a time; let go when it creaks. Hang on too long and it snaps, and then there's no drive till
## Evan's sold you another. It's softer every time it's been bent back.

const GIVES := 0.40
const TOO_HARD := 0.78

var _out := -1.0                   # which way the chain side is (it's on its back: your left's its right)
var _bolt := Vector3.ZERO
var _reach := Vector3(0, 0.12, 0)  # from the bolt to where you've hold of it
var _piv: Node3D
var _lean := 0.0
var _strain := 0.0
var _still := 1.0
var _soft := 1.0


func begin() -> void:
	var b := r.world.bike
	var h := hub(false)
	_out = signf(r._in(b.global_transform * Vector3(1, 0, 0)).x - r._in(b.global_position).x)
	_bolt = h + Vector3(_out * 0.050, 0.012, 0.0)
	var m := part_at("mech", h, 0.34)
	if m.x < 1e6:
		_reach = Vector3(m.x - _bolt.x, maxf(m.y - _bolt.y, 0.05) + 0.035, m.z - _bolt.z)
	_piv = r.lift_out("mech", h, 0.34, _bolt, self)
	_soft = lerpf(1.0, 1.7, float(damage().s["hanger"])) * (1.0 + 0.6 * damage()._of("straight", "hanger"))
	step = "pull"
	_show()


func _show() -> void:
	var h := minf(float(damage().s["hanger"]), 0.95)
	_piv.rotation = Vector3(0, -_out * 0.10 * h, _out * (0.40 * h - 0.05 * _lean))


func place() -> Array:
	var k: Array = r.down_at(_bolt + Vector3.UP * 0.05, Vector3(_out, 0, 0), 0.58)
	return [k[0], k[1], k[2] + Vector3(0, 0, 0.10), _bolt + Vector3(0, 0.04, -0.02), 56.0, 0.0]


func where() -> Vector3:
	return _bolt


func tick(_on: bool, dt: float) -> void:
	if step == "gone":
		return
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
	var bent := float(d.s["hanger"])
	if _lean > GIVES:
		bent = maxf(bent - (_lean - GIVES) * 0.95 * dt, 0.0)
		d.s["hanger"] = bent
	_strain = clampf(_strain + (_lean - TOO_HARD) * dt * (4.6 * _soft if _lean > TOO_HARD else 1.2), 0.0, 1.0)
	r._creak(smoothstep(GIVES, 1.0, _lean) * 0.6 + _strain * 0.6)
	r._rumble_now(_strain * 0.5)
	_show()
	_hold_it()
	if _strain >= 1.0:
		_snap()
	elif bent <= 0.03:
		d.s["hanger"] = 0.0
		_lean = 0.0
		_show()
		r._creak(0.0)
		r._play("clunk", 1.3)
		done()


## Your right hand round it, the other on the wheel.
func _hold_it() -> void:
	var p := _bolt + _piv.basis * _reach
	var up := _piv.basis * Vector3.UP
	var a := 0.75
	var o := Vector3(0, sin(a), -cos(a))
	var t := hub(false) + o * (r._tyre_r - 0.012)
	var left := CareerHands.on_bar(0, "grip", t, Vector3(0, cos(a), sin(a)), Vector3(-_out, -0.2, 0) - o * 0.4, -o)
	var right := CareerHands.on_bar(1, "grip", p, up, Vector3(-_out, 0.15, -0.25), Vector3(0, 0, -1))
	if _out > 0.0:                                # (from its other side they change places)
		left = CareerHands.on_bar(0, "grip", p, up, Vector3(-_out, 0.15, -0.25), Vector3(0, 0, -1))
		right = CareerHands.on_bar(1, "grip", t, Vector3(0, cos(a), sin(a)), Vector3(-_out, -0.2, 0) - o * 0.4, -o)
	r._hands(left, "grip", "h_l", right, "grip", "h_r")


func _snap() -> void:
	step = "gone"
	r._creak(0.0)
	r._play("snap")
	r._rumble(1.0, 0.25)
	_piv.visible = false
	var d := damage()
	d.bend("hanger", 1.0)
	(d.s["straight"] as Dictionary).erase("hanger")      # (the next one's new)
	d._work_out(0.0)
	r.world.foot.note("It snapped. You can still coast. Evan sells hangers.", 6.0)
	await get_tree().create_timer(1.1).timeout
	if r.busy and r.fix == self:
		r.give_up()


func words() -> Array:
	return [] if step == "gone" else [["pull", "Ease off" if _strain > 0.12 else "Pull it back out, a bit at a time"]]


func finish() -> void:
	var d := damage()
	d.s["straight"]["hanger"] = d._of("straight", "hanger") + 1.0
	d.fix("hanger")


func away() -> void:
	damage()._work_out(0.0)
