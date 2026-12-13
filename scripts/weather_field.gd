class_name WeatherField
extends Node
## Water and snow that react to the bike, in two small grids that follow the rider:
##
## - Water: a damped wave simulation (64 x 64 cells of 0.2 m, ~13 m across). Tyres rolling
##   through a puddle push the water down, raindrops land in it, and the rings and wakes spread,
##   bounce and die away. The ground shader bends the puddles' surface by the waves' slope.
## - Snow: how packed the snow is (128 x 128 cells of 0.25 m, 32 m across). The tyres pack a rut
##   wherever they roll; fresh snow falling fills it back in. The shader draws the rut, and
##   WeatherGround.drag_at() lets the bike roll faster in a packed line than through fresh powder.
##
## Both grids wrap around (a cell is world position mod the grid size), so as the rider moves
## nothing is copied: only the strip of cells the window moves onto is cleared. The water only
## steps while it has waves in it; the snow only uploads when a tyre or the snowfall changed
## it. With dry, bare ground nothing here runs at all.

const W_N := 64
const W_CELL := 0.2
const S_N := 128
const S_CELL := 0.25
const STEP := 1.0 / 30.0        # wave steps per second
const DAMP := 0.985

static var _snow_pack := PackedFloat32Array()
static var _s_origin := Vector2i(0, 0)       # the grid's lowest cell in world cells
static var _live := false

var bike: Bike
var _h := PackedFloat32Array()
var _prev := PackedFloat32Array()
var _w_origin := Vector2i(0, 0)
var _w_energy := 0.0
var _w_acc := 0.0
var _w_img: Image
var _w_tex: ImageTexture
var _w_bytes := PackedByteArray()
var _s_img: Image
var _s_tex: ImageTexture
var _s_bytes := PackedByteArray()
var _s_dirty := false
var _s_upload := 0.0
var _refill_row := 0
var _rng := RandomNumberGenerator.new()
var _last_contact := [Vector3.INF, Vector3.INF]
var _last_pack := [Vector3.INF, Vector3.INF]


func _init(b: Bike = null) -> void:
	bike = b


func _ready() -> void:
	_h.resize(W_N * W_N)
	_prev.resize(W_N * W_N)
	_w_bytes.resize(W_N * W_N)
	_w_bytes.fill(128)
	_w_img = Image.create_from_data(W_N, W_N, false, Image.FORMAT_L8, _w_bytes)
	_w_tex = ImageTexture.create_from_image(_w_img)
	_snow_pack.resize(S_N * S_N)
	_snow_pack.fill(0.0)
	_s_bytes.resize(S_N * S_N)
	_s_bytes.fill(0)
	_s_img = Image.create_from_data(S_N, S_N, false, Image.FORMAT_L8, _s_bytes)
	_s_tex = ImageTexture.create_from_image(_s_img)
	RenderingServer.global_shader_parameter_set("weather_wave_tex", _w_tex)
	RenderingServer.global_shader_parameter_set("weather_pack_tex", _s_tex)
	RenderingServer.global_shader_parameter_set("weather_pack_origin", Vector2(_s_origin) * S_CELL)
	_live = true
	_rng.randomize()


func _exit_tree() -> void:
	_live = false
	_snow_pack = PackedFloat32Array()


## How packed the snow is at a point: 0 fresh powder .. 1 a ridden-in rut.
static func packed_at(p: Vector3) -> float:
	if not _live or _snow_pack.is_empty():
		return 0.0
	var cx := floori(p.x / S_CELL)
	var cz := floori(p.z / S_CELL)
	if cx < _s_origin.x or cz < _s_origin.y or cx >= _s_origin.x + S_N or cz >= _s_origin.y + S_N:
		return 0.0
	return _snow_pack[posmod(cz, S_N) * S_N + posmod(cx, S_N)]


func _process(delta: float) -> void:
	if bike == null or not is_instance_valid(bike):
		return
	var at := bike.global_position
	RenderingServer.global_shader_parameter_set("weather_field_at", Vector2(at.x, at.z))
	var water := WeatherGround.puddles > 0.001
	var snow := WeatherGround.snow > 0.05
	if water:
		_water(delta, at)
	elif _w_energy > 0.0:
		_w_clear_all()
	if snow:
		_snow(delta, at)


# ------------------------------------------------------------------ water

