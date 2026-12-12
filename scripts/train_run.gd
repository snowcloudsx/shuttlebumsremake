class_name TrainRun
extends Node
## Trains: a party of riders in the same online room who ride a run together (the server keeps
## the party: server/mp_server.py, "Trains"). Made and run from the chat: /train create,
## /train invite <name>, /train accept ... (NetHud.command).
##
## A run: the leader resets (R / Y, /train start or a start flag from the wheel) and everyone is
## put at the leader's start. The leader goes at once, the next rider `gap` seconds later, and
## so on in join order; until your turn the bike waits at the start. Crashing (or stopping for a
## while) puts you "down": the camera then follows someone still riding (steer to switch). Nobody
## resets until everyone is down; then the leader's reset starts the next run.

const STOP_SPEED := 0.8           # m/s: slower than this ...
const STOP_FOR := 6.0             # ... for this long (after the first few seconds) counts as down
const SPECTATE_AFTER := 1.5       # seconds of your own crash before following someone else

var main: Node                    # main.gd: bike, cam, net, hud, train_place(), train_start_spec()

var id := 0                       # 0: not in a train
var leader := 0                   # slots
var members: Array = []
var gap := 1.0
var run := 0
var running := false
var down: Array = []

var _xf := Transform3D()          # this run's start
var _v := Vector3.ZERO
var _go_at := -1.0                # msec when this rider's turn comes; -1 none pending
var _rode_t := 0.0                # seconds since this rider set off
var _slow_t := 0.0
var _down_at := -1.0              # msec this rider went down this run
var _watch := 0                   # slot being spectated
var _layer: CanvasLayer
var _banner: Label
var _status: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_layer = CanvasLayer.new()
	_layer.layer = 4
	add_child(_layer)
	_banner = _label(26)
	_banner.anchor_left = 0.5
	_banner.anchor_right = 0.5
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.offset_top = 150
	_status = _label(15)
	_status.anchor_left = 1.0
	_status.anchor_right = 1.0
	_status.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.offset_right = -16
	_status.offset_top = 50
	main.net.train_msg.connect(_on_msg)
	main.bike.crashed.connect(func(_r: String) -> void: _go_down())


func _label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(l)
	return l


# ------------------------------------------------------------------ state

func active() -> bool:
	return id != 0


func is_leader() -> bool:
	return id != 0 and leader == main.net.you


func is_down() -> bool:
	return down.has(main.net.you)


## In a run that hasn't ended: the train decides when you reset.
func in_run() -> bool:
	return id != 0 and running


func name_of(slot: int) -> String:
	if slot == main.net.you:
		return Account.user_name
	var p: Dictionary = main.net.players.get(slot, {})
	return str(p.get("name", "rider %d" % slot))


func _on_msg(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"train":
			var was := id
			id = int(msg.get("id", 0))
			if id == 0:
				_clear()
				return
			leader = int(msg.get("leader", 0))
			members = msg.get("members", [])
			gap = float(msg.get("gap", 1.0))
			run = int(msg.get("run", 0))
			down = msg.get("down", [])
			var was_running := running
			running = bool(msg.get("running", false))
			if was == 0:
				_note("You're in %s's train. %s" % [name_of(leader),
						"Reset (R / Y) to start a run" if is_leader() else "Wait for the leader to start a run"])
			if was_running and not running:
				_end_watch()
		"train_go":
			_on_go(msg)
		"train_invite":
			_note("%s invited you to their train: /train accept or /train decline" % msg.get("name", "A rider"))
		"train_note":
			_note(str(msg.get("text", "")))


func _clear() -> void:
	var was_waiting := _go_at >= 0.0
	id = 0
	leader = 0
	members = []
	running = false
	down = []
	_go_at = -1.0
	_down_at = -1.0
	_end_watch()
	if was_waiting:
		main.bike.freeze = false


func _note(text: String) -> void:
	if main.net_hud:
		main.net_hud.add_note(text)


func send(op: String, extra := {}) -> void:
	var m := {"t": "train", "op": op}
	m.merge(extra)
	main.net.send_json(m)


## The leader's reset (or /train start, or a start flag): the next run, from the leader's start.
func start() -> void:
	if not is_leader():
		_note("Only %s (the leader) starts a run" % name_of(leader))
		return
	if running:
		_note(_waiting_text())
		return
	var spec: Array = main.train_start_spec()
	var xf: Transform3D = spec[0]
	var v: Vector3 = spec[1]
	var b := xf.basis
	send("go", {"xf": [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z,
			xf.origin.x, xf.origin.y, xf.origin.z], "v": [v.x, v.y, v.z]})


## R / Y pressed. Returns true when the train took it (main doesn't reset the bike then).
func handle_reset() -> bool:
	if id == 0:
		return false
	if running:
		_note(_waiting_text() if is_down() else "In a train run: ride it out (or /train leave)")
		return true
	if is_leader():
		start()
		return true
	return false                  # between runs the others can ride about; the leader's reset calls them back


func _waiting_text() -> String:
	var left := PackedStringArray()
	for s in members:
		if not down.has(s) and not (int(s) == main.net.you and _down_at >= 0.0):
			left.append(name_of(int(s)))
	return "Waiting for %s" % ", ".join(left) if not left.is_empty() else "Waiting for the run to end"


func _on_go(msg: Dictionary) -> void:
	var a: Array = msg.get("xf", [])
	var v: Array = msg.get("v", [])
	if a.size() != 12 or v.size() != 3:
		return
	_xf = Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])),
			Vector3(a[9], a[10], a[11]))
	_v = Vector3(v[0], v[1], v[2])
	run = int(msg.get("run", run))
	var order: Array = msg.get("order", [])
	var i := order.find(main.net.you)
	if i < 0:
		return
	_end_watch()
	_down_at = -1.0
	_rode_t = 0.0
	_slow_t = 0.0
	_go_at = Time.get_ticks_msec() + float(msg.get("gap", gap)) * 1000.0 * i
	main.train_place(_xf, Vector3.ZERO, true)     # wait at the start
	if i == 0:
		_set_off()


