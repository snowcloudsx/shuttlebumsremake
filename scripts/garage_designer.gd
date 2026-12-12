class_name GarageDesigner
extends VBoxContainer
## Garage outfit designer: paint straight onto the shirt or trousers artwork layer
## (GarageLook.art). The canvas shows the garment flat, FRONT on the left and BACK on the
## right, over a silhouette of the real mesh; every stroke shows live on the rider.
## Tools: brush, eraser, fill, stickers, text; mirror (left/right symmetry) and undo.

signal finished
signal view_requested(yaw: float)     # Front / Left / Back / Right buttons (garage turns the camera)

enum Tool { BRUSH, ERASE, FILL, STICKER, TEXT }
const TOOL_NAMES := ["Brush", "Eraser", "Fill", "Sticker", "Text"]
const STICKERS := ["Star", "Bolt", "Circle", "Ring", "Chevron", "Heart", "Diamond", "Stripes", "Cross", "Flame"]
const PALETTE := ["#f2f2ef", "#151618", "#d52a1e", "#f06a1d", "#f3c227", "#c6e43a", "#3fa34d",
	"#24b5b0", "#2a7de1", "#1d2f6b", "#7a3fc4", "#e0559b", "#8a5a3b", "#b9bcbf"]
const CANVAS_W := 448.0
const UNDO_MAX := 24

var layer: String
var tool := Tool.BRUSH
var brush := 6.0
var color := Color.html("#d52a1e")
var mirror := true
var sticker := 0
var text := "LOAM"

var _img: Image
var _guide: ImageTexture
var _guide_img: Image
var _js_cb: JavaScriptObject     # keeps the web file-picker callback alive
var _outline: ImageTexture
var _canvas: Control
var _undo: Array[Image] = []
var _last := Vector2(-1, -1)
var _painting := false
var _hover := Vector2(-1, -1)
var _tool_buttons: Array[Button] = []
var _style_button: Callable


func _init(the_layer: String, style_button: Callable) -> void:
	layer = the_layer
	_style_button = style_button


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	GarageLook.get_look()
	_img = GarageLook.art[layer]
	_build()


func _wrap() -> bool:
	return GarageLook.ART[layer].has("wrap")


func _size() -> Vector2i:
	return GarageLook.ART[layer]["size"]


# ------------------------------------------------------------------ UI

func _build() -> void:
	var head := HBoxContainer.new()
	var title := _label("PAINT THE " + {"shirt": "SHIRT", "pants": "TROUSERS", "helmet": "HELMET", "beanie": "BEANIE"}[layer], 13, Color(0.95, 0.47, 0.16))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_btn("‹ Back", func() -> void: finished.emit()))
	add_child(head)
	var views := HBoxContainer.new()
	views.add_theme_constant_override("separation", 4)
	views.add_child(_label("View", 14, Color.WHITE))
	for pair: Array in [["Front", 0.0], ["Left", PI * 0.5], ["Back", PI], ["Right", -PI * 0.5]]:
		var yaw: float = pair[1]
		var b := _btn(pair[0], func() -> void: view_requested.emit(yaw))
		b.custom_minimum_size = Vector2(70, 28)
		views.add_child(b)
	views.add_child(_label("  or paint on the rider", 12, Color(1, 1, 1, 0.5)))
	add_child(views)

	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 4)
	for i in TOOL_NAMES.size():
		var b := _btn(TOOL_NAMES[i], func() -> void: _set_tool(i))
		b.custom_minimum_size = Vector2(86, 32)
		tools.add_child(b)
		_tool_buttons.append(b)
	add_child(tools)

	_canvas = Control.new()
	var sz := _size()
	_canvas.custom_minimum_size = Vector2(CANVAS_W, CANVAS_W * sz.y / sz.x)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.focus_mode = Control.FOCUS_ALL
	_canvas.set_meta("pad_cursor", true)       # Pad: on a controller the left stick moves a pointer, A paints
	_canvas.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_canvas.draw.connect(_draw_canvas)
	_canvas.gui_input.connect(_canvas_input)
	_canvas.mouse_exited.connect(func() -> void:
		_hover = Vector2(-1, -1)
		_canvas.queue_redraw())
	add_child(_canvas)
	_build_guide()

	var opts := HBoxContainer.new()
	opts.add_theme_constant_override("separation", 10)
	opts.add_child(_label("Size", 14, Color.WHITE))
	var sl := HSlider.new()
	sl.min_value = 1.0
	sl.max_value = 40.0
	sl.value = brush
	sl.custom_minimum_size = Vector2(150, 24)
	sl.value_changed.connect(func(v: float) -> void: brush = v)
	opts.add_child(sl)
	var mc := CheckBox.new()
	mc.text = "Mirror L/R"
	mc.button_pressed = mirror
	mc.toggled.connect(func(on: bool) -> void:
		mirror = on
		_canvas.queue_redraw())
	opts.add_child(mc)
	add_child(opts)

	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 5)
	flow.add_theme_constant_override("v_separation", 5)
	var swatches: Array[Button] = []
	var picker := ColorPickerButton.new()
	var pick := func(c: Color) -> void:
		color = c
		picker.color = c
		for b in swatches:
			_swatch(b, b.get_meta("c"), (b.get_meta("c") as Color).is_equal_approx(c))
	for hex: String in PALETTE:
		var b := Button.new()
		b.custom_minimum_size = Vector2(28, 28)
		b.set_meta("c", Color.html(hex))
		_swatch(b, Color.html(hex), Color.html(hex).is_equal_approx(color))
		b.pressed.connect(func() -> void: pick.call(Color.html(hex)))
		flow.add_child(b)
		swatches.append(b)
	picker.custom_minimum_size = Vector2(44, 28)
	picker.color = color
	picker.edit_alpha = false
	picker.text = "+"
	picker.tooltip_text = "Any colour"
	picker.color_changed.connect(func(c: Color) -> void: pick.call(c))
	flow.add_child(picker)
	add_child(flow)

	add_child(_label("Sticker", 14, Color.WHITE))
	var sflow := HFlowContainer.new()
	sflow.add_theme_constant_override("h_separation", 4)
	sflow.add_theme_constant_override("v_separation", 4)
	var sbuttons: Array[Button] = []
	for i in STICKERS.size():
		var b := _btn(STICKERS[i], Callable())
		b.custom_minimum_size = Vector2(0, 28)
		b.pressed.connect(func() -> void:
			sticker = i
			_set_tool(Tool.STICKER)
			for k in sbuttons.size():
				_style_button.call(sbuttons[k], k == i))
		_style_button.call(b, i == sticker)
		sflow.add_child(b)
		sbuttons.append(b)
	add_child(sflow)

	var trow := HBoxContainer.new()
	trow.add_child(_label("Text", 14, Color.WHITE))
	var le := LineEdit.new()
	le.text = text
	le.max_length = 24
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_changed.connect(func(t: String) -> void:
		text = t
		_set_tool(Tool.TEXT))
	trow.add_child(le)
	add_child(trow)

	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 6)
	acts.add_child(_btn("Undo", _do_undo))
	if not _wrap():
		acts.add_child(_btn("Copy front to back", _copy_front))
	acts.add_child(_btn("Clear", func() -> void:
		_push_undo()
		_img.fill(Color(0, 0, 0, 0))
		_changed()))
	add_child(acts)
	if not _wrap() or layer == "beanie":
		var photo := HBoxContainer.new()
		photo.add_theme_constant_override("separation", 6)
		photo.add_child(_label("From a photo", 14, Color.WHITE))
		photo.add_child(_btn("Photo on front", func() -> void: _pick_photo(false)))
		photo.add_child(_btn("Photo on back", func() -> void: _pick_photo(true)))
		add_child(photo)
		add_child(_label("Best: the " + ("beanie" if layer == "beanie" else "garment") + " laid flat on a plain background.", 12, Color(1, 1, 1, 0.5)))
	var hint := _label("Click/drag on the garment · fill on a blank side colours the whole side · Ctrl+Z undo", 12, Color(1, 1, 1, 0.5))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(CANVAS_W, 0)
	add_child(hint)
	_set_tool(tool)


