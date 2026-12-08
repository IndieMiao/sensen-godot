extends RefCounted
## C-531 (SEN-C-513's second batch, SEN-C-520's voice; SEN-Q-835 D4): the dynamic farm's first-launch age page, after P0's
## (scenes/p0/account/p0_acc_age.gd, without its consent row: the dynamic farm asks consent before the first chat,
## SEN-C-526). The first time the map opens on this phone — a new install, or an older one updated — it asks the birth
## year before anything else (sign-in included); `this year − birth year ≥ 14` passes (P0AgeCard.ok_for). Only the
## answer is kept, on this phone (RECORD: {age_ok: true} or {age_ok: false}); the year never is, nothing is sent, and
## once answered it is not asked again. A no keeps the game open but not chat or voice: the chat and voice entries
## (SEN-C-525, SEN-C-530, SEN-C-520) open only when chat_allowed() / voice_allowed() say so.
## The page is on unless `sensen/dynamic_farm/age_gate` is false (on by default).

const RECORD := "user://dynamic_farm_age.json"
const SETTING := "sensen/dynamic_farm/age_gate"
## Loaded when used, not preloaded: the page's UI kit names the Localization autoload, which a script compiled before
## the autoloads (the map's headless tests) cannot see.
const AGE_CARD := "res://scenes/p0/panels/p0_age_card.gd"
const AGE_PAGE := "res://scenes/p0/account/p0_acc_age.gd"

## Where the answer is kept (tests point it at their own file).
static var record_path := RECORD

## The page shows on first launch in this package.
static func enabled() -> bool:
	return bool(ProjectSettings.get_setting(SETTING, true))

## The page is still to be answered on this phone.
static func needs_asking() -> bool:
	return enabled() and not answered()

## This phone kept an answer (yes or no).
static func answered() -> bool:
	return kept().get("age_ok") is bool

## The answer kept was old enough.
static func passed() -> bool:
	var ok = kept().get("age_ok")
	return ok is bool and ok

static func chat_allowed() -> bool: return passed()
static func voice_allowed() -> bool: return passed()

## Old enough by the year alone (P0's rule: 14 by the year, so everyone let through is 13 or more).
static func ok_for(born: int, now: int) -> bool:
	return load(AGE_CARD).ok_for(born, now)

## The answer, kept: only yes or no.
static func keep(ok: bool) -> void:
	var f := FileAccess.open(record_path, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify({"age_ok": ok}))

## What this phone kept ({} when nothing, or nothing readable).
static func kept() -> Dictionary:
	if not FileAccess.file_exists(record_path): return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(record_path))
	return data if data is Dictionary else {}

## The page (P0's AGE without the consent row): `agreed(age_ok)` on Born in …?'s Yes.
static func page(this_year := 0) -> Control:
	return load(AGE_PAGE).new(this_year, false)
