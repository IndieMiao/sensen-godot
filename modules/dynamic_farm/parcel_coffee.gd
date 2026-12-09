extends RefCounted
## Jasmine's Coffee on the client (SEN-C-629): what her greeting's Coffee key, the bag's Drink key and the Energy card's
## Coffee tile read. The rules and the refusals are the server's (SEN-C-628, ParcelFarm.coffee_refusal / drink_refusal,
## mirrored from server/src/parcels/coffee.ts); the drawing follows the design the owner accepted (SEN-C-627, SEN-Q-976);
## the copy is PM's final on SEN-C-627#42 (C-45). Nothing here changes a save: every state is read on a copy.
## - Greeting (LOCK-16 复议, SEN-Q-976): one secondary key under Trade. In the server's order: the cooldown not over reads
##   grey `Next Coffee in 3h 12m` (P0Logic.span), a cup already in the bag at the most grey `Coffee in bag`, else
##   `Take Coffee`, which sends `claim_coffee`.
## - Bag: a Coffee picked shows `Drink · +60 Energy` (the real gain near the top) in the Eat key's place; at full
##   Energy the key is grey `Energy full`. It sends `drink_coffee`.
## - Energy card (LOCK-09 复议, SEN-Q-976): the fourth tile, Rest's before, is Coffee: in the bag `1 in bag` / `Open bag`,
##   the cooldown not over grey `Next in 2h 15m`, else `Free at Jasmine` / `Show on map`.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")

## Player-visible copy (PM's final, SEN-C-627#42).
const NAME := "Coffee"
const TAKE := "Take Coffee"
const NEXT := "Next Coffee in %s"
const HELD := "Coffee in bag"
const RECEIVED := "Received %s ×%d"
const TAKE_FAILED := "Couldn't take it. Try again."
const DRINK := "Drink"
const DRINK_GAIN := "Drink · +%d Energy"
const FULL := "Energy full"
const DRINK_FAILED := "Couldn't drink. Try again."
const TILE_FREE := "Free at Jasmine"
const TILE_IN_BAG := "%d in bag"
const TILE_NEXT := "Next in %s"
const SHOW_ON_MAP := "Show on map"
const OPEN_BAG := "Open bag"
## The Energy card tile's `go` for Show on map: the farm leaves for the map, which opens on Washington Square's pin.
const GO_JASMINE := "jasmine"
## The Energy card tile's `go` for Open bag: the bag opens on the Coffee (the Eat tile's plain `bag` opens it as it was).
const GO_BAG := "bag:coffee"
## The server's refusals that only say the save moved on (the key redraws from the save it answers with, no toast).
const CLAIM_REFUSALS := ["COFFEE_COOLDOWN", "COFFEE_HELD"]

## The rules' Coffee ({item, cooldown_seconds, max_held, energy}); {} when the rules have none.
static func rules_of(rules: Dictionary) -> Dictionary:
	var c = rules.get("coffee", {})
	return c if c is Dictionary else {}

## The Coffee's item id ("" without Coffee in the rules).
static func item(rules: Dictionary) -> String:
	return str(rules_of(rules).get("item", ""))

## Cups in the bag.
static func held(rules: Dictionary, state: Dictionary) -> int:
	var id := item(rules)
	return 0 if id.is_empty() else int(state.get("bag", {}).get(id, 0))

## Jasmine's Coffee key at `now` (server ms): {text, reason ("" when it can be taken), command}; {} without Coffee in the
## rules. The reason replaces the text on the grey key (LOCK-10); the cooldown comes before a cup already held, as the
## server refuses.
static func greet_state(rules: Dictionary, state: Dictionary, now: int) -> Dictionary:
	if rules_of(rules).is_empty(): return {}
	var refusal := ParcelFarm.coffee_refusal(rules, state, now)
	var reason := ""
	match str(refusal.code):
		"COFFEE_COOLDOWN": reason = NEXT % P0Logic.span(float(refusal.detail.ready_in))
		"COFFEE_HELD": reason = HELD
		"": pass
		_: return {}
	return {"text": TAKE, "reason": reason, "command": {"type": "claim_coffee"}}

## The bag's key for `id` picked: {text, reason, gain, command} when it is the Coffee, else {} (the Eat key's other
## items). Full Energy: `Drink`, grey `Energy full`; else `Drink · +N Energy` with what one cup gives now.
static func drink_state(rules: Dictionary, state: Dictionary, id: String, now: int) -> Dictionary:
	var c := rules_of(rules)
	if c.is_empty() or id != str(c.item) or held(rules, state) < 1: return {}
	var probe := state.duplicate(true)
	var value := int(ParcelFarm.settle_energy(rules, probe, now).value)
	var top := ParcelFarm.max_energy(rules, probe)
	var command := {"type": "drink_coffee"}
	if value >= top: return {"text": DRINK, "reason": FULL, "gain": 0, "command": command}
	var gain := mini(int(c.energy), top - value)
	return {"text": DRINK_GAIN % gain, "reason": "", "gain": gain, "command": command}

## The Energy card's Coffee tile (LOCK-09, in Rest's place): what the player can do about it now, guiding only.
## `icon` is the caller's (a texture or P0's icon name). In the bag first (it can be drunk straight away), then the
## cooldown, then Jasmine's. Without Coffee in the rules: greyed, no line (as P0's Tea without drinks).
static func energy_tile(rules: Dictionary, state: Dictionary, now: int, icon: Variant) -> Dictionary:
	var tile := {"icon": icon, "label": NAME, "fact": "", "guide": "", "go": "", "on": false}
	if rules_of(rules).is_empty(): return tile
	var have := held(rules, state)
	if have > 0: return tile.merged({"fact": TILE_IN_BAG % have, "guide": OPEN_BAG, "go": GO_BAG, "on": true}, true)
	var refusal := ParcelFarm.coffee_refusal(rules, state, now)
	if refusal.code == "COFFEE_COOLDOWN":
		return tile.merged({"fact": TILE_NEXT % P0Logic.span(float(refusal.detail.ready_in))}, true)
	return tile.merged({"fact": TILE_FREE, "guide": SHOW_ON_MAP, "go": GO_JASMINE, "on": true}, true)

## P0's Energy card facts (P0Logic.energy_card) with the fourth tile, Rest's, made the Coffee's. The other tiles stay.
static func with_coffee_tile(facts: Dictionary, rules: Dictionary, state: Dictionary, now: int, icon: Variant) -> Dictionary:
	var tiles: Array = facts.get("tiles", [])
	var coffee := energy_tile(rules, state, now, icon)
	var at := tiles.find_custom(func(t: Dictionary): return str(t.get("label", "")) == "Rest")
	if at >= 0: tiles[at] = coffee
	else: tiles.append(coffee)
	return facts
