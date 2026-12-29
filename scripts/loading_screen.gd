class_name LoadingScreen
extends CanvasLayer
## Startup loading screen (desktop and web): the game builds the world in steps (Main._ready)
## and this shows which step is running and how far along it is. Main waits a frame after each
## step() so the screen gets drawn between the heavy steps.
##
## Kept plain: pictures of the ground being loaded (assets/loading/<key>.jpg and <key>_2.jpg, made
## with the --loading-shots dev tour), slowly pushed in on and crossfaded between; the map's name,
## a line about it and one line of progress bottom left; a riding tip as dim text bottom right;
## and a thin bar along the very bottom. A downloaded community map shows its own name.

const BAR_H := 3.0
const MARGIN := 56.0
const TIP_TIME := 6.0
const PIC_TIME := 7.0           # s on each picture
const PIC_FADE := 1.4           # s crossfading to the next
const PUSH := 0.07              # how far each picture slowly zooms in over its time

## The line under the map's name, by picture key.
const TAGLINES := {
	"green_hills": "Rolling grass hills and room to build",
	"ridgelands": "Long ridgelines and big views",
	"badlands": "Bare clay ridges in the desert",
	"forest": "Pine forest, a lake and a jump line",
	"arden_falls": "Vermont, mud season",
	"virgin": "Steep desert ridges from real terrain data",
	"ten_stitches": "Double black, top to bottom: rocks, roots and a slab",
	"flat_grass": "Level grass, nothing on it: build your own trails",
}

const TIPS := [
	"Hold {pop|Space} to load up before a lip, let go at the top to pop.",
	"{lean_forward|Up} and {lean_back|Down} shift your weight forward and back, in the air too.",
	"{whip_left|Left} and {whip_right|Right} (or {whip_q|Q} and {whip_e|E}) whip the bike sideways in the air.",
	"Press {reset|R} to get back on the trail.",
	"{key:camera_cycle|V} changes the camera. On a controller, tap {pad:rewind|D-pad left}.",
	"Crashed, or missed the line? Hold {rewind|Backspace} to go back, and let go to ride from there.",
	"Motorbikes: hold {sit|C} to sit down in a smooth turn. Stand up again for rough ground and jumps.",
	"Motorbikes: {gear_up|X} is a gear up and {gear_down|Z} a gear down, in the air too. When the revs meet in the middle, change up.",
	"{build_toggle|B} opens the Trail Workshop: dig, build jumps and shape your own lines.",
	"Keep {reset|R} held down to pick where your run starts.",
	"Lean the bike into a berm and keep your speed through the turn.",
	"Land with both wheels together and the bike pointing down the slope.",
	"After a run, open the replay to cut a video with transitions and titles.",
	"Settings > Riding > Handling > More options > Classic steering brings back the older handling.",
	"Share your trails in Community Maps, or ride someone else's.",
]

static var up := false            # one is over the game right now
var _root: Control
var _progress: Label
var _tip: Label
var _fill: ColorRect
var _text := "starting"
var _done := 0.0
var _t := 0.0
var _tip_i := 0
var _tip_t := 0.0
var _pics: Array[TextureRect] = []
var _pic_i := 0
var _pic_t := 0.0


