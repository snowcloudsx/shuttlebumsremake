extends SceneTree
## What a landing does to the bike in chapter 2, on the real physics, no window. Parts can go side by
## side, each with its own APPDATA:
##   Godot --headless --audio-driver Dummy --path . -s tools/career_break_check.gd -- --pit --season dry --damage --part <part>
##   hops    bunny hops, small to as big as they go, slow to fast, on the road and on rough ground: nothing breaks
##   flat    twenty hops on a flat tire: the rim stays as it was
##   drops   landed square, from higher and higher: nothing up to 6 m to the flat. And one poor landing never breaks it
##   poor    poor landings one after another, sideways and on the nose: five and you can ride on, thirty and it's done
##   line    the Pit and Unit Nine ridden the way career_check rides them: a clean landing breaks nothing
##   parts   every part in the shop: five of the worst landings, with ordinary ones between, leave it whole
##   first   the Pit as chapter 2 starts, one run each: well, too slow, turning in the air. Not finished after one
##   first9  the same at Unit Nine
##   falls   crashes: slow ones do nothing, five ordinary ones don't break it, a very bad one does
## Prints a line for each landing, then BREAK CHECK: ALL OK or how many are BAD.

var main: Node
var bike: Bike
var bad := 0
var hits: Array = []          # [wheel, m/s, how badly] since the last _mend
var falls: PackedStringArray = []


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for k in 6000:
		await process_frame
		if main.get("career_world") and main.career_world.foot and not LoadingScreen.up and main.bike and not main.bike.freeze and main.bike.damage:
			break
	bike = main.bike
	if bike == null or bike.damage == null:
		print("BREAK BAD  no damage on the bike (needs --damage)")
		quit(1)
		return
	bike.crashed.connect(func(why: String) -> void: falls.append(why))
	bike.damage.hit.connect(func(wi: int, vn: float, badly := 0.0) -> void: hits.append([wi, vn, badly]))
	main.career_world.apply({"lip": "rebuilt", "wheel": 0.0})      # (chapter 1's wet lip bends the wheel by itself)
	Engine.physics_ticks_per_second = 480
	Engine.time_scale = 4.0
	Engine.max_physics_steps_per_frame = 64
	var a := OS.get_cmdline_user_args()
	await call("_" + a[a.find("--part") + 1])
	print("BREAK CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	quit(1 if bad else 0)


func _ticks(n: int) -> void:
	for k in n:
		await physics_frame


func _mend() -> void:
	bike.damage.s.merge(BikeDamage.PARTS, true)
	for book: String in ["tired", "crack", "heard", "bent", "broke", "known", "straight"]:
		if bike.damage.s.has(book):
			bike.damage.s[book].clear()
	bike.damage.hurt["wrist"] = 0.0
	bike.damage.said.clear()
	hits.clear()
	falls.clear()


func _broke() -> String:
	var out: PackedStringArray = []
	for k: String in bike.damage.s:
		var v: Variant = bike.damage.s[k]
		if k.begins_with("brake") or k.begins_with("tube") or k in ["fit", "tired", "heard", "known", "straight"]:
			continue
		if v is Dictionary:
			for part: String in v:
				out.append("%s %s%s" % [part, k, "" if v[part] is bool else " %.2f" % v[part]])
		elif v is String and v != "ok" or v is float and absf(v) > 0.001:
			out.append("%s %s" % [k, v if v is String else "%.2f" % v])
	return ", ".join(out)


## Something's finished: a flat, a folded wheel, a snapped hanger, a part in two.
func _done_for() -> bool:
	var s: Dictionary = bike.damage.s
	return s["tire_f"] == "flat" or s["tire_r"] == "flat" or float(s["rim_f"]) >= 0.85 or float(s["rim_r"]) >= 0.85 \
		or absf(float(s["bar"])) >= 0.85 or float(s["hanger"]) >= 1.0 or not (s.get("broke", {}) as Dictionary).is_empty()


func _hardest() -> String:
	var m := [0, 0.0, 0.0]
	for h: Array in hits:
		if h[1] > m[1]:
			m = h
	return "%.1f m/s (%.1f poorly)" % [m[1], m[2]]


func _put(x: float, z: float, toward: Vector3, v: float, up := 0.0, pitch := 0.0) -> void:
	for k: String in ["throttle", "brake", "steer_left", "steer_right", "pop"]:
		Input.action_release(k)
	var b := Basis.looking_at((toward * Vector3(1, 0, 1)).normalized())
	main._place_bike(Transform3D(b * Basis(Vector3.RIGHT, pitch), Vector3(x, main.terrain.get_height(x, z) + up, z)), -b.z * v)


func _say(what: String, good: bool) -> void:
	print("BREAK %s  %s: hardest %s, broke: %s%s" % ["ok " if good else "BAD", what, _hardest(), _broke() if _broke() != "" else "nothing", ", fell: " + falls[0] if not falls.is_empty() else ""])
	bad += int(not good)


func _hop(hold: float) -> float:
	Input.action_press("pop")
	await _ticks(int(hold * 120.0))
	Input.action_release("pop")
	var top := 0.0
	for k in 170:
		await physics_frame
		top = maxf(top, bike.global_position.y - main.terrain.get_height(bike.global_position.x, bike.global_position.z))
	return top


func _hops() -> void:
	for place: Array in [["road", -191.0, -150.0, Vector3.BACK], ["Pit's floor", CareerPit.X + 5.0, 84.0, Vector3.FORWARD], ["Pit, across", -8.0, 60.0, Vector3.RIGHT], ["rim path", -92.0, 199.0, Vector3(32, 0, -13)]]:
		for v: float in [0.0, 4.0, 8.0, 12.0]:
			for hold: float in [0.08, 0.25, 0.6]:
				_put(place[1], place[2], place[3], v)
				await _ticks(60)
				_mend()
				var top := await _hop(hold)
				_say("hop, %s, %.0f m/s, held %.2f s, %.2f m up" % [place[0], v, hold, top], _broke() == "")


func _flat() -> void:
	_put(-191.0, -185.0, Vector3.BACK, 4.0)
	await _ticks(60)
	_mend()
	bike.damage.s["tire_r"] = "flat"
	for k in 20:
		await _hop(0.6 if k % 2 else 0.25)
		if k % 5 == 4:
			_put(-191.0, -185.0, Vector3.BACK, 4.0)
			await _ticks(60)
	_say("20 hops on a flat, rim %.3f" % float(bike.damage.s["rim_r"]), float(bike.damage.s["rim_r"]) < 0.01 and float(bike.damage.s["rim_f"]) == 0.0 and falls.is_empty())


## Falls from h metres onto the level road, held turned `yaw` and `pitch` degrees off the way it's going
## until it's nearly down (by itself it straightens out and noses down), then rides on.
func _drop(h: float, yaw: float, pitch: float) -> void:
	_put(-191.0, -160.0, Vector3.BACK, 0.0)
	var b := Basis(Vector3.UP, PI + deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch))
	main._place_bike(Transform3D(b, Vector3(-191.0, main.terrain.get_height(-191.0, -160.0) + h, -160.0)), Vector3(0, 0, 7.0))
	for k in 300:
		await physics_frame
		if bike.is_crashed or bike.grounded[0] or bike.grounded[1] or bike.global_position.y - main.terrain.get_height(bike.global_position.x, bike.global_position.z) < 0.35:
			break
		bike.global_basis = b
		bike.angular_velocity = Vector3.ZERO
	await _ticks(70)


