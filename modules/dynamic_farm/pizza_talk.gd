extends RefCounted
## What the pizza customer says (SEN-C-480; the owner's SEN-C-473#16: "需要添加顾客的对话气泡及对白交互", "对话的需求藏在对白
## 里面, 顾客需要看起来更像真人的顾客, 而不是直接提需求", "结束之后,同样的需要添加对话和评价,然后再出结果"; the play test's
## GEN-002, GEN-008, T-03, T-05). SEN-C-637 (the owner's SEN-C-636: "把长句拆成多轮对白, 点击进入到下一句", "npc需要更像人的
## 自然对话"): everything is said in short lines, one bubble each (none over two lines, MAX_CHARS), in spoken words. Every
## line is put together from the order the server generated, so its meaning is the order's and nothing else (C-434 §1.2:
## the wording is the client's, the order is the server's):
##   - order_lines: the customer's own words when they reach the counter: a few words of their own (by personality), then
##     what they want the way people say it (now and then a "So, " or "Hmm, let's see… "), the base, what goes on top or
##     each half, the slices; a vague order (the server's `vague`) says it in a roundabout way;
##   - repeat_lines: What? (换一种说法): the order said again plainly, always sauce first, then cheese, then the toppings
##     and the halves (T-03), then the slices;
##   - twist_lines: the change of mind the server put in `twist` (C-434 §2.3: after the sauce, a topping on one half);
##   - verdict_lines: after the hand-over, how they find it by the server's tier, then the part it marked lowest (a little
##     off at half marks or more, wrong below); an obvious mistake the server named (`mistake`: burnt, a topping left off
##     or a wrong one; SEN-Q-810 caps such a pizza below perfect) is what the customer points out instead.
## Each has its `…_line` too: the lines as one text (the ticket keeps what was said so).
## Half and half orders never name a side (SEN-Q-762 third: either way round is right); a half is told apart by what is on
## it. Which of a few wordings a customer uses follows the order (its id and look), so the same order always reads the
## same. The words are the author's draft for PM's C-45 final (SEN-C-637; before it SEN-Q-790).

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")

## A customer's first name, by their look (a regular look keeps its name).
const NAMES := ["Maya", "Leo", "Nora", "Sam", "Ivy", "Theo", "Ruby", "Max", "Lila", "Ben", "Zoe", "Finn", "Ada", "Oscar", "June",
	"Eli", "Rosa", "Kai", "Mia", "Hugo"]
## A few words of their own before the order, by personality (the server's; a critic is one of its own): the first bubble.
const OPENERS := {
	"easygoing": ["Hi there! Lovely day, isn't it?", "Hey! Something smells great in here.", "Hello! Busy in here today, huh?",
		"Oh, hi! I've been looking forward to this."],
	"regular": ["Hi!", "Evening! Long day at the farm.", "Hello again!", "Hey! Back for more."],
	"picky": ["Hello. I'm quite particular, so listen closely.", "Hi. Please get this exactly right.",
		"Hello. I know exactly what I want."],
	"generous": ["Hi! Make it good and I'll tip well.", "Hello! I'm in a generous mood today.",
		"Hey there! Treat me well and I'll treat you well."],
	"hurry": ["Hi! Quick, I'm on my lunch break.", "Hey, I'm in a bit of a hurry!", "Hi! Sorry, I'm short on time."],
	"critic": ["Good evening. I review pizza for the local paper."],
}
## How they start on the order itself, now and then (a customer in a hurry or a critic gets straight to it): put before
## the first line of the order, which goes on in lower case.
const LEADS := {"": ["", "", "So, ", "Hmm, let's see… ", "Okay, so "], "hurry": [""], "critic": [""]}
## Toppings as said: counted ones in the plural (a few mushrooms), the rest as they are (a little corn).
const TOPPING_WORDS := {"pepperoni": "pepperoni", "mushroom": "mushrooms", "corn": "corn", "pepper": "peppers", "onion": "onions",
	"pineapple": "pineapple", "olive": "olives", "tomato_slice": "tomato slices", "bacon": "bacon", "shrimp": "shrimp",
	"basil": "basil", "parmesan": "parmesan", "arugula": "arugula", "burrata": "burrata", "balsamic": "balsamic", "truffle": "truffle"}
const COUNTED := ["mushroom", "pepper", "onion", "olive", "tomato_slice", "shrimp"]
## The same toppings said in a roundabout way (a vague order).
const TOPPING_RIDDLES := {"pepperoni": "those little salami coins", "mushroom": "something from the forest floor",
	"corn": "sweet little kernels", "pepper": "crunchy pepper rings", "onion": "the stuff that makes you cry",
	"pineapple": "a taste of the tropics", "olive": "salty little rings", "tomato_slice": "fresh tomato rounds",
	"bacon": "smoky strips", "shrimp": "a little something from the sea", "basil": "fresh green leaves", "parmesan": "salty shavings",
	"arugula": "a peppery handful", "burrata": "something creamy and white", "balsamic": "a dark sweet drizzle",
	"truffle": "something fancy from the forest"}
