class_name WorkshopTutorial
extends PanelContainer
## A short Workshop tutorial (Stage 1): a card in the corner with one step at a time, ticked off
## by doing it (the editor's state is watched, nothing is faked). Offered on the first visit,
## and from MAP ▾ > Tutorial. Where you got to is kept in user://workshop_tutorial.cfg.

const FILE := "user://workshop_tutorial.cfg"
const STEPS := [
	["Look around", "Hold the right mouse button and move to turn, scroll to zoom, hold the middle button to slide. Tab changes the camera."],
	["Shape the ground", "Pick Raise / lower (key 1) and hold the left button on the ground. Shift lowers it."],
	["Find a tool", "Press / and type \"trail\", then Enter. The search finds tools by what you want to build."],
	["Draw a trail", "Click three or more points down the hill, then press BUILD (or Enter)."],
	["Name it", "Press V for Select, click your trail and type a name in the panel on the right. Give it a difficulty too."],
	["Add a jump", "Pick Kicker or Gap jump and build one on your trail. The orange line shows where you'd fly."],
	["Undo, redo", "Ctrl+Z takes the last change back, Ctrl+Y puts it back. 100 steps are kept."],
	["Ride it", "Press F5 with the pointer on your trail: you test ride from there. Esc or BACK brings you back here."],
]

var editor                                # BuildMode
var step := 0
var _title: Label
var _text: Label
var _count: Label
var _seen := {}                           # what each step started from


static func should_offer() -> bool:
	var cf := ConfigFile.new()
	return cf.load(FILE) != OK


static func saved_step() -> int:
	var cf := ConfigFile.new()
	if cf.load(FILE) != OK:
		return 0
	return int(cf.get_value("tutorial", "step", 0))


func _save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("tutorial", "step", step)
	cf.save(FILE)


func _ready() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.07, 0.055, 0.042, 0.94)
	box.border_color = UiStyle.ACCENT
	box.set_border_width_all(2)
	box.set_corner_radius_all(8)
	box.set_content_margin_all(12)
	add_theme_stylebox_override("panel", box)
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 16
	offset_bottom = -48                 # (above the key hints along the bottom)
	offset_top = -48
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	custom_minimum_size.x = 360
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	add_child(col)
	_count = Label.new()
	_count.add_theme_font_size_override("font_size", 12)
	_count.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT)
	col.add_child(_count)
	_title = Label.new()
	_title.add_theme_font_override("font", UiStyle.heavy_font())
	_title.add_theme_font_size_override("font_size", 22)
	col.add_child(_title)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size.x = 336
	_text.add_theme_font_size_override("font_size", 14)
	_text.add_theme_color_override("font_color", Color("#efe7da"))
	col.add_child(_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	col.add_child(row)
	var skip := Button.new()
	skip.text = "SKIP STEP"
	skip.focus_mode = Control.FOCUS_NONE
	skip.pressed.connect(_advance)
	row.add_child(skip)
	var stop := Button.new()
	stop.text = "CLOSE TUTORIAL"
	stop.focus_mode = Control.FOCUS_NONE
	stop.pressed.connect(func() -> void:
		step = STEPS.size()
		_save()
		queue_free())
	row.add_child(stop)
	_show()


func start(from := 0) -> void:
	step = from
	_save()
	_show()


func _show() -> void:
	if step >= STEPS.size():
		_count.text = "WORKSHOP TUTORIAL  ·  DONE"
		_title.text = "That's the basics"
		_text.text = "MAP ▾ keeps your projects (several maps per world) and snapshots. Pause > Trail map shows every trail you've named. Have fun building!"
		return
	_count.text = "WORKSHOP TUTORIAL  ·  %d / %d" % [step + 1, STEPS.size()]
	_title.text = STEPS[step][0]
	_text.text = STEPS[step][1]
	_seen = _state()


func _advance() -> void:
	step += 1
	_save()
	_show()
	if step > STEPS.size():
		queue_free()


func _state() -> Dictionary:
	if editor == null:
		return {}
	var t: Terrain = editor.terrain
	var names := []
	for r: Dictionary in TrailRecords.all(t).values():
		names.append(str(r.get("name", "")))
	return {"yaw": editor.yaw, "dist": editor.dist, "focus": editor.focus, "undo": editor._undo.size(),
		"trails": TrailRecords.all(t).size(), "names": names, "jumps": (t.editor_data.get("jumps", []) as Array).size(),
		"redo": editor._redo.size(), "undid": false, "tests": editor.test_count}


## Ticks the step off once it's been done.
func _process(_dt: float) -> void:
	if editor == null or step >= STEPS.size() or _seen.is_empty():
		return
	var now := _state()
	var done := false
	match step:
		0: done = absf(now.yaw - _seen.yaw) > 0.4 or absf(now.dist - _seen.dist) > 6.0 or (now.focus as Vector3).distance_to(_seen.focus) > 8.0
		1: done = editor.tool in [Terrain.Tool.RAISE, Terrain.Tool.LOWER] and now.undo > _seen.undo
		2: done = editor.tool == Terrain.Tool.PATH
		3: done = now.trails > _seen.trails
		4:
			for n: String in now.names:
				if not n.begins_with("Trail ") and n != "":
					done = true
		5: done = now.jumps > _seen.jumps
		6:
			if now.redo > 0:
				_seen.undid = true
			done = bool(_seen.undid) and now.redo < int(_seen.get("redo_peak", 1)) or (bool(_seen.undid) and now.redo == 0)
			_seen["redo_peak"] = maxi(int(_seen.get("redo_peak", 0)), now.redo)
		7: done = now.tests > _seen.tests
	if done:
		_advance()
