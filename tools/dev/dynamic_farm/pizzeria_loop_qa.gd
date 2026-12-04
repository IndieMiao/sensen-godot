extends Control
## Emulator QA entry for the North Beach Pizzeria (C-438): a plain stand-in for the map with one key that opens the
## pizzeria (parcel_pizzeria.tscn) through AppRouter as the map's Go does, on the device save (`sensen/dynamic_farm/
## local_farm_save`) of the QA parcel (`sensen/dynamic_farm/qa_parcel`), first saved at farm Lv2. Inside: walk, tap the
## pizzaiolo or his counter for the greeting and Work, the door or Back returns here. No map, server, account or network.
## Staged only by tools/dev/dynamic_farm/gather_qa_apk.sh with GATHER_QA_ENTRY=pizza; never the main scene of a delivered package.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const LoadingLayer = preload("res://modules/ui/loading_overlay.gd")
const ROOM := "res://scenes/dynamic_farm/parcel_pizzeria.tscn"
const PARCEL_SETTING := "sensen/dynamic_farm/qa_parcel"

var farm := {}

func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("E7F0DF")   # the map's occlusion colour
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var path := str(ProjectSettings.get_setting(PARCEL_SETTING, ""))
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if not path.is_empty() else null
	if not raw is Dictionary:
		push_error("QA parcel missing: " + path)
		return
	farm = raw
	var store := LocalStore.new(str(farm.block_id))
	if not FileAccess.file_exists(store._path):
		store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
			"welcomed_at": int(Time.get_unix_time_from_system() * 1000.0), "level": 2}), 1)
	var key := UiCommandButton.new("North Beach Pizzeria")
	key.name = "Pizzeria"
	key.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	key.custom_minimum_size = Vector2(280, 0)
	key.position = Vector2(-140, -24)
	key.activated.connect(_open)
	add_child(key)

func _open() -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router == null: return
	var block := str(farm.block_id)
	await router.open_instance(ROOM, {"store": LocalStore.new(block), "parcel_id": block, LoadingLayer.ENGLISH_UI: true})

func suspend() -> void:
	hide()

func resume() -> void:
	show()
