class_name SpotifyLink
extends Node
## Settings > Sound > Spotify: your Spotify account, through Spotify's Web API. Reads what's
## playing on any of your devices (title, artist, cover, where the song is) and, with Spotify
## Premium, plays / pauses and skips. MediaControl hands over to this while it's connected, so
## the pause menu's player, the music keys and the HUD's now-playing card all use it.
##
## Signing in (Authorization Code with PKCE: no secret in the game):
##   1. connect_account() opens Spotify's sign-in page in the browser.
##   2. Spotify sends the browser on to REDIRECT (site/spotify-connect/index.html on our site).
##   3. That page passes the one-time code to the game: on a computer it forwards to a little
##      listener the game runs on 127.0.0.1 (the port is in `state`); in the web build it leaves
##      it in localStorage (same site), where the game picks it up.
##   4. The game swaps the code for tokens at Spotify. The refresh token is kept in
##      user://spotify.cfg, so you stay connected; Disconnect forgets it.
##
## The client ID is the app's public ID from the Spotify developer dashboard (project setting
## loam/spotify_client_id). The dashboard's client secret is never needed and never goes in the game.

signal changed                    # info() or the connection changed

const REDIRECT := "https://dirt.schoolcalender.org/spotify-connect"
const SCOPES := "user-read-currently-playing user-read-playback-state user-modify-playback-state"
const AUTH_URL := "https://accounts.spotify.com/authorize"
const TOKEN_URL := "https://accounts.spotify.com/api/token"
const API := "https://api.spotify.com/v1"
const SAVE := "user://spotify.cfg"
const PORTS := [43821, 43822, 43823, 43824, 43825]
const POLL := 2.0                 # seconds between reads of what's playing
const CONNECT_TIMEOUT := 300.0    # s to finish signing in in the browser

enum State { OFF, CONNECTING, ON }

var state := State.OFF
var user_name := ""
var art: Texture2D                # the cover of what's playing (null until it's loaded)
var error := ""                   # the last problem, in words ("" = fine)

var _client_id := ""
var _refresh := ""
var _access := ""
var _expires := 0.0               # unix time the access token runs out
var _verifier := ""
var _state_key := ""
var _server: TCPServer
var _peers: Array[StreamPeerTCP] = []
var _connect_left := 0.0
var _poll_in := 0.0
var _backoff := 0.0
var _info := {}                   # same keys as MediaControl.info()
var _art_url := ""
var playback_denied := false
var _pending_cmd := ""            # a command waiting for a fresh token
var _req_poll: HTTPRequest
var _req_cmd: HTTPRequest
var _req_token: HTTPRequest
var _req_art: HTTPRequest
var _req_me: HTTPRequest


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not StoreBuild.steam():
		_client_id = str(ProjectSettings.get_setting("loam/spotify_client_id", "")).strip_edges()
	_req_poll = _request(_on_poll)
	_req_cmd = _request(_on_cmd)
	_req_token = _request(_on_token)
	_req_art = _request(_on_art)
	_req_me = _request(_on_me)
	var cf := ConfigFile.new()
	if cf.load(SAVE) == OK:
		_refresh = str(cf.get_value("auth", "refresh_token", ""))
		user_name = str(cf.get_value("auth", "name", ""))
	if _refresh != "" and configured():
		state = State.ON
		_refresh_token()


func _request(done: Callable) -> HTTPRequest:
	var r := HTTPRequest.new()
	r.timeout = 12.0
	r.request_completed.connect(done)
	add_child(r)
	return r


## Whether the game has a Spotify app ID to sign in with.
func configured() -> bool:
	return _client_id != ""


## Connected and reading: MediaControl uses this instead of the computer's media controls.
func active() -> bool:
	return state == State.ON


## Same shape as MediaControl.info(): app, title, artist, playing, position, length (s), at (ms), error.
func info() -> Dictionary:
	var d := _info.duplicate()
	if error != "":
		d["error"] = error
	return d


# ---------------------------------------------------------------- signing in

