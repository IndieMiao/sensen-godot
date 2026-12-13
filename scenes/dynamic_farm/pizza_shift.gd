extends Control
## The pizza shift (C-439; SEN-C-431 card 6): the portrait page the pizzaiolo's Work opens over the North Beach Pizzeria
## (parcel_pizzeria.gd WORK_SCENE, args store / parcel_id / client). SEN-C-435 v2's flow on SEN-C-441's art and SEN-C-437's
## server:
##   01 the counter: Open shop (`pizza_open`: the server takes the Energy once for a shift of five customers and makes
##      the first order; SEN-C-478, SEN-Q-763; short of it, the Energy card). The customer walks in (their look from the
##      order's look_seed) and once they stand at the counter says what they want in their own words (SEN-C-480,
##      pizza_talk.gd), a short line at a time, a tap on them or the screen for the next (SEN-C-637); with the last line
##      come the keys: Okay! takes the order (the words fly into the ticket, where a tap reads them again), What? has it
##      said again plainly (a vague order's `pizza_ask`), or the customer is let go. The shift then runs by itself
##      (SEN-C-479): after a customer is served (their verdict, then the result card) or let go, they walk out, and
##      NEXT_GAP_S after they are out of the door (C-485#25) the next of the shift walks in; there is no key to call them
##      and no count of the five. After the fifth the shift's summary (every customer's grade, the coins and the tips),
##      then Open shop again. The order's number is its place in the shift (01–05);
##   02 the bench (SEN-C-481): an empty board and a ball of dough in its bowl; the ball is dragged onto the board and
##      rolled out there by rubbing it a few times (ROLL_PATH), and only then takes anything. Everything comes from the
##      trays themselves, no key at the foot: a tap takes an ingredient up out of its tray (it rises; a second tap puts it
##      back), a drag out of a tray takes it straight to the pizza. Sauce and cheese go where the finger goes (stroke by
##      stroke, overlapping, as little as the player likes; drawn from the same samples the server's cells are), a
##      topping goes down at each tap, a press and drag moves one, off the pizza takes it off. Nothing says what the
##      order wants: no count, tick, progress, dimmed half or half named (GEN-007, GEN-008, GEN-009); a half and half
##      order has the plain divider; the customer's words are the only order (SEN-C-480, T-05), and one who changes their
##      mind (`twist`) says so once the sauce is on. Every piece put down counts, once (T-01). A pizza gone wrong
##      starts over from the pause layer (SEN-C-694: no bin and no Undo key at the bench's foot);
##   03 the brick oven (SEN-C-483, the owner's SEN-Q-768 plan one): the peel pushed up slides the pizza in (the view
##      closes in on the oven floor); the fire is on one side of this order's oven (the server's), so the finger circles
##      the pizza to turn it on the peel and bake it even, each sector browning by itself; from the skilled band the fire
##      flares up for 2 s (a flash and a buzz), for veterans it may shift side; the gauge under it is the whole pizza's
##      doneness; the peel pulled down brings it out, once, straight on to the cutting board. No Bake or confirm button.
##      What went in, when it came out and the turning go to the server, which bakes it again by the same model;
##   04 the cutting board (SEN-C-440): a swipe from off the pizza across it to off it is a cut through the centre,
##      snapped onto the order's lines when near one (not drawn); the card counts the slices cut (no Undo, SEN-C-694).
##      Only the swipe's two ends count (C-482, GEN-012): while the finger is down one straight line shows, the cut it
##      would make across the pizza (or, not a cut yet, the straight line from the press to the finger on the pizza), and
##      the cut drawn and counted after letting go is that same line;
##   05 the box (SEN-C-440; C-482, GEN-005): the pizza waits by the open box; dragged into it, it is packed: the lid
##      closes by itself and the wax goes on, then on to the hand-over. Let go anywhere else, it goes back. No seal key;
##   06 the hand-over (C-482, GEN-006; SEN-Q-763): the box is dragged to the customer; let go anywhere else, it goes
##      back. No hand-over key. The whole pizza goes to the server once (`pizza_serve`: with the cuts and the box), the
##      server grades it and pays; the customer reacts and says what they think (the tier, and the part the server marked
##      lowest), then the result card shows the grade, the pizza's name, the coins and the tip (no item: SEN-Q-762).
## Which steps there are follows the rules' `pizza.steps` (what the server scores): without slicing and boxing the oven
## leads straight to the hand-over, as before SEN-C-440.
## SEN-C-781 (the second batch, C-748 final §13): from pizza level 11 a step after the oven (`dress`, on the cutting board
## before the cutter): only the trays of what goes on after the oven (basil, parmesan, arugula, burrata, balsamic,
## truffle), for every order alike, whether it wants any or not; Slice goes on from it. Some ingredients are drawn (bacon
## strips, the cheese crust round the rim before the sauce, balsamic zigzags: a press and drag draws one stroke, a piece)
## and some scattered (parmesan and truffle: a drag drops a shaving every SPREAD_STEP); the rest are put down a tap a
## piece as before. More trays before the oven than TAB_AT take two tabs (the base and the sprinkles, the toppings). The
## first time an ingredient is taken up (never on a pizza handed over yet) a finger shows its gesture once over the pizza.
## Leaving (C-435 §7–§8, numbers SEN-Q-697; SEN-Q-763): the pause layer (the pause key or Back) brings a baking pizza
## out (the fire does not stop, SEN-C-483); Start over clears the pizza (no Energy); Leave shop with a shift open asks
## first, saying the Energy is not given back, and closes the shop (`pizza_close`: this customer and the rest of the
## shift are gone, those served stay paid); with none open it just leaves. Let customer go is `pizza_drop` (no Energy
## back; the customer counts in the shift and the next comes in). Going to the background, losing the network or the
## app dying is no leaving: the shift and this pizza (kept on the device, SNAPSHOT_DIR) are there on the next visit, the
## order continued from the S09b card. An opening whose answer was lost reads the save before opening again (an order
## there is shown, not paid twice); a hand-over that failed stays on the S08 card: Retry reads the save first and sends
## the same pizza again (the order number is the server's guard against paying twice), Later leaves with the pizza kept
## to be handed over on the next visit.
## Everything paid, graded or spent comes from the server's reply; the page never works a grade out. The customer's
## patience (SEN-Q-768: only the tip) runs round their face on the ticket for every customer, on the server's clock,
## from when they have said their order (SEN-C-504; SEN-C-637, the owner's SEN-C-636 plan in place of SEN-Q-811's first
## words: their last line up for the first time, not while they are still talking, the one before is graded, leaves or
## they walk in): that moment goes to the server at once (`pizza_talk`,
## never later than the rules' talk_max_ms after their first line, SEN-C-647: the walk in not counted, with that first
## line's moment); one not heard is kept on the device and goes with the next command, so the
## background, a lost network or the app dying neither gives nor takes patience.
signal left

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Parts = preload("res://scenes/dynamic_farm/pizza_parts.gd")
const Cards = preload("res://scenes/dynamic_farm/pizza_cards.gd")
const Art = preload("res://scenes/dynamic_farm/pizza_art.gd")
const Dough = preload("res://scenes/dynamic_farm/pizza_dough.gd")
const Customer = preload("res://scenes/dynamic_farm/pizza_customer.gd")
const Talk = preload("res://modules/dynamic_farm/pizza_talk.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Coffee = preload("res://modules/dynamic_farm/parcel_coffee.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const STATIONS := {"counter": "res://assets/pizzeria/service/stations/counter.tscn",
	"prep": "res://assets/pizzeria/service/stations/prep.tscn", "bake": "res://assets/pizzeria/service/stations/bake.tscn",
	"cut": "res://assets/pizzeria/service/stations/cut.tscn", "pack": "res://assets/pizzeria/service/stations/pack.tscn",
	"handoff": "res://assets/pizzeria/service/stations/handoff.tscn"}
const SPRINKLE := "res://assets/pizzeria/service/effects/cheese_sprinkle.tscn"
const BUBBLE_FX := "res://assets/pizzeria/service/effects/curd_bubble.tscn"
const SMOKE_FX := "res://assets/pizzeria/service/effects/oven_air.tscn"
## The art's stations are drawn for a 360 × 810 portrait; the page scales one to cover the screen.
const STATION := Vector2(360, 810)
## The customer at the counter (station px; their feet on the GuestSocket at y 64): the top of their head, and the point
## just under their chin the tip of their words' tail reaches (SEN-C-694: the words under the face, not over it).
const HEAD := Vector2(0, 64 - 200)
const CHIN := Vector2(0, 64 - 122)
const SNAPSHOT_DIR := "user://pizza_shift"
## The steps a pizza is made in (kept on the device, C-435 §8.2); step_list() is all the dots show (P-H4).
const MAKING := ["top", "bake", "dress", "cut", "box", "serve"]
## SEN-C-781: more trays before the oven than this take two tabs; a drag with a scattered ingredient drops a piece every
## this far (dough radii).
const TAB_AT := 13
const SPREAD_STEP := 0.16
## The dough on the bench (C-435: Ø260 on the round board); on the cutting board's larger board it is Ø280 (§5).
const DOUGH_R := 130.0
const CUT_SCALE := 280.0 / 260.0
## The trays' gap when they fit across, and the margin at the screen's edges (SEN-C-449). Too many for one row (C-499:
## the skilled and veteran benches), they take two rows in the one row's height, the gap at most TRAY_GAP_WIDE.
const TRAY_GAP := 2.0
const TRAY_EDGE := 8.0
const TRAY_GAP_WIDE := 8.0
const TRAY_ROWS_GAP := 4.0
## SEN-C-483: the view closes in on the oven floor this much while the pizza bakes, centred on the mouth (station px).
const OVEN_ZOOM := 1.55
const OVEN_MOUTH := Vector2(0, -56)
## The oven's gesture hints keep this far inside the screen's edges (C-499).
const HINT_EDGE := 8.0
## A pull down the peel starts below this share of the pizza's height under its centre, and a press that turned the
## pizza more than TURN_NOT_PULL degrees is not a pull.
const PULL_FROM := 0.35
const TURN_NOT_PULL := 30.0
## A pull before the oven's shortest time (C-499): the pizza shakes this far either way (the peel's px), this many
## times in this long, with a buzz this long.
const NOT_YET_PX := 6.0
const NOT_YET_SHAKES := 4
const NOT_YET_S := 0.3
const NOT_YET_BUZZ_MS := 30
## Out this long before the oven's longest, it comes out by itself (the server takes at most max_ms).
const OVEN_SPARE_MS := 300
## The hand-over waits until the server's shortest time has passed by this much (TOO_FAST never refuses it).
const SERVE_MARGIN_MS := 400
## The customer's verdict stays this long before the result card comes (a tap brings it sooner; SEN-C-480).
const VERDICT_S := 2.2
## SEN-Q-763: the next customer of a shift walks in this long after the last walked out (1–2 s; from the departure,
## C-485#25); the result card stays this long, with the customer's reaction, before the customer walks out.
const NEXT_GAP_S := 1.5
const RESULT_HOLD_S := 2.0
## The step title's bubble (P-H6) this far under the top of the step dots, this tall with its tail.
const TITLE_GAP := 28.0
const TITLE_H := 38.0
const SWIPE := 48.0
## C-482 (GEN-005 / GEN-006): the pizza waits under the open box at this size, its centre this far down the station
## (raised on a screen that shows less of the station); dropped with its centre within PACK_REACH dough radii of the
## box's middle it is packed. The box is handed over when let go with its middle on the customer (their figure, this
## much wider all round). Both go back where they were taken from in RETURN_S.
const PIZZA_REST_SCALE := 0.6
const PIZZA_REST_Y := 300.0
const PACK_REACH := 0.5
const HANDOFF_PAD := 24.0
## The box on the counter (the counter's ParcelSocket's space).
const BOX_REST := Vector2(0, 40)
const RETURN_S := 0.18
const TAP := 10.0
## SEN-C-481 (GEN-003): the finger's way over the dough on the board (station px, the pizza's 260 across) that rolls it
## out, a few rubs; the dough dropped this close to the board's middle (dough radii) lands on it.
const ROLL_PATH := 360.0
const BOARD_REACH := 1.15
## Player-visible copy (PM's C-45 final, C-439#15 / #16; slicing and boxing C-440#10; opening and closing the shop
## C-479#11).
const LINES := {
	"open": "Open shop", "offline": "Couldn't reach the shop.", "bake": "Bake",
	"burnt": "Burnt!", "empty": "Add toppings first.",
	"serve": "Serve", "mine": "That's my pizza!",
	"paused": "Paused", "resume": "Resume", "restart": "Start over", "leave": "Leave shop", "let_go": "Let customer go",
	"restart_ask": "Start this pizza over?", "cancel": "Cancel", "let_go_ask": "Let this customer go?",
	"let_go_yes": "Let go",
	"gone": "The customer has left.", "settled": "This order is already done.", "refused": "The customer couldn't take this pizza.",
	"coins_full": "Your coins are full.", "level": "Farm Lv%d needed", "failed": "That didn't work.",
	"slice": "Slice", "box_it": "Box it up", "slice_first": "Slice it first.",
	"close_ask": "Close the shop?", "close_detail": "Energy won't be refunded.",
	"close_yes": "Close shop",
	# SEN-C-781 (the author's draft for PM's C-45 final): the two tabs of the trays before the oven.
	"tab_base": "Base", "tab_toppings": "Toppings",
}

var store: RefCounted
## SEN-C-774: opened from the greeting's Short shift key.
var short := false
var parcel_id := ""
var farm := {}
var farm_version := -1
var rules := {}
var order := {}
var work: Shop.Work
## "counter" (no order: Open shop; or an order kept, its S09b card), "order" (the card, Take order), "top", "bake",
## "cut", "box", "serve", "result" (the result card, then the customer walking out), "next" (a customer let go walking
## out, the next of the shift on the way), "summary" (the shift's summary), "loading".
var step := "loading"
## Moments of this pizza in ms after the customer reached the counter (server clock): when it went to the oven, the
## bake (SEN-C-483: {in_ms, out_ms, turns}, {} before it went in), when it went into the box and when the box was sealed.
var topped := -1
var bake := {}
var sliced := -1
var boxed := -1
## The cuts (line angles, the dough's degrees) and the box: the pizza packed in it, the lid closed and sealed (C-482: one
## drop does all three).
var cuts: Array = []
var sealed := false
## The bake in the oven (SEN-C-483), null when none is: the pizza's turning and the model baking it.
var oven_run: Shop.OvenRun
## The oven's fire round the pizza, the gesture hint, the flare's flash; the view's zoom on the oven floor.
var _fire: Node2D
var hint: Control
var _flash: ColorRect
var _oven_zoom := 1.0: set = _set_oven_zoom
var _was_flaring := false
## C-692 (SEN-C-690 §2.6): the wood oven's loop while a pizza bakes (not while paused), the flare's 2 s sound while it
## plays, and a cheese stroke's sprinkle still to sound (once a press).
var oven_loop: SfxLoop
const FLARE_SOUND := &"sfx_pizza_flare"
var _flare_heard := false
var _cheese_due := false
## C-692: the result card's tier → its sound, the cooking reveal's (Z17 is K15–K17): Okay and below the plate, Great the
## chime, Perfect the fanfare.
const RESULT_SOUNDS := {"perfect": "sfx_cook_fanfare", "great": "sfx_cook_chime"}
## C-692 (C-690#19, Z18): the tip's coins, one sound a coin up to this many, this far apart, as the coins roll in.
const TIP_COINS_MAX := 3
const TIP_COIN_GAP_S := 0.06
## The push in's tweens (the zoom, the peel into the mouth): stopped when the pizza leaves the oven before they end.
var _push_tweens: Array[Tween] = []
## A press on the pizza in the oven: the finger's last angle round the pizza (NAN none) and how far it turned it.
var _turn_from := NAN
var _turned := 0.0
## A request is out (opening, the hand-over, letting go, closing): further presses wait.
var busy := false
## The last opening or read did not reach the server: the next Open shop reads the save first (C-435 §2.3).
var need_sync := false
var offline := false
## The submission waiting to reach the server (a failure, Later, or a leave while it was out); {} none.
var pending := {}
var paused := false
## SEN-C-504: a `pizza_talk` on its way to the server; the other commands wait for it. The order whose customer has
## started ordering on this page.
var _talking := false
var _spoken_id := 0
## SEN-C-647: the order whose customer said their first line on this page, and when (ms after their `at`): the rules'
## talk_max_ms counts from there, not from reaching the counter (the walk in).
var _first_id := 0
var _first_at := 0
## Where a press on the page began while the customer talks (a tap there brings their next line, SEN-C-637); INF none.
var _talk_press := Vector2.INF
## Tests replace the clock (ms), the snapshot directory and the shift's pauses.
var clock := func() -> int: return Time.get_ticks_msec()
var snapshot_dir := SNAPSHOT_DIR
var next_gap_s := NEXT_GAP_S
var result_hold_s := RESULT_HOLD_S
var verdict_s := VERDICT_S
## The last buzz's length (ms), for the tests (a desktop does not vibrate).
var last_buzz := 0
## The shift's flow (a customer walking in or out, the pause before the next): each turn takes a new number, and one still
## waiting stops when a newer one has started.
var _turn := 0
var server_offset := 0
## The ingredient in hand on the bench: {kind, id}; {} none (a new pizza starts with nothing in hand, SEN-C-481).
var tool := {}
## Tests shorten the rolling out (station px).
var roll_path := ROLL_PATH

