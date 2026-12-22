class_name TutorialCourse
extends RefCounted
## The tutorial's own map (a "tutorial" project template on Green Hills; Tutorial opens it): a grass
## field with one lane for each part of the tutorial, each built for what it teaches. Every lane runs
## north (-z, the way you face at a start) from a start at its south end, where Tutorial puts you
## at a set speed, so each jump is hit the same way every time.
##
## A jump is set by its lip angle, the speed it's built for and how long the air it gives is
## (what its trick needs). Its landing is laid along the path a bike really flies at that speed
## (Bike.stock_gravity): a straight slope through the sweet spot, where that speed comes down, a little
## shallower than the flight there, then a circle out onto the flat. How tall the deck is (or a tabletop's table)
## comes out of that. The ground round the lanes grows into a smooth hill (a wide blur of the lanes'
## heights) so the tall decks sit in mounds instead of on stilts.
## TutorialBot rides every part with the game's default controls and checks it (`--tutorial-check`).

const N := Terrain.N
const HALF := Terrain.HALF
const STEP := 0.25                 # m: profile samples along a lane
const BANK := 1.1                  # m per m: the steepest the ground beside a lane gets (~48°)
const SWEET_STRAIGHT := 1.5        # m of landing slope below the sweet spot before the run-out circle
const HILL_R := 22                 # cells: how far the lanes' heights spread into the ground round them

## The lanes, west to east. x: centre line; z0: the start (its south end); len: m; w: rideable width.
## kind "flat": a level dirt pad. "rollers": [start s, height, wavelength, count]. "drop": a deck at
## "deck" m that ends in a straight drop at s = "edge". "berm": in, a 180° banked right turn, back.
## "jumps": a raised run-in (as high as the jumps' landings need) and on it each jump
## [lip s, lip angle, lip height, "table" or "step", air at the sweet spot (s), takeoff], takeoff
## being how the bike leaves that lip from the lane's start, measured (TutorialBot --takeoffs):
## [km/h, degrees up, m past the lip, m of the bike's centre over the lip's top], TAKEOFF_T s into the air.
const LANES := [
	{"id": "basics", "x": -195.7, "z0": 200.0, "len": 390.0, "w": 22.0, "kind": "flat"},
	{"id": "berm", "x": -151.7, "z0": 200.0, "len": 150.0, "w": 6.0, "kind": "berm"},
	{"id": "rollers", "x": -94.7, "z0": 200.0, "len": 260.0, "w": 7.0, "kind": "rollers",
		"rollers": [16.0, 0.55, 8.0, 8]},
	{"id": "small", "x": -49.7, "z0": 200.0, "len": 300.0, "w": 7.0, "kind": "jumps",
		"jumps": [[34.0, 22.0, 0.9, "table", 0.6, [29.6, 5.5, 1.36, 0.66]]]},
	{"id": "medium", "x": 0.3, "z0": 200.0, "len": 300.0, "w": 8.0, "kind": "jumps",
		"jumps": [[40.0, 40.0, 2.0, "table", 1.2, [37.7, 28.8, 1.26, 1.23]]]},
	{"id": "scrub", "x": 50.3, "z0": 200.0, "len": 280.0, "w": 8.0, "kind": "jumps",
		"jumps": [[34.0, 36.0, 1.2, "table", 0.95, [35.3, 19.6, 1.16, 0.90]]]},
	{"id": "big", "x": 104.3, "z0": 200.0, "len": 340.0, "w": 9.0, "kind": "jumps",
		"jumps": [[44.0, 46.0, 2.4, "table", 1.6, [43.5, 37.1, 1.25, 1.49]]]},
	{"id": "manual", "x": 160.3, "z0": 200.0, "len": 390.0, "w": 7.0, "kind": "flat"},
	{"id": "drop", "x": 212.3, "z0": 200.0, "len": 260.0, "w": 7.0, "kind": "drop", "deck": 1.6, "edge": 40.0},
]
const BERM_R := 13.0               # m: the berm's turn radius (centre line)
const BERM_IN := 70.0              # m of straight before the turn
const BERM_BANK := 38.0            # deg at the middle of the turn

