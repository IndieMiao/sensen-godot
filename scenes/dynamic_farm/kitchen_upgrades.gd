extends "res://scenes/dynamic_farm/shop_panel.gd"
## Scott's kitchen upgrades (SEN-C-225, 0.4.7): the three the owner's table prices (SEN-C-223 §4.3, SEN-Q-342) and SEN-C-220
## drew (D-552 §4, SEN-Q-343), opened from his greeting's `Kitchen` key. Built from the kit's pieces as his farm upgrade
## sheet (parcel_upgrade.gd): `Kitchen Upgrades` over one card per upgrade in the rules' order — its P0 icon, name, effect
## line, its materials and coins as NEED-TILE S (LOCK-10) and one key, `Buy` or the first gap on it in the server's order
## (`Cottage needed`, `Farm Lv3 needed`, `Need 4 more Timber`, `Need 120 more coins`); a bought one reads `Built` and has
## no key. A grey key shakes and the first short tile flashes (C-185 M-02's exception: no toast for the key's own words).
## Numbers are the rules' (`kitchen.upgrades`); the key only reports (`buy_requested`), the town sends
## `buy_kitchen_upgrade`. Copy as PM finalised it on SEN-C-225#11 (C-45).
## SEN-C-684 (design SEN-C-682 D-1848, owner SEN-Q-1079; LOCK-16 reconsidered, dynamic farm only): no longer a bottom
## drawer but the 336-wide modal panel (shop_panel.gd), as Scott's Animals: `Kitchen Upgrades` is its name tag, ✕ takes
## the foot's Close, `hero_home` stands in for its own hero; the cards as they were, scrolling in the panel when they do
## not fit; the toasts under the panel's foot.

signal buy_requested(upgrade: String)

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const Upgrade = preload("res://scenes/dynamic_farm/parcel_upgrade.gd")
const ICONS := {"spice_rack": "res://assets/p0/icons/spice_rack.svg", "warming_cabinet": "res://assets/p0/icons/cabinet.svg",
	"extension": "res://assets/p0/icons/stove.svg"}
const ICON := 40.0
const KEY_H := 32.0
const CARD_GAP := 10
const CARD_RADIUS := 16.0
const CARD_PAD := 10.0

var farm := {}
## The cards' scroll (the panel's scrolling part).
var scroll: ScrollContainer
## Each card by upgrade, and the key of each one not yet built (tests read them).
var cards := {}
var keys := {}
var _list: VBoxContainer

func _init(farm_: Dictionary) -> void:
	super(KitchenCopy.UPGRADES_TITLE, UiArt.hero("home"))
	name = "KitchenUpgrades"
	_list = VBoxContainer.new()
	_list.name = "Cards"
	_list.add_theme_constant_override(&"separation", CARD_GAP)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll = scrolling(_list)
	refresh(farm_)

## What the sheet shows for a farm (pure; tests read it): one entry per upgrade in the rules' order, {id, name, effect,
## built, tiles: [{id, name, have, need}] (materials, then Coins), reason}. `reason` is the first gap, "" when it can be
## bought (or is built), as the server refuses (ParcelKitchen.upgrade_refusal).
static func model(rules: Dictionary, farm_: Dictionary) -> Array:
	var k: Dictionary = rules.get("kitchen", {})
	var out: Array = []
	var bag: Dictionary = farm_.get("bag", {})
	for id: String in k.get("upgrades", {}):
		var rule: Dictionary = k.upgrades[id]
		var tiles: Array = []
		for item: String in rule.items:
			tiles.append({"id": item, "name": ParcelItems.name_of(item), "have": int(bag.get(item, 0)), "need": int(rule.items[item])})
		tiles.append({"id": "coins", "name": "Coins", "have": int(farm_.get("coins", 0)), "need": int(rule.coins)})
		var refusal := Kitchen.upgrade_refusal(k, farm_, id, ParcelFarm.has_home(farm_))
		out.append({"id": id, "name": str(KitchenCopy.UPGRADES.get(id, id)), "effect": KitchenCopy.upgrade_effect(id, int(k.get("cabinet", 0))),
			"built": str(refusal.get("code", "")) == "ALREADY_BUILT", "tiles": tiles, "reason": reason_of(refusal, tiles)})
	return out

