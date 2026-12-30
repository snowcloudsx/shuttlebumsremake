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
## - The motocross bike ploughs (_plough): real ruts, up to M_CAP deep, with walls, a floor a tyre wide
##   and the soil that came out of it piled up beside it. Near the rider they're cut into the ground's
##   mesh (RutMesh), further off they're shaded like the others.
## - Past this map's reach a coarser one (RutFar) keeps showing them, out to ~75 m.
##
## Cells hold bytes (128 = flat, 0.625 mm a step, -8 .. +8 cm) so the texture uploads without a
## per-cell loop. What's deeper than 8 cm is in a second layer (_d: 128 = none, DEEP_STEP a step), stored
## and sent as chunks of its own at key + DEEP_KEY: the server passes them on like any others, and
## an older game puts them where nobody rides and sees the first 8 cm. The grid wraps (a cell is the world position mod the grid), so as the rider
## moves only the strip of cells the window moves onto is refilled (from _world).

const RutMesh := preload("res://scripts/rut_mesh.gd")
const RutFar := preload("res://scripts/rut_far.gd")
const CELL := 0.075
const SCALE := 0.08 / 128.0       # metres per byte step
const ROLL_DIG := 0.006           # m a rolling tyre presses into dry trail dirt per pass
const ROLL_CAP := 0.035           # deepest a rut gets from rolling alone
const SKID_DIG := 0.018           # m a full skid / hard carve digs per pass
const SKID_CAP := 0.055
const LIP := 0.012                # m of soil pushed up beside a skid / carve
const LIP_CAP := 0.03
## The motocross bike's ruts: what one pass takes out of soft dirt, rolling and with the motor (or a slide)
## tearing at it, and how deep they get in the end.
const M_ROLL_DIG := 0.013
const M_DIG := 0.055
const M_ROLL_CAP := 0.10
const M_CAP := 0.23
const M_FLOOR := 0.06             # half the floor's width: a tyre
const M_WALL := 1.75              # its walls' slope (60 deg: damp soil stands about that steep)
const M_LIP_W := 0.16             # the soil beside it: how wide it lies, how high it gets, how much of it stays
const M_LIP_CAP := 0.075
const M_LIP_KEEP := 0.6
const M_STEP := 0.11              # m of path dug at a time
const DEEP_STEP := 0.0015
const DEEP_KEY := Vector2i(1 << 19, 0)
const CHUNK := 32                 # cells a side of one stored / sent chunk (2.4 m)
const CHUNK_CELLS := CHUNK * CHUNK
const APPLY_PER_FRAME := 24       # chunks from the server merged in a frame (a join brings many)
## The wheels feel the ground as it was before your own tyres touched it in the last FRESH_TICKS
## (physics ticks): the groove a tyre is cutting right now, sampled on this grid, would jitter
## its walls under a steering wheel. Every older rut and skid mark is felt.
const FRESH_TICKS := 180

static var _n := 768
static var _h := PackedByteArray()
static var _d := PackedByteArray()         # the layer below 8 cm (see DEEP_STEP)
static var _d_old := PackedByteArray()
static var _h_old := PackedByteArray()     # a freshly dug cell's height before this pass (see FRESH_TICKS)
static var _t := PackedInt32Array()        # physics tick each cell was last dug
static var _origin := Vector2i(0, 0)       # the window's lowest cell, in world cells
static var _live := false
## How far each tyre (rear, front) of the motocross bike is sunk into the soil it's digging right now, m
static var sink := [0.0, 0.0]

var trail_wear := 1.0
var loose_soil := 1.0
var berm_build := 0.0
var brake_bumps := 0.0
var drive_bumps := 0.0
var bike: Bike
var mesh: RutMesh                 # the ground's shape round the deep ones
var far: RutFar                   # the ones further off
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
	_d.resize(_n * _n)
	_d.fill(128)
	_d_old = _d.duplicate()
	_t.resize(_n * _n)
	_t.fill(-1000000)
	sink = [0.0, 0.0]
	_img = Image.create(_n, 2 * _n + 4, false, Image.FORMAT_L8)
	_pack_layers()
	_tex = ImageTexture.create_from_image(_img)
	RenderingServer.global_shader_parameter_set("rut_tex", _tex)
	_set_window(Vector2i(0, 0))
	_live = true
	mesh = RutMesh.new(self)
	add_child(mesh)
	far = RutFar.new(self)
	add_child(far)


