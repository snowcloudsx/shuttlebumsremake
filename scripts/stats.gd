class_name PlayStats
extends Node
## Anonymous play stats (Settings > Online > Share anonymous stats, on unless turned off): how
## long people play, what they spend the time on (riding, the Workshop, replays, the Garage,
## menus), which maps, keyboard or controller, crashes and big airs, which options are in use,
## and whether they come back. Sent to the community server (server/share_server.py,
## POST /api/stats) a little after the game starts and then once a minute, one row per session
## that the server updates in place, so a crash or a closed window loses at most a minute.
##
## Anonymous: a random install ID made on first launch (user://stats.cfg) and a random session
## ID per launch. No names, accounts, chat, map contents or IP addresses. Only release builds
## send (exports); running from the editor or `godot --path .` never does (or --stats to test).
## tools/stats_report.py reads the results.

const SEND_FIRST := 20.0          # s after launch: short sessions count too
const SEND_EVERY := 60.0
const CFG := "user://stats.cfg"

var main: Node
var _install := ""
var _session := ""
var _t := {}                      # activity -> seconds
var _maps := {}                   # built-in map -> seconds riding ("Other" for community / custom)
var _n := {"crash": 0, "big_air": 0, "sessions_before": 0}
var _secs := 0.0
var _send_in := SEND_FIRST
var _pad := false                 # the last input came from a controller
var _was_crashed := false
var _air := 0.0
var _req: HTTPRequest
var _map_t := 0.0
var _map := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS          # menus count too
	_req = HTTPRequest.new()
	_req.timeout = 10.0
	add_child(_req)
	var cf := ConfigFile.new()
	cf.load(CFG)
	_install = str(cf.get_value("stats", "install", ""))
	if not _valid_id(_install):
		_install = _hex(16)
	_n["sessions_before"] = int(cf.get_value("stats", "sessions", 0))
	cf.set_value("stats", "install", _install)
	cf.set_value("stats", "sessions", int(_n["sessions_before"]) + 1)
	cf.save(CFG)
	_session = _hex(16)


static func _valid_id(s: String) -> bool:
	return s.length() == 32 and s.is_valid_hex_number()


static func _hex(bytes: int) -> String:
	return Crypto.new().generate_random_bytes(bytes).hex_encode()


## Only real players' games: exports, the setting on, not the automated tests.
func _sending() -> bool:
	if main == null or bool(main.get("_auto")):
		return false
	if OS.is_debug_build() and not OS.get_cmdline_user_args().has("--stats"):
		return false
	var hud = main.get("hud")
	return hud != null and bool(hud.settings.get("share_stats", true))


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.4):
		_pad = true
	elif event is InputEventKey or event is InputEventMouseButton:
		_pad = false


func _add(key: String, d: float) -> void:
	_t[key] = float(_t.get(key, 0.0)) + d


func _process(delta: float) -> void:
	if main == null or not is_instance_valid(main):
		return
	delta = minf(delta, 1.0)                         # a hitch or a suspended laptop isn't play time
	_secs += delta
	_add(_activity(), delta)
	var net = main.get("net")
	if net and int(net.get("state")) == int(Net.State.ONLINE):
		_add("online", delta)
	var train = main.get("train")
	if train and bool(train.get("running")):
		_add("train", delta)
	var bike = main.get("bike")
	if _activity() == "ride" and bike and is_instance_valid(bike):
		_add("ride_pad" if _pad else "ride_keys", delta)
		var crashed := bool(bike.get("is_crashed"))
		if crashed and not _was_crashed:
			_n["crash"] = int(_n["crash"]) + 1
		_was_crashed = crashed
		var air := float(bike.get("since_ground")) if bike.get("since_ground") != null else 0.0
		if air < _air and _air >= 1.0:
			_n["big_air"] = int(_n["big_air"]) + 1       # a second or more off the ground, just landed
		_air = air
		_map_t += delta
	if _map_t >= 5.0:
		_map = _map_name()
		_maps[_map] = float(_maps.get(_map, 0.0)) + _map_t
		_map_t = 0.0
	_send_in -= delta
	if _send_in <= 0.0:
		_send_in = SEND_EVERY
		send()


## What the player is doing now (one at a time; "online" and "train" are counted on top).
func _activity() -> String:
	var replay = main.get("replay")
	if replay and bool(replay.get("active")):
		return "replay"
	var build = main.get("build")
	if build and bool(build.get("active")):
		return "workshop"
	var hud = main.get("hud")
	if hud and hud.get("_garage") != null:
		return "garage"
	var community = main.get("community")
	if community and community.visible:
		return "community"
	if hud and hud.is_menu_open():
		return "menu"
	return "ride"


func _map_name() -> String:
	var terrain = main.get("terrain")
	var title := str(terrain.map_title()) if terrain and terrain.has_method("map_title") else str(main.get("map_name"))
	return title if title in Terrain.STYLE_NAMES else "Other"    # player-made map names stay private


## The options people actually use (true / false, or a number).
func _flags() -> Dictionary:
	var hud = main.get("hud")
	var s: Dictionary = hud.settings if hud else {}
	var media = main.get("media")
	var sp = media.get("spotify") if media else null
	return {
		"pad_connected": not Input.get_connected_joypads().is_empty(),
		"signed_in": Account.signed_in(),
		"online": bool(s.get("online", true)),
		"day_cycle": float(s.get("w_speed", 0.0)) > 0.0,
		"changing_weather": bool(s.get("w_changing", false)),
		"music_app": bool(s.get("music_app", false)),
		"spotify": sp != null and sp.active(),
		"analog_whips": bool(s.get("analog_whips", false)),
		"build_whips": bool(s.get("build_whips", false)),
		"air_controls": bool(s.get("air_controls", true)),
		"button_whips": bool(s.get("button_whips", false)),
		"gfx_preset": int(s.get("gfx_preset", -1)),
		"cam_mode": int(s.get("cam_mode", -1)),
	}


func send() -> void:
	if not _sending() or _req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	if _map_t > 0.0:
		_maps[_map_name()] = float(_maps.get(_map_name(), 0.0)) + _map_t
		_map_t = 0.0
	var t := {}
	for k: String in _t:
		t[k] = roundi(float(_t[k]))
	var maps := {}
	for k: String in _maps:
		maps[k] = roundi(float(_maps[k]))
	var body := {"install": _install, "session": _session, "v": str(BuildInfo.VERSION),
		"os": "Web" if OS.has_feature("web") else OS.get_name(), "secs": roundi(_secs),
		"t": t, "maps": maps, "n": _n, "flags": _flags()}
	Account.ensure_loaded()
	if Account.server == "":
		return
	_req.request(Account.server.trim_suffix("/") + "/api/stats", ["Content-Type: application/json"],
		HTTPClient.METHOD_POST, JSON.stringify(body))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		send()                    # best effort: the last minute, as the game closes