func _set_tool(t: int) -> void:
	tool = t as Tool
	for i in _tool_buttons.size():
		_style_button.call(_tool_buttons[i], i == t)
	if _canvas:
		_canvas.queue_redraw()


func _label(t: String, px: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", c)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.add_theme_font_size_override("font_size", 14)
	if cb.is_valid():
		b.pressed.connect(cb)
	_style_button.call(b, false)
	return b


func _swatch(b: Button, c: Color, on: bool) -> void:
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		var s := StyleBoxFlat.new()
		s.bg_color = c
		s.set_corner_radius_all(4)
		s.set_border_width_all(3 if on else 1)
		s.border_color = Color.WHITE if on else Color(1, 1, 1, 0.2)
		b.add_theme_stylebox_override(st, s)


# ------------------------------------------------------------------ silhouette guide

## Rasterise the garment's own triangles (rest pose, same projection as the shader) so the
## canvas shows exactly where paint lands.
func _build_guide() -> void:
	if _wrap():
		_build_helmet_guide()
		return
	var sz := _size()
	var a: Dictionary = GarageLook.ART[layer]
	var xr: float = a["xr"]
	var y0: float = a["y0"]
	var y1: float = a["y1"]
	var g := Image.create_empty(sz.x, sz.y, false, Image.FORMAT_RGBA8)
	var look := GarageLook.get_look()
	var base := GarageLook.col(look, "top_a" if layer == "shirt" else "bottom_a")
	var fill := Color(base, 1.0)
	if fill.get_luminance() < 0.25:
		fill = fill.lerp(Color(0.45, 0.45, 0.48), 0.45)    # keep dark garments visible on the canvas
	var mesh: ArrayMesh = RiderSkin._mesh if RiderSkin._mesh else RiderSkin.build_mesh()
	var want := RiderSkin.mat(layer)
	for si in mesh.get_surface_count():
		if mesh.surface_get_material(si) != want:
			continue
		var arr := mesh.surface_get_arrays(si)
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var proj := func(i: int, front: bool) -> Vector2:
			var u := clampf((uv[i].x + xr) / (2.0 * xr), 0.0, 1.0)
			u = 0.5 * (1.0 - u) if front else 0.5 + 0.5 * u
			return Vector2(u * sz.x, (y1 - uv[i].y) / (y1 - y0) * sz.y)
		for t in range(0, idx.size(), 3):
			var front := (uv2[idx[t]].x + uv2[idx[t + 1]].x + uv2[idx[t + 2]].x) < 0.0
			_raster_tri(g, proj.call(idx[t], front), proj.call(idx[t + 1], front), proj.call(idx[t + 2], front), fill)
	_guide_img = g
	_guide = ImageTexture.create_from_image(g)
	_outline = ImageTexture.create_from_image(_edges(g))


## Outline of the garment, drawn over the paint so its shape stays visible.
static func _edges(g: Image) -> Image:
	var sz := g.get_size()
	var o := Image.create_empty(sz.x, sz.y, false, Image.FORMAT_RGBA8)
	for y in sz.y:
		for x in sz.x:
			if g.get_pixel(x, y).a < 0.5:
				continue
			var edge := false
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if q.x < 0 or q.y < 0 or q.x >= sz.x or q.y >= sz.y or g.get_pixelv(q).a < 0.5:
					edge = true
					break
			if edge:
				o.set_pixel(x, y, Color(1, 1, 1, 0.55))
	return o


## The lid's shell + visor triangles through RiderSkin.helmet_art_uv (the shader's wrap).
func _build_helmet_guide() -> void:
	if layer == "beanie":
		_build_beanie_guide()
		return
	var sz := _size()
	var g := Image.create_empty(sz.x, sz.y, false, Image.FORMAT_RGBA8)
	var look := GarageLook.get_look()
	var fill := GarageLook.col(look, "fh_shell") if bool(look["fh_shell_on"]) else Color(0.075, 0.115, 0.125)
	fill = fill.lerp(Color(0.5, 0.5, 0.53), 0.4) if fill.get_luminance() < 0.25 else fill
	var accent := GarageLook.col(look, "fh_accent") if bool(look["fh_accent_on"]) else Color.html("#9ccc2a")
	RiderSkin.helmet_material()
	var scene := load(RiderSkin.HELMET_PATH) as PackedScene
	if scene:
		var model: Node3D = scene.instantiate()
		for mi in model.find_children("*", "MeshInstance3D", true, false):
			var nm := String(mi.name)
			if not (nm.begins_with("helmet_low") or nm.begins_with("visor_low")):
				continue
			var col := accent if nm.begins_with("visor") else fill
			var mesh := (mi as MeshInstance3D).mesh
			for si in mesh.get_surface_count():
				var arr := mesh.surface_get_arrays(si)
				var vtx: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
				var uvs := PackedVector2Array()
				uvs.resize(vtx.size())
				for i in vtx.size():
					uvs[i] = RiderSkin.helmet_art_uv(vtx[i]) * Vector2(sz)
				var tri := func(a: int, b: int, c: int) -> void:
					var pa := uvs[a]
					var pb := uvs[b]
					var pc := uvs[c]
					if maxf(maxf(pa.x, pb.x), pc.x) - minf(minf(pa.x, pb.x), pc.x) > sz.x * 0.5:
						return     # straddles the seam at the back
					_raster_tri(g, pa, pb, pc, col)
				if idx.is_empty():
					for t in range(0, vtx.size(), 3):
						tri.call(t, t + 1, t + 2)
				else:
					for t in range(0, idx.size(), 3):
						tri.call(idx[t], idx[t + 1], idx[t + 2])
		model.free()
	_guide_img = g
	_guide = ImageTexture.create_from_image(g)
	_outline = ImageTexture.create_from_image(_edges(g))


static func _raster_tri(img: Image, a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var lo := a.min(b).min(c).floor()
	var hi := a.max(b).max(c).ceil()
	var area := (b - a).cross(c - a)
	if absf(area) < 1e-6:
		return
	for y in range(maxi(int(lo.y), 0), mini(int(hi.y) + 1, h)):
		for x in range(maxi(int(lo.x), 0), mini(int(hi.x) + 1, w)):
			var p := Vector2(x + 0.5, y + 0.5)
			var w0 := (b - p).cross(c - p) / area
			var w1 := (c - p).cross(a - p) / area
			if w0 >= -0.02 and w1 >= -0.02 and 1.0 - w0 - w1 >= -0.02:
				img.set_pixel(x, y, col)


# ------------------------------------------------------------------ canvas

func _scale() -> float:
	return _canvas.size.x / float(_size().x)


func _draw_canvas() -> void:
	var r := Rect2(Vector2.ZERO, _canvas.size)
	_canvas.draw_rect(r, Color(0.07, 0.07, 0.08))
	# checker outside the garment so "nothing there" reads clearly
	var cs := 16.0
	for y in int(ceil(r.size.y / cs)):
		for x in int(ceil(r.size.x / cs)):
			if (x + y) % 2 == 0:
				_canvas.draw_rect(Rect2(x * cs, y * cs, cs, cs), Color(0.1, 0.1, 0.11))
	_canvas.draw_texture_rect(_guide, r, false)
	_canvas.draw_texture_rect(GarageLook.art_tex[layer], r, false)
	_canvas.draw_texture_rect(_outline, r, false)
	var mid := r.size.x * 0.5
	var font := get_theme_default_font()
	if _wrap():
		# unrolled round the head: back | right side | front | left side | back
		for k: int in [1, 2, 3]:
			var x: float = r.size.x * k * 0.25
			_canvas.draw_dashed_line(Vector2(x, 0), Vector2(x, r.size.y), Color(1, 1, 1, 0.35 if k == 2 and mirror else 0.15), 1.0, 6.0)
		var names := ["BACK", "RIGHT SIDE", "FRONT", "LEFT SIDE", "BACK"]
		for k in 5:
			var x: float = r.size.x * k * 0.25
			var w: float = font.get_string_size(names[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			x = clampf(x - w * 0.5, 4.0, r.size.x - w - 4.0)
			_canvas.draw_string(font, Vector2(x, r.size.y - 6), names[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.6))
		_canvas.draw_string(font, Vector2(6, 16), "CROWN", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.45))
	else:
		_canvas.draw_line(Vector2(mid, 0), Vector2(mid, r.size.y), Color(1, 1, 1, 0.35), 2.0)
		if mirror:
			for cx: float in [mid * 0.5, mid * 1.5]:
				_canvas.draw_dashed_line(Vector2(cx, 0), Vector2(cx, r.size.y), Color(1, 1, 1, 0.18), 1.0, 6.0)
		_canvas.draw_string(font, Vector2(8, 18), "FRONT", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.6))
		_canvas.draw_string(font, Vector2(mid + 8, 18), "BACK", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.6))
	_canvas.draw_rect(r, Color(1, 1, 1, 0.25), false, 1.0)
	if _hover.x >= 0.0:
		var rad := brush * _scale()
		if tool == Tool.STICKER:
			rad = brush * 2.5 * _scale()
		if tool != Tool.FILL and tool != Tool.TEXT:
			_canvas.draw_arc(_hover, rad, 0, TAU, 32, Color(1, 1, 1, 0.8), 1.0)


func _canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_hover = mm.position
		if _painting:
			drag_to(mm.position / _scale())
		_canvas.queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_canvas.grab_focus()
			press_at(mb.position / _scale())
		else:
			release()
		_canvas.accept_event()
	elif event is InputEventKey and event.pressed and (event as InputEventKey).ctrl_pressed \
			and (event as InputEventKey).keycode == KEY_Z:
		_do_undo()
		_canvas.accept_event()


## Start a tool action at canvas pixel p (from the canvas or from a click on the rider).
func press_at(p: Vector2) -> void:
	_push_undo()
	match tool:
		Tool.BRUSH, Tool.ERASE:
			_painting = true
			_last = p
			_stroke(p, p)
		Tool.FILL:
			_fill_at(p)
			if mirror:
				_fill_at(_mirror(p))
		Tool.STICKER:
			_sticker_at(p, false)
			if mirror:
				_sticker_at(_mirror(p), true)
		Tool.TEXT:
			_text_at(p)
			return
	_changed()


## Continue a brush/eraser stroke. Points that jump far (across a seam, e.g. round the side
## of the body from front to back) start a new dab instead of drawing a line across.
func drag_to(p: Vector2) -> void:
	if not _painting or (tool != Tool.BRUSH and tool != Tool.ERASE):
		return
	if _last.x < 0.0 or _last.distance_to(p) > maxf(brush * 5.0, 24.0):
		_stroke(p, p)
	else:
		_stroke(_last, p)
	_last = p
	_changed()


func release() -> void:
	_painting = false
	_last = Vector2(-1, -1)


# ------------------------------------------------------------------ painting on the 3D rider

var _pick_tris := PackedVector3Array()    # world-space triangles (3 per)
var _pick_uv := PackedVector2Array()      # canvas pixel per triangle corner (x < 0 = not this layer)


## Snapshot the posed rider (and helmet) as world-space triangles, each corner tagged with
## where it lands on this layer's canvas. Everything else is kept as an occluder.
func build_pick(skin: RiderSkin) -> void:
	_pick_tris.clear()
	_pick_uv.clear()
	if skin == null or not is_instance_valid(skin):
		return
	var sz := Vector2(_size())
	var sk := skin.skeleton
	var rests := RiderSkin.rest_poses()
	var mats: Array[Transform3D] = []
	for i in rests.size():
		mats.append(sk.global_transform * sk.get_bone_global_pose(i) * rests[i].affine_inverse())
	var mesh := skin.mesh_instance.mesh
	var want := RiderSkin.mat(layer) if layer != "helmet" else null
	var knit := layer == "beanie"
	var none := Vector2(-1, -1)
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var vtx: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var ours := want != null and mesh.surface_get_material(si) == want
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if ours else PackedVector2Array()
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2] if ours else PackedVector2Array()
		var world := PackedVector3Array()
		world.resize(vtx.size())
		for i in vtx.size():
			var p := Vector3.ZERO
			for j in 4:
				var wv := wts[i * 4 + j]
				if wv > 0.0:
					p += (mats[bones[i * 4 + j]] * vtx[i]) * wv
			world[i] = p
		for t in range(0, idx.size(), 3):
			var a := idx[t]
			var b := idx[t + 1]
			var c := idx[t + 2]
			_pick_tris.append_array([world[a], world[b], world[c]])
			if ours and knit:
				# the beanie's own UV is the canvas (round the head); not the pom-pom
				var ka := uv[a] * sz
				var kb := uv[b] * sz
				var kc := uv[c] * sz
				if uv2[a].x > 1.5 or maxf(maxf(ka.x, kb.x), kc.x) - minf(minf(ka.x, kb.x), kc.x) > sz.x * 0.5:
					_pick_uv.append_array([none, none, none])
				else:
					_pick_uv.append_array([ka, kb, kc])
			elif ours:
				var front := (uv2[a].x + uv2[b].x + uv2[c].x) < 0.0
				_pick_uv.append_array([_canvas_pt(uv[a], front, sz), _canvas_pt(uv[b], front, sz), _canvas_pt(uv[c], front, sz)])
			else:
				_pick_uv.append_array([none, none, none])
	# the full-face lid: rigid meshes under the head bone
	var helmet := sk.get_node_or_null("Helmet")
	if helmet:
		for mi in helmet.find_children("*", "MeshInstance3D", true, false):
			var m := (mi as MeshInstance3D)
			var ours_h := layer == "helmet" and m.get_surface_override_material(0) == RiderSkin.helmet_material()
			var xf := m.global_transform
			for si in m.mesh.get_surface_count():
				var arr := m.mesh.surface_get_arrays(si)
				var vtx: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
				if idx.is_empty():
					idx = PackedInt32Array(range(vtx.size()))
				for t in range(0, idx.size(), 3):
					var pa := vtx[idx[t]]
					var pb := vtx[idx[t + 1]]
					var pc := vtx[idx[t + 2]]
					_pick_tris.append_array([xf * pa, xf * pb, xf * pc])
					if ours_h:
						var ua := RiderSkin.helmet_art_uv(pa) * sz
						var ub := RiderSkin.helmet_art_uv(pb) * sz
						var uc := RiderSkin.helmet_art_uv(pc) * sz
						if maxf(maxf(ua.x, ub.x), uc.x) - minf(minf(ua.x, ub.x), uc.x) > sz.x * 0.5:
							_pick_uv.append_array([none, none, none])     # straddles the back seam
						else:
							_pick_uv.append_array([ua, ub, uc])
					else:
						_pick_uv.append_array([none, none, none])


func _canvas_pt(rest_xy: Vector2, front: bool, sz: Vector2) -> Vector2:
	var a: Dictionary = GarageLook.ART[layer]
	var xr: float = a["xr"]
	var u := clampf((rest_xy.x + xr) / (2.0 * xr), 0.0, 1.0)
	u = 0.5 * (1.0 - u) if front else 0.5 + 0.5 * u
	return Vector2(u * sz.x, (float(a["y1"]) - rest_xy.y) / (float(a["y1"]) - float(a["y0"])) * sz.y)


## Nearest hit of a ray on the picked rider: canvas pixel if it's this layer, (-1, -1) if the
## ray hits something else first (an arm in front of the shirt...), or null on a miss.
func pick(from: Vector3, dir: Vector3) -> Variant:
	var best := INF
	var best_t := -1
	var best_pt := Vector3.ZERO
	for t in range(0, _pick_tris.size(), 3):
		var hit = Geometry3D.ray_intersects_triangle(from, dir, _pick_tris[t], _pick_tris[t + 1], _pick_tris[t + 2])
		if hit != null:
			var d := from.distance_squared_to(hit)
			if d < best:
				best = d
				best_t = t
				best_pt = hit
	if best_t < 0:
		return null
	if _pick_uv[best_t].x < 0.0:
		return Vector2(-1, -1)
	var a := _pick_tris[best_t]
	var b := _pick_tris[best_t + 1]
	var c := _pick_tris[best_t + 2]
	var bc := Geometry3D.get_triangle_barycentric_coords(best_pt, a, b, c)
	return _pick_uv[best_t] * bc.x + _pick_uv[best_t + 1] * bc.y + _pick_uv[best_t + 2] * bc.z


