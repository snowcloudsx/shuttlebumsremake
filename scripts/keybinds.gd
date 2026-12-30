class_name Keybinds
extends RefCounted
## Settings > Controls: change any riding control, one key and one controller input each.
##
## Each row has a keyboard slot and a controller slot, each driving one InputMap action (usually
## the same one; the side whips use whip_left / right for keys and whip_stick_left / right for
## the controller (the bumpers by default), so those can be inverted). The defaults are whatever the game set up
## (main._setup_input and friends), captured once at start-up. Changes are saved in
## user://keybinds.cfg and put back over the defaults by apply().
##
## A binding is a key (physical, so it's the same place on any layout), a mouse button, a
## controller button, or a controller stick / trigger direction.

const PATH := "user://keybinds.cfg"

## [id, label, keyboard action, controller action, hint]; "" = no slot of that kind.
const ROWS := [
	["throttle", "Pedal / throttle", "throttle", "throttle", "Hold to pedal. On the Varg it's the throttle."],
	["brake", "Brake", "brake", "brake", "Hold to brake. With Brakes on Separate in the tweak menu (Ride), this is the rear brake."],
	["brake_front", "Front brake", "brake_front", "brake_front", "The front brake's own control, with Brakes on Separate in the tweak menu (Ride)."],
	["steer_left", "Steer left", "steer_left", "steer_left", ""],
	["steer_right", "Steer right", "steer_right", "steer_right", ""],
	["lean_forward", "Lean forward", "lean_forward", "lean_forward", "Body forward over the bars (pitch forward in the air)."],
	["lean_back", "Lean back", "lean_back", "lean_back", "Body back (pitch back in the air)."],
	["weight_forward", "Weight forward", "", "weight_forward", "Settings > Riding > Handling > Weight shift: on the ground, weight over the front (keyboard: Lean forward)."],
	["weight_back", "Weight back", "", "weight_back", "Settings > Riding > Handling > Weight shift: on the ground, weight over the back (keyboard: Lean back)."],
	["trick_1", "Trick 1", "trick_1", "trick_1", "Pick which trick it does in Garage > Moves or Controls > Tricks. On a controller it waits while Button whips use the same button."],
	["trick_2", "Trick 2", "trick_2", "trick_2", "Pick which trick it does in Garage > Moves or Controls > Tricks. On a controller it waits while Button whips use the same button."],
	["trick_3", "Trick 3", "trick_3", "trick_3", "Pick which trick it does in Garage > Moves or Controls > Tricks."],
	["trick_4", "Trick 4", "trick_4", "trick_4", "Pick which trick it does in Garage > Moves or Controls > Tricks. On a controller it waits while a separate front brake uses the same button."],
	["whip_q", "Whip left", "whip_q", "whip_q", "Lays the bike over to the left in the air."],
	["whip_e", "Whip right", "whip_e", "whip_e", "Lays the bike over to the right in the air."],
	["whip_left", "Rear whip left", "whip_left", "whip_stick_left", "Swings the back end out. On a controller: only with Settings > Controls > Button whips on."],
	["whip_right", "Rear whip right", "whip_right", "whip_stick_right", "Swings the back end out. On a controller: only with Settings > Controls > Button whips on."],
	["sit", "Sit down", "sit", "sit", "Motorbikes, hold on the ground: sat down in a turn it leans further and holds its line. Stand up for rough ground and jumps. On a controller the same button is a trick in the air."],
	["clutch", "Clutch / restart", "clutch", "clutch", "Manual clutch on petrol bikes. Hold to disconnect drive or restart a stalled engine."],
	["gear_up", "Gear up", "gear_up", "gear_up", "Motorbikes with gears, Manual gears on. Works in the air too. On a controller the camera moves to a tap of the rewind button on those bikes."],
	["gear_down", "Gear down", "gear_down", "gear_down", "Motorbikes with gears, Manual gears on. Works in the air too. It won't go into a gear that's too low for your speed."],
	["rewind", "Rewind", "rewind", "rewind", "Hold to go back in time, let go to ride from there. Works after a crash too. On a controller, a tap changes the camera."],
	["pop", "Pop / jump", "pop", "pop", ""],
	["tuck", "Tuck", "tuck", "tuck", "Hold to crouch and tuck, like holding pop, but letting go doesn't jump: soak up a lip, pump, tuck in the air."],
	["reset", "Reset", "reset", "reset", "Back to the start (or the start flag you picked). Keep holding for the start-flag wheel."],
	["camera_cycle", "Camera", "camera_cycle", "camera_cycle", "Next camera view."],
	["start_wheel", "Start flags", "start_wheel", "start_wheel", "Hold for the start-flag wheel."],
	["keep_line", "Keep line", "keep_line", "keep_line", "Traced test rides: keep this line."],
	["flashlight", "Flashlight", "flashlight", "flashlight", "Off, low, high."],
	["telemetry", "Telemetry", "telemetry", "telemetry", "Speed, lean and steering numbers."],
	["tweak_menu", "Tweak menu", "tweak_menu", "tweak_menu", "Sliders for your body, suspension and bike, while you ride."],
	["build_toggle", "Workshop", "build_toggle", "build_toggle", "Open / close the trail editor."],
	["menu", "Pause menu", "menu", "menu", ""],
	["music_prev", "Music: previous", "music_prev", "music_prev", "Settings > Audio > Use my music app."],
	["music_play_pause", "Music: play / pause", "music_play_pause", "music_play_pause", "Settings > Audio > Use my music app."],
	["music_next", "Music: next", "music_next", "music_next", "Settings > Audio > Use my music app."],
]

