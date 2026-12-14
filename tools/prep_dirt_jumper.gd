extends SceneTree
## Asset tool: turns the user's own dirt jumper model (assets_src/dirt_jumper/dirt_jump_bike.glb,
## a SketchUp export: 375 loose parts, 343k triangles, +X forward) into a rigged bike with the
## same rig as the V10 (bike.gd drives both the same way):
##   Frame, Swingarm/RearWheel/RearSpin, Steer/{ForkUpper, Bars, ForkLower/FrontWheel/FrontSpin},
##   Cranks/{PedalL, PedalR}
## The rig moves like the real bike: the bars, stem, crown, steerer and stanchions turn about the
## head-tube axis; the fork lowers (with the front wheel) slide up the stanchions along it; the
## wheels spin on their hubs (the rear rotor with the wheel, the caliper stays on the frame); the
## cranks turn about the bottom bracket and the pedals stay level on their spindles. A hardtail
## has no swingarm: Swingarm is kept (pivot at the bottom bracket) so the code paths are shared.
##
## Model space out: -Z forward, +Y up, +X right; hubs at y = 0 with the fork topped out (like
## v10.glb); the origin midway between the hubs.
##
##   godot --headless --path . --script tools/prep_dirt_jumper.gd            builds assets/dj/
##   godot --path . --script tools/prep_dirt_jumper.gd -- --shots <dir>      + check renders
## Prints the measured points bike.gd needs (hubs, BB, crank length, steer axis, grips, saddle).

const SRC := "res://assets_src/dirt_jumper/dirt_jump_bike.glb"
const OUT_DIR := "res://assets/dj"
const OUT_SCENE := "res://assets/dj/dirt_jumper.scn"

enum P { FRAME, SWING, REAR_SPIN, FORK_UPPER, BARS, FORK_LOWER, FRONT_SPIN, CRANKS, PEDAL_L, PEDAL_R, DROP }
const PART_NAMES := ["Frame", "Swingarm", "RearSpin", "ForkUpper", "Bars", "ForkLower", "FrontSpin", "Cranks", "PedalL", "PedalR", "drop"]
const DEBUG_COLS := [Color(0.85, 0.2, 0.2), Color(0.6, 0.3, 0.1), Color(0.2, 0.7, 0.2), Color(0.2, 0.5, 1.0),
	Color(1.0, 0.85, 0.1), Color(0.7, 0.2, 0.9), Color(0.1, 0.9, 0.8), Color(1.0, 0.5, 0.0), Color(1, 1, 1), Color(0.5, 0.5, 0.5), Color(0, 0, 0)]

# source frame: +X forward, +Y up, +Z right; bike centre line at z = -1.38
const SRC_MID_X := 0.859         # midway between the hubs (rear 0.338, front 1.380)
const SRC_HUB_Y := 0.347
const SRC_MID_Z := -1.38

var parts := {}                  # P -> Array of [mesh, surface, Transform3D (model space), Material]
var spokes := {}                 # P (a wheel) -> Array of [a, b] spoke ends (model space)
var steer_axis := Vector3.UP     # up the head tube (model space)
var steer_pivot := Vector3.ZERO
var bb := Vector3.ZERO
var pedal_pts := [Vector3.ZERO, Vector3.ZERO]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var shots := ""
	if args.has("--shots"):
		shots = args[args.find("--shots") + 1]
	var src := (load(SRC) as PackedScene).instantiate() as Node3D
	_collect(src)
	_measure()
	_report()
	var rig := _build_rig()
	if shots != "":
		await _render(rig, shots)
	quit()


# ------------------------------------------------------------------ classify

## Source -> model space: forward +X becomes -Z, right +Z becomes +X.
static func conv() -> Transform3D:
	var b := Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0))   # columns: where src x, y, z go
	return Transform3D(b, Vector3.ZERO) * Transform3D(Basis(), -Vector3(SRC_MID_X, SRC_HUB_Y, SRC_MID_Z))


static func _xf_to(n: Node, top: Node) -> Transform3D:
	var t := Transform3D()
	var c := n
	while c != null and c != top:
		if c is Node3D:
			t = (c as Node3D).transform * t
		c = c.get_parent()
	return t


