extends SceneTree
## The 0.4.7 crops (C-231): the client copy of the rules against the server on the shared cases (fixtures/crop_cases.json,
## also run by server/test/parcels/farm.test.ts: buying from each crop's level, sowing, watering, ripening, selling, the
## cows' 5 corn and the barn owners' 10 corn), malformed crop levels and barn grants refused as the server refuses them,
## each crop's own six stages from C-230's models (owner SEN-Q-346), the seed the key sows, the items' names and icons,
## and Jasmine's shelf (one row a seed, two and a half shown, `Farm Lv2 needed` below a crop's level).
## C-309 (0.4.8, SEN-C-306 §4, owner SEN-Q-468): pineapple and sweet potato from Lv5, strawberry Lv6, melon Lv7 through the
## same shared cases (regenerated), P0 names, the Harvest line and the shelf's level keys. C-346 (owner SEN-Q-493): their own
## six stages from C-333's models, untinted, and C-333's item icons for the crops and their seeds.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_crops.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Guide = preload("res://modules/dynamic_farm/parcel_guide.gd")
## Loaded at run time: these use autoloads (Localization, Avatar), which a preload here would compile before.
var ParcelItems: GDScript
var Counter: GDScript
const T0 := 1795406400000
const NEW_CROPS := ["crop_wheat", "crop_potato", "crop_cabbage", "crop_corn", "crop_pumpkin"]
## C-346: the 0.4.8 crops (C-309) and their own C-333 libraries.
const CROPS_048 := {"crop_pineapple": "pineapple", "crop_sweet_potato": "sweet_potato", "crop_strawberry": "strawberry", "crop_melon": "melon"}
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	ParcelItems = load("res://modules/dynamic_farm/parcel_items.gd")
	Counter = load("res://scenes/dynamic_farm/parcel_counter.gd")
	_cases()
	_rules()
	_art()
	_sowing()
	_items()
	_guide()
	await _shelf()
	print("CROP_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## Every shared case gives the server's result on the client, and leaves its input save as it was.
func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/crop_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 20 and shared.grants.size() >= 5, "crop cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "crops": r.state.crops, "bag": r.state.bag, "coins": r.state.coins, "energy": r.state.energy,
			"pail_water": r.state.pail_water, "drops": r.state.drops} if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "crop case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "crop case '%s': the input save is untouched" % c.name)
	for g: Dictionary in shared.grants:
		var farm := ParcelFarm.normalize(g.farm)
		var r = ParcelFarm.grant(rules, farm, int(g.now))
		var got = {"gift": r.gift, "bag": r.state.bag, "grants": r.state.grants} if r != null else null
		_check(JSON.stringify(_ints(got), "", true) == JSON.stringify(_ints(g.expect), "", true),
			"grant '%s': %s, server %s" % [g.name, JSON.stringify(_ints(got)), JSON.stringify(g.expect)])

