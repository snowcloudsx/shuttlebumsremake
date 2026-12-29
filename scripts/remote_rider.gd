class_name RemoteRider
extends Node3D
## Another rider on the same map (multiplayer): a copy of the bike and a rider in their own
## outfit and bike paint, posed from the frames Net receives. Visual only: no collisions.
##
## Kept cheap like the race ghost: the bike's ~160 meshes are merged into one mesh per moving
## part and material at a lower LOD, nothing is drawn past FAR, and limbs are re-posed only
## within LIMBS. A name tag floats above the rider.

const FAR := 300.0
const LIMBS := 60.0
## Name tags (2026-12-19, user: "way cleaner and less in the way", not through walls): smaller and a
## little see-through, hidden behind walls and hills (depth tested), faded out past TAG_FAR and
## when the rider is right next to you (riding together it covered the screen).
const TAG_FAR := 70.0
const TAG_FADE := 20.0             # m the far fade takes
const TAG_NEAR := 3.0              # closer than this: no tag
const TAG_HEIGHT := 2.05           # m above the rider's feet (clear of the helmet)
const SHADOW_NEAR := 35.0         # shadows only this close to the camera
const MOTOR_NEAR := 45.0          # an electric motocross bike is heard this close ...
const MOTORS := 2                 # ... but only this many at once (each is made live; 1 on web)
const WHEEL_NEAR := 30.0          # spoked wheels this close; a plain tyre and hub beyond

var rider_name := ""
var _bike: Node3D
var _rider: RiderSkin
var _parts: Array[Node3D] = []
var _paint := {}
var _tag: Label3D
var _lvl_tag: Label3D
var _style := {}
var _look := {}
var _art := {}                    # layer -> ImageTexture: their painted / uploaded artwork
var _shadows := true
var _model := -1                  # Bike.MODELS index of the bike they ride
static var ride_volume := 0.8       # Settings > Sound, the ride (main.gd)
var _motor: MotorSynth
var _engine: PetrolEngine         # ... and its engine and gearbox, if it's a petrol one
static var tyre_stream: AudioStreamWAV
static var _passing: Array[RemoteRider] = []
var _tyre_voice: AudioStreamPlayer3D
var _distance := INF
var _was_at := Vector3.INF
var _was_t := 0
var _going := 0.0                 # m/s along the bike, smoothed
var _push := 0.0                  # its motor's load, guessed from how it speeds up
static var _heard: Array[RemoteRider] = []        # whose motors are on now
static var _plain: StandardMaterial3D        # untextured parts, coloured per vertex
static var _tyre: StandardMaterial3D
static var _hub: StandardMaterial3D
static var _merge_cache := {}     # bike model (its meshes) -> {group path: [mesh, shadow mesh or null, wheel box]}
static var _shadow_cache := {}    # rider body mesh -> its one-surface shadow stand-in


func build(_src: Bike, look: Dictionary, who: String) -> void:
	rider_name = who
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF    # posed every frame from Net
	_build_bike(BikeCatalog.index_for_look(look))
	_tag = Label3D.new()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.fixed_size = true
	_tag.pixel_size = 0.0011
	_tag.font_size = 21
	_tag.outline_size = 6
	_tag.modulate = Color(1, 1, 1, 0.88)
	_tag.outline_modulate = Color(0, 0, 0, 0.55)
	_tag.render_priority = Material.RENDER_PRIORITY_MAX    # after the helmet cam's fisheye (head_cam.gd), like rain
	_fade_tag(_tag)
	_tag.text = who
	add_child(_tag)
	# their rider level (Progress), small above the name
	_lvl_tag = Label3D.new()
	_lvl_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_lvl_tag.fixed_size = true
	_lvl_tag.pixel_size = 0.0011
	_lvl_tag.font_size = 14
	_lvl_tag.outline_size = 5
	_lvl_tag.outline_modulate = Color(0, 0, 0, 0.55)
	_lvl_tag.modulate = Color(UiStyle.ACCENT_TEXT, 0.85)
	_lvl_tag.render_priority = Material.RENDER_PRIORITY_MAX    # after the helmet cam's fisheye (head_cam.gd), like rain
	_fade_tag(_lvl_tag)
	_lvl_tag.offset = Vector2(0, 20)
	_tag.add_child(_lvl_tag)
	set_look(look)


