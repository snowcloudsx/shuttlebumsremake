extends Node3D
## Replay system, laid out like the reference video (inspiration/Download(7).mp4).
##
## Recording: the bike rig and skinned rider at 30 Hz, run after run. Every restart starts
## a new run; the session keeps the most recent runs (about 10 minutes in total) on one
## timeline, with a tick at each run start.
##
## Playback uses separate visuals so scrubbing can't touch the live rigid bodies. Cameras:
## chase, low filmer, side track, helmet cam, chin cam, drone, tripod, pan & follow (a filmer
## who swings in behind once you pass), keyframes and a free camera. The filmer cameras are
## planned from the whole recording (ReplayShots), so a shot is the same every time it's
## watched, scrubbed or cut to. Director mode plays camera cuts, eased slow-motion ranges and
## keyframed camera moves (fixed / tracking / following keys, so a stationary shot can turn
## into a moving one). The timeline marks every jump and crash of the runs (with a speed
## graph); J / L hop between them. Trim, loop, photos, an automatic edit, a jump-stats card,
## the riding line in 3D, cinematic bars, a handheld feel, and clips saved to user://replays
## (zstd). Videos: the browser records the canvas with MediaRecorder; the desktop game renders the
## clip in a second copy of the game (Movie Maker mode: a fixed 60 fps clock with the sound mixed in
## step, however slow each frame is) at up to 4K with Ultra graphics, into a Motion-JPEG .avi with
## sound (AviWriter), saved where the player picks (Videos/Loam by default).

const STEP := 1.0 / 30.0
const SESSION_FRAMES := 30 * 600          # about 10 minutes across all runs
const RUN_FRAMES := 30 * 300              # one run keeps its last 5 minutes
const SAVE_DIR := "user://replays"
const PHOTO_DIR := "user://photos"
const FILE_EXT := ".mtbreplay"
const FILE_VERSION := 2                   # 2: camera keyframes (1 still loads)
const RATES := [1.0, 0.5, 0.25]
const SLOW_RATE := 0.3                     # director-mode slow motion
const CAMERAS := ["Chase", "Low filmer", "Side track", "Helmet cam", "Chin cam", "Drone", "Tripod",
	"Pan & follow", "Keyframes", "Free cam"]
const CAM_KEYS := 8
const CAM_FREE := 9
const RAMP := 0.3                          # s slow motion takes to ease in and out
const BARS_ASPECT := 2.39                  # cinematic bars
const VIDEO_DIR := "Loam"                 # desktop videos: <Videos>/Loam
const ORANGE := Color("#d4743c")           # clay (Loam palette, UiStyle)
const TEAL := Color("#4fd6c4")
const TEXT := Color("#efe7da")
const DIM := Color("#a39a8c")
const PANEL := Color(0.07, 0.055, 0.042, 0.86)
const VIDEO_FPS := 30
const VIDEO_TAIL := 0.4                    # seconds held on the last frame before the file is closed
const RENDER_FPS := 60                     # desktop videos
const RENDER_SIZES := [Vector2i(3840, 2160), Vector2i(2560, 1440), Vector2i(1920, 1080)]
const RENDER_NAMES := ["4K", "1440p", "1080p"]
const RENDER_MB := [0.6, 0.3, 0.18]        # rough MB per frame at each size (for the size estimate)
const RENDER_DIR := "user://render"        # job clip + options, progress, result
## Browser side of "Download video": records the game canvas (and the game's sound, through the
## tap that export_presets.cfg html/head_include puts on every connection to the speakers) with
## MediaRecorder, then downloads the file. MP4 where the browser can encode it, else WebM.
const VIDEO_JS := """
window.mtbRec = window.mtbRec || (function () {
	var R = { state: 'idle', ext: '', error: '', audio: false, rec: null, chunks: [], name: '', cancelled: false };
	var TYPES = ['video/mp4;codecs=avc1.640028,mp4a.40.2', 'video/mp4;codecs=avc1.42E01E,mp4a.40.2',
		'video/mp4;codecs=avc1,mp4a.40.2', 'video/mp4', 'video/webm;codecs=vp9,opus',
		'video/webm;codecs=vp8,opus', 'video/webm'];
	R.start = function (name, fps) {
		try {
			if (!window.MediaRecorder) { throw new Error('this browser cannot record video'); }
			var canvas = document.getElementById('canvas') || document.querySelector('canvas');
			var stream = canvas.captureStream(fps);
			R.audio = false;
			(window.__mtbAudioCtxs || []).forEach(function (ctx) {
				if (R.audio || !ctx.__mtbTap || ctx.state === 'closed') { return; }
				if (!ctx.__mtbOut) {
					ctx.__mtbOut = ctx.createMediaStreamDestination();
					ctx.__mtbTap.connect(ctx.__mtbOut);
				}
				ctx.__mtbOut.stream.getAudioTracks().forEach(function (t) { stream.addTrack(t); R.audio = true; });
			});
			var type = TYPES.find(function (t) { return MediaRecorder.isTypeSupported(t); }) || '';
			R.ext = type.indexOf('mp4') >= 0 ? 'mp4' : 'webm';
			R.rec = new MediaRecorder(stream, { mimeType: type, videoBitsPerSecond: 12000000, audioBitsPerSecond: 192000 });
			R.chunks = [];
			R.name = name;
			R.cancelled = false;
			R.rec.ondataavailable = function (e) { if (e.data && e.data.size) { R.chunks.push(e.data); } };
			R.rec.onstop = function () {
				stream.getVideoTracks().forEach(function (t) { t.stop(); });
				if (!R.cancelled && R.chunks.length) {
					var blob = new Blob(R.chunks, { type: (type || 'video/' + R.ext).split(';')[0] });
					var a = document.createElement('a');
					a.href = URL.createObjectURL(blob);
					a.download = R.name + '.' + R.ext;
					document.body.appendChild(a);
					a.click();
					a.remove();
					setTimeout(function () { URL.revokeObjectURL(a.href); }, 60000);
				}
				R.chunks = [];
				R.state = 'idle';
			};
			R.rec.start(1000);
			R.state = 'recording';
			return 'ok';
		} catch (e) {
			R.state = 'idle';
			R.error = String(e && e.message || e);
			return 'error';
		}
	};
	R.stop = function (cancel) {
		R.cancelled = !!cancel;
		if (R.rec && R.rec.state !== 'inactive') { R.state = 'finishing'; R.rec.stop(); }
	};
	return R;
})();
"""
const RideAudio := preload("res://scripts/ride_audio.gd")
const TireDust := preload("res://scripts/tire_dust.gd")
const ReplayShots := preload("res://scripts/replay_shots.gd")
const AviWriter := preload("res://scripts/avi_writer.gd")

class Frame:
	var bike_pose: Transform3D
	var rider_pose: Transform3D
	var parts: Array[Transform3D] = []
	var bones: Array[Transform3D] = []
	var heading: Vector3
	var speed: float
	var crashed: bool
	var steer := 0.0
	var steer_y := 0.0
	var body := 0.0
	var body_y := 0.0
	var susp := Vector2.ZERO
	var head := Vector3(0, 1.3, 0)          # helmet-cam and chin-cam mounts, in bike-frame space
	var chest := Vector3(0, 1.2, -0.3)      # (the chin mount; the name is kept for saved clips)
	var head_basis := Basis()               # head orientation in bike-frame space
	var audio: RideAudio.Frame
	var dust: TireDust.Frame

class Run:
	var frames: Array[Frame] = []
	var number := 1

	func length() -> float:
		return maxf(0.0, (frames.size() - 1) * STEP)

## The timeline: the playhead, the speed of the ride as a faint graph, markers for every jump
## (yellow, width = airtime) and crash (red), camera cuts (blue), keyframes (teal diamonds),
## slow motion and the trim range. Click / drag scrubs.
class TimelineBar extends Control:
	signal seek(t: float)
	var total := 1.0
	var playhead := 0.0
	var run_starts: Array[float] = []
	var cuts: Array = []
	var slow: Array = []
	var trim := Vector2(-1, -1)
	var events: Array = []
	var keys: Array = []
	var graph := PackedVector2Array()       # (t, 0..1 speed) samples
	var loop := false

	func _gui_input(event: InputEvent) -> void:
		var press: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
		var drag: bool = event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		if press or drag:
			seek.emit(clampf(event.position.x / maxf(size.x, 1.0), 0.0, 1.0) * total)
			accept_event()

	func _x(t: float) -> float:
		return clampf(t / maxf(total, 0.001), 0.0, 1.0) * size.x

	func _draw() -> void:
		var mid := size.y * 0.5 + 4.0
		# speed graph behind the bar
		if graph.size() > 1:
			var pts := PackedVector2Array()
			for g in graph:
				pts.append(Vector2(_x(g.x), mid - 5.0 - g.y * (mid - 7.0)))
			draw_polyline(pts, Color(1, 1, 1, 0.3), 1.5, true)
		draw_rect(Rect2(0, mid - 3, size.x, 6), Color(1, 1, 1, 0.22))
		for r: Vector2 in slow:
			draw_rect(Rect2(_x(r.x), mid - 5, maxf(_x(r.y) - _x(r.x), 2.0), 10), Color("#f2c94c", 0.55))
		draw_rect(Rect2(0, mid - 3, _x(playhead), 6), Color(1, 1, 1, 0.55))
		for e: Dictionary in events:
			var x0 := _x(e.t0)
			if e.kind == "jump":
				var w := maxf(_x(e.t1) - x0, 3.0)
				draw_rect(Rect2(x0, mid - 3, w, 6), Color("#ffd166", 0.95))
				draw_colored_polygon(PackedVector2Array([Vector2(x0 + w * 0.5 - 4, mid + 13), Vector2(x0 + w * 0.5 + 4, mid + 13),
					Vector2(x0 + w * 0.5, mid + 7)]), Color("#ffd166"))
			else:
				var c := Color("#ff5a5a")
				draw_line(Vector2(x0 - 4, mid + 7), Vector2(x0 + 4, mid + 15), c, 2.0)
				draw_line(Vector2(x0 + 4, mid + 7), Vector2(x0 - 4, mid + 15), c, 2.0)
		for t: float in run_starts:
			draw_line(Vector2(_x(t), mid - 9), Vector2(_x(t), mid + 9), Color(1, 1, 1, 0.85), 2.0)
		for c: Dictionary in cuts:
			var x := _x(c.t)
			draw_colored_polygon(PackedVector2Array([Vector2(x - 5, mid - 15), Vector2(x + 5, mid - 15),
				Vector2(x, mid - 8)]), Color("#3d8bff"))
		for k: Dictionary in keys:
			var x := _x(k.t)
			draw_colored_polygon(PackedVector2Array([Vector2(x, mid - 19), Vector2(x + 5, mid - 14), Vector2(x, mid - 9),
				Vector2(x - 5, mid - 14)]), Color("#4fd6c4"))
		if keys.size() > 1:
			draw_line(Vector2(_x(keys[0].t), mid - 14), Vector2(_x(keys[-1].t), mid - 14), Color("#4fd6c4", 0.45), 2.0)
		if trim.x >= 0.0:
			for t: float in [trim.x, trim.y]:
				var x := _x(t)
				draw_line(Vector2(x, mid - 13), Vector2(x, mid + 13), Color("#f08a3c"), 3.0)
			draw_rect(Rect2(_x(trim.x), mid + 7, _x(trim.y) - _x(trim.x), 3), Color("#f08a3c", 0.8))
		var px := _x(playhead)
		draw_line(Vector2(px, mid - 16), Vector2(px, mid + 16), Color("#f08a3c"), 3.0)


