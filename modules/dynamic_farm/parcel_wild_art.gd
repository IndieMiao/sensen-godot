extends RefCounted
## C-307: how the yard's refreshed things (the save's `wild`, ParcelRegrow) are drawn, in FarmScenery's layout form so
## FarmScenery.build batches them like the yard's own props. Each kind's models and size are `regrowth` in
## assets/farm/data/dynamic_farm_art.json. C-345: saplings, young trees and fallen branches are SEN-C-308's models
## (`regrowth.models`, assets/dynamic_farm/regrowth/, drawn with FarmArt's vertex-colour material, V-1016); weeds, grass,
## stones and grown trees are the yard's and the groves' models (499-art-inventory.json). A model is turned and sized
## from its cell alone, so a thing looks the same on every visit and on every device: `fit` sizes it to a share of the
## cell, as the yard's props (FarmCoreObstacles._fit_cell); `scale` is a plain scale, turned in quarter turns, as the
## yard's trees. A kind with `species` picks its model by the cell alone (not the kind), so a cell's tree stays the same
## species as it grows: the tree kinds list their models in the same species order.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ART_PATH := "res://assets/farm/data/dynamic_farm_art.json"
const INVENTORY_PATH := "res://assets/dynamic_farm/499-art-inventory.json"

static var _art := {}
static var _inventory := {}
static var _fit := 0.98
## C-345: the regrowth models' records by id, made once from their meshes (FarmScenery's inventory form plus `mesh`).
static var _models := {}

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

## The record of model `asset`: the scenery inventory's, else a regrowth model's (`regrowth.models`): {id, path, mesh,
## triangles, bounds_godot_m from the mesh, collision_proxy from the art file}; {} when neither knows it or its mesh will
## not load.
static func model_record(asset: String) -> Dictionary:
	var known: Dictionary = inventory().get(asset, {})
	if not known.is_empty(): return known
	if _models.has(asset): return _models[asset]
	var spec = art().get("models", {}).get(asset)
	if not spec is Dictionary or not spec.get("collision_proxy") is Dictionary: return {}
	var path := str(spec.get("path", ""))
	var scene := load(path) as PackedScene if ResourceLoader.exists(path) else null
	if scene == null: return {}
	var root := scene.instantiate()
	var found := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D: found.push_front(root)
	var mesh: Mesh = (found[0] as MeshInstance3D).mesh if found.size() == 1 else null
	root.free()
	if mesh == null or mesh.get_surface_count() != 1: return {}
	var arrays := mesh.surface_get_arrays(0)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var box := mesh.get_aabb()
	var out := {"id": asset, "path": path, "mesh": mesh,
		"triangles": (indices.size() if not indices.is_empty() else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3,
		"bounds_godot_m": [[box.position.x, box.position.y, box.position.z], [box.end.x, box.end.y, box.end.z]],
		"collision_proxy": spec.collision_proxy}
	_models[asset] = out
	return out

## A number in [0, 1) from `key` (ParcelFarm.hash32).
static func _unit(key: String) -> float:
	return float(ParcelFarm.hash32(key)) / 4294967296.0

## The layout items for `wild` ({"x,y": {k, at}}): {asset, role, kind, cell, cells, transform, solid, shadow, triangles},
## plus `mesh` and `collision_proxy` for a regrowth model, by row then x. `solid` is the rules' (a sapling never blocks);
## a kind or model the art does not know is left out.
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
		var pick := "wild:%s:species" % key if spec.get("species", false) else "wild:%s:%s:model" % [key, kind]
		var asset: String = ids[ParcelFarm.hash32(pick) % ids.size()]
		var record := model_record(asset)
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
		var item := {"asset": asset, "role": "tree" if rule.get("tree", false) else kind, "kind": kind, "cell": cell, "cells": [cell],
			"transform": transform, "solid": solid, "shadow": solid, "triangles": int(record.get("triangles", 0))}
		if record.get("mesh") is Mesh:
			item.mesh = record.mesh
			item.collision_proxy = record.collision_proxy
		items.append(item)
	return items
