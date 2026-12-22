class_name CareerCheck
extends Node
## Plays chapter 1 by itself and takes screenshots (career/PLAN.md, Track A's test start):
##   Godot --path . -- --career --career-check <dir> [--fast]
## A fresh career each run (the save is erased first). It answers whatever the story waits for:
## the world's events (as F10 does), the handle, the choice, the post screen; it presses Enter
## through spoken lines when --fast. Shots: <dir>/NN_<what>.png at the moments worth looking at.
## Prints "CAREER CHECK: beat N" as each beat starts and "CAREER CHECK: DONE" (then quits).

var story: CareerStory
var phone: CareerPhone
var dir := ""
var fast := false
var _n := 0
var _shot_at := {}                 # what -> done


static func wanted() -> bool:
	return OS.get_cmdline_user_args().has("--career-check")


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var i := a.find("--career-check")
	dir = a[i + 1] if i + 1 < a.size() and not a[i + 1].begins_with("--") else "user://career_check"
	DirAccess.make_dir_recursive_absolute(dir)
	fast = a.has("--fast")
	story.chapter_ended.connect(func() -> void:
		await _shot("end")
		if a.has("--phone-tour"):          # every app, as the chapter leaves them
			for app_id: String in ["home", "messages", "clips", "bank", "store", "board"]:
				phone.open_app(app_id)
				await get_tree().create_timer(0.8).timeout
				await _shot("phone_" + app_id)
		print("CAREER CHECK: DONE")
		get_tree().quit())
	_drive()


## `--beat n`: start at beat n (and stop after it), with what the beats before it leave behind.
static func seed_beat(c: Career) -> void:
	var a := OS.get_cmdline_user_args()
	if not wanted() or not a.has("--beat"):
		return
	c.beat = int(a[a.find("--beat") + 1])
	c.handle = "pinecone_rider"
	if c.beat > 1:
		c.flags = {"lip": "wet" if c.beat == 2 else ("rutted" if c.beat < 5 else "rebuilt"), "wheel": "ok", "rope": c.beat in [3, 4], "evan_at": "pit" if c.beat == 5 else "",
			"evening": c.beat == 2 or c.beat == 3, "day": "Thursday, April 4" if c.beat > 4 else "Tuesday, April 2", "time": "4:12" if c.beat > 4 else "7:48"}
	if c.beat > 2:
		c.money = 292
	if a.has("--step"):                # quit partway and come back
		c.flags["step"] = a[a.find("--step") + 1]
		if c.beat == 2:
			c.flags.merge({"lip": "rutted", "wheel": "bent"}, true)
		if c.beat == 4:
			c.flags.merge({"evening": false, "day": "Thursday, April 4", "time": "4:12", "has_shovel": true, "dig_cuts": 3, "dig_layers": [0.5]}, true)


# ------------------------------------------------------------------ --real: do it, don't fake it

var _real := false
var _doing := false
var _was_dry := false
var _main: Node
var _t0 := 0


func _log(t: String) -> void:
	print("REAL %5.1f  %s" % [(Time.get_ticks_msec() - _t0) / 1000.0, t])


func _tick(s := 0.0) -> void:
	if s > 0.0:
		await get_tree().create_timer(s).timeout
	else:
		await get_tree().physics_frame


