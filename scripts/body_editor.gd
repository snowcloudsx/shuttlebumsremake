class_name BodyEditor
extends Control
## BODY POSITION (day2video2 16.5-25.6 s): pick one of the 15 body poses (Q / E), and shape it
## by dragging the joints of the rider frozen mid-air or with the sliders. Orange joints are
## physics (they move the body the simulation uses), blue ones only change how the limbs look.
## All values go through BodyPoses (saved as you go).
## Nothing opens this any more: the tweak menu (Body > Shape) has its sliders. Only the joints you
## drag and the camera presets are still just here.

signal closed

static var ACCENT: Color:
	get:
		return UiStyle.ACCENT
static var ACCENT_TEXT: Color:
	get:
		return UiStyle.ACCENT_TEXT
const LOOK_BLUE := Color(0.35, 0.65, 0.98)
const PANEL_W := 440.0
const BG := Color(0.09, 0.09, 0.10, 0.94)
const CARD := Color(0.15, 0.15, 0.17, 0.95)
const DIM := Color(1, 1, 1, 0.55)

## key, label, physics?, hint, bone (RiderSkin.B, -1 = cranks), side (-1 left / 1 right / 0)
const JOINTS := [
	["body", "Body", true, "BODY · physics: moves your body; the rings turn it", RiderSkin.B.PELVIS, 0],
	["shoulder_l", "Left shoulder", true, "SHOULDER · physics: bends you at the hips", RiderSkin.B.UA_L, -1],
	["shoulder_r", "Right shoulder", true, "SHOULDER · physics: bends you at the hips", RiderSkin.B.UA_R, 1],
	["knee_l", "Left knee", false, "KNEE · look: swings it round the hip-ankle line", RiderSkin.B.SH_L, -1],
	["knee_r", "Right knee", false, "KNEE · look: swings it round the hip-ankle line", RiderSkin.B.SH_R, 1],
	["elbow_l", "Left elbow", false, "ELBOW · look: swings it out from your side", RiderSkin.B.FA_L, -1],
	["elbow_r", "Right elbow", false, "ELBOW · look: swings it out from your side", RiderSkin.B.FA_R, 1],
	["head", "Head", false, "HEAD · look: turns it left / right", RiderSkin.B.HEAD, 0],
	["cranks", "Cranks", true, "CRANKS · physics: drag round to turn them", -1, 0],
]
const VIEWS := ["Body upright", "Bike upright", "Side on", "From behind", "From above"]

const HELP := {
	"lay_over": "At full side stick, how far the bike lies over relative to your body. (The Body handle's ring along the bike, or the shoulders.)",
	"hip_twist": "How far your hips turn against the bike. (The Body handle's upright ring.)",
	"chest": "Chest down to the bars (−) or up (+): bends you at the hips. (The Body handle's side ring, or the shoulders up / down.)",
	"hang": "How far your body hangs off the side of the bike. (Drag the Body handle sideways.)",
	"lower": "How low you crouch over the bike. (Drag the Body handle up / down.)",
	"fwd": "Body forward over the bars (−) or back over the rear wheel (+). (Drag the Body handle along the bike.)",
	"cranks": "Where the pedals sit, measured round from the front. (Drag round the cranks.)",
	"knee_out_l": "How far the left knee swings out from the hip-ankle line. Look only.",
	"knee_out_r": "How far the right knee swings out from the hip-ankle line. Look only.",
	"elbow_out_l": "How far the left elbow sticks out from your side. Look only.",
	"elbow_out_r": "How far the right elbow sticks out from your side. Look only.",
	"head_turn": "Where you look: head turned left (+) or right (−). Look only.",
}
const SHORT := {"lay_over": "lay-over", "hip_twist": "twist", "chest": "chest", "hang": "hang",
	"lower": "lower", "fwd": "fwd", "cranks": "cranks", "knee_out_l": "knee out",
	"knee_out_r": "knee out", "elbow_out_l": "elbow out", "elbow_out_r": "elbow out", "head_turn": "head turn"}

