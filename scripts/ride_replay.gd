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
## sound (AviWriter), then packs that into an .mp4 (VideoEncoder), saved where the player picks
## (Videos/Loam by default).

const STEP := 1.0 / 30.0
const SESSION_FRAMES := 30 * 600          # about 10 minutes across all runs
const RUN_FRAMES := 30 * 300              # one run keeps its last 5 minutes
const SAVE_DIR := "user://replays"
const PHOTO_DIR := "user://photos"
const FILE_EXT := ".mtbreplay"
const FILE_VERSION := 3                   # 3: clip sequence + titles; 2: camera keyframes (1 and 2 still load)
## The clip editor: the video is a sequence of clips (parts of runs) in any order. Transitions
## go into a clip from the one before it.
const TRANSITIONS := ["Cut", "Crossfade", "Dip to black", "Dip to white", "Whip pan"]
const TR_CUT := 0
const TR_CROSSFADE := 1
const TR_DIP_BLACK := 2
const TR_DIP_WHITE := 3
const TR_WHIP := 4
const TR_LENGTHS := [0.25, 0.5, 0.75, 1.0, 1.5]
const TITLE_STYLES := ["Big title", "Lower third", "Caption"]
const MIN_SEG := 0.25                      # s, the shortest clip
const SequenceTimeline := preload("res://scripts/replay_timeline.gd")
const RATES := [1.0, 0.5, 0.25]
const SLOW_RATE := 0.3                     # director-mode slow motion, until a block is given its own
const SLOW_RATES := [0.1, 0.15, 0.2, 0.25, 0.3, 0.4, 0.5, 0.6, 0.75]      # right-click a slow-mo block
const CAMERAS := ["Chase", "Low filmer", "Side track", "Helmet cam", "Chin cam", "Drone", "Tripod",
	"Pan & follow", "Keyframes", "Free cam", "Orbit", "Overhead", "Walk", "VX filmer"]
const CAM_KEYS := 8
const CAM_FREE := 9
const CAM_ORBIT := 10
const CAM_OVERHEAD := 11
const CAM_WALK := 12                       # a filmer on foot: walks the ground, you steer it (Tab)
const CAM_VX := 13                         # a skate-video filmer right on your wheel with a VX1000 + fisheye
const WALK_EYE := 1.65                     # m, eye height above the ground on foot
## Camera looks (replay_look.gdshader), in photos and videos too.
const LOOKS := ["Clean", "Modern digital", "Action cam", "Vintage camcorder", "VHS", "16 mm film", "Super 8", "Black & white", "VX1000"]
const LOOK_VX := 8
## Lenses: 0 = each camera's own; a focal length (full-frame equivalent) fixes the view for every
## camera; the fisheye renders ultra wide and bends it round; Old cam and Phone keep each camera's
## view and change the picture (curved old lens / a vertical phone video). Each lens is a preset
## of the lens settings (LENS_FX), which the Lens & look panel can change.
const LENSES := ["Auto", "Fisheye", "14 mm", "24 mm", "35 mm", "50 mm", "85 mm", "200 mm", "Old cam", "Phone", "VX fisheye"]
const LENS_MM := [0.0, 0.0, 14.0, 24.0, 35.0, 50.0, 85.0, 200.0, 0.0, 0.0, 0.0]
const LENS_VX := 10                         # the skate-video "death lens" on a VX1000: 4:3, round dark corners
const LENS_FISHEYE := 1
const LENS_FOCAL_FIRST := 2
const LENS_FOCAL_LAST := 7
const LENS_PHONE := 9
## Picture shapes (the rest of the screen goes black): Phone is a 9:16 vertical strip.
const FRAMES := ["Full", "Phone 9:16", "Square", "4:5 portrait", "4:3"]
const FRAME_ASPECT := [0.0, 0.5625, 1.0, 0.8, 4.0 / 3.0]
const FX_DEFAULT := {"distortion": 0.0, "scale": 1.0, "chroma": 0.0, "sharpen": 0.0,
	"vignette": 0.0, "frame": 0, "dof": 0, "blur": 0.35}
const LENS_FX := {
	1: {"distortion": 1.1, "vignette": 1.0, "chroma": 0.2},
	8: {"distortion": -0.5, "chroma": 0.3, "vignette": 0.35},
	9: {"frame": 1, "dof": 1},
	10: {"distortion": 1.2, "vignette": 0.75, "frame": 4},
}
## The panel's sliders: key, label, min, max, step.
const FX_SLIDERS := [["distortion", "Distortion", -1.0, 1.5, 0.05], ["scale", "Distortion zoom", 0.5, 2.0, 0.05],
	["chroma", "Chromatic aberration", 0.0, 1.0, 0.05], ["sharpen", "Sharpness", 0.0, 1.0, 0.05],
	["vignette", "Vignette", 0.0, 1.0, 0.05]]
## The replay renders into its own buffer (a SubViewport) and the look pass draws it as the picture.
## When a lens enlarges the middle of the frame (fisheye, distortion zoom) the buffer is rendered
## bigger, by up to these factors, so the picture stays sharp.
const SUPERSAMPLE_MAX := 1.5
const SUPERSAMPLE_MAX_VIDEO := 2.0          # Ultra video renders
const SUPERSAMPLE_MAX_WEB := 1.25
const BUFFER_MAX_PIXELS := 16_600_000       # ~2x 1440p; a 4K render supersamples a little less
const LOOK_SHADER := preload("res://scripts/replay_look.gdshader")
const RAMP := 0.3                          # s slow motion takes to ease in and out
const BARS_ASPECT := 2.39                  # cinematic bars
const VIDEO_DIR := "Loam"                 # desktop videos: <Videos>/Loam
const ORANGE := Color("#d4743c")           # clay (Loam palette, UiStyle)
const TEAL := Color("#4fd6c4")
const TEXT := Color("#efe7da")
const DIM := Color("#a39a8c")
const PANEL := Color(0.07, 0.055, 0.042, 0.86)
const VIDEO_FPS := 30
const VIDEO_PREFS := "user://video.cfg"     # the last picked formats
const VIDEO_TAIL := 0.4                    # seconds held on the last frame before the file is closed
const RENDER_FPS := 60                     # desktop videos
const RENDER_SIZES := [Vector2i(3840, 2160), Vector2i(2560, 1440), Vector2i(1920, 1080)]
const RENDER_NAMES := ["4K", "1440p", "1080p"]
const RENDER_MB := [0.6, 0.3, 0.18]        # rough MB per frame at each size, .avi (for the size estimate)
const RENDER_DIR := "user://render"        # job clip + options, progress, result
const RideAudio := preload("res://scripts/ride_audio.gd")
const TireDust := preload("res://scripts/tire_dust.gd")
const ReplayShots := preload("res://scripts/replay_shots.gd")
const AviWriter := preload("res://scripts/avi_writer.gd")
const VideoEncoder := preload("res://scripts/video_encoder.gd")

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
	## other riders (multiplayer) near you: [name, bike pose, rider pose, parts, bones] each
	var others: Array = []

class Run:
	var frames: Array[Frame] = []
	var number := 1
	var looks := {}                          # other rider's name -> their look (outfit, paint)

	func length() -> float:
		return maxf(0.0, (frames.size() - 1) * STEP)

## The timeline: the playhead, the speed of the ride as a faint graph, markers for every jump
## (yellow, width = airtime) and crash (red), camera cuts (blue), keyframes (teal diamonds),
## slow motion and the trim range. Click / drag scrubs.
class TimelineBar extends Control:
	signal seek(t: float)
	signal key_moved(index: int, t: float)     # a keyframe diamond dragged (index into RideReplay._keys)
	signal key_drag_done
	signal key_clicked(index: int)             # clicked, not dragged
	signal key_menu(index: int, at: Vector2)
	signal slow_menu(index: int, at: Vector2)  # right-click on slow motion
	var total := 1.0
	var playhead := 0.0
	var run_starts: Array[float] = []
	var cuts: Array = []
	var slow: Array = []                    # [{p0, p1, i (index into RideReplay._slow), rate}]
	var trim := Vector2(-1, -1)
	var removed: Array = []
	var remove_start := -1.0
	var events: Array = []
	var keys: Array = []
	var graph := PackedVector2Array()       # (t, 0..1 speed) samples
	var loop := false
	var sel_key := -1                       # highlighted keyframe (index into RideReplay._keys)
	var _key_drag := -1
	var _key_dragged := false

	## The keyframe diamond under a point (they sit above the bar), or -1.
	func _key_at(pos: Vector2) -> int:
		var mid := size.y * 0.5 + 4.0
		if pos.y > mid - 6.0:
			return -1
		var best := -1
		var bd := 8.0
		for k: Dictionary in keys:
			var d := absf(_x(float(k.t)) - pos.x)
			if d <= bd:
				bd = d
				best = int(k.i)
		return best

	func _gui_input(event: InputEvent) -> void:
		var t: float = clampf(event.position.x / maxf(size.x, 1.0), 0.0, 1.0) * total if event is InputEventMouse else 0.0
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var ki := _key_at(event.position)
			if ki >= 0:
				key_menu.emit(ki, get_global_transform() * event.position)
				accept_event()
			else:
				for s: Dictionary in slow:
					if int(s.i) >= 0 and event.position.x >= _x(s.p0) - 3.0 and event.position.x <= _x(s.p1) + 3.0:
						slow_menu.emit(int(s.i), get_global_transform() * event.position)
						accept_event()
						break
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_key_drag = _key_at(event.position)
				_key_dragged = false
				if _key_drag >= 0:
					sel_key = _key_drag
					for k: Dictionary in keys:
						if int(k.i) == _key_drag:
							seek.emit(float(k.t))
					accept_event()
					return
			elif _key_drag >= 0:
				if _key_dragged:
					key_drag_done.emit()
				else:
					key_clicked.emit(_key_drag)
				_key_drag = -1
				accept_event()
				return
		if event is InputEventMouseMotion and _key_drag >= 0 and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_key_dragged = true
			key_moved.emit(_key_drag, t)
			accept_event()
			return
		var press: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
		var drag: bool = event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		if press or drag:
			seek.emit(t)
			accept_event()
		if event is InputEventMouseMotion:
			# a hand over a diamond: it can be dragged
			mouse_default_cursor_shape = Control.CURSOR_DRAG if _key_at(event.position) >= 0 else Control.CURSOR_ARROW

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
		for r: Dictionary in slow:
			draw_rect(Rect2(_x(r.p0), mid - 5, maxf(_x(r.p1) - _x(r.p0), 2.0), 10), Color("#f2c94c", 0.55))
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
			var r := 7.0 if int(k.get("i", -1)) == sel_key else 5.0
			var pts := PackedVector2Array([Vector2(x, mid - 14 - r), Vector2(x + r, mid - 14), Vector2(x, mid - 14 + r),
				Vector2(x - r, mid - 14)])
			draw_colored_polygon(pts, Color("#4fd6c4"))
			if r > 5.0:
				pts.append(pts[0])
				draw_polyline(pts, Color.WHITE, 1.5)
		if keys.size() > 1:
			draw_line(Vector2(_x(keys[0].t), mid - 14), Vector2(_x(keys[-1].t), mid - 14), Color("#4fd6c4", 0.45), 2.0)
		# removed sections: dark red, struck through
		for r: Vector2 in removed:
			var x0 := _x(r.x)
			var w := maxf(_x(r.y) - x0, 2.0)
			draw_rect(Rect2(x0, mid - 12, w, 24), Color(0.55, 0.08, 0.06, 0.75))
			draw_line(Vector2(x0, mid - 12), Vector2(x0 + w, mid + 12), Color(1, 0.4, 0.35, 0.9), 2.0)
			draw_line(Vector2(x0, mid + 12), Vector2(x0 + w, mid - 12), Color(1, 0.4, 0.35, 0.9), 2.0)
		if remove_start >= 0.0:
			var a := minf(remove_start, playhead)
			draw_rect(Rect2(_x(a), mid - 12, maxf(absf(_x(playhead) - _x(remove_start)), 2.0), 24), Color(0.9, 0.2, 0.15, 0.4))
			draw_line(Vector2(_x(remove_start), mid - 14), Vector2(_x(remove_start), mid + 14), Color("#ff5a5a"), 3.0)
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
## Multiplayer (main sets it): the other riders near you are recorded too, for duo clips.
var net: Net
const OTHERS_NEAR := 150.0                 # record riders this close (m)
const OTHERS_MAX := 4
var _ghosts := {}                          # name -> RemoteRider posed from the frames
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
var _slow: Array = []                      # [Vector3(t0, t1, speed)]
var _slow_start := -1.0
var _seq: Array = []                       # the clips in video order: [{a, b, tr, td}] source ranges, tr / td the transition into it
var _seq_starts := PackedFloat32Array()    # where each clip starts in the video (program time)
var _seq_total := 0.0
var _seg := 0                              # the clip playing
var _titles: Array = []                    # [{t, d, text, style}] in program time
var _marks := Vector2(-1, -1)              # in / out marks (program time) for "Keep selection"
var _sel_kind := ""                        # what's selected on the timeline: "seg", "segs" (several), "title" or ""
var _sel_i := -1
var _sel_segs: Array = []                  # the clips selected together ("segs"), sorted
var _prev_tex: ImageTexture                # the outgoing frame of a crossfade
var _prev_for := -1                        # (the clip it fades into)
var _drag_orig := {}                       # the clip as it was when a trim drag started
var _drag_undo := false
var _editing := false                      # the timeline editor is open (T)
var _timeline: SequenceTimeline
var _editor_box: VBoxContainer
var _inspector: HFlowContainer
var _insp_sig := ""
var _bin_row: HFlowContainer
var _title_root: Control
var _title_labels: Array[Control] = []
var _remove_start := -1.0                  # program time
var _undo: Array = []                      # edit snapshots (Ctrl+Z / Undo)
var _look_i := 0
var _lens_i := 0
var _fx := FX_DEFAULT.duplicate()           # the lens settings (LENS_FX preset, then the panel's changes)
var _dof: CameraAttributesPractical
var _fx_panel: PanelContainer
var _fx_controls := {}                      # key -> [control, value label]
var _fx_lens_label: Label
var _fx_look_label: Label
var _fx_frame_label: Label
var _fx_dof_label: Label
var _look_layer: CanvasLayer
var _look_rect: ColorRect
var _osd: Label                            # camcorder / VHS on-screen text (top left)
var _osd_low: Label                        # (bottom left: tape counter / date)
var _pilot := false                        # Tab: flying / walking the free or walk camera (mouse look)
var _pilot_hold := false                   # (right mouse held: the same, until released)
var _free_vel := Vector3.ZERO
var _walk_vy := 0.0
var _walk_phase := 0.0
var _tools: HFlowContainer
var _top_bar: PanelContainer
var _bottom: PanelContainer
var _tool_play: Button
var _tool_speed: Button
var _tool_cam: Button
var _tool_fly: Button
var _tool_slow: Button
var _tool_fx: Button
var _tool_remove: Button
var _tool_edit: Button
var _popup_pos := Vector2.ZERO             # where a popup opens when no button asked for it
var _pilot_hint: Label
var _last_event := Vector2i(-1, -1)        # run, frame of the last audio / dust event played
var _scrub := 0.0
var _trig_scrub := false                   # ... by the triggers
var _zoom_v := 0.0                         # controller zoom now, -1 out .. 1 in (eased)
var _zoom_step := 0.0                      # s until a fixed lens steps again
var _zoom_key := false                     # a keyframe is being zoomed (one undo for the whole pull)
var _hide_ui := false
var _recording := false                    # "Download video" is playing the clip into the recorder
var _rec_tail := 0.0
var _rec_hide_was := false
var _cam_continuous := false
var _shots := ReplayShots.new()
var _keys: Array = []                      # camera keyframes [{t, mode, pos, rot, fov}] sorted by t
var _key_mode := ReplayShots.Key.FIXED
var _subject := Vector3.ZERO
var _free_xf := Transform3D()
var _free_fov := 60.0
# flying on the Keyframes camera: off the keyframed path, from where it was, until it's saved in a
# keyframe or the timeline moves on (_key_fly_start). Borrows the free cam's place meanwhile.
var _key_fly := false
var _peek_t := -1.0                        # looking through a keyframe here, whatever camera the cuts say
var _key_fly_t := 0.0
var _key_fly_keep := []                    # the free cam's own [place, zoom]
var _bump_ms := 0                          # a bumper went down on the Keyframes camera (held: up / down)
const BUMP_HOLD := 200                     # ms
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
var _render_codec := "h264"               # VideoEncoder.CODECS id; "avi": as it is, every frame a full picture
var _web_format := ""                      # web videos: WebVideo format id ("" = the first this browser has)
var _render_shape := Vector2i.ZERO         # rendering copy: the video's size
var _asked_mp4 := false
var _encode_how := ""                      # rendering copy: how the .mp4 gets made (VideoEncoder.find)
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
var _buf: SubViewport                     # the replay picture is rendered here, then drawn by the look pass
var _buf_cam: Camera3D                    # (follows _camera, which stays current for 3D sound)
var _frame_bg: ColorRect                  # black round a phone / square picture
var _owns_3d := false                     # the main view's 3D is off while the replay draws its own
var _supersample := 1.0
var _buf_sync := 0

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
	_buf = SubViewport.new()
	_buf.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_buf.audio_listener_enable_3d = false
	_buf.handle_input_locally = false
	_buf.gui_disable_input = true
	add_child(_buf)
	_buf_cam = Camera3D.new()
	_buf_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_buf.add_child(_buf_cam)
	_buf_cam.make_current()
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
	frame.steer_y = bike.brake_level() - bike.in_throttle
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
	_record_others(frame, run)
	run.frames.append(frame)
	if run.frames.size() > RUN_FRAMES:
		run.frames.pop_front()


## The other riders you can see, as they're drawn right now (Net's buffered poses).
func _record_others(frame: Frame, run: Run) -> void:
	if net == null or not net.show_riders or net.players.is_empty():
		return
	var now := float(Time.get_ticks_msec())
	var here := bike.global_position
	var near: Array = []
	for slot: int in net.players:
		var p: Dictionary = net.players[slot]
		if now - float(p.get("heard", 0.0)) > Net.STALE_MS or p.get("buf") == null:
			continue
		var fr: Array = (p.buf as NetBuffer).sample(now)
		if fr.size() < 4:
			continue
		var d := (fr[0] as Transform3D).origin.distance_to(here)
		if d > OTHERS_NEAR:
			continue
		near.append([d, str(p.name), fr, p.get("look", {})])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in mini(near.size(), OTHERS_MAX):
		var e: Array = near[k]
		var fr: Array = e[2]
		frame.others.append([e[1], fr[0], fr[1], (fr[2] as Array).duplicate(), (fr[3] as Array).duplicate()])
		run.looks[e[1]] = e[3]


## Plays the other riders from frames a and b (weight between them); hides any not in this frame.
func _apply_others(run: Run, a: Frame, b: Frame, weight: float) -> void:
	var shown := {}
	if not a.others.is_empty():
		var eye := _camera.global_position if _camera else Vector3.INF
		for o: Array in a.others:
			var name: String = o[0]
			var g: RemoteRider = _ghosts.get(name)
			if g == null:
				g = RemoteRider.new()
				add_child(g)
				g.build(bike, run.looks.get(name, {}), name)
				g.set_tag_visible(false)            # no name tags in the shot
				_ghosts[name] = g
			var fr: Array = o.slice(1)
			for ob: Array in b.others:
				if ob[0] == name:
					fr = [(o[1] as Transform3D).interpolate_with(ob[1], weight),
						(o[2] as Transform3D).interpolate_with(ob[2], weight), o[3], o[4]]
					break
			g.visible = true
			g.pose(fr, eye)
			shown[name] = true
	for name: String in _ghosts:
		if not shown.has(name):
			(_ghosts[name] as Node3D).visible = false


