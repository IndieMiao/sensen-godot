extends SceneTree
## SEN-C-480: what the pizza customer says (modules/dynamic_farm/pizza_talk.gd), headless, on the rules file's pizza
## section. Checked: every part of an order is in the customer's words and nothing that is not (the sauce, the cheese or
## its absence, each topping with its amount, the seasonings, both halves without a side, the slices, an old order's
## bakes); a vague order in a roundabout way with the same parts; What? said plainly with the sauce first, then the
## cheese, then the toppings and halves (T-03), for every order; the change of mind telling its half apart by what is on
## it; the same order always in the same words; the verdict by tier and the lowest part; the ticket's words. With
## SAMPLES=1 it prints a line set for a spread of orders (the samples for PM and the owner).
const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Talk = preload("res://modules/dynamic_farm/pizza_talk.gd")

var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

static func half(sauce: Variant, cheese: bool, toppings := {}, season := []) -> Dictionary:
	return {"sauce": sauce, "cheese": cheese, "toppings": toppings, "season": season}

static func order(id: int, l: Dictionary, r = null, slices := 6, extra := {}) -> Dictionary:
	var o := {"id": id, "look_seed": 1000 + id * 37, "personality": "regular", "critic": false, "vague": false, "asked": false,
		"split": r != null, "halves": {"L": l, "R": r if r != null else l.duplicate(true)}, "slices": slices, "special": "corn",
		"difficulty": 3}
	o.merge(extra, true)
	return o

## Orders to sample: [label, order].
static func samples() -> Array:
	var tomato := half("tomato", true)
	return [
		["margherita (the first teaching order)", order(1, tomato, null, 6, {"personality": "easygoing"})],
		["pepperoni", order(2, half("tomato", true, {"pepperoni": "normal"}))],
		["cream, a few mushrooms, lots of corn, chili, 8 slices (picky)", order(3, half("cream", true, {"mushroom": "few", "corn": "lots"},
			["chili"]), null, 8, {"personality": "picky"})],
		["half and half, the same base (generous)", order(4, half("tomato", true, {"pepperoni": "normal"}),
			half("tomato", true, {"mushroom": "few"}), 6, {"personality": "generous"})],
		["half and half, the bases differ", order(5, half("tomato", true, {"pepperoni": "normal"}), half("tomato", false), 6)],
		["no sauce, no cheese, lots of olives, 4 slices (in a hurry)", order(6, half(null, false, {"olive": "lots"}), null, 4,
			{"personality": "hurry"})],
		["vague: a few onions and herbs, 4 slices", order(7, half("tomato", true, {"onion": "few"}, ["herbs"]), null, 4, {"vague": true})],
		["vague half and half", order(8, half("cream", true, {"pineapple": "normal"}), half("tomato", false, {"corn": "lots"}), 8,
			{"vague": true})],
		["change of mind on a whole pizza", order(9, half("tomato", true, {"pepperoni": "normal"}), null, 6,
			{"twist": {"after": "sauce", "half": "L", "topping": "mushroom", "amount": "few"}})],
		["change of mind on a half and half", order(10, half("tomato", true, {"pepperoni": "normal"}), half("tomato", true, {"corn": "normal"}),
			6, {"twist": {"after": "sauce", "half": "R", "topping": "onion", "amount": "few"}})],
		["a food critic", order(11, half("tomato", true, {"tomato_slice": "normal", "pepper": "normal"}), null, 8,
			{"critic": true, "personality": "regular"})],
		["an order from before (two bakes)", order(12, half("tomato", true, {"pepperoni": "normal"}), half("tomato", false), 6, {"bake": 2})],
	]

