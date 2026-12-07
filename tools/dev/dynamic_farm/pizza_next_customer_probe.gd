extends SceneTree
## C-500: the frames between one pizza customer and the next on the shift page (pizza_shift.tscn), served (the verdict,
## the result card, the walk out, the next one in) against let go (the walk out, the next one in), on a stand-in for the
## server's pizza commands with the page's own timings (verdict 2.2 s, card 2.0 s, gap 1.5 s). Every frame is logged
## with what changed in it (the result card up / gone, the customer out, the next one's rig made, dressed, standing),
## and for each change of customer the longest frame and the frames over HITCH_MS. Desktop renders, not device
## evidence: under Xvfb Vulkan is Mesa's lavapipe.
##   SENSEN_OFFLINE=1 VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json xvfb-run -a \
##     godot --path <project> --rendering-method mobile --rendering-driver vulkan --resolution 540x960 \
##     --script res://tools/dev/dynamic_farm/pizza_next_customer_probe.gd -- serve|letgo|mixed
## A hitch is "<ms since the change began> <frame ms> (drawing <ms>) [what changed in it]".
const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const HITCH_MS := 40.0
## The shift's five looks (seeds as a server's are: any whole number); none the same.
const LOOKS := [2919301147, 1407733, 77, 3141592653, 2718281828]
const ORDER := {"personality": "easygoing", "critic": false, "vague": false, "asked": false, "split": false,
	"halves": {"L": {"sauce": "tomato", "cheese": true, "toppings": {"pepperoni": "normal"}, "season": []},
		"R": {"sauce": "tomato", "cheese": true, "toppings": {"pepperoni": "normal"}, "season": []}}, "slices": 6,
	"special": "corn", "difficulty": 4, "patience_ms": 121000, "name": "Pepperoni"}

## The server's pizza commands for this probe: an open shift of five, a serve paid Perfect, a let go, the next 1.5 s on.
class Store extends RefCounted:
	var farm := {}
	var version := 1
	func _init() -> void:
		var now := Time.get_ticks_msec()
		farm = {"v": 1, "level": 2, "coins": 100, "bag": {}, "energy": {"value": 100, "at": now, "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 0, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
				"last": null, "sig": 0, "shifts": 1, "shift": {"id": 1, "opened_at": now, "size": 5, "results": []},
				"last_shift": null}}
		_next(now)
	func _reply(ok: bool) -> Dictionary:
		return {"ok": ok, "code": "", "index": 0, "farm": farm.duplicate(true), "farm_version": version,
			"server_time": Time.get_ticks_msec()}
	func read() -> Dictionary: return _reply(true)
	func send(_base: int, commands: Array) -> Dictionary:
		var c: Dictionary = commands[0]
		var p: Dictionary = farm.pizza
		match c.type:
			"pizza_drop":
				p.last = {"order_id": int(p.order.id), "result": "dropped", "at": Time.get_ticks_msec()}
				_after("dropped")
			"pizza_serve": return serve()
		version += 1
		return _reply(true)
	## The page's serve, as the server settles it: Perfect, the coins and a tip.
	func serve() -> Dictionary:
		var p: Dictionary = farm.pizza
		p.last = {"order_id": int(p.order.id), "result": "served", "at": Time.get_ticks_msec(), "score": 95, "tier": "perfect",
			"parts": {"toppings": 1, "sauce": 1, "cheese": 1, "bake": 1, "slices": 1, "box": 1}, "coins": 30, "tip": 4,
			"mood": "happy", "energy": 0, "served_ms": 40000}
		farm.coins = int(farm.coins) + 30
		p.served = int(p.served) + 1
		_after("served")
		version += 1
		return _reply(true)
	func _next(at: int) -> void:
		var p: Dictionary = farm.pizza
		p.seq = int(p.seq) + 1
		var o: Dictionary = ORDER.duplicate(true)
		o.id = p.seq
		o.no = Array(p.shift.results).size() + 1
		o.at = at
		o.look_seed = LOOKS[(o.no - 1) % LOOKS.size()]
		p.order = o
	func _after(result: String) -> void:
		var p: Dictionary = farm.pizza
		var o: Dictionary = p.order
		p.order = null
		p.shift.results.append({"no": int(o.no), "order_id": int(o.id), "result": result, "tier": "perfect", "coins": 30, "tip": 4})
		if Array(p.shift.results).size() < int(p.shift.size): _next(Time.get_ticks_msec() + 1500)
		else: p.shift = null

