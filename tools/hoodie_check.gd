extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	RiderSkin.cloth_lab = true      # (a setting, off by default)
	var pattern := preload("res://scripts/sewn_pattern.gd")
	if FileAccess.file_exists(pattern.SAVE_PATH):
		quit(1)
		return
	var lab := preload("res://scripts/sewn_studio.gd").new(3)
	root.add_child(lab)
	await process_frame
	assert(lab.top == 3 and lab.pattern.long_sleeves())
	lab._change_top(0)
	assert(not lab.pattern.long_sleeves())
	lab._change_top(3)
	var legacy := GarageLook.geometry_style({"hoodie_model": 1, "bottom_style": 7})
	assert(legacy.hoodie_model == GarageLook.HOODIE_STANDARD and legacy.bottom_style == 6)
	lab.playing = false
	var sample := Image.create(2048, 2048, false, Image.FORMAT_RGBA8)
	sample.fill(Color.DARK_BLUE)
	sample.set_pixel(1, 1, Color.RED)
	sample.save_png("user://one.png")
	lab._file_selected("skin", "user://one.png")
	assert(lab.png_view.visible and lab.png_view.texture != null)
	assert(lab.skin_img.get_pixel(1022, 1) == Color.RED)
	assert(lab._save_design())
	sample.fill(Color.GREEN)
	sample.save_png("user://one.png")
	lab._file_selected("skin", "user://one.png")
	assert(lab._save_design())
	lab._change_top(0)
	assert(lab.designs.item_count == 1)
	lab._change_top(3)
	assert(lab.designs.item_count == 3)
	for i in [1,2]:
		lab._load_design(i)
		if lab.designs.get_item_text(i) == "one":
			assert(lab.skin_img.get_pixel(1022, 1) == Color.RED)
		else:
			assert(lab.skin_img.get_pixel(1, 1) == Color.GREEN)
	lab._load_design(1 if lab.designs.get_item_text(1) == "one" else 2)
	lab.playing = true
	print("WARDROBE PASS")
	lab.cfg.black_trim = true
	lab._build()
	assert(lab.skin_img.get_size() == Vector2i(2048, 2048))
	lab.controls.get_node("stretch").value = 0.61
	for i in 4: await process_frame
	assert(lab.sim.mesh.get_surface_count() == 2)
	assert(lab.sim.trim_rest.size() == 424)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		lab.viewport.get_texture().get_image().save_png("user://hoodie-preview.png")
		lab.yaw += PI
		lab._camera()
		await RenderingServer.frame_post_draw
		lab.viewport.get_texture().get_image().save_png("user://hoodie-back.png")
	assert(lab.pattern.export_png("user://extended.png"))
	var atlas := Image.load_from_file("user://extended.png")
	assert(atlas.get_size() == Vector2i(2048, 3072) and not pattern.valid_skin(atlas, 0))
	for i in 4:
		atlas.fill_rect(pattern.TRIM_BOXES[i].grow(10), [Color.BLUE, Color.RED, Color.GREEN, Color.YELLOW][i])
	atlas.save_png("user://extended.png")
	lab._file_selected("skin", "user://extended.png")
	assert(lab.skin_img.get_height() == 3072)
	var colors: PackedColorArray = lab.sim.trim[Mesh.ARRAY_COLOR]
	for i in 4:
		var col := colors[[0, 328, 296, 264][i]]
		assert(pattern.TRIM_BOXES[i].grow(2).has_point(Vector2i(roundi(col.r * 2048), roundi(col.g * 3072))))
	lab.cfg.black_trim = true
	var rider := RiderSkin.new()
	root.add_child(rider)
	rider.set_process(false)
	var look := GarageLook.get_look().duplicate()
	look.top_style = 3
	look.armor = 0
	GarageLook.apply_rider(look)
	rider._cloth(0.017)
	assert(rider._sewn == null)
	lab._apply()
	await process_frame
	assert(pattern.has_saved(3) and not pattern.has_saved(1))
	look.hoodie_model = GarageLook.HOODIE_LAB
	GarageLook.apply_rider(look)
	for i in 12: rider._cloth(0.017)
	assert(rider._sewn != null and rider._sewn.mesh.get_surface_count() == 2)
	assert(is_equal_approx(rider._sewn.give, 0.61))
	assert(rider._sewn.material.get_shader_parameter("black_trim"))
	var stock_count := rider._stock_body.get_surface_count()
	assert(rider.mesh_instance.mesh.get_surface_count() < stock_count)
	for i in rider.mesh_instance.mesh.get_surface_count():
		assert(rider.mesh_instance.mesh.surface_get_material(i) != RiderSkin.mat("shirt"))
	look.hoodie_model = GarageLook.HOODIE_STANDARD
	GarageLook.apply_rider(look)
	rider._cloth(0.017)
	assert(rider._sewn == null)
	assert(rider.mesh_instance.mesh.get_surface_count() == stock_count)
	look.hoodie_model = GarageLook.HOODIE_LAB
	GarageLook.apply_rider(look)
	rider._cloth(0.017)
	assert(rider.mesh_instance.mesh.get_surface_count() < stock_count)
	rider.set_pov(true)
	rider._cloth(0.017)
	assert(rider._stock_body.has_meta("full"))
	rider.set_pov(false)
	rider._cloth(0.017)
	assert(not rider._stock_body.has_meta("full"))
	look.top_style = GarageLook.NO_SHIRT
	GarageLook.apply_rider(look)
	rider._cloth(0.017)
	assert(rider._sewn == null and rider._stock_body == null and rider._shirt == null)
	for i in rider.mesh_instance.mesh.get_surface_count():
		assert(rider.mesh_instance.mesh.surface_get_material(i) != RiderSkin.mat("shirt"))
	look.top_style = 3
	GarageLook.apply_rider(look)
	rider._cloth(0.017)
	assert(rider._sewn != null)
	var reopened := preload("res://scripts/sewn_studio.gd").new(3)
	root.add_child(reopened)
	await process_frame
	assert(reopened.designs.item_count == 4 and reopened.skin_img.get_height() == 3072)
	reopened._load_design(1)
	assert(reopened.skin_img.get_height() == 3072)
	assert(is_equal_approx(reopened.sim.give, 0.61))
	assert(reopened.skin_img != null and reopened.cfg.black_trim)
	reopened.free()
	rider.free()
	print("HOODIE PASS")
	quit()
