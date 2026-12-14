extends RefCounted
## Names and icons of the parcel farm's items (C-59). The main farm's names are reused read-only (P0 content); only
## the parcel's own blueprints, which the main farm does not have, are named here. Icons are the UI v3 item art (C-86,
## Q-155; C-105) where it has the item; the blueprints keep the existing recipe-card icon, anything else P0's icon.
## C-151: the well's blueprint is named as the cottage's; the pail (水桶, SEN-C-151) shows P0's Water icon.
## C-181: the barn's blueprint as the others; milk is drawn here like the egg until item art comes.
## C-182: the sheep pen's blueprint likewise; wool is drawn here too (a fleece) until item art comes.
## C-231: the five 0.4.7 crops and their seeds (P0 has no wheat; plain names until PM's C-45 final). Their produce shows
## C-230's v3 item art; a seed shows P0's seed art where P0 has one (potato, pumpkin), else its crop's art.
## C-232: the pier's fish, rods and baits are P0's, names and icons (assets/p0/icons/fish_*.svg, rod_*.svg, bait_*.svg).
## C-309: the four 0.4.8 crops and their seeds keep P0's names (P0 content's crop_pineapple etc.; PM's C-45 final).
## C-346: their produce and seeds show C-333's v3 item art (icon_item_<crop> / icon_item_seed_<crop>, owner SEN-Q-493).
## SEN-C-681: the egg, milk and wool, and the wheat, potato, cabbage, corn and pumpkin seeds show SEN-C-680's v3 item
## art (icon_item_egg … icon_item_seed_pumpkin; design review V-2453): the drawn stand-ins are gone, and no seed shares its
## crop's picture any more.
## SEN-C-629: Jasmine's Coffee (`drink_coffee`, SEN-C-628) is named `Coffee` (P0's name, PM's final SEN-C-627#42) and shows
## SEN-C-627's new v3 item art (icon_item_coffee), not P0's alias to the fruit tea.
## C-649: the till tool (`hoe_starter`, the id kept for saves) is the spade the player digs with since C-635 (owner
## SEN-Q-990): named `Starter Spade` here (PM, SEN-C-45), over P0's `Starter Hoe`, and drawn from C-635's Spade.glb.
## SEN-C-775 (batch 2): the twelve new crops and their seeds, the three fruits and their saplings, named plainly until PM
## finalises them (C-45); their icons are P0's nearest crop art (ICONS) until item art comes, the rest P0's sprout.
const NAMES := {"hoe_starter": "Starter Spade", "blueprint_cottage": "Cottage Blueprint", "blueprint_coop": "Coop Blueprint", "blueprint_well": "Well Blueprint",
	"blueprint_barn": "Barn Blueprint", "blueprint_sheep_pen": "Sheep Pen Blueprint", "pail": "Pail", "egg": "Egg", "milk": "Milk",
	"wool": "Wool", "crop_wheat": "Wheat", "seed_wheat": "Wheat Seeds", "crop_potato": "Potato", "seed_potato": "Potato Seeds",
	"crop_cabbage": "Cabbage", "seed_cabbage": "Cabbage Seeds", "crop_corn": "Corn", "seed_corn": "Corn Seeds",
	"crop_pumpkin": "Pumpkin", "seed_pumpkin": "Pumpkin Seeds", "crop_pineapple": "Pineapple", "seed_pineapple": "Pineapple Seeds",
	"crop_sweet_potato": "Sweet Potato", "seed_sweet_potato": "Sweet Potato Seeds", "crop_strawberry": "Strawberry",
	"seed_strawberry": "Strawberry Seeds", "crop_melon": "Melon", "seed_melon": "Melon Seeds", "drink_coffee": "Coffee",
	# SEN-C-754: goods the farm levels ask for that later batches make (C-748 §4); names until PM finalises them (C-45).
	"beet_sugar": "Beet Sugar", "lettuce_salad": "Lettuce Salad", "bread": "Bread", "lemon_jam": "Lemon Jam", "ketchup": "Ketchup",
	"honey": "Honey", "cheese": "Cheese", "cotton_cloth": "Cotton Cloth", "duck_egg": "Duck Egg", "tea_cake": "Tea Cake",
	"raisins": "Raisins", "crab": "Crab", "goat_milk": "Goat Milk", "apple_juice": "Apple Juice", "guacamole": "Guacamole", "honey_cake": "Honey Cake",
	"alpaca_wool": "Alpaca Wool", "juice": "Juice",
	"crop_pea": "Pea", "seed_pea": "Pea Seeds", "crop_lettuce": "Lettuce", "seed_lettuce": "Lettuce Seeds", "crop_beet": "Beet",
	"seed_beet": "Beet Seeds", "crop_tomato": "Tomato", "seed_tomato": "Tomato Seeds", "crop_soybean": "Soybean", "seed_soybean": "Soybean Seeds",
	"crop_onion": "Onion", "seed_onion": "Onion Seeds", "crop_cotton": "Cotton", "seed_cotton": "Cotton Seeds", "crop_grape": "Grape",
	"seed_grape": "Grape Seeds", "crop_chili": "Chili", "seed_chili": "Chili Seeds", "crop_tea": "Tea Leaf", "seed_tea": "Tea Seeds",
	"crop_sunflower": "Sunflower", "seed_sunflower": "Sunflower Seeds", "crop_artichoke": "Artichoke", "seed_artichoke": "Artichoke Seeds",
	"fruit_lemon": "Lemon", "fruit_apple": "Apple", "fruit_avocado": "Avocado", "sapling_lemon": "Lemon Sapling",
	"sapling_apple": "Apple Sapling", "sapling_avocado": "Avocado Sapling"}
