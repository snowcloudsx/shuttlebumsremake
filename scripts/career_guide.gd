class_name CareerGuide
extends CareerBuddy
## Nora on her bike (chapter 2, beat 5): she knows the old way in and you don't. She rides it a
## little ahead of you and never too fast, and looks back before the corners that matter. Lose her
## and she stops at the next stump, one foot up on it, till you're there. Where the wall's in the way
## she gets off and lifts the bike over at the missing stone.

const AHEAD := 6.0                 # m she likes to be in front
const GONE := 17.0                 # m behind her: you've lost her
const BACK := 7.5                  # ... and this close you're with her again
const PACE := 3.6                  # ... and what she rides at with you near, whatever you do
const CRUISE := 5.4                # m/s at most
const UPHILL := 3.1                # m/s up the steep bits
const EVERY := 38.0                # m between the stumps she can stop at
const STUMP_OFF := 0.47            # m left of the line
const STUMP_H := 0.30
const WALL_FROM := 1.7             # m short of the wall she stops
const WALL_TO := 1.5               # m past it she puts the bike down

var stage := ""                    # "" riding or waiting, "over" carrying it over the wall
var waiting := false               # you're lost: she's stopped (or stopping) at a stump
var waits := 0                     # how often she's had to (tests)
var over := false                  # she's over the wall
var _stumps: Array = []            # [m along the way, top (world)]
var _corners := PackedFloat32Array()
var _wall_s := -1.0
var _wait_at := 0.0
var _made: Node3D
var _lift_from := Vector3.ZERO
var _lift_t := 0.0


static func make(w: CareerWorld, person: CareerPerson, look: Dictionary, bike_id: String, frame: String) -> CareerGuide:
	var g := CareerGuide.new()
	g.name = "Nora on her bike"
	dress(g, w, person, look, bike_id, frame)
	return g


## Waiting at the start of the old way for you to come.
func wait_at_wall() -> void:
	over = false
	ride_with("old", 1.0, AHEAD)
	_find_places()


func _find_places() -> void:
	_corners = PackedFloat32Array()
	var last := -99.0
	var s := 4.0
	while s < _len[-1] - 8.0:
		var turn := absf(_dir(s - 3.0).signed_angle_to(_dir(s + 5.0), Vector3.UP))
		if turn > deg_to_rad(24.0) and s - last > 14.0:
			_corners.append(s)
			last = s
		s += 1.0
	var wall := Vector2(CareerMap.OLD_WALL[0], CareerMap.OLD_WALL[1])
	var bd := INF
	for i in _pts.size():
		var d := Vector2(_pts[i].x, _pts[i].z).distance_squared_to(wall)
		if d < bd:
			bd = d
			_wall_s = _len[i]
	_place_stumps()


## Stumps beside the line, a foot's height: old ones, cut when the line was.
func _place_stumps() -> void:
	if _made:
		_made.queue_free()
	_made = Node3D.new()
	world.add_child(_made)
	_stumps = []
	var at := _wall_s + 24.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 408
	while at < _len[-1] - 14.0:
		var on := at > CareerMap.OLD_LOG[0] - 6.0 and at < CareerMap.OLD_LOG[1] + 6.0
		if not on:
			var f := _dir(at)
			var p := _on(at) - Vector3(-f.z, 0, f.x) * STUMP_OFF + f * 0.02
			p.y = world.terrain.get_height(p.x, p.z)
			var k := CareerKit.new()                 # (each its own, so each fades with its own distance)
			var spin := Basis(Vector3.UP, rng.randf() * TAU)
			k.rod("in_wood", Color("#5c4d3e"), Vector3(0, -0.25, 0), Vector3(0.01, STUMP_H, 0), 0.19, 12, 0.155)
			k.rod("in_wood", Color("#8d7a60"), Vector3(0.01, STUMP_H, 0), Vector3(0.01, STUMP_H + 0.006, 0), 0.145, 12)
			for i in 4:                              # its roots
				var r := Basis(Vector3.UP, i * PI / 2 + rng.randf_range(-0.4, 0.4)) * Vector3.RIGHT
				k.rod("in_wood", Color("#544638"), r * 0.10 + Vector3(0, 0.12, 0), r * rng.randf_range(0.27, 0.36) + Vector3(0, -0.06, 0), 0.055, 7, 0.025)
			k.bar("in_wood", Color("#57652f"), Vector3(-0.10, STUMP_H - 0.07, 0.07), Vector3(0.10, 0.12, 0.12), Basis(Vector3.UP, 0.6))      # moss
			var one := Node3D.new()
			one.transform = Transform3D(spin, p)
			_made.add_child(one)
			k.finish(one, "Stump", Transform3D.IDENTITY, 110.0)
			_stumps.append([at, p + Vector3(0.01, STUMP_H + 0.006, 0)])
		at += EVERY + rng.randf_range(-6.0, 6.0)


