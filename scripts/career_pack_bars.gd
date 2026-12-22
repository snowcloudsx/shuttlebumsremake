extends "res://scripts/career_fix_bars.gd"
## Bent bars without a pipe: the end that's down against a tree, and you push from the other side. The same
## give, and the same crack if you're greedy, as with the pipe at the stand (career_fix_bars.gd).

var _rest := Transform3D()


## Up against it: where the bike goes and which way it points (CareerPackHands._lay_out).
func lean_on(tree: Dictionary, yaw: float) -> Array:
	var b := r.world.bike
	var side := signf(float(damage().s["bar"]))
	var g: Vector3 = b.rig["grip"]
	var end := Bike.DROOP_X + (float(b.rig["grip_half"]) + 0.055 - Bike.DROOP_X) * cos(damage().droop)
	return [(tree["at"] as Vector3) - Basis(Vector3.UP, yaw) * Vector3(side * (end + float(tree["r"])), 0, g.z), yaw]


func begin() -> void:
	_from = float(damage().s["bar"])
	_side = signf(_from)
	_rest = r.world.bike.global_transform
	step = "lean"


func place() -> Array:
	var e := bar_end(_side)
	var n := bar_end(-_side)
	return [Vector3(n.x - _side * 0.36, 0, n.z + 0.24), Vector3(_side, 0, -0.10), Vector3(n.x - _side * 0.12, e.y + 0.52, n.z + 0.46), e + Vector3(-_side * 0.14, -0.06, 0), 62.0, 0.0]


func tick(_on: bool, dt: float) -> void:
	# (as with the pipe, but away from you)
	var want := maxf(-r._lift(), 0.0)
	var pushed := maxf(-(r._my - r._lift() * dt * 4.2), 0.0)
	if want > 0.05:
		_lean = move_toward(_lean, want, dt * (0.62 if want > _lean else 3.0))
	elif pushed > 0.0:
		_lean = minf(_lean + pushed * 0.22, 1.0)
		_still = 0.0
	else:
		_still += dt
		_lean = move_toward(_lean, 0.0, dt * (0.4 if _still < 0.25 else 3.5))
	var d := damage()
	var bent := absf(float(d.s["bar"]))
	if _lean > GIVES:
		bent = maxf(bent - (_lean - GIVES) * 1.0 * dt, 0.0)
		d.s["bar"] = bent * _side
		d._work_out(0.0)
	_strain = clampf(_strain + (_lean - TOO_HARD) * dt * (4.2 if _lean > TOO_HARD else 1.2), 0.0, 1.0)
	r._creak(smoothstep(GIVES, 1.0, _lean) * 0.7 + _strain * 0.5)
	r._rumble_now(_strain * 0.5)
	if _strain >= 1.0 and not _hurt:
		_hurt = true
		r._play("snap", 1.3)
		r._rumble(1.0, 0.2)
		r.world.foot.note("Something in it gave.", 4.0)
	# the bike goes over toward the tree with you
	var b := r.world.bike
	var foot := _rest.origin - Vector3.UP * r.world.foot._stand_y
	var tip := Basis((_rest.basis.z).normalized(), -_side * 0.030 * _lean)
	b.global_transform = Transform3D(tip * _rest.basis, foot + tip * (_rest.origin - foot))
	_hold_it()
	if bent <= 0.03:
		d.s["bar"] = 0.0
		r._creak(0.0)
		r._play("clunk", 1.2)
		done()


## One hand on the near grip, the other on the saddle.
func _hold_it() -> void:
	var b := r.world.bike
	var n := bar_end(-_side)
	var s := r._in(b.global_transform * ((b.rig["saddle"] as Vector3) + Vector3(-_side * 0.03, 0.02, -0.05)))
	var i := 0 if _side > 0.0 else 1               # (the front's on that hand's side)
	var h := [null, null]
	h[i] = CareerHands.on_bar(i, "grip", n, Vector3(_side, 0, 0), Vector3(_side * 0.45, -0.45, -0.75), Vector3.DOWN)
	h[1 - i] = CareerHands.hold(1 - i, "flat", s, Vector3(_side, -0.25, -0.2), Vector3.DOWN)
	r._hands(h[0], "grip" if i == 0 else "flat", "b_l", h[1], "grip" if i == 1 else "flat", "b_r")


func words() -> Array:
	return [["push", "Ease off" if _strain > 0.15 else "Push it into the tree"]]
