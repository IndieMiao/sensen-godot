extends "res://tools/dev/dynamic_farm/trade_loop_qa.gd"
## Emulator QA entry for the Request Board's fish and dish requests (C-237), on the trading loop's stand-in for the map
## (trade_loop_qa.gd): the Washington Square room (the Request Board on the left wall) and the player's own parcel on one
## device save. On first start the parcel is saved as a farm that fishes and cooks — 5 fish landed and 5 dishes cooked,
## the last of each just now (`fishing.landed_at`, `kitchen.cooked_at`) — with 4 common fish and a perch, a Normal Herbal
## Tea, a Good Carrot Cake and a Custard Roll in the bag, and its board holds a fish request (3 common fish) and a dish
## request (2 tier-1 dishes) drawn now: a QA preset, as the rules draw them for such a farm; the draws after a delivery
## are the rules' own. Staged only by gather_qa_apk.sh with GATHER_QA_ENTRY=catch.
const CATCH_BAG := {"hoe_starter": 1, "fish_crucian": 1, "fish_carp": 2, "fish_mullet": 1, "fish_perch": 1, "dish_herbal_tea": 1,
	"dish_carrot_cake@good": 1, "dish_custard_roll": 1}

func start_save() -> Dictionary:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	return {"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": CATCH_BAG, "welcomed_at": now,
		"fishing": {"cast": null, "casts": 6, "caught": {"fish_crucian": 2, "fish_carp": 2, "fish_perch": 1}, "landed_at": now,
			"gifted_at": now, "bought": {"day": null, "counts": {}}, "last": null},
		"kitchen": {"pots": [], "upgrades": {}, "cook_seq": 5, "meals": {"day": null, "energy": 0, "eaten": {}}, "cooked": 5, "cooked_at": now},
		"board": {"slots": [
			{"req": {"id": 1, "template": "fresh_catch", "item": "@common_fish", "qty": 3, "bonus": 10, "drawn_at": now, "status": "open"}, "refill_at": now},
			{"req": {"id": 2, "template": "home_cooking", "item": "@dish_tier_1", "qty": 2, "bonus": 20, "drawn_at": now, "status": "open"}, "refill_at": now},
		], "seq": 2, "day": null, "done_today": 0, "bonus_today": 0}}

func status(f: Dictionary) -> String:
	var bag: Dictionary = f.get("bag", {})
	var fish := 0
	var dishes := 0
	for id: String in bag:
		if id.begins_with("fish_"): fish += int(bag[id])
		elif id.begins_with("dish_"): dishes += int(bag[id])
	return "QA · %d coins · %d fish · %d dishes · %d done" % [int(f.get("coins", 0)), fish, dishes, int(f.get("requests_done", 0))]
