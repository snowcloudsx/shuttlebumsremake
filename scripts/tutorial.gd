class_name Tutorial
extends CanvasLayer
## The tutorial: everything in the game, one step at a time, on its own course (TutorialCourse, the
## Green Hills world's "Tutorial course" project). Asked about on the first launch; the main menu's
## TUTORIAL (and Pause > Tutorial on its course) open it any time. Each step puts you at the start of its lane, at the
## speed its jump was built for, after a short count; says what to do with YOUR controls (your
## bindings and settings, the device used last: the first launch's riding preset is what a new
## player has); watches for it; and says what went wrong, then puts you back, if it didn't work.
## Done steps are saved (Progress.school_done, "t:" + id) and pay a little XP the first time.
## TutorialBot rides every step the way it says, with both first-launch presets (`--tutorial-check`).

const STEP_XP := 20
const ADVANCE_T := 2.2                 # s on the "done" panel before the next step
const COUNT_T := 1.6                   # s held at a lane's start before it lets you go
const RESULT_T := 1.7                  # s after touching down before an attempt is judged
const RETRY_T := 2.4                   # s after a miss or a crash before you're put back

const PAPER := Color("#f1e7d3")
const INK := Color("#1d1510")
static var ACCENT: Color:
	get:
		return UiStyle.ACCENT
const TAG_BG := Color("#1e3328")
const KEY := "[b][color=#b5e35a]%s[/color][/b]"     # a control's name in the how-to

## Opens the tutorial once the course has loaded (it survives the scene reload that loads it).
static var pending := false
static var pending_from := ""         # step id to start at ("" = the first not done)
static var reopened := false          # the course was asked for again once already (main)

const CHAPTERS := [
	["ride", "Riding"], ["berm", "Berms"], ["pump", "Pumping"], ["air", "Your first jumps"],
	["whip", "Whips"], ["scrub", "Scrubbing"], ["big", "Big air"], ["balance", "Manuals"],
	["drop", "Drops"], ["more", "The rest of the game"],
]

## Every step: [id, chapter, title, goal, lane, check]. check: "speed", "stop", "steer", "reset",
## "camera", "berm", "pump", "air:<s>" (a jump landed with that much air), "drop", "info" (read it,
## then the pop button), or words in a landed trick's name ("A|B" any of them, "-X" not X; "combo":
## two tricks in one air).
static func steps() -> Array:
	return [
		["pedal", "ride", "Pedal", "Get up to 25 km/h.", "basics", "speed"],
		["brake", "ride", "Brake", "Now stop dead.", "basics", "stop"],
		["steer", "ride", "Steer", "Weave left and right: turn half a circle each way.", "basics", "steer"],
		["reset", "ride", "Reset", "Put yourself back at the start.", "basics", "reset"],
		["camera", "ride", "Camera", "Try the other cameras.", "basics", "camera"],
		["berm", "berm", "Berm", "Ride round the banked turn and out the other side.", "berm", "berm"],
		["pump", "pump", "Pump", "Get through the rollers faster than you went in, without pedalling.", "rollers", "pump"],
		["first_air", "air", "First jump", "Roll over the tabletop and land on the down slope.", "small", "air:0.45"],
		["pop", "air", "Pop", "Pop off the lip for more air.", "small", "air:0.75"],
		["whip", "whip", "Whip", "Lay the bike over in the air and bring it back before you land.", "medium", "WHIP|TURNDOWN"],
		["flat", "whip", "Flat whip", "Lay it right over, 65° or more: a FLAT WHIP.", "medium", "FLAT WHIP|PANCAKE WHIP"],
		["turndown", "whip", "Turndown", "Turn the bars down and point the bike the way it's laid over.", "medium", "TURNDOWN"],
		["scrub", "scrub", "Scrub", "Soak up the lip and lay the bike over, so you fly out low and fast.", "scrub", "SCRUB"],
		["spin", "big", "360", "Spin all the way round in one jump.", "big", "360|720"],
		["back", "big", "Backflip", "Flip all the way round backwards.", "big", "BACKFLIP"],
		["front", "big", "Frontflip", "Flip all the way round forwards.", "big", "FRONTFLIP"],
		["barspin", "big", "Barspin", "Throw the bars round and catch them before you land.", "big", "BARSPIN"],
		["crankflip", "big", "Crankflip", "Flick the cranks round backwards.", "big", "CRANKFLIP"],
		["superman", "big", "Superman", "Stretch out behind the bike, then get back on.", "big", "SUPERMAN"],
		["nacnac", "big", "Nac nac", "Kick a leg over the back wheel and back.", "big", "NAC NAC"],
		["combo", "big", "Combo", "Two tricks in one jump.", "big", "combo"],
		["manual", "balance", "Manual", "Ride on the back wheel without pedalling.", "manual", "MANUAL|-NOSE"],
		["wheelie", "balance", "Wheelie", "Ride on the back wheel while you pedal.", "manual", "WHEELIE"],
		["nose", "balance", "Nose manual", "Ride on the front wheel. The hardest one.", "manual", "NOSE MANUAL"],
		["drop", "drop", "Drop", "Ride off the edge and land on both wheels.", "drop", "drop"],
		["wheel", "more", "Start wheel", "Every start on a map, in one place.", "basics", "info"],
		["workshop", "more", "Workshop", "Build your own trails.", "basics", "info"],
		["garage", "more", "Garage", "Your bike, your rider, your moves.", "basics", "info"],
		["maps", "more", "Maps and Urban", "More places to ride.", "basics", "info"],
		["online", "more", "Ride with others", "Races, trains and the online world.", "basics", "info"],
	]


