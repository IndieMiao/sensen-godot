extends RefCounted
## The first visit's next step on one's own parcel, read from the save alone, so a parcel reopened halfway picks up at
## the same step. 0.4.2 (C-35): place the cottage, till, sow, harvest. 0.4.3 (C-61) goes on from the first carrot:
## sell it at the Market, gather round the yard, sell what was gathered, then take the Coop Blueprint from the
## Carpenter (C-175 goes on from there, below). The parcel shows the step as the main farm's TipCard (UiTipCard);
## the community map says where to go for the steps done off the parcel (`map_text`).
## The 0.4.3 copy is for PM to finalise (C-45 / Q-61; docs/plans/C-61.md); English only, as the parcel's UI. C-115: the
## map's Market and Carpenter buttons became the Washington Square pin (Jasmine and Scott in its room; C-115#30), so the lines name it.
## C-151: a sown carrot needs water before it grows, so while one waits dry the guide asks for the well (while its
## blueprint waits) and then for watering, before any other step and also on farms past the first ten minutes (the
## farms that get the well and the pail on their next entry). Their copy is for PM to finalise.
## C-175 (0.4.5 run-through): a ripe carrot asks for Harvest before anything else; a pail that still holds water asks
## only for Water. Past the first sale the guide follows 0.4.5's content instead of C-61's gathering loop, whose
## "sell what you gathered" sold the Timber and Stone the farm upgrade (C-152) needs: Scott's coop blueprint, build the
## coop (C-154), feed a hen (growing or buying a carrot first when the bag has none), pick up and sell the egg, gather
## Timber and Stone, sell farm goods if the upgrade's coins are short, and upgrade the farm at Scott's; nothing once
## the farm is past Lv1 (and its coop fed). `stage` is that milestone (the
## phone's task rows, ParcelTasks), `step` what to do next for it. The new copy is for PM to finalise (C-45).
## C-190 (0.4.6 run-through) goes on past the upgrade with 0.4.6's content: deliver a first request at the Request Board
## (C-191), buy and build the barn (C-192: Lv2, coins, Timber and Stone), feed its cows while the sheep pen's blueprint
## waits on its requests, Lv3 and coins (C-182), build the pen and feed its sheep (Wild Herb from the yard's flowers).
## SEN-C-775 (R15): the barn's blueprint waits for Lv3, the pen's for Lv5; the cows and sheep are asked to be fed once there
## are some.
## Wool once sold leaves no trace in the save, so feeding the sheep comes back as a step after it; the parcel passes
## `finished` once this device saw every row done (ParcelTasks), which drops it. Copy as PM finalised it on C-190#29 (C-45).
## C-228 (0.4.7): the Build key became the Blueprints key (the blueprint book, any blueprint in any order), so the
## build, well, coop, barn and sheep pen lines point at Blueprints (SEN-C-227 README §6 draft; PM finalises it per C-45).
## C-302 (SEN-C-294 R1 / R2, owner SEN-Q-462): the Blueprints key is gone and the blueprints are a page of the bag, so
## those five lines say to open the Bag (`Open your Bag to place your coop.`; SEN-C-294 README §3 draft, PM finalises it
## per C-45) and the parcel's arrow points at the quick bar's Bag end (PLACE_STEPS).
## C-287 (SEN-C-285 playtest G03, G09): before the first sale a farm that never gathered is taught to gather (`gather`),
## after a ripe or dry carrot and before the sale, so the map keeps naming the sale. The parcel marks the tree or rock
## and words the Harvest and gather lines by what its key shows (walk up first, then press); copy for PM per C-45.
## SEN-C-776 (final plan §9 R23–R26: no more "sell once, then take Scott's coop blueprint"): the cottage, the well and the
## coop come from the start with the well's and the coop's Timber and Stone, so the order is: build the cottage, place the
## well, till, sow (water), harvest, sell the carrot, place the coop, upgrade to Lv2 (Ranching opens and the coop's hen
## moves in; `upgrade_hens` says so while the coop stands empty), feed a hen, sell an egg, then the request, the barn
## (Scott gives its blueprint at Lv3; its coins, Timber and Stone) and the sheep pen (Lv5). New copy for PM (C-45).
## SEN-C-816 (design SEN-C-784 §3, PM V-2885): the coop goes down empty and Lv2's hen goes into the bag, so the upgrade's line
## says Lv2 gives a hen and, with the coop empty and the hen in the bag, `place_hen` asks to drag her in from the Bag (its
## arrow on the Bag end) before feeding. Copy drafts for PM (C-45).
## SEN-C-874: a bought second or third parcel (SEN-C-779) never has a cottage (the home is the first parcel's), so its
## guide skips the cottage's step and row and goes on to the well; no new line.

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const BLUEPRINT := "blueprint_cottage"   # the cottage's blueprint item (its name and picture; kept for good, SEN-C-776)
const SEED := "seed_carrot"
const CROP := "crop_carrot"
## The economy's blueprint the Carpenter gives (C-58 `economy.blueprints`); also the coop's building type (C-154).
const COOP := "coop"
## C-190: 0.4.6's blueprints, also their building types (C-192, C-182).
const BARN := "barn"
const SHEEP_PEN := "sheep_pen"
## C-302: the steps that place a blueprint (their arrow points at the Bag end); SEN-C-816: and the hen from the bag.
const PLACE_STEPS := ["build", "well", "coop", "barn", "sheep_pen", "place_hen"]
const TIPS := {
	"build": "Open your Bag to place your first home.",
	"till": "Pick a spot in your yard and press Till.",
	"sow": "Press Sow to plant Carrot Seeds in your soil.",
	"well": "Open your Bag to place your well.",
	"water": "Fill your pail at the well, then press Water on your seeds.",
	"water_pail": "Press Water on your seeds.",
	"harvest": "Your carrot is ripe. Press Harvest!",
	"gather": "Chop a tree or break a rock by your yard for Timber or Stone.",
	"sell": "Head back to the map and tap Washington Square to sell your carrot.",
	"coop": "Open your Bag to place your coop.",
	"feed": "Walk up to the feeder in your coop and press Feed.",
	# SEN-C-816: Lv2's hen waits in the bag (draft for PM, C-45).
	"place_hen": "Open your Bag and drag your hen into your coop.",
	# SEN-C-778 (R47): carrot seeds are the home stall's, by the cottage (PM's C-45 final on SEN-C-778#6, with the map's).
	"buy_seeds": "Buy Carrot Seeds at the Home Stall.",
	"egg": "Your hen lays an egg soon. Walk over to pick it up.",
	"sell_egg": "Head back to the map and tap Washington Square to sell your egg.",
	"gather_upgrade": "Gather Timber from trees and Stone from rocks for your farm upgrade.",
	# SEN-C-754: Lv2 asks for crops (5 carrots, 5 wheat); copy for PM to finalise (C-45).
	"grow_upgrade": "Grow the crops your farm upgrade needs.",
	"upgrade": "Head back to the map and tap Washington Square. Scott upgrades your farm.",
	"sell_for_coins": "Need more coins to upgrade. Sell farm goods at Washington Square.",
	"earn_coins": "Need more coins to upgrade. Grow carrots to sell.",
	"request": "Tap Washington Square on the map and deliver a request at the Request Board.",
	# SEN-C-776: the coop stands empty until Lv2; the barn's and pen's blueprints are free at Scott's, their coins go into
	# building them (drafts for PM, C-45).
	"upgrade_hens": "Upgrade your farm at Washington Square. Lv2 gives you a hen.",
	"barn_coins": "Save up coins for the Barn. Deliver requests and sell at Washington Square.",
	"barn_blueprint": "Head back to the map and tap Washington Square. Scott has the Barn Blueprint for you.",
	"gather_barn": "Gather Timber from trees and Stone from rocks for your barn.",
	"barn": "Open your Bag to place your barn.",
	"feed_cows": "Walk up to the trough in your barn and press Feed.",
	"pen_coins": "Save up coins for the Sheep Pen. Deliver requests and sell at Washington Square.",
	"pen_blueprint": "Head back to the map and tap Washington Square. Scott has the Sheep Pen Blueprint for you.",
	"gather_pen": "Gather Timber from trees and Stone from rocks for your sheep pen.",
	"sheep_pen": "Open your Bag to place your sheep pen.",
	"gather_herbs": "Gather Wild Herb from the flowers around your yard to feed your sheep.",
	"feed_sheep": "Walk up to the feeder in your sheep pen and press Feed.",
}
## C-231: the Harvest line names the ripe crop when it is one of the 0.4.7 crops (`Your pumpkin is ripe. Press Harvest!`;
## draft, PM finalises it per C-45); a ripe carrot keeps TIPS.harvest. C-309: the 0.4.8 crops likewise (`Your melon is ripe.
## Press Harvest!`; draft for PM's C-45 final).
const HARVEST_NAMED := "Your %s is ripe. Press Harvest!"
const CROP_WORDS := {"crop_wheat": "wheat", "crop_potato": "potato", "crop_cabbage": "cabbage", "crop_corn": "corn", "crop_pumpkin": "pumpkin",
	"crop_pineapple": "pineapple", "crop_sweet_potato": "sweet potato", "crop_strawberry": "strawberry", "crop_melon": "melon"}
