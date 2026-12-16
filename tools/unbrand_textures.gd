extends SceneTree
## One-off asset tool (2026-12-16, for the Steam review): takes the remaining real logos off the bike
## and helmet textures (Fox, Shimano, Burgtec, Maxxis, e*thirteen, Santa Cruz grips, helmet
## stickers). Each logo's pixels are masked and filled in from what's around them.
##   godot --headless --path . --script tools/unbrand_textures.gd -- <out dir>
## Then tools/glb_images.py packs the results into the .glb files.

const V := "res://assets/v10/v10_"
const H := "res://assets/helmet/helmet_2Motocross_Helmet_low2_lambert1_Diffuse.jpg"
const ALL := Rect2(0, 0, 1, 1)
# file -> [[box (share of the texture), rule, threshold, grow px], ...]
const JOBS := {
	V + "rearspring_M_FoxDHX2_BaseColor.jpg": [[Rect2(.585, .33, .15, .14), "box", 0, 0], [Rect2(.55, .62, .07, .09), "box", 0, 0],
		[Rect2(.62, .715, .19, .16), "box", 0, 0], [Rect2(.525, .835, .12, .145), "box", 0, 0]],
	V + "handlebars_M_HandleBars_BaseColor.jpg": [[ALL, "bright", .17, 2]],
	V + "handlebars_M_Stem_BaseColor.jpg": [[Rect2(0.035, 0.25, 0.15, 0.055), "bright", .22, 2], [Rect2(0.57, 0.24, 0.11, 0.06), "bright", .22, 2], [Rect2(0.72, 0.295, 0.105, 0.05), "bright", .22, 2], [Rect2(0.405, 0.425, 0.155, 0.08), "bright", .22, 2], [Rect2(0.695, 0.495, 0.065, 0.17), "bright", .22, 2], [Rect2(0, 0.64, 0.03, 0.18), "bright", .22, 2], [Rect2(0.675, 0.855, 0.08, 0.055), "bright", .22, 2], [Rect2(0.035, 0.1, 0.09, 0.04), "bright", .22, 2]],
	V + "pedals_M_Pedals_BaseColor.jpg": [[Rect2(.43, .19, .24, .085), "bright", .12, 2], [Rect2(.09, .33, .125, .24), "bright", .12, 2],
		[Rect2(0, .30, .06, .10), "bright", .12, 2], [ALL, "colour", .25, 2]],
	V + "seat_M_Seat_BaseColor.jpg": [[ALL, "bright", .33, 2], [ALL, "colour", .25, 2]],
	V + "wheels_M_Wheel_2_BaseColor.jpg": [[ALL, "bright", .38, 4], [ALL, "colour", .18, 4]],
	V + "chainguide_M_Chainguide_BaseColor.jpg": [[ALL, "bright", .17, 2]],
	V + "brake_caliper_M_BrakeCaliper_1_BaseColor.jpg": [[ALL, "dark", .46, 2]],
	V + "brake_lever_M_BrakeLever_BaseColor.jpg": [[Rect2(.05, .575, .15, .08), "dark", .6, 2], [Rect2(.63, .575, .10, .09), "dark", .6, 2]],
	V + "frontshock_M_Fox40_2_BaseColor.jpg": [[ALL, "white", .45, 2]],
	V + "brakes_M_ShimanoBrake_1_BaseColor.jpg": [[ALL, "colour", .08, 2]],
	V + "brakes_M_ShimanoBrake_2_BaseColor.jpg": [[ALL, "bright", .36, 2]],
	H: [[Rect2(.045, .085, .085, .085), "sticker", .22, 8], [Rect2(.09, .125, .085, .07), "sticker", .22, 8], [Rect2(.14, .16, .08, .08), "sticker", .22, 8],
		[Rect2(.49, .175, .075, .07), "sticker", .22, 8], [Rect2(.55, .155, .055, .06), "sticker", .22, 8], [Rect2(.585, .12, .065, .075), "sticker", .22, 8]],
}
# the paint on the fork keeps its block of colour; every decal round it goes black
const FORK := V + "frontshock_M_Fox40_1_BaseColor.jpg"
const FORK_ORM := V + "M_Fox40_1_orm.jpg"
# embossed lettering: plain surface instead
const FLAT := [V + "M_Chain_normal.jpg", V + "M_Chainguide_normal.jpg", V + "M_Fox40_1_normal.jpg"]


