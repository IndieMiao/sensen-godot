extends RefCounted
## What the pizza customer says (SEN-C-480; the owner's SEN-C-473#16: "需要添加顾客的对话气泡及对白交互", "对话的需求藏在对白
## 里面, 顾客需要看起来更像真人的顾客, 而不是直接提需求", "结束之后,同样的需要添加对话和评价,然后再出结果"; the play test's
## GEN-002, GEN-008, T-03, T-05). Every line is put together from the order the server generated, so its meaning is the
## order's and nothing else (C-434 §1.2: the wording is the client's, the order is the server's):
##   - order_line: the customer's own words when they reach the counter: a few words of their own (by personality), then
##     what they want said the way people say it; a vague order (the server's `vague`) says it in a roundabout way;
##   - repeat_line: What? (换一种说法): the order said again plainly, always sauce first, then cheese, then the toppings
##     and the halves (T-03), then the slices;
##   - twist_line: the change of mind the server put in `twist` (C-434 §2.3: after the sauce, a topping on one half);
##   - verdict_line: after the hand-over, a line for the server's tier and the part it marked lowest (a little off at half
##     marks or more, wrong below); an obvious mistake the server named (`mistake`: burnt, a topping left off or a wrong
##     one; SEN-Q-810 caps such a pizza below perfect) is what the customer points out instead.
## Half and half orders never name a side (SEN-Q-762 third: either way round is right); a half is told apart by what is on
## it. Which of a few wordings a customer uses follows the order (its id and look), so the same order always reads the
## same. The words are PM's final (SEN-Q-790 by C-45: the author's draft, a great tier with a part wrong as "Good, but …").

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")

## A customer's first name, by their look (a regular look keeps its name).
const NAMES := ["Maya", "Leo", "Nora", "Sam", "Ivy", "Theo", "Ruby", "Max", "Lila", "Ben", "Zoe", "Finn", "Ada", "Oscar", "June",
	"Eli", "Rosa", "Kai", "Mia", "Hugo"]
## A few words of their own before the order, by personality (the server's; a critic is one of its own).
const OPENERS := {
	"easygoing": ["Hi there! Lovely day, isn't it?", "Hey! Something smells great in here.", "Hello! Busy in here today."],
	"regular": ["Hi!", "Evening! Long day at the farm.", "Hello again!"],
	"picky": ["Hello. I'm quite particular, so listen closely.", "Hi. Please get this exactly right."],
	"generous": ["Hi! Make it good and I'll tip well.", "Hello! I'm in a generous mood today."],
	"hurry": ["Hi! Quick, I'm on my lunch break.", "Hey, I'm in a bit of a hurry!"],
	"critic": ["Good evening. I review pizza for the local paper."],
}
## Toppings as said: counted ones in the plural (a few mushrooms), the rest as they are (a little corn).
const TOPPING_WORDS := {"pepperoni": "pepperoni", "mushroom": "mushrooms", "corn": "corn", "pepper": "peppers", "onion": "onions",
	"pineapple": "pineapple", "olive": "olives", "tomato_slice": "tomato slices"}
const COUNTED := ["mushroom", "pepper", "onion", "olive", "tomato_slice"]
## The same toppings said in a roundabout way (a vague order).
const TOPPING_RIDDLES := {"pepperoni": "those little salami coins", "mushroom": "something from the forest floor",
	"corn": "sweet little kernels", "pepper": "crunchy pepper strips", "onion": "the stuff that makes you cry",
	"pineapple": "a taste of the tropics", "olive": "salty little rings", "tomato_slice": "fresh tomato rounds"}
