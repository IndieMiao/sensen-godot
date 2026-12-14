extends RefCounted
## In-memory stand-in for the C-31 parcel endpoints, used only while that server is unavailable
## (`sensen/dynamic_farm/fake_claims`). Same status codes and bodies; nothing is persisted. Fake data
## is never evidence of a claim or a save.
const Contract := preload("res://modules/dynamic_farm/map/geo_contract.gd")
## Every third parcel the map asks about is pretended to belong to this neighbour.
const NEIGHBOUR := "Maple"
var nicknames := {"fake-a": "Ash", "fake-b": "Birch"}
var reselect := true
var dataset := Contract.DATASET # The only release this stand-in answers for.
var claims := {} # parcel_id -> {player, center[, nth]} (SEN-C-779: nth 1, 2 for a bought second and third parcel)
## SEN-C-779: every player's farm level for the second (Lv6) and third (Lv14) parcel's gate.
var level := 6
## C-130 starter zone as the server would publish it ({} = switched off): claims by a player without a parcel
## outside `zone.parcel_ids` are refused with 403 OUTSIDE_STARTER_ZONE, as on the server.
var zone := {}
## SEN-C-805: players who still have the one free re-pick of their first parcel after the farm wipe.
var repick := {}
## C-312 `mini` per claimed parcel ({tier, buildings}), sent with area reads as the server does; none by default.
var minis := {}
var _seeded := {}

func client(token := "fake-a") -> ApiClient:
	var api := ApiClient.new("https://fake.invalid/v1", handle)
	api.token = token
	return api

func handle(method: String, url: String, headers: PackedStringArray, body: String) -> ApiClient.Response:
	var player := ""
	for header in headers:
		if header.begins_with("authorization: Bearer "): player = header.trim_prefix("authorization: Bearer ")
	var path := url.trim_prefix("https://fake.invalid/v1")
	var query := {}
	if "?" in path:
		for pair in path.get_slice("?", 1).split("&"):
			query[pair.get_slice("=", 0)] = pair.get_slice("=", 1).uri_decode()
		path = path.get_slice("?", 0)
	if method == "GET" and path == "/parcels/starter-zone": # Public, like the server's.
		if query.get("dataset_version") != dataset: return _reply(422, {"code": "UNKNOWN_DATASET"})
		return _reply(200, {"enabled": not zone.is_empty(), "zone": zone if not zone.is_empty() else null})
	if not nicknames.has(player): return _reply(401, {"code": "UNAUTHENTICATED"})
	var data = JSON.parse_string(body) if not body.is_empty() else {}
	if not data is Dictionary: return _reply(400, {"code": "SCHEMA"})
	match [method, path]:
		["GET", "/parcels/mine"]:
			return _reply(200, {"parcel": _parcel(_mine(player)), "plots": _plots(player), "repick": repick.has(player) and _plots(player).size() == 1})
		["POST", "/parcels/mine/repick"]: return _repick(player, data)
		["POST", "/parcels/mine/repick/decline"]:
			if _mine(player).is_empty(): return _reply(404, {"code": "NO_PARCEL"})
			repick.erase(player)
			return _reply(200, {"parcel": _parcel(_mine(player)), "repick": false})
		["GET", "/parcels/mine/plots/offer"]: return _offer(player, str(query.get("parcel_id", "")))
		["POST", "/parcels/mine/plots"]:
			var id := str(data.get("parcel_id", ""))
			var refused := _offer(player, id)
			if refused.status != 200: return refused
			if level < int(refused.json.offer.min_level):
				return _reply(422, {"code": "CONDITION_NOT_MET", "detail": {"level": level, "min_level": refused.json.offer.min_level}})
			claims[id] = {"player": player, "center": data.get("center", []), "nth": int(refused.json.offer.nth), "line": str(data.get("line", ""))}
			return _reply(201, {"parcel": _parcel(id), "plots": _plots(player)})
		["POST", "/parcels/mine/plots/abandon"]:
			var id := str(data.get("parcel_id", ""))
			if not claims.has(id) or claims[id].player != player: return _reply(404, {"code": "NO_PARCEL"})
			if int(claims[id].get("nth", 0)) == 0: return _reply(403, {"code": "HOME_PLOT"})
			claims.erase(id)
			return _reply(200, {"abandoned": {"community_id": "sf", "layer": 0, "parcel_id": id}, "refund": {"coins": 1000, "items": {}},
				"parcel": _parcel(_mine(player)), "plots": _plots(player)})
		["GET", "/parcels"]: return _owners(player, query)
		["POST", "/parcels/claim"]: return _claim(player, data)
		["POST", "/parcels/mine/abandon"]:
			if not reselect: return _reply(403, {"code": "RESELECT_DISABLED"})
			var id := _mine(player)
			if id.is_empty(): return _reply(404, {"code": "NO_PARCEL"})
			claims.erase(id)
			return _reply(200, {"abandoned": {"community_id": "sf", "layer": 0, "parcel_id": id}})
	return _reply(404, {"code": "NOT_FOUND"})

