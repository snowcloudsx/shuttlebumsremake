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
const COUNT := 3.0                # seconds of 3-2-1 everyone hears before the leader goes
const INVITE_FOR := 25.0          # seconds an invite prompt stays up

signal changed                    # membership, run or invite changed (TrainMenu rebuilds)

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
var _restart_ask := 0             # msec the leader last pressed reset while waiting
var pending_invite := {}          # {name, at}: an invite you haven't answered
var _count_at := -1.0             # msec the shared countdown ends (the leader's go)
var _beeped := 99                 # last countdown second beeped
var _beep: AudioStreamPlayer
var _invite_box: PanelContainer
var _invite_text: Label
var _layer: CanvasLayer
var _banner: Label
var _status: Label
var _wx_t := 0.0                  # leader: seconds until the weather goes out again
const WX_EVERY := 4.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS     # sees the pause menu open (and sits the run out)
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
	_build_invite_box()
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
	changed.emit.call_deferred()
	match str(msg.get("t", "")):
		"train":
			var was := id
			id = int(msg.get("id", 0))
			if id == 0:
				_clear()
				return
			leader = int(msg.get("leader", 0))
			var n_was := members.size()
			members = _ints(msg.get("members", []))
			gap = float(msg.get("gap", 1.0))
			run = int(msg.get("run", 0))
			down = _ints(msg.get("down", []))
			var was_running := running
			running = bool(msg.get("running", false))
			if is_leader():
				main.weather.follow({}, main.hud.settings)     # leading now: your own weather again
				if members.size() > n_was or was == 0:
					_wx_t = 0.0                                  # a new rider: send it now
			if was == 0:
				pending_invite = {}       # in a train now (accepted here, by chat or in the menu)
				_note("You're in %s's train. %s" % [name_of(leader),
						Keybinds.fill("Reset ({reset}) to start a run") if is_leader() else "Wait for the leader to start a run"])
			if was_running and not running:
				_end_watch()
		"train_go":
			_on_go(msg)
		"train_invite":
			pending_invite = {"name": str(msg.get("name", "A rider")), "at": Time.get_ticks_msec()}
			_note("%s invited you to their train" % pending_invite["name"])
			_play(660.0, 0.12, 0.0)
			_play(990.0, 0.18, 0.13)
		"train_note":
			_note(str(msg.get("text", "")))
		"train_weather":
			# the leader's sky and ground (trains only: public rooms each keep their own)
			if id != 0 and not is_leader() and msg.get("wx") is Dictionary:
				main.weather.follow(msg["wx"], main.hud.settings)


## Slot lists from the server: JSON numbers arrive as floats (1.0), and [1.0].has(1) is false.
static func _ints(v: Variant) -> Array:
	var out := []
	if v is Array:
		for x in v:
			out.append(int(x))
	return out


func _clear() -> void:
	var was_waiting := _go_at >= 0.0
	main.weather.follow({}, main.hud.settings)       # back to your own weather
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


## Invite a rider (makes a train first when you're not in one).
func invite(who: String) -> void:
	if id == 0:
		send("create")
	send("invite", {"name": who})


func answer_invite(yes: bool) -> void:
	if pending_invite.is_empty():
		return
	pending_invite = {}
	send("accept" if yes else "decline")
	changed.emit()


## Pause menu > Train > Start run: close the menu first (an open menu sits you out), then go.
func start_from_menu() -> void:
	if main.hud.is_menu_open():
		main.hud.toggle_menu()
	start()


## A short sine beep, `delay` seconds from now.
func _play(freq: float, dur: float, delay := 0.0) -> void:
	if delay > 0.0:
		get_tree().create_timer(delay, true).timeout.connect(_play.bind(freq, dur))
		return
	var rate := 22050
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for k in n:
		var env := minf(1.0, minf(k / 220.0, (n - k) / 900.0))
		data.encode_s16(k * 2, int(9000.0 * env * sin(TAU * freq * k / rate)))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	if _beep == null:
		_beep = AudioStreamPlayer.new()
		_beep.process_mode = Node.PROCESS_MODE_ALWAYS
		_beep.max_polyphony = 4
		add_child(_beep)
	_beep.stream = w
	_beep.play()


