class_name CareerPhone
extends CanvasLayer
## The rider's phone in career mode (career/PLAN.md, Track A). Our own design, no maker's marks.
##
## Pocketed, it only shows banners: a notification drops in at the top right (the app, "now", who,
## the line), a few seconds each, stacked, with a buzz. Taken out (P or D-pad right, or the story
## opening an app) it slides in at the right of the screen over the world: a home screen, apps:
##   Messages  Lucas's thread: day / time dividers, bubbles, a typing bubble before each text
##   Clips     your profile and posts: the clip (CareerClip), views, caption, location, comments
##   Bank      the balance and every line in and out (Career.ledger, so it survives a reload)
##   Store     the online shop: the $140 wheel, delivered Thursday, no conversation attached.
##             It can be bought (flag "ordered_wheel"); nothing in the story stops you
##   Evan's    the shop's parts board, in his handwriting (only once the story gives it: flag "board")
## And the screens the story opens itself: Review (the clip, over and over, Next) and New post (the
## clip, your handle, a caption, a location tag that is on by default and never explained, Post).
##
## Everything it shows is read from Career (threads, posts, money, ledger, flags): the phone keeps
## no state of its own beyond what's on screen, so a loaded career looks the same.

signal opened
signal closed
signal posted(caption: String, tag: String)     # the post screen's Post button
signal reviewed                                  # the review screen's button
signal post_managed(index: int, what: String)    # chapter 2: "deleted" | "tag_off" | "tag_on"
signal request_read(from: String)                # chapter 2: a message request, opened the first time

const W := 380.0            # the phone's size at 1080 p (scaled with the window height)
const H := 772.0
const BODY := Color("#121416")
const SCREEN := Color("#0b0c0d")
const CARD := Color("#17191c")
const LINE := Color(1, 1, 1, 0.07)
const BUBBLE_THEM := Color("#25282d")
const BUBBLE_ME := Color("#c9693a")
const TEXT := Color("#f1ede6")
const DIM := Color(0.95, 0.93, 0.9, 0.52)
const FAINT := Color(0.95, 0.93, 0.9, 0.3)
const ACCENT := Color("#d4743c")
const GOOD := Color("#9fbf63")
const RED := Color("#e0533d")
## Evan's board: what's on it ([what, price]) and what "at cost" means once he says so (Beat 4).
const BOARD := [["SPOKES", "$4"], ["TUBE", "$9"], ["RIM", "$60 USED / $140 NEW"], ["TIRE", "$35"],
	["PADS", "$18"], ["CHAIN", "$22"]]
const AT_COST_PRICE := {"RIM": "$38 USED", "PADS": "$11", "CHAIN": "$14"}
## [id, name, icon colour]
const APPS := [["messages", "Messages", Color("#5f9e58")], ["clips", "Clips", Color("#d4743c")],
	["bank", "Bank", Color("#3f6f8f")], ["store", "Store", Color("#8a6a4a")], ["board", "Evan's", Color("#d9d4c4")]]
## Who wrote each comment in the feed (the script gives the words; these are just the names).
const COMMENTERS := {
	"who is this, genuinely. i know everyone who rides in vermont": "802.sends",
	"flats?? ok": "clipless_carl",
	"is that dunmore? my uncle cut timber up there in the 80s": "mudseason.mo",
	"the trees in the background go hard": "birchgang",
	"pause at 0:04": "frame_by_frame",
	"who is this": "nek.trails",
	"unit nine??? someone cleared unit nine": "802.sends",
	"pause at 0:22": "frame_by_frame",
	"where is that": "greenmtn.gravity",
}
## What stands under a thread's name.
const THREAD_SUB := {"lucas": "Arden Falls"}
const WHEEL_OFFER := {"id": "wheel", "name": "Rear wheel, complete", "price": 140, "note": "Delivered Thursday"}

var career: Career
var is_open := false
var app := "home"
var store_items: Array = []         # [{id, name, price, note}] the story fills it

var _root: Control                  # holds the phone and the banners, scaled to the window
var _phone: Panel
var _screen: Panel
var _wall: TextureRect              # the home screen's wallpaper
var _view: VBoxContainer            # the open app's content (rebuilt on every change)
var _scroll: ScrollContainer
var _head: HBoxContainer
var _title: Label
var _sub: Label
var _back: Button
var _clock: Label
var _banners: VBoxContainer
var _typing_thread := ""            # a typing bubble shows in this thread until the next text
var _typing_dots: Label
var _thread := "lucas"              # the open thread ("" = the list of them, once there's more than one)
var _feed_tab := false              # Clips: other people's clips, not yours
var _sheet: Control                 # a post's open options
var _sheet_from: Button             # the button that opened them
var _post_cb: Callable
var _caption: LineEdit
var _tag_on: CheckButton
var _tag_text := ""
var _clip := 0                      # the clip being reviewed / posted (CareerClip)
var _slide: Tween
var _buzz: AudioStreamPlayer
var _buzz_gen: AudioStreamGeneratorPlayback
var _fonts := {}


func _init(c: Career) -> void:
	career = c
	layer = 60


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_banners = VBoxContainer.new()
	_banners.add_theme_constant_override("separation", 8)
	_banners.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_banners)
	_build_phone()
	_build_buzz()
	career.message_added.connect(_on_message)
	career.money_changed.connect(_on_money)
	career.post_changed.connect(func(_i: int) -> void: if is_open and app == "clips": _refresh_clips())
	career.world_changed.connect(func() -> void: if is_open and app == "home": _show("home"))
	get_viewport().size_changed.connect(_layout)
	_layout()
	_phone.visible = false


func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	var k := vs.y / 1080.0
	_phone.scale = Vector2(k, k)
	_phone.position = Vector2(_rest_x(), (vs.y - H * k) * 0.5)
	_banners.position = Vector2(vs.x - 400.0 * k - 24.0 * k, 64.0 * k)
	_banners.scale = Vector2(k, k)
	_banners.size = Vector2(400.0, 0)


## The clock follows the story's time; banners stand beside the phone while it's out.
func _process(delta: float) -> void:
	if _clock and _clock.text != career_time():
		_clock.text = career_time()
	var vs := get_viewport().get_visible_rect().size
	var k := vs.y / 1080.0
	var want := (_rest_x() - 412.0 * k) if is_open else (vs.x - 424.0 * k)
	_banners.position.x = lerpf(_banners.position.x, want, minf(1.0, delta * 12.0))
	if is_open and is_instance_valid(_scroll):
		_pad_scroll(delta)


## A pad scrolls the screen with the right stick, or the left one where there's nothing to pick.
func _pad_scroll(delta: float) -> void:
	var v := 0.0
	var f := get_viewport().gui_get_focus_owner()
	var picking := f != null and _phone.is_ancestor_of(f)
	for d in Input.get_connected_joypads():
		var r := Input.get_joy_axis(d, JOY_AXIS_RIGHT_Y)
		if absf(r) > 0.2:
			v += r
		var l := Input.get_joy_axis(d, JOY_AXIS_LEFT_Y)
		if not picking and absf(l) > 0.3:
			v += l
	if v != 0.0:
		_scroll.scroll_vertical += int(clampf(v, -1.0, 1.0) * 900.0 * delta)


