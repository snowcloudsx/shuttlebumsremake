class_name PhysicsPark
extends Node3D
## Physics test park (user request): one lane per riding feature, each with a start set up for
## it (place, heading and entry speed), opened from Settings > Physics test park.
##
## It sits off the map (x ~ 700, y = -80): out of the terrain's shadow, below its edge height so
## the chase camera / head cam / audio ignore the terrain there (they already do that for the
## autotest pad), and falling off it trips main.gd's usual reset below y = -120.
## The floor carries a 1 m checker so speed and distance read at a glance.
##
## In the park: R restarts the station (main.gd reset), [ and ] step through stations.
## main.gd: park = PhysicsPark.new(); park.bike = bike; add_child(park); park.build();
##          spawn(i) -> {"xf": Transform3D, "vel": Vector3}; station_requested(i) for [ / ].

signal station_requested(index: int)

const ORIGIN := Vector3(700.0, -80.0, 0.0)
const G := 9.8

## key, title, what to try there
const STATIONS := [
	["flat", "Flat pad", "pedal, brake, skids, wheelies, manuals, carving"],
	["berms", "Berms", "four big berms banked to 60°: carry 45-70 km/h, ride higher the faster you go; then a hairpin"],
	["tables", "Tabletops", "0.8 m, 1.5 m, 2.2 m tables: pop, pump the backside, whips"],
	["gap_s", "Gap jump 5 m", "1.2 m lip at 30°: clears with no input"],
	["gap_m", "Gap jump 8 m", "1.6 m lip at 32°: whips and tables"],
	["gap_l", "Big gap 12 m", "2.4 m lip at 35°: big whips, flips"],
	["drop1", "Drop 1 m", "to flat: absorb the landing"],
	["drop2", "Drop 2 m", "to flat"],
	["drop4", "Drop 4 m", "to flat: bottom-out / crash threshold"],
	["drop_tr", "Drop 4 m to transition", "onto a 30° landing: should feel smooth"],
	["rollers", "Pump rollers", "ten 0.7 m rollers: pump for speed, manual them"],
	["rocks", "Rock garden & roots", "slabs, square edges and roots across the line"],
	["steep25", "Steep 25°", "braking on a long descent, G-out at the bottom"],
	["steep35", "Steep 35° chute", "front-brake limit, rear skid, G-out"],
	["camber15", "Off-camber 15°", "riding across a side slope"],
	["camber25", "Off-camber 25°", "steep side slope: grip limit"],
	["bowl", "Bowl wall (video 4)", "hardpack bowl side: flat floor into a 3.6 m bank, 76° at the top, brick wall + fence; carve high, roost the top"],
]

const FLOOR := Color(0.46, 0.50, 0.44)
const DIRT := Color(0.66, 0.50, 0.38)
const DIRT_SIDE := Color(0.50, 0.38, 0.28)
const BERM := Color(0.60, 0.45, 0.33)
const ROCK := Color(0.80, 0.79, 0.75)
const ROOT := Color(0.32, 0.23, 0.16)

var bike: Node3D
var current := 0
var _spawns := {}            # key -> {"xf", "vel"}
var _geo: TrailRocks.Geo
var _mat: StandardMaterial3D
var _hint: Label
var _active := false
## Centre line through the berm lane (world x, z every ~1 m), for tests and ghost lines.
var berm_line := PackedVector2Array()


static func station_titles() -> Array:
	var out := []
	for s: Array in STATIONS:
		out.append(s[1])
	return out


func spawn(index: int) -> Dictionary:
	index = posmod(index, STATIONS.size())
	current = index
	return _spawns[STATIONS[index][0]]