## Their bike (Garage > Bike > Bike): a copy of that model, merged for drawing.
func _build_bike(i: int) -> void:
	i = clampi(i, 0, Bike.MODELS.size() - 1)
	if i == _model and _bike:
		return
	var keep := _bike.global_transform if _bike else Transform3D()
	if _bike:
		_bike.queue_free()
		remove_child(_bike)
	_model = i
	_bike = Bike.visual_copy(i)
	_bike.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_bike)
	if keep != Transform3D():
		_bike.global_transform = keep
	_parts.clear()
	for path: String in Bike.PART_PATHS:
		_parts.append(_bike.get_node(path))
	_merge_bike()
	_shadows = true


## Their outfit and paint changed (or first build). A new sleeves / helmet type rebuilds the rider.
## A different bike rebuilds the bike.
func set_look(look: Dictionary) -> void:
	_build_bike(BikeCatalog.index_for_look(look))
	var st := GarageLook.geometry_style(look)
	if _rider == null or st != _style:
		var keep := _rider.global_transform if _rider else Transform3D()
		if _rider:
			_rider.queue_free()
		_style = st
		_rider = RiderSkin.for_other_rider(st)
		_rider.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_rider)
		_rider.global_transform = keep
		_finish(_rider)
		_shadows = true           # new meshes cast shadows; pose() turns them off again if far
	_look = look
	if _lvl_tag:
		var lv := int(look.get("lvl", 0))
		_lvl_tag.text = ("LV %d" % lv) if lv > 0 else ""
	var mats := _rider.own_mats
	GarageLook.apply_rider_to(look, func(key: String) -> Material: return mats.get(key), false, _art)
	Bike.paint_tree(_bike, look, _paint)
	_paint_far_tyres(look)


## The plain tyres drawn far away: in their sidewall colour (what shows from the side), else the tread's.
func _paint_far_tyres(look: Dictionary) -> void:
	var hex := BikeParts.colour(look, "sidewall")
	if hex == "":
		hex = BikeParts.colour(look, "tread")
	var mat := _tyre
	if hex != "":
		mat = _tyre.duplicate() as StandardMaterial3D
		mat.albedo_color = Color.html(hex)
	for n in _bike.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh is TorusMesh and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			mi.material_override = mat


## Their artwork arrived or changed: {layer: ImageTexture} (missing layer = none).
func set_art(art: Dictionary) -> void:
	_art = art
	if _rider:
		var mats := _rider.own_mats
		GarageLook.apply_rider_to(_look, func(key: String) -> Material: return mats.get(key), false, _art)


func pose(fr: Array, eye: Vector3) -> void:
	var bike_pose: Transform3D = fr[0]
	_bike.global_transform = bike_pose
	_rider.global_transform = fr[1]
	_tag.global_position = (fr[1] as Transform3D).origin + Vector3.UP * TAG_HEIGHT
	var d2 := bike_pose.origin.distance_squared_to(eye) if eye != Vector3.INF else 0.0
	if eye != Vector3.INF:
		_run_motor(bike_pose, sqrt(d2))
	var near := d2 < SHADOW_NEAR * SHADOW_NEAR
	if near != _shadows:
		_shadows = near
		for n in find_children("Shadow*", "GeometryInstance3D", true, false):
			(n as GeometryInstance3D).visible = near
	if d2 > LIMBS * LIMBS:
		return
	for k in mini(_parts.size(), (fr[2] as Array).size()):
		_parts[k].transform = fr[2][k]
	BikeLinkage.follow(_bike)
	var sk := _rider.skeleton
	for k in mini(sk.get_bone_count(), (fr[3] as Array).size()):
		sk.set_bone_pose(k, fr[3][k])


