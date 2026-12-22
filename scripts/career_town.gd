class_name CareerTown
extends Node3D
## Arden Falls (career/PLAN.md): every building on CareerMap.LOTS but Evan's shop (CareerShop), with
## the street's lamps, wires, parked cars and yards. A mill town with its mill shut: some windows
## are lit at dusk, some storefronts are papered over.

const WHITE := Color("#d8d4c8")
const TOWN_SIGN := Color("#e4dcc8")

var world: CareerWorld
var _lamps: Array[OmniLight3D] = []
var _lamp_mat: StandardMaterial3D
var _evening := -1


static func create(w: CareerWorld) -> CareerTown:
	var t := CareerTown.new()
	t.name = "CareerTown"
	t.world = w
	t._build()
	return t


func _build() -> void:
	_store("feed", "brick", Color("#7c4334"), 7.6, "ARDEN FALLS FEED & GRAIN", Color("#274032"), "feed")
	_store("laundromat", "brick", Color("#8d6a4d"), 5.2, "LAUNDROMAT", Color("#2f5a6b"), "laundromat")
	_store("store_w", "clap_old", Color("#8f9a8a"), 7.0, "", Color("#4c443b"), "empty")
	_store("store_e1", "brick", Color("#6c3a30"), 8.4, "HARDWARE", Color("#7a2a22"), "open")
	if CareerSeason.dry():                                # (somebody's taken it since: chapter 2)
		_store("store_e2", "clap", Color("#c9c6ba"), 6.8, "WALK-IN CLINIC", Color("#2f6a68"), "clinic")
	else:
		_store("store_e2", "clap", Color("#b7a98a"), 6.8, "", Color("#4b4f45"), "empty")
	_store("store_e3", "brick", Color("#8a5341"), 7.4, "", Color("#3c3f44"), "rent")
	_church()
	_house("house_w1", WHITE, Color("#3c4247"), Color("#26342e"), 0, true, false)
	_house("house_w2", Color("#a9a27c"), Color("#4b3a33"), Color("#5e2620"), 1, false, true)
	_house("house_w3", Color("#6d7f86"), Color("#33383d"), Color("#23292d"), 2, true, true)
	_house("home", Color("#c3b48f"), Color("#3a3f3b"), Color("#2c4a46"), 3, true, false)
	_house("house_e1", Color("#8c4236"), Color("#3e3a37"), Color("#d2ccbd"), 1, false, false)
	_house("house_e2", WHITE, Color("#4a4d50"), Color("#1f2a44"), 2, true, true)
	_house("house_e3", Color("#93a08b"), Color("#4a3b34"), Color("#3a2a22"), 0, false, true)
	_house("house_e4", Color("#d0c7a4"), Color("#3a3d42"), Color("#54301f"), 1, true, false)
	_mill()
	_street()
	_parked()


func _process(_dt: float) -> void:
	var on := 1 if world._sky_now() == CareerWorld.SKIES["dusk"] else 0
	if on == _evening:
		return
	_evening = on
	CareerKit.set_glow(float(on))
	for l in _lamps:
		l.visible = on == 1
	_lamp_mat.emission_energy_multiplier = 3.0 * on


## Where a face of a w x d building is: 0 front, 1 right (+x), 2 back, 3 left; its wall along x, facing -z, at z = 0.
static func face(k: int, w: float, d: float) -> Transform3D:
	match k:
		1: return Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(w * 0.5, 0, 0))
		2: return Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, d * 0.5))
		3: return Transform3D(Basis(Vector3.UP, PI / 2), Vector3(-w * 0.5, 0, 0))
	return Transform3D(Basis(), Vector3(0, 0, -d * 0.5))


static func sign_text(to: Node3D, t: String, at: Vector3, high: float, col: Color, yaw := 0.0) -> Label3D:
	# (text faces +z of itself: turned round to face the street)
	var l := CareerLandProps.text(to, t, Transform3D(Basis(Vector3.UP, PI + yaw), at), 100, col)
	l.pixel_size = high / 145.0
	l.visibility_range_end = 160.0
	return l


# ------------------------------------------------------------------ Main Street

