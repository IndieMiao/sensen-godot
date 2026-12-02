extends GdUnitTestSuite
## 账号面板（SGODOT-135）：各状态的输入框与按钮、本地校验、资料页、登录墙关闭语义。

func before_test() -> void:
	Net.use_transport(FakeTransport.new([]).callable())

func _panel(mode := "sign_in", reason := "") -> AccountPanel:
	var p := AccountPanel.new()
	p.mode = mode
	p.reason = reason
	add_child(p)
	return p

func _sign_in_locally(name := "") -> void:
	Net.account.token = "tok"
	Net.account.user_id = "u1"
	Net.account.email = "ada@example.com"
	Net.account.display_name = name

func _visible_fields(p: AccountPanel) -> Array:
	var out := []
	for name in ["Nickname", "Email", "Password", "Code", "NewPassword", "ConfirmPassword", "Gender", "GenderCustom", "Birthday"]:
		var f: Control = p.find_child(name, true, false)
		if f.visible: out.append(name)
	return out

func _actions(p: AccountPanel) -> Array:
	return p.find_child("Actions", true, false).get_children().map(func(b): return str(b.name))

func _providers(p: AccountPanel) -> Array:
	var row := p.find_child("Actions", true, false).get_node_or_null("Providers/Row")
	return [] if row == null else row.get_children().map(func(b): return str(b.name))

func _status(p: AccountPanel) -> String:
	return (p.find_child("Status", true, false) as Label).text

func test_modes_show_only_their_fields_and_actions() -> void:
	var p := _panel()
	assert_array(_visible_fields(p)).contains_exactly(["Email", "Password"])
	assert_array(_actions(p)).contains_exactly(["sign_in", "to_sign_up", "to_forgot"])
	p.set_mode("sign_up")
	assert_array(_visible_fields(p)).contains_exactly(["Email", "Password", "ConfirmPassword"])
	p.set_mode("forgot")
	assert_array(_visible_fields(p)).contains_exactly(["Email"])
	p._reset_code_sent = true
	p.set_mode("forgot")
	assert_array(_visible_fields(p)).contains_exactly(["Email", "Code", "NewPassword", "ConfirmPassword"])
	p.set_mode("verify")
	assert_array(_visible_fields(p)).contains_exactly(["Code"])
	p.set_mode("password")
	assert_array(_visible_fields(p)).contains_exactly(["Password", "NewPassword", "ConfirmPassword"])
	p.set_mode("profile")
	assert_array(_visible_fields(p)).contains_exactly(["Nickname", "Gender", "Birthday"])
	p.queue_free()

func test_login_wall_reason_is_shown() -> void:
	var p := _panel("sign_up", "Sign in to create your farm.")
	assert_str(p._subtitle.text).is_equal("Sign in to create your farm.")
	p.queue_free()

func test_local_validation_never_calls_the_server() -> void:
	var p := _panel("sign_up")
	(p.find_child("Email", true, false) as LineEdit).text = "not-an-email"
	await p._submit_login(true)
	assert_str(_status(p)).is_equal("Enter a valid email address.")
	(p.find_child("Email", true, false) as LineEdit).text = "ada@example.com"
	(p.find_child("Password", true, false) as LineEdit).text = "short"
	await p._submit_login(true)
	assert_str(_status(p)).is_equal("Use at least 8 characters for your password.")
	(p.find_child("Password", true, false) as LineEdit).text = "correct horse"
	(p.find_child("ConfirmPassword", true, false) as LineEdit).text = "correct horsy"
	await p._submit_login(true)
	assert_str(_status(p)).is_equal("The two passwords don't match.")
	assert_bool(p.busy).is_false()
	p.queue_free()

func test_passwords_are_masked_until_shown() -> void:
	var p := _panel("sign_up")
	for name in ["Password", "ConfirmPassword", "NewPassword"]:
		assert_bool((p.find_child(name, true, false) as LineEdit).secret).is_true()
	(p.find_child("ShowPasswords", true, false) as CheckBox).button_pressed = true
	for name in ["Password", "ConfirmPassword", "NewPassword"]:
		assert_bool((p.find_child(name, true, false) as LineEdit).secret).is_false()
	assert_bool((p.find_child("Email", true, false) as LineEdit).secret).is_false()
	p.queue_free()

func test_gender_options_follow_north_american_conventions() -> void:
	var p := _panel("profile")
	var gender := p.find_child("Gender", true, false) as OptionButton
	var labels := []
	for i in gender.item_count: labels.append(gender.get_item_text(i))
	assert_array(labels).contains_exactly(["Gender (optional)", "Woman", "Man", "Non-binary", "Prefer to self-describe", "Prefer not to say"])
	assert_bool((p.find_child("GenderCustom", true, false) as Control).visible).is_false()
	gender.select(4)
	gender.item_selected.emit(4)
	assert_bool((p.find_child("GenderCustom", true, false) as Control).visible).is_true()
	p.queue_free()

func test_profile_needs_a_nickname_and_a_whole_or_empty_birthday() -> void:
	_sign_in_locally()
	var p := _panel("profile")
	await p._submit_profile()
	assert_str(_status(p)).is_equal("Nicknames are 2–24 characters and can't be an email address.")
	(p.find_child("Nickname", true, false) as LineEdit).text = "Ada"
	(p.find_child("Month", true, false) as OptionButton).select(2)
	await p._submit_profile()
	assert_str(_status(p)).is_equal("Pick month, day and year, or leave the birthday empty.")
	(p.find_child("Day", true, false) as OptionButton).select(9)
	var year := p.find_child("Year", true, false) as OptionButton
	year.select(1)
	assert_str(str(p._selected_birthday())).is_equal("%s-02-09" % year.get_item_text(1))
	# The youngest selectable year still leaves the player at least 13.
	assert_int(Time.get_date_dict_from_system().year - int(year.get_item_text(1))).is_equal(13)
	p.queue_free()

func test_account_summary_shows_nickname_email_gender_and_age() -> void:
	_sign_in_locally("Ada")
	Net.account.email_verified = true
	Net.account.gender = "nonbinary"
	Net.account.age = 26
	var p := _panel("account")
	assert_str(p._subtitle.text).is_equal("Ada\nada@example.com\nVerified · Non-binary · Age 26")
	assert_array(_actions(p)).contains_exactly(["done", "edit_profile", "to_password", "sign_out", "delete"])
	p.set_mode("delete")
	assert_array(_actions(p)).contains_exactly(["delete_now", "to_account"])
	p.queue_free()