func _claim(player: String, data: Dictionary) -> ApiClient.Response:
	var id = data.get("parcel_id")
	if data.get("dataset_version") != dataset or not Contract.valid_id(id) or not data.get("center") is Array:
		return _reply(400, {"code": "SCHEMA"})
	_seed(id)
	var mine := _mine(player)
	if mine == id: return _reply(200, {"parcel": _parcel(id)})
	if not mine.is_empty(): return _reply(409, {"code": "ALREADY_CLAIMED", "parcel": _parcel(mine)})
	if not zone.is_empty() and not id in zone.get("parcel_ids", []):
		return _reply(403, {"code": "OUTSIDE_STARTER_ZONE", "starter_zone": zone.get("id", "")})
	if claims.has(id): return _reply(409, {"code": "PARCEL_TAKEN"})
	claims[id] = {"player": player, "center": data.center}
	return _reply(201, {"parcel": _parcel(id)})

## SEN-C-805: the server's re-pick: the claim's checks, then the first parcel moves and the old one is free again.
func _repick(player: String, data: Dictionary) -> ApiClient.Response:
	var id = data.get("parcel_id")
	if data.get("dataset_version") != dataset or not Contract.valid_id(id) or not data.get("center") is Array:
		return _reply(400, {"code": "SCHEMA"})
	_seed(id)
	var mine := _mine(player)
	if mine.is_empty(): return _reply(404, {"code": "NO_PARCEL"})
	if mine == id: return _reply(200, {"parcel": _parcel(id), "plots": _plots(player)})
	if not zone.is_empty() and not id in zone.get("parcel_ids", []):
		return _reply(403, {"code": "OUTSIDE_STARTER_ZONE", "starter_zone": zone.get("id", "")})
	if not repick.has(player) or _plots(player).size() != 1: return _reply(409, {"code": "REPICK_UNAVAILABLE", "parcel": _parcel(mine)})
	if claims.has(id): return _reply(409, {"code": "PARCEL_TAKEN"})
	claims.erase(mine)
	repick.erase(player)
	claims[id] = {"player": player, "center": data.center}
	return _reply(201, {"parcel": _parcel(id), "plots": _plots(player)})

func _owners(player: String, query: Dictionary) -> ApiClient.Response:
	if query.get("dataset_version") != dataset: return _reply(422, {"code": "UNKNOWN_DATASET"})
	var rows: Array = []
	if query.has("ids"):
		for id in str(query.ids).split(","):
			_seed(id)
			rows.append(_owner(player, id))
	else:
		for id in claims:
			rows.append(_owner(player, id))
			if minis.has(id): rows[-1]["mini"] = minis[id] # C-312: area reads only.
	return _reply(200, {"parcels": rows})

func _owner(player: String, id: String) -> Dictionary:
	if not claims.has(id): return {"parcel_id": id, "owner": "none", "nickname": null}
	var owner: String = claims[id].player
	return {"parcel_id": id, "owner": "mine" if owner == player else "other", "nickname": nicknames.get(owner, NEIGHBOUR)}

func _seed(id: String) -> void:
	if _seeded.has(id): return
	_seeded[id] = true
	if not claims.has(id) and id.hash() % 3 == 0: claims[id] = {"player": "neighbour", "center": []}

func _mine(player: String) -> String:
	for id in claims:
		if claims[id].player == player and int(claims[id].get("nth", 0)) == 0: return id
	return ""

## SEN-C-779: the player's parcels, the first one first (the server's plotsView, without the line's times).
func _plots(player: String) -> Array:
	var rows: Array = []
	for id in claims:
		if claims[id].player != player: continue
		var row := {"parcel_id": id, "center": claims[id].center, "nth": int(claims[id].get("nth", 0))}
		if row.nth > 0: row.merge({"cells": 200, "line": {"id": claims[id].get("line", ""), "item": "crab", "per_day": 20, "ready_at": 0, "batches": 1}})
		rows.append(row)
	rows.sort_custom(func(a, b): return a.nth < b.nth)
	return rows

## SEN-C-779: the server's offer for the next parcel (median size), or why not.
func _offer(player: String, id: String) -> ApiClient.Response:
	if _mine(player).is_empty(): return _reply(404, {"code": "NO_PARCEL"})
	if not Contract.valid_id(id): return _reply(400, {"code": "SCHEMA"})
	_seed(id)
	if claims.has(id): return _reply(409, {"code": "PLOT_HELD" if claims[id].player == player else "PARCEL_TAKEN"})
	if not zone.is_empty() and id in zone.get("parcel_ids", []): return _reply(403, {"code": "IN_STARTER_ZONE"})
	var nth := _plots(player).size()
	if nth >= 3: return _reply(409, {"code": "PLOT_LIMIT"})
	return _reply(200, {"level": level, "offer": {"nth": nth, "min_level": [6, 14][nth - 1], "cells": 200, "coins": [5000, 30000][nth - 1],
		"items": {"wood": 40 * nth, "stone": 40 * nth}, "lines": {"crab_pots": {"item": "crab", "per_day": 20},
		"grape_trellis": {"item": "raisins", "per_day": 3}, "greenhouse": {"item": "crop_tomato", "per_day": 67}}}})

func _parcel(id: String) -> Variant:
	if id.is_empty(): return null
	return {"community_id": "sf", "layer": 0, "parcel_id": id, "dataset_version": dataset,
		"center": claims[id].center, "claimed_at": 0, "farm_version": 0, "farm": {"v": 1}}

static func _reply(status: int, json: Dictionary) -> ApiClient.Response:
	json["server_time"] = Time.get_ticks_msec()
	return ApiClient.Response.new(true, status, json)
