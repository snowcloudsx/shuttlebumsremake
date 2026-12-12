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
signal leaderboard_requested            # race.gd
signal race_requested(on: bool)         # race mode on / off (main.gd)
signal look_changed                     # the Garage closed: outfit / paint may be new (Net)

const LANDING_EDGE := preload("res://scripts/landing_edge.gdshader")

const HINTS_FOR := 10.0          # seconds the control hints stay up at the start of a run

var settings := {
	"cam_distance": 4.3, "cam_height": 1.6, "fov": 70.0, "fisheye": 0.3, "head_look": 1,
	"ride_motion": 0.8, "ride_volume": 0.8, "amb_volume": 0.7, "music_volume": 0.5,
	"steer_sens": 1.0, "whip_strength": 1.0, "pop_strength": 1.0,
	"invert_lean": false, "show_controls": true, "show_telemetry": false,
	"qe_whips": true, "air_controls": true, "legacy_turning": false, "ghost": true, "online": true, "show_riders": true,
	"web_quality": 0, "vibration": true, "auto_update": true, "dust_roost": true,
}

## True while the player is using a controller (last input came from a pad): the key hints
## show pad buttons. Starts true when a pad is plugged in.
var pad_active := Input.get_connected_joypads().size() > 0
var tracing := false             # a traced Workshop test ride: show "Keep line"

## Set by main; telemetry reads speed / lean / steer / air time / grounded from it.
var bike: Bike
var map_name := ""

var _controls: HBoxContainer
var _controls_t := 0.0
var _crash: Label
var _telemetry: Label
var _telemetry_box: PanelContainer
var _gauges: Gauges
var _menu: PanelContainer
var _pause_page: VBoxContainer
var _settings_page: VBoxContainer
var _stats: Array[Label] = []     # time, top speed, distance, longest air
var _pause_map: Label
var _first_button: Button
var _settings_button: Button
var _settings_back: Button
var _watch_replay: Button
var _route_button: Button
var _race_button: Button
var _leaderboard_button: Button
var _race_available := false
var _race_active := false
var _race_ranked := false
var _main: MainMenu
var _settings_from_main := false
var _garage: Garage
var _body_editor: BodyEditor
var _rollers_available := false
var _impact_screen: ColorRect
var _impact_material: ShaderMaterial
var _impact := 0.0
var _impact_warmup := 0
var _run_time := 0.0
var _top_speed := 0.0
var _distance := 0.0
var _longest_air := 0.0
var _telemetry_delay := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings.merge(Graphics.defaults(OS.has_feature("web")))
	settings.merge(Weather.defaults())
	settings.merge({"ed_fly_speed": 14.0, "ed_look_sens": 1.0, "ed_invert": false,
		"ed_fov": 70.0, "ed_start_fly": false, "cam_mode": 0})
	_load()
	_impact_screen = ColorRect.new()
	_impact_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_impact_screen.hide()
	_impact_material = ShaderMaterial.new()
	_impact_material.shader = LANDING_EDGE
	_impact_screen.material = _impact_material
	add_child(_impact_screen)
	_impact_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if OS.has_feature("web"):
		_impact_warmup = 3
		_impact_screen.show()
	# control hints: one row of key caps, bottom right, faded out a few seconds into a run
	_controls = HBoxContainer.new()
	_controls.add_theme_constant_override("separation", 6)
	_controls.alignment = BoxContainer.ALIGNMENT_END
	_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_controls)
	_controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_controls.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_controls.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_controls.offset_right = -20
	_controls.offset_bottom = -20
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
	_gauges = Gauges.new()
	add_child(_gauges)
	var touch := DisplayServer.is_touchscreen_available() or OS.get_cmdline_user_args().has("--touch")
	_gauges.set_anchors_preset(
		Control.PRESET_CENTER_BOTTOM if touch else Control.PRESET_BOTTOM_LEFT)
	_gauges.offset_left = -_gauges.size.x * 0.5 if touch else 16.0
	_gauges.offset_right = _gauges.offset_left + _gauges.size.x
	_gauges.offset_top = -_gauges.size.y - 12.0
	_gauges.offset_bottom = -12.0
	if not InputMap.has_action("telemetry"):
		InputMap.add_action("telemetry")
		var k := InputEventKey.new()
		k.physical_keycode = KEY_T
		InputMap.action_add_event("telemetry", k)
		var j := InputEventJoypadButton.new()
		j.button_index = JOY_BUTTON_RIGHT_STICK
		InputMap.action_add_event("telemetry", j)
	_crash = _label("", 20)
	_crash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crash.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_crash.offset_left = -400
	_crash.offset_right = 400
	_crash.offset_top = 90
	_crash.visible = false
	add_child(_crash)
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