signal closed
signal edit_requested(point: Vector3, heading: Vector3, guide: PackedVector3Array)

var bike: Bike
var terrain: Terrain
var audio: RideAudio
var map_name := ""
var active := false

# --- recording
var _runs: Array[Run] = []
var _retired: Array = []
var _sample_time := 0.0
var _after_crash := 0.0
var _next_number := 1
var _source_parts: Array[Node3D]

# --- playback
var _view_runs: Array[Run] = []           # live session, or a loaded clip
var _viewing_saved := ""
var _starts: Array[float] = []
var _total := 0.0
var _playhead := 0.0
var _playing := false
var _rate_i := 0
var _camera_i := 0
var _director := true
var _cuts: Array = []                      # [{t, cam}] sorted by t
var _slow: Array = []                      # [Vector2(t0, t1)]
var _slow_start := -1.0
var _trim := Vector2(-1, -1)
var _last_event := Vector2i(-1, -1)        # run, frame of the last audio / dust event played
var _scrub := 0.0
var _hide_ui := false
var _recording := false                    # "Download video" is playing the clip into the recorder
var _rec_tail := 0.0
var _rec_hide_was := false
var _cam_continuous := false
var _shots := ReplayShots.new()
var _keys: Array = []                      # camera keyframes [{t, mode, pos, rot, fov}] sorted by t
var _key_mode := ReplayShots.Key.TRACK
var _subject := Vector3.ZERO
var _free_xf := Transform3D()
var _free_fov := 60.0
var _free_look := false                    # right mouse held: mouse looks, WASD QE fly
var _loop := false
var _bars := false
var _handheld := true
var _show_line := false
var _video_stats := false
var _line: MeshInstance3D
var _line_run := -1
var _avi: AviWriter
var _avi_cap: AudioEffectCapture
var _avi_fps_was := 0
var _rec_desktop := false
var _rec_audio := PackedVector2Array()
var _rec_samples := 0
var _menu_page := "main"
var _video_fps := VIDEO_FPS
var _enc: Array = []                       # JPEG encodes in flight on worker threads, in frame order
var _render_size := 0                      # RENDER_SIZES index
var _render_ultra := true
var _render_pid := -1                      # the rendering copy of the game (desktop)
var _render_out := ""
var _render_label := ""
var _render_t0 := 0
var _render_fps_was := 0
var _render_child := false                 # this copy of the game is the one rendering
var _render_total := 0
var _render_box: PanelContainer
var _render_title: Label
var _render_bar: ProgressBar
var _render_info: Label
var _render_buttons: HBoxContainer

# --- visuals
var _visual_parts: Array[Node3D] = []
var _visual_bike: Node3D
var _visual_rider: RiderSkin
var _visual_dust: TireDust
var _live_ragdoll: Ragdoll
var _camera: Camera3D
var _head := HeadCam.new()
var _fisheye: MeshInstance3D

# --- UI
var _overlay: CanvasLayer
var _ui_root: Control
var _title_sub: Label
var _rate_pill: PanelContainer
var _rate_label: Label
var _cam_label: Label
var _gauges: Gauges
var _hints: HBoxContainer
var _hint_sig := ""
var _bar: TimelineBar
var _state_label: Label
var _state_icon: TextureRect
var _state_rate: Label
var _time_label: Label
var _toast: Label
var _toast_t := 0.0
var _menu: PanelContainer
var _menu_box: VBoxContainer
var _card: PanelContainer
var _card_title: Label
var _card_body: Label
var _bar_top: ColorRect
var _bar_bottom: ColorRect
var _saved: PanelContainer
var _saved_list: VBoxContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_source_parts = bike.replay_parts()
	_camera = Camera3D.new()
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.near = 0.05
	add_child(_camera)
	_fisheye = HeadCam.make_fisheye(_camera)
	_visual_dust = TireDust.new()
	add_child(_visual_dust)
	_build_overlay()


# ================================================================== recording

## A restart: the current run is finished and a new one begins (older runs are kept).
func clear() -> void:
	_sample_time = 0.0
	_after_crash = 0.0
	if not _runs.is_empty() and _runs[-1].frames.size() < 15:
		_runs[-1].frames.clear()
		return
	var run := Run.new()
	run.number = _next_number
	_next_number += 1
	_runs.append(run)
	_trim_session()


func has_clip() -> bool:
	for run in _runs:
		if run.frames.size() > 1:
			return true
	return false


func record(delta: float, ragdoll: Ragdoll) -> void:
	if _runs.is_empty():
		clear()
	if bike.is_crashed:
		_after_crash += delta
		if _after_crash > 3.0:
			return
	_sample_time += delta
	if _sample_time < STEP - 0.000001:
		return
	_sample_time -= STEP
	var frame := Frame.new()
	frame.bike_pose = bike._v10.global_transform
	var skin := ragdoll.skin if is_instance_valid(ragdoll) and is_instance_valid(ragdoll.skin) else bike.rider.skin
	frame.rider_pose = skin.global_transform
	for part in _source_parts:
		frame.parts.append(part.transform)
	for i in skin.skeleton.get_bone_count():
		frame.bones.append(skin.skeleton.get_bone_pose(i))
	var heading := bike.linear_velocity
	heading.y = 0.0
	if heading.length_squared() < 1.0:
		heading = -bike.global_basis.z
		heading.y = 0.0
	frame.heading = heading.normalized() if heading.length_squared() > 0.001 else Vector3.FORWARD
	frame.speed = bike.speed
	frame.crashed = bike.is_crashed
	frame.steer = bike.in_steer
	frame.steer_y = bike.in_brake - bike.in_throttle
	frame.body = bike.in_whip
	frame.body_y = bike.in_pitch
	frame.susp = bike.suspension_travel()
	if not bike.is_crashed:
		var to_bike := frame.bike_pose.affine_inverse()
		var r: Rider = bike.rider
		var head: Vector3 = r.segment_global("head")[0]
		var hb := Basis(Vector3.UP, r.counter_yaw) * Basis(Vector3.BACK, r.counter_roll) 			* Basis(Vector3.RIGHT, -r.lean_fb * 0.12)
		var bb := bike.global_basis.orthonormalized()
		frame.head = to_bike * (head + bb * (hb * Vector3(0, 0.17, -0.06)))
		frame.chest = to_bike * (head + bb * (hb * Vector3(0, -0.09, -0.155)))
		frame.head_basis = hb
	frame.audio = audio.capture_frame()
	frame.dust = bike.capture_dust()
	var run := _runs[-1]
	run.frames.append(frame)
	if run.frames.size() > RUN_FRAMES:
		run.frames.pop_front()


func _trim_session() -> void:
	var count := 0
	for run in _runs:
		count += run.frames.size()
	while _runs.size() > 1 and count > SESSION_FRAMES:
		var old: Run = _runs.pop_front()
		count -= old.frames.size()
		_retired.append(old.frames)


# ================================================================== open / close

func open(ragdoll: Ragdoll) -> void:
	if active or not has_clip():
		return
	_view_runs.assign(_runs.filter(func(r: Run) -> bool: return r.frames.size() > 1))
	_viewing_saved = ""
	_begin(ragdoll)
	# start at the beginning of the latest run, like the video
	_seek(_starts[-1])


func open_saved(path: String, ragdoll: Ragdoll) -> bool:
	var data := _read_file(path)
	if data.is_empty():
		return false
	if active:
		_end_visuals()
		active = false
	_view_runs.assign(data["runs"])
	_cuts = data.get("cuts", [])
	_slow = data.get("slow", [])
	_trim = data.get("trim", Vector2(-1, -1))
	_camera_i = int(data.get("camera", 0))
	_keys = data.get("keys", [])
	_viewing_saved = String(data.get("title", path.get_file().get_basename()))
	_begin(ragdoll, true)
	_seek(_trim.x if _trim.x >= 0.0 else 0.0)
	_toast_show("Loaded saved clip")
	return true


func _begin(ragdoll: Ragdoll, keep_edits := false) -> void:
	active = true
	_live_ragdoll = ragdoll
	bike.hide()
	if is_instance_valid(_live_ragdoll):
		_live_ragdoll.hide()
	_visual_bike = bike._v10.duplicate(0)
	_visual_bike.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_visual_bike)
	_visual_parts.clear()
	for part in _source_parts:
		_visual_parts.append(_visual_bike.get_node(bike._v10.get_path_to(part)))
	_visual_rider = RiderSkin.new()
	_visual_rider.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_visual_rider)
	_camera.make_current()
	_starts.clear()
	_total = 0.0
	for run in _view_runs:
		_starts.append(_total)
		_total += run.length() + STEP
	_total = maxf(_total - STEP, STEP)
	if not keep_edits:
		_cuts = []
		_slow = []
		_keys = []
		_trim = Vector2(-1, -1)
	if _camera_i == CAM_FREE:
		_camera_i = 0
	_shots.setup(_view_runs, _starts, terrain)
	_line_run = -1
	_build_graph()
	_slow_start = -1.0
	_rate_i = 0
	_hide_ui = false
	audio.set_replaying(true)
	_overlay.show()
	_menu.hide()
	_saved.hide()
	_refresh_bar()
	_set_playing(true)


func close() -> void:
	if not active:
		return
	if _recording:
		_stop_video(true)
	if _render_pid >= 0:
		_cancel_render()
	_render_box.hide()
	if _free_look:
		_free_look = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	active = false
	_end_visuals()
	if is_instance_valid(_live_ragdoll):
		_live_ragdoll.show()
	_live_ragdoll = null
	bike.show()
	closed.emit()


func _end_visuals() -> void:
	audio.set_replaying(false)
	if is_instance_valid(_line):
		_line.hide()
	_visual_dust.clear()
	_overlay.hide()
	if is_instance_valid(_visual_bike):
		_visual_bike.queue_free()
	if is_instance_valid(_visual_rider):
		_visual_rider.queue_free()
	_visual_parts.clear()


# ================================================================== timeline maths

func _locate(t: float) -> Vector2i:
	var ri := 0
	for i in _starts.size():
		if t >= _starts[i] - 0.0001:
			ri = i
	var local := clampf(t - _starts[ri], 0.0, _view_runs[ri].length())
	return Vector2i(ri, mini(floori(local / STEP), _view_runs[ri].frames.size() - 1))


func _range() -> Vector2:
	return _trim if _trim.x >= 0.0 else Vector2(0.0, _total)


func _current_run() -> int:
	return _locate(_playhead).x


func _effective_rate() -> float:
	return _rate_at(_playhead)


func _rate_at(t: float) -> float:
	var r: float = RATES[_rate_i]
	if _director:
		r *= lerpf(1.0, SLOW_RATE, _slow_weight(t))
	return r


## 0 = normal speed, 1 = full slow motion; eases in and out over RAMP at each end of a range.
func _slow_weight(t: float) -> float:
	var w := 0.0
	for s: Vector2 in _slow:
		var ramp := minf(RAMP, (s.y - s.x) * 0.5)
		w = maxf(w, minf(smoothstep(s.x - 0.0001, s.x + ramp, t), 1.0 - smoothstep(s.y - ramp, s.y + 0.0001, t)))
	if _slow_start >= 0.0 and t >= _slow_start:
		w = 1.0
	return w


func _in_slow(t: float) -> bool:
	return _slow_weight(t) > 0.5


func _camera_at(t: float) -> int:
	if not _director:
		return _camera_i
	var cam := _camera_i
	var found := false
	for c: Dictionary in _cuts:
		if c.t <= t + 0.0001:
			cam = c.cam
			found = true
	return cam if found else _camera_i


# ================================================================== per frame

