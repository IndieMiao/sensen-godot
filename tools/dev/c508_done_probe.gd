extends SceneTree
## SEN-C-508 probe: the dressing room opened from the dynamic farm profile (the real push through AppRouter), its shop
## answered by a stand-in transport with network-like delays, a hair chosen and Done pressed; the room pops and the
## profile comes back. Prints PROBE lines; a crash ends the process without `PROBE done`.
##   xvfb-run godot --path . --rendering-driver vulkan --rendering-method mobile --script res://tools/dev/c508_done_probe.gd -- [rounds]

var coins := 1000
var version := 3
var bought := {}

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await process_frame

## Answers come from a node's _process, as HTTPRequest's do (its request_completed is emitted while the tree
## processes its nodes), not from a timer.
class Wire extends Node:
	signal done
	var left := 15
	func _process(_dt: float) -> void:
		left -= 1
		if left == 0:
			done.emit()
			queue_free()

func _transport(method: String, url: String, _headers: PackedStringArray, text: String):
	var wire := Wire.new()
	root.add_child(wire)
	await wire.done
	var path := url.substr(url.find("/v1") + 3) if url.find("/v1") >= 0 else url
	print("PROBE request ", method, " ", path)
	if method == "GET" and path.begins_with("/parcels/mine/wardrobe"):
		return ApiClient.Response.new(true, 200, {"bought": bought.duplicate(), "coins": coins, "farm_version": version,
			"shop": [{"part": "hairhat21", "price": 60, "owned": false}, {"part": "backpack1", "price": 800, "owned": false}]})
	if method == "POST" and path.begins_with("/parcels/mine/commands"):
		for cmd in (JSON.parse_string(text) as Dictionary).commands:
			if cmd.type == "buy":
				coins -= 60 if cmd.item == "hairhat21" else 800
				bought[cmd.item] = version
			print("PROBE command ", cmd.type)
		version += 1
		return ApiClient.Response.new(true, 200, {"parcel": {"farm_version": version, "farm": {"coins": coins, "parts_bought": bought.duplicate()}}})
	return ApiClient.Response.new(true, 404, {"code": "NOT_FOUND"})

func _run() -> void:
	var rounds := int(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args().size() > 0 else 3
	var avatar: Node = root.get_node("Avatar")
	avatar.store.base_dir = "user://c508_probe_store"
	avatar.user_id = "c508probe"
	var net: Node = root.get_node("Net")
	net.client.token = "probe"
	net.client.transport = _transport
	var backdrop := ColorRect.new()
	backdrop.color = Color("9FB98A")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var Host: GDScript = load("res://scenes/dynamic_farm/parcel_profile.gd")
	var host: Control = Host.open(backdrop)
	await _frames(60)
	var hairs: Array = avatar.catalog.parts_for_slot(&"hairHat")
	for r in rounds:
		if r % 4 != 0: bought.erase("hairhat21")
		var room: Node = host.edit_look()
		print("PROBE round ", r, " room ", room != null)
		await _frames(120)
		room.parts_panel._show_slot(&"hairHat", true)
		await _frames(30)
		# Round 0: an owned hair; 1: one on sale, Done, Buy & save; 2: one on sale, Done, Save without them; 3: bought
		# with the bar's Buy, then Done.
		var mode := r % 4
		var part: String = hairs[(r + 1) % hairs.size()].id if mode == 0 else "hairhat21"
		room.parts_panel._select_part(&"hairHat", part)
		for i in 600:
			if not room.rig.is_busy(): break
			await process_frame
		await _frames(10)
		if mode == 3:
			room._ask_buy(part)
			await _frames(30)
			room.shop_dialog.primary.emit()
			await _frames(60)
		room._on_done()
		await _frames(60)
		if mode == 1 or mode == 2:
			print("PROBE asked ", room.shop_dialog != null)
			if mode == 1: room.shop_dialog.primary.emit()
			else: room.shop_dialog.secondary.emit()
		await _frames(240)
		print("PROBE round ", r, " back ", not is_instance_valid(room))
	print("PROBE done")
	quit()
