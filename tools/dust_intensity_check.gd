extends SceneTree
## Dust intensity setting: particle counts follow TireDust.intensity, clods keep theirs,
## dust gets thinner/thicker while clods stay solid.
## godot --headless --path . -s tools/dust_intensity_check.gd
const TireDust := preload("res://scripts/tire_dust.gd")

func _init() -> void:
	var d := TireDust.new()
	root.add_child(d)
	await process_frame
	var roost: CPUParticles3D = d._roost[0]
	var base := roost.amount
	var clods := d._spray.amount
	var fails := 0
	for k in [0.1, 0.5, 2.0, 1.0]:
		TireDust.intensity = k
		var s := TireDust.Sample.new()
		d.show_contacts([s, TireDust.Sample.new()] as Array[TireDust.Sample], true)
		var want := maxi(1, roundi(base * k))
		var a := TireDust._tint(1.0, 0.5).a
		var ca := TireDust._tint(1.0, 1.0, false).a
		var ok: bool = roost.amount == want and d._spray.amount == clods and is_equal_approx(a, minf(0.5 * sqrt(k), 1.0)) and ca == 1.0
		print("intensity %.2f: roost %d (want %d) clods %d  dust alpha %.2f  clod alpha %.2f  %s" % [k, roost.amount, want, d._spray.amount, a, ca, "ok" if ok else "FAIL"])
		if not ok: fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(fails)
