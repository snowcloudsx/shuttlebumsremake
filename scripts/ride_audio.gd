extends Node3D
## Spatial drivetrain and tire voices with a camera-relative stereo wind bed.

const SoundBank := preload("res://scripts/ride_sound_bank.gd")
const TOUCHDOWN := preload("res://assets/audio/bike_touchdown.wav")
const QUIET := -72.0

enum Surface { TRAIL, WOOD, HARD, SAND, ROCK }

class Frame:
	# Older clips retain the original dirt blend and shared brake control.
	var surface := Vector2i.ZERO
	var load_ratio := Vector2.ONE
	var brakes := Vector2(-1, -1)
	var locked := Vector2.ZERO
	var spin := Vector2.ZERO
	var water := Vector2.ZERO
	var hits := Vector2.ZERO
	var cadence := -1.0
	var airspeed := -1.0
	var speed := 0.0
	var hub_rate := 0.0
	var drive := 0.0
	var brake := 0.0
	var roll := Vector2.ZERO
	var slip := Vector2.ZERO
	var dirt := Vector2.ONE
	var roughness := 0.0
	var rear := Vector3.ZERO
	var front := Vector3.ZERO
	var crank := Vector3.ZERO
	var landing := 0.0
	var bottomed := false
	var crashed := false
	var air := false              # neither wheel on the ground (the hub is muted in the air)
	var motor := false            # a motor instead of pedals (MotorSynth): how fast it turns, rad/s, ...
	var exhaust := 0
	var engine := false           # ... a petrol one (EngineSynth)
	var motor_rate := 0.0
	var motor_load := 0.0         # ... and how hard it's driving (0..1) or braking the wheel (0..-1)

var bike: Bike
var terrain: Terrain
var _hub_air := 1.0              # hub level: fades out in the air, back on landing
var volume := 0.8:
	set(value):
		volume = clampf(value, 0.0, 1.0)
		if volume == 0.0 and is_node_ready():
			_stop_voices()

const HUB_HEARD_AT := 1.5         # m: the helmet camera's distance from the rear hub
var _hub: FreehubSynth           # modelled freehub (fixed ring tones, click rate from the wheel)
var _motor: MotorSynth           # a motorbike's motor or engine (made the first time one is heard)
var _drive: AudioStreamPlayer3D
var weather: Weather
var _wheel_voices: Array[Array] = []
var _rotors: Array[AudioStreamPlayer3D] = []
var _boards: Array[AudioStreamPlayer3D] = []
var _rubber: Array[AudioStreamPlayer3D] = []
var _sand: Array[AudioStreamPlayer3D] = []
var _spray: Array[AudioStreamPlayer3D] = []
var _hits: Array[AudioStreamPlayer3D] = []
var _fork: AudioStreamPlayer3D
var _slap: AudioStreamPlayer3D
## Peak wheel impacts since the last mix and replay sample, consumed independently.
var _pending := Vector2.ZERO
var _recorded := Vector2.ZERO
var _touchdown: AudioStreamPlayer3D
var _bottom_out: AudioStreamPlayer3D
var _crash_streams := {}         # CrashAudio's sounds (made here at startup, not at the crash)
var _wind: AudioStreamPlayer
var _dirt: Array[AudioStreamPlayer3D] = []
var _grass: Array[AudioStreamPlayer3D] = []
var _scrub: Array[AudioStreamPlayer3D] = []
var _voices: Array[Node] = []
var _live := Frame.new()
var _impact := 0.0
var _bottomed := false
var _crash_pending := false
var _recorded_impact := 0.0
var _recorded_bottom := false
var _recorded_crash := false
var _replaying := false
var _was_paused := false
var _was_silent := false
var _landing_duck := 0.0
# wind gusts: a level that drifts toward a new random target every so often, so the wind loop's
# volume and pitch never repeat the same way (user: the wind sounded like it was looping)
var _gust := 1.0
var _gust_to := 1.0
var _gust_next := 0.0
var _gust_rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_hub = FreehubSynth.new()
	_hub.unit_size = 5.0
	_hub.max_distance = 32.0
	add_child(_hub)
	_drive = _source(SoundBank.make("drive", 1.2, true, 55))
	_fork = _source(SoundBank.make("fork", 0.26))
	_slap = _source(SoundBank.make("slap", 0.15))
	_touchdown = _source(TOUCHDOWN)
	_touchdown.unit_size = 8.5
	_bottom_out = _source(SoundBank.make("bottom_out", 0.37))
	_crash_streams = {"thud": SoundBank.make("body_thud", 0.42), "clank": SoundBank.make("clank", 0.6),
		"slide": SoundBank.make("body_slide", 2.2, true)}
	_wind = AudioStreamPlayer.new()
	_wind.stream = SoundBank.make("wind", 9.0, true)
	_wind.volume_db = QUIET
	add_child(_wind)
	_voices.append(_wind)
	var dirt := SoundBank.make("dirt", 2.1, true)
	var grass := SoundBank.make("grass", 2.3, true)
	var scrub := SoundBank.make("scrub", 2.4, true)
	var boards := SoundBank.make("boards", 1.476, true)
	var rubber := SoundBank.make("rubber", 1.8, true)
	RemoteRider.tyre_stream = rubber
	var sand := SoundBank.make("sand", 1.7, true)
	var spray := SoundBank.make("spray", 1.9, true)
	var rotor := SoundBank.make("rotor", 1.5, true)
	bike.wheel_hit.connect(_wheel_hit)
	for i in 2:
		_hits.append(_source(TOUCHDOWN))
		_rotors.append(_source(rotor))
		_boards.append(_source(boards))
		_rubber.append(_source(rubber))
		_sand.append(_source(sand))
		_spray.append(_source(spray))
		_dirt.append(_source(dirt))
		_grass.append(_source(grass))
		_scrub.append(_source(scrub))
		_wheel_voices.append([_dirt[i], _grass[i], _boards[i], _rubber[i], _sand[i], _spray[i], _scrub[i], _rotors[i]])
	bike.landed.connect(func(load: float) -> void:
		_impact = maxf(_impact, load)
		_bottomed = _bottomed or bike.landing_bottomed
		_recorded_bottom = _recorded_bottom or bike.landing_bottomed
		_recorded_impact = maxf(_recorded_impact, load))
	bike.crashed.connect(func(_reason: String) -> void:
		_crash_pending = true
		_recorded_crash = true)


