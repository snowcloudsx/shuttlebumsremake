class_name CareerBuddy
extends Node3D
## Lucas on his bike (career mode): he rides with you instead of turning up where you're going.
## CareerPeople gives him a job; he keeps to that job's way (the road, the woods road, the climb out,
## the rim), a bike length or two ahead, slows and waits for you with a foot down, or drops into a
## line ahead of you, off its lips on the flight their landings are built for. At the end he gets off
## and is CareerPeople's `lucas` on foot again; his bike stays where he left it.
##
## No physics: a place along a way, a speed, and the ground's height under both wheels. The body is
## the game's own Rider, posed from here (pedalling, crouching, a foot down).

const BIKE := "dirt_jumper"
const TOP := 12.0                  # m/s flat out
const SPEEDUP := 3.2               # m/s2
const BRAKE := 4.5
const JERK := 6.0                  # m/s3: how fast his pedalling / braking comes on
const LEAN := deg_to_rad(9.0)      # parked
const LOST := 60.0                 # m: further from you than this, and out of sight, he's put back near you

class Body extends Rider:
	var look := {}

	func _ready() -> void:
		for n in ["torso", "head", "ua_l", "fa_l", "hand_l", "th_l", "sh_l", "ua_r", "fa_r", "hand_r", "th_r", "sh_r"]:
			_add(n, MeshInstance3D.new(), RiderSkin.mat("shirt"))
		skin = RiderSkin.for_other_rider(look)
		var mats_own := skin.own_mats
		GarageLook.apply_rider_to(look, func(key: String) -> Material: return mats_own.get(key), false)
		add_child(skin)
		update_pose()
		_process(0.0)

	## His own clothes when he comes off (a stranger knocked down), not yours.
	func make_ragdoll_skin(bodies: Dictionary) -> RiderSkin:
		var rs := RiderSkin.for_other_rider(look)
		GarageLook.apply_rider_to(look, func(key: String) -> Material: return rs.own_mats.get(key), false)
		rs.follow_bodies(bodies, seg)
		return rs

var world: CareerWorld
var man: CareerPerson              # him on foot
var job := ""
var riding := false                # on the bike (else he's on foot, or not about)
var here := false                  # the bike's in the world
var done := false                  # the job's way is ridden to its end
var speed := 0.0

var _rig: Dictionary
var _bike: RemoteRider
var _body: Body
var _rest: Array[Transform3D] = []
var _pts := PackedVector3Array()   # the way (heights unused), a point about every metre
var _half := PackedFloat32Array()  # how far off its middle he may ride
var _len := PackedFloat32Array()
var _ls := PackedFloat32Array()    # where along the jump line each point is (a run)
var _speeds: Array = []            # a run: [[m along the line, m/s], ...]
var _lips: Array = []              # a run: [{s, v, a}, ...]
var _run := false                  # by himself, at his own speeds (else with you)
var _then := Callable()
var _lead := 3.0
var _s := 0.0
var _you := 0                      # the way's point nearest you
var _lat := 0.0
var _side := 1.0
var _wait := 0.0                   # s before he sets off
var _air := false
var _y := 0.0
var _vy := 0.0
var _x := Transform3D()            # the bike's middle (hub height, topped out)
var _yaw := 0.0
var _pitch := 0.0
var _roll := 0.0
var _spin := 0.0
var _crank := 0.0
var _steer := 0.0
var _dab := 1.0
var _pedal := 0.0
var _squat := 0.0
var _t := 0.0
var _acc := 0.0                    # m/s2 now
var _want_f := 0.0                 # the pace he's after, eased
var _pv := 0.0                     # your pace along the way, eased
var _lat_v := 0.0                  # m/s across the way
var _side_t := 0.0                 # s you've been on his side of the way


static func create(w: CareerWorld, person: CareerPerson, look: Dictionary) -> CareerBuddy:
	var b := CareerBuddy.new()
	b.name = "Lucas on his bike"
	return dress(b, w, person, look, BIKE, "#c98a2b")