func _rest_x() -> float:
	var vs := get_viewport().get_visible_rect().size
	return vs.x - (W + 48.0) * vs.y / 1080.0


# ------------------------------------------------------------------ open / close

func toggle() -> void:
	if is_open:
		close()
	else:
		open_app("home")


## Straight into one conversation.
func open_thread(thread: String) -> void:
	_thread = thread
	_open("messages")


func open_app(which: String) -> void:
	_fresh(which)
	_open(which)


## Opening an app starts at its front: the list of threads (with only one there's no list), your
## own clips.
func _fresh(which: String) -> void:
	if which == "messages":
		_thread = "" if career.threads.size() > 1 else str(career.threads.keys()[0] if career.threads.size() == 1 else "lucas")
	elif which == "clips":
		_feed_tab = false


func _open(which: String) -> void:
	var was := is_open
	is_open = true
	_show(which)
	if not was:
		_phone.visible = true
		_slide_to(true)
		opened.emit()


func close() -> void:
	if not is_open:
		return
	if app == "post" or app == "review":     # (these only close by going on)
		return
	if _caption and is_instance_valid(_caption) and _caption.has_focus():
		_caption.release_focus()
	is_open = false
	_slide_to(false)
	closed.emit()


## In from the right edge, out the same way.
func _slide_to(on: bool) -> void:
	if _slide:
		_slide.kill()
	var vs := get_viewport().get_visible_rect().size
	var off := vs.x + 20.0
	if on and _phone.position.x < _rest_x() + 1.0:
		_phone.position.x = off
	_slide = create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	if on:
		_slide.tween_property(_phone, "position:x", _rest_x(), 0.26)
	else:
		_slide.set_ease(Tween.EASE_IN)
		_slide.tween_property(_phone, "position:x", off, 0.2)
		_slide.tween_callback(func() -> void: _phone.visible = false)


## D-pad right puts the phone away from inside an app, before it can hop to a button further right
## (it still moves along the home screen's icons and the Clips tabs).
func _input(e: InputEvent) -> void:
	if not (is_open and e is InputEventJoypadButton and e.pressed and (e as InputEventJoypadButton).button_index == JOY_BUTTON_DPAD_RIGHT):
		return
	var f := get_viewport().gui_get_focus_owner()
	if app in ["home", "post", "review"] or f == null or not _phone.is_ancestor_of(f) or f.name == "FirstTab":
		return
	close()
	get_viewport().set_input_as_handled()


func _unhandled_input(e: InputEvent) -> void:
	var typing_now := _caption != null and is_instance_valid(_caption) and _caption.has_focus()
	if e is InputEventKey and e.pressed and not e.echo:
		var k := (e as InputEventKey).physical_keycode
		if k == KEY_P and not typing_now:
			toggle()
			get_viewport().set_input_as_handled()
		elif k == KEY_ESCAPE and is_open and app != "post" and app != "review":
			_go_back()
			get_viewport().set_input_as_handled()
	elif e is InputEventJoypadButton and e.pressed:
		var b := (e as InputEventJoypadButton).button_index
		if b == JOY_BUTTON_DPAD_RIGHT:
			toggle()
			get_viewport().set_input_as_handled()
		elif b == JOY_BUTTON_B and is_open and app != "post" and app != "review":
			_go_back()
			get_viewport().set_input_as_handled()


func _go_back() -> void:
	if _sheet_open():
		_close_sheet()
	elif app == "home":
		close()
	elif app == "messages" and _thread != "" and career.threads.size() > 1:
		_thread = ""
		_show("messages")
	elif app == "requests":
		_show("clips")
	else:
		_show("home")


# ------------------------------------------------------------------ the phone itself

func _build_phone() -> void:
	_phone = Panel.new()
	_phone.size = Vector2(W, H)
	_phone.add_theme_stylebox_override("panel", _box(BODY, 50, 0, Color("#2a2d31"), 2))
	_root.add_child(_phone)
	var shadow := _box(Color(0, 0, 0, 0), 50)
	shadow.shadow_color = Color(0, 0, 0, 0.45)
	shadow.shadow_size = 24
	var sh := Panel.new()
	sh.size = Vector2(W, H)
	sh.show_behind_parent = true
	sh.add_theme_stylebox_override("panel", shadow)
	_phone.add_child(sh)
	_screen = Panel.new()
	_screen.position = Vector2(11, 11)
	_screen.size = Vector2(W - 22, H - 22)
	_screen.clip_contents = true
	_screen.add_theme_stylebox_override("panel", _box(SCREEN, 40))
	_phone.add_child(_screen)
	_wall = TextureRect.new()
	_wall.texture = _wallpaper()
	_wall.size = _screen.size
	_wall.stretch_mode = TextureRect.STRETCH_SCALE
	_wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var round_off := ShaderMaterial.new()          # (the screen's own rounded corners)
	round_off.shader = Shader.new()
	round_off.shader.code = """shader_type canvas_item;
uniform vec2 size;
void fragment() {
	vec2 q = abs(UV - 0.5) * size - size * 0.5 + 40.0;
	float d = length(max(q, 0.0)) - 40.0;
	COLOR.a *= 1.0 - smoothstep(-0.7, 0.7, d);
}"""
	round_off.set_shader_parameter("size", _screen.size)
	_wall.material = round_off
	_screen.add_child(_wall)
	# the camera's notch
	var notch := Panel.new()
	notch.size = Vector2(86, 24)
	notch.position = Vector2((_screen.size.x - 86) * 0.5, 9)
	notch.add_theme_stylebox_override("panel", _box(Color.BLACK, 12))
	_screen.add_child(notch)
	# status bar: the time, then signal and battery (drawn, no icons from anyone)
	_clock = _label("", 14, TEXT, 600)
	_clock.position = Vector2(30, 11)
	_screen.add_child(_clock)
	var status := StatusIcons.new()
	status.position = Vector2(_screen.size.x - 80, 14)
	_screen.add_child(status)
	# title row: back, title, subtitle
	_head = HBoxContainer.new()
	_head.position = Vector2(12, 46)
	_head.size = Vector2(_screen.size.x - 24, 44)
	_head.add_theme_constant_override("separation", 6)
	_screen.add_child(_head)
	_back = Button.new()
	_back.text = "‹"
	_back.flat = true
	_back.focus_mode = Control.FOCUS_NONE
	_back.add_theme_font_override("font", _font(400))
	_back.add_theme_font_size_override("font_size", 34)
	for st in ["font_color", "font_hover_color", "font_pressed_color"]:
		_back.add_theme_color_override(st, ACCENT)
	_back.pressed.connect(func() -> void: if app != "post" and app != "review": _go_back())
	_head.add_child(_back)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", -2)
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	_head.add_child(tv)
	_title = _label("", 21, TEXT, 700)
	tv.add_child(_title)
	_sub = _label("", 12, DIM)
	tv.add_child(_sub)
	_scroll = ScrollContainer.new()
	_scroll.position = Vector2(16, 96)
	_scroll.size = Vector2(_screen.size.x - 32, _screen.size.y - 96 - 26)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_screen.add_child(_scroll)
	_view = VBoxContainer.new()
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.add_theme_constant_override("separation", 10)
	_scroll.add_child(_view)
	# home bar
	var hb := Panel.new()
	hb.size = Vector2(120, 5)
	hb.position = Vector2((_screen.size.x - 120) * 0.5, _screen.size.y - 13)
	hb.add_theme_stylebox_override("panel", _box(Color(1, 1, 1, 0.4), 3))
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(hb)


