class_name TweakMenu
extends CanvasLayer
## F3 while riding: sliders for every part of the rider's body, how much they move, the suspension
## and the bike, down the left of the screen. The ride goes on under it: nothing here takes the
## keyboard, so you steer and drag sliders at once. Slow motion and a camera that looks at the rider
## from any side are for seeing what a slider does in a whip.
##
## Everything it changes is kept somewhere that was there already: the body in the moveset in use
## (Movesets.BODY and STYLE, BodyPoses), suspension, brakes and motor in the Garage's look, the rest
## in the settings. Files are written once you've stopped dragging, and when it closes.
##
## A slider's id says what it is: "body:<Movesets.BODY>", "style:<Movesets.STYLE>",
## "pose:<pose>:<param>" (BodyPoses), "look:<GarageLook>", "set:<Hud.settings>".
## Controller: D-pad up / down pick a row, left / right change it (on the top row: the tab).

signal closed

const TABS := ["Body", "Movement", "Suspension", "Ride"]
const WIDTH := 470.0
const SAME := 0.8              # s: changes to one slider closer than this undo together
const SPEEDS := [1.0, 0.5, 0.25, 0.1]
const VIEWS := [["Ride", 0.0], ["Left", -90.0], ["Front", 180.0], ["Right", 90.0]]      # deg round the rider
const FREE := 9                # (_view: turned by hand)
const LIVE := {"steer_sens": "steer_sensitivity", "whip_strength": "whip_strength", "pop_strength": "pop_strength",
	"air_assist": "air_assist", "landing_assist": "landing_assist", "mx_whip_past": "whip_past"}      # settings the bike can take at once

const SETTINGS := {
	"steer_sens": [0.4, 1.6, 1.0, "Steering speed", "How quickly the bike answers the bars."],
	"pop_strength": [0.5, 1.6, 1.0, "Pop strength", "How high a pop off the ground or a lip sends you."],
	"whip_strength": [0.4, 1.6, 1.0, "Whip strength", "How hard whips and 360s swing the bike."],
	"whip_speed": [0.3, 1.2, 0.5, "Whip speed", "Controller: how fast the bike lays over. How far it goes stays the same."],
	"air_assist": [0.0, 1.0, 1.0, "Air straightening", "How much the bike sets itself straight in the air when you let go."],
	"landing_assist": [0.0, 1.0, 1.0, "Landing help", "How much crooked landings are straightened for you."],
}
## ... the ones only the motocross bike has, with its motor
const MX_SETTINGS := {
	"mx_whip_past": [0.0, 60.0, 0.0, "Whips past flat", "Hold a whip and the bike carries on past flat, wheels up over you. It comes back round in time to land. Off: whips stop at flat."],
}
## One pose's sliders (BodyPoses): what they're called here and what they do.
const POSE_ROWS := {
	"lay_over": ["Bike laid over", "How far the bike lies over under you, at full stick."],
	"hip_twist": ["Hips twisted", "How far your hips turn against the bike."],
	"chest": ["Chest up", "Left: chest down to the bars. Right: sat up."],
	"hang": ["Body off the side", "How far your body hangs off the side of the bike."],
	"lower": ["Body lower", "How low you crouch over the bike."],
	"fwd": ["Body back", "Left: forward over the bars. Right: back over the rear wheel."],
	"cranks": ["Pedals", "Where the pedals sit, round from the front."],
	"knee_out_l": ["knee out", "How far the knee swings out."],
	"knee_out_r": ["knee out", "How far the knee swings out."],
	"elbow_out_l": ["elbow out", "How far the elbow sticks out from your side."],
	"elbow_out_r": ["elbow out", "How far the elbow sticks out from your side."],
	"head_turn": ["Head turned left", "Where you look. Right: to your left."],
}
const PARTS := {
	"travel": [60.0, 100.0, 100.0, "Travel", "How far the wheel can move. Less is firmer and more direct, but bottoms out sooner."],
	"spring": [50.0, 200.0, 100.0, "Spring", "Right: firmer, less sag, harder to bottom out. Left: softer, more grip."],
	"comp": [25.0, 300.0, 100.0, "Compression", "Slows the squish. More holds you up on big hits, too much feels harsh."],
	"reb": [25.0, 300.0, 100.0, "Rebound", "Slows the spring back. Less is poppy, more is calm but packs down."],
	"bottom": [25.0, 400.0, 100.0, "Bottom-out", "The ramp at the end of the travel. More saves heavy landings from bottoming out."],
}
const BRAKES := {
	"brake_bias": [0.0, 100.0, 45.0, "Front share", "How much of the brake goes to the front. Past about 70% a hard stop can throw you over the bars."],
	"brake_power": [50.0, 150.0, 100.0, "Brake power", "How hard both brakes pull together."],
	"brake_front": [50.0, 150.0, 100.0, "Front brake", "Stops you hardest. Too much locks the wheel."],
	"brake_rear": [50.0, 150.0, 100.0, "Rear brake", "More locks the rear sooner, for skids."],
}

