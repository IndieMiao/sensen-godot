extends Node

signal language_changed

const SETTINGS_PATH := "user://language.cfg"
const SUPPORTED := ["zh_CN", "en"]

## P0 (0.2.21, 中文版): its own table and its own choice, English by default (the user, 11-02); see use_p0().
const P0_SETTINGS_PATH := "user://p0_language.cfg"
const P0_TABLE := "res://assets/localization/p0_zh_CN.json"
const P0_SUPPORTED := ["en", "zh_CN"]

var _journey: Translation
var p0_translation: P0Translation

func _init() -> void:
	var translation := Translation.new()
	translation.locale = "zh_CN"
	var messages: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/localization/zh_CN.json"))
	for source in messages:
		translation.add_message(source, messages[source])
	TranslationServer.add_translation(translation)
	_journey = translation
	var locale := load_preference()
	# Godot consumes --language before autoloads; use an explicit QA override.
	var override := OS.get_environment("SENSEN_LANGUAGE")
	if override in SUPPORTED: locale = override
	TranslationServer.set_locale(locale)

func load_preference(path := SETTINGS_PATH) -> String:
	var config := ConfigFile.new()
	if config.load(path) != OK: return "zh_CN"
	var saved := str(config.get_value("interface", "language", "zh_CN"))
	return saved if saved in SUPPORTED else "zh_CN"

func select_language(locale: String, path := SETTINGS_PATH) -> Error:
	if locale not in SUPPORTED: return ERR_INVALID_PARAMETER
	var config := ConfigFile.new()
	config.set_value("interface", "language", locale)
	var error := config.save(path)
	if error != OK: return error
	TranslationServer.set_locale(locale)
	language_changed.emit()
	return OK

## P0's language (0.2.21): Journey's table goes (the same English can mean another thing there), P0's table comes in and
## the locale is the player's choice, English until they pick 中文 (the user, 11-02). Labels and buttons translate as
## they draw (P0Ui's root translates since 0.2.21), through P0Translation; SENSEN_LANGUAGE still overrides for QA.
## English (the default) changes nothing else: Journey's table is inert under "en", and the fonts keep their metrics.
func use_p0(path := P0_SETTINGS_PATH) -> void:
	var locale := p0_language(path)
	var override := OS.get_environment("SENSEN_LANGUAGE")
	if override in P0_SUPPORTED: locale = override
	if locale == "zh_CN":
		if _journey != null:
			TranslationServer.remove_translation(_journey)
			_journey = null
		if p0_translation == null:
			p0_translation = P0Translation.new()
			p0_translation.load_table(P0_TABLE)
			TranslationServer.add_translation(p0_translation)
		set_cjk_fonts(true)
	TranslationServer.set_locale(locale)

## One English word, two Chinese ones (李白's notes §三 #8 / #9, 不知火舞 385 B): the skill `Cooking` 烹饪 vs the stove's
## `Cooking` 烹饪中, the family `Water` 水 vs the button's `Water` 浇水. Under P0's 中文 the table's `"<src>@<context>"`
## (`Cooking@skill`, `Water@family`) when it has one, else `src` as it is — English always `src`. The label keeps
## translating: the Chinese has no letters (P0Translation passes it), and a word with no such key reads its plain one.
## A format too: `ctx("%d", "trip") % 6` is `6` in English, 「第 6 档」 by `%d@trip` (the city card's `6 · Continental`).
func ctx(src: String, context: String) -> String:
	if p0_translation == null or TranslationServer.get_locale() != "zh_CN": return src
	return str(p0_translation.exact("%s@%s" % [src, context], src))

## A sentence with a player's name in it (SGODOT-491: a name a player chose is never translated — `Carrot`, `Apple`
## and `Home` stay as written): under P0's 中文 the table's template, by its exact key, filled with the values as they
## are (P0Translation._fill: `{1}` / `{2}` order, the space rule beside a value); in English, or with no such key, the
## English template filled. Put the result in a Label that does not translate (AUTO_TRANSLATE_MODE_DISABLED), or the
## table's own `%s` templates would take the whole line again. Every value is kept as it is: a sentence that also
## carries a word to translate (a place beside a name) has none such yet — translate that value first if one comes.
func with_names(template: String, values: Array) -> String:
	if p0_translation != null and TranslationServer.get_locale() == "zh_CN":
		var zh := str(p0_translation.template(template, p0_translation.exact(template, "")))
		if zh != "": return P0Translation._fill(zh, values)
	return template % values

