extends SceneTree
## Run with an isolated XDG_DATA_HOME, --headless --audio-driver Dummy --fixed-fps 20
## -s tools/mx_setup_check.gd -- --autotest /tmp --bench --terrain --mx-check
const Setup := preload("res://scripts/mx_setup.gd")
var failures := 0
var main: Node

func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--mx-check") or FileAccess.file_exists(Terrain.SAVE_PATH):
		push_error("Use an empty test profile and --mx-check")
		quit(2)
		return
	run.call_deferred()

func check(label: String, result: bool) -> void:
	print("TEST ", label, " ", result)
	failures += int(not result)

func run() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"
	Account.token = ""
	Projects.open_flat_grass()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	while main._auto_t < 0.05:
		await process_frame
	main.set_physics_process(false)
	var b: Bike = main.bike

	var look := GarageLook.get_look()
	look.merge({"mx_graphic":2,"mx_number":314,"mx_tyre":1,"mx_exhaust":2},true)
	Setup.graphics(look)
	Setup.graphics(look,true)
	Setup.suspension(look,2)
	for id in ["crf","ktm","surron","varg","v10","varg"]:
		GarageLook.set_bike(look,BikeCatalog.index_of(id))
		GarageLook.apply_bike(b,look)
		var plate := b._steer.get_node_or_null("RacePlate")
		check(id+" plate", (plate!=null)==(id!="v10"))
		check(id+" pipe", b.mx_exhaust==(2 if id in ["crf","ktm"] else 0))
		check(id+" tyres", b.mx_tyre==(0 if id=="v10" else 1))
	check("suspension", Setup.preset(look)==2 and b.susp_comp[0]>1.10)
	look.merge({"mx_tyre":0,"mx_number":0},true)
	Setup.suspension(look,0)
	GarageLook.apply_bike(b,look)
	check("plate removal", b._steer.get_node_or_null("RacePlate")==null)
	var r: RutField = main.ruts
	check("acceleration bumps default off", is_zero_approx(r.drive_bumps))
	var mark := b.global_position
	r._follow(mark)
	var dry := r._plough(mark,mark+Vector3.RIGHT,1.0,0.8,Vector2.DOWN,0.0,1.0,0.0,0.8)
	var second := r._plough(mark,mark+Vector3.RIGHT,1.0,0.8,Vector2.DOWN,0.0,1.0,0.0,0.8)
	check("rut builds",dry>0 and second>0 and -r._read(mark+Vector3.RIGHT*0.5,1<<60)>dry)
	r.clear()
	check("groom",is_zero_approx(r._read(mark+Vector3.RIGHT*0.5,1<<60)) and not r.has_unsent())
	main.hud.toggle_menu()
	main.hud._open_garage()
	var g: Garage = main.hud._garage
	GarageLook.set_bike(g._look,BikeCatalog.index_of("ktm"))
	g._show_tab(Garage.BIKE)
	var pipe := false
	for item in g._tab_list.find_children("*","OptionButton",true,false):
		if item.item_count==3 and item.get_item_text(2)=="Open race":
			pipe = true
	check("garage race kit",pipe)
	print("MX CHECK: ", failures, " failures")
	quit(int(failures>0))