var hud: Hud
var main: Node
var bike: Bike

var _tab := 0
var _pose := ""                # "": every pose, else a BodyPoses id
var _hold := false             # the rider held still in _pose, to see it
var _held_at := Transform3D()  # ... and the ride it goes back to
var _held_v := Vector3.ZERO
var _note := ""                # said once instead of the tab's own line, after it's built again
var _both := true              # left and right together
var _speed := 1.0
var _view := 0
var _rows: Array[Dictionary] = []      # {ids, panel, slider, value, label, reset} (or {panel, turn} for the rest)
var _sel := -1                 # the row the controller is on (-1: the tabs)
var _filling := false

var _root: PanelContainer
var _tab_buttons: Array[Button] = []
var _speed_buttons: Array[Button] = []
var _view_buttons: Array[Button] = []
var _list: VBoxContainer
var _scroll: ScrollContainer
var _hint: Label
var _undo_b: Button
var _meters: Array[Control] = []
var _info: Array = []          # the suspension's sag lines: [label, wheel]
var _peak := Vector2.ZERO
var _on_moto := false

var _undo: Array = []          # [[[id, value was], ...], ...]
var _undo_at := -INF
var _undo_for: Array = []
var _held := {}                # the - / + or D-pad direction held: {row, by, t}
var _save_in := -1.0           # s until the moveset and settings are written
var _look_dirty := false
var _set_dirty := false
var _slowed := false           # (Engine.time_scale is ours to put back)
var _orbiting := false


func _init(h: Hud, m: Node) -> void:
	hud = h
	main = m
	bike = h.bike


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	Movesets.ensure_loaded()
	Movesets.hold = true
	_build()
	show_tab(0)


func _exit_tree() -> void:
	_put_away()


func close() -> void:
	_put_away()
	closed.emit()


## Write what's changed, and hand the speed and the camera back.
func _put_away() -> void:
	if not Movesets.hold:
		return
	hold_pose(false)
	set_process(false)                     # (or its last frame puts the camera and the speed back on)
	_flush()
	Movesets.hold = false
	if _look_dirty:
		_look_dirty = false
		GarageLook.save()
	if _slowed:
		Engine.time_scale = 1.0
		_slowed = false
	var cam := _cam()
	if cam:
		cam.orbit_on = false


func _cam() -> ChaseCam:
	return main.get("cam") as ChaseCam if is_instance_valid(main) else null


# ------------------------------------------------------------------ the values

## [min, max, default, label, hint] for an id.
func spec(id: String) -> Array:
	var p := id.split(":")
	match p[0]:
		"body":
			return Movesets.BODY[p[1]]
		"style":
			return Movesets.STYLE[p[1]]
		"pose":
			var d := BodyPoses.param_info(p[2])
			return [d[0], d[1], BodyPoses.default_value(p[1], p[2]), POSE_ROWS[p[2]][0], POSE_ROWS[p[2]][1] + " Changes this pose only."]
		"look":
			if p[1].begins_with("motor_"):
				var m: Dictionary = bike.moto
				var burns: bool = bike.engine != null
				return {"motor_hp": [m["hp_min"], m["hp_max"], m["hp"], "Power", "Less is easier to hold on to: full power lifts the front and spins the back wheel."],
					"motor_regen": [0, 100, m["regen"], "Engine braking" if burns else "Motor braking", "How much it slows when you let go of the throttle."],
					"motor_slide": [0, 300, m["slide"], "Rear slide", "How long the back steps out when you open the throttle in a turn."]}["motor_hp" if p[1].begins_with("motor_hp") else p[1]]
			return BRAKES[p[1]] if BRAKES.has(p[1]) else PARTS[p[1].get_slice("_", 1)]
	return MX_SETTINGS[p[1]] if MX_SETTINGS.has(p[1]) else SETTINGS[p[1]]


func read(id: String) -> float:
	var p := id.split(":")
	match p[0]:
		"body": return Movesets.body_value(p[1])
		"style": return Movesets.style_value(p[1])
		"pose": return BodyPoses.get_value(p[1], p[2])
		"look": return clampf(float(GarageLook.get_look().get(p[1], spec(id)[2])), spec(id)[0], spec(id)[1])
	return float(hud.settings[p[1]])


