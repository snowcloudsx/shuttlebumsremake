extends Node3D
## Records the bike rig and skinned rider at 30 Hz. Playback uses separate visuals
## so scrubbing can't change the live rigid bodies or resume from an old pose.

const STEP := 1.0 / 30.0
const CAPACITY := 30 * 180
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
	var audio: RideAudio.Frame
	var dust: TireDust.Frame

var bike: Bike
var terrain: Terrain
var audio: RideAudio
var active := false

var _frames: Array[Frame] = []
var _retired: Array = []
var _first := 0
var _sample_time := 0.0
var _after_crash := 0.0
var _playhead := 0.0
var _playing := false
var _last_event_index := -1
var _source_parts: Array[Node3D]
var _visual_parts: Array[Node3D] = []
var _visual_bike: Node3D
var _visual_rider: RiderSkin
var _visual_dust: TireDust
var _live_ragdoll: Ragdoll
var _camera: Camera3D
var _overlay: CanvasLayer
var _timeline: HSlider
var _play: Button
var _time_label: Label
var _speed: OptionButton
var _view: OptionButton

signal closed
signal edit_requested(point: Vector3, heading: Vector3, guide: PackedVector3Array)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_source_parts = bike.replay_parts()
	_camera = Camera3D.new()
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_visual_dust = TireDust.new()
	add_child(_visual_dust)
	_build_overlay()


func clear() -> void:
	if _frames.size() > 120:
		_retired.append(_frames)
		_frames = []
	else:
		_frames.clear()
	_first = 0
	_sample_time = 0.0
	_after_crash = 0.0


func has_clip() -> bool:
	return _frames.size() > 1


func record(delta: float, ragdoll: Ragdoll) -> void:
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
	frame.audio = audio.capture_frame()
	frame.dust = bike.capture_dust()
	if _frames.size() < CAPACITY:
		_frames.append(frame)
	else:
		_frames[_first] = frame
		_first = (_first + 1) % CAPACITY


func open(ragdoll: Ragdoll) -> void:
	if active or not has_clip():
		return
	active = true
	_live_ragdoll = ragdoll
	bike.hide()
	if is_instance_valid(_live_ragdoll):
		_live_ragdoll.hide()
	_visual_bike = bike._v10.duplicate(0)
	_visual_bike.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_visual_bike)
	for part in _source_parts:
		_visual_parts.append(_visual_bike.get_node(bike._v10.get_path_to(part)))
	_visual_rider = RiderSkin.new()
	_visual_rider.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_visual_rider)
	_camera.make_current()
	_timeline.max_value = (_frames.size() - 1) * STEP
	_playhead = 0.0
	_last_event_index = -1
	audio.set_replaying(true)
	_set_playing(true)
	_overlay.show()
	_play.grab_focus()
	_apply_frame()


func close() -> void:
	if not active:
		return
	active = false
	audio.set_replaying(false)
	_visual_dust.clear()
	_overlay.hide()
	_visual_bike.hide()
	_visual_rider.hide()
	_visual_bike.queue_free()
	_visual_rider.queue_free()
	_visual_parts.clear()
	bike.show()
	if is_instance_valid(_live_ragdoll):
		_live_ragdoll.show()
	_live_ragdoll = null
	closed.emit()


func _process(delta: float) -> void:
	# A three-minute clip contains thousands of pose and audio snapshots.
	# Release a small batch at a time so restarting a ride doesn't hitch.
	if not _retired.is_empty():
		var clip: Array[Frame] = _retired[0]
		for i in mini(48, clip.size()):
			clip.pop_back()
		if clip.is_empty():
			_retired.pop_front()
	if not active or not _playing:
		return
	var rate: float = [0.25, 0.5, 1.0][_speed.selected]
	_playhead = minf(_playhead + delta * rate, _timeline.max_value)
	var index := mini(floori(_playhead / STEP), _frames.size() - 1)
	var frame := _frames[(_first + index) % CAPACITY]
	_visual_dust.show_contacts(frame.dust.contacts)
	for i in range(_last_event_index + 1, index + 1):
		var event := _frames[(_first + i) % CAPACITY]
		audio.play_events(event.audio, rate)
		for wheel in 2:
			_visual_dust.burst(wheel, event.dust.landings[wheel])
	audio.mix_frame(frame.audio, delta, rate)
	_last_event_index = index
	if _playhead >= _timeline.max_value:
		_set_playing(false)
	_apply_frame()


