extends SceneTree
## Chapter 2's land, checked without a window, a part at a time (they can go side by side, each with
## its own APPDATA; each is under a minute):
##   Godot --headless --audio-driver Dummy --path . -s tools/career_land_check.gd -- --part <part> <what it needs>
##   mud                                      chapter 1's land is bit for bit what's live (MUD below)
##   ride   --pit --season dry [--from m] [--top m/s]   a bot on the real bike rides the old way in
##   traffic / way  --pit --season dry        the three cars: gaps, parked cars; you standing in the road
##   can    --pit --season dry --damage       the run-out's can flattens the back tire; the drone stays with you
##   flags  --pit --season dry                everything the story turns on goes away again, and leaves the ground as it was
##   turn   --career --season-check           the season changes with a save, both ways round
## Prints LAND ok / BAD lines, then LAND CHECK: ALL OK or how many are BAD (the exit code too).

## Terrain heights, dirt, ground colours, what may grow where: with no season flag. If chapter 1's
## map is meant to change, put the new numbers here.
const MUD := [1788849232, 794903420, 342091508, 919442884]

var main: Node
var bad := 0
var falls: PackedStringArray = []       # every crash, and where


func _init() -> void:
	_go.call_deferred()


func _arg(k: String, d: String) -> String:
	var a := OS.get_cmdline_user_args()
	return a[a.find(k) + 1] if a.has(k) and a.find(k) + 1 < a.size() else d


func _ok(what: String, good: bool) -> void:
	print("LAND %s  %s" % ["ok " if good else "BAD", what])
	bad += int(not good)


func _go() -> void:
	var part := _arg("--part", "")
	if part == "mud":
		_mud()
	elif part in ["ride", "traffic", "way", "can", "flags", "turn"]:
		if await _start():
			await call("_" + part)
	else:
		_ok("no such part: '%s'" % part, false)
	print("LAND CHECK %s: %s" % [part, "ALL OK" if bad == 0 else "%d BAD" % bad])
	quit(1 if bad else 0)


func _start() -> bool:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	return await _ready_to_ride()


func _ready_to_ride() -> bool:
	for k in 6000:
		await process_frame
		main = current_scene
		if main and main.get("career_world") and main.career_world.foot and not LoadingScreen.up and main.bike and (not main.bike.freeze or _arg("--part", "") == "turn"):
			if not main.bike.crashed.is_connected(_fell):
				main.bike.crashed.connect(_fell)
			return true
	_ok("the map came up", false)
	return false


func _fell(why: String) -> void:
	falls.append("%s at %.1v" % [why, main.bike.global_position])


## Four times as fast, the same 1/120 s ticks.
func _hurry() -> void:
	Engine.physics_ticks_per_second = 480
	Engine.time_scale = 4.0
	Engine.max_physics_steps_per_frame = 64


func _put(x: float, z: float, toward: Vector3, speed := 0.0) -> void:
	var f := (toward * Vector3(1, 0, 1)).normalized()
	main._place_bike(Transform3D(Basis.looking_at(f), Vector3(x, main.terrain.get_height(x, z), z)), f * speed)


func _press(a: String, k: float) -> void:
	if k > 0.02:
		Input.action_press(a, k)
	else:
		Input.action_release(a)


func _steer(to: Vector3, top: float) -> void:
	var b: Bike = main.bike
	var d := to - b.global_position
	var f := -b.global_basis.z
	var turn := wrapf(atan2(-d.x, -d.z) - atan2(-f.x, -f.z), -PI, PI)
	_press("steer_left", clampf(turn * 1.7, 0.0, 1.0))
	_press("steer_right", clampf(-turn * 1.7, 0.0, 1.0))
	_press("throttle", 1.0 if b.speed < top else 0.0)
	_press("brake", 0.45 if b.speed > top + 1.2 else 0.0)


func _gate() -> CareerGate:
	return root.find_children("*", "Node", true, false).filter(func(n: Node) -> bool: return n is CareerGate)[0]


# ------------------------------------------------------------------

func _mud() -> void:
	Terrain.career_map = "pit"
	var t := Terrain.new()
	t.generate(1337)
	var cols := PackedColorArray()
	var grow := PackedByteArray()
	for j in range(0, Terrain.N, 2):
		for i in range(0, Terrain.N, 2):
			cols.append(t._vertex_color(j * Terrain.N + i, Vector3.UP))
			var x := i - Terrain.HALF
			var z := j - Terrain.HALF
			grow.append(int(CareerLand.grows(x, z, true)) + 2 * int(CareerLand.grows(x, z, false)) + 4 * int(CareerTrees.stands(x, z)))
	var got := [hash(t.heights), hash(t.dirt), hash(cols), hash(grow)]
	for k in 4:
		_ok("chapter 1's %s: %d" % [["heights", "dirt", "colours", "trees and grass"][k], got[k]], got[k] == MUD[k])
	t.free()


