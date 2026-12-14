extends UiDrawer
## Scott's land sheet (SEN-C-776, final plan §10 R29–R31; LOCK-16 reconsidered, owner SEN-Q-1231: Scott's panel gets an
## Expand Land key), built like his farm upgrade sheet (parcel_upgrade.gd, LOCK-10 NEED-TILEs reused): `Land 120 → 150`
## (the parcel's land now and after the next step) · Needs (the step's Timber and Stone, then Coins) · the full-width
## Expand key · Close. Below the step's farm level the key is grey `Farm Lv3 needed`; short of a need it is a grey `Expand`
## (the amber tile shows the gap; a tap shakes it and flashes that tile). Every step bought: `Land 300`, `All land open`,
## no key. Numbers are the rules' `land` for this parcel's cap (ParcelFarm.land_cap: the cap the server noted on entering);
## the key only reports (`expand_requested`), the town sends `expand_land`. Copy for PM to finalise (C-45).

signal expand_requested

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const HEIGHT := 360.0
const TOP_HEIGHT := 200.0
const COPY := {"title": "Land %d → %d", "top": "Land %d", "top_line": "All land open", "needs": "Needs", "expand": "Expand",
	"level": "Farm Lv%d needed", "close": "Close", "key": "Expand Land", "done": "Land +%d"}

var farm := {}
var title: Label
var subtitle: Label
var needs: VBoxContainer
var button: UiCommandButton
var _tiles: UiNeedGrid
## The parcel's core cells when known (< 1: the cap the server noted), as ParcelFarm.land_cap reads it.
var core := -1

func _init(farm_: Dictionary, core_ := -1) -> void:
	super(HEIGHT)
	pad = 16.0
	core = core_
	title = UiKit.label("", UiTokens.STYLE_C14_XB)
	title.name = "Title"
	body.add_child(title)
	subtitle = UiKit.label(COPY.top_line, UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
	body.add_child(subtitle)
	needs = VBoxContainer.new()
	needs.name = "Needs"
	needs.add_theme_constant_override(&"separation", 10)
	_gap(needs, 4.0)
	needs.add_child(UiKit.label(COPY.needs, UiTokens.STYLE_C12_XB))
	_tiles = UiNeedTile.grid([])
	needs.add_child(_tiles)
	body.add_child(needs)
	var room := Control.new()
	room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(room)
	button = UiCommandButton.new(COPY.expand)
	button.name = "Expand"
	button.sends = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.activated.connect(func(): expand_requested.emit())
	button.unavailable_pressed.connect(func(_r: String): refuse())
	body.add_child(button)
	_gap(body, 6.0)
	var close := UiDismissButton.new(COPY.close)
	close.name = "Close"
	close.pressed.connect(func(): close_requested.emit())
	body.add_child(close)
	refresh(farm_)

## A toast sits over the key (q(16)), or at the foot when every step is bought.
func action_area() -> Control: return button if button != null and button.is_visible_in_tree() else null

## What the sheet shows for a farm (pure; tests read it): {title, top, cells, tiles: [{id, name, have, need}], reason}.
## `reason` is "" when the step can be bought, `Farm Lv3 needed` below its level, else `Expand` when a need is short.
static func model(rules: Dictionary, farm_: Dictionary, core_ := -1) -> Dictionary:
	var area := ParcelFarm.land_area(rules, farm_, core_)
	var offer := ParcelFarm.next_land(rules, farm_, core_)
	if offer.is_empty(): return {"title": COPY.top % maxi(area, 0), "top": true, "cells": 0, "tiles": [], "reason": ""}
	var bag: Dictionary = farm_.get("bag", {})
	var tiles: Array = []
	for item: String in offer.items:
		tiles.append({"id": item, "name": ParcelItems.name_of(item), "have": int(bag.get(item, 0)), "need": int(offer.items[item])})
	tiles.append({"id": "coins", "name": "Coins", "have": int(farm_.get("coins", 0)), "need": int(offer.coins)})
	var reason := ""
	if ParcelFarm.farm_level(farm_) < int(offer.level): reason = COPY.level % int(offer.level)
	elif tiles.any(func(t: Dictionary): return int(t.have) < int(t.need)): reason = COPY.expand
	return {"title": COPY.title % [area, area + int(offer.cells)], "top": false, "cells": int(offer.cells), "tiles": tiles,
		"reason": reason}

## New farm from the store: the tiles and the key follow it.
func refresh(farm_: Dictionary) -> void:
	farm = farm_
	var m := model(ParcelFarm.rules(), farm, core)
	title.text = str(m.title)
	subtitle.visible = bool(m.top)
	needs.visible = not bool(m.top)
	button.visible = not bool(m.top)
	height = TOP_HEIGHT if bool(m.top) else HEIGHT
	for c in _tiles.get_children():
		_tiles.remove_child(c)
		c.queue_free()
	for t: Dictionary in m.tiles:
		var icon := UiArt.COIN if t.id == "coins" else ParcelItems.icon_of(str(t.id))
		var tile := UiNeedTile.new(str(t.name), int(t.have), int(t.need), UiNeedTile.Size.L, icon)
		tile.name = ("Need_%s" % t.id).validate_node_name()
		_tiles.add_child(tile)
	button.reason = str(m.reason)

## MS-02: the grey key shakes and the first short need flashes amber.
func refuse() -> void:
	UiHandInRow.refuse(button, _tiles.get_children())

func _gap(parent: Control, h: float) -> void:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size.y = h
	parent.add_child(c)