func _process(delta: float) -> void:
	# free look ends when the right button is up, even if its release never reached us
	# (alt-tab, a menu took the event): otherwise the pointer stayed hidden
	if _free_look and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_free_look = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# release old runs a little at a time so restarting never hitches
	if not _retired.is_empty():
		var clip: Array = _retired[0]
		for i in mini(48, clip.size()):
			clip.pop_back()
		if clip.is_empty():
			_retired.pop_front()
	if not active:
		return
	if _render_pid >= 0:
		_poll_render()
	_toast_t -= delta
	_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	_toast.visible = not _recording
	var span := _range()
	if _recording and _rec_desktop:
		_capture_video_frame()
		delta = 1.0 / _video_fps         # the video's own clock: smooth however slow the PC renders
	if _recording and not _playing:
		_rec_tail -= delta
		if _rec_tail <= 0.0:
			_stop_video(false)
	if _camera_at(_playhead) == CAM_FREE and not _menu.visible and not _saved.visible:
		_fly_free(delta)
	if absf(_scrub) > 0.01:
		_playing = false
		_seek(clampf(_playhead + _scrub * delta * 3.0, span.x, span.y), true)
	elif _playing and not _menu.visible and not _saved.visible:
		var rate := _effective_rate()
		var before := _playhead
		_playhead = minf(_playhead + delta * rate, span.y)
		_play_events(before, _playhead, rate, delta)
		if _playhead >= span.y:
			if _loop and not _recording:
				_seek(span.x)
			else:
				_set_playing(false)
	_apply_frame(delta)
	_update_ui()


func _play_events(from_t: float, to_t: float, rate: float, delta: float) -> void:
	var to := _locate(to_t)
	var frame: Frame = _view_runs[to.x].frames[to.y]
	_visual_dust.show_contacts(frame.dust.contacts)
	if _last_event.x != to.x:
		_last_event = Vector2i(to.x, to.y - 1)
	for i in range(_last_event.y + 1, to.y + 1):
		var event: Frame = _view_runs[to.x].frames[i]
		audio.play_events(event.audio, rate)
		for wheel in 2:
			_visual_dust.burst(wheel, event.dust.landings[wheel])
	audio.mix_frame(frame.audio, delta, rate)
	_last_event = to


func _seek(t: float, scrubbing := false) -> void:
	var span := _range() if not scrubbing else Vector2(0.0, _total)
	_playhead = clampf(t, span.x, span.y)
	_last_event = _locate(_playhead)
	_cam_continuous = false
	if not scrubbing:
		_visual_dust.clear()
	_apply_frame(0.0)


func _apply_frame(delta: float) -> void:
	if _view_runs.is_empty():
		return
	var at := _locate(_playhead)
	var frames := _view_runs[at.x].frames
	var a: Frame = frames[at.y]
	var b: Frame = frames[mini(at.y + 1, frames.size() - 1)]
	var weight := clampf((_playhead - _starts[at.x]) / STEP - at.y, 0.0, 1.0)
	_visual_bike.global_transform = a.bike_pose.interpolate_with(b.bike_pose, weight)
	var rider_weight := weight if a.crashed == b.crashed else 0.0
	_visual_rider.global_transform = a.rider_pose.interpolate_with(b.rider_pose, rider_weight)
	for i in mini(_visual_parts.size(), a.parts.size()):
		_visual_parts[i].transform = a.parts[i].interpolate_with(b.parts[i], weight)
	var skeleton := _visual_rider.skeleton
	for i in mini(skeleton.get_bone_count(), mini(a.bones.size(), b.bones.size())):
		skeleton.set_bone_pose(i, a.bones[i].interpolate_with(b.bones[i], rider_weight))
	_place_camera(_camera_at(_playhead), a.crashed, delta)
	_gauges.show_state(lerpf(a.speed, b.speed, weight) * 3.6, a.steer, a.body, a.susp.x, a.susp.y,
		a.crashed, a.steer_y, a.body_y)


# ================================================================== cameras

func _place_camera(mode: int, crashed: bool, delta: float) -> void:
	var subject := _visual_bike.global_position + Vector3.UP * 0.65
	if crashed:
		var hips := _visual_rider.global_transform * _visual_rider.skeleton.get_bone_global_pose(0).origin
		subject += (hips - subject).limit_length(5.0) * 0.45
		if mode == 3 or mode == 4:
			mode = 0           # rider-mounted views make no sense once they've let go
	_subject = subject
	var onboard := mode in [3, 4]
	_camera.set_meta("onboard", 1.0 if onboard else 0.0)
	_fisheye.visible = onboard and HeadCam.fisheye > 0.001
	if onboard:
		HeadCam.sync_fisheye(_fisheye)
	_camera.set_cull_mask_value(20, not onboard)
	if not onboard:
		_head.reset()
	else:
		var at := _locate(_playhead)
		var fr: Frame = _view_runs[at.x].frames[at.y]
		# same head camera as live riding (HeadCam): looks down the line, ~level, 100°
		var bike_basis := _visual_bike.global_basis.orthonormalized()
		var pos := _visual_bike.global_transform * fr.head
		var look := _head.update(delta, pos, bike_basis, Vector3.INF, terrain)
		if mode == 3:
			pos += look * Vector3(0, 0.06, -0.05)
		else:
			pos += look * Vector3(0, -0.09, -0.16)
			look = look * Basis(Vector3.RIGHT, deg_to_rad(-14.0))
		_camera.fov = HeadCam.vfov(_camera)
		_camera.global_transform = Transform3D(look, pos)
		_camera.near = 0.05 if mode == 3 else 0.12
		return
	var t := _playhead
	var shot: Dictionary
	match mode:
		1:
			shot = _shots.low_filmer(t, subject)
		2:
			shot = _shots.side_track(t, subject)
		5:
			shot = _shots.drone(t, subject)
		6:
			shot = _shots.tripod(t, subject)
		7:
			shot = _shots.pan_follow(t, subject)
		CAM_KEYS:
			shot = _shots.keyframed(_keys, t, subject)
		CAM_FREE:
			shot = {"xf": _free_xf, "fov": _free_fov}
	if shot.is_empty():
		shot = _shots.chase(t, subject)
	var xf: Transform3D = shot.xf
	if _handheld and mode in [1, 2, 5, 6, 7, CAM_KEYS]:
		xf.basis = xf.basis * _shake(t, 0.5 if mode == 5 else 1.0)
	_camera.near = 0.05
	_camera.global_transform = xf
	_camera.fov = shot.fov


## A filmer's hands: a slow, small wander in pitch, yaw and roll, the same every time t plays.
func _shake(t: float, amount: float) -> Basis:
	var a := 0.0045 * amount
	var pitch := (sin(t * 1.31) + sin(t * 2.97 + 1.3) * 0.6 + sin(t * 7.3) * 0.15) * a
	var yaw := (sin(t * 1.07 + 2.1) + sin(t * 3.41 + 0.4) * 0.5 + sin(t * 8.1 + 1.0) * 0.15) * a
	var roll := (sin(t * 0.83 + 0.7) + sin(t * 2.3) * 0.4) * a * 0.6
	return Basis.from_euler(Vector3(pitch, yaw, roll))


