class_name Rewind
extends CanvasLayer
## Rewind while riding: hold the button and the ride runs backwards (the throttle takes it forwards
## again), let go and it backs up one more second, plays that second so you can find the inputs, and
## hands you the bike exactly as it was: speed, lean, spin, gear, suspension. Works after a crash too.
##
## The last KEEP seconds are kept as Marks, one for every frame the replay records: that frame (how
## the bike and rider are drawn), Bike.keep_ride() (how the bike rides) and the camera. While it runs the
## game is paused and the real bike, rider and camera are put where the marks say; nothing is duplicated.
## A reset or a start flag starts afresh (main._place_bike -> clear()).

signal began
signal rode(mark: Mark)              # riding again, from there
signal gave_up                       # back in the crash it was opened from

const RideReplay := preload("res://scripts/ride_replay.gd")
const RideAudio := preload("res://scripts/ride_audio.gd")
const KEEP := 30.0                   # s
const LEAD := 1.0                    # s played before you're riding
const BACKING := 0.32                # s it takes to back up that far
const CRASH_LEAD := 1.6              # s before a crash, if you let go sooner than that
const SLOW := 1.6                    # x real time: how fast it runs back at first ...
const FAST := 5.0                    # ... and held for a while
const CAM_SETTINGS := ["distance", "height", "base_fov", "ride_motion", "trail_look", "accel_motion", "speed_fov",
	"helmet_stability", "orbit_on", "orbit", "orbit_dist", "orbit_shift", "mode", "walls"]


class Mark:
	var frame: RideReplay.Frame
	var ride: Array
	var cam: Array
	var head: Array                  # HeadCam's
	var cam_xf: Transform3D
	var cam_mode := 0
	var fov := 70.0
	var shift := Vector2.ZERO        # the camera's h_offset, v_offset
	var onboard := false
	var placed := false              # the view was changed since: the camera's worked out (_one_view)
	var gear := 0                    # 0: none (no gears), 1: first
	var revs := 0.0
	var air := false


var main: Node
var bike: Bike
var cam: ChaseCam
var replay: RideReplay
var audio: RideAudio
var on := true                       # off in tests

enum { OFF, SCRUB, BACK_UP, PLAY }
var state := OFF
var mark: Mark                       # the one that's showing (the HUD's dials read it)
var _tape: Array[Mark] = []
var _at := 0.0                       # where on it, in marks
var _to := 0.0                       # where you take over
var _from := 0.0                     # where the lead-in starts
var _t := 0.0
var _held := 0.0
var _let_go := false
var _heard := -1
var _crash := -1                     # the first mark of the crash (-1: none)
var _ragdoll: Ragdoll
var _parts: Array[Node3D] = []
var _interp := Node.PHYSICS_INTERPOLATION_MODE_INHERIT
# where the model sits in the bike and the rider in it, as they were when it opened. (_show() has to go by
# these: reading the model's own place back every frame added up, and left the rider behind.)
var _model_at := Transform3D()
var _rider_at := Transform3D()
var _doll_at := Transform3D()
# the camera is placed when a frame's drawn, the bike's recorded on a physics tick a bit later: who it was
# looking at then, and where they were
var _seen: Node3D
var _seen_at := Vector3.ZERO
var _seen_mode := 0

var _root: Control
var _time: Label
var _what: Label
var _keys: HBoxContainer
var _bar: Bar


func _ready() -> void:
	layer = 12
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100           # (after the camera)
	_build()


func active() -> bool:
	return state != OFF


func clear() -> void:
	_tape.clear()
	mark = null


## There's something to go back to.
func ready_to() -> bool:
	return on and state == OFF and _tape.size() > 10


# ------------------------------------------------------------------ recording