func _clear_ghosts() -> void:
	for g: Node in _ghosts.values():
		if is_instance_valid(g):
			g.queue_free()
	_ghosts.clear()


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
	_slow = _slow_from_file(data)
	_camera_i = int(data.get("camera", 0))
	_keys = data.get("keys", [])
	_look_i = clampi(int(data.get("look", 0)), 0, LOOKS.size() - 1)
	_lens_i = clampi(int(data.get("lens", 0)), 0, LENSES.size() - 1)
	_fx = _lens_preset(_lens_i)
	var saved_fx: Dictionary = data.get("fx", {})
	for k: String in saved_fx:
		if _fx.has(k):
			_fx[k] = saved_fx[k]
	_viewing_saved = String(data.get("title", path.get_file().get_basename()))
	_begin(ragdoll, true)
	_seq = _seq_from_file(data)
	_titles = (data.get("titles", []) as Array).duplicate(true)
	_seg = 0
	_seq_changed()
	_seek_prog(0.0)
	_toast_show("Loaded saved clip")
	return true


## A file's clips: v3 saves them; v1 / v2 had a trim range and removed sections instead.
func _seq_from_file(data: Dictionary) -> Array:
	if data.has("seq"):
		return (data["seq"] as Array).duplicate(true)
	var trim: Vector2 = data.get("trim", Vector2(-1, -1))
	var span := trim if trim.x >= 0.0 else Vector2(0.0, _total)
	var removed: Array = data.get("removed", [])
	removed.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var out: Array = []
	for i in _view_runs.size():
		var t := maxf(span.x, _starts[i])
		var end := minf(span.y, _starts[i] + _view_runs[i].length())
		for r: Vector2 in removed:
			if r.y <= t or r.x >= end:
				continue
			if r.x > t:
				out.append(_new_seg(t, r.x))
			t = maxf(t, r.y)
		if end > t:
			out.append(_new_seg(t, end))
	return out


func _begin(ragdoll: Ragdoll, keep_edits := false) -> void:
	active = true
	_load_video_prefs()
	if OS.has_feature("web"):
		WebVideo.probe()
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
	_use_buffer(true)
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
		_titles = []
	_seq = _default_seq()
	_marks = Vector2(-1, -1)
	_sel_kind = ""
	_sel_i = -1
	_seg = 0
	_recalc_seq()
	_undo.clear()
	_remove_start = -1.0
	if _camera_i in [CAM_FREE, CAM_WALK]:
		_camera_i = 0
	_shots.setup(_view_runs, _starts, terrain)
	_line_run = -1
	_build_graph()
	_slow_start = -1.0
	_rate_i = 0
	_hide_ui = false
	audio.set_replaying(true)
	_overlay.show()
	_look_layer.show()
	_sync_tools()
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
	_set_pilot(false)
	_key_fly_end()
	_look_layer.hide()
	_use_buffer(false)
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
	_clear_ghosts()


# ================================================================== the clip sequence

func _new_seg(a: float, b: float, tr := TR_CUT, td := 0.5) -> Dictionary:
	return {"a": a, "b": b, "tr": tr, "td": td}


## One clip per run, in order: what a new edit starts from.
func _default_seq() -> Array:
	var out: Array = []
	for i in _view_runs.size():
		out.append(_new_seg(_starts[i], _starts[i] + _view_runs[i].length()))
	return out


## Where every clip starts in the video, and its length.
func _recalc_seq() -> void:
	_seq_starts.resize(_seq.size())
	var p := 0.0
	for i in _seq.size():
		_seq_starts[i] = p
		p += float(_seq[i].b) - float(_seq[i].a)
	_seq_total = maxf(p, STEP)


## After any change to the clips: drop empty ones, recount, keep the playhead in a clip.
func _seq_changed() -> void:
	_seq = _seq.filter(func(c: Dictionary) -> bool:
		c.a = clampf(float(c.a), 0.0, _total)
		c.b = clampf(float(c.b), 0.0, _total)
		return float(c.b) - float(c.a) >= STEP * 2.0)
	if _seq.is_empty():
		_seq = _default_seq()
	_recalc_seq()
	_seg = clampi(_seg, 0, _seq.size() - 1)
	_playhead = clampf(_playhead, float(_seq[_seg].a), float(_seq[_seg].b))
	_prev_for = -1
	if (_sel_kind == "seg" and _sel_i >= _seq.size()) or (_sel_kind == "segs" and _sel_segs.any(func(i: int) -> bool: return i >= _seq.size())):
		_select("", -1)
	_titles.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.t) < float(b.t))
	_refresh_bar()


## Where the playhead is in the video.
func _prog() -> float:
	if _seq.is_empty():
		return 0.0
	var c: Dictionary = _seq[_seg]
	return _seq_starts[_seg] + clampf(_playhead - float(c.a), 0.0, float(c.b) - float(c.a))


## The clip that plays at a video time.
func _seg_at(p: float) -> int:
	var i := 0
	for k in _seq.size():
		if p >= _seq_starts[k] - 0.0001:
			i = k
	return i


func _seek_prog(p: float, scrubbing := false) -> void:
	p = clampf(p, 0.0, _seq_total)
	_seg = _seg_at(p)
	_seek(float(_seq[_seg].a) + p - _seq_starts[_seg], scrubbing)


## A recording time as video times (once for every clip it's in).
func _to_prog(t: float) -> Array:
	var out: Array = []
	for i in _seq.size():
		var c: Dictionary = _seq[i]
		if t >= float(c.a) - 0.0001 and t <= float(c.b) + 0.0001:
			out.append(_seq_starts[i] + t - float(c.a))
	return out


## A recording range as video ranges (cut to each clip it's in).
func _range_to_prog(r: Vector2) -> Array:
	var out: Array = []
	for i in _seq.size():
		var c: Dictionary = _seq[i]
		var a := maxf(r.x, float(c.a))
		var b := minf(r.y, float(c.b))
		if b > a:
			out.append(Vector2(_seq_starts[i] + a - float(c.a), _seq_starts[i] + b - float(c.a)))
	return out


## Splits the clip at video time p; returns the index of the clip that starts there.
func _split_prog(p: float) -> int:
	var i := _seg_at(p)
	var c: Dictionary = _seq[i]
	var t := float(c.a) + p - _seq_starts[i]
	if t - float(c.a) < MIN_SEG * 0.5:
		return i
	if float(c.b) - t < MIN_SEG * 0.5:
		return i + 1
	var right := _new_seg(t, float(c.b))
	if c.has("cam"):
		right.cam = c.cam          # both halves keep the clip's camera until you change one
	c.b = t
	_seq.insert(i + 1, right)
	_recalc_seq()
	return i + 1


## Takes the video between p0 and p1 out (the clips either side join up).
func _cut_prog(p0: float, p1: float) -> bool:
	var i0 := _split_prog(p0)
	var i1 := _split_prog(p1)
	if i1 - i0 >= _seq.size():
		return false
	for k in i1 - i0:
		_seq.remove_at(i0)
	if i0 < _seq.size():
		_seq[i0].tr = TR_CUT
	return true


## Keeps only the video between p0 and p1.
func _keep_prog(p0: float, p1: float) -> void:
	var i0 := _split_prog(p0)
	var i1 := _split_prog(p1)
	_seq = _seq.slice(i0, i1)
	if not _seq.is_empty():
		_seq[0].tr = TR_CUT


# ================================================================== timeline maths

func _locate(t: float) -> Vector2i:
	var ri := 0
	for i in _starts.size():
		if t >= _starts[i] - 0.0001:
			ri = i
	var local := clampf(t - _starts[ri], 0.0, _view_runs[ri].length())
	return Vector2i(ri, mini(floori(local / STEP), _view_runs[ri].frames.size() - 1))


func _current_run() -> int:
	return _locate(_playhead).x


func _effective_rate() -> float:
	return _rate_at(_playhead)


func _rate_at(t: float) -> float:
	var r: float = RATES[_rate_i]
	if _director:
		r *= _slow_speed(t)
	return r


## 0 = normal speed, 1 = full slow motion; eases in and out over RAMP at each end of a range.
func _slow_weight(t: float) -> float:
	var w := 0.0
	for s: Vector3 in _slow:
		w = maxf(w, _block_weight(s, t))
	if _slow_start >= 0.0 and t >= _slow_start:
		w = 1.0
	return w


func _block_weight(s: Vector3, t: float) -> float:
	var ramp := minf(RAMP, (s.y - s.x) * 0.5)
	return minf(smoothstep(s.x - 0.0001, s.x + ramp, t), 1.0 - smoothstep(s.y - ramp, s.y + 0.0001, t))


## How fast slow motion plays recording time t: each block at its own speed, the slowest where two overlap.
func _slow_speed(t: float) -> float:
	var r := 1.0
	for s: Vector3 in _slow:
		r = minf(r, lerpf(1.0, s.z, _block_weight(s, t)))
	if _slow_start >= 0.0 and t >= _slow_start:
		r = minf(r, SLOW_RATE)
	return r


## A clip's slow motion. The speeds are beside the ranges ("slow_rates"), so a game from before they
## were added still opens the clip; a clip from before plays at SLOW_RATE.
static func _slow_from_file(data: Dictionary) -> Array:
	var out: Array = []
	var ranges: Array = data.get("slow", [])
	var rates: Array = data.get("slow_rates", [])
	for i in ranges.size():
		var r: Vector2 = ranges[i]
		out.append(Vector3(r.x, r.y, clampf(float(rates[i]), 0.05, 1.0) if i < rates.size() else SLOW_RATE))
	return out


func _in_slow(t: float) -> bool:
	return _slow_weight(t) > 0.5


## The camera filming recording time t. use_clip: the playing clip's own camera (its "cam", set
## from its first block on the timeline's camera track) starts it, and only cuts inside the clip
## change it; without one (or use_clip false) the cuts before t decide, else the base camera.
func _camera_at(t: float, use_clip := true) -> int:
	if use_clip and _peek_t >= 0.0 and not _playing and absf(t - _peek_t) < 0.001:
		return CAM_KEYS
	var clip_cam := -1
	var a := -INF
	if use_clip and _seg >= 0 and _seg < _seq.size():
		var c: Dictionary = _seq[_seg]
		if t >= float(c.a) - 0.0001 and t <= float(c.b) + 0.0001:
			clip_cam = int(c.get("cam", -1))
			a = float(c.a)
	if not _director:
		return clip_cam if clip_cam >= 0 else _camera_i
	var cam := clip_cam if clip_cam >= 0 else _camera_i
	var found := clip_cam >= 0
	for c: Dictionary in _cuts:
		if c.t <= t + 0.0001 and (clip_cam < 0 or c.t > a + 0.0001):
			cam = c.cam
			found = true
	return cam if found else _camera_i


# ================================================================== per frame

func _process(delta: float) -> void:
	# free look ends when the right button is up, even if its release never reached us
	# (alt-tab, a menu took the event): otherwise the pointer stayed hidden
	if _pilot_hold and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_set_pilot(false)
	# release old runs a little at a time so restarting never hitches
	if not _retired.is_empty():
		var clip: Array = _retired[0]
		for i in mini(48, clip.size()):
			clip.pop_back()
		if clip.is_empty():
			_retired.pop_front()
	if not active:
		if _owns_3d:
			_use_buffer(false)
		return
	if _render_pid >= 0:
		_poll_render()
	_toast_t -= delta
	_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	_toast.visible = not _recording
	if _recording and _rec_desktop:
		_capture_video_frame()
		delta = 1.0 / _video_fps         # the video's own clock: smooth however slow the PC renders
	if _recording and not _playing:
		_rec_tail -= delta
		if _rec_tail <= 0.0:
			_stop_video(false)
	if _peek_t >= 0.0 and (_playing or absf(_playhead - _peek_t) > 0.001):
		_peek_t = -1.0
	_key_fly_check()
	if _camera_at(_playhead) in [CAM_FREE, CAM_WALK, CAM_KEYS] and not _menu.visible and not _saved.visible \
			and not _render_box.visible and not (_recording and _camera_at(_playhead) == CAM_KEYS):
		_fly_free(delta)
	elif _pilot:
		_set_pilot(false)
	_pad_zoom(delta)
	if absf(_scrub) > 0.01:
		_playing = false
		_seek_prog(_prog() + _scrub * delta * 3.0, true)
	elif _playing and not _menu.visible and not _saved.visible:
		var rate := _effective_rate()
		var before := _playhead
		_playhead += delta * rate
		var ended := false
		if _playhead >= float(_seq[_seg].b):
			if _seg + 1 < _seq.size():
				# on to the next clip (a cut, or its transition)
				_enter_seg(_seg + 1, _playhead - float(_seq[_seg].b))
				before = _playhead
			else:
				_playhead = float(_seq[_seg].b)
				ended = true
		_play_events(before, _playhead, rate, delta)
		if ended:
			if _loop and not _recording:
				_seek_prog(0.0)
			else:
				_set_playing(false)
	_apply_frame(delta)
	_update_look()
	_update_ui()


## Playback moves into clip i: a crossfade keeps the last frame of the clip before to fade from.
func _enter_seg(i: int, over: float) -> void:
	if int(_seq[i].tr) == TR_CROSSFADE and _owns_3d:
		_prev_tex = ImageTexture.create_from_image(_buf.get_texture().get_image())
		_prev_for = i
	_seg = i
	_playhead = minf(float(_seq[i].a) + over, float(_seq[i].b))
	_last_event = _locate(_playhead)
	_cam_continuous = false
	_visual_dust.clear()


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


## Moves the playhead to a recording time: in the clip playing if it's there, else the first clip
## that has it (or the next clip after it, when that part is cut out of the video).
func _seek(t: float, scrubbing := false) -> void:
	var c: Dictionary = _seq[_seg]
	if t < float(c.a) - 0.0001 or t > float(c.b) + 0.0001:
		var pick := -1
		for i in _seq.size():
			if t >= float(_seq[i].a) - 0.0001 and t <= float(_seq[i].b) + 0.0001:
				pick = i
				break
		if pick < 0:
			var best := INF
			for i in _seq.size():
				var a := float(_seq[i].a)
				if a >= t and a - t < best:
					best = a - t
					pick = i
		_seg = pick if pick >= 0 else _seq.size() - 1
		c = _seq[_seg]
	_playhead = clampf(t, float(c.a), float(c.b))
	_prev_for = -1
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
	_apply_others(_view_runs[at.x], a, b, weight)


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
	_fisheye.visible = onboard and HeadCam.fisheye > 0.001 and _lens_i == 0
	if onboard:
		HeadCam.sync_fisheye(_fisheye)
	_camera.set_cull_mask_value(20, not onboard)
	if _visual_rider:
		_visual_rider.set_pov(onboard)          # leaves the face out: the camera is inside the head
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
		_camera.fov = _lens_fov(HeadCam.vfov(_camera))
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
			shot = {"xf": _free_xf, "fov": _free_fov} if _key_fly \
				else _shots.keyframed(_keys, t, _shots.steady_subject(t))
		CAM_FREE:
			shot = {"xf": _free_xf, "fov": _free_fov}
		CAM_WALK:
			var bob := Vector3(0, sin(_walk_phase * 2.0) * 0.025, 0) + _free_xf.basis.x * sin(_walk_phase) * 0.015
			shot = {"xf": Transform3D(_free_xf.basis, _free_xf.origin + bob), "fov": _free_fov}
		CAM_ORBIT:
			shot = _orbit_shot(t, subject)
		CAM_OVERHEAD:
			shot = _overhead_shot(t, subject)
		CAM_VX:
			shot = _shots.vx_filmer(t, subject)
	if shot.is_empty():
		shot = _shots.chase(t, subject)
	var xf: Transform3D = shot.xf
	if (_handheld and not (_key_fly and mode == CAM_KEYS) and mode in [1, 2, 5, 6, 7, CAM_KEYS, CAM_ORBIT, CAM_WALK]) or mode == CAM_VX:
		xf.basis = xf.basis * _shake(t, 0.5 if mode == 5 else (1.6 if mode in [CAM_WALK, CAM_VX] else 1.0))
	_camera.near = 0.05
	_camera.global_transform = xf
	_camera.fov = _lens_fov(shot.fov)


## A filmer's hands: a slow, small wander in pitch, yaw and roll, the same every time t plays.
func _shake(t: float, amount: float) -> Basis:
	var a := 0.0045 * amount
	var pitch := (sin(t * 1.31) + sin(t * 2.97 + 1.3) * 0.6 + sin(t * 7.3) * 0.15) * a
	var yaw := (sin(t * 1.07 + 2.1) + sin(t * 3.41 + 0.4) * 0.5 + sin(t * 8.1 + 1.0) * 0.15) * a
	var roll := (sin(t * 0.83 + 0.7) + sin(t * 2.3) * 0.4) * a * 0.6
	return Basis.from_euler(Vector3(pitch, yaw, roll))


## Free / walk camera. Tab (or holding the right mouse button) takes control: the mouse looks,
## W A S D move, Q E down / up (free cam), Shift fast, Ctrl or Alt slow and precise, the wheel
## zooms. Moves ease in and out, so keyframed shots come out smooth. On a pad the left stick
## moves, the right stick looks and the triggers zoom (_pad_zoom). Walk keeps you on your feet at eye height.
func _fly_free(delta: float) -> void:
	var walk := _camera_at(_playhead) == CAM_WALK
	var move := Vector3.ZERO
	var look := Vector2.ZERO
	if _pilot:
		move.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.z = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		move.y = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	# controllers: drifting sticks and devices stuck at one end (wheels, pedals, tablets that
	# show up as controllers) are left out by Pad.stick, so the camera only moves when you move it
	for pad in Input.get_connected_joypads():
		var l := Pad.stick(pad, JOY_AXIS_LEFT_X)
		var r := Pad.stick(pad, JOY_AXIS_RIGHT_X)
		if _camera_at(_playhead) == CAM_KEYS and (_bump_ms == 0 or Time.get_ticks_msec() - _bump_ms < BUMP_HOLD):
			move += Vector3(l.x, 0.0, l.y)      # (a tapped bumper changes the camera)
			look += r * 2.2 * delta
			continue
		var updown := float(Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)) \
			- float(Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER))
		move += Vector3(l.x, updown if not walk else 0.0, l.y)
		look += r * 2.2 * delta
	if _camera_at(_playhead) == CAM_KEYS and not _key_fly:
		if not _pilot and move == Vector3.ZERO and look == Vector2.ZERO:
			_free_vel = Vector3.ZERO
			return
		_key_fly_start()
	var fine := Input.is_physical_key_pressed(KEY_CTRL) or Input.is_physical_key_pressed(KEY_ALT)
	var fast := Input.is_physical_key_pressed(KEY_SHIFT)
	var speed := (4.0 if walk else 9.0) * (2.5 if fast else 1.0) * (0.2 if fine else 1.0)
	var want: Vector3
	if walk:
		var yaw := Basis(Vector3.UP, _free_xf.basis.get_euler().y)
		want = yaw * Vector3(move.x, 0.0, move.z).limit_length(1.0) * speed
	else:
		want = _free_xf.basis * move.limit_length(1.0) * speed
	# ease: quick to start, a soft stop (a camera operator's dolly, not a teleport)
	_free_vel = _free_vel.lerp(want, 1.0 - exp(-delta * (10.0 if want.length() > _free_vel.length() else 6.0)))
	_free_xf.origin += _free_vel * delta
	if walk:
		var ground := terrain.get_height(_free_xf.origin.x, _free_xf.origin.z) if terrain else 0.0
		var eye := ground + WALK_EYE
		if _free_xf.origin.y > eye + 0.05:
			_walk_vy -= 9.81 * delta
			_free_xf.origin.y = maxf(_free_xf.origin.y + _walk_vy * delta, eye)
		else:
			_walk_vy = 0.0
			_free_xf.origin.y = lerpf(_free_xf.origin.y, eye, 1.0 - exp(-delta * 14.0))
		var stride := Vector2(_free_vel.x, _free_vel.z).length()
		_walk_phase += delta * stride * 2.2
	if look != Vector2.ZERO:
		_turn_free(look * (0.35 if fine else 1.0))