## Mirror within the same half (front or back): the body's left/right symmetry.
func _mirror(p: Vector2) -> Vector2:
	if _wrap():
		return Vector2(_size().x - p.x, p.y)     # left side <-> right side, about the front
	var half := _size().x * 0.5
	var start := 0.0 if p.x < half else half
	return Vector2(start + half - (p.x - start), p.y)


func _changed() -> void:
	GarageLook.art_changed(layer)
	_canvas.queue_redraw()


func _push_undo() -> void:
	_undo.append(_img.duplicate())
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()


func _do_undo() -> void:
	if _undo.is_empty():
		return
	_img.copy_from(_undo.pop_back())
	_changed()


func _copy_front() -> void:
	_push_undo()
	var sz := _size()
	var half := sz.x / 2
	# the back is seen from behind, so the rider's right flips sides: mirror the front over
	var front := _img.get_region(Rect2i(0, 0, half, sz.y))
	front.flip_x()
	_img.blit_rect(front, Rect2i(0, 0, half, sz.y), Vector2i(half, 0))
	_changed()


# ------------------------------------------------------------------ painting

func _stroke(a: Vector2, b: Vector2) -> void:
	var step := maxf(brush * 0.35, 0.75)
	var n := maxi(1, int(ceil(a.distance_to(b) / step)))
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		_dab(p)
		if mirror:
			_dab(_mirror(p))