var main: Node
var _i := -1                           # index into steps(), -1 = off
var _look_t := 0.0
var _done_t := 0.0                     # > 0: the "done" panel, counting down to the next step
var _count_t := 0.0                    # > 0: held at the start, counting down
var _retry_t := 0.0                    # > 0: a miss / crash shown, counting down to the start again
var _att := {}                         # this attempt: what the bike did
var _st := {}                          # this step: what's been seen
var _box: PanelContainer
var _count: Label
var _title: Label
var _goal: Label
var _how: RichTextLabel
var _note: Label
var _foot: Label


func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_box.hide()


func active() -> bool:
	return _i >= 0


func current_id() -> String:
	return String(steps()[_i][0]) if _i >= 0 else ""


static func step_index(id: String) -> int:
	var ss := steps()
	for k in ss.size():
		if ss[k][0] == id:
			return k
	return -1


static func chapter_title(ch: String) -> String:
	for c: Array in CHAPTERS:
		if c[0] == ch:
			return c[1]
	return ""


## The first step of a chapter.
static func chapter_start(ch: String) -> String:
	for s: Array in steps():
		if s[1] == ch:
			return s[0]
	return ""


static func is_done(id: String) -> bool:
	Progress.ensure_loaded()
	return Progress.school_done.has("t:" + id)


static func done_count() -> int:
	var n := 0
	for s: Array in steps():
		if is_done(s[0]):
			n += 1
	return n


## Main menu TUTORIAL, Pause > Tutorial, the first launch: onto the course (loading it if you're
## elsewhere) and into the tutorial at `from` ("" = the first step not done yet).
func open(from := "") -> void:
	if Projects.on_tutorial() and main and main.terrain.is_tutorial():
		start(step_index(from) if from != "" else -1)
		return
	pending = true
	pending_from = from
	Projects.open_tutorial()
	main.get_tree().paused = false
	main.get_tree().reload_current_scene()


## Off the course, back to the map you were on.
func leave() -> void:
	stop()
	pending = false
	Projects.leave_tutorial()
	main.get_tree().paused = false
	main.get_tree().reload_current_scene()


## Starts at step i (or the first one not done yet when i < 0). Only on the course.
func start(i := -1) -> void:
	Progress.ensure_loaded()
	if i < 0:
		i = _next_open(0)
		if i < 0:
			i = 0
	_i = i
	WeatherGround.affects_riding = false   # (the jumps are built for dry dirt)
	_begin_step()


func stop() -> void:
	if _i < 0:
		return
	_i = -1
	_box.hide()
	if main and main.bike:
		main.bike.freeze = false
	if main and main.hud:
		WeatherGround.affects_riding = bool(main.hud.settings.get("w_grip", true))


func skip() -> void:
	if _i >= 0:
		_go_next()


## The next step not done yet that your settings allow (-1: none).
func _next_open(from: int) -> int:
	var ss := steps()
	for k in ss.size():
		var i := (from + k) % ss.size()
		if not is_done(ss[i][0]) and needs(ss[i][0]) == "":
			return i
	return -1


func _go_next() -> void:
	var nxt := _i + 1
	if nxt >= steps().size():
		_finish()
		return
	_i = nxt
	_begin_step()


func _finish() -> void:
	_i = -1
	_done_t = 0.0
	_count.text = "TUTORIAL"
	_title.text = "ALL DONE  ✓"
	_title.add_theme_color_override("font_color", Color("#3f7d1f"))
	_goal.text = "That's the whole game. Go and ride."
	_how.text = Keybinds.fill("Pause ({menu}) > Tutorial > Leave the course takes you back to your own map. Any step can be done again from there.")
	_note.text = ""
	_foot.text = ""
	_box.show()
	var t := get_tree().create_timer(8.0)
	t.timeout.connect(func() -> void:
		if _i < 0:
			_box.hide())


# ------------------------------------------------------------------ placing you on a lane

func _step() -> Array:
	return steps()[_i]


func _lane() -> String:
	return String(_step()[4])


func _check() -> String:
	return String(_step()[5])


