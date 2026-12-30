extends RefCounted
## Loam's own parametric sewing templates. All dimensions in metres.
## Each panel has an independent flat pattern, placement, triangles and named
## edges. Seam pairs join edge samples, without merging the render UVs.
const VERSION := 1
const SAVE_PATH := "user://sewn_tops.json"
const COLS := 12
const LOWER := 10
const CAP := 6
const SH := Vector3(0.19, 1.44, 0)
const IDS := ["front", "back", "left_sleeve", "right_sleeve"]
const TITLES := ["Front", "Back", "Left sleeve", "Right sleeve"]
const LIMITS := {"thickness_mm": [1.0, 15.0], "stretch": [0.0, 1.0],
	"width": [0.94, 1.30], "length": [0.90, 1.20], "sleeve": [0.85, 1.25],
	"wind": [0.0, 1.8], "bend": [0.02, 0.30], "damping": [0.0, 0.6], "shoulder": [0.35, 1.0]}
static var revision := 0
static var _saved := {}
static var _loaded := false

var settings: Dictionary
var panels: Array[Dictionary] = []
var seams: Array[Dictionary] = []
var rest := PackedVector3Array() # construction pose, arms horizontal
var flat := PackedVector2Array() # actual pattern coordinates (metres)
var uv_rest := PackedVector3Array() # only for existing paint projection
var part := PackedInt32Array()
var pin := PackedFloat32Array() # collar/shoulder supports only
var triangles := PackedInt32Array()
var links_a := PackedInt32Array()
var links_b := PackedInt32Array()
var links_length := PackedFloat32Array()
var links_kind := PackedByteArray()
var width_multiplier := 1.0

static func defaults(top := 0) -> Dictionary:
	return {"version": VERSION, "top": top, "width": 1.12 if top == 3 else 1.06, "length": 1.08 if top == 3 else 1.0, "sleeve": 1.0,
		"thickness_mm": 5.0, "stretch": 0.15,
		"wind": 1.0, "shoulder": 0.86, "bend": 0.075 if top not in [1, 3] else 0.12, "damping": 0.17,
		"panel_scale": {}, "panel_width": {}, "panel_height": {}, "open_seams": []}

static func validate(data: Variant, top: int) -> Dictionary:
	if not data is Dictionary or data.get("version", -1) != VERSION or data.get("top", -1) != top:
		return {}
	var out := defaults(top)
	if top == 3 and data.get("black_trim", false) == true:
		out.black_trim = true
	for key: String in LIMITS:
		var v: Variant = data.get(key, out[key])
		if not (v is float or v is int) or not is_finite(float(v)):
			return {}
		out[key] = clampf(float(v), LIMITS[key][0], LIMITS[key][1])
	for key in ["panel_scale", "panel_width", "panel_height"]:
		var scales: Variant = data.get(key, {})
		if not scales is Dictionary:
			return {}
		for id: String in IDS:
			var s: Variant = scales.get(id, 1.0)
			if not (s is float or s is int) or not is_finite(float(s)):
				return {}
			out[key][id] = clampf(float(s), 0.90, 1.12)
	# Incomplete garments can be inspected but not worn or saved.
	return out

static func _load_saved() -> void:
	if not _loaded:
		_loaded = true
		if FileAccess.file_exists(SAVE_PATH):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
			if data is Dictionary:
				_saved = data
				if validate(_saved.get("3"), 3).is_empty():
					_saved.erase("3")

static func saved(top: int) -> Dictionary:
	_load_saved()
	var cfg := validate(_saved.get(str(top), defaults(top)), top)
	return cfg if not cfg.is_empty() else defaults(top)

static func has_saved(top: int) -> bool:
	_load_saved()
	return _saved.has(str(top))

func long_sleeves() -> bool:
	return settings.top in [1, 3]

static func wardrobe(top: int) -> String:
	return "user://cloth_wardrobe/%d/" % top

static func designs(top: int) -> PackedStringArray:
	var names := PackedStringArray()
	var dir := wardrobe(top)
	if DirAccess.dir_exists_absolute(dir):
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".json") and FileAccess.file_exists(dir + file.get_basename() + ".png"):
				names.append(file.get_basename())
	return names

static func active_design(top: int) -> String:
	_load_saved()
	var label := str(_saved.get("design_%d" % top, ""))
	return label if label == label.validate_filename() else ""