## UiKit's three weights (nunito_w400 / 700 / 800) draw Chinese through Noto Sans SC, 700 and 800 emboldened (Journey's
## GameUi.theme did 0.45; 不知火舞 sets the values from shots). Only under 中文: a fallback adds its ascent and descent to
## every line's height, which would move the English layouts measured to the frames.
const CJK_FONT := "res://assets/ui/fonts/NotoSansSC-Regular.otf"
const CJK_EMBOLDEN := {400: 0.0, 700: 0.45, 800: 0.6}
## The three weights as set here, held for as long as this autoload lives: nothing else may hold them yet when P0 starts
## (the theme loads later), and a font no one holds leaves the resource cache — the next load() made a new one without
## the fallback, and Chinese was drawn by the system's fallback font: thin at every weight, 远 and 鉴 boxes (B 档 shots,
## SGODOT-385, 11-03).
var _cjk_held: Array[FontVariation] = []
func set_cjk_fonts(on: bool) -> void:
	_cjk_held.clear()
	for weight in CJK_EMBOLDEN:
		var font := load("res://assets/ui/fonts/nunito_w%d.tres" % weight) as FontVariation
		if font == null: continue
		if not on:
			font.fallbacks = []
			continue
		_cjk_held.append(font)
		var cjk := FontVariation.new()
		cjk.base_font = load(CJK_FONT)
		cjk.variation_embolden = float(CJK_EMBOLDEN[weight])
		font.fallbacks = [cjk]

## C-338: under Journey's 中文 (no Chinese fallback on Nunito, set_cjk_fonts off) a phone reads a system Chinese font the
## first time Nunito lays out Chinese: its font list and the font file, 0.4–1.1 s on the main thread. The dynamic farm
## does that on its first entry although it draws English: its root does not translate, but its controls are built out
## of the tree, where `Seeds` reads 种子, and each lays that out once as it enters (the quick bar, the bag's Eat, the
## book's Place, the energy chip's Full …). So the first frame after start-up has a worker lay out a few Chinese
## characters in each of UiKit's three weights, while nothing else uses them yet: the system font is read there, and
## every later layout finds it read. Not under English, nor under P0's 中文 (its Noto Sans SC fallback draws them).
const CJK_WARM_TEXT := "种子背包"
var _cjk_warm := -1
var _cjk_warm_fonts: Array[Font] = []

func _ready() -> void:
	# A frame on: P0's main scene picks its language and fonts in its _ready (use_p0).
	set_process(true)

func _process(_delta: float) -> void:
	if _cjk_warm == -1:
		set_process(warm_cjk_fallback())
	elif not cjk_warming():
		set_process(false)

## C-401: the warm-up still on its worker (reading the system's font list, then shaping); once done, waited for (so
## what it read is this thread's to read too) and false from then on. Asked each frame: it waits for nothing.
func cjk_warming() -> bool:
	if _cjk_warm < 0: return false
	if not WorkerThreadPool.is_task_completed(_cjk_warm): return true
	WorkerThreadPool.wait_for_task_completion(_cjk_warm)
	_cjk_warm = -2
	_cjk_warm_fonts.clear()
	return false

## Starts the warm-up (C-338) when the locale is Chinese and a UiKit weight has no fallback; true when it started.
func warm_cjk_fallback() -> bool:
	if _cjk_warm != -1 or not TranslationServer.get_locale().begins_with("zh"): return false
	var rids := []
	for weight in CJK_EMBOLDEN:
		var font := load("res://assets/ui/fonts/nunito_w%d.tres" % weight) as Font
		if font == null or not font.fallbacks.is_empty(): continue
		_cjk_warm_fonts.append(font)   # held until the worker is done with their RIDs
		rids.append(font.get_rids())
	if rids.is_empty(): return false
	_cjk_warm = WorkerThreadPool.add_task(_lay_out_cjk.bind(rids, TranslationServer.get_locale()), false, "CJK fallback warm-up")
	return true