## B on the pause menu: settings page -> pause page -> back to riding.
func menu_back() -> void:
	if not _menu.visible:
		return
	if _settings_page.visible:
		_show_settings(false)
	else:
		toggle_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("telemetry") and not is_menu_open():
		settings["show_telemetry"] = not settings["show_telemetry"]
		_apply_visibility()
		_save()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# the crash line ("Hit the ground - Y / R to reset") stays behind menus, not on top of them
	_crash.visible = _crash.text != "" and not is_menu_open()
	if not visible:
		return
	if _impact_warmup > 0:
		_impact_warmup -= 1
	elif _impact_screen.visible:
		_impact *= exp(-9.5 * delta)
		_impact_material.set_shader_parameter("impact", _impact * float(settings["ride_motion"]))
		if _impact < 0.008 or float(settings["ride_motion"]) <= 0.0:
			_impact_screen.hide()
	if is_instance_valid(bike):
		var travel := bike.suspension_travel()
		var beta_air := bike.beta_whip and bike.since_ground > 0.08 and not bike.is_crashed
		_gauges.front_label = "FRONT" if beta_air else "STEER"
		_gauges.rear_label = "REAR" if beta_air else "BODY"
		_gauges.show_state(bike.speed * 3.6, bike.in_steer, bike.in_rear_whip if beta_air else bike.in_whip,
			travel.x, travel.y, bike.is_crashed, bike.in_brake - bike.in_throttle, bike.in_pitch)
	if _controls.visible:
		if not get_tree().paused:
			_controls_t += delta
		var fade := clampf((HINTS_FOR - _controls_t) / 1.5, 0.0, 1.0)
		_controls.modulate.a = 0.0 if _menu.visible else fade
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


func show_crash(msg: String) -> void:
	_crash.text = msg
	_crash.visible = msg != ""


## True while the pause menu, its settings page or the main menu is up.
func is_menu_open() -> bool:
	return _menu.visible or is_main_menu_open()


func is_main_menu_open() -> bool:
	return (_main != null and _main.visible) or _garage != null or _body_editor != null


## Title screen: pauses the world behind it and hides the ride HUD.
func show_main_menu(rollers_available := _rollers_available) -> void:
	_rollers_available = rollers_available
	_menu.hide()
	get_tree().paused = true
	_main.map_name = map_name
	_main.open(rollers_available)
	_set_ride_hud(false)


## Esc / B on the main menu: closes settings if open over it, otherwise does nothing.
func main_menu_back() -> void:
	if _garage:
		_garage.back()
	elif _body_editor:
		_body_editor.back()
	elif _settings_from_main:
		_show_settings(false)


## Main: leave the home screen for a ride started elsewhere (Join from Multiplayer / Friends).
func leave_main_menu() -> void:
	if is_main_menu_open():
		_leave_main_menu()


func _leave_main_menu() -> void:
	_main.hide()
	_menu.hide()
	get_tree().paused = false
	_set_ride_hud(true)
	_save()


func _set_ride_hud(on: bool) -> void:
	_gauges.visible = on
	_crash.modulate.a = 1.0 if on else 0.0
	_apply_visibility()
	if not on:
		_controls.hide()
		_telemetry_box.hide()


