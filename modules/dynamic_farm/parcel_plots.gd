extends RefCounted
## SEN-C-779 (final plan SEN-C-748 attachment-8902 §10, R31–R35): the second and third parcel, the client copy of
## server/src/parcels/new_plots.ts. The second parcel sells from farm `levels[0]` (6), the third from `levels[1]` (14); three
## held at most. Bought whole (owner SEN-Q-1249 C): the land is the core cells × `core_ratio` (0.28) to `round_to` (10),
## within `min`–`max` (160–400), and it cannot be expanded. The price is `prices[nth]` at `ref_cells` (200), with the cells.
## The parcel's line (R33; owner SEN-Q-1233 ④: the player picks one of three; items and sums per the planner's SEN-C-815 list,
## §3, §5) makes `line_value[nth]` coins of its item a day at `ref_cells`, with the cells: a batch is (the day's value + the
## parcel's carry) ÷ the price, the rest carried (`bought.carry`, half a price when bought), all whole numbers; kept for
## `line_batches` days at most (2). The save's `bought` (absent on the first parcel) says which parcel it is, its cells, what was
## paid, its line and the carry. No weeds and no tilled ground taken back there (R34).

const DAY_MS := 86400000
## The lines' names (SEN-Q-1233 ④; English first drafts, PM finalises them per SEN-C-45).
const LINE_NAMES := {"crab_pots": "Crab Pots", "grape_trellis": "Grape Trellis", "greenhouse": "Greenhouse"}

## The rules' `new_plots` read with the server's bounds (new_plots.ts parseNewPlotRules): {} when absent, null when out of
## them. `sell_prices` is the economy's (a line's item must sell).
static func parse(raw: Variant, sell_prices: Dictionary) -> Variant:
	if raw == null: return {}
	if not raw is Dictionary or not raw.get("levels") is Array or (raw.levels as Array).is_empty() or raw.levels.size() > 8: return null
	var levels := []
	for l in raw.levels:
		if not _whole(l, levels.back() if not levels.is_empty() else 1, 99): return null
		levels.append(int(l))
	var n := levels.size()
	if not (raw.get("core_ratio") is float or raw.get("core_ratio") is int) or not (float(raw.core_ratio) > 0.0 and float(raw.core_ratio) <= 1.0) \
			or not _whole(raw.get("round_to"), 1, 1000) or not _whole(raw.get("min"), 1, 8192) or not _whole(raw.get("max"), int(raw.get("min", 1)), 8192) \
			or not _whole(raw.get("default_core"), 1, 8192) or not _whole(raw.get("min_core"), 0, 8192) or not _whole(raw.get("ref_cells"), 1, 8192) \
			or not raw.get("prices") is Array or raw.prices.size() != n or not raw.get("line_value") is Array or raw.line_value.size() != n \
			or not _whole(raw.get("line_batches"), 1, 30) or not (raw.get("refund") is float or raw.get("refund") is int) \
			or float(raw.refund) < 0.0 or float(raw.refund) > 1.0 or not raw.get("lines") is Dictionary or (raw.lines as Dictionary).is_empty() \
			or not raw.get("resource_points") is Dictionary:
		return null
	var prices := []
	for p in raw.prices:
		if not p is Dictionary or not _whole(p.get("coins"), 0, 10000000) or not p.get("items") is Dictionary: return null
		var items := {}
		for item in p.items:
			if not item is String or not _whole(p.items[item], 1, 9999): return null
			items[item] = int(p.items[item])
		prices.append({"coins": int(p.coins), "items": items})
	var values := []
	for v in raw.line_value:
		if not _whole(v, 0, 1000000): return null
		values.append(int(v))
	var lines := {}
	for id in raw.lines:
		var line = raw.lines[id]
		if not id is String or not line is Dictionary or not sell_prices.has(line.get("item")): return null
		lines[id] = {"item": str(line.item)}
	return {"levels": levels, "core_ratio": float(raw.core_ratio), "round_to": int(raw.round_to), "min": int(raw.min), "max": int(raw.max),
		"default_core": int(raw.default_core), "min_core": int(raw.min_core), "ref_cells": int(raw.ref_cells), "prices": prices,
		"line_value": values, "line_batches": int(raw.line_batches), "refund": float(raw.refund), "lines": lines,
		"resource_points": (raw.resource_points as Dictionary).duplicate(true)}