## Whatever the story waits for, done the way a player does it (only the long roads are skipped).
func _really(w: Array) -> void:
	_doing = true
	var world: CareerWorld = _main.career_world
	var what := str(w[0])
	var arg := str((w[1] as Dictionary).get("place", (w[1] as Dictionary).get("id", (w[1] as Dictionary).get("thing", ""))))
	_log("the story waits for %s %s; marker goal '%s'" % [what, arg, world.route.goal])
	await _tick(0.5)
	while world.busy():
		await _tick(0.1)
	match what + ":" + arg:
		"arrived:home" when OS.get_cmdline_user_args().has("--far"): await _ride_far(60.0)
		"arrived:pit" when OS.get_cmdline_user_args().has("--far"): await _ride_far(90.0)
		"arrived:unit9" when OS.get_cmdline_user_args().has("--far"): await _ride_far(100.0)
		"arrived:pit": await _ride_in(Vector3(-20.0, 0, 157.0), Vector3(-4.0, 0, 134.0), 60.0)
		"arrived:unit9": await _ride_in(Vector3(68.0, 0, -132.0), Vector3(86.0, 0, -172.0), 40.0)
		"arrived:home":
			await _ride_in(Vector3(-191.8, 0, 18.0), Vector3(-191.8, 0, -10.0), 6.0)
			for k in 200:                      # stop, get off, push it the rest
				_press("brake", 1.0)
				await _tick()
				if world.foot.can_get_off():
					break
			_let_go()
			world.foot.interact()
			await _tick(0.4)
			world.foot.toggle_push()
			await _tick(0.6)
			_log("pushing: %s, beside the bike at %s" % [world.foot.pushing, world.foot.walker.global_position])
			await _walk(Vector3(-191.6, 0, -8.0), 0.5, 20.0)
			await _shot("pushing")
			await _walk(Vector3(-192.0, 0, -29.0), 0.5, 20.0)
			await _tick(0.6)
			_log("home on foot: %s" % ("there" if story.waiting_for.is_empty() else "NOT THERE"))
		"used:home_door":
			var h := CareerMap.lot("home")
			await _on_foot_at(h * Vector3(-3.3, 0, -11.0))
			await _walk(h * Vector3(-3.3, 0, -8.4), 0.3)
			await _shot("home_door")
			await _walk(h * Vector3(-3.3, 0, -6.0), 0.25)
			await _walk(h * Vector3(-3.2, 0, -3.8), 0.3)
			await _shot("home_in")
			_log("inside: %s" % (world.home as CareerHome).inside(world.where()))
		"used:bed":
			var h := CareerMap.lot("home")
			for p: Vector3 in [Vector3(-2.6, 0, -2.9), Vector3(0.1, 0, -0.9), Vector3(2.08, 0, 0.3), Vector3(2.08, 0, 2.1), Vector3(3.0, 0, 3.3)]:
				await _walk(h * p, 0.25)
			await _shot("bedroom")
			_log("prompt: %s" % world.foot.target.get("label", "nothing"))
			await _key(KEY_E)
		"arrived:shop":
			var x := CareerMap.lot("shop")
			await _on_foot_at(x * Vector3(1.0, 0, -9.6))
			await _shot("shop_front_b%d" % story.career.beat)
			await _walk(x * Vector3(3.2, 0, -7.6), 0.3)
			await _tick(0.6)
			await _walk(x * Vector3(3.0, 0, -4.6), 0.4)
			_log("inside: %s, place '%s'" % [world.shop.inside(world.where()), story.career.place])
			await _walk(x * Vector3(1.2, 0, -1.6), 0.4)
			await _shot("shop_in_b%d" % story.career.beat)
		"stepdown_hit_wet:": await _ride_line(CareerPit, 0.0)
		"line_cleared:pit_line": await _ride_line(CareerPit, 0.0)
		"line_cleared:unit9": await _ride_line(CareerUnit9, 1.0)
		"dig_done:": await _dig()
	await _tick(0.3)
	_doing = false


var _why := ""
var _sp_was := 0.0
func _note_crash(r: String) -> void:
	_why = r