func _dab(c: Vector2) -> void:
	var w := _img.get_width()
	var h := _img.get_height()
	var r := brush
	var erase := tool == Tool.ERASE
	for y in range(maxi(0, int(c.y - r - 1)), mini(h, int(c.y + r + 2))):
		for x in range(maxi(0, int(c.x - r - 1)), mini(w, int(c.x + r + 2))):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a := clampf(r - d + 0.5, 0.0, 1.0)
			if a <= 0.0:
				continue
			_put(x, y, a, erase)


func _put(x: int, y: int, a: float, erase: bool) -> void:
	var d := _img.get_pixel(x, y)
	if erase:
		d.a *= 1.0 - a
		_img.set_pixel(x, y, d)
		return
	var oa := a + d.a * (1.0 - a)
	var rgb := (Color(color.r, color.g, color.b) * a + Color(d.r, d.g, d.b) * d.a * (1.0 - a)) / maxf(oa, 1e-4)
	_img.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, oa))


## Flood fill of the region of matching colour under p, kept within that half.
func _fill_at(p: Vector2) -> void:
	var sz := _size()
	var px := Vector2i(clampi(int(p.x), 0, sz.x - 1), clampi(int(p.y), 0, sz.y - 1))
	var half := sz.x / 2
	var x0 := 0 if px.x < half else half
	var x1 := x0 + half
	if _wrap():
		x0 = 0
		x1 = sz.x
	var data := _img.get_data()
	var at := func(x: int, y: int) -> int: return (y * sz.x + x) * 4
	var i0: int = at.call(px.x, px.y)
	var ref := [data[i0], data[i0 + 1], data[i0 + 2], data[i0 + 3]]
	var nc := [int(color.r8), int(color.g8), int(color.b8), 255]
	if ref == nc:
		return
	var same := func(i: int) -> bool:
		if ref[3] < 13:
			return data[i + 3] < 13
		return absi(data[i] - ref[0]) + absi(data[i + 1] - ref[1]) + absi(data[i + 2] - ref[2]) < 40 \
			and absi(data[i + 3] - ref[3]) < 40
	var seen := PackedByteArray()
	seen.resize(sz.x * sz.y)
	var stack := PackedInt32Array([px.y * sz.x + px.x])
	seen[px.y * sz.x + px.x] = 1
	while not stack.is_empty():
		var k: int = stack[stack.size() - 1]
		stack.remove_at(stack.size() - 1)
		var i := k * 4
		data[i] = nc[0]
		data[i + 1] = nc[1]
		data[i + 2] = nc[2]
		data[i + 3] = 255
		var x := k % sz.x
		var y := k / sz.x
		for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx := x + o.x
			var ny := y + o.y
			if nx < x0 or nx >= x1 or ny < 0 or ny >= sz.y:
				continue
			var nk := ny * sz.x + nx
			if seen[nk] == 0 and same.call(nk * 4):
				seen[nk] = 1
				stack.append(nk)
	_img.set_data(sz.x, sz.y, false, Image.FORMAT_RGBA8, data)


func _sticker_at(c: Vector2, flipped: bool) -> void:
	var s := brush * 2.5
	var poly := _sticker_poly(sticker)
	if flipped:
		for i in poly.size():
			poly[i].x = -poly[i].x
	var w := _img.get_width()
	var h := _img.get_height()
	for y in range(maxi(0, int(c.y - s - 1)), mini(h, int(c.y + s + 2))):
		for x in range(maxi(0, int(c.x - s - 1)), mini(w, int(c.x + s + 2))):
			var cov := 0.0
			for sub: Vector2 in [Vector2(0.25, 0.25), Vector2(0.75, 0.25), Vector2(0.25, 0.75), Vector2(0.75, 0.75)]:
				var u := (Vector2(x, y) + sub - c) / s
				if _inside(sticker, u, poly):
					cov += 0.25
			if cov > 0.0:
				_put(x, y, cov, false)


