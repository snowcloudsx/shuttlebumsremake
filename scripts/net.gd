class_name Net
extends Node
## Multiplayer: ride the same map with other signed-in riders (server/mp_server.py).
##
## Each game simulates only its own bike. About 15 times a second Net sends the bike's pose
## (PoseCodec frame) over a WebSocket; the relay forwards it to the others in the room. Other
## riders are drawn as RemoteRiders a little in the past (NetBuffer: on the sender's clock, with
## a delay that follows the jitter), blending between frames so they move smoothly. Chat and
## outfits go as JSON.
##
## Online while: signed in, riding (not in the menus, Workshop, Garage or a replay), and the
## "Ride online" setting is on. Rooms are per map (Race.map_identity), up to 8 riders each.
## Ruts (RutField) are shared per map: the ones we dig go up in chunks, the server keeps every
## rider's for as long as it runs and sends them to whoever rides that map.

signal changed                                    # state, riders or map changed
signal chat_received(who: String, text: String)
signal train_msg(msg: Dictionary)                  # trains (TrainRun): train / train_go / train_invite / train_note

const SEND_HZ := 15.0
const RUT_SECS := 0.5             # dug ruts sent this often (sooner while there's a backlog)
const RUT_BATCH := 16             # chunks a message (worst case ~45 KB, under the relay's 64 KB frame)
const STALE_MS := 6000.0          # nothing from a rider this long: hide them
const VERSION := 1

enum State { OFF, CONNECTING, ONLINE }

## Set before a scene reload (Join a friend on another map): join their room once loaded.
static var pending_join := ""

var bike: Bike
var terrain: Terrain
var ruts: RutField                # shared with the room (main sets it)
var want := false                 # main: the player is riding
var enabled := true               # setting: Ride online
var show_riders := true           # setting: Show other riders
var always_show := {}             # slots shown even with that off (your train: you spectate them)
var state := State.OFF
var status := ""                  # why not online / last error, for the HUD
var map := {}                     # Race.map_identity
var place := {}                   # somewhere that isn't the map (the house): its room instead {key, name, id}
var walker: Walker                # on foot there: sent in place of the bike and rider
var you := 0
var room := 0
var players := {}                 # slot -> {name, look, rider: RemoteRider, buf: NetBuffer, heard}

var _ws: WebSocketPeer
var _parts: Array[Node3D] = []
var _send_t := 0.0
var _rut_t := 0.0
var _seq := 0
var _retry_at := 0.0
var _retry := 2.0
var _join := ""
var _look_sent := {}
var _art_out := {}                # layer -> art_packet() of our own artwork (as last sent)
var _art_sent := {}               # layer -> hash the room has from us
static var _art_cache := {}       # hash -> ImageTexture (others' artwork; survives rooms)
var _kicked := false              # the same account joined from elsewhere: stay off until you leave the ride


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parts = bike.replay_parts()
	_join = pending_join
	pending_join = ""
	refresh_map()


## Ride with `rider` (a friend on this same map): reconnect asking for their room.
func join(rider: String) -> void:
	_join = rider
	if state != State.OFF:
		_disconnect("")
	_retry_at = 0.0


## The map changed (Workshop edits, a share, a download).
func refresh_map() -> void:
	var m := Race.map_identity(terrain) if place.is_empty() else place
	if m.get("key") != map.get("key"):
		map = m
		if state != State.OFF:
			_disconnect("")        # reconnects into the new map's room
	map = m
	changed.emit()


func rider_count() -> int:
	return players.size() + (1 if state == State.ONLINE else 0)


## Names for the Tab list, each with their rider level when they send one ("lvl" in the look).
func rider_names() -> Array[String]:
	var out: Array[String] = []
	for p: Dictionary in players.values():
		var lv := int((p.look as Dictionary).get("lvl", 0))
		out.append(str(p.name) + ("   LV %d" % lv if lv > 0 else ""))
	out.sort()
	return out


func send_chat(text: String) -> void:
	text = text.strip_edges().left(120)
	if text == "" or state != State.ONLINE:
		return
	_send_json({"t": "chat", "text": text})


## The Garage changed the outfit or paint: tell the others.
func look_changed() -> void:
	if state == State.ONLINE:
		var look := _my_look()
		if look != _look_sent:
			_look_sent = look
			_send_json({"t": "look", "look": look})
			_send_art()


func server_url() -> String:
	var base := Account.server.strip_edges().trim_suffix("/")
	if base.begins_with("https://"):
		return "wss://" + base.substr(8) + "/mp"
	if base.begins_with("http://"):
		return "ws://" + base.substr(7) + "/mp"
	return ""


# ------------------------------------------------------------------ connection

