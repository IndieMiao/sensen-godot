extends "res://tests/dynamic_farm/test_parcel_pier_online.gd"
## C-828 (SEN-C-826, the owner's SEN-Q-1329): C-530's bar and channel drawer became the bottom chat dock; the checks follow
## it at the pier, headless on the local stand-in for the parcel save and the pier online test's RoomStub (the server's
## messages handed in, what the pier sends kept). Checked:
##   the join       with the age page passed (or switched off) the join names channel 1; held back by it (a kept no) the
##                  join names none and no dock ever shows; the line goes as `{t:'say', epoch, text, nonce}`, its words as
##                  they are (no \u escapes: 200 Chinese characters stay under the room's 1 KB);
##   the dock       shown once joined to a room with a channel (`joined.chat`), the player alone too; none without one;
##                  the input 180 × 34, 10 from the left, its foot 8 over where the quick bar's top would be; the mic disc
##                  Ø40 6 right of it, the row ending at 236; the bait chip at 264 on the row; the public screen over it
##                  (the latest lines that stand whole, the name then the words, `You` for the player's own), its foot 6
##                  over the input, lines 4 apart, near its top at 55% / 85%; 8 s after the last line at 60% (not away), a
##                  new line back to full; its lines take no touch; the HUD's top bar keeps its keys;
##   bubbles        a line said rises over its speaker's name tag (the player's: over the head) and goes after 4 s;
##   typing         the input asks the Terms first (Not now: nothing), then the typing layer over the room (no drawer):
##                  the strip 64 high at the foot or on the keyboard, the screen 280 wide 8 over it, its lines a darker
##                  glass; Back, Esc and a tap on the scene end it, the words kept; Enter (C-604) types, W types `w`;
##   sending        the line at once, faded with a clock; `say_result` ok then `said` keeps the server's words; FILTERED,
##                  TOO_FAST (the send key's count), MUTED (the grey strip, the locked input that opens nothing) and
##                  TERMS_REQUIRED keep the words in the field and add no line; NOT_IN_ROOM or no answer: `Not sent · tap
##                  to retry`, a tap sends it again; CHAT_CLOSED takes the channel away;
##   report         a long press on another's line on the screen: the outline and a `Report` menu; Report opens the safety
##                  layer's Report drawer with `Offensive chat` and `Attach messages` (the pressed line ticked, latest
##                  first); sent with its id; typing comes back after; a tap on a name opens the name card;
##   block / layers a Block hides the person's lines; a new layer clears them and the words typed, a reconnect to the same
##                  one keeps them; a dropped connection hides the dock; a page over the pier closes it all.
##   muted join     SEN-C-568: joined with `muted_until` locks the input from the start (`Muted until <time>`, the
##                  strip `You can't chat until <time>`; opens nothing); a join without it, or the time over, brings
##                  `Message` back; <time> is `22:57` the same day, `tomorrow 22:57` the next, `Dec 12, 22:57` later
##                  (the phone's local time); the input's line is never cut (its drawn width, V-2038).
## C-572 (C-530's V-1988 / V-2011): a bubble kept whole under the top bar and in from the sides, its tail under the
##   speaker; `Slow down · try again in 10s` on one line at 360 wide; a long name or line cut with … to its width.
## C-577 (C-572's V-2050 / V-2027 3): bubbles pushed under the top bar stand one under another in the order they came, 4
##   apart, clear of a bubble over another head, each line whole (a new line from one of them goes to the stack's foot);
##   a bubble over a head down by the bar keeps its tail tip 4 over the bar's row and, over the bar, over its shown lines.
## C-579 (C-577's V-2079 / V-2078 / V-2077): bubbles lifted up to that floor (heads low on the screen) stand one over
##   another, 4 apart, the newest on the floor, each line whole (a new line from one of them goes to the floor); a bubble
##   the stacking moves (up, or down from just under the top bar where it still had a tail) has no tail.
## C-588 (C-579's V-2090 / V-2094): bubbles over heads in the open stand clear of one another in the order they came, 4
##   apart: the newest where place() put it with its tail, the earlier ones up from it, no tail once moved (a new line from
##   one of them takes its place again); bubbles not over one another stay put with their tails; one with no room up
##   there goes down under the newer one instead.
## SEN-C-581: a Block from the private chat (peer -1, the handle) takes that person's bubble, not the player's own; the
##   server's `chat_mute` locks the pill mid-session and unlocks it (until 0), told to the friends service; the mute told
##   by the chat page (the service's `muted`) locks the pill at once, its words as ever.
## SEN-C-590: a join with `muted_until` 0 (lifted while away) lets the friends service off too; one without it keeps it.
## SEN-C-656: the first Message's terms card (the real gate on a scripted server) over the safety layer takes the phone
##   button away, `Not now` whole; Not now and Continue bring it back with its dot as it was (typing keeps it away).
## C-845 (C-828's V-2948): while fishing the folded chip (on the phone layer, over the safety layer) steps aside under the
##   name card and the Report drawer opened from typing with real taps, a real tap where it stood types nothing; once
##   they close (Back) it is back and a real tap on it types again.
##   godot --headless --path . --script res://tests/dynamic_farm/test_room_chat.gd
var Chat: GDScript
var AgeGate: GDScript
var SafetyApi: GDScript
var ReportDrawer: GDScript
var age_record := ""

## The Terms gate as ParcelChatTerms is asked: ensure(layer) answers `agree` and counts; refused() noted.
class TermsStub extends RefCounted:
	var asked := 0
	var refusals := 0
	var agree := true
	var toast: ToastLayer
	func ensure(_layer: Control) -> bool:
		asked += 1
		await Engine.get_main_loop().process_frame
		return agree
	func refused() -> void: refusals += 1

## The scene's name tags as the chat layer asks them (C-577): one Control per peer where the test puts it.
class TagsStub extends Control:
	var tags := {}
	func put(peer: int, at: Vector2) -> void:
		var t: Control = tags.get(peer)
		if t == null:
			t = Control.new()
			t.size = Vector2(60, 18)
			add_child(t)
			tags[peer] = t
		t.position = at - Vector2(30, 0)
	func tag(peer: int) -> Control: return tags.get(peer)

## The safety API as the layer asks it: every Block kept, every report noted.
class ApiStub extends RefCounted:
	var reports: Array = []
	var blocks: Array = []
	func block(peer: int) -> bool:
		blocks.append(peer)
		return true
	func report(peer: int, reason: String, messages: Array = []) -> String:
		reports.append({"peer": peer, "reason": reason, "messages": messages})
		return "sent"

func _run() -> void:
	summary = "ROOM_CHAT"
	_clean()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	RoomOnline = load("res://modules/dynamic_farm/parcel_room_online.gd")
	Chat = load("res://modules/dynamic_farm/parcel_room_chat.gd")
	AgeGate = load("res://modules/dynamic_farm/age_gate.gd")
	SafetyApi = load("res://modules/dynamic_farm/parcel_safety_api.gd")
	ReportDrawer = load("res://scenes/dynamic_farm/report_drawer.gd")
	age_record = OS.get_user_data_dir().path_join("c530_age_%d.json" % OS.get_process_id())
	AgeGate.record_path = age_record
	root.size = Vector2i(root.get_visible_rect().size)
	await _unit_checks()
	await _api_checks()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	await _held_back(router)
	AgeGate.keep(true)
	var store := _flaky("chat")
	var pier := _open_pier(store)
	router.stack.append(pier)
	await _until_read(pier)
	_check(pier.chat != null and not pier.chat.bar.visible, "no room (the local stand-in): no chat bar")
	var room := RoomStub.new()
	var terms := TermsStub.new()
	pier.chat.terms = terms
	pier.attach_online(room)
	var api := ApiStub.new()
	pier.safety.api = api
	_check(room.chat_version == 1 and room.join_message().get("chat") == 1, "age page passed: the join names channel 1: %s" % [room.join_message()])
	await _bar(pier, room)
	await _typing(pier, room, terms)
	await _sending(pier, room)
	await _refusals(pier, room, terms)
	await _report(pier, room, api)
	await _block_and_layers(pier, room, api)
	await _muted_join(pier, room)
	await _follow_ups(pier, room)
	await _fishing_fold(pier, room)
	await _fold_under_safety(pier, room)
	root.remove_child(pier)
	router.stack.erase(pier)
	pier.free()
	DirAccess.remove_absolute(age_record)
	_finish(router, real_router)

