extends RefCounted
## Builds the trail the Badlands map starts with, after Download(16). Both shots of that video show
## one place, about 60 m of a high clay spur: over a gravelly crest, down right into a cracked bowl,
## up a pale bank to a pointed lip with a juniper on it, over a dark dome onto a narrow pale nose, and
## off its end across to a streaked cliff shelf under a rock tower. Steep fluted sides fall to the plain.
## The roll-in before the crest and the way down after the shelf are ours (the video doesn't show them).
## Only needed to change that trail:
##   godot --path . -- --autotest <folder> --tour --build-start
## (with Terrain.default_style set to BADLANDS for autotest runs in main.gd).
##
## Everything is [ahead, right, height] in metres from the crest.

const CREST := Vector3(-187.0, 42.5, -26.0)
const AHEAD := Vector2(-0.70, 0.714)

## The ridden line: [ahead, right, height].
const RIDE := [[-27.0, 0.0, 8.0], [-24.0, 0.0, 8.0], [-21.0, 0.0, 7.2], [-17.0, 0.0, 5.2], [-13.0, 0.0, 3.1], [-9.0, 0.0, 1.3], [-5.0, 0.0, 0.3], [-2.0, 0.0, 0.1], [1.0, 0.6, 0.0],
	[3.5, 1.9, -0.6], [6.0, 3.8, -1.7], [8.5, 5.5, -2.5], [11.0, 6.6, -2.7], [13.0, 7.1, -2.4], [15.0, 7.35, -1.7], [16.5, 7.45, -0.9], [18.0, 7.5, 0.1], [19.2, 7.5, 1.0]]
const LAND := [[28.0, 7.4, -2.9], [29.6, 7.35, -3.9], [31.4, 7.3, -5.0], [33.2, 7.2, -5.8], [35.0, 7.1, -6.05], [36.6, 7.0, -5.9], [38.0, 6.9, -5.5], [39.2, 6.8, -5.05]]
const OUT := [[44.0, 6.2, -5.0], [47.0, 5.3, -5.1], [50.0, 3.8, -4.9], [53.0, 1.4, -4.4], [56.0, -2.0, -3.9], [59.0, -6.2, -4.2], [63.0, -11.5, -6.8], [68.0, -17.5, -11.4], [76.0, -25.0, -17.8], [85.0, -33.0, -24.6],
	[95.0, -41.0, -31.2], [106.0, -49.0, -37.0], [116.0, -56.0, -40.0]]
## Spot heights of the top of the spur.
const SPOTS := [[-27, -4, 7.2], [-27, 4, 7.2], [-20, -4, 6.2], [-20, 4, 6.2], [-12, -4, 2.2], [-12, 4, 2.2], [-5, -4, -0.3], [-5, 4, -0.4],
	[0, -4, -0.3], [0, 4, -1.1], [0, 8, -2.6], [4, -4, 0.1], [4, 6, -2.3], [4, 10, -2.2], [6, -2, -0.3],
	[8, 7, -2.8], [8, 10.5, -1.7], [10, 1.5, -2.0], [13, 2, -2.2], [12, 9.6, -0.8], [15.5, 9.6, 0.3], [15, 4, -2.2], [17, 4.2, -1.5], [18.8, 5.5, 0.0], [19.0, 9.2, 0.7],
	[21.0, 7.5, -0.9], [22.4, 7.4, -2.7], [20.5, 4.0, -2.5], [22.5, 10, -2.8], [25.0, 7.2, -2.1], [25, 3.5, -2.2], [27.2, 7.0, -2.5], [27.4, 2.5, -2.5], [25, 9.6, -2.9], [22, 1.0, -2.3],
	[7, -5.5, 0.5], [10, -5, 0.4], [13, -5, 0.7], [16, -5.5, 0.8], [19, -5.5, 0.4], [22, -5, -0.4], [25, -6, -0.9], [28, -7.5, -1.4], [32, -10, -2.1], [36, -11, -2.5],
	[10, -1.6, -0.9], [13, -1.6, -1.0], [16, -1.5, -1.3], [19, -1.0, -1.7], [25, 0, -2.3],
	[21, -10, 0.6], [15, -9.5, -0.8], [8, -9, -1.2], [26, -11.5, -1.8],
	[40, -4, -4.0], [42, -8, -3.4], [46, -10, -2.9], [44, -3, -4.4], [43.6, 2, -4.9], [44.6, 8.6, -5.2], [48, 8.5, -5.0], [48, 0.5, -4.6], [49, -5, -3.5], [52, 6.5, -4.4], [52, -8.5, -2.7],
	[56, 2.8, -3.2], [56, 8, -3.8], [61, 4, -1.8], [66, 4, -2.2], [61, -3.5, -3.6], [66, -2, -4.2], [67, 9, -4.2]]