## Anybody on a bike: `b` (new) gets the bike and the body in `look`.
static func dress(b: CareerBuddy, w: CareerWorld, person: CareerPerson, look: Dictionary, bike_id: String, frame: String) -> CareerBuddy:
	b.world = w
	b.man = person
	var i := BikeCatalog.index_of(bike_id)
	b._rig = BikeCatalog.at(i)
	var full := GarageLook.DEFAULT.duplicate()
	full.merge(look, true)
	full.merge({"bike": bike_id, "frame_on": true, "frame": frame, "p_grips": "#1a1b1c"}, true)
	b._bike = RemoteRider.new()
	b._bike.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	b.add_child(b._bike)
	b._bike._build_bike(i)
	Bike.paint_tree(b._bike._bike, full, b._bike._paint)
	b._bike._paint_far_tyres(full)
	for p in b._bike._parts:
		b._rest.append(p.transform)
	b._body = Body.new()
	b._body.look = full
	b._body.rig = b._rig
	b._body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	b.add_child(b._body)
	b._show()
	return b


func _show() -> void:
	_bike.visible = here
	_body.visible = here and riding


## Gone from the world (home, or another day).
func gone() -> void:
	job = ""
	riding = false
	here = false
	done = false
	speed = 0.0
	_show()


func where() -> Vector3:
	return _x.origin if riding or not man.visible else man.global_position


# ------------------------------------------------------------------ the ways

