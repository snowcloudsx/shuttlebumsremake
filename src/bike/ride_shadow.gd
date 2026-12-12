extends MeshInstance3D
## Lightweight contact shadow for Web. It uses a single quad and no shadow map.

const SHADER := preload("res://src/bike/ride_shadow.gdshader")
var _material := ShaderMaterial.new()
var enabled := true     # off when real sun shadows are on (Graphics settings)


func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.5, 2.8)
	mesh = quad
	_material.shader = SHADER
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true


func place_shadow(center: Vector3, ground_y: float, normal: Vector3, heading: Vector3) -> void:
	var gap := maxf(0.0, center.y - ground_y - 0.38)
	visible = enabled and gap < 3.7
	if not visible:
		return
	var tangent := heading - normal * heading.dot(normal)
	if tangent.length_squared() < 0.02:
		tangent = Vector3.FORWARD - normal * normal.dot(Vector3.FORWARD)
	var scale_factor := 1.0 + minf(gap, 3.7) * 0.16
	var basis := Basis.looking_at(tangent, normal) * Basis(Vector3.RIGHT, -PI * 0.5)
	global_transform = Transform3D(basis.scaled_local(Vector3.ONE * scale_factor),
		Vector3(center.x, ground_y, center.z) + normal * 0.10)
	_material.set_shader_parameter("strength", (1.0 - smoothstep(0.2, 3.7, gap)) * 0.43)
