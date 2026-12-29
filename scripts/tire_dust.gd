extends Node3D
## Dirt effects around the tyres (day2video2): fine dust streams during tyre scrub, a burst on
## touchdown, roost spray thrown up and out of the rear tyre in hard carves (berms, skids), dust
## columns that rise from a lip after takeoff and linger, and (via CrashDust) crash dust that
## keeps billowing while the rider slides. Puffs are soft, round and lit by the sun (shaded
## billboards with a sphere normal map).
##
## Public API (used by bike.gd and ride_replay.gd): Sample, Frame, warmup(), show_contacts(),
## burst(), clear(). Takeoffs are detected from the contact samples alone (both contact points
## stop moving after travelling fast), so replays get the same columns.
##
## physicsexampleimportant 0.5-4.5 s: a hard fast berm carve also throws DEBRIS (dirt clods and
## grey pebbles, bigger than the spray) high out of the turn, hanging ~1 s. downlaod8 5.5-6.5 s:
## a heavy landing throws a big DUST CLOUD out round the wheels and leaves a DUST TRAIL behind
## the rear wheel for a moment as the bike rolls on.

const CrashDust := preload("res://scripts/crash_dust.gd")

const ROOST_MIN := 0.33          # scrub strength (after dirt) that starts the roost spray
const TAKEOFF_SPEED := 6.0       # m/s along the ground before the wheels leave it
const TAKEOFF_STILL := 0.07      # s both contacts must be frozen to call it a takeoff
const CLOUD_MIN := 0.09          # roost power (scrub x dirt x speed) that throws the big cloud
const DEBRIS_MIN := 0.16         # roost power that also throws clods and pebbles high
const LAND_CLOUD_MIN := 0.42     # landing strength (0.28 soft .. 1 at 10.5 m/s) for the big cloud
const MOTO_CLODS := 130           # in the air behind the electric motocross bike (half on web)
const TRAIL_TIME := 1.1          # s a heavy landing leaves a dust trail behind the rear wheel

class Sample:
	var point := Vector3.ZERO
	var direction := Vector3.UP
	var strength := 0.0
	var dirt := 0.0
	var drive := 0.0             # a motor driving the rear tyre: how hard it digs, 0..1 (motor_dig)

	func copy() -> Sample:
		var sample := Sample.new()
		sample.point = point
		sample.direction = direction
		sample.strength = strength
		sample.dirt = dirt
		sample.drive = drive
		return sample

class Frame:
	var contacts: Array[Sample] = []
	var landings: Array[Sample] = []

static var _puff: QuadMesh
static var _clod: QuadMesh
var _roost: Array[CPUParticles3D] = []
var _bursts: Array[CPUParticles3D] = []
## Settings > Graphics "Dust roosts": off = no rear-tyre spray or big roost cloud (the small
## rolling / landing dust stays).
static var roost_enabled := true
## The Dust setting: off, none of it shows (scrub, landings, roost, takeoff columns, crashes).
static var enabled := true
## Settings > Graphics "Dust intensity", 1 = normal (0.1 .. 2): how many puffs the dust emitters
## have and how thick each one looks. The clods and pebbles thrown by roosts and carves are dirt,
## not dust: they stay as they are.
static var intensity := 1.0
var _k := 1.0
var _base := {}                      # dust emitter -> its particle count at intensity 1
var _was_on := true
var _spray: CPUParticles3D           # rear-tyre clods
var _spray_dust: CPUParticles3D      # the dust cloud that goes with them
var _cloud: CPUParticles3D           # big lingering roost cloud on hard fast carves (day2video4)
var _debris: CPUParticles3D          # clods + pebbles thrown high by a hard fast carve
var _land_clouds: Array[CPUParticles3D] = []
var _land_i := 0
var _trail: CPUParticles3D           # dust left behind the rear wheel after a heavy landing
var _trail_t := 0.0
var _trail_k := 0.0
var _columns: Array[CPUParticles3D] = []
var _column_i := 0
var _web := OS.has_feature("web")