func test_signed_in_without_nickname_lands_on_the_profile_step() -> void:
	_sign_in_locally()
	var p := _panel("verify")
	p._after_sign_in()
	assert_str(p.mode).is_equal("profile")
	assert_array(_actions(p)).contains_exactly(["save_profile"])
	p.queue_free()

func test_closing_reports_guest_state() -> void:
	var p := _panel()
	var results := []
	p.closed.connect(func(v): results.append(v))
	p.dismiss()
	assert_array(results).is_equal([false])

func test_panel_is_a_modal_that_covers_the_screen() -> void:
	var p := _panel()
	assert_bool(p.is_in_group(GameUi.MODAL_GROUP)).is_true()
	var scrim := p.find_child("Scrim", true, false) as ColorRect
	assert_float(scrim.color.a).is_equal(1.0)
	assert_int(scrim.mouse_filter).is_equal(Control.MOUSE_FILTER_STOP)
	p.queue_free()

func test_filled_fields_keep_a_caption() -> void:
	var p := _panel("password")
	var current := p.find_child("Password", true, false) as LineEdit
	var caption := p.find_child("PasswordCaption", true, false) as Label
	# Empty field: the caption's line is kept (C-66) but has no words, so a screen reader reads only the
	# field's placeholder, not the same words twice (C-78).
	assert_bool(caption.visible).is_true()
	assert_str(caption.text).is_empty()
	current.text = "correct horse"
	current.text_changed.emit(current.text)
	assert_bool(caption.visible).is_true()
	assert_str(caption.text).is_equal("Current password")
	current.text = ""
	current.text_changed.emit(current.text)
	assert_str(caption.text).is_empty()
	p.queue_free()

func _rects(p: AccountPanel, names: Array) -> Dictionary:
	var out := {}
	for name in names: out[name] = (p.find_child(name, true, false) as Control).get_global_rect()
	return out

func _type(edit: LineEdit, text: String) -> void:
	edit.text = text
	edit.text_changed.emit(text)

## C-66: typing must not move the fields or buttons (two evidence runs tapped "Show passwords" or the
## wrong field after the panel reflowed under the finger).
func test_typing_keeps_fields_and_buttons_in_place() -> void:
	for mode in ["sign_in", "sign_up"]:
		var p := _panel(mode)
		var names := ["Email", "Password", "ShowPasswords", "sign_in" if mode == "sign_in" else "sign_up"]
		if mode == "sign_up": names.append("ConfirmPassword")
		await get_tree().process_frame
		await get_tree().process_frame
		var before := _rects(p, names)
		for step in [["Email", "q"], ["Email", "qa@example.com"], ["Password", "a"], ["Password", "abcdefgh"], ["ConfirmPassword", "abcdefgh"]]:
			if step[0] == "ConfirmPassword" and mode != "sign_up": continue
			_type(p.find_child(step[0], true, false) as LineEdit, step[1])
			await get_tree().process_frame
			await get_tree().process_frame
			assert_dict(_rects(p, names)).is_equal(before)
		assert_str((p.find_child("EmailCaption", true, false) as Label).text).is_equal("Email")
		p.queue_free()

## Every message the panel can show under its fields: local checks, progress and each server answer.
func _status_messages() -> Array:
	var out := ["Signing in…", "Enter your password.", "Enter a valid email address.", "Use at least 8 characters for your password.",
		"Enter the 6-digit code.", "A new code is on its way.", "If this email has an account, a code is on its way.",
		"Pick month, day and year, or leave the birthday empty.", "Profile saved.", "Password changed."]
	for code in ["INVALID_EMAIL", "WEAK_PASSWORD", "EMAIL_TAKEN", "INVALID_CREDENTIALS", "CODE_INVALID", "CODE_EXPIRED",
			"CODE_LOCKED", "CODE_COOLDOWN", "RATE_LIMITED", "LOGIN_REQUIRED", "INVALID_NAME", "NAME_NOT_ALLOWED", "INVALID_GENDER",
			"INVALID_BIRTH_DATE", "UNDER_AGE", "SAME_PASSWORD", "PASSWORD_MISMATCH", "TRANSPORT", "EMAIL_IN_USE",
			"GOOGLE_NO_ACCOUNT", "GOOGLE_UNAVAILABLE", "GOOGLE_OFF", "APPLE_UNAVAILABLE", "APPLE_FAILED", "GOOGLE_FAILED", "UNKNOWN"]:
		out.append(AccountSession.describe(code))
	return out

## C-78: a message appearing after a tap ("Signing in…", "Can't reach the server…") must not push the
## primary button or anything below it; neither may it clearing again. Chinese is the game's default
## language and English wraps the longest, so both are checked.
func test_status_messages_keep_the_buttons_in_place() -> void:
	var locale := TranslationServer.get_locale()
	for language in ["en", "zh_CN"]:
		TranslationServer.set_locale(language)
		for mode in ["sign_in", "sign_up"]:
			var p := _panel(mode)
			var names := ["Email", "Password", "ShowPasswords", mode, "to_sign_in" if mode == "sign_up" else "to_sign_up"]
			if mode == "sign_in": names.append("to_forgot")
			await get_tree().process_frame
			await get_tree().process_frame
			var before := _rects(p, names)
			var status := p.find_child("Status", true, false) as Label
			for message in _status_messages() + [""]:
				p._say(message)
				await get_tree().process_frame
				await get_tree().process_frame
				assert_bool(status.visible).is_true()
				assert_int(status.get_line_count()).is_less_equal(AccountPanel.STATUS_LINES)
				assert_dict(_rects(p, names)).override_failure_message("%s moved the buttons in %s (%s)" % [status.text, mode, language]).is_equal(before)
			p.queue_free()
	TranslationServer.set_locale(locale)

func test_local_validation_message_keeps_sign_in_in_place() -> void:
	var p := _panel()
	await get_tree().process_frame
	await get_tree().process_frame
	var sign_in := p.find_child("sign_in", true, false) as Control
	var before := sign_in.get_global_rect()
	await p._submit_login(false)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_str(_status(p)).is_equal("Enter a valid email address.")
	assert_object(sign_in.get_global_rect()).is_equal(before)
	p.set_mode("sign_in")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_str(_status(p)).is_empty()
	# The buttons are rebuilt for the mode; the new "Sign in" sits where the old one did.
	assert_object((p.find_child("sign_in", true, false) as Control).get_global_rect()).is_equal(before)
	p.queue_free()