## The shipped crops and their levels; a crop level or a barn grant out of the server's bounds refuses the rules.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	# SEN-C-775 (R14): every seed by Farming level (skills.farming), no crop has a farm level any more; twelve more crops.
	var levels := {}
	for crop: String in rules.crops: levels[crop] = ParcelFarm.seed_skill(rules, str(rules.crops[crop].seed))
	_check(levels == {"crop_carrot": 1, "crop_wheat": 1, "crop_potato": 1, "crop_cabbage": 2, "crop_corn": 2, "crop_pumpkin": 5,
		"crop_pineapple": 6, "crop_sweet_potato": 6, "crop_strawberry": 8, "crop_melon": 10, "crop_pea": 2, "crop_lettuce": 3, "crop_beet": 4,
		"crop_tomato": 4, "crop_soybean": 4, "crop_onion": 5, "crop_cotton": 7, "crop_grape": 9, "crop_chili": 11, "crop_tea": 12,
		"crop_sunflower": 14, "crop_artichoke": 16, "crop_golden_pumpkin": 11} and rules.crops.values().all(func(c): return not c.has("min_level")),
		"rules: the 23 crops (SEN-C-780: the golden pumpkin, its gold seed not sold but sown from Lv11) and each one's Farming level (C-748 final §6): %s" % [levels])
	# C-309 (SEN-C-306 §4.1): seed price, sell price, yield, sowing Energy, seconds.
	var table := {"crop_pineapple": [20, 25, 1, 4, 120], "crop_sweet_potato": [15, 10, 2, 4, 80], "crop_strawberry": [17, 8, 3, 6, 100],
		"crop_melon": [20, 27, 1, 6, 120]}
	for crop: String in table:
		var c: Dictionary = rules.crops[crop]
		var row: Array = table[crop]
		_check([int(rules.economy.buy_prices[c.seed]), int(rules.economy.sell_prices[crop]), int(c.yield), int(c.energy), int(c.grow_seconds)] == row,
			"rules: %s as SEN-C-306 §4.1: %s" % [crop, row])
	# C-309 (SEN-C-306 §4.3) had Lv6 and Lv7; SEN-C-754 (C-748 §4, farm-levels-v9) runs to Lv15: Lv6 1,100 + 29 + 23, Lv7 1,400 + 36 + 29.
	var levels_67: Array = rules.farm_levels.slice(4, 6).map(func(l): return [int(l.level), int(l.coins), int(l.items.wood), int(l.items.stone)])
	_check(levels_67 == [[6, 1100, 29, 23], [7, 1400, 36, 29]] and rules.farm_levels.size() == 14, "rules: Lv6 1,100 + 29 + 23, Lv7 1,400 + 36 + 29, up to Lv15: %s" % [levels_67])
	_check(rules.building_grants == {"barn_corn": {"building": "barn", "items": {"crop_corn": 10}}}, "rules: a barn's owner gets 10 corn once")
	_check(rules.buildings.barn.livestock.feed == "crop_corn" and rules.buildings.barn.livestock.feed_amount == 5, "rules: the cows eat 5 corn")
	_check(ParcelFarm.seed_level(rules, "seed_pumpkin") == 1 and ParcelFarm.seed_skill(rules, "seed_pumpkin") == 5
		and ParcelFarm.seed_skill(rules, "seed_wheat") == 1 and ParcelFarm.seed_skill(rules, "milk") == 1,
		"rules: a seed's Farming level is its crop's, anything else 1; no farm level")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	for bad in [0, 100, 1.5, "2", null]:
		var r := raw.duplicate(true)
		r.crops.crop_corn.min_level = bad
		_check(ParcelFarm.parse_rules(r).is_empty(), "rules: a crop level of %s is refused" % [bad])
	for bad in [[], "barn", {"x": {"building": "tower", "items": {"crop_corn": 1}}}, {"x": {"building": "barn", "items": {}}},
			{"x": {"building": "barn", "items": {"crop_corn": 0}}}, {"x": {"building": "barn"}}, {"watering": {"building": "barn", "items": {"crop_corn": 1}}}]:
		var r := raw.duplicate(true)
		r.building_grants = bad
		_check(ParcelFarm.parse_rules(r).is_empty(), "rules: a barn grant %s is refused" % [JSON.stringify(bad)])
	var none := raw.duplicate(true)
	none.erase("building_grants")
	_check(not ParcelFarm.parse_rules(none).is_empty() and ParcelFarm.parse_rules(none).building_grants == {}, "rules: no barn grant, none given")

