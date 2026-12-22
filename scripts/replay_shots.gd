extends RefCounted
## The thinking half of the replay (RideReplay does the playing and the UI):
##
##  * reads the recorded runs once: jumps (airtime, height, distance, landing speed) and crashes
##    for the timeline markers and the jump card, a smoothed travel direction for steady cameras,
##    and the speed curve for the timeline graph;
##  * plans the filmer cameras ahead of time from the whole recording, so every shot is the same
##    each time you watch it, scrub back or cut to it (no random spots): the tripod and the
##    "pan & follow" filmer stand where they can see the rider coming (a line-of-sight check over
##    the terrain), and the drone keeps to the side of the run it has the clearer view from;
##  * camera keyframes: fixed, tracking (stays put, turns to follow the rider) or following
##    (rides along at an offset), blended along a smooth curve, so a stationary shot can
##    turn into a moving one;
##  * an automatic edit: cuts and slow motion around the jumps and crashes.
##
## Everything here is a pure function of the recording and a timeline time t (seconds).

const STEP := 1.0 / 30.0
const MIN_AIR := 0.35            # s in the air before it counts as a jump

enum Key { FIXED, TRACK, FOLLOW }
const KEY_NAMES := ["Fixed", "Track rider", "Follow rider"]
## How the camera gets to a keyframe from the one before ("into" in the key; missing = smooth):
## smooth = the curve through all the keys, linear = straight there at a steady speed,
## instant = it holds the keyframe before, then cuts (teleports) to this one at its time.
enum Into { SMOOTH, LINEAR, INSTANT }
const INTO_NAMES := ["Smooth", "Linear", "Instant"]

var runs: Array = []             # RideReplay.Run (frames: Array[Frame])
var starts: Array[float] = []
var terrain: Terrain
var events: Array = []           # {kind: "jump"|"crash", t0, t1, run, air, height, dist, land_kmh}
var speeds: Array = []           # per run: PackedFloat32Array, km/h per frame
var top_speed := 1.0
var _pos: Array = []             # per run: PackedVector3Array, bike position per frame
var _head: Array = []            # per run: PackedVector3Array, smoothed travel direction
var _tripod: Array = []          # per run: [{i, pos}]
var _pan: Array = []             # per run: [{i, pos, pass, end}]
var _drone_side: PackedFloat32Array


func setup(the_runs: Array, the_starts: Array[float], t: Terrain) -> void:
	runs = the_runs
	starts = the_starts
	terrain = t
	_pos.clear()
	_head.clear()
	speeds.clear()
	events.clear()
	_tripod.clear()
	_pan.clear()
	_drone_side.clear()
	top_speed = 1.0
	for ri in runs.size():
		_read_run(ri)
	for ri in runs.size():
		_find_events(ri)
		_tripod.append(_plan_static(ri, 60, 5.0, 3.0, 12.0))
		_pan.append(_plan_pan(ri))
		_drone_side.append(_pick_drone_side(ri))
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t0 < b.t0)


# ------------------------------------------------------------------ reading the runs

func _read_run(ri: int) -> void:
	var frames: Array = runs[ri].frames
	var n := frames.size()
	var pos := PackedVector3Array()
	var spd := PackedFloat32Array()
	pos.resize(n)
	spd.resize(n)
	for i in n:
		pos[i] = frames[i].bike_pose.origin
		spd[i] = frames[i].speed * 3.6
		top_speed = maxf(top_speed, spd[i])
	# travel direction from the path itself (±0.27 s), steadier than the per-frame velocity
	var raw := PackedVector3Array()
	raw.resize(n)
	for i in n:
		var d := pos[mini(i + 8, n - 1)] - pos[maxi(i - 8, 0)]
		d.y = 0.0
		var h: Vector3 = frames[i].heading
		raw[i] = d.normalized() if d.length() > 0.8 and not frames[i].crashed else h
	var head := PackedVector3Array()
	head.resize(n)
	for i in n:
		var s := Vector3.ZERO
		for k in range(maxi(i - 6, 0), mini(i + 7, n)):
			s += raw[k]
		s.y = 0.0
		head[i] = s.normalized() if s.length() > 0.01 else raw[i]
	_pos.append(pos)
	_head.append(head)
	speeds.append(spd)


