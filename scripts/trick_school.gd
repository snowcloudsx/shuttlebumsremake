class_name TrickSchool
extends CanvasLayer
## Pause > Trick school: one lesson per trick (and the basics). A small panel at the left edge
## says what to do and which of YOUR controls do it (the device used last, your bindings and
## settings), and ticks off when Progress sees the trick ridden away clean, then moves to the
## next one not done yet. Done lessons are saved (Progress.school_done); each pays a little XP
## the first time.

const LESSON_XP := 25
const ADVANCE_T := 2.6                       # seconds on the "done" panel before the next lesson

const PAPER := Color("#f1e7d3")
const INK := Color("#1d1510")
const CLAY := Color("#d4743c")
const TAG_BG := Color("#1e3328")
const LIME := Color("#b5e35a")
const KEY := "[b][color=#b5e35a]%s[/color][/b]"     # a control's name in the how-to

var main: Node
var _lesson := -1                            # index into lessons(), -1 = school closed
var _look_t := 0.0
var _done_t := 0.0                           # > 0: showing "done", counting down to the next
var _box: PanelContainer
var _count: Label
var _title: Label
var _goal: Label
var _how: RichTextLabel
var _foot: Label


## [id, title, goal, check] — check: "speed", "air", "combo", or words in the trick's name
## ("A|B" = any of them; "-X" = must not contain X).
static func lessons() -> Array:
	return [
		["ride", "Ride", "Pedal up to 25 km/h.", "speed"],
		["air", "Get some air", "Hit a jump (or pop off a bump) and land it with 0.6 s of air or more.", "air"],
		["whip", "Whip", "Lay the bike over in the air, then bring it back straight before you land.", "WHIP"],
		["flat", "Flat whip", "Lay it over 65° or more: a FLAT or PANCAKE WHIP.", "FLAT WHIP|PANCAKE WHIP"],
		["table", "Tabletop", "Lay the bike flat but keep it pointing where you're flying.", "TABLETOP|FULL TABLE"],
		["turndown", "Turndown", "Lay it over with the bars turned down toward the ground.", "TURNDOWN"],
		["scrub", "Scrub", "Soak up the lip and lay the bike over, so you fly out low and fast.", "SCRUB"],
		["spin", "360", "Spin all the way round in one jump.", "360|720|1080"],
		["back", "Backflip", "Flip all the way round backwards.", "BACKFLIP"],
		["front", "Frontflip", "Flip all the way round forwards.", "FRONTFLIP"],
		["manual", "Manual", "Ride on the back wheel without pedalling for 0.8 s or more.", "MANUAL|-NOSE"],
		["wheelie", "Wheelie", "Ride on the back wheel while pedalling for 0.8 s or more.", "WHEELIE"],
		["nose", "Nose manual", "Ride on the front wheel for 0.8 s or more. The hardest one.", "NOSE MANUAL"],
		["slide", "Rail slide", "Hop onto a rail or a ledge's edge at an angle and slide it on the chainring (Urban).", "SLIDE"],
		["barspin", "Barspin", "Throw the bars round and catch them before you land.", "BARSPIN"],
		["tailwhip", "Tailwhip", "Kick the bike round under you and land back on the pedals.", "TAILWHIP"],
		["crankflip", "Crankflip", "Flick the cranks backwards once round.", "CRANKFLIP"],
		["superman", "Superman", "Stretch out behind the bike, then get back on.", "SUPERMAN"],
		["seatgrab", "Seat grab", "A superman with a hand on the saddle.", "SEAT GRAB"],
		["nacnac", "Nac nac", "Kick a leg over the back wheel and back.", "NAC NAC"],
		["combo", "Combo", "Two tricks in one jump.", "combo"],
	]


func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_box.hide()


func active() -> bool:
	return _lesson >= 0


func current_id() -> String:
	return String(lessons()[_lesson][0]) if _lesson >= 0 else ""


## Starts at lesson i (or the first one not done yet when i < 0).
func start(i := -1) -> void:
	Progress.ensure_loaded()
	if i < 0:
		i = _next_open(0)
		if i < 0:
			i = 0
	_lesson = i
	_done_t = 0.0
	_show_lesson()


func stop() -> void:
	_lesson = -1
	_box.hide()


static func is_done(id: String) -> bool:
	Progress.ensure_loaded()
	return Progress.school_done.has(id)