func _unit_checks() -> void:
	var o := P0Online.new()
	o.epoch = 3
	var sent: Array = []
	o.transport = func(m: Dictionary) -> void: sent.append(m)
	_check(not o.join_message().has("chat") and not o.say_line("hi", 1) and sent.is_empty(), "no channel named: none in the join, nothing said")
	o.chat_version = 1
	_check(o.join_message().get("chat") == 1, "the join names the channel's version")
	_check(o.say_line("hi there", 7) and sent == [{"t": "say", "epoch": 3, "text": "hi there", "nonce": 7}], "a line goes as say: %s" % [sent])
	var long := "频".repeat(200)
	var wire := JSON.stringify({"t": "say", "epoch": 3, "text": long, "nonce": 99})
	_check(not wire.contains("\\u") and wire.to_utf8_buffer().size() < 1024, "200 Chinese characters go unescaped, under 1 KB (%d bytes)" % wire.to_utf8_buffer().size())
	o.epoch = 0
	_check(not o.say_line("hi", 8), "not joined: nothing said")
	o.free()
	_check(Chat.clock_text(0).length() == 5 and Chat.clock_text(0)[2] == ":", "the muted time is the phone's HH:MM: %s" % Chat.clock_text(0))
	# C-572: a long line cut by halving keeps the longest start that fits with the …
	var font := UiKit.font(&"bold")
	var words := "the water looks calm today, good for trout and carp ".repeat(4)
	var cut: String = Chat._cut(words, font, 12, 150.0)
	var one_more := words.substr(0, cut.length()).strip_edges(false, true)
	_check(cut.ends_with("…") and font.get_string_size(cut, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x <= 150.0
		and words.begins_with(cut.trim_suffix("…"))
		and font.get_string_size(words.substr(0, one_more.length() + 1) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > 150.0,
		"a long line is cut with … to the width, as long as fits: %s" % cut)
	_check(Chat._cut("short", font, 12, 150.0) == "short" and Chat._cut("abcdef", font, 12, 1.0) == "a…", "a short line whole; nothing fits: one letter and …")
	_font_checks()
	await _bubble_checks()
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60000
	var noon := 1796731200000 - bias   # 2026-12-08 12:00 local
	_check(ReportDrawer.time_text(noon + 8 * 60000, noon + 3600000) == "12:08", "today's line: its time (%s)" % ReportDrawer.time_text(noon + 8 * 60000, noon + 3600000))
	_check(ReportDrawer.time_text(noon - 86400000, noon) == "Yesterday" and ReportDrawer.time_text(noon - 6 * 86400000, noon) == "Dec 2",
		"yesterday's: `Yesterday`; older: `Dec 2`")
	var late := noon + (10 * 60 + 57) * 60000   # 22:57 local, 2026-12-08
	_check(Chat.until_text(late, noon) == "22:57" and Chat.until_text(late + 86400000, noon) == "tomorrow 22:57"
		and Chat.until_text(late + 4 * 86400000, noon) == "Dec 12, 22:57",
		"a mute's end: `22:57`, `tomorrow 22:57`, `Dec 12, 22:57` (%s / %s / %s)" % [Chat.until_text(late, noon),
		Chat.until_text(late + 86400000, noon), Chat.until_text(late + 4 * 86400000, noon)])
	var before_midnight := noon + (11 * 60 + 59) * 60000   # 23:59
	_check(Chat.until_text(before_midnight + 31 * 60000, before_midnight) == "tomorrow 00:30"
		and Chat.until_text(noon + 24 * 3600000, noon + 3600000) == "tomorrow 12:00"
		and Chat.until_text(noon + 2 * 86400000 - 60000, before_midnight) == "Dec 10, 11:59",
		"by the calendar day, not 24 hours: `tomorrow 00:30`, `tomorrow 12:00`, `Dec 10, 11:59`")

## C-741: Chinese and full-width punctuation (，。？！：) Nunito lacks: the one ChatFont of private chat, every character
## drawn by the bundled Noto Sans SC behind Nunito, not the system's font; English stays Nunito alone.
const FULL_WIDTH := "，。？！：；（）「」、"
func _font_checks() -> void:
	var ChatFont: GDScript = Chat.ChatFont
	var nunito := UiKit.font(&"bold")
	var lacking := Array(FULL_WIDTH.split("")).filter(func(c: String) -> bool: return not nunito.has_char(c.unicode_at(0)))
	_check(lacking.size() == FULL_WIDTH.length(), "Nunito alone lacks the full-width punctuation (%s)" % ["".join(lacking)])
	for w in [&"bold", &"extrabold"]:
		var f: Font = ChatFont.text_font("你好" + FULL_WIDTH, w)
		_check(f != null and Array(FULL_WIDTH.split("")).all(func(c: String) -> bool: return f.has_char(c.unicode_at(0))) and f.has_char("你".unicode_at(0)),
			"%s: a line of them has a glyph for each (Noto Sans SC behind Nunito)" % w)
		_check(ChatFont.text_font("？", w) != null and ChatFont.text_font("See you!", w) == null and ChatFont.text_font("🎣", w) == null,
			"%s: a lone ？ takes it too; English and emoji-only Nunito alone" % w)
	var private_chat: GDScript = load("res://scenes/dynamic_farm/chat_page.gd")
	_check(private_chat.ChatFont == ChatFont and Chat.Strip.ChatFont == ChatFont, "private chat, the strip and the public screen: one ChatFont")

## C-741: a line of Chinese and full-width punctuation said in the room: every character has a glyph on the typing screen,
## on the public screen and in the bubble over the head; the name and English lines keep Nunito alone.
func _full_width(chat: Control, room: RoomStub) -> void:
	var words := "钓到了吗？好，走！时间：今天。"
	_said(room, 2, words)
	await _frames(3)
	var has_all := func(f: Font) -> bool:
		return f != null and Array(words.split("")).all(func(c: String) -> bool: return f.has_char(c.unicode_at(0)))
	var chip: Control = chat.typing_row(int(chat.lines.back().key))
	var text: RichTextLabel = chip.find_child("Text", true, false) if chip else null
	_check(text != null and text.get_parsed_text() == "Mia " + words and has_all.call(text.get_theme_font(&"normal_font"))
		and text.get_theme_font(&"bold_font") == UiKit.font(&"extrabold"), "the typing screen's line: a glyph for every character, the name Nunito alone")
	var english: RichTextLabel = chat.typing_row(int(chat.lines[0].key)).find_child("Text", true, false)
	_check(english.get_theme_font(&"normal_font") == UiKit.font(&"bold"), "an English line: Nunito alone, as before")
	var bar_chip: Control = chat._chip(chat.lines.back(), 236.0, false)
	var bar_line: RichTextLabel = bar_chip.find_child("Text", true, false)
	_check(bar_line.get_parsed_text() == "Mia " + words and has_all.call(bar_line.get_theme_font(&"normal_font")),
		"the public screen's line: a glyph for every character")
	bar_chip.free()
	var b: Control = chat.bubble(2)
	_check(b != null and has_all.call(b.label.get_theme_font(&"font")), "the bubble over the head: a glyph for every character")
	chat.field.text = "好？"
	chat.field.text_changed.emit(chat.field.text)
	_check(chat.field.get_theme_font(&"font").has_char("？".unicode_at(0)), "the field typed in: ？ has its glyph")
	chat.field.text = ""
	chat.field.text_changed.emit("")
	_check(chat.field.get_theme_font(&"font") == UiKit.font(&"bold"), "the field emptied: Nunito alone again")

## C-572 (V-1988 S1): a bubble near the screen's top or right stays whole under the top bar and in from the edges, its tail
## still under the speaker; pushed down past a head under the top bar, no tail; in the open, as before.
func _bubble_checks() -> void:
	var b: Control = Chat.Bubble.new("the water looks calm today")
	root.add_child(b)
	var room := Rect2(12, 92, 336, 520)
	b.place(Vector2(180, 400), room)
	_check(absf(b.position.x + b.size.x * 0.5 - 180.0) <= 0.5 and is_equal_approx(b.position.y + b.size.y + 6.0, 400.0)
		and absf(b.tail_x - b.size.x * 0.5) <= 0.5, "in the open: centred over the speaker, the tail in its middle (%s)" % b.get_rect())
	b.place(Vector2(352, 300), room)
	_check(room.encloses(b.get_rect()) and is_equal_approx(b.get_rect().end.x, room.end.x) and b.tail_x > b.size.x * 0.5
		and b.tail_x <= b.size.x - 12.0 - 6.0, "by the right edge: inside, the tail moved toward the speaker (%s, tail %s)" % [b.get_rect(), b.tail_x])
	b.place(Vector2(40, 110), room)
	_check(room.encloses(b.get_rect()) and is_equal_approx(b.position.y, 92.0) and b.tail_x < 0.0,
		"a head under the top bar: the bubble under it, inside, no tail (%s)" % b.get_rect())
	b.place(Vector2(5, 96 + b.size.y + 6.0), room)
	_check(room.encloses(b.get_rect()) and is_equal_approx(b.tail_x, 18.0), "by the left edge: the tail clear of the corner (%s)" % b.tail_x)
	b.free()
	# a line that wraps shows its two lines (Godot's Label left the second blank at C12B's -1 line spacing), a third cut
	for t in ["anyone selling bait? I'll trade carp", "the water looks calm today, good for trout and carp and more words again"]:
		b = Chat.Bubble.new(t)
		b.theme = UiKit.theme()
		root.add_child(b)
		b.place(Vector2(180, 400), room)
		await process_frame
		_check(b.label.get_visible_line_count() == 2 and b.label.get_line_count() >= 2, "a wrapped line shows two lines (%d of %d)" % [b.label.get_visible_line_count(), b.label.get_line_count()])
		_check(is_equal_approx(b.size.y, 45.0), "an English bubble two lines high as before (%s)" % b.size)
		b.free()
	# C-746: Chinese with full-width punctuation over two lines shows both whole (Noto Sans SC's taller line left room for
	# one and an …); one too long for two still two and an …
	for t in ["钓到了吗？好，走！时间：今天。", "钓到了吗？好，走！时间：今天。我们去北边的码头，带上鱼竿和鱼饵。"]:
		b = Chat.Bubble.new(t)
		b.theme = UiKit.theme()
		root.add_child(b)
		b.place(Vector2(180, 400), room)
		await process_frame
		var short: bool = t.length() < 20
		_check(b.label.get_visible_line_count() == 2 and (b.label.get_line_count() == 2 if short else b.label.get_line_count() > 2),
			"Chinese over two lines: both shown (%d of %d): %s" % [b.label.get_visible_line_count(), b.label.get_line_count(), t])
		b.free()
	await _stack_checks()

## C-577 (V-2050): three name tags under the top bar speak at once: their bubbles, pushed down, stand one under another in
## the order they came, 4 apart, each whole and none over another or over a bubble standing over a lower head; one of
## them speaking again goes to the foot; a head down by the bar's row: the bubble (its tail) stays 4 over the row.
func _stack_checks() -> void:
	var chat: Control = Chat.new()
	chat.theme = UiKit.theme()
	root.add_child(chat)
	chat.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	chat.size = Vector2(360, 780)
	chat.top_limit = 92.0
	var o := P0Online.new()
	for peer in [2, 3, 4, 5, 6]: o.members[peer] = {"id": peer}
	chat.online = o
	var tags := TagsStub.new()
	chat.add_child(tags)
	chat.tags = tags
	tags.put(2, Vector2(150, 96))
	tags.put(3, Vector2(180, 100))
	tags.put(4, Vector2(210, 94))
	tags.put(5, Vector2(180, 215))
	chat.show_bubble(2, "anyone selling bait?")
	chat.show_bubble(3, "the water looks calm today, good for trout and carp")
	chat.show_bubble(4, "morning all")
	chat.show_bubble(5, "over here")
	await _frames(3)
	var bs: Array = [chat.bubble(2), chat.bubble(3), chat.bubble(4)]
	var low: Control = chat.bubble(5)
	var rects: Array = bs.map(func(b: Control) -> Rect2: return b.get_rect())
	_check(bs.all(func(b: Control) -> bool: return b.visible and b.pushed and b.tail_x < 0.0) and not low.pushed and low.tail_x >= 0.0,
		"three heads under the top bar: their bubbles pushed down, no tails; the lower head's over it with its tail")
	_check(is_equal_approx(rects[0].position.y, 92.0) and is_equal_approx(rects[1].position.y, rects[0].end.y + 4.0)
		and rects[2].position.y >= rects[1].end.y + 4.0,
		"in the order they came, from under the top bar, 4 apart: %s" % [rects])
	var all: Array = rects + [low.get_rect()]
	var clear := true
	for i in all.size():
		for j in range(i + 1, all.size()):
			if (all[i] as Rect2).intersects(all[j]): clear = false
	_check(clear and is_equal_approx(rects[2].position.y, low.get_rect().end.y + 6.0 + 4.0),
		"none over another, the third 4 under the tail tip of the bubble over the lower head (%s)" % [all])
	_check(bs[1].label.get_visible_line_count() == 2 and bs[1].label.get_line_count() == 2 and bs.all(func(b: Control) -> bool: return chat.bubble_bounds().encloses(b.get_rect())),
		"each line whole (the two-line one: %d of %d), all inside the bounds" % [bs[1].label.get_visible_line_count(), bs[1].label.get_line_count()])
	chat.show_bubble(2, "found some")
	await _frames(2)
	_check(chat.bubble(2).position.y > chat.bubble(4).position.y and is_equal_approx(chat.bubble(3).position.y, 92.0),
		"one of them again: their new bubble at the stack's foot, the others up (%s / %s / %s)" % [chat.bubble(2).get_rect(), chat.bubble(3).get_rect(), chat.bubble(4).get_rect()])
	tags.put(6, Vector2(300, 760))
	chat.show_bubble(6, "down here")
	await _frames(2)
	var foot: Control = chat.bubble(6)
	var row: float = chat.bar_row_top()
	_check(foot.visible and foot.get_rect().end.y + 6.0 + 4.0 <= row + 0.5 and foot.tail_x >= 0.0,
		"a head down by the bar: the bubble's tail tip 4 over the bar's row (%s, row %s)" % [foot.get_rect(), row])
	chat.free()
	o.free()
	await _lift_checks()

## C-579 (V-2079 / V-2078): three heads low on the screen speak at once: their bubbles, lifted up to the floor, stand one
## over another, the newest on the floor, 4 apart, each whole, none over another; only the newest (where place() put it)
## keeps its tail; one of them speaking again goes to the floor. V-2077: a bubble pushed less than its tail's height (so
## with a tail) and moved down by the stacking loses its tail.
func _lift_checks() -> void:
	var chat: Control = Chat.new()
	chat.theme = UiKit.theme()
	root.add_child(chat)
	chat.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	chat.size = Vector2(360, 780)
	chat.top_limit = 92.0
	var o := P0Online.new()
	for peer in [2, 3, 4, 5, 6]: o.members[peer] = {"id": peer}
	chat.online = o
	var tags := TagsStub.new()
	chat.add_child(tags)
	chat.tags = tags
	tags.put(2, Vector2(190, 740))
	tags.put(3, Vector2(215, 770))
	tags.put(4, Vector2(240, 755))
	chat.show_bubble(2, "brb getting snacks")
	chat.show_bubble(3, "the water looks calm today, good for trout and carp")
	chat.show_bubble(4, "nice catch")
	await _frames(3)
	var bs: Array = [chat.bubble(2), chat.bubble(3), chat.bubble(4)]
	var rects: Array = bs.map(func(b: Control) -> Rect2: return b.get_rect())
	var floor_y: float = bs[2].floor_in(chat.bubble_bounds(), chat.bar_lines_zone())
	_check(bs.all(func(b: Control) -> bool: return b.visible and b.lifted and not b.pushed),
		"three heads low on the screen: their bubbles lifted up to the floor")
	_check(is_equal_approx(rects[2].end.y, floor_y) and is_equal_approx(rects[1].end.y + 4.0, rects[2].position.y)
		and is_equal_approx(rects[0].end.y + 4.0, rects[1].position.y),
		"newest on the floor (%s), the earlier ones up from it in turn, 4 apart: %s" % [floor_y, rects])
	var clear := true
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if (rects[i] as Rect2).intersects(rects[j]): clear = false
	_check(clear and bs[2].tail_x >= 0.0 and bs[1].tail_x < 0.0 and bs[0].tail_x < 0.0,
		"none over another; the newest keeps its tail, the two moved up have none (%s / %s / %s)" % [bs[0].tail_x, bs[1].tail_x, bs[2].tail_x])
	_check(bs[1].label.get_visible_line_count() == 2 and bs[1].label.get_line_count() == 2 and bs[0].label.get_visible_line_count() == 1
		and bs.all(func(b: Control) -> bool: return chat.bubble_bounds().encloses(b.get_rect())),
		"each line whole (`brb getting snacks` one line, the long one %d of %d), all inside the bounds" % [bs[1].label.get_visible_line_count(), bs[1].label.get_line_count()])
	chat.show_bubble(2, "back")
	await _frames(2)
	var again: Control = chat.bubble(2)
	_check(is_equal_approx(again.get_rect().end.y, again.floor_in(chat.bubble_bounds(), chat.bar_lines_zone())) and again.tail_x >= 0.0
		and chat.bubble(4).get_rect().end.y + 4.0 <= again.position.y + 0.5 and chat.bubble(3).get_rect().end.y + 4.0 <= chat.bubble(4).position.y + 0.5,
		"one of them again: their new bubble on the floor with its tail, the others up (%s / %s / %s)" % [chat.bubble(3).get_rect(), chat.bubble(4).get_rect(), again.get_rect()])
	# V-2077: under the top bar, one bubble at the top; another speaker whose bubble is pushed down less than the tail
	tags.put(5, Vector2(180, 96))
	chat.show_bubble(5, "hello")
	await _frames(2)
	var h: float = chat.bubble(5).size.y
	tags.put(6, Vector2(185, 92.0 + h + Chat.Bubble.TAIL + 3.0))
	chat.show_bubble(6, "hi")
	await _frames(2)
	var nudged: Control = chat.bubble(6)
	_check(nudged.pushed and is_equal_approx(nudged.position.y, chat.bubble(5).get_rect().end.y + 4.0) and nudged.tail_x < 0.0,
		"pushed by less than its tail and moved down by the stacking: no tail (%s, tail %s)" % [nudged.get_rect(), nudged.tail_x])
	chat.free()
	o.free()
	await _over_checks()

## C-588 (C-579's V-2090 / V-2094): three name tags close together in the open speak at once: their bubbles stand one over
## another, the newest where place() put it with its tail, the earlier ones up from it in turn, 4 apart, each whole, none
## over another, no tail once moved; one of them speaking again takes the place over their head; bubbles over heads apart
## from them stay put with their tails; under the top bar with no room up, an earlier one goes down under the newer one.
func _over_checks() -> void:
	var chat: Control = Chat.new()
	chat.theme = UiKit.theme()
	root.add_child(chat)
	chat.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	chat.size = Vector2(360, 780)
	chat.top_limit = 92.0
	var o := P0Online.new()
	for peer in [2, 3, 4, 5, 6, 7, 8]: o.members[peer] = {"id": peer}
	chat.online = o
	var tags := TagsStub.new()
	chat.add_child(tags)
	chat.tags = tags
	tags.put(2, Vector2(170, 400))
	tags.put(3, Vector2(190, 412))
	tags.put(4, Vector2(210, 405))
	tags.put(5, Vector2(70, 600))
	tags.put(6, Vector2(290, 600))
	chat.show_bubble(2, "anyone selling bait?")
	chat.show_bubble(3, "the water looks calm today, good for trout and carp")
	chat.show_bubble(4, "nice catch")
	chat.show_bubble(5, "hey")
	chat.show_bubble(6, "over here")
	await _frames(3)
	var bs: Array = [chat.bubble(2), chat.bubble(3), chat.bubble(4)]
	var rects: Array = bs.map(func(b: Control) -> Rect2: return b.get_rect())
	_check(bs.all(func(b: Control) -> bool: return b.visible and not b.pushed and not b.lifted),
		"three name tags close together in the open: their bubbles neither pushed nor lifted")
	_check(is_equal_approx(rects[2].end.y + 6.0, 405.0 - 6.0) and absf(rects[2].get_center().x - 210.0) <= 0.5 and bs[2].tail_x >= 0.0,
		"the newest where place() put it, over its speaker, with its tail (%s, tail %s)" % [rects[2], bs[2].tail_x])
	_check(is_equal_approx(rects[1].end.y + 4.0, rects[2].position.y) and is_equal_approx(rects[0].end.y + 4.0, rects[1].position.y),
		"the earlier ones up from it in turn, 4 apart: %s" % [rects])
	var all: Array = rects + [chat.bubble(5).get_rect(), chat.bubble(6).get_rect()]
	var clear := true
	for i in all.size():
		for j in range(i + 1, all.size()):
			if (all[i] as Rect2).intersects(all[j]): clear = false
	_check(clear and bs[1].tail_x < 0.0 and bs[0].tail_x < 0.0 and _tails_clear(bs + [chat.bubble(5), chat.bubble(6)]),
		"none over another, 4 clear with the tails; the two moved up have no tail (%s / %s)" % [bs[0].tail_x, bs[1].tail_x])
	_check(bs[1].label.get_visible_line_count() == 2 and bs[1].label.get_line_count() == 2 and bs[0].label.get_visible_line_count() == 1
		and bs.all(func(b: Control) -> bool: return chat.bubble_bounds().encloses(b.get_rect())),
		"each line whole (the long one %d of %d), all inside the bounds" % [bs[1].label.get_visible_line_count(), bs[1].label.get_line_count()])
	var apart: Array = [chat.bubble(5), chat.bubble(6)]
	_check(apart.all(func(b: Control) -> bool: return is_equal_approx(b.get_rect().end.y + 6.0, 600.0 - 6.0) and b.tail_x >= 0.0),
		"bubbles over heads apart from the others stay put with their tails (%s / %s)" % [apart[0].get_rect(), apart[1].get_rect()])
	chat.show_bubble(2, "back")
	await _frames(2)
	var again: Control = chat.bubble(2)
	_check(is_equal_approx(again.get_rect().end.y + 6.0, 400.0 - 6.0) and again.tail_x >= 0.0
		and chat.bubble(4).get_rect().end.y + 4.0 <= again.position.y + 0.5 and chat.bubble(3).get_rect().end.y + 4.0 <= chat.bubble(4).position.y + 0.5
		and chat.bubble(4).tail_x < 0.0,
		"one of them again: their new bubble over their head with its tail, the others up (%s / %s / %s)" % [chat.bubble(3).get_rect(), chat.bubble(4).get_rect(), again.get_rect()])
	# no room up under the top bar: the earlier one goes down under the newer one
	tags.put(7, Vector2(180, 134))
	chat.show_bubble(7, "hello")
	await _frames(2)
	var h: float = chat.bubble(7).size.y
	var top7 := 134.0 - 12.0 - h
	tags.put(8, Vector2(185, 142))
	chat.show_bubble(8, "hi")
	await _frames(2)
	var early: Control = chat.bubble(7)
	var late: Control = chat.bubble(8)
	_check(top7 >= 92.0 and not early.pushed and not late.pushed and is_equal_approx(late.get_rect().end.y + 6.0, 142.0 - 6.0) and late.tail_x >= 0.0
		and is_equal_approx(early.position.y, late.get_rect().end.y + 6.0 + 4.0) and early.tail_x < 0.0,
		"no room up under the top bar: the newer one in place with its tail, the earlier one down under it, 4 under the tail's tip, no tail (%s / %s)" % [early.get_rect(), late.get_rect()])
	chat.free()
	o.free()
	await _tail_checks()

## C-588 V-2120 (V-2118, attachment-6153): the newest bubble in place with its tail, an earlier one standing just under it,
## its rect 5 below the newest's (clear of the rect, not of the 6 high tail): the earlier one goes up over the newest, no
## tail; every tail's tip at least 4 over any bubble under it.
func _tail_checks() -> void:
	var chat: Control = Chat.new()
	chat.theme = UiKit.theme()
	root.add_child(chat)
	chat.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	chat.size = Vector2(360, 780)
	chat.top_limit = 92.0
	var o := P0Online.new()
	for peer in [2, 3, 4]: o.members[peer] = {"id": peer}
	chat.online = o
	var tags := TagsStub.new()
	chat.add_child(tags)
	chat.tags = tags
	tags.put(2, Vector2(180, 600))
	chat.show_bubble(2, "see you at the square later")
	await _frames(2)
	var h: float = chat.bubble(2).size.y
	# the newest's foot at 300 - 12 = 288, its tail's tip at 294; the earlier one's top at 288 + 5 = 293
	tags.put(2, Vector2(175, 288.0 + 5.0 + 12.0 + h))
	tags.put(3, Vector2(185, 300))
	chat.show_bubble(3, "hi everyone! anyone fishing at the pier today?")
	await _frames(3)
	var early: Control = chat.bubble(2)
	var late: Control = chat.bubble(3)
	_check(late.tail_x >= 0.0 and is_equal_approx(late.get_rect().end.y, 288.0) and early.tail_x < 0.0
		and is_equal_approx(early.get_rect().end.y + 4.0, late.position.y),
		"rects 5 apart but the newest's tail over the earlier one: the earlier one goes up over the newest, no tail (%s / %s)" % [early.get_rect(), late.get_rect()])
	tags.put(4, Vector2(190, 288.0 + 6.0 + 4.0 + 12.0 + h))
	chat.show_bubble(4, "ok")
	await _frames(2)
	_check(_tails_clear([chat.bubble(2), chat.bubble(3), chat.bubble(4)]),
		"every bubble 4 clear of the others, their tails to the tip included (%s / %s / %s)" % [chat.bubble(2).get_rect(), chat.bubble(3).get_rect(), chat.bubble(4).get_rect()])
	chat.free()
	o.free()

## No two of `bs` (their tails to the tip included) closer than 4.
func _tails_clear(bs: Array) -> bool:
	var rs: Array = []
	for b in bs:
		var r: Rect2 = (b as Control).get_rect()
		if b.tail_x >= 0.0: r.size.y += Chat.Bubble.TAIL
		rs.append(r.grow(2.0))
	for i in rs.size():
		for j in range(i + 1, rs.size()):
			if (rs[i] as Rect2).intersects(rs[j]): return false
	return true

## The safety API: messages go with a report; offensive_message refused as SCHEMA goes again as harassment.
func _api_checks() -> void:
	var a: RefCounted = SafetyApi.new()
	var calls: Array = []
	a.request = func(method: String, path: String, body) -> Dictionary:
		calls.append([method, path, body])
		if body is Dictionary and body.get("reason") == "offensive_message": return {"ok": false, "json": {"ok": false, "code": "SCHEMA"}}
		return {"ok": true, "json": {"ok": true, "already": false}}
	_check(await a.report(4, "harassment", [11, 12]) == "sent" and calls[0] == ["POST", "/parcels/online/report", {"peer": 4, "reason": "harassment", "messages": [11, 12]}],
		"a chat report carries the lines' ids: %s" % [calls])
	calls.clear()
	_check(await a.report(4, "offensive_message", [11]) == "sent" and calls.size() == 2 and calls[1][2] == {"peer": 4, "reason": "harassment", "messages": [11]},
		"Offensive chat refused (the friends switch off): sent again as harassment with the lines: %s" % [calls])
	calls.clear()
	_check(await a.report(4, "other") == "sent" and calls[0][2] == {"peer": 4, "reason": "other"}, "a report without lines is as before")

## A phone that kept a no on the age page: no channel named, no bar, even in a room that has one.
func _held_back(router: Router) -> void:
	AgeGate.keep(false)
	var store := _flaky("held")
	var pier := _open_pier(store)
	router.stack.append(pier)
	await _until_read(pier)
	var room := RoomStub.new()
	pier.attach_online(room)
	_check(room.chat_version == 0 and not room.join_message().has("chat"), "held back by the age page: the join names no channel")
	room.say({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12, "rejoined": false, "self": 1, "epoch": 1})
	room.say({"t": "roster", "count": 1, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"}]})
	await _frames(3)
	_check(not pier.chat.bar.visible, "held back: no chat bar")
	root.remove_child(pier)
	router.stack.erase(pier)
	pier.free()

func _frames(n: int) -> void:
	for i in n: await process_frame

func _join(pier: Node3D, room: RoomStub, layer := 1, rejoined := false, chat := true, extra := {}) -> void:
	var m := {"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": layer, "capacity": 12, "rejoined": rejoined,
		"self": 1, "epoch": 1, "chat": chat, "spawn": [pier.actor.position.x, pier.actor.position.z]}
	m.merge(extra)
	room.say(m)
	room.say({"t": "roster", "count": 3, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"}, {"id": 2, "player": "bbbb0000", "name": "Mia"},
		{"id": 3, "player": "cccc0000", "name": "Sunflower_Fisher_2026"}]})

var _msg := 100
func _said(room: RoomStub, id: int, text: String) -> int:
	_msg += 1
	room.say({"t": "said", "epoch": 1, "id": id, "msg": _msg, "text": text, "at": int(Time.get_unix_time_from_system() * 1000.0)})
	return _msg

func _bar(pier: Node3D, room: RoomStub) -> void:
	var chat: Control = pier.chat
	_join(pier, room, 1, false, false)
	await _frames(3)
	_check(not chat.bar.visible, "a room without a channel (joined.chat false): no dock")
	_join(pier, room)
	var mia := _deck(pier, 1.4)
	var leo := _deck(pier, -1.4)
	var frame := func() -> void: room._frame(_frame(1, [{"id": 1, "x": pier.actor.position.x, "z": pier.actor.position.z}, {"id": 2, "x": mia.x, "z": mia.z}, {"id": 3, "x": leo.x, "z": leo.z}]))
	await _until(func() -> bool: return _tag_of(pier, 2) == "Mia", 3.0, frame)
	_check(chat.bar.visible and chat.lines.is_empty() and chat.feed_lines().is_empty(), "joined to a room with a channel: the dock, no lines (nothing drawn)")
	var view: Vector2 = chat.size
	var pill: Rect2 = chat.pill_rect()
	var foot: float = view.y - chat.safe_bottom - UiTokens.SIZE_QUICK_BAR_BOTTOM - UiTokens.SIZE_QUICK_BAR_H - 8
	_check(is_equal_approx(pill.size.x, 180.0) and is_equal_approx(pill.size.y, 34.0) and is_equal_approx(pill.position.x, 10.0)
		and is_equal_approx(pill.end.y, foot), "C-828 §1: the input 180 × 34, 10 from the left, its foot 8 over the quick bar's top: %s (foot %s)" % [pill, foot])
	_check(is_equal_approx(chat.row_rect().end.x, 236.0) and is_equal_approx(chat.mic_rect().position.x, pill.end.x + 6.0)
		and is_equal_approx(chat.mic_rect().get_center().y, pill.get_center().y) and is_equal_approx(chat.mic_rect().size.x, 40.0),
		"the mic disc Ø40 6 right of the input, centred on it, the row ending at 236: %s" % [chat.mic_rect()])
	_check((chat.pill_text as Label).text.replace("\n", " ") == "Message", "the input says Message")
	pier.farm["bag"] = {"bait_worm": 2}
	pier._refresh_bait()
	await _frames(2)
	var bait: Rect2 = pier._bait_key.get_global_rect()
	_check(pier._bait_key.visible and not bait.intersects(chat.row_rect()) and is_equal_approx(bait.get_center().y, pill.get_center().y)
		and absf(bait.get_center().x - (264.0 + UiTokens.SIZE_HUD_SIDE_BUTTON * 0.5)) < 1.0,
		"the bait chip on the row, right of the mic key where it stood (x 264): %s / %s" % [bait, chat.row_rect()])
	_check(pier._top.get_child_count() == 4 and pier._top.get_children().map(func(c): return String(c.name)) == ["Back", "PeopleSlot", "Place", "EnergySlot"],
		"no key added to the top bar: %s" % [pier._top.get_children().map(func(c): return String(c.name))])
	_said(room, 2, "anyone selling bait?")
	_said(room, 3, "jasmine has some at the post")
	_said(room, 2, "morning all")
	_said(room, 3, "[b]ok[/b]")
	await _frames(3)
	var shown: Array = chat.feed_lines()
	_check(shown.size() == 4, "the public screen shows the latest lines that stand whole in it (%d: %s)" % [shown.size(), shown.map(func(c: Control) -> Rect2: return c.get_rect())])
	var first: String = (shown[0].find_child("Text", true, false) as RichTextLabel).get_parsed_text()
	var last: String = (shown[3].find_child("Text", true, false) as RichTextLabel).get_parsed_text()
	_check(first.begins_with("Mia anyone") and last == "Sunflower_Fisher_2026 [b]ok[/b]",
		"each line: the name then the words, never read as markup: %s / %s" % [first, last])
	_check(shown.all(func(c: Control) -> bool: return c.mouse_filter == Control.MOUSE_FILTER_IGNORE) and is_equal_approx((shown[0] as Control).size.y, 24.0)
		and is_equal_approx((shown[2] as Control).size.y, 24.0), "one-line lines 24 high, taking no touch (%s)" % [shown.map(func(c: Control) -> float: return c.size.y)])
	var two: RichTextLabel = shown[1].find_child("Text", true, false)
	_check((shown[1] as Control).size.y > 36.0 and (shown[1] as Control).size.y <= 44.0 and (shown[1] as Control).size.x <= 236.0
		and two.get_line_count() == 2 and two.get_parsed_text() == "Sunflower_Fisher_2026 jasmine has some at the post",
		"a long line in two lines within 236, whole (%s, %d lines)" % [(shown[1] as Control).size, two.get_line_count()])
	var foot_4: float = chat.bar.position.y + chat.feed.position.y + (shown[3] as Control).get_rect().end.y
	_check(is_equal_approx(chat.pill_rect().position.y - foot_4, 6.0) and is_equal_approx((shown[3] as Control).position.y - (shown[2] as Control).get_rect().end.y, 4.0),
		"the latest line's foot 6 over the input, the lines 4 apart (gap %s)" % [chat.pill_rect().position.y - foot_4])
	var tops: Array = shown.map(func(c: Control) -> float: return c.position.y)
	_check(shown.all(func(c: Control) -> bool: return c.position.y >= 0.0)
		and shown.all(func(c: Control) -> bool: return is_equal_approx(c.modulate.a, 0.55 if c.position.y < 26.0 else (0.85 if c.position.y < 52.0 else 1.0))),
		"the live-stream feel: lines near the screen's top at 55%% / 85%%, the rest whole (tops %s)" % [tops])
	var bubble: Control = chat.bubble(3)
	await _until(func() -> bool: return bubble != null and bubble.visible, 1.0, frame)
	var tag: Control = pier.player_tags.tag(3)
	_check(bubble != null and bubble.visible and tag != null and absf(bubble.position.y + bubble.size.y + 6.0 - (tag.position.y - 6.0)) < 1.5,
		"the line rises over its speaker's name tag (%s over %s)" % [bubble.get_rect() if bubble else null, tag.get_rect() if tag else null])
	# C-577 (V-2027 3): a head by the row, over the public screen in width: the bubble's tail tip 4 over its top line;
	# beside it: 4 over the row
	var zone: Rect2 = chat.bar_lines_zone()
	var lines_top: float = chat.bar.position.y + chat.feed.position.y + (shown[0] as Control).position.y
	var by: Control = Chat.Bubble.new("ok")
	by.theme = UiKit.theme()
	root.add_child(by)
	by.place(Vector2(100, chat.pill_rect().get_center().y), chat.bubble_bounds(), zone)
	_check(zone.has_area() and by.get_rect().end.y + 6.0 + 4.0 <= lines_top + 0.5 and by.tail_x >= 0.0,
		"over the screen: the bubble's tail tip 4 over its lines (%s, lines from %s)" % [by.get_rect(), lines_top])
	by.place(Vector2(chat.size.x - 40.0, chat.pill_rect().get_center().y), chat.bubble_bounds(), zone)
	_check(by.position.x >= zone.end.x and is_equal_approx(by.get_rect().end.y + 6.0 + 4.0, chat.pill_rect().position.y),
		"beside it: 4 over the row (%s, pill %s)" % [by.get_rect(), chat.pill_rect()])
	by.free()
	var bounds: Rect2 = chat.bubble_bounds()
	_check(is_equal_approx(bounds.position.y, chat.top_limit) and chat.top_limit >= pier._top.get_global_rect().end.y and is_equal_approx(bounds.position.x, 12.0)
		and is_equal_approx(bounds.end.x, chat.size.x - 12.0) and bounds.encloses(bubble.get_rect()),
		"bubbles stand under the top bar (%s), 12 in from the sides: %s in %s" % [pier._top.get_global_rect().end.y, bubble.get_rect(), bounds])
	# 8 s after the last line the screen goes quiet (60%), not away; the bubble goes after 4 s.
	var real: Callable = chat.ticks_ms
	var later := Time.get_ticks_msec() + 9000
	chat.ticks_ms = func() -> int: return later
	await _until(func() -> bool: return is_equal_approx(chat.feed.modulate.a, 0.6), 1.0)
	_check(chat.quiet() and is_equal_approx(chat.feed.modulate.a, 0.6) and chat.feed_lines().size() == 4 and chat.pill.is_visible_in_tree(),
		"8 s after the last line: the screen at 60%%, its lines still there (%s)" % chat.feed.modulate.a)
	chat.ticks_ms = real
	await _until(func() -> bool: return chat.bubble(3) == null, 5.0, frame)
	_check(chat.bubble(3) == null, "the bubble goes after 4 s")
	_said(room, 2, "back again")
	await _until(func() -> bool: return chat.feed.modulate.a > 0.99, 1.0)
	_check(chat.feed.modulate.a > 0.99 and not chat.quiet(), "a new line: the screen back to full")
	_said(room, 3, "one more")
	_said(room, 2, "and another")
	await _frames(2)
	var stand: Array = chat.feed_lines()
	var used := 0.0
	for c in stand: used += (c as Control).size.y
	used += 4.0 * (stand.size() - 1)
	_check(stand.size() < chat.lines.size() and (stand[0] as Control).position.y >= 0.0 and used <= 136.0 and used + 4.0 + 24.0 > 136.0,
		"more lines than room: the oldest go off the top rather than be cut (%d of %d, %s high)" % [stand.size(), chat.lines.size(), used])
	var five: Control = Chat.new()
	five.theme = UiKit.theme()
	root.add_child(five)
	five.online = P0Online.new()
	five.online.epoch = 1
	five.open = true
	for i in 7: five.lines.append({"key": i + 1, "msg": i + 1, "peer": 2, "handle": "", "name": "Leo", "text": "line %d" % i, "at": 0, "mine": false, "state": "sent", "nonce": 0})
	five._refresh_bar()
	_check(five.feed_lines().size() == 5, "five one-line lines stand in the screen, not more (%d)" % five.feed_lines().size())
	five.online.free()
	five.free()
	# A press on a line is the scene's (the joystick, LOCK-01): nothing of the dock takes it but the input and the mic key.
	_check(chat.mouse_filter == Control.MOUSE_FILTER_IGNORE and chat.bar.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and chat.feed.mouse_filter == Control.MOUSE_FILTER_IGNORE and chat.pill.mouse_filter == Control.MOUSE_FILTER_STOP,
		"the screen takes no touch, the input does")

func _tap(c: Control) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	c.gui_input.emit(down)
	if c.has_method("_gui_input"): c._gui_input(down)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	c.gui_input.emit(up)
	if c.has_method("_gui_input"): c._gui_input(up)

## C-828 (SEN-C-826 §2): the input types straight in, no drawer: the typing layer over the room (the strip on the keyboard,
## the screen 280 wide over it); a tap on the scene, Back and Esc end it, the words kept.
func _typing(pier: Node3D, room: RoomStub, terms: TermsStub) -> void:
	var chat: Control = pier.chat
	await _phone_under_terms(pier, terms)
	terms.agree = false
	_tap(chat.pill)
	await _frames(4)
	_check(terms.asked == 1 and not chat.typing, "the input asks the Terms first; Not now: nothing opens")
	terms.agree = true
	_tap(chat.pill)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(chat.typing and chat.typing_layer.get_parent() == pier.safety and pier.safety.stack.is_empty() and terms.asked == 2,
		"agreed: the typing layer over the room, no drawer in the stack")
	_check(not chat.bar.visible and chat.field.has_focus(), "typing: the row gives way, the field takes the keyboard")
	var strip: Rect2 = chat.strip.get_global_rect()
	var view: Vector2 = chat.size
	_check(is_equal_approx(strip.size.y, 64.0) and is_equal_approx(strip.size.x, view.x) and is_equal_approx(strip.end.y, view.y - chat.safe_bottom),
		"the strip 64 high across the screen at its foot (no keyboard on the desktop): %s" % [strip])
	chat.keyboard = func() -> float: return 300.0
	await _frames(3)
	strip = chat.strip.get_global_rect()
	var screen: Rect2 = chat.typing_scroll.get_global_rect()
	_check(is_equal_approx(strip.end.y, view.y - 300.0) and is_equal_approx(screen.end.y, strip.position.y - 8.0)
		and is_equal_approx(screen.size.x, 280.0) and screen.size.y <= 212.0 and is_equal_approx(screen.position.x, 10.0),
		"the keyboard up: the strip on it, the screen 8 over it, 280 wide, at most 212 high: %s / %s" % [strip, screen])
	_check(chat.typing_list.get_child_count() == chat.lines.size(), "every line kept is on the typing screen (%d)" % chat.typing_list.get_child_count())
	var chip0: Control = chat.typing_row(int(chat.lines[0].key))
	_check(chip0 != null and is_equal_approx((chip0.get_theme_stylebox(&"panel") as StyleBoxFlat).bg_color.a, 0.9),
		"its lines a darker glass (the scene's name tags do not show through, V-2913 ②)")
	var rows_before: int = chat.typing_list.get_child_count()
	_said(room, 3, "a line while typing")
	await _frames(2)
	_check(chat.typing_row(int(chat.lines[0].key)) == chip0 and is_instance_valid(chip0) and chat.typing_list.get_child_count() == rows_before + 1,
		"a new line adds its row at the foot; the others are kept, not built again")
	await _full_width(chat, room)
	_check(not pier._bait_key.visible, "the bait chip steps aside while typing")
	chat.field.text = "half a line"
	chat.field.text_changed.emit(chat.field.text)
	_check(pier.is_back_navigation_locked() and not chat.typing and pier.safety.stack.is_empty(), "Back ends typing, the pier stays")
	await _frames(1)
	_check(pier._bait_key.visible and chat.bar.visible and chat.draft == "half a line", "typing over: the row and the bait chip back, the words kept")
	_tap(chat.pill)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(terms.asked == 3 and chat.field.text == "half a line", "every open asks the gate (agreed: at once); the words still there")
	_tap(chat.catcher)
	await _frames(2)
	_check(not chat.typing and pier.safety.stack.is_empty(), "a tap on the scene ends typing (no scrim)")
	chat.keep_text("")
	# C-604: Enter on a computer's keyboard types as the pill does, the field taking the typing: W types, walks no one.
	Keys.tap(root, KEY_ENTER)
	await _until(func() -> bool: return chat.typing, 1.0)
	var field: LineEdit = chat.field
	_check(terms.asked == 4 and field.has_focus() and field.is_editing(), "Enter types in, the field focused")
	var at: Vector3 = pier.actor.position
	Keys.push(root, KEY_W, true)
	await _frames(6)
	Keys.push(root, KEY_W, false)
	_check(field.text == "w" and pier.actor.position.is_equal_approx(at) and chat.typing, "W in the field types `w` and walks no one (%s)" % field.text)
	field.text = ""
	# V-2154: Esc in the field is Back: typing ends (one layer), the pier stays.
	Keys.tap(root, KEY_ESCAPE)
	await _frames(2)
	_check(not chat.typing and pier.safety.stack.is_empty() and pier.is_inside_tree() and not pier._leaving and not field.has_focus(),
		"Esc in the field ends typing, the pier stays")
	Keys.tap(root, KEY_ENTER)
	await _until(func() -> bool: return chat.typing, 1.0)
	chat.field.release_focus()

## SEN-C-656 (C-598#147): the terms card goes straight over the safety layer (not its own holder), and the phone button
## on its layer over the HUD steps aside under it as while typing; back once the card is answered either way.
func _phone_under_terms(pier: Node3D, stub: TermsStub) -> void:
	var chat: Control = pier.chat
	var key: Control = pier.phone_key
	var agreed := [false]
	var api: RefCounted = (load("res://modules/dynamic_farm/parcel_chat_terms_api.gd") as GDScript).new()
	api.request = func(method: String, _path: String, body) -> Dictionary:
		await process_frame
		if method == "GET": return {"ok": true, "json": {"ok": true, "version": 1, "url": "", "agreed": agreed[0], "agreed_version": null, "agreed_at": null}}
		agreed[0] = true
		return {"ok": true, "json": {"ok": true, "version": int(body.version), "agreed_at": 1}}
	var gate: RefCounted = (load("res://modules/dynamic_farm/parcel_chat_terms.gd") as GDScript).new(api)
	chat.terms = gate
	await _frames(2)
	var badge: bool = key.button.badge
	_check(key.visible and not pier.safety.is_open(), "SEN-C-656: nothing open, the phone button shows")
	for answer in [false, true]:
		_tap(chat.pill)
		await _until(func() -> bool: return gate.card != null, 1.0)
		await _frames(2)
		var card: Control = gate.card
		_check(card != null and card.get_parent() == pier.safety and pier.safety.is_open() and not key.visible,
			"the terms card over the pier: no phone button (%s)" % ("Not now" if not answer else "Continue"))
		_check(card != null and card.cancel.is_visible_in_tree() and not card.cancel.disabled, "… `Not now` whole and live under it")
		if card == null: return
		if answer:
			card.consent.checked = true
			card.consent.toggled.emit(true)
			card.go.activated.emit()
			await _until(func() -> bool: return chat.typing, 1.0)
			await _frames(2)
			_check(gate.card == null and chat.typing and not key.visible, "Continue: typing, still no phone button")
			chat.end_typing()
		else:
			card.cancel.activated.emit()
		await _frames(3)
		_check(gate.card == null and not chat.typing and not pier.safety.is_open() and key.visible and key.button.badge == badge,
			"%s: the phone button back, its dot as it was" % ("Continue, then typing ended" if answer else "Not now"))
	chat.terms = stub

func _sending(pier: Node3D, room: RoomStub) -> void:
	var chat: Control = pier.chat
	room.sent.clear()
	var ime: Array = []   # C-525 (V-2035): what the system keyboard was told
	Chat.Strip.ime_sync = func(args: Array): ime.append([args[0], args[4], args.size()])
	chat.field.text = "  is the post busy?  "
	chat.field.text_changed.emit(chat.field.text)
	chat.field.grab_focus()
	_check(chat.send_key.armed, "words in the field: the send key on")
	chat.send_key.pressed.emit()
	var says := room.sent.filter(func(m): return m.t == "say")
	_check(says.size() == 1 and says[0].text == "is the post busy?" and says[0].epoch == 1, "the line goes to the room, trimmed: %s" % [says])
	_check(chat.field.text == "" and not chat.send_key.armed and chat.draft == "", "the field empties, the key off")
	_check(ime == [["", 0, 5]], "the keyboard is told the field is empty again, the caret alone and no selection end (V-2055) (%s)" % [ime])
	chat.keep_text("try again")
	_check(ime.back() == ["try again", 9, 5], "words handed back: the keyboard told them too")
	chat.field.release_focus()
	chat.keep_text("")
	_check(ime.size() == 2, "the field not typed in: the keyboard is not touched")
	Chat.Strip.ime_sync = Callable()
	_check(chat.field.keep_editing_on_text_submit, "return sends and keeps the keyboard for the next line (V-2055)")
	await _frames(2)
	var mine: Dictionary = chat.lines.back()
	var chip: Control = chat.typing_row(int(mine.key))
	_check(mine.state == "sending" and chip != null and is_equal_approx(chip.modulate.a, 0.6) and chip.find_child("Sending", true, false) != null,
		"sending: the line faded, with a clock")
	room.say({"t": "say_result", "nonce": says[0].nonce, "ok": true, "msg": 500})
	room.say({"t": "said", "epoch": 1, "id": 1, "msg": 500, "text": "is the post busy?", "at": 1})
	await _frames(2)
	_check(chat.lines.back().state == "sent" and chat.lines.filter(func(l): return l.mine).size() == 1, "the server's said: sent, one line")
	chip = chat.typing_row(int(chat.lines.back().key))
	_check((chip.find_child("Text", true, false) as RichTextLabel).get_parsed_text() == "You is the post busy?" and is_equal_approx(chip.modulate.a, 1.0),
		"the screen names the player `You`")
	await _until(func() -> bool: return chat.bubble(-1) != null and chat.bubble(-1).visible, 1.0)
	_check(chat.bubble(-1) != null and chat.bubble(-1).visible, "the player's own line over their head")
	# not in the room any more: Not sent, a tap sends it again
	chat.field.text = "hello?"
	chat.field.text_changed.emit(chat.field.text)
	chat.send_key.pressed.emit()
	var say: Dictionary = room.sent.back()
	room.say({"t": "say_result", "nonce": say.nonce, "ok": false, "code": "NOT_IN_ROOM"})
	await _frames(2)
	var failed: Dictionary = chat.lines.back()
	chip = chat.typing_row(int(failed.key))
	_check(failed.state == "failed" and chip.find_child("NotSent", true, false) != null and (chip.find_child("NotSent", true, false) as Label).text == "Not sent · tap to retry",
		"refused (NOT_IN_ROOM): `Not sent · tap to retry`")
	room.sent.clear()
	_tap(chip)
	await _frames(2)
	_check(room.sent.size() == 1 and room.sent[0].t == "say" and room.sent[0].text == "hello?" and chat.lines.back().state == "sending", "a tap sends it again")
	room.say({"t": "say_result", "nonce": room.sent[0].nonce, "ok": true, "msg": 501})
	room.say({"t": "said", "epoch": 1, "id": 1, "msg": 501, "text": "hello?", "at": 2})
	await _frames(2)
	# no answer at all: not sent after the wait
	chat.field.text = "anyone?"
	chat.field.text_changed.emit("anyone?")
	var real_wait: float = chat.SEND_WAIT_S
	chat.send_key.pressed.emit()
	await _until(func() -> bool: return chat.lines.back().state == "failed", real_wait + 2.0)
	_check(chat.lines.back().state == "failed", "no answer in %ds: not sent" % int(real_wait))
	# V-1967 1: the answer comes late after all: the same row is taken back by its nonce, no second line
	var late: Dictionary = room.sent.filter(func(m): return m.t == "say").back()
	var count: int = chat.lines.size()
	room.say({"t": "say_result", "nonce": late.nonce, "ok": true, "msg": 502})
	room.say({"t": "said", "epoch": 1, "id": 1, "msg": 502, "text": "anyone?", "at": 3})
	await _frames(2)
	_check(chat.lines.size() == count and chat.lines.back().state == "sent" and chat.lines.back().text == "anyone?"
		and chat.typing_row(int(chat.lines.back().key)).find_child("NotSent", true, false) == null,
		"a late answer takes the `Not sent` line back: one sent line, nothing to retry")
	# a late refusal of a line already marked `Not sent` leaves it so
	chat.field.text = "later?"
	chat.field.text_changed.emit("later?")
	chat.send_key.pressed.emit()
	var later_say: Dictionary = room.sent.filter(func(m): return m.t == "say").back()
	chat.lines.back().state = "failed"
	room.say({"t": "say_result", "nonce": later_say.nonce, "ok": false, "code": "ONLINE_UNAVAILABLE"})
	await _frames(2)
	_check(chat.lines.back().state == "failed" and chat.lines.size() == count + 1, "a late failure keeps it `Not sent`")
	chat.lines.pop_back()
	chat._refresh_typing()

func _refusals(pier: Node3D, room: RoomStub, terms: TermsStub) -> void:
	var chat: Control = pier.chat
	var count: int = chat.lines.size()
	for c in [["FILTERED", {}, "Can't send that · try rewording"], ["TOO_FAST", {"retry_after": 3}, "Slow down · try again in 3s"]]:
		chat.field.text = "buy gold at example dot com"
		chat.field.text_changed.emit(chat.field.text)
		chat.send_key.pressed.emit()
		var say: Dictionary = room.sent.back()
		var r := {"t": "say_result", "nonce": say.nonce, "ok": false, "code": c[0]}
		r.merge(c[1])
		room.say(r)
		await _frames(3)
		_check(chat.lines.size() == count and chat.field.text == "buy gold at example dot com" and chat.toast.current_text() == c[2],
			"%s: no line, the words kept, `%s` (%s)" % [c[0], c[2], chat.toast.current_text()])
	_check(chat.waiting_s() == 3 and not chat.send_key.armed and chat.send_key.wait == 3, "TOO_FAST: the send key counts down 3")
	# C-572 (V-1988 S5): on a 360 wide phone the sentence keeps one line, the card wider than R1's 232, inside the screen.
	chat.send_ready_at = 0
	chat.field.text = "buy gold at example dot com"
	chat.field.text_changed.emit(chat.field.text)
	chat.send_key.pressed.emit()
	room.say({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "TOO_FAST", "retry_after": 10})
	await _frames(3)
	var card: Control = chat.toast.label().get_parent().get_parent().get_parent()
	_check(chat.toast.current_text() == "Slow down · try again in 10s" and chat.toast.label().get_line_count() == 1
		and card.size.x > ToastLayer.WIDTH and card.get_global_rect().end.x <= chat.size.x - UiTokens.SPACE_PAGE + 0.5
		and card.get_global_rect().end.y <= chat.strip.get_global_rect().position.y + 0.5,
		"`Slow down · try again in 10s` on one line at %d wide, over the strip (%s)" % [int(chat.size.x), card.get_global_rect()])
	chat.send_ready_at = int(chat.ticks_ms.call()) + 3000
	await _frames(2)
	chat.send_ready_at = 0
	await _frames(2)
	_check(chat.send_key.armed, "the wait over: the key on again")
	chat.send_key.pressed.emit()
	room.say({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "TERMS_REQUIRED"})
	await _frames(3)
	_check(terms.refusals == 1 and terms.asked >= 4 and chat.lines.size() == count and chat.field.text != "", "TERMS_REQUIRED: the terms again, the words kept, no line")
	# SEN-C-720: the server keeps no age answer for this account (or a no)
	var age_again := [0]
	chat.age_refused = func() -> void: age_again[0] += 1
	chat.send_key.pressed.emit()
	room.say({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "AGE_GATE"})
	await _frames(3)
	_check(chat.lines.size() == count and chat.field.text != "" and chat.toast.current_text() == "Chat isn't available for this account."
		and age_again[0] == 1 and terms.refusals == 1, "AGE_GATE: no line, the words kept, `%s`, the age sent again" % chat.toast.current_text())
	_check(Chat.code_removes("AGE_GATE"), "AGE_GATE takes a line marked not sent away too")
	chat.send_key.pressed.emit()
	var until := int(Time.get_unix_time_from_system() * 1000.0) + 3600000
	room.say({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "MUTED", "until": until})
	await _frames(3)
	_check(chat.lines.size() == count and chat.muted_strip.visible and not chat.field.visible and not chat.send_key.visible
		and chat.muted_label.text == "You can't chat until %s" % Chat.until_text(until, until - 3600000), "MUTED: the field a grey strip, `%s`" % chat.muted_label.text)
	_check((chat.pill_text as Label).text.replace("\n", " ") == "Muted until %s" % Chat.until_text(until, until - 3600000) and chat.pill_icon.texture == chat.LOCK_ICON,
		"the input locked with the short line (C-568#50): `%s`" % (chat.pill_text as Label).text)
	chat.end_typing()
	await _frames(2)
	_tap(chat.pill)
	await _frames(4)
	_check(not chat.typing, "muted: the input opens nothing")
	chat.muted_until = int(Time.get_unix_time_from_system() * 1000.0) - 1
	await _frames(2)
	_check((chat.pill_text as Label).text.replace("\n", " ") == "Message" and chat.pill_icon.texture != chat.LOCK_ICON, "the mute over: the input back")
	_tap(chat.pill)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(chat.typing and chat.field.visible and chat.field.text == "", "it types again (MUTED took the words, as before)")
	chat.keep_text("")

func _report(pier: Node3D, room: RoomStub, api: ApiStub) -> void:
	var chat: Control = pier.chat
	var theirs: Array = chat.lines.filter(func(l): return int(l.peer) == 2)
	var pressed: Dictionary = theirs[0]
	var chip: Control = chat.typing_row(int(pressed.key))
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = Vector2(chip.size.x - 4.0, 10)
	chip.gui_input.emit(down)
	await _until(func() -> bool: return chat.menu_node() != null, 1.0)
	_check(chat.menu_node() != null and (chat.menu_node().find_child("Report", true, false) as Label).text == "Report"
		and (chip.get_theme_stylebox(&"panel") as StyleBoxFlat).border_width_left == 2, "a long press on the public screen: the line outlined and a menu with Report only")
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = true
	(chat.menu_node().find_child("Report", true, false) as Control).gui_input.emit(up)
	await _frames(3)
	var rd: Control = pier.safety.stack.drawer()
	_check(rd != null and rd.name == "ReportDrawer" and not chat.typing, "Report: the Report drawer over the room, typing ended meanwhile")
	var reasons: Array = rd.rows.keys()
	_check(reasons == ["harassment", "offensive_message", "cheating", "offensive_name", "other"]
		and (rd.rows.offensive_message.find_child("Text", true, false) as Label).text == "Offensive chat", "the chat's reasons, Offensive chat among them: %s" % [reasons])
	_check(rd.lines.size() == theirs.size() and int(rd.lines[0].msg) == int(theirs.back().msg) and rd.attached() == [int(pressed.msg)],
		"Attach messages: Mia's lines, latest first, the pressed one ticked: %s" % [rd.attached()])
	_check((rd.find_child("Attach", true, false).find_child("Title", false, false) as Label).text == "Attach messages", "titled Attach messages")
	rd.choose("offensive_message")
	rd.submit.activated.emit()
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(api.reports.size() == 1 and api.reports[0] == {"peer": 2, "reason": "offensive_message", "messages": [int(pressed.msg)]},
		"sent with the line's id: %s" % [api.reports])
	_check(chat.typing and pier.safety.stack.is_empty() and pier.safety.toast.current_text() == "Report sent", "then back to typing, `Report sent`")
	# §3: a tap on another's name opens their name card (its friend icon's Message: the private chat drawer)
	chip = chat.typing_row(int(pressed.key))
	chat.tap_line(int(pressed.key), float(chip.get_meta(&"name_end")) + 20.0)
	await _frames(1)
	_check(pier.safety.card == null, "a tap on the words (past the name) opens nothing")
	chat.tap_line(int(pressed.key), 12.0)
	await _frames(2)
	_check(pier.safety.card != null and pier.safety.card_peer == 2 and chat.typing, "a tap on the name: their name card, typing goes on under it")
	pier.safety._close_card()

func _block_and_layers(pier: Node3D, room: RoomStub, api: ApiStub) -> void:
	var chat: Control = pier.chat
	chat.end_typing()
	await _frames(2)
	var sent_lines: Array = chat.lines.filter(func(l): return l.state == "sent")
	var bar_last: Control = chat.feed_lines().back()
	_check(chat.bar.visible and (bar_last.find_child("Text", true, false) as RichTextLabel).get_parsed_text().ends_with(str(sent_lines.back().text)),
		"typing ended: the public screen with the latest (%s)" % (bar_last.find_child("Text", true, false) as RichTextLabel).get_parsed_text())
	pier.safety.confirm_block(3)
	await _frames(2)
	pier.safety._confirm.move_pressed.emit()
	await _frames(4)
	_check(api.blocks == [3] and not chat.lines.any(func(l): return int(l.peer) == 3), "Block: their lines go at once")
	var kept: int = chat.lines.size()
	room.connection_changed.emit(false)
	await _frames(2)
	_check(not chat.bar.visible, "a dropped connection: the dock goes")
	_join(pier, room, 1, true)
	await _frames(3)
	_check(chat.bar.visible and chat.lines.size() == kept, "back into the same layer: the dock and the lines")
	chat.keep_text("not sent yet")
	_join(pier, room, 2, false)
	await _frames(3)
	_check(chat.bar.visible and chat.lines.is_empty() and chat.draft == "", "a new layer: the lines and the words typed cleared")
	_said(room, 2, "hi from layer 2")
	await _frames(2)
	room.say({"t": "say_result", "nonce": 0, "ok": false, "code": "CHAT_CLOSED"})
	pier.suspend()
	await _frames(2)
	_check(not chat.bar.visible and chat.lines.is_empty() and not chat.typing, "a page over the pier: the chat closes, nothing kept")
	pier.resume()
	_join(pier, room, 1, false, false)
	await _frames(2)
	_check(not chat.bar.visible, "a room whose channel is closed: no dock")

## SEN-C-568: a muted player comes in (joined's `muted_until`): the pill a lock with its time from the start, opening
## nothing; a join that no longer says it (lifted meanwhile) unlocks it; the time over, `Message` and it opens again.
func _muted_join(pier: Node3D, room: RoomStub) -> void:
	var chat: Control = pier.chat
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var until := now + 26 * 3600000
	_join(pier, room, 1, false, true, {"muted_until": until})
	await _frames(3)
	var text: String = (chat.pill_text as Label).text.replace("\n", " ")
	_check(chat.bar.visible and chat.muted() and chat.pill_icon.texture == chat.LOCK_ICON and text == "Muted until %s" % Chat.until_text(until, now)
		and text != "Muted until %s" % Chat.clock_text(until), "muted on the way in: the pill locked at once, `%s`" % text)
	await _pill_fits(chat)
	_tap(chat.pill)
	await _frames(4)
	_check(not chat.typing and not chat.send("hi"), "the locked input opens nothing, nothing can be sent")
	_join(pier, room, 1, true, true)
	await _frames(2)
	_check(not chat.muted() and (chat.pill_text as Label).text.replace("\n", " ") == "Message" and chat.pill_icon.texture != chat.LOCK_ICON,
		"a join without it (lifted meanwhile): `Message` again")
	_join(pier, room, 1, true, true, {"muted_until": int(Time.get_unix_time_from_system() * 1000.0) + 400})
	await _frames(2)
	_check(chat.muted() and chat.pill_icon.texture == chat.LOCK_ICON, "muted again till a moment from now")
	await _until(func() -> bool: return (chat.pill_text as Label).text.replace("\n", " ") == "Message", 3.0)
	_check(not chat.muted() and chat.pill_icon.texture != chat.LOCK_ICON, "the time over: the pill back")
	_tap(chat.pill)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(chat.typing and chat.field.visible, "and it types, the field there to type in")
	chat.end_typing()
	await _frames(2)

## V-2038: the locked input shows its whole line, never cut with …: the three forms drawn in the input as it is (C-828:
## 180 wide; one too long for one line goes on two, broken after `until`, at 11), and the widest any month, day or time
## can make, measured in the input's own font against its text's laid-out width.
func _pill_fits(chat: Control) -> void:
	var label: Label = chat.pill_text
	var font := label.get_theme_font(&"font")
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60000
	var noon := 1796731200000 - bias   # 2026-12-08 12:00 local
	var late := noon + (10 * 60 + 57) * 60000
	var real_now: Callable = chat.now_ms
	# C-757: the join's own mute put back after, or the last fixed time (2026-12-12 22:57 local) is left in place, over
	# by the real clock since then: the input unlocks and opens.
	var real_until: int = chat.muted_until
	chat.now_ms = func() -> int: return noon
	var drawn: Array = []
	var room: float = Chat.pill_room()
	for at in [late, late + 86400000, late + 4 * 86400000]:
		chat.muted_until = at
		chat._refresh_bar()
		await _frames(2)
		var px := label.get_theme_font_size(&"font_size")
		var widths: Array = Array(label.text.split("\n")).map(func(t: String) -> float: return font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
		drawn.append("`%s` %s at %d of %.1f" % [label.text.replace("\n", " / "), widths, px, label.size.x])
		_check(widths.all(func(w: float) -> bool: return w <= label.size.x) and widths.size() <= 2 and label.get_line_count() == widths.size()
			and label.get_visible_line_count() == widths.size() and label.get_global_rect().end.x <= chat.pill.get_global_rect().end.x + 0.5
			and label.get_combined_minimum_size().y <= 34.0 and is_equal_approx(chat.pill.size.x, 180.0) and is_equal_approx(chat.pill.size.y, 34.0),
			"the input shows `%s` whole (%s of %.1f wide, %d px)" % [label.text.replace("\n", " / "), widths, label.size.x, px])
	chat.now_ms = real_now
	chat.muted_until = real_until
	chat._refresh_bar()
	var widest := ""
	for h in 24:
		for m in 60:
			var t := "tomorrow %02d:%02d" % [h, m]
			if font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x > font.get_string_size(widest, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x: widest = t
	var clock := widest.substr(widest.length() - 5)
	for month in ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]:
		for day in range(1, 32):
			var t := "%s %d, %s" % [month, day, clock]
			if font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x > font.get_string_size(widest, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x: widest = t
	var w := font.get_string_size(widest, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	print("ROOM_CHAT pill widths: %s; widest second line `%s` %.1f of %.1f" % [", ".join(drawn), widest, w, room])
	_check(w <= room and font.get_string_size("Muted until", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x <= room,
		"the widest end any day can bring fits its second line: `%s` %.1f of %.1f" % [widest, w, room])

## SEN-C-581: the private chat's Block takes the bubble by handle; muted mid-session (the server's push, or the chat page)
## the pill locks at once and unlocks when let off.
func _follow_ups(pier: Node3D, room: RoomStub) -> void:
	var chat: Control = pier.chat
	_join(pier, room)
	await _frames(3)
	_said(room, 2, "hi from Mia")
	_said(room, 1, "hi Mia")
	await _frames(2)
	_check(chat.bubble(2) != null and chat.bubble(-1) != null, "Mia's bubble and the player's own over their heads")
	pier.safety.blocked.emit(-1, "bbbb0000")   # as room_safety says a Block kept in the private chat
	await _frames(2)
	_check(chat.bubble(2) == null and chat.bubble(-1) != null and not chat.lines.any(func(l): return int(l.peer) == 2),
		"blocked from the private chat (by handle): her lines and her bubble go, the player's own stays (V-2026)")
	var friends: Node = pier.safety.friends
	_check(friends != null and chat.friends == friends, "the chat bar shares the sign-in's mute with the friends service")
	var until := int(Time.get_unix_time_from_system() * 1000.0) + 3600000
	room.say({"t": "chat_mute", "until": until})
	await _frames(2)
	_check(chat.muted() and chat.pill_icon.texture == chat.LOCK_ICON and (chat.pill_text as Label).text.replace("\n", " ") == "Muted until %s" % Chat.until_text(until, int(chat.now_ms.call()))
		and friends.muted_until == until, "the server's chat_mute: the pill locked at once with its line, the friends service told")
	room.say({"t": "chat_mute", "until": 0})
	await _frames(2)
	_check(not chat.muted() and (chat.pill_text as Label).text.replace("\n", " ") == "Message" and friends.muted_until == 0, "let off early (until 0): `Message` again")
	friends.note_muted(until)   # as the chat page's MUTED
	await _frames(2)
	_check(chat.muted() and chat.pill_icon.texture == chat.LOCK_ICON, "muted in the private chat: back in the room the pill is already locked (C-525#145)")
	friends.note_muted(0)
	await _frames(2)
	_check(not chat.muted(), "let off there: unlocked here")
	# SEN-C-590: let off while away (V-2087): a join whose look-up failed (no muted_until) leaves the shared mute; one that
	# found none (muted_until 0) lets the chat page off too
	friends.note_muted(until)
	_join(pier, room, 1, true, true)
	await _frames(2)
	_check(not chat.muted() and friends.muted_until == until, "a join without muted_until (the look-up failed): the shared mute kept")
	_join(pier, room, 1, true, true, {"muted_until": 0})
	await _frames(2)
	_check(not chat.muted() and (chat.pill_text as Label).text.replace("\n", " ") == "Message" and friends.muted_until == 0,
		"a join with muted_until 0 (lifted while away): the shared mute let off too")

## C-828 (SEN-C-826 §4): fishing folds the dock to its chip at the left of the row, clear of the Wait / Hook / Reel key; a
## line meanwhile puts the dot on it; a bite while typing ends typing (the Hook key shows), the words kept; the result
## gone, the dock is back with the lines that came, the dot gone.
func _fishing_fold(pier: Node3D, room: RoomStub) -> void:
	var chat: Control = pier.chat
	var panel_script: GDScript = load("res://scenes/p0/p0_fishing_panel.gd")
	var was_auto: bool = panel_script.auto_play
	panel_script.auto_play = true
	_join(pier, room)
	await _frames(3)
	_check(chat.mode() == "bar" and chat.bar.visible and not chat.chip.visible, "before the cast: the dock's row")
	var spots: Array = _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "a tap on the water casts")
	await _until(func() -> bool: return pier.panel.visible and pier.panel.phase == "waiting", WALK_S + REPLY_S)
	await _frames(2)
	var key: Control = pier.panel.get("_primary")
	var chip: Rect2 = chat.chip_rect()
	var wait: Rect2 = key.get_global_rect() if key != null else Rect2()
	_check(chat.mode() == "folded" and chat.chip.visible and not chat.bar.visible and is_equal_approx(chip.size.x, 40.0)
		and is_equal_approx(chip.position.x, 10.0) and is_equal_approx(chip.get_center().y, chat.pill_rect().get_center().y),
		"fishing: the dock folded to the Ø40 chip at the row's left (%s)" % [chip])
	_check(key != null and key.is_visible_in_tree() and not chip.intersects(wait), "the chip clear of the fishing key (%s / %s)" % [chip, wait])
	var lines_before: int = chat.lines.size()
	_said(room, 2, "biting yet?")
	await _frames(2)
	_check(chat.unread and chat.chip.unread, "a line while folded: the chip's dot")
	# V-2945: a real tap through the viewport's hit test (the fishing panel's input shield, layer 30, covers the screen):
	# the chip stands on the phone layer over it
	var shield: Control = pier.panel.get_node("FishingInputShield")
	var chip_layer := -1
	var up: Node = chat.chip.get_parent()
	while up != null and not up is CanvasLayer: up = up.get_parent()
	if up is CanvasLayer: chip_layer = (up as CanvasLayer).layer
	_check(shield.is_visible_in_tree() and shield.mouse_filter == Control.MOUSE_FILTER_STOP and chip_layer > int(pier.panel.layer),
		"the chip on a layer over the fishing panel's input shield (%d over %d)" % [chip_layer, int(pier.panel.layer)])
	var at: Vector2 = await _tap_chip(chat)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(chat.typing and not chat.unread, "waiting for a bite: a real tap on the chip types straight in, the dot gone (at %s)" % at)
	chat.field.text = "not yet"
	chat.field.text_changed.emit(chat.field.text)
	await _until(func() -> bool: return pier.panel.phase != "waiting", REPLY_S + 30.0)
	await _frames(2)
	_check(not chat.typing and chat.draft == "not yet" and chat.mode() == "folded", "a bite ends typing (the Hook key shows), the words kept")
	# V-2945 / C-828#48: while reeling too, a real tap on the chip types (the words still there); ended again for the reel
	await _until(func() -> bool: return pier.panel.phase == "playing", REPLY_S)
	_check(pier.panel.phase == "playing" and chat.mode() == "folded", "reeling: still folded")
	at = await _tap_chip(chat)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(chat.typing and chat.field.text == "not yet", "reeling: a real tap on the chip types, the words kept (at %s)" % at)
	# V-2951: the typing layer over the panel's input shield too: the send key and a tap on the scene take real touches
	var typing_up: Node = chat.typing_layer.get_parent()
	while typing_up != null and not typing_up is CanvasLayer: typing_up = typing_up.get_parent()
	_check(typing_up is CanvasLayer and (typing_up as CanvasLayer).layer > int(pier.panel.layer),
		"reeling: typing stands over the shield (layer %s)" % [(typing_up as CanvasLayer).layer if typing_up is CanvasLayer else -1])
	chat.send_ready_at = 0
	chat.field.text_changed.emit(chat.field.text)
	room.sent.clear()
	await _tap_at(chat.send_key.get_global_transform_with_canvas() * (chat.send_key.size * 0.5))
	await _frames(2)
	var says: Array = room.sent.filter(func(m): return m.t == "say")
	_check(says.size() == 1 and says[0].text == "not yet" and chat.field.text == "" and chat.typing,
		"reeling: a real tap on the send key sends the words (%s)" % [says])
	chat.field.text = "brb"
	chat.field.text_changed.emit("brb")
	var view: Vector2 = chat.size
	var blank := Vector2(view.x - 16.0, chat.top_limit + 24.0)
	await _tap_at(blank)
	await _frames(2)
	_check(not chat.typing and chat.draft == "brb" and chat.typing_layer.get_parent() == null and chat.mode() == "folded",
		"reeling: a real tap on the scene ends typing, the words kept, folded again (at %s)" % blank)
	await _until(func() -> bool: return not pier.panel.visible, REEL_S + REPLY_S)
	await _frames(3)
	_check(chat.mode() == "bar" and chat.bar.visible and not chat.chip.visible and not chat.unread
		and chat.lines.size() == lines_before + 2 and chat.lines.any(func(l): return str(l.text) == "biting yet?"),
		"the result gone: the dock back, the line that came and the one sent meanwhile in it")
	panel_script.auto_play = was_auto

## C-845 (C-828's V-2948): the folded chip stands on the pier's phone layer (31), over the safety layer (20): while that
## layer's name card or Report drawer is up the chip steps aside (as the phone key does), and comes back once they close.
## Opened the way a finger does while fishing: a real tap on the chip types, a real tap on another's name opens their card,
## a real long press on their line and a tap on `Report` the drawer; Back closes each (Back off the drawer does not bring
## typing back: ModalStack.back closes it as it closes any drawer).
func _fold_under_safety(pier: Node3D, room: RoomStub) -> void:
	var chat: Control = pier.chat
	var safety: Control = pier.safety
	var panel_script: GDScript = load("res://scenes/p0/p0_fishing_panel.gd")
	var was_auto: bool = panel_script.auto_play
	panel_script.auto_play = true
	_join(pier, room)
	await _frames(3)
	_said(room, 2, "nice spot")
	await _frames(2)
	var spots: Array = _two_spots(pier)
	# the last line just stowed: a tap on the water is taken once the recast guard (C-347) is past
	var cast := func() -> bool: return not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0]))
	await _until(cast, REPLY_S)
	await _until(func() -> bool: return pier.panel.visible and pier.panel.phase == "waiting", WALK_S + REPLY_S)
	_check(pier.panel.visible and pier.panel.phase == "waiting", "C-845: a tap on the water casts again (%s)" % pier.panel.phase)
	if not (pier.panel.visible and pier.panel.phase == "waiting"):
		panel_script.auto_play = was_auto
		return
	# Mia on the deck beside the player (her figure for the name card to point at)
	var mia := _deck(pier, 1.4)
	var frame := func() -> void: room._frame(_frame(1, [{"id": 1, "x": pier.actor.position.x, "z": pier.actor.position.z}, {"id": 2, "x": mia.x, "z": mia.z}]))
	await _until(func() -> bool: return pier.crowd.actors.has(2), 3.0, frame)
	# the bite held off on the panel's own clock while the layers are tried; the line is cancelled after
	pier.panel.set("_bite_at", float(Time.get_ticks_msec()) + 600000.0)
	pier.panel.set("_hook_until", float(Time.get_ticks_msec()) + 1200000.0)
	await _frames(2)
	var spot: Vector2 = chat.chip.get_global_transform_with_canvas() * (chat.chip.size * 0.5)
	_check(chat.mode() == "folded" and chat.chip.is_visible_in_tree() and not safety.is_open(),
		"C-845: fishing, nothing of the safety layer up: the folded chip shows")
	# the name card: a real tap on the chip types, a real tap on another's name opens their card over the scene
	await _tap_chip(chat)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(chat.typing, "C-845: no safety layer up: a real tap on the chip types")
	var theirs: Array = chat.lines.filter(func(l): return int(l.peer) == 2 and not bool(l.mine) and int(l.msg) > 0)
	var row: Control = chat.typing_row(int(theirs.back().key)) if not theirs.is_empty() else null
	_check(row != null and row.is_visible_in_tree(), "C-845: Mia's line in the typing screen")
	if row == null:
		panel_script.auto_play = was_auto
		return
	await _frames(3)   # the typing layer laid out (the strip on its place)
	var name_at: Vector2 = row.get_global_transform_with_canvas() * Vector2(12.0, row.size.y * 0.5)
	await _tap_at(name_at)
	await _frames(2)
	_check(safety.card != null and safety.card_peer == 2, "C-845: a real tap on her name opens her name card (her figure in: %s)" % pier.crowd.actors.has(2))
	var blank := Vector2(chat.size.x - 16.0, chat.top_limit + 24.0)
	await _tap_at(blank)
	await _frames(2)
	_check(not chat.typing and chat.mode() == "folded" and safety.card != null and safety.is_open(),
		"C-845: a real tap on the scene ends typing, the card stays up")
	_check(not chat.chip.visible and not chat.chip.is_visible_in_tree(), "C-845: the name card up: the folded chip steps aside")
	await _tap_at(spot)
	await _frames(2)
	_check(not chat.typing and safety.card != null, "C-845: a real tap where the chip stood types nothing (at %s)" % spot)
	_check(pier.is_back_navigation_locked() and safety.card == null and pier.panel.visible, "C-845: Back closes the card, the line still out")
	await _frames(2)
	_check(chat.mode() == "folded" and chat.chip.is_visible_in_tree() and not safety.is_open(), "C-845: the card closed: the chip back")
	await _tap_chip(chat)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(chat.typing, "C-845: the card closed: a real tap on the chip types again")
	# the Report drawer: a real long press on her line, a real tap on Report (_report's report of her this launch set
	# aside, else `You already reported this` and no drawer)
	safety.set("_reported", {})
	await _frames(3)
	row = chat.typing_row(int(theirs.back().key))
	var at: Vector2 = row.get_global_transform_with_canvas() * Vector2(row.size.x - 4.0, row.size.y * 0.5)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = at
	down.global_position = at
	root.push_input(down, true)
	await _until(func() -> bool: return chat.menu_node() != null, 1.0)
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	root.push_input(up, true)
	await _frames(1)
	var item: Control = chat.menu_node().find_child("Report", true, false) if chat.menu_node() != null else null
	_check(item != null, "C-845: a real long press on her line: the Report menu")
	if item != null: await _tap_at(item.get_global_transform_with_canvas() * (item.size * 0.5))
	await _frames(3)
	var rd: Control = safety.stack.drawer()
	_check(rd != null and rd.name == "ReportDrawer" and not chat.typing and chat.mode() == "folded",
		"C-845: a real tap on Report: the Report drawer up, typing ended meanwhile")
	_check(not chat.chip.visible and not chat.chip.is_visible_in_tree(), "C-845: the Report drawer up: the folded chip steps aside")
	await _tap_at(spot)
	await _frames(2)
	_check(not chat.typing and safety.stack.drawer() == rd, "C-845: a real tap where the chip stood types nothing, the drawer stays")
	_check(pier.is_back_navigation_locked() and safety.stack.drawer() == null, "C-845: Back closes the drawer")
	await _frames(2)
	_check(not chat.typing and chat.mode() == "folded" and chat.chip.is_visible_in_tree() and not safety.is_open(),
		"C-845: the drawer closed, nothing of the safety layer up: the chip back")
	await _tap_chip(chat)
	await _until(func() -> bool: return chat.typing, 1.0)
	_check(chat.typing, "C-845: a real tap on the chip types once more")
	await _tap_at(blank)
	await _frames(2)
	# the line in: the dock back as it was
	_check(not chat.typing and pier.is_back_navigation_locked(), "C-845: Back takes the line in")
	await _until(func() -> bool: return not pier.panel.visible, REPLY_S)
	await _frames(3)
	_check(chat.mode() == "bar" and chat.bar.visible and not chat.chip.visible, "C-845: the line in: the dock's row back")
	panel_script.auto_play = was_auto

## A press and release through the viewport's hit test at the folded chip's centre (V-2945): what a finger does.
func _tap_chip(chat: Control) -> Vector2:
	var at: Vector2 = chat.chip.get_global_transform_with_canvas() * (chat.chip.size * 0.5)
	await _tap_at(at)
	return at

## A press and release through the viewport's hit test at `at`.
func _tap_at(at: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		root.push_input(e, true)
		await process_frame