const ICONS := {"blueprint_cottage": "recipe_card", "blueprint_coop": "recipe_card", "blueprint_well": "recipe_card",
	"blueprint_barn": "recipe_card", "blueprint_sheep_pen": "recipe_card", "pail": "water",
	"crop_pea": "crop_pea_shoots", "seed_pea": "seed_pea_shoots", "crop_onion": "crop_scallion", "seed_onion": "seed_scallion",
	"seed_grape": "crop_grape", "crop_tea": "crop_herb", "seed_tea": "seed_herb", "crop_artichoke": "crop_bok_choy",
	"seed_artichoke": "seed_bok_choy", "fruit_lemon": "crop_citrus", "fruit_apple": "crop_apple", "sapling_lemon": "crop_citrus",
	"sapling_apple": "crop_apple"}
## Parcel item → UiArt item art. The till tool is the spade (C-649: icon_item_spade, rendered from Spade.glb by
## tools/ui/render_item_icon.gd); the wild herb (picked from the flowers) is the chamomile.
const ART := {"crop_carrot": "carrot", "seed_carrot": "seed_carrot", "wood": "wood", "stone": "stone",
	"wild_herb": "chamomile", "hoe_starter": "spade", "crop_wheat": "wheat", "crop_potato": "potato", "crop_cabbage": "cabbage",
	"crop_corn": "corn", "crop_pumpkin": "pumpkin", "seed_wheat": "seed_wheat", "seed_potato": "seed_potato",
	"seed_cabbage": "seed_cabbage", "seed_corn": "seed_corn", "seed_pumpkin": "seed_pumpkin", "egg": "egg", "milk": "milk", "wool": "wool",
	"crop_pineapple": "pineapple", "crop_sweet_potato": "sweet_potato", "crop_strawberry": "strawberry", "crop_melon": "melon",
	"seed_pineapple": "seed_pineapple", "seed_sweet_potato": "seed_sweet_potato", "seed_strawberry": "seed_strawberry",
	"seed_melon": "seed_melon", "drink_coffee": "coffee",
	# SEN-C-779: the lines' crab and raisins (SEN-C-820 D-2240, design review V-2857).
	"crab": "crab", "raisins": "raisins"}