## Seasonings, as many pinches as the order wants (the rules' season_amount: a few); an order from before takes one or more.
const SEASON_WORDS := {"chili": ["a little chili", "some chili"], "herbs": ["a few herbs", "some herbs"]}
const SEASON_RIDDLES := {"chili": "a little heat", "herbs": "a little garden green"}
## Sauces by the trays' names (Sauce is the tomato one, Cream sauce).
const SAUCE_WORDS := {"tomato": "tomato sauce", "cream": "cream sauce", "pesto": "pesto"}
## SEN-C-753 (C-748 final §13 table: colour words never name a sauce, a sauce is said by its name): a vague order says
## its sauce plainly.
const SAUCE_RIDDLES := {"tomato": "tomato sauce", "cream": "cream sauce", "pesto": "pesto"}
## SEN-C-753: a recipe's sauce as said in a clue ("Tomato base").
const SAUCE_BASES := {"tomato": "Tomato base", "cream": "Cream base", "pesto": "Pesto base"}
const NUMBERS := {2: "two", 3: "three", 4: "four", 6: "six", 8: "eight"}
## One bubble holds one line (SEN-C-637, the owner's SEN-C-636: long speech split into turns); none longer than this many
## characters, so at the narrowest card (a 360 wide screen) it is never more than two lines of the body bold text (the
## tests lay out every line the generator can make). A list too long for one line goes on in the next (`plus`).
const MAX_CHARS := 64
const LINES := {
	"no_sauce": "no sauce", "cheese": "cheese", "no_cheese": "no cheese", "and": " and ", "few": "a few %s", "little": "a little %s",
	"lots": "lots of %s",
	"base": "%s and %s", "base_but": "%s but %s",
	# whole pizza: the base, then what goes on top (a list too long for one bubble goes on with `plus`)
	"want_base": ["I'd like {base}.", "{base}, please.", "Can I get one with {base}?"],
	"want_tops": ["Topped with {list}.", "With {list} on top.", "And {list} on top, please."],
	"plus": "Plus {list}.",
	"bare": ["Just {base} for me, nothing on top.", "Keep it simple: {base}, nothing else."],
	# half and half: the ask, the base they share, then each half (in one line when it fits)
	"split": ["Can we do half and half?", "Half and half, please.", "Could you make it half and half?"],
	"all_over": ["{base} all over.", "{base} on the whole thing."],
	"halves": "Half {a}, the other half {b}.",
	"with_list": "with %s", "plain": "plain",
	"half_one": "Half with {list}.", "half_other": "The other half with {list}.",
	"half_one_plain": "Half of it plain.", "half_other_plain": "The other half plain.",
	# half and half on different bases: each half its sauce, its cheese and its toppings
	"one_half": "One half with {list}.", "other_half": "The other half with {list}.",
	"slices": ["Cut it into %s, please.", "%s slices, please.", "Slice it %s ways."],
	"bakes": {2: "Bake it twice.", 3: "Bake it three times."},
	# roundabout (vague)
	"riddle_melty": "melty on top", "riddle_not_melty": "nothing melty", "riddle_dry": "nothing spread underneath",
	"riddle_few": "just a touch of %s", "riddle_lots": "heaps of %s",
	"riddle_want": "I want %s.", "riddle_tops": "With {list}.", "riddle_bare": "I want %s, and that's all.",
	"riddle_half": "Half of it: %s.", "riddle_other": "The other half: %s.",
	"riddle_slices": {4: "There are four of us, one slice each.", 6: "Six of us tonight, one slice each.",
		8: "Eight hungry friends, one slice each."},
	# What? said again, plainly: sauce first, then cheese, the toppings, the halves, the slices
	"again": ["Sure.", "Oh, sorry.", "Sure thing."],
	"again_tops": "Topped with {list}.", "again_bare": "Nothing on top.",
	"again_one": "Half with {list}.", "again_other": "The other half with {list}.",
	"again_one_plain": "Half plain.", "again_other_plain": "The other half plain.",
	"again_half": "One half: {list}.", "again_half_other": "Other half: {list}.",
	# the change of mind: a first line, then what (on which half; the half on its own line when both do not fit)
	"twist_start": ["Oh, wait!", "Oh! One more thing.", "Sorry, change of plans!"],
	"twist_whole": "Could you add %s on one half?",
	"twist_half": "Could you add %s on %s?",
	"twist_what": "Could you add %s?", "twist_where": "On %s.",
	# which half (SEN-C-480#31, PM by C-45): what is on it, what is not, nothing on it, how much of something
	"half_with": "the half with %s", "half_without": "the half without %s", "half_plain": "the plain half",
	"half_more": "the half with more %s",
	# after the hand-over: how they find it, then (a line of its own) what was off
	"perfect": [["Perfect!", "Exactly what I wanted."], ["Wow!", "Just how I like it."], ["Mmm, this looks amazing.", "Thank you!"]],
	"great": ["Really good!", "Ooh, nice!"], "great_all": ["Really good, thanks!", "Mmm, really good. Thanks!"],
	"great_but": "Good, but…",
	"okay": "Hmm, it'll do.", "bad": "That's not what I ordered.",
	"minor": {"toppings": "The toppings are a little off, though.", "sauce": "The sauce is a little off, though.",
		"cheese": "The cheese is a little off, though.", "bake": "The bake is a little off, though.",
		"slices": "The slices are a little off, though.", "box": "The box could be neater, though."},
	"major": {"toppings": "The toppings aren't what I asked for.", "sauce": "That's not the sauce I asked for.",
		"cheese": "The cheese isn't how I asked.", "bake": "It's not baked right.",
		"slices": "The slices aren't what I asked for.", "box": "The box isn't closed right."},
	"major_all": "It's just not right.",
	# an obvious mistake the server named (SEN-Q-810): burnt, or a topping left off / a wrong one (the toppings' own line)
	"mistake": {"burnt": "It's burnt."},
	# SEN-C-753 (C-748 final §13, SEN-C-745 §4; the author's draft for PM's C-45 final): orders by a recipe's name, the
	# clues of one not found out yet, a known one with one ingredient swapped, What? on a clue, how many were right.
	"named": ["One {name}, please.", "Could I get a {name}?", "A {name}, please."],
	"named_split": "Half {a}, half {b}, please.",
	"heard": "Have you heard of the {name}?",
	"again_try": "I'll try that {name} again!",
	"clue_base": "{base}.",
	"clue_tops": "On top, {list}.",
	"clue_season": "Sprinkle {list}.",
	"something": "something %s",
	"variant": "A {name}, but swap the {from} one",
	"variant_to": "for something {word}.",
	"more": "The {word} one is {more}.",
	"no_more": "That's all I know about it.",
	# SEN-C-781 (C-748 final §13: what goes on after the oven is said "after the oven, …"; the crust said plainly)
	"want_after": ["Then {list} after the oven.", "After the oven, {list}.", "Finish it with {list} after the oven."],
	"after_half": "%s after the oven",
	"crust": "cheese in the crust", "crust_line": ["With cheese in the crust.", "Cheese in the crust, too."],
	"riddle_crust": "And something melty all round the edge.",
	"clue_after": "After the oven, {list}.",
	"clue_crust": "Cheese in the crust.",
	"again_after": "After the oven: {list}.",
	"riddle_after": "Once it's out: {list}.",
	"close": "Close! {right} of the {of} are right.",
	"close_none": "Hmm, none of those are right.",
	"extra": "All {of} are there, but something extra.",
	"extra_one": "It's there, but something extra.",
	"found": "That's the one!",
}
const COUNT_WORDS := {0: "None", 1: "One", 2: "Two", 3: "Three", 4: "Four", 5: "Five", 6: "Six"}
## The parts in the order a customer looks at them (the lowest first; a tie goes to the earlier).
const PARTS := ["toppings", "sauce", "cheese", "bake", "slices", "box"]
## A part the server marked at least this is a little off; below it, wrong.
const MINOR := 0.5

