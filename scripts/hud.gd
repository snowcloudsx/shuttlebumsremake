class_name Hud
extends CanvasLayer
## Ride gauges, telemetry, crash message and pause menu.

signal reset_requested
signal settings_changed
signal replay_requested
signal route_requested
signal editor_requested
signal community_requested(section: String)   # "maps" (Community Maps) or "profile" (profile button)
signal ride_requested(rollers: bool)
signal main_menu_requested
signal park_requested(station: int)      # Settings > Physics test park (physics_park.gd)
signal custom_map_requested(folder: String)   # main menu > CUSTOM MAPS (custom_map.gd)
signal urban_requested(city: String)    # main menu > Urban > the street spot ("") or a city (urban_spot.gd)
signal leaderboard_requested            # race.gd
signal race_requested(on: bool)         # race mode on / off (main.gd)
signal bike_swapped                     # Settings > Misc > Bike: you're on another one
signal look_changed                     # the Garage closed: outfit / paint may be new (Net)
signal train_menu_requested             # pause menu > Train (main opens TrainMenu)
signal trail_map_requested                # pause menu > Trail map (main opens TrailMap)
signal house_requested                  # to the house, or back to it from the menu (house.gd)
signal tutorial_requested               # the first launch's "Take the tutorial?": yes (main loads its course)


const HINTS_FOR := 10.0          # seconds the control hints stay up at the start of a run

var settings := {

	"whip_animation": false,
	"offaxis_rotations": false,
	"cam_distance": 4.3, "cam_height": 1.6, "fov": 70.0, "fisheye": 0.3, "gopro_angle": 10.0, "head_look": 1,
	"valley_mist": 0.65,
	"wind_dust": 0.5,
	"sun_shafts": 0.6,
	"trail_look": 0.0,
	"accel_motion": 0.0,
	"speed_fov": 0.0,
	"helmet_stability": 0.0,
	"head_stability": 0.0,
	"limb_soak": 0.0,
	"mtb_motion": 1.0,
	"mx_motion": 1.0,
	"brake_shift": 0.0,
	"trick_ease": 0.0, "trick_physics": true,
	"trail_wear": 1.0,
	"loose_soil": 1.0,
	"berm_build": 0.0,
	"brake_bumps": 0.0,
	"drive_bumps": 0.0,
	"ride_motion": 0.8, "ride_volume": 0.8, "amb_volume": 0.7, "music_volume": 0.5, "music_riding": false,
	"steer_sens": 1.0, "whip_strength": 1.0, "whip_speed": 0.5, "mx_whip_past": 0.0, "steady_tricks": true, "pop_strength": 1.0,
	"invert_lean": false, "show_controls": true, "show_telemetry": false, "show_inputs": true, "show_start": true,
	"qe_whips": true, "air_controls": true, "low_air_spin_control": true, "legacy_turning": false, "susp_preset": 1, "left_stick_lean": false, "steer_turndowns": false, "analog_whips": false, "build_whips": false, "invert_rear_stick": true, "music_app": false, "np_card": true, "lyrics_on_screen": false, "xp_popups": true, "share_stats": true, "ghost": true, "online": true, "show_riders": true,
	"web_quality": 0, "vibration": true, "auto_update": true, "dust_roost": true, "dust": true, "dust_amount": 1.0, "cloth_lab": false,
	"pocket_pause": false, "misc_unlocked": false, "test_dummy": false, "bunny": false, "bunny_found": false, "gravity": 1.0, "gravity_real": false, "school_menu": false, "school_offered": false,
	"ride_tweaks": 0, "preload_tricks": false, "classic_air": false, "real_spins": true, "lean_pump": false, "body_throw": false, "air_assist": 1.0, "landing_assist": 1.0,
	"manual_clutch": false, "mx_air_control": false, "manual_gears": true, "weight_shift": false, "grip_assist": true, "combo_scoring": false, "side_weight": false, "flick_hop": false,
	"button_whips": false, "trick_1": 1, "trick_2": 3, "trick_3": 4, "trick_4": 6,
}

## Riding > Bike > Tweaks: whole riding + controller setups in one pick. Each sets every key in
## TWEAK_KEYS (anything not listed takes the default). Changing one of those keys by hand shows
## "Custom". The pick isn't trusted from the save: it's worked out from the settings themselves.
const TWEAK_KEYS := ["steer_sens", "whip_strength", "whip_speed", "steady_tricks", "pop_strength", "air_controls", "legacy_turning",
	"susp_preset", "invert_lean", "qe_whips", "analog_whips", "build_whips", "left_stick_lean",
	"steer_turndowns", "invert_rear_stick", "vibration", "preload_tricks", "classic_air", "body_throw", "air_assist", "landing_assist",
	"weight_shift", "grip_assist", "side_weight", "button_whips"]
const TWEAKS := [
	{"name": "Default", "desc": "The game as it comes.", "set": {}},
	{"name": "Cobbo's tweaks", "desc": "Controller: one-stick air control, whips as far as you push, lean with the left stick, turndown by steering, vibration.",
		"set": {"air_controls": false, "analog_whips": true, "left_stick_lean": true, "steer_turndowns": true, "vibration": true}},
	{"name": "Snow's tweaks", "desc": "Keyboard: separate front / rear air control, whips that build up as you hold.",
		"set": {"air_controls": true, "qe_whips": true, "build_whips": true}},
	{"name": "Flow", "desc": "Smooth and planted for cruising and carving: calmer steering, the softer Original suspension, steadier turning.",
		"set": {"steer_sens": 0.85, "whip_strength": 0.9, "legacy_turning": true, "susp_preset": 0, "analog_whips": true}},
	{"name": "Send it", "desc": "Big air and big whips: more pop, stronger whips, Stiff suspension, turndown by steering.",
		"set": {"whip_strength": 1.35, "pop_strength": 1.25, "susp_preset": 2, "steer_turndowns": true, "analog_whips": true}},
	{"name": "Beginner", "desc": "Forgiving: gentler steering and whips, one-stick air control, keyboard whips that build up as you hold.",
		"set": {"steer_sens": 0.85, "whip_strength": 0.8, "pop_strength": 0.9, "air_controls": false, "legacy_turning": true, "build_whips": true}},
	{"name": "Sim", "desc": "As real as it gets: you set up whips and 360s on the lip and bring them back yourself, crooked landings and cases punish you, tyres wash out past their grip, pump the rollers, move your weight.",
		"set": {"air_controls": true, "analog_whips": true, "build_whips": true, "preload_tricks": true, "air_assist": 0.25,
			"landing_assist": 0.2, "weight_shift": true, "grip_assist": false, "side_weight": true, "susp_preset": 0}},
	{"name": "Snow's controller", "desc": "Controller: one-stick air control, whips as far as you push, lean with the left stick, vibration, no steadying on tricks.",
		"set": {"air_controls": false, "analog_whips": true, "left_stick_lean": true, "vibration": true, "steady_tricks": false}},
	{"name": "Controller pro", "desc": "Every controller option on: lean with the left stick, whips as far as you push, turndown by steering, button whips, quicker steering.",
		"set": {"steer_sens": 1.1, "button_whips": true, "left_stick_lean": true, "analog_whips": true, "steer_turndowns": true, "vibration": true}},
]
var _tweak_defaults := {}      # TWEAK_KEYS -> default value (taken before the save is loaded)
var _tweak_option: OptionButton
var _toggles := {}             # settings key -> its On / Off Button
var _applying_tweaks := false
const FIRST_PICKS := [["KEYBOARD", "Snow's tweaks"], ["CONTROLLER", "Snow's controller"]]   # first launch -> TWEAKS
var _input_ask: CanvasLayer    # first launch: "Keyboard or controller?" (gone once answered)

## True while the player is using a controller (last input came from a pad): the key hints
## show pad buttons. Starts true when a pad is plugged in.
var pad_active := Input.get_connected_joypads().size() > 0
var tape: CanvasLayer            # rewinding (Rewind; its type here would tie the scripts in a ring): the dials show its `mark`
var tracing := false             # a traced Workshop test ride: show "Keep line"

## Set by main; telemetry reads speed / lean / steer / air time / grounded from it.
var bike: Bike
var map_name := ""

var _controls: PanelContainer   # the key hints: a see-through strip, bottom middle
var _hint_row: HFlowContainer
var _controls_t := 0.0
var _crash: Label              # on its sticker
var _crash_box: VBoxContainer  # the sticker and how to carry on, top middle
var _crash_tilt: Control
var _crash_key: HBoxContainer
var _crash_again := false      # (the reset key is worth showing)
var _crash_tween: Tween
var _telemetry: Label
var _telemetry_box: PanelContainer
var _starter_hint := ""
var _gauges: Gauges            # speed, input dials and suspension: the cockpit, bottom middle
var _drop: VBoxContainer       # the map and where you're dropping in, top left, fades with the hints
var _drop_from: Label
var start_name := "":          # (main.gd: whenever you're put at a start)
	set(value):
		start_name = value
		if _drop_from:
			_drop_from.text = "Dropping in from %s" % value
			(_drop.get_child(0) as Label).text = "Home" if home_ride else map_name
			if home_ride:
				_drop_from.text = "The road leads to %s" % map_name
var _menu: PanelContainer
var _pause_page: VBoxContainer
var _settings_page: Control
var _stats: Array[Label] = []     # time, top speed, distance, longest air
var _pause_map: Label
var _first_button: Button
var _settings_button: Button
var _settings_back: Button
var _watch_replay: Button
var _house_button: Button
var _tweak_row: Button
var _leave_story: Button
var _layer_was := 1
var _story_over := Callable()      # in the story: what ends it (Career.finish)
var _trail_map_button: Button
var _race_available := false
var _race_active := false
var _race_ranked := false
var _main: MainMenu
var _settings_from_main := false
var on_foot := false             # walking round the house: no ride HUD (main.gd)
var home_ride := false           # riding round the yard at home: the pause menu's House row leads to the map
var _garage_from_house := false
var _garage: Garage
var _hud_editor: HudEditor
var tweaks: TweakMenu           # F3, while it's open
var _hud_edit_row: Button
var _rollers_available := false
var _run_time := 0.0
var _top_speed := 0.0
var _distance := 0.0
var _longest_air := 0.0
var _telemetry_delay := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for k: String in TWEAK_KEYS:
		_tweak_defaults[k] = settings[k]
	settings.merge(Graphics.defaults(OS.has_feature("web")))
	settings["gfx_has_laptop"] = true
	settings.merge(Weather.defaults())
	settings.merge({"ed_fly_speed": 14.0, "ed_look_sens": 1.0, "ed_invert": false,
		"ed_fov": 70.0, "ed_start_fly": false, "cam_mode": 0,
		"start_house": true, "walk_look": 1.0, "walk_invert": false})
	var first_launch := not FileAccess.file_exists("user://settings.cfg")
	_load()
	var cl := OS.get_cmdline_user_args()
	if first_launch and not (cl.has("--autotest") or cl.has("--tour") or cl.has("--bench") or cl.has("--tutorial-check") or cl.has("--pit-check") or cl.has("--career-check") or cl.has("--career-shots") or cl.has("--career-poses")):
		_ask_input.call_deferred()
	# control hints: key caps along the bottom, on as many rows as they need,
	# faded out a few seconds into a run
	_controls = PanelContainer.new()
	_controls.add_theme_stylebox_override("panel", UiStyle.glass(12.0, 6.0))
	_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudLayout.make("hints", self).add_child(_controls)
	_controls.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_controls.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_controls.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_row = HFlowContainer.new()
	_hint_row.alignment = FlowContainer.ALIGNMENT_CENTER
	_hint_row.add_theme_constant_override("h_separation", 16)
	_hint_row.add_theme_constant_override("v_separation", 3)
	_hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls.add_child(_hint_row)
	_controls.minimum_size_changed.connect(_fit_hints.call_deferred)      # (its rows wrapped differently)
	get_viewport().size_changed.connect(_fit_hints)
	Input.joy_connection_changed.connect(func(_d: int, _c: bool) -> void: _apply_visibility())
	# telemetry (debug readout), top left in a small dark box
	_telemetry_box = PanelContainer.new()
	var tb := StyleBoxFlat.new()
	tb.bg_color = Color(0, 0, 0, 0.45)
	tb.set_corner_radius_all(4)
	tb.set_content_margin_all(8)
	_telemetry_box.add_theme_stylebox_override("panel", tb)
	_telemetry_box.position = Vector2(16, 16)
	_telemetry_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_telemetry_box)
	_telemetry = _label("", 12)
	_telemetry.add_theme_color_override("font_color", Color(0.85, 1.0, 0.85))
	_telemetry_box.add_child(_telemetry)
	add_child(_lyrics)
	_build_np_card()
	_build_drop()
	_gauges = Gauges.new()
	_gauges.mode = Gauges.Mode.RIDE
	HudLayout.make("cockpit", self).add_child(_gauges)
	_gauges.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_gauges.offset_left = -Gauges.RIDE_SIZE.x * 0.5
	_gauges.offset_right = Gauges.RIDE_SIZE.x * 0.5
	if not InputMap.has_action("telemetry"):
		InputMap.add_action("telemetry")
		var k := InputEventKey.new()
		k.physical_keycode = KEY_T
		InputMap.action_add_event("telemetry", k)
		# (its controller button, R3, went to Tuck: set one in Settings > Controls)
	if not InputMap.has_action("tweak_menu"):
		InputMap.add_action("tweak_menu")
		var f3 := InputEventKey.new()
		f3.physical_keycode = KEY_F3
		InputMap.action_add_event("tweak_menu", f3)
	_build_crash()
	_build_menu()
	_build_main_menu()
	_apply_visibility()


