class_name CareerUnit9
extends RefCounted
## Unit Nine, Evan's old line (career/chapter1_slash_pile.md, beat 5): a long run-in, three tabletops
## that get bigger, a gap over the brook and a steep berm landing. It runs south (+z) down a spur
## behind the Pit's back rim, above the lake. Built from the same pieces as the Pit's line; `--unit9-check`
## rides it. The last gap is tight on purpose: rolling comes up short, a pedalled clean run makes it.

const X := 104.3
const Z0 := -178.0                 # its north end: s = 0
const LEN := 330.0
const W := 4.4
const PAD := 10.0
const START_S := 4.0
const END_Y := -1.4                # its lowest ground, m over the Pit's floor (the lake is at -3)
const RUN_OUT := 24.0

## As CareerPit.LINE.
const LINE := [
	["unit9_t1", 6.0, 40.0, 13.0, [0.0, 32.0, 1.1, "table", 0.85, [34.5, 18.0, 1.2, 0.9]]],
	["unit9_t2", 3.2, 24.0, 13.0, [0.0, 37.0, 1.5, "table", 1.15, [39.0, 25.0, 1.2, 1.2]]],
	["unit9_t3", 2.6, 24.0, 14.0, [0.0, 40.0, 1.9, "table", 1.4, [42.0, 29.0, 1.25, 1.35]]],
	["unit9_brook", 2.6, 24.0, 14.0, [0.0, 41.0, 1.8, "step", 1.75, [46.0, 31.0, 1.25, 1.3]]],
]

static var _layout := {}


static func layout() -> Dictionary:
	if _layout.is_empty():
		_layout = CareerPit.build(LINE, LEN, PAD)
	return _layout


static func jump(id: String) -> Dictionary:
	for j: Dictionary in layout()["jumps"]:
		if j["id"] == id:
			return j
	return {}


## Metres along the line, and across it (+ is right, west) / the map point there.
static func s_of(p: Vector3) -> float:
	return p.z - Z0


static func at(s: float, lat := 0.0) -> Vector2:
	return Vector2(X - lat, Z0 + s)


static func home() -> Dictionary:
	var a := at(START_S)
	return {"point": Vector3(a.x, 0.0, a.y), "heading": Vector3(0.0, 0.0, 1.0), "name": "Unit Nine"}


## How high its start is over the Pit's floor.
static func top() -> float:
	return float(layout()["top"]) + END_Y


## Where the brook crosses under the gap: [m along the line, its bed's height over the Pit's floor].
static func brook() -> Array:
	var j := jump("unit9_brook")
	var s := lerpf(float(j["lip"]) + 2.0, float(j["knuckle"]), 0.5)
	return [s, END_Y + float(j["deck"]) - 2.3]


static func carve(h: PackedFloat32Array, d: PackedFloat32Array, floor_y: float) -> void:
	const N := Terrain.N
	const HALF := Terrain.HALF
	var l := layout()
	var p: PackedFloat32Array = l["p"]
	var end: float = l["end"]
	var stop := end + RUN_OUT
	var soft := p.duplicate()
	for k in 3:
		soft = CareerPit._smooth(soft, int(8.0 / CareerPit.STEP))
	var base := floor_y + END_Y
	for j in range(int(Z0 - 40.0 + HALF), int(Z0 + stop + 44.0 + HALF)):
		var s := float(j) - HALF - Z0
		var along := maxf(-s, s - stop)
		var line := base + TutorialCourse.prof_at(p, clampf(s, 0.0, LEN))
		var bed := base + TutorialCourse.prof_at(soft, clampf(s, 0.0, LEN))
		# the berm: a wall that comes up round the lake side of the run-out and closes across its end,
		# turning you back west
		var turn := smoothstep(end - 6.0, end + 6.0, s)
		for i in range(int(X - 52.0 + HALF), int(X + 56.0 + HALF)):
			var x := float(i) - HALF
			var lat := X - x
			var off := maxf(absf(lat) - W * 0.5, 0.0)
			var out := off
			if along > 0.0:
				out = Vector2(off, along).length()
			var idx := j * N + i
			var was := h[idx]
			var g := clampf(was, bed - 0.62 * out, bed + 0.72 * out)
			if out < 14.0:
				g = clampf(g, line - 1.0 * out, line + 0.9 * out)
			if turn > 0.0:
				var wall := Vector2(maxf(-lat - 1.0, 0.0), maxf(s - (stop - 9.0), 0.0) * 1.1).length()
				var up := minf(0.055 * wall * wall, 2.6) * turn - 0.7 * maxf(wall - 9.0, 0.0) - 0.7 * maxf(lat - 3.0, 0.0)
				if up > 0.0:
					g = maxf(g, line + up)
			# (the map's own ground again at the edges of the work)
			var edge := maxf(smoothstep(40.0, 52.0, absf(lat)), smoothstep(26.0, 44.0, along))
			h[idx] = lerpf(g, was, edge)
			if out < 3.0:
				d[idx] = maxf(d[idx], 1.0 - smoothstep(-0.4, 1.2, out))