func _water(delta: float, at: Vector3) -> void:
	_w_follow(at)
	var riding := not bike.is_crashed and not bike.freeze and bike.visible
	var speed := bike.linear_velocity.length()
	# tyres through a puddle: push the water down where the tyre is, more the faster you go
	for w in 2:
		var p: Vector3 = bike.contact_position[w]
		if riding and bike.grounded[w] and speed > 0.5:
			var pd := WeatherGround.puddle_at(p)
			if pd > 0.1:
				var last: Vector3 = _last_contact[w]
				# lay the push along the path since last frame, so fast tyres draw a wake
				var steps := clampi(int(last.distance_to(p) / W_CELL) + 1, 1, 6) if last != Vector3.INF else 1
				for i in steps:
					var q: Vector3 = p if steps == 1 else last.lerp(p, float(i + 1) / steps)
					_w_poke(q, -0.85 * pd * clampf(speed / 8.0, 0.3, 1.2))
		_last_contact[w] = p
	# raindrops: a few random hits each frame, more in heavier rain
	var drops := int(WeatherGround.rain * 60.0 * delta + _rng.randf())
	for i in drops:
		var q := at + Vector3(_rng.randf_range(-6.0, 6.0), 0.0, _rng.randf_range(-6.0, 6.0))
		_w_poke(q, -0.2)
	if _w_energy <= 0.0:
		return
	_w_acc += delta
	var stepped := false
	while _w_acc >= STEP:
		_w_acc -= STEP
		_w_step()
		stepped = true
	if stepped:
		_w_upload()


func _w_poke(p: Vector3, amount: float) -> void:
	var cx := floori(p.x / W_CELL)
	var cz := floori(p.z / W_CELL)
	if cx < _w_origin.x + 1 or cz < _w_origin.y + 1 or cx >= _w_origin.x + W_N - 1 or cz >= _w_origin.y + W_N - 1:
		return
	var i := posmod(cz, W_N) * W_N + posmod(cx, W_N)
	_h[i] = clampf(_h[i] + amount, -1.0, 1.0)
	_w_energy = 1.0


## One step of the wave equation on the wrapped grid; tracks how much is still moving so it can
## stop stepping when the water's still.
func _w_step() -> void:
	var nxt := _prev
	var h := _h
	var total := 0.0
	var n := W_N
	var last := n - 1
	for z in n:
		var row := z * n
		var up := (z - 1 if z > 0 else last) * n
		var dn := (z + 1 if z < last else 0) * n
		for x in n:
			var l := row + (x - 1 if x > 0 else last)
			var r := row + (x + 1 if x < last else 0)
			var v := ((h[l] + h[r] + h[up + x] + h[dn + x]) * 0.5 - nxt[row + x]) * DAMP
			nxt[row + x] = v
			total += absf(v)
	_prev = h
	_h = nxt
	if total < 0.5:
		_w_energy = 0.0
		_w_clear_all()


func _w_upload() -> void:
	var h := _h
	var b := _w_bytes
	for i in W_N * W_N:
		b[i] = clampi(int(128.0 + h[i] * 127.0), 0, 255)
	_w_img.set_data(W_N, W_N, false, Image.FORMAT_L8, b)
	_w_tex.update(_w_img)


func _w_clear_all() -> void:
	_h.fill(0.0)
	_prev.fill(0.0)
	_w_energy = 0.0
	_w_bytes.fill(128)
	_w_img.set_data(W_N, W_N, false, Image.FORMAT_L8, _w_bytes)
	_w_tex.update(_w_img)


## Keep the rider in the middle of the water window: when it moves, clear the cells it moved onto.
func _w_follow(at: Vector3) -> void:
	var want := Vector2i(floori(at.x / W_CELL) - W_N / 2, floori(at.z / W_CELL) - W_N / 2)
	var d := want - _w_origin
	if absi(d.x) < 4 and absi(d.y) < 4:
		return
	if absi(d.x) >= W_N or absi(d.y) >= W_N:
		_w_origin = want
		_h.fill(0.0)
		_prev.fill(0.0)
		return
	_h = _clear_strips(_h, W_N, _w_origin, want)
	_prev = _clear_strips(_prev, W_N, _w_origin, want)
	_w_origin = want


