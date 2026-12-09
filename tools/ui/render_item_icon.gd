extends SceneTree
## C-649: renders a tool model into a UI v3 item icon (assets/ui/v3/items/icon_item_<name>.png), drawn like the v3
## tool icons (icon_item_copper_axe, _copper_pickaxe, _row_tool): the tool lies diagonally, its head at the lower left
## and its handle to the upper right, seen a little from the front and above, lit warm from the upper left with a
## cool fill, on a transparent 128 px square inside the v3 tools' margin (y and x 13–113). It renders at 4x with MSAA
## and boxes down.
## The spade's icon (the dynamic farm's hoe_starter, SEN-Q-990) comes from the C-635 spade:
##   xvfb-run -a godot --path . --rendering-driver opengl3 --script tools/ui/render_item_icon.gd -- \
##     res://assets/dynamic_farm/gathering/Spade.glb res://assets/ui/v3/items/icon_item_spade.png
## (It needs a real renderer, not --headless.) Optional arguments: the tilt of the model's +Y from the screen's up,
## counter-clockwise in degrees (default 135: a tool modelled head up lies head down-left, handle up-right), and the
## share its length keeps (default 0.64: the long-handled spade drawn as stout as the v3 tools, not a thin stick).
##
## V-2354 (design director, C-649): the v3 tools are soft, bright and stout, so the model is drawn as they are, keeping
## its outline: its vertex colours (faceted shades of steel, wood and brass) are read as three materials, each one
## colour with smooth normals (no hard facets), the steel bright with a highlight, the wood warm; the shaft (with its
## collar) is drawn SHAFT_GIRTH times as thick and the grip's crossbar GRIP_GIRTH times, so the handle reads as thick
## as theirs (16–18 px across) while the blade and the grip keep their size.
##
## Measuring, as V-2354 measured (attachment-7335): HLS lightness and saturation of the opaque pixels (alpha > 128),
## the opaque bounds, and the opaque runs across rows 40 / 50 / 60 (the handle's width across, about 1.4x its girth):
##   godot --headless --path . --script tools/ui/render_item_icon.gd -- --measure <png> [<png> ...]

const SIZE := 128
const SCALE := 4
## The tool's longer screen side spans the v3 tools' 101 of 128 px (their opaque bounds are 13–113).
const FILL := 101.0 / 128.0
## The shaft's thickening about its axis (Spade.glb's shaft, 0.06 across, runs between SHAFT_FROM and SHAFT_TO of the
## length within SHAFT_HALF of the axis: the wood, the brass collar and the blade's socket), and the grip's
## crossbar's (the wood below GRIP_TO, about its own axis).
const SHAFT_GIRTH := 1.8
const SHAFT_FROM := 0.1
const SHAFT_TO := 0.76
const SHAFT_HALF := 0.06
## Steel along the shaft is thickened with it only past this share (the blade's socket), not the grip's straps.
const SOCKET_FROM := 0.5
const GRIP_GIRTH := 1.3
const GRIP_TO := 0.05
## The parts' colours (sRGB): the v3 tools' warm wood (copper axe's handle), a bright steel with a highlight for the
## blade (hand_tools' trowel), a darker steel for the fittings, and brass for the collar.
const WOOD := Color("c98a4e")
const BLADE := Color("c4ccd1")
const FITTING := Color("8d9aa2")
const BRASS := Color("d8ac5c")
## Steel above this share of the model's length is the blade (Spade.glb: the blade spans 0.714–0.985 of 0.985).
const BLADE_FROM := 0.7

enum Part { WOOD, BLADE, FITTING, BRASS }

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2 and args[0] == "--measure":
		for path in args.slice(1): _measure(path)
		quit(0)
		return
	if args.size() < 2:
		push_error("usage: -- <model.glb> <out.png> [tilt degrees] [length share] | -- --measure <png>...")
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
	var top := _bounds(model).end.y
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = 0.42
	paint.metallic_specular = 0.7
	paint.rim_enabled = true
	paint.rim = 0.1
	paint.rim_tint = 0.7
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh as MeshInstance3D
		mi.mesh = _repaint(mi.mesh, top)
		mi.material_override = paint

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
	env.ambient_light_color = Color(0.9, 0.9, 0.95)
	env.ambient_light_energy = 0.28
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	vp.add_child(world_env)

	# The tool: its long axis (the model's Y) laid along the icon's diagonal, turned a little toward the viewer so the
	# blade's face shows, as the v3 tools are drawn.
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
	key.light_color = Color(1.0, 0.96, 0.88)
	key.light_energy = 0.9
	key.rotation_degrees = Vector3(-38, -42, 0)
	vp.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.82, 0.87, 1.0)
	fill.light_energy = 0.3
	fill.rotation_degrees = Vector3(-10, 140, 0)
	vp.add_child(fill)

	# Frame the rotated tool's screen extent: the longer side spans FILL of the icon, centred.
	await process_frame
	var screen := _screen_box(pivot, model)
	cam.size = maxf(screen.size.x, screen.size.y) / FILL
	cam.position = Vector3(screen.get_center().x, screen.get_center().y, 10)

	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var img := _downsample(vp.get_texture().get_image())
	var out := ProjectSettings.globalize_path(out_path)
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	err = img.save_png(out)
	print("RENDERED ", out_path, " ", error_string(err))
	_measure(out_path)
	quit(0 if err == OK else 1)

