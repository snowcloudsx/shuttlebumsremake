extends RefCounted
## Dev tool for the loading screen pictures: `-- --autotest <dir> --tour --loading-shots [--tag x]`.
## Rides a little way from the start, then photographs the rider and the map from a few angles
## with the HUD hidden. Run once per map (the map comes from the save in the user folder).

const START := 2.2
## [camera offset (bike's right, up, back), look point (right, up, ahead), fov, name]
const SHOTS := [
	[Vector3(-2.6, 1.4, 5.5), Vector3(0.0, 0.8, 9.0), 55.0, "chase"],
	[Vector3(3.5, 1.2, -7.0), Vector3(0.0, 1.0, 0.0), 50.0, "front"],
	[Vector3(-1.5, 6.0, 12.0), Vector3(0.0, 0.0, 18.0), 60.0, "high"],
	[Vector3(7.0, 0.6, 1.0), Vector3(0.0, 1.0, 1.0), 42.0, "side"],
]

static var _cam: Camera3D


static func step(m: Node, t: float, delta: float) -> void:
	m.bike.in_throttle = 0.6 if t < 1.6 else 0.0
	m.bike.in_steer = 0.0
	if t < START:
		return
	if _cam == null:
		m.hud.hide()
		_cam = Camera3D.new()
		m.add_child(_cam)
	var i := int(floorf((t - START) / 0.5))
	if i >= SHOTS.size():
		m.get_tree().quit()
		return
	var s: Array = SHOTS[i]
	var b: Basis = m.bike.global_basis.orthonormalized()
	var fwd := -b.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	var at: Vector3 = m.bike.global_position
	var o: Vector3 = s[0]
	var l: Vector3 = s[1]
	var pos := at + right * o.x + Vector3.UP * o.y - fwd * o.z
	var look := at + right * l.x + Vector3.UP * l.y + fwd * l.z
	_cam.fov = float(s[2])
	_cam.global_transform = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
	_cam.make_current()
	var ph := fmod(t - START, 0.5)
	if ph >= 0.4 and ph - delta < 0.4:
		var args := OS.get_cmdline_user_args()
		var tag := args[args.find("--tag") + 1] if args.has("--tag") else "map"
		m._save_shot.call_deferred("%s/%s_%s.png" % [m._auto_dir, tag, s[3]])