static var _defaults := {}        # "key:<action>" / "pad:<action>" -> InputEvent or null
static var _custom := {}          # same keys -> InputEvent, or null for "unbound"
static var _loaded := false


static func row(id: String) -> Array:
	for r: Array in ROWS:
		if r[0] == id:
			return r
	return []


static func is_pad(e: InputEvent) -> bool:
	return e is InputEventJoypadButton or e is InputEventJoypadMotion


static func _slot_event(action: String, pad: bool) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	for e in InputMap.action_get_events(action):
		if is_pad(e) == pad:
			return e
	return null


## Call once every action exists (main, after the Workshop and HUD set theirs up).
static func capture_defaults() -> void:
	if not _defaults.is_empty():
		return
	for r: Array in ROWS:
		for pad in [false, true]:
			var action: String = r[3] if pad else r[2]
			if action != "":
				_defaults[_k(action, pad)] = _slot_event(action, pad)
	_load()
	# a newer control whose default the player already gave to something else starts unbound
	for pad in [false, true]:
		for action: String in ["brake_front", "trick_1", "trick_2", "trick_3", "trick_4", "sit", "gear_up", "gear_down", "rewind", "clutch"]:
			var fresh := _k(action, pad)
			var d: InputEvent = _defaults.get(fresh)
			if d == null or _custom.has(fresh):
				continue
			for key: String in _custom.keys():
				var c: InputEvent = _custom[key]
				if c != null and same(c, d) and key != fresh and not _may_share(key.get_slice(":", 1), action):
					_custom[fresh] = null
	_tidy()


static func _k(action: String, pad: bool) -> String:
	return ("pad:" if pad else "key:") + action


## The binding in a row's slot now (null: unbound).
static func current(id: String, pad: bool) -> InputEvent:
	_load()
	var r := row(id)
	if r.is_empty():
		return null
	var action: String = r[3] if pad else r[2]
	if action == "":
		return null
	if _custom.has(_k(action, pad)):
		return _custom[_k(action, pad)]
	if pad and (_may_share(action, "trick_1") and action != "sit") or action.begins_with("trick_"):
		return _defaults.get(_k(action, pad))        # (may be waiting: see live())
	# what's live (Lean on left stick moves the lean), else the default
	return _slot_event(action, pad) if InputMap.has_action(action) else _defaults.get(_k(action, pad))


static func is_custom(id: String, pad: bool) -> bool:
	var r := row(id)
	return not r.is_empty() and _custom.has(_k(r[3] if pad else r[2], pad))


