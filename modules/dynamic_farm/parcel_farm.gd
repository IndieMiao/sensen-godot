extends RefCounted
## Client copy of the parcel farm state (v1, C-31 server/src/parcels/farm.ts) and its
## commands. The server is authoritative; the local fake store replays the same rules.
## Numbers come from assets/farm/data/dynamic_farm.json (owner decision Q-39, C-34#14),
## shared with the server and separate from the main farm. C-58 added the parcel's own
## coins and the `sell` / `claim_blueprint` commands (mirrored here for the local store, C-59);
## the `gather` command (outer gathering, C-60) is ParcelGather's. C-149 added `buy` (Jasmine's seeds,
## `economy.buy_prices`).
## SEN-C-778 (final plan §14 R47 / R48; LOCK-17 / LOCK-19 reconsidered, SEN-Q-1231): where each thing is sold is the rules'
## `economy.shops` (server rules.ts ShopRule): the home stall by the cottage (the three starter seeds, a little Timber and
## Stone) and the pier's tackle stall (rods, baits); what no stall sells is Jasmine's (MARKET_SHOP). A `buy` may name its
## stall (`shop`), which must sell the item (NOT_FOR_SALE); a stall's `daily` caps an item per player day (the save's
## `shop_bought` {day, counts}, DAILY_LIMIT), as the server.
## C-150 (0.4.5): `buildings` holds every building with its type, spot, quarter turns (0–3) and the footprint it was
## built with; types (model, blueprint, footprint, how many per parcel) are the rules' `buildings`. An older save has
## only `house` (the one cottage): it reads as cottage 1 where it stood and facing as it did, and `house` stays the
## cottage's mirror for 0.4.4 and older clients. `place_house` is those clients' cottage, as on the server.
## Energy (C-148, P0's numbers per the owner's C-137#15 q3) mirrors server/src/parcels/energy.ts: `energy` in the
## rules; the save's `energy` {value, at, rested_on} (absent on saves before it: full). Clearing, tilling, sowing
## and outer gathering cost Energy, the rest is free. SEN-C-628: `rest` at the cottage is gone (an unknown command, SCHEMA,
## as the server); Jasmine's Coffee replaces it (server coffee.ts): `claim_coffee` gives one cup (`coffee.item`) once
## `coffee.cooldown_seconds` have passed since the last claim (the save's `coffee_at`, absent: never) and the bag holds
## fewer than `coffee.max_held`; `drink_coffee` takes one cup for `coffee.energy`, up to the top, refused when full.
## Livestock and drops (C-154, the coop): a building type with `livestock` keeps its animals. `feed` takes one feed item
## (a carrot) and `energy.costs.feed`; `produce_seconds` later that animal's product (an egg) lies on the ground: a
## `drops` entry, written at feeding with its spot, animal and `ready_at`. `pick_up` takes a laid one into the bag once;
## ids come from `drop_seq` and are never reused. One wait per animal; at `max_ground` drops (laid or not) no more feeding.
## Watering (C-151, owner SEN-C-137#6, #15) mirrors server/src/parcels/farm.ts: a sown crop is dry and counts no time
## (`watered_at` null, `ripe_at` NEVER); `draw_water` at a built well (the rules' `watering.well`) fills the pail to
## `watering.pail_uses` for 2 Energy, `water` uses one on a sown, unwatered cell and starts it growing then. A crop sown
## before watering (no `watered_at`) counts as watered. The rules' `grants` (the well blueprint and the pail) are given
## once per farm on entering; the save keeps the pail's water (`pail_water`) and what was granted (`grants`).
## Farm levels (C-152, as P0's Homestead levels) mirror server/src/parcels/farm.ts: `upgrade_farm` (at Scott's) pays the
## rules' `farm_levels` entry for the next level in coins and materials, for no Energy; each level adds `energy.per_level`
## to Max Energy, and a level's `buildings` lets more of a type stand from it on (wells: 2 at Lv3, 3 at Lv5) with its
## `gift` (a well blueprint) put in the bag. The save's `level` (absent before it: 1) is kept across dataset moves.
## The barn (C-181, 0.4.6) is one more livestock type: besides its blueprint it takes `materials` (Timber and Stone), and
## its `livestock.feed_amount` (default 1; the cows 5 corn (C-231)) is taken per feeding, still for one product. Its blueprint
## is bought at Scott's: an `economy.blueprints` entry with `coins` (default 0) costs that much at `claim_blueprint`,
## refused whole (NOT_ENOUGH_COINS) when short, once only as every one-off blueprint. No save field is added.
## The sheep pen (C-182, 0.4.6, SEN-Q-282) is another: four sheep, three Wild Herbs a feeding, one Wool 30 minutes later.
## Its blueprint's `min_requests` (default 0) asks for that many delivered board requests in all (`requests_done`, 15),
## checked before `min_level` (3) and the coins (1,200): CONDITION_NOT_MET {requests_done, min_requests}.
## The request board (C-191, P0's system board at the Washington Square Travel Post) mirrors server/src/parcels/requests.ts:
## the rules' `requests`; the save's `board` {slots: [{req, refill_at}], seq, day, done_today, bonus_today} and
## `requests_done` (absent before it: an empty board, 0). `settle_board` fills due slots and swaps open requests 72 h old,
## drawing by `hash32` of (first entry, slot, draw time, id) — the same requests and ids the server draws; `apply` settles
## before and after a batch and `view` settles a copy (the server's read). `accept_request` / `deliver_request` /
## `drop_request` take a request id: delivering takes the items and pays the floor price × count plus the bonus left
## today, at most `daily_max` a player day; dropping refills the slot `drop_refill_seconds` later.
## C-197 (owner SEN-Q-281): the floor price is Jasmine's price (`floor_percent` 100); count and bonus come from the
## template's own `tiers`, else its item's `item_tiers`, else the shared `tiers`. The seed aid (server seed_aid.ts):
## with no coins for one of the rules' `seed_aid` seed, no crop seeds and no crops (in the bag or in the ground),
## `claim_seed_aid` gives `seed_aid.amount` of it once a player day; the save's `seed_aid_day` is that day (absent: never).
## C-202 (the barn's 11×6 less its rear-left 2×2, owner SEN-Q-300): a building type's optional `cutouts` are cells of its
## footprint that are not the building's, rects [x, z, width, depth] in its own unturned frame (as `livestock.spots`:
## origin at the rear-left corner, z toward the entry), turning with it. A building placed keeps a copy (`cutouts`, as it
## keeps its width and depth); other buildings, tilling and crops may use those cells.
## C-229 (0.4.7, design SEN-C-227 D-555 README §5, owner SEN-Q-344 D1–D3) mirrors server farm.ts: `move_building`
## {building, x, y, rotation} moves a building with the place checks, its own old cells not counting; its animals,
## drops (kept by spot, so they go with it) and timers stay. `store_building` {building} takes it down into its
## blueprint and the rules' materials (D1), its laid drops into the bag; never the cottage (D3, CANNOT_STORE), never
## while a drop is on its way (D2, PRODUCING {ready_at} of the last). Both are free; no save field is added. (SEN-C-800:
## `store_building` is gone, demolishing is the Save's `save_layout`, below.)
## C-209: a building placed before its type had cutouts (C-192's 8×6 barn) is taken down when the save is read, its
## blueprint, materials and drops given back (`retire_draft_buildings`); no save field is added.
## C-231 (0.4.7, SEN-C-223's numbers, owner SEN-Q-342): wheat, potato, cabbage, corn and pumpkin grow as the carrot; a
## crop's optional `min_level` (default 1) is the farm level from which Jasmine sells its seed (cabbage and corn 2,
## pumpkin 4): below it `buy` is refused CONDITION_NOT_MET {level, min_level}. The cows eat 5 corn (the barn's
## `livestock.feed`). The rules' optional `building_grants` ({id: {building, items}}) are noted on entering like `grants`,
## but give their items only to a farm that owns that building then (one standing, or its blueprint bought).
## C-309 (0.4.8, SEN-C-306 §4's numbers, owner SEN-Q-468): pineapple and sweet potato from level 5, strawberry 6, melon 7,
## by the same `min_level`; Lv6 and Lv7 are two more `farm_levels` entries. Rules only, no code change here.
## C-224 (0.4.7) the cottage kitchen, ParcelKitchen's (server kitchen.ts): `cook` / `cook_inputs` / `collect_dish` on the
## cottage's stoves with the minigames judged by replay, `eat` a dish for Energy (the day's cap, 50 over Max), dishes sold at
## their recipe's price. All free; the save's `kitchen` (absent before it: an empty kitchen).
## SEN-C-225 (0.4.7): `buy_kitchen_upgrade` at Scott's (the spice rack, warming cabinet and kitchen wing, built at once) and
## the warming cabinet keeping dishes (`eat` from: "cabinet", `cabinet_take`), ParcelKitchen's too.
## C-232 (0.4.7): fishing at the Aquatic Park pier is ParcelFishing's (parcel_fishing.gd, server fishing.ts): `visit_pier`,
## `cast_line`, `reel_line`, `cancel_line`, the save's optional `fishing` (absent before it: never fished) and the tackle
## limits on `buy` (one rod of each kind, a day's baits, Lv4 for the Carbon Rod and the Spinner).
## C-237 (0.4.7, SEN-C-223 §7, owner SEN-Q-342) mirrors server requests.ts: a template names an `item`, or a `group` (the
## kitchen's: any common fish) or a `dish_tier` (any dish of that tier, any quality); its request's item is then `@group` or
## `@dish_tier_<tier>`. Delivering takes the count from the bag's matching items, lowest quality first, then cheapest, then
## in the group's order (P0's pick), each paid at its own price (a dish at its quality's). A template's `habit` (fishing or
## cooking) draws it only for a farm that landed (cooked) `min` in all and one within `recent_seconds` of the draw time
## (the save's `fishing.landed_at`, `kitchen.cooked` / `cooked_at`).
## SEN-C-831 (final plan R18, counts and bonus SEN-Q-1349): a template with `goods: true` asks for one processed good the farm can
## make now (ParcelProcessing.makeable_goods), picked as it is drawn by hash32(…:g) (in a combo order …:g:<template>); with none
## the template is not drawn.
## SEN-C-844 (final plan R18; owner SEN-Q-1363: one a player day, +200, the rest option A) mirrors the server's daily order (requests.ts
## settleDailyOrder / drawDailyOrder): `requests.daily_order` puts one order a player day in the board's `daily_order` {day, req} (not a slot),
## from `min_level`, by how many kinds of processing building can make something now (`sizes`): goods kinds (each `goods_qty`) plus raw kinds
## (`raw_qty`'s templates the farm may draw). An order not delivered by the day's rollover is gone. It is delivered outside the day's counts
## and bonus cap, does not count in `requests_done` and cannot be dropped (CANNOT_DROP). Its draw is seeded by the entry time and the day
## only (not `seq`: a slot refilled after a read leaves it as read) and its id is DAILY_ORDER_ID_BASE + the player day's index, outside
## the slots' ids (server DAILY_ORDER_ID_BASE).
## SEN-C-776 (final plan §9–10, R23–R31) mirrors server blueprints.ts and land.ts: a blueprint is kept for good, not a bag
## item. `economy.blueprints.<type>` is `start` (the cottage, well and coop, R23, R25) or claimed free at Scott's from its
## `min_level` (`claim_blueprint` writes `blueprints_claimed`); placing takes none. Only the cottage keeps a `max`; wells are
## no level reward. A building's first one costs its `coins` and `materials`; each more of a type on this parcel ×
## `economy.repeat.mult` (1.25, .5 up; the cottage and wells never rise). Demolishing (owner SEN-Q-1245; SEN-C-800's
## `save_layout`) gives back a fifth (`economy.demolish.refund`) of what building it again would cost. An old save's bag
## blueprints read as claimed (retire_draft_buildings). The land (ParcelLand): tilled cells and footprints within the
## parcel's land, NO_LAND past it; `expand_land` buys the next step. A livestock building goes down empty (SEN-C-816).
## SEN-C-800 (the edit mode, design SEN-C-783 v3, owner SEN-Q-1264 A, SEN-Q-1254 A) mirrors server farm.ts: `store_building`
## is gone; the Save sends one `save_layout` {moves: [{building, x, y, rotation}], demolish: [ids]}, judged as the final
## layout (every moved building checked against the others where they end up, demolished ones taking no cells; two may
## swap), all of it or nothing, a refusal's detail naming the `building`. Demolishing gives back the fifth (`demolish_returns`,
## one after another for several of a type), the laid drops into the bag, a drop on its way lost (`demolish_lost`); never the
## cottage (CANNOT_DEMOLISH); a shed's animals go into the bag (SEN-C-816, C-800's HAS_ANIMALS gone). Free; no save field is added.
## SEN-C-777 (final plan §8, §11, R18–R22, R37) mirrors server processing.ts (ParcelProcessing): the processing buildings' queues
## (a building's `jobs`), `process`, `collect_goods`, the workbench's `craft`, Scott's `buy_farm_upgrade` (the save's
## `farm_upgrades`: the 16-hour queue and the auto feeder's 16-hour trough) and the pier's fish traps; a processing building
## demolished gives its goods done, loses the item in hand and gives the rest's inputs back. A farm level's dish (Lv6's Lettuce
## Salad) counts in any quality.
## SEN-C-779 (ParcelPlots): a bought second or third parcel (`bought`) has its whole land from the start and no expanding,
## no cottage, no weeds and no tilled ground taken back; `collect_line` collects its line. The request board looks at the
## player's other parcels too (`other_buildings`, filled by the server); so does the animal quota (`other_animals`, SEN-C-816).
## SEN-C-818 (design SEN-C-799 v4, owner SEN-Q-1290 A, SEN-Q-1284) mirrors the server's locks: `set_lock` {item, count} keeps how
## many of an item Jasmine buys (economy.sell_prices; else NOT_LOCKABLE) are not for sale, 0 to economy.lock_max (LOCK_RANGE) whatever
## the bag holds, in the save's `locks` (0 drops it); `sell` past what is held less what is locked is LOCKED. Nothing else reads it.
const RULES_PATH := "res://assets/farm/data/dynamic_farm.json"
const STATE_VERSION := 1
const MAX_COORD := 1024
const MAX_CELLS := 8192
const MAX_BATCH := 50
const COMMANDS := ["place_house", "place_building", "clear_obstacle", "till", "flatten", "sow", "harvest", "sell", "buy", "claim_blueprint",
	"gather", "feed", "buy_animal", "place_animal", "stow_animal", "pick_up", "draw_water", "water", "upgrade_farm", "accept_request", "deliver_request", "drop_request",
	"claim_seed_aid", "move_building", "save_layout", "cook", "cook_inputs", "collect_dish", "eat", "buy_kitchen_upgrade",
	"cabinet_take", "visit_pier", "cast_line", "reel_line", "cancel_line", "clear_wild", "claim_coffee", "drink_coffee",
	"expand_land", "fertilize", "pick_fruit", "process", "collect_goods", "craft", "buy_farm_upgrade", "set_trap", "collect_trap",
	"collect_line", "upgrade_building", "set_lock"]
