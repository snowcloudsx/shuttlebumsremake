class_name ComboScore
extends CanvasLayer
## Settings > Riding > HUD > Combos & run score: chain tricks into one line for a multiplier.
##
## Every trick that's ridden away clean (Progress.trick_landed: airs, whips, spins, flips, scrubs,
## manuals) joins the combo: its points are its XP × POINTS, and the combo pays its points × the
## number of tricks in it. Keep moving: the combo stays open COMBO_WINDOW s after each trick (the
## clock stops in the air, on one wheel and while a landing is still being checked), then it's
## banked into the run score. The same trick again in one combo pays less each time (1/2, 1/3, …).
## Crash and the combo is lost and the run is over; a reset (R, a start flag) ends the run too.
## The best run on each map is kept in user://combo.cfg. XP and levels are not changed by any of it.

const SAVE := "user://combo.cfg"
const COMBO_WINDOW := 2.5
const POINTS := 10
const STOP_SPEED := 1.5            # m/s: stopping banks the combo at once

var main: Node
var enabled := false

var combo_pts := 0                 # points in the open combo, before the multiplier
var combo_n := 0                   # tricks in it
var run_score := 0
var _left := 0.0                   # seconds the combo stays open
var _seen := {}                    # trick (without side / height / metres) -> times in this combo
var _names: Array[String] = []
var _running := false
var _last_pos := Vector3.INF
var _best := {}                    # map key -> best run
var _flash_t := 0.0

var _root: Control
var _combo_lbl: Label
var _names_lbl: Label
var _bar_bg: ColorRect
var _bar: ColorRect
var _run_lbl: Label
var _flash_lbl: Label


func _ready() -> void:
	layer = 5
	var cf := ConfigFile.new()
	if cf.load(SAVE) == OK:
		_best = cf.get_value("best", "runs", {})
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.offset_left = -260.0
	box.offset_right = 260.0
	box.offset_top = 64.0
	box.alignment = BoxContainer.ALIGNMENT_BEGIN
	box.add_theme_constant_override("separation", 4)
	_root.add_child(box)
	_run_lbl = _label(18, Color(UiStyle.TEXT, 0.8))
	box.add_child(_run_lbl)
	_combo_lbl = _label(34, Color("#e6b84a"))
	box.add_child(_combo_lbl)
	_names_lbl = _label(15, Color(UiStyle.TEXT, 0.75))
	_names_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_names_lbl)
	var bar_box := Control.new()
	bar_box.custom_minimum_size = Vector2(0, 5)
	box.add_child(bar_box)
	_bar_bg = ColorRect.new()
	_bar_bg.color = Color(0, 0, 0, 0.35)
	_bar_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bar_bg.anchor_left = 0.3
	_bar_bg.anchor_right = 0.7
	bar_box.add_child(_bar_bg)
	_bar = ColorRect.new()
	_bar.color = Color("#e6b84a")
	_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bar_bg.add_child(_bar)
	_flash_lbl = _label(24, Color("#b5e35a"))
	box.add_child(_flash_lbl)
	_show()


func _label(size: int, colour: Color) -> Label:
	var l := UiStyle.label("", size, colour)
	l.add_theme_font_override("font", UiStyle.bold_font())
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 6)
	return l


## Progress.trick_landed: {name, tricks, air, xp}.
func on_trick(info: Dictionary) -> void:
	if not enabled or not _running:
		return
	var name := String(info.get("name", ""))
	var gain := int(info.get("xp", 0))
	if name == "" or gain <= 0:
		if combo_n > 0:
			_left = COMBO_WINDOW            # a plain hop keeps the line going
		return
	var key := _trick_key(name)
	var times := int(_seen.get(key, 0))
	_seen[key] = times + 1
	combo_pts += roundi(gain * POINTS / float(times + 1))
	combo_n += 1
	_names.append(name if times == 0 else name + " (again)")
	_left = COMBO_WINDOW
	_show()


## The trick without its side, height or length, so "LEFT FLAT WHIP HIGH" repeats "RIGHT FLAT WHIP".
static func _trick_key(name: String) -> String:
	var words: Array[String] = []
	for w in name.split(" ", false):
		if w in ["LEFT", "RIGHT", "HIGH", "SKY", "M", "TO"] or w.is_valid_int():
			continue
		words.append(w)
	return " ".join(words)


func _process(delta: float) -> void:
	if not enabled or main == null:
		_root.visible = false
		return
	var bike = main.get("bike")
	var progress = main.get("progress")
	if bike == null or progress == null:
		return
	var riding: bool = progress._riding()
	_root.visible = riding
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			_flash_lbl.text = ""
	if not riding:
		return
	# a reset or start flag moves the bike in one go: that run is over
	var jumped := _last_pos.distance_to(bike.global_position) > maxf(6.0, bike.linear_velocity.length() * delta * 4.0)
	_last_pos = bike.global_position
	if bool(bike.get("is_crashed")):
		if _running:
			_end_run(true)
		return
	if jumped and _running:
		_end_run(false)
	if not _running:
		_running = true
		run_score = 0
		_show()
	if combo_n == 0:
		return
	var busy: bool = float(bike.get("since_ground")) > 0.08 or String(progress._man_kind) != "" or float(progress._land_t) > 0.0
	if not busy:
		_left -= delta
		if _left <= 0.0 or bike.linear_velocity.length() < STOP_SPEED:
			_bank()
	_bar.anchor_right = clampf(_left / COMBO_WINDOW, 0.0, 1.0)


func _bank() -> void:
	var total := combo_pts * combo_n
	run_score += total
	_flash("+%s" % _num(total) + ("  (%d× COMBO)" % combo_n if combo_n > 1 else ""), Color("#b5e35a"))
	_reset_combo()


func _end_run(crashed: bool) -> void:
	if crashed and combo_n > 0:
		_flash("COMBO LOST", Color("#ff6b5a"))
	elif combo_n > 0:
		run_score += combo_pts * combo_n
	_reset_combo()
	var key := _map_key()
	if run_score > int(_best.get(key, 0)):
		_best[key] = run_score
		var cf := ConfigFile.new()
		cf.set_value("best", "runs", _best)
		cf.save(SAVE)
		if run_score > 0:
			_flash("NEW BEST RUN  %s" % _num(run_score), Color("#e6b84a"))
	_running = false
	_show()


func _reset_combo() -> void:
	combo_pts = 0
	combo_n = 0
	_seen.clear()
	_names.clear()
	_left = 0.0
	_show()


func _flash(text: String, colour: Color) -> void:
	_flash_lbl.text = text
	_flash_lbl.add_theme_color_override("font_color", colour)
	_flash_t = 2.0


func _map_key() -> String:
	var t = main.get("terrain") if main else null
	if t and t.get("style") != null:
		return Terrain.STYLE_KEYS[int(t.style)]
	return "map"


func _show() -> void:
	if _run_lbl == null:
		return
	_run_lbl.text = "RUN %s     BEST %s" % [_num(run_score), _num(int(_best.get(_map_key(), 0)) if main else 0)]
	if combo_n > 0:
		_combo_lbl.text = "%d× COMBO   %s" % [combo_n, _num(combo_pts * combo_n)]
		_names_lbl.text = " + ".join(_names.slice(maxi(_names.size() - 4, 0)))
		_bar_bg.visible = true
	else:
		_combo_lbl.text = ""
		_names_lbl.text = ""
		_bar_bg.visible = false


static func _num(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