## Seasonings, as many pinches as the order wants (the rules' season_amount: a few); an order from before takes one or more.
const SEASON_WORDS := {"chili": ["a little chili", "some chili"], "herbs": ["a few herbs", "some herbs"]}
const SEASON_RIDDLES := {"chili": "a little heat", "herbs": "a little garden green"}
## Sauces by the trays' names (Sauce is the tomato one, Cream sauce).
const SAUCE_WORDS := {"tomato": "tomato sauce", "cream": "cream sauce"}
const SAUCE_RIDDLES := {"tomato": "the red base", "cream": "the white base"}
const NUMBERS := {2: "two", 3: "three", 4: "four", 6: "six", 8: "eight"}
const LINES := {
	"no_sauce": "no sauce", "cheese": "cheese", "no_cheese": "no cheese", "and": " and ", "few": "a few %s", "little": "a little %s",
	"lots": "lots of %s",
	# whole pizza, with toppings / without
	"want": ["Could I get one with {base}, topped with {tops}?", "I'm craving {tops} today, on {base}.",
		"I'll have {tops} on {base}."],
	# a base without its sauce or cheese reads oddly after "on"
	"want_without": ["Could I get one with {base}, topped with {tops}?", "I'd like {tops}, with {base}."],
	"bare": ["Just {base} for me, nothing on top.", "Keep it simple: {base}, nothing else."],
	"base": "%s and %s", "base_but": "%s but %s",
	# half and half
	"split_same": ["Can we do half and half? %s all over. Half with %s, the other half with %s.",
		"Let's split it. %s all over, half with %s and half with %s."],
	"split_apart": ["Can we do half and half? One half with %s, the other with %s.", "Let's split it: half with %s, half with %s."],
	"nothing_on_top": "nothing on top",
	"slices": ["Cut it into %s, please.", "%s slices, please.", "Slice it %s ways."],
	"bakes": {2: "Bake it twice.", 3: "Bake it three times."},
	# roundabout (vague)
	"riddle_melty": "melty on top", "riddle_not_melty": "nothing melty", "riddle_dry": "nothing spread underneath",
	"riddle_few": "just a touch of %s", "riddle_lots": "heaps of %s",
	"riddle_want": "I want %s, with %s.", "riddle_bare": "I want %s, and that's all.",
	"riddle_split": "Half of it: %s. The other half: %s.", "riddle_half": "%s, with %s", "riddle_half_bare": "%s",
	"riddle_slices": {4: "There are four of us, one slice each.", 6: "Six of us tonight, one slice each.",
		8: "Eight hungry friends, one slice each."},
	# What? said again, plainly
	"again": "Again: %s",
	"again_half": "Half: %s. Other half: %s.",
	"again_tops": "Half with %s, half with %s.",
	# the change of mind
	"twist_whole": "Oh! Actually, could you add %s on one half?",
	"twist_half": "Oh! Actually, add %s on %s.",
	# which half (SEN-C-480#31, PM by C-45): what is on it, what is not, nothing on it, how much of something
	"half_with": "the half with %s", "half_without": "the half without %s", "half_plain": "the plain half",
	"half_more": "the half with more %s",
	"twist_any": "Oh! Actually, add %s on one half.",
	# after the hand-over
	"perfect": ["Perfect! Exactly what I wanted.", "Wow, just how I like it!"],
	"great": "Really good! %s", "great_all": "Really good, thanks!", "great_but": "Good, but %s",
	"okay": "Hmm, it'll do. %s", "bad": "That's not what I ordered. %s",
	"minor": {"toppings": "The toppings are a little off, though.", "sauce": "The sauce is a little off, though.",
		"cheese": "The cheese is a little off, though.", "bake": "The bake is a little off, though.",
		"slices": "The slices are a little off, though.", "box": "The box could be neater, though."},
	"major": {"toppings": "The toppings aren't what I asked for.", "sauce": "That's not the sauce I asked for.",
		"cheese": "The cheese isn't how I asked.", "bake": "It's not baked right.",
		"slices": "The slices aren't what I asked for.", "box": "The box isn't closed right."},
	"major_all": "It's just not right.",
	# an obvious mistake the server named (SEN-Q-810): burnt, or a topping left off / a wrong one (the toppings' own line)
	"mistake": {"burnt": "It's burnt."},
}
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
		"season": half.get("season", []) if half.get("season") is Array else []}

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

## The toppings and seasonings of a half, in the trays' order: [`a few mushrooms`, `pepperoni`, `a little chili`].
static func _tops(r: Dictionary, order: Dictionary, w: Dictionary) -> Array:
	var out: Array = []
	for id: String in _toppings_said(r, w): out.append(topping_words(id, str(w.toppings[id])))
	for id: String in r.seasonings:
		if w.season.has(id): out.append(_season_words(r, order, id))
	return out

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
	return a.sauce == b.sauce and a.cheese == b.cheese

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

static func _sentences(parts: Array) -> String:
	return " ".join(parts.filter(func(p): return str(p) != ""))

# ---------------------------------------------------------------- the order, as the customer says it
static func order_line(r: Dictionary, order: Dictionary) -> String:
	if order.get("vague") == true: return _riddle(r, order)
	var body := ""
	var l := _half(order, "L")
	if not Shop.split(order):
		var tops := _tops(r, order, l)
		var whole: bool = l.sauce != null and l.cheese
		var line := str(_pick((LINES.want if whole else LINES.want_without) if not tops.is_empty() else LINES.bare, order, 3))
		body = line.format({"base": _base(l), "tops": _join(tops)})
	else:
		var rh := _half(order, "R")
		if _same_base(l, rh):
			body = str(_pick(LINES.split_same, order, 3)) % [_cap(_base(l)), _half_tops(r, order, l), _half_tops(r, order, rh)]
		else:
			body = str(_pick(LINES.split_apart, order, 3)) % [_half_all(r, order, l), _half_all(r, order, rh)]
	return _sentences([opener(order), body, _bakes(order), _slices(r, order)])

static func _half_tops(r: Dictionary, order: Dictionary, w: Dictionary) -> String:
	var tops := _tops(r, order, w)
	return _join(tops) if not tops.is_empty() else LINES.nothing_on_top

static func _half_all(r: Dictionary, order: Dictionary, w: Dictionary) -> String:
	return _join([_sauce(w), _cheese(w)] + _tops(r, order, w))