static func done_count() -> int:
	Progress.ensure_loaded()
	var n := 0
	for l: Array in lessons():
		if Progress.school_done.has(l[0]):
			n += 1
	return n


## The next lesson not done yet that can be done with your settings (-1: none).
func _next_open(from: int) -> int:
	var ls := lessons()
	for k in ls.size():
		var i := (from + k) % ls.size()
		if not Progress.school_done.has(ls[i][0]) and needs(ls[i][0]) == "":
			return i
	return -1


## Progress: a trick (or air, or manual) was ridden away clean.
func on_trick(info: Dictionary) -> void:
	if _lesson < 0 or _done_t > 0.0:
		return
	var check: String = lessons()[_lesson][3]
	var name: String = info.get("name", "")
	var ok := false
	match check:
		"speed":
			ok = false
		"air":
			ok = float(info.get("air", 0.0)) >= 0.6
		"combo":
			ok = int(info.get("tricks", 0)) >= 2
		_:
			ok = _name_matches(name, check)
	if ok:
		_complete()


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
	var first := not Progress.school_done.has(id)
	Progress.school_done[id] = true
	if first and main and main.get("progress"):
		main.progress.add_xp(LESSON_XP, "school")      # saves too
	_done_t = ADVANCE_T
	_count.text = "TRICK SCHOOL  ·  %d / %d" % [done_count(), lessons().size()]
	_title.text = "%s  ✓" % String(lessons()[_lesson][1]).to_upper()
	_title.add_theme_color_override("font_color", Color("#3f7d1f"))
	_goal.text = "Nice!" + ("  +%d XP" % LESSON_XP if first else "")
	var nxt := _next_open(_lesson + 1)
	var left := lessons().size() - done_count()
	_how.text = "Next: [b]%s[/b]" % lessons()[nxt][1] if nxt >= 0 else ("[b]Every lesson done.[/b] Go and link them up." if left <= 0 \
		else "[b]That's every lesson your settings allow.[/b] The other %d say what to change in Pause > Trick school." % left)
	_foot.text = ""


func _process(delta: float) -> void:
	if _lesson < 0:
		return
	var ride_ok := _riding()
	_box.visible = ride_ok
	if _done_t > 0.0:
		_done_t -= delta
		if _done_t <= 0.0:
			var nxt := _next_open(_lesson + 1)
			if nxt < 0:
				stop()
			else:
				_lesson = nxt
				_show_lesson()
		return
	if not ride_ok:
		return
	_look_t -= delta
	if _look_t <= 0.0:                        # a setting, a button or the device changed: say it the new way
		_look_t = 0.5
		_fill_text()
	if lessons()[_lesson][3] == "speed":
		var bike = main.get("bike") if main else null
		if bike and absf(float(bike.get("speed"))) * 3.6 >= 25.0:
			_complete()


func _riding() -> bool:
	var p = main.get("progress") if main else null
	return p != null and p.call("_riding")


# ------------------------------------------------------------------ the panel text

func _show_lesson() -> void:
	var l: Array = lessons()[_lesson]
	_count.text = "TRICK SCHOOL  ·  %d / %d%s" % [_lesson + 1, lessons().size(), "  ✓" if is_done(l[0]) else ""]
	_title.text = String(l[1]).to_upper()
	_title.add_theme_color_override("font_color", INK)
	_fill_text()
	_foot.text = "Pause > Trick school to pick another or stop"
	_box.visible = _riding()


func _fill_text() -> void:
	var l: Array = lessons()[_lesson]
	var need := needs(l[0])
	var goal := goal_text(l) if need == "" else "Can't be done with your settings yet."
	var how := how_text(l[0]) if need == "" else need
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


## What has to change before a lesson can be done at all ("" = it can be done as things are).
func needs(id: String) -> String:
	var c := _setup()
	match id:
		"whip", "flat", "scrub", "table", "combo":
			if c.beta and not c.qe:
				return "Your whip control is off. Turn on Settings > Controls > Whip with Q / E or right stick."
	match id:
		"flat":
			if _lay() < 67.0:
				return "Your moves only lay the bike over %d°, and this takes 65°. Pick another set in Garage > Moves, or turn up its lay-over." % roundi(_lay())
		"table":
			if not c.beta and not c.steady:
				if c.pad and not (c.loaded or c.thrown or c.classic):
					return "With one-stick air control, whipping and steering together spins a 360. Turn on Settings > Riding > Consistent tricks (controller), or Separate front / rear air control."
				return "With one-stick air control, whipping and steering together spins a 360. Turn on Settings > Riding > Separate front / rear air control."
		"turndown":
			if not c.td and not (c.beta and c.rear):
				return "Turn on Settings > Controls > Turndown by steering."
		"barspin", "tailwhip", "crankflip", "superman", "seatgrab", "nacnac":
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


