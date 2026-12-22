class_name BikeDamageCheck
extends Node
## Measures what each broken part does, against the same bike in one piece:
##   -- --pit --damage --damage-check <dir>
## On level road: rolling, braking, turning and pedalling, each fault by itself. Then a drop to the
## flat from higher and higher: what it breaks.

const FAULTS := [["fine", {}], ["flat rear", {"tire_r": "flat"}], ["flat front", {"tire_f": "flat"}], ["rear rim 0.5", {"rim_r": 0.5}],
	["bars 0.5", {"bar": 0.5}], ["hanger 0.6", {"hanger": 0.6}], ["pads gone", {"brake_f": 1.0, "brake_r": 1.0}], ["wrist 0.7", {"wrist": 0.7}]]

var world: CareerWorld
var _at := Vector3.ZERO
var _yaw := 0.0


static func wanted() -> bool:
	return OS.get_cmdline_user_args().has("--damage-check")


func _ready() -> void:
	_go.call_deferred()


func _press(a: String, k: float) -> void:
	if k > 0.0:
		Input.action_press(a, k)
	else:
		Input.action_release(a)


func _let_go() -> void:
	for a: String in ["throttle", "brake", "steer_left", "steer_right"]:
		Input.action_release(a)


func _start(v: float, up := 0.0) -> void:
	_let_go()
	var b := Basis(Vector3.UP, _yaw)
	world.main._place_bike(Transform3D(b, _at + Vector3.UP * (0.45 + up)), b * Vector3(0, 0, -v))
	for k in 40:
		await get_tree().physics_frame


func _mend(f: Dictionary) -> void:
	var d := world.bike.damage
	d.s.merge(BikeDamage.PARTS, true)
	for b: String in BikeDamage.BOOKS:
		(d.s[b] as Dictionary).clear()
	d.refit()
	d.hurt["wrist"] = 0.0
	for k: String in f:
		(d.hurt if k == "wrist" else d.s)[k] = f[k]
	d.said.clear()


func _ticks(n: int) -> void:
	for k in n:
		await get_tree().physics_frame


func _level_road() -> void:                    # the levellest 30 m of the street, up it
	var best := INF
	var t := world.terrain
	for z in range(-190, -20, 4):
		var worst := 0.0
		for d in range(0, 34, 2):
			worst = maxf(worst, absf(t.get_height(-191.0, z + d) - t.get_height(-191.0, z)))
		if worst < best:
			best = worst
			_at = Vector3(-191.0, t.get_height(-191.0, z), z)
	_yaw = PI
	print("DAMAGE road at z %.0f, level within %.2f m" % [_at.z, best])


func _go() -> void:
	await get_tree().create_timer(1.5).timeout
	while world.opening():
		await get_tree().create_timer(0.2).timeout
	_level_road()
	var bike := world.bike
	print("DAMAGE %-14s %8s %8s %8s %8s %8s %8s" % ["", "roll", "stop", "turn", "holds", "pedal", "drifts"])
	print("DAMAGE %-14s %8s %8s %8s %8s %8s %8s" % ["", "m/s left", "m", "deg/s", "m/s2", "m/s", "deg"])
	for f: Array in FAULTS:
		_mend(f[1])
		await _start(8.0)
		var h0 := _heading()
		await _ticks(260)
		var roll := bike.speed
		var drift := rad_to_deg(wrapf(_heading() - h0, -PI, PI))
		_mend(f[1])
		await _start(9.0)
		var p0 := bike.global_position
		_press("brake", 1.0)
		for k in 700:
			await get_tree().physics_frame
			if bike.speed < 0.4 or bike.is_crashed:
				break
		var stop := bike.global_position.distance_to(p0)
		var fell := bike.is_crashed
		_mend(f[1])
		await _start(8.0)
		_press("steer_right", 1.0)
		await _ticks(70)
		h0 = _heading()
		var side := 0.0
		var v0 := bike.linear_velocity
		for k in 90:
			await get_tree().physics_frame
			side += (bike.linear_velocity - v0).slide(bike.linear_velocity.normalized()).length()
			v0 = bike.linear_velocity
		var turn := absf(rad_to_deg(wrapf(_heading() - h0, -PI, PI))) / 0.75
		var fell2 := bike.is_crashed
		_mend(f[1])
		await _start(3.0)
		_press("throttle", 1.0)
		await _ticks(360)
		print("DAMAGE %-14s %8.2f %7.1f%s %7.0f%s %8.1f %8.1f %8.1f" % [f[0], roll, stop, "!" if fell else " ", turn, "!" if fell2 else " ", side / 0.75, bike.speed, drift])
	for h: float in [0.3, 0.8, 1.3, 1.8, 2.4, 3.2]:
		_mend({})
		await _start(6.0, h)
		await _ticks(180)
		print("DAMAGE flat drop from %.1f m: %s%s" % [h, bike.damage.said, " CRASHED" if bike.is_crashed else ""])
	print("DAMAGE DONE")
	await get_tree().create_timer(0.2).timeout
	OS.kill(OS.get_process_id())


func _heading() -> float:
	var f := -world.bike.global_basis.z
	return atan2(-f.x, -f.z)