static func _road(from_z: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var g := Vector2(CareerMap.WOODS[0][0], CareerMap.WOODS[0][1])
	for p in CareerMap.line(CareerMap.ROAD):
		if p.z >= from_z:
			out.append(p)
		if Vector2(p.x, p.z).distance_to(g) < 1.5:
			break
	return out


static func _back(a: PackedVector3Array) -> PackedVector3Array:
	var b := a.duplicate()
	b.reverse()
	return b


## The way of a job: [[points, half its width], ...].
func _way(id: String) -> Array:
	var woods := [CareerMap.line(CareerMap.WOODS), 1.15]
	var climb := [CareerMap.line(CareerLand.CLIMB), 0.45]
	match id:
		"in": return [[_road(70.0), 2.4], woods]
		"in3", "in4": return [woods]
		"out": return [climb, [_back(woods[0]), 1.15]]
		"gate":                                # from the shop, up the street and out to the farm gate
			var road := _road(-150.0)
			var g := Vector2(CareerMap.GATE[0], CareerMap.GATE[1])
			for p: Vector3 in woods[0]:
				if p.x > g.x - 7.0:
					break
				road.append(p)
			return [[road, 2.4]]
		"home":                                # out of the Pit, down the woods road and off up the street
			var road := _road(-60.0)
			return [climb, [_back(woods[0]), 1.15], [_back(road), 2.2]]
		"old": return [[CareerMap.line(CareerMap.OLD_WAY), 0.12]]
		"old_out": return [[_back(CareerMap.line(CareerMap.OLD_WAY)), 0.12]]
		"nine": return [climb, [CareerMap.line(CareerLand.rim()), 0.45]]
	return []


# ------------------------------------------------------------------ giving him something to do

## Ride with you along a job's way. `from`: m along it where he's waiting if he isn't here yet
## (-1: just ahead of you).
func ride_with(id: String, from: float, lead: float) -> void:
	job = id
	done = false
	_run = false
	_speeds = []
	_lips = []
	_lead = lead
	_then = Callable()
	_lay(_way(id), PackedFloat32Array())
	_you = _nearest(world.where())
	if not here:
		_s = from if from >= 0.0 else clampf(_len[_you] + lead, 0.0, _len[-1])
		_set_down()
	_mount()


## Ride a line by himself: `at` s -> Vector2 on the map, from s0 to s1; `speeds` [[s, m/s], ...];
## `lips` where he leaves the ground. Then `then`.
func ride_line(id: String, at: Callable, s0: float, s1: float, speeds: Array, lips: Array, wait: float, then: Callable) -> void:
	job = id
	done = false
	_run = true
	_speeds = speeds
	_lips = lips
	_then = then
	_wait = wait
	var pts := PackedVector3Array()
	var ls := PackedFloat32Array()
	var s := s0
	while s <= s1:
		var p: Vector2 = at.call(s)
		if is_inf(p.x):                        # (the way's own end)
			break
		pts.append(Vector3(p.x, 0, p.y))
		ls.append(s)
		s += 1.0
	_lay([[pts, 0.0]], ls)
	if not here:
		_s = 0.0
		_set_down()
	_mount()


## The way laid out, from where he is if he's about.
func _lay(parts: Array, ls: PackedFloat32Array) -> void:
	var pts := PackedVector3Array()
	var half := PackedFloat32Array()
	for part: Array in parts:
		for p: Vector3 in part[0]:
			if pts.is_empty() or Vector2(p.x - pts[-1].x, p.z - pts[-1].z).length() > 0.4:
				pts.append(p)
				half.append(part[1])
			elif not ls.is_empty():
				ls.remove_at(pts.size())
	if here:                                  # join it from where the bike is, bending onto it
		var me := _x.origin
		var k := 0
		for i in pts.size():
			if Vector2(pts[i].x - me.x, pts[i].z - me.z).length_squared() < Vector2(pts[k].x - me.x, pts[k].z - me.z).length_squared():
				k = i
		var gap := Vector2(pts[k].x - me.x, pts[k].z - me.z).length()
		k = mini(k + int(clampf(gap * 0.8, 3.0, 14.0)), pts.size() - 1)
		var f := Basis(Vector3.UP, _yaw) * Vector3.FORWARD
		var on := (pts[mini(k + 2, pts.size() - 1)] - pts[k]).normalized()
		var to := pts[k]
		var d := maxf(Vector2(to.x - me.x, to.z - me.z).length(), 0.5)
		var c := Curve3D.new()
		c.bake_interval = 1.0
		c.add_point(Vector3(me.x, 0, me.z), Vector3.ZERO, f * d * 0.4)
		c.add_point(Vector3(to.x, 0, to.z), -Vector3(on.x, 0, on.z) * d * 0.4)
		var head := c.get_baked_points()
		if head.size() > 1:
			head.remove_at(head.size() - 1)
		var hh := PackedFloat32Array()
		var hl := PackedFloat32Array()
		for i in head.size():
			hh.append(0.0)
			hl.append((ls[k] if not ls.is_empty() else 0.0) - float(head.size() - i))
		head.append_array(pts.slice(k))
		hh.append_array(half.slice(k))
		pts = head
		half = hh
		if not ls.is_empty():
			hl.append_array(ls.slice(k))
			ls = hl
		_s = 0.0
		_lat = 0.0
	if ls.is_empty() and pts.size() > 3:      # (riding with you: round the way's corners off)
		var sm := _smooth(pts, half)
		pts = sm[0]
		half = sm[1]
	_pts = pts
	_half = half
	_ls = ls
	_len = PackedFloat32Array()
	var l := 0.0
	for i in _pts.size():
		if i > 0:
			l += Vector2(_pts[i].x - _pts[i - 1].x, _pts[i].z - _pts[i - 1].z).length()
		_len.append(l)
	if here:
		_you = _nearest(world.where())


## The way with its corners rounded (corner cutting, the ends kept), then a point every half
## metre, so where he points turns smoothly instead of in steps at each point of the map's line.
static func _smooth(pts: PackedVector3Array, half: PackedFloat32Array) -> Array:
	var p := pts
	var h := half
	for it in 3:
		var np := PackedVector3Array([p[0]])
		var nh := PackedFloat32Array([h[0]])
		for i in p.size() - 1:
			var hm := minf(h[i], h[i + 1])
			np.append(p[i].lerp(p[i + 1], 0.25))
			np.append(p[i].lerp(p[i + 1], 0.75))
			nh.append(hm)
			nh.append(hm)
		np.append(p[-1])
		nh.append(h[-1])
		p = np
		h = nh
	var out := PackedVector3Array([p[0]])
	var oh := PackedFloat32Array([h[0]])
	var carry := 0.0
	for i in range(1, p.size()):
		var a := p[i - 1]
		var seg := Vector2(p[i].x - a.x, p[i].z - a.z).length()
		var at := 0.5 - carry
		while at <= seg:
			out.append(a.lerp(p[i], at / seg))
			oh.append(h[i])
			at += 0.5
		carry = seg - (at - 0.5)
	if Vector2(out[-1].x - p[-1].x, out[-1].z - p[-1].z).length() > 0.05:
		out.append(p[-1])
		oh.append(h[-1])
	return [out, oh]


## Into the world, standing with a foot down at _s.
func _set_down() -> void:
	here = true
	riding = true
	speed = 0.0
	_air = false
	_dab = 1.0
	_lat = clampf(1.0, 0.0, _half[_at(_s)]) if not _run else 0.0
	man.show_person(false)
	var f := _dir(_s)
	_yaw = atan2(-f.x, -f.z)
	_pitch = 0.0
	_roll = 0.0
	_y = _ground(_spot(), f)[0]
	_show()


## Standing by his bike at `spot` (no ride: a story picked up here).
func stand_at(spot: Transform3D, bike_at: Vector3) -> void:
	here = true
	riding = false
	done = true
	speed = 0.0
	_air = false
	_x.origin = bike_at
	_yaw = spot.basis.get_euler().y + 0.9
	_park()
	man.show_person(true)
	man.put(spot, "stand")


# ------------------------------------------------------------------ on and off it

func _mount() -> void:
	if riding:
		return
	if not here or not man.visible:
		riding = true
		_show()
		return
	man.pose = "stand"
	man.hold = ""
	man.speed = 2.1
	var by := _beside()
	var get_on := func() -> void:
		man.speed = 1.35
		man.show_person(false)
		riding = true
		speed = 0.0
		_dab = 1.0
		_show()
	if man.global_position.distance_to(by) > 25.0:
		get_on.call()
	else:
		man.walk_to([by], get_on)


## The ground on the left of the bike, where he gets on and off.
func _beside() -> Vector3:
	var r := Basis(Vector3.UP, _yaw) * Vector3.RIGHT
	var p := _x.origin - r * 0.55
	p.y = world.terrain.get_height(p.x, p.z)
	return p


func _park() -> void:
	var f := Basis(Vector3.UP, _yaw) * Vector3.FORWARD
	var g := _ground(_x.origin, f)
	_y = g[0]
	_pitch = g[1]
	_roll = LEAN
	_steer = 0.35
	_place()
	_show()


## Off the bike where it's stopped, and over to `spot` on foot.
func get_off(spot: Transform3D, pose: String, hold: String, there: Callable) -> void:
	riding = false
	_park()
	var by := _beside()
	man.show_person(true)
	man.put(Transform3D(Basis(Vector3.UP, _yaw), by), "stand")
	man.hold = ""
	man.speed = 1.6
	man.walk_to([spot.origin], func() -> void:
		man.rotation.y = spot.basis.get_euler().y
		man.speed = 1.35
		man.pose = pose
		man.hold = hold
		if there.is_valid():
			there.call())


## Pushing it: he walks these points (heights unused) with the bike on his right, one hand on the
## bar and one on the saddle. `then` when he's there. Call _pushing() every frame while he does.
func push(points: PackedVector3Array, pace: float, then: Callable) -> void:
	riding = false
	_air = false
	_park()
	man.show_person(true)
	man.put(Transform3D(Basis(Vector3.UP, _yaw), _beside()), "stand")
	man.speed = pace
	man.walk_to(Array(points), func() -> void:
		man.holds = []
		man.speed = 1.35
		then.call())
	_push_at = man.global_position


func _pushing(dt: float) -> void:
	var fwd := -man.global_basis.z
	var right := man.global_basis.x
	var went := (man.global_position - _push_at).dot(fwd)
	_push_at = man.global_position
	speed = clampf(went / maxf(dt, 0.001), 0.0, 3.0)
	_yaw = lerp_angle(_yaw, man.rotation.y, 1.0 - exp(-6.0 * dt))
	var f := Basis(Vector3.UP, _yaw) * Vector3.FORWARD
	var p := man.global_position + right * 0.56 + f * 0.30
	var g := _ground(p, f)
	_y = g[0]
	_pitch = lerpf(_pitch, g[1], 1.0 - exp(-14.0 * dt))
	_roll = lerpf(_roll, 0.05, 1.0 - exp(-6.0 * dt))
	_steer = 0.0
	_spin = wrapf(_spin - went / float(_rig["r"]), -TAU, TAU)
	var up := float(_rig["r"]) + float(_rig["down"])
	var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.BACK, _roll)
	_x = Transform3D(b, Vector3(p.x, _y, p.z) + b.y * up)
	_put_bike()
	man.holds = [[_x * Vector3(-0.33, 0.62, -0.40), _x.basis.x], [_x * Vector3(-0.02, 0.47, 0.28), _x.basis.z]]