## A flat-roofed storefront: shop windows below, a floor of sash windows above when it's tall enough.
func _store(id: String, mat: String, col: Color, h: float, title: String, trim: Color, kind: String) -> void:
	var k := CareerKit.new()
	var sz := CareerMap.lot_size(id)
	var w := sz.x
	var d := sz.y
	var x0 := -w * 0.5 + 0.04
	var x1 := w * 0.5 - 0.04
	var z0 := -d * 0.5
	k.box(mat, col, Vector3(x0, -0.6, z0), Vector3(x1, h, d * 0.5), true, "fblr")
	k.box("stone", Color("#4c4a47"), Vector3(x0, h - 0.35, z0 + 0.2), Vector3(x1, h - 0.3, d * 0.5 - 0.2), false, "t")
	# the shopfront: a painted band of piers, windows and a door set in the wall
	var top := 3.35
	k.box("paint", trim, Vector3(x0 + 0.25, top, z0 - 0.16), Vector3(x1 - 0.25, top + 0.72, z0), false, "flrtd")
	k.box("paint", trim.lightened(0.12), Vector3(x0 + 0.2, top + 0.72, z0 - 0.26), Vector3(x1 - 0.2, top + 0.84, z0), false, "flrtd")
	k.box("paint", trim.darkened(0.15), Vector3(x0 + 0.3, 0, z0 - 0.08), Vector3(x1 - 0.3, 0.55, z0), false, "flrt")
	var bays := 3 if w < 16.0 else 4
	var lit := kind in ["feed", "open", "clinic"]
	for b in bays:
		var bw := (w - 0.9) / bays
		var cx: float = -w * 0.5 + 0.45 + bw * (b + 0.5)
		if b == 1:
			k.box("clap" if kind == "clinic" else "paint", trim.darkened(0.45), Vector3(cx - bw * 0.5 + 0.1, 0, z0 - 0.07), Vector3(cx + bw * 0.5 - 0.1, top, z0), false, "f")
			k.door(cx, 0.0, 1.05, 2.2, z0 - 0.09, trim, trim.lightened(0.18))
			k.window(cx, 2.55, 1.0, 0.55, z0 - 0.08, lit, trim.lightened(0.18), Vector2i(1, 1))
			k.box("stone", Color("#8b867c"), Vector3(cx - 0.9, 0.0, z0 - 0.5), Vector3(cx + 0.9, 0.07, z0), true, "flrt")
		else:
			var paper := kind in ["empty", "rent"]
			k.window(cx, 0.68, bw - 0.55, 2.35, z0 - 0.08, lit, trim, Vector2i(2 if bw > 3.6 else 1, 1),
				Color("#8a7a5c") if paper else Color("#1c2427"))
			if paper:                       # brown paper, a corner of it down
				k.quad("paint", Color("#26282a"), Vector3(cx - 0.2, 0.7, z0 - 0.092), Vector3(cx - bw * 0.5 + 0.32, 0.7, z0 - 0.092),
					Vector3(cx - bw * 0.5 + 0.32, 1.35, z0 - 0.092), Vector3(cx - 0.5, 0.95, z0 - 0.092))
	# upstairs
	if h > 6.0:
		var n := int(w / 2.6)
		for b in n:
			var cx := (b - (n - 1) * 0.5) * (w - 1.2) / n
			k.window(cx, 4.75, 0.95, minf(1.7, h - 6.0 + 0.6), z0, (b * 7 + int(w)) % 5 == 1, CareerKit.TRIM.darkened(0.1), Vector2i(1, 2))
	# the cornice, with brackets
	k.box("paint", trim.lightened(0.05), Vector3(x0 - 0.02, h - 0.12, z0 - 0.38), Vector3(x1 + 0.02, h + 0.14, z0 + 0.3))
	k.box("paint", trim, Vector3(x0, h - 0.5, z0 - 0.14), Vector3(x1, h - 0.12, z0), false, "flrd")
	for b in int(w / 1.1):
		var cx := x0 + 0.5 + b * (w - 1.0) / maxf(int(w / 1.1) - 1, 1)
		k.box("paint", trim.lightened(0.12), Vector3(cx - 0.06, h - 0.46, z0 - 0.32), Vector3(cx + 0.06, h - 0.12, z0 - 0.1), false, "flrd")
	# the sides and the back
	for f: int in [1, 3]:
		k.xf = face(f, w - 0.08, d)
		for b in 2:
			k.window(-2.4 + b * 4.8, 1.3, 0.9, 1.4, 0.0, false, CareerKit.TRIM.darkened(0.2), Vector2i(1, 2))
			if h > 6.0:
				k.window(-2.4 + b * 4.8, 4.75, 0.9, 1.4, 0.0, false, CareerKit.TRIM.darkened(0.2), Vector2i(1, 2))
	k.xf = face(2, w, d)
	k.door(-1.5, 0, 1.0, 2.1, 0.0, Color("#4d524f"), CareerKit.TRIM.darkened(0.3), false)
	k.xf = Transform3D.IDENTITY
	k.chimney(w * 0.3, d * 0.2, h - 0.4, h + 1.3)
	match kind:
		"feed": _feed_yard(k, w, z0)
		"laundromat":
			# the machines, seen through the glass; a bench outside
			for b in [0, 2]:
				var bw := (w - 0.9) / bays
				var cx: float = -w * 0.5 + 0.45 + bw * (b + 0.5)
				for m in 4:
					var mx: float = cx + (m - 1.5) * 0.72
					k.box("paint", Color("#74797a"), Vector3(mx - 0.32, 0.72, z0 - 0.094), Vector3(mx + 0.32, 1.66, z0 - 0.092), false, "f")
					k.ring("paint", Color("#3b4144"), Vector3(mx, 1.16, z0 - 0.096), Vector3.FORWARD, 0.19, 0.022, 16, 4)
			_bench(k, Vector3(3.6, 0, z0 - 0.75))
		"clinic":
			# blinds halfway, frosted below; a ramp up to the door with a rail; its cross out over the walk
			for b in bays:
				if b == 1:
					continue
				var bw := (w - 0.9) / bays
				var cx: float = -w * 0.5 + 0.45 + bw * (b + 0.5)
				var hw := (bw - 0.55) * 0.5 - 0.05
				k.box("paint", Color("#cfd6d4"), Vector3(cx - hw, 0.73, z0 - 0.096), Vector3(cx + hw, 1.55, z0 - 0.093), false, "f")
				for m in 9:
					k.box("paint", Color("#e2dfd4"), Vector3(cx - hw, 2.93 - m * 0.075, z0 - 0.099), Vector3(cx + hw, 2.98 - m * 0.075, z0 - 0.093), false, "fd")
				k.rod("paint", Color("#d8d4c8"), Vector3(cx + hw - 0.12, 2.3, z0 - 0.10), Vector3(cx + hw - 0.12, 1.75, z0 - 0.10), 0.006, 5)
			var door_x: float = -w * 0.5 + 0.45 + (w - 0.9) / bays * 1.5
			k.quad("stone", Color("#8f8b82"), Vector3(door_x + 2.5, 0.005, z0 - 0.45), Vector3(door_x + 0.9, 0.075, z0 - 0.45),
				Vector3(door_x + 0.9, 0.075, z0 - 1.55), Vector3(door_x + 2.5, 0.005, z0 - 1.55))
			for x: float in [door_x + 0.95, door_x + 1.7, door_x + 2.45]:
				k.rod("in_paint", Color("#9da3a4"), Vector3(x, 0.0, z0 - 0.42), Vector3(x, 0.95, z0 - 0.42), 0.022, 8)
			k.rod("in_paint", Color("#9da3a4"), Vector3(door_x + 0.8, 0.95, z0 - 0.42), Vector3(door_x + 2.6, 0.90, z0 - 0.42), 0.024, 8)
			k.rod("in_paint", Color("#33393b"), Vector3(-w * 0.5 + 0.55, 3.0, z0), Vector3(-w * 0.5 + 0.55, 3.0, z0 - 1.05), 0.025, 6)
			k.box("paint", Color("#e6e4da"), Vector3(-w * 0.5 + 0.51, 2.1, z0 - 1.0), Vector3(-w * 0.5 + 0.59, 2.9, z0 - 0.2))
			for s: float in [-1.0, 1.0]:
				var x := -w * 0.5 + 0.55 + s * 0.044
				k.box("in_paint", Color("#2f7f6a"), Vector3(x - 0.004, 2.42, z0 - 0.88), Vector3(x + 0.004, 2.58, z0 - 0.32))
				k.box("in_paint", Color("#2f7f6a"), Vector3(x - 0.004, 2.22, z0 - 0.68), Vector3(x + 0.004, 2.78, z0 - 0.52))
			_bench(k, Vector3(4.4, 0, z0 - 0.75))
		"open":
			for m in 5:
				k.bar("wood", Color("#8a6a45"), Vector3(3.0 + m * 0.28, 0.75, z0 - 0.42), Vector3(0.05, 1.5, 0.05), Basis(Vector3.RIGHT, 0.24))
			k.box("tin", Color("#8d9496"), Vector3(-4.9, 0.0, z0 - 0.75), Vector3(-4.3, 0.7, z0 - 0.2), true)
	var root := k.finish(self, id, CareerMap.lot(id))
	if title != "":
		sign_text(root, title, Vector3(0, top + 0.36, z0 - 0.175), minf(0.46, (w - 2.0) / title.length() * 1.35), TOWN_SIGN)
	if kind == "laundromat":
		sign_text(root, "CLOSED\nTUESDAYS", Vector3(-w * 0.5 + 0.45 + (w - 0.9) / bays * 1.5, 1.72, z0 - 0.15), 0.12, Color("#f0e8d8"))
	elif kind == "rent":
		sign_text(root, "FOR RENT", Vector3(-w * 0.5 + 0.45 + (w - 0.9) / bays * 2.5, 1.9, z0 - 0.105), 0.26, Color("#a03226"))
	elif kind == "feed":
		sign_text(root, "OPEN", Vector3(-w * 0.5 + 0.45 + (w - 0.9) / bays * 1.5, 1.75, z0 - 0.15), 0.12, Color("#f0e8d8"))


