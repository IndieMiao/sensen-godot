extends RefCounted
## C-524: the dynamic farm's friends on the server (C-522, server/src/parcels/friends.ts; docs/plans/C-522.md). Accounts
## only; a person is named by the room's peer id (a request, from a room) or by the one-way handle (the roster's
## `player`, the same as the Blocked list's), never by an account id. Over the signed-in ApiClient whose base ends in /v1.
##   list()            → {friends: [{handle, name, at, online?, place?, last_seen?, unread?}], incoming: [{handle, name, at}],
##                        outgoing: [{handle, name, at}], max_friends} in the server's order, null when unread
##   send_request(peer) → {ok: true, state: "requested" | "friends"} or {ok: false, code}
##   accept / decline / cancel / remove(handle) → {ok: true, list: (as list())} or {ok: false, code}
## A failure's code is the server's (NOT_IN_ROOM, NOT_FOUND, FRIEND_LIMIT, PEER_FRIEND_LIMIT, PENDING_LIMIT,
## REQUEST_LIMIT, …) or "NETWORK" when nothing came back. `name` is "" for someone with no nickname. A friend's `online`,
## `place`, `last_seen` and `unread` (their messages not read yet) are passed on only when the server gives them
## (SEN-C-523's social connection; not in C-522's list).

const BASE := "/parcels/friends"

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), json: Dictionary}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null) -> void:
	client = p_client

func list() -> Variant:
	var r := await _call("GET", BASE, null)
	return read_list(r.json) if r.ok else null

func send_request(peer: int) -> Dictionary:
	var r := await _call("POST", BASE + "/request", {"peer": peer})
	if not r.ok: return _refused(r)
	var state := str(r.json.get("state", ""))
	if state != "requested" and state != "friends": return {"ok": false, "code": "NETWORK"}
	return {"ok": true, "state": state}

func accept(handle: String) -> Dictionary: return await _act("accept", handle)
func decline(handle: String) -> Dictionary: return await _act("decline", handle)
func cancel(handle: String) -> Dictionary: return await _act("cancel", handle)
func remove(handle: String) -> Dictionary: return await _act("remove", handle)

func _act(action: String, handle: String) -> Dictionary:
	var r := await _call("POST", BASE + "/" + action, {"handle": handle})
	if not r.ok: return _refused(r)
	var got = read_list(r.json)
	return {"ok": true, "list": got} if got != null else {"ok": true}

static func _refused(r: Dictionary) -> Dictionary:
	var code = r.json.get("code") if r.json is Dictionary else null
	return {"ok": false, "code": str(code) if code is String and code != "" else "NETWORK"}

## The server's list, each row checked: a row without a handle is dropped. null when it is not a list.
static func read_list(json: Variant) -> Variant:
	if not (json is Dictionary) or not (json.get("friends") is Array) or not (json.get("incoming") is Array) \
			or not (json.get("outgoing") is Array):
		return null
	var out := {"friends": [], "incoming": [], "outgoing": [], "max_friends": int(json.get("max_friends", 0))}
	for key in ["friends", "incoming", "outgoing"]:
		for row in json[key]:
			if not (row is Dictionary) or not (row.get("handle") is String) or str(row.handle) == "": continue
			var r := {"handle": str(row.handle), "name": str(row.name) if row.get("name") is String else ""}
			var at = row.get("since" if key == "friends" else "at")
			r["at"] = int(at) if at is float or at is int else 0
			if row.get("online") is bool: r["online"] = bool(row.online)
			if row.get("place") is String: r["place"] = str(row.place)
			if row.get("last_seen") is float or row.get("last_seen") is int: r["last_seen"] = int(row.last_seen)
			if row.get("unread") is float or row.get("unread") is int: r["unread"] = maxi(0, int(row.unread))
			out[key].append(r)
	return out

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid(): return await request.call(method, path, body)
	if client == null: return {"ok": false, "json": {}}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "json": r.json if r.json is Dictionary else {}}
