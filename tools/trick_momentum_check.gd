extends SceneTree
## godot --headless --audio-driver Dummy -s tools/trick_momentum_check.gd
var failures := 0


func check(ok: bool, name: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", name)


func _initialize() -> void:
	for id in ["superman", "seatgrab", "nacnac"]:
		var duration := float(Tricks.info(Tricks.index_of(id)).time)
		for hz: int in [60, 120, 240]:
			var dt := 1.0 / hz
			for speed: float in [0.8, 1.0, 1.1]:
				var time := duration / speed
				var state := Vector2.ZERO
				var t := 0.0
				while state.x < 1.0 and t < time * 2:
					state = Tricks.reach(state.x, state.y, true, time, dt)
					t += dt
				check(state == Vector2(1, 0) and absf(t-time) < 0.05, id + " full reach")
				for fraction: float in [0.2, 0.5, 0.9, 1.0]:
					state = Vector2.ZERO
					for tick in roundi(time * fraction * hz):
						state = Tricks.reach(state.x, state.y, true, time, dt)
					var estimate := Tricks.recovery_time(state.x, state.y, time)
					var first := Tricks.reach(state.x, state.y, false, time, dt)
					if fraction == 0.5:
						check(first.x > state.x, id + " mid-kick reversal must brake first")
					t = 0.0
					while state.x > 0 and t < 2.0:
						state = Tricks.reach(state.x, state.y, false, time, dt)
						t += dt
					check(state == Vector2.ZERO and absf(t-estimate) < 0.06, id + " return estimate")
	for id in ["barspin", "crankflip"]:
		var i := Tricks.index_of(id)
		var previous := 0.0
		for tick in 121:
			var angle := Tricks.angle(tick / 120.0, i, true)
			check(angle >= previous, id + " turns one way")
			if tick in [1, 120]:
				check(angle - previous < 0.003, id + " starts and ends almost at rest")
			previous = angle
		check(is_equal_approx(previous, TAU), id + " full rotation")
	var bike := Bike.new()
	var light := 0.0
	var heavy := 0.0
	for rig: Dictionary in BikeCatalog.BIKES:
		var moto := not (rig.get("moto", {}) as Dictionary).is_empty()
		check(Tricks.fits(1, rig) != moto and Tricks.fits(3, rig) != moto, "bike compatibility")
		bike.h_inertia = rig.get("inertia", Bike.RIDER_INERTIA)
		bike._limb_momentum = Tricks.momentum("nacnac", 1, 2.0, 0)
		var right := bike._trick_rate_target(Vector3.ZERO)
		bike._limb_momentum = Tricks.momentum("nacnac", -1, 2.0, 0)
		var left := bike._trick_rate_target(Vector3.ZERO)
		check(right.y != 0 and is_equal_approx(right.y, -left.y) and is_equal_approx(right.z, -left.z), "mirror kick")
		if moto:
			heavy = maxf(heavy, absf(right.y))
		else:
			light = maxf(light, absf(right.y))
		bike._limb_momentum = Vector3.ZERO
		bike._extended_inertia = Vector3(5, 4, 0)
		var rate := bike._trick_rate_target(Vector3(3, 2, 0))
		check(rate.x < 3 and rate.y < 2, "extended rider slows rotation")
		bike._extended_inertia = Vector3.ZERO
	check(heavy > 0 and heavy < light, "MX responds less than MTB")
	# Feed the live trick loop a known touchdown time. Avoid world queries
	# in this focused test by holding the cached time for the whole flight.
	bike.since_ground = 1.0
	for physical: bool in [false, true]:
		bike.trick_physics = physical
		bike.trick_log = []
		bike.trick = Tricks.index_of("seatgrab")
		bike.in_trick = 3
		bike._trick_btn = 3
		bike._trick_check = 500
		bike._trick_ground = 1.4
		for tick in 165:
			bike._trick_step(1.0 / 120.0)
			if tick == 11:
				var linear := 0.1 / 0.48
				check(bike.trick_e < linear if physical else is_equal_approx(bike.trick_e, linear), "timing switch")
		check(bike.trick == 0 and bike._reach_speed == 0.0 and bike.trick_log.size() == 1, "assisted seat grab catch")
	bike.free()
	print("TRICK MOMENTUM failures ", failures)
	quit(int(failures != 0))