var bike: Node3D
var _pose_i := 9                 # WHIP: LEAN IN LEFT, as in the video
var _joint_i := 0
var _view_i := 0
var _param := "lay_over"         # the highlighted slider (help text)
var _cam: Camera3D
var _prev_cam: Camera3D
var _yaw := 2.2
var _pitch := 0.12
var _dist := 3.2
var _want_yaw := NAN
var _want_pitch := NAN
var _focus := Vector3.ZERO
var _orbiting := false
var _drag := ""                  # "", "move", "ring_x", "ring_y", "ring_z", "joint", "cranks"
var _drag_last := Vector2.ZERO
var _drag_plane := Plane()
var _drag_hit := Vector3.ZERO
var _undo: Array = []            # [{pose id, values}]
var _seen_rev := -1

# UI
var _title: Label
var _desc: Label
var _count: Label
var _dial: Control
var _dial_label: Label
var _joint_label: Label
var _view_label: Label
var _hint: Label
var _help: Label
var _top_title: Label
var _top_kind: Label
var _top_values: Label
var _rows := {}                  # param -> [row PanelContainer, HSlider, value Label]
var _toggles: Array = []         # [whips toggle, lip toggle]
var _setting := false


func _init(the_bike: Node3D) -> void:
	bike = the_bike


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_setup_camera()
	_select_pose(_pose_i)
	_focus_first_slider.call_deferred()


func _focus_first_slider() -> void:
	for p: String in _rows:
		var s := (_rows[p] as Array)[1] as HSlider
		if s.is_visible_in_tree():
			s.grab_focus()
			return


## Controller: LB / RB pose, X undo (B leaves, via the HUD).
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventJoypadButton and event.pressed):
		return
	match (event as InputEventJoypadButton).button_index:
		JOY_BUTTON_LEFT_SHOULDER: _select_pose(_pose_i - 1)
		JOY_BUTTON_RIGHT_SHOULDER: _select_pose(_pose_i + 1)
		JOY_BUTTON_X: _do_undo()
		_: return
	get_viewport().set_input_as_handled()


## Esc / (B)
func back() -> void:
	close()


func close() -> void:
	BodyPoses.save()
	if bike and bike.has_method("end_preview"):
		bike.call("end_preview")
	if _prev_cam and is_instance_valid(_prev_cam):
		_prev_cam.current = true
	if _cam:
		_cam.queue_free()
		_cam = null
	set_process(false)
	closed.emit()


func _pose_id() -> String:
	return BodyPoses.POSES[_pose_i][0]


# ------------------------------------------------------------------ UI

func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _flat(color: Color, radius := 6, border_left := 0, border_color := ACCENT) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	if border_left > 0:
		sb.border_width_left = border_left
		sb.border_color = border_color
	return sb


