extends RefCounted
## C-392: the player's own `Farm visits` switch on the server (C-390, server/src/parcels/visits.ts; docs/plans/C-390.md):
## one per player, on when never set (C-299#9 第 1 题). Over the signed-in ApiClient whose base ends in /v1.
##   allows()       → true / false as the server keeps it, null when it could not be read
##   set_allow(on)  → true when the server kept it (turned off, the server sends anyone visiting back to the map)

const SETTINGS := "/parcels/visits/settings"

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), json: Dictionary}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null) -> void:
	client = p_client

func allows() -> Variant:
	var r := await _call("GET", SETTINGS, null)
	if not r.ok or not (r.json.get("allow_visits") is bool): return null
	return bool(r.json.allow_visits)

func set_allow(on: bool) -> bool:
	var r := await _call("PUT", SETTINGS, {"allow_visits": on})
	return bool(r.ok) and r.json.get("allow_visits") == on

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid(): return await request.call(method, path, body)
	if client == null: return {"ok": false, "json": {}}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "json": r.json}
