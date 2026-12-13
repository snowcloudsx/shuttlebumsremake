extends SceneTree
## One-off asset tool (2026-12-13): takes the Santa Cruz / VPP / V10 markings off the V10 bike
## model's textures and letters "SANTAS SHOES" in the game's own heading font (IBM Plex Sans,
## OFL) instead, in the same places. Run windowed (it renders the text):
##   godot --path . --script tools/rebrand_v10.gd -- <in dir> <out dir>
## <in dir> holds the model's embedded JPEGs by their glTF image names (tools/rebrand_v10.py
## extracts them and packs the results back into assets/v10/v10.glb).

const TEXT := "SANTAS SHOES"
const SKEW := -0.22                       # a little forward lean, like a frame decal

# frame textures (1024): every marking's box. Inside them decal pixels become the frame colour.
# [box, solid]: solid boxes touch none of the frame's black parts, so they're painted over whole
const FRAME_BOXES := [
	[Rect2i(48, 405, 336, 68), true],     # SANTA CRUZ along a tube
	[Rect2i(410, 438, 100, 48), true],    # VPP (mirrored)
	[Rect2i(400, 520, 140, 92), true],    # VPP (sideways) and its marks
	[Rect2i(532, 682, 60, 336), true],    # SANTA CRUZ up a tube
	[Rect2i(612, 745, 52, 160), true],    # the decal's stripes beside it, below the black part
	[Rect2i(612, 676, 52, 69), false],    # ...and where they meet the black part
	[Rect2i(560, 80, 76, 30), true],      # V10 (upside down, tiny)
]
const H_TEXT := Rect2i(54, 413, 322, 52)  # where the new lettering goes: along the tube...
const V_TEXT := Rect2i(541, 690, 42, 320) # ...and up the other (reads bottom to top)
const FRAME_RED := Color(0.835, 0.125, 0.06)
const ORM_BG := Color(1.0, 0.307, 0.19)   # G = roughness of the plain paint
const ORM_DECAL := Color(1.0, 0.56, 0.21) # the decal's (rougher) roughness

var _vp: SubViewport
var _node: Node2D
var _font: Font
var _job := {}
var _frames := 0
var _step := 0
var _in := ""
var _out := ""
var _parts := {}


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	_in = a[0]
	_out = a[1]
	_font = load("res://assets/fonts/IBMPlexSans.ttf")
	var v := FontVariation.new()
	v.base_font = _font
	v.variation_embolden = 0.6
	_font = v
	_vp = SubViewport.new()
	_vp.transparent_bg = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_node = Node2D.new()
	_node.draw.connect(_draw_text)
	_vp.add_child(_node)
	root.add_child(_vp)


## White lettering filling `size` (px), skewed; rendered at 4x and scaled down for clean edges.
func _render(text: String, size: Vector2i) -> void:
	var big := size * 4
	_vp.size = big
	var fs := 200
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var asc := _font.get_ascent(fs) * 0.72           # cap height, roughly
	var k := minf(big.x / (w.x + absf(SKEW) * asc), big.y / asc)
	_job = {"text": text, "fs": fs, "k": k, "asc": asc, "big": big}
	_node.queue_redraw()
	_frames = 0