## Dusk over a ridge line: the home screen's picture (drawn, so it's ours).
func _wallpaper() -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 0.7, 1.0])
	g.colors = PackedColorArray([Color("#1b2530"), Color("#3a3640"), Color("#6b4a3a"), Color("#141210")])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2(0.5, 0.0)
	t.fill_to = Vector2(0.5, 1.0)
	t.width = 64
	t.height = 256
	return t


## The phone's clock: the story's time of day (flag "time", "7:48" style), else a dusk default.
func career_time() -> String:
	return str(Career.flag("time", "7:48"))


func _show(which: String) -> void:
	app = which
	_clock.text = career_time()
	for c in _view.get_children():
		_view.remove_child(c)
		c.queue_free()
	_typing_dots = null
	_sheet = null
	_back.visible = which != "home" and which != "post" and which != "review"
	_head.visible = which != "home"
	_wall.visible = which == "home"
	_title.text = ""
	_sub.text = ""
	_sub.visible = false
	match which:
		"home": _home()
		"messages":
			if _thread == "":
				_thread_list()
			else:
				_messages(_thread)
		"clips": _clips()
		"requests": _requests()
		"bank": _bank()
		"store": _store()
		"board": _board()
		"post": _post_screen()
		"review": _review()
	_sub.visible = _sub.text != ""
	_scroll.scroll_vertical = 0
	await get_tree().process_frame
	await get_tree().process_frame
	if which == "messages" and _thread != "" and is_instance_valid(_scroll):
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
	_focus_first()


## Something to hold a controller's focus on every screen.
func _focus_first() -> void:
	var f := get_viewport().gui_get_focus_owner()
	if f and _phone.is_ancestor_of(f):
		return
	for n in _view.find_children("*", "BaseButton", true, false):
		if (n as Control).focus_mode != Control.FOCUS_NONE and (n as Control).is_visible_in_tree():
			(n as Control).grab_focus()
			return


# ------------------------------------------------------------------ home

func _home() -> void:
	_gap(22)
	var big := _label(career_time(), 72, TEXT, 300)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_view.add_child(big)
	var day := _label(str(Career.flag("day", "Tuesday, April 2")), 15, Color(1, 1, 1, 0.75), 500)
	day.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_view.add_child(day)
	_gap(54)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 18)
	_view.add_child(grid)
	for a: Array in APPS:
		if a[0] == "board" and not bool(Career.flag("board", false)):
			continue
		grid.add_child(_app_button(a))


func _app_button(a: Array) -> Control:
	var b := Button.new()
	b.flat = true
	b.custom_minimum_size = Vector2(80, 92)
	b.focus_mode = Control.FOCUS_ALL
	var empty := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, empty)
	b.add_theme_stylebox_override("focus", _box(Color(1, 1, 1, 0.08), 16))
	var icon := AppIcon.new(str(a[0]), a[2])
	icon.position = Vector2(10, 2)
	icon.badge = _unread(str(a[0]))
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(icon)
	var l := _label(str(a[1]), 12, Color(1, 1, 1, 0.88), 500)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = Vector2(0, 68)
	l.size = Vector2(80, 18)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)
	b.mouse_entered.connect(func() -> void: icon.scale = Vector2(1.05, 1.05))
	b.mouse_exited.connect(func() -> void: icon.scale = Vector2.ONE)
	icon.pivot_offset = Vector2(30, 30)
	b.pressed.connect(func() -> void:
		_fresh(str(a[0]))
		_show(str(a[0])))
	return b


func _unread(which: String) -> int:
	return int(Career.flag("unread_" + which, 0))


# ------------------------------------------------------------------ messages

## Everyone who's texted you, the latest first.
func _thread_list() -> void:
	_title.text = "Messages"
	var names := career.threads.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return _last_t(a) > _last_t(b))
	for th: String in names:
		var list: Array = career.threads[th]
		if list.is_empty():
			continue
		var m: Dictionary = list[-1]
		var n := career.unread_in(th)
		var h := _row_button(func() -> void:
			_thread = th
			_show("messages"), 68)
		h.add_child(_mid(Avatar.new(th.substr(0, 1).to_upper(), Color("#5f9e58") if th == "lucas" else Color("#3f6f8f"), 46)))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 1)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(_label(th.capitalize(), 16, TEXT, 700))
		var line := _label("Typing…" if _typing_thread == th else str(m["text"]), 13, TEXT if n > 0 else DIM, 500 if n > 0 else 400)
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.clip_text = true
		v.add_child(line)
		h.add_child(v)
		var r := VBoxContainer.new()
		r.alignment = BoxContainer.ALIGNMENT_CENTER
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var day := str(m.get("day", ""))
		var today := day == str(Career.flag("day", ""))
		var at := _label(_ampm(str(m.get("time", "")), m.get("pm", null)) if today else day.get_slice(",", 0).left(3), 11, FAINT, 500)
		at.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		r.add_child(at)
		if n > 0:
			var pill := _pill(str(n), RED)
			pill.size_flags_horizontal = Control.SIZE_SHRINK_END
			r.add_child(pill)
		h.add_child(r)
		_rule()


func _last_t(th: String) -> float:
	var list: Array = career.threads[th]
	return -1.0 if list.is_empty() else float((list[-1] as Dictionary).get("t", 0.0))


func _messages(thread: String) -> void:
	career.read_thread(thread)
	_title.text = thread.capitalize()
	_sub.text = str(THREAD_SUB.get(thread, ""))
	var list: Array = career.threads.get(thread, [])
	if list.is_empty():
		_view.add_child(_note("No messages yet."))
	var last_day := ""
	var prev_from := ""
	for m: Dictionary in list:
		var d := str(m.get("day", ""))
		if d != last_day and d != "":
			last_day = d
			prev_from = ""
			var stamp := _label("%s  %s" % [d.get_slice(",", 0), _ampm(str(m.get("time", "")), m.get("pm", null))], 11, FAINT, 500)
			stamp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_view.add_child(stamp)
		var from := str(m["from"])
		var row := _bubble(str(m["text"]), from == "me", from == prev_from)
		_view.add_child(row)
		prev_from = from
	if not list.is_empty() and (list[-1] as Dictionary).has("read"):      # what they see of you
		_view.add_child(_label("Read %s" % _ampm(str(list[-1]["read"]), list[-1].get("read_pm", null)), 11, FAINT, 500))
	if _typing_thread == thread:
		var row := _bubble("•  •  •", false, prev_from != "" and prev_from != "me")
		_typing_dots = row.find_child("Text", true, false) as Label
		_view.add_child(row)
		_animate_dots()


