class_name RutField
extends Node
## Ruts the tyres dig into the ground, as a fine height map that follows the rider (768 x 768
## cells of 7.5 cm, ~58 m across; 512 on the web). It's the ground's own shape, not a mark drawn
## on top: the ground shader lights the grooves and lips from it (and shifts the ground's texture
## with their depth), and the wheels sink into a groove and are steered by its walls (Bike reads
## depth_at / slope_at).
##
## - Rolling on dirt presses a shallow groove a tyre wide; every pass over the same line digs it
##   a little deeper (up to ROLL_CAP). Grass takes a much lighter print.
## - A skid or a hard carve digs deeper and wider and pushes the soil up into lips at the sides
##   (the outside of a carve most).
## - Wet ground gives deeper ruts. On snow WeatherField packs its own ruts, so nothing is dug here.
## - Ruts stay: the ground doesn't settle back. Every rut dug on the map is kept (in CHUNK x CHUNK
##   cell chunks, _world) for as long as this ride lasts, and online the multiplayer server keeps
##   each map's ruts for as long as it runs: Net sends the chunks we dig (take_unsent) and passes
##   the server's on (apply_remote), so every rider on the map rides the same ruts.
##
## Cells hold bytes (128 = flat, 0.625 mm a step, -8 .. +8 cm) so the texture uploads without a
## per-cell loop. The grid wraps (a cell is the world position mod the grid), so as the rider
## moves only the strip of cells the window moves onto is refilled (from _world).

const CELL := 0.075
const SCALE := 0.08 / 128.0       # metres per byte step
const ROLL_DIG := 0.006           # m a rolling tyre presses into dry trail dirt per pass
const ROLL_CAP := 0.035           # deepest a rut gets from rolling alone
const SKID_DIG := 0.018           # m a full skid / hard carve digs per pass
const SKID_CAP := 0.055
const LIP := 0.012                # m of soil pushed up beside a skid / carve
const LIP_CAP := 0.03
const MOTO_WIDE := 1.45           # a motocross tyre's groove against a bicycle's
const MOTO_DIG := 0.75            # its motor flat out digs this share of a full skid
const CHUNK := 32                 # cells a side of one stored / sent chunk (2.4 m)
const CHUNK_CELLS := CHUNK * CHUNK
const APPLY_PER_FRAME := 24       # chunks from the server merged in a frame (a join brings many)
## The wheels feel the ground as it was before your own tyres touched it in the last FRESH_TICKS
## (physics ticks): the groove a tyre is cutting right now, sampled on this grid, would jitter
## its walls under a steering wheel. Every older rut and skid mark is felt.
const FRESH_TICKS := 180

static var _n := 768
static var _h := PackedByteArray()
static var _h_old := PackedByteArray()     # a freshly dug cell's height before this pass (see FRESH_TICKS)
static var _t := PackedInt32Array()        # physics tick each cell was last dug
static var _origin := Vector2i(0, 0)       # the window's lowest cell, in world cells
static var _live := false

var bike: Bike
var _img: Image
var _tex: ImageTexture
var _dirty := false
var _upload := 0.0
var _last := [Vector3.INF, Vector3.INF]
## Every rut on the map: chunk (world cell / CHUNK) -> CHUNK_CELLS bytes, row-major
var _world := {}
## Cells we dug that the server hasn't had yet: chunk -> CHUNK_CELLS bytes (1 = ours, send it)
var _unsent := {}
## Chunks we had before going online, to hand to the server (merged: the deeper rut wins)
var _queued := {}
var _inbox: Array = []            # [chunk, CHUNK_CELLS bytes] from the server, not merged yet


func _init(b: Bike = null) -> void:
	bike = b


func _ready() -> void:
	_n = 512 if OS.has_feature("web") else 768
	_h.resize(_n * _n)
	_h.fill(128)
	_h_old.resize(_n * _n)
	_h_old.fill(128)
	_t.resize(_n * _n)
	_t.fill(-1000000)
	_img = Image.create_from_data(_n, _n, false, Image.FORMAT_L8, _h)
	_tex = ImageTexture.create_from_image(_img)
	RenderingServer.global_shader_parameter_set("rut_tex", _tex)
	_set_window(Vector2i(0, 0))
	_live = true


