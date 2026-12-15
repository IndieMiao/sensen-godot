extends RefCounted
## SEN-C-641 (C-640 design v3, owner SEN-Q-992: LOCK-12's re-review): the bag's Items page has a second row of tabs,
## `All · Seeds · Materials · Fish`, each a filter of the same bag (no capacity, no item changes). The farm's bag
## (ParcelFarming) and the cottage's (parcel_cottage, the same Items page) share these rules and the row (UiSubTabs).
## Sorting reads only the rules' data (C-640 §3), so a new crop, fish or gathered item sorts itself:
##   tools      the till tool, the pail, every fishing rod — on All only, first, in that order
##   Seeds      every crop's seed (rules.crops[*].seed)
##   Materials  every outer gathering's item (Gather.rules().sources[*].item), every yard clearing's drop
##              (rules.economy.clear_drops[*].item) and every building material (rules.buildings[*].materials): Timber,
##              Stone, Wild Herb
##   Fish       every fish the pier gives (rules.fishing.fish's keys)
## Anything else (crops, egg / milk / wool, dishes, the Coffee, baits) is on All only, in the bag's order. One item is on
## one category page at most (first match in Seeds, Materials, Fish, Goods); All always has it.
## SEN-C-777 (LOCK-12 re-review SEN-Q-1231: a page for processed goods): a fifth tab, `Goods`, every processing recipe's item
## (rules.processing.recipes' keys); the workbench's tools and fish traps (crafts with an `nth`) join the tools on All; what the
## workbench takes that Jasmine sells (the copper and iron ingots) is Materials; pea bait stays on All only, as the baits.
## SEN-C-780 (batch 7, LOCK-12 scope on SEN-C-780#5): the rare materials (rules.rare.items) are Materials, but the gold seed,
## the golden pumpkin's seed, stays on Seeds (first match); what the workbench makes again and again for selling (a craft
## with a sell price and no `nth`: the amber lamp, bell chime, pearl hairpin) is Goods.
## SEN-C-816 (design SEN-C-784 v5, owner SEN-Q-1283: LOCK-12 reconsidered): a sixth page after Goods, `Animals`, not a filter
## of the items but the bag's animals and this parcel's houses (bag_animals_page.gd); the item slots hide while it shows.
const Gather = preload("res://modules/dynamic_farm/parcel_gather.gd")

## The pages' words (copy per SEN-C-45, C-641#2: just these four words) and each category page's empty line (C-640 §5).
const ALL := "All"
const SEEDS := "Seeds"
const MATERIALS := "Materials"
const FISH := "Fish"
const GOODS := "Goods"
const ANIMALS := "Animals"
const PAGES := [ALL, SEEDS, MATERIALS, FISH, GOODS, ANIMALS]
const EMPTY := {SEEDS: "No seeds", MATERIALS: "No materials", FISH: "No fish", GOODS: "No goods"}

## {tools: [ids], Seeds: [ids], Materials: [ids], Fish: [ids], Goods: [ids]} from `rules` (ParcelFarm.rules()) and `gather`
## (Gather.rules(), its `sources`; null: Gather.rules()).
static func categories(rules: Dictionary, gather: Variant = null) -> Dictionary:
	if not gather is Dictionary: gather = Gather.rules()
	var tools := []
	for id in [rules.get("till_tool", ""), rules.get("watering", {}).get("pail", "")]:
		if id is String and not id.is_empty() and not tools.has(id): tools.append(id)
	var fishing: Dictionary = rules.get("fishing", {})
	for rod in fishing.get("rods", []):
		if rod is Dictionary and rod.get("id") is String and not tools.has(rod.id): tools.append(rod.id)
	var processing: Dictionary = rules.get("processing", {})
	var crafts: Dictionary = processing.get("crafts", {})
	for id: String in crafts:
		var item := str(crafts[id].get("item", id))
		if crafts[id].has("nth") and not tools.has(item): tools.append(item)
	var seeds := []
	for crop in rules.get("crops", {}).values():
		if crop is Dictionary and crop.get("seed") is String and not seeds.has(crop.seed): seeds.append(crop.seed)
	var materials := []
	var add := func(id) -> void: if id is String and not id.is_empty() and not materials.has(id): materials.append(id)
	for source in gather.get("sources", {}).values():
		if source is Dictionary: add.call(source.get("item"))
	for drop in rules.get("economy", {}).get("clear_drops", {}).values():
		if drop is Dictionary: add.call(drop.get("item"))
	for building in rules.get("buildings", {}).values():
		if building is Dictionary and building.get("materials") is Dictionary:
			for id in building.materials: add.call(id)
	var shelf: Dictionary = rules.get("economy", {}).get("buy_prices", {})
	for c in crafts.values():
		for id in c.get("items", {}): if shelf.has(id): add.call(id)
	for id in rules.get("rare", {}).get("items", {}).values(): add.call(id)
	var fish := []
	for id in fishing.get("fish", {}): if id is String: fish.append(id)
	var goods := []
	for id in processing.get("recipes", {}): if id is String: goods.append(id)
	var prices: Dictionary = rules.get("economy", {}).get("sell_prices", {})
	for id: String in crafts:
		var item := str(crafts[id].get("item", id))
		if not crafts[id].has("nth") and prices.has(item) and not goods.has(item): goods.append(item)
	return {"tools": tools, SEEDS: seeds, MATERIALS: materials.filter(func(id): return not seeds.has(id)),
		FISH: fish.filter(func(id): return not seeds.has(id) and not materials.has(id)),
		GOODS: goods.filter(func(id): return not seeds.has(id) and not materials.has(id) and not fish.has(id))}

## The ids page `page` shows of `ids` (the bag's Items, in the bag's order, no blueprints): All has the tools first (in
## the categories' order), then the rest as they were; a category page only its own, in the bag's order.
static func page_ids(cats: Dictionary, ids: Array, page: String) -> Array:
	if page == ALL or not cats.has(page):
		var tools: Array = (cats.get("tools", []) as Array).filter(func(id): return ids.has(id))
		return tools + ids.filter(func(id): return not tools.has(id))
	var own: Array = cats[page]
	return ids.filter(func(id): return own.has(id))

## C-640 §2.1 (V-2228): one opening's slot count is All's — at least `min_slots`, All's items rounded up to whole rows —
## so a category page has its items from the top and empty slots down to All's last row: the panel, the band and the
## sub-tab row stay where they are as the pages change.
static func slot_count(all_count: int, columns: int, min_slots: int) -> int:
	return maxi(min_slots, ceili(float(all_count) / columns) * columns)

## The page the bag opens on (C-640 §4): Seeds from the quick bar's Seeds end (`focus` a seed), else All. SEN-C-816
## (C-784 §2): with nothing to focus and animals new in the bag (`animals_new`), Animals.
static func page_for(cats: Dictionary, focus: String, animals_new := false) -> String:
	if focus.is_empty() and animals_new: return ANIMALS
	return SEEDS if not focus.is_empty() and (cats.get(SEEDS, []) as Array).has(focus) else ALL