func build() -> void:
	var t0 := Time.get_ticks_msec()
	name = "PhysicsPark"
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.roughness = 0.95
	_mat.albedo_texture = _checker()
	_mat.uv1_triplanar = true
	_mat.uv1_world_triplanar = true
	_mat.uv1_scale = Vector3(0.5, 0.5, 0.5)      # 1 m squares (texture is 2 x 2)
	_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_geo = TrailRocks.Geo.new()
	_floor()
	_lane_berms(-120.0)
	_lane_flat(-140.0)
	_lane_tables(-100.0)
	_lane_gap("gap_s", -75.0, 1.2, 30.0, 5.0)
	_lane_gap("gap_m", -50.0, 1.6, 32.0, 8.0)
	_lane_gap("gap_l", -20.0, 2.4, 35.0, 12.0)
	_lane_drop("drop1", 10.0, 1.0, false, 7.5)
	_lane_drop("drop2", 30.0, 2.0, false, 8.0)
	_lane_drop("drop4", 50.0, 4.0, false, 7.0)
	_lane_drop("drop_tr", 75.0, 4.0, true, 7.0)
	_lane_rollers(105.0)
	_lane_rocks(130.0)
	_lane_steep("steep25", 160.0, 25.0, 40.0)
	_lane_steep("steep35", 190.0, 35.0, 30.0)
	_lane_camber("camber15", 225.0, 15.0)
	_lane_camber("camber25", 258.0, 25.0)
	_lane_bowl()
	_finish()
	_build_hint()
	print("physics park: %d stations, %d ms" % [STATIONS.size(), Time.get_ticks_msec() - t0])


# ---------------------------------------------------------------- lanes

func _start(key: String, x: float, h: float, speed: float, z := 200.0) -> void:
	var p := ORIGIN + Vector3(x, h, z)
	_spawns[key] = {"xf": Transform3D(Basis(), p), "vel": Vector3(0.0, 0.0, -speed)}
	var title := ""
	for s: Array in STATIONS:
		if s[0] == key:
			title = s[1]
	var sign := Label3D.new()
	sign.text = title
	sign.font_size = 96
	sign.pixel_size = 0.012
	sign.outline_size = 18
	sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sign.position = p + Vector3(3.5, 2.6, -9.0)    # ahead and to the right of the start
	add_child(sign)


func _lane_flat(x: float) -> void:
	_start("flat", x, 0.0, 0.0, 240.0)


func _lane_tables(x: float) -> void:
	var p := _Profile.new()
	p.line(0.0, 25.0)
	for t: Array in [[0.8, 25.0, 3.0, 22.0], [1.5, 30.0, 5.0, 26.0], [2.2, 33.0, 6.0, 28.0]]:
		_table(p, t[0], t[1], t[2], t[3])
		p.line(0.0, 22.0)
	_loft(p.pts, x, 200.0, 5.0, DIRT)
	_start("tables", x, 0.02, 8.0)


func _table(p: _Profile, h: float, lip_deg: float, deck: float, land_deg: float) -> void:
	var r := h * 0.55 / (1.0 - cos(deg_to_rad(lip_deg)))
	p.turn(0.0, lip_deg, r)
	p.to_height(lip_deg, h)
	p.line(0.0, deck)
	p.turn(0.0, -land_deg, 1.5)
	var tr := 5.0
	var drop_t := tr * (1.0 - cos(deg_to_rad(land_deg)))
	p.line(-land_deg, maxf((p.h() - drop_t) / sin(deg_to_rad(land_deg)), 0.1))
	p.turn(-land_deg, 0.0, tr)
	p.settle()


## Kicker, open gap, landing. The entry speed is set from the jump (ballistic range at the lip
## speed, +10 % so the rider lands on the slope past the knuckle) plus the climb up the kicker.
func _lane_gap(key: String, x: float, h: float, lip_deg: float, gap: float) -> void:
	var a := deg_to_rad(lip_deg)
	var kick := _Profile.new()
	kick.line(0.0, 18.0)
	var r := h / (1.0 - cos(a))
	kick.turn(0.0, lip_deg, r)
	var lip_s := kick.s()
	kick.line(-55.0, h / sin(deg_to_rad(55.0)))
	_loft(kick.pts, x, 200.0, 4.5, DIRT)
	# landing: back wall, short deck, knuckle at lip height `gap` past the lip, 28° slope
	var land := _Profile.new()
	var back := h / tan(deg_to_rad(55.0))
	var start := lip_s + gap - back - 1.0
	land.at(start, 0.0)
	land.line(55.0, h / sin(deg_to_rad(55.0)))
	land.line(0.0, 1.0)
	var b := 28.0
	land.turn(0.0, -b, 2.5)
	var tr := 8.0
	var drop_t := tr * (1.0 - cos(deg_to_rad(b)))
	land.line(-b, maxf((land.h() - drop_t) / sin(deg_to_rad(b)), 0.1))
	land.turn(-b, 0.0, tr)
	land.settle()
	land.line(0.0, 20.0)
	_loft(land.pts, x, 200.0, 6.0, DIRT)
	var v_lip := Bike.flight_speed(gap, 0.0, a) * 1.1
	_start(key, x, 0.02, sqrt(v_lip * v_lip + 2.0 * G * h) * 1.04)


