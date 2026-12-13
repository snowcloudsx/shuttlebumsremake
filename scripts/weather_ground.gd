class_name WeatherGround
extends RefCounted
## What the weather has done to the ground: how wet it is, how far the puddles have filled and
## how much snow has settled. Weather fills these in as rain and snow come and go; every shader
## reads them through the global uniforms weather_wet / weather_snow / weather_puddle /
## weather_rain (declared in project.godot), so the ground, trees, tyre tracks and the rocks and
## plants registered here all follow with no per-object work. The bike asks grip_at() and
## drag_at() for its tyres.
##
## Puddles: the ground shader (terrain_ground.gdshader) draws them where puddle_noise() is high
## on flat trail; puddle_at() runs the same sums on the same noise table, so the splash and the
## slip happen where you see the water.

static var wet := 0.0          # 0 dry .. 1 soaked
static var snow := 0.0         # 0 none .. 1 deep: a dusting first (cover()), then depth (depth())
static var snow_fall := 0.0    # snow falling now (fills ridden ruts back in)
static var puddles := 0.0      # 0 none .. 1 full (0 with Puddles off)
static var rain := 0.0         # rain falling now (ripples on the puddles)
## Settings > Weather "Weather changes grip": off = the bike rides the same in any weather.
static var affects_riding := true
static var terrain: Terrain

static var _mats: Array[StandardMaterial3D] = []
static var _snow_pass: ShaderMaterial
static var _pushed := Vector4(-1.0, -1.0, -1.0, -1.0)
static var _mat_state := Vector2(-1.0, -1.0)

