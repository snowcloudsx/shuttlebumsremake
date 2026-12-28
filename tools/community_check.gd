extends SceneTree
## The Community pages against a share server of their own (server/share_server.py on this PC, a new
## database each time): nothing wider than the window at common sizes, and every button on a map's
## page does what it says. Never touches the live server or your saves:
##   XDG_DATA_HOME=$(mktemp -d) godot --headless --audio-driver Dummy --path . -s tools/community_check.gd
const PORT := 8793
const SIZES := [Vector2i(1024, 600), Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080), Vector2i(2560, 1080)]
var c: Community
var vp: SubViewport
var bad := 0
var server := -1


func ok(what: String, good: bool, extra := "") -> void:
	print("COMMUNITY %s  %s%s" % ["OK  " if good else "BAD ", what, "  (" + extra + ")" if extra != "" else ""])
	bad += int(not good)


func settle() -> void:
	for i in 600:
		await process_frame
		if i > 6 and c.find_children("*", "HTTPRequest", true, false).is_empty():
			break
	for i in 3:
		await process_frame


func api(path: String, body: Variant = null) -> Array:
	return await Account.request(root, HTTPClient.METHOD_GET if body == null else HTTPClient.METHOD_POST, path, body)


## The button with this text on the page now.
func button(text: String) -> Button:
	for b: Button in c.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text.begins_with(text):
			return b
	return null


func press(text: String, twice := false) -> bool:
	var b := button(text)
	if b == null or b.disabled:
		ok("there's a “%s” button" % text, false)
		return false
	b.pressed.emit()
	if twice:
		await process_frame
		b.pressed.emit()
	await settle()
	return true


func cards() -> Array:
	var out := []
	for g: Node in c._list.find_children("*", "GridContainer", true, false):
		out.append_array(g.get_children())
	return out


func open_card(i: int) -> void:
	(cards()[i].get_child(1) as Button).pressed.emit()
	await settle()


## Everything on the page that sticks out of the window's sides, or out of a card.
func sticking_out() -> String:
	var w := float(vp.size.x)
	for n: Node in c._root.find_children("*", "Control", true, false):
		var k := n as Control
		if k.is_visible_in_tree() and k.size.x > 0.0:
			var r := k.get_global_rect()
			if r.end.x > w + 0.5 or r.position.x < -0.5:
				return "%s “%s” ends at %d of %d" % [k.get_class(), k.get("text") if k.get("text") != null else "", r.end.x, w]
	return ""