var _push_at := Vector3.ZERO


# ------------------------------------------------------------------ along the way

func _at(s: float) -> int:
	return clampi(_len.bsearch(s) - 1, 0, maxi(_len.size() - 2, 0))


func _on(s: float) -> Vector3:
	var i := _at(s)
	var u := clampf((s - _len[i]) / maxf(_len[i + 1] - _len[i], 0.01), 0.0, 1.0)
	return _pts[i].lerp(_pts[i + 1], u)


func _dir(s: float) -> Vector3:
	var d := _on(minf(s + 1.6, _len[-1])) - _on(maxf(s - 1.6, 0.0))
	d.y = 0.0
	return d.normalized() if d.length() > 0.01 else Vector3.FORWARD


## Is he looking back at you now, riding?
func _glancing() -> bool:
	return fmod(_t, 7.0) < 1.3


## Where the foot he puts down goes (its ankle, world).
func _foot_spot() -> Vector3:
	var at := _x * Vector3(-0.27, 0, 0.02)
	at.y = world.terrain.get_height(at.x, at.z) + 0.11
	return at


func _spot() -> Vector3:
	var f := _dir(_s)
	return _on(_s) + Vector3(-f.z, 0, f.x) * _lat


## [the ground under both wheels' middle, its slope along f (rad, + up)].
## The ground there, and the log across the old way.
func _high(x: float, z: float) -> float:
	return world.terrain.get_height(x, z) + CareerLand.log_top(x, z)


