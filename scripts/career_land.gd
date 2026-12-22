class_name CareerLand
extends RefCounted
## Career mode's land (career/PLAN.md): Arden Falls and the Dunmore Cut, cut into the Forest world's
## ground (carve, from Terrain.generate), its colours, and what may grow where. What stands on it is
## CareerLandProps', the bare trees CareerTrees'. Positions: CareerMap.

const N := Terrain.N
const HALF := Terrain.HALF
const REACH := 17                  # m each side of a road its cuttings and banks reach

## The singletrack round the Pit's east rim, from the start pad to Unit Nine: [x, z, y over the floor].
## (The last heights are Unit Nine's own start, filled in by rim().)
const RIM := [[2.0, 101.0, 26.3], [24.0, 109.0, 26.3], [47.0, 101.0, 26.2], [60.0, 78.0, 26.0], [63.0, 40.0, 25.8],
	[62.0, -20.0, 25.6], [62.0, -80.0, 25.4], [68.0, -132.0, 25.4], [86.0, -172.0, 26.0], [104.3, -181.0, 26.0]]

## The way back up out of the Pit, along its west side: [x, z, y].
## (It leaves the run-out in a wide turn laid on the Pit floor, 9 m round: no U-turn against the far wall.)
const CLIMB := [[0.3, -105.0, 0.0], [0.0, -109.0, 0.0], [-2.6, -114.4, 0.03], [-9.0, -117.0, 0.08],
	[-15.4, -114.4, 0.5], [-18.0, -108.0, 1.2], [-22.0, -100.0, 2.4], [-33.0, -60.0, 8.0], [-42.0, -10.0, 14.6],
	[-47.0, 40.0, 20.6], [-43.0, 80.0, 25.0], [-24.0, 104.0, 26.3], [-1.0, 105.0, 26.3]]

## m to the nearest road or path's edge, up to REACH (1e6 past it), for what grows and what's laid down.
static var _road_off := PackedFloat32Array()
static var _off_paved := PackedFloat32Array()
## m to the old way's edge (chapter 2's trail; 1e6 all over in mud season, when it isn't there).
static var _old_off := PackedFloat32Array()
static var _log := PackedVector3Array()


# ------------------------------------------------------------------ the ground

## Shapes the whole map (heights and dirt are the Forest's own). Returns the Pit's floor height.
static func carve(h: PackedFloat32Array, d: PackedFloat32Array, water: float) -> float:
	var floor_y := CareerPit.carve(h, d, water)
	_road_off.resize(N * N)
	_road_off.fill(1e6)
	_off_paved.resize(N * N)
	_off_paved.fill(1e6)
	_town(h, floor_y)
	CareerUnit9.carve(h, d, floor_y)
	_brook(h, floor_y)
	var road := CareerMap.line(CareerMap.ROAD)
	_cut(h, d, road, floor_y, CareerMap.ROAD_HALF + 1.0, 0.5, false)
	_cut(h, d, CareerMap.line(CareerMap.WOODS), floor_y, CareerMap.WOODS_HALF, 0.5, true)
	_cut(h, d, CareerMap.line(rim()), floor_y, 1.6, 0.45, true)       # (a bench you can ride, not a ledge)
	_cut(h, d, CareerMap.line(CLIMB), floor_y, 1.6, 0.45, true)
	_seep(h, floor_y)
	_old_off.resize(N * N)
	_old_off.fill(1e6)
	if CareerSeason.dry():
		_old_way(h, d, floor_y)
		_car_pads(h, d)
	return floor_y


static func rim() -> Array:
	var out := RIM.duplicate(true)
	var t := CareerUnit9.top()
	out[-1][2] = t
	out[-2][2] = lerpf(25.4, t, 0.6)
	return out