func _lane_drop(key: String, x: float, h: float, transition: bool, speed: float) -> void:
	# deck with a short ramp up behind the start so nothing is a wall to ride into
	var p := _Profile.new()
	p.line(0.0, 26.0, h)
	p.line(-89.0, h)
	_loft(p.pts, x, 200.0, 5.0, DIRT)
	if transition:
		var land := _Profile.new()
		land.at(26.0 + 0.8, h - 1.2)
		var b := 30.0
		var tr := 7.0
		var drop_t := tr * (1.0 - cos(deg_to_rad(b)))
		land.line(-b, maxf((land.h() - drop_t) / sin(deg_to_rad(b)), 0.1))
		land.turn(-b, 0.0, tr)
		land.settle()
		land.line(0.0, 15.0)
		_loft(land.pts, x, 200.0, 6.0, DIRT)
	_start(key, x, h + 0.02, speed, 197.0)


func _lane_rollers(x: float) -> void:
	var p := _Profile.new()
	p.line(0.0, 20.0)
	var s0 := p.s()
	var wave := 6.0
	var amp := 0.7
	var n := 10
	var steps := n * 24
	for i in steps + 1:
		var s := s0 + wave * n * float(i) / steps
		p.pts.append(Vector2(s, amp * 0.5 * (1.0 - cos(TAU * (s - s0) / wave))))
	p.line(0.0, 20.0)
	_loft(p.pts, x, 200.0, 4.0, DIRT)
	_start("rollers", x, 0.02, 6.0)


func _lane_rocks(x: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var z0 := 175.0
	for i in 70:
		var z := z0 - rng.randf() * 45.0
		var px := x + rng.randf_range(-2.4, 2.4)
		var size := Vector3(rng.randf_range(0.35, 1.0), rng.randf_range(0.08, 0.28), rng.randf_range(0.35, 1.0))
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.15, 0.15))
		_box_geo(Transform3D(basis, ORIGIN + Vector3(px, size.y * 0.35, z)), size, ROCK * rng.randf_range(0.85, 1.05))
	# a few square edges you have to pop or roll
	for z: float in [142.0, 136.0]:
		_box_geo(Transform3D(Basis(), ORIGIN + Vector3(x, 0.09, z)), Vector3(5.0, 0.18, 1.2), ROCK * 0.9)
	# roots across the line, at different angles
	for i in 9:
		var z := 128.0 - i * 3.2
		var r := rng.randf_range(0.05, 0.1)
		var yaw := rng.randf_range(-0.5, 0.5)
		_cyl_geo(ORIGIN + Vector3(x, r * 0.45, z), yaw, 6.0, r, ROOT)
	_start("rocks", x, 0.02, 6.0)


func _lane_steep(key: String, x: float, deg: float, length: float) -> void:
	var a := deg_to_rad(deg)
	var top := length * sin(a) + 3.0
	var p := _Profile.new()
	p.line(0.0, 14.0, top)
	p.turn(0.0, -deg, 4.0)
	var tr := 10.0
	var drop_t := tr * (1.0 - cos(a))
	p.line(-deg, maxf((p.h() - drop_t) / sin(a), 0.1))
	p.turn(-deg, 0.0, tr)
	p.settle()
	p.line(0.0, 40.0)
	_loft(p.pts, x, 200.0, 7.0, DIRT)
	_start(key, x, top + 0.02, 3.0, 197.0)