func _label(t: String, size: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


## Switch the key hints to whichever device was used last.
func _input(event: InputEvent) -> void:
	if not _capture.is_empty():
		_capture_input(event)         # Settings > Controls is waiting for a key / button
		get_viewport().set_input_as_handled()
		return
	var pad := pad_active
	if event is InputEventJoypadButton and event.pressed:
		pad = true
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5:
		pad = true
	elif (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed):
		pad = false
	if pad != pad_active:
		pad_active = pad
		if _controls:
			_build_hints()
	# Settings: Q / E (LB / RB) step through the open group's tabs. Keys follow the Q / E whip
	# binds; on a controller it's always the bumpers (the whips may be on the stick)
	if _settings_page and _settings_page.visible and not event.is_echo():
		var step := 0
		if event is InputEventKey:
			step = -1 if event.is_action_pressed("whip_q") else (1 if event.is_action_pressed("whip_e") else 0)
		elif event is InputEventJoypadButton and event.pressed:
			step = {JOY_BUTTON_LEFT_SHOULDER: -1, JOY_BUTTON_RIGHT_SHOULDER: 1}.get(event.button_index, 0)
		if step != 0:
			_cycle_tab(step)
			get_viewport().set_input_as_handled()


## B on the pause menu: settings page -> pause page -> back to riding.
func menu_back() -> void:
	if _now_page.visible and _menu.visible:
		_show_now(false)
	elif _menu.visible and _pause_page_name != "" and not _settings_page.visible:
		_open_pause_page("")
	elif _settings_page.visible:
		_show_settings(false)
	elif _menu.visible:
		toggle_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("tweak_menu") and visible and not is_menu_open() and not on_foot:
		toggle_tweaks()
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("telemetry") and not is_menu_open() and not on_foot:
		settings["show_telemetry"] = not settings["show_telemetry"]
		_apply_visibility()
		_save()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# the crash line ("Hit the ground - Y / R to reset") stays behind menus, not on top of them
	var editing := HudLayout.editing      # (the HUD editor: every piece shows, with something in it)
	_crash_box.visible = _crash.text != "" and (editing or not is_menu_open())
	if not visible:
		return
	_update_np_card(delta)
	_spotify_t -= delta
	if _spotify_t <= 0.0 and _spotify_show.is_valid():
		_spotify_t = 0.5
		_spotify_show.call()
	if _menu.visible:
		_update_screen(delta)
	_gauges.modulate.a = 0.0 if is_menu_open() and not editing else 1.0   # menus read clean
	_gauges.visible = editing or not on_foot
	_gauges.inputs = bool(settings["show_inputs"])
	_gauges.top_speed = 52 if editing else roundi(_top_speed)
	if editing or (tape != null and tape.get("mark") != null):
		_gauges.clutch_status = ""
	if editing:
		_gauges.show_state(47.0, 0.4, 0.0, 0.3, 0.45, false, -0.8, 0.5)
	elif tape != null and tape.get("mark") != null:
		var there: RefCounted = tape.get("mark")
		var f: Variant = there.get("frame")
		_gauges.gear = there.get("gear")
		_gauges.revs = there.get("revs")
		_gauges.show_state(f.speed * 3.6, f.steer, f.body, f.susp.x, f.susp.y, f.crashed, f.steer_y, f.body_y)
	elif is_instance_valid(bike):
		var clutch_text := ""
		if bike.engine and bike.manual_clutch:
			if bike.engine.stalled:
				clutch_text = "STARTING" if bike.engine.restart > 0.0 else _starter_hint
			elif bike.engine.pulled:
				clutch_text = "CLUTCH"
		_gauges.clutch_status = clutch_text
		_gauges.gear = bike.engine.gear + 1 if bike.engine else 0
		_gauges.revs = bike.engine.revs() if bike.engine else 0.0
		var travel := bike.suspension_travel()
		var beta_air := bike.beta_whip and bike.since_ground > 0.08 and not bike.is_crashed
		_gauges.front_label = "FRONT" if beta_air else "STEER"
		_gauges.rear_label = "REAR" if beta_air else "BODY"
		_gauges.show_state(bike.speed * 3.6, bike.in_steer, bike.in_rear_whip if beta_air else bike.in_whip,
			travel.x, travel.y, bike.is_crashed, bike.brake_level() - bike.in_throttle, bike.in_pitch)
	if not get_tree().paused:
		_controls_t += delta
	var fade := 1.0 if editing else (0.0 if is_menu_open() or tweaks else clampf((HINTS_FOR - _controls_t) / 1.5, 0.0, 1.0))
	_controls.modulate.a = fade
	_drop.modulate.a = fade
	if fade > 0.0:
		_place_drop()
	# the cockpit sits on the hints, and drops to the bottom edge as those fade (each where it
	# starts out: one that's been moved in the HUD editor stays put)
	var lift := 12.0
	if not HudLayout.moved("cockpit") and not HudLayout.moved("hints"):
		var on_hints := (2.0 - _controls.offset_top * HudLayout.size_of("hints")) / HudLayout.size_of("cockpit")
		lift = lerpf(12.0, on_hints, smoothstep(0.0, 1.0, _hint_alpha()))
	if absf(_gauges.offset_bottom + lift) > 0.1:
		_gauges.offset_top = -lift - _gauges.size.y
		_gauges.offset_bottom = -lift
	_telemetry_delay -= delta
	if not _telemetry_box.visible or _telemetry_delay > 0.0:
		return
	_telemetry_delay = 0.1
	if bike == null or not is_instance_valid(bike):
		_telemetry.text = "telemetry: no bike"
		return
	var g: Array = bike.grounded
	_telemetry.text = "fps    %5d\nspeed  %5.1f km/h\nlean   %+6.1f deg\nsteer  %+6.1f deg\nair    %5.2f s\nground F:%s R:%s%s" % [
		Engine.get_frames_per_second(),
		bike.speed * 3.6, rad_to_deg(bike.lean), rad_to_deg(bike.steer), bike.air_time,
		"Y" if g[0] else "-", "Y" if g[1] else "-", "\nCRASHED" if bike.is_crashed else ""]


const EDGE := 20.0                # from the screen's edge to what's in the corners


func _touch() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.get_cmdline_user_args().has("--touch")


## Which map this is and where you start, in the top left corner at the start of a run.
func _build_drop() -> void:
	_drop = VBoxContainer.new()
	_drop.add_theme_constant_override("separation", -4)
	_drop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudLayout.make("drop", self, func() -> Rect2: return HudLayout.text_rect("drop", _drop, _drop.get_children())).add_child(_drop)
	_drop.add_child(UiStyle.slanted(map_name, 34, UiStyle.STICKER_TEXT, 3))
	_drop_from = UiStyle.caption("Dropping in from %s" % start_name, 18, UiStyle.STICKER_TEXT)
	_drop_from.add_theme_constant_override("outline_size", 6)
	_drop_from.add_theme_color_override("font_outline_color", UiStyle.STICKER_INK)
	_drop.add_child(_drop_from)
	for l: Label in _drop.get_children():      # (names people typed: no wider than this)
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.custom_minimum_size.x = 380


## Under the music card and the telemetry, when those are up (and the card's still in this corner).
func _place_drop() -> void:
	var y := 14.0
	if _telemetry_box.visible:
		y = _telemetry_box.position.y + _telemetry_box.size.y + 8.0
	if _np.is_visible_in_tree() and not HudLayout.moved("music"):
		y = maxf(y, HudLayout.slot("music").on_screen().end.y + 8.0)
	_drop.position = Vector2(EDGE, y / HudLayout.size_of("drop"))
	for l: Label in _drop.get_children():
		l.horizontal_alignment = HudLayout.side("drop")


## The crash sticker, top middle, with the reset key under it.
func _build_crash() -> void:
	_crash_box = VBoxContainer.new()
	_crash_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_crash_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crash_box.offset_top = 84
	_crash_box.add_theme_constant_override("separation", 12)
	_crash_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crash_box.hide()
	HudLayout.make("crash", self).add_child(_crash_box)
	_crash_tilt = Control.new()                       # (a container would undo the tilt)
	_crash_tilt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crash_tilt.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_crash_box.add_child(_crash_tilt)
	_crash = UiStyle.slanted("", 28, UiStyle.ACCENT_TEXT)
	var face := UiStyle.sticker(UiStyle.STICKER_INK, 18.0, 3.0, 5.0)      # (black: the tricks' are red)
	face.shadow_color = UiStyle.ACCENT
	_crash.add_theme_stylebox_override("normal", face)
	_crash.rotation_degrees = UiStyle.TILT
	_crash_tilt.add_child(_crash)
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UiStyle.glass(10.0, 3.0))
	strip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crash_box.add_child(strip)
	_crash_key = HBoxContainer.new()
	_crash_key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(_crash_key)


## You crashed: why, and (`again`) the key that puts you back at the start. "" clears it.
func show_crash(why: String, again := true) -> void:
	_crash.text = why.to_upper()
	_crash_again = again
	_crash_box.visible = why != ""
	_crash_box.offset_top = 176.0 if (_race_active or HudLayout.editing) and not HudLayout.moved("clock") \
		else (96.0 if settings["combo_scoring"] else 84.0)      # (under the race clock, or the run's score)
	if _crash_tween:
		_crash_tween.kill()
	if why == "":
		return
	_crash.reset_size()
	_crash_tilt.custom_minimum_size = _crash.get_minimum_size()
	_crash.pivot_offset = _crash.size / 2.0
	_crash.scale = Vector2.ONE * 1.35
	_crash_tween = create_tween()
	_crash_tween.tween_property(_crash, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_crash_prompt()


func _crash_prompt() -> void:
	for c in _crash_key.get_children():
		c.queue_free()
	(_crash_key.get_parent() as Control).visible = _crash_again
	_crash_key.add_child(UiStyle.prompt(Keybinds.short("reset", pad_active), "Reset"))
	if get_parent().has_method("can_rewind") and get_parent().can_rewind():
		_crash_key.add_child(UiStyle.prompt(Keybinds.short("rewind", pad_active), "Hold to rewind"))


func _hint_alpha() -> float:
	return _controls.modulate.a if _controls.visible and settings["show_controls"] else 0.0


## The hints along the bottom: as wide as one row needs, on more rows when the window's too narrow.
func _fit_hints() -> void:
	var need := 24.0
	for c: Control in _hint_row.get_children():
		need += c.get_combined_minimum_size().x + 16.0
	var room := (get_viewport().get_visible_rect().size.x - EDGE * 2.0) / HudLayout.size_of("hints")
	if need > room:                     # (rows of about the same length, not one key left over)
		need = need / ceilf(need / room) + 90.0
	_controls.custom_minimum_size.x = minf(need, room)
	var tall := _controls.get_combined_minimum_size()
	_controls.offset_left = -tall.x * 0.5
	_controls.offset_right = tall.x * 0.5
	_controls.offset_bottom = -12.0
	_controls.offset_top = _controls.offset_bottom - tall.y


## True while the pause menu, its settings page or the main menu is up.
## Under PAUSED: the map, and your rider level (Progress).
func _pause_line() -> String:
	var lp := Progress.level_progress()
	return "%s  ·  Rider level %d  ·  %d / %d XP" % ["Home" if get_parent().has_method("at_home") and get_parent().at_home() else map_name, Progress.level(), lp.x, lp.y]


func is_menu_open() -> bool:
	return _input_ask != null or _tut_ask != null or _menu.visible or _settings_page.visible or _hud_editor != null or is_main_menu_open()


func is_main_menu_open() -> bool:
	return (_main != null and _main.visible) or _settings_from_main or _garage != null


## Title screen: pauses the world behind it and hides the ride HUD.
func show_main_menu(rollers_available := _rollers_available) -> void:
	_rollers_available = rollers_available
	_menu.hide()
	_settings_page.hide()
	get_tree().paused = true
	_main.map_name = map_name
	_main.open(rollers_available)
	_set_ride_hud(false)


## Esc / B on the main menu: closes settings if open over it, otherwise does nothing.
func main_menu_back() -> void:
	if _garage:
		_garage.back()
	elif _settings_from_main:
		_show_settings(false)
	elif _main and _main.visible:
		if not _main.back() and on_foot:
			_leave_main_menu()
			house_requested.emit()


## Main: leave the home screen for a ride started elsewhere (Join from Multiplayer / Friends).
func leave_main_menu() -> void:
	if is_main_menu_open():
		_leave_main_menu()


func _leave_main_menu() -> void:
	_main.hide()
	_menu.hide()
	_settings_page.hide()
	get_tree().paused = false
	_set_ride_hud(true)
	_save()


func _set_ride_hud(on: bool) -> void:
	on = on and not on_foot
	_gauges.visible = on
	_drop.visible = on and bool(settings["show_start"])
	_crash_box.modulate.a = 1.0 if on else 0.0
	_apply_visibility()
	if not on:
		_controls.hide()
		_telemetry_box.hide()


func _build_main_menu() -> void:
	_main = MainMenu.new()
	_main.map_name = map_name
	_main.hide()
	add_child(_main)
	move_child(_main, _menu.get_index())   # under the pause menu and settings
	_main.ride_pressed.connect(func() -> void:
		WeatherFx.wash()                   # the menu's background ride doesn't leave you muddy
		_leave_main_menu()
		ride_requested.emit(false))
	_main.tutorial_pressed.connect(func() -> void:
		WeatherFx.wash()
		_leave_main_menu()
		if tutorial:
			tutorial.open(""))
	_main.career_pressed.connect(func() -> void:
		WeatherFx.wash()
		_leave_main_menu()
		Career.begin()
		get_tree().reload_current_scene.call_deferred())
	_main.race_pressed.connect(func() -> void:
		WeatherFx.wash()
		_leave_main_menu()
		race_requested.emit(true))
	_main.community_pressed.connect(func() -> void: community_requested.emit("maps"))
	_main.multiplayer_pressed.connect(func() -> void: community_requested.emit("multiplayer"))
	_main.profile_pressed.connect(func() -> void: community_requested.emit("profile"))
	_main.settings_pressed.connect(func() -> void:
		_settings_from_main = true
		_main.hide()
		_show_settings(true))
	_main.quit_pressed.connect(func() -> void: get_tree().quit())
	_main.garage_pressed.connect(_open_garage)
	_main.house_pressed.connect(func() -> void:
		_leave_main_menu()
		house_requested.emit())
	_main.custom_map_pressed.connect(func(folder: String) -> void:
		WeatherFx.wash()
		_leave_main_menu()
		custom_map_requested.emit(folder))
	_main.urban_pressed.connect(func(city: String) -> void:
		WeatherFx.wash()
		_leave_main_menu()
		urban_requested.emit(city))


func _open_garage(mode := "", stage: Node3D = null) -> void:
	if _garage or bike == null:
		return
	_main.hide()
	_garage = Garage.new(bike)
	_garage.stage = stage
	_garage.stage_mode = mode
	add_child(_garage)
	_garage.closed.connect(func() -> void:
		look_changed.emit()
		_build_hints()      # (separate brakes add a key)
		AccountSync.poke()
		_garage.queue_free()
		_garage = null
		if _garage_from_house:
			_garage_from_house = false
			get_tree().paused = false
			house_requested.emit()
			return
		_main.open(_rollers_available)
		_main.focus_row("GARAGE"))
	_garage.tweaks_requested.connect(open_tweaks)


## The workbench ("shop") or the closet mirror ("closet") in the house: the Garage, there,
## and back to the house when it closes.
func open_garage_from_house(mode: String, stage: Node3D) -> void:
	if _garage or bike == null:
		return
	_garage_from_house = true
	_open_garage(mode, stage)


## The map board in the house: the main menu's map list.
func show_maps() -> void:
	_main._show_maps(true)


## In the story: Leave story (it's saved) is the way out. The house and other maps are another world, and going
## there from here left the story running round you.
func set_story(over: Callable) -> void:
	_story_over = over
	_layer_was = layer
	_set_avail(_house_button, false)
	_set_avail(_online_group, false)
	_set_avail(_leave_story, true)


## There is a house to go to (not in tests).
func has_house() -> void:
	_set_avail(_house_button, true)
	_main.show_house()


## Settings > Visuals > HUD > HUD editor: over the world, with a sample of every piece showing.
func _open_hud_editor() -> void:
	if _hud_editor:
		return
	var crash := [_crash.text, _crash_again]
	_settings_page.hide()
	HudLayout.editing = true
	_hud_editor = HudEditor.new(self)
	add_child(_hud_editor)
	_apply_visibility()
	show_crash("Hit the ground")
	get_tree().call_group("hud_preview", "layout_preview", true)
	_hud_editor.closed.connect(func() -> void:
		_hud_editor.queue_free()
		_hud_editor = null
		HudLayout.editing = false
		_np_fade = 0.0                 # (the sample song goes at once)
		get_tree().call_group("hud_preview", "layout_preview", false)
		show_crash(crash[0], crash[1])
		HudLayout.place_all()
		_apply_visibility()
		_save()
		_settings_page.show()
		_hud_edit_row.grab_focus())


## F3: the tweak menu, over the ride (the last of main's children, so it hears the D-pad first).
func toggle_tweaks() -> void:
	if tweaks:
		tweaks.close()
		return
	var m := get_parent()
	if bike == null or m.build.active or m.replay.active:
		return
	tweaks = TweakMenu.new(self, m)
	tweaks.closed.connect(func() -> void:
		tweaks.queue_free()
		tweaks = null
		_build_hints()               # (separate brakes add a key)
		AccountSync.poke())
	m.add_child(tweaks)


## The same from a menu (the pause menu, the Garage, the computer in the house): out on the ride, with it open.
func open_tweaks() -> void:
	if _garage:
		_garage_from_house = false       # (straight out, not back to the workbench)
		_garage.close()
	if is_main_menu_open():
		_main.ride_pressed.emit()
	elif on_foot:
		WeatherFx.wash()
		get_tree().paused = false
		ride_requested.emit(false)
	elif _menu.visible:
		toggle_menu()
	if not tweaks:
		toggle_tweaks.call_deferred()


## A number changed from outside its row (the row follows; settings_changed is the caller's to say).
func set_number(key: String, v: float) -> void:
	settings[key] = v
	_tweak_touched(key)
	if _w_sliders.has(key):
		var e: Array = _w_sliders[key]
		(e[0] as HSlider).set_value_no_signal(v)
		(e[1] as Label).text = (e[2] as Callable).call(v)


## The same for a pick from a list.
func pick_option(key: String, i: int) -> void:
	settings[key] = i
	if _gfx_options.has(key):
		(_gfx_options[key] as OptionButton).select(i)
	_tweak_touched(key)
	settings_changed.emit()


## Turn an on / off setting on or off from outside its row (the row follows).
func set_toggle(key: String, on: bool) -> void:
	if _toggles.has(key):
		(_toggles[key] as Button).button_pressed = on      # (says so itself)
	elif bool(settings[key]) != on:
		settings[key] = on
		_apply_visibility()
		settings_changed.emit()


## After Community closes: the profile button's name / friends line may have changed.
func refresh_profile() -> void:
	if _main:
		_main.update_profile()


## (Train isn't on the five-row pause menu: kept for main, which still reports it.)
func set_train_available(_available: bool) -> void:
	pass


## Back from the Train page: the pause menu again.
func refocus_train() -> void:
	if _menu.visible:
		_open_pause_page("")
		_first_button.grab_focus()


# ------------------------------------------------------------------ pause menu pages

var _pause_page_name := ""         # "" the main rows, "online" / "tutorial" a group's rows
var _online_group: Button           # pause > Online (Multiplayer, Community maps)
var tutorial: Tutorial              # main sets it
var _tut_group: Button
var _tut_go: Button
var _tut_skip: Button
var _tut_leave: Button
var _tut_rows: Array[Button] = []


## Whether a pause row can show at all (the map has a track, you're online ...).
func _set_avail(b: Button, on: bool) -> void:
	b.set_meta("avail", on)
	_refresh_pause_rows()


## Show the rows of one page: the main rows, or ONLINE's / TUTORIAL's (each ends with Back).
func _open_pause_page(page: String) -> void:
	var from := _pause_page_name
	_pause_page_name = page
	_refresh_pause_rows()
	if _pause_sub:
		_pause_sub.text = _pause_line()
		if page == "tutorial":
			_pause_sub.text = "Tutorial  ·  %d / %d done" % [Tutorial.done_count(), Tutorial.steps().size()]
		elif page == "online":
			_pause_sub.text = "Online"
	if page == "tutorial":
		_refresh_tutorial_rows()
	if page != "":
		for c in _pause_rows.get_children():
			if c is Button and c.visible:
				(c as Button).grab_focus()
				break
	elif from == "online":
		_online_group.grab_focus()
	elif from != "":
		_tut_group.grab_focus()


func _refresh_tutorial_rows() -> void:
	for i in _tut_rows.size():
		var ch: String = Tutorial.CHAPTERS[i][0]
		var n := 0
		var done := 0
		for st: Array in Tutorial.steps():
			if st[1] == ch:
				n += 1
				done += 1 if Tutorial.is_done(st[0]) else 0
		_set_row_text(_tut_rows[i], String(Tutorial.CHAPTERS[i][1]) + ("  ✓" if done == n else ("  ·  %d / %d" % [done, n] if done > 0 else "")))
	var on := tutorial != null and tutorial.active()
	_set_row_text(_tut_go, "Carry on" if on else ("Carry on from where you got to" if Tutorial.done_count() > 0 else "Start the tutorial"))
	_set_avail(_tut_skip, on)
	_set_avail(_tut_leave, Projects.on_tutorial())


func _refresh_pause_rows() -> void:
	if _pause_rows == null:
		return
	for c in _pause_rows.get_children():
		var b := c as Button
		if b == null:
			continue
		var avail := bool(b.get_meta("avail", true))
		if b == _now_button:
			avail = avail and bool(settings["pocket_pause"])
		b.visible = avail and String(b.get_meta("page", "")) == _pause_page_name


func set_replay_available(available: bool) -> void:
	_watch_replay.disabled = not available


func set_roller_route(available: bool, selected: bool) -> void:
	_rollers_available = available            # (the start wheel has the roller line)


## Main: whether this map has a track, whether race mode is on, and whether it has a leaderboard.
func set_race(available: bool, active: bool, ranked: bool) -> void:
	_race_available = available
	_race_active = active
	_race_ranked = ranked
	_main.set_race(available, ranked)


func focus_replay() -> void:
	_watch_replay.grab_focus()


func update_run(delta: float) -> void:
	if bike.is_crashed:
		return
	_run_time += delta
	_top_speed = maxf(_top_speed, bike.speed * 3.6)
	_distance += bike.speed * delta
	_longest_air = maxf(_longest_air, bike.air_time)


func reset_run() -> void:
	_run_time = 0.0
	_top_speed = 0.0
	_distance = 0.0
	_longest_air = 0.0
	_controls_t = 0.0


func toggle_menu() -> void:
	if _settings_page.visible:
		_show_settings(false)
		return
	if _menu.visible and _now_page.visible:
		_show_now(false)
		return
	if is_main_menu_open():
		_leave_main_menu()
		return
	_menu.visible = not _menu.visible
	get_tree().paused = _menu.visible
	if _story_over.is_valid():         # (over the story's black and its panels: or it's open and you can't see it)
		layer = 90 if _menu.visible else _layer_was
	if _menu.visible:
		# the tutorial's own rows only on its course (or in it): the main menu has it otherwise
		var on_tut := Projects.on_tutorial() or (tutorial != null and tutorial.active())
		_trail_map_button.set_meta("avail", not on_tut)
		_tweak_row.set_meta("avail", not get_parent().build.active)      # (nothing to ride in the Workshop)
		_house_button.set_meta("label", "To the trails" if home_ride else "House")
		_set_avail(_tut_group, on_tut)
		for st: Array[Label] in [_stats, _stats_full]:
			st[0].text = "%d:%02d" % [floori(_run_time / 60.0), int(_run_time) % 60]
			st[1].text = "%.0f" % _top_speed
			st[2].text = "%.0f m" % _distance if _distance < 1000.0 else "%.1f km" % (_distance / 1000.0)
			st[3].text = "%.1f s" % _longest_air
		_pause_map.text = map_name.to_upper()
		_pause_page_name = ""
		_pause_sub.text = _pause_line()
		_apply_pause_style()
		_show_settings(false)
		_now_page.hide()
		_pause_page.show()
		_update_screen(0.0)
		_pause_list_scroll.set_deferred("scroll_vertical", 0)
		_first_button.grab_focus()
	else:
		_save()
		_controls_t = 0.0


func _show_settings(open: bool) -> void:
	if not open and _settings_from_main:
		_settings_from_main = false
		_settings_page.hide()
		_save()
		_main.open(_rollers_available)
		return
	_settings_page.visible = open
	_menu.visible = not open
	if open:
		_refresh_binds()
		if bike and _swap_option:
			_swap_option.select(maxi(bike.model, 0))
		# controller: start on the category last opened
		_pick_category(_cat)
		_cat_rows[_cat].grab_focus()
	else:
		_settings_button.grab_focus()


## The top-left control a controller can select under node (reading order).
static func _first_focusable(node: Node) -> Control:
	var best: Control = null
	for c in node.find_children("*", "Control", true, false):
		var cc := c as Control
		if cc.focus_mode != Control.FOCUS_ALL or not cc.is_visible_in_tree():
			continue
		var r := cc.get_global_rect()
		if best == null or r.position.x < best.get_global_rect().position.x - 40.0 \
				or (absf(r.position.x - best.get_global_rect().position.x) <= 40.0 and r.position.y < best.get_global_rect().position.y):
			best = cc
	return best


## After a full-screen panel closes (Community…): give the controller something selected again.
func refocus() -> void:
	if is_main_menu_open():
		_main.refocus()
	elif is_menu_open() and _first_button:
		if _pause_page_name == "":
			_first_button.grab_focus()
		else:                        # back from Community on the Online page: its first row
			for c in _pause_rows.get_children():
				if c is Button and c.visible:
					(c as Button).grab_focus()
					break


func _build_menu() -> void:
	# The pause menu, full screen: by default in the main menu's style (PAUSED top left, this
	# run's numbers, the actions as text rows); Settings > Misc can make it a pocket music player
	# held up over the world (pocket_player.gd). The same row buttons move between the two.
	_menu = PanelContainer.new()
	_menu.theme = UiStyle.theme()
	_menu.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_menu)
	_build_pause_full()
	_pocket_wrap = CenterContainer.new()
	_pocket_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(_pocket_wrap)

	# ---- pocket player: a status bar, this run's numbers and the menu list on its screen,
	# the click wheel below
	_player = PocketPlayer.new()
	_pocket_wrap.add_child(_player)
	_player.scrolled.connect(_wheel_scroll)
	_player.select_pressed.connect(_wheel_select)
	_player.menu_pressed.connect(func() -> void:
		if _now_page.visible:
			_show_now(false)
		else:
			toggle_menu())
	_player.play_pressed.connect(_music_play_pause)
	_player.prev_pressed.connect(_music_skip.bind(-1))
	_player.next_pressed.connect(_music_skip.bind(1))
	var scr := VBoxContainer.new()
	scr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scr.add_theme_constant_override("separation", 0)
	scr.mouse_filter = Control.MOUSE_FILTER_PASS
	_player.screen.add_child(scr)
	scr.add_child(_status_bar())

	_pause_page = VBoxContainer.new()
	_pause_page.add_theme_constant_override("separation", 0)
	_pause_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pause_page.mouse_filter = Control.MOUSE_FILTER_PASS
	scr.add_child(_pause_page)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 0)
	for name: String in ["Time", "Top km/h", "Distance", "Air"]:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", -4)
		var v := _ink_label("-", 18, 1.0)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(v)
		var cap := _ink_label(name.to_upper(), 10, 0.5)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(cap)
		stats.add_child(cell)
		_stats.append(v)
	var stats_box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_width_bottom = 1
	sb.border_color = Color(UiStyle.INK_ON_CREAM, 0.15)
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	stats_box.add_theme_stylebox_override("panel", sb)
	stats_box.add_child(stats)
	_pause_page.add_child(stats_box)
	_pause_list_scroll = ScrollContainer.new()
	_pause_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pause_list_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_pause_list_scroll.follow_focus = true
	_pause_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pause_list_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_pause_page.add_child(_pause_list_scroll)
	_pause_rows = VBoxContainer.new()
	var list := _pause_rows
	list.add_theme_constant_override("separation", 0)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.mouse_filter = Control.MOUSE_FILTER_PASS
	_pause_list_scroll.add_child(list)
	# Kept short (user 2026-12-20). Everything else has a home already: Restart is {reset}, the
	# roller line is on the start wheel, the house computer has the Trail Builder and the Garage,
	# and Esc in the house is the main menu (Race, maps, Quit). Online opens its own rows
	# (Multiplayer, Community maps), as on the main menu. On the tutorial's course Tutorial takes
	# Trail map's place (skip, pick a step, leave).
	_first_button = _menu_button(list, "Ride", toggle_menu)
	_house_button = _menu_button(list, "House", func() -> void:
		toggle_menu()
		if home_ride:
			ride_requested.emit(false)
		else:
			house_requested.emit())
	_set_avail(_house_button, false)
	_tweak_row = _menu_button(list, "Tweak menu", open_tweaks)
	_leave_story = _menu_button(list, "Leave story", func() -> void:
		if _story_over.is_valid():
			_story_over.call())
	_set_avail(_leave_story, false)
	_online_group = _menu_button(list, "Online", _open_pause_page.bind("online"))
	_settings_button = _menu_button(list, "Settings", _show_settings.bind(true))
	_watch_replay = _menu_button(list, "Replay editor", func() -> void: replay_requested.emit())
	_watch_replay.disabled = true
	_trail_map_button = _menu_button(list, "Trail map", func() -> void: trail_map_requested.emit())
	_tut_group = _menu_button(list, "Tutorial", _open_pause_page.bind("tutorial"))
	_set_avail(_tut_group, false)
	_now_button = _menu_button(list, "Now playing", _show_now.bind(true))    # (pocket player only)
	# ONLINE's rows: the same as the main menu's
	_menu_button(list, "Multiplayer", func() -> void: community_requested.emit("multiplayer"), "online")
	_menu_button(list, "Community maps", func() -> void: community_requested.emit("maps"), "online")
	_menu_button(list, "Back", _open_pause_page.bind(""), "online")
	# TUTORIAL's rows: carry on, skip this step, each chapter (✓ when done), leave the course
	_tut_go = _menu_button(list, "Start the tutorial", func() -> void:
		toggle_menu()
		if tutorial and not tutorial.active():
			tutorial.open(""), "tutorial")
	_tut_skip = _menu_button(list, "Skip this step", func() -> void:
		toggle_menu()
		if tutorial:
			tutorial.skip(), "tutorial")
	_set_avail(_tut_skip, false)
	for i in Tutorial.CHAPTERS.size():
		var ch: String = Tutorial.CHAPTERS[i][0]
		var row := _menu_button(list, Tutorial.CHAPTERS[i][1], func() -> void:
			toggle_menu()
			if tutorial:
				tutorial.open(Tutorial.chapter_start(ch)), "tutorial")
		_tut_rows.append(row)
	_tut_leave = _menu_button(list, "Leave the tutorial course", func() -> void:
		toggle_menu()
		if tutorial:
			tutorial.leave(), "tutorial")
	_set_avail(_tut_leave, false)
	_menu_button(list, "Back", _open_pause_page.bind(""), "tutorial")
	_refresh_pause_rows()
	_build_now_page(scr)
	UiStyle.add_pointer(_menu)
	_build_settings()
	_apply_pause_style()
	_menu.hide()