## C-377: the system's font list first, outside the text server. Shaping holds the text server's lock for as long as it
## takes, and the first fallback reads the system's font list (on vivo V2121A 1.2 s, a JNI file check per font), so a
## tap in that time had the main thread wait for it: Loading's theme or labels, the entry page frozen 1.0–1.5 s. The
## list read here, each shaping below holds the lock about 20 ms.
## C-401: reading it there is not thread-safe as such. Godot 4.7.2's Android OS (platform/android/os_android.cpp,
## OS_Android::_load_system_font_config, ed1daf0bf) has no lock of its own: get_system_fonts(), get_system_font_path()
## and get_system_font_path_for_text() each read the list while `font_config_loaded` is false, clearing and filling the
## same alias map, font list and name set, and set it only at the end (a file check per font, through
## DirAccessJAndroid::file_exists to Java: a storage scope, a canonical path and isExternalStorageManager() each). Only
## the text server's lock kept them apart: the main thread reads the list through it, as a shaping finds no glyph in a
## font and its fallbacks (TextServerAdvanced::_find_sys_font_for_text, under _THREAD_SAFE_METHOD_). A first such
## shaping on the main thread while this read runs would read the list beside it, both writing it at once. Taking that
## lock again would bring the frozen tap back. Instead what lays Chinese out in a font without it on the main thread
## waits for this task (cjk_warming): the places opened from the map (AppRouter.font_list_read, under their loading
## layer; the dynamic farm's host as well), whose controls are built out of the tree (see above), the dynamic farm's
## being the very one this warm-up is for. Before them, under Journey's 中文, the map's labels and buttons do not
## translate (map_ui) and the rest draws in the project's default font, Noto Sans SC, or GameUi's Nunito falling back to
## it. Once this task has shaped it has taken that lock after its read, so a later read through the lock, on any thread,
## sees the whole list.
## Reads the list (OS.get_system_fonts; a test's own, to watch it).
static var read_font_list := func() -> void: OS.get_system_fonts()
static func _lay_out_cjk(rids: Array, language: String) -> void:
	read_font_list.call()
	var ts := TextServerManager.get_primary_interface()
	for font_rids in rids:
		var shaped := ts.create_shaped_text()
		ts.shaped_text_add_string(shaped, CJK_WARM_TEXT, font_rids, 16, {}, language)
		ts.shaped_text_shape(shaped)
		ts.free_rid(shaped)

func _exit_tree() -> void:
	if _cjk_warm >= 0:
		WorkerThreadPool.wait_for_task_completion(_cjk_warm)
		_cjk_warm = -2
		_cjk_warm_fonts.clear()
	# P0's table is a script's Translation: let it go before the engine unloads its script (a crash at quit otherwise)
	if p0_translation != null:
		TranslationServer.remove_translation(p0_translation)
		p0_translation = null

## The language the player picked in P0's Settings; English when none (or one this build does not know).
func p0_language(path := P0_SETTINGS_PATH) -> String:
	var config := ConfigFile.new()
	if config.load(path) != OK: return "en"
	var saved := str(config.get_value("interface", "language", "en"))
	return saved if saved in P0_SUPPORTED else "en"

## Saved for the next start (the user's pick: a restart applies it, P0's Settings says so); the locale is not changed
## now, as text already drawn in code would stay in the other language.
func select_p0_language(locale: String, path := P0_SETTINGS_PATH) -> Error:
	if locale not in P0_SUPPORTED: return ERR_INVALID_PARAMETER
	var config := ConfigFile.new()
	config.set_value("interface", "language", locale)
	return config.save(path)

