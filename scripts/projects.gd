class_name Projects
## Workshop projects: several named maps per world. The open one is the live save
## (Terrain.SAVE_PATH, or the world's stash in user://maps while you're on another world); the others
## wait in user://projects/<world>/<id>.bin with a thumbnail beside them. Opening one swaps the files;
## reload the scene afterwards (BuildMode does, and comes back into the Workshop).

const INDEX := "user://projects/index.cfg"
const DIR := "user://projects/%s"
const TEMPLATES := {"": "Generated", "flat": "Flat", "hillside": "Hillside", "virgin": "Virgin Ridges",
	"tutorial": "Tutorial course", "grass": "Flat Grass", "stitches": "Ten Stitches"}


static func _key(style: int) -> String:
	return Terrain.STYLE_KEYS[style]


static func _load() -> ConfigFile:
	var cf := ConfigFile.new()
	cf.load(INDEX)
	return cf


static func _save(cf: ConfigFile) -> void:
	DirAccess.make_dir_recursive_absolute("user://projects")
	cf.save(INDEX)


## This world's projects, the open one first, then the most recently edited:
## [{id, name, created, edited, template}].
static func list(style: int) -> Array:
	var cf := _ensure(style)
	var all: Array = (cf.get_value(_key(style), "list", []) as Array).duplicate(true)
	var open := active_id(style)
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if (a.id == open) != (b.id == open):
			return a.id == open
		return float(a.get("edited", 0)) > float(b.get("edited", 0)))
	return all


static func active_id(style: int) -> String:
	return str(_ensure(style).get_value(_key(style), "active", ""))


static func active(style: int) -> Dictionary:
	var id := active_id(style)
	for p: Dictionary in _ensure(style).get_value(_key(style), "list", []):
		if p.id == id:
			return p
	return {}


## A world with no list yet gets one: the map you have is "My <world>".
static func _ensure(style: int) -> ConfigFile:
	var cf := _load()
	var k := _key(style)
	if not cf.has_section_key(k, "active"):
		var id := _new_id()
		var now := Time.get_unix_time_from_system()
		cf.set_value(k, "list", [{"id": id, "name": "My " + Terrain.STYLE_NAMES[style], "created": now,
			"edited": now, "template": ""}])
		cf.set_value(k, "active", id)
		_save(cf)
	return cf


static func _new_id() -> String:
	return "p%d%03d" % [int(Time.get_unix_time_from_system()), randi() % 1000]


static func _file(style: int, id: String) -> String:
	return (DIR % _key(style)) + "/" + id + ".bin"


static func thumb_path(style: int, id: String) -> String:
	return (DIR % _key(style)) + "/" + id + ".png"


## Where a project's map is now: the live save for the open one on this world.
static func map_path(style: int, id: String) -> String:
	if id == active_id(style):
		return Terrain.SAVE_PATH if style == Terrain.saved_style() else Terrain.MAP_STASH % _key(style)
	return _file(style, id)


static func _set_field(style: int, id: String, field: String, value: Variant) -> void:
	var cf := _ensure(style)
	var all: Array = cf.get_value(_key(style), "list", [])
	for p: Dictionary in all:
		if p.id == id:
			p[field] = value
	cf.set_value(_key(style), "list", all)
	_save(cf)


static func touch(style: int) -> void:
	_set_field(style, active_id(style), "edited", Time.get_unix_time_from_system())


static func rename(style: int, id: String, name: String) -> void:
	name = name.strip_edges().left(40)
	if name != "":
		_set_field(style, id, "name", name)


static func _g(path: String) -> String:
	return ProjectSettings.globalize_path(path)


## Puts the open project (the live save) away and makes `id` the live one. On the current world.
static func open(id: String) -> bool:
	var style := Terrain.saved_style()
	var was := active_id(style)
	if id == was:
		return true
	var target := _file(style, id)
	DirAccess.make_dir_recursive_absolute(DIR % _key(style))
	if FileAccess.file_exists(Terrain.SAVE_PATH):
		DirAccess.rename_absolute(_g(Terrain.SAVE_PATH), _g(_file(style, was)))
	else:
		Terrain._write_blank(style)
		DirAccess.rename_absolute(_g(Terrain.SAVE_PATH), _g(_file(style, was)))
	if FileAccess.file_exists(target):
		DirAccess.rename_absolute(_g(target), _g(Terrain.SAVE_PATH))
	else:
		Terrain._write_blank(style)
	var cf := _ensure(style)
	cf.set_value(_key(style), "active", id)
	_save(cf)
	return true