static func equip(top: int, label: String) -> bool:
	if label.is_empty():
		return save_settings(top, saved(top), "")
	if not designs(top).has(label):
		return false
	var path := wardrobe(top) + label
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path + ".json"))
	if validate(data, top).is_empty() or not valid_skin(Image.load_from_file(path + ".png"), top):
		return false
	return save_settings(top, data, label)

static func save_settings(top: int, data: Dictionary, design: Variant = null) -> bool:
	var cfg := validate(data, top)
	if cfg.is_empty() or not data.get("open_seams", []).is_empty():
		return false
	saved(top)
	var next := _saved.duplicate(true)
	next[str(top)] = cfg
	if design != null:
		next["design_%d" % top] = design
	var f := FileAccess.open(SAVE_PATH + ".tmp", FileAccess.WRITE)
	if not f:
		return false
	f.store_string(JSON.stringify(next, "\t"))
	f.close()
	if DirAccess.rename_absolute(SAVE_PATH + ".tmp", SAVE_PATH) != OK:
		return false
	_saved = next
	revision += 1
	return true

func _init(top := 0, cfg := {}, fit := 30) -> void:
	settings = defaults(top) if cfg.is_empty() else cfg.duplicate(true)
	width_multiplier = float(settings.width) * lerpf(0.96, 1.18, clampf(fit / 100.0, 0, 1))
	_torso(false)
	_torso(true)
	_sleeve(-1)
	_sleeve(1)
	for side in 2:
		var suffix := "L" if side == 0 else "R"
		_sew("Side " + suffix, 0, "side_" + suffix, 1, "side_" + suffix)
		_sew("Shoulder " + suffix, 0, "shoulder_" + suffix, 1, "shoulder_" + suffix)
		_sew("Armhole " + suffix + " / front", 0, "arm_" + suffix, side + 2, "cap_front")
		_sew("Armhole " + suffix + " / back", 1, "arm_" + suffix, side + 2, "cap_back")
		_sew("Sleeve " + suffix, side + 2, "under_a", side + 2, "under_b")

func _add(p: Vector3, q: Vector2, uv: Vector3, id: int, support := 0.0) -> void:
	rest.append(p)
	flat.append(q)
	uv_rest.append(uv)
	part.append(id)
	pin.append(support)

func _edge(a: int, b: int, kind: int) -> void:
	# Structural and shear distances come from the flat sewing pattern.
	# Two-hop bending distances use the pre-curved construction pose.
	var developed := flat[a].distance_to(flat[b])
	var placed := rest[a].distance_to(rest[b])
	# Curved cap and collar require ease; a row projection can be shorter
	# than the physical curved edge. Never cut that edge implausibly short.
	var length := clampf(developed, placed * 0.88, placed * 1.22) if kind != 2 else placed
	links_a.append(a)
	links_b.append(b)
	links_length.append(maxf(length, 0.0001))
	links_kind.append(kind)

func _grid(start: int, w: int, rows: int, flip: bool) -> void:
	for y in rows:
		for x in w:
			var a := start + y * w + x
			if x + 1 < w: _edge(a, a + 1, 0)
			if y + 1 < rows: _edge(a, a + w, 0)
			if x + 2 < w: _edge(a, a + 2, 2)
			if y + 2 < rows: _edge(a, a + 2 * w, 2)
			if x + 1 >= w or y + 1 >= rows:
				continue
			_edge(a, a + w + 1, 1)
			_edge(a + 1, a + w, 1)
			if flip:
				triangles.append_array([a, a + w, a + 1, a + 1, a + w, a + w + 1])
			else:
				triangles.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])

func _ids(start: int, first: int, last: int, stride := 1) -> PackedInt32Array:
	var result := PackedInt32Array()
	for i in range(first, last + 1):
		result.append(start + i * stride)
	return result