## Free camera: right mouse looks, W A S D fly, Q E down / up, Shift faster, wheel zooms;
## on a pad the left stick flies and the right stick looks.
func _fly_free(delta: float) -> void:
	var move := Vector3.ZERO
	var look := Vector2.ZERO
	if _free_look:
		move.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.z = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		move.y = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	for pad in Input.get_connected_joypads():
		var l := Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
		var r := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		if l.length() > 0.15:
			move += Vector3(l.x, 0.0, l.y)
		if r.length() > 0.15:
			look += r * 2.2 * delta
	var speed := 9.0 * (3.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
	_free_xf.origin += _free_xf.basis * move * speed * delta
	if look != Vector2.ZERO:
		_turn_free(look)


func _turn_free(look: Vector2) -> void:
	var e := _free_xf.basis.get_euler()
	e.y -= look.x
	e.x = clampf(e.x - look.y, -1.5, 1.5)
	e.z = 0.0
	_free_xf.basis = Basis.from_euler(e)


# ================================================================== keyframes, jumps, auto edit

## A keyframe from what the camera shows now. Track keys stay where they are and turn to follow
## the rider; follow keys ride along with them; fixed keys don't move at all.
func _add_key() -> void:
	var key := _shots.make_key(_playhead, _key_mode, _camera.global_transform, _camera.fov, _subject)
	_keys = _keys.filter(func(k: Dictionary) -> bool: return absf(k.t - _playhead) > 0.05)
	_keys.append(key)
	_keys.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	var hint := "" if _camera_i == CAM_KEYS else " · camera “Keyframes” plays the move"
	_toast_show("Keyframe %d · %s%s" % [_keys.find(key) + 1, ReplayShots.KEY_NAMES[_key_mode], hint])
	_refresh_bar()


func _delete_key() -> void:
	var best := -1
	for i in _keys.size():
		if absf(_keys[i].t - _playhead) < 0.35 and (best < 0 or absf(_keys[i].t - _playhead) < absf(_keys[best].t - _playhead)):
			best = i
	if best < 0:
		_toast_show("No keyframe here · move the playhead onto one (teal diamond)")
		return
	_keys.remove_at(best)
	_toast_show("Keyframe removed")
	_refresh_bar()


func _cycle_key_mode() -> void:
	_key_mode = (_key_mode + 1) % ReplayShots.KEY_NAMES.size()
	_toast_show("New keyframes: %s" % ReplayShots.KEY_NAMES[_key_mode])


## Hops to the next / previous jump or crash, a second before it.
func _jump_event(d: int) -> void:
	var list := _shots.events
	if list.is_empty():
		_toast_show("No jumps on this timeline")
		return
	var pick := -1
	if d > 0:
		for i in list.size():
			if list[i].t0 - 1.0 > _playhead + 0.05:
				pick = i
				break
	else:
		for i in range(list.size() - 1, -1, -1):
			if list[i].t0 - 1.0 < _playhead - 0.4:
				pick = i
				break
	if pick < 0:
		_toast_show("That's the %s one" % ("last" if d > 0 else "first"))
		return
	var e: Dictionary = list[pick]
	_seek(maxf(e.t0 - 1.0, 0.0))
	_set_playing(true)
	_toast_show(_event_title(e))


func _event_title(e: Dictionary) -> String:
	if e.kind == "crash":
		return "Crash"
	var jumps := _shots.events.filter(func(x: Dictionary) -> bool: return x.kind == "jump")
	return "Jump %d of %d · %.2f s air" % [jumps.find(e) + 1, jumps.size(), e.air]


func _auto_edit() -> void:
	var span := _range()
	var edit := _shots.auto_edit(span)
	_cuts = edit.cuts
	_slow = edit.slow
	_slow_start = -1.0
	_director = true
	_refresh_bar()
	_menu.hide()
	_seek(span.x)
	_set_playing(true)
	var jumps := _shots.events.filter(func(e: Dictionary) -> bool: return e.kind == "jump" and e.t0 >= span.x and e.t1 <= span.y)
	_toast_show("Auto edit · %d jumps · %d cuts" % [jumps.size(), _cuts.size()])


## The riding line of the run on screen, coloured by speed (blue slow, red fast).
func _update_line() -> void:
	var run := _locate(_playhead).x
	if not _show_line:
		if is_instance_valid(_line):
			_line.hide()
		return
	if _line == null:
		_line = MeshInstance3D.new()
		_line.mesh = ImmediateMesh.new()
		_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		_line.material_override = mat
		add_child(_line)
	_line.show()
	if run == _line_run:
		return
	_line_run = run
	var frames := _view_runs[run].frames
	var lift := _line_lift(frames)
	var mesh := _line.mesh as ImmediateMesh
	mesh.clear_surfaces()
	for pass_i in 2:
		mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for i in range(0, frames.size(), 2):
			var fr: Frame = frames[i]
			if fr.crashed:
				break
			var u := clampf(fr.speed * 3.6 / maxf(_shots.top_speed, 1.0), 0.0, 1.0)
			mesh.surface_set_color(Color("#3d8bff").lerp(Color("#ffd166"), minf(u * 1.6, 1.0)).lerp(Color("#ff5a5a"), maxf(u * 2.0 - 1.0, 0.0)))
			mesh.surface_add_vertex(fr.bike_pose.origin - Vector3.UP * (lift - 0.07 - pass_i * 0.05))
		mesh.surface_end()


## How high the recorded bike origin sits above the ground (median over grounded frames).
func _line_lift(frames: Array[Frame]) -> float:
	var list := PackedFloat32Array()
	if terrain:
		for i in range(0, frames.size(), 15):
			var fr := frames[i]
			if fr.audio and not fr.audio.air and not fr.crashed:
				var o := fr.bike_pose.origin
				var g := terrain.get_height(o.x, o.z)
				if absf(o.y - g) < 3.0:
					list.append(o.y - g)
	if list.is_empty():
		return 0.4
	list.sort()
	return list[list.size() / 2]


# ================================================================== controls

func _input(event: InputEvent) -> void:
	if not active:
		return
	if _render_box.visible:
		if _render_pid >= 0 and (_is(event, KEY_ESCAPE, JOY_BUTTON_B) or _is(event, KEY_NONE, JOY_BUTTON_START)):
			_cancel_render()
			get_viewport().set_input_as_handled()
		elif _render_pid < 0 and _is(event, KEY_ESCAPE, JOY_BUTTON_B):
			_render_box.hide()
			get_viewport().set_input_as_handled()
		return
	if _recording:
		# while the video records, the only control is cancel
		if _is(event, KEY_ESCAPE, JOY_BUTTON_B) or _is(event, KEY_NONE, JOY_BUTTON_START):
			_stop_video(true)
		if not event is InputEventMouseMotion:
			get_viewport().set_input_as_handled()
		return
	if _saved.visible:
		if _is(event, KEY_ESCAPE, JOY_BUTTON_B) or _is(event, KEY_NONE, JOY_BUTTON_START):
			_saved.hide()
			_open_menu()
			get_viewport().set_input_as_handled()
		return
	if _menu.visible:
		if _is(event, KEY_ESCAPE, JOY_BUTTON_B) or _is(event, KEY_NONE, JOY_BUTTON_START):
			if _menu_page != "main":
				_open_menu()
			else:
				_menu.hide()
			get_viewport().set_input_as_handled()
		return
	# free camera: hold the right mouse button to look; W A S D Q E fly while it's held
	var free := _camera_at(_playhead) == CAM_FREE
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_free_look = event.pressed and free
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _free_look else Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()
		return
	if _free_look:
		if event is InputEventMouseMotion:
			_turn_free(event.relative * 0.0035)
		elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_free_fov = clampf(_free_fov + (-4.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 4.0), 12.0, 100.0)
		if event is InputEventKey and event.physical_keycode in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E, KEY_SHIFT]:
			get_viewport().set_input_as_handled()
			return
	var handled := true
	if _is(event, KEY_ESCAPE, JOY_BUTTON_START):
		_open_menu()
	elif _is(event, KEY_SPACE, JOY_BUTTON_A) or _is(event, KEY_K, JOY_BUTTON_INVALID):
		_toggle_play()
	elif _is(event, KEY_C, JOY_BUTTON_DPAD_RIGHT):
		_set_camera((_camera_i + (CAMERAS.size() - 1 if event is InputEventKey and event.shift_pressed else 1)) % CAMERAS.size())
	elif _is(event, KEY_NONE, JOY_BUTTON_DPAD_LEFT):
		_set_camera((_camera_i + CAMERAS.size() - 1) % CAMERAS.size())
	elif _is(event, KEY_UP, JOY_BUTTON_DPAD_UP):
		_rate_i = maxi(_rate_i - 1, 0)
	elif _is(event, KEY_DOWN, JOY_BUTTON_DPAD_DOWN):
		_rate_i = mini(_rate_i + 1, RATES.size() - 1)
	elif _is(event, KEY_X, JOY_BUTTON_X):
		_add_cut()
	elif _is(event, KEY_S, JOY_BUTTON_Y):
		_mark_slow()
	elif _is(event, KEY_F, JOY_BUTTON_B):
		if event is InputEventKey and event.shift_pressed:
			_cycle_key_mode()
		else:
			_add_key()
	elif _is(event, KEY_DELETE, JOY_BUTTON_INVALID) or _is(event, KEY_BACKSPACE, JOY_BUTTON_INVALID):
		_delete_key()
	elif _is(event, KEY_J, JOY_BUTTON_LEFT_SHOULDER):
		_jump_event(-1)
	elif _is(event, KEY_L, JOY_BUTTON_RIGHT_SHOULDER):
		_jump_event(1)
	elif _is(event, KEY_BRACKETLEFT, JOY_BUTTON_LEFT_STICK):
		_set_trim_in()
	elif _is(event, KEY_BRACKETRIGHT, JOY_BUTTON_RIGHT_STICK):
		_set_trim_out()
	elif _is(event, KEY_H, JOY_BUTTON_BACK):
		_hide_ui = not _hide_ui
	elif _is(event, KEY_O, JOY_BUTTON_INVALID):
		_loop = not _loop
		_toast_show("Loop %s" % ("on" if _loop else "off"))
	elif _is(event, KEY_B, JOY_BUTTON_INVALID):
		_bars = not _bars
	elif _is(event, KEY_P, JOY_BUTTON_INVALID):
		_take_photo()
	elif _is(event, KEY_V, JOY_BUTTON_INVALID):
		_record_video()
	elif _is(event, KEY_COMMA, JOY_BUTTON_INVALID):
		_step_frame(-1)
	elif _is(event, KEY_PERIOD, JOY_BUTTON_INVALID):
		_step_frame(1)
	elif event is InputEventKey and event.physical_keycode in [KEY_LEFT, KEY_RIGHT]:
		_scrub = 0.0
		if event.pressed:
			_scrub = (-1.0 if event.physical_keycode == KEY_LEFT else 1.0) * (4.0 if event.shift_pressed else 1.0)
	elif event is InputEventJoypadMotion and event.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		var l: float = Input.get_joy_axis(event.device, JOY_AXIS_TRIGGER_LEFT)
		var r: float = Input.get_joy_axis(event.device, JOY_AXIS_TRIGGER_RIGHT)
		_scrub = (r - l) * 3.0 if absf(r - l) > 0.1 else 0.0
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _is(event: InputEvent, key: Key, button: JoyButton) -> bool:
	if event is InputEventKey:
		return key != KEY_NONE and event.pressed and not event.echo and event.physical_keycode == key \
			and not event.ctrl_pressed
	if event is InputEventJoypadButton:
		return button != JOY_BUTTON_INVALID and event.pressed and event.button_index == button
	return false


func _toggle_play() -> void:
	var span := _range()
	if not _playing and _playhead >= span.y - 0.001:
		_seek(span.x)
	_set_playing(not _playing)


func _set_playing(on: bool) -> void:
	_playing = on
	if not on:
		audio.silence_replay()
		_visual_dust.clear()


func _set_camera(i: int) -> void:
	if i == CAM_FREE and _camera_at(_playhead) != CAM_FREE:
		# the free camera starts from whatever was on screen
		_free_xf = _camera.global_transform
		_free_xf.basis = Basis.from_euler(Vector3(_free_xf.basis.get_euler().x, _free_xf.basis.get_euler().y, 0.0))
		_free_fov = _camera.fov
		_toast_show("Free cam · hold right mouse: look, W A S D Q E fly, wheel zoom · F sets a keyframe")
	elif i == CAM_KEYS and _keys.is_empty():
		_toast_show("No keyframes yet · line up a shot (Free cam or any camera) and press F")
	_camera_i = i
	_cam_continuous = false
	# with director mode on and cuts placed, a manual change at this point is a new cut
	if _director and not _cuts.is_empty():
		_add_cut(false)


func _add_cut(cycle := true) -> void:
	if cycle:
		_camera_i = (_camera_i + 1) % CAMERAS.size()
	_cuts = _cuts.filter(func(c: Dictionary) -> bool: return absf(c.t - _playhead) > 0.05)
	_cuts.append({"t": _playhead, "cam": _camera_i})
	_cuts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	_director = true
	_cam_continuous = false
	_toast_show("Cut · %s" % CAMERAS[_camera_i])
	_refresh_bar()


func _mark_slow() -> void:
	if _slow_start < 0.0:
		_slow_start = _playhead
		_toast_show("Slow motion from here · Y / S again to end it")
	else:
		var r := Vector2(minf(_slow_start, _playhead), maxf(_slow_start, _playhead))
		if r.y - r.x > 0.05:
			_slow.append(r)
		_slow_start = -1.0
		_director = true
		_toast_show("Slow motion added")
	_refresh_bar()


func _set_trim_in() -> void:
	_trim = Vector2(_playhead, _trim.y if _trim.y > _playhead else _total)
	_toast_show("Trim in")
	_refresh_bar()


func _set_trim_out() -> void:
	_trim = Vector2(_trim.x if _trim.x >= 0.0 and _trim.x < _playhead else 0.0, _playhead)
	_toast_show("Trim out")
	_refresh_bar()


func _step_frame(d: int) -> void:
	_set_playing(false)
	_seek(_playhead + d * STEP)


# ================================================================== menu actions