func _wheel_hit(wheel: int, speed_in: float) -> void:
	_pending[wheel] = maxf(_pending[wheel], speed_in)
	_recorded[wheel] = maxf(_recorded[wheel], speed_in)


func reset() -> void:
	_pending = Vector2.ZERO
	_recorded = Vector2.ZERO
	_impact = 0.0
	_bottomed = false
	_crash_pending = false
	_recorded_impact = 0.0
	_recorded_bottom = false
	_recorded_crash = false
	_stop_voices()


func set_replaying(enabled: bool) -> void:
	_replaying = enabled
	_stop_voices()


func silence_replay() -> void:
	_stop_voices()


func _stop_voices() -> void:
	_pending = Vector2.ZERO
	_landing_duck = 0.0
	for source in _voices:
		source.stop()
		source.volume_db = QUIET
	if _hub:
		_hub.set_state(0.0, 0.0)      # the generator keeps running; it just goes quiet
	_quiet_motor()


func _quiet_motor() -> void:
	if _motor:
		_motor.set_state(0.0, 0.0, 0.0)


func capture_frame() -> Frame:
	var frame := Frame.new()
	_read_bike(frame)
	frame.hits = _recorded
	_recorded = Vector2.ZERO
	frame.landing = _recorded_impact
	frame.bottomed = _recorded_bottom
	frame.crashed = _recorded_crash
	_recorded_impact = 0.0
	_recorded_bottom = false
	_recorded_crash = false
	return frame