func _process(delta: float) -> void:
	if not want:
		_kicked = false
	if Career.running():                 # (the story is yours alone)
		if state != State.OFF:
			_disconnect("")
		if status != "":
			status = ""
			changed.emit()
		_hide_all()
		return
	var should := want and enabled and Account.signed_in() and server_url() != "" and not _kicked
	if not should:
		if state != State.OFF:
			_disconnect("")
		var why := "" if (not want or not enabled) else (
			"Sign in to ride with others" if not Account.signed_in() else
			"Riding online in another window" if _kicked else "")
		if why != status:
			status = why
			changed.emit()
		_hide_all()
		return
	if state == State.OFF:
		if Time.get_ticks_msec() / 1000.0 >= _retry_at:
			_connect()
		return
	_ws.poll()
	var ws_state := _ws.get_ready_state()
	if ws_state == WebSocketPeer.STATE_CLOSED:
		var why := status if status != "" else "Lost connection, retrying…"
		_disconnect(why)
		_retry_at = Time.get_ticks_msec() / 1000.0 + _retry
		_retry = minf(_retry * 2.0, 30.0)
		return
	if ws_state != WebSocketPeer.STATE_OPEN:
		return
	if state == State.CONNECTING and not _ws.has_meta("hello"):
		_ws.set_meta("hello", true)
		_look_sent = _my_look()
		var hello := {"t": "hello", "token": Account.token, "map": map.get("key", ""),
			"map_name": map.get("name", ""), "look": _look_sent}
		if _join != "":
			hello["join"] = _join
			_join = ""
		_send_json(hello)
	while _ws.get_available_packet_count() > 0:
		var pkt := _ws.get_packet()
		if _ws.was_string_packet():
			_on_json(pkt.get_string_from_utf8())
		else:
			_on_pose(pkt)
	if state == State.ONLINE:
		_send_t -= delta
		if _send_t <= 0.0 and bike.is_inside_tree() and bike.visible:
			_send_t += 1.0 / SEND_HZ
			if _send_t < 0.0:
				_send_t = 0.0
			_send_pose()
		_send_ruts(delta)
		_draw_riders()


func _connect() -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 256 * 1024
	_ws.outbound_buffer_size = 512 * 1024      # outfit artwork goes as messages of up to ~60 KB
	var err := _ws.connect_to_url(server_url())
	if err != OK:
		status = "Can't reach the multiplayer server"
		_retry_at = Time.get_ticks_msec() / 1000.0 + _retry
		changed.emit()
		return
	state = State.CONNECTING
	status = "Connecting…"
	changed.emit()


func _disconnect(why: String) -> void:
	if _ws:
		_ws.close()
		_ws = null
	state = State.OFF
	status = why
	you = 0
	room = 0
	for slot: int in players.keys():
		_drop(slot)
	train_msg.emit({"t": "train", "id": 0})        # a train lives in the room: gone with it
	changed.emit()


func send_json(obj: Dictionary) -> void:
	_send_json(obj)


func _send_json(obj: Dictionary) -> void:
	if _ws and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(obj))


func _my_look() -> Dictionary:
	var look := GarageLook.get_look()
	var out := {}
	for k: String in GarageLook.RIDER_KEYS + GarageLook.BIKE_KEYS:
		if k != "name" and look.has(k):
			out[k] = look[k]
	out["lvl"] = Progress.level()        # shown on your name tag and in the Tab list
	# painted / uploaded artwork: the look names it by hash, the pictures follow as "art"
	_art_out = {}
	for layer: String in GarageLook.ART:
		var pk := GarageLook.art_packet(layer)
		_art_out[layer] = pk
		out["art_" + layer] = str(pk.get("h", ""))
	return out


## Send the artwork layers the room doesn't have from us yet.
func _send_art() -> void:
	for layer: String in _art_out:
		var pk: Dictionary = _art_out[layer]
		var h := str(pk.get("h", ""))
		if h != "" and _art_sent.get(layer, "") != h:
			_send_json({"t": "art", "layer": layer, "h": h, "d": pk["d"]})
		_art_sent[layer] = h


## Work out which of a rider's artwork layers we have, and put them on their model.
func _refresh_art(slot: int) -> void:
	if not players.has(slot):
		return
	var p: Dictionary = players[slot]
	var art := {}
	for layer: String in GarageLook.ART:
		var h := str((p.look as Dictionary).get("art_" + layer, ""))
		if h != "" and _art_cache.has(h):
			art[layer] = _art_cache[h]
	p.art = art
	if p.rider:
		(p.rider as RemoteRider).set_art(art)


# ------------------------------------------------------------------ messages