## Sticker outline in unit coords (x right, y down), or empty for the implicit shapes.
static func _sticker_poly(i: int) -> PackedVector2Array:
	match STICKERS[i]:
		"Star":
			var p := PackedVector2Array()
			for k in 10:
				var a := -PI * 0.5 + k * PI / 5.0
				var r := 1.0 if k % 2 == 0 else 0.42
				p.append(Vector2(cos(a), sin(a)) * r)
			return p
		"Bolt":
			return PackedVector2Array([Vector2(0.15, -1), Vector2(-0.55, 0.12), Vector2(-0.02, 0.12),
				Vector2(-0.2, 1), Vector2(0.55, -0.18), Vector2(0.05, -0.18), Vector2(0.32, -1)])
		"Chevron":
			return PackedVector2Array([Vector2(-1, -0.55), Vector2(0, 0.25), Vector2(1, -0.55),
				Vector2(1, 0.05), Vector2(0, 0.85), Vector2(-1, 0.05)])
		"Flame":
			return PackedVector2Array([Vector2(0, 1), Vector2(-0.6, 0.6), Vector2(-0.55, -0.1), Vector2(-0.3, 0.15),
				Vector2(-0.25, -0.55), Vector2(0.0, -0.2), Vector2(0.12, -1), Vector2(0.45, -0.35),
				Vector2(0.5, 0.05), Vector2(0.62, 0.55)])
	return PackedVector2Array()


static func _inside(i: int, u: Vector2, poly: PackedVector2Array) -> bool:
	match STICKERS[i]:
		"Circle":
			return u.length() <= 1.0
		"Ring":
			var l := u.length()
			return l <= 1.0 and l >= 0.68
		"Heart":
			var q := Vector2(u.x, -u.y + 0.15) * 1.25
			return pow(q.x * q.x + q.y * q.y - 1.0, 3.0) - q.x * q.x * q.y * q.y * q.y <= 0.0
		"Diamond":
			return absf(u.x) + absf(u.y) * 0.8 <= 0.9
		"Stripes":
			return absf(u.x) <= 1.0 and absf(u.y) <= 0.9 and fposmod(u.y + 0.9, 0.72) < 0.36
		"Cross":
			return (absf(u.x) <= 0.3 and absf(u.y) <= 1.0) or (absf(u.y) <= 0.3 and absf(u.x) <= 1.0)
	return Geometry2D.is_point_in_polygon(u, poly)


## Text is rendered by a throwaway SubViewport, then stamped in (and at the mirrored spot,
## unflipped so it still reads).
func _text_at(c: Vector2) -> void:
	if text.strip_edges().is_empty():
		return
	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.size = Vector2i(_size().x, 160)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", int(clampf(brush * 3.0, 10.0, 120.0)))
	l.add_theme_color_override("font_color", color)
	l.position = Vector2(4, 4)
	vp.add_child(l)
	add_child(vp)
	await RenderingServer.frame_post_draw
	var t := vp.get_texture().get_image()
	vp.queue_free()
	t.convert(Image.FORMAT_RGBA8)
	var used := t.get_used_rect()
	if used.size.x <= 0:
		return
	var stamp := t.get_region(used)
	var spots := [c]
	if mirror:
		var m := _mirror(c)
		if m.distance_to(c) > stamp.get_width() * 0.5:
			spots.append(m)
	for p: Vector2 in spots:
		var dst := Vector2i(p) - stamp.get_size() / 2
		_img.blend_rect(stamp, Rect2i(Vector2i.ZERO, stamp.get_size()), dst)
	_changed()


# ------------------------------------------------------------------ photo import

## Open a picture of a real garment (desktop: file dialog; web: the browser's picker).
func _pick_photo(back: bool) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("""
			window._sbPickImage = function (cb) {
				var i = document.createElement('input');
				i.type = 'file';
				i.accept = 'image/png,image/jpeg,image/webp';
				i.onchange = function () {
					var f = i.files[0];
					if (!f) return;
					var r = new FileReader();
					r.onload = function () {
						var s = r.result;
						cb(s.substring(s.indexOf(',') + 1), f.type);
					};
					r.readAsDataURL(f);
				};
				i.click();
			};""", true)
		_js_cb = JavaScriptBridge.create_callback(func(args: Array) -> void:
			var img := _decode_photo(Marshalls.base64_to_raw(str(args[0])), str(args[1]))
			if img:
				apply_photo(img, back))
		JavaScriptBridge.get_interface("window")._sbPickImage(_js_cb)
		return
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.use_native_dialog = true
	fd.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
	fd.title = "Pick a photo of the " + ("back" if back else "front")
	fd.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(fd)
	fd.file_selected.connect(func(path: String) -> void:
		var img := Image.load_from_file(path)
		if img and not img.is_empty():
			apply_photo(img, back)
		fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	fd.popup_centered(Vector2i(900, 600))


static func _decode_photo(bytes: PackedByteArray, mime: String) -> Image:
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if mime.contains("png"):
		err = img.load_png_from_buffer(bytes)
	elif mime.contains("webp"):
		err = img.load_webp_from_buffer(bytes)
	else:
		err = img.load_jpg_from_buffer(bytes)
	return img if err == OK else null


## Copy a garment photo onto the front (or back) half: cut the garment out of its
## background, stretch it onto the in-game silhouette, and fill the rest with its main
## colour. A blank back also gets that colour, so a single front photo makes a whole top.
## The beanie's guide: its crown and cuff triangles in their own UV (crown in the body
## colour, cuff in the cuff colour when it contrasts).
func _build_beanie_guide() -> void:
	var sz := _size()
	var g := Image.create_empty(sz.x, sz.y, false, Image.FORMAT_RGBA8)
	var look := GarageLook.get_look()
	var lift := func(c: Color) -> Color: return c.lerp(Color(0.5, 0.5, 0.53), 0.4) if c.get_luminance() < 0.25 else c
	var body: Color = lift.call(GarageLook.col(look, "beanie_a"))
	var cuff: Color = lift.call(GarageLook.col(look, "beanie_b")) if int(look["beanie_pattern"]) == 1 else body
	var mesh: ArrayMesh = RiderSkin._mesh if RiderSkin._mesh else RiderSkin.build_mesh()
	var want := RiderSkin.mat("beanie")
	for si in mesh.get_surface_count():
		if mesh.surface_get_material(si) != want:
			continue
		var arr := mesh.surface_get_arrays(si)
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, idx.size(), 3):
			var a := idx[t]
			var b := idx[t + 1]
			var c := idx[t + 2]
			if uv2[a].x > 1.5:
				continue                                   # pom-pom
			var pa := uv[a] * Vector2(sz)
			var pb := uv[b] * Vector2(sz)
			var pc := uv[c] * Vector2(sz)
			if maxf(maxf(pa.x, pb.x), pc.x) - minf(minf(pa.x, pb.x), pc.x) > sz.x * 0.5:
				continue
			_raster_tri(g, pa, pb, pc, cuff if (uv[a].y + uv[b].y + uv[c].y) / 3.0 > RiderSkin.BEANIE_CUFF_V else body)
	_guide_img = g
	_guide = ImageTexture.create_from_image(g)
	_outline = ImageTexture.create_from_image(_edges(g))


