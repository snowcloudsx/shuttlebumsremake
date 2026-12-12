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
var _settings_page: Control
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
	if _settings_page.visible:
		_show_settings(false)
	elif _menu.visible:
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
		_controls.modulate.a = 0.0 if is_menu_open() else fade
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
	return _menu.visible or _settings_page.visible or is_main_menu_open()


func is_main_menu_open() -> bool:
	return (_main != null and _main.visible) or _settings_from_main or _garage != null or _body_editor != null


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
	_settings_page.hide()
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
		_main.hide()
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
	if _settings_page.visible:
		_show_settings(false)
		return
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
		_settings_page.hide()
		_save()
		_main.open(_rollers_available)
		return
	_settings_page.visible = open
	_menu.visible = not open
	if open:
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
	_build_settings()
	_menu.hide()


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


# ------------------------------------------------------------------ settings page
# Full screen in the main menu's style: SETTINGS top left, the categories under it as plain text
# rows, and the picked category's settings to the right, one row each (name left, value right).
# The selected row lights up with the clay bar; a hint line under the list explains it.

const SET_ROW_H := 46.0
const SET_VALUE_W := 300.0
const SET_LEFT := 500.0

var _cat_rows: Array[Button] = []
var _cat_pages: Array[VBoxContainer] = []
var _cat := 0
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
	_set_scroll.offset_bottom = -120.0
	_settings_page.add_child(_set_scroll)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_scroll.add_child(pages)
	# the list starts level with the first category row
	list.item_rect_changed.connect(func() -> void: _set_scroll.offset_top = list.global_position.y - 2.0)
	_set_hint = UiStyle.shadow(UiStyle.label("", 17, UiStyle.DIM))
	_set_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_set_hint.anchor_top = 1.0
	_set_hint.anchor_bottom = 1.0
	_set_hint.offset_left = SET_LEFT + 18.0
	_set_hint.offset_right = SET_LEFT + 640.0
	_set_hint.offset_top = -104.0
	_set_hint.offset_bottom = -48.0
	_settings_page.add_child(_set_hint)

	var p := _category(list, pages, "RIDING", "How the bike handles")
	_slider(p, "Steering", "steer_sens", 0.4, 1.6, 0.05, false, _times)
	_slider(p, "Whip strength", "whip_strength", 0.4, 1.6, 0.05, false, _times)
	_slider(p, "Pop strength", "pop_strength", 0.5, 1.6, 0.05, false, _times)
	_toggle(p, "Invert lean", "invert_lean", "Push forward to lean back, pull back to lean forward.")
	_toggle(p, "Q / E whips", "qe_whips", "Whip with Q and E (LB and RB on a controller).")
	_toggle(p, "Front / rear air controls", "air_controls")
	_toggle(p, "Legacy turning", "legacy_turning", "The steadier handling from before December 11.")
	_toggle(p, "Controller vibration", "vibration")

	p = _category(list, pages, "CAMERA", "What you see while riding")
	_view_option = _option(p, "View", "cam_mode", ChaseCam.MODE_NAMES, func(_i: int) -> void: pass,
		"Switch views while riding with V.")
	_slider(p, "Distance", "cam_distance", 2.5, 9.0, 0.1, false, func(v: float) -> String: return "%.1f m" % v)
	_slider(p, "Height", "cam_height", 0.5, 4.0, 0.1, false, func(v: float) -> String: return "%.1f m" % v)
	_slider(p, "Field of view", "fov", 50.0, 100.0, 1.0, false, _degrees)
	_slider(p, "Camera motion", "ride_motion", 0.0, 1.0, 0.05, false, _percent,
		"Shake and sway from bumps and landings.")
	_slider(p, "Helmet cam fisheye", "fisheye", 0.0, 0.4, 0.05, false, _percent)
	_option(p, "Head movement", "head_look", HeadCam.LOOK_MODES, func(_i: int) -> void: pass)

	p = _category(list, pages, "GRAPHICS", "Looks and frame rate")
	_build_graphics(p)

	p = _category(list, pages, "WEATHER", "Sky, light and weather")
	_build_weather(p)

	p = _category(list, pages, "SOUND", "Volume")
	_slider(p, "Ride", "ride_volume", 0.0, 1.0, 0.05, false, _percent, "Tyres, freehub, suspension and wind.")
	_slider(p, "Ambience", "amb_volume", 0.0, 1.0, 0.05, false, _percent, "Birds, trees and weather.")
	_slider(p, "Music", "music_volume", 0.0, 1.0, 0.05, false, _percent, "Plays in the menus.")

	p = _category(list, pages, "SCREEN", "What shows while riding")
	_toggle(p, "Control hints", "show_controls", "The key hints at the start of a run.")
	_toggle(p, "Ghost in timed runs", "ghost")
	_toggle(p, "Telemetry", "show_telemetry", "Speed, lean and steering numbers. T or the right stick click.")

	p = _category(list, pages, "ONLINE", "Multiplayer and updates")
	_toggle(p, "Ride online", "online", "Ride with others while signed in.")
	_toggle(p, "Show other riders", "show_riders")
	if OS.has_feature("pc") and not OS.has_feature("web"):
		_toggle(p, "Auto-update", "auto_update", "New versions download in the background.")

	p = _category(list, pages, "WORKSHOP", "Trail editor camera and test park")
	_slider(p, "Fly speed", "ed_fly_speed", 3.0, 60.0, 1.0, false, func(v: float) -> String: return "%d m/s" % roundi(v))
	_slider(p, "Look sensitivity", "ed_look_sens", 0.3, 2.5, 0.05, false, _times)
	_slider(p, "Field of view", "ed_fov", 40.0, 100.0, 1.0, false, _degrees)
	_toggle(p, "Invert look up / down", "ed_invert")
	_toggle(p, "Start in fly mode", "ed_start_fly")
	_build_park(p)

	_settings_back = _cat_button("BACK", 0.42)
	_settings_back.pressed.connect(_show_settings.bind(false))
	list.add_child(_settings_back)
	UiStyle.add_pointer(_settings_page)
	_pick_category(0)