func _set_off() -> void:
	_go_at = -1.0
	main.train_place(_xf, _v, false)


## main reset the bike itself (between runs, or not in one): no "everyone's down" note now.
func on_free_reset() -> void:
	if not running:
		_down_at = -1.0


func _go_down() -> void:
	if not running or is_down() or _go_at >= 0.0:
		return
	_down_at = Time.get_ticks_msec()
	send("down", {"run": run})


# ------------------------------------------------------------------ each frame

func _process(delta: float) -> void:
	var now := float(Time.get_ticks_msec())
	var bike: Bike = main.bike
	if _go_at >= 0.0:
		if now >= _go_at:
			_set_off()
		else:
			bike.freeze = true
	elif running and not is_down() and not bike.is_crashed and _down_at < 0.0:
		_rode_t += delta
		_slow_t = _slow_t + delta if bike.linear_velocity.length() < STOP_SPEED and _rode_t > 4.0 else 0.0
		if _slow_t > STOP_FOR:
			_go_down()
			_note("Stopped: you're down for this run")
	_update_watch(now)
	_update_text(now)


## Down: follow someone still riding (steer left / right to switch); the run over: back to you.
func _update_watch(now: float) -> void:
	var cam: ChaseCam = main.cam
	if not running or _down_at < 0.0 or now - _down_at < SPECTATE_AFTER * 1000.0:
		if cam.spectate != null:
			_end_watch()
		return
	var riding := []
	for s in members:
		var slot := int(s)
		if slot != main.net.you and not down.has(slot) and _rider(slot) != null:
			riding.append(slot)
	if riding.is_empty():
		_end_watch()
		return
	var i := riding.find(_watch)
	var hud_free: bool = not main.hud.is_menu_open() and not main.net_hud.typing
	if i < 0:
		i = 0
	elif hud_free and Input.is_action_just_pressed("steer_right"):
		i = (i + 1) % riding.size()
	elif hud_free and Input.is_action_just_pressed("steer_left"):
		i = (i - 1 + riding.size()) % riding.size()
	if riding[i] != _watch or cam.spectate == null:
		_watch = riding[i]
		cam.spectate = _rider(_watch)
		cam.snap()


func _rider(slot: int) -> RemoteRider:
	var p: Dictionary = main.net.players.get(slot, {})
	var r: Variant = p.get("rider")
	if r != null and is_instance_valid(r) and (r as Node3D).visible:
		return r
	return null


func _end_watch() -> void:
	_watch = 0
	var cam: ChaseCam = main.cam
	if cam and cam.spectate != null:
		cam.spectate = null
		cam.snap()


func _update_text(now: float) -> void:
	var show: bool = id != 0 and not main.hud.is_main_menu_open()
	_status.visible = show
	_banner.visible = show
	if not show:
		return
	var pos := members.find(main.net.you) + 1
	_status.text = "TRAIN  ·  %d rider%s  ·  %s  ·  %s s gap" % [members.size(), "" if members.size() == 1 else "s",
			"you lead" if is_leader() else "you're #%d" % pos, str(snappedf(gap, 0.01))]
	if _go_at >= 0.0:
		_banner.text = "TRAIN  ·  GO IN %.1f" % maxf((_go_at - now) / 1000.0, 0.0)
	elif running and _down_at < 0.0 and _rode_t < 1.2 and not is_down():
		_banner.text = "GO!"
	elif running and (is_down() or _down_at >= 0.0):
		var cam: ChaseCam = main.cam
		_banner.text = ("SPECTATING  %s   ·   steer to switch\n" % name_of(_watch) if cam.spectate != null else "") \
				+ _waiting_text()
	elif not running and run > 0 and _down_at >= 0.0:
		_banner.text = "Everyone's down  ·  %s" % ("R / Y for the next run" if is_leader()
				else "%s starts the next run" % name_of(leader))
	else:
		_banner.text = ""