## A photo of a real beanie, wrapped round: the front photo across the front half of the
## canvas (back for a back photo), each row stretched from the beanie's left edge to its right;
## the crown takes the top of the photo. The other half, if still blank, takes the main colour.
func _beanie_photo(img: Image, mask: PackedByteArray, box: Rect2i, main: Color, back: bool) -> void:
	var w := img.get_width()
	var sz := _size()
	var quarter := sz.x / 4
	const TOP := 0.14            # the crown above what a photo from the front shows
	var row_span := func(py: int) -> Vector2i:
		for d in box.size.y:
			for yy: int in [py - d, py + d]:
				if yy < box.position.y or yy >= box.end.y:
					continue
				var x0 := -1
				var x1 := -1
				for x in range(box.position.x, box.end.x):
					if mask[yy * w + x] == 1:
						if x0 < 0:
							x0 = x
						x1 = x
				if x0 >= 0:
					return Vector2i(x0, x1)
		return Vector2i(box.position.x, box.end.x - 1)
	for cy in sz.y:
		var f := float(cy) / float(sz.y - 1)
		var py := box.position.y + int(clampf((f - TOP) / (1.0 - TOP), 0.0, 1.0) * float(box.size.y - 1))
		var span: Vector2i = row_span.call(py)
		for k in quarter * 2:
			var t := float(k) / float(quarter * 2 - 1)
			var px := clampi(int(lerpf(span.x, span.y, t)), 0, w - 1)
			var c := img.get_pixel(px, py)
			if mask[py * w + px] != 1:
				c = main
			var cx := (quarter + k) if not back else (3 * quarter + k) % sz.x
			_img.set_pixel(cx, cy, Color(c, 1.0))
	# the other half: the beanie's main colour where nothing is drawn yet
	for cy in sz.y:
		for k in quarter * 2:
			var cx := (3 * quarter + k) % sz.x if not back else quarter + k
			if _img.get_pixel(cx, cy).a < 0.05:
				_img.set_pixel(cx, cy, Color(main, 1.0))
	_changed()


func apply_photo(src: Image, back: bool) -> void:
	var img := src.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var long_side := maxi(img.get_width(), img.get_height())
	if long_side > 384:
		var k := 384.0 / long_side
		img.resize(maxi(1, int(img.get_width() * k)), maxi(1, int(img.get_height() * k)), Image.INTERPOLATE_BILINEAR)
	var w := img.get_width()
	var h := img.get_height()
	var mask := _garment_mask(img)
	var box := Rect2i()
	var first := true
	for y in h:
		for x in w:
			if mask[y * w + x] == 1:
				var r := Rect2i(x, y, 1, 1)
				box = r if first else box.merge(r)
				first = false
	if first:
		return
	var main := _main_colour(img, mask)

	_push_undo()
	if layer == "beanie":
		_beanie_photo(img, mask, box, main, back)
		return
	var sz := _size()
	var half := sz.x / 2
	var x0 := half if back else 0
	# the garment's extent on this half of the canvas
	var gbox := Rect2i()
	var gfirst := true
	for y in sz.y:
		for x in range(x0, x0 + half):
			if _guide_img.get_pixel(x, y).a > 0.5:
				var r := Rect2i(x, y, 1, 1)
				gbox = r if gfirst else gbox.merge(r)
				gfirst = false
	if gfirst:
		gbox = Rect2i(x0, 0, half, sz.y)
	# Fit: top to bottom by the garment's height; across by its torso width (the lower half,
	# below the sleeves) about its centre line, so prints keep their proportions. Where the
	# photo's shape and the model's differ (sleeves, neckline, hem) a pixel that would land
	# off the garment takes the nearest garment pixel in that row: background is never sampled.
	var rx0 := PackedInt32Array()
	var rx1 := PackedInt32Array()
	rx0.resize(h)
	rx1.resize(h)
	for y in h:
		rx0[y] = -1
		rx1[y] = -1
		for x in w:
			if mask[y * w + x] == 1:
				if rx0[y] < 0:
					rx0[y] = x
				rx1[y] = x
	var g0 := PackedInt32Array()
	var g1 := PackedInt32Array()
	g0.resize(sz.y)
	g1.resize(sz.y)
	for y in sz.y:
		g0[y] = -1
		g1[y] = -1
		for x in range(x0, x0 + half):
			if _guide_img.get_pixel(x, y).a > 0.5:
				if g0[y] < 0:
					g0[y] = x
				g1[y] = x
	var torso := func(a0: PackedInt32Array, a1: PackedInt32Array, from: int, to: int) -> Vector2:
		var ws := []
		var cs := []
		for y in range(from, to):
			if a0[y] >= 0:
				ws.append(a1[y] - a0[y] + 1)
				cs.append((a0[y] + a1[y] + 1) * 0.5)
		if ws.is_empty():
			return Vector2(-1, -1)
		ws.sort()
		cs.sort()
		return Vector2(float(ws[ws.size() / 2]), float(cs[cs.size() / 2]))
	var tp: Vector2 = torso.call(rx0, rx1, box.position.y + box.size.y / 2, box.end.y)
	var tg: Vector2 = torso.call(g0, g1, gbox.position.y + gbox.size.y / 2, gbox.end.y)
	var scale_x := tp.x / tg.x if tp.x > 0 and tg.x > 0 else float(box.size.x) / gbox.size.x
	if tp.x <= 0 or tg.x <= 0:
		tp.y = box.get_center().x
		tg.y = gbox.get_center().x
	for y in sz.y:
		var gx0 := g0[y]
		var py := -1
		if gx0 >= 0:
			var v := (y - gbox.position.y + 0.5) / gbox.size.y
			var want_y := clampi(box.position.y + int(v * box.size.y), 0, h - 1)
			for d in h:                          # nearest photo row that has garment in it
				if want_y - d >= 0 and rx0[want_y - d] >= 0:
					py = want_y - d
					break
				if want_y + d < h and rx0[want_y + d] >= 0:
					py = want_y + d
					break
		for x in range(x0, x0 + half):
			var c := main
			if py >= 0:
				var px := clampi(int(tp.y + (x + 0.5 - tg.y) * scale_x), 0, w - 1)
				var hit := -1
				for d in w:
					if px - d >= 0 and mask[py * w + px - d] == 1:
						hit = px - d
						break
					if px + d < w and mask[py * w + px + d] == 1:
						hit = px + d
						break
				if hit >= 0:
					c = img.get_pixel(hit, py)
			_img.set_pixel(x, y, Color(c, 1.0))
	if not back:
		var other := _img.get_region(Rect2i(half, 0, half, sz.y))
		if other.is_invisible():
			_img.fill_rect(Rect2i(half, 0, half, sz.y), Color(main, 1.0))
	_changed()