## community_name: a downloaded community map's name ("" for the plain ground); style: which ground
## (Terrain.Style), for the picture and the name when there's no community name.
func _init(community_name: String, style: int) -> void:
	var virgin := community_name == "" and Projects.on_virgin()
	var tut := community_name == "" and Projects.on_tutorial()
	var flat := community_name == "" and Projects.on_flat_grass()
	var stitches := community_name == "" and Projects.on_stitches()
	var map_name := community_name if community_name != "" else TenStitches.TITLE if stitches else \
		("Virgin Ridges" if virgin else ("Tutorial course" if tut else ("Flat Grass" if flat else str(Terrain.STYLE_NAMES[style]))))
	var key: String = "ten_stitches" if stitches else "virgin" if virgin else ("flat_grass" if flat else Terrain.STYLE_KEYS[style])
	if Terrain.career_map != "":
		map_name = "Arden Falls"
		key = "arden_falls"
	up = true
	tree_exiting.connect(func() -> void: up = false)
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_tip_i = randi() % TIPS.size()

	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0.035, 0.028, 0.022)
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.clip_contents = true
	add_child(_root)

	for path: String in ["res://assets/loading/%s.jpg" % key, "res://assets/loading/%s_2.jpg" % key]:
		if ResourceLoader.exists(path):
			var pic := TextureRect.new()
			pic.texture = load(path)
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			pic.set_anchors_preset(Control.PRESET_FULL_RECT)
			pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pic.modulate.a = 1.0 if _pics.is_empty() else 0.0
			_root.add_child(pic)
			_pics.append(pic)
	if not _pics.is_empty():
		_pic_i = randi() % _pics.size()       # (start on either)
		for i in _pics.size():
			_pics[i].modulate.a = 1.0 if i == _pic_i else 0.0
		_root.move_child(_pics[_pic_i], _pics.size() - 1)

	# only the bottom is shaded, so the text reads
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	g.colors = PackedColorArray([Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.12), Color(0, 0, 0, 0.75)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 256
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)

	# bottom left: the map, then what's loading
	var info := VBoxContainer.new()
	info.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	info.offset_left = MARGIN
	info.offset_bottom = -MARGIN + 12.0
	info.add_theme_constant_override("separation", 4)
	_root.add_child(info)
	if community_name != "":
		info.add_child(UiStyle.label("community map", 15, UiStyle.DIM))
	var title := UiStyle.heading(map_name, 44)
	info.add_child(title)
	var line: String = "Learn every move, one step at a time" if tut else str(TAGLINES.get(key, ""))
	if key == "arden_falls" and CareerSeason._wanted() == "dry":      # (chapter 2: the mud's gone)
		line = "Vermont"
	if community_name == "" and line != "":
		info.add_child(UiStyle.label(line, 17, Color(UiStyle.TEXT, 0.78)))
	_progress = UiStyle.label("", 15, UiStyle.DIM)
	info.add_child(_progress)

	# bottom right: a tip, just text
	_tip = UiStyle.label(Keybinds.fill(TIPS[_tip_i]), 15, UiStyle.DIM)
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_tip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_tip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_tip.offset_right = -MARGIN
	_tip.offset_bottom = -MARGIN + 12.0
	_root.add_child(_tip)

	# a thin bar along the bottom edge
	_fill = ColorRect.new()
	_fill.color = UiStyle.ACCENT
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fill)
	_show()


## Shows what is being loaded now and how much is done (0..1, of the whole start-up).
func step(text: String, done: float) -> void:
	_done = clampf(maxf(done, _done), 0.0, 1.0)
	_text = text.to_lower()
	_show()


func _show() -> void:
	_progress.text = "%s  %d%%" % [_text, roundi(_done * 100.0)]


func _process(delta: float) -> void:
	_t += delta
	_move_pictures(delta)
	_fill.position = Vector2(0, _root.size.y - BAR_H)
	_fill.size = Vector2(_root.size.x * _done, BAR_H)
	_tip_t += delta
	if _tip_t > TIP_TIME:
		_tip_t = 0.0
		_tip_i = (_tip_i + 1) % TIPS.size()
		_tip.text = Keybinds.fill(TIPS[_tip_i])
	_tip.modulate.a = smoothstep(0.0, 0.4, _tip_t) if _t > 0.5 else 1.0


## Each picture creeps in from its middle over its time on screen (a little past it, so the
## crossfade keeps moving), then the next fades in over it.
func _move_pictures(delta: float) -> void:
	if _pics.is_empty():
		return
	_pic_t += delta
	if _pics.size() > 1 and _pic_t >= PIC_TIME:
		_pic_t -= PIC_TIME
		_pic_i = (_pic_i + 1) % _pics.size()
		var next := _pics[_pic_i]
		next.modulate.a = 0.0
		next.set_meta("t", 0.0)
		_root.move_child(next, _pics.size() - 1)      # (over the other, under the shade and text)
		create_tween().tween_property(next, "modulate:a", 1.0, PIC_FADE)
	for pic in _pics:
		var pt: float = float(pic.get_meta("t", 0.0)) + delta
		pic.set_meta("t", pt)
		pic.pivot_offset = pic.size * 0.5
		pic.scale = Vector2.ONE * (1.0 + PUSH * clampf(pt / (PIC_TIME + PIC_FADE), 0.0, 1.0))


## Fills the bar, then fades out and frees itself.
func finish() -> void:
	step("Ready", 1.0)
	var tw := create_tween()
	tw.tween_interval(0.08)
	tw.tween_property(_root, "modulate:a", 0.0, 0.35)
	tw.tween_callback(queue_free)
