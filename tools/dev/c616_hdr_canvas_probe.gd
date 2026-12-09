extends SceneTree
## C-616. Found (Godot 4.7.2): Mobile and Forward+ show 0.216 (not encoded); Compatibility renders sRGB, 0.502.
##   xvfb-run -a godot --path . --rendering-method mobile --script res://tools/dev/c616_hdr_canvas_probe.gd
## Draws a flat grey box's HDR SubViewport (use_hdr_2d) through a plain TextureRect and reads the screen back: does the
## canvas encode the linear texture to sRGB on its own? (grey 0.502 sRGB is 0.216 linear)
func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(64, 64)
	vp.transparent_bg = true
	vp.use_hdr_2d = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#808080")
	mesh.material_override = mat
	vp.add_child(mesh)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 0.5
	cam.position = Vector3(0, 0, 4)
	vp.add_child(cam)
	cam.make_current()
	var rect := TextureRect.new()
	rect.texture = vp.get_texture()
	rect.size = Vector2(64, 64)
	root.add_child(rect)
	for i in 10: await process_frame
	await RenderingServer.frame_post_draw
	print("HDRCANVAS method=%s viewport r=%.3f screen r=%.3f" % [RenderingServer.get_current_rendering_method(),
		vp.get_texture().get_image().get_pixel(32, 32).r, root.get_texture().get_image().get_pixel(32, 32).r])
	quit()
