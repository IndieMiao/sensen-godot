extends RefCounted
## C-525: private messages over HTTP (the server's src/parcels/social.ts, SEN-C-523; docs/plans/C-523.md). Sending goes
## over the social connection (ParcelSocialLink); the history, the read mark, a report and a block come here. A friend
## is named by the one-way handle. Over the signed-in ApiClient whose base ends in /v1.
##   history(handle, before = 0) → {messages: [{id, mine, text, at, nonce?}] oldest first, more, last_read}, {gone: true}
##                                 when they are not a friend (404), null when unread; `nonce`: one of the player's own
##                                 sent with one (SEN-C-581: the chat knows a message it saw no answer for went);
##                                 {age_gate: true} when the server keeps no age answer for this account, or a no
##                                 (403 AGE_GATE, SEN-C-785 / SEN-C-791)
##   read(handle, id)            → true when the server moved the read mark
##   report(handle, reason, messages = []) → "sent" | "already" | "limit" | "gone" (not a friend) | "failed"
##   block(handle)               → "blocked" | "gone" (not a friend) | "failed"

const BASE := "/parcels/dms"

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), json: Dictionary}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null) -> void:
	client = p_client

func history(handle: String, before := 0) -> Variant:
	var path := BASE + "?with=" + handle.uri_encode()
	if before > 0: path += "&before=%d" % before
	var r := await _call("GET", path, null)
	if not r.ok:
		match r.json.get("code"):
			"NOT_FOUND": return {"gone": true}
			"AGE_GATE": return {"age_gate": true}
		return null
	if not (r.json.get("messages") is Array): return null
	var out: Array = []
	for m in r.json.messages:
		if not (m is Dictionary) or not _id(m.get("id")) or not (m.get("text") is String): continue
		var row := {"id": int(m.id), "mine": m.get("mine") == true, "text": str(m.text), "at": int(m.at) if _number(m.get("at")) else 0}
		if row.mine and m.get("nonce") is String and str(m.nonce) != "": row["nonce"] = str(m.nonce)
		out.append(row)
	return {"messages": out, "more": r.json.get("more") == true,
		"last_read": int(r.json.last_read) if _number(r.json.get("last_read")) else 0}

func read(handle: String, id: int) -> bool:
	return bool((await _call("POST", BASE + "/read", {"with": handle, "id": id})).ok)

func report(handle: String, reason: String, messages: Array = []) -> String:
	var body := {"with": handle, "reason": reason}
	if not messages.is_empty(): body["messages"] = messages.duplicate()
	var r := await _call("POST", BASE + "/report", body)
	if r.ok: return "already" if r.json.get("already") == true else "sent"
	match r.json.get("code"):
		"REPORT_LIMIT": return "limit"
		"NOT_FOUND": return "gone"
	return "failed"

func block(handle: String) -> String:
	var r := await _call("POST", BASE + "/block", {"with": handle})
	if r.ok: return "blocked"
	return "gone" if r.json.get("code") == "NOT_FOUND" else "failed"

static func _number(v) -> bool: return v is int or v is float
static func _id(v) -> bool: return _number(v) and float(v) >= 1.0

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid(): return await request.call(method, path, body)
	if client == null: return {"ok": false, "json": {}}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "json": r.json if r.json is Dictionary else {}}