func _find_events(ri: int) -> void:
	var frames: Array = runs[ri].frames
	var n := frames.size()
	var pos: PackedVector3Array = _pos[ri]
	var i := 0
	var crashed_at := -1
	while i < n:
		var fr = frames[i]
		if fr.crashed:
			crashed_at = i
			break
		if fr.audio and fr.audio.air:
			var j := i
			while j + 1 < n and frames[j + 1].audio and frames[j + 1].audio.air and not frames[j + 1].crashed:
				j += 1
			var air := (j - i + 1) * STEP
			if air >= MIN_AIR:
				var top := 0.0
				for k in range(i, j + 1):
					top = maxf(top, pos[k].y - _ground(pos[k], pos[i].y))
				var land := mini(j + 1, n - 1)
				var d := pos[land] - pos[maxi(i - 1, 0)]
				d.y = 0.0
				events.append({"kind": "jump", "t0": starts[ri] + i * STEP, "t1": starts[ri] + land * STEP,
					"run": ri, "air": air, "height": maxf(top - 0.35, 0.0), "dist": d.length(),
					"land_kmh": frames[land].speed * 3.6})
			i = j + 1
		else:
			i += 1
	if crashed_at >= 0:
		events.append({"kind": "crash", "t0": starts[ri] + crashed_at * STEP, "t1": starts[ri] + crashed_at * STEP,
			"run": ri})


func _ground(p: Vector3, fallback: float) -> float:
	if terrain:
		var g := terrain.get_height(p.x, p.z)
		if absf(g - p.y) < 60.0:          # a clip from another map: don't trust this terrain
			return g
	return fallback - 0.35


# ------------------------------------------------------------------ time

## run index and fractional frame for a timeline time.
func locate(t: float) -> Vector2:
	var ri := 0
	for k in starts.size():
		if t >= starts[k] - 0.0001:
			ri = k
	var n: int = runs[ri].frames.size()
	return Vector2(ri, clampf((t - starts[ri]) / STEP, 0.0, n - 1))


func _lerp3(arr: PackedVector3Array, f: float) -> Vector3:
	var i := clampi(floori(f), 0, arr.size() - 1)
	var j := mini(i + 1, arr.size() - 1)
	return arr[i].lerp(arr[j], f - i)


func heading(t: float) -> Vector3:
	var at := locate(t)
	var h := _lerp3(_head[int(at.x)], at.y)
	return h.normalized() if h.length_squared() > 0.001 else Vector3.FORWARD


func position(t: float) -> Vector3:
	var at := locate(t)
	return _lerp3(_pos[int(at.x)], at.y)


## Bike position averaged over ±window s (a drone's lazy follow). Triangle-weighted over every
## recorded frame and sampled between frames, so it glides: the old version stepped every other
## frame and snapped to whole frames, which made the drone and VX filmer judder.
func smooth_position(t: float, window: float) -> Vector3:
	var at := locate(t)
	var pos: PackedVector3Array = _pos[int(at.x)]
	var last := float(pos.size() - 1)
	var w := maxi(int(window / STEP), 1)
	var s := Vector3.ZERO
	var wsum := 0.0
	for k in range(-w, w + 1):
		var wt := float(w + 1 - absi(k))
		s += _lerp3(pos, clampf(at.y + k, 0.0, last)) * wt
		wsum += wt
	return s / wsum


## The jump (or crash) under t, or {}.
func event_at(t: float, kind := "jump") -> Dictionary:
	for e: Dictionary in events:
		if e.kind == kind and t >= e.t0 - 0.05 and t <= e.t1 + 0.05:
			return e
	return {}


# ------------------------------------------------------------------ planned filmer spots

