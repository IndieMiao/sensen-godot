extends RefCounted
## SEN-C-720: the age page's answer kept with the account on the server whether voice is on or not (server
## server/src/parcels/age.ts; the page SEN-C-531, the server keeping it SEN-Q-871 point 6). Over the signed-in ApiClient
## whose base ends in /v1. The server also asks it before a private message or a room channel line (AGE_GATE).
##   status() → {age_ok: true | false | null} as read (null: none kept yet); null when nothing came back or refused
##   age(ok)  → {ok: true, age_ok} (the one kept: a no is never turned into a yes) or {ok: false, code}
## An older server without /parcels/age (404) is asked through the voice routes as before (C-718: GET
## /parcels/voice/team's age_ok, POST /parcels/voice/age); with its voice off too, nothing.
## sync() makes this phone's answer and the account's one: the server's taken (AgeGate.adopt), or this phone's sent when
## the server has none (a phone that answered before SEN-C-720, or whose first send did not get there).

const AgeGate := preload("res://modules/dynamic_farm/age_gate.gd")
const PATH := "/parcels/age"
const VOICE_TEAM := "/parcels/voice/team"
const VOICE_AGE := "/parcels/voice/age"

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), json: Dictionary, status?: int}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null) -> void:
	client = p_client

func status() -> Variant:
	var r := await _call("GET", PATH, null)
	if int(r.get("status", 0)) == 404: r = await _call("GET", VOICE_TEAM, null)
	if not r.ok or not (r.json is Dictionary): return null
	var got = r.json.get("age_ok")
	return {"age_ok": got if got is bool else null}

func age(ok: bool) -> Dictionary:
	var r := await _call("POST", PATH, {"ok": ok})
	if int(r.get("status", 0)) == 404: r = await _call("POST", VOICE_AGE, {"ok": ok})
	if r.ok and r.json is Dictionary and r.json.get("age_ok") is bool: return {"ok": true, "age_ok": r.json.age_ok}
	var code = r.json.get("code") if r.json is Dictionary else null
	return {"ok": false, "code": str(code) if code is String and code != "" else "NETWORK"}

## This phone's answer and the account's made one; the answer kept on the server after it (true / false), null when
## nothing could be read or sent, or nothing was answered on this phone (the page is still to come).
static func sync(api: RefCounted) -> Variant:
	if api == null or not AgeGate.enabled() or not AgeGate.answered(): return null
	var got = await api.status()
	if not (got is Dictionary): return null
	if got.get("age_ok") is bool:
		AgeGate.adopt(got.age_ok)
		return got.age_ok
	var sent: Dictionary = await api.age(AgeGate.passed())
	if sent.get("ok") != true or not (sent.get("age_ok") is bool): return null
	AgeGate.adopt(sent.age_ok)
	return sent.age_ok

## sync() over the signed-in account's client (Net's), when there is one: a chat refused with AGE_GATE although this
## phone passed sends the answer again. Not waited for.
static func sync_signed_in() -> void:
	await synced_signed_in()

## SEN-C-791: sync_signed_in() waited for: the answer kept on the server after it (true / false), null when not signed in
## or as sync() (a private chat's history refused with AGE_GATE reads it again only after a yes).
static func synced_signed_in() -> Variant:
	var tree := Engine.get_main_loop() as SceneTree
	var net: Node = tree.root.get_node_or_null("/root/Net") if tree != null else null
	if net == null or net.get("account") == null or not net.account.signed_in() or not (net.get("client") is ApiClient): return null
	return await sync(load("res://modules/dynamic_farm/parcel_age_api.gd").new(net.client))

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid(): return await request.call(method, path, body)
	if client == null: return {"ok": false, "json": {}, "status": 0}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "json": r.json if r.json is Dictionary else {}, "status": r.status if r.ok else 0}