## Sacks and bales on the walk, a loading dock round the side.
func _feed_yard(k: CareerKit, w: float, z0: float) -> void:
	for p: Array in [[-6.6, 0.0, 0.0], [-5.5, 0.0, 0.05], [-6.0, 0.45, -0.04]]:
		k.bar("wood", Color("#b19a55"), Vector3(p[0], p[1] + 0.24, z0 - 0.75), Vector3(1.0, 0.45, 0.5), Basis(Vector3.UP, p[2]))
	k.box("wood", Color("#8d7450"), Vector3(4.6, 0, z0 - 1.15), Vector3(5.9, 0.14, z0 - 0.15), true)
	for y in 4:
		for x in 2:
			k.bar("in_paint", Color("#c9bd9c") if (x + y) % 3 else Color("#a9bfa8"), Vector3(4.93 + x * 0.64, 0.22 + y * 0.16, z0 - 0.65),
				Vector3(0.6, 0.15, 0.85), Basis(Vector3.UP, 0.04 * ((x + y) % 3 - 1)))
	k.box("stone", Color("#8b867c"), Vector3(-w * 0.5 - 3.0, -0.6, 0.5), Vector3(-w * 0.5, 0.9, 6.5), true)
	k.box("tin", Color("#6b7274"), Vector3(-w * 0.5 - 3.3, 3.5, 0.2), Vector3(-w * 0.5, 3.62, 6.8))
	for z: float in [0.6, 6.4]:
		k.box("wood", Color("#6b5a44"), Vector3(-w * 0.5 - 3.0, 0.9, z - 0.08), Vector3(-w * 0.5 - 2.84, 3.5, z + 0.08), true)


static func _bench(k: CareerKit, at: Vector3) -> void:
	for y in 3:
		k.box("wood", Color("#7b5a3a"), at + Vector3(-0.9, 0.44, -0.2 + y * 0.15), at + Vector3(0.9, 0.48, -0.08 + y * 0.15))
	for y in 2:
		k.box("wood", Color("#7b5a3a"), at + Vector3(-0.9, 0.62 + y * 0.18, 0.27), at + Vector3(0.9, 0.74 + y * 0.18, 0.31))
	for x: float in [-0.75, 0.75]:
		k.box("paint", Color("#26292b"), at + Vector3(x - 0.03, 0, -0.2), at + Vector3(x + 0.03, 0.44, 0.25))
		k.box("paint", Color("#26292b"), at + Vector3(x - 0.03, 0.44, 0.24), at + Vector3(x + 0.03, 0.95, 0.28))
	k.block(at + Vector3(-0.9, 0, -0.2), at + Vector3(0.9, 0.9, 0.3))


func _church() -> void:
	var k := CareerKit.new()
	var sz := CareerMap.lot_size("church")
	var w := sz.x
	var d := sz.y
	var hz := d * 0.5
	k.box("stone", Color("#7f7a72"), Vector3(-w * 0.5 - 0.1, -0.8, -hz - 0.1), Vector3(w * 0.5 + 0.1, 0.5, hz + 0.1), true)
	k.box("clap", WHITE, Vector3(-w * 0.5, 0.5, -hz), Vector3(w * 0.5, 6.2, hz), true, "fblr")
	k.gable(Color("#43484c"), -w * 0.5, w * 0.5, -hz, hz, 6.2, 4.6, true, 0.4, "clap", WHITE)
	for s: int in [1, 3]:
		k.xf = face(s, w, d)
		for b in 4:
			k.window(-7.4 + b * 4.9, 1.7, 1.15, 3.2, 0.0, false, CareerKit.TRIM, Vector2i(3, 6), Color("#28343a"))
	k.xf = Transform3D.IDENTITY
	# the tower over the door
	k.box("clap", WHITE, Vector3(-1.9, 0.5, -hz - 1.3), Vector3(1.9, 12.4, -hz + 2.5), true, "fblr")
	k.box("paint", CareerKit.TRIM, Vector3(-2.15, 12.4, -hz - 1.55), Vector3(2.15, 12.75, -hz + 2.75))
	k.box("clap", WHITE, Vector3(-1.45, 12.75, -hz - 0.85), Vector3(1.45, 15.6, -hz + 2.05), false, "fblr")
	for s in 4:
		var was := k.xf
		k.xf = Transform3D(Basis(), Vector3(0, 0, -hz + 0.6)) * face(s, 2.9, 2.9)
		k.box("paint", Color("#1c1f21"), Vector3(-0.6, 13.2, -0.03), Vector3(0.6, 15.0, 0), false, "f")
		for y in 8:
			k.box("paint", CareerKit.TRIM.darkened(0.12), Vector3(-0.6, 13.25 + y * 0.22, -0.07), Vector3(0.6, 13.34 + y * 0.22, -0.02), false, "ftd")
		k.xf = was
	k.box("paint", CareerKit.TRIM, Vector3(-1.65, 15.6, -hz - 1.05), Vector3(1.65, 15.85, -hz + 2.25))
	var tip := Vector3(0, 22.5, -hz + 0.6)
	var c := [Vector3(-1.5, 15.85, -hz - 0.9), Vector3(1.5, 15.85, -hz - 0.9), Vector3(1.5, 15.85, -hz + 2.1), Vector3(-1.5, 15.85, -hz + 2.1)]
	for s in 4:
		k.tri("shingle", Color("#4b5155"), c[(s + 1) % 4], c[s], tip)
	k.rod("paint", Color("#b79a4a"), tip - Vector3(0, 0.3, 0), tip + Vector3(0, 1.0, 0), 0.03, 6)
	for x: float in [-0.62, 0.62]:
		k.door(x, 0.55, 1.2, 2.7, -hz - 1.3, Color("#5a2620"), CareerKit.TRIM, false)
	k.window(0, 4.6, 1.2, 2.2, -hz - 1.3, false, CareerKit.TRIM, Vector2i(3, 4), Color("#28343a"))
	for s in 3:
		k.box("stone", Color("#8b867c"), Vector3(-1.9, -0.2, -hz - 2.4 + s * 0.37), Vector3(1.9, 0.17 + s * 0.17, -hz - 1.3), true, "flrt")
	var lawn := -hz - 6.0
	k.box("wood", Color("#e0dccf"), Vector3(3.2, 0, lawn), Vector3(3.3, 1.7, lawn + 0.1), true)
	k.box("wood", Color("#e0dccf"), Vector3(5.2, 0, lawn), Vector3(5.3, 1.7, lawn + 0.1), true)
	k.box("paint", Color("#26302b"), Vector3(3.3, 0.7, lawn + 0.02), Vector3(5.2, 1.6, lawn + 0.08))
	var root := k.finish(self, "church", CareerMap.lot("church"))
	sign_text(root, "ARDEN FALLS\nMEETING HOUSE", Vector3(4.25, 1.17, lawn), 0.17, TOWN_SIGN)