func _exit_tree() -> void:
	_live = false
	_h = PackedByteArray()
	_h_old = PackedByteArray()
	_d = PackedByteArray()
	_d_old = PackedByteArray()
	_t = PackedInt32Array()


## Both layers one above the other for the shader, each with its first and last row again round it (so
## it can be read smoothly across where the grid wraps).
# Blit straight into the reusable upload image. Growing a byte array for
# each of the six spans repeatedly copied the entire 1.1 MiB texture.
func _pack_layers() -> void:
	var src := Image.new()
	for layer in 2:
		src.set_data(_n, _n, false, Image.FORMAT_L8, _h if layer == 0 else _d)
		var top := layer * (_n + 2)
		_img.blit_rect(src, Rect2i(0, _n - 1, _n, 1), Vector2i(0, top))
		_img.blit_rect(src, Rect2i(0, 0, _n, _n), Vector2i(0, top + 1))
		_img.blit_rect(src, Rect2i(0, 0, _n, 1), Vector2i(0, top + _n + 1))


func _set_window(o: Vector2i) -> void:
	_origin = o
	# (x, z) of the window's corner and its size, metres: the shader reads the wrapped texture at
	# world / size and fades it out at the window's edges
	RenderingServer.global_shader_parameter_set("rut_window", Vector3(o.x * CELL, o.y * CELL, _n * CELL))


## Wipe every rut (a new map, a reset of the world).
func clear() -> void:
	sink = [0.0, 0.0]
	_h_old.fill(128)
	_d_old.fill(128)
	_h.fill(128)
	_d.fill(128)
	if mesh:
		mesh.clear()
	_t.fill(-1000000)
	_dirty = true
	_last = [Vector3.INF, Vector3.INF]
	if far:
		far.clear()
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
	var deep := 128
	for v in _d:
		deep = mini(deep, v)
	return "  RUTS deepest=%.1fcm lip=%.1fcm cells=%d" % [((lo - 128) * SCALE + (deep - 128) * DEEP_STEP) * 100.0, (hi - 128) * SCALE * 100.0, dug]


# ------------------------------------------------------------------ reading (Bike)

static func _cell(cx: int, cz: int, now: int) -> float:
	if cx < _origin.x or cz < _origin.y or cx >= _origin.x + _n or cz >= _origin.y + _n:
		return 0.0
	var i := posmod(cz, _n) * _n + posmod(cx, _n)
	if now - _t[i] <= FRESH_TICKS:
		return (_h_old[i] - 128) * SCALE + (_d_old[i] - 128) * DEEP_STEP
	return (_h[i] - 128) * SCALE + (_d[i] - 128) * DEEP_STEP


## Height of the ground's dug surface against the terrain at a point, metres (negative in a
## rut, positive on a lip), smoothly between cells, as the wheels feel it (FRESH_TICKS).
static func depth_at(p: Vector3) -> float:
	return _read(p, Engine.get_physics_frames())


## ... now: the physics tick it's read at (a big number: with what your own tyres just dug too)
static func _read(p: Vector3, now: int) -> float:
	if not _live:
		return 0.0
	var fx := p.x / CELL - 0.5
	var fz := p.z / CELL - 0.5
	var cx := floori(fx)
	var cz := floori(fz)
	var tx := fx - cx
	var tz := fz - cz
	var a := lerpf(_cell(cx, cz, now), _cell(cx + 1, cz, now), tx)
	var b := lerpf(_cell(cx, cz + 1, now), _cell(cx + 1, cz + 1, now), tx)
	return lerpf(a, b, tz)


## Where a wheel of radius r, rolling along f (flat), comes to rest on the dug ground at p. Along a rut
## it's on the floor of it; across one it's too big to drop to the bottom and rolls over the edges.
## (A bicycle's own shallow ruts are read straight, as they always were: only round deep ones it matters.)
static func wheel_depth(p: Vector3, f: Vector3, r: float, moto: bool) -> float:
	var h := depth_at(p)
	var k := 1.0 if moto else smoothstep(0.08, 0.12, -h)
	if k <= 0.0 or f == Vector3.ZERO:
		return h
	var top := h
	for s: float in [0.09, 0.18, 0.27]:
		var up := r - sqrt(maxf(r * r - s * s, 0.0))
		top = maxf(top, maxf(depth_at(p + f * s), depth_at(p - f * s)) - up)
	return lerpf(h, top, k)


