extends RefCounted
## SEN-C-777 (R22, R37; LOCK-16 reused as it stands): one of Scott's two farm upgrades as a card on his existing panels — the
## processing queue's on Kitchen Upgrades (kitchen_upgrades.gd, after the kitchen's three), the auto feeder's on Animals
## (animals_sheet.gd, after the animals). The same HAND-IN row as the kitchen upgrades' cards (C-704): icon, name, effect line,
## the materials and coins as NEED-TILE S, one key `Buy` or the gate in the server's order (`Farm Lv10 needed`, `Cooking Lv11
## needed`), `Built` in its place once bought; short of materials or coins a grey `Buy` (the amber tile shows the gap).
## The key only reports (`activated` → the panel's `upgrade_requested`); the town sends `buy_farm_upgrade`.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Copy = preload("res://modules/dynamic_farm/processing_copy.gd")
const ICON := 40.0
const CARD_RADIUS := 16.0
const CARD_PAD := 10.0

## What the card shows (pure; tests read it): {id, name, effect, built, tiles: [{id, name, have, need}], reason}; {} when the
## rules have no such upgrade.
static func model(rules: Dictionary, farm: Dictionary, id: String) -> Dictionary:
	var rule: Dictionary = rules.get("processing", {}).get("upgrades", {}).get(id, {})
	if rule.is_empty(): return {}
	var bag: Dictionary = farm.get("bag", {})
	var tiles: Array = []
	for item: String in rule.items:
		tiles.append({"id": item, "name": ParcelItems.name_of(item), "have": int(bag.get(item, 0)), "need": int(rule.items[item])})
	tiles.append({"id": "coins", "name": "Coins", "have": int(farm.get("coins", 0)), "need": int(rule.coins)})
	var refusal := Processing.upgrade_refusal(rules, farm, id)
	return {"id": id, "name": str(Copy.UPGRADES.get(id, id)), "effect": str(Copy.UPGRADE_EFFECTS.get(id, "%d")) % int(rule.hours),
		"built": str(refusal.code) == "ALREADY_BUILT", "tiles": tiles, "reason": reason_of(refusal)}

## A refusal in the key's words: a gate written (LOCK-10), short of materials or coins a grey `Buy`; "" when it can be bought.
static func reason_of(refusal: Dictionary) -> String:
	var d: Dictionary = refusal.get("detail", {})
	match str(refusal.get("code", "")):
		"CONDITION_NOT_MET": return Copy.FARM_NEEDED % int(d.min_level)
		"SKILL_LOW": return Copy.SKILL_NEEDED % [str(Skills.NAMES.get(str(d.skill), str(d.skill).capitalize())), int(d.need)]
		"NOT_ENOUGH", "NOT_ENOUGH_COINS": return Copy.BUY
	return ""

## The card for `entry` (model()); `on_buy` is called with its id when its key is pressed. Its key is the card's `key` meta
## (null once built).
static func card(entry: Dictionary, on_buy: Callable) -> Control:
	var c := PanelContainer.new()
	c.name = "Card_%s" % entry.id
	var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, CARD_RADIUS, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT)
	c.add_theme_stylebox_override(&"panel", box.with_margins(CARD_PAD, CARD_PAD, CARD_PAD, CARD_PAD))
	var row := UiHandInRow.new()
	c.add_child(row)
	var icon := UiKit.icon(load(str(Copy.UPGRADE_ICONS.get(entry.id, Copy.UPGRADE_ICONS.queue))), ICON)
	icon.name = "Icon"
	row.set_picture(icon)
	var name_ := UiKit.label(str(entry.name), UiTokens.STYLE_ROW_TITLE_XB15)
	name_.name = "Name"
	name_.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.lines.add_child(name_)
	var effect := UiKit.label(str(entry.effect), UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
	effect.name = "Effect"
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.lines.add_child(effect)
	c.set_meta(&"key", null)
	if bool(entry.built):
		var built := UiKit.label(Copy.BUILT, UiTokens.STYLE_C12_XB, UiTokens.COLOR_SECONDARY)
		built.name = "Built"
		row.set_key(built)
		return c
	var tiles: Array = []
	for t: Dictionary in entry.tiles:
		var art: Texture2D = UiArt.COIN if t.id == "coins" else ParcelItems.icon_of(str(t.id))
		var tile := UiNeedTile.new(str(t.name), int(t.have), int(t.need), UiNeedTile.Size.S, art)
		tile.name = "Need_%s" % t.id
		tiles.append(tile)
	row.set_tiles(tiles)
	var key := UiCommandButton.new(Copy.BUY, UiCommandButton.Kind.PRIMARY, true)
	key.name = "Buy"
	key.sends = true
	key.fit_text = true
	key.reason = str(entry.reason)
	var id := str(entry.id)
	key.activated.connect(func(): on_buy.call(id))
	key.unavailable_pressed.connect(func(_r: String): UiHandInRow.refuse(key, tiles))
	row.set_key(key)
	c.set_meta(&"key", key)
	return c