# ------------------------------------------------------------------ houses

## A Vermont house: clapboard, steep roof, a porch. plan 0 gable to the street, 1 a cape with
## dormers, 2 a farmhouse with an ell at the back, 3 home (0 with a side porch and the bike shed).
func _house(id: String, col: Color, roof: Color, trim: Color, plan: int, lit: bool, tin: bool) -> void:
	var k := CareerKit.new()
	var sz := CareerMap.lot_size(id)
	var w := sz.x
	var d := sz.y
	var hz := d * 0.5
	var hx := w * 0.5
	var base := 0.55
	var eave := 3.1 if plan == 1 else 5.3
	var rm := "tin" if tin else "shingle"
	k.box("stone", Color("#6f6b65"), Vector3(-hx + 0.05, -0.8, -hz + 0.05), Vector3(hx - 0.05, base, hz - 0.05), true)
	if id == "home":                                  # (you can go in: CareerHome has the rooms, and its walls are solid)
		k.box("clap", col, Vector3(-hx, base, -hz), Vector3(hx, eave, hz), false, "blr")
		for r: Array in [[-hx, CareerHome.DOOR[0], base, eave], [CareerHome.DOOR[1], hx, base, eave], [CareerHome.DOOR[0], CareerHome.DOOR[1], base + 2.1, eave]]:
			k.box("clap", col, Vector3(r[0], r[2], -hz), Vector3(r[1], r[3], -CareerHome.HZ), false, "flrd")
	else:
		k.box("clap", col, Vector3(-hx, base, -hz), Vector3(hx, eave, hz), true, "fblr")
	for x: float in [-hx, hx - 0.14]:                 # corner boards
		for z: float in [-hz, hz - 0.14]:
			k.box("paint", CareerKit.TRIM, Vector3(x - 0.02, base, z - 0.02), Vector3(x + 0.16, eave, z + 0.16), false, "fblr")
	var white := CareerKit.TRIM
	k.gable(roof, -hx, hx, -hz, hz, eave, 3.4 if plan != 1 else 3.9, plan != 1, 0.4, "clap", col, white, rm)
	k.chimney(1.4 if plan != 1 else 0.0, 1.0, eave + 1.0, eave + (4.7 if plan != 1 else 5.0))
	# the front
	var door_x := 0.0 if plan == 1 else -hx + 1.7
	if id == "home":
		k.box("paint", white, Vector3(door_x - 0.61, base, -hz - 0.05), Vector3(door_x - 0.5, base + 2.21, -hz + 0.02), false, "flrt")
		k.box("paint", white, Vector3(door_x + 0.5, base, -hz - 0.05), Vector3(door_x + 0.61, base + 2.21, -hz + 0.02), false, "flrt")
		k.box("paint", white, Vector3(door_x - 0.5, base + 2.1, -hz - 0.05), Vector3(door_x + 0.5, base + 2.21, -hz + 0.02), false, "ftd")
	else:
		k.door(door_x, base, 1.0, 2.1, -hz, trim, white)
	var xs: Array = [-3.1, 3.1] if plan == 1 else [0.3, 2.7]
	for i in xs.size():
		_shuttered(k, xs[i], base + 0.75, 0.95, 1.45, -hz, lit and i == 0, trim)
	if plan != 1:
		for x: float in [-hx + 1.7, 0.3, 2.7]:
			_shuttered(k, x, 3.55, 0.9, 1.35, -hz, lit and x == 2.7, trim)
		k.window(0, eave + 0.9, 0.7, 1.0, -hz, false, white, Vector2i(2, 2))
	else:                                           # two dormers
		for x: float in [-2.4, 2.4]:
			k.box("clap", col, Vector3(x - 0.75, eave + 0.5, -hz + 0.9), Vector3(x + 0.75, eave + 2.1, -hz + 3.4), false, "flr")
			k.gable(roof, x - 0.75, x + 0.75, -hz + 0.9, -hz + 4.4, eave + 2.1, 0.75, true, 0.18, "clap", col, white, rm)
			k.window(x, eave + 0.78, 0.75, 1.15, -hz + 0.9, lit and x > 0, white, Vector2i(2, 2))
	for s: int in [1, 3]:
		k.xf = face(s, w, d)
		for b in 3:
			var x := -hz + 1.8 + b * (d - 3.6) * 0.5
			k.window(x, base + 0.8, 0.85, 1.35, 0.0, lit and s == 1 and b == 1, white, Vector2i(2, 2))
			if plan != 1:
				k.window(x, 3.55, 0.85, 1.3, 0.0, false, white, Vector2i(2, 2))
	k.xf = face(2, w, d)
	k.window(-2.4, base + 0.8, 0.85, 1.35, 0.0, lit, white)
	k.window(2.4, base + 0.8, 0.85, 1.35, 0.0, false, white)
	k.xf = Transform3D.IDENTITY
	# the porch: a deck, posts, rail, a low roof, steps down to the path
	var px0 := -hx if plan != 1 else -1.5
	var px1 := hx if plan != 1 else 1.5
	var pz := -hz - 2.0
	k.box("wood", Color("#79746b"), Vector3(px0, 0.0, pz), Vector3(px1, base - 0.04, -hz), true)
	var step := px1 if plan == 1 else door_x + 0.8
	for s in 2:
		k.box("wood", Color("#827c72"), Vector3(door_x - 0.8, -0.1, pz - 0.6 + s * 0.3), Vector3(door_x + 0.8, 0.17 + s * 0.18, pz), true, "flrt")
	var ramp := BoxShape3D.new()                      # (feet go up the steps on this)
	ramp.size = Vector3(1.6, 0.06, 1.15)
	k._shapes.append([ramp, Transform3D(Basis(Vector3.RIGHT, -0.52), Vector3(door_x, base * 0.5 - 0.04, pz - 0.46))])
	var posts := 4 if plan != 1 else 2
	for i in posts:
		var x := lerpf(px0 + 0.12, px1 - 0.12, float(i) / (posts - 1))
		k.box("paint", white, Vector3(x - 0.07, base, pz + 0.05), Vector3(x + 0.07, 2.95, pz + 0.19), true, "fblr")
	k.quad(rm, roof, Vector3(px1 + 0.25, 2.92, pz - 0.25), Vector3(px0 - 0.25, 2.92, pz - 0.25), Vector3(px0 - 0.25, 3.45, -hz), Vector3(px1 + 0.25, 3.45, -hz))
	k.quad("paint", white.darkened(0.2), Vector3(px0 - 0.25, 2.8, pz - 0.25), Vector3(px1 + 0.25, 2.8, pz - 0.25), Vector3(px1 + 0.25, 3.0, -hz), Vector3(px0 - 0.25, 3.0, -hz))
	k.box("paint", white, Vector3(px0 - 0.25, 2.78, pz - 0.27), Vector3(px1 + 0.25, 2.93, pz - 0.2))
	for x: float in [px0 - 0.25, px1 + 0.19]:
		k.box("paint", white, Vector3(x, 2.78, pz - 0.25), Vector3(x + 0.06, 3.02, -hz), false, "lrd")
	if plan != 1:                                    # the rail, past the steps
		k.box("paint", white, Vector3(step, base + 0.85, pz + 0.09), Vector3(px1, base + 0.92, pz + 0.15))
		k.box("paint", white, Vector3(step, base + 0.12, pz + 0.10), Vector3(px1, base + 0.17, pz + 0.14))
		for i in int((px1 - step) / 0.16):
			k.box("paint", white, Vector3(step + 0.05 + i * 0.16, base + 0.15, pz + 0.105), Vector3(step + 0.085 + i * 0.16, base + 0.87, pz + 0.135), false, "fblr")
		k.block(Vector3(step, base, pz + 0.09), Vector3(px1, base + 0.92, pz + 0.15))
	if plan == 2:                                    # the ell and its lean-to
		k.box("clap", col, Vector3(-hx + 1.0, 0, hz), Vector3(hx - 2.0, 3.0, hz + 5.0), true, "blr")
		k.gable(roof, -hx + 1.0, hx - 2.0, hz - 0.5, hz + 5.0, 3.0, 2.2, true, 0.3, "clap", col, white, rm)
	_yard(k, id, hx, hz, plan)
	var root := k.finish(self, id, CareerMap.lot(id))
	if id == "home":
		_porch_light(root, Vector3(door_x + 0.75, 2.45, -hz - 0.12))


