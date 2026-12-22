extends SceneTree
## How many views a run gets (scripts/career_views.gd), with made-up runs and no world. A few seconds:
##   Godot --headless --path . --audio-driver Dummy -s tools/career_views_check.gd
## Saves a career in user://, so give it a scratch APPDATA.

const Views := preload("res://scripts/career_views.gd")

class FakeBike extends Node3D:
	signal crashed(why: String)
	var freeze := false
	var is_crashed := false
	var grounded := [true, true]
	var avg_normal := Vector3.UP
	var speed := 10.0
	var linear_velocity := Vector3(0, 0, -10)

class FakeProgress extends Node:
	signal trick_landed(info: Dictionary)
	var _man_kind := ""
	var _land_t := 0.0

class FakeWorld extends Node:
	var _line := ""

class FakeMain extends Node:
	var bike := FakeBike.new()
	var progress := FakeProgress.new()
	var career_world := FakeWorld.new()

var bad := 0
var m: FakeMain
var c: Career
var v: Node


func _initialize() -> void:
	_go()


func _ok(what: String, good: bool, more: Variant = "") -> void:
	print("VIEWS %s  %s  %s" % ["ok " if good else "BAD", what, more])
	bad += 0 if good else 1


func _run(line: String, clean: float, score: float, tries: int, air := 0.0, speed := 0.0) -> float:
	var p: Dictionary = Views.PLAIN[line]
	return Views.times({"line": line, "clean": clean, "score": score, "tries": tries, "air": air if air > 0.0 else p["air"], "speed": speed if speed > 0.0 else p["speed"]})


## A jump: in the air, down like this, and what the world says about it.
func _jump(id: String, how := "", turned := 0.0) -> void:
	m.bike.grounded = [false, false]
	m.bike.rotation.y = deg_to_rad(turned)
	m.bike.linear_velocity = Vector3(0, -4, -10)
	for k in 60:
		v._physics_process(1.0 / 60.0)
	m.bike.grounded = [true, true]
	v._physics_process(1.0 / 60.0)
	Career.event("jump_landed" if how == "" else "jump_failed", {"id": id, "clean": true} if how == "" else {"id": id, "why": how})


func _trick(what: String, xp: int) -> void:
	m.progress.trick_landed.emit({"name": what, "tricks": 1, "air": 1.0, "xp": xp})


func _wait(s: float) -> void:
	for k in ceili(s * 60.0):
		v._physics_process(1.0 / 60.0)


func _fall() -> void:
	m.bike.crashed.emit("test")
	Career.event("jump_failed", {"id": "unit9_t2", "why": "crash"})      # (the world says so too)
	_wait(1.0)