func test_hidden_fields_reserve_no_caption_line() -> void:
	_sign_in_locally("Ada")
	var p := _panel("profile")
	# The self-describe field is hidden until picked; its caption line must not leave a gap.
	assert_bool((p.find_child("GenderCustomCaption", true, false) as Control).visible).is_false()
	assert_bool((p.find_child("EmailCaption", true, false) as Control).visible).is_false()
	# A nickname filled in from the account is labelled like a typed one.
	assert_str((p.find_child("NicknameCaption", true, false) as Label).text).is_equal("Nickname (2–24 characters)")
	var gender := p.find_child("Gender", true, false) as OptionButton
	gender.select(4)
	gender.item_selected.emit(4)
	assert_bool((p.find_child("GenderCustomCaption", true, false) as Control).visible).is_true()
	p.queue_free()

const APPLE_ACCOUNT := "user://test_account_panel_apple.json"

func _apple_net(responses: Array) -> FakeTransport:
	var t := FakeTransport.new(responses)
	Net.use_transport(t.callable())
	Net.account_path = APPLE_ACCOUNT
	return t

func _restore_net() -> void:
	AppleSignIn.force_available = false
	Net.account.clear(APPLE_ACCOUNT)
	Net.account_path = AccountSession.PATH

func test_apple_button_follows_the_primary_action_only_on_ios() -> void:
	var p := _panel()
	assert_array(_actions(p)).not_contains(["Providers"])
	AppleSignIn.force_available = true
	p.set_mode("sign_in")
	assert_array(_actions(p)).contains_exactly(["sign_in", "Providers", "to_sign_up", "to_forgot"])
	assert_array(_providers(p)).is_equal(["apple"])
	# Logo-only button: no text, an accessible name, and the Apple logo.
	var apple: Button = p.action_button("apple")
	assert_str(apple.text).is_empty()
	assert_str(apple.tooltip_text).is_equal("Sign in with Apple")
	assert_object(apple.icon).is_not_null()
	p.set_mode("sign_up")
	assert_str(_actions(p)[1]).is_equal("Providers")
	# Replaced rows are freed at the end of the frame.
	await get_tree().process_frame
	p.queue_free()
	_restore_net()

func test_apple_sign_in_sends_the_raw_nonce_and_adopts_a_password_less_account() -> void:
	AppleSignIn.force_available = true
	var t := _apple_net([{"status": 201, "json": {"token": "apple-token", "user_id": "u-apple", "player_id": "p-apple",
		"email": null, "email_verified": false, "display_name": "Avery", "profile_complete": true, "has_password": false, "created": true}}])
	var p := _panel()
	var hashes := []
	p.apple_transport = func(hash: String) -> String:
		hashes.append(hash)
		return "APPLE_OK|id.token.sig|Avery|Lee|"
	await p._submit_apple()
	var body: Dictionary = t.requests[0].body
	assert_str(t.requests[0].url).ends_with("/auth/apple")
	assert_str(body.identity_token).is_equal("id.token.sig")
	assert_str(str(body.nonce).sha256_text()).is_equal(hashes[0])
	assert_str(body.given_name).is_equal("Avery")
	assert_str(Net.account.user_id).is_equal("u-apple")
	assert_bool(Net.account.has_password).is_false()
	assert_bool(p.is_queued_for_deletion()).is_true()
	_restore_net()

func test_cancelled_apple_sheet_is_silent_and_calls_no_server() -> void:
	AppleSignIn.force_available = true
	var t := _apple_net([])
	var p := _panel()
	p.apple_transport = func(_hash: String) -> String: return "APPLE_ERR|canceled"
	await p._submit_apple()
	assert_array(t.requests).is_empty()
	assert_str(_status(p)).is_empty()
	assert_bool(p.busy).is_false()
	p.queue_free()
	_restore_net()

func test_password_less_account_hides_password_steps() -> void:
	_sign_in_locally("Avery")
	Net.account.email = ""
	Net.account.has_password = false
	var p := _panel("account")
	assert_array(_actions(p)).not_contains(["to_password", "start_verify"])
	assert_str(p._subtitle.text).contains("Signed in with Apple")
	p.set_mode("delete")
	assert_array(_visible_fields(p)).is_empty()
	assert_str(p._subtitle.text).contains("can't be undone")
	p.queue_free()
	Net.account.has_password = true
	Net.account.email = "ada@example.com"

func test_google_button_follows_apple_or_the_primary_action() -> void:
	GoogleSignIn.force_available = true
	var p := _panel()
	assert_array(_actions(p)).contains_exactly(["sign_in", "Providers", "to_sign_up", "to_forgot"])
	assert_array(_providers(p)).is_equal(["google"])
	AppleSignIn.force_available = true
	p.set_mode("sign_in")
	assert_array(_providers(p)).is_equal(["apple", "google"])
	assert_str(p.action_button("google").text).is_empty()
	await get_tree().process_frame
	p.queue_free()
	GoogleSignIn.force_available = false
	_restore_net()

## The dynamic farm packages (C-101, C-172): email sign-in (invite accounts too), sign-up and reset, and Google on a
## phone with Google Play services, in the classic and the v3 look. C-101 hid Google until it was scheduled; C-172
## opens it again (owner C-101#206). The C-98 invite-only switch is gone, so an old setting left behind changes nothing.
func test_dynamic_farm_package_offers_email_sign_up_reset_and_google() -> void:
	GoogleSignIn.force_available = true
	ProjectSettings.set_setting("sensen/account/invite_only", true)
	for v3 in [false, true]:
		var p := _v3_panel() if v3 else _panel()
		assert_array(_visible_fields(p)).contains_exactly(["Email", "Password"])
		for id in ["sign_in", "to_sign_up", "to_forgot", "google"]: assert_object(p.action_button(id)).is_not_null()
		p.set_mode("sign_up")
		assert_str(p.mode).is_equal("sign_up")
		for id in ["sign_up", "to_sign_in", "google"]: assert_object(p.action_button(id)).is_not_null()
		p.set_mode("forgot")
		assert_str(p.mode).is_equal("forgot")
		for id in ["send_reset", "to_sign_in"]: assert_object(p.action_button(id)).is_not_null()
		await get_tree().process_frame # replaced keys are freed at the end of the frame
		assert_object(p.find_child("Providers", true, false)).is_null()
		await get_tree().process_frame
		p.queue_free()
	ProjectSettings.set_setting("sensen/account/invite_only", null)
	GoogleSignIn.force_available = false
	_restore_net()