## A jump (or drop) step: each go is from the lane's start, judged after the landing, then again.
func _attempts() -> bool:
	var l := TutorialCourse.lane(_lane())
	return l.get("kind", "") in ["jumps", "drop"] or _lane() in ["berm", "rollers", "manual"]


func _begin_step() -> void:
	_st = {}
	_done_t = 0.0
	_retry_t = 0.0
	_show_step()
	var lane := _lane()
	# the riding basics and the info cards keep you where you are once you're on the pad
	var keep := lane == "basics" and _i > 0 and _check() != "info" and _on_lane("basics")
	if not keep:
		_place(true)


## To the start of this step's lane: held there for the count when `count` (the bike frozen), then
## let go at the lane's speed. R and a crash come back here too.
func _place(count: bool) -> void:
	if main == null or main.bike == null:
		return
	var spec := TutorialCourse.start(_lane())
	var xf := BuildMode.start_xf(main.terrain, spec)
	var v := -xf.basis.z * float(spec["speed"]) / 3.6
	main._editor_start = {"spawn": xf, "velocity": v, "name": "Tutorial"}      # (the start wheel and Workshop starts use this too)
	_att = {"xf": xf, "v": v, "air": 0.0, "max_air": 0.0, "pedal": false, "landed_t": -1.0,
		"names": [], "crashed": false, "entry_v": -1.0, "exit_v": -1.0, "berm_k": 0}
	if _check() == "info":
		main.train_place(xf, Vector3.ZERO, true)
		_count_t = 0.0
		return
	if count and float(spec["speed"]) > 0.5:
		main.train_place(xf, Vector3.ZERO, true)
		_count_t = COUNT_T
	else:
		main.train_place(xf, v, false)
		_count_t = 0.0


## main.reset_bike (R, the start wheel's flag, falling off the map): the tutorial's own start
## instead. True if it took it.
func handles_reset() -> bool:
	if _i < 0:
		return false
	if _check() == "reset":
		_st["reset"] = true
	_retry_t = 0.0
	_place(true)
	return true


func _on_lane(id: String) -> bool:
	var l := TutorialCourse.lane(id)
	var p: Vector3 = main.bike.global_position
	var s := TutorialCourse.s_of(id, p.z)
	return absf(p.x - float(l["x"])) < float(l["w"]) * 0.5 + 2.0 and s > -2.0 and s < float(l["len"]) + 2.0


# ------------------------------------------------------------------ watching

func _process(delta: float) -> void:
	if _i < 0 or main == null or main.bike == null:
		return
	var ride_ok := _riding()
	_box.visible = ride_ok and not (main.hud and main.hud.is_menu_open())     # (not over the pause menu)
	_look_t -= delta
	if _look_t <= 0.0 and _done_t <= 0.0:       # a setting, a button or the device changed: say it the new way
		_look_t = 0.5
		_fill_text()
	if _done_t > 0.0:
		_done_t -= delta
		if _done_t <= 0.0:
			_go_next()
		return
	if not ride_ok:
		return
	if _check() == "info":
		_foot.text = Keybinds.fill("{pop} to carry on")
		if Input.is_action_just_pressed("pop"):
			_complete()
		return
	if _count_t > 0.0:
		_count_t -= delta
		_foot.text = "Get ready…  %d" % ceili(_count_t / (COUNT_T / 3.0))
		if _count_t <= 0.0:
			main.train_place(_att["xf"], _att["v"], false)
			_foot.text = _foot_text()
		return
	if _retry_t > 0.0:
		_retry_t -= delta
		if _retry_t <= 0.0:
			_place(true)
		return
	_watch(delta)


func _watch(delta: float) -> void:
	var b: Bike = main.bike
	var check := _check()
	var kmh := absf(b.speed) * 3.6
	match check:
		"speed":
			if kmh >= 25.0:
				_complete()
		"stop":
			if kmh > 12.0:
				_st["moving"] = true
			if _st.get("moving", false) and kmh < 1.0:
				_complete()
		"steer":
			if kmh > 8.0 and (b.grounded[0] or b.grounded[1]):
				var w := b.angular_velocity.y * delta
				_st["l"] = float(_st.get("l", 0.0)) + maxf(w, 0.0)
				_st["r"] = float(_st.get("r", 0.0)) + maxf(-w, 0.0)
			if float(_st.get("l", 0.0)) >= PI * 0.5 and float(_st.get("r", 0.0)) >= PI * 0.5:
				_complete()
		"reset":
			if _st.get("reset", false):
				_complete()
		"camera":
			if Input.is_action_just_pressed("camera_cycle"):
				_st["cams"] = int(_st.get("cams", 0)) + 1
				if int(_st["cams"]) >= 2:
					_complete()
		_:
			_watch_attempt(delta)


