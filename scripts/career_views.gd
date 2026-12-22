extends Node
## How many views your clip gets. The user: "make view numbers dynamic based on how clean every trick
## was, your total score, how many attempts it took and everything".
##
## The script's numbers (212, 640, 2,000, 41,000) are what an ordinary run gets. How yours was ridden
## makes it more or less, between LEAST and MOST times that, and it stays with the post: a clip that did
## well in the evening is the one that blows up later. What counts:
##   clean   how square each landing was: straight, upright, level, soft. A jump with a trick in it counts more
##   score   the run's points, counted as the combo score counts them (combo_score.gd)
##   tries   how often you went at the line before it was all there, since he asked for it
##   air     the longest one, and how fast you went: a little
## The story makes one when it asks for a line (watch), and gives the post what it saw (give).
## A post without a run (an old save, a test that skips the riding) gets the script's numbers.
## tools/career_views_check.gd says what it makes of made-up runs.

const LEAST := 0.5
const MOST := 4.5
const LATE := 1.2                  # s after the line's done that a trick still counts (they're paid 0.6 s after landing)
const LINES := {"pit_line": "res://scripts/career_pit.gd", "unit9": "res://scripts/career_unit9.gd"}
## What a run with nothing special in it has: points (Unit Nine's long airs pay a little by themselves), longest
## air (s), top speed (m/s). Measured: 0 / 1.03 / 13.9 at the Pit, 310 / 2.03 / 20.2 on Unit Nine.
const PLAIN := {"pit_line": {"score": 0.0, "air": 1.03, "speed": 13.9}, "unit9": {"score": 310.0, "air": 2.03, "speed": 20.2}}

var career: Career
var main: Node
var line := ""                     # the line being watched ("" none)
var tries := 0
var jumps := {}                    # id -> {clean, tricks}: how each was landed, this run
var tricks: Array[String] = []
var _order: Array = []
var _last := -1                    # the furthest along the line it's got, this try
var _on := false                   # a try's going on
var _off_t := 0.0                  # s since the last one ended
var _done_t := -1.0                # s left for late tricks, once the line's done
var _air := 0.0
var _long := 0.0
var _top := 0.0
var _clean := 1.0                  # the last landing
var _v := Vector3.ZERO             # how it was moving and turned, a tick ago
var _x := Basis()
var _at := ""                      # the jump it was
# the combo, as combo_score.gd keeps it
var _score := 0
var _pts := 0
var _n := 0
var _seen := {}
var _left := 0.0


func _init(c: Career, m: Node) -> void:
	career = c
	main = m
	name = "CareerViews"


func _ready() -> void:
	career.happened.connect(_on_event)
	main.bike.crashed.connect(func(_why: String) -> void: _came_off())
	main.progress.trick_landed.connect(_on_trick)


## From here on, what's ridden is for the camera. Goes on counting where you left off if you quit in between.
func watch(id: String) -> void:
	line = id
	_order = (load(LINES[id]).LINE as Array).map(func(j: Array) -> String: return j[0])
	var was: Dictionary = career.flags.get("tries", {})
	tries = int(was.get("n", 0)) if str(was.get("line", "")) == id else 0
	career.flags.erase("run")
	_on = false
	_off_t = 1.0
	_done_t = -1.0
	_fresh()


func _fresh() -> void:
	jumps = {}
	tricks.clear()
	_last = -1
	_long = 0.0
	_top = 0.0
	_score = 0
	_drop_combo()


func _drop_combo() -> void:
	_pts = 0
	_n = 0
	_seen = {}


# ------------------------------------------------------------------ watching

func _physics_process(dt: float) -> void:
	if line == "":
		return
	var bike = main.bike
	_off_t += dt
	if bike.freeze or bike.is_crashed:
		_air = 0.0
		return
	if bike.grounded[0] or bike.grounded[1]:
		if _air > 0.15:
			_clean = how_clean(_v, _x, bike.avg_normal)
			_long = maxf(_long, _air)
		_air = 0.0
	else:
		_air += dt
	_top = maxf(_top, bike.speed)
	_v = bike.linear_velocity
	_x = bike.global_basis
	if _n > 0 and _air <= 0.08 and main.progress._man_kind == "" and main.progress._land_t <= 0.0:
		_left -= dt
		if _left <= 0.0 or bike.speed < ComboScore.STOP_SPEED:
			_score += _pts * _n
			_drop_combo()
	if _done_t > 0.0:
		_done_t -= dt
		if _done_t <= 0.0:
			line = ""


## 1: straight down the landing, upright, wheels level with it, and soft. v and x: how it was moving and
## turned as it touched; n: the ground.
static func how_clean(v: Vector3, x: Basis, n: Vector3) -> float:
	var fwd := -x.z
	var way := v.slide(n)
	var flat := fwd.slide(n)
	var off := flat.angle_to(way) if way.length() > 2.0 and flat.length() > 0.1 else 0.0
	var over := asin(clampf(absf(x.x.dot(n)), 0.0, 1.0))
	var tipped := asin(clampf(absf(fwd.dot(n)), 0.0, 1.0))
	return (1.0 - smoothstep(deg_to_rad(4.0), deg_to_rad(40.0), off)) \
		* (1.0 - smoothstep(deg_to_rad(6.0), deg_to_rad(50.0), over)) \
		* (1.0 - smoothstep(deg_to_rad(12.0), deg_to_rad(55.0), tipped)) \
		* (1.0 - 0.7 * smoothstep(6.0, 14.0, -v.dot(n)))


