class_name Updater
extends CanvasLayer
## Desktop auto-update (Settings > Auto-update; the web build updates itself on reload).
##
## deploy_desktop.sh puts a new game pack on the server next to the web build:
##   <share server>/desktop/version.json  {"version", "pck", "size", "sha256", "engine"}
##   <share server>/desktop/<pck>
## (share server = Account.server, so a beta build follows the beta site.) At start and every
## CHECK_EVERY seconds the game reads version.json; a newer version for the same engine is
## downloaded in the background to user://update/ready.pck (checked against size + sha256).
## Installing means replacing the pack next to the exe, which is open while the game runs (and
## release builds can't be pointed at another pack), so a small batch file does it: the game
## writes user://update/apply.bat, starts it and quits; it waits for the game to close, moves
## ready.pck over the game's pack and starts the game again. That happens first thing at start
## (boot()) when a newer pack is waiting, or straight away with "Restart now". If the pack can't
## be replaced (the game folder isn't writable) the game starts as it was and that version is
## not tried again (failed.json).
## Only exported desktop builds with a version (BuildInfo.VERSION > 0) take part.

const DIR := "user://update"
const READY_PCK := "user://update/ready.pck"
const READY_JSON := "user://update/ready.json"
const PART := "user://update/download.part"
const FAILED_JSON := "user://update/failed.json"
const APPLY_BAT := "user://update/apply.bat"
const CHECK_EVERY := 600.0

var _http: HTTPRequest
var _busy := false
var _want := {}
var _t := 5.0
var _banner: PanelContainer
var _banner_text: Label


static func active_build() -> bool:
	return BuildInfo.VERSION > 0 and OS.has_feature("windows") and not OS.has_feature("editor") \
		and not OS.has_feature("web")


static func setting_on() -> bool:
	var cf := ConfigFile.new()
	if cf.load("user://settings.cfg") != OK:
		return true
	return bool(cf.get_value("settings", "auto_update", true))


static func ready_version() -> int:
	if not FileAccess.file_exists(READY_PCK) or not FileAccess.file_exists(READY_JSON):
		return 0
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(READY_JSON))
	return int(meta.get("version", 0)) if meta is Dictionary else 0


## main, before anything else. True: the game is closing to install an update (stop setting up).
static func boot(tree: SceneTree) -> bool:
	if not active_build():
		return false
	var v := ready_version()
	if v <= 0:
		return false
	if v <= BuildInfo.VERSION:
		_forget_ready()               # installed (or older than this build)
		return false
	return setting_on() and restart_into_update(tree)


## Hand over to apply.bat (swap the pack, start the game again) and quit.
static func restart_into_update(tree: SceneTree) -> bool:
	var exe := OS.get_executable_path()
	var target := exe.get_base_dir().path_join(exe.get_file().get_basename().trim_suffix(".console") + ".pck")
	var win := func(p: String) -> String: return p.replace("/", "\\")
	var args := ""
	for a in OS.get_cmdline_args():
		args += " \"%s\"" % a
	if not OS.get_cmdline_user_args().is_empty():
		args += " --"
		for a in OS.get_cmdline_user_args():
			args += " \"%s\"" % a
	var pid := OS.get_process_id()
	var bat := "\r\n".join([
		"@echo off",
		":wait",
		"tasklist /FI \"PID eq %d\" 2>nul | find \"%d\" >nul" % [pid, pid],
		"if not errorlevel 1 (",
		"  ping -n 2 127.0.0.1 >nul",
		"  goto wait",
		")",
		"copy /y \"%s\" \"%s.new\" >nul || goto failed" % [win.call(_abs(READY_PCK)), win.call(target)],
		"move /y \"%s.new\" \"%s\" >nul || goto failed" % [win.call(target), win.call(target)],
		"del \"%s\" \"%s\" >nul 2>&1" % [win.call(_abs(READY_PCK)), win.call(_abs(READY_JSON))],
		"goto run",
		":failed",
		"move /y \"%s\" \"%s\" >nul 2>&1" % [win.call(_abs(READY_JSON)), win.call(_abs(FAILED_JSON))],
		":run",
		"start \"\" \"%s\"%s" % [win.call(exe), args],
		""])
	var f := FileAccess.open(APPLY_BAT, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(bat)
	f.close()
	if OS.create_process("cmd.exe", ["/c", win.call(_abs(APPLY_BAT))]) <= 0:
		return false
	tree.quit()
	return true


static func _abs(p: String) -> String:
	return ProjectSettings.globalize_path(p)


## A version that couldn't be installed here (folder not writable): not downloaded again.
static func failed_version() -> int:
	if not FileAccess.file_exists(FAILED_JSON):
		return 0
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(FAILED_JSON))
	return int(meta.get("version", 0)) if meta is Dictionary else 0


