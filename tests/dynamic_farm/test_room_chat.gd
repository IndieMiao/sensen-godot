extends "res://tests/dynamic_farm/test_parcel_pier_online.gd"
## C-604: Enter on a computer's keyboard opens the drawer as the pill does, its field typed in (W types, walks no one);
## Esc in the field is Back, the drawer closes and the pier stays (V-2154).
## C-530: the room channel's chat bar (parcel_room_chat.gd, room_chat_drawer.gd; SEN-C-515 D-1388 图 4; SEN-Q-835 R5 / D4;
## the server SEN-C-529), at the pier, headless on the local stand-in for the parcel save and the pier online test's
## RoomStub (the server's messages handed in, what the pier sends kept). Checked:
##   the join       with the age page passed (or switched off) the join names channel 1; held back by it (a kept no) the
##                  join names none and no bar ever shows; the line goes as `{t:'say', epoch, text, nonce}`, its words as
##                  they are (no \u escapes: 200 Chinese characters stay under the room's 1 KB);
##   the bar        shown once joined to a room with a channel (`joined.chat`), the player alone too; none without one;
##                  the pill 246 × 34, 10 from the left, its foot 8 over where the quick bar's top would be; over it the
##                  latest 3 lines (24 high, the name then the words, `You` for the player's own), fading out 8 s after
##                  the last and back in with the next; the lines take no touch; the HUD's top bar keeps its keys;
##   bubbles        a line said rises over its speaker's name tag (the player's: over the head) and goes after 4 s;
##   the drawer     the pill opens the Terms first (Not now: nothing opens), then the drawer in the safety layer's stack,
##                  titled `Aquatic Park · Layer 1`; the bait chip steps aside meanwhile; Close / Back closes it;
##   sending        the line at once, faded with a clock; `say_result` ok then `said` keeps the server's words; FILTERED,
##                  TOO_FAST (the send key's count), MUTED (the grey strip, the locked pill that opens nothing) and
##                  TERMS_REQUIRED keep the words in the field and add no line; NOT_IN_ROOM or no answer: `Not sent · tap
##                  to retry`, a tap sends it again; CHAT_CLOSED takes the channel away;
##   report         a long press on another's line: the outline and a `Report` menu; Report opens the safety layer's Report
##                  drawer with `Offensive chat` and `Attach messages` (the pressed line ticked, latest first); sent with
##                  its id; the chat comes back after; the API sends `messages` and, refused offensive_message (the friends
##                  switch off, SCHEMA), sends harassment instead;
##   block / layers a Block hides the person's lines; a new layer clears them, a reconnect to the same one keeps them; a
##                  dropped connection hides the bar; a page over the pier closes it all.
##   muted join     SEN-C-568: joined with `muted_until` locks the pill from the start (`Muted until <time>`, the
##                  drawer's strip `You can't chat until <time>`; opens nothing); a join without it, or the time over,
##                  brings `Message` back; <time> is `22:57` the same day, `tomorrow 22:57` the next, `Dec 12, 22:57`
##                  later (the phone's local time); the pill's line is never cut (its drawn width, V-2038).
## C-572 (C-530's V-1988 / V-2011): the latest line's foot 6 over the pill (4A); a bubble kept whole under the top bar
##   and in from the sides, its tail under the speaker; the drawer's `Slow down · try again in 10s` on one line at 360
##   wide; the bar's lines not rebuilt under the drawer, rebuilt as it closes; a long line cut with … to the bar's width.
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
##   button away, `Not now` whole; Not now and Continue bring it back with its dot as it was (the drawer keeps it away).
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
	await _drawer(pier, room, terms)
	await _sending(pier, room)
	await _refusals(pier, room, terms)
	await _report(pier, room, api)
	await _block_and_layers(pier, room, api)
	await _muted_join(pier, room)
	await _follow_ups(pier, room)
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
	_check(private_chat.ChatFont == ChatFont and Chat.Drawer.ChatFont == ChatFont, "private chat, the drawer and the bar: one ChatFont")