func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat(BG, 10))
	panel.position = Vector2(24, 24)
	panel.size = Vector2(PANEL_W, 0)
	panel.anchor_bottom = 1.0
	panel.offset_bottom = -64
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	var m := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(m)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	m.add_child(col)

	# title
	var head := PanelContainer.new()
	head.add_theme_stylebox_override("panel", _flat(Color(0, 0, 0, 0), 0, 4))
	var hcol := VBoxContainer.new()
	hcol.add_theme_constant_override("separation", 0)
	var hm := MarginContainer.new()
	hm.add_theme_constant_override("margin_left", 12)
	hm.add_child(hcol)
	head.add_child(hm)
	hcol.add_child(_label("BODY POSITION", 34))
	hcol.add_child(_label("The rider holds the pose you pick · saved as you go", 12, DIM))
	col.add_child(head)

	# pose card
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _flat(CARD, 6, 3))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_select_pose(_pose_i + 1))
	var cm := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		cm.add_theme_constant_override("margin_" + side, 10)
	card.add_child(cm)
	var crow := HBoxContainer.new()
	cm.add_child(crow)
	var ccol := VBoxContainer.new()
	ccol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ccol.add_theme_constant_override("separation", 2)
	_title = _label("", 21)
	_desc = _label("", 12, DIM)
	ccol.add_child(_title)
	ccol.add_child(_desc)
	crow.add_child(ccol)
	_count = _label("", 10, DIM)
	_count.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	crow.add_child(_count)
	var dcol := VBoxContainer.new()
	dcol.add_theme_constant_override("separation", 2)
	_dial = Control.new()
	_dial.custom_minimum_size = Vector2(44, 44)
	_dial.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_dial.draw.connect(_draw_dial)
	dcol.add_child(_dial)
	_dial_label = _label("", 9, DIM)
	_dial_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dcol.add_child(_dial_label)
	crow.add_child(dcol)
	col.add_child(card)

	# scrolling body
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	list.add_child(_section("WHIPS IN THE AIR"))
	_toggles.append(_toggle_row(list, "Use the whip positions in the air", func() -> bool: return BodyPoses.use_whips_in_air,
		func(on: bool) -> void:
			BodyPoses.use_whips_in_air = on
			BodyPoses.save()))
	_joint_label = _arrow_row(list, "Joint", func(d: int) -> void: _select_joint(_joint_i + d))
	_view_label = _arrow_row(list, "View", func(d: int) -> void: _select_view(_view_i + d))
	_hint = _label("", 11, Color(1, 1, 1, 0.42))
	list.add_child(_hint)

	list.add_child(_section("YOUR BODY  (PHYSICS)", 11))
	for p: String in BodyPoses.PHYSICS:
		_slider_row(list, p)
	list.add_child(_section("LOOK ONLY", 11, LOOK_BLUE))
	for p: String in BodyPoses.LOOK:
		_slider_row(list, p)
	var reset := Button.new()
	reset.text = "Reset this pose"
	reset.pressed.connect(func() -> void:
		_push_undo()
		BodyPoses.reset_pose(_pose_id())
		_refresh())
	list.add_child(reset)

	_help = _label("", 11, Color(1, 1, 1, 0.75))
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.custom_minimum_size = Vector2(PANEL_W - 40, 44)
	col.add_child(_help)

	# top strip: selected joint + its values
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", _flat(Color(0.08, 0.08, 0.09, 0.72), 4, 3))
	top.position = Vector2(PANEL_W + 40, 24)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	var tm := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		tm.add_theme_constant_override("margin_" + side, 8)
	top.add_child(tm)
	var tcol := VBoxContainer.new()
	tcol.add_theme_constant_override("separation", 2)
	tm.add_child(tcol)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 14)
	_top_title = _label("", 12, ACCENT_TEXT)
	_top_kind = _label("", 12, ACCENT_TEXT)
	trow.add_child(_top_title)
	trow.add_child(_top_kind)
	tcol.add_child(trow)
	_top_values = _label("", 12, Color(1, 1, 1, 0.85))
	tcol.add_child(_top_values)

	# footer key hints
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	foot.anchor_left = 1.0
	foot.anchor_right = 1.0
	foot.anchor_top = 1.0
	foot.anchor_bottom = 1.0
	foot.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	foot.offset_right = -28
	foot.offset_top = -46
	foot.offset_bottom = -16
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(foot)
	for k: Array in [["Drag", "Move the joint"], ["Right-drag", "Camera"], ["Ctrl+Z", "Undo"], ["Q", "Pose"], ["E", "Pose"], ["Esc", "Back"]]:
		var key := PanelContainer.new()
		var sb := _flat(Color(1, 1, 1, 0.08), 4)
		sb.set_border_width_all(1)
		sb.border_color = Color(1, 1, 1, 0.35)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		key.add_theme_stylebox_override("panel", sb)
		key.add_child(_label(k[0], 11, Color(1, 1, 1, 0.8)))
		foot.add_child(key)
		foot.add_child(_label(k[1], 14, Color(1, 1, 1, 0.6)))


func _section(text: String, size := 14, color := ACCENT_TEXT) -> Control:
	var v := VBoxContainer.new()
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	v.add_child(gap)
	v.add_child(_label(text, size, color))
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.1)
	line.custom_minimum_size = Vector2(0, 1)
	v.add_child(line)
	return v