## A list row on the player's screen: dark text, a red bar across when selected, › on the right.
func _menu_button(parent: Control, text: String, cb: Callable, page := "") -> Button:
	var b := Button.new()
	b.set_meta("label", text)
	b.set_meta("page", page)
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 34
	b.mouse_filter = Control.MOUSE_FILTER_PASS      # the mouse wheel reaches the player
	b.add_theme_font_override("font", UiStyle.bold_font())
	b.add_theme_font_size_override("font_size", 21)
	b.add_theme_color_override("font_color", UiStyle.INK_ON_CREAM)
	for k in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(UiStyle.INK_ON_CREAM, 0.32))
	var plain := StyleBoxEmpty.new()
	plain.content_margin_left = 12
	var lit := StyleBoxFlat.new()
	lit.bg_color = UiStyle.ACCENT
	lit.content_margin_left = 12
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, plain)
	for st in ["hover", "focus", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, lit)
	var arrow := _ink_label("›", 24, 0.45)
	arrow.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	arrow.offset_left = -24
	arrow.offset_top = -3
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_child(arrow)
	b.set_meta("arrow", arrow)
	b.focus_entered.connect(func() -> void: arrow.add_theme_color_override("font_color", Color.WHITE))
	b.focus_exited.connect(func() -> void: arrow.add_theme_color_override("font_color", Color(UiStyle.INK_ON_CREAM, 0.45)))
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			b.grab_focus())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _ink_label(text: String, size_px: int, alpha: float) -> Label:
	var l := UiStyle.label(text, size_px, Color(UiStyle.INK_ON_CREAM, alpha))
	l.add_theme_font_override("font", UiStyle.bold_font())
	return l


# ------------------------------------------------------------------ main-menu-style pause screen

var _pause_full: Control
var _pause_sub: Label
var _stats_full: Array[Label] = []
var _full_rows: ScrollContainer
var _pause_rows: VBoxContainer
var _pocket_wrap: CenterContainer
var _misc_row: Button
var _bunny_toggle: Button      # Settings > Misc > Bunny: its row only shows once the bunny's found
var _swap_option: OptionButton
var _misc_clicks := 0
var _settings_title: Label


func _build_pause_full() -> void:
	_pause_full = Control.new()
	_pause_full.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(_pause_full)
	var g := Gradient.new()
	g.set_color(0, Color(0.04, 0.03, 0.02, 0.82))
	g.set_color(1, Color(0.04, 0.03, 0.02, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(1, 0)
	var bg := TextureRect.new()
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	bg.offset_right = 900
	_pause_full.add_child(bg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.anchor_bottom = 1.0
	col.offset_left = 72
	col.offset_top = 60
	col.offset_right = 72 + 520
	col.offset_bottom = -24
	_pause_full.add_child(col)
	var title := UiStyle.shadow(UiStyle.heading("PAUSED", 88, UiStyle.TEXT))
	title.add_theme_constant_override("line_spacing", -18)
	col.add_child(title)
	_pause_sub = UiStyle.shadow(UiStyle.label(map_name, 18, UiStyle.DIM))
	col.add_child(_pause_sub)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 34)
	for name: String in ["Time", "Top km/h", "Distance", "Longest air"]:
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", -6)
		var v := UiStyle.shadow(UiStyle.slanted("-", 34, Color.WHITE))
		cell.add_child(v)
		var cap := UiStyle.shadow(UiStyle.caption(name.to_upper(), 14))
		cell.add_child(cap)
		stats.add_child(cell)
		_stats_full.append(v)
	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_top", 14)
	sm.add_theme_constant_override("margin_bottom", 12)
	sm.add_theme_constant_override("margin_left", 2)
	sm.add_child(stats)
	col.add_child(sm)
	_full_rows = ScrollContainer.new()
	_full_rows.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_full_rows.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_full_rows.follow_focus = true
	_full_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_full_rows)


## Puts the pause rows in the chosen menu (main-menu style or the pocket player) and styles them.
func _apply_pause_style() -> void:
	if _pause_rows == null:
		return
	var pocket := bool(settings["pocket_pause"])
	_pocket_wrap.visible = pocket
	_pause_full.visible = not pocket
	var target: Control = _pause_list_scroll if pocket else _full_rows
	if _pause_rows.get_parent() != target:
		var had := _pause_rows.get_viewport().gui_get_focus_owner() if _pause_rows.is_inside_tree() else null
		_pause_rows.reparent(target, false)
		if had and is_instance_valid(had) and had.is_visible_in_tree():
			had.grab_focus()
	_pause_rows.add_theme_constant_override("separation", 0)
	for c in _pause_rows.get_children():
		var b := c as Button
		if b:
			_style_pause_row(b, pocket)
	_refresh_pause_rows()
	if not pocket and _now_page.visible:
		_now_page.hide()
		_pause_page.show()


func _set_row_text(b: Button, t: String) -> void:
	b.set_meta("label", t)
	b.text = t if bool(settings["pocket_pause"]) else t.to_upper()


func _style_pause_row(b: Button, pocket: bool) -> void:
	_set_row_text(b, String(b.get_meta("label", b.text)))
	(b.get_meta("arrow") as Control).visible = pocket
	if pocket:
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_FILL
		b.add_theme_font_override("font", UiStyle.bold_font())
		b.add_theme_font_size_override("font_size", 21)
		for k in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(k, Color.WHITE)
		b.add_theme_color_override("font_color", UiStyle.INK_ON_CREAM)
		b.add_theme_color_override("font_disabled_color", Color(UiStyle.INK_ON_CREAM, 0.32))
		b.remove_theme_color_override("font_shadow_color")
		var plain := StyleBoxEmpty.new()
		plain.content_margin_left = 12
		var lit := StyleBoxFlat.new()
		lit.bg_color = UiStyle.ACCENT
		lit.content_margin_left = 12
		for st in ["normal", "disabled"]:
			b.add_theme_stylebox_override(st, plain)
		for st in ["hover", "focus", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(st, lit)
	else:
		# the main menu's rows: dim capitals, a red sticker when selected
		var quiet: bool = b.get_meta("label") in ["Main menu", "Quit", "Back"]
		b.custom_minimum_size = Vector2(380, 38)          # (the whole list fits a 768 px screen)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		UiStyle.menu_row(b, 29, Color(UiStyle.TEXT, 0.5 if quiet else 0.78))
		b.add_theme_color_override("font_disabled_color", Color(UiStyle.TEXT, 0.28))


# ------------------------------------------------------------------ the player's screen

var _player: PocketPlayer
var _pause_list_scroll: ScrollContainer
var _now_button: Button
var _now_page: VBoxContainer
var _clock: Label
var _now_time: Label
var _now_left: Label
var _now_bar: ProgressBar
var _now_vol: ProgressBar
var _now_state: Label
var _now_title: Label
var _now_artist: Label
var _now_hint: Label
var _vol_shown := 0.0           # seconds the volume bar stays up after a turn of the wheel


class Battery extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(26, 12)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var ink := Color(UiStyle.INK_ON_CREAM, 0.8)
		draw_rect(Rect2(0, 1, 22, 11), ink, false, 1.5)
		draw_rect(Rect2(22, 4, 2.5, 5), ink)
		draw_rect(Rect2(2.5, 3.5, 15, 6), Color(UiStyle.MOSS.darkened(0.25)))


## Time on the left, the map in the middle, a battery on the right (like a player's top bar).
func _status_bar() -> Control:
	var bar := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#e3dbcd")
	st.border_width_bottom = 1
	st.border_color = Color(UiStyle.INK_ON_CREAM, 0.25)
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 2
	st.content_margin_bottom = 2
	st.corner_radius_top_left = 4
	st.corner_radius_top_right = 4
	bar.add_theme_stylebox_override("panel", st)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	bar.add_child(h)
	_clock = _ink_label("", 14, 0.85)
	_clock.custom_minimum_size.x = 60
	h.add_child(_clock)
	_pause_map = _ink_label(map_name.to_upper(), 14, 0.85)
	_pause_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_map.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(_pause_map)
	var right := HBoxContainer.new()
	right.custom_minimum_size.x = 60
	right.alignment = BoxContainer.ALIGNMENT_END
	var bat := Battery.new()
	bat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right.add_child(bat)
	h.add_child(right)
	return bar


## "Now playing": the background music (main.gd's music player): title, a progress bar with the
## time gone and left; turning the wheel shows the volume (Settings > Sound > Music).
func _build_now_page(scr: Control) -> void:
	_now_page = VBoxContainer.new()
	_now_page.add_theme_constant_override("separation", 6)
	_now_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_now_page.hide()
	scr.add_child(_now_page)
	var head := _ink_label("Now Playing", 15, 0.7)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_now_page.add_child(head)
	var m := MarginContainer.new()
	for side in ["margin_left", "margin_right"]:
		m.add_theme_constant_override(side, 14)
	_now_page.add_child(m)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	m.add_child(row)
	# cover: a red square with the wordmark
	var art := PanelContainer.new()
	var ast := StyleBoxFlat.new()
	ast.bg_color = UiStyle.ACCENT
	ast.set_corner_radius_all(3)
	ast.shadow_color = Color(0, 0, 0, 0.25)
	ast.shadow_size = 4
	art.add_theme_stylebox_override("panel", ast)
	art.custom_minimum_size = Vector2(104, 104)
	var word := UiStyle.heading("LOAM", 34, UiStyle.CREAM)
	word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	word.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	art.add_child(word)
	row.add_child(art)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 0)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	_now_title = _ink_label("Background music", 21, 1.0)
	_now_title.clip_text = true
	_now_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(_now_title)
	_now_artist = _ink_label("Loam", 17, 0.6)
	_now_artist.clip_text = true
	_now_artist.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(_now_artist)
	_now_state = _ink_label("", 14, 0.5)
	info.add_child(_now_state)
	var gap := Control.new()
	gap.custom_minimum_size.y = 14
	_now_page.add_child(gap)
	var bars := MarginContainer.new()
	for side in ["margin_left", "margin_right"]:
		bars.add_theme_constant_override(side, 18)
	_now_page.add_child(bars)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 2)
	bars.add_child(bv)
	_now_bar = _thin_bar(Color(UiStyle.INK_ON_CREAM, 0.75))
	_now_vol = _thin_bar(UiStyle.ACCENT)
	_now_vol.hide()
	bv.add_child(_now_bar)
	bv.add_child(_now_vol)
	var times := HBoxContainer.new()
	_now_time = _ink_label("0:00", 13, 0.6)
	_now_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	times.add_child(_now_time)
	_now_left = _ink_label("-0:00", 13, 0.6)
	times.add_child(_now_left)
	bv.add_child(times)
	_now_hint = _ink_label("Turn the wheel for volume", 12, 0.4)
	_now_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_now_page.add_child(_now_hint)