## A server that takes no new accounts (invite accounts only) answers sign-up with a plain line, not "went wrong".
func test_sign_up_on_a_closed_server_says_so() -> void:
	_apple_net([{"status": 403, "json": {"code": "SIGNUP_CLOSED"}}])
	var p := _panel("sign_up")
	p._email.text = "ada@example.com"
	p._password.text = "correct horse"
	p._confirm_password.text = "correct horse"
	await p._submit_login(true)
	assert_str(_status(p)).is_equal("New accounts aren't open yet. Sign in with an existing account.")
	assert_bool(Net.account.signed_in()).is_false()
	p.queue_free()
	_restore_net()

func test_google_sign_in_sends_the_raw_nonce_and_adopts_the_account() -> void:
	GoogleSignIn.force_available = true
	var t := _apple_net([{"status": 201, "json": {"token": "g-token", "user_id": "u-google", "player_id": "p-google",
		"email": "ada@gmail.com", "email_verified": true, "display_name": "Ada", "profile_complete": true, "has_password": false, "created": true}}])
	var p := _panel()
	var hashes := []
	p.google_transport = func(hash: String) -> String:
		hashes.append(hash)
		return '{"ok":true,"id_token":"g.id.token","given_name":"Ada"}'
	await p._submit_google()
	assert_str(t.requests[0].url).ends_with("/auth/google")
	assert_str(t.requests[0].body.id_token).is_equal("g.id.token")
	assert_str(str(t.requests[0].body.nonce).sha256_text()).is_equal(hashes[0])
	assert_str(Net.account.user_id).is_equal("u-google")
	assert_bool(p.is_queued_for_deletion()).is_true()
	GoogleSignIn.force_available = false
	_restore_net()

## C-272: production has Google sign-in off (503 GOOGLE_UNAVAILABLE). The tap ends in a plain toast that names the
## server, not the phone; the panel is usable again and nobody is signed in.
func test_google_sign_in_on_a_server_with_google_off_says_so() -> void:
	GoogleSignIn.force_available = true
	var t := _apple_net([{"status": 503, "json": {"code": "GOOGLE_UNAVAILABLE"}}])
	var p := _v3_panel()
	p.google_transport = func(_hash: String) -> String: return '{"ok":true,"id_token":"g.id.token"}'
	await p._submit_google()
	assert_int(t.requests.size()).is_equal(1)
	var toast := p.find_child("Toast", true, false) as Control
	assert_bool(toast.visible).is_true()
	assert_str(p._toast_line.text).is_equal("Google sign-in isn't available yet. Sign in with email instead.")
	assert_bool(p.busy).is_false()
	assert_bool(p.action_button("google").disabled).is_false()
	assert_bool(Net.account.signed_in()).is_false()
	assert_bool(p.is_queued_for_deletion()).is_false()
	# Without Google Play services the phone's own line stays.
	p.google_transport = func(_hash: String) -> String: return '{"ok":false,"code":"GOOGLE_UNAVAILABLE"}'
	await p._submit_google()
	assert_int(t.requests.size()).is_equal(1)
	assert_str(p._toast_line.text).is_equal("Sign in with Google isn't available on this phone.")
	p.queue_free()
	GoogleSignIn.force_available = false
	_restore_net()

func test_cancelled_google_picker_is_silent() -> void:
	GoogleSignIn.force_available = true
	var t := _apple_net([])
	var p := _panel()
	p.google_transport = func(_hash: String) -> String: return '{"ok":false,"code":"GOOGLE_CANCELED"}'
	await p._submit_google()
	assert_array(t.requests).is_empty()
	assert_str(_status(p)).is_empty()
	p.queue_free()
	GoogleSignIn.force_available = false
	_restore_net()

## Every step the panel has, with the most buttons each can show (both sign-in providers, every account action,
## the self-describe gender field), so the tallest layout of each is checked.
func _tallest_steps() -> Array:
	return [["sign_in", false], ["sign_up", false], ["forgot", false], ["forgot", true], ["verify", false],
		["profile", false], ["password", false], ["account", false], ["delete", false]]

func _open_step(step: Array) -> AccountPanel:
	if step[0] in ["verify", "profile", "password", "account", "delete"]:
		_sign_in_locally("Ada")
		Net.account.email_verified = false
		Net.account.has_password = true
		Net.account.gender = "self_describe"
		Net.account.gender_custom = "Ada"
	var p := _panel(step[0])
	if step[1]:
		p._reset_code_sent = true
		p.set_mode(step[0])
	return p

func _action_buttons(p: AccountPanel) -> Array:
	return p.find_child("Actions", true, false).find_children("*", "Button", true, false).filter(func(b): return b.is_visible_in_tree())

func _settle() -> void:
	for i in 3: await get_tree().process_frame

## Puts the finger down on the button's centre and lifts it away from every button, so nothing is triggered;
## true when the press reached that button, i.e. it is on screen and nothing covers it.
func _press_reaches(b: Button) -> bool:
	var hits := [0]
	var count := func(): hits[0] += 1
	b.button_down.connect(count)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = b.get_global_rect().get_center()
	down.global_position = down.position
	get_viewport().push_input(down, true)
	# Slide off first: a button decides on release from where the finger last moved, not where it lifts.
	var away := InputEventMouseMotion.new()
	away.button_mask = MOUSE_BUTTON_MASK_LEFT
	away.position = Vector2(2, 2)
	away.global_position = away.position
	get_viewport().push_input(away, true)
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	up.position = Vector2(2, 2)
	up.global_position = up.position
	get_viewport().push_input(up, true)
	b.button_down.disconnect(count)
	return hits[0] == 1