## C-287 (G09): the Harvest line while the key does not read Harvest yet (`Your carrot is ripe. Walk up to it to harvest.`).
const HARVEST_WALK := "Your %s is ripe. Walk up to it to harvest."
## C-287 (G03): the gather line while the marked tree or rock is out of reach (`Walk to the marked tree by your yard and
## chop it for Timber (3 Energy).`), and once the key reads its verb (`Press Chop for 2 Timber (3 Energy).`).
const GATHER_WALK := "Walk to the marked %s by your yard and %s it for %s (%d Energy)."
const GATHER_PRESS := "Press %s for %d %s (%d Energy)."
## C-281: the Sow line names the seed the key sows, as the bag names it (`Press Sow to plant Corn Seeds in your soil.`;
## PM finalised it per C-45); Carrot Seeds reads as TIPS.sow.
const SOW_NAMED := "Press Sow to plant %s in your soil."
## The map's line for the steps done off the parcel (and gathering, done back on it).
const MAP_TIPS := {
	"sell": "Tap Washington Square to sell your carrot.",
	"buy_seeds": "Enter my farm and buy Carrot Seeds at the Home Stall.",
	"sell_egg": "Tap Washington Square to sell your egg.",
	"gather_upgrade": "Enter my farm and gather Timber and Stone.",
	"grow_upgrade": "Enter my farm and grow crops for your upgrade.",
	"upgrade": "Tap Washington Square to upgrade your farm.",
	"upgrade_hens": "Tap Washington Square to upgrade your farm.",
	"sell_for_coins": "Tap Washington Square to sell farm goods.",
	"earn_coins": "Enter my farm and grow carrots to sell.",
	"request": "Tap Washington Square to deliver a request at the Request Board.",
	"barn_coins": "Tap Washington Square to deliver requests and sell.",
	"barn_blueprint": "Tap Washington Square for the Barn Blueprint.",
	"gather_barn": "Enter my farm and gather Timber and Stone.",
	"pen_coins": "Tap Washington Square to deliver requests and sell.",
	"pen_blueprint": "Tap Washington Square for the Sheep Pen Blueprint.",
	"gather_pen": "Enter my farm and gather Timber and Stone.",
}

