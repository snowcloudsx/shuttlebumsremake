extends "res://tools/ride_check_base.gd"
## Rewind, how it looks: the rider stays on the bike and the camera with them, during it and after it.
## --views: also when the view was changed in the middle. At an uneven 50 fps (two or three physics ticks a frame), like a laptop.
##   godot --headless --fixed-fps 50 --audio-driver Dummy --path . -s tools/rewind_look_check.gd [-- --views | --others | --drone]      (XDG_DATA_HOME = a test folder)
var hip := 0
var rider_at := Transform3D()
var drawn: Live


## Where the hips are drawn, seen from the bike's frame.
func hips() -> Vector3:
	var s: RiderSkin = bike.rider.skin
	return bike._v10.global_transform.affine_inverse() * (s.global_transform * s.skeleton.transform * s.skeleton.get_bone_global_pose(hip)).origin


## Where the camera is, seen from the bike as it's drawn.
func lens() -> Vector3:
	# (moved by hand this frame: what's interpolated is still the last frame's)
	var by_hand: bool = main.rewind.active() or drawn.rewound
	return (bike.global_transform if by_hand else bike.get_global_transform_interpolated()).affine_inverse() * main.cam.global_position


## Notes on every mark how it was drawn when it was new.
class Live extends Node:
	var check: SceneTree
	var hips := Vector3.ZERO         # as drawn this frame
	var lens := Vector3.ZERO
	var rewound := false             # it was still going a frame ago
	func _process(_d: float) -> void:
		hips = check.hips()
		lens = check.lens()
		check.note()
		rewound = check.main.rewind.active()


func note() -> void:
	var tape: Array = main.rewind._tape
	if main.rewind.active() or bike.is_crashed or tape.is_empty() or tape[-1].has_meta("hips"):
		return
	tape[-1].set_meta("hips", drawn.hips)
	tape[-1].set_meta("lens", drawn.lens)


## How far p is from what was noted (between the two marks it's at), m; 0 with nothing noted.
func off(what: String, p: Vector3) -> float:
	var r: Rewind = main.rewind
	var i := clampi(int(r._at), 0, r._tape.size() - 1)
	var m: Rewind.Mark = r._tape[i]
	var n: Rewind.Mark = r._tape[mini(i + 1, r._tape.size() - 1)]
	if not m.has_meta(what):
		return 0.0
	if what == "lens" and m.cam_mode == ChaseCam.Mode.DRONE:      # (at one of its cuts: on one side of it or the other, never between)
		var near := INF
		for k in range(maxi(i - 1, 0), mini(i + 2, r._tape.size())):
			if r._tape[k].has_meta(what):
				near = minf(near, p.distance_to(r._tape[k].get_meta(what)))
		return near
	var box := AABB(m.get_meta(what), Vector3.ZERO)
	if n.has_meta(what):
		box = box.expand(n.get_meta(what))
	return p.distance_to(p.clamp(box.position, box.end))


func rewind(s: float, what: String, same_view := true) -> void:
	var drone: bool = main.cam.mode == ChaseCam.Mode.DRONE
	var worst := 0.0
	var cam_worst := 0.0
	var jump := 0.0
	var seen := 0
	button("left", true)
	for i in 40:
		await process_frame
		if main.rewind.active():
			break
	var last := Vector3.INF
	var t := 0.0
	while main.rewind.active() and t < 8.0:
		await process_frame
		t += 0.02
		if t > s:
			button("left", false)
		var m: Rewind.Mark = main.rewind.mark
		if not main.rewind.active() or m == null or m.frame.crashed:
			last = Vector3.INF              # (the crash: the rider's the ragdoll, the camera's on that)
			continue
		seen += 1
		worst = maxf(worst, off("hips", drawn.hips))
		cam_worst = maxf(cam_worst, off("lens", drawn.lens))
		if last != Vector3.INF:
			jump = maxf(jump, drawn.lens.distance_to(last))
		last = drawn.lens
	ok(what + ": the rider's on the bike during it", seen > 40 and worst < 0.03, "%.3f m off, %d frames" % [worst, seen])
	if same_view:
		# (the drone stands still while you ride past: noted a frame's ride apart)
		ok(what + ": the camera's where it was", cam_worst < (0.9 if drone else 0.12), "%.3f m off" % cam_worst)
	if not drone:                     # (it does cut, by itself)
		ok(what + ": the view doesn't jump", jump < 0.6, "%.2f m in a frame" % jump)
	var from := drawn.lens
	var there := drawn.hips
	jump = 0.0
	worst = 0.0
	for i in 40:
		await process_frame
		worst = maxf(worst, drawn.hips.distance_to(there))
		jump = maxf(jump, drawn.lens.distance_to(from))
		from = drawn.lens
	ok(what + ": and riding again", worst < 0.3 and together(), "moved %.2f m" % worst)
	# (0.4: put somewhere by hand, the bike's drawn a physics tick behind for a frame, 0.2 m at this speed)
	if not drone:
		ok(what + ": with the camera", jump < 0.4, "%.2f m in a frame" % jump)


