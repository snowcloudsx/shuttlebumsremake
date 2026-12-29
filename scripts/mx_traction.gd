extends RefCounted
## The rear contact from the preceding physics tick tells us how much drive
## reached the ground. Keep the dynamic state on Bike so rewind restores it.

static func breakaway(throttle: float, drive: float, capacity: float, spin: float, brake: float) -> float:
	if capacity < 30.0 or drive <= 0.0:
		return 0.0
	var demand := smoothstep(0.15, 0.78, drive / capacity)
	var spinning := smoothstep(0.5, 4.0, spin)
	var gas := smoothstep(0.16, 0.82, throttle)
	return gas * lerpf(0.70, 1.0, maxf(demand, spinning)) * (1.0 - smoothstep(0.05, 0.65, brake))


## Keep some lateral support at the rear, recovering it before the tyre
## crosses the requested angle. Slip is measured at the tyre, not the frame.
static func side_limit(request: float, load: float, bank: float, slip: float, target: float, loose: float, hold: float) -> float:
	var catch := smoothstep(0.85, 1.40, slip / maxf(target, 0.10))
	var support := lerpf(1.0, hold, loose * (1.0 - catch))
	var limit := load * tan(minf(bank, 1.2)) * support
	return lerpf(request, minf(request, limit), smoothstep(0.0, 0.30, loose) * (1.0 - catch))