## The step to teach for `farm` (ParcelFarm.normalize) at server time `now_ms`: a TIPS key, or "". `finished`: this
## device saw every task row done, so a milestone the save shows again (feeding the sheep once its wool was sold) is not.
static func step(farm: Dictionary, now_ms: int, finished := false) -> String:
	if farm.is_empty(): return ""
	var bag: Dictionary = farm.get("bag", {})
	var crops: Dictionary = farm.get("crops", {})
	# A ripe carrot comes first (Harvest), also with another carrot already in the bag; a dry one asks for the well
	# or for water.
	# C-267: the first ripe one decides (the scene asks four times a second; a full field has 781 crops).
	var dry := false
	for key: String in crops:
		if int(crops[key].get("ripe_at", 0)) <= now_ms: return "harvest"
		dry = dry or ParcelFarm.is_dry(crops[key])
	if dry:
		if not ParcelFarm.wells(ParcelFarm.rules(), farm).is_empty():
			return "water_pail" if int(farm.get("pail_water", 0)) > 0 else "water"
		# SEN-C-776 (R23): the well's blueprint is there from the start.
		if _has_well_blueprint(farm): return "well"
	if finished and stage(farm, now_ms) == "feed_sheep": return ""
	# C-287 (G03): while the first carrot grows, or before it is sold, a farm that never gathered is taught to.
	if stage(farm, now_ms) in ["harvest", "sell"] and not gathered_once(farm): return "gather"
	return step_past_water(farm, now_ms)