## Where each part starts: id -> [m along its lane, km/h]. A jump's start is ~22 m before its lip, too
## short to pedal much speed on, at the speed (coasting) that leaves the lip the way its takeoff was
## measured (TutorialBot --takeoffs). The lanes' centre lines are off the 1 m
## grid's lines: a wheel's ray straight down onto a vertex of the ground's collision can miss it for a tick.
const STARTS := {
	"basics": [4.0, 0.0],
	"berm": [4.0, 24.0],
	"rollers": [4.0, 22.0],
	"small": [12.0, 38.4],
	"medium": [18.0, 52.0],
	"scrub": [12.0, 48.9],
	"big": [22.0, 59.5],
	"manual": [4.0, 22.0],
	"drop": [18.0, 22.0],
}


## What each part is called on its start flag (the start wheel lists them).
const NAMES := {
	"basics": "Tutorial: the basics", "berm": "Tutorial: berm", "rollers": "Tutorial: rollers",
	"small": "Tutorial: first jumps", "medium": "Tutorial: step-down", "scrub": "Tutorial: scrub table",
	"big": "Tutorial: big step-down", "manual": "Tutorial: manual pad", "drop": "Tutorial: drop",
}


## The course's start flags (Workshop "spawns"), one per part.
static func start_flags(heights: PackedFloat32Array = PackedFloat32Array()) -> Array:
	var out: Array = []
	for id: String in STARTS:
		var st := start(id, heights)
		st["name"] = NAMES[id]
		out.append(st)
	return out


## Where you start on the course when it's just a map (R, the trail start): the basics pad.
static func home() -> Dictionary:
	var st := start("basics")
	return {"point": st["point"], "heading": st["heading"], "name": "Tutorial course"}


static func lane(id: String) -> Dictionary:
	for l: Dictionary in LANES:
		if l["id"] == id:
			return l
	return {}


## Map position (x, z) s metres along a straight lane from its start, `lat` to the east.
static func at(id: String, s: float, lat := 0.0) -> Vector2:
	var l := lane(id)
	return Vector2(float(l["x"]) + lat, float(l["z0"]) - s)


## How far along a straight lane a map point is (m from its start).
static func s_of(id: String, z: float) -> float:
	return float(lane(id)["z0"]) - z


static func start(id: String, heights: PackedFloat32Array = PackedFloat32Array()) -> Dictionary:
	var st: Array = STARTS[id]
	var xz := at(id, float(st[0]))
	var y := 0.0
	if heights.size() == N * N:
		y = heights[clampi(roundi(xz.y + HALF), 0, N - 1) * N + clampi(roundi(xz.x + HALF), 0, N - 1)]
	return {"point": Vector3(xz.x, y, xz.y), "heading": Vector3(0.0, 0.0, -1.0), "speed": float(st[1])}


# ---------------------------------------------------------------- the ground

## [heights, dirt] for the whole map.
static func ground() -> Array:
	var lane_h := PackedFloat32Array()
	lane_h.resize(N * N)
	var lane_d := PackedFloat32Array()          # m outside a lane's rideable width (0 on it; 1e6 = no lane near)
	lane_d.resize(N * N)
	lane_d.fill(1e6)
	for l: Dictionary in LANES:
		if l["kind"] == "berm":
			_berm(lane_h, lane_d, l)
		else:
			_straight(lane_h, lane_d, l, profile(l))
	# the field: slow low rolls, and the lanes' heights spread round them into a smooth hill
	var hill := _hill(lane_h, lane_d)
	var h := PackedFloat32Array()
	h.resize(N * N)
	var d := PackedFloat32Array()
	d.resize(N * N)
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var x := float(i) - HALF
			var idx := j * N + i
			var field := 0.6 * sin(x * 0.019 + 1.1) * cos(z * 0.023) + 0.35 * sin(z * 0.041 + x * 0.011)
			field = maxf(field, hill[idx])
			var off := lane_d[idx]
			if off <= 0.0:
				h[idx] = lane_h[idx]
			elif off < 1e5:
				# the ground beside a lane: no steeper than BANK up or down from its edge
				var lh := lane_h[idx]
				h[idx] = clampf(field, lh - BANK * off, lh + BANK * off)
			else:
				h[idx] = field
			d[idx] = 1.0 - smoothstep(-0.5, 1.5, off)
	return [h, d]