## How much of the rider the terrain hides from eye between frames i0 and i1 (0 = clear).
func _blocked(ri: int, eye: Vector3, i0: int, i1: int) -> float:
	if terrain == null:
		return 0.0
	var pos: PackedVector3Array = _pos[ri]
	var bad := 0.0
	var count := 0
	for m in range(clampi(i0, 0, pos.size() - 1), clampi(i1, 0, pos.size() - 1) + 1, 5):
		var subject := pos[m] + Vector3.UP * 0.7
		count += 1
		for u: float in [0.2, 0.4, 0.6, 0.8]:
			var p := eye.lerp(subject, u)
			if terrain.get_height(p.x, p.z) > p.y - 0.15:
				bad += 1.0
				break
	return bad / maxf(count, 1.0)


func _turn_sign(ri: int, i: int, j: int) -> float:
	var head: PackedVector3Array = _head[ri]
	return signf(head[i].cross(head[mini(j, head.size() - 1)]).y)


## A filmer on the ground, standing beside the line a little ahead of where the rider will be
## `lead` frames on, on whichever side sees them better. A new spot once they're `pass_dist`
## metres past it.
func _plan_static(ri: int, lead: int, side_dist: float, ahead: float, pass_dist: float) -> Array:
	var pos: PackedVector3Array = _pos[ri]
	var head: PackedVector3Array = _head[ri]
	var n := pos.size()
	var shots := []
	var i := 0
	while i < n - 1:
		var j := mini(i + lead, n - 1)
		var cam := _spot(ri, i, j, side_dist, ahead)
		shots.append({"i": i, "pos": cam})
		var h := head[j]
		var k := j
		while k < n - 1 and (pos[k] - cam).dot(h) < pass_dist and pos[k].distance_to(cam) < 45.0:
			k += 1
		i = maxi(k, i + 20)
	return shots


func _spot(ri: int, i: int, j: int, side_dist: float, ahead: float) -> Vector3:
	var pos: PackedVector3Array = _pos[ri]
	var h: Vector3 = _head[ri][j]
	var side := h.cross(Vector3.UP).normalized()
	var turn := _turn_sign(ri, i, j + 30)
	var best := Vector3.ZERO
	var best_score := INF
	for s: float in [1.0, -1.0]:
		var c: Vector3 = pos[j] + side * s * side_dist + h * ahead
		c.y = _ground(c, pos[j].y) + 1.6
		# a filmer likes the outside of a turn (the rider carves towards them)
		var score := _blocked(ri, c, i, j + 30) + (0.15 if s == turn else 0.0)
		if score < best_score:
			best_score = score
			best = c
	return best


## Pan & follow: a filmer waits beside the line; once the rider passes, the camera swings in
## behind and chases them for a few seconds, then the next filmer down the hill.
func _plan_pan(ri: int) -> Array:
	var pos: PackedVector3Array = _pos[ri]
	var head: PackedVector3Array = _head[ri]
	var n := pos.size()
	var shots := []
	var i := 0
	while i < n - 1:
		var j := mini(i + 50, n - 1)
		var cam := _spot(ri, i, j, 3.5, 2.0)
		var h := head[j]
		var pass_i := j
		while pass_i < n - 1 and (pos[pass_i] - cam).dot(h) < 0.0 and pos[pass_i].distance_to(cam) < 40.0:
			pass_i += 1
		var end := mini(pass_i + 100, n - 1)
		shots.append({"i": i, "pos": cam, "pass": pass_i, "end": end})
		i = maxi(end, i + 20)
	return shots


func _pick_drone_side(ri: int) -> float:
	var pos: PackedVector3Array = _pos[ri]
	var head: PackedVector3Array = _head[ri]
	var score := {1.0: 0.0, -1.0: 0.0}
	for i in range(0, pos.size(), 30):
		var side := head[i].cross(Vector3.UP).normalized()
		for s: float in [1.0, -1.0]:
			score[s] += _blocked(ri, pos[i] + side * s * 9.0 + Vector3.UP * 3.0, i, i + 10)
	return 1.0 if score[1.0] <= score[-1.0] else -1.0


func _shot(list: Array, f: float) -> Dictionary:
	var best: Dictionary = list[0] if not list.is_empty() else {}
	for s: Dictionary in list:
		if s.i <= f:
			best = s
		else:
			break
	return best


