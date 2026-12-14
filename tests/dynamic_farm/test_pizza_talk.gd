extends SceneTree
## SEN-C-480: what the pizza customer says (modules/dynamic_farm/pizza_talk.gd), headless, on the rules file's pizza
## section. Checked: every part of an order is in the customer's words and nothing that is not (the sauce, the cheese or
## its absence, each topping with its amount, the seasonings, both halves without a side, the slices, an old order's
## bakes); a vague order in a roundabout way with the same parts; What? said plainly with the sauce first, then the
## cheese, then the toppings and halves (T-03), for every order; the change of mind telling its half apart by what is on
## it; the same order always in the same words; the verdict by tier and the lowest part; the ticket's words. With
## SAMPLES=1 it prints a line set for a spread of orders (the samples for PM and the owner). SEN-C-637: everything in
## short lines (each at most MAX_CHARS for a broad spread of orders, `every_line`; the shift's test lays them out), the
## order, What?, the change of mind and the verdict each over several; now and then a lead (So, / Hmm, let's see…), never
## for a customer in a hurry; the same order the same lines.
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
	line = Talk.order_line(r, bare).to_lower()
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
	_check(Talk.order_lines(r, all[3][1]).slice(1) == ["Hmm, let's see… could you make it half and half?",
		"Tomato sauce and cheese on the whole thing.", "Half with pepperoni, the other half with a few mushrooms.", "Six slices, please."],
		"half and half on one base: asked for, the base once, both halves in one line, the slices")
	line = Talk.order_line(r, all[4][1])
	_check(line.contains("half with tomato sauce, cheese and pepperoni") and line.contains("tomato sauce and no cheese"), "the bases differ: each half its own")
	# C: vague orders: roundabout, the same parts.
	var vague: Dictionary = all[6][1]
	line = Talk.order_line(r, vague)
	_check(line.contains("tomato sauce") and line.contains("melty on top") and line.contains("just a touch of the stuff that makes you cry")
		and line.contains("a little garden green") and line.contains("four of us") and not line.contains("onion"),
		"vague: the sauce by name (SEN-C-753: colour words never name a sauce), melty, a touch of onions said around, herbs, four of us; the word onion not said")
	line = Talk.order_line(r, all[7][1])
	_check(Talk.order_lines(r, all[7][1]) == ["Hi!", "Hmm, let's see… half and half, please.", "Half of it: cream sauce, melty on top.",
		"With a taste of the tropics.", "The other half: tomato sauce, nothing melty.", "With heaps of sweet little kernels.",
		"Eight hungry friends, one slice each."], "vague half and half: both halves around, each its own lines, eight")
	# D: What?: sauce, cheese, toppings and halves, slices; every sample.
	for s: Array in all:
		var again := Talk.repeat_line(r, s[1])
		var sauce_at := _first(again, ["tomato sauce", "cream sauce", "no sauce"])
		var cheese_at := _first(again, ["no cheese", "cheese"])
		_check(Talk.LINES.again.any(func(w): return again.begins_with(w + " ")) and sauce_at >= 0 and cheese_at > sauce_at,
			"%s: What? says the sauce, then the cheese" % s[0])
	_check(Talk.repeat_lines(r, cream) == ["Sure. Cream sauce and cheese.", "Topped with a few mushrooms, lots of corn and a little chili.", "8 slices."],
		"What? for one pizza: the sauce and cheese, the toppings, the slices, a line each")
	_check(Talk.repeat_lines(r, all[3][1]) == ["Sure. Tomato sauce and cheese.", "Half with pepperoni.", "The other half with a few mushrooms.",
		"6 slices."], "What? for half and half on one base: a line a half")
	_check(Talk.repeat_lines(r, all[4][1]) == ["Sure thing. One half: tomato sauce, cheese and pepperoni.", "Other half: tomato sauce and no cheese.",
		"6 slices."], "What? for halves on different bases: each half sauce first")
	_check(Talk.repeat_lines(r, vague) == ["Sure thing. Tomato sauce and cheese.", "Topped with a few onions and a few herbs.", "4 slices."],
		"What? for a vague order: plainly")
	_check(Talk.repeat_lines(r, marg) == ["Sure. Tomato sauce and cheese.", "Nothing on top.", "6 slices."], "What? for a margherita")
	_check(Talk.repeat_line(r, all[11][1]).contains("Bake it twice."), "an order from before says its bakes")
	_check(not Talk.order_line(r, pep).contains("Bake") and not Talk.repeat_line(r, pep).contains("Bake"), "a new order says no bakes")
	# E: the change of mind.
	_check(Talk.order_line(r, all[8][1]).find("mushroom") < 0
		and Talk.twist_lines(r, all[8][1]) == ["Sorry, change of plans!", "Could you add a few mushrooms on one half?"],
		"a change of mind is not in the first words; on a whole pizza: one half, after a line of its own")
	_check(Talk.twist_lines(r, all[9][1]) == ["Sorry, change of plans!", "Could you add a few onions on the half with corn?"],
		"on a half and half: the half told by its corn")
	var by_sauce := order(20, half("tomato", true), half("cream", true), 6, {"twist": {"after": "sauce", "half": "R", "topping": "corn", "amount": "few"}})
	_check(Talk.half_tag(r, by_sauce, "R") == "the half with cream sauce" and Talk.half_tag(r, by_sauce, "L") == "the half with tomato sauce",
		"halves told apart by their sauce")
	# V-1735: a half with less on it, or the same toppings in other amounts, is still told apart (SEN-C-480#31's words).
	var fewer := order(21, half("cream", true, {"onion": "normal"}, ["chili"]), half("cream", true, {}, ["chili"]), 6,
		{"twist": {"after": "sauce", "half": "R", "topping": "pepper", "amount": "few"}})
	_check(Talk.twist_lines(r, fewer).back() == "Could you add a few peppers on the half without onions?", "the half without onions")
	var plain := order(22, half("tomato", true, {"pepperoni": "normal"}), half("tomato", true), 6,
		{"twist": {"after": "sauce", "half": "R", "topping": "corn", "amount": "few"}})
	_check(Talk.twist_lines(r, plain).back() == "Could you add a little corn on the plain half?", "the plain half")
	var far := order(30, half("tomato", true, {"pepper": "normal", "mushroom": "normal"}), half("tomato", true, {"pepper": "normal", "mushroom": "lots"}),
		6, {"twist": {"after": "sauce", "half": "L", "topping": "tomato_slice", "amount": "few"}})
	_check(Talk.twist_lines(r, far).slice(1) == ["Could you add a few tomato slices?", "On the half without lots of mushrooms."],
		"a change of mind too long for one bubble: what, then which half")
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
	_check(Talk.repeat_lines(r, lots)[1] == "Topped with peppers, onions and lots of pepperoni."
		and Talk.order_line(r, lots).contains("peppers, onions and lots of pepperoni"), "lots of pepperoni said after the peppers and onions")
	var mixed := order(27, half("tomato", true, {"pepperoni": "few", "pineapple": "lots", "tomato_slice": "normal"}, ["herbs"]))
	_check(Talk.repeat_lines(r, mixed).slice(1, 3) == ["Topped with tomato slices and a little pepperoni.", "Plus lots of pineapple and a few herbs."],
		"the usual amount first, then each amount said with its own topping, the seasonings last; too long a list goes on in a Plus line")
	var riddle := order(28, half("tomato", true, {"mushroom": "lots", "olive": "normal"}), null, 6, {"vague": true})
	_check(Talk.order_line(r, riddle).contains("salty little rings") and Talk.order_line(r, riddle).find("salty little rings")
		< Talk.order_line(r, riddle).find("heaps of something from the forest floor"), "a vague order the same way round")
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
	_check(not Talk.order_line(uncut, pep).to_lower().contains("six") and not Talk.repeat_line(uncut, pep).contains(" slices.")
		and not Talk.order_line(uncut, vague).contains("slice"), "without slicing in the rules the slices go unsaid")
	_check(Talk.twist_line(r, pep) == "" and Talk.twist_lines(r, pep).is_empty(), "no change of mind, no line")
	# F: the same order, the same words; another order, maybe others.
	var same := true
	for s: Array in all:
		var o: Dictionary = s[1]
		var again: Dictionary = o.duplicate(true)
		same = same and Talk.order_lines(r, o) == Talk.order_lines(r, again) and Talk.repeat_lines(r, o) == Talk.repeat_lines(r, again) \
			and Talk.twist_lines(r, o) == Talk.twist_lines(r, again) and Talk.name_of(o) == Talk.name_of(again) \
			and Talk.verdict_lines({"tier": "great", "parts": {"bake": 0.6}}, o) == Talk.verdict_lines({"tier": "great", "parts": {"bake": 0.6}}, again)
	_check(same, "the same order reads the same, line for line, the same name (every sample)")
	var leads := {}
	for i in 40: leads[Talk.order_lines(r, order(200 + i, half("tomato", true, {"corn": "normal"})))[1].get_slice(" ", 0)] = true
	_check(leads.has("So,") and leads.has("Hmm,") and leads.has("Okay,") and leads.size() >= 5,
		"now and then a customer starts with a So, / Hmm, let's see… / Okay, so (%s)" % ", ".join(leads.keys()))
	var hurried := true
	for i in 30:
		var line1: String = Talk.order_lines(r, order(300 + i, half("tomato", true, {"corn": "normal"}), null, 6, {"personality": "hurry"}))[1]
		hurried = hurried and not (line1.begins_with("So,") or line1.begins_with("Hmm,") or line1.begins_with("Okay,"))
	_check(hurried, "a customer in a hurry gets straight to it")
	var openers := {}
	for i in 30: openers[Talk.opener(order(100 + i, half("tomato", true), null, 6, {"personality": "easygoing"}))] = true
	_check(openers.size() == Talk.OPENERS.easygoing.size(), "customers of one personality use all its openers")
	_check(Talk.opener(all[10][1]) == Talk.OPENERS.critic[0], "a critic says so")
	# G: the verdict.
	var parts := {"toppings": 1.0, "sauce": 1.0, "cheese": 0.9, "bake": 1.0, "slices": 0.6, "box": 1.0}
	_check(Talk.worst_part(parts) == "slices" and Talk.worst_part({"toppings": 1.0}) == "", "the lowest part, none when all are full")
	var good: String = Talk.verdict_lines({"tier": "great", "parts": parts}, pep)[0]
	_check(Talk.LINES.great.has(good) and Talk.verdict_lines({"tier": "great", "parts": parts}, pep) == [good, "The slices are a little off, though."],
		"Great: how they find it, then the slices a little off, a line each")
	_check(Talk.verdict_lines({"tier": "great", "parts": {"cheese": 0.0, "bake": 0.4}}, pep) == ["Good, but…", "The cheese isn't how I asked."],
		"Great with a part wrong (below half marks): Good, but… (SEN-Q-790)")
	_check(Talk.verdict_lines({"tier": "great", "parts": {"sauce": 0.2}}, pep) == ["Good, but…", "That's not the sauce I asked for."],
		"Good, but… then the sauce")
	_check(Talk.verdict_lines({"tier": "okay", "parts": {"toppings": 0.3, "sauce": 0.3}}, pep) == ["Hmm, it'll do.", "The toppings aren't what I asked for."],
		"Okay: the earlier of two equally low parts")
	_check(Talk.verdict_lines({"tier": "bad", "parts": {"sauce": 0.0}}, pep) == ["That's not what I ordered.", "That's not the sauce I asked for."],
		"Not quite: the sauce")
	_check(Talk.LINES.perfect.has(Talk.verdict_lines({"tier": "perfect", "parts": parts}, pep)), "Perfect: a happy pair of lines")
	_check(Talk.LINES.great_all.has(Talk.verdict_line({"tier": "great", "parts": {"toppings": 1.0}}, pep))
		and Talk.verdict_lines({"tier": "great", "parts": {"toppings": 1.0}}, pep).size() == 1, "Great with every part full: one line")
	# SEN-Q-810: an obvious mistake the server named is what the customer points out, whatever part is lowest.
	var burnt := {"tier": "great", "parts": {"toppings": 1.0, "bake": 0.65, "slices": 0.6}, "mistake": "burnt"}
	_check(Talk.verdict_lines(burnt, pep) == ["Good, but…", "It's burnt."], "Great but burnt: the burn, not the slices")
	_check(Talk.verdict_lines({"tier": "great", "parts": {"toppings": 0.75}, "mistake": "toppings"}, pep)
		== ["Good, but…", "The toppings aren't what I asked for."], "Great with a topping left off: the toppings, even at 0.75")
	_check(Talk.verdict_lines({"tier": "okay", "parts": {"sauce": 0.3}, "mistake": "burnt"}, pep) == ["Hmm, it'll do.", "It's burnt."],
		"Okay and burnt: the burn")
	_check(Talk.verdict_lines({"tier": "bad", "parts": {"sauce": 0.0}, "mistake": "toppings"}, pep)
		== ["That's not what I ordered.", "The toppings aren't what I asked for."], "Not quite with a wrong topping: the toppings")
	_check(Talk.verdict_lines({"tier": "great", "parts": parts, "mistake": "glaze"}, pep) == [good, "The slices are a little off, though."],
		"a mistake this client does not know: the lowest part as before")
	_check(Talk.verdict_line({"tier": "okay", "parts": {"sauce": 0.3}}, pep) == "Hmm, it'll do. That's not the sauce I asked for.",
		"the verdict as one text: its lines one after another")
	# SEN-C-637: every line the generator can make is short enough for one bubble (two lines at the narrowest card; the
	# shift's test lays them out), and every order is said in more than one line.
	var every := every_line(r)
	var longest := ""
	for l: String in every:
		if l.length() > longest.length(): longest = l
	_check(not every.is_empty() and longest.length() <= Talk.MAX_CHARS,
		"every one of %d lines at most %d characters (the longest %d: %s)" % [every.size(), Talk.MAX_CHARS, longest.length(), longest])
	_check(every.all(func(l): return l != "" and l == l.strip_edges() and l[0] == l[0].to_upper()), "no empty line, every line starts in capitals")
	var several := true
	for s: Array in all: several = several and Talk.order_lines(r, s[1]).size() >= 3 and Talk.repeat_lines(r, s[1]).size() >= 2
	_check(several, "every order is said over several lines, What? too")
	# H: the ticket's words.
	var twisted: Dictionary = all[8][1]
	_check(Talk.receipt(r, twisted, false, false) == [Talk.order_line(r, twisted)]
		and Talk.receipt(r, twisted, true, true) == [Talk.order_line(r, twisted), Talk.repeat_line(r, twisted), Talk.twist_line(r, twisted)],
		"the ticket: the words said, What?'s and the change of mind once said")
	_recipes(r)
	_second_batch(r)
	print("PIZZA_TALK checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## SEN-C-753 (C-748 final §13, SEN-C-745 §4): named orders by the recipe's name, a recipe not found out yet by its clues
## (the sauce by name, each ingredient by its step and one trait; from the third time some by name), a variant, What? on
## a clue adding one word, how many were right after a wrong guess, the ticket listing a named order's ingredients.
func _recipes(r: Dictionary) -> void:
	var base := {"id": 71, "look_seed": 3, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": false,
		"halves": {"L": half("tomato", true, {"mushroom": "normal", "onion": "normal", "pepper": "normal"}),
			"R": half("tomato", true, {"mushroom": "normal", "onion": "normal", "pepper": "normal"})}, "slices": 6}
	var named := base.duplicate(true)
	named.merge({"kind": "named", "recipe": "rustic", "name": "Rustic"})
	var said := Talk.order_lines(r, named)
	_check(said.size() == 3 and said[1].contains("Rustic") and said[2].contains("ix") and not " ".join(said).contains("mushroom"),
		"a named order: the recipe's name and the slices, not its ingredients")
	_check(Talk.receipt(r, named, false, false)[1] == "Sauce · Mozzarella · Mushroom · Onion · Pepper",
		"a named order's ticket lists what is in it by name")
	var guess := base.duplicate(true)
	guess.merge({"kind": "guess", "recipe": "rustic", "more": ["pepper", "green"]})
	var clues := Talk.order_lines(r, guess)
	var all_said := " ".join(clues)
	_check(clues[1] == "Have you heard of the Rustic?" and clues.has("Tomato base.") and all_said.contains("something from the forest")
		and all_said.contains("something sharp") and all_said.contains("something crunchy") and not all_said.contains("mushroom")
		and not all_said.contains("onion") and not all_said.contains("pepper"),
		"a guess: heard of it, the sauce by name, each ingredient by one trait, none by name")
	var retry := guess.duplicate(true)
	retry.merge({"retry": true, "told": ["mushroom"]})
	var again := " ".join(Talk.order_lines(r, retry))
	_check(again.contains("I'll try that Rustic again!") and again.contains("mushrooms") and not again.contains("from the forest"),
		"tried again; from the third time asked an ingredient said by name")
	_check(Talk.clue_more_lines(r, guess).back() == "The crunchy one is green.", "What? on a guess: one more word for the vaguest clue")
	_check(Talk.receipt(r, guess, true, false).back() == "The crunchy one is green.", "the ticket keeps the clue What? added")
	var variant := base.duplicate(true)
	variant.merge({"kind": "variant", "recipe": "rustic", "swap": {"from": "mushroom", "from_word": "earthy", "word": "sweet"}})
	_check(" ".join(Talk.order_lines(r, variant)).contains("A Rustic, but swap the earthy one for something sweet."),
		"a variant: the recipe, the ingredient swapped by a trait, what for by a trait")
	_check(Talk.verdict_lines({"tier": "great", "parts": {}, "mistake": "toppings", "guess": {"right": 2, "of": 3, "extra": false}}, guess)[0]
		== "Close! Two of the three are right.", "a wrong guess: how many were right first")
	_check(Talk.verdict_lines({"tier": "great", "parts": {}, "mistake": "toppings", "guess": {"right": 3, "of": 3, "extra": true}}, guess)[0]
		== "All three are there, but something extra.", "all there but one extra")
	_check(Talk.verdict_lines({"tier": "perfect", "parts": {}, "learned": "rustic", "guess": {"right": 3, "of": 3, "extra": false}}, guess)[0]
		== "That's the one!", "found out: that's the one")
	# Every recipe's lines fit one bubble, at every time asked.
	var longest := ""
	for id: String in r.recipes:
		for told in [[], Array(r.recipes[id].items).slice(0, 1), r.recipes[id].items]:
			var o := base.duplicate(true)
			o.merge({"kind": "guess", "recipe": id, "told": told, "retry": told.size() == 1})
			for l: String in Talk.order_lines(r, o) + Talk.clue_more_lines(r, o) + Talk.order_lines(r, {"kind": "named", "recipe": id, "id": 1, "slices": 8}):
				if l.length() > longest.length(): longest = l
	_check(longest.length() <= Talk.MAX_CHARS, "every recipe's lines at most %d characters (the longest: %s)" % [Talk.MAX_CHARS, longest])

## SEN-C-781 (C-748 final §13): the pesto by name, the cheese crust said plainly with the base, what goes on after the oven
## in its own line ("after the oven"; on a half and half, each said so in its half), the same in What?; a guess's clues
## for an after-the-oven ingredient ("After the oven, something fresh.") and the crust ("Cheese in the crust.").
func _second_batch(r: Dictionary) -> void:
	var h := half("pesto", true, {"bacon": "normal"})
	h.crust = true
	h.after = {"basil": "normal", "parmesan": "lots"}
	var whole := order(81, h)
	var said := " ".join(Talk.order_lines(r, whole)).to_lower()
	_check(said.contains("pesto and cheese") and said.contains("cheese in the crust") and said.contains("bacon")
		and said.contains("after the oven") and said.contains("basil and lots of parmesan"),
		"a whole pizza: the pesto, the crust plainly, bacon on top, basil and lots of parmesan after the oven")
	var again := " ".join(Talk.repeat_lines(r, whole))
	_check(again.contains("Pesto, cheese and cheese in the crust.") and again.contains("After the oven: basil and lots of parmesan."),
		"What?: the base with the crust, then what goes on after the oven")
	var plainer := half("tomato", true, {"mushroom": "normal"})
	plainer.after = {"basil": "normal"}
	var split := order(82, plainer, half("tomato", true, {"shrimp": "few"}))
	var halves := " ".join(Talk.order_lines(r, split))
	_check(halves.contains("mushrooms and basil after the oven") and halves.contains("a few shrimp"), "a half and half: the basil said after the oven on its half")
	_check(Talk.half_tag(r, order(83, plainer, half("tomato", true, {"mushroom": "normal"})), "L") == "the half with basil",
		"a half told apart by what goes on it after the oven")
	var base := {"id": 84, "look_seed": 3, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": false,
		"halves": {"L": half("tomato", true), "R": half("tomato", true)}, "slices": 6}
	var edge := base.duplicate(true)
	edge.merge({"kind": "guess", "recipe": "cheesy_edge"})
	var clues := Talk.order_lines(r, edge)
	_check(clues.has("Cheese in the crust.") and clues.has("Tomato base.") and " ".join(clues).contains("something round"),
		"a guess with the crust: said plainly, the rest by a trait")
	var royal := base.duplicate(true)
	royal.merge({"kind": "guess", "recipe": "royal_margherita"})
	_check(Talk.order_lines(r, royal).has("After the oven, something fresh."), "a guess with basil: after the oven, by its trait")
	var goddess := base.duplicate(true)
	goddess.merge({"kind": "guess", "recipe": "green_goddess"})
	_check(Talk.order_lines(r, goddess).has("Pesto base."), "the pesto said by name in a clue")
	var vague := order(85, h, null, 6, {"vague": true})
	_check(" ".join(Talk.order_lines(r, vague)).contains("Once it's out: fresh green leaves and heaps of salty shavings."),
		"a vague order: what goes on after the oven the roundabout way")

## Every line said for a broad spread of orders (SEN-C-637): every base, up to three of the longest-worded toppings in
## every amount with every seasoning, whole and (a fixed sample of) half and half, plain and vague, every personality,
## the changes of mind and the verdicts. A dictionary's keys, so each line once.
static func every_line(r: Dictionary) -> Array:
	var out := {}
	var bases := [["tomato", true], ["cream", true], ["tomato", false], ["cream", false], [null, true], [null, false]]
	var long_tops := ["tomato_slice", "pineapple", "mushroom", "pepperoni", "pepper"]
	var top_sets: Array = [{}]
	for i in long_tops.size():
		for a in ["few", "normal", "lots"]:
			top_sets.append({long_tops[i]: a})
			for j in range(i + 1, long_tops.size()):
				for b in ["few", "normal", "lots"]:
					top_sets.append({long_tops[i]: a, long_tops[j]: b})
					for k in range(j + 1, long_tops.size()):
						for c in ["few", "lots"]: top_sets.append({long_tops[i]: a, long_tops[j]: b, long_tops[k]: c})
	var halves: Array = []
	for b: Array in bases:
		for tops: Dictionary in top_sets:
			for season in [[], ["chili"], ["chili", "herbs"]]: halves.append(half(b[0], b[1], tops, season))
	var personalities := ["easygoing", "regular", "picky", "generous", "hurry"]
	var n := 0
	for h: Dictionary in halves:
		n += 1
		for vague in [false, true]:
			var o := order(n, h, null, [4, 6, 8][n % 3], {"vague": vague, "personality": personalities[n % 5], "critic": n % 97 == 0})
			for l in Talk.order_lines(r, o) + Talk.repeat_lines(r, o): out[l] = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 637
	for i in 4000:
		var a: Dictionary = halves[rng.randi() % halves.size()]
		var b: Dictionary = halves[rng.randi() % halves.size()]
		if a == b: continue
		var o := order(5000 + i, a, b, [4, 6, 8][i % 3], {"vague": i % 4 == 0, "personality": personalities[i % 5],
			"twist": {"after": "sauce", "half": "L" if i % 2 else "R", "topping": ["tomato_slice", "olive", "corn"][i % 3], "amount": "few"}})
		for l in Talk.order_lines(r, o) + Talk.repeat_lines(r, o) + Talk.twist_lines(r, o): out[l] = true
	# SEN-C-781: the pesto, the cheese crust, the second batch's toppings and what goes on after the oven.
	var afters: Array = [{}, {"basil": "normal"}, {"parmesan": "lots", "truffle": "few"}, {"arugula": "normal", "balsamic": "normal"},
		{"burrata": "normal", "basil": "normal"}]
	for b: Array in [["pesto", true], ["pesto", false], ["cream", true], [null, true]]:
		for tops: Dictionary in [{}, {"bacon": "normal"}, {"shrimp": "few", "tomato_slice": "lots"}, {"bacon": "normal", "pineapple": "few", "mushroom": "lots"}]:
			for after: Dictionary in afters:
				for crust in [false, true]:
					n += 1
					var x := half(b[0], b[1], tops, ["chili"] if n % 3 == 0 else [])
					x.after = after
					x.crust = crust
					for vague in [false, true]:
						var o := order(n, x, null, [4, 6, 8][n % 3], {"vague": vague, "personality": personalities[n % 5]})
						for l in Talk.order_lines(r, o) + Talk.repeat_lines(r, o): out[l] = true
					var other := half(b[0], b[1], {"olive": "lots"})
					other.after = {"parmesan": "lots"} if after.is_empty() else {}
					var s := order(n + 9000, x if not crust else half(b[0], b[1], tops), other, 8, {"personality": personalities[n % 5]})
					for l in Talk.order_lines(r, s) + Talk.repeat_lines(r, s): out[l] = true
	for p in personalities + ["critic"]:
		for l in Talk.OPENERS[p]: out[l] = true
	for t in ["perfect", "great", "okay", "bad"]:
		for k: String in Talk.PARTS:
			for v in [0.0, 0.6]:
				for m in ["", "burnt", "toppings"]:
					for i in 6: for l in Talk.verdict_lines({"tier": t, "parts": {k: v}, "mistake": m}, order(i, half("tomato", true))): out[l] = true
	return out.keys()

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
		for l in Talk.order_lines(r, o): print("- " + l)
		print("- What?")
		for l in Talk.repeat_lines(r, o): print("  - " + l)
		for l in Talk.twist_lines(r, o): print("- (change of mind) " + l)
	var parts := {"toppings": 1.0, "sauce": 1.0, "cheese": 1.0, "bake": 1.0, "slices": 1.0, "box": 1.0}
	print("### verdicts")
	for t in ["perfect", "great", "okay", "bad"]:
		for k: String in Talk.PARTS:
			var p := parts.duplicate()
			p[k] = 0.6 if t == "great" else 0.1
			print("- %s / %s: %s" % [t, k, " | ".join(Talk.verdict_lines({"tier": t, "parts": p}, all[1][1]))])
			if t == "perfect": break
