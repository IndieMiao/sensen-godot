extends RefCounted
## Eating a dish (C-224): what the Eat key says and sends, from the save the scene holds (the server decides; see
## ParcelKitchen.apply_command `eat`). Shared by the farm's bag and the cottage's (C-224: eat in the bag, as P0's
## dish card and bag did). Numbers are the owner's table (SEN-Q-342, SEN-C-223 §4.1): the tier and quality's Energy,
## the second of a dish that day half, from the third nothing, at most the day's cap and 50 over Max Energy.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const QUALITY_WORDS := ["Normal", "Good", "Perfect"]

## The Eat key for `item` now: {text, reason, gain, command}. Not a dish: {}. `reason` "" means it can be pressed;
## otherwise the key is greyed with it. P0's words (p0_kitchen_logic eat_state): `Eat · +N Energy`, `Energy full`,
## `Eat · no Energy today`. `cabinet`: the dish is the warming cabinet's (SEN-C-225), the command eats from there.
static func eat_state(rules: Dictionary, state: Dictionary, item: String, now: int, cabinet := false) -> Dictionary:
	var k: Dictionary = rules.get("kitchen", {})
	var dish := Kitchen.parse_dish(item)
	if k.is_empty() or dish.is_empty() or not k.recipes.has(dish.recipe): return {}
	var probe := state.duplicate(true)
	var e := ParcelFarm.settle_energy(rules, probe, now)
	var top := ParcelFarm.max_energy(rules, probe)
	var day := ParcelFarm.day_key(rules, now)
	var command := {"type": "eat", "item": item}
	if cabinet: command.from = "cabinet"
	if int(e.value) >= top: return {"text": "Eat", "reason": "Energy full", "gain": 0, "command": command}
	var value := Kitchen.meal_value(k, probe, item, day)
	var left := Kitchen.meal_cap(k, probe) - Kitchen.eaten_today(probe, day)
	var counted := maxi(0, mini(value, left))
	var gain := maxi(0, mini(counted, top + int(k.meals.over_max) - int(e.value)))
	if gain <= 0: return {"text": "Eat · no Energy today", "reason": "", "gain": 0, "command": command}
	return {"text": "Eat · +%d Energy" % gain, "reason": "", "gain": gain, "command": command}

## A dish's line in a bag: its name with its quality (`Carrot Cake · Perfect`), "" for anything else.
static func dish_line(item: String, name: String) -> String:
	var dish := Kitchen.parse_dish(item)
	if dish.is_empty(): return ""
	return "%s · %s" % [name, QUALITY_WORDS[int(dish.quality)]]