func _torso(back: bool) -> void:
	var id := 1 if back else 0
	var s := 1.0 if back else -1.0
	var n := COLS + 1
	var rows := LOWER + CAP + 1
	var start := rest.size()
	var scale := float(settings.panel_scale.get(IDS[id], 1.0))
	var sx := float(settings.panel_width.get(IDS[id], 1.0)) * scale
	var sy := float(settings.panel_height.get(IDS[id], 1.0)) * scale
	var hem := 1.49 - (0.53 if settings.top != 2 else 0.63) * float(settings.length)
	var pit := 1.327
	for r in rows:
		var lower := minf(float(r) / LOWER, 1.0)
		var upper := maxf(float(r - LOWER) / CAP, 0.0)
		var rx := lerpf(0.207 * width_multiplier, 0.202, lower)
		var rz := lerpf(0.147 * width_multiplier, 0.147, lower)
		# Use arc-length sampling in the lower body instead of a compressed angular grid.
		var profile := PackedVector2Array()
		for c in n:
			var u := float(c) / COLS * 2.0 - 1.0
			var a := asin(clampf(u * 0.92, -0.999, 0.999)) / asin(0.92) * PI * 0.5
			var x := lerpf(rx * sin(a), u * 0.202, upper)
			var z := rz * cos(a)
			var rim_z := 0.092 * sin(PI * upper)
			var neck := maxf(0.0, 1.0 - pow(absf(u) / 0.40, 2.0))
			var top_y := 1.512 - (0.058 if not back else 0.026) * neck
			var top_z := 0.063 * sqrt(neck)
			var y := lerpf(hem, pit, lower)
			if r > LOWER:
				y = lerpf(pit, top_y, upper)
				z = lerpf(z, top_z, upper) + rim_z * pow(absf(u), 4.0)
			var p := Vector3(x, y, z * s)
			var support := 0.0
			if r == rows - 1:
				support = 1.0 if absf(u) <= 0.50 else float(settings.shoulder) * (1.0 if absf(u) <= 0.84 else 0.9)
			elif r == rows - 2 and absf(u) <= 0.50:
				support = 0.50
			profile.append(Vector2(x, z))
			_add(p, Vector2.ZERO, p, id, support)
		# Develop each curved horizontal row by walking its arc length. The
		# upper panel tapers toward the shoulder and collar; neckline stays open.
		var acc := PackedFloat32Array([0])
		for c in range(1, n):
			acc.append(acc[c - 1] + profile[c].distance_to(profile[c - 1]))
		for c in n:
			var i := start + r * n + c
			var p := rest[i]
			flat[i] = Vector2((acc[c] - acc[COLS >> 1]) * sx, (p.y - hem) * sy)
	_grid(start, n, rows, back)
	var top := start + (rows - 1) * n
	var edges := {
		"side_L": _ids(start, 0, LOWER, n), "side_R": _ids(start + COLS, 0, LOWER, n),
		"shoulder_L": _ids(top, 0, 3), "shoulder_R": _ids(top, 9, COLS),
		"arm_L": _ids(start, LOWER, rows - 1, n), "arm_R": _ids(start + COLS, LOWER, rows - 1, n),
		"neck": _ids(top, 3, 9), "hem": _ids(start, 0, COLS)}
	panels.append({"id": IDS[id], "name": TITLES[id], "start": start, "count": n * rows, "cols": n, "rows": rows, "edges": edges})

func _sleeve(side: int) -> void:
	var id := 2 if side < 0 else 3
	var suffix := "L" if side < 0 else "R"
	var front: PackedInt32Array = panels[0].edges["arm_" + suffix]
	var back: PackedInt32Array = panels[1].edges["arm_" + suffix]
	var ring := PackedVector3Array()
	for i in front: ring.append(rest[i])
	for j in range(back.size() - 2, -1, -1): ring.append(rest[back[j]])
	var n := ring.size()
	var length := (0.55 if long_sleeves() else 0.217) * float(settings.sleeve)
	var nr := 12 if long_sleeves() else 6
	var scale := float(settings.panel_scale.get(IDS[id], 1.0))
	var sx := float(settings.panel_width.get(IDS[id], 1.0)) * scale
	var sy := float(settings.panel_height.get(IDS[id], 1.0)) * scale
	var start := rest.size()
	var cuff_r := (0.060 if long_sleeves() else 0.083) * sqrt(width_multiplier)
	for r in nr + 1:
		var t := float(r) / nr
		var acc := PackedFloat32Array([0])
		for c in n:
			var a := TAU * c / (n - 1)
			var root := ring[c]
			var cuff := Vector3(side * (SH.x + length), SH.y - cos(a) * cuff_r, -sin(a) * cuff_r)
			var p := root.lerp(cuff, t)
			# Cap rises toward the shoulder; open sleeve is developed into a
			# flat sheet whose two underarm edges become one seam.
			if c > 0:
				acc.append(acc[c - 1] + p.distance_to(rest[rest.size() - 1]))
			var down := Vector3(side * SH.x, SH.y, 0) + Basis(Vector3.BACK, -side * PI / 2.0) * (p - Vector3(side * SH.x, SH.y, 0))
			_add(p, Vector2(acc[c], t * length), down, id)
		for c in n:
			var i := start + r * n + c
			flat[i].x = (flat[i].x - acc[CAP]) * sx
			# A sleeve cap is longer along the top than at its underarm.
			flat[i].y = (t * length + (1.0 - t) * 0.063 * (1.0 + cos(TAU * c / (n - 1))) * 0.5) * sy
	_grid(start, n, nr + 1, side > 0)
	var cap_back := PackedInt32Array()
	for c in range(n - 1, CAP - 1, -1):
		cap_back.append(start + c)
	var edges := {"cap_front": _ids(start, 0, CAP), "cap_back": cap_back,
		"under_a": _ids(start, 0, nr, n), "under_b": _ids(start + n - 1, 0, nr, n),
		"cuff": _ids(start + nr * n, 0, n - 1)}
	panels.append({"id": IDS[id], "name": TITLES[id], "start": start, "count": n * (nr + 1), "cols": n, "rows": nr + 1, "edges": edges})