var _stage: Control
var _station: Node2D
var _station_name := ""
var _dough: Node2D
var customer: Customer
var _hud: Control
var _pad: Control
var energy_chip: UiEnergyChip
var _offline_mark: Control
var ticket: Control
var _coins: UiGlassCapsule
var steps_view: Control
var pause_key: UiGlassButton
var _title_bubble: Control
var bubble: Control
var _tools: HBoxContainer
var tools := {}
## The trays, laid out by _lay_trays (one row, or two).
var _trays: Control
var _tray_list: Array = []
## The dough bowl at the bench's foot (SEN-C-481).
var bowl: Parts.DoughBowl
var heat: Control
## The customer's words on the counter (Cards.TalkCard: the order, What?'s answer, the verdict); null when they say nothing.
var talk: Control
## What? was answered for this order (a vague one's is the server's `asked`); the change of mind has been said.
var asked_shown := false
var twist_said := false
## The settlement whose result card follows the verdict ({} once shown), and its pizza's name.
var verdict := {}
var verdict_dish := ""
var _toast: ToastLayer
var layer: Control
var _modal: Control
var _box: Node2D
var _sprinkle: Node2D
## The cutting board's goal, the box's card, the drag arrow, a cut's line, the cutter under the finger.
var goal: Control
var box_card: Control
var _drag_arrow: Control
var _trail: Control
var _cutter: TextureRect
## SEN-C-781: the trays' tabs (null with one row of them) and the one shown; a stroke being drawn (an ingredient drawn, a
## piece) or a scattered ingredient's last piece (dough point; INF none); the ingredients whose gesture was shown here.
var _tabs: Control
var _tab := 0
var _drawing := false
var _scatter_at := Vector2.INF
var _demoed := {}
var demo: Control
## Input on the bench: the stroke, the lifted piece, the tray drag, the swipe.
var _press := Vector2.INF
var _press_at := 0
var _stroke := false
var _stroke_paused := false
var _lifted := -1
var _ghost: Ghost
## SEN-C-481: how far the finger has been from the press, where it last was; the piece under it (moved once the finger
## moves, else the tap puts a new one down); rolling the dough out; a sauce dragged out of its tray.
var _press_far := 0.0
var _last_at := Vector2.INF
var _under := -1
var _rolling := false
var _tray_stroke := false
var _dough_tween: Tween
## What the finger carries (C-482): "pizza" (into the box), "box" (to the customer) or ""; the finger's offset from it
## (its parent's space); the tween taking it back home.
var _carry := ""
var _carry_grab := Vector2.ZERO
var _carry_tween: Tween

# ---------------------------------------------------------------- lifecycle
func setup(args: Dictionary) -> void:
	store = args.get("store") as RefCounted
	parcel_id = str(args.get("parcel_id", ""))
	short = args.get("short", false) == true

## SEN-C-774: this page came from the greeting's Short shift key: Open shop opens the 3-customer short shift at its
## Energy (rules `pizza.short_shift`); without one in the rules, a full shift as from Work.
func short_open() -> bool:
	return short and not Shop.short_shift(rules).is_empty()

## What Open shop takes here (SEN-C-774): 40, or the short shift's 24.
func open_cost() -> int:
	return Shop.open_cost(rules, short_open())

func _ready() -> void:
	name = "PizzaShift"
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	rules = Shop.rules()
	var bg := ColorRect.new()
	bg.color = Color("3A2A1E")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.clip_contents = true
	add_child(_stage)
	_pad = Pad.new()
	_pad.name = "Pad"
	_pad.page = self
	_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_pad)
	# The HUD, the cards and the toasts on their own canvas: the oven art's mouth light (a PointLight2D) lights only
	# the stations' canvas, never the controls (V-1539).
	var front := CanvasLayer.new()
	front.name = "Front"
	add_child(front)
	_hud = Control.new()
	_hud.name = "Hud"
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.theme = theme   # a CanvasLayer does not pass the page's theme on
	front.add_child(_hud)
	customer = Customer.new()
	customer.size = Vector2(180, 240)
	_build_hud()
	layer = Control.new()
	layer.name = "Layer"
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.theme = theme
	front.add_child(layer)
	_toast = ToastLayer.new()
	_toast.name = "Toast"
	_toast.theme = theme
	front.add_child(_toast)
	resized.connect(_layout)
	oven_loop = SfxLoop.make(self, "sfx_pizza_oven_loop")
	_show_station("counter")
	_layout()
	# C-498: the customer's stage drawn once unseen while the save is read, so the first walk-in builds nothing.
	Customer.warm_up(self)
	_begin.call_deferred()

func _process(_dt: float) -> void:
	_refresh_energy()
	_refresh_patience()
	var baking := step == "bake" and in_oven() and not paused
	if baking: _oven_tick()
	oven_loop.set_level(1.0 if baking else 0.0)
	if not baking: _quiet_flare()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if step in MAKING and not paused: open_pause()
		save_snapshot()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed(&"ui_cancel"):
		back()
		get_viewport().set_input_as_handled()

## Back (C-435 P-H1: the system Back is the pause key): an open card or question first, then the pause layer.
func back() -> void:
	if _modal != null:
		if _modal.has_meta("on_back"): (_modal.get_meta("on_back") as Callable).call()
		else: close_modal()
	else: open_pause()

## Android Back reaches the AppRouter first (it would pop this page): the page's own Back instead, the page kept
## (still loading, with nothing to pause, the router closes it).
func is_back_navigation_locked() -> bool:
	if step == "loading" and _modal == null: return false
	back()
	return true

## The farm as last read: the server's clock, then the whole save.
func now() -> int: return int(clock.call()) + server_offset

## Milliseconds since this customer reached the counter (the order's `at`, the server's clock); 0 with no order.
func now_rel() -> int:
	return maxi(0, now() - int(order.get("at", now()))) if not order.is_empty() else 0

## The pizza is in the oven now.
func in_oven() -> bool: return oven_run != null and oven_run.baking()

## The bake is done (in and out of the oven).
func baked() -> bool: return int(bake.get("out_ms", -1)) >= 0

# ---------------------------------------------------------------- the save
func _adopt(r: Dictionary) -> void:
	if r.has("server_time"): server_offset = int(r.server_time) - int(clock.call())
	if r.get("farm") is Dictionary and int(r.get("farm_version", -1)) >= farm_version:
		farm = r.farm
		farm_version = int(r.farm_version)
		_heard_talk()
	offline = str(r.get("code", "")) == "NETWORK"
	_offline_mark.visible = offline

func read_farm() -> Dictionary:
	if store == null: return {"ok": false, "code": "NETWORK"}
	var r: Dictionary = await store.read()
	if not is_inside_tree(): return r
	_adopt(r)
	return r

## Commands to the server, after a `pizza_talk` on its way; a moment the customer started ordering that the server has not
## heard yet goes first in the same batch (SEN-C-504). A server that does not take it: the commands again without it.
func send(commands: Array) -> Dictionary:
	while _talking and is_inside_tree(): await get_tree().process_frame
	if not is_inside_tree(): return {"ok": false, "code": "NETWORK"}
	var batch := _talk_first(commands)
	var r := await _send(batch)
	if batch.size() > commands.size() and _talk_refused(r) and is_inside_tree():
		_drop_talk_moment()
		r = await _send(commands)
	return r

func _send(commands: Array) -> Dictionary:
	if store == null: return {"ok": false, "code": "NETWORK"}
	var r: Dictionary = await store.send(farm_version, commands)
	if not is_inside_tree(): return r
	_adopt(r)
	return r

# ---------------------------------------------------------------- when the customer starts ordering (SEN-C-504)
## The moment kept on the device until the server has it ({order_id, at_ms}, beside the snapshot), {} when none.
func _talk_path() -> String:
	return snapshot_dir.path_join((parcel_id if parcel_id != "" else "parcel").validate_filename() + ".talk.json")

func _owed_talk() -> Dictionary:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(_talk_path())) if FileAccess.file_exists(_talk_path()) else null
	return {"order_id": int(raw.order_id), "at_ms": int(raw.at_ms), "first_ms": maxi(0, int(raw.get("first_ms", 0)))} \
		if raw is Dictionary and int(raw.get("order_id", 0)) >= 1 and int(raw.get("at_ms", -1)) >= 0 else {}

func _owe_talk(id: int, at_ms: int, first_ms: int) -> void:
	DirAccess.make_dir_recursive_absolute(snapshot_dir)
	var f := FileAccess.open(_talk_path(), FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify({"order_id": id, "at_ms": at_ms, "first_ms": first_ms}))
	f.close()

func _forget_talk() -> void:
	if FileAccess.file_exists(_talk_path()): DirAccess.remove_absolute(_talk_path())

## The order waiting in the save, with the moment its customer started ordering when only this device knows it yet.
func _farm_order() -> Dictionary:
	var o := Shop.order_of(farm)
	var owed := _owed_talk()
	if o.is_empty() or o.has("talk_ms") or int(owed.get("order_id", 0)) != int(o.id): return o
	o = o.duplicate(true)
	o.talk_ms = int(owed.at_ms)
	return o

## `commands` with the kept moment first, while the save's order is that customer's and the server has not heard it.
func _talk_first(commands: Array) -> Array:
	var owed := _owed_talk()
	var o := Shop.order_of(farm)
	if owed.is_empty() or o.is_empty() or o.has("talk_ms") or int(o.id) != int(owed.order_id): return commands
	return [{"type": "pizza_talk", "order_id": int(owed.order_id), "at_ms": int(owed.at_ms), "first_ms": int(owed.first_ms)}] + commands

## A save read: the kept moment goes once the server has it (its own moment shown from then on) or the customer has gone.
func _heard_talk() -> void:
	var owed := _owed_talk()
	if owed.is_empty(): return
	var o := Shop.order_of(farm)
	if int(o.get("id", 0)) != int(owed.order_id):
		_forget_talk()
		return
	if not o.has("talk_ms"): return
	_forget_talk()
	if int(order.get("id", 0)) == int(o.id) and order.get("talk_ms") != o.talk_ms:
		order = order.duplicate(true)
		order.talk_ms = int(o.talk_ms)

## The customer has said their order now (their last line up for the first time, SEN-C-637; What? and a walk in again
## after the app came back keep the first moment): their patience runs from here (never later than the rules'
## talk_max_ms after their first line, SEN-C-647, as the server takes it), and the moment goes to the server at once,
## with their first line's.
func _start_talk() -> void:
	if order.is_empty(): return
	_spoken_id = int(order.id)
	if not order.has("talk_ms"):
		var first := _first_line()
		var t := Shop.talk_ms(rules, now_rel(), first)
		if t < 0: return
		order = order.duplicate(true)
		order.talk_ms = t
		_owe_talk(int(order.id), t, first)
	_tell_talk()

## SEN-C-647: when this customer said their first line (ms after their `at`, at most the rules' walk_max_ms); the
## first time asked for them, now (they stand at the counter and start talking). What? keeps it.
func _first_line() -> int:
	if _first_id != int(order.get("id", 0)):
		_first_id = int(order.get("id", 0))
		_first_at = now_rel()
	return Shop.first_ms(rules, _first_at)

## The kept moment to the server by itself (`pizza_talk`); not heard, it stays kept for the next command.
func _tell_talk() -> void:
	if _talking or store == null or _talk_first([]).is_empty(): return
	_talking = true
	for attempt in 2:
		var cmds := _talk_first([])
		if cmds.is_empty(): break
		var r := await _send(cmds)
		if not is_inside_tree(): return
		if _talk_refused(r): _drop_talk_moment()
		if str(r.get("code", "")) != "VERSION_CONFLICT": break
	_talking = false

## A server without `pizza_talk` (SCHEMA) or the rules' talk_max_ms (NO_TALK) counts the patience by the old rule.
static func _talk_refused(r: Dictionary) -> bool:
	return not r.get("ok", false) and str(r.get("code", "")) in ["SCHEMA", "NO_TALK"]

## The moment not taken: forgotten here too, so the page counts the patience as that server does.
func _drop_talk_moment() -> void:
	_forget_talk()
	if order.has("talk_ms") and not Shop.order_of(farm).has("talk_ms"):
		order = order.duplicate(true)
		order.erase("talk_ms")

## The reply had no answer from the server (no reply, a timeout, a 5xx without the save).
static func lost(r: Dictionary) -> bool:
	return not r.get("ok", false) and (str(r.get("code", "")) in ["NETWORK", ""] or not r.has("farm"))

# ---------------------------------------------------------------- the snapshot (C-435 §8.2)
func _snapshot_path() -> String:
	return snapshot_dir.path_join((parcel_id if parcel_id != "" else "parcel").validate_filename() + ".json")

func save_snapshot() -> void:
	if order.is_empty() or not step in MAKING and pending.is_empty(): return
	DirAccess.make_dir_recursive_absolute(snapshot_dir)
	var f := FileAccess.open(_snapshot_path(), FileAccess.WRITE)
	if f == null: return
	# The order goes too (its words for a result shown on the next visit), and what the customer has said.
	f.store_string(JSON.stringify({"order_id": int(order.id), "no": int(order.get("no", 0)), "name": str(order.get("name", "")),
		"step": step if step in MAKING else "serve", "work": work.to_dict() if work != null else {}, "topped": topped, "bake": bake, "cuts": cuts, "sliced": sliced,
		"boxed": boxed, "sealed": sealed, "pending": pending, "order": order, "asked": asked_shown, "twist": twist_said}))
	f.close()

func read_snapshot() -> Dictionary:
	var path := _snapshot_path()
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return raw if raw is Dictionary and int(raw.get("order_id", 0)) >= 1 else {}

func clear_snapshot() -> void:
	if FileAccess.file_exists(_snapshot_path()): DirAccess.remove_absolute(_snapshot_path())

## The shift this device opened, whose summary it still owes (kept beside the snapshot): a shift that ran out while away
## shows its summary on the next visit here (SEN-C-479; C-478#24).
func _shift_path() -> String:
	return snapshot_dir.path_join((parcel_id if parcel_id != "" else "parcel").validate_filename() + ".shift.json")

func expect_summary(shift_id: int) -> void:
	DirAccess.make_dir_recursive_absolute(snapshot_dir)
	var f := FileAccess.open(_shift_path(), FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify({"shift": shift_id}))
	f.close()

func expected_summary() -> int:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(_shift_path())) if FileAccess.file_exists(_shift_path()) else null
	return int(raw.get("shift", 0)) if raw is Dictionary else 0

func forget_shift() -> void:
	if FileAccess.file_exists(_shift_path()): DirAccess.remove_absolute(_shift_path())

## The last shift's summary when it is to be shown: it ended with the order `done_id` (just served or let go here), or it
## is the one this device opened (it ran out while away, or the page went before its summary). A shift closed by Leave
## shop has none. {} when none is due.
func summary_due(done_id := 0) -> Dictionary:
	var sum := Shop.shift_summary(farm)
	if sum.is_empty() or str(sum.get("end", "")) == "closed": return {}
	if done_id > 0 and Array(sum.results).any(func(e): return int(e.get("order_id", 0)) == done_id): return sum
	return sum if int(sum.id) == expected_summary() else {}

# ---------------------------------------------------------------- entering
func _begin() -> void:
	var r := await read_farm()
	if not is_inside_tree(): return
	if lost(r):
		# Nothing read, nothing decided: the kept pizza stays on disk until the bell reads the save (V-1575).
		need_sync = true
		_toast_line(LINES.offline)
		_show_counter_empty()
		return
	_route(true)

## Where the shift stands after reading the save (C-435 §8.3; SEN-Q-763: back after the background, a lost network or
## the app dying, the same shift and the same order): a kept pizza whose order has gone shows how it ended (paid: its
## result, and the shift goes on; run out: Customer left); an order waiting is continued (a kept hand-over goes straight
## to the server again; a pizza kept, the S09b card; a shift's customer with nothing made yet walks in again); with no
## order, the summary of a shift that ended while away (one that ran out, Customer left first when coming in), or Open
## shop.
func _route(entering: bool) -> void:
	_next_turn()
	order = _farm_order()
	_tell_talk()
	var snap := read_snapshot()
	if not snap.is_empty() and int(snap.order_id) != int(order.get("id", 0)):
		var ended := Shop.settled(farm, int(snap.order_id))
		clear_snapshot()
		if str(ended.get("result", "")) == "served" and entering:
			_show_counter_empty()
			var kept = snap.get("order")
			order = kept if kept is Dictionary and int(kept.get("id", 0)) == int(snap.order_id) \
				else {"id": int(snap.order_id), "no": int(snap.get("no", 0))}
			show_result(ended, str(snap.get("name", "")))
			return
		if str(ended.get("result", "")) == "expired":
			_show_counter_empty()
			_show_gone({"id": int(snap.order_id), "no": int(snap.get("no", 0))}, int(ended.get("refund", 0)))
			return
		snap = {}
	if not order.is_empty():
		# A hand-over kept from before this shift sliced and boxed carries no cuts: it goes back to be cut, not sent.
		if Shop.slicing(rules) and snap.get("pending") is Dictionary and not snap.pending.has("cuts"): snap.pending = {}
		# One kept from before SEN-C-483 (its bakes, no bake record) for an order with an oven is made again from the
		# pizza kept (its bakes as one bake), not sent as it was.
		if order.has("oven") and snap.get("pending") is Dictionary and not snap.pending.is_empty() and not snap.pending.has("bake"):
			snap.pending = {}
		if snap.get("pending") is Dictionary and not snap.pending.is_empty():
			_restore(snap)
			_show_serve(true)
			_submit()
		elif snap.is_empty() and int(order.get("no", 0)) >= 1: _new_customer()
		else: _show_resume(snap)
		return
	var sum := summary_due()
	if sum.is_empty():
		_show_counter_empty()
		return
	# The shift ended by its customer running out while away, nothing kept of theirs here (they had not been started on,
	# or were the last of the shift): coming back in, Customer left first, then the summary, as with a pizza kept (C-499).
	# Not after a hand-over refused as run out: its notice has said so already (C-506).
	var gone := Shop.last_of(farm)
	if entering and str(sum.get("end", "")) == "expired" and str(gone.get("result", "")) == "expired" \
			and Array(sum.results).any(func(e): return int(e.get("order_id", 0)) == int(gone.order_id)):
		_show_counter_empty()
		_show_gone({"id": int(gone.order_id), "no": int(gone.get("no", 0))}, int(gone.get("refund", 0)))
		return
	show_summary(sum)

## The bake kept on the device: a finished one as it was; one kept by a client from before SEN-C-483 (its bakes) as one
## bake from the first in to the last out; one never brought out (the app gone mid-bake) is not kept: it bakes again.
static func _kept_bake(snap: Dictionary) -> Dictionary:
	var b = snap.get("bake")
	if b is Dictionary and int(b.get("out_ms", -1)) >= int(b.get("in_ms", 0)) and int(b.get("in_ms", -1)) >= 0:
		# JSON gives every number back as a float: the moments are whole ms again.
		return {"in_ms": int(b.in_ms), "out_ms": int(b.out_ms), "turns": Array(b.get("turns", [])).filter(func(p): return p is Array and p.size() == 2)
			.map(func(p): return [int(p[0]), float(p[1])])}
	var old: Array = Array(snap.get("bakes", [])).filter(func(x): return x is Array and x.size() == 2)
	if not old.is_empty(): return {"in_ms": int(old[0][0]), "out_ms": int(old[old.size() - 1][1]), "turns": []}
	return {}