# takeoff detection
var _last_point: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _still: Array[float] = [0.0, 0.0]
var _vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _air_fired := false


func _ready() -> void:
	if _puff == null:
		_puff = _build_puff()
		_clod = _build_clod()
	for wheel in 2:
		_roost.append(_emitter(64 if wheel == 0 else 30, false))
		_bursts.append(_emitter(42 if wheel == 0 else 24, true))
	_spray = _clods()
	_spray_dust = _emitter(36, false)
	_spray_dust.lifetime = 1.1
	_spray_dust.spread = 24.0
	_spray_dust.gravity = Vector3.UP * 0.2
	for i in 2:
		_columns.append(_column())
	_cloud = _big_cloud()
	_debris = _debris_spray()
	for i in 2:
		_land_clouds.append(_land_cloud())
	_trail = _emitter(40, false)
	_trail.lifetime = 1.6
	_trail.spread = 40.0
	_trail.gravity = Vector3.UP * 0.25
	_trail.damping_min = 1.6
	_trail.damping_max = 2.6
	for e: CPUParticles3D in _roost + _bursts + _columns + _land_clouds + [_spray_dust, _cloud, _trail]:
		_base[e] = e.amount
	_fit_intensity()
	# crash dust needs the bike's crash signal and its ragdoll: only when we sit on a bike
	var bike := get_parent()
	if bike and bike.has_signal("crashed"):
		var crash := CrashDust.new()
		crash.setup(bike, _puff)
		add_child(crash)


## Gives the dust emitters the particle counts for the Dust intensity setting (a count change
## starts an emitter afresh, so only when the setting moves).
func _fit_intensity() -> void:
	_k = intensity
	for e: CPUParticles3D in _base:
		e.amount = maxi(1, roundi(int(_base[e]) * _k))


func warmup(point: Vector3) -> void:
	# Pay the WebGL particle shader's first draw cost during initial scene setup.
	var emitter := _emitter(1, true)
	emitter.amount = 1
	emitter.color.a = 0.0
	emitter.global_position = point
	emitter.lifetime = 0.16
	emitter.finished.connect(emitter.queue_free)
	emitter.emitting = true


## How hard the electric motocross bike's rear tyre tears at the ground, 0..1: the push it gets there,
## against the most its motor can give. 0 on a bicycle, off the ground and off the throttle.
static func motor_dig(bike: Node) -> float:
	var moto: Variant = bike.get("moto") if bike else null
	if not moto is Dictionary or (moto as Dictionary).is_empty() or not bike.grounded[0] or bike.is_crashed:
		return 0.0
	# (motor_load is the push against the most it has; a motor turned down in the Garage has less)
	return clampf(float(bike.motor_load), 0.0, 1.0) * float((moto as Dictionary).get("dig", 1.0)) * lerpf(0.35, 1.0, float(bike.motor_hp) / float(moto["hp_max"])) \
		* smoothstep(0.3, 2.5, absf(bike.contact_speed[0]))


func show_contacts(contacts: Array[Sample], active := true) -> void:
	var on_bike := get_parent()
	if on_bike and on_bike.get("moto") is Dictionary:      # (a replay's samples bring their own)
		# (the rider's hand is on and off it all the time: it dies down, it doesn't blink)
		contacts[0].drive = maxf(motor_dig(on_bike), contacts[0].drive * exp(-7.0 * get_process_delta_time()) if on_bike.grounded[0] else 0.0)
		if on_bike.moto.is_empty() and _spray.amount != (26 if _web else 48):
			_spray.amount = 26 if _web else 48             # back on a bicycle
	if not enabled:
		if _was_on:
			_was_on = false
			clear()
		return
	_was_on = true
	if _k != intensity:
		_fit_intensity()
	for wheel in 2:
		var sample := contacts[wheel]
		var emitter := _roost[wheel]
		var dry_strength := maxf(sample.strength, sample.drive * 0.55) * lerpf(0.14, 1.0, sample.dirt) * _dry()
		emitter.emitting = active and dry_strength > 0.055
		if not emitter.emitting:
			continue
		emitter.global_position = sample.point
		emitter.direction = sample.direction
		emitter.initial_velocity_min = lerpf(0.9, 2.6, dry_strength)
		emitter.initial_velocity_max = lerpf(2.2, 6.2, dry_strength)
		emitter.color = _tint(sample.dirt, lerpf(0.16, 0.56, dry_strength))
	_show_roost(contacts[0], active)
	_show_trail(contacts[0], active)
	_track_takeoff(contacts, active)