## "7:48" -> "7:48 PM": by the text's own evening flag (kept with it), else the story's now.
func _ampm(t: String, pm_then: Variant = null) -> String:
	if t == "":
		return ""
	var h := int(t.get_slice(":", 0))
	var pm := bool(pm_then) if pm_then != null else (bool(Career.flag("evening", false)) or (h >= 1 and h <= 6))
	return t + (" PM" if pm else " AM")


func _bubble(text: String, mine: bool, joined: bool) -> Control:
	var row := HBoxContainer.new()
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if mine:
		row.add_child(sp)
	var p := PanelContainer.new()
	var st := _box(BUBBLE_ME if mine else BUBBLE_THEM, 18)
	st.content_margin_left = 13
	st.content_margin_right = 13
	st.content_margin_top = 8
	st.content_margin_bottom = 9
	if joined:                                   # (a run of texts from one person hugs together)
		if mine:
			st.corner_radius_top_right = 6
		else:
			st.corner_radius_top_left = 6
	p.add_theme_stylebox_override("panel", st)
	var l := _label(text, 15, TEXT)
	l.name = "Text"
	var f := _font(400)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	l.custom_minimum_size.x = minf(w + 2.0, 236.0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p.add_child(l)
	row.add_child(p)
	if not mine:
		row.add_child(sp)
	if joined:
		row.add_theme_constant_override("separation", 0)
		var wrap := MarginContainer.new()
		wrap.add_theme_constant_override("margin_top", -7)
		wrap.add_child(row)
		return wrap
	return row


func _animate_dots() -> void:
	var lbl := _typing_dots
	var t := 0
	while is_instance_valid(lbl) and lbl == _typing_dots:
		lbl.text = ["•  ·  ·", "·  •  ·", "·  ·  •"][t % 3]
		t += 1
		await get_tree().create_timer(0.28).timeout


# ------------------------------------------------------------------ clips

func _clips() -> void:
	Career.set_flag("unread_clips", 0)
	_title.text = "Clips"
	if not _others().is_empty():
		var tabs := HBoxContainer.new()
		tabs.add_theme_constant_override("separation", 8)
		for on: bool in [false, true]:
			var tb := _flat_button("For you" if on else "Your clips", func() -> void:
				if _feed_tab != on:
					_feed_tab = on
					_show("clips"), TEXT if _feed_tab == on else DIM)
			tb.alignment = HORIZONTAL_ALIGNMENT_CENTER
			if not on:
				tb.name = "FirstTab"
			tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tb.add_theme_stylebox_override("normal", _box(CARD if _feed_tab == on else Color.TRANSPARENT, 12, 8))
			tabs.add_child(tb)
		_view.add_child(tabs)
		if _feed_tab:
			for k in range(_others().size() - 1, -1, -1):
				_view.add_child(_other_card(_others()[k]))
			return
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	head.add_child(Avatar.new(_handle().substr(0, 1).to_upper(), ACCENT, 52))
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 0)
	hv.add_child(_label("@" + _handle(), 17, TEXT, 700))
	var stats := _label(_stats(), 13, DIM)
	stats.name = "Stats"
	hv.add_child(stats)
	head.add_child(hv)
	_view.add_child(head)
	if bool(Career.flag("sponsor_msg", false)):
		var reqs: Array = Career.flag("requests", [])
		if reqs.is_empty():
			var req := PanelContainer.new()
			req.add_theme_stylebox_override("panel", _box(CARD, 12, 10))
			var rh := HBoxContainer.new()
			var rl := _label("Message requests", 14, TEXT, 600)
			rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rh.add_child(rl)
			rh.add_child(_pill("1", RED))
			req.add_child(rh)
			_view.add_child(req)
		else:                                    # (chapter 2: now it opens)
			var n := reqs.filter(func(r: Dictionary) -> bool: return not bool(r.get("read", false))).size()
			var h := _row_button(func() -> void: _show("requests"), 44, CARD)
			var rl := _label("Message requests", 14, TEXT, 600)
			rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(rl)
			if n > 0:
				h.add_child(_mid(_pill(str(n), RED)))
	_rule()
	if _shown_posts() == 0:
		_view.add_child(_note("Nothing posted yet." if career.posts.is_empty() else "No posts."))
	for i in range(career.posts.size() - 1, -1, -1):
		if not _gone(i):
			_view.add_child(_post_card(i))


func _gone(i: int) -> bool:
	return bool((career.posts[i] as Dictionary).get("deleted", false))


func _shown_posts() -> int:
	var n := 0
	for i in career.posts.size():
		n += 0 if _gone(i) else 1
	return n


func _stats() -> String:
	var total := 0
	for i in career.posts.size():
		total += 0 if _gone(i) else int(career.posts[i]["views"])
	var n := _shown_posts()
	return "%d post%s  ·  %s views" % [n, "" if n == 1 else "s", _num(total)]


## Clips that aren't yours (flag "feed": [{from, clip, caption, tag, views, comments}], oldest first).
func _others() -> Array:
	return Career.flag("feed", [])


func _other_card(p: Dictionary) -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 10)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.add_child(Avatar.new(str(p["from"]).substr(0, 1).to_upper(), Color("#3a3f46"), 30))
	top.add_child(_mid(_label(str(p["from"]), 14, TEXT, 700)))
	wrap.add_child(top)
	wrap.add_child(_card_body(p, str(p["from"])))
	wrap.add_child(_rule(false))
	return wrap


# ---- what you can do about a post (chapter 2, flag "post_options")

func _sheet_open() -> bool:
	return _sheet != null and is_instance_valid(_sheet) and _sheet.visible


func _close_sheet() -> void:
	if not _sheet_open():
		return
	_sheet.visible = false
	_sheet = null
	if is_instance_valid(_sheet_from):
		_sheet_from.grab_focus()


func _options_sheet(i: int) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _box(CARD, 14, 4))
	pc.add_child(v)
	pc.visible = false
	var p: Dictionary = career.posts[i]
	if str(p["tag"]) != "" or str(p.get("tag_was", "")) != "":
		var off := str(p["tag"]) != ""
		v.add_child(_flat_button("Turn off location" if off else "Turn on location", func() -> void:
			career.set_post_tag(i, not off)
			_swap_card(i)
			post_managed.emit(i, "tag_off" if off else "tag_on")))
	var del := _flat_button("Delete post", Callable(), RED)
	v.add_child(del)
	del.pressed.connect(func() -> void:              # asked once: it can't be undone
		if del.text == "Delete post":
			del.text = "Delete it? This can't be undone."
			return
		_drop_card(i))
	del.focus_exited.connect(func() -> void: del.text = "Delete post")
	return pc


