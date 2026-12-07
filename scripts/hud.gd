class_name Hud
extends CanvasLayer
## Controls hint (top-left), telemetry (under it), crash message (top-centre) and the settings menu.

signal reset_requested
signal settings_changed

const CONTROLS := "W / S (RT / LT) - pedal / brake\nA / D (left stick) - steer / lean, spin in air\nArrows (right stick) - lean back / forward, whip\nSpace (A) - hold to load, release to pop\nR (Y) - reset\nB (Select) - trail builder\nT (R3) - telemetry\nMenu (Start / Esc) settings"

var settings := {
	"cam_distance": 4.3, "cam_height": 1.6, "fov": 70.0,
	"steer_sens": 1.0, "whip_strength": 1.0, "pop_strength": 1.0,
	"invert_lean": false, "show_controls": true, "show_telemetry": true,
}

## Set by main; telemetry reads speed / lean / steer / air time / grounded from it.
var bike: Bike

var _controls: Label
var _crash: Label
var _telemetry: Label
var _menu: PanelContainer
var _first_button: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load()
	_controls = _label(CONTROLS, 11)
	_controls.position = Vector2(8, 6)
	_controls.modulate = Color(1, 1, 1, 0.85)
	add_child(_controls)
	_telemetry = _label("", 12)
	_telemetry.position = Vector2(8, 6)
	_telemetry.add_theme_color_override("font_color", Color(0.85, 1.0, 0.85))
	add_child(_telemetry)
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


func _process(_delta: float) -> void:
	if not _telemetry.visible:
		return
	_telemetry.position.y = 6.0 + (_controls.size.y + 8.0 if _controls.visible else 0.0)
	if bike == null or not is_instance_valid(bike):
		_telemetry.text = "telemetry: no bike"
		return
	var g: Array = bike.grounded
	_telemetry.text = "speed  %5.1f km/h\nlean   %+6.1f deg\nsteer  %+6.1f deg\nair    %5.2f s\nground F:%s R:%s%s" % [
		bike.speed * 3.6, rad_to_deg(bike.lean), rad_to_deg(bike.steer), bike.air_time,
		"Y" if g[0] else "-", "Y" if g[1] else "-", "\nCRASHED" if bike.is_crashed else ""]


func show_crash(msg: String) -> void:
	_crash.text = msg
	_crash.visible = msg != ""


func is_menu_open() -> bool:
	return _menu.visible


func toggle_menu() -> void:
	_menu.visible = not _menu.visible
	get_tree().paused = _menu.visible
	if _menu.visible:
		_first_button.grab_focus()
	else:
		_save()


func _build_menu() -> void:
	_menu = PanelContainer.new()
	_menu.set_anchors_preset(Control.PRESET_CENTER)
	_menu.custom_minimum_size = Vector2(380, 0)
	_menu.offset_left = -190
	_menu.offset_right = 190
	_menu.offset_top = -230
	_menu.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.92)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(16)
	_menu.add_theme_stylebox_override("panel", sb)
	add_child(_menu)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_menu.add_child(v)
	var title := _label("Settings", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	_slider(v, "Camera distance", "cam_distance", 2.5, 9.0, 0.1)
	_slider(v, "Camera height", "cam_height", 0.5, 4.0, 0.1)
	_slider(v, "Field of view", "fov", 50.0, 100.0, 1.0)
	_slider(v, "Steering sensitivity", "steer_sens", 0.4, 1.6, 0.05)
	_slider(v, "Whip strength", "whip_strength", 0.4, 1.6, 0.05)
	_slider(v, "Pop strength", "pop_strength", 0.5, 1.6, 0.05)
	_check(v, "Invert lean (back / forward)", "invert_lean")
	_check(v, "Show controls", "show_controls")
	_check(v, "Show telemetry (T)", "show_telemetry")
	var resume := Button.new()
	resume.text = "Resume"
	resume.pressed.connect(toggle_menu)
	v.add_child(resume)
	_first_button = resume
	var reset := Button.new()
	reset.text = "Reset bike"
	reset.pressed.connect(func() -> void:
		toggle_menu()
		reset_requested.emit())
	v.add_child(reset)
	if OS.get_name() != "Web":
		var quit := Button.new()
		quit.text = "Quit"
		quit.pressed.connect(func() -> void: get_tree().quit())
		v.add_child(quit)


func _slider(parent: Control, text: String, key: String, lo: float, hi: float, step: float) -> void:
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
		settings[key] = x
		val.text = "%.2f" % x
		settings_changed.emit())
	row.add_child(s)
	row.add_child(val)
	parent.add_child(row)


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
