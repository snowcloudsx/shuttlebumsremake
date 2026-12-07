class_name BuildMode
extends Node3D
## In-game trail builder: overhead orbit camera, a glowing brush that follows the
## terrain, and sculpt / paint tools. Edits update the terrain mesh live; collision
## and the save file are updated when you leave build mode.

signal exited

const TOOL_NAMES := ["Raise", "Lower", "Smooth", "Flatten", "Trail", "Erase trail"]
const TOOL_ICONS := ["▲", "▼", "≈", "▬", "◍", "✕"]
const BRUSH_COL := Color(0.42, 0.42, 1.0)

var terrain: Terrain
var active := false
var tool := Terrain.Tool.RAISE
var radius := 6.0
var strength := 3.0

var cam: Camera3D
var focus := Vector3.ZERO
var yaw := 0.0
var pitch := deg_to_rad(52.0)
var dist := 45.0

var _hit: Variant = null
var _flat_h := 0.0
var _painting := false
var _was_painting := false
var _rebuild_t := 0.0
var _edited := false
var _rotating := false
var _use_center := false

var _brush: MeshInstance3D
var _brush_im: ImmediateMesh
var _ui: CanvasLayer
var _buttons: Array[Button] = []
var _info: Label


func _ready() -> void:
	_setup_input()
	cam = Camera3D.new()
	cam.fov = 60.0
	cam.far = 4000.0
	add_child(cam)
	_brush_im = ImmediateMesh.new()
	_brush = MeshInstance3D.new()
	_brush.mesh = _brush_im
	_brush.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.render_priority = 10
	_brush.material_override = m
	add_child(_brush)
	_build_ui()
	_set_active(false)


