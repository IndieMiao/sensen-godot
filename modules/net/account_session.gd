class_name AccountSession
extends RefCounted
## 邮箱账号（SGODOT-135）。账号 token 与游客 token 用同一个 ApiClient：登录后换成账号
## token，登出或 token 失效就回到游客（install_key）身份。
##
## 决定 1：邮箱账户自建，大陆可用，不经 Firebase。决定 2：游客只能浏览，建农场要登录。

signal changed(signed_in: bool)

const PATH := "user://account.json"
const PASSWORD_MIN := 8

var token := ""
var user_id := ""
var player_id := ""
var email := ""
var email_verified := false
## Apple 首登建的号没有密码：界面不显示改密、删号不要密码。
var has_password := true
## 账号资料（2026-09-28）：昵称必填；性别、生日选填。
var display_name := ""
var gender := ""
var gender_custom := ""
var birth_date := ""
var age := -1

## 北美常见的性别选项（全部选填）。值与服务端 profile.ts 的 GENDERS 一致。
const GENDERS := [["woman", "Woman"], ["man", "Man"], ["nonbinary", "Non-binary"],
	["self_describe", "Prefer to self-describe"], ["prefer_not_to_say", "Prefer not to say"]]

func signed_in() -> bool:
	return not token.is_empty() and not user_id.is_empty()

func profile_complete() -> bool:
	return signed_in() and not display_name.is_empty()

static func gender_label(value: String, custom := "") -> String:
	if value == "self_describe" and not custom.is_empty(): return custom
	for g in GENDERS:
		if g[0] == value: return g[1]
	return ""

func _reset_fields() -> void:
	token = ""
	user_id = ""
	player_id = ""
	email = ""
	email_verified = false
	has_password = true
	display_name = ""
	gender = ""
	gender_custom = ""
	birth_date = ""
	age = -1

func load_saved(path := PATH) -> bool:
	_reset_fields()
	if not FileAccess.file_exists(path): return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary: return false
	token = str(parsed.get("token", ""))
	user_id = str(parsed.get("user_id", ""))
	player_id = str(parsed.get("player_id", ""))
	email = str(parsed.get("email", ""))
	email_verified = bool(parsed.get("email_verified", false))
	has_password = bool(parsed.get("has_password", true))
	_adopt_profile(parsed)
	return signed_in()

func save(path := PATH) -> bool:
	return write_atomic(path, JSON.stringify({"token": token, "user_id": user_id, "player_id": player_id,
		"email": email, "email_verified": email_verified, "has_password": has_password, "display_name": display_name, "gender": gender,
		"gender_custom": gender_custom, "birth_date": birth_date, "age": age}))

## 账号文件一次写完（C-110）：先完整写进同目录的临时文件，再改名替换。改名是原子的，闪退或写到一半
## 被杀时，磁盘上要么是旧文件，要么是新文件，不会留下半个 JSON。没写完的临时文件读档时不看。
static func write_atomic(path: String, text: String) -> bool:
	var temp := path + ".tmp"
	if not write_temp(temp, text):
		_remove(temp)
		return false
	return commit_temp(temp, path)

static func write_temp(temp: String, text: String) -> bool:
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null: return false
	var ok := f.store_string(text)
	f.flush()
	ok = ok and f.get_error() == OK
	f.close()
	return ok

static func commit_temp(temp: String, path: String) -> bool:
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), ProjectSettings.globalize_path(path)) == OK: return true
	_remove(temp)
	return false

static func _remove(path: String) -> void:
	if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func clear(path := PATH) -> void:
	_reset_fields()
	_remove(path)
	_remove(path + ".tmp")

## 接收服务端账号回包（注册 / 登录 / 重置 / users/me）。token 缺省时保留原 token。
func adopt(body: Dictionary, path := PATH) -> void:
	if body.has("token"): token = str(body.token)
	user_id = str(body.get("user_id", user_id))
	player_id = str(body.get("player_id", player_id))
	email = str(body.get("email", email)) if body.get("email") != null else email
	email_verified = bool(body.get("email_verified", email_verified))
	has_password = bool(body.get("has_password", has_password))
	_adopt_profile(body)
	save(path)

func _adopt_profile(body: Dictionary) -> void:
	if body.has("display_name"): display_name = "" if body.display_name == null else str(body.display_name)
	if body.has("gender"): gender = "" if body.gender == null else str(body.gender)
	if body.has("gender_custom"): gender_custom = "" if body.gender_custom == null else str(body.gender_custom)
	if body.has("birth_date"): birth_date = "" if body.birth_date == null else str(body.birth_date)
	if body.has("age"): age = -1 if body.age == null else int(body.age)

static func valid_email(value: String) -> bool:
	var e := value.strip_edges()
	if e.length() > 254 or e.contains(" "): return false
	var at := e.find("@")
	return at > 0 and e.find(".", at + 2) > at + 1 and not e.ends_with(".")

static func valid_password(value: String) -> bool:
	return value.length() >= PASSWORD_MIN and value.length() <= 128 and not value.strip_edges().is_empty()