## Each crop draws its own six stages from its own model (C-230), on the same soil, timing and chunks as the carrot.
func _art() -> void:
	var art := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x, 0, -cell.y), 0.8)
	var soil := {}
	var crops := {}
	var x := 0
	for crop: String in CropArt.CROPS:
		var grow := int(ParcelFarm.rules().crops[crop].grow_seconds) * 1000
		# One just watered (sowing), one half grown, one ripe.
		for i in 3:
			var key := "%d,%d" % [x, i]
			soil[key] = CropArt.WET
			var at: int = T0 - int([0, grow / 2, grow][i])
			crops[key] = {"crop": crop, "planted_at": at, "watered_at": at, "ripe_at": at + grow}
		x += 1
	add_child_safe(art)
	art.sync(soil, crops, T0)
	var counts := art.crop_counts()
	_check(counts.keys().size() == 10, "art: ten crops drawn: %s" % [counts.keys()])
	for crop: String in CropArt.CROPS:
		var per: Array = counts.get(crop, [])
		_check(per.size() == 7 and per[0] == 0 and per[1] == 1 and per[CropArt.MATURE] == 1 and per.reduce(func(a, b): return a + b, 0) == 3,
			"art: %s draws one sowing, one growing and one ripe plant: %s" % [crop, per])
		var source := (CropArt.CROPS[crop][0] as PackedScene).instantiate()
		var plants: Array = CropArt.CROPS[crop][1]
		var own := true
		for stage in range(1, 7):
			var layer = art.stage_layer(crop, stage)
			var mesh := (source.get_node(NodePath(plants[stage - 1])) as MeshInstance3D).mesh
			own = own and layer != null and layer.mesh == mesh
			var box: AABB = layer.mesh.get_aabb() if layer != null else AABB()
			# C-230's crops stay within their cell (its review); the carrot's leaves were never held to that.
			own = own and (crop == CropArt.CARROT or (box.size.x <= 1.0 and box.size.z <= 1.0))
		source.free()
		_check(own, "art: %s's six stages are its library's meshes (C-230's within one cell)" % crop)
		_check(art.ripe_layer(CropArt.MATURE, crop) and not art.ripe_layer(1, crop), "art: only %s's mature stage sways as ripe" % crop)
	_check(art.counts().stages.reduce(func(a, b): return a + b, 0) == 30 and art.counts().stages[CropArt.MATURE] == 10,
		"art: 30 plants in all: %s" % [art.counts()])
	_check(art.counts().soil == {"dry": 0, "wet": 30}, "art: one wet block a cell")
	# C-346: the 0.4.8 crops grow on their own C-333 stages, untinted: each stage's sway material carries its mesh's own
	# painted atlas (C-333's orchard_patch) and colour, as every other crop's does.
	for crop: String in CROPS_048:
		var lib := "res://assets/dynamic_farm/kitchen_garden/%s_stages.glb" % CROPS_048[crop]
		var own := (CropArt.CROPS[crop][0] as PackedScene).resource_path == lib and (CropArt.CROPS[crop] as Array).size() == 2
		for stage in range(1, 7):
			var layer = art.stage_layer(crop, stage)
			var painted := (layer.mesh as Mesh).surface_get_material(0) as StandardMaterial3D
			var mat := layer.material_override as ShaderMaterial
			own = (own and painted != null and painted.albedo_texture != null
				and painted.albedo_texture.resource_path.ends_with("kitchen_garden/orchard_patch.png")
				and mat.get_shader_parameter(&"albedo_tex") == painted.albedo_texture
				and (mat.get_shader_parameter(&"albedo") as Color).is_equal_approx(painted.albedo_color))
		_check(own, "art: %s grows on its own %s_stages.glb, untinted, on C-333's atlas" % [crop, CROPS_048[crop]])
	# A crop the client has no art for shows the soil only; the carrot's layers are what they were.
	art.sync({"0,0": CropArt.DRY}, {"0,0": {"crop": "crop_mystery", "planted_at": T0, "ripe_at": T0}}, T0)
	_check(art.counts().stages == [1, 0, 0, 0, 0, 0, 0] and art.crop_counts().is_empty(), "art: an unknown crop is soil only")
	_check(art._stages == art._crop_stages["crop_carrot"], "art: the carrot's layers stay where they were")
	art.set_sway(false)
	art.set_clock(3.0)
	var all_off := true
	for crop: String in CropArt.CROPS:
		var mat := art.stage_layer(crop, CropArt.MATURE).material_override as ShaderMaterial
		all_off = all_off and not bool(mat.get_shader_parameter(&"sway_enabled")) and is_equal_approx(float(mat.get_shader_parameter(&"crop_clock")), 3.0)
	_check(all_off, "art: sway off and the clock reach every crop")
	art.queue_free()

func add_child_safe(node: Node) -> void:
	root.add_child(node)