# ------------------------------------------------------------------ cameras: {xf, fov}

func _look(eye: Vector3, at: Vector3) -> Transform3D:
	var d := at - eye
	if d.length_squared() < 1e-4:
		return Transform3D(Basis(), eye)
	var up := Vector3.UP if absf(d.normalized().y) < 0.98 else Vector3.BACK
	return Transform3D(Basis.looking_at(d, up), eye)


func _clear(subject: Vector3, eye: Vector3) -> Vector3:
	if terrain and subject.y > terrain.get_height(subject.x, subject.z) - 3.0:
		for u: float in [0.35, 0.65, 1.0]:
			var sample: Vector3 = subject.lerp(eye, u)
			var clearance := terrain.get_height(sample.x, sample.z) + 0.45 - sample.y
			eye.y += maxf(clearance, 0.0) / u
	return eye


func _zoom_fov(eye: Vector3, subject: Vector3, frame_m: float, lo: float, hi: float) -> float:
	return clampf(rad_to_deg(2.0 * atan(frame_m / maxf(eye.distance_to(subject), 1.0))), lo, hi)


## Chase: behind and above, further back the faster they go; looks a little ahead.
func chase(t: float, subject: Vector3) -> Dictionary:
	var h := heading(t)
	var at := locate(t)
	var kmh: float = speeds[int(at.x)][int(at.y)]
	var back := 4.6 + clampf(kmh, 0.0, 60.0) * 0.025
	var eye := _clear(subject, subject - h * back + Vector3.UP * 1.75)
	return {"xf": _look(eye, subject + h * 0.9 + Vector3.UP * 0.1), "fov": 68.0}


## Low filmer: crouched beside and behind, wide lens.
func low_filmer(t: float, subject: Vector3) -> Dictionary:
	var h := heading(t)
	var side := h.cross(Vector3.UP)
	var eye := _clear(subject, subject - h * 3.6 - side * 2.0 - Vector3.UP * 0.2)
	return {"xf": _look(eye, subject + h * 0.6), "fov": 77.0}


## VX filmer: the skate / BMX video shot. Right on your back wheel, low and a little off to
## the side, a fisheye nearly touching you, following every move (the handheld shake is added on top).
func vx_filmer(t: float, subject: Vector3) -> Dictionary:
	# (the travel direction, not the bike's nose: whips and wobbles swung the camera round)
	var h := steady_heading(t)
	var side := h.cross(Vector3.UP)
	var follow := smooth_position(t, 0.25) + Vector3.UP * 0.65
	var eye := _clear(subject, follow - h * 1.7 + side * 0.55 - Vector3.UP * 0.15)
	return {"xf": _look(eye, subject + h * 0.9 - Vector3.UP * 0.1), "fov": 80.0}


## Side track: running alongside, square-on.
func side_track(t: float, subject: Vector3) -> Dictionary:
	var h := heading(t)
	var side := h.cross(Vector3.UP)
	var eye := _clear(subject, subject - side * 7.2 + h * 0.8 + Vector3.UP * 0.8)
	return {"xf": _look(eye, subject + h * 0.4), "fov": 55.0}


func drone(t: float, subject: Vector3) -> Dictionary:
	var at := locate(t)
	var follow := smooth_position(t, 0.6) + Vector3.UP * 0.65
	var h := steady_heading(t)
	var side := h.cross(Vector3.UP).normalized()
	var drift := sin(t * 0.17) * 0.5
	var eye := follow + (side * _drone_side[int(at.x)] * cos(drift) + h * sin(drift)) * 9.0 + Vector3.UP * 3.2
	eye.y = maxf(eye.y, _ground(eye, eye.y) + 2.5)
	return {"xf": _look(eye, subject), "fov": _zoom_fov(eye, subject, 3.2, 22.0, 70.0)}