## C-287: the farm has gathered round its yard: a gathering still growing back (`gathered`, kept a day). Timber, Stone or
## Wild Herb in the bag do not count: since C-290 clearing the yard's obstacles gives them too, and the step teaches the
## trees and rocks round the yard (SEN-C-285 G03). A farm still before its first sale a day after gathering is taught again.
static func gathered_once(farm: Dictionary) -> bool:
	return not (farm.get("gathered", {}) as Dictionary).is_empty()

## The step `step` teaches once no ripe or dry carrot asks first (C-151): the phone's task list (C-107) has no row for
## the well and the water, so it reads its rows from `stage`, which this follows.
static func step_past_water(farm: Dictionary, now_ms: int) -> String:
	if farm.is_empty(): return ""
	var bag: Dictionary = farm.get("bag", {})
	var crops: Dictionary = farm.get("crops", {})
	var rules := ParcelFarm.rules()
	match stage(farm, now_ms):
		# SEN-C-776: the cottage's blueprint is kept from the start; before the first entry (V-2206: no blueprint in the bag
		# then) the farm has not been visited, so the guide has no line yet and the map's stands in.
		"build": return "build" if farm.get("welcomed_at") != null and ParcelFarm.blueprint_owned(rules, farm, ParcelFarm.HOME_BUILDING) else ""
		"well": return "well"
		"sell": return "sell"
		"coop": return "coop" if ParcelFarm.blueprint_owned(rules, farm, COOP) else ""
		"feed":
			# SEN-C-816: an empty coop takes Lv2's hen from the bag first.
			if _empty_house(farm, COOP):
				return "place_hen" if not (farm.get("bag_animals", {}).get(COOP, []) as Array).is_empty() else ""
			var feed := str(_livestock(rules).get("feed", ""))
			if int(bag.get(feed, 0)) > 0: return "feed"
			if feed != CROP: return ""
			# No carrot for the hens: grow one (a ripe one was asked for above), or buy seeds for it.
			if not crops.is_empty(): return ""
			if int(bag.get(SEED, 0)) <= 0:
				return "buy_seeds" if rules.get("economy", {}).get("buy_prices", {}).has(SEED) else ""
			return _sow_or_till(farm)
		"sell_egg":
			var product := str(_livestock(rules).get("product", ""))
			for d: Dictionary in farm.get("drops", []):
				if int(d.get("ready_at", 0)) <= now_ms: return "egg"
			if int(bag.get(product, 0)) > 0: return "sell_egg"
			return "egg"
		"upgrade":
			# SEN-C-776 (R25), SEN-C-816: the coop stands empty until Lv2 gives a hen: the upgrade's line says so.
			var up := _upgrade_step(farm, rules)
			return "upgrade_hens" if up == "upgrade" and _empty_house(farm, COOP) else up
		"request": return "request"
		"barn":
			# SEN-C-776: Scott's blueprint from its level, then its Timber and Stone, then its coins and the Blueprints page.
			match _blueprint_state(farm, rules, BARN):
				"bag":
					if _short_of_materials(farm, rules, BARN): return "gather_barn"
					return "barn_coins" if _short_of_coins(farm, rules, BARN) else "barn"
				"level": return _upgrade_step(farm, rules)
				"buy": return "barn_blueprint"
			return ""
		"sheep_pen":
			# The pen's blueprint in the bag: its Timber and Stone and the Blueprints key. Before that, cows left unfed while the
			# pen waits on requests, Lv3 and coins come first (their milk sells and fills requests); a cow with milk still to
			# give or on the ground leaves this to the pen.
			var pen := _blueprint_state(farm, rules, SHEEP_PEN)
			if pen == "bag":
				if _short_of_materials(farm, rules, SHEEP_PEN): return "gather_pen"
				return "pen_coins" if _short_of_coins(farm, rules, SHEEP_PEN) else "sheep_pen"
			var cows := _livestock(rules, BARN)
			var barn := _building(farm, BARN)
			if not barn.is_empty() and not (barn.get("animals", []) as Array).is_empty() and ParcelFarm.drops_in(farm, int(barn.get("id", 0))).is_empty() \
					and int(bag.get(str(cows.get("feed", "")), 0)) >= int(cows.get("feed_amount", 1)):
				return "feed_cows"
			match pen:
				"level": return _upgrade_step(farm, rules)
				"buy": return "pen_blueprint"
			return ""
		"feed_sheep":
			if (_building(farm, SHEEP_PEN).get("animals", []) as Array).is_empty(): return ""
			var sheep := _livestock(rules, SHEEP_PEN)
			return "feed_sheep" if int(bag.get(str(sheep.get("feed", "")), 0)) >= int(sheep.get("feed_amount", 1)) else "gather_herbs"
		"harvest":
			for key: String in crops:
				if int(crops[key].get("ripe_at", 0)) <= now_ms: return "harvest"
			return ""
		"sow", "till":
			if int(bag.get(SEED, 0)) <= 0: return ""
			return _sow_or_till(farm)
	return ""