func _read_bike(frame: Frame) -> void:
	frame.speed = bike.speed
	frame.hub_rate = maxf(bike.rear_wheel_rate(), 0.0)
	frame.drive = bike.in_throttle if bike.grounded[0] and not bike.is_crashed else 0.0
	frame.air = not (bike.grounded[0] or bike.grounded[1])
	frame.motor = not bike.moto.is_empty()
	if frame.motor:
		frame.engine = bike.engine != null
		frame.exhaust = bike.mx_exhaust
		frame.motor_rate = bike.motor_rate()
		frame.motor_load = (bike.engine.load if bike.engine else bike.motor_load) if not bike.is_crashed else 0.0
	frame.brake = bike.brake_level() if not bike.is_crashed else 0.0
	frame.roll = bike.contact_speed
	frame.slip = bike.contact_skid
	frame.roughness = bike.contact_roughness
	var pose := bike.global_transform
	frame.rear = pose * bike.hub_rear
	frame.front = pose * bike.hub_front
	frame.crank = pose * (bike.rig["bb"] as Vector3)
	frame.cadence = bike.pedal_rate
	frame.airspeed = frame.speed
	if weather and not weather.covered:
		frame.airspeed = (bike.linear_velocity - weather.air_velocity).length()
	frame.locked = bike.contact_lock
	frame.spin = bike.contact_spin
	frame.dirt = Vector2.ONE
	frame.surface = Vector2i.ZERO
	frame.water = Vector2.ZERO
	for i in 2:
		frame.brakes[i] = bike.wheel_brake(i == 1) if not bike.is_crashed else 0.0
		frame.load_ratio[i] = smoothstep(0.0, 780.0, bike.contact_load[i])
		var p: Vector3 = bike.contact_position[i]
		match bike.contact_material[i]:
			"wood": frame.surface[i] = Surface.WOOD
			"concrete": frame.surface[i] = Surface.HARD
			"rock": frame.surface[i] = Surface.ROCK
			"grass": frame.dirt[i] = 0.0
			"trail":
				frame.dirt[i] = terrain.trail_surface(p)
				if terrain.trail_sand(p) > 0.5:
					frame.surface[i] = Surface.SAND
				if bike.contact_load[i] > 0.0:
					frame.water[i] = maxf(WeatherGround.wet * 0.28, WeatherGround.puddle_at(p))


func _process(delta: float) -> void:
	if _replaying:
		return
	if get_tree().paused:
		if not _was_paused:
			_stop_voices()
		_was_paused = true
		return
	_was_paused = false
	if bike.freeze or volume <= 0.0:
		_pending = Vector2.ZERO
		if not _was_silent:
			_stop_voices()
		_was_silent = true
		_impact = 0.0
		_bottomed = false
		_crash_pending = false
		return
	_was_silent = false
	_read_bike(_live)
	_live.hits = _pending
	_pending = Vector2.ZERO
	_live.landing = _impact
	_live.bottomed = _bottomed
	_live.crashed = _crash_pending
	play_events(_live, 1.0)
	mix_frame(_live, delta, 1.0)
	_impact = 0.0
	_bottomed = false
	_crash_pending = false


## 0 = heard from a chase camera, 1 = heard from a camera on the rider (helmet / chin).
## Onboard, the sources are under a metre from the listener: without this their level
## jumps by the distance law and hard-pans left / right as the bike leans or the head turns.
var _onboard := 0.0