func tripod(t: float, subject: Vector3) -> Dictionary:
	var at := locate(t)
	var s := _shot(_tripod[int(at.x)], at.y)
	var eye: Vector3 = s.get("pos", subject + Vector3(0, 2, 6))
	return {"xf": _look(eye, subject), "fov": _zoom_fov(eye, subject, 2.6, 14.0, 60.0)}


func pan_follow(t: float, subject: Vector3) -> Dictionary:
	var at := locate(t)
	var s := _shot(_pan[int(at.x)], at.y)
	var cam: Vector3 = s.get("pos", subject + Vector3(0, 2, 6))
	var f := at.y
	var h := heading(t)
	if s.is_empty() or f <= s.pass:
		return {"xf": _look(cam, subject), "fov": _zoom_fov(cam, subject, 2.8, 30.0, 62.0)}
	# the rider is past: swing in behind them and follow
	var u := smoothstep(0.0, 1.0, (f - s.pass) * STEP / 1.4)
	var chase_eye := _clear(subject, subject - h * 5.5 + Vector3.UP * 1.9)
	var eye := cam.lerp(chase_eye, u)
	var look := subject.lerp(subject + h * 0.9, u)
	return {"xf": _look(eye, look), "fov": lerpf(_zoom_fov(cam, subject, 2.8, 30.0, 62.0), 66.0, u)}


# ------------------------------------------------------------------ keyframes

## The rider's frame at t (origin at the subject, facing the travel direction).
func rider_frame(t: float, subject: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(steady_heading(t), Vector3.UP), subject)


## Which way the rider is going, level and smoothed (from the steady path over ±0.4 s, not the
## bike's nose): follow keys ride along with this, so whips, landings and wobbles don't swing them.
func steady_heading(t: float) -> Vector3:
	var d := steady_subject(t + 0.4) - steady_subject(t - 0.4)
	d.y = 0.0
	if d.length() > 0.4:
		return d.normalized()
	var h := heading(t)
	h.y = 0.0
	return h.normalized() if h.length_squared() > 0.01 else Vector3.FORWARD


## A keyframe from the camera now: {t, mode, pos, rot, fov}. Follow keys are stored relative
## to the rider, so they ride along.
func make_key(t: float, mode: int, cam_xf: Transform3D, fov: float, subject: Vector3) -> Dictionary:
	var xf := cam_xf
	if mode == Key.FOLLOW:
		xf = rider_frame(t, subject).affine_inverse() * cam_xf
	return {"t": t, "mode": mode, "pos": xf.origin, "rot": xf.basis.orthonormalized().get_rotation_quaternion(), "fov": fov}


func _key_xf(k: Dictionary, t: float, subject: Vector3) -> Transform3D:
	var pos: Vector3 = k.pos
	var rot: Quaternion = k.rot
	match int(k.mode):
		Key.TRACK:
			return _look(pos, subject)
		Key.FOLLOW:
			return rider_frame(t, subject) * Transform3D(Basis(rot), pos)
	return Transform3D(Basis(rot), pos)