## The milestone the save has reached, in the order of the phone's task rows (ParcelTasks.TASKS): build, well, till, sow,
## harvest, sell (the first carrot), coop, upgrade (to Lv2), feed, sell_egg (the first egg), then 0.4.6's request (the
## first delivered), barn, sheep_pen, feed_sheep (no wool from it yet); "" once every one is done (or before the save is
## read). Read from the save alone, so a parcel reopened halfway is at the same one; only the first egg and the first wool
## cannot be told from later ones (ParcelTasks keeps what the device saw). Rules without the well, the coop, farm levels,
## the Request Board, the barn or the sheep pen skip those milestones. SEN-C-776: no blueprint milestone (R23–R26); the
## well right after the cottage (R25: dug at once, it waters); the upgrade before the hens (the coop is empty until Lv2).
static func stage(farm: Dictionary, _now_ms: int) -> String:
	if farm.is_empty(): return ""
	var bag: Dictionary = farm.get("bag", {})
	var rules := ParcelFarm.rules()
	if int(farm.get("sales", 0)) > 0:
		var level := ParcelFarm.farm_level(farm)
		var hens := not _livestock(rules).is_empty()
		if hens and _building(farm, COOP).is_empty() and ParcelFarm.blueprint_owned(rules, farm, COOP): return "coop"
		if level <= 1 and not ParcelFarm.next_level(rules, level).is_empty(): return "upgrade"
		if hens and not _building(farm, COOP).is_empty():
			if int(farm.get("drop_seq", 0)) <= 0: return "feed"
			var product := str(_livestock(rules).get("product", ""))
			# The first egg (Lv2, before the first request): Lv3 asks for eggs, so later ones do not bring the step back.
			if level <= 2 and int(farm.get("requests_done", 0)) <= 0 \
					and (not (farm.get("drops", []) as Array).is_empty() or int(bag.get(product, 0)) > 0): return "sell_egg"
		return _stage_past_upgrade(farm, rules)
	if int(bag.get(CROP, 0)) > 0: return "sell"
	# SEN-C-874: the home is on the first parcel only (server farm.ts, SEN-C-779), so a bought one goes on past the cottage.
	if not farm.get("house") is Dictionary and not ParcelFarm.bought(farm): return "build"
	if ParcelFarm.wells(rules, farm).is_empty() and _has_well_blueprint(farm): return "well"
	if not (farm.get("crops", {}) as Dictionary).is_empty(): return "harvest"
	return "sow" if not (farm.get("tilled", []) as Array).is_empty() else "till"

## SEN-C-776: the farm keeps the well's blueprint (from the start, R23) and the rules water at a well.
static func _has_well_blueprint(farm: Dictionary) -> bool:
	var rules := ParcelFarm.rules()
	var well := str(rules.get("watering", {}).get("well", ""))
	return not well.is_empty() and ParcelFarm.blueprint_owned(rules, farm, well)

