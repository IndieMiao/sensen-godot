extends "res://tools/dev/dynamic_farm/kitchen_upgrade_loop_qa.gd"
## Emulator QA entry for the cottage's camera (SEN-C-271): the kitchen upgrades entry (kitchen_upgrade_loop_qa.gd) with
## all three upgrades already built and two dishes in the warming cabinet, so a 1080×2400 recording goes straight in:
## Enter my farm → the cottage's door → the opening shot shows the warming cabinet's button with the player at the door →
## tap it, the player walks there and the sheet opens with the camera on the cabinet → close it, the camera follows again.
## Staged only by gather_qa_apk.sh with GATHER_QA_ENTRY=kitchenbuilt; never the main scene of a delivered package.
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")

func start_save() -> Dictionary:
	var save: Dictionary = super()
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var kitchen: Dictionary = save.get("kitchen", {})
	kitchen.upgrades = {"spice_rack": now, "warming_cabinet": now, "extension": now}
	kitchen.cabinet = {"dish_carrot_cake@good": 1, "dish_herbal_tea": 1}
	save.kitchen = kitchen
	return save

func status(f: Dictionary) -> String:
	return "QA · kitchen built · %d in the cabinet" % Kitchen.cabinet_count(f)
