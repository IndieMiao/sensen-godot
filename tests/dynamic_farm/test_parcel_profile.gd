extends SceneTree
## C-128: the map's Profile entry opens the profile, Settings and dressing room over the real map scene; C-108: the
## profile and the dressing room in the v3 design (C-85 pages ① and ②). C-293: the entry is the account chip at the top
## right (no profile key, no Back key), the locate key is My home's glass key, the profile shows the dressing room's
## background. Over the real map scene
## (no native map: the map stops after building its panels), with the real AppRouter and Avatar. Headless; the outfit is
## saved under a test user directory and the telemetry choice is put back as it was.
## Loaded at run time: these use autoloads (Avatar, Localization), which a preload here would compile before.
var ProfilePage: GDScript
var SettingsPage: GDScript
var MapUsage: GDScript
var Kind := {}

## The map plugin's telemetry methods (GodotMapPlugin.kt), for MapUsage.restore (C-272).
class FakeMapPlugin extends RefCounted:
	var on := true
	var calls: Array = []
	func isTelemetryEnabled() -> bool: return on
	func setTelemetryEnabled(value: bool) -> void:
		calls.append(value)
		on = value

var checks := 0
var failures := 0

func _initialize() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL timed out")
		print("PARCEL PROFILE ", checks - failures, "/", checks + 1)
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func row(page: Node, row_name: String) -> Node:
	return page.find_child(row_name, true, false)

## C-678 (C-85 ③, C-84 §5): Settings › General › `Reduce motion`, off by default. A tap takes effect at once (the next
## motion is its 120 fade) and is saved on this device, so the next start reads it back; Settings opened again shows it;
## a second tap turns it off the same way.
func check_reduce_motion(host: Node, settings: Control) -> void:
	var motion: UiSettingRow = row(settings, "ReduceMotion")
	verify(not motion.on and not UiMotion.reduced, "Reduce motion: off by default")
	(motion.find_child("Hit", true, false) as Button).pressed.emit()
	verify(motion.on and UiMotion.reduced, "a tap turns it on at once")
	var cfg := ConfigFile.new()
	verify(cfg.load(UiMotion.PREFS) == OK and bool(cfg.get_value("motion", "reduced", false)) and UiMotion.saved(),
		"and keeps it on this device for the next start (%s)" % UiMotion.PREFS)
	var panel := Control.new()
	panel.size = Vector2(100, 100)
	root.add_child(panel)
	UiMotion.panel_in(panel)
	await create_timer(0.05).timeout
	verify(panel.scale == Vector2.ONE and panel.modulate.a > 0.0 and panel.modulate.a < 1.0,
		"on: a panel no longer grows, it fades in (%.2f)" % panel.modulate.a)
	await create_timer(UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS)).timeout
	verify(is_equal_approx(panel.modulate.a, 1.0), "within 120 ms")
	panel.free()
	var again: Control = host.open_settings()
	await process_frame
	verify(row(again, "ReduceMotion").on, "Settings opened again shows it on")
	host.back(); await process_frame
	verify(host.top() == settings, "back to the first Settings")
	(motion.find_child("Hit", true, false) as Button).pressed.emit()
	verify(not motion.on and not UiMotion.reduced and not UiMotion.saved(), "a second tap turns it off and keeps that")

