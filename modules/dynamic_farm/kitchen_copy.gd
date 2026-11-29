extends RefCounted
## Every player-visible word of the cottage kitchen (C-224) in one place, English (LOCK-23), for PM to finalise per
## SEN-C-45. Dish names are SEN-C-222's table ⑤ (SEN-Q-360) shortened where they passed LOCK-23's 18 characters;
## stage names its ⑤ (Pan-fried Fish: Sear → Fry → Crisp, C-224#9 ①); game names and the shell's words its §9.
## Icons for dishes are P0's dish icons until dish art comes (the nearest look; listed here, not in the rules).
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")

const DISHES := {
	"carrot_cake": "Carrot Cake", "egg_pancake": "Egg Pancake", "grilled_fish": "Grilled Fish", "herbal_tea": "Herbal Tea",
	"cabbage_potato_stew": "Cabbage Stew", "corn_cake": "Corn Cake", "creamy_carrot_soup": "Creamy Carrot Soup",
	"custard_roll": "Custard Roll", "fresh_fish_soup": "Fresh Fish Soup", "herb_roast_potatoes": "Herb Potatoes",
	"herb_grilled_fish": "Herb Grilled Fish", "pan_fried_fish": "Pan-fried Fish", "harvest_bake": "Harvest Bake",
	"pumpkin_pie": "Pumpkin Pie", "creamy_sea_bass_pot": "Sea Bass Pot",
}
const DISH_ICONS := {
	"carrot_cake": "dish_carrot_cake", "egg_pancake": "dish_veggie_plate", "grilled_fish": "dish_grilled_fish",
	"herbal_tea": "dish_fruit_tea", "cabbage_potato_stew": "dish_fisher_stew", "corn_cake": "dish_carp_cakes",
	"creamy_carrot_soup": "dish_rock_salt_soup", "custard_roll": "dish_fruit_platter", "fresh_fish_soup": "dish_fish_soup",
	"herb_roast_potatoes": "dish_salted_potatoes", "herb_grilled_fish": "dish_herb_grilled_fish",
	"pan_fried_fish": "dish_pan_fried_fish", "harvest_bake": "dish_harvest_roast", "pumpkin_pie": "dish_roast_veggies",
	"creamy_sea_bass_pot": "dish_bass_tomato_stew",
}
const GAMES := {"order": "Add in Order", "heat": "Heat Control", "chop": "Chop Rhythm"}
const STAGES := {"preheat": "Preheat", "fry": "Fry", "sear": "Sear", "grill": "Grill", "herb": "Herb", "crisp": "Crisp",
	"boil": "Boil", "steep": "Steep", "warm": "Warm", "spread": "Spread", "roll": "Roll"}
const HEATS := ["Off", "Low", "Med", "High"]
## Ingredients the rules name before their own cards bring them (C-231 crops, C-232 fish), and the stove's staples (the
## order game's steps and decoys, never taken from the bag).
const ITEMS := {
	"water": "Water", "oil": "Oil", "sugar": "Sugar", "salt": "Salt", "crop_wheat": "Wheat", "crop_potato": "Potato",
	"crop_cabbage": "Cabbage", "crop_corn": "Corn", "crop_pumpkin": "Pumpkin", "fish_crucian": "Crucian Carp",
	"fish_carp": "Carp", "fish_mullet": "Mullet", "fish_perch": "Perch", "fish_bass": "Largemouth Bass",
	"fish_mackerel": "Mackerel", "fish_seabass": "Sea Bass", "egg": "Egg", "milk": "Milk", "wild_herb": "Wild Herb",
	"crop_carrot": "Carrot",
}
## A recipe's any-of-a-group ingredient, as the A′ card and the Cookbook say it.
const GROUPS := {"common_fish": "Any common fish", "fine_fish": "Any fine fish", "vegetable": "Any vegetable"}
const QUALITY := ["Normal", "Good", "Perfect"]
## Ingredients with UI v3 item art the parcel's table does not map yet (Cabbage was P0's sprout, as unknown items are).
const ITEM_ART := {"crop_cabbage": "cabbage", "crop_corn": "corn", "crop_wheat": "wheat"}

const STOVE := "Stove"
const DOOR := "Farm"
const PLACE := "Cottage"
const COOKBOOK := "Cookbook"
const EXPERIMENT := "Experiment"
const COOK := "Cook"
const DONE := "Done!"
const MISS := "Miss"
const NOT_IN_RECIPE := "Not in recipe"
const SLIP := "Slip"
const STOP_TITLE := "Stop cooking?"
const STOP := "Stop"
const KEEP := "Keep cooking"
const UNKNOWN_DISH := "Unknown dish"
const STOVE_BUSY := "Stove busy"
const ADD_INGREDIENT := "Add an ingredient"
const LOCKED_RACK := "Spice Rack"
const LOCKED_WING := "Kitchen Wing"
## SEN-C-225 (the kitchen upgrades at Scott's, the warming cabinet), as PM finalised them on SEN-C-225#11 (C-45).
const KITCHEN_KEY := "Kitchen"
const UPGRADES_TITLE := "Kitchen Upgrades"
const UPGRADES := {"spice_rack": "Spice Rack", "warming_cabinet": "Warming Cabinet", "extension": "Kitchen Wing"}
## The effect line of each upgrade; the cabinet's count is the rules' `cabinet`.
const UPGRADE_EFFECTS := {"spice_rack": "+3 recipes · better dishes", "warming_cabinet": "Stores %d dishes", "extension": "2nd stove · +3 recipes"}
const BUY := "Buy"
const BUILT := "Built"
const COTTAGE_NEEDED := "Cottage needed"
const ADDED := "%s added"
const CABINET := "Warming Cabinet"
const CABINET_FULL := "Full"
const CABINET_TITLE := "Warming Cabinet %d/%d"
const CABINET_EMPTY := "No dishes yet"
const TAKE_ONE := "Take one"
## Where a dish went: the bag, or the warming cabinet (C-224's line, the cabinet's after it).
const IN_BAG := "Bag · %s ×%d"
const IN_CABINET := "Cabinet · %s ×%d"