func _apply_frame() -> void:
	var index := mini(floori(_playhead / STEP), _frames.size() - 1)
	var a := _frames[(_first + index) % CAPACITY]
	var b := _frames[(_first + mini(index + 1, _frames.size() - 1)) % CAPACITY]
	var weight := clampf(_playhead / STEP - index, 0.0, 1.0)
	_visual_bike.global_transform = a.bike_pose.interpolate_with(b.bike_pose, weight)
	var rider_weight := weight if a.crashed == b.crashed else 0.0
	_visual_rider.global_transform = a.rider_pose.interpolate_with(b.rider_pose, rider_weight)
	for i in _visual_parts.size():
		_visual_parts[i].transform = a.parts[i].interpolate_with(b.parts[i], weight)
	for i in a.bones.size():
		_visual_rider.skeleton.set_bone_pose(i, a.bones[i].interpolate_with(b.bones[i], rider_weight))
	var heading := a.heading.lerp(b.heading, weight)
	_set_camera(heading.normalized() if heading.length_squared() > 0.01 else a.heading, a.crashed)
	_timeline.set_value_no_signal(_playhead)
	_time_label.text = "%s / %s     %d km/h" % [
		_clock(_playhead), _clock(_timeline.max_value), roundi(lerpf(a.speed, b.speed, weight) * 3.6)]


func _set_camera(heading: Vector3, crashed: bool) -> void:
	var subject := _visual_bike.global_position + Vector3.UP * 0.65
	if crashed:
		var hips := _visual_rider.global_transform * _visual_rider.skeleton.get_bone_pose(0).origin
		subject += (hips - subject).limit_length(5.0) * 0.45
	var side := heading.cross(Vector3.UP)
	var offset := -heading * 5.0 + Vector3.UP * 1.8
	_camera.fov = 69.0
	match _view.selected:
		1:
			offset = -heading * 3.8 - side * 2.0 - Vector3.UP * 0.25
			_camera.fov = 77.0
		2:
			offset = -side * 7.2 + heading * 1.0 + Vector3.UP * 0.7
			_camera.fov = 57.0
	var eye := subject + offset
	if terrain and subject.y > terrain.get_height(subject.x, subject.z) - 3.0:
		for u in [0.35, 0.65, 1.0]:
			var sample: Vector3 = subject.lerp(eye, u)
			var clearance := terrain.get_height(sample.x, sample.z) + 0.45 - sample.y
			eye.y += maxf(clearance, 0.0) / u
	_camera.global_position = eye
	_camera.look_at(subject + heading * 0.35)


func _set_playing(enabled: bool) -> void:
	_playing = enabled
	_play.text = "Pause" if enabled else "Play"
	if not enabled:
		audio.silence_replay()
		_visual_dust.clear()


func _edit_here() -> void:
	if not active:
		return
	var index := mini(floori(_playhead / STEP), _frames.size() - 1)
	var frame := _frames[(_first + index) % CAPACITY]
	var guide := PackedVector3Array()
	for i in range(maxi(0, index - 90), mini(_frames.size(), index + 91), 2):
		guide.append(_frames[(_first + i) % CAPACITY].bike_pose.origin)
	var point := frame.bike_pose.origin
	var heading := frame.heading
	close()
	edit_requested.emit(point, heading, guide)


func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 10
	add_child(_overlay)
	var panel := PanelContainer.new()
	_overlay.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 18.0
	panel.offset_right = -18.0
	panel.offset_top = -112.0
	panel.offset_bottom = -18.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.09, 0.94)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12.0)
	panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	panel.add_child(column)
	_timeline = HSlider.new()
	_timeline.step = 0.1
	_timeline.custom_minimum_size.y = 24.0
	column.add_child(_timeline)
	_timeline.value_changed.connect(func(value: float) -> void:
		_set_playing(false)
		_playhead = value
		_last_event_index = floori(value / STEP)
		_apply_frame())
	var row := HBoxContainer.new()
	column.add_child(row)
	_play = Button.new()
	_play.custom_minimum_size.x = 72.0
	row.add_child(_play)
	_play.pressed.connect(func() -> void:
		if not _playing and _playhead >= _timeline.max_value:
			_playhead = 0.0
			_last_event_index = -1
		_set_playing(not _playing)
		_apply_frame())
	_speed = OptionButton.new()
	for rate in ["0.25×", "0.5×", "1×"]:
		_speed.add_item(rate)
	_speed.select(2)
	row.add_child(_speed)
	_view = OptionButton.new()
	for view in ["Chase", "Low filmer", "Side track"]:
		_view.add_item(view)
	row.add_child(_view)
	_view.item_selected.connect(func(_index: int) -> void: _apply_frame())
	_time_label = Label.new()
	_time_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_time_label)
	var edit := Button.new()
	edit.text = "Edit here"
	edit.pressed.connect(_edit_here)
	row.add_child(edit)
	var back := Button.new()
	back.text = "Back to pause"
	row.add_child(back)
	back.pressed.connect(close)
	_overlay.hide()


static func _clock(seconds: float) -> String:
	return "%02d:%05.2f" % [floori(seconds / 60.0), fmod(seconds, 60.0)]
