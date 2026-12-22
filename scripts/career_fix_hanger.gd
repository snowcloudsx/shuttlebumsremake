extends CareerFix
## Your own bent hanger: the gauge on its bolt shows how far over it is, and you ease the derailleur back out
## by hand till it's straight. Force it and it snaps, and a new one has to be bolted on.

const NEW := 15                    # dollars, a new one
const STRAIGHT := 0.045

var _mech: Node3D
var _b := 0.0                      # how far over it is, 1 the worst
var _pull := 0.0
var _strain := 0.0


static func problems(d: BikeDamage) -> Array:
	var b := float(d.s["hanger"])
	if b >= 1.0:
		return [{"name": "Derailleur hanger", "what": "Snapped. The chain won't drive.", "cost": NEW, "for": "a hanger"}]
	if b < 0.08:
		return []
	return [{"name": "Derailleur hanger", "what": "Bent. The chain skips." if b >= BikeDamage.SKIP else "Bent a little.", "cost": 0}]


func begin() -> void:
	_b = float(damage().s["hanger"])
	var h := hub(false)
	var m := part_at("mech", h + Vector3(0.06, -0.07, 0.01), 0.14)
	_mech = lift_off("mech", h + Vector3(0.05, -0.06, 0.0), 0.16, Vector3(clampf(m.x if m.is_finite() else h.x + 0.05, h.x + 0.045, h.x + 0.095), h.y - 0.012, h.z + 0.004))
	step = "ease"
	if _b >= 1.0:
		_gone()


func _gone() -> void:
	_b = 1.0
	_pull = 0.0
	_strain = 0.0
	_mech.visible = false
	r._gauge.visible = false
	step = "bolt"


func place() -> Array:
	var h := hub(false)
	return [Vector3(h.x + 0.22, 0, h.z + 0.80), Vector3(0, 0, -1), h + Vector3(0.20, 0.20, 0.58), h + Vector3(0.05, -0.09, 0.06), 44.0, 0.40]


func where() -> Vector3:
	return hub(false)


func tick(_on: bool, dt: float) -> void:
	if step == "bolt":
		var bolt := _mech.position + Vector3(0.035, 0, 0)
		r._hands(r._on_tyre(0, 0.55), "grip", "steady_l", CareerHands.hold(1, "pinch", bolt, Vector3(-1, -0.1, -0.15), Basis(Vector3.RIGHT, 1.0 * r._h) * Vector3.DOWN), "pinch", "bolt")
		if through(r.swing(4.0)):
			r._play("clunk")
			_b = 0.0
			_mech.visible = true
			_show()
			done()
		return
	var turn: float = r._turn(dt)
	var want := clampf(turn + r._drag * 0.02, -1.0, 1.0) if absf(turn) > 0.05 or absf(r._drag) > 0.5 else 0.0
	r._drag = 0.0
	# (a key's either down or not: the pull builds while you hold it, so a tap is a gentle one)
	var rate := 0.75 if absf(want) > absf(_pull) and signf(want) == signf(_pull) or _pull == 0.0 else 3.0
	_pull = move_toward(_pull, want, dt * rate)
	var f := absf(_pull)
	if f > 0.40:
		_b = clampf(_b - signf(_pull) * (f - 0.40) * 0.42 * dt, -0.6, 1.2)
	_strain = clampf(_strain + (f - 0.72) * dt * (1.7 if f > 0.72 else 1.1), 0.0, 1.0)
	r._creak(smoothstep(0.38, 0.95, f) + _strain * 0.6)
	r._rumble_now(_strain * 0.5)
	_show()
	var p := _mech.transform * Vector3(0.0, -0.085, 0.02)
	r._hands(r._on_tyre(0, 0.55), "grip", "steady_l", CareerHands.on_bar(1, "grip", p, _mech.basis * Vector3(0, 1, 0.1), Vector3(-1, 0.05, -0.30), Vector3(0, 0, -1)), "grip", "mech")
	if _strain >= 1.0:
		r._play("snap")
		r._rumble(1.0, 0.25)
		r._creak(0.0)
		r.s["cost"] = mini(NEW, maxi(Career.instance.money, 0))
		r.s["for"] = "a hanger"
		spoiled = true
		go("bolt")
		_gone()
	elif f < 0.05 and absf(_b) < STRAIGHT:
		_b = 0.0
		_show()
		r._play("tink")
		done()


func _show() -> void:
	var a := -0.42 * _b - 0.05 * _pull
	_mech.rotation = Vector3(0, -0.16 * _b, a)
	r._gauge.visible = step == "ease" and r.busy
	r._gauge.position = _mech.position
	r._gauge.basis = Basis(Vector3.BACK, a)


func words() -> Array:
	if step == "bolt":
		return [["swing", "Bolt on a new one"]]
	return [["ease", "Let it go a moment" if _strain > 0.3 else "Ease it out" if _b > 0.0 else "Too far: ease it back"]]


func finish() -> void:
	if step == "bolt":                             # (a new one: how often the old one was bent back by hand goes with it)
		(damage().s["straight"] as Dictionary).erase("hanger")
	damage().fix("hanger")


func away() -> void:
	damage().s["hanger"] = 1.0 if step == "bolt" else clampf(absf(_b), 0.0, 0.95)
	damage()._work_out(0.0)