## Controls that may sit on the same input: only one of them is in use at a time (yield_tricks), or
## what it does goes by where you are (Sit on the ground, a trick in the air) or what you ride (gears).
const TOGETHER := [
	[["trick_1", "trick_2", "trick_3", "trick_4"], ["whip_left", "whip_right", "whip_stick_left", "whip_stick_right", "brake_front", "sit"]],
	[["sit"], ["whip_left", "whip_right", "whip_stick_left", "whip_stick_right", "brake_front"]],
	[["gear_up", "gear_down"], ["camera_cycle", "start_wheel"]],
	[["rewind"], ["keep_line", "camera_cycle"]],
]
static func _may_share(a: String, b: String) -> bool:
	for t: Array in TOGETHER:
		if (a in t[0] and b in t[1]) or (b in t[0] and a in t[1]):
			return true
	return false


static func one_input(a: String, b: String, pad: bool) -> bool:
	var ea := live(a, pad)
	var eb := live(b, pad)
	return ea != null and eb != null and same(ea, eb)


## After apply(): takes the controller's whip buttons away when Button whips are off, and any trick
## button off an input that a whip button or the front brake is using.
static func yield_tricks(button_whips: bool, front_brake: bool) -> void:
	var busy: Array[InputEvent] = []
	for a: String in ["whip_stick_left", "whip_stick_right", "brake_front"]:
		var e := _slot_event(a, true)
		if e == null:
			continue
		if (front_brake if a == "brake_front" else button_whips):
			busy.append(e)
		elif a != "brake_front":
			InputMap.action_erase_event(a, e)
	for i in range(1, 5):
		var a := "trick_%d" % i
		var e := _slot_event(a, true)
		if e != null and busy.any(func(b: InputEvent) -> bool: return same(b, e)):
			InputMap.action_erase_event(a, e)
	# the front brake's own key is Sit's: Sit moves over one
	if front_brake and one_input("sit", "brake_front", false):
		InputMap.action_erase_event("sit", _slot_event("sit", false))
		var f := InputEventKey.new()
		f.physical_keycode = KEY_F
		InputMap.action_add_event("sit", f)
	if front_brake and one_input("sit", "brake_front", true):
		InputMap.action_erase_event("sit", _slot_event("sit", true))


## The binding that's live now: null while something else has the input (yield_tricks).
static func live(id: String, pad: bool) -> InputEvent:
	var r := row(id)
	return _slot_event(r[3] if pad else r[2], pad) if not r.is_empty() else null


## Put the saved changes (and the defaults under them) into the InputMap.
static func apply() -> void:
	for r: Array in ROWS:
		for pad in [false, true]:
			var action: String = r[3] if pad else r[2]
			if action == "" or not InputMap.has_action(action):
				continue
			var key := _k(action, pad)
			if not _custom.has(key) and not _defaults.has(key):
				continue
			for e in InputMap.action_get_events(action):
				if is_pad(e) == pad:
					InputMap.action_erase_event(action, e)
			var want: InputEvent = _custom.get(key, _defaults.get(key))
			if want != null:
				InputMap.action_add_event(action, want)


## Bind `e` to a row's slot. Another row with the same input gets this row's old one (a swap),
## so nothing ends up doing two things. Returns the label of the row it swapped with, or "".
static func bind(id: String, e: InputEvent) -> String:
	var pad := is_pad(e)
	var r := row(id)
	var action: String = r[3] if pad else r[2]
	if action == "":
		return ""
	var old := current(id, pad)
	var swapped := ""
	for o: Array in ROWS:
		if o[0] == id:
			continue
		var other := current(o[0], pad)
		if other != null and same(other, e) and not _may_share(o[3], r[3]):
			var oa: String = o[3] if pad else o[2]
			_custom[_k(oa, pad)] = old
			swapped = o[1]
	_custom[_k(action, pad)] = e
	_tidy()
	_save()
	apply()
	return swapped


static func reset_all() -> void:
	_custom.clear()
	_save()
	apply()


## Drop changes that are the same as the default again.
static func _tidy() -> void:
	for key: String in _custom.keys():
		var d: Variant = _defaults.get(key)
		var c: Variant = _custom[key]
		if (d == null and c == null) or (d != null and c != null and same(d, c)):
			_custom.erase(key)