## Zero the cells of a wrapped grid that the window newly covers moving from `from` to `to`.
static func _clear_strips(a: PackedFloat32Array, n: int, from: Vector2i, to: Vector2i) -> PackedFloat32Array:
	var dx := to.x - from.x
	var dz := to.y - from.y
	if dx != 0:
		var x0 := from.x + n if dx > 0 else to.x
		var x1 := to.x + n if dx > 0 else from.x
		for cx in range(x0, x1):
			var col := posmod(cx, n)
			for z in n:
				a[z * n + col] = 0.0
	if dz != 0:
		var z0 := from.y + n if dz > 0 else to.y
		var z1 := to.y + n if dz > 0 else from.y
		for cz in range(z0, z1):
			var row := posmod(cz, n) * n
			for x in n:
				a[row + x] = 0.0
	return a


# ------------------------------------------------------------------ snow

func _snow(delta: float, at: Vector3) -> void:
	var want := Vector2i(floori(at.x / S_CELL) - S_N / 2, floori(at.z / S_CELL) - S_N / 2)
	var d := want - _s_origin
	if absi(d.x) >= 8 or absi(d.y) >= 8:
		if absi(d.x) >= S_N or absi(d.y) >= S_N:
			_snow_pack.fill(0.0)
		else:
			_snow_pack = _clear_strips(_snow_pack, S_N, _s_origin, want)
		_s_origin = want
		_s_dirty = true
		RenderingServer.global_shader_parameter_set("weather_pack_origin", Vector2(want) * S_CELL)
	# tyres pack a rut about a tyre wide: the cell under it and a little either side
	# each pass of a tyre packs the snow it rolls over (more in a skid), stamped every half cell
	# along its path since last frame so a fast tyre leaves an unbroken rut
	var riding := not bike.is_crashed and not bike.freeze and bike.visible
	var side := bike.global_transform.basis.x * (S_CELL * 0.6)
	for w in 2:
		var p: Vector3 = bike.contact_position[w]
		if not riding or not bike.grounded[w]:
			_last_pack[w] = Vector3.INF
			continue
		var skid: float = bike.contact_skid.x if w == 0 else bike.contact_skid.y
		var k := clampf(0.45 + 0.4 * skid, 0.0, 0.9)
		var last: Vector3 = _last_pack[w]
		if last == Vector3.INF or last.distance_to(p) > 4.0:
			_s_pack(p, k)                 # touching down: the first print
			_last_pack[w] = p
			continue
		var dist := last.distance_to(p)
		if dist < S_CELL * 0.5:
			continue                      # not onto new snow yet (standing still packs nothing more)
		var steps := maxi(int(dist / (S_CELL * 0.5)), 1)
		for i in steps:
			var q := last.lerp(p, float(i + 1) / steps)
			_s_pack(q, k)
			_s_pack(q + side, k * 0.4)
			_s_pack(q - side, k * 0.4)
		_last_pack[w] = p
	# falling snow fills the ruts back in: a few rows each frame, so the whole grid is covered
	# about once a second without a big loop in any one frame
	var fall := float(WeatherGround.snow_fall)
	if fall > 0.05:
		var rows := 8
		var fill := fall / 90.0 * (float(S_N) / rows) * delta     # ~90 s to fill a rut in heavy snow
		for r in rows:
			var row := ((_refill_row + r) % S_N) * S_N
			for x in S_N:
				var v := _snow_pack[row + x]
				if v > 0.0:
					_snow_pack[row + x] = maxf(v - fill, 0.0)
					_s_dirty = true
		_refill_row = (_refill_row + rows) % S_N
	_s_upload -= delta
	if _s_dirty and _s_upload <= 0.0:
		_s_upload = 1.0 / 15.0
		_s_dirty = false
		var b := _s_bytes
		for i in S_N * S_N:
			b[i] = int(_snow_pack[i] * 255.0)
		_s_img.set_data(S_N, S_N, false, Image.FORMAT_L8, b)
		_s_tex.update(_s_img)


func _s_pack(p: Vector3, k: float) -> void:
	var cx := floori(p.x / S_CELL)
	var cz := floori(p.z / S_CELL)
	if cx < _s_origin.x or cz < _s_origin.y or cx >= _s_origin.x + S_N or cz >= _s_origin.y + S_N:
		return
	var i := posmod(cz, S_N) * S_N + posmod(cx, S_N)
	var v := 1.0 - (1.0 - _snow_pack[i]) * (1.0 - k)
	if v != _snow_pack[i]:
		_snow_pack[i] = v
		_s_dirty = true
