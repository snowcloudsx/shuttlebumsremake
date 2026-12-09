extends Node3D
## Replay system, laid out like the reference video (inspiration/Download(7).mp4).
##
## Recording: the bike rig and skinned rider at 30 Hz, run after run. Every restart starts
## a new run; the session keeps the most recent runs (about 10 minutes in total) on one
## timeline, with a tick at each run start.
##
## Playback uses separate visuals so scrubbing can't touch the live rigid bodies. Seven
## cameras (chase, low filmer, side track, helmet cam, chin cam, drone, tripod), x1 /
## x0.5 / x0.25 speed, scrubbing, camera cuts and slow-motion ranges for director mode, a
## trim range, photos, and clips saved to user://replays (zstd) that load back later.

const STEP := 1.0 / 30.0
const SESSION_FRAMES := 30 * 600          # about 10 minutes across all runs
const RUN_FRAMES := 30 * 300              # one run keeps its last 5 minutes
const SAVE_DIR := "user://replays"
const PHOTO_DIR := "user://photos"
const FILE_EXT := ".mtbreplay"
const FILE_VERSION := 1
const RATES := [1.0, 0.5, 0.25]
const SLOW_RATE := 0.3                     # director-mode slow motion
const CAMERAS := ["Chase", "Low filmer", "Side track", "Helmet cam", "Chin cam", "Drone", "Tripod"]
const ORANGE := Color("#f08a3c")
const TEAL := Color("#4fd6c4")
const TEXT := Color("#ececec")
const DIM := Color("#9a9ea4")
const PANEL := Color(0.045, 0.05, 0.06, 0.86)
const VIDEO_FPS := 30
const VIDEO_TAIL := 0.4                    # seconds held on the last frame before the file is closed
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

## The timeline: the playhead and markers, drawn in the video's style; click / drag scrubs.
class TimelineBar extends Control:
	signal seek(t: float)
	var total := 1.0
	var playhead := 0.0
	var run_starts: Array[float] = []
	var cuts: Array = []
	var slow: Array = []
	var trim := Vector2(-1, -1)

	func _gui_input(event: InputEvent) -> void:
		var press: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
		var drag: bool = event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		if press or drag:
			seek.emit(clampf(event.position.x / maxf(size.x, 1.0), 0.0, 1.0) * total)
			accept_event()

	func _x(t: float) -> float:
		return clampf(t / maxf(total, 0.001), 0.0, 1.0) * size.x

	func _draw() -> void:
		var mid := size.y * 0.5
		draw_rect(Rect2(0, mid - 3, size.x, 6), Color(1, 1, 1, 0.22))
		for r: Vector2 in slow:
			draw_rect(Rect2(_x(r.x), mid - 5, maxf(_x(r.y) - _x(r.x), 2.0), 10), Color("#f2c94c", 0.8))
		draw_rect(Rect2(0, mid - 3, _x(playhead), 6), Color(1, 1, 1, 0.55))
		for t: float in run_starts:
			draw_line(Vector2(_x(t), mid - 9), Vector2(_x(t), mid + 9), Color(1, 1, 1, 0.85), 2.0)
		for c: Dictionary in cuts:
			var x := _x(c.t)
			draw_colored_polygon(PackedVector2Array([Vector2(x - 5, mid - 15), Vector2(x + 5, mid - 15),
				Vector2(x, mid - 8)]), Color("#3d8bff"))
		if trim.x >= 0.0:
			for t: float in [trim.x, trim.y]:
				var x := _x(t)
				draw_line(Vector2(x, mid - 13), Vector2(x, mid + 13), Color("#f08a3c"), 3.0)
			draw_rect(Rect2(_x(trim.x), mid + 7, _x(trim.y) - _x(trim.x), 3), Color("#f08a3c", 0.8))
		var px := _x(playhead)
		draw_line(Vector2(px, mid - 14), Vector2(px, mid + 14), Color("#f08a3c"), 3.0)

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
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _drone_t := 0.0
var _drone_side := 1.0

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
var _director_button: Button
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
		_trim = Vector2(-1, -1)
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
	active = false
	_end_visuals()
	if is_instance_valid(_live_ragdoll):
		_live_ragdoll.show()
	_live_ragdoll = null
	bike.show()
	closed.emit()


func _end_visuals() -> void:
	audio.set_replaying(false)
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
	var r: float = RATES[_rate_i]
	if _director and _in_slow(_playhead):
		r *= SLOW_RATE
	return r


