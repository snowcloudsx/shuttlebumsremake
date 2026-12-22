extends CareerRepair
## Your hands at your own bike, out on the trail (career_pack.gd). The same hands, tools and motions as at
## Evan's stand (CareerRepair), but it's all laid out where the bike is, and you're down on your heels:
##   the bike's upside down on its saddle and bars (upright, for the bars)
##   a wheel that's off stands on the ground in front of you, between you and the bike
## This node is what the shop is to CareerRepair: _x(). It's put at the bike, or so that the wheel's on
## the ground, whichever the step needs. Steps away: the bike's back on its wheels, nothing used up.

var pack: Node3D                      # career_pack.gd
var _gone: Array = []                  # surfaces of the bike that aren't drawn just now: [mesh instance, which, what it had]
static var _nothing: ShaderMaterial
var _at_bike := Transform3D()          # the ground under the bike, facing as it faces
var _at_wheel := Transform3D()          # (the wheel's own: it lies back on your knees, its near side up toward you)
var _by_wheel := Transform3D()          # the ground under it, level
var _shirt: Array = []                 # what of your shirt isn't drawn: as _gone
var _shade: MeshInstance3D
static var _bare: Shader
var _turned_by := NAN                  # where the cranks are held (the bike turns its own level every frame)
var _stood := Transform3D()            # how it stood before
var _stood_yaw := 0.0
var _mini: Node3D
var _mini_rod: Node3D
var _third := false
const LOW := 0.27                      # m up its axle is, and how far over it lies
const LEAN_BACK := 0.87


func _init(at: CareerShop) -> void:
	super(at)
	name = "CareerPackHands"


func _ready() -> void:
	process_priority = 1
	_build()
	_build_ui()
	# ---- a pump as long as your hand's wide, twice: its head on the valve, the rest of it toward you
	_mini = Node3D.new()
	add_child(_mini)
	var k := CareerKit.new()
	k.rod("in_paint", Color("#1f2124"), Vector3(0, 0.004, 0.012), Vector3(0, 0.004, -0.030), 0.0135, 12)
	k.rod("in_paint", Color("#b8bdbf"), Vector3(0, -0.028, 0), Vector3(0, 0.014, 0), 0.0065, 10)
	k.rod("in_paint", Color("#2b2e33"), Vector3(0, 0.004, -0.030), Vector3(0, 0.004, -0.165), 0.0105, 14)
	k.finish(_mini, "MiniPump", Transform3D.IDENTITY, 12.0)
	_mini_rod = Node3D.new()
	_mini.add_child(_mini_rod)
	k = CareerKit.new()
	k.rod("in_paint", Color("#c4c8c9"), Vector3(0, 0.004, -0.05), Vector3(0, 0.004, -0.170), 0.0055, 10)
	k.rod("in_paint", Color("#a33a2a"), Vector3(0, 0.004, -0.168), Vector3(0, 0.004, -0.260), 0.0135, 14)
	k.finish(_mini_rod, "MiniRod", Transform3D.IDENTITY, 12.0)
	_mini.visible = false


func _x() -> Transform3D:
	return global_transform


## A job off the list (CareerPack.problems).
func trail(job: Dictionary) -> void:
	if busy or not s.is_empty() or world.bike.damage == null or not world.foot.active:
		return
	s = {"job": str(job["job"]), "wheel": str(job.get("wheel", "r")), "own": true, "bike": -1, "used": 1, "cost": 0, "step": "", "bend": 1.0, "side": [],
		"thorn": job["job"] == "flat" and randf() < 0.6, "at": randf_range(0.9, 5.4)}
	s.merge(job, true)
	if str(s["job"]) != "flat":
		fix = load("res://scripts/career_pack_%s.gd" % s["job"]).new()
		fix.r = self
		fix.wheel = str(s["wheel"])
		add_child(fix)
	start()


