class_name Graphics
extends RefCounted
## Graphics settings: quality presets plus individual render scale, anti-aliasing, view
## distance (camera far plane, depth fog and distance culling of terrain tiles and placed
## scenery), terrain/model LOD, sun shadows, VSync and an FPS cap, and the graphics style:
## Classic (flat, bright, linear) or Realistic (filmic tone mapping and a colour grade, ground /
## rock / tree surface detail, and on the desktop Forward+ renderer ambient occlusion and
## softer, finer sun shadows).
## Values live in Hud.settings (saved with the other settings); apply() pushes them to the scene.

const PRESETS := ["Low", "Medium", "High", "Ultra", "Laptop"]
const LAPTOP := 4
static var laptop := false
const SCALE_MAX := 1.5                          # render scale above 100 %: supersampling
# SMAA / FXAA smooth edges after the frame is drawn: far cheaper than MSAA on the Forward+
# renderer (MSAA 4x cost ~0.6 ms there, SMAA ~0.2), a touch softer. The browser's renderer has
# no SMAA, so there it falls back to FXAA. (Appended: saved settings keep their index.)
# TAA (desktop Forward+): blends each frame with the last ones, so thin things (needles, grass,
# cables, far fence posts) stop shimmering and crawling, which no MSAA level fixes; it also smooths
# the GI's noise. Measured on a GTX 1080 Ti at 1080p: about what MSAA 8x cost. Falls back to FXAA
# where there's no Forward+.
const AA := ["Off", "MSAA 2x", "MSAA 4x", "MSAA 8x", "SMAA", "FXAA", "TAA"]
const AA_TAA := 6
const AA_SMAA := 4
const VIEW := ["Near", "Medium", "Far", "Max"]
const VIEW_M := [220.0, 320.0, 550.0, 900.0]
const LOD := ["Low", "Medium", "High", "Ultra"]
# screen-space error in px before a lower LOD is used (Ultra: half a pixel, which you can't see
# but saves ~1 ms over never simplifying at all)
const LOD_THRESHOLD := [4.0, 2.0, 1.0, 0.5]
const SHADOWS := ["Off", "Low", "Medium", "High"]
const SHADOW_DIST := [0.0, 35.0, 70.0, 120.0]
const SHADOW_ATLAS := [1024, 1024, 2048, 4096]
const FPS := ["Unlimited", "30", "60", "120", "144"]
const FPS_VAL := [0, 30, 60, 120, 144]
const STYLES := ["Classic", "Realistic", "Real life"]
const STYLE_REAL := 2
## Real life: photo-scanned ground (Poly Haven, CC0), sky and haze that behave like real air,
## a film-like tone curve (AgX). Desktop (Forward+) only; elsewhere it falls back to Realistic.
const REAL_TEX := {"ph_grass_a": "leafy_grass", "ph_grass_b": "grass_ground", "ph_dirt": "red_dirt_mud_01",
	"ph_loam": "forest_ground_06"}
const REAL_DIR := "res://assets/realworld/"
## Round 2 (Poly Haven, CC0, 1k): rocks, tree bark, and the rider's cloth weave (normal maps only)
const REAL_MORE := {"rock": "rock_boulder_dry_diff", "rock_n": "rock_boulder_dry_nor", "bark": "pine_bark_diff",
	"bark_n": "pine_bark_nor", "jersey_n": "cotton_jersey_nor", "denim_n": "denim_fabric_nor",
	"sand": "forrest_sand_01_diff", "sand_n": "forrest_sand_01_nor", "litter": "forest_ground_06_diff", "litter_n": "forest_ground_06_nor"}
static var _real_more := {}


## The photo textures are left out of the browser build.
static func has_photos() -> bool:
	return ResourceLoader.exists(REAL_DIR + "pine_bark_diff.jpg")


static func real_more(k: String) -> Texture2D:
	if not _real_more.has(k):
		_real_more[k] = load(REAL_DIR + String(REAL_MORE[k]) + ".jpg")
	return _real_more[k]
## Photographed skies (Poly Haven, CC0): file, where its sun is (u, v in the panorama) and the
## sky's average luminance without the sun (measured once from the files)
const REAL_SKIES := [
	{"file": "sky_kloofendal_43d_clear_puresky.hdr", "u": 0.6006, "v": 0.2598, "lum": 0.459},
	{"file": "sky_kloofendal_48d_partly_cloudy_puresky.hdr", "u": 0.5947, "v": 0.2324, "lum": 0.411},
	{"file": "sky_kloofendal_overcast_puresky.hdr", "u": 0.5986, "v": 0.3691, "lum": 1.187},
	{"file": "sky_qwantani_sunset_puresky.hdr", "u": 0.6006, "v": 0.4668, "lum": 0.999},
]
static var _real_skies: Array = []


