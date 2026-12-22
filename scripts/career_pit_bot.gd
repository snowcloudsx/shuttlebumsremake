class_name CareerPitBot
extends Node
## Test tool: rolls down the Pit's line with no pedalling and says how each jump went:
## `-- --pit --pit-check <dir> [--lip wet|dry] [--push m/s] [--rides n] [--shots]`.

var main: Node
var _l: GDScript = CareerPit           # which line (`--unit9`: Unit Nine)
var _pedal := 0.0                     # `--pedal k`: throttle while the back wheel's down
var _dir := "user://"
var _t := 0.0
var _ride := 0
var _rides := 3
var _shots := {}
var _lip := "dry"
var _push := 0.0
var _lat := 0.0
var _passed := {}
var _crash_t := 0.0


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	_dir = a[a.find("--pit-check") + 1]
	if a.has("--unit9"):
		_l = CareerUnit9
	if a.has("--pedal"):
		_pedal = float(a[a.find("--pedal") + 1])
	if a.has("--lip"):
		_lip = a[a.find("--lip") + 1]
	if a.has("--push"):
		_push = float(a[a.find("--push") + 1])
	if a.has("--lat"):
		_lat = float(a[a.find("--lat") + 1])
	if a.has("--rides"):
		_rides = int(a[a.find("--rides") + 1])
	if a.has("--beta"):                    # Body movement (beta) on
		main.hud.settings["body_beta"] = true
		main._apply_settings()
	main.career_world.event.connect(func(what: String, d: Dictionary) -> void:
		print("PITBOT   %.2fs %s %s  s=%.1f kmh=%.1f pitch=%.0f" % [_t, what, d,
			_l.s_of(main.bike.global_position), main.bike.speed * 3.6, _pitch()]))
	for j: Dictionary in _l.layout()["jumps"]:
		print("PITBOT layout %s lip %.1f knuckle %.1f sweet %.1f end %.1f y %.1f" % [j["id"], j["lip"],
			j["knuckle"], j["sweet"], j["end"], j["y"]])
	print("PITBOT layout end %.1f top %.1f" % [_l.layout()["end"], _l.layout()["top"]])
	_start()


func _line_x() -> float:
	return CareerUnit9.X if _l == CareerUnit9 else CareerPit.X


func _pitch() -> float:
	return rad_to_deg(asin(clampf(-main.bike.global_basis.z.y, -1.0, 1.0)))


func _start() -> void:
	_t = 0.0
	_crash_t = 0.0
	_passed = {}
	main.terrain.editor_data["home"] = _l.home()
	main.reset_bike()
	main.bike.global_position.x += _lat          # `--lat m`: that far off the middle
	main.career_world.apply({"lip": _lip, "wheel": 0.0, "rope": false})
	main.bike.linear_velocity = -main.bike.global_basis.z * (1.6 + _push)


func _physics_process(delta: float) -> void:
	var b: Bike = main.bike
	_t += delta
	if b.grounded[0] and _pedal > 0.0:
		Input.action_press("throttle", _pedal)
	else:
		Input.action_release("throttle")
	var s: float = _l.s_of(b.global_position)
	for j: Dictionary in _l.layout()["jumps"]:
		for mark: Array in [["22m before", float(j["lip"]) - 22.0], ["lip", float(j["lip"])]]:
			var key: String = str(j["id"]) + str(mark[0])
			if s >= float(mark[1]) and not _passed.has(key):
				_passed[key] = true
				print("PITBOT   %.2fs %s %s kmh=%.1f lat=%.2f" % [_t, j["id"], mark[0], b.speed * 3.6,
					b.global_position.x - _line_x()])
	# how the bike really leaves each lip (_l.LINE's takeoffs): TAKEOFF_T into the air
	if b.since_ground >= TutorialCourse.TAKEOFF_T and b.since_ground < 0.3 and not b.is_crashed:
		for j: Dictionary in _l.layout()["jumps"]:
			var key: String = str(j["id"]) + "off"
			if s > float(j["lip"]) and s < float(j["lip"]) + 3.0 and not _passed.has(key):
				_passed[key] = true
				var v := b.linear_velocity
				print("PITBOT   takeoff %s [%.1f, %.1f, %.2f, %.2f]" % [j["id"], v.length() * 3.6,
					rad_to_deg(atan2(v.y, Vector2(v.x, v.z).length())), s - float(j["lip"]),
					b.global_position.y - Terrain.career_floor - float(j["y"]) - (CareerUnit9.END_Y if _l == CareerUnit9 else 0.0)])
	if OS.get_cmdline_user_args().has("--shots"):
		_watch_shots(s)
	if b.is_crashed:
		_crash_t += delta
	if _t > 40.0 or _crash_t > 1.5 or s > float(_l.layout()["end"]) + 8.0:
		_ride += 1
		print("PITBOT ride %d: %s at s=%.1f, %.1fs, wheel %.2f" % [_ride, "CRASHED" if b.is_crashed else "down",
			s, _t, main.career_world.state["wheel"]])
		if _ride >= _rides:
			print("PITBOT DONE")
			set_physics_process(false)
			get_tree().quit()
		else:
			_start()


func _watch_shots(s: float) -> void:
	var jl: Array = _l.layout()["jumps"]
	var marks := {"1_start": _l.START_S + 1.0, "2_rollin": 22.0, "3_kicker": float(jl[0]["lip"]) - 7.0,
		"4_table": float(jl[1]["lip"]) - 9.0, "5_wetlip": float(jl[2]["lip"]) - 7.0, "5b_wetlip": float(jl[2]["foot"]) - 0.5,
		"6_air": float(jl[2]["lip"]) + 5.0, "7_floor": float(_l.layout()["end"]) + 5.0}
	for k: String in marks:
		if s >= float(marks[k]) and not _shots.has(k):
			_shots[k] = true
			_shoot(k)


func _shoot(k: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_dir.path_join(k + ".png"))
