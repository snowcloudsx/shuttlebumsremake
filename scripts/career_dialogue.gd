class_name CareerDialogue
extends CanvasLayer
## Spoken lines in career mode (career/PLAN.md, Track A): subtitles at the bottom, typed out with a
## voice blip per syllable-ish (no recorded voices: each speaker has their own pitch and speed,
## the "talking sound" the user asked for; the rider has one too but never says words).
## Also the objective line at the top left, and choices (await choose([...]) -> index).
##
## await say("EVAN", "Hope's free.") returns once the line has been read: typed, then held for a
## time that grows with its length. Enter skips the typing, then the hold (not Space or A: they pop).

signal advanced

const VOICES := {           # pitch (Hz), chars per second, blip every n chars
	"EVAN": [118.0, 26.0, 3],
	"LUCAS": [210.0, 38.0, 2],
	"NORA": [172.0, 25.0, 3],
	"STRANGER": [150.0, 34.0, 3],
	"YOU": [165.0, 30.0, 3],
}
const NAME_COL := Color("#d4743c")
const NAME_COLS := {"EVAN": Color("#d4743c"), "LUCAS": Color("#9fbf63"), "NORA": Color("#7fb3b8"), "STRANGER": Color("#b9b2a6")}
const PAUSE_AT := {".": 0.26, "?": 0.26, "!": 0.26, ",": 0.11, ":": 0.14}   # s the typing rests after these
const TEXT := Color("#f1ede6")

var _box: PanelContainer
var _who: Label
var _line: Label
var _obj: Label
var _choices: VBoxContainer
var _player: AudioStreamPlayer
var _gen: AudioStreamGeneratorPlayback
var _skip := false
var _hint: Label
var _lines := 0                     # lines started; a box only fades out if no new one came
var _obj_tw: Tween


func _init() -> void:
	layer = 58


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.045, 0.04, 0.78)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(18)
	_box.add_theme_stylebox_override("panel", sb)
	_box.anchor_left = 0.5
	_box.anchor_right = 0.5
	_box.anchor_top = 1.0
	_box.anchor_bottom = 1.0
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_box.offset_bottom = -168          # (clear of the gauges and the world's "E Get off" prompts)
	_box.custom_minimum_size.x = 760
	_box.visible = false
	root.add_child(_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_box.add_child(v)
	_who = _label(16, NAME_COL, true)
	v.add_child(_who)
	_line = _label(24, TEXT, false)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size.x = 724
	v.add_child(_line)
	_hint = _label(13, Color(0.94, 0.89, 0.8, 0.0), true)
	_hint.text = "ENTER ▸"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(_hint)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 6)
	v.add_child(_choices)
	_obj = _label(18, TEXT, true)
	_obj.set_anchors_preset(Control.PRESET_TOP_WIDE)       # (the corners are the HUD's and the music's)
	_obj.offset_top = 28.0
	_obj.offset_bottom = 56.0
	_obj.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_obj.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_obj.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_obj.add_theme_constant_override("shadow_offset_x", 1)
	_obj.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(_obj)
	_player = AudioStreamPlayer.new()
	var g := AudioStreamGenerator.new()
	g.mix_rate = 22050.0
	g.buffer_length = 0.25
	_player.stream = g
	_player.volume_db = -14.0
	add_child(_player)
	_player.play()
	_gen = _player.get_stream_playback()


func _label(px: int, c: Color, bold: bool) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", UiStyle.bold_font() if bold else UiStyle.body_font())
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", c)
	return l


## The objective at the top ("" hides it): the old one fades, the new one fades in.
func objective(text: String) -> void:
	if text == _obj.text:
		return
	if _obj_tw:
		_obj_tw.kill()
	_obj_tw = create_tween()
	if _obj.text != "":
		_obj_tw.tween_property(_obj, "modulate:a", 0.0, 0.25)
	_obj_tw.tween_callback(func() -> void: _obj.text = text)
	if text != "":
		_obj_tw.tween_property(_obj, "modulate:a", 1.0, 0.4)


func _input(e: InputEvent) -> void:
	if e is InputEventJoypadButton:
		var w: Variant = get_tree().current_scene.get("career_world") if get_tree().current_scene else null
		if w != null and (w as CareerWorld).panel_open():
			return                             # (the phone's open: A is for its buttons)
		_take(e)


func _unhandled_input(e: InputEvent) -> void:
	if not e is InputEventJoypadButton:
		_take(e)


## Enter, or A off the bike: the line on screen is done with (shown whole, then gone).
func _take(e: InputEvent) -> void:
	if not _box.visible or _choices.get_child_count() > 0:
		return
	var go := false
	if e is InputEventKey and e.pressed and not e.echo:
		go = (e as InputEventKey).physical_keycode in [KEY_ENTER, KEY_KP_ENTER]
	elif e is InputEventJoypadButton and e.pressed and (e as InputEventJoypadButton).button_index == JOY_BUTTON_A:
		go = not _riding()                # (on the bike A is the hop: there the line moves on by itself)
	if go:
		_skip = true
		get_viewport().set_input_as_handled()