## Snow settling on the tops of rocks, plants and props (their StandardMaterial3D's next pass).
const SNOW_CAP := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
global uniform float weather_snow;
varying vec3 wn;
varying vec3 wpos;
void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float n = fract(sin(dot(floor(wpos * 9.0), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	float s = clamp(weather_snow / 0.6, 0.0, 1.0);      // tops whiten a little behind the ground
	float cover = smoothstep(0.35, 0.75, wn.y + (n - 0.5) * 0.25 - (1.0 - s) * 0.6);
	ALBEDO = vec3(0.90, 0.92, 0.96);
	ALPHA = cover * smoothstep(0.0, 0.3, s);
	ROUGHNESS = 0.8;
}
"""


## How much of the ground the snow hides: it whitens over the first part of the build-up.
static func cover() -> float:
	return clampf(snow / 0.45, 0.0, 1.0)


## How deep the snow is for riding: none while it's a dusting, then a layer that drags.
static func depth() -> float:
	return smoothstep(0.3, 1.0, snow)


## True while the ground is anything but dry (the bike and effects skip their checks otherwise).
static func active() -> bool:
	return wet > 0.001 or snow > 0.001


## A rock / plant / prop material that should darken when wet and take snow on its top.
static func register(m: StandardMaterial3D) -> void:
	if m == null or _mats.has(m):
		return
	m.set_meta("dry_albedo", m.albedo_color)
	m.set_meta("dry_rough", m.roughness)
	_mats.append(m)
	_mat_state = Vector2(-1.0, -1.0)


## Push the values to the shaders and materials (Weather calls this at 20 Hz; it does nothing
## when nothing has changed).
static func push() -> void:
	var v := Vector4(wet, snow, puddles, rain)
	if not v.is_equal_approx(_pushed):
		_pushed = v
		RenderingServer.global_shader_parameter_set("weather_wet", wet)
		RenderingServer.global_shader_parameter_set("weather_snow", snow)
		RenderingServer.global_shader_parameter_set("weather_puddle", puddles)
		RenderingServer.global_shader_parameter_set("weather_rain", rain)
	# materials: only when it changed by a step you could see
	var ms := Vector2(snappedf(wet, 0.02), snappedf(snow, 0.02))
	if ms == _mat_state:
		return
	_mat_state = ms
	_mats = _mats.filter(func(x: StandardMaterial3D) -> bool: return is_instance_valid(x))
	if snow > 0.02 and _snow_pass == null:
		var sh := Shader.new()
		sh.code = SNOW_CAP
		_snow_pass = ShaderMaterial.new()
		_snow_pass.shader = sh
	for m in _mats:
		var base: Color = m.get_meta("dry_albedo", Color.WHITE)
		var k := 1.0 - 0.28 * wet
		m.albedo_color = Color(base.r * k, base.g * k, base.b * k, base.a)
		m.roughness = lerpf(float(m.get_meta("dry_rough", 1.0)), 0.45, wet)
		m.next_pass = _snow_pass if snow > 0.02 else null


# ------------------------------------------------------------------ puddles

static func _table(x: int, y: int, data: PackedByteArray) -> float:
	return float(data[(y & 255) * 256 + (x & 255)]) / 255.0


## terrain_ground.gdshader vnoise(): a bilinear read of the 256x256 table at the cell corner
## plus the smoothstep-shaped offset.
static func _vnoise(px: float, py: float, data: PackedByteArray) -> float:
	var ix := floorf(px)
	var iy := floorf(py)
	var fx := px - ix
	var fy := py - iy
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uy := fy * fy * (3.0 - 2.0 * fy)
	var x := int(ix)
	var y := int(iy)
	var a := lerpf(_table(x, y, data), _table(x + 1, y, data), ux)
	var b := lerpf(_table(x, y + 1, data), _table(x + 1, y + 1, data), ux)
	return lerpf(a, b, uy)


## terrain_ground.gdshader puddle_noise(): where water would collect (two scales, ~3 m and ~1 m).
static func puddle_noise(x: float, z: float) -> float:
	var data := Graphics.noise_data()
	return 0.65 * _vnoise(x * 0.31 + 13.0, z * 0.31 + 47.0, data) + 0.35 * _vnoise(x * 0.93 + 71.0, z * 0.93 + 5.0, data)


## How deep in a puddle a point is: 0 dry ground .. 1 the middle of one.
static func puddle_at(p: Vector3) -> float:
	if puddles <= 0.001 or terrain == null:
		return 0.0
	var trail := smoothstep(0.3, 0.6, terrain.trail_surface(p))
	if trail <= 0.0:
		return 0.0
	var gx := (terrain.get_height(p.x + 0.5, p.z) - terrain.get_height(p.x - 0.5, p.z))
	var gz := (terrain.get_height(p.x, p.z + 0.5) - terrain.get_height(p.x, p.z - 0.5))
	var ny := 1.0 / sqrt(1.0 + gx * gx + gz * gz)
	var flat := smoothstep(0.93, 0.985, ny)
	if flat <= 0.0:
		return 0.0
	var thr := 1.0 - 0.28 * puddles
	return smoothstep(thr, thr + 0.05, puddle_noise(p.x, p.z)) * flat * trail


# ------------------------------------------------------------------ riding

## Tyre grip at a contact point, times the dry grip. Each part grows with how much is on the
## ground: damp dirt a little, soaked more; a dusting of snow a little, a deep layer most; a
## shallow puddle a little, a full one more.
static func grip_at(p: Vector3) -> float:
	if not affects_riding or not active():
		return 1.0
	var g := _ground_grip()
	if puddles > 0.001:
		g -= 0.15 * puddle_at(p) * (0.35 + 0.65 * puddles)
	return maxf(g, 0.55)


## Grip from the wet and the snow alone (no puddles), before the floor.
static func _ground_grip() -> float:
	return 1.0 - 0.14 * wet - 0.08 * cover() - 0.18 * depth()


## Rolling resistance at a contact point, times the dry value. Snow drags more as it deepens;
## a rut you (or your last run) packed down rolls far easier than fresh powder, and the trail
## line a little easier than the open hill. Puddles drag more as they fill and deepen.
static func drag_at(p: Vector3) -> float:
	if not affects_riding or not active():
		return 1.0
	var d := 1.0
	if snow > 0.001:
		var trail := terrain.trail_surface(p) if terrain else 0.0
		var packed := WeatherField.packed_at(p)
		d += (0.4 * cover() + 3.0 * depth()) * (1.0 - 0.75 * packed) * (1.0 - 0.3 * trail)
	if puddles > 0.001:
		d += puddle_at(p) * (0.6 + 1.6 * puddles)
	return d


## The whole map's grip, without puddles (steering limits use it).
static func grip() -> float:
	if not affects_riding:
		return 1.0
	return maxf(_ground_grip(), 0.55)