func _on_event(what: String, d: Dictionary) -> void:
	if line == "" or _done_t > 0.0:
		return
	match what:
		"jump_landed", "jump_failed":
			var id := str(d.get("id", ""))
			var k := _order.find(id)
			if k < 0:
				return
			if str(d.get("why", "")) == "crash":
				_came_off()
				return
			if not _on or k <= _last:                  # (from the top, or back up to the one that was missed)
				_try()
				if k == 0:
					_fresh()
			_last = k
			if what == "jump_failed":
				jumps.erase(id)
				_at = ""
			else:
				jumps[id] = {"clean": _clean, "tricks": 0}
				_at = id
		"line_cleared":
			if str(d.get("id", "")) == line and not jumps.is_empty():
				_done_t = LATE
				_keep()


func _try() -> void:
	_on = true
	tries += 1
	career.flags["tries"] = {"line": line, "n": tries}


func _came_off() -> void:
	if line == "" or _done_t > 0.0 or _off_t < 0.5:      # (the world and the bike both say so)
		return
	if not _on and main.career_world.get("_line") != line:   # (fell off on the way there)
		return
	if not _on:
		_try()
	_on = false
	_off_t = 0.0
	_fresh()


## Progress.trick_landed: {name, tricks, air, xp}, ridden away from.
func _on_trick(info: Dictionary) -> void:
	if line == "" or not _on:
		return
	var what := str(info.get("name", ""))
	var xp := int(info.get("xp", 0))
	if what == "" or xp <= 0:
		if _n > 0:
			_left = ComboScore.COMBO_WINDOW
		return
	var key := ComboScore._trick_key(what)
	_seen[key] = int(_seen.get(key, 0)) + 1
	_pts += roundi(xp * ComboScore.POINTS / float(_seen[key]))
	_n += 1
	_left = ComboScore.COMBO_WINDOW
	tricks.append(what)
	if jumps.has(_at):
		jumps[_at]["tricks"] = int(jumps[_at]["tricks"]) + int(info.get("tricks", 0))
	if _done_t > 0.0:
		_keep()


## What it comes to, kept in the save until it's posted.
func _keep() -> void:
	var sum := 0.0
	var w := 0.0
	for id: String in jumps:
		var k := 1.0 + float(jumps[id]["tricks"])
		sum += k * float(jumps[id]["clean"])
		w += k
	var run := {"line": line, "clean": sum / maxf(w, 1.0), "score": _score + _pts * _n, "tries": maxi(tries, 1), "air": _long, "speed": _top, "tricks": tricks.duplicate()}
	var was: Dictionary = career.flags.get("run", {})
	run["luck"] = float(was.get("luck", randf_range(0.95, 1.05)))
	run["x"] = times(run)
	career.flags["run"] = run
	career.flags.erase("tries")
	print("career: that run: clean %.2f, %d points %s, try %d, %.2f s in the air, %.1f m/s: %.2f x the views" % [run["clean"], run["score"], tricks, run["tries"], _long, _top, run["x"]])


# ------------------------------------------------------------------ what it's worth

## How many times an ordinary run's views this one gets.
static func times(run: Dictionary) -> float:
	var plain: Dictionary = PLAIN[run["line"]]
	var x := lerpf(0.5, 1.0, float(run["clean"]))
	x *= _points(float(run["score"])) / _points(float(plain["score"]))
	x *= 0.72 + 0.6 / sqrt(float(run["tries"]))          # 1.32 first go, 1.14 the second, 1 at five, 0.85 at twenty
	x *= lerpf(0.95, 1.12, smoothstep(0.85, 1.35, float(run["air"]) / float(plain["air"])))
	x *= lerpf(0.95, 1.08, smoothstep(0.85, 1.25, float(run["speed"]) / float(plain["speed"])))
	return clampf(x * float(run.get("luck", 1.0)), LEAST, MOST)


static func _points(score: float) -> float:
	return 1.0 + 0.85 * log(1.0 + score / 1500.0) / log(2.0)


## The run that's just been ridden goes with post i.
static func give(c: Career, i: int) -> void:
	if c.flags.has("run"):
		c.posts[i]["run"] = c.flags["run"]
		c.flags.erase("run")


## The views post i has, where the script's has `said`.
static func got(c: Career, i: int, said: int) -> int:
	if i < 0 or i >= c.posts.size():
		return said
	return roundi(said * float((c.posts[i].get("run", {}) as Dictionary).get("x", 1.0)))


## "Your clip passed ... views": the last round number.
static func passed(views: int) -> String:
	var by := 100 if views < 1000 else 1000
	return ComboScore._num(maxi(views / by, 1) * by)


## As it's said out loud: "Two hundred".
static func said(views: int) -> String:
	return ["A", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine"][clampi(views / 100, 1, 9) - 1] + " hundred"