func _exit_tree() -> void:
	_live = false
	_h = PackedByteArray()
	_h_old = PackedByteArray()
	_t = PackedInt32Array()


func _set_window(o: Vector2i) -> void:
	_origin = o
	# (x, z) of the window's corner and its size, metres: the shader reads the wrapped texture at
	# world / size and fades it out at the window's edges
	RenderingServer.global_shader_parameter_set("rut_window", Vector3(o.x * CELL, o.y * CELL, _n * CELL))


## Wipe every rut (a new map, a reset of the world).
func clear() -> void:
	_h.fill(128)
	_t.fill(-1000000)
	_dirty = true
	_last = [Vector3.INF, Vector3.INF]
	_world.clear()
	_unsent.clear()
	_queued.clear()
	_inbox.clear()


## For tests: cut old ruts ahead of a start point (fwd: the way the bike will ride): grooves
## crossing the line at an angle, then one running along it, as deep as skid ruts. Marked old, so
## the wheels feel them straight away.
func test_grooves(at: Vector3, fwd: Vector3) -> void:
	_follow(at)                       # (the window may still be where the last ride ended)
	var f := Vector3(fwd.x, 0.0, fwd.z).normalized()
	var r := f.cross(Vector3.UP)
	for k in 4:
		var c := at + f * (8.0 + k * 4.0)
		var d := (r + f * 0.6 * (1.0 if k % 2 == 0 else -1.0)).normalized()
		for pass_i in 3:
			_dig(c - d * 3.0, c + d * 3.0, 1.0, 1.0, r, 0.0)
	for pass_i in 3:
		_dig(at + f * 26.0 + r * 0.05, at + f * 40.0 - r * 0.15, 1.0, 1.0, r, 0.0)
	_t.fill(-1000000)
	_upload = 0.0


## For tests: the deepest groove and highest lip in the window, and how many cells are dug.
func report() -> String:
	var lo := 128
	var hi := 128
	var dug := 0
	for v in _h:
		if v != 128:
			dug += 1
			lo = mini(lo, v)
			hi = maxi(hi, v)
	return "  RUTS deepest=%.1fcm lip=%.1fcm cells=%d" % [(lo - 128) * SCALE * 100.0, (hi - 128) * SCALE * 100.0, dug]


# ------------------------------------------------------------------ reading (Bike)

static func _byte(cx: int, cz: int, now: int) -> int:
	if cx < _origin.x or cz < _origin.y or cx >= _origin.x + _n or cz >= _origin.y + _n:
		return 128
	var i := posmod(cz, _n) * _n + posmod(cx, _n)
	return _h_old[i] if now - _t[i] <= FRESH_TICKS else _h[i]


## Height of the ground's dug surface against the terrain at a point, metres (negative in a
## rut, positive on a lip), smoothly between cells, as the wheels feel it (FRESH_TICKS).
static func depth_at(p: Vector3) -> float:
	if not _live:
		return 0.0
	var now := Engine.get_physics_frames()
	var fx := p.x / CELL - 0.5
	var fz := p.z / CELL - 0.5
	var cx := floori(fx)
	var cz := floori(fz)
	var tx := fx - cx
	var tz := fz - cz
	var a := lerpf(_byte(cx, cz, now), _byte(cx + 1, cz, now), tx)
	var b := lerpf(_byte(cx, cz + 1, now), _byte(cx + 1, cz + 1, now), tx)
	return (lerpf(a, b, tz) - 128.0) * SCALE


## The dug surface's slope at a point (dh/dx, dh/dz): a groove's walls tilt toward its middle.
static func slope_at(p: Vector3) -> Vector2:
	if not _live:
		return Vector2.ZERO
	var e := CELL
	return Vector2(depth_at(p + Vector3(e, 0, 0)) - depth_at(p - Vector3(e, 0, 0)),
		depth_at(p + Vector3(0, 0, e)) - depth_at(p - Vector3(0, 0, e))) / (2.0 * e)


# ------------------------------------------------------------------ digging

