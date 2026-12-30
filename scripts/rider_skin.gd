class_name RiderSkin
extends Node3D
## The rider as one continuous skinned character (Skeleton3D + a single skinned mesh):
## baggy white tee with short sleeves, loose black trousers, black shoes and gloves, bare
## forearms, face with nose/ears/chin, white half-shell helmet with black stripe, visor and
## goggles. Bones are driven from the Rider's segment endpoints (rider.seg) every frame, or
## from the crash ragdoll's rigid bodies, so the body bends at the joints instead of being
## separate pieces.
##
## Rest pose (skeleton space = rider space, -Z forward, +Y up): standing, arms and legs straight
## down. Pelvis (0, 1.0, 0), neck (0, 1.5, 0), shoulders (+-0.19, 1.44, 0), hips (+-0.1, 1.0, 0).

## SPINE is the abdomen; PELVIS and CHEST (added last so indices stay stable) let the back
## curve through the belly instead of the whole torso hinging at the hips.
enum B { SPINE, HEAD, UA_L, FA_L, HAND_L, UA_R, FA_R, HAND_R, TH_L, SH_L, FOOT_L, TH_R, SH_R, FOOT_R, PELVIS, CHEST }
const NAMES := ["spine", "head", "ua_l", "fa_l", "hand_l", "ua_r", "fa_r", "hand_r",
	"th_l", "sh_l", "foot_l", "th_r", "sh_r", "foot_r", "pelvis", "chest"]

## Render layer of the rider's own helmet: first-person cameras leave it out (HeadCam).
const POV_HIDDEN_LAYER := 1 << 19
const PEL_Y := 1.0
const NECK_Y := 1.5
const SH_Y := 1.44
const SH_X := 0.19
const ELB_Y := SH_Y - 0.30
const WR_Y := ELB_Y - 0.30
const HIP_X := 0.10
const KNEE_Y := PEL_Y - 0.44
const ANK_Y := KNEE_Y - 0.45
const CHEST_Y := PEL_Y + 0.27
const HEAD_TILT := 48.0      # deg the head is pitched back from the torso line (looks ahead)
# The neck carries on from the back with only a slight lift (NECK_LIFT) and the rest of the
# tilt happens at the top of the neck (the skull's pivot, NECK_TOP above the base), the way a
# rider's neck reaches forward with the chin up, instead of the whole tilt at the shoulders
# (which stood the neck upright and craned the head back).
const NECK_LIFT := 16.0
## Upper back rounded forward from the spine line (rad): the riders in the inspiration clips
## hunch, shoulders rolled over the bars (was 0.10, a nearly straight back)
const BACK_ROUND := 0.24
const NECK_TOP := 0.085

# limb rest bases: arms bend about +X (elbow), legs about -X (knee); see _limb_basis
const ARM_REST := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
const LEG_REST := Basis(Vector3(-1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1))

const SHIRT := Color(0.94, 0.94, 0.93)
const PANTS := Color(0.07, 0.07, 0.08)
const SKIN := Color(0.86, 0.66, 0.52)
const GLOVE := Color(0.06, 0.06, 0.06)
const CUFF := Color(0.66, 0.66, 0.68)     # the grey gauntlet cuff of the glove (Download(14))
const HELMET := Color(0.95, 0.95, 0.96)
const STRIPE := Color(0.04, 0.04, 0.05)
const LENS := Color(0.03, 0.03, 0.04)
const SOLE := Color(0.25, 0.25, 0.26)
const HAIR := Color(0.16, 0.11, 0.08)

## Rider body from MakeHuman (CC0), baked into this rest pose by tools/bake_rider_body.gd:
## surfaces skin (head, neck, arms), shin, eye, brow. COLOR.r picks the weight function.
const BODY_PATH := "res://assets/rider/rider_body.res"
## Real hands (MakeHuman, gripping the bar) for the gloves: tools/bake_rider_hands.gd
const HANDS_PATH := "res://assets/rider/rider_hands.res"
static var _hands_cache: Array = []
static var _body_cache := {}
static var beta_body := true
var _flex := Vector4.ZERO  # left/right elbows, then left/right knees
var _compression := 0.0


static func set_beta_body(on: bool) -> void:
	if beta_body == on:
		return
	beta_body = on
	for ref in _skins:
		var sk := ref.get_ref() as RiderSkin
		if is_instance_valid(sk) and sk.own_style.is_empty():
			sk._flex = Vector4.ZERO
			sk._compression = 0.0
			for i in [B.CHEST, B.PELVIS, B.TH_L, B.TH_R]:
				sk.skeleton.set_bone_pose_scale(i, Vector3.ONE)
	for key in ["shirt", "pants"]:
		var fabric := mat(key) as ShaderMaterial
		if fabric:
			fabric.set_shader_parameter("body_flex", Vector4.ZERO)
			fabric.set_shader_parameter("body_compression", 0.0)
	rebuild_all()


# Shape the skin before binding it. Keep the original UVs, wrist and ankle openings.
static func _contour(p: Vector3, region: float) -> Vector3:
	var side := signf(p.x)
	if region < 0.12:
		var chest := exp(-pow((p.y - 1.36) / 0.11, 2))
		var traps := exp(-pow((p.y - 1.47) / 0.052, 2))
		p.x *= 1.0 + chest * 0.035 + traps * 0.045
		p.z *= 1.0 + chest * 0.05 + traps * 0.04
	elif region >= 0.37:
		var arm := region < 0.62
		var axis := side * (SH_X if arm else HIP_X)
		var gain := 0.0
		if arm:
			gain = 0.09 * exp(-pow((p.y - SH_Y + 0.04) / 0.065, 2))
			gain += 0.07 * exp(-pow((p.y - 1.28) / 0.08, 2))
			gain += 0.09 * exp(-pow((p.y - 1.055) / 0.07, 2))
			gain -= 0.04 * exp(-pow((p.y - 0.93) / 0.05, 2))
		else:
			gain = 0.06 * exp(-pow((p.y - 0.78) / 0.14, 2))
			gain += 0.05 * exp(-pow((p.y - 0.405) / 0.10, 2))
		p.x += (p.x - axis) * gain
		p.z *= 1.0 + gain
	return p


## Full-face helmet model (CC-BY, see CREDITS.md). When present it replaces the built
## half-shell; HELMET_FIT orients the imported model (glTF +Z forward -> rider -Z forward).
const HELMET_PATH := "res://assets/helmet/helmet.glb"
const HELMET_LEN := 0.34          # front-to-back length of the lid, metres
const HELMET_FIT := Basis(Vector3.UP, PI)
const HELMET_OFFSET := Vector3(0, 0.005, -0.012)   # centre relative to the head centre
const HELMET_SHADER := preload("res://scripts/garage_helmet.gdshader")

## Goggles model (CC-BY, see CREDITS.md): frame, lens and strap. glTF +X forward -> rider -Z.
## The strap is stretched round whichever helmet is on (GOGGLE_STRAP: half width, back z).
const GOGGLES_PATH := "res://assets/goggles/goggles.glb"
const GOGGLE_FIT := Basis(Vector3.UP, PI * 0.5)
const GOGGLE_W := 0.196           # frame width, metres
const GOGGLE_SQUASH := 0.86       # ski goggles are tall: flatten towards an MX frame
const GOGGLE_STRAP := {0: Vector2(0.146, 0.176), 1: Vector2(0.140, 0.162)}
const GOGGLE_BAND_SHADER := preload("res://scripts/goggle_band.gdshader")

## The clothes made in Loam Studio (hoodie, trail pants, MX boots ...)
const Garments := preload("res://scripts/rider_garments.gd")

static var _mesh: ArrayMesh
static var _other_meshes := {}    # other riders' body meshes by outfit shape (for_other_rider)
static var _mats := {}
## Garage choices that change geometry (set by GarageLook before skins are built):
## "top_style" 0 tee / 1 long-sleeve jersey, "helmet" 0 full face / 1 half shell,
## "bottom_style" (GarageLook.BOTTOM_STYLES), "armor" (GarageLook.ARMOR), "hair_style"
## (GarageLook.HAIR_STYLES), "shoe_style" (GarageLook.SHOE_STYLES).
static var style := {"top_style": 0, "helmet": 0, "bottom_style": 0, "armor": 0, "hair_style": 1}
static var _skins: Array[WeakRef] = []
## Settings > Misc > Test dummy: your rider drawn as a plain dummy (no clothes, helmet or gear).
## Only your own rider; other riders keep their looks.
static var dummy := false
## The hidden bunny instead of your rider (rider_bunny.gd, found at career_shrine.gd). Only your own, like the dummy.
static var bunny := false
static var _helmet_mat: ShaderMaterial
static var helmet_center := Vector3.ZERO     # lid frame in the model's mesh space (for the art wrap)
static var helmet_half := Vector3.ONE
static var _part := 0.0      # part id written to UV2.y (0 torso, 1 sleeve, 2 seat, 3 leg, 4 other)

var skeleton: Skeleton3D
var mesh_instance: MeshInstance3D
## Another rider (multiplayer): their own sleeves / helmet type, and materials of its own
## (see for_other_rider). Empty for the player's rider, which follows the Garage.
var own_style := {}
var own_mats := {}           # material key -> this rider's copy ("helmet_fh": full-face paint)
var _last_x := {}            # limb name -> last good bend axis
var _bodies := {}            # ragdoll mode: name -> RigidBody3D
var _half := {}              # ragdoll mode: name -> half segment length


func _init() -> void:
	GarageLook.get_look()     # loads the saved Garage look (sets `style` before the mesh is built)
	skeleton = Skeleton3D.new()
	skeleton.name = "Skeleton"
	add_child(skeleton)
	var skin := Skin.new()
	var rests := rest_poses()
	for i in NAMES.size():
		skeleton.add_bone(NAMES[i])
		skeleton.set_bone_rest(i, rests[i])
		skin.add_named_bind(NAMES[i], rests[i].affine_inverse())
	skeleton.reset_bone_poses()
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Body"
	mesh_instance.mesh = build_mesh()
	mesh_instance.skin = skin
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	skeleton.add_child(mesh_instance)
	mesh_instance.skeleton = NodePath("..")
	if has_helmet_model():
		_attach_helmet(rests[B.HEAD])
	_attach_goggles(rests[B.HEAD])
	_skins.append(weakref(self))
	_as_bunny()


## Helmet choice 2 / 3: a knit beanie (no helmet, no goggles), 3 with a pom-pom.
static func wears_beanie() -> bool:
	return int(style.get("helmet", 0)) in [2, 3]


static func has_body_model() -> bool:
	return ResourceLoader.exists(BODY_PATH)


## One surface of the baked body, skinned with the same weight functions as the built shapes
## (computed once, cached: they don't depend on the Garage look).
## hem: legs under shorts: drawn in from there up, so they stay inside the cloth when the knee bends.
static func _add_body(am: ArrayMesh, surf: int, key: String, off := Callable(), hem := INF, covered_back := false) -> void:
	var slot := surf + (10 if beta_body else 0) + (20 if covered_back else 0)
	var arr: Array = _body_cache.get(slot, [])
	if arr.is_empty():
		var src := load(BODY_PATH) as ArrayMesh
		arr = src.surface_get_arrays(surf)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var bones := PackedInt32Array()
		var ws := PackedFloat32Array()
		for i in pos.size():
			var p := pos[i]
			var r := col[i].r
			if beta_body and key == "skin":
				pos[i] = _contour(p, r)
			if covered_back and r < 0.12 and p.z > 0.0:

				var tuck := smoothstep(0.022, 0.06, absf(p.x)) * (1.0 - smoothstep(1.47, 1.505, p.y))
				pos[i].z *= 1.0 - 0.25 * tuck
			var w: Array
			if r < 0.12:
				w = _w_torso(p)
			elif r < 0.37:
				w = _w_head(p)
			elif r < 0.62:
				w = _w_arm(p, signf(p.x))
			else:
				w = _w_leg(p, signf(p.x))
			bones.append_array(w[0])
			ws.append_array(w[1])
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = ws
		arr[Mesh.ARRAY_VERTEX] = pos
		arr[Mesh.ARRAY_COLOR] = null
		_body_cache[slot] = arr
	if off.is_valid():
		arr = arr.duplicate()
		arr[Mesh.ARRAY_INDEX] = Garments.without(arr, off)
	if hem != INF:
		arr = arr.duplicate()
		var v: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
		for i in v.size():
			var mid := HIP_X * 0.95 * signf(v[i].x)
			var k := lerpf(1.0, 0.5, smoothstep(hem - 0.03, hem + 0.03, v[i].y))
			v[i] = Vector3(mid + (v[i].x - mid) * k, v[i].y, v[i].z * k)
		arr[Mesh.ARRAY_VERTEX] = v
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(am.get_surface_count() - 1, mat(key))


static func has_hands_model() -> bool:
	return ResourceLoader.exists(HANDS_PATH)


## The baked MakeHuman gloves; the cuff above the wrist follows the forearm.
static func _add_hands(am: ArrayMesh) -> void:
	if _hands_cache.is_empty():
		var arr := (load(HANDS_PATH) as ArrayMesh).surface_get_arrays(0)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones := PackedInt32Array()
		var ws := PackedFloat32Array()
		for p in pos:
			var o := 0 if p.x < 0.0 else 3
			var t := smoothstep(WR_Y + 0.05, WR_Y + 0.015, p.y)
			var w := _wt([[B.FA_L + o, 1.0 - t], [B.HAND_L + o, t]])
			bones.append_array(w[0])
			ws.append_array(w[1])
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = ws
		_hands_cache = arr
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _hands_cache)
	am.surface_set_material(am.get_surface_count() - 1, mat("glove"))


## Your own body and what hangs on it out of sight, and the bunny on this skeleton in their place; or back again.
func _as_bunny() -> void:
	var there := get_node_or_null("Bunny")
	if bunny == (there != null):
		return
	mesh_instance.visible = not bunny
	if bunny:
		add_child((load("res://scripts/rider_bunny.gd") as GDScript).new(self))
	else:
		remove_child(there)
		there.queue_free()


static func has_helmet_model() -> bool:
	return not dummy and not bunny and (int(style.get("helmet", 0)) == GarageLook.POC or (int(style.get("helmet", 0)) == 0 and _helmet_loads()))


## The full-face model is there AND actually loads with meshes in it (a playtester got no helmet
## at all: the file existing is not enough; if it fails, riders get the built half shell instead).
static func _helmet_loads() -> bool:
	if _helmet_ok == -1:
		_helmet_ok = 0
		if ResourceLoader.exists(HELMET_PATH):
			var scene := load(HELMET_PATH) as PackedScene
			if scene != null:
				var model := scene.instantiate()
				if model != null:
					if not model.find_children("*", "MeshInstance3D", true, false).is_empty():
						_helmet_ok = 1
					model.free()
		if _helmet_ok == 0:
			push_warning("Full-face helmet model did not load: riders wear the half shell")
	return _helmet_ok == 1

static var _helmet_ok := -1


## Garage changed the geometry (sleeves / helmet): rebuild the shared mesh and refresh
## every live rider (riding, ragdoll, replay).
static func rebuild_all() -> void:
	_mesh = null
	var am := build_mesh()
	var live: Array[WeakRef] = []
	for w in _skins:
		var sk := w.get_ref() as RiderSkin
		if sk == null or not is_instance_valid(sk):
			continue
		live.append(w)
		if not sk.own_style.is_empty():
			continue            # another rider: keeps their own geometry
		sk._clear_sewn()
		sk.mesh_instance.mesh = am
		var old := sk.skeleton.get_node_or_null("Helmet")
		if old:
			sk.skeleton.remove_child(old)
			old.queue_free()
		if has_helmet_model():
			sk._attach_helmet(rest_poses()[B.HEAD])
		var og := sk.skeleton.get_node_or_null("Goggles")
		if og:
			sk.skeleton.remove_child(og)
			og.queue_free()
		sk._attach_goggles(rest_poses()[B.HEAD])
		sk._as_bunny()
	_skins = live


## A rider for someone else (multiplayer): built with their sleeves / helmet type, and with
## copies of every material so their colours don't change anyone else's (GarageLook.apply_rider_to
## paints them). Not rebuilt when the player's own Garage geometry changes.
static func for_other_rider(their_style: Dictionary) -> RiderSkin:
	GarageLook.get_look()                    # loads the player's look first (it sets `style`)
	var keep_style := style
	var keep_mesh := _mesh
	var keep_beta := beta_body
	beta_body = false
	var keep_dummy := dummy
	var keep_bunny := bunny
	dummy = false                             # (the dummy is only ever your own rider)
	bunny = false
	style = GarageLook.geometry_style(their_style)
	# the body mesh is built in GDScript (~0.4 s): one per outfit shape, shared by riders wearing it
	var shape_key := JSON.stringify(style, "", true) + "|%s|%s" % [_fit_val, _fit_extra]
	_mesh = _other_meshes.get(shape_key)
	var sk := RiderSkin.new()
	if not _other_meshes.has(shape_key):
		if _other_meshes.size() >= 8:
			_other_meshes.erase(_other_meshes.keys()[0])
		_other_meshes[shape_key] = _mesh
	sk.own_style = style
	style = keep_style
	_mesh = keep_mesh
	beta_body = keep_beta
	dummy = keep_dummy
	bunny = keep_bunny
	var by_mat := {}
	for key: String in _mats:
		by_mat[_mats[key]] = key
	var mesh := sk.mesh_instance.mesh
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i)
		if m == null:
			continue
		var key: String = by_mat.get(m, "surface%d" % i)
		if not sk.own_mats.has(key):
			sk.own_mats[key] = m.duplicate()
			if key in ["shirt", "pants"]:
				sk.own_mats[key].set_shader_parameter("body_flex", Vector4.ZERO)
				sk.own_mats[key].set_shader_parameter("body_compression", 0.0)
				Graphics.style_material(sk.own_mats[key])     # Real life: the weave
		sk.mesh_instance.set_surface_override_material(i, sk.own_mats[key])
	var helmet := sk.skeleton.get_node_or_null("Helmet")
	if helmet:
		var hm := helmet_material()
		for mi: MeshInstance3D in helmet.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				if mi.get_surface_override_material(i) == hm:
					if not sk.own_mats.has("helmet_fh"):
						sk.own_mats["helmet_fh"] = hm.duplicate()
					mi.set_surface_override_material(i, sk.own_mats["helmet_fh"])
				var slot: String = KORTAL_PARTS.get(str(mi.name), "")
				if slot != "" and mi.get_surface_override_material(i):
					if not sk.own_mats.has(slot):
						sk.own_mats[slot] = mi.get_surface_override_material(i).duplicate()
					mi.set_surface_override_material(i, sk.own_mats[slot])
				mi.layers = 1       # the first-person camera hides only the player's own helmet
	var gog := sk.skeleton.get_node_or_null("Goggles")
	if gog:
		for mi: MeshInstance3D in gog.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var m := mi.get_surface_override_material(i)
				var key: String = by_mat.get(m, "")
				if key == "":
					continue
				if not sk.own_mats.has(key):
					sk.own_mats[key] = m.duplicate()
				mi.set_surface_override_material(i, sk.own_mats[key])
			mi.layers = 1
	return sk