## The replay's pause menu: two columns (playback + edit | view + save & share), toggles show
## their state, the rarely used "clear" actions sit on their own page.
func _open_menu(page := "main", focus := "") -> void:
	_set_playing(false)
	_scrub = 0.0
	_free_look = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_menu_page = page
	for c in _menu_box.get_children():
		_menu_box.remove_child(c)
		c.queue_free()
	var buttons := {}
	var add := func(box: Container, text: String, action: Callable, id: String) -> Button:
		var b := _menu_button(text)
		b.pressed.connect(action)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(b)
		buttons[id] = b
		return b
	var toggle := func(box: Container, text: String, on: bool, flip: Callable) -> void:
		add.call(box, "%s  ·  %s" % [text, "On" if on else "Off"], func() -> void:
			flip.call()
			_open_menu(_menu_page, text), text)
	# header: title on the left, what's loaded on the right
	var head := HBoxContainer.new()
	var at := _locate(_playhead)
	head.add_child(_label({"main": "REPLAY", "clear": "CLEAR EDITS", "video": "SAVE VIDEO"}.get(page, "REPLAY"), 24, TEXT))
	var info := _label("%s   ·   run %d of %d   ·   %s / %s" % [_viewing_saved if _viewing_saved != "" else
		(map_name if map_name != "" else "Ride"), at.x + 1, _view_runs.size(), _clock(_playhead), _clock(_total)], 13, DIM)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if page == "main":
		head.add_child(info)
	_menu_box.add_child(head)
	if page == "video":
		_build_video_page(add)
	elif page == "clear":
		_menu.custom_minimum_size.x = 440
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 4)
		_menu_box.add_child(col)
		var cleared := func(what: String) -> void:
			_refresh_bar()
			_toast_show("%s cleared" % what)
			_open_menu("main", "Clear edits…")
		add.call(col, "Clear trim", func() -> void:
			_trim = Vector2(-1, -1)
			cleared.call("Trim"), "trim")
		add.call(col, "Clear camera cuts (%d)" % _cuts.size(), func() -> void:
			_cuts.clear()
			cleared.call("Camera cuts"), "cuts")
		add.call(col, "Clear slow motion (%d)" % _slow.size(), func() -> void:
			_slow.clear()
			_slow_start = -1.0
			cleared.call("Slow motion"), "slow")
		add.call(col, "Clear keyframes (%d)" % _keys.size(), func() -> void:
			_keys.clear()
			cleared.call("Keyframes"), "keys")
		add.call(col, "Clear everything", func() -> void:
			_trim = Vector2(-1, -1)
			_cuts.clear()
			_slow.clear()
			_slow_start = -1.0
			_keys.clear()
			cleared.call("All edits"), "all")
		_menu_box.add_child(_gap(6))
		add.call(col, "Back", func() -> void: _open_menu("main", "Clear edits…"), "back")
	else:
		_menu.custom_minimum_size.x = 820
		var cols := HBoxContainer.new()
		cols.add_theme_constant_override("separation", 18)
		_menu_box.add_child(cols)
		var left := VBoxContainer.new()
		var right := VBoxContainer.new()
		for c: VBoxContainer in [left, right]:
			c.add_theme_constant_override("separation", 4)
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cols.add_child(c)
		left.add_child(_section("PLAYBACK"))
		add.call(left, "Resume", func() -> void:
			_menu.hide()
			_set_playing(true), "Resume")
		add.call(left, "Restart this run", func() -> void:
			_menu.hide()
			_seek(_starts[_current_run()])
			_set_playing(true), "restart")
		var runs_row := HBoxContainer.new()
		runs_row.add_theme_constant_override("separation", 4)
		left.add_child(runs_row)
		(add.call(runs_row, "‹  Previous run", func() -> void: _jump_run(-1), "prev") as Button).disabled = at.x == 0
		(add.call(runs_row, "Next run  ›", func() -> void: _jump_run(1), "next") as Button).disabled = at.x >= _view_runs.size() - 1
		left.add_child(_section("EDIT"))
		add.call(left, "Auto edit  ·  cuts + slow-mo on your jumps", _auto_edit, "auto")
		toggle.call(left, "Director mode (play cuts + slow-mo)", _director, func() -> void: _director = not _director)
		add.call(left, "Trim to this run", func() -> void:
			var r := _current_run()
			_trim = Vector2(_starts[r], _starts[r] + _view_runs[r].length())
			_refresh_bar()
			_menu.hide()
			_seek(_trim.x)
			_set_playing(true), "trim")
		add.call(left, "New keyframes  ·  %s" % ReplayShots.KEY_NAMES[_key_mode], func() -> void:
			_key_mode = (_key_mode + 1) % ReplayShots.KEY_NAMES.size()
			_open_menu("main", "keymode"), "keymode")
		add.call(left, "Clear edits…", func() -> void: _open_menu("clear"), "Clear edits…")
		right.add_child(_section("VIEW"))
		toggle.call(right, "Loop", _loop, func() -> void: _loop = not _loop)
		toggle.call(right, "Cinematic bars", _bars, func() -> void: _bars = not _bars)
		toggle.call(right, "Handheld camera", _handheld, func() -> void: _handheld = not _handheld)
		toggle.call(right, "Riding line", _show_line, func() -> void: _show_line = not _show_line)
		toggle.call(right, "Jump stats in videos", _video_stats, func() -> void: _video_stats = not _video_stats)
		right.add_child(_section("SAVE & SHARE"))
		add.call(right, "Save clip", _save_clip, "save")
		add.call(right, "Take a photo", func() -> void:
			_menu.hide()
			_take_photo(), "photo")
		if OS.has_feature("web"):
			add.call(right, "Download video (MP4)", _record_video, "video")
		else:
			add.call(right, "Save video  ·  %s %d fps…" % [RENDER_NAMES[_render_size], RENDER_FPS],
				func() -> void: _open_menu("video"), "video")
		add.call(right, "Saved replays…", _show_saved, "saved")
		var foot := HBoxContainer.new()
		foot.add_theme_constant_override("separation", 18)
		_menu_box.add_child(_gap(4))
		_menu_box.add_child(foot)
		add.call(foot, "Edit the map from here", _edit_here, "edit")
		add.call(foot, "Exit replay", close, "exit")
		var keys := _label("Space play  ·  ← → scrub  ·  J L jumps  ·  C camera  ·  X cut  ·  S slow-mo  ·  F keyframe "
			+ "(Shift+F type, Del remove)  ·  [ ] trim  ·  , . frame  ·  ↑ ↓ speed  ·  O loop  ·  B bars  ·  P photo  ·  "
			+ "V video  ·  H hide UI", 12, DIM)
		keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		keys.custom_minimum_size.x = 780
		_menu_box.add_child(keys)
	_menu.show()
	_recenter_menu.call_deferred()
	var target: Button = buttons.get(focus, buttons.get("Resume", buttons.get("back")))
	if target:
		target.grab_focus.call_deferred()


func _recenter_menu() -> void:
	_menu.reset_size()
	var half := _menu.get_combined_minimum_size() * 0.5
	_menu.offset_left = -half.x
	_menu.offset_right = half.x
	_menu.offset_top = -half.y
	_menu.offset_bottom = half.y


func _section(text: String) -> Control:
	var l := _label(text, 12, ORANGE)
	l.custom_minimum_size.y = 26
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return l


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c


func _jump_run(d: int) -> void:
	var r := clampi(_current_run() + d, 0, _view_runs.size() - 1)
	_menu.hide()
	_seek(_starts[r])
	_set_playing(true)
	_toast_show("Run %d of %d" % [r + 1, _view_runs.size()])


func _edit_here() -> void:
	var at := _locate(_playhead)
	var frames := _view_runs[at.x].frames
	var guide := PackedVector3Array()
	for i in range(maxi(0, at.y - 90), mini(frames.size(), at.y + 91), 2):
		guide.append(frames[i].bike_pose.origin)
	var point := frames[at.y].bike_pose.origin
	var heading := frames[at.y].heading
	close()
	edit_requested.emit(point, heading, guide)


func _take_photo() -> void:
	var was := _hide_ui
	_hide_ui = true
	_update_ui()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_hide_ui = was
	DirAccess.make_dir_recursive_absolute(PHOTO_DIR)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var path := "%s/photo_%s.png" % [PHOTO_DIR, stamp]
	img.save_png(path)
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(img.save_png_to_buffer(), path.get_file(), "image/png")
	_toast_show("Photo saved · %s" % (path.get_file() if OS.has_feature("web") else ProjectSettings.globalize_path(path)))


# ================================================================== video download

## Plays the trimmed range (or the whole timeline) from its start at the chosen speed, with
## director cuts and slow motion, UI hidden, into the browser's recorder; at the end the file
## downloads. Esc / Start cancels. (Desktop: the Save video page renders it instead.)
func _record_video() -> void:
	_menu.hide()
	if _recording:
		return
	if not OS.has_feature("web"):
		_open_menu("video")
		return
	JavaScriptBridge.eval(VIDEO_JS, true)
	_set_playing(false)
	_scrub = 0.0
	_seek(_range().x)
	_rec_hide_was = _hide_ui
	_hide_ui = true
	_update_ui()
	_toast.visible = false
	# let a clean frame (no menu, no UI) reach the canvas before the first recorded frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not active:
		return
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var started: Variant = JavaScriptBridge.eval("window.mtbRec.start('mtb_replay_%s', %d)" % [stamp, VIDEO_FPS], true)
	if str(started) != "ok":
		_hide_ui = _rec_hide_was
		_toast_show("Couldn't record video · %s" % str(JavaScriptBridge.eval("window.mtbRec.error", true)))
		return
	_recording = true
	_rec_tail = VIDEO_TAIL
	_set_playing(true)


static func video_dir() -> String:
	var movies := OS.get_system_dir(OS.SYSTEM_DIR_MOVIES)
	return movies.path_join(VIDEO_DIR) if movies != "" else ProjectSettings.globalize_path("user://videos")


# ------------------------------------------------------------------ desktop: render page

func _build_video_page(add: Callable) -> void:
	_menu.custom_minimum_size.x = 500
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	_menu_box.add_child(col)
	var span := _range()
	var frames := _count_render_frames(RENDER_FPS)
	var gb := frames * float(RENDER_MB[_render_size]) / 1024.0
	var what := "the trimmed part" if _trim.x >= 0.0 else "the whole timeline"
	var info := _label("Renders %s (%s, %s with slow motion) at %d fps with sound, as an .avi, in a second "
		% [what, _clock(span.y - span.x), _clock(frames / float(RENDER_FPS)), RENDER_FPS]
		+ "window. It runs slower than real time, so every frame is perfect. About %s." % _size_text(gb), 13, DIM)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size.x = 460
	col.add_child(info)
	col.add_child(_section("QUALITY"))
	add.call(col, "Resolution  ·  %s (%dx%d)" % [RENDER_NAMES[_render_size], RENDER_SIZES[_render_size].x,
		RENDER_SIZES[_render_size].y], func() -> void:
		_render_size = (_render_size + 1) % RENDER_SIZES.size()
		_open_menu("video", "res"), "res")
	add.call(col, "Ultra graphics  ·  %s" % ("On" if _render_ultra else "Off (your settings)"), func() -> void:
		_render_ultra = not _render_ultra
		_open_menu("video", "ultra"), "ultra")
	col.add_child(_section("SAVE"))
	add.call(col, "Render and save as…", _choose_video_path, "go")
	add.call(col, "Open videos folder", func() -> void:
		DirAccess.make_dir_recursive_absolute(video_dir())
		OS.shell_open(video_dir()), "folder")
	_menu_box.add_child(_gap(6))
	add.call(col, "Back", func() -> void: _open_menu("main", "video"), "back")


func _size_text(gb: float) -> String:
	return "%.1f GB" % gb if gb >= 1.0 else "%d MB" % maxi(1, roundi(gb * 1024.0))


## Frames the video will have: the range played at the chosen speed with slow motion, plus the tail.
func _count_render_frames(fps: int) -> int:
	var span := _range()
	var t := span.x
	var n := 0
	while t < span.y and n < 2_000_000:
		t += _rate_at(t) / fps
		n += 1
	return n + ceili(VIDEO_TAIL * fps) + 1


## A file picker (the system's own on desktop); `done` gets the chosen path. Without native
## dialogs a save goes straight to `dir`.
func _pick_file(title: String, dir: String, file_name: String, save: bool, filter: String, done: Callable) -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(title, dir, file_name, false,
			DisplayServer.FILE_DIALOG_MODE_SAVE_FILE if save else DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
			PackedStringArray([filter]), func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
				if ok and not paths.is_empty():
					done.call_deferred(paths[0]))
	elif save:
		done.call(dir.path_join(file_name))


func _choose_video_path() -> void:
	var dir := video_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	_menu.hide()
	_pick_file("Save replay video", dir, "mtb_replay_%s_%s.avi" % [stamp, RENDER_NAMES[_render_size]], true,
		"*.avi;AVI video", func(path: String) -> void:
			if not path.get_extension().to_lower() == "avi":
				path += ".avi"
			_start_render(path))


