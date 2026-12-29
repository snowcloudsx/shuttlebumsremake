extends SceneTree
const SLIDE := 24.0        # (route.py SLIDE)
## Step 1 of the Ten Stitches trail builder: the Forest world's own hills (without its big slope), for build.py.
##   godot --headless --path . --script tools/ten_stitches/dump_noise.gd -- <folder>
func _init() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var t := Terrain.new()
	t._init_noise(1337)
	t._forest_setup(1337)
	var big := PackedFloat32Array()
	var small := PackedFloat32Array()
	for j in Terrain.N:
		for i in Terrain.N:
			var x := i - Terrain.HALF + SLIDE
			var z := j - Terrain.HALF
			big.append(t._forest_raw(x, z) - 50.0 * (1.0 - smoothstep(-280.0, 320.0, x + z * 0.35)))
			small.append(t._n_small.get_noise_2d(x, z) * 0.25)
	for e: Array in [["big", big], ["small", small]]:
		var f := FileAccess.open(out + "/noise_%s.raw" % e[0], FileAccess.WRITE)
		f.store_buffer((e[1] as PackedFloat32Array).to_byte_array())
		f.close()
	t.free()
	quit()