## A category: its row on the left and its (hidden until picked) list of settings.
func _category(list: VBoxContainer, pages: VBoxContainer, title: String, sub: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 2)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.set_meta("sub", sub)
	page.hide()
	pages.add_child(page)
	var i := _cat_pages.size()
	var b := _cat_button(title, 0.62)
	b.focus_entered.connect(_pick_category.bind(i))
	b.pressed.connect(func() -> void:
		var first := _first_focusable(page)
		if first:
			first.grab_focus())
	list.add_child(b)
	_cat_rows.append(b)
	_cat_pages.append(page)
	return page


## A main-menu row: dim condensed capitals, white with the clay bar when selected.
func _cat_button(title: String, dim: float) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(360, 46)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = title
	b.add_theme_font_override("font", UiStyle.bold_font())
	b.add_theme_font_size_override("font_size", 30)
	b.add_theme_color_override("font_color", Color(UiStyle.TEXT, dim))
	for k in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, Color.WHITE)
	b.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	b.add_theme_constant_override("shadow_offset_y", 2)
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, _bar_box(false))
	for st in ["hover", "focus", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, _bar_box(true))
	b.mouse_entered.connect(b.grab_focus)
	return b


func _bar_box(lit: bool, fill := 0.0) -> StyleBox:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(1, 1, 1, fill)
	s.content_margin_left = 18
	s.content_margin_right = 14
	if lit:
		s.border_width_left = 4
		s.border_color = UiStyle.ORANGE
	return s


func _pick_category(i: int) -> void:
	_cat = i
	for j in _cat_pages.size():
		_cat_pages[j].visible = j == i
		var b := _cat_rows[j]
		# the open category stays lit while you're in its list
		b.add_theme_stylebox_override("normal", _bar_box(j == i))
		b.add_theme_color_override("font_color", Color.WHITE if j == i else Color(UiStyle.TEXT, 0.62))
	_cat_sub.text = String(_cat_pages[i].get_meta("sub"))
	_set_hint.text = ""
	_set_scroll.scroll_vertical = 0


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
		_set_hint.text = hint)
	focus.focus_exited.connect(func() -> void:
		row.add_theme_stylebox_override("panel", _bar_box(false))
		l.add_theme_color_override("font_color", Color(UiStyle.TEXT, 0.72)))
	row.mouse_entered.connect(func() -> void:
		if not focus.has_focus():
			focus.grab_focus())
	return row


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


