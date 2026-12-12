class_name LoadingScreen
extends CanvasLayer
## Startup loading screen (desktop and web): the game builds the world in steps (Main._ready)
## and this shows which step is running and how far along it is. Main waits a frame after each
## step() so the screen gets drawn between the heavy steps.

const BAR_W := 680.0
const BAR_H := 8.0

var _step: Label
var _pct: Label
var _fill: ColorRect
var _glow: ColorRect
var _done := 0.0
var _t := 0.0


func _init(map_name: String) -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.028, 0.022)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	col.custom_minimum_size = Vector2(BAR_W, 0)
	col.add_theme_constant_override("separation", 6)
	bg.add_child(col)

	var title := UiStyle.heading(str(ProjectSettings.get_setting("application/config/name", "")).to_upper(), 120)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var map := UiStyle.label(map_name.to_upper(), 28, UiStyle.ORANGE)
	map.add_theme_font_override("font", UiStyle.bold_font())
	map.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(map)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 48)
	col.add_child(gap)

	# step text on the left, percentage on the right, the bar underneath
	var row := HBoxContainer.new()
	col.add_child(row)
	_step = UiStyle.label("Starting", 26, UiStyle.TEXT)
	_step.add_theme_font_override("font", UiStyle.bold_font())
	_step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_step)
	_pct = UiStyle.label("0%", 26, UiStyle.DIM)
	_pct.add_theme_font_override("font", UiStyle.bold_font())
	row.add_child(_pct)

	var track := ColorRect.new()
	track.color = Color(1, 1, 1, 0.08)
	track.custom_minimum_size = Vector2(BAR_W, BAR_H)
	track.clip_contents = true
	col.add_child(track)
	_fill = ColorRect.new()
	_fill.color = UiStyle.ORANGE
	_fill.size = Vector2(0, BAR_H)
	track.add_child(_fill)
	# a soft highlight running along the filled part (shows it's alive between steps)
	_glow = ColorRect.new()
	_glow.color = Color(1, 0.85, 0.65, 0.35)
	_glow.size = Vector2(60, BAR_H)
	track.add_child(_glow)


## Shows what is being loaded now and how much is done (0..1, of the whole start-up).
func step(text: String, done: float) -> void:
	_done = clampf(maxf(done, _done), 0.0, 1.0)
	_step.text = text
	_pct.text = "%d%%" % roundi(_done * 100.0)
	_fill.size.x = BAR_W * _done
	_glow.position.x = fmod(_t * 380.0, maxf(_fill.size.x, 1.0) + 60.0) - 60.0


func _process(delta: float) -> void:
	_t += delta
	_glow.position.x = fmod(_t * 380.0, maxf(_fill.size.x, 1.0) + 60.0) - 60.0
	_glow.visible = _fill.size.x > 8.0


## Fills the bar, then fades out and frees itself.
func finish() -> void:
	step("Ready", 1.0)
	var bg := get_child(0) as CanvasItem
	var tw := create_tween()
	tw.tween_interval(0.08)
	tw.tween_property(bg, "modulate:a", 0.0, 0.35)
	tw.tween_callback(queue_free)
