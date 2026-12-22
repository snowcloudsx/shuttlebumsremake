class_name CareerTheirs
extends Node3D
## Somebody else's bike in Evan's stand, with something wrong with it (a job off CareerWork's list). It
## answers to what a CareerFix asks of your own (CareerRepair.up()): its model, its measures, its wheels,
## cranks and pedals, and `damage`. Nobody rides it: it's only drawn.

var model := 0
var rig: Dictionary
var damage: Wear
var _v10: Node3D
var _swing: Node3D
var _steer: Node3D
var _fork_lower: Node3D
var _front_spin: Node3D
var _rear_spin: Node3D
var _cranks: Node3D
var _pedals := []
var _look := {}
var _paint := {}


static func create(job: Dictionary) -> CareerTheirs:
	var t := CareerTheirs.new()
	t.name = "Theirs"
	t.model = int(job["bike"])
	t.rig = Bike.MODELS[t.model]
	if t.rig.get("model_space", false):
		t.rig = t.rig.duplicate()
		for k: String in Bike.RIG_POINTS:
			t.rig[k] = (t.rig[k] as Vector3) - Vector3(0, float(t.rig["down"]), 0)
	t._look = {"frame_on": true, "frame": str(job.get("colour", "#7c8a94"))}
	t.damage = Wear.new()
	t.damage.of = t
	t.damage.make(job)
	return t


func _ready() -> void:
	_v10 = Bike.visual_copy(model)
	add_child(_v10)
	_swing = _v10.get_node("Swingarm")
	_rear_spin = _v10.get_node("Swingarm/RearWheel/RearSpin")
	_steer = _v10.get_node("Steer")
	_fork_lower = _v10.get_node("Steer/ForkLower")
	_front_spin = _v10.get_node("Steer/ForkLower/FrontWheel/FrontSpin")
	_cranks = _v10.get_node("Cranks")
	_pedals = [_v10.get_node("Cranks/PedalL"), _v10.get_node("Cranks/PedalR")]
	Bike.batch_rig(_v10, [_swing, _rear_spin, _steer, _fork_lower, _front_spin, _cranks, _pedals[0], _pedals[1]])
	for mi: MeshInstance3D in _v10.find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = 40.0
	paint()


func _exit_tree() -> void:
	if damage:
		damage.free()
		damage = null


func paint() -> void:
	if _v10:
		Bike.paint_tree(_v10, _look, _paint, Bike.DROOPS if damage.droop != 0.0 else [])
		Bike.droop_bars(_paint, rig, damage.droop)


## What's wrong with it: the same state as yours (BikeDamage.s), but no ride in it: never in the tree.
class Wear extends BikeDamage:
	var of: CareerTheirs

	func make(job: Dictionary) -> void:
		s = PARTS.duplicate()
		for book: String in BOOKS:
			s[book] = {}
		refit()
		var w := str(job.get("wheel", ""))
		var bad := float(job.get("bad", 0.6))
		match str(job["job"]):
			"pads": s["brake_" + w] = 0.9
			"bleed": s["air_" + w] = bad
			"spokes": s["spoke_" + w] = 1 if bad < 0.6 else 2
			"hanger": s["hanger"] = bad
			"bars": s["bar"] = bad * (1.0 if int(job.get("side", 1)) > 0 else -1.0)
			"chain":
				if w == "new":
					s["tired"]["chain"] = 0.95
				else:
					s["broke"]["chain"] = true
		droop = float(s["bar"]) * 0.30

	func _ready() -> void:
		pass

	func _exit_tree() -> void:
		pass

	func _physics_process(_dt: float) -> void:
		pass

	func refit() -> void:
		var kind: Dictionary = BikeCatalog.at(of.model)
		for r: Array in CareerParts.SLOTS:
			_part[r[0]] = CareerParts.on(s, r[0], kind)

	func fix(part: String) -> void:
		s[part] = PARTS[part]
		_work_out(0.0)

	func _work_out(_dt: float) -> void:
		var hangs := 0.0 if absf(float(s["bar"])) < 0.05 else float(s["bar"]) * 0.30
		if absf(hangs - droop) > 0.004:
			droop = hangs
			of.paint()