## The card again, in its place: nothing else on the screen moves.
func _swap_card(i: int) -> void:
	var old := _view.find_child("Wrap%d" % i, false, false)
	if old == null:
		return
	var at := old.get_index()
	_sheet = null
	_view.remove_child(old)
	old.queue_free()
	var new := _post_card(i)
	_view.add_child(new)
	_view.move_child(new, at)
	var dots := new.find_child("Options", true, false) as Button
	if dots:
		dots.grab_focus()


func _drop_card(i: int) -> void:
	_sheet = null
	var card := _view.find_child("Wrap%d" % i, false, false) as Control
	career.delete_post(i)
	post_managed.emit(i, "deleted")
	if card == null:
		return
	for b in card.find_children("*", "Button", true, false):
		(b as Button).disabled = true
	var tw := create_tween()
	tw.tween_property(card, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func() -> void:
		if is_open and app == "clips" and is_instance_valid(card):
			_show("clips"))


func _post_card(i: int) -> Control:
	var card := _card_body(career.posts[i], _handle(), i if bool(Career.flag("post_options", false)) else -1)
	card.name = "Post%d" % i
	var wrap := VBoxContainer.new()
	wrap.name = "Wrap%d" % i
	wrap.add_theme_constant_override("separation", 12)
	wrap.add_child(card)
	wrap.add_child(_rule(false))
	return wrap


## A clip with everything under it, yours or somebody else's. options >= 0: your post of that index,
## with its options button.
func _card_body(p: Dictionary, who: String, options := -1) -> VBoxContainer:
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 7)
	var clip := CareerClip.Player.new(int(str(p.get("clip", "0"))), 300)
	card.add_child(clip)
	var row := HBoxContainer.new()
	var views := _label("▶ %s views" % _num(int(p["views"])), 14, TEXT, 600)
	views.name = "Views"
	views.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(views)
	var nc := (p["comments"] as Array).size()
	var cc := _label("%d comment%s" % [nc, "" if nc == 1 else "s"], 13, DIM)
	cc.name = "Count"
	row.add_child(cc)
	card.add_child(row)
	if options >= 0:
		var sheet := _options_sheet(options)
		var dots := _flat_button("•••", Callable())
		dots.name = "Options"
		dots.alignment = HORIZONTAL_ALIGNMENT_CENTER
		dots.custom_minimum_size = Vector2(46, 30)
		dots.pressed.connect(func() -> void:
			if sheet.visible:
				_close_sheet()
				return
			_close_sheet()
			_sheet = sheet
			_sheet_from = dots
			sheet.visible = true
			(sheet.find_children("*", "Button", true, false)[0] as Button).grab_focus()
			_see.call_deferred(sheet))
		row.add_child(dots)
		card.add_child(sheet)
	if str(p["caption"]) != "":
		card.add_child(_rich("[b]%s[/b]  %s" % [who, _esc(str(p["caption"]))], 14))
	if str(p["tag"]) != "":
		var tag := HBoxContainer.new()
		tag.add_theme_constant_override("separation", 6)
		var pin := Pin.new()
		pin.custom_minimum_size = Vector2(10, 14)
		tag.add_child(pin)
		tag.add_child(_label(str(p["tag"]), 12, DIM, 500))
		card.add_child(tag)
	var cv := VBoxContainer.new()
	cv.name = "Comments"
	cv.add_theme_constant_override("separation", 6)
	for c: String in p["comments"]:
		cv.add_child(_comment(c))
	card.add_child(cv)
	return card


## Views and comments change while you watch: update the cards in place (no flicker, no jump).
func _refresh_clips() -> void:
	if _feed_tab:
		return
	var stats := _view.find_child("Stats", true, false) as Label
	if stats == null:
		_show("clips")
		return
	stats.text = _stats()
	for i in career.posts.size():
		if _gone(i):
			continue
		var card := _view.find_child("Post%d" % i, true, false)
		if card == null:
			_show("clips")
			return
		var p: Dictionary = career.posts[i]
		(card.find_child("Views", true, false) as Label).text = "▶ %s views" % _num(int(p["views"]))
		var cs: Array = p["comments"]
		(card.find_child("Count", true, false) as Label).text = "%d comment%s" % [cs.size(), "" if cs.size() == 1 else "s"]
		var cv := card.find_child("Comments", true, false) as VBoxContainer
		while cv.get_child_count() < cs.size():
			var c := _comment(str(cs[cv.get_child_count()]))
			c.modulate.a = 0.0
			cv.add_child(c)
			create_tween().tween_property(c, "modulate:a", 1.0, 0.35)


## "handle: words" (the feed's own form, e.g. acct_0408's) or bare words (named from COMMENTERS).
func _comment(c: String) -> Control:
	var who := ""
	var words := c
	var k := c.find(": ")
	if k > 0 and not c.substr(0, k).contains(" "):
		who = c.substr(0, k)
		words = c.substr(k + 2)
	elif COMMENTERS.has(c):
		who = COMMENTERS[c]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var av := Avatar.new(who.substr(0, 1).to_upper() if who != "" else "?", Color("#3a3f46") if who != "acct_0408" else Color("#1d1f22"), 26)
	av.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(av)
	var t := _rich(("[b]%s[/b]  " % who if who != "" else "") + _esc(words), 13)
	row.add_child(t)
	return row


# ---- message requests: people who aren't in your phone (flag "requests": [{from, lines, read}])

func _requests() -> void:
	_title.text = "Message requests"
	var reqs: Array = Career.flag("requests", [])
	var first := []
	for r: Dictionary in reqs:
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10)
		top.add_child(Avatar.new(str(r["from"]).substr(0, 1).to_upper(), Color("#3a3f46"), 34))
		top.add_child(_mid(_label(str(r["from"]), 15, TEXT, 700)))
		_view.add_child(top)
		var k := 0
		for l: String in r["lines"]:
			_view.add_child(_bubble(l, false, k > 0))
			k += 1
		_rule()
		if not bool(r.get("read", false)):
			r["read"] = true                    # (the flag's own array: saved with it)
			first.append(str(r["from"]))
	for f: String in first:
		request_read.emit(f)


# ------------------------------------------------------------------ bank

func _bank() -> void:
	_title.text = "Bank"
	var card := PanelContainer.new()
	var st := _box(Color("#20384a"), 18, 18)
	card.add_theme_stylebox_override("panel", st)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 2)
	cv.add_child(_label("Checking  ··4417", 13, Color(1, 1, 1, 0.7), 500))
	cv.add_child(_label("$%s" % _num(career.money), 44, TEXT, 600))
	cv.add_child(_label("Available", 12, Color(1, 1, 1, 0.55)))
	card.add_child(cv)
	_view.add_child(card)
	_gap(6)
	_view.add_child(_label("Recent", 15, TEXT, 700))
	if career.ledger.is_empty():
		_view.add_child(_note("Nothing yet."))
	for i in range(career.ledger.size() - 1, -1, -1):
		var e: Dictionary = career.ledger[i]
		var row := HBoxContainer.new()
		var lv := VBoxContainer.new()
		lv.add_theme_constant_override("separation", 0)
		lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lv.add_child(_label(str(e["text"]), 14, TEXT, 500))
		lv.add_child(_label(str(e.get("day", "")), 12, DIM))
		row.add_child(lv)
		var d := int(e["delta"])
		row.add_child(_label(("+$%d" if d > 0 else "−$%d") % absi(d), 15, GOOD if d > 0 else TEXT, 600))
		_view.add_child(row)
		_view.add_child(_rule(false))


