class_name CoEdit
extends CanvasLayer
## Workshop co-editing ("Build together"): friends edit the same map live.
##
## One player hosts a session and gets a 6-character code; the others type it to join. Joining
## first loads the host's whole map (the host's terrain_edits.bin, sent in parts) and reloads
## the scene with it; your own map is kept in BACKUP and comes back when you leave (unless you
## choose to keep the shared one). After that every change goes to everyone as it happens:
##   cells: terrain grid vertices (height, surface) that changed, ~8 times a second, so brush
##          strokes, built lines and jumps appear while they are being made
##   data:  editor data entries (jumps, objects, gates, spawns, ...) that changed; your drafts
##          and test start stay your own (PERSONAL)
##   cur:   where your brush is, drawn for the others as a coloured ring with your name
## Values are absolute (last change wins), so applying them twice is harmless.
##
## The connection is a second WebSocket to the multiplayer relay (server/mp_server.py, map key
## "build-<CODE>"), separate from riding online. This node lives on the scene tree's root, not
## under main, so the session survives the scene reload that loads a map.

const BACKUP := "user://terrain_edits_own.bin"
const NO_BACKUP := "user://terrain_edits_own.none"
const CODE_CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const SEND_HZ := 8.0
const PART := 30000                 # bytes per message part (base64 ~40 KB, under the relay's 64 KB)
const MAX_RAW := 64 * 1024 * 1024
const PERSONAL := ["drafts", "draft_banks", "last_start", "last_line", "last_line_is_deck",
	"last_line_width"]
const FEATURE_KEYS := ["objects", "spawns", "race"]
const COLORS := [Color("#4fc3f7"), Color("#ffb74d"), Color("#81c784"), Color("#f06292"),
	Color("#ba68c8"), Color("#fff176"), Color("#4db6ac"), Color("#e57373")]

enum State { OFF, CONNECTING, LOADING, ONLINE }

static var instance: CoEdit

signal changed

var state := State.OFF
var code := ""
var you := 0
var host_slot := 0
var guest := false            # our map was swapped for the host's (BACKUP holds ours)
var status := ""
var peers := {}               # slot -> {"name", "p": Vector3, "r": float, "marker": Node3D}

var terrain: Terrain
var build: BuildMode
var resume := false           # main: go back into the Workshop after the scene reload
var resume_at := Vector3.ZERO
var resume_dir := Vector3.FORWARD

var _hosting := false
var _ws: WebSocketPeer
var _send_t := 0.0
var _sent_data := {}
var _parts := {}              # "slot:id" -> {"n", "z", "got": {i: bytes}}
var _out: Array = []          # queued messages (Dictionary), sent as the socket drains
var _held: Array = []         # [slot, type, value] received while our map reloads
var _cur_sent := Vector3(1e9, 0, 0)
var _save_t := -1.0
var _rebuild_t := 0.0
var _next_id := 1
var _ui: PanelContainer
var _ui_box: VBoxContainer
var panel_open := false                # the Workshop's MAP ▾ > Build together… opened the panel
var _code_edit: LineEdit
var _markers: Node3D


## The session node, made once and kept on the tree root across scene reloads.
static func ensure(tree: SceneTree) -> CoEdit:
	if is_instance_valid(instance):
		return instance
	instance = CoEdit.new()
	tree.root.add_child.call_deferred(instance)
	return instance


## Startup: a backup of your own map left over (the game closed during a session you had
## joined): put it back, before the terrain loads.
static func recover_backup() -> void:
	if is_instance_valid(instance) and instance.guest:
		return
	_restore_own_map()


static func _restore_own_map() -> void:
	if FileAccess.file_exists(BACKUP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Terrain.SAVE_PATH))
		DirAccess.rename_absolute(ProjectSettings.globalize_path(BACKUP),
			ProjectSettings.globalize_path(Terrain.SAVE_PATH))
	elif FileAccess.file_exists(NO_BACKUP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Terrain.SAVE_PATH))
	if FileAccess.file_exists(NO_BACKUP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(NO_BACKUP))


