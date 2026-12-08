extends RefCounted
## The chat terms a player agreed to (C-526; the server's src/parcels/chat_terms.ts, SEN-C-514 §4.4): the current version,
## its page and whether this account agreed to it are the server's, kept per account — another phone asks nothing.
## Over the signed-in ApiClient whose base ends in /v1.
##   status()        → {version: int, url: String, agreed: bool, updated: bool (agreed to an older version)}, null unread
##   agree(version)  → {result: "agreed" | "outdated" (the server's version moved on: `version` is the new one) | "failed"}

const PATH := "/parcels/chat/terms"

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), json: Dictionary}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null) -> void:
	client = p_client

func status() -> Variant:
	var r := await _call("GET", PATH, null)
	var j: Dictionary = r.json
	if not r.ok or not _version(j.get("version")) or not (j.get("agreed") is bool): return null
	var was = j.get("agreed_version")
	return {"version": int(j.version), "url": _https(j.get("url")), "agreed": bool(j.agreed),
		"updated": not j.agreed and _version(was) and int(was) < int(j.version)}

func agree(version: int) -> Dictionary:
	var r := await _call("POST", PATH, {"version": version})
	var j: Dictionary = r.json
	if r.ok and j.get("ok") == true: return {"result": "agreed", "version": version}
	if j.get("code") == "TERMS_OUTDATED" and _version(j.get("version")): return {"result": "outdated", "version": int(j.version)}
	return {"result": "failed", "version": version}

## A whole number ≥ 1 (JSON numbers come as floats).
static func _version(v) -> bool:
	return (v is int or v is float) and float(v) == floorf(float(v)) and float(v) >= 1.0

## Only an https page is ever opened; anything else is no page (the card then writes the line without a link).
static func _https(v) -> String:
	return str(v) if v is String and str(v).begins_with("https://") and str(v).length() > 8 else ""

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid(): return await request.call(method, path, body)
	if client == null: return {"ok": false, "json": {}}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "json": r.json if r.json is Dictionary else {}}
