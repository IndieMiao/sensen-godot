extends RefCounted
## The owner's parcel farm on the server: C-31 `POST /parcels/mine/enter` and
## `POST /parcels/mine/commands` (docs/plans/C-31.md) over an ApiClient whose base ends in /v1.
## Same results as the local stand-in, so the scene reads either:
##   {ok, granted?, gift?, farm, farm_version, server_time} or
##   {ok:false, code, index, detail?, farm?, farm_version?, server_time?}.
## The server answers for the player's own parcel; a reply about another parcel is refused,
## so the scene never shows one parcel's farm on another. SEN-C-779: every call names the parcel (`parcel_id`), so a
## bought second or third parcel is read and written as itself; the first parcel the same way.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")
const ParcelGeneration = preload("res://modules/dynamic_farm/parcel_generation.gd")

var client: ApiClient
var block_id: String
var dataset: String
## C-307: the yard map (ParcelRegrow.map_of) sent with the next entry, for the server's refresh; {} sends none.
var yard := {}

func _init(p_client: ApiClient, parcel_block_id: String, dataset_version: String) -> void:
	client = p_client
	block_id = parcel_block_id
	dataset = dataset_version

## Names the dataset of the farm being opened, the one this store was made with (C-136#20; not a package-wide
## default): the server moves a claim made on an older registered dataset of the same community onto it, so an r4
## claim opens on r6 files; cell progress restarts (Q-168). Opening a claim on its own dataset moves nothing.
## C-307: with `yard` set, the yard map goes too; the server keeps it for this dataset and settles the refresh.
func enter() -> Dictionary:
	var body := {"dataset_version": dataset, "parcel_id": block_id}
	if not yard.is_empty(): body.yard = yard
	var user := _user()
	return _result(await _call("/parcels/mine/enter", body), true, user)

## The farm without entering it (C-31 `GET /parcels/mine`): no welcome gift. The market and the
## carpenter on the map read it this way (C-59).
func read() -> Dictionary:
	if client == null: return _result(ApiClient.Response.new(false, 0, {}, "offline"), false, "")
	var user := _user()
	return _result(await client.request("GET", "/parcels/mine?parcel_id=%s" % block_id.uri_encode()), false, user)

func send(base_version: int, commands: Array) -> Dictionary:
	var user := _user()
	return _result(await _call("/parcels/mine/commands", {"base_version": base_version, "parcel_id": block_id, "commands": commands}), false, user)

func _call(path: String, body: Dictionary) -> ApiClient.Response:
	if client == null: return ApiClient.Response.new(false, 0, {}, "offline")
	return await client.request("POST", path, body)

## SEN-C-552: the farm keeps the account's look; a phone with none of its own saved wears it from here on. `user`: the
## account the farm was asked for (SEN-C-574: another signed in since, the farm's look is not taken for it).
static func _take_outfit(farm: Variant, user: String) -> void:
	var avatar := _avatar()
	if avatar != null: avatar.take_server_farm(farm, user)

static func _avatar() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Avatar") if tree != null else null

## SEN-C-574: whose saves are used as a request goes out (Avatar.user_id).
static func _user() -> String:
	var avatar := _avatar()
	return str(avatar.user_id) if avatar != null else ""

func _result(r: ApiClient.Response, entering: bool, user := "") -> Dictionary:
	if not r.ok: return {"ok": false, "code": "NETWORK", "index": 0}
	var out := {"ok": r.is_success(), "code": str(r.json.get("code", "")), "index": int(r.json.get("index", 0))}
	if r.json.get("server_time") is float or r.json.get("server_time") is int: out.server_time = int(r.json.server_time)
	if r.json.get("detail") is Dictionary: out.detail = r.json.detail
	var parcel = r.json.get("parcel")
	if parcel is Dictionary:
		if parcel.get("parcel_id") != block_id or parcel.get("dataset_version") != dataset:
			return {"ok": false, "code": "OTHER_PARCEL", "index": 0}
		out.farm = parcel.get("farm")
		out.farm_version = int(parcel.get("farm_version", -1))
		# C-751: a wiped save (a new generation) clears this parcel's guide marks on the device before the farm is used.
		ParcelGeneration.seen(out.farm, block_id)
		_take_outfit(out.farm, user)
	elif out.ok:
		return {"ok": false, "code": "SCHEMA", "index": 0}
	if entering:
		out.granted = r.json.get("granted") == true
		# C-151: everything this entry gave (the first-entry gift and the one-off grants); older servers send none.
		if r.json.get("gift") is Dictionary:
			out.gift = {}
			for id in r.json.gift:
				if id is String and ParcelFarm.whole_in(r.json.gift[id], 1, 999): out.gift[id] = int(r.json.gift[id])
	# SEN-C-623: the reply's coins for every coins capsule up (parcel_coins.gd), for the account it was asked for.
	return ParcelCoins.seen(out, block_id, user)