## Off the keyframed path from here: the view becomes yours to move. F / X saves it in a keyframe.
func _key_fly_start() -> void:
	if _key_fly or _camera_at(_playhead) != CAM_KEYS:
		return
	if not _keys.is_empty():
		_set_playing(false)
	var xf := _camera.global_transform
	var fov := _camera.fov
	if not _keys.is_empty():
		var shot := _shots.keyframed(_keys, _playhead, _shots.steady_subject(_playhead))
		xf = shot.xf                       # (without the handheld shake, or the lens)
		fov = shot.fov
	_key_fly_keep = [_free_xf, _free_fov]
	var e := xf.basis.get_euler()
	_free_xf = Transform3D(Basis.from_euler(Vector3(e.x, e.y, 0.0)), xf.origin)
	_free_fov = clampf(fov, 6.0, 100.0)
	_free_vel = Vector3.ZERO
	_key_fly = true
	_key_fly_t = _playhead


func _key_fly_end() -> void:
	if not _key_fly:
		return
	_key_fly = false
	_free_xf = _key_fly_keep[0]
	_free_fov = _key_fly_keep[1]
	_free_vel = Vector3.ZERO


## Back on the keyframes once the video plays or moves (with none yet, the view stays yours).
func _key_fly_check() -> void:
	if not _key_fly:
		return
	var moved := _playing or absf(_playhead - _key_fly_t) > 0.001
	if _camera_at(_playhead) != CAM_KEYS or (moved and not _keys.is_empty()):
		if _playing and _pilot:
			_set_pilot(false)
		_key_fly_end()


## The cameras the triggers zoom (on the others they move along the timeline).
func _zoomable() -> bool:
	return _camera_at(_playhead) in [CAM_FREE, CAM_WALK, CAM_KEYS]


## Controller zoom: right trigger in, left trigger out, the further the faster. The free and walk
## cameras zoom themselves (X then keeps it in a keyframe); on the Keyframes camera it's the
## keyframe at the playhead that zooms (or the one close by: it goes to it first), or your view while
## you're flying or there's no keyframe near.
func _pad_zoom(delta: float) -> void:
	var want := 0.0
	if _zoomable() and not (_menu.visible or _saved.visible or _render_box.visible or _recording):
		for pad in Input.get_connected_joypads():
			want += Pad.steady("%d:rt" % pad, Vector2(Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT), 0.0)).x \
				- Pad.steady("%d:lt" % pad, Vector2(Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT), 0.0)).x
	want = clampf(want, -1.0, 1.0)
	_zoom_v = lerpf(_zoom_v, want, 1.0 - exp(-delta * 9.0))
	_zoom_step = maxf(_zoom_step - delta, 0.0)
	if want == 0.0 and absf(_zoom_v) < 0.01:
		_zoom_v = 0.0
		_zoom_step = 0.0
		_zoom_key = false
		return
	if not _zoomable():
		return
	if _lens_is_focal():
		# a fixed lens: the next one, again every so often while held
		if want != 0.0 and _zoom_step <= 0.0:
			_zoom_step = 0.35
			_set_lens(clampi(_lens_i + (1 if want > 0.0 else -1), LENS_FOCAL_FIRST, LENS_FOCAL_LAST), true)
		return
	if _lens_i in [LENS_FISHEYE, LENS_VX]:
		if want != 0.0:
			_toast_show("The %s lens doesn't zoom · pick another in Lens & look" % LENSES[_lens_i])
		return
	var pull := exp(-_zoom_v * 1.2 * delta)
	if _camera_at(_playhead) != CAM_KEYS or _key_fly:
		_free_fov = clampf(_free_fov * pull, 6.0, 100.0)
		return
	if not _zoom_key:
		if want == 0.0:
			return
		var near := -1
		for i in _keys.size():
			if absf(float(_keys[i].t) - _playhead) < (0.5 if near < 0 else absf(float(_keys[near].t) - _playhead)):
				near = i
		if near < 0:
			_key_fly_start()                   # no keyframe here: the view zooms, to be saved as one
			return
		_set_playing(false)
		if absf(float(_keys[near].t) - _playhead) > 0.001:
			for q: float in _to_prog(float(_keys[near].t)):
				_seek_prog(q, true)
				break
		_push_undo()
		_zoom_key = true
		_select("key", near)
	if _sel_kind != "key" or _sel_i < 0 or _sel_i >= _keys.size():
		_zoom_key = false
		return
	_keys[_sel_i].fov = clampf(float(_keys[_sel_i].fov) * pull, 6.0, 100.0)
	_toast_show("Keyframe %d · zoom %d°" % [_sel_i + 1, roundi(float(_keys[_sel_i].fov))])


func _turn_free(look: Vector2) -> void:
	var e := _free_xf.basis.get_euler()
	e.y -= look.x
	e.x = clampf(e.x - look.y, -1.5, 1.5)
	e.z = 0.0
	_free_xf.basis = Basis.from_euler(e)


## Take / give back control of the free or walk camera (mouse captured while flying).
func _set_pilot(on: bool, hold := false) -> void:
	_pilot = on
	_pilot_hold = on and hold
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE
	if not on:
		_free_vel = Vector3.ZERO


## Orbit: circles the rider at a steady pace, a little above (the same every time t plays).
func _orbit_shot(t: float, subject: Vector3) -> Dictionary:
	var a := t * 0.32
	var eye := subject + Vector3(sin(a) * 4.6, 1.1, cos(a) * 4.6)
	if terrain:
		eye.y = maxf(eye.y, terrain.get_height(eye.x, eye.z) + 0.6)
	return {"xf": Transform3D(Basis.looking_at(subject - eye, Vector3.UP), eye), "fov": 52.0}


## Overhead: high above, looking down on the line, the travel direction at the top of frame.
func _overhead_shot(t: float, subject: Vector3) -> Dictionary:
	var c := _shots.smooth_position(t, 0.8) + Vector3.UP * 0.65
	var h := _shots.heading(t)
	h.y = 0.0
	h = h.normalized() if h.length_squared() > 0.01 else Vector3.FORWARD
	var eye := c - h * 3.0 + Vector3.UP * 16.0
	var at := subject.lerp(c, 0.5) + h * 1.5
	return {"xf": Transform3D(Basis.looking_at(at - eye, h), eye), "fov": 46.0}


## The lens: Auto keeps each camera's own field of view; a focal length fixes it (vertical FOV
## of a full-frame sensor, 24 mm tall); the fisheye renders ~150° wide for the barrel pass.
func _lens_fov(own: float) -> float:
	if not _lens_is_focal() and _lens_i not in [LENS_FISHEYE, LENS_VX]:
		return own
	if _lens_i in [LENS_FISHEYE, LENS_VX]:
		# 120 degrees across the picture (wider leaves too few pixels in the middle)
		var s := _picture_rect().size
		var aspect := s.x / maxf(s.y, 1.0)
		return rad_to_deg(2.0 * atan(tan(deg_to_rad(60.0)) / maxf(aspect, 0.3)))
	return rad_to_deg(2.0 * atan(12.0 / float(LENS_MM[_lens_i])))


func _lens_is_focal() -> bool:
	return _lens_i >= LENS_FOCAL_FIRST and _lens_i <= LENS_FOCAL_LAST


static func _lens_preset(i: int) -> Dictionary:
	var fx := FX_DEFAULT.duplicate()
	fx.merge(LENS_FX.get(i, {}), true)
	return fx


func _fx_active() -> bool:
	for k: String in FX_DEFAULT:
		if k != "blur" and k != "dof" and not is_equal_approx(float(_fx[k]), float(FX_DEFAULT[k])):
			return true
	return false


## Turns the replay's own picture buffer on or off. While it's on, the main view draws no 3D
## (the buffer shares its world), so the frame isn't rendered twice.
func _use_buffer(on: bool) -> void:
	_owns_3d = on
	get_viewport().disable_3d = on
	_buf.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if on:
		_sync_buffer_settings()
		var m := _look_rect.material as ShaderMaterial
		m.set_shader_parameter("src", _buf.get_texture())


## The buffer renders like the main view: anti-aliasing, render scale, LOD (Graphics.apply).
func _sync_buffer_settings() -> void:
	var vp := get_viewport()
	_buf.msaa_3d = vp.msaa_3d
	_buf.screen_space_aa = vp.screen_space_aa
	_buf.use_taa = vp.use_taa
	_buf.use_debanding = vp.use_debanding
	_buf.mesh_lod_threshold = vp.mesh_lod_threshold
	_buf.scaling_3d_mode = vp.scaling_3d_mode
	# a render scale above 100 % (Ultra supersampling) stacks on the lens's own bigger buffer: keep
	# the total within the same pixel budget (4K fisheye videos would otherwise render ~26 MP frames)
	var sc := vp.scaling_3d_scale
	if sc > 1.0:
		sc = clampf(sqrt(BUFFER_MAX_PIXELS / maxf(float(_buf.size.x * _buf.size.y), 1.0)), 1.0, sc)
	_buf.scaling_3d_scale = sc
	_buf.anisotropic_filtering_level = vp.anisotropic_filtering_level
	_buf.use_occlusion_culling = vp.use_occlusion_culling
	_buf.positional_shadow_atlas_size = vp.positional_shadow_atlas_size


## Where the picture goes on screen: everything, or a centred phone / square / 4:5 strip.
func _picture_rect() -> Rect2:
	var vs := get_viewport().get_visible_rect().size
	var fa: float = FRAME_ASPECT[clampi(int(_fx.frame), 0, FRAME_ASPECT.size() - 1)]
	if fa <= 0.0:
		return Rect2(Vector2.ZERO, vs)
	var sz := Vector2(vs.y * fa, vs.y)
	if sz.x > vs.x:
		sz = Vector2(vs.x, vs.x / fa)
	return Rect2(((vs - sz) * 0.5).floor(), sz.floor())


## How much the lens enlarges the middle of the picture (1 = not at all): the buffer is rendered
## that much bigger (within limits) so the middle keeps full detail.
func _lens_magnify(aspect: float) -> float:
	var k := float(_fx.distortion)
	var edge2 := 0.25 * aspect * aspect
	var centre := (1.0 / (1.0 + k * edge2) if k >= 0.0 else 1.0 - k * edge2) / maxf(float(_fx.scale), 0.01)
	return 1.0 / maxf(centre, 0.01)


## The picture buffer, the look pass, depth of field and the camcorder / VHS on-screen text.
func _update_look() -> void:
	var rect := _picture_rect()
	_frame_bg.visible = rect.size != get_viewport().get_visible_rect().size
	_look_rect.position = rect.position
	_look_rect.size = rect.size
	_look_rect.visible = true
	var limit := SUPERSAMPLE_MAX_WEB if OS.has_feature("web") else (SUPERSAMPLE_MAX_VIDEO if _render_child else SUPERSAMPLE_MAX)
	var ss := clampf(_lens_magnify(rect.size.x / maxf(rect.size.y, 1.0)), 1.0, limit)
	ss = minf(ss, sqrt(BUFFER_MAX_PIXELS / maxf(rect.size.x * rect.size.y, 1.0)))
	ss = maxf(snappedf(ss, 0.05), 1.0)
	var want := Vector2i((rect.size * ss).round())
	if _buf.size != want:
		_buf.size = want
	_supersample = ss
	_buf_sync += 1
	if _buf_sync % 30 == 0:
		_sync_buffer_settings()
	_buf_cam.global_transform = _camera.global_transform
	_buf_cam.fov = _camera.fov
	_buf_cam.near = _camera.near
	_buf_cam.far = _camera.far
	_buf_cam.cull_mask = _camera.cull_mask
	_buf_cam.environment = _camera.environment
	var m := _look_rect.material as ShaderMaterial
	m.set_shader_parameter("out_size", rect.size)
	m.set_shader_parameter("supersample", ss)
	m.set_shader_parameter("look", _look_i)
	m.set_shader_parameter("distortion", float(_fx.distortion))
	m.set_shader_parameter("dist_scale", float(_fx.scale))
	m.set_shader_parameter("chroma", float(_fx.chroma))
	m.set_shader_parameter("sharpen", float(_fx.sharpen))
	m.set_shader_parameter("vignette", float(_fx.vignette))
	m.set_shader_parameter("clock", _playhead)
	var tr := _transition_state()
	m.set_shader_parameter("xfade", float(tr.xfade))
	if float(tr.xfade) > 0.0:
		m.set_shader_parameter("prev_tex", _prev_tex)
	var fc: Color = tr.color
	m.set_shader_parameter("fade_color", Vector4(fc.r, fc.g, fc.b, float(tr.fade)))
	m.set_shader_parameter("whip", float(tr.whip))
	_update_titles(rect)
	# depth of field: focus on the rider, the rest goes soft (desktop renderer only)
	if int(_fx.dof) == 1:
		if _dof == null:
			_dof = CameraAttributesPractical.new()
			_dof.dof_blur_far_enabled = true
			_dof.dof_blur_near_enabled = true
		var dist := _camera.global_position.distance_to(_subject)
		_dof.dof_blur_far_distance = dist + 1.5
		_dof.dof_blur_far_transition = maxf(dist * 1.5, 4.0)
		_dof.dof_blur_near_distance = maxf(dist - 1.2, 0.1)
		_dof.dof_blur_near_transition = maxf(minf(dist - 1.2, 2.0), 0.05)
		_dof.dof_blur_amount = 0.02 + 0.28 * float(_fx.blur)
		_camera.attributes = _dof
	elif _camera.attributes != null:
		_camera.attributes = null
	_buf_cam.attributes = _camera.attributes
	_osd.visible = _look_i in [3, 4]
	_osd_low.visible = _osd.visible
	if _osd.visible:
		# the classic corners in videos and with the UI hidden; clear of the editor's panels otherwise
		var clean := _hide_ui or _recording
		_osd.position = Vector2(60, 44 if clean else 104)
		_osd_low.offset_bottom = -54 if clean else -272
		var secs := int(_playhead)
		var d := Time.get_date_dict_from_system()
		var months := ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
		if _look_i == 4:
			_osd.text = "PLAY ▶"
			_osd_low.text = "SP   0:%02d:%02d" % [secs / 60, secs % 60]
		else:
			_osd.text = "● REC"
			_osd_low.text = "%s %d %d\n4:%02d:%02d PM" % [months[d.month - 1], d.day, d.year, (12 + secs / 60) % 60, secs % 60]



# ================================================================== the timeline editor (T)

func _build_editor(col: VBoxContainer) -> void:
	_editor_box = VBoxContainer.new()
	_editor_box.add_theme_constant_override("separation", 6)
	_editor_box.hide()
	col.add_child(_editor_box)
	# the bin: runs (and saved clips) to add to the end of the video
	_bin_row = HFlowContainer.new()
	_bin_row.add_theme_constant_override("h_separation", 5)
	_bin_row.add_theme_constant_override("v_separation", 5)
	_editor_box.add_child(_bin_row)
	_timeline = SequenceTimeline.new()
	_timeline.transition_names = TRANSITIONS
	_timeline.custom_minimum_size.y = 170
	_editor_box.add_child(_timeline)
	_timeline.seek.connect(func(p: float) -> void:
		_set_playing(false)
		_seek_prog(p, true))
	_timeline.selected.connect(_select)
	_timeline.seg_moved.connect(_move_seg)
	_timeline.segs_selected.connect(_select_segs)
	_timeline.segs_moved.connect(_move_segs)
	_timeline.seg_trimmed.connect(_trim_seg)
	_timeline.edit_finished.connect(func() -> void:
		_drag_undo = false
		var sel := _sel_i
		_seq_changed()
		_select(_sel_kind, sel))
	_timeline.title_changed.connect(func(i: int, t: float, d: float) -> void:
		if not _drag_undo:
			_push_undo()
			_drag_undo = true
		_titles[i].t = t
		_titles[i].d = d
		_refresh_bar())
	_timeline.cam_clicked.connect(_cam_block_clicked)
	_timeline.key_moved.connect(_key_dragged)
	_timeline.key_drag_done.connect(_key_drag_finished)
	_timeline.key_clicked.connect(_go_to_key)
	_timeline.key_menu.connect(_key_menu)
	_timeline.slow_menu.connect(_slow_menu)
	_inspector = HFlowContainer.new()
	_inspector.add_theme_constant_override("h_separation", 5)
	_inspector.add_theme_constant_override("v_separation", 5)
	_editor_box.add_child(_inspector)


func _toggle_editor() -> void:
	_editing = not _editing
	_editor_box.visible = _editing
	_bar.visible = not _editing
	_gauges.visible = not _editing
	_hints.visible = not _editing
	if _editing:
		_insp_sig = ""
		_fill_bin()
		_refresh_bar()
		_toast_show("Timeline · drag clips to move them, their ends to trim · E split · [ ] Enter keep a part · Ctrl+wheel zoom")
	else:
		_select("", -1)
	_sync_tools()


func _select(kind: String, i: int) -> void:
	_sel_kind = kind
	_sel_i = i
	if kind != "segs":
		_sel_segs = []
	if _timeline:
		_timeline.sel_kind = kind
		_timeline.sel_index = i
		_timeline.multi = _sel_segs
		_timeline.queue_redraw()
	_sync_inspector()


## Several clips at once (a box on the timeline, Ctrl / Shift + click, Ctrl + A). One or none
## falls back to the plain selection.
func _select_segs(indices: Array) -> void:
	var list := []
	for i: int in indices:
		if i >= 0 and i < _seq.size() and not list.has(i):
			list.append(i)
	list.sort()
	if list.size() <= 1:
		_select("seg" if list.size() == 1 else "", list[0] if list.size() == 1 else -1)
		return
	_sel_segs = list
	_select("segs", list[0])


## The selected clips moved together, in their order, in front of clip `to` (as it was before).
func _move_segs(indices: Array, to: int) -> void:
	_push_undo()
	var moving := []
	for i: int in indices:
		moving.append(_seq[i])
	# the first clip from `to` on that stays put: they go in front of it
	var stay := to
	while stay < _seq.size() and indices.has(stay):
		stay += 1
	var before: Dictionary = _seq[stay] if stay < _seq.size() else {}
	for c in moving:
		_seq.erase(c)
	var at := _seq.find(before) if not before.is_empty() else _seq.size()
	for k in moving.size():
		_seq.insert(at + k, moving[k])
	if not _seq.is_empty():
		_seq[0].tr = TR_CUT
	_seq_changed()
	var now := []
	for c in moving:
		now.append(_seq.find(c))
	_select_segs(now)
	_seek_prog(_seq_starts[now.min()])
	_toast_show("%d clips moved" % moving.size())


func _delete_segs(indices: Array) -> void:
	if indices.size() >= _seq.size():
		_toast_show("Keep at least one clip · that's all of them")
		return
	_push_undo()
	var p := _seq_starts[indices.min()]
	var gone := []
	for i: int in indices:
		gone.append(_seq[i])
	for c in gone:
		_seq.erase(c)
	_seq[0].tr = TR_CUT
	_select("", -1)
	_seq_changed()
	_seek_prog(minf(p, _seq_total))
	_toast_show("%d clips deleted · Ctrl+Z brings them back" % gone.size())

func _move_seg(i: int, to: int) -> void:
	_push_undo()
	var c: Dictionary = _seq.pop_at(i)
	_seq.insert(clampi(to, 0, _seq.size()), c)
	if not _seq.is_empty():
		_seq[0].tr = TR_CUT
	_seq_changed()
	var at := _seq.find(c)
	_select("seg", at)
	_seek_prog(_seq_starts[at])
	_toast_show("Clip moved")


## Dragging a clip's end: dp is how far from where the drag started (one undo step per drag).
func _trim_seg(i: int, side: int, dp: float) -> void:
	if not _drag_undo:
		_push_undo()
		_drag_undo = true
		_drag_orig = _seq[i].duplicate()
	var c: Dictionary = _seq[i]
	var a := float(_drag_orig.a)
	var b := float(_drag_orig.b)
	if side < 0:
		c.a = clampf(a + dp, 0.0, b - MIN_SEG)
	else:
		c.b = clampf(b + dp, a + MIN_SEG, _total)
	_recalc_seq()
	_seg = i
	_seek(float(c.a) if side < 0 else float(c.b) - 0.001, true)
	_refresh_bar()