func _ready() -> void:
	layer = 7
	process_mode = Node.PROCESS_MODE_ALWAYS
	_markers = Node3D.new()
	add_child(_markers)
	_build_ui()


## main, after every (re)load: the new terrain and Workshop.
func attach(t: Terrain, b: BuildMode) -> void:
	terrain = t
	build = b
	t.net_collect = state != State.OFF
	t.net_changes.clear()
	_sent_data = _shared(t.editor_data)
	if state == State.LOADING and guest:
		_set_state(State.ONLINE, "Building together.")
		for h: Array in _held:
			_apply(h[0], h[1], h[2])
		_held.clear()


func in_session() -> bool:
	return state != State.OFF


## The riding room for this build session (Race.map_identity): everyone in the session rides
## together on the session's map, whatever map each of them started from. "" when not in one.
func ride_key() -> String:
	if state != State.ONLINE or code == "":
		return ""
	return "sig-" + ("build:" + code).sha256_text().left(16)


func is_host() -> bool:
	return state != State.OFF and you != 0 and you == host_slot


# ------------------------------------------------------------------ session

func host() -> void:
	var c := ""
	for i in 6:
		c += CODE_CHARS[randi() % CODE_CHARS.length()]
	_hosting = true
	_open(c)


func join(c: String) -> void:
	c = c.strip_edges().to_upper().replace(" ", "")
	if c.length() != 6:
		_set_state(State.OFF, "A session code has 6 letters / digits.")
		return
	_hosting = false
	_open(c)


func _open(c: String) -> void:
	_close_socket()
	code = c
	var url := _server_url()
	if url == "" or not Account.signed_in():
		_set_state(State.OFF, "Sign in (main menu, Account) to build together.")
		return
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 4 * 1024 * 1024
	_ws.outbound_buffer_size = 4 * 1024 * 1024
	_ws.max_queued_packets = 8192
	if _ws.connect_to_url(url) != OK:
		_ws = null
		_set_state(State.OFF, "Can't reach the server.")
		return
	_set_state(State.CONNECTING, "Connecting…")


## Leave the session. A guest gets their own map back (and the scene reloads), unless
## keep_map: then the shared map stays as yours.
func leave(keep_map := false) -> void:
	_close_socket()
	_clear_peers()
	_out.clear()
	_held.clear()
	_parts.clear()
	if terrain:
		terrain.net_collect = false
		terrain.net_changes.clear()
	var was_guest := guest
	guest = false
	_set_state(State.OFF, "")
	if not was_guest:
		return
	if keep_map:
		for p in [BACKUP, NO_BACKUP]:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		status = "The shared map is now yours."
		changed.emit()
		_refresh_ui()
		return
	_stop_autosave()
	_restore_own_map()
	_reload()


func _close_socket() -> void:
	if _ws:
		_ws.close()
		_ws = null


func _set_state(s: State, why: String) -> void:
	state = s
	status = why
	if terrain:
		terrain.net_collect = s != State.OFF
	changed.emit()
	_refresh_ui()


func _server_url() -> String:
	var base := Account.server.strip_edges().trim_suffix("/")
	if base.begins_with("https://"):
		return "wss://" + base.substr(8) + "/mp"
	if base.begins_with("http://"):
		return "ws://" + base.substr(7) + "/mp"
	return ""


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	var editing := is_instance_valid(build) and build.active
	# (out of the way until asked for: Workshop MAP ▾ > Build together…; always up in a session)
	_ui.visible = editing and (panel_open or state != State.OFF or guest)
	_markers.visible = editing
	if _ws == null:
		return
	_ws.poll()
	var ws_state := _ws.get_ready_state()
	if ws_state == WebSocketPeer.STATE_CLOSED:
		_ws = null
		_clear_peers()
		_set_state(State.OFF, status if status != "" and state == State.CONNECTING
			else "Lost the connection to the session.")
		return
	if ws_state != WebSocketPeer.STATE_OPEN:
		return
	if state == State.CONNECTING and not _ws.has_meta("hello"):
		_ws.set_meta("hello", true)
		var map_name := "Workshop"
		if is_instance_valid(terrain):
			map_name = str(Race.map_identity(terrain).get("name", "Workshop"))
		_send({"t": "hello", "token": Account.token, "map": "build-" + code,
			"map_name": map_name, "host": _hosting, "look": {}})
	while _ws and _ws.get_available_packet_count() > 0:
		var pkt := _ws.get_packet()
		if _ws.was_string_packet():
			_on_json(pkt.get_string_from_utf8())
	if _ws == null:
		return
	var live := state == State.ONLINE and is_instance_valid(terrain)
	if live:
		_send_t -= delta
		if _send_t <= 0.0:
			_send_t = 1.0 / SEND_HZ
			_send_changes()
			_send_cursor()
	# drain the queue without overfilling the socket
	while not _out.is_empty() and _ws.get_current_outbound_buffered_amount() < 512 * 1024:
		_send(_out.pop_front())
	if live:
		_update_markers(delta)
		_keep_world(delta)


