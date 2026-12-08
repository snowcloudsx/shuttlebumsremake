class_name Hud
extends CanvasLayer
## Ride gauges, telemetry, crash message and pause menu.

signal reset_requested
signal settings_changed
signal replay_requested
signal route_requested
signal editor_requested
signal community_requested
signal ride_requested(rollers: bool)
signal main_menu_requested
signal park_requested(station: int)      # Settings > Physics test park (physics_park.gd)

const LANDING_EDGE := preload("res://scripts/landing_edge.gdshader")

const RIDE_CONTROLS := "W / S (RT / LT) - pedal / brake\nA / D (left stick) - steer / lean\n"
const CLASSIC_AIR := "A / D - spin in air\nArrows (right stick) - lean and whip\n"
const BETA_AIR := "In air: A / D aims the fork, W / S dips / lifts the nose\nLeft / Right swings the rear, Up / Down tucks / drops it\n"
const OTHER_CONTROLS := "Space (A) - hold to load, release to pop\nR (Y) - reset\nB (Select) - trail builder\nT (R3) - telemetry\nMenu (Start / Esc) settings"

var settings := {
	"cam_distance": 4.3, "cam_height": 1.6, "fov": 70.0,
	"ride_motion": 0.8, "ride_volume": 0.8, "amb_volume": 0.7,
	"steer_sens": 1.0, "whip_strength": 1.0, "pop_strength": 1.0,
	"invert_lean": false, "show_controls": true, "show_telemetry": not OS.has_feature("web"),
	"qe_whips": true, "beta_whip": false,
	"web_quality": 0,
}

## Set by main; telemetry reads speed / lean / steer / air time / grounded from it.
var bike: Bike
var map_name := ""

var _controls: Label
var _crash: Label
var _telemetry: Label
var _gauges: Gauges
var _menu: PanelContainer
var _pause_page: VBoxContainer
var _settings_page: VBoxContainer
var _run_summary: Label
var _first_button: Button
var _settings_button: Button
var _settings_back: Button
var _watch_replay: Button
var _route_button: Button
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
	_controls = _label("", 11)
	_controls.position = Vector2(8, 6)
	_controls.modulate = Color(1, 1, 1, 0.85)
	add_child(_controls)
	_telemetry = _label("", 12)
	_telemetry.position = Vector2(8, 6)
	_telemetry.add_theme_color_override("font_color", Color(0.85, 1.0, 0.85))
	add_child(_telemetry)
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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("telemetry") and not is_menu_open():
		settings["show_telemetry"] = not settings["show_telemetry"]
		_apply_visibility()
		_save()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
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
	_telemetry_delay -= delta
	if not _telemetry.visible or _telemetry_delay > 0.0:
		return
	_telemetry_delay = 0.1
	_telemetry.position.y = 6.0 + (_controls.size.y + 8.0 if _controls.visible else 0.0)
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
		_telemetry.hide()


func _build_main_menu() -> void:
	_main = MainMenu.new()
	_main.map_name = map_name
	_main.hide()
	add_child(_main)
	move_child(_main, _menu.get_parent().get_index())   # under the settings panel
	_main.ride_pressed.connect(func() -> void:
		_leave_main_menu()
		ride_requested.emit(false))
	_main.rollers_pressed.connect(func() -> void:
		_leave_main_menu()
		ride_requested.emit(true))
	_main.workshop_pressed.connect(func() -> void:
		# main.gd's editor hook expects a menu to be open; it closes it via toggle_menu()
		editor_requested.emit())
	_main.settings_pressed.connect(func() -> void:
		_settings_from_main = true
		_main.set_interactive(false)
		_menu.show()
		_show_settings(true))
	_main.quit_pressed.connect(func() -> void: get_tree().quit())
	_main.garage_pressed.connect(_open_garage)
	_main.body_pressed.connect(_open_body_editor)


func _open_garage() -> void:
	if _garage or bike == null:
		return
	_main.hide()
	_garage = Garage.new(bike)
	add_child(_garage)
	_garage.closed.connect(func() -> void:
		_garage.queue_free()
		_garage = null
		_main.open(_rollers_available)
		_main.focus_row("GARAGE"))