func _cam_block_clicked(cut: int, _p: float, at: Vector2) -> void:
	_popup_pos = at
	if cut <= -2:
		_pick_clip_camera(-2 - cut, null)
		return
	var cur := int(_cuts[cut].cam) if cut >= 0 else _camera_i
	_popup_list(CAMERAS, cur, null, func(i: int) -> void:
		_push_undo()
		if cut >= 0:
			_cuts[cut].cam = i
		else:
			_camera_i = i
		_cam_continuous = false
		_refresh_bar()
		_toast_show("Camera · %s" % CAMERAS[i]))


## Pick the camera for one clip (from its first block on the camera track or the clip's settings).
## "Follow cuts" gives it back to the cuts and the base camera.
func _pick_clip_camera(i: int, anchor: Control) -> void:
	if i < 0 or i >= _seq.size():
		return
	var c: Dictionary = _seq[i]
	var items: Array = CAMERAS.duplicate()
	items.append("Follow cuts")
	var cur := int(c.get("cam", -1))
	_popup_list(items, cur if cur >= 0 else items.size() - 1, anchor, func(k: int) -> void:
		_push_undo()
		if k >= CAMERAS.size():
			c.erase("cam")
		else:
			c.cam = k
		_cam_continuous = false
		_refresh_bar()
		_toast_show("Clip %d · %s" % [i + 1, items[k]]))


## The runs of this replay (and saved clips) as buttons that add them to the end of the video.
func _fill_bin() -> void:
	for c in _bin_row.get_children():
		c.queue_free()
	var l := _label("ADD TO THE END", 11, DIM)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bin_row.add_child(l)
	for r in _view_runs.size():
		var run := r
		_tool_button("Run %d · %s" % [_view_runs[r].number, _clock(_view_runs[r].length())],
			"Adds the whole run as a clip at the end of the video (trim it after)", func() -> void: _add_run(run), "", _bin_row)
	_tool_button("Saved clip…", "Adds a saved replay of this map at the end of the video", _saved_popup, "", _bin_row)


func _saved_popup() -> void:
	var paths: Array = []
	var names: Array = []
	for path: String in list_saved().slice(0, 30):
		var h := read_header(path)
		if h.is_empty():
			continue
		var same := String(h.map) == map_name or map_name == "" or String(h.map) == ""
		paths.append(path if same else "")
		names.append("%s  ·  %s%s" % [h.title, _clock(float(h.length)), "" if same else "  (ride %s to use it)" % h.map])
	if names.is_empty():
		_toast_show("No saved clips yet · Menu > Save clip")
		return
	_popup_pos = get_viewport().get_mouse_position()
	_popup_list(names, -1, null, func(i: int) -> void:
		if String(paths[i]) == "":
			_toast_show("That clip is from another map")
		else:
			_append_saved(String(paths[i])))


## Puts a saved clip's footage after this replay's runs and its clips at the end of the video,
## with its cuts, slow motion, keyframes and titles.
func _append_saved(path: String) -> void:
	var data := _read_file(path)
	if data.is_empty():
		_toast_show("Couldn't read that clip")
		return
	_push_undo()
	var base := _total + STEP
	var prog_end := _seq_total
	var runs: Array = data["runs"]
	var flen := 0.0
	for run: Run in runs:
		_view_runs.append(run)
		flen += run.length() + STEP
	_starts.clear()
	_total = 0.0
	for run in _view_runs:
		_starts.append(_total)
		_total += run.length() + STEP
	_total = maxf(_total - STEP, STEP)
	var fcuts: Array = data.get("cuts", [])
	if not _cuts.is_empty() or not fcuts.is_empty():
		_cuts.append({"t": base, "cam": int(data.get("camera", 0))})
	for c: Dictionary in fcuts:
		_cuts.append({"t": float(c.t) + base, "cam": c.cam})
	_cuts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	for r: Vector3 in _slow_from_file(data):
		_slow.append(r + Vector3(base, base, 0.0))
	for k: Dictionary in data.get("keys", []):
		var c := k.duplicate()
		c.t = float(k.t) + base
		_keys.append(c)
	_keys.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	var fseq: Array = (data["seq"] as Array).duplicate(true) if data.has("seq") else [_new_seg(0.0, flen - STEP)]
	for c: Dictionary in fseq:
		c.a = float(c.a) + base
		c.b = float(c.b) + base
		_seq.append(c)
	for t: Dictionary in data.get("titles", []):
		var c := t.duplicate()
		c.t = float(t.t) + prog_end
		_titles.append(c)
	_shots.setup(_view_runs, _starts, terrain)
	_seq_changed()
	_fill_bin()
	_seek_prog(prog_end)
	_toast_show("Added %s" % String(data.get("title", "the clip")))


## The row under the timeline: what you can do now, and the selected clip's or title's settings.
func _sync_inspector() -> void:
	if _inspector == null or not _editing:
		return
	var sig := "%s %d %d" % [_sel_kind, _sel_i, _seq.size()]
	if _sel_kind == "seg" and _sel_i >= 0 and _sel_i < _seq.size():
		sig += " %d %.2f %d" % [int(_seq[_sel_i].tr), float(_seq[_sel_i].td), int(_seq[_sel_i].get("cam", -1))]
	elif _sel_kind == "title" and _sel_i >= 0 and _sel_i < _titles.size():
		sig += " %d %.1f" % [int(_titles[_sel_i].style), float(_titles[_sel_i].d)]
	elif _sel_kind == "key" and _sel_i >= 0 and _sel_i < _keys.size():
		sig += " %d %.2f %d %d" % [int(_keys[_sel_i].mode), float(_keys[_sel_i].t), _keys.size(), int(_keys[_sel_i].get("into", 0))]
	elif _sel_kind == "segs":
		sig += " %s" % str(_sel_segs)
		for i: int in _sel_segs:
			if i < _seq.size():
				sig += " %d %d" % [int(_seq[i].tr), int(_seq[i].get("cam", -1))]
	if sig == _insp_sig:
		return
	_insp_sig = sig
	for c in _inspector.get_children():
		_inspector.remove_child(c)
		c.queue_free()
	_tool_button("Split", "Splits the clip at the playhead", _split_here, "E", _inspector)
	_tool_button("In", "The start of the part to keep", _mark_in, "[", _inspector)
	_tool_button("Out", "The end of the part to keep", _mark_out, "]", _inspector)
	_tool_button("Keep marked", "Keeps only the part between the marks; the rest is cut out", _keep_selection, "Enter", _inspector)
	_tool_button("+ Title", "Adds a title at the playhead", _add_title, "Shift T", _inspector)
	var gap := Control.new()
	gap.custom_minimum_size.x = 14
	_inspector.add_child(gap)
	if _sel_kind == "key" and _sel_i >= 0 and _sel_i < _keys.size():
		var ki := _sel_i
		var k: Dictionary = _keys[ki]
		var l := _label("KEYFRAME %d OF %d  ·  %s" % [ki + 1, _keys.size(), _clock_tenths(float(k.t))], 11, ORANGE)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_inspector.add_child(l)
		var mb := _tool_button("Type: %s" % ReplayShots.KEY_NAMES[int(k.mode)],
			"Fixed: the camera stays put. Track rider: stays put and turns to follow. Follow rider: rides along with them",
			Callable(), "", _inspector)
		mb.pressed.connect(func() -> void:
			_popup_list(ReplayShots.KEY_NAMES, int(k.mode), mb, func(m: int) -> void: _set_key_mode(ki, m)))
		var ib := _tool_button("Into: %s" % ReplayShots.INTO_NAMES[int(k.get("into", 0))],
			"How the camera gets here from the keyframe before: Smooth curves through the keys, Linear goes straight at a steady speed, Instant holds the one before and cuts (teleports) here",
			Callable(), "", _inspector)
		ib.pressed.connect(func() -> void:
			_popup_list(ReplayShots.INTO_NAMES, int(k.get("into", 0)), ib, func(m: int) -> void: _set_key_into(ki, m)))
		_tool_button("Update to this view", "Moves this keyframe's camera to what the camera shows now (fly there first: Tab, or the sticks)",
			func() -> void: _update_key(ki), "", _inspector)
		_tool_button("‹ Key", "The keyframe before", func() -> void: _goto_key(-1), "", _inspector)
		_tool_button("Key ›", "The keyframe after", func() -> void: _goto_key(1), "", _inspector)
		_tool_button("Delete key", "Removes this keyframe (Ctrl+Z brings it back)", func() -> void: _delete_key(ki), "Del", _inspector)
	elif _sel_kind == "seg" and _sel_i >= 0 and _sel_i < _seq.size():
		var i := _sel_i
		var c: Dictionary = _seq[i]
		var l := _label("CLIP %d OF %d" % [i + 1, _seq.size()], 11, ORANGE)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_inspector.add_child(l)
		if i > 0:
			var tb := _tool_button("In: %s" % TRANSITIONS[int(c.tr)], "How this clip starts after the one before it", Callable(), "", _inspector)
			tb.pressed.connect(func() -> void:
				_popup_list(TRANSITIONS, int(c.tr), tb, func(k: int) -> void:
					_push_undo()
					c.tr = k
					_refresh_bar()))
			if int(c.tr) != TR_CUT:
				_tool_button("%s s" % str(snappedf(float(c.td), 0.01)), "How long the transition takes (click for the next length)", func() -> void:
					_push_undo()
					var k := TR_LENGTHS.find(float(c.td))
					c.td = TR_LENGTHS[(k + 1) % TR_LENGTHS.size()]
					_refresh_bar(), "", _inspector)
		var cb := _tool_button("Camera: %s" % (CAMERAS[int(c.cam)] if int(c.get("cam", -1)) >= 0 else "follow cuts"),
			"The camera this clip starts on (cuts inside the clip still switch)", Callable(), "", _inspector)
		cb.pressed.connect(func() -> void: _pick_clip_camera(i, cb))
		_tool_button("Delete clip", "Takes this clip out of the video (Ctrl+Z brings it back)", func() -> void: _delete_seg(i), "Del", _inspector)
	elif _sel_kind == "segs":
		var picked := _sel_segs.duplicate()
		var l := _label("%d CLIPS" % picked.size(), 11, ORANGE)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_inspector.add_child(l)
		var joins := picked.filter(func(i: int) -> bool: return i > 0)
		if not joins.is_empty():
			var tr0 := int(_seq[joins[0]].tr)
			var same_tr := joins.all(func(i: int) -> bool: return int(_seq[i].tr) == tr0)
			var tb := _tool_button("In: %s" % (TRANSITIONS[tr0] if same_tr else "mixed"),
				"How each of these clips starts after the one before it", Callable(), "", _inspector)
			tb.pressed.connect(func() -> void:
				_popup_list(TRANSITIONS, tr0 if same_tr else -1, tb, func(k: int) -> void:
					_push_undo()
					for i: int in joins:
						_seq[i].tr = k
					_refresh_bar()))
		var cam0 := int(_seq[picked[0]].get("cam", -1))
		var same_cam := picked.all(func(i: int) -> bool: return int(_seq[i].get("cam", -1)) == cam0)
		var cam_text: String = "mixed" if not same_cam else (CAMERAS[cam0] if cam0 >= 0 else "follow cuts")
		var cb := _tool_button("Camera: %s" % cam_text, "The camera these clips start on (cuts inside them still switch)", Callable(), "", _inspector)
		cb.pressed.connect(func() -> void:
			var items: Array = CAMERAS.duplicate()
			items.append("Follow cuts")
			_popup_list(items, (cam0 if cam0 >= 0 else items.size() - 1) if same_cam else -1, cb, func(k: int) -> void:
				_push_undo()
				for i: int in picked:
					if k >= CAMERAS.size():
						_seq[i].erase("cam")
					else:
						_seq[i].cam = k
				_cam_continuous = false
				_refresh_bar()
				_toast_show("Camera · %s · %d clips" % [items[k], picked.size()])))
		_tool_button("Delete %d clips" % picked.size(), "Takes these clips out of the video (Ctrl+Z brings them back)",
			func() -> void: _delete_segs(picked), "Del", _inspector)
		_tool_button("Select none", "Clears the selection (Esc)", func() -> void: _select("", -1), "", _inspector)
	elif _sel_kind == "title" and _sel_i >= 0 and _sel_i < _titles.size():
		var t: Dictionary = _titles[_sel_i]
		var l := _label("TITLE", 11, ORANGE)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_inspector.add_child(l)
		var edit := LineEdit.new()
		edit.text = String(t.text)
		edit.custom_minimum_size = Vector2(260, 28)
		edit.add_theme_font_size_override("font_size", 15)
		edit.focus_entered.connect(_push_undo)
		edit.text_changed.connect(func(x: String) -> void:
			t.text = x
			_refresh_bar())
		edit.text_submitted.connect(func(_x: String) -> void: edit.release_focus())
		_inspector.add_child(edit)
		_tool_button(TITLE_STYLES[int(t.style)], "The title's style (click for the next)", func() -> void:
			_push_undo()
			t.style = (int(t.style) + 1) % TITLE_STYLES.size()
			_refresh_bar(), "", _inspector)
		_tool_button("Shows %.1f s" % float(t.d), "How long it's on screen (or drag its right end)", func() -> void:
			_push_undo()
			var lengths := [1.5, 2.0, 3.0, 4.0, 6.0]
			var k := lengths.find(snappedf(float(t.d), 0.5))
			t.d = lengths[(k + 1) % lengths.size()]
			_refresh_bar(), "", _inspector)
		var ti := _sel_i
		_tool_button("Delete title", "Removes this title", func() -> void:
			_push_undo()
			_titles.remove_at(ti)
			_select("", -1)
			_refresh_bar(), "Del", _inspector)
	else:
		var l := _label("Click a clip or title to change it  ·  drag a box (or Shift+drag) to select several, Ctrl+A all  ·  drag clips to move them, their ends to trim them  ·  right-click slow-mo for its speed", 12, DIM)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_inspector.add_child(l)


static func _clock_tenths(seconds: float) -> String:
	return "%d:%04.1f" % [int(seconds) / 60, fmod(seconds, 60.0)]


# ================================================================== transitions and titles

## What the picture does at the joins: a crossfade from the frame the last clip ended on, a dip to
## black or white, or a whip pan's smear, each over its length around (or into) the join.
func _transition_state() -> Dictionary:
	var out := {"xfade": 0.0, "fade": 0.0, "color": Color.BLACK, "whip": 0.0}
	if _seq.is_empty():
		return out
	var c: Dictionary = _seq[_seg]
	var local := _playhead - float(c.a)
	var tr := int(c.tr)
	var td := maxf(float(c.td), 0.05)
	if _seg > 0 and local < td:
		var k := 1.0 - local / td
		if tr == TR_CROSSFADE and _prev_for == _seg and _prev_tex != null:
			out.xfade = smoothstep(0.0, 1.0, k)
		var half := 1.0 - local / (td * 0.5)
		if half > 0.0:
			if tr == TR_DIP_BLACK or tr == TR_DIP_WHITE:
				out.fade = smoothstep(0.0, 1.0, half)
				out.color = Color.BLACK if tr == TR_DIP_BLACK else Color.WHITE
			elif tr == TR_WHIP:
				out.whip = smoothstep(0.0, 1.0, half)
	if _seg + 1 < _seq.size():
		var nx: Dictionary = _seq[_seg + 1]
		var ntr := int(nx.tr)
		var nhalf := maxf(float(nx.td), 0.05) * 0.5
		var left := float(c.b) - _playhead
		if left < nhalf:
			var k := smoothstep(0.0, 1.0, 1.0 - left / nhalf)
			if ntr == TR_DIP_BLACK or ntr == TR_DIP_WHITE:
				out.fade = maxf(out.fade, k)
				out.color = Color.BLACK if ntr == TR_DIP_BLACK else Color.WHITE
			elif ntr == TR_WHIP:
				out.whip = maxf(out.whip, k)
	return out


## Titles over the picture (in photos and videos too), sized to the picture, fading in and out.
func _update_titles(rect: Rect2) -> void:
	_title_root.position = rect.position
	_title_root.size = rect.size
	var p := _prog()
	var on: Array = _titles.filter(func(t: Dictionary) -> bool: return p >= float(t.t) and p <= float(t.t) + float(t.d))
	while _title_labels.size() < on.size():
		var box := PanelContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l := Label.new()
		l.add_theme_font_override("font", UiStyle.heavy_font())
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
		_title_root.add_child(box)
		_title_labels.append(box)
	var h := rect.size.y
	for i in _title_labels.size():
		var box := _title_labels[i] as PanelContainer
		box.visible = i < on.size()
		if not box.visible:
			continue
		var t: Dictionary = on[i]
		var l := box.get_child(0) as Label
		var style := int(t.style)
		var fade := minf(minf((p - float(t.t)) / 0.35, (float(t.t) + float(t.d) - p) / 0.35), 1.0)
		box.modulate.a = clampf(fade, 0.0, 1.0)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0.0)
		l.text = String(t.text).to_upper() if style == 0 else String(t.text)
		l.add_theme_constant_override("shadow_offset_x", int(maxf(h / 360.0, 1.0)))
		l.add_theme_constant_override("shadow_offset_y", int(maxf(h / 360.0, 1.0)))
		l.add_theme_color_override("font_color", Color("#f4ede2"))
		match style:
			0:
				l.add_theme_font_size_override("font_size", int(h * 0.11))
			1:
				l.add_theme_font_size_override("font_size", int(h * 0.05))
				sb.bg_color = Color(0.07, 0.055, 0.042, 0.78)
				sb.border_width_left = int(maxf(h * 0.008, 3.0))
				sb.border_color = ORANGE
				sb.content_margin_left = h * 0.025
				sb.content_margin_right = h * 0.025
				sb.content_margin_top = h * 0.008
				sb.content_margin_bottom = h * 0.008
			_:
				l.add_theme_font_size_override("font_size", int(h * 0.042))
				l.add_theme_font_override("font", UiStyle.bold_font())
				sb.bg_color = Color(0, 0, 0, 0.5)
				sb.content_margin_left = h * 0.02
				sb.content_margin_right = h * 0.02
				sb.content_margin_top = h * 0.005
				sb.content_margin_bottom = h * 0.005
		if style != 2:
			l.add_theme_font_override("font", UiStyle.heavy_font())
		box.add_theme_stylebox_override("panel", sb)
		box.reset_size()
		var sz := box.get_combined_minimum_size()
		if sz.x > rect.size.x * 0.9:
			# too wide for the picture (a phone frame, a long title): smaller text
			var fs := l.get_theme_font_size("font_size")
			l.add_theme_font_size_override("font_size", maxi(int(fs * rect.size.x * 0.9 / sz.x), 8))
			box.reset_size()
			sz = box.get_combined_minimum_size()
		match style:
			0:
				box.position = Vector2((rect.size.x - sz.x) * 0.5, (rect.size.y - sz.y) * 0.5)
			1:
				box.position = Vector2(rect.size.x * 0.06, rect.size.y * 0.78 - sz.y)
			_:
				box.position = Vector2((rect.size.x - sz.x) * 0.5, rect.size.y * 0.9 - sz.y)

# ================================================================== keyframes, jumps, auto edit