## C-81: on a 16:9 screen (360x640 logical, the project's base size) the reset-code step ran ~100 px past the
## bottom edge with no way to scroll. Every button of every step must scroll into view and take a tap, in
## both languages, and a message appearing at the scrolled end must not move them (C-78).
func test_every_button_can_be_scrolled_to_and_pressed_on_a_16_9_screen() -> void:
	# The headless window is square; give it the shape of a 720x1280 phone, which the project's
	# 360x640 base size and expand stretch turn into a 360x640 logical screen.
	var window := get_window()
	var window_size := window.size
	window.size = Vector2i(720, 1280)
	await _settle()
	var view := get_viewport().get_visible_rect()
	assert_vector(view.size).is_equal(Vector2(360, 640))
	var locale := TranslationServer.get_locale()
	AppleSignIn.force_available = true
	GoogleSignIn.force_available = true
	var overflowing := []
	for language in ["en", "zh_CN"]:
		TranslationServer.set_locale(language)
		for step in _tallest_steps():
			var p := _open_step(step)
			await _settle()
			var where := "%s%s (%s)" % [step[0], " after the code was sent" if step[1] else "", language]
			var scroll := p.find_child("Scroll", true, false) as ScrollContainer
			var lowest := 0.0
			for b in _action_buttons(p): lowest = maxf(lowest, b.get_global_rect().end.y)
			if lowest > view.end.y: overflowing.append(where)
			for b in _action_buttons(p):
				scroll.ensure_control_visible(b)
				await _settle()
				var rect: Rect2 = b.get_global_rect()
				assert_bool(view.encloses(rect)).override_failure_message("%s is off screen in %s: %s" % [b.name, where, rect]).is_true()
				assert_bool(_press_reaches(b)).override_failure_message("a tap on %s missed it in %s" % [b.name, where]).is_true()
			# At the scrolled end a message still leaves the buttons where they are.
			var buttons := _action_buttons(p)
			var before := buttons.map(func(b): return b.get_global_rect())
			p._say(AccountSession.describe("TRANSPORT"))
			await _settle()
			assert_array(buttons.map(func(b): return b.get_global_rect())).override_failure_message("a message moved the buttons in %s" % where).is_equal(before)
			# Refreshing the same step (as "Send a new code" does) keeps the scroll; a new step starts at its top.
			var scrolled := scroll.scroll_vertical
			p.set_mode(step[0])
			await _settle()
			assert_int(scroll.scroll_vertical).override_failure_message("refreshing %s scrolled" % where).is_equal(scrolled)
			p.set_mode("verify" if step[0] != "verify" else "sign_in")
			await _settle()
			assert_int(scroll.scroll_vertical).is_equal(0)
			p.queue_free()
			Net.account._reset_fields()
	# The check above is only meaningful if some steps really are taller than the screen.
	assert_array(overflowing).contains(["forgot after the code was sent (en)", "forgot after the code was sent (zh_CN)"])
	TranslationServer.set_locale(locale)
	AppleSignIn.force_available = false
	GoogleSignIn.force_available = false
	window.size = window_size

# --- UI v3 look (C-106, C-85 ④): opened from the dynamic farm map; the main farm keeps the classic look. ---

func _v3_panel(mode := "sign_in", reason := "") -> AccountPanel:
	var p := AccountPanel.new()
	p.v3 = true
	p.mode = mode
	p.reason = reason
	add_child(p)
	return p

func _edge(c: Control) -> Color:
	return (c.get_theme_stylebox("normal") as StyleBoxFlat).border_color

func test_v3_sign_in_has_the_board_layout_and_the_same_actions() -> void:
	var p := _v3_panel()
	assert_object(p.find_child("Band", true, false)).is_not_null()
	assert_object(p.find_child("Hero", true, false)).is_not_null()
	assert_str(p._title.text).is_equal("Sign in")
	assert_array(_visible_fields(p)).contains_exactly(["Email", "Password"])
	# "Forgot password?" sits right-aligned above the primary key; the ids and the flows are the same.
	assert_array(_actions(p)).contains_exactly(["ForgotRow", "Status", "sign_in", "to_sign_up"])
	assert_object(p.action_button("to_forgot")).is_not_null()
	assert_bool(p._subtitle.visible).is_false()
	assert_bool((p.find_child("ShowPasswords", true, false) as Control).visible).is_false()
	assert_bool((p.find_child("EmailCaption", true, false) as Control).visible).is_false()
	var show := p.find_child("Password", true, false).get_node("Show") as Button
	assert_bool(p._password.secret).is_true()
	show.pressed.emit()
	assert_bool(p._password.secret).is_false()
	assert_str(p.action_button("sign_in").theme_type_variation).is_equal(String(UiTokens.BUTTON_CMD_PRIMARY))
	p.queue_free()

func test_v3_a_reason_still_shows_under_the_title() -> void:
	var p := _v3_panel("sign_in", "Sign in to create your farm.")
	assert_bool(p._subtitle.visible).is_true()
	assert_str(p._subtitle.text).is_equal("Sign in to create your farm.")
	p.set_mode("verify")
	assert_bool(p._subtitle.visible).is_true()
	await get_tree().process_frame # replaced keys are freed at the end of the frame
	p.queue_free()

func test_v3_field_errors_outline_the_field_and_other_errors_use_the_toast() -> void:
	var p := _v3_panel()
	await p._on_action("sign_in")
	assert_str(_status(p)).is_equal("Enter a valid email address.")
	assert_that(_edge(p._email)).is_equal(UiTokens.COLOR_ACTION_DANGER)
	p._email.text = "a"
	p._email.text_changed.emit("a")
	assert_that(_edge(p._email)).is_not_equal(UiTokens.COLOR_ACTION_DANGER)
	p._say(AccountSession.describe("TRANSPORT"))
	var toast := p.find_child("Toast", true, false) as Control
	assert_bool(toast.visible).is_true()
	assert_str(_status(p)).is_empty()
	p.set_mode("sign_up")
	assert_bool(toast.visible).is_false()
	await get_tree().process_frame
	p.queue_free()

func test_v3_busy_primary_reads_dots_and_comes_back() -> void:
	var p := _v3_panel()
	p._set_busy(true)
	assert_str(p.action_button("sign_in").text).is_equal(AccountPanel.BUSY_DOTS)
	assert_bool(p.action_button("to_sign_up").disabled).is_true()
	p._set_busy(false)
	assert_str(p.action_button("sign_in").text).is_equal("Sign in")
	p.queue_free()

func test_v3_code_is_six_boxes_and_enter_submits_the_primary() -> void:
	_sign_in_locally("Ada")
	var p := _v3_panel("verify")
	assert_array(_visible_fields(p)).contains_exactly(["Code"])
	assert_object(p._code.get_node_or_null("CodeBoxes")).is_not_null()
	assert_str(p._primary_id).is_equal("verify")
	await p._on_action("verify")
	assert_str(_status(p)).is_equal("Enter the 6-digit code.")
	p.queue_free()
	Net.account.clear(AccountSession.PATH)