func _build_main_menu() -> void:
	_main = MainMenu.new()
	_main.map_name = map_name
	_main.hide()
	add_child(_main)
	move_child(_main, _menu.get_parent().get_index())   # under the settings panel
	_main.ride_pressed.connect(func() -> void:
		_leave_main_menu()
		ride_requested.emit(false))
	_main.race_pressed.connect(func() -> void:
		_leave_main_menu()
		race_requested.emit(true))
	_main.community_pressed.connect(func() -> void: community_requested.emit("maps"))
	_main.multiplayer_pressed.connect(func() -> void: community_requested.emit("multiplayer"))
	_main.profile_pressed.connect(func() -> void: community_requested.emit("profile"))
	_main.settings_pressed.connect(func() -> void:
		_settings_from_main = true
		_main.set_interactive(false)
		_menu.show()
		_show_settings(true))
	_main.quit_pressed.connect(func() -> void: get_tree().quit())
	_main.garage_pressed.connect(_open_garage)


func _open_garage() -> void:
	if _garage or bike == null:
		return
	_main.hide()
	_garage = Garage.new(bike)
	add_child(_garage)
	_garage.closed.connect(func() -> void:
		look_changed.emit()
		_garage.queue_free()
		_garage = null
		_main.open(_rollers_available)
		_main.focus_row("GARAGE"))
	_garage.body_requested.connect(func() -> void:
		# Garage > Rider > Body position: swap the garage for the pose editor
		_garage.queue_free()
		_garage = null
		_open_body_editor())


## Body position (Garage > Rider): the pose editor over the frozen rider.
func _open_body_editor() -> void:
	if _body_editor or bike == null:
		return
	_main.hide()
	_body_editor = BodyEditor.new(bike)
	add_child(_body_editor)
	_body_editor.closed.connect(func() -> void:
		_body_editor.queue_free()
		_body_editor = null
		_open_garage())


func show_landing(load: float) -> void:
	_impact = maxf(_impact, smoothstep(1.6, 10.0, load))
	if _impact > 0.008 and float(settings["ride_motion"]) > 0.0:
		_impact_material.set_shader_parameter("impact", _impact * float(settings["ride_motion"]))
		_impact_screen.show()


## After Community closes: the profile button's name / friends line may have changed.
func refresh_profile() -> void:
	if _main:
		_main.update_profile()


func set_replay_available(available: bool) -> void:
	_watch_replay.disabled = not available


func set_roller_route(available: bool, selected: bool) -> void:
	_rollers_available = available
	_route_button.visible = available
	_route_button.text = "Start main line" if selected else "Start roller line"


## Main: whether this map has a track, whether race mode is on, and whether it has a leaderboard.
func set_race(available: bool, active: bool, ranked: bool) -> void:
	_race_available = available
	_race_active = active
	_race_ranked = ranked
	_race_button.visible = available
	_race_button.text = "Leave race mode" if active else "Race mode"
	_leaderboard_button.visible = available and ranked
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
	_impact = 0.0
	_impact_screen.visible = _impact_warmup > 0
	_run_time = 0.0
	_top_speed = 0.0
	_distance = 0.0
	_longest_air = 0.0
	_controls_t = 0.0


func toggle_menu() -> void:
	if is_main_menu_open():
		_leave_main_menu()
		return
	_menu.visible = not _menu.visible
	get_tree().paused = _menu.visible
	if _menu.visible:
		_stats[0].text = "%d:%02d" % [floori(_run_time / 60.0), int(_run_time) % 60]
		_stats[1].text = "%.0f" % _top_speed
		_stats[2].text = "%.0f m" % _distance if _distance < 1000.0 else "%.1f km" % (_distance / 1000.0)
		_stats[3].text = "%.1f s" % _longest_air
		_pause_map.text = map_name.to_upper()
		_show_settings(false)
		_first_button.grab_focus()
	else:
		_save()
		_controls_t = 0.0