## A keyframe from what the camera shows now. Track keys stay where they are and turn to follow
## the rider; follow keys ride along with them; fixed keys don't move at all.
func _add_key() -> void:
	var mode := _key_mode
	if _key_fly:
		for k: Dictionary in _keys:
			if absf(k.t - _playhead) <= 0.05:
				mode = int(k.mode)         # flown off a keyframe and saved back: it keeps its type
	var key := _shots.make_key(_playhead, mode, _camera.global_transform, _camera.fov, _shots.steady_subject(_playhead))
	_push_undo()
	var replaced := _keys.any(func(k: Dictionary) -> bool: return absf(k.t - _playhead) <= 0.05)
	for k: Dictionary in _keys:
		if absf(k.t - _playhead) <= 0.05 and k.has("into"):
			key["into"] = k.into
	_keys = _keys.filter(func(k: Dictionary) -> bool: return absf(k.t - _playhead) > 0.05)
	_keys.append(key)
	_keys.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	var hint := "" if _camera_i == CAM_KEYS else " · camera “Keyframes” plays the move"
	_toast_show("Keyframe %d %s· %s%s" % [_keys.find(key) + 1, "updated " if replaced else "", ReplayShots.KEY_NAMES[mode], hint])
	_key_fly_end()
	_refresh_bar()


# ------------------------------------------------------------------ editing keyframes

func _over_tracks(at: Vector2) -> bool:
	for c: Control in [_timeline, _bar]:
		if c and c.is_visible_in_tree() and c.get_global_rect().has_point(at):
			return true
	return false


var _key_undo := false


## A keyframe dragged along the timeline (video time p): it moves in time, between its neighbours
## (keyframes stay in order, so the camera's path between them doesn't tangle).
func _key_dragged(i: int, p: float) -> void:
	if i < 0 or i >= _keys.size() or _seq.is_empty():
		return
	if not _key_undo:
		_push_undo()
		_key_undo = true
	var si := _seg_at(p)
	var t := float(_seq[si].a) + clampf(p, 0.0, _seq_total) - _seq_starts[si]
	var lo := float(_keys[i - 1].t) + 0.05 if i > 0 else 0.0
	var hi := float(_keys[i + 1].t) - 0.05 if i + 1 < _keys.size() else _total
	_keys[i].t = clampf(t, lo, maxf(lo, hi))
	_select("key", i)
	for q: float in _to_prog(float(_keys[i].t)):
		_seek_prog(q, true)                      # show the frame the keyframe now sits on
		break
	_refresh_bar()


func _key_drag_finished() -> void:
	_key_undo = false
	if _sel_kind == "key" and _sel_i >= 0 and _sel_i < _keys.size():
		_toast_show("Keyframe %d moved to %s" % [_sel_i + 1, _clock_tenths(float(_keys[_sel_i].t))])


## Right-click on a keyframe: its type, re-shoot it from the current view, or delete it.
func _key_menu(i: int, at: Vector2) -> void:
	if i < 0 or i >= _keys.size():
		return
	_select("key", i)
	_refresh_bar()
	var pm := PopupMenu.new()
	pm.add_theme_font_override("font", UiStyle.bold_font())
	pm.add_theme_font_size_override("font_size", 16)
	pm.add_separator("Keyframe %d" % (i + 1))
	for m in ReplayShots.KEY_NAMES.size():
		pm.add_radio_check_item(ReplayShots.KEY_NAMES[m], m)
		pm.set_item_checked(pm.get_item_index(m), m == int(_keys[i].mode))
	pm.add_separator("Getting here")
	for m in ReplayShots.INTO_NAMES.size():
		pm.add_radio_check_item(ReplayShots.INTO_NAMES[m], 20 + m)
		pm.set_item_checked(pm.get_item_index(20 + m), m == int(_keys[i].get("into", 0)))
	pm.add_separator()
	pm.add_item("Go to it", 10)
	pm.add_item("Update to this view", 11)
	pm.add_item("Delete", 12)
	pm.id_pressed.connect(func(id: int) -> void:
		if id >= 20:
			_set_key_into(i, id - 20)
		elif id < 10:
			_set_key_mode(i, id)
		elif id == 10:
			_go_to_key(i)
		elif id == 11:
			_update_key(i)
		elif id == 12:
			_delete_key(i))
	pm.popup_hide.connect(pm.queue_free)
	_overlay.add_child(pm)
	pm.reset_size()
	pm.popup(Rect2i(Vector2i(at) + Vector2i(4, -pm.size.y - 4), Vector2i.ZERO))


## Right-click on slow motion: how slow it is, or delete it.
func _slow_menu(i: int, at: Vector2) -> void:
	if i < 0 or i >= _slow.size():
		return
	var now: float = _slow[i].z
	var pm := PopupMenu.new()
	pm.add_theme_font_override("font", UiStyle.bold_font())
	pm.add_theme_font_size_override("font_size", 16)
	pm.add_separator("Slow motion speed")
	for k in SLOW_RATES.size():
		pm.add_radio_check_item("x%s" % _rate_text(SLOW_RATES[k]), k)
		pm.set_item_checked(pm.get_item_index(k), is_equal_approx(SLOW_RATES[k], now))
	pm.add_separator()
	pm.add_item("Go to it", 100)
	pm.add_item("Delete", 101)
	pm.id_pressed.connect(func(id: int) -> void:
		if i >= _slow.size():
			return
		if id < SLOW_RATES.size():
			_set_slow_speed(i, SLOW_RATES[id])
		elif id == 100:
			var ps := _to_prog(_slow[i].x)
			if not ps.is_empty():
				_seek_prog(ps[0])
		elif id == 101:
			_push_undo()
			_slow.remove_at(i)
			_toast_show("Slow motion removed")
			_refresh_bar())
	pm.popup_hide.connect(pm.queue_free)
	_overlay.add_child(pm)
	pm.reset_size()
	pm.popup(Rect2i(Vector2i(at) + Vector2i(4, -pm.size.y - 4), Vector2i.ZERO))


func _set_slow_speed(i: int, rate: float) -> void:
	_push_undo()
	_slow[i] = Vector3(_slow[i].x, _slow[i].y, rate)
	_director = true
	_toast_show("Slow motion · x%s" % _rate_text(rate))
	_refresh_bar()


## A keyframe's camera exactly where it is now, as a new type (fixed / track / follow).
func _set_key_mode(i: int, mode: int) -> void:
	if i < 0 or i >= _keys.size() or int(_keys[i].mode) == mode:
		return
	_push_undo()
	var k: Dictionary = _keys[i]
	var t := float(k.t)
	var subject := _shots.steady_subject(t)
	var xf := _shots._key_xf(k, t, subject)
	var nk := _shots.make_key(t, mode, xf, float(k.fov), subject)
	if k.has("into"):
		nk["into"] = k.into
	_keys[i] = nk
	_select("key", i)
	_toast_show("Keyframe %d · %s" % [i + 1, ReplayShots.KEY_NAMES[mode]])
	_refresh_bar()


## Re-shoot a keyframe: its camera becomes what's on screen now (its time stays the same).
func _update_key(i: int) -> void:
	if i < 0 or i >= _keys.size():
		return
	_push_undo()
	var k: Dictionary = _keys[i]
	var t := float(k.t)
	var nk := _shots.make_key(t, int(k.mode), _camera.global_transform, _camera.fov, _shots.steady_subject(t))
	if k.has("into"):
		nk["into"] = k.into
	_keys[i] = nk
	_select("key", i)
	_key_fly_end()
	_toast_show("Keyframe %d updated to this view" % (i + 1))
	_refresh_bar()


## How the camera gets to keyframe i from the one before: smooth, linear or instant (a cut).
func _set_key_into(i: int, v: int) -> void:
	if i < 0 or i >= _keys.size() or int(_keys[i].get("into", 0)) == v:
		return
	_push_undo()
	_keys[i]["into"] = v
	_select("key", i)
	_toast_show("Keyframe %d · %s%s" % [i + 1, ReplayShots.INTO_NAMES[v],
		" (cuts here from the keyframe before)" if v == ReplayShots.Into.INSTANT else ""])
	_refresh_bar()


## A keyframe clicked: to its moment, standing exactly where its camera is. On the Free cam you stand
## there with the Free cam, else the Keyframes camera takes over (where cuts or the clip pick the
## camera: only to look, until the timeline moves; the edit stays as it is).
func _go_to_key(i: int) -> void:
	if i < 0 or i >= _keys.size():
		return
	_key_fly_end()
	_set_playing(false)
	_select("key", i)
	var at := _to_prog(float(_keys[i].t))
	if at.is_empty():
		_toast_show("Keyframe %d is in a part that's cut out" % (i + 1))
		return
	_peek_t = -1.0
	_seek_prog(at[0])
	if _camera_at(_playhead) == CAM_FREE:
		_fly_to_key(i)
	else:
		if _camera_at(_playhead) != CAM_KEYS and (not _director or _cuts.is_empty()):
			_set_camera(CAM_KEYS)
		if _camera_at(_playhead) != CAM_KEYS:
			_peek_t = _playhead
		_toast_show("At keyframe %d · %s" % [i + 1, "fly to adjust, X saves it" if Input.get_connected_joypads().size() > 0
			else "Tab to fly and adjust, F saves it"])
	_apply_frame(0.0)
	_refresh_bar()


## Free cam: stand exactly where keyframe i's camera is, at its moment (to adjust it, then
## "Update to this view").
func _fly_to_key(i: int) -> void:
	var k: Dictionary = _keys[i]
	var t := float(k.t)
	_set_playing(false)
	for q: float in _to_prog(t):
		_seek_prog(q)
		break
	_free_xf = _shots._key_xf(k, t, _shots.steady_subject(t))
	if not _lens_is_focal():
		_free_fov = float(k.fov)
	_toast_show("At keyframe %d · fly to adjust, then Update to this view" % (i + 1))


func _delete_key(i: int) -> void:
	if i < 0 or i >= _keys.size():
		return
	_push_undo()
	_keys.remove_at(i)
	_select("", -1)
	_toast_show("Keyframe deleted")
	_refresh_bar()


## Delete / Backspace: takes away the edit under the playhead: a keyframe or camera cut close
## by, else the removed section or slow motion it sits in (a removed section comes back).
func _delete_here() -> void:
	if _sel_kind == "key" and _sel_i >= 0 and _sel_i < _keys.size():
		_delete_key(_sel_i)
		return
	if _editing and _sel_kind == "seg" and _sel_i >= 0:
		_delete_seg(_sel_i)
		return
	if _editing and _sel_kind == "segs":
		_delete_segs(_sel_segs.duplicate())
		return
	if _editing and _sel_kind == "title" and _sel_i >= 0:
		_push_undo()
		_titles.remove_at(_sel_i)
		_select("", -1)
		_toast_show("Title deleted")
		_refresh_bar()
		return
	if _remove_start >= 0.0 or _slow_start >= 0.0:
		# a section that was started and not finished: drop it
		_toast_show("Removal cancelled" if _remove_start >= 0.0 else "Slow motion cancelled")
		_remove_start = -1.0
		_slow_start = -1.0
		_refresh_bar()
		return
	var near := func(list: Array) -> int:
		var best := -1
		for i in list.size():
			var d := absf(float(list[i].t) - _playhead)
			if d < 0.35 and (best < 0 or d < absf(float(list[best].t) - _playhead)):
				best = i
		return best
	var k: int = near.call(_keys)
	if k >= 0:
		_push_undo()
		_keys.remove_at(k)
		_toast_show("Keyframe removed")
		_refresh_bar()
		return
	var cut: int = near.call(_cuts)
	if cut >= 0:
		_push_undo()
		_cuts.remove_at(cut)
		_toast_show("Camera cut removed")
		_refresh_bar()
		return
	for i in _slow.size():
		var r: Vector3 = _slow[i]
		if _playhead >= r.x - 0.05 and _playhead <= r.y + 0.05:
			_push_undo()
			_slow.remove_at(i)
			_toast_show("Slow motion removed")
			_refresh_bar()
			return
	_toast_show("Nothing to delete here · park the playhead on a keyframe, cut or slow motion")


## R: start a section to take out, R again ends it: that part of the video is cut out and the
## clips either side join up (Ctrl+Z brings it back).
func _mark_remove() -> void:
	if _remove_start < 0.0:
		_remove_start = _prog()
		_toast_show("Cutting out from here · play or scrub to the end, then R again (Delete cancels)")
	else:
		var p := _prog()
		var r := Vector2(minf(_remove_start, p), maxf(_remove_start, p))
		_remove_start = -1.0
		if r.y - r.x < 0.05:
			_toast_show("Section too short")
		else:
			_push_undo()
			if _cut_prog(r.x, r.y):
				_seq_changed()
				_seek_prog(r.x)
				_toast_show("Cut out %.1f s · Ctrl+Z brings it back" % (r.y - r.x))
			else:
				_undo.pop_back()
				_toast_show("That's the whole video · keep at least a bit")
	_refresh_bar()
	_sync_tools()


## [ and ]: the in and out marks of a selection (Enter keeps only that part).
func _mark_in() -> void:
	_marks = Vector2(_prog(), _marks.y if _marks.y > _prog() else -1.0)
	_toast_show("In mark · ] at the end, then Enter keeps only that part")
	_refresh_bar()


func _mark_out() -> void:
	var p := _prog()
	_marks = Vector2(_marks.x if _marks.x >= 0.0 and _marks.x < p else 0.0, p)
	_toast_show("Out mark · Enter keeps %s, the rest is cut out" % _clock(_marks.y - _marks.x))
	_refresh_bar()


## Enter: the marked part becomes the whole video (the rest is cut out).
func _keep_selection() -> void:
	if _marks.x < 0.0:
		_toast_show("Mark the part to keep first: [ at its start, ] at its end")
		return
	var r := Vector2(_marks.x, _marks.y if _marks.y >= 0.0 else _prog())
	r = Vector2(minf(r.x, r.y), maxf(r.x, r.y))
	if r.y - r.x < MIN_SEG:
		_toast_show("The marked part is too short")
		return
	_push_undo()
	_keep_prog(r.x, r.y)
	_marks = Vector2(-1, -1)
	_seq_changed()
	_seek_prog(0.0)
	_toast_show("Kept %s · the rest is cut out (Ctrl+Z brings it back)" % _clock(r.y - r.x))


## E: splits the clip at the playhead.
func _split_here() -> void:
	var p := _prog()
	_push_undo()
	var n := _seq.size()
	_split_prog(p)
	if _seq.size() == n:
		_undo.pop_back()
		_toast_show("Too close to the end of a clip to split")
		return
	_seq_changed()
	_seek_prog(p)
	_select("seg", _seg_at(p))
	_toast_show("Split · %d clips" % _seq.size())


func _delete_seg(i: int) -> void:
	if _seq.size() <= 1:
		_toast_show("That's the only clip")
		return
	_push_undo()
	var p := _seq_starts[i]
	_seq.remove_at(i)
	if i < _seq.size() and i == 0:
		_seq[0].tr = TR_CUT
	_select("", -1)
	_seq_changed()
	_seek_prog(minf(p, _seq_total))
	_toast_show("Clip deleted · Ctrl+Z brings it back")


## Adds run r (all of it) to the end of the video.
func _add_run(r: int) -> void:
	_push_undo()
	_seq.append(_new_seg(_starts[r], _starts[r] + _view_runs[r].length()))
	_seq_changed()
	_select("seg", _seq.size() - 1)
	_seek_prog(_seq_starts[-1])
	_toast_show("Run %d added at the end" % _view_runs[r].number)


func _add_title() -> void:
	_push_undo()
	var style := 0 if _titles.is_empty() else 2
	var text := (map_name if map_name != "" else "Loam").to_upper() if style == 0 else "Caption"
	_titles.append({"t": _prog(), "d": 3.0, "text": text, "style": style})
	_seq_changed()
	for i in _titles.size():
		if is_equal_approx(float(_titles[i].t), _prog()):
			_select("title", i)
	if not _editing:
		_toggle_editor()
	_toast_show("Title added · type its text in the editor below")


func _push_undo() -> void:
	_undo.append({"cuts": _cuts.duplicate(true), "slow": _slow.duplicate(), "keys": _keys.duplicate(true),
		"seq": _seq.duplicate(true), "titles": _titles.duplicate(true)})
	if _undo.size() > 60:
		_undo.pop_front()


func _undo_edit() -> void:
	if _undo.is_empty():
		_toast_show("Nothing to undo")
		return
	_key_fly_end()
	var u: Dictionary = _undo.pop_back()
	_cuts = u.cuts
	_slow = u.slow
	_keys = u.keys
	_seq = u.seq
	_titles = u.titles
	_select("", -1)
	var p := _prog()
	_seq_changed()
	_seek_prog(minf(p, _seq_total))
	_toast_show("Undone")


func _set_look(i: int) -> void:
	_look_i = i
	_toast_show("Look · %s" % LOOKS[i])
	_sync_tools()


func _set_lens(i: int, keep_fx := false) -> void:
	_lens_i = i
	if not keep_fx:
		_fx = _lens_preset(i)
	_toast_show("Lens · %s" % ("each camera's own" if i == 0 else LENSES[i]))
	_sync_tools()


## Playhead to the next / previous keyframe (to check or re-shoot it).
func _goto_key(d: int) -> void:
	var pick := -1
	for i in _keys.size():
		var kt: float = _keys[i].t
		if (d > 0 and kt > _playhead + 0.02) or (d < 0 and kt < _playhead - 0.02):
			if pick < 0 or (d > 0 and kt < float(_keys[pick].t)) or (d < 0 and kt > float(_keys[pick].t)):
				pick = i
	if pick < 0:
		_toast_show("No more keyframes that way")
		return
	_set_playing(false)
	_seek(float(_keys[pick].t), true)
	_toast_show("Keyframe %d of %d · line it up and F to update it" % [pick + 1, _keys.size()])


func _cycle_key_mode() -> void:
	_key_mode = (_key_mode + 1) % ReplayShots.KEY_NAMES.size()
	_toast_show("New keyframes: %s" % ReplayShots.KEY_NAMES[_key_mode])


## Hops to the next / previous jump or crash, a second before it.
func _jump_event(d: int) -> void:
	# the jumps and crashes in the video, in video order
	var list: Array = []
	for e: Dictionary in _shots.events:
		for p: float in _to_prog(float(e.t0)):
			list.append([p, e])
	list.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	if list.is_empty():
		_toast_show("No jumps in this video")
		return
	var now := _prog()
	var pick := -1
	if d > 0:
		for i in list.size():
			if float(list[i][0]) - 1.0 > now + 0.05:
				pick = i
				break
	else:
		for i in range(list.size() - 1, -1, -1):
			if float(list[i][0]) - 1.0 < now - 0.4:
				pick = i
				break
	if pick < 0:
		_toast_show("That's the %s one" % ("last" if d > 0 else "first"))
		return
	_seek_prog(maxf(float(list[pick][0]) - 1.0, 0.0))
	_set_playing(true)
	_toast_show(_event_title(list[pick][1]))


func _event_title(e: Dictionary) -> String:
	if e.kind == "crash":
		return "Crash"
	var jumps := _shots.events.filter(func(x: Dictionary) -> bool: return x.kind == "jump")
	return "Jump %d of %d · %.2f s air" % [jumps.find(e) + 1, jumps.size(), e.air]