## A go on a lane: watches it from the start to a result.
func _watch_attempt(delta: float) -> void:
	var b: Bike = main.bike
	var lane := _lane()
	var l := TutorialCourse.lane(lane)
	var p := b.global_position
	var s := TutorialCourse.s_of(lane, p.z)
	var air: bool = not b.grounded[0] and not b.grounded[1]
	# "you stopped" only counts once it has rolled: above ~120 fps a frame can come before the first
	# physics tick after the countdown, with the bike's speed still 0 (the berm missed every go)
	if b.speed * 3.6 >= 8.0:
		_att["rolled"] = true
	if b.is_crashed:
		if not _att["crashed"]:
			_att["crashed"] = true
			_miss("Crashed. " + _crash_hint())
		return
	match String(l.get("kind", "")):
		"jumps", "drop":
			var lip := float(l["edge"]) if l["kind"] == "drop" else float(l["jumps"][0][0])
			if s < lip - 1.0 and b.in_throttle > 0.3 and float(_att["landed_t"]) < 0.0:
				_att["pedal"] = true
			if not air and float(_att["max_air"]) <= 0.0:
				_att["tuck_lip"] = b.in_tuck          # (the last moment on the lip: for the scrub's hint)
			if air and s > lip - 3.0:
				_att["max_air"] = maxf(float(_att["max_air"]), b.since_ground)
				if b.since_ground < 0.4 and float(_att["landed_t"]) < 0.0:
					_att["early_lean"] = maxf(float(_att.get("early_lean", 0.0)), absf(rad_to_deg(b.lean)))
			if float(_att["landed_t"]) < 0.0 and float(_att["max_air"]) > 0.15 and not air:
				_att["landed_t"] = 0.0
			if float(_att["landed_t"]) >= 0.0:
				_att["landed_t"] = float(_att["landed_t"]) + delta
				if float(_att["landed_t"]) >= RESULT_T:
					_judge_jump()
			elif s > lip + 4.0 and float(_att["max_air"]) <= 0.15 and not air:
				_miss("You rolled it. Come in at the speed the start gives you, and don't brake.")
		"berm":
			_watch_berm(b)
		"rollers":
			var r: Array = l["rollers"]
			var from := float(r[0])
			var to := from + float(r[2]) * int(r[3])
			if s < to and b.in_throttle > 0.3:
				_att["pedal"] = true
			if s >= from and float(_att["entry_v"]) < 0.0:
				_att["entry_v"] = b.speed * 3.6
			if s >= to:
				var gain := b.speed * 3.6 - float(_att["entry_v"])
				if _att["pedal"]:
					_miss("No pedalling here: pump it. %s" % _pump_hint())
				elif gain >= 1.0:
					_complete()
				else:
					_miss("%s through them (%+.0f km/h). %s" % ["Slower" if gain < 0.0 else "Only as fast", gain, _pump_hint()])
			elif b.speed * 3.6 < 4.0 and s > 4.0 and _att.get("rolled", false):
				_miss("You stopped. %s" % _pump_hint())
		"flat":
			if lane == "manual" and (b.speed * 3.6 < 3.0 and s > 6.0 or s > float(l["len"]) - 4.0):
				_miss(_balance_hint())


func _watch_berm(b: Bike) -> void:
	var pts := TutorialCourse.berm_path()
	var p := Vector2(b.global_position.x, b.global_position.z)
	var k := int(_att["berm_k"])
	var best := k
	var bd := INF
	for j in range(k, mini(k + 40, pts.size())):
		var q: Vector3 = pts[j]
		var d := p.distance_squared_to(Vector2(q.x, q.y))
		if d < bd:
			bd = d
			best = j
	_att["berm_k"] = best
	if sqrt(bd) > 7.0:
		_miss("Off the berm. Steer into the turn early and stay low on the bank.")
	elif best >= pts.size() - int(30.0 / 0.5):      # 30 m out along the straight back
		if b.speed * 3.6 >= 10.0:
			_complete()
		else:
			_miss("Too slow coming out: lean into it and let the bank hold you instead of braking.")
	elif b.speed * 3.6 < 4.0 and _att.get("rolled", false):
		_miss("You stopped in the turn. Keep rolling: the bank holds you up.")


## The jump's landed: did it do what this step asks?
func _judge_jump() -> void:
	var check := _check()
	var air := float(_att["max_air"])
	var names: Array = _att["names"]
	var ok := false
	if check.begins_with("air:"):
		ok = air >= float(check.substr(4))
	elif check == "drop":
		ok = air >= 0.2
	elif check == "combo":
		for n: Dictionary in names:
			if int(n.get("tricks", 0)) >= 2:
				ok = true
	else:
		for n: Dictionary in names:
			if _name_matches(String(n.get("name", "")), check):
				ok = true
	if ok:
		_complete()
		return
	var got := ""
	for n: Dictionary in names:
		if String(n.get("name", "")) != "":
			got = String(n["name"])
	var why := ("That was a %s. " % got if got != "" else "") + _miss_hint(air)
	if _att["pedal"]:
		why = "You pedalled in, so you came off it too fast. Let go of %s: the start gives you the speed. " % Keybinds.fill("{throttle}") + why
	_miss(why)


