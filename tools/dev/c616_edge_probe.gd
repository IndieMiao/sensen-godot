extends SceneTree
## C-616 probe: does the character preview (BagCharacterPreview, the profile page's figure) leave a dark rim where its
## edge meets the page behind it? Renders the saved outfit over a light backdrop, then measures:
##   raw     the SubViewport's own pixels on the silhouette's edge (0 < alpha < 1): how much darker their colour is than
##           the solid figure next to them when read as straight alpha (colour / alpha is the real colour; a colour
##           already multiplied by alpha reads as colour ≈ alpha × figure)
##   rim     on the composited screen, edge pixels darker than both the backdrop and the figure beside them
##   xvfb-run -a godot --path . --rendering-driver vulkan --rendering-method mobile --resolution 1080x1920 \
##     --script res://tools/dev/c616_edge_probe.gd -- <out_dir> [backdrop_hex] [fade]
## The outfit is the default one under a scratch user directory, never the player's.

const SIZE := Vector2(156, 264)

var out := ""
var backdrop_color := Color("F2EEE6")
var fade := 1.0   # the preview's modulate alpha (a page fading in); the rim check needs 1

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c616_edge_probe"
	if args.size() > 1: backdrop_color = Color(args[1])
	if args.size() > 2: fade = float(args[2])
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _run() -> void:
	var avatar: Node = root.get_node("Avatar")
	avatar.store.base_dir = "user://c616_probe_store"
	avatar.user_id = "c616"
	var bg := ColorRect.new()
	bg.color = backdrop_color
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	# Loaded at run time: the preview's script names the autoloads, which a --script tree only has once it runs.
	var preview: TextureRect = load("res://scenes/inventory/character_preview.gd").new()
	root.add_child(preview)
	preview.size = SIZE
	preview.modulate.a = fade
	preview.call("set_active", true)
	for i in 600:
		var rig: Node = preview.get("rig")
		if rig != null and not rig.call("is_busy"): break
		await process_frame
	for i in 60: await process_frame
	await RenderingServer.frame_post_draw
	var raw: Image = (preview.get("viewport") as SubViewport).get_texture().get_image()
	raw.convert(Image.FORMAT_RGBAF)
	raw.save_png(out.path_join("raw.png"))
	var screen := root.get_texture().get_image()
	screen.convert(Image.FORMAT_RGBAF)
	screen.save_png(out.path_join("screen.png"))
	print("RAW format %s size %s (viewport texture format %d)" % [raw.get_format(), raw.get_size(), (preview.get("viewport") as SubViewport).get_texture().get_image().get_format()])
	var alphas := {}
	for y in raw.get_height():
		for x in raw.get_width():
			var a := snappedf(raw.get_pixel(x, y).a, 0.01)
			alphas[a] = alphas.get(a, 0) + 1
	var keys := alphas.keys()
	keys.sort()
	print("RAW alpha values: %s" % [keys.map(func(k): return "%s:%d" % [k, alphas[k]])])
	_report_raw(raw)
	_report_rim(raw, screen)
	quit()

func _lum(c: Color) -> float: return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b

## The brightest solid (alpha 1) neighbour within 2 pixels: the figure's colour beside an edge pixel.
func _solid_neighbour(img: Image, x: int, y: int) -> float:
	var best := -1.0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var px := x + dx
			var py := y + dy
			if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height(): continue
			var c := img.get_pixel(px, py)
			if c.a >= 0.999: best = maxf(best, _lum(c))
	return best

func _report_raw(raw: Image) -> void:
	var n := 0
	var straight_ratio := 0.0   # (colour / alpha) / figure: 1 when the colour is straight, 1/alpha-ish when premultiplied
	var colour_ratio := 0.0     # colour / figure: ≈ alpha when the colour is already premultiplied
	var alpha_sum := 0.0
	for y in raw.get_height():
		for x in raw.get_width():
			var c := raw.get_pixel(x, y)
			if c.a <= 0.02 or c.a >= 0.98: continue
			var fig := _solid_neighbour(raw, x, y)
			if fig <= 0.05: continue
			n += 1
			alpha_sum += c.a
			colour_ratio += _lum(c) / fig
			straight_ratio += (_lum(c) / c.a) / fig
	if n == 0:
		print("RAW edge pixels: 0")
		return
	print("RAW edge pixels: %d  mean alpha %.3f  colour/figure %.3f  (colour/alpha)/figure %.3f" % [n, alpha_sum / n, colour_ratio / n, straight_ratio / n])

func _report_rim(raw: Image, screen: Image) -> void:
	# The preview sits at the window's corner and renders at the screen's density: one raw pixel is one screen pixel.
	var back := _lum(backdrop_color)
	var n := 0
	var dark := 0
	var worst := 0.0
	for y in raw.get_height():
		for x in raw.get_width():
			var a := raw.get_pixel(x, y).a
			if a <= 0.02 or a >= 0.98: continue
			var sx := x
			var sy := y
			if sx >= screen.get_width() or sy >= screen.get_height(): continue
			var fig := _solid_neighbour(raw, x, y)
			if fig <= 0.0: continue
			n += 1
			var l := _lum(screen.get_pixel(sx, sy))
			var floor_l := minf(back, fig)
			if l < floor_l - 0.03:
				dark += 1
				worst = maxf(worst, floor_l - l)
	print("RIM edge pixels: %d  darker than both backdrop and figure: %d (%.1f%%)  worst %.3f" % [n, dark, 100.0 * dark / maxf(1, n), worst])
