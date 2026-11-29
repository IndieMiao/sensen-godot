extends "res://tools/dev/dynamic_farm/trade_loop_qa.gd"
## Emulator QA entry for the kitchen upgrades (SEN-C-225), on the trading loop's stand-in for the map (trade_loop_qa.gd):
## the Washington Square room (Scott's `Kitchen` key) and the player's own parcel on one device save. On first start the
## parcel is saved as the kitchen entry saves it (kitchen_loop_qa.gd: core cleared, the cottage standing near the arrival),
## at Lv3 with 6,800 coins, 104 Timber and 83 Stone: the three upgrades (SEN-C-223 table 4.3: 5,300, 70, 55) and Lv4 and
## Lv5 at Scott's (1,600, 34, 28), 100 coins short at the end so the wing's key reads `Need 100 more coins` until the ten
## eggs are sold at Jasmine's; at Lv3 the cabinet's and the wing's keys read their level. Also what a spice-rack dish
## (Herb Potatoes: 2 potatoes, a Wild Herb), a wing dish (Harvest Bake: a pumpkin, corn, a potato) and two Carrot Cakes
## take, at 120 Energy. A recording: Enter my farm → the cottage (the hearth, one burner, the rack and wing dishes
## locked) → back → Washington Square → Scott → Kitchen (the grey keys) → Buy the rack → Upgrade Farm twice → Buy the
## cabinet → the wing short of coins → sell the eggs → Buy the wing → Enter my farm → the cottage again (the range with two
## burners, the rack, the warming cabinet), cook on both burners, the dishes go into the cabinet, eat and take one from it;
## restart the app and the kitchen is as bought. With GATHER_QA_COOK_AUTOPLAY the rounds play themselves. Staged only by
## gather_qa_apk.sh with GATHER_QA_ENTRY=upgrades; never the main scene of a delivered package.
const KitchenLoop = preload("res://tools/dev/dynamic_farm/kitchen_loop_qa.gd")
const UPGRADE_BAG := {"hoe_starter": 1, "pail": 1, "wood": 104, "stone": 83, "egg": 10, "crop_potato": 3, "wild_herb": 3,
	"crop_pumpkin": 1, "crop_corn": 1, "crop_carrot": 4}

func start_save() -> Dictionary:
	var kitchen_entry: Node = KitchenLoop.new()
	var save: Dictionary = kitchen_entry.start_save(farm)
	kitchen_entry.free()
	save.bag = UPGRADE_BAG.duplicate()
	save.level = 3
	save.coins = 6800
	return save

func status(f: Dictionary) -> String:
	var bag: Dictionary = f.get("bag", {})
	var built: Array = f.get("kitchen", {}).get("upgrades", {}).keys()
	return "QA · Lv%d · %d coins · %d Timber · %d Stone · %d of 3 built" % [ParcelFarm.farm_level(f), int(f.get("coins", 0)),
		int(bag.get("wood", 0)), int(bag.get("stone", 0)), built.size()]