func _ground(p: Vector3, f: Vector3) -> Array:
	var a := _high(p.x + f.x * 0.52, p.z + f.z * 0.52)
	var b := _high(p.x - f.x * 0.52, p.z - f.z * 0.52)
	return [(a + b) * 0.5, atan2(a - b, 1.04)]


## The way's point nearest p: near the last one first, then anywhere.
func _nearest(p: Vector3) -> int:
	var best := 0
	var bd := INF
	for pass_i in 2:
		var lo := maxi(_you - 40, 0) if pass_i == 0 else 0
		var hi := mini(_you + 40, _pts.size() - 1) if pass_i == 0 else _pts.size() - 1
		for k in range(lo, hi + 1):
			var d := Vector2(_pts[k].x - p.x, _pts[k].z - p.z).length_squared()
			if d < bd:
				bd = d
				best = k
		if bd < 900.0:
			break
	return best


func _speed_at(ls: float) -> float:
	for i in range(1, _speeds.size()):
		if ls <= float(_speeds[i][0]):
			var u := clampf((ls - float(_speeds[i - 1][0])) / maxf(float(_speeds[i][0]) - float(_speeds[i - 1][0]), 0.1), 0.0, 1.0)
			return lerpf(float(_speeds[i - 1][1]), float(_speeds[i][1]), u)
	return float(_speeds[-1][1]) if not _speeds.is_empty() else 5.0