## The edge of the top, clockwise from the back; the notch is the dark hollow the nose stands in.
## [ahead, right, how steep it falls from there on (1 = 45 degrees)]
const EDGE := [[-30, -3.5, 1.4], [-30, 3.5, 1.4], [-20, 4.5, 1.4], [-8, 5, 1.2], [-3, 7.5, 1.0], [3, 10.4, 1.0], [8, 11, 1.1], [14, 10.2, 1.5], [18, 9.5, 1.8], [20, 9.0, 1.7], [23, 10, 1.3], [26, 9.8, 1.3],
	[27.6, 8.8, 2.4], [27.8, 3, 2.6], [28.2, -2.5, 2.2], [30.5, -6, 1.7], [34.5, -8, 1.6], [38.5, -6, 1.8], [41.2, -2, 2.2], [43.2, 2, 3.0], [43.6, 5, 3.2], [43.8, 8.6, 2.6], [46, 9.8, 1.2], [52, 9.8, 1.1], [58, 10.6, 1.0], [68, 11, 1.0],
	[73, 6, 1.0], [72, -2, 1.0], [66, -7, 1.0], [58, -10, 1.0], [52, -13, 1.0], [45, -13.5, 1.2], [38, -14, 1.1], [30, -14, 1.0], [22, -13.5, 1.0], [14, -11.5, 1.0], [6, -10, 1.0], [0, -6.5, 1.0], [-8, -4.5, 1.2], [-20, -4.5, 1.4]]
## Things standing on it: [ahead, right, radius of the top, how far the side takes, height]
const STACKS := [[61.5, 4.0, 4.6, 1.0, 2.0], [62.4, 4.4, 3.0, 0.8, 1.7], [63.2, 5.0, 1.5, 0.7, 1.1], [54.0, -9.6, 2.4, 1.0, 1.5], [47.5, -9.6, 2.6, 1.0, 1.2], [41.5, -10.6, 2.0, 1.0, 0.9], [56.0, 7.6, 1.6, 2.0, 0.8], [20.5, -10.5, 0.4, 3.0, 1.0]]
## Junipers: [ahead, right, size]
const BUSHES := [[18.9, 9.2, 1.4], [11.0, 11.8, 0.55], [5.0, 12.2, 0.8], [24.8, 9.2, 0.6], [23.0, 11.6, 0.8], [38.2, 4.9, 0.4], [12.6, -8.2, 0.45],
	[53.4, 7.0, 1.45], [54.6, 5.2, 1.5], [55.6, 8.6, 1.7], [56.4, 6.4, 1.5], [58.2, 9.6, 1.6], [52.6, 5.0, 0.9], [54.0, 8.0, 1.5], [55.2, 6.8, 1.6], [57.0, 8.2, 1.7], [56.2, 9.8, 1.5], [55.6, 4.4, 1.2], [19.8, 9.9, 0.9],
	[52.0, -4.6, 0.6], [53.4, -5.6, 0.75], [50.4, -6.6, 0.45], [56.8, -11.2, 1.1], [60.6, -1.6, 0.6], [64.6, 1.6, 0.5],
	[1.0, -9.0, 1.0], [4.0, -12.5, 1.2], [-3.0, -9.0, 1.1], [8.0, -14.0, 1.1], [12.0, -15.5, 1.3], [-7.0, -10.0, 1.0], [18.0, -17.0, 1.0],
	[28.0, 14.0, 0.8], [33.0, 15.0, 0.9], [40.0, 14.5, 0.8], [46.0, 16.0, 1.1], [52.0, 18.0, 1.0], [60.0, 19.0, 1.2], [66.0, 21.0, 0.9], [37.0, 22.0, 0.8], [26.0, 20.0, 0.9], [15.0, 17.0, 0.8], [56.0, 27.0, 0.8], [44.0, 27.0, 0.9]]