## A vague order (C-434 §2.3): the same order in a roundabout way.
static func _riddle(r: Dictionary, order: Dictionary) -> String:
	var l := _half(order, "L")
	var body := ""
	if not Shop.split(order):
		var tops := _riddle_tops(r, l)
		body = LINES.riddle_want % [_riddle_base(l), _join(tops)] if not tops.is_empty() else LINES.riddle_bare % _riddle_base(l)
	else:
		body = LINES.riddle_split % [_riddle_half(r, l), _riddle_half(r, _half(order, "R"))]
	var slices := str(LINES.riddle_slices.get(Shop.slices_wanted(order), _slices(r, order))) if Shop.slicing(r) else ""
	return _sentences([opener(order), body, _bakes(order), slices])

static func _riddle_base(w: Dictionary) -> String:
	var sauce: String = LINES.riddle_dry if w.sauce == null else str(SAUCE_RIDDLES.get(str(w.sauce), _sauce(w)))
	return "%s, %s" % [sauce, LINES.riddle_melty if w.cheese else LINES.riddle_not_melty]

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

static func _riddle_half(r: Dictionary, w: Dictionary) -> String:
	var tops := _riddle_tops(r, w)
	return LINES.riddle_half % [_riddle_base(w), _join(tops)] if not tops.is_empty() else LINES.riddle_half_bare % _riddle_base(w)

# ---------------------------------------------------------------- What? (T-03: sauce, cheese, toppings and halves)
static func repeat_line(r: Dictionary, order: Dictionary) -> String:
	var l := _half(order, "L")
	var body := ""
	if not Shop.split(order):
		body = _join([_sauce(l), _cheese(l)] + _tops(r, order, l))
		body = _cap(body) + "."
	else:
		var rh := _half(order, "R")
		if _same_base(l, rh):
			body = "%s. %s" % [_cap(_join([_sauce(l), _cheese(l)])), LINES.again_tops % [_half_tops(r, order, l), _half_tops(r, order, rh)]]
		else:
			body = LINES.again_half % [_join([_sauce(l), _cheese(l)] + _tops(r, order, l)), _join([_sauce(rh), _cheese(rh)] + _tops(r, order, rh))]
	var slices := "%s." % _cap(Shop.slices_text(Shop.slices_wanted(order))) if Shop.slicing(r) else ""
	return LINES.again % _sentences([body, _bakes(order), slices])

# ---------------------------------------------------------------- the change of mind
static func twist(order: Dictionary) -> Dictionary:
	var t = order.get("twist")
	return t if t is Dictionary and str(t.get("topping", "")) != "" else {}

static func twist_line(r: Dictionary, order: Dictionary) -> String:
	var t := twist(order)
	if t.is_empty(): return ""
	var what := topping_words(str(t.topping), str(t.get("amount", "few")))
	if not Shop.split(order): return LINES.twist_whole % what
	var h := str(t.get("half", "L"))
	var tag := half_tag(r, order, h)
	return LINES.twist_half % [what, tag] if tag != "" else LINES.twist_any % what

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
	if mine.toppings.is_empty() and mine.season.is_empty(): return LINES.half_plain
	for id: String in r.toppings:
		if other.toppings.has(id) and not mine.toppings.has(id): return LINES.half_without % TOPPING_WORDS.get(id, id)
	for id: String in r.seasonings:
		if other.season.has(id) and not mine.season.has(id): return LINES.half_without % _season_noun(id)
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

static func verdict_line(last: Dictionary, order: Dictionary) -> String:
	var tier := str(last.get("tier", "okay"))
	var parts: Dictionary = last.get("parts", {}) if last.get("parts") is Dictionary else {}
	var worst := worst_part(parts)
	if tier == "perfect": return str(_pick(LINES.perfect, order, 4))
	var said := mistake_line(str(last.get("mistake", "")))
	if said != "": return LINES.great_but % (said.substr(0, 1).to_lower() + said.substr(1)) if tier == "great" else LINES.get(tier, LINES.okay) % said
	if tier == "great" and worst == "": return LINES.great_all
	var why: String = LINES.major_all if worst == "" else LINES.minor[worst] if float(parts[worst]) >= MINOR else LINES.major[worst]
	# Great with a part wrong: not "Really good!" and then what was wrong (SEN-Q-790).
	if tier == "great" and worst != "" and float(parts[worst]) < MINOR: return LINES.great_but % (why.substr(0, 1).to_lower() + why.substr(1))
	return LINES.get(tier, LINES.okay) % why

## The words for an obvious mistake the server named (SEN-Q-810), "" for none or one this client does not know.
static func mistake_line(mistake: String) -> String:
	if mistake == "toppings": return LINES.major.toppings
	return str(LINES.mistake.get(mistake, ""))

# ---------------------------------------------------------------- the ticket
## The ticket's words (the order card's only words, GEN-002 / GEN-008): what the customer said, the plain repeat when
## asked, the change of mind once said.
static func receipt(r: Dictionary, order: Dictionary, asked: bool, twist_said: bool) -> Array:
	var out: Array = [order_line(r, order)]
	if asked: out.append(repeat_line(r, order))
	if twist_said and not twist(order).is_empty(): out.append(twist_line(r, order))
	return out
