extends RefCounted
## C-307 (0.4.8, SEN-C-215): the yard's refresh and empty tilled soil going back, the server's regrow.ts to the letter
## (numbers: SEN-C-306's table, docs/plans/C-306.md; the owner's SEN-Q-468 "the defaults plus a 10% grass cap").
## Both run tests/dynamic_farm/fixtures/regrow_cases.json.
##
## Periods are `every_hours` (8) on the farm-day clock (energy.day: UTC−8, the day turning at 04:00), so a refresh
## comes at 04:00, 12:00 and 20:00. A settlement catches up the periods not yet run, at most the last `catch_up` (9, three
## days); the save's first one only notes the period (no back-fill at launch). Periods starting within
## `claim_grace_hours` (72) of the claim bring nothing new. Each period, in C-306 §2.3's order: things grow up, empty
## tilled soil 72 h empty goes back, big trees sow saplings within 2 cells, grass spreads to a side neighbour, and new
## things come up on free refreshable cells (each cell one roll; placed by another roll's order) under the shared caps:
## `max_new` new a refresh, `max_share` of the refreshable cells taken (the yard's own props counted), trees under
## max(trees_min, core / trees_per_cells), a kind's own `max_share` (grass 10%).
##
## The yard map (`yard`) is the client's: the core cells, the protected path (ParcelSpace.protected_path) and the yard's
## own props (FarmCoreObstacles.plan); `map_of` builds it and the farm sends it on entering (the server has no parcel
## geometry, C-37). Rolls are hash32("<parcel>:<period>:<use>:<x>,<y>") / 2^32 (ParcelFarm.hash32, bit for bit).
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const HOUR := 3600000
const MAX_COORD := 1024
const MAX_CELLS := 8192
const MAX_PROP_SIDE := 4
## The yard props that count as trees (FarmCoreObstacles' tree role; the server's PROP_TREE).
const PROP_TREE := "tree"
const AROUND := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1),
	Vector2i(1, 1)]
const SIDES := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const FLAGS := ["edge_only", "solid", "tree"]
const SHARES := ["chance", "spread", "seed", "max_share"]

## `regrow` with the server's bounds (regrow.ts parseRegrowRules), whole numbers as ints; {} when absent; null when out
## of them (the rules are refused).
static func parse_rules(raw: Variant) -> Variant:
	if raw == null: return {}
	if not raw is Dictionary or not int(raw.get("every_hours", 0)) in [1, 2, 3, 4, 6, 8, 12, 24] \
			or not ParcelFarm.whole_in(raw.get("every_hours"), 1, 24): return null
	for f in [["catch_up", 0, 1000], ["claim_grace_hours", 0, 24 * 365], ["max_new", 0, MAX_CELLS], ["edge_cells", 0, 64],
			["trees_per_cells", 1, MAX_CELLS], ["trees_min", 0, MAX_CELLS], ["tilled_revert_hours", 1, 24 * 365]]:
		if not ParcelFarm.whole_in(raw.get(f[0]), f[1], f[2]): return null
	if not _share(raw.get("max_share")): return null
	var kinds = raw.get("kinds")
	if not kinds is Dictionary or kinds.is_empty(): return null
	var out := {"every_hours": int(raw.every_hours), "catch_up": int(raw.catch_up), "claim_grace_hours": int(raw.claim_grace_hours),
		"max_share": float(raw.max_share), "max_new": int(raw.max_new), "edge_cells": int(raw.edge_cells),
		"trees_per_cells": int(raw.trees_per_cells), "trees_min": int(raw.trees_min), "tilled_revert_hours": int(raw.tilled_revert_hours),
		"spawn": [], "kinds": {}}
	for id in kinds:
		var k = kinds[id]
		if not ParcelFarm._is_id(id) or not k is Dictionary or not ParcelFarm._is_id(k.get("clear")): return null
		var kind := {"clear": k.clear}
		for f: String in SHARES:
			if k.has(f):
				if not _share(k[f]): return null
				kind[f] = float(k[f])
		for f: String in FLAGS:
			if k.has(f):
				if not k[f] is bool: return null
				kind[f] = k[f]
		if k.has("grow") != k.has("after"): return null
		if k.has("grow"):
			if not k.grow is String or not kinds.has(k.grow) or k.grow == id or not ParcelFarm.whole_in(k.after, 1, 10000): return null
			kind.grow = k.grow
			kind.after = int(k.after)
		if k.has("seed") != k.has("seed_kind") or k.has("seed") != k.has("seed_radius"): return null
		if k.has("seed_kind"):
			if not k.seed_kind is String or not kinds.has(k.seed_kind) or not ParcelFarm.whole_in(k.seed_radius, 1, 8): return null
			kind.seed_kind = k.seed_kind
			kind.seed_radius = int(k.seed_radius)
		out.kinds[id] = kind
	var spawn = raw.get("spawn")
	if not spawn is Array: return null
	var total := 0.0
	for id in spawn:
		if not id is String or not out.kinds.has(id) or not out.kinds[id].has("chance") or id in out.spawn: return null
		out.spawn.append(id)
		total += float(out.kinds[id].chance)
	if total > 1.0: return null
	for id: String in out.kinds:
		var seen := {}
		var at = id
		while at != null:
			if seen.has(at): return null
			seen[at] = true
			at = out.kinds[at].get("grow")
	return out