## Collaborators' changes while you aren't in the Workshop (test riding): rebuild the ground
## you ride on and save. In the Workshop, BuildMode does both.
func _keep_world(delta: float) -> void:
	if is_instance_valid(build) and build.active:
		return
	_rebuild_t -= delta
	if _rebuild_t <= 0.0 and terrain.has_dirty():
		_rebuild_t = 0.25
		terrain.rebuild_dirty()
		terrain.commit_collision()
	if _save_t >= 0.0:
		_save_t -= delta
		if _save_t < 0.0:
			terrain.save_edits()


# ------------------------------------------------------------------ sending

func _send(obj: Dictionary) -> void:
	if _ws and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(obj))


## Queue a value for the session (or one slot) in parts small enough for the relay.
func _send_blob(type: String, value: Variant, to := 0) -> void:
	var raw := var_to_bytes(value)
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var n := maxi(1, ceili(packed.size() / float(PART)))
	var id := _next_id
	_next_id += 1
	for i in n:
		var msg := {"t": type, "id": id, "i": i, "n": n, "z": raw.size(),
			"d": Marshalls.raw_to_base64(packed.slice(i * PART, mini((i + 1) * PART, packed.size())))}
		if to > 0:
			msg["to"] = to
		_out.append(msg)


func _send_changes() -> void:
	if not terrain.net_changes.is_empty():
		var idx := PackedInt32Array(terrain.net_changes.keys())
		terrain.net_changes.clear()
		var vals := PackedFloat32Array()
		vals.resize(idx.size() * 2)
		for k in idx.size():
			vals[k * 2] = terrain.heights[idx[k]]
			vals[k * 2 + 1] = terrain.dirt[idx[k]]
		_send_blob("cells", [idx, vals])
	# (compared where they are and only what changed copied: this runs 8 times a second)
	var data := terrain.editor_data
	var upd := {}
	var del := []
	for k: Variant in data:
		if str(k) in PERSONAL:
			continue
		var v: Variant = data[k]
		if not _sent_data.has(k) or _sent_data[k] != v:
			var copy: Variant = v.duplicate(true) if v is Array or v is Dictionary else v
			upd[k] = copy
			_sent_data[k] = copy
	for k: Variant in _sent_data.keys():
		if not data.has(k):
			del.append(k)
			_sent_data.erase(k)
	if not upd.is_empty() or not del.is_empty():
		_send_blob("data", {"set": upd, "del": del})


func _send_cursor() -> void:
	var ok := is_instance_valid(build)
	var p := build.cursor_point() if ok else Vector3.INF
	if p == Vector3.INF and _cur_sent == Vector3.INF:
		return
	if p != Vector3.INF and _cur_sent != Vector3.INF and p.distance_to(_cur_sent) < 0.05:
		return
	_cur_sent = p
	_send({"t": "cur", "p": [p.x, p.y, p.z] if p != Vector3.INF else null, "r": build.radius if ok else 4.0})


static func _shared(data: Dictionary) -> Dictionary:
	var out := {}
	for k: Variant in data:
		if str(k) not in PERSONAL:
			out[k] = data[k].duplicate(true) if data[k] is Array or data[k] is Dictionary else data[k]
	return out


# ------------------------------------------------------------------ receiving