func _lane_camber(key: String, x: float, deg: float) -> void:
	var a := deg_to_rad(deg)
	var w := 12.0
	var length := 60.0
	# a tilted slab rolled about the lane axis, low edge on the floor
	var basis := Basis(Vector3.BACK, a)
	var top_centre := ORIGIN + Vector3(x, w * 0.5 * sin(a), 170.0 - length * 0.5)
	_box_geo(Transform3D(basis, top_centre - basis.y * 0.5), Vector3(w, 1.0, length), DIRT)
	_start(key, x, w * 0.5 * sin(a) + 0.02, 6.0, 168.0)


## High-speed berms: four big alternating turns, then a hairpin back. Entry 47 km/h; built for
## 45-70 km/h (the faster you go, the higher up the bank you ride).
func _lane_berms(x: float) -> void:
	var pos := Vector2(ORIGIN.x + x, ORIGIN.z + 200.0)
	var head := Vector2(0.0, -1.0)
	berm_line.append(pos)
	pos += head * 30.0
	berm_line.append(pos)
	# side (+1 right), turn deg, centre radius, max bank deg, width inside / outside the line
	# radius 34 m: 50 km/h wants ~29° of bank (on the line), 60 km/h ~38°, 70 km/h ~47°;
	# the wall tops out at 60°. Left / right alternating, drifting across the floor to -x.
	var plan := [[-1, 90.0, 34.0, 60.0, 5.0, 4.0], [1, 90.0, 34.0, 60.0, 5.0, 4.0],
			[-1, 90.0, 34.0, 60.0, 5.0, 4.0], [1, 90.0, 34.0, 60.0, 5.0, 4.0],
			[1, 180.0, 16.0, 62.0, 5.0, 4.0]]
	for step: Array in plan:
		var res := _berm_turn(pos, head, float(step[2]), int(step[0]), float(step[1]), float(step[3]),
				float(step[4]), float(step[5]))
		pos = res[0]
		head = res[1]
		pos += head * 28.0          # room to settle back onto the line before the next turn
		berm_line.append(pos)
	_start("berms", x, 0.0, 13.0)


## day2video4 bowl side: a long curved wall around a flat hardpack floor. Measured off the
## video: ~3.6 m tall, the transition steepens to ~76° under the lip, a short deck, then a brick
## wall with chain-link on top, scrub on the deck and pines behind (their shadows dapple the
## bank in the afternoon sun). The wall is a real mesh (not heightfield), so it can be this
## steep. Rider starts on the floor rolling at it at ~40 km/h; the wall wraps 200°.
const BOWL_C := Vector2(0.0, -160.0)      # centre (park-local x, z), clear of the other lanes
const BOWL_R := 20.0                      # radius of the bottom of the transition
const BOWL_H := 3.6
const BOWL_MAX := 76.0
const BOWL_DECK := 1.4
const BOWL_SPAN := 200.0
const BOWL_HARDPACK := Color(0.56, 0.50, 0.42)
const BOWL_HARDPACK_DARK := Color(0.47, 0.42, 0.35)


