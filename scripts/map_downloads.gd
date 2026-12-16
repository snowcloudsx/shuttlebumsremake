class_name MapDownloads
extends Node
## Custom maps hosted on the game's server (main menu > CUSTOM MAPS): they're big (50+ MB each), so
## they aren't in the game download. <server host>/maps/index.json lists them:
##   {"format": 1, "maps": [{"folder", "title", "file", "size", "sha256", "version"}]}
## A map downloads once (its zip), is checked, unpacked into user://maps/<folder>/ (custom_map.gd
## loads it from there) and remembered with its version, so a newer one on the server shows as an update.

signal catalog_changed
signal progress(folder: String, done: int, total: int)
signal finished(folder: String, ok: bool, message: String)

const CACHE := "user://maps/index.json"
const VERSION_FILE := "version.txt"

var catalog: Array = []          # the server's maps (last fetched, or the cached copy)
var busy := ""                   # the folder downloading now
var _http: HTTPRequest
var _cat_http: HTTPRequest
var _entry: Dictionary


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS     # (the main menu pauses the game)
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(CACHE)) if FileAccess.file_exists(CACHE) else null
	if j is Dictionary:
		catalog = (j as Dictionary).get("maps", [])


## <scheme>://<host>/maps/ (the beta's server is <host>/beta; both share the one copy of the maps).
static func base_url() -> String:
	var s := Account.server.strip_edges()
	var i := s.find("://")
	var j := s.find("/", i + 3 if i >= 0 else 0)
	return (s if j < 0 else s.substr(0, j)) + "/maps/"


## Ask the server what's there (quietly keeps the cached list if it can't be reached).
func fetch_catalog() -> void:
	if Account.server == "" or _cat_http != null:
		return
	_cat_http = HTTPRequest.new()
	_cat_http.timeout = 15.0
	add_child(_cat_http)
	_cat_http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		_cat_http.queue_free()
		_cat_http = null
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			return
		var j: Variant = JSON.parse_string(body.get_string_from_utf8())
		if not (j is Dictionary) or not ((j as Dictionary).get("maps") is Array):
			return
		catalog = (j as Dictionary)["maps"]
		DirAccess.make_dir_recursive_absolute(CustomMap.DIR)
		var f := FileAccess.open(CACHE, FileAccess.WRITE)
		if f:
			f.store_string(body.get_string_from_utf8())
		catalog_changed.emit())
	if _cat_http.request(base_url() + "index.json") != OK:
		_cat_http.queue_free()
		_cat_http = null


## The version of a map on disk (0: not downloaded; 1+ for ones without a version file, i.e. converted here).
static func local_version(folder: String) -> int:
	var d := CustomMap.DIR + folder + "/"
	if not FileAccess.file_exists(d + "map.json"):
		return 0
	if FileAccess.file_exists(d + VERSION_FILE):
		return maxi(FileAccess.get_file_as_string(d + VERSION_FILE).strip_edges().to_int(), 1)
	return 1


## Every map to list: [{folder, title, local, size, update}], the server's first, then your own.
func entries() -> Array:
	var out := []
	var seen := {}
	for e: Dictionary in catalog:
		var f := str(e.get("folder", ""))
		if f == "" or not f.is_valid_filename():
			continue
		var lv := local_version(f)
		out.append({"folder": f, "title": str(e.get("title", f)), "local": lv > 0,
			"size": int(e.get("size", 0)), "update": lv > 0 and lv < int(e.get("version", 1))})
		seen[f] = true
	for m: Array in CustomMap.list():
		if not seen.has(m[0]):
			out.append({"folder": m[0], "title": m[1], "local": true, "size": 0, "update": false})
	return out


func download(folder: String) -> void:
	if busy != "":
		return
	_entry = {}
	for e: Dictionary in catalog:
		if str(e.get("folder", "")) == folder:
			_entry = e
	if _entry.is_empty():
		finished.emit(folder, false, "Not on the server")
		return
	busy = folder
	DirAccess.make_dir_recursive_absolute(CustomMap.DIR)
	_http = HTTPRequest.new()
	_http.download_file = CustomMap.DIR + folder + ".zip.part"
	_http.download_chunk_size = 262144
	add_child(_http)
	_http.request_completed.connect(_downloaded)
	if _http.request(base_url() + str(_entry["file"]).uri_encode()) != OK:
		_fail("Couldn't start the download")


func cancel() -> void:
	if _http:
		_http.cancel_request()
		_fail("Cancelled")


func _process(_d: float) -> void:
	if _http and busy != "":
		progress.emit(busy, _http.get_downloaded_bytes(), int(_entry.get("size", 0)))


func _fail(msg: String) -> void:
	var f := busy
	busy = ""
	if _http:
		_http.queue_free()
		_http = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CustomMap.DIR + f + ".zip.part"))
	finished.emit(f, false, msg)


func _downloaded(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	if busy == "":
		return
	var folder := busy
	var zip := CustomMap.DIR + folder + ".zip.part"
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_fail("Download failed (%s)" % (str(code) if code != 0 else "no connection"))
		return
	var want := str(_entry.get("sha256", ""))
	if want != "" and FileAccess.get_sha256(zip) != want:
		_fail("Download was damaged, try again")
		return
	# unpack beside the old copy, then swap it in
	var tmp := CustomMap.DIR + folder + ".new/"
	_wipe(tmp)
	DirAccess.make_dir_recursive_absolute(tmp)
	var zr := ZIPReader.new()
	if zr.open(zip) != OK:
		_fail("Couldn't open the download")
		return
	for name in zr.get_files():
		# flat files only (map.glb, map.json, terrain_*): nothing that climbs out of the folder
		if name.ends_with("/") or not name.is_valid_filename():
			continue
		var f := FileAccess.open(tmp + name, FileAccess.WRITE)
		if f == null:
			zr.close()
			_fail("Couldn't write the map")
			return
		f.store_buffer(zr.read_file(name))
		f.close()
	zr.close()
	var vf := FileAccess.open(tmp + VERSION_FILE, FileAccess.WRITE)
	if vf:
		vf.store_string(str(int(_entry.get("version", 1))))
		vf.close()
	_wipe(CustomMap.DIR + folder + "/")
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(CustomMap.DIR + folder))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(zip))
	busy = ""
	_http.queue_free()
	_http = null
	finished.emit(folder, true, "")


static func _wipe(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
