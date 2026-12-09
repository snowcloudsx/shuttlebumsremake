class_name BankWall
extends RefCounted
## Big banked wall (day2video4 3.3-6.5 s): a tall smooth curved bank along a drawn line, like one
## side of a bowl. Flat floor along the line, then a quarter-pipe transition (circular, steepening
## to MAX_ANGLE at the top: a 1 m heightfield cannot hold vertical and stay rideable), a deck,
## then a back slope into the ground; it cuts into higher hillside instead of piling on top.
## Stamped into the heightmap through Terrain.set_cell, so it is plain ground afterwards (every
## brush works on it; the Workshop's undo/redo/save cover it). Optional brick wall + chain-link
## fence along the deck: an editor object (kind "bankfence") that EditorFeatures builds.

const MAX_ANGLE := 66.0          # degrees at the top of the transition
const DECK := 1.6                # m of flat deck behind the top edge
const BACK := 34.0               # degrees of the back slope
const FLOOR := 1.5               # m of flat floor on the inside of the line
const FENCE_SET_BACK := 0.7      # m from the top edge to the wall / fence


## Builds the bank. line: points along the bottom of the transition; height: m; the wall goes
## on the outside of the turn (or the right side, if the line is straight). Returns the deck
## polyline (wall / fence positions) in world space.
static func build(terrain: Terrain, line: PackedVector3Array, height: float, surface: float) -> PackedVector3Array:
	var fence := PackedVector3Array()
	if line.size() < 2:
		return fence
	var pts := PackedVector3Array([line[0]])
	for k in range(1, line.size()):
		var n := maxi(1, ceili(Vector2(line[k].x - line[k - 1].x, line[k].z - line[k - 1].z).length() / 0.5))
		for m in range(1, n + 1):
			pts.append(line[k - 1].lerp(line[k], float(m) / n))
	var count := pts.size()
	if count < 3:
		return fence
	var along := PackedFloat32Array([0.0])
	for k in range(1, count):
		along.append(along[k - 1] + Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length())
	var total := maxf(along[count - 1], 0.01)
	var bend := 0.0
	for k in range(1, count - 1):
		bend += Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).cross(
			Vector2(pts[k + 1].x - pts[k].x, pts[k + 1].z - pts[k].z))
	var inside_sign := signf(bend) if absf(bend) > 0.05 else 1.0
	# floor: ground under the line, well smoothed (a bowl floor is even)
	var floor_h := PackedFloat32Array()
	floor_h.resize(count)
	for k in count:
		floor_h[k] = terrain.get_height(pts[k].x, pts[k].z)
	for _pass in 4:
		var sm := floor_h.duplicate()
		for k in count:
			var acc := 0.0
			var wsum := 0.0
			for d in range(-6, 7):
				var wq := 1.0 - absf(d) / 7.0
				acc += floor_h[clampi(k + d, 0, count - 1)] * wq
				wsum += wq
			sm[k] = acc / wsum
		floor_h = sm
	# quarter pipe: radius so the transition reaches `height` at MAX_ANGLE
	var amax := deg_to_rad(MAX_ANGLE)
	var radius := height / (1.0 - cos(amax))
	var x_top := radius * sin(amax)
	var back := height / tan(deg_to_rad(BACK)) + 1.0
	var reach := FLOOR + x_top + DECK + back + 1.5
	var best := {}
	var half := Terrain.HALF
	var nn := Terrain.N
	for k in range(1, count):
		var a := pts[k - 1]
		var b := pts[k]
		var start := Vector2(a.x, a.z)
		var run := Vector2(b.x - a.x, b.z - a.z)
		var length := run.length()
		if length < 0.001:
			continue
		var tangent := run / length
		for z in range(maxi(1, floori(minf(a.z, b.z) - reach + half)), mini(nn - 2, ceili(maxf(a.z, b.z) + reach + half)) + 1):
			for x in range(maxi(1, floori(minf(a.x, b.x) - reach + half)), mini(nn - 2, ceili(maxf(a.x, b.x) + reach + half)) + 1):
				var offset := Vector2(x - half, z - half) - start
				var u := clampf(offset.dot(tangent) / length, 0.0, 1.0)
				var distance := (offset - run * u).length()
				var index := z * nn + x
				var limit: float = (best[index] as Vector4).x if best.has(index) else reach
				if distance < limit:
					var lateral := -tangent.cross(offset) * inside_sign       # + toward the wall
					best[index] = Vector4(distance, lateral, (along[k - 1] + length * u) / total,
						lerpf(floor_h[k - 1], floor_h[k], u))
	for index: int in best:
		var v: Vector4 = best[index]
		var t := v.z
		# the bank grows in and out over the first / last 12% (rounded ends, rideable in and out)
		var ramp := smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.88, 1.0, t))
		var hgt := height * ramp
		var rad := radius * maxf(ramp, 0.05)
		var xt := rad * sin(amax)
		var lat := clampf(v.y, -reach, reach)
		var fl := v.w
		var ground: float = terrain.heights[index]
		var target: float
		var blend := 1.0
		var face := false
		if lat <= 0.0:
			# floor; beyond it ease back into the ground
			target = fl
			blend = 1.0 - smoothstep(FLOOR, FLOOR + 2.5, -lat)
		elif lat <= xt:
			var q := minf(lat, xt)
			target = fl + rad - sqrt(maxf(rad * rad - q * q, 0.0))
			face = true
		elif lat <= xt + DECK:
			target = fl + hgt
		else:
			var d := (lat - xt - DECK) / back
			target = lerpf(fl + hgt, ground, smoothstep(0.0, 1.0, d))
			blend = 1.0 - smoothstep(0.85, 1.0, d)
		if lat > xt:
			target = maxf(target, minf(ground, fl + hgt))          # cut into a higher hillside
		if t <= 0.0 or t >= 1.0:
			blend *= 1.0 - smoothstep(0.0, 2.5, maxf(0.0, v.x - absf(lat)))
		var paint_w := (1.0 - smoothstep(xt + DECK - 0.5, xt + DECK + 1.5, lat)) * (1.0 - smoothstep(FLOOR, FLOOR + 2.0, -lat))
		paint_w *= blend
		var paint: float = terrain.dirt[index]
		if surface >= 0.0:
			paint = lerpf(paint, surface, paint_w if face or lat <= 0.0 else paint_w * 0.8)
		terrain.set_cell(index, lerpf(ground, target, blend), paint)
	# wall / fence line along the deck, where the bank is (nearly) full height
	var step := 0
	for k in count:
		var t := along[k] / total
		if t < 0.1 or t > 0.9:
			continue
		step += 1
		if step % 2 != 1 and k != count - 1:
			continue
		var tan2 := Vector2(pts[mini(k + 1, count - 1)].x - pts[maxi(k - 1, 0)].x,
			pts[mini(k + 1, count - 1)].z - pts[maxi(k - 1, 0)].z).normalized()
		var outward := Vector2(tan2.y, -tan2.x) * inside_sign
		# lateral sign matches build: lateral = -tangent.cross(offset) * inside_sign
		if -tan2.cross(outward) * inside_sign < 0.0:
			outward = -outward
		var p := Vector2(pts[k].x, pts[k].z) + outward * (x_top + FENCE_SET_BACK)
		fence.append(Vector3(p.x, terrain.get_height(p.x, p.y), p.y))
	return fence