func _restore(snap: Dictionary) -> void:
	work = Shop.Work.from_dict(snap.get("work"), rules.sauces.size()) as Shop.Work
	topped = int(snap.get("topped", -1))
	bake = _kept_bake(snap)
	cuts = Array(snap.get("cuts", [])).filter(func(c): return c is float or c is int).map(func(c): return float(c))
	sliced = int(snap.get("sliced", -1))
	boxed = int(snap.get("boxed", -1))
	sealed = snap.get("sealed") == true
	pending = snap.get("pending", {}) if snap.get("pending") is Dictionary else {}
	asked_shown = snap.get("asked") == true
	twist_said = snap.get("twist") == true

# ---------------------------------------------------------------- stations
func _show_station(which: String) -> void:
	if which == _station_name and _station != null: return
	var old := _station
	_station_name = which
	_station = (load(STATIONS[which]) as PackedScene).instantiate()
	_station.name = "Station_" + which
	_stage.add_child(_station)
	if which != "prep": bowl.visible = false
	if old != null:
		# M-15: the next station fades in over the last (260 ms).
		_station.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(_station, "modulate:a", 1.0, UiTokens.MOTION_DURATION_MODERATE_MS / 1000.0)
		tw.tween_callback(old.queue_free)
	_seat()
	_layout()

## Puts the customer and the dough where the station's sockets are; off this station they wait outside the tree.
func _seat() -> void:
	if _dough_tween != null: _dough_tween.kill()
	_dough_tween = null
	if customer.get_parent() != null: customer.get_parent().remove_child(customer)
	if _dough != null and _dough.get_parent() != null: _dough.get_parent().remove_child(_dough)
	if _dough != null: _dough.z_index = 0
	if not is_instance_valid(_box): _box = null
	if _station_name in ["counter", "handoff"]:
		var socket := _station.get_node_or_null(^"GuestSocket")
		if socket != null:
			socket.add_child(customer)
			customer.position = Vector2(-customer.size.x * 0.5, -customer.size.y + 34.0)
	if _dough != null:
		var socket: Node = null
		if _station_name in ["prep", "cut", "pack"]: socket = _station.get_node_or_null(^"PizzaSocket")
		elif _station_name == "bake": socket = _station.get_node_or_null(^"BladeAssembly/PizzaSocket")
		if socket != null: socket.add_child(_dough)

func _layout() -> void:
	var view := size
	if view.x <= 0.0: return
	if _station != null:
		var s := maxf(view.x / STATION.x, view.y / STATION.y)
		var z := _oven_zoom if _station_name == "bake" else 1.0
		_station.scale = Vector2.ONE * s * z
		# Closing in on the oven floor (SEN-C-483): the zoom is about the oven's mouth, which stays where it was.
		_station.position = view * 0.5 - OVEN_MOUTH * s * (z - 1.0)
	var top := _safe(true) + 8.0
	var bottom := view.y - _safe(false) - 16.0
	if _hud == null: return
	pause_key.position = Vector2(12 - 4, top - 4)
	energy_chip.position = Vector2(pause_key.position.x + 44 + 2, top + (36 - energy_chip.size.y) * 0.5)
	_offline_mark.position = Vector2(energy_chip.position.x + energy_chip.size.x + 6, top + 8)
	ticket.position = Vector2(view.x - 12 - ticket.size.x, top)
	_coins.position = Vector2(view.x - 12 - _coins.size.x, top + (36 - _coins.size.y) * 0.5)
	steps_view.position = Vector2((view.x - steps_view.size.x) * 0.5, top + 36 + 8)
	_tools.size = Vector2(view.x, 0)
	_tools.position = Vector2(0, bottom - _tools.get_combined_minimum_size().y)
	# The dough bowl right of the bench's foot, level with the Bake peel's object (SEN-C-481).
	var foot := _tools.position.y + (Parts.Tool.HIT - 4.0) * 0.5 + 2.0
	bowl.position = Vector2(view.x - 50 - bowl.size.x * 0.5, foot - bowl.size.y * 0.5)
	# The gauge under the pizza (C-435 §4.1), kept above the foot of the screen when the view closes in (SEN-C-483).
	heat.position = Vector2((view.x - heat.size.x) * 0.5, minf(_station_point(Vector2(0, 150)).y, bottom - heat.size.y - 24.0)
		if _station_name == "bake" else 0.0)
	if is_instance_valid(hint) and hint.visible: _place_hint()
	if _station_name in ["prep", "cut"]: _lay_trays(view)
	_place_talk()
	# The cutting goal top left over the rail (S04); the box's card over the open lid (S05); the pizza waiting by the box
	# and the arrow from it into the box, or from the box on the counter to the customer (C-482).
	if is_instance_valid(goal): goal.position = Vector2(12, steps_view.position.y + 24)
	if is_instance_valid(box_card) and _station_name == "pack":
		box_card.size = box_card.get_combined_minimum_size()
		box_card.position = Vector2((view.x - box_card.size.x) * 0.5, _station_point(Vector2(0, -168)).y - box_card.size.y * 0.5)
	if step == "box" and not sealed and _carry == "" and _dough != null and _dough.is_inside_tree():
		_dough.position = _pizza_rest()
		_dough.scale = Vector2.ONE * PIZZA_REST_SCALE
	_lay_drag_arrow()
	_toast.anchor_pill(view.y * 0.42)

## The trays over the well rail. As many as fit across (six on a 360 wide screen) sit centred as C-439 put them, the
## wells 56 apart by TRAY_GAP. More (an order can ask for up to 11, SEN-C-449; a veteran's bench has 13) take two rows in
## the same height, the wells smaller, each row centred: every tray whole on the screen, none to slide to (C-499).
func _lay_trays(view: Vector2) -> void:
	var rail := _station_point(Vector2(0, -172))
	var well: float = Parts.Tray.WELL
	var h := well + Parts.Tray.LIFT_ROOM + 6.0
	var y := maxf(steps_view.position.y + 24, rail.y - h * 0.62)
	var list := _trays.get_children()
	var n := list.size()
	var room := view.x - TRAY_EDGE
	var rows: Array = [list]
	var gap := TRAY_GAP
	if n * well + (n - 1) * TRAY_GAP > room:
		var across := ceili(n / 2.0)
		rows = [list.slice(0, across), list.slice(across)]
		var row_h := (h - TRAY_ROWS_GAP) * 0.5
		# A well and the lift over it (a sixth of it) in each row's height, and the row across the screen.
		well = floorf(minf(row_h / (1.0 + 1.0 / 6.0), (room - (across - 1) * TRAY_GAP) / across))
		gap = clampf(floorf((room - across * well) / maxf(1.0, across - 1)), TRAY_GAP, TRAY_GAP_WIDE)
		h = row_h
	var top := y
	for row: Array in rows:
		var width := row.size() * well + (row.size() - 1) * gap
		var x := (view.x - width) * 0.5
		for tray: Control in row:
			tray.well = well
			tray.custom_minimum_size = Vector2(well, h)
			tray.size = Vector2(well, h)
			tray.position = Vector2(x, top) - Vector2(0, y)
			x += well + gap
		top += h + TRAY_ROWS_GAP
	_trays.position = Vector2(0, y)
	_trays.size = Vector2(view.x, top - TRAY_ROWS_GAP - y)
	if is_instance_valid(_tabs):
		_tabs.size = _tabs.get_combined_minimum_size()
		_tabs.position = Vector2((view.x - _tabs.size.x) * 0.5, y - _tabs.size.y - 4.0)

## A point of the station (its 360 × 810 art) on the screen.
func _station_point(p: Vector2) -> Vector2:
	return _station.get_global_transform_with_canvas() * p if _station != null else p

func _safe(top_edge: bool) -> float:
	if not (OS.has_feature("android") or OS.has_feature("ios")) or not is_inside_tree(): return 0.0
	var m := UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(), get_viewport_rect().size, 0.0)
	return m.y if top_edge else m.w

# ---------------------------------------------------------------- the HUD
func _build_hud() -> void:
	pause_key = UiGlassButton.new(GameUi.icon("pause"))
	pause_key.name = "Pause"
	pause_key.pressed.connect(open_pause)
	_hud.add_child(pause_key)
	energy_chip = UiEnergyChip.new(true)
	energy_chip.name = "Energy"
	energy_chip.visible = false
	_hud.add_child(energy_chip)
	energy_chip.size = energy_chip.get_combined_minimum_size()
	_offline_mark = Parts.Offline.new()
	_offline_mark.visible = false
	_hud.add_child(_offline_mark)
	ticket = Parts.Ticket.new()
	ticket.opened.connect(show_receipt)
	ticket.peek.connect(func(on: bool):
		if on: show_receipt()
		else: close_modal())
	_hud.add_child(ticket)
	ticket.size = ticket.custom_minimum_size
	_coins = UiGlassCapsule.coins(P0Logic.icon("coin"))
	_coins.name = "Coins"
	_coins.visible = false
	_hud.add_child(_coins)
	steps_view = Parts.Steps.new()
	steps_view.count = step_list().size()
	_hud.add_child(steps_view)
	_title_bubble = Parts.Bubble.new()
	_title_bubble.name = "StepTitle"
	_title_bubble.visible = false
	_hud.add_child(_title_bubble)
	bubble = Parts.Bubble.new()
	bubble.visible = false
	_hud.add_child(bubble)
	_trays = Control.new()
	_trays.name = "Trays"
	_trays.visible = false
	_hud.add_child(_trays)
	heat = Parts.Heat.new()
	heat.visible = false
	_hud.add_child(heat)
	heat.size = heat.custom_minimum_size
	hint = Parts.Gesture.new()
	hint.visible = false
	_hud.add_child(hint)
	_flash = ColorRect.new()
	_flash.name = "Flash"
	_flash.color = Color(1, 0.85, 0.55, 0.0)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_flash)
	_trail = Parts.Trail.new()
	_trail.visible = false
	_hud.add_child(_trail)
	_tools = HBoxContainer.new()
	_tools.name = "Tools"
	_tools.alignment = BoxContainer.ALIGNMENT_CENTER
	_tools.add_theme_constant_override(&"separation", 40)
	_tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_tools)
	bowl = Parts.DoughBowl.new()
	bowl.visible = false
	bowl.dragged.connect(drag_dough)
	bowl.dropped.connect(drop_dough)
	bowl.tapped.connect(func(): drop_dough(_station_point(Vector2(0, 6))))
	_hud.add_child(bowl)

## The bench objects along the foot for this step: [{id, art, text, selected?, recommended?, disabled?}].
func set_tools(list: Array) -> void:
	for c in _tools.get_children():
		_tools.remove_child(c)
		c.queue_free()
	tools = {}
	for t: Dictionary in list:
		var b := Parts.Tool.new(t.art, t.text)
		b.name = "Tool_" + str(t.id)
		b.selected = t.get("selected", false)
		b.recommended = t.get("recommended", false)
		b.disabled = t.get("disabled", false)
		var id := str(t.id)
		b.pressed.connect(func(): _tool_pressed(id))
		b.refused.connect(func(): _tool_refused(id))
		_tools.add_child(b)
		tools[id] = b
		if t.has("energy"): b.cost = int(t.energy)
	_layout.call_deferred()

func _refresh_energy() -> void:
	var e := energy_now()
	energy_chip.visible = not e.is_empty()
	if e.is_empty(): return
	var regen := "Full" if e.next_in == null else "+1 in " + P0Logic.duration(float(e.next_in))
	energy_chip.show_energy(int(e.value), int(e.max), regen, open_cost())
	energy_chip.size = energy_chip.get_combined_minimum_size()

## The save's Energy now, settled on a copy (the pier's and the farm's way): {value, max, next_in}; {} unread.
func energy_now() -> Dictionary:
	var fr := ParcelFarm.rules()
	if farm.is_empty() or fr.is_empty(): return {}
	var probe := farm.duplicate()
	var t := now()
	var e := ParcelFarm.settle_energy(fr, probe, t)
	return {"value": int(e.value), "max": ParcelFarm.max_energy(fr, probe), "next_in": ParcelFarm.next_tick_in(fr, probe, t)}

## SEN-Q-768: every customer's patience (from when they start ordering, SEN-C-504: full while they walk in; on the
## server's clock, it runs on while the page is away), round their face on the ticket with their mood; the order card's
## bar too. Only the tip depends on it.
func _refresh_patience() -> void:
	var limit := Shop.patience_ms(rules, order) if not order.is_empty() else 0
	var elapsed := now_rel() if order.has("talk_ms") or step != "order" or _spoken_id == int(order.get("id", 0)) else 0
	var o := order
	# Still talking (SEN-C-637: the patience runs from their last line): full, unless they have been at it longer than the
	# rules' talk_max_ms, where the server starts it anyway.
	if elapsed == 0 and step == "order" and is_instance_valid(talk) and not order.is_empty():
		var t := Shop.talk_ms(rules, now_rel(), _first_line())
		if t >= 0:
			o = order.duplicate()
			o.talk_ms = t
			elapsed = now_rel()
	var share := clampf(1.0 - float(Shop.patience_elapsed(rules, o, elapsed)) / limit, 0.0, 1.0) \
		if limit > 0 and (step == "order" or step in MAKING) else -1.0
	var mood := Shop.mood_of(rules, o, elapsed) if share >= 0.0 else ""
	if ticket.patience != share: ticket.patience = share
	if ticket.mood != mood: ticket.mood = mood

## The steps this shift has, in order (P-H4): the cutting board and the box only when the rules score them.
func step_list() -> Array:
	var out := ["order", "top", "bake"]
	if Shop.after_step(Shop.raw_rules(), Shop.level_of(farm)): out.append("dress")
	if Shop.slicing(rules): out.append("cut")
	if Shop.boxing(rules): out.append("box")
	out.append("serve")
	return out

## The step after `from` in this shift.
func next_step(from: String) -> String:
	var list := step_list()
	var at := list.find(from)
	return list[at + 1] if at >= 0 and at + 1 < list.size() else "serve"

func _set_step_dot() -> void:
	var list := step_list()
	steps_view.count = list.size()
	steps_view.current = maxi(0, list.find(step))
	steps_view.visible = step in list or step == "result"
	if step == "result": steps_view.current = list.size()

## A step's title in the bubble under the dots (P-H6): one at a time, 1.6 s.
func step_title(text: String) -> void:
	_title_bubble.text = text
	_title_bubble.visible = true
	_title_bubble.position = Vector2((size.x - _title_bubble.size.x) * 0.5, steps_view.position.y + TITLE_GAP)
	_title_bubble.modulate.a = 1.0
	var tw := _title_bubble.create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(_title_bubble, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func(): _title_bubble.visible = false)

func _toast_line(text: String) -> void:
	_toast.show_toast(text, ToastLayer.Severity.INFO)

func _buzz(ms: int) -> void:
	last_buzz = ms
	if OS.has_feature("mobile"): Input.vibrate_handheld(ms)

## A float over the Energy capsule (-8 at a call, +4 back): the v3 float colours.
func energy_float(n: int) -> void:
	if n == 0: return
	var f := UiGainFloat.new(("+%d" if n > 0 else "%d") % n, UiGainFloat.Tone.ENERGY_GAIN if n > 0 else UiGainFloat.Tone.ENERGY_COST)
	f.name = "EnergyFloat"
	_hud.add_child(f)
	f.play(energy_chip.position + Vector2(energy_chip.size.x * 0.5, energy_chip.size.y + 30))

# ---------------------------------------------------------------- 01 the counter
## The counter with nobody at it and the shop not open: Open shop with its Energy (SEN-Q-763).
func _show_counter_empty() -> void:
	_next_turn()
	_bare_counter()
	step = "counter"
	order = {}
	work = null
	topped = -1
	bake = {}
	_leave_oven()
	_fresh_finish()
	pending = {}
	customer.clear_look()
	ticket.number = ""
	_coins.visible = false
	ticket.visible = true
	_set_step_dot()
	steps_view.current = -1
	var counter_tools: Array = [{"id": "open", "art": Art.art("bell"), "text": LINES.open, "energy": open_cost(),
		"recommended": true}]
	# SEN-C-753: the recipe book on the counter (SEN-C-745: its entry is the counter's book and the shift's summary).
	if not rules.get("recipes", {}).is_empty():
		counter_tools.append({"id": "book", "art": Art.art("order_stamp"), "text": Cards.LINES.book})
	set_tools(counter_tools)

## The counter with the bench's things put away: the customer's words, the step's extras, the last box, the trays, the
## gauges, the keys. The customer is left as they are.
func _bare_counter() -> void:
	_drop_talk()
	_clear_extras()
	# The last pizza's box goes too (a refused one stood on the counter as the order came back, C-483#104).
	if is_instance_valid(_box): _box.queue_free()
	_box = null
	_show_station("counter")
	bubble.visible = false
	_trays.visible = false
	heat.visible = false
	hint.visible = false
	set_tools([])

## No cuts, no box yet (a new pizza, or one started over).
func _fresh_finish() -> void:
	cuts = []
	sliced = -1
	boxed = -1
	sealed = false

## The cutting goal, the box's card, the drag arrow, the trail and the held cutter go (they belong to one step).
func _clear_extras() -> void:
	for c in [goal, box_card, _drag_arrow, _cutter, _tabs, demo]:
		if is_instance_valid(c): c.queue_free()
	_tabs = null
	demo = null
	goal = null
	box_card = null
	_drag_arrow = null
	_cutter = null
	_carry = ""
	if _trail != null: _trail.visible = false