func _miss(why: String) -> void:
	_note.text = why
	_retry_t = RETRY_T
	_count_t = 0.0


## Progress: something was ridden away clean (a trick, a manual, plain air).
func on_trick(info: Dictionary) -> void:
	if _i < 0 or _done_t > 0.0:
		return
	var check := _check()
	var lane := _lane()
	if lane == "manual":
		if _name_matches(String(info.get("name", "")), check):
			_complete()
		return
	if _att.has("names"):
		(_att["names"] as Array).append(info)


static func _name_matches(name: String, check: String) -> bool:
	var any := false
	for part in check.split("|"):
		if part.begins_with("-"):
			if name.contains(part.substr(1)):
				return false
		elif name.contains(part):
			any = true
	return any


func _complete() -> void:
	var id := current_id()
	var first := not is_done(id)
	Progress.school_done["t:" + id] = true
	if first and main and main.get("progress"):
		main.progress.add_xp(STEP_XP, "school")      # saves too
	_done_t = ADVANCE_T
	_retry_t = 0.0
	_count.text = "TUTORIAL  ·  %s" % chapter_title(String(_step()[1])).to_upper()
	_title.text = "%s  ✓" % String(_step()[2]).to_upper()
	_title.add_theme_color_override("font_color", Color("#3f7d1f"))
	_goal.text = "Nice!" + ("  +%d XP" % STEP_XP if first else "")
	_note.text = ""
	var nxt := _i + 1
	_how.text = "Next: [b]%s[/b]" % steps()[nxt][2] if nxt < steps().size() else "[b]That's the last one.[/b]"
	_foot.text = ""


func _riding() -> bool:
	var p = main.get("progress") if main else null
	return p != null and p.call("_riding")


# ------------------------------------------------------------------ hints

func _crash_hint() -> String:
	match current_id():
		"back", "front":
			return "Let go once you're past upside down so it comes round in time."
		"spin":
			return "Keep holding until you're facing down the landing again."
		"barspin", "crankflip", "superman", "nacnac", "combo":
			return "Start the trick as soon as you leave the lip, and let go in time to land."
		"whip", "flat", "turndown", "scrub":
			return "Let go of the whip sooner so the bike is straight when you land."
		"manual", "wheelie", "nose":
			return "Too far: ease off before you tip over."
	return "Keep the bike level and let it come down on its own."


func _miss_hint(air: float) -> String:
	match current_id():
		"first_air":
			return "Come in at the start's speed and don't brake."
		"pop":
			return "Not much more air than rolling it (%.2f s). Hold %s going up the lip and let go right at the top." % [air, Keybinds.fill("{pop}")]
		"whip", "flat", "turndown":
			return "No %s that time." % String(_step()[2]).to_lower()
		"scrub":
			if not bool(_att.get("tuck_lip", false)):
				return "Keep holding %s all the way up the lip, until your wheels leave it." % Keybinds.fill("{tuck}")
			if float(_att.get("early_lean", 0.0)) < Progress.SCRUB_LEAN:
				return "Lay it over sooner and further (%.0f° of %.0f°): start the whip just before the top of the lip." % [float(_att.get("early_lean", 0.0)), Progress.SCRUB_LEAN]
			return "Not low enough: lay it over as you leave the lip, not after."
	return "Not that time."


func _pump_hint() -> String:
	return "Hold %s going down the back of each roller, let go going up the next." % Keybinds.fill("{tuck}")


func _balance_hint() -> String:
	return "Find the balance point: small taps, not a full lean."


# ------------------------------------------------------------------ the panel text

func _show_step() -> void:
	var s := _step()
	_count.text = "TUTORIAL  ·  %d / %d  ·  %s%s" % [_i + 1, steps().size(), chapter_title(String(s[1])).to_upper(), "  ✓" if is_done(s[0]) else ""]
	_title.text = String(s[2]).to_upper()
	_title.add_theme_color_override("font_color", INK)
	_note.text = ""
	_fill_text()
	_foot.text = _foot_text()
	_box.visible = _riding()


func _foot_text() -> String:
	if _i >= 0 and _check() == "info":
		return Keybinds.fill("{pop} to carry on")
	return Keybinds.fill("{reset}: start again  ·  Pause > Tutorial: skip, pick a step or leave")


func _fill_text() -> void:
	if _i < 0:
		return
	var s := _step()
	var need := needs(s[0])
	var goal := goal_text(s) if need == "" else "Can't be done with your settings yet."
	var how := how_text(s[0]) if need == "" else need
	if _goal.text != goal:
		_goal.text = goal
	if _how.text != how:
		_how.text = how


func _s(key: String, default: Variant) -> Variant:
	var hud = main.get("hud") if main else null
	return hud.settings.get(key, default) if hud else default