## SEN-C-776 (R25): the first `type` building stands with no animals yet (built before Ranching opened).
static func _empty_house(farm: Dictionary, type: String) -> bool:
	var b := _building(farm, type)
	return not b.is_empty() and b.get("animals") is Array and (b.animals as Array).is_empty()

static func _sow_or_till(farm: Dictionary) -> String:
	var crops: Dictionary = farm.get("crops", {})
	for key in farm.get("tilled", []):
		if not crops.has(key): return "sow"
	return "till"

## A livestock building's rule (C-154: feed, feed_amount, product, …; the coop's by default), {} when the rules have none.
static func _livestock(rules: Dictionary, type := COOP) -> Dictionary:
	var building = rules.get("buildings", {}).get(type)
	if not building is Dictionary: return {}
	return building.get("livestock", {}) if building.get("livestock") is Dictionary else {}

## C-190: 0.4.6's milestones once the farm is past Lv1 (stage): the first request, the barn, the sheep pen and its first
## wool, each skipped when the rules do not have it.
static func _stage_past_upgrade(farm: Dictionary, rules: Dictionary) -> String:
	if not (rules.get("requests", {}) as Dictionary).is_empty() and int(farm.get("requests_done", 0)) <= 0: return "request"
	for type: String in [BARN, SHEEP_PEN]:
		if _sold(rules, type) and _building(farm, type).is_empty(): return type
	var pen := _building(farm, SHEEP_PEN)
	if not pen.is_empty() and not _livestock(rules, SHEEP_PEN).is_empty():
		var wool := str(_livestock(rules, SHEEP_PEN).get("product", ""))
		if ParcelFarm.drops_in(farm, int(pen.get("id", 0))).is_empty() and int(farm.get("bag", {}).get(wool, 0)) <= 0:
			return "feed_sheep"
	return ""

## The rules build `type` from a blueprint Scott gives at a level (economy.blueprints.<type>, not a start one; SEN-C-776).
static func _sold(rules: Dictionary, type: String) -> bool:
	var bp = rules.get("economy", {}).get("blueprints", {}).get(type)
	return rules.get("buildings", {}).get(type) is Dictionary and bp is Dictionary and not bool(bp.get("start", false))

## The first building of `type` on the farm, {} when none.
static func _building(farm: Dictionary, type: String) -> Dictionary:
	for b: Dictionary in ParcelFarm.buildings_of(farm):
		if str(b.get("type", "")) == type: return b
	return {}

## Where the blueprint for `type` stands (SEN-C-776: kept for good, free at Scott's from its level): "bag" (kept, to
## build), "level" (below its level) or "buy" (Scott gives it now).
static func _blueprint_state(farm: Dictionary, rules: Dictionary, type: String) -> String:
	if ParcelFarm.blueprint_owned(rules, farm, type): return "bag"
	if ParcelFarm.farm_level(farm) < ParcelFarm.blueprint_level(rules, type): return "level"
	return "buy"

## This parcel's price for one more `type` asks for more Timber or Stone than the bag holds (SEN-C-776: × 1.25 a building).
static func _short_of_materials(farm: Dictionary, rules: Dictionary, type: String) -> bool:
	var price := ParcelFarm.building_price(rules, type, ParcelFarm.standing(farm, type))
	for item: String in price.materials:
		if int(farm.get("bag", {}).get(item, 0)) < int(price.materials[item]): return true
	return false

## SEN-C-776 (R27): the price's coins (the barn's 600, the pen's 1,200) are more than the farm has.
static func _short_of_coins(farm: Dictionary, rules: Dictionary, type: String) -> bool:
	return int(farm.get("coins", 0)) < int(ParcelFarm.building_price(rules, type, ParcelFarm.standing(farm, type)).coins)