## The dug surface's slope at a point (dh/dx, dh/dz): a groove's walls tilt toward its middle.
static func slope_at(p: Vector3) -> Vector2:
	if not _live:
		return Vector2.ZERO
	var e := CELL
	return Vector2(depth_at(p + Vector3(e, 0, 0)) - depth_at(p - Vector3(e, 0, 0)),
		depth_at(p + Vector3(0, 0, e)) - depth_at(p - Vector3(0, 0, e))) / (2.0 * e)


# ------------------------------------------------------------------ digging

func _physics_process(delta: float) -> void:
	if bike == null or not is_instance_valid(bike):
		return
	_follow(bike.global_position)
	var riding := trail_wear > 0.0 and not bike.is_crashed and not bike.freeze and bike.visible
	var snowy := WeatherGround.snow > 0.3
	var samples: Variant = bike.get("_dust_contacts")
	for w in 2:
		var p: Vector3 = bike.contact_position[w]
		sink[w] = move_toward(sink[w], 0.0, delta * 0.25)
		if not riding or snowy or not bike.grounded[w] or not bike.contact_terrain[w]:
			_last[w] = Vector3.INF
			continue
		var last: Vector3 = _last[w]
		if not bike.moto.is_empty():
			_moto_wheel(w, last, p, samples)
			continue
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
		var turn := berm_build * smoothstep(0.2, 0.75, absf(bike.lean)) * smoothstep(2.0, 7.0, bike.speed)
		_dig(last, p, soft, hard, side, lean_side, turn, _braking(w))
		_last[w] = p


func _process(delta: float) -> void:
	var n := mini(_inbox.size(), APPLY_PER_FRAME)
	for j in n:
		_apply(_inbox[j][0], _inbox[j][1])
	if n > 0:
		_inbox = _inbox.slice(n)
	_upload -= delta
	if _dirty and _upload <= 0.0:
		# (a deep rut opens right behind the tyre: it can't come late)
		_upload = 1.0 / 30.0 if bike and is_instance_valid(bike) and not bike.moto.is_empty() and _n > 512 else 1.0 / 15.0
		_dirty = false
		_pack_layers()
		_tex.update(_img)


func _braking(wheel: int) -> float:
	return brake_bumps * smoothstep(0.3, 0.95, bike.wheel_brake(wheel == 1)) * smoothstep(2.0, 8.0, bike.contact_speed[wheel])


## Anchored to the dirt so repeated braking deepens the same troughs. Two
## directions keep the spacing uneven and avoid flat lines on diagonal runs.
static func _corrugation(x: float, z: float) -> float:
	return 0.58 * sin(8.3 * x + 4.1 * z) + 0.42 * sin(7.7 * z - 3.9 * x)


## Dig the groove along one stretch of a tyre's path: every cell whose foot on the path falls in
## [a, b) gets the profile once (the stretches tile the path, so a cell is dug once a pass).
func _dig(a: Vector3, b: Vector3, soft: float, hard: float, side: Vector3, lean_side: float, turn := 0.0, braking := 0.0) -> void:
	if trail_wear <= 0.0:
		return
	var d := Vector2(b.x - a.x, b.z - a.z)
	var length := d.length()
	if length < 1e-4:
		return
	var dir := d / length
	var across := Vector2(-dir.y, dir.x)
	hard = maxf(hard, turn * 0.8)
	var half := lerpf(0.05, 0.09, hard) + 0.025 * turn                  # groove half-width, m
	var reach := half * (1.0 + hard + 0.55 * turn)               # out to the lips
	var dig := (ROLL_DIG * (1.0 - hard) + SKID_DIG * hard) * soft * trail_wear * (1.0 + 0.45 * turn)
	var cap := lerpf(ROLL_CAP, SKID_CAP, hard) * minf(soft, 1.4)
	var lip := LIP * hard * soft * trail_wear * loose_soil
	cap = minf(0.078, cap + 0.017 * turn)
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
				var ripple := 0.0
				if braking > 0.0:
					ripple = braking * _corrugation((cx + 0.5) * CELL, (cz + 0.5) * CELL)
				var depth := clampf(cap + ripple * 0.018, 0.002, 0.079)
				if h > -depth:
					h = maxf(h - dig * k * (1.0 + ripple * 0.8), -depth)
			elif lip > 0.0:
				var u := (r - half) / (reach - half)          # 0 at the groove's edge .. 1 outside
				var bump := sin(u * PI)
				# the outside of a carve gets most of the soil (lean > 0 is leaning right, so the
				# outside is the bike's left)
				var outside := 1.0
				if absf(lean_side) > 0.0:
					outside = 1.4 if signf(off * across.dot(s2)) == -lean_side else 0.6
				var bank := turn if outside > 1.0 else 0.0
				var top := LIP_CAP + 0.038 * bank
				if h < top:
					h = minf(h + lip * bump * outside * (1.0 + bank), top)
			var nb := clampi(roundi(h / SCALE) + 128, 0, 255)
			if nb != _h[i]:
				if now - _t[i] > FRESH_TICKS:
					_h_old[i] = _h[i]          # the ground as it was before this pass
					_d_old[i] = _d[i]
				_t[i] = now
				_h[i] = nb
				_dirty = true
				changed = true
	if changed:
		_store_rect(cx0, cz0, cx1, cz1)


## One wheel of the motocross bike on the ground this tick.
func _moto_wheel(w: int, last: Vector3, p: Vector3, samples: Variant) -> void:
	if last == Vector3.INF or last.distance_to(p) > 2.0:
		_last[w] = p
		return
	if last.distance_to(p) < M_STEP:
		return
	var dirt := 1.0
	var scrub := 0.0
	if samples is Array:
		var s: Object = (samples as Array)[w]
		dirt = float(s.get("dirt"))
		scrub = float(s.get("strength"))
	# (knobbly tyres and a motor tear turf open too, just not as deep)
	var soft := lerpf(0.7, 1.0, smoothstep(0.2, 0.7, dirt)) * (1.0 + 0.5 * WeatherGround.wet)
	var slide := clampf(maxf(bike.contact_skid[w], smoothstep(0.2, 0.6, scrub)), 0.0, 1.0)
	var power := slide
	var drive := 0.0
	if w == 0:
		# the slower it goes on the gas, the longer the tyre tears at the same spot
		var v: float = absf(bike.contact_speed[0])
		var gas := smoothstep(0.15, 0.9, Bike.TireDust.motor_dig(bike)) * lerpf(1.0, 0.55, smoothstep(5.0, 20.0, v))
		power = maxf(power, gas)
		drive = drive_bumps * gas * smoothstep(1.5,6.0,v)
	else:
		power *= 0.6                      # the front pushes, it doesn't tear
	var side := bike.global_transform.basis.x
	var got := _plough(last, p, soft, power, Vector2(side.x, side.z).normalized(), clampf(bike.lean / 0.6, -1.0, 1.0), 1.0 if w == 0 else 0.6, _braking(w), drive)
	sink[w] = lerpf(sink[w], minf(got, 0.05), 0.35)
	_last[w] = p


static func _rough(x: float, z: float) -> float:
	var v := sin(x * 127.1 + z * 311.7) * 43758.5453
	return v - floorf(v)


