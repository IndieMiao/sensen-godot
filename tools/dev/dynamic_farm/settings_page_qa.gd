extends Control
## Emulator QA entry for the dynamic farm's Settings in the v3 page type (SEN-C-677, C-85 ③): the profile
## (parcel_profile.gd) opens over a plain backdrop, signed in with a stand-in account held in memory only (nothing saved,
## no server: Net stays off, both Journey URLs point at a closed port), so Settings shows what a signed-in player's does —
## General (`Sound effects`, C-689), Privacy (`Farm visits`, `Blocked players ›`), Legal and the foot (Delete account, Sign out). The gear, the scroll and ‹
## are then real touches. Sign out and Delete account would ask a server that is not there: not for this entry.
## Staged only by tools/dev/dynamic_farm/gather_qa_apk.sh with GATHER_QA_ENTRY=settings; never the main scene of a
## delivered package.
const PROFILE := "res://scenes/dynamic_farm/parcel_profile.gd"

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color("9FB98A")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var net := get_node_or_null("/root/Net")
	if net != null:
		net.account.token = "settings-qa"
		net.account.user_id = "u-settings-qa"
	await get_tree().process_frame
	load(PROFILE).open(backdrop)
	print("SETTINGS_QA ready")