func _thin_bar(fill: Color) -> ProgressBar:
	var p := ProgressBar.new()
	p.show_percentage = false
	p.custom_minimum_size.y = 9
	p.max_value = 1.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(UiStyle.INK_ON_CREAM, 0.12)
	bg.set_corner_radius_all(2)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(2)
	p.add_theme_stylebox_override("background", bg)
	p.add_theme_stylebox_override("fill", fg)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _show_now(open: bool) -> void:
	_now_page.visible = open
	_pause_page.visible = not open
	_vol_shown = 0.0
	if open:
		_now_button.release_focus()
		_update_screen(0.0)
	else:
		_now_button.grab_focus()


# ------------------------------------------------------------------ now playing card (top left)

var _np: PanelContainer
var _np_art: TextureRect
var _np_title: Label
var _np_artist: Label
var _np_bar: ProgressBar
var _lyrics := preload("res://scripts/lyric_overlay.gd").new()
var _np_fade := 0.0
var _spotify_show: Callable
var _spotify_t := 0.0


## What's playing on your music app or Spotify, small in the top-left corner while you ride
## (Settings > Sound > Now playing on screen). The pause menu's player shows it big.
func _build_np_card() -> void:
	_np = PanelContainer.new()
	var st := UiStyle.glass(8.0, 8.0)
	st.content_margin_right = 12
	_np.add_theme_stylebox_override("panel", st)
	_np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_np.position = Vector2(16, 16)
	_np.modulate.a = 0.0
	_np.visible = false
	HudLayout.make("music", self).add_child(_np)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_np.add_child(row)
	_np_art = TextureRect.new()
	_np_art.custom_minimum_size = Vector2(48, 48)
	_np_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_np_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	row.add_child(_np_art)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.custom_minimum_size.x = 190
	row.add_child(col)
	_np_title = UiStyle.caption("", 19, Color.WHITE)
	_np_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_np_title.custom_minimum_size.x = 190
	col.add_child(_np_title)
	_np_artist = UiStyle.caption("", 14)
	_np_artist.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_np_artist.custom_minimum_size.x = 190
	col.add_child(_np_artist)
	_np_bar = ProgressBar.new()
	_np_bar.show_percentage = false
	_np_bar.custom_minimum_size = Vector2(190, 3)
	_np_bar.max_value = 1.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.18)
	var fg := StyleBoxFlat.new()
	fg.bg_color = UiStyle.ACCENT
	_np_bar.add_theme_stylebox_override("background", bg)
	_np_bar.add_theme_stylebox_override("fill", fg)
	col.add_child(_np_bar)


func _update_np_card(delta: float) -> void:
	if _np == null:
		return
	var media := _media()
	var d := media.info() if media else {}
	var lyrics_on := bool(settings.get("lyrics_on_screen", false))
	_lyrics.tick(lyrics_on, d, media.position() if lyrics_on and media else 0.0, not is_menu_open())
	var has_song := str(d.get("title", "")) != ""
	if HudLayout.editing:
		if not has_song:
			d = {"title": "Song name", "artist": "Artist"}
			has_song = true
		_np_fade = 1.0
	var want := HudLayout.editing or bool(settings.get("np_card", true)) and has_song and not is_menu_open()
	_np_fade = move_toward(_np_fade, 1.0 if want else 0.0, delta * 4.0)
	_np.modulate.a = _np_fade
	_np.visible = _np_fade > 0.0
	if not _np.visible or not has_song:
		return
	_np_title.text = str(d["title"])
	var artist := str(d.get("artist", ""))
	_np_artist.text = artist if d.get("playing", true) else ("Paused · " + artist if artist != "" else "Paused")
	if lyrics_on and d.get("playing", false) and not _lyrics.status().is_empty():
		_np_artist.text += " · " + _lyrics.status()
	var sp := media.spotify if media and media._use_spotify() else null
	_np_art.texture = sp.art if sp else null
	_np_art.visible = _np_art.texture != null
	var length: float = d.get("length", 0.0)
	_np_bar.visible = length > 0.0
	_np_bar.value = media.position() / maxf(length, 0.01) if media else 0.0
	# under the telemetry box when that's showing
	var y := 16.0
	if _telemetry_box.visible:
		y = _telemetry_box.position.y + _telemetry_box.size.y + 8.0
	_np.position = Vector2(16, y)


## The player's own music app, when Settings > Sound > Use my music app is on; else null.
func _media() -> MediaControl:
	var m := get_tree().current_scene
	var mc: MediaControl = m.get("media") as MediaControl if m else null
	return mc if mc and mc.live() else null


func _music() -> AudioStreamPlayer:
	var m := get_tree().current_scene
	return m.get("music") as AudioStreamPlayer if m else null


## Clock, and on Now playing the song position and the volume bar.
func _update_screen(delta: float) -> void:
	var t := Time.get_time_dict_from_system()
	_clock.text = "%d:%02d" % [int(t["hour"]), int(t["minute"])]
	if not _now_page.visible:
		return
	var media := _media()
	if media:
		_update_media_screen(media)
		return
	var scene := get_tree().current_scene
	var index: int = scene.music_index
	var track: Dictionary = scene.MUSIC_TRACKS[index]
	_now_title.text = track.title
	_now_artist.text = track.artist
	_now_hint.text = "Turn the wheel for volume"
	var mu := _music()
	var held: bool = scene.music_hold
	_now_state.text = "Paused" if held else "%d of %d" % [index + 1, scene.MUSIC_TRACKS.size()]
	if mu and mu.stream:
		var length := maxf(mu.stream.get_length(), 0.01)
		var pos := mu.get_playback_position()
		_now_bar.value = pos / length
		_now_time.text = "%d:%02d" % [int(pos) / 60, int(pos) % 60]
		var left := length - pos
		_now_left.text = "-%d:%02d" % [int(left) / 60, int(left) % 60]
	_vol_shown -= delta
	_now_vol.visible = _vol_shown > 0.0
	_now_bar.visible = not _now_vol.visible
	_now_vol.value = float(settings["music_volume"])


## Now playing with the player's own music app: its song, artist, app and where the song is.
func _update_media_screen(media: MediaControl) -> void:
	var d := media.info()
	var has_song := str(d.get("title", "")) != ""
	_now_title.text = str(d["title"]) if has_song else "Nothing playing"
	_now_artist.text = str(d.get("artist", "")) if has_song else "Start a song in your music app"
	if has_song:
		_now_state.text = ("Playing" if d.get("playing", false) else "Paused") + \
				(" · " + str(d["app"]) if str(d.get("app", "")) != "" else "")
	else:
		_now_state.text = str(d.get("error", ""))
	var length: float = d.get("length", 0.0)
	var pos := media.position()
	_now_bar.visible = has_song and length > 0.0
	_now_vol.visible = false
	_now_bar.value = pos / maxf(length, 0.01)
	_now_time.text = "%d:%02d" % [int(pos) / 60, int(pos) % 60] if has_song and length > 0.0 else ""
	var left := maxf(length - pos, 0.0)
	_now_left.text = "-%d:%02d" % [int(left) / 60, int(left) % 60] if has_song and length > 0.0 else ""
	_now_hint.text = "Volume: in your music app"


## Ring turned (or mouse wheel): moves the selection down / up the list; on Now playing it's
## the music volume (the game's own music; your music app keeps its own).
func _wheel_scroll(step: int) -> void:
	if _now_page.visible and _media():
		return
	if _now_page.visible:
		settings["music_volume"] = clampf(float(settings["music_volume"]) + step * 0.05, 0.0, 1.0)
		if _w_sliders.has("music_volume"):
			var e: Array = _w_sliders["music_volume"]
			(e[0] as HSlider).set_value_no_signal(settings["music_volume"])
			(e[1] as Label).text = (e[2] as Callable).call(float(settings["music_volume"]))
		_vol_shown = 1.6
		_update_screen(0.0)
		settings_changed.emit()
		return
	var rows: Array[Button] = []
	for c in (_pause_list_scroll.get_child(0) as Node).get_children():
		var b := c as Button
		if b and b.visible and not b.disabled:
			rows.append(b)
	if rows.is_empty():
		return
	var f := get_viewport().gui_get_focus_owner() as Button
	var i := rows.find(f)
	i = 0 if i < 0 else clampi(i + step, 0, rows.size() - 1)
	rows[i].grab_focus()


func _wheel_select() -> void:
	if _now_page.visible:
		_music_play_pause()
		return
	var f := get_viewport().gui_get_focus_owner() as Button
	if f and not f.disabled and f.is_visible_in_tree():
		f.pressed.emit()


func _music_play_pause() -> void:
	var media := _media()
	if media:
		media.play_pause()
		_update_screen(0.0)
		return
	var m := get_tree().current_scene
	if m and "music_hold" in m:
		m.set("music_hold", not bool(m.get("music_hold")))
	_update_screen(0.0)


## The wheel and shortcuts share the active music source.
func _music_skip(dir: int) -> void:
	var media := _media()
	if media:
		if dir > 0:
			media.next()
		else:
			media.previous()
		_update_screen(0.0)
		return
	if _music():
		get_tree().current_scene.change_track(dir)
	_update_screen(0.0)


# ------------------------------------------------------------------ settings page
# Full screen in the main menu's style: SETTINGS top left, the categories under it as plain text
# rows, and the picked category's settings to the right, one row each (name left, value right).
# The selected row lights up with the red bar; a hint line under the list explains it.

const SET_ROW_H := 46.0
const SET_VALUE_W := 300.0
const SET_LEFT := 500.0

var _cat_rows: Array[Button] = []        # the groups down the left
var _cat_pages: Array[VBoxContainer] = []  # every tab's page, in build order
var _cat := 0
## per group: {"pages": [VBoxContainer], "names": [String], "subs": [String], "tab": int}
var _groups: Array[Dictionary] = []
var _tab_bar: HBoxContainer          # the open group's tabs, along the top of the settings list
var _tab_buttons: Array[Button] = []
var _list_top := 0.0
const TAB_BAR_H := 52.0
var _cat_sub: Label
var _set_scroll: ScrollContainer
var _set_hint: Label


