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
static func item_icon(id: String) -> Texture2D:
	if id.begins_with("dish_"): return dish_icon(id.trim_prefix("dish_").get_slice("@", 0))
	if id == "salt": return P0Logic.icon("rock_salt")
	return ParcelItems.icon_of(id)

static func stage_name(stage: String) -> String:
	return str(STAGES.get(stage, stage.capitalize()))