func burst(wheel: int, sample: Sample) -> void:
	if sample == null or not enabled:
		return
	var strength := sample.strength * lerpf(0.22, 1.0, sample.dirt) * _dry()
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
	_land_burst(sample, strength)


## A heavy landing: a big cloud out round the wheel and a trail behind it for a moment.
func _land_burst(sample: Sample, strength: float) -> void:
	if strength < LAND_CLOUD_MIN or sample.dirt < 0.25 or _dry() < 0.4:
		return
	var k := smoothstep(LAND_CLOUD_MIN, 0.95, strength)
	var e := _land_clouds[_land_i]
	_land_i = (_land_i + 1) % _land_clouds.size()
	e.global_position = sample.point + Vector3.UP * 0.1
	e.direction = Vector3.UP
	e.initial_velocity_min = lerpf(1.6, 2.6, k)
	e.initial_velocity_max = lerpf(3.4, 6.0, k)
	e.scale_amount_min = lerpf(1.4, 2.2, k)
	e.scale_amount_max = lerpf(3.0, 5.0, k)
	e.color = _tint(sample.dirt, lerpf(0.55, 0.9, k))
	if sample.drive > 0.0:                 # the motocross bike: twice the weight, and its wheel digging
		var more := 1.0 + 0.45 * sample.drive
		e.initial_velocity_max *= more
		e.scale_amount_min *= more
		e.scale_amount_max *= more
	e.restart()
	e.emitting = true
	if k > _trail_k or _trail_t <= 0.0:
		_trail_k = k
		_trail_t = TRAIL_TIME * lerpf(0.6, 1.0, k)


func _show_trail(sample: Sample, active: bool) -> void:
	if _trail_t > 0.0:
		_trail_t -= 1.0 / float(Engine.physics_ticks_per_second)
	var speed := _vel[0].length()
	var on := active and _trail_t > 0.0 and speed > 2.0 and sample.dirt > 0.2
	_trail.emitting = on
	if not on:
		return
	var fade := clampf(_trail_t / (TRAIL_TIME * 0.6), 0.0, 1.0) * _trail_k
	_trail.global_position = sample.point + Vector3.UP * 0.12
	# kicked up and back, the bike rolls away from it
	var back := -_vel[0].normalized()
	_trail.direction = (back * 0.5 + Vector3.UP).normalized()
	_trail.initial_velocity_min = 0.6
	_trail.initial_velocity_max = 1.4 + speed * 0.08
	_trail.scale_amount_min = lerpf(0.9, 1.6, fade)
	_trail.scale_amount_max = lerpf(1.8, 3.2, fade)
	_trail.color = _tint(sample.dirt, lerpf(0.2, 0.7, fade) * _dry())


func clear() -> void:
	for emitter in _roost + _bursts + _columns + _land_clouds:
		emitter.restart()
		emitter.emitting = false
	_spray.emitting = false
	_spray_dust.emitting = false
	_cloud.restart()
	_cloud.emitting = false
	_debris.emitting = false
	_trail.emitting = false
	_trail_t = 0.0
	_air_fired = false
	for w in 2:
		_still[w] = 0.0
		_vel[w] = Vector3.ZERO
	for c in get_children():
		if c.has_method("clear"):
			c.clear()


# ---------------------------------------------------------------- roost spray

