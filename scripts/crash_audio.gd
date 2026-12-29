class_name CrashAudio
extends Node3D
## The sound of a crash after its first hit (RideAudio's "crash" sample): the rider's body
## thudding into the ground as it tumbles, the scrape of it sliding along, and the bike clattering
## and scraping away on its own. A child of the Ragdoll, so it goes when the rider is reset.
##
## Hits come from the bodies' velocities: a sudden change in one physics step near the ground is
## something hitting it (the ragdoll needs no contact reporting). Sliding is a body near the ground
## that keeps moving along it.

const HIT_DV := 1.5              # m/s change in one physics step that is a body hitting something
const BIKE_HIT_DV := 1.1
const BIG_DV := 7.0              # a change this big is a full-volume hit
const GAP := 0.1                 # s: one body doesn't thud again sooner than this (a bounce, not a buzz)
const NEAR := 0.3                # m between a body's surface and the ground that counts as on it
const SLIDE_FULL := 5.0          # m/s along the ground that is a full-volume slide
const QUIET := -60.0
const THUD_VOICES := 4
## [ragdoll body, pitch, how far its surface is from its centre]: the heavy ones, which are heard
const HEARD := [["torso", 0.82, 0.16], ["head", 1.25, 0.12], ["th_l", 1.0, 0.08], ["th_r", 1.0, 0.08]]

var volume := 0.8
var _bike: RigidBody3D
var _bodies: Array[RigidBody3D] = []
var _pitch: Array[float] = []
var _radius: Array[float] = []
var _prev: Array[Vector3] = []
var _last_hit: Array[float] = []
var _bike_prev := Vector3.ZERO
var _bike_last_hit := -1.0
var _thuds: Array[AudioStreamPlayer3D] = []
var _clank: AudioStreamPlayer3D
var _slide: AudioStreamPlayer3D
var _bike_slide: AudioStreamPlayer3D
var _next := 0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _surface_pitch := 1.0
var _ray := PhysicsRayQueryParameters3D.new()


## streams: {"thud", "clank", "slide"} (made once by RideAudio, so a crash never waits on synthesis).
func setup(ragdoll: Ragdoll, bike: RigidBody3D, streams: Dictionary, vol: float) -> void:
	_bike = bike
	volume = vol
	var exclude: Array[RID] = [bike.get_rid()]
	for b: RigidBody3D in ragdoll.bodies.values():
		exclude.append(b.get_rid())
	for h: Array in HEARD:
		var b: RigidBody3D = ragdoll.bodies.get(h[0])
		if b == null:
			continue
		_bodies.append(b)
		_pitch.append(h[1])
		_radius.append(h[2])
		_prev.append(b.linear_velocity)
		_last_hit.append(-1.0)
	_bike_prev = bike.linear_velocity
	_ray.exclude = exclude
	_ray.collision_mask = 1
	for i in THUD_VOICES:
		_thuds.append(_voice(streams["thud"]))
	_clank = _voice(streams["clank"])
	_slide = _voice(streams["slide"])
	_bike_slide = _voice(streams["slide"])


func _voice(stream: AudioStream) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.unit_size = 5.0
	p.max_distance = 32.0
	p.volume_db = QUIET
	add_child(p)
	return p


func _physics_process(delta: float) -> void:
	if _bodies.is_empty() or volume <= 0.0:
		return
	_t += delta
	var space := get_world_3d().direct_space_state
	var slide_speed := 0.0
	var slide_at := Vector3.ZERO
	var slide_pitch := 1.0
	for i in _bodies.size():
		var b := _bodies[i]
		if not is_instance_valid(b):
			continue
		var v := b.linear_velocity
		var dv := (v - _prev[i]).length()
		_prev[i] = v
		var ground := _ground_gap(space, b.global_position, _radius[i])
		if ground > NEAR:
			continue
		if dv > HIT_DV and _t - _last_hit[i] > GAP:
			_last_hit[i] = _t
			_thud(b.global_position, dv, _pitch[i] * _surface_pitch)
		var along := Vector3(v.x, 0.0, v.z).length()
		if along > slide_speed:
			slide_speed = along
			slide_at = b.global_position
			slide_pitch = _surface_pitch
	_loop(_slide, slide_speed, slide_at, 0.85, slide_pitch, delta)
	# the bike, tumbling or sliding on its own
	if is_instance_valid(_bike):
		var bv := _bike.linear_velocity
		var bdv := (bv - _bike_prev).length()
		_bike_prev = bv
		var on := _ground_gap(space, _bike.global_position, 0.35) <= NEAR
		if on and bdv > BIKE_HIT_DV and _t - _bike_last_hit > GAP:
			_bike_last_hit = _t
			_clank.global_position = _bike.global_position
			_clank.pitch_scale = _rng.randf_range(0.88, 1.12)
			_clank.volume_db = linear_to_db(_strength(bdv, BIKE_HIT_DV) * volume * 0.8)
			_clank.play()
		# (metal and plastic on dirt: higher than a body)
		_loop(_bike_slide, Vector3(bv.x, 0.0, bv.z).length() if on else 0.0, _bike.global_position, 0.6, 1.45 * _surface_pitch, delta)


## How far below a body's surface the ground is (INF: no ground within a metre).
func _ground_gap(space: PhysicsDirectSpaceState3D, at: Vector3, radius: float) -> float:
	_ray.from = at
	_ray.to = at + Vector3.DOWN * (radius + 1.0)
	var hit := space.intersect_ray(_ray)
	if hit.is_empty():
		return INF
	var body := hit.collider as Node
	_surface_pitch = 1.0
	if body:
		match body.get_meta("audio_surface", body.get_meta("surface", "")):
			"grass": _surface_pitch = 0.73
			"wood": _surface_pitch = 1.12
			"concrete", "rock": _surface_pitch = 1.26
	return at.y - (hit.position as Vector3).y - radius


func _strength(dv: float, from: float) -> float:
	return lerpf(0.25, 1.0, clampf((dv - from) / (BIG_DV - from), 0.0, 1.0))


func _thud(at: Vector3, dv: float, pitch: float) -> void:
	var p := _thuds[_next]
	_next = (_next + 1) % _thuds.size()
	p.global_position = at
	p.pitch_scale = pitch * _rng.randf_range(0.9, 1.1)
	p.volume_db = linear_to_db(_strength(dv, HIT_DV) * volume)
	p.play()


## A loop that follows how fast something slides, fading in and out smoothly.
func _loop(p: AudioStreamPlayer3D, speed: float, at: Vector3, gain: float, pitch: float, delta: float) -> void:
	var want := smoothstep(0.4, SLIDE_FULL, speed) * gain * volume
	var now := db_to_linear(p.volume_db) if p.playing else 0.0
	now = move_toward(now, want, delta * 4.0)
	if now <= 0.002:
		if p.playing:
			p.stop()
		return
	if not p.playing:
		p.play(_rng.randf_range(0.0, 1.5))
	p.global_position = at
	p.volume_db = linear_to_db(now)
	p.pitch_scale = pitch * (0.8 + 0.05 * minf(speed, 8.0))
