class_name TestWorld
extends Node3D
## Physics test geometry far below the course (y = -400): a flat pad, a long 20 deg
## descent, drops onto flat and onto a downslope landing, and a rough lane. Used by the
## scenario suite in main.gd (./run_tests.sh); never visible in normal play.

const Y := -400.0
var spawns := {}          # name -> Transform3D (bike stands at origin, faces -Z)
var step_boxes: Array[AABB] = []
const LEDGE_H := 0.45
const LEDGE_FACE := 105.0
const PAD_H := 0.22
const PAD_LEN := 7.0
const RAIL_H := 0.45
const RAIL_Z := 110.0
const STAIR_RISE := 0.17
const STAIR_RUN := 0.30     # the rock-step lane's ledges (tests measure tyre overlap)
var _mat: StandardMaterial3D
var _mat2: StandardMaterial3D


func build() -> void:
	_mat = U.mat(Color(0.62, 0.52, 0.44), 1.0)
	_mat2 = U.mat(Color(0.50, 0.42, 0.36), 1.0)
	# flat pad: 400 x 400, top at Y
	_box(Vector3(400, 2, 400), Transform3D(Basis(), Vector3(0, Y - 1, 0)))
	spawns["flat"] = _t(Vector3(0, Y, 150))
	# a few conifers beside the flat lane (graphics checks: tree shading / shadows up close)
	var trunks := TrailRocks.Geo.new()
	var foliage := TrailRocks.Geo.new()
	var trng := RandomNumberGenerator.new()
	trng.seed = 7
	for k in 12:
		for side: float in [-1.0, 1.0]:
			var base := Vector3(side * trng.randf_range(5.0, 9.0), Y, 140.0 - k * 7.0)
			Trees.pine(trunks, foliage, trng, base, trng.randf_range(8.0, 14.0),
				Trees.Kind.SPRUCE if trng.randf() < 0.4 else Trees.Kind.PINE)
	for g: TrailRocks.Geo in [trunks, foliage]:
		var mi := MeshInstance3D.new()
		mi.mesh = g.mesh(Trees.material())
		add_child(mi)
	# long 20 deg descent along -Z at x = 120, running down onto the pad
	var ang := deg_to_rad(20.0)
	var length := 160.0
	var drop := length * sin(ang)
	var run := length * cos(ang)
	var mid := Vector3(120, Y + drop * 0.5, -150 + run * 0.5)
	var sb := Basis(Vector3.RIGHT, -ang)          # -Z end low
	_box(Vector3(14, 2, length), Transform3D(sb, mid - sb.y * 1.0))
	var top := Vector3(120, Y + drop, -150 + run)
	spawns["descent"] = Transform3D(sb, top + Vector3(0, -sin(ang), -cos(ang)) * 5.0)
	# drops: run-in platform at height H, edge at z = -20, flat landing beyond
	for h: float in [3.0, 7.0]:
		var x := -60.0 if h < 5.0 else -110.0
		_box(Vector3(10, h, 80), Transform3D(Basis(), Vector3(x, Y + h * 0.5, 20)))
		spawns["drop_%d_flat" % int(h)] = _t(Vector3(x, Y + h, 55))
	# drop onto a 30 deg downslope landing (should feel smooth)
	var hx := -170.0
	var ph := 9.0
	_box(Vector3(10, ph, 80), Transform3D(Basis(), Vector3(hx, Y + ph * 0.5, 20)))
	var la := deg_to_rad(30.0)
	var ll := (ph - 3.0) / sin(la)          # top 3 m below the lip, foot flush with the pad
	var lmid := Vector3(hx, Y + (ph - 3.0) * 0.5, -20 - 6.0 - ll * 0.5 * cos(la))
	var lb := Basis(Vector3.RIGHT, -la)
	_box(Vector3(10, 2, ll), Transform3D(lb, lmid - lb.y))
	spawns["drop_to_slope"] = _t(Vector3(hx, Y + ph, 55))
	# rough lane: half-buried logs every 2.5 m
	for k in 40:
		var z := 100.0 - k * 2.5
		var cs := CylinderShape3D.new()
		cs.radius = 0.25
		cs.height = 8.0
		var body := StaticBody3D.new()
		body.collision_layer = 1
		var col := CollisionShape3D.new()
		col.shape = cs
		body.add_child(col)
		var mi := U.cyl(0.25, _mat2, 8)
		mi.scale = Vector3(1, 8, 1)
		body.add_child(mi)
		body.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(-30, Y - 0.1, z))
		add_child(body)
	spawns["rough"] = _t(Vector3(-30, Y, 140))
	# angled rough lane: half-buried logs laid 35 deg across the lane, alternating left / right,
	# so each tyre hits them one side first (the off-angle bumps that tipped the bike over)
	for k in 30:
		var az := 110.0 - k * 3.0
		var tilt := deg_to_rad(35.0) * (1.0 if k % 2 == 0 else -1.0)
		var acs := CylinderShape3D.new()
		acs.radius = 0.18
		acs.height = 9.0
		var abody := StaticBody3D.new()
		abody.collision_layer = 1
		var acol := CollisionShape3D.new()
		acol.shape = acs
		abody.add_child(acol)
		var ami := U.cyl(0.18, _mat2, 8)
		ami.scale = Vector3(1, 9, 1)
		abody.add_child(ami)
		abody.transform = Transform3D(Basis(Vector3.UP, tilt) * Basis(Vector3.BACK, PI * 0.5), Vector3(-75, Y - 0.06, az))
		add_child(abody)
	spawns["angled"] = _t(Vector3(-75, Y, 135))
	# rock steps: square-edged ledges 10 / 16 / 22 cm high (tyre meets the face, not the hub)
	for k in 3:
		var sh: float = [0.10, 0.16, 0.22][k]
		var sz := 110.0 - k * 22.0
		var sxf := Transform3D(Basis(), Vector3(30, Y + sh * 0.5, sz - 4.0))
		_box(Vector3(6, sh, 8), sxf)
		step_boxes.append(AABB(sxf.origin - Vector3(3, sh * 0.5, 4), Vector3(6, sh, 8)))
	spawns["steps"] = _t(Vector3(30, Y, 135))
	# rollers (pumping): 12 humps, each 3 m up at 10 deg then 3 m down, along -Z at x = 70
	var rz := 120.0
	var ra := deg_to_rad(10.0)
	var rl := 3.0
	var rh := rl * sin(ra)
	for k in 12:
		for up_side: bool in [true, false]:
			var z0 := rz - (k * 2 + (0 if up_side else 1)) * rl * cos(ra)
			var y_mid := Y + rh * 0.5
			var tilt := ra if up_side else -ra          # going -Z: up, then down (-ra: -Z end low)
			var bb := Basis(Vector3.RIGHT, tilt)
			var c := Vector3(70, y_mid, z0 - rl * cos(ra) * 0.5)
			_box(Vector3(8, 1.0, rl + 0.06), Transform3D(bb, c - bb.y * 0.5))
	spawns["rollers"] = _t(Vector3(70, Y, 140))
	# street (dirt jumper tests): a 45 cm ledge, face at z = LEDGE_FACE, 12 m long, along -Z at x = 110
	_box(Vector3(6, LEDGE_H, 12), Transform3D(Basis(), Vector3(110, Y + LEDGE_H * 0.5, LEDGE_FACE - 6.0)))
	spawns["ledge"] = _t(Vector3(110, Y, 140))
	spawns["ledge_top"] = _t(Vector3(110, Y + LEDGE_H, LEDGE_FACE - 0.6))
	# a manual pad (urban box): 22 cm high, 7 m long, face at z = LEDGE_FACE, at x = -160
	_box(Vector3(3, PAD_H, PAD_LEN), Transform3D(Basis(), Vector3(-160, Y + PAD_H * 0.5, LEDGE_FACE - PAD_LEN * 0.5)))
	spawns["pad"] = _t(Vector3(-160, Y, 125))
	# a flat rail (5 cm steel box, top at RAIL_H) 10 m long along -Z from z = RAIL_Z, at x = -185,
	# and a 30 deg handrail (6 m) beside it at x = -192, top RAIL_H above its foot at z = 92
	_box(Vector3(0.05, 0.05, 10), Transform3D(Basis(), Vector3(-185, Y + RAIL_H - 0.025, RAIL_Z - 5.0)))
	spawns["rail"] = _t(Vector3(-185, Y + RAIL_H - 0.12, RAIL_Z - 0.4))
	spawns["rail_side"] = _t(Vector3(-185 + 2.6, Y, RAIL_Z + 4.0))
	# a round rail (6 cm tube like the urban spot's, top at RAIL_H) 10 m long along -Z, at x = -200
	_rod(10.0, 0.03, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-200, Y + RAIL_H - 0.03, RAIL_Z - 5.0)))
	spawns["round_rail"] = _t(Vector3(-200, Y + RAIL_H - 0.12, RAIL_Z - 0.4))
	var hra := deg_to_rad(30.0)
	var hrb := Basis(Vector3.RIGHT, -hra)
	_box(Vector3(0.05, 0.05, 6), Transform3D(hrb, Vector3(-192, Y + RAIL_H + 1.5 * sin(hra) * 2.0 - 0.025, 92 + 3.0 * cos(hra))))
	spawns["handrail"] = _t(Vector3(-192, Y + RAIL_H + 6.0 * sin(hra) - 0.2 - 0.3 * sin(hra), 92 + 6.0 * cos(hra) - 0.3 * cos(hra)))
	# a 6-stair: 1.02 m run-in platform ending at z = 100, then six 17 cm / 30 cm steps, at x = 140
	_box(Vector3(6, 6 * STAIR_RISE, 50), Transform3D(Basis(), Vector3(140, Y + 3 * STAIR_RISE, 125)))
	for k in 5:
		var st_top := (5 - k) * STAIR_RISE
		_box(Vector3(6, st_top, STAIR_RUN), Transform3D(Basis(), Vector3(140, Y + st_top * 0.5, 100 - STAIR_RUN * (k + 0.5))))
	spawns["stairs"] = _t(Vector3(140, Y + 6 * STAIR_RISE, 140))
	# a 1 m drop to flat, edge at z = -20, at x = 170
	_box(Vector3(10, 1.0, 80), Transform3D(Basis(), Vector3(170, Y + 0.5, 20)))
	spawns["drop_1_flat"] = _t(Vector3(170, Y + 1.0, 55))
	# steep bowl: a ring of 68 deg wall segments (berm-wall carving, video4)
	var bc := Vector3(-140, Y, 150)
	var bank := deg_to_rad(68.0)
	var r0 := 9.0
	var seg := 32
	for k in seg:
		var a := TAU * float(k) / seg
		var u := Vector3(cos(a), 0.0, sin(a))                  # outward
		var tn := Vector3.UP.cross(u).normalized()
		var n := (-u * sin(bank) + Vector3.UP * cos(bank)).normalized()
		var bx := tn
		var by := n
		var bz := bx.cross(by).normalized()
		var wtop := bc + u * (r0 + 5.0 * cos(bank)) + Vector3.UP * 5.0 * sin(bank)
		var w := TAU * (r0 + 5.0 * cos(bank)) / seg * 1.2
		_box(Vector3(w, 1.0, 10.0), Transform3D(Basis(bx, by, bz), wtop - n * 0.5))
	var rs := r0 + 4.0 * cos(bank)
	# (reset_to lifts the bike R + 0.08 straight up: put that clearance along the wall's normal)
	var wn := Vector3(sin(bank), cos(bank), 0.0)
	spawns["bowl"] = Transform3D(Basis(Vector3.BACK, -bank),
		bc - Vector3.RIGHT * rs + Vector3.UP * 4.0 * sin(bank) + (wn - Vector3.UP) * (Bike.R + 0.08))


func _t(p: Vector3) -> Transform3D:
	return Transform3D(Basis(), p)


## A round bar (a cylinder along its local Y; xf turns it).
func _rod(length: float, radius: float, xf: Transform3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.height = length
	shape.radius = radius
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.height = length
	cm.top_radius = radius
	cm.bottom_radius = radius
	mi.mesh = cm
	mi.material_override = _mat
	body.add_child(mi)
	body.transform = xf
	add_child(body)


func _box(size: Vector3, xf: Transform3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat
	body.add_child(mi)
	body.transform = xf
	add_child(body)