static func real_skies() -> Array:
	if _real_skies.is_empty():
		for k: Dictionary in REAL_SKIES:
			_real_skies.append(load(REAL_DIR + String(k.file)))
	return _real_skies
## Ultra lighting (desktop Forward+ only): global illumination, light shafts and haze in the air,
## soft contact-hardening sun shadows, stronger ambient occlusion and a soft bloom on the sky.
const LIGHTING := ["Standard", "Ultra"]
const HAZE := Color(0.80, 0.91, 0.96)            # fog + below-horizon sky, so far edges fade out

## preset index -> values; "scale" is desktop render scale (the web build has its own option)
const PRESET_VALUES := [
	{"gfx_scale": 0.75, "gfx_aa": 0, "gfx_view": 0, "gfx_lod": 0, "gfx_shadows": 0, "gfx_light": 0},
	# Medium (where laptops start) uses SMAA, not MSAA 2x: on an Intel HD 620 (Forward+, 1366x768)
	# MSAA 2x took ~6 ms of a ~27 ms frame, SMAA ~2 ms (the browser falls back to FXAA)
	{"gfx_scale": 0.9, "gfx_aa": AA_SMAA, "gfx_view": 1, "gfx_lod": 1, "gfx_shadows": 1, "gfx_light": 0},
	{"gfx_scale": 1.0, "gfx_aa": 4, "gfx_view": 2, "gfx_lod": 2, "gfx_shadows": 2, "gfx_light": 0},
	# Ultra renders at 125 % and scales down (supersampling): with the TAA, sharp and clean edges.
	# With the cheaper GI / shadow filter it still runs faster than the old Ultra (GTX 1080 Ti,
	# 1080p: 11.1 ms vs 13.4 ms a frame)
	{"gfx_scale": 1.25, "gfx_aa": 6, "gfx_view": 3, "gfx_lod": 3, "gfx_shadows": 3, "gfx_light": 1},
	{"gfx_scale": 0.65, "gfx_aa": 5, "gfx_view": 0, "gfx_lod": 1, "gfx_shadows": 0, "gfx_light": 0},
]


static func integrated_gpu() -> bool:
	return RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU


# ------------------------------------------------------------------ renderer (desktop)
## Full = Forward+; Fast = Godot's Mobile renderer: on an Intel HD 620 it drew the same frame
## ~30 % quicker (Green Hills 22.8 -> 14.5 ms, Forest 32 -> 25 ms, Medium, 1366x768) and looks
## nearly the same; it has no ambient occlusion, softest sun shadows, TAA, Ultra lighting or Real
## life style (those fall back). The renderer is picked before the game starts, so the choice
## lives in RENDERER_FILE, which project.godot names as application/config/project_settings_override
## (a -- rendering-method on the command line still wins). Integrated GPUs start on Fast.
const RENDERERS := ["Full", "Fast"]
const RENDERER_FILE := "user://renderer.cfg"
const _METHODS := ["forward_plus", "mobile"]


static func renderer_switchable() -> bool:
	return not OS.has_feature("web") and not OS.has_feature("mobile")


## The saved renderer (0 Full, 1 Fast), or -1 if none was ever saved.
static func renderer_choice() -> int:
	var cf := ConfigFile.new()
	if cf.load(RENDERER_FILE) != OK:
		return -1
	return _METHODS.find(String(cf.get_value("rendering", "renderer/rendering_method", "")))


static func set_renderer(i: int) -> void:
	var cf := ConfigFile.new()
	cf.set_value("rendering", "renderer/rendering_method", _METHODS[clampi(i, 0, 1)])
	cf.save(RENDERER_FILE)


## At start (main): with no renderer saved yet, integrated GPUs get Fast, and the game starts
## again once so it takes effect now (true = quitting for that restart).
static func renderer_boot(tree: SceneTree) -> bool:
	if not renderer_switchable() or renderer_choice() >= 0:
		return false
	var cur := RenderingServer.get_current_rendering_method()
	if cur == "gl_compatibility":          # Godot fell back for an old graphics card: leave it be
		return false
	var want := 1 if integrated_gpu() else 0
	set_renderer(want)
	if want == 1 and cur == "forward_plus":
		OS.set_restart_on_exit(true, OS.get_cmdline_args())
		tree.quit()
		return true
	return false