func _lane_bowl() -> void:
	var c := Vector2(ORIGIN.x + BOWL_C.x, ORIGIN.z + BOWL_C.y)
	var y0 := ORIGIN.y
	var amax := deg_to_rad(BOWL_MAX)
	var rad := BOWL_H / (1.0 - cos(amax))        # quarter-pipe radius: 4.75 m
	var seg := 160
	var prof := 14
	var fence := PackedVector3Array()
	var rows := []                                # per angle step: [points], [normals]
	for i in seg + 1:
		var t := float(i) / seg
		var phi := deg_to_rad(180.0 + BOWL_SPAN * t)
		var out := Vector2(cos(phi), sin(phi))
		# ends ease down over 22° so you can roll onto / off the wall
		var ramp := smoothstep(0.0, 0.11, t) * smoothstep(1.0, 0.89, t)
		var top := acos(1.0 - BOWL_H * maxf(ramp, 0.02) / rad)
		var pts := []
		var nrm := []
		for k in prof + 1:
			var th := top * float(k) / prof
			var r := BOWL_R + rad * sin(th)
			var h := rad * (1.0 - cos(th))
			pts.append(Vector3(c.x + out.x * r, y0 + h, c.y + out.y * r))
			var n2 := -out * sin(th)
			nrm.append(Vector3(n2.x, cos(th), n2.y).normalized())
		var lip: Vector3 = pts[prof]
		var hl := lip.y - y0
		var r_deck := BOWL_R + rad * sin(top) + BOWL_DECK
		pts.append(Vector3(c.x + out.x * r_deck, lip.y, c.y + out.y * r_deck))
		nrm.append(Vector3.UP)
		pts.append(Vector3(c.x + out.x * (r_deck + 0.2), y0, c.y + out.y * (r_deck + 0.2)))
		nrm.append(Vector3(out.x, 0.0, out.y))
		rows.append([pts, nrm])
		if hl > 0.4:
			var rf := r_deck - 0.5
			fence.append(Vector3(c.x + out.x * rf, lip.y, c.y + out.y * rf))
	for i in seg:
		var pa: Array = rows[i][0]
		var na: Array = rows[i][1]
		var pb: Array = rows[i + 1][0]
		var nb: Array = rows[i + 1][1]
		for k in pa.size() - 1:
			var ca := BOWL_HARDPACK.lerp(BOWL_HARDPACK_DARK, float(k) / prof * 0.5)    # a touch darker up the face
			var cb := ca
			_geo.tri(pa[k], pb[k], pb[k + 1], na[k], nb[k], nb[k + 1], ca, cb, cb)
			_geo.tri(pa[k], pb[k + 1], pa[k + 1], na[k], nb[k + 1], na[k + 1], ca, cb, ca)
	# hardpack floor disc (visual only: the park floor is the collision)
	_geo.collide = false
	var r_in := BOWL_R - 16.0
	for i in seg:
		var p0 := deg_to_rad(180.0 + BOWL_SPAN * float(i) / seg)
		var p1 := deg_to_rad(180.0 + BOWL_SPAN * float(i + 1) / seg)
		var a0 := Vector3(c.x + cos(p0) * r_in, y0 + 0.01, c.y + sin(p0) * r_in)
		var a1 := Vector3(c.x + cos(p1) * r_in, y0 + 0.01, c.y + sin(p1) * r_in)
		var b0 := Vector3(c.x + cos(p0) * BOWL_R, y0 + 0.01, c.y + sin(p0) * BOWL_R)
		var b1 := Vector3(c.x + cos(p1) * BOWL_R, y0 + 0.01, c.y + sin(p1) * BOWL_R)
		_geo.flat(a0, b0, b1, Vector3.UP, BOWL_HARDPACK, BOWL_HARDPACK, BOWL_HARDPACK)
		_geo.flat(a0, b1, a1, Vector3.UP, BOWL_HARDPACK, BOWL_HARDPACK, BOWL_HARDPACK)
	_geo.collide = true
	if fence.size() > 1:
		add_child(BankWall.fence_node(fence))
	# scrub on the deck, pines behind the wall
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var trunks := TrailRocks.Geo.new()
	var foliage := TrailRocks.Geo.new()
	trunks.collide = false
	foliage.collide = false
	var r_top := BOWL_R + rad * sin(amax)
	for n in 26:
		var phi := deg_to_rad(180.0 + rng.randf_range(0.12, 0.88) * BOWL_SPAN)
		var rr := r_top + rng.randf_range(0.2, 0.7)
		TrailGround.bush(foliage, rng, Vector3(c.x + cos(phi) * rr, y0 + BOWL_H, c.y + sin(phi) * rr),
				rng.randf_range(0.5, 1.0))
	for n in 34:
		var phi := deg_to_rad(180.0 + rng.randf_range(-0.05, 1.05) * BOWL_SPAN)
		var rr := r_top + BOWL_DECK + rng.randf_range(2.5, 14.0)
		TrailGround.pine(trunks, foliage, rng, Vector3(c.x + cos(phi) * rr, y0, c.y + sin(phi) * rr),
				rng.randf_range(11.0, 18.0))
	var pm := Trees.material()
	for g: TrailRocks.Geo in [trunks, foliage]:
		var mi := MeshInstance3D.new()
		mi.mesh = g.mesh(pm)
		add_child(mi)
	# start: on the floor, rolling straight at the start of the curve
	var lx := BOWL_C.x - (BOWL_R - 3.0)
	_start("bowl", lx, 0.0, 11.0, BOWL_C.y + 26.0)


