class_name CareerPit
extends RefCounted
## Career mode, chapter 1: the Pit's ground (career/PLAN.md, track B). A bowl dug into the Forest
## world's own land (Terrain.career_map = "pit"), with the first line down the middle of it: a
## roll-in, an easy kicker, a longer table, then the step-down whose lip is still wet in beat 2.
## The line runs north (-z). It's built to be ridden without pedalling: every roll-in drops far
## enough to bring the speed its jump needs (CareerPitBot measures it, `--pit-check`).
## Jumps are TutorialCourse's (the same lip and landing shapes, laid under the real flight).

const N := Terrain.N
const HALF := Terrain.HALF
const STEP := TutorialCourse.STEP
const X := 0.3                     # the line's centre (off the 1 m grid's lines, see TutorialCourse.STARTS)
const Z0 := 96.0                   # its south end: s = 0
const LEN := 230.0                 # m of profile
const W := 4.6                     # rideable width
const PAD := 11.0                  # m of level ground at the top, where you start
const START_S := 5.0
const RUN_OUT := 16.0              # m of flat after the last landing, before the bowl's far side climbs
const FAR_SIDE := 0.42             # how much of the bowl's height its far end climbs back up
const BANK := 1.1                  # steepest ground beside the line (m per m)

## The line, top to bottom: [id, roll-in drop (m), roll-in length (m), level run to the lip's foot (m),
## jump as in TutorialCourse.LANES]. The jump's lip place is filled in by layout().
const LINE := [
	["pit_kicker", 6.2, 27.0, 14.0, [0.0, 22.0, 0.9, "table", 0.6, [29.0, 6.0, 1.35, 0.66]]],
	["pit_table", 5.6, 26.0, 13.0, [0.0, 36.0, 1.2, "table", 1.15, [39.5, 25.2, 1.15, 1.05]]],
	["pit_stepdown", 2.3, 20.0, 13.0, [0.0, 36.0, 1.2, "step", 1.4, [39.6, 25.8, 1.21, 1.09]]],
]

static var _layout := {}


## The line's profile and where everything on it is: {"p": heights every STEP m (0 = the bowl's
## floor), "top": the start's height, "jumps": [{"id", "lip", "foot", "knuckle", "sweet", "end", "y"}], "end"}.
static func layout() -> Dictionary:
	if _layout.is_empty():
		_layout = build(LINE, LEN, PAD)
	return _layout


## The same for any line of jumps (Unit Nine's too, CareerUnit9).
static func build(line: Array, length: float, pad: float) -> Dictionary:
	var n := int(length / STEP) + 1
	var p := PackedFloat32Array()
	p.resize(n)
	var h := 0.0
	var s := pad
	var jumps: Array = []
	for part: Array in line:
		var drop := float(part[1])
		var over := float(part[2])
		for k in range(int(s / STEP), n):
			var u := clampf((k * STEP - s) / over, 0.0, 1.0)
			p[k] = h - drop * (0.5 - 0.5 * cos(PI * u))
		h -= drop
		var jmp: Array = (part[4] as Array).duplicate()
		var ang := deg_to_rad(float(jmp[1]))
		var lip_h := float(jmp[2])
		var foot := s + over + float(part[3])
		jmp[0] = snappedf(foot + lip_h / (1.0 - cos(ang)) * sin(ang), 1.0)      # (on a grid row: a crisp lip)
		TutorialCourse._jump(p, h, jmp)
		var d := TutorialCourse.design(jmp)
		var m := tan(float(d["c"]))
		var lip := float(jmp[0])
		var table := -lip_h if jmp[3] == "step" else 0.0
		jumps.append({"id": part[0], "table": jmp[3] == "table", "lip": lip, "foot": foot, "y": h + lip_h, "deck": h,
			"knuckle": lip + float(d["x"]) - (table - float(d["y"])) / m, "sweet": lip + float(d["x"]),
			"end": lip + float(d["x"]) + TutorialCourse.SWEET_STRAIGHT / m})
		h += lip_h + float(d["floor"])
		s = lip + float(d["x"]) + TutorialCourse.SWEET_STRAIGHT / m + float(d["r"]) * sin(float(d["c"])) + 2.0
	for k in n:
		p[k] -= h
	for j: Dictionary in jumps:
		j["y"] = float(j["y"]) - h
		j["deck"] = float(j["deck"]) - h
	return {"p": p, "top": -h, "jumps": jumps, "end": s}


static func jump(id: String) -> Dictionary:
	for j: Dictionary in layout()["jumps"]:
		if j["id"] == id:
			return j
	return {}


## Metres along the line of a map point / the map point s metres along it (lat: + is east, right).
static func s_of(p: Vector3) -> float:
	return Z0 - p.z


static func at(s: float, lat := 0.0) -> Vector2:
	return Vector2(X + lat, Z0 - s)


static func home() -> Dictionary:
	var a := at(START_S)
	return {"point": Vector3(a.x, 0.0, a.y), "heading": Vector3(0.0, 0.0, -1.0), "name": "The Pit"}


## Inside the clear-cut (no standing timber): the bowl and a strip round it.
static func is_cut(x: float, z: float) -> bool:
	return _outside(x, z) < 6.0


## Metres outside the bowl's rim (0 inside it).
static func _outside(x: float, z: float) -> float:
	var end := Z0 - float(layout()["end"]) - RUN_OUT - 34.0
	var dx := maxf(absf(x - X) - 56.0, 0.0)
	var dz := maxf(maxf(z - (Z0 + 14.0), end - z), 0.0)
	return Vector2(dx, dz).length()