## Auto edit: camera cuts and slow motion on the jumps, and the video cut down to the best of
## them (2 s before each to 1.5 s after it, in ride order, crossfaded together).
func _auto_edit() -> void:
	var span := Vector2(0.0, _total)
	var edit := _shots.auto_edit(span)
	_push_undo()
	_cuts = edit.cuts
	_slow = _slow_from_file(edit)
	_slow_start = -1.0
	_director = true
	var jumps := _shots.events.filter(func(e: Dictionary) -> bool: return e.kind == "jump")
	var best := jumps.duplicate()
	best.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.air * (1.0 + a.height) > b.air * (1.0 + b.height))
	best = best.slice(0, 6)
	best.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t0 < b.t0)
	if not best.is_empty():
		var seq: Array = []
		for e: Dictionary in best:
			var run := _locate(e.t0).x
			var r := Vector2(maxf(e.t0 - 2.0, _starts[run]), minf(e.t1 + 1.5, _starts[run] + _view_runs[run].length()))
			if not seq.is_empty() and r.x <= float(seq[-1].b) + 0.5 and _locate(float(seq[-1].a)).x == run:
				seq[-1].b = maxf(float(seq[-1].b), r.y)
			else:
				seq.append(_new_seg(r.x, r.y, TR_CUT if seq.is_empty() else TR_CROSSFADE, 0.5))
		_seq = seq
	_seq_changed()
	_menu.hide()
	_seek_prog(0.0)
	_set_playing(true)
	_toast_show("Auto edit · %d jumps · %d clips · %d cuts" % [best.size(), _seq.size(), _cuts.size()])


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
	if _fx_panel.visible and not _pilot and _is(event, KEY_ESCAPE, JOY_BUTTON_B):
		_toggle_fx_panel()
		get_viewport().set_input_as_handled()
		return
	# typing a title: the keys go to the text box (Esc / Enter finish)
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit:
		if _is(event, KEY_ESCAPE, JOY_BUTTON_B):
			focus.release_focus()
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
	# free / walk camera: Tab flies it (Tab or Esc gives the mouse back); holding the right mouse
	# button does the same until it's let go. Tab on another camera starts a free cam from it.
	var steerable := _camera_at(_playhead) in [CAM_FREE, CAM_WALK, CAM_KEYS]
	if _is(event, KEY_TAB, JOY_BUTTON_INVALID):
		if _pilot:
			_set_pilot(false)
		else:
			if not steerable:
				_set_camera(CAM_FREE)
			_set_pilot(true)
		get_viewport().set_input_as_handled()
		return
	if _pilot and _is(event, KEY_ESCAPE, JOY_BUTTON_INVALID):
		_set_pilot(false)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and not _pilot \
			and _over_tracks(event.position):
		return                                   # a right-click on the timeline: its keyframe menu
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed and steerable and not _pilot:
			_set_pilot(true, true)
		elif not event.pressed and _pilot_hold:
			_set_pilot(false)
		get_viewport().set_input_as_handled()
		return
	if _pilot:
		if event is InputEventMouseMotion:
			var fine := Input.is_physical_key_pressed(KEY_CTRL) or Input.is_physical_key_pressed(KEY_ALT)
			_turn_free(event.relative * (0.0012 if fine else 0.0035))
		elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
			if _lens_is_focal():
				_set_lens(clampi(_lens_i + (1 if up else -1), LENS_FOCAL_FIRST, LENS_FOCAL_LAST), true)
			else:
				_free_fov = clampf(_free_fov * (0.92 if up else 1.087), 6.0, 100.0)
		if event is InputEventKey and event.physical_keycode in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E, KEY_SHIFT, KEY_CTRL, KEY_ALT]:
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and event.physical_keycode == KEY_Z:
		_undo_edit()
		get_viewport().set_input_as_handled()
		return
	if _editing and event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed \
			and event.physical_keycode == KEY_A and not (get_viewport().gui_get_focus_owner() is LineEdit):
		_select_segs(range(_seq.size()))             # Ctrl + A: every clip
		get_viewport().set_input_as_handled()
		return
	var handled := true
	# controller: Start / Options plays, View opens the menu, D-pad left / right moves along the
	# timeline (held), bumpers move the free cam up (RB) / down (LB) or step the camera, X keyframe
	if event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
		if event.pressed:
			_set_playing(false)
			_scrub = -1.0 if event.button_index == JOY_BUTTON_DPAD_LEFT else 1.0
		else:
			_scrub = 0.0
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		var tapped: bool = not event.pressed and _bump_ms > 0 and Time.get_ticks_msec() - _bump_ms < BUMP_HOLD
		if event.pressed and _camera_at(_playhead) == CAM_KEYS:
			_bump_ms = Time.get_ticks_msec()        # held: up / down, tapped: the next camera
		else:
			_bump_ms = 0
		if tapped or event.pressed and _camera_at(_playhead) not in [CAM_FREE, CAM_KEYS]:
			_set_camera(wrapi(_camera_i + (1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1), 0, CAMERAS.size()))
		get_viewport().set_input_as_handled()      # on the free cam they're held to fly up / down (_fly_free)
		return
	if _is(event, KEY_ESCAPE, JOY_BUTTON_BACK):
		_open_menu()
	elif _is(event, KEY_SPACE, JOY_BUTTON_A) or _is(event, KEY_K, JOY_BUTTON_START):
		_toggle_play()
	elif _is(event, KEY_C, JOY_BUTTON_INVALID):
		_set_camera((_camera_i + (CAMERAS.size() - 1 if event is InputEventKey and event.shift_pressed else 1)) % CAMERAS.size())
	elif _is(event, KEY_UP, JOY_BUTTON_DPAD_UP):
		_rate_i = maxi(_rate_i - 1, 0)
	elif _is(event, KEY_DOWN, JOY_BUTTON_DPAD_DOWN):
		_rate_i = mini(_rate_i + 1, RATES.size() - 1)
	elif _is(event, KEY_X, JOY_BUTTON_B):
		_add_cut()
	elif _is(event, KEY_S, JOY_BUTTON_Y):
		_mark_slow()
	elif _is(event, KEY_F, JOY_BUTTON_X):
		if event is InputEventKey and event.shift_pressed:
			_cycle_key_mode()
		else:
			_add_key()
	elif _is(event, KEY_DELETE, JOY_BUTTON_INVALID) or _is(event, KEY_BACKSPACE, JOY_BUTTON_INVALID):
		_delete_here()
	elif _is(event, KEY_T, JOY_BUTTON_INVALID):
		if event.shift_pressed:
			_add_title()
		else:
			_toggle_editor()
	elif _is(event, KEY_E, JOY_BUTTON_INVALID):
		_split_here()
	elif _is(event, KEY_ENTER, JOY_BUTTON_INVALID) or _is(event, KEY_KP_ENTER, JOY_BUTTON_INVALID):
		_keep_selection()
	elif _is(event, KEY_R, JOY_BUTTON_INVALID):
		_mark_remove()
	elif _is(event, KEY_G, JOY_BUTTON_INVALID):
		_set_look((_look_i + (LOOKS.size() - 1 if event.shift_pressed else 1)) % LOOKS.size())
	elif _is(event, KEY_N, JOY_BUTTON_INVALID):
		_set_lens((_lens_i + (LENSES.size() - 1 if event.shift_pressed else 1)) % LENSES.size())
	elif _is(event, KEY_J, JOY_BUTTON_INVALID) and event.shift_pressed:
		_goto_key(-1)                      # Shift J / L: the keyframes
	elif _is(event, KEY_L, JOY_BUTTON_INVALID) and event.shift_pressed:
		_goto_key(1)
	elif _is(event, KEY_J, JOY_BUTTON_INVALID):
		_jump_event(-1)
	elif _is(event, KEY_L, JOY_BUTTON_INVALID):
		_jump_event(1)
	elif _is(event, KEY_BRACKETLEFT, JOY_BUTTON_LEFT_STICK):
		_mark_in()
	elif _is(event, KEY_BRACKETRIGHT, JOY_BUTTON_RIGHT_STICK):
		_mark_out()
	elif _is(event, KEY_H, JOY_BUTTON_INVALID):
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
		var turn := (r - l) * 3.0 if absf(r - l) > 0.1 and not _zoomable() else 0.0      # (else _pad_zoom)
		if turn != 0.0 or _trig_scrub:
			_scrub = turn
		_trig_scrub = turn != 0.0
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
	if not _playing and _prog() >= _seq_total - 0.001:
		_seek_prog(0.0)
	_set_playing(not _playing)


func _set_playing(on: bool) -> void:
	_playing = on
	if not on:
		audio.silence_replay()
		_visual_dust.clear()


func _set_camera(i: int) -> void:
	_key_fly_end()
	_peek_t = -1.0
	if i in [CAM_FREE, CAM_WALK] and _camera_at(_playhead) not in [CAM_FREE, CAM_WALK]:
		# the free / walk camera starts from whatever was on screen
		_free_xf = _camera.global_transform
		_free_xf.basis = Basis.from_euler(Vector3(_free_xf.basis.get_euler().x, _free_xf.basis.get_euler().y, 0.0))
		_free_fov = clampf(_camera.fov, 20.0, 80.0)
	if i == CAM_WALK and terrain:
		# put the filmer on their feet where the camera was
		_free_xf.origin.y = terrain.get_height(_free_xf.origin.x, _free_xf.origin.z) + WALK_EYE
		_walk_vy = 0.0
	if i == CAM_FREE:
		_toast_show("Free cam · Tab to fly it (W A S D, Q E, Shift fast, Ctrl precise, wheel zoom) · F keyframe")
	elif i == CAM_WALK:
		_toast_show("Walk · Tab to walk (W A S D, Shift run, Ctrl slow, wheel zoom) · F keyframe")
	elif i == CAM_KEYS and _keys.is_empty():
		_toast_show("No keyframes yet · fly to a shot (Tab, or the sticks) and press %s" % ("X" if Input.get_connected_joypads().size() > 0 else "F"))
	if i == CAM_VX and _camera_i != CAM_VX:
		if _lens_i == 0:
			_set_lens(LENS_VX)
		if _look_i == 0:
			_set_look(LOOK_VX)
		_toast_show("VX filmer · VX1000 look and fisheye (change them in Lens & look)")
	_camera_i = i
	_cam_continuous = false
	# with director mode on and cuts placed, a manual change at this point is a new cut
	if _director and not _cuts.is_empty():
		_add_cut(false)


func _add_cut(cycle := true) -> void:
	_push_undo()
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
			_push_undo()
			_slow.append(Vector3(r.x, r.y, SLOW_RATE))
		_slow_start = -1.0
		_director = true
		_toast_show("Slow motion added · right-click it to change its speed")
	_refresh_bar()


func _step_frame(d: int) -> void:
	_set_playing(false)
	_seek_prog(_prog() + d * STEP)


# ================================================================== menu actions

## The replay's pause menu: two columns (playback + edit | view + save & share), toggles show
## their state, the rarely used "clear" actions sit on their own page.
func _open_menu(page := "main", focus := "") -> void:
	_set_playing(false)
	_scrub = 0.0
	_set_pilot(false)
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
	var info := _label("%s   ·   clip %d of %d (run %d)   ·   %s / %s" % [_viewing_saved if _viewing_saved != "" else
		(map_name if map_name != "" else "Ride"), _seg + 1, _seq.size(), at.x + 1, _clock(_prog()), _clock(_seq_total)], 13, DIM)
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
		_push_undo()                 # what the edits were when this page opened (dropped if nothing is cleared)
		var snap: Dictionary = _undo.pop_back()
		var cleared := func(what: String) -> void:
			_undo.append(snap)
			_refresh_bar()
			_toast_show("%s cleared" % what)
			_open_menu("main", "Clear edits…")
		add.call(col, "Reset the clips (%d) · every run, in order" % _seq.size(), func() -> void:
			_seq = _default_seq()
			_seq_changed()
			cleared.call("Clips"), "trim")
		add.call(col, "Clear titles (%d)" % _titles.size(), func() -> void:
			_titles.clear()
			cleared.call("Titles"), "titles")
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
			_seq = _default_seq()
			_titles.clear()
			_seq_changed()
			_remove_start = -1.0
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
		add.call(left, "Play from the start", func() -> void:
			_menu.hide()
			_seek_prog(0.0)
			_set_playing(true), "restart")
		var runs_row := HBoxContainer.new()
		runs_row.add_theme_constant_override("separation", 4)
		left.add_child(runs_row)
		(add.call(runs_row, "‹  Previous clip", func() -> void: _jump_run(-1), "prev") as Button).disabled = _seg == 0
		(add.call(runs_row, "Next clip  ›", func() -> void: _jump_run(1), "next") as Button).disabled = _seg >= _seq.size() - 1
		left.add_child(_section("EDIT"))
		add.call(left, "Open the timeline editor  (T)", func() -> void:
			_menu.hide()
			if not _editing:
				_toggle_editor(), "editor")
		add.call(left, "Auto edit  ·  your best jumps, cuts + slow-mo", _auto_edit, "auto")
		toggle.call(left, "Director mode (play cuts + slow-mo)", _director, func() -> void: _director = not _director)
		add.call(left, "Keep only this run", func() -> void:
			var r := _current_run()
			_push_undo()
			_seq = [_new_seg(_starts[r], _starts[r] + _view_runs[r].length())]
			_seq_changed()
			_menu.hide()
			_seek_prog(0.0)
			_set_playing(true), "trim")
		add.call(left, ("End the cut-out here" if _remove_start >= 0.0 else "Cut out a section  ·  start here"), func() -> void:
			_mark_remove()
			_open_menu("main", "remove"), "remove")
		(add.call(left, "Undo last edit", func() -> void:
			_undo_edit()
			_open_menu("main", "undo"), "undo") as Button).disabled = _undo.is_empty()
		add.call(left, "New keyframes  ·  %s" % ReplayShots.KEY_NAMES[_key_mode], func() -> void:
			_key_mode = (_key_mode + 1) % ReplayShots.KEY_NAMES.size()
			_open_menu("main", "keymode"), "keymode")
		add.call(left, "Clear edits…", func() -> void: _open_menu("clear"), "Clear edits…")
		right.add_child(_section("CAMERA"))
		add.call(right, "Camera  ·  %s" % CAMERAS[_camera_i], func() -> void:
			_set_camera((_camera_i + 1) % CAMERAS.size())
			_open_menu("main", "cam"), "cam")
		add.call(right, "Look  ·  %s" % LOOKS[_look_i], func() -> void:
			_set_look((_look_i + 1) % LOOKS.size())
			_open_menu("main", "look"), "look")
		add.call(right, "Lens  ·  %s" % LENSES[_lens_i], func() -> void:
			_set_lens((_lens_i + 1) % LENSES.size())
			_open_menu("main", "lens"), "lens")
		add.call(right, "Lens & look settings…", func() -> void:
			_menu.hide()
			if not _fx_panel.visible:
				_toggle_fx_panel(), "fx")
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
			add.call(right, "Download video…", func() -> void: _open_menu("video"), "video")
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
		var keys := _label("Space play  ·  ← → scrub  ·  J L jumps  ·  C camera  ·  Tab fly / walk the camera (Free cam, Walk, Keyframes)  ·  X camera cut  ·  "
			+ "T timeline editor  ·  E split clip  ·  [ ] mark in / out, Enter keeps that part  ·  R cut out a section  ·  Shift+T title  ·  "
			+ "S slow-mo  ·  F keyframe (Shift+F type)  ·  Delete the selected clip / title, or the edit at the playhead  ·  Ctrl+Z undo  ·  "
			+ "G look  ·  N lens  ·  , . frame  ·  ↑ ↓ speed  ·  O loop  ·  B bars  ·  P photo  ·  V video  ·  H hide UI", 12, DIM)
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
	var i := clampi(_seg + d, 0, _seq.size() - 1)
	_menu.hide()
	_seek_prog(_seq_starts[i])
	_set_playing(true)
	_toast_show("Clip %d of %d" % [i + 1, _seq.size()])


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
	if OS.has_feature("web"):
		var png := img.save_png_to_buffer()      # (once: it takes a moment in a browser)
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_buffer(png)
			f.close()
		JavaScriptBridge.download_buffer(png, path.get_file(), "image/png")
	else:
		img.save_png(path)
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
	_saved.hide()                              # (playback waits while it's open)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	WebVideo.prepare(_web_format, "mtb_replay_" + stamp, VIDEO_FPS)
	_set_playing(false)
	_scrub = 0.0
	_seek_prog(0.0)
	_rec_hide_was = _hide_ui
	_hide_ui = true
	_update_ui()
	_toast.visible = false
	# let a clean frame (no menu, no UI) reach the canvas before the first recorded frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not active:
		return
	var since := Time.get_ticks_msec()
	while WebVideo.state() == "preparing" and Time.get_ticks_msec() - since < 8000:
		await get_tree().process_frame
	if not active:
		WebVideo.stop(true)
		return
	await RenderingServer.frame_post_draw
	if WebVideo.state() != "ready" or WebVideo.start() != "recording":
		_hide_ui = _rec_hide_was
		_toast.visible = true
		_toast_show("Couldn't record video · %s" % WebVideo.error())
		return
	if not RenderingServer.frame_post_draw.is_connected(_grab_web_frame):
		RenderingServer.frame_post_draw.connect(_grab_web_frame)
	_recording = true
	_rec_tail = VIDEO_TAIL
	_set_playing(true)


## Web: hands the frame just drawn to the recorder; gives up if the browser's encoder has.
func _grab_web_frame() -> void:
	if not _recording:
		RenderingServer.frame_post_draw.disconnect(_grab_web_frame)
	elif WebVideo.grab() == "error":
		_stop_video(true)
		_toast_show("The video stopped · %s. Try another format." % WebVideo.error())


static func video_dir() -> String:
	var movies := OS.get_system_dir(OS.SYSTEM_DIR_MOVIES)
	return movies.path_join(VIDEO_DIR) if movies != "" else ProjectSettings.globalize_path("user://videos")


# ------------------------------------------------------------------ desktop: render page

## Web: pick a format this browser can make, then record.
func _build_web_video_page(add: Callable) -> void:
	_menu.custom_minimum_size.x = 500
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	_menu_box.add_child(col)
	var info := _label("Plays the edit once (%s) and records it at %d fps with sound, then downloads the file. Keep this tab in front while it records."
		% [_clock(_count_render_frames(VIDEO_FPS) / float(VIDEO_FPS)), VIDEO_FPS], 13, DIM)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size.x = 460
	col.add_child(info)
	var list := WebVideo.formats()
	col.add_child(_section("FORMAT"))
	if list.is_empty():
		col.add_child(_label("This browser can't record video.", 13, DIM))
	for i in list.size():
		var id := str(list[i].id)
		var on := id == _web_format or (_web_format == "" and i == 0)
		add.call(col, ("●  " if on else "○  ") + str(list[i].label), func() -> void:
			_web_format = id
			_save_video_prefs()
			_open_menu("video", "f" + id), "f" + id)
	if not list.is_empty():
		col.add_child(_section("SAVE"))
		add.call(col, "Record and download", _record_video, "go")
	_menu_box.add_child(_gap(6))
	add.call(col, "Back", func() -> void: _open_menu("main", "video"), "back")


func _save_video_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("video", "codec", _render_codec)
	cfg.set_value("video", "web_format", _web_format)
	cfg.save(VIDEO_PREFS)


func _load_video_prefs() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(VIDEO_PREFS) == OK:
		_render_codec = str(cfg.get_value("video", "codec", _render_codec))
		_web_format = str(cfg.get_value("video", "web_format", ""))


func _build_video_page(add: Callable) -> void:
	if OS.has_feature("web"):
		_build_web_video_page(add)
		return
	_menu.custom_minimum_size.x = 500
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	_menu_box.add_child(col)
	var frames := _count_render_frames(RENDER_FPS)
	var shape := _render_frame_size()
	var gb := frames * float(RENDER_MB[_render_size]) / 1024.0
	if _render_codec != "avi":
		gb = frames * shape.x * shape.y * VideoEncoder.bits(_render_codec) / 8.0 / 1073741824.0
	var what := "the edit (%d clip%s)" % [_seq.size(), "" if _seq.size() == 1 else "s"]
	var info := _label("Renders %s (%s, %s with slow motion) at %d fps with sound, as an %s, in a second "
		% [what, _clock(_seq_total), _clock(frames / float(RENDER_FPS)), RENDER_FPS, ".avi" if _render_codec == "avi" else ".mp4"]
		+ "window. It runs slower than real time, so every frame is perfect. About %s." % _size_text(gb), 13, DIM)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size.x = 460
	col.add_child(info)
	col.add_child(_section("QUALITY"))
	add.call(col, "Resolution  ·  %s (%dx%d%s)" % [RENDER_NAMES[_render_size], shape.x, shape.y,
		", " + FRAMES[int(_fx.frame)] if int(_fx.frame) != 0 else ""], func() -> void:
		_render_size = (_render_size + 1) % RENDER_SIZES.size()
		_open_menu("video", "res"), "res")
	add.call(col, "Ultra graphics  ·  %s" % ("On" if _render_ultra else "Off (your settings)"), func() -> void:
		_render_ultra = not _render_ultra
		_open_menu("video", "ultra"), "ultra")
	VideoEncoder.probe(RENDER_DIR, get_tree())
	add.call(col, "Format  ·  %s" % VideoEncoder.label(_render_codec), func() -> void:
		_render_codec = VideoEncoder.next(_render_codec)
		_save_video_prefs()
		_open_menu("video", "file"), "file")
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
	var n := 0
	for c: Dictionary in _seq:
		var t := float(c.a)
		while t < float(c.b) and n < 2_000_000:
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
	var ext := "avi" if _render_codec == "avi" else "mp4"
	_pick_file("Save replay video", dir, "mtb_replay_%s_%s.%s" % [stamp, RENDER_NAMES[_render_size], ext], true,
		"*.%s;%s video" % [ext, ext.to_upper()], func(path: String) -> void:
			if path.get_extension().to_lower() != ext:
				path += "." + ext
			_start_render(path))


