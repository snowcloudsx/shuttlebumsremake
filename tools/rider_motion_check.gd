extends SceneTree
## Run headless with Dummy audio and a scratch XDG_DATA_HOME.
var bike: Bike
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func expect(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1


func pose(turn: float, air := false, onboard := false, frames := 48) -> Vector3:
	bike.lean = turn
	bike.since_ground = 0.45 if air else 0.0
	var rider := bike.rider
	for i in frames:
		bike._apply_body_to_rider()
		bike._ride_stance(1.0 / 60.0)
		rider.crank = bike._crank
		bike._rider_motion(1.0 / 60.0, air, onboard)
		bike._animate_whip(1.0 / 60.0, air, onboard, 1.0 if air else 0.0)
		rider.update_pose()
	return rider.seg["torso"][0]


func run() -> void:
	bike = Bike.new()
	root.add_child(bike)
	bike.set_process(false)
	bike.freeze = true
	bike.fwd_speed = 12.0
	bike.body_pose = BodyPoses.pose("ground")
	var rider := bike.rider
	for mx: bool in [false, true]:
		bike.use_rider_body = false
		bike.set_model(BikeCatalog.index_of("crf") if mx else 0)
		expect(mx == (not bike.moto.is_empty()), "model")
		bike._pose_state = "ground"
		var straight := pose(0.0)
		var right := pose(0.72)
		expect(right.x < straight.x, "hips outside right turn")
		if mx:
			expect(right.y < straight.y and right.z < straight.z, "MX slide to seat")
		else:
			expect(rider._pedal(-1).y < rider._pedal(1).y, "left foot down")
		var left := pose(-0.72)
		expect(left.x > straight.x, "hips outside left turn")
		if not mx:
			expect(rider._pedal(1).y < rider._pedal(-1).y, "right foot down")
		expect(bike._crank == 0.0, "physical crank unchanged")
		bike._pose_state = "air"
		var folded := pose(0.0, true)
		bike._pose_state = "air_land"
		var extended := pose(0.0, true)
		expect(extended.y > folded.y, "extend before touchdown")
		bike._landing_crouch = 1.0
		var landing := pose(0.0, false, false, 6)
		expect(landing.y < extended.y, "absorb impact")
		bike._landing_crouch = 0.0
		print("MX=", mx, " straight ", straight, " right ", right, " flight ", folded, " reach ", extended, " impact ", landing)
		pose(0.72, false, true)
		expect(rider.stance_basis == Basis.IDENTITY and rider.stance_shift == Vector3.ZERO, "onboard")
		# Also exercise the deep authored carve with the simulated body primed.
		bike.use_rider_body = true
		bike._pose_state = "ground"
		bike.lean = 0.65
		bike.body_pose = BodyPoses.pose("carve_right")
		var target := bike._ride_body_layers(bike.body_pose, 1.0 / 60.0)
		var rel := RiderBody.pose_relative(Basis(), Bike._pose_rel(target, 1.0), 1.0)
		var pel := rider.rest_pelvis() + Bike._pose_offset(target, rel)
		bike._rider_body.hold(bike.global_transform * rider.transform, rider.reach_pelvis(pel, rel), rel)
		var hips := pose(0.65)
		var neck: Vector3 = rider.seg["torso"][1]
		expect(neck.y > hips.y + 0.18, "avoid doubling the authored chest bend")
		bike.body_pose = BodyPoses.pose("ground")
		if mx:
			bike.mx_motion = 0.0
		else:
			bike.mtb_motion = 0.0
		pose(-0.72)
		expect(rider.stance_basis == Basis.IDENTITY and rider.stance_shift == Vector3.ZERO and rider.crank == bike._crank, "disabled")
		check_whip()
	print("Rider motion failures ", failures)
	bike.queue_free()
	await process_frame
	await process_frame
	quit(int(failures > 0))


func check_whip() -> void:
	var rider := bike.rider
	bike.use_rider_body = false
	bike._pose_state = "air"
	expect(not bike.whip_animation, "whip animation defaults off")
	for side: float in [-1.0, 1.0]:
		bike.in_whip = side
		bike.yaw_off = -side * 0.6
		bike.body_pose = BodyPoses.pose("whip_left" if side < 0.0 else "whip_right")
		var base := pose(side, true)
		expect(rider.stance_basis == Basis.IDENTITY, "disabled whip")
		bike.whip_animation = true
		pose(side, true, false, 3)
		expect(bike._whip_shoulders * side > bike._whip_hips * side, "shoulders initiate")
		var peak := pose(side, true)
		print("peak ", side, " ", peak - base)
		expect((peak.x - base.x) * side < -0.03, "hips counter the whip")
		expect((rider.elbow_out.y - rider.elbow_out.x) * side > 0.0, "inside elbow")
		bike.in_whip = 0.0
		pose(side, true, false, 4)
		expect(absf(bike._whip_shoulders) < absf(bike._whip_hips), "shoulders recover first")
		pose(0.0)
		expect(bike._whip_focus < 0.01, "settled after landing")
		bike.in_whip = side
		pose(side, true, true)
		expect(rider.stance_basis == Basis.IDENTITY and bike._whip_focus == 0.0, "onboard whip")
		bike.whip_animation = false
	bike.in_whip = 0.0
	bike.yaw_off = 0.0
	bike.body_pose = BodyPoses.pose("ground")
