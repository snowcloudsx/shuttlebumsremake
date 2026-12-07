class_name TestWorld
extends Node3D
## Physics test geometry far below the course (y = -400): a flat pad, a long 20 deg
## descent, drops onto flat and onto a downslope landing, and a rough lane. Used by the
## scenario suite in main.gd (./run_tests.sh); never visible in normal play.

const Y := -400.0
var spawns := {}          # name -> Transform3D (bike stands at origin, faces -Z)
var _mat: StandardMaterial3D
var _mat2: StandardMaterial3D


func build() -> void:
	_mat = U.mat(Color(0.62, 0.52, 0.44), 1.0)
	_mat2 = U.mat(Color(0.50, 0.42, 0.36), 1.0)
	# flat pad: 400 x 400, top at Y
	_box(Vector3(400, 2, 400), Transform3D(Basis(), Vector3(0, Y - 1, 0)))
	spawns["flat"] = _t(Vector3(0, Y, 150))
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