## All the way from where the story puts you, at a rider's pace, with a look at Lucas as you go.
func _ride_far(secs: float) -> void:
	var b: Bike = _main.bike
	var world: CareerWorld = _main.career_world
	var bud := (world.people as CareerPeople).buddy
	var pts := CareerBuddy._road(-40.0)
	pts.append_array(CareerMap.line(CareerMap.WOODS))
	if story.career.beat == 2:
		pts = CareerMap.line(CareerLand.CLIMB)
	elif story.career.beat == 4:
		pts = CareerMap.line(CareerMap.ROAD)
		pts.append_array(CareerMap.line(CareerMap.WOODS))
	elif story.career.beat == 5:
		pts = PackedVector3Array()
		var j := CareerPit.jump("pit_stepdown")           # round the step-down, then the climb
		var s := float(j["foot"]) - 6.0
		while s < float(j["knuckle"]) + 12.0:
			var q := CareerPit.at(s, -1.0 + 10.2 * smoothstep(float(j["foot"]) - 5.0, float(j["foot"]) + 4.0, s))
			pts.append(Vector3(q.x, 0, q.y))
			s += 1.0
		var into := false                                  # (onto the climb in its turn, not back across the run-out)
		for c in CareerMap.line(CareerLand.CLIMB):
			into = into or c.z < -116.5
			if into:
				pts.append(c)
		pts.append_array(CareerMap.line(CareerLand.rim()))
	var t1 := 0.0
	var n := 0
	var hop := world.hopped
	var leg := world.waits_what()
	while not story.waiting_for.is_empty() and world.waits_what() == leg and t1 < secs:
		if world.busy() or world.hopped != hop:
			if world.hopped != hop:
				hop = world.hopped
				_log("%.0f s: hop to '%s' at %s" % [t1, hop, b.global_position])
			_let_go()
		else:
			var in_pit := CareerPit._outside(b.global_position.x, b.global_position.z) <= 0.0
			_steer_along(pts, 6.0, 5.5 if story.career.beat == 2 or in_pit else 8.5)    # (home on a bent wheel, and round the step-down's brushy side: steady)
		if not b.is_connected("crashed", _note_crash): b.crashed.connect(_note_crash)
		if not b.is_crashed: _sp_was = b.speed
		await _tick()
		t1 += get_physics_process_delta_time()
		if t1 > 2.0 + n * 4.5:
			n += 1
			_log("%.0f s: you %.1f m/s, lucas %s %.1f m/s, %.1f m from you, mud %.2f (wet %.2f)" % [t1, b.speed, bud.job, bud.speed, bud.where().distance_to(b.global_position), WeatherFx.mud, WeatherGround.wet])
			await _shot("far%d_b%d" % [n, story.career.beat])
			await _look_at_him("him%d_b%d" % [n, story.career.beat])
		if story.career.beat == 4 and CareerPit._outside(b.global_position.x, b.global_position.z) <= 0.0:
			break
		if b.is_crashed:
			_log("CRASHED on the way at %s: %s (speed was %.1f)" % [b.global_position, _why, _sp_was])
			break
	_let_go()
	_log("rode it all: %s, %.1f s" % ["there" if story.waiting_for.is_empty() or world.waits_what() != leg else "NOT THERE", t1])


## A picture of Lucas from beside him.
func _look_at_him(what: String) -> void:
	var world: CareerWorld = _main.career_world
	var bud := (world.people as CareerPeople).buddy
	if not bud.here:
		return
	var was := get_viewport().get_camera_3d()
	var cam := Camera3D.new()
	cam.fov = 45.0
	add_child(cam)
	var at := bud.where()
	var f := Basis(Vector3.UP, bud._yaw)
	cam.look_at_from_position(at + f * Vector3(2.6, 0.9, -2.2), at + Vector3(0, 0.35, 0))
	cam.make_current()
	await RenderingServer.frame_post_draw
	await _shot(what)
	if is_instance_valid(was):
		was.make_current()
	cam.queue_free()


func _ride_in(from: Vector3, to: Vector3, secs: float) -> void:
	var b: Bike = _main.bike
	var t: Terrain = _main.terrain
	from.y = t.get_height(from.x, from.z)
	var f := (to - from) * Vector3(1, 0, 1)
	_main._place_bike(Transform3D(Basis.looking_at(f.normalized()), from), f.normalized() * 3.0)
	var pts := CareerMap.line(CareerMap.WOODS)
	pts.append_array(CareerMap.line(CareerLand.rim()))
	if from.x < -150.0:
		pts = PackedVector3Array()
		for k in 15:
			pts.append(from.lerp(to, k / 14.0))
	var t1 := 0.0
	while not story.waiting_for.is_empty() and t1 < secs:
		_steer_along(pts, 5.0, 5.5)
		await _tick()
		t1 += get_physics_process_delta_time()
		if b.is_crashed:
			_log("CRASHED on the way at %s" % b.global_position)
			break
	_let_go()
	if not story.waiting_for.is_empty():
		await _shot("stuck_b%d" % story.career.beat)
	_log("wheel %.2f, frozen %s, speed %.1f, on foot %s, busy %s" % [_main.career_world.state["wheel"], b.freeze, b.speed, _main.career_world.foot.active, _main.career_world.busy()])
	_log("rode in: %s after %.1f s at %s" % ["there" if story.waiting_for.is_empty() else "NOT THERE", t1, b.global_position])