func _toggle_row(list: VBoxContainer, text: String, getter: Callable, setter: Callable) -> Array:
	var row := HBoxContainer.new()
	var l := _label(text, 15)
	l.custom_minimum_size = Vector2(230, 0)
	l.clip_text = true
	row.add_child(l)
	var sw := Control.new()
	sw.custom_minimum_size = Vector2(44, 24)
	sw.mouse_filter = Control.MOUSE_FILTER_STOP
	var state := _label("", 14)
	sw.draw.connect(func() -> void:
		var on: bool = getter.call()
		var r := Rect2(Vector2(0, 2), Vector2(44, 20))
		sw.draw_style_box(_flat(ACCENT if on else Color(0.3, 0.3, 0.32), 10), r)
		sw.draw_circle(Vector2(34 if on else 10, 12), 8, Color.WHITE))
	sw.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			setter.call(not getter.call())
			_refresh())
	row.add_child(sw)
	var g := Control.new()
	g.custom_minimum_size = Vector2(10, 0)
	row.add_child(g)
	row.add_child(state)
	list.add_child(row)
	return [sw, state, getter]


func _arrow_row(list: VBoxContainer, text: String, step: Callable) -> Label:
	var row := HBoxContainer.new()
	var l := _label(text, 15)
	l.custom_minimum_size = Vector2(120, 0)
	row.add_child(l)
	var prev := _arrow_button("chevron_left", func() -> void: step.call(-1))
	row.add_child(prev)
	var value := _label("", 15)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(value)
	row.add_child(_arrow_button("chevron_right", func() -> void: step.call(1)))
	list.add_child(row)
	return value


func _arrow_button(icon: String, f: Callable) -> Button:
	var b := Button.new()
	Icons.on_button(b, icon, 16)
	b.add_theme_color_override("icon_normal_color", Color(1, 1, 1, 0.8))
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	b.pressed.connect(f)
	return b


func _slider_row(list: VBoxContainer, p: String) -> void:
	var info := BodyPoses.param_info(p)
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _flat(Color(0, 0, 0, 0), 4))
	var h := HBoxContainer.new()
	row.add_child(h)
	var name_l := _label(String(info[4]), 14)
	name_l.custom_minimum_size = Vector2(170, 0)
	name_l.clip_text = true
	h.add_child(name_l)
	var s := HSlider.new()
	s.min_value = info[0]
	s.max_value = info[1]
	s.step = 1.0 if info[3] == "deg" else 0.01
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_ALL            # controller: D-pad up / down picks, left / right sets
	s.focus_entered.connect(func() -> void:
		_select_param(p)
		if Pad.using_pad:
			_push_undo())                          # one undo step per slider visit
	var track := _flat(Color(1, 1, 1, 0.12), 2)
	track.content_margin_top = 2
	track.content_margin_bottom = 2
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", _flat(Color(1, 1, 1, 0.85), 2))
	s.add_theme_stylebox_override("grabber_area_highlight", _flat(Color(1, 1, 1, 0.95), 2))
	h.add_child(s)
	var v := _label("", 14)
	v.custom_minimum_size = Vector2(78, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(v)
	s.drag_started.connect(func() -> void:
		_push_undo()
		_select_param(p))
	s.value_changed.connect(func(x: float) -> void:
		if _setting:
			return
		_select_param(p)
		BodyPoses.set_value(_pose_id(), p, x)
		_preview()
		_refresh())
	row.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_select_param(p))
	list.add_child(row)
	_rows[p] = [row, s, v]


func _fmt(p: String, x: float) -> String:
	var info := BodyPoses.param_info(p)
	return ("%d deg" % roundi(x)) if info[3] == "deg" else ("%.2f m" % x)


func _draw_dial() -> void:
	var c := _dial.size * 0.5
	var r := minf(c.x, c.y) - 2.0
	_dial.draw_circle(c, r, Color(0, 0, 0, 0.6))
	_dial.draw_arc(c, r, 0, TAU, 40, Color(1, 1, 1, 0.5), 1.5, true)
	var stick: Vector2 = BodyPoses.POSES[_pose_i][4]
	_dial.draw_circle(c + Vector2(stick.x, -stick.y).limit_length(1.0) * (r - 5.0), 5.0, ACCENT)