func test_v3_gate_hides_close_and_classic_has_no_toast() -> void:
	var p := _v3_panel()
	p.set_gate(true)
	assert_bool((p.find_child("Close", true, false) as Control).visible).is_false()
	p.queue_free()
	var classic := _panel()
	assert_object(classic.find_child("Toast", true, false)).is_null()
	assert_object(classic.find_child("ShowPasswords", true, false)).is_not_null()
	assert_bool((classic.find_child("ShowPasswords", true, false) as Control).visible).is_true()
	classic.queue_free()

## C-243: the dynamic farm opens the delete step on its own (Settings › Delete account). Keep my account closes it
## and sends nothing; deleted with guest_login false, no guest sign-in follows (the dynamic farm has no guest).
func test_delete_step_opened_alone_keeps_or_deletes_without_a_guest() -> void:
	var t := _apple_net([{"status": 200, "json": {"ok": true, "deleted": true}}])
	_sign_in_locally("Ada")
	Net.account.has_password = true
	var kept := _v3_panel("delete")
	assert_array(_actions(kept)).contains(["delete_now", "to_account"])
	await kept._on_action("to_account")
	assert_bool(kept.is_queued_for_deletion()).is_true()
	assert_array(t.requests).is_empty()
	assert_bool(Net.account.signed_in()).is_true()
	var p := _v3_panel("delete")
	p.guest_login = false
	p._password.text = "correct horse"
	await p._on_action("delete_now")
	assert_int(t.requests.size()).is_equal(1)
	assert_str(t.requests[0].method).is_equal("DELETE")
	assert_bool(Net.account.signed_in()).is_false()
	assert_bool(Net.deleted_here).is_true()
	assert_bool(p.is_queued_for_deletion()).is_true()
	_restore_net()

## C-243: the sign-in step's line after a deletion replaces the default one and goes with the next step.
func test_v3_notice_shows_on_sign_in_until_another_step() -> void:
	var p := AccountPanel.open(self, "sign_in", "", true, true, "Your account has been deleted.")
	assert_bool(p._subtitle.visible).is_true()
	assert_str(p._subtitle.text).is_equal("Your account has been deleted.")
	p.set_mode("sign_up")
	p.set_mode("sign_in")
	assert_bool(p._subtitle.visible).is_false()
	assert_str(p.notice).is_empty()
	await get_tree().process_frame # replaced keys are freed at the end of the frame
	p.queue_free()

## SEN-C-320: the birthday lists are at most six rows tall and scroll; they open on the item picked, the year list on
## this year − 25 while no year is picked (picking nothing by that). Both looks: the main farm's and the v3 one.
const OptionRows := preload("res://scenes/account/option_rows.gd")

func _open_list(o: OptionButton) -> PopupMenu:
	o.show_popup()
	await get_tree().process_frame
	return o.get_popup()

func _close_list(o: OptionButton) -> void:
	o.get_popup().hide()
	await get_tree().process_frame

func test_birthday_lists_show_six_rows_and_scroll_the_rest() -> void:
	_sign_in_locally()
	for look_v3 in [false, true]:
		var p := AccountPanel.open(self, "profile", "", look_v3, true)
		await get_tree().process_frame
		var screen := p.get_viewport().get_visible_rect().size.y
		for name in ["Month", "Day", "Year"]:
			var o := p.find_child(name, true, false) as OptionButton
			var list := await _open_list(o)
			assert_bool(list.visible).override_failure_message("%s list open" % name).is_true()
			assert_float(OptionRows.rows_shown(o)).override_failure_message("%s rows (v3 %s)" % [name, look_v3]) \
				.is_equal_approx(AccountPanel.BIRTHDAY_ROWS, 0.05)
			assert_float(float(list.size.y)).is_less(screen * 0.75)
			var scroll: ScrollContainer = list.find_children("*", "ScrollContainer", true, false)[0]
			assert_float(scroll.get_v_scroll_bar().max_value).is_greater(scroll.get_v_scroll_bar().page)
			await _close_list(o)
		p.queue_free()
		await get_tree().process_frame

func test_birthday_lists_open_on_the_item_picked_or_the_rest_year() -> void:
	_sign_in_locally()
	var p := AccountPanel.open(self, "profile", "", true, true)
	await get_tree().process_frame
	var month := p.find_child("Month", true, false) as OptionButton
	var day := p.find_child("Day", true, false) as OptionButton
	var year := p.find_child("Year", true, false) as OptionButton
	var this_year: int = Time.get_date_dict_from_system().year
	var rest := p._year_item(this_year - AccountPanel.BIRTHDAY_REST_AGE)
	assert_str(year.get_item_text(rest)).is_equal(str(this_year - 25))
	# Nothing picked: month and day open at their tops, the year list on this year − 25, still nothing picked.
	for o in [month, day]:
		var list := await _open_list(o)
		var scroll: ScrollContainer = list.find_children("*", "ScrollContainer", true, false)[0]
		assert_int(scroll.scroll_vertical).is_equal(0)
		await _close_list(o)
	await _open_list(year)
	assert_int(OptionRows.middle_item(year)).is_equal(rest)
	assert_int(year.selected).is_equal(0)
	# Picked from the open list as a tap does; the next opening shows it in the middle.
	var picked := rest + 20
	year.get_popup().index_pressed.emit(picked)
	await _close_list(year)
	assert_int(year.selected).is_equal(picked)
	await _open_list(year)
	assert_int(OptionRows.middle_item(year)).is_equal(picked)
	await _close_list(year)
	day.select(15)
	await _open_list(day)
	assert_int(OptionRows.middle_item(day)).is_equal(15)
	await _close_list(day)
	# The last month cannot sit in the middle: the list ends there, with December still in view.
	month.select(12)
	var list := await _open_list(month)
	var scroll: ScrollContainer = list.find_children("*", "ScrollContainer", true, false)[0]
	var bar := scroll.get_v_scroll_bar()
	assert_float(float(scroll.scroll_vertical)).is_equal_approx(bar.max_value - bar.page, 1.0)
	await _close_list(month)
	assert_str(str(p._selected_birthday())).is_equal("%d-12-15" % (this_year - 25 - 20))
	p.queue_free()