## Open shop (SEN-Q-763): one `pizza_open`, the shift's 40 Energy taken once (SEN-C-774: from Short shift, `short` and
## the short shift's 24 for its 3 customers), its first customer in; short of the
## Energy, the Energy card and nothing sent. Safe to press again (C-435 §2.3): a lost answer is read back before anything
## is sent again, and a shift already open (another device, a stale screen) is continued, not paid for twice.
func open_shop() -> void:
	if busy: return
	busy = true
	if tools.has("open"): tools.open.text = "…"
	var r := {}
	if need_sync:
		r = await read_farm()
		if not is_inside_tree(): return
		if lost(r):
			_open_lost()
			return
		need_sync = false
		if not Shop.order_of(farm).is_empty() or not read_snapshot().is_empty():
			# An order still open, or a pizza kept from before an offline entry: routed as on entering.
			busy = false
			_route(true)
			return
	var e := energy_now()
	var cost := open_cost()
	if not e.is_empty() and int(e.value) < cost:
		busy = false
		_open_text()
		open_energy_card(cost)
		return
	for attempt in 2:
		r = await send([{"type": "pizza_open", "short": true} if short_open() else {"type": "pizza_open"}])
		if not is_inside_tree(): return
		if str(r.get("code", "")) != "VERSION_CONFLICT" or not Shop.order_of(farm).is_empty(): break
	busy = false
	_open_text()
	if r.get("ok", false):
		energy_float(-cost)
		expect_summary(int(Shop.shift_of(farm).get("id", 0)))
		_new_customer()
		return
	if lost(r):
		_open_lost()
		return
	match str(r.get("code", "")):
		"NO_ENERGY": open_energy_card(cost)
		"SHIFT_OPEN", "ORDER_OPEN", "VERSION_CONFLICT": _route(false)
		"CONDITION_NOT_MET": _toast_line(LINES.level % int(r.get("detail", {}).get("min_level", rules.get("min_level", 2))))
		_: _toast_line(LINES.failed)

func _open_lost() -> void:
	busy = false
	need_sync = true
	_open_text()
	_toast_line(LINES.offline)

func _open_text() -> void:
	if tools.has("open"): tools.open.text = LINES.open

## A new turn of the shift's flow; the ones before it stop where they wait.
func _next_turn() -> int:
	_turn += 1
	return _turn

func _current(turn: int) -> bool:
	return is_inside_tree() and turn == _turn

## The shift's customer waiting in the save walks in through the door; once at the counter, their order (S01). The
## result card of the last one, if still up, goes as they come.
func _new_customer() -> void:
	var turn := _next_turn()
	order = _farm_order()
	if order.is_empty():
		_show_counter_empty()
		return
	_close_result()
	_bare_counter()
	work = null
	topped = -1
	bake = {}
	_leave_oven()
	_fresh_finish()
	pending = {}
	asked_shown = false
	twist_said = false
	step = "order"
	ticket.number = ""
	_coins.visible = false
	ticket.visible = true
	_set_step_dot()
	customer.show_look(int(order.get("look_seed", 0)))
	Sfx.play("sfx_pizza_bell")   # C-692 Z1: through the door
	var arriving_id := int(order.id)
	if await customer.walk_in() and _current(turn) and step == "order" and Shop.order_of(farm).get("id") == arriving_id:
		_show_order()

## After a customer (SEN-Q-763): served (the result card up for `hold_s` with their reaction) or let go, they walk out;
## the shift's next customer walks in `next_gap_s` after they are out of the door (C-485#25: counted from the departure),
## or after the last one of the shift its summary; Open shop when neither (an order from before the shifts). Waits while
## the pause layer is up. `done_id` is the order just ended.
func _advance(hold_s: float, done_id: int) -> void:
	var turn := _next_turn()
	if hold_s > 0.0:
		await get_tree().create_timer(hold_s).timeout
		if not await _unpaused(turn): return
	bubble.visible = false
	_drop_talk()
	await customer.leave()
	if not await _unpaused(turn): return
	if not Shop.order_of(farm).is_empty():
		await get_tree().create_timer(next_gap_s).timeout
		if not await _unpaused(turn): return
		_new_customer()
		return
	_close_result()
	var sum := summary_due(done_id)
	if not sum.is_empty(): show_summary(sum)
	else: _show_counter_empty()

## Holds the flow while the pause layer is up; false when this turn is over (a newer one, the page gone).
func _unpaused(turn: int) -> bool:
	while _current(turn) and paused: await get_tree().process_frame
	return _current(turn)

func _bubble_wait(on: bool) -> void:
	bubble.visible = true
	bubble.still = false
	bubble.waiting = on
	_place_bubble()

func _say(text: String) -> void:
	bubble.visible = true
	bubble.text = text
	_place_bubble()

## By the customer's head, clear of a sheet's top (on a wide screen the station's scale lifts the head and the sheet
## reaches it); over a sheet its tail tucks under the edge. A sheet too tall for the line under the step dots (SEN-C-447)
## lifts it up to the top bar, over the dots: the dots step aside while it is there. With no sheet it is back by the head.
func _place_bubble() -> void:
	var head := _station_point(HEAD)
	var y := head.y
	if _modal != null and _modal.has_meta("sheet_top"):
		var over := float(_modal.get_meta("sheet_top")) - 28.0
		var under_dots := steps_view.position.y + 24.0
		y = maxf(minf(y, over), under_dots if over >= under_dots else steps_view.position.y - 8.0)
	bubble.position = Vector2(clampf(head.x + 30, 8, size.x - bubble.size.x - 8), y)
	steps_view.visible = (step in step_list() or step == "result") and not bubble.get_rect().intersects(steps_view.get_rect())

## The customer at the counter says what they want (SEN-C-480): their words under them, Okay! to take the order, What?
## to have it said again plainly (once; then the plain words are what they say), Let customer go. SEN-C-637: a line at a
## time, a tap for the next; the keys come with the last line, and the patience runs from when it is up (`_start_talk`).
func _show_order() -> void:
	step = "order"
	_set_step_dot()
	customer.stand()
	bubble.visible = false
	set_tools([])
	var asked := _asked()
	var kind := Shop.kind_of(order)
	var keys: Array = [{"id": "okay", "text": Cards.LINES.okay}]
	# SEN-C-753: on a guess the key asks for a clue (one more word, SEN-C-745 call 9).
	if not asked: keys.append({"id": "what", "text": Cards.LINES.clue if kind == "guess" else Cards.LINES.what,
		"kind": UiCommandButton.Kind.SECONDARY})
	keys.append({"id": "let_go", "text": Cards.LINES.let_go, "link": true})
	_first_line()
	var again := Talk.repeat_lines(rules, order) if kind == "plain" else Talk.clue_more_lines(rules, order)
	_open_talk(again if asked else Talk.order_lines(rules, order), keys)
	if talk.is_last(): _start_talk()
	else: talk.finished.connect(_start_talk)

## What? was answered for this order: here, or (a vague order) by the server.
func _asked() -> bool:
	return asked_shown or order.get("asked") == true

## The customer's words right under their face (SEN-C-694, the owner's SEN-C-693: the foot of the screen was too low on a
## portrait phone), the tail up to their head; with a sheet open, above the sheet. `said`: their lines, one at a time
## (SEN-C-637); each line keeps the card's top where it was.
func _open_talk(said: Array, keys: Array) -> void:
	_drop_talk()
	talk = Cards.TalkCard.new(Talk.name_of(order), said, size.x - 24.0, keys)
	talk.key_pressed.connect(_talk_key)
	talk.line_shown.connect(func(_at): _place_talk())
	_hud.add_child(talk)
	_place_talk()
	talk.pivot_offset = Vector2(talk.tail_x, 0)
	talk.scale = Vector2.ONE * 0.88
	talk.create_tween().tween_property(talk, "scale", Vector2.ONE, UiTokens.MOTION_DURATION_MODERATE_MS / 1000.0) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _place_talk() -> void:
	if not is_instance_valid(talk) or talk.get_parent() != _hud: return
	var bottom := size.y - _safe(false) - 16.0
	if _modal != null and _modal.has_meta("sheet_top"): bottom = float(_modal.get_meta("sheet_top")) - 12.0
	var y := bottom - talk.size.y
	# The tail's tip under the chin of the customer at the counter; never down over a sheet or past the safe foot.
	if customer.is_inside_tree(): y = minf(_station_point(CHIN).y + Cards.TalkCard.TAIL, y)
	talk.position = Vector2(12, y)
	talk.tail_x = _station_point(HEAD).x - talk.position.x
	# Over a sheet too tall to leave room under the step dots, the words give way to it.
	talk.visible = talk.position.y >= steps_view.position.y + 24.0 or not (_modal != null and _modal.has_meta("sheet_top"))

func _drop_talk() -> void:
	if is_instance_valid(talk): talk.queue_free()
	talk = null

func _talk_key(id: String) -> void:
	match id:
		"okay": _take_order()
		"what": ask_again()
		"let_go": ask_let_go(false, true)

## What? (换一种说法): the order said again plainly, sauce first (T-03). A vague order tells the server first (`pizza_ask`:
## its bonus is gone, C-434 §2.3); unheard, nothing changes.
func ask_again() -> void:
	if step != "order" or busy or order.is_empty() or _asked(): return
	# A vague order, a guess and a variant tell the server (their bonus goes, SEN-C-753 call 9).
	if order.get("vague") == true or Shop.kind_of(order) in ["guess", "variant"]:
		busy = true
		var id := int(order.id)
		var r := {}
		for attempt in 2:
			r = await send([{"type": "pizza_ask", "order_id": id}])
			if not is_inside_tree(): return
			if str(r.get("code", "")) != "VERSION_CONFLICT": break
		busy = false
		if not r.get("ok", false):
			_toast_line(LINES.offline if lost(r) else LINES.failed)
			return
		if Shop.order_of(farm).get("id") == id: order = _farm_order()
	asked_shown = true
	_show_order()

## The ticket: the customer's words over the page (tap anywhere closes them; held, they show while held).
func show_receipt() -> void:
	if order.is_empty() or step == "order": return
	close_modal()
	var veil := _scrim(UiTokens.COLOR_SCRIM_MODAL)
	var card := Cards.Receipt.new(Talk.name_of(order), Talk.receipt(rules, order, _asked(), twist_said), Art.number(order), size.x - 24.0)
	card.tapped.connect(close_modal)
	veil.add_child(card)
	card.position = Vector2(12, steps_view.position.y + 24)
	_open_modal(veil)