## The next farm level's step (C-152, C-175#51): gather its Timber and Stone, sell farm goods or grow some when its
## coins are short, then upgrade at Scott's.
static func _upgrade_step(farm: Dictionary, rules: Dictionary) -> String:
	var bag: Dictionary = farm.get("bag", {})
	var next := ParcelFarm.next_level(rules, ParcelFarm.farm_level(farm))
	if next.is_empty(): return ""
	var items: Dictionary = next.get("items", {})
	# SEN-C-754: Timber and Stone are gathered, crops grown (Lv2's carrots and wheat); other goods (eggs, fish…) are the
	# later batches' guide's (nothing said here).
	for item: String in items:
		if ParcelFarm.level_item_have(rules, bag, item) < int(items[item]):
			if item in ["wood", "stone"]: return "gather_upgrade"
			return "grow_upgrade" if rules.get("crops", {}).has(item) else ""
	if int(farm.get("coins", 0)) < int(next.get("coins", 0)):
		# Short of coins (C-175#51): sell the farm goods in the bag (carrots and the eggs, milk and wool, C-190#65), or
		# grow and collect some first.
		for item: String in [CROP, str(_livestock(rules).get("product", "")), str(_livestock(rules, BARN).get("product", "")),
				str(_livestock(rules, SHEEP_PEN).get("product", ""))]:
			if not item.is_empty() and int(bag.get(item, 0)) > int(items.get(item, 0)): return "sell_for_coins"
		return "earn_coins"
	return "upgrade"

static func text(key: String) -> String:
	return str(TIPS.get(key, ""))

## The line for `key` on `farm` at `now_ms` (C-231): Harvest names the first ripe crop (cells in key order) when it is
## a 0.4.7 crop; C-281: Sow names `seed_name`, the seed the key sows, when given; every other line is text(key).
## C-287: `cell` (a crops key) names the crop there when it is ripe, as the key that harvests it.
static func text_for(key: String, farm: Dictionary, now_ms: int, seed_name := "", cell := "") -> String:
	if key == "sow" and not seed_name.is_empty(): return SOW_NAMED % seed_name
	if key != "harvest": return text(key)
	var word := ripe_word(farm, now_ms, cell)
	return HARVEST_NAMED % word if word != "carrot" else text(key)

## C-287 (G09): the Harvest line while the key does not read Harvest: walk up to the ripe crop (`cell`, else the first).
static func harvest_walk_text(farm: Dictionary, now_ms: int, cell := "") -> String:
	return HARVEST_WALK % ripe_word(farm, now_ms, cell)

## The word for the ripe crop on `cell` when it is ripe, else for the first ripe crop (cells in key order): a 0.4.7 crop's
## (CROP_WORDS), else "carrot".
static func ripe_word(farm: Dictionary, now_ms: int, cell := "") -> String:
	var crops: Dictionary = farm.get("crops", {})
	if crops.has(cell) and is_ripe(crops[cell], now_ms): return str(CROP_WORDS.get(str(crops[cell].get("crop", "")), "carrot"))
	var keys := crops.keys()
	keys.sort()
	for at: String in keys:
		if is_ripe(crops[at], now_ms): return str(CROP_WORDS.get(str(crops[at].get("crop", "")), "carrot"))
	return "carrot"

## C-287: `crop` (a crops entry) can be harvested at `now_ms`.
static func is_ripe(crop: Dictionary, now_ms: int) -> bool:
	return not ParcelFarm.is_dry(crop) and int(crop.get("ripe_at", 0)) <= now_ms

## C-287 (G03): the gather line for the marked object of `kind` (Gather's source kind: tree, rock, flower) giving
## `amount` of `item_name` for `energy`, with `verb` the key's word for it (Chop, Break, Pick). `press`: the key reads
## it now.
static func gather_text(kind: String, verb: String, item_name: String, amount: int, energy: int, press: bool) -> String:
	if press: return GATHER_PRESS % [verb, amount, item_name, energy]
	return GATHER_WALK % [kind, verb.to_lower(), item_name, energy]

## The map's line for a step, or "" for the steps taught on the parcel itself.
static func map_text(key: String) -> String:
	return str(MAP_TIPS.get(key, ""))

## The step the community map names (C-264): `step`, unless it is one done on the parcel itself (a ripe carrot's Harvest,
## a dry one's well or Water, which have no map line) while the step after them is done off it, then that one. A carrot
## harvested and still in the bag thus sends the player to Washington Square from the map as from the parcel, even after
## another carrot in the ground has ripened on the way there (V-861). The parcel's own card keeps C-175's Harvest first.
static func map_step(farm: Dictionary, now_ms: int) -> String:
	var key := step(farm, now_ms)
	if not map_text(key).is_empty(): return key
	var after := step_past_water(farm, now_ms)
	return after if not map_text(after).is_empty() else key