## The birthday picked through the lists is sent as before, and the age check stays the server's (UNDER_AGE).
func test_birthday_from_the_lists_is_saved_and_under_age_is_refused_as_before() -> void:
	var t := _apple_net([{"status": 422, "json": {"code": "UNDER_AGE"}},
		{"status": 200, "json": {"user_id": "u1", "display_name": "Ada", "birth_date": "2000-03-04"}}])
	_sign_in_locally()
	var p := AccountPanel.open(self, "profile", "", true, true)
	await get_tree().process_frame
	(p.find_child("Nickname", true, false) as LineEdit).text = "Ada"
	var month := p.find_child("Month", true, false) as OptionButton
	var day := p.find_child("Day", true, false) as OptionButton
	var year := p.find_child("Year", true, false) as OptionButton
	var this_year: int = Time.get_date_dict_from_system().year
	for pick in [[month, 12], [day, 31], [year, 1]]:
		await _open_list(pick[0])
		pick[0].get_popup().index_pressed.emit(pick[1])
		await _close_list(pick[0])
	# The youngest year listed is still this year − 13.
	assert_str(year.get_item_text(1)).is_equal(str(this_year - AccountPanel.MIN_AGE))
	await p._submit_profile()
	assert_str(t.last_body().birth_date).is_equal("%d-12-31" % (this_year - 13))
	assert_str(_status(p)).is_equal("You need to be at least 13 to add a birthday.")
	year.get_popup().index_pressed.emit(p._year_item(2000))
	month.get_popup().index_pressed.emit(3)
	day.get_popup().index_pressed.emit(4)
	await p._submit_profile()
	assert_str(t.last_body().birth_date).is_equal("2000-03-04")
	assert_int(t.requests.size()).is_equal(2)
	p.queue_free()
	_restore_net()

## V-1032 (W-1106 on an Android emulator): a finger dragged on the list only highlighted rows and picked one on lifting.
## A drag now scrolls the list and picks nothing; a fast one carries on; a tap still picks. Touch reaches the list as
## Godot's emulated mouse events, sent here in the screen's (root viewport's) own coordinates.
func _press(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	e.position = at
	e.global_position = at
	get_tree().root.push_input(e, true)

func _move(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	e.position = at
	e.global_position = at
	get_tree().root.push_input(e, true)

## Drags from `from` by `dy` in `steps` moves, a frame apart and held still a moment before lifting (no fling), or
## all at once and lifted at once if `fast` (a fling).
func _drag(from: Vector2, dy: float, steps := 8, fast := false) -> void:
	_press(from, true)
	await get_tree().process_frame
	for k in steps:
		_move(from + Vector2(0, dy * (k + 1) / steps))
		if not fast: await get_tree().process_frame
	if not fast: await get_tree().create_timer(0.15).timeout
	_press(from + Vector2(0, dy), false)
	await get_tree().process_frame
	await get_tree().process_frame

func _list_scroll(o: OptionButton) -> ScrollContainer:
	return o.get_popup().find_children("*", "ScrollContainer", true, false)[0]

func test_birthday_lists_scroll_under_a_dragged_finger_and_pick_nothing() -> void:
	_sign_in_locally()
	for look_v3 in [true, false]:
		var p := AccountPanel.open(self, "profile", "", look_v3, true)
		await get_tree().process_frame
		var year := p.find_child("Year", true, false) as OptionButton
		var list := await _open_list(year)
		var scroll := _list_scroll(year)
		var rect := Rect2(Vector2(list.position), Vector2(list.size))
		var from := scroll.scroll_vertical
		var dy := rect.size.y * 0.5
		# Up the screen: later years go by, earlier ones come up from below.
		await _drag(rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.75), -dy)
		assert_bool(list.visible).override_failure_message("still open after a drag (v3 %s)" % look_v3).is_true()
		assert_int(year.selected).is_equal(0)
		assert_int(scroll.scroll_vertical).is_between(from + int(dy) - 2, from + int(dy) + 2)
		assert_bool(OptionRows.dragging(year)).is_false()
		for i in list.item_count: assert_bool(list.is_item_disabled(i)).is_false()
		# And back down.
		await _drag(rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.25), dy)
		assert_int(scroll.scroll_vertical).is_between(from - 2, from + 2)
		assert_int(year.selected).is_equal(0)
		# A touch that barely moves is still a tap: it picks the row under it and closes the list.
		var at := rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.5)
		await _drag(at, 4.0, 2)
		assert_bool(list.visible).is_false()
		assert_int(year.selected).is_equal(OptionRows.middle_item(year))
		assert_int(year.selected).is_greater(0)
		p.queue_free()
		await get_tree().process_frame

func test_a_fast_drag_carries_the_list_on_and_a_touch_stops_it() -> void:
	_sign_in_locally()
	var p := AccountPanel.open(self, "profile", "", true, true)
	await get_tree().process_frame
	var year := p.find_child("Year", true, false) as OptionButton
	var list := await _open_list(year)
	var scroll := _list_scroll(year)
	var rect := Rect2(Vector2(list.position), Vector2(list.size))
	var from := scroll.scroll_vertical
	var dy := rect.size.y * 0.5
	await _drag(rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.75), -dy, 4, true)
	await get_tree().create_timer(OptionRows.FLING_SECS + 0.2).timeout
	assert_int(scroll.scroll_vertical).is_greater(from + int(dy) + 20)
	assert_bool(list.visible).is_true()
	assert_int(year.selected).is_equal(0)
	# Fling again, then a tap while it moves: it stops where it is and picks nothing.
	await _drag(rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.75), -dy, 4, true)
	await get_tree().process_frame
	var at := rect.position + rect.size * 0.5
	_press(at, true)
	await get_tree().process_frame
	var stopped := scroll.scroll_vertical
	_press(at, false)
	await get_tree().create_timer(OptionRows.FLING_SECS + 0.2).timeout
	assert_int(scroll.scroll_vertical).is_equal(stopped)
	assert_bool(list.visible).is_true()
	assert_int(year.selected).is_equal(0)
	for i in list.item_count: assert_bool(list.is_item_disabled(i)).is_false()
	await _close_list(year)
	p.queue_free()

## V-1041 (W-1106): the same swipe sometimes carried the year list to its very end. Moves handled in one frame read
## as an endless speed; the speed is now the way over the last FLING_WINDOW (at least one frame's time), and the
## carry stops at FLING_MAX_LISTS list heights.
func test_release_speed_is_the_recent_way_over_at_least_a_frame() -> void:
	var t0 := 10_000_000
	# 120 units in moves all handled at once: one frame's time, not none.
	assert_float(OptionRows.release_speed([[t0, 300.0], [t0, 260.0], [t0, 220.0], [t0, 180.0]], t0)) \
		.is_equal_approx(-120.0 * 60.0, 1.0)
	# Only the last FLING_WINDOW counts: 100 units over the 100 ms before lifting, not the slow start.
	assert_float(OptionRows.release_speed([[t0, 500.0], [t0 + 100_000, 490.0], [t0 + 150_000, 440.0],
		[t0 + 200_000, 390.0]], t0 + 200_000)).is_equal_approx(-1000.0, 1.0)
	# Held still before lifting: no recent move, no speed.
	assert_float(OptionRows.release_speed([[t0, 300.0], [t0 + 10_000, 200.0], [t0 + 300_000, 200.0]], t0 + 300_000)) \
		.is_equal(0.0)