func _ride() -> void:
	_hurry()
	var pts := CareerMap.line(CareerMap.OLD_WAY)
	var s := PackedFloat32Array([0.0])
	for k in range(1, pts.size()):
		s.append(s[k - 1] + Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length())
	var top := float(_arg("--top", "5.5"))
	var i := 0
	while s[i] < float(_arg("--from", "0")):
		i += 1
	_put(pts[i].x, pts[i].z, pts[i + 3] - pts[i], 2.0)
	var b: Bike = main.bike
	var why := [""]
	b.crashed.connect(func(r: String) -> void: why[0] = r)
	var clock := 0.0
	var off := 0.0
	var air := 0.0
	var most := 0.0
	var stuck := 0.0
	var k := i
	while clock < 190.0 and k < pts.size() - 3 and not b.is_crashed and stuck < 4.0:
		await physics_frame
		clock += 1.0 / 120.0
		while k < pts.size() - 1 and _flat(pts[k + 1], b.global_position) <= _flat(pts[k], b.global_position):
			k += 1
		off = maxf(off, _flat(pts[k], b.global_position))
		air = 0.0 if b.grounded[0] or b.grounded[1] else air + 1.0 / 120.0
		most = maxf(most, air)
		stuck = stuck + 1.0 / 120.0 if b.speed < 0.5 else 0.0
		var j := k + 1
		while j < pts.size() - 1 and s[j] - s[k] < 3.2 + b.speed * 0.25:
			j += 1
		_steer(pts[j], top)
	_ok("rode the old way from %.0f m to %.0f of %.0f m in %.0f s%s" % [s[i], s[k], s[-1], clock, ": " + why[0] if b.is_crashed else ""], k >= pts.size() - 3)
	_ok("never more than %.1f m off it, %.2f s in the air at most" % [off, most], off < 2.5 and most < 0.5)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _cars() -> CareerTraffic:
	_hurry()
	_put(-197.5, -150.0, Vector3.FORWARD)                 # (on the walk by the shop)
	_gate()._args["traffic"] = "3"
	for k in 600:
		await process_frame
		for n in root.find_children("*", "Node3D", true, false):
			if n is CareerTraffic:
				return n
	return null


func _traffic() -> void:
	var tr := await _cars()
	_ok("three cars", tr != null and tr.cars.size() == 3)
	print("LAND      falls before: %s" % falls)
	if tr == null:
		return
	var gap := INF
	var near := INF
	var trips := 0
	var was := tr._dir
	var clock := 0.0
	while clock < 150.0:
		await physics_frame
		clock += 1.0 / 120.0
		for k in tr.cars.size():
			var c := tr.cars[k]
			if c.out:
				continue
			if k > 0 and not tr.cars[k - 1].out:
				gap = minf(gap, absf(tr.cars[k - 1].s - c.s) - c.half - tr.cars[k - 1].half)
			for p: Vector2 in [Vector2(-193.2, -182.0), Vector2(-193.2, -138.0), Vector2(-186.8, -170.0), Vector2(-186.8, -132.0)]:      # (the parked ones: CareerTown)
				var l := c.global_transform.affine_inverse() * Vector3(p.x, c.global_position.y, p.y)
				if absf(l.z) < 4.8:
					near = minf(near, absf(l.x) - 1.79)
		if tr._dir != was:
			was = tr._dir
			trips += 1
	_ok("%.2f m between their bumpers at the closest" % gap, gap > 0.8)
	_ok("%.2f m past the parked cars at the closest" % near, near > 0.08)
	_ok("went through and came back the other way %d times" % trips, trips >= 1)


func _way() -> void:
	var tr := await _cars()
	if tr == null:
		_ok("three cars", false)
		return
	for k in 240:
		await physics_frame
	var a: Array = tr._at(tr.cars[0].s + tr._dir * 45.0)
	var f: Vector3 = (a[1] as Vector3) * tr._dir
	var q: Vector3 = (a[0] as Vector3) + Vector3(-f.z, 0, f.x) * 1.7
	_put(q.x, q.z, Vector3(-f.z, 0, f.x))
	falls.clear()
	var you := INF
	var horns := 0
	var on := false
	for k in 22 * 120:
		await physics_frame
		var c := tr.cars[0]
		var l: Vector3 = c.global_transform.affine_inverse() * main.bike.global_position
		you = minf(you, Vector2(maxf(absf(l.x) - 0.93, 0.0), maxf(absf(l.z) - c.half, 0.0)).length())
		horns += int(c.horn.playing and not on)
		on = c.horn.playing
	_ok("stopped %.1f m short of you (its speed now %.2f)" % [you, tr.cars[0].v], you > 0.8 and tr.cars[0].v < 0.05)
	_ok("used its horn %d times in 22 s" % horns, horns >= 1 and horns <= 6)
	_ok("nobody got knocked over %s" % falls, falls.is_empty())
	_put(-197.5, -150.0, Vector3.FORWARD)
	var s := tr.cars[0].s
	for k in 8 * 120:
		await physics_frame
	_ok("you got out of the way and it went on %.0f m" % absf(tr.cars[0].s - s), absf(tr.cars[0].s - s) > 10.0)