## Main Street's shelf: level across, from the street to behind the buildings on both sides, with
## the hill cut back behind them.
static func _town(h: PackedFloat32Array, floor_y: float) -> void:
	for j in range(0, int(108.0 + HALF)):
		var z := float(j) - HALF
		var y := floor_y + CareerMap.road_y(z)
		# how far the level ground reaches: the lots, then only the mill's yard, then the road alone
		var west := 31.0
		var east := 37.0
		if z > CareerMap.TOWN_Z[1]:
			var u := smoothstep(CareerMap.TOWN_Z[1], 12.0, z)
			west = lerpf(lerpf(west, 24.0, u), 39.0, smoothstep(8.0, 32.0, z))
			east = lerpf(east, 9.0, u)
		west = lerpf(west, 7.0, smoothstep(96.0, 108.0, z))
		west = lerpf(8.0, west, smoothstep(-232.0, -214.0, z))
		east = lerpf(8.0, east, smoothstep(-232.0, -214.0, z))
		for i in range(0, int(-104.0 + HALF)):
			var x := float(i) - HALF
			var dx := x - CareerMap.STREET_X
			var off := maxf(dx - east, 0.0) if dx > 0.0 else maxf(-dx - west, 0.0)
			var idx := j * N + i
			var g := y
			if off > 0.0:
				var bank := 0.10 * off + 0.032 * off * off          # gentle behind the yards, then the hill
				g = clampf(h[idx], y - bank, y + bank)
				g = lerpf(g, h[idx], smoothstep(18.0, 27.0, off))
			elif z < -232.0:
				g = lerpf(h[idx], y, smoothstep(-256.0, -232.0, z))
			h[idx] = g


## Levels a road across, `half` m each side of its line, with banks up or down to the land.
static func _cut(h: PackedFloat32Array, d: PackedFloat32Array, pts: PackedVector3Array, floor_y: float,
		half: float, bank: float, dirt_road: bool) -> void:
	var near := {}                     # cell -> [distance, height]
	for p in pts:
		var ci := roundi(p.x + HALF)
		var cj := roundi(p.z + HALF)
		for j in range(maxi(cj - REACH, 0), mini(cj + REACH + 1, N)):
			for i in range(maxi(ci - REACH, 0), mini(ci + REACH + 1, N)):
				var q := Vector2(float(i) - HALF - p.x, float(j) - HALF - p.z).length_squared()
				var idx := j * N + i
				if not near.has(idx) or q < near[idx][0]:
					near[idx] = [q, p.y]
	for idx: int in near:
		var dist := sqrt(float(near[idx][0]))
		var off := maxf(dist - half, 0.0)
		var y := floor_y + float(near[idx][1])
		var was := h[idx]
		if off <= 0.0:
			h[idx] = y
		else:
			var free := bank * off + 0.03 * off * off
			h[idx] = lerpf(clampf(was, y - free, y + free), was, smoothstep(10.0, float(REACH) - half - 0.5, off))
		if dirt_road:
			d[idx] = maxf(d[idx], (1.0 - smoothstep(-0.5, 0.9, dist - half)) * 0.92)
		else:
			_off_paved[idx] = minf(_off_paved[idx], dist)
		_road_off[idx] = minf(_road_off[idx], dist - half)


## The brook: down the hollow between the Pit's rim and the spur, under Unit Nine's last gap, into the
## lake. [x, z, y of its bed over the Pit's floor].
static func brook_line() -> Array:
	var b := CareerUnit9.brook()
	var z := CareerUnit9.Z0 + float(b[0])
	var y: float = b[1]
	return [[80.0, z - 130.0, y + 19.0], [83.0, z - 88.0, y + 8.0], [80.0, z - 50.0, y + 3.2], [84.0, z - 20.0, y + 1.0],
		[92.0, z - 3.0, y + 0.2], [104.3, z, y], [118.0, z + 1.0, y - 0.5], [132.0, z + 6.0, -3.6], [146.0, z + 10.0, -4.5]]