func _option(parent: Control, text: String, key: String, items: Array, on_change: Callable, hint := "") -> OptionButton:
	var ob := OptionButton.new()
	for it: String in items:
		ob.add_item(it)
	ob.select(clampi(int(settings[key]), 0, items.size() - 1))
	ob.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ob.fit_to_longest_item = false
	_value_style(ob)
	ob.item_selected.connect(func(i: int) -> void:
		settings[key] = i
		on_change.call(i)
		settings_changed.emit())
	_setting_row(parent, text, hint, ob, ob)
	_gfx_options[key] = ob
	return ob


## On / off: the value reads On or Off; clicking anywhere on the row flips it.
func _toggle(parent: Control, text: String, key: String, hint := "", on_change := Callable()) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = settings[key]
	b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_value_style(b)
	_toggle_text(b)
	b.toggled.connect(func(on: bool) -> void:
		_toggle_text(b)
		settings[key] = on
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
	b.add_theme_color_override("font_color", UiStyle.ORANGE)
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
	_setting_row(parent, "Test park station", "Physics test stations: flat pads, drops, steps and berms.", ob, ob)
	_action(parent, "Ride the test park", "Ride it", func() -> void: _go_park(_park_station))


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
		"Realistic: filmic light and colour, more surface detail.")
	var presets: Array = Graphics.PRESETS.duplicate()
	presets.append("Custom")
	_option(parent, "Quality", "gfx_preset", presets, func(i: int) -> void:
		if i < Graphics.PRESETS.size():
			Graphics.use_preset(settings, i)
			_refresh_graphics())
	if not web:
		_gfx_scale = _slider(parent, "Render scale", "gfx_scale", 0.5, 1.0, 0.05, true, _percent)
	_option(parent, "Anti-aliasing", "gfx_aa", Graphics.AA, _gfx_custom)
	_option(parent, "View distance", "gfx_view", Graphics.VIEW, _gfx_custom)
	_option(parent, "Level of detail", "gfx_lod", Graphics.LOD, _gfx_custom)
	_option(parent, "Shadows", "gfx_shadows", Graphics.SHADOWS, _gfx_custom)
	_toggle(parent, "Dust roosts", "dust_roost", "Dirt sprays off the rear tyre in hard turns.")
	if not web:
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
	var clock := func(v: float) -> String: return "%02d:%02d" % [int(v) % 24, int(fmod(v, 1.0) * 60.0)]
	_slider(parent, "Time of day", "w_time", 0.0, 24.0, 0.25, false, clock)
	_slider(parent, "Time speed", "w_speed", 0.0, 600.0, 10.0, false,
		func(v: float) -> String: return "paused" if v <= 0.0 else "%d×" % roundi(v),
		"How fast the clock runs: paused keeps the light where it is.")
	_slider(parent, "Clouds", "w_clouds", 0.0, 1.0, 0.05, false, _percent, "", true)
	_slider(parent, "Rain", "w_rain", 0.0, 1.0, 0.05, false, _percent, "", true)
	_slider(parent, "Snow", "w_snow", 0.0, 1.0, 0.05, false, _percent, "", true)
	_slider(parent, "Fog", "w_fog", 0.0, 1.0, 0.05, false, _percent, "", true)
	_slider(parent, "Wind", "w_wind", 0.0, 1.0, 0.05, false, _percent, "", true)
	_w_lightning = _toggle(parent, "Lightning", "w_lightning", "Only while it rains.", _weather_custom)
	_option(parent, "Sky colour", "w_sky", Weather.SKY_COLOURS, func(_i: int) -> void: pass)
	_gfx_options.erase("w_sky")
	_slider(parent, "Sky colour strength", "w_sky_amt", 0.0, 1.0, 0.05, false, _percent)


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


func _refresh_graphics() -> void:
	for k: String in _gfx_options:
		(_gfx_options[k] as OptionButton).select(int(settings[k]))
	if _gfx_scale:
		_gfx_scale.set_value_no_signal(float(settings["gfx_scale"]))
		_gfx_scale.value_changed.emit(_gfx_scale.value)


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
