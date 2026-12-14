extends SceneTree
## SEN-C-819: the pizza's look after the oven (scenes/dynamic_farm/pizza_dough.gd), headless. A pizza baked too long or
## burnt has its sauce and what was on it in the oven (a topping, a bacon strip) shaded; what went on after the oven (a
## leaf, the burrata, the balsamic's zigzag) is on its own layer, over the scorch, never shaded. A pizza baked right
## shows every piece once and nothing shaded, as before.
const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Work = preload("res://modules/dynamic_farm/pizza_work.gd")
## Loaded once the autoloads are up (the dough's art reads them).
const DOUGH := "res://scenes/dynamic_farm/pizza_dough.gd"
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _ids(list: Array) -> Array:
	return list.map(func(p): return str(p.id))

## A piece's colour as drawn: its layer's modulate down from the dough (the pieces are drawn white or the stroke's own).
func _tint(layer: CanvasItem) -> Color:
	var c := Color.WHITE
	var n: Node = layer
	while n is CanvasItem:
		c *= (n as CanvasItem).modulate
		n = n.get_parent()
	return c

func _run() -> void:
	var rules := Shop.rules()
	var dough: Node2D = load(DOUGH).new(rules.sauces.size())
	dough.radius = 130.0
	dough.after_ids = rules.after
	root.add_child(dough)
	var work := Work.new(rules.sauces.size())
	work.dough = Work.FLAT
	work.begin_stroke("sauce", 1)
	for x in [-0.6, 0.0, 0.6]: work.add_point(x, 0.0)
	work.end_stroke()
	work.place("pepperoni", 0.3, 0.3, 10.0)
	work.place("herbs", -0.3, 0.3, 0.0, "season")
	work.begin_line("bacon", -0.6, -0.4)
	work.add_line_point(0.6, -0.4)
	work.end_line()
	# Out of the oven: a leaf, the burrata in the middle and a balsamic zigzag.
	work.place("basil", 0.4, -0.2, 0.0, "after")
	work.place("burrata", 0.0, 0.0, 0.0, "after")
	work.begin_line("balsamic", -0.5, 0.5)
	work.add_line_point(0.5, -0.5)
	work.end_line()
	dough.show_work(work)
	dough.set_sectors([150.0, 150.0, 150.0, 150.0, 150.0, 150.0, 150.0, 150.0])
	var oven: CanvasItem = dough.get_node("Pieces")
	var after: CanvasItem = dough.get_node("AfterPieces")
	_check(_ids(oven.shown()) == ["pepperoni", "herbs", "bacon"] and _ids(after.shown()) == ["basil", "burrata", "balsamic"],
		"what was on the pizza in the oven on one layer, what went on after it on another (the balsamic by its id)")
	_check(after.get_index() > dough.get_node("Scorch").get_index() and oven.get_index() < dough.get_node("Scorch").get_index()
		and after.get_index() < dough.get_node("Cuts").get_index(),
		"the oven's pieces under the scorch, what went on after over it and under the cuts")
	var sauce: CanvasItem = dough.get_node("Sauce1")
	for look in ["over", "burnt"]:
		dough.bake_look(look)
		var shade := Color(0.86, 0.8, 0.74) if look == "over" else Color(0.62, 0.55, 0.5)
		_check(_tint(oven) == shade and _tint(sauce) == shade and dough.get_node("Dough").texture == dough.piece(
			"dough_burnt" if look == "burnt" else "dough_baked"),
			"%s: the dough, the sauce and the toppings in the oven darker (%s)" % [look, _tint(oven)])
		_check(_tint(after) == Color.WHITE, "%s: what went on after the oven its own colours (%s)" % [look, _tint(after)])
	for look in ["raw", "right", "baked"]:
		dough.bake_look(look)
		_check(_tint(oven) == Color.WHITE and _tint(after) == Color.WHITE and _tint(sauce) == Color.WHITE,
			"%s: nothing shaded" % look)
	var all: Array = _ids(oven.shown()) + _ids(after.shown())
	_check(all == _ids(work.pieces), "baked right every piece drawn once, in the order put down (%s)" % [all])
	dough.lifted = work.pieces[4].i
	_check(_ids(after.shown()) == ["basil", "balsamic"] and _ids(oven.shown()).size() == 3,
		"the burrata picked up after the oven: drawn under the finger, not on the pizza")
	dough.lifted = -1
	_check(_ids(after.shown()).size() == 3, "put back down: on the pizza again")
	dough.queue_free()
	print("PIZZA_DOUGH checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