## The key sows the seed picked (the Seeds end's), else the first of the rules' crops whose seed the bag holds.
func _sowing() -> void:
	var rules := ParcelFarm.rules()
	var state := ParcelFarm.empty_state()
	state.bag = {"seed_carrot": 2, "seed_corn": 1, "seed_wheat": 4}
	_check(Space.sow_crop(rules, state, "seed_corn") == "crop_corn" and Space.sow_crop(rules, state, "seed_pumpkin") == ""
		and Space.sow_crop(rules, state, "") == "" and Space.sow_crop(rules, state, "hoe_starter") == "", "sowing: a picked seed in the bag names its crop")
	var data := {"by_cell": {Vector2i(1, 1): {"zone": "core"}}}
	state.tilled = ["1,1"]
	var sow := func(seed: String) -> Dictionary: return Space.action(rules, data, {}, {}, state, Vector2i(1, 1), T0, seed).command
	_check(sow.call("seed_corn") == {"type": "sow", "cell": "1,1", "crop": "crop_corn"}, "sowing: the picked corn")
	_check(sow.call("seed_wheat").crop == "crop_wheat", "sowing: the picked wheat")
	_check(sow.call("").crop == "crop_carrot" and sow.call("seed_pumpkin").crop == "crop_carrot", "sowing: nothing picked (or not in the bag): the carrot first")
	state.bag = {"seed_potato": 1}
	_check(sow.call("").crop == "crop_potato", "sowing: the bag's only seed")
	state.bag = {"seed_melon": 1, "seed_strawberry": 2}
	_check(sow.call("seed_strawberry").crop == "crop_strawberry" and sow.call("seed_melon").crop == "crop_melon", "sowing: the picked 0.4.8 seed")

## Names (plain English until PM's C-45 final) and icons: the produce shows C-230's item art; SEN-C-681: each seed its
## own SEN-C-680 seed bag (icon_item_seed_<crop>), never its crop's picture.
func _items() -> void:
	var names := {"crop_wheat": "Wheat", "seed_wheat": "Wheat Seeds", "crop_potato": "Potato", "seed_potato": "Potato Seeds",
		"crop_cabbage": "Cabbage", "seed_cabbage": "Cabbage Seeds", "crop_corn": "Corn", "seed_corn": "Corn Seeds",
		"crop_pumpkin": "Pumpkin", "seed_pumpkin": "Pumpkin Seeds"}
	for id: String in names:
		_check(ParcelItems.name_of(id) == names[id] and ParcelItems.icon_of(id) != null, "items: %s is %s with an icon" % [id, names[id]])
	for crop: String in NEW_CROPS:
		var art := crop.trim_prefix("crop_")
		_check(ParcelItems.icon_of(crop) == UiArt.item(art) and UiArt.item(art) != null, "items: %s shows C-230's icon_item_%s" % [crop, art])
	for crop: String in NEW_CROPS:
		var seed := "seed_" + crop.trim_prefix("crop_")
		_check(ParcelItems.icon_of(seed).resource_path == "res://assets/ui/v3/items/icon_item_%s.png" % seed
			and ParcelItems.icon_of(seed) != ParcelItems.icon_of(crop), "items: %s shows SEN-C-680's icon_item_%s, not its crop's" % [seed, seed])
	# C-309: P0's names. C-346: the crops and their seeds show C-333's v3 item art.
	var names_048 := {"crop_pineapple": "Pineapple", "seed_pineapple": "Pineapple Seeds", "crop_sweet_potato": "Sweet Potato",
		"seed_sweet_potato": "Sweet Potato Seeds", "crop_strawberry": "Strawberry", "seed_strawberry": "Strawberry Seeds", "crop_melon": "Melon",
		"seed_melon": "Melon Seeds"}
	for id: String in names_048:
		_check(ParcelItems.name_of(id) == names_048[id] and ParcelItems.icon_of(id) != null, "items: %s is %s with an icon" % [id, names_048[id]])
	for id: String in names_048:
		var file := "icon_item_" + id.trim_prefix("crop_")
		_check(ParcelItems.icon_of(id).resource_path == "res://assets/ui/v3/items/%s.png" % file, "items: %s shows C-333's %s" % [id, file])
	var lead: Array = ParcelItems.bag_order({"crop_melon": 1, "seed_melon": 1, "crop_carrot": 2, "seed_pineapple": 1, "wood": 3})
	_check(lead == ["seed_pineapple", "seed_melon", "crop_carrot", "crop_melon", "wood"], "items: the 0.4.8 seeds and crops follow in level order: %s" % [lead])