## How fast he'd like to go, riding with you, and which side of the way he keeps to.
func _with_you(dt: float) -> float:
	var me := world.where()
	_you = _nearest(me)
	var v := world.foot.walker.velocity if world.foot.active else world.bike.linear_velocity
	var f := _dir(_len[_you])
	_pv = lerpf(_pv, maxf(Vector3(v.x, 0, v.z).dot(f), 0.0), 1.0 - exp(-2.5 * dt))
	var pv := _pv
	var ds := _len[_you] + _lead - _s
	# lost each other (you were put somewhere else): back near you, where you can't see it happen
	if absf(ds) > LOST and not _seen():
		_s = clampf(_len[_you] + (_lead + 8.0 if ds < 0.0 else -14.0), 0.0, _len[-1])
		_set_down()
		speed = pv
		_want_f = pv
		_acc = 0.0
		_lat_v = 0.0
		ds = 0.0
	# beside you where there's room, in file where there isn't
	var half := _half[_at(_s)]
	if half < 0.9 and _s < _len[_you]:         # behind you with no room to get past: he follows
		ds = _len[_you] - 3.2 - _s
	var off := me - _pts[_you]
	var yours := off.x * -f.z + off.z * f.x
	var want := 0.0
	if half > 0.9:
		# he keeps his side; only if you've stayed on it a while does he swap
		if absf(yours) > 0.4 and -signf(yours) != _side:
			_side_t += dt
			if _side_t > 1.4:
				_side = -signf(yours)
				_side_t = 0.0
		else:
			_side_t = 0.0
		want = clampf(yours + _side * 1.7, -half, half)
		if absf(want - yours) < 1.2:
			want = _side * half
	# across the way like a rider drifts over, not a slide: a soft spring, and only as fast as
	# he can lean into it at this speed
	var w := 1.3
	_lat_v += ((want - _lat) * w * w - 2.0 * w * _lat_v) * dt
	_lat_v = clampf(_lat_v, -(0.1 + speed * 0.12), 0.1 + speed * 0.12)
	_lat += _lat_v * dt
	if ds < -14.0:
		return 0.0
	# level with you on a narrow bit: a little more, to get past (eased in, no step)
	var level := 1.0 - smoothstep(0.8, 2.0, absf(_len[_you] - _s))
	if not (half >= 0.9 or _s >= _len[_you]):
		level = 0.0
	level *= 1.0 - smoothstep(0.6, 1.0, absf(yours - _lat))
	return clampf(pv + ds * 0.35 + 1.5 * level * smoothstep(0.5, 1.5, pv), 0.0, TOP)


func _seen() -> bool:
	var cam := get_viewport().get_camera_3d()
	var p := _x.origin
	return cam != null and not world.busy() and cam.global_position.distance_to(p) < 160.0 and cam.is_position_in_frustum(p)


# ------------------------------------------------------------------ every frame