## Digs the Pit into the land (heights and dirt are the Forest world's own, before any trail).
## Returns how high the bowl's floor is.
static func carve(h: PackedFloat32Array, d: PackedFloat32Array, water: float) -> float:
	var l := layout()
	var p: PackedFloat32Array = l["p"]
	var top: float = l["top"]
	var end: float = l["end"]
	# the rim sits at the land's own height round it, but high enough to keep the floor dry
	var sum := 0.0
	var cnt := 0
	for j in range(0, N, 8):
		for i in range(0, N, 8):
			var o := _outside(i - HALF, j - HALF)
			if o > 0.0 and o < 30.0:
				sum += h[j * N + i]
				cnt += 1
	var floor_y := maxf(sum / maxi(cnt, 1) - top, water + 3.0)
	# the bowl follows the line down, without its jumps
	var soft := p.duplicate()
	for pass_i in 3:
		soft = _smooth(soft, int(9.0 / STEP))
	var rough := FastNoiseLite.new()
	rough.seed = 409
	rough.frequency = 0.045
	rough.fractal_octaves = 3
	for j in N:
		var z := float(j) - HALF
		var s := Z0 - z
		var along := maxf(-s, s - (end + RUN_OUT))
		var line := TutorialCourse.prof_at(p, clampf(s, 0.0, LEN))
		var bed := TutorialCourse.prof_at(soft, clampf(s, 0.0, LEN))
		var close := smoothstep(end + RUN_OUT, end + RUN_OUT + 34.0, s)       # the far side
		for i in N:
			var x := float(i) - HALF
			var o := _outside(x, z)
			if o > 60.0:
				continue
			var idx := j * N + i
			var ax := absf(x - X)
			var side := smoothstep(9.0, 54.0, ax) * lerpf(1.0, 0.75, close)
			var ground := lerpf(bed - 0.25, top, maxf(side, close * FAR_SIDE)) + rough.get_noise_2d(x, z) * 1.6 * smoothstep(3.0, 16.0, ax)
			ground = lerpf(ground + floor_y, h[idx], smoothstep(0.0, 60.0, o))
			var off := maxf(ax - W * 0.5, 0.0)
			if along > 0.0:
				off = Vector2(off, along).length()
			if off < 16.0:
				ground = clampf(ground, floor_y + line - BANK * off, floor_y + line + BANK * off)
			h[idx] = ground
			# a ragged edge, not a ruled one
			var n := rough.get_noise_2d(x * 3.1, z * 3.1)
			d[idx] = 1.0 - smoothstep(-0.4 + n * 0.5, 1.3 + n * 0.9, off)
	_dug(h, d, floor_y, rough)
	return floor_y


## Where the dirt for the jumps came from: shallow holes off to the side, bare round the edges, and
## the ground round each jump scuffed bare by feet and pushed bikes. (Clear of where Lucas rides
## round the table and the step-down, and of the dig's pile and seep on the step-down's left.)
static func _dug(h: PackedFloat32Array, d: PackedFloat32Array, floor_y: float, rough: FastNoiseLite) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1709
	for j: Dictionary in layout()["jumps"]:
		var s0 := float(j["foot"]) - 4.0
		var s1 := float(j["end"]) + 4.0
		# scuffed: bare dark soil a few metres either side of the jump
		for jj in range(int(HALF + Z0 - s1), int(HALF + Z0 - s0) + 1):
			for i in range(int(HALF + X - 8.0), int(HALF + X + 8.0) + 1):
				var idx := jj * N + i
				var ax := absf(float(i) - HALF - X)
				var u := 1.0 - smoothstep(2.6, 6.5 + rough.get_noise_2d(float(i) * 2.0, float(jj) * 2.0) * 2.5, ax)
				d[idx] = maxf(d[idx], 0.46 * u)
		# the holes
		var holes := 3 if j["id"] == "pit_kicker" else 2
		for k in holes:
			var side := -1.0 if k % 2 == 0 else 1.0
			if j["id"] == "pit_stepdown":
				side = 1.0
			var at := at(lerpf(s0, s1, (k + 0.5) / float(holes)) + rng.randf_range(-3.0, 3.0), side * rng.randf_range(14.0, 17.5))
			var r := rng.randf_range(2.2, 3.4)
			var deep := rng.randf_range(0.45, 0.85)
			for jj in range(int(at.y + HALF - r - 2.0), int(at.y + HALF + r + 3.0)):
				for i in range(int(at.x + HALF - r - 2.0), int(at.x + HALF + r + 3.0)):
					var q := Vector2(float(i) - HALF - at.x, (float(jj) - HALF - at.y) * 0.8)
					var e := q.length() / r + rough.get_noise_2d(float(i) * 4.0, float(jj) * 4.0) * 0.25
					var idx := jj * N + i
					h[idx] -= deep * (1.0 - smoothstep(0.55, 1.0, e))
					d[idx] = maxf(d[idx], 0.5 * (1.0 - smoothstep(0.85, 1.35, e)))


static func _smooth(a: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(a.size())
	var acc := 0.0
	for k in range(-r, r + 1):
		acc += a[clampi(k, 0, a.size() - 1)]
	for k in a.size():
		out[k] = acc / float(2 * r + 1)
		acc += a[mini(k + r + 1, a.size() - 1)] - a[maxi(k - r, 0)]
	return out
