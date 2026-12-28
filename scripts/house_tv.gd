class_name HouseTV
extends Node
## The living room TV plays your saved clips (user://replays, ride_replay.gd's files): a puppet bike
## and rider (RemoteRider) ride the recorded line on the real map, and a chase camera in a small
## SubViewport films it onto the screen, with the clip's name in the corner. Only clips from the map
## that's loaded now (the ground has to be there); none of those: House keeps the map pictures.
## Pressing the TV goes to the next clip; after the last one it turns off.

const RideReplay := preload("res://scripts/ride_replay.gd")
const SIZE := Vector2i(640, 360)
const NEAR := 11.0                      # metres from the TV where it's worth rendering

var house: House
var vp: SubViewport
var _cam: Camera3D
var _puppet: RemoteRider
var _title: Label
var _clips: Array = []                  # paths of clips on this map
var _i := -1                            # the clip on now
var _frames: Array = []                 # its packed frames, every run back to back
var _t := 0.0
var _cam_at := Vector3.INF
var map := ""


## Rescans the clips (on entering the house: you may have saved one since). True if any play here.
func refresh(map_title: String) -> bool:
	map = map_title
	_clips.clear()
	for p: String in RideReplay.list_saved():
		var h := RideReplay.read_header(p)
		var m := String(h.get("map", ""))
		if not h.is_empty() and (m == map or m == ""):
			_clips.append(p)
	if _clips.is_empty():
		_stop()
		return false
	if vp == null:
		_build()
	if _i < 0 or _i >= _clips.size():
		next()
	return true


func has_clips() -> bool:
	return not _clips.is_empty()


## The next clip; false after the last one (the TV goes off, and the next press starts again).
func next() -> bool:
	_i += 1
	if _i >= _clips.size():
		_i = -1
		_stop()
		return false
	var f := FileAccess.open_compressed(_clips[_i], FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var d: Variant = f.get_var() if f else null
	_frames.clear()
	if d is Dictionary:
		for run: Dictionary in d.get("runs", []):
			_frames.append_array(run.get("frames", []))
		_title.text = "▶  " + String(d.get("title", "Clip")).to_upper()
	_t = 0.0
	_cam_at = Vector3.INF
	if _frames.size() < 2:
		return next()
	_puppet.visible = true
	return true


func texture() -> Texture2D:
	return vp.get_texture() if vp else null


func _build() -> void:
	vp = SubViewport.new()
	vp.size = SIZE
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.msaa_3d = Viewport.MSAA_2X
	add_child(vp)
	_cam = Camera3D.new()
	_cam.fov = 62.0
	_cam.far = 900.0
	_cam.cull_mask = 0xFFFFF & ~(HouseBuild.UP | House.MIRROR_LAYER)
	vp.add_child(_cam)
	_title = Label.new()
	_title.position = Vector2(18, 12)
	_title.add_theme_font_override("font", UiStyle.bold_font())
	_title.add_theme_font_size_override("font_size", 20)
	_title.add_theme_color_override("font_color", Color.WHITE)
	_title.add_theme_constant_override("outline_size", 6)
	_title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	vp.add_child(_title)
	var rec := Label.new()
	rec.text = "REPLAY"
	rec.position = Vector2(SIZE.x - 110, 12)
	rec.add_theme_font_override("font", UiStyle.bold_font())
	rec.add_theme_font_size_override("font_size", 18)
	rec.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT)
	vp.add_child(rec)
	_puppet = RemoteRider.new()
	add_child(_puppet)
	var look := GarageLook.get_look().duplicate()
	look.erase("name")
	_puppet.build(null, look, "")
	_puppet.set_tag_visible(false)


func _stop() -> void:
	if vp:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _puppet:
		_puppet.visible = false


## Not filming (you left the house, the TV's off or showing pictures): the puppet rides the real
## map, so out there it must not stand on the trail.
func pause() -> void:
	if vp and vp.render_target_update_mode != SubViewport.UPDATE_DISABLED:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _puppet and _puppet.visible:
		_puppet.visible = false


## Every frame from House while the TV is on and showing clips. `near`: you're close enough to see it.
func play(dt: float, near: bool) -> void:
	if _frames.size() < 2 or vp == null:
		return
	if not near:
		pause()
		return
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_puppet.visible = true
	_t += dt
	var f := _t / RideReplay.STEP
	var i := int(f)
	if i >= _frames.size() - 1:
		_t = 0.0                            # loop the clip until you change it
		_cam_at = Vector3.INF
		i = 0
		f = 0.0
	var a: Array = _frames[i]
	var b: Array = _frames[i + 1]
	var w := f - i
	var bike: Transform3D = (a[0] as Transform3D).interpolate_with(b[0], w)
	_puppet.pose([bike, (a[1] as Transform3D).interpolate_with(b[1], w), a[2], a[3]], Vector3.INF)
	# chase camera: behind along the way it's going, up a bit, eased so jumps and crashes read
	var head := Vector3(a[4]) if a.size() > 4 and a[4] is Vector3 else -bike.basis.z
	head.y = 0.0
	head = head.normalized() if head.length_squared() > 0.01 else Vector3.FORWARD
	var want := bike.origin - head * 4.6 + Vector3.UP * 1.9
	_cam_at = want if _cam_at == Vector3.INF else _cam_at.lerp(want, minf(dt * 3.0, 1.0))
	_cam.global_position = _cam_at
	_cam.look_at(bike.origin + Vector3.UP * 0.9 + head * 1.2)
