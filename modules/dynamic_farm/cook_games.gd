extends RefCounted
## The cooking minigames (C-224, 0.4.7): plans and judges for the three kinds, line for line as server/src/parcels/cook_games.ts.
## Play as SEN-C-221's prototypes (D-548), all three kept and chosen per dish by the owner (SEN-Q-350); the look and feel is
## SEN-C-222's (D-587, SEN-Q-360).
##   order  Add in Order: put the recipe's ingredients in, each at its cue; one decoy waits on the tray.
##   heat   Heat Control: keep the pot's temperature in each stage's band with Off / Low / Med / High; flares and broth push it out.
##   chop   Chop Rhythm: chop when a note reaches the knife line; a chop with no note near is a slip.
## The judging numbers are the rules' `kitchen.games` (the minigame registry), read by both sides. A plan is made when the pot
## starts and saved on it with every number its judge needs, so a pot is judged as it was played even if the registry changes.
## Integer only: xorshift32, division toward zero, whole milliseconds. Tiers: 0 Normal, 1 Good, 2 Perfect.
## The client judges only for the live Perfect / Good floats; the server's collect is the one that counts.

const KINDS := ["order", "heat", "chop"]
const MASK := 0xFFFFFFFF

# ------------------------------------------------------------------ shared
## xorshift32; the state is a one-element Array so callers share it.
static func rng(seed: int) -> Array:
	var x := (seed ^ 0x9E3779B9) & MASK
	return [x if x != 0 else 1]

static func rng_next(s: Array) -> int:
	var x: int = s[0]
	x ^= (x << 13) & MASK
	x ^= x >> 17
	x ^= (x << 5) & MASK
	s[0] = x
	return x

static func rng_int(s: Array, n: int) -> int:
	return rng_next(s) % n

static func shuffle(s: Array, a: Array) -> Array:
	var out := a.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng_int(s, i + 1)
		var t = out[i]
		out[i] = out[j]
		out[j] = t
	return out