# ---------------------------------------------------------------- brick wall + chain-link fence

const BRICK_H := 0.9
const BRICK_T := 0.32
const FENCE_H := 1.7
const POST_EVERY := 2.6

static var _brick_mat: ShaderMaterial
static var _chain_mat: ShaderMaterial
static var _post_mat: StandardMaterial3D


## Builds the wall + fence node for an editor object {"kind": "bankfence", "points": [...]}.
static func fence_node(points: PackedVector3Array) -> Node3D:
	var root := Node3D.new()
	if points.size() < 2:
		return root
	_materials()
	var wall := SurfaceTool.new()
	wall.begin(Mesh.PRIMITIVE_TRIANGLES)
	var chain := SurfaceTool.new()
	chain.begin(Mesh.PRIMITIVE_TRIANGLES)
	var posts := SurfaceTool.new()
	posts.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", "rock")
	root.add_child(body)
	var faces := PackedVector3Array()
	var run := 0.0
	var next_post := 0.0
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
		var len := d.length()
		if len < 0.05:
			continue
		var side := Vector3(-d.z, 0.0, d.x) / len * BRICK_T * 0.5
		# wall base sits a little into the ground; top is level along each piece
		var ya := a.y - 0.3
		var yb := b.y - 0.3
		var ta := a.y + BRICK_H
		var tb := b.y + BRICK_H
		var u0 := run
		var u1 := run + len
		for s: float in [1.0, -1.0]:
			var o := side * s
			_quad(wall, Vector3(a.x, ya, a.z) + o, Vector3(b.x, yb, b.z) + o, Vector3(b.x, tb, b.z) + o,
				Vector3(a.x, ta, a.z) + o, Vector3(side.x * s, 0, side.z * s).normalized(), u0, u1, ya, ta)
		_quad(wall, Vector3(a.x, ta, a.z) + side, Vector3(b.x, tb, b.z) + side, Vector3(b.x, tb, b.z) - side,
			Vector3(a.x, ta, a.z) - side, Vector3.UP, u0, u1, 0.0, 0.1)
		# collision: the wall's two faces (+ the fence above it as a thin wall too)
		for s: float in [1.0, -1.0]:
			var o := side * s
			var p0 := Vector3(a.x, ya, a.z) + o
			var p1 := Vector3(b.x, yb, b.z) + o
			var p2 := Vector3(b.x, tb + FENCE_H, b.z) + o
			var p3 := Vector3(a.x, ta + FENCE_H, a.z) + o
			faces.append_array([p0, p1, p2, p0, p2, p3])
		# chain-link panel on top of the wall
		_quad(chain, Vector3(a.x, ta, a.z), Vector3(b.x, tb, b.z), Vector3(b.x, tb + FENCE_H, b.z),
			Vector3(a.x, ta + FENCE_H, a.z), Vector3(side.x, 0, side.z).normalized(), u0, u1, 0.0, FENCE_H)
		while next_post <= run + len:
			var f := (next_post - run) / len
			var p := a.lerp(b, f)
			_post(posts, Vector3(p.x, p.y + BRICK_H, p.z))
			next_post += POST_EVERY
		run += len
	_post(posts, points[-1] + Vector3.UP * BRICK_H)
	for pair: Array in [[wall, _brick_mat], [chain, _chain_mat], [posts, _post_mat]]:
		var st: SurfaceTool = pair[0]
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = pair[1]
		if pair[1] == _chain_mat:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	return root


