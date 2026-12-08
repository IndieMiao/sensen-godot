extends RefCounted
## Blocks and reports in the dynamic farm's rooms (C-330; the server's src/parcels/safety.ts): Block and Report name a
## person by the room's peer id (the roster's `id`), Unblock and the Blocked list by the one-way handle (the roster's
## `player`); no account id ever comes or goes. Over the signed-in ApiClient whose base ends in /v1.
##   block(peer)          → true when the server keeps the Block (the two then leave each other's room view)
##   unblock(handle)      → true when lifted
##   blocked_list()       → [{handle, name}] in the server's order (name "" when the person has none), null when unread
##   report(peer, reason, messages?) → "sent" | "already" (this person within 24 h) | "limit" (the day's reports are used
##                          up, the server's 429 REPORT_LIMIT) | "failed" (network, refused). `messages` (C-530): the
##                          channel lines' ids (`said.msg`) to attach; the server takes only this layer's, the two's.

## The fixed reasons (C-327#33; P0 q(315) without voice, `Offensive name` for `Offensive name or bio`): the server's ids
## and the drawer's lines, in the drawer's order. No free text is ever sent.
const REASONS := [
	{"id": "offensive_name", "text": "Offensive name"},
	{"id": "harassment", "text": "Harassment"},
	{"id": "cheating", "text": "Cheating or bots"},
	{"id": "other", "text": "Something else"},
]
## C-530 (SEN-C-515 D-1388 5A): a report from the chat has one more reason, `Offensive chat` (the server's
## offensive_message, C-521), in the figure's order. With the server's friends switch off (PARCEL_FRIENDS, SEN-C-551) it
## does not take offensive_message (400 SCHEMA): the report goes again as harassment, which carries the lines too
## (docs/plans/C-529.md).
const CHAT_REASONS := [
	{"id": "harassment", "text": "Harassment"},
	{"id": "offensive_message", "text": "Offensive chat"},
	{"id": "cheating", "text": "Cheating or bots"},
	{"id": "offensive_name", "text": "Offensive name"},
	{"id": "other", "text": "Something else"},
]
const BASE := "/parcels/online"

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), json: Dictionary}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null) -> void:
	client = p_client

func block(peer: int) -> bool:
	return bool((await _call("POST", BASE + "/block", {"peer": peer})).ok)

func unblock(handle: String) -> bool:
	return bool((await _call("POST", BASE + "/unblock", {"handle": handle})).ok)

func blocked_list() -> Variant:
	var r := await _call("GET", BASE + "/blocks", null)
	if not r.ok or not (r.json.get("blocked") is Array): return null
	var out: Array = []
	for row in r.json.blocked:
		if not (row is Dictionary) or not (row.get("handle") is String): continue
		out.append({"handle": str(row.handle), "name": str(row.name) if row.get("name") is String else ""})
	return out

func report(peer: int, reason: String, messages: Array = []) -> String:
	if not CHAT_REASONS.any(func(r): return r.id == reason): return "failed"
	var body := {"peer": peer, "reason": reason}
	if not messages.is_empty(): body["messages"] = messages.duplicate()
	var r := await _call("POST", BASE + "/report", body)
	if not r.ok and reason == "offensive_message" and r.json.get("code") == "SCHEMA":
		body["reason"] = "harassment"
		r = await _call("POST", BASE + "/report", body)
	if not r.ok: return "limit" if r.json.get("code") == "REPORT_LIMIT" else "failed"
	return "already" if r.json.get("already") == true else "sent"

static func reason_ids() -> Array: return REASONS.map(func(r): return r.id)

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid(): return await request.call(method, path, body)
	if client == null: return {"ok": false, "json": {}}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "json": r.json}
