class_name RemoteNotice
extends CanvasLayer
## A message from the server, read at start and every CHECK_EVERY seconds:
##   <share server>/desktop/notice.json  {"id", "message", "url", "ended"}
## (deploys keep the desktop/ folder, so the file stays put). No file (404): nothing shows.
## - message: a banner at the top with OK (and Open when there's a url); once OK'd it stays away
##   until the id changes.
## - ended: true: a full-screen panel that can't be closed (Open / Quit). It's remembered, so it
##   still shows offline, until the server says otherwise.

const CACHE := "user://notice.json"
const SEEN := "user://notice_seen.txt"
const CHECK_EVERY := 1800.0

var _http: HTTPRequest
var _t := 3.0
var _busy := false
var _shown := {}
var _banner: PanelContainer
var _banner_text: Label
var _banner_open: Button
var _wall: Control
var _wall_text: Label
var _wall_open: Button


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_http = HTTPRequest.new()
	_http.timeout = 20.0
	add_child(_http)
	_http.request_completed.connect(_on_done)
	if FileAccess.file_exists(CACHE):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(CACHE))
		if d is Dictionary:
			apply(d)


func _process(delta: float) -> void:
	if _wall.visible:
		get_tree().paused = true                 # nothing behind it carries on
	_t -= delta
	if _t > 0.0 or _busy:
		return
	_t = CHECK_EVERY
	Account.ensure_loaded()
	var s := Account.server.strip_edges().trim_suffix("/")
	if not s.begins_with("http"):
		return
	_busy = true
	if _http.request(s + "/desktop/notice.json?t=%d" % Time.get_unix_time_from_system()) != OK:
		_busy = false


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	if result != HTTPRequest.RESULT_SUCCESS:
		return                                   # offline: keep what we had
	if code == 404:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CACHE))
		apply({})
		return
	if code != 200:
		return
	var d: Variant = JSON.parse_string(body.get_string_from_utf8())
	if d is not Dictionary:
		return
	var f := FileAccess.open(CACHE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))
		f.close()
	apply(d)


func apply(d: Dictionary) -> void:
	if d == _shown:
		return
	_shown = d
	var msg := str(d.get("message", "")).strip_edges()
	var url := str(d.get("url", "")).strip_edges()
	var url_ok := url.begins_with("https://") or url.begins_with("http://")
	var id := str(d.get("id", msg))
	if bool(d.get("ended", false)):
		_banner.hide()
		_wall_text.text = msg if msg != "" else "This playtest has ended. Thanks for riding!"
		_wall_open.visible = url_ok
		_wall_open.set_meta("url", url)
		_wall.show()
		get_tree().paused = true
		var focus: Button = _wall_open if url_ok else _wall.find_child("Quit", true, false) as Button
		if focus:
			focus.call_deferred("grab_focus")
		return
	if _wall.visible:
		_wall.hide()
		get_tree().paused = false
	if msg == "" or _seen() == id:
		_banner.hide()
		return
	_banner_text.text = msg
	_banner_open.visible = url_ok
	_banner_open.set_meta("url", url)
	_banner.set_meta("id", id)
	_banner.show()
	_banner.reset_size()


func _seen() -> String:
	return FileAccess.get_file_as_string(SEEN).strip_edges() if FileAccess.file_exists(SEEN) else ""


func _ok() -> void:
	var f := FileAccess.open(SEEN, FileAccess.WRITE)
	if f:
		f.store_string(str(_banner.get_meta("id", "")))
		f.close()
	_banner.hide()


func _open(b: Button) -> void:
	OS.shell_open(str(b.get_meta("url", "")))


func _build() -> void:
	# the banner
	_banner = PanelContainer.new()
	_banner.theme = UiStyle.theme()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.06, 0.07, 0.08, 0.94)
	st.set_corner_radius_all(6)
	st.set_content_margin_all(12)
	st.border_color = UiStyle.ORANGE
	st.border_width_bottom = 2
	_banner.add_theme_stylebox_override("panel", st)
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = 64
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_banner_text = UiStyle.label("", 16)
	_banner_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner_text.custom_minimum_size.x = 420
	_banner_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_banner_text)
	_banner_open = Button.new()
	_banner_open.text = "Open"
	_banner_open.pressed.connect(func() -> void: _open(_banner_open))
	row.add_child(_banner_open)
	var ok := Button.new()
	ok.text = "OK"
	ok.pressed.connect(_ok)
	row.add_child(ok)
	_banner.add_child(row)
	_banner.hide()
	add_child(_banner)
	# the wall
	_wall = ColorRect.new()
	(_wall as ColorRect).color = Color(0.05, 0.06, 0.07, 0.97)
	_wall.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wall.mouse_filter = Control.MOUSE_FILTER_STOP
	_wall.theme = UiStyle.theme()
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wall.add_child(centre)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 22)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	centre.add_child(col)
	var title := UiStyle.heading("LOAM", 72, UiStyle.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	_wall_text = UiStyle.label("", 22)
	_wall_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_wall_text.custom_minimum_size.x = 640
	_wall_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_wall_text)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	col.add_child(buttons)
	_wall_open = Button.new()
	_wall_open.text = "Open"
	_wall_open.custom_minimum_size = Vector2(160, 44)
	_wall_open.pressed.connect(func() -> void: _open(_wall_open))
	buttons.add_child(_wall_open)
	if OS.get_name() != "Web":
		var quit := Button.new()
		quit.name = "Quit"
		quit.text = "Quit"
		quit.custom_minimum_size = Vector2(160, 44)
		quit.pressed.connect(func() -> void: get_tree().quit())
		buttons.add_child(quit)
	_wall.hide()
	add_child(_wall)