func _classify(mi: MeshInstance3D, top: Node, centre: Vector3) -> int:
	var names := []
	var c: Node = mi
	while c != null and c != top:
		names.append(String(c.name))
		c = c.get_parent()
	var has := func(n: String) -> bool:
		for x: String in names:
			if x.begins_with(n):
				return true
		return false
	if has.call("Component_5080399"):
		return P.DROP                                  # the chain (126k triangles): a light loop is made instead
	if has.call("Component_5085562"):
		return P.FRONT_SPIN
	if has.call("Component_5139945"):
		if has.call("Component_5139946") or has.call("freio"):
			return P.FRAME                             # axle nuts, rear caliper: on the frame
		return P.REAR_SPIN
	if has.call("freewheel"):
		return P.FRAME
	if has.call("Grupo"):
		if has.call("Component_5054380"):              # the pedals
			return P.PEDAL_R if centre.x > 0.0 else P.PEDAL_L
		return P.CRANKS
	if has.call("Component_5020088"):
		return P.BARS
	if has.call("mtb fork"):
		return -1                                      # split by height below
	return P.FRAME


func _collect(src: Node3D) -> void:
	for k in P.values():
		parts[k] = []
	var cv := conv()
	for mi: MeshInstance3D in src.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var xf := cv * _xf_to(mi, src.get_parent())
		var centre := xf * mi.get_aabb().get_center()
		var k := _classify(mi, src.get_parent(), centre)
		if (k == P.FRONT_SPIN or k == P.REAR_SPIN) and _spoke(mi, xf, k):
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			if k == -1:
				parts[P.FORK_UPPER].append([mi.mesh, s, xf, mat, String(mi.name)])   # sorted in _measure
			else:
				parts[k].append([mi.mesh, s, xf, mat, String(mi.name)])


## A spoke: long and thin. Stored as its two ends (along its main direction) to be rebuilt as
## a light 6-sided rod; the source spokes are ~500 triangles each.
func _spoke(mi: MeshInstance3D, xf: Transform3D, k: int) -> bool:
	var ps := PackedVector3Array()
	for s in mi.mesh.get_surface_count():
		for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			ps.append(xf * v)
	if ps.size() < 8:
		return false
	var ax := _axis(ps)
	var c := _centre(ps)
	var lo := INF
	var hi := -INF
	var thick := 0.0
	for p in ps:
		var t := (p - c).dot(ax)
		lo = minf(lo, t)
		hi = maxf(hi, t)
		thick = maxf(thick, ((p - c) - ax * t).length())
	if hi - lo < 0.15 or thick > 0.006:
		return false
	if not spokes.has(k):
		spokes[k] = []
	spokes[k].append([c + ax * lo, c + ax * hi])
	return true


# ------------------------------------------------------------------ measure

func _points(k: int, name_prefix := "") -> PackedVector3Array:
	var out := PackedVector3Array()
	for e: Array in parts[k]:
		if name_prefix != "" and not String(e[4]).begins_with(name_prefix):
			continue
		var vs: PackedVector3Array = (e[0] as Mesh).surface_get_arrays(e[1])[Mesh.ARRAY_VERTEX]
		var xf: Transform3D = e[2]
		for v in vs:
			out.append(xf * v)
	return out


static func _centre(ps: PackedVector3Array) -> Vector3:
	var c := Vector3.ZERO
	for p in ps:
		c += p
	return c / maxf(ps.size(), 1)


## Main direction of a point cloud (power iteration on the covariance).
static func _axis(ps: PackedVector3Array) -> Vector3:
	var c := _centre(ps)
	var m := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	for p in ps:
		var d := p - c
		for i in 3:
			for j in 3:
				m[i][j] += d[i] * d[j]
	var v := Vector3(0.1, 1.0, -0.3).normalized()
	for it in 60:
		var w := Vector3(m[0][0] * v.x + m[0][1] * v.y + m[0][2] * v.z,
			m[1][0] * v.x + m[1][1] * v.y + m[1][2] * v.z,
			m[2][0] * v.x + m[2][1] * v.y + m[2][2] * v.z)
		v = w.normalized()
	return v if v.y > 0.0 else -v