func _initialize() -> void:
	if OS.get_environment("XDG_DATA_HOME") == "" or FileAccess.file_exists("user://settings.cfg"):
		print("COMMUNITY: run it with XDG_DATA_HOME set to a new, empty folder (see the top of this file)")
		quit(2)
		return
	var db := OS.get_user_data_dir() + "/share_check.db"
	server = OS.create_process("python3", ["-B", "-c", "import sys; sys.path.insert(0, sys.argv[1]); import share_server as s; "
		+ "s.UPLOADS_PER_HOUR = 500; sys.argv = ['', '--port', sys.argv[2], '--db', sys.argv[3]]; s.main()",
		ProjectSettings.globalize_path("res://server"), str(PORT), db])
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:%d" % PORT
	for k in 60:
		if (await api("/api/health"))[0]:
			break
		await create_timer(0.1).timeout
	await _run()
	OS.kill(server)
	print("COMMUNITY CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	quit(1 if bad else 0)


func _run() -> void:
	# two riders, one with enough maps for a second page and one friend request
	var pic := Image.create(320, 180, false, Image.FORMAT_RGB8)
	pic.fill(Color("#5a7a3a"))
	var thumb := Marshalls.raw_to_base64(pic.save_png_to_buffer())
	await Account.sign_in(root, "BuilderBob", "local-test-1", true)
	for i in 19:
		await api("/api/items", {"kind": "map", "name": "Map %02d with quite a long name to it, yes" % i, "data": "eHh4", "thumb": thumb,
			"description": "A long line of words about how it rides. ".repeat(6), "difficulty": i % 5 - 1})
	await Account.sign_out(root)
	await Account.sign_in(root, "RiderRae", "local-test-2", true)
	for i in 8:
		await api("/api/items", {"kind": "map" if i < 7 else "outfit", "name": "Rae %d" % i, "data": "eHh4"})
	await api("/api/friends/request", {"name": "BuilderBob"})

	Pad.ensure(self)               # (as in the game: lists follow the focus)
	vp = SubViewport.new()
	vp.size = SIZES[0]
	root.add_child(vp)
	c = Community.new()
	vp.add_child(c)
	c.current_map_name = "A map with a really rather long name here"
	c.current_map_key = "sig-test"
	await process_frame

	for size: Vector2i in SIZES:
		vp.size = size
		var out := PackedStringArray()
		for page: Array in [["maps", "map"], ["maps", "mine"], ["maps", "share"], ["multiplayer", "live"], ["profile", "friends"], ["profile", "mine"], ["profile", "account"]]:
			c.open(page[0], page[1])
			await settle()
			if sticking_out() != "":
				out.append("%s: %s" % [page[1], sticking_out()])
			if page[1] in ["map", "mine"]:
				await open_card(0)
				if sticking_out() != "":
					out.append("%s, one open: %s" % [page[1], sticking_out()])
		ok("everything fits at %dx%d" % [size.x, size.y], out.is_empty(), "; ".join(out))
	vp.size = Vector2i(1366, 768)

	c.open("maps")
	await settle()
	ok("the first page of maps", cards().size() == Community.PAGE and c._more.visible, "%d cards" % cards().size())
	await press("Show more maps")
	ok("Show more maps adds the rest", cards().size() == 26 and not c._more.visible, "%d cards" % cards().size())
	c._search.text = "map 07"
	c._search.text_changed.emit(c._search.text)
	await create_timer(0.6).timeout
	await settle()
	ok("the search runs as you type", cards().size() == 1, "%d cards" % cards().size())
	var code := str((await api("/api/items?kind=map&q=map%2007"))[2].items[0].code)
	c._search.text = code.to_lower()
	await c._refresh()
	ok("a share code finds its map", cards().size() == 1)
	var outfit: Dictionary = (await api("/api/items?kind=outfit"))[2].items[0]
	c._search.text = str(outfit.code)
	await c._refresh()
	ok("a share code finds an outfit too", cards().size() == 1)
	c._search.text = "nothing like it"
	await c._refresh()
	ok("nothing found says so", cards().is_empty() and button("Show all maps") != null)
	await press("Show all maps")
	ok("Show all maps brings them back", cards().size() == Community.PAGE)

	# somebody else's map
	c._search.text = "map 07"
	await c._refresh()
	await open_card(0)
	ok("a card opens the map's page", c._item_scroll.visible and button("RIDE") != null and button("Remix") != null)
	ok("no owner's buttons on it", button("Save changes") == null and button("Delete") == null)
	await press("Like")
	ok("Like counts, once", button("Liked") != null and int((await api("/api/items?kind=map&q=map%2007"))[2].items[0].likes) == 1)
	await press("Report")
	ok("Report asks first", button("Report it?") != null)
	c._open_profile("BuilderBob")
	await settle()
	ok("a rider's maps", cards().size() == 19 and button("Add friend") != null, "%d cards" % cards().size())
	c._back()
	await settle()
	ok("Back from a rider: all maps", c.visible and c._profile == "" and c._filter_row.visible)

	# your own
	c._show_tab("mine")
	await settle()
	ok("My maps", cards().size() == 7, "%d cards" % cards().size())
	await open_card(0)
	ok("its page opens at the top", c._item_scroll.scroll_vertical == 0, "at %d" % c._item_scroll.scroll_vertical)
	var was: String = c._item_box.find_children("*", "LineEdit", true, false)[0].text
	(c._item_box.find_children("*", "LineEdit", true, false)[0] as LineEdit).text = "Renamed line"
	(c._item_box.find_children("*", "LineEdit", true, false)[1] as LineEdit).text = "Now with a berm"
	(c._item_box.find_children("*", "OptionButton", true, false)[0] as OptionButton).select(3)
	await press("Save changes")
	var it: Dictionary = (await api("/api/items?kind=map&q=Renamed"))[2].items[0]
	ok("Save changes: name, description, difficulty", was != it.name and it.description == "Now with a berm" and int(it.difficulty) == 2, str(it.name))
	ok("... without touching the map", int(it.version) == 1)
	ok("... and the page is still open", c._item_scroll.visible)
	await press("Delete")
	ok("Delete asks first", button("Delete for everyone?") != null and (await api("/api/items?kind=map&q=Renamed"))[2].items.size() == 1)
	await press("Delete for everyone?")
	ok("the second press deletes it", (await api("/api/items?kind=map&q=Renamed"))[2].items.is_empty() and cards().size() == 6)

	# sharing the map you're on
	var f := FileAccess.open(Terrain.SAVE_PATH, FileAccess.WRITE)
	f.store_buffer("a map".to_utf8_buffer())
	f.close()
	c._show_tab("share")
	await settle()
	await press("Share this map")
	ok("it wants a name first", c._status.text.contains("name") and c._tab == "share" and button("Share this map") != null)
	(c._list.find_children("*", "LineEdit", true, false)[0] as LineEdit).text = "Fresh one"
	await press("Share this map")
	var fresh: Array = (await api("/api/items?kind=map&q=Fresh"))[2].items
	ok("shared", fresh.size() == 1 and button("See it in My maps") != null)
	c._show_tab("share")
	await settle()
	ok("shared before: offers to update that one", button("Update “Fresh one”") != null)
	await press("Update “Fresh one”", true)
	fresh = (await api("/api/items?kind=map&q=Fresh"))[2].items
	ok("Update keeps the one page", fresh.size() == 1 and int(fresh[0].version) == 2)

	# friends
	c.open("profile")
	await settle()
	ok("the request you sent", button("Cancel") != null)
	c._friend_action("request", "nobody-here")
	await settle()
	ok("a rider who doesn't exist: says so", c._status.text != "", c._status.text)

	# signed out
	await Account.sign_out(root)
	c.open("maps", "share")
	await settle()
	var boxes := c._list.find_children("*", "LineEdit", true, false)
	ok("signed out: the form is right there", boxes.size() == 2)
	(boxes[0] as LineEdit).text = "RiderRae"
	(boxes[1] as LineEdit).text = "local-test-2"
	await press("Sign in") if button("Sign in") and not button("Sign in").toggle_mode else await _sign_in()
	ok("signing in goes on with the page", Account.signed_in() and c._tab == "share" and button("Share this map") != null)
	c._back()
	ok("Back closes it", not c.visible)
	Account.server = "http://127.0.0.1:1"
	c.open("maps")
	await settle()
	ok("no connection: says so, with Try again", button("Try again") != null)


func _sign_in() -> void:
	for b: Button in c._list.find_children("*", "Button", true, false):
		if b.text == "Sign in" and not b.toggle_mode:
			b.pressed.emit()
	await settle()
	await settle()
