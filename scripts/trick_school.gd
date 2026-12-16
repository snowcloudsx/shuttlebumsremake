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
		["turndown", "Turndown", "Lay it over with the nose turned down the same way.", "TURNDOWN"],
		["scrub", "Scrub", "Lay the bike over as you go up the lip so you fly out low and fast.", "SCRUB"],
		["spin", "360", "Spin all the way round in one jump. Needs big air (about 1.5 s).", "360|720|1080"],
		["back", "Backflip", "Flip all the way round backwards. Needs a big jump.", "BACKFLIP"],
		["front", "Frontflip", "Flip all the way round forwards. Needs a big jump.", "FRONTFLIP"],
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
		["combo", "Combo", "Two tricks in one jump, e.g. a scrub into a whip, or a 360 with a whip.", "combo"],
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


func _next_open(from: int) -> int:
	var ls := lessons()
	for k in ls.size():
		var i := (from + k) % ls.size()
		if not Progress.school_done.has(ls[i][0]):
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
	_how.text = "Next: [b]%s[/b]" % lessons()[nxt][1] if nxt >= 0 else "[b]Every lesson done.[/b] Go and link them up."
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
	_goal.text = l[2]
	_how.text = how_text(l[0])
	_foot.text = "Pause > Trick school to pick another or stop"
	_box.visible = _riding()


func _s(key: String, default: Variant) -> Variant:
	var hud = main.get("hud") if main else null
	return hud.settings.get(key, default) if hud else default


## Your controls for a lesson: bold names of your own bindings on the device you used last.
func how_text(id: String) -> String:
	var pad := Pad.using_pad
	var beta := bool(_s("air_controls", true))
	var qe := bool(_s("qe_whips", true)) or pad
	var td := bool(_s("steer_turndowns", false))
	var b := func(action: String) -> String: return KEY % Keybinds.fill("{%s}" % action)
	var no_rear := pad and not bool(_s("button_whips", false)) and not bool(_s("classic_air", false))      # no rear whip on this controller setup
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
	var sr: String = b.call("steer_right")
	var sl: String = b.call("steer_left")
	var back: String = b.call("lean_back")
	var fwd: String = b.call("lean_forward")
	var whip := "%s / %s" % [fr, fl] if beta and qe else "%s / %s" % [rr, rl]
	var need_beta := "" if beta else "\n[i]Turn on Settings > Riding > Separate front / rear air control for this one.[/i]"
	var let_go := "\nLet go before you land so the bike is straight."
	var loaded := bool(_s("preload_tricks", false))
	var thrown := bool(_s("body_throw", false))
	var lip := "\nPreload is on: start it going up the lip, a whip started in the air is smaller." if loaded else ""
	match id:
		"ride":
			return "Hold %s to pedal, %s to brake, steer with %s / %s." % [b.call("throttle"), b.call("brake"), sl, sr]
		"air":
			return "Ride fast at a jump. On a bump, hold %s and let go at the top to pop up." % b.call("pop")
		"whip":
			return "In the air hold %s (one side or the other)." % whip + lip + let_go
		"flat":
			return "On a bigger jump hold %s all the way, and longer, so it lays right over." % whip + lip + let_go
		"table":
			if not beta:
				return need_beta.strip_edges()
			if no_rear:
				return "In the air whip and steer the other way: %s + %s, or %s + %s." % [fr, sl, fl, sr] + let_go
			return "In the air hold %s and %s together (both lay it right), or %s and %s." % [fr, rr, fl, rl] \
				+ "\nOr front whip and steer the other way: %s + %s." % [fr, sl] + let_go
		"turndown":
			if not beta:
				return need_beta.strip_edges()
			if no_rear:
				if td:
					return "In the air whip and steer hard the same way: %s + %s." % [fr, sr] + let_go
				return "On a controller turn on Settings > Controls > Turndown by steering (whip and steer the same way), or Button whips."
			var t := "In the air hold the rear whip on its own: %s or %s." % [rr, rl]
			if td:
				t += "\nOr (Turndown by steering) front whip and steer hard the same way: %s + %s." % [fr, sr]
			elif pad:
				t += "\n[i]Sticks only? Turn on Settings > Controls > Turndown by steering.[/i]"
			return t + let_go
		"scrub":
			return "Pick a jump with a steep lip. As the bike goes up the lip, whip (%s) so it stays low, and fly out flatter than the jump wants." % whip
		"spin":
			if thrown:
				var into := "%s and %s" % [sl, rr] if beta and not no_rear else sl
				return "Body throws: going up the lip steer the other way (%s), then flick to %s as your wheels leave and keep holding. That spins left; mirror it to go right." % [sr, into] \
					+ "\nThe faster you flick across, the faster you spin."
			if loaded:
				var spin := "%s + %s (left) or %s + %s (right)" % [sl, rr, sr, rl] if beta and not no_rear else "%s or %s" % [sl, sr]
				return "Preload: going up the lip hold %s and %s, all the way, to wind up. Let go of %s at the top and keep holding the spin." % [b.call("pop"), spin, b.call("pop")] \
					+ "\nStarted in the air it's slower and needs a much bigger jump."
			if beta and not no_rear:
				return "In the air hold steer and the rear whip on opposite sides, both all the way: %s + %s (left) or %s + %s (right)." % [sl, rr, sr, rl] \
					+ "\nKeep holding: you come round straight for the landing, or go again if there's air for a 720."
			return "In the air hold %s or %s all the way." % [sl, sr] \
				+ "\nKeep holding: you come round straight for the landing, or go again if there's air for a 720."
		"back", "front":
			var lean: String = back if id == "back" else fwd
			if thrown:
				return "Body throws: going up a big lip hold %s, then flick to %s as your wheels leave and keep leaning." % [fwd if id == "back" else back, lean] \
					+ "\nThe faster the flick, the faster the flip. A slow one needs a bigger jump."
			return ("Preload: going up a big lip hold %s and %s, let go of %s at the top and keep leaning. It's set as you take off." % [b.call("pop"), lean, b.call("pop")] if loaded \
				else "Off a big jump hold %s in the air until it's really turning: then it's set." % lean) \
				+ "\nOnce it's set it goes all the way round. Keep holding to stay quick, let go to slow it down."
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
				% [b.call("pop"), sl, sr, back, fwd, b.call("pop")]
		"barspin", "tailwhip", "crankflip", "superman", "seatgrab", "nacnac":
			var on := _trick_button(id)
			var t := Tricks.info(Tricks.index_of(id))
			if on == "":
				return "Put it on a trick button first: Garage > Moves, or Settings > Controls > Tricks."
			if loaded:
				return "Preload: going up the lip hold %s and %s to wind up. Let go of %s at the top and keep holding %s: it goes as you take off. Started in the air it's slower. %s" % [b.call("pop"), KEY % on, b.call("pop"), KEY % on,
					"Let go early enough to get back on the bike." if int(t["kind"]) == Tricks.HOLD else "Landing in the middle of it is a crash."]
			if int(t["kind"]) == Tricks.HOLD:
				return "In the air hold %s. Let go early enough to get back on the bike before you land." % (KEY % on)
			return "In the air tap %s. Hold it to go round again if there's air for it. Landing in the middle of it is a crash." % (KEY % on)
		"combo":
			return "Do two in one air: e.g. a scrub off the lip, then a whip (%s); or a 360 then a whip before landing. Each extra trick adds ×0.5 XP." % whip
	return ""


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