## C-741: a line of Chinese and full-width punctuation said in the room: every character has a glyph in the drawer's
## bubble, the bar's line and the bubble over the head; the name and English lines keep Nunito alone.
func _full_width(chat: Control, room: RoomStub, d: Control) -> void:
	var words := "钓到了吗？好，走！时间：今天。"
	_said(room, 2, words)
	await _frames(3)
	var has_all := func(f: Font) -> bool:
		return f != null and Array(words.split("")).all(func(c: String) -> bool: return f.has_char(c.unicode_at(0)))
	var row: Control = d.row(int(chat.lines.back().key))
	var text: Label = row.find_child("Text", true, false) if row else null
	_check(text != null and text.text == words and has_all.call(text.get_theme_font(&"font")),
		"the drawer's bubble: a glyph for every character (%s)" % [text.get_theme_font(&"font").resource_path if text else ""])
	var name_l: Label = row.find_child("Name", true, false) if row else null
	_check(name_l != null and not name_l.has_theme_font_override(&"font"), "an English name: Nunito alone, its style's own")
	var english: Label = d.row(int(chat.lines[0].key)).find_child("Text", true, false)
	_check(not english.has_theme_font_override(&"font") and english.get_theme_font(&"font") == UiKit.font(&"bold"),
		"an English line: Nunito alone, as before")
	var bar_row: Control = chat._bar_line(chat.lines.back())   # (the bar's lines wait under the drawer, C-572)
	var bar_line: RichTextLabel = bar_row.get_node("Text")
	_check(bar_line.get_parsed_text() == "Mia " + words and has_all.call(bar_line.get_theme_font(&"normal_font"))
		and bar_line.get_theme_font(&"bold_font") == UiKit.font(&"extrabold"), "the bar's line: a glyph for every character, the name Nunito alone")
	bar_row.free()
	var b: Control = chat.bubble(2)
	_check(b != null and has_all.call(b.label.get_theme_font(&"font")), "the bubble over the head: a glyph for every character")
	d.field.text = "好？"
	d.field.text_changed.emit(d.field.text)
	_check(d.field.get_theme_font(&"font").has_char("？".unicode_at(0)), "the field typed in: ？ has its glyph")
	d.field.text = ""
	d.field.text_changed.emit("")
	_check(d.field.get_theme_font(&"font") == UiKit.font(&"bold"), "the field emptied: Nunito alone again")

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
	_check(not chat.bar.visible, "a room without a channel (joined.chat false): no bar")
	_join(pier, room)
	var mia := _deck(pier, 1.4)
	var leo := _deck(pier, -1.4)
	var frame := func() -> void: room._frame(_frame(1, [{"id": 1, "x": pier.actor.position.x, "z": pier.actor.position.z}, {"id": 2, "x": mia.x, "z": mia.z}, {"id": 3, "x": leo.x, "z": leo.z}]))
	await _until(func() -> bool: return _tag_of(pier, 2) == "Mia", 3.0, frame)
	_check(chat.bar.visible and chat.lines.is_empty(), "joined to a room with a channel: the bar, no lines yet")
	var view: Vector2 = chat.size
	var pill: Rect2 = chat.pill_rect()
	var foot: float = view.y - chat.safe_bottom - UiTokens.SIZE_QUICK_BAR_BOTTOM - UiTokens.SIZE_QUICK_BAR_H - 8
	_check(is_equal_approx(pill.size.x, 246.0) and is_equal_approx(pill.size.y, 34.0) and is_equal_approx(pill.position.x, 10.0)
		and is_equal_approx(pill.end.y, foot), "the pill 246 × 34, 10 from the left, its foot 8 over the quick bar's top: %s (foot %s)" % [pill, foot])
	_check((chat.pill_text as Label).text == "Message", "the pill says Message")
	pier.farm["bag"] = {"bait_worm": 2}
	pier._refresh_bait()
	await _frames(2)
	var bait: Rect2 = pier._bait_key.get_global_rect()
	_check(pier._bait_key.visible and not bait.intersects(pill) and is_equal_approx(bait.get_center().y, pill.get_center().y) and bait.position.x >= pill.end.x,
		"the bait chip on the pill's row, right of it: %s / %s" % [bait, pill])
	_check(pier._top.get_child_count() == 4 and pier._top.get_children().map(func(c): return String(c.name)) == ["Back", "PeopleSlot", "Place", "EnergySlot"],
		"no key added to the top bar: %s" % [pier._top.get_children().map(func(c): return String(c.name))])
	_said(room, 2, "anyone selling bait?")
	_said(room, 3, "jasmine has some at the post")
	_said(room, 2, "morning all")
	_said(room, 3, "[b]bold?[/b] fine")
	await _frames(3)
	var shown: Array = chat.bar_lines.get_children()
	_check(shown.size() == 3, "the bar shows the latest 3 lines (%d)" % shown.size())
	var first: String = (shown[0].get_node("Text") as RichTextLabel).get_parsed_text()
	var last: String = (shown[2].get_node("Text") as RichTextLabel).get_parsed_text()
	_check(first.begins_with("Sunflower_Fisher_2026 jasmine") and last == "Sunflower_Fisher_2026 [b]bold?[/b] fine",
		"each line: the name then the words, never read as markup: %s / %s" % [first, last])
	_check(shown.all(func(c: Control) -> bool: return c.mouse_filter == Control.MOUSE_FILTER_IGNORE and is_equal_approx(c.get_combined_minimum_size().y, 24.0)),
		"lines 24 high and take no touch")
	var foot_3: float = chat.bar.position.y + chat.bar_lines.position.y + (shown[2] as Control).get_rect().end.y
	var foot_2: float = chat.bar.position.y + chat.bar_lines.position.y + (shown[1] as Control).get_rect().end.y
	_check(is_equal_approx(chat.pill_rect().position.y - foot_3, 6.0) and is_equal_approx((shown[2] as Control).position.y - (shown[1] as Control).position.y, 28.0),
		"4A: the latest line's foot 6 over the pill, the lines 28 apart (gap %s, %s)" % [chat.pill_rect().position.y - foot_3, foot_3 - foot_2])
	await _until(func() -> bool: return chat.bar_lines.modulate.a > 0.99, 1.0)
	_check(chat.bar_lines.modulate.a > 0.99, "a line in: the lines shown")
	var bubble: Control = chat.bubble(3)
	await _until(func() -> bool: return bubble != null and bubble.visible, 1.0, frame)
	var tag: Control = pier.player_tags.tag(3)
	_check(bubble != null and bubble.visible and tag != null and absf(bubble.position.y + bubble.size.y + 6.0 - (tag.position.y - 6.0)) < 1.5,
		"the line rises over its speaker's name tag (%s over %s)" % [bubble.get_rect() if bubble else null, tag.get_rect() if tag else null])
	# C-577 (V-2027 3): a head by the bar, over it in width: the bubble's tail tip 4 over the shown lines; beside it: 4
	# over the bar's row
	var zone: Rect2 = chat.bar_lines_zone()
	var lines_top: float = chat.bar.position.y + chat.bar_lines.position.y
	var by: Control = Chat.Bubble.new("ok")
	by.theme = UiKit.theme()
	root.add_child(by)
	by.place(Vector2(100, chat.pill_rect().get_center().y), chat.bubble_bounds(), zone)
	_check(zone.has_area() and by.get_rect().end.y + 6.0 + 4.0 <= lines_top + 0.5 and by.tail_x >= 0.0,
		"over the bar: the bubble's tail tip 4 over its lines (%s, lines from %s)" % [by.get_rect(), lines_top])
	by.place(Vector2(chat.size.x - 40.0, chat.pill_rect().get_center().y), chat.bubble_bounds(), zone)
	_check(by.position.x >= zone.end.x and is_equal_approx(by.get_rect().end.y + 6.0 + 4.0, chat.pill_rect().position.y),
		"beside the bar: 4 over the pill's row (%s, pill %s)" % [by.get_rect(), chat.pill_rect()])
	by.free()
	var bounds: Rect2 = chat.bubble_bounds()
	_check(is_equal_approx(bounds.position.y, chat.top_limit) and chat.top_limit >= pier._top.get_global_rect().end.y and is_equal_approx(bounds.position.x, 12.0)
		and is_equal_approx(bounds.end.x, chat.size.x - 12.0) and bounds.encloses(bubble.get_rect()),
		"bubbles stand under the top bar (%s), 12 in from the sides: %s in %s" % [pier._top.get_global_rect().end.y, bubble.get_rect(), bounds])
	# 8 s after the last line the lines fade to the pill alone; the bubble goes after 4 s.
	var real: Callable = chat.ticks_ms
	var later := Time.get_ticks_msec() + 9000
	chat.ticks_ms = func() -> int: return later
	await _until(func() -> bool: return chat.bar_lines.modulate.a < 0.01, 1.0)
	_check(chat.bar_lines.modulate.a < 0.01 and chat.pill.is_visible_in_tree(), "8 s after the last line: only the pill")
	chat.ticks_ms = real
	await _until(func() -> bool: return chat.bubble(3) == null, 5.0, frame)
	_check(chat.bubble(3) == null, "the bubble goes after 4 s")
	_said(room, 2, "back again")
	await _until(func() -> bool: return chat.bar_lines.modulate.a > 0.99, 1.0)
	_check(chat.bar_lines.modulate.a > 0.99, "a new line: the lines fade back in")
	# A press on a line is the scene's (the joystick): nothing of the bar takes it but the pill.
	_check(chat.mouse_filter == Control.MOUSE_FILTER_IGNORE and chat.bar.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and chat.bar_lines.mouse_filter == Control.MOUSE_FILTER_IGNORE and chat.pill.mouse_filter == Control.MOUSE_FILTER_STOP,
		"the lines take no touch, the pill does")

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