func _measure() -> void:
	# head-tube axis from the steerer tube (Component_5120620), through the crown's middle
	var steerer := _points(P.FORK_UPPER, "Component_5120620")
	steer_axis = _axis(steerer)
	steer_axis.x = 0.0
	steer_axis = steer_axis.normalized()
	var crown := _points(P.FORK_UPPER, "Component_5116087")
	var cc := _centre(crown)
	var sc := _centre(steerer)
	steer_pivot = sc + steer_axis * ((cc.y - sc.y) / steer_axis.y)    # on the head-tube axis, at the crown
	steer_pivot.x = 0.0
	# the fork as a real one works: crown, steerer, adjuster and stanchions (Component_5122250)
	# turn with the bars; the lower legs (the fork's own mesh: dropouts, casting, arch) and the
	# axle bolt slide up the stanchions with the wheel
	var upper: Array = []
	var lower: Array = []
	for e: Array in parts[P.FORK_UPPER]:
		var nm: String = e[4]
		if nm.begins_with("sruba"):
			lower.append(e)
		elif nm == "mtb fork Fox" and (e[0] as Mesh).surface_get_array_len(e[1]) > 1000:
			lower.append(e)
		else:
			upper.append(e)
	parts[P.FORK_UPPER] = upper
	parts[P.FORK_LOWER] = lower
	var ring := _points(P.CRANKS, "Component_5068204")     # the chainring: its middle is the BB
	var box := AABB(ring[0], Vector3.ZERO)
	for p in ring:
		box = box.expand(p)
	bb = Vector3(0.0, box.get_center().y, box.get_center().z)
	pedal_pts = [_centre(_points(P.PEDAL_L)), _centre(_points(P.PEDAL_R))]


func _hub_half() -> float:
	return (1.380 - 0.338) * 0.5


static func _extent_x(ps: PackedVector3Array) -> float:
	var lo := INF
	var hi := -INF
	for p in ps:
		lo = minf(lo, p.x)
		hi = maxf(hi, p.x)
	return hi - lo


## The saddle (Component_5110545, on the frame): its top middle.
func _saddle_top() -> Vector3:
	var ps := PackedVector3Array()
	for e: Array in parts[P.FRAME]:
		if String(e[4]).begins_with("Component_5110545"):
			for v: Vector3 in (e[0] as Mesh).surface_get_arrays(e[1])[Mesh.ARRAY_VERTEX]:
				ps.append((e[2] as Transform3D) * v)
	if ps.is_empty():
		return Vector3.ZERO
	var top := -INF
	for p in ps:
		top = maxf(top, p.y)
	var c := _centre(ps)
	return Vector3(0, top, c.z)


func _report() -> void:
	print("steer axis %s (head angle %.1f deg)  pivot %s" % [steer_axis, rad_to_deg(atan2(steer_axis.y, absf(steer_axis.z))), steer_pivot])
	var bars := _points(P.BARS)
	var gy := 0.0
	var gz := 0.0
	var gx := 0.0
	var gn := 0
	for p in bars:
		if absf(p.x) > 0.30:
			gy += p.y; gz += p.z; gx += absf(p.x); gn += 1
	print("grips centre (0, %.3f, %.3f)  half width %.3f  (bars %.3f wide)" % [gy / maxf(gn, 1), gz / maxf(gn, 1), gx / maxf(gn, 1), _extent_x(bars)])
	var saddle := _saddle_top()
	print("saddle top %s" % saddle)
	var hub := Vector3(0, 0, -_hub_half())
	var low_top := -INF
	for p in _points(P.FORK_LOWER):
		low_top = maxf(low_top, (p - hub).dot(steer_axis))
	var crown_bot := INF
	for p in _points(P.FORK_UPPER, "Component_5116087"):
		crown_bot = minf(crown_bot, (p - hub).dot(steer_axis))
	print("fork: lowers reach %.3f m up the axis, crown starts at %.3f: %.0f mm of stanchion showing" % [low_top, crown_bot, (crown_bot - low_top) * 1000.0])
	var tyre_r := 0.0
	for p in _points(P.FRONT_SPIN):
		tyre_r = maxf(tyre_r, Vector2(p.y - hub.y, p.z - hub.z).length())
	print("tyre radius %.3f  wheelbase %.3f  hubs z +-%.3f" % [tyre_r, _hub_half() * 2.0, _hub_half()])
	print("bb %s  pedals L %s R %s  crank len %.3f" % [bb, pedal_pts[0], pedal_pts[1], Vector2(pedal_pts[1].y - bb.y, pedal_pts[1].z - bb.z).length()])
	for k in P.values():
		var tris := 0
		for e: Array in parts[k]:
			var arr := (e[0] as Mesh).surface_get_arrays(e[1])
			tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 if arr[Mesh.ARRAY_INDEX] != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		print("%-10s %4d surfaces %7d tris" % [PART_NAMES[k], parts[k].size(), tris])