## C-677 (C-85 ③-A, the owner's SEN-Q-124): the dynamic farm's Settings in the v3 page type. `profile_back` is the
## profile's ‹ (the back keeps its place from the profile to Settings).
func check_paper_settings(settings: Control, profile_back: Rect2, host: Control) -> void:
	var Page: GDScript = settings.get_script()
	verify(settings.paper, "C-677: the dynamic farm's Settings is a v3 page")
	var header: Control = settings.header
	var back: Control = header.get_child(0)
	var tag: Control = header.get_child(1)
	verify(header.paper and back is UiGlassButton and tag is UiTagPill and tag.text == "Settings",
		"the top bar: a back disc and the `Settings` name tag")
	verify(back.get_global_rect() == profile_back, "the back where the profile's is (%s, %s)" % [back.get_global_rect(), profile_back])
	var disc: UiStyleBox = back.get_theme_stylebox(&"normal")
	verify(disc.bg_color == UiTokens.COLOR_SURFACE_RAISED and is_equal_approx(disc.visible_rect(Rect2(Vector2.ZERO, back.size)).size.x, 40.0)
		and disc.shadow_color == UiTokens.ELEVATION_E1_COLOR, "a white Ø40 disc with the e1 shadow in a 44 hit area")
	var licenses: Control = row(settings, "Licenses")
	var card: PanelContainer = licenses.get_parent().get_parent().get_parent()
	var box: UiStyleBox = card.get_theme_stylebox(&"panel")
	var clip: UiStyleBox = (card.get_child(0) as Control).get_theme_stylebox(&"panel")
	verify(box.bg_color == UiTokens.COLOR_SURFACE_RAISED and box.corner_radius == Vector4.ONE * 16.0
		and is_zero_approx(box.border_width) and clip.bg_color == Page.PAPER_DIVIDER,
		"lists in white radius-16 cards, no stroke, rows on #EFEDE6 lines")
	verify(is_equal_approx(card.get_global_rect().position.x, 12.0) and is_equal_approx(settings.size.x - card.get_global_rect().end.x, 12.0),
		"12 from each side of the screen (%s)" % card.get_global_rect())
	for r in settings.find_children("*", "UiSettingRow", true, false):
		verify(is_equal_approx(r.size.y, 48.0) and r.size.x == card.size.x - 0.0, "%s: a 48 row as wide as its card" % r.name)
	var policy: Control = row(settings, "PrivacyPolicy")
	verify(is_equal_approx(licenses.get_global_rect().position.y - policy.get_global_rect().end.y, 1.0), "rows 1 apart")
	var title: Label = policy.find_child("Title", true, false)
	verify(title.theme_type_variation == UiTokens.STYLE_TYPE_BODY_BOLD and title.get_theme_font_size(&"font_size") == 14,
		"row titles Bold 14")
	var chevron: Label = policy.find_child("Chevron", true, false)
	verify(chevron.get_theme_color(&"font_color") == Page.PAPER_CHEVRON, "the small #B3B0A6 ›")
	var legal: Label = settings.find_child("Group Legal", true, false)
	var privacy_title: Label = settings.find_child("Group Privacy", true, false)
	verify(legal != null and legal.uppercase and legal.text == "Legal" and legal.theme_type_variation == UiTokens.STYLE_CAPTION_XB12
		and legal.get_theme_color(&"font_color") == UiTokens.COLOR_TEXT_MUTED, "group titles ExtraBold 12 upper case, muted; the words as before")
	var general_title: Label = settings.find_child("Group General", true, false)
	verify(general_title != null and general_title.text == "General" and general_title.get_index() < privacy_title.get_index()
		and is_equal_approx(general_title.get_global_rect().position.y, header.get_global_rect().end.y + 12.0),
		"C-678: the first group, 12 under the top bar, is General (C-85 ③), before Privacy")
	verify(is_equal_approx(card.get_global_rect().position.y - legal.get_global_rect().end.y, 6.0), "6 between a group title and its card")
	var visits: UiSettingRow = row(settings, "FarmVisits")
	var blocked: UiSettingRow = row(settings, "BlockedPlayers")
	verify(visits != null and visits._pill != null and visits._switch.size == Vector2(44, 26) and visits.find_child("Icon", true, false) != null
		and blocked.find_child("Icon", true, false) != null, "Privacy rows with their icon, Farm visits with the v3 44 × 26 switch")
	verify(is_equal_approx(legal.get_global_rect().position.y - blocked.get_parent().get_parent().get_parent().get_global_rect().end.y, 16.0),
		"16 between a card and the next group's title")
	var out: UiCommandButton = row(settings, "SignOut")
	var del: Button = row(settings, "DeleteAccount")
	verify(is_equal_approx(out.size.y, 44.0) and is_equal_approx(out.size.x, card.size.x) and out.kind == UiCommandButton.Kind.SECONDARY,
		"Sign out: the 44 outlined key, the lists' width")
	verify(del.text == "Delete account" and del.get_theme_color(&"font_color") == UiTokens.COLOR_ACTION_DANGER and is_equal_approx(del.size.y, 44.0),
		"Delete account: the danger text link, a 44 touch height")
	var motion: UiSettingRow = row(settings, "ReduceMotion")
	verify(motion != null and motion.kind == UiSettingRow.Kind.TOGGLE and motion.find_child("Title", true, false).text == "Reduce motion"
		and motion.get_parent().get_parent().get_parent() == general_title.get_parent().get_child(general_title.get_index() + 2),
		"C-678: General holds the one switch `Reduce motion` (C-85 ③'s words)")
	verify(motion._pill != null and motion._switch.size == Vector2(44, 26) and motion.on == UiMotion.reduced
		and (motion.find_child("Icon", true, false) as TextureRect).texture == Page.PAPER_ICONS["ReduceMotion"],
		"C-678: the v3 switch showing the switch's state, the design's wind icon first")
	var no_general: Control = Page.settings("", 0.0, 0.0, {}, "", Page.BLOCKED_UNREAD, false, "", "x", "", "", "", false, [], true)
	verify(no_general.find_child("Group General", true, false) == null, "no General group when no row is given")
	no_general.free()
	await check_sound_row(settings, card, host)
	await check_music_row(settings, host)
	var slot := UiSettingRow.new(UiSettingRow.Kind.TOGGLE, "General row")
	var with_general: Control = Page.settings("", 0.0, 0.0, {}, "", Page.BLOCKED_UNREAD, false, "", "x", "", "", "", false, [], true, [slot])
	var general: Node = with_general.find_child("Group General", true, false)
	verify(general != null and general.get_index() < with_general.find_child("Group Privacy", true, false).get_index()
		and slot._pill != null, "a General row given: its group before Privacy, in the paper look")
	with_general.free()
	var scroll: ScrollContainer = settings.scroll
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
	await process_frame
	await process_frame
	verify(del.get_global_rect().end.y <= scroll.get_global_rect().end.y and out.get_global_rect().end.y <= scroll.get_global_rect().end.y
		and del.get_global_rect().position.y >= scroll.get_global_rect().position.y, "scrolled to the end: Delete account and Sign out show")
	scroll.scroll_vertical = 0
	await process_frame

