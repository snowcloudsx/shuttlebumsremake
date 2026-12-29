extends "res://tools/ten_stitches/ride.gd"
## Pictures from the riding camera: rides up to each place and takes one. Needs a window.
##   ... godot --fixed-fps 60 --audio-driver Dummy --resolution 1366x768 --path . -s tools/ten_stitches/shots.gd -- \
##       (--big: 1920x1080 whatever the window, for the loading screen)
##       --at eye+58,slab+6 --out <folder> [--alt spine] [--back 9] [--v 5]
func _go() -> void:
	if not await start():
		quit(1)
		return
	build_line(_arg("--alt", "").split(",", false))
	bike.set_model(BikeCatalog.index_of(_arg("--bike", "v10")))
	var out := _arg("--out", "/tmp/shots")
	DirAccess.make_dir_recursive_absolute(out)
	main.hud.visible = a.has("--hud")
	var back := _arg("--back", "9").to_float()
	for w: String in _arg("--at", "gate+3").split(","):
		# slab+16 = the riding camera; slab+16:2.2:7:-7 = from 2.2 m up, 7 m back, looking at the line 7 m behind
		var view := w.split(":")
		w = view[0]
		var q := w.split("+")
		var s := float(src["marks"][q[0]][0]) + q[1].to_float()
		var r := await ride(maxf(s - back, 2.0), s, _arg("--v", "5").to_float())
		if view.size() > 3:
			var fr := [view[1].to_float(), view[2].to_float(), view[3].to_float()]
			var k := 0
			while at_s[k] < s:
				k += 1
			var p := line[k]
			var f := line[mini(k + 6, line.size() - 1)] - line[k]
			f.y = 0.0
			f = f.normalized()
			var c := Camera3D.new()
			main.add_child(c)
			c.global_position = p - f * fr[1] + Vector3.UP * fr[0]
			var tgt := line[clampi(k + int(fr[2] * 2.0), 0, line.size() - 1)]
			c.look_at(tgt)
			c.fov = 70.0
			c.make_current()
			for z in 14:
				await process_frame
			await _save(c, "%s/%s.jpg" % [out, w.replace("+", "_")])
			main.cam.make_current()
			c.queue_free()
		else:
			await _save(main.cam, "%s/%s.jpg" % [out, w.replace("+", "_")])
		if not (r["crashes"] as Array).is_empty():
			print(w, " ", r["crashes"])
	quit()


func _save(c: Camera3D, path: String) -> void:
	if not a.has("--big"):
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_jpg(path, 0.88)
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	vp.msaa_3d = Viewport.MSAA_4X
	vp.world_3d = main.get_world_3d()
	var k := Camera3D.new()
	vp.add_child(k)
	root.add_child(vp)
	k.global_transform = c.global_transform
	k.fov = c.fov
	k.far = c.far
	k.attributes = c.attributes
	k.make_current()
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_jpg(path, 0.9)
	vp.queue_free()