## Their motor, if it's a motorbike. Nothing about it is sent: its pitch is how fast they go (a petrol
## one's through the gears its own rider would pick), its load how they speed up or slow down (and climb).
func _run_motor(at: Transform3D, far: float) -> void:
	var moto: Dictionary = BikeCatalog.at(_model).get("moto", {})
	var now := Time.get_ticks_usec()
	var dt := (now - _was_t) / 1e6
	if _was_at == Vector3.INF or dt > 0.25 or at.origin.distance_to(_was_at) > 5.0:
		_going = 0.0               # just here, or put somewhere else
		_push = 0.0
	elif dt > 0.0:
		var fwd := -at.basis.z.normalized()
		var v := (at.origin - _was_at).dot(fwd) / dt
		var before := _going
		_going = lerpf(_going, v, 1.0 - exp(-dt / 0.08))
		var a := (_going - before) / dt + 9.8 * fwd.y
		var load := clampf((a + 0.4) / 8.0, 0.0, 1.0) if a > -0.4 else clampf((a + 0.4) / 8.0, -0.6, 0.0)
		_push = lerpf(_push, load, 1.0 - exp(-dt / 0.12))
	_was_at = at.origin
	_was_t = now
	if moto.has("gears") != (_engine != null):
		_stop_motor()
		if _motor:
			_motor.queue_free()
			_motor = null
		_engine = PetrolEngine.new(moto, float(BikeCatalog.at(_model)["r"])) if moto.has("gears") else null
	if moto.is_empty():
		if _motor:
			_stop_motor()
		_pass_by(at.origin, far)
		return
	_stop_pass()
	_heard = _heard.filter(func(r: Variant) -> bool: return is_instance_valid(r))
	if far > MOTOR_NEAR or ride_volume <= 0.0 or not is_visible_in_tree():
		_stop_motor()
		return
	if self not in _heard:
		if _heard.size() >= (1 if OS.has_feature("web") else MOTORS):
			return
		_heard.append(self)
	if _motor == null:
		_motor = EngineSynth.new() if _engine else MotorSynth.new()
		_motor.unit_size = 5.0
		_motor.max_distance = MOTOR_NEAR
		add_child(_motor)
	_motor.global_position = at.origin
	var gain := ride_volume * (1.0 - smoothstep(MOTOR_NEAR * 0.7, MOTOR_NEAR, far))
	var turning := absf(_going) / float(BikeCatalog.at(_model)["r"])
	if _engine:
		_engine.turn(clampf(dt, 0.0, 0.1), turning, turning, maxf(_push, 0.0))
		_motor.set_state(_engine.rpm / PetrolEngine.RPM, _push if _engine.cut <= 0.0 else 0.0, gain)
	else:
		_motor.set_state(turning * float(moto["reduction"]), _push, gain)


## A quiet pass-by from replicated motion. Reserve the motor slots for electric bikes.
func _pass_by(pos: Vector3, far: float) -> void:
	_distance = far
	if far > 22.0 or absf(_going) < 1.0 or not is_visible_in_tree() or ride_volume <= 0.0 or tyre_stream == null:
		_stop_pass()
		return
	if self not in _passing:
		if _passing.size() >= (1 if OS.has_feature("web") else 3):
			var last := _passing[0]
			for other in _passing:
				if other._distance > last._distance:
					last = other
			if far + 1.0 >= last._distance:
				return
			last._stop_pass()
		_passing.append(self)
	if _tyre_voice == null:
		_tyre_voice = AudioStreamPlayer3D.new()
		_tyre_voice.stream = tyre_stream
		_tyre_voice.unit_size = 4.0
		_tyre_voice.max_distance = 22.0
		add_child(_tyre_voice)
	var speed := smoothstep(1.0, 16.0, absf(_going))
	_tyre_voice.global_position = pos
	_tyre_voice.volume_db = linear_to_db(maxf(0.0001, speed * ride_volume * 0.28))
	_tyre_voice.pitch_scale = 0.66 + 0.78 * speed
	if not _tyre_voice.playing:
		_tyre_voice.play()