## C-191 request commands: the request id is their one field.
const REQUEST_COMMANDS := ["accept_request", "deliver_request", "drop_request"]
## Most request board slots (server requests.ts MAX_SLOTS).
const MAX_SLOTS := 8
## C-237 (server requests.ts HABITS, DISH_TIER_PREFIX): what a template's `habit` may ask; a dish-tier request's item prefix.
const HABITS := ["fishing", "cooking"]
const DISH_TIER_PREFIX := "@dish_tier_"
## C-696 (server requests.ts MAX_KINDS, COMBO_ITEM): most kinds in a combo order; the item a combo order records.
const MAX_KINDS := 8
const COMBO_ITEM := "@combo"
## SEN-C-844 (server requests.ts DAILY_ORDER_ID_BASE): a daily order's id is this + its player day's index; it takes no `seq`.
const DAILY_ORDER_ID_BASE := 2000000000
## Commands priced by `energy.costs` (sowing is priced on the crop; feeding is P0's feed-an-animal 1, C-154, a meal each
## since SEN-C-775; picking a fruit tree 1, SEN-C-775).
const PRICED := ["clear_obstacle", "till", "gather", "draw_water", "feed", "pick_fruit"]
## Most animals in one livestock building, most drops on its ground, largest building / drop id in a command (server).
const MAX_ANIMALS := 16
## SEN-C-795: the highest level a livestock building may have (server rules.ts MAX_HOUSE_LEVEL).
const MAX_HOUSE_LEVEL := 9
const MAX_GROUND_DROPS := 512
## SEN-C-775: most meals one `feed` puts in the trough (server farm.ts MAX_FEED_COUNT).
const MAX_FEED_COUNT := 512
const MAX_ID := 2147483647
## Largest whole server time a save field may hold (JavaScript's Number.MAX_SAFE_INTEGER).
const MAX_SAFE_MS := 9007199254740991
## A dry crop's `ripe_at` (C-151): the latest time a JS Date holds, never reached (server farm.ts NEVER).
const NEVER := 8640000000000000
const DAY_MS := 86400000
## The first house's building type: an old save's `house` and `place_house` are cottages (server rules.ts HOME_BUILDING).
const HOME_BUILDING := "cottage"
## SEN-C-778: Jasmine's counter at the Washington Square post, the shop of whatever no stall (`economy.shops`) sells.
const MARKET_SHOP := "market"
## Most buildings on one parcel, all types together; most cells along a building's side (server rules.ts).
const MAX_BUILDINGS := 64
const MAX_BUILDING_SIDE := 16
## Most cutouts a building type may list (server rules.ts MAX_CUTOUTS).
const MAX_CUTOUTS := 8
## The highest level the rules may list (server rules.ts MAX_FARM_LEVEL).
const MAX_FARM_LEVEL := 99
const HOUSE_FIELDS := ["model", "x", "y", "width", "depth", "rotation", "built_at"]
## Server limits (C-58 farm.ts): the coin cap and the most one sell (C-149: buy) command may sell (buy).
const MAX_COINS := 1000000000
const MAX_SELL_COUNT := 999
const MAX_BUY_COUNT := 999
## SEN-C-818 (server farm.ts MAX_LOCK_COUNT, rules.ts LOCK_MAX_DEFAULT): a lock's shape bound, and economy.lock_max when unwritten.
const MAX_LOCK_COUNT := 99999
const LOCK_MAX_DEFAULT := 999
const Gather = preload("res://modules/dynamic_farm/parcel_gather.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
const Regrow = preload("res://modules/dynamic_farm/parcel_regrow.gd")
## C-750: the rules in use, the server's when it sent them (else this package's RULES_PATH).
const RulesSource = preload("res://modules/dynamic_farm/parcel_rules_source.gd")
## SEN-C-754: the nine skills, their experience and the opening order (server skills.ts).
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
## SEN-C-776: the land a parcel can use (server land.ts).
const Land = preload("res://modules/dynamic_farm/parcel_land.gd")
## SEN-C-777: processing, the workbench and the two upgrades (server processing.ts).
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
## SEN-C-780: rare materials, their rolls and pity (server rare.ts).
const Rare = preload("res://modules/dynamic_farm/parcel_rare.gd")
## SEN-C-779: the second and third parcel (server new_plots.ts).
const Plots = preload("res://modules/dynamic_farm/parcel_plots.gd")
## SEN-C-776: the most coins a first building may ask (server rules.ts MAX_BUILDING_COINS).
const MAX_BUILDING_COINS := 1000000
## SEN-C-776: a demolish's coins in demolish_returns (beside the items).
const COINS := "coins"
## SEN-C-754: a farm level's "any fish" (server rules.ts FISH_ANY).
const FISH_ANY := "@fish"

static var _rules := {}
static var _rules_generation := -1

## Parsed rules in use (C-750: ParcelRulesSource), or {} when they are missing or malformed.
static func rules() -> Dictionary:
	if _rules.is_empty() or _rules_generation != RulesSource.generation:
		_rules = parse_rules(RulesSource.raw())
		_rules_generation = RulesSource.generation
	return _rules

static func parse_rules(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not whole_in(raw.get("version"), 1, 1):
		return {}
	if not raw.get("welcome_gift") is Dictionary or not raw.get("till_tool") is String or not raw.get("crops") is Dictionary:
		return {}
	if not raw.get("buildings") is Dictionary or not raw.buildings.get(HOME_BUILDING) is Dictionary: return {}
	for id in raw.buildings:
		var b = raw.buildings[id]
		if not id is String or not b is Dictionary or not b.get("model") is String or not b.get("blueprint") is String \
				or not whole_in(b.get("width"), 1, MAX_BUILDING_SIDE) or not whole_in(b.get("depth"), 1, MAX_BUILDING_SIDE) \
				or (b.has("max") and not whole_in(b.get("max"), 1, MAX_BUILDINGS)) \
				or (b.has("coins") and not whole_in(b.get("coins"), 0, MAX_BUILDING_COINS)):
			return {}
		if b.has("materials"):
			if not b.materials is Dictionary: return {}
			for item in b.materials:
				if not item is String or not whole_in(b.materials[item], 1, 999): return {}
		if b.has("cutouts") and not _cutouts_fit(b.cutouts, int(b.width), int(b.depth)): return {}
		if b.has("livestock") and _parse_livestock(b.livestock, b).is_empty(): return {}
		# SEN-C-775 (server rules.ts): a fruit tree's fruit, its sapling only on a fruit tree.
		if b.has("fruit"):
			var f = b.fruit
			if not f is Dictionary or not _is_id(f.get("item")) or not whole_in(f.get("amount"), 1, 99) or not whole_in(f.get("every_days"), 1, 30) \
					or not whole_in(f.get("max_hang"), 1, 10) or not whole_in(f.get("farming"), 1, 99) or not whole_in(f.get("xp"), 0, 1000) \
					or b.has("livestock"):
				return {}
		if b.has("sapling"):
			var sp = b.sapling
			if not sp is Dictionary or not whole_in(sp.get("coins"), 1, 100000) or not _number(sp.get("growth")) or float(sp.growth) < 1.0 \
					or float(sp.growth) > 10.0 or not whole_in(sp.get("min_level"), 1, MAX_FARM_LEVEL) or not whole_in(sp.get("farming"), 1, 99) \
					or not b.has("fruit"):
				return {}
	for id in raw.welcome_gift:
		if not id is String or not whole_in(raw.welcome_gift[id], 1, 999): return {}
	if raw.crops.is_empty(): return {}
	for id in raw.crops:
		var crop = raw.crops[id]
		if not crop is Dictionary or not crop.get("seed") is String or not whole_in(crop.get("grow_seconds"), 1, 30 * 24 * 3600) or not whole_in(crop.get("yield"), 1, 99) \
				or not whole_in(crop.get("energy"), 0, 1000) or (crop.has("min_level") and not whole_in(crop.get("min_level"), 1, MAX_FARM_LEVEL)):
			return {}
	var energy := _parse_energy(raw.get("energy"))
	if energy.is_empty(): return {}
	var watering = raw.get("watering")
	if not watering is Dictionary or not watering.get("well") is String or not raw.buildings.has(watering.well) \
			or not watering.get("pail") is String or not whole_in(watering.get("pail_uses"), 1, 99):
		return {}
	# SEN-C-777 (R20): the big watering can's `big` {item, uses at least the pail's} (server rules.ts).
	if watering.has("big") and (not watering.big is Dictionary or not _is_id(watering.big.get("item")) \
			or not whole_in(watering.big.get("uses"), int(watering.pail_uses), 99)):
		return {}
	# SEN-C-830 (R20): the sprinkler's `sprinkler` {item, uses at least the pail's}, the water pump's `pump` {item}.
	if watering.has("sprinkler") and (not watering.sprinkler is Dictionary or not _is_id(watering.sprinkler.get("item")) \
			or not whole_in(watering.sprinkler.get("uses"), int(watering.pail_uses), 99)):
		return {}
	if watering.has("pump") and (not watering.pump is Dictionary or not _is_id(watering.pump.get("item"))): return {}
	if not raw.get("grants") is Dictionary: return {}
	for id in raw.grants:
		var items = raw.grants[id]
		if not id is String or not items is Dictionary or items.is_empty(): return {}
		for item in items:
			if not item is String or not whole_in(items[item], 1, 999): return {}
	# C-231 (server rules.ts parseBuildingGrants): ids apart from `grants`, a known building, 1–999 of each item.
	var building_grants = raw.get("building_grants", {})
	if not building_grants is Dictionary: return {}
	for id in building_grants:
		var g = building_grants[id]
		if not id is String or raw.grants.has(id) or not g is Dictionary or not g.get("building") is String \
				or not raw.buildings.has(g.building) or not g.get("items") is Dictionary or g.items.is_empty():
			return {}
		for item in g.items:
			if not item is String or not whole_in(g.items[item], 1, 999): return {}
	var parsed: Dictionary = raw.duplicate(true)
	for id in parsed.welcome_gift: parsed.welcome_gift[id] = int(parsed.welcome_gift[id])
	for id in parsed.crops:
		parsed.crops[id].grow_seconds = int(parsed.crops[id].grow_seconds)
		parsed.crops[id]["yield"] = int(parsed.crops[id]["yield"])
		parsed.crops[id].energy = int(parsed.crops[id].energy)
		if parsed.crops[id].has("min_level"): parsed.crops[id].min_level = int(parsed.crops[id].min_level)
	parsed.energy = energy
	parsed.watering.pail_uses = int(parsed.watering.pail_uses)
	if parsed.watering.has("big"): parsed.watering.big = {"item": str(parsed.watering.big.item), "uses": int(parsed.watering.big.uses)}
	if parsed.watering.has("sprinkler"):
		parsed.watering.sprinkler = {"item": str(parsed.watering.sprinkler.item), "uses": int(parsed.watering.sprinkler.uses)}
	if parsed.watering.has("pump"): parsed.watering.pump = {"item": str(parsed.watering.pump.item)}
	for id in parsed.grants:
		for item in parsed.grants[id]: parsed.grants[id][item] = int(parsed.grants[id][item])
	parsed["building_grants"] = building_grants.duplicate(true)
	for id in parsed.building_grants:
		for item in parsed.building_grants[id].items: parsed.building_grants[id].items[item] = int(parsed.building_grants[id].items[item])
	for id in parsed.buildings:
		for field in ["width", "depth"]: parsed.buildings[id][field] = int(parsed.buildings[id][field])
		# SEN-C-776: no `max` is no limit but MAX_BUILDINGS (the cottage keeps 1); no `coins` is 0.
		parsed.buildings[id]["max"] = int(parsed.buildings[id].get("max", MAX_BUILDINGS))
		parsed.buildings[id]["coins"] = int(parsed.buildings[id].get("coins", 0))
		var materials := {}
		for item in parsed.buildings[id].get("materials", {}): materials[item] = int(parsed.buildings[id].materials[item])
		parsed.buildings[id].materials = materials
		if parsed.buildings[id].has("cutouts"): parsed.buildings[id].cutouts = _cutout_ints(parsed.buildings[id].cutouts)
		if parsed.buildings[id].has("livestock"):
			parsed.buildings[id].livestock = _parse_livestock(parsed.buildings[id].livestock, parsed.buildings[id])
		if parsed.buildings[id].has("fruit"):
			var f: Dictionary = parsed.buildings[id].fruit
			parsed.buildings[id].fruit = {"item": f.item, "amount": int(f.amount), "every_days": int(f.every_days), "max_hang": int(f.max_hang),
				"farming": int(f.farming), "xp": int(f.xp)}
		if parsed.buildings[id].has("sapling"):
			var sp: Dictionary = parsed.buildings[id].sapling
			parsed.buildings[id].sapling = {"coins": int(sp.coins), "growth": float(sp.growth), "min_level": int(sp.min_level), "farming": int(sp.farming)}
	# SEN-C-775: fertilizer {coins 0–100000, bonus_percent 0–1000, farming 1–99}; absent, none ({}).
	parsed["fertilizer"] = {}
	if raw.has("fertilizer"):
		var fz = raw.fertilizer
		if not fz is Dictionary or not whole_in(fz.get("coins"), 0, 100000) or not whole_in(fz.get("bonus_percent"), 0, 1000) \
				or not whole_in(fz.get("farming"), 1, 99):
			return {}
		parsed.fertilizer = {"coins": int(fz.coins), "bonus_percent": int(fz.bonus_percent), "farming": int(fz.farming)}
	parsed["economy"] = _parse_economy(raw.get("economy"))
	if parsed.economy.is_empty(): return {}
	# SEN-C-776: a blueprint is a building type's; repeat's exempt types too (server rules.ts parseEconomy).
	for id: String in parsed.economy.blueprints:
		if not parsed.buildings.has(id): return {}
	for type in parsed.economy.get("repeat", {}).get("exempt", []):
		if not parsed.buildings.has(type): return {}
	var land = Land.parse(raw.get("land"))
	if land == null: return {}
	parsed["land"] = land
	# SEN-C-779: no `new_plots`, none sold ({}); out of the server's bounds (new_plots.ts), the rules are refused.
	var plots = Plots.parse(raw.get("new_plots"), parsed.economy.sell_prices)
	if plots == null: return {}
	parsed["new_plots"] = plots
	var has_fish: bool = raw.get("fishing") is Dictionary and raw.fishing.get("fish") is Dictionary
	var levels = _parse_levels(raw.get("farm_levels", []), parsed.buildings, has_fish)
	if levels == null: return {}
	parsed["farm_levels"] = levels
	# SEN-C-754: no `skills`, no skills ({}); out of the server's bounds (skills.ts parseSkillRules), the rules are refused.
	parsed["skills"] = {}
	if raw.has("skills"):
		var skills = Skills.parse_rules(raw.skills, parsed.crops)
		if skills == null: return {}
		parsed.skills = skills
	# C-197: no `seed_aid`, no aid ({}); out of the server's bounds (seed_aid.ts parseSeedAidRules), the rules are refused.
	parsed["seed_aid"] = {}
	if raw.has("seed_aid"):
		parsed.seed_aid = _parse_seed_aid(raw.seed_aid, parsed)
		if parsed.seed_aid.is_empty(): return {}
	# SEN-C-628: no `coffee`, no Coffee ({}); out of the server's bounds (coffee.ts parseCoffeeRules), the rules are refused.
	parsed["coffee"] = {}
	if raw.has("coffee"):
		parsed.coffee = _parse_coffee(raw.coffee, parsed)
		if parsed.coffee.is_empty(): return {}
	# C-224: no `kitchen`, no kitchen ({}); out of the server's bounds (kitchen.ts parseKitchenRules), the rules are refused.
	parsed["kitchen"] = {}
	if raw.has("kitchen"):
		parsed.kitchen = Kitchen.parse_rules(raw.kitchen)
		if parsed.kitchen.is_empty(): return {}
	# C-232: no `fishing`, no fishing ({}); out of the server's bounds (fishing.ts parseFishingRules), the rules are refused.
	parsed["fishing"] = {}
	if raw.has("fishing"):
		var fishing = Fishing.parse_rules(raw.fishing, parsed)
		if fishing == null: return {}
		parsed.fishing = fishing
	# C-191: no `requests`, no board ({}); out of the server's bounds, the rules are refused. After the kitchen: C-237's
	# templates name its groups and dish tiers.
	parsed["requests"] = {}
	if raw.has("requests"):
		parsed.requests = _parse_requests(raw.requests, parsed)
		if parsed.requests.is_empty(): return {}
	# C-307: no `regrow`, no refresh and tilled soil stays ({}); out of the server's bounds (regrow.ts), the rules are refused.
	var regrow = Regrow.parse_rules(raw.get("regrow"))
	if regrow == null: return {}
	parsed["regrow"] = regrow
	# SEN-C-777: no `processing`, no processing ({}); out of the server's bounds (processing.ts), the rules are refused.
	var processing = Processing.parse(raw.get("processing"), parsed.buildings, Skills.SKILLS, parsed.economy.sell_prices)
	if processing == null: return {}
	parsed["processing"] = processing
	# SEN-C-780: no `rare`, no rare materials ({}); out of the server's bounds (rare.ts parseRareRules), the rules are refused.
	var rare = Rare.parse(raw.get("rare"), int(parsed.skills.get("max_level", 99)), parsed.economy.sell_prices)
	if rare == null: return {}
	parsed["rare"] = rare
	return parsed

## C-197 `seed_aid` with the server's bounds: a crop's seed that Jasmine sells (its price is what "no coins" means),
## 1–99 of it; {} when out of them.
static func _parse_seed_aid(raw: Variant, parsed: Dictionary) -> Dictionary:
	if not raw is Dictionary or not raw.get("item") is String or not _is_id(raw.item) or not whole_in(raw.get("amount"), 1, 99): return {}
	if not parsed.crops.values().any(func(c): return c.seed == raw.item): return {}
	if not parsed.economy.buy_prices.has(raw.item): return {}
	return {"item": raw.item, "amount": int(raw.amount)}

## SEN-C-628 `coffee` with the server's bounds: an item id that is no crop or crop seed, a cooldown of a minute to 7 days,
## 1–99 held, 1–10000 Energy a cup; {} when out of them.
static func _parse_coffee(raw: Variant, parsed: Dictionary) -> Dictionary:
	if not raw is Dictionary or not raw.get("item") is String or not _is_id(raw.item) \
			or not whole_in(raw.get("cooldown_seconds"), 60, 7 * 86400) or not whole_in(raw.get("max_held"), 1, 99) \
			or not whole_in(raw.get("energy"), 1, 10000):
		return {}
	if parsed.crops.has(raw.item) or parsed.crops.values().any(func(c): return c.seed == raw.item): return {}
	return {"item": raw.item, "cooldown_seconds": int(raw.cooldown_seconds), "max_held": int(raw.max_held), "energy": int(raw.energy)}

## C-191 `requests` with the server's bounds (requests.ts parseRequestRules), whole numbers made ints; {} when out of them.
## Templates keep the file's order (the draw indexes them in it).
static func _parse_requests(raw: Variant, parsed: Dictionary) -> Dictionary:
	if not raw is Dictionary or not whole_in(raw.get("slots"), 1, MAX_SLOTS) or not whole_in(raw.get("done_refill_seconds"), 0, 30 * 86400) \
			or not whole_in(raw.get("drop_refill_seconds"), 0, 30 * 86400) or not whole_in(raw.get("expire_seconds"), 3600, 30 * 86400) \
			or not whole_in(raw.get("daily_max"), 1, 100) or not whole_in(raw.get("daily_bonus_max"), 0, 100000) \
			or not whole_in(raw.get("floor_percent"), 1, 100):
		return {}
	var out := {}
	for field in ["slots", "done_refill_seconds", "drop_refill_seconds", "expire_seconds", "daily_max", "daily_bonus_max", "floor_percent"]:
		out[field] = int(raw[field])
	out.tiers = _parse_tiers(raw.get("tiers"))
	if out.tiers.is_empty(): return {}
	# C-197: tiers by item (an item not sold yet may be listed: milk and wool ahead of their buildings).
	out.item_tiers = {}
	if raw.has("item_tiers"):
		if not raw.item_tiers is Dictionary: return {}
		for item in raw.item_tiers:
			var by_item := _parse_tiers(raw.item_tiers[item])
			if not item is String or not _is_id(item) or by_item.is_empty(): return {}
			out.item_tiers[item] = by_item
	if not raw.get("templates") is Dictionary or raw.templates.is_empty(): return {}
	out.templates = {}
	for id in raw.templates:
		var t = raw.templates[id]
		if not id is String or not t is Dictionary: return {}
		var named := ["item", "group", "dish_tier", "goods"].filter(func(f): return t.has(f))
		if named.size() != 1: return {}
		out.templates[id] = {}
		# SEN-C-831: any processed good the farm can make now (`goods: true` only).
		if t.has("goods"):
			if not t.goods is bool or not t.goods: return {}
			out.templates[id].goods = true
		if t.has("item"):
			if not _is_id(t.item) or not parsed.economy.sell_prices.has(t.item): return {}
			out.templates[id].item = t.item
		# C-237: any of a kitchen group (all sold at Jasmine's), or any dish of a tier the kitchen has.
		if t.has("group"):
			var members = parsed.kitchen.get("groups", {}).get(t.group) if _is_id(t.group) else null
			if not members is Array or ("@" + str(t.group)).begins_with(DISH_TIER_PREFIX) \
					or not (members as Array).all(func(x): return parsed.economy.sell_prices.has(x)):
				return {}
			out.templates[id].group = t.group
		if t.has("dish_tier"):
			if not whole_in(t.dish_tier, 1, 9) or not parsed.kitchen.get("recipes", {}).values().any(func(r): return int(r.tier) == int(t.dish_tier)):
				return {}
			out.templates[id].dish_tier = int(t.dish_tier)
		if t.has("building"):
			if not t.building is String or not parsed.buildings.has(t.building): return {}
			out.templates[id].building = t.building
		# A template's own tiers (count and bonus by item), else the shared ones.
		if t.has("tiers"):
			var own := _parse_tiers(t.tiers)
			if own.is_empty(): return {}
			out.templates[id].tiers = own
		if t.has("habit"):
			var h = t.habit
			if not h is Dictionary or not h.get("of") in HABITS or not whole_in(h.get("min"), 0, 100000) \
					or not whole_in(h.get("recent_seconds"), 3600, 30 * 86400):
				return {}
			out.templates[id].habit = {"of": h.of, "min": int(h.min), "recent_seconds": int(h.recent_seconds)}
		if t.has("group") and "@" + str(t.group) == COMBO_ITEM: return {}
	# C-696: the combo order's rules (server parseCombo); out of bounds, the rules are refused.
	if raw.has("combo"):
		var combo := _parse_combo(raw.combo, out.templates)
		if combo.is_empty(): return {}
		out.combo = combo
	# SEN-C-844: the daily order's rules (server parseDailyOrder).
	if raw.has("daily_order"):
		var order := _parse_daily_order(raw.daily_order, out)
		if order.is_empty(): return {}
		out.daily_order = order
	return out

## A [low, high] range of whole numbers in [low_min, high], low not above high, or [] (server isRange).
static func _range(raw: Variant, low_min: int, high: int) -> Array:
	if not raw is Array or raw.size() != 2 or not whole_in(raw[0], low_min, high) or not whole_in(raw[1], int(raw[0]) if _number(raw[0]) else low_min, high):
		return []
	return [int(raw[0]), int(raw[1])]

## SEN-C-844 `requests.daily_order` with the server's bounds (requests.ts parseDailyOrder): its template an id neither a template nor the
## combo order has, min_level 1–999, bonus 0–10000; `sizes` from 1 kind of building, rising (to 16), goods 1–8 kinds, goods_qty
## 1–999, raw 0–8 kinds, goods + raw at most 8; `raw_qty` by item templates, 1–999 low to high; {} when out of them.
static func _parse_daily_order(raw: Variant, q: Dictionary) -> Dictionary:
	if not raw is Dictionary or not _is_id(raw.get("template")) or q.templates.has(raw.template) \
			or raw.template == q.get("combo", {}).get("template") or not whole_in(raw.get("min_level"), 1, 999) \
			or not whole_in(raw.get("bonus"), 0, 10000) or not raw.get("sizes") is Array \
			or raw.sizes.is_empty() or not raw.get("raw_qty") is Dictionary:
		return {}
	var out := {"template": raw.template, "min_level": int(raw.min_level), "bonus": int(raw.bonus), "sizes": [], "raw_qty": {}}
	for z in raw.sizes:
		if not z is Dictionary: return {}
		var low := 1 if out.sizes.is_empty() else int(out.sizes[-1].buildings) + 1
		var goods := _range(z.get("goods"), 1, MAX_KINDS)
		var goods_qty := _range(z.get("goods_qty"), 1, 999)
		var raws := _range(z.get("raw"), 0, MAX_KINDS)
		if not whole_in(z.get("buildings"), low, 16) or (out.sizes.is_empty() and int(z.buildings) != 1) or goods.is_empty() \
				or goods_qty.is_empty() or raws.is_empty() or int(goods[1]) + int(raws[1]) > MAX_KINDS:
			return {}
		out.sizes.append({"buildings": int(z.buildings), "goods": goods, "goods_qty": goods_qty, "raw": raws})
	for id in raw.raw_qty:
		var r := _range(raw.raw_qty[id], 1, 999)
		if not q.templates.has(id) or not q.templates[id].has("item") or r.is_empty(): return {}
		out.raw_qty[id] = r
	return out

## C-696 `requests.combo` with the server's bounds (requests.ts parseCombo): its template an id no template has, min_level
## 1–999, chance_percent 0–100, daily_max 1–100, min_kinds 2–8, max_kinds from it to 8, bonus 0–10000, `qty` by template
## [low, high] 1–999 low to high; {} when out of them.
static func _parse_combo(raw: Variant, templates: Dictionary) -> Dictionary:
	if not raw is Dictionary or not _is_id(raw.get("template")) or templates.has(raw.template) or not whole_in(raw.get("min_level"), 1, 999) \
			or not whole_in(raw.get("chance_percent"), 0, 100) or not whole_in(raw.get("daily_max"), 1, 100) \
			or not whole_in(raw.get("min_kinds"), 2, MAX_KINDS) or not whole_in(raw.get("bonus"), 0, 10000) \
			or not whole_in(raw.get("max_kinds"), int(raw.min_kinds), MAX_KINDS):
		return {}
	var out := {"template": raw.template, "qty": {}}
	for field in ["min_level", "chance_percent", "daily_max", "min_kinds", "max_kinds", "bonus"]: out[field] = int(raw[field])
	if raw.has("qty"):
		if not raw.qty is Dictionary: return {}
		for id in raw.qty:
			var r = raw.qty[id]
			if not templates.has(id) or not r is Array or r.size() != 2 or not whole_in(r[0], 1, 999) \
					or not whole_in(r[1], int(r[0]) if _number(r[0]) else 1, 999):
				return {}
			out.qty[id] = [int(r[0]), int(r[1])]
	return out

## Tiers with the server's bounds (requests.ts parseTiers): from Lv1, levels rising, counts 1–999 low to high, bonus
## 0–10000; [] when out of them.
static func _parse_tiers(raw: Variant) -> Array:
	if not raw is Array or raw.is_empty(): return []
	var out: Array = []
	for t in raw:
		if not t is Dictionary or not whole_in(t.get("level"), 1, 999) or not t.get("qty") is Array or t.qty.size() != 2 \
				or not whole_in(t.qty[0], 1, 999) or not whole_in(t.qty[1], int(t.qty[0]) if _number(t.qty[0]) else 1, 999) \
				or not whole_in(t.get("bonus"), 0, 10000):
			return []
		if (out.is_empty() and int(t.level) != 1) or (not out.is_empty() and int(t.level) <= int(out[-1].level)): return []
		out.append({"level": int(t.level), "qty": [int(t.qty[0]), int(t.qty[1])], "bonus": int(t.bonus)})
	return out

## C-154 a building's `livestock` with the server's bounds (rules.ts parseLivestock), whole numbers made ints; {} when
## out of them. `spots` stay [x, z] floats in the building's own unturned frame, in cells.
## SEN-C-775: `open` {level, ranching?}, `newbie` {hours, produce_seconds not above the rule's}, `trough_hours` 1–168; the starter
## herd may be empty when `buy` has a `first` and its own `animals`; one spot at least (drops share spots past them).
static func _parse_livestock(raw: Variant, building: Dictionary) -> Dictionary:
	if not raw is Dictionary or not raw.get("animals") is Array or raw.animals.size() > MAX_ANIMALS: return {}
	for a in raw.animals:
		if not a is String: return {}
	if not raw.get("feed") is String or not raw.get("product") is String or not whole_in(raw.get("amount"), 1, 99) \
			or not whole_in(raw.get("produce_seconds"), 1, 7 * 24 * 3600) or not whole_in(raw.get("max_ground"), 1, MAX_GROUND_DROPS) \
			or (raw.has("feed_amount") and not whole_in(raw.feed_amount, 1, 99)):
		return {}
	if raw.has("open") and (not raw.open is Dictionary or not whole_in(raw.open.get("level"), 1, MAX_FARM_LEVEL) \
			or (raw.open.has("ranching") and not whole_in(raw.open.ranching, 1, 99))):
		return {}
	if raw.has("newbie") and (not raw.newbie is Dictionary or not whole_in(raw.newbie.get("hours"), 1, 24 * 365) \
			or not whole_in(raw.newbie.get("produce_seconds"), 1, int(raw.produce_seconds))):
		return {}
	if raw.has("trough_hours") and not whole_in(raw.trough_hours, 1, 24 * 7): return {}
	if not raw.get("spots") is Array or raw.spots.is_empty() or raw.spots.size() > MAX_GROUND_DROPS * 4: return {}
	var spots := []
	for p in raw.spots:
		if not p is Array or p.size() != 2 or not _number(p[0]) or not _number(p[1]): return {}
		if float(p[0]) < 0 or float(p[0]) > float(building.width) or float(p[1]) < 0 or float(p[1]) > float(building.depth): return {}
		# C-202: not inside a cutout either (on its edge is the footprint's).
		for r in building.get("cutouts", []):
			if float(p[0]) > float(r[0]) and float(p[0]) < float(r[0]) + float(r[2]) and float(p[1]) > float(r[1]) \
					and float(p[1]) < float(r[1]) + float(r[3]):
				return {}
		spots.append(Vector2(float(p[0]), float(p[1])))
	var out := {"animals": raw.animals.duplicate(), "feed": raw.feed, "feed_amount": int(raw.get("feed_amount", 1)), "product": raw.product,
		"amount": int(raw.amount),
		"produce_seconds": int(raw.produce_seconds), "max_ground": int(raw.max_ground), "spots": spots}
	if raw.has("open"):
		out.open = {"level": int(raw.open.level)}
		if raw.open.has("ranching"): out.open.ranching = int(raw.open.ranching)
	if raw.has("newbie"): out.newbie = {"hours": int(raw.newbie.hours), "produce_seconds": int(raw.newbie.produce_seconds)}
	if raw.has("trough_hours"): out.trough_hours = int(raw.trough_hours)
	if raw.has("buy"):
		var buy := _parse_animal_buy(raw.buy, (raw.animals as Array).size())
		if buy.is_empty(): return {}
		out.buy = buy
	if (raw.animals as Array).is_empty() and (not out.has("buy") or not out.buy.has("first") or not out.buy.has("animals")): return {}
	# SEN-C-795 (server rules.ts parseLivestock): a Lv1 building's `capacity` between its starters and buy.max; each of `levels`
	# (Lv2 on) holding no fewer than the level under it, at most buy.max, opening no earlier; its price, materials and bonus bounded.
	var top := int(out.buy.max) if out.has("buy") else MAX_ANIMALS
	if raw.has("capacity"):
		if not whole_in(raw.capacity, maxi(1, (raw.animals as Array).size()), top): return {}
		out.capacity = int(raw.capacity)
	if raw.has("levels"):
		if not raw.levels is Array or (raw.levels as Array).is_empty() or (raw.levels as Array).size() > MAX_HOUSE_LEVEL - 1: return {}
		var room := house_capacity(out, 1)
		var from := 1
		var levels := []
		for v in raw.levels:
			if not v is Dictionary or not whole_in(v.get("farm_level"), from, MAX_FARM_LEVEL) or not whole_in(v.get("coins"), 0, MAX_BUILDING_COINS) \
					or not whole_in(v.get("capacity"), room, top) or not whole_in(v.get("bonus_percent"), 0, 1000) or not v.get("materials") is Dictionary:
				return {}
			var materials := {}
			for item in v.materials:
				if not _is_id(item) or not whole_in(v.materials[item], 1, 9999): return {}
				materials[item] = int(v.materials[item])
			levels.append({"farm_level": int(v.farm_level), "coins": int(v.coins), "materials": materials, "capacity": int(v.capacity),
				"bonus_percent": int(v.bonus_percent)})
			room = int(v.capacity)
			from = int(v.farm_level)
		out.levels = levels
	return out

## SEN-C-795 (server rules.ts houseLevelOf): a livestock building's level in the save: none (new, an old save) or malformed is 1,
## past the rules' top the top.
static func house_level(rule: Dictionary, building: Dictionary) -> int:
	var v = building.get("level")
	var n := int(v) if whole_in(v, 1, 1 << 30) else 1
	return mini(n, 1 + (rule.get("levels", []) as Array).size())

## SEN-C-795 (rule 3; server houseCapacity): how many a building at `level` holds.
static func house_capacity(rule: Dictionary, level: int) -> int:
	var levels: Array = rule.get("levels", [])
	if level >= 2 and level - 2 < levels.size(): return int(levels[level - 2].capacity)
	if rule.has("capacity"): return int(rule.capacity)
	if rule.has("buy"): return int(rule.buy.max)
	return maxi(1, (rule.get("animals", []) as Array).size())

## SEN-C-795 (rule 6; server houseBonus): the percent more a building at `level` lays (0 at Lv1).
static func house_bonus(rule: Dictionary, level: int) -> int:
	var levels: Array = rule.get("levels", [])
	return int(levels[level - 2].bonus_percent) if level >= 2 and level - 2 < levels.size() else 0

## SEN-C-795 (server nextHouseLevel): the rule of a building at `level` going one up; {} at the top or with no levels.
static func next_house_level(rule: Dictionary, level: int) -> Dictionary:
	var levels: Array = rule.get("levels", [])
	return levels[level - 1] if level >= 1 and level - 1 < levels.size() else {}

## SEN-C-795 (rule 8, SEN-Q-1254 A ②; server upgradesCost): what a building's upgrades from Lv1 to `level` cost in all.
static func upgrades_cost(rule: Dictionary, level: int) -> Dictionary:
	var out := {"coins": 0, "materials": {}}
	var levels: Array = rule.get("levels", [])
	for i in mini(maxi(0, level - 1), levels.size()):
		out.coins = int(out.coins) + int(levels[i].coins)
		for item: String in levels[i].materials:
			out.materials[item] = int(out.materials.get(item, 0)) + int(levels[i].materials[item])
	return out

## SEN-C-795 (rule 6; server houseExtra): what a meal at an upgraded building lays more: amount × its level's bonus %, the whole
## part outright, the share of one by hash32 of the building and drop ids (the server's same throw).
static func house_extra(rule: Dictionary, building: Dictionary, drop_id: int) -> int:
	var total := int(rule.amount) * house_bonus(rule, house_level(rule, building))
	if total <= 0: return 0
	return total / 100 + (1 if hash32("house:%d:%d" % [int(building.id), drop_id]) % 100 < total % 100 else 0)

## SEN-C-795 (server farm.ts upgrade_building): why upgrading `building` one level is refused now, in the server's order: NO_BUILDING,
## NOT_UPGRADABLE, BUILDING_MAX_LEVEL, CONDITION_NOT_MET (the farm level), NOT_ENOUGH (the materials in the rules' order), NOT_ENOUGH_COINS;
## {code: ""} when it can be. `building` {} is one the save lacks.
static func upgrade_refusal(rule_set: Dictionary, state: Dictionary, building: Dictionary, id := 0) -> Dictionary:
	if building.is_empty(): return {"code": "NO_BUILDING", "detail": {"building": id}}
	var at := int(building.id)
	var rule := livestock_of(rule_set, building)
	if (rule.get("levels", []) as Array).is_empty(): return {"code": "NOT_UPGRADABLE", "detail": {"building": at}}
	var level := house_level(rule, building)
	var next := next_house_level(rule, level)
	if next.is_empty(): return {"code": "BUILDING_MAX_LEVEL", "detail": {"building": at, "level": level}}
	if farm_level(state) < int(next.farm_level):
		return {"code": "CONDITION_NOT_MET", "detail": {"level": farm_level(state), "min_level": int(next.farm_level)}}
	var bag: Dictionary = state.get("bag", {})
	for item: String in next.materials:
		if int(bag.get(item, 0)) < int(next.materials[item]):
			return {"code": "NOT_ENOUGH", "detail": {"item": item, "have": int(bag.get(item, 0)), "need": int(next.materials[item])}}
	if int(state.get("coins", 0)) < int(next.coins):
		return {"code": "NOT_ENOUGH_COINS", "detail": {"coins": int(state.get("coins", 0)), "need": int(next.coins)}}
	return {"code": "", "detail": {}}

## SEN-C-601: a livestock rule's `buy` with the server's bounds (rules.ts parseLivestock, SEN-C-600): `max` from the
## animals a new building brings to MAX_ANIMALS, optional `animals` (1–MAX_ANIMALS ids, the bought ones' looks). {} when out
## of them (the rules are refused, as the server's).
## SEN-C-775: `first` {coins, feed} for an empty building's first animal.
## SEN-C-825 (R15): `batches` from the 2nd animal on, each {to, coins 0–100000, feed 0–999, optional ranching 1–99}, `to`
## growing from 2, the last at `max` (none when max is 1); SEN-C-795's per-head `prices` are gone.
static func _parse_animal_buy(raw: Variant, brought: int) -> Dictionary:
	if not raw is Dictionary or not whole_in(raw.get("max"), maxi(1, brought), MAX_ANIMALS) or not raw.get("batches") is Array:
		return {}
	var batches := []
	var after := 1
	for p in raw.batches:
		if not p is Dictionary or not whole_in(p.get("to"), after + 1, int(raw.max)) or not whole_in(p.get("coins"), 0, 100000) \
				or not whole_in(p.get("feed"), 0, 999) or (p.has("ranching") and not whole_in(p.ranching, 1, 99)):
			return {}
		var batch := {"to": int(p.to), "coins": int(p.coins), "feed": int(p.feed)}
		if p.has("ranching"): batch.ranching = int(p.ranching)
		batches.append(batch)
		after = int(p.to)
	if after != int(raw.max): return {}
	var out := {"max": int(raw.max), "batches": batches}
	if raw.has("first"):
		var f = raw.first
		if not f is Dictionary or not whole_in(f.get("coins"), 0, 100000) or not whole_in(f.get("feed"), 0, 999) or f.has("ranching"): return {}
		out.first = {"coins": int(f.coins), "feed": int(f.feed)}
	if raw.has("animals"):
		if not raw.animals is Array or raw.animals.is_empty() or raw.animals.size() > MAX_ANIMALS: return {}
		for a in raw.animals:
			if not _is_id(a): return {}
		out.animals = raw.animals.duplicate()
	return out

## SEN-C-825 (R15; the server's rules.ts nextAnimals): the batch the player buys next when they have `have` of the kind:
## {count, coins, feed (the whole batch's), animals (the looks, the `n`-th from the 2nd taking buy.animals[(n − 2) % size], else
## the rule's animals), ranching (the level it asks, 0 for none)}; {} when the rule sells none or the quota is reached.
## - `have` 0: the first (buy.first, a batch of one), looking like buy.animals' first, asking `open.ranching`; {} without `first`.
## - else the batch the (have + 1)-th is in. Only an old save bought one at a time stands inside one: the rest of it, its coins
##   and feed by the share of it left (rounded half up), the batch's sum kept.
static func next_animals(rule: Dictionary, have: int) -> Dictionary:
	var buy: Dictionary = rule.get("buy", {})
	if buy.is_empty() or have >= int(buy.max): return {}
	var looks: Array = buy.get("animals", rule.get("animals", []))
	if have < 1:
		if not buy.has("first"): return {}
		return {"count": 1, "coins": int(buy.first.coins), "feed": int(buy.first.feed), "animals": [str(looks[0])],
			"ranching": int(rule.get("open", {}).get("ranching", 0))}
	var after := 1
	for batch: Dictionary in buy.batches:
		if int(batch.to) > have:
			var size := int(batch.to) - after
			var count := int(batch.to) - have
			var animals: Array = []
			for i in count: animals.append(str(looks[(have + i - 1) % looks.size()]))
			return {"count": count, "coins": _share(int(batch.coins), count, size), "feed": _share(int(batch.feed), count, size),
				"animals": animals, "ranching": int(batch.get("ranching", 0))}
		after = int(batch.to)
	return {}

## SEN-C-825: `part` of `whole` animals' `n` (coins or feed), rounded half up (the server's share in nextAnimals).
static func _share(n: int, part: int, whole: int) -> int:
	return n if part == whole else int(floor(float(n) * part / whole + 0.5 + 1e-9))

## SEN-C-816: how many animals of house type `type` the player has: in this parcel's houses of that type, in the other
## parcels' (`other_animals`, filled by the server) and in the bag (the quota counts them all; the server's ownedAnimals).
static func owned_animals(state: Dictionary, type: String) -> int:
	var n := (state.get("bag_animals", {}).get(type, []) as Array).size() + int(state.get("other_animals", {}).get(type, 0))
	for b: Dictionary in buildings_of(state):
		if str(b.get("type", "")) == type and b.get("animals") is Array: n += (b.animals as Array).size()
	return n

## SEN-C-816: the player's quota of a kind of livestock rule `rule` (buy.max, else what it starts with; the server's
## animalQuota). One house holds what its own level allows (SEN-C-795 house_capacity).
static func animal_quota(rule: Dictionary) -> int:
	return int(rule.get("buy", {}).get("max", (rule.get("animals", []) as Array).size()))

## SEN-C-816: why `place_animal` into `building` is refused, in the server's order: {code, detail}, code "" when it can.
static func place_animal_refusal(rule_set: Dictionary, state: Dictionary, building: Dictionary, id := 0) -> Dictionary:
	if building.is_empty(): return {"code": "NO_BUILDING", "detail": {"building": id}}
	var rule := livestock_of(rule_set, building)
	if rule.is_empty() or not building.get("animals") is Array: return {"code": "NOT_LIVESTOCK", "detail": {"building": int(building.id)}}
	if (state.get("bag_animals", {}).get(str(building.type), []) as Array).is_empty():
		return {"code": "NO_ANIMAL", "detail": {"building": int(building.id), "animal": str(building.type)}}
	# SEN-C-795 (rule 3): a house holds what its own level allows.
	var cap := house_capacity(rule, house_level(rule, building))
	if (building.animals as Array).size() >= cap: return {"code": "HOUSE_FULL", "detail": {"building": int(building.id), "max": cap}}
	return {"code": "", "detail": {}}

## SEN-C-816: animals of house type `type` into the bag, after those already there.
static func _to_bag(next: Dictionary, type: String, looks: Array) -> void:
	if looks.is_empty(): return
	if not next.get("bag_animals") is Dictionary: next.bag_animals = {}
	next.bag_animals[type] = (next.bag_animals.get(type, []) as Array) + looks

## SEN-C-601: why `buy_animal` at `building` is refused now, in the server's order (farm.ts, SEN-C-599#19: no building →
## full → feed → coins): {code, detail}, code "" when it can be bought. `building` {} is a building the save lacks.
## SEN-C-775 (R15): after the limit, an empty building's first animal waits for the farm level it opens at (CONDITION_NOT_MET)
## and every animal for its Ranching level (SKILL_LOW), before the feed and the coins.
static func buy_animal_refusal(rule_set: Dictionary, state: Dictionary, building: Dictionary, id := 0) -> Dictionary:
	if building.is_empty(): return {"code": "NO_BUILDING", "detail": {"building": id}}
	var at := int(building.id)
	var rule := livestock_of(rule_set, building)
	if rule.is_empty() or not building.get("animals") is Array:
		return {"code": "NOT_LIVESTOCK", "detail": {"building": at}}
	if not rule.has("buy"): return {"code": "NOT_FOR_SALE", "detail": {"building": at}}
	# SEN-C-816: the limit is the kind's quota (every one in its houses here and in the bag), the price by that count.
	var owned := owned_animals(state, str(building.type))
	if owned >= int(rule.buy.max): return {"code": "ANIMAL_LIMIT", "detail": {"building": at, "max": int(rule.buy.max)}}
	# SEN-C-825 (R15): a whole batch; its Ranching level is how many the player can have (SKILL_LOW below).
	var next := next_animals(rule, owned)
	if next.is_empty(): return {"code": "NOT_FOR_SALE", "detail": {"building": at}}
	if owned == 0 and rule.has("open") and farm_level(state) < int(rule.open.level):
		return {"code": "CONDITION_NOT_MET", "detail": {"level": farm_level(state), "min_level": int(rule.open.level), "skill": "ranching"}}
	if int(next.ranching) > 1:
		var ranching := Skills.level(rule_set, state, "ranching")
		if ranching < int(next.ranching): return {"code": "SKILL_LOW", "detail": {"skill": "ranching", "level": ranching, "need": int(next.ranching)}}
	var have := int(state.get("bag", {}).get(rule.feed, 0))
	if have < int(next.feed): return {"code": "NOT_ENOUGH", "detail": {"item": str(rule.feed), "have": have, "need": int(next.feed)}}
	if int(state.get("coins", 0)) < int(next.coins):
		return {"code": "NOT_ENOUGH_COINS", "detail": {"coins": int(state.get("coins", 0)), "need": int(next.coins)}}
	return {"code": "", "detail": {}}

## C-202 a type's `cutouts` with the server's bounds (rules.ts parseCutouts): at most MAX_CUTOUTS whole-cell rects
## [x, z, width, depth], each non-empty inside the width × depth footprint, leaving at least one cell.
static func _cutouts_fit(raw: Variant, width: int, depth: int) -> bool:
	if not raw is Array or raw.size() > MAX_CUTOUTS: return false
	for r in raw:
		if not r is Array or r.size() != 4 or not whole_in(r[0], 0, width - 1) or not whole_in(r[1], 0, depth - 1) \
				or not whole_in(r[2], 1, width - int(r[0])) or not whole_in(r[3], 1, depth - int(r[1])):
			return false
	return not own_cells(Vector2i(width, depth), raw).is_empty()

static func _cutout_ints(raw: Array) -> Array:
	return raw.map(func(r): return [int(r[0]), int(r[1]), int(r[2]), int(r[3])])

## C-152 `farm_levels` with the server's bounds (rules.ts parseFarmLevels): from Lv2 on, one entry a level, coins 0–100000,
## materials and gifts 1–999 each, a level's building limits for known types and never below the one before; null when
## out of them. Integers made ints.
## SEN-C-754: `items` may name FISH_ANY (any fish, only with fishing rules); `skills` {skill: 1–99}, a known skill each.
static func _parse_levels(raw: Variant, buildings: Dictionary, has_fish := true) -> Variant:
	if not raw is Array or raw.size() > MAX_FARM_LEVEL - 1: return null
	var most := {}
	for type: String in buildings: most[type] = int(buildings[type].max)
	var out: Array = []
	for i in raw.size():
		var l = raw[i]
		if not l is Dictionary or not whole_in(l.get("level"), i + 2, i + 2) or not whole_in(l.get("coins"), 0, 100000): return null
		var level := {"level": i + 2, "coins": int(l.coins)}
		for field in ["items", "gift"]:
			if field == "gift" and not l.has("gift"): continue
			var items = l.get(field)
			if not items is Dictionary: return null
			level[field] = {}
			for id in items:
				if not id is String or not whole_in(items[id], 1, 999): return null
				if field == "items" and id == FISH_ANY and not has_fish: return null
				if id != FISH_ANY and not _is_id(id): return null
				level[field][id] = int(items[id])
		if l.has("skills"):
			if not l.skills is Dictionary: return null
			level.skills = {}
			for id in l.skills:
				if not id in Skills.SKILLS or not whole_in(l.skills[id], 1, 99): return null
				level.skills[id] = int(l.skills[id])
		if l.has("buildings"):
			if not l.buildings is Dictionary: return null
			level.buildings = {}
			for type in l.buildings:
				if not type is String or not most.has(type) or not whole_in(l.buildings[type], int(most[type]), MAX_BUILDINGS): return null
				most[type] = int(l.buildings[type])
				level.buildings[type] = most[type]
		out.append(level)
	return out

## C-58 `economy`: sell prices and blueprints; C-149 buy prices (Jasmine's shelf). SEN-C-776: a blueprint is
## {start: bool, min_level: int} (start: from the beginning; else claimed free from `min_level`, default 1), `repeat`
## {mult, exempt} and `demolish` {refund, sapling?} when given; {} (the rules refused) when a blueprint, repeat or demolish is out of
## the server's bounds.
## C-290: `clear_drops`, a yard obstacle role -> {item, amount, energy, max_objects} (server rules.ts ClearDrop bounds:
## 1–99 items, 0–1000 Energy, 1–8192 drops a farm ever gets for the role); an entry out of them is left out.
## {sell_prices:{}, buy_prices:{}, blueprints:{}, clear_drops:{}} when absent.
static func _parse_economy(raw: Variant) -> Dictionary:
	var out := {"sell_prices": {}, "buy_prices": {}, "blueprints": {}, "clear_drops": {}}
	if not raw is Dictionary: return out
	if raw.get("clear_drops") is Dictionary:
		for role in raw.clear_drops:
			var drop = raw.clear_drops[role]
			if _is_id(role) and drop is Dictionary and _is_id(drop.get("item")) and whole_in(drop.get("amount"), 1, 99) \
					and whole_in(drop.get("energy"), 0, 1000) and whole_in(drop.get("max_objects"), 1, MAX_CELLS):
				out.clear_drops[role] = {"item": drop.item, "amount": int(drop.amount), "energy": int(drop.energy),
					"max_objects": int(drop.max_objects)}
	for field in ["sell_prices", "buy_prices"]:
		if raw.get(field) is Dictionary:
			for id in raw[field]:
				if id is String and whole_in(raw[field][id], 1, 100000): out[field][id] = int(raw[field][id])
	# SEN-C-778: the stalls with the server's bounds (rules.ts parseEconomy): each sells at least one thing, all for sale,
	# each thing at one stall only; `daily` 1–999 of that stall's own goods. Out of them: the rules are refused.
	if raw.has("shops"):
		if not raw.shops is Dictionary: return {}
		var shops := {}
		var sold := {}
		for id in raw.shops:
			var shop = raw.shops[id]
			if not _is_id(id) or id == MARKET_SHOP or not shop is Dictionary or not shop.get("goods") is Array or (shop.goods as Array).is_empty():
				return {}
			var goods: Array[String] = []
			for item in shop.goods:
				if not _is_id(item) or not out.buy_prices.has(item) or sold.has(item): return {}
				sold[item] = true
				goods.append(item)
			var daily := {}
			if shop.has("daily"):
				if not shop.daily is Dictionary: return {}
				for item in shop.daily:
					if not item in goods or not whole_in(shop.daily[item], 1, 999): return {}
					daily[item] = int(shop.daily[item])
			shops[id] = {"goods": goods, "daily": daily}
		out["shops"] = shops
	if raw.get("blueprints") is Dictionary:
		for id in raw.blueprints:
			var rule = raw.blueprints[id]
			if not id is String or not rule is Dictionary or (rule.has("start") and not rule.start is bool) \
					or (rule.has("min_level") and (not whole_in(rule.min_level, 1, MAX_FARM_LEVEL) or rule.get("start") == true)):
				return {}
			var start: bool = rule.get("start") == true
			out.blueprints[id] = {"start": start, "min_level": 1 if start else int(rule.get("min_level", 1))}
	if raw.has("repeat"):
		var r = raw.repeat
		if not r is Dictionary or not _number(r.get("mult")) or float(r.mult) < 1.0 or float(r.mult) > 4.0 or not r.get("exempt") is Array:
			return {}
		out["repeat"] = {"mult": float(r.mult), "exempt": (r.exempt as Array).duplicate()}
	if raw.has("demolish"):
		var d = raw.demolish
		var share := func(v: Variant) -> bool: return _number(v) and float(v) >= 0.0 and float(v) <= 1.0
		if not d is Dictionary or not share.call(d.get("refund")) or (d.has("sapling") and not share.call(d.sapling)): return {}
		out["demolish"] = {"refund": float(d.refund)}
		if d.has("sapling"): out.demolish["sapling"] = float(d.sapling)   # SEN-C-800 (owner SEN-Q-1296 A): a fruit tree's share
	# SEN-C-818: the most one item may be locked (server rules.ts: 1–99999).
	if raw.has("lock_max"):
		if not whole_in(raw.lock_max, 1, MAX_LOCK_COUNT): return {}
		out["lock_max"] = int(raw.lock_max)
	return out

## C-148 `energy` with the server's bounds (energy.ts parseEnergyRules), integers made ints; {} when out of them.
static func _parse_energy(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not whole_in(raw.get("max_base"), 1, 10000) or not whole_in(raw.get("per_level"), 0, 1000) \
			or not whole_in(raw.get("regen_ms"), 1000, DAY_MS):
		return {}
	var b = raw.get("blessing")
	var d = raw.get("day")
	if not b is Dictionary or not whole_in(b.get("days"), 0, 365) or not _number(b.get("regen_mult")) \
			or float(b.regen_mult) < 1.0 or float(b.regen_mult) > 10.0:
		return {}
	if not d is Dictionary or not whole_in(d.get("utc_offset_hours"), -12, 14) or not whole_in(d.get("rollover_hour"), 0, 23):
		return {}
	if not raw.get("costs") is Dictionary: return {}
	var costs := {}
	for type in raw.costs:
		if type not in PRICED or not whole_in(raw.costs[type], 0, 1000): return {}
		costs[type] = int(raw.costs[type])
	return {"max_base": int(raw.max_base), "per_level": int(raw.per_level), "regen_ms": int(raw.regen_ms),
		"blessing": {"days": int(b.days), "regen_mult": float(b.regen_mult)},
		"day": {"utc_offset_hours": int(d.utc_offset_hours), "rollover_hour": int(d.rollover_hour)}, "costs": costs}

static func empty_state() -> Dictionary:
	return {"v": STATE_VERSION, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": null,
		"coins": 0, "sales": 0, "gathered": {}, "blueprints_claimed": {}, "drops": [], "drop_seq": 0, "pail_water": 0, "grants": {},
		"level": 1, "board": empty_board(), "requests_done": 0, "seed_aid_day": null, "kitchen": Kitchen.empty_kitchen()}

## A board with no slots yet (C-191; server requests.ts emptyBoard).
static func empty_board() -> Dictionary:
	return {"slots": [], "seq": 0, "day": null, "done_today": 0, "bonus_today": 0}

## A state as returned by the server, with JSON floats turned back into integers.
## Returns {} for anything that is not a v1 farm.
static func normalize(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not whole_in(raw.get("v"), STATE_VERSION, STATE_VERSION):
		return {}
	var state := empty_state()
	for list: String in ["cleared", "tilled"]:
		if not raw.get(list) is Array: return {}
		for key in raw[list]:
			if parse_key(key) == null: return {}
			state[list].append(key)
	if not raw.get("crops") is Dictionary or not raw.get("bag") is Dictionary: return {}
	for key in raw.crops:
		var crop = raw.crops[key]
		if parse_key(key) == null or not crop is Dictionary or not crop.get("crop") is String: return {}
		if not _number(crop.get("planted_at")) or not _number(crop.get("ripe_at")): return {}
		state.crops[key] = {"crop": crop.crop, "planted_at": int(crop.planted_at), "ripe_at": int(crop.ripe_at)}
		# C-151: null is sown but not watered; a number is when it was watered; absent (sown before watering) counts as watered.
		if crop.has("watered_at"):
			if crop.watered_at != null and not _number(crop.watered_at): return {}
			state.crops[key].watered_at = int(crop.watered_at) if crop.watered_at != null else null
		# SEN-C-775: fertilized.
		if crop.get("fertilized") == true: state.crops[key].fertilized = true
		# C-775#48: the fertilizer's throw (0–99) made when it was spread.
		if whole_in(crop.get("fertilizer_roll"), 0, 99): state.crops[key].fertilizer_roll = int(crop.fertilizer_roll)
	for id in raw.bag:
		if not id is String or not whole_in(raw.bag[id], 0, 1 << 30): return {}
		if int(raw.bag[id]) > 0: state.bag[id] = int(raw.bag[id])
	var house = raw.get("house")
	if house != null and _house(house).is_empty(): return {}
	var buildings = raw.get("buildings")
	if buildings is Array:
		if buildings.size() > MAX_BUILDINGS: return {}
		for b in buildings:
			var read := _house(b)
			if read.is_empty() or not b.get("type") is String or not whole_in(b.get("id"), 1, 1 << 30): return {}
			read.id = int(b.id)
			read.type = b.type
			if b.get("animals") is Array:
				read.animals = []
				for a in b.animals:
					if not a is String: return {}
					read.animals.append(a)
			# C-202: the cutouts it was placed with; malformed ones are not counted (server rules.ts ownCells).
			if b.get("cutouts") is Array:
				var rects: Array = (b.cutouts as Array).filter(func(r): return r is Array and r.size() == 4 \
					and (r as Array).all(func(v): return whole_in(v, -MAX_COORD, MAX_COORD)))
				read.cutouts = _cutout_ints(rects)
			# SEN-C-775: a fruit tree's day it counts from.
			if whole_in(b.get("fruit_day"), -(1 << 30), 1 << 30): read.fruit_day = int(b.fruit_day)
			# SEN-C-777: a processing building's queue, malformed entries dropped (server jobsOf); an empty one is left out.
			var jobs = Processing.jobs_of(b.get("jobs"))
			if jobs is Array and not jobs.is_empty(): read.jobs = jobs
			# SEN-C-795: a livestock building's level once upgraded (none: Lv1).
			if whole_in(b.get("level"), 1, 1 << 30): read.level = int(b.level)
			state.buildings.append(read)
	elif buildings != null:
		return {}
	elif house != null:
		# Before C-150: the one house is cottage 1, where it stood and facing as it did.
		var home := _house(house)
		home.id = 1
		home.type = HOME_BUILDING
		state.buildings.append(home)
	state.house = home_of(state.buildings)
	var welcomed = raw.get("welcomed_at")
	if welcomed != null and not _number(welcomed): return {}
	state.welcomed_at = int(welcomed) if welcomed != null else null
	# C-58 economy: a save from before it has none and reads as 0 coins, nothing sold, gathered or claimed.
	for field in ["coins", "sales", "pail_water"]:
		if raw.has(field):
			if not whole_in(raw[field], 0, MAX_COINS): return {}
			state[field] = int(raw[field])
	for field in ["gathered", "blueprints_claimed", "grants"]:
		if raw.get(field) == null: continue
		if not raw[field] is Dictionary: return {}
		for id in raw[field]:
			if not id is String or not _number(raw[field][id]): return {}
			state[field][id] = int(raw[field][id])
	# C-154 drops: a save from before them has none; malformed entries are dropped, as the server reads them.
	if raw.get("drops") is Array:
		for d in raw.drops:
			var drop := _drop(d)
			if not drop.is_empty(): state.drops.append(drop)
	state.drop_seq = int(raw.drop_seq) if whole_in(raw.get("drop_seq"), 0, MAX_ID) else 0
	for d: Dictionary in state.drops: state.drop_seq = maxi(state.drop_seq, int(d.id))
	# C-152: the farm level; a save from before it (or a malformed one, as the server reads it) is Lv1.
	if whole_in(raw.get("level"), 1, 1 << 30): state.level = int(raw.level)
	# C-191: the request board and the count; a save from before them has an empty board and 0, malformed parts dropped.
	state.board = _board(raw.get("board"))
	state.requests_done = int(raw.requests_done) if whole_in(raw.get("requests_done"), 0, 1 << 30) else 0
	# C-197: the player day of the last seed aid; absent or unreadable (as the server reads it) is never.
	state.seed_aid_day = raw.seed_aid_day if _is_day(raw.get("seed_aid_day")) else null
	# SEN-C-628: the last Coffee claim (server ms), kept only when the save has a whole one (as the server's isCoffeeAt).
	if whole_in(raw.get("coffee_at"), 0, MAX_SAFE_MS): state.coffee_at = int(raw.coffee_at)
	# C-224: the kitchen; a save from before it (or malformed parts, as the server reads them) is an empty kitchen.
	state.kitchen = Kitchen.kitchen_of(raw.get("kitchen"))
	# C-148 Energy: kept when well formed; without it (or malformed, as the server reads it) the farm is at full Energy.
	var energy = raw.get("energy")
	if energy is Dictionary and whole_in(energy.get("value"), 0, 1 << 30) and _number(energy.get("at")) \
			and (energy.get("rested_on") == null or _is_day(energy.get("rested_on"))):
		state.energy = {"value": int(energy.value), "at": int(energy.at), "rested_on": energy.get("rested_on")}
	# SEN-C-776: land steps bought on this parcel, kept only when whole 1–32 (as the server's withEconomy).
	if Land.steps_of(raw) > 0: state.land_steps = Land.steps_of(raw)
	# SEN-C-776: the parcel's land cap the server noted on entering (its geometry's core cells), kept when whole 1–8192.
	if whole_in(raw.get("land_cap"), 1, MAX_CELLS): state.land_cap = int(raw.land_cap)
	# SEN-C-777: the queue upgrade and auto feeder bought, kept when the save has them (server farmUpgradesOf).
	var ups := Processing.upgrades_of(raw.get("farm_upgrades"))
	if not ups.is_empty(): state.farm_upgrades = ups
	# SEN-C-777: the pier's fish traps, kept when one is set (server trapsOf).
	var traps = Processing.traps_of(raw.get("traps"))
	if traps is Array and (traps as Array).any(func(t): return t != null): state.traps = traps
	# SEN-C-779: a bought parcel's record (as the server's boughtOf; malformed reads as the first parcel) and the building types
	# on the player's other parcels (the server fills it; never saved).
	var bought := Plots.bought_of(raw.get("bought"))
	if not bought.is_empty(): state.bought = bought
	if raw.get("other_buildings") is Array:
		state.other_buildings = (raw.other_buildings as Array).filter(func(t): return _is_id(t))
	# SEN-C-816: how many animals of each kind live on the player's other parcels (the quota is per player; the server
	# fills it, never saved); malformed entries are dropped.
	if raw.get("other_animals") is Dictionary:
		var elsewhere := {}
		for type in raw.other_animals:
			if _is_id(type) and whole_in(raw.other_animals[type], 1, MAX_ID): elsewhere[type] = int(raw.other_animals[type])
		if not elsewhere.is_empty(): state.other_animals = elsewhere
	# C-232: the pier's fishing, kept only when the save has it (as the server reads it, fishingOf).
	if raw.has("fishing") and raw.fishing != null: state.fishing = Fishing.fishing_of(raw.fishing)
	# SEN-C-818: the locks, kept only when some are well formed (as the server's locksOf).
	var locks := locks_of(raw.get("locks"))
	if not locks.is_empty(): state.locks = locks
	# SEN-C-778: the day's stall purchases, kept only when well formed (as the server's shopBoughtOf); bad counts dropped.
	var shop = raw.get("shop_bought")
	if shop is Dictionary and _is_day(shop.get("day")):
		var counts := {}
		if shop.get("counts") is Dictionary:
			for id in shop.counts:
				if id is String and whole_in(shop.counts[id], 1, 1 << 30): counts[id] = int(shop.counts[id])
		state.shop_bought = {"day": shop.day, "counts": counts}
	# SEN-C-754: the skills' experience, kept only when the save has it (as the server reads it, skillsOf).
	if raw.has("skills"): state.skills = Skills.skills_of(raw.skills)
	# SEN-C-780: the rare materials' counts, kept only when the save has them (as the server reads them, rareOf).
	if raw.has("rare"): state.rare = Rare.rare_of(raw.rare)
	# C-290: the drops yard clearing has given, per role, kept only when the save has them; malformed entries are dropped.
	if raw.get("cleared_drops") is Dictionary:
		state.cleared_drops = {}
		for role in raw.cleared_drops:
			if role is String and whole_in(raw.cleared_drops[role], 0, 1 << 30): state.cleared_drops[role] = int(raw.cleared_drops[role])
	# C-307: the yard map, what refreshed, the refresh's progress and empty tilled soil's start, as the server reads them.
	Regrow.fields_of(raw, state)
	# SEN-C-816: the bag's animals per house type, first in first out (the server's bag_animals), kept only when the save
	# has some; malformed entries are dropped. SEN-C-600's stored_animals (a taken-down house's herds kept for its type's
	# next placement) join them in the order kept and are not kept themselves (the server's withEconomy).
	var in_bag := bag_animals_of(raw)
	if raw.get("stored_animals") is Dictionary:
		for type in raw.stored_animals:
			if not type is String or not raw.stored_animals[type] is Array: continue
			for herd in raw.stored_animals[type]:
				if herd is Array and herd.all(func(a): return a is String): in_bag[type] = (in_bag.get(type, []) as Array) + herd
	for type: String in in_bag.keys():
		if (in_bag[type] as Array).is_empty(): in_bag.erase(type)
	if not in_bag.is_empty(): state.bag_animals = in_bag
	return state

## SEN-C-818: a save's locks as the server reads them (locksOf): item -> 1..MAX_LOCK_COUNT, the rest left out.
static func locks_of(raw: Variant) -> Dictionary:
	var out := {}
	if not raw is Dictionary: return out
	for id in raw:
		if id is String and str(id).length() >= 1 and str(id).length() <= 64 and whole_in(raw[id], 1, MAX_LOCK_COUNT): out[id] = int(raw[id])
	return out

## SEN-C-818: how many of `id` the player has locked (0: none).
static func locked(state: Dictionary, id: String) -> int:
	return int(state.get("locks", {}).get(id, 0))

## SEN-C-818: how many of `id` Jasmine may buy: what is held less what is locked, never under 0.
static func unlocked(state: Dictionary, id: String) -> int:
	return maxi(0, int(state.get("bag", {}).get(id, 0)) - locked(state, id))

## SEN-C-818: whether `id` can be locked: Jasmine buys it (economy.sell_prices). A long press on anything else does nothing.
static func lockable(rule_set: Dictionary, id: String) -> bool:
	return rule_set.get("economy", {}).get("sell_prices", {}).has(id)

## SEN-C-818: the most one item may be locked (economy.lock_max).
static func lock_max(rule_set: Dictionary) -> int:
	return int(rule_set.get("economy", {}).get("lock_max", LOCK_MAX_DEFAULT))

## SEN-C-816: a save's bag_animals as the server reads it (type -> non-empty list of looks); {} none.
static func bag_animals_of(raw: Variant) -> Dictionary:
	var out := {}
	var given = raw.get("bag_animals") if raw is Dictionary else null
	if not given is Dictionary: return out
	for type in given:
		if type is String and given[type] is Array and not given[type].is_empty() and given[type].all(func(a): return a is String):
			out[type] = (given[type] as Array).duplicate()
	return out

## The save's request board read as the server reads it (requests.ts boardOf): malformed slots and requests left out,
## `seq` at least the highest id on the board, the day's counts only with a day.
static func _board(raw: Variant) -> Dictionary:
	var out := empty_board()
	if not raw is Dictionary: return out
	if raw.get("slots") is Array:
		for sl in raw.slots:
			if not sl is Dictionary or not sl.has("req") or not sl.has("refill_at") or not _number(sl.refill_at): continue
			var req = sl.get("req")
			if req == null:
				out.slots.append({"req": null, "refill_at": int(sl.refill_at)})
				continue
			var r := _request(req)
			if not r.is_empty(): out.slots.append({"req": r, "refill_at": int(sl.refill_at)})
	if whole_in(raw.get("seq"), 0, MAX_ID): out.seq = int(raw.seq)
	for sl: Dictionary in out.slots:
		if sl.req != null: out.seq = maxi(int(out.seq), int(sl.req.id))
	if _is_day(raw.get("day")):
		out.day = raw.day
		if whole_in(raw.get("done_today"), 0, 10000): out.done_today = int(raw.done_today)
		if whole_in(raw.get("bonus_today"), 0, 1000000): out.bonus_today = int(raw.bonus_today)
	# C-696: the day's combo count, only once one was drawn (server boardOf).
	if _is_day(raw.get("combo_day")) and whole_in(raw.get("combo_today"), 1, 10000):
		out.combo_day = raw.combo_day
		out.combo_today = int(raw.combo_today)
	# SEN-C-844: the player day's daily order; malformed, it is left out whole.
	var o = raw.get("daily_order")
	if o is Dictionary and _is_day(o.get("day")) and o.has("req"):
		var r = null if o.req == null else _request(o.req)
		if r == null or not (r as Dictionary).is_empty(): out.daily_order = {"day": o.day, "req": r}
	return out

## One request with whole numbers, or {} when malformed (server requests.ts isRequest).
static func _request(r: Variant) -> Dictionary:
	if not r is Dictionary or not whole_in(r.get("id"), 1, MAX_ID) or not _is_id(r.get("template")) or not _is_request_item(r.get("item")) \
			or not whole_in(r.get("qty"), 1, 999) or not whole_in(r.get("bonus"), 0, 10000) or not _number(r.get("drawn_at")) \
			or not r.get("status") in ["open", "accepted"]:
		return {}
	var out := {"id": int(r.id), "template": r.template, "item": r.item, "qty": int(r.qty), "bonus": int(r.bonus),
		"drawn_at": int(r.drawn_at), "status": r.status}
	# C-696: a combo order's kinds, 2–8 of {template, item, qty} (server isPart); malformed, the request is.
	if r.has("parts"):
		if not r.parts is Array or r.parts.size() < 2 or r.parts.size() > MAX_KINDS: return {}
		var parts := []
		for p in r.parts:
			if not p is Dictionary or not _is_id(p.get("template")) or not _is_request_item(p.get("item")) or not whole_in(p.get("qty"), 1, 999):
				return {}
			parts.append({"template": p.template, "item": p.item, "qty": int(p.qty)})
		out.parts = parts
	return out

## What a request asks for (server partsOf): a combo order's kinds, a plain request its one, as [{template, item, qty}].
static func parts_of(r: Dictionary) -> Array:
	if r.has("parts"): return r.parts
	return [{"template": r.template, "item": r.item, "qty": int(r.qty)}]

## A drop entry (C-154) with whole numbers, or {} when malformed (server farm.ts isDrop).
static func _drop(d: Variant) -> Dictionary:
	if not d is Dictionary or not d.get("item") is String or not _number(d.get("ready_at")): return {}
	if not whole_in(d.get("id"), 1, MAX_ID) or not whole_in(d.get("amount"), 1, 1 << 30): return {}
	for field in ["building", "animal", "spot"]:
		if not whole_in(d.get(field), 0, MAX_ID): return {}
	return {"id": int(d.id), "item": d.item, "amount": int(d.amount), "building": int(d.building), "animal": int(d.animal),
		"spot": int(d.spot), "ready_at": int(d.ready_at)}

## A building's livestock rule (C-154), {} for a type without one or unknown here.
static func livestock_of(rule_set: Dictionary, building: Dictionary) -> Dictionary:
	var rule = rule_set.get("buildings", {}).get(str(building.get("type", "")))
	return rule.get("livestock", {}) if rule is Dictionary else {}

## The drops on one building's ground, laid or not.
static func drops_in(state: Dictionary, building_id: int) -> Array:
	return state.get("drops", []).filter(func(d: Dictionary): return int(d.building) == building_id)

## Why putting `count` meals in the trough at `building` is refused now, or "" when it is not (C-154, the server's checks in
## its order): NOT_LIVESTOCK, NO_ANIMALS (an empty building, SEN-C-775), TROUGH_FULL (SEN-C-775: the building's drops, laid or
## not, would pass trough_cap), NO_FEED (fewer than `count` × the rule's `feed_amount`, C-181). Energy is checked apart (the key's price).
static func feed_refusal(rule_set: Dictionary, state: Dictionary, building: Dictionary, now: int, count := 1) -> String:
	var rule := livestock_of(rule_set, building)
	if rule.is_empty() or not building.get("animals") is Array: return "NOT_LIVESTOCK"
	# SEN-C-776 (R25), SEN-C-775 (R15): a house built before its animals opened is empty.
	if building.animals.is_empty(): return "NO_ANIMALS"
	# C-186#8: a full trough first (with or without the feed, nothing can be fed until some are picked up), then the feed;
	# the server's feed checks in the same order (server/src/parcels/farm.ts).
	if drops_in(state, int(building.id)).size() + count > trough_cap(rule, (building.animals as Array).size(), trough_hours(rule_set, state, rule)):
		return "TROUGH_FULL"
	if int(state.get("bag", {}).get(rule.feed, 0)) < int(rule.get("feed_amount", 1)) * count: return "NO_FEED"
	return ""

## SEN-C-775 (R16; server rules.ts troughCap): how many drops, laid or not, a building with `animals` holds: whole meals of
## `trough_hours` a head at the normal `produce_seconds`, at most `max_ground`; without a trough (older rules) `max_ground`.
## SEN-C-777 (R37): `hours` the trough holds when the auto feeder changes it (trough_hours), -1 the rule's.
static func trough_cap(rule: Dictionary, animals: int, hours := -1) -> int:
	if not rule.has("trough_hours"): return int(rule.max_ground)
	var held := hours if hours >= 0 else int(rule.trough_hours)
	return mini(int(rule.max_ground), animals * floori(float(held * 3600) / float(rule.produce_seconds)))

## SEN-C-777 (R37; server processing.ts troughHours): the hours a livestock `rule`'s trough holds on this farm: the auto feeder's
## once bought, else its `trough_hours` (-1 without one).
static func trough_hours(rule_set: Dictionary, state: Dictionary, rule: Dictionary) -> int:
	return Processing.trough_hours(rule_set, state, int(rule.get("trough_hours", -1)))

## SEN-C-775: how many meals at most the Feed key puts in now: room in the trough, whole portions in the bag and Energy
## (`energy` points, a meal costing `energy.costs.feed`); 0 when none (server farm.ts feed's checks).
static func feed_room(rule_set: Dictionary, state: Dictionary, building: Dictionary, energy: int) -> int:
	var rule := livestock_of(rule_set, building)
	if rule.is_empty() or not building.get("animals") is Array or building.animals.is_empty(): return 0
	var room := trough_cap(rule, (building.animals as Array).size(), trough_hours(rule_set, state, rule)) - drops_in(state, int(building.id)).size()
	var portions := int(state.get("bag", {}).get(rule.feed, 0)) / maxi(1, int(rule.get("feed_amount", 1)))
	var each := int(rule_set.energy.costs.get("feed", 0))
	var paid := energy / each if each > 0 else MAX_FEED_COUNT
	# SEN-C-830: the feed bucket's meals for each feed's Energy (Processing.feed_energy).
	var bucket: Dictionary = rule_set.get("processing", {}).get("feeding", {})
	if each > 0 and not bucket.is_empty() and int(state.get("bag", {}).get(bucket.item, 0)) > 0: paid *= int(bucket.portions)
	return clampi(mini(mini(room, portions), paid), 0, MAX_FEED_COUNT)

## SEN-C-775 (R15; server farm.ts animalsOpen): the farm at the herd's `open.level` and Ranching at `open.ranching` (no `open`: always).
static func animals_open(rule_set: Dictionary, state: Dictionary, rule: Dictionary) -> bool:
	if not rule.has("open"): return true
	return farm_level(state) >= int(rule.open.level) and Skills.level(rule_set, state, "ranching") >= int(rule.open.get("ranching", 1))

## SEN-C-775 (R16; server mealSeconds): how long a meal begun at `start` takes (s): the newbie's within `newbie.hours` of the
## first visit, else `produce_seconds`.
static func meal_seconds(rule: Dictionary, state: Dictionary, start: int) -> int:
	if rule.has("newbie") and state.get("welcomed_at") != null and start < int(state.welcomed_at) + int(rule.newbie.hours) * 3600000:
		return int(rule.newbie.produce_seconds)
	return int(rule.produce_seconds)

## SEN-C-775 (R16; server queueMeals): `n` meals into the trough, each to the animal free soonest (the lower index on a tie),
## begun at max(now, its last drop's time) and its drop written at once (ready a meal_seconds later). `mine` is the building's
## drops (grows). In place.
static func _queue_meals(next: Dictionary, building: Dictionary, rule: Dictionary, mine: Array, n: int, now: int) -> void:
	var busy := []
	for i in (building.animals as Array).size():
		var t := -1
		for d: Dictionary in mine:
			if int(d.animal) == i: t = maxi(t, int(d.ready_at))
		busy.append(t)
	for k in n:
		var animal := 0
		for i in range(1, busy.size()):
			if maxi(now, int(busy[i])) < maxi(now, int(busy[animal])): animal = i
		var start := maxi(now, int(busy[animal]))
		next.drop_seq = int(next.drop_seq) + 1
		var id := int(next.drop_seq)
		var drop := {"id": id, "item": rule.product, "amount": int(rule.amount) + house_extra(rule, building, id), "building": int(building.id), "animal": animal,
			"spot": _free_spot((rule.spots as Array).size(), mine, id), "ready_at": start + meal_seconds(rule, next, start) * 1000}
		next.drops.append(drop)
		mine.append(drop)
		busy[animal] = int(drop.ready_at)

## A free spot for a new drop: one no drop of this building lies on, chosen by the drop's id (server farm.ts freeSpot);
## SEN-C-775: all taken, one of them by the id (the drops share it).
static func _free_spot(spots: int, mine: Array, id: int) -> int:
	var used := {}
	for d: Dictionary in mine: used[int(d.spot)] = true
	var free := []
	for i in spots:
		if not used.has(i): free.append(i)
	return free[(id * 7) % free.size()] if not free.is_empty() else (id * 7) % spots

## SEN-C-775 (R14; server fertilizerBonus): what a fertilized cell harvests more: yield × bonus_percent %, the whole part outright,
## the share of one by the throw made when it was spread (`fertilizer_roll`, C-775#48), else by hash32 of the cell and planting time.
static func fertilizer_bonus(rule_set: Dictionary, cell: String, crop: Dictionary) -> int:
	var fz: Dictionary = rule_set.get("fertilizer", {})
	if fz.is_empty() or crop.get("fertilized") != true: return 0
	var total := int(rule_set.crops.get(crop.crop, {}).get("yield", 1)) * int(fz.bonus_percent)
	var roll := int(crop.fertilizer_roll) if crop.has("fertilizer_roll") else hash32("%s:%d" % [cell, int(crop.planted_at)]) % 100
	return total / 100 + (1 if roll < total % 100 else 0)

## C-775#48 (server fruitDayAfterPick): the player day a picked tree counts from: the picked ripenings on while it was not full
## (the part of a round kept), today once it hung full.
static func fruit_day_after_pick(rule_set: Dictionary, building: Dictionary, now: int) -> int:
	var f = rule_set.get("buildings", {}).get(str(building.get("type", "")), {}).get("fruit")
	var today := day_index(rule_set, now)
	if not f is Dictionary: return today
	var from := int(building.fruit_day) if building.has("fruit_day") else day_index(rule_set, int(building.get("built_at", 0)))
	var n := floori(float(today - from) / float(f.every_days))
	return today if n >= int(f.max_hang) else from + n * int(f.every_days)

## SEN-C-775: the player day's index (days since the 1970-01-01 player day; server energy.ts dayIndex).
static func day_index(rule_set: Dictionary, now: int) -> int:
	return floori(float(now + _day_shift(rule_set)) / float(DAY_MS))

## SEN-C-775 (R14; server fruitsHanging): how many ripenings a fruit tree holds now (0 to `max_hang`).
static func fruits_hanging(rule_set: Dictionary, building: Dictionary, now: int) -> int:
	var f = rule_set.get("buildings", {}).get(str(building.get("type", "")), {}).get("fruit")
	if not f is Dictionary: return 0
	var from := int(building.fruit_day) if building.has("fruit_day") else day_index(rule_set, int(building.get("built_at", 0)))
	return clampi(floori(float(day_index(rule_set, now) - from) / float(f.every_days)), 0, int(f.max_hang))

## SEN-C-775 (server fruitReadyAt): when the tree ripens next (server ms: that day's turn).
static func fruit_ready_at(rule_set: Dictionary, building: Dictionary) -> int:
	var f: Dictionary = rule_set.buildings[str(building.type)].fruit
	var from := int(building.fruit_day) if building.has("fruit_day") else day_index(rule_set, int(building.get("built_at", 0)))
	return (from + int(f.every_days)) * DAY_MS - _day_shift(rule_set)

## SEN-C-775: the fruit tree `item` is the sapling of (its building type), "" when none (server saplingTree).
static func sapling_tree(rule_set: Dictionary, item: String) -> String:
	for type: String in rule_set.get("buildings", {}):
		var b: Dictionary = rule_set.buildings[type]
		if b.has("sapling") and b.blueprint == item: return type
	return ""

## SEN-C-775 (R14; server saplingPrice): the next sapling of `tree`: its first price × growth to the power of the trees of
## that kind standing and their saplings in the bag, rounded.
static func sapling_price(rule_set: Dictionary, state: Dictionary, tree: String) -> int:
	var b: Dictionary = rule_set.buildings[tree]
	var owned := int(state.get("bag", {}).get(b.blueprint, 0))
	for x in buildings_of(state): if x is Dictionary and str(x.get("type", "")) == tree: owned += 1
	return roundi(float(b.sapling.coins) * pow(float(b.sapling.growth), owned))

## SEN-C-775 (R14; server seedSkill): the Farming level Jasmine sells `item` from, the crop it is the seed of; 1 when none.
static func seed_skill(rule_set: Dictionary, item: String) -> int:
	var level := 1
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty(): return 1
	for id: String in rule_set.get("crops", {}):
		if rule_set.crops[id].get("seed") == item: level = maxi(level, int(k.farming.get(id, 1)))
	return level

## Sown but not watered yet (C-151; server farm.ts isDry): `watered_at` is there and null.
static func is_dry(crop: Dictionary) -> bool:
	return crop.has("watered_at") and crop.watered_at == null

## The state's buildings of the watering's well type (C-151).
static func wells(rule_set: Dictionary, state: Dictionary) -> Array:
	return buildings_of(state).filter(func(b): return b is Dictionary and b.get("type") == rule_set.watering.well)

## A house-shaped entry (C-31 `house`, or a building without id and type) with whole numbers, or {}.
static func _house(raw: Variant) -> Dictionary:
	if not raw is Dictionary: return {}
	for field in ["x", "y", "width", "depth", "rotation"]:
		if not whole_in(raw.get(field), 0, MAX_COORD): return {}
	if int(raw.rotation) > 3: return {}
	return {"model": str(raw.get("model", "")), "x": int(raw.x), "y": int(raw.y),
		"width": int(raw.width), "depth": int(raw.depth), "rotation": int(raw.rotation),
		"built_at": int(raw.get("built_at", 0)) if _number(raw.get("built_at")) else 0}

## The first cottage of `buildings` without id and type: the old save's `house`, or null.
static func home_of(buildings: Array) -> Variant:
	for b: Dictionary in buildings:
		if b.type != HOME_BUILDING: continue
		var house := {}
		for field: String in HOUSE_FIELDS: house[field] = b[field]
		return house
	return null

## The state's cottage: the first of its buildings of type HOME_BUILDING (an old house-only save read as cottage 1),
## or {} (C-148 Rest, the door and the Energy card's `Show home`).
static func home_building(state: Dictionary) -> Dictionary:
	for b in buildings_of(state):
		if b is Dictionary and b.get("type") == HOME_BUILDING: return b
	return {}

## A cottage is among the state's buildings (C-148 Rest; server farm.ts `rest`).
static func has_home(state: Dictionary) -> bool:
	return not home_building(state).is_empty()

## The buildings of a state, an older one (only `house`) read as normalize does.
static func buildings_of(state: Dictionary) -> Array:
	if state.get("buildings") is Array: return state.buildings
	var house = state.get("house")
	if not house is Dictionary: return []
	var home: Dictionary = house.duplicate()
	home.id = 1
	home.type = HOME_BUILDING
	return [home]

# ------------------------------------------------------------------ Energy (C-148, server energy.ts)

## Farm level (C-152); Lv1 for a save without one.
static func farm_level(state: Dictionary) -> int:
	return int(state.level) if whole_in(state.get("level"), 1, 1 << 30) else 1

## The rules' entry for the level after `level` ({level, coins, items, gift?, buildings?}), or {} at the top.
static func next_level(rule_set: Dictionary, level: int) -> Dictionary:
	for l: Dictionary in rule_set.get("farm_levels", []):
		if int(l.level) == level + 1: return l
	return {}

## SEN-C-777 (R20; server rules.ts pailUses): how many cells a full pail waters: the most of the big watering can's and (SEN-C-830)
## the sprinkler's `uses` in the bag, else `pail_uses`.
static func pail_uses(rule_set: Dictionary, bag: Dictionary) -> int:
	var uses := int(rule_set.watering.pail_uses)
	for can: Dictionary in [rule_set.watering.get("big", {}), rule_set.watering.get("sprinkler", {})]:
		if not can.is_empty() and int(bag.get(can.item, 0)) > 0: uses = maxi(uses, int(can.uses))
	return uses

## SEN-C-830 (R20; server rules.ts hasPump): the water pump in the bag: watering uses none of the pail's water.
static func has_pump(rule_set: Dictionary, bag: Dictionary) -> bool:
	var pump: Dictionary = rule_set.watering.get("pump", {})
	return not pump.is_empty() and int(bag.get(pump.item, 0)) > 0

## SEN-C-754 (server farm.ts levelItemIds): the bag items a farm level's `item` is taken from, in order: the item itself,
## or for FISH_ANY every fish of the fishing rules, cheapest at Jasmine's first, then in the fishing table's order.
static func level_item_ids(rule_set: Dictionary, item: String) -> Array:
	# SEN-C-777: a dish asked for (dish_<recipe>, Lv6's Lettuce Salad) in any quality, the Normal ones first.
	var dish := Kitchen.parse_dish(item)
	if not dish.is_empty() and int(dish.quality) == 0 and rule_set.get("kitchen", {}).get("recipes", {}).has(dish.recipe):
		return [item, item + "@good", item + "@perfect"]
	if item != FISH_ANY: return [item]
	var prices: Dictionary = rule_set.get("economy", {}).get("sell_prices", {})
	var fish: Array = rule_set.get("fishing", {}).get("fish", {}).keys()
	var order: Array = []
	for i in fish.size(): order.append([fish[i], i])
	order.sort_custom(func(a, b):
		var pa := int(prices.get(a[0], 1 << 52))
		var pb := int(prices.get(b[0], 1 << 52))
		return pa < pb or (pa == pb and int(a[1]) < int(b[1])))
	return order.map(func(x): return x[0])

## How many of `type` may stand on the parcel `state` at farm level `level`: building_max, but no cottage on a bought
## parcel (SEN-C-779: home is the first parcel; server farm.ts place_building). SEN-C-872: the book and _place both read it.
static func building_cap(rule_set: Dictionary, state: Dictionary, type: String, level: int) -> int:
	if type == HOME_BUILDING and bought(state): return 0
	return building_max(rule_set, type, level)

## SEN-C-754: how many of a farm level's `item` the bag holds (FISH_ANY: all the fish together).
static func level_item_have(rule_set: Dictionary, bag: Dictionary, item: String) -> int:
	var n := 0
	for id: String in level_item_ids(rule_set, item): n += int(bag.get(id, 0))
	return n

## How many of a building type may stand at `level`: its `buildings.<type>.max`, or the last level up to `level` that
## names it (server rules.ts buildingMax: wells 1, 2 from Lv3, 3 from Lv5).
static func building_max(rule_set: Dictionary, type: String, level: int) -> int:
	var most := int(rule_set.buildings[type].max)
	for l: Dictionary in rule_set.get("farm_levels", []):
		if int(l.level) <= level and l.get("buildings", {}).has(type): most = int(l.buildings[type])
	return most

static func max_energy(rule_set: Dictionary, state: Dictionary) -> int:
	return int(rule_set.energy.max_base) + int(rule_set.energy.per_level) * (farm_level(state) - 1)

## Newcomer: the first `blessing.days` × 24 h after the first entry into one's own parcel.
static func blessed(rule_set: Dictionary, state: Dictionary, now: int) -> bool:
	return state.get("welcomed_at") != null and now - int(state.welcomed_at) < int(rule_set.energy.blessing.days) * DAY_MS

## Milliseconds per +1: 4:00, or 2:40 for a newcomer (×1.5).
static func regen_ms(rule_set: Dictionary, state: Dictionary, now: int) -> int:
	var e: Dictionary = rule_set.energy
	return roundi(float(e.regen_ms) / float(e.blessing.regen_mult)) if blessed(rule_set, state, now) else int(e.regen_ms)

## Newcomer time left (ms); 0 when not a newcomer.
static func blessing_left(rule_set: Dictionary, state: Dictionary, now: int) -> int:
	return int(state.welcomed_at) + int(rule_set.energy.blessing.days) * DAY_MS - now if blessed(rule_set, state, now) else 0

## The save's Energy, or full and never rested when it has none. A copy.
static func energy_of(rule_set: Dictionary, state: Dictionary, now: int) -> Dictionary:
	var e = state.get("energy")
	if e is Dictionary: return e.duplicate()
	return {"value": max_energy(rule_set, state), "at": now, "rested_on": null}

## Brings `state.energy` up to `now` (written in place): +1 per period up to the pool; while full the timer is held at now.
static func settle_energy(rule_set: Dictionary, state: Dictionary, now: int) -> Dictionary:
	var e := energy_of(rule_set, state, now)
	state.energy = e
	var top := max_energy(rule_set, state)
	var period := regen_ms(rule_set, state, now)
	if int(e.value) >= top:
		e.at = now
		return e
	var steps := floori(float(now - int(e.at)) / period)
	if steps <= 0: return e
	e.value = mini(top, int(e.value) + steps)
	e.at = now if int(e.value) >= top else int(e.at) + steps * period
	return e

## Milliseconds to the next +1, or null when full.
static func next_tick_in(rule_set: Dictionary, state: Dictionary, now: int) -> Variant:
	var e := energy_of(rule_set, state, now)
	if int(e.value) >= max_energy(rule_set, state): return null
	return maxi(0, int(e.at) + regen_ms(rule_set, state, now) - now)

## Energy a command costs: a sown crop's own price, an outer object's kind's (C-236), a yard obstacle's role's (C-290),
## `energy.costs` for clearing without a role, tilling and other gathering, else 0.
## `bag` is the bag before the command (SEN-C-830: the feed bucket's).
static func energy_cost(rule_set: Dictionary, command: Dictionary, bag: Dictionary = {}) -> int:
	if command.get("type") == "sow":
		var crop = rule_set.crops.get(command.get("crop", ""))
		return int(crop.energy) if crop is Dictionary else 0
	if command.get("type") == "clear_obstacle":
		var drop := clear_drop(rule_set, command.get("role"))
		if not drop.is_empty(): return int(drop.energy)
	# C-307: a refreshed thing by its clearing role (a sapling, small tree or twig as a bush 2, a big tree as a tree 3).
	if command.get("type") == "clear_wild":
		var kind = rule_set.get("regrow", {}).get("kinds", {}).get(command.get("kind"))
		var drop := clear_drop(rule_set, kind.clear) if kind is Dictionary else {}
		return int(drop.energy) if not drop.is_empty() else int(rule_set.energy.costs.get("clear_obstacle", 0))
	# C-236: an outer object costs its kind's own price (a tree 3, a rock or a flower 2), once, as the server's energyCost.
	if command.get("type") == "gather":
		var own := Gather.energy_of(Gather.rules(), command.get("object"))
		if own >= 0: return own
	# SEN-C-775 (R16): a meal each; SEN-C-830: with the feed bucket, Processing.feed_energy.
	if command.get("type") == "feed": return Processing.feed_energy(rule_set, int(command.get("count", 1)), bag)
	return int(rule_set.energy.costs.get(command.get("type", ""), 0))

## SEN-C-780 (server farm.ts sow): the Farming level sowing `crop` takes — its graph level when its seed is a rare material (the
## golden pumpkin's gold seed, 11), else 0 (C-231: a seed in the bag sows at any level; the level only gates buying it).
static func sow_need(rule_set: Dictionary, crop: String) -> int:
	var rule = rule_set.get("crops", {}).get(crop)
	if not rule is Dictionary or not Rare.is_rare(rule_set, str(rule.seed)): return 0
	return int(rule_set.get("skills", {}).get("farming", {}).get(crop, 0))

## C-290: what clearing a yard obstacle of `role` gives ({item, amount, energy, max_objects}), {} when the role is not
## given or has no drop (the server's clearDropOf).
static func clear_drop(rule_set: Dictionary, role: Variant) -> Dictionary:
	if not role is String: return {}
	var drop = rule_set.get("economy", {}).get("clear_drops", {}).get(role)
	return drop if drop is Dictionary else {}

## Spends `amount` (already checked); a full pool starts its timer now.
static func _spend(rule_set: Dictionary, state: Dictionary, now: int, amount: int) -> void:
	var e := settle_energy(rule_set, state, now)
	if int(e.value) >= max_energy(rule_set, state): e.at = now
	e.value = int(e.value) - amount

## The player day, YYYY-MM-DD: local time (`day.utc_offset_hours`) put back by `day.rollover_hour`.
static func day_key(rule_set: Dictionary, now: int) -> String:
	return Time.get_date_string_from_unix_time(floori(float(now + _day_shift(rule_set)) / 1000.0))

## When the current player day ends (server ms).
static func next_rollover(rule_set: Dictionary, now: int) -> int:
	return Time.get_unix_time_from_datetime_string(day_key(rule_set, now) + "T00:00:00") * 1000 + DAY_MS - _day_shift(rule_set)

static func _day_shift(rule_set: Dictionary) -> int:
	var d: Dictionary = rule_set.energy.day
	return (int(d.utc_offset_hours) - int(d.rollover_hour)) * 3600000

## An id as the server's rules and saves take them: 1–64 of a–z, 0–9, _ and -.
static func _is_id(value: Variant) -> bool:
	return value is String and RegEx.create_from_string("^[a-z0-9_-]{1,64}$").search(value) != null

static func _is_day(value: Variant) -> bool:
	return value is String and RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2}$").search(value) != null

# ------------------------------------------------------------------ Request board (C-191, server requests.ts)

## 32-bit FNV-1a with murmur3's finish, as the server's hash32 (ASCII keys: a byte is a JS char code). Ints stay in
## [0, 2^32); _mul32 keeps every product inside 64 bits.
static func hash32(key: String) -> int:
	var h := 0x811c9dc5
	for c in key.to_ascii_buffer(): h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF
	h ^= h >> 16
	h = _mul32(h, 0x85ebca6b)
	h ^= h >> 13
	h = _mul32(h, 0xc2b2ae35)
	h ^= h >> 16
	return h

## a × b mod 2^32 (JS Math.imul's bits) for a, b in [0, 2^32).
static func _mul32(a: int, b: int) -> int:
	return (a * (b & 0xFFFF) + (((a * (b >> 16)) & 0xFFFF) << 16)) & 0xFFFFFFFF

## The tier for a farm level: the last whose level it has reached, of `template`'s own tiers when it has them, else of
## its item's `item_tiers` (C-197), else of the shared ones.
static func tier_for(rule_set: Dictionary, level: int, template := "") -> Dictionary:
	var q: Dictionary = rule_set.requests
	var own: Dictionary = q.templates.get(template, {})
	var tiers: Array = own.get("tiers", q.get("item_tiers", {}).get(own.get("item", ""), q.tiers))
	var tier: Dictionary = tiers[0]
	for t: Dictionary in tiers:
		if level >= int(t.level): tier = t
	return tier

## One item's floor price on the board: Jasmine's price (C-237: a dish its quality's) × `floor_percent`%, rounded down
## (C-197: 100%, her price).
static func floor_price(rule_set: Dictionary, item: String) -> int:
	return maxi(0, Kitchen.sell_price(rule_set, item)) * int(rule_set.requests.floor_percent) / 100

## A request's item (server requests.ts ITEM_RE): an item id, or `@group` / `@dish_tier_<tier>` (C-237).
static func _is_request_item(value: Variant) -> bool:
	return value is String and RegEx.create_from_string("^@?[a-z0-9_-]{1,64}$").search(value) != null

## The item a template's requests ask for (server templateItem): its item, else `@group`, else `@dish_tier_<tier>`. A goods
## template's (SEN-C-831) is picked as it is drawn (_drawn_item).
static func template_item(t: Dictionary) -> String:
	if t.has("item"): return str(t.item)
	if t.has("group"): return "@" + str(t.group)
	return DISH_TIER_PREFIX + str(int(t.get("dish_tier", 0)))

## The item a drawn request of template `t` records (server drawnItem): a goods template (SEN-C-831) one of the goods the farm can
## make now by hash32(`key`), any other its template_item.
static func _drawn_item(rule_set: Dictionary, state: Dictionary, t: Dictionary, key: String) -> String:
	if not t.get("goods", false): return template_item(t)
	var goods := Processing.makeable_goods(rule_set, state)
	return str(goods[hash32(key) % goods.size()])

## What may be handed in for a request's item, in the hand-in order (server membersOf): an item itself; `@group` the
## kitchen group's (in its order); `@dish_tier_<tier>` each recipe of that tier (in the rules' order) Normal, Good, Perfect.
static func members_of(rule_set: Dictionary, item: String) -> Array:
	if item.begins_with(DISH_TIER_PREFIX):
		var tier := int(item.substr(DISH_TIER_PREFIX.length()))
		var out := []
		var recipes: Dictionary = rule_set.get("kitchen", {}).get("recipes", {})
		for id: String in recipes:
			if int(recipes[id].tier) == tier:
				for q in 3: out.append(Kitchen.dish_id(id, q))
		return out
	if item.begins_with("@"): return (rule_set.get("kitchen", {}).get("groups", {}).get(item.substr(1), []) as Array).duplicate()
	return [item]

## How many the bag holds for a request's item (server haveFor).
static func have_for(rule_set: Dictionary, bag: Dictionary, item: String) -> int:
	var n := 0
	for x: String in members_of(rule_set, item): n += int(bag.get(x, 0))
	return n

## The [item, count] pairs handing in `qty` takes (server pickFor): lowest quality first (not a dish: Normal), then
## cheapest, then in members_of's order; [] when the bag is short.
static func pick_for(rule_set: Dictionary, bag: Dictionary, item: String, qty: int) -> Array:
	var members := members_of(rule_set, item).filter(func(x): return int(bag.get(x, 0)) > 0)
	var order := {}
	for i in members.size(): order[members[i]] = i
	var quality := func(x: String) -> int: return int(Kitchen.parse_dish(x).get("quality", 0))
	members.sort_custom(func(a, b) -> bool:
		if quality.call(a) != quality.call(b): return quality.call(a) < quality.call(b)
		if floor_price(rule_set, a) != floor_price(rule_set, b): return floor_price(rule_set, a) < floor_price(rule_set, b)
		return int(order[a]) < int(order[b]))
	var out := []
	var left := qty
	for x: String in members:
		if left == 0: break
		var n := mini(left, int(bag[x]))
		out.append([x, n])
		left -= n
	return out if left == 0 else []

## C-237 (server habitMet): at `at` the farm has landed (cooked) at least `min` in all (the save's `fishing.caught`
## summed, `kitchen.cooked`) and the last (`fishing.landed_at`, `kitchen.cooked_at`) less than `recent_seconds` before
## `at` (or after it: a slot's draw time may be earlier).
static func habit_met(state: Dictionary, h: Dictionary, at: int) -> bool:
	var total := 0
	var last = null
	if str(h.of) == "fishing":
		var fs = state.get("fishing")
		if fs is Dictionary:
			for id in fs.get("caught", {}): total += int(fs.caught[id])
			last = fs.get("landed_at")
	else:
		var k: Dictionary = Kitchen.kitchen(state)
		total = int(k.get("cooked", 0))
		last = k.get("cooked_at")
	return total >= int(h.min) and last != null and at - int(last) < int(h.recent_seconds) * 1000

## The templates that can be drawn at `at`, in the rules' order: those naming no building or one the farm has, and no
## habit or one the farm keeps (C-237); a goods template (SEN-C-831) once the farm can make at least one good.
static func eligible_templates(rule_set: Dictionary, state: Dictionary, at: int) -> Array:
	var out := []
	var goods = null
	for id: String in rule_set.requests.templates:
		var t: Dictionary = rule_set.requests.templates[id]
		var b = t.get("building")
		if b != null and not buildings_of(state).any(func(x): return x is Dictionary and x.get("type") == b) \
				and not (state.get("other_buildings", []) as Array).has(b): continue
		if t.has("habit") and not habit_met(state, t.habit, at): continue
		if t.get("goods", false):
			if goods == null: goods = not Processing.makeable_goods(rule_set, state).is_empty()
			if not goods: continue
		out.append(id)
	return out

## Done and bonus paid in the current player day: {done, bonus}.
static func board_today(rule_set: Dictionary, state: Dictionary, now: int) -> Dictionary:
	var b: Dictionary = state.get("board", empty_board())
	if b.get("day") == day_key(rule_set, now): return {"done": int(b.done_today), "bonus": int(b.bonus_today)}
	return {"done": 0, "bonus": 0}

## Draws slot `slot`'s request at `at` (server requests.ts draw): the open templates less those on the other slots (and
## an expired one still in this slot), unless that leaves none; count and bonus by the farm level now; a goods template's item
## by hash32(…:g) (SEN-C-831). null: none open.
static func _draw(rule_set: Dictionary, state: Dictionary, slot: int, at: int) -> Variant:
	var q: Dictionary = rule_set.requests
	var b: Dictionary = state.board
	var open := eligible_templates(rule_set, state, at)
	if open.is_empty(): return null
	# The templates the slots ask for (this one's expiring request too); every kind of a combo order (C-696).
	var taken := {}
	for sl: Dictionary in b.slots:
		if sl.req != null:
			for p: Dictionary in parts_of(sl.req): taken[p.template] = true
	var seed := "%d:%d:%d:%d" % [int(state.welcomed_at), slot, at, int(b.seq) + 1]
	var combo = _draw_combo(rule_set, state, slot, at, open, taken, seed)
	if combo != null: return combo
	var pool := open.filter(func(id): return not taken.has(id))
	if pool.is_empty(): pool = open
	var template: String = pool[hash32(seed + ":t") % pool.size()]
	var tier := tier_for(rule_set, farm_level(state), template)
	var qty := int(tier.qty[0]) + hash32(seed + ":q") % (int(tier.qty[1]) - int(tier.qty[0]) + 1)
	b.seq = int(b.seq) + 1
	return {"id": int(b.seq), "template": template, "item": _drawn_item(rule_set, state, q.templates[template], seed + ":g"), "qty": qty,
		"bonus": int(tier.bonus),
		"drawn_at": at, "status": "open"}

## C-696 (server requests.ts drawCombo): the combo order slot `slot` draws at `at`, or null (a plain request then). From
## `combo.min_level`, with `min_kinds` templates open, no combo on another slot and fewer than `daily_max` drawn in `at`'s
## player day, when hash32(…:c) % 100 < `chance_percent`: k kinds (hash32(…:k), min_kinds to min(open, max_kinds)), the
## templates ranked by hash32(…:p:<template>) (ties in the rules' order), those no other slot asks for first, the first k
## listed in the rules' order; each count from `combo.qty`, else the template's tier now (hash32(…:q:<template>)); a goods kind's
## item by hash32(…:g:<template>) (SEN-C-831).
static func _draw_combo(rule_set: Dictionary, state: Dictionary, slot: int, at: int, open: Array, taken: Dictionary, seed: String) -> Variant:
	var q: Dictionary = rule_set.requests
	var c: Dictionary = q.get("combo", {})
	var b: Dictionary = state.board
	if c.is_empty() or farm_level(state) < int(c.min_level): return null
	var most := mini(open.size(), int(c.max_kinds))
	if most < int(c.min_kinds): return null
	for i in b.slots.size():
		if i != slot and b.slots[i].req != null and b.slots[i].req.has("parts"): return null
	var day := day_key(rule_set, at)
	var drawn := int(b.get("combo_today", 0)) if b.get("combo_day") == day else 0
	if drawn >= int(c.daily_max) or hash32(seed + ":c") % 100 >= int(c.chance_percent): return null
	var k := int(c.min_kinds) + hash32(seed + ":k") % (most - int(c.min_kinds) + 1)
	var rank := {}
	for id: String in open: rank[id] = hash32(seed + ":p:" + id)
	var by_rank := func(x: String, y: String) -> bool:
		if int(rank[x]) != int(rank[y]): return int(rank[x]) < int(rank[y])
		return open.find(x) < open.find(y)
	var fresh := open.filter(func(id): return not taken.has(id))
	var held := open.filter(func(id): return taken.has(id))
	fresh.sort_custom(by_rank)
	held.sort_custom(by_rank)
	var chosen := {}
	for id in (fresh + held).slice(0, k): chosen[id] = true
	var parts := []
	var total := 0
	for id: String in open:
		if not chosen.has(id): continue
		var r: Array = c.qty.get(id, tier_for(rule_set, farm_level(state), id).qty)
		var n := int(r[0]) + hash32(seed + ":q:" + id) % (int(r[1]) - int(r[0]) + 1)
		parts.append({"template": id, "item": _drawn_item(rule_set, state, q.templates[id], seed + ":g:" + id), "qty": n})
		total += n
	b.seq = int(b.seq) + 1
	b.combo_day = day
	b.combo_today = drawn + 1
	return {"id": int(b.seq), "template": c.template, "item": COMBO_ITEM, "qty": total, "parts": parts, "bonus": int(c.bonus),
		"drawn_at": at, "status": "open"}

## Brings `state.board` up to `now` in place (server requests.ts settleBoard): slots added from the first entry, a due
## empty slot drawn at its refill time, an open request `expire_seconds` old swapped at the latest period it expired.
## A farm not entered yet, or rules without `requests`, has no board to settle.
static func settle_board(rule_set: Dictionary, state: Dictionary, now: int) -> void:
	var q: Dictionary = rule_set.get("requests", {})
	if q.is_empty() or state.get("welcomed_at") == null: return
	if not state.get("board") is Dictionary: state.board = empty_board()
	var b: Dictionary = state.board
	while b.slots.size() < int(q.slots): b.slots.append({"req": null, "refill_at": int(state.welcomed_at)})
	var expire := int(q.expire_seconds) * 1000
	for i in int(q.slots):
		var sl: Dictionary = b.slots[i]
		if sl.req == null and now >= int(sl.refill_at):
			var drawn = _draw(rule_set, state, i, int(sl.refill_at))
			sl.req = drawn
		if sl.req != null and sl.req.status == "open" and now >= int(sl.req.drawn_at) + expire:
			var at := int(sl.req.drawn_at) + (now - int(sl.req.drawn_at)) / expire * expire
			var swapped = _draw(rule_set, state, i, at)
			sl.req = swapped
			sl.refill_at = at
	var kept := []
	for i in b.slots.size():
		if i < int(q.slots) or b.slots[i].req != null: kept.append(b.slots[i])
	b.slots = kept
	_settle_daily_order(rule_set, state, now)

## SEN-C-844 (server settleDailyOrder): the board's daily order brought to `now` in place: the day before's (undelivered) gone at the
## rollover; the day's drawn once the farm qualifies, dated the day's start, id DAILY_ORDER_ID_BASE + the day's index.
static func _settle_daily_order(rule_set: Dictionary, state: Dictionary, now: int) -> void:
	var w: Dictionary = rule_set.requests.get("daily_order", {})
	var b: Dictionary = state.board
	if w.is_empty():
		b.erase("daily_order")
		return
	var day := day_key(rule_set, now)
	if b.has("daily_order") and b.daily_order.day != day: b.erase("daily_order")
	if b.has("daily_order") or farm_level(state) < int(w.min_level): return
	var r = _draw_daily_order(rule_set, state, day, next_rollover(rule_set, now) - DAY_MS, DAILY_ORDER_ID_BASE + day_index(rule_set, now))
	if r != null: b.daily_order = {"day": day, "req": r}

## SEN-C-844 (server goodsBuildings): how many kinds of processing building can make something now.
static func goods_buildings(rule_set: Dictionary, state: Dictionary) -> int:
	var kinds := {}
	for id: String in Processing.makeable_goods(rule_set, state): kinds[str(rule_set.processing.recipes[id].building)] = true
	return kinds.size()

## SEN-C-844 (server drawDailyOrder): `pool`'s first n (n = low + hash32(…:<tag>) % span, at most the pool), ranked by hash32(…:<tag>:<id>)
## (ties in the pool's order), as a set.
static func _order_pick(pool: Array, span: Array, seed: String, tag: String) -> Dictionary:
	var n := mini(pool.size(), int(span[0]) + hash32(seed + ":" + tag) % (int(span[1]) - int(span[0]) + 1))
	var rank := {}
	for id: String in pool: rank[id] = hash32(seed + ":" + tag + ":" + id)
	var order := pool.duplicate()
	order.sort_custom(func(x: String, y: String) -> bool:
		if int(rank[x]) != int(rank[y]): return int(rank[x]) < int(rank[y])
		return pool.find(x) < pool.find(y))
	var out := {}
	for id in order.slice(0, n): out[id] = true
	return out

## SEN-C-844 (server drawDailyOrder): the order of `day` (starting at `start`): by the sizes' last tier the farm's kinds of building
## reach, goods (in the recipes' order) then raw kinds (in `raw_qty`'s); a combo-shaped order from 2 kinds, id `order_id`; null when none can
## be made. `seq` is not touched.
static func _draw_daily_order(rule_set: Dictionary, state: Dictionary, day: String, start: int, order_id: int) -> Variant:
	var q: Dictionary = rule_set.requests
	var w: Dictionary = q.daily_order
	var goods := Processing.makeable_goods(rule_set, state)
	var kinds := goods_buildings(rule_set, state)
	if kinds == 0: return null
	var size: Dictionary = w.sizes[0]
	for z: Dictionary in w.sizes:
		if kinds >= int(z.buildings): size = z
	var seed := "%d:o:%s" % [int(state.welcomed_at), day]
	var qty_of := func(r: Array, id: String) -> int: return int(r[0]) + hash32(seed + ":q:" + id) % (int(r[1]) - int(r[0]) + 1)
	var chosen_goods := _order_pick(goods, size.goods, seed, "g")
	var open := eligible_templates(rule_set, state, start)
	var raws := (w.raw_qty.keys() as Array).filter(func(id): return open.has(id))
	var chosen_raw := _order_pick(raws, size.raw, seed, "r")
	var parts := []
	for id: String in goods:
		if chosen_goods.has(id): parts.append({"template": w.template, "item": id, "qty": qty_of.call(size.goods_qty, id)})
	for id: String in raws:
		if chosen_raw.has(id): parts.append({"template": id, "item": str(q.templates[id].item), "qty": qty_of.call(w.raw_qty[id], id)})
	if parts.is_empty(): return null
	var total := 0
	for p: Dictionary in parts: total += int(p.qty)
	var r := {"id": order_id, "template": w.template, "item": str(parts[0].item), "qty": total, "bonus": int(w.bonus), "drawn_at": start,
		"status": "open"}
	if parts.size() >= 2:
		r.item = COMBO_ITEM
		r.parts = parts
	return r

## The farm as the server reads it out (routes farmView): a copy with the board settled to `now` and a building from
## before its type's cutouts taken down (C-209).
## C-307: with `parcel_id`, the refresh and empty tilled soil settled to `now` too (claim time unknown here).
static func view(rule_set: Dictionary, state: Dictionary, now: int, parcel_id := "") -> Dictionary:
	var out := state.duplicate(true)
	if not out.has("board"): out.board = empty_board()
	if not out.has("requests_done"): out.requests_done = 0
	retire_draft_buildings(rule_set, out)
	settle_board(rule_set, out, now)
	if not parcel_id.is_empty(): settle_regrow(rule_set, out, now, parcel_id)
	# C-241: the line in the water without its tier and seed until the bite, as the server's farmView.
	if out.has("fishing"): out.fishing = Fishing.cast_view(out.fishing, now)
	return out

## The slot holding request `id` on the state's board, or {}.
static func request_slot(state: Dictionary, id: int) -> Dictionary:
	for sl: Dictionary in state.get("board", {}).get("slots", []):
		if sl.req != null and int(sl.req.id) == id: return sl
	return {}

## SEN-C-844: the board's daily order {day, req} when `id` is its order, else {}.
static func daily_order_holding(state: Dictionary, id: int) -> Dictionary:
	var o = state.get("board", {}).get("daily_order")
	if o is Dictionary and o.get("req") != null and int(o.req.id) == id: return o
	return {}

## Request `id` on the state's board, in a slot or the daily order (SEN-C-844), or {}.
static func find_request(state: Dictionary, id: int) -> Dictionary:
	var sl := request_slot(state, id)
	if not sl.is_empty(): return sl.req
	var o := daily_order_holding(state, id)
	return {} if o.is_empty() else o.req

## Whether request `id` is the board's daily order (SEN-C-844).
static func is_daily_order(state: Dictionary, id: int) -> bool:
	return not daily_order_holding(state, id).is_empty()

## accept / deliver / drop on `next` (server requests.ts requestCommand), changed only on success: {code, detail}.
static func _request_command(rule_set: Dictionary, next: Dictionary, command: Dictionary, now: int) -> Dictionary:
	var q: Dictionary = rule_set.get("requests", {})
	var id := int(command.request)
	var sl := request_slot(next, id) if not q.is_empty() else {}
	# SEN-C-844: the daily order is not in a slot.
	var od := daily_order_holding(next, id) if sl.is_empty() and not q.is_empty() else {}
	if sl.is_empty() and od.is_empty(): return {"code": "NO_REQUEST", "detail": {"request": id}}
	var is_order := sl.is_empty()
	var r: Dictionary = od.req if is_order else sl.req
	match str(command.type):
		"accept_request":
			if r.status == "accepted": return {"code": "ALREADY_ACCEPTED", "detail": {"request": int(r.id)}}
			r.status = "accepted"
		"drop_request":
			if is_order: return {"code": "CANNOT_DROP", "detail": {"request": int(r.id)}}
			sl.req = null
			sl.refill_at = now + int(q.drop_refill_seconds) * 1000
		"deliver_request":
			var done := board_today(rule_set, next, now)
			if not is_order and int(done.done) >= int(q.daily_max):
				return {"code": "DAILY_LIMIT", "detail": {"max": int(q.daily_max), "resets_at": next_rollover(rule_set, now)}}
			# C-696: every kind at once (a combo order is delivered whole); the first kind short is refused.
			var left: Dictionary = next.bag.duplicate()
			var take := []
			for p: Dictionary in parts_of(r):
				var t := pick_for(rule_set, left, str(p.item), int(p.qty))
				if t.is_empty():
					return {"code": "NOT_ENOUGH", "detail": {"item": p.item, "have": have_for(rule_set, left, str(p.item)), "need": int(p.qty)}}
				for pair: Array in t: left[pair[0]] = int(left[pair[0]]) - int(pair[1])
				take.append_array(t)
			# The daily order's bonus is outside the day's cap (SEN-C-844).
			var bonus := int(r.bonus) if is_order else maxi(0, mini(int(r.bonus), int(q.daily_bonus_max) - int(done.bonus)))
			var coins := bonus
			for pair: Array in take: coins += floor_price(rule_set, pair[0]) * int(pair[1])
			if int(next.coins) + coins > MAX_COINS: return {"code": "COINS_CAP", "detail": {"coins": int(next.coins), "max": MAX_COINS}}
			for pair: Array in take: _take(next.bag, pair[0], int(pair[1]))
			next.coins = int(next.coins) + coins
			if is_order:
				od.req = null
				return {"code": "", "detail": {}}
			next.board.day = day_key(rule_set, now)
			next.board.done_today = int(done.done) + 1
			next.board.bonus_today = int(done.bonus) + bonus
			next.requests_done = int(next.requests_done) + 1
			sl.req = null
			sl.refill_at = now + int(q.done_refill_seconds) * 1000
	return {"code": "", "detail": {}}

# ------------------------------------------------------------------ Seed aid (C-197, server seed_aid.ts)

## Whether Jasmine's seed aid can be given now: {code: "", detail: {}} when it can, else the server's refusal in its
## order — no aid in the rules, given this player day already, coins enough for one seed, a crop seed in the bag, a crop
## in the bag or in the ground.
static func seed_aid_refusal(rule_set: Dictionary, state: Dictionary, now: int) -> Dictionary:
	var aid: Dictionary = rule_set.get("seed_aid", {})
	if aid.is_empty(): return {"code": "NO_SEED_AID", "detail": {}}
	if state.get("seed_aid_day") == day_key(rule_set, now):
		return {"code": "SEED_AID_TODAY", "detail": {"resets_at": next_rollover(rule_set, now)}}
	var price := int(rule_set.economy.buy_prices[aid.item])
	var coins := int(state.get("coins", 0))
	if coins >= price: return {"code": "CONDITION_NOT_MET", "detail": {"reason": "coins", "coins": coins, "price": price}}
	var seeds := {}
	for id: String in rule_set.crops: seeds[rule_set.crops[id].seed] = true
	var bag: Dictionary = state.get("bag", {})
	for id: String in bag:
		if seeds.has(id) and int(bag[id]) > 0: return {"code": "CONDITION_NOT_MET", "detail": {"reason": "seeds", "item": id}}
	for id: String in bag:
		if rule_set.crops.has(id) and int(bag[id]) > 0: return {"code": "CONDITION_NOT_MET", "detail": {"reason": "crops", "item": id}}
	for cell: String in state.get("crops", {}):
		return {"code": "CONDITION_NOT_MET", "detail": {"reason": "crops", "cell": cell}}
	return {"code": "", "detail": {}}

# ------------------------------------------------------------------ Coffee (SEN-C-628, server coffee.ts)

## Whether Jasmine can give a Coffee now: {code: "", detail: {}} when she can, else the server's refusal in its order —
## no Coffee in the rules, the cooldown since the last claim not over (COFFEE_COOLDOWN), the bag already at its most
## (COFFEE_HELD). Both refusals carry {ready_at (null: never claimed), ready_in (ms, 0 when over), have, max}.
static func coffee_refusal(rule_set: Dictionary, state: Dictionary, now: int) -> Dictionary:
	var c: Dictionary = rule_set.get("coffee", {})
	if c.is_empty(): return {"code": "NO_COFFEE_RULES", "detail": {}}
	var last = state.get("coffee_at")
	var ready_at = null if not whole_in(last, 0, MAX_SAFE_MS) else int(last) + int(c.cooldown_seconds) * 1000
	var have := int(state.get("bag", {}).get(c.item, 0))
	var detail := {"ready_at": ready_at, "ready_in": 0 if ready_at == null else maxi(0, int(ready_at) - now), "have": have,
		"max": int(c.max_held)}
	if ready_at != null and now < int(ready_at): return {"code": "COFFEE_COOLDOWN", "detail": detail}
	if have >= int(c.max_held): return {"code": "COFFEE_HELD", "detail": detail}
	return {"code": "", "detail": {}}

## Whether a Coffee can be drunk at `now` (Energy settled to then on a copy; `state` is not changed): no Coffee in the
## rules, none in the bag (NO_COFFEE {item}), Energy full (ENERGY_FULL {value, max}); {code: "", detail: {}} when it can.
static func drink_refusal(rule_set: Dictionary, state: Dictionary, now: int) -> Dictionary:
	var c: Dictionary = rule_set.get("coffee", {})
	if c.is_empty(): return {"code": "NO_COFFEE_RULES", "detail": {}}
	if int(state.get("bag", {}).get(c.item, 0)) < 1: return {"code": "NO_COFFEE", "detail": {"item": c.item}}
	var probe := state.duplicate()
	var value := int(settle_energy(rule_set, probe, now).value)
	var top := max_energy(rule_set, probe)
	if value >= top: return {"code": "ENERGY_FULL", "detail": {"value": value, "max": top}}
	return {"code": "", "detail": {}}

static func key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]

## Canonical "x,y" only (no leading zeros or spaces), as the server stores it; else null.
static func parse_key(value: Variant) -> Variant:
	if not value is String: return null
	var found := RegEx.create_from_string("^(0|[1-9]\\d{0,3}),(0|[1-9]\\d{0,3})$").search(value)
	if found == null: return null
	var cell := Vector2i(int(found.get_string(1)), int(found.get_string(2)))
	return cell if cell.x < MAX_COORD and cell.y < MAX_COORD else null

## First entry into one's own parcel: grant the welcome gift once. null if already welcomed.
static func welcome(rule_set: Dictionary, state: Dictionary, now: int) -> Variant:
	if state.welcomed_at != null: return null
	var next := state.duplicate(true)
	for id: String in rule_set.welcome_gift:
		next.bag[id] = int(next.bag.get(id, 0)) + int(rule_set.welcome_gift[id])
	next.welcomed_at = now
	return next

## The rules' one-off grants (C-151) the state has not had yet, each given once and recorded in `grants`:
## {state, gift} with the items given, or null when every grant was given before. The input is not changed.
static func grant(rule_set: Dictionary, state: Dictionary, now: int) -> Variant:
	var next := state.duplicate(true)
	if not next.get("grants") is Dictionary: next.grants = {}
	var gift := {}
	var noted := false
	for id: String in rule_set.grants:
		if next.grants.has(id): continue
		_give(next, gift, rule_set.grants[id])
		next.grants[id] = now
		noted = true
	# C-231: noted for every farm, given only to one that owns the building now (the barn owners' 10 corn).
	for id: String in rule_set.get("building_grants", {}):
		if next.grants.has(id): continue
		var g: Dictionary = rule_set.building_grants[id]
		if owns_building(rule_set, next, str(g.building)): _give(next, gift, g.items)
		next.grants[id] = now
		noted = true
	return {"state": next, "gift": gift} if noted else null

static func _give(state: Dictionary, gift: Dictionary, items: Dictionary) -> void:
	for item: String in items:
		var n := int(items[item])
		state.bag[item] = int(state.bag.get(item, 0)) + n
		gift[item] = int(gift.get(item, 0)) + n

## Whether the farm owns a building of `type` (C-231, server farm.ts ownsBuilding): one standing, or its blueprint claimed
## (`blueprints_claimed`, SEN-C-776 by type; one taken down by C-209 and not placed again counts).
static func owns_building(_rule_set: Dictionary, state: Dictionary, type: String) -> bool:
	for b: Dictionary in buildings_of(state):
		if str(b.get("type", "")) == type: return true
	var claimed: Dictionary = state.get("blueprints_claimed", {}) if state.get("blueprints_claimed") is Dictionary else {}
	return claimed.has(type)

# ------------------------------------------------------------------ SEN-C-776 blueprints, prices, land (server blueprints.ts)

## The farm has the blueprint for `type`: one from the start, or claimed.
static func blueprint_owned(rule_set: Dictionary, state: Dictionary, type: String) -> bool:
	var rule = rule_set.get("economy", {}).get("blueprints", {}).get(type)
	if not rule is Dictionary: return false
	var claimed: Dictionary = state.get("blueprints_claimed", {}) if state.get("blueprints_claimed") is Dictionary else {}
	return bool(rule.get("start", false)) or claimed.has(type)

## The farm level `type`'s blueprint is claimed from (1 from the start); -1 when the rules have no blueprint for it.
static func blueprint_level(rule_set: Dictionary, type: String) -> int:
	var rule = rule_set.get("economy", {}).get("blueprints", {}).get(type)
	if not rule is Dictionary: return -1
	return 1 if bool(rule.get("start", false)) else int(rule.get("min_level", 1))

## What one more `type` costs with `standing` of it on the parcel: {coins, materials: {item: n}} × mult^standing, .5 up.
static func building_price(rule_set: Dictionary, type: String, standing: int) -> Dictionary:
	var b: Dictionary = rule_set.buildings[type]
	var rep: Dictionary = rule_set.get("economy", {}).get("repeat", {})
	var k := 1.0
	if not rep.is_empty() and not type in rep.exempt: k = pow(float(rep.mult), maxi(0, standing))
	var materials := {}
	for item: String in b.get("materials", {}):
		var v := _half_up(float(b.materials[item]) * k)
		if v > 0: materials[item] = v
	return {"coins": _half_up(float(b.get("coins", 0)) * k), "materials": materials}

## What demolishing one `type` gives back with `standing` of it on the parcel: `demolish.refund` of building it again.
## SEN-C-795 (SEN-Q-1254 A ②; server blueprints.ts demolishRefund): a livestock building at `level` also gives back that share of its
## upgrades by the R17 table (a Lv3 coop 2,280 coins, 18 Timber, 12 Stone more).
static func demolish_refund(rule_set: Dictionary, type: String, standing: int, level := 1) -> Dictionary:
	var refund := float(rule_set.get("economy", {}).get("demolish", {}).get("refund", 0.0))
	var back := building_price(rule_set, type, maxi(0, standing - 1))
	var materials := {}
	for item: String in back.materials:
		var v := _half_up(float(back.materials[item]) * refund)
		if v > 0: materials[item] = v
	var coins := _half_up(float(back.coins) * refund)
	var rule: Dictionary = rule_set.get("buildings", {}).get(type, {}).get("livestock", {})
	if not rule.is_empty() and level > 1:
		var up := upgrades_cost(rule, house_level(rule, {"level": level}))
		coins += _half_up(float(up.coins) * refund)
		for item: String in up.materials:
			var v := _half_up(float(up.materials[item]) * refund)
			if v > 0: materials[item] = int(materials.get(item, 0)) + v
	return {"coins": coins, "materials": materials}

## SEN-C-779: a bought second or third parcel (its save has `bought`).
static func bought(state: Dictionary) -> bool:
	return state.get("bought") is Dictionary and not (state.bought as Dictionary).is_empty()

## How many of `type` stand on the farm (this parcel).
static func standing(state: Dictionary, type: String) -> int:
	return buildings_of(state).filter(func(b: Dictionary): return str(b.get("type", "")) == type).size()

## The land the farm uses: tilled cells and building footprints.
static func land_used(state: Dictionary) -> int:
	return (state.get("tilled", []) as Array).size() + building_cells(state).size()

## The parcel's land cap (server farm.ts landCapOf): from its core cells `core` when known (≥ 1, the farm scene's geometry),
## else the cap the server noted on entering (`land_cap`), else the rules' default core.
static func land_cap(rule_set: Dictionary, state: Dictionary, core := -1) -> int:
	var land: Dictionary = rule_set.get("land", {})
	if core >= 1 or not whole_in(state.get("land_cap"), 1, MAX_CELLS): return Land.cap(land, core)
	return int(state.land_cap)

## The parcel's land (cap as land_cap's); -1 when the rules have no land (no limit). SEN-C-779: a bought parcel's is its whole
## land from the start.
static func land_area(rule_set: Dictionary, state: Dictionary, core := -1) -> int:
	if state.get("bought") is Dictionary and not (state.bought as Dictionary).is_empty(): return int(state.bought.cells)
	var land: Dictionary = rule_set.get("land", {})
	if land.is_empty(): return -1
	return Land.area(land, land_cap(rule_set, state, core), Land.steps_of(state))

## The next land step for the farm ({index, level, cells, coins, items}), {} when none is left or the rules have no land.
static func next_land(rule_set: Dictionary, state: Dictionary, core := -1) -> Dictionary:
	var land: Dictionary = rule_set.get("land", {})
	if land.is_empty(): return {}
	return Land.next_offer(land, land_cap(rule_set, state, core), Land.steps_of(state))

## NO_LAND's detail when `need` more cells would pass the parcel's land, else {}.
static func land_refusal(rule_set: Dictionary, state: Dictionary, need: int, core := -1) -> Dictionary:
	var area := land_area(rule_set, state, core)
	if area < 0: return {}
	var used := land_used(state)
	return {"need": need, "free": maxi(0, area - used), "area": area} if used + need > area else {}

## Why `expand_land` is refused now ({code, detail}, code "" when it goes through), in the server's order.
static func expand_refusal(rule_set: Dictionary, state: Dictionary, core := -1) -> Dictionary:
	if rule_set.get("land", {}).is_empty(): return {"code": "NO_LAND_RULES", "detail": {}}
	# SEN-C-779 (Q-1249 C): a bought parcel is whole from the start.
	if bought(state): return {"code": "LAND_MAX", "detail": {"area": land_area(rule_set, state, core)}}
	var offer := next_land(rule_set, state, core)
	if offer.is_empty(): return {"code": "LAND_MAX", "detail": {"area": land_area(rule_set, state, core)}}
	if farm_level(state) < int(offer.level): return {"code": "CONDITION_NOT_MET", "detail": {"level": farm_level(state), "min_level": int(offer.level)}}
	var bag: Dictionary = state.get("bag", {})
	for item: String in offer.items:
		if int(bag.get(item, 0)) < int(offer.items[item]):
			return {"code": "NOT_ENOUGH", "detail": {"item": item, "have": int(bag.get(item, 0)), "need": int(offer.items[item])}}
	if int(state.get("coins", 0)) < int(offer.coins): return {"code": "NOT_ENOUGH_COINS", "detail": {"coins": int(state.get("coins", 0)), "need": int(offer.coins)}}
	return {"code": "", "detail": {}}

## SEN-C-776 (server farm.ts bagBlueprintsToClaimed): an old save's bag blueprints read as claimed (time 0) and leave the
## bag; start ones just leave it. In place; true when something moved.
static func bag_blueprints_to_claimed(rule_set: Dictionary, state: Dictionary) -> bool:
	var changed := false
	var offers: Dictionary = rule_set.get("economy", {}).get("blueprints", {})
	for type: String in rule_set.get("buildings", {}):
		var item := str(rule_set.buildings[type].blueprint)
		if int(state.bag.get(item, 0)) <= 0 or not offers.has(type): continue
		state.bag.erase(item)
		if not bool(offers[type].get("start", false)):
			if not state.get("blueprints_claimed") is Dictionary: state.blueprints_claimed = {}
			if not state.blueprints_claimed.has(type): state.blueprints_claimed[type] = 0
		changed = true
	return changed

## SEN-C-816 (design SEN-C-784 v5 §3, owner SEN-Q-1283 A; SEN-C-771 rule 5): the farm level that opens a kind
## (livestock.open.level, the chickens' Lv2) gives its starting animals (livestock.animals; the barn and pen have none) into
## the bag, not into a house; a house goes down empty. No more than the quota leaves. The server's giftAnimals.
static func _gift_animals(rule_set: Dictionary, next: Dictionary) -> void:
	for type: String in rule_set.get("buildings", {}):
		var rule: Dictionary = rule_set.buildings[type].get("livestock", {})
		if rule.is_empty() or not rule.get("open") is Dictionary or int(rule.open.level) != int(next.level): continue
		var room := maxi(0, animal_quota(rule) - owned_animals(next, type))
		_to_bag(next, type, (rule.animals as Array).slice(0, room))

## Prices and refunds into the save (server farm.ts refundPrice), coins capped.
static func _refund(next: Dictionary, price: Dictionary) -> void:
	next.coins = mini(MAX_COINS, int(next.get("coins", 0)) + int(price.coins))
	for item: String in price.materials: next.bag[item] = int(next.bag.get(item, 0)) + int(price.materials[item])

## .5 up, as the server's roundHalfUp.
static func _half_up(v: float) -> int:
	return int(floor(v + 0.5 + 1e-9))

## The farm level from which Jasmine sells `item` (C-231): the `min_level` of the crop it is the seed of, else 1.
## SEN-C-778: the stall that sells `item`, an `economy.shops` id, else MARKET_SHOP (Jasmine; also for what is not for sale).
static func shop_of(rule_set: Dictionary, item: String) -> String:
	var shops: Dictionary = rule_set.get("economy", {}).get("shops", {})
	for id: String in shops:
		if item in shops[id].goods: return id
	return MARKET_SHOP

## SEN-C-778: what `shop` sells, item id -> coins each: a stall's goods in its own order, Jasmine's (MARKET_SHOP) the rest of
## `buy_prices` in theirs.
static func shop_prices(rule_set: Dictionary, shop: String) -> Dictionary:
	var prices: Dictionary = rule_set.get("economy", {}).get("buy_prices", {})
	var out := {}
	var stall = rule_set.get("economy", {}).get("shops", {}).get(shop)
	if stall is Dictionary:
		for id: String in stall.goods: out[id] = int(prices[id])
		return out
	if shop != MARKET_SHOP: return out
	for id: String in prices:
		if shop_of(rule_set, id) == MARKET_SHOP: out[id] = int(prices[id])
	return out

## SEN-C-778: how many of `item` its stall's day limit still leaves today (server time `now`), -1 without a limit.
static func shop_left(rule_set: Dictionary, state: Dictionary, item: String, now: int) -> int:
	var daily: Dictionary = rule_set.get("economy", {}).get("shops", {}).get(shop_of(rule_set, item), {}).get("daily", {})
	if not daily.has(item): return -1
	var bought: Dictionary = state.get("shop_bought", {})
	var had := int(bought.get("counts", {}).get(item, 0)) if bought.get("day") == day_key(rule_set, now) else 0
	return maxi(0, int(daily[item]) - had)

## SEN-C-778 (server farm.ts buy): a stall's day limit for `n` more of `item`: {code: "DAILY_LIMIT", detail} when over it;
## else counts them in the state's `shop_bought` and gives {code: ""}.
static func _shop_refusal(rule_set: Dictionary, state: Dictionary, item: String, n: int, now: int) -> Dictionary:
	var left := shop_left(rule_set, state, item, now)
	if left < 0: return {"code": ""}
	var daily := int(rule_set.economy.shops[shop_of(rule_set, item)].daily[item])
	if n > left: return {"code": "DAILY_LIMIT", "detail": {"item": item, "limit": daily, "bought": daily - left}}
	var day := day_key(rule_set, now)
	var bought: Dictionary = state.get("shop_bought", {})
	var counts: Dictionary = (bought.get("counts", {}) as Dictionary).duplicate() if bought.get("day") == day else {}
	counts[item] = daily - left + n
	state.shop_bought = {"day": day, "counts": counts}
	return {"code": ""}

static func seed_level(rule_set: Dictionary, item: String) -> int:
	var level := 1
	for crop: Dictionary in rule_set.get("crops", {}).values():
		if crop.get("seed") == item: level = maxi(level, int(crop.get("min_level", 1)))
	return level

## C-209 (server farm.ts retireDraftBuildings): a building placed before its type had `cutouts` (C-192's 8×6 barn) would
## show the new model over its neighbours, so it is taken down when the save is read and the player places it anew: its
## blueprint and the rules' materials (what placing it again takes) go back into the bag, its animals into the bag's
## animals (SEN-C-816), and its drops, laid or not, go into the bag as their product. `drop_seq` stays. Changes `state`
## in place (a copy with `buildings` and `drops`); true when one was taken down.
## SEN-C-776: the bag's blueprints are read as claimed here too (bag_blueprints_to_claimed); a taken-down building gives back
## its first one's coins and materials and its blueprint stays claimed.
static func retire_draft_buildings(rule_set: Dictionary, state: Dictionary) -> bool:
	var moved := bag_blueprints_to_claimed(rule_set, state)
	var gone := {}
	for b: Dictionary in buildings_of(state):
		var rule = rule_set.get("buildings", {}).get(str(b.type))
		if rule is Dictionary and not cutouts_of(rule).is_empty() and cutouts_of(b).is_empty(): gone[int(b.id)] = str(b.type)
	if gone.is_empty(): return moved
	var offers: Dictionary = rule_set.get("economy", {}).get("blueprints", {})
	for id: int in gone:
		_refund(state, building_price(rule_set, gone[id], 0))
		if offers.has(gone[id]) and not bool(offers[gone[id]].get("start", false)):
			if not state.get("blueprints_claimed") is Dictionary: state.blueprints_claimed = {}
			if not state.blueprints_claimed.has(gone[id]): state.blueprints_claimed[gone[id]] = 0
	# SEN-C-816: its animals into the bag.
	for b: Dictionary in buildings_of(state):
		if gone.has(int(b.id)) and b.get("animals") is Array: _to_bag(state, str(b.type), b.animals)
	for d: Dictionary in state.get("drops", []):
		if gone.has(int(d.building)): state.bag[d.item] = int(state.bag.get(d.item, 0)) + int(d.amount)
	state.drops = state.get("drops", []).filter(func(d: Dictionary): return not gone.has(int(d.building)))
	state.buildings = buildings_of(state).filter(func(b: Dictionary): return not gone.has(int(b.id)))
	state.house = home_of(state.buildings)
	return true

## A rules entry's or a saved building's `cutouts` (C-202), [] without.
static func cutouts_of(entry: Dictionary) -> Array:
	return entry.get("cutouts", []) if entry.get("cutouts") is Array else []

## A footprint's size: `base` is width × depth unturned; a quarter or three-quarter turn swaps them.
static func turned(base: Vector2i, rotation: int) -> Vector2i:
	return Vector2i(base.y, base.x) if rotation % 2 else base

## The cells of a footprint whose lowest-x, lowest-y cell is `at`, its `cutouts` (C-202) left out.
## Row by row from the lowest y, each from the lowest x.
static func footprint(at: Vector2i, base: Vector2i, rotation: int, cutouts := []) -> Array[Vector2i]:
	var own := {}
	for cell: Vector2i in own_cells(base, cutouts): own[own_to_grid(cell, base, rotation)] = true
	var s := turned(base, rotation)
	var out: Array[Vector2i] = []
	for dy in s.y:
		for dx in s.x:
			if own.has(Vector2i(dx, dy)): out.append(at + Vector2i(dx, dy))
	return out

## C-202 the cells of an unturned width × depth footprint (`base`) that are the building's, in its own frame (x right,
## y the frame's z, toward the entry), row by row from the rear: all but those in a well-formed rect of `cutouts`.
static func own_cells(base: Vector2i, cutouts := []) -> Array[Vector2i]:
	var cut := {}
	for r in cutouts:
		if not r is Array or r.size() != 4: continue
		var whole := true
		for v in r: whole = whole and (v is int or (v is float and v == floorf(v)))
		if not whole: continue
		for z in range(maxi(0, int(r[1])), mini(base.y, int(r[1]) + int(r[3]))):
			for x in range(maxi(0, int(r[0])), mini(base.x, int(r[0]) + int(r[2]))): cut[Vector2i(x, z)] = true
	var out: Array[Vector2i] = []
	for z in base.y:
		for x in base.x:
			if not cut.has(Vector2i(x, z)): out.append(Vector2i(x, z))
	return out

## C-202 where a cell of the building's own unturned frame (x right, y toward the entry; it may lie outside the
## footprint) falls from the turned footprint's lowest cell. Unturned, the entry row is the lowest grid y; each turn
## spins it a quarter about the footprint's middle, as FarmBuilding.transform turns the model (server farm.ts footprint).
static func own_to_grid(own: Vector2i, base: Vector2i, rotation: int) -> Vector2i:
	match posmod(rotation, 4):
		1: return Vector2i(own.y, own.x)
		2: return Vector2i(base.x - 1 - own.x, own.y)
		3: return Vector2i(base.y - 1 - own.y, base.x - 1 - own.x)
	return Vector2i(own.x, base.y - 1 - own.y)

## A saved building's cells.
static func building_footprint(b: Dictionary) -> Array[Vector2i]:
	return footprint(Vector2i(int(b.x), int(b.y)), Vector2i(int(b.width), int(b.depth)), int(b.rotation), b.get("cutouts", []))

## Cells under every building, as {Vector2i: true}.
static func building_cells(state: Dictionary) -> Dictionary:
	var cells := {}
	for b: Dictionary in buildings_of(state):
		for at in building_footprint(b): cells[at] = true
	return cells

## C-307: the yard's refresh and empty tilled soil settled to `now` on `state` (in place; the server's settleFarm);
## true when it changed. `claimed_at` (server ms, -1 unknown) only matters on the save's first settlement.
static func settle_regrow(rule_set: Dictionary, state: Dictionary, now: int, parcel_id: String, claimed_at := -1) -> bool:
	if bought(state): return false   # SEN-C-779 (R34): no weeds, no tilled ground taken back on a bought parcel
	return Regrow.settle(rule_set, state, now, parcel_id, building_cells(state), claimed_at)

## All commands succeed or none do, like the server: {ok, state} or {ok:false, index, code, detail}.
## `parcel_id` is the owner's parcel (block id), which `gather` ids must name; C-307: with it the refresh is settled to
## `now` first (`claimed_at` as settle_regrow's). SEN-C-776: `core` is the parcel's core cells for its land (< 1: the
## rules' default, as the server without geometry).
static func apply(rule_set: Dictionary, state: Dictionary, commands: Array, now: int, parcel_id := "", claimed_at := -1, core := -1) -> Dictionary:
	if commands.is_empty() or commands.size() > MAX_BATCH:
		return {"ok": false, "index": 0, "code": "SCHEMA"}
	var next := state.duplicate(true)
	var blank := empty_state()
	for field in ["coins", "sales", "gathered", "blueprints_claimed", "drops", "drop_seq", "pail_water", "grants", "board", "requests_done",
			"seed_aid_day", "kitchen"]:
		if not next.has(field): next[field] = blank[field]
	next.level = farm_level(next)
	next.buildings = buildings_of(next).duplicate(true)
	retire_draft_buildings(rule_set, next)
	settle_energy(rule_set, next, now)
	settle_board(rule_set, next, now)   # C-191: before the first command and again after the batch
	if not parcel_id.is_empty(): settle_regrow(rule_set, next, now, parcel_id, claimed_at)
	for index in commands.size():
		var command = commands[index]
		if not command is Dictionary or command.get("type") not in COMMANDS:
			return {"ok": false, "index": index, "code": "SCHEMA"}
		if command.type == "sell" or command.type == "buy":
			var most := MAX_SELL_COUNT if command.type == "sell" else MAX_BUY_COUNT
			if not command.get("item") is String or str(command.item).length() > 64 or not whole_in(command.get("count"), 1, most):
				return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "set_lock":
			if not command.get("item") is String or str(command.item).length() < 1 or str(command.item).length() > 64 \
					or not whole_in(command.get("count"), 0, MAX_LOCK_COUNT):
				return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "claim_blueprint":
			if not command.get("blueprint") is String or str(command.blueprint).length() > 64:
				return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "gather":
			if not command.get("object") is String or str(command.object).length() > Gather.MAX_OBJECT_LENGTH:
				return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type in ["upgrade_farm", "claim_seed_aid", "claim_coffee", "drink_coffee", "expand_land", "collect_line"]:
			pass
		elif command.type in ["feed", "buy_animal", "pick_up", "pick_fruit", "place_animal", "stow_animal", "upgrade_building"]:
			if not whole_in(command.get("drop" if command.type == "pick_up" else "building"), 1, MAX_ID) \
					or (command.type == "feed" and command.has("count") and not whole_in(command.count, 1, MAX_FEED_COUNT)):
				return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "draw_water":
			if not whole_in(command.get("building"), 1, 1 << 30): return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "move_building":
			if not whole_in(command.get("building"), 1, MAX_ID) or not whole_in(command.get("x"), 0, MAX_COORD - 1) \
					or not whole_in(command.get("y"), 0, MAX_COORD - 1) or not whole_in(command.get("rotation"), 0, 3):
				return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "save_layout":
			if not layout_shape(command): return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type in REQUEST_COMMANDS:
			if not whole_in(command.get("request"), 1, MAX_ID): return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type in Kitchen.COMMANDS:
			if Kitchen.shape_refusal(command) != "": return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type in Fishing.COMMANDS:
			if not Fishing.schema(command): return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type in Processing.COMMANDS:
			if not Processing.schema(command): return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "clear_obstacle" and command.has("role") and not _is_id(command.role):
			return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "clear_wild" and (not _is_id(command.get("kind")) or parse_key(command.get("cell")) == null):
			return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "place_house" or command.type == "place_building":
			if not whole_in(command.get("x"), 0, MAX_COORD - 1) or not whole_in(command.get("y"), 0, MAX_COORD - 1) \
					or (command.has("rotation") and not whole_in(command.rotation, 0, 3)) \
					or (command.type == "place_building" and (not command.get("building") is String or str(command.building).length() > 64)):
				return {"ok": false, "index": index, "code": "SCHEMA"}
		elif command.type == "flatten":
			if parse_key(command.get("cell")) == null or (command.has("crop") and not command.crop is bool):
				return {"ok": false, "index": index, "code": "SCHEMA"}
		elif parse_key(command.get("cell")) == null:
			return {"ok": false, "index": index, "code": "SCHEMA"}
		var cell: String = command.get("cell", "")
		var failure := ""
		var detail := {}
		# Energy after a command's own checks, as the server: short -> NO_ENERGY with need / have / next_in.
		var cost := energy_cost(rule_set, command, next.bag)
		var short: bool = cost > 0 and int(next.energy.value) < cost
		match command.type:
			"place_house", "place_building":
				var outcome := _place(rule_set, next, command, now, core)
				failure = outcome.code
				detail = outcome.detail
			"move_building":
				var outcome := _move(next, command)
				failure = outcome.code
				detail = outcome.detail
			"save_layout":
				var outcome := _save_layout(rule_set, next, command, now)
				failure = outcome.code
				detail = outcome.detail
			"clear_obstacle":
				# C-290: a role the rules have no drop for is refused; the drop is the role's, at most `max_objects` times
				# a farm, then the obstacle still clears but gives nothing (the server's farm.ts).
				var drop := clear_drop(rule_set, command.get("role"))
				if command.has("role") and drop.is_empty():
					failure = "UNKNOWN_OBSTACLE"
					detail = {"role": command.role}
				elif cell in next.cleared: failure = "ALREADY_CLEARED"
				elif next.cleared.size() >= MAX_CELLS: failure = "TOO_MANY_CELLS"
				elif short: failure = "NO_ENERGY"
				else:
					_spend(rule_set, next, now, cost)
					next.cleared.append(cell)
					# SEN-C-754: a point a point of Energy, weeds, bushes and trees Foraging, stones Mining (no kind, none).
					Skills.on_clear(rule_set, next, command.get("role"), cost, parcel_id)
					if not drop.is_empty():
						var given: Dictionary = next.get("cleared_drops", {})
						if int(given.get(command.role, 0)) < int(drop.max_objects):
							given[command.role] = int(given.get(command.role, 0)) + 1
							next.cleared_drops = given
							next.bag[drop.item] = int(next.bag.get(drop.item, 0)) + int(drop.amount)
			"clear_wild":
				# C-307: the save knows what refreshed there; the client's kind must still be it (it may have grown).
				var w = next.get("wild", {}).get(cell)
				var kind = rule_set.get("regrow", {}).get("kinds", {}).get(w.k) if w is Dictionary else null
				var drop := clear_drop(rule_set, kind.clear) if kind is Dictionary else {}
				if w == null:
					failure = "NO_WILD"
					detail = {"cell": cell}
				elif w.k != command.kind:
					failure = "WILD_CHANGED"
					detail = {"kind": w.k}
				elif short: failure = "NO_ENERGY"
				else:
					_spend(rule_set, next, now, cost)
					next.wild.erase(cell)
					Skills.on_clear(rule_set, next, kind.clear if kind is Dictionary else null, cost, parcel_id)
					if not drop.is_empty(): next.bag[drop.item] = int(next.bag.get(drop.item, 0)) + int(drop.amount)
			"till":
				if int(next.bag.get(rule_set.till_tool, 0)) <= 0:
					failure = "NO_TOOL"
					detail = {"item": rule_set.till_tool}
				elif building_cells(next).has(parse_key(cell)) or next.get("wild", {}).has(cell):
					failure = "CELL_OCCUPIED"
					detail = {"cells": [cell]}
				elif cell in next.tilled: failure = "ALREADY_TILLED"
				elif next.tilled.size() >= MAX_CELLS: failure = "TOO_MANY_CELLS"
				elif not land_refusal(rule_set, next, 1, core).is_empty():
					# SEN-C-776 (R29): the parcel's land is used up; Scott sells the next step.
					failure = "NO_LAND"
					detail = land_refusal(rule_set, next, 1, core)
				elif short: failure = "NO_ENERGY"
				else:
					_spend(rule_set, next, now, cost)
					next.tilled.append(cell)
					# C-307: empty from the moment it is tilled.
					if not rule_set.get("regrow", {}).is_empty(): _mark_idle(next, cell, now)
			"flatten":
				# C-292: back to plain ground, free (no Energy back for the tilling either); a crop on it goes too, no seed
				# back, and only with `crop: true` (the player confirmed it), else HAS_CROP (server farm.ts).
				var crop = next.crops.get(cell)
				if int(next.bag.get(rule_set.till_tool, 0)) <= 0:
					failure = "NO_TOOL"
					detail = {"item": rule_set.till_tool}
				elif cell not in next.tilled and crop == null: failure = "NOT_TILLED"
				elif crop != null and command.get("crop") != true:
					failure = "HAS_CROP"
					detail = {"crop": crop.get("crop")}
				else:
					next.tilled.erase(cell)
					next.crops.erase(cell)
					if next.has("idle"): next.idle.erase(cell)   # C-307: plain ground is not empty tilled soil
			"sow":
				var crop = command.get("crop")
				var crop_rule = rule_set.crops.get(crop) if crop is String else null
				if crop_rule == null: failure = "UNKNOWN_CROP"
				elif cell not in next.tilled: failure = "NOT_TILLED"
				elif next.crops.has(cell):
					failure = "CELL_OCCUPIED"
					detail = {"cells": [cell]}
				elif int(next.bag.get(crop_rule.seed, 0)) <= 0:
					failure = "NO_SEED"
					detail = {"item": crop_rule.seed}
				elif sow_need(rule_set, crop) > Skills.level(rule_set, next, "farming"):
					# SEN-C-780: a rare material as the seed (the golden pumpkin's gold seed) wants the crop's Farming level.
					failure = "SKILL_LOW"
					detail = {"skill": "farming", "level": Skills.level(rule_set, next, "farming"), "need": sow_need(rule_set, crop)}
				elif short: failure = "NO_ENERGY"
				else:
					_spend(rule_set, next, now, cost)
					_take(next.bag, crop_rule.seed)
					# C-151: sown on dry soil, it counts no time until it is watered.
					next.crops[cell] = {"crop": crop, "planted_at": now, "ripe_at": NEVER, "watered_at": null}
					if next.has("idle"): next.idle.erase(cell)   # C-307: sown is not empty
			"draw_water":
				# At the well (the scene keeps the key there); the server can check the well is built.
				var water: Dictionary = rule_set.watering
				var at := -1
				for i in next.buildings.size():
					if int(next.buildings[i].id) == int(command.building): at = i
				if at < 0 or next.buildings[at].type != water.well:
					failure = "NO_WELL"
					detail = {"building": int(command.building)}
				elif int(next.bag.get(water.pail, 0)) <= 0:
					failure = "NO_PAIL"
					detail = {"item": water.pail}
				elif int(next.pail_water) >= pail_uses(rule_set, next.bag) or has_pump(rule_set, next.bag):
					failure = "PAIL_FULL"
					detail = {"water": int(next.pail_water)}
				elif short: failure = "NO_ENERGY"
				else:
					_spend(rule_set, next, now, cost)
					next.pail_water = pail_uses(rule_set, next.bag)
			"water":
				var planted = next.crops.get(cell)
				var pail: String = rule_set.watering.pail
				if int(next.bag.get(pail, 0)) <= 0:
					failure = "NO_PAIL"
					detail = {"item": pail}
				elif planted == null: failure = "NO_CROP"
				elif not is_dry(planted): failure = "ALREADY_WATERED"
				# SEN-C-830 (R20): with the water pump the pail's water is not used.
				elif int(next.pail_water) <= 0 and not has_pump(rule_set, next.bag): failure = "PAIL_EMPTY"
				elif not rule_set.crops.has(planted.crop): failure = "UNKNOWN_CROP"
				else:
					if not has_pump(rule_set, next.bag): next.pail_water = int(next.pail_water) - 1
					planted.watered_at = now
					planted.ripe_at = now + int(rule_set.crops[planted.crop].grow_seconds) * 1000
			"harvest":
				var planted = next.crops.get(cell)
				if planted == null: failure = "NO_CROP"
				elif is_dry(planted): failure = "NOT_WATERED"
				elif now < int(planted.ripe_at):
					failure = "NOT_RIPE"
					detail = {"ripe_at": planted.ripe_at}
				else:
					next.crops.erase(cell)
					# C-307: empty again from the harvest.
					if not rule_set.get("regrow", {}).is_empty(): _mark_idle(next, cell, now)
					var amount := int(rule_set.crops[planted.crop]["yield"]) if rule_set.crops.has(planted.crop) else 1
					# SEN-C-775: a fertilized cell harvests bonus_percent % more.
					amount += fertilizer_bonus(rule_set, cell, planted)
					next.bag[planted.crop] = int(next.bag.get(planted.crop, 0)) + amount
					# SEN-C-754: the crop's sowing Energy as Farming experience; the first of a crop 10 more.
					Skills.on_harvest(rule_set, next, planted.crop, parcel_id)
			"sell":
				# The price is the rules' only (the server ignores any price in a request).
				var item: String = command.item
				var count := int(command.count)
				# C-224: a dish at its recipe's price of its quality.
				# SEN-C-830: the gold bell collar's rise, by the bag.
				var price := Kitchen.sell_price(rule_set, item, next.bag)
				var have := int(next.bag.get(item, 0))
				if price < 0:
					failure = "NOT_SELLABLE"
					detail = {"item": item}
				elif have < count:
					failure = "NOT_ENOUGH"
					detail = {"item": item, "have": have, "need": count}
				elif have - locked(next, item) < count:
					# SEN-C-818: what is locked is not for sale.
					failure = "LOCKED"
					detail = {"item": item, "have": have, "locked": locked(next, item), "need": count}
				elif int(next.coins) + price * count > MAX_COINS:
					failure = "COINS_CAP"
					detail = {"coins": next.coins, "max": MAX_COINS}
				else:
					_take(next.bag, item, count)
					next.coins = int(next.coins) + price * count
					next.sales = int(next.sales) + 1
			"set_lock":
				# SEN-C-818: only what Jasmine buys; any count to the rules' top, whatever the bag holds (SEN-Q-1284).
				var item: String = command.item
				var count := int(command.count)
				if not lockable(rule_set, item):
					failure = "NOT_LOCKABLE"
					detail = {"item": item}
				elif count > lock_max(rule_set):
					failure = "LOCK_RANGE"
					detail = {"count": count, "max": lock_max(rule_set)}
				elif count > 0:
					var locks: Dictionary = next.get("locks", {}).duplicate()
					locks[item] = count
					next.locks = locks
				elif next.get("locks", {}).has(item):
					next.locks.erase(item)
					if (next.locks as Dictionary).is_empty(): next.erase("locks")
			"buy":
				# The price is the rules' only (the server ignores any price in a request).
				var item: String = command.item
				var prices: Dictionary = rule_set.get("economy", {}).get("buy_prices", {})
				var total := int(prices.get(item, 0)) * int(command.count)
				# SEN-C-775 (R14): a sapling, one at a time: farm level, then Farming level, then its growing price.
				var tree := sapling_tree(rule_set, item)
				# C-232: the tackle limits (fishing.goods) before the coins; today's count is kept only if the batch goes through.
				var limit := Fishing.goods_refusal(rule_set, next, item, int(command.count), now) if prices.has(item) and tree.is_empty() else {"code": ""}
				# SEN-C-778: then a stall's day limit (Timber, Stone).
				if prices.has(item) and tree.is_empty() and str(limit.code).is_empty(): limit = _shop_refusal(rule_set, next, item, int(command.count), now)
				var farming := Skills.level(rule_set, next, "farming")
				if not tree.is_empty():
					var sp: Dictionary = rule_set.buildings[tree].sapling
					var price := sapling_price(rule_set, next, tree)
					if int(command.count) != 1:
						failure = "BAD_COUNT"
						detail = {"item": item, "max": 1}
					elif command.has("shop") and str(command.shop) != MARKET_SHOP:
						# SEN-C-778: saplings are Jasmine's (until the farmers market).
						failure = "NOT_FOR_SALE"
						detail = {"item": item, "shop": command.shop}
					elif farm_level(next) < int(sp.min_level):
						failure = "CONDITION_NOT_MET"
						detail = {"level": farm_level(next), "min_level": int(sp.min_level)}
					elif farming < int(sp.farming):
						failure = "SKILL_LOW"
						detail = {"skill": "farming", "level": farming, "need": int(sp.farming)}
					elif int(next.coins) < price:
						failure = "NOT_ENOUGH_COINS"
						detail = {"coins": next.coins, "need": price}
					else:
						next.coins = int(next.coins) - price
						next.bag[item] = int(next.bag.get(item, 0)) + 1
				elif not prices.has(item):
					failure = "NOT_FOR_SALE"
					detail = {"item": item}
				elif command.has("shop") and shop_of(rule_set, item) != str(command.shop):
					# SEN-C-778: a buy naming its stall must be sold there.
					failure = "NOT_FOR_SALE"
					detail = {"item": item, "shop": command.shop}
				elif farm_level(next) < seed_level(rule_set, item):
					# C-231 (SEN-Q-342): a crop's `min_level` (none ship since SEN-C-775).
					failure = "CONDITION_NOT_MET"
					detail = {"level": farm_level(next), "min_level": seed_level(rule_set, item)}
				elif farming < seed_skill(rule_set, item):
					# SEN-C-775 (R14): seeds by Farming level.
					failure = "SKILL_LOW"
					detail = {"skill": "farming", "level": farming, "need": seed_skill(rule_set, item)}
				elif not str(limit.code).is_empty():
					failure = limit.code
					detail = limit.detail
				elif int(next.coins) < total:
					failure = "NOT_ENOUGH_COINS"
					detail = {"coins": next.coins, "need": total}
				else:
					next.coins = int(next.coins) - total
					next.bag[item] = int(next.bag.get(item, 0)) + int(command.count)
			"claim_blueprint":
				# SEN-C-776 (R23, R24): free at Scott's from its level, once, kept for good; start ones need no claim.
				var blueprint: String = command.blueprint
				var level := blueprint_level(rule_set, blueprint)
				if level < 0: failure = "UNKNOWN_BLUEPRINT"
				elif blueprint_owned(rule_set, next, blueprint): failure = "BLUEPRINT_CLAIMED"
				elif farm_level(next) < level:
					failure = "CONDITION_NOT_MET"
					detail = {"level": farm_level(next), "min_level": level}
				else:
					next.blueprints_claimed[blueprint] = now
			"collect_line":
				# SEN-C-779 (R33): the bought parcel's line, no Energy; the first parcel has none.
				if not bought(next): failure = "NO_LINE"
				elif Plots.collect(rule_set, next.bought, next.bag, now).is_empty():
					failure = "LINE_NOT_READY"
					detail = {"ready_at": int(Plots.ready(rule_set, next.bought, now).next_at)}
			"expand_land":
				# SEN-C-776 (R29–R31): the next land step at Scott's, in order, from its level; materials, then coins; no Energy.
				var refusal := expand_refusal(rule_set, next, core)
				failure = refusal.code
				detail = refusal.detail
				if failure.is_empty():
					var offer := next_land(rule_set, next, core)
					for item: String in offer.items: _take(next.bag, item, int(offer.items[item]))
					next.coins = int(next.coins) - int(offer.coins)
					next.land_steps = Land.steps_of(next) + 1
			"gather":
				# The server knows the core cells under the house, tilled, sown or cleared: not outer.
				var o = Gather.parse_id(command.object)
				var at = parse_key(o.cell) if o != null else null
				var in_core: bool = o != null and (building_cells(next).has(at) or o.cell in next.tilled \
					or next.crops.has(o.cell) or o.cell in next.cleared)
				var outcome := Gather.take(Gather.rules(), next, command.object, parcel_id, in_core, now, short)
				failure = outcome.code
				detail = outcome.detail
				if failure.is_empty():
					_spend(rule_set, next, now, cost)
					# SEN-C-754: trees and flowers Foraging, rocks Mining, a point a point of Energy.
					Skills.on_gather(rule_set, next, str(Gather.rules().get("kind_of", {}).get(o.model, "")), cost, parcel_id)
			"feed":
				# SEN-C-775 (R16): `count` meals (1 when not given) into the trough, each queued for the animal free soonest.
				var n := int(command.get("count", 1))
				var b := {}
				for x: Dictionary in next.buildings:
					if int(x.id) == int(command.building): b = x
				if b.is_empty():
					failure = "NO_BUILDING"
					detail = {"building": int(command.building)}
				else:
					failure = feed_refusal(rule_set, next, b, now, n)
					var rule := livestock_of(rule_set, b)
					var mine := drops_in(next, int(b.id))
					match failure:
						"NOT_LIVESTOCK", "NO_ANIMALS": detail = {"building": int(command.building)}
						"NO_FEED": detail = {"item": rule.feed, "have": int(next.bag.get(rule.feed, 0)), "need": int(rule.get("feed_amount", 1)) * n}
						"TROUGH_FULL": detail = {"max": trough_cap(rule, (b.animals as Array).size(), trough_hours(rule_set, next, rule)), "have": mine.size()}
						"":
							if short: failure = "NO_ENERGY"
							else:
								_spend(rule_set, next, now, cost)
								_take(next.bag, rule.feed, int(rule.get("feed_amount", 1)) * n)
								_queue_meals(next, b, rule, mine, n, now)
			"fertilize":
				# SEN-C-775 (R14): a sown cell, once; Farming at its level; 5 coins; no Energy.
				var fz: Dictionary = rule_set.get("fertilizer", {})
				var planted = next.crops.get(cell)
				var farming := Skills.level(rule_set, next, "farming")
				if fz.is_empty(): failure = "NO_FERTILIZER"
				elif planted == null: failure = "NO_CROP"
				elif planted.get("fertilized") == true: failure = "ALREADY_FERTILIZED"
				elif farming < int(fz.farming):
					failure = "SKILL_LOW"
					detail = {"skill": "farming", "level": farming, "need": int(fz.farming)}
				elif int(next.coins) < int(fz.coins):
					failure = "NOT_ENOUGH_COINS"
					detail = {"coins": int(next.coins), "need": int(fz.coins)}
				else:
					next.coins = int(next.coins) - int(fz.coins)
					planted.fertilized = true
					# C-775#48: the server throws with its own random source; here (the local stand-in, the shared cases) as its
					# fallback: hash32 of the parcel, cell, planting and spreading time.
					planted.fertilizer_roll = hash32("%s:%s:%d:%d" % [parcel_id, cell, int(planted.planted_at), now]) % 100
			"pick_fruit":
				# SEN-C-775 (R14): what hangs ripe on a fruit tree (at most max_hang ripenings), for 1 Energy; a round's part kept
				# unless it hung full (C-775#48).
				var b := {}
				for x: Dictionary in next.buildings:
					if int(x.id) == int(command.building): b = x
				var fruit = rule_set.get("buildings", {}).get(str(b.get("type", "")), {}).get("fruit") if not b.is_empty() else null
				if b.is_empty():
					failure = "NO_BUILDING"
					detail = {"building": int(command.building)}
				elif not fruit is Dictionary:
					failure = "NOT_TREE"
					detail = {"building": int(command.building)}
				elif fruits_hanging(rule_set, b, now) < 1:
					failure = "NOT_RIPE"
					detail = {"ready_at": fruit_ready_at(rule_set, b)}
				elif short: failure = "NO_ENERGY"
				else:
					_spend(rule_set, next, now, cost)
					var got := fruits_hanging(rule_set, b, now) * int(fruit.amount)
					next.bag[fruit.item] = int(next.bag.get(fruit.item, 0)) + got
					b.fruit_day = fruit_day_after_pick(rule_set, b, now)
					Skills.on_fruit(rule_set, next, str(b.type), got, parcel_id)
			"upgrade_building":
				# SEN-C-795 (server farm.ts upgrade_building; R17 per building, SEN-Q-1254 A): this one building one level up at the
				# rules' price, not ×1.25, no land, no Energy; materials then coins taken. Refused in the server's order, nothing taken.
				var b := {}
				for x: Dictionary in next.buildings:
					if int(x.id) == int(command.building): b = x
				var refusal := upgrade_refusal(rule_set, next, b, int(command.building))
				failure = refusal.code
				detail = refusal.detail
				if failure.is_empty():
					var rule := livestock_of(rule_set, b)
					var level := house_level(rule, b)
					var up := next_house_level(rule, level)
					for item: String in up.materials: _take(next.bag, item, int(up.materials[item]))
					next.coins = int(next.coins) - int(up.coins)
					b.level = level + 1
			"buy_animal":
				# SEN-C-601 (the server's SEN-C-600): one more animal at Scott's for a built livestock building, its coins and
				# feed taken; no energy, feeding and drops untouched. Refused in the server's order, nothing taken.
				# SEN-C-825: a whole batch of R15's (next_animals).
				var b := {}
				for x: Dictionary in next.buildings:
					if int(x.id) == int(command.building): b = x
				var refusal := buy_animal_refusal(rule_set, next, b, int(command.building))
				failure = refusal.code
				detail = refusal.detail
				if failure.is_empty():
					# SEN-C-816: bought animals go into the bag, priced by how many of the kind the player has.
					# SEN-C-825: the whole batch at once.
					var rule := livestock_of(rule_set, b)
					var bought := next_animals(rule, owned_animals(next, str(b.type)))
					if int(bought.feed) > 0: _take(next.bag, rule.feed, int(bought.feed))
					next.coins = int(next.coins) - int(bought.coins)
					_to_bag(next, str(b.type), bought.animals)
			"place_animal":
				# SEN-C-816 (C-784 §4): the kind's first in the bag into this house, after its animals; no Energy.
				var b := {}
				for x: Dictionary in next.buildings:
					if int(x.id) == int(command.building): b = x
				var refusal := place_animal_refusal(rule_set, next, b, int(command.building))
				failure = refusal.code
				detail = refusal.detail
				if failure.is_empty():
					var waiting: Array = next.bag_animals[str(b.type)]
					var look = waiting.pop_front()
					if waiting.is_empty(): next.bag_animals.erase(str(b.type))
					if (next.bag_animals as Dictionary).is_empty(): next.erase("bag_animals")
					b.animals = (b.animals as Array) + [look]
			"stow_animal":
				# SEN-C-816 (C-784 §5): the house's last one in back into the bag; what it laid comes along (Ranching as a pickup),
				# its meal in progress is lost, the trough's later meals go to the others (or back to the bag as feed).
				var b := {}
				for x: Dictionary in next.buildings:
					if int(x.id) == int(command.building): b = x
				var rule := livestock_of(rule_set, b) if not b.is_empty() else {}
				if b.is_empty():
					failure = "NO_BUILDING"
					detail = {"building": int(command.building)}
				elif rule.is_empty() or not b.get("animals") is Array:
					failure = "NOT_LIVESTOCK"
					detail = {"building": int(command.building)}
				elif (b.animals as Array).is_empty():
					failure = "NO_ANIMALS"
					detail = {"building": int(command.building)}
				else:
					var last := (b.animals as Array).size() - 1
					var coming := 0
					for d: Dictionary in drops_in(next, int(b.id)):
						if int(d.animal) != last: continue
						if int(d.ready_at) <= now:
							next.bag[d.item] = int(next.bag.get(d.item, 0)) + int(d.amount)
							Skills.on_pick_up(rule_set, next, str(d.item))
						else: coming += 1
					var queued := maxi(0, coming - 1)
					next.drops = next.drops.filter(func(d: Dictionary): return not (int(d.building) == int(b.id) and int(d.animal) == last))
					_to_bag(next, str(b.type), [b.animals[last]])
					b.animals = (b.animals as Array).slice(0, last)
					if queued > 0 and not (b.animals as Array).is_empty(): _queue_meals(next, b, rule, drops_in(next, int(b.id)), queued, now)
					elif queued > 0: next.bag[rule.feed] = int(next.bag.get(rule.feed, 0)) + queued * int(rule.get("feed_amount", 1))
			"pick_up":
				var at := -1
				for i in (next.drops as Array).size():
					if int(next.drops[i].id) == int(command.drop): at = i
				if at < 0:
					failure = "NO_DROP"
					detail = {"drop": int(command.drop)}
				elif now < int(next.drops[at].ready_at):
					failure = "NOT_READY"
					detail = {"ready_at": int(next.drops[at].ready_at)}
				else:
					var d: Dictionary = next.drops[at]
					next.drops.remove_at(at)
					next.bag[d.item] = int(next.bag.get(d.item, 0)) + int(d.amount)
					Skills.on_pick_up(rule_set, next, str(d.item), parcel_id)   # SEN-C-754: egg 3, milk 6, wool 6 Ranching
			"upgrade_farm":
				# At Scott's (the town keeps the key there): materials in the rules' order, then coins; no Energy.
				var up := next_level(rule_set, int(next.level))
				if up.is_empty():
					failure = "MAX_LEVEL"
					detail = {"level": int(next.level)}
				else:
					# SEN-C-754: goods of other skills too (FISH_ANY: any fish), then the skills' levels, then coins.
					for item: String in up.items:
						var have := level_item_have(rule_set, next.bag, item)
						if have < int(up.items[item]):
							failure = "NOT_ENOUGH"
							detail = {"item": item, "have": have, "need": int(up.items[item])}
							break
					if failure.is_empty():
						var low := Skills.short_of(rule_set, next, up.get("skills", {}))
						if not low.is_empty():
							failure = "SKILL_LOW"
							detail = low
					if failure.is_empty() and int(next.coins) < int(up.coins):
						failure = "NOT_ENOUGH_COINS"
						detail = {"coins": int(next.coins), "need": int(up.coins)}
					if failure.is_empty():
						for item: String in up.items:
							var left := int(up.items[item])
							for id: String in level_item_ids(rule_set, item):
								var give := mini(left, int(next.bag.get(id, 0)))
								if give > 0: _take(next.bag, id, give)
								left -= give
						next.coins = int(next.coins) - int(up.coins)
						for item: String in up.get("gift", {}): next.bag[item] = int(next.bag.get(item, 0)) + int(up.gift[item])
						# Energy was settled to now above, so the higher top fills from the upgrade on.
						next.level = int(up.level)
						# SEN-C-816: the level that opens a kind gives its starting animals into the bag.
						_gift_animals(rule_set, next)
			"accept_request", "deliver_request", "drop_request":
				# At the Travel Post's board (the room keeps the drawer there); the server cannot tell where the player is.
				var outcome := _request_command(rule_set, next, command, now)
				failure = outcome.code
				detail = outcome.detail
			"cook", "cook_inputs", "collect_dish", "eat", "buy_kitchen_upgrade", "cabinet_take":
				# C-224: in the cottage (the room keeps the drawer there); the server checks the cottage, stove, pot, time and bag.
				# SEN-C-225: the kitchen upgrades at Scott's (level, Timber and Stone, coins); a dish out of the warming cabinet.
				var outcome := Kitchen.apply_command(rule_set, next, command, now, has_home(next), max_energy(rule_set, next), day_key(rule_set, now))
				failure = outcome.code
				detail = outcome.detail
			"process", "collect_goods", "craft", "buy_farm_upgrade", "set_trap", "collect_trap":
				# SEN-C-777: at a processing building or the workbench (the scene keeps the panel there), the upgrades at Scott's, the
				# fish traps at the pier; no Energy.
				var outcome := Processing.command(rule_set, next, command, now, parcel_id)
				failure = outcome.code
				detail = outcome.detail
			"visit_pier", "cast_line", "reel_line", "cancel_line":
				# At the pier's edge (the pier scene sends them); the server decides the fish (fishing.ts).
				# SEN-C-754 (R6): Fishing opens at farm Lv2, no cast before.
				var outcome := Skills.open_refusal(rule_set, next, "fishing") if command.type == "cast_line" else {"code": ""}
				if outcome.code.is_empty(): outcome = Fishing.command(rule_set, next, command, now, parcel_id)
				failure = outcome.code
				detail = outcome.detail
			"claim_seed_aid":
				# At Jasmine's (the town sends it as her greeting opens); the server cannot tell where the player is.
				var refusal := seed_aid_refusal(rule_set, next, now)
				failure = refusal.code
				detail = refusal.detail
				if failure.is_empty():
					var aid: Dictionary = rule_set.seed_aid
					next.bag[aid.item] = int(next.bag.get(aid.item, 0)) + int(aid.amount)
					next.seed_aid_day = day_key(rule_set, now)
			"claim_coffee":
				# At Jasmine's (her greeting sends it); the server cannot tell where the player is.
				var refusal := coffee_refusal(rule_set, next, now)
				failure = refusal.code
				detail = refusal.detail
				if failure.is_empty():
					var item: String = rule_set.coffee.item
					next.bag[item] = int(next.bag.get(item, 0)) + 1
					next.coffee_at = now
			"drink_coffee":
				# From the bag, anywhere.
				var refusal := drink_refusal(rule_set, next, now)
				failure = refusal.code
				detail = refusal.detail
				if failure.is_empty():
					var c: Dictionary = rule_set.coffee
					var e: Dictionary = next.energy
					var top := max_energy(rule_set, next)
					next.bag[c.item] = int(next.bag[c.item]) - 1
					if int(next.bag[c.item]) <= 0: next.bag.erase(c.item)
					e.value = int(e.value) + mini(int(c.energy), top - int(e.value))
					if int(e.value) >= top: e.at = now
		if failure == "NO_ENERGY" and cost > 0:   # a cast prices itself (fishing.cast_energy) and says so
			detail = {"need": cost, "have": int(next.energy.value), "next_in": next_tick_in(rule_set, next, now)}
		if not failure.is_empty():
			var result := {"ok": false, "index": index, "code": failure}
			if not detail.is_empty(): result.detail = detail
			return result
	settle_board(rule_set, next, now)
	return {"ok": true, "state": next}

## `place_building` (and `place_house`, the cottage) on `next`, changed only on success: {code, detail}, code "" when
## built. Like the server: a known type under its limit, its blueprint, on the grid, off every other building
## (BUILDING_OVERLAP) and off tilled cells and crops (CELL_OCCUPIED), the turned footprint counting.
static func _place(rule_set: Dictionary, next: Dictionary, command: Dictionary, now: int, core := -1) -> Dictionary:
	var old := str(command.type) == "place_house"
	var type: String = HOME_BUILDING if old else str(command.building)
	var rule = rule_set.buildings.get(type)
	if not rule is Dictionary: return {"code": "UNKNOWN_BUILDING", "detail": {"building": type}}
	var same := 0
	var id := 0
	for b: Dictionary in next.buildings:
		if b.type == type: same += 1
		id = maxi(id, int(b.id))
	var most := building_cap(rule_set, next, type, farm_level(next))   # C-152: wells 2 from Lv3, 3 from Lv5
	if same >= most:
		return {"code": "HOUSE_PLACED", "detail": {}} if old else {"code": "BUILDING_LIMIT", "detail": {"building": type, "max": most}}
	if next.buildings.size() >= MAX_BUILDINGS: return {"code": "BUILDING_LIMIT", "detail": {"max": MAX_BUILDINGS}}
	# SEN-C-775 (R14): a fruit tree takes no blueprint: a sapling from the bag (used up), from its Farming level (a level's
	# gift too, C-775#48).
	if rule.has("sapling"):
		if int(next.bag.get(rule.blueprint, 0)) <= 0: return {"code": "NO_BLUEPRINT", "detail": {"item": rule.blueprint}}
		var farming := Skills.level(rule_set, next, "farming")
		if farming < int(rule.sapling.farming):
			return {"code": "SKILL_LOW", "detail": {"skill": "farming", "level": farming, "need": int(rule.sapling.farming)}}
	# SEN-C-776 (R24): the blueprint is kept, not used up.
	elif not blueprint_owned(rule_set, next, type): return {"code": "NO_BLUEPRINT", "detail": {"item": rule.blueprint}}
	# SEN-C-776 (R29): the footprint (its cutouts not counted) fits the parcel's land.
	var fits := land_refusal(rule_set, next, own_cells(Vector2i(int(rule.width), int(rule.depth)), rule.get("cutouts", [])).size(), core)
	if not fits.is_empty(): return {"code": "NO_LAND", "detail": fits}
	# SEN-C-776 (R27, R28): this parcel's price for one more, materials (in the rules' order) before coins.
	var price := building_price(rule_set, type, same)
	for item: String in price.materials:
		var need := int(price.materials[item])
		if int(next.bag.get(item, 0)) < need:
			return {"code": "NOT_ENOUGH", "detail": {"item": item, "have": int(next.bag.get(item, 0)), "need": need}}
	if int(next.coins) < int(price.coins): return {"code": "NOT_ENOUGH_COINS", "detail": {"coins": int(next.coins), "need": int(price.coins)}}
	var building := {"id": id + 1, "type": type, "model": rule.model, "x": int(command.x), "y": int(command.y),
		"width": int(rule.width), "depth": int(rule.depth), "rotation": int(command.get("rotation", 0)), "built_at": now}
	if not (rule.get("cutouts", []) as Array).is_empty(): building.cutouts = (rule.cutouts as Array).duplicate(true)
	if rule.has("fruit"): building.fruit_day = day_index(rule_set, now)   # SEN-C-775: a fruit tree counts from today
	var spot := _spot_refusal(next, building)
	if spot.code != "": return spot
	for item: String in price.materials: _take(next.bag, item, int(price.materials[item]))
	next.coins = int(next.coins) - int(price.coins)
	if rule.has("sapling"): _take(next.bag, rule.blueprint, 1)
	# SEN-C-816 (SEN-C-771 rule 5): a house goes down empty; its animals come from the bag (farm Lv2's hen is there).
	if rule.has("livestock"): building.animals = []
	next.buildings.append(building)
	next.house = home_of(next.buildings)
	return {"code": "", "detail": {}}

## Whether `building` (a saved building's shape at its spot) fits there, as the server's spotRefusal: on the grid
## (OUT_OF_BOUNDS), off every other building (BUILDING_OVERLAP; `except` is the building's own id when moving it, C-229)
## and off tilled cells and crops (CELL_OCCUPIED). {code, detail}, code "" when it fits.
static func _spot_refusal(next: Dictionary, building: Dictionary, except := 0) -> Dictionary:
	var far := Vector2i(int(building.x), int(building.y)) + turned(Vector2i(int(building.width), int(building.depth)), int(building.rotation)) \
		- Vector2i.ONE
	if far.x >= MAX_COORD or far.y >= MAX_COORD: return {"code": "OUT_OF_BOUNDS", "detail": {}}
	var cells := building_footprint(building)
	var under := {}
	for b: Dictionary in next.buildings:
		if int(b.id) == except: continue
		for at in building_footprint(b): under[at] = true
	var overlap: Array = []
	for at: Vector2i in cells:
		if under.has(at): overlap.append(key(at))
	if not overlap.is_empty():
		overlap.sort()
		return {"code": "BUILDING_OVERLAP", "detail": {"cells": overlap}}
	var covered: Array = []
	# C-307: nor on something the yard's refresh brought (cleared first).
	for k: String in next.tilled + next.crops.keys() + next.get("wild", {}).keys():
		if cells.has(parse_key(k)) and k not in covered: covered.append(k)
	if not covered.is_empty():
		covered.sort()
		return {"code": "CELL_OCCUPIED", "detail": {"cells": covered}}
	return {"code": "", "detail": {}}

## The index of building `id` in `next.buildings`, or -1.
static func _building_at(next: Dictionary, id: int) -> int:
	for i in next.buildings.size():
		if int(next.buildings[i].id) == id: return i
	return -1

## C-229 `move_building` on `next`, changed only on success: the place checks at the new spot and turn, its own old
## cells not counting; animals, drops (by spot), timers and `built_at` stay. {code, detail}, code "" when moved.
static func _move(next: Dictionary, command: Dictionary) -> Dictionary:
	var id := int(command.building)
	var at := _building_at(next, id)
	if at < 0: return {"code": "NO_BUILDING", "detail": {"building": id}}
	var moved: Dictionary = next.buildings[at].duplicate(true)
	moved.x = int(command.x)
	moved.y = int(command.y)
	moved.rotation = int(command.rotation)
	var spot := _spot_refusal(next, moved, id)
	if spot.code != "": return spot
	next.buildings[at] = moved
	next.house = home_of(next.buildings)
	return {"code": "", "detail": {}}

## SEN-C-800 why building `b` (a saved building) cannot be demolished ({code, detail}, code "" when it can), as the server's
## demolishRefusal: never the cottage (CANNOT_DEMOLISH); a type the rules no longer have (UNKNOWN_BUILDING). SEN-C-816: a
## shed with animals can go, its animals into the bag (C-800's HAS_ANIMALS gone). The scene reads it for the card's Demolish
## key too.
static func demolish_refusal(rule_set: Dictionary, b: Dictionary) -> Dictionary:
	if str(b.type) == HOME_BUILDING: return {"code": "CANNOT_DEMOLISH", "detail": {"building": int(b.id)}}
	if not rule_set.get("buildings", {}).get(str(b.type)) is Dictionary: return {"code": "UNKNOWN_BUILDING", "detail": {"building": str(b.type)}}
	return {"code": "", "detail": {}}

## What demolishing building `id` gives back (SEN-C-776, owner SEN-Q-1245 rule 8): a fifth of what building it again would
## cost on this parcel now (COINS for its coins, its materials by item; a fruit tree: a share of its sapling's price, SEN-Q-1296
## A), its drops laid by `now` and a fruit tree's ripe fruit, as {item: count} without zeros; {} for a building that is not there or whose type the rules no longer have.
## SEN-C-777: a processing building's goods done and the inputs of what it had not begun too (`jobs`; Processing.demolish_preview).
static func demolish_returns(rule_set: Dictionary, state: Dictionary, id: int, now: int, jobs := true) -> Dictionary:
	for b: Dictionary in buildings_of(state):
		if int(b.id) != id: continue
		var type := str(b.type)
		if not rule_set.get("buildings", {}).get(type) is Dictionary: return {}
		# SEN-C-795 (SEN-Q-1254 A ②): an upgraded livestock building also gives back a fifth of its upgrades.
		var refund := demolish_refund(rule_set, type, standing(state, type), int(b.get("level", 1)))
		if rule_set.buildings[type].get("sapling") is Dictionary:
			# SEN-C-800 (owner SEN-Q-1296 A): a fruit tree (no price of its own) gives back `demolish.sapling` of what its sapling
			# costs at Jasmine's once it is gone, coins only (the server's demolishBack).
			var without := state.duplicate()
			without.buildings = buildings_of(state).filter(func(x: Dictionary): return int(x.id) != id)
			var share := float(rule_set.get("economy", {}).get("demolish", {}).get("sapling", 0.0))
			refund = {"coins": _half_up(float(sapling_price(rule_set, without, type)) * share), "materials": {}}
		var back := {}
		if int(refund.coins) > 0: back[COINS] = int(refund.coins)
		for item: String in refund.materials: back[item] = int(refund.materials[item])
		for d: Dictionary in drops_in(state, id):
			if int(d.ready_at) <= now: back[d.item] = int(back.get(d.item, 0)) + int(d.amount)
		# SEN-C-800: a fruit tree's ripe fruit hanging on it comes too.
		var fruit = rule_set.buildings[type].get("fruit")
		if fruit is Dictionary and fruits_hanging(rule_set, b, now) > 0:
			back[fruit.item] = int(back.get(fruit.item, 0)) + fruits_hanging(rule_set, b, now) * int(fruit.amount)
		if jobs:
			var q: Dictionary = Processing.demolish_preview(b, now).gives
			for item: String in q: back[item] = int(back.get(item, 0)) + int(q[item])
		return back
	return {}

## SEN-C-800 (SEN-Q-1254 A): building `id`'s drops still on their way at `now`, lost when it is demolished, {item: count}.
## SEN-C-777: a processing building's item in hand too.
static func demolish_lost(state: Dictionary, id: int, now: int) -> Dictionary:
	var lost := {}
	for d: Dictionary in drops_in(state, id):
		if int(d.ready_at) > now: lost[d.item] = int(lost.get(d.item, 0)) + int(d.amount)
	for b: Dictionary in buildings_of(state):
		if int(b.id) != id: continue
		var hand: Dictionary = Processing.demolish_preview(b, now).lost
		for item: String in hand: lost[item] = int(lost.get(item, 0)) + int(hand[item])
	return lost

## SEN-C-800 whether `command` has save_layout's shape, as the server's parse: `moves` of {building, x, y, rotation} and
## `demolish` ids, at least one and at most MAX_BUILDINGS of each, every building once.
static func layout_shape(command: Dictionary) -> bool:
	if not command.get("moves") is Array or not command.get("demolish") is Array: return false
	var moves: Array = command.moves
	var gone: Array = command.demolish
	if moves.size() + gone.size() < 1 or moves.size() > MAX_BUILDINGS or gone.size() > MAX_BUILDINGS: return false
	var seen := {}
	for m in moves:
		if not m is Dictionary or not whole_in(m.get("building"), 1, MAX_ID) or not whole_in(m.get("x"), 0, MAX_COORD - 1) \
				or not whole_in(m.get("y"), 0, MAX_COORD - 1) or not whole_in(m.get("rotation"), 0, 3) or seen.has(int(m.building)):
			return false
		seen[int(m.building)] = true
	for id in gone:
		if not whole_in(id, 1, MAX_ID) or seen.has(int(id)): return false
		seen[int(id)] = true
	return true

## SEN-C-800 `save_layout` on `next` (the server's): every building there, the demolished ones demolishable; they go (their
## fifth and laid drops into the save, one after another; SEN-C-816: their animals into the bag, even one), the moved ones
## stand at their final spots, and then each moved one is checked against that final layout. {code, detail}, code "" when
## done; `next` is thrown away on a refusal.
static func _save_layout(rule_set: Dictionary, next: Dictionary, command: Dictionary, now: int) -> Dictionary:
	var ids: Array = command.moves.map(func(m): return int(m.building)) + command.demolish.map(func(id): return int(id))
	for id: int in ids:
		if _building_at(next, id) < 0: return {"code": "NO_BUILDING", "detail": {"building": id}}
	for id in command.demolish:
		var refusal := demolish_refusal(rule_set, next.buildings[_building_at(next, int(id))])
		if refusal.code != "": return refusal
	for id in command.demolish:
		# SEN-C-777: a processing building's queue first (its goods with their experience; server demolishJobs).
		var at := _building_at(next, int(id))
		if next.buildings[at].has("jobs"): Processing.demolish_jobs(rule_set, next, next.buildings[at], now)
		var back := demolish_returns(rule_set, next, int(id), now, false)
		for item: String in back:
			if item == COINS: next.coins = mini(MAX_COINS, int(next.coins) + int(back[item]))
			else: next.bag[item] = int(next.bag.get(item, 0)) + int(back[item])
		var gone: Dictionary = next.buildings[_building_at(next, int(id))]
		if gone.get("animals") is Array: _to_bag(next, str(gone.type), gone.animals)
		next.drops = next.get("drops", []).filter(func(d: Dictionary): return int(d.building) != int(id))
		next.buildings = next.buildings.filter(func(b: Dictionary): return int(b.id) != int(id))
	for m: Dictionary in command.moves:
		var b: Dictionary = next.buildings[_building_at(next, int(m.building))]
		b.x = int(m.x)
		b.y = int(m.y)
		b.rotation = int(m.rotation)
	for m: Dictionary in command.moves:
		var spot := _spot_refusal(next, next.buildings[_building_at(next, int(m.building))], int(m.building))
		if spot.code != "":
			spot.detail = (spot.detail as Dictionary).merged({"building": int(m.building)})
			return spot
	next.house = home_of(next.buildings)
	return {"code": "", "detail": {}}

## SEN-C-800 the edit mode's draft: `state` with each building of `moves` ({id: {x, y, rotation}}) at its new spot and those
## of `demolished` (ids) gone with their drops. A copy; `state` is not changed.
static func layout_draft(state: Dictionary, moves: Dictionary, demolished: Array) -> Dictionary:
	var out := state.duplicate()
	var buildings: Array = []
	for b: Dictionary in buildings_of(state):
		var id := int(b.id)
		if demolished.has(id): continue
		var c := b.duplicate(true)
		if moves.has(id):
			c.x = int(moves[id].x)
			c.y = int(moves[id].y)
			c.rotation = int(moves[id].rotation)
		buildings.append(c)
	out.buildings = buildings
	out.house = home_of(buildings)
	out.drops = state.get("drops", []).filter(func(d: Dictionary): return not demolished.has(int(d.building)))
	return out

## C-307: tilled cell `cell` counts as empty from `now` (the server's markIdle).
static func _mark_idle(state: Dictionary, cell: String, now: int) -> void:
	if not state.has("idle"): state.idle = {}
	state.idle[cell] = now

static func _take(bag: Dictionary, id: String, count := 1) -> void:
	bag[id] = int(bag[id]) - count
	if bag[id] <= 0: bag.erase(id)

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func whole_in(value: Variant, low: int, high: int) -> bool:
	return _number(value) and float(value) == floorf(float(value)) and float(value) >= low and float(value) <= high