## How this rider plays now: settings and the device used last, worked out once for how_text and needs.
func _setup() -> Dictionary:
	var pad := Pad.using_pad
	var classic := bool(_s("classic_air", false))
	var btn := bool(_s("button_whips", false)) or classic
	var rear := not pad or btn                  # there's a rear whip control
	return {"pad": pad, "classic": classic, "beta": bool(_s("air_controls", true)), "rear": rear,
		"qe": bool(_s("qe_whips", true)) or not rear, "td": bool(_s("steer_turndowns", false)),
		"loaded": bool(_s("preload_tricks", false)) and not classic, "thrown": bool(_s("body_throw", false)) and not classic,
		"steady": pad and bool(_s("steady_tricks", true)) and not classic and not bool(_s("preload_tricks", false)) and not bool(_s("body_throw", false)),
		"speed": clampf(float(_s("whip_speed", 0.5)), 0.3, 1.2) if pad and not classic else 1.0}


## What has to change before a step can be done at all ("" = it can be done as things are).
func needs(id: String) -> String:
	var c := _setup()
	match id:
		"whip", "flat", "scrub", "combo":
			if c.beta and not c.qe:
				return "Your whip control is off. Turn on Settings > Controls > More options > Q / E whips."
	match id:
		"flat":
			if _lay() < 67.0:
				return "Your moves only lay the bike over %d°, and this takes 65°. Pick another set in Garage > Moves, or turn up \"Bike laid over\" for your whips in the tweak menu (Body > Shape)." % roundi(_lay())
		"turndown":
			if not c.td and not c.pad and not (c.beta and c.rear):
				return "Turn on Settings > Controls > More options > Steer turndowns."
		"barspin", "crankflip", "superman", "nacnac":
			if _trick_button(id) == "":
				return _trick_missing(id)
	if how_text(id).contains("unbound"):
		return "One of its controls isn't set. Pick one in Settings > Controls > Keys & buttons."
	return ""


## How far your whip lays the bike over at most (deg): set by the moves from Garage > Moves.
func _lay() -> float:
	if not BodyPoses.use_whips_in_air:
		return 68.0
	return maxf(BodyPoses.get_value("whip_left", "lay_over"), BodyPoses.get_value("whip_right", "lay_over")) * Bike.WHIP_ROLL_PER_LAY


## The step's goal.
func goal_text(s: Array) -> String:
	return String(s[3])