# ------------------------------------------------------------------ store

func _store() -> void:
	_title.text = "Store"
	var items := store_items.duplicate()
	if bool(Career.flag("wheel_offer", false)):       # (a flag, so it's there after a reload too)
		items.push_front(WHEEL_OFFER)
	if items.is_empty():
		_view.add_child(_note("Nothing you need right now."))
	for it: Dictionary in items:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _box(CARD, 16, 14))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		var pic := WheelPic.new()
		pic.custom_minimum_size = Vector2(0, 150)
		v.add_child(pic)
		v.add_child(_label(str(it["name"]), 17, TEXT, 700))
		var price := int(it.get("price", 0))
		if price > 0:
			v.add_child(_label("$%d" % price, 22, TEXT, 600))
		v.add_child(_label(str(it.get("note", "")), 13, DIM))
		if str(it.get("id", "")) == "wheel":
			if bool(Career.flag("ordered_wheel", false)):
				v.add_child(_label("Ordered. Arrives Thursday.", 14, GOOD, 600))
			else:
				var buy := _big_button("Buy  ·  $%d" % price, func() -> void:
					if career.pay(price, "Online order: rear wheel"):
						Career.set_flag("ordered_wheel", true)
						banner("STORE", "Order placed. Rear wheel, complete. Arrives Thursday.", 3.5, "store")
					else:
						banner("BANK", "Not enough money.", 3.0, "bank")
					_show("store"), v)
				buy.custom_minimum_size.y = 46
		card.add_child(v)
		_view.add_child(card)


# ------------------------------------------------------------------ Evan's board

func _board() -> void:
	_title.text = "Evan's"
	_sub.text = "Main St, Arden Falls  ·  open 8–6"
	var wb := PanelContainer.new()
	var st := _box(Color("#ecebe4"), 6, 16, Color("#b9b6aa"), 6)
	wb.add_theme_stylebox_override("panel", st)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var cost := bool(Career.flag("parts_at_cost", false))
	var ink := Color("#1f2a3a")
	var red := Color("#b8322a")
	var rows := BOARD.duplicate()
	if bool(Career.flag("board_oos", false)):
		rows.insert(1, ["SPOKES (OUT OF STATE)", "$9"])
	for row: Array in rows:
		var h := HBoxContainer.new()
		var what := _marker(str(row[0]), 24, ink)
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(what)
		if cost and AT_COST_PRICE.has(row[0]):
			var old := RichTextLabel.new()
			old.bbcode_enabled = true
			old.fit_content = true
			old.autowrap_mode = TextServer.AUTOWRAP_OFF
			old.scroll_active = false
			old.add_theme_font_override("normal_font", load("res://assets/fonts/BarlowCondensed-Bold.ttf"))
			old.add_theme_font_size_override("normal_font_size", 20)
			old.add_theme_color_override("default_color", Color(ink, 0.45))
			old.text = "[s]%s[/s]" % str(row[1]).get_slice(" /", 0)
			old.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(old)
			h.add_child(_marker("  " + str(AT_COST_PRICE[row[0]]), 24, red))
		else:
			h.add_child(_marker(str(row[1]), 24, ink))
		v.add_child(h)
	var gap := Control.new()
	gap.custom_minimum_size.y = 12
	v.add_child(gap)
	v.add_child(_marker("PIT FUND $%d" % int(Career.flag("pit_fund", 0)), 18, ink))
	wb.add_child(v)
	_view.add_child(wb)
	_gap(4)
	_view.add_child(_note("Cash or card. No holds."))


func _marker(t: String, px: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", load("res://assets/fonts/BarlowCondensed-Bold.ttf"))
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", c)
	return l


# ------------------------------------------------------------------ review + post

## The post screen: the story opens it with the clip's still and the location the game fills in.
## `done` gets (caption, tag) when Post is pressed; the tag is "" if the player cleared it.
func open_post(location: String, done: Callable, clip := 0) -> void:
	_clip = clip
	_tag_text = location
	_post_cb = done
	open_app("post")


## "Then the review screen: the clip." It plays, over and over, until you take it.
func open_review(clip: int) -> void:
	_clip = clip
	open_app("review")


func _review() -> void:
	_title.text = "Lucas sent you a video"
	_view.add_child(CareerClip.Player.new(_clip, 500))
	_gap(4)
	_big_button("Use this clip", func() -> void: reviewed.emit())


func _post_screen() -> void:
	_title.text = "New post"
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.add_child(Avatar.new(_handle().substr(0, 1).to_upper(), ACCENT, 34))
	var hl := _label("@" + _handle(), 15, TEXT, 600)
	hl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(hl)
	_view.add_child(top)
	_view.add_child(CareerClip.Player.new(_clip, 250))
	_caption = LineEdit.new()
	_caption.placeholder_text = "Write a caption…"
	_caption.max_length = 120
	_caption.add_theme_font_override("font", _font(400))
	_caption.add_theme_font_size_override("font_size", 15)
	_caption.add_theme_color_override("font_color", TEXT)
	_caption.add_theme_color_override("font_placeholder_color", FAINT)
	var cs := _box(CARD, 12, 12)
	_caption.add_theme_stylebox_override("normal", cs)
	_caption.add_theme_stylebox_override("focus", _box(CARD, 12, 12, ACCENT, 1))
	_caption.text_submitted.connect(func(_t: String) -> void: _caption.release_focus())
	_view.add_child(_caption)
	var tag := HBoxContainer.new()
	tag.add_theme_constant_override("separation", 8)
	var pin := Pin.new()
	pin.custom_minimum_size = Vector2(10, 14)
	pin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.add_child(pin)
	var tl := _label(_tag_text, 13, TEXT, 500)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.add_child(tl)
	_tag_on = CheckButton.new()
	_tag_on.button_pressed = true            # on by default; the game never says why it matters
	_tag_on.focus_mode = Control.FOCUS_ALL
	_tag_on.toggled.connect(func(on: bool) -> void: tl.modulate.a = 1.0 if on else 0.4)
	tag.add_child(_tag_on)
	_view.add_child(tag)
	_gap(2)
	var post := _big_button("Post", _post_pressed)
	post.grab_focus.call_deferred()


func _post_pressed() -> void:
	var cap := _caption.text.strip_edges()
	var tag := _tag_text if _tag_on.button_pressed else ""
	_caption.release_focus()
	app = "clips"
	posted.emit(cap, tag)
	if _post_cb.is_valid():
		_post_cb.call(cap, tag)
	_show("clips")


# ------------------------------------------------------------------ arriving things

## A typing bubble in `thread` until the next text arrives there.
func typing(thread: String, on: bool) -> void:
	_typing_thread = thread if on else ""
	if is_open and app == "messages" and _thread in ["", thread]:
		_show("messages")


func _on_message(thread: String, m: Dictionary) -> void:
	_typing_thread = ""
	if is_open and app == "messages" and _thread == thread:
		_buzz_once(0.5)
		_show("messages")
		return
	var un: Dictionary = (Career.flag("unread_threads", {}) as Dictionary).duplicate()
	un[thread] = int(un.get(thread, 0)) + 1
	Career.set_flag("unread_threads", un)
	Career.set_flag("unread_messages", int(Career.flag("unread_messages", 0)) + 1)
	if is_open and app == "messages" and _thread == "":
		_buzz_once(0.5)
		_show("messages")
		return
	banner(str(m["from"]).to_upper(), str(m["text"]), 4.5, "messages")


func _on_money(_amount: int, _delta: int) -> void:
	if is_open and app == "bank":
		_show("bank")


## A notification at the top right: the app's icon and name, "now", who, one line. Stacks; each
## goes after a few seconds. `from_app` picks the icon (messages, clips, bank, store, board).
func banner(who: String, text: String, secs := 4.5, from_app := "") -> void:
	if from_app == "":
		from_app = {"CLIPS": "clips", "BANK": "bank", "STORE": "store", "EVAN'S BOARD": "board"}.get(who, "messages")
	var p := PanelContainer.new()
	var st := _box(Color(0.1, 0.105, 0.115, 0.95), 20, 14)
	st.shadow_color = Color(0, 0, 0, 0.35)
	st.shadow_size = 10
	p.add_theme_stylebox_override("panel", st)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var col: Color = Color.GRAY
	var app_name := from_app.capitalize()
	for a: Array in APPS:
		if a[0] == from_app:
			col = a[2]
			app_name = a[1]
	var icon := AppIcon.new(from_app, col)
	icon.scale = Vector2(0.62, 0.62)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(38, 38)
	holder.add_child(icon)
	h.add_child(holder)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var top := HBoxContainer.new()
	var an := _label(app_name.to_upper(), 11, DIM, 600)
	an.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(an)
	top.add_child(_label("now", 11, FAINT))
	v.add_child(top)
	if who != "" and who.to_upper() != app_name.to_upper():
		v.add_child(_label(_title_case(who), 14, TEXT, 700))
	v.add_child(_wrap(text, 14, TEXT))
	h.add_child(v)
	p.add_child(h)
	p.modulate.a = 0.0
	_banners.add_child(p)
	_buzz_once(1.0)
	var tw := create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.2)
	tw.tween_interval(secs)
	tw.tween_property(p, "modulate:a", 0.0, 0.35)
	tw.tween_callback(p.queue_free)