func _on_json(text: String) -> void:
	var msg: Variant = JSON.parse_string(text)
	if msg is not Dictionary:
		return
	var slot := int(msg.get("slot", 0))
	match str(msg.get("t", "")):
		"welcome":
			you = int(msg.get("you", 0))
			host_slot = int(msg.get("host", 0))
			for p: Variant in msg.get("players", []):
				if p is Dictionary:
					_add_peer(int(p.get("slot", 0)), str(p.get("name", "")))
			if is_host():
				_set_state(State.ONLINE, "Hosting. Friends join with the code.")
				if terrain:
					terrain.net_changes.clear()
					_sent_data = _shared(terrain.editor_data)
			else:
				_set_state(State.LOADING, "Loading the host's map…")
				_send({"t": "snap_req"})
		"join":
			_add_peer(slot, str(msg.get("name", "")))
		"leave":
			_drop_peer(slot)
		"host":
			host_slot = slot
			_refresh_ui()
		"error":
			status = str(msg.get("error", "error")).capitalize()
			_close_socket()
			_clear_peers()
			_set_state(State.OFF, status)
		"cur":
			if peers.has(slot):
				var p: Variant = msg.get("p")
				peers[slot]["p"] = Vector3(float(p[0]), float(p[1]), float(p[2])) \
					if p is Array and p.size() == 3 else Vector3.INF
				peers[slot]["r"] = clampf(float(msg.get("r", 4.0)), 0.5, 40.0)
		"snap_req":
			if is_host() and is_instance_valid(terrain):
				_send_snapshot(slot)
		"cells", "data", "snap":
			_on_part(slot, msg)


func _on_part(slot: int, msg: Dictionary) -> void:
	var key := "%d:%d" % [slot, int(msg.get("id", 0))]
	var n := clampi(int(msg.get("n", 1)), 1, 4096)
	var z := int(msg.get("z", 0))
	if z <= 0 or z > MAX_RAW:
		return
	var entry: Dictionary = _parts.get(key, {"n": n, "got": {}})
	_parts[key] = entry
	entry.got[int(msg.get("i", 0))] = Marshalls.base64_to_raw(str(msg.get("d", "")))
	if entry.got.size() < n:
		if str(msg.get("t")) == "snap":
			status = "Loading the host's map… %d%%" % roundi(100.0 * entry.got.size() / n)
			_refresh_ui()
		return
	_parts.erase(key)
	var packed := PackedByteArray()
	for i in n:
		packed.append_array(entry.got.get(i, PackedByteArray()))
	var raw := packed.decompress(z, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != z:
		return
	var value: Variant = bytes_to_var(raw)
	var type := str(msg.get("t"))
	if type == "snap":
		if value is PackedByteArray and state == State.LOADING:
			_load_snapshot(value)
	elif state == State.LOADING or not is_instance_valid(terrain):
		_held.append([slot, type, value])         # newer than the map being loaded: apply after
	else:
		_apply(slot, type, value)


func _apply(_slot: int, type: String, value: Variant) -> void:
	if type == "cells":
		if value is Array and value.size() == 2 and value[0] is PackedInt32Array \
				and value[1] is PackedFloat32Array:
			terrain.apply_remote_cells(value[0], value[1])
			_save_t = 2.0
			if is_instance_valid(build):
				build.remote_cells_changed()
	elif type == "data":
		if value is not Dictionary or value.get("set") is not Dictionary:
			return
		var feats := false
		var upd: Dictionary = value["set"]
		for k: Variant in upd:
			if str(k) in PERSONAL:
				continue
			feats = feats or str(k) in FEATURE_KEYS
			terrain.editor_data[k] = upd[k]
			_sent_data[k] = upd[k].duplicate(true) if upd[k] is Array or upd[k] is Dictionary else upd[k]
		var del: Variant = value.get("del", [])
		if del is Array:
			for k: Variant in del:
				if str(k) not in PERSONAL:
					feats = feats or str(k) in FEATURE_KEYS
					terrain.editor_data.erase(k)
					_sent_data.erase(k)
		_save_t = 2.0
		terrain.sync_fine()               # a collaborator's jump: its fine shape is worked out here
		if is_instance_valid(build):
			build.remote_data_changed(feats)


## Host: the whole map as it is now, for the slot that just joined.
func _send_snapshot(to: int) -> void:
	_send_changes()            # what we already changed goes out first, in order
	terrain.save_edits()
	var bytes := FileAccess.get_file_as_bytes(Terrain.SAVE_PATH) \
		if FileAccess.file_exists(Terrain.SAVE_PATH) else PackedByteArray()
	_send_blob("snap", bytes, to)


## Guest: put the host's map in place of ours (ours kept in BACKUP) and reload with it.
func _load_snapshot(bytes: PackedByteArray) -> void:
	_stop_autosave()
	if not guest:
		guest = true
		if FileAccess.file_exists(BACKUP) or FileAccess.file_exists(NO_BACKUP):
			pass                   # (a rejoin: the backup already holds your own map)
		elif FileAccess.file_exists(Terrain.SAVE_PATH):
			DirAccess.copy_absolute(ProjectSettings.globalize_path(Terrain.SAVE_PATH),
				ProjectSettings.globalize_path(BACKUP))
		else:
			FileAccess.open(NO_BACKUP, FileAccess.WRITE).store_8(1)
	if bytes.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Terrain.SAVE_PATH))
	else:
		var f := FileAccess.open(Terrain.SAVE_PATH, FileAccess.WRITE)
		if f == null:
			leave()
			status = "Couldn't write the shared map."
			return
		f.store_buffer(bytes)
		f.close()
	status = "Opening the shared map…"
	_refresh_ui()
	_reload()