## P0's zh_CN table (assets/localization/p0_zh_CN.json: English source → Chinese). A line not in it is tried as a
## template — a source with format specs (%d, %s, %+d, %.1f; %% a percent sign: `Need %d more %s` → `还差 %d 个%s`;
## `{1}` / `{2}` in the Chinese to reorder) — with each %s it caught translated again (an item's name, a weekday) and a
## plural ending (`dish%s` → s / es) dropped; then line by line, then by its ` · ` parts; a link's ` ›` (`Edit look ›`),
## a back key's `‹ ` (`‹  Change city`), a list whose every item it knows (`Carrot, Herb` → `胡萝卜、香草`), spaces
## around a line (`Muscle Memory `), curly quotes around it and a count after it (`Home Cook 0/8`) are read around.
## Nothing found: "" (the English stays).
## Answers are cached: labels ask again on every redraw. P0_I18N_MISSES=<file> (QA): every line drawn that found
## nothing is written there once, for the translators.
class P0Translation extends Translation:
	var _exact := {}
	var _by_template := {}   # English template → its Chinese, as the table writes both (with_names)
	var _templates: Array = []   # [RegEx, Chinese, literal length, %s count, has ` · `, a place name] — the longest literal tried first
	var _cache := {}
	const CACHE_MAX := 4096
	const PLURAL_ENDINGS := ["s", "es"]   # `%d dish%s`: English's plural, nothing in Chinese (李白's notes, q(275))
	const LINK := " ›"   # a row or key that opens something: the arrow stays, the words before it are translated
	const BACK := "‹"   # a back key (P0BackPill `‹  Change city`): the arrow and its spaces stay, the words after it translated
	const LIST_LAST := {" and ": "和", " or ": "或"}   # a list's last item: `Carrot and Herb` 胡萝卜和香草
	## The server's generated places, `<word> <kind>` (world.ts named(), SGODOT-469): only the kind is translated (q(275) ⑤).
	const PLACE_KINDS := ["Market Square", "Travel Post", "Tea House", "Tackle Shop", "Trading Post", "Mine Hut"]
	var _misses := {}
	var _miss_file: FileAccess
	static var SPEC := _spec_re()
	static var COUNT := _count_re()
	static var PLACE_SPEC := _place_spec_re()

	static func _spec_re() -> RegEx:
		var re := RegEx.new()
		re.compile("%[+-]?[0-9]*(\\.[0-9]+)?[dsf]")
		return re

	static func _place_spec_re() -> RegEx:   # `{1}`…`{9}`: a value by its place
		var re := RegEx.new()
		re.compile("\\{([1-9])\\}")
		return re

	static func _count_re() -> RegEx:
		var re := RegEx.new()
		re.compile(" [0-9][0-9,]*/[0-9][0-9,]*$")
		return re

	func load_table(path: String) -> void:
		locale = "zh_CN"
		if not FileAccess.file_exists(path): return
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary: return
		set_table(data)

	func set_table(data: Dictionary) -> void:
		_exact.clear()
		_by_template.clear()
		_templates.clear()
		_cache.clear()
		for source in data:
			var en := str(source)
			var zh = data[source]
			if en.begins_with("_") or not zh is String or str(zh).is_empty(): continue
			if SPEC.search(en) != null and not en.contains("@"):   # a context key (`%d@trip`) is Localization.ctx's, whole
				var re := RegEx.new()
				_by_template[en] = str(zh)
				if re.compile(_pattern(en)) == OK:
					_templates.append([re, str(zh), en.replace("%d", "").replace("%s", "").length(), en.count("%s"), en.contains(" · "),
						en.begins_with("%s ") and en.substr(3) in PLACE_KINDS])
			else:
				_exact[en] = str(zh)
		# as long: the one with fewer %s first — `%d XP` takes `+20 XP` (「+20 经验」), `%s XP` the skill's `Farming XP`
		# (「种植经验」), #649 第二批 ②
		_templates.sort_custom(func(a, b): return int(a[2]) > int(b[2]) or (int(a[2]) == int(b[2]) and int(a[3]) < int(b[3])))

	static func _pattern(en: String) -> String:
		var out := "^"
		var i := 0
		while i < en.length():
			if en[i] == "%" and i + 1 < en.length() and en[i + 1] == "%":
				out += "%"
				i += 2
				continue
			if en[i] == "%":
				var m := SPEC.search(en, i)
				if m != null and m.get_start() == i:
					var kind := m.get_string().right(1)
					out += "(.*?)" if kind == "s" else ("([+-]?[0-9][0-9,]*\\.?[0-9]*)" if kind == "f" else "([+-]?[0-9][0-9,]*)")
					i = m.get_end()
					continue
			var c := en[i]
			out += ("\\" + c) if c in ".^$*+?()[]{}|\\/" else c
			i += 1
		return out + "$"

	func _get_message(src_message: StringName, _context: StringName) -> StringName:
		var s := String(src_message)
		# A toast keeps a figure with its word by a no-break space (ToastLayer.keep_units, 不知火舞 on 344); the table's keys
		# have plain spaces. Looked up with plain ones (the whole line, or part by part), then the Chinese keeps its figures
		# with their words the same way, a part left in English too; no line found: "", the source shown as it was (11-08)
		if s.contains("\u00a0"):
			var plain := String(_get_message(s.replace("\u00a0", " "), _context))
			return ToastLayer.keep_units(plain) if plain != "" else &""
		if s.is_empty() or not _letters(s): return &""   # numbers and signs alone: nothing to translate
		if _exact.has(s): return _exact[s]
		if _cache.has(s): return _cache[s]
		var out := translate_line(s)
		if _cache.size() >= CACHE_MAX: _cache.clear()
		_cache[s] = out
		if out == "": _miss(s)
		return out

	## QA only (P0_I18N_MISSES): a line no part of which is in the table, once per run.
	func _miss(s: String) -> void:
		if _misses.has(s): return
		_misses[s] = true
		if _miss_file == null:
			var path := OS.get_environment("P0_I18N_MISSES")
			if path == "": return
			_miss_file = FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
			if _miss_file == null: return
			_miss_file.seek_end()
		_miss_file.store_line(s.c_escape())
		_miss_file.flush()

	## The table's own line for `s`, nothing pieced together (Localization.ctx's `<src>@<context>` keys).
	func exact(s: String, otherwise := "") -> String: return str(_exact.get(s, otherwise))
	## A template's Chinese by its English key as written (`Block %s?` → 「屏蔽 %s？」): Localization.with_names.
	func template(en: String, otherwise := "") -> String: return str(_by_template.get(en, otherwise))

	## The Chinese for one line, or "" when no part of it is known.
	func translate_line(s: String) -> String:
		s = s.replace("\u00a0", " ")   # a part of a toast's line (_get_message): looked up with plain spaces
		if _exact.has(s): return _exact[s]
		var t := _template(s)
		if t != "": return t
		if s.ends_with(" · ") and s.length() > 3:   # a line's first half drawn on its own (the HUD's `San Francisco · `)
			var head := translate_line(s.left(s.length() - 3))
			return head + " · " if head != "" else ""
		var bare := s.strip_edges()
		if bare != s and bare != "":   # a label padded with spaces (`Muscle Memory `): the spaces stay where they were
			var z := translate_line(bare)
			if z == "": return ""
			var at := s.find(bare)
			return s.left(at) + z + s.substr(at + bare.length())
		if s.begins_with("“") and s.ends_with("”") and s.length() > 2:   # a line quoted whole (the postcards' resident lines)
			var said := translate_line(s.substr(1, s.length() - 2))
			return "“" + said + "”" if said != "" else ""
		if s.contains("\n"):
			var lines := s.split("\n")
			var parts: Array = []
			var any := false
			for line in lines:
				var z := translate_line(line)
				any = any or z != ""
				parts.append(z if z != "" else line)
			return "\n".join(parts) if any else ""
		if s.contains(" · "):
			var segs := s.split(" · ")
			var parts: Array = []
			var any := false
			for seg in segs:
				var z := translate_line(seg)
				any = any or z != ""
				parts.append(z if z != "" else seg)
			return " · ".join(parts) if any else ""
		if s.begins_with("· ") and s.length() > 2:   # a caption's second half drawn on its own (`· Mission Market Square`)
			var rest := translate_line(s.substr(2))
			return "· " + rest if rest != "" else ""
		if s.ends_with(LINK) and s.length() > LINK.length():
			var head := translate_line(s.left(s.length() - LINK.length()))
			return head + LINK if head != "" else ""
		if s.begins_with(BACK) and s.length() > BACK.length():
			var tail := translate_line(s.substr(BACK.length()))
			return BACK + tail if tail != "" else ""
		var count := COUNT.search(s)
		# A title with its count after it (`Home Cook 0/8`): the count stays. Only `n/m` — a bare number may be part of
		# the name (`Floor 10`).
		if count != null and count.get_start() > 0:
			var head := translate_line(s.left(count.get_start()))
			return head + count.get_string() if head != "" else ""
		# a list: only when every item is known, joined the Chinese way — `Carrot, Herb` 胡萝卜、香草; with its last item
		# after ` and ` / ` or ` (`Carrot and Herb`, `A, B and C`, `Grilled or Soup`) 和 / 或 before it (#649 第二批 ⑩).
		# A template has had the whole line first (`Try %s or %s`); a sentence with an unknown word stays English. An item
		# with its own ` and ` (`Rods and bait`) fails the split: the plain `, ` list is tried then (亚瑟 on #704).
		for conj in LIST_LAST:
			var at := s.rfind(conj)
			if at <= 0: continue
			var items := _list_items(s.left(at).split(", ") + PackedStringArray([s.substr(at + conj.length())]))
			if not items.is_empty(): return "、".join(items.slice(0, -1)) + str(LIST_LAST[conj]) + str(items[-1])
		if s.contains(", "):
			return "、".join(_list_items(s.split(", ")))
		return ""

	## Each item's Chinese, or [] when one is not known.
	func _list_items(parts: PackedStringArray) -> Array:
		var items: Array = []
		for item in parts:
			var z := translate_line(item)
			if z == "": return []
			items.append(z)
		return items

	func _template(s: String) -> String:
		for entry in _templates:
			var m: RegExMatch = (entry[0] as RegEx).search(s)
			if m == null: continue
			# a template with no ` · ` of its own is one part: `%s XP` does not take `Common · First cook +10 XP` whole,
			# the line's parts go one by one (`First cook +%d XP` the second) — #649 第二批 ⑦
			if not bool(entry[4]) and s.contains(" · "): continue
			# a place's `%s Market Square` takes a name, not a line ending in one: `Deliver at Acorn Market Square` is
			# `Deliver at %s`'s (「到 Acorn 集市广场 交付」), though its words are fewer (SGODOT-469)
			if bool(entry[5]) and _template(m.get_string(1)) != "": continue
			var values: Array = []
			for g in range(1, m.get_group_count() + 1):
				var v := m.get_string(g)
				if v in PLURAL_ENDINGS:
					values.append("")
					continue
				var z := "" if v.is_empty() or v.replace(",", "").replace("+", "").replace("-", "").is_valid_float() else translate_line(v)
				values.append(z if z != "" else v)
			return _fill(str(entry[1]), values)
		return ""

	## The Chinese template filled: `{1}`…`{n}` by position when it has them (any may be left out — a plural's ending),
	## else its format specs in order; `%%` is a percent sign either way. The space the table keeps beside a value for an
	## English name goes where the value's own end is Chinese and so is the other side of the space (q(275) ⑦: no space
	## between Chinese and Chinese) — `去 %s 的` with 布莱顿 「去布莱顿的」, with Mill 驿站 「去 Mill 驿站的」 (SGODOT-476).
	static func _fill(zh: String, values: Array) -> String:
		var by_place := zh.contains("{1}") or zh.contains("{2}")
		var out := ""
		var spans: Array = []   # [start, end) of each value in out
		var k := 0
		var i := 0
		while i < zh.length():
			if zh[i] == "%" and i + 1 < zh.length() and zh[i + 1] == "%":
				out += "%"
				i += 2
				continue
			var m: RegExMatch = null
			if by_place and zh[i] == "{": m = PLACE_SPEC.search(zh, i)
			elif not by_place and zh[i] == "%" and k < values.size(): m = SPEC.search(zh, i)
			if m != null and m.get_start() == i:
				var at := int(m.get_string(1)) - 1 if by_place else k
				k += 1
				if at >= 0 and at < values.size():
					spans.append([out.length(), out.length() + str(values[at]).length()])
					out += str(values[at])
					i = m.get_end()
					continue
			out += zh[i]
			i += 1
		return _close_cjk_gaps(out, spans)

	## The spaces beside the values that stand between Chinese and Chinese, taken out (see _fill).
	static func _close_cjk_gaps(out: String, spans: Array) -> String:
		var drop := {}
		for sp in spans:
			var a := int(sp[0])
			var b := int(sp[1])
			if b <= a: continue
			if a >= 2 and out[a - 1] == " " and _han(out[a]) and _cjk(out[a - 2]): drop[a - 1] = true
			if b + 1 < out.length() and out[b] == " " and _han(out[b - 1]) and _cjk(out[b + 1]): drop[b] = true
		if drop.is_empty(): return out
		var kept := ""
		for j in out.length():
			if not drop.has(j): kept += out[j]
		return kept

	## A Chinese character (the CJK ideographs).
	static func _han(c: String) -> bool:
		var u := c.unicode_at(0)
		return (u >= 0x3400 and u <= 0x9fff) or (u >= 0xf900 and u <= 0xfaff)

	## Chinese or its punctuation (，。、：？！「」（）…), not the middle dot `·` nor Latin letters or digits.
	static func _cjk(c: String) -> bool:
		var u := c.unicode_at(0)
		return _han(c) or (u >= 0x3000 and u <= 0x303f) or (u >= 0xff01 and u <= 0xff0f) or (u >= 0xff1a and u <= 0xff20) \
			or (u >= 0xff3b and u <= 0xff40) or (u >= 0xff5b and u <= 0xff65)

	static func _letters(s: String) -> bool:
		for c in s:
			if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z"): return true
		return false