func _physics_process(_delta: float) -> void:
	if bike == null or not is_instance_valid(bike):
		return
	_follow(bike.global_position)
	var riding := not bike.is_crashed and not bike.freeze and bike.visible
	var snowy := WeatherGround.snow > 0.3
	var samples: Variant = bike.get("_dust_contacts")
	for w in 2:
		var p: Vector3 = bike.contact_position[w]
		if not riding or snowy or not bike.grounded[w] or not bike.contact_terrain[w]:
			_last[w] = Vector3.INF
			continue
		var last: Vector3 = _last[w]
		if last == Vector3.INF or last.distance_to(p) > 2.0:
			_last[w] = p              # touching down / a jump in position: start the line here
			continue
		var dist := last.distance_to(p)
		if dist < CELL * 0.5:
			continue                  # standing still digs nothing more
		var dirt := 1.0
		var scrub := 0.0
		if samples is Array:
			var s: Object = (samples as Array)[w]
			dirt = float(s.get("dirt"))
			scrub = float(s.get("strength"))
		var skid: float = bike.contact_skid[w]
		var soft := lerpf(0.2, 1.0, smoothstep(0.2, 0.7, dirt)) * (1.0 + 1.2 * WeatherGround.wet)
		var hard := clampf(maxf(skid, smoothstep(0.2, 0.6, scrub)), 0.0, 1.0)
		var wide := 1.0
		if not bike.moto.is_empty():
			wide = MOTO_WIDE
			if w == 0:
				hard = maxf(hard, smoothstep(0.25, 1.0, Bike.TireDust.motor_dig(bike)) * MOTO_DIG)
		if w == 1:
			hard *= 0.7               # the front ploughs less than a locked / drifting rear
		# which side the soil is thrown to in a carve: away from the way the bike's leaning
		var side := bike.global_transform.basis.x
		side = Vector3(side.x, 0.0, side.z).normalized()
		var lean_side := signf(bike.lean)
		_dig(last, p, soft, hard, side, lean_side, wide)
		_last[w] = p


func _process(delta: float) -> void:
	var n := mini(_inbox.size(), APPLY_PER_FRAME)
	for j in n:
		_apply(_inbox[j][0], _inbox[j][1])
	if n > 0:
		_inbox = _inbox.slice(n)
	_upload -= delta
	if _dirty and _upload <= 0.0:
		_upload = 1.0 / 15.0
		_dirty = false
		_img.set_data(_n, _n, false, Image.FORMAT_L8, _h)
		_tex.update(_img)


## Dig the groove along one stretch of a tyre's path: every cell whose foot on the path falls in
## [a, b) gets the profile once (the stretches tile the path, so a cell is dug once a pass).
func _dig(a: Vector3, b: Vector3, soft: float, hard: float, side: Vector3, lean_side: float, wide := 1.0) -> void:
	var d := Vector2(b.x - a.x, b.z - a.z)
	var length := d.length()
	if length < 1e-4:
		return
	var dir := d / length
	var across := Vector2(-dir.y, dir.x)
	var half := lerpf(0.05, 0.09, hard) * wide                  # groove half-width, m
	var reach := half * (1.0 + 1.0 * hard)               # out to the lips
	var dig := (ROLL_DIG * (1.0 - hard) + SKID_DIG * hard) * soft
	var cap := lerpf(ROLL_CAP, SKID_CAP, hard) * minf(soft, 1.4)
	var lip := LIP * hard * soft
	var s2 := Vector2(side.x, side.z)
	var lo := Vector2(minf(a.x, b.x), minf(a.z, b.z)) - Vector2(reach, reach)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.z, b.z)) + Vector2(reach, reach)
	var cx0 := maxi(floori(lo.x / CELL), _origin.x)
	var cz0 := maxi(floori(lo.y / CELL), _origin.y)
	var cx1 := mini(floori(hi.x / CELL), _origin.x + _n - 1)
	var cz1 := mini(floori(hi.y / CELL), _origin.y + _n - 1)
	var a2 := Vector2(a.x, a.z)
	var now := Engine.get_physics_frames()
	var changed := false
	for cz in range(cz0, cz1 + 1):
		var row := posmod(cz, _n) * _n
		for cx in range(cx0, cx1 + 1):
			var c := Vector2((cx + 0.5) * CELL, (cz + 0.5) * CELL) - a2
			var t := c.dot(dir)
			if t < 0.0 or t >= length:
				continue
			var off := c.dot(across)
			var r := absf(off)
			if r >= reach:
				continue
			var i := row + posmod(cx, _n)
			var h := (_h[i] - 128) * SCALE
			if r < half:
				var k := 1.0 - (r / half) * (r / half)       # rounded bottom
				if h > -cap:
					h = maxf(h - dig * k, -cap)
			elif lip > 0.0:
				var u := (r - half) / (reach - half)          # 0 at the groove's edge .. 1 outside
				var bump := sin(u * PI)
				# the outside of a carve gets most of the soil (lean > 0 is leaning right, so the
				# outside is the bike's left)
				var outside := 1.0
				if absf(lean_side) > 0.0:
					outside = 1.4 if signf(off * across.dot(s2)) == -lean_side else 0.6
				if h < LIP_CAP:
					h = minf(h + lip * bump * outside, LIP_CAP)
			var nb := clampi(roundi(h / SCALE) + 128, 0, 255)
			if nb != _h[i]:
				if now - _t[i] > FRESH_TICKS:
					_h_old[i] = _h[i]          # the ground as it was before this pass
				_t[i] = now
				_h[i] = nb
				_dirty = true
				changed = true
	if changed:
		_store_rect(cx0, cz0, cx1, cz1)


