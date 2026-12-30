extends RefCounted
## A no-input coast along the drawn centerline, with straight, drag-limited
## flights through the 3D map. The editor can run this without stepping Jolt.

const G := 9.81
const DRAG := Bike.CDA / (Bike.RIDER_MASS + Bike.BIKE_MASS)
const STEP := 1.0 / 120.0
const GROUND_STEP := 0.5
const CELL := 8.0
const MIN_AIR := 0.12
## Grade (rise/run) below which a landing counts as flat.
const FLAT_GRADE := 0.08
## Normal landing speed (m/s) the bike survives: about where the 0.18 m of suspension stops
## absorbing it (the physics tests bottom out twice near 10 m/s). Above it the editor
## predicts a crash.
const CRASH_IMPACT := 11.0         # x Bike.fall_speed()

var _terrain: Terrain
var _line: PackedVector3Array
var _stations := PackedFloat32Array()
var _buckets := {}
var _core: float
var _shoulder: float
var _draft: bool
var _deck: bool
var _route_end: float
var _first_authored_segment := 1
var _frames := []
var _knuckle := Vector3.INF
var _landing_dir := Vector3.ZERO
var _landing_run := 0.0
var _lip := Vector3.INF


## Use the same gravity and drag as the preview, including on the descent.
static func fit_distance(terrain: Terrain, lip: Vector3, dir: Vector3, angle: float, speed: float, height: float) -> float:
	var v := Vector2(cos(angle), sin(angle)) * speed
	var p := Vector2(0, lip.y)
	for i in 480:
		var prev := p
		v += (Vector2.UP * Bike.stock_gravity(v.y) - v * v.length() * DRAG) * STEP
		p += v * STEP
		var world := lip + dir * p.x
		if absf(world.x) >= Terrain.HALF - 1 or absf(world.z) >= Terrain.HALF - 1:
			return -1.0
		var surface := terrain.get_height(world.x, world.z) + height
		if v.y < 0.0 and p.y <= surface:
			if prev.y < surface:
				return -1.0
			return lerpf(prev.x, p.x, clampf((prev.y - surface) / maxf(prev.y - p.y, 0.00001), 0.0, 1.0))
	return -1.0



static func predict(terrain: Terrain, line: PackedVector3Array, run_in: float,
		start: Dictionary, width: float, draft: bool, deck: bool, dirt := []) -> Dictionary:
	if line.size() < 2:
		return {}
	var model := new()
	model._terrain = terrain
	model._core = width * 0.5
	model._shoulder = maxf(1.8, model._core * 0.55)
	model._draft = draft
	model._deck = deck
	for item: Dictionary in dirt:
		var frame := TerrainJumps._frame(TerrainJumps.level_angle(terrain, item))
		model._frames.append(frame)
		if item.role == "kicker":
			model._lip = item.point
		else:
			model._knuckle = item.point
			model._landing_dir = item.forward
			model._landing_run = float(item.height) / maxf(0.01, tan(deg_to_rad(float(item.angle))))
	if not dirt.is_empty():
		for i in line.size():
			line[i].y = model._ground(line[i])
	model._prepare(line, start)
	var report := model._coast(line, run_in / 3.6)
	if model._knuckle.is_finite():
		var labels := PackedStringArray()
		for delta in [-5, 0, 5]:
			var speed := run_in + float(delta)
			if speed < 0 or speed > 90:
				continue
			var sample := report if delta == 0 else model._coast(line, speed / 3.6)
			labels.append("%.0f %s" % [speed, _landing_label(sample)])
		report["comparison"] = "Run-in km/h   " + "   ·   ".join(labels)
	return report


static func _landing_label(report: Dictionary) -> String:
	for flight: Dictionary in report.flights:
		if flight.has("crash"):
			return "crash"
		if flight.has("on_landing"):
			return "on slope"
		if flight.has("miss"):
			return flight.miss
	return "stall" if report.has("stop") else "no jump"