## Plough the stretch a..b: a floor a tyre wide with standing walls, as deep as it was here plus what this
## pass takes (less and less: it's harder further down), and the soil out of it piled up beside it,
## most of it on the outside of a turn. lean: -1 .. 1, right positive. Returns how much deeper it got, m.
func _plough(a: Vector3, b: Vector3, soft: float, power: float, right: Vector2, lean: float, share := 1.0, braking := 0.0, drive := 0.0) -> float:
	var dir := Vector2(b.x - a.x, b.z - a.z)
	var length := dir.length()
	if length < 1e-4:
		return 0.0
	dir /= length
	var across := Vector2(-dir.y, dir.x)
	var mid := (a + b) * 0.5
	var was := maxf(0.0, -_read(mid, 1 << 60))
	var turn := berm_build * absf(lean)
	var ripple := braking * _corrugation(mid.x, mid.z) if braking > 0.0 else 0.0
	if drive > 0.0:
		# Longer than braking bumps, fixed to the ground so repeated exits
		# deepen one line. Wet soil takes a deeper imprint at the same load.
		var churn := _corrugation(mid.x*0.51+2.0,mid.z*0.51-4.0)
		ripple = clampf(ripple + drive * churn * (1.0+0.4*WeatherGround.wet),-1.0,1.0)
	var cap := lerpf(M_ROLL_CAP, M_CAP, power) * minf(soft, 1.15)
	cap = clampf(cap + turn * 0.022 + ripple * 0.023, 0.01, 0.268)
	# (uneven along the way, about a wheel's length to a lump: ground isn't the same everywhere)
	var lump := 1.0 + 0.25 * sin(mid.x * 5.1 + mid.z * 2.3) + 0.2 * sin(mid.z * 6.7 - mid.x * 1.9) + 0.15 * sin(mid.x * 13.7 - mid.z * 11.3)
	var dig := lerpf(M_ROLL_DIG, M_DIG, power) * soft * share * lump * maxf(0.0, 1.0 - pow(was / cap, 1.5))
	dig *= trail_wear * (1.0 + turn * 0.35) * (1.0 + ripple * 0.7)
	if trail_wear > 1.0 or turn > 0.0 or braking > 0.0 or drive > 0.0:
		dig = minf(dig, maxf(0.0, 128.0 * SCALE + 127.0 * DEEP_STEP - was))
	var deep := was + dig
	if dig < 0.0005:
		return 0.0
	# leaning, the wall on the outside is cut steep and the inside one is laid back
	var out_sign := -signf(lean) * signf(across.dot(right)) if lean != 0.0 else 1.0
	var tilt := absf(lean)
	var floor_w := (M_FLOOR + 0.02 * power) * (1.0 + 0.3 * sin(mid.x * 3.7 - mid.z * 4.9))
	var wall_out := M_WALL * (1.0 + 0.35 * tilt + 0.22 * turn)
	var wall_in := M_WALL * (1.0 - 0.35 * tilt)
	var reach := floor_w + deep / wall_in + M_LIP_W
	var cx0 := maxi(floori((minf(a.x, b.x) - reach) / CELL), _origin.x)
	var cz0 := maxi(floori((minf(a.z, b.z) - reach) / CELL), _origin.y)
	var cx1 := mini(floori((maxf(a.x, b.x) + reach) / CELL), _origin.x + _n - 1)
	var cz1 := mini(floori((maxf(a.z, b.z) + reach) / CELL), _origin.y + _n - 1)
	var now := Engine.get_physics_frames()
	var lips := []
	var took := 0.0
	for cz in range(cz0, cz1 + 1):
		var row := posmod(cz, _n) * _n
		for cx in range(cx0, cx1 + 1):
			var x := (cx + 0.5) * CELL - a.x
			var z := (cz + 0.5) * CELL - a.z
			var t := x * dir.x + z * dir.y
			if t < 0.0 or t >= length:
				continue
			var off := (x * across.x + z * across.y) * out_sign      # + the outside
			var r := absf(off)
			var wall := wall_out if off > 0.0 else wall_in
			var edge := floor_w + deep / wall
			if r >= edge + M_LIP_W:
				continue
			var i := row + posmod(cx, _n)
			var h := (_h[i] - 128) * SCALE + (_d[i] - 128) * DEEP_STEP
			if r < edge:
				# (the floor's a little round, like the tyre)
				var want := -deep + maxf(0.0, r - floor_w) * wall + 0.12 * minf(r, floor_w) * r / floor_w
				if want < h:
					took += h - want
					_put(i, want, now)
			else:
				lips.append([i, sin((r - edge) / M_LIP_W * PI), (1.0 + 0.6 * tilt + 0.35 * turn) if off > 0.0 else (1.0 - 0.6 * tilt - 0.35 * turn), _rough(cx, cz)])
	# the soil: what came out per metre, spread over both shoulders in lumps
	var pile := took * CELL * CELL / length * M_LIP_KEEP / (2.0 * M_LIP_W * 0.64) * loose_soil
	for l: Array in lips:
		var h := (_h[l[0]] - 128) * SCALE + (_d[l[0]] - 128) * DEEP_STEP
		var top := M_LIP_CAP * float(l[2]) * (0.55 + 0.6 * float(l[3]))
		if h < top:
			_put(l[0], minf(h + pile * float(l[1]) * float(l[2]) * (0.1 + 1.8 * float(l[3])), top), now)
	_dirty = true
	_store_rect(cx0, cz0, cx1, cz1, deep > 0.07)
	if mesh:
		mesh.mark(cx0 - 1, cz0 - 1, cx1 + 1, cz1 + 1)
	return dig