# ------------------------------------------------------------------ build

## Triangle budget per part (fraction of the source kept; the chain is rebuilt). Spokes and
## tyre knobs carry most of the source's 343k triangles.
const KEEP := {P.FRAME: 0.6, P.REAR_SPIN: 0.22, P.FORK_UPPER: 0.5, P.BARS: 0.15, P.FORK_LOWER: 0.5,
	P.FRONT_SPIN: 0.25, P.CRANKS: 0.4, P.PEDAL_L: 0.15, P.PEDAL_R: 0.15}

var _mats := {}            # source material -> self-contained copy (textures embedded)
var frame_mat: Material
var fork_mat: Material


func rear_hub() -> Vector3:
	return Vector3(0, 0, _hub_half())


func front_hub() -> Vector3:
	return Vector3(0, 0, -_hub_half())


## Where each part's node sits in model space (its pivot).
func _pivot(k: int) -> Vector3:
	match k:
		P.SWING: return bb
		P.REAR_SPIN: return rear_hub()
		P.FORK_UPPER, P.BARS: return steer_pivot
		P.FORK_LOWER, P.FRONT_SPIN: return front_hub()
		P.CRANKS: return bb
		P.PEDAL_L: return Vector3(pedal_pts[0].x, pedal_pts[0].y, pedal_pts[0].z)
		P.PEDAL_R: return Vector3(pedal_pts[1].x, pedal_pts[1].y, pedal_pts[1].z)
	return Vector3.ZERO


func _build_rig() -> Node3D:
	_pick_paint_materials()
	var root_n := Node3D.new()
	root_n.name = "DirtJumper"
	var frame := _node(root_n, "Frame", Vector3.ZERO)
	var swing := _node(root_n, "Swingarm", bb)
	var rw := _node(swing, "RearWheel", rear_hub() - bb)
	var rs := _node(rw, "RearSpin", Vector3.ZERO)
	var steer := _node(root_n, "Steer", steer_pivot)
	var fu := _node(steer, "ForkUpper", Vector3.ZERO)
	var bars := _node(steer, "Bars", Vector3.ZERO)
	var fl := _node(steer, "ForkLower", front_hub() - steer_pivot)
	var fw := _node(fl, "FrontWheel", Vector3.ZERO)
	var fs := _node(fw, "FrontSpin", Vector3.ZERO)
	var cr := _node(root_n, "Cranks", bb)
	var pl := _node(cr, "PedalL", _pivot(P.PEDAL_L) - bb)
	var pr := _node(cr, "PedalR", _pivot(P.PEDAL_R) - bb)
	var where := {P.FRAME: frame, P.REAR_SPIN: rs, P.FORK_UPPER: fu, P.BARS: bars, P.FORK_LOWER: fl,
		P.FRONT_SPIN: fs, P.CRANKS: cr, P.PEDAL_L: pl, P.PEDAL_R: pr}
	var total := 0
	for k: int in where:
		var mesh := _merge(k)
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "%sMesh" % PART_NAMES[k]
		mi.mesh = mesh
		(where[k] as Node3D).add_child(mi)
		for i in mesh.get_surface_count():
			total += mesh.surface_get_array_index_len(i) / 3
	var chain := MeshInstance3D.new()
	chain.name = "Chain"
	chain.mesh = _chain_mesh()
	frame.add_child(chain)
	print("built: %d triangles (+ chain); spokes front %d rear %d" % [total, (spokes.get(P.FRONT_SPIN, []) as Array).size(), (spokes.get(P.REAR_SPIN, []) as Array).size()])
	_own(root_n, root_n)
	var packed := PackedScene.new()
	packed.pack(root_n)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var err := ResourceSaver.save(packed, OUT_SCENE, ResourceSaver.FLAG_COMPRESS)
	print("saved %s: %s (%d KB)" % [OUT_SCENE, error_string(err), FileAccess.get_file_as_bytes(OUT_SCENE).size() / 1024])
	return root_n


static func _node(parent: Node3D, n: String, pos: Vector3) -> Node3D:
	var x := Node3D.new()
	x.name = n
	x.position = pos - (Vector3.ZERO if parent.name == "DirtJumper" else Vector3.ZERO)
	parent.add_child(x)
	return x


static func _own(n: Node, owner_n: Node) -> void:
	for c in n.get_children():
		c.owner = owner_n
		_own(c, owner_n)