## Your controls for a step: bold names of your own bindings on the device you used last. Every way
## described here is ridden by TutorialBot with both first-launch presets and scored as that trick.
func how_text(id: String) -> String:
	var c := _setup()
	var pad: bool = c.pad
	var beta: bool = c.beta
	var rear: bool = c.rear
	var b := func(action: String) -> String: return KEY % Keybinds.fill("{%s}" % action)
	# which control lays the bike which way. Front whip: Q / E (controller: the right stick).
	# Rear whip: the side keys (controller: the bumpers, swapped by Invert stick rear whip).
	var fr: String = b.call("whip_e")
	var fl: String = b.call("whip_q")
	var rr: String
	var rl: String
	if pad and beta and bool(_s("invert_rear_stick", true)):
		rr = KEY % Keybinds.fill("{pad:whip_left}")
		rl = KEY % Keybinds.fill("{pad:whip_right}")
	else:
		rr = b.call("whip_right")
		rl = b.call("whip_left")
	if not c.qe and not beta:
		fr = rr                              # (one-stick air control: the side keys are the whip too)
		fl = rl
	var sr: String = b.call("steer_right")
	var sl: String = b.call("steer_left")
	var back: String = b.call("lean_back")
	var fwd: String = b.call("lean_forward")
	if bool(_s("invert_lean", false)):
		var was := back
		back = fwd
		fwd = was
	var pop: String = b.call("pop")
	var whip := "%s / %s" % [fl, fr]
	var let_go := "\nLet go before you land so the bike is straight."
	var coast := "\nDon't pedal: the start gives you the speed."
	var loaded: bool = c.loaded
	var thrown: bool = c.thrown
	var lip := "\nPreload is on: start it going up the lip, a whip started in the air is smaller." if loaded else ""
	match id:
		"pedal":
			return "Hold %s to pedal." % b.call("throttle")
		"brake":
			return "Hold %s to brake (%s is the front brake on its own)." % [b.call("brake"), b.call("brake_front")]
		"steer":
			return "Steer with %s / %s. Lean into a turn and it carves." % [sl, sr]
		"reset":
			return "Press %s. It puts you back at the start any time: after a crash, or to try something again." % b.call("reset")
		"camera":
			return "Press %s to change the camera, twice to try a couple." % b.call("camera_cycle")
		"berm":
			return "Steer into the turn as it starts banking and stay on the bank all the way round. Don't brake: the bank holds you up."
		"pump":
			return "No pedalling. Hold %s going down the back of each roller and let go going up the next one: you speed up without pedalling." % b.call("tuck")
		"first_air":
			return "Just roll over it and let the bike land on its own." + coast
		"pop":
			return "Hold %s going up the lip and let go right at the top: you spring off it." % pop + coast
		"whip":
			var hold := "\nHold it about half a second, until the nose swings round; a quick flick only lays it flat (a tabletop)." if c.pad else ""
			return "In the air hold %s (one side or the other)." % whip + hold + lip + let_go + coast
		"flat":
			return "Hold %s as soon as you leave the lip, all the way, and keep holding so it lays right over." % whip + lip + let_go \
				+ ("\nToo slow? Raise Settings > Controls > More options > Whip speed." if float(c.speed) < 0.75 else "") + coast
		"turndown":
			var ways: Array[String] = []
			if beta and rear:
				ways.append("In the air hold the rear whip on its own: %s or %s." % [rr, rl] + let_go)
			if c.td:
				ways.append("In the air whip and steer hard the same way: %s + %s, or %s + %s." % [fr, sr, fl, sl] \
					+ "\nLet go by the top of the jump. Held longer, you land on the front wheel and crash.")
			if c.pad:
				ways.append("In the air whip with the right stick, then roll it down into the bottom corner." \
					+ "\nLet go by the top of the jump. Held longer, you land on the front wheel and crash.")
			return "\nOr: ".join(ways) + coast
		"scrub":
			return "Hold %s going up the lip so it can't throw you, and keep holding it until your wheels leave; whip (%s) just before the top." % [b.call("tuck"), whip] \
				+ "\nYou fly low: hold the whip for about %.1f s, then let go to land straight." % (0.15 + 0.15 / float(c.speed)) + coast
		"spin":
			var other := beta and rear             # the 360 is steer and the rear whip on opposite sides
			if thrown:
				var into := "%s and %s" % [sl, rr] if other else sl
				return "Body throws: going up the lip steer the other way (%s), then flick to %s as your wheels leave and keep holding. That spins left; mirror it to go right." % [sr, into] \
					+ "\nThe faster you flick across, the faster you spin." + coast
			var spin := "%s + %s (left) or %s + %s (right)" % [sl, rr, sr, rl] if other else "%s or %s" % [sl, sr]
			if c.classic:
				return "In the air hold %s all the way." % spin \
					+ "\nClassic air is on: it turns only while you hold it, so let go when you're nearly straight again." + coast
			if loaded:
				return "Preload: going up the lip hold %s and %s, all the way, to wind up. Let go of %s at the top and keep holding the spin." % [pop, spin, pop] \
					+ "\nStarted in the air it's slower." + coast
			return "As you leave the lip hold %s all the way%s." % [spin, ", with the whip stick let go" if c.steady else ""] \
				+ "\nKeep holding: you come round straight for the landing." + coast
		"back", "front":
			var lean: String = back if id == "back" else fwd
			if thrown:
				return "Body throws: going up the lip hold %s, then flick to %s as your wheels leave and keep leaning." % [fwd if id == "back" else back, lean] \
					+ "\nThe faster the flick, the faster the flip. Let go once you're past upside down." + coast
			var also := ""
			if beta:
				also = "\nSplit air control: stay off %s in the air, it tips you forward. Holding %s helps you back." % [b.call("throttle"), b.call("brake")] if id == "back" \
					else "\nSplit air control: hold %s as well, it tips you forward. Stay off %s." % [b.call("throttle"), b.call("brake")]
			if c.classic:
				return "In the air hold %s." % lean + also \
					+ "\nClassic air is on: it turns only while you hold it, so let go when you're nearly the right way up." + coast
			return ("Preload: going up the lip hold %s and %s, let go of %s at the top and keep leaning. It's set as you take off." % [pop, lean, pop] if loaded \
				else "As you leave the lip hold %s until it's really turning: then it's set." % lean) + also \
				+ "\nOnce it's set it goes all the way round. Let go once you're past upside down." + coast
		"manual":
			return "Stop pedalling, then tap %s to lift the front. Balance with %s / %s: too far back and you loop out." % [back, back, fwd]
		"wheelie":
			return "Same as a manual but keep pedalling with %s: lift the front with %s and balance with %s." % [b.call("throttle"), back, fwd]
		"nose":
			return "Push %s hard to lift the back wheel, then ease off to balance on the front." % fwd
		"drop":
			return "Roll off the edge without braking. Lean back a touch (%s) if the front drops." % back
		"barspin", "crankflip", "superman", "nacnac":
			var on := _trick_button(id)
			if on == "":
				return _trick_missing(id)
			var t := Tricks.info(Tricks.index_of(id))
			if bool(_s("preload_tricks", false)):
				return "Preload: going up the lip hold %s and %s to wind up. Let go of %s at the top and keep holding %s: it goes as you take off. %s" % [pop, KEY % on, pop, KEY % on,
					"Let go early enough to get back on the bike." if int(t["kind"]) == Tricks.HOLD else "Landing in the middle of it is a crash."] + coast
			if int(t["kind"]) == Tricks.HOLD:
				return "In the air hold %s. Let go early enough to get back on the bike before you land." % (KEY % on) + coast
			return "In the air tap %s. Landing in the middle of it is a crash." % (KEY % on) + coast
		"combo":
			var with := ""
			for s: Array in steps():
				if Tricks.index_of(s[0]) > 0 and _trick_button(s[0]) != "":
					with = "a %s (%s)" % [String(s[2]).to_lower(), KEY % _trick_button(s[0])]
					break
			return ("In one jump, whip (%s) and do %s at the same time." % [whip, with] if with != "" \
				else "In one jump, spin a 360 and whip (%s) as you come round." % whip) + lip + let_go + "\nEach extra trick adds ×0.5 XP." + coast
		"wheel":
			return "Hold %s for the start wheel: the map's start, its roller line and every start flag. Point at one and let go to ride from it." % b.call("start_wheel")
		"workshop":
			return "Press %s on any map for the Workshop: dig and raise ground, draw trails, build jumps (it shows how you'll fly off them), place props and start flags, then ride it straight away." % [KEY % Keybinds.fill("{build_toggle}")]
		"garage":
			return "Main menu > GARAGE: bikes, paint, your rider's clothes and helmet, and Moves (how your rider whips and does tricks, and which trick is on which button)."
		"maps":
			return "Main menu > CHANGE MAP for the other worlds and Virgin Ridges; URBAN for a street spot with rails and ledges (slide them on the chainring) and real cities."
		"online":
			return "Main menu > RACE for timed runs; ONLINE to ride with friends and swap community maps. Settings has the controls, the riding presets and the graphics."
	return ""