func _sew(title: String, pa: int, ea: String, pb: int, eb: String) -> void:
	var a: PackedInt32Array = panels[pa].edges[ea]
	var b: PackedInt32Array = panels[pb].edges[eb]
	seams.append({"name": title, "panel_a": pa, "edge_a": ea, "panel_b": pb, "edge_b": eb,
		"a": a, "b": b, "closed": not settings.open_seams.has(title)})

func edge_length(edge: PackedInt32Array) -> float:
	var result := 0.0
	for k in range(1, edge.size()):
		result += flat[edge[k]].distance_to(flat[edge[k - 1]])
	return result

func outline(panel: Dictionary) -> PackedInt32Array:
	var i: int = panel.start
	var w: int = panel.cols
	var h: int = panel.rows
	var out := PackedInt32Array()
	for c in w: out.append(i + c)
	for r in range(1, h): out.append(i + r * w + w - 1)
	for c in range(w - 2, -1, -1): out.append(i + (h - 1) * w + c)
	for r in range(h - 2, 0, -1): out.append(i + r * w)
	return out

## Stable four-island atlas, used by the PNG skin and the pattern view.
## Every panel retains its own UV island even where the seam is welded.
func atlas() -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(flat.size())
	for id in panels.size():
		var panel := panels[id]
		var start: int = panel.start
		var end: int = start + panel.count
		var box := Rect2(flat[start], Vector2.ZERO)
		for i in range(start, end):
			box = box.expand(flat[i])
		var cell := Rect2(0.035 + (id % 2) * 0.5, 0.035 if id < 2 else 0.62, 0.43, 0.53 if id < 2 else 0.34)
		if long_sleeves():
			cell = Rect2(0.035 + (id % 2) * 0.5, 0.035 if id < 2 else 0.53, 0.43, 0.44)
		var k := minf(cell.size.x / maxf(box.size.x, 0.001), cell.size.y / maxf(box.size.y, 0.001))
		var pad := (cell.size - box.size * k) * 0.5
		for i in range(start, end):
			var q := (flat[i] - box.position) * k
			out[i] = cell.position + pad + Vector2(q.x, box.size.y * k - q.y)
	return out

func export_pattern(path: String) -> bool:
	var data := settings.duplicate(true)
	data.open_seams = []
	var details := []
	for panel in panels:
		var vertices := []
		for i in outline(panel):
			vertices.append([flat[i].x, flat[i].y])
		var edges := {}
		for key in panel.edges:
			edges[key] = Array(panel.edges[key])
		details.append({"id": panel.id, "outline_metres": vertices, "vertex_start": panel.start, "vertex_count": panel.count, "edges": edges})
	data["panels"] = details
	var connections := []
	for seam in seams:
		connections.append({"name": seam.name, "side_a": [panels[seam.panel_a].id, seam.edge_a],
			"side_b": [panels[seam.panel_b].id, seam.edge_b]})
	data["seams"] = connections
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	return true