func _stop_autosave() -> void:
	_save_t = -1.0
	if is_instance_valid(build):
		build.cancel_autosave()


func _reload() -> void:
	if is_instance_valid(build):
		resume = true
		resume_at = build.focus
		resume_dir = Vector3(-sin(build.yaw), 0, -cos(build.yaw))
	terrain = null
	build = null
	_clear_markers()
	get_tree().paused = false
	get_tree().reload_current_scene()


# ------------------------------------------------------------------ collaborators

func _add_peer(slot: int, peer_name: String) -> void:
	if slot <= 0 or slot == you:
		return
	_drop_peer(slot)
	peers[slot] = {"name": peer_name, "p": Vector3.INF, "r": 4.0, "marker": null}
	_refresh_ui()


func _drop_peer(slot: int) -> void:
	if peers.has(slot):
		var m: Variant = peers[slot]["marker"]
		if is_instance_valid(m):
			(m as Node).queue_free()
		peers.erase(slot)
		_refresh_ui()


func _clear_peers() -> void:
	for s: int in peers.keys():
		_drop_peer(s)


func _clear_markers() -> void:
	for p: Dictionary in peers.values():
		if is_instance_valid(p["marker"]):
			(p["marker"] as Node).queue_free()
		p["marker"] = null


func _color(slot: int) -> Color:
	return COLORS[(slot - 1) % COLORS.size()]


## Each collaborator's brush: a ring the size of their brush, a post and their name.
func _update_markers(delta: float) -> void:
	for slot: int in peers:
		var p: Dictionary = peers[slot]
		var m: Node3D = p["marker"] if is_instance_valid(p["marker"]) else null
		if m == null:
			m = _make_marker(str(p["name"]), _color(slot))
			_markers.add_child(m)
			p["marker"] = m
		var at: Vector3 = p["p"]
		m.visible = at != Vector3.INF
		if m.visible:
			var k := 1.0 - exp(-14.0 * delta)
			m.position = at if m.position == Vector3.ZERO else m.position.lerp(at, k)
			var ring := m.get_child(0) as Node3D
			ring.scale = ring.scale.lerp(Vector3.ONE * float(p["r"]), k)


