extends SceneTree

# Compare identical 3 cm bumps after the stance and springs settle.
func measure(enabled: bool, beta: bool, hz: float) -> float:
	var body := RiderBody.new()
	body.beta = beta
	body.leg_suspension = enabled
	var dt := 1.0 / 120.0
	var low := INF
	var high := -INF
	for tick in 600:
		var phase := tick * dt * TAU * hz
		var frame := Transform3D(Basis.IDENTITY, Vector3.UP * 0.03 * sin(phase))
		var velocity := Vector3.UP * 0.03 * TAU * hz * cos(phase)
		body.step(dt, frame, Vector3.ZERO, velocity, Vector3.ZERO, Vector3.FORWARD, false)
		if tick >= 360:
			low = minf(low, body.pos.y)
			high = maxf(high, body.pos.y)
	return high - low

func _initialize() -> void:
	for beta in [false, true]:
		var settle := recovery(true, beta)
		print("beta=", beta, " settle within 5 mm (s) ", recovery(false, beta), " -> ", settle)
		if settle > 0.5:
			quit(1)
			return
		for hz in [4.0, 8.0]:
			var normal := measure(false, beta, hz)
			var soft := measure(true, beta, hz)
			print("beta=", beta, " Hz=", hz, " peak-to-peak hips (mm) ", normal * 1000, " -> ", soft * 1000)
			if not (soft > 0.0 and soft < normal):
				quit(1)
				return
	quit()

# One rounded 8 cm obstacle, then flat ground. Measure settling relative
# to the rider's own stance, so lowering the hips doesn't count as travel.
func recovery(enabled: bool, beta: bool) -> float:
	var body := RiderBody.new()
	body.beta = beta
	body.leg_suspension = enabled
	var dt := 1.0 / 120.0
	var baseline := 0.0
	var settle := 0.0
	for tick in 600:
		var t := (tick - 360) * dt
		var phase := clampf(t / 0.20, 0.0, 1.0) * TAU
		var frame := Transform3D(Basis.IDENTITY, Vector3.UP * 0.04 * (1.0 - cos(phase)))
		var velocity := Vector3.UP * 0.04 * TAU / 0.20 * sin(phase)
		body.step(dt, frame, Vector3.ZERO, velocity, Vector3.ZERO, Vector3.FORWARD, false)
		if tick == 359:
			baseline = body.pos.y
		if t > 0.20 and absf(body.pos.y - baseline) > 0.005:
			settle = t - 0.20
	return settle
