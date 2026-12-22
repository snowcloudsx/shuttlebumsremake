class_name CareerPoses
extends Node
## Test tool: close-ups of the people in career mode, to check what their hands are doing, then quits:
## `-- --career --career-poses <dir> [--only stand,slide]`. Prints how far each hand is from what it holds.

## name -> [flags, what to call, seconds to wait, [camera offsets from the person: x right, y up, z ahead(-)], look height, who]
const SCENES := {
	"stand": [{"evan_at": "stand", "evening": false}, "", [1.5, 3.0, 5.0, 6.6], [[1.15, 1.75, 0.15], [-1.0, 1.7, -0.75]], 1.25, "evan"],
	"counter": [{"evan_at": "counter", "shovel_on_counter": true, "evening": false}, "", [1.5], [[0.9, 1.6, -1.9], [-1.3, 1.5, -0.4]], 1.15, "evan"],
	"slide": [{"evan_at": "counter", "shovel_on_counter": true, "evening": false}, "slide", [0.35, 0.8, 1.6, 2.4, 3.2], [[1.0, 1.9, -2.2]], 1.05, "evan"],
	"bench": [{"evan_at": "bench", "evening": false}, "", [1.5], [[1.0, 1.75, 0.2]], 1.2, "evan"],
	"watch": [{"evan_at": "bench", "evening": false}, "watch", [0.4, 0.9, 1.4, 2.2, 4.5], [[-0.85, 1.75, -0.35]], 1.2, "evan"],
	"talk": [{"evan_at": "counter", "evening": false}, "talk", [1.0, 1.6], [[0.9, 1.6, -1.9]], 1.15, "evan"],
	"tire": [{"evan_at": "pit", "evening": false, "beat": 5}, "", [1.0], [[0.9, 1.6, -1.8], [1.9, 1.5, -0.2]], 1.1, "evan"],
	"boot": [{"evan_at": "pit", "evening": false, "beat": 5}, "boot", [1.0], [[1.4, 1.4, -1.6]], 0.9, "evan"],
	"trail": [{"evan_at": "pit", "evening": false, "beat": 5}, "trail", [1.4, 1.75], [[1.9, 1.5, -0.6]], 1.0, "evan"],
	"film": [{"evening": true, "beat": 3}, "", [1.0], [[0.9, 1.8, -1.3], [1.0, 1.7, 0.5]], 1.4, "lucas"],
	"wave": [{"evening": true, "beat": 1}, "wave", [0.8, 1.1], [[0.5, 1.5, -2.4]], 1.3, "lucas"],
	"idle": [{"evening": true, "beat": 1}, "", [1.0], [[1.0, 1.4, -1.9]], 1.0, "lucas"],
	"you": [{"evan_at": "", "evening": false}, "you", [0.6], [[1.0, 1.4, -1.9], [1.5, 1.2, 0.6]], 0.95, "you"],
	"carry": [{"evan_at": "", "evening": false, "has_shovel": true}, "you", [0.6], [[1.6, 1.4, -1.6], [1.9, 1.2, 0.5]], 0.85, "you"],
	"take": [{"evan_at": "counter", "shovel_on_counter": true, "evening": false}, "take", [0.3, 0.8, 1.6], [[1.6, 2.0, 1.3]], 0.95, "you"],
	"push": [{"evan_at": "", "evening": false}, "push", [0.8], [[0.9, 1.6, -2.0], [-1.9, 1.5, -1.0]], 0.85, "you"],
	"dig": [{"evan_at": "", "evening": false, "has_shovel": true, "dig_open": true, "beat": 4}, "dig", [0.2, 0.5, 0.75, 1.0], [[1.7, 1.5, -1.4]], 0.8, "you"],
	"pack": [{"evan_at": "", "evening": false, "has_shovel": true, "dig_open": true, "beat": 4}, "pack", [0.3, 0.6, 0.95], [[1.7, 1.5, -1.4]], 0.8, "you"],
	"back": [{"evan_at": "", "evening": false, "has_shovel": true}, "back", [0.8], [[1.3, 1.6, 1.9], [-1.8, 1.4, 0.4]], 0.9, "bike"],
	"squeeze": [{"evan_at": "", "evening": false, "has_shovel": true, "dig_open": true, "beat": 4}, "squeeze", [0.6, 1.1], [[0.9, 1.6, -1.2]], 1.15, "you"],
	"bucket": [{"evan_at": "", "evening": false, "has_shovel": true, "dig_open": true, "beat": 4}, "bucket", [0.8], [[1.5, 1.3, -1.4]], 0.75, "you"],
	"screen": [{"evan_at": "bench", "evening": false}, "watch", [1.7, 2.6], [[-0.42, 1.80, 0.30]], 1.2, "evan"],
	"watched": [{"evan_at": "bench", "evening": false}, "watched", [0.4, 0.9, 1.6, 3.0], [[-0.85, 1.75, -0.35]], 1.2, "evan"],
}