## The frame's paint is its largest surface's material; the fork's, the lowers' largest.
func _pick_paint_materials() -> void:
	for pair: Array in [[P.FRAME, "frame"], [P.FORK_LOWER, "fork"]]:
		var best := 0
		var best_m: Material = null
		for e: Array in parts[pair[0]]:
			var n: int = (e[0] as Mesh).surface_get_array_len(e[1])
			if n > best and e[3] != null:
				best = n
				best_m = e[3]
		if pair[1] == "frame":
			frame_mat = best_m
		else:
			fork_mat = best_m
	print("frame material %s colour %s; fork material colour %s" % [frame_mat, (frame_mat as BaseMaterial3D).albedo_color if frame_mat is BaseMaterial3D else "?",
		(fork_mat as BaseMaterial3D).albedo_color if fork_mat is BaseMaterial3D else "?"])


func _own_material(m: Material) -> Material:
	if m == null:
		return null
	if _mats.has(m):
		return _mats[m]
	var c := m.duplicate() as Material
	if c is BaseMaterial3D:
		var b := c as BaseMaterial3D
		if b.albedo_texture:
			var img := b.albedo_texture.get_image()
			if img.get_size() == Vector2i(128, 32):
				# the tyre tread: SketchUp's white tile with a black border (dashes / grey
				# smears once mipmapped). A real dirt jump tyre: black tread over tan walls
				b.albedo_texture = null
				b.set_meta("tread", true)
				b.albedo_color = Color(0.075, 0.07, 0.068)
				b.roughness = 0.92
			else:
				if img.is_compressed():
					img.decompress()
				if not img.has_mipmaps():
					img.generate_mipmaps()
				b.albedo_texture = ImageTexture.create_from_image(img)
		# keep the model's own back-face culling: some shells (the tyre casing) face inward just
		# outside others and are only meant to be seen from inside
	c.resource_name = "M_DJ_Frame" if m == frame_mat else ("M_DJ_Fork" if m == fork_mat else "M_DJ_%d" % _mats.size())
	_mats[m] = c
	return c