func _drawer(pier: Node3D, room: RoomStub, terms: TermsStub) -> void:
	var chat: Control = pier.chat
	await _phone_under_terms(pier, terms)
	terms.agree = false
	_tap(chat.pill)
	await _frames(4)
	_check(terms.asked == 1 and chat.drawer == null, "the pill asks the Terms first; Not now: nothing opens")
	terms.agree = true
	_tap(chat.pill)
	await _until(func() -> bool: return chat.drawer != null, 1.0)
	var d: Control = chat.drawer
	_check(d != null and pier.safety.stack.drawer() == d and terms.asked == 2, "agreed: the channel drawer in the safety layer's stack")
	_check(d != null and d.title.text == "Aquatic Park · Layer 1" and d.close.label == "Close", "titled Aquatic Park · Layer 1, Close at its right: %s" % [d.title.text if d else ""])
	_check(d.list.get_child_count() == chat.lines.size(), "every line kept is in the drawer (%d)" % d.list.get_child_count())
	var row: Control = d.row(int(chat.lines[0].key))
	_check(row != null and (row.find_child("Name", true, false) as Label).text == "Mia", "another's line has their name over it")
	var rows_before: int = d.list.get_child_count()
	_said(room, 3, "a line while the drawer is open")
	await _frames(2)
	_check(d.row(int(chat.lines[0].key)) == row and is_instance_valid(row) and d.list.get_child_count() == rows_before + 1
		and d.list.get_child(d.list.get_child_count() - 1) == d.row(int(chat.lines.back().key)),
		"a new line adds its row at the foot; the others are kept, not built again")
	await _full_width(chat, room, d)
	_check(not pier._bait_key.visible, "the bait chip steps aside under the drawer")
	await _frames(1)
	_check(pier.is_back_navigation_locked() and chat.drawer == null and pier.safety.stack.is_empty(), "Back closes the drawer, the pier stays")
	await _frames(1)
	_check(pier._bait_key.visible, "the drawer gone: the bait chip back")
	_tap(chat.pill)
	await _until(func() -> bool: return chat.drawer != null, 1.0)
	_check(terms.asked == 3, "every open asks the gate (agreed: at once)")
	chat.drawer.close.pressed.emit()
	await _frames(2)
	_check(chat.drawer == null and pier.safety.stack.is_empty(), "Close closes it")
	# C-604: Enter on a computer's keyboard opens it as the pill does, its field taking the typing: W types, walks no one.
	Keys.tap(root, KEY_ENTER)
	await _until(func() -> bool: return chat.drawer != null, 1.0)
	var field: LineEdit = chat.drawer.field if chat.drawer != null else null
	_check(terms.asked == 4 and field != null and field.has_focus() and field.is_editing(), "Enter opens the drawer, its field typed in")
	var at: Vector3 = pier.actor.position
	Keys.push(root, KEY_W, true)
	await _frames(6)
	Keys.push(root, KEY_W, false)
	_check(field != null and field.text == "w" and pier.actor.position.is_equal_approx(at) and chat.drawer != null,
		"W in the field types `w` and walks no one (%s)" % [field.text if field != null else ""])
	if field != null: field.text = ""
	# V-2154: Esc in the field is still Android Back: the drawer closes (one layer), the pier stays.
	Keys.tap(root, KEY_ESCAPE)
	await _frames(2)
	_check(chat.drawer == null and pier.safety.stack.is_empty() and pier.is_inside_tree() and not pier._leaving
		and (field == null or not is_instance_valid(field) or not field.has_focus()), "Esc in the field closes the drawer, the pier stays")
	Keys.tap(root, KEY_ENTER)
	await _until(func() -> bool: return chat.drawer != null, 1.0)
	if chat.drawer != null: chat.drawer.field.release_focus()