func _process(dt: float) -> void:
	if not here or not riding or _pts.size() < 2:
		return
	dt = minf(dt, 0.2)
	_t += dt
	var left := _room()
	var want := 0.0
	if _wait > 0.0:
		_wait -= dt
	elif world.busy():
		want = 0.0
	elif _run:
		want = _speed_at(_ls[_at(_s)])
	else:
		want = _with_you(dt)
		left = _room()
	# riding with you he eases toward the pace he wants, he doesn't chase every wobble of yours
	_want_f = want if _run else lerpf(_want_f, want, 1.0 - exp(-1.8 * dt))
	want = minf(_want_f, sqrt(maxf(2.0 * BRAKE * 0.6 * left, 0.0)))
	if speed < 0.1 and want < 0.9:
		want = 0.0
	var was := speed
	if not _air:
		var up := SPEEDUP * (1.6 if _run else 1.0)
		var acc := clampf((want - speed) * 1.6, -BRAKE, up)
		var jerk := JERK * (2.5 if acc < _acc - 1.0 else 1.0)     # (he can brake harder than he can pedal up)
		_acc = move_toward(_acc, acc, jerk * dt)
		speed = maxf(speed + _acc * dt, 0.0)
	if speed < 0.25 and want <= 0.3:
		speed = 0.0
		_acc = 0.0
	var s0 := _s
	_s = minf(_s + speed * dt, _len[-1])
	var p := _spot()
	var f := _dir(_s)
	var g := _ground(p, f)
	# ---- off a lip
	if _run and not _air:
		var ls0 := _ls[_at(s0)]
		var ls1 := _ls[_at(_s)] if _at(_s) != _at(s0) else ls0
		for lip: Dictionary in _lips:
			if ls0 < float(lip["s"]) and ls1 >= float(lip["s"]) and speed >= float(lip["v"]) * _lip_min:
				_air = true
				speed = float(lip["v"]) * cos(float(lip["a"]))
				_vy = float(lip["v"]) * sin(float(lip["a"]))
	if _air:
		_vy -= Bike.stock_gravity(_vy) * dt      # (falls as your bike does: the landings are laid for it)
		_y += _vy * dt
		if _y <= float(g[0]) and _vy < 0.0:
			_air = false
			_squat = clampf(-_vy * 0.10, 0.2, 0.9)
			_down(speed * tan(float(g[1])) - _vy)
			_y = g[0]
	else:
		_y = lerpf(_y, g[0], 1.0 - exp(-30.0 * dt)) if absf(_y - float(g[0])) < 0.5 else float(g[0])
	# ---- which way he points, and how he leans
	var side_v := (_lat - _lat_was) / dt if dt > 0.0 else 0.0
	_lat_was = _lat
	var yaw := atan2(-f.x, -f.z)
	if speed > 0.6:
		yaw -= clampf(atan2(side_v, speed), -0.35, 0.35)
	var y0 := _yaw
	_yaw = lerp_angle(_yaw, yaw, 1.0 - exp(-9.0 * dt)) if speed > 0.1 else _yaw
	var turn := wrapf(_yaw - y0, -PI, PI) / maxf(dt, 0.001)
	_turn = lerpf(_turn, turn, 1.0 - exp(-7.0 * dt))
	_dab = move_toward(_dab, 1.0 if speed < 0.7 and not _air else 0.0, dt * 3.2)
	var lean := clampf(speed * _turn / 9.81, -0.6, 0.6) + sin(_t * 2.6) * 0.03 * (1.0 - smoothstep(2.0, 5.0, speed)) * (1.0 - _dab)
	_roll = lerpf(_roll, lerpf(lean, LEAN, smoothstep(0.2, 1.0, _dab)), 1.0 - exp(-8.0 * dt))
	_pitch = lerpf(_pitch, atan2(_vy, speed) * 0.75 if _air else float(g[1]), 1.0 - exp(-(5.0 if _air else 18.0) * dt))
	_steer = lerpf(_steer, clampf(_turn * 1.1 / maxf(speed, 1.2), -0.5, 0.5), 1.0 - exp(-8.0 * dt))
	_spin = wrapf(_spin - speed * dt / float(_rig["r"]), -TAU, TAU)
	# ---- his legs: pedalling to go or to keep going, level when he coasts
	var slope := float(g[1])
	var push := not _air and speed > 0.4 and (speed > was + 0.2 * dt or (want >= speed - 0.4 and slope > -0.035)) and _wait <= 0.0
	_pedal = move_toward(_pedal, 1.0 if push else 0.0, dt * 3.0)
	if _pedal > 0.05:
		_crank -= clampf(speed / (float(_rig["r"]) * 2.3), 2.2, 10.5) * _pedal * dt
	elif _dab < 0.5:
		_crank = lerp_angle(_crank, roundf(_crank / PI) * PI, 1.0 - exp(-5.0 * dt))
	_squat = lerpf(_squat, 0.0, 1.0 - exp(-4.0 * dt))
	_place()
	_pose(dt)
	if _stats_on:
		_stat(dt, was)
	if _s >= _len[-1] - 0.35 and speed < 0.1 and not done:
		done = true
		if _then.is_valid():
			_then.call()


## How far he may go before he has to have stopped (m along the way).
func _room() -> float:
	return _len[-1] - _s


## He's just landed, this hard into the ground's slope (m/s).
func _down(_hard: float) -> void:
	pass


var _lip_min := 0.0                # the share of a lip's speed he needs to leave the ground there
var _lat_was := 0.0
var _turn := 0.0

# ---- test readout (`--buddy-stats`): how smooth he is, printed every 5 s
var _stats_on := OS.get_cmdline_user_args().has("--buddy-stats")
var _st := {"t": 0.0, "yawacc": 0.0, "acc": 0.0, "flips": 0, "latv": 0.0, "n": 0}
var _st_yr := 0.0
var _st_a := 0.0