# ------------------------------------------------------------------ render scale + dynamic resolution
## Below 100 % the frame is upscaled with AMD FSR 1 (edge-aware, sharpened): on an HD 620 at 77 %
## it gave +18-27 % frames over full size and looks close to it; plain stretching looked blurrier.
## Only the Full renderer has FSR: Fast (and an old graphics card's) can only stretch it.
## Dynamic resolution (Settings > Graphics, on by default): when the graphics card can't keep up,
## the render scale steps down a little (to 70 % at the least, never above the player's Render
## scale) and back up when there's room, so the frame rate stays even instead of dipping.
const DYN_MIN := 0.7
const DYN_STEP := 0.05
const DYN_EVERY := 0.75             # s between changes (each one re-makes the render buffers)
static var dyn_on := true
static var dyn_max := 1.0
static var dyn_scale := 1.0
static var _dyn_fps := 0
static var _dyn_gpu := 0.0
static var _dyn_wait := 0.0


static func _set_scale(vp: Viewport, scale: float) -> void:
	var fsr := scale < 0.99 and RenderingServer.get_current_rendering_method() == "forward_plus"
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if fsr else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale


## Called every frame by main (desktop, not while rendering a replay video).
static func dyn_tick(vp: Viewport, delta: float) -> void:
	if not dyn_on or delta <= 0.0:
		return
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
	if gpu <= 0.0:
		return
	_dyn_gpu = lerpf(_dyn_gpu, gpu, 1.0 - exp(-delta / 0.2)) if _dyn_gpu > 0.0 else gpu
	_dyn_wait -= delta
	if _dyn_wait > 0.0:
		return
	# aim for the FPS limit if one is set, else 60 (a 144 Hz screen doesn't drag the picture down)
	var fps := float(_dyn_fps) if _dyn_fps > 0 else 60.0
	var budget := 1000.0 / minf(fps, 60.0)
	var low := minf(0.6 if laptop else DYN_MIN, dyn_max)
	var want := dyn_scale
	if _dyn_gpu > budget * 0.92 and dyn_scale > low:
		# pixels go with scale squared: step straight to about what would fit, at most 2 steps
		var fit := dyn_scale * sqrt(budget * 0.85 / _dyn_gpu)
		want = maxf(maxf(fit, dyn_scale - DYN_STEP * 2.0), low)
		want = maxf(snappedf(want, DYN_STEP), low)
		if want >= dyn_scale:
			want = maxf(dyn_scale - DYN_STEP, low)
	elif _dyn_gpu < budget * 0.68 and dyn_scale < dyn_max:
		want = minf(dyn_scale + DYN_STEP, dyn_max)
	if not is_equal_approx(want, dyn_scale):
		dyn_scale = want
		_set_scale(vp, dyn_scale)
		_dyn_wait = DYN_EVERY


static func laptop_default() -> bool:
	return integrated_gpu() and RenderingServer.get_video_adapter_name().contains("HD Graphics 620")


static func defaults(web: bool) -> Dictionary:
	var p := 0 if web else (LAPTOP if laptop_default() else (1 if integrated_gpu() else 2))
	var d: Dictionary = PRESET_VALUES[p].duplicate()
	d["gfx_preset"] = p
	d["gfx_laptop"] = p == LAPTOP
	d["gfx_style"] = 0 if web else 1
	d["gfx_vsync"] = true
	d["gfx_grass"] = true
	d["gfx_fps"] = 0
	d["gfx_dynres"] = true
	d["gfx_renderer"] = maxi(renderer_choice(), 0)
	return d


## Copy a preset's values into settings (the individual options then show what it chose).
static func use_preset(settings: Dictionary, index: int) -> void:
	settings["gfx_preset"] = index
	settings["gfx_laptop"] = index == LAPTOP
	for k: String in PRESET_VALUES[index]:
		settings[k] = PRESET_VALUES[index][k]


