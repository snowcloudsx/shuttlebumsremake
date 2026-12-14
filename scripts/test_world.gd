class_name TestWorld
extends Node3D
## Physics test geometry far below the course (y = -400): a flat pad, a long 20 deg
## descent, drops onto flat and onto a downslope landing, and a rough lane. Used by the
## scenario suite in main.gd (./run_tests.sh); never visible in normal play.

const Y := -400.0
var spawns := {}          # name -> Transform3D (bike stands at origin, faces -Z)
var step_boxes: Array[AABB] = []     # the rock-step lane's ledges (tests measure tyre overlap)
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
