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
	var lucky := fposmod(x * 7.13 + z * 3.71, 1.0)
	if CareerPit.is_cut(x, z):
		return not tree and lucky < 0.42                   # (last year's grass and raspberry over the cut)
	if absf(x - CareerUnit9.X) < 9.0 and z > CareerUnit9.Z0 - 8.0 and z < CareerUnit9.Z0 + float(CareerUnit9.layout()["end"]) + 40.0:
		return not tree and lucky < 0.2
	return lucky < (0.22 if tree else 0.52)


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
	return out