## One banked turn, `side` +1 = right, -1 = left (seen riding). The whole riding surface is
## banked: flat at the inside edge, the bank steepening evenly across the width (about 33° on
## the centre line) up to `max_deg` at the top of the outside wall, then a lip and the back.
## The bank fades in before and out after the turn so the entry and exit are smooth.
## Returns [end position, end heading].
func _berm_turn(pos: Vector2, head: Vector2, rc: float, side: int, turn_deg: float, max_deg: float,
		w_in: float, w_out: float) -> Array:
	var left := Vector2(head.y, -head.x)
	var centre := pos + (left if side < 0 else -left) * rc
	var rel := pos - centre
	var phi0 := atan2(rel.y, rel.x)
	var sgn := signf(Vector2(-sin(phi0), cos(phi0)).dot(head))
	var span := deg_to_rad(turn_deg)
	# cross-section (radius, height): slope angle grows linearly from 0 to max over the width,
	# so h(r) = W / a_max * ln(1 / cos(a(r)))
	var w := w_in + w_out
	var amax := deg_to_rad(max_deg)
	var r_in := rc - w_in
	var prof := PackedVector2Array()
	var n := 20
	for k in n + 1:
		var r := w * k / n
		prof.append(Vector2(r_in + r, w / amax * log(1.0 / cos(amax * r / w))))
	var top := prof[n]
	prof.append(top + Vector2(0.8, 0.0))
	prof.append(top + Vector2(0.8 + top.y / tan(deg_to_rad(50.0)), -top.y))
	var line_segs := maxi(12, int(turn_deg / 4.0))
	for i in range(1, line_segs + 1):
		var ph := phi0 + sgn * span * float(i) / line_segs
		berm_line.append(centre + Vector2(cos(ph), sin(ph)) * rc)
	# fade the bank in / out over ~15 m of arc before and after the turn: leaving a berm high on
	# the wall at speed lets you down gently instead of dropping you off a ledge
	var over := 15.0 / rc
	var total := span + 2.0 * over
	var segs := maxi(16, int(rad_to_deg(total) / 2.5))
	var rows: Array = []
	for i in segs + 1:
		var u := float(i) / segs
		var phi := phi0 + sgn * (-over + total * u)
		var a := (phi - phi0) * sgn
		var taper := smoothstep(-over, over * 0.6, a) * smoothstep(-over, over * 0.6, span - a)
		var dir := Vector3(cos(phi), 0.0, sin(phi))
		var row := PackedVector3Array()
		for q: Vector2 in prof:
			row.append(Vector3(centre.x, ORIGIN.y, centre.y) + dir * q.x + Vector3.UP * (q.y * taper + 0.01))
		rows.append([row, dir])
	for i in segs:
		var ra: PackedVector3Array = rows[i][0]
		var rb: PackedVector3Array = rows[i + 1][0]
		var dir: Vector3 = rows[i][1]
		for j in prof.size() - 1:
			var rising := prof[j + 1].y >= prof[j].y
			var out := (-dir if rising else dir) + Vector3.UP * 0.5
			var c := BERM if rising else DIRT_SIDE
			_geo.flat(ra[j], ra[j + 1], rb[j + 1], out, c, c, c)
			_geo.flat(ra[j], rb[j + 1], rb[j], out, c, c, c)
	var phi1 := phi0 + sgn * span
	var end := centre + Vector2(cos(phi1), sin(phi1)) * rc
	var new_head := Vector2(-sin(phi1), cos(phi1)) * sgn
	return [end, new_head]