## Seconds of air a lesson takes with your settings and bike.
func _air_needed(id: String) -> float:
	var c := _setup()
	var bike := main.get("bike") as Bike if main else null
	var turn := [1.0, 1.0, 1.0]
	if bike:
		turn = bike.h_air.map(func(h: float) -> float: return maxf(h, 0.5))
	match id:
		"flat":
			return snappedf(0.65 + 65.0 / (rad_to_deg(Bike.AIR_WHIP_RATE) * float(c.speed) * turn[2]), 0.1)
		"spin":
			return snappedf((2.0 if c.classic else 1.5) / turn[1], 0.1)
		"back", "front":
			return snappedf((2.0 if c.classic else 1.5) / turn[0], 0.1)
	return 0.0


## The lesson's goal, with the numbers your settings make true.
func goal_text(l: Array) -> String:
	var air := _air_needed(l[0])
	return String(l[2]) + (" Needs about %.1f s of air." % air if air > 0.0 else "")


## Your controls for a lesson: bold names of your own bindings on the device you used last. Every
## way described here was ridden with those settings and scored as that trick (2026-12-17).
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
	var loaded: bool = c.loaded
	var thrown: bool = c.thrown
	var lip := "\nPreload is on: start it going up the lip, a whip started in the air is smaller." if loaded else ""
	match id:
		"ride":
			return "Hold %s to pedal, %s to brake, steer with %s / %s." % [b.call("throttle"), b.call("brake"), sl, sr]
		"air":
			return "Ride fast at a jump. On a bump, hold %s and let go at the top to pop up." % pop
		"whip":
			return "In the air hold %s (one side or the other)." % whip + lip + let_go
		"flat":
			return "On a bigger jump hold %s all the way, and longer, so it lays right over." % whip + lip + let_go \
				+ ("\nToo slow? Raise Settings > Riding > Whip speed (controller)." if float(c.speed) < 0.75 else "")
		"table":
			if beta and rear and (not pad or c.classic):
				return "In the air hold %s and %s together (both lay it right), or %s and %s." % [fr, rr, fl, rl] + let_go
			return "In the air whip and steer the other way, both all the way: %s + %s, or %s + %s." % [fr, sl, fl, sr] \
				+ "\nLet go at the top of the jump so the bike is straight when you land."
		"turndown":
			var ways: Array[String] = []
			if beta and rear:
				ways.append("In the air hold the rear whip on its own: %s or %s." % [rr, rl] + let_go)
			if c.td:
				ways.append("In the air whip and steer hard the same way: %s + %s, or %s + %s." % [fr, sr, fl, sl] \
					+ "\nLet go by the top of the jump. Held longer, you land on the front wheel and crash.")
			return "\nOr: ".join(ways)
		"scrub":
			return "Pick a jump with a steep lip. Hold %s going up it so it can't throw you, then whip (%s) as you leave it." % [b.call("tuck"), whip] \
				+ "\nYou fly low: hold the whip for about %.1f s, then let go to land straight." % (0.15 + 0.15 / float(c.speed))
		"spin":
			var other := beta and rear             # the 360 is steer and the rear whip on opposite sides
			if thrown:
				var into := "%s and %s" % [sl, rr] if other else sl
				return "Body throws: going up the lip steer the other way (%s), then flick to %s as your wheels leave and keep holding. That spins left; mirror it to go right." % [sr, into] \
					+ "\nThe faster you flick across, the faster you spin."
			var spin := "%s + %s (left) or %s + %s (right)" % [sl, rr, sr, rl] if other else "%s or %s" % [sl, sr]
			if c.classic:
				return "In the air hold %s all the way." % spin \
					+ "\nClassic air is on: it turns only while you hold it, so let go when you're nearly straight again."
			if loaded:
				return "Preload: going up the lip hold %s and %s, all the way, to wind up. Let go of %s at the top and keep holding the spin." % [pop, spin, pop] \
					+ "\nStarted in the air it's slower and needs a much bigger jump."
			return "In the air hold %s all the way%s." % [spin, ", with the whip stick let go" if c.steady else ""] \
				+ "\nKeep holding: you come round straight for the landing, or go again if there's air for a 720."
		"back", "front":
			var lean: String = back if id == "back" else fwd
			if thrown:
				return "Body throws: going up a big lip hold %s, then flick to %s as your wheels leave and keep leaning." % [fwd if id == "back" else back, lean] \
					+ "\nThe faster the flick, the faster the flip. Let go once you're past upside down."
			var also := ""
			if beta:
				also = "\nSeparate front / rear control: stay off %s in the air, it tips you forward. Holding %s helps you back." % [b.call("throttle"), b.call("brake")] if id == "back" \
					else "\nSeparate front / rear control: hold %s as well, it tips you forward. Stay off %s." % [b.call("throttle"), b.call("brake")]
			if c.classic:
				return "Off a big jump hold %s in the air." % lean + also \
					+ "\nClassic air is on: it turns only while you hold it, so let go when you're nearly the right way up."
			return ("Preload: going up a big lip hold %s and %s, let go of %s at the top and keep leaning. It's set as you take off." % [pop, lean, pop] if loaded \
				else "Off a big jump hold %s in the air until it's really turning: then it's set." % lean) + also \
				+ "\nOnce it's set it goes all the way round. Let go once you're past upside down."
		"manual":
			return "Ride fast, stop pedalling, then tap %s to lift the front. Balance with %s / %s: too far back and you loop out." % [back, back, fwd]
		"wheelie":
			return "Same as a manual but keep pedalling with %s: lift the front with %s and balance with %s." % [b.call("throttle"), back, fwd]
		"nose":
			return "At speed, push %s hard to lift the back wheel, then ease off to balance on the front." % fwd
		"slide":
			return ("In the Urban spot or Union Square (main menu > URBAN), ride at a rail or a ledge's edge at about 30° to it." \
				+ "\nHold %s and let go just before it so the bike hops up and the chainring lands on top: a CRANKSLIDE (side on, ~90°: a BASH SLIDE)." \
				+ "\nOn the rail, %s / %s and %s / %s move your weight to stay over it. Tap %s again to hop off the side your front wheel points to.") \
				% [pop, sl, sr, back, fwd, pop]
		"barspin", "tailwhip", "crankflip", "superman", "seatgrab", "nacnac":
			var on := _trick_button(id)
			if on == "":
				return _trick_missing(id)
			var t := Tricks.info(Tricks.index_of(id))
			if bool(_s("preload_tricks", false)):
				return "Preload: going up the lip hold %s and %s to wind up. Let go of %s at the top and keep holding %s: it goes as you take off. Started in the air it's slower. %s" % [pop, KEY % on, pop, KEY % on,
					"Let go early enough to get back on the bike." if int(t["kind"]) == Tricks.HOLD else "Landing in the middle of it is a crash."]
			if int(t["kind"]) == Tricks.HOLD:
				return "In the air hold %s. Let go early enough to get back on the bike before you land." % (KEY % on)
			return "In the air tap %s. Hold it to go round again if there's air for it. Landing in the middle of it is a crash." % (KEY % on)
		"combo":
			var with := ""
			for l: Array in lessons():
				if Tricks.index_of(l[0]) > 0 and _trick_button(l[0]) != "":
					with = "a %s (%s)" % [String(l[1]).to_lower(), KEY % _trick_button(l[0])]
					break
			return ("In one jump, whip (%s) and do %s at the same time." % [whip, with] if with != "" \
				else "In one jump, spin a 360 and whip (%s) as you come round." % whip) + lip + let_go + "\nEach extra trick adds ×0.5 XP."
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
	sb.border_color = CLAY
	sb.content_margin_left = 14
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 6
	_box.add_theme_stylebox_override("panel", sb)
	_box.anchor_left = 0.015
	_box.anchor_right = 0.015
	_box.anchor_top = 0.22
	_box.anchor_bottom = 0.22
	_box.custom_minimum_size.x = 330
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
	_how.custom_minimum_size.x = 300
	_how.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_how.add_theme_font_size_override("normal_font_size", 14)
	_how.add_theme_font_size_override("bold_font_size", 14)
	_how.add_theme_font_size_override("italics_font_size", 13)
	_how.add_theme_color_override("default_color", Color(INK, 0.85))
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
	_foot = _label(10, Color(INK, 0.5), false)
	v.add_child(_foot)


func _label(size: int, colour: Color, bold: bool) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 300
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	if bold:
		l.add_theme_font_override("font", UiStyle.bold_font())
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