func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	for p: String in JOBS:
		var im := _load(p)
		for j: Array in JOBS[p]:
			_clean(im, j[0], j[1], float(j[2]), int(j[3]))
		_save(im, out, p)
	var fork := _load(FORK)
	var orm := _load(FORK_ORM)
	var was := fork.duplicate() as Image
	var paint := func(x: int, y: int) -> bool:
		var c := was.get_pixel(clampi(x, 0, was.get_width() - 1), clampi(y, 0, was.get_height() - 1))
		return Vector3(c.r - .82, c.g - .52, c.b - .36).length() <= .22
	for y in fork.get_height():
		for x in fork.get_width():
			var n := 0                                   # (a lone pixel is a decal's edge, not paint)
			if paint.call(x, y):
				for dy in range(-3, 4):
					for dx in range(-3, 4):
						n += int(paint.call(x + dx, y + dy))
			if n < 22:
				fork.set_pixel(x, y, Color(.02, .02, .02))
			var o := orm.get_pixel(x, y)
			if o.b < .2:                                # (a decal: glossier, not metal)
				orm.set_pixel(x, y, Color(1.0, .3, .45))
	_save(fork, out, FORK)
	_save(orm, out, FORK_ORM)
	for p: String in FLAT:
		var im := _load(p)
		im.fill(Color(.5, .5, 1.0))
		_save(im, out, p)
	quit()


func _load(p: String) -> Image:
	var im := Image.load_from_file(ProjectSettings.globalize_path(p))
	im.convert(Image.FORMAT_RGB8)
	return im


func _save(im: Image, out: String, p: String) -> void:
	im.save_jpg(out.path_join(p.get_file()), 0.93)
	print("UNBRAND ", p.get_file())


func _hit(c: Color, rule: String, k: float) -> bool:
	var hi := maxf(c.r, maxf(c.g, c.b))
	var lo := minf(c.r, minf(c.g, c.b))
	match rule:
		"box": return true
		"bright": return c.get_luminance() > k
		"dark": return c.get_luminance() < k
		"colour": return hi - lo > k
		"white": return lo > k
		"sticker": return c.get_luminance() > k or hi - lo > .30
	return false


func _clean(im: Image, share: Rect2, rule: String, k: float, grow: int) -> void:
	var w := im.get_width()
	var h := im.get_height()
	var r := Rect2i(Vector2i(share.position * Vector2(w, h)), Vector2i(share.size * Vector2(w, h)))
	var mask := PackedByteArray()
	mask.resize(w * h)
	var todo: Array[Vector2i] = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if not _hit(im.get_pixel(x, y), rule, k):
				continue
			for dy in range(-grow, grow + 1):
				for dx in range(-grow, grow + 1):
					var q := Vector2i(clampi(x + dx, 0, w - 1), clampi(y + dy, 0, h - 1))
					if mask[q.y * w + q.x] == 0:
						mask[q.y * w + q.x] = 1
						todo.append(q)
	# from the edge inwards: each pixel takes the average of the neighbours already known
	while not todo.is_empty():
		var done: Array[Vector2i] = []
		var cols: Array[Color] = []
		var rest: Array[Vector2i] = []
		for q in todo:
			var s := Vector3.ZERO
			var n := 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var a := q.x + dx
					var b := q.y + dy
					if a < 0 or b < 0 or a >= w or b >= h or mask[b * w + a] != 0:
						continue
					var c := im.get_pixel(a, b)
					s += Vector3(c.r, c.g, c.b)
					n += 1
			if n == 0:
				rest.append(q)
			else:
				done.append(q)
				cols.append(Color(s.x / n, s.y / n, s.z / n))
		if done.is_empty():
			return
		for i in done.size():
			im.set_pixelv(done[i], cols[i])
			mask[done[i].y * w + done[i].x] = 0
		todo = rest