## SEN-C-656 (C-598#147): the terms card goes straight over the safety layer (not its own holder), and the phone button
## on its layer over the HUD steps aside under it as under the drawer; back once the card is answered either way.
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
			await _until(func() -> bool: return chat.drawer != null, 1.0)
			await _frames(2)
			_check(gate.card == null and chat.drawer != null and not key.visible, "Continue: the drawer, still no phone button")
			chat.drawer.close.pressed.emit()
		else:
			card.cancel.activated.emit()
		await _frames(3)
		_check(gate.card == null and chat.drawer == null and not pier.safety.is_open() and key.visible and key.button.badge == badge,
			"%s: the phone button back, its dot as it was" % ("Continue, then Close" if answer else "Not now"))
	chat.terms = stub

func _sending(pier: Node3D, room: RoomStub) -> void:
	var chat: Control = pier.chat
	var d: Control = chat.drawer
	room.sent.clear()
	var ime: Array = []   # C-525 (V-2035): what the system keyboard was told
	d.get_script().ime_sync = func(args: Array): ime.append([args[0], args[4], args.size()])
	d.field.text = "  is the post busy?  "
	d.field.text_changed.emit(d.field.text)
	d.field.grab_focus()
	_check(d.send_key.armed, "words in the field: the send key on")
	d.send_key.pressed.emit()
	var says := room.sent.filter(func(m): return m.t == "say")
	_check(says.size() == 1 and says[0].text == "is the post busy?" and says[0].epoch == 1, "the line goes to the room, trimmed: %s" % [says])
	_check(d.field.text == "" and not d.send_key.armed, "the field empties, the key off")
	_check(ime == [["", 0, 5]], "the keyboard is told the field is empty again, the caret alone and no selection end (V-2055) (%s)" % [ime])
	d.keep_text("try again")
	_check(ime.back() == ["try again", 9, 5], "words handed back: the keyboard told them too")
	d.field.release_focus()
	d.keep_text("")
	_check(ime.size() == 2, "the field not typed in: the keyboard is not touched")
	d.get_script().ime_sync = Callable()
	_check(d.field.keep_editing_on_text_submit, "return sends and keeps the keyboard for the next line (V-2055)")
	await _frames(2)
	var mine: Dictionary = chat.lines.back()
	var row: Control = d.row(int(mine.key))
	_check(mine.state == "sending" and row != null and is_equal_approx((row.find_child("Bubble", true, false) as Control).modulate.a, 0.6)
		and row.find_child("Sending", true, false) != null, "sending: the line faded, with a clock")
	room.say({"t": "say_result", "nonce": says[0].nonce, "ok": true, "msg": 500})
	room.say({"t": "said", "epoch": 1, "id": 1, "msg": 500, "text": "is the post busy?", "at": 1})
	await _frames(2)
	_check(chat.lines.back().state == "sent" and chat.lines.filter(func(l): return l.mine).size() == 1, "the server's said: sent, one line")
	_check(chat._bar_stale and (chat.bar_lines.get_children().back().get_node("Text") as RichTextLabel).get_parsed_text() != "You is the post busy?",
		"under the drawer the bar's lines wait (C-572)")
	var last: Control = chat._bar_line(chat.lines.back())
	_check((last.get_node("Text") as RichTextLabel).get_parsed_text() == "You is the post busy?", "the bar names the player `You`")
	last.free()
	await _until(func() -> bool: return chat.bubble(-1) != null and chat.bubble(-1).visible, 1.0)
	_check(chat.bubble(-1) != null and chat.bubble(-1).visible, "the player's own line over their head")
	# not in the room any more: Not sent, a tap sends it again
	d = chat.drawer
	d.field.text = "hello?"
	d.field.text_changed.emit(d.field.text)
	d.send_key.pressed.emit()
	var say: Dictionary = room.sent.back()
	room.say({"t": "say_result", "nonce": say.nonce, "ok": false, "code": "NOT_IN_ROOM"})
	await _frames(2)
	var failed: Dictionary = chat.lines.back()
	row = chat.drawer.row(int(failed.key))
	_check(failed.state == "failed" and row.find_child("NotSent", true, false) != null and (row.find_child("NotSent", true, false) as Label).text == "Not sent · tap to retry"
		and row.find_child("NotSentDot", true, false) != null, "refused (NOT_IN_ROOM): `Not sent · tap to retry` and the red !")
	room.sent.clear()
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	(row.find_child("Bubble", true, false) as Control).gui_input.emit(tap)
	await _frames(2)
	_check(room.sent.size() == 1 and room.sent[0].t == "say" and room.sent[0].text == "hello?" and chat.lines.back().state == "sending", "a tap sends it again")
	room.say({"t": "say_result", "nonce": room.sent[0].nonce, "ok": true, "msg": 501})
	room.say({"t": "said", "epoch": 1, "id": 1, "msg": 501, "text": "hello?", "at": 2})
	await _frames(2)
	# no answer at all: not sent after the wait
	chat.drawer.field.text = "anyone?"
	chat.drawer.field.text_changed.emit("anyone?")
	var real_wait: float = chat.SEND_WAIT_S
	chat.drawer.send_key.pressed.emit()
	await _until(func() -> bool: return chat.lines.back().state == "failed", real_wait + 2.0)
	_check(chat.lines.back().state == "failed", "no answer in %ds: not sent" % int(real_wait))
	# V-1967 1: the answer comes late after all: the same row is taken back by its nonce, no second line
	var late: Dictionary = room.sent.filter(func(m): return m.t == "say").back()
	var count: int = chat.lines.size()
	room.say({"t": "say_result", "nonce": late.nonce, "ok": true, "msg": 502})
	room.say({"t": "said", "epoch": 1, "id": 1, "msg": 502, "text": "anyone?", "at": 3})
	await _frames(2)
	_check(chat.lines.size() == count and chat.lines.back().state == "sent" and chat.lines.back().text == "anyone?"
		and chat.drawer.row(int(chat.lines.back().key)).find_child("NotSent", true, false) == null,
		"a late answer takes the `Not sent` line back: one sent line, nothing to retry")
	# a late refusal of a line already marked `Not sent` leaves it so
	chat.drawer.field.text = "later?"
	chat.drawer.field.text_changed.emit("later?")
	chat.drawer.send_key.pressed.emit()
	var later_say: Dictionary = room.sent.filter(func(m): return m.t == "say").back()
	chat.lines.back().state = "failed"
	room.say({"t": "say_result", "nonce": later_say.nonce, "ok": false, "code": "ONLINE_UNAVAILABLE"})
	await _frames(2)
	_check(chat.lines.back().state == "failed" and chat.lines.size() == count + 1, "a late failure keeps it `Not sent`")
	chat.lines.pop_back()
	chat._refresh_drawer()