## The bags' fixed lead: the tools first (C-151: the pail beside the hoe), then seeds and crops (C-231: the 0.4.7 crops in
## their level order; C-309: the 0.4.8 crops after them, likewise). The farm's bag and the cottage's both start with these (C-262).
## SEN-C-775: the batch-2 seeds and crops after them, in their Farming order.
const BAG_LEAD := ["hoe_starter", "pail", "seed_carrot", "seed_wheat", "seed_potato", "seed_cabbage", "seed_corn", "seed_pumpkin",
	"seed_pineapple", "seed_sweet_potato", "seed_strawberry", "seed_melon",
	"seed_pea", "seed_lettuce", "seed_beet", "seed_tomato", "seed_soybean", "seed_onion", "seed_cotton", "seed_grape", "seed_chili",
	"seed_tea", "seed_sunflower", "seed_artichoke",
	"crop_carrot", "crop_wheat", "crop_potato", "crop_cabbage", "crop_corn", "crop_pumpkin",
	"crop_pineapple", "crop_sweet_potato", "crop_strawberry", "crop_melon",
	"crop_pea", "crop_lettuce", "crop_beet", "crop_tomato", "crop_soybean", "crop_onion", "crop_cotton", "crop_grape", "crop_chili",
	"crop_tea", "crop_sunflower", "crop_artichoke"]

static var _names := {}
## C-262: the bag's other items in the order they came into it on this device (see bag_order).
static var _came: Array = []

## The bag's items in the bag panels' order, the farm's and the cottage's alike (C-262): BAG_LEAD's first, then the rest
## in the order they came into the bag. A reply's bag comes back with its keys sorted (the server's JSONB, the local
## stand-in's JSON), so that order is remembered here, not read from the dictionary: eating a dish no longer moves the
## others. An item used up and gained again goes to the end. Only items with a count above 0.
static func bag_order(bag: Dictionary) -> Array:
	var came: Array = _came.filter(func(id): return int(bag.get(id, 0)) > 0)
	for id in bag:
		if id is String and int(bag[id]) > 0 and not came.has(id): came.append(id)
	_came = came
	var out: Array = BAG_LEAD.filter(func(id): return int(bag.get(id, 0)) > 0)
	for id in came: if not BAG_LEAD.has(id): out.append(id)
	return out

## Tests: forget the remembered order (a new save starts from its dictionary's order).
static func forget_bag_order() -> void:
	_came = []

## The item's display name, or "" for an id nothing names.
static func name_of(id: String) -> String:
	if NAMES.has(id): return NAMES[id]
	if _names.is_empty(): _names = _content_names()
	return str(_names.get(id, ""))

## C-358: an item's name as the farm's bag names it: `names` (the farm's table, ParcelFarming.item_names: P0's content,
## the parcel's own, the kitchen's dishes) first, else name_of. The farm and the cottage's blueprint page both use it.
static func display_name(names: Dictionary, id: String) -> String:
	return str(names.get(id, name_of(id)))

static func icon_of(id: String) -> Texture2D:
	if ART.has(id):
		var art := UiArt.item(str(ART[id]))
		if art != null: return art
	return P0Logic.icon(str(ICONS.get(id, id)))

static func _content_names() -> Dictionary:
	var content := P0Logic.content()
	var names := {}
	# C-232: the pier's fish, rods and baits keep their P0 names (P0's fish table and fish_p1's Sea Bass, its rods
	# and fishing_p1's Carbon Rod, its goods: `Worm Bait`, `Spinner Lure`).
	for fish: Dictionary in content.get("fish", []): names[str(fish.get("id", ""))] = str(fish.get("name", ""))
	for rod: Dictionary in content.get("fishing", {}).get("rods", []): names[str(rod.get("id", ""))] = str(rod.get("name", ""))
	for id: String in content.get("goods", {}):
		if id.begins_with("bait_"): names[id] = str(content.goods[id].get("name", ""))
	# SEN-C-641 (C-640 §8 ①): the drinks keep their P0 names too (Jasmine's `drink_coffee`: `Coffee`).
	var drinks = content.get("drinks", {}).get("items", {})
	if drinks is Dictionary:
		for id: String in drinks: names[id] = str(drinks[id].get("name", ""))
	for crop: Dictionary in content.get("crops", []):
		names[str(crop.get("id", ""))] = str(crop.get("name", ""))
		names[str(crop.get("seed", ""))] = str(crop.get("seed_name", ""))
	names.merge(content.get("tools", {}).get("names", {}))
	for id: String in content.get("materials", {}):
		names[id] = str(content.materials[id].get("name", ""))
	names.erase("")
	return names