## Set a cell's height, m, in both layers.
func _put(i: int, h: float, now: int) -> void:
	if now - _t[i] > FRESH_TICKS:
		_h_old[i] = _h[i]
		_d_old[i] = _d[i]
	_t[i] = now
	_h[i] = clampi(roundi(h / SCALE) + 128, 0, 255)
	_d[i] = clampi(128 + roundi(minf(0.0, h + 128.0 * SCALE) / DEEP_STEP), 1, 128)


## Flat again between two world cells (the lip's cut out and built up again).
func fill(lo: Vector2i, hi: Vector2i) -> void:
	for k: Vector2i in _world:
		var at := k - DEEP_KEY if k.x > DEEP_KEY.x / 2 else k
		if (at.x + 1) * CHUNK <= lo.x or at.x * CHUNK >= hi.x or (at.y + 1) * CHUNK <= lo.y or at.y * CHUNK >= hi.y:
			continue
		var cells: PackedByteArray = _world[k]
		for z in range(maxi(lo.y, at.y * CHUNK), mini(hi.y, at.y * CHUNK + CHUNK)):
			for x in range(maxi(lo.x, at.x * CHUNK), mini(hi.x, at.x * CHUNK + CHUNK)):
				cells[(z - at.y * CHUNK) * CHUNK + x - at.x * CHUNK] = 128
		_world[k] = cells
		if far:
			far.mark(at)
	_load_rect(maxi(lo.x, _origin.x), maxi(lo.y, _origin.y), mini(hi.x, _origin.x + _n), mini(hi.y, _origin.y + _n))
	_dirty = true


# ------------------------------------------------------------------ the whole map's ruts

static func _blank() -> PackedByteArray:
	var c := PackedByteArray()
	c.resize(CHUNK_CELLS)
	c.fill(128)
	return c


## Copy the window's cells in [cx0, cx1] x [cz0, cz1] (world cells, inside the window) into the
## chunks, marking the ones that changed for the server.
func _store_rect(cx0: int, cz0: int, cx1: int, cz1: int, deep := false) -> void:
	for kz in range(floori(float(cz0) / CHUNK), floori(float(cz1) / CHUNK) + 1):
		for kx in range(floori(float(cx0) / CHUNK), floori(float(cx1) / CHUNK) + 1):
			_store(Vector2i(kx, kz), Vector2i(kx, kz), _h, cx0, cz0, cx1, cz1)
			if deep or _world.has(Vector2i(kx, kz) + DEEP_KEY):
				_store(Vector2i(kx, kz), Vector2i(kx, kz) + DEEP_KEY, _d, cx0, cz0, cx1, cz1)


## ... one layer's (at: the chunk on the ground, k: what it's kept as)
func _store(at: Vector2i, k: Vector2i, layer: PackedByteArray, cx0: int, cz0: int, cx1: int, cz1: int) -> void:
	var c: PackedByteArray = _world.get(k, PackedByteArray())
	if c.is_empty():
		c = _blank()
	var m: PackedByteArray = _unsent.get(k, PackedByteArray())
	if m.is_empty():
		m = PackedByteArray()
		m.resize(CHUNK_CELLS)
	var any := false
	for cz in range(maxi(cz0, at.y * CHUNK), mini(cz1, at.y * CHUNK + CHUNK - 1) + 1):
		var row := posmod(cz, _n) * _n
		var crow := (cz - at.y * CHUNK) * CHUNK
		for cx in range(maxi(cx0, at.x * CHUNK), mini(cx1, at.x * CHUNK + CHUNK - 1) + 1):
			var v := layer[row + posmod(cx, _n)]
			var j := crow + cx - at.x * CHUNK
			if c[j] != v:
				c[j] = v
				m[j] = 1
				any = true
	if any:
		_world[k] = c
		_unsent[k] = m
		if far and k == at:
			far.mark(k)


## Only stored chunks can contain non-flat cells. Clear the outgoing strips in
## their OLD world coordinates before reading either incoming strip, since a
## diagonal move reuses their shared corner in both axes of the circular buffer.
func _clear_stored(x0: int, z0: int, x1: int, z1: int) -> void:
	if x1 <= x0 or z1 <= z0 or _world.is_empty():
		return
	for kz in range(floori(float(z0) / CHUNK), floori(float(z1 - 1) / CHUNK) + 1):
		for kx in range(floori(float(x0) / CHUNK), floori(float(x1 - 1) / CHUNK) + 1):
			var key := Vector2i(kx, kz)
			if not _world.has(key) and not _world.has(key + DEEP_KEY):
				continue
			var left := maxi(x0, kx * CHUNK)
			var right := mini(x1, (kx + 1) * CHUNK)
			for z in range(maxi(z0, kz * CHUNK), mini(z1, (kz + 1) * CHUNK)):
				var first := posmod(z, _n) * _n + posmod(left, _n)
				# _n is a multiple of CHUNK, so this span never crosses a row.
				for i in range(first, first + right - left):
					_h[i] = 128
					_d[i] = 128
					_t[i] = -1000000
			_dirty = true