## A number the order's wording picks its variants by: the same order, the same words.
static func _seed(order: Dictionary) -> int:
	return absi(int(order.get("look_seed", 0)) + int(order.get("id", 0)) * 7919)

static func _pick(list: Array, order: Dictionary, salt: int) -> Variant:
	return list[posmod(hash("%d:%d" % [_seed(order), salt]), list.size())] if not list.is_empty() else ""

static func name_of(order: Dictionary) -> String:
	return NAMES[posmod(absi(int(order.get("look_seed", 0))), NAMES.size())]

static func opener(order: Dictionary) -> String:
	var who := "critic" if order.get("critic") == true else str(order.get("personality", "regular"))
	return str(_pick(OPENERS.get(who, OPENERS.regular), order, 1))

## Half `h` as ordered, without the change of mind (that is said later).
static func _half(order: Dictionary, h: String) -> Dictionary:
	var half: Dictionary = order.get("halves", {}).get(h, {})
	return {"sauce": half.get("sauce"), "cheese": half.get("cheese") == true,
		"toppings": half.get("toppings", {}) if half.get("toppings") is Dictionary else {},
		"season": half.get("season", []) if half.get("season") is Array else [],
		"after": half.get("after", {}) if half.get("after") is Dictionary else {}, "crust": half.get("crust") == true}

static func _join(parts: Array) -> String:
	if parts.size() <= 1: return "".join(parts)
	return ", ".join(parts.slice(0, -1)) + LINES.and + str(parts.back())

static func _cap(s: String) -> String:
	return s.substr(0, 1).to_upper() + s.substr(1) if s != "" else s

## One topping with its amount: a few mushrooms, a little corn, pepperoni, lots of onions.
static func topping_words(id: String, amount: String) -> String:
	var w: String = TOPPING_WORDS.get(id, id.replace("_", " "))
	match amount:
		"few": return (LINES.few if COUNTED.has(id) else LINES.little) % w
		"lots": return LINES.lots % w
	return w

static func _season_words(r: Dictionary, order: Dictionary, id: String) -> String:
	var words: Array = SEASON_WORDS.get(id, [id, id])
	return str(words[1] if Shop.season_amount(r, order) == "" else words[0])