## Steer the bike along points: at a point `ahead` m on, no faster than `top` m/s.
func _steer_along(pts: PackedVector3Array, ahead: float, top: float) -> void:
	var b: Bike = _main.bike
	var p := b.global_position
	var best := 0
	for k in pts.size():
		if Vector2(pts[k].x - p.x, pts[k].z - p.z).length() < Vector2(pts[best].x - p.x, pts[best].z - p.z).length():
			best = k
	var f := -b.global_basis.z
	var k := mini(best + 1, pts.size() - 1)
	while k < pts.size() - 1 and Vector2(pts[k].x - p.x, pts[k].z - p.z).length() < ahead:
		k += 1
	var to := pts[k] - p
	var off := wrapf(atan2(-to.x, -to.z) - atan2(-f.x, -f.z), -PI, PI)
	_press("steer_left", clampf(off * 1.6, 0.0, 1.0))
	_press("steer_right", clampf(-off * 1.6, 0.0, 1.0))
	_press("throttle", 1.0 if b.speed < top else 0.0)
	_press("brake", (0.9 if b.speed > top + 4.0 and story.career.beat == 2 else 0.5) if b.speed > top + 2.0 else 0.0)   # (off the wet step-down, hot: brake before the turn)


func _press(a: String, k: float) -> void:
	if k > 0.02:
		Input.action_press(a, k)
	else:
		Input.action_release(a)


func _let_go() -> void:
	for a in ["steer_left", "steer_right", "throttle", "brake"]:
		Input.action_release(a)


func _on_foot_at(p: Vector3) -> void:
	var world: CareerWorld = _main.career_world
	p.y = _main.terrain.get_height(p.x, p.z)
	_main._place_bike(Transform3D(Basis(Vector3.UP, 0.0), p), Vector3.ZERO)
	for k in 90:
		await _tick()
		if world.foot.can_get_off() and k > 40:
			break
	_log("can get off: %s (speed %.2f)" % [world.foot.can_get_off(), _main.bike.speed])
	world.foot.interact()
	await _tick(0.3)


func _walk(to: Vector3, near: float, secs := 12.0) -> bool:
	var w: Walker = _main.career_world.foot.walker
	w.auto = true
	var t1 := 0.0
	var d := INF
	while t1 < secs:
		var v := (to - w.global_position) * Vector3(1, 0, 1)
		d = v.length()
		if d < near:
			break
		w.yaw = atan2(-v.x, -v.z)
		w.auto_move = Vector2(0, -1)
		w.auto_run = d > 6.0
		await _tick()
		t1 += get_physics_process_delta_time()
	w.auto_move = Vector2.ZERO
	await _tick(0.15)
	if d >= near:
		_log("STUCK walking to %s: at %s, %.1f m off" % [to, w.global_position, d])
	return d < near


func _ride_line(line: GDScript, throttle: float) -> void:
	var b: Bike = _main.bike
	for go in 4:
		_main.terrain.editor_data["home"] = line.home()
		_main.reset_bike()
		b.linear_velocity = -b.global_basis.z * 1.6
		var t1 := 0.0
		var down := 0.0
		var shot := false
		while t1 < 45.0 and not story.waiting_for.is_empty() and down < 1.2:
			var s: float = line.s_of(b.global_position)
			_press("throttle", throttle if b.grounded[1] and s < 250.0 else 0.0)
			# keep to the middle, on the ground only
			var mid: Vector2 = line.at(s + 9.0, 0.0)
			var to := mid - Vector2(b.global_position.x, b.global_position.z)
			var f := -b.global_basis.z
			var off := wrapf(atan2(-to.x, -to.y) - atan2(-f.x, -f.z), -PI, PI) if b.grounded[0] and b.grounded[1] else 0.0
			_press("steer_left", clampf(off * 1.2, 0.0, 0.5))
			_press("steer_right", clampf(-off * 1.2, 0.0, 0.5))
			if not shot and t1 > 9.0:
				shot = true
				await _shot("ride_b%d" % story.career.beat)
			await _tick()
			t1 += get_physics_process_delta_time()
			down += get_physics_process_delta_time() if b.is_crashed else 0.0
		_let_go()
		_log("clip frames %d" % _main.career_world.clip._ring.size())
		_log("ride %d: %s in %.1f s at s %.0f" % [go + 1, "done" if story.waiting_for.is_empty() else ("CRASHED" if down > 0.0 else "not yet"), t1, line.s_of(b.global_position)])
		if story.waiting_for.is_empty():
			return