func _refusals(pier: Node3D, room: RoomStub, terms: TermsStub) -> void:
	var chat: Control = pier.chat
	var d: Control = chat.drawer
	var count: int = chat.lines.size()
	for c in [["FILTERED", {}, "Can't send that · try rewording"], ["TOO_FAST", {"retry_after": 3}, "Slow down · try again in 3s"]]:
		d.field.text = "buy gold at example dot com"
		d.field.text_changed.emit(d.field.text)
		d.send_key.pressed.emit()
		var say: Dictionary = room.sent.back()
		var r := {"t": "say_result", "nonce": say.nonce, "ok": false, "code": c[0]}
		r.merge(c[1])
		room.say(r)
		await _frames(3)
		_check(chat.lines.size() == count and d.field.text == "buy gold at example dot com" and chat.toast.current_text() == c[2],
			"%s: no line, the words kept, `%s` (%s)" % [c[0], c[2], chat.toast.current_text()])
	_check(chat.waiting_s() == 3 and not d.send_key.armed and d.send_key.wait == 3, "TOO_FAST: the send key counts down 3")
	# C-572 (V-1988 S5): on a 360 wide phone the sentence keeps one line, the card wider than R1's 232, inside the screen.
	chat.send_ready_at = 0
	d.field.text = "buy gold at example dot com"
	d.field.text_changed.emit(d.field.text)
	d.send_key.pressed.emit()
	room.say({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "TOO_FAST", "retry_after": 10})
	await _frames(3)
	var card: Control = chat.toast.label().get_parent().get_parent().get_parent()
	_check(chat.toast.current_text() == "Slow down · try again in 10s" and chat.toast.label().get_line_count() == 1
		and card.size.x > ToastLayer.WIDTH and card.get_global_rect().end.x <= chat.size.x - UiTokens.SPACE_PAGE + 0.5,
		"`Slow down · try again in 10s` on one line at %d wide (%s)" % [int(chat.size.x), card.get_global_rect()])
	chat.send_ready_at = int(chat.ticks_ms.call()) + 3000
	await _frames(2)
	chat.send_ready_at = 0
	await _frames(2)
	_check(d.send_key.armed, "the wait over: the key on again")
	d.send_key.pressed.emit()
	room.say({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "TERMS_REQUIRED"})
	await _frames(3)
	_check(terms.refusals == 1 and terms.asked >= 4 and chat.lines.size() == count and d.field.text != "", "TERMS_REQUIRED: the terms again, the words kept, no line")
	# SEN-C-720: the server keeps no age answer for this account (or a no)
	var age_again := [0]
	chat.age_refused = func() -> void: age_again[0] += 1
	d.send_key.pressed.emit()
	room.say({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "AGE_GATE"})
	await _frames(3)
	_check(chat.lines.size() == count and d.field.text != "" and chat.toast.current_text() == "Chat isn't available for this account."
		and age_again[0] == 1 and terms.refusals == 1, "AGE_GATE: no line, the words kept, `%s`, the age sent again" % chat.toast.current_text())
	_check(Chat.code_removes("AGE_GATE"), "AGE_GATE takes a line marked not sent away too")
	d.send_key.pressed.emit()
	var until := int(Time.get_unix_time_from_system() * 1000.0) + 3600000
	room.say({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "MUTED", "until": until})
	await _frames(3)
	_check(chat.lines.size() == count and d.muted_strip.visible and not d.field.visible and not d.send_key.visible
		and d.muted_label.text == "You can't chat until %s" % Chat.until_text(until, until - 3600000), "MUTED: the field a grey strip, `%s`" % d.muted_label.text)
	_check((chat.pill_text as Label).text == "Muted until %s" % Chat.until_text(until, until - 3600000) and chat.pill_icon.texture == chat.LOCK_ICON,
		"the pill locked with the short line (C-568#50): `%s`" % (chat.pill_text as Label).text)
	d.close.pressed.emit()
	await _frames(2)
	_tap(chat.pill)
	await _frames(4)
	_check(chat.drawer == null, "muted: the pill opens nothing")
	chat.muted_until = int(Time.get_unix_time_from_system() * 1000.0) - 1
	await _frames(2)
	_check((chat.pill_text as Label).text == "Message" and chat.pill_icon.texture != chat.LOCK_ICON, "the mute over: the pill back")
	_tap(chat.pill)
	await _until(func() -> bool: return chat.drawer != null, 1.0)
	_check(chat.drawer != null and chat.drawer.field.visible and chat.drawer.field.text == "", "it opens again, the field empty (nothing typed is kept)")

