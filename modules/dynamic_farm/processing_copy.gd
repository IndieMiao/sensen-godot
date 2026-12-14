extends RefCounted
## SEN-C-777 (the dynamic farm's batch 4, C-748 final §8 and §11): every player-visible word of the processing buildings, the
## workbench and Scott's two upgrades in one place, English (LOCK-23), for PM to finalise per SEN-C-45. Durations are P0's
## in-sentence spans (`42m`, `2h`, `9h 12m`; P0Logic.span). Finalised by PM per SEN-C-45 in SEN-C-777#24 and #26.

## A processing building's name strip on the farm (LOCK-07 v2: the icon and the name, one fact): goods waiting, or the time
## left on what it is making; an idle one its name alone.
const READY := "%d ready"
const LEFT := "%s left"
## The panel: the queue's line, the queue's keys, a recipe row's fact line and its key.
const QUEUE := "Queue %s of %dh"
const QUEUE_EMPTY := "Nothing queued"
const COLLECT := "Collect"
const COLLECT_N := "Collect %d"
const AGAIN := "Again"
const FILL := "Fill Queue"
const MAKE := "Make"
const ROW_FACTS := "%s · %d coins"
const QUEUE_FULL := "Queue full"
## The key when an input is another workshop's good the bag lacks (C-748 §8 “先做 X”): it queues that one where it is made.
const FIRST := "Make %s first"
## A level the key waits for (Jasmine's counter's words).
const SKILL_NEEDED := "%s Lv%d needed"
const FARM_NEEDED := "Farm Lv%d needed"
## The workbench's things made at once: their section, a one-off already made, the key.
const RECIPES := "Recipes"
const TOOLS := "Tools"
const OWNED := "Owned"
const CRAFT := "Craft"
## After a send: what went into the queue, what came into the bag (`+1 Copper Sickle`, as a harvest's float), a workshop's
## refusal the panel did not show (as `Couldn't buy. Try again.`).
const QUEUED := "%s ×%d queued"
const MADE := "+%d %s"
const FAILED := "Couldn't make. Try again."
## The pier's fish traps (R20): the facility's strip and the panel's tag, a trap's row, its states and keys.
const TRAPS := "Fish Traps"
const TRAP_N := "Fish Trap %d"
const TRAP_EMPTY := "Empty"
const TRAP_READY := "Ready · %d fish"
const SET := "Set"
## Scott's two upgrades (R22, R37): the Kitchen Upgrades panel has the queue's, the Animals panel the feeder's.
const UPGRADES := {"queue": "Processing Queue", "feeder": "Auto Feeder"}
const UPGRADE_EFFECTS := {"queue": "Workshops queue %dh", "feeder": "Troughs hold %dh"}
const UPGRADE_ICONS := {"queue": "res://assets/p0/icons/clock.svg", "feeder": "res://assets/p0/icons/pot.svg"}
const BUY := "Buy"
const BUILT := "Built"
const ADDED := "%s added"

## A building's strip fact: `2 ready`, `42m left`, or "" when idle.
static func strip_fact(ready: int, left_ms: int) -> String:
	if ready > 0: return READY % ready
	return LEFT % P0Logic.span(left_ms) if left_ms > 0 else ""

## A recipe's fact line: `3m · 12 coins`.
static func row_facts(seconds: int, price: int) -> String:
	return ROW_FACTS % [P0Logic.span(seconds * 1000.0), price]
