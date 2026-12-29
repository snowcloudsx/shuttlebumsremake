class_name Weather
extends Node3D
## Weather and time of day: sun / moon light, sky colours (weather_sky.gdshader), clouds,
## fog, rain and snow particles around the active camera, wind, and storm lightning.
## Settings come from the hud (keys w_*); Graphics.apply sets the view-distance fog first,
## then apply() layers the weather on top of it.

const PRESETS := ["Clear", "Partly cloudy", "Overcast", "Rain", "Storm", "Snow", "Foggy"]
## preset -> clouds, rain, snow, fog, wind, lightning
const PRESET_VALUES := [
	[0.08, 0.0, 0.0, 0.0, 0.15, false],
	[0.45, 0.0, 0.0, 0.05, 0.3, false],
	[0.95, 0.0, 0.0, 0.2, 0.35, false],
	[0.9, 0.7, 0.0, 0.25, 0.35, false],
	[1.0, 1.0, 0.0, 0.35, 0.85, true],
	[0.85, 0.0, 0.8, 0.3, 0.2, false],
	[0.6, 0.0, 0.0, 0.85, 0.05, false],
]
const SKY_COLOURS := ["Natural", "Deep blue", "Golden", "Pink", "Teal", "Violet", "Green"]
const SKY_TINTS := [Color(0, 0, 0), Color(0.10, 0.25, 0.85), Color(1.0, 0.62, 0.22),
	Color(1.0, 0.45, 0.65), Color(0.15, 0.75, 0.70), Color(0.50, 0.30, 0.90), Color(0.40, 0.90, 0.40)]

const DAY_TOP := Color(0.30, 0.48, 0.76)
const DAY_HORIZON := Color(0.86, 0.98, 0.99)
const DUSK_TOP := Color(0.22, 0.27, 0.52)
const DUSK_HORIZON := Color(1.0, 0.56, 0.30)
const NIGHT_TOP := Color(0.008, 0.012, 0.035)
const NIGHT_HORIZON := Color(0.035, 0.045, 0.085)
const STORM_GREY := Color(0.50, 0.53, 0.57)

## The ground: 0 = follows the weather (rain soaks it and it dries after, snow settles and melts),
## or held: dry, damp, soaked, snowy.
const GROUND := ["Follows the weather", "Dry", "Damp", "Soaked", "Snowy"]
const GROUND_HOLD := [Vector2(-1, -1), Vector2(0, 0), Vector2(0.45, 0), Vector2(1, 0), Vector2(0.2, 1)]   # wet, snow
## Snow on the ground (w_snow_lvl): 0 .. 1 holds it at that depth straight away, below 0 it follows
## the weather / the Ground setting.
const SNOW_AUTO := -0.05
## Changing weather: which presets each one drifts to (Clear .. Foggy, see PRESETS).
const NEXT := [[1, 1, 6], [0, 2, 2, 6], [1, 3, 3, 5], [2, 2, 4], [3], [2, 2], [0, 1]]


static func defaults() -> Dictionary:
	return {"w_preset": 0, "w_time": 14.0, "w_speed": 0.0, "w_clouds": 0.08, "w_rain": 0.0,
		"w_snow": 0.0, "w_fog": 0.0, "w_wind": 0.15, "w_sky": 0, "w_sky_amt": 0.6, "w_lightning": false,
		"w_ground": 0, "w_snow_lvl": SNOW_AUTO, "w_puddles": true, "w_settle": true, "w_mud": true, "w_grip": true, "w_changing": false}


## Trains: the leader's weather (TrainRun), applied over your own settings and never saved.
## Empty when you're not following anyone.
var train_wx := {}


## What a train leader sends: the sky as it is now (changing weather included), the time of day
## and how far the ground has got.
func snapshot() -> Dictionary:
	var d := {"w_time": snappedf(time, 0.01), "g_wet": snappedf(_wet, 0.001),
		"g_water": snappedf(_water, 0.001), "g_snow": snappedf(_snow_cover, 0.001)}
	for k in ["w_speed", "w_clouds", "w_rain", "w_snow", "w_fog", "w_wind", "w_sky", "w_sky_amt",
			"w_lightning", "w_ground"]:
		d[k] = _s[k]
	return d


## Follow a train leader's weather (settings: your own, which it goes over), or stop (wx empty).
## The ground only jumps to the leader's when it's drifted apart; otherwise both build up alike.
func follow(wx: Dictionary, settings: Dictionary) -> void:
	var was := train_wx
	train_wx = wx
	if wx.is_empty():
		if not was.is_empty():
			apply(settings)
		return
	var look_changed := was.is_empty()
	for k: String in wx:
		if k.begins_with("w_") and k != "w_time" and str(was.get(k)) != str(wx[k]):
			look_changed = true
	if look_changed:
		apply(settings)
	var t := float(wx.get("w_time", time))
	if absf(wrapf(t - time, -12.0, 12.0)) > 0.05:
		time = t
	for pair in [["g_wet", "_wet"], ["g_water", "_water"], ["g_snow", "_snow_cover"]]:
		var v := float(wx.get(pair[0], get(pair[1])))
		if absf(v - float(get(pair[1]))) > 0.03:
			set(pair[1], v)