func _build_settings() -> void:
	_settings_page = Control.new()
	_settings_page.theme = UiStyle.theme()
	_settings_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_page.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_page.hide()
	add_child(_settings_page)
	# the main menu's dark gradient, carried further right so the settings read over the world
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.72, 1.0])
	g.colors = PackedColorArray([Color(0.04, 0.03, 0.02, 0.88), Color(0.04, 0.03, 0.02, 0.78),
		Color(0.04, 0.03, 0.02, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var bg := TextureRect.new()
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	bg.offset_right = 1700
	_settings_page.add_child(bg)

	var col := VBoxContainer.new()
	col.position = Vector2(72, 72)
	col.add_theme_constant_override("separation", 0)
	_settings_page.add_child(col)
	var title := UiStyle.heading("SETTINGS", 88, UiStyle.TEXT)
	title.add_theme_constant_override("line_spacing", -18)
	UiStyle.shadow(title)
	# the hidden Misc tab: click the title five times (only on the letters themselves: the label is
	# only as wide as the word, and clicks above / below the capitals don't count), or on a
	# controller: up from the top row onto the title, then A five times
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	title.focus_mode = Control.FOCUS_ALL
	title.focus_entered.connect(func() -> void: title.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT))
	title.focus_exited.connect(func() -> void: title.remove_theme_color_override("font_color"))
	title.gui_input.connect(func(e: InputEvent) -> void:
		if _misc_row.visible:
			return
		var mb := e as InputEventMouseButton
		if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			title.release_focus.call_deferred()     # (a click shouldn't leave it lit up)
			if _on_title_letters(title, mb.position):
				_misc_click()
		elif title.has_focus() and e.is_action_pressed("ui_accept") and not e.is_echo():
			title.accept_event()
			_misc_click())
	_settings_title = title
	col.add_child(title)
	_cat_sub = UiStyle.shadow(UiStyle.label("", 18, UiStyle.DIM))
	col.add_child(_cat_sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 40)
	col.add_child(gap)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 2)
	col.add_child(list)

	_set_scroll = ScrollContainer.new()
	_set_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_set_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_set_scroll.follow_focus = true
	_set_scroll.anchor_bottom = 1.0
	_set_scroll.offset_left = SET_LEFT
	_set_scroll.offset_right = SET_LEFT + 640.0
	_set_scroll.offset_bottom = -176.0      # (six rows at 768 px: a tab plus its More options row)
	_settings_page.add_child(_set_scroll)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_scroll.add_child(pages)
	# the tabs start level with the first group row; the list sits under them
	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override("separation", 0)
	_tab_bar.offset_left = SET_LEFT
	_tab_bar.offset_right = SET_LEFT + 640.0
	_settings_page.add_child(_tab_bar)
	list.item_rect_changed.connect(func() -> void:
		_list_top = list.global_position.y - 2.0
		_tab_bar.offset_top = _list_top
		_tab_bar.offset_bottom = _list_top + TAB_BAR_H - 12.0
		_place_list())
	_set_hint = UiStyle.shadow(UiStyle.label("", 17, UiStyle.DIM))
	_set_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_set_hint.anchor_top = 1.0
	_set_hint.anchor_bottom = 1.0
	_set_hint.offset_left = SET_LEFT + 18.0
	_set_hint.offset_right = SET_LEFT + 640.0
	_set_hint.offset_top = -164.0
	_set_hint.offset_bottom = -24.0
	_set_hint.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_set_hint.clip_text = true
	_settings_page.add_child(_set_hint)

	# Groups and tabs. Names stay short; the explanation for the selected row shows at the bottom.
	var gi := _group(list, "RIDING")
	var p := _tab(pages, gi, "Handling", "How the bike rides")
	var tw: Array = TWEAKS.map(func(t: Dictionary) -> String: return t["name"])
	tw.append("Custom")
	settings["ride_tweaks"] = _match_tweaks()
	_tweak_option = _option(p, "Riding preset", "ride_tweaks", tw, _apply_tweaks)
	for t in TWEAKS.size():
		_tweak_option.get_popup().set_item_tooltip(t, TWEAKS[t]["desc"])
	# its explanation: what the picked preset does (connected after the row's own, so it wins)
	_tweak_option.focus_entered.connect(_preset_hint)
	_tweak_option.item_selected.connect(func(_i: int) -> void: _preset_hint())
	_slider(p, "Steering speed", "steer_sens", 0.4, 1.6, 0.05, false, _times)
	_option(p, "Suspension", "susp_preset", Bike.SUSP_PRESETS.map(func(sp: Dictionary) -> String: return sp["name"]),
		func(_i: int) -> void: pass,
		"Trail is the default. Original is softer, Stiff has the least sag and Firm is the old default. Rollers helps both Downhill bikes and Freeride 29 follow small bumps and dips. Dirt Jumper and MX use Trail for this preset. The tweak menu's sliders still adjust each.")
	_toggle(p, "Manual clutch", "manual_clutch",
		"Petrol bikes only. Hold {clutch|F} to rev, release to launch. Pull it in before stopping. Hold to restart after a stall. On a pad the default replaces D-pad right chat while riding a petrol bike.",
		func() -> void: _build_hints())
	_toggle(p, "MX brake taps and scrubs", "mx_air_control",
		"Motorbikes only. Tap the rear brake in the air to dip the nose. Hold tuck and lean into a whip over a jump to stay lower. More lean gives a deeper scrub.")
	_toggle(p, "Manual gears", "manual_gears",
		"Motorbikes with gears: change up with {gear_up|X} and down with {gear_down|Z}, in the air too. Shifts work without pulling the clutch. Off: the rider changes gear.",
		func() -> void: _build_hints())
	var more := _more(p)
	_toggle(more, "Classic steering", "legacy_turning", "The steadier handling from before December 11.")
	_toggle(more, "Low air spin control", "low_air_spin_control",
		"On keeps your lean over bumps and prevents a held turn from starting a spin. Off lets a firm sideways input start a spin at takeoff.")
	_toggle(more, "Lean pumping", "lean_pump",
		"Pump like on a real pump track: lean forward to press the front wheel into the back of a roller, then lean back to press the rear as it goes over. Pressing into the face slows you down, and each push lasts as long as your arms and legs reach. A short lean only pumps; hold it to manual. Tuck doesn't pump while this is on.")
	_toggle(more, "Weight shift", "weight_shift",
		"On the ground, move your weight forward / back: left stick up / down on a controller, {key:lean_forward|Up} / {key:lean_back|Down} on keys. "
		+ "Forward loads the front tyre: the rear steps out in hard turns and berms (shlarps), and a pop lifts the rear. Back lightens the front and makes manuals easier.")
	_toggle(more, "Hip shift", "side_weight",
		"On the ground, move your hips side to side with the whip controls ({key:whip_q|Q} / {key:whip_e|E}, the arrows, or the right stick). "
		+ "Hips out of a turn push the bike down under you: it lays over further and turns tighter. With no steering, your hips alone lean it into a gentle carve.")

	p = _tab(pages, gi, "Air", "Jumps, whips and tricks")
	_slider(p, "Pop strength", "pop_strength", 0.5, 1.6, 0.05, false, _times, "How high a pop off the ground or a lip sends you.")
	_slider(p, "Whip strength", "whip_strength", 0.4, 1.6, 0.05, false, _times, "How hard whips and 360s swing the bike.")
	more = _more(p)
	_toggle(more, "Flick to hop", "flick_hop",
		"Controller: on the ground, pull a stick back to crouch, then flick it forward to pop or bunny hop. Uses the stick that isn't leaning: "
		+ "the left one, or the right one with Lean on left stick. Let it go back to the middle to cancel. The pop button still works.")
	_toggle(more, "Split air control", "air_controls",
		"In the air, steering moves the front end and the rear whip moves the back end, so you can table, turn down and cross the bike up. Pedal and brake tip it forward and back. Off: one stick whips, steering spins.")
	_toggle(more, "Classic air", "classic_air",
		"The air from December 13: the old gravity, more hang time, softer landings, and flips and 360s that go only as far as you hold them. On a controller the bumpers whip the back end again. Lip preload leaves whips, flips and 360s alone, and Body throws is off.")
	_toggle(more, "Realistic spins", "real_spins",
		"Like real life: the spin you leave the lip with is the spin you have. Start a 360 at takeoff and it keeps its direction; push the other way to open up and slow it, not to turn it round. Without a 360, steering just nudges the bike a little. Off: swap direction or start a 360 any time in the air.")
	_toggle(more, "Trick momentum", "trick_physics",
		"Throw and catch the bars and cranks. Kicking your legs out moves the bike and slows rotation. Release early enough to bring your feet back. Off restores the original trick timing and handling.")
	_toggle(more, "Lip preload", "preload_tricks",
		"Hold a whip going up the lip, or {pop|Space} with a 360, a flip or a trick button, to be thrown into it. Started in the air, whips are smaller and the rest are slower. Pops also load up on lips and pump rollers.")
	_toggle(more, "Body throws", "body_throw",
		"Flips and 360s only go if you throw them off the lip. Backflip: lean forward going up, then flick back as you leave. Front flip: the other way round. 360: steer away from the spin, then flick into it. "
		+ "The faster the flick, the faster you go round. Takes over from Lip preload for flips and 360s; it still does whips, trick buttons and pops.")

	p = _tab(pages, gi, "Assists", "How much the game helps")
	_slider(p, "Air straightening", "air_assist", 0.0, 1.0, 0.05, false, _percent,
		"How much the bike sets itself straight in the air when you let go. Lower: it keeps turning the way you threw it, and you bring it back yourself.")
	_slider(p, "Landing help", "landing_assist", 0.0, 1.0, 0.05, false, _percent,
		"How much crooked landings are straightened for you, and held tricks brought back in time. Lower: land crossed up and it wobbles or washes out, case a landing and you lose speed.")
	_toggle(p, "Grip help", "grip_assist",
		"Never lean further than the tyres can hold right now: wet ground, snow, puddles, and the grip pedalling or braking is using. Dry and coasting it changes nothing. Off: lean past the grip and you wash out.")

	p = _tab(pages, gi, "Camera", "What you see while riding")
	_view_option = _option(p, "View", "cam_mode", ChaseCam.MODE_NAMES, func(_i: int) -> void: pass,
		"Switch views while riding with {key:camera_cycle|V}, or on a controller a tap of {pad:rewind|D-pad left}.")
	_slider(p, "Distance", "cam_distance", 2.5, 9.0, 0.1, false, func(v: float) -> String: return "%.1f m" % v)
	_slider(p, "Height", "cam_height", 0.5, 4.0, 0.1, false, func(v: float) -> String: return "%.1f m" % v)
	_slider(p, "Field of view", "fov", 50.0, 100.0, 1.0, false, _degrees)
	_slider(p, "Camera shake", "ride_motion", 0.0, 1.0, 0.05, false, _percent,
		"Shake and sway from bumps and landings.")
	more = _more(p)
	_option(more, "Head movement", "head_look", HeadCam.LOOK_MODES, func(_i: int) -> void: pass)
	_controls_gap(more, "HELMET CAM")
	_slider(more, "Fisheye", "fisheye", 0.0, 0.4, 0.05, false, _percent)
	_slider(more, "Angle", "gopro_angle", -15.0, 35.0, 1.0, false, _degrees,
		"How far up the helmet camera is tilted. Lower shows more bars and trail, higher more of what's ahead.")


	p = _tab(pages, gi, "Ride feel", "Camera, rider movement and trail wear")
	_controls_gap(p, "CAMERA")
	_slider(p, "Trail anticipation", "trail_look", 0.0, 1.0, 0.05, false, _percent,
		"Ease the chase cameras up toward lips and down toward landings.")
	_slider(p, "Acceleration motion", "accel_motion", 0.0, 1.0, 0.05, false, _percent,
		"Let the chase camera fall back under acceleration and close in as you slow down.")
	_slider(p, "Extra speed FOV", "speed_fov", 0.0, 1.0, 0.05, false, _percent,
		"Widen the chase and onboard views by up to 8° at high speed.")
	_slider(p, "Helmet stabilization", "helmet_stability", 0.0, 1.0, 0.05, false, _percent,
		"Smooth out small pitch changes and roll in helmet and chin views.")
	_controls_gap(p, "RIDER")
	_slider(p, "Steady gaze", "head_stability", 0.0, 1.0, 0.05, false, _percent,
		"Keep the rider’s gaze steady over uneven ground. Uses the Camera head movement setting.")
	_slider(p, "MTB rider movement", "mtb_motion", 0.0, 1.0, 0.05, false, _percent,
		"Lower the chest, weight the outside pedal in turns and pull the bike up in the air.")
	_slider(p, "MX rider movement", "mx_motion", 0.0, 1.0, 0.05, false, _percent,
		"Stand on the pegs over bumps and slide forward onto the seat in corners.")
	_slider(p, "Absorb bumps", "limb_soak", 0.0, 1.0, 0.05, false, _percent,
		"Bend arms and legs as the suspension loads. Changes the visible pose.")
	_slider(p, "Braking stance", "brake_shift", 0.0, 1.0, 0.05, false, _percent,
		"Move the hips back and lower the chest under braking.")
	_slider(p, "Trick transitions", "trick_ease", 0.0, 1.0, 0.05, false, _percent,
		"Ease the rider into and out of tricks while keeping the catch timing.")
	_controls_gap(p, "TERRAIN")
	_slider(p, "Trail wear", "trail_wear", 0.0, 2.0, 0.05, false, _percent,
		"How fast your wheels cut new ruts. 100% is stock. Zero stops new marks from your bike. Existing tracks stay.")
	_slider(p, "Loose soil", "loose_soil", 0.0, 2.0, 0.05, false, _percent,
		"How much displaced dirt piles up beside a rut. 100% is stock. At zero you only cut the groove.")
	_slider(p, "Berm buildup", "berm_build", 0.0, 1.0, 0.05, false, _percent,
		"Push more loose soil to the outside of turns and deepen the ridden line on repeated passes.")
	_slider(p, "Braking bumps", "brake_bumps", 0.0, 1.0, 0.05, false, _percent,
		"Build uneven ridges in hard braking zones. You can feel them on later runs.")
	_slider(p, "Acceleration bumps", "drive_bumps", 0.0, 1.0, 0.05, false, _percent,
		"Cut longer ripples as the rear tyre drives out of corners.")

	gi = _group(list, "CONTROLS")
	p = _tab(pages, gi, "Options", "How the inputs behave")
	_toggle(p, "Invert lean", "invert_lean", "Push forward to lean back, pull back to lean forward.")
	_toggle(p, "Vibration", "vibration", "Controller rumble on landings, crashes and rough ground.")
	more = _more(p)
	_toggle(more, "Q / E whips", "qe_whips", "Whip with {key:whip_q|Q} and {key:whip_e|E} ({pad:whip_q|R stick left} / {pad:whip_e|R stick right} on a controller). A controller without Button whips always has this.")
	_toggle(more, "Steer turndowns", "steer_turndowns",
		"In the air, whip and steer hard the same way to turn the bars down into a TURNDOWN (no bumpers needed). Let go by the top of the jump. Off: steering the same way makes the whip deeper, or spins a 360 with one-stick air control. On a controller you can always turn down by whipping with the right stick and then rolling it down into the bottom corner.")
	_controls_gap(more, "KEYBOARD")
	_toggle(more, "Build-up whips", "build_whips",
		"Keyboard: the longer you hold a whip key, the further the bike lays over. A tap is a small flick, a hold is a full whip, and it eases back when you let go. Controllers aren't affected.")
	_controls_gap(more, "CONTROLLER")
	_toggle(more, "Analog whips", "analog_whips",
		"In the air, how far you push the right stick sets how far the bike lays over. Off: any push lays it all the way.")
	_slider(more, "Whip speed", "whip_speed", 0.3, 1.2, 0.05, false, _times,
		"How fast the bike lays over when you whip with a controller. How far it goes stays the same. Keys and Classic air always use 100%.")
	_toggle(more, "Left-stick lean", "left_stick_lean", LEAN_HELP)
	_toggle(more, "Steady tricks", "steady_tricks",
		"Controller: the same move gives the same trick even when your thumbs are a little off. While you whip, the left stick can't start a 360 or a flip, and a 360 takes a firm sideways push. Pops come out more even. Off: every stick counts exactly as far as it's pushed.")
	_toggle(more, "Button whips", "button_whips",
		"Controller: {pad:whip_left|LB} and {pad:whip_right|RB} swing the back end out, and steering against them spins a 360. Off: those two are trick buttons, and steering all the way spins the 360.")
	var inv := _toggle(more, "Swap whip buttons", "invert_rear_stick",
		"Button whips: LB swings the bike left, the same way as pushing the right stick left. Off: LB moves the tail that way instead.")
	_invert_rear_row = inv.get_parent().get_parent() as Control
	p = _tab(pages, gi, "Tricks", "Which trick is on which button")
	for i in Tricks.BUTTONS:
		_option(p, "Trick %d" % (i + 1), "trick_%d" % (i + 1), Tricks.shown_names(), func(_i: int) -> void: pass,
			"{key:trick_%d|%d} on the keyboard, {pad:trick_%d|a button} on a controller. Tap or hold it in the air. How tricks look is in Garage > Moves." % [i + 1, i + 1, i + 1],
			Tricks.shown())
	p = _tab(pages, gi, "Keys & buttons", "Pick one, then press the new key or button")
	_build_controls(p)


	gi = _group(list, "VISUALS")
	p = _tab(pages, gi, "Graphics", "Looks and frame rate")
	_build_graphics(p)
	p = _tab(pages, gi, "Weather", "Sky, light, weather and the ground")
	_build_weather(p)
	p = _tab(pages, gi, "Atmosphere", "Local mist, dust and sunlight")
	_slider(p, "Valley mist", "valley_mist", 0.0, 1.0, 0.05, false, _percent, "Low pockets of mist in hollows, strongest in the morning and after rain.")
	_slider(p, "Windblown dust", "wind_dust", 0.0, 1.0, 0.05, false, _percent, "Dust drifting across dry ground. Tyre spray is separate.")
	_slider(p, "Sunbeams", "sun_shafts", 0.0, 1.0, 0.05, false, _percent, "Shafts of direct sunlight at the edges of tree cover.")
	p = _tab(pages, gi, "HUD", "What shows on screen while riding")
	_hud_edit_row = _action(p, "HUD editor", "Open", _open_hud_editor, "Drag every piece of the riding HUD where you want it, resize it, hide it, and pick the accent colour.")
	_toggle(p, "Control hints", "show_controls", "The key hints at the start of a run.")
	_toggle(p, "Map and start", "show_start", "The map's name and where you're dropping in, top left at the start of a run.")
	_toggle(p, "Input display", "show_inputs", "The steering and body dials and the F / R suspension bars either side of your speed.")
	_toggle(p, "Trick popups", "xp_popups", "The trick sticker at the right edge: the trick you're doing, then CLEAN or BAILED, metres and XP. Off: only the level-up sticker, silent.")
	_toggle(p, "Ghost", "ghost", "Your best run's ghost rides with you in timed runs.")
	more = _more(p)
	if not StoreBuild.steam():
		_toggle(more, "Now playing", "np_card", "What's playing on Spotify or your music app, small in the top-left corner while you ride.")
	_toggle(more, "Combo scoring", "combo_scoring",
		"Chain tricks into one line for a multiplier: each trick ridden away clean joins the combo, which stays open a couple of seconds after each one. The same trick again pays less. Crash and the combo is lost and the run ends. Best run kept for each map. XP is unchanged.")
	_toggle(more, "Telemetry", "show_telemetry", "Speed, lean and steering numbers. {key:telemetry|T} or {pad:telemetry|R3}.")

	gi = _group(list, "AUDIO")
	p = _tab(pages, gi, "Sound", "Volume and music")
	_slider(p, "Ride", "ride_volume", 0.0, 1.0, 0.05, false, _percent, "Tyres, freehub, suspension and wind.")
	_slider(p, "Ambience", "amb_volume", 0.0, 1.0, 0.05, false, _percent, "Birds, trees and weather.")
	_slider(p, "Music", "music_volume", 0.0, 1.0, 0.05, false, _percent, "Menu and radio volume. {key:music_prev|F7} previous, {key:music_play_pause|F8} play or pause, {key:music_next|F9} next.")
	_toggle(p, "Music while riding", "music_riding", "Keep the soundtrack playing when you leave the menu to ride.")
	if not StoreBuild.steam():
		_spotify_row(p)
	if MediaControl.supported():
		_toggle(p, "Music app", "music_app",
			("Control Spotify or Apple Music" if OS.get_name() == "macOS" else "Control Spotify (or any music app on this computer)") + ": {key:music_prev|F7} / {key:music_play_pause|F8} / {key:music_next|F9} for previous, play / pause and next, and the pause menu's player. The game's own music stays off.")

	gi = _group(list, "ONLINE")
	p = _tab(pages, gi, "Online", "Riding with others and updates")
	_toggle(p, "Ride online", "online", "Ride with others while signed in.")
	_toggle(p, "Show riders", "show_riders", "Other riders on the map with you.")
	more = _more(p)
	_toggle(more, "Anonymous stats", "share_stats",
		"Helps make Loam better: how long you play, what you spend the time on (riding, the Workshop, replays, the Garage), "
		+ "which maps, keyboard or controller, and which options you use. No name, account, chat or IP address, just a random number for this install.")
	if OS.has_feature("pc") and not OS.has_feature("web") and not StoreBuild.steam():
		_toggle(more, "Auto-update", "auto_update", "New versions download in the background.")

	gi = _group(list, "WORKSHOP")
	p = _tab(pages, gi, "Workshop", "Trail editor camera and test park")
	_slider(p, "Fly speed", "ed_fly_speed", 3.0, 60.0, 1.0, false, func(v: float) -> String: return "%d m/s" % roundi(v))
	_slider(p, "Look speed", "ed_look_sens", 0.3, 2.5, 0.05, false, _times)
	_toggle(p, "Invert look", "ed_invert", "Mouse / stick up looks down.")
	more = _more(p)
	_slider(more, "Field of view", "ed_fov", 40.0, 100.0, 1.0, false, _degrees)
	_toggle(more, "Start flying", "ed_start_fly", "Open the Workshop in fly mode.")
	_build_park(more)

	gi = _group(list, "ABOUT")
	_words(_tab(pages, gi, "Credits", "Who made what"), Credits.CREDITS)
	_words(_tab(pages, gi, "Privacy", "What the game keeps and sends"), Credits.PRIVACY)
	_words(_tab(pages, gi, "Licences", "The engine and the parts it's built from"), Credits.licences())

	gi = _group(list, "MISC")
	p = _tab(pages, gi, "Misc", "Odds and ends")
	_misc_row = _cat_rows[_cat_rows.size() - 1]
	if settings["bunny_found"]:
		settings["misc_unlocked"] = true      # (its switch is in here)
	_misc_row.visible = bool(settings["misc_unlocked"])
	if _misc_row.visible:
		_settings_title.focus_mode = Control.FOCUS_NONE
	else:
		# controller: up from the top row reaches the title (and nothing past it)
		_cat_rows[0].focus_neighbor_top = _cat_rows[0].get_path_to(_settings_title)
		for side: String in ["focus_neighbor_top", "focus_neighbor_left", "focus_neighbor_right"]:
			_settings_title.set(side, NodePath("."))
		_settings_title.focus_neighbor_bottom = _settings_title.get_path_to(_cat_rows[0])
	_swap_option = OptionButton.new()
	for n: String in BikeCatalog.names():
		_swap_option.add_item(n)
	_swap_option.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_swap_option.fit_to_longest_item = false
	_value_style(_swap_option)
	_swap_option.item_selected.connect(func(i: int) -> void:
		if bike == null or i == bike.model:
			return
		GarageLook.swap_bike(bike, i)
		look_changed.emit()
		bike_swapped.emit()
		_build_hints()
		AccountSync.poke())
	_setting_row(p, "Bike", "Swap bikes on the spot, wherever you are: mid-run, in the air, in the story. It ends a race run.", _swap_option, _swap_option)
	_build_gravity(p)
	_toggle(p, "Whip animation", "whip_animation",
		"Lead whips with your shoulders and let your hips follow. Looser on MTB, tighter on MX. Third-person only.")
	_toggle(p, "Offaxis rotations", "offaxis_rotations",
		"Combine left or right spin with a frontflip or backflip. Hold each direction to keep rotating, then release it to slow that axis.")
	if not StoreBuild.steam():
		_toggle(p, "Lyrics on screen", "lyrics_on_screen",
			"Show synced lyrics beside the trail. Connect Spotify or enable Sound > Music app for desktop Spotify. Sends song title and artist to LRCLIB when enabled.")
	_toggle(p, "Start in house", "start_house", "Where the game opens: walking around the house, or the main menu.")
	_slider(p, "Walk look speed", "walk_look", 0.2, 3.0, 0.05, false, _percent, "Mouse speed on foot in the house.")
	_toggle(p, "Walk invert look", "walk_invert", "On foot, mouse / stick up looks down.")
	_toggle(p, "Pocket player", "pocket_pause",
		"The pause menu as a click-wheel music player, with Now playing.", _apply_pause_style)
	_toggle(p, "Test dummy", "test_dummy",
		"Your rider as a plain test dummy: no clothes, helmet or gear. Only you see it.")
	_bunny_toggle = _toggle(p, "Bunny", "bunny",
		"The bunny rides instead of you, just as it is: none of your clothes or gear on it. Only you see it.")
	_bunny_toggle.get_parent().get_parent().visible = bool(settings["bunny_found"])

	_settings_back = _cat_button("BACK", 0.42)
	_settings_back.pressed.connect(_show_settings.bind(false))
	list.add_child(_settings_back)
	UiStyle.add_pointer(_settings_page)
	_pick_category(0)


# ------------------------------------------------------------------ Settings > Misc > Gravity

var _gravity_picks: Array[Button] = []      # Game default, Real life


## Two presets side by side (the one you're on is lit) and a slider of your own under them.
func _build_gravity(p: VBoxContainer) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var hints := ["Game default: the slider's 100%. You come down 1.5x as hard as in real life, so jumps don't float.",
		"Real life: 9.8 m/s² all the way, up and down. More hang time than the game's own. A race is a test run: no leaderboard, no medal."]
	for i in 2:
		var b := Button.new()
		b.text = ["Game default", "Real life"][i]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(func() -> void:
			settings["gravity"] = 1.0
			settings["gravity_real"] = i == 1
			_show_gravity()
			settings_changed.emit())
		b.mouse_entered.connect(b.grab_focus)
		box.add_child(b)
		_gravity_picks.append(b)
	_setting_row(p, "Gravity", hints[0], box, _gravity_picks[0])
	_gravity_picks[1].focus_entered.connect(func() -> void: _set_hint.text = hints[1])
	var s := _slider(p, "Gravity amount", "gravity", 0.15, 2.0, 0.05, false, _percent,
		"Your own: how hard you're pulled down in the air, against the game's 100%. The Moon is about 15%. At anything but 100% a race is a test run: no leaderboard, no medal.")
	s.value_changed.connect(func(_x: float) -> void:
		var was := bool(settings["gravity_real"])
		settings["gravity_real"] = false
		_show_gravity()
		if was:
			settings_changed.emit())
	_show_gravity()


func _show_gravity() -> void:
	var real := bool(settings["gravity_real"])
	var on := 1 if real else (0 if is_equal_approx(float(settings["gravity"]), 1.0) else -1)
	for i in 2:
		var b := _gravity_picks[i]
		_value_style(b, 17)
		var plain := StyleBoxFlat.new()
		plain.bg_color = Color(1, 1, 1, 0.16 if i == on else 0.05)
		plain.set_corner_radius_all(4)
		plain.border_color = UiStyle.ACCENT
		plain.border_width_bottom = 2 if i == on else 0
		var lit := plain.duplicate() as StyleBoxFlat
		lit.bg_color = Color(1, 1, 1, 0.26)
		b.add_theme_color_override("font_color", Color.WHITE if i == on else Color(UiStyle.TEXT, 0.5))
		b.add_theme_stylebox_override("normal", plain)
		for st: String in ["hover", "focus", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(st, lit)
	var e: Array = _w_sliders["gravity"]
	# (real life falls at two thirds of the game's: that's where its handle goes)
	(e[0] as HSlider).set_value_no_signal(0.65 if real else float(settings["gravity"]))
	(e[1] as Label).text = "Real" if real else _percent(float(settings["gravity"]))


# ------------------------------------------------------------------ Settings > Controls

var _invert_rear_row: Control     # only with front / rear air controls (where the stick is the rear whip)
var _capture := []                # [row id, controller slot?, its Button] while waiting for an input
var _capture_n := 0
var _bind_buttons := {}           # "id:key" / "id:pad" -> Button


## A small heading inside a settings list.
func _controls_gap(p: VBoxContainer, text: String) -> void:
	var l := UiStyle.label(text, 13, UiStyle.DIM)
	l.custom_minimum_size.y = 40
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	p.add_child(l)


func _build_controls(p: VBoxContainer) -> void:
	_bind_headings(p)
	for r: Array in Keybinds.ROWS:
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		var kb := _bind_button(r[0], false)
		var pb := _bind_button(r[0], true)
		box.add_child(kb)
		box.add_child(pb)
		var hint: String = r[4]
		_setting_row(p, r[1], hint, box, kb)
		pb.focus_entered.connect(func() -> void: _set_hint.text = hint)
	var reset := Button.new()
	reset.text = "Reset all"
	reset.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_value_style(reset)
	reset.pressed.connect(func() -> void:
		Keybinds.reset_all()
		_refresh_binds()
		_set_hint.text = "Every control is back to its default."
		settings_changed.emit())
	_setting_row(p, "Default controls", "Put every key and button back the way the game came.", reset, reset)


## KEYBOARD and CONTROLLER over the two columns of bind buttons (laid out like a setting row).
func _bind_headings(p: VBoxContainer) -> void:
	var row := MarginContainer.new()
	var box := _bar_box(false)
	row.add_theme_constant_override("margin_left", int(box.content_margin_left))
	row.add_theme_constant_override("margin_right", int(box.content_margin_right))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	row.add_child(h)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(spacer)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 8)
	cols.custom_minimum_size.x = SET_VALUE_W
	h.add_child(cols)
	for t in ["KEYBOARD", "CONTROLLER"]:
		var l := UiStyle.label(t, 13, UiStyle.DIM)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cols.add_child(l)
	p.add_child(row)


func _bind_button(id: String, pad: bool) -> Button:
	var b := Button.new()
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_value_style(b, 17)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(1, 1, 1, 0.06)
	box.set_corner_radius_all(4)
	box.content_margin_left = 6
	box.content_margin_right = 6
	var lit := box.duplicate() as StyleBoxFlat
	lit.bg_color = Color(1, 1, 1, 0.14)
	lit.border_width_bottom = 2
	lit.border_color = UiStyle.ACCENT
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, box)
	for st in ["hover", "focus", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, lit)
	b.tooltip_text = "Controller" if pad else "Keyboard / mouse"
	b.pressed.connect(_start_capture.bind(id, pad, b))
	b.mouse_entered.connect(b.grab_focus)
	_bind_buttons["%s:%s" % [id, "pad" if pad else "key"]] = b
	_bind_text(b, id, pad)
	return b