## The toppings and seasonings of a half, in the trays' order: [`a few mushrooms`, `pepperoni`, `a little chili`]; with
## `after` (SEN-C-781, a half and half order: each half in one list) what goes on after the oven too, each said so.
static func _tops(r: Dictionary, order: Dictionary, w: Dictionary, after := false) -> Array:
	var out: Array = []
	for id: String in _toppings_said(r, w): out.append(topping_words(id, str(w.toppings[id])))
	for id: String in r.seasonings:
		if w.season.has(id): out.append(_season_words(r, order, id))
	if after: out.append_array(_afters(r, w).map(func(x): return LINES.after_half % x))
	return out

## SEN-C-781: what goes on a half after the oven, in the trays' order: [`basil`, `a little parmesan`].
static func _afters(r: Dictionary, w: Dictionary) -> Array:
	var said: Dictionary = w.get("after", {})
	return Array(r.get("after", [])).filter(func(id): return said.has(id)).map(func(id): return topping_words(id, str(said[id])))

## A half's toppings in the order they are said: the usual amounts first, then those with "a few" / "lots of" (and the
## seasonings after them all), so an amount never seems to run on over the toppings after it (V-1741: "lots of
## pepperoni, peppers and onions" read as lots of all three). In the trays' order within each.
static func _toppings_said(r: Dictionary, w: Dictionary) -> Array:
	var plain: Array = r.toppings.filter(func(id): return w.toppings.has(id) and str(w.toppings[id]) == "normal")
	var counted: Array = r.toppings.filter(func(id): return w.toppings.has(id) and str(w.toppings[id]) != "normal")
	return plain + counted

static func _sauce(w: Dictionary) -> String:
	return LINES.no_sauce if w.sauce == null else str(SAUCE_WORDS.get(str(w.sauce), str(w.sauce) + " sauce"))

static func _cheese(w: Dictionary) -> String:
	return LINES.cheese if w.cheese else LINES.no_cheese

## The base as said in passing: tomato sauce and cheese, cream sauce but no cheese, cheese and no sauce, no sauce and no
## cheese.
static func _base(w: Dictionary) -> String:
	if w.sauce == null: return LINES.base % ([_cheese(w), LINES.no_sauce] if w.cheese else [LINES.no_sauce, LINES.no_cheese])
	return (LINES.base if w.cheese else LINES.base_but) % [_sauce(w), _cheese(w)]

static func _same_base(a: Dictionary, b: Dictionary) -> bool:
	return a.sauce == b.sauce and a.cheese == b.cheese and a.get("crust") == b.get("crust")

## The slices, when the rules have a cutting board (SEN-C-440); "" when they do not.
static func _slices(r: Dictionary, order: Dictionary) -> String:
	if not Shop.slicing(r): return ""
	var n := Shop.slices_wanted(order)
	var line := str(_pick(LINES.slices, order, 2))
	var word: String = NUMBERS.get(n, str(n))
	return line % (_cap(word) if line.begins_with("%s") else word)

## An order from before SEN-C-478 says its bakes (more than one); a new one does not ask for any.
static func _bakes(order: Dictionary) -> String:
	return str(LINES.bakes.get(int(order.get("bake", 1)), "")) if order.has("bake") else ""

## Lines said one after another as the one text the ticket keeps.
static func _sentences(parts: Array) -> String:
	return " ".join(parts.filter(func(p): return str(p) != ""))

static func _lines(parts: Array) -> Array:
	return parts.filter(func(p): return str(p) != "")

## `s` going on after something before it: its first letter in lower case (not a lone I: I'd, I want).
static func _on(s: String) -> String:
	if s.begins_with("I ") or s.begins_with("I'"): return s
	return s.substr(0, 1).to_lower() + s.substr(1)

## `before` and `s` in one line when they fit in one bubble, else `s` alone; `s` goes on in lower case after a lead
## ("So, tomato sauce…"), not after a sentence of its own ("Sure. Tomato sauce…").
static func _with(before: String, s: String) -> String:
	if before == "": return s
	var both := before + (s if before.strip_edges().ends_with(".") else _on(s))
	return both if both.length() <= MAX_CHARS else s

## A list in as few lines as it fits in: the first in `template` ({list}), the rest each in a `plus` line, never an item
## cut in two; the order of the list kept (an amount never runs on over the words after it, V-1741).
static func _list(items: Array, template: String) -> Array:
	var out: Array = []
	var t := template
	var chunk: Array = []
	for w in items:
		if not chunk.is_empty() and _cap(t.format({"list": _join(chunk + [w])})).length() > MAX_CHARS:
			out.append(_cap(t.format({"list": _join(chunk)})))
			chunk = []
			t = LINES.plus
		chunk.append(w)
	if not chunk.is_empty(): out.append(_cap(t.format({"list": _join(chunk)})))
	return out

## How this customer starts on the order itself: now and then a "So, " or a "Hmm, let's see… " (by personality).
static func _lead(order: Dictionary) -> String:
	var who := "critic" if order.get("critic") == true else str(order.get("personality", ""))
	return str(_pick(LEADS.get(who, LEADS[""]), order, 6))

