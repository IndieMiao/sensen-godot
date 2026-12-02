extends RefCounted
## C-307: how the yard's refreshed things (the save's `wild`, ParcelRegrow) are drawn, in FarmScenery's layout form so
## FarmScenery.build batches them like the yard's own props. Each kind's models and size are `regrowth` in
## assets/farm/data/dynamic_farm_art.json: placeholders from the yard and grove models until SEN-C-308's regrowth
## models are merged (then only that section changes). A model is turned and sized from its cell alone, so a thing
## looks the same on every visit and on every device: `fit` sizes it to a share of the cell, as the yard's props
## (FarmCoreObstacles._fit_cell); `scale` is a plain scale, turned in quarter turns, as the yard's trees.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ART_PATH := "res://assets/farm/data/dynamic_farm_art.json"
const INVENTORY_PATH := "res://assets/dynamic_farm/499-art-inventory.json"

static var _art := {}
static var _inventory := {}
static var _fit := 0.98

## The `regrowth` section: kind -> {ids, fit: [low, high] | scale: [low, high]}; {} when the file has none.
static func art() -> Dictionary:
	if _art.is_empty():
		var raw = JSON.parse_string(FileAccess.get_file_as_string(ART_PATH))
		_art = raw.get("regrowth", {}) if raw is Dictionary and raw.get("regrowth") is Dictionary else {}
	return _art

## The scenery inventory's records by model id (bounds, triangles, collision profile).
static func inventory() -> Dictionary:
	if _inventory.is_empty():
		var raw = JSON.parse_string(FileAccess.get_file_as_string(INVENTORY_PATH))
		if raw is Dictionary:
			for record: Dictionary in raw.get("assets", []): _inventory[record.id] = record
			_fit = float(raw.get("collision_fit_fraction", _fit))
	return _inventory

## The inventory's collision_fit_fraction (FarmScenery.build binds the yard's props with it).
static func fit_fraction() -> float:
	inventory()
	return _fit

## A number in [0, 1) from `key` (ParcelFarm.hash32).
static func _unit(key: String) -> float:
	return float(ParcelFarm.hash32(key)) / 4294967296.0

## The layout items for `wild` ({"x,y": {k, at}}): {asset, role, kind, cell, cells, transform, solid, shadow, triangles},
## by row then x. `solid` is the rules' (a sapling is drawn from a tree model but never blocks); a kind or model the
## art does not know is left out.
static func layout(wild: Dictionary, walk: RefCounted, regrow: Dictionary) -> Array:
	var items := []
	var cells := []
	for key: String in wild:
		var cell = ParcelFarm.parse_key(key)
		if cell != null: cells.append(cell)
	cells.sort_custom(func(a: Vector2i, b: Vector2i): return a.y < b.y or (a.y == b.y and a.x < b.x))
	for cell: Vector2i in cells:
		var key := ParcelFarm.key(cell)
		var kind: String = wild[key].k
		var spec: Dictionary = art().get(kind, {})
		var ids: Array = spec.get("ids", [])
		if ids.is_empty(): continue
		var asset: String = ids[ParcelFarm.hash32("wild:%s:%s:model" % [key, kind]) % ids.size()]
		var record: Dictionary = inventory().get(asset, {})
		if record.is_empty(): continue
		var rule: Dictionary = regrow.get("kinds", {}).get(kind, {})
		var turn := _unit("wild:%s:%s:turn" % [key, kind])
		var size := _unit("wild:%s:%s:size" % [key, kind])
		var at: Vector3 = walk.point(cell)
		var transform: Transform3D
		if spec.has("scale"):
			var basis := Basis(Vector3.UP, float(int(turn * 4.0)) * PI * 0.5)
			transform = Transform3D(basis.scaled(Vector3.ONE * lerpf(float(spec.scale[0]), float(spec.scale[1]), size)), at)
		else:
			var fit: Array = spec.get("fit", [0.76, 0.95])
			var basis := Basis(Vector3.UP, turn * TAU)
			var low: Array = record.bounds_godot_m[0]
			var high: Array = record.bounds_godot_m[1]
			var box := Transform3D(basis, Vector3.ZERO) * AABB(Vector3(low[0], low[1], low[2]), Vector3(high[0], high[1], high[2]) - Vector3(low[0], low[1], low[2]))
			var extent := box.position.abs().max(box.end.abs())
			var scale_value: float = walk.cell_m * 0.5 * lerpf(float(fit[0]), float(fit[1]), size) / maxf(extent.x, extent.z)
			transform = Transform3D(basis.scaled(Vector3.ONE * scale_value), at)
		var solid := bool(rule.get("solid", false))
		items.append({"asset": asset, "role": "tree" if rule.get("tree", false) else kind, "kind": kind, "cell": cell, "cells": [cell],
			"transform": transform, "solid": solid, "shadow": solid, "triangles": int(record.get("triangles", 0))})
	return items
