class_name Account
extends RefCounted
## The player's community account (server/share_server.py): username + password, kept signed
## in with a session token in user://account.cfg (the password is never stored).
##
## Everything that talks to the share server goes through request(), which adds the token.
## The same account and token are meant for multiplayer later (friends, presence).

const CFG := "user://account.cfg"

static var token := ""
static var user_name := ""
static var user_id := 0
## A moderator account (users.admin on the share server): may delete anyone's maps and outfits.
## Read from GET /api/me by refresh_me(); never trusted by the server, only used to show buttons.
static var is_admin := false
static var server := ""
static var _loaded := false
static var _override := ""


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	cf.load(CFG)
	token = str(cf.get_value("account", "token", ""))
	user_name = str(cf.get_value("account", "name", ""))
	user_id = int(cf.get_value("account", "id", 0))
	# this build's server (the beta build has its own); an address typed in the Account tab wins.
	# Builds share saved data on the web (same site), so old share.cfg addresses aren't reused.
	_override = str(cf.get_value("account", "server_override", ""))
	server = _override
	if server == "":
		server = str(ProjectSettings.get_setting_with_override("application/config/share_server"))


static func signed_in() -> bool:
	ensure_loaded()
	return token != ""


static func set_server(address: String) -> void:
	ensure_loaded()
	server = address.strip_edges().trim_suffix("/")
	var default := str(ProjectSettings.get_setting_with_override("application/config/share_server"))
	_override = "" if server == default else server
	_save()


static func _save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("account", "token", token)
	cf.set_value("account", "name", user_name)
	cf.set_value("account", "id", user_id)
	cf.set_value("account", "server_override", _override)
	cf.save(CFG)


static func _forget() -> void:
	token = ""
	user_name = ""
	user_id = 0
	is_admin = false
	_save()


## [ok, status, parsed JSON (or raw bytes when raw)]. `host` owns the HTTPRequest node.
static func request(host: Node, method: int, path: String, body: Variant = null, raw := false) -> Array:
	ensure_loaded()
	if server == "":
		return [false, 0, {"error": "no community server set (profile button: Account)"}]
	var http := HTTPRequest.new()
	http.timeout = 30.0
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if token != "":
		headers.append("Authorization: Bearer " + token)
	var err := http.request(server + path, headers, method, "" if body == null else JSON.stringify(body))
	if err != OK:
		http.queue_free()
		return [false, 0, {"error": "could not start the request (%d)" % err}]
	var res: Array = await http.request_completed
	http.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return [false, 0, {"error": "server unreachable"}]
	var code: int = res[1]
	var bytes: PackedByteArray = res[3]
	if raw:
		return [code == 200, code, bytes]
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if parsed is not Dictionary:
		parsed = {"error": "bad reply (HTTP %d)" % code}
	if code == 401 and token != "" and str(parsed.get("error", "")) == "sign in first":
		_forget()            # the session ended (signed out elsewhere, password changed, expired)
		parsed["error"] = "You were signed out. Sign in again with the profile button on the home screen."
	return [code >= 200 and code < 300, code, parsed]


## Sign in (create = false) or create the account; returns "" or an error message.
static func sign_in(host: Node, name: String, password: String, create: bool) -> String:
	var r := await request(host, HTTPClient.METHOD_POST, "/api/auth/" + ("register" if create else "login"),
		{"name": name.strip_edges(), "password": password})
	if not r[0]:
		return str(r[2].get("error", "could not sign in"))
	token = str(r[2].token)
	user_name = str(r[2].user.name)
	user_id = int(r[2].user.id)
	_save()
	return ""


static func sign_out(host: Node) -> void:
	if token != "":
		await request(host, HTTPClient.METHOD_POST, "/api/auth/logout", {})
	_forget()


## Asks the server who you are (and marks you online); updates is_admin. Returns is_admin.
static func refresh_me(host: Node) -> bool:
	if not signed_in():
		is_admin = false
		return false
	var r := await request(host, HTTPClient.METHOD_GET, "/api/me")
	if r[0]:
		is_admin = bool(r[2].get("admin", false))
	return is_admin