static func _forget_ready() -> void:
	for p in [READY_PCK, READY_JSON]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not active_build():
		set_process(false)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	_http = HTTPRequest.new()
	_http.timeout = 60.0
	add_child(_http)
	_http.request_completed.connect(_on_done)
	_build_banner()
	print("auto-update: build %d" % BuildInfo.VERSION)
	if ready_version() > BuildInfo.VERSION:
		_show_banner(ready_version())


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or _busy:
		return
	_t = CHECK_EVERY
	if setting_on():
		_check()


func _base() -> String:
	Account.ensure_loaded()
	var s := Account.server.strip_edges().trim_suffix("/")
	return s + "/desktop/" if s.begins_with("http") else ""


func _check() -> void:
	var base := _base()
	if base == "":
		return
	_busy = true
	_want = {}
	_http.download_file = ""
	if _http.request(base + "version.json?t=%d" % Time.get_unix_time_from_system()) != OK:
		_busy = false


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	if _want.is_empty():
		var m: Variant = JSON.parse_string(body.get_string_from_utf8())
		if m is not Dictionary:
			return
		var v := int(m.get("version", 0))
		var ev := Engine.get_version_info()
		var engine := "%d.%d.%d" % [ev.major, ev.minor, ev.patch]
		var pck := str(m.get("pck", ""))
		if v <= maxi(maxi(BuildInfo.VERSION, ready_version()), failed_version()) or str(m.get("engine", "")) != engine \
				or not pck.is_valid_filename() or not pck.ends_with(".pck"):
			return
		_want = m
		_busy = true
		_http.download_file = ProjectSettings.globalize_path(PART)
		if _http.request(_base() + pck) != OK:
			_busy = false
			_want = {}
		return
	# the pack itself
	var part := ProjectSettings.globalize_path(PART)
	var ok := FileAccess.file_exists(PART) \
		and FileAccess.open(PART, FileAccess.READ).get_length() == int(_want.get("size", -1)) \
		and FileAccess.get_sha256(PART) == str(_want.get("sha256", "")).to_lower()
	if not ok:
		DirAccess.remove_absolute(part)
		_want = {}
		return
	_forget_ready()
	DirAccess.rename_absolute(part, ProjectSettings.globalize_path(READY_PCK))
	var f := FileAccess.open(READY_JSON, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": int(_want.version)}))
	f.close()
	_show_banner(int(_want.version))
	_want = {}


# ------------------------------------------------------------------ banner

func _build_banner() -> void:
	_banner = PanelContainer.new()
	_banner.theme = UiStyle.theme()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.06, 0.07, 0.08, 0.92)
	st.set_corner_radius_all(6)
	st.set_content_margin_all(10)
	st.border_color = Color("#f08a3c")
	st.border_width_bottom = 2
	_banner.add_theme_stylebox_override("panel", st)
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = 12
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_banner_text = UiStyle.label("", 15)
	row.add_child(_banner_text)
	var now := Button.new()
	now.text = "Restart now"
	now.focus_mode = Control.FOCUS_NONE
	now.pressed.connect(_restart_now)
	row.add_child(now)
	var later := Button.new()
	later.text = "Later"
	later.focus_mode = Control.FOCUS_NONE
	later.pressed.connect(_banner.hide)
	row.add_child(later)
	_banner.add_child(row)
	_banner.hide()
	add_child(_banner)


func _show_banner(_v: int) -> void:
	_banner_text.text = "Update downloaded. It installs next time you start the game."
	_banner.show()
	_banner.reset_size()


func _restart_now() -> void:
	# let everything save (settings, Workshop edits, ruts) as on a normal close
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
	if not restart_into_update(get_tree()):
		_banner_text.text = "Couldn't restart: the update installs next time you start."