## Writes the clip (trimmed range, edits, camera) and the view options to RENDER_DIR, then starts
## a second copy of the game in Movie Maker mode (--write-movie: fixed 60 fps, sound mixed frame by
## frame) that renders it at the chosen size into `out` (main.gd --render-replay -> render_job).
func _start_render(out: String) -> void:
	if _render_pid >= 0 or not active:
		return
	DirAccess.make_dir_recursive_absolute(RENDER_DIR)
	for f in ["progress.txt", "result.txt", "encode.txt", "movie_scratch.avi"]:
		DirAccess.remove_absolute(RENDER_DIR.path_join(f))
	var data := _clip_data()
	if data.is_empty() or not _write_clip(RENDER_DIR.path_join("job" + FILE_EXT), data):
		_toast_show("Couldn't prepare the video")
		return
	var cfg := ConfigFile.new()
	var size := _render_frame_size()
	cfg.set_value("render", "out", out)
	cfg.set_value("render", "size", size)
	cfg.set_value("render", "fps", RENDER_FPS)
	cfg.set_value("render", "ultra", _render_ultra)
	cfg.set_value("render", "codec", _render_codec)
	cfg.set_value("view", "bars", _bars)
	cfg.set_value("view", "handheld", _handheld)
	cfg.set_value("view", "stats", _video_stats)
	cfg.set_value("view", "line", _show_line)
	cfg.set_value("view", "director", _director)
	cfg.set_value("view", "rate", _rate_i)
	var own_view := _key_fly and _keys.is_empty()      # flown on the Keyframes camera, no keys yet: films from there
	cfg.set_value("view", "camera", CAM_FREE if own_view else _camera_i)
	cfg.set_value("view", "free_xf", _key_fly_keep[0] if _key_fly and not own_view else _free_xf)
	cfg.set_value("view", "free_fov", _key_fly_keep[1] if _key_fly and not own_view else _free_fov)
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


## The video's size: the chosen 16:9 size, or for a phone / square / 4:5 picture that shape with
## the 16:9 height as its width (1080p phone = 1080x1920), so the video has no black bars.
func _render_frame_size() -> Vector2i:
	var size: Vector2i = RENDER_SIZES[_render_size]
	var fa: float = FRAME_ASPECT[clampi(int(_fx.frame), 0, FRAME_ASPECT.size() - 1)]
	if fa <= 0.0:
		return size
	if fa > 1.0:
		return Vector2i(roundi(size.y * fa / 2.0) * 2, size.y)   # wide shapes (4:3): keep the height
	return Vector2i(size.y, roundi(size.y / fa / 2.0) * 2)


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
	if done > 0 and prog.size() >= 3:
		_render_title.text = "Making the MP4 · %s" % _render_label
		_render_info.text = "All %d frames are rendered  ·  %s elapsed" % [done, _clock_short(secs)]
	elif done > 0:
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
	var as_avi := result.begins_with("avi ")       # no encoder on this computer
	if as_avi:
		_render_out = result.trim_prefix("avi ")
	if (as_avi or result.begins_with("ok")) and FileAccess.file_exists(_render_out):
		_render_title.text = "Video saved · %s" % _render_label
		_render_bar.value = 100.0
		var mb := FileAccess.open(_render_out, FileAccess.READ)
		var size := mb.get_length() / 1048576.0 if mb else 0.0
		_render_info.text = "%s\n%s  ·  took %s" % [_render_out, _size_text(size / 1024.0), _clock_short(secs)]
		if as_avi:
			_render_info.text += "\nSaved as an .avi: this computer couldn't make an MP4."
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
	var pids := [_render_pid]
	if FileAccess.file_exists(RENDER_DIR.path_join("encode.txt")):      # (there only while the MP4 is being made)
		pids.append(int(FileAccess.get_file_as_string(RENDER_DIR.path_join("encode.txt"))))
		DirAccess.remove_absolute(RENDER_DIR.path_join("encode.txt"))
	for pid: int in pids:
		if pid > 0:
			OS.kill(pid)
	OS.delay_msec(250)                     # until they've let go of the files
	_render_pid = -1
	Engine.max_fps = _render_fps_was
	for f in _part_files(_render_out) if _render_codec != "avi" else PackedStringArray([_render_out]):
		DirAccess.remove_absolute(f)
	DirAccess.remove_absolute(RENDER_DIR.path_join("movie_scratch.avi"))
	_render_box.hide()
	_toast_show("Video cancelled")


## What an .mp4 is made from and into, next to it until it's finished: [.avi, .mp4].
static func _part_files(out: String) -> PackedStringArray:
	return [out.get_basename() + ".part.avi", out.get_basename() + ".part.mp4"]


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
	_render_out = String(cfg.get_value("render", "out", ""))
	_render_shape = size
	_asked_mp4 = _render_out.get_extension().to_lower() == "mp4"
	_render_codec = str(cfg.get_value("render", "codec", "h264"))
	if _asked_mp4:
		_encode_how = VideoEncoder.find(RENDER_DIR, _render_codec)
		if _encode_how == "" and _render_codec != "h264":
			_render_codec = "h264"
			_encode_how = VideoEncoder.find(RENDER_DIR, _render_codec)
		if _encode_how == "windows":
			var over := CanvasLayer.new()
			over.layer = 128
			var pass_rect := ColorRect.new()
			pass_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
			pass_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var mat := ShaderMaterial.new()
			mat.shader = Shader.new()
			mat.shader.code = VideoEncoder.TO_VIDEO
			pass_rect.material = mat
			over.add_child(pass_rect)
			add_child(over)
	_record_desktop(_part_files(_render_out)[0] if _asked_mp4 else _render_out)


## The rendering copy's last step: the .avi into the .mp4 that was asked for.
func _make_mp4(avi: AviWriter, size: Vector2i) -> void:
	var parts := _part_files(_render_out)
	var f := FileAccess.open(RENDER_DIR.path_join("progress.txt"), FileAccess.WRITE)
	if f:                                  # (a third word: the frames are done)
		f.store_string("%d %d mp4" % [avi.frames(), _render_total])
		f.close()
	var pid := -1
	if _encode_how != "":
		pid = VideoEncoder.start(_encode_how, _render_codec, parts[0], parts[1], size.x, size.y, _video_fps)
	f = FileAccess.open(RENDER_DIR.path_join("encode.txt"), FileAccess.WRITE)
	if f:
		f.store_string(str(pid))
		f.close()
	while pid > 0 and OS.is_process_running(pid):
		OS.delay_msec(30)
		await get_tree().process_frame
	DirAccess.remove_absolute(RENDER_DIR.path_join("encode.txt"))
	if VideoEncoder.good(pid, parts[1]):
		DirAccess.remove_absolute(_render_out)
		if DirAccess.rename_absolute(parts[1], _render_out) == OK:
			DirAccess.remove_absolute(parts[0])
			_render_result("ok %d" % avi.frames())
		else:
			_render_result("error: couldn't write %s" % _render_out)      # (both parts stay: nothing rendered is lost)
	else:
		# no encoder here: the rendered frames stay as an .avi, under a name that isn't taken
		DirAccess.remove_absolute(parts[1])
		var keep := _render_out.get_basename() + ".avi"
		var n := 2
		while FileAccess.file_exists(keep):
			keep = "%s (%d).avi" % [_render_out.get_basename(), n]
			n += 1
		DirAccess.rename_absolute(parts[0], keep)
		_render_result("avi " + keep)
	get_tree().quit()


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
	_seek_prog(0.0)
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
		if _render_child and _asked_mp4:
			_make_mp4(avi, _render_shape)
			return
		if _render_child:
			_render_result("ok %d" % avi.frames())
			get_tree().quit()
			return
		_toast_show("Video saved · %s  (%s)" % [avi.path, _clock(avi.frames() / float(_video_fps))])
		return
	WebVideo.stop(cancel)
	if cancel:
		_toast_show("Video cancelled")
		return
	var ext := WebVideo.extension()
	var sound := WebVideo.has_sound()
	var note := "" if ext == "mp4" else " · WebM"
	if WebVideo.skipped() > 0.1:
		note += " · your computer skipped %d%% of the frames, try H.264 or a smaller window" % roundi(WebVideo.skipped() * 100.0)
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


## The edit as a clip file's contents ({} when there's nothing): only the parts of runs the clips
## use are kept, and the clips, cuts, slow motion and keyframes move with them.
func _clip_data() -> Dictionary:
	# the part of each run that some clip uses
	var kept := {}
	for c: Dictionary in _seq:
		for ri in _view_runs.size():
			var t0 := _starts[ri]
			var t1 := t0 + _view_runs[ri].length()
			var a := maxf(float(c.a), t0)
			var b := minf(float(c.b), t1)
			if b > a:
				var k: Vector2 = kept.get(ri, Vector2(a, b))
				kept[ri] = Vector2(minf(k.x, a), maxf(k.y, b))
	var runs: Array = []
	var shift := {}
	var offset := 0.0
	for ri in _view_runs.size():
		if not kept.has(ri):
			continue
		var run := _view_runs[ri]
		var t0 := _starts[ri]
		var k: Vector2 = kept[ri]
		var i0 := clampi(floori((k.x - t0) / STEP), 0, run.frames.size() - 1)
		var i1 := clampi(ceili((k.y - t0) / STEP), 0, run.frames.size() - 1)
		if i1 - i0 < 2:
			continue
		var packed: Array = []
		for i in range(i0, i1 + 1):
			packed.append(_pack_frame(run.frames[i]))
		runs.append({"number": run.number, "frames": packed, "looks": run.looks.duplicate(true)})
		shift[ri] = offset - (t0 + i0 * STEP)
		offset += (i1 - i0) * STEP + STEP
	if runs.is_empty():
		return {}
	# a recording time on the saved clip's own timeline (-1: not saved)
	var moved := func(t: float) -> float:
		var ri := _locate(t).x
		if not shift.has(ri):
			return -1.0
		var k: Vector2 = kept[ri]
		return clampf(t, k.x, k.y) + float(shift[ri])
	var inside := func(t: float) -> bool:
		var ri := _locate(t).x
		return kept.has(ri) and t >= (kept[ri] as Vector2).x - 0.05 and t <= (kept[ri] as Vector2).y + 0.05
	var seq: Array = []
	for c: Dictionary in _seq:
		var d := c.duplicate()
		d.a = moved.call(float(c.a))
		d.b = moved.call(float(c.b) - 0.0001) + 0.0001
		if float(d.a) >= 0.0 and float(d.b) > float(d.a):
			seq.append(d)
	var cuts := _cuts.filter(func(c: Dictionary) -> bool: return inside.call(float(c.t))) \
		.map(func(c: Dictionary) -> Dictionary: return {"t": moved.call(float(c.t)), "cam": c.cam})
	# the camera at the start of each kept run, so a clip keeps its camera without the cut before it
	if not _cuts.is_empty():
		for ri in kept:
			var t: float = (kept[ri] as Vector2).x
			cuts.append({"t": moved.call(t), "cam": _camera_at(t, false)})
	cuts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t < b.t)
	var slow_kept := _slow.filter(func(r: Vector3) -> bool: return inside.call(r.x) or inside.call(r.y))
	var slow := slow_kept.map(func(r: Vector3) -> Vector2: return Vector2(moved.call(r.x if inside.call(r.x) else r.y), moved.call(r.y if inside.call(r.y) else r.x)))
	var keys := _keys.filter(func(k: Dictionary) -> bool: return inside.call(float(k.t))) \
		.map(func(k: Dictionary) -> Dictionary:
			var c := k.duplicate()
			c.t = moved.call(float(k.t))
			return c)
	var stamp := Time.get_datetime_string_from_system()
	var title := "%s · %s" % [map_name if map_name != "" else "Ride", stamp.replace("T", " ").substr(0, 16)]
	var camera := _camera_i if _camera_i not in [CAM_FREE, CAM_WALK] else 0
	return {"version": FILE_VERSION, "title": title, "map": map_name, "date": stamp,
		"runs": runs, "cuts": cuts, "slow": slow, "slow_rates": slow_kept.map(func(r: Vector3) -> float: return r.z),
		"keys": keys, "seq": seq, "titles": _titles.duplicate(true),
		"look": _look_i, "lens": _lens_i, "fx": _fx.duplicate(), "camera": camera, "length": _seq_total}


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
		run.looks = rd.get("looks", {})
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
		fr.steer, fr.steer_y, fr.body, fr.body_y, fr.susp, _pack_object(fr.audio), dust, fr.head, fr.chest, fr.head_basis,
		fr.others]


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
	if d.size() > 17:
		fr.others = d[17]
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
	var run_text := "clip %d of %d   ·   run %d" % [_seg + 1, _seq.size(), _view_runs[at.x].number]
	_title_sub.text = "%s   ·   %s" % [_viewing_saved if _viewing_saved != "" else (map_name if map_name != "" else "Ride"), run_text]
	var rate := _effective_rate()
	var slow_now := _director and _in_slow(_playhead)
	_rate_pill.visible = rate < 0.999 or slow_now
	_rate_label.text = ("Slow motion x%s" if slow_now else "Playback x%s") % _rate_text(rate)
	var cam := _camera_at(_playhead)
	var cam_text := String(CAMERAS[cam]).to_upper()
	if cam == CAM_KEYS:
		cam_text += "  ·  %d KEY%s" % [_keys.size(), "" if _keys.size() == 1 else "S"]
	if _lens_i != 0:
		cam_text += "  ·  " + String(LENSES[_lens_i]).to_upper()
	if _look_i != 0:
		cam_text += "  ·  " + String(LOOKS[_look_i]).to_upper()
	_cam_label.text = "CAMERA  ·  %s" % cam_text
	var state := "PLAYING" if _playing else ("SCRUBBING" if absf(_scrub) > 0.01 else "PAUSED")
	_state_label.text = state
	if _state_icon:
		_state_icon.texture = Icons.tex({"PLAYING": "play", "SCRUBBING": "scrub", "PAUSED": "pause"}[state], 32)
	_state_rate.text = "x" + _rate_text(RATES[_rate_i])
	_time_label.text = "%s%s  /  %s" % ["LOOP   " if _loop else "", _clock(_prog()), _clock(_seq_total)]
	_bar.playhead = _prog()
	if _editing:
		_timeline.playhead = _prog()
		if _playing:
			_timeline.follow()
		_timeline.queue_redraw()
	_bar.remove_start = _remove_start
	_bar.queue_redraw()
	_update_hints()
	_sync_tools()
	_pilot_hint.visible = cam in [CAM_FREE, CAM_WALK, CAM_KEYS]
	if _pilot_hint.visible:
		_pilot_hint.text = ("%s · W A S D %s · Shift fast · Ctrl precise · wheel %s · F keyframe · Tab done" % [
			"WALKING" if cam == CAM_WALK else "FLYING", "walk" if cam == CAM_WALK else "move, Q E down / up",
			"lens" if _lens_is_focal() else "zoom"]) if _pilot else "Tab (or hold right mouse) to %s the camera" % [
			"walk" if cam == CAM_WALK else "fly"]
		if cam == CAM_KEYS and not _pilot and Input.get_connected_joypads().size() > 0:
			_pilot_hint.text = "Sticks (or Tab) fly the camera"
		if _key_fly and not _pilot:
			_pilot_hint.text = "Your view · %s saves it as a keyframe" % ("X" if Input.get_connected_joypads().size() > 0 else "F") \
				+ (" · play or move along the timeline to go back" if not _keys.is_empty() else "")


## The thin timeline and the editor's tracks, in video time (clip after clip).
func _refresh_bar() -> void:
	if _seq_starts.size() != _seq.size() or _shots.speeds.is_empty():
		return
	var cuts: Array = []
	for c: Dictionary in _cuts:
		for p: float in _to_prog(float(c.t)):
			cuts.append({"t": p, "cam": c.cam})
	var slow: Array = []
	for i in _slow.size():
		var s: Vector3 = _slow[i]
		for r: Vector2 in _range_to_prog(Vector2(s.x, s.y)):
			slow.append({"p0": r.x, "p1": r.y, "i": i, "rate": s.z})
	if _slow_start >= 0.0:
		for r: Vector2 in _range_to_prog(Vector2(_slow_start, maxf(_slow_start, _playhead))):
			slow.append({"p0": r.x, "p1": r.y, "i": -1, "rate": SLOW_RATE})
	var keys: Array = []
	var tl_keys: Array = []
	for ki in _keys.size():
		var k: Dictionary = _keys[ki]
		for p: float in _to_prog(float(k.t)):
			keys.append({"t": p, "i": ki})
			tl_keys.append({"p": p, "i": ki, "mode": int(k.mode), "into": int(k.get("into", 0))})
	var events: Array = []
	for e: Dictionary in _shots.events:
		if e.kind == "jump":
			for r: Vector2 in _range_to_prog(Vector2(e.t0, e.t1)):
				events.append({"t0": r.x, "t1": r.y, "p0": r.x, "p1": r.y, "kind": "jump"})
		else:
			for p: float in _to_prog(float(e.t0)):
				events.append({"t0": p, "t1": p, "p0": p, "p1": p, "kind": e.kind})
	# speed graph along the video
	var graph := PackedVector2Array()
	var n := 300
	for i in n + 1:
		var p := _seq_total * i / n
		var si := _seg_at(p)
		var at := _shots.locate(float(_seq[si].a) + p - _seq_starts[si])
		var spd: PackedFloat32Array = _shots.speeds[int(at.x)]
		graph.append(Vector2(p, spd[clampi(int(at.y), 0, spd.size() - 1)] / maxf(_shots.top_speed, 1.0)))
	_bar.total = _seq_total
	_bar.run_starts.assign(Array(_seq_starts).slice(1))
	_bar.cuts = cuts
	_bar.slow = slow
	_bar.trim = Vector2(_marks.x, _marks.y if _marks.y >= 0.0 else maxf(_marks.x, _prog())) if _marks.x >= 0.0 else Vector2(-1, -1)
	_bar.removed = []
	_bar.remove_start = _remove_start
	_bar.events = events
	_bar.keys = keys
	_bar.sel_key = _sel_i if _sel_kind == "key" else -1
	_bar.graph = graph
	_bar.queue_redraw()
	if _timeline == null:
		return
	var segs: Array = []
	for i in _seq.size():
		var c: Dictionary = _seq[i]
		var run := _locate(float(c.a)).x
		segs.append({"p0": _seq_starts[i], "p1": _seq_starts[i] + float(c.b) - float(c.a), "tr": int(c.tr),
			"td": float(c.td), "label": "%d · Run %d · %s" % [i + 1, _view_runs[run].number, _clock_tenths(float(c.b) - float(c.a))]})
	# camera blocks: what films each part of every clip, and which cut chose it (-1: the base camera)
	var cams: Array = []
	for i in _seq.size():
		var c: Dictionary = _seq[i]
		var p0 := _seq_starts[i]
		# the first block: the clip's own camera if it has one (clicking it sets that clip's camera
		# alone: encoded as -2 - clip), else whatever the cuts before it left on
		var start_cut := -2 - i
		var cam := int(c.get("cam", -1))
		if cam < 0:
			cam = _camera_i
			if _director:
				for k in _cuts.size():
					if float(_cuts[k].t) <= float(c.a) + 0.0001:
						cam = int(_cuts[k].cam)
		var marks: Array = [[float(c.a), cam, start_cut]]
		if _director:
			for k in _cuts.size():
				var t := float(_cuts[k].t)
				if t > float(c.a) + 0.0001 and t < float(c.b):
					marks.append([t, int(_cuts[k].cam), k])
		for m in marks.size():
			var t_end: float = marks[m + 1][0] if m + 1 < marks.size() else float(c.b)
			cams.append({"p0": p0 + float(marks[m][0]) - float(c.a), "p1": p0 + t_end - float(c.a),
				"name": CAMERAS[int(marks[m][1])], "cut": int(marks[m][2])})
	var titles: Array = []
	for t: Dictionary in _titles:
		titles.append({"p0": float(t.t), "p1": float(t.t) + float(t.d), "text": String(t.text)})
	_timeline.total = _seq_total
	_timeline.segs = segs
	_timeline.cams = cams
	_timeline.slows = slow
	_timeline.titles = titles
	_timeline.events = events
	_timeline.keys = tl_keys
	_timeline.graph = graph
	_timeline.marks = _bar.trim
	_timeline.sel_kind = _sel_kind
	_timeline.sel_index = _sel_i
	_timeline.multi = _sel_segs
	_timeline.queue_redraw()
	_sync_inspector()