const WAYS := {"square": [0.0, 0.0], "sideways": [40.0, 0.0], "on the nose": [0.0, -48.0]}


func _drops() -> void:
	for how: String in WAYS:
		for h: float in [2.0, 3.5, 5.0, 6.0, 8.0]:
			_mend()
			await _drop(h, WAYS[how][0], WAYS[how][1])
			_say("%s, to the flat from %.1f m" % [how, h], not hits.is_empty() and not _done_for() and (_broke() == "" or h > 6.0) if how == "square" else not hits.is_empty() and (not _done_for() or not falls.is_empty()))


func _poor() -> void:
	for how: String in ["sideways", "on the nose"]:
		_mend()
		var fell := 0
		var done := 0
		for k in 30:
			done = k + 1
			# (each one by itself: getting thrown off now and then is a crash, and counts as one)
			await _drop(4.0, WAYS[how][0] * (1.0 if k % 2 else -1.0), WAYS[how][1])
			fell += int(bike.is_crashed)
			if k in [0, 4, 9, 14]:
				_say("%d poor landings %s from 4 m, %d of them a crash" % [k + 1, how, fell], not _done_for() if k < 5 else true)
			if _done_for():
				break
		_say("... it's done after %d" % done, _done_for() and done > 8)


## Every part you can put on it, landing after landing as poor as they get.
func _parts() -> void:
	var d := bike.damage
	d.set_physics_process(false)
	bike.freeze = true
	for slot: String in ["bar", "frame", "cranks", "pedals", "rim_f", "rim_r"]:
		for o: Dictionary in CareerParts.options(slot, {}):
			_mend()
			d.fit(slot, o["id"])
			var wi := 0 if slot == "rim_r" else 1
			var gone := 0
			var five := ""
			for k in 60:
				d._creak_t = 0.0
				d._slam(wi, 12.0, 1.0)
				# (and the ride on from there: ordinary landings)
				for vn: float in [3.0, 5.0, 8.0]:
					d._creak_t = 0.0
					d._slam(wi, vn, 0.0)
				bike.is_crashed = false
				if k == 4:
					five = _broke()
					_say("%s, %s (%s): after 5 poor ones" % [slot, o["name"], o["mat"]], not _done_for())
				if gone == 0 and (d.is_broke(slot) or slot.begins_with("rim") and float(d.s[slot]) >= 0.85):
					gone = k + 1
					break
			print("BREAK       ... it goes after %s" % (str(gone) if gone else "more than 60"))
			# five ordinary crashes, each way down, and the ride on after each; then one very bad one
			for way: float in [-1.2, 1.2, 0.0]:
				for v: Array in [[10.0, 5], [22.0, 1]]:
					d.fit(slot, o["id"])
					_mend()
					for n in int(v[1]):
						d._x = Basis(Vector3.RIGHT, -1.0) if way == 0.0 else Basis(Vector3.BACK, way)
						d._v = Vector3(0, 0, float(v[0]))
						d._on_crash("test")
						for vn: float in [3.0, 5.0, 8.0]:
							d._creak_t = 0.0
							d._slam(wi, vn, 0.0)
						bike.is_crashed = false
					var how := "%s, %s (%s): %d x down %s at %.0f m/s" % [slot, o["name"], o["mat"], v[1], "over the bars" if way == 0.0 else "right" if way < 0.0 else "left", v[0]]
					if v[0] < 13.0:
						_say(how, not _done_for())
					else:
						print("BREAK       %s: %s" % [how, _broke()])
			d.fit(slot, "")
	_mend()


