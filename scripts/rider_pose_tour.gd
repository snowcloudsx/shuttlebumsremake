extends RefCounted
## Dev check of the riding posture: `-- --autotest <dir> --tour --pose-tour [--tag name] [--on N: the Garage's bike N]`.
## Rides straight for a few seconds (pedalling, then coasting), opens the replay and photographs
## the rider from the side, three-quarter rear, front and above with the free camera.

const OPEN_T := 7.0
## [time in the replay, camera offset (bike's right, up, back), name]
const SHOTS := [
	[3.0, Vector3(3.2, 0.9, 0.0), "side_pedal"],
	[3.0, Vector3(2.2, 1.6, 2.6), "rear34_pedal"],
	[3.0, Vector3(-1.4, 0.9, -3.2), "front34_pedal"],
	[5.5, Vector3(3.2, 0.9, 0.0), "side_coast"],
	[5.5, Vector3(2.2, 1.6, 2.6), "rear34_coast"],
	[5.5, Vector3(-3.2, 0.9, 0.3), "side_left_coast"],
	[5.5, Vector3(0.0, 1.1, 3.0), "rear_coast"],
	[5.5, Vector3(0.0, 0.9, -3.0), "front_coast"],
	[6.6, Vector3(3.2, 0.9, 0.0), "side_pop"],
	[6.6, Vector3(2.2, 1.6, 2.6), "rear34_pop"],
]


static func step(m: Node, t: float, delta: float) -> void:
	var r = m.replay
	var on := OS.get_cmdline_user_args().find("--on")
	if on >= 0 and t <= delta * 1.5:
		m.bike.set_model(int(OS.get_cmdline_user_args()[on + 1]))
	if not r.active:
		m.bike.in_throttle = 1.0 if t > 0.3 and t < 4.0 else 0.0
		m.bike.in_steer = 0.0
		m.bike.in_pop = t > 5.9 and t < 6.95
		r.record(delta, m.ragdoll)
	for pt: float in [3.0, 5.5, 6.6]:
		if t >= pt and t - delta < pt:
			_report(m.bike, "%.1fs %s" % [pt, "pedal" if pt < 4.0 else ("coast" if pt < 6.0 else "pop")])
	if t >= OPEN_T and t - delta < OPEN_T:
		m.hud.hide()
		r.open(m.ragdoll)
		r._set_playing(false)
		r._hide_ui = true
	if t < OPEN_T + 0.3:
		return
	var i := int(floorf((t - OPEN_T - 0.3) / 0.6))
	var ph := fmod(t - OPEN_T - 0.3, 0.6)
	if i >= SHOTS.size():
		m.get_tree().quit()
		return
	var s: Array = SHOTS[i]
	if ph < delta * 1.5:
		r._seek_prog(float(s[0]))
		var b: Basis = r._visual_bike.global_basis.orthonormalized()
		var fwd := -b.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := fwd.cross(Vector3.UP)
		var o: Vector3 = s[1]
		var subject: Vector3 = r._visual_bike.global_position + Vector3.UP * 0.85
		var pos := subject + right * o.x + Vector3.UP * (o.y - 0.85) - fwd * o.z
		r._camera_i = r.CAM_FREE
		r._director = false
		r._free_xf = Transform3D(Basis.looking_at(subject - pos, Vector3.UP), pos)
		r._free_fov = 38.0
		r._toast_t = 0.0
	var mid := 0.45
	if ph >= mid and ph - delta < mid:
		var args := OS.get_cmdline_user_args()
		var tag := args[args.find("--tag") + 1] if args.has("--tag") else "pose"
		m._save_shot.call_deferred("%s/%s_%s.png" % [m._auto_dir, tag, s[2]])


## Prints the pose in bike space: pelvis, neck, torso angle from vertical (forward +), knee bend
## (180 = straight), elbow bend, the pelvis' height over the pedals and the head behind the grips.
static func _report(bike: Node, what: String) -> void:
	var rd = bike.rider
	var pel: Vector3 = rd.seg["torso"][0]
	var neck: Vector3 = rd.seg["torso"][1]
	var tor := neck - pel
	var tang := rad_to_deg(atan2(-tor.z, tor.y))
	var knees := []
	var elbows := []
	for sn: String in ["l", "r"]:
		var th: Array = rd.seg["th_" + sn]
		var sh: Array = rd.seg["sh_" + sn]
		knees.append("%.0f" % rad_to_deg(((th[0] as Vector3) - (th[1] as Vector3)).angle_to((sh[1] as Vector3) - (sh[0] as Vector3))))
		var ua: Array = rd.seg["ua_" + sn]
		var fa: Array = rd.seg["fa_" + sn]
		elbows.append("%.0f" % rad_to_deg(((ua[0] as Vector3) - (ua[1] as Vector3)).angle_to((fa[1] as Vector3) - (fa[0] as Vector3))))
	var head: Vector3 = rd.seg["head"][0]
	# seat bones (0.10 under the pelvis point) above the rear tyre (hub z 0.58, y 0, R 0.36)
	var tyre_gap := Vector2(pel.z - 0.58, pel.y - 0.10).length() - 0.36
	print("POSE   seat-to-rear-tyre gap=%.2f m" % tyre_gap)
	print("POSE %-10s pelvis=(%.2f %.2f %.2f) neck=(%.2f %.2f) torso=%.0f deg fwd  knees=%s  elbows=%s  head z-grip=%.2f y-grip=%.2f  body_off=%s" % [
		what, pel.x, pel.y, pel.z, neck.y, neck.z, tang, knees, elbows, head.z - (-0.274), head.y - 0.571,
		rd.body_offset if rd.body_on else Vector3.ZERO])
	print("POSE   rest=%s pose_off=%s crouch=%.2f lean_fb=%.2f air_ext=%.2f state=%s pose=%s chest_rel=%s" % [rd.rest_pelvis(), bike._last_pose_off,
		rd.crouch, rd.lean_fb, rd.air_extension, bike._pose_state,
		{"lower": bike.body_pose.get("lower"), "fwd": bike.body_pose.get("fwd"), "chest": bike.body_pose.get("chest")},
		rd.body_basis.get_euler() * 57.3])