static func apply(root: Node, settings: Dictionary, cam: Camera3D, terrain: Node3D, extra_cull: Array[Node],
		web: bool) -> void:
	var vp := root.get_viewport()
	var was_laptop := laptop
	laptop = bool(settings.get("gfx_laptop", false)) and not web
	var style := int(settings.get("gfx_style", 0))
	var r := 1.0 if style >= 1 else 0.0
	var rl := style == STYLE_REAL and not web and RenderingServer.get_current_rendering_method() == "forward_plus" \
		and ResourceLoader.exists(REAL_DIR + "leafy_grass_diff.jpg")
	if r != realism or rl != real_life or was_laptop != laptop:
		realism = r
		real_life = rl
		_style_mats = _style_mats.filter(func(x: Material) -> bool: return is_instance_valid(x))
		for m in _style_mats:
			_push_style(m)
	var basic := RenderingServer.get_current_rendering_method() == "gl_compatibility"      # (old graphics cards)
	forest_detail = 0 if web or basic or not has_photos() else clampi(int(settings.get("gfx_lod", 2)), 0, 3)
	_real_camera(root)
	grass_on = bool(settings.get("gfx_grass", true))
	_real_grass(root, terrain, RealGrass.NEAR_RADIUS if int(settings.get("gfx_preset", 2)) == 0 else RealGrass.RADIUS)
	# anti-aliasing
	var aa := clampi(int(settings["gfx_aa"]), 0, AA.size() - 1)
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X][aa] if aa <= 3 \
		else Viewport.MSAA_DISABLED
	var smaa_ok := not web and RenderingServer.get_current_rendering_method() != "gl_compatibility"
	var taa_ok := not web and RenderingServer.get_current_rendering_method() == "forward_plus"
	vp.use_taa = aa == AA_TAA and taa_ok
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if aa <= 3 or vp.use_taa \
		else (Viewport.SCREEN_SPACE_AA_SMAA if aa == 4 and smaa_ok else Viewport.SCREEN_SPACE_AA_FXAA)
	# render scale (desktop; the web build keeps its own resolution budget option)
	if not web:
		dyn_max = clampf(float(settings["gfx_scale"]), 0.5, SCALE_MAX)
		dyn_on = bool(settings.get("gfx_dynres", true))
		if was_laptop != laptop:
			_dyn_gpu = 0.0
			_dyn_wait = DYN_EVERY
		if not dyn_on or dyn_scale > dyn_max or was_laptop != laptop:
			dyn_scale = dyn_max
		_set_scale(vp, dyn_scale)
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), dyn_on)
		_dyn_fps = FPS_VAL[clampi(int(settings["gfx_fps"]), 0, FPS_VAL.size() - 1)]
	# LOD: terrain tiles and imported models switch detail by on-screen error
	vp.mesh_lod_threshold = LOD_THRESHOLD[clampi(int(settings["gfx_lod"]), 0, 3)]
	if laptop and forest_detail == 1:
		vp.mesh_lod_threshold = 4.0
	# view distance: far plane, fog to hide the cut-off, and distance culling
	var view: float = VIEW_M[clampi(int(settings["gfx_view"]), 0, 3)]
	view_now = view
	var fwd := not web and RenderingServer.get_current_rendering_method() == "forward_plus"
	ultra = fwd and int(settings.get("gfx_light", 0)) == 1
	if cam:
		cam.far = view + 60.0
	for c in root.get_children():
		if c is WorldEnvironment:
			var env: Environment = (c as WorldEnvironment).environment
			_apply_style(env, web, int(settings["gfx_shadows"]))
			env.fog_enabled = true
			env.fog_mode = Environment.FOG_MODE_DEPTH
			env.fog_light_color = HAZE
			env.fog_light_energy = 1.0
			env.fog_sun_scatter = 0.0
			env.fog_density = 1.0
			env.fog_sky_affect = 0.0
			env.fog_depth_curve = 1.6
			env.fog_depth_begin = view * 0.55
			env.fog_depth_end = view
			_apply_ultra(env, view)
			if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
				# no grey "ground" band under the horizon past the map edge
				var psm := env.sky.sky_material as ProceduralSkyMaterial
				psm.ground_horizon_color = HAZE
				psm.ground_bottom_color = HAZE.darkened(0.12)
				psm.ground_curve = 0.2
		elif c is DirectionalLight3D:
			_apply_shadows(c as DirectionalLight3D, int(settings["gfx_shadows"]), web)
			_apply_ultra_sun(c as DirectionalLight3D, int(settings["gfx_shadows"]))
	if terrain:
		_cull(terrain, view + 48.0)
	for n in extra_cull:
		if is_instance_valid(n):
			_cull(n, view * 0.7)
	# frame pacing (desktop only; browsers always sync to the display)
	if not web:
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if bool(settings["gfx_vsync"]) else DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = FPS_VAL[clampi(int(settings["gfx_fps"]), 0, FPS_VAL.size() - 1)]