func _stat(dt: float, was: float) -> void:
	var yr := _turn
	var a := (speed - was) / dt
	_st["yawacc"] = maxf(_st["yawacc"], absf(yr - _st_yr) / dt)
	_st["acc"] += absf(a - _st_a)
	if signf(a) != signf(_st_a) and absf(a) > 0.5 and absf(_st_a) > 0.5:
		_st["flips"] += 1
	_st["latv"] = maxf(_st["latv"], absf(_lat - _lat_was_st) / dt)
	_lat_was_st = _lat
	_st_yr = yr
	_st_a = a
	_st["n"] += 1
	_st["t"] += dt
	if _st["t"] >= 5.0:
		print("BUDDY %s v=%.1f peak yaw-acc %.1f rad/s2, jerk %.2f m/s3 avg, accel flips %d, peak side %.2f m/s, %.1f m from you" % [job, speed, _st["yawacc"], _st["acc"] / _st["t"], _st["flips"], _st["latv"], _x.origin.distance_to(world.where())])
		_st = {"t": 0.0, "yawacc": 0.0, "acc": 0.0, "flips": 0, "latv": 0.0, "n": 0}


var _lat_was_st := 0.0


func _place() -> void:
	var p := _spot() if riding else _x.origin
	var drop := float(_rig["down"])
	var up := float(_rig["r"]) + drop
	var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.BACK, _roll)
	_x = Transform3D(b, Vector3(p.x, _y, p.z) + b.y * up)
	_put_bike()


## The bike (and the body on it) where _x says.
func _put_bike() -> void:
	var drop := float(_rig["down"])
	_bike._bike.global_transform = _x * Transform3D(Basis(), Vector3(0, -drop, 0))
	_body.global_transform = _x
	var parts := _bike._parts
	var turn := Basis(Vector3.RIGHT, _spin)
	parts[1].transform = Transform3D(turn, _rest[1].origin)
	parts[4].transform = Transform3D(turn, _rest[4].origin)
	parts[2].transform = Transform3D(Basis((_rig["steer_axis"] as Vector3).normalized(), -_steer), _rest[2].origin)
	parts[5].transform = Transform3D(Basis(Vector3.RIGHT, _crank + PI), _rest[5].origin)
	for k in [6, 7]:
		parts[k].transform = Transform3D(Basis(Vector3.RIGHT, -(_crank + PI)), _rest[k].origin)


func _pose(_dt: float) -> void:
	if not _body.visible:
		return
	var b := _body
	b.crank = _crank
	b.steer = _steer
	b.hip_shift = sin(_crank) * 0.035 * _pedal + sin(_t * 1.7) * 0.008
	b.crouch = _squat + (0.5 - 0.5 * cos(2.0 * _crank)) * 0.12 * _pedal + (0.25 if _air else 0.0)
	b.air_extension = move_toward(b.air_extension, 0.35 if _air else 0.0, 0.05)
	b.lean_fb = clampf(-_pitch * 0.9, -0.5, 0.6)
	b.body_lean = -_roll * 0.35 * (1.0 - _dab)
	b.seat = 0.0
	# he looks where he's going; stopped or slow, back at you
	var at := _on(minf(_s + 7.0, _len[-1])) if _pts.size() > 1 else _x.origin + _x.basis.z * -6.0
	at.y = _y + 1.1
	var you := world.where() + Vector3.UP * 1.2
	if speed < 2.5 and you.distance_to(_x.origin) < 40.0 or (_glancing() and not _air and not _run):
		at = you
	var l := _x.affine_inverse() * at - Vector3(0, 1.15, 0)
	if l.length() > 0.3:
		b.gaze = b.gaze.lerp(l.normalized(), 0.12).normalized() if b.gaze != Vector3.ZERO else l.normalized()
	b.gaze_up = _x.basis.inverse() * Vector3.UP
	if _dab > 0.01:
		var k := smoothstep(0.0, 1.0, _dab)
		var inv := _x.affine_inverse()
		var foot := _foot_spot()
		b.trick = {"w": k, "pel": Vector3(-0.045, 0.545, 0.10), "alpha": deg_to_rad(24.0), "yaw": 0.0, "roll": 0.06, "seat_hand": 0,
			"hand_off": Vector2.ZERO, "hand_at": [Vector3.ZERO, Vector3.ZERO], "foot_off": Vector2(k, 0.0),
			"foot_at": [inv * foot, Vector3.ZERO], "toes": 0.0, "bars": 0.0, "frame": 0.0, "cranks": 0.0}
	else:
		b.trick = {}
	b.update_pose()