static func same(a: InputEvent, b: InputEvent) -> bool:
	if a is InputEventKey and b is InputEventKey:
		return _phys(a) == _phys(b)
	if a is InputEventMouseButton and b is InputEventMouseButton:
		return (a as InputEventMouseButton).button_index == (b as InputEventMouseButton).button_index
	if a is InputEventJoypadButton and b is InputEventJoypadButton:
		return (a as InputEventJoypadButton).button_index == (b as InputEventJoypadButton).button_index
	if a is InputEventJoypadMotion and b is InputEventJoypadMotion:
		var ma := a as InputEventJoypadMotion
		var mb := b as InputEventJoypadMotion
		return ma.axis == mb.axis and signf(ma.axis_value) == signf(mb.axis_value)
	return false


static func _phys(e: InputEventKey) -> Key:
	return e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode


## A clean copy of a pressed input, to store as a binding (null if it can't be one).
static func from_event(e: InputEvent) -> InputEvent:
	if e is InputEventKey:
		var k := InputEventKey.new()
		k.physical_keycode = _phys(e as InputEventKey)
		return k
	if e is InputEventMouseButton:
		var m := InputEventMouseButton.new()
		m.button_index = (e as InputEventMouseButton).button_index
		return m
	if e is InputEventJoypadButton:
		var j := InputEventJoypadButton.new()
		j.button_index = (e as InputEventJoypadButton).button_index
		return j
	if e is InputEventJoypadMotion and absf((e as InputEventJoypadMotion).axis_value) > 0.6:
		var a := InputEventJoypadMotion.new()
		a.axis = (e as InputEventJoypadMotion).axis
		a.axis_value = signf((e as InputEventJoypadMotion).axis_value)
		return a
	return null


# ------------------------------------------------------------------ names

const PAD_BUTTONS := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3", JOY_BUTTON_BACK: "Back",
	JOY_BUTTON_START: "Start", JOY_BUTTON_GUIDE: "Guide", JOY_BUTTON_DPAD_UP: "D-pad up",
	JOY_BUTTON_DPAD_DOWN: "D-pad down", JOY_BUTTON_DPAD_LEFT: "D-pad left",
	JOY_BUTTON_DPAD_RIGHT: "D-pad right", JOY_BUTTON_MISC1: "Share", JOY_BUTTON_TOUCHPAD: "Touchpad",
	JOY_BUTTON_PADDLE1: "Paddle 1", JOY_BUTTON_PADDLE2: "Paddle 2", JOY_BUTTON_PADDLE3: "Paddle 3",
	JOY_BUTTON_PADDLE4: "Paddle 4",
}


static func name_of(e: InputEvent) -> String:
	if e == null:
		return "—"
	if e is InputEventKey:
		var k := _phys(e as InputEventKey)
		var shown := DisplayServer.keyboard_get_keycode_from_physical(k)
		var s := OS.get_keycode_string(shown if shown != KEY_NONE else k)
		return s if s != "" else "Key %d" % k
	if e is InputEventMouseButton:
		return {MOUSE_BUTTON_LEFT: "Mouse left", MOUSE_BUTTON_RIGHT: "Mouse right",
			MOUSE_BUTTON_MIDDLE: "Mouse middle", MOUSE_BUTTON_XBUTTON1: "Mouse 4",
			MOUSE_BUTTON_XBUTTON2: "Mouse 5"}.get((e as InputEventMouseButton).button_index,
			"Mouse %d" % (e as InputEventMouseButton).button_index)
	if e is InputEventJoypadButton:
		var b := (e as InputEventJoypadButton).button_index
		return Pad.glyphs(PAD_BUTTONS.get(b, "Button %d" % b))
	if e is InputEventJoypadMotion:
		var m := e as InputEventJoypadMotion
		var neg := m.axis_value < 0.0
		match m.axis:
			JOY_AXIS_LEFT_X: return "L stick " + ("left" if neg else "right")
			JOY_AXIS_LEFT_Y: return "L stick " + ("up" if neg else "down")
			JOY_AXIS_RIGHT_X: return "R stick " + ("left" if neg else "right")
			JOY_AXIS_RIGHT_Y: return "R stick " + ("up" if neg else "down")
			JOY_AXIS_TRIGGER_LEFT: return Pad.glyphs("LT")
			JOY_AXIS_TRIGGER_RIGHT: return Pad.glyphs("RT")
		return "Axis %d %s" % [m.axis, "-" if neg else "+"]
	return "?"