func _bind_text(b: Button, id: String, pad: bool) -> void:
	b.text = Keybinds.name_of(Keybinds.current(id, pad))
	# changed from the default: in red, so it's easy to see what you've moved
	b.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT if Keybinds.is_custom(id, pad) else Color(UiStyle.TEXT, 0.85))


func _refresh_binds() -> void:
	for k: String in _bind_buttons:
		var parts := k.split(":")
		_bind_text(_bind_buttons[k], parts[0], parts[1] == "pad")


func _start_capture(id: String, pad: bool, b: Button) -> void:
	_capture = [id, pad, b, Time.get_ticks_msec()]
	_capture_n += 1
	var n := _capture_n
	b.text = "Press a button…" if pad else "Press a key…"
	_set_hint.text = ("Press the controller button, trigger or stick direction" if pad
			else "Press the key or mouse button") + ". Esc cancels."
	get_tree().create_timer(8.0, true).timeout.connect(func() -> void:
		if _capture_n == n and not _capture.is_empty():
			_end_capture("Nothing pressed: unchanged."))


func _end_capture(note := "") -> void:
	if _capture.is_empty():
		return
	var b: Button = _capture[2]
	_capture = []
	_refresh_binds()
	if is_instance_valid(b):
		b.grab_focus()
	if note != "":
		_set_hint.text = note


func _capture_input(event: InputEvent) -> void:
	var id: String = _capture[0]
	var pad: bool = _capture[1]
	if event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		_end_capture("Unchanged.")
		return
	if Time.get_ticks_msec() - int(_capture[3]) < 250:
		return                        # the press (A / Enter / click) that opened this
	var mb := event as InputEventMouseButton
	if mb:
		if not mb.pressed or mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
				MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			return
		if pad or mb.button_index == MOUSE_BUTTON_LEFT:
			_end_capture("Unchanged.")   # a click somewhere: cancel
			return
	if Keybinds.is_pad(event) != pad:
		return
	if (event is InputEventKey or event is InputEventJoypadButton) and (not event.is_pressed() or event.is_echo()):
		return
	var e := Keybinds.from_event(event)
	if e == null:
		return
	var swapped := Keybinds.bind(id, e)
	_end_capture((Keybinds.name_of(e) + " set." if swapped == "" else
			"%s set. %s gets the old one." % [Keybinds.name_of(e), swapped]))
	settings_changed.emit()
	if _controls:
		_build_hints()


## A group: its row on the left; its tabs (_tab) fill the settings panel when it's picked.
## One tap on the Settings title toward unlocking the Misc tab (five unlock it).
func _misc_click() -> void:
	_misc_clicks += 1
	if _misc_clicks < 5:
		return
	_unlock_misc()
	_misc_row.grab_focus()
	_save()


func _unlock_misc() -> void:
	settings["misc_unlocked"] = true
	_misc_row.show()
	_settings_title.focus_mode = Control.FOCUS_NONE
	_cat_rows[0].focus_neighbor_top = NodePath()


## The shrine (career_shrine.gd): the bunny's yours and on, and its switch is in Settings > Misc.
func found_bunny() -> void:
	settings["bunny_found"] = true
	settings["bunny"] = true
	_unlock_misc()
	_bunny_toggle.set_pressed_no_signal(true)
	_toggle_text(_bunny_toggle)
	_bunny_toggle.get_parent().get_parent().show()
	_save()
	settings_changed.emit()


## Is a point (the title's own space) on the drawn letters: inside the word's width and between
## the baseline and the top of the capitals, not the label's padding above and below them.
func _on_title_letters(title: Label, p: Vector2) -> bool:
	var font := title.get_theme_font("font")
	var fs := title.get_theme_font_size("font_size")
	var x := 0.0
	var top := font.get_ascent(fs) - fs * 0.74 - 3.0      # capitals' top (all caps), a little slack
	var base := font.get_ascent(fs) + 3.0
	if p.y < top or p.y > base:
		return false
	for ch in title.text:
		var adv := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if p.x >= x - 2.0 and p.x <= x + adv + 2.0:
			return true
		x += adv
	return false


func _group(list: VBoxContainer, title: String) -> int:
	var i := _groups.size()
	_groups.append({"pages": [], "names": [], "subs": [], "tab": 0})
	var b := _cat_button(title, 0.62)
	b.focus_entered.connect(_pick_category.bind(i))
	b.pressed.connect(func() -> void:
		var first := _first_focusable(_open_page())
		if first:
			first.grab_focus())
	list.add_child(b)
	_cat_rows.append(b)
	return i


## A tab in group gi: its own list of settings, shown while that tab is picked.
func _tab(pages: VBoxContainer, gi: int, name: String, sub: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 2)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.set_meta("sub", sub)
	page.hide()
	pages.add_child(page)
	(_groups[gi]["pages"] as Array).append(page)
	(_groups[gi]["names"] as Array).append(name)
	(_groups[gi]["subs"] as Array).append(sub)
	_cat_pages.append(page)
	return page


func _open_page() -> VBoxContainer:
	var g := _groups[_cat]
	return (g["pages"] as Array)[int(g["tab"])]


## The list sits under the tab bar when the group has tabs, level with the group rows otherwise.
func _place_list() -> void:
	var tabs := _groups.size() > _cat and (_groups[_cat]["pages"] as Array).size() > 1
	_set_scroll.offset_top = _list_top + (TAB_BAR_H if tabs else 0.0)


func _tab_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", UiStyle.bold_font())
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	b.add_theme_constant_override("shadow_offset_y", 1)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


func _style_tab(b: Button, lit: bool) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(1, 1, 1, 0.0)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_bottom = 6
	s.border_width_bottom = 3
	s.border_color = UiStyle.ACCENT if lit else Color(1, 1, 1, 0.12)
	var hover := s.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1, 1, 1, 0.05)
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, s)
	for st in ["hover", "focus", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, hover)
	var c := Color.WHITE if lit else Color(UiStyle.TEXT, 0.55)
	b.add_theme_color_override("font_color", c)
	for k in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, Color.WHITE)


## A main-menu row: dim condensed capitals, white with the red bar when selected.
func _cat_button(title: String, dim: float) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(360, 46)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = title
	UiStyle.menu_row(b, 33, Color(UiStyle.TEXT, dim))
	b.mouse_entered.connect(b.grab_focus)
	return b


func _bar_box(lit: bool, fill := 0.0) -> StyleBox:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(1, 1, 1, fill)
	s.content_margin_left = 18
	s.content_margin_right = 14
	if lit:
		s.border_width_left = 4
		s.border_color = UiStyle.ACCENT
	return s


func _pick_category(i: int) -> void:
	_cat = i
	for j in _cat_rows.size():
		var b := _cat_rows[j]
		# the open group stays lit while you're in its list
		b.add_theme_stylebox_override("normal", _bar_box(j == i))
		b.add_theme_color_override("font_color", Color.WHITE if j == i else Color(UiStyle.TEXT, 0.62))
	# its tabs along the top of the panel (none for a group with a single page)
	for b in _tab_buttons:
		b.queue_free()
	_tab_buttons.clear()
	var names: Array = _groups[i]["names"]
	if names.size() > 1:
		for t in names.size():
			var b := _tab_button(String(names[t]))
			b.focus_entered.connect(_pick_tab.bind(t))
			b.pressed.connect(_pick_tab.bind(t))
			# A on a tab: into its settings (as A on a group row does)
			b.pressed.connect(func() -> void:
				var first := _first_focusable(_open_page())
				if first:
					first.grab_focus())
			b.focus_neighbor_top = NodePath(".")     # (not up onto the Settings title)
			_tab_bar.add_child(b)
			_tab_buttons.append(b)
	_tab_bar.visible = names.size() > 1
	_place_list()
	_pick_tab(int(_groups[i]["tab"]))


## Show tab t of the open group (remembered for next time the group is opened).
func _pick_tab(t: int) -> void:
	var g := _groups[_cat]
	var pages: Array = g["pages"]
	t = clampi(t, 0, pages.size() - 1)
	g["tab"] = t
	for page in _cat_pages:
		page.visible = page == pages[t]
	for k in _tab_buttons.size():
		_style_tab(_tab_buttons[k], k == t)
	# controller: down from the tabs goes into this tab's settings, up from its first setting back
	# to the tab (the automatic pick went from the tabs to the group list on the left, so the
	# settings in a tabbed group couldn't be reached)
	var first := _first_focusable(pages[t])
	if first and not _tab_buttons.is_empty():
		for b in _tab_buttons:
			b.focus_neighbor_bottom = b.get_path_to(first)
		first.focus_neighbor_top = first.get_path_to(_tab_buttons[t])
	_cat_sub.text = String((g["subs"] as Array)[t])
	_set_hint.text = ""
	_set_scroll.scroll_vertical = 0


