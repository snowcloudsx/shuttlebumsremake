extends SceneTree
## Run headless with Dummy audio. Same sweeper at three render rates.
var failed := false


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed = true


func turn(hz: int) -> Vector3:
	var cam := HeadCam.new()
	var dt := 1.0 / hz
	var look := Basis.IDENTITY
	var eye := Vector3(0, 1.65, 0)
	for k in range(hz * 2 + 1):
		var b := Basis(Vector3.UP, k * dt * 0.55)
		eye -= b.z * 15.0 * dt
		look = cam.update(dt, eye, b, -b.z * 15.0, null)
	check(absf(cam._turn_rate - 0.55) < 0.01, "turn rate at %d Hz" % hz)
	return -look.z


func _initialize() -> void:
	var forward := turn(60)
	for hz in [30, 120]:
		var error := rad_to_deg(forward.angle_to(turn(hz)))
		print("View difference at ", hz, " Hz ", error, " degrees")
		check(error < 1.0, "render rate changed the line of sight")
	var cam := HeadCam.new()
	var eye := Vector3(0, 1.65, 0)
	var velocity := Vector3.FORWARD * 15.0
	cam.update(1.0 / 60.0, eye, Basis.IDENTITY, velocity, null)
	eye += velocity / 60.0 + Vector3(0.08, -0.10, 0)
	cam.update(1.0 / 60.0, eye, Basis.IDENTITY, velocity, null)
	# Observed CRF head positions relative to the grips, including a
	# forward crouch. The bars must remain within the lower half of view.
	for pose in [Vector3(0, 0.55, -0.18), Vector3(0.08, 0.48, -0.02), Vector3(0, 0.73, 0.09)]:
		var mount := ChaseCam.mx_mount(pose, Vector3.ZERO)
		check(mount.x == pose.x and mount.y == pose.y, "mount follows rider")
		var bars := Basis(Vector3.RIGHT, deg_to_rad(31.0)) * -mount - Vector3(0, 0.06, -0.05)
		check(bars.z < 0.0 and bars.y < 0.0 and bars.y > bars.z * 0.85, "grips in view")
	for i in 60:
		eye += velocity / 60.0
		var pose := Basis(Vector3.UP, 0.5) * Basis(Vector3.BACK, 0.9)
		var look := cam.update(1.0 / 60.0, eye, pose, velocity, null, eye + velocity)
		check(look.is_finite() and absf(look.x.y) <= 0.18, "stabilise the horizon")
	cam.update(1.0 / 60.0, Vector3.ZERO, Basis.IDENTITY, Vector3.ZERO, null)
	check(cam._turn_rate == 0.0, "reset on teleport")
	print("Head motion check ", "FAILED" if failed else "OK")
	quit(int(failed))
