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
## C-704 (SEN-C-701 design v2 §2 / §4, owner SEN-Q-1125; LOCK-10 and LOCK-16 as it scopes them, dynamic farm only): each
## card is the kit's HAND-IN row (UiHandInRow): its icon, name and effect line, the key top right (`Buy`; `Built` in its
## place once bought), the materials and coins under them in four equal columns. Short of materials or coins the key is a
## grey `Buy` with no gap written (the amber tile shows it); `Cottage needed` and `Farm Lv4 needed` stay on the key, gates
## before gaps as the server refuses. Panel, icon, name, effect line and price unchanged. A long gate key folds the lines
## no more than `Buy` does (V-2536 ③, the author's pick: the effect line does not fold for it): the key takes the narrow
## side padding (UiCommandButton.fit_text, as the Blueprints cards' keys; same type size), so `Farm Lv5 needed` is 106
## wide and leaves `Warming Cabinet` / `2nd stove · +3 recipes` their one line. The Spice Rack's `+3 recipes · better
## dishes` is wider than the lines' room beside any key (Buy too) and folds onto a second line rather than leave the card.
## SEN-C-777 (C-748 final §8; LOCK-16 reused): the upgrades open at Cooking 3 / 6 / 10 too (`Cooking Lv6 needed` after the farm
## level), and the processing queue's upgrade (R22, `Processing Queue`, FarmUpgradeCard) follows the kitchen's three as a
## fourth card; its key reports `upgrade_requested` (the town sends `buy_farm_upgrade`).

signal buy_requested(upgrade: String)
signal upgrade_requested(upgrade: String)

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const FarmUpgradeCard = preload("res://scenes/dynamic_farm/farm_upgrade_card.gd")
## SEN-C-777: the farm upgrade on this panel.
const FARM_UPGRADE := "queue"
const ICONS := {"spice_rack": "res://assets/p0/icons/spice_rack.svg", "warming_cabinet": "res://assets/p0/icons/cabinet.svg",
	"extension": "res://assets/p0/icons/stove.svg"}
const ICON := 40.0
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
## built, tiles: [{id, name, have, need}] (materials, then Coins), reason}. `reason` is the key's grey words in the
## server's order (ParcelKitchen.upgrade_refusal), "" when it can be bought (or is built).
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
		var refusal := Kitchen.upgrade_refusal(k, farm_, id, ParcelFarm.has_home(farm_), rules)
		out.append({"id": id, "name": str(KitchenCopy.UPGRADES.get(id, id)), "effect": KitchenCopy.upgrade_effect(id, int(k.get("cabinet", 0))),
			"built": str(refusal.get("code", "")) == "ALREADY_BUILT", "tiles": tiles, "reason": reason_of(refusal)})
	return out

## A refusal in the key's words; "" when there is none. A gate is written (`Cottage needed`, `Farm Lv4 needed`, LOCK-10);
## short of a material or coins the key keeps its verb, grey (C-704, SEN-Q-1125: the amber tile shows the gap).
static func reason_of(refusal: Dictionary) -> String:
	var d: Dictionary = refusal.get("detail", {})
	match str(refusal.get("code", "")):
		"NO_HOUSE": return KitchenCopy.COTTAGE_NEEDED
		"CONDITION_NOT_MET": return "Farm Lv%d needed" % int(d.min_level)
		"SKILL_LOW": return FarmUpgradeCard.reason_of(refusal)
		"NOT_ENOUGH", "NOT_ENOUGH_COINS": return KitchenCopy.BUY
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
	# SEN-C-777: the processing queue's upgrade last.
	var up := FarmUpgradeCard.model(ParcelFarm.rules(), farm, FARM_UPGRADE)
	if up.is_empty(): return
	var card := FarmUpgradeCard.card(up, func(id: String): upgrade_requested.emit(id))
	_list.add_child(card)
	cards[up.id] = card
	if card.get_meta(&"key") != null: keys[up.id] = card.get_meta(&"key")

func _card(entry: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.name = "Card_%s" % entry.id
	var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, CARD_RADIUS, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT)
	card.add_theme_stylebox_override(&"panel", box.with_margins(CARD_PAD, CARD_PAD, CARD_PAD, CARD_PAD))
	var row := UiHandInRow.new()
	card.add_child(row)
	var icon := UiKit.icon(load(str(ICONS.get(entry.id, ICONS.extension))), ICON)
	icon.name = "Icon"
	row.set_picture(icon)
	var name_ := UiKit.label(str(entry.name), UiTokens.STYLE_ROW_TITLE_XB15)
	name_.name = "Name"
	name_.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # beside a long grey key it folds; the key keeps its size
	row.lines.add_child(name_)
	var effect := UiKit.label(str(entry.effect), UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
	effect.name = "Effect"
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.lines.add_child(effect)
	if bool(entry.built):
		var built := UiKit.label(KitchenCopy.BUILT, UiTokens.STYLE_C12_XB, UiTokens.COLOR_SECONDARY)
		built.name = "Built"
		row.set_key(built)
		return card
	var tiles: Array = []
	for t: Dictionary in entry.tiles:
		var art: Texture2D = UiArt.COIN if t.id == "coins" else ParcelItems.icon_of(str(t.id))
		var tile := UiNeedTile.new(str(t.name), int(t.have), int(t.need), UiNeedTile.Size.S, art)
		tile.name = "Need_%s" % t.id
		tiles.append(tile)
	row.set_tiles(tiles)
	var key := UiCommandButton.new(KitchenCopy.BUY, UiCommandButton.Kind.PRIMARY, true)
	key.name = "Buy"
	key.sends = true
	key.fit_text = true   # V-2536 ③: a long gate leaves the effect line its one line
	key.reason = str(entry.reason)
	var id := str(entry.id)
	key.activated.connect(func(): buy_requested.emit(id))
	key.unavailable_pressed.connect(func(_r: String): _refused(key, tiles))
	row.set_key(key)
	keys[id] = key
	return card

## M-02: the grey key shakes and the first short tile flashes amber; nothing is sent.
func _refused(key: Control, tiles: Array) -> void:
	UiHandInRow.refuse(key, tiles)