## The Harvest line names a ripe 0.4.7 crop; a ripe carrot (or nothing ripe) keeps the carrot's line.
func _guide() -> void:
	var ripe := func(crop: String) -> Dictionary: return {"crop": crop, "planted_at": T0 - 200000, "watered_at": T0 - 200000, "ripe_at": T0 - 1}
	var farm := {"crops": {"1,1": ripe.call("crop_pumpkin")}}
	_check(Guide.step(farm, T0) == "harvest" and Guide.text_for("harvest", farm, T0) == "Your pumpkin is ripe. Press Harvest!", "guide: a ripe pumpkin is named")
	farm.crops = {"1,1": ripe.call("crop_corn"), "2,1": ripe.call("crop_carrot")}
	_check(Guide.text_for("harvest", farm, T0) == "Your corn is ripe. Press Harvest!", "guide: the first ripe cell's crop")
	for crop: String in {"crop_pineapple": "pineapple", "crop_sweet_potato": "sweet potato", "crop_strawberry": "strawberry", "crop_melon": "melon"}:
		farm.crops = {"1,1": ripe.call(crop)}
		_check(Guide.text_for("harvest", farm, T0) == "Your %s is ripe. Press Harvest!" % Guide.CROP_WORDS[crop], "guide: a ripe %s is named" % crop)
	farm.crops = {"1,1": ripe.call("crop_carrot")}
	_check(Guide.text_for("harvest", farm, T0) == Guide.text("harvest") and Guide.text("harvest") == "Your carrot is ripe. Press Harvest!", "guide: a ripe carrot as before")
	_check(Guide.text_for("till", farm, T0) == Guide.text("till"), "guide: other lines unchanged")
	# C-281: the Sow line names the seed the key sows; Carrot Seeds (or no name) reads as before.
	_check(Guide.text_for("sow", farm, T0, "Corn Seeds") == "Press Sow to plant Corn Seeds in your soil.", "guide: Sow names the picked seed")
	_check(Guide.text_for("sow", farm, T0, "Carrot Seeds") == Guide.text("sow") and Guide.text_for("sow", farm, T0) == Guide.text("sow")
		and Guide.text("sow") == "Press Sow to plant Carrot Seeds in your soil.", "guide: carrot seeds as before")
	_check(Guide.text_for("till", farm, T0, "Corn Seeds") == Guide.text("till"), "guide: a seed name leaves other lines")