## The keyframed camera at t (keys sorted by t). The camera's position runs along a smooth curve
## through the keys that takes the time between them into account (no rushing through short gaps,
## no stopping at each key: it eases out of the first and into the last).
##
## Where it points is never blended between whole key rotations: keys on different sides of the
## rider point in very different directions, and blending those swung the camera off the rider
## (user video). Instead each key's framing is kept as a small turn away from "aimed at the
## rider" (none for track keys); those turns are blended and put back on top of aiming at the
## rider from wherever the camera is. At each key it is exactly as set; in between, the rider
## stays where the keys framed them. subject: steady_subject(t).
func keyframed(keys: Array, t: float, subject: Vector3, subject_at: Callable = Callable()) -> Dictionary:
	if not subject_at.is_valid():
		subject_at = steady_subject
	var n := keys.size()
	if n == 0:
		return {}
	if t <= keys[0].t or n == 1:
		return {"xf": _key_xf(keys[0], t, subject), "fov": keys[0].fov}
	if t >= keys[n - 1].t:
		return {"xf": _key_xf(keys[n - 1], t, subject), "fov": keys[n - 1].fov}
	var i := 0
	while i < n - 2 and keys[i + 1].t <= t:
		i += 1
	var a: Dictionary = keys[i]
	var b: Dictionary = keys[i + 1]
	var dt := maxf(float(b.t) - float(a.t), 0.001)
	var u := clampf((t - float(a.t)) / dt, 0.0, 1.0)
	var into := int(b.get("into", Into.SMOOTH))
	if into == Into.INSTANT:
		return {"xf": _key_xf(a, t, subject), "fov": a.fov}
	if into == Into.LINEAR:
		var la := _key_xf(a, t, subject)
		var lb := _key_xf(b, t, subject)
		var lpos := la.origin.lerp(lb.origin, u)
		var lh := lb.origin - la.origin
		lh.y = 0.0
		lh = lh.normalized() if lh.length_squared() > 1e-6 else Vector3.FORWARD
		var loa := _key_framing(a, la, subject, subject_at, lh)
		var lob := _key_framing(b, lb, subject, subject_at, lh)
		var loff := loa.slerp(lob if loa.dot(lob) >= 0.0 else -lob, u).normalized()
		var lq := (_aim(lpos, subject, lh) * loff).normalized()
		var lstill := _still(a, b)
		if lstill > 0.0:
			var ra := la.basis.get_rotation_quaternion()
			var rb := lb.basis.get_rotation_quaternion()
			var rq := ra.slerp(rb if ra.dot(rb) >= 0.0 else -rb, u).normalized()
			lq = lq.slerp(rq if lq.dot(rq) >= 0.0 else -rq, lstill).normalized()
		return {"xf": Transform3D(Basis(lq), lpos), "fov": lerpf(float(a.fov), float(b.fov), u)}
	# the keys either side; at the ends the far key mirrored, so the move starts / ends at rest
	# (a cut is an end too: the curve doesn't bend toward a view it teleports from / to)
	var has_pre := i > 0 and int(a.get("into", Into.SMOOTH)) != Into.INSTANT
	var has_post := i + 2 < n and int(keys[i + 2].get("into", Into.SMOOTH)) != Into.INSTANT
	var pre: Dictionary = keys[i - 1] if has_pre else b
	var post: Dictionary = keys[i + 2] if has_post else a
	var pre_t := float(pre.t) - float(a.t) if has_pre else -dt
	var post_t := float(post.t) - float(a.t) if has_post else 2.0 * dt
	pre_t = minf(pre_t, -0.001)
	post_t = maxf(post_t, dt + 0.001)
	var xa := _key_xf(a, t, subject)
	var xb := _key_xf(b, t, subject)
	var xp := _key_xf(pre, t, subject)
	var xn := _key_xf(post, t, subject)
	var pos := xa.origin.cubic_interpolate_in_time(xb.origin, xp.origin, xn.origin, u, dt, pre_t, post_t)
	# framing: each key's turn away from aiming at the rider, blended, then aimed from `pos`
	# looking (nearly) straight down has no "up": this stretch's own level direction stands in
	var h := xb.origin - xa.origin
	h.y = 0.0
	h = h.normalized() if h.length_squared() > 1e-6 else Vector3.FORWARD
	var oa := _key_framing(a, xa, subject, subject_at, h)
	var ob := _key_framing(b, xb, subject, subject_at, h)
	var op := _key_framing(pre, xp, subject, subject_at, h)
	var on := _key_framing(post, xn, subject, subject_at, h)
	# keep neighbours on the same side of the quaternion sphere (else the blend takes the long way)
	if oa.dot(ob) < 0.0:
		ob = -ob
	if oa.dot(op) < 0.0:
		op = -op
	if ob.dot(on) < 0.0:
		on = -on
	var off := oa.spherical_cubic_interpolate_in_time(ob, op, on, u, dt, pre_t, post_t).normalized()
	# two fixed keys where the camera stands (nearly) still: it holds still, turning only from one
	# key's view to the other's, not after the rider (over a long gap that turn read as following),
	# and doesn't sidestep a rider passing close
	var still := _still(a, b)
	if still < 1.0:
		pos += _swerve(xa.origin, xb.origin, xp.origin, xn.origin, float(a.t), u, dt, pre_t, post_t, subject_at) * (1.0 - still)
	var aim := _aim(pos, subject, h)
	var q := (aim * off).normalized()
	if still > 0.0:
		var ra := xa.basis.get_rotation_quaternion()
		var rb := xb.basis.get_rotation_quaternion()
		var rp := xp.basis.get_rotation_quaternion()
		var rn := xn.basis.get_rotation_quaternion()
		if ra.dot(rb) < 0.0:
			rb = -rb
		if ra.dot(rp) < 0.0:
			rp = -rp
		if rb.dot(rn) < 0.0:
			rn = -rn
		var rq := ra.spherical_cubic_interpolate_in_time(rb, rp, rn, u, dt, pre_t, post_t).normalized()
		q = q.slerp(rq if q.dot(rq) >= 0.0 else -rq, still).normalized()
	var fov := cubic_interpolate_in_time(float(a.fov), float(b.fov), float(pre.fov), float(post.fov), u, dt, pre_t, post_t)
	return {"xf": Transform3D(Basis(q), pos), "fov": clampf(fov, minf(a.fov, b.fov) - 5.0, maxf(a.fov, b.fov) + 5.0)}


