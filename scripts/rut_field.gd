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
## - The ground slowly settles back flat: a deep rut lasts a few minutes.
##
## Cells hold bytes (128 = flat, 0.625 mm a step, -8 .. +8 cm) so the texture uploads without a
## per-cell loop. The grid wraps (a cell is the world position mod the grid), so as the rider
## moves only the strip of cells the window moves onto is cleared, as in WeatherField.

const CELL := 0.075
const SCALE := 0.08 / 128.0       # metres per byte step
const ROLL_DIG := 0.006           # m a rolling tyre presses into dry trail dirt per pass
const ROLL_CAP := 0.035           # deepest a rut gets from rolling alone
const SKID_DIG := 0.018           # m a full skid / hard carve digs per pass
const SKID_CAP := 0.055
const LIP := 0.012                # m of soil pushed up beside a skid / carve
const LIP_CAP := 0.03
const SETTLE_ROWS := 3            # rows settled back one step a frame (~4 s a full pass at 60 fps)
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
var _settle_row := 0
var _any := false                 # anything dug since the last full settle pass found it all flat
var _flat_rows := 0
var _last := [Vector3.INF, Vector3.INF]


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
	_any = false
	_last = [Vector3.INF, Vector3.INF]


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
		if w == 1:
			hard *= 0.7               # the front ploughs less than a locked / drifting rear
		# which side the soil is thrown to in a carve: away from the way the bike's leaning
		var side := bike.global_transform.basis.x
		side = Vector3(side.x, 0.0, side.z).normalized()
		var lean_side := signf(bike.lean)
		_dig(last, p, soft, hard, side, lean_side)
		_last[w] = p


func _process(delta: float) -> void:
	_settle()
	_upload -= delta
	if _dirty and _upload <= 0.0:
		_upload = 1.0 / 15.0
		_dirty = false
		_img.set_data(_n, _n, false, Image.FORMAT_L8, _h)
		_tex.update(_img)


## Dig the groove along one stretch of a tyre's path: every cell whose foot on the path falls in
## [a, b) gets the profile once (the stretches tile the path, so a cell is dug once a pass).
func _dig(a: Vector3, b: Vector3, soft: float, hard: float, side: Vector3, lean_side: float) -> void:
	var d := Vector2(b.x - a.x, b.z - a.z)
	var length := d.length()
	if length < 1e-4:
		return
	var dir := d / length
	var across := Vector2(-dir.y, dir.x)
	var half := lerpf(0.05, 0.09, hard)                  # groove half-width, m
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
				_any = true


## The ground slowly settles back flat: a few rows a frame each move one step toward flat.
func _settle() -> void:
	if not _any:
		return
	var changed := false
	for r in SETTLE_ROWS:
		var row := ((_settle_row + r) % _n) * _n
		for x in _n:
			var v := _h[row + x]
			if v != 128:
				_h[row + x] = v + 1 if v < 128 else v - 1
				changed = true
	_settle_row = (_settle_row + SETTLE_ROWS) % _n
	if changed:
		_dirty = true
		_flat_rows = 0
	else:
		_flat_rows += SETTLE_ROWS
		if _flat_rows >= _n:
			_any = false             # a whole pass found nothing: stop until the next dig


## Keep the rider in the middle of the window: when it moves, clear the cells it moved onto.
func _follow(at: Vector3) -> void:
	var want := Vector2i(floori(at.x / CELL) - _n / 2, floori(at.z / CELL) - _n / 2)
	var d := want - _origin
	if absi(d.x) < 16 and absi(d.y) < 16:
		return
	if absi(d.x) >= _n or absi(d.y) >= _n:
		_h.fill(128)
		_t.fill(-1000000)
	else:
		if d.x != 0:
			var x0 := _origin.x + _n if d.x > 0 else want.x
			var x1 := want.x + _n if d.x > 0 else _origin.x
			for cx in range(x0, x1):
				var col := posmod(cx, _n)
				for z in _n:
					_h[z * _n + col] = 128
					_t[z * _n + col] = -1000000
		if d.y != 0:
			var z0 := _origin.y + _n if d.y > 0 else want.y
			var z1 := want.y + _n if d.y > 0 else _origin.y
			for cz in range(z0, z1):
				var row := posmod(cz, _n) * _n
				for x in _n:
					_h[row + x] = 128
					_t[row + x] = -1000000
	_set_window(want)
	_dirty = true