func _falls() -> void:
	for v: Array in [[1.5, 1], [3.5, 1], [5.5, 1], [10.0, 1], [10.0, 5], [22.0, 1]]:
		for way: String in ["left", "right", "over the bars"]:
			_mend()
			for n in int(v[1]):
				_put(-191.0, -170.0, Vector3.BACK, 0.0)
				await _ticks(4)
				var b := bike.global_basis
				bike.damage._x = b * (Basis(Vector3.RIGHT, -1.0) if way == "over the bars" else Basis(Vector3.BACK, 1.2 if way == "left" else -1.2))
				bike.damage._v = -b.z * float(v[0])
				bike.damage._on_crash("test")
			var good := _broke() == "" if v[0] < 6.0 else not _done_for() if v[0] < 13.0 else _broke() != ""
			_say("%d x down %s at %.1f m/s" % [v[1], way, v[0]], good)


func _line() -> void:
	for line: GDScript in [CareerPit, CareerUnit9]:
		for throttle: float in [1.0, 0.85]:
			await _ride(line, throttle, "rebuilt", 0.0)
			_say("%s, throttle %.2f, got to %.0f m" % ["Unit Nine" if line == CareerUnit9 else "the Pit", throttle, _far], _broke() == "" or not falls.is_empty())


## One run from the top on a bike in one piece, the way chapter 2 starts (the Pit's lip still rutted), ridden
## well and badly: too slow for the jumps (cased), and turning in the air (sideways). It may crash; it's not to be finished.
func _first() -> void:
	await _firsts(CareerPit)


func _first9() -> void:
	await _firsts(CareerUnit9)


func _firsts(line: GDScript) -> void:
	for how: Array in [[1.0, 0.0], [0.7, 0.0], [0.5, 0.0], [0.35, 0.0], [1.0, 0.5], [0.85, 1.0], [0.6, 1.0]]:
		await _ride(line, how[0], "rutted", how[1])
		_say("first run, throttle %.2f, %.1f turn in the air, got to %.0f m" % [how[0], how[1], _far], not hits.is_empty() and not _done_for())


var _far := 0.0


func _ride(line: GDScript, throttle: float, lip: String, air_turn: float) -> void:
	main.terrain.editor_data["home"] = line.home()
	main.reset_bike()
	await _ticks(6)
	main.career_world.apply({"lip": lip, "wheel": 0.0})      # (at the top it's wet again, without a story)
	bike.linear_velocity = -bike.global_basis.z * 1.6
	_mend()
	var end := float(line.layout()["end"])
	_far = 0.0
	var seen := 0
	var still := 0
	for k in 45 * 120:
		var s: float = line.s_of(bike.global_position)
		_far = maxf(_far, s)
		still = still + 1 if bike.speed < 0.4 else 0
		if bike.is_crashed or s > end + 4.0 or still > 360:
			break
		var down: bool = bike.grounded[0] and bike.grounded[1]
		var air: bool = not bike.grounded[0] and not bike.grounded[1]
		var to: Vector2 = line.at(s + 9.0, 0.0)
		var f := -bike.global_basis.z
		var off := wrapf(atan2(bike.global_position.x - to.x, bike.global_position.z - to.y) - atan2(-f.x, -f.z), -PI, PI) if down else 0.0
		Input.action_press("throttle", throttle if bike.grounded[1] else 0.0)
		Input.action_press("steer_left", maxf(clampf(off * 1.2, 0.0, 0.5), air_turn if air else 0.0))
		Input.action_press("steer_right", clampf(-off * 1.2, 0.0, 0.5))
		await physics_frame
		while seen < hits.size():
			if hits[seen][1] > 4.0:
				print("BREAK       landed at %.0f m: wheel %d, %.1f m/s, %.2f poorly" % [s, hits[seen][0], hits[seen][1], hits[seen][2]])
			seen += 1
	for k: String in ["throttle", "steer_left", "steer_right"]:
		Input.action_release(k)