func _prepare(line: PackedVector3Array, start: Dictionary) -> void:
	_line = line.duplicate()
	if not start.is_empty():
		var point: Vector3 = start["point"]
		point.x = clampf(point.x, -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
		point.z = clampf(point.z, -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
		point.y = _terrain.get_height(point.x, point.z)
		if _xz(point).distance_squared_to(_xz(_line[0])) > 0.0001:
			_line.insert(0, point)
			_first_authored_segment = 2
	_stations.append(0.0)
	for i in range(1, _line.size()):
		_stations.append(_stations[-1] + _xz(_line[i] - _line[i - 1]).length())
	_route_end = _stations[-1]
	var extent := _core + _shoulder + 2.0
	for i in range(1, _line.size()):
		var a := _xz(_line[i - 1])
		var b := _xz(_line[i])
		var lo := _cell(a.min(b) - Vector2.ONE * extent)
		var hi := _cell(a.max(b) + Vector2.ONE * extent)
		for z in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var key := Vector2i(x, z)
				if not _buckets.has(key):
					_buckets[key] = []
				_buckets[key].append(i)


func _coast(display_line: PackedVector3Array, speed: float) -> Dictionary:
	var result := _make_profile(display_line)
	var offset := _stations[_first_authored_segment - 1]
	var samples := PackedVector2Array()
	var peak := speed
	var station := 0.0
	var outcome := ""
	var flights: Array[Dictionary] = []
	while station < _route_end - 0.001:
		samples.append(Vector2(station - offset, speed * 3.6))
		var next := minf(station + GROUND_STEP, _route_end)
		var current := _surface_point(station)
		var ahead := _surface_point(next)
		# The rear wheel still supports the bike over a break in grade.
		var behind_station := maxf(0.0, station - Bike.WHEELBASE * 0.65)
		var behind := _surface_point(behind_station)
		var heading := ahead - current
		var back := current - behind
		var incoming_length := station - behind_station
		if incoming_length > 0.01:
			heading.y = back.y * (next - station) / incoming_length
		var direction := heading.normalized()
		if speed > 2.0 and station > Bike.WHEELBASE and _releases(station, current, direction, speed):
			var flight := _flight(current, direction * speed)
			if float(flight["time"]) >= MIN_AIR:
				flight["station"] = station - offset
				flight["angle"] = asin(clampf(direction.y, -1.0, 1.0))
				flights.append(flight)
				peak = maxf(peak, flight["peak"])
				if not flight["landed"]:
					flight["crash"] = "crash: no landing"
					outcome = "No touchdown found"
					break
				var landing: Vector3 = flight["point"]
				var route := _project(_xz(landing), station + 0.05)
				if _knuckle.is_finite() and _xz(current - _lip).length() < 2.5:
					var along := (landing - _knuckle).dot(_landing_dir)
					var side := absf(_xz(landing - _knuckle).cross(_xz(_landing_dir)))
					if side > _core + 0.4:
						flight["miss"] = "wide"
						flight["warning"] = "Wide of landing"
					elif along < -0.25:
						flight["miss"] = "short"
						flight["warning"] = "%.1f m short of knuckle" % -along
					elif along > _landing_run + 0.5:
						flight["miss"] = "long"
						flight["warning"] = "%.1f m past downslope" % (along - _landing_run)
					else:
						flight["on_landing"] = true
				if _past_end(landing, station):
					break
				if route == Vector4.INF or route.z > _core + 0.65:
					flight["crash"] = "crash: lands off the line"
					outcome = "Touchdown off route"
					break
				station = maxf(station + GROUND_STEP, route.x)
				flight["end_station"] = station - offset
				flight["to_flat"] = _distance_to_flat(station)
				if float(flight["impact"]) > CRASH_IMPACT * Bike.fall_speed():
					flight["crash"] = "crash: hit the ground"
					outcome = "Hard landing at %.0f m" % maxf(0, station - offset)
					break
				var tangent := _surface_point(minf(station + 0.7, _route_end)) - _surface_point(maxf(station - 0.7, 0.0))
				var velocity: Vector3 = flight["velocity"]
				speed = maxf(0.0, velocity.dot(tangent.normalized()))
				continue
		var run := next - station
		var loss := Bike.CRR * G * run + DRAG * speed * speed * current.distance_to(ahead)
		var next_speed := speed * speed - 2.0 * (G * (ahead.y - current.y) + loss)
		if next_speed <= 0.0001:
			station += run * clampf(speed * speed / maxf(0.0001, speed * speed - next_speed), 0, 1)
			speed = 0.0
			outcome = "Coast stops at %.0f m" % maxf(0, station - offset)
			result["stop"] = _surface_point(station)
			break
		speed = sqrt(next_speed)
		peak = maxf(peak, speed)
		station = next
	samples.append(Vector2(station - offset, speed * 3.6))
	result["speeds"] = samples
	result["line"] = display_line
	var longest := {}
	for flight in flights:
		if longest.is_empty() or flight.time > longest.time:
			longest = flight
	result["flights"] = flights
	result["speed"] = peak * 3.6
	result["air"] = longest.get("time", 0.0)
	result["takeoff"] = float(longest.get("launch_speed", 0.0)) * 3.6
	result["impact"] = longest.get("impact", 0.0)
	result["landed"] = longest.get("landed", false)
	result["outcome"] = outcome
	return result


## Metres along the route from a touchdown to where the downslope runs out (0 = landed on flat).
func _distance_to_flat(station: float) -> float:
	var d := 0.0
	while station + d < _route_end - GROUND_STEP:
		var a := _surface_point(station + d)
		var b := _surface_point(station + d + GROUND_STEP)
		if (a.y - b.y) / maxf(_xz(b - a).length(), 0.01) < FLAT_GRADE:
			return d
		d += GROUND_STEP
	return d


func _make_profile(line: PackedVector3Array) -> Dictionary:
	var graph := PackedVector2Array([Vector2(0.0, line[0].y)])
	var grades := PackedFloat32Array([0.0])
	var length := 0.0
	for i in range(1, line.size()):
		var delta := line[i] - line[i - 1]
		var run := maxf(0.001, _xz(delta).length())
		length += run
		graph.append(Vector2(length, line[i].y))
		grades.append(delta.y / run)
	return {"graph": graph, "grades": grades, "length": length, "drop": line[0].y - line[-1].y}


func _releases(station: float, at: Vector3, direction: Vector3, speed: float) -> bool:
	# Compare the tire's free trajectory one wheelbase ahead with the
	# next support height. Small ripples fit inside the suspension travel.
	var run := Bike.WHEELBASE
	var horizontal := speed * _xz(direction).length()
	if horizontal < 0.9:
		return false
	var time := run / horizontal
	var free_y := at.y + direction.y * speed * time - G * time * time * 0.5
	var ahead := _surface_point(minf(station + run, _route_end))
	if station + run > _route_end:
		ahead += Vector3(direction.x, 0.0, direction.z).normalized() * (station + run - _route_end)
		ahead.y = _ground(ahead)
	return free_y > ahead.y + Bike.SUSP_DOWN


func _past_end(landing: Vector3, launch_station: float) -> bool:
	if _route_end - launch_station > Bike.WHEELBASE * 2.0:
		return false
	var heading := _xz(_line[-1] - _surface_point(maxf(0.0, _route_end - 1.0))).normalized()
	var offset := _xz(landing - _line[-1])
	return offset.dot(heading) >= 0.0 and absf(offset.cross(heading)) <= _core + 0.65


func _flight(start: Vector3, velocity: Vector3) -> Dictionary:
	var arc := PackedVector3Array([start])
	var current := start + Vector3.UP * 0.035
	var previous_gap := current.y - _ground(current)
	var launch_speed := velocity.length()
	var peak := launch_speed
	for tick in range(1, 120 * 4 + 1):
		var before := current
		velocity += (Vector3.DOWN * Bike.stock_gravity(velocity.y) - velocity * velocity.length() * DRAG) * STEP
		current += velocity * STEP
		if absf(current.x) > Terrain.HALF or absf(current.z) > Terrain.HALF:
			break
		peak = maxf(peak, velocity.length())
		var gap := current.y - _ground(current)
		if gap <= 0.0:
			var part := clampf(previous_gap / maxf(previous_gap - gap, 0.00001), 0.0, 1.0)
			var touchdown := before.lerp(current, part)
			touchdown.y = _ground(touchdown)
			arc.append(touchdown)
			var dx := _ground(touchdown + Vector3.RIGHT * 0.3) - _ground(touchdown - Vector3.RIGHT * 0.3)
			var dz := _ground(touchdown + Vector3.BACK * 0.3) - _ground(touchdown - Vector3.BACK * 0.3)
			var normal := Vector3(-dx, 0.6, -dz).normalized()
			return {"arc": arc, "time": (tick - 1 + part) * STEP, "landed": true, "point": touchdown,
				"velocity": velocity, "impact": maxf(0.0, -normal.dot(velocity)),
				"launch_speed": launch_speed, "peak": peak}
		if tick % 4 == 0:
			arc.append(current)
		previous_gap = gap
	return {"arc": arc, "time": maxf(0.0, (arc.size() - 1) * 4 * STEP),
		"landed": false, "launch_speed": launch_speed, "peak": peak}


func _surface_point(distance: float) -> Vector3:
	var index := clampi(_stations.bsearch(distance), 1, _line.size() - 1)
	var denominator := maxf(0.00001, _stations[index] - _stations[index - 1])
	var fraction := clampf((distance - _stations[index - 1]) / denominator, 0.0, 1.0)
	var point := _line[index - 1].lerp(_line[index], fraction)
	point.y = _ground(point)
	return point


func _ground(at: Vector3) -> float:
	var ground := _terrain.get_height(at.x, at.z)
	if not _frames.is_empty():
		for frame: Array in _frames:
			ground += TerrainJumps._add_at(frame, at.x, at.z).x
		return ground
	if not _draft and not _deck:
		return ground
	var closest := _project(_xz(at), -1.0, _first_authored_segment)
	if closest == Vector4.INF:
		return ground
	if _deck:
		return maxf(ground, closest.y) if closest.z <= _core and closest.w <= 0.001 else ground
	return lerpf(ground, closest.y, 1.0 - smoothstep(_core * 0.75, _core + _shoulder, closest.z))


## station, planned surface height, and horizontal distance from the line
func _project(point: Vector2, min_station: float, first_segment := 1) -> Vector4:
	var key := _cell(point)
	if not _buckets.has(key):
		return Vector4.INF
	var best := INF
	var result := Vector4.INF
	for index: int in _buckets[key]:
		if index < first_segment or _stations[index] < min_station:
			continue
		var a := _xz(_line[index - 1])
		var delta := _xz(_line[index]) - a
		var along := (point - a).dot(delta) / maxf(delta.length_squared(), 0.00001)
		var t := clampf(along, 0.0, 1.0)
		var station := lerpf(_stations[index - 1], _stations[index], t)
		if station < min_station:
			continue
		var distance := point.distance_squared_to(a + delta * t)
		if distance < best:
			best = distance
			var beyond_end := maxf(0.0, -along) if index == first_segment else 0.0
			if index == _line.size() - 1:
				beyond_end = maxf(beyond_end, along - 1.0)
			result = Vector4(station, lerpf(_line[index - 1].y, _line[index].y, t), sqrt(distance), beyond_end * delta.length())
	return result


static func _xz(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


static func _cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / CELL), floori(point.y / CELL))
