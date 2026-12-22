class_name WeatherFx
extends Node3D
## Weather around the bike: water thrown up through puddles, snow sprayed off the tyres, and mud
## that builds up on the bike and the rider's legs as you ride wet dirt (one overlay material on
## their meshes, put on only once there is mud, so a dry ride costs nothing).

## Settings > Weather "Mud on bike and rider".
static var mud_enabled := true
## 0 clean .. 1 caked; kept between runs (a reset doesn't wash the bike).
static var mud := 0.0

const MUD_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform float mud = 0.0;
// the bike's frame (world -> bike) and how far below its origin the tyres touch, so the
// "near the ground" fade rides with the bike instead of sliding over it on slopes and jumps
uniform mat4 bike_inv;
uniform float floor_y = 0.0;
varying vec3 lp;      // the part's own position in metres: splatters stick to it as it moves
varying float h;      // height above the tyres' contact, in the bike's frame

float h3(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}
// value noise in 3D (splatters stick to the parts, whatever way they face)
float vn(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(h3(i), h3(i + vec3(1, 0, 0)), u.x), mix(h3(i + vec3(0, 1, 0)), h3(i + vec3(1, 1, 0)), u.x), u.y);
	float b = mix(mix(h3(i + vec3(0, 0, 1)), h3(i + vec3(1, 0, 1)), u.x), mix(h3(i + vec3(0, 1, 1)), h3(i + vec3(1, 1, 1)), u.x), u.y);
	return mix(a, b, u.z);
}
void vertex() {
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	lp = VERTEX * sc;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	h = (bike_inv * vec4(wp, 1.0)).y - floor_y;
}
void fragment() {
	// thrown up from the tyres: thickest near the ground, reaching higher as it builds up
	float reach = 0.3 + 0.6 * mud;
	float low = 1.0 - smoothstep(reach * 0.35, reach, h);
	// turned off the axes, so the blobs don't come out in square steps
	const mat3 R = mat3(vec3(0.36, 0.48, -0.8), vec3(-0.8, 0.6, 0.0), vec3(0.48, 0.64, 0.6));
	vec3 q = R * lp;
	float n = 0.55 * vn(q * 9.0) + 0.3 * vn(R * q * 23.0 + 5.0) + 0.15 * vn(q * 57.0 + 11.0);
	float a = smoothstep(0.62, 0.7, n + low * 0.45 * mud + mud * 0.15 - 0.1);
	ALBEDO = mix(vec3(0.20, 0.15, 0.10), vec3(0.33, 0.25, 0.17), vn(q * 41.0));
	ALPHA = a * 0.95;
	ROUGHNESS = 0.9;
}
"""

var bike: Bike
var _splash: Array[CPUParticles3D] = []
var _powder: Array[CPUParticles3D] = []
var _mat: ShaderMaterial
var _meshes: Array[MeshInstance3D] = []
var _gather_t := 0.0
var _floor_y := -0.4                     # tyre contact height in the bike's frame
var _on := false


func _init(the_bike: Bike) -> void:
	bike = the_bike


func _ready() -> void:
	top_level = true
	for w in 2:
		_splash.append(_emitter(Color(0.42, 0.37, 0.31, 0.75), 0.035, 60))
		_powder.append(_emitter(Color(0.94, 0.95, 0.98, 0.85), 0.06, 50))
	var sh := Shader.new()
	sh.code = MUD_SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh


func _emitter(c: Color, size: float, count: int) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = count
	p.lifetime = 0.7
	p.emitting = false
	p.local_coords = false
	p.explosiveness = 0.0
	p.spread = 35.0
	p.gravity = Vector3(0, -9.8, 0)
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 4.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	p.color = c
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Ambience.soft_dot()
	m.render_priority = Material.RENDER_PRIORITY_MAX       # still seen through the helmet cam's fisheye
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _process(delta: float) -> void:
	if bike == null or not is_instance_valid(bike):
		return
	var riding := not bike.is_crashed and not bike.freeze and bike.visible
	var speed := bike.linear_velocity.length()
	var weather := WeatherGround.active()
	for w in 2:
		var on: bool = riding and weather and bike.grounded[w] and speed > 1.5
		var p: Vector3 = bike.contact_position[w]
		var pd := WeatherGround.puddle_at(p) if on else 0.0
		var skid: float = bike.contact_skid.x if w == 0 else bike.contact_skid.y
		# water: through puddles, thrown up and out behind the tyre
		var sp := _splash[w]
		sp.emitting = pd > 0.2
		if sp.emitting:
			var back := -bike.linear_velocity.normalized()
			sp.global_position = p + Vector3.UP * 0.05
			sp.direction = (back * 0.6 + Vector3.UP).normalized()
			sp.initial_velocity_min = 0.8 + speed * 0.15
			sp.initial_velocity_max = 1.6 + speed * 0.35
			sp.color.a = 0.75 * clampf(pd * smoothstep(1.5, 10.0, speed), 0.3, 1.0)
		# snow: a little powder rolling, a plume in a skid
		var pw := _powder[w]
		var powder := WeatherGround.snow * smoothstep(3.0, 12.0, speed) * (0.35 + skid)
		pw.emitting = on and WeatherGround.snow > 0.25 and powder > 0.12
		if pw.emitting:
			pw.global_position = p + Vector3.UP * 0.05
			pw.direction = (-bike.linear_velocity.normalized() * 0.5 + Vector3.UP).normalized()
			pw.initial_velocity_min = 0.5 + speed * 0.08
			pw.initial_velocity_max = 1.2 + speed * 0.2
			pw.gravity = Vector3(0, -2.5, 0)
			pw.color.a = 0.85 * clampf(powder, 0.25, 1.0)
		# mud: wet dirt and puddles splash the bike; it builds while you ride
		if on and mud_enabled:
			var dirt := WeatherGround.terrain.trail_surface(p) if WeatherGround.terrain else 0.0
			var wet_dirt := WeatherGround.wet * (1.0 - WeatherGround.snow) * dirt
			# slow: a few minutes of damp trail for a dirty bike, not seconds; and how caked it can
			# get follows how wet the ground is (damp loam leaves a splatter, only soaked ground cakes it)
			var cap := 0.25 + 0.75 * WeatherGround.wet
			if mud < cap:
				mud = minf(mud + delta * speed * (0.0006 * wet_dirt + 0.006 * pd + 0.002 * wet_dirt * skid), cap)
		if bike.grounded[w]:
			# (in the air it keeps the last value: the wheels hang only a little lower)
			var ly := (bike.global_transform.affine_inverse() * p).y
			_floor_y = lerpf(_floor_y, clampf(ly, -1.5, 0.5), 1.0 - exp(-4.0 * delta))
	# dries slowly in the open, rain rinses some off
	if not mud_enabled:
		mud = 0.0
	elif mud > 0.0:
		mud = maxf(mud - delta * (1.0 / 600.0 + WeatherGround.rain / 400.0) * (1.0 - WeatherGround.wet * 0.7), 0.0)
	_show_mud(delta)


func _show_mud(delta: float) -> void:
	var want := mud > 0.02
	if want != _on:
		_on = want
		_gather_t = 0.0
		if not want:
			_set_overlay(null)
			_meshes.clear()
	if not want:
		return
	# the rider and bike meshes change in the Garage: look again every couple of seconds
	_gather_t -= delta
	if _gather_t <= 0.0:
		_gather_t = 2.0
		var found: Array[MeshInstance3D] = []
		for n in bike.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.material_overlay == null or mi.material_overlay == _mat:
				found.append(mi)
		for mi in _meshes:
			if is_instance_valid(mi) and not found.has(mi) and mi.material_overlay == _mat:
				mi.material_overlay = null
		_meshes = found
		_set_overlay(_mat)
	_mat.set_shader_parameter("mud", mud)
	_mat.set_shader_parameter("bike_inv", Projection(bike.global_transform.affine_inverse()))
	_mat.set_shader_parameter("floor_y", _floor_y)


func _set_overlay(m: Material) -> void:
	for mi in _meshes:
		if is_instance_valid(mi):
			mi.material_overlay = m


## A new map or the Garage: start clean.
static func wash() -> void:
	mud = 0.0