func _draw_text() -> void:
	if _job.is_empty():
		return
	var k: float = _job["k"]
	var big: Vector2i = _job["big"]
	var asc: float = _job["asc"]
	# the lean pushes the tops of the letters right; the room for it is already in k
	_node.transform = Transform2D(Vector2(k, 0), Vector2(SKEW * k, k), Vector2(0.0, (big.y + asc * k) * 0.5))
	_node.draw_string(_font, Vector2.ZERO, _job["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, _job["fs"], Color.WHITE)


func _grab(size: Vector2i) -> Image:
	var img := _vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	return img


func _process(_d: float) -> bool:
	_frames += 1
	if _frames < 4:
		return false
	match _step:
		0:
			_render(TEXT, H_TEXT.size)
		1:
			_parts["h"] = _grab(H_TEXT.size)
			_render(TEXT, Vector2i(V_TEXT.size.y, V_TEXT.size.x))
		2:
			var v := _grab(Vector2i(V_TEXT.size.y, V_TEXT.size.x))
			v.rotate_90(COUNTERCLOCKWISE)
			_parts["v"] = v
			_render("SANTAS", Vector2i(690, 125))
		3:
			_parts["b1"] = _grab(Vector2i(690, 125))
			_render("SHOES", Vector2i(560, 125))
		4:
			_parts["b2"] = _grab(Vector2i(560, 125))
			_write()
			return true
	_step += 1
	return false


## Paints `mask`'s alpha onto `img` at `at` in `col`.
static func _stamp(img: Image, mask: Image, at: Vector2i, col: Color) -> void:
	for y in mask.get_height():
		for x in mask.get_width():
			var a := mask.get_pixel(x, y).a
			if a <= 0.004:
				continue
			var p := at + Vector2i(x, y)
			img.set_pixelv(p, img.get_pixelv(p).lerp(col, a))


## Average colour of the pixels on a ring just outside `r` that pass `ok` (else `fallback`).
static func _around(img: Image, r: Rect2i, ok: Callable, fallback: Color) -> Color:
	var sum := Color(0, 0, 0, 0)
	var n := 0
	var g := r.grow(3)
	for y in range(g.position.y, g.end.y):
		for x in range(g.position.x, g.end.x):
			if r.has_point(Vector2i(x, y)) or x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var c := img.get_pixel(x, y)
			if ok.call(c):
				sum += c
				n += 1
	return Color(sum.r / n, sum.g / n, sum.b / n) if n > 0 else fallback


func _load(name: String) -> Image:
	var img := Image.load_from_file(_in.path_join(name + ".jpg"))
	img.convert(Image.FORMAT_RGB8)
	return img


func _write() -> void:
	# frame colour: decal pixels (white / pink: green channel up) back to the paint
	var base := _load("frame_M_Frame_BaseColor")
	var orm := _load("M_Frame_orm")
	for box: Array in FRAME_BOXES:
		var r: Rect2i = box[0]
		if box[1]:
			# the paint just around the box (it isn't one exact red all over the texture)
			base.fill_rect(r, _around(base, r, func(c: Color) -> bool: return c.r > 0.5 and c.g < 0.22, FRAME_RED))
			orm.fill_rect(r, _around(orm, r, func(c: Color) -> bool: return c.b < 0.55 and c.g < 0.42, ORM_BG))
			continue
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c := base.get_pixel(x, y)
				if c.g > 0.22:
					base.set_pixel(x, y, FRAME_RED)
				var o := orm.get_pixel(x, y)
				if o.b < 0.55:                          # (pink = the black parts: kept)
					orm.set_pixel(x, y, ORM_BG)
	_stamp(base, _parts["h"], H_TEXT.position, Color.WHITE)
	_stamp(base, _parts["v"], V_TEXT.position, Color.WHITE)
	_stamp(orm, _parts["h"], H_TEXT.position, ORM_DECAL)
	_stamp(orm, _parts["v"], V_TEXT.position, ORM_DECAL)
	base.save_jpg(_out.path_join("frame_M_Frame_BaseColor.jpg"), 0.92)
	orm.save_jpg(_out.path_join("M_Frame_orm.jpg"), 0.92)
	# head badge: plain tan, two lines of black lettering where the old ones were
	var badge := _load("frame_M_SantaCruzBadge_BaseColor")
	var tan := badge.get_pixel(40, 40)
	badge.fill(tan)
	_stamp(badge, _parts["b1"], Vector2i(95, 352), Color.BLACK)
	_stamp(badge, _parts["b2"], Vector2i(215, 505), Color.BLACK)
	badge.save_jpg(_out.path_join("frame_M_SantaCruzBadge_BaseColor.jpg"), 0.92)
	# badge relief: the embossed logo rows replaced by plain brushed rows from lower down
	var nrm := _load("M_SantaCruzBadge_normal")
	var h := nrm.get_height()
	var top := int(h * 0.31)
	var bottom := int(h * 0.66)
	var src := int(h * 0.68)
	for y in range(top, bottom):
		for x in nrm.get_width():
			nrm.set_pixel(x, y, nrm.get_pixel(x, mini(src + (y - top), h - 1)))
	nrm.save_jpg(_out.path_join("M_SantaCruzBadge_normal.jpg"), 0.92)
	print("REBRAND wrote 4 textures to ", _out)