func _go() -> void:
	c = Career.new()
	root.add_child(c)
	m = FakeMain.new()
	root.add_child(m)
	for n in [m.bike, m.progress, m.career_world]:
		m.add_child(n)
	await process_frame
	# ---- what it's worth
	c.add_post("3", "", "")
	_ok("no run (an old save): the script's numbers", Views.got(c, 0, 212) == 212 and Views.got(c, 0, 41000) == 41000 and Views.got(c, -1, 2000) == 2000)
	for l: String in Views.LINES:
		var usual := _run(l, 0.85, Views.PLAIN[l]["score"], 3)
		_ok("%s: an ordinary run is about the script's" % l, absf(usual - 1.0) < 0.12, usual)
		var best := _run(l, 1.0, 12000.0, 1, 9.0, 99.0)
		var worst := _run(l, 0.0, 0.0, 200, 0.1, 1.0)
		_ok("%s: the best and the worst there is" % l, best <= Views.MOST and best > 4.0 and worst >= Views.LEAST and worst < 0.6, [best, worst])
		var good := true
		for k in 20:
			good = good and _run(l, (k + 1) / 20.0, 900.0, 4) > _run(l, k / 20.0, 900.0, 4)
			good = good and _run(l, 0.8, (k + 1) * 300.0, 4) > _run(l, 0.8, k * 300.0, 4)
			good = good and _run(l, 0.8, 900.0, k + 1) > _run(l, 0.8, 900.0, k + 2)
		_ok("%s: cleaner, more points, fewer tries: always more" % l, good)
	for row: Array in [["sloppy, eighth go", 0.45, 0, 8], ["clean, third go", 0.9, 0, 3], ["clean, first go", 1.0, 0, 1], ["one barspin, second go", 0.9, 600, 2], ["three tricks, first go", 0.95, 5700, 1], ["three tricks, twelfth go", 0.95, 5700, 12]]:
		var x := _run("unit9", row[1], maxf(row[2], 310), row[3])
		print("VIEWS       %-26s %5s that evening, %6s by morning, %7s in chapter 2" % [row[0], ComboScore._num(roundi(640 * x)), ComboScore._num(roundi(2000 * x)), ComboScore._num(roundi(41000 * x))])
	_ok("said out loud", [106, 199, 212, 640, 954].map(Views.said) == ["A hundred", "A hundred", "Two hundred", "Six hundred", "Nine hundred"])
	_ok("the banner", [900, 1740, 2000, 2742, 41000, 56219].map(Views.passed) == ["900", "1,000", "2,000", "2,000", "41,000", "56,000"])
	# ---- how clean
	var down := Vector3(0, -4, -10)
	var turned := func(axis: Vector3, deg: float) -> float: return Views.how_clean(down, Basis(axis, deg_to_rad(deg)), Vector3.UP)
	_ok("landed square", Views.how_clean(down, Basis(), Vector3.UP) > 0.98)
	_ok("turned, laid over, nose down: less, and less again", turned.call(Vector3.UP, 15) < 0.95 and turned.call(Vector3.UP, 30) < 0.4 and turned.call(Vector3.BACK, 30) < 0.7 and turned.call(Vector3.RIGHT, -40) < 0.4,
		[turned.call(Vector3.UP, 15), turned.call(Vector3.UP, 30), turned.call(Vector3.BACK, 30), turned.call(Vector3.RIGHT, -40)])
	_ok("the same landing, harder", Views.how_clean(Vector3(0, -12, -10), Basis(), Vector3.UP) < 0.6)
	# ---- watching: tries, crashes, tricks
	v = Views.new(c, m)
	root.add_child(v)
	v.set_physics_process(false)
	m.career_world._line = "unit9"
	v.watch("unit9")
	_jump("unit9_t1")
	_jump("unit9_t2")
	_ok("on the first go", v.tries == 1)
	_fall()
	_ok("a crash ends it, and counts once", v.tries == 1 and v.jumps.is_empty(), v.tries)
	_jump("unit9_t1")
	_jump("unit9_t2", "short")
	_jump("unit9_t2")
	_ok("again from the top, then back up to the one that was short: two more", v.tries == 3, v.tries)
	_fall()
	_wait(1.0)
	m.bike.crashed.emit("on the run-in")
	_ok("off before the first jump: that was a go too", v.tries == 4, v.tries)
	_wait(1.0)
	m.career_world._line = ""
	m.bike.crashed.emit("on the way up")
	_ok("off on the way back up: it wasn't", v.tries == 4, v.tries)
	m.career_world._line = "unit9"
	c.save()
	c.flags = {}
	c.load_save()
	v.watch("unit9")
	_ok("quit and came back: still four", v.tries == 4, v.tries)
	_jump("unit9_t1")
	_trick("BARSPIN", 60)
	_jump("unit9_t2", "", 25.0)
	_trick("RIGHT WHIP", 4)
	_jump("unit9_t3")
	_jump("unit9_brook")
	Career.event("line_cleared", {"id": "unit9"})
	var r: Dictionary = c.flags["run"]
	_ok("all of it: try five", r["tries"] == 5 and not c.flags.has("tries"), r)
	var one_turned: float = Views.how_clean(down, Basis(Vector3.UP, deg_to_rad(25.0)), Vector3.UP)
	_ok("a jump with a trick in it counts twice", absf(float(r["clean"]) - (2.0 + 2.0 * one_turned + 2.0) / 6.0) < 0.02, r["clean"])
	_ok("points as the combo score counts them: (600 + 40) x 2", int(r["score"]) == 1280, r["score"])
	var before := float(r["x"])
	_wait(0.5)
	_trick("CRANKFLIP", 50)
	_ok("the last jump's trick, paid once you've ridden away", int(c.flags["run"]["score"]) == 3420 and float(c.flags["run"]["x"]) > before, c.flags["run"]["score"])
	_wait(1.0)
	_trick("SUPERMAN", 80)
	_jump("unit9_t1")
	_ok("anything after that doesn't", int(c.flags["run"]["score"]) == 3420 and c.flags["run"]["tries"] == 5)
	# ---- and it goes with the post
	c.save()
	c.load_save()
	c.add_post("6", "", "")
	Views.give(c, 1)
	c.save()
	c.load_save()
	var x := float(c.posts[1]["run"]["x"])
	_ok("it stays with the post, saved and loaded", not c.flags.has("run") and Views.got(c, 1, 2000) == roundi(2000 * x) and Views.got(c, 1, 41000) == roundi(41000 * x) and Views.got(c, 0, 212) == 212, [Views.got(c, 1, 640), Views.got(c, 1, 2000), Views.got(c, 1, 41000)])
	v.watch("unit9")
	Career.event("line_cleared", {"id": "unit9"})
	_ok("a test that skips the riding leaves no run", not c.flags.has("run"))
	print("VIEWS CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	quit(1 if bad else 0)