func _with_you(dt: float) -> float:
	var me := world.where()
	_you = _nearest(me)
	var v := world.foot.walker.velocity if world.foot.active else world.bike.linear_velocity
	_pv = lerpf(_pv, maxf(Vector3(v.x, 0, v.z).dot(_dir(_len[_you])), 0.0), 1.0 - exp(-2.5 * dt))
	_lat = 0.0
	var gap := _s - _len[_you]
	var far := _x.origin.distance_to(me)
	if not waiting and (gap > GONE or far > GONE + 6.0) and over:
		waiting = true
		waits += 1
		_wait_at = _len[-1]
		for st: Array in _stumps:                    # the next one she can still stop at
			if float(st[0]) > _s + 4.0 + speed * speed * 0.5:
				_wait_at = float(st[0])
				break
	elif waiting and gap < BACK and far < BACK + 2.0:
		waiting = false
	if waiting:
		return clampf((_wait_at - _s) * 0.7, 0.9, 3.4) if _s < _wait_at - 0.04 else 0.0     # (on to the next stump: _room stops her there)
	# round the corners no faster than the leaves will hold
	var bend := absf(_dir(_s + 1.0).signed_angle_to(_dir(_s + 5.0), Vector3.UP)) / 4.0
	var top := minf(CRUISE, sqrt(3.6 / maxf(bend, 0.02)))
	# up a climb she's no quicker than you can be
	var up := (_on(minf(_s + 5.0, _len[-1])).y - _on(maxf(_s - 1.0, 0.0)).y) / 6.0
	top = minf(top, lerpf(CRUISE, UPHILL, smoothstep(0.04, 0.13, up)))
	# she sets the pace: hang back and she only eases off
	var pace := lerpf(minf(PACE, top), 1.2, smoothstep(8.0, 13.0, gap)) if over else 0.0
	return clampf(maxf(_pv + (AHEAD - gap) * 0.45, pace), 0.0, top)


func _room() -> float:
	var left := _len[-1] - _s
	if not over:
		left = minf(left, _wall_s - WALL_FROM - _s)
	if waiting:
		left = minf(left, _wait_at - _s)
	return maxf(left, 0.0)


func _glancing() -> bool:
	for c in _corners:
		if _s > c - 7.0 and _s < c - 1.5:
			return true
	return false


func _foot_spot() -> Vector3:
	for st: Array in _stumps:
		if absf(float(st[0]) - _s) < 0.45:
			return (st[1] as Vector3) + Vector3(0, 0.11, 0)
	return super()


# ------------------------------------------------------------------ every frame

func _process(dt: float) -> void:
	if not here:
		return
	if stage == "over":
		_carry(minf(dt, 0.1))
		return
	super(dt)
	if waiting and riding:                         # no further than the stump, however she came to it
		speed = minf(speed, sqrt(2.0 * 1.5 * maxf(_wait_at - _s, 0.0)))
	if job == "old" and not over and riding and speed < 0.05 and _s > _wall_s - WALL_FROM - 0.3 and world.where().distance_to(_x.origin) < 14.0:
		_lift()


## Off it, and over the wall with it: she walks, the bike goes where her hands do.
func _lift() -> void:
	stage = "over"
	_lift_t = 0.0
	riding = false
	_park()
	_lift_from = _x.origin
	man.show_person(true)
	man.put(Transform3D(Basis(Vector3.UP, _yaw), _beside()), "stand")
	var plain := func(x: float, z: float) -> float: return world.terrain.get_height(x, z)
	man.ground = func(x: float, z: float) -> float:
		# what's left of the wall there: she steps up on it and down
		var d := Vector2(x - CareerMap.OLD_WALL[0], z - CareerMap.OLD_WALL[1]).length()
		return float(plain.call(x, z)) + 0.24 * (1.0 - smoothstep(0.25, 0.62, d))


func _carry(dt: float) -> void:
	_lift_t += dt
	var f := _dir(_wall_s)
	var to := _on(_wall_s) + f * WALL_TO
	var up := float(_rig["r"]) + float(_rig["down"])
	var a := smoothstep(0.35, 1.0, _lift_t)              # up off the ground
	if _lift_t > 1.0 and man.going.is_empty() and _lift_t < 90.0:
		man.speed = 0.85
		var b := to - Vector3(-f.z, 0, f.x) * 0.58
		_lift_t = 100.0
		man.walk_to([b], func() -> void: _lift_t = 200.0)
	var down := smoothstep(200.1, 200.9, _lift_t)
	# the bike beside her, her side of it steady, higher over the stones
	var along := (man.global_position - _lift_from).dot(f) if _lift_t >= 100.0 else 0.0
	var p := _lift_from + f * along
	if _lift_t >= 200.0:
		p = to
	var ground := world.terrain.get_height(p.x, p.z)
	var wall := 1.0 - smoothstep(0.5, 1.5, absf(along - WALL_FROM))
	var high := (0.20 + 0.42 * wall) * a * (1.0 - down)
	_yaw = lerp_angle(_yaw, atan2(-f.x, -f.z), 1.0 - exp(-4.0 * dt))
	var lean := lerpf(LEAN, -0.10, a * (1.0 - down))
	var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, 0.12 * wall * a) * Basis(Vector3.BACK, lean)
	_x = Transform3D(b, Vector3(p.x, ground, p.z) + b.y * up + Vector3.UP * high)
	_put_bike()
	# one hand on the bar, the other on the top tube by the seat
	man.holds = [null, [_x * Vector3(-0.02, 0.36, 0.12), _x.basis.z]] if a > 0.02 else []
	if a > 0.02:
		man.holds[0] = [_x * Vector3(-0.20, 0.61, -0.40), _x.basis.x]
	if man.going.is_empty():
		man.rotation.y = lerp_angle(man.rotation.y, _yaw - 0.55, 1.0 - exp(-6.0 * dt))
	if _lift_t > 201.3:
		man.holds = []
		man.speed = 1.35
		man.show_person(false)
		stage = ""
		over = true
		riding = true
		speed = 0.0
		_dab = 1.0
		_s = _wall_s + WALL_TO
		_y = _ground(_spot(), f)[0]
		_show()
		(world.cast as CareerCast).say("nora", "over_wall")


func gone() -> void:
	stage = ""
	waiting = false
	man.holds = []
	man.show_person(false)
	super()