func _title_case(s: String) -> String:
	return s if s.contains("_") or s.contains(".") else s.capitalize()


func note_money(reason: String) -> void:
	Career.set_flag("money_reason", reason)


# ------------------------------------------------------------------ the buzz

func _build_buzz() -> void:
	_buzz = AudioStreamPlayer.new()
	var g := AudioStreamGenerator.new()
	g.mix_rate = 22050.0
	g.buffer_length = 0.5
	_buzz.stream = g
	_buzz.volume_db = -12.0
	add_child(_buzz)
	_buzz.play()
	_buzz_gen = _buzz.get_stream_playback()


## Two short low buzzes, like a phone on a pocket; a pad rumbles with it.
func _buzz_once(k: float) -> void:
	if _buzz_gen == null:
		return
	var n := int(22050.0 * 0.11)
	if _buzz_gen.get_frames_available() < n * 3:
		return
	for pulse in 2:
		for i in n:
			var t := float(i) / 22050.0
			var env := minf(1.0, t / 0.01) * minf(1.0, (0.11 - t) / 0.02)
			var s := (sin(TAU * 170.0 * t) * 0.6 + sin(TAU * 340.0 * t) * 0.25) * env * 0.4 * k
			_buzz_gen.push_frame(Vector2(s, s))
		if pulse == 0:
			for i in int(n * 0.6):
				_buzz_gen.push_frame(Vector2.ZERO)
	if Pad.using_pad:
		Input.start_joy_vibration(0, 0.0, 0.35 * k, 0.25)


# ------------------------------------------------------------------ little helpers

func _handle() -> String:
	return career.handle if career.handle != "" else "you"


## IBM Plex Sans at a weight (the phone's own face; the game's menus are Plex Mono).
func _font(weight: int) -> Font:
	if not _fonts.has(weight):
		var v := FontVariation.new()
		v.base_font = load("res://assets/fonts/IBMPlexSans.ttf")
		var ts := TextServerManager.get_primary_interface()
		v.variation_opentype = {ts.name_to_tag("wght"): weight, ts.name_to_tag("wdth"): 100}
		_fonts[weight] = v
	return _fonts[weight]


func _label(t: String, px: int, c: Color, weight := 400) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", _font(weight))
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", c)
	return l


func _wrap(t: String, px: int, c: Color) -> Label:
	var l := _label(t, px, c)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _rich(bb: String, px: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_font_override("normal_font", _font(400))
	r.add_theme_font_override("bold_font", _font(700))
	r.add_theme_font_size_override("normal_font_size", px)
	r.add_theme_font_size_override("bold_font_size", px)
	r.add_theme_color_override("default_color", TEXT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.text = bb
	return r


func _esc(t: String) -> String:
	return t.replace("[", "[lb]")


func _note(t: String) -> Label:
	var l := _label(t, 14, DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _pill(t: String, c: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var st := _box(c, 10)
	st.content_margin_left = 8
	st.content_margin_right = 8
	p.add_theme_stylebox_override("panel", st)
	p.add_child(_label(t, 12, TEXT, 700))
	return p


func _rule(add := true) -> Control:
	var r := ColorRect.new()
	r.color = LINE
	r.custom_minimum_size.y = 1
	if add:
		_view.add_child(r)
	return r


func _gap(h: float) -> void:
	var g := Control.new()
	g.custom_minimum_size.y = h
	_view.add_child(g)


func _big_button(t: String, done: Callable, into: Container = null) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 50)
	b.add_theme_stylebox_override("normal", _box(ACCENT, 25))
	b.add_theme_stylebox_override("hover", _box(ACCENT.lightened(0.1), 25))
	b.add_theme_stylebox_override("pressed", _box(ACCENT.darkened(0.1), 25))
	b.add_theme_stylebox_override("focus", _box(ACCENT.lightened(0.1), 25, 0, TEXT, 2))
	b.add_theme_font_override("font", _font(700))
	b.add_theme_font_size_override("font_size", 16)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, Color.WHITE)
	b.pressed.connect(done)
	(into if into else _view).add_child(b)
	return b


## A quiet button: words on nothing, lit when you're on it.
func _flat_button(t: String, done: Callable, c := TEXT) -> Button:
	var b := Button.new()
	b.text = t
	b.focus_mode = Control.FOCUS_ALL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 42)
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, _box(Color.TRANSPARENT, 10, 8))
	for st in ["hover", "pressed"]:
		b.add_theme_stylebox_override(st, _box(Color(1, 1, 1, 0.06), 10, 8))
	b.add_theme_stylebox_override("focus", _box(Color(1, 1, 1, 0.08), 10, 8))
	b.add_theme_font_override("font", _font(600))
	b.add_theme_font_size_override("font_size", 14)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		b.add_theme_color_override(st, c)
	if done.is_valid():
		b.pressed.connect(done)
	b.focus_entered.connect(func() -> void: _see.call_deferred(b))
	return b