func _build_invite_box() -> void:
	_invite_box = PanelContainer.new()
	_invite_box.add_theme_stylebox_override("panel", UiStyle.panel())
	_invite_box.anchor_left = 0.5
	_invite_box.anchor_right = 0.5
	_invite_box.anchor_top = 1.0
	_invite_box.anchor_bottom = 1.0
	_invite_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_invite_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_invite_box.offset_bottom = -168          # above the key hints and dials, clear of the banners
	_invite_box.theme = UiStyle.theme()
	_layer.add_child(_invite_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_invite_box.add_child(row)
	_invite_text = UiStyle.label("", 17)
	_invite_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_invite_text)
	for yes in [true, false]:
		var b := Button.new()
		b.text = "Accept" if yes else "Decline"
		UiStyle.style_button(b, 16, not yes)
		b.focus_mode = Control.FOCUS_NONE     # riding: the keys stay on the bike
		b.pressed.connect(answer_invite.bind(yes))
		row.add_child(b)
	_invite_box.hide()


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
## In a run: still riding -> you're out (and watch the others); the leader, already out, presses
## again within 3 s to restart everyone now.
func handle_reset() -> bool:
	if id == 0:
		return false
	if running:
		var me_out := is_down() or _down_at >= 0.0
		if not me_out and _go_at < 0.0:
			_go_down()
			_note("You're out of this run: watching the others")
		elif is_leader():
			var now := Time.get_ticks_msec()
			if now - _restart_ask < 3000:
				_restart_ask = 0
				send("stop")
				running = false          # the server's reply comes after; start() checks this
				start()
			else:
				_restart_ask = now
				_note(_waiting_text() + Keybinds.fill(". Press {reset} again to restart everyone now"))
		else:
			_note(_waiting_text())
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
	var order := _ints(msg.get("order", []))
	var i := order.find(main.net.you)
	if i < 0:
		return
	if main.build.active or main.hud.is_menu_open():
		_down_at = -1.0
		_sit_out("In the Workshop: you sit this run out" if main.build.active else "Paused: you sit this run out")
		return
	_end_watch()
	_down_at = -1.0
	_rode_t = 0.0
	_slow_t = 0.0
	# everyone hears 3-2-1 together; the leader goes at the end of it, the next a gap later ...
	_count_at = Time.get_ticks_msec() + COUNT * 1000.0
	_beeped = 99
	_go_at = _count_at + float(msg.get("gap", gap)) * 1000.0 * i
	main.train_place(_xf, Vector3.ZERO, true)     # wait at the start


func _set_off() -> void:
	_go_at = -1.0
	_play(1175.0, 0.3)            # your go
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


## Out of this run without riding it (pause menu, Workshop): also while still waiting your turn.
func _sit_out(why: String) -> void:
	if not running or is_down() or _down_at >= 0.0:
		return
	if _go_at >= 0.0:
		_go_at = -1.0
		main.bike.freeze = false
	_down_at = Time.get_ticks_msec()
	send("down", {"run": run})
	_note(why)


# ------------------------------------------------------------------ each frame

func _process(delta: float) -> void:
	var now := float(Time.get_ticks_msec())
	var bike: Bike = main.bike
	# the pause menu stops your bike (and the Workshop takes it away): the others ride on without you
	var menu: bool = main.hud.is_menu_open()
	if running and (menu or main.build.active):
		_sit_out("Paused: you sit this run out" if menu else "In the Workshop: you sit this run out")
	var keep := {}
	for s in members:
		keep[int(s)] = true
	main.net.always_show = keep
	# the leader's weather goes to the train every few seconds (and at once when someone joins)
	if id != 0 and is_leader() and members.size() > 1:
		_wx_t -= delta
		if _wx_t <= 0.0:
			_wx_t = WX_EVERY
			send("weather", {"wx": main.weather.snapshot()})
	if get_tree().paused:
		_update_text(now)
		return
	if _count_at >= 0.0:
		var left := ceili((_count_at - now) / 1000.0)
		if left < _beeped and left >= 1:
			_beeped = left
			_play(587.0, 0.14)        # 3, 2, 1
		if now >= _count_at:
			_count_at = -1.0
			if _go_at >= 0.0 and now < _go_at:
				_play(880.0, 0.22)    # the leader's go (yours sounds when your turn comes)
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
			_note("Stopped: you're out of this run")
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
	if not pending_invite.is_empty() and now - float(pending_invite["at"]) > INVITE_FOR * 1000.0:
		pending_invite = {}
		changed.emit()
	var ask: bool = not pending_invite.is_empty() and not main.hud.is_main_menu_open()
	_invite_box.visible = ask and not main.hud.is_menu_open()
	if ask:
		_invite_text.text = "%s invited you to a train" % pending_invite["name"]
	var show: bool = id != 0 and not main.hud.is_main_menu_open()
	_status.visible = show
	_banner.visible = show
	if not show:
		return
	var pos := members.find(main.net.you) + 1
	_status.text = "TRAIN  ·  %d rider%s  ·  %s  ·  %s s gap" % [members.size(), "" if members.size() == 1 else "s",
			"you lead" if is_leader() else "you're #%d" % pos, str(snappedf(gap, 0.01))]
	if _count_at >= 0.0 and now < _count_at:
		_banner.text = str(ceili((_count_at - now) / 1000.0))
	elif _go_at >= 0.0:
		_banner.text = "TRAIN  ·  GO IN %.1f" % maxf((_go_at - now) / 1000.0, 0.0)
	elif running and _down_at < 0.0 and not is_down() and _slow_t > STOP_FOR - 3.0:
		_banner.text = "Stopped: out in %d" % ceili(STOP_FOR - _slow_t)
	elif running and _down_at < 0.0 and _rode_t < 1.2 and not is_down():
		_banner.text = "GO!"
	elif running and (is_down() or _down_at >= 0.0):
		var cam: ChaseCam = main.cam
		_banner.text = (Keybinds.fill("SPECTATING  %s   ·   {steer_left} / {steer_right} to switch\n") % name_of(_watch) if cam.spectate != null else "") \
				+ _waiting_text()
	elif not running and run > 0 and _down_at >= 0.0:
		_banner.text = "Everyone's down  ·  %s" % (Keybinds.fill("{reset} for the next run") if is_leader()
				else "%s starts the next run" % name_of(leader))
	else:
		_banner.text = ""