func _in_slow(t: float) -> bool:
	for s: Vector2 in _slow:
		if t >= s.x and t <= s.y:
			return true
	return _slow_start >= 0.0 and t >= _slow_start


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
	# release old runs a little at a time so restarting never hitches
	if not _retired.is_empty():
		var clip: Array = _retired[0]
		for i in mini(48, clip.size()):
			clip.pop_back()
		if clip.is_empty():
			_retired.pop_front()
	if not active:
		return
	_toast_t -= delta
	_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	_toast.visible = not _recording
	var span := _range()
	if _recording and not _playing:
		_rec_tail -= delta
		if _rec_tail <= 0.0:
			_stop_video(false)
	if absf(_scrub) > 0.01:
		_playing = false
		_seek(clampf(_playhead + _scrub * delta * 3.0, span.x, span.y), true)
	elif _playing and not _menu.visible and not _saved.visible:
		var rate := _effective_rate()
		var before := _playhead
		_playhead = minf(_playhead + delta * rate, span.y)
		_play_events(before, _playhead, rate, delta)
		if _playhead >= span.y:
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
	var heading := a.heading.lerp(b.heading, weight)
	heading = heading.normalized() if heading.length_squared() > 0.01 else a.heading
	_place_camera(_camera_at(_playhead), heading, a.crashed, delta)
	_gauges.show_state(lerpf(a.speed, b.speed, weight) * 3.6, a.steer, a.body, a.susp.x, a.susp.y,
		a.crashed, a.steer_y, a.body_y)


# ================================================================== cameras

func _place_camera(mode: int, heading: Vector3, crashed: bool, delta: float) -> void:
	var onboard := mode in [3, 4] and not crashed
	_camera.set_meta("onboard", 1.0 if onboard else 0.0)
	_fisheye.visible = onboard
	_camera.set_cull_mask_value(20, not onboard)
	if not onboard:
		_head.reset()
	var subject := _visual_bike.global_position + Vector3.UP * 0.65
	if crashed:
		var hips := _visual_rider.global_transform * _visual_rider.skeleton.get_bone_global_pose(0).origin
		subject += (hips - subject).limit_length(5.0) * 0.45
		if mode == 3 or mode == 4:
			mode = 0           # rider-mounted views make no sense once they've let go
	var side := heading.cross(Vector3.UP)
	var bike_basis := _visual_bike.global_basis.orthonormalized()
	_camera.fov = 69.0
	match mode:
		3, 4:
			var at := _locate(_playhead)
			var fr: Frame = _view_runs[at.x].frames[at.y]
			# same head camera as live riding (HeadCam): looks down the line, ~level, 100°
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
			_cam_continuous = false
			return
		5:
			_drone_cam(subject, heading, side, delta)
			return
		6:
			_tripod_cam(subject, heading, side)
			return
	_camera.near = 0.05
	var offset := -heading * 5.0 + Vector3.UP * 1.8
	if mode == 1:
		offset = -heading * 3.8 - side * 2.0 - Vector3.UP * 0.25
		_camera.fov = 77.0
	elif mode == 2:
		offset = -side * 7.2 + heading * 1.0 + Vector3.UP * 0.7
		_camera.fov = 57.0
	var eye := subject + offset
	eye = _clear_ground(subject, eye)
	_camera.global_position = eye
	_camera.look_at(subject + heading * 0.35)
	_cam_continuous = false


func _clear_ground(subject: Vector3, eye: Vector3) -> Vector3:
	if terrain and subject.y > terrain.get_height(subject.x, subject.z) - 3.0:
		for u: float in [0.35, 0.65, 1.0]:
			var sample: Vector3 = subject.lerp(eye, u)
			var clearance := terrain.get_height(sample.x, sample.z) + 0.45 - sample.y
			eye.y += maxf(clearance, 0.0) / u
	return eye