## 0 = Classic, 1 = Realistic; read by materials built later (style_material keeps them in step).
static var realism := 0.0
## Forest map: how far out the detailed pines and ground plants go (ForestPlants), from "Level of
## detail". 0 = the simple low-poly trees (Low preset and the browser).
static var forest_detail := 2
static var real_life := false
static var _real_tex := {}
static var _cam_layer: CanvasLayer
static var _grass: RealGrass
static var _grass_radius := RealGrass.RADIUS
static var _grass_pushed := true
static var grass_on := true              # the Grass setting (Real life's 3D grass blades)


## Real life: grass blades round the camera, on the grassy maps (not badlands clay or forest floor).
static func _real_grass(root: Node, terrain: Node3D, radius: float) -> void:
	if radius != _grass_radius or grass_on != _grass_pushed:
		_grass_radius = radius
		_grass_pushed = grass_on                 # the ground darkens under the blades out to here
		_style_mats = _style_mats.filter(func(x: Material) -> bool: return is_instance_valid(x))
		for m in _style_mats:
			_push_style(m)
	var want := real_life and grass_on and terrain is Terrain \
		and (terrain as Terrain).style in [Terrain.Style.GREEN_HILLS, Terrain.Style.RIDGELANDS]
	if _grass and is_instance_valid(_grass) and (not want or _grass.terrain != terrain or _grass.radius != radius):
		_grass.queue_free()
		_grass = null
	if want and (_grass == null or not is_instance_valid(_grass)):
		_grass = RealGrass.create(terrain as Terrain, radius)
		root.add_child(_grass)


## Real life: the camera pass (grain, vignette, fringing) over the 3D view, under the HUD.
static func _real_camera(root: Node) -> void:
	if _cam_layer == null or not is_instance_valid(_cam_layer):
		if not real_life:
			return
		_cam_layer = CanvasLayer.new()
		_cam_layer.name = "RealCamera"
		_cam_layer.layer = -1                       # above the 3D picture, under every HUD layer
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = preload("res://scripts/real_camera.gdshader")
		rect.material = m
		_cam_layer.add_child(rect)
		root.add_child(_cam_layer)
	_cam_layer.visible = real_life


## The photo textures (loaded the first time Real life is used).
static func real_textures() -> Dictionary:
	if _real_tex.is_empty():
		for k: String in REAL_TEX:
			_real_tex[k] = load(REAL_DIR + REAL_TEX[k] + "_diff.jpg")
			_real_tex[k + "_n"] = load(REAL_DIR + REAL_TEX[k] + "_nor.jpg")
	return _real_tex
static var _style_mats: Array[Material] = []
static var _rock_normal: NoiseTexture2D
static var _rock_albedo: NoiseTexture2D


## A material whose look follows the graphics style: shader materials get the "realism"
## uniform, standard ones (rocks, props) a triplanar grain and bump in Realistic.
static func style_material(m: Material) -> void:
	if m == null:
		return
	_style_mats = _style_mats.filter(func(x: Material) -> bool: return is_instance_valid(x))
	if not _style_mats.has(m):
		_style_mats.append(m)
	_push_style(m)


