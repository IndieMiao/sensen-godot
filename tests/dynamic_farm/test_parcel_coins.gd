extends SceneTree
## SEN-C-623: the coins capsule's feed (parcel_coins.gd). Every reply of the player's own parcel save leaves its coins
## for the account it was asked for; an older reply for the same parcel does not turn the number back; another
## account's coins are never shown; the capsule is the farm's (the same clay face, coin and number) and rolls to a new
## number. Headless, on the local stand-in for the parcel save.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_coins.gd
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_parcel_coins_%d" % OS.get_process_id()
const PARCEL := "p-coins-1"
const T0 := 1795392000000
var checks := 0
var failures := 0

func _initialize() -> void: _run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	_clean()
	ParcelCoins.forget()
	var me := ParcelCoins.current_user()
	_check(ParcelCoins.coins_now() == -1, "nothing read yet: no coins")
	var capsule := ParcelCoins.Capsule.new(true)
	root.add_child(capsule)
	await process_frame
	_check(not capsule.visible, "a following capsule hides with nothing to show (no 0)")
	# The farm's look (dynamic_farm.gd C-186): cream clay, the big coin 26 on the left, the number right-aligned.
	var box := capsule.get_theme_stylebox(&"panel") as StyleBoxFlat
	_check(capsule.name == "Coins" and capsule.custom_minimum_size == Vector2(56, 32) and capsule.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and box != null and box.content_margin_left == 2.0 and box.content_margin_right == 10.0, "the farm's capsule: 32 high, at least 56, 2 / 10 in, no taps")
	_check(capsule.icon.texture == UiArt.COIN and capsule.icon.custom_minimum_size == Vector2(26, 26)
		and capsule.label.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT, "the big coin 26 and the number right-aligned")
	# The local stand-in's answers go to the feed.
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	var farm := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"crop_carrot": 3},
		"welcomed_at": T0, "coins": 20})
	store._save(farm, 4)
	store.read()
	await process_frame
	_check(ParcelCoins.coins_now() == 20 and capsule.visible and capsule.label.text == "20", "a read's coins show (%s)" % capsule.label.text)
	var sold: Dictionary = store.send(4, [{"type": "sell", "item": "crop_carrot", "count": 1}])
	_check(sold.get("ok", false) and ParcelCoins.coins_now() == int(sold.farm.coins) and int(sold.farm.coins) > 20,
		"a sale's reply moves them (%s)" % [sold.get("farm", {}).get("coins")])
	_check(await _wait_for(func(): return capsule.label.text == str(sold.farm.coins)), "the capsule rolls to the new number")
	# A buy (seeds at Jasmine's counter) takes coins: the capsule rolls down to the reply's number.
	var bought: Dictionary = store.send(5, [{"type": "buy", "item": "seed_carrot", "count": 1, "price": 9}])
	_check(bought.get("ok", false) and ParcelCoins.coins_now() == int(bought.farm.coins) and int(bought.farm.coins) < int(sold.farm.coins),
		"a buy's reply moves them down (%s, %s)" % [bought.get("code", ""), bought.get("farm", {}).get("coins")])
	_check(await _wait_for(func(): return capsule.label.text == str(bought.farm.coins)), "the capsule rolls down to it")
	sold = bought
	# An answer from before the sale (version 4) does not turn the number back.
	ParcelCoins.seen({"ok": true, "farm": {"coins": 20}, "farm_version": 4}, PARCEL, me)
	_check(ParcelCoins.coins_now() == int(sold.farm.coins), "an older reply of the same parcel is not taken")
	# A refusal carries the save as it is: still the server's number.
	var refused: Dictionary = store.send(1, [{"type": "sell", "item": "crop_carrot", "count": 1}])
	_check(not refused.get("ok", true) and ParcelCoins.coins_now() == int(sold.farm.coins), "a refusal's save keeps the number")
	# Another account's coins never show here; the capsule hides until this account's save is read.
	ParcelCoins.publish(999, me + "-other", "p-other", 1)
	await process_frame
	_check(ParcelCoins.coins_now() == -1 and not capsule.visible, "another account's coins are not shown")
	store.read()
	await process_frame
	_check(capsule.visible and ParcelCoins.coins_now() == int(sold.farm.coins), "this account's next read shows its own again")
	capsule.allowed = false
	_check(not capsule.visible, "a space that says no (the map without a home) hides it")
	capsule.allowed = true
	_check(capsule.visible, "… and shows it again")
	# A capsule the farm feeds itself (not following) keeps its own number.
	var own := ParcelCoins.Capsule.new(false)
	root.add_child(own)
	await process_frame
	_check(not own.visible, "the farm's own capsule waits for its save")
	own.show_coins(7)
	_check(own.visible and own.label.text == "7", "and shows what the farm gives it")
	ParcelCoins.publish(55, me, PARCEL, 99)
	await process_frame
	_check(own.label.text == "7", "the feed does not move it")
	ParcelCoins.forget()
	await process_frame
	_check(not capsule.visible, "forgotten (a home given up): hidden")
	capsule.queue_free()
	own.queue_free()
	await process_frame
	_clean()
	DirAccess.remove_absolute(DIR)
	print("PARCEL_COINS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _wait_for(cond: Callable, secs := 5.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call():
		if Time.get_ticks_msec() > deadline: return false
		await process_frame
	return true

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
