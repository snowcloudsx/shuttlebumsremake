extends Control
## A pair of perspective text panels. All timing follows MediaControl, including seeks.
const TYPE := preload("res://assets/fonts/BarlowCondensed-ExtraBold.ttf")
const ENDPOINT := "https://lrclib.net/api/search?"
var _key := ""
var _request: HTTPRequest
var _lines: Array[Dictionary] = []
var _index := -1
var _time := 0.0
var _retry_at := 0
var _tries := 0
var _cached := {}
var _no_match := false
var _strip: SubViewport
var _ink: Control

# Render only the upper 30% and allocate it only when a lyric is available.
func _prepare_sky() -> void:
	_strip = SubViewport.new()
	_strip.disable_3d = true
	_strip.transparent_bg = true
	_strip.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_strip)
	_ink = Control.new()
	_strip.add_child(_ink)
	_ink.draw.connect(_paint)
	var plane := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	plane.mesh = quad
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plane.ignore_occlusion_culling = true
	plane.custom_aabb = AABB(Vector3.ONE * -100000, Vector3.ONE * 200000)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/lyric_sky.gdshader")
	mat.set_shader_parameter("lettering", _strip.get_texture())
	mat.render_priority = -100
	plane.material_override = mat
	add_child(plane)
	visibility_changed.connect(func(): plane.visible = is_visible_in_tree())
	plane.visible = is_visible_in_tree()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()

func _reset() -> void:
	if _request:
		_request.cancel_request()
		_request.queue_free()
		_request = null
	_lines = []
	_index = -1
	_key = ""
	_no_match = false
	_tries = 0
	_retry_at = 0
	hide()

func tick(enabled: bool, song: Dictionary, seconds: float, riding: bool) -> void:
	var title := str(song.get("title", "")).strip_edges()
	var artist := str(song.get("artist", "")).get_slice(", ", 0).strip_edges()
	if not enabled or title.is_empty() or artist.is_empty() or not str(song.get("app", "")).to_lower().begins_with("spotify"):
		if not _key.is_empty():
			_reset()
		return
	var duration := roundi(float(song.get("length", 0.0)))
	var key := JSON.stringify([artist, title, duration])
	if key != _key:
		_reset()
		_key = key
		if _cached.has(key):
			_lines = _cached[key]
	if not riding or not song.get("playing", false):
		hide()
		return
	if _lines.is_empty() and not _request and _tries < 3 and Time.get_ticks_msec() >= _retry_at:
		_fetch(title, artist, duration)
	_show_at(seconds)

func _fetch(title: String, artist: String, duration: int) -> void:
	_tries += 1
	_retry_at = Time.get_ticks_msec() + 15000 * _tries
	_request = HTTPRequest.new()
	_request.timeout = 9.0
	_request.body_size_limit = 2097152
	add_child(_request)
	_request.request_completed.connect(_received.bind(_request, duration, title))
	var url := ENDPOINT + "track_name=" + title.uri_encode() + "&artist_name=" + artist.uri_encode()
	if _request.request(url, ["User-Agent: Loam/1.0 (in-game synced lyrics)"]) != OK:
		_request.queue_free()
		_request = null

func _received(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, source: HTTPRequest, duration: int, title: String) -> void:
	if source != _request:
		return
	_request.queue_free()
	_request = null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var rows: Variant = JSON.parse_string(body.get_string_from_utf8())
	if rows is not Array:
		return
	_tries = 3
	var best := INF
	for row in rows:
		if row is not Dictionary or row.get("syncedLyrics") is not String:
			continue
		var gap := absf(float(row.get("duration", 0)) - duration) if duration > 0 else 0.0
		# Desktop Spotify can report a shorter duration with crossfade enabled.
		var exact := title.nocasecmp_to(str(row.get("trackName", ""))) == 0
		if gap > (10.0 if exact else 4.0):
			continue
		var score := gap + (0.0 if exact else 2.0)
		if score < best:
			var parsed := parse_lrc(row.syncedLyrics)
			if not parsed.is_empty():
				best = score
				_lines = parsed
	_no_match = _lines.is_empty()
	if not _lines.is_empty():
		if _cached.size() >= 12:
			_cached.erase(_cached.keys()[0])
		_cached[_key] = _lines