var main: Node


static func wanted() -> bool:
	return OS.get_cmdline_user_args().has("--career-poses")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var a := OS.get_cmdline_user_args()
	var dir := a[a.find("--career-poses") + 1]
	DirAccess.make_dir_recursive_absolute(dir)
	var only := a[a.find("--only") + 1].split(",") if a.has("--only") else PackedStringArray(SCENES.keys())
	var w: CareerWorld = main.career_world
	var cam := Camera3D.new()
	cam.fov = 52.0
	cam.near = 0.03
	add_child(cam)
	await get_tree().create_timer(2.0).timeout
	for id: String in only:
		var s: Array = SCENES[id]
		for f: String in s[0]:
			if f == "beat":
				Career.instance.beat = int(s[0][f])
			else:
				Career.set_flag(f, s[0][f])
		w._show_sky()
		var people := w.people as CareerPeople
		var you: bool = s[5] == "you"
		var p: CareerPerson = null if you else people.get(s[5] if s[5] != "bike" else "evan")
		people._evan_at = "?"
		people._lucas_at = "?"
		var shop := w.shop as CareerShop
		var floor_at := shop.global_transform * Transform3D(Basis(Vector3.UP, 0.6), Vector3(0.9, 0.02, -1.0))
		if not you and s[0].get("evan_at", "pit") != "pit":        # (the shop only runs with you near)
			w.foot.start(shop.global_transform * Transform3D(Basis(Vector3.UP, 0.4), Vector3(-0.6, 0.02, -4.6)))
		w.dig.set_process(true)
		await get_tree().create_timer(1.0).timeout
		match s[1]:
			"slide": people.slide_shovel()
			"boot": p.pose = "boot"
			"wave": p.pose = "wave"
			"talk":
				people.set_process(false)          # (it says who's talking)
				p.talking = true
			"trail": p.walk_to([p.global_transform * Vector3(0, 0, -4)])
			"you", "push", "dig", "pack", "squeeze", "bucket":
				var xf := floor_at
				if s[1] in ["dig", "pack", "squeeze", "bucket"]:
					var g := CareerPit.at(float(CareerPit.jump("pit_stepdown")["lip"]) - 3.0, 0.0)
					xf = Transform3D(Basis(), Vector3(g.x, main.terrain.get_height(g.x, g.y) + 0.05, g.y))
				elif s[1] == "push":
					var g := CareerPit.at(20.0, 0.0)
					xf = Transform3D(Basis(), Vector3(g.x, main.terrain.get_height(g.x, g.y) + 0.05, g.y))
				w.foot.start(xf)
				w.foot.pushing = s[1] == "push"
				w.dig.bucket = "full" if s[1] == "bucket" else ""
				await get_tree().create_timer(0.6).timeout
				if s[1] in ["dig", "pack", "squeeze"]:
					w.dig._play(s[1], 1.5, func() -> void: pass)
			"back":
				w.foot.stop()
			"take":
				w.foot.start(shop.global_transform * Transform3D(Basis(Vector3.UP, PI), Vector3(-3.0, 0.02, -0.55)))
				await get_tree().create_timer(0.4).timeout
				people.slide_shovel()
				await get_tree().create_timer(3.1).timeout
				Career.set_flag("has_shovel", true)
				Career.set_flag("shovel_on_counter", false)
			"watch": people.evan_watches(true)
			"watched":
				people.evan_watches(true)
				await get_tree().create_timer(3.0).timeout
				people.evan_watches(false)
		var t0 := Time.get_ticks_msec()
		for t: float in s[2]:
			while (Time.get_ticks_msec() - t0) / 1000.0 < t:
				await get_tree().process_frame
			for i in (s[3] as Array).size():
				var o: Array = s[3][i]
				var foot := w.foot.walker.skin.global_transform if you else (w.bike.global_transform.translated(Vector3.DOWN * 0.4) if s[5] == "bike" else p.global_transform)
				var hd: CareerHands = w.foot.walker.hands if you else p.hands
				cam.look_at_from_position(foot * Vector3(o[0], o[1], o[2]), foot * Vector3(0.0, s[4], -0.42))
				cam.make_current()
				main.hud.visible = false
				for n in main.get_children():
					if n is CanvasLayer:
						n.visible = false
				await RenderingServer.frame_post_draw
				await get_tree().process_frame
				cam.make_current()
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(dir.path_join("%s_%.1f_%d.png" % [id, t, i]))
				print("CAREER POSE %s %.1f %d short %.0f %.0f mm, wrists %.0f %.0f" % [id, t, i, hd.gap[0] * 1000.0, hd.gap[1] * 1000.0, hd.bend[0], hd.bend[1]])
		people.set_process(true)
		Career.set_flag("has_shovel", false)
		Career.set_flag("shovel_on_counter", false)
		Career.set_flag("dig_open", false)
		w.dig.bucket = ""
	get_tree().quit()
