extends SceneTree
## C-498: a fresh process's first pizza customer walking in, with ("warm") and without ("none") the shift page's
## stand-in (pizza_customer.gd warm_up). The customer sits as the shift page seats it (180x240 over a page); "warm"
## first lets the stand-in draw and go, timing those frames, then both call the same look in. Reports the warm-up's
## frames, and the walk-in's: every frame from show_look to arrived, the longest, those over HITCH_MS and the frames
## per second of its worst second. Desktop renders, not device evidence: under Xvfb Vulkan is Mesa's lavapipe.
##   SENSEN_OFFLINE=1 XDG_DATA_HOME=<empty dir> VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json xvfb-run -a \
##     godot --path <project> --rendering-method mobile --rendering-driver vulkan --resolution 360x800 \
##     --script res://tools/dev/dynamic_farm/pizza_customer_warm_probe.gd -- warm|none [settle]
## settle: 5 s between the stand-in's end and the first customer (the pipelines' background work done by then).
## Each run needs an empty user dir (its shader and pipeline caches) to be an install's first start; a user dir an
## earlier run filled is a later start's. A hitch is "#<frame of the walk-in> <ms> (drawing <ms>)" (#0: the frame show_look ran in; drawing: frame_pre_draw
## to frame_post_draw of the frame before, the rest its processing).
const HITCH_MS := 50.0
const LOOK_SEED := 2919301147
const NEXT_SEED := 1407733
var Customer: GDScript
var _last_us := 0
var _frames: Array = []
var _logging := false

func _initialize() -> void:
	_run.call_deferred()

func _process(_dt: float) -> bool:
	var now := Time.get_ticks_usec()
	if _last_us > 0 and _logging: _frames.append([float(now - _last_us) / 1000.0, now, _draw_ms])
	_last_us = now
	return false

## The last frame's drawing (frame_pre_draw to frame_post_draw), apart from its processing.
var _draw_ms := 0.0
var _pre_us := 0
func _pre_draw() -> void: _pre_us = Time.get_ticks_usec()
func _post_draw() -> void: _draw_ms = float(Time.get_ticks_usec() - _pre_us) / 1000.0

func _take() -> Array:
	var got := _frames.duplicate()
	_frames.clear()
	return got

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode: String = args[0] if args.size() > 0 else "warm"
	Customer = load("res://scenes/dynamic_farm/pizza_customer.gd")
	RenderingServer.frame_pre_draw.connect(_pre_draw)
	RenderingServer.frame_post_draw.connect(_post_draw)
	var report := {"mode": mode, "method": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(), "adapter": RenderingServer.get_video_adapter_name()}
	var page := Control.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(page)
	var bg := ColorRect.new()
	bg.color = Color("3A2A1E")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_child(bg)
	for i in 10: await process_frame
	if mode == "warm":
		_logging = true
		var started := Time.get_ticks_msec()
		Customer.warm_up(page)
		while not Customer.warmed: await process_frame
		var warm := _take()
		report["warm_ms"] = Time.get_ticks_msec() - started
		report["warm_frames"] = warm.size()
		report["warm_longest_ms"] = snappedf(_longest(warm), 0.1)
		_logging = false
		for i in 10: await process_frame
		# A player taps the bell no sooner than the save is read and the bell shows; "settle" waits as long again.
		if args.has("settle"): await create_timer(5.0).timeout
	var customer: Control = Customer.new()
	customer.size = Vector2(180, 240)
	customer.position = Vector2(90, 200)
	page.add_child(customer)
	await process_frame
	await _walk_in(customer, LOOK_SEED, "walk", report)
	# The next customer, as the shift's second walks in after the first has gone (the same stage).
	await customer.leave()
	for i in 10: await process_frame
	await _walk_in(customer, NEXT_SEED, "next", report)
	print("PROBE ", JSON.stringify(report))
	quit()

func _walk_in(customer: Control, look: int, key: String, report: Dictionary) -> void:
	_logging = true
	_last_us = Time.get_ticks_usec()
	customer.show_look(look)
	var arrived: bool = await customer.walk_in()
	var walk := _take()
	_logging = false
	report[key + "_arrived"] = arrived
	report[key + "_frames"] = walk.size()
	report[key + "_longest_ms"] = snappedf(_longest(walk), 0.1)
	var over := []
	for i in walk.size():
		if walk[i][0] > HITCH_MS: over.append("#%d %.1f (drawing %.1f)" % [i, walk[i][0], walk[i][2]])
	report[key + "_over_%d_ms" % int(HITCH_MS)] = over
	report[key + "_worst_second_fps"] = _worst_second(walk)

func _longest(frames: Array) -> float:
	var m := 0.0
	for f in frames: m = maxf(m, f[0])
	return m

## The fewest frames that ended within any one second of the walk-in.
func _worst_second(frames: Array) -> int:
	if frames.is_empty(): return 0
	var ends: Array = frames.map(func(f): return int(f[1]))
	var worst := ends.size()
	for i in ends.size():
		var n := 0
		for j in range(i, ends.size()):
			if ends[j] - ends[i] < 1000000: n += 1
		if ends[-1] - ends[i] >= 1000000: worst = mini(worst, n)
	return worst