func _stop_pass() -> void:
	if _tyre_voice and _tyre_voice.playing:
		_tyre_voice.stop()
	_passing.erase(self)


## Nobody has posed them for a moment (hidden, gone quiet, a paused replay): no motor either.
func _process(_delta: float) -> void:
	if self in _passing and Time.get_ticks_usec() - _was_t > 250000:
		_stop_pass()
	if _motor and self in _heard and Time.get_ticks_usec() - _was_t > 250000:
		_stop_motor()


func _stop_motor() -> void:
	if _motor:
		_motor.set_state(0.0, 0.0, 0.0)
	_heard.erase(self)


func _exit_tree() -> void:
	_passing.erase(self)
	_heard.erase(self)


## Depth tested (walls and hills hide it), faded in a few metres out and out towards TAG_FAR.
static func _fade_tag(l: Label3D) -> void:
	l.no_depth_test = false
	l.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	l.visibility_range_begin = TAG_NEAR
	l.visibility_range_begin_margin = 1.5
	l.visibility_range_end = TAG_FAR
	l.visibility_range_end_margin = TAG_FADE


## Replays: no floating name in the shot.
func set_tag_visible(on: bool) -> void:
	if _tag:
		_tag.visible = on


## Where their bike is (trains: the spectator camera follows it).
func bike_xf() -> Transform3D:
	return _bike.global_transform if _bike else global_transform


func position_now() -> Vector3:
	return _bike.global_position if _bike else global_position


# ------------------------------------------------------------------ building

## Shadows come from cheap shadow-only stand-ins (one draw per part and cascade instead of one
## per material): the body as one skinned surface; the helmet keeps its own.
func _finish(root: Node) -> void:
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		g.visibility_range_end = FAR
		if g is MeshInstance3D and String(g.name).contains("cushion"):
			g.visible = false       # helmet padding: inside the shell
	var rider := root as RiderSkin
	if rider:
		var body := rider.mesh_instance
		var shadow := MeshInstance3D.new()
		shadow.name = "ShadowBody"
		shadow.skin = body.skin
		if not _shadow_cache.has(body.mesh):
			if _shadow_cache.size() >= 8:
				_shadow_cache.erase(_shadow_cache.keys()[0])
			shadow.mesh = body.mesh
			Race.GhostRider._merge_surfaces(shadow)
			_shadow_cache[body.mesh] = shadow.mesh
		shadow.mesh = _shadow_cache[body.mesh]
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		shadow.visibility_range_end = SHADOW_NEAR + 5.0
		body.get_parent().add_child(shadow)
		shadow.skeleton = NodePath("..")
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## One mesh per rigid group (the frame, and each moving part) with one surface per textured
## material and one for all the untextured ones (vertex colours), at a lower LOD. Base
## materials are kept so paint_tree finds the paintable ones.
func _merge_bike() -> void:
	if _plain == null:
		_plain = StandardMaterial3D.new()
		_plain.resource_name = "M_Plain"
		_plain.vertex_color_use_as_albedo = true
		_plain.vertex_color_is_srgb = true        # (without it dark parts come out grey)
		_plain.roughness = 0.85
		_tyre = StandardMaterial3D.new()
		_tyre.albedo_color = Color(0.05, 0.05, 0.05)
		_tyre.roughness = 0.95
		_hub = StandardMaterial3D.new()
		_hub.albedo_color = Color(0.1, 0.1, 0.11, 0.35)
		_hub.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hub.cull_mode = BaseMaterial3D.CULL_DISABLED
		_hub.roughness = 0.7
	var groups: Array[Node3D] = [_bike]
	groups.append_array(_parts)
	groups.append_array(BikeLinkage.nodes(_bike))
	var meshes := _bike.find_children("*", "MeshInstance3D", true, false)
	# merging walks every vertex in GDScript (~0.5 s): done once per bike model, then shared (the
	# paint goes on per-rider override materials, so the meshes themselves are the same for all)
	var sig := []
	for n in meshes:
		var mm := (n as MeshInstance3D).mesh
		sig.append(mm.get_rid().get_id() if mm else 0)
	var key := hash(sig)
	if not _merge_cache.has(key):
		if _merge_cache.size() >= 6:
			_merge_cache.erase(_merge_cache.keys()[0])
		_merge_cache[key] = _merge_meshes(groups, meshes)
	var built: Dictionary = _merge_cache[key]
	for n in meshes:
		(n as MeshInstance3D).mesh = null      # the originals: replaced by the merged meshes
		(n as MeshInstance3D).visible = false
	for g in groups:
		var e: Array = built.get(String(_bike.get_path_to(g)), [])
		if e.is_empty():
			continue
		var merged := MeshInstance3D.new()
		merged.mesh = e[0]
		merged.name = "RemoteMerged"
		merged.visibility_range_end = FAR
		merged.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(merged)
		if String(g.name).ends_with("Spin"):
			merged.visibility_range_end = WHEEL_NEAR
			_stand_in_wheel(g, e[2])     # its tyre also casts the wheel's shadow
		elif e[1] != null:
			var shadow := MeshInstance3D.new()
			shadow.name = "ShadowPart"
			shadow.mesh = e[1]
			shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			shadow.visibility_range_end = SHADOW_NEAR + 5.0
			g.add_child(shadow)