## What the clay is: [ahead, right, radius, rust, gravel]; both below 0 = pale bare cracked mud.
const CLAY := [[3.0, 6.5, 7.0, -1.0, -1.0], [9.0, 6.0, 5.0, -1.0, -1.0], [16.0, 8.6, 3.4, -1.0, -1.0], [34.5, 7.0, 6.0, -0.8, -0.8], [39.0, 7.0, 3.0, -1.0, -1.0], [45.0, 6.0, 5.0, -1.0, -1.0], [47.0, -8.0, 6.0, -0.6, -0.8],
	[0.0, -0.5, 4.5, -0.3, 1.0], [-6.0, 0.0, 5.0, 0.1, 0.8], [6.0, -3.0, 4.0, 0.1, 0.9], [13.0, -4.0, 5.0, -0.2, 1.0], [20.0, -4.0, 6.0, -0.2, 1.0], [25.0, 3.0, 5.0, 0.2, 0.9], [17.6, 5.4, 1.8, -0.2, 0.9], [30.5, 7.3, 2.6, -0.5, 1.0],
	[-2.5, -3.8, 2.6, 1.0, 0.2], [2.5, -2.6, 2.0, 0.9, 0.3], [14.2, 4.2, 2.1, 1.0, 0.0], [11.8, 3.0, 1.8, 0.7, 0.2], [22.0, 5.6, 1.8, 0.8, 0.2], [44.0, 8.6, 1.7, 1.0, -0.5], [42.6, 7.6, 1.6, 0.9, -0.5], [62.0, 4.2, 4.6, -0.6, 1.0], [34.0, 0.0, 6.0, -0.6, 0.5]]

static var T: Terrain
static var _ran := false
static var _w := PackedFloat64Array()
static var _pts: Array = []


## After the lip the spur bends to the right (the lip is hit on the turn, so that's where you fly).
static func _bend(a: float) -> float:
	return 6.0 * smoothstep(19.0, 36.0, a)


static func ground(a: float, r: float) -> Vector2:
	r += _bend(a)
	return Vector2(CREST.x, CREST.z) + AHEAD.normalized() * a + Vector2(-AHEAD.y, AHEAD.x).normalized() * r


static func local(p: Vector2) -> Vector2:
	var q := p - Vector2(CREST.x, CREST.z)
	var f := AHEAD.normalized()
	return Vector2(q.dot(f), q.dot(Vector2(-f.y, f.x)) - _bend(q.dot(f)))


## A spot on the finished ground, and one at a height over the crest (for pictures).
static func at(a: float, r := 0.0) -> Vector3:
	var p := ground(a, r)
	return Vector3(p.x, T.get_height(p.x, p.y), p.y)


static func over(a: float, r: float, h: float) -> Vector3:
	var p := ground(a, r)
	return Vector3(p.x, CREST.y + h, p.y)


## The ridden line every 0.5 m, for the test rider.
static func route() -> PackedVector3Array:
	var pts: Array = RIDE + LAND + OUT
	var out := PackedVector3Array()
	var from := ground(pts[0][0], pts[0][1])
	out.append(at(pts[0][0], pts[0][1]))
	for k in range(1, pts.size()):
		var to := ground(pts[k][0], pts[k][1])
		while from.distance_to(to) > 0.5:
			from = from.move_toward(to, 0.5)
			out.append(Vector3(from.x, T.get_height(from.x, from.y), from.y))
	return out


# ---- a smooth sheet through the spot heights (thin plate spline)

static func _u(d2: float) -> float:
	return 0.0 if d2 < 1e-9 else d2 * log(d2) * 0.5