## Writes the clip (trimmed range, edits, camera) and the view options to RENDER_DIR, then starts
## a second copy of the game in Movie Maker mode (--write-movie: fixed 60 fps, sound mixed frame by
## frame) that renders it at the chosen size into `out` (main.gd --render-replay -> render_job).
func _start_render(out: String) -> void:
	if _render_pid >= 0 or not active:
		return
	DirAccess.make_dir_recursive_absolute(RENDER_DIR)
	for f in ["progress.txt", "result.txt", "movie_scratch.avi"]:
		DirAccess.remove_absolute(RENDER_DIR.path_join(f))
	var data := _clip_data()
	if data.is_empty() or not _write_clip(RENDER_DIR.path_join("job" + FILE_EXT), data):
		_toast_show("Couldn't prepare the video")
		return
	var cfg := ConfigFile.new()
	var size: Vector2i = RENDER_SIZES[_render_size]
	cfg.set_value("render", "out", out)
	cfg.set_value("render", "size", size)
	cfg.set_value("render", "fps", RENDER_FPS)
	cfg.set_value("render", "ultra", _render_ultra)
	cfg.set_value("view", "bars", _bars)
	cfg.set_value("view", "handheld", _handheld)
	cfg.set_value("view", "stats", _video_stats)
	cfg.set_value("view", "line", _show_line)
	cfg.set_value("view", "director", _director)
	cfg.set_value("view", "rate", _rate_i)
	cfg.set_value("view", "camera", _camera_i)
	cfg.set_value("view", "free_xf", _free_xf)
	cfg.set_value("view", "free_fov", _free_fov)
	cfg.save(RENDER_DIR.path_join("job.cfg"))
	var args := PackedStringArray()
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--write-movie", ProjectSettings.globalize_path(RENDER_DIR.path_join("movie_scratch.avi")),
		"--fixed-fps", str(RENDER_FPS), "--disable-vsync", "--windowed", "--resolution", "960x540",
		"--", "--render-replay", ProjectSettings.globalize_path(RENDER_DIR.path_join("job" + FILE_EXT))])
	_render_pid = OS.create_process(OS.get_executable_path(), args)
	if _render_pid <= 0:
		_render_pid = -1
		_toast_show("Couldn't start the video render")
		return
	_render_out = out
	_render_label = "%s %d fps%s" % [RENDER_NAMES[_render_size], RENDER_FPS, " · Ultra" if _render_ultra else ""]
	_render_t0 = Time.get_ticks_msec()
	_render_total = _count_render_frames(RENDER_FPS)
	_render_fps_was = Engine.max_fps
	Engine.max_fps = 20                    # leave the GPU to the render
	_set_playing(false)
	_show_render_box()


func _show_render_box() -> void:
	_render_box.show()
	_render_title.text = "Rendering video · %s" % _render_label
	_render_bar.value = 0.0
	_render_info.text = "Starting…"
	for c in _render_buttons.get_children():
		c.queue_free()
	var cancel := _menu_button("Cancel  (Esc)")
	cancel.pressed.connect(_cancel_render)
	_render_buttons.add_child(cancel)
	cancel.grab_focus.call_deferred()


func _poll_render() -> void:
	var done := 0
	var prog := FileAccess.get_file_as_string(RENDER_DIR.path_join("progress.txt")).split(" ")
	if prog.size() >= 2:
		done = int(prog[0])
		_render_total = maxi(int(prog[1]), 1)
	var secs := (Time.get_ticks_msec() - _render_t0) / 1000.0
	var k := clampf(done / float(maxi(_render_total, 1)), 0.0, 1.0)
	_render_bar.value = k * 100.0
	if done > 0:
		var left := secs / k * (1.0 - k) if k > 0.01 else 0.0
		_render_info.text = "Frame %d of %d  ·  %s elapsed  ·  about %s left" % [done, _render_total,
			_clock_short(secs), _clock_short(left)]
	if OS.is_process_running(_render_pid):
		return
	_render_pid = -1
	Engine.max_fps = _render_fps_was
	DirAccess.remove_absolute(RENDER_DIR.path_join("movie_scratch.avi"))
	var result := FileAccess.get_file_as_string(RENDER_DIR.path_join("result.txt")).strip_edges()
	for c in _render_buttons.get_children():
		c.queue_free()
	var close_b := _menu_button("Close")
	close_b.pressed.connect(_render_box.hide)
	if result.begins_with("ok") and FileAccess.file_exists(_render_out):
		_render_title.text = "Video saved · %s" % _render_label
		_render_bar.value = 100.0
		var mb := FileAccess.open(_render_out, FileAccess.READ)
		var size := mb.get_length() / 1048576.0 if mb else 0.0
		_render_info.text = "%s\n%s  ·  took %s" % [_render_out, _size_text(size / 1024.0), _clock_short(secs)]
		var show_b := _menu_button("Show in folder")
		var out := _render_out
		show_b.pressed.connect(func() -> void: OS.shell_show_in_file_manager(out))
		var play_b := _menu_button("Play it")
		play_b.pressed.connect(func() -> void: OS.shell_open(out))
		_render_buttons.add_child(show_b)
		_render_buttons.add_child(play_b)
		show_b.grab_focus.call_deferred()
	else:
		_render_title.text = "Video not saved"
		_render_info.text = result.trim_prefix("error: ") if result != "" else "The render stopped before it finished."
		close_b.grab_focus.call_deferred()
	_render_buttons.add_child(close_b)


func _cancel_render() -> void:
	if _render_pid < 0:
		_render_box.hide()
		return
	OS.kill(_render_pid)
	_render_pid = -1
	Engine.max_fps = _render_fps_was
	DirAccess.remove_absolute(_render_out)
	DirAccess.remove_absolute(RENDER_DIR.path_join("movie_scratch.avi"))
	_render_box.hide()
	_toast_show("Video cancelled")


static func _clock_short(seconds: float) -> String:
	var s := maxi(0, roundi(seconds))
	return "%d:%02d" % [s / 60, s % 60]


# ------------------------------------------------------------------ desktop: the rendering copy