const KEY_NEAR := 3.0      # m: closer than this a keyframed camera stops staring at the rider


## 1 when keys a and b are both fixed and stand within ~1 m of each other (a camera on a tripod:
## it holds its view), down to 0 by 4 m apart (a camera move, which keeps the rider framed).
func _still(a: Dictionary, b: Dictionary) -> float:
	if int(a.mode) != Key.FIXED or int(b.mode) != Key.FIXED:
		return 0.0
	return 1.0 - smoothstep(1.0, 4.0, (a.pos as Vector3).distance_to(b.pos))


## Keys either side of the trail can put the camera's path straight through the rider, and a
## camera aimed at someone it flies through spins round in a frame. So: find where this stretch of
## path comes closest to the rider; if that's under KEY_NEAR, bend the path sideways round them
## (on the side it was passing anyway) in a smooth bump that's zero at both keys.
func _swerve(a: Vector3, b: Vector3, p: Vector3, n: Vector3, t0: float, u: float, dt: float,
		pre_t: float, post_t: float, subject_at: Callable) -> Vector3:
	var best := INF
	var best_u := 0.0
	var best_d := Vector3.ZERO
	var ends := INF
	for j in 17:
		var uj := j / 16.0
		var d: Vector3 = a.cubic_interpolate_in_time(b, p, n, uj, dt, pre_t, post_t) - subject_at.call(t0 + uj * dt)
		if j == 0 or j == 16:
			ends = minf(ends, d.length())       # a key set close to the rider stays close: their choice
		if d.length() < best:
			best = d.length()
			best_u = uj
			best_d = d
	var want := minf(KEY_NEAR * 1.25, ends)
	if best >= minf(KEY_NEAR, want - 0.05):
		return Vector3.ZERO
	# how the camera moves past the rider there, and the level direction across that
	var e := 0.02
	var u1 := minf(best_u + e, 1.0)
	var u0 := maxf(best_u - e, 0.0)
	var rel: Vector3 = (a.cubic_interpolate_in_time(b, p, n, u1, dt, pre_t, post_t) - subject_at.call(t0 + u1 * dt)) \
			- (a.cubic_interpolate_in_time(b, p, n, u0, dt, pre_t, post_t) - subject_at.call(t0 + u0 * dt))
	var side := rel.cross(Vector3.UP)
	side.y = 0.0
	if side.length_squared() < 1e-8:
		side = Vector3.RIGHT
	side = side.normalized()
	if best_d.dot(side) < 0.0:
		side = -side
	var rel_speed := maxf(rel.length() / maxf((u1 - u0) * dt, 1e-4), 0.5)
	var width := clampf(KEY_NEAR * 1.5 / rel_speed / dt, 0.06, 0.5)       # in u
	var x := (u - best_u) / width
	# zero (and still) at both keys, full at the closest point
	var edge := smoothstep(0.0, 0.5, u) * smoothstep(1.0, 0.5, u)
	var edge_best := smoothstep(0.0, 0.5, best_u) * smoothstep(1.0, 0.5, best_u)
	var bump := exp(-2.0 * x * x) * minf(1.0, edge / maxf(edge_best, 0.05))
	return side * (want - best) * bump