# ---------------------------------------------------------------- the order, as the customer says it
## What the customer says at the counter, one bubble a line (SEN-C-637): a few words of their own, then the order in
## short spoken lines (the base, what goes on top or each half, the slices); a vague order in a roundabout way.
static func order_lines(r: Dictionary, order: Dictionary) -> Array:
	match Shop.kind_of(order):
		"named": return _named_lines(r, order)
		"guess": return _guess_lines(r, order)
		"variant": return _variant_lines(r, order)
	if order.get("vague") == true: return _riddle_lines(r, order)
	var out: Array = [opener(order)]
	var l := _half(order, "L")
	var lead := _lead(order)
	if not Shop.split(order):
		var tops := _tops(r, order, l)
		var afters := _afters(r, l)
		if tops.is_empty() and afters.is_empty():
			out.append(_with(lead, _cap(str(_pick(LINES.bare, order, 3)).format({"base": _base(l)}))))
			if l.crust: out.append(str(_pick(LINES.crust_line, order, 11)))
		else:
			out.append(_with(lead, _cap(str(_pick(LINES.want_base, order, 3)).format({"base": _base(l)}))))
			# SEN-C-781: the cheese crust said plainly (C-748 final §13), a line of its own.
			if l.crust: out.append(str(_pick(LINES.crust_line, order, 11)))
			if not tops.is_empty(): out.append_array(_list(tops, str(_pick(LINES.want_tops, order, 5))))
			if not afters.is_empty(): out.append_array(_list(afters, str(_pick(LINES.want_after, order, 10))))
	else:
		out.append(_with(lead, str(_pick(LINES.split, order, 3))))
		var rh := _half(order, "R")
		if _same_base(l, rh):
			out.append(_cap(str(_pick(LINES.all_over, order, 5)).format({"base": _base(l)})))
			out.append_array(_halves(_tops(r, order, l, true), _tops(r, order, rh, true), LINES.half_one, LINES.half_other,
				LINES.half_one_plain, LINES.half_other_plain, true))
		else:
			out.append_array(_list([_sauce(l), _cheese(l)] + _tops(r, order, l, true), LINES.one_half))
			out.append_array(_list([_sauce(rh), _cheese(rh)] + _tops(r, order, rh, true), LINES.other_half))
	out.append(_bakes(order))
	out.append(_slices(r, order))
	return _lines(out)

# ---------------------------------------------------------------- SEN-C-753: by a recipe
static func _recipe(r: Dictionary, id: String) -> Dictionary:
	var rec = r.get("recipes", {}).get(id)
	return rec if rec is Dictionary else {}

## A named order: the recipe's name (two halves: each its own), then the slices.
static func _named_lines(r: Dictionary, order: Dictionary) -> Array:
	var out: Array = [opener(order)]
	var ids = order.get("recipes")
	if ids is Array and ids.size() == 2:
		out.append(LINES.named_split.format({"a": Shop.recipe_name(r, str(ids[0])), "b": Shop.recipe_name(r, str(ids[1]))}))
	else:
		out.append(str(_pick(LINES.named, order, 3)).format({"name": Shop.recipe_name(r, str(order.get("recipe", "")))}))
	out.append(_slices(r, order))
	return _lines(out)

## A recipe not found out yet (SEN-C-745 §4): heard of it? (tried again after a wrong one: they'll try it again), its
## sauce by name, then each ingredient by the step it goes on and one trait (on top something crunchy …; sprinkle something
## hot); from the third time asked some are said by name (`told`). The slices last.
static func _guess_lines(r: Dictionary, order: Dictionary) -> Array:
	var id := str(order.get("recipe", ""))
	var name := Shop.recipe_name(r, id)
	var out: Array = [opener(order)]
	out.append((LINES.again_try if order.get("retry") == true else LINES.heard).format({"name": name}))
	out.append_array(clue_lines(r, order))
	out.append(_slices(r, order))
	return _lines(out)

## The clues for a guess order's recipe, as said (the ticket keeps them too).
static func clue_lines(r: Dictionary, order: Dictionary) -> Array:
	var rec := _recipe(r, str(order.get("recipe", "")))
	if rec.is_empty(): return []
	var told: Array = order.get("told", []) if order.get("told") is Array else []
	var tops: Array = []
	var season: Array = []
	var after: Array = []
	var crust := false
	var items: Array = rec.get("items", [])
	var clues: Array = rec.get("clues", [])
	for i in items.size():
		var item := str(items[i])
		# SEN-C-781: the cheese crust is said plainly (C-748 final §13: "cheese in the crust").
		if r.get("crust", []).has(item):
			crust = true
			continue
		var said: String = topping_words(item, "normal") if told.has(item) and not SEASON_WORDS.has(item) \
			else str(SEASON_WORDS[item][1]) if told.has(item) else LINES.something % str(clues[i] if i < clues.size() else "")
		if SEASON_WORDS.has(item) or r.get("seasonings", []).has(item): season.append(said)
		elif r.get("after", []).has(item): after.append(said)
		else: tops.append(said)
	var out: Array = [LINES.clue_base.format({"base": SAUCE_BASES.get(str(rec.get("sauce", "tomato")), "Tomato base")})]
	if crust: out.append(LINES.clue_crust)
	if not tops.is_empty(): out.append_array(_list(tops, LINES.clue_tops))
	if not season.is_empty(): out.append_array(_list(season, LINES.clue_season))
	if not after.is_empty(): out.append_array(_list(after, LINES.clue_after))
	return out