## Integer division rounding toward zero, as Math.trunc on the server.
static func tdiv(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return q if (a >= 0) == (b > 0) else -q

static func tier_of(score: int, best: int, perfect_pct: int, good_pct: int) -> int:
	if best <= 0: return 0
	if score * 100 >= perfect_pct * best: return 2
	if score * 100 >= good_pct * best: return 1
	return 0

## JSON numbers back to ints, deep (a saved plan read from the server).
static func ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Array: return (v as Array).map(func(x): return ints(x))
	if v is Dictionary:
		var out := {}
		for key in v: out[key] = ints(v[key])
		return out
	return v

# ------------------------------------------------------------------ order · Add in Order
static func plan_order(r: Dictionary, content: Dictionary, seed: int) -> Dictionary:
	var t: Dictionary = r.tiers[str(content.tier)]
	var steps: Array = content.get("steps", []).duplicate()
	var s := rng(seed)
	var cues := []
	for i in steps.size():
		cues.append(int(r.lead_ms) + i * int(t.gap_ms) + rng_int(s, int(r.cue_jitter_ms) * 2 + 1) - int(r.cue_jitter_ms))
	var pool: Array = (r.decoys as Array).filter(func(d): return not steps.has(d))
	var decoy: String = pool[rng_int(s, pool.size())] if not pool.is_empty() else ""
	var tray := shuffle(s, steps + [decoy] if decoy != "" else steps)
	var add: Dictionary = r.rack if content.get("rack", false) else {"perfect_ms": 0, "good_ms": 0}
	return {"kind": "order", "seed": seed, "duration_ms": int(r.lead_ms) + maxi(0, steps.size() - 1) * int(t.gap_ms) + int(r.tail_ms),
		"steps": steps, "cues": cues, "decoy": decoy, "tray": tray,
		"perfect_ms": int(t.get("perfect_ms", r.perfect_ms)) + int(add.perfect_ms), "good_ms": int(t.get("good_ms", r.good_ms)) + int(add.good_ms),
		"perfect_pct": int(r.perfect_pct), "good_pct": int(r.good_pct), "max_inputs": int(r.max_inputs)}

## inputs: [[t_ms, item], …] in the order they happened. Each item counts once; time going back, past the end, or an item
## not on the tray is dropped.
static func judge_order(plan: Dictionary, inputs: Array) -> Dictionary:
	var added := {}
	var order := []
	var decoys := 0
	var last := -1
	for inp in inputs.slice(0, int(plan.max_inputs)):
		if not inp is Array or inp.size() != 2 or not _number(inp[0]): continue
		var t := int(inp[0])
		var item := str(inp[1])
		if t < last or t < 0 or t > int(plan.duration_ms): continue
		last = t
		if added.has(item) or not plan.tray.has(item): continue
		added[item] = t
		order.append(item)
		if item == plan.decoy: decoys += 1
	var grades := []
	var score := 0
	var steps: Array = plan.steps
	for i in steps.size():
		var item: String = steps[i]
		var g := "miss"
		if added.has(item):
			var in_order := true
			for j in i:
				if not added.has(steps[j]) or order.find(steps[j]) > order.find(item): in_order = false
			var dt := absi(int(added[item]) - int(plan.cues[i]))
			if in_order and dt <= int(plan.perfect_ms): g = "perfect"
			elif in_order and dt <= int(plan.good_ms): g = "good"
		grades.append(g)
		score += 2 if g == "perfect" else (1 if g == "good" else 0)
	score = maxi(0, score - decoys)
	var best: int = steps.size() * 2
	return {"score": score, "max": best, "tier": tier_of(score, best, int(plan.perfect_pct), int(plan.good_pct)),
		"detail": {"grades": grades, "decoys": decoys}}

# ------------------------------------------------------------------ heat · Heat Control
static func plan_heat(r: Dictionary, content: Dictionary, seed: int) -> Dictionary:
	var t: Dictionary = r.tiers[str(content.tier)]
	var width: int = int(t.band_width) + (int(r.rack.band_width) if content.get("rack", false) else 0)
	var s := rng(seed)
	var stages := []
	var at := 0
	for name in content.get("stages", []):
		var st: Dictionary = r.stages[name]
		var ms: int = int(st.ms) + (rng_int(s, int(r.stage_jitter) * 2 + 1) - int(r.stage_jitter)) * int(r.stage_step_ms)
		var mid: int = int(st.mid) + (rng_int(s, int(r.band_jitter) * 2 + 1) - int(r.band_jitter)) * int(r.band_step)
		var lo: int = mid - tdiv(width, 2)
		stages.append({"name": name, "from_tick": tdiv(at, int(r.tick_ms)), "lo": lo, "hi": lo + width})
		at += ms
	var ticks := tdiv(at, int(r.tick_ms))
	var flares := []
	if int(t.flares) > 0:
		var gap := tdiv(ticks, int(t.flares))
		for i in int(t.flares): flares.append(i * gap + 30 + rng_int(s, maxi(1, gap - 40)))
	return {"kind": "heat", "seed": seed, "duration_ms": at, "ticks": ticks, "stages": stages, "flares": flares,
		"tick_ms": int(r.tick_ms), "start_temp": int(r.start_temp), "approach_pct": int(r.approach_pct), "targets": ints(r.targets),
		"grace_ticks": int(r.grace_ticks), "flare_temp": int(r.flare_temp), "splash_temp": int(r.splash_temp),
		"perfect_pct": int(r.perfect_pct), "good_pct": int(r.good_pct), "max_inputs": int(r.max_inputs)}

static func heat_stage(plan: Dictionary, tick: int) -> int:
	var k := 0
	for i in plan.stages.size():
		if tick >= int(plan.stages[i].from_tick): k = i
	return k

## Steps the pot one tick (1-based `tick`) at heat `h`: the new temperature. Shared by the live game and the judge.
static func heat_step(plan: Dictionary, temp: int, h: int, tick: int) -> int:
	temp += tdiv((int(plan.targets[h]) - temp) * int(plan.approach_pct), 100)
	if plan.flares.has(tick): temp += int(plan.flare_temp)
	var k := heat_stage(plan, tick)
	if k > 0 and int(plan.stages[k].from_tick) == tick: temp += int(plan.splash_temp)
	return clampi(temp, 0, 1000)

## inputs: [[t_ms, h 0–3], …]; a change at t holds from tick floor(t / tick_ms) + 1.
static func judge_heat(plan: Dictionary, inputs: Array) -> Dictionary:
	var ins := []
	var last := -1
	for inp in inputs.slice(0, int(plan.max_inputs)):
		if not inp is Array or inp.size() != 2 or not _number(inp[0]) or not _number(inp[1]): continue
		var t := int(inp[0])
		var h := int(inp[1])
		if t < last or t < 0 or t > int(plan.duration_ms) or h < 0 or h > 3: continue
		last = t
		ins.append([tdiv(t, int(plan.tick_ms)) + 1, h])
	var temp: int = int(plan.start_temp)
	var h := 0
	var p := 0
	var inside := 0
	var judged := 0
	var per_stage := []
	for st in plan.stages: per_stage.append([0, 0])
	for tick in range(1, int(plan.ticks) + 1):
		while p < ins.size() and int(ins[p][0]) <= tick:
			h = int(ins[p][1])
			p += 1
		temp = heat_step(plan, temp, h, tick)
		var k := heat_stage(plan, tick)
		if tick - int(plan.stages[k].from_tick) < int(plan.grace_ticks): continue
		judged += 1
		per_stage[k][1] += 1
		if temp >= int(plan.stages[k].lo) and temp <= int(plan.stages[k].hi):
			inside += 1
			per_stage[k][0] += 1
	var pct := tdiv(inside * 100, maxi(1, judged))
	var stage_pct := []
	for ps in per_stage: stage_pct.append(tdiv(int(ps[0]) * 100, maxi(1, int(ps[1]))))
	return {"score": pct, "max": 100, "tier": tier_of(pct, 100, int(plan.perfect_pct), int(plan.good_pct)),
		"detail": {"in": inside, "judged": judged, "stages": stage_pct, "end_temp": temp}}

# ------------------------------------------------------------------ chop · Chop Rhythm
static func plan_chop(r: Dictionary, content: Dictionary, seed: int) -> Dictionary:
	var t: Dictionary = r.tiers[str(content.tier)]
	var eighth := int(t.eighth_ms)
	var fits: Array = (r.patterns as Array).filter(func(p):
		var n := 0
		for x in p: n += int(x)
		return n >= int(t.notes[0]) and n <= int(t.notes[1]))
	var lead: int = int(r.count_in_beats) * 2 * eighth
	var slots := int(r.bar_slots)
	var s := rng(seed)
	var notes := []
	var bars := []
	var items: Array = content.get("bars", [])
	for bar in items.size():
		var pat: Array = fits[rng_int(s, fits.size())]
		bars.append({"item": items[bar], "from_ms": lead + bar * slots * eighth})
		for i in pat.size():
			if int(pat[i]) == 1: notes.append(lead + (bar * slots + i) * eighth)
	var add: Dictionary = r.rack if content.get("rack", false) else {"perfect_ms": 0, "good_ms": 0}
	return {"kind": "chop", "seed": seed, "duration_ms": lead + bars.size() * slots * eighth + int(r.tail_ms), "notes": notes, "bars": bars,
		"beat_ms": eighth * 2, "lead_ms": lead, "perfect_ms": int(r.perfect_ms) + int(add.perfect_ms), "good_ms": int(r.good_ms) + int(add.good_ms),
		"perfect_pct": int(r.perfect_pct), "good_pct": int(r.good_pct), "max_inputs": int(r.max_inputs)}

## The note a chop at t takes: the earliest not taken yet within ±good_ms, or -1. `taken` is a Dictionary of note indexes.
static func chop_match(plan: Dictionary, taken: Dictionary, t: int) -> int:
	var notes: Array = plan.notes
	for i in notes.size():
		if taken.has(i): continue
		if absi(t - int(notes[i])) <= int(plan.good_ms): return i
	return -1

## inputs: [t_ms, …]. A chop that takes no note is a slip (−1).
static func judge_chop(plan: Dictionary, inputs: Array) -> Dictionary:
	var taken := {}
	var perfect := 0
	var good := 0
	var slips := 0
	var last := -1
	for inp in inputs.slice(0, int(plan.max_inputs)):
		if not _number(inp): continue
		var t := int(inp)
		if t < last or t < 0 or t > int(plan.duration_ms): continue
		last = t
		var i := chop_match(plan, taken, t)
		if i < 0:
			slips += 1
			continue
		taken[i] = true
		if absi(t - int(plan.notes[i])) <= int(plan.perfect_ms): perfect += 1
		else: good += 1
	var best: int = plan.notes.size() * 2
	var score := maxi(0, perfect * 2 + good - slips)
	return {"score": score, "max": best, "tier": tier_of(score, best, int(plan.perfect_pct), int(plan.good_pct)),
		"detail": {"perfect": perfect, "good": good, "miss": plan.notes.size() - perfect - good, "slips": slips}}

# ------------------------------------------------------------------ dispatch
static func plan_game(games: Dictionary, kind: String, content: Dictionary, seed: int) -> Dictionary:
	match kind:
		"order": return plan_order(games.order, content, seed)
		"heat": return plan_heat(games.heat, content, seed)
		_: return plan_chop(games.chop, content, seed)

static func judge(plan: Dictionary, inputs: Array) -> Dictionary:
	match str(plan.get("kind", "")):
		"order": return judge_order(plan, inputs)
		"heat": return judge_heat(plan, inputs)
		_: return judge_chop(plan, inputs)

## A saved input of this kind has the right shape (server inputShape): order [ms, item], heat [ms, 0–3], chop ms.
static func input_shape(kind: String, v: Variant) -> bool:
	var ms := func(x) -> bool: return _whole(x) and float(x) >= 0 and float(x) <= 600000
	if kind == "chop": return ms.call(v)
	if not v is Array or v.size() != 2 or not ms.call(v[0]): return false
	if kind == "order": return v[1] is String and str(v[1]).length() <= 64
	return _whole(v[1]) and float(v[1]) >= 0 and float(v[1]) <= 3

static func _number(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v))

static func _whole(v: Variant) -> bool:
	return _number(v) and float(v) == floorf(float(v))