## BODY POSITION (main menu): the pose editor over the frozen rider.
func _open_body_editor() -> void:
	if _body_editor or bike == null:
		return
	_main.hide()
	_body_editor = BodyEditor.new(bike)
	add_child(_body_editor)
	_body_editor.closed.connect(func() -> void:
		_body_editor.queue_free()
		_body_editor = null
		_main.open(_rollers_available)
		_main.focus_row("BODY POSITION"))


func show_landing(load: float) -> void:
	_impact = maxf(_impact, smoothstep(1.6, 10.0, load))
	if _impact > 0.008 and float(settings["ride_motion"]) > 0.0:
		_impact_material.set_shader_parameter("impact", _impact * float(settings["ride_motion"]))
		_impact_screen.show()


func set_replay_available(available: bool) -> void:
	_watch_replay.disabled = not available


func set_roller_route(available: bool, selected: bool) -> void:
	_rollers_available = available
	_route_button.visible = available
	_route_button.text = "Start main line" if selected else "Start roller line"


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


func toggle_menu() -> void:
	if is_main_menu_open():
		_leave_main_menu()
		return
	_menu.visible = not _menu.visible
	get_tree().paused = _menu.visible
	if _menu.visible:
		_run_summary.text = "Time  %02d:%02d     Top speed  %.0f km/h\nDistance  %.0f m     Longest air  %.2f s" % [
			floori(_run_time / 60.0), int(_run_time) % 60, _top_speed, _distance, _longest_air]
		_show_settings(false)
		_first_button.grab_focus()
	else:
		_save()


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
		_settings_back.grab_focus()
	else:
		_settings_button.grab_focus()


func _build_menu() -> void:
	_menu = PanelContainer.new()
	_menu.custom_minimum_size = Vector2(380, 0)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.92)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(16)
	_menu.add_theme_stylebox_override("panel", sb)
	center.add_child(_menu)
	_pause_page = VBoxContainer.new()
	_pause_page.add_theme_constant_override("separation", 8)
	_menu.add_child(_pause_page)
	_pause_page.add_child(_label("Ride paused", 24))
	_pause_page.add_child(_label(map_name, 16))
	_run_summary = _label("", 15)
	_pause_page.add_child(_run_summary)
	var resume := Button.new()
	resume.text = "Resume"
	resume.pressed.connect(toggle_menu)
	_pause_page.add_child(resume)
	_first_button = resume
	var reset := Button.new()
	reset.text = "Restart run"
	reset.pressed.connect(func() -> void:
		toggle_menu()
		reset_requested.emit())
	_pause_page.add_child(reset)
	_watch_replay = Button.new()
	_watch_replay.text = "Watch replay"
	_watch_replay.disabled = true
	_watch_replay.pressed.connect(func() -> void: replay_requested.emit())
	_pause_page.add_child(_watch_replay)
	_route_button = Button.new()
	_route_button.hide()
	_route_button.pressed.connect(func() -> void: route_requested.emit())
	_pause_page.add_child(_route_button)
	var edit := Button.new()
	edit.text = "Trail Workshop"
	edit.pressed.connect(func() -> void: editor_requested.emit())
	_pause_page.add_child(edit)
	var community := Button.new()
	community.text = "Community maps & outfits"
	community.pressed.connect(func() -> void: community_requested.emit())
	_pause_page.add_child(community)
	_settings_button = Button.new()
	_settings_button.text = "Settings"
	_settings_button.pressed.connect(_show_settings.bind(true))
	_pause_page.add_child(_settings_button)
	var to_main := Button.new()
	to_main.text = "Main menu"
	to_main.pressed.connect(func() -> void: main_menu_requested.emit())
	_pause_page.add_child(to_main)
	if OS.get_name() != "Web":
		var quit := Button.new()
		quit.text = "Quit"
		quit.pressed.connect(func() -> void: get_tree().quit())
		_pause_page.add_child(quit)

	_settings_page = VBoxContainer.new()
	_settings_page.add_theme_constant_override("separation", 8)
	_menu.add_child(_settings_page)
	_settings_page.add_child(_label("Settings", 22))
	# (the back button below returns to whichever menu opened settings)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 28)
	_settings_page.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.custom_minimum_size = Vector2(380, 0)
	cols.add_child(left)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.custom_minimum_size = Vector2(360, 0)
	cols.add_child(right)
	_build_graphics(right)
	var third := VBoxContainer.new()
	third.add_theme_constant_override("separation", 8)
	third.custom_minimum_size = Vector2(340, 0)
	cols.add_child(third)
	_build_weather(third)
	_slider(left, "Camera distance", "cam_distance", 2.5, 9.0, 0.1)
	_slider(left, "Camera height", "cam_height", 0.5, 4.0, 0.1)
	_slider(left, "Field of view", "fov", 50.0, 100.0, 1.0)
	if OS.has_feature("web"):
		_add_web_quality(left)
	_slider(left, "Camera motion", "ride_motion", 0.0, 1.0, 0.05)
	_slider(left, "Ride volume", "ride_volume", 0.0, 1.0, 0.05)
	_slider(left, "Ambience volume", "amb_volume", 0.0, 1.0, 0.05)
	_slider(left, "Steering sensitivity", "steer_sens", 0.4, 1.6, 0.05)
	_slider(left, "Whip strength", "whip_strength", 0.4, 1.6, 0.05)
	_slider(left, "Pop strength", "pop_strength", 0.5, 1.6, 0.05)
	_check(left, "Invert lean (back / forward)", "invert_lean")
	_check(left, "Q / E whips", "qe_whips")
	_check(left, "Beta front / rear air controls", "beta_whip")
	_check(left, "Show controls", "show_controls")
	_check(left, "Show telemetry (T)", "show_telemetry")
	_build_park(left)
	_settings_back = Button.new()
	_settings_back.text = "Back"
	_settings_back.pressed.connect(_show_settings.bind(false))
	_settings_page.add_child(_settings_back)
	_settings_page.hide()
	_menu.hide()