## A known recipe with one ingredient swapped (SEN-C-745 call 12): "A Rustic, but swap the crunchy one for something sweet."
static func _variant_lines(r: Dictionary, order: Dictionary) -> Array:
	var swap = order.get("swap")
	var out: Array = [opener(order)]
	if swap is Dictionary:
		out.append(LINES.variant.format({"name": Shop.recipe_name(r, str(order.get("recipe", ""))), "from": str(swap.get("from_word", ""))}))
		out.append(LINES.variant_to.format({"word": str(swap.get("word", ""))}))
	out.append(_slices(r, order))
	return _lines(out)

## What? on a guess order (SEN-C-745 call 9): one more word about the vaguest clue (the server's `more`); a variant or a
## named order is said again as it was.
static func clue_more_lines(r: Dictionary, order: Dictionary) -> Array:
	match Shop.kind_of(order):
		"guess":
			var more = order.get("more")
			var rec := _recipe(r, str(order.get("recipe", "")))
			if not more is Array or more.size() != 2 or rec.is_empty(): return [LINES.no_more] + clue_lines(r, order)
			var at: int = Array(rec.get("items", [])).find(str(more[0]))
			var word := str(Array(rec.get("clues", []))[at]) if at >= 0 else ""
			return clue_lines(r, order) + [LINES.more.format({"word": word, "more": str(more[1])})]
		"variant": return _variant_lines(r, order).slice(1)
		"named": return _named_lines(r, order).slice(1)
	return repeat_lines(r, order)

## After a guess or variant order (the server's `last.guess`): how many of the ingredients were right (only by kind, not
## by count), or that all were there but something extra; [] when it was right or not such an order.
static func guess_lines(last: Dictionary) -> Array:
	var g = last.get("guess")
	if not g is Dictionary or last.get("learned") != null and str(last.get("learned", "")) != "": return []
	var right := int(g.get("right", 0))
	var of := int(g.get("of", 0))
	if right >= of and g.get("extra") == true:
		return [LINES.extra_one if of == 1 else LINES.extra.format({"of": str(COUNT_WORDS.get(of, of)).to_lower()})]
	if right >= of: return []
	if right == 0: return [LINES.close_none]
	return [LINES.close.format({"right": COUNT_WORDS.get(right, str(right)), "of": str(COUNT_WORDS.get(of, of)).to_lower()})]

## The whole order as one text (the ticket keeps it so).
static func order_line(r: Dictionary, order: Dictionary) -> String:
	return _sentences(order_lines(r, order))

## Two halves on one base: in one line when it fits (`together`), else each half its own line(s); a half with nothing on
## top is plain.
static func _halves(a: Array, b: Array, one: String, other: String, one_plain: String, other_plain: String,
		together: bool) -> Array:
	if together:
		var said := LINES.halves.format({"a": LINES.with_list % _join(a) if not a.is_empty() else LINES.plain,
			"b": LINES.with_list % _join(b) if not b.is_empty() else LINES.plain})
		if said.length() <= MAX_CHARS: return [said]
	var out: Array = [one_plain] if a.is_empty() else _list(a, one)
	out.append_array([other_plain] if b.is_empty() else _list(b, other))
	return out

## A vague order (C-434 §2.3): the same order in a roundabout way, in the same short lines.
static func _riddle_lines(r: Dictionary, order: Dictionary) -> Array:
	var out: Array = [opener(order)]
	var l := _half(order, "L")
	var lead := _lead(order)
	if not Shop.split(order):
		var tops := _riddle_tops(r, l)
		var afters := _riddle_afters(r, l)
		if tops.is_empty() and afters.is_empty() and not l.crust: out.append(_with(lead, LINES.riddle_bare % _riddle_base(l)))
		else: out.append(_with(lead, LINES.riddle_want % _riddle_base(l)))
		if l.crust: out.append(LINES.riddle_crust)
		if not tops.is_empty(): out.append_array(_list(tops, LINES.riddle_tops))
		if not afters.is_empty(): out.append_array(_list(afters, LINES.riddle_after))
	else:
		out.append(_with(lead, str(_pick(LINES.split, order, 3))))
		for h: Array in [["L", LINES.riddle_half], ["R", LINES.riddle_other]]:
			var w := _half(order, h[0])
			out.append(str(h[1]) % _riddle_base(w))
			var tops := _riddle_tops(r, w)
			if not tops.is_empty(): out.append_array(_list(tops, LINES.riddle_tops))
			var afters := _riddle_afters(r, w)
			if not afters.is_empty(): out.append_array(_list(afters, LINES.riddle_after))
	out.append(_bakes(order))
	out.append(str(LINES.riddle_slices.get(Shop.slices_wanted(order), _slices(r, order))) if Shop.slicing(r) else "")
	return _lines(out)

static func _riddle_base(w: Dictionary) -> String:
	var sauce: String = LINES.riddle_dry if w.sauce == null else str(SAUCE_RIDDLES.get(str(w.sauce), _sauce(w)))
	return "%s, %s" % [sauce, LINES.riddle_melty if w.cheese else LINES.riddle_not_melty]