func _report(pier: Node3D, room: RoomStub, api: ApiStub) -> void:
	var chat: Control = pier.chat
	var d: Control = chat.drawer
	var theirs: Array = chat.lines.filter(func(l): return int(l.peer) == 2)
	var pressed: Dictionary = theirs[0]
	var bubble: Control = d.row(int(pressed.key)).find_child("Bubble", true, false)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = Vector2(10, 10)
	bubble.gui_input.emit(down)
	await _until(func() -> bool: return d.menu_node() != null, 1.0)
	_check(d.menu_node() != null and (d.menu_node().find_child("Report", true, false) as Label).text == "Report"
		and (bubble.get_theme_stylebox(&"panel") as StyleBoxFlat).border_width_left == 2, "a long press: the line outlined and a menu with Report only")
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = true
	(d.menu_node().find_child("Report", true, false) as Control).gui_input.emit(up)
	await _frames(3)
	var rd: Control = pier.safety.stack.drawer()
	_check(rd != null and rd.name == "ReportDrawer" and chat.drawer == null, "Report: the Report drawer in the chat's place")
	var reasons: Array = rd.rows.keys()
	_check(reasons == ["harassment", "offensive_message", "cheating", "offensive_name", "other"]
		and (rd.rows.offensive_message.find_child("Text", true, false) as Label).text == "Offensive chat", "the chat's reasons, Offensive chat among them: %s" % [reasons])
	_check(rd.lines.size() == theirs.size() and int(rd.lines[0].msg) == int(theirs.back().msg) and rd.attached() == [int(pressed.msg)],
		"Attach messages: Mia's lines, latest first, the pressed one ticked: %s" % [rd.attached()])
	_check((rd.find_child("Attach", true, false).find_child("Title", false, false) as Label).text == "Attach messages", "titled Attach messages")
	rd.choose("offensive_message")
	rd.submit.activated.emit()
	await _until(func() -> bool: return chat.drawer != null, 1.0)
	_check(api.reports.size() == 1 and api.reports[0] == {"peer": 2, "reason": "offensive_message", "messages": [int(pressed.msg)]},
		"sent with the line's id: %s" % [api.reports])
	_check(chat.drawer != null and pier.safety.stack.drawer() == chat.drawer and pier.safety.toast.current_text() == "Report sent", "then back to the chat, `Report sent`")

