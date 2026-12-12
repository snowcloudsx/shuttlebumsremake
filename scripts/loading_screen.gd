class_name LoadingScreen
extends CanvasLayer
## Startup loading screen (desktop and web): the game builds the world in steps (Main._ready)
## and this shows which step is running and how far along it is. Main waits a frame after each
## step() so the screen gets drawn between the heavy steps.
##
## A full-screen picture of the map being loaded (assets/loading/<map key>.jpg, made with the
## --loading-shots dev tour) drifts slowly in; the map's name and a line about it sit bottom left,
## a riding tip changes every few seconds bottom right, and the progress runs along the bottom.

const BAR_H := 6.0
const MARGIN := 72.0
const TIP_TIME := 5.0
const DRIFT := 0.06            # the picture zooms in by this much over DRIFT_TIME
const DRIFT_TIME := 20.0

## One line about each map, by Terrain.STYLE_NAMES order.
const TAGLINES := {
	"Green Hills": "Rolling grass, soft dirt and wide open lines.",
	"Ridgelands": "High ridges and long, fast descents.",
	"Badlands": "Pale clay ridges and loose, dusty lines.",
	"Forest": "Tight trails through the trees, down past the lake.",
}

const TIPS := [
	"Hold Space to load up before a lip, let go at the top to pop.",
	"Up and Down arrows shift your weight forward and back, in the air too.",
	"Left and Right arrows (or Q and E) whip the bike sideways in the air.",
	"Press R to get back on the trail.",
	"V changes the camera.",
	"B opens the Trail Workshop: dig, build jumps and shape your own lines.",
	"Hold G to pick where your run starts.",
	"Lean the bike into a berm and keep your speed through the turn.",
	"Land with both wheels together and the bike pointing down the slope.",
	"After a run, open the replay to cut a video with transitions and titles.",
	"Settings > Riding > Legacy turning brings back the older handling.",
	"Share your trails in Community Maps, or ride someone else's.",
]

var _root: Control
var _pic: TextureRect
var _step: Label
var _pct: Label
var _fill: ColorRect
var _track: ColorRect
var _tip: Label
var _done := 0.0
var _t := 0.0
var _tip_i := 0
var _tip_t := 0.0


func _init(map_name: String) -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_tip_i = randi() % TIPS.size()

	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0.035, 0.028, 0.022)
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.clip_contents = true
	add_child(_root)

	# the map's picture, covering the screen
	var key := _map_key(map_name)
	var path := "res://assets/loading/%s.jpg" % key
	if key != "" and ResourceLoader.exists(path):
		_pic = TextureRect.new()
		_pic.texture = load(path)
		_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(_pic)

	# shade: darker toward the bottom (text) and a little all over
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([Color(0, 0, 0, 0.15), Color(0, 0, 0, 0.25), Color(0, 0, 0, 0.88)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 256
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)

	# bottom left: the game, the map and a line about it
	var info := VBoxContainer.new()
	info.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	info.offset_left = MARGIN
	info.offset_bottom = -MARGIN - 64.0
	info.add_theme_constant_override("separation", 0)
	_root.add_child(info)
	var game := UiStyle.label(str(ProjectSettings.get_setting("application/config/name", "")).to_upper(), 26, UiStyle.ORANGE)
	game.add_theme_font_override("font", UiStyle.bold_font())
	info.add_child(game)
	var map := UiStyle.heading(map_name.to_upper(), 104)
	info.add_child(map)
	var line := UiStyle.label(str(TAGLINES.get(map_name, "")), 26, UiStyle.TEXT)
	info.add_child(line)

	# bottom right: a riding tip in a small box
	var tip_panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.028, 0.022, 0.72)
	sb.border_width_left = 3            # a clay accent down the left edge only
	sb.border_color = UiStyle.ORANGE
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	tip_panel.add_theme_stylebox_override("panel", sb)
	tip_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	tip_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tip_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	tip_panel.offset_right = -MARGIN
	tip_panel.offset_bottom = -MARGIN - 64.0
	tip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tip_panel)
	var tip_box := VBoxContainer.new()
	tip_box.add_theme_constant_override("separation", 2)
	tip_panel.add_child(tip_box)
	var tip_head := UiStyle.label("TIP", 14, UiStyle.ORANGE)
	tip_head.add_theme_font_override("font", UiStyle.bold_font())
	tip_box.add_child(tip_head)
	_tip = UiStyle.label(TIPS[_tip_i], 17, UiStyle.TEXT)
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.custom_minimum_size = Vector2(340, 0)
	tip_box.add_child(_tip)

	# along the bottom: what's loading, how far, and the bar
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_left = MARGIN
	row.offset_right = -MARGIN
	row.offset_top = -MARGIN + 4.0
	row.offset_bottom = -MARGIN + 34.0
	_root.add_child(row)
	_step = UiStyle.label("Starting", 22, UiStyle.DIM)
	_step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_step)
	_pct = UiStyle.label("0%", 22, UiStyle.TEXT)
	_pct.add_theme_font_override("font", UiStyle.bold_font())
	row.add_child(_pct)
	_track = ColorRect.new()
	_track.color = Color(1, 1, 1, 0.12)
	_track.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_track.offset_left = MARGIN
	_track.offset_right = -MARGIN
	_track.offset_top = -MARGIN + 40.0
	_track.offset_bottom = -MARGIN + 40.0 + BAR_H
	_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_track)
	_fill = ColorRect.new()
	_fill.color = UiStyle.ORANGE
	_fill.size = Vector2(0, BAR_H)
	_track.add_child(_fill)


static func _map_key(map_name: String) -> String:
	var i := Terrain.STYLE_NAMES.find(map_name)
	return Terrain.STYLE_KEYS[i] if i >= 0 else ""


## Shows what is being loaded now and how much is done (0..1, of the whole start-up).
func step(text: String, done: float) -> void:
	_done = clampf(maxf(done, _done), 0.0, 1.0)
	_step.text = text
	_pct.text = "%d%%" % roundi(_done * 100.0)
	_fill.size.x = _track.size.x * _done


func _process(delta: float) -> void:
	_t += delta
	_fill.size.x = _track.size.x * _done
	if _pic:
		var k := 1.0 + DRIFT * smoothstep(0.0, DRIFT_TIME, _t)
		_pic.pivot_offset = _pic.size * 0.5
		_pic.scale = Vector2(k, k)
	_tip_t += delta
	if _tip_t > TIP_TIME:
		_tip_t = 0.0
		_tip_i = (_tip_i + 1) % TIPS.size()
		_tip.text = TIPS[_tip_i]
	# the tip fades in after each change
	_tip.modulate.a = smoothstep(0.0, 0.4, _tip_t) if _t > 0.5 else 1.0


## Fills the bar, then fades out and frees itself.
func finish() -> void:
	step("Ready", 1.0)
	var tw := create_tween()
	tw.tween_interval(0.08)
	tw.tween_property(_root, "modulate:a", 0.0, 0.35)
	tw.tween_callback(queue_free)