func _run() -> void:
	var r := Shop.rules()
	var all := samples()
	if OS.get_environment("SAMPLES") == "1": _print_samples(r, all)
	# A: plain orders say every part.
	var pep: Dictionary = all[1][1]
	var line := Talk.order_line(r, pep)
	_check(line.contains("tomato sauce and cheese") and line.contains("pepperoni") and _says_slices(line, 6),
		"pepperoni: tomato sauce and cheese, pepperoni, six slices said")
	var cream: Dictionary = all[2][1]
	line = Talk.order_line(r, cream)
	_check(line.contains("cream sauce and cheese") and line.contains("a few mushrooms") and line.contains("lots of corn")
		and line.contains("a little chili") and _says_slices(line, 8), "cream, a few mushrooms, lots of corn, a little chili, eight slices said")
	var bare: Dictionary = all[5][1]
	line = Talk.order_line(r, bare)
	_check(line.contains("no sauce and no cheese") and line.contains("lots of olives") and _says_slices(line, 4), "no sauce, no cheese, lots of olives, four")
	var marg: Dictionary = all[0][1]
	line = Talk.order_line(r, marg)
	_check(line.contains("tomato sauce and cheese") and line.contains("nothing") and not line.contains("pepperoni"), "a margherita: the base, nothing on top")
	# B: half and half: both halves, never a side.
	for k in [3, 4, 7, 9]:
		var o: Dictionary = all[k][1]
		var said := Talk.order_line(r, o) + " " + Talk.repeat_line(r, o) + " " + Talk.twist_line(r, o)
		_check(not said.to_lower().contains("left") and not said.to_lower().contains("right"), "%s: no side named" % all[k][0])
	line = Talk.order_line(r, all[3][1])
	_check(line.contains("Tomato sauce and cheese all over") and line.contains("pepperoni") and line.contains("a few mushrooms"),
		"half and half on one base: the base once, each half's toppings")
	line = Talk.order_line(r, all[4][1])
	_check(line.contains("half with tomato sauce, cheese and pepperoni") and line.contains("tomato sauce and no cheese"), "the bases differ: each half its own")
	# C: vague orders: roundabout, the same parts.
	var vague: Dictionary = all[6][1]
	line = Talk.order_line(r, vague)
	_check(line.contains("the red base") and line.contains("melty on top") and line.contains("just a touch of the stuff that makes you cry")
		and line.contains("a little garden green") and line.contains("four of us") and not line.contains("onion"),
		"vague: the red base, melty, a touch of onions said around, herbs, four of us; the word onion not said")
	line = Talk.order_line(r, all[7][1])
	_check(line.contains("Half of it: the white base, melty on top, with a taste of the tropics.")
		and line.contains("The other half: the red base, nothing melty, with heaps of sweet little kernels.")
		and line.contains("Eight hungry"), "vague half and half: both halves around, eight")
	# D: What?: sauce, cheese, toppings and halves, slices; every sample.
	for s: Array in all:
		var again := Talk.repeat_line(r, s[1])
		var sauce_at := _first(again, ["tomato sauce", "cream sauce", "no sauce"])
		var cheese_at := _first(again, ["no cheese", "cheese"])
		_check(again.begins_with("Again: ") and sauce_at >= 0 and cheese_at > sauce_at, "%s: What? says the sauce, then the cheese" % s[0])
	_check(Talk.repeat_line(r, cream) == "Again: Cream sauce, cheese, a few mushrooms, lots of corn and a little chili. 8 slices.",
		"What? for one pizza: Cream sauce, cheese, toppings, slices")
	_check(Talk.repeat_line(r, all[3][1]) == "Again: Tomato sauce and cheese. Half with pepperoni, half with a few mushrooms. 6 slices.",
		"What? for half and half on one base")
	_check(Talk.repeat_line(r, all[4][1]) == "Again: Half: tomato sauce, cheese and pepperoni. Other half: tomato sauce and no cheese. 6 slices.",
		"What? for halves on different bases: each half sauce first")
	_check(Talk.repeat_line(r, vague) == "Again: Tomato sauce, cheese, a few onions and a few herbs. 4 slices.", "What? for a vague order: plainly")
	_check(Talk.repeat_line(r, all[11][1]).contains("Bake it twice."), "an order from before says its bakes")
	_check(not Talk.order_line(r, pep).contains("Bake") and not Talk.repeat_line(r, pep).contains("Bake"), "a new order says no bakes")
	# E: the change of mind.
	_check(Talk.order_line(r, all[8][1]).find("mushroom") < 0 and Talk.twist_line(r, all[8][1]) == "Oh! Actually, could you add a few mushrooms on one half?",
		"a change of mind is not in the first words; on a whole pizza: one half")
	_check(Talk.twist_line(r, all[9][1]) == "Oh! Actually, add a few onions on the half with corn.", "on a half and half: the half told by its corn")
	var by_sauce := order(20, half("tomato", true), half("cream", true), 6, {"twist": {"after": "sauce", "half": "R", "topping": "corn", "amount": "few"}})
	_check(Talk.half_tag(r, by_sauce, "R") == "the half with cream sauce" and Talk.half_tag(r, by_sauce, "L") == "the half with tomato sauce",
		"halves told apart by their sauce")
	# V-1735: a half with less on it, or the same toppings in other amounts, is still told apart (SEN-C-480#31's words).
	var fewer := order(21, half("cream", true, {"onion": "normal"}, ["chili"]), half("cream", true, {}, ["chili"]), 6,
		{"twist": {"after": "sauce", "half": "R", "topping": "pepper", "amount": "few"}})
	_check(Talk.twist_line(r, fewer) == "Oh! Actually, add a few peppers on the half without onions.", "the half without onions")
	var plain := order(22, half("tomato", true, {"pepperoni": "normal"}), half("tomato", true), 6,
		{"twist": {"after": "sauce", "half": "R", "topping": "corn", "amount": "few"}})
	_check(Talk.twist_line(r, plain) == "Oh! Actually, add a little corn on the plain half.", "the plain half")
	var amounts := order(23, half("tomato", true, {"pepper": "normal", "mushroom": "normal"}), half("tomato", true, {"pepper": "normal", "mushroom": "lots"}))
	_check(Talk.half_tag(r, amounts, "L") == "the half without lots of mushrooms" and Talk.half_tag(r, amounts, "R") == "the half with lots of mushrooms",
		"only the amount differs: with lots of / without lots of")
	var few := order(24, half("tomato", true, {"mushroom": "few"}), half("tomato", true, {"mushroom": "normal"}))
	_check(Talk.half_tag(r, few, "L") == "the half with a few mushrooms" and Talk.half_tag(r, few, "R") == "the half with more mushrooms",
		"a few against the usual amount: with a few / with more")
	# Every pair of different halves the generator can make from these is told apart, both ways, differently.
	var halves: Array = []
	for tops in [{}, {"pepperoni": "normal"}, {"mushroom": "few"}, {"mushroom": "normal"}, {"mushroom": "lots"}, {"pepperoni": "normal", "mushroom": "lots"}]:
		for season in [[], ["chili"]]:
			for cheese in [true, false]: halves.append(half("tomato", cheese, tops, season))
	var told := true
	for a_half: Dictionary in halves:
		for b_half: Dictionary in halves:
			if a_half == b_half: continue
			var o := order(25, a_half, b_half)
			var tl := Talk.half_tag(r, o, "L")
			var tr := Talk.half_tag(r, o, "R")
			if tl == "" or tr == "" or tl == tr:
				told = false
				push_error("not told apart: %s / %s -> '%s' / '%s'" % [a_half, b_half, tl, tr])
	_check(told, "every pair of different halves (%d) told apart both ways" % (halves.size() * (halves.size() - 1)))
	# V-1741: an amount never runs on over the toppings after it: the usual amounts first, then a few / lots of, then the
	# seasonings (the server's orders from the device's run).
	var lots := order(26, half("cream", true, {"pepperoni": "lots", "pepper": "normal", "onion": "normal"}), null, 8)
	_check(Talk.repeat_line(r, lots) == "Again: Cream sauce, cheese, peppers, onions and lots of pepperoni. 8 slices."
		and Talk.order_line(r, lots).contains("peppers, onions and lots of pepperoni"), "lots of pepperoni said after the peppers and onions")
	var mixed := order(27, half("tomato", true, {"pepperoni": "few", "pineapple": "lots", "tomato_slice": "normal"}, ["herbs"]))
	_check(Talk.repeat_line(r, mixed) == "Again: Tomato sauce, cheese, tomato slices, a little pepperoni, lots of pineapple and a few herbs. 6 slices.",
		"the usual amount first, then each amount said with its own topping, the seasonings last")
	var riddle := order(28, half("tomato", true, {"mushroom": "lots", "olive": "normal"}), null, 6, {"vague": true})
	_check(Talk.order_line(r, riddle).contains("salty little rings and heaps of something from the forest floor"),
		"a vague order the same way round")
	# Every mix of amounts: no topping without an amount is said after one with an amount.
	var ordered := true
	for a in ["few", "normal", "lots"]:
		for b in ["few", "normal", "lots"]:
			for c in ["few", "normal", "lots"]:
				var o := order(29, half("tomato", true, {"pepperoni": a, "mushroom": b, "corn": c}))
				var said: Array = Talk._tops(r, o, Talk._half(o, "L"))
				var seen_amount := false
				for w: String in said:
					var counted := w.begins_with("a few ") or w.begins_with("a little ") or w.begins_with("lots of ")
					if seen_amount and not counted: ordered = false
					seen_amount = seen_amount or counted
	_check(ordered, "for every mix of amounts the plain ones come first")
	# V-1735: no cutting board in the rules, no slices said.
	var uncut := r.duplicate(true)
	uncut.steps = ["toppings", "sauce", "cheese", "bake"]
	_check(not Talk.order_line(uncut, pep).to_lower().contains("six") and not Talk.repeat_line(uncut, pep).contains("slices")
		and not Talk.order_line(uncut, vague).contains("slice"), "without slicing in the rules the slices go unsaid")
	_check(Talk.twist_line(r, pep) == "", "no change of mind, no line")
	# F: the same order, the same words; another order, maybe others.
	_check(Talk.order_line(r, pep) == Talk.order_line(r, pep.duplicate(true)) and Talk.name_of(pep) == Talk.name_of(pep.duplicate(true)),
		"the same order reads the same, the same name")
	var openers := {}
	for i in 30: openers[Talk.opener(order(100 + i, half("tomato", true), null, 6, {"personality": "easygoing"}))] = true
	_check(openers.size() == Talk.OPENERS.easygoing.size(), "customers of one personality use all its openers")
	_check(Talk.opener(all[10][1]) == Talk.OPENERS.critic[0], "a critic says so")
	# G: the verdict.
	var parts := {"toppings": 1.0, "sauce": 1.0, "cheese": 0.9, "bake": 1.0, "slices": 0.6, "box": 1.0}
	_check(Talk.worst_part(parts) == "slices" and Talk.worst_part({"toppings": 1.0}) == "", "the lowest part, none when all are full")
	_check(Talk.verdict_line({"tier": "great", "parts": parts}, pep) == "Really good! The slices are a little off, though.", "Great: the slices a little off")
	_check(Talk.verdict_line({"tier": "great", "parts": {"cheese": 0.0, "bake": 0.4}}, pep) == "Good, but the cheese isn't how I asked.",
		"Great with a part wrong (below half marks): Good, but … (SEN-Q-790)")
	_check(Talk.verdict_line({"tier": "great", "parts": {"sauce": 0.2}}, pep) == "Good, but that's not the sauce I asked for.",
		"Good, but … with the sentence's first letter lower case")
	_check(Talk.verdict_line({"tier": "okay", "parts": {"toppings": 0.3, "sauce": 0.3}}, pep) == "Hmm, it'll do. The toppings aren't what I asked for.",
		"Okay: the earlier of two equally low parts")
	_check(Talk.verdict_line({"tier": "bad", "parts": {"sauce": 0.0}}, pep) == "That's not what I ordered. That's not the sauce I asked for.", "Not quite: the sauce")
	_check(Talk.LINES.perfect.has(Talk.verdict_line({"tier": "perfect", "parts": parts}, pep)), "Perfect: a happy line")
	_check(Talk.verdict_line({"tier": "great", "parts": {"toppings": 1.0}}, pep) == "Really good, thanks!", "Great with every part full")
	# SEN-Q-810: an obvious mistake the server named is what the customer points out, whatever part is lowest.
	var burnt := {"tier": "great", "parts": {"toppings": 1.0, "bake": 0.65, "slices": 0.6}, "mistake": "burnt"}
	_check(Talk.verdict_line(burnt, pep) == "Good, but it's burnt.", "Great but burnt: the burn, not the slices")
	_check(Talk.verdict_line({"tier": "great", "parts": {"toppings": 0.75}, "mistake": "toppings"}, pep)
		== "Good, but the toppings aren't what I asked for.", "Great with a topping left off: the toppings, even at 0.75")
	_check(Talk.verdict_line({"tier": "okay", "parts": {"sauce": 0.3}, "mistake": "burnt"}, pep) == "Hmm, it'll do. It's burnt.",
		"Okay and burnt: the burn")
	_check(Talk.verdict_line({"tier": "bad", "parts": {"sauce": 0.0}, "mistake": "toppings"}, pep)
		== "That's not what I ordered. The toppings aren't what I asked for.", "Not quite with a wrong topping: the toppings")
	_check(Talk.verdict_line({"tier": "great", "parts": parts, "mistake": "glaze"}, pep) == "Really good! The slices are a little off, though.",
		"a mistake this client does not know: the lowest part as before")
	# H: the ticket's words.
	var twisted: Dictionary = all[8][1]
	_check(Talk.receipt(r, twisted, false, false) == [Talk.order_line(r, twisted)]
		and Talk.receipt(r, twisted, true, true) == [Talk.order_line(r, twisted), Talk.repeat_line(r, twisted), Talk.twist_line(r, twisted)],
		"the ticket: the words said, What?'s and the change of mind once said")
	print("PIZZA_TALK checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

static func _says_slices(line: String, n: int) -> bool:
	var word: String = Talk.NUMBERS[n]
	return line.contains(word) or line.contains(word.capitalize())

## Where the first of `words` is in `text` (-1 none).
static func _first(text: String, words: Array) -> int:
	var at := -1
	for w: String in words:
		var i := text.to_lower().find(w)
		if i >= 0 and (at < 0 or i < at): at = i
	return at

func _print_samples(r: Dictionary, all: Array) -> void:
	for s: Array in all:
		var o: Dictionary = s[1]
		print("### %s (%s)" % [s[0], Talk.name_of(o)])
		print("- " + Talk.order_line(r, o))
		print("- What? " + Talk.repeat_line(r, o))
		if Talk.twist_line(r, o) != "": print("- " + Talk.twist_line(r, o))
	var parts := {"toppings": 1.0, "sauce": 1.0, "cheese": 1.0, "bake": 1.0, "slices": 1.0, "box": 1.0}
	print("### verdicts")
	for t in ["perfect", "great", "okay", "bad"]:
		for k: String in Talk.PARTS:
			var p := parts.duplicate()
			p[k] = 0.6 if t == "great" else 0.1
			print("- %s / %s: %s" % [t, k, Talk.verdict_line({"tier": t, "parts": p}, all[1][1])])
			if t == "perfect": break