func _block_and_layers(pier: Node3D, room: RoomStub, api: ApiStub) -> void:
	var chat: Control = pier.chat
	chat.drawer.close.pressed.emit()
	await _frames(2)
	var sent_lines: Array = chat.lines.filter(func(l): return l.state == "sent")
	var bar_last: Control = chat.bar_lines.get_children().back()
	_check(not chat._bar_stale and chat.bar_lines.get_child_count() == 3
		and (bar_last.get_node("Text") as RichTextLabel).get_parsed_text().ends_with(str(sent_lines.back().text)),
		"the drawer closed: the bar's lines rebuilt with the latest (%s)" % (bar_last.get_node("Text") as RichTextLabel).get_parsed_text())
	pier.safety.confirm_block(3)
	await _frames(2)
	pier.safety._confirm.move_pressed.emit()
	await _frames(4)
	_check(api.blocks == [3] and not chat.lines.any(func(l): return int(l.peer) == 3), "Block: their lines go at once")
	var kept: int = chat.lines.size()
	room.connection_changed.emit(false)
	await _frames(2)
	_check(not chat.bar.visible, "a dropped connection: the bar goes")
	_join(pier, room, 1, true)
	await _frames(3)
	_check(chat.bar.visible and chat.lines.size() == kept, "back into the same layer: the bar and the lines")
	_join(pier, room, 2, false)
	await _frames(3)
	_check(chat.bar.visible and chat.lines.is_empty(), "a new layer: the lines cleared")
	_said(room, 2, "hi from layer 2")
	await _frames(2)
	room.say({"t": "say_result", "nonce": 0, "ok": false, "code": "CHAT_CLOSED"})
	pier.suspend()
	await _frames(2)
	_check(not chat.bar.visible and chat.lines.is_empty() and chat.drawer == null, "a page over the pier: the chat closes, nothing kept")
	pier.resume()
	_join(pier, room, 1, false, false)
	await _frames(2)
	_check(not chat.bar.visible, "a room whose channel is closed: no bar")