## (The speed graph is drawn along the video's clips: _refresh_bar.)
func _build_graph() -> void:
	pass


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
		var free := _camera_at(_playhead) == CAM_FREE
		var keyed := _camera_at(_playhead) == CAM_KEYS
		list = [["Start", "Pause" if _playing else "Play"], ["D-pad ← →", "Move along the timeline"], ["D-pad ↑ ↓", "Speed"],
			["LB RB", "Camera down / up" if free else ("Hold: down / up · tap: camera" if keyed else "Camera")],
			["LT RT", "Zoom out / in" if _zoomable() else "Scrub"], ["X", "Keyframe"], ["B", "Cut"], ["Y", "Slow-mo"], ["View", "Menu"]]
	else:
		list = [["Click / drag", "the timeline to move"], ["← →", "Scrub (Shift faster)"], [", .", "Frame by frame"],
			["H", "Hide UI"], ["Esc", "Menu · all keys"]]
	if _remove_start >= 0.0:
		list = [["R", "Ends the removed section here (it started at %s)" % _clock(_remove_start)], ["Del", "Cancels it"]]
	elif _slow_start >= 0.0:
		list = [["S", "Ends the slow motion here (it started at %s)" % _clock(_slow_start)], ["Del", "Cancels it"]]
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
	# camera look + fisheye pass (under the UI, over the 3D view: in photos and videos)
	_look_layer = CanvasLayer.new()
	_look_layer.layer = 9
	add_child(_look_layer)
	_frame_bg = ColorRect.new()
	_frame_bg.color = Color.BLACK
	_frame_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_look_layer.add_child(_frame_bg)
	_look_rect = ColorRect.new()
	_look_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lm := ShaderMaterial.new()
	lm.shader = LOOK_SHADER
	_look_rect.material = lm
	_look_rect.hide()
	_look_layer.add_child(_look_rect)
	_title_root = Control.new()
	_title_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_look_layer.add_child(_title_root)
	_osd = Label.new()
	_osd_low = Label.new()
	for l: Label in [_osd, _osd_low]:
		l.add_theme_font_size_override("font_size", 30)
		l.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
		l.add_theme_constant_override("shadow_offset_x", 2)
		l.add_theme_constant_override("shadow_offset_y", 2)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.hide()
		_look_layer.add_child(l)
	_osd.position = Vector2(60, 44)
	_osd_low.anchor_top = 1.0
	_osd_low.anchor_bottom = 1.0
	_osd_low.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_osd_low.offset_left = 60
	_osd_low.offset_bottom = -54
	_look_layer.hide()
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

	# the top bar (like the Workshop's): REPLAY and where you are, then every tool
	_top_bar = PanelContainer.new()
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = PANEL
	tstyle.set_corner_radius_all(10)
	tstyle.content_margin_left = 16
	tstyle.content_margin_right = 12
	tstyle.content_margin_top = 8
	tstyle.content_margin_bottom = 8
	_top_bar.add_theme_stylebox_override("panel", tstyle)
	_top_bar.anchor_right = 1.0
	_top_bar.offset_left = 16
	_top_bar.offset_right = -16
	_top_bar.offset_top = 12
	_ui_root.add_child(_top_bar)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 18)
	_top_bar.add_child(trow)
	var tcol := VBoxContainer.new()
	tcol.add_theme_constant_override("separation", -6)
	tcol.alignment = BoxContainer.ALIGNMENT_CENTER
	var heading := _label("REPLAY", 28, TEXT)
	heading.add_theme_font_override("font", UiStyle.heavy_font())
	tcol.add_child(heading)
	_title_sub = _label("", 12, DIM)
	tcol.add_child(_title_sub)
	trow.add_child(tcol)
	_tools = HFlowContainer.new()
	_tools.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tools.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tools.add_theme_constant_override("h_separation", 5)
	_tools.add_theme_constant_override("v_separation", 5)
	trow.add_child(_tools)

	# playback-rate pill, top-centre
	_rate_pill = _pill()
	_rate_pill.anchor_left = 0.5
	_rate_pill.anchor_right = 0.5
	_rate_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_rate_pill.offset_top = 84          # under the top bar (_layout_ui keeps it there)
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
	cam_pill.hide()                     # the top bar's camera button says it now

	# gauges, bottom-left above the timeline
	_gauges = Gauges.new()
	_ui_root.add_child(_gauges)
	_gauges.anchor_top = 1.0
	_gauges.anchor_bottom = 1.0
	_gauges.offset_left = 26
	_gauges.offset_bottom = -198          # clear of the timeline panel's top edge
	_gauges.offset_top = -198 - _gauges.size.y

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
	_hints.offset_bottom = -180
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
	panel.offset_top = -110
	panel.offset_bottom = -16
	_bottom = panel
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN     # the timeline editor makes it taller, upwards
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
	top.add_child(_state_rate)
	# what the marks on the timeline mean
	var legend := HBoxContainer.new()
	legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.alignment = BoxContainer.ALIGNMENT_CENTER
	legend.add_theme_constant_override("separation", 6)
	for item: Array in [[Color("#3d8bff"), "camera cut"], [Color("#4fd6c4"), "keyframe"], [Color("#f2c94c"), "slow-mo"],
			[Color("#ffd166"), "jump"], [Color("#f08a3c"), "in / out marks"], [Color(1, 1, 1, 0.85), "clip join"]]:
		legend.add_child(_dot(item[0]))
		legend.add_child(_label(item[1], 12, DIM))
		var g := Control.new()
		g.custom_minimum_size.x = 8
		legend.add_child(g)
	top.add_child(legend)
	_time_label = _label("", 16, TEXT)
	top.add_child(_time_label)
	col.add_child(top)
	_bar = TimelineBar.new()
	_bar.custom_minimum_size.y = 48
	_bar.seek.connect(func(t: float) -> void:
		_set_playing(false)
		_seek_prog(t, true))
	_bar.key_moved.connect(_key_dragged)
	_bar.key_drag_done.connect(_key_drag_finished)
	_bar.key_clicked.connect(_go_to_key)
	_bar.key_menu.connect(_key_menu)
	_bar.slow_menu.connect(_slow_menu)
	col.add_child(_bar)
	_build_editor(col)
	# the tools, in the top bar: play, camera, edit, then lens / undo / menu on the right. Every
	# button shows its key; J / L (jumps), Shift J / L (keyframes) and Del work without buttons.
	_tool_play = _tool_button("Play", "Play / pause", _toggle_play, "Space")
	_tool_speed = _tool_button("", "Playback speed", _speed_popup, "↑ ↓")
	_tool_group("")
	_tool_cam = _tool_button("", "Pick the camera (C goes through them). In the timeline, click a clip's camera block to give that clip its own.", _camera_popup, "C")
	_tool_fly = _tool_button("Fly cam", "Fly the free camera: mouse to look, W A S D to move, Q E down / up (Tab, Esc or right-click again to stop)", _toggle_fly, "Tab")
	_tool_button("+ Keyframe", "Keep what the camera shows now as a keyframe: the Keyframes camera flies between them (Shift J / L: previous / next)", _add_key, "F")
	_tool_group("")
	_tool_edit = _tool_button("Timeline", "The timeline editor: clips, cameras, slow motion and titles on tracks", _toggle_editor, "T")
	_tool_button("Cut", "From here on, switch to the next camera", func() -> void: _add_cut(), "X")
	_tool_slow = _tool_button("", "Slow motion: press at the start, then again at the end. Right-click it on the timeline to change its speed", _mark_slow, "S")
	_tool_remove = _tool_button("", "Cut a section out of the video: press at the start, then again at the end (Ctrl+Z brings it back)", _mark_remove, "R")
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tools.add_child(spacer)
	_tool_fx = _tool_button("Lens & look", "Lens (fisheye, old cam, phone…), look and picture settings", _toggle_fx_panel)
	_tool_button("Undo", "Undo the last edit", _undo_edit, "Ctrl Z")
	_tool_button("Menu", "Save the clip, videos, photos and every option", func() -> void: _open_menu(), "Esc")
	_build_fx_panel()
	_sync_tools()

	# free / walk camera help, centre-bottom above the timeline
	_pilot_hint = _shadow(_label("", 15, TEXT))
	_pilot_hint.anchor_left = 0.5
	_pilot_hint.anchor_right = 0.5
	_pilot_hint.anchor_top = 1.0
	_pilot_hint.anchor_bottom = 1.0
	_pilot_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pilot_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_pilot_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pilot_hint.offset_bottom = -222
	_pilot_hint.hide()
	_ui_root.add_child(_pilot_hint)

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
	_top_bar.resized.connect(_layout_ui)
	_bottom.resized.connect(_layout_ui)
	_layout_ui.call_deferred()


## What sits between the bars follows their size (the top bar wraps on a narrow window, the
## bottom one grows when the timeline editor opens): the gauges, hints and flying help just above
## the timeline, the speed pill, jump card and toasts just under the top bar.
func _layout_ui() -> void:
	if _top_bar == null or _bottom == null:
		return
	var below := 12.0 + _top_bar.size.y + 10.0
	var above := -(16.0 + _bottom.size.y + 10.0)
	_rate_pill.offset_top = below
	if not _render_child:              # a render sizes the card for its own frame (render_job)
		_card.offset_top = below
	_toast.offset_top = below + 44.0
	_gauges.offset_bottom = above
	_gauges.offset_top = above - _gauges.custom_minimum_size.y
	_hints.offset_bottom = above + 2.0
	_pilot_hint.offset_bottom = above - 30.0


## A small toolbar button (never takes keyboard focus: Space and the arrows stay replay keys),
## with its key in small dim letters on the right.
func _tool_button(text: String, tip: String, action: Callable, key := "", into: Container = null) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip + ("  (%s)" % key if key != "" else "")
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	UiStyle.style_button(b, 14)
	b.custom_minimum_size.y = 28
	# the top bar keeps to one line: its keys are in the tooltips; the timeline's rows show them
	if into == null or into == _tools:
		key = ""
	if key != "":
		var kw := 8.0 + 7.0 * key.length()
		for st: String in ["normal", "disabled", "hover", "focus", "pressed", "hover_pressed"]:
			var sb := b.get_theme_stylebox(st).duplicate() as StyleBoxFlat
			sb.content_margin_right = 10.0 + kw
			sb.content_margin_left = 10.0
			b.add_theme_stylebox_override(st, sb)
		var k := _label(key, 11, Color(UiStyle.INK, 0.5))
		k.add_theme_font_override("font", UiStyle.bold_font())
		k.mouse_filter = Control.MOUSE_FILTER_IGNORE
		k.anchor_left = 1.0
		k.anchor_right = 1.0
		k.anchor_bottom = 1.0
		k.offset_left = -kw - 6.0
		k.offset_right = -6.0
		k.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(k)
	else:
		for st: String in ["normal", "disabled", "hover", "focus", "pressed", "hover_pressed"]:
			var sb := b.get_theme_stylebox(st).duplicate() as StyleBoxFlat
			sb.content_margin_left = 10.0
			sb.content_margin_right = 10.0
			b.add_theme_stylebox_override(st, sb)
	if action.is_valid():
		b.pressed.connect(action)
	(into if into != null else _tools).add_child(b)
	return b


func _tool_group(text: String) -> void:
	if _tools.get_child_count() > 0:
		var gap := Control.new()
		gap.custom_minimum_size.x = 14
		_tools.add_child(gap)
	if text != "":
		var l := _label(text, 11, DIM)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_tools.add_child(l)


func _sync_tools() -> void:
	if _tool_remove == null:
		return
	_set_text(_tool_play, "Pause" if _playing else "Play")
	_set_text(_tool_speed, "Speed x%s" % _rate_text(RATES[_rate_i]))
	_set_text(_tool_cam, "Cam: %s" % CAMERAS[_camera_i])
	_set_text(_tool_fly, "Stop flying" if _pilot else "Fly cam")
	_set_text(_tool_remove, "End cut-out" if _remove_start >= 0.0 else "Cut out")
	_set_text(_tool_edit, "Close timeline" if _editing else "Timeline")
	_set_text(_tool_slow, "End slow-mo" if _slow_start >= 0.0 else "Slow-mo")
	_set_text(_tool_fx, "Lens & look  ·  %s" % LENSES[_lens_i] if _lens_i != 0 else "Lens & look")
	_sync_fx_panel()


static func _set_text(b: Button, t: String) -> void:
	if b.text != t:
		b.text = t


## A list to pick from, opened just above the button that asked for it.
func _popup_list(items: Array, current: int, anchor: Control, picked: Callable) -> void:
	var pm := PopupMenu.new()
	pm.add_theme_font_override("font", UiStyle.bold_font())
	pm.add_theme_font_size_override("font_size", 17)
	for i in items.size():
		pm.add_radio_check_item(String(items[i]), i)
		pm.set_item_checked(i, i == current)
	pm.id_pressed.connect(picked)
	pm.popup_hide.connect(pm.queue_free)
	_overlay.add_child(pm)
	var r := anchor.get_global_rect() if anchor != null else Rect2(_popup_pos, Vector2.ZERO)
	pm.reset_size()
	pm.popup(Rect2i(Vector2i(int(r.position.x), int(r.position.y - pm.size.y - 4)), Vector2i(int(r.size.x), 0)))


func _camera_popup() -> void:
	_popup_list(CAMERAS, _camera_i, _tool_cam, func(i: int) -> void: _set_camera(i))


func _speed_popup() -> void:
	_popup_list(RATES.map(func(r: float) -> String: return "x" + _rate_text(r)), _rate_i, _tool_speed,
		func(i: int) -> void: _rate_i = i)


func _toggle_fly() -> void:
	if _pilot:
		_set_pilot(false)
		return
	if _camera_at(_playhead) not in [CAM_FREE, CAM_WALK, CAM_KEYS]:
		_set_camera(CAM_FREE)
	_set_pilot(true)


# ------------------------------------------------------------------ lens & look panel

func _toggle_fx_panel() -> void:
	_fx_panel.visible = not _fx_panel.visible
	_sync_fx_panel()


func _build_fx_panel() -> void:
	_fx_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_corner_radius_all(8)
	style.set_content_margin_all(14)
	_fx_panel.add_theme_stylebox_override("panel", style)
	_fx_panel.anchor_left = 1.0
	_fx_panel.anchor_right = 1.0
	_fx_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_fx_panel.offset_right = -24
	_fx_panel.offset_top = 124
	_fx_panel.custom_minimum_size.x = 420
	_fx_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	_fx_panel.add_child(col)
	var head := HBoxContainer.new()
	var title := _label("LENS & LOOK", 20, TEXT)
	title.add_theme_font_override("font", UiStyle.heavy_font())
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_b := Button.new()
	close_b.text = "Done"
	close_b.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(close_b, 13, true)
	close_b.pressed.connect(_toggle_fx_panel)
	head.add_child(close_b)
	col.add_child(head)
	_fx_lens_label = _fx_stepper(col, "Lens", func(d: int) -> void: _set_lens(wrapi(_lens_i + d, 0, LENSES.size())))
	_fx_look_label = _fx_stepper(col, "Look", func(d: int) -> void: _set_look(wrapi(_look_i + d, 0, LOOKS.size())))
	col.add_child(_gap(4))
	col.add_child(_label("PICTURE", 11, DIM))
	for sl: Array in FX_SLIDERS:
		_fx_slider(col, sl[0], sl[1], sl[2], sl[3], sl[4])
	_fx_frame_label = _fx_stepper(col, "Frame", func(d: int) -> void:
		_fx.frame = wrapi(int(_fx.frame) + d, 0, FRAMES.size())
		_sync_fx_panel())
	if not OS.has_feature("web"):
		_fx_dof_label = _fx_stepper(col, "Depth of field", func(_d: int) -> void:
			_fx.dof = 1 - int(_fx.dof)
			_sync_fx_panel())
		_fx_slider(col, "blur", "Background blur", 0.0, 1.0, 0.05)
	col.add_child(_gap(4))
	var reset := Button.new()
	reset.text = "Reset to the lens's settings"
	reset.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(reset, 14, true)
	reset.pressed.connect(func() -> void:
		_fx = _lens_preset(_lens_i)
		_sync_fx_panel())
	col.add_child(reset)
	var note := _label("Saved with the clip, and in photos and videos.", 12, DIM)
	col.add_child(note)
	_fx_panel.hide()
	_ui_root.add_child(_fx_panel)


## A row: name, ‹ value ›.
func _fx_stepper(parent: Container, text: String, step: Callable) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var name_l := _label(text, 15, TEXT)
	name_l.custom_minimum_size.x = 150
	row.add_child(name_l)
	var value := _label("", 15, TEXT)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for d: int in [-1, 1]:
		var b := Button.new()
		b.text = "‹" if d < 0 else "›"
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(34, 26)
		UiStyle.style_button(b, 16)
		b.pressed.connect(func() -> void: step.call(d))
		if d > 0:
			row.add_child(value)
		row.add_child(b)
	parent.add_child(row)
	return value


func _fx_slider(parent: Container, key: String, text: String, lo: float, hi: float, step: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var name_l := _label(text, 14, TEXT)
	name_l.custom_minimum_size.x = 150
	row.add_child(name_l)
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = step
	sl.focus_mode = Control.FOCUS_NONE
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.18)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = ORANGE
	sl.add_theme_stylebox_override("slider", track)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", fill)
	row.add_child(sl)
	var v := _label("", 13, DIM)
	v.custom_minimum_size.x = 40
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	sl.value_changed.connect(func(x: float) -> void:
		_fx[key] = x
		v.text = str(snappedf(x, 0.01)))
	parent.add_child(row)
	_fx_controls[key] = [sl, v, row]


func _sync_fx_panel() -> void:
	if _fx_panel == null or not _fx_panel.visible:
		return
	_fx_lens_label.text = "Each camera's own" if _lens_i == 0 else String(LENSES[_lens_i])
	_fx_look_label.text = LOOKS[_look_i]
	_fx_frame_label.text = FRAMES[int(_fx.frame)]
	if _fx_dof_label:
		_fx_dof_label.text = "Focus on the rider" if int(_fx.dof) == 1 else "Off"
	for key: String in _fx_controls:
		var c: Array = _fx_controls[key]
		(c[0] as HSlider).set_value_no_signal(float(_fx[key]))
		(c[1] as Label).text = str(snappedf(float(_fx[key]), 0.01))
	if _fx_controls.has("blur"):
		(_fx_controls["blur"][2] as Control).visible = int(_fx.dof) == 1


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