static func _quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3,
		u0: float, u1: float, v0: float, v1: float) -> void:
	var uv := [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)]
	var p := [p0, p1, p2, p3]
	for idx: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(n)
		st.set_uv(uv[idx])
		st.add_vertex(p[idx])


static func _post(st: SurfaceTool, base: Vector3) -> void:
	var r := 0.035
	var h := FENCE_H + 0.05
	for k in 6:
		var a0 := TAU * k / 6.0
		var a1 := TAU * (k + 1) / 6.0
		var o0 := Vector3(cos(a0), 0, sin(a0)) * r
		var o1 := Vector3(cos(a1), 0, sin(a1)) * r
		var n := Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5))
		_quad(st, base + o0, base + o1, base + o1 + Vector3.UP * h, base + o0 + Vector3.UP * h, n, 0, 1, 0, 1)


static func _materials() -> void:
	if _brick_mat:
		return
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
// running-bond red brick (UV in metres: x along the wall, y up)
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 b = vec2(UV.x / 0.23, UV.y / 0.075);
	float row = floor(b.y);
	b.x += mod(row, 2.0) * 0.5;
	vec2 cell = floor(b);
	vec2 f = fract(b);
	float mortar = step(f.x, 0.06) + step(f.y, 0.13);
	vec3 brick = mix(vec3(0.46, 0.17, 0.11), vec3(0.62, 0.27, 0.17), h(cell));
	brick *= 0.85 + 0.15 * h(cell * 3.1 + floor(UV * 40.0));
	ALBEDO = mix(brick, vec3(0.58, 0.55, 0.5), clamp(mortar, 0.0, 1.0));
	ROUGHNESS = 0.95;
}
"""
	_brick_mat = ShaderMaterial.new()
	_brick_mat.shader = sh
	var ch := Shader.new()
	ch.code = """
shader_type spatial;
render_mode cull_disabled;
// chain-link: diagonal wire diamonds (~6 cm), see-through between the wires; fades with distance
void fragment() {
	vec2 p = UV / 0.06;
	vec2 d = vec2(p.x + p.y, p.x - p.y);
	vec2 g = abs(fract(d) - 0.5);
	float wire = 1.0 - smoothstep(0.38, 0.47, max(g.x, g.y));
	float w = max(fwidth(d.x), fwidth(d.y));
	// far away the wires blur into a faint grey veil instead of shimmering
	float far_a = 0.35;
	float a = mix(wire, far_a, smoothstep(0.25, 0.7, w));
	ALBEDO = vec3(0.62, 0.64, 0.66);
	METALLIC = 0.6;
	ROUGHNESS = 0.5;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA = a;
}
"""
	_chain_mat = ShaderMaterial.new()
	_chain_mat.shader = ch
	_post_mat = StandardMaterial3D.new()
	_post_mat.albedo_color = Color(0.55, 0.57, 0.6)
	_post_mat.metallic = 0.6
	_post_mat.roughness = 0.45