## The land of a bought parcel with `core` core cells (R31).
static func cells(plots: Dictionary, core: int) -> int:
	var raw := int(floor(float(core) * float(plots.core_ratio) / float(plots.round_to) + 0.5)) * int(plots.round_to)
	return clampi(raw, int(plots.min), int(plots.max))

## A bought parcel's line value a day (whole coins); 0 when the rules no longer have its tier or line.
static func value(rule_set: Dictionary, nth: int, cells_: int, line: String) -> int:
	var plots: Dictionary = rule_set.get("new_plots", {})
	if plots.is_empty() or not plots.lines.has(line) or nth < 1 or nth > (plots.line_value as Array).size(): return 0
	return int(plots.line_value[nth - 1]) * cells_ / int(plots.ref_cells)

## The line's item's price (1 at least).
static func price(rule_set: Dictionary, line: String) -> int:
	return maxi(1, int(rule_set.economy.sell_prices.get(rule_set.new_plots.lines[line].item, 1)))

## "About N a day": (2 × value + price) ÷ (2 × price), whole (SEN-C-815 §3).
static func per_day(rule_set: Dictionary, nth: int, cells_: int, line: String) -> int:
	var v := value(rule_set, nth, cells_, line)
	if v <= 0: return 0
	var p := price(rule_set, line)
	return (2 * v + p) / (2 * p)

## The save's `bought` read as the server reads it (boughtOf): {} when absent or malformed (the first parcel).
static func bought_of(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not _whole(raw.get("nth"), 1, 8) or not _number(raw.get("at")) or not _whole(raw.get("cells"), 1, 8192) \
			or not raw.get("paid") is Dictionary or not _whole(raw.paid.get("coins"), 0, 1000000000) or not raw.paid.get("items") is Dictionary \
			or not raw.get("line") is String or not _number(raw.get("line_at")):
		return {}
	var items := {}
	for item in raw.paid.items:
		if item is String and _whole(raw.paid.items[item], 1, 1000000): items[item] = int(raw.paid.items[item])
	return {"nth": int(raw.nth), "at": int(raw.at), "cells": int(raw.cells), "paid": {"coins": int(raw.paid.coins), "items": items},
		"line": str(raw.line), "line_at": int(raw.line_at), "carry": int(raw.carry) if _whole(raw.get("carry"), 0, 1000000000) else 0}

## Batches the line has made by `now` (line_batches at most) and when the next one is done: {batches, next_at}.
static func ready(rule_set: Dictionary, b: Dictionary, now: int) -> Dictionary:
	var plots: Dictionary = rule_set.get("new_plots", {})
	if plots.is_empty() or not plots.lines.has(b.line): return {"batches": 0, "next_at": int(b.line_at) + DAY_MS}
	var batches := mini(int(plots.line_batches), maxi(0, int(floor(float(now - int(b.line_at)) / DAY_MS))))
	return {"batches": batches, "next_at": int(b.line_at) + (batches + 1) * DAY_MS}

## Collects the line into `bag` (in place, `b` too): {item: n}, or {} when nothing is done yet. Full (line_batches), it counts
## again from now; else on by whole days.
static func collect(rule_set: Dictionary, b: Dictionary, bag: Dictionary, now: int) -> Dictionary:
	var batches := int(ready(rule_set, b, now).batches)
	var v := value(rule_set, int(b.nth), int(b.cells), str(b.line)) if batches > 0 else 0
	if v <= 0: return {}
	var plots: Dictionary = rule_set.new_plots
	var item: String = plots.lines[b.line].item
	var p := price(rule_set, str(b.line))
	var n := 0
	var carry := int(b.get("carry", 0)) % p
	for i in batches:
		n += (v + carry) / p
		carry = (v + carry) % p
	bag[item] = int(bag.get(item, 0)) + n
	b.carry = carry
	b.line_at = now if batches >= int(plots.line_batches) else int(b.line_at) + batches * DAY_MS
	return {item: n}

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _whole(value: Variant, low: int, high: int) -> bool:
	return _number(value) and float(value) == floorf(float(value)) and float(value) >= low and float(value) <= high