## A refusal in the key's words (LOCK-10, the town's and the upgrade sheet's forms); "" when there is none.
static func reason_of(refusal: Dictionary, tiles: Array) -> String:
	var d: Dictionary = refusal.get("detail", {})
	match str(refusal.get("code", "")):
		"NO_HOUSE": return KitchenCopy.COTTAGE_NEEDED
		"CONDITION_NOT_MET": return "Farm Lv%d needed" % int(d.min_level)
		"NOT_ENOUGH":
			var item := str(d.item)
			for t: Dictionary in tiles:
				if t.id == item: return Upgrade.COPY.short % [int(d.need) - int(d.have), str(t.name)]
			return Upgrade.COPY.short % [int(d.need) - int(d.have), ParcelItems.name_of(item)]
		"NOT_ENOUGH_COINS": return Upgrade.COPY.coins % (int(d.need) - int(d.coins))
	return ""

## M-06 on opening: the cards.
func entering() -> Array: return cards.values()

## New farm from the store: the cards follow it.
func refresh(farm_: Dictionary) -> void:
	farm = farm_
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	cards = {}
	keys = {}
	for entry: Dictionary in model(ParcelFarm.rules(), farm):
		var card := _card(entry)
		_list.add_child(card)
		cards[entry.id] = card

func _card(entry: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.name = "Card_%s" % entry.id
	var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, CARD_RADIUS, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT)
	card.add_theme_stylebox_override(&"panel", box.with_margins(CARD_PAD, CARD_PAD, CARD_PAD, CARD_PAD))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	card.add_child(row)
	var icon := UiKit.icon(load(str(ICONS.get(entry.id, ICONS.extension))), ICON)
	icon.name = "Icon"
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(icon)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override(&"separation", 4)
	row.add_child(col)
	var name_ := UiKit.label(str(entry.name), UiTokens.STYLE_ROW_TITLE_XB15)
	name_.name = "Name"
	col.add_child(name_)
	var effect := UiKit.label(str(entry.effect), UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
	effect.name = "Effect"
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(effect)
	if bool(entry.built):
		var built := UiKit.label(KitchenCopy.BUILT, UiTokens.STYLE_C12_XB, UiTokens.COLOR_SECONDARY)
		built.name = "Built"
		col.add_child(built)
		return card
	var tiles: Array = []
	for t: Dictionary in entry.tiles:
		var art: Texture2D = UiArt.COIN if t.id == "coins" else ParcelItems.icon_of(str(t.id))
		var tile := UiNeedTile.new(str(t.name), int(t.have), int(t.need), UiNeedTile.Size.S, art)
		tile.name = "Need_%s" % t.id
		tiles.append(tile)
	var flow := UiNeedTile.group(tiles)
	flow.name = "Needs"
	col.add_child(flow)
	var key := UiCommandButton.new(KitchenCopy.BUY, UiCommandButton.Kind.PRIMARY, true)
	key.name = "Buy"
	key.custom_minimum_size.y = KEY_H
	key.sends = true
	key.reason = str(entry.reason)
	var id := str(entry.id)
	key.activated.connect(func(): buy_requested.emit(id))
	key.unavailable_pressed.connect(func(_r: String): _refused(key, tiles))
	col.add_child(key)
	keys[id] = key
	return card

## M-02: the grey key shakes and the first short tile flashes amber; nothing is sent.
func _refused(key: Control, tiles: Array) -> void:
	UiMotion.shake(key)
	for t in tiles:
		var tile := t as UiNeedTile
		if tile != null and tile.state() == UiNeedTile.State.SHORT:
			UiMotion.flash(tile, UiTokens.COLOR_AMBER)
			return