## 1 = garment, 0 = background. The background is flooded in from the picture's edges, step
## by step through pixels that change only gently from their neighbour and stay within reach
## of the edge colour: that follows lighting gradients and soft drop shadows (which a plain
## "close to the edge colour" test kept as garment, showing as a grey / white band on the
## model) but stops at the garment's sharp edge. Patches of background colour enclosed by
## the garment are kept (they're usually a white logo or print, not background). The result
## is shrunk by a couple of pixels so the anti-aliased fringe of the edge doesn't come along. If no background is found (a
## close-up), the whole picture is the garment.
static func _garment_mask(img: Image) -> PackedByteArray:
	var w := img.get_width()
	var h := img.get_height()
	var border: Array[Color] = []
	for x in range(0, w, maxi(1, w / 40)):
		border.append(img.get_pixel(x, 0))
		border.append(img.get_pixel(x, h - 1))
	for y in range(0, h, maxi(1, h / 40)):
		border.append(img.get_pixel(0, y))
		border.append(img.get_pixel(w - 1, y))
	# median of each channel is robust to a bit of garment touching the edge
	var ch := [[], [], []]
	for c in border:
		ch[0].append(c.r)
		ch[1].append(c.g)
		ch[2].append(c.b)
	for a: Array in ch:
		a.sort()
	var bg := Vector3(ch[0][ch[0].size() / 2], ch[1][ch[1].size() / 2], ch[2][ch[2].size() / 2])
	var px := PackedVector3Array()
	px.resize(w * h)
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			px[y * w + x] = Vector3(c.r, c.g, c.b)
	const STEP := 0.075        # neighbour-to-neighbour change allowed inside the background
	const REACH := 0.42        # how far from the edge colour the background may drift (shadows)
	const NEAR := 0.16         # plain background colour (seeds, enclosed patches)
	var mask := PackedByteArray()
	mask.resize(w * h)
	mask.fill(1)
	var stack := PackedInt32Array()
	for k in w * h:
		var x := k % w
		var y := k / w
		if (x == 0 or y == 0 or x == w - 1 or y == h - 1) and px[k].distance_to(bg) < NEAR:
			mask[k] = 0
			stack.append(k)
	while not stack.is_empty():
		var k: int = stack[stack.size() - 1]
		stack.remove_at(stack.size() - 1)
		var x := k % w
		var y := k / w
		var here := px[k]
		for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx := x + o.x
			var ny := y + o.y
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var nk := ny * w + nx
			if mask[nk] == 1 and px[nk].distance_to(here) < STEP and px[nk].distance_to(bg) < REACH:
				mask[nk] = 0
				stack.append(nk)
	var count := 0
	for v in mask:
		count += v
	if count < w * h * 0.05 or count == w * h:
		mask.fill(1)
		return mask
	# shrink by 2 px: drops the half-background fringe along the edge
	for _pass in 2:
		var edge := PackedInt32Array()
		for y in h:
			for x in w:
				var k := y * w + x
				if mask[k] == 1 and ((x > 0 and mask[k - 1] == 0) or (x < w - 1 and mask[k + 1] == 0)
						or (y > 0 and mask[k - w] == 0) or (y < h - 1 and mask[k + w] == 0)):
					edge.append(k)
		for k in edge:
			mask[k] = 0
	return mask


## Most common colour of the garment (coarse histogram, then the average of that bin).
static func _main_colour(img: Image, mask: PackedByteArray) -> Color:
	var w := img.get_width()
	var bins := {}
	for k in mask.size():
		if mask[k] == 0:
			continue
		var c := img.get_pixel(k % w, k / w)
		var key := (int(c.r * 15.99) << 8) | (int(c.g * 15.99) << 4) | int(c.b * 15.99)
		if not bins.has(key):
			bins[key] = [0, Vector3.ZERO]
		bins[key][0] += 1
		bins[key][1] += Vector3(c.r, c.g, c.b)
	var best := -1
	var best_n := 0
	for key: int in bins:
		if bins[key][0] > best_n:
			best_n = bins[key][0]
			best = key
	if best < 0:
		return Color.WHITE
	var avg: Vector3 = bins[best][1] / float(best_n)
	return Color(avg.x, avg.y, avg.z)