func _select_pose(i: int) -> void:
	_pose_i = posmod(i, BodyPoses.POSES.size())
	_preview()
	_refresh()


func _select_joint(i: int) -> void:
	_joint_i = posmod(i, JOINTS.size())
	_refresh()


func _select_view(i: int) -> void:
	_view_i = posmod(i, VIEWS.size())
	match _view_i:
		2:
			_want_yaw = PI * 0.5
			_want_pitch = 0.08
		3:
			_want_yaw = 0.0
			_want_pitch = 0.18
		4:
			_want_yaw = 0.35
			_want_pitch = 1.25
	_refresh()


func _select_param(p: String) -> void:
	if _param != p:
		_param = p
		_refresh()


func _preview() -> void:
	if bike and bike.has_method("preview_pose"):
		bike.call("preview_pose", _pose_id())


## Re-reads every value from BodyPoses into the panel.
func _refresh() -> void:
	var info: Array = BodyPoses.POSES[_pose_i]
	_title.text = info[1]
	_desc.text = info[2]
	_count.text = "%d/%d" % [_pose_i + 1, BodyPoses.POSES.size()]
	_dial_label.text = "IN THE AIR" if info[3] == "air" else "ON THE GROUND"
	_dial.queue_redraw()
	for t: Array in _toggles:
		(t[0] as Control).queue_redraw()
		(t[1] as Label).text = "ON" if (t[2] as Callable).call() else "OFF"
	var j: Array = JOINTS[_joint_i]
	_joint_label.text = j[1] + ("  (physics)" if j[2] else "")
	_view_label.text = VIEWS[_view_i]
	_hint.text = j[3]
	_setting = true
	for p: String in _rows:
		var r: Array = _rows[p]
		var x := BodyPoses.get_value(_pose_id(), p)
		(r[1] as HSlider).value = x
		(r[2] as Label).text = _fmt(p, x)
		var sel := p == _param
		var col := ACCENT if BodyPoses.is_physics(p) else LOOK_BLUE
		(r[0] as PanelContainer).add_theme_stylebox_override("panel",
			_flat(Color(1, 1, 1, 0.07), 4, 3, col) if sel else _flat(Color(0, 0, 0, 0), 4))
		(r[1] as HSlider).add_theme_stylebox_override("grabber_area", _flat(col if sel else Color(1, 1, 1, 0.85), 2))
	_setting = false
	_help.text = HELP.get(_param, "")
	# top strip
	_top_title.text = String(j[1]).to_upper()
	_top_kind.text = "PHYSICS" if j[2] else "LOOK ONLY"
	_top_title.add_theme_color_override("font_color", ACCENT_TEXT if j[2] else LOOK_BLUE)
	_top_kind.add_theme_color_override("font_color", ACCENT_TEXT if j[2] else LOOK_BLUE)
	var parts: Array[String] = []
	for p: String in _joint_params(j[0]):
		var x := BodyPoses.get_value(_pose_id(), p)
		var unit: String = BodyPoses.param_info(p)[3]
		parts.append("%s %s" % [SHORT[p], ("%d°" % roundi(x)) if unit == "deg" else ("%.2f" % x)])
	var line := "   ".join(parts)
	if j[0] in ["body", "shoulder_l", "shoulder_r"]:
		line += " m"
	_top_values.text = line
	_seen_rev = BodyPoses.revision
	queue_redraw()


func _joint_params(key: String) -> Array:
	match key:
		"body", "shoulder_l", "shoulder_r":
			return ["lay_over", "hip_twist", "chest", "hang", "lower", "fwd"]
		"knee_l":
			return ["knee_out_l"]
		"knee_r":
			return ["knee_out_r"]
		"elbow_l":
			return ["elbow_out_l"]
		"elbow_r":
			return ["elbow_out_r"]
		"head":
			return ["head_turn"]
		"cranks":
			return ["cranks"]
	return []


# ------------------------------------------------------------------ undo