## A new project on this world from a template ("" generated, "flat", "hillside"), opened.
static func create(name: String, template: String) -> String:
	var style := Terrain.saved_style()
	var id := _new_id()
	var now := Time.get_unix_time_from_system()
	var cf := _ensure(style)
	var all: Array = cf.get_value(_key(style), "list", [])
	all.append({"id": id, "name": name.strip_edges().left(40), "created": now, "edited": now, "template": template})
	cf.set_value(_key(style), "list", all)
	_save(cf)
	# its (blank) map first sits where an unopened project does; open() then swaps it in
	DirAccess.make_dir_recursive_absolute(DIR % _key(style))
	var live := FileAccess.get_file_as_bytes(Terrain.SAVE_PATH) if FileAccess.file_exists(Terrain.SAVE_PATH) \
		else PackedByteArray()
	var data := {Terrain.TEMPLATE: template} if template != "" else {}
	if template == Terrain.VIRGIN_TEMPLATE:
		data["home"] = Terrain.VIRGIN_HOME.duplicate()      # (start at the top of the real ridge)
	elif template == Terrain.TUTORIAL_TEMPLATE:
		data["home"] = TutorialCourse.home()
	Terrain._write_blank(style, data)
	DirAccess.rename_absolute(_g(Terrain.SAVE_PATH), _g(_file(style, id)))
	if not live.is_empty():
		var f := FileAccess.open(Terrain.SAVE_PATH, FileAccess.WRITE)
		f.store_buffer(live)
		f.close()
	open(id)
	return id


## Main menu > Change map > Virgin Ridges: the Badlands world's Virgin Ridges project (made the
## first time), opened. Reload the scene afterwards.
static func open_virgin() -> void:
	Terrain.switch_style(Terrain.Style.BADLANDS)
	for p: Dictionary in list(Terrain.Style.BADLANDS):
		if str(p.get("template", "")) == Terrain.VIRGIN_TEMPLATE:
			open(p.id)
			return
	create("Virgin Ridges", Terrain.VIRGIN_TEMPLATE)


## On Virgin Ridges: back to the Badlands world's own map (its most recent other project).
static func leave_virgin() -> void:
	for p: Dictionary in list(Terrain.Style.BADLANDS):
		if str(p.get("template", "")) != Terrain.VIRGIN_TEMPLATE:
			open(p.id)
			return
	create("My Badlands", "")


static func on_virgin() -> bool:
	return Terrain.saved_style() == Terrain.Style.BADLANDS \
		and str(active(Terrain.Style.BADLANDS).get("template", "")) == Terrain.VIRGIN_TEMPLATE


## Main menu > Maps > Flat Grass: the Green Hills world's Flat Grass project (made the first time; the
## last one built on, if there are copies), opened. Reload the scene afterwards.
static func open_flat_grass() -> void:
	leave_tutorial()
	Terrain.switch_style(Terrain.Style.GREEN_HILLS)
	for p: Dictionary in list(Terrain.Style.GREEN_HILLS):
		if str(p.get("template", "")) == Terrain.GRASS_TEMPLATE:
			open(p.id)
			return
	create("Flat Grass", Terrain.GRASS_TEMPLATE)


## On Flat Grass: back to the Green Hills world's own map (its most recent other project).
static func leave_flat_grass() -> void:
	for p: Dictionary in list(Terrain.Style.GREEN_HILLS):
		if not str(p.get("template", "")) in [Terrain.GRASS_TEMPLATE, Terrain.TUTORIAL_TEMPLATE]:
			open(p.id)
			return
	create("My Green Hills", "")


static func on_flat_grass() -> bool:
	return Terrain.saved_style() == Terrain.Style.GREEN_HILLS \
		and str(active(Terrain.Style.GREEN_HILLS).get("template", "")) == Terrain.GRASS_TEMPLATE


## Main menu > Maps > Ten Stitches: the Forest world's Ten Stitches project (made the first time; the last one
## ridden, if there are copies), opened. Reload the scene afterwards.
static func open_stitches() -> void:
	leave_tutorial()
	Terrain.switch_style(Terrain.Style.FOREST)
	for p: Dictionary in list(Terrain.Style.FOREST):
		if str(p.get("template", "")) == Terrain.STITCHES_TEMPLATE:
			open(p.id)
			return
	create(TenStitches.TITLE, Terrain.STITCHES_TEMPLATE)


## On Ten Stitches: back to the Forest world's own map (its most recent other project).
static func leave_stitches() -> void:
	for p: Dictionary in list(Terrain.Style.FOREST):
		if str(p.get("template", "")) != Terrain.STITCHES_TEMPLATE:
			open(p.id)
			return
	create("My Forest", "")


