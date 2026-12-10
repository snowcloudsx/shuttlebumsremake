extends Control
## The little moss-green arrow that sits left of the focused (or hovered) menu button, so you
## always see which one Enter / (A) will press. Add one to a menu; it only points at buttons
## inside that menu (its parent).

const SIZE := 9.0


func _ready() -> void:
	top_level = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 10


func _process(_delta: float) -> void:
	var menu := get_parent() as Control
	var target: Control = null
	if menu and menu.is_visible_in_tree():
		var vp := get_viewport()
		for c: Control in [vp.gui_get_hovered_control(), vp.gui_get_focus_owner()]:
			if c is BaseButton and c.is_visible_in_tree() and menu.is_ancestor_of(c) and not (c as BaseButton).disabled:
				target = c
				break
	visible = target != null
	if target:
		var r := target.get_global_rect()
		global_position = Vector2(r.position.x - SIZE * 1.7, r.position.y + r.size.y * 0.5)
		queue_redraw()


func _draw() -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(0, -SIZE), Vector2(SIZE * 1.15, 0), Vector2(0, SIZE)]),
		UiStyle.MOSS)