static func _fit() -> void:
	_pts = SPOTS.duplicate()
	for p: Array in RIDE:
		_pts.append(p)
	for p: Array in OUT.slice(0, 6):
		_pts.append(p)
	var n := _pts.size()
	var m := n + 3
	var A: Array = []
	for i in m:
		var row := PackedFloat64Array()
		row.resize(m + 1)
		A.append(row)
	for i in n:
		for j in n:
			var dx := float(_pts[i][0] - _pts[j][0])
			var dy := float(_pts[i][1] - _pts[j][1])
			A[i][j] = _u(dx * dx + dy * dy) + (0.15 if i == j else 0.0)      # (a little give: no ripples)
		A[i][n] = 1.0
		A[i][n + 1] = float(_pts[i][0])
		A[i][n + 2] = float(_pts[i][1])
		A[n][i] = 1.0
		A[n + 1][i] = float(_pts[i][0])
		A[n + 2][i] = float(_pts[i][1])
		A[i][m] = float(_pts[i][2])
	for c in m:
		var best := c
		for i in range(c + 1, m):
			if absf(A[i][c]) > absf(A[best][c]):
				best = i
		var t: PackedFloat64Array = A[c]
		A[c] = A[best]
		A[best] = t
		var pr: PackedFloat64Array = A[c]
		for i in range(c + 1, m):
			var row: PackedFloat64Array = A[i]
			var f := row[c] / pr[c]
			if f == 0.0:
				continue
			for k in range(c, m + 1):
				row[k] -= f * pr[k]
			A[i] = row
	_w.resize(m)
	for i in range(m - 1, -1, -1):
		var s: float = A[i][m]
		for k in range(i + 1, m):
			s -= A[i][k] * _w[k]
		_w[i] = s / A[i][i]


static func _sheet(a: float, r: float) -> float:
	var n := _pts.size()
	var h := _w[n] + _w[n + 1] * a + _w[n + 2] * r
	for i in n:
		var dx := a - float(_pts[i][0])
		var dy := r - float(_pts[i][1])
		h += _w[i] * _u(dx * dx + dy * dy)
	return h


## Nearest point of a ridden stretch: [distance, height there].
static func _near(line: Array, q: Vector2) -> Array:
	var out := [1e9, 0.0]
	for k in line.size() - 1:
		var p0 := Vector2(line[k][0], line[k][1])
		var p1 := Vector2(line[k + 1][0], line[k + 1][1])
		var f := clampf((q - p0).dot(p1 - p0) / maxf((p1 - p0).length_squared(), 0.001), 0.0, 1.0)
		var d := q.distance_to(p0.lerp(p1, f))
		if d < out[0]:
			# a smooth curve through the heights
			var ha: float = line[maxi(k - 1, 0)][2]
			var hd: float = line[mini(k + 2, line.size() - 1)][2]
			out = [d, cubic_interpolate(line[k][2], line[k + 1][2], ha, hd, f)]
	return out


## Height over the crest (nothing of the old ground in it), and how much it replaces that: [h, w].
static func _shape(a: float, r: float, nz: FastNoiseLite) -> Array:
	var q := Vector2(a, r)
	var poly := PackedVector2Array()
	for e: Array in EDGE:
		poly.append(Vector2(e[0], e[1]))
	var inside := Geometry2D.is_point_in_polygon(q, poly)
	var h := 0.0
	var off := 0.0
	if inside:
		h = _sheet(a, r)
	else:
		var best := 1e9
		var steep := 1.0
		var on := Vector2.ZERO
		var run := 0.0
		var along := 0.0
		for k in poly.size():
			var p0 := poly[k]
			var p1 := poly[(k + 1) % poly.size()]
			var c := Geometry2D.get_closest_point_to_segment(q, p0, p1)
			var d := c.distance_to(q)
			if d < best:
				best = d
				on = c
				steep = lerpf(EDGE[k][2], EDGE[(k + 1) % poly.size()][2], c.distance_to(p0) / maxf(p0.distance_to(p1), 0.01))
				along = run + c.distance_to(p0)
			run += p0.distance_to(p1)
		off = best
		# rounded over the edge, then down; ribs and rain grooves run down the fall
		var rib := nz.get_noise_2d(along * 1.6 + on.x, off * 0.12)
		var rib2 := nz.get_noise_2d(along * 4.2 - 80.0, off * 0.2)
		var round_r := 1.3 if steep > 1.5 else 2.2
		var fall := (sqrt(off * off + round_r * round_r) - round_r) * steep
		fall *= 1.0 + (0.55 * rib + 0.3 * rib2) * smoothstep(1.5, 7.0, off)
		h = _sheet(on.x, on.y) - fall - maxf(off - 7.0, 0.0) * 0.5
		if a > 27.0 and a < 44.5 and r < 9.5 and r > -9.0:
			h = maxf(h, -11.5 + nz.get_noise_2d(a * 2.0, r * 2.0) * 0.8)            # the floor of the hollow
	for s: Array in STACKS:
		var d := q.distance_to(Vector2(s[0], s[1])) + nz.get_noise_2d(a * 3.0 + s[0] * 9.0, r * 3.0) * 0.9
		h += float(s[4]) * (1.0 - smoothstep(float(s[2]), float(s[2]) + float(s[3]), d))
	# the nose standing out of the hollow
	if a > 25.5 and a < 46.0:
		var n := _near(LAND, q)
		var half := lerpf(4.4, 2.6, smoothstep(28.0, 36.0, a)) + 0.3 * sin(a * 0.9) + (0.4 if r < 7.0 else 0.0)       # (widest where you land)
		var d: float = n[0]
		if a > 38.0:
			half = minf(half, lerpf(half, 1.0, smoothstep(38.0, 39.8, a)))       # (its end is blunt: the gap starts there)
		var e := maxf(d - half, 0.0)
		var side := float(n[1]) - 0.045 * minf(d, half) * minf(d, half)
		side -= (sqrt(e * e + 0.5) - 0.707) * (2.2 if r < 7.0 else 1.25) * (1.0 + 0.25 * nz.get_noise_2d(a * 4.0, 3.0))
		if a < 28.4:
			side = minf(side, h)
		h = maxf(h, side)
	var w := 1.0 if inside else 1.0 - smoothstep(2.0, 9.0, off)
	# the way down from the shelf: a track cut across the side
	if a > 55.0:
		var n := _near(OUT.slice(4), q)
		var d: float = n[0]
		var k := (1.0 - smoothstep(2.2, 5.0 + absf(h - float(n[1])) * 0.25, d)) * smoothstep(55.0, 58.0, a + absf(r) * 0.1)
		h = lerpf(h, float(n[1]), k)
		w = maxf(w, k)
	return [h, w, off]