func _on_json(text: String) -> void:
	var msg: Variant = JSON.parse_string(text)
	if msg is not Dictionary:
		return
	match str(msg.get("t", "")):
		"welcome":
			state = State.ONLINE
			status = ""
			_retry = 2.0
			you = int(msg.get("you", 0))
			room = int(msg.get("room", 0))
			for p: Dictionary in msg.get("players", []):
				_add(int(p.get("slot", 0)), str(p.get("name", "")), p.get("look", {}))
			_art_sent = {}
			_send_art()
			if _ruts_on():
				ruts.send_all()        # ruts dug before (offline, or under the map's last key)
			changed.emit()
		"join":
			_add(int(msg.get("slot", 0)), str(msg.get("name", "")), msg.get("look", {}))
			chat_received.emit("", "%s joined" % msg.get("name", "A rider"))
			changed.emit()
		"leave":
			var slot := int(msg.get("slot", 0))
			if players.has(slot):
				chat_received.emit("", "%s left" % players[slot].name)
				_drop(slot)
				changed.emit()
		"look":
			var slot := int(msg.get("slot", 0))
			if players.has(slot) and msg.get("look") is Dictionary:
				players[slot].look = msg.look
				if players[slot].rider:
					(players[slot].rider as RemoteRider).set_look(msg.look)
				_refresh_art(slot)
		"art":
			var slot := int(msg.get("slot", 0))
			var h := str(msg.get("h", ""))
			if h != "" and not _art_cache.has(h) and GarageLook.ART.has(str(msg.get("layer", ""))):
				var tex := GarageLook.art_from_packet(str(msg.get("d", "")))
				if tex:
					if _art_cache.size() >= 48:
						_art_cache.erase(_art_cache.keys()[0])
					_art_cache[h] = tex
			_refresh_art(slot)
		"chat":
			chat_received.emit(str(msg.get("name", "")), str(msg.get("text", "")))
		"rut":
			if _ruts_on() and msg.get("c") is Array:
				ruts.apply_remote(msg.c)
		"train", "train_go", "train_invite", "train_note", "train_weather":
			train_msg.emit(msg)
		"error":
			status = str(msg.get("error", "Multiplayer error"))
			if status.contains("sign in"):
				Account._forget()
			elif status.contains("somewhere else"):
				_kicked = true
			changed.emit()


func _add(slot: int, who: String, look: Variant) -> void:
	if slot <= 0 or slot == you:
		return
	_drop(slot)
	players[slot] = {"name": who, "look": look if look is Dictionary else {}, "rider": null,
		"buf": NetBuffer.new(), "heard": Time.get_ticks_msec(), "art": {}}
	_refresh_art(slot)


func _drop(slot: int) -> void:
	if not players.has(slot):
		return
	var r: Variant = players[slot].rider
	if r != null and is_instance_valid(r):
		(r as Node).queue_free()
	players.erase(slot)


# ------------------------------------------------------------------ ruts

func _ruts_on() -> bool:
	return ruts != null and is_instance_valid(ruts) and place.is_empty()


func _send_ruts(delta: float) -> void:
	_rut_t -= delta
	if _rut_t > 0.0 or not _ruts_on():
		return
	_rut_t = RUT_SECS
	var c := ruts.take_unsent(RUT_BATCH)
	if not c.is_empty():
		_send_json({"t": "rut", "c": c})
		if ruts.has_unsent():
			_rut_t = 0.15


# ------------------------------------------------------------------ poses

## u8 version, u8 parts, u8 bones, u8 flags, u16 seq, u32 sender ms, then one PoseCodec frame.
func _send_pose() -> void:
	var fr := PoseCodec.sample(bike, _parts) if walker == null else walker.net_frame(_parts)
	var b := StreamPeerBuffer.new()
	b.put_u8(VERSION)
	b.put_u8((fr[2] as Array).size())
	b.put_u8((fr[3] as Array).size())
	b.put_u8(0)
	_seq = (_seq + 1) & 0xFFFF
	b.put_u16(_seq)
	b.put_u32(Time.get_ticks_msec() & 0xFFFFFFFF)
	PoseCodec.write_frame(b, fr)
	_ws.put_packet(b.data_array)


func _on_pose(pkt: PackedByteArray) -> void:
	if pkt.size() < 11 or pkt[1] != VERSION:
		return
	var slot := pkt[0]
	if not players.has(slot):
		return
	var n_parts := pkt[2]
	var n_bones := pkt[3]
	if pkt.size() != 11 + PoseCodec.frame_size(n_parts, n_bones):
		return
	var b := StreamPeerBuffer.new()
	b.data_array = pkt
	b.seek(7)
	var sent := float(b.get_u32())
	var fr := PoseCodec.read_frame(b, n_parts, n_bones)
	var p: Dictionary = players[slot]
	var now := float(Time.get_ticks_msec())
	(p.buf as NetBuffer).push(sent, now, fr)
	p.heard = now


func _draw_riders() -> void:
	var now := float(Time.get_ticks_msec())
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else Vector3.INF
	for slot: int in players:
		var p: Dictionary = players[slot]
		var stale := now - float(p.heard) > STALE_MS
		var fr: Array = (p.buf as NetBuffer).sample(now) if (show_riders or always_show.has(slot)) and not stale else []
		if fr.is_empty():
			if p.rider:
				(p.rider as Node3D).visible = false
			continue
		if p.rider == null:
			var r := RemoteRider.new()
			get_parent().add_child(r)
			r.build(bike, p.look, str(p.name))
			r.set_art(p.get("art", {}))
			p.rider = r
		var r: RemoteRider = p.rider
		r.visible = true
		r.pose(fr, eye)


func _hide_all() -> void:
	for p: Dictionary in players.values():
		if p.rider:
			(p.rider as Node3D).visible = false
