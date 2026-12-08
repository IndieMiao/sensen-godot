extends SceneTree
## C-500: the pizza customer drawn per part (AvatarAssemblerDirect, as pizza_customer.gd now dresses them) against the
## same look merged into one mesh (AvatarAssemblerMerged, as before), in the customer's own stage, the same pose and
## frame. Per look: the mean RGB difference over the stage (0–255) and the share of pixels differing by more than 8/255
## in any channel; with an output directory, each pair side by side (merged left, per part right) as PNG.
##   SENSEN_OFFLINE=1 VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json xvfb-run -a \
##     godot --path <project> --rendering-method mobile --rendering-driver vulkan --resolution 540x960 \
##     --script res://tools/dev/dynamic_farm/pizza_customer_assembly_compare.gd -- [<output dir>]
const LOOKS := [2919301147, 1407733, 77, 3141592653, 2718281828, 42, 9001, 123456789]
const POSE_S := 0.5

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else ""
	var Customer: GDScript = load("res://scenes/dynamic_farm/pizza_customer.gd")
	Customer.warmed = true   # no stand-in: only the two figures compared
	var report := {"adapter": RenderingServer.get_video_adapter_name(), "looks": []}
	for look in LOOKS:
		var pair := []
		for merged in [true, false]:
			var c: Control = Customer.new()
			c.size = Vector2(180, 240)
			c.position = Vector2(0 if merged else 200, 0)
			root.add_child(c)
			c.show_look(look)
			while c.rig == null or c.rig.is_busy() or not c.rig.visible: await process_frame
			if merged:
				# The look as it was put together before C-500: the parts merged into one mesh.
				for n in c.rig.skeleton.get_children():
					if String(n.name).begins_with("mesh_"):
						c.rig.skeleton.remove_child(n)
						n.free()
				c.rig.assembler = (load("res://modules/avatar/assembly/assembler_merged.gd") as GDScript).new()
				c.rig.assembler.rebuild(c.rig, c.rig._loaded_defs)
			c.stand()
			pair.append(c)
		for i in 3: await process_frame
		# The same frame of the idle for both, held.
		for c in pair:
			var body := c.rig.get_node("AnimationPlayer") as AnimationPlayer
			body.play("idle")
			body.seek(POSE_S, true)
			body.pause()
		for i in 4: await process_frame
		var a: Image = pair[0].viewport.get_texture().get_image()
		var b: Image = pair[1].viewport.get_texture().get_image()
		var meshes: int = pair[0].rig.skeleton.get_children().filter(func(n): return n is MeshInstance3D).size()
		var parts: int = pair[1].rig.skeleton.get_children().filter(func(n): return n is MeshInstance3D).size()
		var entry := _diff(a, b)
		entry.merge({"look": look, "merged_meshes": meshes, "part_meshes": parts})
		report.looks.append(entry)
		if out_dir != "":
			var side := Image.create(a.get_width() * 2, a.get_height(), false, Image.FORMAT_RGBA8)
			a.convert(Image.FORMAT_RGBA8)
			b.convert(Image.FORMAT_RGBA8)
			side.blit_rect(a, Rect2i(Vector2i.ZERO, a.get_size()), Vector2i.ZERO)
			side.blit_rect(b, Rect2i(Vector2i.ZERO, b.get_size()), Vector2i(a.get_width(), 0))
			side.save_png(out_dir.path_join("look_%d.png" % look))
		for c in pair: c.queue_free()
		await process_frame
	print("COMPARE ", JSON.stringify(report))
	quit()

func _diff(a: Image, b: Image) -> Dictionary:
	a.convert(Image.FORMAT_RGBA8)
	b.convert(Image.FORMAT_RGBA8)
	var total := 0.0
	var off := 0
	var figure := 0
	var n := a.get_width() * a.get_height()
	for y in a.get_height():
		for x in a.get_width():
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			if p.a > 0.0 or q.a > 0.0: figure += 1
			var d := maxf(maxf(absf(p.r - q.r), absf(p.g - q.g)), maxf(absf(p.b - q.b), absf(p.a - q.a)))
			total += (absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)) / 3.0
			if d > 8.0 / 255.0: off += 1
	return {"mean_rgb_255": snappedf(total / n * 255.0, 0.001), "pixels_over_8": off, "figure_pixels": figure,
		"share_of_figure_over_8": snappedf(float(off) / maxf(1.0, figure), 0.0001)}