func _push_undo() -> void:
	_undo.append({"id": _pose_id(), "values": BodyPoses.pose(_pose_id())})
	if _undo.size() > 40:
		_undo.pop_front()


func _do_undo() -> void:
	if _undo.is_empty():
		return
	var u: Dictionary = _undo.pop_back()
	var vals: Dictionary = u["values"]
	for p: String in vals:
		if not is_equal_approx(BodyPoses.get_value(u["id"], p), float(vals[p])):
			BodyPoses.set_value(u["id"], p, vals[p])
	_pose_i = maxi(BodyPoses.pose_ids().find(u["id"]), 0)
	_preview()
	_refresh()


# ------------------------------------------------------------------ camera

func _setup_camera() -> void:
	_prev_cam = get_viewport().get_camera_3d()
	_cam = Camera3D.new()
	_cam.fov = 40.0
	_cam.near = 0.05
	_cam.process_mode = Node.PROCESS_MODE_ALWAYS
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	bike.get_parent().add_child(_cam)
	_cam.current = true
	_focus = _bone_world(RiderSkin.B.PELVIS)
	_place_camera()


func _place_camera() -> void:
	if _cam == null or not is_instance_valid(bike):
		return
	var b := bike.global_transform.basis.orthonormalized()
	var heading := -b.z
	heading.y = 0.0
	var base := atan2(heading.x, heading.z)
	var dir := Vector3(sin(base + _yaw) * cos(_pitch), sin(_pitch), cos(base + _yaw) * cos(_pitch))
	_cam.global_position = _focus + dir * _dist
	var up := Vector3.UP
	if _view_i == 1:
		up = b.y          # bike upright: the frame rolls with the bike
	if absf(dir.normalized().dot(up)) > 0.98:
		up = -heading.normalized()
	_cam.look_at(_focus, up)
	_cam.h_offset = -0.55 * _dist / 3.2     # subject right of centre, clear of the panel


func _process(delta: float) -> void:
	if _cam == null:
		return
	var k := 1.0 - exp(-delta * 8.0)
	_focus = _focus.lerp(_bone_world(RiderSkin.B.PELVIS), k)
	if not is_nan(_want_yaw):
		_yaw = lerp_angle(_yaw, _want_yaw, k)
		_pitch = lerpf(_pitch, _want_pitch, k)
		if absf(angle_difference(_yaw, _want_yaw)) < 0.002 and absf(_pitch - _want_pitch) < 0.002:
			_want_yaw = NAN
	_place_camera()
	if BodyPoses.revision != _seen_rev:
		_refresh()
	queue_redraw()


# ------------------------------------------------------------------ joints in the world

func _rider() -> RiderSkin:
	var best: RiderSkin = null
	var best_d := INF
	for w in RiderSkin._skins:
		var sk := w.get_ref() as RiderSkin
		if sk and sk.is_inside_tree() and sk.is_visible_in_tree():
			var d := sk.global_position.distance_squared_to(bike.global_position)
			if d < best_d:
				best_d = d
				best = sk
	return best


func _bone_world(bone: int) -> Vector3:
	var sk := _rider()
	if sk == null:
		return bike.global_position + Vector3.UP * 0.9
	var s := sk.skeleton
	return (s.global_transform * s.get_bone_global_pose(bone)).origin


func _bb_world() -> Vector3:
	return bike.global_transform * Bike.BB


func _joint_world(i: int) -> Vector3:
	var bone: int = JOINTS[i][4]
	return _bb_world() if bone < 0 else _bone_world(bone)


func _on_screen(p: Vector3) -> bool:
	return _cam != null and not _cam.is_position_behind(p)


func _px(p: Vector3) -> Vector2:
	return _cam.unproject_position(p)