func _make_marker(peer_name: String, c: Color) -> Node3D:
	var root := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = c
	mat.no_depth_test = true
	mat.render_priority = 2
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.94
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 4
	ring.mesh = torus
	ring.material_override = mat
	ring.position.y = 0.15
	root.add_child(ring)
	var post := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.05
	cyl.height = 2.6
	post.mesh = cyl
	post.material_override = mat
	post.position.y = 1.3
	root.add_child(post)
	var tag := Label3D.new()
	tag.text = peer_name
	tag.modulate = c
	tag.outline_size = 8
	tag.font_size = 36
	tag.pixel_size = 0.0007
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.position.y = 2.9
	root.add_child(tag)
	return root


# ------------------------------------------------------------------ panel

func _build_ui() -> void:
	_ui = PanelContainer.new()
	_ui.theme = UiStyle.theme()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.055, 0.042, 0.9)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(12)
	_ui.add_theme_stylebox_override("panel", style)
	# top-left under the Workshop toolbar (its settings card is on the right)
	_ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_ui.offset_left = 16
	_ui.offset_top = 128
	_ui.custom_minimum_size.x = 240
	add_child(_ui)
	_ui_box = VBoxContainer.new()
	_ui_box.add_theme_constant_override("separation", 6)
	_ui.add_child(_ui_box)
	_ui.visible = false
	_refresh_ui()


func _refresh_ui() -> void:
	if _ui_box == null:
		return
	for c in _ui_box.get_children():
		_ui_box.remove_child(c)
		c.queue_free()
	_code_edit = null
	var top := HBoxContainer.new()
	var title := UiStyle.label("BUILD TOGETHER", 15, UiStyle.ACCENT_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	if state == State.OFF and not guest:
		var x := Button.new()
		x.text = "×"
		x.flat = true
		x.focus_mode = Control.FOCUS_NONE
		x.tooltip_text = "Close (MAP ▾ > Build together… opens it again)"
		x.pressed.connect(func() -> void: panel_open = false)
		top.add_child(x)
	_ui_box.add_child(top)
	if state == State.OFF:
		if guest:
			_note("You left session %s. You're on the shared map." % code)
			_button("Rejoin " + code, join.bind(code))
			_button("Leave, restore my map", leave.bind(false))
			_button("Keep the shared map", leave.bind(true))
		else:
			_note("Edit this map live with friends.")
			_button("Host a session", host)
			var row := HBoxContainer.new()
			_code_edit = LineEdit.new()
			_code_edit.placeholder_text = "CODE"
			_code_edit.max_length = 6
			_code_edit.custom_minimum_size.x = 110
			_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_code_edit.text_submitted.connect(func(t: String) -> void:
				_code_edit.release_focus()
				join(t))
			row.add_child(_code_edit)
			var b := Button.new()
			b.text = "Join"
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(func() -> void: join(_code_edit.text))
			row.add_child(b)
			_ui_box.add_child(row)
			_note("Joining opens the host's map; yours comes back when you leave.")
	else:
		var head := UiStyle.label("Code  " + code, 22, Color.WHITE)
		head.mouse_filter = Control.MOUSE_FILTER_PASS
		_ui_box.add_child(head)
		_people()
		_button("Copy code", func() -> void: DisplayServer.clipboard_set(code))
		if guest or not is_host():
			_button("Leave, restore my map", leave.bind(false))
			_button("Leave, keep the shared map", leave.bind(true))
		else:
			_button("End / leave session", leave.bind(false))
	if status != "":
		_note(status)


func _people() -> void:
	var me := HBoxContainer.new()
	me.add_child(UiStyle.label("●", 14, _color(you) if you > 0 else Color.WHITE))
	me.add_child(UiStyle.label("%s (you)%s" % [Account.user_name, "  · host" if is_host() else ""], 13))
	_ui_box.add_child(me)
	for slot: int in peers:
		var row := HBoxContainer.new()
		row.add_child(UiStyle.label("●", 14, _color(slot)))
		row.add_child(UiStyle.label(str(peers[slot]["name"]) + ("  · host" if slot == host_slot else ""), 13))
		_ui_box.add_child(row)


func _note(text: String) -> void:
	var l := UiStyle.label(text, 12, Color("#8e9297"))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 220
	_ui_box.add_child(l)


func _button(text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE          # Space / Enter in the Workshop must not press it
	b.pressed.connect(action)
	_ui_box.add_child(b)