static func _brook(h: PackedFloat32Array, floor_y: float) -> void:
	for p in CareerMap.line(brook_line()):
		var ci := roundi(p.x + HALF)
		var cj := roundi(p.z + HALF)
		var by_line := absf(p.x - CareerUnit9.X) < 7.0
		for j in range(maxi(cj - 9, 0), mini(cj + 10, N)):
			for i in range(maxi(ci - 9, 0), mini(ci + 10, N)):
				var off := maxf(Vector2(float(i) - HALF - p.x, float(j) - HALF - p.z).length() - 0.9, 0.0)
				var idx := j * N + i
				h[idx] = minf(h[idx], floor_y + p.y + (1.5 if by_line else 0.75) * off)
				_road_off[idx] = minf(_road_off[idx], off - 0.6)       # (nothing grows in it)


## The old way in (CareerMap.OLD_WAY), ten years grown over: a narrow bench under the leaves, two small
## berms that still hold, earth built up under the log ride. Where it meets the woods road and the
## rim path, theirs stays as it is.
static func _old_way(h: PackedFloat32Array, d: PackedFloat32Array, floor_y: float) -> void:
	const HALF_W := 1.3                # (level that far each side of the line: 0.8 slid you off it, climbing)
	const WIDE := 8
	var pts := CareerMap.line(CareerMap.OLD_WAY)
	var s := PackedFloat32Array([0.0])
	for k in range(1, pts.size()):
		s.append(s[k - 1] + Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length())
	var near := {}                     # cell -> [distance, point]
	for k in pts.size():
		var ci := roundi(pts[k].x + HALF)
		var cj := roundi(pts[k].z + HALF)
		for j in range(cj - WIDE, cj + WIDE + 1):
			for i in range(ci - WIDE, ci + WIDE + 1):
				var q := Vector2(float(i) - HALF - pts[k].x, float(j) - HALF - pts[k].z).length_squared()
				var idx := j * N + i
				if not near.has(idx) or q < near[idx][0]:
					near[idx] = [q, k]
	for idx: int in near:
		var k: int = near[idx][1]
		var a := pts[maxi(k - 1, 0)]
		var b := pts[mini(k + 1, pts.size() - 1)]
		var f := Vector2(b.x - a.x, b.z - a.z).normalized()
		var to := Vector2(float(idx % N) - HALF - pts[k].x, float(idx / N) - HALF - pts[k].z)
		var lat := to.dot(Vector2(-f.y, f.x))                     # + right of the way in
		var dist := sqrt(float(near[idx][0]))
		var off := maxf(dist - HALF_W, 0.0)
		var y := floor_y + pts[k].y
		var free := 0.75 * off + 0.06 * off * off
		var was := h[idx]
		var g := lerpf(clampf(was, y - free, y + free), was, smoothstep(3.5, 7.0, off))
		for m: Array in CareerMap.OLD_BERMS:
			var in_it := smoothstep(float(m[0]), float(m[0]) + 5.0, s[k]) * (1.0 - smoothstep(float(m[1]) - 5.0, float(m[1]), s[k]))
			var up := lat * float(m[2]) - 0.35
			if in_it > 0.0 and up > 0.0:
				g = maxf(g, y + minf(0.13 * up * up, 0.85) * in_it - 0.8 * maxf(up - 3.0, 0.0))
		var keep := smoothstep(-0.2, 0.7, _road_off[idx])
		h[idx] = lerpf(was, g, keep)
		d[idx] = maxf(d[idx], (0.40 * (1.0 - smoothstep(0.1, 0.75, dist)) + 0.16 * (1.0 - smoothstep(-0.2, 0.7, off))) * keep)
		_old_off[idx] = minf(_old_off[idx], dist - HALF_W)