func _load_rect(x0: int, z0: int, x1: int, z1: int) -> void:
	if x1 <= x0 or z1 <= z0:
		return
	_clear_stored(x0, z0, x1, z1)
	_load_chunks(x0, z0, x1, z1)


## ... what's been dug there, into cells that are blank already.
func _load_chunks(x0: int, z0: int, x1: int, z1: int) -> void:
	if _world.is_empty():
		return
	for kz in range(floori(float(z0) / CHUNK), floori(float(z1 - 1) / CHUNK) + 1):
		for kx in range(floori(float(x0) / CHUNK), floori(float(x1 - 1) / CHUNK) + 1):
			for deep: bool in [false, true]:
				var c: PackedByteArray = _world.get(Vector2i(kx, kz) + (DEEP_KEY if deep else Vector2i.ZERO), PackedByteArray())
				if not c.is_empty():
					_copy_in(kx, kz, c, x0, z0, x1, z1, deep)


## Put chunk (kx, kz)'s cells that fall in [x0, x1) x [z0, z1) into the window.
func _copy_in(kx: int, kz: int, c: PackedByteArray, x0: int, z0: int, x1: int, z1: int, deep := false) -> void:
	var low := 128
	for cz in range(maxi(z0, kz * CHUNK), mini(z1, kz * CHUNK + CHUNK)):
		var row := posmod(cz, _n) * _n
		var crow := (cz - kz * CHUNK) * CHUNK
		for cx in range(maxi(x0, kx * CHUNK), mini(x1, kx * CHUNK + CHUNK)):
			var i := row + posmod(cx, _n)
			var v := c[crow + cx - kx * CHUNK]
			low = mini(low, v)
			if deep:
				if _d[i] != v:
					_d[i] = v
					_dirty = true
			elif _h[i] != v:
				_h[i] = v
				_dirty = true
	# (the ground's cut open there: all of the deep ones, and from 4.5 cm)
	if mesh and low < (128 if deep else 56):
		mesh.mark(kx * CHUNK - 1, kz * CHUNK - 1, kx * CHUNK + CHUNK, kz * CHUNK + CHUNK)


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
	var deep := k.x > DEEP_KEY.x / 2
	var at := k - DEEP_KEY if deep else k
	if far and not deep:
		far.mark(k)
	_copy_in(at.x, at.y, data, _origin.x, _origin.y, _origin.x + _n, _origin.y + _n, deep)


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
	if far:
		far.follow(at)
	var want := Vector2i(floori(at.x / CELL) - _n / 2, floori(at.z / CELL) - _n / 2)
	var d := want - _origin
	if absi(d.x) < 16 and absi(d.y) < 16:
		return
	if absi(d.x) + absi(d.y) > _n / 4:
		# a respawn, or the first look round: all of it again. (Blanked a cell at a time, this froze
		# the game for 0.15 s on a laptop.)
		_h.fill(128)
		_d.fill(128)
		_t.fill(-1000000)
		_load_chunks(want.x, want.y, want.x + _n, want.y + _n)
		_dirty = true
	else:
		var x0 := mini(_origin.x, want.x)
		var x1 := maxi(_origin.x, want.x)
		var z0 := mini(_origin.y, want.y)
		var z1 := maxi(_origin.y, want.y)
		var ox := _n if d.x < 0 else 0
		var oz := _n if d.y < 0 else 0
		if d.x != 0:
			_clear_stored(x0 + ox, _origin.y, x1 + ox, _origin.y + _n)
		if d.y != 0:
			_clear_stored(x1, z0 + oz, x0 + _n, z1 + oz)
		if d.x != 0:
			_load_chunks(x0 + _n - ox, want.y, x1 + _n - ox, want.y + _n)
		if d.y != 0:
			_load_chunks(x1, z0 + _n - oz, x0 + _n, z1 + _n - oz)
	_set_window(want)