# The stored UVs predate the player-facing template. Reflect the front and
# sleeves in image space so existing saved skins keep their original UVs.
func orient_png(img: Image) -> void:
	var size := img.get_width()
	var split := roundi(size * (0.50 if long_sleeves() else 0.58))
	var half := size / 2
	if half == 0: return
	for id in [0, 2, 3]:
		var rect := Rect2i(0 if id != 3 else size - half, 0 if id == 0 else split,
			half, split if id == 0 else size - split)
		var tile := img.get_region(rect)
		if id != 2: tile.flip_x()
		if id != 0: tile.flip_y()
		img.blit_rect(tile, Rect2i(Vector2i.ZERO, rect.size), rect.position)

# Small bitmap lettering keeps offline exports identical in headless builds.
const GLYPHS := {
	"D":"1e11111111111e", "P":"1e11111e101010",
	"A":"0e11111f111111", "B":"1e11111e11111e", "C":"0f10101010100f",
	"E":"1f10101e10101f", "F":"1f10101e101010", "G":"0f10101711110f",
	"H":"1111111f111111", "I":"1f04040404041f", "K":"11121418141211",
	"L":"1010101010101f", "N":"11191515131111", "O":"0e11111111110e",
	"R":"1e11111e141211", "S":"0f10100e01011e", "T":"1f040404040404",
	"V":"11111111110a04"
}

static func _caption(img: Image, label: String, x: int, y: int) -> void:
	var width := label.length() * 24 - 4
	img.fill_rect(Rect2i(x - width / 2 - 18, y - 8, width + 36, 44), Color("#153e45"))
	x -= width / 2
	for letter in label:
		if letter != " ":
			for row in 7:
				var bits: int = GLYPHS[letter].substr(row * 2, 2).hex_to_int()
				for col in 5:
					if bits & (16 >> col):
						img.fill_rect(Rect2i(x + col * 4, y + row * 4, 4, 4), Color.WHITE)
		x += 24

# The first square retains the original four panels. Guides include 12 px bleed.
const TRIM_BOXES := [Rect2i(64, 2176, 800, 800), Rect2i(960, 2304, 704, 512),
	Rect2i(1736, 2176, 64, 800), Rect2i(1944, 2176, 64, 800)]
const TRIM_NAMES := ["HOOD", "POCKET", "L CORD", "R CORD"]

static func valid_skin(img: Image, top: int) -> bool:
	if not img or img.is_empty() or maxi(img.get_width(), img.get_height()) > 4096:
		return false
	return img.get_width() == img.get_height() or (top == 3 and img.get_height() * 2 == img.get_width() * 3)

func export_png(path: String) -> bool:
	var img := Image.create_empty(2048, 3072 if settings.top == 3 else 2048, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var points := atlas()
	for panel in panels:
		var polygon := PackedVector2Array()
		for i in outline(panel):
			polygon.append(points[i] * 2048.0)
		# Leave a small bleed outside each island for filtered texture sampling.
		for edge in Geometry2D.offset_polygon(polygon, 12.0, Geometry2D.JOIN_ROUND):
			for j in edge.size():
				var a := edge[j]
				var b := edge[(j + 1) % edge.size()]
				var steps := maxi(1, ceili(a.distance_to(b) / 2.0))
				for k in range(steps + 1):
					var q := Vector2i(a.lerp(b, float(k) / steps))
					img.fill_rect(Rect2i(q.x - 2, q.y - 2, 5, 5), Color("#148a91"))
	orient_png(img)
	for id in 4:
		_caption(img, TITLES[id].to_upper(), 512 + (id % 2) * 1024, 16 if id < 2 else (1010 if long_sleeves() else 1200))
	if settings.top == 3:
		for i in TRIM_BOXES.size():
			var box: Rect2i = TRIM_BOXES[i]
			_caption(img, TRIM_NAMES[i], box.get_center().x, 2080)
			img.fill_rect(box.grow(14), Color("#148a91"))
			img.fill_rect(box.grow(10), Color.TRANSPARENT)
	return img.save_png(path) == OK

static func skin_path(top: int) -> String:
	return "user://sewn_skin_%d.png" % top

static func load_skin(top: int) -> Image:
	var label := active_design(top)
	var path := skin_path(top)
	if _saved.has("design_%d" % top):
		if label.is_empty():
			return null
		path = wardrobe(top) + label + ".png"
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if valid_skin(img, top):
		return img
	return null
