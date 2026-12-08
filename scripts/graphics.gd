class_name Graphics
extends RefCounted
## Graphics settings: quality presets plus individual render scale, anti-aliasing, view
## distance (camera far plane, depth fog and distance culling of terrain tiles and placed
## scenery), terrain/model LOD, sun shadows, VSync and an FPS cap.
## Values live in Hud.settings (saved with the other settings); apply() pushes them to the scene.

const PRESETS := ["Low", "Medium", "High", "Ultra"]
const AA := ["Off", "MSAA 2x", "MSAA 4x", "MSAA 8x"]
const VIEW := ["Near", "Medium", "Far", "Max"]
const VIEW_M := [220.0, 320.0, 550.0, 900.0]
const LOD := ["Low", "Medium", "High", "Ultra"]
const LOD_THRESHOLD := [4.0, 2.0, 1.0, 0.0]    # screen-space error in px before a lower LOD is used
const SHADOWS := ["Off", "Low", "Medium", "High"]
const SHADOW_DIST := [0.0, 35.0, 70.0, 120.0]
const SHADOW_ATLAS := [1024, 1024, 2048, 4096]
const FPS := ["Unlimited", "30", "60", "120", "144"]
const FPS_VAL := [0, 30, 60, 120, 144]
const HAZE := Color(0.80, 0.91, 0.96)            # fog + below-horizon sky, so far edges fade out

## preset index -> values; "scale" is desktop render scale (the web build has its own option)
const PRESET_VALUES := [
	{"gfx_scale": 0.75, "gfx_aa": 0, "gfx_view": 0, "gfx_lod": 0, "gfx_shadows": 0},
	{"gfx_scale": 0.9, "gfx_aa": 1, "gfx_view": 1, "gfx_lod": 1, "gfx_shadows": 1},
	{"gfx_scale": 1.0, "gfx_aa": 2, "gfx_view": 2, "gfx_lod": 2, "gfx_shadows": 2},
	{"gfx_scale": 1.0, "gfx_aa": 3, "gfx_view": 3, "gfx_lod": 3, "gfx_shadows": 3},
]


static func defaults(web: bool) -> Dictionary:
	var d: Dictionary = PRESET_VALUES[0 if web else 2].duplicate()
	d["gfx_preset"] = 0 if web else 2
	d["gfx_vsync"] = true
	d["gfx_fps"] = 0
	return d


## Copy a preset's values into settings (the individual options then show what it chose).
static func use_preset(settings: Dictionary, index: int) -> void:
	settings["gfx_preset"] = index
	for k: String in PRESET_VALUES[index]:
		settings[k] = PRESET_VALUES[index][k]


static func apply(root: Node, settings: Dictionary, cam: Camera3D, terrain: Node3D, extra_cull: Array[Node],
		web: bool) -> void:
	var vp := root.get_viewport()
	# anti-aliasing
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X][
		clampi(int(settings["gfx_aa"]), 0, 3)]
	# render scale (desktop; the web build keeps its own resolution budget option)
	if not web:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = clampf(float(settings["gfx_scale"]), 0.5, 1.0)
	# LOD: terrain tiles and imported models switch detail by on-screen error
	vp.mesh_lod_threshold = LOD_THRESHOLD[clampi(int(settings["gfx_lod"]), 0, 3)]
	# view distance: far plane, fog to hide the cut-off, and distance culling
	var view: float = VIEW_M[clampi(int(settings["gfx_view"]), 0, 3)]
	if cam:
		cam.far = view + 60.0
	for c in root.get_children():
		if c is WorldEnvironment:
			var env: Environment = (c as WorldEnvironment).environment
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
			if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
				# no grey "ground" band under the horizon past the map edge
				var psm := env.sky.sky_material as ProceduralSkyMaterial
				psm.ground_horizon_color = HAZE
				psm.ground_bottom_color = HAZE.darkened(0.12)
				psm.ground_curve = 0.2
		elif c is DirectionalLight3D:
			_apply_shadows(c as DirectionalLight3D, int(settings["gfx_shadows"]))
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


static func shadows_on(settings: Dictionary) -> bool:
	return int(settings["gfx_shadows"]) > 0


static func _apply_shadows(sun: DirectionalLight3D, level: int) -> void:
	level = clampi(level, 0, 3)
	sun.shadow_enabled = level > 0
	if level > 0:
		sun.directional_shadow_max_distance = SHADOW_DIST[level]
		RenderingServer.directional_shadow_atlas_set_size(SHADOW_ATLAS[level], true)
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
		sun.directional_shadow_blend_splits = level >= 3
		sun.shadow_blur = 0.6      # day2video3 #23: crisp rider / bike shadow
		RenderingServer.directional_soft_shadow_filter_set_quality(
			[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
			RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][level])


## Distance-cull every mesh under node (frustum culling is automatic; this drops far objects).
static func _cull(node: Node, end: float) -> void:
	for gi in node.find_children("*", "GeometryInstance3D", true, false):
		(gi as GeometryInstance3D).visibility_range_end = end
		(gi as GeometryInstance3D).visibility_range_end_margin = 8.0