## A key's framing: fixed keys keep how the rider sat in the frame when the key was set (measured
## against the rider then); follow and track keys against the rider now.
func _key_framing(k: Dictionary, xf: Transform3D, subject: Vector3, subject_at: Callable, h: Vector3) -> Quaternion:
	var at: Vector3 = subject_at.call(float(k.t)) if int(k.mode) == Key.FIXED else subject
	var aim := _aim(xf.origin, at, h)
	return (aim.inverse() * xf.basis.orthonormalized().get_rotation_quaternion()).normalized()


## Looking from eye at `at`, level (no roll); within ~6° of straight up / down (no "up" to keep
## level with) h, a level direction, stands in.
func _aim(eye: Vector3, at: Vector3, h: Vector3) -> Quaternion:
	var d := at - eye
	if d.length_squared() < 1e-6:
		return Quaternion()
	d = d.normalized()
	var up := Vector3.UP if absf(d.y) < 0.995 else h
	return Basis.looking_at(d, up).get_rotation_quaternion()


## The rider's position at t with the bumps taken out (a weighted average over about ±0.25 s
## of the same run, smooth as t moves), at chest height: what keyframed cameras follow.
func steady_subject(t: float) -> Vector3:
	var at := locate(t)
	var pos: PackedVector3Array = _pos[int(at.x)]
	var last := float(pos.size() - 1)
	var s := Vector3.ZERO
	var wsum := 0.0
	for k in range(-8, 9):
		var w := 9.0 - absf(k)
		s += _lerp3(pos, clampf(at.y + k, 0.0, last)) * w
		wsum += w
	return s / wsum + Vector3.UP * 0.65


# ------------------------------------------------------------------ automatic edit

## Cuts and slow motion from the jumps and crashes inside span: {cuts, slow}. Camera indices
## are RideReplay.CAMERAS (0 chase, 2 side track, 3 helmet, 5 drone, 6 tripod, 7 pan & follow).
func auto_edit(span: Vector2) -> Dictionary:
	var cuts := [{"t": span.x, "cam": 0}]
	var slow := []
	var jumps := events.filter(func(e: Dictionary) -> bool:
		return e.kind == "jump" and e.t0 >= span.x and e.t1 <= span.y)
	# slow motion for the three biggest
	var by_size := jumps.duplicate()
	by_size.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.air * (1.0 + a.height) > b.air * (1.0 + b.height))
	var big := by_size.slice(0, 3)
	var pick := [2, 6, 7, 5]
	var flow := [0, 3]
	var k := 0
	var last_end := span.x
	for e: Dictionary in jumps:
		var t_in := maxf(e.t0 - 1.1, last_end + 0.6)
		if t_in >= e.t0:
			continue
		cuts.append({"t": t_in, "cam": pick[k % pick.size()]})
		if e in big and e.air >= 0.6:
			slow.append(Vector2(e.t0 + 0.05, minf(e.t1 - 0.05, e.t0 + 1.6)))
		var t_out: float = e.t1 + 0.9
		if t_out < span.y:
			cuts.append({"t": t_out, "cam": flow[k % flow.size()]})
		last_end = t_out
		k += 1
	for e: Dictionary in events:
		if e.kind == "crash" and e.t0 >= span.x and e.t0 <= span.y:
			var t_in := maxf(e.t0 - 1.0, span.x)
			cuts = cuts.filter(func(c: Dictionary) -> bool: return c.t < t_in or c.t > e.t0 + 3.0)
			cuts.append({"t": t_in, "cam": 6})
			slow.append(Vector2(e.t0 - 0.2, e.t0 + 1.2))
	cuts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	return {"cuts": cuts, "slow": slow}