func _ring_points(center: Vector3, axis: Vector3, radius: float) -> PackedVector2Array:
	var a := axis.normalized()
	var u := a.cross(Vector3.UP if absf(a.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).normalized()
	var v := a.cross(u)
	var pts := PackedVector2Array()
	for i in 49:
		var t := TAU * i / 48.0
		pts.append(_px(center + (u * cos(t) + v * sin(t)) * radius))
	return pts


func _rings() -> Dictionary:
	var b := bike.global_transform.basis.orthonormalized()
	var c := _joint_world(0)
	# red: along the bike (lay-over), green: upright (hip twist), blue: across (chest)
	return {"ring_z": [_ring_points(c, b.z, 0.30), Color(0.92, 0.25, 0.22)],
		"ring_y": [_ring_points(c, b.y, 0.30), Color(0.45, 0.85, 0.25)],
		"ring_x": [_ring_points(c, b.x, 0.30), Color(0.30, 0.50, 0.95)]}


func _draw() -> void:
	if _cam == null or not is_instance_valid(bike):
		return
	# limbs: thin lines between the joints, as in the video
	var chains := [[RiderSkin.B.UA_L, RiderSkin.B.FA_L, RiderSkin.B.HAND_L], [RiderSkin.B.UA_R, RiderSkin.B.FA_R, RiderSkin.B.HAND_R],
		[RiderSkin.B.TH_L, RiderSkin.B.SH_L, RiderSkin.B.FOOT_L], [RiderSkin.B.TH_R, RiderSkin.B.SH_R, RiderSkin.B.FOOT_R]]
	for ch: Array in chains:
		for i in ch.size() - 1:
			var a := _bone_world(ch[i])
			var bb := _bone_world(ch[i + 1])
			if _on_screen(a) and _on_screen(bb):
				draw_line(_px(a), _px(bb), Color(1, 1, 1, 0.55), 1.5, true)
	var sel: Array = JOINTS[_joint_i]
	if sel[0] == "body":
		var c := _joint_world(0)
		if _on_screen(c):
			var rings := _rings()
			for key: String in rings:
				var w := 3.0 if _drag == key else 2.0
				draw_polyline(rings[key][0], rings[key][1], w, true)
			var b := bike.global_transform.basis.orthonormalized()
			_arrow(c, b.y * 0.42, Color(0.45, 0.85, 0.25))
			_arrow(c, -b.z * 0.36, Color(0.92, 0.25, 0.22))
			_arrow(c, -b.x * 0.36, Color(0.30, 0.50, 0.95))
	elif sel[0] == "cranks":
		var b := bike.global_transform.basis.orthonormalized()
		if _on_screen(_bb_world()):
			draw_polyline(_ring_points(_bb_world() + b.x * 0.12, b.x, 0.17), Color(1.0, 0.85, 0.3), 2.0, true)
	# joint dots
	for i in JOINTS.size():
		var p := _joint_world(i)
		if not _on_screen(p):
			continue
		var phys: bool = JOINTS[i][2]
		var r := 7.0 if i == _joint_i else 5.0
		draw_circle(_px(p), r + 1.8, Color(1, 1, 1, 0.9))
		draw_circle(_px(p), r, ACCENT if phys else LOOK_BLUE)


func _arrow(from: Vector3, d: Vector3, color: Color) -> void:
	var a := _px(from)
	var b := _px(from + d)
	draw_line(a, b, color, 2.5, true)
	var dir := (b - a).normalized()
	if dir == Vector2.ZERO:
		return
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([b + dir * 9.0, b + side * 5.0, b - side * 5.0]), color)


# ------------------------------------------------------------------ input

func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_Q:
			_select_pose(_pose_i - 1)
		KEY_E:
			_select_pose(_pose_i + 1)
		KEY_Z:
			if k.ctrl_pressed or k.meta_pressed:
				_do_undo()
		_:
			return
	get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = mb.pressed
			if mb.pressed:
				_want_yaw = NAN
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_dist = maxf(_dist * 0.9, 1.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_dist = minf(_dist * 1.1, 9.0)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press(mb.position)
			else:
				_drag = ""
			accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm:
		if _orbiting:
			_yaw -= mm.relative.x * 0.008
			_pitch = clampf(_pitch + mm.relative.y * 0.006, -0.6, 1.45)
		elif _drag != "":
			_drag_to(mm.position)
		accept_event()


func _press(pos: Vector2) -> void:
	if _cam == null:
		return
	# rings first (only while the Body handle is selected)
	if JOINTS[_joint_i][0] == "body":
		var rings := _rings()
		for key: String in rings:
			if _near_polyline(pos, rings[key][0], 7.0):
				_start_drag(key, pos)
				return
	# then the joint dots
	var best := -1
	var best_d := 16.0
	for i in JOINTS.size():
		var p := _joint_world(i)
		if not _on_screen(p):
			continue
		var d := pos.distance_to(_px(p))
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return
	_select_joint(best)
	var key: String = JOINTS[best][0]
	_start_drag("cranks" if key == "cranks" else ("move" if key == "body" else "joint"), pos)


func _near_polyline(p: Vector2, pts: PackedVector2Array, tol: float) -> bool:
	for i in pts.size() - 1:
		if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) < tol:
			return true
	return false