## Every physics tick, right after the replay's own.
func record() -> void:
	if not on or state != OFF:
		return
	var f := replay.newest()
	if f == null or (not _tape.is_empty() and _tape[-1].frame == f):
		return
	var m := Mark.new()
	m.frame = f
	if not f.crashed:
		m.ride = bike.keep_ride()
	m.cam = Bike.grab(cam, CAM_SETTINGS)
	m.head = Bike.grab(cam._head)
	m.cam_xf = cam.global_transform
	if cam.mode != ChaseCam.Mode.DRONE and is_instance_valid(_seen) and _seen == _followed():
		m.cam_xf.origin += (_seen.global_position - _seen_at).limit_length(2.0)
	m.cam_mode = _seen_mode          # (a view picked since hasn't placed the camera yet)
	m.fov = cam.fov
	m.shift = Vector2(cam.h_offset, cam.v_offset)
	m.onboard = bool(cam.get_meta("onboard", false))
	m.air = bike.since_ground > 0.08
	if bike.engine and not f.crashed:
		m.gear = bike.engine.gear + 1
		m.revs = bike.engine.revs()
	_tape.append(m)
	if _tape.size() > KEEP / RideReplay.STEP:
		_tape.pop_front()


## Who the camera's on: the bike, or after a crash the rider.
func _followed() -> Node3D:
	return cam.crash_focus if bike.is_crashed and is_instance_valid(cam.crash_focus) else bike


# ------------------------------------------------------------------ rewinding

func open(ragdoll: Ragdoll) -> bool:
	if not ready_to():
		return false
	_ragdoll = ragdoll if is_instance_valid(ragdoll) else null
	_crash = -1
	for i in _tape.size():
		if _tape[i].frame.crashed:
			_crash = i
			break
	if _crash >= 0 and _crash < 8:
		return false                 # (it went wrong right away: nothing to ride from)
	state = SCRUB
	_at = _tape.size() - 1.0
	_held = 0.0
	_let_go = false
	_parts = bike.replay_parts()
	_model_at = bike._v10.transform
	_rider_at = bike.rider.skin.transform
	if _ragdoll and is_instance_valid(_ragdoll.skin):
		_doll_at = _ragdoll.skin.transform
	_one_view()
	_interp = bike.physics_interpolation_mode
	bike.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if bike._shadow:
		bike._shadow.visible = false
	get_tree().paused = true
	audio.set_replaying(true)
	_bar.tape = _tape
	_bar.crash = _crash
	_root.show()
	_prompts()
	_show(0.0)
	began.emit()
	return true


func _process(delta: float) -> void:
	if state == OFF:
		if on:
			_seen = _followed()
			_seen_at = _seen.get_global_transform_interpolated().origin
			_seen_mode = cam.mode
		return
	delta = minf(delta, 0.05)
	match state:
		SCRUB:
			_held += delta
			var rate := -lerpf(SLOW, FAST, smoothstep(0.2, 2.2, _held))
			# (the gas is usually still on from riding: it only takes the tape forwards once it's been let go)
			var gas := Input.get_action_strength("throttle") > 0.3
			_let_go = _let_go or not gas
			if gas and _let_go:
				rate = 1.5
				_held = 0.0
			_at = clampf(_at + rate * delta / RideReplay.STEP, 0.0, _tape.size() - 1.0)
			if not Input.is_action_pressed("rewind"):
				_take_over_at(_at)
		BACK_UP:
			_t += delta
			_at = lerpf(_to, _from, smoothstep(0.0, 1.0, _t / BACKING))
			if _t >= BACKING:
				state = PLAY
				_t = 0.0
				_heard = int(_from)
		PLAY:
			# (not a whole second on the tape: it holds still first)
			_t += delta
			_at = clampf(_to - (LEAD - _t) / RideReplay.STEP, _from, _to)
			_sound(delta)
			if _t >= LEAD:
				_ride()
				return
	_show(delta)