func write(id: String, v: float) -> void:
	var p := id.split(":")
	v = clampf(v, spec(id)[0], spec(id)[1])
	match p[0]:
		"body": Movesets.set_body(p[1], v)
		"style": Movesets.set_style(p[1], v)
		"pose": BodyPoses.set_value(p[1], p[2], v)
		"look":
			var look := GarageLook.get_look()
			look[p[1]] = roundi(v)
			_look_dirty = true
			if p[1].begins_with("brake_"):
				bike.apply_brakes(look)
			elif p[1].begins_with("motor_"):
				bike.apply_motor(look)
			else:
				bike.apply_suspension(look)
				_peak = Vector2.ZERO
		_:
			hud.set_number(p[1], v)
			if LIVE.has(p[1]):
				bike.set(LIVE[p[1]], v)
			_set_dirty = true
	_save_in = 0.8


func _step(id: String) -> float:
	match _unit(id):
		"m": return 0.0025
		"deg": return 0.5
		"%", "hp", "past": return 1.0
		"s": return 5.0
		"Hz": return 0.05
	return 0.01


func _unit(id: String) -> String:
	var p := id.split(":")
	match p[0]:
		"pose": return BodyPoses.param_info(p[2])[3]
		"look": return "hp" if p[1].begins_with("motor_hp") else ("s" if p[1] == "motor_slide" else "%")
		"body":
			if p[1] == "soak_speed":
				return "Hz"
			if p[1] == "soak_reach":
				return "m"
			var d: Array = Movesets.BODY[p[1]]
			if float(d[2]) == 1.0:
				return "x"
			return "m" if absf(d[1]) < 1.0 else "deg"
		"set":
			if MX_SETTINGS.has(p[1]):
				return "past"
	return "x"


func say(id: String, v: float) -> String:
	match _unit(id):
		"m": return _plain(v * 100.0, spec(id)[0] < 0.0) + " cm"
		"deg": return _plain(v, spec(id)[0] < 0.0) + "°"
		"%":
			if id.ends_with("_travel"):          # (in mm, as bikes are sold)
				var wi := int(id.contains("fork"))
				return "%d mm" % roundi((float(bike.rig["up"][wi]) + bike.susp_down) * 10.0 * v)
			return "%d%%" % roundi(v)
		"hp": return "%d hp" % roundi(v)
		"past": return "off" if v < 1.0 else "+%d°" % roundi(v)
		"s": return "off" if v < 1.0 else "%.2f s" % (v / 100.0)
		"Hz": return "%.2f Hz" % v
	return "%d%%" % roundi(v * 100.0)


static func _plain(v: float, signed: bool) -> String:
	if absf(v) < 0.005:
		return "0"
	var t := ("%+.2f" if signed else "%.2f") % v
	return t.rstrip("0").rstrip(".")


