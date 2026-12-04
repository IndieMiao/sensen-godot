extends Control
## The North Beach pizzaiolo's greeting (C-438; SEN-C-431). LOCK-16 增补 (the owner's Q-698, approve_both): the keeper
## greets first in the same NPC card as Jasmine and Scott (UiNpcCard, parcel_town.gd's _greet), its portrait drawn from
## the look SEN-C-436 gave him (P0KeeperPortraits `npc:north_beach_pizzaiolo`); its one primary key is `Work`, not
## `Trade` (the card room's dealer `Play` is the precedent); no counter drawer and so no keeper bar.
## `Work` closes the card and asks the room to start the shift (`work_requested`): the portrait pizza page is SEN-C-439's.
## Nothing here reads or writes the parcel save (the order and its Energy are the page's, through the server).
## The room (parcel_pizzeria.gd) holds it as parcel_outpost holds parcel_town.gd: `who`, `farm`, `step_back()`, `close()`.
signal closed
signal work_requested

const Portraits = preload("res://modules/p0/p0_keeper_portraits.gd")
const WHO := "pizzaiolo"
## SEN-C-436's look (assets/p0/outpost_npcs.json), the rig in the room and the portrait alike.
const LOOK := "npc:north_beach_pizzaiolo"
## Player-visible copy as PM finalised it on SEN-C-438#15 (C-45); the key is the owner's (Q-698). The card's header is
## `Pizzaiolo · Nico`; over his head in the room only the name, as every keeper's (LOCK-16 v2).
const NAME := "Nico"
const ROLE := "Pizzaiolo"
const LINES := {
	"hello": "Ciao! Oven's hot. Ready to work?",
	"work": "Work",
}

var who := WHO
## The room reads this after the greeting (parcel_outpost._town_closed): nothing of the save is read here.
var farm := {}
var stack: ModalStack
var card: UiNpcCard
## The greeting's keys, by name (tests read them).
var keys := {}

static func open(parent: Node) -> Control:
	var g: Control = load("res://scenes/dynamic_farm/pizzeria_greeting.gd").new()
	parent.add_child(g)
	return g

static func header() -> String:
	return "%s · %s" % [ROLE, NAME]

func _ready() -> void:
	name = "PizzeriaGreeting"
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	stack = ModalStack.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.closed.connect(_on_layer_closed)
	add_child(stack)
	_greet()

func _greet() -> void:
	card = UiNpcCard.new(Portraits.texture(LOOK, true), header())
	card.line = LINES.hello
	card.place_centred()
	card.close_requested.connect(close)
	stack.open_card(card, {"animate_out": true})
	card.play_in(stack.get_node_or_null(^"ScrimCard"))
	var work := UiCommandButton.new(LINES.work)
	work.name = "Work"
	work.activated.connect(_work)
	card.content.add_child(work)
	keys.work = work

## Work: the card closes and the room starts the shift (SEN-C-439's page).
func _work() -> void:
	if is_queued_for_deletion(): return
	work_requested.emit()
	close()

func _on_layer_closed(layer: int, _content: Control) -> void:
	if layer == ModalStack.Layer.CARD:
		card = null
		close()

func close() -> void:
	if is_queued_for_deletion(): return
	queue_free()
	closed.emit()

## Back: the card closes (there is no layer under it); false when nothing was open.
func step_back() -> bool:
	return stack != null and stack.back()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed(&"ui_cancel"):
		if not step_back(): close()
		get_viewport().set_input_as_handled()