static func parse_lrc(raw: String) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	var stamp := RegEx.create_from_string("\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]")
	for line in raw.split("\n", false):
		var tags := stamp.search_all(line)
		if tags.is_empty():
			continue
		var phrase := line.substr(tags[-1].get_end()).strip_edges()
		for tag in tags:
			lines.append({"at": float(tag.get_string(1)) * 60.0 + float(tag.get_string(2)), "phrase": phrase})
	lines.sort_custom(func(a, b): return a.at < b.at)
	return lines

func status() -> String:
	if _key.is_empty() or not _lines.is_empty():
		return ""
	if _no_match:
		return "No synced lyrics"
	return "Finding lyrics…" if _request else "Lyrics offline"


func _show_at(seconds: float) -> void:
	_time = seconds
	while _index >= 0 and _lines[_index].at > seconds:
		_index -= 1
	while _index + 1 < _lines.size() and _lines[_index + 1].at <= seconds:
		_index += 1
	visible = _index >= 0 and _lines[_index].phrase != "" and seconds - _lines[_index].at < 8.0
	if visible:
		if not _strip:
			_prepare_sky()
		_strip.size = Vector2i(maxi(2, ceili(size.x)), maxi(2, ceili(size.y * 0.30)))
		_ink.size = size
		_ink.queue_redraw()
		_strip.render_target_update_mode = SubViewport.UPDATE_ONCE

func _paint() -> void:
	if _index < 0:
		return
	var start: float = _lines[_index].at
	var span := minf(8.0, _lines[_index + 1].at - start) if _index + 1 < _lines.size() else 5.0
	var age := _time - start
	var alpha := smoothstep(0.0, minf(span * 0.2, 0.12), age) * smoothstep(0.0, minf(span * 0.25, 0.28), span - age)
	if alpha <= 0.0:
		return
	var words := str(_lines[_index].phrase).to_upper().split(" ", false)
	var half := ceili(words.size() * 0.5)
	var progress := clampf(age / maxf(span, 0.01), 0.0, 1.0)
	_panel(words.slice(0, half), -1.0 if words.size() > 1 or _index % 2 == 0 else 1.0, progress, alpha)
	if words.size() > 1:
		_panel(words.slice(half), 1.0, progress, alpha)

func _panel(words: PackedStringArray, side: float, progress: float, alpha: float) -> void:
	var travel := 0.62 * smoothstep(0.0, 0.22, progress) + 0.38 * progress
	var center := size * Vector2(0.5 + side * lerpf(0.125, 0.16, travel), 0.085 + 0.012 * travel)
	var scale_px := minf(size.y / 720.0, size.x / 1280.0) * lerpf(0.66, 1.0, travel)
	var rows := PackedStringArray([" ".join(words)])
	if words.size() > 1 and rows[0].length() > 18:
		var mid := ceili(words.size() * 0.5)
		rows = PackedStringArray([" ".join(words.slice(0, mid)), " ".join(words.slice(mid))])
	var width := 1.0
	for row in rows:
		width = maxf(width, TYPE.get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, 52).x)
	scale_px = minf(scale_px, size.x * (0.23 + 0.06 * travel) / width)
	_ink.draw_set_transform_matrix(Transform2D(Vector2(1.0, 0.095 * side) * scale_px, Vector2(-0.06, 1.0) * scale_px, center))
	for i in rows.size():
		var p := Vector2(-width * 0.5, 17.0 + (i - 0.5 * (rows.size() - 1)) * 50.0)
		_ink.draw_string_outline(TYPE, p, rows[i], HORIZONTAL_ALIGNMENT_CENTER, width, 52, 9, Color(0.04, 0.02, 0.06, alpha * 0.85))
		_ink.draw_string(TYPE, p + Vector2(2, 3), rows[i], HORIZONTAL_ALIGNMENT_CENTER, width, 52, Color(0.41, 0.35, 0.95, alpha))
		_ink.draw_string(TYPE, p, rows[i], HORIZONTAL_ALIGNMENT_CENTER, width, 52, Color(1.0, 0.96, 0.88, alpha))