## A drone that holds a drifting side-on framing with soft lag and cuts to a new spot when
## the rider gets away or the hill hides them.
func _drone_cam(subject: Vector3, heading: Vector3, side: Vector3, delta: float) -> void:
	_drone_t += delta
	var drift := sin(_drone_t * 0.17) * 0.5
	var mark := subject + (side * _drone_side * cos(drift) + heading * sin(drift)) * 9.0 + Vector3.UP * 3.0
	if terrain:
		mark.y = maxf(mark.y, terrain.get_height(mark.x, mark.z) + 2.5)
	if not _cam_continuous or _cam_pos.distance_to(subject) > 24.0 or delta <= 0.0:
		_drone_side = -_drone_side if _cam_continuous else _drone_side
		_cam_pos = subject + heading * 6.0 + side * _drone_side * 8.0 + Vector3.UP * 3.0
		if terrain:
			_cam_pos.y = maxf(_cam_pos.y, terrain.get_height(_cam_pos.x, _cam_pos.z) + 2.5)
		_cam_look = subject
		_cam_continuous = true
	_cam_pos = _cam_pos.lerp(mark, 1.0 - exp(-0.9 * delta))
	_cam_look = _cam_look.lerp(subject, 1.0 - exp(-5.0 * delta))
	_camera.global_position = _cam_pos
	_camera.look_at(_cam_look)
	_camera.fov = clampf(rad_to_deg(2.0 * atan(3.2 / maxf(_cam_pos.distance_to(subject), 1.0))), 22.0, 70.0)


## A filmer standing by the trail: placed ahead of the rider, it only pans and zooms;
## it moves on once the rider is well past.
func _tripod_cam(subject: Vector3, heading: Vector3, side: Vector3) -> void:
	var to := subject - _cam_pos
	if not _cam_continuous or to.length() > 32.0 or (to.dot(heading) > 14.0):
		_cam_pos = subject + heading * 16.0 + side * (4.0 if randf() < 0.5 else -4.0)
		if terrain:
			_cam_pos.y = terrain.get_height(_cam_pos.x, _cam_pos.z) + 1.5
		_cam_continuous = true
	_camera.global_position = _cam_pos
	_camera.look_at(subject)
	_camera.fov = clampf(rad_to_deg(2.0 * atan(2.6 / maxf(_cam_pos.distance_to(subject), 1.0))), 14.0, 60.0)


# ================================================================== controls

func _input(event: InputEvent) -> void:
	if not active:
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
			_menu.hide()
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
	elif _is(event, KEY_BRACKETLEFT, JOY_BUTTON_LEFT_STICK):
		_set_trim_in()
	elif _is(event, KEY_BRACKETRIGHT, JOY_BUTTON_RIGHT_STICK):
		_set_trim_out()
	elif _is(event, KEY_H, JOY_BUTTON_BACK):
		_hide_ui = not _hide_ui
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

func _open_menu() -> void:
	_set_playing(false)
	_director_button.text = "Director mode: %s  (cuts + slow motion play)" % ("on" if _director else "off")
	_menu.show()
	(_menu_box.get_child(0) as Button).grab_focus()


func _menu_actions() -> Array:
	return [
		["Resume", func() -> void:
			_menu.hide()
			_set_playing(true)],
		["Save clip", _save_clip],
		["Take a photo", func() -> void:
			_menu.hide()
			_take_photo()],
		["Download video (MP4)", _record_video],
		["Director mode", func() -> void:
			_director = not _director
			_open_menu()],
		["Back to the start of this run", func() -> void:
			_menu.hide()
			_seek(_starts[_current_run()])
			_set_playing(true)],
		["Previous run", func() -> void: _jump_run(-1)],
		["Next run", func() -> void: _jump_run(1)],
		["Trim this run only (in/out = run start/end)", func() -> void:
			var r := _current_run()
			_trim = Vector2(_starts[r], _starts[r] + _view_runs[r].length())
			_refresh_bar()
			_menu.hide()
			_seek(_trim.x)
			_set_playing(true)],
		["Clear trim", func() -> void:
			_trim = Vector2(-1, -1)
			_refresh_bar()
			_toast_show("Trim cleared")],
		["Clear camera cuts", func() -> void:
			_cuts.clear()
			_refresh_bar()
			_toast_show("Camera cuts cleared")],
		["Clear slow motion", func() -> void:
			_slow.clear()
			_slow_start = -1.0
			_refresh_bar()
			_toast_show("Slow motion cleared")],
		["Saved replays…", _show_saved],
		["Edit the map from here", _edit_here],
		["Exit replay (back to the pause menu)", close],
	]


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
## downloads. Esc / Start cancels.
func _record_video() -> void:
	_menu.hide()
	if _recording:
		return
	if not OS.has_feature("web"):
		_toast_show("Video download works in the browser version of the game")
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