## An upgrade's effect line (`Stores 6 dishes`: the rules' cabinet).
static func upgrade_effect(upgrade: String, cabinet: int) -> String:
	var line := str(UPGRADE_EFFECTS.get(upgrade, ""))
	return line % cabinet if line.contains("%d") else line

static func dish_name(recipe: String) -> String:
	return str(DISHES.get(recipe, recipe.capitalize()))

## An item's name: the parcel's own (ParcelItems) first, else this card's.
static func item_name(id: String) -> String:
	if id.begins_with("@"): return str(GROUPS.get(id.substr(1), id))
	if id.begins_with("dish_"):
		var base := id.trim_prefix("dish_").get_slice("@", 0)
		return dish_name(base)
	var own := ParcelItems.name_of(id)
	return own if own != "" else str(ITEMS.get(id, id.capitalize()))

static func dish_icon(recipe: String) -> Texture2D:
	return P0Logic.icon(str(DISH_ICONS.get(recipe, "dish_mystery")))

## An item's icon: dishes their recipe's, else the parcel's (ParcelItems, which falls back to P0's).
## The order game's tray needs every item to look its own (SEN-C-222 ② A1, V-839): crops the parcel has no art for yet
## take the UI v3 item art, salt P0's rock salt, oil and sugar are drawn here.
static func item_icon(id: String) -> Texture2D:
	if id.begins_with("dish_"): return dish_icon(id.trim_prefix("dish_").get_slice("@", 0))
	if id == "salt": return P0Logic.icon("rock_salt")
	if id == "oil": return oil_icon()
	if id == "sugar": return sugar_icon()
	if ITEM_ART.has(id):
		var art := UiArt.item(str(ITEM_ART[id]))
		if art != null: return art
	return ParcelItems.icon_of(id)

static var _oil: ImageTexture
static var _sugar: ImageTexture

## Oil: a golden drop (Water is P0's blue one) with a highlight and a thin dark-gold outline, until item art comes.
static func oil_icon() -> Texture2D:
	if _oil == null: _oil = _draw_icon(func(p: Vector2) -> Color:
		if not _in_drop(p, 0.0): return Color(0, 0, 0, 0)
		if not _in_drop(p, -0.04): return Color("9A6F17")
		var c := Color("E8B53C").lerp(Color("C98F1E"), clampf((p.x - 0.4) * 1.6, 0.0, 1.0))
		var hl := (p - Vector2(0.4, 0.62)).length()
		return c.lerp(Color("FFF3C8"), 0.85 * (1.0 - hl / 0.08)) if hl < 0.08 else c)
	return _oil

## Sugar: a white cube, its right and lower faces shaded, a thin grey outline, until item art comes.
static func sugar_icon() -> Texture2D:
	if _sugar == null: _sugar = _draw_icon(func(p: Vector2) -> Color:
		if not _in_box(p, 0.0): return Color(0, 0, 0, 0)
		if not _in_box(p, -0.04): return Color("7F8A96")
		if p.x > 0.64 and p.y > 0.32 + (p.x - 0.64): return Color("D5DCE4")
		if p.y > 0.64: return Color("E9EDF2")
		return Color("FDFDFE"))
	return _sugar

## A drop: a round bottom and a point on top, `grow` outward (negative shrinks), in the unit square (y down).
static func _in_drop(p: Vector2, grow: float) -> bool:
	var c := Vector2(0.5, 0.62)
	var r := 0.27 + grow
	if p.distance_to(c) <= r: return true
	var apex := 0.13 - grow * 1.6
	return p.y >= apex and p.y <= c.y and absf(p.x - 0.5) <= (p.y - apex) * 0.62

## A rounded square 0.6 across, `grow` outward.
static func _in_box(p: Vector2, grow: float) -> bool:
	var h := 0.3 + grow
	var q := Vector2(absf(p.x - 0.5), absf(p.y - 0.52)) - Vector2(h - 0.09, h - 0.09)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) <= 0.09

## 96 across, each pixel the mean of 3 × 3 samples of `shade` (the colour at a point of the unit square).
static func _draw_icon(shade: Callable) -> ImageTexture:
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var sum := Color(0, 0, 0, 0)
			for j in 3:
				for i in 3:
					var c: Color = shade.call(Vector2(x + (i + 0.5) / 3.0, y + (j + 0.5) / 3.0) / n)
					sum += Color(c.r * c.a, c.g * c.a, c.b * c.a, c.a)
			img.set_pixel(x, y, Color(sum.r / sum.a, sum.g / sum.a, sum.b / sum.a, sum.a / 9.0) if sum.a > 0.0 else Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

static func stage_name(stage: String) -> String:
	return str(STAGES.get(stage, stage.capitalize()))
