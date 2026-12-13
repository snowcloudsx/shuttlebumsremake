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


## Bike position averaged over ±window s (a drone's lazy follow).
func smooth_position(t: float, window: float) -> Vector3:
	var at := locate(t)
	var pos: PackedVector3Array = _pos[int(at.x)]
	var w := int(window / STEP)
	var c := int(at.y)
	var s := Vector3.ZERO
	var count := 0
	for k in range(maxi(c - w, 0), mini(c + w + 1, pos.size()), 2):
		s += pos[k]
		count += 1
	return s / maxi(count, 1)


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


## Side track: running alongside, square-on.
func side_track(t: float, subject: Vector3) -> Dictionary:
	var h := heading(t)
	var side := h.cross(Vector3.UP)
	var eye := _clear(subject, subject - side * 7.2 + h * 0.8 + Vector3.UP * 0.8)
	return {"xf": _look(eye, subject + h * 0.4), "fov": 55.0}


func drone(t: float, subject: Vector3) -> Dictionary:
	var at := locate(t)
	var follow := smooth_position(t, 0.6) + Vector3.UP * 0.65
	var h := heading(t)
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
	return Transform3D(Basis.looking_at(heading(t), Vector3.UP), subject)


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


## The keyframed camera at t (keys sorted by t). Positions, turns and lens run along smooth
## curves through the keys that take the time between them into account, so the camera
## doesn't rush through short gaps or overshoot, and it doesn't stop at each key: only at the
## first (it eases out of it) and the last (it eases into it). Before the first / after the last
## key it holds that key. subject: steady_subject(t), so rider-relative keys don't shake.
func keyframed(keys: Array, t: float, subject: Vector3) -> Dictionary:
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
	var xa := _key_xf(a, t, subject)
	var xb := _key_xf(b, t, subject)
	# the keys either side; at the ends the far key mirrored, so the move starts / ends at rest
	var pre: Dictionary = keys[i - 1] if i > 0 else b
	var post: Dictionary = keys[i + 2] if i + 2 < n else a
	var xp := _key_xf(pre, t, subject)
	var xn := _key_xf(post, t, subject)
	var pre_t := float(pre.t) - float(a.t) if i > 0 else -dt
	var post_t := float(post.t) - float(a.t) if i + 2 < n else 2.0 * dt
	pre_t = minf(pre_t, -0.001)
	post_t = maxf(post_t, dt + 0.001)
	var pos := xa.origin.cubic_interpolate_in_time(xb.origin, xp.origin, xn.origin, u, dt, pre_t, post_t)
	var qa := xa.basis.orthonormalized().get_rotation_quaternion()
	var qb := xb.basis.orthonormalized().get_rotation_quaternion()
	var qp := xp.basis.orthonormalized().get_rotation_quaternion()
	var qn := xn.basis.orthonormalized().get_rotation_quaternion()
	var q := qa.spherical_cubic_interpolate_in_time(qb, qp, qn, u, dt, pre_t, post_t).normalized()
	var fov := cubic_interpolate_in_time(float(a.fov), float(b.fov), float(pre.fov), float(post.fov), u, dt, pre_t, post_t)
	return {"xf": Transform3D(Basis(q), pos), "fov": clampf(fov, minf(a.fov, b.fov) - 5.0, maxf(a.fov, b.fov) + 5.0)}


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
