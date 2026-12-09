extends SceneTree
## C-649: renders a tool model into a UI v3 item icon (assets/ui/v3/items/icon_item_<name>.png), drawn like the v3
## tool icons (icon_item_copper_axe, _copper_pickaxe, _row_tool): the tool lies diagonally, its head at the lower left
## and its handle to the upper right, seen a little from the front and above, lit warm from the upper left with a
## cool fill, on a transparent 128 px square with the same margin. It renders at 4x with MSAA and scales down.
## The spade's icon (the dynamic farm's hoe_starter, SEN-Q-990) comes from the C-635 spade:
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script tools/ui/render_item_icon.gd -- \
##     res://assets/dynamic_farm/gathering/Spade.glb res://assets/ui/v3/items/icon_item_spade.png
## (It needs a real renderer, not --headless.) Optional arguments: the tilt of the model's +Y from the screen's up,
## counter-clockwise in degrees (default 135: a tool modelled head up lies head down-left, handle up-right), and the
## share its length keeps (default 0.64: the long-handled spade drawn as stout as the v3 tools, not a thin stick).

const SIZE := 128
const SCALE := 4
## The tool's longest side spans this share of the icon's diagonal, as the v3 tools do (about 104 of 128 px across).
const FILL := 0.86

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -- <model.glb> <out.png> [tilt degrees]")
		quit(2)
		return
	var tilt := float(args[2]) if args.size() > 2 else 135.0
	var length := float(args[3]) if args.size() > 3 else 0.64
	_render(args[0], args[1], tilt, length)

func _render(model_path: String, out_path: String, tilt: float, length: float) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path(model_path), state)
	if err != OK:
		push_error("cannot read %s: %s" % [model_path, error_string(err)])
		quit(1)
		return
	var model := doc.generate_scene(state) as Node3D
	# The game draws the tools' vertex colours (gather_surface.gdshader); the icon lights them with a little sheen.
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = 0.4
	paint.metallic_specular = 0.6
	paint.rim_enabled = true
	paint.rim = 0.25
	paint.rim_tint = 0.6
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).material_override = paint

	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE * SCALE, SIZE * SCALE)
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	root.add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.86, 0.88, 0.95)
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	vp.add_child(world_env)

	# The tool: its long axis (the model's Y, handle up) laid along the icon's diagonal, handle to the upper right,
	# turned a little toward the viewer so the blade's face shows, as the v3 tools are drawn.
	var pivot := Node3D.new()
	vp.add_child(pivot)
	pivot.add_child(model)
	var box := _bounds(model)
	model.scale = Vector3(1.15, length, 1.15)
	model.position = -box.get_center() * model.scale
	pivot.rotation_degrees = Vector3(0.0, 0.0, tilt)
	pivot.rotate_object_local(Vector3.UP, deg_to_rad(-28.0))
	pivot.rotate_object_local(Vector3.RIGHT, deg_to_rad(14.0))

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.position = Vector3(0, 0, 10)
	cam.near = 0.1
	cam.far = 40.0
	vp.add_child(cam)
	cam.current = true

	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.95, 0.86)
	key.light_energy = 1.7
	key.rotation_degrees = Vector3(-38, -42, 0)
	vp.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.78, 0.84, 1.0)
	fill.light_energy = 0.45
	fill.rotation_degrees = Vector3(-10, 140, 0)
	vp.add_child(fill)

	# Frame the rotated tool's screen extent: the longer side spans FILL of the icon, centred.
	await process_frame
	var screen := _screen_box(pivot, model)
	cam.size = maxf(screen.size.x, screen.size.y) / FILL
	cam.position = Vector3(screen.get_center().x, screen.get_center().y, 10)

	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	var out := ProjectSettings.globalize_path(out_path)
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	err = img.save_png(out)
	print("RENDERED ", out_path, " ", error_string(err))
	quit(0 if err == OK else 1)

## The model's bounds in its own space (every mesh's AABB through its transform).
func _bounds(model: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh as MeshInstance3D
		var xf := _relative(model, mi)
		var b := xf * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out

## The model's extent on screen (X, Y in the camera's plane) after the pivot's rotation, from every mesh vertex.
func _screen_box(pivot: Node3D, model: Node3D) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh as MeshInstance3D
		var xf := pivot.global_transform * model.transform * _relative(model, mi)  # model.transform carries the scale
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v in verts:
				var p := xf * v
				lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
				hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return Rect2(lo, hi - lo)

func _relative(model: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != model:
		xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf
