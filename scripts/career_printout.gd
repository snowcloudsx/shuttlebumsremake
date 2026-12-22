class_name CareerPrintout
extends Node
## The sheet stapled behind the notice (career/chapter2_location_tag.md, beat 6): a printed still of
## the bike over the brook with the tape's counter in its corner, your handle, your caption and the
## tag. If you took the tag off or the post down, it's somebody else's repost, from before you did.

const PX := Vector2i(1024, 1195)

var career: Career
var _vp: SubViewport


func _init(c: Career) -> void:
	career = c
	name = "CareerPrintout"


func _ready() -> void:
	_vp = SubViewport.new()
	_vp.size = PX
	_vp.disable_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_vp)
	_draw_sheet()


func hang(paper: MeshInstance3D) -> void:
	await RenderingServer.frame_post_draw
	var img := _vp.get_texture().get_image()
	if img == null:
		return
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.9
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if is_instance_valid(paper):
		paper.material_override = m


func _draw_sheet() -> void:
	var paper := ColorRect.new()
	paper.color = Color("#e9e7de")
	paper.size = Vector2(PX)
	_vp.add_child(paper)
	var i := career.posts.size() - 1
	var post: Dictionary = career.posts[i] if i >= 0 else {"caption": "", "tag": CareerStory.LOCATION}
	var state := career.post_state(i) if i >= 0 else "up"
	var theirs := state != "up"
	# ---- the still, printed by an office printer: grey-ish, banded, the counter soft in the corner
	var pic := TextureRect.new()
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.position = Vector2(72, 78)
	pic.size = Vector2(880, 660)
	pic.clip_contents = true
	var img := Image.load_from_file(CareerClip.BROOK) if FileAccess.file_exists(CareerClip.BROOK) else null
	if img == null and i >= 0:                       # (no tape: the post's own picture, half way)
		var own := CareerClip.frames(int(str(post.get("clip", "-1"))))
		if not own.is_empty():
			img = own[own.size() / 2].get_image()
	if img == null:                                  # (nobody filmed it: a chapter skipped through)
		img = Image.create(8, 6, false, Image.FORMAT_RGB8)
		img.fill(Color("#6d7466"))
	pic.texture = ImageTexture.create_from_image(img)
	pic.material = CareerCamcorder.tape_material(1.0, 1.0)
	_vp.add_child(pic)
	for blur in [[Vector2(3, 2), 0.35], [Vector2(-2, 1), 0.35], [Vector2.ZERO, 0.75]]:      # copied and copied again
		var c := _line(CareerCamcorder.code(float(Career.flag("tape_at", 3741.0))), 44, Color(0.93, 0.94, 0.90, blur[1]), load("res://assets/fonts/BarlowCondensed-Bold.ttf"))
		c.position = Vector2(108, 662) + blur[0]
	var bands := ColorRect.new()
	bands.position = pic.position
	bands.size = pic.size
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = "shader_type canvas_item; void fragment() { float b = step(0.93, fract(UV.y * 21.0)); COLOR = vec4(vec3(0.92), 0.10 * b + 0.10); }"
	bands.material = sm
	_vp.add_child(bands)
	# ---- under it, in a state employee's font
	var serif := SystemFont.new()
	serif.font_names = PackedStringArray(["Times New Roman", "Liberation Serif", "Tinos", "serif"])
	var ink := Color("#1c1b1d")
	var who := "newengland.dirt" if theirs else career.handle
	var cap := "arden falls?? anyone know this spot" if theirs else str(post.get("caption", ""))
	_line(who + ("     April 5" if theirs else ""), 50, ink, serif).position = Vector2(74, 780)
	if cap.strip_edges() != "":
		var l := _line(cap, 46, ink, serif)
		l.position = Vector2(74, 862)
		l.size = Vector2(878, 170)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:                                            # a blank line where it goes
		var rule := ColorRect.new()
		rule.color = Color(ink, 0.8)
		rule.position = Vector2(74, 916)
		rule.size = Vector2(878, 2)
		_vp.add_child(rule)
	_line(CareerStory.LOCATION, 50, ink, serif).position = Vector2(74, 1080)


func _line(t: String, px: int, c: Color, f: Font) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", c)
	_vp.add_child(l)
	return l