## Riding (not on foot, nothing being shown): the pad's A is the bike's.
func _riding() -> bool:
	var w: Variant = get_tree().current_scene.get("career_world") if get_tree().current_scene else null
	if w == null:
		return false
	return not (w as CareerWorld).foot.active and not (w as CareerWorld).busy()


func _hint_text() -> String:
	if Pad.using_pad:
		return "" if _riding() else Pad.glyphs("A") + " ▸"
	return "ENTER ▸"


## Say a line. Returns when it has been read (or skipped).
func say(who: String, text: String) -> void:
	var v: Array = VOICES.get(who, VOICES["YOU"])
	_lines += 1
	_open_box()
	_who.text = who
	_who.add_theme_color_override("font_color", NAME_COLS.get(who, NAME_COL))
	_hint.modulate.a = 0.0
	_line.text = text
	_line.visible_characters = 0
	_skip = false
	var shown := 0.0
	var since_blip := 99
	while _line.visible_characters < text.length() and not _skip:
		shown += get_process_delta_time() * float(v[1])
		var n := mini(int(shown), text.length())
		while _line.visible_characters < n:
			var ch := text[_line.visible_characters]
			_line.visible_characters += 1
			since_blip += 1
			if ch != " " and since_blip >= int(v[2]):
				since_blip = 0
				_blip(float(v[0]), ch)
			if PAUSE_AT.has(ch) and _line.visible_characters < text.length() \
					and text[_line.visible_characters] == " ":
				shown -= float(PAUSE_AT[ch]) * float(v[1])     # (a breath after the full stop)
				break
		await get_tree().process_frame
	_line.visible_characters = -1
	_skip = false
	_hint.text = _hint_text()
	var hint := create_tween()
	hint.tween_interval(0.6)
	hint.tween_property(_hint, "modulate:a", 1.0, 0.4)
	var hold := 1.1 + 0.045 * text.length()
	while hold > 0.0 and not _skip:
		hold -= get_process_delta_time()
		await get_tree().process_frame
	hint.kill()
	_skip = false
	_close_box_soon()
	advanced.emit()


## The player's own sound, no words to it: the talking noise, short and low.
func murmur() -> void:
	for ch in ["m", "o", "m"]:
		_blip(float(VOICES["YOU"][0]) * 0.86, ch)
		await get_tree().create_timer(0.13).timeout


func _open_box() -> void:
	if not _box.visible:
		_box.modulate.a = 0.0
		_box.visible = true
		create_tween().tween_property(_box, "modulate:a", 1.0, 0.15)
	else:
		_box.modulate.a = 1.0


## Lines that follow each other keep the box up; after the last it fades.
func _close_box_soon() -> void:
	var n := _lines
	await get_tree().create_timer(0.22).timeout
	if n != _lines or _choices.get_child_count() > 0:
		return
	var tw := create_tween()
	tw.tween_property(_box, "modulate:a", 0.0, 0.22)
	await tw.finished
	if n == _lines and _choices.get_child_count() == 0:
		_box.visible = false


## Show a line with choices under it; returns the picked index.
func choose(who: String, text: String, options: Array) -> int:
	_lines += 1
	_open_box()
	_hint.modulate.a = 0.0
	_who.text = who
	_line.text = text
	_line.visible_characters = -1
	_who.visible = who != ""
	_line.visible = text != ""
	var picked := [-1]
	for i in options.size():
		var b := Button.new()
		b.text = str(options[i])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_override("font", UiStyle.bold_font())
		b.add_theme_font_size_override("font_size", 20)
		b.add_theme_stylebox_override("normal", UiStyle.pill(UiStyle.ROW))
		b.add_theme_stylebox_override("hover", UiStyle.pill(UiStyle.ROW_ON))
		b.add_theme_stylebox_override("focus", UiStyle.pill(UiStyle.ROW_ON))
		b.pressed.connect(func() -> void: picked[0] = i)
		_choices.add_child(b)
	(_choices.get_child(0) as Button).grab_focus.call_deferred()
	while picked[0] < 0:
		await get_tree().process_frame
	for c in _choices.get_children():
		c.queue_free()
	_box.visible = false
	_who.visible = true
	_line.visible = true
	return picked[0]


## The end card: black, two words, then back to the road.
func chapter_end(t: String) -> void:
	var black := ColorRect.new()
	black.color = Color(0.02, 0.018, 0.015)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.modulate.a = 0.0
	add_child(black)
	var l := _label(40, TEXT, true)
	l.text = t
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	black.add_child(l)
	var tw := create_tween()
	tw.tween_property(black, "modulate:a", 1.0, 1.6)
	tw.tween_interval(3.5)
	tw.tween_property(black, "modulate:a", 0.0, 1.6)
	await tw.finished
	black.queue_free()


## One voice blip: a short soft square-ish tone, pitched a little by the letter so speech wobbles.
func _blip(base: float, ch: String) -> void:
	if _gen == null:
		return
	var f := base * (1.0 + 0.12 * (float(ch.unicode_at(0) % 7) / 6.0 - 0.5))
	var n := int(22050.0 * 0.055)
	if _gen.get_frames_available() < n:
		return
	for i in n:
		var t := float(i) / 22050.0
		var env := minf(1.0, t / 0.006) * (1.0 - float(i) / n)
		var s := (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)) * env * 0.35
		_gen.push_frame(Vector2(s, s))
