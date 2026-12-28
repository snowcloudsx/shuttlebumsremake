extends Node
## The ruts further off than RutField's own map reaches (~28 m round the rider): the whole track's
## lines ahead of you, as a coarse map (15 cm a dot) 154 m across. A dot holds how torn up the ground is
## there (0 = untouched), so when a line gets thinner than a pixel it averages to a darker ground
## instead of its lips cancelling its floor. The ground shader only darkens and bares the soil with it.
##
## It wraps like the near one. Only the chunks that changed are redrawn, a couple of times a second:
## you dig under your own wheels, and that's the near map's job.

const PX := 16                    # dots a side for one of RutField's chunks (2.4 m)
const SIDE := 64                  # chunks across
const EVERY := 0.6                # s between uploads
const PER_FRAME := 24             # chunks redrawn in a frame
const DEEP_KEY := Vector2i(1 << 19, 0)

var field: Node                   # the RutField
var _img: Image
var _tex: ImageTexture
var _at := Vector2i(0, 0)         # the lowest chunk on the map
var _shown := Vector2i(1 << 20, 0)       # ... and the one the picture on the graphics card starts at
var _todo := {}                   # chunks to redraw
var _drawn := {}                  # places on the picture that have something on them
var _dirty := false
var _wait := 0.0
static var _dot := PackedByteArray()     # RutField's byte (its first 8 cm) -> how torn up


func _init(f: Node = null) -> void:
	field = f


func _ready() -> void:
	if _dot.is_empty():
		_dot.resize(256)
		for v in 256:
			var h := (v - 128) * 0.08 / 128.0
			_dot[v] = roundi(255.0 * (0.6 * clampf(-h / 0.018, 0.0, 1.0) + 0.4 * clampf(-h / 0.08, 0.0, 1.0) if h < 0.0 else 0.35 * clampf(h / 0.03, 0.0, 1.0)))
	_img = Image.create_empty(PX * SIDE, PX * SIDE, true, Image.FORMAT_L8)
	_tex = ImageTexture.create_from_image(_img)
	RenderingServer.global_shader_parameter_set("rut_far_tex", _tex)
	_show()


func _show() -> void:
	_shown = _at
	RenderingServer.global_shader_parameter_set("rut_far_window", Vector3(_at.x, _at.y, SIDE) * RutField.CELL * RutField.CHUNK)


func clear() -> void:
	_img.fill(Color.BLACK)
	_todo.clear()
	_drawn.clear()
	_dirty = true
	_wait = 0.0


## This chunk's ruts changed.
func mark(k: Vector2i) -> void:
	if k.x - _at.x >= 0 and k.y - _at.y >= 0 and k.x - _at.x < SIDE and k.y - _at.y < SIDE:
		_todo[k] = true


## Keep `at` in the middle.
func follow(at: Vector3) -> void:
	var size := RutField.CELL * RutField.CHUNK
	var want := Vector2i(floori(at.x / size) - SIDE / 2, floori(at.z / size) - SIDE / 2)
	var d := want - _at
	if absi(d.x) < 3 and absi(d.y) < 3:
		return
	var was := _at
	_at = want
	if absi(d.x) >= SIDE / 2 or absi(d.y) >= SIDE / 2:
		_img.fill(Color.BLACK)
		_dirty = _dirty or not _drawn.is_empty()
		_drawn.clear()
		_todo.clear()
		_wait = 0.0
		for k: Vector2i in field._world:
			mark(k)
		return
	for x in range(want.x, want.x + SIDE):
		if x < was.x or x >= was.x + SIDE:
			for z in range(want.y, want.y + SIDE):
				_blank(Vector2i(x, z))
	for z in range(want.y, want.y + SIDE):
		if z < was.y or z >= was.y + SIDE:
			for x in range(want.x, want.x + SIDE):
				_blank(Vector2i(x, z))


## A chunk that's just come onto the map: nothing left there of the one it takes the place of.
func _blank(k: Vector2i) -> void:
	var on := Vector2i(posmod(k.x, SIDE), posmod(k.y, SIDE))
	if _drawn.has(on):
		_drawn.erase(on)
		_img.fill_rect(Rect2i(on * PX, Vector2i(PX, PX)), Color.BLACK)
		_dirty = true
	if field._world.has(k):
		_todo[k] = true


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	var n := 0
	for k: Vector2i in _todo.keys():
		_todo.erase(k)
		if k.x >= _at.x and k.y >= _at.y and k.x < _at.x + SIDE and k.y < _at.y + SIDE and field._world.has(k):
			_draw(k, field._world[k])
			n += 1
			if n >= PER_FRAME:
				return
	if _dirty:
		_dirty = false
		_wait = EVERY
		_img.generate_mipmaps()
		_tex.update(_img)
		_show()
	elif _shown != _at:
		_show()


func _draw(k: Vector2i, cells: PackedByteArray) -> void:
	var on := Vector2i(posmod(k.x, SIDE), posmod(k.y, SIDE))
	if cells.count(128) == cells.size():
		if not _drawn.has(on):
			return
		_drawn.erase(on)
	else:
		_drawn[on] = true
	var small := Image.create_from_data(RutField.CHUNK, RutField.CHUNK, false, Image.FORMAT_L8, cells)
	small.resize(PX, PX, Image.INTERPOLATE_BILINEAR)
	var b := small.get_data()
	for i in b.size():
		b[i] = _dot[b[i]]
	_img.blit_rect(Image.create_from_data(PX, PX, false, Image.FORMAT_L8, b), Rect2i(0, 0, PX, PX), on * PX)
	_dirty = true