func _can() -> void:
	_hurry()
	var g := _gate()
	g._args["can"] = "1"
	g._args["drone"] = "1"
	var heard := []
	(main.career_world as CareerWorld).event.connect(func(what: String, _d: Dictionary) -> void: heard.append(what))
	for k in 90:
		await physics_frame
	var from := CareerPit.at(2.0, 0.0)                    # off the top, as far as the first jump: the drone comes along
	_put(from.x, from.y, Vector3.FORWARD, 3.0)
	var low := INF
	var far := 0.0
	for k in 8 * 120:
		await physics_frame
		_steer(Vector3(CareerPit.X, 0, main.bike.global_position.z - 6.0), 5.5)
		var d: Node3D = (g._made["drone"] as Node3D).get_child(0)
		low = minf(low, d.global_position.y - main.terrain.get_height(d.global_position.x, d.global_position.z))
		if k > 5 * 120:
			far = maxf(far, d.global_position.distance_to(main.bike.global_position))
	var end := CareerPit.at(float(CareerPit.layout()["end"]) + 1.0, 0.3)
	_put(end.x, end.y, Vector3.FORWARD, 5.0)
	for k in 7 * 120:
		await physics_frame
		_steer(Vector3(CareerPit.X, 0, main.bike.global_position.z - 6.0), 5.0)
	_ok("rode over the can: hit_can %d time(s)" % heard.count("hit_can"), heard.count("hit_can") == 1)
	_ok("the back tire's flat, the front one isn't", main.bike.damage != null and main.bike.damage.s["tire_r"] == "flat" and main.bike.damage.s["tire_f"] == "ok")
	_ok("still on the bike %s" % falls, falls.is_empty())
	_ok("the drone kept %.1f m up and within %.0f m" % [low, far], low > 2.5 and far < 30.0)


func _flags() -> void:
	var g := _gate()
	var t: Terrain = main.terrain
	var ground := [hash(t.heights), hash(t.dirt)]
	var lip := CareerPit.at(float(CareerPit.jump("pit_stepdown")["lip"]) - 3.0, 0.0)
	_put(lip.x + 3.5, lip.y, Vector3.FORWARD)
	for k in 90:
		await process_frame
	var on := {"gate_cars": "6", "traffic": "3", "drone": "1", "worn": "1", "can": "1", "bar_end": "gone", "notice": "1", "lip": "rutted"}
	var before := g.get_child_count()
	for turn in 2:
		g._args.merge(on, true)
		for k in 300:                                  # (a wheel doesn't feel a rut in its first 1.5 s: RutField.FRESH_TICKS)
			await physics_frame
		var up := on.keys().filter(func(k: String) -> bool: return k != "lip" and not g._made.has(k))
		_ok("all of it's there%s" % ("" if up.is_empty() else ", but not: " + str(up)), up.is_empty())
		_ok("three ruts in the lip", _deep(lip) == 3)
		_ok("the bar end's gone", not g.props.bar_end.visible)
		if turn == 0:
			_ok("six cars, one a rental from Vermont", (g._made["gate_cars"] as Node).get_child_count() >= 6)
			_ok("somewhere to hang the printout", g.printout != null and _flat(g.notice_at().origin, g.printout.global_position) < 0.4)
			_ok("the ground's worn", hash(t.dirt) != ground[1] and hash(t.heights) == ground[0])
		for k: String in on:
			g._args[k] = {"gate_cars": "0", "traffic": "0", "bar_end": "berm", "lip": "rebuilt"}.get(k, "0")
		for k in 120:
			await process_frame
		_ok("and all gone again", g._made.is_empty() and g.get_child_count() == before)
		_ok("the ruts are filled", _deep(lip) == 0)
		_ok("the bar end's back", g.props.bar_end.visible)
		_ok("the ground's as it was", hash(t.heights) == ground[0] and hash(t.dirt) == ground[1])


## How many grooves cross the line across the take-off at p.
func _deep(p: Vector2) -> int:
	var n := 0
	var was := false
	for k in 81:
		var h := RutField.depth_at(Vector3(p.x - 2.4 + k * 0.06, 0.0, p.y))
		var now := h < -0.02
		n += int(now and not was)
		was = now
	return n


func _turn() -> void:
	if Career.instance == null:
		_ok("a career's open (needs --career)", false)
		return
	for to: String in ["dry", "mud"]:
		Career.instance.flags["season"] = to
		_ok("the ground's out of date", CareerSeason.stale())
		var old := main.get_instance_id()
		CareerSeason.turn(main)
		for k in 6000:
			await process_frame
			if current_scene and current_scene.get_instance_id() != old:
				break
		if not await _ready_to_ride():
			return
		for k in 40:
			await process_frame
		_ok("came back up %s, the save says %s" % ["dry" if CareerSeason.dry() else "mud", Career.flag("season", "?")],
			CareerSeason.dry() == (to == "dry") and str(Career.flag("season", "")) == to and not CareerSeason.stale())
	_ok("chapter 1's ground again", hash(main.terrain.dirt) != 0 and not CareerSeason.dry())