## A key, really pressed: through main and the prompts, like yours.
func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		await _tick(0.05)


func _dig() -> void:
	var world: CareerWorld = _main.career_world
	var dig := world.dig
	var lip := float(CareerPit.jump("pit_stepdown")["lip"])
	var a := CareerPit.at(lip - 4.5, -2.6)
	if OS.get_cmdline_user_args().has("--far"):
		if world.foot.active:
			var x := CareerMap.lot("shop")
			await _walk(x * Vector3(3.2, 0, -5.4), 0.3)
			await _walk(x * Vector3(3.2, 0, -8.2), 0.3)
			await _walk(_main.bike.global_position, 1.2, 25.0)
			await _key(KEY_E)
			await _tick(1.5)
		_log("on the bike: %s" % (not world.foot.active))
		await _ride_far(70.0)
	await _on_foot_at(Vector3(a.x, 0, a.y))
	await _shot("dig_start")
	var last := ""
	var dry := OS.get_cmdline_user_args().has("--dry") and not _was_dry       # get it wrong first: a layer packed too dry
	var lazy := OS.get_cmdline_user_args().has("--lazy")      # stand at the lip and press E, whatever it says
	if not dig.bucket == "" or lazy:
		await _walk(dig._bucket.global_position, 1.0)
		await _key(KEY_E)
		_log("took the bucket first: '%s'" % dig.bucket)
	if OS.get_cmdline_user_args().has("--water"):             # dirt that's dried right out
		dig.damp = 0.2
	for n in 90:
		if story.waiting_for.is_empty() or dig.rolls > 0:
			break
		while dig._anim != "":
			await _tick(0.05)
		var o := dig.objective() + " (damp %.2f)" % dig.damp
		if dig.objective() != last:
			last = dig.objective()
			_log(o)
			if n == 5:
				await _shot("dig_mid")
		if dig.cuts < CareerDig.CUTS or dig.soft or dig.loose:
			await _walk(dig._spot, 1.5)
			await _key(KEY_E)
		elif lazy and dig.layers.size() < CareerDig.LAYERS:
			await _walk(dig._spot, 1.5)
			_log("prompt at the lip: %s  (walker %s, spot %s, going %.1f, locked %s, anim '%s', bucket '%s')" % [world.foot.target.get("label", "nothing"), world.foot.walker.global_position, dig._spot, dig._going, world.foot.locked, dig._anim, dig.bucket])
			if dig.damp > CareerDig.WET and dig._told == "wet":
				await _tick(3.0)
			await _key(KEY_E)
			await _tick(0.2)
			while dig._going >= 0.0:
				await _tick(0.05)
		elif dig.layers.size() < CareerDig.LAYERS:
			await _walk(dig._pile_at, 1.55)
			if dry:
				dig.damp = 0.60
			if dig.damp > CareerDig.WET:
				await _key(KEY_F)
				await _tick(1.2)
				await _shot("squeeze_wet")
				await _tick(1.6)
				if dig.damp > CareerDig.WET + 0.06:
					await _tick((dig.damp - CareerDig.WET) / CareerDig.SUN)
			elif dry:
				dry = false
				_was_dry = true
				dig.damp = 0.30
				await _key(KEY_E)
				await _tick(1.6)
				dig.damp = 0.60              # (the water trip is tried once, below)
			elif dig.damp < CareerDig.DRY + 0.03:
				await _walk(dig._bucket.global_position, 1.0)
				await _key(KEY_E)
				await _tick(0.2)
				var full := await _walk(dig._seep, 2.4, 30.0)
				await _key(KEY_E)
				await _tick(0.2)
				await _shot("bucket_full")
				_log("bucket %s, walked to the seep: %s" % [dig.bucket, full])
				await _walk(dig._pile_at, 1.5, 30.0)
				await _key(KEY_E)
			else:
				await _key(KEY_E)
		else:
			break
		await _tick(0.25)
	await _shot("dig_packed")
	_log("layers %s, rope %s" % [dig.layers, world.state["rope"]])
	# the test rolls: on the bike, slowly up it and back, three times
	for go in 6:
		if story.waiting_for.is_empty() or dig.soft:
			break
		var q := CareerPit.at(lip - 6.5, dig._lat)
		var p := Vector3(q.x, _main.terrain.get_height(q.x, q.y), q.y)
		_main._place_bike(Transform3D(Basis(), p), Vector3(0, 0, -2.6))
		for k in 330:
			_press("throttle", 1.0 if _main.bike.speed < 2.6 else 0.0)
			await _tick()
			if dig.rolls > go or dig.soft or CareerPit.s_of(_main.bike.global_position) > lip - 0.8:
				break
		_let_go()
		_log("test roll %d: rolls %d, soft %s, speed %.1f" % [go + 1, dig.rolls, dig.soft, _main.bike.speed])
		await _tick(0.2)
	if dig.soft:
		await _dig()