## 服务端错误码 → 给玩家看的一句话（英文源串，zh_CN.json 翻译）。
static func describe(code: String) -> String:
	match code:
		"INVALID_EMAIL": return "Enter a valid email address."
		"WEAK_PASSWORD": return "Use at least 8 characters for your password."
		"EMAIL_TAKEN": return "This email already has an account. Sign in instead."
		"INVALID_CREDENTIALS": return "Email or password is incorrect."
		"CODE_INVALID": return "That code is not right. Check the email and try again."
		"CODE_EXPIRED": return "That code has expired. Send a new one."
		"CODE_LOCKED": return "Too many wrong codes. Send a new one."
		"CODE_COOLDOWN": return "A code was just sent. Wait a minute before asking again."
		"RATE_LIMITED": return "Too many attempts. Try again later."
		"LOGIN_REQUIRED": return "Sign in to create your farm."
		"INVALID_NAME": return "Nicknames are 2–24 characters and can't be an email address."
		# The nickname hits the server's blocklist (C-332).
		"NAME_NOT_ALLOWED": return "This nickname isn't allowed. Try another one."
		"INVALID_GENDER": return "Tell us how you describe your gender, or pick another option."
		"INVALID_BIRTH_DATE": return "Check your birthday."
		"UNDER_AGE": return "You need to be at least 13 to add a birthday."
		"SAME_PASSWORD": return "Choose a password different from your current one."
		"PASSWORD_MISMATCH": return "The two passwords don't match."
		"TRANSPORT": return "Can't reach the server. Check your connection."
		"EMAIL_IN_USE": return "This email already has an account. Sign in with your email and password first."
		# The server takes no new accounts (invite accounts only): sign-up and a first Google or Apple sign-in.
		"SIGNUP_CLOSED": return "New accounts aren't open yet. Sign in with an existing account."
		"APPLE_CANCELED", "GOOGLE_CANCELED": return ""
		"GOOGLE_NO_ACCOUNT": return "Add a Google account to this phone first."
		"GOOGLE_UNAVAILABLE": return "Sign in with Google isn't available on this phone."
		# The server has Google sign-in off (C-272; production by the owner's Q-243): not the phone's fault.
		"GOOGLE_OFF": return "Google sign-in isn't available yet. Sign in with email instead."
		"APPLE_UNAVAILABLE", "APPLE_NOT_HANDLED", "APPLE_TIMEOUT": return "Sign in with Apple isn't available right now."
	if code.begins_with("APPLE_"): return "Sign in with Apple failed. Please try again."
	if code.begins_with("GOOGLE_"): return "Sign in with Google failed. Please try again."
	return "Something went wrong. Please try again."

## 以下接口只发请求、回 {ok, code, body}；token 切换由 NetService 负责。
static func register(client: ApiClient, p_email: String, password: String) -> Dictionary:
	return _result(await client.request("POST", "/auth/email/register", {"email": p_email.strip_edges(), "password": password}))

static func login(client: ApiClient, p_email: String, password: String) -> Dictionary:
	return _result(await client.request("POST", "/auth/email/login", {"email": p_email.strip_edges(), "password": password}))

static func request_code(client: ApiClient, p_email: String, purpose: String) -> Dictionary:
	return _result(await client.request("POST", "/auth/email/code", {"email": p_email.strip_edges(), "purpose": purpose}))

static func verify(client: ApiClient, code: String) -> Dictionary:
	return _result(await client.request("POST", "/auth/email/verify", {"code": code.strip_edges()}))

static func reset(client: ApiClient, p_email: String, code: String, password: String) -> Dictionary:
	return _result(await client.request("POST", "/auth/email/reset",
		{"email": p_email.strip_edges(), "code": code.strip_edges(), "password": password}))

## Apple 首次授权才给名字，顺带发上去作为默认昵称。
static func apple_sign_in(client: ApiClient, identity_token: String, nonce: String, given_name := "", family_name := "", authorization_code := "") -> Dictionary:
	return await _post_once_more(client, "/auth/apple", {"identity_token": identity_token, "nonce": nonce,
		"given_name": given_name, "family_name": family_name, "authorization_code": authorization_code})

## The server answers 503 GOOGLE_UNAVAILABLE while its Google sign-in is off (GOOGLE_CLIENT_IDS empty) or it cannot
## check the token; that becomes GOOGLE_OFF, so the player is not told the phone lacks Google (C-272). The native
## side's GOOGLE_UNAVAILABLE (no Google Play services) keeps its own line.
static func google_sign_in(client: ApiClient, id_token: String, nonce: String) -> Dictionary:
	var result := await _post_once_more(client, "/auth/google", {"id_token": id_token, "nonce": nonce})
	if str(result.code) == "GOOGLE_UNAVAILABLE": result.code = "GOOGLE_OFF"
	return result

## 第三方登录的 token 有效期内可重发：网络失败（没到服务器）时再试一次，服务端错误不重试。
static func _post_once_more(client: ApiClient, path: String, body: Dictionary) -> Dictionary:
	var result := _result(await client.request("POST", path, body))
	if str(result.code) == "TRANSPORT": result = _result(await client.request("POST", path, body))
	return result

static func me(client: ApiClient) -> Dictionary:
	return _result(await client.request("GET", "/users/me"))

static func update_profile(client: ApiClient, profile: Dictionary) -> Dictionary:
	return _result(await client.request("PUT", "/users/me/profile", profile))

static func change_password(client: ApiClient, current: String, next: String) -> Dictionary:
	return _result(await client.request("POST", "/auth/email/password", {"current_password": current, "new_password": next}))

static func delete_account(client: ApiClient, password: String) -> Dictionary:
	return _result(await client.request("DELETE", "/users/me", {"password": password}))

static func _result(r: ApiClient.Response) -> Dictionary:
	if not r.ok: return {"ok": false, "code": "TRANSPORT", "status": 0, "body": {}}
	var code := "" if r.is_success() else str(r.json.get("code", "HTTP_%d" % r.status))
	return {"ok": r.is_success(), "code": code, "status": r.status, "body": r.json}