func _show_settings(open: bool) -> void:
	if not open and _settings_from_main:
		_settings_from_main = false
		_menu.hide()
		_save()
		_main.open(_rollers_available)
		return
	_pause_page.visible = not open
	_settings_page.visible = open
	_menu.reset_size()
	if open:
		# controller: start on the first setting (top left), not on Back at the bottom
		var first := _first_focusable(_settings_page)
		(first if first else _settings_back).grab_focus()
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
		_first_button.grab_focus()


func _build_menu() -> void:
	_menu = PanelContainer.new()
	_menu.theme = UiStyle.theme()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.add_child(_menu)

	# ---- pause page: title, map, this run's numbers, then the actions
	_pause_page = VBoxContainer.new()
	_pause_page.add_theme_constant_override("separation", 6)
	_pause_page.custom_minimum_size = Vector2(440, 0)
	_menu.add_child(_pause_page)
	_pause_page.add_child(UiStyle.heading("PAUSED", 46))
	_pause_map = UiStyle.label(map_name.to_upper(), 14, UiStyle.ORANGE)
	_pause_page.add_child(_pause_map)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 0)
	for name: String in ["Time", "Top km/h", "Distance", "Longest air"]:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		var v := UiStyle.label("-", 24, Color.WHITE)
		cell.add_child(v)
		cell.add_child(UiStyle.label(name.to_upper(), 11, UiStyle.DIM))
		stats.add_child(cell)
		_stats.append(v)
	var stats_box := MarginContainer.new()
	stats_box.add_theme_constant_override("margin_top", 14)
	stats_box.add_theme_constant_override("margin_bottom", 14)
	stats_box.add_child(stats)
	_pause_page.add_child(stats_box)
	_first_button = _menu_button(_pause_page, "Resume", toggle_menu)
	_menu_button(_pause_page, "Restart run", func() -> void:
		toggle_menu()
		reset_requested.emit())
	_watch_replay = _menu_button(_pause_page, "Watch replay", func() -> void: replay_requested.emit())
	_watch_replay.disabled = true
	_route_button = _menu_button(_pause_page, "", func() -> void: route_requested.emit())
	_route_button.hide()
	_race_button = _menu_button(_pause_page, "Race mode", func() -> void:
		toggle_menu()
		race_requested.emit(not _race_active))
	_race_button.hide()
	_leaderboard_button = _menu_button(_pause_page, "Leaderboard", func() -> void: leaderboard_requested.emit())
	_leaderboard_button.hide()
	_menu_button(_pause_page, "Trail Workshop", func() -> void: editor_requested.emit())
	_menu_button(_pause_page, "Community maps", func() -> void: community_requested.emit("maps"))
	_settings_button = _menu_button(_pause_page, "Settings", _show_settings.bind(true))
	_menu_button(_pause_page, "Main menu", func() -> void: main_menu_requested.emit()).theme_type_variation = "ButtonDark"
	if OS.get_name() != "Web":
		_menu_button(_pause_page, "Quit", func() -> void: get_tree().quit()).theme_type_variation = "ButtonDark"
	UiStyle.add_pointer(_menu)

	# ---- settings page: three columns of sections
	_settings_page = VBoxContainer.new()
	_settings_page.add_theme_constant_override("separation", 10)
	_menu.add_child(_settings_page)
	_settings_page.add_child(UiStyle.heading("SETTINGS", 38))
	# (the back button below returns to whichever menu opened settings)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	_settings_page.add_child(cols)
	var left := _column(cols)
	var mid := _column(cols)
	var right := _column(cols)

	left.add_child(UiStyle.section("Camera"))
	_slider(left, "Distance", "cam_distance", 2.5, 9.0, 0.1)
	_slider(left, "Height", "cam_height", 0.5, 4.0, 0.1)
	_slider(left, "Field of view", "fov", 50.0, 100.0, 1.0)
	_slider(left, "Camera motion", "ride_motion", 0.0, 1.0, 0.05)
	_slider(left, "Helmet cam fisheye", "fisheye", 0.0, 0.4, 0.05)
	_option(left, "Head movement", "head_look", HeadCam.LOOK_MODES, func(_i: int) -> void: pass)
	left.add_child(UiStyle.section("Sound"))
	_slider(left, "Ride volume", "ride_volume", 0.0, 1.0, 0.05)
	_slider(left, "Ambience", "amb_volume", 0.0, 1.0, 0.05)
	_slider(left, "Music", "music_volume", 0.0, 1.0, 0.05)
	left.add_child(UiStyle.section("Riding"))
	_slider(left, "Steering", "steer_sens", 0.4, 1.6, 0.05)
	_slider(left, "Whip strength", "whip_strength", 0.4, 1.6, 0.05)
	_slider(left, "Pop strength", "pop_strength", 0.5, 1.6, 0.05)
	_check(left, "Invert lean (back / forward)", "invert_lean")
	_check(left, "Q / E whips (LB / RB)", "qe_whips")
	_check(left, "Controller vibration", "vibration")
	_check(left, "Front / rear air controls", "air_controls")
	_check(left, "Legacy turning (slower, before the Dec 11 update)", "legacy_turning")
	_check(left, "Show control hints", "show_controls")
	_check(left, "Show ghost in timed runs", "ghost")
	_check(left, "Show telemetry (T / R stick click)", "show_telemetry")
	if OS.has_feature("pc") and not OS.has_feature("web"):
		_check(left, "Auto-update (new versions download in the background)", "auto_update")
	left.add_child(UiStyle.section("Multiplayer"))
	_check(left, "Ride online with others (signed in)", "online")
	_check(left, "Show other riders", "show_riders")

	_build_graphics(mid)
	if OS.has_feature("web"):
		_add_web_quality(mid)
	_build_park(mid)

	_build_weather(right)

	var back_row := HBoxContainer.new()
	back_row.alignment = BoxContainer.ALIGNMENT_END
	_settings_back = Button.new()
	_settings_back.text = "BACK"
	_settings_back.custom_minimum_size = Vector2(200, 40)
	_settings_back.pressed.connect(_show_settings.bind(false))
	back_row.add_child(_settings_back)
	_settings_page.add_child(back_row)
	_settings_page.hide()
	_menu.hide()