## Current weather values (w_* keys), read-only for others (Ambience).
func state() -> Dictionary:
	return _s


static func use_preset(settings: Dictionary, index: int) -> void:
	var v: Array = PRESET_VALUES[index]
	settings["w_preset"] = index
	settings["w_clouds"] = v[0]
	settings["w_rain"] = v[1]
	settings["w_snow"] = v[2]
	settings["w_fog"] = v[3]
	settings["w_wind"] = v[4]
	settings["w_lightning"] = v[5]


var env: Environment
var sun: DirectionalLight3D
var time := 14.0
var _s := defaults()
var _sky_mat: ShaderMaterial
## Per-map look on top of the chosen weather: 0 = none (Green Hills), 1 = Ridgelands,
## 2 = Badlands (hard bright sun, pale haze, long views), 3 = Forest (warm low light, lake haze).
static var map_mood := 0
static var clear_air := false      # Virgin Ridges: the haze starts further out (the whole ridge system in view from the top)
var _fog_begin := 280.0
var _fog_end := 520.0
var _rain: GPUParticles3D
var _snow: GPUParticles3D
var _rain_pm: ParticleProcessMaterial
var _snow_pm: ParticleProcessMaterial
var _warmup := 3            # frames that draw a few drops so the shaders compile at load
var _sky_t := 0.0
var _sky_acc := 0.0
var _cam_last := Vector3.ZERO
var _cam_vel := Vector3.ZERO
var _flashlight: SpotLight3D
var _flash_level := 0.0
var covered := false        # the camera is under a roof (the house): no rain or snow in front of it
var afoot := false          # off the bike: its light stays off
## The house's own photographed sky (house.gd sets it while you're there, {} elsewhere):
## {"tex", "u", "v", "lum"} like Graphics.REAL_SKIES. Shown in daylight whatever the graphics style.
var house_sky := {}
var _house_air := false
const HOUSE_HAZE := Color("#9fa47a")    # the photo's valley floor in the haze (Alps Field)
## 0 = automatic (on when it gets dark), 1 = always on, 2 = off. L cycles it.
var flashlight_mode := 0
var darkness := 0.0
var _cloud_offset := Vector2.ZERO
var air_velocity := Vector3.ZERO
var _wind_dir := Vector2(0.8, 0.6).normalized()
var _gust := 0.0
var _flash := 0.0
var _next_strike := 6.0
var _strike_step := 0
# the ground (WeatherGround): built up over time while ground follows the weather
var _wet := 0.0
var _snow_cover := 0.0
var _water := 0.0                 # how far the puddles have filled (0 .. 1)
# changing weather: a blend from one preset's values to the next
const DRIFT_KEYS := ["w_clouds", "w_rain", "w_snow", "w_fog", "w_wind"]
var _drift_t := 240.0
var _drift_k := 1.0
var _drift_from := {}
var _drift_to := {}
var _drift_lightning := false