func _update_onboard(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var want := float(cam.get_meta("onboard", 0.0)) if cam else 0.0
	if absf(want - _onboard) < 0.001:
		return
	_onboard = move_toward(_onboard, want, delta * 4.0)
	for v in _voices:
		if v is AudioStreamPlayer3D:
			var p := v as AudioStreamPlayer3D
			p.panning_strength = lerpf(1.0, 0.25, _onboard)
			# a flatter distance law, so 0.4 m and 1.2 m away sound alike
			p.unit_size = lerpf(5.0, 1.0, _onboard)
			p.max_db = lerpf(3.0, -3.0, _onboard)


func mix_frame(frame: Frame, delta: float, rate: float) -> void:
	_update_onboard(delta)
	if volume <= 0.0:
		return
	# (the Web build used to update voices at 30 Hz for the browser's sample playback; it now
	# uses Godot's own mixer like desktop, so every frame is cheap and gain changes stay smooth)
	var playback_pitch := pow(rate, 0.4)
	var drive := smoothstep(0.025, 0.38, frame.drive)
	if frame.cadence == 0.0:
		drive = 0.0
	var speed_mix := smoothstep(1.0, 18.0, frame.hub_rate)
	var ratchet := 0.46 * speed_mix * (1.0 - drive)
	# the hub clicks at engagement points × wheel revs; replays at other speeds scale the rate
	_hub.global_position = frame.rear
	# heard as from the helmet in every camera (user 2026-12-20): the distance law is stretched so
	# the hub is as loud and clear from a chase camera as from a head ~1.5 m from it
	var cam := get_viewport().get_camera_3d()
	if cam:
		var d := cam.global_position.distance_to(frame.rear)
		_hub.unit_size = 5.0 * maxf(d, HUB_HEARD_AT) / HUB_HEARD_AT
		_hub.max_distance = maxf(32.0, d + 10.0)
	var hub := int(GarageLook.current.get("hub", 0))
	if bike and bike.damage:
		hub = bike.damage.hub(hub)              # (career: the hubs you've bought)
	if hub != _hub.profile:
		_hub.use_profile(hub)
	# no ratcheting in the air (user: it got grating on every jump); quick fade out, back on landing
	_hub_air = move_toward(_hub_air, 0.0 if frame.air else 1.0, delta * (8.0 if frame.air else 20.0))
	if frame.motor:
		ratchet = 0.0                 # no freehub: the chain turns with the wheel, and a motor drives it
		drive = 0.0
	_mix_motor(frame, rate, cam)
	_hub.set_state(_hub.clicks(frame.hub_rate) * rate, ratchet * volume * 1.0 * _hub_air)
	_drive.global_position = frame.crank
	var chain_pitch := lerpf(0.75, 1.4, speed_mix) if frame.cadence < 0.0 else clampf(frame.cadence / 8.0, 0.4, 1.4)
	_mix(_drive, 0.28 * drive * smoothstep(0.0, 6.0, frame.hub_rate) * lerpf(0.45, 1.0, frame.drive), chain_pitch * playback_pitch, delta)
	var wind_gain := smoothstep(3.3, 27.0, frame.speed if frame.airspeed < 0 else frame.airspeed)
	if _replaying and cam:
		wind_gain *= 1.0 - smoothstep(6.0, 32.0, cam.global_position.distance_to(frame.crank))
	var wind_duck := 1.0 - _landing_duck * 0.58
	# a camera on the helmet catches a lot more wind than one filming from behind
	_gust_next -= delta
	if _gust_next <= 0.0:
		_gust_to = _gust_rng.randf_range(0.7, 1.25)
		_gust_next = _gust_rng.randf_range(0.5, 2.2)
	_gust = lerpf(_gust, _gust_to, 1.0 - exp(-1.6 * delta))
	var gust_pitch := 1.0 + (_gust - 1.0) * 0.12
	_mix(_wind, 0.21 * wind_gain * wind_duck * _gust * (1.0 + 0.9 * _onboard),
		lerpf(0.78, 1.14, wind_gain) * gust_pitch * playback_pitch, delta)
	_landing_duck *= exp(-5.5 * delta)

	for i in 2:
		var pos := frame.rear if i == 0 else frame.front
		for voice: AudioStreamPlayer3D in _wheel_voices[i]:
			voice.global_position = pos
		var roll_level := smoothstep(0.4, 17.5, frame.roll[i])
		var pitch := (lerpf(0.62, 1.34, roll_level) + 0.065 * i) * playback_pitch
		var pressure := 0.56 + 0.35 * frame.load_ratio[i] + 0.15 * frame.roughness
		var rolling := roll_level * pressure * (1.0 - frame.locked[i]) * (1.0 - 0.35 * frame.water[i])
		var surface := frame.surface[i]
		var soil := rolling if surface == Surface.TRAIL else 0.0
		var stone := surface == Surface.ROCK
		var hard := stone or surface == Surface.HARD
		_mix(_dirt[i], 0.36 * soil * frame.dirt[i] + (0.21 * rolling if stone else 0.0), pitch, delta)
		_mix(_grass[i], 0.42 * soil * (1.0 - frame.dirt[i]), pitch, delta)
		_mix(_boards[i], 0.53 * rolling if surface == Surface.WOOD else 0.0, pitch, delta)
		_mix(_rubber[i], 0.39 * rolling if hard else 0.0, pitch, delta)
		_mix(_sand[i], 0.43 * rolling if surface == Surface.SAND else 0.0, pitch, delta)
		_mix(_spray[i], 0.43 * roll_level * frame.water[i], pitch, delta)
		var slip := maxf(frame.slip[i], smoothstep(0.2, 8.0, frame.spin[i]))
		var drag := frame.locked[i] * smoothstep(0.5, 9.0, frame.roll[i])
		var scrape := maxf(slip, drag) * pressure
		_mix(_scrub[i], 0.34 * scrape, pitch * (1.23 if hard else 1.0) * (1.0 - 0.22 * drag), delta)
		var brake := frame.brake if frame.brakes[i] < 0.0 else frame.brakes[i]
		var rub := brake * smoothstep(1.0, 13.0, frame.roll[i]) * (1.0 - frame.locked[i])
		_mix(_rotors[i], 0.13 * rub * rub, (0.68 + 0.08 * i + 0.28 * rub) * playback_pitch, delta)


const MOTOR_HEARD_AT := 1.1       # m: a rider's ears from the motor

## The motor or engine, on the ground and in the air (it spins with the wheel). A replay in slow motion
## turns it slower, as it does the hub.
func _mix_motor(frame: Frame, rate: float, cam: Camera3D) -> void:
	if not frame.motor:
		_quiet_motor()
		return
	if _motor and (_motor is EngineSynth) != frame.engine:       # (got on another bike)
		_motor.queue_free()
		_motor = null
	if _motor == null:
		_motor = EngineSynth.new() if frame.engine else MotorSynth.new()
		add_child(_motor)
	if _motor is EngineSynth:
		(_motor as EngineSynth).tone = [1.0, 0.56, 1.32][frame.exhaust]
	_motor.global_position = frame.crank
	# as loud from a chase camera as on the bike, like the hub
	var d := cam.global_position.distance_to(frame.crank) if cam else MOTOR_HEARD_AT
	_motor.unit_size = 5.0 * maxf(d, MOTOR_HEARD_AT) / MOTOR_HEARD_AT
	_motor.max_distance = maxf(32.0, d + 10.0)
	_motor.panning_strength = lerpf(1.0, 0.25, _onboard)
	_motor.set_state(frame.motor_rate * rate, frame.motor_load, volume * (0.70 if frame.exhaust == 1 else 1.0) * lerpf(1.0, 0.9, _onboard))


func play_events(frame: Frame, rate: float) -> void:
	if volume <= 0.0:
		return
	var playback_pitch := pow(rate, 0.4)
	for i in 2:
		if frame.hits[i] <= 0.0:
			continue
		var pos := frame.rear if i == 0 else frame.front
		var energy := smoothstep(1.3, 8.5, frame.hits[i])
		var tone := 0.92 + 0.08 * i + 0.04 * sin(frame.hits[i] * 5.7)
		match frame.surface[i]:
			Surface.WOOD: tone *= 1.16
			Surface.HARD, Surface.ROCK: tone *= 1.34
			Surface.SAND: tone *= 0.78
			_: tone *= lerpf(0.8, 1.0, frame.dirt[i])
		_play_hit(_hits[i], pos, 0.035 + 0.46 * energy, tone * playback_pitch)
		if energy > 0.1:
			_play_hit(_fork, pos, 0.33 * energy, playback_pitch * (1.12 if i else 0.9))
			if i == 0 and not frame.motor:
				_play_hit(_slap, pos, 0.14 * energy, playback_pitch)
	if frame.landing > 0.0:
		var strength := smoothstep(0.8, 9.0, frame.landing)
		_landing_duck = maxf(_landing_duck, lerpf(0.32, 1.0, strength))
		var contact := (frame.rear + frame.front) * 0.5
		var gain := lerpf(0.37, 1.04, strength)
		# Legacy clips have a single landing event. New clips carry both tyre strikes.
		if frame.cadence < 0.0:
			_play_hit(_touchdown, contact, gain, playback_pitch)
		else:
			_play_hit(_touchdown, contact, gain * 0.32, playback_pitch * 0.78)
		if frame.bottomed and frame.landing > 8.0:
			_play_hit(_bottom_out, contact, lerpf(0.16, 0.42, strength), playback_pitch)
	# (no bang when the crash starts: user 2026-12-20. CrashAudio's thuds and slides still play.)


## The rest of a crash: the body tumbling and sliding, the bike clattering (main.gd, as the ragdoll
## is made). It lives on the ragdoll, so it stops when the rider is reset.
func crash_audio(ragdoll: Ragdoll, of: RigidBody3D = null) -> void:
	if volume <= 0.0 or _crash_streams.is_empty():
		return
	var ca := CrashAudio.new()
	ragdoll.add_child(ca)
	ca.setup(ragdoll, of if of else bike, _crash_streams, volume)


func _source(stream: AudioStreamWAV) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.unit_size = 5.0
	player.max_distance = 32.0
	player.volume_db = QUIET
	add_child(player)
	_voices.append(player)
	return player


func _mix(player: Node, gain: float, pitch: float, delta: float) -> void:
	if gain <= 0.0 and not player.playing:
		return
	var target := linear_to_db(maxf(gain * volume, db_to_linear(QUIET)))
	if not player.playing:
		if target <= QUIET:
			return
		player.pitch_scale = pitch
		player.play()
	var response := 20.0 if target > player.volume_db else 16.0
	var blend := 1.0 - exp(-response * delta)
	player.volume_db = lerpf(player.volume_db, target, blend)
	player.pitch_scale = lerpf(player.pitch_scale, pitch, blend)
	if target <= QUIET and player.volume_db < QUIET + 1.0:
		player.stop()


func _play_hit(player: AudioStreamPlayer3D, pos: Vector3, gain: float, pitch: float) -> void:
	player.global_position = pos
	player.pitch_scale = pitch
	player.volume_db = linear_to_db(gain * volume)
	player.play()