# ------------------------------------------------------------------ the whole map's ruts

static func _blank() -> PackedByteArray:
	var c := PackedByteArray()
	c.resize(CHUNK_CELLS)
	c.fill(128)
	return c


## Copy the window's cells in [cx0, cx1] x [cz0, cz1] (world cells, inside the window) into the
## chunks, marking the ones that changed for the server.
func _store_rect(cx0: int, cz0: int, cx1: int, cz1: int) -> void:
	for kz in range(floori(float(cz0) / CHUNK), floori(float(cz1) / CHUNK) + 1):
		for kx in range(floori(float(cx0) / CHUNK), floori(float(cx1) / CHUNK) + 1):
			var k := Vector2i(kx, kz)
			var c: PackedByteArray = _world.get(k, PackedByteArray())
			if c.is_empty():
				c = _blank()
			var m: PackedByteArray = _unsent.get(k, PackedByteArray())
			if m.is_empty():
				m = PackedByteArray()
				m.resize(CHUNK_CELLS)
			var any := false
			for cz in range(maxi(cz0, kz * CHUNK), mini(cz1, kz * CHUNK + CHUNK - 1) + 1):
				var row := posmod(cz, _n) * _n
				var crow := (cz - kz * CHUNK) * CHUNK
				for cx in range(maxi(cx0, kx * CHUNK), mini(cx1, kx * CHUNK + CHUNK - 1) + 1):
					var v := _h[row + posmod(cx, _n)]
					var j := crow + cx - kx * CHUNK
					if c[j] != v:
						c[j] = v
						m[j] = 1
						any = true
			if any:
				_world[k] = c
				_unsent[k] = m


## Fill the window's cells in [x0, x1) x [z0, z1) (world cells) from the chunks.
func _load_rect(x0: int, z0: int, x1: int, z1: int) -> void:
	if x1 <= x0 or z1 <= z0:
		return
	for cz in range(z0, z1):
		var row := posmod(cz, _n) * _n
		for cx in range(x0, x1):
			_h[row + posmod(cx, _n)] = 128
			_t[row + posmod(cx, _n)] = -1000000
	if _world.is_empty():
		return
	for kz in range(floori(float(z0) / CHUNK), floori(float(z1 - 1) / CHUNK) + 1):
		for kx in range(floori(float(x0) / CHUNK), floori(float(x1 - 1) / CHUNK) + 1):
			var c: PackedByteArray = _world.get(Vector2i(kx, kz), PackedByteArray())
			if not c.is_empty():
				_copy_in(kx, kz, c, x0, z0, x1, z1)


## Put chunk (kx, kz)'s cells that fall in [x0, x1) x [z0, z1) into the window.
func _copy_in(kx: int, kz: int, c: PackedByteArray, x0: int, z0: int, x1: int, z1: int) -> void:
	for cz in range(maxi(z0, kz * CHUNK), mini(z1, kz * CHUNK + CHUNK)):
		var row := posmod(cz, _n) * _n
		var crow := (cz - kz * CHUNK) * CHUNK
		for cx in range(maxi(x0, kx * CHUNK), mini(x1, kx * CHUNK + CHUNK)):
			var i := row + posmod(cx, _n)
			var v := c[crow + cx - kx * CHUNK]
			if _h[i] != v:
				_h[i] = v
				_dirty = true