func setup(environment: Environment, light: DirectionalLight3D) -> void:
	env = environment
	sun = light
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = preload("res://scripts/weather_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_rain = _make_particles(true)
	_snow = _make_particles(false)
	_rain_pm = _rain.process_material
	_snow_pm = _snow.process_material
	_update(0.0)


## Real life: a photographed sky in daylight. Weights for each by cloud, rain and time; the two
## strongest are blended; brightness matched to the sky the time of day and weather call for
## (so dusk and storms still darken it). Night stays the drawn sky (stars, moon).
func _photo_sky(elev: float, dusk: float, clouds: float, rain: float, gloom: float, top: Color, horizon: Color) -> void:
	var amt := smoothstep(-6.0, 2.0, elev) if Graphics.real_life or not house_sky.is_empty() else 0.0
	_sky_mat.set_shader_parameter("hdri_amt", amt)
	if amt <= 0.0:
		return
	if not house_sky.is_empty():
		var hs: Dictionary = house_sky
		var hwant := top.srgb_to_linear().lerp(horizon.srgb_to_linear(), 0.55).get_luminance()
		var hinfo := Vector4(float(hs.u), float(hs.v), clampf(hwant / maxf(float(hs.lum), 0.01), 0.5, 2.5), float(hs.lum))
		_sky_mat.set_shader_parameter("hdri_a", hs.tex)
		_sky_mat.set_shader_parameter("hdri_b", hs.tex)
		_sky_mat.set_shader_parameter("hdri_info_a", hinfo)
		_sky_mat.set_shader_parameter("hdri_info_b", hinfo)
		_sky_mat.set_shader_parameter("hdri_mix", 0.0)
		return
	var over := smoothstep(0.5, 0.85, maxf(clouds, maxf(rain * 1.3, gloom)))
	var partly := smoothstep(0.12, 0.45, clouds) * (1.0 - over)
	var clear := 1.0 - over - partly
	var w := [clear * (1.0 - dusk), partly * (1.0 - dusk), over, (clear + partly) * dusk]
	var order := [0, 1, 2, 3]
	order.sort_custom(func(a: int, b: int) -> bool: return w[a] > w[b])
	var ia: int = order[0]
	var ib: int = order[1]
	var skies := Graphics.real_skies()
	# (the drawn sky's colours are sRGB; the photos are linear light)
	var want := top.srgb_to_linear().lerp(horizon.srgb_to_linear(), 0.55).get_luminance()
	var info := func(i: int) -> Vector4:
		var k: Dictionary = Graphics.REAL_SKIES[i]
		var gain := want / maxf(float(k.lum), 0.01)
		return Vector4(float(k.u), float(k.v), gain, float(k.lum))
	_sky_mat.set_shader_parameter("hdri_a", skies[ia])
	_sky_mat.set_shader_parameter("hdri_b", skies[ib])
	_sky_mat.set_shader_parameter("hdri_info_a", info.call(ia))
	_sky_mat.set_shader_parameter("hdri_info_b", info.call(ib))
	_sky_mat.set_shader_parameter("hdri_mix", float(w[ib]) / maxf(float(w[ia]) + float(w[ib]), 0.001))


## Real life: the air between you and the hills.
##  - the shade is lit by the sky (blue from above, darker under overhangs), not one flat colour
##  - haze builds slowly with distance and takes the colour of the sky behind it (aerial
##    perspective): far hills go pale and blue, toward the sun they glow
##  - mist lies in the low ground below you: thick on early mornings, after rain and in fog
func _real_air(day: float, fog: float, rain: float, gloom: float, hour: float) -> void:
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	# Ultra's bounce light must see the sky too, or slopes facing away from a low sun go black
	if not env.sdfgi_read_sky_light:          # (only on change: setting it restarts the GI)
		env.sdfgi_read_sky_light = true
	env.ambient_light_energy = lerpf(0.35, 1.0, day) * lerpf(1.0, 1.25, gloom) + _flash * 1.5
	if Graphics.ultra:
		env.ambient_light_energy *= Graphics.ULTRA_AMBIENT
	env.fog_aerial_perspective = 0.85
	env.fog_depth_begin = lerpf(8.0, 3.0, fog)
	env.fog_depth_curve = lerpf(2.1, 1.2, fog)            # thin nearby, thickening toward the hills
	var morning := smoothstep(4.5, 6.5, hour) * (1.0 - smoothstep(8.0, 10.5, hour))
	var evening := smoothstep(18.5, 20.5, hour) * 0.5
	var mist := clampf(morning * 0.8 + evening + fog * 0.6 + rain * 0.35 + gloom * 0.15, 0.0, 1.0)
	var cam := get_viewport().get_camera_3d()
	env.fog_height = (cam.global_position.y if cam else 0.0) - lerpf(14.0, 4.0, mist)
	env.fog_height_density = 0.06 * mist
	if Terrain.career_map != "":
		# the story's map is small, with a deep bowl and hollows beside the trails: mist under the
		# camera filled them white. Its mist lies on the low ground instead, a few metres deep,
		# only when it's misty (mornings, fog), and never thick enough to hide the bottom
		env.fog_height = Terrain.career_floor + lerpf(0.5, 3.5, mist)
		env.fog_height_density = 0.05 * smoothstep(0.25, 1.0, mist)


## Bike-mounted lamp for night riding (a child of the bike, so it follows every move).
func attach_flashlight(bike: Node3D) -> void:
	_flashlight = SpotLight3D.new()
	_flashlight.name = "Flashlight"
	_flashlight.position = Vector3(0, 0.62, -0.36)
	_flashlight.rotation_degrees = Vector3(-9.0, 0, 0)
	_flashlight.spot_range = 48.0
	_flashlight.spot_angle = 31.0
	_flashlight.spot_angle_attenuation = 0.8
	_flashlight.spot_attenuation = 0.6
	_flashlight.light_color = Color(1.0, 0.96, 0.88)
	_flashlight.light_energy = 0.0
	_flashlight.light_specular = 0.3
	_flashlight.shadow_enabled = false     # a shadowed spot costs a lot on web; not worth it
	_flashlight.visible = false
	bike.add_child(_flashlight)


## The Workshop hides the bike (and uses L3 itself): no flashlight toggling there.
func _in_workshop() -> bool:
	var b := _flashlight.get_parent() as Node3D if _flashlight else null
	return b != null and not b.visible


func _unhandled_input(event: InputEvent) -> void:
	# "flashlight" (L / L3 unless changed in Settings > Controls); not in the Workshop, which uses L3
	if InputMap.has_action("flashlight") and event.is_action_pressed("flashlight") and not event.is_echo() \
			and not _in_workshop():
		flashlight_mode = (flashlight_mode + 1) % 3
		get_viewport().set_input_as_handled()


## Call after Graphics.apply (it resets the view-distance fog this layers on).
var _set_time := -1.0          # the time of day last set (settings or a train leader)


func apply(settings: Dictionary) -> void:
	var src := settings
	if not train_wx.is_empty():
		# in a train: the leader's sky, time and ground hold over yours (your toggles stay yours)
		src = settings.duplicate()
		for k: String in train_wx:
			if k.begins_with("w_"):
				src[k] = train_wx[k]
		src["w_snow_lvl"] = SNOW_AUTO    # (its depth comes with the leader's ground: g_snow)
		src["w_changing"] = false        # the leader's weather does the changing
	for k: String in _s:
		_s[k] = src.get(k, _s[k])
	# the clock jumps only when the time of day itself was changed (a running day cycle keeps going
	# while you change anything else)
	if float(_s["w_time"]) != _set_time:
		_set_time = float(_s["w_time"])
		time = _set_time
	WeatherGround.affects_riding = bool(_s["w_grip"])
	WeatherFx.mud_enabled = bool(_s["w_mud"])
	_drift_k = 1.0
	_drift_t = randf_range(150.0, 300.0)
	_fog_begin = env.fog_depth_begin
	_fog_end = env.fog_depth_end
	# density changes only scale amount_ratio over a buffer allocated once: no restart or
	# reallocation (and so no hitch) when the rain or snow amount changes
	if _warmup <= 0:
		_set_precip(_rain, float(_s["w_rain"]))
		_set_precip(_snow, float(_s["w_snow"]))
	_sky_t = 0.0
	_update(0.0)


func _set_precip(p: GPUParticles3D, amount: float) -> void:
	var on := amount > 0.01
	p.amount_ratio = clampf(amount, 0.0, 1.0)
	if p.emitting != on:
		p.emitting = on
	p.visible = on


func _process(delta: float) -> void:
	if env == null:
		return
	time = fposmod(time + delta * float(_s["w_speed"]) / 3600.0, 24.0)
	if _warmup > 0:
		_warmup -= 1
		if _warmup == 0:
			_set_precip(_rain, float(_s["w_rain"]))
			_set_precip(_snow, float(_s["w_snow"]))
	# sky, light and fog change slowly: refresh them at 20 Hz (every frame only while a
	# lightning flash is fading); precipitation follows the camera every frame
	_sky_t -= delta
	_sky_acc += delta
	if bool(_s["w_changing"]):
		_drift(delta)
	if _sky_t <= 0.0 or _flash > 0.0:
		_update(_sky_acc)
		_sky_acc = 0.0
		_sky_t = 0.05
	_follow_camera()


func _update(delta: float) -> void:
	var clouds := float(_s["w_clouds"])
	var rain := float(_s["w_rain"])
	var snow := float(_s["w_snow"])
	var wind := float(_s["w_wind"])
	var fog := maxf(float(_s["w_fog"]), maxf(rain * 0.3, snow * 0.4))
	var gloom := clampf(clouds * 0.55 + rain * 0.3 + snow * 0.15, 0.0, 0.85)

	# --- sun and moon from the clock
	var a := (time - 6.0) / 12.0 * PI
	var clay := map_mood == 2                 # Badlands: a low side sun that models the clay
	var elev := 62.0 * sin(a)
	if clay:                                  # (up quickly in the morning, or the trail lies in its own shade)
		elev = 35.0 * signf(sin(a)) * pow(absf(sin(a)), 0.55)
	var az := (time - 12.0) / 6.0 * 80.0 + (185.0 if map_mood == 3 else 20.0)     # Forest: from behind as you ride the jump line
	if clay:                                  # from the left and a little behind as you ride the spur, at any hour
		az = (time - 12.0) / 6.0 * 15.0 + 50.0
	var day := smoothstep(-6.0, 8.0, elev)
	var dusk := (1.0 - smoothstep(2.0, 22.0, absf(elev))) * smoothstep(-8.0, 0.0, elev)
	var is_moon := elev < -2.0
	sun.rotation_degrees = Vector3(-maxf(-elev if is_moon else elev, 3.0), az + (180.0 if is_moon else 0.0), 0.0)
	var warm := Color(1.0, 0.58, 0.32).lerp(Color(1.0, 0.97, 0.92), smoothstep(2.0, 25.0, elev))
	var sun_energy := 0.85 * smoothstep(-2.0, 8.0, elev) * (1.0 - gloom * 0.8)
	var moon_energy := 0.12 * (1.0 - smoothstep(-8.0, -2.0, elev)) * (1.0 - gloom * 0.7)
	sun.light_color = Color(0.62, 0.72, 1.0) if is_moon else warm
	sun.light_energy = moon_energy if is_moon else sun_energy

	# --- sky colours: night -> dusk -> day, then weather greys, then the chosen tint
	var top := NIGHT_TOP.lerp(DAY_TOP, day)
	var horizon := NIGHT_HORIZON.lerp(DAY_HORIZON, day)
	top = top.lerp(DUSK_TOP, dusk * 0.6)
	horizon = horizon.lerp(DUSK_HORIZON, dusk * 0.85)
	var grey := STORM_GREY * lerpf(0.06, 1.0, day) * (1.0 - rain * 0.35)
	top = top.lerp(grey, gloom)
	horizon = horizon.lerp(grey.lightened(0.12), gloom * 0.9)
	var tint_i := clampi(int(_s["w_sky"]), 0, SKY_TINTS.size() - 1)
	if tint_i > 0:
		var t: Color = SKY_TINTS[tint_i]
		var amt := float(_s["w_sky_amt"]) * (1.0 - gloom * 0.6)
		top = top.lerp(t * lerpf(0.35, 0.8, day), amt * 0.8)
		horizon = horizon.lerp(t.lightened(0.35) * lerpf(0.4, 1.0, day), amt * 0.6)
	if map_mood == 1:
		# Ridgelands: a dark slate sky over sunlit hills, warm low light, blue haze on the distance
		top = top.lerp(Color(0.15, 0.17, 0.28), 0.9 * day)
		horizon = horizon.lerp(Color(0.58, 0.63, 0.72), 0.7 * day)
		warm = warm.lerp(Color(1.0, 0.84, 0.6), 0.55 * day)
		sun.light_color = warm if not is_moon else sun.light_color
		sun.light_energy *= 1.15
	elif map_mood == 2:
		# desert air (user's desert clip, 2026-12-20): a deep blue overhead, pale only right at the
		# horizon (it was a washed-out pale blue with a white band)
		top = top.lerp(Color(0.16, 0.36, 0.74), 0.9 * day)
		horizon = horizon.lerp(Color(0.70, 0.78, 0.88), 0.8 * day)
		warm = warm.lerp(Color(1.0, 0.90, 0.76), 0.6 * day)
		sun.light_color = warm if not is_moon else sun.light_color
		sun.light_energy *= 1.5
	elif map_mood == 3:
		top = top.lerp(Color(0.28, 0.37, 0.56), 0.7 * day)
		horizon = horizon.lerp(Color(0.96, 0.78, 0.58), 0.6 * day)
		warm = warm.lerp(Color(1.0, 0.74, 0.48), 0.6 * day)
		sun.light_color = warm if not is_moon else sun.light_color
		sun.light_energy *= 1.1
	if Graphics.real_life:
		# real air: a clear sky is deep blue overhead and pale near the horizon, whatever the
		# map's mood (the mood keeps its sun colour); and a real sun is much brighter than the sky
		var clear := day * (1.0 - gloom)
		top = top.lerp(Color(0.13, 0.30, 0.68) * lerpf(0.05, 1.0, day), 0.75 * clear)
		horizon = horizon.lerp(Color(0.70, 0.80, 0.92) * lerpf(0.06, 1.0, day), 0.5 * clear)
		if not is_moon:
			# ... and behind a thick cloud deck there's hardly any direct sun: soft light, faint shadows
			sun.light_energy *= 1.45 * lerpf(1.0, 0.2, smoothstep(0.45, 0.9, maxf(clouds, rain)))
	var fog_col := horizon.lerp(grey, 0.3 * fog)

	# --- wind: slow gusts; clouds drift with it
	_gust = lerpf(_gust, randf_range(0.6, 1.4), 1.0 - exp(-0.5 * delta))
	var w := wind * _gust
	air_velocity = Vector3(_wind_dir.x, 0.0, _wind_dir.y) * w * 7.0
	_cloud_offset += _wind_dir * (0.004 + w * 0.03) * delta

	# --- lightning
	_flash = maxf(0.0, _flash - delta * 9.0)
	if bool(_s["w_lightning"]) and rain > 0.3 and delta > 0.0:
		_next_strike -= delta
		if _next_strike <= 0.0:
			_flash = 1.0
			_strike_step += 1
			# a strike is a double flash, then a long wait
			_next_strike = 0.12 if _strike_step % 2 == 1 else randf_range(5.0, 16.0)

	_sky_mat.set_shader_parameter("top_color", top)
	_sky_mat.set_shader_parameter("horizon_color", horizon)
	_sky_mat.set_shader_parameter("ground_color", fog_col)
	_sky_mat.set_shader_parameter("sun_color", Color(0.75, 0.82, 1.0) * 0.25 if is_moon else warm)
	_sky_mat.set_shader_parameter("sun_size", 0.028 if is_moon else 0.035)
	_sky_mat.set_shader_parameter("sun_visible", 0.6 if is_moon else smoothstep(-3.0, 1.0, elev))
	_sky_mat.set_shader_parameter("cloud_cover", clouds)
	var cloud_light := Color(1.0, 1.0, 1.0).lerp(warm, dusk * 0.7) * lerpf(0.07, 1.0, day) * (1.0 - rain * 0.45)
	_sky_mat.set_shader_parameter("cloud_lit", cloud_light)
	_sky_mat.set_shader_parameter("cloud_dark", cloud_light * Color(0.55, 0.58, 0.64))
	_sky_mat.set_shader_parameter("cloud_offset", _cloud_offset)
	_sky_mat.set_shader_parameter("stars", 1.0 - smoothstep(-10.0, -2.0, elev))
	_sky_mat.set_shader_parameter("haze", fog)
	_sky_mat.set_shader_parameter("flash", _flash * 0.5)
	_sky_mat.set_shader_parameter("real", 1.0 if Graphics.real_life else 0.0)
	_photo_sky(elev, dusk, clouds, rain, gloom, top, horizon)

	# --- ambient and fog
	env.ambient_light_color = top.lerp(horizon, 0.6)
	env.ambient_light_energy = lerpf(0.55, 0.24, day) + _flash * 1.5   # day2video3 #23: darker sun shadows on bright dirt
	if Graphics.ultra:
		env.ambient_light_energy *= Graphics.ULTRA_AMBIENT
	# what chrome on a bike mirrors below the sky
	var on_flat := maxf(sun.global_basis.z.y, 0.0) * sun.light_energy
	BikeParts.daylight(sun.light_color * on_flat, env.ambient_light_color * maxf(env.ambient_light_energy, 0.12))
	# Ultra: screen-space reflections on the wet ground and puddles (off when it's dry: no cost)
	env.ssr_enabled = Graphics.ultra and WeatherGround.wet > 0.05
	env.fog_light_color = fog_col
	if Graphics.ultra and env.volumetric_fog_enabled:
		# Ultra's haze takes the sky's colour; thicker in fog and rain, thinner at night (no sun to light it)
		env.volumetric_fog_albedo = fog_col
		env.volumetric_fog_density = Graphics.ULTRA_HAZE * (1.0 + fog * 6.0 + rain * 1.5) * lerpf(0.5, 1.0, day) \
			* (0.45 if Graphics.real_life else 1.0)    # Real life has its own distance haze
	env.fog_depth_begin = lerpf(_fog_begin, 3.0, fog)
	env.fog_depth_end = lerpf(_fog_end, 70.0, pow(fog, 0.6))
	env.fog_sky_affect = fog * 0.5
	if Graphics.real_life:
		_real_air(day, fog, rain, gloom, time)
	elif env.ambient_light_source != Environment.AMBIENT_SOURCE_COLOR:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.fog_aerial_perspective = 0.0
		env.fog_height_density = 0.0
		env.fog_depth_begin = _fog_begin
		env.fog_depth_curve = 1.6
	if not house_sky.is_empty():
		# at the house: the meadow fades with distance into the hazy green of the photo's own valley
		# floor, so the swell meets the photographed valley without a seam (scaled with the light,
		# so it still darkens at dusk)
		_house_air = true
		env.fog_aerial_perspective = 0.0
		env.fog_light_color = HOUSE_HAZE * clampf(lerpf(0.25, 1.0, day), 0.0, 1.0)
		env.fog_depth_begin = 20.0
		env.fog_depth_end = 190.0
		env.fog_depth_curve = 1.5
	elif _house_air:
		_house_air = false
		if not Graphics.real_life:
			env.fog_aerial_perspective = 0.0
			env.fog_depth_curve = 1.6
		env.fog_depth_begin = _fog_begin
		env.fog_depth_end = _fog_end
	if map_mood == 2:
		# (the web renderer's shade is far darker for the same light: it would go pure black; the
		# Mobile renderer lights like Forward+, and laptops now get it: they had the web's flat shade)
		var shade := 0.75 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 0.22
		shade = lerpf(0.9, shade, smoothstep(8.0, 28.0, elev))       # (softer under a low sun: the shade is long then)
		env.ambient_light_energy *= lerpf(1.0, shade, day * (1.0 - gloom))      # hard desert shadows
	if map_mood == 1:
		env.fog_depth_begin = minf(env.fog_depth_begin, 70.0)
		env.fog_depth_end = minf(env.fog_depth_end, 620.0)
	elif map_mood >= 2:
		# long views: the haze starts early and thickens slowly out to the view distance, so
		# the vista ring fades into it instead of stopping at a line
		env.fog_depth_begin = minf(env.fog_depth_begin, _fog_end * ((0.72 if clear_air else 0.55) if map_mood == 2 else 0.4))    # (Badlands: dry air, clear further out)

	_ground(delta, rain, snow, day)

	# --- precipitation drift with the wind
	var slant := Vector3(_wind_dir.x, 0.0, _wind_dir.y) * w
	_rain_pm.direction = (Vector3.DOWN + slant * 0.45).normalized()
	_rain_pm.gravity = Vector3(slant.x * 4.0, -4.0, slant.z * 4.0)
	_snow_pm.direction = (Vector3.DOWN + slant * 1.2).normalized()
	_snow_pm.gravity = Vector3(slant.x * 2.5, -0.4, slant.z * 2.5)

	# --- flashlight: on in the dark (night, or a black storm sky)
	darkness = clampf(maxf(1.0 - smoothstep(-4.0, 6.0, elev), gloom * 0.9 * (1.0 - day * 0.6)), 0.0, 1.0)
	if _flashlight:
		var want := 0.0
		match flashlight_mode:
			0: want = smoothstep(0.45, 0.75, darkness)
			1: want = 1.0
		if afoot:
			want = 0.0
		_flash_level = move_toward(_flash_level, want, maxf(delta, 0.05) * 2.5)
		_flashlight.light_energy = _flash_level * 5.0
		_flashlight.visible = _flash_level > 0.01


## Rain soaks the ground over a minute or so and it dries over a few after; snow settles over
## a minute and a half and melts slowly (into wet ground); the Ground setting can hold any state.
func _ground(delta: float, rain: float, snow: float, day: float) -> void:
	var hold: Vector2 = GROUND_HOLD[clampi(int(_s["w_ground"]), 0, GROUND_HOLD.size() - 1)]
	if hold.x >= 0.0:
		_wet = hold.x
		_water = smoothstep(0.35, 1.0, hold.x)
		_snow_cover = hold.y
	elif delta > 0.0:
		# Every map starts dry and bare; it all builds up while you ride.
		# Rain soaks the dirt first (about eight minutes). Only once the
		# ground can't take more does water stand: the puddles fill from their deepest spots
		# outward, full after about half an hour of the Rain preset (sooner in a storm), and after the rain they shrink back slower than they came.
		if rain > 0.05:
			_wet = minf(_wet + delta * rain / 336.0, 1.0)
			if _wet > 0.7:
				_water = minf(_water + delta * rain * smoothstep(0.7, 1.0, _wet) / 900.0, 1.0)
		else:
			var sun := lerpf(1.0, 2.5, day)
			_water = maxf(_water - delta * sun / 480.0, 0.0)
			if _water <= 0.0:
				_wet = maxf(_wet - delta * sun / 600.0, 0.0)
		# Snow: a dusting that whitens the ground over the first minute or so, then a layer that
		# deepens over a few more (WeatherGround.cover() and depth()). Puddles freeze over and
		# vanish under it. With no snow falling it melts slowly, faster in rain, into wet ground.
		if snow > 0.05:
			_snow_cover = minf(_snow_cover + delta * snow / 1440.0, 1.0)
			_water = maxf(_water - delta / 120.0, 0.0)
		elif _snow_cover > 0.0:
			var melt := delta * (lerpf(1.0, 2.0, day) / 600.0 + rain / 120.0)
			_wet = minf(_wet + melt * 0.8, 1.0)
			_snow_cover = maxf(_snow_cover - melt, 0.0)
	var level := float(_s["w_snow_lvl"])
	if level >= 0.0:
		_snow_cover = minf(level, 1.0)
	var settle := bool(_s["w_settle"]) or level >= 0.0
	WeatherGround.wet = _wet
	WeatherGround.snow = _snow_cover if settle else 0.0
	WeatherGround.snow_fall = snow if settle else 0.0
	WeatherGround.puddles = _water * (1.0 - WeatherGround.cover()) if bool(_s["w_puddles"]) else 0.0
	WeatherGround.rain = rain
	WeatherGround.push()


## Changing weather: every few minutes the sky drifts over a minute and a half to a nearby
## preset (clear clouds over, rain sets in and eases off, the odd fog or snow). The Weather
## settings stay as you set them; this moves what you see.
func _drift(delta: float) -> void:
	if _drift_k < 1.0:
		_drift_k = minf(_drift_k + delta / 90.0, 1.0)
		var k := smoothstep(0.0, 1.0, _drift_k)
		for key: String in DRIFT_KEYS:
			_s[key] = lerpf(float(_drift_from[key]), float(_drift_to[key]), k)
		_s["w_lightning"] = _drift_lightning and _drift_k > 0.5
		_set_precip(_rain, float(_s["w_rain"]))
		_set_precip(_snow, float(_s["w_snow"]))
		return
	_drift_t -= delta
	if _drift_t > 0.0:
		return
	_drift_t = randf_range(180.0, 420.0)
	var here := _nearest_preset()
	var options: Array = NEXT[here]
	var next: int = options[randi() % options.size()]
	var v: Array = PRESET_VALUES[next]
	_drift_from = {}
	for key: String in DRIFT_KEYS:
		_drift_from[key] = float(_s[key])
	_drift_to = {"w_clouds": v[0], "w_rain": v[1], "w_snow": v[2], "w_fog": v[3], "w_wind": v[4]}
	_drift_lightning = v[5]
	_drift_k = 0.0


func _nearest_preset() -> int:
	var best := 0
	var best_d := INF
	for i in PRESET_VALUES.size():
		var v: Array = PRESET_VALUES[i]
		var d := 0.0
		for j in DRIFT_KEYS.size():
			d += absf(float(v[j]) - float(_s[DRIFT_KEYS[j]]))
		if d < best_d:
			best_d = d
			best = i
	return best


## What the weather is doing right now (with Changing weather on it moves away from the settings).
func now_name() -> String:
	return PRESETS[_nearest_preset()]


func _follow_camera() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	# lead the emitters by the camera's own motion so drops are spawned where it is going
	var dt := maxf(get_process_delta_time(), 0.001)
	var vel := (cam.global_position - _cam_last) / dt
	_cam_last = cam.global_position
	if vel.length() > 60.0:      # a teleport / reset, not motion
		vel = Vector3.ZERO
	_cam_vel = _cam_vel.lerp(vel, 0.1)
	var ahead := -cam.global_basis.z
	ahead.y = 0.0
	var at := cam.global_position + ahead * 4.0
	_rain.visible = not covered
	_snow.visible = not covered
	_rain.global_position = at + _cam_vel * 1.0 + Vector3.UP * 14.0
	_snow.global_position = at + _cam_vel * 1.6 + Vector3.UP * 3.0


func _make_particles(rain: bool) -> GPUParticles3D:
	# GPU particles: simulated on the GPU, so heavy rain costs no CPU time per drop. The
	# buffer is sized once from the platform; amount_ratio picks how many are live.
	var web := OS.has_feature("web")
	var p := GPUParticles3D.new()
	p.local_coords = false
	p.amount = (1400 if web else 3000) if rain else (900 if web else 2000)
	p.amount_ratio = 0.003       # a few drops for the warm-up frames
	p.emitting = true
	p.lifetime = 1.6 if rain else 4.0
	p.preprocess = p.lifetime
	p.visibility_aabb = AABB(Vector3(-30, -40, -30), Vector3(60, 60, 60))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	# snow falls slowly, so it fills the whole column around the camera instead of only
	# starting high up (a fast camera would outrun flakes that start 12 m above it)
	pm.emission_box_extents = Vector3(22.0, 1.0, 22.0) if rain else Vector3(18.0, 6.0, 18.0)
	pm.direction = Vector3.DOWN
	pm.spread = 6.0 if rain else 25.0
	pm.initial_velocity_min = 11.0 if rain else 0.8
	pm.initial_velocity_max = 14.0 if rain else 1.6
	pm.gravity = Vector3(0, -4.0 if rain else -0.4, 0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.disable_receive_shadows = true
	mat.render_priority = Material.RENDER_PRIORITY_MAX     # after the helmet cam's fisheye (head_cam.gd)
	var q := QuadMesh.new()
	if rain:
		q.size = Vector2(0.018, 0.5)
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		mat.albedo_color = Color(0.78, 0.84, 0.92, 0.38)
	else:
		q.size = Vector2(0.09, 0.09)
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.albedo_color = Color(1, 1, 1, 0.92)
		mat.albedo_texture = Ambience.soft_dot()      # round flakes, not white squares
		pm.scale_min = 0.6
		pm.scale_max = 1.4
		pm.angular_velocity_min = -90.0
		pm.angular_velocity_max = 90.0
		var fade := Gradient.new()
		fade.set_color(0, Color(1, 1, 1, 0))
		fade.set_color(1, Color(1, 1, 1, 0))
		fade.add_point(0.15, Color(1, 1, 1, 1))
		fade.add_point(0.85, Color(1, 1, 1, 1))
		var ramp := GradientTexture1D.new()
		ramp.gradient = fade
		pm.color_ramp = ramp
		mat.vertex_color_use_as_albedo = true
		var dot := Gradient.new()
		dot.set_color(0, Color(1, 1, 1, 1))
		dot.set_color(1, Color(1, 1, 1, 0))
		var soft := GradientTexture2D.new()
		soft.gradient = dot
		soft.fill = GradientTexture2D.FILL_RADIAL
		soft.fill_from = Vector2(0.5, 0.5)
		soft.fill_to = Vector2(0.5, 0.0)
		soft.width = 32
		soft.height = 32
		mat.albedo_texture = soft
	q.material = mat
	p.draw_pass_1 = q
	p.process_material = pm
	add_child(p)
	return p