# ---- the clay spine (Dec 17, after day2/video4): its own line on the natural ridge south of the
# start (world x ~ -120), ridden toward -z. Off a narrow spine, a big gap onto a steep landing
# (~1.7-2 s of air at ~40 km/h), two step-downs, then a steep peak to manual up and turn down off.

const SPINE_X := -120.0
const SPINE_Z := -102.0         # s = 0 (the top), s grows toward -z
const SPINE_END := 127.0
const SPINE_LIP := 51.0         # the lip's end; the landing's knuckle is at 59


## The ridden line: [s, height (world)], straight between (the 1 m ground grid rounds it).
const SPINE := [[0.0, 40.0], [5.0, 40.0], [8.0, 39.6], [12.0, 38.6], [16.0, 37.8], [20.0, 37.3],
	[48.0, 33.0], [49.0, 33.06], [50.0, 33.22], [51.0, 33.5],                                    # spine, lip (~18 deg)
	[51.4, 32.0], [52.2, 30.5], [57.2, 30.5], [58.2, 31.4], [59.0, 31.9],                        # the gap
	[68.0, 25.6], [70.0, 24.4], [72.0, 23.4], [74.0, 22.6], [76.0, 22.0], [78.0, 21.6], [80.0, 21.4],   # landing (~35 deg), long bottom
	[86.0, 21.0], [86.6, 19.9], [89.0, 19.6], [93.0, 19.5], [93.6, 18.5], [96.0, 18.2], [100.0, 18.1],   # two step-downs
	[101.0, 18.25], [102.0, 18.6], [103.0, 19.15], [104.0, 19.8], [105.0, 20.45], [106.0, 21.0], [106.8, 21.3], [107.6, 21.4],   # the peak (~33 deg up)
	[108.4, 21.25], [109.4, 20.6], [110.4, 19.6], [111.4, 18.5], [112.4, 17.5], [113.5, 16.6], [115.0, 15.9],                # and off it (~45 deg)
	[121.0, 13.8], [127.0, 11.4]]


static func spine_h(s: float) -> float:
	s = clampf(s, 0.0, SPINE_END)
	for k in SPINE.size() - 1:
		if s <= SPINE[k + 1][0]:
			return lerpf(SPINE[k][1], SPINE[k + 1][1], (s - SPINE[k][0]) / (SPINE[k + 1][0] - SPINE[k][0]))
	return SPINE[SPINE.size() - 1][1]


