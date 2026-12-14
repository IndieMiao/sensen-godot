extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## SEN-C-796 (R40 / R50, C-748 final §12): the pier's ten fishing spots on the shipped rules, a save at Fishing 7 with the
## Carbon Rod (Dock … Deep Water open, Night Rail … Salmon Point locked):
##   - a sign over each spot's stretch (SpotTags): its level and name, a fish when open, a lock while locked; a Fishing
##     level reached opens the next one's sign; the signs step aside while the panel is up;
##   - a tap on the water by a locked spot walks to the nearest open one (C-297's rule among open spots only), a tap by an
##     open one fishes there; the cast names a point in that spot;
##   - the panel's lines: a locked spot's refusal (`Fishing Lv9 needed`, `Carbon Rod needed`), and a catch at Deep Water
##     (×1.15; 0.9 coins carried in the save, so any fish pays) says its coins after the fish (`+1 coin`, `+2 coins`) and
##     the save has them.
## On helpers of test_parcel_pier.gd, in a file of its own (the CI per-file limit).
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_spots.gd

## A point on the fishing edge in each spot (test_parcel_fishing.gd _spots, the shared cases' AT).
const AT := {"dock": [2.21, 6.3], "deep_water": [1.0, 0.93], "night_rail": [8.43, 0.98]}

func _run() -> void:
	summary = "PARCEL_PIER_SPOTS"
	_clean()
	ParcelFarm.RulesSource.reset()   # the shipped rules, ten spots
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	_slow_frames()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var f: Dictionary = ParcelFarm.rules().fishing
	_check((f.get("spots", []) as Array).size() == 10, "the shipped rules have ten fishing spots")
	var store := _flaky("spots")
	var inner: RefCounted = store.inner
	var farm: Dictionary = inner._load().farm
	farm.bag["rod_starter"] = 1
	farm.bag["rod_carbon"] = 1
	farm["skills"] = {"xp": {"fishing": float(ParcelFarm.rules().skills.list.fishing.xp[5])}, "firsts": []}   # Fishing 7
	farm["fishing"] = {"cast": null, "casts": 0, "caught": {}, "landed_at": null, "gifted_at": T0 - 86400000,
		"bought": {"day": null, "counts": {}}, "last": null, "bites": 0, "carry": 0.9}
	inner._save(farm, 4)
	var pier := _open_pier(store)
	await _until_read(pier)
	pier.panel.auto_play = true
	await _signs(pier)
	_plans(pier)
	_lines(pier)
	await _catch(pier, store)
	_finish(router, real_router)

func _signs(pier: Node3D) -> void:
	var tags = pier.spot_tags
	var open := []
	var locked := []
	for id in tags.signs:
		(open if tags.is_open(id) else locked).append(id)
	_check(open == ["dock", "spinner_point", "mackerel_run", "deep_water"]
		and locked == ["night_rail", "reed_corner", "worm_bank", "deep_channel", "eel_rocks", "salmon_point"],
		"at Fishing 7 with the Carbon Rod the Dock … Deep Water are open, the rest locked (%s | %s)" % [open, locked])
	var deep: PanelContainer = tags.signs.deep_water.tag
	var night: PanelContainer = tags.signs.night_rail.tag
	_check((deep.get_node("Row/Name") as Label).text == "Lv7 Deep Water" and (night.get_node("Row/Name") as Label).text == "Lv9 Night Rail",
		"the signs read their level and name")
	_check((deep.get_node("Row/Icon") as TextureRect).texture == tags.FISH_ICON and (night.get_node("Row/Icon") as TextureRect).texture == tags.LOCK_ICON
		and is_equal_approx(night.modulate.a, tags.LOCKED_ALPHA) and is_equal_approx(deep.modulate.a, 1.0), "open: a fish; locked: a lock, dimmed")
	# Each sign stands off its stretch over the water, never on the deck where the player walks.
	for sp: Dictionary in ParcelFarm.rules().fishing.spots:
		var a: Vector3 = tags.signs[sp.id].anchor
		_check(not Geometry2D.is_point_in_polygon(Vector2(a.x, a.z), pier.walk_polygon), "%s's sign stands off the deck (%s)" % [sp.id, a])
	# The arrival view shows the Dock's sign at least.
	await _until(func() -> bool: return false, 0.3)
	_check(tags.signs.dock.tag.visible, "the Dock's sign is on the screen at the foot")
	# Fishing 9 reached: Night Rail's sign opens.
	var up: Dictionary = pier.farm.duplicate(true)
	up.skills.xp.fishing = float(ParcelFarm.rules().skills.list.fishing.xp[7])
	tags.refresh(ParcelFarm.rules(), up)
	_check(tags.is_open("night_rail") and not tags.is_open("reed_corner"), "Fishing 9: Night Rail opens, Reed Corner still locked")
	tags.refresh(ParcelFarm.rules(), pier.farm)