func connect_account() -> void:
	if not configured():
		error = "No Spotify app ID in this build yet"
		changed.emit()
		return
	disconnect_account(false)
	_verifier = _random_text(64)
	var challenge := Marshalls.raw_to_base64(_sha256(_verifier.to_utf8_buffer())) \
		.replace("+", "-").replace("/", "_").replace("=", "")
	var web := OS.has_feature("web")
	if web:
		_state_key = "loam-w-" + _random_text(16)
		JavaScriptBridge.eval("localStorage.removeItem('loam_spotify')", true)
	else:
		_server = TCPServer.new()
		var port := 0
		for p: int in PORTS:
			if _server.listen(p, "127.0.0.1") == OK:
				port = p
				break
		if port == 0:
			_server = null
			error = "Couldn't open a port to sign in with (another Loam signing in?)"
			changed.emit()
			return
		_state_key = "loam-d%d-%s" % [port, _random_text(16)]
	var q := {"client_id": _client_id, "response_type": "code", "redirect_uri": REDIRECT,
		"code_challenge_method": "S256", "code_challenge": challenge, "scope": SCOPES, "state": _state_key}
	var url := AUTH_URL + "?" + _query(q)
	if web:
		JavaScriptBridge.eval("window.open(%s, '_blank')" % JSON.stringify(url), true)
	else:
		OS.shell_open(url)
	state = State.CONNECTING
	error = ""
	_connect_left = CONNECT_TIMEOUT
	changed.emit()


## Forget the account (and the saved sign-in).
func disconnect_account(emit := true) -> void:
	playback_denied = false
	_stop_server()
	_refresh = ""
	_access = ""
	_info = {}
	art = null
	_art_url = ""
	user_name = ""
	error = ""
	state = State.OFF
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	if emit:
		changed.emit()


func _stop_server() -> void:
	if _server:
		_server.stop()
		_server = null
	for p in _peers:
		p.disconnect_from_host()
	_peers.clear()


## The browser coming back through the callback page (computer: the local listener).
func _poll_server() -> void:
	while _server and _server.is_connection_available():
		_peers.append(_server.take_connection())
	for p: StreamPeerTCP in _peers.duplicate():
		p.poll()
		if p.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_peers.erase(p)
			continue
		var n: int = p.get_available_bytes()
		if n <= 0:
			continue
		var head: String = p.get_utf8_string(n)
		var line: String = head.get_slice("\r\n", 0)          # GET /callback?code=..&state=.. HTTP/1.1
		var path: String = line.get_slice(" ", 1)
		var ok := false
		var msg := "Something went wrong. Go back to Loam and try again."
		if path.begins_with("/callback"):
			var q := _parse_query(path.get_slice("?", 1))
			print("Spotify: browser came back (%s)" % ("code" if q.has("code") else "error=" + str(q.get("error", "?"))))
			if str(q.get("state", "")) == _state_key and q.has("code"):
				ok = true
				msg = "Spotify is connected to Loam. You can close this tab and go back to the game."
				_exchange(str(q["code"]))
			elif q.has("error"):
				msg = "Spotify said: %s. Go back to Loam to try again." % str(q["error"]).xml_escape()
				_fail("Spotify sign-in was cancelled" if str(q["error"]) == "access_denied" else "Spotify sign-in failed")
		var body := ("<!DOCTYPE html><meta charset=utf-8><title>Loam</title><body style=\"font:18px system-ui;"
			+ "background:#1d1a17;color:#efe7da;display:grid;place-items:center;height:90vh\"><p>%s</p>") % msg
		var resp := "HTTP/1.1 %s\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [
			"200 OK" if ok or path.begins_with("/callback") else "404 Not Found", body.to_utf8_buffer().size()]
		p.put_data((resp + body).to_utf8_buffer())
		p.disconnect_from_host()
		_peers.erase(p)
		if ok:
			_stop_server()


## Web build: the callback page left the code in localStorage.
func _poll_storage() -> void:
	var raw = JavaScriptBridge.eval("localStorage.getItem('loam_spotify')", true)
	if raw == null or str(raw) == "":
		return
	var d = JSON.parse_string(str(raw))
	if not d is Dictionary or str(d.get("state", "")) != _state_key:
		return
	JavaScriptBridge.eval("localStorage.removeItem('loam_spotify')", true)
	if str(d.get("code", "")) != "":
		_exchange(str(d["code"]))
	else:
		_fail("Spotify sign-in was cancelled")


func _fail(why: String) -> void:
	_stop_server()
	state = State.OFF
	error = why
	changed.emit()


func _exchange(code: String) -> void:
	_req_token.cancel_request()
	_req_token.request(TOKEN_URL, ["Content-Type: application/x-www-form-urlencoded"], HTTPClient.METHOD_POST,
		_query({"grant_type": "authorization_code", "code": code, "redirect_uri": REDIRECT,
			"client_id": _client_id, "code_verifier": _verifier}))


func _refresh_token() -> void:
	if _refresh == "" or _req_token.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	_req_token.request(TOKEN_URL, ["Content-Type: application/x-www-form-urlencoded"], HTTPClient.METHOD_POST,
		_query({"grant_type": "refresh_token", "refresh_token": _refresh, "client_id": _client_id}))