func _start_drag(kind: String, pos: Vector2) -> void:
	_push_undo()
	_drag = kind
	_drag_last = pos
	var c := _joint_world(_joint_i)
	_drag_plane = Plane(-_cam.global_transform.basis.z, c)
	_drag_hit = c
	var hit: Variant = _drag_plane.intersects_ray(_cam.project_ray_origin(pos), _cam.project_ray_normal(pos))
	if hit != null:
		_drag_hit = hit
	match kind:
		"ring_z":
			_select_param("lay_over")
		"ring_y":
			_select_param("hip_twist")
		"ring_x":
			_select_param("chest")
		"move":
			_select_param("hang")
		"cranks":
			_select_param("cranks")
		"joint":
			var ps := _joint_params(JOINTS[_joint_i][0])
			_select_param("chest" if JOINTS[_joint_i][0].begins_with("shoulder") else String(ps[0]))


func _add(p: String, d: float) -> void:
	BodyPoses.set_value(_pose_id(), p, BodyPoses.get_value(_pose_id(), p) + d)


func _drag_to(pos: Vector2) -> void:
	var id := _pose_id()
	var b := bike.global_transform.basis.orthonormalized()
	var j: Array = JOINTS[_joint_i]
	match _drag:
		"ring_x", "ring_y", "ring_z":
			# angle swept round the handle's screen position
			var c := _px(_joint_world(0))
			var da := wrapf((pos - c).angle() - (_drag_last - c).angle(), -PI, PI)
			var axis: Vector3 = {"ring_x": b.x, "ring_y": b.y, "ring_z": b.z}[_drag]
			var facing := signf(axis.dot(-_cam.global_transform.basis.z))
			var p: String = {"ring_x": "chest", "ring_y": "hip_twist", "ring_z": "lay_over"}[_drag]
			_add(p, rad_to_deg(da) * (facing if facing != 0.0 else 1.0))
		"cranks":
			var c := _px(_bb_world())
			var da := wrapf((pos - c).angle() - (_drag_last - c).angle(), -PI, PI)
			var facing := signf(b.x.dot(-_cam.global_transform.basis.z))
			var v := fposmod(BodyPoses.get_value(id, "cranks") + rad_to_deg(da) * (facing if facing != 0.0 else 1.0), 360.0)
			BodyPoses.set_value(id, "cranks", v)
		"move", "joint":
			var hit: Variant = _drag_plane.intersects_ray(_cam.project_ray_origin(pos), _cam.project_ray_normal(pos))
			if hit == null:
				return
			var d: Vector3 = (hit as Vector3) - _drag_hit
			_drag_hit = hit
			var local := b.inverse() * d
			var key: String = j[0]
			var side: float = j[5]
			if key == "body":
				_add("hang", local.x)
				_add("lower", -local.y)
				_add("fwd", local.z)
			elif key.begins_with("shoulder"):
				_add("chest", local.y * 110.0)
				_add("lay_over", -local.x * side * 120.0)
			elif key == "head":
				_add("head_turn", -local.x * 160.0)     # + = left (RiderSkin HEAD yaw)
			else:
				# knees / elbows swing out from the body: outward is the joint's own side
				_add(_joint_params(key)[0], local.x * side * 160.0)
	_drag_last = pos
	_preview()
	_refresh()