static func on_stitches() -> bool:
	return Terrain.saved_style() == Terrain.Style.FOREST \
		and str(active(Terrain.Style.FOREST).get("template", "")) == Terrain.STITCHES_TEMPLATE


## Picked one of the four worlds (menu > Maps, the house's map board): that world's own map, not a
## map with its own row that lives on it. Reload the scene afterwards.
static func open_world(style: int) -> void:
	leave_tutorial()
	Terrain.switch_style(style)
	if on_virgin():
		leave_virgin()
	elif on_flat_grass():
		leave_flat_grass()
	elif on_stitches():
		leave_stitches()


## The world you're on, or -1 on a map with its own row (Virgin Ridges, Flat Grass, Ten Stitches, the tutorial).
static func world_here() -> int:
	return -1 if on_virgin() or on_flat_grass() or on_stitches() or on_tutorial() else Terrain.saved_style()


## The tutorial: the Green Hills world's Tutorial course project (made the first time), opened,
## remembering the world and projects you were on (leave_tutorial goes back). Reload the scene afterwards.
static func open_tutorial() -> void:
	if not on_tutorial():
		var gh := Terrain.Style.GREEN_HILLS
		var cf := _ensure(gh)
		cf.set_value("tutorial", "back_style", Terrain.saved_style())
		cf.set_value("tutorial", "back_id", str(cf.get_value(_key(gh), "active", "")))
		_save(cf)
	Terrain.switch_style(Terrain.Style.GREEN_HILLS)
	for p: Dictionary in list(Terrain.Style.GREEN_HILLS):
		if str(p.get("template", "")) == Terrain.TUTORIAL_TEMPLATE:
			open(p.id)
			return
	create("Tutorial course", Terrain.TUTORIAL_TEMPLATE)


## Off the tutorial course: back to the world you were on, with Green Hills' own project (the one
## open before the tutorial, else the newest that isn't the course) open on it again.
static func leave_tutorial() -> void:
	if not on_tutorial():
		return
	var gh := Terrain.Style.GREEN_HILLS
	var cf := _load()
	var style := int(cf.get_value("tutorial", "back_style", gh))
	var id := str(cf.get_value("tutorial", "back_id", ""))
	var back := ""
	for p: Dictionary in list(gh):
		if str(p.get("template", "")) != Terrain.TUTORIAL_TEMPLATE and (back == "" or p.id == id):
			back = p.id
	if back == "":
		create("My Green Hills", "")
	else:
		open(back)
	if style != gh:
		Terrain.switch_style(style)


static func on_tutorial() -> bool:
	return Terrain.saved_style() == Terrain.Style.GREEN_HILLS \
		and str(active(Terrain.Style.GREEN_HILLS).get("template", "")) == Terrain.TUTORIAL_TEMPLATE


## A copy of project `id` (not opened). Returns the copy's id.
static func duplicate_project(style: int, id: String) -> String:
	var src := {}
	for p: Dictionary in list(style):
		if p.id == id:
			src = p
	if src.is_empty():
		return ""
	var nid := _new_id()
	DirAccess.make_dir_recursive_absolute(DIR % _key(style))
	if FileAccess.file_exists(map_path(style, id)):
		DirAccess.copy_absolute(_g(map_path(style, id)), _g(_file(style, nid)))
	if FileAccess.file_exists(thumb_path(style, id)):
		DirAccess.copy_absolute(_g(thumb_path(style, id)), _g(thumb_path(style, nid)))
	var now := Time.get_unix_time_from_system()
	var cf := _ensure(style)
	var all: Array = cf.get_value(_key(style), "list", [])
	all.append({"id": nid, "name": (str(src.name) + " copy").left(40), "created": now, "edited": now,
		"template": src.get("template", "")})
	cf.set_value(_key(style), "list", all)
	_save(cf)
	return nid


## Deletes a project that isn't open, with its thumbnail and snapshots.
static func remove(style: int, id: String) -> bool:
	if id == active_id(style):
		return false
	for path: String in [_file(style, id), thumb_path(style, id)]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(_g(path))
	var snaps := (Terrain.SNAP_DIR % _key(style)) + "/" + id
	if DirAccess.dir_exists_absolute(snaps):
		for f: String in DirAccess.get_files_at(snaps):
			DirAccess.remove_absolute(_g(snaps + "/" + f))
		DirAccess.remove_absolute(_g(snaps))
	var cf := _ensure(style)
	var all: Array = cf.get_value(_key(style), "list", [])
	all = all.filter(func(p: Dictionary) -> bool: return p.id != id)
	cf.set_value(_key(style), "list", all)
	_save(cf)
	return true