## SEN-C-568: a muted player comes in (joined's `muted_until`): the pill a lock with its time from the start, opening
## nothing; a join that no longer says it (lifted meanwhile) unlocks it; the time over, `Message` and it opens again.
func _muted_join(pier: Node3D, room: RoomStub) -> void:
	var chat: Control = pier.chat
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var until := now + 26 * 3600000
	_join(pier, room, 1, false, true, {"muted_until": until})
	await _frames(3)
	var text: String = (chat.pill_text as Label).text
	_check(chat.bar.visible and chat.muted() and chat.pill_icon.texture == chat.LOCK_ICON and text == "Muted until %s" % Chat.until_text(until, now)
		and text != "Muted until %s" % Chat.clock_text(until), "muted on the way in: the pill locked at once, `%s`" % text)
	await _pill_fits(chat)
	_tap(chat.pill)
	await _frames(4)
	_check(chat.drawer == null and not chat.send("hi"), "the locked pill opens nothing, nothing can be sent")
	_join(pier, room, 1, true, true)
	await _frames(2)
	_check(not chat.muted() and (chat.pill_text as Label).text == "Message" and chat.pill_icon.texture != chat.LOCK_ICON,
		"a join without it (lifted meanwhile): `Message` again")
	_join(pier, room, 1, true, true, {"muted_until": int(Time.get_unix_time_from_system() * 1000.0) + 400})
	await _frames(2)
	_check(chat.muted() and chat.pill_icon.texture == chat.LOCK_ICON, "muted again till a moment from now")
	await _until(func() -> bool: return (chat.pill_text as Label).text == "Message", 3.0)
	_check(not chat.muted() and chat.pill_icon.texture != chat.LOCK_ICON, "the time over: the pill back")
	_tap(chat.pill)
	await _until(func() -> bool: return chat.drawer != null, 1.0)
	_check(chat.drawer != null and chat.drawer.field.visible, "and it opens, the field there to type in")
	chat.drawer.close.pressed.emit()
	await _frames(2)

## V-2038: the locked pill shows its whole line, never cut with …: the three forms drawn in the pill as it is (246 wide),
## and the widest any month, day or time can make, measured in the pill's own font against its text's laid-out width.
func _pill_fits(chat: Control) -> void:
	var label: Label = chat.pill_text
	var font := label.get_theme_font(&"font")
	var px := label.get_theme_font_size(&"font_size")
	var width := func(t: String) -> float: return font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60000
	var noon := 1796731200000 - bias   # 2026-12-08 12:00 local
	var late := noon + (10 * 60 + 57) * 60000
	var real_now: Callable = chat.now_ms
	# C-757: the join's own mute put back after, or the last fixed time (2026-12-12 22:57 local) is left in place, over
	# by the real clock since then: the pill unlocks and opens.
	var real_until: int = chat.muted_until
	chat.now_ms = func() -> int: return noon
	var drawn: Array = []
	for at in [late, late + 86400000, late + 4 * 86400000]:
		chat.muted_until = at
		chat._refresh_bar()
		await _frames(2)
		var room_w: float = label.size.x
		drawn.append("`%s` %.1f/%.1f" % [label.text, width.call(label.text), room_w])
		_check(width.call(label.text) <= room_w and label.get_global_rect().end.x <= chat.pill.get_global_rect().end.x + 0.5
			and is_equal_approx(chat.pill.size.x, 246.0), "the pill shows `%s` whole (%.1f of %.1f wide)" % [label.text, width.call(label.text), room_w])
	chat.now_ms = real_now
	chat.muted_until = real_until
	chat._refresh_bar()
	var widest := ""
	for h in 24:
		for m in 60:
			var t := "Muted until tomorrow %02d:%02d" % [h, m]
			if width.call(t) > width.call(widest): widest = t
	var clock := widest.substr(widest.length() - 5)
	for month in ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]:
		for day in range(1, 32):
			var t := "Muted until %s %d, %s" % [month, day, clock]
			if width.call(t) > width.call(widest): widest = t
	print("ROOM_CHAT pill widths: %s; widest `%s` %.1f of %.1f" % [", ".join(drawn), widest, width.call(widest), label.size.x])
	_check(width.call(widest) <= label.size.x, "the widest end any day can bring fits: `%s` %.1f of %.1f" % [widest, width.call(widest), label.size.x])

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
	_check(chat.muted() and chat.pill_icon.texture == chat.LOCK_ICON and (chat.pill_text as Label).text == "Muted until %s" % Chat.until_text(until, int(chat.now_ms.call()))
		and friends.muted_until == until, "the server's chat_mute: the pill locked at once with its line, the friends service told")
	room.say({"t": "chat_mute", "until": 0})
	await _frames(2)
	_check(not chat.muted() and (chat.pill_text as Label).text == "Message" and friends.muted_until == 0, "let off early (until 0): `Message` again")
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
	_check(not chat.muted() and (chat.pill_text as Label).text == "Message" and friends.muted_until == 0,
		"a join with muted_until 0 (lifted while away): the shared mute let off too")