func _column(parent: Control) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.custom_minimum_size = Vector2(340, 0)
	parent.add_child(v)
	return v


func _menu_button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.custom_minimum_size.y = 44
	b.add_theme_font_size_override("font_size", 23)
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			b.grab_focus())
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# ------------------------------------------------------------------ physics test park
# (third-claude; the park itself lives in physics_park.gd, main.gd spawns the rider there)

func _build_park(parent: Control) -> void:
	parent.add_child(UiStyle.section("Physics test park"))
	var row := HBoxContainer.new()
	var stations := OptionButton.new()
	for t: String in PhysicsPark.station_titles():
		stations.add_item(t)
	stations.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(stations)
	var go := Button.new()
	go.text = "Ride it"
	go.pressed.connect(func() -> void: _go_park(stations.selected))
	row.add_child(go)
	parent.add_child(row)


## Close whatever menu Settings was opened from and send the rider to a park station.
func _go_park(station: int) -> void:
	_settings_from_main = false
	_settings_page.hide()
	_pause_page.show()
	if _main.visible:
		_main.set_interactive(true)
		_leave_main_menu()
	else:
		_menu.hide()
		get_tree().paused = false
		_save()
	park_requested.emit(station)


func _add_web_quality(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.add_child(_row_label("Web rendering"))
	var options := OptionButton.new()
	for label in ["Performance", "Balanced", "Native resolution"]:
		options.add_item(label)
	options.select(clampi(int(settings["web_quality"]), 0, 2))
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(options)
	parent.add_child(row)
	options.item_selected.connect(func(index: int) -> void:
		settings["web_quality"] = index
		settings_changed.emit())


# ------------------------------------------------------------------ graphics settings

var _gfx_options := {}      # settings key -> OptionButton (refreshed when a preset is picked)
var _gfx_scale: HSlider


func _build_graphics(parent: Control) -> void:
	var web := OS.has_feature("web")
	parent.add_child(UiStyle.section("Graphics"))
	# Realistic: filmic light and colour, surface detail (+ ambient occlusion, finer shadows on desktop)
	_option(parent, "Graphics style", "gfx_style", Graphics.STYLES, func(_i: int) -> void: pass)
	var presets: Array = Graphics.PRESETS.duplicate()
	presets.append("Custom")
	_option(parent, "Quality preset", "gfx_preset", presets, func(i: int) -> void:
		if i < Graphics.PRESETS.size():
			Graphics.use_preset(settings, i)
			_refresh_graphics())
	if not web:
		_gfx_scale = _slider(parent, "Render scale", "gfx_scale", 0.5, 1.0, 0.05, true)
	_option(parent, "Anti-aliasing", "gfx_aa", Graphics.AA, _gfx_custom)
	_option(parent, "View distance", "gfx_view", Graphics.VIEW, _gfx_custom)
	_check(parent, "Dust roosts (spray off the rear tyre in hard turns)", "dust_roost")
	_option(parent, "Level of detail", "gfx_lod", Graphics.LOD, _gfx_custom)
	_option(parent, "Shadows", "gfx_shadows", Graphics.SHADOWS, _gfx_custom)
	if not web:
		_check(parent, "VSync", "gfx_vsync")
		_option(parent, "FPS limit", "gfx_fps", Graphics.FPS, func(_i: int) -> void: pass)


func _gfx_custom(_i := 0) -> void:
	settings["gfx_preset"] = Graphics.PRESETS.size()
	_refresh_graphics()


# ------------------------------------------------------------------ weather + editor camera
# (added by an earlier session; Weather lives in weather.gd, the editor camera in build_mode.gd)

var _w_sliders := {}        # key -> [HSlider, value Label, format Callable]
var _w_preset: OptionButton
var _w_lightning: CheckBox
var _view_option: OptionButton


## Keeps the menu in step when the view is switched with V while riding.
func sync_camera_view() -> void:
	if _view_option:
		_view_option.select(clampi(int(settings["cam_mode"]), 0, _view_option.item_count - 1))
	_save()


func _build_weather(parent: Control) -> void:
	parent.add_child(UiStyle.section("Weather"))
	var row := HBoxContainer.new()
	var l := _row_label("Preset")
	row.add_child(l)
	_w_preset = OptionButton.new()
	for p: String in Weather.PRESETS:
		_w_preset.add_item(p)
	_w_preset.add_item("Custom")
	_w_preset.select(clampi(int(settings["w_preset"]), 0, Weather.PRESETS.size()))
	_w_preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_w_preset.item_selected.connect(func(i: int) -> void:
		if i < Weather.PRESETS.size():
			Weather.use_preset(settings, i)
			_refresh_weather()
		settings["w_preset"] = i
		settings_changed.emit())
	row.add_child(_w_preset)
	parent.add_child(row)
	var clock := func(v: float) -> String: return "%02d:%02d" % [int(v) % 24, int(fmod(v, 1.0) * 60.0)]
	var pct := func(v: float) -> String: return "%d%%" % roundi(v * 100.0)
	_w_slider(parent, "Time of day", "w_time", 0.0, 24.0, 0.25, clock, false)
	_w_slider(parent, "Time speed", "w_speed", 0.0, 600.0, 10.0,
		func(v: float) -> String: return "paused" if v <= 0.0 else "%d×" % roundi(v), false)
	_w_slider(parent, "Clouds", "w_clouds", 0.0, 1.0, 0.05, pct, true)
	_w_slider(parent, "Rain", "w_rain", 0.0, 1.0, 0.05, pct, true)
	_w_slider(parent, "Snow", "w_snow", 0.0, 1.0, 0.05, pct, true)
	_w_slider(parent, "Fog", "w_fog", 0.0, 1.0, 0.05, pct, true)
	_w_slider(parent, "Wind", "w_wind", 0.0, 1.0, 0.05, pct, true)
	_w_lightning = CheckBox.new()
	_w_lightning.text = "Lightning (with rain)"
	_w_lightning.button_pressed = settings["w_lightning"]
	_w_lightning.toggled.connect(func(on: bool) -> void:
		settings["w_lightning"] = on
		_weather_custom()
		settings_changed.emit())
	parent.add_child(_w_lightning)
	var sky_row := HBoxContainer.new()
	var sl := _row_label("Sky colour")
	sky_row.add_child(sl)
	var sky := OptionButton.new()
	for c: String in Weather.SKY_COLOURS:
		sky.add_item(c)
	sky.select(clampi(int(settings["w_sky"]), 0, Weather.SKY_COLOURS.size() - 1))
	sky.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sky.item_selected.connect(func(i: int) -> void:
		settings["w_sky"] = i
		settings_changed.emit())
	sky_row.add_child(sky)
	parent.add_child(sky_row)
	_w_slider(parent, "Sky colour strength", "w_sky_amt", 0.0, 1.0, 0.05, pct, false)

	var view_row := HBoxContainer.new()
	var vl := _row_label("Camera view (V)")
	view_row.add_child(vl)
	_view_option = OptionButton.new()
	for n: String in ChaseCam.MODE_NAMES:
		_view_option.add_item(n)
	_view_option.select(clampi(int(settings["cam_mode"]), 0, ChaseCam.MODE_NAMES.size() - 1))
	_view_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view_option.item_selected.connect(func(i: int) -> void:
		settings["cam_mode"] = i
		settings_changed.emit())
	view_row.add_child(_view_option)
	parent.add_child(view_row)

	parent.add_child(UiStyle.section("Editor camera"))
	_w_slider(parent, "Fly speed", "ed_fly_speed", 3.0, 60.0, 1.0,
		func(v: float) -> String: return "%d m/s" % roundi(v), false)
	_w_slider(parent, "Look sensitivity", "ed_look_sens", 0.3, 2.5, 0.05,
		func(v: float) -> String: return "%.2f" % v, false)
	_w_slider(parent, "Field of view", "ed_fov", 40.0, 100.0, 1.0,
		func(v: float) -> String: return "%d°" % roundi(v), false)
	_check(parent, "Invert look up / down", "ed_invert")
	_check(parent, "Start the editor in fly mode", "ed_start_fly")


func _w_slider(parent: Control, text: String, key: String, lo: float, hi: float, step: float,
		fmt: Callable, weather: bool) -> void:
	var row := HBoxContainer.new()
	row.add_child(_row_label(text))
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(settings[key])
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var val := _value_label(fmt.call(float(settings[key])))
	s.value_changed.connect(func(x: float) -> void:
		settings[key] = x
		val.text = fmt.call(x)
		if weather:
			_weather_custom()
		settings_changed.emit())
	row.add_child(s)
	row.add_child(val)
	parent.add_child(row)
	_w_sliders[key] = [s, val, fmt]


func _weather_custom() -> void:
	settings["w_preset"] = Weather.PRESETS.size()
	if _w_preset:
		_w_preset.select(Weather.PRESETS.size())


func _refresh_weather() -> void:
	for key: String in _w_sliders:
		var entry: Array = _w_sliders[key]
		(entry[0] as HSlider).set_value_no_signal(float(settings[key]))
		(entry[1] as Label).text = (entry[2] as Callable).call(float(settings[key]))
	_w_lightning.set_pressed_no_signal(settings["w_lightning"])


func _refresh_graphics() -> void:
	for k: String in _gfx_options:
		(_gfx_options[k] as OptionButton).select(int(settings[k]))
	if _gfx_scale:
		_gfx_scale.set_value_no_signal(float(settings["gfx_scale"]))
		_gfx_scale.value_changed.emit(_gfx_scale.value)


func _option(parent: Control, text: String, key: String, items: Array, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_child(_row_label(text))
	var ob := OptionButton.new()
	for it: String in items:
		ob.add_item(it)
	ob.select(clampi(int(settings[key]), 0, items.size() - 1))
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.item_selected.connect(func(i: int) -> void:
		settings[key] = i
		on_change.call(i)
		settings_changed.emit())
	row.add_child(ob)
	parent.add_child(row)
	_gfx_options[key] = ob


func _slider(parent: Control, text: String, key: String, lo: float, hi: float, step: float, gfx := false) -> HSlider:
	var row := HBoxContainer.new()
	row.add_child(_row_label(text))
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = settings[key]
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var val := _value_label("%.2f" % settings[key])
	s.value_changed.connect(func(x: float) -> void:
		var changed := not is_equal_approx(float(settings[key]), x)
		settings[key] = x
		val.text = "%.2f" % x
		if gfx and changed:
			_gfx_custom()
		settings_changed.emit())
	row.add_child(s)
	row.add_child(val)
	parent.add_child(row)
	return s


func _row_label(text: String) -> Label:
	var l := UiStyle.label(text, 15)
	l.custom_minimum_size = Vector2(140, 0)
	return l


func _value_label(text: String) -> Label:
	var l := UiStyle.label(text, 14, UiStyle.DIM)
	l.custom_minimum_size = Vector2(56, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


func _check(parent: Control, text: String, key: String) -> void:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = settings[key]
	c.toggled.connect(func(on: bool) -> void:
		settings[key] = on
		_apply_visibility()
		settings_changed.emit())
	parent.add_child(c)


func _apply_visibility() -> void:
	if _controls:
		_build_hints()
		var touch := DisplayServer.is_touchscreen_available() or OS.get_cmdline_user_args().has("--touch")
		_controls.visible = settings["show_controls"] and not touch
	if _telemetry_box:
		_telemetry_box.visible = settings["show_telemetry"]


## The key caps for the current input device and air-control scheme.
func _net_online() -> bool:
	var n := get_parent().get("net") as Net if get_parent() else null
	return n != null and n.state == Net.State.ONLINE


func _build_hints() -> void:
	for c in _controls.get_children():
		_controls.remove_child(c)
		c.queue_free()
	var beta := bool(settings["air_controls"])
	var list: Array
	if pad_active:
		list = [["RT LT", "Pedal / brake"], ["L stick", "Steer"], ["A", "Pop"],
			["R stick", "Rear / pitch" if beta else "Lean / whip"]]
		if bool(settings["qe_whips"]):
			list.append(["LB RB", "Whip"])
		if tracing:
			list.append(["D-pad left", "Keep line"])
		list.append_array([["Y", "Reset"], ["D-pad up", "Camera"], ["D-pad down", "Starts"]])
		if _net_online():
			list.append(["D-pad right", "Chat (hold: riders)"])
		list.append_array([["Back", "Workshop"], ["Start", "Menu"]])
		for e: Array in list:
			e[0] = Pad.glyphs(e[0])
	else:
		list = [["W S", "Pedal / brake"], ["A D", "Steer"], ["Space", "Pop"],
			["Arrows", "Rear / pitch" if beta else "Lean / whip"]]
		if bool(settings["qe_whips"]):
			list.append(["Q E", "Whip"])
		if tracing:
			list.append(["K", "Keep line"])
		list.append_array([["R", "Reset"], ["G", "Starts"], ["B", "Workshop"], ["Esc", "Menu"]])
	for e: Array in list:
		_controls.add_child(UiStyle.chip(e[0]))
		var l := UiStyle.shadow(UiStyle.label(e[1], 13))
		_controls.add_child(l)
		var gap := Control.new()
		gap.custom_minimum_size.x = 6
		_controls.add_child(gap)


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