## Level enough to park on: where the cars stand at the farm gate, pulled up on the grass.
static func _car_pads(h: PackedFloat32Array, d: PackedFloat32Array) -> void:
	for c: Array in CareerMap.GATE_CARS:
		var at := Vector2(c[0], c[1])
		var nose := Vector2(-sin(float(c[2])), -cos(float(c[2])))
		var side := Vector2(-nose.y, nose.x)
		var road := 0.0                    # (level with the middle of what's under it)
		for u: float in [-2.2, 0.0, 2.2]:
			for w: float in [-0.9, 0.9]:
				var q := at + nose * u + side * w
				road += h[roundi(q.y + HALF) * N + roundi(q.x + HALF)] / 6.0
		for j in range(roundi(at.y + HALF) - 9, roundi(at.y + HALF) + 10):
			for i in range(roundi(at.x + HALF) - 9, roundi(at.x + HALF) + 10):
				var idx := j * N + i
				var q := Vector2(float(i) - HALF, float(j) - HALF) - at
				var off := Vector2(maxf(absf(q.dot(nose)) - 2.7, 0.0), maxf(absf(q.dot(side)) - 1.5, 0.0)).length()
				if off > 6.0 or _road_off[idx] < 0.0:
					continue
				var free := 0.42 * off
				var keep := maxf(smoothstep(3.0, 6.0, off), 1.0 - smoothstep(0.0, 1.2, _road_off[idx]))
				h[idx] = lerpf(clampf(h[idx], road + 0.04 - free, road + 0.04 + free), h[idx], keep)
				d[idx] = maxf(d[idx], 0.16 * (1.0 - smoothstep(0.0, 1.4, off)))


## The log ride's two ends' line, a point about every metre (its y isn't the ground's: ask the terrain).
static func log_line() -> PackedVector3Array:
	if _log.is_empty():
		var s := 0.0
		var pts := CareerMap.line(CareerMap.OLD_WAY)
		for k in range(1, pts.size()):
			s += Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length()
			if s >= float(CareerMap.OLD_LOG[0]) and s <= float(CareerMap.OLD_LOG[1]):
				_log.append(pts[k])
	return _log


## How high the log's top is over the ground at (x, z), 0 off it: it comes up out of the ground at the
## near end over 2 m, and goes back into it at the far one. Dry season only.
static func log_top(x: float, z: float) -> float:
	const HIGH := 0.27
	var on := log_line()
	if not CareerSeason.dry() or on.size() < 3:
		return 0.0
	var a := Vector2(on[0].x, on[0].z)
	var b := Vector2(on[-1].x, on[-1].z)
	var f := (b - a).normalized()
	var to := Vector2(x, z) - a
	var u := to.dot(f)
	var long := a.distance_to(b)
	if absf(to.dot(Vector2(-f.y, f.x))) > 0.42 or u < -0.01 or u > long + 0.01:
		return 0.0
	return 0.02 + (HIGH - 0.02) * smoothstep(0.0, 2.2, u) * (1.0 - smoothstep(long - 1.6, long, u))


## m from (x, z) to the old way's edge (1e6 when it's not near, or not there).
static func old_off(x: float, z: float) -> float:
	var i := roundi(x + HALF)
	var j := roundi(z + HALF)
	if _old_off.is_empty() or i < 0 or j < 0 or i >= N or j >= N:
		return 1e6
	return _old_off[j * N + i]


## The seep at the bottom of the Pit (the dig's water): a wet hollow by the last landing.
const SEEP := [15.0, -124.0]

static func _seep(h: PackedFloat32Array, floor_y: float) -> void:
	for j in range(-5, 6):
		for i in range(-5, 6):
			var x := roundi(SEEP[0]) + i
			var z := roundi(SEEP[1]) + j
			var idx := int(z + HALF) * N + int(x + HALF)
			var k := 1.0 - smoothstep(1.0, 4.6, Vector2(i, j).length())
			h[idx] = lerpf(h[idx], floor_y - 0.75, k)


# ------------------------------------------------------------------ what grows

## m from (x, z) to the nearest road or path's edge (1e6 when none is near).
static func road_off(x: float, z: float) -> float:
	var i := roundi(x + HALF)
	var j := roundi(z + HALF)
	if _road_off.is_empty() or i < 0 or j < 0 or i >= N or j >= N:
		return 1e6
	return _road_off[j * N + i]