## The 4x render boxed down to SIZE: each pixel the mean of its SCALE x SCALE block, its colour weighted by coverage
## (the render's edges are the colour over a clear black, so the plain mean darkened them, and a Lanczos filter rang
## into light and dark fringes).
static func _downsample(big: Image) -> Image:
	big.convert(Image.FORMAT_RGBA8)
	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var rgb := Vector3.ZERO
			var alpha := 0.0
			for dy in SCALE:
				for dx in SCALE:
					var c := big.get_pixel(x * SCALE + dx, y * SCALE + dy)
					rgb += Vector3(c.r, c.g, c.b) * c.a
					alpha += c.a
			if alpha > 0.0: rgb /= alpha
			out.set_pixel(x, y, Color(rgb.x, rgb.y, rgb.z, alpha / float(SCALE * SCALE)))
	return out

## The mesh redrawn as its three materials: every vertex takes its part's one colour (Part), the shaft and the grip's
## crossbar are thickened (SHAFT_GIRTH, GRIP_GIRTH), and the faces are welded per part and given smooth normals.
## `top`: the model's top (the blade's end).
func _repaint(source: Mesh, top: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in source.get_surface_count():
		var arrays := source.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if order.is_empty(): order = PackedInt32Array(range(verts.size()))
		var parts := PackedInt32Array()
		for i in verts.size(): parts.append(_part(colours[i] if colours.size() > i else Color.WHITE, verts[i].y / top))
		var shaft := _axis(verts, parts, func(v: Vector3, part: int) -> bool:
			return part == Part.WOOD and v.y >= top * SHAFT_FROM)
		var grip := _axis(verts, parts, func(v: Vector3, part: int) -> bool:
			return part == Part.WOOD and v.y < top * GRIP_TO)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in order:
			var v := verts[i]
			var along := v.y / top
			var socket := parts[i] != Part.FITTING or along >= SOCKET_FROM   # the grip's straps keep their place
			if socket and along >= SHAFT_FROM and along <= SHAFT_TO and absf(v.x - shaft.x) <= SHAFT_HALF:
				v = Vector3(shaft.x + (v.x - shaft.x) * SHAFT_GIRTH, v.y, shaft.z + (v.z - shaft.z) * SHAFT_GIRTH)
			elif parts[i] == Part.WOOD and along < GRIP_TO:
				v = Vector3(v.x, grip.y + (v.y - grip.y) * GRIP_GIRTH, grip.z + (v.z - grip.z) * GRIP_GIRTH)
			st.set_color([WOOD, BLADE, FITTING, BRASS][parts[i]])
			st.add_vertex(v)
		st.index()
		st.generate_normals()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	return out

## The mean position of the vertices `pick` takes (v, part): a part's axis.
static func _axis(verts: PackedVector3Array, parts: PackedInt32Array, pick: Callable) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for i in verts.size():
		if pick.call(verts[i], parts[i]):
			sum += verts[i]
			count += 1
	return sum / maxf(1, count)

## A vertex colour's part: warm is wood or (yellower) brass, the rest is steel: the blade past BLADE_FROM of the
## length, the fittings below it. The colours are Spade.glb's faceted shades (linear).
static func _part(c: Color, along: float) -> Part:
	if c.r > c.b * 1.5: return Part.BRASS if c.g > c.r * 0.58 else Part.WOOD
	return Part.BLADE if along >= BLADE_FROM else Part.FITTING

## The model's bounds in its own space (every mesh's AABB through its transform).
func _bounds(model: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh as MeshInstance3D
		var b := _relative(model, mi) * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out

## The model's extent on screen (X, Y in the camera's plane) after the pivot's rotation, from every mesh vertex.
func _screen_box(pivot: Node3D, model: Node3D) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh as MeshInstance3D
		var xf := pivot.global_transform * model.transform * _relative(model, mi)   # model.transform carries the scale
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

## Prints an icon's measures as V-2354 took them: mean HLS lightness L and saturation S of the opaque pixels, the
## opaque bounds, and the opaque runs across rows 40 / 50 / 60.
static func _measure(path: String) -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	img.convert(Image.FORMAT_RGBA8)
	var l_sum := 0.0
	var s_sum := 0.0
	var count := 0
	var lo := Vector2i(SIZE, SIZE)
	var hi := Vector2i(-1, -1)
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a <= 128.0 / 255.0: continue
			var mx := maxf(c.r, maxf(c.g, c.b))
			var mn := minf(c.r, minf(c.g, c.b))
			var l := (mx + mn) * 0.5
			var d := mx - mn
			l_sum += l
			s_sum += 0.0 if d == 0.0 else d / (1.0 - absf(2.0 * l - 1.0))
			count += 1
			lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
			hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	var runs := []
	for y in [40, 50, 60]:
		var row := []
		var run := 0
		for x in img.get_width():
			if img.get_pixel(x, y).a > 128.0 / 255.0: run += 1
			elif run > 0:
				row.append(run)
				run = 0
		if run > 0: row.append(run)
		runs.append(row)
	print("MEASURE %s L=%.3f S=%.3f x %d–%d y %d–%d runs(y40/50/60)=%s" % [path.get_file(), l_sum / maxf(1, count),
		s_sum / maxf(1, count), lo.x, hi.x, lo.y, hi.y, runs])