func start() -> void:
	if busy or s.is_empty():
		return
	busy = true
	var f := world.foot
	f.locked = true
	f.hands_taken = true
	f.pushing = false
	f.bike_held = true
	f._note_t = 0.0
	_third = not f.walker.first_person
	_eye = Vector3.ZERO
	_look = Vector3.FORWARD
	_view = [_eye, _look, 60.0]
	await _dip(func() -> void:
		_stood = world.bike.global_transform
		_stood_yaw = f._yaw
		_bike = world.bike
		_lay_out()
		_hub = _in(_rear().global_position)
		_measure()
		if fix:
			fix.begin()
		s["step"] = "fix" if fix else "off"
		_need_up = true
		_hold = 0.0
		_fresh()
		f.walker.first_person = true
		f.walker.set_physics_process(false)      # (on your heels on a slope: you don't slide off it)
		_cam.make_current()
		_place_you()
		_eye = _view[0]
		_look = _view[1]
		_cam.fov = _view[2])
	_ui.visible = true
	if DisplayServer.get_name() != "headless" and not f.walker.touch:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## The bike's place on the ground, the bike on it (upside down unless the job wants it on its wheels), and
## where its wheel will stand.
func _lay_out() -> void:
	var b := world.bike
	var f := world.foot
	b.steer = 0.0
	b._ip_steer = 0.0
	var yaw := f._yaw
	var p := b.global_position
	if fix and fix.has_method("lean_on"):         # up against something
		var to: Array = fix.lean_on(pack.tree(), yaw)
		p = to[0]
		yaw = to[1]
	p.y = f._floor(p)
	_at_bike = Transform3D(Basis(Vector3.UP, yaw), p)
	global_transform = _at_bike
	var fwd := _at_bike.basis * Vector3.FORWARD
	var rise := f._floor(p + fwd * 0.55) - f._floor(p - fwd * 0.55)
	var tilt := Basis(Vector3.RIGHT, clampf(atan2(rise, 1.1), -0.5, 0.5))
	if fix and fix.has_method("lean_on"):
		b.global_transform = _at_bike * Transform3D(tilt, Vector3(0, f._stand_y - 0.02, 0))
	else:
		b.global_transform = _at_bike * Transform3D(tilt, Vector3.ZERO) * _upside_down()
	b.reset_physics_interpolation()
	# the pedal on the chain side round to the front, out of your way
	_turned_by = NAN
	if b.global_basis.y.y < 0.0:
		var v := _at_bike.basis.inverse() * ((b._pedals[1] as Node3D).global_position - b._cranks.global_position)
		_turned_by = b._cranks.rotation.x + wrapf(atan2(v.y, -v.z) + 0.45, -PI, PI)
	# the wheel: a step to the side, stood up between you and the bike
	var d := _at_bike.basis * Vector3.LEFT         # (the way you face)
	var w := p + _at_bike.basis * Vector3(0.62, 0, (b.hub_front.z if _front() else b.hub_rear.z) * 0.45)
	w.y = f._floor(w)
	var bas := Basis(Vector3.UP.cross(d), Vector3.UP, d)
	_by_wheel = Transform3D(bas, w)
	bas = bas * Basis(Vector3.RIGHT, LEAN_BACK)
	_at_wheel = Transform3D(bas, w + Vector3.UP * LOW - bas * AXLE)


## On its saddle and its bars: rolled over, and pitched till both touch.
func _upside_down() -> Transform3D:
	var b := world.bike
	var over := Basis(Vector3.BACK, PI)
	var low := [INF, INF]                          # the lowest of the front half and of the back half, and where
	var at := [0.0, 0.0]
	var to := b.global_transform.affine_inverse()
	for mi: MeshInstance3D in b._v10.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree() or b._rear_spin.is_ancestor_of(mi) or b._front_spin.is_ancestor_of(mi):
			continue
		var x := over * (to * mi.global_transform).basis
		var o := over * (to * mi.global_transform).origin
		for q in mi.mesh.get_surface_count():
			var v: PackedVector3Array = mi.mesh.surface_get_arrays(q)[Mesh.ARRAY_VERTEX]
			for i in range(0, v.size(), maxi(v.size() / 150, 1)):
				var c := x * v[i] + o
				var h := 0 if c.z < 0.0 else 1
				if c.y < low[h]:
					low[h] = c.y
					at[h] = c.z
	var pitch := atan2(low[0] - low[1], at[1] - at[0]) * -1.0
	var t := Basis(Vector3.RIGHT, pitch)
	var down := minf((t * Vector3(0, low[0], at[0])).y, (t * Vector3(0, low[1], at[1])).y)
	return Transform3D(t * over, Vector3(0, -down, 0))


