extends RefCounted
## C-391: visiting another player's farm, the visitor's side (SEN-C-305 §2.3; design SEN-C-327 D-819 4A, 4B, 4C, 4F;
## the server is SEN-C-390, docs/plans/C-390.md). Over the signed-in ApiClient whose base ends in /v1:
##   view(dataset, parcel_id) → {ok, code, view}: `GET /parcels/visit`, the farm as a visitor sees it (buildings, fields,
##                              crops, landed drops, what of the outer ring was gathered, the yard, the level) with the
##                              room to join and the owner ({handle, name}); never the owner's bag, coins or Energy.
##                              Refused: code VISIT_FULL (only full) or VISIT_UNAVAILABLE (visits off, a block either
##                              way, nobody's parcel: one answer, so nobody can tell they were blocked).
## Store: the farm scene's store while visiting (ParcelFarming reads it as the owner's): enter() and read() answer the
## view, send() refuses every command here without asking the server, which only ever writes the player's own parcel.
## Every line is C-327#33's final copy (C-45). `notice` carries a line from the farm back to the map (`The visit has
## ended`, a refusal at the room's door): the map shows it once on its return.
## C-432 (SEN-C-421#69): any other failure of the view (a 404 from a server without the visits, a timeout, no network, a
## 5xx, an answer that is not a view) says FAILED_LINE, PM's final copy on C-432#4 (C-45), in place of the generic
## `Didn't go through · try again`.

const VIEW_PATH := "/parcels/visit"
const FULL := "VISIT_FULL"
const UNAVAILABLE := "VISIT_UNAVAILABLE"
## A command sent while visiting (the store refuses it here).
const READ_ONLY := "VISIT_READ_ONLY"
const VISIT_FARM := "Visit farm"
const FARM_TITLE := "%s's farm"
const FULL_LINE := "%s's farm is full · try again later"
const UNAVAILABLE_LINE := "Can't visit this farm right now"
const ENDED_LINE := "The visit has ended"
const FAILED_LINE := "Couldn't visit this farm. Please try again."

## The line the map shows when it is back (take_notice), "" for none.
static var notice := ""

var client: ApiClient
var dataset := ""
## Tests: (path) -> {ok: bool (transport), status, json}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null, p_dataset := "") -> void:
	client = p_client
	dataset = p_dataset

## The farm as a visitor sees it; {ok, code, view} (code NETWORK when nothing came back).
func view(parcel_id: String) -> Dictionary:
	var path := "%s?dataset_version=%s&parcel_id=%s" % [VIEW_PATH, dataset.uri_encode(), parcel_id.uri_encode()]
	var r: Dictionary
	if request.is_valid(): r = await request.call(path)
	elif client == null: return {"ok": false, "code": "OFFLINE", "view": {}}
	else:
		var resp: ApiClient.Response = await client.request("GET", path)
		r = {"ok": resp.ok, "status": resp.status, "json": resp.json}
	if not bool(r.get("ok", false)): return {"ok": false, "code": "NETWORK", "view": {}}
	var json: Dictionary = r.get("json", {}) if r.get("json") is Dictionary else {}
	var status := int(r.get("status", 0))
	if status < 200 or status >= 300 or json.get("ok") != true:
		return {"ok": false, "code": str(json.get("code", "")), "view": {}}
	if not valid_view(json, parcel_id): return {"ok": false, "code": "SCHEMA", "view": {}}
	return {"ok": true, "code": "", "view": json}

## The answer names this parcel's room and carries a farm.
static func valid_view(v: Dictionary, parcel_id: String) -> bool:
	var parcel = v.get("parcel")
	return v.get("room") is String and str(v.room).begins_with("df-farm:") and parcel is Dictionary \
		and str(parcel.get("parcel_id", "")) == parcel_id and parcel.get("farm") is Dictionary \
		and v.get("owner") is Dictionary

## The line a refusal shows (`owner` the farm's owner as the map names them).
static func refusal_line(code: String, owner: String) -> String:
	if code == FULL: return FULL_LINE % owner
	if code == UNAVAILABLE: return UNAVAILABLE_LINE
	return FAILED_LINE

## The owner as the room's name tag writes them: their nickname, else `Traveller ab12` (the handle's first four).
static func owner_name(v: Dictionary) -> String:
	var owner: Dictionary = v.get("owner", {}) if v.get("owner") is Dictionary else {}
	var chosen := str(owner.get("name", "")).strip_edges() if owner.get("name") is String else ""
	return chosen if chosen != "" else L10n.format_text("Traveller %s", str(owner.get("handle", "")).substr(0, 4))

static func owner_handle(v: Dictionary) -> String:
	var owner: Dictionary = v.get("owner", {}) if v.get("owner") is Dictionary else {}
	return str(owner.get("handle", ""))

## Leaves a line for the map (the last one wins).
static func leave_notice(text: String) -> void:
	notice = text

## The line left for the map, once.
static func take_notice() -> String:
	var t := notice
	notice = ""
	return t

## The farm scene's store while visiting: the view's farm, read only.
class Store extends RefCounted:
	var block_id := ""
	var farm := {}
	var server_time := 0

	func _init(v: Dictionary) -> void:
		var parcel: Dictionary = v.get("parcel", {})
		block_id = str(parcel.get("parcel_id", ""))
		farm = (parcel.get("farm", {}) as Dictionary).duplicate(true)
		# The view leaves the owner's bag out (and an empty field may be left out); the save reader wants them there.
		for list in ["cleared", "tilled"]: if not farm.get(list) is Array: farm[list] = []
		for field in ["crops", "bag"]: if not farm.get(field) is Dictionary: farm[field] = {}
		server_time = int(v.get("server_time", 0))

	func enter() -> Dictionary: return _answer()
	func read() -> Dictionary: return _answer()

	## Nothing is ever sent about another player's farm.
	func send(_base_version: int, _commands: Array) -> Dictionary:
		return {"ok": false, "code": READ_ONLY, "index": 0}

	func _answer() -> Dictionary:
		var out := {"ok": true, "code": "", "index": 0, "farm": farm.duplicate(true), "farm_version": 0}
		if server_time > 0: out.server_time = server_time
		return out