## Change `ids` to `v` as one step of undo (a slider being dragged is one step).
func change(ids: Array, v: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if ids != _undo_for or t - _undo_at > SAME:
		_undo.append(ids.map(func(id: String) -> Array: return [id, read(id)]))
		if _undo.size() > 200:
			_undo.pop_front()
	_undo_for = ids
	_undo_at = t
	for id: String in ids:
		write(id, v)
	_refresh()


func undo() -> void:
	if _undo.is_empty():
		return
	for e: Array in _undo.pop_back():
		write(e[0], e[1])
	_undo_for = []
	_refresh()


## Every slider on this tab back to how it comes.
func reset_tab() -> void:
	var was := []
	for id in _ids():
		if not is_equal_approx(read(id), float(spec(id)[2])):
			was.append([id, read(id)])
	if was.is_empty():
		return
	_undo.append(was)
	_undo_for = []
	for e: Array in was:
		write(e[0], float(spec(e[0])[2]))
	_refresh()


func _ids() -> Array[String]:
	var out: Array[String] = []
	for r in _rows:
		for id: String in r.get("ids", []):
			out.append(id)
	return out


func _flush() -> void:
	_save_in = -1.0
	var held := Movesets.hold
	Movesets.hold = false
	BodyPoses.save()                     # (and the moveset with it)
	Movesets.hold = held
	if _set_dirty:
		_set_dirty = false
		hud.settings_changed.emit()
		hud._save()


# ------------------------------------------------------------------ the tabs

func show_tab(i: int) -> void:
	_tab = posmod(i, TABS.size())
	if _tab != 0:
		hold_pose(false)
	for b in _tab_buttons.size():
		_light(_tab_buttons[b], b == _tab)
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_rows.clear()
	_meters.clear()
	_info.clear()
	_held = {}
	_on_moto = not bike.moto.is_empty()
	match _tab:
		0: _body_tab()
		1: _movement_tab()
		2: _suspension_tab()
		3: _ride_tab()
	_hint.text = _note if _note != "" else ["Every change shows on the rider at once. It's saved in the moveset you're using.",
		"How much of each move you make on the bike.",
		"Ride something rough and watch the bars: the mark is the deepest each end has been.",
		"How the bike answers you."][_tab]
	_note = ""
	_scroll.scroll_vertical = 0
	_sel = mini(_sel, _rows.size() - 1)
	_refresh()


func _again() -> void:                   # (the same tab, built afresh where it was)
	var at := _scroll.scroll_vertical
	show_tab(_tab)
	_scroll.set_deferred("scroll_vertical", at)


func _body_tab() -> void:
	_drop("Moveset", Movesets.sets.map(func(s: Dictionary) -> String: return s["name"]) + ["New copy of this one"], Movesets.active, func(i: int) -> void:
		_flush()
		if i < Movesets.sets.size():
			Movesets.use(i)
		elif not Movesets.add(Movesets.current().duplicate(true)):
			_hint.text = "That's %d movesets: delete one in Garage > Moves first." % Movesets.MAX
			return
		_undo.clear()
		_save_in = 0.1
		_again.call_deferred(),
		"Your body, whips and tricks as one set. Copy it to try something without losing what you have.")
	var names := ["Every pose"] + BodyPoses.POSES.map(func(p: Array) -> String: return "Only: " + str(p[1]).capitalize())
	_drop("Shape", names, 1 + BodyPoses.pose_ids().find(_pose) if _pose != "" else 0, func(i: int) -> void:
		_pose = "" if i == 0 else str(BodyPoses.POSES[i - 1][0])
		hold_pose(i > 0)
		_again.call_deferred(),
		"Every pose: moves your body whatever it's doing. Or pick one pose to change only that.")
	_flip("Left and right together", func() -> bool: return _both, func(on: bool) -> void:
		_both = on
		_again.call_deferred(), "Off: a slider for each side.")
	if _pose != "":
		_flip("Hold it to see it", func() -> bool: return _hold, func(on: bool) -> void:
			hold_pose(on)
			_again.call_deferred(), "The rider stays in this pose, in the air. The throttle rides on from where you were.")
		_head("BODY")
		for k: String in BodyPoses.PHYSICS:
			_slider(["pose:%s:%s" % [_pose, k]])
		_head("LIMBS")
		_pair("pose:%s:knee_out" % _pose, "Knees out")
		_pair("pose:%s:elbow_out" % _pose, "Elbows out")
		_slider(["pose:%s:head_turn" % _pose])
		return
	_flip("Whip poses in the air", func() -> bool: return BodyPoses.use_whips_in_air, func(on: bool) -> void:
		BodyPoses.use_whips_in_air = on
		_save_in = 0.1
		_again.call_deferred(), "On: whips and tables use their own poses. Off: you stay in the riding pose in the air.")
	_head("HIPS")
	for k in ["hips_up", "hips_fwd", "hips_side", "hips_twist"]:
		_slider(["body:" + k])
	_head("BACK AND SHOULDERS")
	for k in ["chest", "back", "shoulder_up", "shoulder_fwd"]:
		_slider(["body:" + k])
	_head("HEAD")
	for k in ["head_nod", "head_turn", "head_tilt"]:
		_slider(["body:" + k])
	_head("ARMS AND HANDS")
	_pair("body:elbow", "Elbows out")
	_slider(["body:arm_bend"])
	_pair("body:wrist", "Wrists down")
	_slider(["body:hands"])
	_head("LEGS AND FEET")
	_pair("body:knee", "Knees out")
	_pair("body:heel", "Heels down")
	_pair("body:toe", "Toes out")
	_pair("body:foot", "Feet forward")


func _movement_tab() -> void:
	_head("HOW YOU MOVE")
	for k in ["loose", "snap", "sway"]:
		_slider(["style:" + k])
	_drop("Trick side", ["Left", "Right"], 1 if Movesets.style_value("side") > 0.0 else 0, func(i: int) -> void:
		Movesets.set_style("side", 1.0 if i == 1 else -1.0)
		_save_in = 0.1, Movesets.STYLE["side"][4])
	_head("TURNS")
	for k in ["turn_hips", "turn_tip", "turn_look", "berm_low"]:
		_slider(["body:" + k])
	_head("TERRAIN")
	for k in ["steep_back", "rollers", "landing"]:
		_slider(["body:" + k])
	_head("SOAKING UP BUMPS")
	for k in ["soak", "soak_reach", "soak_speed", "ahead"]:
		_slider(["body:" + k])


func _suspension_tab() -> void:
	_drop("Setup", Bike.SUSP_PRESETS.map(func(p: Dictionary) -> String: return p["name"]), int(hud.settings["susp_preset"]), func(i: int) -> void:
		hud.pick_option("susp_preset", i)
		_peak = Vector2.ZERO
		_refresh(), "Where the sliders start from. Trail is the default, Original the softest, Stiff the least sag.")
	for wi: int in [1, 0]:
		var legs: bool = wi == 0 and bool(bike.rig.get("hardtail", false))
		var p := "look:fork_" if wi == 1 else "look:shock_"
		_head("FORK (FRONT)" if wi == 1 else ("REAR (YOUR LEGS)" if legs else "SHOCK (REAR)"))
		_meter(wi)
		var line := UiStyle.label("", 13, UiStyle.DIM)
		_list.add_child(line)
		_info.append([line, wi])
		for k: String in PARTS:
			if k != "travel" or not legs:
				_slider([p + k])


func _ride_tab() -> void:
	_head("STEERING AND AIR")
	for k: String in SETTINGS:
		_slider(["set:" + k])
	_head("BRAKES")
	_drop("Brakes", GarageLook.BRAKE_MODES, int(GarageLook.get_look()["brake_mode"]), func(i: int) -> void:
		var look := GarageLook.get_look()
		look["brake_mode"] = i
		bike.apply_brakes(look)
		_look_dirty = true
		_set_dirty = true            # (which buttons are free for tricks goes with it)
		_save_in = 0.1
		_again.call_deferred(), Keybinds.fill("Combined: {key:brake} / {pad:brake} works both. Separate: rear {key:brake} / {pad:brake}, front {key:brake_front} / {pad:brake_front}."))
	for k: String in (["brake_front", "brake_rear"] if int(GarageLook.get_look()["brake_mode"]) == 1 else ["brake_bias", "brake_power"]):
		_slider(["look:" + k])
	if not bike.moto.is_empty():
		_head("ENGINE" if bike.engine else "MOTOR")
		if bike.engine:
			_drop("Gears", ["Automatic", "Manual"], int(bool(hud.settings["manual_gears"])), func(i: int) -> void:
				hud.settings["manual_gears"] = i == 1
				_set_dirty = true
				_save_in = 0.1
				hud._build_hints(), Keybinds.fill("Manual: {key:gear_up} / {pad:gear_up} up, {key:gear_down} / {pad:gear_down} down, in the air too. No clutch, no need to let off."))
		for k: String in GarageLook.MOTOR_KEYS:
			_slider(["look:" + (str(bike.moto.get("hp_key", k)) if k == "motor_hp" else k)])
		for k: String in MX_SETTINGS:
			_slider(["set:" + k])


# ------------------------------------------------------------------ rows

func _head(text: String) -> void:
	var l := UiStyle.caption(text, 16, UiStyle.ACCENT_TEXT)
	l.custom_minimum_size.y = 28
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_list.add_child(l)


## A row's frame: lit while the controller's on it, its hint while the mouse is.
func _frame(hint: String) -> HBoxContainer:
	var panel := PanelContainer.new()
	var face := UiStyle.box(Color(1, 1, 1, 0.0))
	face.set_content_margin_all(1)
	face.content_margin_left = 6
	panel.add_theme_stylebox_override("panel", face)
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.mouse_entered.connect(func() -> void: _hint.text = hint)
	panel.set_meta("hint", hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.custom_minimum_size.y = 27
	panel.add_child(row)
	_list.add_child(panel)
	return row


func _name(row: Control, text: String, w := 152.0) -> Label:
	var l := UiStyle.label(text, 14)
	l.add_theme_font_override("font", UiStyle.body_font())
	l.custom_minimum_size.x = w
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	return l


func _small(row: Control, text: String, w := 22.0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	for st: String in ["normal", "hover", "pressed", "disabled"]:
		var s := UiStyle.box(Color(1, 1, 1, {"normal": 0.06, "hover": 0.16, "pressed": 0.24, "disabled": 0.02}[st]))
		s.set_content_margin_all(0)
		b.add_theme_stylebox_override(st, s)
	b.custom_minimum_size = Vector2(w, 22)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	return b


## One side each, or one slider for both.
func _pair(id: String, both: String) -> void:
	if _both:
		_slider([id + "_l", id + "_r"], both)
		return
	for side: Array in [["_l", "Left "], ["_r", "Right "]]:
		var name: String = spec(id + side[0])[3]
		_slider([id + side[0]], name if name.begins_with(side[1]) else side[1] + name)


func _slider(ids: Array, title := "") -> void:
	var id: String = ids[0]
	var d := spec(id)
	var row := _frame(d[4])
	var r := {"ids": ids, "panel": row.get_parent(), "label": _name(row, title if title != "" else str(d[3]))}
	var less := _small(row, "−")
	var s := HSlider.new()
	s.min_value = d[0]
	s.max_value = d[1]
	s.step = _step(id)
	s.focus_mode = Control.FOCUS_NONE
	s.scrollable = false              # (the wheel scrolls the list)
	s.mouse_filter = Control.MOUSE_FILTER_PASS
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(v: float) -> void:
		if not _filling:
			change(ids, v))
	# where it comes set: a tick on the line
	s.draw.connect(func() -> void:
		var g := s.get_theme_icon("grabber").get_width()
		var x := lerpf(g * 0.5, s.size.x - g * 0.5, inverse_lerp(float(d[0]), float(d[1]), float(d[2])))
		s.draw_line(Vector2(x, s.size.y * 0.5 - 7.0), Vector2(x, s.size.y * 0.5 - 3.0), Color(UiStyle.CREAM, 0.6), 1.0))
	row.add_child(s)
	var more := _small(row, "+")
	for e: Array in [[less, -1.0], [more, 1.0]]:
		(e[0] as Button).button_down.connect(func() -> void: _press(r, e[1]))
		(e[0] as Button).button_up.connect(func() -> void: _held = {})
	var v := UiStyle.label("", 14)
	v.custom_minimum_size.x = 62
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(v)
	var back := _small(row, "")
	Icons.on_button(back, "undo", 13)
	back.tooltip_text = "Put it back"
	back.pressed.connect(func() -> void: change(ids, float(spec(id)[2])))
	r["slider"] = s
	r["value"] = v
	r["reset"] = back
	_rows.append(r)


func _drop(text: String, items: Array, at: int, cb: Callable, hint: String) -> void:
	var row := _frame(hint)
	_name(row, text, 96.0)
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.fit_to_longest_item = false
	ob.clip_text = true
	ob.add_theme_font_size_override("font_size", 14)
	for it: String in items:
		ob.add_item(it)
	ob.select(clampi(at, 0, items.size() - 1))
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.item_selected.connect(cb)
	row.add_child(ob)
	_rows.append({"panel": row.get_parent(), "turn": func(by: int) -> void:
		var i := posmod(ob.selected + by, ob.item_count)
		ob.select(i)
		cb.call(i)})


func _flip(text: String, on: Callable, cb: Callable, hint: String) -> void:
	var row := _frame(hint)
	_name(row, text).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := _small(row, "On" if on.call() else "Off", 66.0)
	_light(b, on.call())
	var turn := func(_by: int = 0) -> void: cb.call(not on.call())
	b.pressed.connect(turn)
	_rows.append({"panel": row.get_parent(), "turn": turn})


## How far the wheel's travel is used now, and the deepest it's been.
func _meter(wi: int) -> void:
	var m := Control.new()
	m.custom_minimum_size = Vector2(0, 18)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.draw.connect(func() -> void:
		var now := bike.suspension_travel()
		var at := clampf(now.x if wi == 1 else now.y, 0.0, 1.0)
		var top := clampf(_peak.x if wi == 1 else _peak.y, 0.0, 1.0)
		var bar := Rect2(6.0, 4.0, m.size.x - 100.0, 10.0)
		m.draw_rect(bar, Color(1, 1, 1, 0.12))
		m.draw_rect(Rect2(bar.position, Vector2(bar.size.x * at, bar.size.y)), UiStyle.ACCENT if at > 0.95 else UiStyle.CREAM)
		m.draw_rect(Rect2(bar.position.x + bar.size.x * top - 1.0, 1.0, 2.0, 16.0), UiStyle.ACCENT_TEXT)
		m.draw_string(UiStyle.caps_font(), Vector2(bar.end.x + 8.0, 14.0), "Deepest %d%%" % roundi(top * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 14,
			UiStyle.ACCENT_TEXT if top > 0.97 else UiStyle.TEXT))
	_list.add_child(m)
	_meters.append(m)


func _refresh() -> void:
	_filling = true
	for r in _rows:
		if not r.has("ids"):
			continue
		var id: String = r.ids[0]
		var v := read(id)
		var moved := false
		for one: String in r.ids:
			moved = moved or not is_equal_approx(read(one), float(spec(one)[2]))
		(r.slider as HSlider).value = v
		(r.value as Label).text = say(id, v) if r.ids.size() == 1 or is_equal_approx(v, read(r.ids[1])) else "differ"
		(r.label as Label).add_theme_color_override("font_color", UiStyle.CREAM if moved else UiStyle.TEXT)
		(r.value as Label).add_theme_color_override("font_color", UiStyle.ACCENT_TEXT if moved else UiStyle.DIM)
		(r.reset as Button).disabled = not moved
		(r.reset as Button).modulate.a = 1.0 if moved else 0.0
	for e: Array in _info:
		var wi: int = e[1]
		(e[0] as Label).text = "  Sinks %d of %d mm under you (%d%%), %.1f N/mm" % [roundi(bike.susp_sag(wi) * 1000.0), roundi(bike.susp_travel(wi) * 1000.0),
			roundi(100.0 * bike.susp_sag(wi) / bike.susp_travel(wi)), bike.susp_rate(wi) / 1000.0]
	_undo_b.disabled = _undo.is_empty()
	for i in _rows.size():
		var face := (_rows[i].panel as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat
		face.bg_color = Color(1, 1, 1, 0.14 if i == _sel and Pad.using_pad else 0.0)
	_filling = false


func _light(b: Button, on: bool) -> void:
	for st: String in ["normal", "hover", "pressed"]:
		(b.get_theme_stylebox(st) as StyleBoxFlat).bg_color = UiStyle.ACCENT if on else Color(1, 1, 1, 0.16 if st == "hover" else 0.06)
	b.add_theme_color_override("font_color", UiStyle.STICKER_TEXT if on else UiStyle.TEXT)


# ------------------------------------------------------------------ the panel

func _build() -> void:
	_root = PanelContainer.new()
	_root.theme = UiStyle.theme()
	var face := UiStyle.panel()
	face.bg_color.a = 0.95                 # (the map's name and the numbers are behind it)
	face.set_content_margin_all(12)
	_root.add_theme_stylebox_override("panel", face)
	_root.anchor_bottom = 1.0
	_root.offset_left = 10
	_root.offset_top = 10
	_root.offset_right = 10 + WIDTH
	_root.offset_bottom = -10
	add_child(_root)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	_root.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	col.add_child(top)
	var title := UiStyle.slanted("TWEAK MENU", 24, UiStyle.STICKER_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_undo_b = _small(top, "Undo", 56)
	_undo_b.pressed.connect(undo)
	_small(top, "Reset tab", 80).pressed.connect(reset_tab)
	_small(top, "Close", 56).pressed.connect(close)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	col.add_child(tabs)
	for i in TABS.size():
		var b := _small(tabs, TABS[i])
		b.custom_minimum_size.y = 28
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(show_tab.bind(i))
		_tab_buttons.append(b)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.focus_mode = Control.FOCUS_NONE
	col.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	_scroll.add_child(_list)

	_hint = UiStyle.label("", 13, UiStyle.DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(WIDTH - 24.0, 38)
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	col.add_child(_hint)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 3)
	col.add_child(foot)
	_name(foot, "Look", 38.0)
	for i in VIEWS.size():
		var b := _small(foot, VIEWS[i][0], 42)
		b.add_theme_font_size_override("font_size", 13)
		b.tooltip_text = "Right-drag the view to look round, scroll to zoom" if i > 0 else "The riding camera"
		b.pressed.connect(look_from.bind(i))
		_view_buttons.append(b)
	var gap := _name(foot, "Speed", 48.0)
	gap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s: float in SPEEDS:
		var b := _small(foot, "%d%%" % roundi(s * 100.0), 38)
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(set_speed.bind(s))
		_speed_buttons.append(b)
	look_from(0)
	set_speed(1.0)


func look_from(i: int) -> void:
	_view = i
	for b in _view_buttons.size():
		_light(_view_buttons[b], b == i)
	var cam := _cam()
	if cam:
		cam.orbit_on = i > 0
		if i > 0:
			cam.orbit = Vector2(deg_to_rad(VIEWS[i][1]) if i < VIEWS.size() else 0.0, 0.12)


func set_speed(s: float) -> void:
	_speed = s if s == 1.0 or can_slow() else 1.0
	if _speed != s:
		_hint.text = "Slow motion is off while you're online or a run is being timed."
	for b in _speed_buttons.size():
		_light(_speed_buttons[b], is_equal_approx(SPEEDS[b], _speed))


## Hold the rider still in the pose being shaped, just over where they are; letting go carries on
## with the ride as it was.
func hold_pose(on: bool) -> void:
	if not is_instance_valid(bike) or not bike.is_inside_tree():
		return
	if on and not _hold and (bike.is_crashed or not can_slow()):
		_note = "Holding a pose is off after a crash, online and in timed runs."
		return
	if on:
		if not _hold:
			_held_at = bike.global_transform
			_held_v = bike.linear_velocity
		_hold = true
		_note = "Held so you can see it. The throttle rides on from where you were."
		bike.preview_pose(_pose)
	elif _hold:
		_hold = false
		bike.end_preview()
		_held_at.origin -= Vector3.UP * (bike.wheel_r + 0.08)      # (reset_to lifts it by that)
		bike.reset_to(_held_at, _held_v)
		bike.reset_physics_interpolation()


## Not with other riders about, nor against a clock.
func can_slow() -> bool:
	var net: Net = main.get("net")
	var race: Node = main.get("race")
	return not (net and net.state == Net.State.ONLINE) and not (race and race.active)


## It shows while you ride: a menu, the Workshop, a replay or walking about puts it out of the way.
func _showing() -> bool:
	return hud.visible and not hud.is_menu_open() and not get_tree().paused


func _process(delta: float) -> void:
	if not is_instance_valid(bike) or hud.on_foot or hud.is_main_menu_open() or main.build.active or main.replay.active:
		close()
		return
	var on := _showing()
	_root.visible = on
	if on and _speed < 1.0 and not can_slow():
		set_speed(1.0)
		_hint.text = "Slow motion is off while you're online or a run is being timed."
	if _hold and on and (Input.is_action_just_pressed("throttle") or not can_slow()):
		hold_pose(false)
		_again()
	var want := _speed if on else 1.0
	if _slowed or want < 1.0:
		Engine.time_scale = want
		_slowed = want < 1.0
	var cam := _cam()
	if cam:
		cam.orbit_on = on and _view > 0
		cam.orbit_shift = (_root.offset_right + 10.0) / maxf(_root.get_viewport_rect().size.x, 1.0)
	delta = minf(delta / maxf(Engine.time_scale, 0.01), 0.1)      # (real seconds)
	if _save_in > 0.0:
		_save_in -= delta
		if _save_in <= 0.0:
			_flush()
	if not on:
		_held = {}
		return
	if _on_moto == bike.moto.is_empty():       # (got on another bike)
		_again()
	_peak = _peak.max(bike.suspension_travel()) if not bike.is_crashed else _peak
	for m in _meters:
		m.queue_redraw()
	if not _held.is_empty():
		_held.t += delta
		if _held.t > 0.35:
			_held.t -= 0.035
			_nudge(_held.row, _held.by)


# ------------------------------------------------------------------ hands

func _press(r: Dictionary, by: float) -> void:
	_nudge(r, by)
	_held = {"row": r, "by": by, "t": 0.0}


func _nudge(r: Dictionary, by: float) -> void:
	var id: String = r.ids[0]
	change(r.ids, snappedf(read(id) + by * _step(id), _step(id)))


## The D-pad, before anything else that uses it (the camera, the start flags, chat).
func _input(event: InputEvent) -> void:
	if _hold and event.is_action_pressed("reset"):      # (main resets the bike next)
		hold_pose(false)
		_again.call_deferred()
	var b := event as InputEventJoypadButton
	if b == null or not _root.visible \
			or b.button_index not in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
		return
	get_viewport().set_input_as_handled()
	_held = {}
	if not b.pressed:
		return
	var by := -1 if b.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_LEFT] else 1
	if b.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN]:
		_sel = clampi(_sel + by, -1, _rows.size() - 1)
		if _sel >= 0:
			_scroll.ensure_control_visible(_rows[_sel].panel)
			_hint.text = (_rows[_sel].panel as Control).get_meta("hint")
		else:
			_scroll.scroll_vertical = 0
			_hint.text = "Left and right change the tab."
		_refresh()
	elif _sel < 0:
		show_tab(_tab + by)
	elif _rows[_sel].has("ids"):
		_press(_rows[_sel], by)
	else:
		(_rows[_sel].turn as Callable).call(by)


## Esc / Start close it; right-drag and the wheel, off the panel, move the camera.
func _unhandled_input(event: InputEvent) -> void:
	if not _root.visible:
		return
	if event.is_action_pressed("menu"):
		get_viewport().set_input_as_handled()
		close()
		return
	var cam := _cam()
	var mb := event as InputEventMouseButton
	if mb and mb.button_index == MOUSE_BUTTON_RIGHT:
		_orbiting = mb.pressed
		if mb.pressed and _view == 0:
			look_from(FREE)
	elif mb and mb.pressed and _view > 0 and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		cam.orbit_dist = clampf(cam.orbit_dist * (0.9 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 1.2, 8.0)
	elif event is InputEventMouseMotion and _orbiting:
		var m: Vector2 = (event as InputEventMouseMotion).relative * 0.006
		cam.orbit = Vector2(wrapf(cam.orbit.x - m.x, -PI, PI), clampf(cam.orbit.y + m.y, -0.3, 1.4))
	else:
		return
	get_viewport().set_input_as_handled()