# ---------------------------------------------------------------- geometry

## Running 2D profile: x = distance down the lane, y = height above the floor.
class _Profile:
	var pts := PackedVector2Array([Vector2.ZERO])
	var _deg := 0.0

	func s() -> float:
		return pts[pts.size() - 1].x

	func h() -> float:
		return pts[pts.size() - 1].y

	func at(s0: float, h0: float) -> void:
		pts = PackedVector2Array([Vector2(s0, 0.0), Vector2(s0 + 0.01, h0)])

	## Straight run at `deg` (up positive) for `length`; with `height`, the start jumps to it.
	func line(deg: float, length: float, height := -1.0) -> void:
		if height >= 0.0:
			var p := pts[pts.size() - 1]
			pts.append(Vector2(p.x + 0.01, height))
		var p := pts[pts.size() - 1]
		var r := deg_to_rad(deg)
		pts.append(p + Vector2(cos(r), sin(r)) * length)
		_deg = deg

	## Curve from slope `from_deg` to `to_deg` on radius `radius`.
	func turn(from_deg: float, to_deg: float, radius: float) -> void:
		var n := maxi(4, int(absf(to_deg - from_deg) / 3.0))
		var dl := radius * deg_to_rad(absf(to_deg - from_deg)) / n
		for i in n:
			var mid := deg_to_rad(lerpf(from_deg, to_deg, (i + 0.5) / n))
			var p := pts[pts.size() - 1]
			pts.append(p + Vector2(cos(mid), sin(mid)) * dl)
		_deg = to_deg

	## Keep climbing at `deg` until the height reaches `target`.
	func to_height(deg: float, target: float) -> void:
		var r := deg_to_rad(deg)
		if h() < target and r > 0.01:
			line(deg, (target - h()) / sin(r))

	## Snap a tiny leftover height back to the floor.
	func settle() -> void:
		var p := pts[pts.size() - 1]
		if absf(p.y) < 0.25:
			pts[pts.size() - 1] = Vector2(p.x, 0.0)


## Extrude a profile across `width`, running down the lane (-Z) from z0, with side walls.
func _loft(pts: PackedVector2Array, x: float, z0: float, width: float, col: Color) -> void:
	var hw := width * 0.5
	var lift := 0.01                     # clear of the floor: no z-fighting where it lies flat
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var za := ORIGIN.z + z0 - a.x
		var zb := ORIGIN.z + z0 - b.x
		var ya := ORIGIN.y + a.y + lift
		var yb := ORIGIN.y + b.y + lift
		var xl := ORIGIN.x + x - hw
		var xr := ORIGIN.x + x + hw
		var up := Vector3(0.0, b.x - a.x, b.y - a.y)
		if up.length_squared() < 1e-8:
			continue
		_geo.flat(Vector3(xl, ya, za), Vector3(xr, ya, za), Vector3(xr, yb, zb), up, col, col, col)
		_geo.flat(Vector3(xl, ya, za), Vector3(xr, yb, zb), Vector3(xl, yb, zb), up, col, col, col)
		var floor_y := ORIGIN.y
		if a.y > 0.02 or b.y > 0.02:
			for side: float in [-1.0, 1.0]:
				var xs := xl if side < 0.0 else xr
				var out := Vector3(side, 0.0, 0.0)
				_geo.flat(Vector3(xs, floor_y, za), Vector3(xs, ya, za), Vector3(xs, yb, zb), out,
						DIRT_SIDE, DIRT_SIDE, DIRT_SIDE)
				_geo.flat(Vector3(xs, floor_y, za), Vector3(xs, yb, zb), Vector3(xs, floor_y, zb), out,
						DIRT_SIDE, DIRT_SIDE, DIRT_SIDE)