static func _push_style(m: Material) -> void:
	if m is ShaderMaterial:
		var shm := m as ShaderMaterial
		shm.set_shader_parameter("realism", realism)
		if realism > 0.5:
			shm.set_shader_parameter("bump_tex", bump_texture())
		if shm.shader and shm.shader.resource_path.ends_with("terrain_ground.gdshader"):
			shm.set_shader_parameter("photo", 1.0 if real_life else 0.0)
			# the Forest's sand and needle floor are photographed in Realistic too
			var wood: bool = realism > 0.5 and RenderingServer.get_current_rendering_method() != "gl_compatibility" and has_photos() and shm.get_shader_parameter("ground_kind") == 2
			shm.set_shader_parameter("light_floor", laptop)
			shm.set_shader_parameter("forest_floor", 1.0 if wood else 0.0)
			if wood:
				for k: String in ["sand", "sand_n", "litter", "litter_n"]:
					shm.set_shader_parameter("ff_" + k, real_more(k))
			shm.set_shader_parameter("grass_field", 1.0 if real_life and grass_on else 0.0)
			shm.set_shader_parameter("grass_radius", _grass_radius)
			if real_life:
				var tx := real_textures()
				for k: String in tx:
					shm.set_shader_parameter(k, tx[k])
		elif shm.shader and shm.shader.resource_path.ends_with("garage_cloth.gdshader"):
			shm.set_shader_parameter("photo", 1.0 if real_life else 0.0)
			if real_life:
				shm.set_shader_parameter("weave_jersey", real_more("jersey_n"))
				shm.set_shader_parameter("weave_denim", real_more("denim_n"))
		elif String(shm.get_meta("real_kind", "")) == "tree":
			shm.set_shader_parameter("photo", 1.0 if real_life else 0.0)
			if real_life:
				shm.set_shader_parameter("bark_tex", real_more("bark"))
				shm.set_shader_parameter("bark_n", real_more("bark_n"))
	elif m is StandardMaterial3D:
		var sm := m as StandardMaterial3D
		var on := realism > 0.5
		if on and _rock_normal == null:
			_rock_normal = _noise_tex(true)
			_rock_albedo = _noise_tex(false)
		sm.uv1_triplanar = on
		sm.uv1_scale = Vector3.ONE * 0.9
		sm.normal_enabled = on
		sm.normal_texture = _rock_normal if on else null
		sm.normal_scale = 0.9
		sm.detail_enabled = on
		sm.detail_albedo = _rock_albedo if on else null
		sm.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
		sm.detail_uv_layer = BaseMaterial3D.DETAIL_UV_1
		# Real life: photographed rock, projected from all sides, in the rock's own colour
		# (vertex colour × the photo, brightened back by the photo's average)
		sm.albedo_texture = real_more("rock") if real_life else null
		sm.albedo_color = Color(1.9, 1.9, 1.9) if real_life else Color.WHITE
		if real_life:
			sm.normal_texture = real_more("rock_n")
			sm.normal_scale = 1.8
			sm.uv1_scale = Vector3.ONE * 1.1
			sm.detail_enabled = false


static var _noise_table: ImageTexture


## 256x256 random values (8 bit) the terrain shader reads its value noise from.
static func noise_table() -> ImageTexture:
	if _noise_table == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 90210
		var data := PackedByteArray()
		data.resize(256 * 256)
		for i in data.size():
			data[i] = rng.randi() & 255
		_noise_data = data
		_noise_table = ImageTexture.create_from_image(Image.create_from_data(256, 256, false, Image.FORMAT_R8, data))
	return _noise_table


static var _noise_data: PackedByteArray


## The same values on the CPU (WeatherGround finds puddles where the ground shader draws them).
static func noise_data() -> PackedByteArray:
	if _noise_data.is_empty():
		noise_table()
	return _noise_data


static var _bump: NoiseTexture2D


## Tiling ground bump normal map (one 512 px tile spans ~9 m at the coarse scale).
static func bump_texture() -> NoiseTexture2D:
	if _bump == null:
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.012
		fn.fractal_octaves = 5
		fn.fractal_gain = 0.5
		_bump = NoiseTexture2D.new()
		_bump.width = 512
		_bump.height = 512
		_bump.seamless = true
		_bump.as_normal_map = true
		_bump.bump_strength = 8.0
		_bump.generate_mipmaps = true
		_bump.noise = fn
	return _bump


static func _noise_tex(normal: bool) -> NoiseTexture2D:
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.02
	fn.fractal_octaves = 5
	fn.fractal_gain = 0.55
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.noise = fn
	if normal:
		t.as_normal_map = true
		t.bump_strength = 6.0
	else:
		# grain: mostly white (multiplied over the vertex colour), darker pits and streaks
		var g := Gradient.new()
		g.set_color(0, Color(0.62, 0.60, 0.58))
		g.set_color(1, Color(1.08, 1.06, 1.02))
		t.color_ramp = g
	return t