func _show_step() -> void:
	super()
	_pump.visible = false


## It says so from the start: there's one tube.
func _again() -> bool:
	return bool(s["thorn"])


## Down on your knees at something: [feet, facing, eyes] for work at `p` (heights from the ground), you on its
## `side` (level, toward you), your eyes just out past your collar. As Walker._pose bends you: the lower the
## work the further down you go, and your shins are on the ground (feet.y: how far they're under it).
static func down_at(p: Vector3, side: Vector3, far := 0.60) -> Array:
	var low := clampf((1.0 - p.y) / 0.62, 0.0, 1.0)
	var bend := lerpf(0.28, 0.66, low)
	var sink := 0.20 * low
	var up := lerpf(0.93, 0.47, low) + (Rider.L_TORSO + 0.14) * cos(bend) - sink
	var on := (Rider.L_TORSO + 0.14) * sin(bend) - 0.10 * low + 0.09
	var feet := Vector3(p.x, 0, p.z) + side * far
	return [feet - Vector3.UP * sink, -side, feet - side * on + Vector3.UP * (up + 0.08)]


func _place_you() -> void:
	var w := world.foot.walker
	var on_bike := step() in ["off", "back", "fix", "done"]
	var to := _at_bike if on_bike else _at_wheel
	var moved := not global_transform.is_equal_approx(to)
	global_transform = to
	_mini.visible = step() == "air"
	_mini.position = AXLE + CareerWheel.dir(0.0) * 0.262
	var flat := _at_bike if on_bike else _by_wheel        # (level, on the ground: where you're put in)
	_tube_b.global_transform = _by_wheel * Transform3D(Basis(), Vector3(0.62, 0.005, 0.10))
	var at := Vector3.ZERO
	var face := Vector3(0, 0, 1)
	match step():
		"fix", "done":
			if fix == null:
				return
			var p := fix.place()
			at = p[0]
			face = p[1]
			_view = [p[2], p[3], p[4]]
		"off", "back":
			var k := down_at(_hub + Vector3(0.07, 0, 0.02), Vector3.RIGHT, 0.56)
			at = k[0]
			face = k[1]
			_view = [k[2] + Vector3(0, 0, 0.06), _hub + Vector3(0.03, 0.0, 0), 58.0]
		"air":
			var k := down_at(Vector3(0, LOW, 0), Vector3(0, 0, -1), 0.60)
			at = k[0]
			_view = [_in(flat * (k[2] as Vector3)) + Vector3(-0.06, 0, 0), AXLE + Vector3(0.0, 0.14, -0.10), 60.0]
		_:
			var k := down_at(Vector3(0, LOW, 0), Vector3(0, 0, -1), 0.55)
			at = k[0]
			_view = [_in(flat * ((k[2] as Vector3) + Vector3(0, 0.08, -0.04))), AXLE + Vector3(0, 0.0, 0), 64.0]
	var stand := flat * Vector3(at.x, 0, at.z)
	var up := world.foot._floor(stand) + 0.02 - stand.y       # (it's not level)
	_view[0] = _in(global_transform * (_view[0] as Vector3) + Vector3.UP * up)
	stand.y += up + at.y
	w.place(Transform3D(Basis.looking_at(flat.basis * face), stand))
	w.stoop = 0.0
	var look := to * (_view[1] as Vector3) + Vector3.UP * at.y
	w.work = {"kind": "", "hand": look, "hold": look}      # (down on your knees, as low as what you're at)
	_no_chest(fix == null or not fix.has_method("lean_on"))        # (standing up it isn't in the way)
	if moved:                                     # (it's dark: be there)
		_eye = _view[0]
		_look = _view[1]


## Your own chest isn't in the way of what you're looking down at: the front of your shirt isn't drawn (its
## sleeves are, and your shadow's whole).
func _no_chest(on: bool) -> void:
	var skin := world.foot.walker.skin
	if on == not _shirt.is_empty():
		return
	if not on:
		for g: Array in _shirt:
			if is_instance_valid(g[0]):
				(g[0] as MeshInstance3D).set_surface_override_material(g[1], g[2])
		_shirt = []
		if is_instance_valid(_shade):
			_shade.queue_free()
		_shade = null
		return
	var body := skin.mesh_instance
	_shade = MeshInstance3D.new()
	_shade.mesh = body.mesh
	_shade.skin = body.skin
	_shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	skin.skeleton.add_child(_shade)
	_shade.skeleton = NodePath("..")
	for i in body.mesh.get_surface_count():
		var m := body.get_active_material(i) as ShaderMaterial
		if m == null or not m.shader.code.contains("void fragment() {") or not m.shader.code.contains("a part id in UV2.y"):
			continue
		if _bare == null:                         # (garage_cloth.gdshader: part 0 is the front and back of a shirt)
			_bare = Shader.new()
			_bare.code = m.shader.code.replace("void fragment() {", "void fragment() {\n\tif (UV2.y < 0.5) { discard; }")
		var c := m.duplicate() as ShaderMaterial
		c.shader = _bare
		_shirt.append([body, i, body.get_surface_override_material(i)])
		body.set_surface_override_material(i, c)


## The little pump: more of it, less each time.
func _air(_dt: float) -> void:
	var by := pump()
	if by > 0.0:
		_psi += by * lerpf(2.8, 1.9, _psi / FULL)
		if _rod > 0.12 and _snd_ready("pump", 0.40):
			_play("pump", lerpf(1.15, 1.6, _psi / FULL))
	_wheel.set_air(clampf(_psi / FULL, 0.0, 1.0))
	_mini_rod.position.z = 0.095 * _rod
	var m := _mini.position + Vector3(0, 0.004, 0)
	_hands(CareerHands.on_bar(0, "grip", m + Vector3(0, 0, -0.035), Vector3(0, 0, -1), Vector3(-0.9, 0.25, 0.4), Vector3(0, -1, 0)), "grip", "mini_l",
		CareerHands.on_bar(1, "grip", m + Vector3(0, 0, -0.215 + _mini_rod.position.z), Vector3(0, 0, -1), Vector3(0.8, 0.35, 0.5), Vector3(0, -1, 0)), "grip", "mini_r")
	if _psi < FULL or _busy_t > 0.0:
		return
	_play("knock")
	_busy_t = 1.0
	await get_tree().create_timer(0.35).timeout
	await _dip(func() -> void:
		s["step"] = "back"
		_psi = 0.0
		_wheel.visible = false
		_tube_b.visible = false
		shop._wheel.visible = true
		_rear().visible = true
		_go("back"))


func _process(dt: float) -> void:
	if busy and not world.foot.active:            # (you've been put on it somewhere else)
		_wheels_back()
		_bike = null
		if fix:
			fix.away()
		_clear()
	if _bike and not is_nan(_turned_by):
		world.bike._cranks.basis = Basis(Vector3.RIGHT, _turned_by)
	if busy:
		super(dt)


func _seen_to(_dt: float) -> void:
	pass


func leave() -> void:
	var was := busy
	super()
	if was:
		var w := world.foot.walker
		w.work = {}
		_no_chest(false)
		w.set_physics_process(true)
		w.first_person = not _third
		_mini.visible = false