## SEN-C-781: what goes on after the oven, the roundabout way.
static func _riddle_afters(r: Dictionary, w: Dictionary) -> Array:
	var said: Dictionary = w.get("after", {})
	var out: Array = []
	for id: String in Array(r.get("after", [])):
		if not said.has(id): continue
		var thing: String = TOPPING_RIDDLES.get(id, topping_words(id, "normal"))
		match str(said[id]):
			"few": out.append(LINES.riddle_few % thing)
			"lots": out.append(LINES.riddle_lots % thing)
			_: out.append(thing)
	return out

static func _riddle_tops(r: Dictionary, w: Dictionary) -> Array:
	var out: Array = []
	for id: String in _toppings_said(r, w):
		var thing: String = TOPPING_RIDDLES.get(id, topping_words(id, "normal"))
		match str(w.toppings[id]):
			"few": out.append(LINES.riddle_few % thing)
			"lots": out.append(LINES.riddle_lots % thing)
			_: out.append(thing)
	for id: String in r.seasonings:
		if w.season.has(id): out.append(SEASON_RIDDLES.get(id, id))
	return out

# ---------------------------------------------------------------- What? (T-03: sauce, cheese, toppings and halves)
## The order said again plainly, in short lines: a "Sure." and the sauce and cheese, then the toppings (or each half),
## then the slices (T-03: always sauce first, then cheese).
static func repeat_lines(r: Dictionary, order: Dictionary) -> Array:
	var sure := str(_pick(LINES.again, order, 7)) + " "
	var l := _half(order, "L")
	var out: Array = []
	var base := func(w: Dictionary) -> Array: return [_sauce(w), _cheese(w)] + ([LINES.crust] if w.get("crust") == true else [])
	if not Shop.split(order):
		out.append(_with(sure, _cap(_join(base.call(l))) + "."))
		var tops := _tops(r, order, l)
		var afters := _afters(r, l)
		out.append_array([LINES.again_bare] if tops.is_empty() and afters.is_empty() else _list(tops, LINES.again_tops))
		if not afters.is_empty(): out.append_array(_list(afters, LINES.again_after))
	else:
		var rh := _half(order, "R")
		if _same_base(l, rh):
			out.append(_with(sure, _cap(_join(base.call(l))) + "."))
			out.append_array(_halves(_tops(r, order, l, true), _tops(r, order, rh, true), LINES.again_one, LINES.again_other,
				LINES.again_one_plain, LINES.again_other_plain, false))
		else:
			var first := _list(base.call(l) + _tops(r, order, l, true), LINES.again_half)
			first[0] = _with(sure, str(first[0]))
			if not str(first[0]).begins_with(sure): out.append(sure.strip_edges())
			out.append_array(first)
			out.append_array(_list(base.call(rh) + _tops(r, order, rh, true), LINES.again_half_other))
	out.append(_bakes(order))
	out.append("%s." % _cap(Shop.slices_text(Shop.slices_wanted(order))) if Shop.slicing(r) else "")
	return _lines(out)

static func repeat_line(r: Dictionary, order: Dictionary) -> String:
	return _sentences(repeat_lines(r, order))

# ---------------------------------------------------------------- the change of mind
static func twist(order: Dictionary) -> Dictionary:
	var t = order.get("twist")
	return t if t is Dictionary and str(t.get("topping", "")) != "" else {}

## The change of mind in short lines: "Oh, wait!", then what to add and (a half and half) on which half.
static func twist_lines(r: Dictionary, order: Dictionary) -> Array:
	var t := twist(order)
	if t.is_empty(): return []
	var what := topping_words(str(t.topping), str(t.get("amount", "few")))
	var out: Array = [str(_pick(LINES.twist_start, order, 8))]
	var tag := half_tag(r, order, str(t.get("half", "L"))) if Shop.split(order) else ""
	if tag == "": out.append(LINES.twist_whole % what)
	elif (LINES.twist_half % [what, tag]).length() <= MAX_CHARS: out.append(LINES.twist_half % [what, tag])
	else: out.append_array([LINES.twist_what % what, LINES.twist_where % tag])
	return out

static func twist_line(r: Dictionary, order: Dictionary) -> String:
	return _sentences(twist_lines(r, order))

## Half `h` as told apart from the other (V-1735: the server's twist goes on that half only, so it must be said): the
## half with a topping only it has, its sauce, its cheese or a seasoning only it has; the plain half (nothing on it, the
## other has something); the half without a topping or seasoning only the other has; the half with lots of / a few of a
## topping both have (or more of it); "" when the halves are the same (a server never makes such a half and half).
static func half_tag(r: Dictionary, order: Dictionary, h: String) -> String:
	var mine := _half(order, h)
	var other := _half(order, "R" if h == "L" else "L")
	for id: String in r.toppings:
		if mine.toppings.has(id) and not other.toppings.has(id): return LINES.half_with % TOPPING_WORDS.get(id, id)
	if mine.sauce != other.sauce: return LINES.half_with % _sauce(mine)
	if mine.cheese != other.cheese: return LINES.half_with % _cheese(mine)
	for id: String in r.seasonings:
		if mine.season.has(id) and not other.season.has(id): return LINES.half_with % _season_noun(id)
	for id: String in Array(r.get("after", [])):
		if mine.after.has(id) and not other.after.has(id): return LINES.half_with % TOPPING_WORDS.get(id, id)
	if mine.toppings.is_empty() and mine.season.is_empty() and mine.after.is_empty(): return LINES.half_plain
	for id: String in r.toppings:
		if other.toppings.has(id) and not mine.toppings.has(id): return LINES.half_without % TOPPING_WORDS.get(id, id)
	for id: String in r.seasonings:
		if other.season.has(id) and not mine.season.has(id): return LINES.half_without % _season_noun(id)
	for id: String in Array(r.get("after", [])):
		if other.after.has(id) and not mine.after.has(id): return LINES.half_without % TOPPING_WORDS.get(id, id)
	var rank := {"few": 0, "normal": 1, "lots": 2}
	for id: String in r.toppings:
		var a := str(mine.toppings.get(id, ""))
		var b := str(other.toppings.get(id, ""))
		if a == "" or a == b: continue
		if a != "normal": return LINES.half_with % topping_words(id, a)
		# Its amount is the middle one: the other has lots (this one is without them) or a few (this one has more).
		return LINES.half_without % topping_words(id, "lots") if b == "lots" else LINES.half_more % TOPPING_WORDS.get(id, id)
	return ""