## C-689 (SEN-C-675 ③): General's one row, `Sound` (C-689#7), a 0–100 slider at the kept volume (80 with none kept); a
## drag is heard at once and kept when it ends, the left end mutes the SFX bus, Settings opened again shows it.
func check_sound_row(settings: Control, card: Control, host: Control) -> void:
	var sound: UiSettingRow = row(settings, "Sound")
	var general_title: Label = settings.find_child("Group General", true, false)
	verify(sound != null and sound.kind == UiSettingRow.Kind.SLIDER and sound.find_child("Title", true, false).text == "Sound"
		and general_title.text == "General" and sound.find_child("Line", true, false) == null and sound.find_child("Value", true, false) == null,
		"General: the `Sound` slider, no line or number")
	var motion: Node = row(settings, "ReduceMotion")
	verify(sound.get_parent() == motion.get_parent() and sound.get_parent().get_child_count() == 3 and sound.get_index() == motion.get_index() + 1
		and sound.find_child("Hit", true, false) == null, "General's second row, after Reduce motion (of three, SEN-C-814); the row itself is no button")
	var icon: TextureRect = sound.find_child("Icon", true, false)
	var motion_icon: TextureRect = motion.find_child("Icon", true, false)
	var title_x: float = sound.find_child("Title", true, false).get_global_rect().position.x
	verify(icon != null and icon.texture == settings.get_script().PAPER_ICONS["Sound"] and icon.get_global_rect() == Rect2(motion_icon.get_global_rect().position.x,
		icon.get_global_rect().position.y, 16, 16) and is_equal_approx(title_x, motion.find_child("Title", true, false).get_global_rect().position.x),
		"its speaker icon where Reduce motion's wind is, the two titles on one line (%.1f)" % title_x)
	verify(sound.level == 80 and sound.slider.min_value == 0 and sound.slider.max_value == 100, "80% with nothing kept, 0 to 100")
	var bar := sound.slider.get_global_rect()
	verify(bar.size == Vector2(148, 44) and is_equal_approx(card.get_global_rect().end.x - bar.end.x, 16.0)
		and bar.position.y >= sound.get_global_rect().position.y and bar.end.y <= sound.get_global_rect().end.y,
		"the slider 148 wide with a 44 touch height, 16 from the card's right, inside its 48 row (%s)" % bar)
	var grabber: Texture2D = sound.slider.get_theme_icon(&"grabber")
	var clear := grabber.get_image()
	verify(grabber.get_size() == Vector2(22, 22) and clear.get_pixel(0, 0).a == 0.0 and clear.get_pixel(11, 11).a == 0.0,
		"Slider's own grabber a clear 22 image: only the drawn knob shows (no placeholder checker)")
	var bus := SfxBus.ensure()
	# A real tap on the track's middle (the knob's travel is 148 less its 22): there at once, kept on release.
	var at := bar.position + Vector2(11.0 + 0.5 * (148.0 - 22.0), 22.0)
	for down in [true, false]:
		var tap := InputEventMouseButton.new()
		tap.button_index = MOUSE_BUTTON_LEFT
		tap.pressed = down
		tap.position = at
		tap.global_position = at
		root.push_input(tap, true)   # canvas coordinates
		await process_frame
	verify(sound.level == 50 and SfxBus.percent() == 50 and is_equal_approx(AudioServer.get_bus_volume_db(bus), linear_to_db(50.0 / 80.0)),
		"a tap on the track's middle: 50%%, heard and kept (%d, kept %d)" % [sound.level, SfxBus.percent()])
	sound.slider.drag_started.emit()
	sound.slider.value = 30
	verify(SfxBus.percent() == 50 and is_equal_approx(AudioServer.get_bus_volume_db(bus), linear_to_db(30.0 / 80.0)),
		"dragging: heard at 30% at once, the 50 still kept")
	sound.slider.value = 0
	sound.slider.drag_ended.emit(true)
	verify(AudioServer.is_bus_mute(bus) and SfxBus.percent() == 0, "let go at the left end: the bus muted, 0 kept")
	var again: Control = host.open_settings()
	await process_frame
	verify(row(again, "Sound").level == 0, "Settings opened again: the slider at the kept 0")
	host.back()
	await process_frame
	sound.slider.value = 80
	sound.slider.drag_ended.emit(true)
	verify(SfxBus.percent() == 80 and not AudioServer.is_bus_mute(bus) and is_zero_approx(AudioServer.get_bus_volume_db(bus)),
		"back to 80%: unmuted at 0 dB")

## SEN-C-814: General's third row, `Music` under `Sound`: the same slider on the Music bus, its own volume kept next to
## Sound's (80 with none kept); a drag is heard at once and kept when it ends, the left end mutes the Music bus, and the
## two sliders never move each other's bus or kept volume.
func check_music_row(settings: Control, host: Control) -> void:
	var sound: UiSettingRow = row(settings, "Sound")
	var music: UiSettingRow = row(settings, "Music")
	verify(music != null and music.kind == UiSettingRow.Kind.SLIDER and music.find_child("Title", true, false).text == "Music"
		and music.get_parent() == sound.get_parent() and music.get_index() == sound.get_index() + 1,
		"General's third row, under Sound: the `Music` slider")
	var icon: TextureRect = music.find_child("Icon", true, false)
	var sound_icon: TextureRect = sound.find_child("Icon", true, false)
	verify(icon != null and icon.texture == settings.get_script().PAPER_ICONS["Music"] and icon.get_global_rect().size == Vector2(16, 16)
		and is_equal_approx(icon.get_global_rect().position.x, sound_icon.get_global_rect().position.x)
		and music.slider.get_global_rect().size == sound.slider.get_global_rect().size
		and is_equal_approx(music.slider.get_global_rect().position.x, sound.slider.get_global_rect().position.x),
		"its music-note icon and slider where Sound's are")
	verify(music.level == 80 and MusicBus.percent() == 80 and music.slider.min_value == 0 and music.slider.max_value == 100,
		"80% with nothing kept, 0 to 100")
	var bus := MusicBus.ensure()
	var sfx := SfxBus.ensure()
	SfxBus.set_percent(60)
	music.slider.drag_started.emit()
	music.slider.value = 20
	verify(MusicBus.percent() == 80 and is_equal_approx(AudioServer.get_bus_volume_db(bus), linear_to_db(20.0 / 80.0)),
		"dragging: the music heard at 20% at once, 80 still kept")
	music.slider.value = 0
	music.slider.drag_ended.emit(true)
	verify(AudioServer.is_bus_mute(bus) and MusicBus.percent() == 0, "let go at the left end: the Music bus muted, 0 kept")
	verify(not AudioServer.is_bus_mute(sfx) and SfxBus.percent() == 60 and is_equal_approx(AudioServer.get_bus_volume_db(sfx), linear_to_db(60.0 / 80.0))
, "the sounds untouched: Sound still at its 60, unmuted")
	SfxBus.set_percent(0)
	verify(AudioServer.is_bus_mute(sfx) and AudioServer.is_bus_mute(bus) and MusicBus.percent() == 0, "Sound to 0 leaves Music as it was")
	music.slider.value = 50
	music.slider.drag_ended.emit(true)
	verify(not AudioServer.is_bus_mute(bus) and MusicBus.percent() == 50 and SfxBus.percent() == 0 and AudioServer.is_bus_mute(sfx),
		"Music back to 50 while Sound stays muted")
	var again: Control = host.open_settings()
	await process_frame
	verify(row(again, "Music").level == 50 and row(again, "Sound").level == 0, "Settings opened again: each slider at its own kept volume")
	host.back()
	await process_frame
	music.slider.value = 80
	music.slider.drag_ended.emit(true)
	SfxBus.set_percent(80)
	verify(MusicBus.percent() == 80 and is_zero_approx(AudioServer.get_bus_volume_db(bus)) and SfxBus.percent() == 80,
		"both back to 80%: 0 dB")

