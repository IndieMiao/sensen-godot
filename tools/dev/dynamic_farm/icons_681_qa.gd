extends "res://tools/dev/dynamic_farm/kitchen_loop_qa.gd"
## Emulator QA entry for SEN-C-681 (SEN-C-680's icons in the game): the kitchen entry (kitchen_loop_qa.gd: the cottage
## standing, what Carrot Cake, Herbal Tea and Cabbage Stew take) with a bag that shows every new icon — the egg, milk and
## wool, the ten seeds beside their crops, and a few dishes (Pan-fried Fish and Herb Potatoes, the two darkest, among
## them). With `user://icons_681_friends` on the device (adb shell run-as … touch files/icons_681_friends, or the
## custom user dir's equivalent) it opens Washington Square instead, on a stand-in room with four others, one in each
## friend state (Leo a friend, Mia asking, Ana asked, Kim nobody), and opens the people drawer: the four FriendIcons.
## Nothing reaches a server. Staged only by gather_qa_apk.sh with GATHER_QA_ENTRY=icons; never a delivered package's
## main scene.
const Friends = preload("res://modules/dynamic_farm/parcel_friends.gd")
const FriendsApi = preload("res://modules/dynamic_farm/parcel_friends_api.gd")
const Link = preload("res://modules/dynamic_farm/parcel_social_link.gd")
const FRIENDS_FLAG := "user://icons_681_friends"
const ICONS_BAG := {"hoe_starter": 1, "pail": 1,
	"seed_carrot": 2, "seed_wheat": 2, "seed_potato": 2, "seed_cabbage": 2, "seed_corn": 2, "seed_pumpkin": 2,
	"seed_pineapple": 2, "seed_sweet_potato": 2, "seed_strawberry": 2, "seed_melon": 2,
	"crop_carrot": 6, "crop_wheat": 2, "crop_potato": 2, "crop_cabbage": 2, "crop_corn": 2, "crop_pumpkin": 2,
	"crop_pineapple": 1, "crop_sweet_potato": 1, "crop_strawberry": 1, "crop_melon": 1,
	"egg": 3, "milk": 2, "wool": 2, "wild_herb": 6,
	"dish_pan_fried_fish": 1, "dish_herb_roast_potatoes": 1, "dish_carrot_cake@good": 1, "dish_herbal_tea": 1,
	"dish_pumpkin_pie": 1, "dish_creamy_sea_bass_pot": 1}

class FakeAccount extends RefCounted:
	var user_id := "qa681"
	var token := "qa681"
	func signed_in() -> bool: return true

class FakeNet extends Node:
	var account := FakeAccount.new()
	var client = null

## The room as the server would be: what the scene sends is kept, nothing is opened.
class Room extends P0Online:
	func _init() -> void:
		transport = func(_m: Dictionary) -> void: pass
	func _connect() -> void: _reset()

func start_save(farm: Dictionary) -> Dictionary:
	var save := super(farm)
	save.bag = ICONS_BAG.duplicate()
	return save

func _ready() -> void:
	if not FileAccess.file_exists(FRIENDS_FLAG):
		super()
		return
	UiMotion.reduced = bool(ProjectSettings.get_setting(REDUCED_SETTING, false))
	_friends_room()

func _friends_room() -> void:
	var path := str(ProjectSettings.get_setting(PARCEL_SETTING, ""))
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if not path.is_empty() else null
	if not raw is Dictionary:
		push_error("QA parcel missing: " + path)
		return
	var store := LocalStore.new(str(raw.block_id))
	if not FileAccess.file_exists(store._path): store._save(ParcelFarm.normalize(start_save(raw)), 1)
	# The friends service the room's layer finds (Friends.service(): the node under Net), on a scripted server.
	var lists := {"friends": [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 5}],
		"incoming": [{"handle": "bbbb2222bbbb2222", "name": "Mia", "at": 7}],
		"outgoing": [{"handle": "cccc3333cccc3333", "name": "Ana", "at": 9}], "max_friends": 200}
	var f: Node = Friends.new()
	f.name = Friends.NODE_NAME
	f.net = FakeNet.new()
	f.social = Link.new()
	f.social.name = "Social"
	f.social.transport = func(_m: Dictionary) -> void: pass
	f.api = FriendsApi.new()
	f.api.request = func(_method: String, _path: String, _body) -> Dictionary:
		return {"ok": true, "status": 200, "json": {"ok": true, "friends": lists.friends, "incoming": lists.incoming,
			"outgoing": lists.outgoing, "max_friends": 200}}
	var net := get_node_or_null("/root/Net")
	var old := net.get_node_or_null(Friends.NODE_NAME) if net != null else null
	if old != null: old.free()
	(net if net != null else self).add_child(f)
	var square: Node3D = (load("res://scenes/dynamic_farm/parcel_outpost.tscn") as PackedScene).instantiate()
	square.setup({"store": store, "parcel_id": str(raw.block_id), "met_path": "user://icons_681_met.json"})
	add_child(square)
	for i in 600:
		if square.get("safety") != null or square.get("_hud_root") != null: break
		await get_tree().process_frame
	for i in 30: await get_tree().process_frame
	var o := Room.new()
	square.attach_room(o)
	o._message(JSON.stringify({"t": "joined", "outpost": "df-post:washington_square", "room": 1, "capacity": 12, "rejoined": false,
		"self": 1, "epoch": 2}))
	o._message(JSON.stringify({"t": "roster", "count": 5, "members": [{"id": 1, "player": "me00me00me00me00", "name": "Sen", "seat": ""},
		{"id": 2, "player": "aaaa1111aaaa1111", "name": "Leo", "seat": ""}, {"id": 3, "player": "bbbb2222bbbb2222", "name": "Mia", "seat": ""},
		{"id": 4, "player": "cccc3333cccc3333", "name": "Ana", "seat": ""}, {"id": 5, "player": "dddd4444dddd4444", "name": "Kim", "seat": ""}]}))
	f.refresh()
	for i in 60: await get_tree().process_frame
	if square.safety != null: square.safety.open_people()