## The rendering copy of the game (main.gd, --render-replay): loads the job clip and its view
## options, renders at the chosen size (the window stays small: the viewport is scaled), records
## from the start of the clip and quits when it's written. Movie Maker mode keeps the clock at a
## fixed 60 fps and mixes the sound frame by frame, so a slow 4K frame never desyncs anything.
func render_job(job: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(job.get_basename() + ".cfg")
	_render_child = true
	if not open_saved(job, null):
		_render_result("error: couldn't read the replay clip")
		get_tree().quit()
		return
	_bars = bool(cfg.get_value("view", "bars", false))
	_handheld = bool(cfg.get_value("view", "handheld", true))
	_video_stats = bool(cfg.get_value("view", "stats", false))
	_show_line = bool(cfg.get_value("view", "line", false))
	_director = bool(cfg.get_value("view", "director", true))
	_rate_i = int(cfg.get_value("view", "rate", 0))
	_camera_i = int(cfg.get_value("view", "camera", _camera_i))
	_free_xf = cfg.get_value("view", "free_xf", _free_xf)
	_free_fov = float(cfg.get_value("view", "free_fov", _free_fov))
	_video_fps = int(cfg.get_value("render", "fps", RENDER_FPS))
	var size: Vector2i = cfg.get_value("render", "size", RENDER_SIZES[0])
	var win := get_window()
	win.title = "Loam · rendering video (%dx%d, %d fps) · Esc cancels" % [size.x, size.y, _video_fps]
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	win.content_scale_size = size          # (content_scale_factor would shrink the render here)
	# the jump card sized as it looks at 1080p
	var k := size.y / 1080.0
	_card.scale = Vector2(k, k)
	_card.offset_right *= k
	_card.offset_top *= k
	_render_total = _count_render_frames(_video_fps)
	_record_desktop(String(cfg.get_value("render", "out", "")))


func _render_result(text: String) -> void:
	var f := FileAccess.open(RENDER_DIR.path_join("result.txt"), FileAccess.WRITE)
	if f:
		f.store_string(text)


## Desktop recording: plays the trimmed range (or the whole timeline) on the video's own clock, so
## it's smooth however long each frame takes, and writes every frame plus the game's sound (a
## capture on the Master bus) into an .avi. Esc / B cancels.
func _record_desktop(out: String) -> void:
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	_set_playing(false)
	_scrub = 0.0
	_seek(_range().x)
	_rec_hide_was = _hide_ui
	_hide_ui = true
	_update_ui()
	_toast.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not active:
		return
	var tex := get_viewport().get_texture()
	_avi = AviWriter.new()
	if out == "" or not _avi.open(out, tex.get_width(), tex.get_height(), _video_fps, int(AudioServer.get_mix_rate())):
		_avi = null
		_hide_ui = _rec_hide_was
		_toast.visible = true
		if _render_child:
			_render_result("error: couldn't create %s" % out)
			get_tree().quit()
		return
	_avi_cap = AudioEffectCapture.new()
	_avi_cap.buffer_length = 2.0
	AudioServer.add_bus_effect(0, _avi_cap)
	_rec_audio = PackedVector2Array()
	_rec_samples = 0
	_enc.clear()
	if not _render_child:
		_avi_fps_was = Engine.max_fps
		Engine.max_fps = _video_fps       # keeps the live sound in step with the video clock
	_recording = true
	_rec_desktop = true
	_rec_tail = VIDEO_TAIL
	_set_playing(true)


## One video frame: what's on screen now, and the sound since the last one (kept in a small
## buffer so frame-time jitter doesn't click). The JPEG is encoded on a worker thread; frames
## are written in order as their encodes finish.
func _capture_video_frame() -> void:
	if _avi == null:
		return
	var img := get_viewport().get_texture().get_image()
	var rate := AudioServer.get_mix_rate()
	var need := int(roundf(rate * (_avi.frames() + _enc.size() + 1) / _video_fps)) - _rec_samples
	var avail := _avi_cap.get_frames_available()
	if avail > 0:
		_rec_audio.append_array(_avi_cap.get_buffer(avail))
	if _rec_audio.size() > need * 4:
		_rec_audio = _rec_audio.slice(_rec_audio.size() - need * 2)
	var sound := _rec_audio.slice(0, need)
	_rec_audio = _rec_audio.slice(mini(need, _rec_audio.size()))
	sound.resize(need)
	_rec_samples += need
	var job := {"img": img, "sound": sound, "jpg": PackedByteArray()}
	var quality := 0.92 if img.get_height() > 1200 else 0.9
	job["task"] = WorkerThreadPool.add_task(func() -> void:
		job["jpg"] = (job["img"] as Image).save_jpg_to_buffer(quality)
		job["img"] = null)
	_enc.append(job)
	_drain_encodes(clampi(OS.get_processor_count() - 2, 2, 10))
	if _render_child and (_avi.frames() + _enc.size()) % 10 == 0:
		var f := FileAccess.open(RENDER_DIR.path_join("progress.txt"), FileAccess.WRITE)
		if f:
			f.store_string("%d %d" % [_avi.frames() + _enc.size(), _render_total])


## Writes finished encodes in frame order; waits for the oldest while more than `keep` are queued.
func _drain_encodes(keep: int) -> void:
	while not _enc.is_empty() and (_enc.size() > keep or WorkerThreadPool.is_task_completed(_enc[0].task)):
		var job: Dictionary = _enc.pop_front()
		WorkerThreadPool.wait_for_task_completion(job.task)
		if _avi:
			_avi.add_frame(job.jpg, job.sound)


func _stop_video(cancel: bool) -> void:
	if not _recording:
		return
	_recording = false
	_set_playing(false)
	_hide_ui = _rec_hide_was
	_toast.visible = true
	if _rec_desktop:
		_rec_desktop = false
		if not _render_child:
			Engine.max_fps = _avi_fps_was
		for i in AudioServer.get_bus_effect_count(0):
			if AudioServer.get_bus_effect(0, i) == _avi_cap:
				AudioServer.remove_bus_effect(0, i)
				break
		_avi_cap = null
		var avi := _avi
		if cancel:
			_avi = null                    # drained encodes are dropped
		_drain_encodes(0)
		_avi = null
		if cancel:
			avi.discard()
			_toast_show("Video cancelled")
			if _render_child:
				_render_result("error: cancelled")
				get_tree().quit()
			return
		avi.close()
		if _render_child:
			_render_result("ok %d" % avi.frames())
			get_tree().quit()
			return
		_toast_show("Video saved · %s  (%s)" % [avi.path, _clock(avi.frames() / float(_video_fps))])
		return
	JavaScriptBridge.eval("window.mtbRec.stop(%s)" % ("true" if cancel else "false"), true)
	if cancel:
		_toast_show("Video cancelled")
		return
	var ext := str(JavaScriptBridge.eval("window.mtbRec.ext", true))
	var sound := bool(JavaScriptBridge.eval("window.mtbRec.audio", true))
	var note := "" if ext == "mp4" else " · this browser can't make MP4, saved as WebM"
	if not sound:
		note += " · no sound"
	_toast_show("Video downloading (.%s)%s" % [ext, note])


# ================================================================== saving clips

## Saves the trimmed range (or everything on the timeline) with its cuts, slow motion and
## camera, compressed, to user://replays.
func _save_clip() -> void:
	var data := _clip_data()
	if data.is_empty():
		_toast_show("Nothing to save")
		return
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var path := "%s/%s%s" % [SAVE_DIR, String(data.date).replace(":", "-").replace("T", "_"), FILE_EXT]
	if not _write_clip(path, data):
		_toast_show("Could not save the clip")
		return
	_toast_show("Clip saved · %s (%s)" % [data.title, _clock(data.length)])


func _write_clip(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var(data)
	f.close()
	return true


## The trimmed range (or the whole timeline) as a clip file's contents; {} when there's nothing.
func _clip_data() -> Dictionary:
	var span := _range()
	var runs: Array = []
	var new_starts: Array[float] = []
	var offset := 0.0
	for ri in _view_runs.size():
		var run := _view_runs[ri]
		var t0 := _starts[ri]
		var t1 := t0 + run.length()
		if t1 < span.x or t0 > span.y:
			continue
		var i0 := clampi(floori((span.x - t0) / STEP), 0, run.frames.size() - 1)
		var i1 := clampi(ceili((span.y - t0) / STEP), 0, run.frames.size() - 1)
		if i1 - i0 < 2:
			continue
		var packed: Array = []
		for i in range(i0, i1 + 1):
			packed.append(_pack_frame(run.frames[i]))
		runs.append({"number": run.number, "frames": packed})
		new_starts.append(offset - (t0 + i0 * STEP))
		offset += (i1 - i0) * STEP + STEP
	if runs.is_empty():
		return {}
	# re-time the markers onto the saved clip's own timeline (only the first kept run's
	# shift is exact for multi-run clips; markers inside later runs move with their run)
	var shift := new_starts[0]
	var cuts := _cuts.filter(func(c: Dictionary) -> bool: return c.t >= span.x and c.t <= span.y) \
		.map(func(c: Dictionary) -> Dictionary: return {"t": c.t + shift, "cam": c.cam})
	var slow := _slow.filter(func(s: Vector2) -> bool: return s.y >= span.x and s.x <= span.y) \
		.map(func(s: Vector2) -> Vector2: return Vector2(maxf(s.x, span.x), minf(s.y, span.y)) + Vector2.ONE * shift)
	var keys := _keys.filter(func(k: Dictionary) -> bool: return k.t >= span.x and k.t <= span.y) \
		.map(func(k: Dictionary) -> Dictionary:
			var c := k.duplicate()
			c.t += shift
			return c)
	var stamp := Time.get_datetime_string_from_system()
	var title := "%s · %s" % [map_name if map_name != "" else "Ride", stamp.replace("T", " ").substr(0, 16)]
	var camera := _camera_i if _camera_i != CAM_FREE else 0
	return {"version": FILE_VERSION, "title": title, "map": map_name, "date": stamp,
		"runs": runs, "cuts": cuts, "slow": slow, "keys": keys, "camera": camera, "length": offset - STEP}


static func list_saved() -> Array:
	var out: Array = []
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(FILE_EXT):
			out.append(SAVE_DIR + "/" + f)
	out.sort()
	out.reverse()
	return out


static func read_header(path: String) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var d: Variant = f.get_var()
	if d is not Dictionary:
		return {}
	return {"title": d.get("title", path.get_file()), "length": d.get("length", 0.0), "map": d.get("map", "")}


func _read_file(path: String) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var d: Variant = f.get_var()
	if d is not Dictionary or int(d.get("version", 0)) < 1 or int(d.get("version", 0)) > FILE_VERSION:
		return {}
	var runs: Array[Run] = []
	for rd: Dictionary in d["runs"]:
		var run := Run.new()
		run.number = rd.get("number", runs.size() + 1)
		for fd: Array in rd["frames"]:
			run.frames.append(_unpack_frame(fd))
		if run.frames.size() > 1:
			runs.append(run)
	if runs.is_empty():
		return {}
	d["runs"] = runs
	return d


func _pack_frame(fr: Frame) -> Array:
	var dust := []
	for list: Array in [fr.dust.contacts, fr.dust.landings]:
		var packed := []
		for s: TireDust.Sample in list:
			packed.append(null if s == null else [s.point, s.direction, s.strength, s.dirt])
		dust.append(packed)
	return [fr.bike_pose, fr.rider_pose, fr.parts, fr.bones, fr.heading, fr.speed, fr.crashed,
		fr.steer, fr.steer_y, fr.body, fr.body_y, fr.susp, _pack_object(fr.audio), dust, fr.head, fr.chest, fr.head_basis]


func _unpack_frame(d: Array) -> Frame:
	var fr := Frame.new()
	fr.bike_pose = d[0]
	fr.rider_pose = d[1]
	fr.parts.assign(d[2])
	fr.bones.assign(d[3])
	fr.heading = d[4]
	fr.speed = d[5]
	fr.crashed = d[6]
	fr.steer = d[7]
	fr.steer_y = d[8]
	fr.body = d[9]
	fr.body_y = d[10]
	fr.susp = d[11]
	if d.size() > 15:
		fr.head = d[14]
		fr.chest = d[15]
	if d.size() > 16:
		fr.head_basis = d[16]
	fr.audio = RideAudio.Frame.new()
	var ad: Dictionary = d[12]
	for k: String in ad:
		fr.audio.set(k, ad[k])
	fr.dust = TireDust.Frame.new()
	for li in 2:
		var target: Array = fr.dust.contacts if li == 0 else fr.dust.landings
		for sd: Variant in d[13][li]:
			if sd == null:
				target.append(null)
				continue
			var s := TireDust.Sample.new()
			s.point = sd[0]
			s.direction = sd[1]
			s.strength = sd[2]
			s.dirt = sd[3]
			target.append(s)
	return fr


## Every script variable of a small data object, by name, so new fields save too.
static func _pack_object(o: Object) -> Dictionary:
	var out := {}
	for p: Dictionary in o.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p.name] = o.get(p.name)
	return out


# ================================================================== saved replays list

func _show_saved() -> void:
	_menu.hide()
	for c in _saved_list.get_children():
		c.queue_free()
	var files := list_saved()
	if files.is_empty():
		_saved_list.add_child(_label("No saved clips yet. Use “Save clip” in this menu.", 14, DIM))
	for path: String in files:
		var head := read_header(path)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var open_b := _menu_button("%s   %s" % [head.get("title", path.get_file()), _clock(head.get("length", 0.0))])
		open_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_b.pressed.connect(func() -> void:
			_saved.hide()
			open_saved(path, _live_ragdoll))
		row.add_child(open_b)
		var exp := _menu_button("Download" if OS.has_feature("web") else "Export…")
		exp.tooltip_text = "Save a copy of this clip file to share it (open it with Import… in Saved replays)"
		exp.pressed.connect(func() -> void: _export_clip(path, String(head.get("title", ""))))
		row.add_child(exp)
		var del := _menu_button("Delete")
		del.pressed.connect(func() -> void:
			DirAccess.remove_absolute(path)
			_show_saved())
		row.add_child(del)
		_saved_list.add_child(row)
	if not OS.has_feature("web"):
		var imp := _menu_button("Import a clip file…")
		imp.pressed.connect(_import_clip)
		_saved_list.add_child(imp)
	_saved.show()
	var first := _saved_list.get_child(0) if _saved_list.get_child_count() > 0 else null
	if first is HBoxContainer:
		(first.get_child(0) as Button).grab_focus.call_deferred()


## Saved replays > Export / Download: the clip file itself, to keep or send to a friend.
func _export_clip(path: String, title: String) -> void:
	var file_name := (title if title != "" else path.get_file().get_basename()).validate_filename().replace(" ", "_") + FILE_EXT
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(FileAccess.get_file_as_bytes(path), file_name, "application/octet-stream")
		_toast_show("Clip downloading · %s" % file_name)
		return
	_pick_file("Export replay clip", OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS), file_name, true,
		"*%s;MTB replay clip" % FILE_EXT, func(to: String) -> void:
			if to.get_extension() != FILE_EXT.trim_prefix("."):
				to += FILE_EXT
			var err := DirAccess.copy_absolute(ProjectSettings.globalize_path(path), to)
			_toast_show("Clip exported · %s" % to if err == OK else "Couldn't export the clip")
			if err == OK:
				OS.shell_show_in_file_manager(to))


func _import_clip() -> void:
	_pick_file("Import replay clip", OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS), "", false,
		"*%s;MTB replay clip" % FILE_EXT, func(from: String) -> void:
			if read_header(from).is_empty():
				_toast_show("That isn't a replay clip")
				return
			DirAccess.make_dir_recursive_absolute(SAVE_DIR)
			var to := ProjectSettings.globalize_path(SAVE_DIR).path_join(from.get_file())
			if FileAccess.file_exists(to):
				to = to.get_basename() + "_%d" % (Time.get_unix_time_from_system() as int) + FILE_EXT
			if DirAccess.copy_absolute(from, to) != OK:
				_toast_show("Couldn't import the clip")
				return
			_toast_show("Clip imported")
			_show_saved())


# ================================================================== UI

func _update_ui() -> void:
	_update_bars()
	_update_card()
	_update_line()
	_ui_root.visible = not _hide_ui
	if _hide_ui:
		return
	var at := _locate(_playhead)
	var run_text := "run %d of %d" % [at.x + 1, _view_runs.size()]
	_title_sub.text = "%s   ·   %s" % [_viewing_saved if _viewing_saved != "" else (map_name if map_name != "" else "Ride"), run_text]
	var rate := _effective_rate()
	var slow_now := _director and _in_slow(_playhead)
	_rate_pill.visible = rate < 0.999 or slow_now
	_rate_label.text = ("Slow motion x%s" if slow_now else "Playback x%s") % _rate_text(rate)
	var cam := _camera_at(_playhead)
	var cam_text := String(CAMERAS[cam]).to_upper()
	if cam == CAM_KEYS:
		cam_text += "  ·  %d KEY%s" % [_keys.size(), "" if _keys.size() == 1 else "S"]
	elif cam == CAM_FREE:
		cam_text += "  ·  HOLD RIGHT MOUSE"
	_cam_label.text = "CAMERA  ·  %s" % cam_text
	var state := "PLAYING" if _playing else ("SCRUBBING" if absf(_scrub) > 0.01 else "PAUSED")
	_state_label.text = state
	if _state_icon:
		_state_icon.texture = Icons.tex({"PLAYING": "play", "SCRUBBING": "scrub", "PAUSED": "pause"}[state], 32)
	_state_rate.text = "x" + _rate_text(RATES[_rate_i])
	_time_label.text = "%s%s  /  %s" % ["LOOP   " if _loop else "", _clock(_playhead), _clock(_total)]
	_bar.playhead = _playhead
	_bar.queue_redraw()
	_update_hints()