## C-755: the Version row's words from what Android gave — BuildConfig's (the gradle build's), else the package
## record's (read on Android 17, not on Android 12), each part on its own — and never "" on Android: without a name the
## code, without either `Unknown`. Off Android version_line() is "" and Settings has no Version row (above).
func check_version_text() -> void:
	var Host: GDScript = load("res://scenes/dynamic_farm/parcel_profile.gd")
	var build := {"name": "0.4.13", "code": 2026112907}
	verify(Host.version_text(build, {"name": "0.4.13", "code": 2026112907}) == "0.4.13 (2026112907)",
		"both read: `0.4.13 (2026112907)`, as on Android 17")
	verify(Host.version_text(build, {"code": 2026112907, "failed": "invokeWithArguments -"}) == "0.4.13 (2026112907)",
		"Android 12: the package's name unread, BuildConfig's shows the same words")
	verify(Host.version_text({}, {"name": "0.4.13", "code": 2026112907}) == "0.4.13 (2026112907)",
		"no BuildConfig: the package record's")
	verify(Host.version_text({"name": "", "code": 0}, {"name": "0.4.13", "code": 2026112907}) == "0.4.13 (2026112907)",
		"an empty BuildConfig gives way part by part")
	verify(Host.version_text({"name": "0.4.13"}, {"code": 2026112907}) == "0.4.13 (2026112907)",
		"the name from one, the code from the other")
	verify(Host.version_text({}, {"code": 2026112907, "failed": "invokeWithArguments -"}) == "2026112907",
		"no name anywhere: the code alone")
	verify(Host.version_text({"name": "0.4.13"}, {"failed": "context"}) == "0.4.13", "no code anywhere: the name alone")
	verify(Host.version_text({}, {"failed": "context"}) == "Unknown", "nothing read: `Unknown`, the row stays")
	verify(Host.version_line() == "", "off Android: no version, no row")
	for words in ["0.4.13 (2026112907)", "2026112907", "Unknown"]:
		var page: Control = SettingsPage.settings(words)
		var version: Node = row(page, "Version")
		var labels: Array = version.find_children("*", "Label", true, false).map(func(l: Label): return l.text) if version != null else []
		verify(labels == ["Version", words], "Settings › Legal shows `Version %s` %s" % [words, labels])
		page.free()

func idle(rig: Node) -> void:
	for i in 900:
		if not rig.is_busy(): return
		await process_frame