## Hard rear-wheel scrub (a loaded berm, a skid) throws clods up and out with a dust cloud.
func _show_roost(sample: Sample, active: bool) -> void:
	var scrub := sample.strength * lerpf(0.1, 1.0, sample.dirt)
	# a motor throws clods all the way out of a turn, on grass too, but no big cloud: that would
	# hang right in front of a camera that follows
	var dug := sample.drive * lerpf(0.45, 1.0, sample.dirt)
	var dry := maxf(scrub, dug)
	var on := active and roost_enabled and dry > ROOST_MIN
	# wet or snowy ground still throws clods (mud, or powder), but no dust goes up with them
	var damp := _dry()
	if sample.drive > 0.0 and _spray.amount != MOTO_CLODS >> int(_web):
		_spray.amount = MOTO_CLODS >> int(_web)          # (it starts afresh: once)
	_spray.emitting = on
	# hard on the throttle it puffs dust too, thinner than a scrub's and gone sooner (it hangs less in front
	# of the camera)
	var puffs := dug > 0.62 and dug > scrub and sample.dirt > 0.4
	_spray_dust.emitting = on and damp > 0.3 and (scrub > ROOST_MIN or puffs)
	_show_cloud(sample, scrub * damp, active and roost_enabled)
	if not on:
		return
	var k := smoothstep(ROOST_MIN, 0.9, dry)
	# sample.direction already points back and out of the turn; lift it into a rooster tail
	var dir := (sample.direction + Vector3.UP * 0.75).normalized()
	_spray.global_position = sample.point
	_spray.direction = dir
	_spray.initial_velocity_min = lerpf(2.6, 4.0, k)
	_spray.initial_velocity_max = lerpf(4.5, 7.5, k)
	_spray.spread = 16.0
	_spray.scale_amount_max = 1.4
	_spray.scale_amount_min = 0.5
	if dug > scrub:                        # low and flat out behind it, in bigger lumps
		_spray.direction = (sample.direction + Vector3.UP * 0.35).normalized()
		_spray.initial_velocity_min = lerpf(3.0, 5.0, k)
		_spray.initial_velocity_max = lerpf(6.0, 10.5, k)
		_spray.spread = 13.0
		_spray.scale_amount_min = 0.3
		_spray.scale_amount_max = 1.7
	var clod := _tint(sample.dirt, 1.0, false).darkened(0.25 + 0.3 * WeatherGround.wet)
	if dug > scrub:                        # from under the dry top: dark, damp soil
		clod = Color(clod.r * 0.56, clod.g * 0.47, clod.b * 0.40, clod.a)
	clod = clod.lerp(Color(0.9, 0.92, 0.96), smoothstep(0.2, 0.6, WeatherGround.snow))
	_spray.color = clod
	_spray_dust.global_position = sample.point + Vector3.UP * 0.15
	_spray_dust.direction = dir
	_spray_dust.initial_velocity_min = lerpf(1.6, 2.6, k)
	_spray_dust.initial_velocity_max = lerpf(3.0, 5.2, k)
	_spray_dust.scale_amount_max = lerpf(1.5, 2.4, k)
	_spray_dust.color = _tint(sample.dirt, lerpf(0.35, 0.62, k))
	if puffs and scrub <= ROOST_MIN:
		_spray_dust.direction = (sample.direction + Vector3.UP * 0.4).normalized()
		_spray_dust.scale_amount_max = 1.9
		_spray_dust.color = _tint(sample.dirt, lerpf(0.22, 0.42, k))