## Short name for the on-screen hints ("W", "Space", "RT").
static func short(id: String, pad: bool) -> String:
	var n := name_of(current(id, pad))
	return n.replace("L stick ", "L").replace("R stick ", "R") if pad else n


## Text with the player's own keys in it: "{reset}" -> the reset key on the device in use (the
## controller's when one was used last), "{key:reset}" / "{pad:reset}" for one device, and
## "{reset|R}" falls back to "R" when it can't be named yet (start-up, before the controls exist).
static func fill(text: String) -> String:
	if not text.contains("{"):
		return text
	var re := RegEx.create_from_string("\\{(key:|pad:)?([a-z_0-9]+)(?:\\|([^}]*))?\\}")
	var out := text
	for m in re.search_all(text):
		var dev := m.get_string(1)
		var pad := Pad.using_pad if dev == "" else dev == "pad:"
		var id := m.get_string(2)
		if row(id).is_empty():
			continue
		var name := name_of(current(id, pad))
		if name == "—" or name == "?":
			name = m.get_string(3) if m.get_string(3) != "" else "unbound"
		out = out.replace(m.get_string(0), name)
	return out


## Two rows as one hint: "W S", or "L stick" / "Arrows" when they're the two ends of one stick
## (or arrow keys).
static func pair_name(a: String, b: String, pad: bool) -> String:
	var ea := current(a, pad)
	var eb := current(b, pad)
	if ea is InputEventJoypadMotion and eb is InputEventJoypadMotion \
			and (ea as InputEventJoypadMotion).axis == (eb as InputEventJoypadMotion).axis:
		var ax := (ea as InputEventJoypadMotion).axis
		if ax in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			return "L stick"
		if ax in [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
			return "R stick"
	var na := short(a, pad)
	var nb := short(b, pad)
	if not pad and na in ["Up", "Down", "Left", "Right"] and nb in ["Up", "Down", "Left", "Right"]:
		return "Arrows"
	return na + " " + nb


# ------------------------------------------------------------------ saving

static func _save() -> void:
	var cf := ConfigFile.new()
	for key: String in _custom:
		cf.set_value("binds", key, _pack(_custom[key]))
	cf.save(PATH)


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK or not cf.has_section("binds"):
		return
	for key: String in cf.get_section_keys("binds"):
		if key.begins_with("key:") or key.begins_with("pad:"):
			_custom[key] = _unpack(cf.get_value("binds", key))
	if not _defaults.is_empty():
		_tidy()


static func _pack(e: InputEvent) -> Dictionary:
	if e is InputEventKey:
		return {"t": "key", "c": int(_phys(e as InputEventKey))}
	if e is InputEventMouseButton:
		return {"t": "mouse", "c": int((e as InputEventMouseButton).button_index)}
	if e is InputEventJoypadButton:
		return {"t": "btn", "c": int((e as InputEventJoypadButton).button_index)}
	if e is InputEventJoypadMotion:
		return {"t": "axis", "c": int((e as InputEventJoypadMotion).axis), "v": signf((e as InputEventJoypadMotion).axis_value)}
	return {"t": "none"}


static func _unpack(v: Variant) -> InputEvent:
	if v is not Dictionary:
		return null
	var d: Dictionary = v
	match str(d.get("t", "")):
		"key":
			var k := InputEventKey.new()
			k.physical_keycode = int(d.get("c", 0)) as Key
			return k
		"mouse":
			var m := InputEventMouseButton.new()
			m.button_index = int(d.get("c", 1)) as MouseButton
			return m
		"btn":
			var j := InputEventJoypadButton.new()
			j.button_index = int(d.get("c", 0)) as JoyButton
			return j
		"axis":
			var a := InputEventJoypadMotion.new()
			a.axis = int(d.get("c", 0)) as JoyAxis
			a.axis_value = float(d.get("v", 1.0))
			return a
	return null