# ------------------------------------------------------------------ physics test park
# (third-claude; the park itself lives in physics_park.gd, main.gd spawns the rider there)

func _build_park(parent: Control) -> void:
	parent.add_child(_label("Physics test park", 18))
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
	row.add_child(_label("Web rendering", 14))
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
	parent.add_child(_label("Graphics", 18))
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
	_option(parent, "Level of detail", "gfx_lod", Graphics.LOD, _gfx_custom)
	_option(parent, "Shadows", "gfx_shadows", Graphics.SHADOWS, _gfx_custom)
	if not web:
		_check(parent, "VSync", "gfx_vsync")
		_option(parent, "FPS limit", "gfx_fps", Graphics.FPS, func(_i: int) -> void: pass)


func _gfx_custom(_i := 0) -> void:
	settings["gfx_preset"] = Graphics.PRESETS.size()
	_refresh_graphics()


# ------------------------------------------------------------------ weather + editor camera
# (added by shuttlebumsremake-91; Weather lives in weather.gd, the editor camera in build_mode.gd)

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
	parent.add_child(_label("Weather", 18))
	var row := HBoxContainer.new()
	var l := _label("Preset", 14)
	l.custom_minimum_size = Vector2(130, 0)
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
	var sl := _label("Sky colour", 14)
	sl.custom_minimum_size = Vector2(130, 0)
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
	var vl := _label("Camera view (V)", 14)
	vl.custom_minimum_size = Vector2(130, 0)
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

	parent.add_child(_label("Editor camera", 18))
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
	var l := _label(text, 14)
	l.custom_minimum_size = Vector2(130, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(settings[key])
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var val := _label(fmt.call(float(settings[key])), 14)
	val.custom_minimum_size = Vector2(62, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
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
	var l := _label(text, 14)
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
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
	var l := _label(text, 14)
	l.custom_minimum_size = Vector2(170, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = settings[key]
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var val := _label("%.2f" % settings[key], 14)
	val.custom_minimum_size = Vector2(44, 0)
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
		var air: String = BETA_AIR if settings["beta_whip"] else CLASSIC_AIR
		var extra := "Q / E - classic whip\n" if bool(settings["qe_whips"]) else ""
		_controls.text = RIDE_CONTROLS + air + extra + OTHER_CONTROLS
		if OS.has_feature("web"):
			_controls.text = "W/S pedal & brake  ·  A/D steer  ·  Space pop\n" + air + extra + "R reset  ·  B workshop  ·  Esc menu"
		_controls.visible = settings["show_controls"]
	if _telemetry:
		_telemetry.visible = settings["show_telemetry"]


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