func _stop_video(cancel: bool) -> void:
	if not _recording:
		return
	_recording = false
	JavaScriptBridge.eval("window.mtbRec.stop(%s)" % ("true" if cancel else "false"), true)
	_set_playing(false)
	_hide_ui = _rec_hide_was
	_toast.visible = true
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
		_toast_show("Nothing to save")
		return
	# re-time the markers onto the saved clip's own timeline (only the first kept run's
	# shift is exact for multi-run clips; markers inside later runs move with their run)
	var shift := new_starts[0]
	var cuts := _cuts.filter(func(c: Dictionary) -> bool: return c.t >= span.x and c.t <= span.y) \
		.map(func(c: Dictionary) -> Dictionary: return {"t": c.t + shift, "cam": c.cam})
	var slow := _slow.filter(func(s: Vector2) -> bool: return s.y >= span.x and s.x <= span.y) \
		.map(func(s: Vector2) -> Vector2: return Vector2(maxf(s.x, span.x), minf(s.y, span.y)) + Vector2.ONE * shift)
	var stamp := Time.get_datetime_string_from_system()
	var title := "%s · %s" % [map_name if map_name != "" else "Ride", stamp.replace("T", " ").substr(0, 16)]
	var data := {"version": FILE_VERSION, "title": title, "map": map_name, "date": stamp,
		"runs": runs, "cuts": cuts, "slow": slow, "camera": _camera_i, "length": offset - STEP}
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var path := "%s/%s%s" % [SAVE_DIR, stamp.replace(":", "-").replace("T", "_"), FILE_EXT]
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		_toast_show("Could not save the clip")
		return
	f.store_var(data)
	f.close()
	_toast_show("Clip saved · %s (%s)" % [title, _clock(offset - STEP)])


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
	if d is not Dictionary or int(d.get("version", 0)) != FILE_VERSION:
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
		var del := _menu_button("Delete")
		del.pressed.connect(func() -> void:
			DirAccess.remove_absolute(path)
			_show_saved())
		row.add_child(del)
		_saved_list.add_child(row)
	_saved.show()
	var first := _saved_list.get_child(0) if _saved_list.get_child_count() > 0 else null
	if first is HBoxContainer:
		(first.get_child(0) as Button).grab_focus.call_deferred()


# ================================================================== UI

func _update_ui() -> void:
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
	_cam_label.text = "CAMERA  ·  %s" % String(CAMERAS[_camera_at(_playhead)]).to_upper()
	var state := "PLAYING" if _playing else ("SCRUBBING" if absf(_scrub) > 0.01 else "PAUSED")
	_state_label.text = state
	if _state_icon:
		_state_icon.texture = Icons.tex({"PLAYING": "play", "SCRUBBING": "scrub", "PAUSED": "pause"}[state], 32)
	_state_rate.text = "x" + _rate_text(RATES[_rate_i])
	_time_label.text = "%s  /  %s" % [_clock(_playhead), _clock(_total)]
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
	_bar.queue_redraw()


func _update_hints() -> void:
	var pad := Input.get_connected_joypads().size() > 0
	var list: Array
	if pad:
		list = [["A", "Pause" if _playing else "Play"], ["LT RT", "Scrub"], ["D-pad", "Camera / speed"],
			["X", "Cut"], ["Y", "Slow-mo"], ["L3 R3", "Trim"], ["View", "Hide UI"], ["Start", "Menu"]]
	else:
		list = [["Space", "Pause" if _playing else "Play"], ["Left Right", "Scrub"], ["C  Up Down", "Camera / speed"],
			["X", "Cut"], ["S", "Slow-mo"], ["[ ]", "Trim"], ["P", "Photo"], ["V", "Video"], ["H", "Hide UI"], ["Esc", "Menu"]]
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
	_gauges.offset_top = -205
	_gauges.offset_bottom = -110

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
	_hints.offset_bottom = -128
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
	panel.offset_top = -112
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
	_bar.custom_minimum_size.y = 36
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

	# replay menu
	_menu = _center_panel(560)
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 4)
	_menu.add_child(_menu_box)
	for entry: Array in _menu_actions():
		var b := _menu_button(entry[0])
		b.pressed.connect(entry[1])
		_menu_box.add_child(b)
		if entry[0] == "Director mode":
			_director_button = b
	_overlay.add_child(_menu)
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
	b.custom_minimum_size.y = 32
	b.add_theme_font_size_override("font_size", 15)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(1, 1, 1, 0.06)
	normal.set_corner_radius_all(4)
	normal.content_margin_left = 12
	var hot := normal.duplicate() as StyleBoxFlat
	hot.bg_color = Color(0.55, 0.27, 0.10, 0.95)
	hot.border_color = ORANGE
	hot.border_width_left = 3
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hot)
	b.add_theme_stylebox_override("focus", hot)
	b.add_theme_stylebox_override("pressed", hot)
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
