extends RefCounted
## Dev tool for the loading screen pictures (assets/loading/<key>.jpg):
## `-- --autotest <dir> --tour --terrain --loading-shots [--tag x] [--whip -1|1] [--ride s] [--pop m/s]`.
## Rides from the map's start, stops time on the ground for a few angles, rides on, pops the bike
## into a whip and stops time again near the top of the air for more angles, HUD hidden. The map is
## the save in the user folder: run it with a fresh XDG_DATA_HOME per map, switched first.
## (A long --tour ends by blanking the live save: never point this at a save you care about.)

const GROUND_AT := 2.4
## [camera offset (bike's right, up, back), look point (right, up, ahead), fov, name]
const GROUND := [
	[Vector3(-2.6, 1.4, 5.5), Vector3(0.0, 0.8, 9.0), 55.0, "chase"],
	[Vector3(3.5, 1.0, -7.0), Vector3(0.0, 1.0, 0.0), 45.0, "front"],
	[Vector3(5.5, 0.35, 0.5), Vector3(0.0, 0.85, 0.5), 38.0, "low_side"],
]
const AIR := [
	[Vector3(-3.0, 0.9, 5.0), Vector3(0.0, 0.2, 6.0), 50.0, "air_rear"],
	[Vector3(5.0, 0.0, -1.0), Vector3(0.0, 0.4, 0.8), 42.0, "air_side"],
	[Vector3(-3.5, 0.3, -6.0), Vector3(0.0, 0.5, 0.0), 40.0, "air_front"],
	[Vector3(2.5, -0.5, 4.5), Vector3(0.0, 0.7, -1.0), 50.0, "air_low_rear"],
]

static var _stage := 0        # 0 riding, 1 ground shots, 2 riding on, 3 in the air, 4 air shots
static var _air_t := 0.0


static func _arg(name: String, default: float) -> float:
	var a := OS.get_cmdline_user_args()
	return float(a[a.find(name) + 1]) if a.has(name) else default


static func step(m: Node, t: float, delta: float) -> void:
	var bk: Bike = m.bike
	var ride := _arg("--ride", 4.0)
	Bike.TireDust.enabled = false          # (a dust puff hangs in the air once time stops)
	match _stage:
		0, 2:
			bk.in_throttle = 1.0 if t > 0.3 else 0.0
			bk.in_steer = 0.0
			bk.in_whip = 0.0
			if _stage == 0 and t >= GROUND_AT:
				_stage = 1
				m.hud.hide()
				_shoot(m, GROUND, func() -> void: _stage = 2)
			elif _stage == 2 and t >= ride:
				bk.linear_velocity += Vector3.UP * _arg("--pop", 4.0)
				_stage = 3
				_air_t = 0.0
		3:
			bk.in_throttle = 0.0
			bk.in_whip = _arg("--whip", 1.0) if _air_t > 0.08 else 0.0
			_air_t += delta
			if _air_t >= _arg("--air", 0.38):
				_stage = 4
				_shoot(m, AIR, func() -> void: m.get_tree().quit())


## Stops time and photographs the bike from each of `shots`, then lets time run again.
static func _shoot(m: Node, shots: Array, then: Callable) -> void:
	var sh := Shooter.new()
	sh.m = m
	sh.shots = shots
	sh.then = then
	var args := OS.get_cmdline_user_args()
	sh.tag = args[args.find("--tag") + 1] if args.has("--tag") else "map"
	m.add_child(sh)
	m.get_tree().paused = true


class Shooter extends Node:
	var m: Node
	var shots: Array
	var then: Callable
	var tag := "map"
	var _cam: Camera3D
	var _vp: SubViewport          # (its own size whatever the window: the screen can be smaller)
	var _i := 0
	var _f := 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		_vp = SubViewport.new()
		_vp.size = Vector2i(2880, 1620)     # (drawn big and scaled down, no MSAA: MSAA put sparkly
		                                   # blue patches on the skin's subsurface scattering)
		_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(_vp)                     # (no world of its own: it draws the game's)
		# the skin's subsurface scattering breaks up into sparkly blue blocks on a forearm against
		# the far distance, at least drawn this big: off for the pictures (shared materials, this
		# run only)
		for mi in (m.get("bike") as Node).find_children("*", "MeshInstance3D", true, false):
			var mesh := (mi as MeshInstance3D).mesh
			for si in (mesh.get_surface_count() if mesh else 0):
				var mat := mesh.surface_get_material(si) as BaseMaterial3D
				if mat and mat.subsurf_scatter_enabled and not OS.get_cmdline_user_args().has("--sss"):
					mat.subsurf_scatter_enabled = false
		_cam = Camera3D.new()
		var game_cam := get_viewport().get_camera_3d()
		if game_cam:
			_cam.far = game_cam.far        # (or the far backdrop isn't drawn)
			_cam.attributes = game_cam.attributes
			_cam.environment = game_cam.environment
		if OS.get_cmdline_user_args().has("--window"):     # (the game window's own size instead)
			add_child(_cam)
		else:
			_vp.add_child(_cam)

	func _process(_delta: float) -> void:
		if _i >= shots.size():
			m.get_tree().paused = false
			then.call()
			queue_free()
			return
		if _f == 0:
			_place(shots[_i])
		_f += 1
		if _f == 6:
			var img := (get_viewport() if OS.get_cmdline_user_args().has("--window") else _vp).get_texture().get_image()
			img.save_png("%s/%s_%s.png" % [m.get("_auto_dir"), tag, shots[_i][3]])
			print("LOADING SHOT ", tag, " ", shots[_i][3])
			_i += 1
			_f = 0

	func _place(s: Array) -> void:
		var bike: Node3D = m.get("bike")
		var b: Basis = bike.global_basis.orthonormalized()
		var fwd := -b.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right := fwd.cross(Vector3.UP)
		var at: Vector3 = bike.global_position
		var o: Vector3 = s[0]
		var l: Vector3 = s[1]
		var pos := at + right * o.x + Vector3.UP * o.y - fwd * o.z
		# never under the ground: at least 0.3 m over it
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 60.0, pos + Vector3.DOWN * 60.0, 1)
		var hit := bike.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			pos.y = maxf(pos.y, float((hit["position"] as Vector3).y) + 0.3)
		var look := at + right * l.x + Vector3.UP * l.y + fwd * l.z
		_cam.fov = float(s[2])
		_cam.global_transform = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
		_cam.make_current()