func _run() -> void:
	ProfilePage = load("res://scenes/dynamic_farm/parcel_profile_page.gd")
	SettingsPage = load("res://scenes/p0/panels/p0_settings_page.gd")
	MapUsage = load("res://scenes/map_poc/map_usage.gd")
	Kind = SettingsPage.get_script_constant_map()["Kind"]
	check_version_text()
	var router: Node = root.get_node("AppRouter")
	var avatar: Node = root.get_node("Avatar")
	var saved_store: String = avatar.store.base_dir
	var saved_user: String = avatar.user_id
	# C-672: the outfits' folder, one per process (the project's checkouts on a machine share user://); removed at the end.
	var outfits := "user://test_parcel_profile_%d" % OS.get_process_id()
	avatar.store.base_dir = outfits
	# C-689: the Sound volume (and SEN-C-814's Music, the same file) kept in a file of this process's own, removed at the end.
	var sound_store := "user://test_parcel_profile_sound_%d.cfg" % OS.get_process_id()
	var sound_was := SfxBus.store_path
	SfxBus.store_path = sound_store
	avatar.user_id = "c128"
	var telemetry: bool = MapUsage.saved()
	var telemetry_file := FileAccess.file_exists(str(MapUsage.PREFS))
	# C-678: Reduce motion is put back as it was (the switch and this device's saved choice).
	var motion_was := UiMotion.reduced
	var motion_file := FileAccess.get_file_as_string(UiMotion.PREFS) if FileAccess.file_exists(UiMotion.PREFS) else ""
	UiMotion.reduced = false
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	# Signed in with no name (C-293: the account chip opens the profile only for an account); offline, nothing is sent.
	var net: Node = root.get_node("Net")
	var token_was: String = net.account.token
	var user_was: String = net.account.user_id
	net.account.token = "c293"; net.account.user_id = "u-c293"
	var map: Control = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(map)
	current_scene = map
	# C-133: the map has no player of its own; the saved outfit's parts start loading as it opens.
	var outfit: Array[String] = []
	for id in avatar.load_outfit().slots.values():
		if not str(id).is_empty(): outfit.append(str(id))
	verify(not outfit.is_empty() and outfit.all(func(id): return avatar.loader.loading(id) or avatar.cache.get_part(id) != null),
		"the map starts loading the saved outfit as it opens")
	await process_frame
	var entry: Button = map.find_child("Account", true, false)
	var locate: Button = map.find_child("MapLocate", true, false)
	var home: Button = map.find_child("MyHome", true, false)
	verify(entry != null and entry.is_visible_in_tree() and not entry.disabled and map._avatar.visible and entry.text == "Signed in",
		"the account chip shows the avatar (%s, %s, %s, %s)" % [entry.text if entry else "-", entry.is_visible_in_tree() if entry else false,
		entry.disabled if entry else true, map._avatar.visible])
	verify(entry.get_global_rect().end.x > map.size.x - 40.0 and entry.get_global_rect().position.y < 80.0, "at the top right")
	verify(map.find_child("MapProfile", true, false) == null and map.find_child("Back", true, false) == null,
		"no profile key at the bottom left and no Back key (C-293)")
	verify(locate is UiGlassButton and home is UiGlassButton and locate.theme_type_variation == home.theme_type_variation
		and locate.size == home.size and locate.get_theme_color(&"icon_normal_color") == home.get_theme_color(&"icon_normal_color"),
		"the locate key is My home's dark glass key, white glyph (LOCK-24 look, C-293)")
	var disc_edge := (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
	verify(is_equal_approx(locate.get_global_rect().end.x - disc_edge, map.size.x - UiTokens.SIZE_SCREEN_EDGE)
		and is_equal_approx(map._bottom.position.y - (locate.get_global_rect().end.y - disc_edge), map.LOCATE_GAP),
		"its disc where the key was: on the margin, 12 over the bottom column")
	# A tap while the outfit still loads (a cold start's first seconds): the key holds, the profile opens with its figure.
	avatar.cache.clear()
	verify(not avatar.warm_saved_outfit().is_empty() and avatar.warming(), "cold again: the outfit is loading")
	entry.pressed.emit()
	verify(map._profile == null and entry.disabled, "a tap while it loads holds the key; no profile without its figure yet")
	entry.pressed.emit()
	for i in 900:
		if map._profile != null: break
		await process_frame
	verify(not avatar.warming() and outfit.all(func(id): return avatar.cache.get_part(id) != null), "once it has loaded")
	var host: Control = map._profile
	verify(host != null and host.get_parent() == map and host.pages.size() == 1, "Profile opens the profile over the map, once")
	var figure: Node = host.top().preview.rig
	await process_frame
	verify(figure != null and figure.visible and not figure.is_busy(), "the figure shows on the profile's first frame")
	verify(not map._hud.visible, "the map's panels hide under the profile")
	verify(TranslationServer.get_locale() == "en", "the pages show in English while open")
	var profile: Control = host.top()
	verify(profile.get_script() == ProfilePage and profile.is_visible_in_tree(), "the v3 full-screen profile (C-108)")
	verify(profile.name_label.text == "You", "no account: the name reads You")
	verify(profile.find_children("*", "UiSkillCard", true, false).is_empty(), "no skill cards (no skills here)")
	verify(profile.farm_card == null and profile.find_child("SectionMyfarm", true, false) == null, "no home yet: no My farm")
	verify(profile.find_children("*", "UiNeedTile", true, false).is_empty(), "no collections")
	verify(profile.preview != null and profile.edit_look_button != null, "the outfit preview and Edit look stay")
	# C-616: the figure's transparent render is drawn premultiplied over the room, so its edge leaves no dark rim.
	var blend := profile.preview.material as ShaderMaterial
	verify(blend != null and blend.shader.code.contains("blend_premul_alpha"), "the figure lands on the room premultiplied")
	verify(profile.preview.viewport.msaa_3d == Viewport.MSAA_4X, "the figure is anti-aliased 4x, as the dressing room")
	# ①-A/D: glass ‹, the Profile tag, a glass gear; the hero 330 high, the paper from 300; Edit look a 32 white pill.
	var bar: HBoxContainer = profile.top_bar
	verify(bar.get_child(0) is UiGlassButton and bar.get_child(1) is UiTagPill and (bar.get_child(1) as UiTagPill).text == "Profile"
		and bar.get_child(bar.get_child_count() - 1) is UiGlassButton, "top bar: glass back, Profile tag, glass gear")
	verify(is_equal_approx(bar.offset_top, 8.0) and bar.get_child(0).get_global_rect().size == Vector2(44, 44), "the bar 8 down, 44 hit areas")
	var hero: Control = profile.find_child("Hero", true, false)
	verify(hero != null and is_equal_approx(hero.size.y, 330.0), "the hero is 330 high")
	var backdrop: TextureRect = hero.find_child("Room", false, false)
	verify(backdrop != null and hero.find_child("Sky", false, false) == null and hero.clip_contents, "the hero shows a room, no sky")
	verify(is_equal_approx(backdrop.size.x, hero.size.x) and backdrop.position.y <= 0.0 and backdrop.get_rect().end.y >= hero.size.y
		and is_equal_approx(backdrop.position.y + backdrop.size.y * ProfilePage.ROOM_FLOOR, ProfilePage.FLOOR_Y),
		"as wide as the page, covering the hero, the floor just over the feet %s" % backdrop.get_rect())
	await create_timer(0.4).timeout
	var paper: Control = profile.find_child("Paper", true, false)
	verify(is_equal_approx(paper.position.y, 300.0) and is_equal_approx(paper.modulate.a, 1.0), "the paper rose to 300 and faded in")
	verify(profile.preview.get_parent().scale.is_equal_approx(Vector2.ONE), "the figure eased to ×1")
	var pill: Control = profile.edit_look_button.get_node("Pill")
	verify(is_equal_approx(pill.get_global_rect().size.y, 32.0) and is_equal_approx(profile.edit_look_button.get_global_rect().size.y, 44.0)
		and is_equal_approx(pill.get_global_rect().position.y, 252.0), "Edit look: a 32 pill at 252 in a 44 hit area %s %s" % [pill.get_global_rect(), profile.edit_look_button.get_global_rect()])
	verify(is_equal_approx(profile.get_global_rect().end.x - profile.edit_look_button.get_global_rect().end.x, 16.0), "16 from the right")
	var profile_back: Rect2 = (bar.get_child(0) as Control).get_global_rect()
	profile.settings_pressed.emit()
	await process_frame
	var settings: Control = host.top()
	verify(settings.get_script() == SettingsPage and settings.kind == Kind.SETTINGS and not profile.visible, "the gear opens Settings")
	verify(row(settings, "Licenses") != null, "Settings lists Licenses")
	for gone in ["TestOptions", "Language", "Notifications", "SignedInWith", "HomeCity", "Version"]:
		verify(row(settings, gone) == null, "no %s row in the dynamic farm's Settings" % gone)
	var sign_out: Node = row(settings, "SignOut")
	verify(row(settings, "DeleteAccount") != null and sign_out != null
		and sign_out.get_global_rect().position.y > row(settings, "DeleteAccount").get_global_rect().end.y,
		"signed in: Delete account, then Sign out at the foot (C-293)")
	await check_paper_settings(settings, profile_back, host)
	await check_reduce_motion(host, settings)
	# C-242: the dynamic farm's own Privacy Policy, first in Legal once its page is up; C-255: it is up, so the row shows.
	var Host: GDScript = host.get_script()
	verify(Host.PRIVACY_URL == "https://gensen.app/privacy-dynamic-farm" and Host.PRIVACY_URL != load("res://modules/p0/p0_legal.gd").PRIVACY_ANDROID,
		"the policy is the dynamic farm's own address, not the Gensen app's")
	verify(Host.PRIVACY_LIVE and host.privacy == Host.PRIVACY_URL, "the page is up: Settings has the policy's address")
	verify(Host.privacy_url(true) == Host.PRIVACY_URL and Host.privacy_url(false) == "", "the address only once the page is up")
	var policy: Node = row(settings, "PrivacyPolicy")
	var licenses_row: Node = row(settings, "Licenses")
	verify(policy != null and policy.get_parent() == licenses_row.get_parent()
		and policy.get_index() < licenses_row.get_index(), "Privacy Policy, then Licenses, in Legal")
	verify(policy.find_child("Title", true, false).text == "Privacy Policy", "the row reads Privacy Policy, as C-243 left it")
	var asked := ExternalLink.asked.size()
	policy.pressed.emit()
	verify(ExternalLink.asked.size() == asked + 1 and ExternalLink.asked[asked] == "https://gensen.app/privacy-dynamic-farm",
		"Privacy Policy opens the policy's address in the browser")
	verify(host.top() == settings, "and stays on Settings")
	host.privacy = Host.privacy_url(false)
	var hidden_settings: Control = host.open_settings()
	await process_frame
	verify(row(hidden_settings, "PrivacyPolicy") == null and row(hidden_settings, "Licenses") != null,
		"without an address no Privacy Policy row; Licenses stays")
	host.back(); await process_frame
	host.privacy = Host.privacy_url()
	verify(host.top() == settings and settings.visible, "back to Settings as opened")
	var p0_settings: Control = SettingsPage.settings("0.2.1 (1)")
	verify(row(p0_settings, "TestOptions") != null and row(p0_settings, "Version") != null, "P0's Settings keeps Test options and Version")
	verify(not p0_settings.paper and not p0_settings.header.paper and p0_settings.find_children("*", "UiTagPill", true, false).is_empty(),
		"P0's Settings keeps its classic header and look (C-677 only changes the dynamic farm's)")
	p0_settings.free()
	settings.open_pressed.emit("licenses")
	await process_frame
	var licenses: Control = host.top()
	verify(licenses.kind == Kind.LICENSES and row(licenses, "mapbox_data") != null, "Licenses lists the credits")
	licenses.open_pressed.emit("mapbox_data")
	await process_frame
	var map_data: Control = host.top()
	verify(map_data.kind == Kind.MAP_DATA, "Mapbox opens Map data")
	map_data.toggled.emit("telemetry", not telemetry)
	verify(MapUsage.saved() == not telemetry, "Share anonymous map usage takes effect at once")
	map_data.toggled.emit("telemetry", telemetry)
	verify(MapUsage.saved() == telemetry, "and back")
	# C-272: a saved "off" switches the SDK off again before the next map opens; a saved "on" leaves it alone.
	var sdk := FakeMapPlugin.new()
	MapUsage.set_enabled(false)
	MapUsage.restore(sdk)
	verify(not sdk.on and sdk.calls == [false], "off stays off after a restart: the SDK is switched off again")
	MapUsage.restore(sdk)
	verify(sdk.calls == [false], "and is not asked again once off")
	MapUsage.set_enabled(true)
	sdk.on = true
	MapUsage.restore(sdk)
	verify(sdk.on and sdk.calls == [false], "a saved on leaves the SDK as it is")
	MapUsage.set_enabled(telemetry)
	host.back(); await process_frame
	licenses.open_pressed.emit("osm")
	await process_frame
	verify(host.top().kind == Kind.TEXT and host.top().header != null, "a credit opens its text")
	verify(map.is_back_navigation_locked(), "Android Back is the profile's while it is open")
	await process_frame
	verify(host.top() == licenses and licenses.visible, "Back closes the page on top only")
	map.is_back_navigation_locked(); await process_frame
	verify(host.top() == settings and settings.visible, "Back again: Settings")
	settings.back_pressed.emit(); await process_frame
	verify(host.top() == profile and profile.visible, "‹ goes back to the profile")
	# The dressing room over the map: Done saves the outfit, the profile comes back with Look saved.
	var room: Node = host.edit_look()
	verify(room != null and router.top_instance() == room, "Edit look opens the existing dressing room")
	verify(room.room_background.texture == backdrop.texture, "on the same background as the profile (C-293)")
	verify(not host.visible and map._suspended, "the profile hides and the map is suspended under it")
	await idle(room.rig)
	var before: String = room.rig.current_config().slots[&"cloth"]
	var target := ""
	for meta in avatar.catalog.parts_for_slot(&"cloth"):
		if meta.id != before: target = meta.id; break
	room.rig.equip(&"cloth", target)
	await idle(room.rig)
	room._on_done()
	for i in 120:
		if router.top_instance() == null: break
		await process_frame
	await process_frame
	verify(router.top_instance() == null and host.visible and not map._suspended, "Done goes back to the map's profile")
	verify(str(avatar.load_outfit().slots[&"cloth"]) == target, "the outfit is saved (it stays after a restart)")
	var again: Control = host.top()
	verify(again != profile and host.pages.size() == 1, "the profile opens again")
	var saved_toast = again.toast
	verify(saved_toast is UiBarToast and saved_toast.text == "Look saved" and saved_toast.kind == UiBarToast.Kind.SUCCESS, "with Look saved, a toast (①-D)")
	await create_timer(0.3).timeout
	verify(is_equal_approx(saved_toast.position.y + saved_toast.size.y, again.size.y - ProfilePage.TOAST_BOTTOM) and is_equal_approx(saved_toast.modulate.a, 1.0)
		and absf(saved_toast.position.x * 2.0 + saved_toast.size.x - again.size.x) <= 1.0, "centred, its foot 24 over the bottom %s %s %s" % [saved_toast.position, saved_toast.size, again.size])
	# SEN-C-554: under the top bar it lay over the figure's head; now clear of the whole figure.
	verify(not saved_toast.get_global_rect().intersects(again.preview.get_global_rect()), "clear of the figure %s %s" % [saved_toast.get_global_rect(), again.preview.get_global_rect()])
	await create_timer(2.6).timeout
	verify(not is_instance_valid(saved_toast), "gone after 2.5 s")
	verify(not map._hud.visible, "the map's panels stay hidden while the profile is up")
	room = host.edit_look()
	await idle(room.rig)
	room._on_back()
	for i in 120:
		if router.top_instance() == null: break
		await process_frame
	await process_frame
	verify(host.top().find_children("*", "Label", true, false).all(func(l): return l.text != "Look saved"), "Back from the room: no Look saved")
	again = host.top()
	verify(again.toast == null, "no toast either")
	again.back_pressed.emit(); await process_frame
	verify(map._profile == null and not is_instance_valid(host), "‹ on the profile closes it")
	# A home: My farm and its card; the card closes the profile and flies the map home.
	var went := [false]
	var home_host: Control = load("res://scenes/dynamic_farm/parcel_profile.gd").open(map, Vector3.ZERO,
		{"name": "Your Home", "status": "Carrots ready to harvest", "ready": true, "pressed": func(): went[0] = true})
	await process_frame
	var with_home: Control = home_host.top()
	verify(with_home.farm_card != null and with_home.find_child("SectionMyfarm", true, false).text == "My farm", "a home: My farm")
	verify(with_home.farm_card.find_child("FarmName", true, false).text == "Your Home"
		and with_home.farm_card.find_child("FarmStatus", true, false).text == "Carrots ready to harvest", "its name and status line")
	verify(with_home.farm_card.find_child("FarmStatus", true, false).get_theme_color(&"font_color") == UiTokens.COLOR_PRIMARY_INK, "ready: deep green")
	with_home.farm_pressed.emit(); await process_frame
	verify(went[0] and not is_instance_valid(home_host), "the card closes the profile and goes home")
	verify(map._hud.visible and not entry.disabled, "the map's panels come back")
	verify(TranslationServer.get_locale() == "zh_CN", "the locale is put back")
	# C-135: a load that never ends (the engine's loading thread stuck) holds the key for profile_wait_seconds at most,
	# then the profile and Settings open all the same.
	verify(not ProjectSettings.has_setting(map.PROFILE_WAIT_SETTING) and map.profile_wait_seconds == 5.0, "the wait is 5 s at most by default")
	for i in 900:
		if avatar.loader._by_path.is_empty(): break
		await process_frame
	var stuck := str(avatar.load_outfit().slots[&"cloth"])
	var stuck_path: String = avatar.catalog.part(stuck).res_path
	avatar.loader.set_process(false)   # never polled again: the part stays loading
	avatar.loader._by_path[stuck_path] = {"waiters": []}
	var stuck_ids: Array[String] = [stuck]
	avatar._warming = stuck_ids
	map.profile_wait_seconds = 0.5
	verify(avatar.warming(), "stuck: the outfit never finishes loading")
	var tapped := Time.get_ticks_msec()
	entry.pressed.emit()
	verify(map._profile == null and entry.disabled, "a tap holds the key while it loads")
	while map._profile == null and Time.get_ticks_msec() - tapped < 5000: await process_frame
	var waited := Time.get_ticks_msec() - tapped
	verify(map._profile != null and avatar.warming(), "the profile opens though the outfit is still loading")
	verify(waited >= 500 and waited < 2000, "after the configured wait (%d ms)" % waited)
	host = map._profile
	host.top().settings_pressed.emit(); await process_frame
	verify(host.top().get_script() == SettingsPage, "and Settings opens from it")
	avatar.loader._by_path.erase(stuck_path)
	var none: Array[String] = []
	avatar._warming = none
	host.top().back_pressed.emit(); await process_frame
	host.top().back_pressed.emit(); await process_frame
	verify(map._profile == null and not entry.disabled, "it closes as before")
	# SEN-C-879: a tap while the profile's warm-up has not got its script in (ProfileWarmup.pending(): a phone's first
	# seconds) holds the key frame by frame, nothing taken or loaded on this thread, and pauses the farm's warm-up; the
	# profile opens once the script is in. So does a model the farm's warm-up is reading. Closed, the warm-up goes on.
	var Warm: GDScript = load("res://scenes/dynamic_farm/profile_warmup.gd")
	var FarmWarm: GDScript = load("res://modules/dynamic_farm/farm_warmup.gd")
	var script_was: GDScript = Warm.profile()
	map.profile_wait_seconds = 30.0   # the waits below end as the tests let them, not on the outfit's limit
	Warm.kept = null
	Warm._warming = true
	verify(Warm.pending() and not FarmWarm.paused, "the profile's warm-up has not got its script in")
	tapped = Time.get_ticks_msec()
	entry.pressed.emit()
	for i in 10: await process_frame
	verify(map._profile == null and entry.disabled and Warm.kept == null and FarmWarm.paused,
		"a tap holds the key, takes nothing on this thread, pauses the farm's warm-up")
	verify(entry.text == map.BUSY_DOTS and map._avatar.visible, "the key shows • • • meanwhile")
	Warm.kept = script_was
	await process_frame
	await process_frame
	verify(map._profile != null and FarmWarm.paused, "the script in, the profile opens; the farm's warm-up stays paused")
	map._profile.top().back_pressed.emit(); await process_frame
	verify(map._profile == null and not FarmWarm.paused and entry.text == "Signed in", "closed, the farm's warm-up goes on")
	var read_was: int = FarmWarm._read
	FarmWarm._read = 1   # READ_AHEAD on the loader's threads
	entry.pressed.emit()
	for i in 5: await process_frame
	verify(map._profile == null and entry.disabled, "a model the farm's warm-up reads: the key holds")
	FarmWarm._read = read_was
	await process_frame
	await process_frame
	verify(map._profile != null, "read, the profile opens")
	map._profile.top().back_pressed.emit(); await process_frame
	verify(map._profile == null and not FarmWarm.paused, "and closes")
	# A figure's shader the farm's warm-up made still compiling (taken up less than seal_after_ms ago): the key holds.
	var figures_was := [FarmWarm._gated, FarmWarm._piped, FarmWarm._made.duplicate(), FarmWarm._taken.duplicate(),
		FarmWarm.seal_after_ms]
	FarmWarm._gated = true
	FarmWarm._piped = true
	FarmWarm._made.resize(FarmWarm.parcel_count() + 1)
	FarmWarm._taken.append(Time.get_ticks_msec())
	FarmWarm.seal_after_ms = 400
	tapped = Time.get_ticks_msec()
	entry.pressed.emit()
	for i in 3: await process_frame
	var held_compiling: bool = map._profile == null and entry.disabled and FarmWarm.figures_compiling()
	while map._profile == null and Time.get_ticks_msec() - tapped < 3000: await process_frame
	waited = Time.get_ticks_msec() - tapped
	verify(held_compiling and map._profile != null and waited >= 300 and waited < 1500,
		"a figure's shader compiling: the key holds until it is done (%d ms)" % waited)
	map._profile.top().back_pressed.emit(); await process_frame
	FarmWarm._gated = figures_was[0]
	FarmWarm._piped = figures_was[1]
	FarmWarm._made.assign(figures_was[2])
	FarmWarm._taken.assign(figures_was[3])
	FarmWarm.seal_after_ms = figures_was[4]
	# SEN-C-880: the script's load on the loader's thread never ending: the key holds profile_load_wait_ms at most, then
	# comes back with the profile not opened (taking the load would stand the map still until it ends).
	map.profile_wait_seconds = 0.2
	map.profile_load_wait_ms = 500
	Warm.kept = null
	Warm._loading = true
	Warm.stalled = true
	tapped = Time.get_ticks_msec()
	entry.pressed.emit()
	for i in 3: await process_frame
	var held_loading: bool = map._profile == null and entry.disabled and entry.text == map.BUSY_DOTS
	while map._profile_waiting and Time.get_ticks_msec() - tapped < 5000: await process_frame
	waited = Time.get_ticks_msec() - tapped
	await process_frame
	verify(held_loading and map._profile == null and waited >= 500 and waited < 2000,
		"a load that never ends: the key holds profile_load_wait_ms, the profile not opened (%d ms)" % waited)
	verify(not entry.disabled and entry.text == "Signed in" and not FarmWarm.paused and Warm.loading(),
		"the key comes back, the farm's warm-up goes on")
	# Android Back while the key holds calls the profile off: no Quit game? asked, nor the profile over it.
	map.profile_load_wait_ms = map.PROFILE_LOAD_WAIT_MS
	entry.pressed.emit()
	for i in 3: await process_frame
	verify(map._profile_waiting and map.is_back_navigation_locked(), "Back while the key holds is the map's")
	await process_frame
	await process_frame
	verify(map._profile == null and not map._profile_waiting and not entry.disabled and not FarmWarm.paused
		and (map._quit_confirm == null or not map._quit_confirm.visible), "it calls the profile off; no Quit game? asked")
	Warm.stalled = false
	Warm._loading = false
	Warm.kept = script_was
	for i in 3: await process_frame
	verify(map._profile == null, "nor does the profile open once the script is in")
	entry.pressed.emit()
	await process_frame
	verify(map._profile != null, "the next tap opens it")
	map._profile.top().back_pressed.emit(); await process_frame
	map.profile_wait_seconds = 30.0
	# The profile's script behind the sign-in panel only before the map is made, and only while the panel is up: Sign out's
	# panel left _profile_ahead set, the script then loading beside the parcel's warm-up.
	var made_before: String = Warm.made_file
	Warm.made_file = "user://test_parcel_profile_panel_%d.cfg" % OS.get_process_id()
	Warm.kept = null
	verify(Warm.pending() and Warm.first_start() and map._camera == null and not map._profile_ahead, "a first start, the map not made")
	var panel := Node.new()
	map.add_child(panel)
	map._camera = Control.new()
	map._profile_behind_panel(panel)
	var stand_in: Control = map._camera
	map._camera = null
	stand_in.free()
	for i in 8: await process_frame
	verify(not map._profile_ahead, "the map made (after Sign out): not behind the panel")
	map._profile_behind_panel(panel)
	panel.free()
	for i in 8: await process_frame
	verify(not map._profile_ahead, "the panel gone before its frames settled: not after it either")
	Warm.made_file = made_before
	Warm.kept = script_was
	Warm._warming = false
	# SEN-C-879: a build's first start (ProfileWarmup.first_start()) holds a loading layer over the map until the profile's
	# script is in, profile_hold_ms at most; a later start does not.
	var made_was: String = Warm.made_file
	Warm.made_file = "user://test_parcel_profile_warm_%d.cfg" % OS.get_process_id()
	Warm.kept = null
	Warm._warming = true
	var held := [false]
	var hold: Callable = func() -> void: held[0] = await map._hold_for_profile()
	hold.call()
	await process_frame
	var cover: Node = map.get_node_or_null(^"ProfileHold")
	verify(cover != null and cover.layer > 0 and map._profile_ahead and not held[0], "a first start: the loading layer up")
	for i in 5: await process_frame
	verify(is_instance_valid(cover) and cover.is_inside_tree(), "while the script is not in")
	Warm.kept = script_was
	for i in 3: await process_frame
	verify(held[0] and not is_instance_valid(cover), "in, it goes")
	Warm.kept = null
	map.profile_hold_ms = 100
	held[0] = false
	hold.call()
	await process_frame
	cover = map.get_node_or_null(^"ProfileHold")
	var covered := cover != null
	var hold_start := Time.get_ticks_msec()
	while not held[0] and Time.get_ticks_msec() - hold_start < 3000: await process_frame
	var held_ms := Time.get_ticks_msec() - hold_start
	await process_frame
	verify(covered and held[0] and not is_instance_valid(cover) and Warm.pending() and held_ms < 1000,
		"not in after profile_hold_ms: it goes all the same (%d ms)" % held_ms)
	map.profile_hold_ms = map.PROFILE_HOLD_MS
	Warm.kept = script_was
	Warm._made()
	Warm.kept = null
	held[0] = false
	hold.call()
	await process_frame
	verify(held[0] and map.get_node_or_null(^"ProfileHold") == null, "a later start of this build: no loading layer")
	DirAccess.remove_absolute(Warm.made_file)
	Warm.made_file = made_was
	Warm.kept = script_was
	Warm._warming = false
	map.profile_wait_seconds = map.PROFILE_WAIT_SECONDS
	map.queue_free(); await process_frame
	current_scene = null
	MapUsage.set_enabled(telemetry)
	if not telemetry_file: DirAccess.remove_absolute(str(MapUsage.PREFS))
	UiMotion.reduced = motion_was
	if motion_file == "": DirAccess.remove_absolute(ProjectSettings.globalize_path(UiMotion.PREFS))
	else:
		var f := FileAccess.open(UiMotion.PREFS, FileAccess.WRITE)
		f.store_string(motion_file)
		f.close()
	for file in DirAccess.get_files_at(outfits): DirAccess.remove_absolute(outfits.path_join(file))
	DirAccess.remove_absolute(outfits)
	if FileAccess.file_exists(sound_store): DirAccess.remove_absolute(sound_store)
	SfxBus.store_path = sound_was
	avatar.store.base_dir = saved_store
	avatar.user_id = saved_user
	net.account.token = token_was; net.account.user_id = user_was
	TranslationServer.set_locale(locale)
	print("PARCEL PROFILE ", checks - failures, "/", checks)
	quit(1 if failures else 0)