## The lanes' heights spread out (a wide box blur of them, weighted by how much lane is near),
## kept a little under them: the hill they sit in.
static func _hill(lane_h: PackedFloat32Array, lane_d: PackedFloat32Array) -> PackedFloat32Array:
	var wsum := PackedFloat32Array()
	wsum.resize(N * N)
	var hsum := PackedFloat32Array()
	hsum.resize(N * N)
	for idx in N * N:
		if lane_d[idx] <= 3.0:
			wsum[idx] = 1.0
			hsum[idx] = lane_h[idx]
	wsum = _blur(_blur(wsum, HILL_R), HILL_R)
	hsum = _blur(_blur(hsum, HILL_R), HILL_R)
	var out := PackedFloat32Array()
	out.resize(N * N)
	for idx in N * N:
		var w := wsum[idx]
		if w > 0.0005:
			out[idx] = hsum[idx] / w * smoothstep(0.0, 0.12, w) * 0.8
	return out


## Box blur of radius r cells, one pass along x then one along z (running sums).
static func _blur(src: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(N * N)
	var inv := 1.0 / float(2 * r + 1)
	for j in N:
		var acc := 0.0
		var row := j * N
		for i in range(-r, r + 1):
			acc += src[row + clampi(i, 0, N - 1)]
		for i in N:
			tmp[row + i] = acc * inv
			acc += src[row + clampi(i + r + 1, 0, N - 1)] - src[row + clampi(i - r, 0, N - 1)]
	var out := PackedFloat32Array()
	out.resize(N * N)
	for i in N:
		var acc := 0.0
		for j in range(-r, r + 1):
			acc += tmp[clampi(j, 0, N - 1) * N + i]
		for j in N:
			out[j * N + i] = acc * inv
			acc += tmp[clampi(j + r + 1, 0, N - 1) * N + i] - tmp[clampi(j - r, 0, N - 1) * N + i]
	return out


## A straight lane: level across its width at its profile's height (lane_h), and how far each cell
## round it is outside that width (lane_d; the nearest lane wins).
static func _straight(lane_h: PackedFloat32Array, lane_d: PackedFloat32Array, l: Dictionary,
		p: PackedFloat32Array) -> void:
	var x0 := float(l["x"])
	var z0 := float(l["z0"])
	var half_w := float(l["w"]) * 0.5
	var length := float(l["len"])
	var reach := half_w + 14.0
	for j in range(maxi(int(z0 - length - reach + HALF), 0), mini(int(z0 + reach + HALF) + 1, N)):
		var z := float(j) - HALF
		var s := z0 - z
		var along := maxf(-s, s - length)              # m past either end (<= 0 between them)
		var top := prof_at(p, clampf(s, 0.0, length))
		for i in range(maxi(int(x0 - reach + HALF), 0), mini(int(x0 + reach + HALF) + 1, N)):
			var x := float(i) - HALF
			var off := maxf(absf(x - x0) - half_w, 0.0)
			if along > 0.0:
				off = Vector2(off, along).length()      # round the ends
			var idx := j * N + i
			if off < lane_d[idx]:
				lane_d[idx] = off
				lane_h[idx] = top


## The berm lane: straight in, a 180° banked turn to the right, straight back out south. Its height
## across is the bank, a straight slope turning about the lane's centre (dug in on the inside, built
## up on the outside, the way berms are made), so riding the middle stays level all the way round.
static func _berm(lane_h: PackedFloat32Array, lane_d: PackedFloat32Array, l: Dictionary) -> void:
	var pts := berm_path()
	var half_w := float(l["w"]) * 0.5
	var bank := tan(deg_to_rad(BERM_BANK))
	var best := PackedFloat32Array()
	best.resize(N * N)
	best.fill(1e9)
	var total := pts.size()
	var reach := half_w + 14.0
	for k in total:
		var c: Vector3 = pts[k]                  # x, z, how far into the bank (0..1)
		var nxt: Vector3 = pts[mini(k + 1, total - 1)]
		var prv: Vector3 = pts[maxi(k - 1, 0)]
		var dir := Vector2(nxt.x - prv.x, nxt.y - prv.y).normalized()
		var left := Vector2(dir.y, -dir.x)        # the rider's left: the outside of a right turn
		for j in range(maxi(int(c.y - reach + HALF), 0), mini(int(c.y + reach + HALF) + 1, N)):
			for i in range(maxi(int(c.x - reach + HALF), 0), mini(int(c.x + reach + HALF) + 1, N)):
				var off := Vector2(float(i) - HALF - c.x, float(j) - HALF - c.y)
				var dd := off.length_squared()
				var idx := j * N + i
				if dd >= best[idx]:
					continue
				best[idx] = dd
				var lat := off.dot(left)             # + = outside
				lane_d[idx] = maxf(absf(lat) - half_w, 0.0)
				lane_h[idx] = clampf(lat, -half_w, half_w) * bank * c.z


## The berm lane's centre line every 0.5 m: Vector3(x, z, bank 0..1).
static func berm_path() -> Array:
	var l := lane("berm")
	var x0 := float(l["x"])
	var z0 := float(l["z0"])
	var out: Array = []
	var s := 0.0
	while s <= BERM_IN:
		out.append(Vector3(x0, z0 - s, smoothstep(BERM_IN - 16.0, BERM_IN, s)))
		s += 0.5
	var cx := x0 + BERM_R
	var cz := z0 - BERM_IN
	var arc := PI * BERM_R
	var a := 0.5
	while a < arc:
		var th := a / BERM_R                       # round the north end, west side to east side
		out.append(Vector3(cx - BERM_R * cos(th), cz - BERM_R * sin(th), 1.0))
		a += 0.5
	var back := 0.0
	while back <= BERM_IN:
		out.append(Vector3(x0 + 2.0 * BERM_R, cz + back, 1.0 - smoothstep(0.0, 16.0, back)))
		back += 0.5
	return out


# ---------------------------------------------------------------- profiles

## Heights along a straight lane's centre, every STEP m from its start.
static func profile(l: Dictionary) -> PackedFloat32Array:
	var n := int(float(l["len"]) / STEP) + 1
	var p := PackedFloat32Array()
	p.resize(n)
	match String(l["kind"]):
		"rollers":
			var r: Array = l["rollers"]
			for k in n:
				var s := k * STEP - float(r[0])
				if s >= 0.0 and s <= float(r[2]) * int(r[3]):
					p[k] = float(r[1]) * 0.5 * (1.0 - cos(TAU * s / float(r[2])))
		"jumps":
			var deck := deck_of(l)
			p.fill(deck)
			for jmp: Array in l["jumps"]:
				_jump(p, deck, jmp)
		"drop":
			var deck := float(l["deck"])
			for k in n:
				p[k] = deck if k * STEP < float(l["edge"]) else 0.0
	return p


## A jump lane's run-in height: as high as its deepest landing needs (the flat at the end at 0).
static func deck_of(l: Dictionary) -> float:
	var deck := 0.0
	for jmp: Array in l["jumps"]:
		deck = maxf(deck, -float(design(jmp)["floor"]) - float(jmp[2]))
	return deck


## How high the bike's centre rides over the ground (m, on the flat).
const RIDE_H := 0.41
const TAKEOFF_T := 0.1             # s into the air the measured takeoff is from (both wheels well off)
const CHORD_EASE := 10.0           # deg the landing above the sweet spot is shallower than the flight there (at most): nearer how the bike comes down
const WHEEL_BACK := 0.6            # m: the rear axle behind the bike's centre
const CLEAR := 0.25                # m the rear wheel stays over the jump until the landing


## A jump's numbers from its spec, heights relative to its lip's top and distances from the lip:
## the flight of the bike's centre ("path", [x, y] every 1/60 s), the sweet spot on the ground (x, y,
## the flight's angle a there), the chord slope c from the knuckle down to it (shallow enough to stay
## under the flight all the way), the run-out circle (r, arc_h), how far below the lip the flat after
## it is ("floor"), and the speed it lands at.
static func design(jmp: Array) -> Dictionary:
	var to: Array = jmp[5]
	var ang := deg_to_rad(float(to[1]))
	var v := float(to[0]) / 3.6
	var vx := v * cos(ang)
	var vy := v * sin(ang)
	var x := float(to[2])
	var y := float(to[3])
	var t := TAKEOFF_T
	var dt := 1.0 / 240.0
	var path := PackedVector2Array([Vector2(x, y)])
	var k := 0
	while t < float(jmp[4]):
		vy -= Bike.stock_gravity(vy) * dt
		x += vx * dt
		y += vy * dt
		t += dt
		k += 1
		if k % 4 == 0:
			path.append(Vector2(x, y))
	var a := atan2(-vy, vx)
	var gy := y - RIDE_H / cos(a)            # (the wheels touch down RIDE_H under the centre, square to the slope)
	var speed := Vector2(vx, vy).length()
	var d := {"x": x, "y": gy, "a": a, "path": path, "land_kmh": speed * 3.6}
	# the landing is one straight slope at the chord's angle, through the sweet spot and on below it
	# (never steeper below it: a landing that bends down kicks a fast bike off it), then the run-out
	var c := chord(d, 0.0 if jmp[3] == "table" else -float(jmp[2]))
	var r := clampf(speed * speed / (1.6 * Bike.GRAVITY), 10.0, 24.0)    # the run-out at ~1.6 g
	var arc_h := r * (1.0 - cos(c))
	d.merge({"c": c, "r": r, "arc_h": arc_h, "floor": gy - SWEET_STRAIGHT - arc_h})
	return d


## The landing's slope above the sweet spot (radians): as near the flight's angle there as it can be
## (CHORD_EASE shallower to start) while the bike's rear wheel, WHEEL_BACK behind its centre, stays
## CLEAR over the table and the slope until it comes down near the sweet spot. Shallower moves the
## knuckle back towards the lip.
static func chord(dz: Dictionary, table: float) -> float:
	var a: float = dz["a"]
	var sx: float = dz["x"]
	var sy: float = dz["y"]
	var path: PackedVector2Array = dz["path"]
	var c := a - deg_to_rad(CHORD_EASE)
	while c > deg_to_rad(12.0):
		var kx := sx - (table - sy) / tan(c)
		var ok := true
		for q in path:
			if q.x > sx - 1.2:
				break
			var rx := q.x - WHEEL_BACK
			var ground := table if rx < kx else sy + (sx - rx) * tan(c)
			if q.y - RIDE_H - CLEAR < ground:
				ok = false
				break
		if ok:
			return c
		c -= deg_to_rad(0.5)
	return c


## One jump into a lane's profile: a round transition up from the deck to the lip; a table at the lip's
## height or (a step-down) the lip's back falling to the deck; the landing: one straight slope from the
## knuckle down through the sweet spot under the flight (SWEET_STRAIGHT m on below it), then the
## run-out circle onto the flat.
static func _jump(p: PackedFloat32Array, deck: float, jmp: Array) -> void:
	var lip_s := float(jmp[0])
	var ang := deg_to_rad(float(jmp[1]))
	var lip_h := float(jmp[2])
	var step: bool = jmp[3] == "step"
	var dz := design(jmp)
	var top := deck + lip_h
	var floor_h := top + float(dz["floor"])
	# the transition: a circle that leaves the deck flat and reaches the lip at `ang`
	var r := lip_h / (1.0 - cos(ang))
	var t_len := r * sin(ang)
	for k in p.size():
		var s := k * STEP
		var u := s - (lip_s - t_len)
		if u >= 0.0 and s <= lip_s:
			p[k] = deck + r - sqrt(maxf(r * r - u * u, 0.0))
	var table := deck if step else top
	var sweet_x: float = dz["x"]
	var sweet_y: float = top + float(dz["y"])
	var c: float = dz["c"]
	var m := tan(c)
	var knuckle := sweet_x - (table - sweet_y) / tan(c)
	var out_r: float = dz["r"]
	var arc_from := sweet_x + SWEET_STRAIGHT / m
	var arc_len := out_r * sin(c)
	var end_k := int((lip_s + arc_from + arc_len) / STEP) + 1
	for k in range(int(lip_s / STEP) + 1, mini(end_k, p.size())):
		var s := k * STEP - lip_s
		var hh := floor_h
		if s < knuckle:
			if step:
				hh = maxf(deck, top - s * 1.6)          # the back of the lip falls to the deck
			else:                                     # the table, its lip edge and knuckle rounded a little
				hh = table - 0.12 * smoothstep(0.0, 0.8, s) * (1.0 - smoothstep(knuckle - 1.2, knuckle, s))
		elif s <= sweet_x:
			hh = sweet_y + (sweet_x - s) * tan(c)
		elif s <= arc_from:
			hh = sweet_y - m * (s - sweet_x)
		else:
			var u := arc_from + arc_len - s
			hh = floor_h + out_r - sqrt(maxf(out_r * out_r - u * u, 0.0))
		p[k] = hh
	for k in range(mini(end_k, p.size()), p.size()):
		p[k] = minf(p[k], floor_h)                 # on at the flat after it


## Height of the profile at s (straight between samples).
static func prof_at(p: PackedFloat32Array, s: float) -> float:
	var f := clampf(s / STEP, 0.0, float(p.size() - 1))
	var k := int(f)
	return lerpf(p[k], p[mini(k + 1, p.size() - 1)], f - k)