## One surface per material for part k, in its node's space, decimated to KEEP[k].
func _merge(k: int) -> ArrayMesh:
	var groups := {}                  # material -> SurfaceTool
	var to_local := Transform3D(Basis(), -_pivot(k))
	for e: Array in parts[k]:
		var m: Material = e[3]
		if not groups.has(m):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			groups[m] = st
		(groups[m] as SurfaceTool).append_from(e[0], e[1], to_local * (e[2] as Transform3D))
	if groups.is_empty():
		return null
	var im := ImporterMesh.new()
	for m: Material in groups:
		var st: SurfaceTool = groups[m]
		var arr := st.commit_to_arrays()
		var textured := m is BaseMaterial3D and (m as BaseMaterial3D).albedo_texture != null
		var w := SurfaceTool.new()
		w.begin(Mesh.PRIMITIVE_TRIANGLES)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uvs: Variant = arr[Mesh.ARRAY_TEX_UV]
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		var order: PackedInt32Array = idx if idx != null else PackedInt32Array(range(vs.size()))
		var ns: Variant = arr[Mesh.ARRAY_NORMAL]
		# a triangle listed twice with the same corners (either winding): keep the first
		var seen := {}
		var kept := PackedInt32Array()
		for t in order.size() / 3:
			var ks := []
			for c in 3:
				var v: Vector3 = vs[order[t * 3 + c]]
				ks.append("%d,%d,%d" % [roundi(v.x * 20000.0), roundi(v.y * 20000.0), roundi(v.z * 20000.0)])
			ks.sort()
			var key := "|".join(ks)
			if seen.has(key):
				continue
			seen[key] = true
			kept.append_array([order[t * 3], order[t * 3 + 1], order[t * 3 + 2]])
		order = kept
		for i in order:
			if textured:
				# textured (tyres, grips, saddle): keep the model's own UVs and normals; its
				# faces are double-sided, and welding front and back would cancel the normals
				if uvs != null:
					w.set_uv((uvs as PackedVector2Array)[i])
				if ns != null:
					w.set_normal((ns as PackedVector3Array)[i])
			# untextured: position only, so SketchUp's split hard-edge vertices weld and the
			# simplifier can collapse them (normals are rebuilt smooth afterwards)
			w.add_vertex(vs[i])
		w.index()
		if not textured or ns == null:
			w.generate_normals()
		var out_arr := w.commit_to_arrays()
		var om := _own_material(m)
		if om and om.has_meta("tread"):
			# the tread is a whole tyre-shaped shell lying on the tan wall's shell: tuck it 2 mm
			# in so the wall shows on the sides and the black tread round the outside
			var tv: PackedVector3Array = out_arr[Mesh.ARRAY_VERTEX]
			var tn: PackedVector3Array = out_arr[Mesh.ARRAY_NORMAL]
			for i in tv.size():
				var radial := Vector3(0, tv[i].y, tv[i].z).normalized()
				var side := Vector3(signf(tv[i].x), 0, 0)
				tv[i] -= (radial if tn[i].dot(radial) > 0.0 else -radial) * 0.0015 + side * 0.0015 * absf(tn[i].x)
			out_arr[Mesh.ARRAY_VERTEX] = tv
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, out_arr, [], {}, om)
	im.generate_lods(25.0, 60.0, [])
	for i in im.get_surface_count():
		var sizes := []
		for l in im.get_surface_lod_count(i):
			sizes.append(im.get_surface_lod_indices(i, l).size() / 3)
		if false: print("  %s surf %d: %d tris, lods %s" % [PART_NAMES[k], i, (im.get_surface_arrays(i)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, sizes])
	var out := ArrayMesh.new()
	for i in im.get_surface_count():
		var arr := im.get_surface_arrays(i)
		var full: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var best := full
		var keep: float = KEEP.get(k, 0.5)
		# tyres: the tan sidewall and the dark casing are two shells lying close together;
		# simplifying either pushes one through the other, so they keep every triangle
		var big := (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		if (k == P.FRONT_SPIN or k == P.REAR_SPIN) and big.size() > 0 and _radius(big) > 0.27:
			keep = 1.0
		for l in im.get_surface_lod_count(i):
			var idx := im.get_surface_lod_indices(i, l)
			if idx.size() >= full.size() * keep * 0.8:
				best = idx            # the smallest LOD still above the budget
		arr[Mesh.ARRAY_INDEX] = best
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, im.get_surface_material(i))
	if spokes.has(k):
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _spoke_arrays(spokes[k], to_local))
		var sm := StandardMaterial3D.new()
		sm.resource_name = "M_DJ_Spokes"
		sm.albedo_color = Color(0.2, 0.2, 0.21)
		sm.metallic = 0.8
		sm.roughness = 0.35
		out.surface_set_material(out.get_surface_count() - 1, sm)
	return out


## Largest distance from the wheel's hub (the node's origin) in the wheel plane.
static func _radius(vs: PackedVector3Array) -> float:
	var r := 0.0
	for v in vs:
		r = maxf(r, Vector2(v.y, v.z).length())
	return r


static func _spoke_arrays(list: Array, to_local: Transform3D) -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.0011
	for e: Array in list:
		var a: Vector3 = to_local * (e[0] as Vector3)
		var b: Vector3 = to_local * (e[1] as Vector3)
		var ax := (b - a).normalized()
		var x := ax.cross(Vector3.RIGHT if absf(ax.x) < 0.9 else Vector3.UP).normalized()
		var y := ax.cross(x)
		for i in 6:
			var a0 := TAU * i / 6.0
			var a1 := TAU * (i + 1) / 6.0
			var d0 := x * cos(a0) + y * sin(a0)
			var d1 := x * cos(a1) + y * sin(a1)
			for q: Array in [[a, d0], [b, d0], [b, d1], [a, d0], [b, d1], [a, d1]]:
				st.set_normal(q[1])
				st.add_vertex((q[0] as Vector3) + (q[1] as Vector3) * r)
	return st.commit_to_arrays()