## The merged meshes of one bike model: {group path: [mesh, shadow mesh or null, wheel box]}.
func _merge_meshes(groups: Array[Node3D], meshes: Array[Node]) -> Dictionary:
	var out := {}
	var buckets := {}           # group -> {material -> [verts, normals, tangents, uvs, indices, colours]}
	for g in groups:
		buckets[g] = {}
	for n in meshes:
		var mi := n as MeshInstance3D
		if mi.has_meta("batched"):
			mi.mesh = null          # the web build's own batches: rebuilt below from the originals
			continue
		if mi.mesh == null or (not mi.visible and not mi.has_meta("batch_hidden")) or mi.skin != null:
			mi.mesh = null
			continue
		var owner_group := _bike
		var walk: Node = mi
		while walk != null and walk != _bike:
			if walk in groups:
				owner_group = walk
				break
			walk = walk.get_parent()
		var rel := Transform3D()      # mesh -> group, from local transforms (not in the tree yet)
		walk = mi
		while walk != owner_group and walk is Node3D:
			rel = (walk as Node3D).transform * rel
			walk = walk.get_parent()
		var nbasis := rel.basis.inverse().transposed()
		for si in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(si)
			if m == null:
				m = mi.get_surface_override_material(si)
			var arr := mi.mesh.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			if v.is_empty():
				continue
			var tint := Color.WHITE
			var key: Variant = m
			var sm := m as StandardMaterial3D
			if sm and sm.albedo_texture == null and sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED \
					and not BikeCatalog.paintable().has(sm.resource_name):
				key = _plain
				tint = sm.albedo_color
			if not buckets[owner_group].has(key):
				buckets[owner_group][key] = [PackedVector3Array(), PackedVector3Array(), PackedFloat32Array(),
					PackedVector2Array(), PackedInt32Array(), PackedColorArray(), {}]
			var bk: Array = buckets[owner_group][key]
			var part := BikeParts.of(mi.mesh, si)      # (in the vertex colour's alpha: garage_paint.gdshader)
			tint.a = part / 255.0
			bk[6][part] = true
			var nrm: Variant = arr[Mesh.ARRAY_NORMAL]
			var tan: Variant = arr[Mesh.ARRAY_TANGENT]
			var uv: Variant = arr[Mesh.ARRAY_TEX_UV]
			var has_n := nrm is PackedVector3Array and (nrm as PackedVector3Array).size() == v.size()
			var has_t := tan is PackedFloat32Array and (tan as PackedFloat32Array).size() == v.size() * 4
			var has_uv := uv is PackedVector2Array and (uv as PackedVector2Array).size() == v.size()
			var base: int = (bk[0] as PackedVector3Array).size()
			for k in v.size():
				bk[0].append(rel * v[k])
				bk[1].append((nbasis * (nrm[k] if has_n else Vector3.UP)).normalized())
				if has_t:
					var t := (rel.basis * Vector3(tan[k * 4], tan[k * 4 + 1], tan[k * 4 + 2])).normalized()
					bk[2].append_array([t.x, t.y, t.z, tan[k * 4 + 3]])
				else:
					bk[2].append_array([1.0, 0.0, 0.0, 1.0])
				bk[3].append(uv[k] if has_uv else Vector2.ZERO)
				bk[5].append(tint)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			if part != BikeParts.number("grips"):      # (thinned out, the bar shows through them)
				idx = Race.GhostRider._lod_indices(mi.mesh, si, idx)
			if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
				for x: int in idx:
					bk[4].append(base + x)
			else:
				for k in v.size():
					bk[4].append(base + k)
		mi.mesh = null
	for g in groups:
		var mats: Dictionary = buckets[g]
		if mats.is_empty():
			continue
		var mesh := ArrayMesh.new()
		var parts_in := []
		for m: Variant in mats:
			var bk: Array = mats[m]
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = bk[0]
			arrays[Mesh.ARRAY_NORMAL] = bk[1]
			arrays[Mesh.ARRAY_TANGENT] = bk[2]
			arrays[Mesh.ARRAY_TEX_UV] = bk[3]
			arrays[Mesh.ARRAY_INDEX] = bk[4]
			arrays[Mesh.ARRAY_COLOR] = bk[5]
			parts_in.append((bk[6] as Dictionary).keys())
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(mesh.get_surface_count() - 1, m)
		mesh.set_meta("parts_in", parts_in)         # per surface, for Bike.paint_tree
		var all := PackedVector3Array()
		var all_idx := PackedInt32Array()
		for m: Variant in mats:
			var base := all.size()
			all.append_array(mats[m][0])
			for x: int in mats[m][4]:
				all_idx.append(base + x)
		var shadow_mesh: ArrayMesh = null
		var box := AABB()
		if String(g.name).ends_with("Spin"):
			box = AABB(all[0], Vector3.ZERO)
			for p in all:
				box = box.expand(p)
		elif g.name not in ["PedalL", "PedalR"]:
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = all
			arrays[Mesh.ARRAY_INDEX] = all_idx
			shadow_mesh = ArrayMesh.new()
			shadow_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out[String(_bike.get_path_to(g))] = [mesh, shadow_mesh, box]
	return out


