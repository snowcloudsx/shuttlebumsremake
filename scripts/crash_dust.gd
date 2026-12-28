extends Node3D
## Crash dust (day2video2 3.2-4.8 s): a big burst where the bike goes down, then dust that keeps
## billowing from wherever the rider or the bike is sliding along the ground.
## Created by TireDust when its parent is a bike with a `crashed` signal; reads the bike, its
## terrain and the Ragdoll that main.gd spawns (read-only). clear() stops it (bike reset).

const TireDust := preload("res://scripts/tire_dust.gd")
const FOLLOW_TIME := 4.5        # s after the crash that sliding still throws dust
const NEAR_GROUND := 0.45       # m: a body this close to the ground is sliding on it

var _bike: Node3D
var _puff: Mesh
var _burst: CPUParticles3D
var _slide: CPUParticles3D
var _t := -1.0
var _ragdoll: Node
var _web := OS.has_feature("web")
var _k := 1.0                   # the Dust intensity (TireDust.intensity) the counts are set for
var _base := {}                 # emitter -> its particle count at intensity 1


func setup(bike: Node3D, puff: Mesh) -> void:
	_bike = bike
	_puff = puff
	bike.crashed.connect(_on_crash)


func _ready() -> void:
	_burst = _make(46, true)
	_burst.explosiveness = 0.85
	_burst.lifetime = 2.6
	_burst.spread = 75.0
	_burst.direction = Vector3.UP
	_burst.initial_velocity_min = 1.2
	_burst.initial_velocity_max = 4.2
	_burst.scale_amount_min = 1.8
	_burst.scale_amount_max = 3.8
	_slide = _make(40, false)
	_slide.lifetime = 2.2
	_slide.spread = 50.0
	_slide.direction = Vector3.UP
	_slide.initial_velocity_min = 0.4
	_slide.initial_velocity_max = 1.8
	_slide.scale_amount_min = 1.4
	_slide.scale_amount_max = 3.0
	_base = {_burst: _burst.amount, _slide: _slide.amount}
	_fit_intensity()


func _fit_intensity() -> void:
	_k = TireDust.intensity
	for e: CPUParticles3D in _base:
		e.amount = maxi(1, roundi(int(_base[e]) * _k))


func clear() -> void:
	_t = -1.0
	_ragdoll = null
	_slide.emitting = false
	_burst.restart()
	_burst.emitting = false


func _on_crash(_reason: String) -> void:
	if not TireDust.enabled:
		return
	if _k != TireDust.intensity:
		_fit_intensity()
	_t = 0.0
	_ragdoll = null
	var p := _ground_point(_bike.global_position)
	var dirt := _dirt(p)
	var speed := (_bike.get("linear_velocity") as Vector3).length() if _bike.get("linear_velocity") != null else 8.0
	var k := smoothstep(3.0, 18.0, speed)
	_burst.global_position = p + Vector3.UP * 0.2
	_burst.initial_velocity_max = lerpf(2.4, 5.0, k)
	_burst.color = _tint(dirt, lerpf(0.6, 0.9, k) * lerpf(0.55, 1.0, dirt))
	_burst.restart()
	_burst.emitting = true


func _process(delta: float) -> void:
	if _t < 0.0:
		return
	if not TireDust.enabled:
		clear()
		return
	_t += delta
	if _t > FOLLOW_TIME + 2.5:
		_t = -1.0
		_slide.emitting = false
		return
	if _ragdoll == null or not is_instance_valid(_ragdoll):
		_ragdoll = _find_ragdoll()
	# the fastest body skidding along the ground throws the dust
	var best := 0.0
	var at := Vector3.ZERO
	var bodies: Array = []
	if _ragdoll and _ragdoll.get("bodies") is Dictionary:
		bodies = (_ragdoll.get("bodies") as Dictionary).values()
	bodies.append(_bike)
	for b: Variant in bodies:
		if not (b is RigidBody3D) or not is_instance_valid(b):
			continue
		var rb := b as RigidBody3D
		var p := rb.global_position
		var g := _ground_point(p)
		if p.y - g.y > NEAR_GROUND:
			continue
		var v := rb.linear_velocity
		var w := smoothstep(1.0, 6.0, Vector2(v.x, v.z).length())
		if w > best:
			best = w
			at = g
	var on := best > 0.05 and _t < FOLLOW_TIME
	_slide.emitting = on
	if on:
		var dirt := _dirt(at)
		_slide.global_position = at + Vector3.UP * 0.1
		_slide.color = _tint(dirt, lerpf(0.45, 0.8, best) * lerpf(0.5, 1.0, dirt))


func _find_ragdoll() -> Node:
	var parent := _bike.get_parent()
	if parent == null:
		return null
	for c in parent.get_children():
		if c is Ragdoll:
			return c
	return null


## Ground under a point: a ray down onto whatever the rider can hit (the terrain, built features,
## the physics test park), falling back to the terrain height.
func _ground_point(p: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space:
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 6.0, 1)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			return hit.position
	var terrain: Variant = _bike.get("terrain")
	if terrain is Terrain:
		return Vector3(p.x, (terrain as Terrain).get_height(p.x, p.z), p.z)
	return p


func _dirt(p: Vector3) -> float:
	var terrain: Variant = _bike.get("terrain")
	if terrain is Terrain and absf((terrain as Terrain).get_height(p.x, p.z) - p.y) < 1.0:
		return (terrain as Terrain).trail_surface(p)
	return 1.0


func _make(count: int, one_shot: bool) -> CPUParticles3D:
	var e := CPUParticles3D.new()
	e.top_level = true
	e.emitting = false
	e.local_coords = false
	e.mesh = _puff
	e.amount = maxi(12, roundi(count * 0.6)) if _web else count
	if _web:
		e.fixed_fps = 30
	e.one_shot = one_shot
	e.lifetime_randomness = 0.35
	e.gravity = Vector3.UP * 0.18
	e.damping_min = 1.0
	e.damping_max = 1.8
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.12, 0.6, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0.7), Color.WHITE, Color(1, 1, 1, 0.7), Color(1, 1, 1, 0)])
	e.color_ramp = fade
	var growth := Curve.new()
	growth.add_point(Vector2(0.0, 0.3))
	growth.add_point(Vector2(0.25, 0.75))
	growth.add_point(Vector2(1.0, 1.0))
	e.scale_amount_curve = growth
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(e)
	return e


static func _tint(dirt: float, opacity: float) -> Color:
	var soil := Color(0.61, 0.56, 0.40).lerp(Color(0.84, 0.67, 0.48), dirt)
	soil.a = minf(opacity * sqrt(TireDust.intensity), 1.0)
	return soil