## A whole row to press, in the view; fill the box it gives back.
func _row_button(done: Callable, high: float, c := Color.TRANSPARENT) -> HBoxContainer:
	var b := _flat_button("", done)
	b.custom_minimum_size.y = high
	b.add_theme_stylebox_override("normal", _box(c, 12, 8))
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 0)
	h.offset_left = 8
	h.offset_right = -8
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 12)
	b.add_child(h)
	_view.add_child(b)
	return h


## Centred up and down in its row.
func _mid(c: Control) -> Control:
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _see(c: Control) -> void:
	if is_instance_valid(c) and c.is_inside_tree() and is_instance_valid(_scroll):
		_scroll.ensure_control_visible(c)


func _box(c: Color, r: int, pad := 0, border := Color.TRANSPARENT, bw := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.set_content_margin_all(pad)
	s.anti_aliasing = true
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	return s


static func _num(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


# ------------------------------------------------------------------ drawn bits (no icon fonts)

## An app's icon: a rounded square in its colour with a plain drawn mark; a red count if unread.
class AppIcon extends Control:
	var kind := ""
	var col := Color.GRAY
	var badge := 0

	func _init(k: String, c: Color) -> void:
		kind = k
		col = c
		size = Vector2(60, 60)
		custom_minimum_size = size

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(15)
		sb.anti_aliasing = true
		draw_style_box(sb, r)
		var w := Color(1, 1, 1, 0.95) if kind != "board" else Color("#1f2a3a")
		var c := size * 0.5
		match kind:
			"messages":
				var b := StyleBoxFlat.new()
				b.bg_color = w
				b.set_corner_radius_all(11)
				b.anti_aliasing = true
				draw_style_box(b, Rect2(c + Vector2(-17, -14), Vector2(34, 24)))
				draw_colored_polygon(PackedVector2Array([c + Vector2(-9, 8), c + Vector2(-1, 8), c + Vector2(-12, 17)]), w)
			"clips":
				draw_arc(c, 17, 0, TAU, 40, w, 3.0, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-6, -9), c + Vector2(10, 0), c + Vector2(-6, 9)]), w)
			"bank":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-18, -6), c + Vector2(0, -17), c + Vector2(18, -6)]), w)
				for x in [-12, -4, 4, 12]:
					draw_rect(Rect2(c + Vector2(x - 2, -3), Vector2(4, 13)), w)
				draw_rect(Rect2(c + Vector2(-18, 12), Vector2(36, 4)), w)
			"store":
				draw_rect(Rect2(c + Vector2(-14, -6), Vector2(28, 22)), w)
				draw_arc(c + Vector2(0, -6), 7, PI, TAU, 16, w, 3.0, true)
			"board":
				draw_rect(Rect2(c + Vector2(-17, -13), Vector2(34, 24)), Color("#ffffff"))
				draw_rect(Rect2(c + Vector2(-17, -13), Vector2(34, 24)), Color("#8b887c"), false, 2.0)
				for i in 3:
					draw_line(c + Vector2(-12, -7 + i * 6), c + Vector2(6 - i * 4, -7 + i * 6), w, 2.0)
				draw_line(c + Vector2(-8, 11), c + Vector2(-12, 19), Color("#8b887c"), 2.0)
				draw_line(c + Vector2(8, 11), c + Vector2(12, 19), Color("#8b887c"), 2.0)
		if badge > 0:
			var bc := Vector2(size.x - 2, 2)
			draw_circle(bc, 10, Color("#e0533d"))
			var f := ThemeDB.fallback_font
			var t := str(badge)
			var tw := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			draw_string(f, bc + Vector2(-tw * 0.5, 4.5), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


## Signal bars and a battery, drawn.
class StatusIcons extends Control:
	func _init() -> void:
		size = Vector2(56, 12)

	func _draw() -> void:
		var w := Color(1, 1, 1, 0.9)
		for i in 4:
			var h := 3.0 + i * 2.5
			draw_rect(Rect2(Vector2(i * 4.5, 11 - h), Vector2(3, h)), w if i < 3 else Color(1, 1, 1, 0.35))
		var b := Rect2(Vector2(26, 1), Vector2(22, 10))
		draw_rect(b, Color(1, 1, 1, 0.55), false, 1.2)
		draw_rect(Rect2(b.position + Vector2(2, 2), Vector2(13, 6)), w)
		draw_rect(Rect2(Vector2(49, 4), Vector2(2, 4)), Color(1, 1, 1, 0.55))


## A round avatar with an initial.
class Avatar extends Control:
	var letter := ""
	var col := Color.GRAY
	var d := 40.0

	func _init(l: String, c: Color, diameter: float) -> void:
		letter = l
		col = c
		d = diameter
		custom_minimum_size = Vector2(d, d)

	func _draw() -> void:
		draw_circle(Vector2(d, d) * 0.5, d * 0.5, col)
		var f := ThemeDB.fallback_font
		var px := int(d * 0.45)
		var tw := f.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		draw_string(f, Vector2(d * 0.5 - tw * 0.5, d * 0.5 + px * 0.36), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(1, 1, 1, 0.92))


## A map pin.
class Pin extends Control:
	func _draw() -> void:
		var c := Vector2(size.x * 0.5, 5)
		var col := Color(0.95, 0.93, 0.9, 0.6)
		draw_circle(c, 5, col)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-4.3, 2.5), c + Vector2(4.3, 2.5), c + Vector2(0, 9)]), col)
		draw_circle(c, 2, Color("#0b0c0d"))


## The store's product shot: a rear wheel, drawn.
class WheelPic extends Control:
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#e9e6df"))
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.42
		draw_arc(c, r, 0, TAU, 64, Color("#1b1b1b"), r * 0.16, true)
		draw_arc(c, r * 0.86, 0, TAU, 64, Color("#4a4d52"), r * 0.08, true)
		for i in 32:
			var a := TAU * i / 32.0
			var hub := c + Vector2(cos(a + 0.3), sin(a + 0.3)) * r * 0.1
			draw_line(hub, c + Vector2(cos(a), sin(a)) * r * 0.82, Color("#8d9096"), 1.0, true)
		draw_circle(c, r * 0.13, Color("#2c2e31"))
		for i in 6:
			var a := TAU * i / 6.0
			draw_circle(c + Vector2(cos(a), sin(a)) * r * 0.22, r * 0.05, Color("#2c2e31"))
