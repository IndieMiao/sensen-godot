extends SceneTree
## SEN-C-874: the guide's step on a bought parcel with no sale yet, and the first parcel's for comparison (headless):
##   godot --headless --path . --script res://tools/dev/dynamic_farm/c874_guide_probe.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Guide = preload("res://modules/dynamic_farm/parcel_guide.gd")
const Tasks = preload("res://modules/dynamic_farm/parcel_tasks.gd")
const T0 := 1797307200000
func _initialize() -> void:
	var rules := ParcelFarm.rules()
	var s: Dictionary = ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0)
	s.merge({"level": 6, "coins": 100000, "bought": {"nth": 1, "at": T0, "cells": 200, "paid": {"coins": 5000, "items": {"wood": 40, "stone": 40}}, "line": "crab_pots", "line_at": T0, "carry": 10}}, true)
	var b := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(s)))
	print("C874 save: welcomed_at=", b.get("welcomed_at"), " house=", b.get("house"), " sales=", b.get("sales"), " bought=", ParcelFarm.bought(b), " seeds=", b.bag.get("seed_carrot", 0))
	var st := Guide.step(b, T0)
	print("C874 bought sales=0: stage=", Guide.stage(b, T0), " step=", st, " tip=\"", Guide.text(st), "\" task_row=", Tasks.current(b, T0))
	var w := ParcelFarm.apply(rules, b, [{"type": "place_building", "building": "well", "x": 4, "y": 4, "rotation": 0}], T0)
	if w.ok:
		var st2 := Guide.step(w.state, T0)
		print("C874 bought after well: stage=", Guide.stage(w.state, T0), " step=", st2, " tip=\"", Guide.text(st2), "\"")
	var c := ParcelFarm.apply(rules, b, [{"type": "place_building", "building": "cottage", "x": 4, "y": 4, "rotation": 0}], T0)
	print("C874 bought place cottage: ok=", c.ok, " code=", c.get("code"), " detail=", c.get("detail"))
	var first := b.duplicate(true); first.erase("bought")
	var sf := Guide.step(first, T0)
	print("C874 first sales=0: stage=", Guide.stage(first, T0), " step=", sf, " tip=\"", Guide.text(sf), "\" task_row=", Tasks.current(first, T0))
	var sold := b.duplicate(true); sold.sales = 3; sold.gathered = {"x": T0}
	var ss := Guide.step(sold, T0)
	print("C874 bought sales=3: stage=", Guide.stage(sold, T0), " step=", ss, " tip=\"", Guide.text(ss), "\"")
	quit()