## day2video4 0.6-2.2 s: carving hard and fast on a bank throws a big brown cloud off the rear
## wheel that arcs out behind / outside the turn and hangs in the air for 2-3 s. Power is
## scrub x dirt (grass makes little) x ground speed.
func _show_cloud(sample: Sample, dry: float, active: bool) -> void:
	var speed := _vel[0].length()
	var power := dry * smoothstep(3.5, 13.0, speed)
	var on := active and power > CLOUD_MIN
	_cloud.emitting = on
	_show_debris(sample, power, active)
	if not on:
		return
	var k := smoothstep(CLOUD_MIN, 0.5, power)
	# thrown back and out of the turn, lifted; a share of the bike's speed carries it along
	var out := sample.direction
	out.y = 0.0
	var dir := (out.normalized() * 0.9 + Vector3.UP * 0.55).normalized() if out.length() > 0.01 else Vector3.UP
	_cloud.global_position = sample.point + Vector3.UP * 0.25
	_cloud.direction = dir
	_cloud.initial_velocity_min = lerpf(2.0, 3.5, k) + speed * 0.12
	_cloud.initial_velocity_max = lerpf(4.0, 7.5, k) + speed * 0.22
	_cloud.scale_amount_min = lerpf(2.4, 3.4, k)
	_cloud.scale_amount_max = lerpf(4.0, 6.5, k)
	var c := _tint(sample.dirt, lerpf(0.6, 0.95, k) * lerpf(0.35, 1.0, sample.dirt))
	_cloud.color = Color(c.r * 0.86, c.g * 0.8, c.b * 0.72, c.a)     # browner than the fine dust


## physicsexampleimportant 3.4-4.5 s: clods and grey pebbles thrown high out of a hard fast carve,
## arcing out over the outside of the berm (well above and past the fine spray). Thrown even on
## damp ground (mud flies too); none on grass.
func _show_debris(sample: Sample, power: float, active: bool) -> void:
	var on := active and power > DEBRIS_MIN and sample.dirt > 0.3
	_debris.emitting = on
	if not on:
		return
	var k := smoothstep(DEBRIS_MIN, 0.55, power)
	var speed := _vel[0].length()
	var out := sample.direction
	out.y = 0.0
	var dir := (out.normalized() * 0.75 + Vector3.UP * 0.8).normalized() if out.length() > 0.01 else Vector3.UP
	_debris.global_position = sample.point + Vector3.UP * 0.1
	_debris.direction = dir
	_debris.initial_velocity_min = lerpf(3.5, 5.0, k) + speed * 0.1
	_debris.initial_velocity_max = lerpf(6.0, 9.5, k) + speed * 0.18
	var c := _tint(sample.dirt, 1.0, false).darkened(0.3 + 0.3 * WeatherGround.wet)
	_debris.color = c


# ---------------------------------------------------------------- takeoff columns

## Both contact points stop updating once the wheels leave the ground. If they had been moving
## fast just before, that was a takeoff: leave a column of dust rising off the lip.
func _track_takeoff(contacts: Array[Sample], active: bool) -> void:
	var dt := maxf(get_process_delta_time(), 0.001)
	for w in 2:
		var p := contacts[w].point
		var d := p.distance_to(_last_point[w])
		if d > 3.0:
			_vel[w] = Vector3.ZERO          # reset / teleport, not motion
			_still[w] = 0.0
		elif d > 0.0005:
			_vel[w] = _vel[w].lerp((p - _last_point[w]) / dt, 0.5)
			_still[w] = 0.0
		else:
			_still[w] += dt
		_last_point[w] = p
	if _still[0] < 0.03 or _still[1] < 0.03:
		_air_fired = false
	if not active or _air_fired:
		return
	if _still[0] < TAKEOFF_STILL or _still[1] < TAKEOFF_STILL or _still[0] > 0.4:
		return
	var v := _vel[0]
	if v.length() < TAKEOFF_SPEED:
		return
	_air_fired = true
	var dirt := contacts[0].dirt
	if dirt < 0.25 or _dry() < 0.4:
		return
	var col := _columns[_column_i]
	_column_i = (_column_i + 1) % _columns.size()
	var speed := v.length()
	var k := smoothstep(TAKEOFF_SPEED, 16.0, speed)
	col.global_position = _last_point[0]
	# carried a little with the bike, mostly rising
	col.direction = (v / speed * 0.45 + Vector3.UP).normalized()
	col.initial_velocity_min = lerpf(0.5, 1.0, k)
	col.initial_velocity_max = lerpf(1.3, 2.4, k)
	col.color = _tint(dirt, lerpf(0.6, 0.85, k))
	col.restart()
	col.emitting = true


