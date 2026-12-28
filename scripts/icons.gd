class_name Icons
extends RefCounted
## Small UI icons drawn as SVG and rasterised once at runtime (Image.load_svg_from_string),
## so they look the same everywhere. The UI font (Open Sans) has no symbol glyphs like
## ♥ ▶ ● →; on the web there is no system fallback font, so those showed as boxes.
## Icons are white: tint them with modulate or a Button's icon colour.
##
##   Icons.tex("heart")                 a Texture2D for Button.icon etc.
##   Icons.rect("dot", 10, GREEN)       a TextureRect to put in a row
##   Icons.stats([["heart", "3"], ["download", "12"]])   icon + number pairs in one row

const STROKE := 'fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"'
const SVG := {
	"heart": '<path d="M12 20.5 4.6 13.3A4.9 4.9 0 0 1 12 6.6a4.9 4.9 0 0 1 7.4 6.7Z" fill="#fff"/>',
	"heart_outline": '<path d="M12 20.5 4.6 13.3A4.9 4.9 0 0 1 12 6.6a4.9 4.9 0 0 1 7.4 6.7Z" %s/>',
	"download": '<path d="M12 4v11M7 10.5l5 5 5-5M5 20h14" %s/>',
	"chevron_right": '<path d="M9 5l7 7-7 7" %s/>',
	"chevron_down": '<path d="M5 9l7 7 7-7" %s/>',
	"chevron_left": '<path d="M15 5l-7 7 7 7" %s/>',
	"arrow_right": '<path d="M4 12h15M13 6l6 6-6 6" %s/>',
	"dot": '<circle cx="12" cy="12" r="9" fill="#fff"/>',
	"undo": '<path d="M9 4.5 4.5 9 9 13.5M4.5 9H14a5.5 5.5 0 0 1 0 11H8" %s/>',
	"check": '<path d="M4.5 12.5l5 5L19.5 7" %s/>',
	"play": '<path d="M7 4.5v15l12.5-7.5Z" fill="#fff"/>',
	"pause": '<rect x="5.5" y="4.5" width="4.5" height="15" rx="1" fill="#fff"/><rect x="14" y="4.5" width="4.5" height="15" rx="1" fill="#fff"/>',
	"scrub": '<path d="M3 12l6-6v12ZM21 12l-6-6v12Z" fill="#fff"/>',
	"menu": '<path d="M4 6.5h16M4 12h16M4 17.5h16" %s/>',
	"user": '<circle cx="12" cy="8" r="4" fill="#fff"/><path d="M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7Z" fill="#fff"/>',
	"pencil": '<path d="M4 20l1-4.5L16 4.5l3.5 3.5-11 11ZM14 7l3 3" %s/>',
}

static var _cache := {}


## The icon as a texture, rasterised at `px` pixels (cached per name and size).
static func tex(name: String, px := 32) -> Texture2D:
	var key := "%s@%d" % [name, px]
	if _cache.has(key):
		return _cache[key]
	var body: String = SVG.get(name, SVG["dot"])
	if body.contains("%s"):
		body = body % STROKE
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">%s</svg>' % body
	var img := Image.new()
	if img.load_svg_from_string(svg, px / 24.0) != OK:
		img = Image.create(px, px, false, Image.FORMAT_RGBA8)
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


## A fixed-size icon for a row of controls.
static func rect(name: String, px := 16, color := Color.WHITE) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex(name, px * 2)
	r.custom_minimum_size = Vector2(px, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.modulate = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Put an icon on a button, sized for its text.
static func on_button(b: Button, name: String, px := 16) -> void:
	b.icon = tex(name, px * 2)
	b.add_theme_constant_override("icon_max_width", px)
	b.expand_icon = false


## "icon number" pairs in one row, e.g. likes and downloads: [[icon, text], ...].
static func stats(pairs: Array, size := 12, color := Color(1, 1, 1, 0.55)) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in pairs.size():
		if i > 0:
			var gap := Control.new()
			gap.custom_minimum_size.x = 8
			h.add_child(gap)
		var p: Array = pairs[i]
		if str(p[0]) != "":
			h.add_child(rect(p[0], size, color))
		var l := Label.new()
		l.text = str(p[1])
		l.add_theme_font_size_override("font_size", size)
		l.add_theme_color_override("font_color", color)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(l)
	return h