## The rider and the model are where they belong in the bike.
func together() -> bool:
	return bike.rider.skin.transform.is_equal_approx(rider_at) and bike._v10.position.length() < 0.6


func view(m: int) -> void:
	main.cam.set_mode(m)
	main.hud.settings["cam_mode"] = m


func _go() -> void:
	await start("crf")
	var sk: Skeleton3D = bike.rider.skin.skeleton
	hip = maxi(sk.find_bone("pelvis"), 0)
	rider_at = bike.rider.skin.transform
	drawn = Live.new()
	drawn.check = self
	drawn.process_priority = 200     # (after the camera and Rewind)
	drawn.process_mode = Node.PROCESS_MODE_ALWAYS
	main.add_child(drawn)
	if a.has("--views"):
		await views()
	else:
		await riding()
	done("REWIND LOOK CHECK")


func riding() -> void:
	var modes := [ChaseCam.Mode.CHASE, ChaseCam.Mode.HELMET]
	if a.has("--others"):
		modes = [ChaseCam.Mode.HIGH, ChaseCam.Mode.CLOSE]
	elif a.has("--drone"):
		modes = [ChaseCam.Mode.DRONE, ChaseCam.Mode.CHIN]
	for m: int in modes:
		var name: String = ChaseCam.MODE_NAMES[m]
		view(m)
		main.reset_bike()
		gas(1.0)
		await secs(1.5)
		await tap("up")
		await secs(1.5)
		await secs(3.0)
		await rewind(0.7, name)
		# one more straight after it, then a crash
		await rewind(0.5, name + ", again")
		await secs(1.0)
		bike._do_crash("Test")
		await secs(1.0)
		await rewind(0.8, name + ", after a crash", false)


func views() -> void:
	gas(1.0)
	for m: int in [ChaseCam.Mode.CHASE, ChaseCam.Mode.HELMET]:
		main.reset_bike()
		view(ChaseCam.Mode.HELMET if m == ChaseCam.Mode.CHASE else ChaseCam.Mode.CHASE)
		await secs(3.0)
		view(m)
		await secs(0.5)
		await rewind(1.0, "view changed to %s" % ("chase" if m == ChaseCam.Mode.CHASE else "helmet"), false)
		ok("still that view", main.cam.mode == m)
	# the camera button in the middle of one, and tapped again in the lead-in: the view stays, nobody comes apart
	view(ChaseCam.Mode.CHASE)
	main.reset_bike()
	await secs(4.0)
	button("left", true)
	await secs(0.6)
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = KEY_V
		e.keycode = KEY_V
		e.pressed = down
		Input.parse_input_event(e)
		await secs(0.1)
	button("left", false)
	await secs(0.6)
	await tap("left")
	for i in 400:
		if not main.rewind.active():
			break
		await process_frame
	await secs(0.3)
	ok("camera button during it: same view, still riding", main.cam.mode == ChaseCam.Mode.CHASE and not main.rewind.active())
	ok("camera button during it: on the bike", together())
	# back to the start after all of that
	main.reset_bike()
	await secs(1.0)
	ok("after a reset: on the bike", together())