## Merge one chunk from the server: it wins, except on cells we dug that it hasn't had yet;
## a chunk we're still to hand over (_queued) keeps whichever rut is deeper.
func _apply(k: Vector2i, data: PackedByteArray) -> void:
	var c: PackedByteArray = _world.get(k, PackedByteArray())
	var m: PackedByteArray = _unsent.get(k, PackedByteArray())
	if _queued.has(k) and not c.is_empty():
		for j in CHUNK_CELLS:
			if m.is_empty() or m[j] == 0:
				if absi(data[j] - 128) > absi(c[j] - 128):
					c[j] = data[j]
		data = c
	elif not m.is_empty() and not c.is_empty():
		for j in CHUNK_CELLS:
			if m[j] == 0:
				c[j] = data[j]
		data = c
	_world[k] = data
	_copy_in(k.x, k.y, data, _origin.x, _origin.y, _origin.x + _n, _origin.y + _n)


## Net: chunks from the server, [[kx, kz, base64 of gzip(CHUNK_CELLS bytes)], ...].
func apply_remote(list: Array) -> void:
	for e: Variant in list:
		if e is not Array or (e as Array).size() < 3:
			continue
		var raw := Marshalls.base64_to_raw(str(e[2]))
		if raw.is_empty():
			continue
		var data := raw.decompress(CHUNK_CELLS, FileAccess.COMPRESSION_GZIP)
		if data.size() == CHUNK_CELLS:
			_inbox.append([Vector2i(int(e[0]), int(e[1])), data])


## Net: we just joined a map's room. Hand it every rut we have (the server keeps the deeper
## one where both have one).
func send_all() -> void:
	for k: Vector2i in _world:
		_queued[k] = true


## Net: up to max_n chunks for the server, [[kx, kz, base64 of gzip(chunk + mask)], ...]. The
## mask's byte per cell: 1 = set it to ours, 2 = ours if it's the deeper rut, 0 = leave it.
func take_unsent(max_n: int) -> Array:
	var out := []
	for k: Vector2i in _unsent.keys():
		if out.size() >= max_n:
			return out
		var m: PackedByteArray = _unsent[k]
		_unsent.erase(k)
		if _queued.has(k):
			_queued.erase(k)
			m = _merge_mask(_world[k], m)
		out.append(_packet(k, m))
	for k: Vector2i in _queued.keys():
		if out.size() >= max_n:
			return out
		_queued.erase(k)
		var none := PackedByteArray()
		none.resize(CHUNK_CELLS)
		var m := _merge_mask(_world[k], none)
		if m.has(2):
			out.append(_packet(k, m))
	return out


func has_unsent() -> bool:
	return not _unsent.is_empty() or not _queued.is_empty()


static func _merge_mask(c: PackedByteArray, m: PackedByteArray) -> PackedByteArray:
	for j in CHUNK_CELLS:
		if m[j] == 0 and c[j] != 128:
			m[j] = 2
	return m


func _packet(k: Vector2i, m: PackedByteArray) -> Array:
	var buf: PackedByteArray = _world[k] + m
	return [k.x, k.y, Marshalls.raw_to_base64(buf.compress(FileAccess.COMPRESSION_GZIP))]


## Keep the rider in the middle of the window: when it moves, clear the cells it moved onto.
func _follow(at: Vector3) -> void:
	var want := Vector2i(floori(at.x / CELL) - _n / 2, floori(at.z / CELL) - _n / 2)
	var d := want - _origin
	if absi(d.x) < 16 and absi(d.y) < 16:
		return
	if absi(d.x) >= _n or absi(d.y) >= _n:
		_load_rect(want.x, want.y, want.x + _n, want.y + _n)
	else:
		if d.x != 0:
			var x0 := _origin.x + _n if d.x > 0 else want.x
			var x1 := want.x + _n if d.x > 0 else _origin.x
			_load_rect(x0, want.y, x1, want.y + _n)
		if d.y != 0:
			var z0 := _origin.y + _n if d.y > 0 else want.y
			var z1 := want.y + _n if d.y > 0 else _origin.y
			_load_rect(want.x, z0, want.x + _n, z1)
	_set_window(want)
	_dirty = true