## Q / E (LB / RB on a controller): the previous / next tab of the open group.
func _cycle_tab(step: int) -> void:
	var n := (_groups[_cat]["pages"] as Array).size()
	if n < 2:
		return
	var t := posmod(int(_groups[_cat]["tab"]) + step, n)
	_pick_tab(t)
	# keep a controller's focus somewhere visible: the tab itself if it was in the old page
	var f := get_viewport().gui_get_focus_owner()
	if f == null or not f.is_visible_in_tree():
		_tab_buttons[t].grab_focus()


## One setting: its name on the left, `ctrl` on the right; lights up while `focus` has focus
## (the mouse over the row gives it focus) and shows `hint` under the list.
func _setting_row(parent: Control, text: String, hint: String, ctrl: Control, focus: Control) -> PanelContainer:
	var row := PanelContainer.new()
	row.custom_minimum_size.y = SET_ROW_H
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_stylebox_override("panel", _bar_box(false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	row.add_child(h)
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", UiStyle.bold_font())
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color(UiStyle.TEXT, 0.72))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(l)
	ctrl.custom_minimum_size.x = SET_VALUE_W
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ctrl)
	parent.add_child(row)
	focus.focus_entered.connect(func() -> void:
		row.add_theme_stylebox_override("panel", _bar_box(true, 0.05))
		l.add_theme_color_override("font_color", Color.WHITE)
		_set_hint.text = Keybinds.fill(hint))
	focus.focus_exited.connect(func() -> void:
		row.add_theme_stylebox_override("panel", _bar_box(false))
		l.add_theme_color_override("font_color", Color(UiStyle.TEXT, 0.72)))
	row.mouse_entered.connect(func() -> void:
		if not focus.has_focus():
			focus.grab_focus())
	return row


## The rest of a tab's settings, folded away under a "More options" row at the bottom of what's
## shown (user 2026-12-20: too many options). Rows added to the box this returns start hidden;
## the row shows / hides them. The presets above them (riding, quality, weather) already set most.
func _more(page: VBoxContainer) -> VBoxContainer:
	var b := Button.new()
	b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_value_style(b)
	b.text = "Show"
	b.add_theme_color_override("font_color", Color(UiStyle.TEXT, 0.45))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.hide()
	var row := _setting_row(page, "More options", "Settings most riders never change. The presets above already set most of them.", b, b)
	page.add_child(box)
	var flip := func() -> void:
		box.visible = not box.visible
		b.text = "Hide" if box.visible else "Show"
	b.pressed.connect(flip)
	row.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not b.get_global_rect().has_point(mb.global_position):
			flip.call())
	return box


## Settings > About: a heading and a paragraph per row. Rows take the focus, so a controller scrolls.
func _words(parent: Control, rows: Array) -> void:
	parent.add_theme_constant_override("separation", 12)
	for r: Array in rows:
		var row := PanelContainer.new()
		row.focus_mode = Control.FOCUS_ALL
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_theme_stylebox_override("panel", _bar_box(false))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 2)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(v)
		for i in 2:
			if str(r[i]) == "":
				continue
			var l := UiStyle.label(str(r[i]), 20 if i == 0 else 16, UiStyle.TEXT)
			if i == 0:
				l.add_theme_font_override("font", UiStyle.bold_font())
			l.add_theme_color_override("font_color", Color(UiStyle.TEXT, 0.9 if i == 0 else 0.72))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(l)
		row.focus_entered.connect(func() -> void:
			row.add_theme_stylebox_override("panel", _bar_box(true, 0.05))
			_set_hint.text = "")
		row.focus_exited.connect(func() -> void: row.add_theme_stylebox_override("panel", _bar_box(false)))
		parent.add_child(row)


## Value text on the right of a row (drop-down lists, on / off, numbers).
func _value_style(c: Control, size_px := 22) -> void:
	c.add_theme_font_override("font", UiStyle.bold_font())
	c.add_theme_font_size_override("font_size", size_px)
	c.add_theme_color_override("font_color", Color(UiStyle.TEXT, 0.85))
	for k in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		c.add_theme_color_override(k, Color.WHITE)
	var plain := StyleBoxEmpty.new()
	plain.content_margin_right = 4
	if c is OptionButton:
		plain.content_margin_right = 30     # room for the arrow
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		c.add_theme_stylebox_override(st, plain)


## ids: the value saved for each item, when it isn't simply the item's place (a list with gaps).
func _option(parent: Control, text: String, key: String, items: Array, on_change: Callable, hint := "", ids: Array = []) -> OptionButton:
	var ob := OptionButton.new()
	for it: String in items:
		ob.add_item(it)
	if ids.is_empty():
		ob.select(clampi(int(settings[key]), 0, items.size() - 1))
	else:
		ob.select(maxi(ids.find(int(settings[key])), 0))
	ob.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ob.fit_to_longest_item = false
	_value_style(ob)
	ob.item_selected.connect(func(i: int) -> void:
		var v: int = i if ids.is_empty() else int(ids[i])
		settings[key] = v
		_tweak_touched(key)
		on_change.call(v)
		settings_changed.emit())
	_setting_row(parent, text, hint, ob, ob)
	_gfx_options[key] = ob
	return ob


## The Tweaks entry whose values the settings have now (TWEAKS.size() = Custom).
func _match_tweaks() -> int:
	for i in TWEAKS.size():
		var want: Dictionary = TWEAKS[i]["set"]
		var ok := true
		for k: String in TWEAK_KEYS:
			var v: Variant = want.get(k, _tweak_defaults.get(k, settings[k]))
			if typeof(v) == TYPE_FLOAT or typeof(settings[k]) == TYPE_FLOAT:
				ok = ok and is_equal_approx(float(settings[k]), float(v))
			else:
				ok = ok and settings[k] == v
		if ok:
			return i
	return TWEAKS.size()


func _apply_tweaks(i: int) -> void:
	if i >= TWEAKS.size():
		return                          # Custom: keep what's set
	var want: Dictionary = TWEAKS[i]["set"]
	_applying_tweaks = true
	for k: String in TWEAK_KEYS:
		var v: Variant = want.get(k, _tweak_defaults[k])
		settings[k] = v
		if _toggles.has(k):
			var b: Button = _toggles[k]
			b.set_pressed_no_signal(bool(v))
			_toggle_text(b)
		if _w_sliders.has(k):
			var sl: HSlider = _w_sliders[k][0]
			sl.set_value_no_signal(float(v))
			(_w_sliders[k][1] as Label).text = (_w_sliders[k][2] as Callable).call(float(v))
		if _gfx_options.has(k):
			(_gfx_options[k] as OptionButton).select(int(v))
	_applying_tweaks = false
	_apply_visibility()


func _preset_hint() -> void:
	var i := int(settings["ride_tweaks"])
	_set_hint.text = "Whole riding and controller setups in one pick. " + (
		"%s: %s" % [TWEAKS[i]["name"], TWEAKS[i]["desc"]] if i < TWEAKS.size() else "Custom: your own mix of settings.")