## Inside the town: its street, lots and yards, and the mill's yard.
static func in_town(x: float, z: float) -> bool:
	var dx := x - CareerMap.STREET_X
	if z < 6.0:
		return dx > -33.0 and dx < 39.0
	return z < 104.0 and dx > -42.0 and dx < 12.0


## May the Forest's own plants stand here? Mud season in Vermont: nothing in the town or the cut, few
## evergreens (CareerTrees plants the bare maples and birches), little green on the ground.
static func grows(x: float, z: float, tree: bool) -> bool:
	if in_town(x, z) or road_off(x, z) < (4.0 if tree else 0.6):
		return false
	if in_the_way(x, z, 1.5 if tree else 0.15):
		return false
	var lucky := fposmod(x * 7.13 + z * 3.71, 1.0)
	if CareerPit.is_cut(x, z):
		return not tree and lucky < 0.42                   # (last year's grass and raspberry over the cut)
	if absf(x - CareerUnit9.X) < 9.0 and z > CareerUnit9.Z0 - 8.0 and z < CareerUnit9.Z0 + float(CareerUnit9.layout()["end"]) + 40.0:
		return not tree and lucky < 0.2
	return lucky < (0.22 if tree else 0.52)


## On chapter 2's old way in (or `near` m from its edge), or where its cars park. Never in mud season.
static func in_the_way(x: float, z: float, near: float) -> bool:
	return CareerSeason.dry() and (old_off(x, z) < near or by_cars(x, z))


## Where the cars stand at the farm gate (dry season).
static func by_cars(x: float, z: float) -> bool:
	for c: Array in CareerMap.GATE_CARS:
		if Vector2(x - float(c[0]), z - float(c[1])).length_squared() < 10.5:
			return true
	return false


## Mud season's ground: last year's leaves in the woods, dead matted grass in the town's yards, mud
## along the roads. `c` is the Forest's own colour there.
static func ground_color(x: float, z: float, c: Color, v: float) -> Color:
	var litter := Color(0.43, 0.33, 0.22).lerp(Color(0.31, 0.235, 0.165), clampf(0.5 + v * 1.4, 0.0, 1.0))
	var out := c.lerp(litter, 0.72)
	if in_town(x, z):
		out = Color(0.45, 0.415, 0.26).lerp(Color(0.33, 0.30, 0.18), clampf(0.5 + v * 1.6, 0.0, 1.0))
	var off := road_off(x, z)
	if off < 5.0:
		out = out.lerp(Color(0.26, 0.20, 0.145), (1.0 - smoothstep(0.6, 4.0, off + v * 2.0)) * 0.8)
	return _dry_color(x, z, c, v, off) if CareerSeason.dry() else out


## The same once it's dried out: leaves gone pale, the yards starting to green, dust along the roads.
static func _dry_color(x: float, z: float, c: Color, v: float, off: float) -> Color:
	var k := clampf(0.5 + v * 1.4, 0.0, 1.0)
	var out := c.lerp(Color(0.54, 0.43, 0.29).lerp(Color(0.40, 0.31, 0.205), k), 0.74)
	if in_town(x, z):
		out = Color(0.40, 0.45, 0.20).lerp(Color(0.47, 0.44, 0.25), clampf(0.5 + v * 1.6, 0.0, 1.0))
	elif CareerPit._outside(x, z) > 6.0:                 # (the first green, in patches, where the sun gets in)
		out = out.lerp(Color(0.36, 0.41, 0.19), smoothstep(0.18, 0.5, -v) * 0.42)
	if off < 5.0:
		out = out.lerp(Color(0.56, 0.475, 0.35), (1.0 - smoothstep(0.4, 3.4, off + v * 2.0)) * 0.72)
	var old := old_off(x, z)
	if old < 1.2:                                        # (ten years of leaves lying in the bench)
		out = out.lerp(Color(0.58, 0.44, 0.27), (1.0 - smoothstep(-0.2, 1.0, old)) * 0.72)
	if by_cars(x, z):
		out = out.lerp(Color(0.43, 0.42, 0.24), 0.6)
	return out
