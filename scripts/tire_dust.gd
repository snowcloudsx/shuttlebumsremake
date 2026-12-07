extends Node3D
## Fine dust streams during tire scrub. A separate short burst marks touchdown.

class Sample:
	var point := Vector3.ZERO
	var direction := Vector3.UP
	var strength := 0.0
	var dirt := 0.0

	func copy() -> Sample:
		var sample := Sample.new()
		sample.point = point
		sample.direction = direction
		sample.strength = strength
		sample.dirt = dirt
		return sample

class Frame:
	var contacts: Array[Sample] = []
	var landings: Array[Sample] = []

static var _puff: QuadMesh
var _roost: Array[CPUParticles3D] = []
var _bursts: Array[CPUParticles3D] = []


func _ready() -> void:
	if _puff == null:
		_puff = _build_puff()
	for wheel in 2:
		_roost.append(_emitter(64 if wheel == 0 else 30, false))
		_bursts.append(_emitter(42 if wheel == 0 else 24, true))


func warmup(point: Vector3) -> void:
	# Pay the WebGL particle shader's first draw cost during initial scene setup.
	var emitter := _emitter(1, true)
	emitter.amount = 1
	emitter.color.a = 0.0
	emitter.global_position = point
	emitter.lifetime = 0.16
	emitter.finished.connect(emitter.queue_free)
	emitter.emitting = true


func show_contacts(contacts: Array[Sample], active := true) -> void:
	for wheel in 2:
		var sample := contacts[wheel]
		var emitter := _roost[wheel]
		var dry_strength := sample.strength * lerpf(0.14, 1.0, sample.dirt)
		emitter.emitting = active and dry_strength > 0.055
		if not emitter.emitting:
			continue
		emitter.global_position = sample.point
		emitter.direction = sample.direction
		emitter.initial_velocity_min = lerpf(0.9, 2.6, dry_strength)
		emitter.initial_velocity_max = lerpf(2.2, 6.2, dry_strength)
		emitter.color = _tint(sample.dirt, lerpf(0.16, 0.56, dry_strength))


func burst(wheel: int, sample: Sample) -> void:
	if sample == null:
		return
	var strength := sample.strength * lerpf(0.22, 1.0, sample.dirt)
	if strength < 0.075:
		return
	var emitter := _bursts[wheel]
	emitter.global_position = sample.point
	emitter.direction = sample.direction
	emitter.scale_amount_max = lerpf(0.82, 1.9, strength)
	emitter.initial_velocity_max = lerpf(1.5, 4.7, strength)
	emitter.color = _tint(sample.dirt, lerpf(0.24, 0.74, strength))
	emitter.restart()
	emitter.emitting = true


func clear() -> void:
	for emitter in _roost + _bursts:
		emitter.restart()
		emitter.emitting = false


func _emitter(count: int, one_shot: bool) -> CPUParticles3D:
	var emitter := CPUParticles3D.new()
	emitter.top_level = true
	emitter.emitting = false
	emitter.local_coords = false
	emitter.mesh = _puff
	emitter.amount = maxi(9, roundi(count * 0.58)) if OS.has_feature("web") else count
	if OS.has_feature("web"):
		emitter.fixed_fps = 30
	emitter.one_shot = one_shot
	emitter.explosiveness = 0.92 if one_shot else 0.0
	emitter.lifetime = 0.85 if one_shot else 0.73
	emitter.lifetime_randomness = 0.36
	emitter.spread = 55.0 if one_shot else 29.0
	emitter.initial_velocity_min = 0.55
	emitter.initial_velocity_max = 2.8
	emitter.gravity = Vector3.UP * 0.38
	emitter.damping_min = 1.3
	emitter.damping_max = 2.2
	emitter.scale_amount_min = 0.55
	emitter.scale_amount_max = 1.45
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.17, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0.78), Color.WHITE, Color(1, 1, 1, 0)])
	emitter.color_ramp = fade
	var growth := Curve.new()
	growth.add_point(Vector2(0.0, 0.32))
	growth.add_point(Vector2(0.22, 0.72))
	growth.add_point(Vector2(1.0, 1.0))
	emitter.scale_amount_curve = growth
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(emitter)
	return emitter


static func _tint(dirt: float, opacity: float) -> Color:
	var soil := Color(0.61, 0.56, 0.40).lerp(Color(0.84, 0.67, 0.48), dirt)
	soil.a = opacity
	return soil


static func _build_puff() -> QuadMesh:
	var img := Image.create_empty(48, 48, false, Image.FORMAT_RGBA8)
	for y in 48:
		for x in 48:
			var uv := (Vector2(x, y) + Vector2(0.5, 0.5)) / 24.0 - Vector2.ONE
			var edge := 1.0 - smoothstep(0.10, 0.98, uv.length())
			var lobe := 0.74 + 0.20 * sin(uv.x * 9.0 + uv.y * 5.0) * cos(uv.y * 8.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, edge * edge * lobe))
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = ImageTexture.create_from_image(img)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.92, 0.92)
	mesh.material = material
	return mesh
