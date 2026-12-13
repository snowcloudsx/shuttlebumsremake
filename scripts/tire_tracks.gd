class_name TireTracks
extends MultiMeshInstance3D
## Tyre tracks (day2video3 8.5 s / 15.0 s): thin dark lines left behind both wheels on the dirt,
## stronger and wider when the tyre skids, fading out over ~20 s. One MultiMesh of flat quads in
## a ring buffer (one draw call); the fade runs in the shader from each quad's birth time, so
## nothing is touched per frame except the newest segment. Reads Bike state read-only.

const MAX_SEGS := 1600
const SEG_LEN := 0.22            # metres of travel per segment
const FADE_S := 20.0
const WIDTH := 0.045
const SKID_WIDTH := 0.075

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float now = 0.0;
uniform float fade_s = 20.0;
global uniform float weather_wet;
global uniform float weather_snow;
varying float v_a;
void vertex() {
	float age = now - INSTANCE_CUSTOM.x;
	// wet and snowy ground holds a track for minutes, dry dirt for seconds
	float hold = fade_s * (1.0 + 4.0 * weather_wet + 8.0 * weather_snow);
	v_a = INSTANCE_CUSTOM.y * clamp(1.0 - age / hold, 0.0, 1.0) * (1.0 + 0.6 * weather_wet + 0.5 * weather_snow);
}
void fragment() {
	// mud: darker and deeper; snow: a grey-blue packed groove
	vec3 c = mix(vec3(0.16, 0.12, 0.09), vec3(0.09, 0.07, 0.05), weather_wet);
	// snow: a shadowed groove, darker than the snow round it (unshaded, so a mid grey read as a
	// bright white stripe on lit snow); softer, since the ground shader draws the packed rut too
	float sn = smoothstep(0.2, 0.7, weather_snow);
	c = mix(c, vec3(0.20, 0.22, 0.27), sn);
	ALBEDO = c;
	ALPHA = clamp(v_a, 0.0, 1.0) * (1.0 - smoothstep(0.3, 0.5, abs(UV.x - 0.5))) * mix(1.0, 0.55, sn);
}
"""

var bike: Bike
var _mat: ShaderMaterial
var _next := 0
var _time := 0.0
var _last: Array = [null, null]      # last track point per wheel (null = chain broken)


func _init(the_bike: Bike) -> void:
	bike = the_bike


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
	_mat.set_shader_parameter("fade_s", FADE_S)
	_mat.render_priority = -1
	material_override = _mat
	custom_aabb = AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))


func _physics_process(delta: float) -> void:
	_time += delta
	_mat.set_shader_parameter("now", _time)
	if bike == null or not is_instance_valid(bike):
		return
	for wi in 2:
		var on: bool = bike.grounded[wi] and not bike.is_crashed and not bike.freeze
		if not on:
			_last[wi] = null
			continue
		var p: Vector3 = bike.contact_position[wi]
		var prev: Variant = _last[wi]
		if prev == null or (prev as Vector3).distance_to(p) > 3.0:
			_last[wi] = p                  # start a new chain (landing, respawn)
			continue
		var d := p - (prev as Vector3)
		if d.length() < SEG_LEN:
			continue
		var skid: float = bike.contact_skid.x if wi == 0 else bike.contact_skid.y
		var k := clampf(skid, 0.0, 1.0)
		_add(prev as Vector3, p, lerpf(WIDTH, SKID_WIDTH, k), lerpf(0.42, 0.85, k))
		_last[wi] = p


func _add(a: Vector3, b: Vector3, width: float, strength: float) -> void:
	var dir := b - a
	var up := Vector3.UP
	var side := dir.cross(up).normalized() * width
	var n := side.cross(dir).normalized()
	if n.dot(up) < 0.0:
		n = -n
	var basis := Basis(side, n * 0.001, dir)       # PlaneMesh: x across, z along
	var mm := multimesh
	mm.set_instance_transform(_next, Transform3D(basis, (a + b) * 0.5 + Vector3.UP * 0.015))
	mm.set_instance_custom_data(_next, Color(_time, strength, 0, 0))
	_next = (_next + 1) % MAX_SEGS
	mm.visible_instance_count = mini(mm.visible_instance_count + 1, MAX_SEGS)