static func _shuttered(k: CareerKit, x: float, y: float, w: float, h: float, z: float, lit: bool, col: Color) -> void:
	k.window(x, y, w, h, z, lit, CareerKit.TRIM, Vector2i(2, 2))
	for s: float in [-1.0, 1.0]:
		var cx := x + s * (w * 0.5 + 0.09 + 0.2)
		k.box("wood", col, Vector3(cx - 0.17, y - 0.05, z - 0.04), Vector3(cx + 0.17, y + h + 0.05, z), false, "flrt")


## Woodpile, mailbox, what the snow left lying about.
func _yard(k: CareerKit, id: String, hx: float, hz: float, plan: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	# split wood along the side wall under a tarp
	for x in 3:
		for y in 5:
			for n in 9:
				var p := Vector3(hx + 0.35 + x * 0.42, 0.1 + y * 0.17, -hz + 2.6 + n * 0.18)
				k.rod("wood", Color("#a5855c").lerp(Color("#6d5a47"), rng.randf()), p - Vector3(0.19, 0, 0), p + Vector3(0.19, 0, 0), rng.randf_range(0.065, 0.088), 5)
	k.block(Vector3(hx + 0.1, 0, -hz + 2.5), Vector3(hx + 1.45, 0.95, -hz + 4.2))
	k.bar("in_paint", Color("#3a5c78"), Vector3(hx + 0.78, 0.98, -hz + 3.35), Vector3(1.5, 0.03, 1.8), Basis(Vector3.BACK, 0.06))
	# the mailbox by the road (the lots' fronts are 15 m off the middle of it)
	var mz := -hz - 7.4 + (0.0 if plan != 3 else 0.3)
	k.box("wood", Color("#7d7265"), Vector3(-hx - 0.05, 0, mz), Vector3(-hx + 0.05, 1.05, mz + 0.1), true)
	k.bar("tin", Color("#5a6266"), Vector3(-hx, 1.16, mz + 0.05), Vector3(0.19, 0.22, 0.48))
	k.bar("paint", Color("#a83a2c"), Vector3(-hx + 0.12, 1.24, mz + 0.12), Vector3(0.02, 0.14, 0.05))
	if plan == 3:
		# home: the lean-to where the bike lives, a stand made of a pallet, a spare tyre on the wall
		var z := hz - 4.6
		k.box("wood", Color("#77695a"), Vector3(-hx - 3.0, 0, z), Vector3(-hx - 2.9, 2.2, z + 4.0), true)
		k.box("wood", Color("#77695a"), Vector3(-hx - 3.0, 0, z + 3.9), Vector3(-hx, 2.2, z + 4.0), true)
		k.box("wood", Color("#695c4f"), Vector3(-hx - 2.95, 0, z + 0.05), Vector3(-hx - 2.83, 2.2, z + 0.17), true)
		k.quad("tin", Color("#7a8082"), Vector3(-hx, 2.75, z - 0.3), Vector3(-hx - 3.3, 2.15, z - 0.3), Vector3(-hx - 3.3, 2.15, z + 4.3), Vector3(-hx, 2.75, z + 4.3))
		k.quad("tin", Color("#55595a"), Vector3(-hx - 3.3, 2.12, z - 0.3), Vector3(-hx, 2.72, z - 0.3), Vector3(-hx, 2.72, z + 4.3), Vector3(-hx - 3.3, 2.12, z + 4.3))
		k.ring("in_paint", Color("#1b1b1c"), Vector3(-hx - 0.04, 1.5, z + 2.0), Vector3.RIGHT, 0.33, 0.028)
		k.ring("in_paint", Color("#1b1b1c"), Vector3(-hx - 0.06, 1.35, z + 2.7), Vector3.RIGHT, 0.33, 0.028)
		for s in 6:
			k.box("wood", Color("#8d7450"), Vector3(-hx - 2.6 + s * 0.4, 0.0, z + 2.6), Vector3(-hx - 2.35 + s * 0.4, 0.12, z + 3.7))


func _porch_light(root: Node3D, at: Vector3) -> void:
	var l := OmniLight3D.new()
	l.position = at + Vector3(0, 0, -0.25)
	l.omni_range = 6.0
	l.light_color = Color("#ffc98a")
	l.light_energy = 1.1
	l.distance_fade_enabled = true
	l.distance_fade_begin = 60.0
	root.add_child(l)
	_lamps.append(l)
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.07
	s.height = 0.14
	m.mesh = s
	m.material_override = _bulb()
	m.position = at
	root.add_child(m)


func _bulb() -> StandardMaterial3D:
	if _lamp_mat == null:
		_lamp_mat = StandardMaterial3D.new()
		_lamp_mat.albedo_color = Color("#d8cdb4")
		_lamp_mat.emission_enabled = true
		_lamp_mat.emission = Color("#ffcf92")
		_lamp_mat.emission_energy_multiplier = 0.0
	return _lamp_mat


# ------------------------------------------------------------------ the mill

## ARDEN FALLS LUMBER, "boarded up, its sign still reading ARDEN FALLS LUMBER with the rest rusted away".
func _mill() -> void:
	var k := CareerKit.new()
	var sz := CareerMap.lot_size("mill")
	var hx := sz.x * 0.5
	var hz := sz.y * 0.5
	var steel := Color("#7f8684")
	# the long shed: brick to the sills, tin above, a clerestory along the ridge
	k.box("stone", Color("#6d6963"), Vector3(-hx, -1.6, -hz), Vector3(hx, 0.15, hz), true)
	k.box("brick", Color("#6f3a2f"), Vector3(-hx, 0.15, -hz), Vector3(hx, 1.5, hz), true, "fblr")
	k.box("rust", steel, Vector3(-hx, 1.5, -hz), Vector3(hx, 7.6, hz), true, "fblr")
	k.gable(Color("#6b5a50"), -hx, hx, -hz, hz, 7.6, 3.6, false, 0.6, "rust", steel, Color("#5b4a40"), "rust")
	k.box("rust", Color("#8a857b"), Vector3(-hx + 6, 10.3, -2.0), Vector3(hx - 6, 12.3, 2.0), false, "fblr")
	k.gable(Color("#66564d"), -hx + 6, hx - 6, -2.0, 2.0, 12.3, 0.9, false, 0.4, "rust", steel, Color("#5b4a40"), "rust")
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	# windows, boarded: planks nailed over most, a few panes left black
	for b in 11:
		var x := -hx + 3.0 + b * (sz.x - 6.0) / 10.0
		if b in [2, 8]:                                    # the truck doors, chained
			k.box("paint", Color("#3f3b36"), Vector3(x - 2.0, 0.0, -hz - 0.10), Vector3(x + 2.0, 4.4, -hz), false, "flrt")
			k.box("rust", Color("#75756d"), Vector3(x - 1.85, 0.05, -hz - 0.14), Vector3(x + 1.85, 4.25, -hz - 0.1), false, "f")
			for s in 14:
				k.ring("in_paint", Color("#57514a"), Vector3(x - 0.5 + s * 0.075, 1.25 - 0.10 * sin(PI * s / 13.0), -hz - 0.17), Vector3(1, 0.4 * (s % 2), 1), 0.03, 0.008, 8, 4)
			continue
		k.window(x, 1.75, 2.1, 2.4, -hz, false, Color("#5f564c"), Vector2i(4, 4), Color("#14181a"))
		if b != 5:
			for p in 6:
				var y := 1.85 + p * 0.42
				if rng.randf() < 0.14:
					continue
				k.bar("wood", Color("#8b7a62").lerp(Color("#5e564c"), rng.randf()), Vector3(x + rng.randf_range(-0.08, 0.08), y, -hz - 0.075),
					Vector3(rng.randf_range(2.35, 2.6), 0.27, 0.03), Basis(Vector3.BACK, rng.randf_range(-0.05, 0.05)))
		k.window(x, 5.2, 2.1, 1.3, -hz, false, Color("#5f564c"), Vector2i(4, 2), Color("#14181a"))
	for s: int in [1, 3]:
		k.xf = face(s, sz.x, sz.y)
		for b in 3:
			k.window(-6.5 + b * 6.5, 1.75, 2.1, 2.4, 0.0, false, Color("#5f564c"), Vector2i(4, 4), Color("#14181a"))
			for p in 5:
				k.bar("wood", Color("#7c6d58"), Vector3(-6.5 + b * 6.5, 1.9 + p * 0.5, -0.075), Vector3(2.5, 0.3, 0.03), Basis(Vector3.BACK, rng.randf_range(-0.05, 0.05)))
	k.xf = Transform3D.IDENTITY
	# the sign: a steel frame along the eave; the letters that are left, and the holes of the rest
	k.box("rust", Color("#b9b2a0"), Vector3(-17.0, 7.9, -hz - 0.5), Vector3(17.0, 10.5, -hz - 0.36))
	for x in 9:
		k.rod("in_paint", Color("#4a3227"), Vector3(-16.0 + x * 4.0, 7.6, -hz + 0.3), Vector3(-16.0 + x * 4.0, 10.4, -hz - 0.32), 0.05, 5)
	# the stack, the cyclone, the green chain (where the boards came out), log bunks and rotten piles
	k.rod("brick", Color("#73392d"), Vector3(hx - 7.0, -1.0, hz + 4.0), Vector3(hx - 7.0, 25.0, hz + 4.0), 1.35, 14, 0.95)
	k.rod("rust", Color("#8a8a82"), Vector3(-hx + 8.0, 13.0, hz - 3.0), Vector3(-hx + 8.0, 16.5, hz - 3.0), 1.7, 12)
	k.rod("rust", Color("#8a8a82"), Vector3(-hx + 8.0, 10.0, hz - 3.0), Vector3(-hx + 8.0, 13.0, hz - 3.0), 0.3, 12, 1.7)
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.35
	cyl.height = 20.0
	k._shapes.append([cyl, Transform3D(Basis(), Vector3(hx - 7.0, 9.0, hz + 4.0))])
	for p: Array in [[-20.0, -5.0, 0.1], [-12.5, -5.6, -0.08], [14.0, -5.2, 0.05]]:
		var was := k.xf
		k.xf = Transform3D(Basis(Vector3.UP, p[2]), Vector3(p[0], 0, -hz + p[1]))
		for y in 7:
			for x in 6:
				if y == 6 and x > 2:
					continue
				k.box("wood", Color("#8d8272").lerp(Color("#5b5247"), rng.randf()), Vector3(-0.75 + x * 0.25, 0.12 + y * 0.12, -2.0), Vector3(-0.53 + x * 0.25, 0.19 + y * 0.12, 2.0 + rng.randf_range(-0.15, 0.15)), false, "fblrt")
		k.block(Vector3(-0.75, 0, -2.0), Vector3(0.72, 0.95, 2.0))
		k.xf = was
	for n in 5:                                           # logs that never got sawn
		k.rod("wood", Color("#5f5348"), Vector3(4.0 + (n % 3) * 0.62 + (0.31 if n > 2 else 0.0), 0.28 + (0.5 if n > 2 else 0.0), -hz - 7.5), Vector3(4.0 + (n % 3) * 0.62 + (0.31 if n > 2 else 0.0), 0.25 + (0.5 if n > 2 else 0.0), -hz - 3.2), 0.3, 9, 0.24)
	k.block(Vector3(3.7, 0, -hz - 7.5), Vector3(5.5, 0.95, -hz - 3.2))
	var root := k.finish(self, "mill", CareerMap.lot("mill"))
	var l := sign_text(root, "ARDEN FALLS LUMBER", Vector3(3.4, 9.2, -hz - 0.515), 1.75, Color("#3d2419"))
	l.visibility_range_end = 0.0
	var gone := sign_text(root, "CO.", Vector3(-13.6, 9.2, -hz - 0.515), 1.75, Color("#a39a88"))
	gone.visibility_range_end = 60.0


# ------------------------------------------------------------------ the street

func _spot(x: float, z: float, up := 0.0) -> Vector3:
	return Vector3(x, world.terrain.get_height(x, z) + up, z)


## Poles and wires down the east side, lamps over the shops, hydrants and bins.
func _street() -> void:
	var k := CareerKit.new()
	var tops: Array = []
	var z := -212.0
	var n := 0
	while z < 150.0:
		var line := CareerMap.line(CareerMap.ROAD)
		var x := CareerMap.STREET_X
		for p in line:
			if absf(p.z - z) < 0.8:
				x = p.x
		var at := _spot(x + 8.4, z)
		k.xf = Transform3D(Basis(), at)
		k.rod("in_wood", Color("#5d4c3c"), Vector3(0, -0.5, 0), Vector3(0, 9.2, 0), 0.15, 8, 0.11)
		k.bar("in_wood", Color("#5d4c3c"), Vector3(0, 8.6, 0), Vector3(2.3, 0.12, 0.1))
		for s: float in [-1.0, -0.4, 0.4, 1.0]:
			k.rod("in_paint", Color("#8fa39f"), Vector3(s, 8.66, 0), Vector3(s, 8.82, 0), 0.04, 6)
		if n % 3 == 1:
			k.rod("in_paint", Color("#85898a"), Vector3(0.28, 7.0, 0), Vector3(0.28, 8.0, 0), 0.22, 10)
		var pole := CylinderShape3D.new()
		pole.radius = 0.17
		pole.height = 9.0
		k._shapes.append([pole, k.xf * Transform3D(Basis(), Vector3(0, 4.5, 0))])
		if z < -20.0:                                     # a lamp on an arm over the road
			k.rod("in_paint", Color("#5b6062"), Vector3(0, 6.6, 0), Vector3(-2.4, 7.1, 0), 0.035, 6)
			k.bar("in_paint", Color("#5b6062"), Vector3(-2.55, 7.08, 0), Vector3(0.6, 0.1, 0.26))
			_lamp(at + Vector3(-2.6, 7.0, 0))
		tops.append(at)
		z += 27.0
		n += 1
	k.xf = Transform3D.IDENTITY
	for i in range(1, tops.size()):
		for s: float in [-1.0, -0.4, 0.4, 1.0]:
			var a: Vector3 = tops[i - 1] + Vector3(s, 8.82, 0)
			var b: Vector3 = tops[i] + Vector3(s, 8.82, 0)
			for q in 6:
				var u0 := q / 6.0
				var u1 := (q + 1) / 6.0
				k.rod("in_paint", Color("#17181a"), a.lerp(b, u0) - Vector3(0, 0.7 * 4.0 * u0 * (1.0 - u0), 0),
					a.lerp(b, u1) - Vector3(0, 0.7 * 4.0 * u1 * (1.0 - u1), 0), 0.014, 3)
	for p: Array in [[-184.6, -154.0], [-195.6, -116.0]]:   # hydrants
		k.xf = Transform3D(Basis(), _spot(p[0], p[1], 0.1))
		k.rod("in_paint", Color("#a5372a"), Vector3.ZERO, Vector3(0, 0.62, 0), 0.11, 10)
		k.rod("in_paint", Color("#a5372a"), Vector3(0, 0.62, 0), Vector3(0, 0.76, 0), 0.13, 10, 0.05)
		k.rod("in_paint", Color("#a5372a"), Vector3(-0.2, 0.42, 0), Vector3(0.2, 0.42, 0), 0.055, 8)
		k.block(Vector3(-0.13, 0, -0.13), Vector3(0.13, 0.75, 0.13))
	k.xf = Transform3D.IDENTITY
	k.finish(self, "Street")
	# the town's sign on the way in, from the Pit
	var s := CareerKit.new()
	s.box("wood", Color("#6a5a48"), Vector3(-1.5, 0, 0), Vector3(-1.38, 2.3, 0.12), true)
	s.box("wood", Color("#6a5a48"), Vector3(1.38, 0, 0), Vector3(1.5, 2.3, 0.12), true)
	s.box("paint", Color("#23382c"), Vector3(-1.4, 1.1, 0.02), Vector3(1.4, 2.15, 0.1))
	var at := _spot(-194.6, 14.0)
	var root := s.finish(self, "TownSign", Transform3D(Basis(Vector3.UP, PI - 0.12), at))
	sign_text(root, "ARDEN FALLS\nVERMONT", Vector3(0, 1.62, 0.0), 0.26, TOWN_SIGN)


func _lamp(at: Vector3) -> void:
	var l := OmniLight3D.new()
	l.position = at - Vector3(0, 0.3, 0)
	l.omni_range = 15.0
	l.omni_attenuation = 1.3
	l.light_color = Color("#ffc27a")
	l.light_energy = 2.2
	l.distance_fade_enabled = true
	l.distance_fade_begin = 90.0
	l.distance_fade_length = 25.0
	add_child(l)
	_lamps.append(l)
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.44, 0.04, 0.2)
	m.mesh = b
	m.material_override = _bulb()
	m.position = at + Vector3(0.05, 0.02, 0)
	add_child(m)