static func _season_noun(id: String) -> String:
	return str(SEASON_WORDS.get(id, [id, id])[1]).trim_prefix("some ")

# ---------------------------------------------------------------- after the hand-over
## The part the server marked lowest (below full), "" when none is.
static func worst_part(parts: Dictionary) -> String:
	var worst := ""
	var low := 0.999
	for k: String in PARTS:
		if parts.has(k) and float(parts[k]) < low:
			low = float(parts[k])
			worst = k
	return worst

## What the customer says after the hand-over, in short lines: how they find it (by the server's tier), then what was off
## (an obvious mistake the server named, else the part it marked lowest: a little off at half marks or more, wrong
## below; a great pizza with a part wrong is "Good, but…", SEN-Q-790).
static func verdict_lines(last: Dictionary, order: Dictionary) -> Array:
	# SEN-C-753: a guess found out says so first; a wrong guess or variant says how many were right first (SEN-C-745 §4).
	var first_lines: Array = [LINES.found] if str(last.get("learned", "")) != "" else guess_lines(last)
	return first_lines + _verdict(last, order)

static func _verdict(last: Dictionary, order: Dictionary) -> Array:
	var tier := str(last.get("tier", "okay"))
	var parts: Dictionary = last.get("parts", {}) if last.get("parts") is Dictionary else {}
	var worst := worst_part(parts)
	if tier == "perfect": return (_pick(LINES.perfect, order, 4) as Array).duplicate()
	var said := mistake_line(str(last.get("mistake", "")))
	if said == "" and tier == "great" and worst == "": return [str(_pick(LINES.great_all, order, 9))]
	var why: String = said if said != "" else LINES.major_all if worst == "" \
		else LINES.minor[worst] if float(parts[worst]) >= MINOR else LINES.major[worst]
	var first: String = str(LINES.get(tier, LINES.okay)) if tier != "great" else str(_pick(LINES.great, order, 9))
	# Great with a part wrong (or an obvious mistake): not "Really good!" and then what was wrong (SEN-Q-790).
	if tier == "great" and (said != "" or float(parts[worst]) < MINOR): first = LINES.great_but
	return [first, why]

static func verdict_line(last: Dictionary, order: Dictionary) -> String:
	return _sentences(verdict_lines(last, order))

## The words for an obvious mistake the server named (SEN-Q-810), "" for none or one this client does not know.
static func mistake_line(mistake: String) -> String:
	if mistake == "toppings": return LINES.major.toppings
	return str(LINES.mistake.get(mistake, ""))

## A named order's ingredients by their trays' names (two halves: each recipe's): "Sauce · Mozzarella · Pepperoni".
static func recipe_items(r: Dictionary, order: Dictionary) -> String:
	var ids: Array = order.get("recipes") if order.get("recipes") is Array else [order.get("recipe", "")]
	var parts: Array = []
	for id in ids:
		var rec := _recipe(r, str(id))
		if rec.is_empty(): continue
		var names: Array = [Shop.item_name(str(rec.get("sauce", "tomato"))), Shop.item_name("cheese")]
		for item in rec.get("items", []): names.append(Shop.item_name(str(item)))
		parts.append(" · ".join(names))
	return " / ".join(parts)

# ---------------------------------------------------------------- the ticket
## The ticket's words (the order card's only words, GEN-002 / GEN-008): what the customer said, the plain repeat when
## asked, the change of mind once said.
static func receipt(r: Dictionary, order: Dictionary, asked: bool, twist_said: bool) -> Array:
	var out: Array = [order_line(r, order)]
	# SEN-C-753 (SEN-C-745 call 20): a named order's ticket lists what is in it by name (no placement); a guess keeps its
	# clues (and the word What? added), never the answer.
	match Shop.kind_of(order):
		"named":
			out.append(recipe_items(r, order))
			return out
		"guess", "variant":
			if asked: out.append(_sentences(clue_more_lines(r, order).slice(-1)))
			return out
	if asked: out.append(repeat_line(r, order))
	if twist_said and not twist(order).is_empty(): out.append(twist_line(r, order))
	return out