# ---------------------------------------------------------------- emitters

func _emitter(count: int, one_shot: bool) -> CPUParticles3D:
	var emitter := CPUParticles3D.new()
	emitter.top_level = true
	emitter.emitting = false
	emitter.local_coords = false
	emitter.mesh = _puff
	emitter.amount = maxi(9, roundi(count * 0.58)) if _web else count
	if _web:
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


## Dirt clods: small dark bits on a ballistic arc.
func _clods() -> CPUParticles3D:
	var e := CPUParticles3D.new()
	e.top_level = true
	e.emitting = false
	e.local_coords = false
	e.mesh = _clod
	e.amount = 26 if _web else 48
	if _web:
		e.fixed_fps = 30
	e.lifetime = 0.75
	e.lifetime_randomness = 0.3
	e.spread = 16.0
	e.gravity = Vector3(0.0, -9.8, 0.0)
	e.damping_min = 0.2
	e.damping_max = 0.6
	e.scale_amount_min = 0.5
	e.scale_amount_max = 1.4
	e.angle_min = 0.0
	e.angle_max = 360.0
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.8, 1.0])
	fade.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	e.color_ramp = fade
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(e)
	return e


## Clods and pebbles: a mix of dark soil lumps and grey stones (per-particle tint), ~1.2 s arcs.
func _debris_spray() -> CPUParticles3D:
	var e := _clods()
	e.amount = 22 if _web else 40
	e.lifetime = 1.25
	e.lifetime_randomness = 0.35
	e.spread = 24.0
	e.scale_amount_min = 1.1
	e.scale_amount_max = 2.6
	var mix := Gradient.new()
	mix.offsets = PackedFloat32Array([0.0, 0.55, 0.62, 1.0])
	mix.colors = PackedColorArray([Color(0.75, 0.7, 0.62), Color(1, 1, 1), Color(1.25, 1.3, 1.4), Color(1.5, 1.5, 1.55)])
	e.color_initial_ramp = mix
	return e


## A heavy landing's cloud: big puffs thrown out all round and up, hanging ~2 s.
func _land_cloud() -> CPUParticles3D:
	var e := _emitter(44, true)
	e.amount = 24 if _web else 44
	e.explosiveness = 0.9
	e.lifetime = 2.1
	e.lifetime_randomness = 0.3
	e.spread = 80.0
	e.gravity = Vector3.UP * 0.15
	e.damping_min = 2.0
	e.damping_max = 3.2
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.08, 0.5, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0.6), Color.WHITE, Color(1, 1, 1, 0.7), Color(1, 1, 1, 0)])
	e.color_ramp = fade
	return e


## The big roost cloud: large soft puffs, thrown hard, stopped by drag, hanging ~2.5 s.
func _big_cloud() -> CPUParticles3D:
	var e := _emitter(70, false)
	e.amount = 40 if _web else 90
	e.lifetime = 2.6
	e.lifetime_randomness = 0.3
	e.spread = 26.0
	e.gravity = Vector3.UP * 0.12
	e.damping_min = 2.4
	e.damping_max = 3.6
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.08, 0.45, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0.5), Color.WHITE, Color(1, 1, 1, 0.7), Color(1, 1, 1, 0)])
	e.color_ramp = fade
	var growth := Curve.new()
	growth.add_point(Vector2(0.0, 0.25))
	growth.add_point(Vector2(0.2, 0.7))
	growth.add_point(Vector2(1.0, 1.0))
	e.scale_amount_curve = growth
	return e