func _box_geo(xf: Transform3D, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var c := [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
			Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]
	var faces := [[4, 5, 6, 7, Vector3.UP], [0, 1, 5, 4, Vector3.FORWARD], [1, 2, 6, 5, Vector3.RIGHT],
			[2, 3, 7, 6, Vector3.BACK], [3, 0, 4, 7, Vector3.LEFT]]
	for f: Array in faces:
		var p := []
		for k in 4:
			p.append(xf * (c[f[k]] as Vector3))
		var out: Vector3 = xf.basis * (f[4] as Vector3)
		var shade: Color = col * (1.0 if f[4] == Vector3.UP else 0.8)
		shade.a = 1.0
		_geo.flat(p[0], p[1], p[2], out, shade, shade, shade)
		_geo.flat(p[0], p[2], p[3], out, shade, shade, shade)


func _cyl_geo(centre: Vector3, yaw: float, length: float, r: float, col: Color) -> void:
	var axis := Vector3(cos(yaw), 0.0, sin(yaw))
	var a := centre - axis * length * 0.5
	var b := centre + axis * length * 0.5
	var x := axis.cross(Vector3.UP).normalized()
	var y := Vector3.UP
	var sides := 8
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var d0 := x * cos(a0) + y * sin(a0)
		var d1 := x * cos(a1) + y * sin(a1)
		_geo.flat(a + d0 * r, b + d0 * r, b + d1 * r, d0 + d1, col, col, col)
		_geo.flat(a + d0 * r, b + d1 * r, a + d1 * r, d0 + d1, col, col, col)


func _floor() -> void:
	var size := Vector3(680.0, 2.0, 560.0)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := _mat.duplicate() as StandardMaterial3D
	m.vertex_color_use_as_albedo = false
	m.albedo_color = FLOOR
	mi.material_override = m
	body.add_child(mi)
	body.position = ORIGIN + Vector3(0.0, -1.0, 0.0)
	add_child(body)


func _finish() -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _geo.mesh(_mat)
	add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(_geo.faces)
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


static func _checker() -> ImageTexture:
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var odd := ((x / 32) + (y / 32)) % 2 == 1
			var v := 0.86 if odd else 1.0
			# thin grid line at every square edge
			if x % 32 == 0 or y % 32 == 0:
				v = 0.7
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- on-screen hint + keys

func _build_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 18)
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_hint.add_theme_constant_override("outline_size", 6)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hint.position.y = 12.0
	_hint.hide()
	layer.add_child(_hint)


func _process(_delta: float) -> void:
	if bike == null or _hint == null:
		return
	var p := bike.global_position
	_active = absf(p.x - ORIGIN.x) < 400.0 and p.y < ORIGIN.y + 60.0 and p.y > ORIGIN.y - 50.0
	_hint.visible = _active and not get_tree().paused
	if _hint.visible:
		var s: Array = STATIONS[current]
		var keys := ("Y restart    D-pad left / right  previous / next station    R stick click telemetry    Start menu"
			if _pad_hints() else "R restart    [ / ]  previous / next station    T telemetry    Esc menu")
		_hint.text = "PHYSICS TEST PARK   %d/%d  %s: %s\n%s" % [current + 1, STATIONS.size(), s[1], s[2], keys]
		_hint.reset_size()
		_hint.position.x = (get_viewport().get_visible_rect().size.x - _hint.size.x) * 0.5


## The hints follow the device in use (Hud.pad_active).
func _pad_hints() -> bool:
	var huds := get_tree().root.find_children("*", "Hud", true, false) if is_inside_tree() else []
	return bool(huds[0].pad_active) if not huds.is_empty() else Input.get_connected_joypads().size() > 0


func _unhandled_input(event: InputEvent) -> void:
	if not _active or get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_BRACKETRIGHT:
			station_requested.emit(posmod(current + 1, STATIONS.size()))
			get_viewport().set_input_as_handled()
		elif k == KEY_BRACKETLEFT:
			station_requested.emit(posmod(current - 1, STATIONS.size()))
			get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		var b := (event as InputEventJoypadButton).button_index
		if b == JOY_BUTTON_DPAD_RIGHT or b == JOY_BUTTON_DPAD_LEFT:
			station_requested.emit(posmod(current + (1 if b == JOY_BUTTON_DPAD_RIGHT else -1), STATIONS.size()))
			get_viewport().set_input_as_handled()