func _finish() -> void:
	var job := str(s["job"])
	var d := world.bike.damage
	if fix:
		fix.finish()
	else:
		d.fix("tire_" + str(s["wheel"]))
	pack.spend(job)
	await get_tree().create_timer(0.5).timeout
	await _dip(func() -> void:
		_on_its_wheels()
		_clear())
	leave()
	Career.event("part_repaired", {"job": job, "trail": true})
	done.emit(job, 1)
	if Career.instance:
		Career.instance.save()


## It broke in your hands: no more to be done here.
func give_up() -> void:
	leave()


func _on_its_wheels() -> void:
	var b := world.bike
	if _bike != b:
		return
	_wheels_back()
	b.global_transform = _stood
	world.foot._yaw = _stood_yaw
	world.foot._stand(CareerFoot.LEAN)
	b.reset_physics_interpolation()
	world.foot.bike_held = false
	_bike = null
	var w := world.foot.walker                    # (up off your heels, beside it)
	var left := Basis(Vector3.UP, _stood_yaw) * Vector3.LEFT
	var at := b.global_position + left * 0.85
	at.y = world.foot._floor(at)
	w.place(Transform3D(Basis.looking_at(-left), at + Vector3.UP * 0.02))


## Part of the bike in your hand: everything `id` (BikeParts) within `reach` of a point, on a pivot there to
## turn as you like; the bike's own isn't drawn meanwhile. (Same mesh, everything else on it left out.)
func lift_out(id: String, near: Vector3, reach: float, pivot: Vector3, to: Node3D) -> Node3D:
	if _nothing == null:
		_nothing = ShaderMaterial.new()
		_nothing.shader = Shader.new()
		_nothing.shader.code = "shader_type spatial;\nvoid fragment() { discard; }"
	var out := Node3D.new()
	to.add_child(out)
	out.global_transform = _x() * Transform3D(Basis(), pivot)
	var n := BikeParts.number(id)
	for mi: MeshInstance3D in world.bike._v10.find_children("*", "MeshInstance3D", true, false):
		var nums: PackedInt32Array = mi.mesh.get_meta("bike_parts", PackedInt32Array()) if mi.mesh else PackedInt32Array()
		for q in nums.size():
			if nums[q] != n or _middle(mi, q).distance_to(near) > reach:
				continue
			var m := MeshInstance3D.new()
			m.mesh = mi.mesh
			m.layers = mi.layers
			for i in mi.mesh.get_surface_count():
				m.set_surface_override_material(i, mi.get_active_material(i) if i == q else _nothing)
			out.add_child(m)
			m.global_transform = mi.global_transform
			_gone.append([mi, q, mi.get_surface_override_material(q)])
	for g: Array in _gone:
		(g[0] as MeshInstance3D).set_surface_override_material(g[1], _nothing)
	return out


func put_back() -> void:
	for g: Array in _gone:
		if is_instance_valid(g[0]):
			(g[0] as MeshInstance3D).set_surface_override_material(g[1], g[2])
	_gone = []


func _middle(mi: MeshInstance3D, q: int) -> Vector3:
	var v: PackedVector3Array = mi.mesh.surface_get_arrays(q)[Mesh.ARRAY_VERTEX]
	var box := AABB(v[0], Vector3.ZERO)
	for i in range(0, v.size(), maxi(v.size() / 100, 1)):
		box = box.expand(v[i])
	return _in(mi.global_transform * box.get_center())


func _clear() -> void:
	put_back()
	if _bike:
		_wheels_back()
	world.foot.bike_held = false
	if fix:
		fix.queue_free()
	fix = null
	_bike = null
	s = {}
	for n: Node3D in [_wheel, _tube_b, _shard, _lever, _pads, _key, _gauge, _pump, _mini]:
		n.visible = false
	for i in CareerWheel.N:
		_wheel.side[i] = 0.0
		_wheel.open[i] = 0.0
	_wheel.show_now()
	if shop._wheel:
		shop._wheel.visible = true


## A sound where you're standing (nothing's laid out).
func _play_here(id: String) -> void:
	var p: AudioStreamPlayer3D = _snd[id]
	p.global_position = world.where() + Vector3.UP
	p.play()