func _input(event: InputEvent) -> void:
	if state == OFF:
		return
	if event.is_action_pressed("rewind"):
		state = SCRUB                # further back
		_held = 0.0
		audio.silence_replay()
	elif event.is_action_pressed("menu_back") or event.is_action_pressed("menu"):
		_never_mind()
	if not (event is InputEventMouseMotion):
		get_viewport().set_input_as_handled()


func _take_over_at(at: float) -> void:
	_to = floorf(at)
	if _crash >= 0:
		if _to >= _crash - 3.0:
			_to = _crash - CRASH_LEAD / RideReplay.STEP
		_to = clampf(_to, 0.0, _crash - 1.0)
	_from = maxf(_to - LEAD / RideReplay.STEP, 0.0)
	_t = 0.0
	state = BACK_UP


## Back to now: riding on from there, or the crash.
func _never_mind() -> void:
	if _crash < 0:
		_take_over_at(_tape.size() - 1.0)
		return
	_at = _tape.size() - 1.0
	_show(0.0)
	bike.rider.visible = false
	if _ragdoll:
		_ragdoll.show()
	_end()
	gave_up.emit()


func _ride() -> void:
	var m := _tape[int(_to)]
	_tape.resize(int(_to) + 1)
	cam.set_cull_mask_value(20, true)
	_end()
	rode.emit(m)                     # (main puts the ragdoll, the race and the rest away)
	bike.ride_from(m.ride)
	if m.placed:                     # (nothing of this view's own from back then: it carries on from where it is)
		cam._head.reset()
		cam._heading = _way(int(_to))
		cam._drone_ready = false
		cam._last_speed = -1.0
	else:
		Bike.put(cam, m.cam)
		Bike.put(cam._head, m.head)
	cam.global_transform = m.cam_xf
	cam.fov = m.fov
	cam.h_offset = m.shift.x
	cam.v_offset = m.shift.y


func _end() -> void:
	state = OFF
	mark = null
	_root.hide()
	audio.set_replaying(false)
	bike._v10.transform = _model_at
	bike.rider.skin.transform = _rider_at
	if is_instance_valid(_ragdoll) and is_instance_valid(_ragdoll.skin):
		_ragdoll.skin.transform = _doll_at
	bike.physics_interpolation_mode = _interp
	bike.reset_physics_interpolation()
	get_tree().paused = false


# ------------------------------------------------------------------ one view all the way

## The way you were going at mark i, level.
func _way(i: int) -> Vector3:
	var a := _tape[maxi(i - 4, 0)].frame.bike_pose.origin
	var b := _tape[mini(i + 4, _tape.size() - 1)].frame.bike_pose.origin
	var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
	if d.length() < 0.25:
		var f := -_tape[i].frame.bike_pose.basis.z
		d = Vector3(f.x, 0.0, f.z)
	return d.normalized() if d.length() > 0.05 else Vector3.FORWARD


## What the camera is held to at mark i: the bike (in the helmet views the rider's head), facing the way you go.
func _held_to(i: int) -> Transform3D:
	var f := _tape[i].frame
	var riding := cam.mode in [ChaseCam.Mode.HELMET, ChaseCam.Mode.CHIN]
	return Transform3D(Basis.looking_at(_way(i)), f.bike_pose * f.head if riding else f.bike_pose.origin)


## The view was changed somewhere on the tape: the part from before that is shown in the view you're in now,
## not in the old one (it cut from one to the other half way, and back again when you took over).
func _one_view() -> void:
	var onboard := cam.mode in [ChaseCam.Mode.HELMET, ChaseCam.Mode.CHIN]
	var off := Transform3D()
	var fov := HeadCam.vfov(cam) if onboard else cam.base_fov
	var known := false
	for i in range(_tape.size() - 1, -1, -1):
		var m := _tape[i]
		if m.frame.crashed:
			continue
		if m.cam_mode == cam.mode and not m.placed:
			off = _held_to(i).affine_inverse() * m.cam_xf
			fov = m.fov
			known = true
			continue
		if not known:                # (changed in the crash, or just now)
			off = _usual_place()
			known = true
		m.cam_xf = _held_to(i) * off
		var p := m.cam_xf.origin
		if not onboard and cam._over_map(p):
			m.cam_xf.origin.y = maxf(p.y, cam.terrain.get_height(p.x, p.z) + 0.5)
		m.cam_mode = cam.mode
		m.fov = fov
		m.shift = Vector2.ZERO
		m.onboard = onboard
		m.placed = true