# ------------------------------------------------------------------ what's parked

func _parked() -> void:
	# [x, z, heading (1 = south), kind, colour]
	for c: Array in [[-193.2, -182.0, 1, "pickup", "#5b6f63"], [-193.2, -138.0, 1, "wagon", "#7a2f28"],
			[-186.8, -170.0, -1, "wagon", "#6d7378"], [-186.8, -132.0, -1, "pickup", "#a9a493"],
			[-205.0, -92.0, 2, "wagon", "#32465c"], [-175.0, -83.0, 3, "pickup", "#7b2b23"],
			[-205.0, -68.0, 2, "pickup", "#3c3f42"], [-175.0, -36.5, 3, "wagon", "#8c8a80"]]:
		var k := CareerKit.new()
		car(k, c[3], Color(str(c[4])))
		var yaw: float = {1: PI, -1: 0.0, 2: PI / 2, 3: -PI / 2}[c[2]]
		k.finish(self, "Car", Transform3D(Basis(Vector3.UP, yaw), _spot(c[0], c[1], 0.0)), 220.0)


## A car, nose toward -z, wheels on y 0: its side drawn as an outline and pulled across, the cabin
## narrower at the roof.
## `plate`: [its ground, its band] for one that isn't Vermont's plain green.
static func car(k: CareerKit, kind: String, col: Color, plate := [], wheels := true) -> void:
	var pickup := kind == "pickup"
	var l := 2.55 if pickup else 2.25                      # half its length
	var w := 0.93 if pickup else 0.86
	var sill := 0.42 if pickup else 0.32
	var belt := 1.10 if pickup else 0.92
	var body := [[-l, sill + 0.12], [-l, belt - 0.16], [-l + 0.12, belt - 0.08], [-0.85, belt], [l, belt], [l, sill + 0.12]]
	var paint := "paint"
	# lower body: hood to tail
	for i in range(1, 4):
		var a: Array = body[i]
		var b: Array = body[i + 1]
		k.quad(paint, col, Vector3(-w, a[1], a[0]) if false else Vector3(w, a[1], a[0]), Vector3(-w, a[1], a[0]), Vector3(-w, b[1], b[0]), Vector3(w, b[1], b[0]))
	k.quad(paint, col, Vector3(w, body[0][1], -l), Vector3(-w, body[0][1], -l), Vector3(-w, body[1][1], -l), Vector3(w, body[1][1], -l))
	k.quad(paint, col, Vector3(-w, sill + 0.12, l), Vector3(w, sill + 0.12, l), Vector3(w, belt, l), Vector3(-w, belt, l))
	for s: float in [-1.0, 1.0]:
		var pts: Array = []
		for p: Array in [[-l, sill + 0.05], [l, sill + 0.05], [l, belt], [-0.85, belt], [-l + 0.12, belt - 0.08], [-l, belt - 0.16]]:
			pts.append(Vector3(s * w, p[1], p[0]))
		for i in range(1, pts.size() - 1):
			if s < 0.0:
				k.tri(paint, col, pts[0], pts[i], pts[i + 1])
			else:
				k.tri(paint, col, pts[0], pts[i + 1], pts[i])
		k.box("in_paint", col.darkened(0.35), Vector3(s * w - 0.012, belt - 0.26, -l + 0.4), Vector3(s * w + 0.012, belt - 0.23, l - 0.1))
	# the cabin
	var z0 := -1.0 if pickup else -0.95                                          # the windscreen's foot, its head, the roof's end, the back glass's foot
	var z1 := -0.52 if pickup else -0.35
	var z2 := 0.42 if pickup else 1.75
	var z3 := 0.50 if pickup else 2.15
	var roof := belt + (0.70 if pickup else 0.52)
	var tw := w - 0.16
	var g := Color("#1a2124")
	var A := Vector3(w - 0.05, belt, z0)
	var B := Vector3(tw, roof, z1)
	var C := Vector3(tw, roof, z2)
	var D := Vector3(w - 0.05, belt, z3)
	var f := Vector3(-1, 1, 1)
	k.quad("glass", g, A, A * f, B * f, B)
	k.quad("glass", g, D * f, D, C, C * f)
	k.quad(paint, col, B, B * f, C * f, C)
	k.quad("glass", g, D, A, B, C)
	k.quad("glass", g, A * f, D * f, C * f, B * f)
	for m: Vector3 in [Vector3.ONE, f]:                       # pillars
		for e: Array in [[A, B], [D, C], [A.lerp(D, 0.55), B.lerp(C, 0.5)]]:
			k.rod("in_paint", col, (e[0] as Vector3) * m, (e[1] as Vector3) * m, 0.035, 5)
	if pickup:                                              # the bed
		k.box("in_paint", Color("#131415"), Vector3(-w + 0.09, belt + 0.004, 0.62), Vector3(w - 0.09, belt + 0.008, l - 0.08), false, "t")
		for s: float in [-1.0, 1.0]:                        # its sides stand over the dark of it
			k.box("in_paint", col, Vector3(minf(s * w, s * (w - 0.07)), belt - 0.02, 0.56), Vector3(maxf(s * w, s * (w - 0.07)), belt + 0.13, l))
		k.box("in_paint", col, Vector3(-w, belt - 0.02, l - 0.06), Vector3(w, belt + 0.13, l))
		k.box("in_wood", Color("#7c6248"), Vector3(-0.5, belt - 0.02, 1.0), Vector3(0.45, belt + 0.12, 2.2))
	# bumpers, lights, plates
	for e: float in [-1.0, 1.0]:
		k.box("in_paint", Color("#74787a"), Vector3(-w - 0.02, sill, e * l - 0.08), Vector3(w + 0.02, sill + 0.17, e * l + 0.08))
		for s: float in [-1.0, 1.0]:
			k.bar("in_paint", Color("#c9c6b4") if e < 0.0 else Color("#7a1d18"), Vector3(s * (w - 0.2), belt - 0.33, e * (l + 0.012)), Vector3(0.28, 0.15, 0.03))
		k.bar("in_paint", Color("#2f5a41") if plate.is_empty() else plate[0], Vector3(0, sill + 0.09, e * (l + 0.09)), Vector3(0.31, 0.15, 0.01))
		if not plate.is_empty():
			for y: float in [0.055, -0.058]:
				k.bar("in_paint", plate[1], Vector3(0, sill + 0.09 + y, e * (l + 0.0955)), Vector3(0.29, 0.026 if y > 0.0 else 0.012, 0.002))
	k.box("in_paint", Color("#1b1c1d"), Vector3(-w + 0.45, belt - 0.42, -l - 0.012), Vector3(w - 0.45, belt - 0.24, -l), false, "f")
	var r := 0.37 if pickup else 0.32
	for z: float in [-l + 0.88, l - 0.92]:
		for s: float in [-1.0, 1.0]:
			k.rod("in_paint", Color("#111213"), Vector3(s * (w - 0.2), r + 0.06, z), Vector3(s * (w + 0.004), r + 0.06, z), r + 0.07, 16)     # the arch's shadow
			if not wheels:                                  # (it's moving: its wheels are its own, CareerTraffic)
				continue
			k.rod("in_paint", Color("#1d1d1e"), Vector3(s * (w - 0.22), r, z), Vector3(s * (w + 0.012), r, z), r, 18)
			k.rod("in_paint", Color("#8e8f8c"), Vector3(s * (w - 0.1), r, z), Vector3(s * (w + 0.02), r, z), r * 0.55, 12)
	k.box("in_paint", Color("#101112"), Vector3(-w + 0.1, sill - 0.1, -l + 0.2), Vector3(w - 0.1, sill + 0.08, l - 0.2))
	k.block(Vector3(-w, 0.15, -l), Vector3(w, belt, l))
	k.block(Vector3(-tw, belt, z1 - 0.2), Vector3(tw, roof, z2))