## Jasmine's shelf: a row per seed in the rules' order, three and a half shown (C-238; the rest scroll), the Farming level
## before the coins (SEN-C-775: seeds by Farming level, `Farming Lv2 needed`).
## SEN-C-778 (R47 / R48): the three starter seeds moved to the home stall (its shelf: the seeds and Timber and Stone), Jasmine
## keeps the seeds from Farming 2 on.
func _shelf() -> void:
	var rules := ParcelFarm.rules()
	var farm := ParcelFarm.empty_state()
	farm.coins = 30
	var counter: Variant = Counter.new(farm, rules.economy.sell_prices, {"name": "Jasmine", "role": "Market", "title": "Jasmine's Market"}, null,
		ParcelFarm.shop_prices(rules, ParcelFarm.MARKET_SHOP))
	root.add_child(counter)
	await process_frame
	# C-232: the tackle rows stay hidden until the first pier visit; SEN-C-775: the saplings until their farm level. The shelf
	# shows three and a half rows past three (its scroll, C-238).
	var ids: Array = counter.shelf_ids()
	_check(ids == ["seed_cabbage", "seed_corn", "seed_pumpkin", "seed_pineapple", "seed_sweet_potato",
		"seed_strawberry", "seed_melon", "seed_pea", "seed_lettuce", "seed_beet", "seed_tomato", "seed_soybean", "seed_onion", "seed_cotton",
		"seed_grape", "seed_chili", "seed_tea", "seed_sunflower", "seed_artichoke"], "shelf: a row per seed from Farming 2 on: %s" % [ids])
	# SEN-C-684: two and a half on a screen under 700 high (the tests' 360 × 640).
	var rows: float = Counter.ROWS_SHORT if root.get_visible_rect().size.y < Counter.SHORT_SCREEN else Counter.ROWS_SHOWN
	_check(counter.shelf_scroll.custom_minimum_size.y == rows * Counter.ROW_H and counter.shelf_scroll is TouchScrollContainer,
		"shelf: %s rows shown, the rest scroll (C-238, SEN-C-684)" % rows)
	var label := func(id: String) -> String: return str(counter.buy_spec(id).buttons[0].label)
	var kind := func(id: String) -> StringName: return counter.buy_spec(id).buttons[0].kind
	var farming := func(level: int) -> void:
		farm.skills = {"xp": {"farming": 0 if level <= 1 else int(rules.skills.list.farming.xp[level - 2])}, "firsts": []}
	var stall: Variant = Counter.stall(farm, "Home Stall", "home_stall")
	root.add_child(stall)
	await process_frame
	_check(stall.shelf_ids() == ["seed_carrot", "seed_wheat", "seed_potato", "wood", "stone"], "shelf: the home stall, no saplings: %s" % [stall.shelf_ids()])
	_check(str(stall.buy_spec("seed_wheat").buttons[0].label) == "Buy" and str(stall.buy_spec("seed_potato").buttons[0].label) == "Buy",
		"shelf: Farming 1 buys wheat and potato seeds (at the home stall)")
	stall.queue_free()
	_check(label.call("seed_cabbage") == "Farming Lv2 needed" and kind.call("seed_cabbage") == &"unavailable" and label.call("seed_corn") == "Farming Lv2 needed"
		and label.call("seed_pumpkin") == "Farming Lv5 needed", "shelf: cabbage and corn wait for Farming 2, pumpkin for 5 (the level before the coins)")
	farming.call(3)
	farm.coins = 5
	counter.refresh(farm)
	_check(label.call("seed_corn") == "Need 6 more coins" and label.call("seed_pumpkin") == "Farming Lv5 needed" and label.call("seed_lettuce") == "Need 3 more coins",
		"shelf: at Farming 3 corn and lettuce wait for coins, pumpkin still for Farming 5")
	farm.level = 15
	counter.refresh(farm)
	_check(label.call("seed_pumpkin") == "Farming Lv5 needed", "shelf: the farm level does not sell seeds any more")
	var keys := func() -> Array: return ["seed_pineapple", "seed_sweet_potato", "seed_strawberry", "seed_melon"].map(label)
	farming.call(6)
	farm.coins = 16
	counter.refresh(farm)
	_check(keys.call() == ["Need 4 more coins", "Buy", "Farming Lv8 needed", "Farming Lv10 needed"], "shelf: Farming 6: pineapple and sweet potato open, the coins next: %s" % [keys.call()])
	farming.call(16)
	farm.coins = 100
	counter.refresh(farm)
	_check(ids.all(func(id): return label.call(id) == "Buy"), "shelf: at Farming 16 with coins every seed buys")
	_check(counter.level_needed("seed_pumpkin") == 0 and counter.row_of("seed_pumpkin").buy != null and not counter.row_of("seed_pumpkin").buy.is_unavailable(),
		"shelf: the pumpkin row's Buy is live")
	# SEN-C-775: at farm Lv6 the lemon sapling joins the shelf, one at a time, 800 coins, after Farming 6.
	farm.level = 6
	farming.call(5)
	farm.coins = 900
	counter.refresh(farm)
	_check(counter.shelf_ids().has("sapling_lemon") and not counter.shelf_ids().has("sapling_apple") and label.call("sapling_lemon") == "Farming Lv6 needed",
		"shelf: the lemon sapling from farm Lv6, waiting for Farming 6")
	farming.call(6)
	farm.buildings = [{"id": 1, "type": "lemon_tree", "model": "lemon_tree", "x": 1, "y": 1, "width": 2, "depth": 2, "rotation": 0, "built_at": 0}]
	counter.refresh(farm)
	_check(label.call("sapling_lemon") == "Buy" and int(counter.buy_spec("sapling_lemon").price.each) == 880, "shelf: one lemon tree, the next sapling 880")
	counter.queue_free()
	await process_frame

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v