static func has_goggles_model() -> bool:
	return ResourceLoader.exists(GOGGLES_PATH)


## The strap stretched round a helmet: lengthened by sx behind the temples (x0 = its front
## ends, x_back its back, model space) and widened by up to sz, but kept at frame width where
## it meets the frame so the ends stay on it.
static func _bend_strap(src: Mesh, xf: Transform3D, x0: float, x_back: float, sx: float, sz: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	var inv := xf.affine_inverse()
	for si in src.get_surface_count():
		var arr := src.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in v.size():
			var p := xf * v[i]
			var t := clampf((x0 - p.x) / maxf(x0 - x_back, 0.001), 0.0, 1.0)
			p.z *= lerpf(1.0, sz, smoothstep(0.0, 0.3, t))
			p.x = x0 + (p.x - x0) * sx
			v[i] = inv * p
		arr[Mesh.ARRAY_VERTEX] = v
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(si, src.surface_get_material(si))
	return out


## Hang the goggles model on the head bone: frame on the face at eye level, strap stretched
## round the helmet that is on.
const ORA := preload("res://assets/goggles/loam/Loam_Goggles.glb")
const ORA_PARTS := {"Frame":"ora_frame", "Strap_brackets":"ora_frame", "Strap_sliders":"ora_frame",
	"Strap":"ora_strap", "Frame_logo_Loam":"ora_logo", "Strap_logo_Loam":"ora_logo", "Lens":"ora_lens"}

func _attach_goggles(head_rest: Transform3D) -> void:
	if dummy or bunny:
		return
	if wears_beanie() or not int(style.get("goggles_on", 1)):
		return
	if int(style.get("helmet", 0)) == GarageLook.POC:
		# Both GLBs were exported in the same frame, including the fitted band.
		var ora_mount := BoneAttachment3D.new()
		ora_mount.name = "Goggles"
		ora_mount.bone_name = NAMES[B.HEAD]
		skeleton.add_child(ora_mount)
		var pivot := Node3D.new()
		pivot.transform = (skeleton.get_node("Helmet").get_child(0) as Node3D).transform
		ora_mount.add_child(pivot)
		var ora := ORA.instantiate()
		pivot.add_child(ora)
		for part: MeshInstance3D in ora.find_children("*", "MeshInstance3D", true, false):
			part.layers = POV_HIDDEN_LAYER
			var slot: String = ORA_PARTS.get(str(part.name), "")
			if slot != "":
				part.set_surface_override_material(0, mat(slot))
		return
	if not has_goggles_model():
		return
	var scene := load(GOGGLES_PATH) as PackedScene
	if scene == null:
		return
	var model: Node3D = scene.instantiate()
	var frame := AABB()
	var band: MeshInstance3D
	var found := false
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mn := ""
		var m0 := mi.mesh.surface_get_material(0)
		if m0:
			mn = m0.resource_name.to_lower()
		var box := _xf_to(mi, model) * mi.mesh.get_aabb()
		var key := "lens"
		if mn.contains("band"):
			key = "gband"
			band = mi
		elif mn.contains("foam"):
			key = "stripe"
			frame = box if not found else frame.merge(box)
			found = true
		for i in mi.mesh.get_surface_count():
			mi.set_surface_override_material(i, mat(key))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.layers = POV_HIDDEN_LAYER
	if not found:
		model.free()
		return
	var k := GOGGLE_W / maxf(frame.size.z, 0.001)
	var front := Vector3(frame.end.x, frame.get_center().y, 0.0)        # model space
	var hc := Vector3(0, NECK_Y + 0.185, -0.005)
	var at := Vector3(0, hc.y + 0.004, hc.z - 0.096 - 0.034)           # rider space
	var fit_b := GOGGLE_FIT * Basis.from_scale(Vector3(k, k * GOGGLE_SQUASH, k))
	var model_to_rider := Transform3D(fit_b, at - fit_b * front)
	# Reuse the fit on the same head geometry for crashes and replays. A
	# Garage shape change builds a new body mesh, so it gets a fresh fit.
	# Materials stay on each MeshInstance3D for multiplayer colours.
	var body := mesh_instance.mesh
	if band and body.has_meta("fitted_strap"):
		band.mesh = body.get_meta("fitted_strap")
	elif band:
		# stretch the strap (model x back from the temples, z across) round the helmet
		var fit: Vector2 = GOGGLE_STRAP.get(int(style.get("helmet", 0)) if has_helmet_model() else 1, GOGGLE_STRAP[1])
		var bb := _xf_to(band, model) * band.mesh.get_aabb()
		var x0 := bb.end.x
		var want_back := front.x - (fit.y - at.z) / k
		var sx := (want_back - x0) / minf(bb.position.x - x0, -0.001)
		var sz := fit.x / maxf(bb.size.z * 0.5 * k, 0.001)
		band.mesh = _bend_strap(band.mesh, _xf_to(band, model), x0, bb.position.x, sx, sz)
		# then pull it tight onto the helmet (or the head where the helmet doesn't reach)
		band.mesh = _snap_strap(band.mesh, model_to_rider * _xf_to(band, model), head_rest)
		body.set_meta("fitted_strap", band.mesh)
	var holder := Node3D.new()
	holder.transform = head_rest.affine_inverse() * model_to_rider
	holder.add_child(model)
	var att := BoneAttachment3D.new()
	att.name = "Goggles"
	att.bone_name = NAMES[B.HEAD]
	skeleton.add_child(att)
	att.add_child(holder)


## Pulls the goggle strap tight onto whatever it goes round, like the elastic it is: the
## full-face helmet, the half shell, or the head itself where the helmet doesn't reach.
## For a few heights across the strap, rays come in from all round the head and find the
## outside of the helmet / head; a convex hull of those points is where a tight band sits
## (it bridges vents and dips instead of sinking into them). Each strap vertex then moves in or
## out onto that hull, keeping the strap's own thickness. The ends stay where they meet the
## goggle frame. `to_rider` takes the strap mesh into rider space.
func _snap_strap(src: Mesh, to_rider: Transform3D, head_rest: Transform3D) -> Mesh:
	var faces := _strap_surfaces(head_rest)
	if faces.is_empty():
		return src
	var surface := TriangleMesh.new()
	if not surface.create_from_faces(faces):
		return src
	const LAYERS := 3            # height slices across the strap
	const ANGLES := 72           # rays round the head per slice
	const GAP := 0.0025          # strap sits this far off the surface (m)
	const CAST_FROM := 0.3       # rays start this far from the head's axis (m)
	var axis := Vector3(0, NECK_Y + 0.185, -0.005)      # head centre (as in _attach_goggles)
	# where the strap is, in rider space
	var lo := INF
	var hi := -INF
	var z_front := INF
	var z_back := -INF
	var surfaces: Array = []
	for si in src.get_surface_count():
		var arr := src.surface_get_arrays(si)
		var pts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in pts.size():
			var p := to_rider * pts[i]
			pts[i] = p
			lo = minf(lo, p.y)
			hi = maxf(hi, p.y)
			z_front = minf(z_front, p.z)
			z_back = maxf(z_back, p.z)
		surfaces.append([arr, pts])
	var height := maxf(hi - lo, 0.001)
	# the tight outline of the helmet / head at each slice
	var hulls: Array = []
	for layer in LAYERS:
		var y := lo + (layer + 0.5) * height / LAYERS
		var ring := PackedVector2Array()
		for a in ANGLES:
			var ang := TAU * a / ANGLES
			var d := Vector3(sin(ang), 0.0, cos(ang))
			var hit := surface.intersect_ray(Vector3(axis.x, y, axis.z) + d * CAST_FROM, -d)
			if not hit.is_empty():
				var h: Vector3 = hit["position"]
				ring.append(Vector2(h.x - axis.x, h.z - axis.z))
		hulls.append(Geometry2D.convex_hull(ring) if ring.size() >= 3 else PackedVector2Array())
	# the strap's thickness: how far each vertex is out from the strap's inside face
	var inner := {}
	for sv: Array in surfaces:
		for p: Vector3 in sv[1]:
			var key := _strap_cell(p, axis, lo, height, LAYERS, ANGLES)
			var r := Vector2(p.x - axis.x, p.z - axis.z).length()
			inner[key] = minf(inner.get(key, INF), r)
	var inv := to_rider.affine_inverse()
	var out := ArrayMesh.new()
	for si in surfaces.size():
		var arr: Array = surfaces[si][0]
		var pts: PackedVector3Array = surfaces[si][1]
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in pts.size():
			var p := pts[i]
			var layer := clampi(int((p.y - lo) / height * LAYERS), 0, LAYERS - 1)
			var flat := Vector2(p.x - axis.x, p.z - axis.z)
			var r := flat.length()
			var tight := _hull_radius(hulls[layer], flat / maxf(r, 0.0001))
			if tight <= 0.0:
				continue
			var thickness := r - float(inner[_strap_cell(p, axis, lo, height, LAYERS, ANGLES)])
			# full snap from the temples back; the ends blend into the goggle frame
			var w := smoothstep(0.08, 0.3, (p.z - z_front) / maxf(z_back - z_front, 0.001))
			var nr := lerpf(r, tight + GAP + thickness, w)
			var moved := flat / maxf(r, 0.0001) * nr
			verts[i] = inv * Vector3(axis.x + moved.x, p.y, axis.z + moved.y)
		arr[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(si, src.surface_get_material(si))
	return out


## What the goggle strap can rest on, as triangles in rider space: the full-face helmet model
## (if it is on), and from the body mesh the half shell and the head.
func _strap_surfaces(head_rest: Transform3D) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var helmet := skeleton.get_node_or_null("Helmet")
	if helmet and helmet.get_child_count() > 0:
		var holder := helmet.get_child(0) as Node3D
		for mi: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null:
				continue
			var xf := head_rest * holder.transform * _xf_to(mi, holder)
			for f: Vector3 in mi.mesh.get_faces():
				faces.append(xf * f)
	var wanted := [mat("helmet"), mat("hstripe"), mat("skin")]
	var body := mesh_instance.mesh
	for si in body.get_surface_count():
		if not wanted.has(body.surface_get_material(si)):
			continue
		var arr := body.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			faces.append_array(v)
		else:
			for i in idx:
				faces.append(v[i])
	return faces


static func _strap_cell(p: Vector3, axis: Vector3, lo: float, height: float, layers: int, angles: int) -> Vector2i:
	var layer := clampi(int((p.y - lo) / height * layers), 0, layers - 1)
	var ang := fposmod(atan2(p.x - axis.x, p.z - axis.z), TAU)
	return Vector2i(layer, int(ang / TAU * angles) % angles)


## How far out from the centre a convex outline reaches in direction `dir` (0 if it doesn't).
static func _hull_radius(hull: PackedVector2Array, dir: Vector2) -> float:
	var best := 0.0
	for i in hull.size():
		var a := hull[i]
		var e := hull[(i + 1) % hull.size()] - a
		var den := dir.cross(e)
		if absf(den) < 1e-9:
			continue
		var t := a.cross(e) / den
		var u := a.cross(dir) / den
		if t > 0.0 and u >= 0.0 and u <= 1.0:
			best = maxf(best, t)
	return best


## First person: the camera sits inside the rider's head, so the face (nose, eyes, brows),
## hair and half shell would show in front of it. set_pov(true) swaps this rider's body for a
## copy with every head triangle left out (same surfaces and materials, so nothing else
## notices); set_pov(false) puts the whole body back. Cheap to call every frame.
var _mx_pov := false

func set_pov(on: bool, arms_only := false) -> void:
	_mx_pov = on and arms_only
	if bunny and own_style.is_empty():          # (its head is left out by its layer, like a helmet)
		return
	var m := _stock_body if _stock_body != null else mesh_instance.mesh
	if m == null:
		return
	var full: Mesh = m
	if m.has_meta("full"):
		full = (m.get_meta("full") as WeakRef).get_ref()
		if full == null:
			return
	var want: Mesh = _headless(full, arms_only) if on else full
	if m != want:
		_clear_sewn()
		mesh_instance.mesh = want


## The MX lens sits farther back. Keep only the arms there so the neck
## and torso cannot pass in front of the lens under compression.
static func _headless(full: Mesh, arms_only := false) -> Mesh:
	var key := "pov_arms" if arms_only else "headless"
	if full.has_meta(key):
		return full.get_meta(key)
	var out := ArrayMesh.new()
	for si in full.get_surface_count():
		var arr := full.surface_get_arrays(si)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES] if arr[Mesh.ARRAY_BONES] != null else PackedInt32Array()
		var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS] if arr[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
		var per := wts.size() / maxi(verts.size(), 1)          # 4 or 8 weights a vertex
		var hidden_vertex := PackedByteArray()
		hidden_vertex.resize(verts.size())
		for v in verts.size():
			var w := 0.0
			for k in per:
				var bone := bones[v * per + k]
				var upper := bone == B.UA_L or bone == B.UA_R
				var hide := (upper or bone < B.UA_L or bone > B.HAND_R) if arms_only else bone == B.HEAD
				if arms_only and upper:
					bones[v * per + k] = bone + 1  # elbow seam follows the forearm
				if hide:
					w += wts[v * per + k]
			hidden_vertex[v] = 1 if w >= 0.5 else 0
			# Extend the cropped edge beyond the lens, leaving the wrist intact.
			if arms_only and w < 0.5:
				verts[v].y += maxf(verts[v].y - WR_Y - 0.10, 0.0) * 1.6
		if arms_only and per > 0:
			arr[Mesh.ARRAY_VERTEX] = verts
			arr[Mesh.ARRAY_BONES] = bones
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(verts.size()))
		var keep := PackedInt32Array()
		for t in range(0, idx.size() - 2, 3):
			var hidden := hidden_vertex[idx[t]] + hidden_vertex[idx[t + 1]] + hidden_vertex[idx[t + 2]]
			if hidden >= (1 if arms_only else 3):
				continue
			keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
		if keep.is_empty():
			keep = PackedInt32Array([0, 0, 0])        # all head (hair, eyes): keep the surface, draw nothing
		arr[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {},
			full.surface_get_format(si) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		out.surface_set_material(si, full.surface_get_material(si))
	out.set_meta("full", weakref(full))
	full.set_meta(key, out)
	return out


## Hang the helmet model on the head bone, scaled and centred on the head.
const KORTAL := preload("res://assets/helmet/loam/Loam_Helmet.glb")
const KORTAL_PARTS := {
	"Shell_white":"poc_shell", "Visor":"poc_visor", "Logo_Loam_visor_raised":"poc_visor",
	"Shell_rear_panel":"poc_panel", "Logo_Loam_rear_raised":"poc_panel",
	"Decal_Loam_left":"poc_logo", "Decal_Loam_right":"poc_logo", "Straps":"poc_strap",
	"Logo_Loam_dial":"poc_logo"
}

func _attach_helmet(head_rest: Transform3D) -> void:
	if int(style.get("helmet", 0)) == GarageLook.POC:
		var mount := BoneAttachment3D.new()
		mount.name = "Helmet"
		mount.bone_name = NAMES[B.HEAD]
		skeleton.add_child(mount)
		var pivot := Node3D.new()
		# Loam GLB faces +Z. Keep the supplied shell, straps and decals together.
		var fit := Basis(Vector3.RIGHT, -0.064) * Basis(Vector3.UP, PI).scaled(Vector3.ONE * 1.06)
		pivot.transform = head_rest.affine_inverse() * Transform3D(fit, Vector3(0, NECK_Y + 0.193, 0.008))
		mount.add_child(pivot)
		var kortal := KORTAL.instantiate()
		pivot.add_child(kortal)
		for part: MeshInstance3D in kortal.find_children("*", "MeshInstance3D", true, false):
			part.layers = POV_HIDDEN_LAYER
			var slot: String = KORTAL_PARTS.get(str(part.name), "")
			if slot != "":
				part.set_surface_override_material(0, mat(slot))
		return
	var scene := load(HELMET_PATH) as PackedScene
	if scene == null:
		return
	var model: Node3D = scene.instantiate()
	var box := _model_aabb(model, Transform3D(HELMET_FIT, Vector3.ZERO))
	var size := box.size
	var k := HELMET_LEN / maxf(size.z, 0.001)
	var centre := Vector3(0, NECK_Y + 0.19, 0.008) + HELMET_OFFSET
	var holder := Node3D.new()
	holder.transform = head_rest.affine_inverse() * Transform3D(HELMET_FIT.scaled(Vector3.ONE * k),
		centre - box.get_center() * k)
	holder.add_child(model)
	var hm := helmet_material()
	var shell_xf := _helmet_shell_xf(model)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		(mi as MeshInstance3D).layers = POV_HIDDEN_LAYER
		# the outer shell and visor share one mesh frame: they take the Garage paint
		if not mi.name.contains("cushion") and _xf_to(mi, model).is_equal_approx(shell_xf):
			for i in (mi as MeshInstance3D).mesh.get_surface_count():
				(mi as MeshInstance3D).set_surface_override_material(i, hm)
	var att := BoneAttachment3D.new()
	att.name = "Helmet"
	att.bone_name = NAMES[B.HEAD]
	skeleton.add_child(att)
	att.add_child(holder)


## The shared full-face paint material (every rider's helmet uses it, so Garage edits show
## everywhere). Also measures the lid for the artwork wrap.
static func helmet_material() -> ShaderMaterial:
	if _helmet_mat:
		return _helmet_mat
	_helmet_mat = ShaderMaterial.new()
	_helmet_mat.shader = HELMET_SHADER
	var scene := load(HELMET_PATH) as PackedScene if ResourceLoader.exists(HELMET_PATH) else null
	if scene == null:
		return _helmet_mat
	var model: Node3D = scene.instantiate()
	for mi in model.find_children("helmet_low*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		var box := m.get_aabb()
		helmet_center = box.get_center()
		helmet_half = box.size * 0.5
		var base := m.surface_get_material(0) as StandardMaterial3D
		if base:
			_helmet_mat.set_shader_parameter("albedo_tex", base.albedo_texture)
			_helmet_mat.set_shader_parameter("albedo_color", base.albedo_color)
			_helmet_mat.set_shader_parameter("has_mr", base.roughness_texture != null)
			_helmet_mat.set_shader_parameter("mr_tex", base.roughness_texture)
			_helmet_mat.set_shader_parameter("metallic_value", base.metallic)
			_helmet_mat.set_shader_parameter("roughness_value", base.roughness)
			_helmet_mat.set_shader_parameter("has_normal", base.normal_enabled and base.normal_texture != null)
			_helmet_mat.set_shader_parameter("normal_tex", base.normal_texture)
			_helmet_mat.set_shader_parameter("normal_depth", base.normal_scale)
		break
	_helmet_mat.set_shader_parameter("art_center", helmet_center)
	_helmet_mat.set_shader_parameter("art_half", helmet_half)
	model.free()
	return _helmet_mat


## Where the artwork lands on the lid for a point in the shell's mesh space (matches
## garage_helmet.gdshader): x round the head, y from the crown down; y > 1 = below the wrap.
static func helmet_art_uv(p: Vector3) -> Vector2:
	var q := (p - helmet_center) / helmet_half
	var u := 0.5 + atan2(q.x, q.z) / TAU
	var v := acos(clampf(q.y / maxf(q.length(), 1e-4), -1.0, 1.0)) / (0.8 * PI)
	return Vector2(u, v)


static func _helmet_shell_xf(model: Node) -> Transform3D:
	for mi in model.find_children("helmet_low*", "MeshInstance3D", true, false):
		return _xf_to(mi, model)
	return Transform3D()


static func _xf_to(n: Node, root: Node) -> Transform3D:
	var t := Transform3D()
	while n != root and n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


static func _model_aabb(n: Node, xf: Transform3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array = [[n, xf]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var t: Transform3D = item[1]
		if node is Node3D:
			t = t * (node as Node3D).transform
		if node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var b := t * (node as MeshInstance3D).mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
		for c in node.get_children():
			stack.append([c, t])
	return box


static func rest_poses() -> Array[Transform3D]:
	var r: Array[Transform3D] = []
	r.resize(NAMES.size())
	r[B.SPINE] = Transform3D(Basis(), Vector3(0, PEL_Y, 0))
	r[B.HEAD] = Transform3D(Basis(), Vector3(0, NECK_Y, 0))
	r[B.PELVIS] = Transform3D(Basis(), Vector3(0, PEL_Y, 0))
	r[B.CHEST] = Transform3D(Basis(), Vector3(0, CHEST_Y, 0))
	for s: float in [-1.0, 1.0]:
		var o := 0 if s < 0.0 else 3
		r[B.UA_L + o] = Transform3D(ARM_REST, Vector3(SH_X * s, SH_Y, 0))
		r[B.FA_L + o] = Transform3D(ARM_REST, Vector3(SH_X * s, ELB_Y, 0))
		r[B.HAND_L + o] = Transform3D(ARM_REST, Vector3(SH_X * s, WR_Y, 0))
		r[B.TH_L + o] = Transform3D(LEG_REST, Vector3(HIP_X * s, PEL_Y, 0))
		r[B.SH_L + o] = Transform3D(LEG_REST, Vector3(HIP_X * s, KNEE_Y, 0))
		r[B.FOOT_L + o] = Transform3D(Basis(), Vector3(HIP_X * s, ANK_Y, 0))
	return r


# ------------------------------------------------------------------ posing

## Pose from the Rider's segments (rider-local space; feet stay level with the bike).
## Head yaw relative to the chest, degrees (body pose look param; + = turn left).
var head_turn := 0.0
# your own tweaks (Rider.take_tweaks), rad
var head_add := Vector3.ZERO
var back_curve := 0.0
var heels := Vector2.ZERO
var toes_out := Vector2.ZERO
## Where the head looks (skin-local direction; ZERO = as posed) and world up (skin-local).
var gaze := Vector3.ZERO
var gaze_up := Vector3.UP
const HEAD_ABOVE_GAZE := 7.0      # deg: the head points a little above where the eyes look
const HEAD_TURN_RATE := 420.0     # deg/s: fastest the head turns on the neck (nothing snaps it round)
var _head_rel := Quaternion()     # head relative to the spine, as last drawn
var _head_us := -1                # when it was (usec), -1 = not yet
var _head_side := 0.0             # side the head is turned to (-1 / 1), kept while looking behind
var head_settling := false        # still turning toward where it wants to be (needs more frames)


var _toes := [0.0, 0.0]         # l, r: 0 = flat on the pedal, 1 = off it, toes pointed along the shin
var _grips := {}                # "l" / "r" -> [grip, point along the bar] while riding (rider.gd)


func pose_rider(seg: Dictionary) -> void:
	var ends := func(n: String) -> Array: return [seg[n][0], seg[n][1]]
	_grips = {}
	for sn: String in ["l", "r"]:
		if seg.has("grip_" + sn):
			_grips[sn] = seg["grip_" + sn]
	_toes = [float(seg["toes_l"][2]) if seg.has("toes_l") else 0.0, float(seg["toes_r"][2]) if seg.has("toes_r") else 0.0]
	_pose(ends, true)
	_grips = {}
	_toes = [0.0, 0.0]


## Ragdoll mode: follow the rigid bodies (each placed at its segment midpoint, +Y along it).
func follow_bodies(bodies: Dictionary, seg: Dictionary) -> void:
	_bodies = bodies
	for n: String in bodies:
		var s: Array = seg[n]
		_half[n] = (s[0] as Vector3).distance_to(s[1]) * 0.5
	call_deferred("_process", 0.0)


func _process(dt: float) -> void:
	if _bodies.is_empty():
		_cloth(dt)
		return
	var inv := global_transform.affine_inverse()
	var ends := func(n: String) -> Array:
		var rb: RigidBody3D = _bodies[n]
		if not is_instance_valid(rb):
			return [Vector3.ZERO, Vector3.UP]
		var t := inv * rb.global_transform
		var h: float = _half[n]
		return [t * Vector3(0, -h, 0), t * Vector3(0, h, 0)]
	_pose(ends, false)
	_cloth(dt)


# ---------------------------------------------------------------- moving cloth

const CLOTH_K := 140.0       # spring of the loose cloth (1.9 Hz swing)
const CLOTH_C := 8.0         # its damping (a couple of wobbles after a bump)
const CLOTH_MAX := 0.07      # metres the hem can swing out
const ShirtCloth = preload("res://scripts/shirt_cloth.gd")
var _shirt: ShirtCloth
const PanelFabric = preload("res://scripts/panel_fabric.gd")
var _panels: PanelFabric
const SewnPattern = preload("res://scripts/sewn_pattern.gd")
const SewnCloth = preload("res://scripts/sewn_cloth.gd")
var _sewn: SewnCloth
var _sewn_node: MeshInstance3D
var _sewn_key := ""
var _sewn_hidden: ShaderMaterial
var _sewn_overrides := {}
var _stock_body: Mesh

# Cache a body without any baked hoodie triangles. Keep the shared original
# intact for Standard, remote riders, the studio and first-person switching.
func _remove_stock_hoodie(source: Material) -> void:
	_stock_body = mesh_instance.mesh
	if not _stock_body.has_meta("without_hoodie"):
		var body := ArrayMesh.new()
		for i in _stock_body.get_surface_count():
			var material := _stock_body.surface_get_material(i)
			if material == source:
				continue
			body.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _stock_body.surface_get_arrays(i))
			body.surface_set_material(body.get_surface_count() - 1, material)
		_stock_body.set_meta("without_hoodie", body)
	mesh_instance.mesh = _stock_body.get_meta("without_hoodie")

var _sewn_skin: ImageTexture
## Studio controls its own cloth on an independent preview rider.
var external_cloth := false
## Settings > Graphics "Cloth Lab shirts": your top is the sewn cloth (SewnCloth, with your own cut
## and PNG). It's solved in script, 9-18 ms a frame on a laptop, so it's off unless you ask for it:
## the shirt then has its ordinary cut and the light ShirtCloth. The Cloth Lab itself always sews.
static var cloth_lab := false

func _clear_sewn() -> void:
	if _stock_body != null:
		mesh_instance.mesh = _stock_body
		_stock_body = null
	if is_instance_valid(_sewn_node):
		_sewn_node.hide()
		_sewn_node.queue_free()
	_sewn_node = null
	_sewn = null
	_sewn_key = ""
	_sewn_skin = null
	if mesh_instance and mesh_instance.mesh:
		for i: int in _sewn_overrides:
			if i < mesh_instance.mesh.get_surface_count() and mesh_instance.get_surface_override_material(i) == _sewn_hidden:
				mesh_instance.set_surface_override_material(i, _sewn_overrides[i])
	_sewn_overrides.clear()

func _update_sewn(dt: float, wind: Vector3, gravity: Vector3, inertia: Vector3) -> bool:
	var top := int(style.get("top_style", 0))
	var fit := int(style.get("top_fit", FIT_DEFAULT))
	var camera := get_viewport().get_camera_3d()
	var nearby := not camera or camera.global_position.distance_squared_to(mesh_instance.global_position) < 400.0
	# Off unless the player turns Cloth Lab shirts on (it costs frames). Everyone else's outfits, the
	# dummy, bunny and armoured tops always keep the inexpensive path.
	var model := int(style.get("hoodie_model", 0)) if top == 3 else 0
	# Don't replace the local rider's chosen hoodie with the stock mesh on camera cuts.
	if not cloth_lab or top == GarageLook.NO_SHIRT or external_cloth or not own_style.is_empty() or dummy or bunny or (top == 3 and model != GarageLook.HOODIE_LAB) or int(style.get("armor", 0)) in [1, 3] or (not nearby and top != 3):
		_clear_sewn()
		return false
	var key := "%s/%s/%s/%s" % [top, fit, model, SewnPattern.revision]
	if _sewn == null or _sewn_key != key:
		_clear_sewn()
		var source := mat("shirt") as ShaderMaterial
		var cut := SewnPattern.saved(top)
		var template := SewnPattern.new(top, cut, fit)
		var skin_image := SewnPattern.load_skin(top)
		var fabric_mat: ShaderMaterial = source
		if top == 3:
			fabric_mat = source.duplicate()
			fabric_mat.set_shader_parameter("top_long", true)
			fabric_mat.set_shader_parameter("black_trim", skin_image != null and cut.get("black_trim", false))
		if skin_image:
			skin_image.generate_mipmaps()
			_sewn_skin = ImageTexture.create_from_image(skin_image)
			if fabric_mat == source: fabric_mat = source.duplicate()
			fabric_mat.set_shader_parameter("has_sewn_skin", true)
			fabric_mat.set_shader_parameter("sewn_skin", _sewn_skin)
		_sewn = SewnCloth.new(template, fabric_mat)
		_sewn_key = key
		_sewn_node = MeshInstance3D.new()
		_sewn_node.name = "SewnFabric"
		_sewn_node.layers = mesh_instance.layers
		mesh_instance.add_child(_sewn_node)
		if top == 3:
			_remove_stock_hoodie(source)
		if _sewn_hidden == null:
			_sewn_hidden = ShaderMaterial.new()
			var shader := Shader.new()
			shader.code = "shader_type spatial; void fragment() { discard; }"
			_sewn_hidden.shader = shader
		for i in mesh_instance.mesh.get_surface_count():
			if mesh_instance.mesh.surface_get_material(i) == source:
				_sewn_overrides[i] = mesh_instance.get_surface_override_material(i)
				mesh_instance.set_surface_override_material(i, _sewn_hidden)
	if _sewn.advance(dt, skeleton, wind, gravity, inertia):
		_sewn_node.mesh = _sewn.update_mesh()
	return true

var _hem_lift := 0.0
var _cl_pos := Vector3.INF
var _cl_vel := Vector3.ZERO
var _cl_lag := Vector3.ZERO
var _cl_lag_v := Vector3.ZERO
var _cl_wind := Vector3.ZERO


## Shirt and trousers: airflow from how fast this rider moves and a spring-damper lag from how
## it accelerates (cloth lifts in the air, swings on landings and bumps, trails into the wind).
func _cloth(dt: float) -> void:
	if dt <= 0.0 or not is_visible_in_tree() or mesh_instance == null or external_cloth:
		return
	var pos := mesh_instance.global_position
	if not _bodies.is_empty() and _bodies.has("torso") and is_instance_valid(_bodies["torso"]):
		pos = (_bodies["torso"] as RigidBody3D).global_position          # crashed: the body flies
	if _cl_pos == Vector3.INF or pos.distance_to(_cl_pos) > 4.0:
		_cl_pos = pos                       # first frame or a reset / teleport: start at rest
		_cl_vel = Vector3.ZERO
		_cl_lag = Vector3.ZERO
		_cl_lag_v = Vector3.ZERO
		_cl_wind = Vector3.ZERO
		_hem_lift = 0.0
		_panels = null
		_shirt = null
		_clear_sewn()
		var shirt := own_mats.get("shirt", _mats.get("shirt")) as ShaderMaterial
		if shirt:
			shirt.set_shader_parameter("simulated", false)
			shirt.set_shader_parameter("cloth_lag", Vector3.ZERO)
			shirt.set_shader_parameter("cloth_wind", Vector3.ZERO)
			shirt.set_shader_parameter("hem_motion", Vector3.ZERO)
		if int(style.get("top_style", 0)) == 3:
			_update_sewn(dt, Vector3.ZERO, mesh_instance.global_basis.inverse() * Vector3.DOWN * 9.81, Vector3.ZERO)
		return
	# frame-to-frame positions jitter (physics ticks don't line up with frames): smooth the
	# velocity before taking its change, or every frame reads as a jolt
	var raw := (pos - _cl_pos) / dt
	var vel := _cl_vel.lerp(raw, 1.0 - exp(-dt * 14.0))
	var acc := ((vel - _cl_vel) / dt).limit_length(40.0)
	_cl_pos = pos
	_cl_vel = vel
	var h := minf(dt, 1.0 / 30.0)
	_cl_lag_v += (-CLOTH_K * _cl_lag - CLOTH_C * _cl_lag_v - acc) * h
	_cl_lag += _cl_lag_v * h
	if _cl_lag.length() > CLOTH_MAX:
		_cl_lag = _cl_lag.limit_length(CLOTH_MAX)
		_cl_lag_v *= 0.5
	_cl_wind = _cl_wind.lerp(-vel, 1.0 - exp(-dt * 8.0))
	var to_mesh := mesh_instance.global_basis.inverse()
	# Air catches the rear edge. Let it settle more slowly than it rises.
	var back := skeleton.get_bone_pose(B.SPINE).basis
	var air := to_mesh * _cl_wind
	var gust := maxf(0.0, -back.y.dot(to_mesh * acc))
	var lift := smoothstep(5.5, 15.0, maxf(air.z, 0.0) + 0.22 * gust)
	_hem_lift = lerpf(_hem_lift, lift, 1.0 - exp(-dt * (7.0 if lift > _hem_lift else 3.8)))
	var using_sewn := _update_sewn(dt, to_mesh * _cl_wind, to_mesh * Vector3.DOWN * 9.81, to_mesh * -acc)
	var outfit := style if own_style.is_empty() else own_style
	var long_top := int(outfit.get("top_style", 0)) in [1, 3]
	var view := get_viewport().get_camera_3d()
	var nearby := not view or view.global_position.distance_squared_to(pos) < 225.0
	var live := nearby and not Graphics.laptop and not dummy and not bunny and own_style.is_empty()
	if live and _panels == null:
		_panels = PanelFabric.new()
	if not live:
		_panels = null
	var changed := live and _panels.advance(dt, skeleton, to_mesh * _cl_wind, to_mesh * -acc, long_top)
	for key: String in ["shirt", "pants"]:
		if key == "shirt" and int(outfit.get("top_style", 0)) == GarageLook.NO_SHIRT:
			_shirt = null
			continue
		var m := own_mats.get(key, _mats.get(key)) as ShaderMaterial
		if m:
			m.set_shader_parameter("cloth_wind", to_mesh * _cl_wind)
			m.set_shader_parameter("cloth_lag", to_mesh * _cl_lag)
			var surface := _sewn.material as ShaderMaterial if key == "shirt" and using_sewn else m
			if beta_body and own_style.is_empty():
				surface.set_shader_parameter("body_flex", _flex)
				surface.set_shader_parameter("body_compression", _compression)
			var waves := live and (key == "pants" or long_top)
			surface.set_shader_parameter("panel_live", waves)
			if waves and changed:
				surface.set_shader_parameter("panel_wave", _panels.wave)
			if key != "shirt":
				continue
			surface.set_shader_parameter("hem_motion", (back.y + back.z * 0.18) * _hem_lift)
			if using_sewn:
				m.set_shader_parameter("simulated", false)
				_shirt = null
				continue
			# Distant riders use the cheap wind path. Keep springs per rider.
			var camera := get_viewport().get_camera_3d()
			if Graphics.laptop or (camera and camera.global_position.distance_squared_to(pos) > 144.0):
				m.set_shader_parameter("simulated", false)
				_shirt = null
				continue
			var long_arm := int(outfit.get("top_style", 0)) in [1, 3]
			if _shirt == null or _shirt.long_arm != long_arm:
				_shirt = ShirtCloth.new(long_arm)
			_shirt.advance(dt, skeleton, to_mesh * _cl_wind, to_mesh * Vector3.DOWN * 9.81, to_mesh * -acc)
			m.set_shader_parameter("drape", _shirt.offset)
			m.set_shader_parameter("drape_fit", clampf(float(outfit.get("top_fit", FIT_DEFAULT)) / 100.0, 0.0, 1.0))
			m.set_shader_parameter("simulated", true)


func _pose(ends: Callable, level_feet: bool) -> void:
	var tor: Array = ends.call("torso")
	var pel: Vector3 = tor[0]
	var neck: Vector3 = tor[1]
	var sl: Vector3 = (ends.call("ua_l") as Array)[0]
	var sr: Vector3 = (ends.call("ua_r") as Array)[0]
	var y := (neck - pel).normalized()
	var x := sr - sl
	x = (x - y * x.dot(y)).normalized()
	if x.length_squared() < 0.5:
		x = Vector3.RIGHT
	var spine := Basis(x, y, x.cross(y))
	# pelvis tilts only part of the way with the torso (it sits between the spine and the
	# thighs); the abdomen bends between pelvis and chest, so the back curves like a person's
	var tl: Array = ends.call("th_l")
	var tr: Array = ends.call("th_r")
	var thigh: Vector3 = ((tl[1] as Vector3) - (tl[0] as Vector3)) + ((tr[1] as Vector3) - (tr[0] as Vector3))
	var pel_y := y
	if thigh.length_squared() > 1e-4:
		pel_y = (y * 0.65 - thigh.normalized() * 0.35).normalized()
	var pel_x := (x - pel_y * x.dot(pel_y)).normalized()
	var pelvis := Basis(pel_x, pel_y, pel_x.cross(pel_y))
	var chest := spine * Basis(Vector3.RIGHT, -BACK_ROUND - back_curve)   # rounding of the upper back (shoulders hunched)
	var active := beta_body and level_feet and own_style.is_empty() and not dummy and not bunny
	_flex = Vector4.ZERO
	_compression = 0.0
	if active:
		# Drive the rib cage from reach and the pelvis from pedal stagger.
		# Use the rendered pose only, so replays don't depend on frame rate.
		for side in ["l", "r"]:
			var n := 0 if side == "l" else 1
			for pair in [["ua_", "fa_"], ["th_", "sh_"]]:
				var upper: Array = ends.call(pair[0] + side)
				var lower: Array = ends.call(pair[1] + side)
				var u: Vector3 = upper[1] - upper[0]
				var v: Vector3 = lower[1] - lower[0]
				_flex[n] = smoothstep(0.18, 2.15, u.angle_to(v))
				n += 2
		_compression = 0.2 * (_flex.x + _flex.y) + 0.3 * (_flex.z + _flex.w)
		var stagger := clampf(spine.z.dot(tr[1] - tl[1]) / 0.42, -1.0, 1.0)
		var reach := _flex.x - _flex.y
		pelvis *= Basis(Vector3.UP, -0.095 * stagger) * Basis(Vector3.BACK, 0.055 * (_flex.z - _flex.w))
		chest *= Basis(Vector3.UP, 0.105 * reach + 0.035 * stagger) * Basis(Vector3.RIGHT, 0.022 - 0.12 * _compression)
	# Preserve limb lengths and add volume across the chest, seat and quads.
	# Scale in each bone's transverse plane, including the clothing it carries.
	if own_style.is_empty():
		skeleton.set_bone_pose_scale(B.CHEST, Vector3(1.038, 1, 1.045) if active else Vector3.ONE)
		skeleton.set_bone_pose_scale(B.PELVIS, Vector3(1.028, 1, 1.05) if active else Vector3.ONE)
		for offset in [0, 3]:
			var load := _flex.z if offset == 0 else _flex.w
			skeleton.set_bone_pose_scale(B.TH_L + offset, Vector3(1.025, 1, 1.035 + load * 0.04) if active else Vector3.ONE)
	_set_bone(B.PELVIS, pelvis, pel)
	_set_bone(B.SPINE, pelvis.slerp(chest, 0.55 - 0.10 * _compression), pel)
	_set_bone(B.CHEST, chest, neck - chest * Vector3(0, NECK_Y - CHEST_Y, 0))
	var head_b := spine * Basis(Vector3.UP, deg_to_rad(head_turn)) * Basis(Vector3.RIGHT, deg_to_rad(HEAD_TILT))
	if gaze != Vector3.ZERO and absf(gaze.normalized().dot(gaze_up.normalized())) < 0.97:
		# aim the head at the gaze, kept mostly level with the world (a rider's eyes stay level
		# through a berm while the body leans), within what a neck can do from this pose
		var up := gaze_up.normalized().lerp(head_b.y.normalized(), 0.3).normalized()
		var want := Basis.looking_at(gaze.normalized(), up) * Basis(Vector3.RIGHT, deg_to_rad(HEAD_ABOVE_GAZE))
		var e := (head_b.inverse() * want).get_euler(EULER_ORDER_YXZ)
		# looking behind (360s, big whips) the yaw wraps from +180 to -180: clamped, the head
		# flipped from one shoulder to the other in a frame. Stay on the shoulder it's on.
		if absf(e.y) > deg_to_rad(110.0) and _head_side != 0.0:
			e.y = _head_side * absf(e.y)
		elif absf(e.y) > deg_to_rad(20.0):
			_head_side = signf(e.y)
		e = Vector3(clampf(e.x, deg_to_rad(-40.0), deg_to_rad(35.0)),
			clampf(e.y, deg_to_rad(-70.0), deg_to_rad(70.0)), clampf(e.z, deg_to_rad(-30.0), deg_to_rad(30.0)))
		head_b = head_b * Basis.from_euler(e, EULER_ORDER_YXZ)
	if head_add != Vector3.ZERO:
		head_b = head_b * Basis.from_euler(head_add, EULER_ORDER_YXZ)
	if _bodies.is_empty():
		# riding (not the ragdoll): the head turns at a neck's pace toward its aim, so a jump in
		# the aim (look target switching, aim fading near straight down) never snaps it round
		var target_rel := (spine.orthonormalized().inverse() * head_b.orthonormalized()).get_rotation_quaternion()
		var now := Time.get_ticks_usec()
		# (the rider is only re-posed when something changes: a long gap is a quiet spell, not a
		# reason to snap, so the step is capped at a normal frame's)
		var dt := minf((now - _head_us) / 1000000.0, 1.0 / 30.0) if _head_us >= 0 else INF
		_head_us = now
		head_settling = false
		if dt == INF:
			_head_rel = target_rel                    # first pose: just put it there
		else:
			var ang := _head_rel.angle_to(target_rel)
			var step := deg_to_rad(HEAD_TURN_RATE) * dt
			if ang > step and ang > 0.0001:
				_head_rel = _head_rel.slerp(target_rel, step / ang)
				head_settling = true
			else:
				_head_rel = target_rel
		head_b = spine.orthonormalized() * Basis(_head_rel)
	var neck_top := neck + (chest * Basis(Vector3.RIGHT, deg_to_rad(NECK_LIFT))) * Vector3(0, NECK_TOP, 0)
	_set_bone(B.HEAD, head_b, neck_top - head_b * Vector3(0, NECK_TOP, 0))
	for s in ["l", "r"]:
		var o := 0 if s == "l" else 3
		var ua: Array = ends.call("ua_" + s)
		var fa: Array = ends.call("fa_" + s)
		if _mx_pov and level_feet and _grips.has(s):
			var side := 1.0 if o else -1.0
			var wrist: Vector3 = fa[1]
			var root: Vector3 = ua[0]
			root.z = maxf(root.z, wrist.z + 0.45)
			root.y = minf(root.y, wrist.y + 0.16)
			var reach := (root - wrist).limit_length(0.60)
			root = wrist + reach
			var elbow := U.ik(root, wrist, Rider.L_UA, Rider.L_FA, Vector3(side, -0.85, 0.6))[0] as Vector3
			ua = [root, elbow]
			fa = [elbow, wrist]
		var arm_x := _bend_axis("arm_" + s, ua[0], ua[1], fa[1], spine.x)
		var shoulder: Vector3 = ua[0]
		if active:
			shoulder += (chest.x - spine.x) * (SH_X if o else -SH_X)
			shoulder += spine.y * (0.013 * _compression)
		_set_bone(B.UA_L + o, _limb_basis(ua[1] - shoulder, arm_x), shoulder)
		var fb := _limb_basis(fa[1] - fa[0], arm_x)
		_set_bone(B.FA_L + o, fb, fa[0])
		var grip: Array = _grips.get(s, [])
		if grip.is_empty():
			_set_bone(B.HAND_L + o, fb, fa[1])          # ragdoll: the hand just follows the forearm
		else:
			# on the bars: aim the hand bone at the grip (its +Y runs wrist -> grip, its X along the
			# bar), so the glove's fingers sit on the bar in every pose
			var to_grip: Vector3 = (grip[0] as Vector3) - fa[1]
			var hy := to_grip.normalized() if to_grip.length() > 0.01 else fb.y
			var bar: Vector3 = ((grip[1] as Vector3) - (grip[0] as Vector3)).normalized()
			var hx := (bar - hy * bar.dot(hy)).normalized()
			var hb := Basis(hx, hy, hx.cross(hy))
			var off := clampf(float(grip[2]), 0.0, 1.0)
			_set_bone(B.HAND_L + o, hb if off <= 0.0 else hb.orthonormalized().slerp(fb.orthonormalized(), off), fa[1])
		var th: Array = ends.call("th_" + s)
		var sh: Array = ends.call("sh_" + s)
		var leg_x := _bend_axis("leg_" + s, th[0], th[1], sh[1], -spine.x)
		var hip: Vector3 = th[0]
		if active:
			hip += (pelvis.x - pel_x) * (HIP_X if o else -HIP_X)
		_set_bone(B.TH_L + o, _limb_basis(th[1] - hip, leg_x), hip)
		var sb := _limb_basis(sh[1] - sh[0], leg_x)
		_set_bone(B.SH_L + o, sb, sh[0])
		# feet: level with the bike while riding; rigid with the shin (90 deg ankle) when ragdolled
		var foot_b := Basis() if level_feet else sb * LEG_REST.inverse()
		var toes: float = _toes[0 if s == "l" else 1]
		if level_feet and toes > 0.0:
			foot_b = Basis().slerp((sb * LEG_REST.inverse()).orthonormalized() * Basis(Vector3.RIGHT, deg_to_rad(-48.0)), toes)
		if level_feet:
			var heel: float = heels.x if s == "l" else heels.y
			var out: float = toes_out.x if s == "l" else -toes_out.y
			if heel != 0.0 or out != 0.0:
				foot_b = foot_b * Basis(Vector3.UP, out) * Basis(Vector3.RIGHT, heel)
		_set_bone(B.FOOT_L + o, foot_b, sh[1])


## Axis the joint bends about (normal of the limb plane), kept stable when the limb is straight.
func _bend_axis(key: String, a: Vector3, j: Vector3, b: Vector3, fallback: Vector3) -> Vector3:
	var n := (j - a).cross(b - j)
	if n.length_squared() > 1e-5:
		n = n.normalized()
		_last_x[key] = n
		return n
	return _last_x.get(key, fallback)


static func _limb_basis(dir: Vector3, x_hint: Vector3) -> Basis:
	var y := dir.normalized()
	var x := (x_hint - y * x_hint.dot(y))
	if x.length_squared() < 1e-6:
		x = y.cross(Vector3.BACK)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


func _set_bone(i: int, b: Basis, o: Vector3) -> void:
	skeleton.set_bone_pose_position(i, o)
	skeleton.set_bone_pose_rotation(i, b.orthonormalized().get_rotation_quaternion())


# ------------------------------------------------------------------ materials

static func mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	if key.begins_with("poc_"):
		var helmet := KORTAL.instantiate()
		for part: MeshInstance3D in helmet.find_children("*", "MeshInstance3D", true, false):
			var slot: String = KORTAL_PARTS.get(str(part.name), "")
			if slot == "" or _mats.has(slot):
				continue
			var source := part.mesh.surface_get_material(0) as BaseMaterial3D
			var paint := source.duplicate() as BaseMaterial3D
			if slot == "poc_strap":
				paint.albedo_texture = null
			_mats[slot] = paint
		helmet.free()
		return _mats[key]
	if key.begins_with("ora_"):
		var ora := ORA.instantiate()
		for part: MeshInstance3D in ora.find_children("*", "MeshInstance3D", true, false):
			var slot: String = ORA_PARTS.get(str(part.name), "")
			if slot != "" and not _mats.has(slot):
				_mats[slot] = part.mesh.surface_get_material(0).duplicate()
		ora.free()
		return _mats[key]
	if key == "gband":
		var bm := ShaderMaterial.new()
		bm.shader = GOGGLE_BAND_SHADER
		var scene := load(GOGGLES_PATH) as PackedScene if has_goggles_model() else null
		if scene:
			var model: Node3D = scene.instantiate()
			for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
				var bmat := mi.mesh.surface_get_material(0) as StandardMaterial3D
				if bmat and bmat.resource_name.to_lower().contains("band"):
					bm.set_shader_parameter("print_tex", bmat.albedo_texture)
					bm.set_shader_parameter("normal_tex", bmat.normal_texture)
			model.free()
		_mats[key] = bm
		return bm
	if key == "glove":
		# panels, knuckle pad, finger ribs, grip dots, suede palm (Garage colour: albedo_color)
		var gm := ShaderMaterial.new()
		gm.shader = preload("res://scripts/garage_glove.gdshader")
		gm.set_shader_parameter("albedo_color", GLOVE)
		_mats[key] = gm
		return gm
	if key == "beanie":
		var knit := ShaderMaterial.new()
		knit.shader = preload("res://scripts/garage_beanie.gdshader")
		_mats[key] = knit
		return knit
	if key in ["shirt", "pants"]:
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://scripts/garage_cloth.gdshader")
		sm.set_shader_parameter("pants", key == "pants")
		sm.set_shader_parameter("panel_folds", PanelFabric.ATLAS)
		sm.set_shader_parameter("color_a", SHIRT if key == "shirt" else PANTS)
		_mats[key] = sm
		return sm
	var m := StandardMaterial3D.new()
	match key:
		"shirt": m.albedo_color = SHIRT; m.roughness = 0.95
		"pants": m.albedo_color = PANTS; m.roughness = 0.9
		"skin":
			# a little light through the skin (desktop renderer; plastic-looking without it)
			m.albedo_color = SKIN; m.roughness = 0.55
			m.subsurf_scatter_enabled = true; m.subsurf_scatter_strength = 0.35
			m.rim_enabled = true; m.rim = 0.15; m.rim_tint = 0.6
		"glove": m.albedo_color = GLOVE; m.roughness = 0.7
		"cuff": m.albedo_color = CUFF; m.roughness = 0.8
		"helmet": m.albedo_color = HELMET; m.roughness = 0.3; m.metallic_specular = 0.7
		"stripe": m.albedo_color = STRIPE; m.roughness = 0.5
		"hstripe": m.albedo_color = STRIPE; m.roughness = 0.4
		"lens": m.albedo_color = LENS; m.roughness = 0.06; m.metallic = 0.5
		"sole": m.albedo_color = SOLE; m.roughness = 0.85
		"shoe": m.albedo_color = GLOVE; m.roughness = 0.75
		"shoe_trim": m.albedo_color = Color("#ecece6"); m.roughness = 0.8
		"shoe_pad": m.albedo_color = Color("#333338"); m.roughness = 0.9
		"shoe_lace":
			m.albedo_color = Color("#ecece6"); m.roughness = 0.88
			m.albedo_texture = preload("res://assets/garments/braid.png")
			m.vertex_color_use_as_albedo = true
			m.normal_enabled = true
			m.normal_texture = preload("res://assets/garments/lace_n.png")
		"shoe_metal": m.albedo_color = Color("#cfd2d8"); m.roughness = 0.28; m.metallic = 0.9      # boot buckles
		"armor": m.albedo_color = Color("#151618"); m.roughness = 0.32; m.metallic_specular = 0.6
		"armor_b": m.albedo_color = Color("#f2f2ef"); m.roughness = 0.75
		"dummy": m.albedo_color = Color(0.12, 0.42, 0.88); m.roughness = 0.6
		"dummy_head": m.albedo_color = Color(0.96, 0.96, 0.96); m.roughness = 0.5
		"sock": m.albedo_color = Color(0.93, 0.93, 0.91); m.roughness = 0.95

		"eye":
			m.albedo_texture = load("res://assets/rider/textures/brown_eye.png"); m.roughness = 0.15
			m.cull_mode = BaseMaterial3D.CULL_BACK
			_mats[key] = m
			return m
		"brow":
			m.albedo_texture = load("res://assets/rider/textures/eyebrow001.png")
			m.albedo_color = HAIR.lightened(0.5)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.35
			m.roughness = 0.8
		"hair":
			m.albedo_color = HAIR; m.roughness = 0.5; m.metallic_specular = 0.35
			m.vertex_color_use_as_albedo = true      # darker roots, lighter ends
	if key in ["shoe", "shoe_pad"]:              # (GarageLook turns it on for the MTB shoes)
		m.normal_texture = preload("res://assets/garments/woven.png")
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if key in ["sock", "cuff", "shoe_lace", "shoe_trim", "shirt", "pants", "glove"]:
		m.roughness = 0.98
		m.metallic_specular = 0.02
	_mats[key] = m
	return m


# ------------------------------------------------------------------ skin weights

static func _wt(pairs: Array) -> Array:
	# pairs: [[bone, w], ...] -> [PackedInt32Array(4), PackedFloat32Array(4)], normalized
	pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	var bones := PackedInt32Array([0, 0, 0, 0])
	var ws := PackedFloat32Array([0, 0, 0, 0])
	var tot := 0.0
	for k in mini(pairs.size(), 4):
		tot += pairs[k][1]
	for k in mini(pairs.size(), 4):
		bones[k] = pairs[k][0]
		ws[k] = pairs[k][1] / maxf(tot, 1e-6)
	return [bones, ws]


static func _w_torso(p: Vector3) -> Array:
	var t := smoothstep(NECK_Y - (0.036 if beta_body else 0.01), NECK_Y + NECK_TOP + 0.01, p.y)   # neck bends along its length
	var a := smoothstep(PEL_Y - 0.03, PEL_Y + 0.15, p.y)      # pelvis -> abdomen
	var b := smoothstep(PEL_Y + 0.13, CHEST_Y + 0.06, p.y)    # abdomen -> chest
	var body := 1.0 - t
	return _wt([[B.PELVIS, (1.0 - a) * body], [B.SPINE, a * (1.0 - b) * body], [B.CHEST, a * b * body], [B.HEAD, t]])


static func _w_head(_p: Vector3) -> Array:
	return _wt([[B.HEAD, 1.0]])


static func _w_arm(p: Vector3, s: float) -> Array:
	var o := 0 if s < 0.0 else 3
	var t_sh := smoothstep(SH_Y + (0.073 if beta_body else 0.05), SH_Y - (0.073 if beta_body else 0.05), p.y)
	var t_el := smoothstep(ELB_Y + (0.076 if beta_body else 0.05), ELB_Y - (0.076 if beta_body else 0.05), p.y)
	var t_wr := smoothstep(WR_Y + 0.03, WR_Y - 0.03, p.y)
	return _wt([[B.CHEST, 1.0 - t_sh], [B.UA_L + o, t_sh * (1.0 - t_el)],
		[B.FA_L + o, t_sh * t_el * (1.0 - t_wr)], [B.HAND_L + o, t_sh * t_el * t_wr]])


static func _w_hand(_p: Vector3, s: float) -> Array:
	return _wt([[B.HAND_L + (0 if s < 0.0 else 3), 1.0]])


static func _w_leg(p: Vector3, s: float) -> Array:
	var o := 0 if s < 0.0 else 3
	var t_h := smoothstep(PEL_Y + 0.06, PEL_Y - 0.08, p.y)
	var t_k := smoothstep(KNEE_Y + (0.095 if beta_body else 0.07), KNEE_Y - (0.095 if beta_body else 0.07), p.y)
	var t_a := smoothstep(ANK_Y + 0.05, ANK_Y - 0.02, p.y)
	return _wt([[B.PELVIS, 1.0 - t_h], [B.TH_L + o, t_h * (1.0 - t_k)],
		[B.SH_L + o, t_h * t_k * (1.0 - t_a)], [B.FOOT_L + o, t_h * t_k * t_a]])


static func _w_foot(_p: Vector3, s: float) -> Array:
	return _wt([[B.FOOT_L + (0 if s < 0.0 else 3), 1.0]])


# ------------------------------------------------------------------ geometry

## Lofted tube along local +Y through rings [y, rx, rz, (cx, cz)], transformed by xf.
## Rings are Catmull-Rom subdivided; folds adds cloth wrinkles. wfn(world_pos) -> weights.
## Bagginess (Garage "Fit" sliders, 0 skin tight .. FIT_DEFAULT as designed .. 100 the baggiest
## thing ever). While _fit_body is set, _loft pulls each ring toward the body under the clothes
## or blows it out: tight shrinks the fabric's room to nothing, baggy multiplies it and adds more,
## weighted from the first ring (w0) to the last (w1) (a flared hem, a collar that stays put).
const FIT_DEFAULT := 30
## the body under the clothes: [y, rx, rz], linear between rows
const BODY_TORSO := [[PEL_Y - 0.17, 0.150, 0.108], [PEL_Y + 0.05, 0.150, 0.110], [PEL_Y + 0.20, 0.158, 0.116],
	[PEL_Y + 0.33, 0.172, 0.120], [SH_Y - 0.06, 0.178, 0.114], [SH_Y - 0.005, 0.168, 0.104],
	[SH_Y + 0.035, 0.132, 0.088], [NECK_Y + 0.005, 0.080, 0.066], [NECK_Y + 0.025, 0.062, 0.056]]
const BODY_ARM := [[SH_Y + 0.025, 0.046, 0.050], [SH_Y + 0.005, 0.052, 0.054], [SH_Y - 0.04, 0.061, 0.058],
	[SH_Y - 0.10, 0.059, 0.056], [SH_Y - 0.19, 0.052, 0.050], [ELB_Y + 0.03, 0.046, 0.045],
	[ELB_Y - 0.09, 0.051, 0.045], [WR_Y + 0.08, 0.040, 0.034], [WR_Y + 0.03, 0.035, 0.030]]
const BODY_SEAT := [[PEL_Y - 0.13, 0.140, 0.100], [PEL_Y + 0.08, 0.134, 0.095]]
const BODY_LEG := [[PEL_Y + 0.01, 0.064, 0.070], [PEL_Y - 0.06, 0.082, 0.086], [PEL_Y - 0.22, 0.077, 0.078],
	[KNEE_Y + 0.04, 0.064, 0.066], [KNEE_Y - 0.05, 0.062, 0.064], [KNEE_Y - 0.20, 0.056, 0.057],
	[ANK_Y + 0.10, 0.050, 0.052], [ANK_Y + 0.02, 0.054, 0.057], [ANK_Y - 0.06, 0.058, 0.062]]
static var _fit_body: Array = []
static var _fit_val := FIT_DEFAULT
static var _fit_extra := 0.0
static var _fit_w := Vector2.ONE


static func _set_fit(body: Array, fit_val: int, extra := 0.0, w0 := 1.0, w1 := 1.0) -> void:
	_fit_body = body
	_fit_val = clampi(fit_val, 0, 100)
	_fit_extra = extra
	_fit_w = Vector2(w0, w1)


static func _body_at(body: Array, y: float) -> Vector2:
	# rows run either way in y: find the pair that brackets it
	var lo: Array = body[0]
	var hi: Array = body[body.size() - 1]
	if lo[0] > hi[0]:
		var t: Array = lo
		lo = hi
		hi = t
	if y <= lo[0]:
		return Vector2(lo[1], lo[2])
	if y >= hi[0]:
		return Vector2(hi[1], hi[2])
	for i in body.size() - 1:
		var a: Array = body[i]
		var b: Array = body[i + 1]
		if (y - a[0]) * (y - b[0]) <= 0.0:
			var k: float = (y - a[0]) / (b[0] - a[0]) if absf(b[0] - a[0]) > 1e-5 else 0.0
			return Vector2(lerpf(a[1], b[1], k), lerpf(a[2], b[2], k))
	return Vector2(lo[1], lo[2])


static func _fit_rings(rings: Array) -> Array:
	if _fit_body.is_empty() or _fit_val == FIT_DEFAULT:
		return rings
	var out := []
	var n := rings.size()
	for i in n:
		var r: Array = (rings[i] as Array).duplicate()
		var b := _body_at(_fit_body, r[0]) + Vector2(0.003, 0.003)
		var room := Vector2(r[1], r[2]) - b
		var size: Vector2
		if _fit_val < FIT_DEFAULT:
			var k := float(_fit_val) / FIT_DEFAULT
			size = b + room.max(Vector2.ZERO) * k
			size = size.min(Vector2(r[1], r[2]))
		else:
			var u := float(_fit_val - FIT_DEFAULT) / (100 - FIT_DEFAULT)
			var w := lerpf(_fit_w.x, _fit_w.y, float(i) / maxf(n - 1, 1))
			var add := _fit_extra * pow(u, 1.3) * w
			size = b + room.max(Vector2.ZERO) * (1.0 + 1.5 * u * w) + Vector2(add, add)
		r[1] = size.x
		r[2] = size.y
		out.append(r)
	return out


# Loose fabric hangs from the armholes and bunches over the belt. Keep
# the rest pattern coordinates continuous at the duplicate seam vertices.
static func _tee_folds(p: Vector3, a: float) -> Vector3:
	var side := absf(cos(a))
	var back := sin(a)
	var low := smoothstep(1.18, 0.98, p.y)
	var ease := smoothstep(1.41, 1.28, p.y) * lerpf(0.35, 1.0, smoothstep(0.0, 30.0, _fit_val))
	var tension := p.y - 1.13 - 0.16 * side + 0.017 * sin(a * 3.0)
	var gather := p.y - 1.035 + 0.04 * back + 0.018 * sin(3.0 * a + 0.4)
	var fold := 0.009 * exp(-pow(tension / 0.023, 2)) * side
	fold += 0.009 * sin(82.0 * gather) * exp(-pow(gather / 0.078, 2))
	fold += 0.005 * sin(9.0 * a + 2.0 * sin(8.0 * p.y + a)) * (1.0 - low)
	p += Vector3(cos(a), 0, back) * ease * fold
	p.z += 0.023 * low * maxf(back, 0.0)
	p.y += low * (0.008 * sin(a * 4.0 + 1.2) + 0.027 * maxf(-back, 0.0))
	return p


static func _loft(st: SurfaceTool, rings_in: Array, segs: int, wfn: Callable, xf := Transform3D(),
		folds := 0.0, seed_f := 0.0, subdiv := 3, caps := 3, tee := false) -> void:
	var rings := _smooth_rings(_fit_rings(rings_in), subdiv)
	var rows := []
	for r: Array in rings:
		var row := PackedVector3Array()
		for i in segs + 1:
			var a := TAU * i / segs
			var f := 1.0
			if folds > 0.0:
				f += folds * (0.6 * sin(6.0 * a + seed_f + r[0] * 9.0) + 0.4 * sin(13.0 * a - r[0] * 23.0 + seed_f * 2.0))
			var point := Vector3(r[3] + cos(a) * r[1] * f, r[0], r[4] + sin(a) * r[2] * f)
			if tee:
				point = _tee_folds(point, a)
			row.append(xf * point)
		rows.append(row)
	for j in rows.size() - 1:
		for i in segs:
			_tri(st, wfn, rows[j][i], rows[j + 1][i], rows[j + 1][i + 1])
			_tri(st, wfn, rows[j][i], rows[j + 1][i + 1], rows[j][i + 1])
	for end in [0, rows.size() - 1]:
		if (end == 0 and not (caps & 1)) or (end != 0 and not (caps & 2)):
			continue
		var row: PackedVector3Array = rows[end]
		var c := Vector3.ZERO
		for k in segs:
			c += row[k]
		c /= segs
		for i in segs:
			if end == 0:
				_tri(st, wfn, c, row[i], row[i + 1])
			else:
				_tri(st, wfn, c, row[i + 1], row[i])


static func _smooth_rings(rings: Array, subdiv: int) -> Array:
	var full := []
	for r: Array in rings:
		var q := r.duplicate()
		while q.size() < 5:
			q.append(0.0)
		full.append(q)
	if subdiv <= 1 or full.size() < 3:
		return full
	var out := []
	for k in full.size() - 1:
		var p0: Array = full[maxi(k - 1, 0)]
		var p1: Array = full[k]
		var p2: Array = full[k + 1]
		var p3: Array = full[mini(k + 2, full.size() - 1)]
		for d in subdiv:
			var t := float(d) / subdiv
			var row := []
			for c in 5:
				var v: float = 0.5 * ((2.0 * p1[c]) + (-p0[c] + p2[c]) * t + (2.0 * p0[c] - 5.0 * p1[c] + 4.0 * p2[c] - p3[c]) * t * t + (-p0[c] + 3.0 * p1[c] - 3.0 * p2[c] + p3[c]) * t * t * t)
				row.append(v)
			row[0] = lerpf(float(p1[0]), float(p2[0]), t)
			out.append(row)
	out.append(full[full.size() - 1])
	return out


## A riding glove gripping the bar (Download(14) first-person shots): four fingers curled over
## the grip, knuckles on top and fingertips tucked under, the back of the hand and palm, a thumb
## wrapping underneath from the inside, and a flared grey gauntlet cuff over the wrist.
## Rest space: the hand bone sits at the wrist (SH_X * s, WR_Y), the forearm runs up (+Y), the
## bar runs across (X) just below the wrist, knuckles face -Z. Inside = toward the stem (-s).
const GRIP_R := 0.0165            # bar + grip radius the fingers wrap round
static func _glove(st: SurfaceTool, st_cuff: SurfaceTool, s: float) -> void:
	var wh := func(p: Vector3) -> Array: return _w_hand(p, s)
	var cx := SH_X * s
	# The hand bone is aimed at the grip while riding (_pose): the grip sits GRIP_PALM (6.5 cm)
	# straight below the wrist in rest space and the bar runs along X.
	var g := Vector3(cx, WR_Y - 0.065, 0.0)
	var inside := -s
	var at := func(along: float, phi_deg: float, r: float) -> Vector3:
		var ph := deg_to_rad(phi_deg)
		return g + Vector3(inside * along, cos(ph) * r, -sin(ph) * r)
	# no cuff (user: remove the grey band): the forearm runs straight into the glove
	# glove body from the wrist down to the knuckles (back of the hand + palm)
	_loft(st, [[WR_Y + 0.02, 0.038, 0.029, cx], [WR_Y - 0.01, 0.043, 0.026, cx, -0.002],
		[g.y + 0.032, 0.044, 0.022, cx, -0.002], [g.y + 0.018, 0.038, 0.017, cx, 0.003]], 16, wh)
	# fingers: index (inside) to little finger, each curling round the bar from the knuckle on top,
	# over the front and back underneath
	# (radii ~12% slimmer than before: the fingers read as four, not a mitten; user)
	for f: Array in [[0.026, 0.0088, 1.0], [0.008, 0.0091, 1.0], [-0.010, 0.0086, 0.96], [-0.027, 0.0078, 0.9]]:
		var along: float = f[0]
		var frr: float = f[1]
		var pts := PackedVector3Array([at.call(along, 15.0, 0.030)])
		var rads := PackedFloat32Array([frr * 1.05])
		var span: float = 215.0 * float(f[2])
		for k in 8:
			var t := float(k) / 7.0
			pts.append(at.call(along, 35.0 + span * t, GRIP_R + frr * 0.95 - 0.003 * t))
			rads.append(frr * lerpf(1.08, 0.82, t))
		_tube(st, pts, rads, wh, 10)
	# thumb: out of the palm on the inside, round the back of the bar and under it
	var tp := PackedVector3Array()
	var tr := PackedFloat32Array()
	for k: Array in [[0.034, -40.0, 0.036, 0.013], [0.040, -70.0, 0.031, 0.012], [0.043, -100.0, 0.029, 0.011],
			[0.042, -130.0, 0.028, 0.0105], [0.036, -158.0, 0.027, 0.0095]]:
		tp.append(at.call(float(k[0]), float(k[1]), float(k[2])))
		tr.append(float(k[3]))
	_tube(st, tp, tr, wh, 10)


## A rounded tube through `pts` (radius per point), capped with small domes: fingers, thumbs.
static func _tube(st: SurfaceTool, pts: PackedVector3Array, rads: PackedFloat32Array, wfn: Callable, segs := 10) -> void:
	var n := pts.size()
	var rows := []
	var up := Vector3.UP
	for i in n:
		var d := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		if absf(d.dot(up)) > 0.95:
			up = Vector3.RIGHT
		var u := d.cross(up).normalized()
		up = u.cross(d).normalized()            # parallel-ish transport keeps the rings from twisting
		var row := PackedVector3Array()
		for k in segs + 1:
			var a := TAU * k / segs
			row.append(pts[i] + (u * cos(a) + up * sin(a)) * rads[i])
		rows.append(row)
	for j in n - 1:
		for k in segs:
			_tri(st, wfn, rows[j][k], rows[j + 1][k], rows[j + 1][k + 1])
			_tri(st, wfn, rows[j][k], rows[j + 1][k + 1], rows[j][k + 1])
	# end domes
	for e in [0, n - 1]:
		var dir: Vector3 = (pts[0] - pts[1]).normalized() if e == 0 else (pts[n - 1] - pts[n - 2]).normalized()
		var tip: Vector3 = pts[e] + dir * rads[e] * 0.9
		var row: PackedVector3Array = rows[e]
		for k in segs:
			if e == 0:
				_tri(st, wfn, tip, row[k + 1], row[k])
			else:
				_tri(st, wfn, tip, row[k], row[k + 1])


## Ellipsoid (optionally clipped below y_min, a fraction of ry in -1..1).
static func _ellipsoid(st: SurfaceTool, c: Vector3, r: Vector3, wfn: Callable, segs := 18, rings := 10,
		y_min := -1.0, xf := Transform3D()) -> void:
	var rr := []
	var a0 := asin(clampf(y_min, -1.0, 1.0))
	for k in rings + 1:
		var t := lerpf(a0, PI * 0.5, float(k) / rings)
		var s := cos(t)
		rr.append([c.y + sin(t) * r.y, maxf(r.x * s, 0.0004), maxf(r.z * s, 0.0004), c.x, c.z])
	_loft(st, rr, segs, wfn, xf, 0.0, 0.0, 1, 1 if y_min > -0.99 else 0)


static func _tri(st: SurfaceTool, wfn: Callable, a: Vector3, b: Vector3, c: Vector3) -> void:
	for p: Vector3 in [a, b, c]:
		var w: Array = wfn.call(p)
		st.set_bones(w[0])
		st.set_weights(w[1])
		# rest-pose position + part id, for the Garage cloth patterns
		st.set_uv(Vector2(p.x, p.y))
		st.set_uv2(Vector2(p.z, _part))
		st.add_vertex(p)


## Part of a loft: only the arc a0..a1 of every ring (a = 0 at +X, -PI/2 at the front), as a
## plate `thick` deep with its edges closed. rings: [y, rx, rz, x0, z0] as in _loft.
static func _plate(st: SurfaceTool, rings_in: Array, a0: float, a1: float, segs: int, thick: float, wfn: Callable) -> void:
	var rings := _smooth_rings(rings_in, 3)
	var outer := []
	var inner := []
	for r: Array in rings:
		var ro := PackedVector3Array()
		var ri := PackedVector3Array()
		for i in segs + 1:
			var a := lerpf(a0, a1, float(i) / segs)
			ro.append(Vector3(r[3] + cos(a) * r[1], r[0], r[4] + sin(a) * r[2]))
			ri.append(Vector3(r[3] + cos(a) * (r[1] - thick), r[0], r[4] + sin(a) * (r[2] - thick)))
		outer.append(ro)
		inner.append(ri)
	var n := outer.size()
	for j in n - 1:
		for i in segs:
			_tri(st, wfn, outer[j][i], outer[j + 1][i], outer[j + 1][i + 1])
			_tri(st, wfn, outer[j][i], outer[j + 1][i + 1], outer[j][i + 1])
			_tri(st, wfn, inner[j][i], inner[j + 1][i + 1], inner[j + 1][i])
			_tri(st, wfn, inner[j][i], inner[j][i + 1], inner[j + 1][i + 1])
	# rims: bottom, top, both sides
	for i in segs:
		for j: int in [0, n - 1]:
			_tri(st, wfn, outer[j][i], outer[j][i + 1], inner[j][i + 1])
			_tri(st, wfn, outer[j][i], inner[j][i + 1], inner[j][i])
	for j in n - 1:
		for i: int in [0, segs]:
			_tri(st, wfn, outer[j][i], inner[j][i], inner[j + 1][i])
			_tri(st, wfn, outer[j][i], inner[j + 1][i], outer[j + 1][i])


## Moto-style roost guard over the shirt: front and back plates, shoulder cups, a raised
## sternum ridge, vents, and a strap round the sides.
static func _chest_protector(am: ArrayMesh, w_torso: Callable) -> void:
	var st := _begin()
	var trim := _begin()
	_plate(st, [
		[PEL_Y + 0.10, 0.178, 0.156, 0.0, -0.004], [PEL_Y + 0.22, 0.190, 0.160, 0.0, -0.006],
		[PEL_Y + 0.33, 0.200, 0.160, 0.0, -0.010], [SH_Y - 0.04, 0.200, 0.152],
		[SH_Y + 0.015, 0.182, 0.138], [SH_Y + 0.045, 0.150, 0.118],
	], -PI * 0.5 - 1.05, -PI * 0.5 + 1.05, 22, 0.012, w_torso)
	_plate(st, [
		[PEL_Y + 0.14, 0.182, 0.158, 0.0, 0.0], [PEL_Y + 0.26, 0.192, 0.160, 0.0, 0.0],
		[SH_Y - 0.05, 0.200, 0.154], [SH_Y + 0.015, 0.182, 0.140], [SH_Y + 0.045, 0.150, 0.120],
	], PI * 0.5 - 0.95, PI * 0.5 + 0.95, 20, 0.012, w_torso)
	# shoulder cups
	for s: float in [-1.0, 1.0]:
		_ellipsoid(st, Vector3(0.200 * s, SH_Y + 0.012, 0.0), Vector3(0.088, 0.058, 0.100), w_torso, 18, 8, 0.0)
	# sternum ridge and collarbone guard
	_ellipsoid(st, Vector3(0, PEL_Y + 0.30, -0.160), Vector3(0.055, 0.115, 0.020), w_torso, 16, 8)
	_ellipsoid(trim, Vector3(0, SH_Y + 0.03, -0.128), Vector3(0.090, 0.016, 0.022), w_torso, 16, 6)
	# vents on the upper chest
	for s: float in [-1.0, 1.0]:
		_ellipsoid(trim, Vector3(0.085 * s, SH_Y - 0.03, -0.158), Vector3(0.040, 0.012, 0.008), w_torso, 12, 5)
	# side straps joining the plates under the arms
	for a: float in [0.0, PI]:
		_plate(trim, [[PEL_Y + 0.17, 0.190, 0.162, 0.0, -0.002], [PEL_Y + 0.21, 0.194, 0.164, 0.0, -0.002]],
			a - 0.62, a + 0.62, 8, 0.006, w_torso)
	_commit(am, st, "armor")
	_commit(am, trim, "armor_b")


## Knee pads: a padded sleeve with a hard cap, strapped above and below the knee (riding
## pants: worn over them; shorts: over the bare knee, tucked under the hem).
const SHORTS := [3, 6]            # GarageLook.BOTTOM_STYLES with bare shins


static func _knee_pads(am: ArrayMesh, bottom: int) -> void:
	var st := _begin()
	var trim := _begin()
	var leg_r := 0.052 if bottom in SHORTS else 0.095      # (over the baggy riding pants' knee)
	for s: float in [-1.0, 1.0]:
		var wl := func(p: Vector3) -> Array: return _w_leg(p, s)
		var lx := HIP_X * s * 0.95
		# padded sleeve
		_loft(trim, [
			[KNEE_Y + 0.11, leg_r + 0.008, leg_r + 0.010, lx], [KNEE_Y + 0.02, leg_r + 0.014, leg_r + 0.020, lx, -0.006],
			[KNEE_Y - 0.08, leg_r + 0.012, leg_r + 0.016, lx, -0.004], [KNEE_Y - 0.15, leg_r + 0.006, leg_r + 0.008, lx],
		], 18, wl)
		# hard cap on the front of the knee
		_ellipsoid(st, Vector3(lx, KNEE_Y - 0.015, -leg_r - 0.004), Vector3(0.058, 0.090, 0.030), wl, 16, 8)
		# straps
		for y: float in [KNEE_Y + 0.085, KNEE_Y - 0.125]:
			_loft(st, [[y - 0.014, leg_r + 0.013, leg_r + 0.015, lx], [y + 0.014, leg_r + 0.013, leg_r + 0.015, lx]], 18, wl, Transform3D(), 0.0, 0.0, 1, 0)
	_commit(am, st, "armor")
	_commit(am, trim, "armor_b")


## Half-shell lid: high over the brow, clear of the ears, down low over the back of the head;
## vents on top and a peaked visor (helmet_b).
static func _half_shell(am: ArrayMesh, hh: Vector3, r: float, w_head: Callable) -> void:
	const NA := 40
	const NE := 12
	var rad := Vector3(r * 1.12, r * 1.08, r * 1.24)
	var e_min := func(az: float) -> float:
		var c := cos(az)
		return lerpf(0.06, 0.27, c) if c >= 0.0 else lerpf(0.06, -0.62, pow(-c, 1.4))
	var pt := func(az: float, e: float, k: float) -> Vector3:
		return hh + Vector3(sin(az) * cos(e) * rad.x * k, sin(e) * rad.y * k, -cos(az) * cos(e) * rad.z * k)
	var outer := []
	var inner := []
	for j in NE + 1:
		var ro := PackedVector3Array()
		var ri := PackedVector3Array()
		for i in NA + 1:
			var az := TAU * i / NA
			var e := lerpf(e_min.call(az), PI * 0.5, pow(float(j) / NE, 0.85))
			ro.append(pt.call(az, e, 1.0))
			ri.append(pt.call(az, e, 0.9))
		outer.append(ro)
		inner.append(ri)
	var st := _begin()
	for j in NE:
		for i in NA:
			_tri(st, w_head, outer[j][i], outer[j + 1][i + 1], outer[j + 1][i])
			_tri(st, w_head, outer[j][i], outer[j][i + 1], outer[j + 1][i + 1])
			_tri(st, w_head, inner[j][i], inner[j + 1][i], inner[j + 1][i + 1])
			_tri(st, w_head, inner[j][i], inner[j + 1][i + 1], inner[j][i + 1])
	for i in NA:      # rolled rim
		_tri(st, w_head, outer[0][i], inner[0][i], inner[0][i + 1])
		_tri(st, w_head, outer[0][i], inner[0][i + 1], outer[0][i + 1])
	_commit(am, st, "helmet")
	var dark := _begin()
	# vents: five slots running front to back over the crown
	for v: float in [-2.0, -1.0, 0.0, 1.0, 2.0]:
		var az := v * 0.30
		for e: float in [0.62, 1.02]:
			var c: Vector3 = pt.call(az, e, 1.004)
			_ellipsoid(dark, c, Vector3(0.011, 0.010, 0.036) if absf(v) < 1.5 else Vector3(0.010, 0.012, 0.028), w_head, 10, 5)
	# peaked visor off the front rim, tipped up
	var rows := []
	for k in 13:
		var az := lerpf(-0.95, 0.95, k / 12.0)
		var base: Vector3 = pt.call(az, e_min.call(az) + 0.02, 1.0)
		var out := Vector3(sin(az) * 0.35, 0.30, -cos(az)).normalized() * (0.055 * (1.0 - 0.45 * absf(az)))
		rows.append([base, base + out, base + Vector3(0, -0.006, 0), base + out + Vector3(0, -0.006, 0)])
	for k in rows.size() - 1:
		var a: Array = rows[k]
		var b: Array = rows[k + 1]
		_tri(dark, w_head, a[0], b[0], b[1])
		_tri(dark, w_head, a[0], b[1], a[1])
		_tri(dark, w_head, a[2], b[3], b[2])
		_tri(dark, w_head, a[2], a[3], b[3])
		_tri(dark, w_head, a[1], b[1], b[3])
		_tri(dark, w_head, a[1], b[3], a[3])
	_commit(am, dark, "hstripe")


## Knit beanie over the skull (hc = head centre, R the skull radii of build_mesh): a soft dome
## from the crown down to a turned-up rib cuff that sits on the brow, over the tops of the ears
## and low at the back; optional pom-pom. UV for garage_beanie.gdshader and the Garage art:
## x round the head (0.5 = front, 0.25 the right side, seam at the back), y 0 at the crown to 1 at the cuff's lower
## edge; UV2.x part (0 crown, 1 cuff, 2 pom).
const BEANIE_CUFF_V := 0.70
## cuff false: a toque, the knit runs straight down to a plain ribbed hem (same UV, so patterns and
## art land the same; the hem is the part below BEANIE_CUFF_V).
static func _beanie(am: ArrayMesh, hc: Vector3, pom: bool, w_head: Callable, cuff_on := true) -> void:
	const NA := 48
	const NE := 16
	const NC := 5
	var rad := Vector3(0.082 + 0.017, (0.102 + 0.017) * 1.04, 0.094 + 0.017)
	var rim := func(az: float) -> float:          # lower edge elevation: brow, ear tops, nape
		var c := cos(az)
		return c * 0.30 if c >= 0.0 else c * 0.34
	var pt := func(az: float, el: float, k: float) -> Vector3:
		return hc + Vector3(sin(az) * cos(el) * rad.x * k, sin(el) * rad.y * k, -cos(az) * cos(el) * rad.z * k)
	var st := _begin()
	var put := func(p: Vector3, uv: Vector2, part: float) -> void:
		var w: Array = w_head.call(p)
		st.set_bones(w[0])
		st.set_weights(w[1])
		st.set_uv(uv)
		st.set_uv2(Vector2(part, 0.0))
		st.add_vertex(p)
	var quad := func(a: Array, b: Array, c: Array, d: Array, part: float) -> void:
		# a b over c d (each [pos, uv]); two triangles facing out
		for tri: Array in [[a, d, c], [a, b, d]]:
			for v: Array in tri:
				put.call(v[0], v[1], part)
	var grid := func(rows: Array, part: float) -> void:
		for j in rows.size() - 1:
			for i in NA:
				quad.call(rows[j][i], rows[j][i + 1], rows[j + 1][i], rows[j + 1][i + 1], part)
	# crown: pole down to the top of the cuff (a gentle slouch: fuller at the back of the crown)
	var cuff_h := 0.40 if cuff_on else 0.0
	var crown := []
	for j in NE + 1:
		var ring := []
		var f := float(j) / NE
		for i in NA + 1:
			var az := -PI + TAU * i / NA
			var top: float = rim.call(az) + cuff_h
			var el := lerpf(PI * 0.5, top, pow(f, 0.9))
			var slouch := 1.0 + 0.05 * sin(f * PI) * maxf(0.0, -cos(az))
			var k := slouch
			if not cuff_on:
				k *= 1.0 + 0.018 * smoothstep(0.80, 1.0, f)      # the hem snug, just proud of the head
			ring.append([pt.call(az, el, k), Vector2(1.0 - float(i) / NA, f * (BEANIE_CUFF_V if cuff_on else 1.0))])
		crown.append(ring)
	if not cuff_on:
		# ribbed hem: the rows below BEANIE_CUFF_V as the cuff part (tighter ribs), then the edge tucked in
		var split := ceili(NE * BEANIE_CUFF_V)
		grid.call(crown.slice(0, split + 1), 0.0)
		grid.call(crown.slice(split), 1.0)
		var edge := [crown[NE]]
		var tuck := []
		for i in NA + 1:
			var az := -PI + TAU * i / NA
			tuck.append([pt.call(az, rim.call(az) + 0.04, 0.97), Vector2(1.0 - float(i) / NA, 1.0)])
		edge.append(tuck)
		grid.call(edge, 1.0)
	else:
		grid.call(crown, 0.0)
	_beanie_rest(st, am, hc, rad, pt, rim, grid, NA, NC, cuff_h, pom, cuff_on)


static func _beanie_rest(st: SurfaceTool, am: ArrayMesh, hc: Vector3, rad: Vector3, pt: Callable, rim: Callable,
		grid: Callable, NA: int, NC: int, cuff_h: float, pom: bool, cuff_on: bool) -> void:
	if not cuff_on:
		_beanie_pom(st, hc, rad, grid, NA, pom)
		_beanie_end(st, am)
		return
	var crown_end := []
	for i in NA + 1:
		var az := -PI + TAU * i / NA
		var top: float = rim.call(az) + cuff_h
		crown_end.append([pt.call(az, top, 1.0), Vector2(1.0 - float(i) / NA, BEANIE_CUFF_V)])
	# the cuff: rolled lip out from the crown, rib band down to the edge, turned under
	var cuff := []
	for j in NC + 1:
		var ring := []
		var f := float(j) / NC
		for i in NA + 1:
			var az := -PI + TAU * i / NA
			var el := lerpf(rim.call(az) + cuff_h + 0.03, rim.call(az), f)
			var k := 1.075 - 0.012 * f
			ring.append([pt.call(az, el, k), Vector2(1.0 - float(i) / NA, lerpf(BEANIE_CUFF_V, 1.0, f))])
		cuff.append(ring)
	var lip := []           # from the crown surface out to the cuff's top
	lip.append(crown_end)
	lip.append(cuff[0])
	grid.call(lip, 1.0)
	grid.call(cuff, 1.0)
	var under := []         # the folded edge, back in towards the head
	under.append(cuff[NC])
	var inner := []
	for i in NA + 1:
		var az := -PI + TAU * i / NA
		inner.append([pt.call(az, rim.call(az) + 0.05, 0.97), Vector2(1.0 - float(i) / NA, 1.0)])
	under.append(inner)
	grid.call(under, 1.0)
	_beanie_pom(st, hc, rad, grid, NA, pom)
	_beanie_end(st, am)


static func _beanie_pom(st: SurfaceTool, hc: Vector3, rad: Vector3, grid: Callable, NA: int, pom: bool) -> void:
	if pom:
		# pom-pom: a lumpy ball of yarn on the crown
		var pc := hc + Vector3(0, rad.y * 1.0 + 0.026, 0.004)
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242
		var bumps: Array[Vector3] = []
		for n in 22:
			bumps.append(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized())
		var sp := func(az: float, el: float) -> Vector3:
			var d := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
			var r := 0.036
			for b in bumps:
				r += 0.006 * pow(maxf(0.0, d.dot(b)), 10.0)
			return pc + d * Vector3(r, r * 0.92, r)
		var rows := []
		for j in 13:
			var ring := []
			var el := lerpf(PI * 0.5, -PI * 0.5, j / 12.0)
			for i in NA + 1:
				var az := -PI + TAU * i / NA
				ring.append([sp.call(az, el), Vector2(1.0 - float(i) / NA, j / 12.0)])
			rows.append(ring)
		grid.call(rows, 2.0)


static func _beanie_end(st: SurfaceTool, am: ArrayMesh) -> void:
	st.index()
	st.generate_normals()
	st.generate_tangents()
	st.commit(am)
	am.surface_set_material(am.get_surface_count() - 1, mat("beanie"))


static func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.set_skin_weight_count(SurfaceTool.SKIN_4_WEIGHTS)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## Goggles around centre c (eye level, head centre in x/z): frame band from the face out to the
## lens, lens slightly proud of the frame, bottom edge raised over the nose.
static func _goggles(st: SurfaceTool, st_lens: SurfaceTool, c: Vector3, wfn: Callable) -> void:
	const RX := 0.083          # face contact ellipse
	const RZ := 0.096
	const DEPTH := 0.03        # frame thickness out from the face
	const SPAN := 1.32         # wrap angle each side (rad)
	const N := 22
	var top := func(a: float) -> float: return 0.042 - 0.008 * pow(a / SPAN, 2.0)
	var bot := func(a: float) -> float: return -0.036 + 0.02 * exp(-pow(a / 0.26, 2.0)) + 0.008 * pow(a / SPAN, 2.0)
	var ring := func(a: float, out: float, v: float) -> Vector3:
		return c + Vector3(sin(a) * (RX + out), v, -cos(a) * (RZ + out * 1.1))
	for i in N:
		var a0 := lerpf(-SPAN, SPAN, float(i) / N)
		var a1 := lerpf(-SPAN, SPAN, float(i + 1) / N)
		var t0: float = top.call(a0)
		var t1: float = top.call(a1)
		var b0: float = bot.call(a0)
		var b1: float = bot.call(a1)
		# front of the frame
		_tri(st, wfn, ring.call(a0, DEPTH, b0), ring.call(a1, DEPTH, b1), ring.call(a1, DEPTH, t1))
		_tri(st, wfn, ring.call(a0, DEPTH, b0), ring.call(a1, DEPTH, t1), ring.call(a0, DEPTH, t0))
		# top and bottom rims back to the face
		_tri(st, wfn, ring.call(a0, 0.0, t0), ring.call(a0, DEPTH, t0), ring.call(a1, DEPTH, t1))
		_tri(st, wfn, ring.call(a0, 0.0, t0), ring.call(a1, DEPTH, t1), ring.call(a1, 0.0, t1))
		_tri(st, wfn, ring.call(a0, 0.0, b0), ring.call(a1, DEPTH, b1), ring.call(a0, DEPTH, b0))
		_tri(st, wfn, ring.call(a0, 0.0, b0), ring.call(a1, 0.0, b1), ring.call(a1, DEPTH, b1))
		# lens: inset from the frame edges, a few mm in front of it
		var l0 := lerpf(-SPAN + 0.18, SPAN - 0.18, float(i) / N)
		var l1 := lerpf(-SPAN + 0.18, SPAN - 0.18, float(i + 1) / N)
		var lt0: float = top.call(l0) - 0.008
		var lt1: float = top.call(l1) - 0.008
		var lb0: float = bot.call(l0) + 0.007
		var lb1: float = bot.call(l1) + 0.007
		_tri(st_lens, wfn, ring.call(l0, DEPTH + 0.003, lb0), ring.call(l1, DEPTH + 0.003, lb1), ring.call(l1, DEPTH + 0.003, lt1))
		_tri(st_lens, wfn, ring.call(l0, DEPTH + 0.003, lb0), ring.call(l1, DEPTH + 0.003, lt1), ring.call(l0, DEPTH + 0.003, lt0))
	# close the frame ends at the temples
	for a: float in [-SPAN, SPAN]:
		var t: float = top.call(a)
		var b: float = bot.call(a)
		_tri(st, wfn, ring.call(a, 0.0, b), ring.call(a, DEPTH, b), ring.call(a, DEPTH, t))
		_tri(st, wfn, ring.call(a, 0.0, b), ring.call(a, DEPTH, t), ring.call(a, 0.0, t))


## Hair as tapered clumps rooted on the scalp. style: 0 buzzed (just the cap), 1 short,
## 2 flow (longer, flicks out under the helmet), 3 long (to the shoulders). Roots run from
## the hairline down to the nape; the helmet hides the crown, so roots stop below it.
## az = 0 is the back of the head, +-PI the face. Vertex colour: dark roots, lighter ends.
static func _hair(st: SurfaceTool, hc: Vector3, hs: int, wfn: Callable) -> void:
	const R := Vector3(0.082, 0.102, 0.094)
	var scalp := func(az: float, el: float, off: float) -> Vector3:
		return hc + Vector3(sin(az) * cos(el) * (R.x + off), sin(el) * (R.y + off), cos(az) * cos(el) * (R.z + off))
	# hairline: lowest root elevation for each direction (nape, behind the ears, temples, brow)
	var low := func(az: float) -> float:
		var a := absf(az)
		if a < 1.25:
			return lerpf(-0.80, -0.55, smoothstep(0.7, 1.25, a))
		if a < 1.75:
			return lerpf(-0.55, 0.02, smoothstep(1.25, 1.6, a))       # round the ear
		if a < 2.15:
			return lerpf(0.02, -0.28, smoothstep(1.75, 1.95, a))      # sideburn
		return lerpf(-0.28, 0.40, smoothstep(2.1, 2.45, a))            # temple up to the brow
	# the cap: short hair hugging the scalp over the whole hair area
	var na := 36
	var ne := 8
	for i in na:
		for j in ne:
			var a0 := lerpf(-PI, PI, float(i) / na)
			var a1 := lerpf(-PI, PI, float(i + 1) / na)
			var e00: float = lerpf(low.call(a0), 1.3, float(j) / ne)
			var e01: float = lerpf(low.call(a0), 1.3, float(j + 1) / ne)
			var e10: float = lerpf(low.call(a1), 1.3, float(j) / ne)
			var e11: float = lerpf(low.call(a1), 1.3, float(j + 1) / ne)
			var shade := 0.62 if j == 0 else 0.7
			for q: Array in [[a0, e00, a1, e11, a1, e10], [a0, e00, a0, e01, a1, e11]]:
				for v in 3:
					st.set_color(Color(shade, shade, shade))
					var pp: Vector3 = scalp.call(q[v * 2], q[v * 2 + 1], 0.0035)
					var w: Array = wfn.call(pp)
					st.set_bones(w[0])
					st.set_weights(w[1])
					st.set_uv(Vector2(pp.x, pp.y))
					st.set_uv2(Vector2(pp.z, 4.0))
					st.add_vertex(pp)
	if hs == 0:
		return
	# clumps
	var rng := RandomNumberGenerator.new()
	rng.seed = 7123
	var rows := 6
	var per := 30
	for j in rows:
		for i in per:
			var az := lerpf(-PI, PI, (float(i) + rng.randf_range(0.1, 0.9) + (0.5 if j % 2 == 1 else 0.0)) / per)
			az = wrapf(az, -PI, PI)
			var a := absf(az)
			var e0: float = low.call(az)
			var el := e0 + (0.04 + 0.13 * j) * (0.9 + rng.randf_range(0.0, 0.25))
			var front := a > 2.15
			if el > (0.62 if front else 0.5):
				continue
			if front and wears_beanie():
				continue          # the fringe is tucked under the beanie's cuff
			# length by style and where on the head
			var back_k := 1.0 - smoothstep(0.85, 1.7, a)           # 1 at the back, 0 by the ears
			var length := 0.04
			match hs:
				1: length = lerpf(0.032, 0.05, back_k)
				2: length = lerpf(0.05, 0.12, back_k)
				3: length = lerpf(0.07, 0.24, back_k)
			if front:
				length = minf(length, 0.05 if hs >= 2 else 0.035)
			length *= rng.randf_range(0.8, 1.15)
			var flick := 0.0 if hs == 1 else (0.6 if hs == 2 else 0.25)
			var width := rng.randf_range(0.016, 0.024) * (1.15 if hs >= 2 else 1.0)
			var tone := rng.randf_range(0.85, 1.08)
			# the path: down the scalp to where the skull turns under (or the brow), then
			# hanging; flicked out at the ends
			var fall_el := -0.5 if a < 1.6 else (-0.15 if not front else 0.18)
			var pts: Array[Vector3] = []
			var outs: Array[Vector3] = []
			var n := 6
			for t_i in n + 1:
				var t := float(t_i) / n
				var dist := t * length
				var e := el - dist / R.y
				var lift := 0.005 + 0.012 * t
				var p: Vector3
				var out: Vector3
				if e >= fall_el:
					p = scalp.call(az + (0.25 * t * signf(az) if front else 0.0), e, lift)
					var nrm: Vector3 = (scalp.call(az, e, 0.0) - hc) / Vector3(R.x * R.x, R.y * R.y, R.z * R.z)
					out = nrm.normalized()
				else:
					var base: Vector3 = scalp.call(az, fall_el, lift)
					var hang := (fall_el - e) * R.y
					out = Vector3(sin(az), 0.0, cos(az)).normalized()
					p = base + Vector3(0, -hang, 0) + out * (0.15 * hang)
				p += out * (flick * 0.05 * pow(t, 2.5) * length / 0.1)
				pts.append(p)
				outs.append(out)
			for t_i in n:
				var t0 := float(t_i) / n
				var t1 := float(t_i + 1) / n
				var segs: Array = []
				for tt: Array in [[t0, pts[t_i], outs[t_i], pts[mini(t_i + 1, n)] - pts[t_i]], [t1, pts[t_i + 1], outs[t_i + 1], pts[t_i + 1] - pts[t_i]]]:
					var along: Vector3 = (tt[3] as Vector3).normalized()
					var side: Vector3 = along.cross(tt[2]).normalized()
					var hw := width * 0.5 * (1.0 - pow(tt[0], 1.4) * 0.9)
					var c: Vector3 = tt[1]
					var ridge: Vector3 = (tt[2] as Vector3) * 0.0035 * (1.0 - tt[0])
					var sh: float = tone * lerpf(0.62, 1.0, smoothstep(0.0, 0.7, tt[0]))
					segs.append([c - side * hw, c + ridge, c + side * hw, sh])
				var s0: Array = segs[0]
				var s1: Array = segs[1]
				for q: Array in [[s0[0], s1[0], s1[1], s0[1]], [s0[1], s1[1], s1[2], s0[2]]]:
					var shades := [s0[3], s1[3], s1[3], s0[3]]
					for idx: int in [0, 1, 2, 0, 2, 3]:
						var pp: Vector3 = q[idx]
						var sv: float = shades[idx]
						st.set_color(Color(sv, sv, sv))
						var w: Array = wfn.call(pp)
						st.set_bones(w[0])
						st.set_weights(w[1])
						st.set_uv(Vector2(pp.x, pp.y))
						st.set_uv2(Vector2(pp.z, 4.0))
						st.add_vertex(pp)


## The test dummy: rounded tubes for the body, arms and legs, a ball for a head, plain hands and
## feet, on the same skeleton and weights as the real rider (so it rides, crashes and poses the same).
static func _build_dummy() -> ArrayMesh:
	var am := ArrayMesh.new()
	var w_torso := func(p: Vector3) -> Array: return _w_torso(p)
	var w_head := func(p: Vector3) -> Array: return _w_head(p)
	var st := _begin()
	_part = 4.0
	# torso, rounded at the hips and shoulders, and the neck
	_loft(st, [
		[PEL_Y - 0.15, 0.060, 0.050], [PEL_Y - 0.12, 0.128, 0.098], [PEL_Y - 0.04, 0.140, 0.104],
		[PEL_Y + 0.14, 0.138, 0.100], [SH_Y - 0.06, 0.168, 0.108], [SH_Y + 0.01, 0.160, 0.102],
		[SH_Y + 0.045, 0.110, 0.080], [SH_Y + 0.06, 0.050, 0.046],
	], 24, w_torso)
	_loft(st, [[SH_Y + 0.02, 0.048, 0.046], [NECK_Y + 0.06, 0.044, 0.042]], 14, w_torso)
	for side: float in [-1.0, 1.0]:
		var wa := func(p: Vector3) -> Array: return _w_arm(p, side)
		var wl := func(p: Vector3) -> Array: return _w_leg(p, side)
		var wf := func(p: Vector3) -> Array: return _w_foot(p, side)
		var ax := SH_X * side
		_loft(st, [
			[SH_Y + 0.05, 0.020, 0.020, ax], [SH_Y + 0.035, 0.048, 0.048, ax], [SH_Y - 0.02, 0.052, 0.052, ax],
			[ELB_Y, 0.046, 0.046, ax], [WR_Y + 0.04, 0.040, 0.040, ax], [WR_Y + 0.01, 0.026, 0.026, ax],
		], 16, wa)
		var lx := HIP_X * side * 0.95
		_loft(st, [
			[PEL_Y + 0.02, 0.030, 0.030, lx], [PEL_Y - 0.01, 0.072, 0.074, lx], [PEL_Y - 0.12, 0.074, 0.076, lx],
			[KNEE_Y, 0.062, 0.064, lx], [ANK_Y + 0.08, 0.052, 0.054, lx], [ANK_Y + 0.02, 0.040, 0.042, lx],
		], 16, wl)
		_ellipsoid(st, Vector3(HIP_X * side, ANK_Y - 0.025, -0.045), Vector3(0.046, 0.036, 0.110), wf, 14, 8)
	_commit(am, st, "dummy")
	st = _begin()
	for side: float in [-1.0, 1.0]:
		var wh := func(p: Vector3) -> Array: return _w_hand(p, side)
		_ellipsoid(st, Vector3(SH_X * side, WR_Y - 0.055, -0.01), Vector3(0.036, 0.058, 0.044), wh, 14, 8)
	_commit(am, st, "skin")
	st = _begin()
	_ellipsoid(st, Vector3(0, NECK_Y + 0.17, -0.005), Vector3(0.112, 0.118, 0.112), w_head, 22, 12)
	_commit(am, st, "dummy_head")
	return am


static func _commit(am: ArrayMesh, st: SurfaceTool, key: String) -> void:
	st.index()
	st.generate_normals()
	st.commit(am)
	am.surface_set_material(am.get_surface_count() - 1, mat(key))


static func build_mesh() -> ArrayMesh:
	if _mesh:
		return _mesh
	if dummy:
		_mesh = _build_dummy()
		return _mesh
	var am := ArrayMesh.new()
	var w_torso := func(p: Vector3) -> Array: return _w_torso(p)
	var w_head := func(p: Vector3) -> Array: return _w_head(p)

	# ---------------- shirt: one baggy tee (or a long-sleeve jersey), body + both sleeves
	var top := int(style.get("top_style", 0))
	var long_sleeves := top == 1
	var bottom := int(style.get("bottom_style", 0))
	var armor := int(style.get("armor", 0))
	var shoes := int(style.get("shoe_style", 0))
	var boots: bool = shoes == Garments.BOOTS and Garments.has_shoes(shoes)
	var over: bool = boots and bottom not in SHORTS and int(style.get("boot_fit", 0)) == 1      # trousers over the boots
	var top_fit := int(style.get("top_fit", FIT_DEFAULT))
	var bottom_fit := int(style.get("bottom_fit", FIT_DEFAULT))
	var st := _begin()
	_part = 0.0
	_set_fit(BODY_TORSO, top_fit, 0.16, 1.0, 0.12)        # hem billows, collar stays near the neck
	if top == GarageLook.NO_SHIRT or Garments.has_top(top):
		pass                          # (a modelled one, below)
	elif long_sleeves:
		# fitted race jersey: follows the chest, tapers to the waist and ends at the top of the
		# trousers like the tee (it hung 12 cm lower), just clear of the round seat behind
		_loft(st, [
			[PEL_Y + 0.0, 0.176, 0.140, 0.0, 0.018],
			[PEL_Y + 0.06, 0.168, 0.128, 0.0, 0.010],
			[PEL_Y + 0.14, 0.160, 0.118, 0.0, 0.0],
			[PEL_Y + 0.20, 0.166, 0.122, 0.0, -0.006],
			[PEL_Y + 0.33, 0.180, 0.126, 0.0, -0.010],
			[SH_Y - 0.06, 0.186, 0.120],
			[SH_Y - 0.02, 0.182, 0.116],
			[SH_Y + 0.012, 0.164, 0.104],
			[SH_Y + 0.036, 0.140, 0.094],
			[SH_Y + 0.052, 0.112, 0.080],
			[NECK_Y + 0.005, 0.086, 0.070],
			[NECK_Y + 0.025, 0.066, 0.060],
		], 28, w_torso, Transform3D(), 0.03, 1.3, 3, 0)
	else:
		# Open, flared hem. The two close rows hold a folded edge when lifted.
		_loft(st, [
			[PEL_Y - 0.049, 0.207, 0.152, 0.0, 0.014],
			[PEL_Y - 0.038, 0.207, 0.153, 0.0, 0.014],
			[PEL_Y + 0.0, 0.198, 0.149, 0.0, 0.014],
			[PEL_Y + 0.05, 0.186, 0.142, 0.0, 0.010],
			[PEL_Y + 0.12, 0.186, 0.137, 0.0, 0.002],
			[PEL_Y + 0.20, 0.185, 0.138, 0.0, -0.006],
			[PEL_Y + 0.33, 0.188, 0.134, 0.0, -0.010],
			# shoulders sloping round to the collar (they were a flat shelf into box sleeves)
			[SH_Y - 0.06, 0.194, 0.126],
			[SH_Y - 0.02, 0.188, 0.120],
			[SH_Y + 0.012, 0.170, 0.108],
			[SH_Y + 0.036, 0.144, 0.096],
			[SH_Y + 0.052, 0.116, 0.084],
			[NECK_Y + 0.005, 0.090, 0.074],
			[NECK_Y + 0.025, 0.068, 0.062],
		], 48, w_torso, Transform3D(), 0.039, 1.3, 5, 0, true)
	for s: float in [] if Garments.has_top(top) else [-1.0, 1.0]:
		var ws := func(p: Vector3) -> Array: return _w_arm(p, s)
		# sleeve hangs from the shoulder, roughly along the upper arm
		_part = 1.0
		_set_fit(BODY_ARM, top_fit, 0.10, 0.35, 1.2)
		if long_sleeves:
			_loft(st, [
				# a domed cap, rising into the shoulder's slope (the flat cap made square shoulders)
				[SH_Y + 0.046, 0.022, 0.024, SH_X * s - 0.022 * s, 0.0],
				[SH_Y + 0.036, 0.044, 0.048, SH_X * s - 0.014 * s, 0.0],
				[SH_Y + 0.012, 0.060, 0.064, SH_X * s - 0.005 * s, 0.0],
				[SH_Y - 0.03, 0.066, 0.066, SH_X * s + 0.002 * s, 0.0],
				[SH_Y - 0.08, 0.066, 0.064, SH_X * s + 0.004 * s, 0.0],
				[ELB_Y + 0.04, 0.062, 0.060, SH_X * s, 0.0],
				[ELB_Y - 0.04, 0.062, 0.058, SH_X * s, 0.0],
				[WR_Y + 0.09, 0.051, 0.046, SH_X * s, 0.0],
				[WR_Y + 0.045, 0.046, 0.042, SH_X * s, 0.0],
			], 18, ws, Transform3D(), 0.035, 0.7 + s, 3, 1)
		else:
			_loft(st, [
				# a domed cap, rising into the shoulder's slope (the flat cap made square shoulders)
				[SH_Y + 0.046, 0.022, 0.024, SH_X * s - 0.022 * s, 0.0],
				[SH_Y + 0.036, 0.046, 0.050, SH_X * s - 0.014 * s, 0.0],
				[SH_Y + 0.012, 0.064, 0.068, SH_X * s - 0.005 * s, 0.0],
				[SH_Y - 0.03, 0.075, 0.074, SH_X * s + 0.003 * s, 0.0],
				[SH_Y - 0.08, 0.079, 0.076, SH_X * s + 0.006 * s, 0.0],
				[SH_Y - 0.222, 0.081, 0.076, SH_X * s + 0.008 * s, 0.0],
			], 22, ws, Transform3D(), 0.07, 0.7 + s, 3, 1)
	_set_fit([], FIT_DEFAULT)
	if Garments.has_top(top):
		Garments.add_top(am, top, top_fit, armor == 1 or armor == 3)
	elif top != GarageLook.NO_SHIRT:
		_commit(am, st, "shirt")
	_part = 4.0

	# The baked rider omits the entire trunk. Bridge the collar and waistband
	# using the same normalized pelvis/abdomen/chest weights as the garment.
	st = _begin()
	_loft(st, [
		[0.942, 0.118, 0.081],
		[1.015, 0.136, 0.095],
		[1.105, 0.132, 0.091],
		[1.195, 0.139, 0.096],
		[1.305, 0.152, 0.101, 0.0, -0.003],
		[1.37, 0.156, 0.096, 0.0, -0.004],
		[1.423, 0.149, 0.082],
		[1.452, 0.112, 0.069],
		[1.48, 0.054, 0.049],
		[1.50, 0.046, 0.043],
	], 28, w_torso, Transform3D(), 0.0, 0.0, 2)
	if top == GarageLook.NO_SHIRT:
		# The baked arms end below the deltoids. Blend the shoulder into the
		# chest medially and follow the upper arm toward the sleeve opening.
		_loft(st, [[1.432, 0.09, 0.065], [1.476, 0.063, 0.054],
			[1.52, 0.054, 0.05], [1.566, 0.052, 0.048]], 20, w_torso)
		for side: float in [-1.0, 1.0]:
			var shoulder := func(p: Vector3) -> Array:
				var arm := smoothstep(0.103, 0.17, absf(p.x)) * smoothstep(1.49, 1.387, p.y)
				return _wt([[B.CHEST, 1.0 - arm], [B.UA_L if side < 0 else B.UA_R, arm]])
			_loft(st, [
				[1.493, 0.021, 0.021, 0.105 * side],
				[1.477, 0.089, 0.051, 0.119 * side],
				[1.450, 0.108, 0.069, 0.131 * side],
				[1.414, 0.088, 0.071, 0.161 * side],
				[1.373, 0.061, 0.058, 0.186 * side],
				[1.335, 0.048, 0.046, SH_X * side],
				[1.306, 0.032, 0.033, SH_X * side],
			], 24, shoulder)
	_commit(am, st, "skin")

	# ---------------- skin: neck, arms, face (the MakeHuman body when it is baked, see
	# tools/bake_rider_body.gd; the built-in shapes otherwise)
	var hc := Vector3(0, NECK_Y + 0.185, -0.005)
	if has_body_model():
		# Keep skin under the sewn tops; the legacy hoodie still has its original coverage.
		_add_body(am, 0, "skin", (func(p: Vector3) -> bool: return absf(p.x) > 0.12 and p.y > WR_Y + 0.08 and p.y < SH_Y + 0.1) if top == 3 or (beta_body and top == 1) else Callable(), INF, top != GarageLook.NO_SHIRT)
		if bottom in SHORTS:
			_add_body(am, 1, "skin", Callable(), 0.61 if bottom == 6 else KNEE_Y - 0.065)      # bare shins with shorts
		_add_body(am, 2, "eye")
		_add_body(am, 3, "brow")
	else:
		st = _begin()
		_loft(st, [[SH_Y - 0.02, 0.064, 0.058, 0.0, 0.006], [NECK_Y, 0.057, 0.054, 0.0, 0.006],
			[NECK_Y + 0.10, 0.052, 0.050, 0.0, 0.012]], 16, w_torso)
		for s: float in [-1.0, 1.0]:
			var wa := func(p: Vector3) -> Array: return _w_arm(p, s)
			var cx := SH_X * s
			_loft(st, [
				[SH_Y - 0.005, 0.046, 0.046, cx * 0.92], [SH_Y - 0.04, 0.057, 0.054, cx],
				[SH_Y - 0.10, 0.055, 0.052, cx], [SH_Y - 0.19, 0.048, 0.046, cx],
				[ELB_Y + 0.03, 0.042, 0.041, cx], [ELB_Y - 0.03, 0.043, 0.040, cx],
				[ELB_Y - 0.09, 0.047, 0.041, cx], [WR_Y + 0.08, 0.036, 0.030, cx],
				[WR_Y + 0.03, 0.031, 0.026, cx],
			], 18, wa)
		if bottom in SHORTS:
			# baggy shorts: bare shins (knee to the sock)
			for s: float in [-1.0, 1.0]:
				var wl := func(p: Vector3) -> Array: return _w_leg(p, s)
				var lx := HIP_X * s * 0.95
				_loft(st, [
					[KNEE_Y + 0.06, 0.050, 0.052, lx], [KNEE_Y - 0.04, 0.049, 0.050, lx],
					[KNEE_Y - 0.16, 0.050, 0.050, lx, 0.006], [ANK_Y + 0.16, 0.040, 0.040, lx],
					[ANK_Y + 0.09, 0.036, 0.036, lx],
				], 16, wl)
		# face (head bone): skull, jaw/chin, nose, ears
		_ellipsoid(st, hc, Vector3(0.082, 0.102, 0.094), w_head, 20, 12)
		_ellipsoid(st, hc + Vector3(0, -0.055, -0.035), Vector3(0.062, 0.05, 0.06), w_head, 16, 8)
		_ellipsoid(st, hc + Vector3(0, -0.015, -0.093), Vector3(0.014, 0.024, 0.018), w_head, 10, 6)
		for s: float in [-1.0, 1.0]:
			_ellipsoid(st, hc + Vector3(0.081 * s, -0.01, 0.008), Vector3(0.012, 0.026, 0.018), w_head, 10, 6)
		_commit(am, st, "skin")

	# ---------------- hair (style from the Garage): under the helmet, out at the back and sides
	st = _begin()
	_hair(st, hc, int(style.get("hair_style", 1)), w_head)
	_commit(am, st, "hair")

	# ---------------- trousers: seat + two loose legs
	st = _begin()
	_part = 2.0
	# riding pants: a loose, round seat that fills out behind (the butt), rounding in underneath
	# to the legs; the front stays where it was (the ring centres move back as the back fills out)
	var seat: Array = [[PEL_Y - 0.17, 0.118, 0.090, 0.0, 0.026], [PEL_Y - 0.11, 0.156, 0.124, 0.0, 0.030],
		[PEL_Y - 0.04, 0.164, 0.130, 0.0, 0.028], [PEL_Y + 0.03, 0.160, 0.120, 0.0, 0.016], [PEL_Y + 0.10, 0.148, 0.106, 0.0, 0.002]]
	if bottom == 1:      # baggy jeans: low, roomy seat, sagging a little lower
		seat = [[PEL_Y - 0.19, 0.128, 0.096, 0.0, 0.026], [PEL_Y - 0.12, 0.170, 0.132, 0.0, 0.032],
			[PEL_Y - 0.04, 0.172, 0.134, 0.0, 0.028], [PEL_Y + 0.03, 0.164, 0.122, 0.0, 0.016], [PEL_Y + 0.10, 0.150, 0.108, 0.0, 0.002]]
	elif bottom == 2:    # work pants: relaxed, stiff canvas (a little less round)
		seat = [[PEL_Y - 0.17, 0.122, 0.092, 0.0, 0.024], [PEL_Y - 0.11, 0.160, 0.124, 0.0, 0.028],
			[PEL_Y - 0.04, 0.166, 0.128, 0.0, 0.026], [PEL_Y + 0.03, 0.160, 0.118, 0.0, 0.014], [PEL_Y + 0.10, 0.148, 0.106, 0.0, 0.002]]
	# (shorts use the riding pants' seat)
	_set_fit(BODY_SEAT, bottom_fit, 0.13, 0.9, 0.75)
	if not Garments.has_bottom(bottom):
		# End the hidden seat extension at the same waist as the baked trousers.
		seat[-2][0] = PEL_Y + 0.005
		seat[-1][0] = PEL_Y + 0.044
		_loft(st, seat, 24, w_torso)
	_set_fit(BODY_LEG, bottom_fit, 0.20, 0.65, 1.2)       # legs flare out toward the hem
	for s: float in [] if Garments.has_bottom(bottom) else [-1.0, 1.0]:
		var wl := func(p: Vector3) -> Array: return _w_leg(p, s)
		_part = 3.0
		var cx := HIP_X * s * 0.95
		match bottom:
			1:   # super-wide jeans: straight down from the hip, bell at the hem, stacked over the shoes
				_loft(st, [
					[PEL_Y + 0.0, 0.074, 0.080, cx * 0.85], [PEL_Y - 0.09, 0.108, 0.110, cx],
					[PEL_Y - 0.26, 0.110, 0.108, cx], [KNEE_Y + 0.04, 0.110, 0.106, cx],
					[KNEE_Y - 0.08, 0.114, 0.110, cx], [ANK_Y + 0.14, 0.120, 0.116, cx],
					[ANK_Y + 0.04, 0.125, 0.121, cx], [ANK_Y - 0.03, 0.129, 0.125, cx, 0.006],
					[ANK_Y - 0.055, 0.127, 0.123, cx, 0.008],
				], 26, wl, Transform3D(), 0.075, 2.1 + s)
			2:   # work pants: stiff canvas, straight relaxed leg
				_loft(st, [
					[PEL_Y + 0.01, 0.070, 0.076, cx * 0.85], [PEL_Y - 0.06, 0.095, 0.098, cx],
					[PEL_Y - 0.22, 0.091, 0.092, cx], [KNEE_Y + 0.04, 0.088, 0.089, cx],
					[KNEE_Y - 0.05, 0.088, 0.089, cx], [KNEE_Y - 0.20, 0.086, 0.087, cx],
					[ANK_Y + 0.08, 0.087, 0.089, cx], [ANK_Y + 0.0, 0.089, 0.091, cx],
					[ANK_Y - 0.035, 0.089, 0.091, cx],
				], 22, wl, Transform3D(), 0.03, 2.1 + s)
			3:   # baggy shorts to just below the knee
				_loft(st, [
					[PEL_Y + 0.01, 0.070, 0.076, cx * 0.85], [PEL_Y - 0.06, 0.098, 0.100, cx],
					[PEL_Y - 0.22, 0.097, 0.097, cx], [KNEE_Y + 0.06, 0.096, 0.096, cx],
					[KNEE_Y - 0.03, 0.097, 0.097, cx], [KNEE_Y - 0.075, 0.098, 0.098, cx],
				], 22, wl, Transform3D(), 0.05, 2.1 + s, 3, 1)
			_:   # riding pants: baggy, nearly straight down to the shoe (the reference clips)
				_loft(st, [
					[PEL_Y + 0.01, 0.074, 0.080, cx * 0.85], [PEL_Y - 0.07, 0.102, 0.106, cx],
					[PEL_Y - 0.22, 0.100, 0.100, cx], [KNEE_Y + 0.04, 0.094, 0.094, cx],
					[KNEE_Y - 0.05, 0.093, 0.093, cx], [KNEE_Y - 0.20, 0.090, 0.090, cx],
					[ANK_Y + 0.10, 0.088, 0.090, cx], [ANK_Y + 0.02, 0.090, 0.093, cx],
					[ANK_Y - 0.02, 0.091, 0.094, cx],
				], 22, wl, Transform3D(), 0.05, 2.1 + s)
	_set_fit([], FIT_DEFAULT)
	var legs := ArrayMesh.new()
	if Garments.has_bottom(bottom):
		Garments.add_bottom(legs, bottom, bottom_fit, over)
	else:
		_commit(legs, st, "pants")
	var arr := legs.surface_get_arrays(0)
	if beta_body:
		arr = preload("res://scripts/rider_hips.gd").new().build(arr, bottom, bottom_fit)
	elif Garments.has_top(top):
		arr[Mesh.ARRAY_VERTEX] = Garments.under(arr[Mesh.ARRAY_VERTEX])
	if boots:
		arr[Mesh.ARRAY_VERTEX] = Garments.over(arr) if over else Garments.tucked(arr)
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(am.get_surface_count() - 1, mat("pants"))
	if Garments.has_bottom(bottom) and not beta_body:
		# The baked cuts narrow under the shirt. Finish the waist around the
		# actual torso so the skin can't poke through the centre of the belt.
		_part = 2.0
		var band := _begin()
		_loft(band, [
			[0.923, 0.134, 0.095, 0.0, 0.012],
			[0.976, 0.148, 0.111, 0.0, 0.011],
			[1.035, 0.154, 0.117, 0.0, 0.012],
			[1.046, 0.148, 0.110, 0.0, 0.008],
		], 32, w_torso, Transform3D(), 0.0, 0.0, 2, 0)
		_commit(am, band, "pants")
	_part = 4.0

	# ---------------- socks (shorts)
	if bottom in SHORTS and not boots:
		st = _begin()
		for s: float in [-1.0, 1.0]:
			var wl := func(p: Vector3) -> Array: return _w_leg(p, s)
			var lx := HIP_X * s * 0.95
			_loft(st, [[ANK_Y + 0.12, 0.041, 0.041, lx], [ANK_Y + 0.05, 0.039, 0.040, lx], [ANK_Y - 0.01, 0.040, 0.044, lx]], 16, wl)
		_commit(am, st, "sock")

	# ---------------- armour: moto chest protector, knee pads
	if armor == 1 or armor == 3:
		_chest_protector(am, w_torso)
	if (armor == 2 or armor == 3) and bottom in [0, 3, 4, 6]:
		_knee_pads(am, bottom)

	# ---------------- shoes + soles; gloves
	st = _begin()
	var st_cuff := _begin()
	var st_sole := _begin()
	var st_shoe := _begin()
	for s: float in [-1.0, 1.0]:
		var wf := func(p: Vector3) -> Array: return _w_foot(p, s)
		# loft runs heel -> toe along -Z; local z of a ring maps to world +Y
		var xf := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(HIP_X * s, ANK_Y, 0.0))
		_loft(st_shoe, [
			[-0.095, 0.030, 0.026, 0.0, -0.030], [-0.08, 0.046, 0.050, 0.0, -0.012],
			[-0.01, 0.052, 0.058, 0.0, -0.006], [0.07, 0.052, 0.042, 0.0, -0.024],
			[0.14, 0.048, 0.030, 0.0, -0.034], [0.185, 0.030, 0.018, 0.0, -0.043],
		], 18, wf, xf)
		_loft(st_sole, [
			[-0.10, 0.040, 0.008, 0.0, -0.057], [-0.08, 0.050, 0.010, 0.0, -0.058],
			[0.14, 0.052, 0.010, 0.0, -0.058], [0.195, 0.034, 0.008, 0.0, -0.053],
		], 16, wf, xf)
		if not has_hands_model():
			_glove(st, st_cuff, s)
	if has_hands_model():
		_add_hands(am)
	else:
		_commit(am, st, "glove")
	if Garments.has_shoes(shoes):
		Garments.add_shoes(am, shoes, over)
	else:
		_commit(am, st_sole, "sole")
		_commit(am, st_shoe, "shoe")

	# ---------------- helmet: shell, black centre stripe, visor; goggles
	var r := 0.12
	var hh := Vector3(0, NECK_Y + 0.19, 0.008)
	var model := has_helmet_model()
	var beanie := wears_beanie()
	if beanie:
		_beanie(am, hc, int(style.get("helmet", 0)) == 3, w_head, int(style.get("beanie_cuff", 1)) != 0)
	elif not model:
		_half_shell(am, hh, r, w_head)
	st = _begin()
	# MX goggles (built ones only when the goggles model is missing): one wrap-around frame
	# following the face, a single wide lens with a nose cut-out, and the strap
	var ey := hc.y + 0.004
	var st_lens := _begin()
	var fallback := not has_goggles_model() and not beanie and bool(style.get("goggles_on", 1))
	if fallback:
		_goggles(st, st_lens, Vector3(0, ey, hc.z + 0.004), w_head)
	if not model and fallback:
		_loft(st, [[ey - 0.017, 0.088, 0.099, 0.0, hc.z + 0.006], [ey + 0.017, 0.088, 0.099, 0.0, hc.z + 0.006]], 24, w_head, Transform3D(), 0.0, 0.0, 1, 0)
	if fallback:
		_commit(am, st, "stripe")
		_commit(am, st_lens, "lens")
	_mesh = am
	return am