## Okay!: the stamp lands on the words, they fly into the ticket, the bench comes (S01 → S02).
func _take_order() -> void:
	if step != "order" or busy or not is_instance_valid(talk) or not talk.is_last(): return
	busy = true
	set_tools([])
	var card := talk
	talk = null
	for k in card.keys.values(): k.disabled = true
	var stamp := TextureRect.new()
	stamp.texture = Art.art("order_stamp")
	stamp.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stamp.size = Vector2(56, 56)
	stamp.position = card.position + card.size - Vector2(72, 64)
	stamp.pivot_offset = stamp.size * 0.5
	stamp.scale = Vector2.ONE * 1.3
	stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(stamp)
	_buzz(20)
	var tw := create_tween()
	tw.tween_property(stamp, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.15)
	tw.tween_callback(func(): stamp.queue_free())
	tw.tween_property(card, "position", ticket.position, UiTokens.MOTION_DURATION_FLY_MS / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(card, "scale", Vector2.ONE * 0.12, UiTokens.MOTION_DURATION_FLY_MS / 1000.0)
	await tw.finished
	if not is_inside_tree(): return
	card.queue_free()
	ticket.number = Art.number(order)
	UiMotion.land(ticket)
	busy = false
	# A new order starts from a ball of dough in its bowl, nothing in hand (SEN-C-481).
	work = Shop.Work.new(rules.sauces.size())
	topped = -1
	bake = {}
	_leave_oven()
	_fresh_finish()
	tool = {}
	_show_top()

# ---------------------------------------------------------------- 02 the bench
func _show_top() -> void:
	step = "top"
	_set_step_dot()
	bubble.visible = false
	_clear_extras()
	_show_station("prep")
	_ensure_dough()
	_seat()
	_dough.position = Vector2.ZERO
	_dough.scale = Vector2.ONE
	# Raw again: the last pizza's browning is not this one's (C-483#54).
	_dough.bake_look("raw")
	_dough.set_sectors([])
	_dough.set_cuts([], [])
	_dough.set_divider(Shop.split(order))
	_dough.show_work(work)
	_build_trays()
	heat.visible = false
	hint.visible = false
	bowl.visible = true
	# What was in hand stays in hand if this bench has it (nothing is picked for the player: GEN-008).
	if not tool.is_empty() and not _tray_list.any(func(t): return t.kind == tool.get("kind") and t.id == tool.get("id")):
		tool = {}
	_refresh_top()
	save_snapshot()

func _ensure_dough() -> void:
	if _dough != null: return
	_dough = Dough.new(rules.sauces.size())
	_dough.name = "Pizza"
	_dough.radius = DOUGH_R

func _build_trays() -> void:
	for c in _trays.get_children():
		_trays.remove_child(c)
		c.queue_free()
	# SEN-C-753: the trays are what the pizza level has opened (the shift's level: a level up joins the next shift).
	# SEN-C-781: after the oven only what goes on then; before it, more than TAB_AT in two tabs (the base, the cheese crust
	# and the sprinkles; the toppings), the tab shown kept from pizza to pizza.
	_tray_list = Shop.bench(rules, order, Shop.raw_rules(), Shop.level_of(farm), step == "dress")
	var shown := _tray_list
	var tabbed := step == "top" and _tray_list.size() > TAB_AT
	if tabbed:
		shown = _tray_list.filter(func(t): return (t.kind == "topping") == (_tab == 1))
		if not is_instance_valid(_tabs):
			_tabs = Parts.TrayTabs.new([LINES.tab_base, LINES.tab_toppings])
			_tabs.changed.connect(func(at: int):
				_tab = at
				_build_trays()
				_refresh_top())
			_hud.add_child(_tabs)
		_tabs.at = _tab
	elif is_instance_valid(_tabs):
		_tabs.queue_free()
		_tabs = null
	for t: Dictionary in shown:
		var tray := Parts.Tray.new(t.kind, t.id)
		var picked := t
		tray.picked.connect(func(): _tray_tapped(picked))
		tray.dragged.connect(func(at: Vector2): _drag_from_tray(picked, at))
		tray.dropped.connect(func(at: Vector2): _drop_from_tray(picked, at))
		_trays.add_child(tray)
	_trays.mouse_filter = Control.MOUSE_FILTER_PASS
	_trays.visible = true
	_layout()

## Takes an ingredient up into the hand (what a tap on its tray or a drag out of it does). SEN-C-781: the first time (never
## on a pizza handed over yet, once a visit) its gesture is shown over the pizza.
func pick_tool(kind: String, id: String, talk := true) -> void:
	tool = {"kind": kind, "id": id}
	_refresh_top()
	if Shop.uses_of(farm, "cheese" if id == "mozzarella" else id) == 0 and not _demoed.has(id) and work != null and work.is_flat():
		_demoed[id] = true
		show_demo(kind, id)
	# On from the sauce: a customer who changes their mind says so now (a drag out of a tray hears it once let go).
	if talk and kind != "sauce": _twist_if_due()

## A tap on a tray: its ingredient up into the hand; tapped again, back into the tray.
func _tray_tapped(t: Dictionary) -> void:
	if not step in ["top", "dress"] or paused: return
	if tool.get("kind") == t.kind and tool.get("id") == t.id:
		tool = {}
		_refresh_top()
	else: pick_tool(str(t.kind), str(t.id))

## The tray in hand lifted, the dough's bowl, and the Bake peel: open once the dough is rolled out and has anything on it.
## Nothing about the order (SEN-C-481: no count, tick, progress or dimmed half; GEN-007, GEN-008, GEN-009).
func _refresh_top() -> void:
	if not step in ["top", "dress"] or work == null: return
	for tray: Parts.Tray in _trays.get_children():
		tray.picked_now = tray.kind == tool.get("kind") and tray.id == tool.get("id")
	_dough.set_hint(hint_for(tool))
	# SEN-C-781: after the oven, Slice (or what follows) goes on: nothing has to go on there.
	if step == "dress":
		set_tools([_next_tool("dress", true)])
		return
	bowl.full = work.dough == Shop.Work.BALL
	set_tools([{"id": "bake", "art": Art.art("peel_button"), "text": LINES.bake, "disabled": not work.is_flat() or work.is_empty()}])

## SEN-C-753 (SEN-C-745 call 19): the dashed hint for the ingredient in hand while it has been on fewer than three served
## pizzas: where it goes and a circle for each piece a half (this order's amount when it asks for it, else the usual one);
## {} for none. Only what is in hand; nothing says whether the order wants it.
func hint_for(t: Dictionary) -> Dictionary:
	var id := str(t.get("id", ""))
	if id == "" or not Shop.hints(rules, farm, id): return {}
	var kind := str(t.get("kind", ""))
	if kind in ["sauce", "cheese"]: return {"id": id, "where": "cover"}
	var pl := Shop.placement(rules, id)
	var amount := "normal"
	if kind == "season": amount = str(rules.get("season_amount", "few"))
	for h in Shop.HALVES:
		var w := Shop.want(order, h)
		if w.toppings.has(id): amount = str(w.toppings[id])
		if w.after.has(id): amount = str(w.after[id])
	var range_: Array = rules.get("amounts", {}).get(amount, [4, 6])
	var n := ceili((float(range_[0]) + float(range_[1])) * 0.5)
	if str(pl.get("where", "even")) == "even": n = maxi(n, 3)
	# SEN-C-781: a fixed amount (two bacon strips a half, one basil leaf a slice of this order) whatever the order wants.
	var fixed = pl.get("count")
	if fixed is Array and not fixed.is_empty(): n = int(fixed[0])
	elif str(fixed) == "slices": n = Shop.slices_wanted(order) / 2
	return {"id": id, "where": str(pl.get("where", "even")), "n": n}

## SEN-C-781: the finger showing an ingredient's gesture over the pizza (Parts.Demo): a tap at a few of its hint's spots,
## rubbing over the face (a sauce, the cheese, a scattered one) or drawing its line (a bacon strip, the crust round the
## rim, a zigzag through the middle).
func show_demo(kind: String, id: String) -> void:
	if _dough == null or not _dough.is_inside_tree(): return
	if is_instance_valid(demo): demo.queue_free()
	var gesture := "spread" if kind in ["sauce", "cheese"] else Shop.gesture_of(rules, id)
	var h := hint_for({"kind": kind, "id": id})
	var where := str(Shop.placement(rules, id).get("where", "even"))
	var path: Array = []
	match gesture:
		"line":
			if where == "ring":
				for k in 13: path.append(Vector2.from_angle(deg_to_rad(90.0 + k * 25.0)) * 0.95)
			else:
				var lines: Array = Dough.hint_lines(where, int(h.get("n", 2)))
				if not lines.is_empty(): path = [lines[0][0], lines[0][1]]
		"spread":
			for k in 7: path.append(Vector2(-0.6 + k * 0.2, 0.3 if k % 2 == 0 else -0.3))
		_:
			path = Dough.hint_spots(where, maxi(1, mini(2, int(h.get("n", 2))))).slice(0, 3)
	if path.is_empty(): return
	var xf := _dough.get_global_transform_with_canvas()
	demo = Parts.Demo.new()
	demo.kind = gesture
	demo.points = PackedVector2Array(path.map(func(p: Vector2): return xf * _dough.from_dough(p)))
	_hud.add_child(demo)

## The change of mind (the server's `twist`, C-434 §2.3: after the sauce) is due: not said yet, and the sauce is on (or the
## order wants none); at the Bake peel always (V-1735: it counts whether or not the sauce went on).
func _twist_due(baking := false) -> bool:
	if twist_said or step != "top" or work == null or Talk.twist(order).is_empty(): return false
	if baking: return true
	var wants_sauce := Shop.HALVES.any(func(h): return Shop.want(order, h).sauce != null)
	return not wants_sauce or Array(work.sauce_grid()).any(func(v): return int(v) != 0)

## The customer calls it over from the counter: their words over the bench until Okay! (or a tap), then the ticket holds
## them too. True when said now.
func _twist_if_due(baking := false) -> bool:
	if not _twist_due(baking): return false
	twist_said = true
	save_snapshot()
	close_modal()
	var veil := _scrim(UiTokens.COLOR_SCRIM_MODAL)
	var card := Cards.TalkCard.new(Talk.name_of(order), Talk.twist_lines(rules, order), size.x - 24.0,
		[{"id": "okay", "text": Cards.LINES.okay}])
	card.name = "TwistCard"
	var heard := func():
		close_modal()
		UiMotion.land(ticket)
	card.key_pressed.connect(func(_id): heard.call())
	card.tapped.connect(heard)
	# A tap round the card is a tap on it (SEN-C-637: the next line, the last one heard).
	veil.gui_input.connect(func(e: InputEvent):
		if ((e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch) and not e.pressed \
				and e.device != InputEvent.DEVICE_ID_EMULATION and is_instance_valid(card):
			card.tap())
	veil.add_child(card)
	card.position = Vector2(12, ticket.position.y + ticket.size.y + 14.0)
	card.tail_x = ticket.position.x + ticket.size.x * 0.5 - 12.0
	_open_modal(veil)
	veil.set_meta("on_back", heard)
	_buzz(20)
	return true

func _changed(stroke_only := false) -> void:
	if stroke_only: _dough.show_paint()
	else: _dough.show_work(work)
	_refresh_top()

## A point on the screen as the dough's (x right, y up, radius 1).
func dough_point(screen: Vector2) -> Vector2:
	return _dough.to_dough(_dough.get_global_transform_with_canvas().affine_inverse() * screen)

func on_dough(screen: Vector2) -> bool:
	return _dough != null and dough_point(screen).length() <= 1.0

## The point is on the board where the dough lies (its middle, out to BOARD_REACH dough radii).
func on_board(screen: Vector2) -> bool:
	return _dough != null and dough_point(screen).length() <= BOARD_REACH

## A press on the bench (SEN-C-481). Dough on the board, not rolled out yet: the press rolls it. Rolled out: with sauce or
## cheese in hand a stroke begins (it may start off the dough, C-435 §1.4); otherwise a piece under the finger is noted
## (a drag moves it, a tap puts a new one down; SEN-C-694: the pizza itself is not taken up, there is no bin).
func bench_press(at: Vector2) -> void:
	_talk_press = at if step in ["order", "result"] else Vector2.INF
	if step == "bake":
		_oven_press(at)
		return
	if step == "cut":
		_cut_press(at)
		return
	if step in ["box", "serve"]:
		_carry_press(at)
		return
	if not step in ["top", "dress"] or paused or work == null: return
	_press = at
	_press_at = int(clock.call())
	_press_far = 0.0
	_last_at = at
	_stroke = false
	_lifted = -1
	_under = -1
	_rolling = false
	_drawing = false
	_scatter_at = Vector2.INF
	if work.dough == Shop.Work.BOARD:
		_rolling = on_board(at)
		return
	if not work.is_flat(): return
	# SEN-C-781: with a drawn ingredient in hand a press on the pizza starts its stroke; with a scattered one it drops the
	# first piece (a drag drops more).
	var gesture := Shop.gesture_of(rules, str(tool.get("id", ""))) if tool.get("kind") in ["topping", "after", "crust"] else "dot"
	if gesture == "line" and on_dough(at):
		var q := dough_point(at)
		_drawing = work.begin_line(str(tool.id), q.x, q.y) >= 0
		if _drawing: _changed()
		return
	if gesture == "spread" and on_dough(at):
		_put(str(tool.kind), str(tool.id), at)
		_scatter_at = dough_point(at)
		return
	if tool.get("kind") in ["sauce", "cheese"]:
		_stroke = true
		_stroke_paused = false
		_cheese_due = tool.get("kind") == "cheese"
		work.begin_stroke(tool.kind, Shop.sauce_code(rules, tool.id) if tool.kind == "sauce" else 0)
		_ghost_start(Art.tool_art(str(tool.kind), str(tool.id)), at)
		if on_dough(at):
			var p := dough_point(at)
			work.add_point(p.x, p.y)
			_stroke_fx(at)
			_changed(true)
		return
	if on_dough(at):
		var p := dough_point(at)
		_under = work.piece_at(p.x, p.y)
		# After the oven only what went on after it moves (SEN-C-781): the baked toppings stay.
		if step == "dress" and not work.pieces.any(func(x): return int(x.i) == _under and (x.k == "after" or rules.after.has(str(x.id)))):
			_under = -1

func bench_drag(at: Vector2) -> void:
	if step == "bake":
		_oven_drag(at)
		return
	if step == "cut":
		_cut_drag(at)
		return
	if _carry != "":
		_carry_drag(at)
		return
	if not step in ["top", "dress"] or work == null or _press == Vector2.INF: return
	_press_far = maxf(_press_far, at.distance_to(_press))
	var from := _last_at
	_last_at = at
	if _rolling:
		roll(from, at)
		return
	if _drawing:
		if on_dough(at):
			var q := dough_point(at)
			work.add_line_point(q.x, q.y)
			_dough.get_node("Pieces").queue_redraw()
		return
	if _scatter_at != Vector2.INF:
		if on_dough(at) and dough_point(at).distance_to(_scatter_at) >= SPREAD_STEP:
			_put(str(tool.kind), str(tool.id), at)
			_scatter_at = dough_point(at)
		return
	if _lifted >= 0:
		_ghost_move(at)
		return
	if _under >= 0 and _press_far >= TAP:
		_lift_piece(_under, at)
		return
	if _stroke: _stroke_to(at)

func bench_release(at: Vector2) -> void:
	# The customer talking (SEN-C-637): a tap anywhere (not a drag) is a tap on their words, the next line.
	if step in ["order", "result"] and is_instance_valid(talk) and talk.visible and not paused:
		if _talk_press != Vector2.INF and at.distance_to(_talk_press) < TAP: talk.tap()
		_talk_press = Vector2.INF
		return
	if step == "cut":
		_cut_release(at)
		return
	if _carry != "":
		_carry_release(at)
		return
	if not step in ["top", "dress"] or work == null or _press == Vector2.INF: return
	var tap := _press_far < TAP and at.distance_to(_press) < TAP
	if _drawing:
		_drawing = false
		work.end_line()
		Sfx.play("sfx_pizza_topping")
		_buzz(15)
		_after_change()
	elif _scatter_at != Vector2.INF:
		_scatter_at = Vector2.INF
	elif _rolling:
		save_snapshot()
	elif _lifted >= 0:
		_dough.get_node("Pieces").lifted = -1
		if on_dough(at):
			var p := dough_point(at)
			# A stroke moved so far some of it would be off the pizza stays where it was (SEN-C-781).
			if work.move_fits(_lifted, p.x, p.y):
				work.move(_lifted, p.x, p.y)
				_buzz(15)
		else:
			work.remove(_lifted)
		_ghost_end()
		_lifted = -1
		_after_change()
	elif _stroke:
		_ghost_end()
		work.end_stroke()
		_stroke = false
		_after_change()
	elif tap and on_dough(at) and work.is_flat() and tool.get("kind") in ["topping", "season", "after"]:
		# A tap puts one down, even on top of another (T-01: a tap by a piece used to pick that piece up instead, and the
		# piece meant was never put down).
		_put(str(tool.kind), str(tool.id), at)
	_press = Vector2.INF
	_rolling = false
	_under = -1

## The stroke under way goes on to `at`: off the dough it pauses; back on, it goes on as a new stroke from there (not
## across the gap).
func _stroke_to(at: Vector2) -> void:
	_ghost_move(at)
	if on_dough(at):
		if work.actions.is_empty() or not work.actions.back().k in ["sauce", "cheese"] or _stroke_paused:
			work.end_stroke()
			work.begin_stroke(tool.kind, Shop.sauce_code(rules, tool.id) if tool.kind == "sauce" else 0)
			_stroke_paused = false
		var p := dough_point(at)
		work.add_point(p.x, p.y)
		_stroke_fx(at)
		_changed(true)
	elif not work.actions.is_empty() and work.actions.back().k in ["sauce", "cheese"] and not work.actions.back().p.is_empty():
		_stroke_paused = true

## A piece under the finger taken up to be moved (or dragged off).
func _lift_piece(i: int, at: Vector2) -> void:
	_lifted = i
	_under = -1
	var found: Array = work.pieces.filter(func(x): return x.i == i)
	if found.is_empty():
		_lifted = -1
		return
	_ghost_start(Art.art(str(found[0].id)), at)
	_dough.get_node("Pieces").lifted = i
	_dough.get_node("Pieces").queue_redraw()

## One topping (or pinch) at a screen point on the dough, at the most the server takes (max_toppings / max_season).
func _put(kind: String, id: String, at: Vector2) -> void:
	var piece_kind := "top" if kind == "topping" else "after" if kind == "after" else "season"
	var have := work.pieces.filter(func(p): return p.k == piece_kind).size()
	if have >= int(rules.get("max_season" if piece_kind == "season" else "max_toppings", 60)): return
	var p := dough_point(at)
	work.place(id, p.x, p.y, randf_range(-20.0, 20.0), piece_kind)
	Sfx.play("sfx_pizza_topping")   # C-692 Z6
	_buzz(15)
	_after_change()

func _after_change() -> void:
	_changed()
	save_snapshot()

# ---- the dough (SEN-C-481, GEN-003)
## The ball out of its bowl, under the finger.
func drag_dough(at: Vector2) -> void:
	if step != "top" or paused or work == null or work.dough != Shop.Work.BALL: return
	if _ghost == null: _ghost_start(null, at, true)
	_ghost_move(at)

## Let go: on the board it lies there, a ball to roll out; anywhere else it goes back into the bowl.
func drop_dough(at: Vector2) -> void:
	_ghost_end()
	if step != "top" or paused or work == null or work.dough != Shop.Work.BALL: return
	if not on_board(at):
		bowl.queue_redraw()
		return
	work.dough = Shop.Work.BOARD
	work.rolled = 0.0
	Sfx.play("sfx_pizza_dough")   # C-692 Z2
	_buzz(15)
	_dough.show_work(work)
	_bump_dough()
	_refresh_top()
	save_snapshot()

## Rubbing the dough on the board from `from` to `at` rolls it out by the way the finger went; rolled out fully, it is
## flat and takes the toppings.
func roll(from: Vector2, at: Vector2) -> void:
	# Rolled out during this press: the rest of it does nothing (the rubbing never carries the pizza off).
	if work == null or work.dough != Shop.Work.BOARD: return
	var station_scale := _station.scale.x if _station != null and _station.scale.x > 0.0 else 1.0
	work.rolled = clampf(work.rolled + from.distance_to(at) / station_scale / maxf(1.0, roll_path), 0.0, 1.0)
	if work.rolled >= 1.0:
		work.dough = Shop.Work.FLAT
		work.rolled = 1.0
		_buzz(25)
		_dough.show_work(work)
		_bump_dough()
		_refresh_top()
		save_snapshot()
		return
	_dough.show_dough()

## A tween of the pizza on the bench (a bounce, taken up, put back); the one before it stops. A station change stops it
## too (_seat): a tween on a node out of the tree waits, and would finish later on another station (the box's own size).
func _bench_tween() -> Tween:
	if _dough_tween != null: _dough_tween.kill()
	_dough_tween = _dough.create_tween()
	return _dough_tween

## The dough settles with a small bounce (put on the board, rolled out).
func _bump_dough() -> void:
	if _dough == null: return
	var tw := _bench_tween()
	_dough.scale = Vector2.ONE * 1.06
	tw.tween_property(_dough, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

# ---- the trays
## A drag out of a tray takes the ingredient up into the hand and straight to the pizza: a topping or a pinch under the
## finger, put down where it is let go; sauce or cheese spread along the way the finger goes over the dough.
func _drag_from_tray(t: Dictionary, at: Vector2) -> void:
	if not step in ["top", "dress"] or paused: return
	if tool.get("kind") != t.kind or tool.get("id") != t.id: pick_tool(str(t.kind), str(t.id), false)
	if t.kind in ["sauce", "cheese"]:
		if _ghost == null: _ghost_start(Art.tool_art(str(t.kind), str(t.id)), at)
		if work == null or not work.is_flat():
			_ghost_move(at)
			return
		if not _tray_stroke:
			_tray_stroke = true
			_stroke_paused = true
			_cheese_due = t.kind == "cheese"
			work.begin_stroke(t.kind, Shop.sauce_code(rules, t.id) if t.kind == "sauce" else 0)
		_stroke_to(at)
		return
	if _ghost == null: _ghost_start(Art.art(str(t.id)), at)
	_ghost_move(at)

func _drop_from_tray(t: Dictionary, at: Vector2) -> void:
	if _tray_stroke:
		_tray_stroke = false
		_ghost_end()
		work.end_stroke()
		_after_change()
		return
	_ghost_end()
	# A drawn ingredient is not put down by a drop (SEN-C-781): it is in hand, the next press on the pizza draws it.
	if step in ["top", "dress"] and t.kind in ["topping", "season", "after"] and work != null and work.is_flat() and on_dough(at) \
			and Shop.gesture_of(rules, str(t.id)) != "line":
		_put(str(t.kind), str(t.id), at)
	if step == "top" and t.kind != "sauce": _twist_if_due()

## What is under the finger, lifted off the bench (its shadow under it): an ingredient, a piece, a tool, or (`ball`) the
## dough out of its bowl.
func _ghost_start(tex: Texture2D, at: Vector2, ball := false) -> void:
	_ghost_end()
	_ghost = Ghost.new()
	_ghost.name = "Ghost"
	_ghost.texture = tex
	_ghost.ball = ball
	var scale_now := _station.scale.x if _station != null else 1.0
	var side := DOUGH_R * (2.0 * Dough.BALL_SCALE if ball else Dough.PIECE * 1.15) * scale_now
	_ghost.size = Vector2(side, side)
	_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_ghost)
	_ghost_move(at)

func _ghost_move(at: Vector2) -> void:
	if _ghost != null: _ghost.position = at - _ghost.size * 0.5 - Vector2(0, 0 if _ghost.ball else 28)

func _ghost_end() -> void:
	if _ghost != null: _ghost.queue_free()
	_ghost = null

## The cheese's shower (SEN-C-441's sprinkle) under the finger.
func _stroke_fx(at: Vector2) -> void:
	if tool.get("kind") != "cheese": return
	if _cheese_due:
		_cheese_due = false
		Sfx.play("sfx_pizza_cheese")   # C-692 Z5: once a press, as the first cheese lands
	if DisplayServer.get_name() == "headless": return
	if _sprinkle == null:
		_sprinkle = (load(SPRINKLE) as PackedScene).instantiate()
		_hud.add_child(_sprinkle)
	_sprinkle.position = at
	_sprinkle.restart()

func _tool_pressed(id: String) -> void:
	match id:
		"open": open_shop()
		"book":
			if step == "counter": open_book()
		"take": _take_order()
		"tool": pass
		"bake":
			if step == "top" and not _twist_if_due(true): _to_oven()
			elif step == "bake": push_in()
		"slice": _to_cut()
		"box_it":
			if next_step(step) == "box": _to_box()
			else: _to_serve()
		"serve": _to_serve()

func _tool_refused(id: String) -> void:
	if id == "bake" and step == "top": _toast_line(LINES.empty)
	elif id in ["box_it", "serve"] and step == "cut": _toast_line(LINES.slice_first)

# ---------------------------------------------------------------- 03 the brick oven (SEN-C-483)
func _to_oven() -> void:
	if work == null or work.is_empty():
		_toast_line(LINES.empty)
		return
	topped = now_rel()
	_dough.set_hint({})
	_show_bake()

## The pizza on the peel at the oven's mouth, waiting to be pushed in (or, with its bake done, on to the next step).
func _show_bake() -> void:
	if _dough != null: _dough.set_hint({})
	if baked():
		_after_bake()
		return
	step = "bake"
	_set_step_dot()
	_trays.visible = false
	_clear_extras()
	_leave_oven()
	_show_station("bake")
	_ensure_dough()
	_dough.set_divider(false)
	_dough.set_cuts([], [])
	_seat()
	_dough.position = Vector2.ZERO
	_dough.scale = Vector2.ONE
	_dough.rotation = 0.0
	_dough.show_work(work)
	_dough.bake_look("raw")
	_dough.set_sectors([])
	var oven := Shop.oven_of(rules, order)
	heat.width = float(oven.get("width", 0.15))
	heat.top = Shop.OVEN_TARGET * (1.0 + float(rules.get("oven", {}).get("zero_off", 0.4)))
	heat.level = 0.0
	heat.visible = true
	_peel_out(true)
	set_tools([])
	_show_hint("up")
	save_snapshot()
	_layout()

## Push the peel up (a swipe up from the pizza): the pizza slides in, the view closes in on the oven floor, the fire
## starts on the order's side. Once per order.
func push_in() -> void:
	if step != "bake" or in_oven() or baked() or paused: return
	oven_run = Shop.OvenRun.new(rules.get("oven", {}), Shop.oven_of(rules, order))
	oven_run.push(now_rel())
	_was_flaring = false
	Sfx.play("sfx_pizza_oven_in")   # C-692 Z8 (the oven's loop, Z9, from the next frame: _process)
	_buzz(20)
	_peel_in()
	_show_hint("turn")
	var tw := create_tween()
	tw.tween_property(self, "_oven_zoom", OVEN_ZOOM, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_push_tweens.append(tw)
	_fire = Parts.Fire.new()
	_fire.radius = _dough.radius
	_fire.side = Shop.fire_side(oven_run.oven, 0)
	var socket := _station.get_node_or_null(^"BladeAssembly/PizzaSocket")
	if socket != null:
		socket.add_child(_fire)
		socket.move_child(_fire, 0)

## Each frame in the oven: the pizza follows the finger, the model bakes, the sectors brown, the gauge moves; a flare's
## flash and buzz as it starts, the fire moving when it shifts; out by itself at the oven's longest.
func _oven_tick() -> void:
	var now_ms := now_rel()
	oven_run.update(now_ms)
	var t := oven_run.since(now_ms)
	_dough.rotation = -deg_to_rad(oven_run.turn)
	_dough.set_sectors(oven_run.bake.sectors)
	var mean := oven_run.bake.mean()
	heat.level = mean
	# The finish only when it changes (it swaps the art and redraws the masks).
	var look := Shop.look_of(mean, float(oven_run.oven.get("width", 0.15)))
	if _dough.finish != look: _dough.bake_look(look)
	if is_instance_valid(_fire):
		var side = Shop.fire_side(oven_run.oven, t)
		if side != _fire.side: Sfx.play("sfx_pizza_shift")   # C-692 Z11: the fire moves over
		_fire.side = side
		var flaring := Shop.flaring(oven_run.oven, t)
		_fire.flare = flaring
		if flaring and not _was_flaring:
			_flare_heard = Sfx.play(FLARE_SOUND)   # C-692 Z10 (C-483's missing flare), its 2 s
			_buzz(60)
			_flash.color.a = 0.45
			_flash.create_tween().tween_property(_flash, "color:a", 0.0, 0.35)
		_was_flaring = flaring
	if hint.visible and hint.kind == "turn" and absf(oven_run.turn) > 45.0: hint.visible = false
	if heat.zone(mean) == "right" and not (hint.visible and hint.kind == "down"): _show_hint("down")
	if t >= int(oven_run.ov.get("max_ms", 60000)) - OVEN_SPARE_MS: pull_out()

## In the oven long enough to come out: the server takes no bake shorter than the oven's `min_ms` (bad_bake_time).
func can_pull() -> bool:
	return in_oven() and oven_run.since(now_rel()) >= int(oven_run.ov.get("min_ms", 3000))

## Pull the peel down (a swipe down from below the pizza): out of the oven, once; the server bakes it again from the
## record. Straight on to the cutting board (or the box, or the hand-over) after a moment to see it. Out before the
## oven's shortest time (the pause, the background; V-1768) it is no bake the server would take: back on the peel at the
## mouth, unbaked, to be pushed in again.
func pull_out() -> void:
	if not in_oven(): return
	if not can_pull():
		_show_bake()
		return
	oven_run.pull(now_rel())
	bake = oven_run.record()
	var r := Shop.bake_model(oven_run.ov, oven_run.oven, bake.turns, int(bake.out_ms) - int(bake.in_ms))
	_dough.set_sectors(r.sectors)
	var look := Shop.look_of(float(r.mean), float(oven_run.oven.get("width", 0.15)))
	_dough.bake_look(look)
	heat.level = float(r.mean)
	Sfx.play("sfx_pizza_oven_out")   # C-692 Z12
	if look == "burnt":
		step_title(LINES.burnt)
		Sfx.play("sfx_pizza_burnt")   # C-692 Z13
		_buzz(40)
	else: _buzz(20)
	hint.visible = false
	_peel_out(false)
	if is_instance_valid(_fire): _fire.queue_free()
	_fire = null
	var tw := create_tween()
	tw.tween_property(self, "_oven_zoom", 1.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	save_snapshot()
	await get_tree().create_timer(0.7).timeout
	while is_inside_tree() and paused: await get_tree().process_frame
	if is_inside_tree() and step == "bake" and baked(): _after_bake()

## The baked pizza as it came out (the record run through the model again): its sectors and its finish.
func _show_baked() -> void:
	if _dough == null: return
	if not baked():
		_dough.set_sectors([])
		_dough.bake_look("raw")
		return
	var oven := Shop.oven_of(rules, order)
	var r := Shop.bake_model(rules.get("oven", {}), oven, bake.get("turns", []), int(bake.out_ms) - int(bake.in_ms))
	_dough.set_sectors(r.sectors)
	_dough.bake_look(Shop.look_of(float(r.mean), float(oven.get("width", 0.15))))

## The object that leads on from step `from` (C-435 §4.2, §5): Slice (the cutter) to the cutting board, Box it up (the
## open box) to the box, or Serve (the box handed over) straight to the counter.
func _next_tool(from: String, recommended: bool, disabled := false) -> Dictionary:
	match next_step(from):
		"cut": return {"id": "slice", "art": Art.art("cutter"), "text": LINES.slice, "recommended": recommended, "disabled": disabled}
		"box": return {"id": "box_it", "art": Art.art("box_open_button"), "text": LINES.box_it, "recommended": recommended, "disabled": disabled}
	return {"id": "serve", "art": Art.art("handoff_button"), "text": LINES.serve, "recommended": recommended, "disabled": disabled}

## The step after the oven: the cutting board, the box, or the hand-over (the rules' steps).
func _after_bake() -> void:
	_leave_oven()
	match next_step("bake"):
		"dress": _show_dress()
		"cut": _show_cut()
		"box": _show_box()
		_: _show_serve(false)

## The oven's run, its fire and the zoom gone (a new pizza, another step).
func _leave_oven() -> void:
	for tw in _push_tweens: if tw.is_valid(): tw.kill()
	_push_tweens.clear()
	oven_run = null
	if is_instance_valid(_fire): _fire.queue_free()
	_fire = null
	_turn_from = NAN
	if _oven_zoom != 1.0: _oven_zoom = 1.0
	if _dough != null: _dough.rotation = 0.0

func _set_oven_zoom(v: float) -> void:
	_oven_zoom = v
	if is_inside_tree(): _layout()

## The drawn gesture hint: up the peel, round the pizza, down the peel.
func _show_hint(kind: String) -> void:
	hint.kind = kind
	hint.visible = true
	_place_hint()

func _place_hint() -> void:
	if _dough == null or not _dough.is_inside_tree(): return
	var c := _dough.get_global_transform_with_canvas().origin
	var r: float = _dough.radius * _dough.get_global_transform_with_canvas().get_scale().x
	# Whole on the screen (C-499): the ring round the pizza no wider than the screen, the arrow down inside its right edge.
	var screen := Rect2(Vector2.ZERO, size).grow(-HINT_EDGE)
	match hint.kind:
		"turn":
			hint.size = Vector2.ONE * minf(r * 2.3, minf(screen.size.x, screen.size.y))
			hint.position = c - hint.size * 0.5
		"up":
			hint.size = Vector2(60, 140)
			hint.position = c + Vector2(-30, -hint.size.y * 0.5 - r * 0.2)
		_:
			hint.size = Vector2(60, 120)
			hint.position = c + Vector2(r * 1.05, -hint.size.y * 0.3)
	hint.position = hint.position.clamp(screen.position, screen.end - hint.size)

## The pizza's centre on the screen and the finger's angle round it, the dough's way (anticlockwise, y up), from the
## peel's socket (not turning with the pizza).
func _oven_angle(at: Vector2) -> float:
	var socket := _dough.get_parent() as Node2D if _dough != null else null
	if socket == null: return 0.0
	var p := socket.get_global_transform_with_canvas().affine_inverse() * at
	return rad_to_deg(atan2(-p.y, p.x))

## A press in the oven: the finger takes the pizza's edge (a circle round it turns it); a pull down may follow.
func _oven_press(at: Vector2) -> void:
	_turned = 0.0
	_turn_from = _oven_angle(at) if in_oven() else NAN

func _oven_drag(at: Vector2) -> void:
	if is_nan(_turn_from) or not in_oven() or paused: return
	var a := _oven_angle(at)
	var d := wrapf(a - _turn_from, -180.0, 180.0)
	_turn_from = a
	oven_run.steer(d)
	_turned += absf(d)

## A swipe down the peel from below the pizza, not a circle: out of the oven, once it has been in `min_ms`.
func _oven_swipe_down(from: Vector2) -> void:
	if not in_oven() or _turned > TURN_NOT_PULL: return
	var c := _dough.get_global_transform_with_canvas().origin
	var r: float = _dough.radius * absf((_dough.get_parent() as Node2D).get_global_transform_with_canvas().get_scale().y)
	if from.y < c.y + r * PULL_FROM: return
	# Before the oven's shortest time the pizza stays in (V-1768): it gives a little shake and a short buzz, no words
	# (C-499).
	if not can_pull():
		_not_yet()
		return
	pull_out()

## The pizza shakes on the peel (a few px side to side) with a short buzz: too soon to come out.
func _not_yet() -> void:
	if _dough == null: return
	_buzz(NOT_YET_BUZZ_MS)
	var tw := _bench_tween()
	_dough.position = Vector2.ZERO
	for k in NOT_YET_SHAKES:
		tw.tween_property(_dough, "position:x", NOT_YET_PX * (1.0 if k % 2 == 0 else -1.0), NOT_YET_S / (NOT_YET_SHAKES + 1))
	tw.tween_property(_dough, "position:x", 0.0, NOT_YET_S / (NOT_YET_SHAKES + 1))

## The peel up into the mouth and back out (the art's BladeAssembly), the fire's glow and the cheese's blisters.
func _peel_in() -> void:
	var blade := _station.get_node_or_null(^"BladeAssembly") as Node2D
	if blade == null: return
	var tw := blade.create_tween()
	tw.tween_property(blade, "position:y", -6.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(blade, "scale", Vector2.ONE * 0.82, 0.4)
	_push_tweens.append(tw)
	_fx_on(true)

func _peel_out(at_once: bool) -> void:
	var blade := _station.get_node_or_null(^"BladeAssembly") as Node2D
	if blade == null: return
	if at_once:
		blade.position.y = 102.0
		blade.scale = Vector2.ONE
	else:
		var tw := blade.create_tween()
		tw.tween_property(blade, "position:y", 102.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(blade, "scale", Vector2.ONE, 0.4)
	_fx_on(false)

func _fx_on(on: bool) -> void:
	if _station == null or DisplayServer.get_name() == "headless": return
	var air := _station.get_node_or_null(^"AirSocket")
	for c in air.get_children() if air != null else []: c.queue_free()
	var bubbles := _dough.get_node_or_null(^"Blisters") if _dough != null else null
	if bubbles != null: bubbles.queue_free()
	if not on: return
	if air != null:
		var smoke: Node2D = (load(SMOKE_FX) as PackedScene).instantiate()
		var m := (smoke as CanvasItem).material as ShaderMaterial
		if m != null: m.set_shader_parameter("density", 0.2)
		air.add_child(smoke)
	if work != null and Shop.cover(work.cheese_grid(), "L", 1) + Shop.cover(work.cheese_grid(), "R", 1) > 0.3:
		var holder := Node2D.new()
		holder.name = "Blisters"
		_dough.add_child(holder)
		var grid := work.cheese_grid()
		var k := 0
		for i in Shop.CELLS:
			if int(grid[i]) == 0 or k >= 6 or i % 5 != 0: continue
			var b: Node2D = (load(BUBBLE_FX) as PackedScene).instantiate()
			var a := deg_to_rad((i % 12) * 30.0 + 15.0)
			var r := ((i / 12) + 0.5) / 3.0
			b.position = _dough.from_dough(Vector2(cos(a), sin(a)) * r)
			holder.add_child(b)
			k += 1

# ---------------------------------------------------------------- 03b after the oven (SEN-C-781)
## The baked pizza on the cutting board, before the cutter: the trays of what goes on after the oven over the rail
## (every order the same), Slice on (or the box, or the hand-over) whenever the player likes.
func _show_dress() -> void:
	step = "dress"
	_set_step_dot()
	_clear_extras()
	heat.visible = false
	hint.visible = false
	bubble.visible = false
	bowl.visible = false
	_show_station("cut")
	_ensure_dough()
	_seat()
	_dough.position = Vector2.ZERO
	_dough.scale = Vector2.ONE * CUT_SCALE
	_dough.set_divider(Shop.split(order))
	_dough.set_cuts([], [])
	_dough.show_work(work)
	_show_baked()
	if not tool.is_empty() and tool.get("kind") != "after": tool = {}
	_build_trays()
	_refresh_top()
	save_snapshot()
	_layout()

# ---------------------------------------------------------------- 04 the cutting board (SEN-C-440)
## Slice (the cutter at the oven, or after it): the baked pizza onto the cutting board.
func _to_cut() -> void:
	if not step in ["bake", "dress"] or not baked(): return
	_show_cut()

func _show_cut() -> void:
	step = "cut"
	_set_step_dot()
	_clear_extras()
	if _dough != null: _dough.set_hint({})
	heat.visible = false
	hint.visible = false
	bubble.visible = false
	_show_station("cut")
	_ensure_dough()
	_seat()
	_dough.position = Vector2.ZERO
	_dough.scale = Vector2.ONE * CUT_SCALE
	_dough.set_divider(false)
	_dough.show_work(work)
	_show_baked()
	# The trays stay on the rail (C-435 §5: the same bench, fewer scene changes), quiet: no badges, no picking.
	_build_trays()
	_trays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for tray: Parts.Tray in _trays.get_children():
		tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rest_cutter(true)
	goal = Parts.SliceGoal.new()
	_hud.add_child(goal)
	_refresh_cut()
	save_snapshot()
	_layout()

## The cuts on the pizza, the slices they make, Box it up (from the first cut; nothing says whether the slices are the
## order's, T-05).
func _refresh_cut() -> void:
	if step != "cut": return
	var have := Shop.slices_of(cuts)
	_dough.set_cuts(cuts, [])
	if is_instance_valid(goal): goal.count = have
	set_tools([_next_tool("cut", not cuts.is_empty(), cuts.is_empty())])

## The cutter lying by the board (the art's ToolSocket, beside the pizza), or taken up by the finger.
func _rest_cutter(on: bool) -> void:
	var socket := _station.get_node_or_null(^"ToolSocket") as Node2D if _station != null else null
	if socket == null: return
	var lying := socket.get_node_or_null(^"Cutter") as Sprite2D
	if lying == null and on:
		lying = Sprite2D.new()
		lying.name = "Cutter"
		lying.texture = Art.art("working_cutter")
		lying.scale = Vector2.ONE * 0.36
		lying.position = Vector2(84, 46)
		lying.rotation_degrees = -18.0
		socket.add_child(lying)
	if lying != null: lying.visible = on

## A cut (C-435 §5): the finger takes the cutter up from off the pizza; let go off the far side. Only where it was
## pressed and where it is now count (C-482, GEN-012): the line over the pizza is straight whatever path the finger takes.
func _cut_press(at: Vector2) -> void:
	if paused or work == null: return
	_press = at
	_trail.start()
	_rest_cutter(false)
	if not is_instance_valid(_cutter):
		_cutter = TextureRect.new()
		_cutter.name = "HeldCutter"
		_cutter.texture = Art.art("working_cutter")
		_cutter.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_cutter.size = Vector2(96, 96)
		_cutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hud.add_child(_cutter)
	_cutter.visible = true
	_hold_cutter(at)

func _cut_drag(at: Vector2) -> void:
	if _press == Vector2.INF: return
	_aim_cut(at)
	_hold_cutter(at)

## The wheel (a third in from the art's top left) under the finger.
func _hold_cutter(at: Vector2) -> void:
	if is_instance_valid(_cutter): _cutter.position = at - _cutter.size * Vector2(0.36, 0.3)

## The cut a swipe from the press to `at` makes: its line (the dough's degrees, snapped through the centre and onto a
## guide line when near one), or -1 when it is no cut (an end on the pizza, wide of the middle, a line already cut, past
## the most). The preview while the finger is down and the cut on letting go are both this.
func cut_line(at: Vector2) -> float:
	if _press == Vector2.INF or _dough == null: return -1.0
	var line := Shop.cut_of(dough_point(_press), dough_point(at), Shop.guide_lines(order))
	return line if Shop.can_cut(cuts, line) else -1.0

## The one straight line shown while cutting: the cut it would make, across the pizza where it is then drawn and
## counted (the dough's cut_ends); not a cut yet, the straight line from the press to the finger, on the pizza only.
func _aim_cut(at: Vector2) -> float:
	var line := cut_line(at)
	var local: Array = _dough.cut_ends(line) if line >= 0.0 \
		else Shop.clip_to(dough_point(_press), dough_point(at), Dough.CUT_REACH).map(func(p): return _dough.from_dough(p))
	var to_trail := _trail.get_global_transform_with_canvas().affine_inverse() * _dough.get_global_transform_with_canvas()
	_trail.aim(local.map(func(p): return to_trail * p), line >= 0.0)
	return line

## Let go: the line shown is the cut (flashed along the same line and buzzed); anything else is no cut: the line
## flashes red and the cutter goes back by the board.
func _cut_release(at: Vector2) -> void:
	if _press == Vector2.INF: return
	if is_instance_valid(_cutter): _cutter.visible = false
	_rest_cutter(true)
	if paused:
		_press = Vector2.INF
		_trail.finish(false)
		return
	var line := _aim_cut(at)
	_press = Vector2.INF
	_trail.finish(line < 0.0)
	if line < 0.0: return
	cuts.append(line)
	_dough.flash_cut(line)
	Sfx.play("sfx_pizza_slice")   # C-692 Z14
	_buzz(15)
	_refresh_cut()
	save_snapshot()

## On to the hand-over (Serve: from the oven with no cutting board, from the cutting board with no box).
func _to_serve() -> void:
	if step == "cut":
		if cuts.is_empty():
			_toast_line(LINES.slice_first)
			return
		sliced = now_rel()
	_show_serve(false)

# ---------------------------------------------------------------- 05 the box (SEN-C-440)
## Box it up: the pizza and its slices into the box (only once cut; the board cannot be gone back to, C-435 §6).
func _to_box() -> void:
	if step == "cut":
		if cuts.is_empty():
			_toast_line(LINES.slice_first)
			return
		sliced = now_rel()
	elif not step in ["bake", "dress"] or not baked(): return
	_show_box()

func _show_box() -> void:
	step = "box"
	_set_step_dot()
	_clear_extras()
	if _dough != null: _dough.set_hint({})
	heat.visible = false
	hint.visible = false
	_trays.visible = false
	bubble.visible = false
	_show_station("pack")
	_ensure_dough()
	_seat()
	_dough.set_divider(false)
	_dough.set_cuts(cuts, [])
	_dough.show_work(work)
	_show_baked()
	var lid := _lid()
	if lid != null:
		lid.stop()
		lid.animation = &"close"
		lid.frame = lid.sprite_frames.get_frame_count(&"close") - 1 if sealed else 0
	var wax := _station.get_node_or_null(^"Wax") as Node2D
	if wax != null: wax.visible = sealed
	_dough.position = Vector2.ZERO if sealed else _pizza_rest()
	_dough.scale = Vector2.ONE if sealed else Vector2.ONE * PIZZA_REST_SCALE
	# Over the open lid while it waits and is carried into the box (C-499); under it once packed.
	_dough.z_index = 0 if sealed else 1
	box_card = Parts.BoxCard.new(Shop.slices_text(Shop.slices_of(cuts)))
	_hud.add_child(box_card)
	_drag_arrow = Parts.DragArrow.new()
	_hud.add_child(_drag_arrow)
	_refresh_box()
	save_snapshot()
	_layout()
	if sealed: _after_seal()

func _lid() -> AnimatedSprite2D:
	return _station.get_node_or_null(^"FoldingLid") as AnimatedSprite2D if _station != null and _station_name == "pack" else null

## The card while the box is open; no keys here (C-482: no seal key, a packed box is not undone).
func _refresh_box() -> void:
	if step != "box": return
	if is_instance_valid(box_card): box_card.visible = not sealed
	set_tools([])
	_lay_drag_arrow()

## Where the pizza waits by the open box (the box's PizzaSocket's space): PIZZA_REST_Y down the station, raised so it is
## whole on a screen showing less of the station (SEN-C-447's wide screens), but never nearer the box's middle than 1.4
## times PACK_REACH (on a squat screen its foot is then under the screen's edge): it is never packed where it waits.
func _pizza_rest() -> Vector2:
	var socket := _dough.get_parent() as Node2D if _dough != null else null
	if socket == null or _station == null: return Vector2.ZERO
	var bottom := (_station.get_global_transform_with_canvas().affine_inverse() * Vector2(0, size.y - _safe(false))).y
	var half := DOUGH_R * PIZZA_REST_SCALE * socket.scale.y
	var y := (socket.transform.affine_inverse() * Vector2(0, minf(PIZZA_REST_Y, bottom - half - 12.0))).y
	return Vector2(0, maxf(y, PACK_REACH * DOUGH_R * 1.4))

## The drag arrow: from the waiting pizza up into the box (05), from the box on the counter up to the customer (06);
## hidden while carrying, once packed and once handed over. The slices card over the open box steps aside too while the
## pizza is carried (C-506: the pizza carried over the box's top is not under it), back once it waits again.
func _lay_drag_arrow() -> void:
	if is_instance_valid(box_card) and step == "box": box_card.visible = not sealed and _carry != "pizza"
	if not is_instance_valid(_drag_arrow): return
	var from := Vector2.INF
	var to := Vector2.INF
	if step == "box" and not sealed and _dough != null and _dough.is_inside_tree():
		var socket := _dough.get_parent() as Node2D
		from = socket.get_global_transform_with_canvas() * _pizza_rest()
		from.y -= DOUGH_R * PIZZA_REST_SCALE * socket.scale.y * _station.scale.y + 6.0
		to = socket.get_global_transform_with_canvas() * Vector2.ZERO
	elif step == "serve" and pending.is_empty() and not busy and is_instance_valid(_box):
		from = _box.get_global_transform_with_canvas() * Vector2(0, -_box_half_height() - 6.0)
		to = _customer_rect().get_center()
	_drag_arrow.visible = from != Vector2.INF and _carry == "" and not paused
	if not _drag_arrow.visible: return
	var h := clampf(from.y - to.y, 0.0, 56.0)
	_drag_arrow.visible = h >= 24.0
	_drag_arrow.size = Vector2(_drag_arrow.custom_minimum_size.x, h)
	_drag_arrow.position = Vector2(from.x - _drag_arrow.size.x * 0.5, from.y - h)
	_drag_arrow.queue_redraw()

## Packed (C-482, GEN-005): the pizza dropped into the box settles in it (RETURN_S), the lid folds down by itself
## (240 ms), the wax goes on (1.4 → 1, a buzz); a second later the box is at the counter (C-435 §6). Cannot be undone.
func pack_pizza() -> void:
	if step != "box" or sealed or paused: return
	sealed = true
	boxed = now_rel()
	_refresh_box()
	save_snapshot()
	var tw := _dough.create_tween()
	tw.tween_property(_dough, "position", Vector2.ZERO, RETURN_S).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_dough, "scale", Vector2.ONE, RETURN_S)
	var lid := _lid()
	var wax := _station.get_node_or_null(^"Wax") as Node2D
	# Settled in the box, the pizza goes under the lid as it folds down over it.
	tw.tween_callback(func(): _dough.z_index = 0)
	if lid != null: tw.tween_callback(lid.play.bind(&"close"))
	tw.tween_callback(func(): Sfx.play("sfx_pizza_box"))   # C-692 Z15: the lid shut
	if wax != null:
		var rest := wax.scale
		tw.tween_interval(0.24)
		tw.tween_callback(func():
			wax.scale = rest * 1.4
			wax.visible = true
			_buzz(20))
		tw.tween_property(wax, "scale", rest, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_after_seal()

## A second after packing (held while paused), the box goes to the counter.
func _after_seal() -> void:
	await get_tree().create_timer(1.0).timeout
	while is_inside_tree() and paused: await get_tree().process_frame
	if is_inside_tree() and step == "box" and sealed: _show_serve(false)

# ---------------------------------------------------------------- carrying (C-482)
## A press on the pizza waiting by the open box, or on the box at the counter, takes it up (not while paused, packed,
## handed over or waiting on the server). The thing follows the finger from where it was taken.
func _carry_press(at: Vector2) -> void:
	_carry_back()
	if _carry_tween != null: _carry_tween.kill()
	_carry_tween = null
	if paused or busy: return
	var node: Node2D = null
	if step == "box" and not sealed and _dough != null and on_dough(at):
		_carry = "pizza"
		node = _dough
	elif step == "serve" and pending.is_empty() and _on_box(at):
		_carry = "box"
		node = _box
	if node == null: return
	node.position = _carry_home()
	_carry_grab = node.position - _parent_point(node, at)
	_lay_drag_arrow()

func _carry_drag(at: Vector2) -> void:
	var node := _carried()
	if node == null:
		_carry = ""
		return
	node.position = _parent_point(node, at) + _carry_grab

## Let go: the pizza with its centre in the box is packed, the box with its middle on the customer is handed over;
## anywhere else the thing goes back where it was taken from, nothing done and nothing lost.
func _carry_release(at: Vector2) -> void:
	var node := _carried()
	if node == null:
		_carry = ""
		return
	_carry_drag(at)
	var what := _carry
	if what == "pizza" and not paused and node.position.length() <= PACK_REACH * DOUGH_R:
		_carry = ""
		pack_pizza()
	elif what == "box" and not paused and _customer_rect().has_point(node.get_global_transform_with_canvas().origin):
		_carry = ""
		hand_over()
	else:
		_carry_back()

## What is carried back where it was taken from (a drop off its target, the pause, a new press); nothing else changes.
func _carry_back() -> void:
	var node := _carried()
	var home := _carry_home()
	_carry = ""
	if node == null: return
	_carry_tween = node.create_tween()
	_carry_tween.tween_property(node, "position", home, RETURN_S).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_carry_tween.tween_callback(_lay_drag_arrow)

## Where the carried thing waits: the pizza by the open box, the box on the counter.
func _carry_home() -> Vector2:
	return _pizza_rest() if _carry == "pizza" else BOX_REST

func _carried() -> Node2D:
	match _carry:
		"pizza": return _dough if _dough != null and _dough.is_inside_tree() else null
		"box": return _box if is_instance_valid(_box) and _box.is_inside_tree() else null
	return null

## A screen point in `node`'s parent's space.
func _parent_point(node: Node2D, at: Vector2) -> Vector2:
	return (node.get_parent() as CanvasItem).get_global_transform_with_canvas().affine_inverse() * at

## The box's picture (the handoff art's SealedBox) under a screen point, and its half height in the box's own space.
func _on_box(at: Vector2) -> bool:
	var art := _box.get_node_or_null(^"SealedBox") as Sprite2D if is_instance_valid(_box) else null
	return art != null and art.get_rect().has_point(art.get_global_transform_with_canvas().affine_inverse() * at)

func _box_half_height() -> float:
	var art := _box.get_node_or_null(^"SealedBox") as Sprite2D if is_instance_valid(_box) else null
	return art.get_rect().size.y * art.scale.y * 0.5 if art != null else 0.0

## Where the box is handed over (C-482, GEN-006): the customer's figure on the screen, HANDOFF_PAD wider all round.
func _customer_rect() -> Rect2:
	if customer == null or not customer.is_inside_tree(): return Rect2()
	var xf := customer.get_global_transform_with_canvas()
	var r := Rect2(xf.origin, customer.size * xf.get_scale())
	return r.grow(HANDOFF_PAD)

# ---------------------------------------------------------------- 06 the hand-over
func _show_serve(submitting: bool) -> void:
	step = "serve"
	_set_step_dot()
	_clear_extras()
	if _dough != null: _dough.set_hint({})
	heat.visible = false
	hint.visible = false
	_trays.visible = false
	_show_station("counter")
	customer.show_look(int(order.get("look_seed", 0)))
	customer.stand()
	ticket.number = Art.number(order)
	if is_instance_valid(_box): _box.queue_free()
	_box = (load(STATIONS.handoff) as PackedScene).instantiate()
	_box.name = "Box"
	var socket := _station.get_node_or_null(^"ParcelSocket")
	(socket if socket != null else _station).add_child(_box)
	_box.position = BOX_REST
	_box.scale = Vector2.ONE * 0.75
	set_tools([])
	if submitting:
		_box.position = Vector2(0, -60)
		_box.scale = Vector2.ONE * 0.45
		_bubble_wait(true)
	else:
		_say(LINES.mine)
		_drag_arrow = Parts.DragArrow.new()
		_hud.add_child(_drag_arrow)
		_lay_drag_arrow()
	save_snapshot()

## Handed over (the box dragged to the customer, C-482): the box goes to them, the `…` while the server settles. Once
## per pizza: a box already handed over (the submission kept) or out to the server is not taken again.
func hand_over() -> void:
	if step != "serve" or busy or not pending.is_empty(): return
	_carry = ""
	Sfx.play("sfx_pizza_serve")   # C-692 Z16: the box in the customer's hands
	_buzz(20)
	if is_instance_valid(_drag_arrow): _drag_arrow.visible = false
	if is_instance_valid(_box):
		var tw := _box.create_tween()
		tw.tween_property(_box, "position", Vector2(0, -60), 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_box, "scale", Vector2.ONE * 0.45, 0.4)
	_bubble_wait(true)
	pending = Shop.submission(work, maxi(0, topped), bake, now_rel(), rules,
		{"cuts": cuts, "sliced": sliced, "boxed": boxed, "sealed": sealed})
	save_snapshot()
	_submit()

## The kept pizza to the server (C-435 §7.1–§7.4). Waits past the server's shortest time first, so it is never refused
## as too fast; the same pizza goes again on a retry (the order number keeps it from being paid twice).
func _submit() -> void:
	if busy or pending.is_empty() or order.is_empty(): return
	busy = true
	var need := Shop.min_serve_ms(rules, pending) + SERVE_MARGIN_MS
	while now_rel() < need:
		await get_tree().create_timer(minf(0.5, (need - now_rel()) / 1000.0 + 0.05)).timeout
		if not is_inside_tree(): return
	pending.t.served = maxi(int(pending.t.served), int(pending.t.topped))
	var id := int(order.id)
	var r := {}
	for attempt in 3:
		r = await send([{"type": "pizza_serve", "order_id": id, "pizza": pending}])
		if not is_inside_tree(): return
		var code := str(r.get("code", ""))
		if code == "VERSION_CONFLICT" and Shop.order_of(farm).get("id") == id: continue
		if code == "TOO_FAST":
			var wait := int(r.get("detail", {}).get("min_ms", 0)) - int(r.get("detail", {}).get("elapsed_ms", 0)) + SERVE_MARGIN_MS
			await get_tree().create_timer(clampf(wait / 1000.0, 0.2, 30.0)).timeout
			if not is_inside_tree(): return
			continue
		break
	busy = false
	_settle_reply(r, id)

## How a hand-over ended, from the save the reply carried: paid (the result), not heard (S08, the pizza kept), or
## refused for good (one line; the kept pizza is dropped: the order has gone or the server will not take it).
func _settle_reply(r: Dictionary, id: int) -> void:
	var ended := Shop.settled(farm, id)
	var text := ""
	match str(ended.get("result", "")):
		"served":
			pending = {}
			clear_snapshot()
			show_result(ended, str(order.get("name", "")))
			return
		"expired":
			text = LINES.gone
			Sfx.play("sfx_pizza_leave")   # C-692 Z19: they could not wait
		"dropped": text = LINES.settled
	if text == "" and lost(r):
		save_snapshot()
		_show_fail()
		return
	if text == "":
		match str(r.get("code", "")):
			"PIZZA_INPUT": text = LINES.refused
			"COINS_CAP": text = LINES.coins_full
			"NO_ORDER", "ORDER_MISMATCH": text = LINES.settled
			_:
				save_snapshot()
				_show_fail()
				return
	pending = {}
	clear_snapshot()
	_notice(text, int(ended.get("refund", 0)) if ended.get("result") == "expired" else 0)

## S08: the hand-over did not get through. The customer waits, the box on the counter, the `…` still.
func _show_fail() -> void:
	bubble.still = true
	bubble.waiting = true
	var card := Cards.FailCard.new(size.x - 24.0)
	card.retry_pressed.connect(retry_submit)
	card.later_pressed.connect(leave)
	_open_sheet(card, false)
	card.set_meta("on_back", leave)

## Retry: the save read first (a hand-over that did get through is shown, not sent again), then the same pizza.
func retry_submit() -> void:
	if busy: return
	var sheet := _modal
	if sheet != null and sheet.find_child("Retry", true, false) != null:
		(sheet.find_child("Retry", true, false) as UiCommandButton).phase = CommandLifecycle.State.SUBMITTING
	var id := int(order.get("id", 0))
	var r := await read_farm()
	if not is_inside_tree(): return
	if lost(r):
		if sheet != null and sheet.find_child("Retry", true, false) != null:
			(sheet.find_child("Retry", true, false) as UiCommandButton).phase = CommandLifecycle.State.IDLE
		_toast_line(LINES.offline)
		return
	close_modal()
	bubble.still = false
	_bubble_wait(true)
	if Shop.order_of(farm).get("id") == id:
		_submit()
	else:
		_settle_reply({"ok": false, "code": "NO_ORDER", "farm": farm}, id)

## A refusal for good (§7.4): one line and OK, then the counter as the save has it (an order still open is continued).
func _notice(text: String, refund: int) -> void:
	bubble.visible = false
	if refund > 0: energy_float(refund)
	var card := Cards.NoticeCard.new(size.x - 24.0, text)
	card.ok_pressed.connect(func():
		close_modal()
		_route(false))
	_open_sheet(card, false)

# ---------------------------------------------------------------- the result (S07)
## The server's settlement: the customer reacts and says what they think (SEN-C-480: by the tier and the part the server
## marked lowest), then (a tap on their words, or VERDICT_S) the result card (with the pizza's name `dish`) and the coins
## into their capsule; then the customer walks out and the shift goes on by itself.
func show_result(last: Dictionary, dish := "") -> void:
	step = "result"
	_set_step_dot()
	set_tools([])
	var tier := str(last.get("tier", "okay"))
	customer.react(tier)
	bubble.visible = false
	if is_instance_valid(_box): _box.visible = false
	ticket.visible = false
	verdict = last
	verdict_dish = dish
	_open_talk(Talk.verdict_lines(last, order), [])
	var said: Control = talk
	said.tapped.connect(show_result_card)
	# A line at a time (SEN-C-637), each for verdict_s unless a tap brings the next sooner; the result card after the last.
	var turn := _next_turn()
	while true:
		var shown: int = said.at
		await get_tree().create_timer(verdict_s).timeout
		if not await _unpaused(turn) or not is_instance_valid(said) or said != talk: return
		if said.at != shown: continue
		if not said.advance(): break
	show_result_card()

## The result card under the customer's words (once), then the shift goes on (`_advance`).
func show_result_card() -> void:
	if verdict.is_empty() or step != "result": return
	var last := verdict
	var dish := verdict_dish
	verdict = {}
	var coins := int(farm.get("coins", 0))
	_coins.text = str(coins - int(last.get("coins", 0)))
	_coins.visible = true
	_layout()
	if int(last.get("energy", 0)) > 0: energy_float(int(last.energy))
	var card := Cards.ResultCard.new(size.x - 24.0, last, dish, rules)
	card.set_meta("on_back", open_pause)
	_open_sheet(card, true)
	Sfx.play(str(RESULT_SOUNDS.get(str(last.get("tier", "okay")), "sfx_cook_plate")))   # C-692 Z17
	var roll := create_tween()
	roll.tween_interval(0.6)
	roll.tween_callback(func():
		UiMotion.roll(_coins.label(), float(coins - int(last.get("coins", 0))), float(coins), "%d", _coins))
	# C-692 Z18 (C-690#19): the tip's coins as the coins roll in, one a coin, at most three; Tip +0 is silent.
	for i in mini(maxi(0, int(last.get("tip", 0))), TIP_COINS_MAX): Sfx.later(self, "sfx_coin", 0.6 + i * TIP_COIN_GAP_S)
	_advance(result_hold_s, int(last.get("order_id", 0)))

func _close_result() -> void:
	if _result_up(): close_modal()

func _result_up() -> bool:
	return _modal != null and _modal.find_child("ResultCard", true, false) != null

## The shift's summary (SEN-Q-763 #4) over the empty counter: every customer's end, the coins and the tips; OK, then Open
## shop. Shown once: the shift is forgotten here.
func show_summary(sum: Dictionary, quiet := false) -> void:
	_show_counter_empty()
	forget_shift()
	step = "summary"
	set_tools([])
	if not quiet: Sfx.play("sfx_pizza_close")   # C-692 Z20: the day's done (not again on the way back from the book)
	var card := Cards.ShiftCard.new(size.x - 24.0, sum, rules, Shop.raw_rules(), farm)
	var done := func():
		close_modal()
		_show_counter_empty()
	card.ok_pressed.connect(done)
	card.book_pressed.connect(func(): open_book(func(): show_summary(sum, true)))
	card.set_meta("on_back", done)
	_open_sheet(card, true)

## The recipe book (SEN-C-753): from the counter's Recipes key or the shift's summary; outside a shift, so the placement
## shows (SEN-C-745 call 20). Close goes back where it came from (`back_to`).
func open_book(back_to := Callable()) -> void:
	if not step in ["counter", "summary"]: return
	var card := Cards.RecipeBook.new(size.x - 24.0, rules, Shop.raw_rules(), farm, true)
	var done := func():
		close_modal()
		if back_to.is_valid(): back_to.call()
	card.closed.connect(done)
	card.set_meta("on_back", done)
	_open_sheet(card, true)

# ---------------------------------------------------------------- pausing and leaving (C-435 §8)
func open_pause() -> void:
	if paused or step == "loading" or _modal != null and _modal.name == "SheetLayer" and not _result_up(): return
	close_modal()
	_let_go_of_bench()
	_carry_back()
	paused = true
	# The fire does not stop for the pause (the server's clock runs on): a baking pizza comes out now (in under the
	# oven's shortest time, back on the peel unbaked, V-1768).
	if step == "bake" and in_oven(): pull_out()
	var panel := UiModalPanel.new(LINES.paused, Art.art("peel_button"))
	panel.name = "PauseLayer"
	var keys: Array = []
	var resume := UiCommandButton.new(LINES.resume, UiCommandButton.Kind.PRIMARY)
	resume.name = "Resume"
	resume.activated.connect(resume_play)
	keys.append(resume)
	if step in MAKING and pending.is_empty():
		var again := UiCommandButton.new(LINES.restart, UiCommandButton.Kind.SECONDARY)
		again.name = "StartOver"
		again.activated.connect(ask_restart)
		keys.append(again)
	var leave_key := UiCommandButton.new(LINES.leave, UiCommandButton.Kind.SECONDARY)
	leave_key.name = "Leave"
	leave_key.activated.connect(ask_leave.bind(true))
	keys.append(leave_key)
	for k in keys: panel.body.add_child(k)
	if not order.is_empty() and pending.is_empty() and not step in ["result", "next"]:
		var let := LinkButton.new()
		let.name = "LetGo"
		let.text = LINES.let_go
		let.underline = LinkButton.UNDERLINE_MODE_ALWAYS
		let.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT_MUTED)
		let.add_theme_font_override(&"font", UiKit.font(&"bold"))
		let.add_theme_font_size_override(&"font_size", 14)
		let.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		let.pressed.connect(ask_let_go.bind(true))
		panel.body.add_child(let)
	panel.close_requested.connect(resume_play)
	panel.set_meta("on_back", resume_play)
	layer.add_child(panel)
	_modal = panel
	panel.open()

## A press on the bench cut short (the pause layer over it): a stroke ends where it got to, a piece taken up goes back,
## the dough stays as rolled.
func _let_go_of_bench() -> void:
	if not step in ["top", "dress"] or _press == Vector2.INF and not _tray_stroke and _ghost == null: return
	if _drawing and work != null:
		work.end_line()
		_changed()
	_drawing = false
	_scatter_at = Vector2.INF
	if _lifted >= 0 and _dough != null:
		_dough.get_node("Pieces").lifted = -1
		_dough.get_node("Pieces").queue_redraw()
	if (_stroke or _tray_stroke) and work != null:
		work.end_stroke()
		_changed()
	_stroke = false
	_tray_stroke = false
	_lifted = -1
	_under = -1
	_rolling = false
	_press = Vector2.INF
	_ghost_end()
	if step in ["top", "dress"]: save_snapshot()

func resume_play() -> void:
	if not paused: return
	paused = false
	close_modal()

## Start over (C-435 §8.1): this order's pizza from a bare dough on the bench, no Energy.
func ask_restart() -> void:
	_ask(LINES.restart_ask, "", LINES.restart, LINES.cancel, func(yes: bool):
		paused = false
		if not yes:
			# Cancel goes back to the pause layer it was asked from (not a page left paused with nothing on it).
			open_pause()
			return
		Sfx.play(&"sfx_pizza_trash")   # C-692 Z7: the pizza thrown away (SEN-C-694 took the bin; Start over is what bins it)
		work = Shop.Work.new(rules.sauces.size())
		topped = -1
		bake = {}
		_leave_oven()
		_fresh_finish()
		_show_top(), false)

## Let customer go (C-435 §8.1; SEN-Q-763: no Energy back, the customer counts in the shift): asked first (PM's copy on
## C-439#15: no line about the Energy), then `pizza_drop`; the customer walks out and the shift goes on (the next
## customer, or the summary after the last; Open shop for an order from before the shifts). Cancel goes back to where it
## was asked (the pause layer, the continue card, or the customer's words at the counter).
func ask_let_go(from_pause := true, at_counter := false) -> void:
	_ask(LINES.let_go_ask, "", LINES.let_go_yes, LINES.cancel, func(yes: bool):
		if yes: _let_go()
		elif at_counter: pass
		elif from_pause:
			paused = false
			open_pause()
		else: _route(false))

func _let_go() -> void:
	if busy or order.is_empty(): return
	busy = true
	# The customer's words go at once (V-1741: not lit up again while the request is out).
	if is_instance_valid(talk): talk.visible = false
	var id := int(order.id)
	var r := await send([{"type": "pizza_drop", "order_id": id}])
	if not is_inside_tree(): return
	busy = false
	var ended := Shop.settled(farm, id)
	if ended.is_empty() and not r.get("ok", false):
		_place_talk()
		_toast_line(LINES.offline if lost(r) else LINES.failed)
		paused = false
		open_pause()
		return
	paused = false
	clear_snapshot()
	# Out from the bench to the counter, the customer there, then out of the door.
	bake = {}
	_leave_oven()
	_bare_counter()
	step = "next"
	_set_step_dot()
	customer.show_look(int(order.get("look_seed", 0)))
	customer.stand()
	_advance(0.0, id)

## Leave shop (the pause layer's, or Back on a kept order's card; SEN-Q-763): with a shift open, asked first (the Energy
## is not given back), then the shop closed; Cancel goes back where it was asked. With none open (nothing paid for), it
## just leaves: an order from before the shifts stays for the next visit.
func ask_leave(from_pause := true) -> void:
	if Shop.shift_of(farm).is_empty():
		leave()
		return
	_ask(LINES.close_ask, LINES.close_detail, LINES.close_yes, LINES.cancel, func(yes: bool):
		paused = false
		if yes: close_shop()
		elif from_pause: open_pause()
		else: _route(false))

## Closing the shop (`pizza_close`): this customer and the rest of the shift are gone, the Energy stays spent, those
## served stay paid; then the page goes. A shift already closed (another device, the order run out) just leaves. Not
## heard: nothing closed, back on the pause layer.
func close_shop() -> void:
	if busy: return
	busy = true
	var r := {}
	for attempt in 2:
		var sh := Shop.shift_of(farm)
		if sh.is_empty(): break
		r = await send([{"type": "pizza_close", "shift_id": int(sh.id)}])
		if not is_inside_tree(): return
		if str(r.get("code", "")) != "VERSION_CONFLICT": break
	busy = false
	if not Shop.shift_of(farm).is_empty() and not r.get("ok", false):
		_toast_line(LINES.offline if lost(r) else LINES.failed)
		if step == "counter" and not order.is_empty(): _route(false)
		else: open_pause()
		return
	_next_turn()
	clear_snapshot()
	forget_shift()
	pending = {}
	leave()

## Leave the page (Later, an empty counter, Back on a kept order's card): the order and this pizza stay (on the server
## and in the snapshot) for the next visit.
func leave() -> void:
	save_snapshot()
	close_modal()
	left.emit()
	var router := get_node_or_null(^"/root/AppRouter")
	if router != null and router.has_method("pop_instance") and router.has_method("top_instance") and router.top_instance() == self:
		router.pop_instance()
	elif get_parent() != null:
		queue_free()

## An order kept on the server (and maybe a pizza on the device): S09b over the counter, Continue or Let customer go.
func _show_resume(snap: Dictionary) -> void:
	_drop_talk()
	_clear_extras()
	bubble.visible = false
	step = "counter"
	_show_station("counter")
	customer.show_look(int(order.get("look_seed", 0)))
	customer.stand()
	ticket.number = Art.number(order)
	ticket.visible = true
	_coins.visible = false
	set_tools([])
	_set_step_dot()
	steps_view.current = -1
	var at := maxi(0, step_list().find(str(snap.get("step", "order"))))
	var card := Cards.ResumeCard.new(order, at, step_list().size(), size.x - 24.0)
	card.continue_pressed.connect(func():
		close_modal()
		_continue(snap))
	card.let_go_pressed.connect(func():
		close_modal()
		ask_let_go(false))
	var veil := _scrim(Color(UiTokens.COLOR_SCRIM, 0.5))
	veil.add_child(card)
	card.position = Vector2(12, steps_view.position.y + 24)
	_open_modal(veil)
	veil.set_meta("on_back", ask_leave.bind(false))

## The order ran out while away (the server let the customer go; a refund only for an order from before SEN-C-478):
## Customer left, OK.
func _show_gone(gone_order: Dictionary, refund: int) -> void:
	Sfx.play("sfx_pizza_leave")   # C-692 Z19
	if refund > 0: energy_float(refund)
	var card := Cards.ResumeCard.new(gone_order, 0, step_list().size(), size.x - 24.0, true)
	card.ok_pressed.connect(func():
		close_modal()
		var sum := summary_due(int(gone_order.get("id", 0)))
		if not sum.is_empty(): show_summary(sum)
		else: _show_counter_empty())
	var veil := _scrim(Color(UiTokens.COLOR_SCRIM, 0.5))
	veil.add_child(card)
	card.position = Vector2(12, steps_view.position.y + 24)
	_open_modal(veil)

## Continue: back where it was left (the pizza as it was); with no pizza kept, from the order card (no Energy again).
## A pizza kept at the counter unboxed (left before this shift had a box) goes back to be cut and boxed.
func _continue(snap: Dictionary) -> void:
	if snap.is_empty() or not str(snap.get("step", "")) in MAKING:
		_show_order()
		return
	_restore(snap)
	var at := str(snap.step)
	if at == "serve" and Shop.boxing(rules) and not sealed: at = "cut" if Shop.slicing(rules) else "box"
	if not at in step_list(): at = "bake"
	match at:
		"top": _show_top()
		"bake": _show_bake()
		"dress": _show_dress() if baked() else _show_bake()
		"cut": _show_cut()
		"box": _show_box()
		"serve": _show_serve(false)

# ---------------------------------------------------------------- modal layers
func _scrim(color: Color) -> Control:
	var veil := ColorRect.new()
	veil.name = "Scrim"
	veil.color = color
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	return veil

func _open_modal(c: Control) -> void:
	close_modal()
	layer.add_child(c)
	_modal = c
	if c is ColorRect:
		(c as ColorRect).gui_input.connect(func(e: InputEvent):
			if ((e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch) and not e.pressed \
					and e.device != InputEvent.DEVICE_ID_EMULATION and c.get_child_count() > 0 and c.get_child(0) is Cards.Receipt:
				close_modal())

## A sheet on the safe bottom (S07, S08, refusals), from below (M-04); `scrim` dims the scene a little (S07's 0.40).
func _open_sheet(card: Control, scrim: bool) -> void:
	var holder := Control.new()
	holder.name = "SheetLayer"
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if scrim:
		var veil := _scrim(Color(UiTokens.COLOR_SCRIM, 0.4))
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(veil)
	# Unseen until it is laid out and rises from the foot (V-1741: not a frame drawn at the top over the customer).
	card.modulate.a = 0.0
	holder.add_child(card)
	_open_modal(holder)
	if card.has_meta("on_back"): holder.set_meta("on_back", card.get_meta("on_back"))
	card.set_meta("holder", holder)
	await get_tree().process_frame
	if not is_instance_valid(card): return
	var h := card.get_combined_minimum_size().y
	card.size = Vector2(size.x - 24.0, h)
	var rest := Vector2(12, size.y - _safe(false) - 12 - h)
	holder.set_meta("sheet_top", rest.y)
	if bubble.visible: _place_bubble()
	_place_talk()
	card.position = rest + Vector2(0, 80)
	card.modulate.a = 0.0
	var tw := card.create_tween()
	tw.tween_property(card, "position", rest, UiTokens.MOTION_DURATION_MODERATE_MS / 1000.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "modulate:a", 1.0, 0.12)
	if card.has_meta("on_back"): holder.set_meta("on_back", card.get_meta("on_back"))

func close_modal() -> void:
	if _modal == null: return
	var m := _modal
	_modal = null
	if m is UiModalPanel: (m as UiModalPanel).close()
	else: m.queue_free()
	# A sheet that held the line down lets it back to the customer's head (SEN-C-447).
	if bubble.visible: _place_bubble()
	_place_talk()

## A yes / no question over the modal scrim (Start over, Let customer go, Leave shop).
func _ask(question: String, detail: String, yes: String, no: String, done: Callable, danger := true) -> void:
	close_modal()
	var veil := _scrim(UiTokens.COLOR_SCRIM_MODAL)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(center)
	var card := Cards.AskCard.new(question, detail, yes, no, danger)
	center.add_child(card)
	card.answered.connect(func(y: bool):
		close_modal()
		done.call(y))
	veil.set_meta("on_back", func():
		close_modal()
		done.call(false))
	_open_modal(veil)
	UiMotion.panel_in(card, veil)

## The Energy card (LOCK-09, as SEN-C-148 opens it on the farm) for a call short of Energy: facts and `Free to do now`.
## SEN-C-629: the fourth tile is Jasmine's Coffee (ParcelCoffee.energy_tile), as on the farm; here a tile only closes it.
func open_energy_card(need: int) -> void:
	var fr := ParcelFarm.rules()
	var view := {"energy": energy_now(), "bag": {"slots": []}, "coins": int(farm.get("coins", 0))}
	view.energy.regen_ms = int(fr.get("energy", {}).get("regen_ms", 240000))
	var facts := P0Logic.energy_card(view, need, LINES.open, false)
	for t: Dictionary in facts.tiles: t.icon = P0Logic.icon(str(t.icon))
	Coffee.with_coffee_tile(facts, fr, farm, now(), ParcelItems.icon_of(Coffee.item(fr)))
	var card := UiEnergyCard.card(facts)
	card.name = "EnergyCard"
	card.free_pressed.connect(close_modal)
	card.tile_pressed.connect(func(_go: String): close_modal())
	var veil := _scrim(UiTokens.COLOR_SCRIM_MODAL)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	veil.add_child(center)
	veil.gui_input.connect(func(e: InputEvent):
		if ((e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch) and e.pressed \
				and e.device != InputEvent.DEVICE_ID_EMULATION: close_modal())
	_open_modal(veil)
	UiMotion.panel_in(card, veil)

## C-692: the flare's 2 s faded out (SEN-C-690 §1.3) when the pizza leaves the oven, the shift pauses or the page goes.
func _quiet_flare() -> void:
	if not _flare_heard: return
	_flare_heard = false
	Sfx.fade_out(FLARE_SOUND)

func _exit_tree() -> void:
	_quiet_flare()   # C-692: Sfx's voices outlive the page
	# The dough and the customer wait outside the tree between stations; they go with the page.
	if is_instance_valid(_dough) and _dough.get_parent() == null: _dough.free()
	if is_instance_valid(customer) and customer.get_parent() == null: customer.free()
	Art.release()   # SEN-C-781: the placeholder pictures are not kept past the page

# ---------------------------------------------------------------- the router's protocol
func suspend() -> void:
	set_process(false)
	if oven_loop != null: oven_loop.set_level(0.0)   # C-692: no oven heard under another page (_process sets it again on resume)
	_quiet_flare()
	hide()
	($Front as CanvasLayer).visible = false

func resume() -> void:
	set_process(true)
	show()
	($Front as CanvasLayer).visible = true

## The bench and the counter under the HUD: strokes and pieces on the dough, cuts across the pizza, a swipe up on the
## peel (into the oven), a circle round the pizza in the oven (turn it), a swipe down the peel (out of the oven), the
## pizza dragged into the box and the box to the customer (C-482). Everything else (the trays, the objects, the ticket)
## takes its own presses above it.
class Pad extends Control:
	var page: Control
	var _down := Vector2.INF
	var _t := 0
	func _ready() -> void: mouse_filter = Control.MOUSE_FILTER_STOP
	func _gui_input(e: InputEvent) -> void:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return   # SEN-C-673: a finger comes twice (its emulated mouse too)
		var at: Vector2 = get_global_transform_with_canvas() * (e.position if "position" in e else Vector2.ZERO)
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch:
			if e.pressed:
				_down = at
				_t = Time.get_ticks_msec()
				page.bench_press(at)
			else:
				var swipe: float = _down.y - at.y
				var fast: float = swipe / maxf(0.001, (Time.get_ticks_msec() - _t) / 1000.0)
				if _down != Vector2.INF and absf(swipe) > SWIPE and absf(fast) > 300.0 and absf(at.x - _down.x) < absf(swipe):
					if swipe > 0.0 and page.step == "bake": page.push_in()
					elif swipe < 0.0 and page.step == "bake": page._oven_swipe_down(_down)
				page.bench_release(at)
				_down = Vector2.INF
			accept_event()
		elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and _down != Vector2.INF:
			page.bench_drag(at)
			accept_event()

## What the finger carries over the bench: the texture with a soft shadow under it (it is up off the bench); a ball of
## dough drawn as the bowl draws it.
class Ghost extends Control:
	var texture: Texture2D
	var ball := false
	func _draw() -> void:
		var c := size * 0.5
		if ball:
			Parts.DoughBowl.draw_ball(self, c, size.x * 0.5)
			return
		draw_set_transform(c + Vector2(4, size.y * 0.42), 0.0, Vector2(1.0, 0.35))
		draw_circle(Vector2.ZERO, size.x * 0.36, Color(0, 0, 0, 0.22))
		draw_set_transform(Vector2.ZERO)
		if texture != null: draw_texture_rect(texture, Rect2(Vector2.ZERO, size), false)
