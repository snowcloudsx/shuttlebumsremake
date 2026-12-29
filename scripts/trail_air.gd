extends MultiMeshInstance3D
## One transparent batch. Stable world cells keep the same placement across camera moves.
const STEP := 12.0
const RADIUS := 6
var strength := Vector3.ZERO
var _shade: Image
var _cell := Vector2i.MAX
var _serial := -1
var _delay := 0.0
var _mat := ShaderMaterial.new()
var _drift := Vector3.ZERO


func _ready() -> void:
	name = "TrailAir"
	# Slots are reassigned between unrelated world patches on cell changes.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	visible = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat.shader = preload("res://scripts/trail_air.gdshader")
	material_override = _mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = 2 * (2 * RADIUS + 1) ** 2
	multimesh.visible_instance_count = 0
	# Quads expand and rotate in the shader.
	extra_cull_margin = 24.0


func configure(s: Dictionary) -> void:
	var next := Vector3(s.valley_mist, s.wind_dust, s.sun_shafts).clamp(Vector3.ZERO, Vector3.ONE)
	if next != strength:
		# Changes in intensity only need new shader weights.
		if next.sign() != strength.sign():
			_cell = Vector2i.MAX
		strength = next
		_delay = 0.0
		if strength == Vector3.ZERO:
			visible = false


func set_canopy(img: Image) -> void:
	_shade = img
	_cell = Vector2i.MAX


func update_air(delta: float, terrain: Terrain, w: Weather, direct: float) -> void:
	if strength == Vector3.ZERO or not w or not w.sun or w.covered or not w.house_sky.is_empty():
		visible = false
		return
	var camera := get_viewport().get_camera_3d()
	if not camera:
		visible = false
		return
	_delay -= delta
	_drift += w.air_velocity * delta
	if _delay > 0.0:
		if visible:
			_mat.set_shader_parameter("drift", _drift)
		return
	_delay = 0.1
	var pos := camera.global_position
	var cell := Vector2i((Vector2(pos.x, pos.z) / STEP).floor())
	if cell != _cell or terrain.edit_serial != _serial:
		_cell = cell
		_serial = terrain.edit_serial
		_populate(terrain)
	var state := w.state()
	var dry := 1.0 - smoothstep(0.0, 0.45, maxf(maxf(WeatherGround.wet, WeatherGround.snow * 5.0), maxf(state.get("w_rain", 0.0), state.get("w_snow", 0.0))))
	var morning := 1.0 - smoothstep(0.0, 4.0, absf(w.time - 7.0))
	var mist := minf(1.0, 0.22 + morning * 0.65 + WeatherGround.wet * 0.4 + float(state.get("w_fog", 0.0)))
	var dust := dry * minf(1.0, 0.25 + w.air_velocity.length() * 0.25)
	var sun := w.sun.global_basis.z
	var light := smoothstep(-0.12, 0.35, sun.y)
	var weights := strength * Vector3(mist * lerpf(0.09, 1.0, light), dust * light, direct * light)
	visible = multimesh.visible_instance_count > 0 and weights.length_squared() > 0.00001
	if visible:
		_mat.set_shader_parameter("weights", weights)
		_mat.set_shader_parameter("sun_dir", sun)
		_mat.set_shader_parameter("sun_tint", w.sun.light_color)
		_mat.set_shader_parameter("mist_tint", w.env.fog_light_color)
		_mat.set_shader_parameter("drift", _drift)


func _put(index: int, p: Vector3, data: Color) -> int:
	multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, p))
	multimesh.set_instance_custom_data(index, data)
	return index + 1


func _populate(t: Terrain) -> void:
	var count := 0
	var rng := RandomNumberGenerator.new()
	var scale := _shade.get_width() / (2.0 * Terrain.HALF)
	for j in range(_cell.y - RADIUS, _cell.y + RADIUS + 1):
		for i in range(_cell.x - RADIUS, _cell.x + RADIUS + 1):
			rng.seed = hash(Vector2i(i, j))
			var x := (i + rng.randf()) * STEP
			var z := (j + rng.randf()) * STEP
			if maxf(absf(x), absf(z)) > Terrain.HALF - STEP:
				continue
			var p := Vector3(x, t.get_height(x, z), z)
			var phase := rng.randf()
			var shade := _shade.get_pixel(int((x + Terrain.HALF) * scale), int((z + Terrain.HALF) * scale)).r
			if strength.z > 0.0 and shade > 0.03 and shade < 0.52:
				count = _put(count, p, Color(0, 0, 1, phase))
			var hollow := 0.0
			# Keep dust out of mist pockets even when mist is turned off.
			var dusty := strength.y > 0.0 and shade < 0.12 and rng.randf() < 0.32
			if strength.x > 0.0 or dusty:
				var rim := t.get_height(x - STEP, z) + t.get_height(x + STEP, z) + t.get_height(x, z - STEP) + t.get_height(x, z + STEP)
				hollow = smoothstep(0.06, 1.1, rim * 0.25 - p.y)
			if hollow > 0.05:
				if strength.x > 0.0:
					count = _put(count, p, Color(hollow, 0, 0, phase))
			elif dusty:
				count = _put(count, p, Color(0, 1, 0, phase))
	multimesh.visible_instance_count = count