var page: Control
var _last_us := 0
var _frames: Array = []
var _logging := false
var _seen := {}
var _draw_ms := 0.0
var _pre_us := 0

func _initialize() -> void:
	_run.call_deferred()

func _pre_draw() -> void: _pre_us = Time.get_ticks_usec()
func _post_draw() -> void: _draw_ms = float(Time.get_ticks_usec() - _pre_us) / 1000.0

## Once a frame: the frame's length, its drawing, and what changed on the page since the last one.
func _process(_dt: float) -> bool:
	var now := Time.get_ticks_usec()
	if _logging and _last_us > 0: _frames.append([float(now - _last_us) / 1000.0, now, _draw_ms, _changes()])
	_last_us = now
	return false

func _changes() -> String:
	if page == null or not is_instance_valid(page): return ""
	var c: Control = page.customer
	var state := {"step": page.step, "result": page._result_up(), "rig": c.rig.get_instance_id() if c.rig != null else 0,
		"shown": c.rig != null and c.rig.visible, "move": str(c._move.clip) if c._move != null else "",
		"talk": is_instance_valid(page.talk) and page.talk.visible, "coins": page._coins.visible, "ticket": page.ticket.visible}
	var out := []
	for k in state:
		if _seen.get(k) != state[k]: out.append("%s=%s" % [k, state[k]])
	_seen = state
	return " ".join(out)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var mode: String = args[0] if args.size() > 0 else "serve"
	RenderingServer.frame_pre_draw.connect(_pre_draw)
	RenderingServer.frame_post_draw.connect(_post_draw)
	var report := {"mode": mode, "method": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(), "adapter": RenderingServer.get_video_adapter_name()}
	var store := Store.new()
	page = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": store, "parcel_id": "p-c500"})
	page.snapshot_dir = "user://c500_probe"
	root.add_child(page)
	# The first customer in (after the stand-in's warm-up), standing with their words.
	while not (page.step == "order" and is_instance_valid(page.talk)): await process_frame
	for i in 30: await process_frame
	var turns := []
	for k in 4:
		var serve := mode == "serve" or (mode == "mixed" and k % 2 == 0)
		var id := int(page.order.id)
		_seen = {}
		_changes()
		_frames.clear()
		_logging = true
		_last_us = Time.get_ticks_usec()
		var began := Time.get_ticks_usec()
		if serve:
			# The box handed over and the server's reply: as _submit gets it.
			page._show_serve(true)
			await process_frame
			page._settle_reply(await page.send([{"type": "pizza_serve", "order_id": id}]), id)
		else:
			page._let_go()
		# Until the next customer stands at the counter with their words.
		while not (page.step == "order" and int(page.order.get("id", 0)) != id and is_instance_valid(page.talk) and page.talk.visible):
			await process_frame
		for i in 10: await process_frame
		_logging = false
		turns.append(_summary("serve" if serve else "letgo", _frames, began))
	report["turns"] = turns
	print("PROBE ", JSON.stringify(report, "  "))
	quit()

func _summary(kind: String, frames: Array, began: int) -> Dictionary:
	var longest := 0.0
	var over := []
	var marks := []
	for f in frames:
		longest = maxf(longest, f[0])
		var at := float(f[1] - began) / 1000.0
		if f[0] > HITCH_MS: over.append("%.0f %.1f (drawing %.1f) [%s]" % [at, f[0], f[2], f[3]])
		if f[3] != "": marks.append("%.0f %.1f [%s]" % [at, f[0], f[3]])
	return {"kind": kind, "frames": frames.size(), "longest_ms": snappedf(longest, 0.1), "over": over, "marks": marks}