static func _share(v: Variant) -> bool:
	return ParcelFarm._number(v) and float(v) >= 0.0 and float(v) <= 1.0

## a / b rounded down (b > 0).
static func _floor_div(a: int, b: int) -> int:
	return a / b if a >= 0 else -((-a + b - 1) / b)

static func _shift(rule_set: Dictionary) -> int:
	var d: Dictionary = rule_set.energy.day
	return (int(d.utc_offset_hours) - int(d.rollover_hour)) * HOUR

## The period `t` (server ms) falls in.
static func period_of(rule_set: Dictionary, t: int) -> int:
	return _floor_div(t + _shift(rule_set), int(rule_set.regrow.every_hours) * HOUR)

## When period `p` starts (server ms).
static func period_start(rule_set: Dictionary, p: int) -> int:
	return p * int(rule_set.regrow.every_hours) * HOUR - _shift(rule_set)

## The yard map read as the server reads it (regrow.ts parseYard), whole numbers as ints; {} when malformed.
static func yard_of(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not ParcelFarm.whole_in(raw.get("v"), 1, 1): return {}
	var core = _runs(raw.get("core"))
	var keep = _runs(raw.get("keep"))
	if core == null or keep == null or (core as Array).is_empty(): return {}
	var props = raw.get("props")
	if not props is Array or props.size() > MAX_CELLS: return {}
	var out := {"v": 1, "core": core, "keep": keep, "props": []}
	for p in props:
		if not p is Array or p.size() != 5 or not ParcelFarm.whole_in(p[0], 0, MAX_COORD - 1) or not ParcelFarm.whole_in(p[1], 0, MAX_COORD - 1) \
				or not ParcelFarm.whole_in(p[2], 1, MAX_PROP_SIDE) or int(p[0]) + int(p[2]) > MAX_COORD or int(p[1]) + int(p[2]) > MAX_COORD \
				or not ParcelFarm.whole_in(p[3], 0, 1) or not ParcelFarm._is_id(p[4]):
			return {}
		out.props.append([int(p[0]), int(p[1]), int(p[2]), int(p[3]), p[4]])
	return out

static func _runs(raw: Variant) -> Variant:
	if not raw is Array or raw.size() > MAX_CELLS: return null
	var out := []
	var total := 0
	for r in raw:
		if not r is Array or r.size() != 3 or not ParcelFarm.whole_in(r[0], 0, MAX_COORD - 1) or not ParcelFarm.whole_in(r[1], 0, MAX_COORD - 1) \
				or not ParcelFarm.whole_in(r[2], 1, MAX_COORD) or int(r[1]) + int(r[2]) > MAX_COORD:
			return null
		total += int(r[2])
		out.append([int(r[0]), int(r[1]), int(r[2])])
	return out if total <= MAX_CELLS else null

## The yard map the farm sends on entering: the parcel's core cells (`data`, FarmData.decode), the protected path
## (`path`, ParcelSpace.protected_path) and the yard's props (`layout`, FarmCoreObstacles.plan's: cell, cells, role,
## solid). A prop is named by its anchor cell (the one `cleared` names) and covers a square from it.
static func map_of(data: Dictionary, path: Dictionary, layout: Array) -> Dictionary:
	var props := []
	for item: Dictionary in layout:
		var cells: Array = item.get("cells", [item.cell])
		var low: Vector2i = item.cell
		for c: Vector2i in cells: low = Vector2i(mini(low.x, c.x), mini(low.y, c.y))
		var side := int(round(sqrt(float(cells.size()))))
		props.append([low.x, low.y, maxi(1, side), 1 if bool(item.get("solid", false)) else 0, str(item.get("role", ""))])
	var core := []
	for cell: Dictionary in data.cells:
		if cell.zone == "core": core.append(Vector2i(int(cell.x), int(cell.y)))
	return {"v": 1, "core": _rows(core), "keep": _rows(path.keys()), "props": props}

## Cells as runs [y, x, length], by row then x.
static func _rows(cells: Array) -> Array:
	var rows := {}
	for at: Vector2i in cells:
		if not rows.has(at.y): rows[at.y] = []
		rows[at.y].append(at.x)
	var ys := rows.keys()
	ys.sort()
	var runs := []
	for y: int in ys:
		var xs: Array = rows[y]
		xs.sort()
		var start: int = xs[0]
		var last: int = xs[0]
		for x: int in xs.slice(1):
			if x == last + 1:
				last = x
				continue
			runs.append([y, start, last - start + 1])
			start = x
			last = x
		runs.append([y, start, last - start + 1])
	return runs

static var _derived := {}

## The map as cell sets: core, keep (the path), band (core cells within `edge` of a cell outside the core, counted in
## rings from the core's edge as the server does) and the
## props ({anchor key, cells, solid, role}). Kept per map.
static func derive(yard: Dictionary, edge: int) -> Dictionary:
	var id := "%d:%d" % [yard.hash(), edge]
	if _derived.has(id): return _derived[id]
	var core := {}
	var keep := {}
	for pair in [[yard.core, core], [yard.keep, keep]]:
		for r: Array in pair[0]:
			for i in int(r[2]): pair[1][Vector2i(int(r[1]) + i, int(r[0]))] = true
	# Rings in from the core's edge: a core cell beside a non-core one is 1 away, its core neighbours not yet counted 2...
	var band := {}
	var ring := []
	for at: Vector2i in core:
		for d: Vector2i in AROUND:
			if not core.has(at + d):
				band[at] = true
				ring.append(at)
				break
	for step in range(2, edge + 1):
		var next := []
		for at: Vector2i in ring:
			for d: Vector2i in AROUND:
				if core.has(at + d) and not band.has(at + d):
					band[at + d] = true
					next.append(at + d)
		ring = next
	if edge <= 0: band.clear()
	var props := []
	for p: Array in yard.props:
		var cells := []
		for dy in int(p[2]):
			for dx in int(p[2]): cells.append(Vector2i(int(p[0]) + dx, int(p[1]) + dy))
		props.append({"anchor": "%d,%d" % [int(p[0]), int(p[1])], "cells": cells, "solid": int(p[3]) == 1, "role": p[4]})
	var d := {"core": core, "keep": keep, "band": band, "props": props, "core_count": core.size()}
	if _derived.size() > 8: _derived.clear()
	_derived[id] = d
	return d

## Whether a kind blocks the way or grows into one that does (a sapling).
static func spaced(regrow: Dictionary, kind: String) -> bool:
	var at = kind
	while at != null and regrow.kinds.has(at):
		if regrow.kinds[at].get("solid", false): return true
		at = regrow.kinds[at].get("grow")
	return false

## The save's yard, wild, regrow and idle read as the server reads them (regrowFieldsOf), into `state`; malformed
## entries are dropped, absent fields stay absent.
static func fields_of(raw: Dictionary, state: Dictionary) -> void:
	if raw.has("yard"):
		var yard := yard_of(raw.yard)
		if not yard.is_empty(): state.yard = yard
	if raw.has("wild"):
		state.wild = {}
		if raw.wild is Dictionary:
			for cell in raw.wild:
				var w = raw.wild[cell]
				if ParcelFarm.parse_key(cell) != null and w is Dictionary and ParcelFarm._is_id(w.get("k")) \
						and ParcelFarm.whole_in(w.get("at"), -(1 << 52), 1 << 52):
					state.wild[cell] = {"k": w.k, "at": int(w.at)}
	if raw.get("regrow") is Dictionary and ParcelFarm.whole_in(raw.regrow.get("at"), -(1 << 52), 1 << 52) \
			and ParcelFarm.whole_in(raw.regrow.get("from"), -(1 << 52), 1 << 52):
		state.regrow = {"at": int(raw.regrow.at), "from": int(raw.regrow.from)}
	if raw.has("idle"):
		state.idle = {}
		if raw.idle is Dictionary:
			for cell in raw.idle:
				if cell is String and ParcelFarm._number(raw.idle[cell]): state.idle[cell] = int(raw.idle[cell])

## Settles `state` to `now` (in place); true when it changed. `buildings`: the cells under buildings ({Vector2i: true},
## ParcelFarm.building_cells). `claimed_at` (server ms, -1 unknown) sets, on the save's first settlement only, the
## first period that brings new things (72 h after the claim); unknown means the next period.
static func settle(rule_set: Dictionary, state: Dictionary, now: int, parcel_id: String, buildings: Dictionary, claimed_at := -1) -> bool:
	var g: Dictionary = rule_set.get("regrow", {})
	if g.is_empty(): return false
	var changed := _tidy_idle(state, now)
	var cur := period_of(rule_set, now)
	if not state.has("regrow"):
		var grace := cur + 1
		if claimed_at >= 0:
			var span := int(g.every_hours) * HOUR
			grace = -_floor_div(-(claimed_at + int(g.claim_grace_hours) * HOUR + _shift(rule_set)), span)
		state.regrow = {"at": cur, "from": maxi(cur + 1, grace)}
		return true
	var yard: Dictionary = derive(state.yard, int(g.edge_cells)) if state.has("yard") else {}
	if not yard.is_empty() and _prune(state, yard, buildings): changed = true
	if cur <= int(state.regrow.at): return changed
	for p in range(maxi(int(state.regrow.at) + 1, cur - int(g.catch_up) + 1), cur + 1):
		_step(rule_set, g, state, p, parcel_id, yard, buildings)
	state.regrow.at = cur
	return true

## Empty tilled soil's start: new ones (old saves, older clients' tilling) from `now`; cells no longer empty tilled
## soil dropped.
static func _tidy_idle(state: Dictionary, now: int) -> bool:
	var changed := false
	var had := state.has("idle")
	var idle: Dictionary = state.get("idle", {})
	var crops: Dictionary = state.get("crops", {})
	for cell: String in idle.keys():
		if cell not in state.tilled or crops.has(cell):
			idle.erase(cell)
			changed = true
	for cell: String in state.tilled:
		if not crops.has(cell) and not idle.has(cell):
			idle[cell] = now
			changed = true
	if not idle.is_empty() or had: state.idle = idle
	return changed

static func _cell(key: String) -> Vector2i:
	var parts := key.split(",")
	return Vector2i(int(parts[0]), int(parts[1]))

static func _key(at: Vector2i) -> String:
	return "%d,%d" % [at.x, at.y]

static func _by_row(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y or (a.y == b.y and a.x < b.x)

## Uncleared props' cells -> the prop.
static func _prop_cells(state: Dictionary, yard: Dictionary) -> Dictionary:
	var cleared := {}
	for c: String in state.get("cleared", []): cleared[c] = true
	var out := {}
	for p: Dictionary in yard.props:
		if cleared.has(p.anchor): continue
		for c: Vector2i in p.cells: out[c] = p
	return out

## Things on cells no longer free (off the map, on the path, a building, tilled soil, an uncleared prop) go.
static func _prune(state: Dictionary, yard: Dictionary, buildings: Dictionary) -> bool:
	if not state.has("wild"): return false
	var props := _prop_cells(state, yard)
	var changed := false
	for key: String in state.wild.keys():
		var at := _cell(key)
		if not yard.core.has(at) or yard.keep.has(at) or buildings.has(at) or key in state.tilled or props.has(at):
			state.wild.erase(key)
			changed = true
	return changed

static func _roll(tag: String) -> float:
	return float(ParcelFarm.hash32(tag)) / 4294967296.0

static func _step(rule_set: Dictionary, g: Dictionary, state: Dictionary, p: int, pid: String, yard: Dictionary, buildings: Dictionary) -> void:
	var wild: Dictionary = state.get("wild", {})
	var kinds: Dictionary = g.kinds
	var props := _prop_cells(state, yard) if not yard.is_empty() else {}
	# Wild things by cell (Vector2i -> the save's entry).
	var at_cell := {}
	for key: String in wild: at_cell[_cell(key)] = wild[key]
	var roomy := func(cell: Vector2i) -> bool:
		for d: Vector2i in AROUND:
			var n: Vector2i = cell + d
			var w = at_cell.get(n)
			if not yard.core.has(n) or buildings.has(n) or (props.has(n) and props[n].solid) or (w != null and spaced(g, w.k)):
				return false
		return true
	# 1. Growing up.
	if not yard.is_empty():
		var cells: Array = at_cell.keys()
		cells.sort_custom(_by_row)
		for cell: Vector2i in cells:
			var w: Dictionary = at_cell[cell]
			var rule: Dictionary = kinds.get(w.k, {})
			if not rule.has("grow") or p - int(w.at) < int(rule.after): continue
			if spaced(g, rule.grow) and not roomy.call(cell): continue
			w.k = rule.grow
			w.at = p
	# 2. Empty tilled soil going back.
	var t := period_start(rule_set, p)
	var idle: Dictionary = state.get("idle", {})
	var crops: Dictionary = state.get("crops", {})
	var back := {}
	for cell: String in state.tilled:
		if not crops.has(cell) and idle.has(cell) and t - int(idle[cell]) >= int(g.tilled_revert_hours) * HOUR: back[cell] = true
	if not back.is_empty():
		state.tilled = (state.tilled as Array).filter(func(c): return not back.has(c))
		for cell: String in back: idle.erase(cell)
	if yard.is_empty() or p < int(state.regrow.from): return
	# The refreshable cells.
	var tilled := {}
	for cell: String in state.tilled: tilled[_cell(cell)] = true
	var near := {}
	for group: Dictionary in [buildings, tilled]:
		for at: Vector2i in group:
			for d: Vector2i in AROUND: near[at + d] = true
	var elig := {}
	for at: Vector2i in yard.core:
		if not yard.keep.has(at) and not buildings.has(at) and not tilled.has(at) and not near.has(at): elig[at] = true
	var counts := {"occupied": wild.size(), "added": 0, "trees": 0}
	for at: Vector2i in elig:
		if props.has(at): counts.occupied += 1
	var cap := floori(elig.size() * float(g.max_share))
	var tree_cap := maxi(int(g.trees_min), floori(float(yard.core_count) / float(g.trees_per_cells)))
	var cleared := {}
	for c: String in state.get("cleared", []): cleared[c] = true
	var per_kind := {}
	for w: Dictionary in wild.values():
		per_kind[w.k] = int(per_kind.get(w.k, 0)) + 1
		if kinds.get(w.k, {}).get("tree", false): counts.trees += 1
	for q: Dictionary in yard.props:
		if q.role == PROP_TREE and not cleared.has(q.anchor): counts.trees += 1
	var room := func() -> bool: return counts.occupied < cap and counts.added < int(g.max_new)
	var fits := func(cell: Vector2i, kind: String) -> bool:
		var k: Dictionary = kinds[kind]
		if not elig.has(cell) or props.has(cell) or at_cell.has(cell): return false
		if k.get("edge_only", false) and not yard.band.has(cell): return false
		if k.get("tree", false) and counts.trees >= tree_cap: return false
		if k.has("max_share") and int(per_kind.get(kind, 0)) >= floori(elig.size() * float(k.max_share)): return false
		return not spaced(g, kind) or roomy.call(cell)
	var place := func(cell: Vector2i, kind: String) -> void:
		var w := {"k": kind, "at": p}
		wild[_key(cell)] = w
		at_cell[cell] = w
		counts.occupied += 1
		counts.added += 1
		per_kind[kind] = int(per_kind.get(kind, 0)) + 1
		if kinds[kind].get("tree", false): counts.trees += 1
		state.wild = wild
	var tag := func(what: String, cell: Vector2i) -> String: return "%s:%d:%s:%d,%d" % [pid, p, what, cell.x, cell.y]
	# 3. Sowing.
	var sowers: Array = at_cell.keys().filter(func(c): return kinds.get(at_cell[c].k, {}).has("seed"))
	sowers.sort_custom(_by_row)
	for cell: Vector2i in sowers:
		var k: Dictionary = kinds[at_cell[cell].k]
		if not (_roll(tag.call("seed", cell)) < float(k.seed)) or not room.call(): continue
		var r := int(k.seed_radius)
		var cand := []
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				var n := cell + Vector2i(dx, dy)
				if (dx != 0 or dy != 0) and fits.call(n, k.seed_kind): cand.append(n)
		if not cand.is_empty(): place.call(cand[ParcelFarm.hash32(tag.call("seedcell", cell)) % cand.size()], k.seed_kind)
	# 4. Spreading (what was there as the step began).
	var spreaders: Array = at_cell.keys().filter(func(c): return kinds.get(at_cell[c].k, {}).has("spread"))
	spreaders.sort_custom(_by_row)
	for cell: Vector2i in spreaders:
		var kind: String = at_cell[cell].k
		if not (_roll(tag.call("spread", cell)) < float(kinds[kind].spread)) or not room.call(): continue
		var cand := []
		for d: Vector2i in SIDES:
			if fits.call(cell + d, kind): cand.append(cell + d)
		if not cand.is_empty(): place.call(cand[ParcelFarm.hash32(tag.call("spreadcell", cell)) % cand.size()], kind)
	# 5. New things: each free cell's roll picks what (if anything), then they go in another roll's order.
	var born := []
	for cell: Vector2i in elig:
		if props.has(cell) or at_cell.has(cell): continue
		var r := _roll(tag.call("spawn", cell))
		var acc := 0.0
		for kind: String in g.spawn:
			if kinds[kind].get("edge_only", false) and not yard.band.has(cell): continue
			acc += float(kinds[kind].chance)
			if r < acc:
				born.append([cell, kind, ParcelFarm.hash32(tag.call("order", cell))])
				break
	born.sort_custom(func(a, b): return a[2] < b[2] or (a[2] == b[2] and _by_row(a[0], b[0])))
	for b: Array in born:
		if not room.call(): break
		if fits.call(b[0], b[1]): place.call(b[0], b[1])