## Why a trick has no button that works: not on one, or on one something else is using.
func _trick_missing(id: String) -> String:
	for i in Tricks.BUTTONS:
		if int(_s("trick_%d" % (i + 1), Tricks.DEFAULT_BUTTONS[i])) == Tricks.index_of(id):
			var e := Keybinds.current("trick_%d" % (i + 1), Pad.using_pad)
			if e == null:
				return "It's on Trick %d, which has no button yet. Pick one in Settings > Controls > Keys & buttons." % (i + 1)
			return "It's on %s, but %s is using that button. Move it in Settings > Controls > Tricks." % [KEY % Keybinds.name_of(e),
				"Classic air's rear whip" if bool(_s("classic_air", false)) else "the rear whip or the front brake"]
	return "It isn't on a button. Pick one in Garage > Moves, or Settings > Controls > Tricks."


## The name of the button this trick is on ("" = not on one that works right now).
func _trick_button(id: String) -> String:
	for i in Tricks.BUTTONS:
		if int(_s("trick_%d" % (i + 1), Tricks.DEFAULT_BUTTONS[i])) == Tricks.index_of(id):
			var e := Keybinds.live("trick_%d" % (i + 1), Pad.using_pad)
			if e != null:
				return Keybinds.name_of(e)
	return ""


# ------------------------------------------------------------------ the panel

func _build() -> void:
	_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.border_width_left = 6
	sb.border_color = ACCENT
	sb.content_margin_left = 14
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 6
	_box.add_theme_stylebox_override("panel", sb)
	_box.anchor_left = 0.015
	_box.anchor_right = 0.015
	_box.anchor_top = 0.2
	_box.anchor_bottom = 0.2
	_box.custom_minimum_size.x = 340
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(v)
	_count = _label(11, Color(INK, 0.6), true)
	v.add_child(_count)
	_title = _label(24, INK, true)
	var slant := FontVariation.new()
	slant.base_font = UiStyle.bold_font()
	slant.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.2, 1), Vector2.ZERO)
	_title.add_theme_font_override("font", slant)
	v.add_child(_title)
	_goal = _label(14, INK, false)
	v.add_child(_goal)
	_how = RichTextLabel.new()
	_how.bbcode_enabled = true
	_how.fit_content = true
	_how.scroll_active = false
	_how.custom_minimum_size.x = 310
	_how.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_how.add_theme_font_size_override("normal_font_size", 14)
	_how.add_theme_font_size_override("bold_font_size", 14)
	_how.add_theme_font_override("bold_font", UiStyle.bold_font())
	var tag := PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = TAG_BG
	tsb.content_margin_left = 8
	tsb.content_margin_right = 8
	tsb.content_margin_top = 5
	tsb.content_margin_bottom = 6
	tag.add_theme_stylebox_override("panel", tsb)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_how.add_theme_color_override("default_color", PAPER)
	tag.add_child(_how)
	v.add_child(tag)
	_note = _label(13, Color("#a32630"), true)
	v.add_child(_note)
	_foot = _label(10, Color(INK, 0.55), false)
	v.add_child(_foot)


func _label(size: int, colour: Color, bold: bool) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 310
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	if bold:
		l.add_theme_font_override("font", UiStyle.bold_font())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