func _drive() -> void:
	var args := OS.get_cmdline_user_args()
	_real = args.has("--real")
	_main = get_parent()
	_t0 = Time.get_ticks_msec()
	var only := int(args[args.find("--beat") + 1]) if args.has("--beat") else 0
	if _real and args.has("--nofps"):
		Engine.max_fps = 60
	var beat := 0
	var idle := 0.0
	while true:
		await get_tree().create_timer(0.25).timeout
		var c := story.career
		if only > 0 and c.beat > only:
			await _shot("end")
			print("CAREER CHECK: DONE beat %d, money %d, posts %d" % [only, c.money, c.posts.size()])
			get_tree().quit()
			return
		if c.beat != beat and c.beat <= CareerStory.BEATS:
			beat = c.beat
			print("CAREER CHECK: beat %d" % beat)
			await _shot("beat%d_start" % beat)
		var handle := get_tree().root.find_child("HandleEdit", true, false) as LineEdit
		if handle:
			await _shot("handle")
			handle.text = "pinecone_rider"
			handle.text_submitted.emit(handle.text)
			continue
		if phone.is_open and phone.app == "review":
			await _shot("review_b%d" % beat)
			phone.reviewed.emit()
			continue
		if phone.is_open and phone.app == "post":
			await _shot("post_screen_b%d" % beat)
			var ed := phone.get("_caption") as LineEdit
			ed.text = "first try" if beat == 3 else "unit nine."
			phone.call("_post_pressed")
			await get_tree().create_timer(3.0).timeout
			await _shot("clips_b%d" % beat)
			continue
		var choice := story.talk.get("_choices") as VBoxContainer
		if choice.get_child_count() > 0:
			await _shot("choice_b%d" % beat)
			(choice.get_child(0) as Button).pressed.emit()
			continue
		if _real and not (story.talk.get("_box") as Control).visible and not story.waiting_for.is_empty():
			if not _doing:
				_really(story.waiting_for.duplicate())
			continue
		if not (story.talk.get("_box") as Control).visible and not story.waiting_for.is_empty():
			idle += 0.25
			if idle > (0.5 if fast else 2.0):
				idle = 0.0
				var w := story.waiting_for
				await _shot("wait_%s_b%d" % [str(w[0]) + ("_" + str(w[1].get("place", w[1].get("id", ""))) if not w[1].is_empty() else ""), beat])
				Career.event(w[0], w[1])
		else:
			idle = 0.0
			if (story.talk.get("_box") as Control).visible:
				await _shot("line_b%d" % beat)
				if fast:
					var e := InputEventKey.new()
					e.physical_keycode = KEY_ENTER
					e.pressed = true
					Input.parse_input_event(e)


## One screenshot per name (the first time it happens).
func _shot(what: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _shot_at.has(what):
		return
	_shot_at[what] = true
	await RenderingServer.frame_post_draw
	_n += 1
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png(dir.path_join("%02d_%s.png" % [_n, what]))