## A light chain loop round the chainring and the rear cog (the model's chain was 126k
## triangles of single links): a dark band, 6 mm wide, 8 mm deep.
func _chain_mesh() -> ArrayMesh:
	var line_x := 0.058
	var c1 := Vector2(bb.z, bb.y)
	var r1 := 0.094
	var c2 := Vector2(rear_hub().z, rear_hub().y)
	var r2 := 0.024
	# outer tangent loop: points round both circles, joined by convex hull
	var pts := PackedVector2Array()
	for i in 48:
		var a := TAU * i / 48.0
		pts.append(c1 + Vector2(cos(a), sin(a)) * r1)
		pts.append(c2 + Vector2(cos(a), sin(a)) * r2)
	var hull := Geometry2D.convex_hull(pts)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := 0.003
	var dep := 0.008
	var centre := (c1 + c2) * 0.5
	for i in hull.size() - 1:
		var a := hull[i]
		var b := hull[i + 1]
		var na := (a - centre).normalized()
		var nb := (b - centre).normalized()
		var ai := a - na * dep
		var bi := b - nb * dep
		var q := [[Vector3(-hw, a.y, a.x), Vector3(hw, a.y, a.x), Vector3(hw, b.y, b.x), Vector3(-hw, b.y, b.x), Vector3(0, na.y, na.x)],
			[Vector3(-hw, ai.y, ai.x), Vector3(-hw, bi.y, bi.x), Vector3(hw, bi.y, bi.x), Vector3(hw, ai.y, ai.x), Vector3(0, -na.y, -na.x)],
			[Vector3(hw, a.y, a.x), Vector3(hw, ai.y, ai.x), Vector3(hw, bi.y, bi.x), Vector3(hw, b.y, b.x), Vector3.RIGHT],
			[Vector3(-hw, a.y, a.x), Vector3(-hw, b.y, b.x), Vector3(-hw, bi.y, bi.x), Vector3(-hw, ai.y, ai.x), Vector3.LEFT]]
		for f: Array in q:
			st.set_normal(f[4])
			for t in [0, 1, 2, 0, 2, 3]:
				st.add_vertex((f[t] as Vector3) + Vector3(line_x, 0, 0))
	var m := StandardMaterial3D.new()
	m.resource_name = "M_DJ_Chain"
	m.albedo_color = Color(0.16, 0.16, 0.17)
	m.metallic = 0.7
	m.roughness = 0.45
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(m)
	return st.commit()


# ------------------------------------------------------------------ check renders

func _render(_rig: Node3D, dir: String) -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var debug := Node3D.new()
	holder.add_child(debug)
	for k in P.values():
		if k == P.DROP:
			continue
		var mat := StandardMaterial3D.new()
		mat.albedo_color = DEBUG_COLS[k]
		for e: Array in parts[k]:
			var mi := MeshInstance3D.new()
			mi.mesh = e[0]
			mi.transform = e[2]
			mi.material_override = mat
			debug.add_child(mi)
	var bike := (load(OUT_SCENE) as PackedScene).instantiate() as Node3D
	holder.add_child(bike)
	bike.hide()
	var cam := Camera3D.new()
	root.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.75, 0.78, 0.8)
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var views := {"side": [Vector3(2.4, 0.35, 0), Vector3(0, 0.35, 0)], "fork": [Vector3(0.9, 0.55, -0.75), Vector3(0, 0.45, -0.45)],
		"front": [Vector3(0.3, 0.6, -2.2), Vector3(0, 0.4, 0)], "cranks": [Vector3(0.7, 0.2, 0.2), Vector3(0, 0.0, -0.1)]}
	var orig := (load(SRC) as PackedScene).instantiate() as Node3D
	orig.transform = conv()
	holder.add_child(orig)
	for pass_i in 4:
		debug.visible = pass_i == 0
		bike.visible = pass_i == 1 or pass_i == 2
		orig.visible = pass_i == 3
		if pass_i == 2:
			# posed like riding: bars 25 deg left, fork 60 mm into its travel, cranks a quarter turn
			var ax := steer_axis
			(bike.get_node("Steer") as Node3D).basis = Basis(ax, deg_to_rad(25.0))
			var fl := bike.get_node("Steer/ForkLower") as Node3D
			fl.position += ax * 0.06
			(bike.get_node("Cranks") as Node3D).basis = Basis(Vector3.RIGHT, -PI * 0.5)
			for pn in ["Cranks/PedalL", "Cranks/PedalR"]:
				(bike.get_node(pn) as Node3D).basis = Basis(Vector3.RIGHT, PI * 0.5)
			(bike.get_node("Swingarm/RearWheel/RearSpin") as Node3D).basis = Basis(Vector3.RIGHT, 0.7)
		for v: String in views:
			cam.look_at_from_position(views[v][0], views[v][1])
			cam.fov = 40.0
			for i in 4:
				await process_frame
			root.get_viewport().get_texture().get_image().save_png(dir.path_join("dj_%s_%s.png" % [["parts", "bike", "posed", "source"][pass_i], v]))