## SEN-C-325 (V-1049, about 12 frames a second): frames slower than FLING_WINDOW left only the moves handled with the
## lift in the window, and a quick swipe read no speed. The move before the window now counts too: the finger's place
## at the window's start is read between it and the next, so a slow frame's step counts at its real pace, not more.
func test_release_speed_reads_slow_frames_at_their_real_time() -> void:
	var t0 := 10_000_000
	# 80 units a frame, frames 120 ms apart, the last move and the lift handled in one frame: 80 / 0.12 s.
	assert_float(OptionRows.release_speed([[t0, 500.0], [t0 + 120_000, 420.0], [t0 + 240_000, 340.0],
		[t0 + 240_000, 340.0]], t0 + 240_000)).is_equal_approx(-80.0 / 0.12, 1.0)
	# Only the lift in the window: the way from the move before it, over its 150 ms.
	assert_float(OptionRows.release_speed([[t0, 500.0], [t0 + 150_000, 380.0]], t0 + 150_000)) \
		.is_equal_approx(-800.0, 1.0)
	# Never faster than the finger was: the same 80 units over 120 ms from a still start read no more.
	assert_float(absf(OptionRows.release_speed([[t0, 500.0], [t0 + 120_000, 420.0], [t0 + 120_000, 420.0]],
		t0 + 120_000))).is_less_equal(80.0 / 0.12 + 1.0)
	# Held still past the window before lifting (where the last move was): no speed.
	assert_float(OptionRows.release_speed([[t0, 500.0], [t0 + 120_000, 420.0], [t0 + 400_000, 420.0]], t0 + 400_000)) \
		.is_equal(0.0)
	# However fast, the carry stops at FLING_MAX_LISTS list heights, either way.
	assert_float(OptionRows.fling_carry(-100_000.0, 280.0)).is_equal_approx(-OptionRows.FLING_MAX_LISTS * 280.0, 0.01)
	assert_float(OptionRows.fling_carry(100_000.0, 280.0)).is_equal_approx(OptionRows.FLING_MAX_LISTS * 280.0, 0.01)
	assert_float(OptionRows.fling_carry(-1000.0, 280.0)).is_equal_approx(-1000.0 * OptionRows.FLING_CARRY, 0.01)

## The same at slow frames on the open year list: moves `gap` seconds apart, the lift with the last one; the list
## carries on past the finger's way, and no further than FLING_MAX_LISTS list heights.
func test_a_swipe_at_slow_frames_carries_the_list_on_within_its_limit() -> void:
	_sign_in_locally()
	var p := AccountPanel.open(self, "profile", "", true, true)
	await get_tree().process_frame
	var year := p.find_child("Year", true, false) as OptionButton
	var list := await _open_list(year)
	var scroll := _list_scroll(year)
	var rect := Rect2(Vector2(list.position), Vector2(list.size))
	var from := scroll.scroll_vertical
	var dy := -rect.size.y * 0.5
	var at := rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.75)
	_press(at, true)
	for k in 4:
		await get_tree().create_timer(0.12).timeout
		_move(at + Vector2(0, dy * (k + 1) / 4))
	_press(at + Vector2(0, dy), false)
	await get_tree().create_timer(OptionRows.FLING_SECS + 0.2).timeout
	var went := scroll.scroll_vertical - from
	assert_int(went).is_greater(int(-dy) + 20)
	assert_float(float(went)).is_less_equal(-dy + OptionRows.FLING_MAX_LISTS * scroll.size.y + 2.0)
	assert_bool(list.visible).is_true()
	assert_int(year.selected).is_equal(0)
	await _close_list(year)
	p.queue_free()

## SEN-C-325: the v3 look's dropdown rows are one touch target (Look.LIST_ROW_H, 44) high, as the classic look's;
## Godot's own were about 23. Still six rows shown.
func test_dropdown_rows_are_a_touch_target_high_in_both_looks() -> void:
	_sign_in_locally()
	for look_v3 in [false, true]:
		var p := AccountPanel.open(self, "profile", "", look_v3, true)
		await get_tree().process_frame
		for name in ["Month", "Day", "Year"]:
			var o := p.find_child(name, true, false) as OptionButton
			await _open_list(o)
			var bar := _list_scroll(o).get_v_scroll_bar()
			assert_float(bar.max_value / o.item_count).override_failure_message("%s row (v3 %s)" % [name, look_v3]) \
				.is_equal_approx(AccountPanel.Look.LIST_ROW_H, 1.0)
			assert_float(OptionRows.rows_shown(o)).is_equal_approx(AccountPanel.BIRTHDAY_ROWS, 0.05)
			await _close_list(o)
		p.queue_free()
		await get_tree().process_frame

func test_a_fling_carries_the_list_no_more_than_its_limit() -> void:
	_sign_in_locally()
	var p := AccountPanel.open(self, "profile", "", true, true)
	await get_tree().process_frame
	var year := p.find_child("Year", true, false) as OptionButton
	for i in 5:
		var list := await _open_list(year)
		var scroll := _list_scroll(year)
		var rect := Rect2(Vector2(list.position), Vector2(list.size))
		var from := scroll.scroll_vertical
		var dy := rect.size.y * 0.5
		await _drag(rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.75), -dy, 4, true)
		await get_tree().create_timer(OptionRows.FLING_SECS + 0.2).timeout
		var went := scroll.scroll_vertical - from
		assert_int(went).is_greater(int(dy) + 20)
		assert_float(float(went)).is_less_equal(dy + OptionRows.FLING_MAX_LISTS * scroll.size.y + 2.0)
		# The list's end stays far: about 2001 at most a dozen rows on, never 1906.
		assert_float(float(went)).is_less(scroll.get_v_scroll_bar().max_value - scroll.get_v_scroll_bar().page - from)
		await _close_list(year)
	p.queue_free()