static func _apply_style(env: Environment, web: bool, shadow_level := 3) -> void:
	var real := realism > 0.5
	var fwd := not web and RenderingServer.get_current_rendering_method() == "forward_plus"
	# the softer grade is for Compatibility's sRGB blending only: Mobile (laptops' Fast renderer)
	# blends in linear like Forward+, and the soft grade washed its colours out
	var linear_blend := not web and RenderingServer.get_current_rendering_method() != "gl_compatibility"
	if real_life:
		# AgX: the curve film and camera sensors have. Bright things desaturate toward white the
		# way they do in a photo (Filmic and Linear keep them a saturated "game" colour)
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = REAL_EXPOSURE
		env.tonemap_white = 16.0
		env.adjustment_enabled = true
		env.adjustment_brightness = 1.0
		env.adjustment_contrast = 1.1
		env.adjustment_saturation = 1.12
	elif real:
		# filmic curve: highlights roll off instead of clipping, so the bright dirt and sky
		# keep their detail; exposure makes up for the curve's darker midtones
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		# (Compatibility / web blends in sRGB: the same numbers come out brighter and more
		# saturated there, so it gets a softer grade)
		env.tonemap_exposure = 1.05 if linear_blend else 0.95
		env.tonemap_white = 2.6
		env.adjustment_enabled = true
		env.adjustment_brightness = 1.0
		env.adjustment_contrast = 1.06 if linear_blend else 1.03
		env.adjustment_saturation = 1.04 if linear_blend else 0.9
	else:
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.tonemap_exposure = 1.0
		env.adjustment_enabled = false
	# Forward+ only (the Compatibility renderer has none of these)
	# ambient occlusion costs ~1 ms of GPU: only with Shadows at Medium or better (High / Ultra presets)
	env.ssao_enabled = real and fwd and shadow_level >= 2
	# no glow (it bloomed the sunlit needle tips into halos that pulsed as the trees swayed) and no
	# screen-space bounce light (little to see for its cost)
	env.ssil_enabled = false
	env.glow_enabled = false
	if real_life:
		# a lens: the sun and bright sky bleed a little light around them
		env.glow_enabled = true
		env.glow_normalized = true
		env.glow_intensity = 0.3
		env.glow_strength = 1.0
		env.glow_bloom = 0.0                 # (any bloom lifts the whole picture into a milky veil)
		env.glow_hdr_threshold = 1.6
		env.glow_hdr_scale = 2.0
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
		for i in 7:
			env.set_glow_level(i, 1.0 if i in [2, 3, 4, 5] else 0.0)
	if env.ssao_enabled:
		env.ssao_radius = 1.4
		env.ssao_intensity = 1.6
		env.ssao_power = 1.3
		env.ssao_detail = 0.6
		env.ssao_light_affect = 0.15      # a touch of contact darkening in sunlight too


## Ultra lighting is on (Weather keeps the haze's colour and thickness in step with the sky).
static var view_now := 320.0          # the view distance that's set, m (where the haze ends)
static var ultra := false
const ULTRA_HAZE := 0.0022                  # volumetric fog density on a clear day
const REAL_EXPOSURE := 1.05                 # Real life: AgX is darker in the mid-tones than Filmic
const ULTRA_AMBIENT := 0.8                  # the GI adds bounce light in the shade: the flat ambient fill backs off a little


static func _apply_ultra(env: Environment, view: float) -> void:
	# global illumination: sunlight bounces off the dirt and slopes, the sky lights what it can see,
	# and the forest floor and gullies it can't see go darker (signed distance field GI: follows the
	# camera in cascades, no baking)
	env.sdfgi_enabled = ultra
	if ultra:
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.25
		env.sdfgi_use_occlusion = true
		# the sky lights the shade (without it, slopes facing away from a low sun went black)
		env.sdfgi_read_sky_light = true
		env.sdfgi_bounce_feedback = 0.45
		env.sdfgi_energy = 0.9
		env.sdfgi_normal_bias = 1.1
		env.sdfgi_probe_bias = 1.1
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
		# fewer rays, settled over more frames, GI worked out at half resolution: the world barely
		# changes, so it looks the same and saves ~1.5 ms (TAA smooths what noise is left)
		RenderingServer.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_32)
		RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_30_FRAMES)
	RenderingServer.gi_set_use_half_resolution(ultra)
	# haze you can see the sun through: shafts of light between the trees, distance that reads as air
	env.volumetric_fog_enabled = ultra
	if ultra:
		env.volumetric_fog_density = ULTRA_HAZE
		env.volumetric_fog_albedo = HAZE
		env.volumetric_fog_anisotropy = 0.55        # brighter looking toward the sun
		env.volumetric_fog_length = minf(view * 0.5, 240.0)
		env.volumetric_fog_detail_spread = 2.0
		env.volumetric_fog_gi_inject = 0.25
		env.volumetric_fog_ambient_inject = 0.1
		env.volumetric_fog_sky_affect = 0.0
		env.volumetric_fog_temporal_reprojection_enabled = true
		RenderingServer.environment_set_volumetric_fog_volume_size(160, 96)
	# a soft bloom on the bright sky and the sun only (the threshold keeps the sunlit needle tips,
	# which pulsed as halos with the old glow, out of it)
	if ultra and not real_life:
		env.glow_enabled = true
		env.glow_normalized = true
		env.glow_intensity = 0.5
		env.glow_strength = 1.0
		env.glow_bloom = 0.0
		env.glow_hdr_threshold = 1.35
		env.glow_hdr_scale = 1.5
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
		for i in 7:
			env.set_glow_level(i, 1.0 if i in [3, 4, 5] else 0.0)
	# the bounce light and haze soften colour: give a little back
	if ultra and env.adjustment_enabled and not real_life:
		env.adjustment_saturation += 0.1
		env.adjustment_contrast += 0.03
	# reflections: the puddles and wet mud mirror the sky, trees and rider (Weather turns them on
	# only when the ground is wet, so a dry day pays nothing)
	if ultra:
		env.ssr_max_steps = 48
		env.ssr_fade_in = 0.15
		env.ssr_fade_out = 2.0
		env.ssr_depth_tolerance = 0.3
	else:
		env.ssr_enabled = false
	# deeper contact shadow where things meet the ground
	if ultra and env.ssao_enabled:
		env.ssao_radius = 2.0
		env.ssao_intensity = 2.0
		env.ssao_power = 1.4
		env.ssao_detail = 0.8
		env.ssao_light_affect = 0.25
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH, true, 0.5, 2, 50, 300)


