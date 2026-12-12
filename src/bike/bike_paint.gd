class_name BikePaint
## Garage paint jobs for the V10 model: recolours the frame, its dark accents and decals, and
## the fork / shock accents, by swapping their materials for garage_paint.gdshader.
##
## Used for your own bike (Bike.apply_paint) and for other players' bikes (RemoteRider).
## Works on the imported model parts and on the web build's merged meshes alike.

const PAINT_SHADER := preload("res://src/bike/garage_paint.gdshader")

## Model material name -> the hue its stock paint has (frame red, fork / shock orange).
const PAINTABLE := {"M_Frame": 0.0, "M_Fox40_1": 0.08, "M_FoxDHX2": 0.08}

## The look keys this file reads; any that are missing take GarageLook.DEFAULT.
const KEYS := ["frame_on", "frame", "accent_on", "accent", "decal_on", "decal", "fork_on", "fork", "finish"]


## Paints every V10 surface under `root` with `look` (a GarageLook dictionary).
## `cache` maps material name -> ShaderMaterial; keep one per bike so they are made only once.
static func paint_tree(root: Node, look: Dictionary, cache: Dictionary) -> void:
	for k: String in KEYS:
		if not look.has(k):
			look = look.duplicate()
			look[k] = GarageLook.DEFAULT[k]
	var finish: float = GarageLook.FINISH_ROUGH[clampi(int(look.get("finish", 0)), 0, 3)]
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(i)
			if base == null and mi.get_surface_override_material(i) == null:
				continue
			var name_key := base.resource_name if base else ""
			if not PAINTABLE.has(name_key):
				continue
			var sm := _material_for(cache, name_key, base as StandardMaterial3D)
			var custom := false
			if name_key == "M_Frame":
				sm.set_shader_parameter("swap_paint", bool(look["frame_on"]))
				sm.set_shader_parameter("paint", GarageLook.col(look, "frame"))
				sm.set_shader_parameter("swap_dark", bool(look["accent_on"]))
				sm.set_shader_parameter("dark", GarageLook.col(look, "accent"))
				sm.set_shader_parameter("swap_light", bool(look["decal_on"]))
				sm.set_shader_parameter("light", GarageLook.col(look, "decal"))
				sm.set_shader_parameter("finish", finish)
				custom = bool(look["frame_on"]) or bool(look["accent_on"]) or bool(look["decal_on"]) or finish >= 0.0
			else:
				sm.set_shader_parameter("swap_paint", bool(look["fork_on"]))
				sm.set_shader_parameter("paint", GarageLook.col(look, "fork"))
				custom = bool(look["fork_on"])
			# stock look: drop the override so the original material shows
			mi.set_surface_override_material(i, sm if custom else null)


## The paint material for one model material, made from its textures the first time.
static func _material_for(cache: Dictionary, key: String, base: StandardMaterial3D) -> ShaderMaterial:
	if cache.has(key):
		return cache[key]
	var sm := ShaderMaterial.new()
	sm.shader = PAINT_SHADER
	if base:
		sm.set_shader_parameter("albedo_tex", base.albedo_texture)
		sm.set_shader_parameter("albedo_color", base.albedo_color)
		sm.set_shader_parameter("has_mr", base.roughness_texture != null)
		sm.set_shader_parameter("mr_tex", base.roughness_texture)
		sm.set_shader_parameter("metallic_value", base.metallic)
		sm.set_shader_parameter("roughness_value", base.roughness)
		sm.set_shader_parameter("has_normal", base.normal_enabled and base.normal_texture != null)
		sm.set_shader_parameter("normal_tex", base.normal_texture)
		sm.set_shader_parameter("normal_depth", base.normal_scale)
	sm.set_shader_parameter("ref_hue", PAINTABLE[key])
	cache[key] = sm
	return sm