## Half the width of the flat top at s, and how steeply its sides fall (1 = 45 degrees).
static func spine_shape(s: float) -> Vector2:
	if s >= 20.0 and s < SPINE_LIP:
		return Vector2(0.9, 1.4)                  # the spine: 1.8 m of top, steep sides
	if s >= SPINE_LIP and s < 59.0:
		return Vector2(2.2, 1.1)
	if s >= 76.0 and s < 99.0:
		return Vector2(2.2, 1.0)                  # the step-downs
	if s >= 99.0 and s < 122.0:
		return Vector2(2.6, 1.0)                  # the peak: room to come down it crooked
	return Vector2(1.6, 1.1)


static func spine_route() -> PackedVector3Array:
	var out := PackedVector3Array()
	var s := 0.0
	while s <= SPINE_END:
		out.append(Vector3(SPINE_X, spine_h(s), SPINE_Z - s))
		s += 0.5
	return out


static func _spine(todo: Dictionary) -> void:
	for j in range(2, Terrain.N - 2):
		var z := float(j - Terrain.HALF)
		var s := SPINE_Z - z
		if s < -8.0 or s > SPINE_END + 8.0:
			continue
		for i in range(2, Terrain.N - 2):
			var x := float(i - Terrain.HALF)
			var d := absf(x - SPINE_X)
			if d > 16.0:
				continue
			var idx := j * Terrain.N + i
			var g: float = todo[idx][0] if todo.has(idx) else T.heights[idx]
			var sc := clampf(s, 0.0, SPINE_END)
			var sh := spine_shape(sc)
			var f := spine_h(sc) - sh.y * maxf(d - sh.x, 0.0)
			var h := f if f >= g else lerpf(f, g, smoothstep(sh.x + 1.0, sh.x + 7.0, d))
			h = lerpf(g, h, smoothstep(-8.0, 0.0, s) * (1.0 - smoothstep(SPINE_END, SPINE_END + 8.0, s)))
			var tread := (1.0 - smoothstep(0.75, 1.4, d)) * smoothstep(-1.0, 1.0, s) * (1.0 - smoothstep(SPINE_END - 1.0, SPINE_END + 1.0, s))
			# (no worn dirt down the gap's walls)
			if sc > SPINE_LIP + 0.4 and sc < 58.6:
				tread = 0.0
			if absf(h - g) < 0.03 and tread < 0.05:
				continue
			todo[idx] = [h, maxf(tread * 2.0, todo[idx][1] if todo.has(idx) else 0.0)]


