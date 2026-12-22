extends SceneTree
## The Garage's Outfits page with the modelled clothes: shared by one rider, listed, worn by another, through a
## real share server on this machine (never the live one).
##   python server/share_server.py --port 8799 --db <scratch>.db
##   Godot --audio-driver Dummy --path . -s tools/garment_outfit_check.gd -- --pit --server http://127.0.0.1:8799 --shots <dir>
## (The clipboard isn't touched: Share's own button would put the code in it.)
const FITS := [
	{"name": "Loam day", "top_style": 3, "bottom_style": 5, "shoe_style": 1, "top_a": "#5d6166", "bottom_a": "#2f3a1f", "shoes": "#2b3f63", "shoe_trim": "#f2f2ef"},
	{"name": "Race day", "top_style": 1, "bottom_style": 4, "shoe_style": 2, "top_a": "#d52a1e", "top_b": "#f2f2ef", "bottom_a": "#151618", "shoes": "#f2f2ef", "shoe_trim": "#d52a1e"},
	{"name": "Hot day", "top_style": 2, "bottom_style": 6, "shoe_style": 1, "top_a": "#f0f0ee", "bottom_a": "#c9a26b", "shoes": "#151618"},
	{"name": "Old school", "top_style": 0, "bottom_style": 1, "top_a": "#3fa34d", "bottom_a": "#2b3f63"},
]
var bad := 0
var a := OS.get_cmdline_user_args()


func _init() -> void:
	_go.call_deferred()
	create_timer(60.0, true, false, true).timeout.connect(func() -> void:
		print("OUTFITS BAD  not done after a minute")
		OS.kill(OS.get_process_id()))


func _arg(k: String, d: String) -> String:
	return a[a.find(k) + 1] if a.has(k) else d


func _say(what: String, good: bool) -> void:
	print("OUTFITS %s  %s" % ["ok " if good else "BAD", what])
	bad += int(not good)


func _snap(n: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_arg("--shots", ".").path_join(n + ".png"))


func _go() -> void:
	var url := _arg("--server", "")
	if not url.begins_with("http://127.0.0.1:"):
		print("OUTFITS BAD  --server has to be one on this machine")
		quit(1)
		return
	Account.set_server(url)
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for k in 6000:
		await process_frame
		if main.get("bike") and main.get("hud") and not LoadingScreen.up and not main.bike.freeze:
			break
	if main.hud._input_ask:
		main.hud._input_ask.hide()
	main.hud.call("_open_garage")
	await create_timer(0.5, true).timeout
	var g: Garage = main.hud._garage
	_say("signed up: %s" % await Account.sign_in(g, "maker_%d" % (Time.get_ticks_usec() % 100000), "made-up-pass-1", true), Account.signed_in())
	var ids := {}
	for f: Dictionary in FITS:
		for k: String in GarageLook.RIDER_KEYS:
			g._look[k] = f.get(k, GarageLook.DEFAULT[k])
		g._look["name"] = f["name"]
		g._changed()
		var body: Dictionary = g._outfit_payload()
		if f["name"] == "Old school":             # as one shared before there were shoes
			var d: Dictionary = JSON.parse_string(Marshalls.base64_to_raw(body["data"]).get_string_from_utf8())
			d["look"].erase("shoe_style")
			d["look"].erase("shoe_trim")
			body["data"] = Marshalls.raw_to_base64(JSON.stringify(d).to_utf8_buffer())
		body["kind"] = "outfit"
		var r := await Account.request(g, HTTPClient.METHOD_POST, "/api/items", body)
		_say("%s shared%s" % [f["name"], "" if r[0] else ": %s" % str(r[2])], r[0])
	Account._forget()
	_say("a second rider: %s" % await Account.sign_in(g, "wearer_%d" % (Time.get_ticks_usec() % 100000), "made-up-pass-2", true), Account.signed_in())
	g._show_tab(Garage.OUTFITS)
	await create_timer(2.0, true).timeout
	await _snap("page")
	var list := await Account.request(g, HTTPClient.METHOD_GET, "/api/items?kind=outfit&sort=new&limit=40")
	var items: Array = list[2].get("items", [])
	_say("%d on the page, each with a picture" % items.size(), items.size() >= FITS.size() and items.all(func(i: Dictionary) -> bool: return i["has_thumb"]))
	for f: Dictionary in FITS:
		var hits := items.filter(func(i: Dictionary) -> bool: return i["name"] == f["name"])
		if hits.is_empty():
			_say("%s isn't on the page" % f["name"], false)
			continue
		var it: Dictionary = hits[0]
		await g._wear(it)
		await create_timer(0.4, true).timeout
		var now := GarageLook.get_look()
		var wrong := []
		for k: String in f:
			if k != "name" and str(now[k]).to_lower() != str(f[k]).to_lower():
				wrong.append("%s %s" % [k, now[k]])
		if f["name"] == "Old school" and int(now["shoe_style"]) != 0:
			wrong.append("still has the last outfit's shoes on")
		_say("%s worn%s" % [f["name"], "" if wrong.is_empty() else ": " + ", ".join(wrong)], wrong.is_empty())
		await _snap("worn_" + str(f["name"]).to_lower().replace(" ", "_"))
	print("OUTFITS: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	OS.kill(OS.get_process_id())
