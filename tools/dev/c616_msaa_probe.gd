extends SceneTree
## C-616: does a SubViewport anti-alias, and what lands on its edge? Renders a tilted flat-colour box into a SubViewport
## (transparent or opaque, MSAA as given, optionally HDR) and counts the pixels on its silhouette that are neither
## background nor solid (the anti-aliased ramp), with each edge pixel's (alpha, red).
##   xvfb-run -a godot --path . --rendering-driver vulkan --rendering-method mobile \
##     --script res://tools/dev/c616_msaa_probe.gd -- <transparent 0|1> <msaa 0..3> [colour] [hdr]
## Found (Godot 4.7.2, lavapipe): msaa 1 (2x) gives no ramp on Vulkan (it is not a guaranteed sample count); 4x does.
## Mobile's 8-bit output holds sRGB(linear × coverage) with alpha 1/3, 2/3; with hdr, linear × coverage and exact alpha.
func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var transparent := args.size() > 0 and args[0] == "1"
	var msaa := int(args[1]) if args.size() > 1 else 1
	var vp := SubViewport.new()
	vp.size = Vector2i(200, 200)
	vp.transparent_bg = transparent
	vp.msaa_3d = msaa
	vp.own_world_3d = true
	vp.use_hdr_2d = args.size() > 3 and args[3] == "hdr"
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.BLACK
	vp.add_child(env)
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.rotation_degrees = Vector3(0, 0, 17)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(args[2]) if args.size() > 2 else Color.WHITE
	mesh.material_override = mat
	vp.add_child(mesh)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 3.0
	cam.position = Vector3(0, 0, 4)
	vp.add_child(cam)
	cam.make_current()
	for i in 10: await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBAF)
	var ramp_c := 0
	var ramp_a := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.r > 0.02 and c.r < 0.98: ramp_c += 1
			if c.a > 0.02 and c.a < 0.98: ramp_a += 1
	var pairs := {}
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.02 and c.a < 0.98:
				var k := "a=%.3f r=%.3f" % [c.a, c.r]
				pairs[k] = pairs.get(k, 0) + 1
	print("PAIRS ", pairs)
	var solid := img.get_pixel(100, 100)
	print("SOLID r=%.3f a=%.3f" % [solid.r, solid.a])
	print("PROBE transparent=%s msaa=%d  colour ramp px=%d  alpha ramp px=%d" % [transparent, msaa, ramp_c, ramp_a])
	quit()