func _usual_place() -> Transform3D:
	var at := Vector3(0.0, cam.height + 0.45, cam.distance)
	match cam.mode:
		ChaseCam.Mode.HELMET, ChaseCam.Mode.CHIN:
			return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-18.0)), Vector3(0.0, 0.0, 0.05))
		ChaseCam.Mode.HIGH:
			at = Vector3(0.0, 6.6, 3.4)
		ChaseCam.Mode.CLOSE:
			at = Vector3(0.0, 1.25, 1.4)
		ChaseCam.Mode.DRONE:
			at = Vector3(9.0, 3.2, 0.0)
	return Transform3D(Basis.looking_at(Vector3(0.0, 0.8, 0.0) - at), at)


# ------------------------------------------------------------------ showing it

func _show(_delta: float) -> void:
	var i := clampi(int(_at), 0, _tape.size() - 1)
	var a := _tape[i]
	var b := _tape[mini(i + 1, _tape.size() - 1)]
	var w := clampf(_at - i, 0.0, 1.0)
	if a.frame.crashed != b.frame.crashed:
		w = 0.0                      # (the rider lets go there: the bike mustn't move on without them)
	mark = a
	var skin: RiderSkin = bike.rider.skin
	var down := a.frame.crashed
	if down and _ragdoll and is_instance_valid(_ragdoll.skin):
		skin = _ragdoll.skin
	bike.rider.visible = not down
	if _ragdoll:
		_ragdoll.visible = down
	# (the body goes along: its lamp and shadow are on it)
	bike.global_transform = a.frame.bike_pose.interpolate_with(b.frame.bike_pose, w) * _model_at.affine_inverse()
	RideReplay.pose(bike._v10, _parts, skin, a.frame, b.frame, w)
	# (where the view cut, a drone's new angle or into a crash, it cuts here too)
	var cut := a.cam_mode != b.cam_mode or a.onboard != b.onboard or a.cam_xf.origin.distance_to(b.cam_xf.origin) > 4.0
	var cw := 0.0 if cut else w
	cam.global_transform = a.cam_xf.interpolate_with(b.cam_xf, cw)
	cam.fov = lerpf(a.fov, b.fov, cw)
	cam.h_offset = lerpf(a.shift.x, b.shift.x, cw)
	cam.v_offset = lerpf(a.shift.y, b.shift.y, cw)
	cam.set_cull_mask_value(20, not a.onboard)
	if cam._fisheye:
		cam._fisheye.visible = a.onboard and HeadCam.fisheye > 0.001
	if skin == bike.rider.skin:
		skin.set_pov(a.onboard, not bike.moto.is_empty())
	var ago := (_tape.size() - 1.0 - (_at if state == SCRUB else _to)) * RideReplay.STEP
	_time.text = "%.1f s" % ago
	_what.text = "REWIND" if state == SCRUB else "GET READY"
	(_keys.get_parent() as Control).visible = state == SCRUB
	_bar.at = _at
	_bar.to = -1.0 if state == SCRUB else _to
	_bar.lead = clampf(_t / LEAD, 0.0, 1.0) if state == PLAY else 0.0
	_bar.queue_redraw()


func _sound(delta: float) -> void:
	var i := int(_at)
	while _heard < i:
		_heard += 1
		audio.play_events(_tape[_heard].frame.audio, 1.0)
	audio.mix_frame(_tape[i].frame.audio, delta, 1.0)