func _on_token(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	var d = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
	if result != HTTPRequest.RESULT_SUCCESS:
		error = "Can't reach Spotify"
		_poll_in = 10.0                               # try again in a bit (offline?)
		changed.emit()
		return
	if code != 200 or not d is Dictionary or not d.has("access_token"):
		var why := str(d.get("error", "")) if d is Dictionary else ""
		print("Spotify: token request failed: HTTP %d %s" % [code, body.get_string_from_utf8().left(400)])
		if why == "invalid_grant":
			disconnect_account(false)
			error = "Spotify sign-in ran out: connect again"
		else:
			state = State.OFF if state == State.CONNECTING else state
			error = "Spotify sign-in failed (%d %s)" % [code, why]
		changed.emit()
		return
	_access = str(d["access_token"])
	_expires = Time.get_unix_time_from_system() + float(d.get("expires_in", 3600)) - 60.0
	if str(d.get("refresh_token", "")) != "":
		_refresh = str(d["refresh_token"])            # Spotify may hand out a new one: keep the newest
	var first := state != State.ON
	state = State.ON
	error = ""
	_connect_left = 0.0
	_save()
	if first or user_name == "":
		_req_me.cancel_request()
		_req_me.request(API + "/me", _auth())
	_poll_in = 0.0
	if _pending_cmd != "":
		var c := _pending_cmd
		_pending_cmd = ""
		command(c)
	changed.emit()


func _on_me(_r: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if code != 200:
		print("Spotify: /me HTTP %d %s" % [code, body.get_string_from_utf8().left(400)])
		if code == 403:
			error = _api_error(code, body)
			changed.emit()
		return
	var d = JSON.parse_string(body.get_string_from_utf8())
	if d is Dictionary:
		user_name = str(d.get("display_name", d.get("id", "")))
		_save()
		changed.emit()


func _save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("auth", "refresh_token", _refresh)
	cf.set_value("auth", "name", user_name)
	cf.save(SAVE)


# ---------------------------------------------------------------- reading and controlling

func _process(delta: float) -> void:
	if state == State.CONNECTING:
		_connect_left -= delta
		if _connect_left <= 0.0:
			_fail("Spotify sign-in timed out")
			return
		if _server:
			_poll_server()
		elif OS.has_feature("web"):
			_poll_storage()
		return
	if state != State.ON:
		return
	_poll_in -= delta
	if _poll_in > 0.0:
		return
	_poll_in = maxf(POLL, _backoff)
	if _access == "" or Time.get_unix_time_from_system() >= _expires:
		_refresh_token()
		return
	if _req_poll.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
		_req_poll.request(API + "/me/player?additional_types=episode", _auth())


func _auth() -> PackedStringArray:
	return PackedStringArray(["Authorization: Bearer " + _access])


func _on_poll(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		error = "Can't reach Spotify"
		changed.emit()
		return
	_backoff = 0.0
	match code:
		403:
			playback_denied = true
			_poll_in = 60.0
			error = "Spotify playback denied. Use Sound > Music app with desktop Spotify."
			_set_info({"app": "Spotify", "title": "", "playing": false})
		200:
			playback_denied = false
			_read_player(body)
		204:
			playback_denied = false
			error = ""
			_set_info({"app": "Spotify", "title": "", "playing": false})
		401:
			_access = ""
			_poll_in = 0.0
		429:
			_backoff = clampf(float(_header(headers, "retry-after")), 5.0, 120.0)
		_:
			error = _api_error(code, body)
			print("Spotify: /me/player HTTP %d %s" % [code, body.get_string_from_utf8().left(400)])
			changed.emit()


func _read_player(body: PackedByteArray) -> void:
	var d = JSON.parse_string(body.get_string_from_utf8())
	if not d is Dictionary:
		return
	var item = d.get("item")
	var out := {"app": "Spotify", "title": "", "artist": "", "playing": bool(d.get("is_playing", false)),
		"position": float(d.get("progress_ms", 0)) / 1000.0, "length": 0.0}
	var device = d.get("device")
	if device is Dictionary and str(device.get("name", "")) != "":
		out["app"] = "Spotify · " + str(device["name"])
	var cover := ""
	if item is Dictionary:
		out["title"] = str(item.get("name", ""))
		out["length"] = float(item.get("duration_ms", 0)) / 1000.0
		var names := []
		for a in item.get("artists", []):
			names.append(str(a.get("name", "")))
		if names.is_empty() and item.get("show") is Dictionary:
			names.append(str(item["show"].get("name", "")))     # a podcast episode
		out["artist"] = ", ".join(names)
		var images = item.get("album", {}).get("images", []) if item.get("album") is Dictionary else item.get("images", [])
		cover = _pick_image(images)
	error = ""
	_set_info(out)
	if cover != _art_url:
		_art_url = cover
		art = null
		_req_art.cancel_request()
		if cover != "":
			_req_art.request(cover)


## The smallest cover that's still at least 64 px (they come largest first).
static func _pick_image(images: Array) -> String:
	var best := ""
	for im in images:
		if im is Dictionary:
			best = str(im.get("url", ""))
			if int(im.get("width", 0)) <= 300:
				break
	return best


func _on_art(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var img := Image.new()
	if img.load_jpg_from_buffer(body) != OK and img.load_png_from_buffer(body) != OK:
		return
	art = ImageTexture.create_from_image(img)
	changed.emit()


func _set_info(d: Dictionary) -> void:
	d["at"] = Time.get_ticks_msec()
	var old := _info
	_info = d
	for k in ["app", "title", "artist", "playing"]:
		if old.get(k) != d.get(k):
			changed.emit()
			return


## playpause, next or prev (Spotify Premium; the free tier only reads what's playing).
func command(cmd: String) -> void:
	if state != State.ON:
		return
	if _access == "" or Time.get_unix_time_from_system() >= _expires:
		_pending_cmd = cmd
		_refresh_token()
		return
	var method := HTTPClient.METHOD_POST
	var url := API + "/me/player/"
	match cmd:
		"playpause":
			method = HTTPClient.METHOD_PUT
			url += "pause" if _info.get("playing", false) else "play"
			_info["playing"] = not _info.get("playing", false)    # show it now; the next read confirms
			_info["position"] = position_now()
			_info["at"] = Time.get_ticks_msec()
		"next":
			url += "next"
		"prev":
			url += "previous"
		_:
			return
	_req_cmd.cancel_request()
	_req_cmd.request(url, _auth(), method, "")
	changed.emit()


func _on_cmd(_r: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if code == 401:
		_access = ""
	elif code == 403:
		print("Spotify: command HTTP 403 %s" % body.get_string_from_utf8().left(400))
		var why := _api_error(code, body)
		error = why if why.contains("dashboard") else "Play / pause and skip need Spotify Premium"
	elif code == 404:
		error = "Start Spotify on a device first"
	elif code >= 400:
		var d = JSON.parse_string(body.get_string_from_utf8())
		error = "Spotify: " + (str(d["error"].get("message", code)) if d is Dictionary and d.get("error") is Dictionary else str(code))
	_poll_in = 0.4                                    # read the new state soon
	changed.emit()


## Where the song is now (seconds), counting on from the last read while it plays.
func position_now() -> float:
	var p: float = _info.get("position", 0.0)
	if _info.get("playing", false):
		p += (Time.get_ticks_msec() - int(_info.get("at", 0))) / 1000.0
	var length: float = _info.get("length", 0.0)
	return minf(p, length) if length > 0.0 else p


# ---------------------------------------------------------------- bits

## Spotify's reason in words. A 403 on reading usually means the account isn't on the app's
## User Management list (the app is in development mode).
static func _api_error(code: int, body: PackedByteArray) -> String:
	var d = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
	var msg := ""
	if d is Dictionary and d.get("error") is Dictionary:
		msg = str(d["error"].get("message", ""))
	if code == 403 and (msg.to_lower().contains("registered") or msg.to_lower().contains("dashboard") or msg == ""):
		return "This Spotify account isn't on the app's list yet (developer dashboard › User Management)"
	return "Spotify %d: %s" % [code, msg] if msg != "" else "Spotify error %d" % code

static func _header(headers: PackedStringArray, name: String) -> String:
	for h in headers:
		if h.to_lower().begins_with(name + ":"):
			return h.get_slice(":", 1).strip_edges()
	return ""


static func _query(d: Dictionary) -> String:
	var parts := PackedStringArray()
	for k: String in d:
		parts.append(k.uri_encode() + "=" + str(d[k]).uri_encode())
	return "&".join(parts)


static func _parse_query(q: String) -> Dictionary:
	var out := {}
	for part in q.split("&", false):
		out[part.get_slice("=", 0).uri_decode()] = part.get_slice("=", 1).uri_decode() if part.contains("=") else ""
	return out


static func _random_text(n: int) -> String:
	const CHARS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
	var bytes := Crypto.new().generate_random_bytes(n)
	var s := ""
	for b in bytes:
		s += CHARS[b % CHARS.length()]
	return s


static func _sha256(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()