func _add_action(action: String, events: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for e: InputEvent in events:
		InputMap.action_add_event(action, e)


func _key(k: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e


func _jb(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


func _ja(a: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = v
	return e


func _setup_input() -> void:
	_add_action("build_toggle", [_key(KEY_B), _jb(JOY_BUTTON_BACK)])
	_add_action("build_apply", [_ja(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_add_action("build_invert", [_key(KEY_SHIFT), _ja(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	_add_action("build_tool_next", [_jb(JOY_BUTTON_RIGHT_SHOULDER)])
	_add_action("build_tool_prev", [_jb(JOY_BUTTON_LEFT_SHOULDER)])
	_add_action("build_bigger", [_key(KEY_BRACKETRIGHT), _jb(JOY_BUTTON_DPAD_RIGHT)])
	_add_action("build_smaller", [_key(KEY_BRACKETLEFT), _jb(JOY_BUTTON_DPAD_LEFT)])
	_add_action("build_stronger", [_key(KEY_EQUAL), _jb(JOY_BUTTON_DPAD_UP)])
	_add_action("build_weaker", [_key(KEY_MINUS), _jb(JOY_BUTTON_DPAD_DOWN)])
	_add_action("build_pan_left", [_key(KEY_A), _ja(JOY_AXIS_LEFT_X, -1.0)])
	_add_action("build_pan_right", [_key(KEY_D), _ja(JOY_AXIS_LEFT_X, 1.0)])
	_add_action("build_pan_fwd", [_key(KEY_W), _ja(JOY_AXIS_LEFT_Y, -1.0)])
	_add_action("build_pan_back", [_key(KEY_S), _ja(JOY_AXIS_LEFT_Y, 1.0)])
	_add_action("build_rot_left", [_key(KEY_Q), _ja(JOY_AXIS_RIGHT_X, -1.0)])
	_add_action("build_rot_right", [_key(KEY_E), _ja(JOY_AXIS_RIGHT_X, 1.0)])
	_add_action("build_zoom_in", [_key(KEY_R), _ja(JOY_AXIS_RIGHT_Y, -1.0)])
	_add_action("build_zoom_out", [_key(KEY_F), _ja(JOY_AXIS_RIGHT_Y, 1.0)])


# ------------------------------------------------------------------ enter / exit

func enter(at: Vector3, heading: Vector3) -> void:
	focus = at
	yaw = atan2(-heading.x, -heading.z)
	dist = 45.0
	_set_active(true)
	cam.make_current()


func exit() -> void:
	if not active:
		return
	if terrain.has_dirty():
		terrain.rebuild_dirty()
	if _edited:
		terrain.commit_collision()
		terrain.save_edits()
		_edited = false
	_set_active(false)
	exited.emit()


func _set_active(on: bool) -> void:
	active = on
	_brush.visible = on
	_ui.visible = on
	set_process(on)
	set_process_unhandled_input(on)
	_painting = false
	_rotating = false


# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_painting = mb.pressed
				_use_center = false
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_rotating = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					if mb.ctrl_pressed:
						radius = clampf(radius * 1.12, 1.5, 40.0)
					else:
						dist = clampf(dist * 0.9, 8.0, 260.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					if mb.ctrl_pressed:
						radius = clampf(radius / 1.12, 1.5, 40.0)
					else:
						dist = clampf(dist / 0.9, 8.0, 260.0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		_use_center = false
		if _rotating:
			var mm := event as InputEventMouseMotion
			yaw -= mm.relative.x * 0.006
			pitch = clampf(pitch + mm.relative.y * 0.005, deg_to_rad(15.0), deg_to_rad(88.0))
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		var k := (event as InputEventKey).physical_keycode
		if k >= KEY_1 and k <= KEY_6:
			select_tool(k - KEY_1)
			get_viewport().set_input_as_handled()
	if event.is_action_pressed("build_tool_next"):
		select_tool((tool + 1) % TOOL_NAMES.size())
	elif event.is_action_pressed("build_tool_prev"):
		select_tool((tool + TOOL_NAMES.size() - 1) % TOOL_NAMES.size())
	elif event is InputEventJoypadMotion or event is InputEventJoypadButton:
		_use_center = true


func select_tool(t: int) -> void:
	tool = t as Terrain.Tool
	for k in _buttons.size():
		_buttons[k].button_pressed = k == t


# ------------------------------------------------------------------ frame

func _process(delta: float) -> void:
	# camera
	var pan := Input.get_vector("build_pan_left", "build_pan_right", "build_pan_fwd", "build_pan_back")
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	focus += (right * pan.x - fwd * pan.y) * dist * 0.9 * delta
	focus.x = clampf(focus.x, -Terrain.HALF, Terrain.HALF)
	focus.z = clampf(focus.z, -Terrain.HALF, Terrain.HALF)
	focus.y = lerpf(focus.y, terrain.get_height(focus.x, focus.z), 1.0 - exp(-4.0 * delta))
	yaw -= Input.get_axis("build_rot_left", "build_rot_right") * 1.8 * delta
	var z := Input.get_axis("build_zoom_in", "build_zoom_out")
	dist = clampf(dist * exp(z * 1.4 * delta), 8.0, 260.0)
	if Input.is_action_pressed("build_bigger"):
		radius = clampf(radius * exp(1.2 * delta), 1.5, 40.0)
	if Input.is_action_pressed("build_smaller"):
		radius = clampf(radius * exp(-1.2 * delta), 1.5, 40.0)
	if Input.is_action_pressed("build_stronger"):
		strength = clampf(strength * exp(1.2 * delta), 0.3, 20.0)
	if Input.is_action_pressed("build_weaker"):
		strength = clampf(strength * exp(-1.2 * delta), 0.3, 20.0)
	var off := Vector3(0, sin(pitch), 0) * dist - fwd * cos(pitch) * dist
	cam.global_position = focus + off
	cam.look_at(focus)
	# brush position
	var vp := get_viewport()
	var sp := vp.get_visible_rect().size * 0.5 if _use_center else vp.get_mouse_position()
	_hit = terrain.raycast(cam.project_ray_origin(sp), cam.project_ray_normal(sp))
	# painting
	var painting := (_painting or Input.is_action_pressed("build_apply")) and _hit != null
	if painting:
		var h: Vector3 = _hit
		if not _was_painting:
			_flat_h = h.y
		var t := tool
		if Input.is_action_pressed("build_invert"):
			if t == Terrain.Tool.RAISE:
				t = Terrain.Tool.LOWER
			elif t == Terrain.Tool.LOWER:
				t = Terrain.Tool.RAISE
			elif t == Terrain.Tool.TRAIL:
				t = Terrain.Tool.ERASE
		terrain.apply_brush(h, radius, strength, t, delta, _flat_h)
		_edited = true
	_was_painting = painting
	_rebuild_t -= delta
	if terrain.has_dirty() and _rebuild_t <= 0.0:
		terrain.rebuild_dirty()
		_rebuild_t = 0.06
	_draw_brush()
	_info.text = "%s   size %.1f m   strength %.1f\nLMB / RT paint  (Shift / LT invert)   RMB-drag rotate   wheel zoom   Ctrl+wheel or [ ] size   - = strength\nWASD pan   Q/E rotate   1-6 / LB RB tools   B (Select) ride" % [TOOL_NAMES[tool], radius, strength]


func _draw_brush() -> void:
	_brush_im.clear_surfaces()
	if _hit == null:
		return
	var c: Vector3 = _hit
	const SEG := 40
	const RINGS := 7
	var lift := 0.12 + dist * 0.002
	var pts := []
	for r in RINGS + 1:
		var ring: Array[Vector3] = []
		var rr := radius * float(r) / RINGS
		for s in SEG:
			var a := TAU * s / SEG
			var x := c.x + cos(a) * rr
			var z := c.z + sin(a) * rr
			ring.append(Vector3(x, terrain.get_height(x, z) + lift, z))
		pts.append(ring)
	_brush_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in RINGS:
		var a0 := 0.62 - 0.38 * float(r) / RINGS
		var a1 := 0.62 - 0.38 * float(r + 1) / RINGS
		var r0: Array[Vector3] = pts[r]
		var r1: Array[Vector3] = pts[r + 1]
		for s in SEG:
			var s2 := (s + 1) % SEG
			var c0 := Color(BRUSH_COL, a0)
			var c1 := Color(BRUSH_COL, a1)
			_brush_im.surface_set_color(c0)
			_brush_im.surface_add_vertex(r0[s])
			_brush_im.surface_set_color(c1)
			_brush_im.surface_add_vertex(r1[s])
			_brush_im.surface_set_color(c1)
			_brush_im.surface_add_vertex(r1[s2])
			_brush_im.surface_set_color(c0)
			_brush_im.surface_add_vertex(r0[s])
			_brush_im.surface_set_color(c1)
			_brush_im.surface_add_vertex(r1[s2])
			_brush_im.surface_set_color(c0)
			_brush_im.surface_add_vertex(r0[s2])
	_brush_im.surface_end()
	# thin white outline, slightly outside the glow
	_brush_im.surface_begin(Mesh.PRIMITIVE_LINES)
	for s in SEG * 2:
		var a := TAU * s / (SEG * 2)
		var b := TAU * (s + 1) / (SEG * 2)
		for ang: float in [a, b]:
			var x := c.x + cos(ang) * radius * 1.06
			var z := c.z + sin(ang) * radius * 1.06
			_brush_im.surface_set_color(Color(1, 1, 1, 0.85))
			_brush_im.surface_add_vertex(Vector3(x, terrain.get_height(x, z) + lift + 0.02, z))
	_brush_im.surface_end()


# ------------------------------------------------------------------ UI

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 4
	add_child(_ui)
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	root.offset_left = 6
	root.offset_bottom = -6
	root.offset_top = -96
	root.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ui.add_child(root)
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 11)
	_info.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_info.add_theme_constant_override("shadow_offset_x", 1)
	_info.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(_info)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	root.add_child(bar)
	var group := ButtonGroup.new()
	for k in TOOL_NAMES.size():
		var b := Button.new()
		b.text = TOOL_ICONS[k]
		b.tooltip_text = "%d  %s" % [k + 1, TOOL_NAMES[k]]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(26, 22)
		b.add_theme_font_size_override("font_size", 12)
		var idx := k
		b.pressed.connect(func() -> void: select_tool(idx))
		bar.add_child(b)
		_buttons.append(b)
	var reset := Button.new()
	reset.text = "Reset terrain"
	reset.focus_mode = Control.FOCUS_NONE
	reset.add_theme_font_size_override("font_size", 11)
	reset.pressed.connect(func() -> void:
		Terrain.clear_saved_edits()
		get_tree().reload_current_scene())
	bar.add_child(reset)
	select_tool(tool)