# ------------------------------------------------------------------ the screen

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.hide()
	add_child(_root)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER_TOP)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.offset_top = 34.0
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 4)
	_root.add_child(col)
	_what = UiStyle.slanted("REWIND", 22, UiStyle.STICKER_TEXT, 4)
	_what.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_what)
	_time = UiStyle.slanted("0.0 s", 46, UiStyle.STICKER_TEXT, 5)
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_time)
	_bar = Bar.new()
	_bar.custom_minimum_size = Vector2(380.0, 30.0)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(_bar)
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", UiStyle.glass())
	strip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(strip)
	_keys = HBoxContainer.new()
	_keys.add_theme_constant_override("separation", 18)
	strip.add_child(_keys)


func _prompts() -> void:
	for c in _keys.get_children():
		c.queue_free()
	var pad := Pad.using_pad
	_keys.add_child(UiStyle.prompt(Keybinds.short("rewind", pad), "Let go to ride"))
	_keys.add_child(UiStyle.prompt(Keybinds.short("throttle", pad), "Forward"))
	_keys.add_child(UiStyle.prompt(Pad.glyphs("B") if pad else "Esc", "Never mind"))


## The tape: the ride as a line that lifts where you were in the air, where you are on it, and where
## you'll take over.
class Bar extends Control:
	var tape: Array[Mark] = []
	var at := 0.0
	var to := -1.0
	var lead := 0.0
	var crash := -1

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var n := tape.size()
		if n < 2:
			return
		var low := size.y - 9.0
		var x := func(i: float) -> float: return i / (n - 1.0) * size.x
		var line := PackedVector2Array()
		var lift := 0.0
		var step := maxi(n / 190, 1)
		for i in range(0, n, step):
			lift = lerpf(lift, 1.0 if tape[i].air else 0.0, 0.45)
			line.append(Vector2(x.call(i), low - lift * 11.0))
		if line.size() < 2:
			return
		draw_polyline(line, UiStyle.STICKER_INK, 8.0, true)
		draw_polyline(line, Color(UiStyle.CREAM, 0.5), 3.0, true)
		var here := clampf(at / (n - 1.0), 0.0, 1.0)
		var gone := line.slice(0, maxi(int(here * (line.size() - 1)) + 1, 2))
		draw_polyline(gone, UiStyle.CREAM, 4.0, true)
		if crash >= 0:
			var c := Vector2(x.call(crash), low)
			for s: float in [-1.0, 1.0]:
				draw_line(c + Vector2(-5.0, -5.0 * s), c + Vector2(5.0, 5.0 * s), UiStyle.STICKER_INK, 6.0, true)
			for s: float in [-1.0, 1.0]:
				draw_line(c + Vector2(-5.0, -5.0 * s), c + Vector2(5.0, 5.0 * s), UiStyle.ACCENT_TEXT, 3.0, true)
		var p: Vector2 = line[clampi(int(here * (line.size() - 1)), 0, line.size() - 1)]
		if to >= 0.0:
			var t: Vector2 = line[clampi(int(to / (n - 1.0) * (line.size() - 1)), 0, line.size() - 1)]
			draw_line(t + Vector2(0, -12), t + Vector2(0, 8), UiStyle.STICKER_INK, 6.0)
			draw_line(t + Vector2(0, -11), t + Vector2(0, 7), UiStyle.CREAM, 3.0)
			draw_arc(p, 11.0, -PI * 0.5, -PI * 0.5 + TAU * lead, 32, UiStyle.STICKER_INK, 6.0, true)
			draw_arc(p, 11.0, -PI * 0.5, -PI * 0.5 + TAU * lead, 32, UiStyle.CREAM, 3.0, true)
		draw_circle(p, 8.0, UiStyle.STICKER_INK, true, -1.0, true)
		draw_circle(p, 6.0, UiStyle.ACCENT, true, -1.0, true)