## Past WHEEL_NEAR a spoked wheel (~10k triangles) reads the same as a tyre ring and a faint hub disc.
func _stand_in_wheel(g: Node3D, box: AABB) -> void:
	var axis := 0                   # the thin side is the axle
	for k in 3:
		if box.size[k] < box.size[axis]:
			axis = k
	var r := 0.0
	for k in 3:
		if k != axis:
			r = maxf(r, box.size[k] * 0.5)
	var turn := Basis()             # Torus / Cylinder axes are Y; point Y along the axle
	if axis == 0:
		turn = Basis(Vector3.BACK, PI / 2)
	elif axis == 2:
		turn = Basis(Vector3.RIGHT, PI / 2)
	var tyre := TorusMesh.new()
	tyre.outer_radius = r
	tyre.inner_radius = r - 0.065
	tyre.rings = 32
	tyre.ring_segments = 8
	var disc := CylinderMesh.new()
	disc.top_radius = r - 0.06
	disc.bottom_radius = r - 0.06
	disc.height = 0.01
	disc.radial_segments = 20
	disc.rings = 1
	for e: Array in [[tyre, _tyre, "FarWheel"], [disc, _hub, "FarWheel"], [tyre, _tyre, "ShadowWheel"]]:
		var mi := MeshInstance3D.new()
		mi.mesh = e[0]
		mi.material_override = e[1]
		mi.transform = Transform3D(turn, box.get_center())
		mi.name = e[2]
		if e[2] == "ShadowWheel":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			mi.visibility_range_end = SHADOW_NEAR + 5.0
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_begin = WHEEL_NEAR
			mi.visibility_range_end = FAR
		g.add_child(mi)
