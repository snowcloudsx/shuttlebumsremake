class_name CareerClip
extends Node
## Lucas's phone: while he's filming (beats 3 and 5) it really films. A second small camera in his
## hands follows you, and the last seconds of what it saw are the clip you review, post and see again
## in Clips. Frames are kept as JPEGs under user://career_clips/<n>/.

const FPS := 12.0
const SIZE := Vector2i(270, 480)
const KEEP := {"pit_line": 6.0, "unit9": 26.0}       # s kept: "trimmed to six seconds" / "the whole line"

var world: CareerWorld
var on := false
var _vp: SubViewport
var _cam: Camera3D
var _ring: Array[PackedByteArray] = []
var _t := 0.0
var _want := false
var _aim := Vector3.ZERO
var _fov := 45.0
var _time := 0.0
var _line := ""


func _init(w: CareerWorld) -> void:
	world = w
	name = "CareerClip"


func _ready() -> void:
	_vp = SubViewport.new()
	_vp.size = SIZE
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.positional_shadow_atlas_size = 0
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.mesh_lod_threshold = 4.0
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.far = 320.0
	_vp.add_child(_cam)


func _process(dt: float) -> void:
	_time += dt
	var p: CareerPerson = (world.people as CareerPeople).lucas if world.people else null
	var line := world._line
	var film: bool = p != null and p.visible and p.pose == "film" and line != "" and not world.foot.active and not world.busy() \
		and world._filming() and DisplayServer.get_name() != "headless" and world.bike.speed > 1.0
	if film and not on:
		_ring.clear()
		_line = line
		_aim = world.bike.global_position
	on = film
	if not on:
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	# hand-held: he's a little behind you, and it shakes
	var at := world.bike.get_global_transform_interpolated().origin + Vector3.UP * 0.5
	_aim = _aim.lerp(at, 1.0 - exp(-7.0 * dt))
	var from := p.head() + p.global_basis * Vector3(0, -0.02, -0.42)
	var d := from.distance_to(_aim)
	_fov = lerpf(_fov, clampf(rad_to_deg(2.0 * atan(5.2 / maxf(d, 1.0))), 14.0, 72.0), 1.0 - exp(-2.5 * dt))
	_cam.fov = _fov
	if d > 0.5:
		var shake := Vector3(sin(_time * 3.1) + 0.5 * sin(_time * 7.7), cos(_time * 2.7) + 0.5 * sin(_time * 6.1), 0) * 0.0035 * d * _fov / 45.0
		_cam.look_at_from_position(from, _aim + shake)
	_t += dt
	if _want:                                            # the frame asked for last time has been drawn
		_want = false
		var img := _vp.get_texture().get_image()
		if img:
			_ring.append(img.save_jpg_to_buffer(0.8))
			while _ring.size() > int(float(KEEP.get(_line, 6.0)) * FPS):
				_ring.pop_front()
	if _t >= 1.0 / FPS:
		_t = fmod(_t, 1.0 / FPS)
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_want = true


## Keeps what's been filmed as clip `n`; how many frames it has.
func keep(n: int) -> int:
	if _ring.is_empty():
		return 0
	var dir := "user://career_clips/%d" % n
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".jpg"):
			DirAccess.remove_absolute(dir.path_join(f))
	for k in _ring.size():
		var f := FileAccess.open(dir.path_join("%04d.jpg" % k), FileAccess.WRITE)
		if f:
			f.store_buffer(_ring[k])
	var got := _ring.size()
	_ring.clear()
	return got


## Clip n's frames as textures (empty: nobody filmed it).
static func frames(n: int) -> Array[ImageTexture]:
	var out: Array[ImageTexture] = []
	var dir := "user://career_clips/%d" % n
	if not DirAccess.dir_exists_absolute(dir):
		return out
	var files := Array(DirAccess.get_files_at(dir))
	files.sort()
	for f: String in files:
		if f.ends_with(".jpg"):
			var img := Image.load_from_file(dir.path_join(f))
			if img:
				out.append(ImageTexture.create_from_image(img))
	return out


## Something that plays it, for the phone: a picture that loops, its length in the corner.
class Player extends TextureRect:
	var shots: Array[ImageTexture] = []
	var t := 0.0

	func _init(n: int, high: float) -> void:
		shots = CareerClip.frames(n)
		expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		clip_contents = true
		custom_minimum_size = Vector2(0, high)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if shots.is_empty():
			var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
			img.fill(Color("#24282c"))
			texture = ImageTexture.create_from_image(img)
			return
		texture = shots[0]
		var secs := maxi(1, roundi(shots.size() / CareerClip.FPS))
		var l := Label.new()
		l.text = "0:%02d" % secs
		l.add_theme_font_override("font", UiStyle.bold_font())
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		l.position = Vector2(10, 8)
		add_child(l)

	func _process(dt: float) -> void:
		if shots.is_empty():
			return
		t = fmod(t + dt, shots.size() / CareerClip.FPS)
		texture = shots[mini(int(t * CareerClip.FPS), shots.size() - 1)]