static func _apply_ultra_sun(sun: DirectionalLight3D, shadow_level: int) -> void:
	# a sun the size of the real one: shadows sharp at the base of a trunk, soft at the tip
	sun.light_angular_distance = 0.55 if ultra and shadow_level > 0 else 0.0
	sun.light_volumetric_fog_energy = 1.4 if ultra else 1.0
	if ultra and shadow_level > 0:
		# the sun's size already softens the shadow edges: the next filter level down looks the same
		# here and saves ~1 ms
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	if ultra and shadow_level >= 3:
		sun.directional_shadow_max_distance = 180.0
		sun.directional_shadow_split_1 = 0.04
		sun.directional_shadow_split_2 = 0.12
		sun.directional_shadow_split_3 = 0.35


static func shadows_on(settings: Dictionary) -> bool:
	return int(settings["gfx_shadows"]) > 0


static func _apply_shadows(sun: DirectionalLight3D, level: int, web := false) -> void:
	level = clampi(level, 0, 3)
	# Forward+ filters shadow edges far less than Compatibility: with the same map the swaying
	# tree crowns' self-shadows show stair-stepped edges that crawl every frame (flicker)
	var fwd := not web and RenderingServer.get_current_rendering_method() == "forward_plus"
	sun.shadow_enabled = level > 0
	if level > 0:
		sun.directional_shadow_max_distance = SHADOW_DIST[level]
		# (doubled on Forward+ for crisp shadows, but not on built-in graphics: the 4096 map alone
		# cost ~30 % of the frame on an Intel HD 620 on High; 2048 looks a touch softer)
		RenderingServer.directional_shadow_atlas_set_size(
			SHADOW_ATLAS[level] * (2 if fwd and level >= 2 and not integrated_gpu() else 1), true)
		# cascades: the first one covers just the rider and bike (a few metres), so their
		# shadow is sharp instead of the blocky stairs one big orthographic map gives
		if level == 1:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_split_1 = 0.12
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_split_1 = 0.05
			sun.directional_shadow_split_2 = 0.15
			sun.directional_shadow_split_3 = 0.4
		sun.directional_shadow_blend_splits = level >= 3 or fwd
		sun.shadow_blur = 0.6      # day2video3 #23: crisp rider / bike shadow
		sun.shadow_normal_bias = 1.0
		if fwd:
			sun.shadow_blur = 1.3
			sun.shadow_normal_bias = 1.8   # no self-shadow speckle on the thin swaying needles
		RenderingServer.directional_soft_shadow_filter_set_quality(
			[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
			RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][level]
			if not fwd else [RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
			RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][level])


## Distance-cull every mesh under node (frustum culling is automatic; this drops far objects).
static func _cull(node: Node, end: float) -> void:
	for gi in node.find_children("*", "GeometryInstance3D", true, false):
		(gi as GeometryInstance3D).visibility_range_end = end
		(gi as GeometryInstance3D).visibility_range_end_margin = 8.0
