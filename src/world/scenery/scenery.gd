@tool
extends Node3D
## Holds the trailside dressing: rocks, rope lines, sandy jump sections, undergrowth, trees and
## the canopy light. Main builds them at startup (src/game/main.gd) once the map is generated.
##
## In the editor this node builds a preview from the Terrain's map so main.tscn shows the trees
## and rocks too. The preview is never saved and does not run (the canopy light is left out).

## Show the trees and rocks in the editor (built when the scene opens).
@export var preview_in_editor := true:
	set(value):
		preview_in_editor = value
		if Engine.is_editor_hint() and is_inside_tree():
			_editor_preview()


func _ready() -> void:
	if Engine.is_editor_hint():
		_editor_preview.call_deferred()      # after Terrain has built its own preview


func _editor_preview() -> void:
	for c in get_children():
		if c.owner == null:
			c.free()
	var terrain := get_node_or_null("../Terrain") as Terrain
	if not preview_in_editor or terrain == null or terrain.heights.is_empty():
		return
	for n: Node in [TrailRocks.create(terrain), TrailProps.create(terrain), TrailGround.create(terrain),
			Undergrowth.create(terrain), MapScenery.create(terrain)]:
		n.process_mode = Node.PROCESS_MODE_DISABLED    # a still preview: no per-frame updates
		add_child(n)