## A dust column: big slow puffs that drift up off the lip and hang for ~2 s.
func _column() -> CPUParticles3D:
	var e := _emitter(30, true)
	e.explosiveness = 0.75
	e.lifetime = 2.1
	e.lifetime_randomness = 0.3
	e.spread = 38.0
	e.gravity = Vector3.UP * 0.22
	e.damping_min = 0.9
	e.damping_max = 1.6
	e.scale_amount_min = 1.5
	e.scale_amount_max = 3.2
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.12, 0.55, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0.6), Color.WHITE, Color(1, 1, 1, 0.75), Color(1, 1, 1, 0)])
	e.color_ramp = fade
	var growth := Curve.new()
	growth.add_point(Vector2(0.0, 0.35))
	growth.add_point(Vector2(0.3, 0.8))
	growth.add_point(Vector2(1.0, 1.0))
	e.scale_amount_curve = growth
	return e


## How dusty the ground can be: soaked or snowy ground throws none.
static func _dry() -> float:
	if not WeatherGround.active():
		return 1.0
	return clampf(1.0 - WeatherGround.wet * 0.9 - WeatherGround.snow * 0.95, 0.0, 1.0)


static func _tint(dirt: float, opacity: float, dust := true) -> Color:
	var soil := Color(0.61, 0.56, 0.40).lerp(Color(0.84, 0.67, 0.48), dirt)
	soil.a = minf(opacity * sqrt(intensity), 1.0) if dust else opacity     # (clods: dust = false)
	return soil


## Soft round puff, lit by the sun: alpha falls off to the rim, and a sphere normal map makes the
## lit side brighter than the shadow side.
static func _build_puff() -> QuadMesh:
	var n := 48
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var nrm := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var uv := (Vector2(x, y) + Vector2(0.5, 0.5)) / (n * 0.5) - Vector2.ONE
			var r := uv.length()
			var edge := 1.0 - smoothstep(0.10, 0.98, r)
			var lobe := 0.74 + 0.20 * sin(uv.x * 9.0 + uv.y * 5.0) * cos(uv.y * 8.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, edge * edge * lobe))
			# softened sphere normal (tangent space; image y runs down)
			var rr := minf(r, 1.0)
			var v := Vector3(uv.x * 0.8, -uv.y * 0.8, sqrt(maxf(1.0 - rr * rr * 0.64, 0.0))).normalized()
			nrm.set_pixel(x, y, Color(v.x * 0.5 + 0.5, v.y * 0.5 + 0.5, v.z * 0.5 + 0.5, 1.0))
	var material := StandardMaterial3D.new()
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.render_priority = Material.RENDER_PRIORITY_MAX   # after the helmet cam's fisheye (head_cam.gd)
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = ImageTexture.create_from_image(img)
	material.normal_enabled = true
	material.normal_texture = ImageTexture.create_from_image(nrm)
	material.roughness = 1.0
	material.metallic_specular = 0.0
	# dust scatters light: keep the shadow side from going black
	material.disable_receive_shadows = true
	material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.92, 0.92)
	mesh.material = material
	return mesh


static func _build_clod() -> QuadMesh:
	var n := 16
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var uv := (Vector2(x, y) + Vector2(0.5, 0.5)) / (n * 0.5) - Vector2.ONE
			# a crumb of soil: an uneven outline, darker underneath and in its dents
			var a := atan2(uv.y, uv.x)
			var lump := 0.74 + 0.09 * sin(a * 2.0 + 0.6) + 0.07 * sin(a * 3.0 + 2.1) + 0.06 * sin(a * 5.0 + 4.0)
			var lit := clampf(0.80 - 0.26 * uv.y + 0.14 * sin(uv.x * 7.0 + 1.0) * cos(uv.y * 6.0), 0.4, 1.0)
			img.set_pixel(x, y, Color(lit, lit, lit, 1.0 - smoothstep(lump - 0.15, lump, uv.length())))
	var material := StandardMaterial3D.new()
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.alpha_scissor_threshold = 0.5
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = ImageTexture.create_from_image(img)
	material.roughness = 1.0
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.07, 0.07)
	mesh.material = material
	return mesh
