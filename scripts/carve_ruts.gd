class_name CarveRuts
extends MultiMeshInstance3D
## Carve ruts (day2video4 3.3-6.5 s): every hard carve or skid on dirt leaves a wide dark scar of
## churned-up soil. They don't stay for good: each rut (one continuous carve or skid) holds for
## LIFE_S, then fades out over FADE_S, and only the newest MAX_RUTS are kept. Wide flat
## strips laid along the contact path whenever the tyre scrubs (the same scrub strength that
## drives the roost dust: side load, carve, skid, braking), on dirt only. Lit (sun, shadows),
## dark groove down the middle, lighter loose crumbs at the edges, streaked along the travel.
## One MultiMesh ring buffer (one draw call); the fade runs in the shader from each strip's birth
## time. Not saved (older versions kept user://ruts_<map>.bin: it is removed). Reads Bike state
## read-only.

const MAX_SEGS := 5000
const SEG_LEN := 0.3             # metres of travel per strip
const MIN_SCRUB := 0.26          # dust strength (after dirt) that scars: the roost threshold (hard carves, skids)
const MAX_RUTS := 100            # continuous ruts kept; the oldest goes when a new one starts
const LIFE_S := 40.0             # s a rut stays at full strength
const FADE_S := 20.0             # then fades out over this long

const SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled;
varying vec3 wpos;
uniform float now = 0.0;
uniform float life_s = 40.0;
uniform float fade_s = 20.0;
varying float v_str;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float age = now - INSTANCE_CUSTOM.y;
	v_str = INSTANCE_CUSTOM.x * clamp(1.0 - (age - life_s) / fade_s, 0.0, 1.0);
}
void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;                       // 0 centre .. 1 edge
	// streaks along the travel: noise stretched along UV.y (the strip direction)
	float streak = vn(vec2(UV.x * 7.0 + wpos.x * 0.3, UV.y * 1.2 + wpos.z * 0.05) );
	float grain = vn(wpos.xz * 9.0);
	// ragged edge: the scar thins out irregularly
	float edge = 0.8 + 0.2 * vn(wpos.xz * 2.3);
	float a = 1.0 - smoothstep(edge - 0.3, edge, x);
	// soft ends: strips overlap, so a run reads as one continuous smear, not blocks
	a *= smoothstep(0.0, 0.3, UV.y) * smoothstep(1.0, 0.7, UV.y);
	a *= 0.7 + 0.3 * streak;
	vec3 groove = vec3(0.27, 0.19, 0.12);
	vec3 crumbs = vec3(0.42, 0.31, 0.21);
	vec3 col = mix(groove, crumbs, smoothstep(0.35, 0.85, x) * (0.6 + 0.4 * grain));
	col *= 0.85 + 0.3 * streak;
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.05;
	ALPHA = clamp(a * v_str, 0.0, 0.82);
}
"""

var bike: Bike
var map_key := "green_hills"
var _mat: ShaderMaterial
var _next := 0
var _count := 0
var _last: Array = [null, null]
var _time := 0.0
var _rut := [-1, -1]                 # the rut each wheel is laying now (-1: none)
var _next_rut := 0
var _ruts := {}                      # rut id -> Array of its strips (a shared reference), oldest id first
var _seg_rut := PackedInt32Array()   # strip -> rut id (-1 free)


func _init(the_bike: Bike, map_name := "Green Hills") -> void:
	bike = the_bike
	map_key = map_name.to_lower().replace(" ", "_").validate_filename()


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var q := PlaneMesh.new()
	q.size = Vector2(1, 1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = MAX_SEGS
	mm.visible_instance_count = 0
	multimesh = mm
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.render_priority = -2            # under the tyre tracks
	material_override = _mat
	_mat.set_shader_parameter("life_s", LIFE_S)
	_mat.set_shader_parameter("fade_s", FADE_S)
	custom_aabb = AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))
	_seg_rut.resize(MAX_SEGS)
	_seg_rut.fill(-1)
	# older versions kept the scars on disk for good
	if FileAccess.file_exists(_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_path()))


func _path() -> String:
	return "user://ruts_%s.bin" % map_key


## How many ruts are showing (for tests).
func rut_count() -> int:
	return _ruts.size()


## Wipe every scar on this map (and its save).
func clear() -> void:
	_next = 0
	_count = 0
	multimesh.visible_instance_count = 0
	_last = [null, null]
	_rut = [-1, -1]
	_ruts.clear()
	_seg_rut.fill(-1)


func _physics_process(delta: float) -> void:
	_time += delta
	_mat.set_shader_parameter("now", _time)
	# ruts that have faded out are forgotten (their strips stay in the buffer, invisible)
	if not _ruts.is_empty():
		var oldest: int = _ruts.keys()[0]
		var segs: Array = _ruts[oldest]
		if oldest != _rut[0] and oldest != _rut[1] and (segs.is_empty()
				or _time - multimesh.get_instance_custom_data(segs[segs.size() - 1]).g > LIFE_S + FADE_S):
			_ruts.erase(oldest)
	if bike == null or not is_instance_valid(bike):
		return
	var samples: Variant = bike.get("_dust_contacts")
	if not (samples is Array):
		return
	for wi in 2:
		var on: bool = bike.grounded[wi] and not bike.is_crashed and not bike.freeze
		var s: Object = (samples as Array)[wi]
		var dirt: float = s.get("dirt")
		var scrub: float = float(s.get("strength")) * smoothstep(0.25, 0.7, dirt)
		if wi == 1:
			scrub *= 0.6                     # the front carves a narrower, lighter line
		if not on or scrub < MIN_SCRUB:
			_last[wi] = null
			_rut[wi] = -1                    # the next scrub starts a new rut
			continue
		var p: Vector3 = bike.contact_position[wi]
		var prev: Variant = _last[wi]
		if prev == null or (prev as Vector3).distance_to(p) > 3.0:
			_last[wi] = p
			continue
		if p.distance_to(prev as Vector3) < SEG_LEN:
			continue
		var k := smoothstep(MIN_SCRUB, 0.6, scrub)
		if _rut[wi] < 0:
			_start_rut(wi)
		_add(prev as Vector3, p, lerpf(0.45, 1.3, k), lerpf(0.45, 0.9, k), _rut[wi])
		_last[wi] = p


## A new rut for wheel wi; past MAX_RUTS the oldest one is taken away.
func _start_rut(wi: int) -> void:
	_rut[wi] = _next_rut
	_ruts[_next_rut] = []
	_next_rut += 1
	while _ruts.size() > MAX_RUTS:
		var oldest: int = _ruts.keys()[0]
		for n: int in (_ruts[oldest] as Array):
			if _seg_rut[n] == oldest:
				_hide(n)
		_ruts.erase(oldest)
		for w in 2:
			if _rut[w] == oldest:
				_rut[w] = -1


func _add(a: Vector3, b: Vector3, width: float, strength: float, rut: int) -> void:
	var n := _next
	_seg_rut[n] = rut
	(_ruts[rut] as Array).append(n)
	_place(n, a, b, width, strength)
	_next = (_next + 1) % MAX_SEGS
	_count = mini(_count + 1, MAX_SEGS)
	multimesh.visible_instance_count = _count


func _place(n: int, a: Vector3, b: Vector3, width: float, strength: float) -> void:
	var dir := b - a
	if dir.length() < 0.01:
		_hide(n)
		return
	# a little overlap so consecutive strips join without gaps
	var along := dir * 1.7
	var side := dir.cross(Vector3.UP).normalized()
	var n_up := side.cross(dir).normalized()
	if n_up.dot(Vector3.UP) < 0.0:
		n_up = -n_up
	var basis := Basis(side * width, n_up, along)      # PlaneMesh: x across, z along
	multimesh.set_instance_transform(n, Transform3D(basis, (a + b) * 0.5 + n_up * 0.02))
	multimesh.set_instance_custom_data(n, Color(strength, _time, 0, 0))


func _hide(n: int) -> void:
	multimesh.set_instance_transform(n, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	multimesh.set_instance_custom_data(n, Color(0, -1e6, 0, 0))
	_seg_rut[n] = -1