static func run(m: Node) -> void:
	if _ran:
		return
	_ran = true
	T = m.terrain
	Terrain.patch_write_limit = Terrain.PATCH_READ_LIMIT      # (this map ships with the game)
	_fit()
	var nz := FastNoiseLite.new()
	nz.seed = 1604
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.fractal_octaves = 2
	nz.frequency = 0.16
	var todo := {}
	for j in range(2, Terrain.N - 2):
		for i in range(2, Terrain.N - 2):
			var p := Vector2(i - Terrain.HALF, j - Terrain.HALF)
			var q := local(p)
			if q.x < -60.0 or q.x > 145.0 or q.y < -90.0 or q.y > 60.0:
				continue
			var idx := j * Terrain.N + i
			var h0 := T.heights[idx]
			if q.x > 80.0 or q.y < -45.0:
				var n := _near(OUT.slice(4), q)
				if n[0] > 30.0:
					continue
			var sh := _shape(q.x, q.y, nz)
			if sh[2] > 0.0 or q.x > 24.0:             # (cliffs: an average over the cell, or the 1 m grid saws their edges)
				for o: Vector2 in [Vector2(0.45, 0.2), Vector2(-0.2, 0.45), Vector2(-0.45, -0.2), Vector2(0.2, -0.45)]:
					var s2 := _shape(q.x + o.x, q.y + o.y, nz)
					sh[0] += s2[0]
					sh[1] += s2[1]
				sh[0] /= 5.0
				sh[1] /= 5.0
			var h: float = CREST.y + sh[0]
			var w: float = sh[1]
			# beyond its edge the spur runs into whatever is higher, the old ground or its own side
			var k := 2.0
			var t := clampf(0.5 + 0.5 * (h - h0) / k, 0.0, 1.0)
			var joined := lerpf(h0, h, t) + k * t * (1.0 - t)
			h = lerpf(joined, h, w)
			if absf(h - h0) < (0.06 if w > 0.0 else 0.22):
				continue
			todo[idx] = [h, 0.0]
	# the worn track: what shows you where to ride
	for j in range(2, Terrain.N - 2):
		for i in range(2, Terrain.N - 2):
			var q := local(Vector2(i - Terrain.HALF, j - Terrain.HALF))
			if q.x < -30.0 or q.x > 120.0 or q.y < -62.0 or q.y > 16.0:
				continue
			var d: float = minf(_near(RIDE, q)[0], minf(_near(LAND, q)[0], _near(OUT, q)[0]))
			var tread := 1.0 - smoothstep(0.55, 1.5, d)
			if tread < 0.05:
				continue
			var idx := j * Terrain.N + i
			todo[idx] = [todo[idx][0] if todo.has(idx) else T.heights[idx], tread]
	_spine(todo)
	for idx: int in todo:
		T.set_cell(idx, todo[idx][0], todo[idx][1])
	T.editor_data["jumps"] = []
	var objs: Array = []
	for b: Array in BUSHES:
		objs.append({"kind": "prop", "type": 10, "point": at(b[0], b[1]) - Vector3.UP * 0.32 * float(b[2]) * 0.62, "size": float(b[2]) * 0.62, "yaw": fmod(float(b[0]) * 1.7 + 9.0, TAU)})
	var top := at(49.6, 8.4).y - CREST.y + 0.3
	var deck := PackedVector3Array()             # the little wooden platform at the shelf's right corner
	for s: float in [-1.0, 0.0, 1.0]:
		deck.append(over(49.6, 8.4, top) + Vector3(AHEAD.x, 0, AHEAD.y) * s)
	objs.append({"kind": "wood", "points": deck, "width": 1.8, "bank": 0.0, "point_banks": PackedFloat32Array([0.0, 0.0, 0.0]), "style": 0, "supports": true})
	T.editor_data["objects"] = objs
	var clay: Array = []
	for c: Array in CLAY:
		var p := ground(c[0], c[1])
		clay.append([p.x, p.y, c[2], c[3], c[4]])
	T.editor_data["clay"] = clay
	var dir := Vector3(AHEAD.x, 0, AHEAD.y).normalized()
	var start := {"point": at(-25.5), "heading": dir, "speed": 0.0, "name": "Clay spur"}
	T.editor_data["home"] = start
	T.editor_data["bare"] = true              # no marker posts, ropes or logs from the old trail
	var ob := T._trail[60] - T._trail[40]
	T.editor_data["spawns"] = [start.duplicate(), {"point": Vector3(T._trail[40].x, T.get_height(T._trail[40].x, T._trail[40].y), T._trail[40].y), "heading": Vector3(ob.x, 0, ob.y).normalized(), "speed": 0.0, "name": "Old singletrack"},
		{"point": Vector3(SPINE_X, T.get_height(SPINE_X, SPINE_Z - 2.0), SPINE_Z - 2.0), "heading": Vector3(0, 0, -1), "speed": 0.0, "name": "Clay spine"}]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/maps"))
	var ok := T.save_edits(ProjectSettings.globalize_path(Terrain.BADLANDS_START))
	_clear_spine_scenery(m)
	ok = T.save_edits(ProjectSettings.globalize_path(Terrain.BADLANDS_START)) and ok
	if T._modified.size() > Terrain.PATCH_READ_LIMIT - 4000:
		push_error("badlands line: too many cells, the map wouldn't load them or leave room for edits")
	Terrain.patch_write_limit = Terrain.PATCH_LIMIT
	print("badlands line: saved %s, %d cells, %d things, sparse %s; old trail point 40 at %s" % [ok, T._modified.size(), objs.size(), T._sparse_save, T._trail[40]])
	m.get_tree().quit()


## Junipers and rocks standing on the spine line.
static func _clear_spine_scenery(m: Node) -> void:
	var line := spine_route()
	var gone: Array = T.editor_data.get(SceneryPick.KEY, [])
	for sc: MapScenery in m.find_children("MapScenery", "", true, false):
		for key: Vector2i in sc._chunks:
			for it: Dictionary in sc._chunks[key]["items"]:
				var p: Vector2 = it["p"]
				if absf(p.x - SPINE_X) > 12.0:
					continue
				var near := 1e9
				for q in line:
					near = minf(near, Vector2(q.x, q.z).distance_squared_to(p))
				if near < 25.0 and not gone.has(it["id"]):
					gone.append(it["id"])
	T.editor_data[SceneryPick.KEY] = gone