func _refresh_bar() -> void:
	_bar.total = _total
	_bar.run_starts.assign(_starts.slice(1))
	_bar.cuts = _cuts
	var slow := _slow.duplicate()
	if _slow_start >= 0.0:
		slow.append(Vector2(_slow_start, maxf(_slow_start, _playhead)))
	_bar.slow = slow
	_bar.trim = _trim
	_bar.events = _shots.events
	_bar.keys = _keys
	_bar.queue_redraw()


func _build_graph() -> void:
	var g := PackedVector2Array()
	var t := 0.0
	while t <= _total:
		var at := _shots.locate(t)
		var spd: PackedFloat32Array = _shots.speeds[int(at.x)]
		g.append(Vector2(t, spd[int(at.y)] / maxf(_shots.top_speed, 1.0)))
		t += maxf(_total / 400.0, STEP)
	_bar.graph = g


func _update_bars() -> void:
	_bar_top.visible = _bars
	_bar_bottom.visible = _bars
	if _bars:
		var vs := get_viewport().get_visible_rect().size
		var h := maxf((vs.y - vs.x / BARS_ASPECT) * 0.5, 0.0)
		_bar_top.position = Vector2.ZERO
		_bar_top.size = Vector2(vs.x, h)
		_bar_bottom.position = Vector2(0, vs.y - h)
		_bar_bottom.size = Vector2(vs.x, h)


## The jump card: airtime, height, distance and landing speed while a jump plays (and a moment
## after it lands).
func _update_card() -> void:
	var e := {}
	for x: Dictionary in _shots.events:
		if x.kind == "jump" and _playhead >= x.t0 - 0.05 and _playhead <= x.t1 + 1.6:
			e = x
	var show := not e.is_empty() and ((not _hide_ui and not _recording) or (_recording and _video_stats))
	_card.visible = show
	if not show:
		return
	_card.pivot_offset = Vector2(_card.size.x, 0.0)    # scaled (4K video) from its top-right corner
	var jumps := _shots.events.filter(func(x: Dictionary) -> bool: return x.kind == "jump")
	_card_title.text = "JUMP %d OF %d" % [jumps.find(e) + 1, jumps.size()]
	_card_body.text = "AIR  %.2f s     HEIGHT  %.1f m     DISTANCE  %.0f m     LANDED  %.0f km/h" % [
		e.air, e.height, e.dist, e.land_kmh]


func _update_hints() -> void:
	var pad := Input.get_connected_joypads().size() > 0
	var list: Array
	if pad:
		list = [["A", "Pause" if _playing else "Play"], ["LT RT", "Scrub"], ["LB RB", "Jumps"], ["D-pad", "Camera / speed"],
			["X", "Cut"], ["Y", "Slow-mo"], ["B", "Keyframe"], ["View", "Hide UI"], ["Start", "Menu"]]
	else:
		list = [["Space", "Pause" if _playing else "Play"], ["← →", "Scrub"], ["J L", "Jumps"], ["C", "Camera"],
			["X", "Cut"], ["S", "Slow-mo"], ["F", "Keyframe"], ["H", "Hide UI"], ["Esc", "Menu · all keys"]]
	var sig := str(list)
	if sig == _hint_sig:
		return
	_hint_sig = sig
	for c in _hints.get_children():
		c.queue_free()
	for e: Array in list:
		_hints.add_child(_chip(e[0]))
		_hints.add_child(_shadow(_label(e[1], 13, TEXT)))
		var gap := Control.new()
		gap.custom_minimum_size.x = 8
		_hints.add_child(gap)


func _toast_show(text: String) -> void:
	_toast.text = text
	_toast_t = 2.6


func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 10
	add_child(_overlay)
	_bar_top = ColorRect.new()
	_bar_bottom = ColorRect.new()
	for b: ColorRect in [_bar_top, _bar_bottom]:
		b.color = Color.BLACK
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.hide()
		_overlay.add_child(b)
	_ui_root = Control.new()
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_ui_root)

	# title, top-left
	var title := HBoxContainer.new()
	title.position = Vector2(24, 16)
	title.add_theme_constant_override("separation", 10)
	var bar := ColorRect.new()
	bar.color = ORANGE
	bar.custom_minimum_size = Vector2(4, 50)
	title.add_child(bar)
	var tcol := VBoxContainer.new()
	tcol.add_theme_constant_override("separation", -4)
	tcol.add_child(_shadow(_label("REPLAY", 34, TEXT)))
	_title_sub = _shadow(_label("", 14, DIM))
	tcol.add_child(_title_sub)
	title.add_child(tcol)
	_ui_root.add_child(title)

	# playback-rate pill, top-centre
	_rate_pill = _pill()
	_rate_pill.anchor_left = 0.5
	_rate_pill.anchor_right = 0.5
	_rate_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_rate_pill.offset_top = 34
	var rrow := HBoxContainer.new()
	rrow.add_theme_constant_override("separation", 8)
	rrow.add_child(_dot(ORANGE))
	_rate_label = _label("", 15, TEXT)
	rrow.add_child(_rate_label)
	_rate_pill.add_child(rrow)
	_ui_root.add_child(_rate_pill)

	# camera pill, top-right
	var cam_pill := _pill()
	cam_pill.anchor_left = 1.0
	cam_pill.anchor_right = 1.0
	cam_pill.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cam_pill.offset_right = -24
	cam_pill.offset_top = 22
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 8)
	crow.add_child(_dot(TEAL))
	_cam_label = _label("", 13, TEXT)
	crow.add_child(_cam_label)
	cam_pill.add_child(crow)
	_ui_root.add_child(cam_pill)

	# gauges, bottom-left above the timeline
	_gauges = Gauges.new()
	_ui_root.add_child(_gauges)
	_gauges.anchor_top = 1.0
	_gauges.anchor_bottom = 1.0
	_gauges.offset_left = 26
	_gauges.offset_top = -217
	_gauges.offset_bottom = -122

	# button hints, bottom-right above the timeline
	_hints = HBoxContainer.new()
	_hints.add_theme_constant_override("separation", 6)
	_hints.anchor_left = 1.0
	_hints.anchor_right = 1.0
	_hints.anchor_top = 1.0
	_hints.anchor_bottom = 1.0
	_hints.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hints.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hints.offset_right = -28
	_hints.offset_bottom = -140
	_ui_root.add_child(_hints)

	# timeline panel, bottom
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_corner_radius_all(8)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 10
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = 20
	panel.offset_right = -20
	panel.offset_top = -124
	panel.offset_bottom = -16
	_ui_root.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 22)
	var state_box := HBoxContainer.new()
	state_box.add_theme_constant_override("separation", 8)
	top.add_child(state_box)
	_state_icon = Icons.rect("play", 16, TEXT)
	state_box.add_child(_state_icon)
	_state_label = _label("", 16, TEXT)
	state_box.add_child(_state_label)
	_state_rate = _label("", 15, DIM)
	_state_rate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_state_rate)
	_time_label = _label("", 16, TEXT)
	top.add_child(_time_label)
	col.add_child(top)
	_bar = TimelineBar.new()
	_bar.custom_minimum_size.y = 48
	_bar.seek.connect(func(t: float) -> void:
		_set_playing(false)
		_seek(t, true))
	col.add_child(_bar)

	# toast, centre
	_toast = _shadow(_label("", 18, TEXT))
	_toast.anchor_left = 0.5
	_toast.anchor_right = 0.5
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.offset_top = 86
	_toast.modulate.a = 0.0
	_overlay.add_child(_toast)

	# jump card, top-right under the camera pill
	_card = _pill()
	_card.anchor_left = 1.0
	_card.anchor_right = 1.0
	_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card.offset_right = -24
	_card.offset_top = 64
	var card_col := VBoxContainer.new()
	card_col.add_theme_constant_override("separation", 0)
	_card_title = _label("", 13, Color("#ffd166"))
	_card_body = _label("", 15, TEXT)
	card_col.add_child(_card_title)
	card_col.add_child(_card_body)
	_card.add_child(card_col)
	_card.hide()
	_overlay.add_child(_card)

	# replay menu (filled in by _open_menu)
	_menu = _center_panel(820)
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 6)
	_menu.add_child(_menu_box)
	_overlay.add_child(_menu)
	UiStyle.add_pointer(_menu)
	_menu.hide()

	_saved = _center_panel(640)
	var scol := VBoxContainer.new()
	scol.add_theme_constant_override("separation", 6)
	_saved.add_child(scol)
	scol.add_child(_label("SAVED REPLAYS", 24, TEXT))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 380)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scol.add_child(scroll)
	_saved_list = VBoxContainer.new()
	_saved_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_saved_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_saved_list)
	var back := _menu_button("Back")
	back.pressed.connect(func() -> void:
		_saved.hide()
		_open_menu())
	scol.add_child(back)
	_overlay.add_child(_saved)
	_saved.hide()

	_render_box = _center_panel(560)
	var rcol := VBoxContainer.new()
	rcol.add_theme_constant_override("separation", 8)
	_render_box.add_child(rcol)
	_render_title = _label("Rendering video", 20, TEXT)
	rcol.add_child(_render_title)
	_render_bar = ProgressBar.new()
	_render_bar.custom_minimum_size = Vector2(520, 14)
	_render_bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	bg.set_corner_radius_all(4)
	var fill := StyleBoxFlat.new()
	fill.bg_color = ORANGE
	fill.set_corner_radius_all(4)
	_render_bar.add_theme_stylebox_override("background", bg)
	_render_bar.add_theme_stylebox_override("fill", fill)
	rcol.add_child(_render_bar)
	_render_info = _label("", 13, DIM)
	_render_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_render_info.custom_minimum_size.x = 520
	rcol.add_child(_render_info)
	_render_buttons = HBoxContainer.new()
	_render_buttons.add_theme_constant_override("separation", 8)
	rcol.add_child(_render_buttons)
	_overlay.add_child(_render_box)
	_render_box.hide()
	_overlay.hide()


func _center_panel(width: float) -> PanelContainer:
	var p := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.075, 0.085, 0.95)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(16)
	p.add_theme_stylebox_override("panel", style)
	p.custom_minimum_size.x = width
	p.anchor_left = 0.5
	p.anchor_right = 0.5
	p.anchor_top = 0.5
	p.anchor_bottom = 0.5
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	return p


func _menu_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 34
	UiStyle.style_button(b, 18, text in ["Exit replay", "Back", "Back  ·  menu"])
	return b


func _pill() -> PanelContainer:
	var p := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_corner_radius_all(16)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", style)
	return p


func _dot(color: Color) -> Control:
	var c := ColorRect.new()
	c.color = color
	c.custom_minimum_size = Vector2(8, 8)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c


func _chip(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.22, 0.23, 0.25, 0.92)
	box.border_color = Color(1, 1, 1, 0.3)
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	box.content_margin_left = 5
	box.content_margin_right = 5
	p.add_theme_stylebox_override("panel", box)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(_label(text, 11, TEXT))
	return p


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _shadow(l: Label) -> Label:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


static func _rate_text(r: float) -> String:
	return str(snappedf(r, 0.01)).trim_suffix(".0")


static func _clock(seconds: float) -> String:
	return "%d:%04.1f" % [floori(seconds / 60.0), fmod(seconds, 60.0)]
