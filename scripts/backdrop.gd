class_name Backdrop
extends Node3D
## Render-only scenery: a ring of terraced, layered cliff mesas around the play area.
## No collision. One low-res mesh (~44k triangles), cheap enough for web.
## The play terrain spans x,z in [-256, 256]; the backdrop starts just outside that.

const OUTER := 1500.0        # half-size of the backdrop square (m)
const INNER := 262.0         # half-size of the hole left for the play terrain
const CELL := 20.0           # grid spacing (m)
const CHUNKS := 1            # one mesh: ~44k tris, one draw call (split chunks showed seams)
const BASE_Y := -6.0         # flat desert floor between the play area and the mesas
const STEP := 22.0           # terrace height
const HAZE := Color(0.70, 0.80, 0.88)   # far colours fade toward this

const TAN := Color(0.66, 0.50, 0.36)
const TAN_LIGHT := Color(0.76, 0.61, 0.45)
const BAND_DARK := Color(0.46, 0.33, 0.24)
const CLIFF := Color(0.40, 0.37, 0.35)
const FLOOR := Color(0.60, 0.46, 0.33)

var seed_value := 7
var _n_mask := FastNoiseLite.new()
var _n_h := FastNoiseLite.new()
var _n_detail := FastNoiseLite.new()


func _ready() -> void:
	_n_mask.seed = seed_value
	_n_mask.frequency = 0.0016
	_n_mask.fractal_octaves = 3
	_n_h.seed = seed_value + 1
	_n_h.frequency = 0.0009
	_n_h.fractal_octaves = 2
	_n_detail.seed = seed_value + 2
	_n_detail.frequency = 0.012
	_n_detail.fractal_octaves = 2
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var span := OUTER * 2.0 / CHUNKS
	for cj in CHUNKS:
		for ci in CHUNKS:
			var x0 := -OUTER + ci * span
			var z0 := -OUTER + cj * span
			var mi := _chunk(x0, z0, span)
			if mi:
				mi.material_override = mat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mi)


func height_at(x: float, z: float) -> float:
	# distance outside the play square: 0 at its edge
	var d := maxf(absf(x), absf(z)) - INNER
	if d <= 0.0:
		return BASE_Y
	var ramp := smoothstep(90.0, 320.0, d)          # keep a flat floor right next to the play area
	var m := (_n_mask.get_noise_2d(x, z) + 0.15) * 3.0
	var mesa := smoothstep(0.0, 0.35, m)            # 0 = desert floor, 1 = mesa top
	var top := 70.0 + (_n_h.get_noise_2d(x, z) * 0.5 + 0.5) * 170.0
	var raw := mesa * top * ramp
	# terraces: flatten each band, keep a short steep riser between bands
	var t := raw / STEP
	var f := t - floorf(t)
	var terr := (floorf(t) + smoothstep(0.72, 1.0, f)) * STEP
	var h := lerpf(raw, terr, 0.85)
	h += _n_detail.get_noise_2d(x, z) * 3.0 * ramp
	return BASE_Y + h


func _colour(x: float, z: float, h: float, slope: float) -> Color:
	var rel := h - BASE_Y
	var c: Color
	if rel < 4.0:
		c = FLOOR
	else:
		# horizontal strata, wobbled slightly so the bands aren't ruler-straight
		var band := fposmod((rel + _n_detail.get_noise_2d(x * 0.3, z * 0.3) * 4.0) / 7.0, 3.0)
		c = TAN_LIGHT if band < 1.0 else (TAN if band < 2.0 else BAND_DARK)
	c = c.lerp(CLIFF, smoothstep(0.65, 0.92, slope) * 0.8)       # steep faces go grey
	var dist := Vector2(x, z).length()
	return c.lerp(HAZE, smoothstep(500.0, 1700.0, dist) * 0.5)


func _chunk(x0: float, z0: float, span: float) -> MeshInstance3D:
	var n := int(span / CELL)
	var hs := PackedFloat32Array()
	hs.resize((n + 1) * (n + 1))
	for j in n + 1:
		for i in n + 1:
			hs[j * (n + 1) + i] = height_at(x0 + i * CELL, z0 + j * CELL)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for j in n:
		for i in n:
			var cx := x0 + (i + 0.5) * CELL
			var cz := z0 + (j + 0.5) * CELL
			if absf(cx) < INNER - CELL and absf(cz) < INNER - CELL:
				continue   # under the play terrain
			any = true
			var q := [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]
			for tri: Array in [[0, 1, 2], [0, 2, 3]]:
				var p := []
				for k: int in tri:
					var g: Vector2i = q[k]
					p.append(Vector3(x0 + g.x * CELL, hs[g.y * (n + 1) + g.x], z0 + g.y * CELL))
				var nrm: Vector3 = (p[2] - p[0]).cross(p[1] - p[0]).normalized()
				if nrm.y < 0.0:
					nrm = -nrm
				var slope := 1.0 - nrm.y
				for v: Vector3 in [p[0], p[1], p[2]]:
					st.set_color(_colour(v.x, v.z, v.y, slope))
					st.set_normal(nrm)
					st.add_vertex(v)
	if not any:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	return mi