## First launch: keyboard or controller? Sets the matching riding preset (TWEAKS) and saves.
func _ask_input() -> void:
	_input_ask = CanvasLayer.new()
	_input_ask.layer = 120
	_input_ask.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_input_ask)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_input_ask.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_input_ask.add_child(center)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UiStyle.panel())
	center.add_child(box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	box.add_child(col)
	var title := UiStyle.heading("HOW DO YOU RIDE?", 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var sub := UiStyle.label("Sets up the controls for you. Change it any time in Settings > Riding > Riding preset.", 18, UiStyle.DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	col.add_child(row)
	var first: Button
	for pick: Array in FIRST_PICKS:
		var b := Button.new()
		b.text = pick[0]
		b.custom_minimum_size = Vector2(260, 70)
		UiStyle.style_button(b, 28)
		var i: int = TWEAKS.map(func(t: Dictionary) -> String: return t["name"]).find(pick[1])
		b.pressed.connect(func() -> void: _answer_input(i))
		row.add_child(b)
		if (pick[0] == "CONTROLLER") == pad_active or first == null:
			first = b
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	first.grab_focus()


func _answer_input(i: int) -> void:
	_apply_tweaks(i)
	settings["ride_tweaks"] = i
	if _tweak_option:
		_tweak_option.select(i)
	_save()
	settings_changed.emit()
	_input_ask.queue_free()
	_input_ask = null
	_ask_tutorial.call_deferred()


## The first launch, once the controls are picked: take the tutorial? (on its own course)
var _tut_ask: CanvasLayer


func _ask_tutorial() -> void:
	_tut_ask = CanvasLayer.new()
	_tut_ask.layer = 120
	_tut_ask.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_tut_ask)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tut_ask.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tut_ask.add_child(center)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UiStyle.panel())
	center.add_child(box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	box.add_child(col)
	var title := UiStyle.heading("TAKE THE TUTORIAL?", 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var sub := UiStyle.label("Everything in the game, one step at a time, on a course built for it: riding, jumps, whips, flips, tricks and the rest.\nIt's on the main menu (TUTORIAL) any time.", 18, UiStyle.DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size.x = 620
	col.add_child(sub)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	col.add_child(row)
	var yes := Button.new()
	yes.text = "YES"
	yes.custom_minimum_size = Vector2(260, 70)
	UiStyle.style_button(yes, 28)
	yes.pressed.connect(func() -> void: _answer_tutorial(true))
	row.add_child(yes)
	var no := Button.new()
	no.text = "NO, JUST RIDE"
	no.custom_minimum_size = Vector2(260, 70)
	UiStyle.style_button(no, 28)
	no.pressed.connect(func() -> void: _answer_tutorial(false))
	row.add_child(no)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	yes.grab_focus()


func _answer_tutorial(yes: bool) -> void:
	_tut_ask.queue_free()
	_tut_ask = null
	if yes:
		tutorial_requested.emit()


## A riding / controller setting changed by hand: the Tweaks pick shows what it now matches.
func _tweak_touched(key: String) -> void:
	if _applying_tweaks or key not in TWEAK_KEYS or _tweak_option == null:
		return
	settings["ride_tweaks"] = _match_tweaks()
	_tweak_option.select(int(settings["ride_tweaks"]))


## On / off: the value reads On or Off; clicking anywhere on the row flips it.
func _toggle(parent: Control, text: String, key: String, hint := "", on_change := Callable()) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = settings[key]
	b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_value_style(b)
	_toggle_text(b)
	_toggles[key] = b
	b.toggled.connect(func(on: bool) -> void:
		_toggle_text(b)
		settings[key] = on
		_tweak_touched(key)
		_apply_visibility()
		if on_change.is_valid():
			on_change.call()
		settings_changed.emit())
	var row := _setting_row(parent, text, hint, b, b)
	row.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			b.button_pressed = not b.button_pressed)
	return b


func _toggle_text(b: Button) -> void:
	b.text = "On" if b.button_pressed else "Off"
	b.add_theme_color_override("font_color", Color(UiStyle.TEXT, 0.9) if b.button_pressed else Color(UiStyle.TEXT, 0.45))


func _slider(parent: Control, text: String, key: String, lo: float, hi: float, step: float, gfx := false,
		fmt := Callable(), hint := "", weather := false) -> HSlider:
	var f: Callable = fmt if fmt.is_valid() else func(v: float) -> String: return "%.2f" % v
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(settings[key])
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var val := UiStyle.label(f.call(float(settings[key])), 20, Color(UiStyle.TEXT, 0.85))
	val.add_theme_font_override("font", UiStyle.bold_font())
	val.custom_minimum_size = Vector2(72, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(x: float) -> void:
		var changed := not is_equal_approx(float(settings[key]), x)
		settings[key] = x
		if changed:
			_tweak_touched(key)
		val.text = f.call(x)
		if gfx and changed:
			_gfx_custom()
		if weather:
			_weather_custom()
		settings_changed.emit())
	box.add_child(s)
	box.add_child(val)
	_setting_row(parent, text, hint, box, s)
	_w_sliders[key] = [s, val, f]
	return s


## A row that does something (the value side reads like a link).
func _action(parent: Control, text: String, value: String, cb: Callable, hint := "") -> Button:
	var b := Button.new()
	b.text = value
	b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_value_style(b)
	b.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT)
	b.pressed.connect(cb)
	_setting_row(parent, text, hint, b, b)
	return b


static func _percent(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)


static func _times(v: float) -> String:     # 1.0 = the normal amount
	return "%d%%" % roundi(v * 100.0)


static func _degrees(v: float) -> String:
	return "%d°" % roundi(v)


# ------------------------------------------------------------------ physics test park
# (third-claude; the park itself lives in physics_park.gd, main.gd spawns the rider there)

var _park_station := 0


func _build_park(parent: Control) -> void:
	var stations: Array = []
	for t: String in PhysicsPark.station_titles():
		stations.append(t)
	var ob := OptionButton.new()
	for t: String in stations:
		ob.add_item(t)
	ob.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ob.fit_to_longest_item = false
	_value_style(ob)
	ob.item_selected.connect(func(i: int) -> void: _park_station = i)
	_setting_row(parent, "Test park", "Physics test stations: flat pads, drops, steps and berms.", ob, ob)
	_action(parent, "Ride test park", "Ride it", func() -> void: _go_park(_park_station))


## Close whatever menu Settings was opened from and send the rider to a park station.
func _go_park(station: int) -> void:
	var from_main := _settings_from_main
	_settings_from_main = false
	_settings_page.hide()
	_pause_page.show()
	if from_main:
		_main.set_interactive(true)
		_leave_main_menu()
	else:
		_menu.hide()
		get_tree().paused = false
		_save()
	park_requested.emit(station)


func _add_web_quality(parent: Control) -> void:
	_option(parent, "Web rendering", "web_quality", ["Performance", "Balanced", "Native resolution"],
		func(_i: int) -> void: pass)


# ------------------------------------------------------------------ graphics settings

var _gfx_options := {}      # settings key -> OptionButton (refreshed when a preset is picked)
var _gfx_scale: HSlider


func _build_graphics(parent: Control) -> void:
	var web := OS.has_feature("web")
	# Realistic: filmic light and colour, surface detail (+ ambient occlusion, finer shadows on desktop)
	_option(parent, "Style", "gfx_style", Graphics.STYLES, func(_i: int) -> void: pass,
		"Realistic: filmic light and colour, more surface detail.\nReal life: photo-scanned ground, sky light and haze like real air, a film camera's colour. Needs the Full renderer (More options, on desktop).")
	var presets: Array = Graphics.PRESETS.duplicate()
	presets.append("Custom")
	_option(parent, "Quality", "gfx_preset", presets, func(i: int) -> void:
		if i < Graphics.PRESETS.size():
			Graphics.use_preset(settings, i)
			_refresh_graphics())
	if not web:
		_toggle(parent, "Laptop optimizations", "gfx_laptop", "Reduce distant vegetation and use wind animation for clothing. The Laptop quality preset also selects contact shadows and a lower render scale.", _gfx_custom)
	_option(parent, "View distance", "gfx_view", Graphics.VIEW, _gfx_custom)
	parent = _more(parent as VBoxContainer)
	if not web:
		_gfx_scale = _slider(parent, "Render scale", "gfx_scale", 0.5, Graphics.SCALE_MAX, 0.05, true, _percent,
			"How many pixels the ride is drawn with. Lower is faster and softer; over 100% is sharper and slower. Below 100% the Full renderer sharpens the picture again. Fast can't, so there it looks blurrier.")
		_toggle(parent, "Dynamic resolution", "gfx_dynres",
			"When the graphics card can't keep up, the picture is drawn a little smaller for a moment (down to 60% on Laptop or 70% otherwise, capped by Render scale), so the frame rate stays smooth.")
	_option(parent, "Anti-aliasing", "gfx_aa", Graphics.AA, _gfx_custom,
		"Smooths jagged edges. TAA is the smoothest but needs the Full renderer: without it you get FXAA.")
	_option(parent, "Level of detail", "gfx_lod", Graphics.LOD, _gfx_custom)
	_option(parent, "Shadows", "gfx_shadows", Graphics.SHADOWS, _gfx_custom)
	if not web:
		_option(parent, "Lighting", "gfx_light", Graphics.LIGHTING, _gfx_custom,
			"Ultra: light that bounces off the ground, sun shafts through haze, soft shadows and a gentle bloom. Needs the Full renderer and a strong graphics card.")
	_toggle(parent, "Dust", "dust", "Dust from the tyres: scrubbing, landings, takeoffs, crashes. Off for none at all.")
	_slider(parent, "Dust intensity", "dust_amount", 0.1, 2.0, 0.05, false, _percent,
		"How much dust the tyres throw up, and how thick it is. 100 % is normal.")
	_toggle(parent, "Dust roosts", "dust_roost", "Dirt sprays off the rear tyre in hard turns.")
	_toggle(parent, "Cloth Lab shirts", "cloth_lab",
		"Experimental. Your T-shirt, jersey or long tee moves like real sewn cloth, with the cut and PNG you saved in the Cloth Lab. Very heavy on the processor: it can halve your frame rate. Off: the standard cut, moving more simply.")
	if not web:
		_toggle(parent, "Grass", "gfx_grass", "Real life style: real grass blades out to 40 m round you (20 m on Low). Off for more frames per second.")
		if Graphics.renderer_switchable():
			_option(parent, "Renderer", "gfx_renderer", Graphics.RENDERERS, func(i: int) -> void:
				Graphics.set_renderer(i),
				"Fast: a lighter renderer, about a third quicker on laptop graphics, and looks nearly the same. It has no ambient occlusion, Ultra lighting, TAA or Real life style.\nTakes effect the next time the game starts.")
		_toggle(parent, "VSync", "gfx_vsync")
		_option(parent, "FPS limit", "gfx_fps", Graphics.FPS, func(_i: int) -> void: pass)
	else:
		_add_web_quality(parent)


func _gfx_custom(_i := 0) -> void:
	settings["gfx_preset"] = Graphics.PRESETS.size()
	_refresh_graphics()


# ------------------------------------------------------------------ weather
# (Weather lives in weather.gd, the editor camera in build_mode.gd)

var _w_sliders := {}        # key -> [HSlider, value Label, format Callable]
var _w_preset: OptionButton
var _w_lightning: Button
var _w_cycle: OptionButton
var _w_changing: Button
## Day & weather cycle: [name, clock speed (× real time)]; each also turns changing weather on.
## Off stops both. Anything else set by hand below reads "Custom".
const W_CYCLES := [["Off", 0.0], ["Slow · a day in 48 min", 30.0], ["Normal · a day in 24 min", 60.0],
	["Fast · a day in 12 min", 120.0]]
var _view_option: OptionButton


## Keeps the menu in step when the view is switched with V while riding.
func sync_camera_view() -> void:
	if _view_option:
		_view_option.select(clampi(int(settings["cam_mode"]), 0, _view_option.item_count - 1))
	_save()


func _build_weather(parent: Control) -> void:
	var presets: Array = Weather.PRESETS.duplicate()
	presets.append("Custom")
	_w_preset = _option(parent, "Weather", "w_preset", presets, func(i: int) -> void:
		if i < Weather.PRESETS.size():
			Weather.use_preset(settings, i)
			_refresh_weather())
	_gfx_options.erase("w_preset")
	# one switch for the lot: the sun goes round and the weather changes by itself
	_w_cycle = OptionButton.new()
	for c: Array in W_CYCLES:
		_w_cycle.add_item(c[0])
	_w_cycle.add_item("Custom")
	_w_cycle.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_w_cycle.fit_to_longest_item = false
	_value_style(_w_cycle)
	_w_cycle.item_selected.connect(func(i: int) -> void:
		if i >= W_CYCLES.size():
			_sync_cycle()                          # "Custom" isn't something to pick
			return
		settings["w_speed"] = W_CYCLES[i][1]
		settings["w_changing"] = i > 0
		_refresh_weather()
		settings_changed.emit())
	_setting_row(parent, "Day & weather cycle", "Day turns to night and back, and the weather changes on its own: clouds roll in, "
		+ "rain sets in and clears, the odd fog or snow. Off keeps the time and weather you set below.", _w_cycle, _w_cycle)
	var clock := func(v: float) -> String: return "%02d:%02d" % [int(v) % 24, int(fmod(v, 1.0) * 60.0)]
	_slider(parent, "Time of day", "w_time", 0.0, 24.0, 0.25, false, clock)
	parent = _more(parent as VBoxContainer)
	_slider(parent, "Time speed", "w_speed", 0.0, 600.0, 10.0, false,
		func(v: float) -> String: return "paused" if v <= 0.0 else "%d×" % roundi(v),
		"How fast the clock runs: paused keeps the light where it is.").value_changed.connect(func(_v: float) -> void: _sync_cycle())
	_slider(parent, "Clouds", "w_clouds", 0.0, 1.0, 0.05, false, _percent, "", true)
	_slider(parent, "Rain", "w_rain", 0.0, 1.0, 0.05, false, _percent, "", true)
	_slider(parent, "Snowfall", "w_snow", 0.0, 1.0, 0.05, false, _percent, "", true)
	_slider(parent, "Fog", "w_fog", 0.0, 1.0, 0.05, false, _percent, "", true)
	_slider(parent, "Wind", "w_wind", 0.0, 1.0, 0.05, false, _percent, "", true)
	_w_lightning = _toggle(parent, "Lightning", "w_lightning", "Only while it rains.", _weather_custom)
	_option(parent, "Sky colour", "w_sky", Weather.SKY_COLOURS, func(_i: int) -> void: pass)
	_gfx_options.erase("w_sky")
	_slider(parent, "Sky strength", "w_sky_amt", 0.0, 1.0, 0.05, false, _percent)
	_w_changing = _toggle(parent, "Changing weather", "w_changing",
		"Every few minutes the weather drifts to something nearby: clouds roll in, rain sets in and clears, the odd fog or snow.", _sync_cycle)
	_sync_cycle()
	_controls_gap(parent, "THE GROUND")
	_option(parent, "Ground", "w_ground", Weather.GROUND, func(_i: int) -> void: pass,
		"Follows the weather: rain soaks it over a minute and it dries after, snow settles and melts. Or hold it dry, damp, soaked or snowy.")
	_gfx_options.erase("w_ground")
	_slider(parent, "Ground snow", "w_snow_lvl", Weather.SNOW_AUTO, 1.0, 0.05, false,
		func(v: float) -> String: return "Auto" if v < -0.001 else "%d%%" % roundi(v * 100.0),
		"How deep the snow lies, right away: 100% is the deepest, 0% keeps the ground clear. Auto (all the way left): it builds up while it snows and melts after.")
	_toggle(parent, "Puddles", "w_puddles", "Water collects in flat spots on the trail when it's wet. Ride through for a splash.")
	_toggle(parent, "Snow settles", "w_settle", "Snow builds up on the ground, trees and rocks while it snows, and melts after.")
	_toggle(parent, "Mud on bike", "w_mud", "Wet dirt and puddles splash the bike and your legs. It dries off slowly.")
	_toggle(parent, "Wet grip", "w_grip",
		"Wet ground, puddles and snow grip less, and snow slows you down. Off: the bike rides the same in any weather.")


## Settings > Sound > Spotify: connect (opens Spotify's sign-in in the browser) or disconnect.
func _spotify_row(parent: Control) -> void:
	var b := _action(parent, "Spotify", "Connect", func() -> void: pass,
		"Shows what's playing on your Spotify (any device) in the game, and with Spotify Premium, "
		+ "{key:music_prev|F7} / {key:music_play_pause|F8} / {key:music_next|F9} and the pause menu's player work it.")
	var link := func() -> SpotifyLink:
		var m := get_tree().current_scene if is_inside_tree() else null
		var mc: MediaControl = m.get("media") as MediaControl if m else null
		return mc.spotify if mc else null
	var show := func() -> void:
		var sp: SpotifyLink = link.call()
		var t := "Connect"
		if sp == null:
			t = "Unavailable"
		elif not sp.configured():
			t = "Coming soon"
		elif sp.state == SpotifyLink.State.ON:
			t = ("%s · Disconnect" % sp.user_name) if sp.user_name != "" else "Connected · Disconnect"
		elif sp.state == SpotifyLink.State.CONNECTING:
			t = "Finish signing in in your browser… · Cancel"
		elif sp.error != "":
			t = "%s · Connect" % sp.error
		if b.text != t:
			b.text = t
	b.pressed.connect(func() -> void:
		var sp: SpotifyLink = link.call()
		if sp == null:
			return
		if sp.state == SpotifyLink.State.OFF:
			sp.connect_account()
		else:
			sp.disconnect_account()
		show.call())
	_spotify_show = show                          # kept up to date from _process (twice a second)


func _weather_custom() -> void:
	settings["w_preset"] = Weather.PRESETS.size()
	if _w_preset:
		_w_preset.select(Weather.PRESETS.size())


func _refresh_weather() -> void:
	for key: String in _w_sliders:
		if not key.begins_with("w_"):
			continue
		var entry: Array = _w_sliders[key]
		(entry[0] as HSlider).set_value_no_signal(float(settings[key]))
		(entry[1] as Label).text = (entry[2] as Callable).call(float(settings[key]))
	_w_lightning.set_pressed_no_signal(settings["w_lightning"])
	_toggle_text(_w_lightning)
	if _w_changing:
		_w_changing.set_pressed_no_signal(settings["w_changing"])
		_toggle_text(_w_changing)
	_sync_cycle()


## The cycle option shows the setting that matches the clock speed and changing weather, else Custom.
func _sync_cycle() -> void:
	if _w_cycle == null:
		return
	var speed := float(settings["w_speed"])
	var changing := bool(settings["w_changing"])
	var pick := W_CYCLES.size()
	for i in W_CYCLES.size():
		if is_equal_approx(speed, float(W_CYCLES[i][1])) and changing == (i > 0):
			pick = i
	_w_cycle.select(pick)


func _refresh_graphics() -> void:
	if _toggles.has("gfx_laptop"):
		var laptop: Button = _toggles.gfx_laptop
		laptop.set_pressed_no_signal(settings.gfx_laptop)
		_toggle_text(laptop)
	# Other pages also register options, some with non-sequential IDs.
	for k: String in _gfx_options:
		if k.begins_with("gfx_"):
			(_gfx_options[k] as OptionButton).select(int(settings[k]))
	if _gfx_scale:
		_gfx_scale.set_value_no_signal(float(settings["gfx_scale"]))
		_gfx_scale.value_changed.emit(_gfx_scale.value)


## The bumpers whip the back end: the setting, or Classic air.
func button_whips_on() -> bool:
	return bool(settings["button_whips"]) or bool(settings["classic_air"])


const LEAN_HELP := "On: left stick leans the rider, right stick flips. Off: right stick leans the rider, left stick flips. On the ground either stick can lean forward and back."

func _apply_visibility() -> void:
	if _invert_rear_row:
		_invert_rear_row.visible = bool(settings["air_controls"]) and button_whips_on()
	if _controls:
		_build_hints()
		_controls.visible = HudLayout.editing or settings["show_controls"] and not _touch() and not on_foot
	if _telemetry_box:
		_telemetry_box.visible = settings["show_telemetry"] and not on_foot
	if _drop:
		_drop.visible = HudLayout.editing or settings["show_start"] and not on_foot


## The key caps for the current input device and air-control scheme.
func _net_online() -> bool:
	var n := get_parent().get("net") as Net if get_parent() else null
	return n != null and n.state == Net.State.ONLINE


func _build_hints() -> void:
	_starter_hint = Keybinds.fill("HOLD {clutch} TO START")
	for c in _hint_row.get_children():
		_hint_row.remove_child(c)
		c.queue_free()
	var beta := bool(settings["air_controls"])
	var pad := pad_active
	var k := func(id: String) -> String: return Keybinds.short(id, pad)
	var two := func(a: String, b: String) -> String: return Keybinds.pair_name(a, b, pad)
	var go := "Throttle" if bike and not bike.moto.is_empty() else "Pedal"
	var list: Array = [[two.call("throttle", "brake"), go + " / brake"], [two.call("steer_left", "steer_right"), "Steer"],
		[k.call("pop"), "Pop"], [k.call("tuck"), "Tuck"]]
	if int(GarageLook.get_look().get("brake_mode", 0)) == 1:
		list[0][1] = go + " / rear brake"
		list.insert(1, [k.call("brake_front"), "Front brake"])
	var lean: String = two.call("lean_forward", "lean_back")
	var no_rear := pad and not button_whips_on()
	var whip: String = two.call("whip_left", "whip_right") if not no_rear else ""
	var qe: String = two.call("whip_q", "whip_e") if bool(settings["qe_whips"]) or no_rear else ""
	# one entry per control: inputs that share a stick are named together
	if lean == whip:
		list.append([lean, "Rear / pitch" if beta else "Lean / whip"])
	elif lean == qe:
		list.append([lean, "Lean / whip"])
		if whip != "":
			list.append([whip, "Rear whip" if beta else "Whip"])
		qe = ""
	else:
		list.append([lean, "Lean"])
		if whip != "":
			list.append([whip, "Rear whip" if beta else "Whip"])
	if qe != "":
		list.append([qe, "Whip"])
	if bike and not bike.moto.is_empty():
		list.append([k.call("sit"), "Sit"])
	var gears: bool = bike != null and bike.engine != null and bool(settings["manual_gears"])
	if bike and bike.engine and bool(settings["manual_clutch"]):
		list.append([k.call("clutch"), "Clutch / restart"])
	if gears:
		list.append([two.call("gear_up", "gear_down"), "Gears"])
	for i in Tricks.BUTTONS:
		var e := Keybinds.live("trick_%d" % (i + 1), pad)
		var ti := int(settings["trick_%d" % (i + 1)])
		if e != null and ti > 0 and (bike == null or Tricks.fits(ti, bike.rig)):
			list.append([Keybinds.short("trick_%d" % (i + 1), pad), Tricks.info(ti)["name"]])
	if tracing:
		list.append([k.call("keep_line"), "Keep line"])
	# (a controller's rewind button is also the camera, tapped; Reset held down is also the start flags)
	list.append([k.call("reset"), "Reset (hold: starts)"])
	if pad and gears and Keybinds.one_input("gear_up", "camera_cycle", true):
		list.append([k.call("rewind"), "Camera (hold: rewind)"])
	else:
		list.append_array([[k.call("camera_cycle"), "Camera"], [k.call("rewind"), "Hold: rewind"]])
	if pad and _net_online():
		list.append([Pad.glyphs("D-pad right"), "Chat (hold: riders)"])
	list.append_array([[k.call("build_toggle"), "Workshop"], [k.call("menu"), "Menu"]])
	if not pad and (settings["music_riding"] or (bool(settings.get("music_app", false)) and MediaControl.supported())):
		list.append(["%s %s %s" % [k.call("music_prev"), k.call("music_play_pause"), k.call("music_next")], "Music"])
	for e: Array in list:
		if e[0] == "—" or e[0] == "— —":
			e[0] = "unbound"
	for e: Array in list:
		_hint_row.add_child(UiStyle.prompt(e[0], e[1]))
	_fit_hints.call_deferred()
	if _crash_box and _crash.text != "":
		_crash_prompt()


## Garage > Moves changed what a trick button does.
func sync_tricks() -> void:
	for i in Tricks.BUTTONS:
		var k := "trick_%d" % (i + 1)
		if _gfx_options.has(k):
			(_gfx_options[k] as OptionButton).select(int(settings[k]))
	if _controls:
		_build_hints()
	settings_changed.emit()


func _save() -> void:
	var cf := ConfigFile.new()
	for k: String in settings:
		cf.set_value("settings", k, settings[k])
	cf.save("user://settings.cfg")


func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load("user://settings.cfg") != OK:
		return
	for k: String in settings:
		settings[k] = cf.get_value("settings", k, settings[k])
	if not cf.has_section_key("settings", "preload_tricks"):
		# was two settings (Lip-loaded whips, Pump & pop): on if either was
		settings["preload_tricks"] = bool(cf.get_value("settings", "lip_whips", false)) or bool(cf.get_value("settings", "pump_pop", false))
	# the tailwhip was removed (2026-12-19): its buttons get the crankflip, or nothing if that's taken
	for i in Tricks.BUTTONS:
		if Tricks.removed(int(settings.get("trick_%d" % (i + 1), 0))):
			var taken := range(Tricks.BUTTONS).any(func(j: int) -> bool: return int(settings.get("trick_%d" % (j + 1), 0)) == 3)
			settings["trick_%d" % (i + 1)] = 0 if taken else 3
	if bool(cf.get_value("settings", "classic_whips", false)) and not cf.has_section_key("settings", "classic_air"):
		settings["classic_air"] = true      # (Classic whips, one build long, grew into this)
	# saved on Ultra before Lighting existed: Ultra now includes it
	if int(settings.get("gfx_preset", 0)) == 3 and not cf.has_section_key("settings", "gfx_light"):
		settings["gfx_light"] = 1
	# saved on Ultra before it used TAA: MSAA 8x and no LOD at all become TAA and half-pixel LOD
	# (smoother foliage, and the time it saves pays for the rest of Ultra)
	if int(settings.get("gfx_preset", 0)) == 3 and int(settings.get("gfx_aa", 0)) == 3 \
			and not cf.has_section_key("settings", "gfx_ultra2"):
		settings["gfx_aa"] = Graphics.AA_TAA
		if is_equal_approx(float(settings.get("gfx_scale", 1.0)), 1.0):
			settings["gfx_scale"] = 1.25
	settings["gfx_ultra2"] = true
	# saved on Medium before it used SMAA: MSAA 2x cost ~6 ms a frame on an Intel HD 620, SMAA
	# ~2 ms, and it looks about the same
	if int(settings.get("gfx_preset", 0)) == 1 and int(settings.get("gfx_aa", 0)) == 1 \
			and not cf.has_section_key("settings", "gfx_med2"):
		settings["gfx_aa"] = Graphics.AA_SMAA
	settings["gfx_med2"] = true
	# Before Laptop was added, 4 meant Custom. Preserve custom values and migrate stock Low/Medium once on the HD 620.
	if not cf.has_section_key("settings", "gfx_has_laptop"):
		if int(settings.gfx_preset) == Graphics.LAPTOP and cf.has_section_key("settings", "gfx_preset"):
			settings.gfx_preset = Graphics.PRESETS.size()
		settings.gfx_laptop = int(settings.gfx_preset) == Graphics.LAPTOP
		var previous := int(settings.gfx_preset)
		if not OS.has_feature("web") and Graphics.laptop_default() and previous in [0, 1]:
			var stock: Dictionary = Graphics.PRESET_VALUES[previous]
			if stock.keys().all(func(k: String) -> bool: return is_equal_approx(float(settings[k]), float(stock[k]))):
				Graphics.use_preset(settings, Graphics.LAPTOP)
				if previous == 0 and int(settings.gfx_style) == 0:
					settings.gfx_style = 1
	settings["gfx_renderer"] = maxi(Graphics.renderer_choice(), 0)     # (the file is what counts)