func _water_by(pier: Node3D, p: Array) -> Vector3:
	var at := Vector2(float(p[0]), float(p[1]))
	for r in [2.5, 3.0, 2.0]:
		for a in range(0, 360, 10):
			var w := at + Vector2.from_angle(deg_to_rad(a)) * float(r)
			if Geometry2D.is_point_in_polygon(w, pier.water_polygon) and not Geometry2D.is_point_in_polygon(w, pier.walk_polygon) \
					and not Geometry2D.is_point_in_polygon(at + (w - at) * 0.3, pier.walk_polygon):
				return Vector3(w.x, pier.water_y, w.y)
	return Vector3.INF

func _spot_id(plan: Dictionary) -> String:
	return str(Fishing.spot_at(ParcelFarm.rules().fishing, plan.get("spot")).get("id", "")) if plan.has("spot") else ""

func _plans(pier: Node3D) -> void:
	var at_night := Vector3(AT.night_rail[0], 0, AT.night_rail[1])
	var by_night: Dictionary = pier.cast_plan(_water_by(pier, AT.night_rail), at_night)
	_check(not by_night.is_empty() and pier.spot_tags.is_open(_spot_id(by_night)),
		"standing at Night Rail (locked), a tap on its water walks to an open spot (%s)" % _spot_id(by_night))
	var at_deep := Vector3(AT.deep_water[0], 0, AT.deep_water[1])
	var by_deep: Dictionary = pier.cast_plan(_water_by(pier, AT.deep_water), at_deep)
	_check(_spot_id(by_deep) == "deep_water", "standing at Deep Water, a tap on its water fishes there (%s)" % _spot_id(by_deep))
	var dock: Dictionary = pier.cast_plan(_water_by(pier, AT.dock), Vector3(AT.dock[0], 0, AT.dock[1]))
	_check(_spot_id(dock) == "dock", "at the foot a tap fishes from the Dock (%s)" % _spot_id(dock))

func _lines(pier: Node3D) -> void:
	var P = pier.panel
	_check(P._refusal({"code": "SPOT_LOCKED", "detail": {"spot": "night_rail", "fishing": 9, "level": 7, "need": 9, "rod": "rod_carbon"}}) == "Fishing Lv9 needed",
		"a locked spot's refusal: Fishing Lv9 needed")
	var rod_line: String = P._refusal({"code": "SPOT_LOCKED", "detail": {"spot": "deep_water", "fishing": 7, "level": 7, "rod": "rod_carbon"}})
	_check(rod_line == "%s needed" % load("res://modules/dynamic_farm/parcel_items.gd").name_of("rod_carbon"), "without the rod: %s" % rod_line)

func _catch(pier: Node3D, store: FlakyStore) -> void:
	var coins_before := int(pier.farm.coins)
	pier.walk_to(Vector3(AT.deep_water[0], 0, AT.deep_water[1]))
	await _until(func() -> bool: return not pier.actor.mover.is_moving(), WALK_S)
	var said := {}
	pier.panel.stowed.connect(func(line: Dictionary): said.merge(line), CONNECT_ONE_SHOT)
	_check(pier._cast_toward(_water_by(pier, AT.deep_water), false), "a tap on Deep Water's water")
	await _until(func() -> bool: return pier.panel.visible, WALK_S)
	await process_frame
	var cast_site := str(Fishing.spot_at(ParcelFarm.rules().fishing, pier.cast_spot()).get("id", ""))
	_check(cast_site == "deep_water", "the cast names a point at Deep Water (%s)" % cast_site)
	_check(not pier.spot_tags.signs.deep_water.tag.visible, "the signs step aside while the panel is up")
	await _until(func() -> bool: return not said.is_empty(), REEL_S + REPLY_S)
	var saved: Dictionary = store.inner._load().farm
	var fs := Fishing.fishing_of(saved.fishing)
	var last: Dictionary = fs.last if fs.last is Dictionary else {}
	_check(str(last.get("result", "")) == "landed" and int(last.get("coins", 0)) >= 1 and int(saved.coins) == coins_before + int(last.coins),
		"the first bite lands at Deep Water and pays its coins per cast (%s, %d → %d)" % [last, coins_before, int(saved.coins)])
	var n := int(last.get("coins", 0))
	_check(str(said.get("text", "")).ends_with(" · +%d %s" % [n, "coin" if n == 1 else "coins"]) and str(said.text).begins_with("Got "),
		"the catch's line says its coins after the fish (%s)" % said.get("text", ""))
	# C-796#21 (C-45): one coin is singular.
	var P = pier.panel
	_check(P.coins_text("Got Pond Crucian ×1", 1) == "Got Pond Crucian ×1 · +1 coin" and P.coins_text("Got Silver Sturgeon ×1", 12) == "Got Silver Sturgeon ×1 · +12 coins",
		"the coins after the fish: +1 coin, +12 coins")
	await _until(func() -> bool: return false, 0.2)
	_check(pier.spot_tags.signs.deep_water.tag.visible, "the signs are back once the panel stows")
