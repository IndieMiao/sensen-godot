extends Node3D
## Farming inside the owner's own dynamic parcel (C-34, rules Q-39): clear a core obstacle,
## till, sow a carrot and harvest it into the bag. One press of the main key does one step.
## Energy (C-148, P0's numbers): clearing, tilling, sowing and gathering cost it, harvesting is free;
## the key shows the price (`3 Energy`), short of it it turns amber (`Need 3 Energy`, LOCK-10) and a press
## opens P0's Energy card (LOCK-09) instead of sending. The top bar shows P0's Energy chip (LOCK-06);
## at the cottage's door the key tills like any farmland (SEN-C-629: no Rest; Jasmine's Coffee restores). The store (server or local stand-in) is authoritative; this node
## only checks the spatial rules the server cannot (ParcelSpace) and draws the result.
## Soil and carrots are drawn by ParcelCropArt (C-138: 1×1 dry or wet soil blocks, seven
## carrot stages). Watering (C-151): a sown carrot sits on dry soil and does not grow; at the well the key
## fills the pail (`Fill`, 2 Energy), on a dry carrot it waters it (`Water`, one of the pail's 3) and the soil turns wet. Main-farm pieces are reused read-only: P0 names and icons, and the main
## farm's UI kit (C-74): the quick bar, the action key and item flights into the bag; the bag
## is the UI v3 modal panel and gains the v3 float (C-105). Nothing of P0Ui / P0Runtime; the
## parcel's own coins (C-59) show in the scene's top bar as the main HUD's coins capsule, its
## Energy (C-148) beside them as the main HUD's Energy chip.
## Outer gathering (C-60, ParcelGather): near a tree, flower or rock of the extension the key gathers it until it grows
## back. Gathering never touches the walk, the layout or collision. C-236 (SEN-C-234 D-558, owner SEN-Q-345; numbers
## SEN-Q-342): the key reads `Chop` / `Break` / `Pick` with the object's whole price; a tree takes 3 chops, a rock 2
## hits, a herb one pull (GatherStage plays them with C-235's art); the last one sends the one `gather`, and its drops,
## floats and flights wait for the reply. A felled tree leaves its stump, a broken rock its scree, a pulled herb nothing
## (C-234#50) until they grow back. The yard's obstacles (Q4) are chopped, broken and pulled the same way, then gone.
## With a body (the scene, C-73) a press first walks the player beside the cell and plays the
## main farm's labour clip; the command goes out with the clip and its result lands as it ends.
## Livestock (C-154, ParcelLivestock): near a coop's feeder the key reads `Feed` (`1 Energy`); a carrot goes in, and
## the hen lays an egg on the ground `produce_seconds` later. Walking within reach of a laid egg picks it up by
## itself: it flies into the player and on into the Bag (`+1 Egg`), the server checking each egg is taken once.
## The coop's own floor is walked, never farmed: its cells show no key of their own; since C-175 a tap on it offers the
## nearest feeder's Feed, and the press walks there first. The barn (C-181) works the same way: two carrots a feeding
## (`Need 2 more Carrot` when short), a cow gives milk on the ground 15 minutes later.
## The in-game phone (C-107, design C-85 ⑧): the top bar's task button drops the guide's steps under the bar (C-T1–T3)
## and the phone button at the right opens the phone (Tasks / Inbox / Collection, ParcelPhone); both read the save.
## C-287 (SEN-C-285 playtest G03, G09, G10): the guide's Harvest and gather cards say to walk up to their target, which
## an arrow marks (GuidePointer), until the key reads the step's verb, then to press it; the Seeds end counts the seed.
## Flatten (C-292, owner SEN-C-277#9): tilled soil, sown or not, can be flattened (free); a sown cell asks first
## (`ask_flatten`), the crop being lost with no seed back. C-302 (SEN-C-294 R4, owner SEN-Q-462): it is the second action, a
## small clay capsule left of the main key (UiSecondAction: the hoe and `Flatten`) while the bag holds the hoe; the main key
## keeps Sow / Water / Harvest there. Picking the hoe in the bag no longer puts it "in hand".
## C-302 (SEN-C-294 figure 2, R3 / R4): the key's badge is the thing the press uses (Till the hoe, Sow the seed, Water and
## Fill the pail, Feed the feed, gathering its tool; nothing for Harvest or a refusal) and the quick bar frames that
## same thing in gold (`key_item`). The bar's middle slots hold only the tools and the feeds (`bar_items`); the bag's
## Blueprints tab holds the blueprint book (the scene's `blueprint_page`), the Bag end's blue disc counts what can be placed.
## C-619 (LOCK-02 复议: owner SEN-C-610, C-610#4, the confirmed plan C-610#5): a tap selects (`tap`); a tap on the thing
## already selected walks up to it and does it whole (`go`): a tree chopped down, a rock broken, a cell's step done, a
## feeder's animals fed; then the player stops. While something is being done a tap elsewhere only moves the selection
## box; a second tap there stops what is being done and does that instead. The main key works as before.
signal state_changed(farm: Dictionary)
## prefetch_enter's reply has come (C-289).
signal _early_replied

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
## Development only (C-304, debug builds only): the save comes this much later (ms), standing in for a slow network
## (the host's Back to map then shows after its load_back_after_ms).
const SAVE_DELAY_SETTING := "sensen/dynamic_farm/qa_save_delay_ms"
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Land = preload("res://modules/dynamic_farm/parcel_land.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const BagSeen = preload("res://modules/dynamic_farm/parcel_bag_seen.gd")
const BagPages = preload("res://modules/dynamic_farm/parcel_bag_pages.gd")
## SEN-C-816 (design SEN-C-784 v5, owner SEN-Q-1283): the Items page's Animals page.
const AnimalsPage = preload("res://scenes/dynamic_farm/bag_animals_page.gd")
const Gather = preload("res://modules/dynamic_farm/parcel_gather.gd")
const Guide = preload("res://modules/dynamic_farm/parcel_guide.gd")
const GatherFx = preload("res://modules/dynamic_farm/gather_fx.gd")
const GatherStage = preload("res://scenes/dynamic_farm/gather_stage.gd")
const GuidePointer = preload("res://scenes/dynamic_farm/guide_pointer.gd")
const Palette = preload("res://modules/dynamic_farm/farm_palette.gd")
const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")
const Livestock = preload("res://scenes/dynamic_farm/parcel_livestock.gd")
const LivestockArt = preload("res://modules/dynamic_farm/farm_livestock.gd")
## How near a feeder (m, its centre on the ground) the key offers Feed (C-154): the bowl is solid, so the player
## stands at least ~0.5 m from its centre.
const FEED_REACH_M := 1.1
## C-175: a tap on a coop's floor offers its nearest feeder within this distance (m; a coop is 7×5 cells), and the
## press walks the player up to it first, as Fill walks up to the well.
const FEED_TAP_M := 8.0
const Tasks = preload("res://modules/dynamic_farm/parcel_tasks.gd")
const Phone = preload("res://scenes/dynamic_farm/parcel_phone.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const Meals = preload("res://modules/dynamic_farm/parcel_meals.gd")
const Coffee = preload("res://modules/dynamic_farm/parcel_coffee.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const Regrow = preload("res://modules/dynamic_farm/parcel_regrow.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const WildArt = preload("res://modules/dynamic_farm/parcel_wild_art.gd")
const Proxy = preload("res://modules/dynamic_farm/farm_prop_proxy.gd")
## SEN-C-777: a processing building's panel and its words.
const WorkshopPanel = preload("res://scenes/dynamic_farm/workshop_panel.gd")
const ProcessingCopy = preload("res://modules/dynamic_farm/processing_copy.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
## Which task the player last saw in the drop-down or the phone, per parcel on this device: a newer one marks the task
## and phone buttons (`badge/notify`) until it is seen. SEN-C-598: the phone button away from the farm keeps it too.
const PhoneSeen = preload("res://modules/dynamic_farm/parcel_phone_seen.gd")
const Away = preload("res://modules/dynamic_farm/parcel_away.gd")
const LockCard = preload("res://scenes/dynamic_farm/lock_card.gd")
const PHONE_SEEN_PATH := PhoneSeen.PATH
## The phone's bottom sits this far above its button (C-L5), its right edge this far in from the screen's (C-L5), and the
## phone button this far above the action key (C-L3's column spacing).
const PHONE_ABOVE_BUTTON := UiTokens.SPACE_S4
const PHONE_RIGHT := 14.0
const PHONE_BUTTON_GAP := UiTokens.SPACE_S4
## The drop-down's first row under the top bar (C-T1: 10 under the HUD).
const DROP_DOWN_GAP := 10.0
## Development only: draw every tilled cell as wet soil (C-138 captures). The game draws a watered crop's cell wet (C-151).
const WET_SOIL_SETTING := "sensen/dynamic_farm/preview_wet_soil"
## C-288 (G06): the target cell's dashed frame stands MARKER_LIFT (m) over bare ground and MARKER_CLEARANCE (m) over
## the top of a tilled soil block (ParcelCropArt.soil_top, 0.144 m with the current block; before it sat at 0.045 m,
## inside the soil). Its look: MARKER_SHADER, at least MARKER_MIN_LINE_PX wide on screen with a MARKER_RIM_PX dark rim.
const MARKER_LIFT := 0.045
const MARKER_CLEARANCE := 0.02
const MARKER_MIN_LINE_PX := 2.0
const MARKER_RIM_PX := 1.5
const MARKER_SHADER := preload("res://modules/dynamic_farm/target_cell.gdshader")
## C-141 crop sway (C-140's owner-confirmed design, attachment-1069 §3, SEN-Q-321): a walking player shakes the
## carrots they brush past; ripe carrots sway (ParcelCropArt). On unless this setting turns it off.
const SWAY_SETTING := "sensen/dynamic_farm/crop_sway"
## Player centre to plant centre on the ground (m): body radius 0.3 + crown radius about 0.25.
const SWAY_TRIGGER_M := 0.55
## Slower than this (m/s) brushes nothing: turning on the spot, pushing against a wall.
const SWAY_MIN_SPEED := 0.5
## One plant shakes again only after this long (s).
const SWAY_COOLDOWN_S := 0.6
## Shake amplitude by carrot stage 0..6 (tilled .. maturity). The design's four growth steps 0.45 / 0.65 / 0.85 / 1.0
## spread over C-139's six plant stages: seedlings move less, the mature plant the full 13.5°.
const SWAY_STAGE_AMP := [0.0, 0.45, 0.56, 0.67, 0.78, 0.89, 1.0]
## The tools first (C-151: the pail beside the hoe), then seeds and crops (C-231: the 0.4.7 crops in their level order);
## C-262: kept in ParcelItems, the cottage's bag starts with them too.
const BAG_ORDER := ParcelItems.BAG_LEAD
## Parcel items the main farm's content table does not name (C-74#33, copy per C-45). The icon is a placeholder from
## the existing set (the HUD's home), no new art.
## C-151: `Water` is P0's key (P0Logic, the plot's Water); `Fill` draws the pail at the well (打水, SEN-C-151).
const VERBS := {"clear": "Clear", "till": "Till", "sow": "Sow", "harvest": "Harvest", "gather": "Gather",
	"feed": "Feed", "fill": "Fill", "water": "Water", "flatten": "Flatten", "pick": "Pick", "fertilize": "Fertilize"}
## C-292 (SEN-C-277#9): Flatten on a sown cell asks first, the crop being lost with no seed back (copy per C-45).
const FLATTEN_ASK := "Flatten this plot?"
const FLATTEN_LOSS := "The %s here will be lost."
const FLATTEN_CANCEL := "Cancel"
## The Flatten question's card width (C-229's Store question card, building_arrange.gd CARD_W).
const FLATTEN_CARD_W := 320.0
## C-236: kinds whose one hit is a pull (the herb, the yard's weed): the plant comes up into the hand.
const PULLED := ["flower", "weed"]
## C-691 (SEN-C-690 F1–F5): the sound a work verb's success makes (work()). Gathering and clearing keep their own
## (SEN-C-236, GatherStage); Feed makes none.
const WORK_SOUNDS := {"till": Sfx.DIG, "flatten": Sfx.DIG, "sow": Sfx.SOW, "water": Sfx.WATER, "fill": Sfx.WELL,
	"harvest": Sfx.HARVEST}
## C-151: the pail's refusals in the till tool's form (`Need a spade`, C-649; was `Need a hoe`): Need a pail / Pail empty / Pail full.
const REFUSALS := {Space.OUTSIDE: "Not farmland", Space.PATH: "On the path", Space.HOUSE: "House here",
	Space.NO_TOOL: "Need a spade", Space.NO_SEED: "No seeds",
	Space.NO_PAIL: "Need a pail", Space.PAIL_EMPTY: "Pail empty", Space.PAIL_FULL: "Pail full",
	# SEN-C-776 (R29): the land used up; copy for PM (C-45).
	Space.LAND_FULL: "Land full",
	# SEN-C-793 (R29): a core cell outside the land's rectangles; copy finalised by PM (SEN-C-793#22).
	Space.OUTSIDE_LAND: "Outside land"}
## SEN-C-793: the server's OUTSIDE_LAND (a till or a building outside the land's rectangles); copy finalised by PM (SEN-C-793#22).
const OUTSIDE_LAND_TOAST := "Outside land · Expand at Scott's"
## SEN-C-793 (R29): the outline round the land's rectangles on the owner's farm: a band this wide (m) along the inside of
## the edge, this high over the ground, in this colour (unshaded); the land inside it lightly washed (LAND_FILL_COLOR).
const LAND_EDGE_WIDTH := 0.12
const LAND_EDGE_LIFT := 0.02
const LAND_EDGE_COLOR := Color(1.0, 0.97, 0.86)
const LAND_FILL_COLOR := Color(1.0, 0.97, 0.86, 0.16)
## SEN-C-776: the server's NO_LAND (a till or a building past the parcel's land) says where more comes from; copy for PM.
const LAND_FULL_TOAST := "Land full · Expand at Scott's"
## SEN-C-779: a bought second or third parcel never grows, so its NO_LAND / OUTSIDE_LAND toast stops before Scott's (PM, C-779#162).
static func land_toast(code: String, state: Dictionary) -> String:
	if ParcelFarm.bought(state): return "Land full" if code == "NO_LAND" else "Outside land"
	return LAND_FULL_TOAST if code == "NO_LAND" else OUTSIDE_LAND_TOAST

## The server's pail refusals (C-151), when its state disagreed with the key's: shown as the key would have said.
const POUR_REFUSALS := {"PAIL_EMPTY": Space.PAIL_EMPTY, "PAIL_FULL": Space.PAIL_FULL, "NO_PAIL": Space.NO_PAIL}
## Crop stages follow server time; redraw them this often.
const REDRAW_S := 0.25
## How close (m, ground plane) the player must be to an outer object's bounds to gather it.
const GATHER_REACH_M := 1.2
## C-619: a second tap walks the player to a cell whose middle is within this share of GATHER_REACH_M (a margin for where
## the walk ends in the cell).
const STAND_REACH := 0.8
## Gather refusals: grows back later, or tapped from too far away.
const REGROWING := "regrowing"
const TOO_FAR := "too_far"
## C-619: refusals that say there is nothing to do on the cell (not an interaction point): a second tap there does nothing.
const NOTHING_THERE := [Space.OUTSIDE, Space.PATH, Space.HOUSE, Space.OUTSIDE_LAND]
## How long one press's labour clip plays; the command's result is shown when it ends.
const LABOUR_S := 1.2
const UNREACHABLE := "Can't reach it"
## The bag panel (UI v3 C-P5): three columns of round slots, at least three rows; the hero is C-86's bag (UiArt).
const BAG_COLUMNS := 3
const BAG_MIN_SLOTS := 9
const BAG_HERO := UiArt.HERO_BAG
## C-302 (SEN-C-294 R2, owner SEN-Q-462): the bag's pages and their tabs' words (LOCK-23; copy per C-45), and how fast the
## bag fades into a placement (D5: 120).
const TAB_ITEMS := "items"
const TAB_BLUEPRINTS := "blueprints"
const TAB_ITEMS_TITLE := "Items"
const TAB_BLUEPRINTS_TITLE := "Blueprints"
const BAG_FADE_MS := 120.0
## Floats start this far above what they rise from (the caller puts them 40 above the object).
const FLOAT_ABOVE := 40.0
## C-683 (C-236's V-832): a float group ends its rise at least this far under the guide bar (float_clear_of_guide).
const FLOAT_GUIDE_GAP := UiTokens.SPACE_S4
## The action key's bottom sits this far above the quick bar (P0Ui._KEY_ABOVE_BAR, BAR-1).
const KEY_ABOVE_BAR := 40.0
## C-302: the second action's capsule ends this far left of the action key group.
const SECOND_GAP := 6.0
## The guide's card top under the scene's top bar (its 44 row at the v3 safe inset, C-L2) and a page gap.
const TIP_TOP := UiTokens.SIZE_SCREEN_SAFE_INSET + UiTokens.SIZE_TOUCH_MIN + UiTokens.SPACE_PAGE
const LOADING := "Loading your farm…"
const OPEN_FAILED := "Could not open your farm."
## SEN-C-829 (R37): the card back on the farm after a while away (copy finalised by PM per SEN-C-45 in SEN-C-829#14: no
## subtitle).
const AWAY_LINES := {"title": "While you were away", "other": "Other items", "count": "×%d", "ok": "OK"}
## The Energy card's scrim (P0Ui.open_energy_card: UiTokens.OPACITY_SCRIM_MODAL over P0's veil colour).
const SCRIM := Color(0.184, 0.227, 0.2, UiTokens.OPACITY_SCRIM_MODAL)

var store: RefCounted
## C-391: another player's farm, visited (the store is parcel_visit.gd's, read only): it is drawn as the owner sees it
## (buildings, fields, crops, drops, the yard, what was gathered) and nothing more. None of the controls show (no key,
## quick bar, bag, phone, tasks, guide, Energy or coins; `_ui` stays hidden), a tap picks nothing, no target cell is
## marked and nothing is picked up or sent. Set before setup.
var visiting := false
var rules := {}
var farm := {}
var farm_version := -1
var target := Vector2i(-1, -1)
var current := {}
var picked = null
## Index into `gatherables` of a tapped outer object, -1 when none (cleared when the player moves).
var picked_object := -1
## The parcel's gatherable outer objects (ParcelGather.objects), fixed for the visit.
var gatherables: Array = []
var busy := false
## prefetch_enter's reply until enter() takes it, and whether it is still awaited.
var _early: Variant = null
var _early_waiting := false
## The farm could not be opened; the key offers Retry.
var unavailable := false
## Another mode owns the screen (house placement, C-33): no key, no target.
var held := false:
	set(value):
		held = value
		if value:
			close_bag()
			close_workshop()
			close_energy()
			close_phone()
			if drop_down != null: drop_down.fold()
		if _key != null: _refresh_key()
		_refresh_tip()
		_refresh_tasks()
		if not value and _bar != null: _draw_bag()
## The cell a press is walking to or working; the key keeps it while the press runs.
var job = null
## C-619: what a second tap is doing ({} none): {cell (Vector2i or null), object (index into `gatherables`, -1)}. The key
## shows it while it runs; the selection (`picked`, `picked_object`) may move on meanwhile.
var doing := {}
## C-619: bumped by each second tap (the one running stops when it sees a later one); a doing is running; a stop is asked
## for (the walk is cut, the hits stop as the stick stops them; a command already out finishes); the hits go on as a
## held key's do.
var _doing_run := 0
var _running := false
var _cut := false
var _auto := false

var _data: Dictionary
var _walk: RefCounted
var _core_plan: Dictionary
var _recipe: Variant
var _core_root: Node3D
var _proxies: Array = []
## Every cell an uncleared core obstacle covers -> its anchor cell (a tree covers a block).
var _obstacles := {}
## Anchor cell -> index in the core layout; anchors name obstacles in `cleared`.
var _anchors := {}
var _removed := {}
var _path := {}
## SEN-C-793 (R29): the land's rectangles for the save's steps (ParcelLand.zone_of; [Rect2i]); `_data.land_zone` holds
## their core cells for tilling (ParcelSpace) and building (FarmBuilding), and LandEdge outlines them. Owner only.
var land_rects: Array = []
var _land_steps := -1
var land_edge: MeshInstance3D
## C-307: the yard's refreshed things (the save's `wild`) as drawn: their layer, the save's wild it was drawn from,
## the layout (WildArt.layout), each cell's drawn instance ([batch, instance]) and the walk profiles of the solid ones.
var _wild_root: Node3D
var _wild_shown = null
var _wild_items := {}
var _wild_drawn := {}
var _wild_proxies := []
## C-307: a solid thing came up where the player stood at the last redraw; it is bound once they step off.
var _wild_deferred := false
var _clock_offset_ms := 0
var _crop_art: CropArt
## C-154: the animals and drops of the parcel's livestock buildings.
var livestock: Livestock
## Drop ids whose pick_up is out.
var _picking := []
## Draw tilled soil wet (WET_SOIL_SETTING; probes may set it too).
var wet_soil_preview := false
var _marker: MeshInstance3D
var _marker_material: ShaderMaterial
var _marker_shown := false
var _keys: UiActionKey
var _key: UiSceneAction
var _bar: UiQuickBar
var _toast: ToastLayer
## C-338: when _build_ui made each part of the controls, [part, µs (Time.get_ticks_usec)] from "start"; also printed as
## the FARM_UI_BUILD line ({"us": the whole, "parts": [part, µs it took]}), which a device's cold entry is timed by.
var ui_parts: Array = []
var _ui: Control
## SEN-C-777: the processing building's panel open over the farm (open_workshop), else null.
var workshop: Control
## The open bag panel (null when closed; one closing plays out on its own) and its slots by item id.
var _bag: UiModalPanel
var _slots: GridContainer
var _bag_slots := {}
## The selected item in the bag ("" none) and the line naming it under the slots.
var bag_selected := ""
## SEN-C-818: the lock card over the bag (lock_card.gd), else null.
var lock_card: Control
## C-231: the seed the player picked in the bag; the key sows it (and the Seeds end shows it) while the bag holds it.
var sow_seed := ""
## C-302: the second action on the target ({} none; Space.second_action) and its capsule left of the main key.
var second := {}
var _second: UiSecondAction
## C-302 (SEN-C-294 R2 / D1): the bag's page tabs (Items · Blueprints), the page shown ("items" / "blueprints") and the
## Blueprints page while shown (the scene's blueprint_page(), the blueprint book), else null.
var _tabs: UiPanelTabs
var bag_tab := ""
## SEN-C-641 (C-640 v3, owner SEN-Q-992): the Items page's second row `All · Seeds · Materials · Fish` (BagPages), the
## page it shows (BagPages.ALL … , "" while closed) and the rules' sorting (BagPages.categories, read at load).
var _sub_tabs: UiSubTabs
var bag_page := ""
var _bag_cats := {}
## SEN-C-816: the Animals page while it shows (null otherwise) and the scroll holding it in the slots' place; how many
## animal kinds came into the bag since it was last opened (on the Bag end's disc with the blueprints).
var animals_page: Control
var _animals_box: ScrollContainer
var animals_new := 0
var blueprint_page: Control
## C-302 (D2): blueprints that can be placed now (the scene's count), on the Bag end's disc and the Blueprints tab's dot.
var blueprints_ready := 0
## C-302 (D3): feed item -> when it was last fed (ticks ms, this visit): a bar too full for every feed keeps the latest.
var _fed_at := {}
var _picked_name: Label
## SEN-C-641: the page shown has no items (its empty line, BagPages.EMPTY, on the name line).
var _page_empty := false
var _eat: UiCommandButton   # C-224: a selected dish's Eat key
## Items announced by the last gain (floats and flights): id -> count.
var last_gains := {}
var _redraw_left := 0.0
## SEN-C-829: where this device marks the time last on each farm (ParcelAway; tests point it elsewhere), the time to the
## next mark, and the open while-away card (null none; it stands on the Energy card's layer, `energy_modal` "away").
var away_path := Away.record_path
var away_card: UiRewardMoment
var _away_mark_left := 0.0
var _names := {}
var _gather := {}
var _outer_layout: Array = []
var _outer_root: Node3D
var _player := Vector3.ZERO
var _facing := Vector3.ZERO
var _placed := false
## Crop sway (C-141): on or off, its clock, the player's last position, the plants within reach last frame and
## when each plant last shook; `sway_triggers` counts the plants shaken since the last switch (QA).
var sway := true
var _sway_clock := 0.0
var _sway_from = null
var _sway_inside := {}
var _sway_last := {}
var sway_triggers := 0
## Layout indices drawn as gathered: index -> true.
var _spent := {}
## Layout index → [the batch drawing it, its instance] for the objects drawn as they grow (Scenery.build's `drawn`).
var _outer_drawn := {}
## C-236: the core layout's drawn instances (index -> [batch, instance]), kept up to date as obstacles are cleared.
var _core_drawn := {}
## C-236: the gathering in 3D (GatherStage), the hits landed so far (GatherFx.Damage, this visit only), the key held
## down (hits go on until the object is done), a press during a hit (one more after it), the stick this frame, a hit
## playing, and outer objects whose last hit is still playing (layout index -> true: drawn by GatherStage, not the batch).
var gather_stage: Node3D
var damage: RefCounted
var _key_held := false
var _queued := false
var _steering_now := false
var swinging := false
var _presenting := {}
var _redraw_gathered := false
## C-236: when the last hit landed (ticks ms); the next one lands no sooner than `common.min_hit_interval_ms` after it.
var _last_contact_ms := -1_000_000
## Every hit's contact time this visit (ticks ms; QA reads it).
var contacts := []
## C-236: what the bar and the Energy chip keep showing until the gathered drop appears ({} / -1: the save's).
var _held_bag = null
var _held_energy := -1

## The first visit's next step (C-35, ParcelGuide) as the main farm's TipCard, under the top bar.
var _tip: UiTipCard
var _tip_box: CenterContainer
## Where the guide's card starts, in canvas units (the safe top included); the scene sets it under its own top bar
## (two rows since C-108). Negative: TIP_TOP under the status bar.
var tip_top := -1.0
## SEN-C-542 (V-2255): the scene holds another card where the guide's sits (a voice team's invite card): the guide
## steps aside until it goes, as for the bag or the phone.
var tip_yield := false
## Where the scene's top bar ends, in canvas units (the safe top included): the drop-down's rows start 10 under it.
## Negative: the one-row bar under the status bar.
var bar_bottom := -1.0
## SEN-C-665: where the scene's first top row (back, avatar, Energy, coins) ends, in canvas units (the safe top
## included): the bag's panel stays under it (UiModalPanel.clear_top). Negative: no row to keep clear.
var hud_bottom := -1.0
## The step on the card, and the step the player closed with a tap (it comes back only at another step).
var tip_step := ""
var _tip_closed := ""
## C-287 (G03, G09): what the guide's step is about and its arrow (GuidePointer) while the player still has to walk up
## to it: {cell} the ripe crop to harvest (a crops key), {object} the tree or rock to gather (index into `gatherables`);
## {} none. Kept while the step lasts and it still fits.
var guide_target := {}
var pointer: Control
## How far the arrow floats over a ripe crop's cell, and over the ground under a tree or rock (its height, at most
## POINT_OBJECT_MAX_M, plus POINT_OVER_M).
const POINT_CROP_M := 0.9
const POINT_OBJECT_MAX_M := 2.4
const POINT_OVER_M := 0.3
## C-287 (G03): the outer kinds the guide marks to teach gathering (Gather's source kinds; not the flowers).
const TEACH_GATHER := ["tree", "rock"]

## C-107: the top bar's task button (the scene puts it in its bar), the phone button, the task drop-down and the open
## phone (null when closed; one closing plays out on its own).
var task_button: UiTaskButton
var phone_button: UiGlassButton
var drop_down: UiTaskDropDown
var phone: Control
## The task last seen and the rows last counted done (PHONE_SEEN_PATH: {block_id: {seen, reached}}), and how many
## rows the drop-down last showed done.
var seen_task := ""
var tasks_reached := 0
var phone_seen_path := PHONE_SEEN_PATH
var _drop_done := -1
var _seen_read := false

## The scene: approach(cells) -> "ok" | "unreachable" | "cancelled", labour(verb, cells, seconds).
var _body: Node
## Hides the parcel until the save is applied: before it, cleared obstacles would still show.
var _cover: ColorRect
var _cover_label: Label

## C-148: P0's Energy chip (the scene puts it in its top bar) and the open Energy card or panel ("" none).
var energy_chip: UiEnergyChip
var energy_modal := ""
var _energy_layer: Control
## Energy the key's action costs (0 none) and whether the player is short of it.
var key_cost := 0
var key_short := false

## `core` is the scene's built core obstacle layer: {plan, root, proxies, recipe}. `body` is the
## scene (C-73), `outer` the drawn outer layer, {layout, root, recipe, drawn?} (its walk profiles are
## already bound; `drawn`: Scenery.build's batch and instance per layout item).
## `ui`: false leaves the controls to build_ui (C-289: the scene builds them a frame later).
func setup(data: Dictionary, walk: RefCounted, core: Dictionary, farm_store: RefCounted, canvas: CanvasLayer,
		body: Node = null, outer := {}, ui := true) -> void:
	_data = data
	_body = body
	_walk = walk
	_core_plan = core.plan
	_recipe = core.get("recipe")
	_core_root = core.root
	_proxies = core.proxies
	store = farm_store
	rules = ParcelFarm.rules()
	for index in _core_plan.layout.size():
		var item: Dictionary = _core_plan.layout[index]
		_anchors[item.cell] = index
		for cell: Vector2i in item.get("cells", [item.cell]): _obstacles[cell] = item.cell
	var core_drawn: Array = core.get("drawn", [])
	for i in mini(core_drawn.size(), _core_plan.layout.size()): _core_drawn[i] = core_drawn[i]
	_path = Space.protected_path(data)
	_gather = Gather.rules()
	if outer.get("root") is Node3D and outer.get("layout") is Array:
		_outer_layout = outer.layout
		_outer_root = outer.root
		var drawn: Array = outer.get("drawn", [])
		for i in mini(drawn.size(), _outer_layout.size()): _outer_drawn[i] = drawn[i]
		var recipe = outer.get("recipe")
		var version := str(recipe.get("outer_groves", {}).get("version", "")) if recipe is Dictionary else ""
		gatherables = Gather.objects(_outer_layout, walk, data.block_id, _gather, version)
	_names = _item_names()
	_bag_cats = BagPages.categories(rules, _gather)
	# C-338: the toasts' motion shader compiled here, on a cold entry, not with the controls (a frame later for the host).
	ToastLayer.prepare()
	_wild_root = Node3D.new()
	_wild_root.name = "Regrowth"
	add_child(_wild_root)
	_crop_art = CropArt.new(walk.point, data.cell_m)
	_crop_art.name = "ParcelCrops"
	_crops_drawn = []
	add_child(_crop_art)
	sway = bool(ProjectSettings.get_setting(SWAY_SETTING, true))
	_crop_art.set_sway(sway)
	livestock = Livestock.new()
	livestock.setup(walk)
	add_child(livestock)
	damage = GatherFx.damage()
	gather_stage = GatherStage.new()
	gather_stage.name = "GatherStage"
	if body != null and body.has_method("shake_camera"):
		gather_stage.shake_camera = func(m: float, ms: float): if not UiMotion.reduced: body.shake_camera(m, ms)
	add_child(gather_stage)
	wet_soil_preview = bool(ProjectSettings.get_setting(WET_SOIL_SETTING, false))
	_build_marker()
	if ui: _build_ui(canvas)

## The farm's controls over `canvas`, when setup left them out.
func build_ui(canvas: CanvasLayer) -> void:
	_build_ui(canvas)

## C-289: asks for the owner's farm while the scene still builds its last frames (the scene calls it after setup);
## enter() opens the farm with this reply instead of asking again.
func prefetch_enter() -> void:
	if rules.is_empty() or store == null or _early_waiting or _early is Dictionary: return
	_early_waiting = true
	var result: Dictionary = await _store_enter()
	_early_waiting = false
	_early = result
	_early_replied.emit()

func _store_enter() -> Dictionary:
	# C-304: development only (debug builds; a release export ignores it): the save comes this much later (ms),
	# standing in for a slow network.
	var delay_ms := int(ProjectSettings.get_setting(SAVE_DELAY_SETTING, 0)) if OS.is_debug_build() else 0
	if delay_ms > 0:
		await get_tree().create_timer(delay_ms / 1000.0).timeout
		if not is_inside_tree(): return {"ok": false, "code": "NETWORK"}
	# C-307: the yard map goes with the entry: the server keeps it and settles the yard's refresh by it (C-37: it has no
	# parcel geometry of its own).
	if "yard" in store: store.yard = Regrow.map_of(_data, _path, _core_plan.layout)
	if "core" in store: store.core = Space.core_cells(_data)   # SEN-C-776: the land's cap
	return await store.enter()

## Opens the owner's farm: the first entry grants the welcome gift once (Q-39).
func enter() -> void:
	if rules.is_empty():
		unavailable = true
		_cover_label.text = OPEN_FAILED
		_toast.show_toast(OPEN_FAILED, ToastLayer.Severity.ERROR)
		return
	busy = true
	_cover_label.text = "" if visiting else LOADING
	if _early_waiting: await _early_replied
	var result: Dictionary
	if _early is Dictionary:
		result = _early
		_early = null
	else:
		result = await _store_enter()
	# Entering twice is safe (the gift is granted once); a lost request is retried once before Retry shows.
	if result.get("code") == "NETWORK" and is_inside_tree(): result = await store.enter()
	busy = false
	if not is_inside_tree(): return
	_adopt(result)
	unavailable = farm.is_empty()
	_cover.visible = unavailable
	if unavailable: _cover_label.text = OPEN_FAILED
	_refresh_tip()
	if not result.get("ok", false):
		_toast.show_toast(OPEN_FAILED, ToastLayer.Severity.ERROR)
	elif not (result.get("gift", {}) as Dictionary).is_empty():
		# C-151: everything this entry gave: the first-entry gift and the one-off grants (the well blueprint, the pail).
		announce_gains(result.gift, _player_screen())
	elif result.get("granted", false):
		announce_gains(rules.welcome_gift, _player_screen())
	if result.get("ok", false): welcome_back()

## Core cells of the protected path (Space.protected_path), shared with house placement (C-33).
func protected_path() -> Dictionary:
	return _path

## Cells still holding a core obstacle; cleared ones are gone from the walk and the art. C-307: and the cells holding
## something the yard's refresh brought (a building may not go on them either).
func obstacle_cells() -> Dictionary:
	var cells := {}
	for cell: Vector2i in _obstacles: cells[cell] = true
	for key: String in farm.get("wild", {}):
		var at = ParcelFarm.parse_key(key)
		if at != null: cells[at] = true
	return cells

## C-307: the cells holding a refreshed thing that blocks the way (a stone, a twig, a small or big tree).
func wild_solid_cells() -> Dictionary:
	var cells := {}
	for at: Vector2i in _wild_items:
		if _wild_items[at].solid: cells[at] = true
	return cells

func server_now() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0) + _clock_offset_ms

## The save is applied; until then the parcel stays covered and the player does not move.
func loaded() -> bool:
	return not farm.is_empty()

## Called by the scene every frame with the player's cell in front; `steering`: the stick is in
## use. For gathering, also the player's position and facing direction.
func update(delta: float, facing_cell: Vector2i, steering: bool, player = null, facing := Vector3.ZERO) -> void:
	if visiting:
		_update_visit(delta, player)
		return
	_steering_now = steering
	_away_mark_left -= delta
	if _away_mark_left <= 0.0:
		_away_mark_left = Away.MARK_S
		mark_away()
	if steering:
		picked = null
		picked_object = -1
	# C-236: hits not followed up within the memory run out; the scar on the object standing in closes.
	if damage != null and not swinging:
		var gone: Array = damage.expire(Time.get_ticks_msec())
		if gather_stage != null and gather_stage.key() in gone: gather_stage.release()
	var chosen = doing.get("cell") if not doing.is_empty() else picked
	target = job if job != null else (chosen if chosen != null else facing_cell)
	_placed = player is Vector3
	if _placed:
		_player = player
		_facing = facing
	if sway: _update_sway(delta)
	# C-154: animals move; a laid drop in reach is picked up by itself (not while another command is out or a mode holds).
	if livestock != null and not farm.is_empty():
		var reached: Array = livestock.update(delta, _player, server_now(), busy or swinging or held or not _placed or not _picking.is_empty())
		if not reached.is_empty(): pick_up(reached)
	_redraw_left -= delta
	if _redraw_left <= 0.0:
		_redraw_left = REDRAW_S
		_settle_regrow()
		if _wild_deferred: _draw_wild()
		_draw_crops()
		_draw_gathered()
		_refresh_tip()
		_refresh_tasks()
	_refresh_key()
	_refresh_energy()
	_place_pointer()

## C-391: visiting, the farm only lives on: crops sway as the player brushes past, animals walk (no drop is picked up),
## and the yard, the crops and what was gathered are redrawn as time passes.
func _update_visit(delta: float, player) -> void:
	_placed = player is Vector3
	if _placed: _player = player
	if sway: _update_sway(delta)
	if livestock != null and not farm.is_empty(): livestock.update(delta, _player, server_now(), true)
	_redraw_left -= delta
	if _redraw_left <= 0.0:
		_redraw_left = REDRAW_S
		_settle_regrow()
		if _wild_deferred: _draw_wild()
		_draw_crops()
		_draw_gathered()

## A tap picks an outer object under the ray (`from`, `dir`), else that ground cell, until the
## player moves again. A tap landing on a core cell keeps that cell even when a tall outer
## object's bounds stand in front of it on the slanted view (V-127).
func pick(cell: Vector2i, from := Vector3.ZERO, dir := Vector3.ZERO) -> void:
	if visiting: return
	picked_object = _tapped_object(cell, from, dir)
	if picked_object >= 0: picked = null
	elif _data.by_cell.has(cell): picked = cell

## The outer object a tap on `cell` along the ray (`from`, `dir`) picks, or -1 (pick's rule).
func _tapped_object(cell: Vector2i, from: Vector3, dir: Vector3) -> int:
	var on_core: bool = _data.by_cell.has(cell) and _data.by_cell[cell].zone == "core"
	return _object_on_ray(from, dir) if not on_core and not dir.is_zero_approx() else -1

## C-619 (LOCK-02 复议, owner SEN-C-610 / C-610#4): a tap on the farm. The first tap on a thing selects it (`pick`); a
## tap on the thing already selected (no matter how much later) does it (`go`). While something is being done, a tap on
## another thing only moves the selection; a second tap on that one stops what is being done and does it instead.
func tap(cell: Vector2i, from := Vector3.ZERO, dir := Vector3.ZERO) -> void:
	if visiting: return
	var object := _tapped_object(cell, from, dir)
	var again: bool = object == picked_object if object >= 0 \
		else picked_object < 0 and picked != null and _data.by_cell.has(cell) and same_thing(cell, picked)
	if again: go()
	else: pick(cell, from, dir)

## C-619: two tapped cells are one thing to do: the same cell, one yard obstacle (a tree covers a block) or one building
## (a coop's floor and its feeder, a well).
func same_thing(a: Vector2i, b: Vector2i) -> bool:
	if a == b: return true
	if _obstacles.has(a) and _obstacles.get(a) == _obstacles.get(b): return true
	var building := _building_at(a)
	return building >= 0 and building == _building_at(b)

func _building_at(cell: Vector2i) -> int:
	for b: Dictionary in ParcelFarm.buildings_of(farm):
		if cell in ParcelFarm.building_footprint(b): return int(b.id)
	return -1

## C-619 (LOCK-02 复议: owner SEN-C-610, C-610#4; the confirmed plan C-610#5): does the selected thing whole. Whatever is
## being done stops first: a walk at once, the hits before the next one lands (nothing is spent before the last); a
## command already out finishes as it would, priced once. What cannot be done now (growing back, not ripe, the pail empty)
## is not walked to and the walk under way stops, as at the pond's gathering points: a toast says why in the key's words
## (`Regrowing · 3h 12m`). Where there is nothing to do (`NOTHING_THERE`) a second tap does nothing. Otherwise the player walks up and does it: a tree chopped down and a rock broken hit after
## hit, a cell's one step, a feeder's animals fed until none is waiting; then stops. Short of Energy the player walks up
## and does nothing, the key saying why (no Energy card). The stick stops it all.
func go() -> void:
	if visiting or held or unavailable or farm.is_empty() or (picked == null and picked_object < 0): return
	var thing := {"cell": picked, "object": picked_object}
	if _running and _is_doing(thing): return
	var at: Vector2i = picked if picked != null else target
	var action := resolve(at, picked, picked_object)
	if action.is_empty() or str(action.refusal) in NOTHING_THERE: return
	_doing_run += 1
	var run := _doing_run
	await _interrupt()
	if run != _doing_run or not is_inside_tree(): return
	var refusal := str(action.refusal)
	if not refusal.is_empty() and refusal != TOO_FAR:
		_toast.show_toast(refusal_line(action), ToastLayer.Severity.REFUSED)
		return
	_running = true
	doing = thing
	await _do(run)
	doing = {}
	_auto = false
	_running = false

## Whether `thing` ({cell, object}) is what is being done.
func _is_doing(thing: Dictionary) -> bool:
	if doing.is_empty(): return false
	if int(thing.object) >= 0 or int(doing.get("object", -1)) >= 0: return int(thing.object) == int(doing.get("object", -1))
	return thing.cell != null and doing.get("cell") != null and same_thing(thing.cell, doing.cell)

## C-619: asks what is being done (a second tap's or a press of the key) to stop, and waits until it has.
func _interrupt() -> void:
	if not (_running or busy or swinging): return
	_cut = true
	if _body != null and _body.has_method("stop_walk"): _body.stop_walk()
	while is_inside_tree() and (_running or busy or swinging): await get_tree().process_frame
	_cut = false

## C-619: the doing's steps: walk up once, then do it (the gathering's hits go on as with the key held); a feeder again
## until it refuses. Stops on the stick, a later second tap, a mode taking the screen, or what the key then refuses.
func _do(run: int) -> void:
	var walked := _body == null
	while is_inside_tree() and run == _doing_run and not _cut and not held and not _steering_now and not farm.is_empty():
		if doing.get("cell") != null: target = doing.cell
		_refresh_key()
		var action := current
		if action.is_empty(): return
		if not walked:
			walked = true
			if not await _walk_up(action): return
			continue
		# Walked up and it cannot be done (short of Energy): the key says why.
		if not str(action.refusal).is_empty() or key_short: return
		_auto = true
		var result: Dictionary
		if action.verb == "gather": result = await gather(action)
		elif action.verb == "feed": result = await feed(action)
		else: result = await work(target, action)
		_auto = false
		if action.verb != "feed" or not result.get("ok", false): return

## C-619: walks up to where `action` is done from: beside the cell or the obstacle's block, the feeder's side, a spot
## within reach of an outer object (`gather_stands`). False when the stick, a later second tap or no way there stopped it.
func _walk_up(action: Dictionary) -> bool:
	var cells: Array[Vector2i] = []
	var stands := {}
	var only_stands := false
	if action.has("object"):
		if gap(int(action.object)) <= GATHER_REACH_M: return true
		cells.append(_walk.cell_at(gatherables[action.object].origin))
		stands = gather_stands(int(action.object))
		only_stands = true
	elif action.has("feeder"):
		cells.append(_walk.cell_at(action.feeder))
		var stand = action.get("stand")
		if stand is Vector3: stands = {_walk.cell_at(stand): 0.0}
	else: cells = work_cells(target, action)
	busy = true
	var reached: String = await _body.approach(cells, stands, only_stands)
	busy = false
	if not is_inside_tree(): return false
	if reached == "unreachable": _toast.show_toast(UNREACHABLE, ToastLayer.Severity.REFUSED)
	return reached == "ok"

## C-619: the cells whose middle is within reach of outer object `index` (STAND_REACH of GATHER_REACH_M from its bounds on
## the ground): where a second tap walks the player to gather it. {cell: 0.0}, the approach's goals.
func gather_stands(index: int) -> Dictionary:
	var box: AABB = gatherables[index].box
	var reach := GATHER_REACH_M * STAND_REACH
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for corner: Vector3 in [box.position - Vector3(reach, 0, reach), box.end + Vector3(reach, 0, reach),
			Vector3(box.position.x - reach, 0, box.end.z + reach), Vector3(box.end.x + reach, 0, box.position.z - reach)]:
		var cell: Vector2i = _walk.cell_at(corner)
		lo = Vector2i(mini(lo.x, cell.x), mini(lo.y, cell.y))
		hi = Vector2i(maxi(hi.x, cell.x), maxi(hi.y, cell.y))
	var stands := {}
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			if _gap_at(box, _walk.point(Vector2i(x, y))) <= reach: stands[Vector2i(x, y)] = 0.0
	return stands

## What a second tap on a thing that cannot be done says (its toast), in the key's own words: `Regrowing · 3h 12m`,
## `Growing · Ready in 4h`, else the sentence a press of the key there shows.
func refusal_line(action: Dictionary) -> String:
	if action.refusal == REGROWING: return "%s · %s" % ["Regrowing", P0Logic.key_ready(float(action.ready_in_ms))]
	if action.refusal == Space.NOT_RIPE: return "%s · %s" % ["Growing", P0Logic.key_ready(float(action.ripe_in_ms))]
	if action.refusal == Space.FARMING_LOW: return ProcessingCopy.SKILL_NEEDED % [Skills.NAMES.farming, int(action.need)]
	return str(action.get("refusal_text", REFUSALS.get(action.refusal, "That didn't work.")))

## The gatherable whose bounds the ray meets first, or -1.
func _object_on_ray(from: Vector3, dir: Vector3) -> int:
	var best := -1
	var nearest := INF
	for i in gatherables.size():
		var hit = (gatherables[i].box as AABB).intersects_ray(from, dir)
		if hit is Vector3 and from.distance_to(hit) < nearest:
			nearest = from.distance_to(hit)
			best = i
	return best

## Ground-plane distance from the player to an object's bounds.
func gap(index: int) -> float:
	return _gap_at(gatherables[index].box, _player)

static func _gap_at(box: AABB, at: Vector3) -> float:
	var dx := maxf(maxf(box.position.x - at.x, at.x - box.end.x), 0.0)
	var dz := maxf(maxf(box.position.z - at.z, at.z - box.end.z), 0.0)
	return Vector2(dx, dz).length()

## The tapped object, else the one in reach the player faces most; ready ones before regrowing ones.
func gather_target() -> int:
	return _gather_target(picked_object)

## gather_target with `chosen` the tapped object (-1 none).
func _gather_target(chosen: int) -> int:
	if chosen >= 0: return chosen
	if not _placed: return -1
	var best := -1
	var best_score := INF
	var now := server_now()
	for i in gatherables.size():
		var distance := gap(i)
		if distance > GATHER_REACH_M: continue
		var to: Vector3 = gatherables[i].origin - _player
		to.y = 0.0
		var score := distance - (0.35 * _facing.dot(to.normalized()) if to.length() > 0.001 else 0.35)
		if Gather.ready_at(_gather, farm, gatherables[i].id, now) > 0: score += 100.0
		if score < best_score:
			best_score = score
			best = i
	return best

## The key for gathering object `index`: {verb, kind, refusal, command, object, ready_in_ms?}; `kind` (C-236) is how it
## is gathered (tree: Chop, rock: Break, flower: Pick).
func _gather_action(index: int) -> Dictionary:
	var object: Dictionary = gatherables[index]
	var kind := str(GatherFx.OUTER.get(object.kind, object.kind))
	var now := server_now()
	var ready := Gather.ready_at(_gather, farm, object.id, now)
	if ready > 0:
		return {"verb": "gather", "kind": kind, "refusal": REGROWING, "command": {}, "object": index, "ready_in_ms": ready - now}
	if gap(index) > GATHER_REACH_M:
		return {"verb": "gather", "kind": kind, "refusal": TOO_FAR, "command": {}, "object": index}
	return {"verb": "gather", "kind": kind, "refusal": "", "command": {"type": "gather", "object": object.id, "at": stand_at()}, "object": index}

## C-37: where the player stands, as the server reads it with a gather: the parcel grid cell coordinates [x, y] (cell
## (x, y) runs from x to x + 1), to the centimetre. The server holds the parcel geometry now and refuses a gather from
## off the parcel or farther from the object's cell than economy.gather.reach_m.
func stand_at() -> Array:
	var at: Vector2 = _walk.grid_at(_player)
	return [maxf(snappedf(at.x, 0.01), 0.0), maxf(snappedf(at.y, 0.01), 0.0)]

## C-236 (SEN-Q-345 Q4): how the yard obstacle on `cell` is cleared (tree, bush, rock, weed), "" when it is none.
func core_kind(cell: Vector2i) -> String:
	return str(GatherFx.core(core_role(cell)).get("kind", ""))

## C-307: the clearing role (economy.clear_drops: weed, bush, tree, stone) of a refreshed thing's kind, "" when unknown.
func wild_role(kind: String) -> String:
	return str(rules.get("regrow", {}).get("kinds", {}).get(kind, {}).get("clear", ""))

## The core layout role of the yard obstacle on `cell` (weed, stone, bush, tree), "" when it is none. C-290: the clear
## command names it, so the server prices it and gives its drop (`economy.clear_drops`).
func core_role(cell: Vector2i) -> String:
	var anchor = _obstacles.get(cell)
	if anchor == null or not _anchors.has(anchor): return ""
	return str(_core_plan.layout[_anchors[anchor]].get("role", ""))

## The key's verb word: Chop / Break / Pick / Pull for gathering and clearing (C-236, SEN-Q-345 Q1), else VERBS.
func verb_label(action: Dictionary) -> String:
	var kind := str(action.get("kind", ""))
	if not kind.is_empty() and action.get("verb") in ["gather", "clear"]: return GatherFx.verb(kind)
	return str(VERBS.get(action.get("verb", ""), ""))

func _refresh_key() -> void:
	if held:
		_marker.visible = false
		_keys.set_shown(false)
		_keys.visible = false
		_bar.visible = false
		_show_second({})
		return
	# C-236 (V-774): while an object is being gathered the key keeps showing it, until its fall, breaking or pull has
	# played out (a yard tree's cell offers Till only once the tree is gone; a felled outer tree reads Regrowing after).
	# C-246 (C-236#71): its verb, its tool on the badge and its state stay together for that whole time (the reply's
	# redrawn bag does not swap the badge to the hoe meanwhile); they all change in one frame once the object is gone.
	if swinging and not current.is_empty() and not farm.is_empty():
		if not _mark_selection():
			_marker.visible = true
			_place_marker(_marker_spot(current, target), false)
		_key.verb = verb_label(current)
		var held_badge := _key_badge()
		if _keys.tool_icon != held_badge: _keys.tool_icon = held_badge
		_key.state = UiSceneAction.State.DEFAULT
		_show_second({})
		return
	# C-619: while a second tap's doing runs, the key shows it, not the selection that may have moved on.
	if doing.is_empty(): current = resolve(target, picked, picked_object)
	else: current = resolve(target, doing.get("cell"), int(doing.get("object", -1)))
	var marked := _mark_selection()
	if not marked: _marker.visible = not current.is_empty()
	_keys.set_shown(not current.is_empty() or farm.is_empty())   # MS-23
	# C-302: the cell's second action (Flatten on tilled soil) while the main key works that cell, not an object or feeder.
	_show_second(Space.second_action(rules, _data, _obstacles, farm, target) if not farm.is_empty() and not unavailable \
		and str(current.get("verb", "")) in ["sow", "water", "harvest"] and not current.has("object") and not current.has("feeder") else {})
	_bar.in_use = key_item()
	key_cost = 0
	key_short = false
	if unavailable and not busy:
		_key.verb = "Retry"
		_key.cost = ""
		_key.state = UiSceneAction.State.DEFAULT
		return
	if farm.is_empty() or busy:
		_key.state = UiSceneAction.State.PENDING
		# C-619: the frame stays on what a second tap is walking up to (not red for being out of reach).
		if not marked and not doing.is_empty() and not current.is_empty():
			_place_marker(_marker_spot(current, target), not str(current.refusal) in ["", TOO_FAR])
		return
	if current.is_empty(): return
	var refused := not str(current.refusal).is_empty()
	if not marked: _place_marker(_marker_spot(current, target), refused)
	# C-148: the price of what the key does (P0's key: `Sow` over `3 Energy`; free actions carry no price, LOCK-02).
	if not refused: key_cost = ParcelFarm.energy_cost(rules, current.command, farm.get("bag", {}))
	key_short = key_cost > 0 and energy_value() < key_cost
	if current.refusal == Space.NOT_RIPE:
		_key.verb = "Growing"
		_key.cost = P0Logic.key_ready(float(current.ripe_in_ms))
	elif current.verb == "gather":
		_key.verb = "Regrowing" if current.refusal == REGROWING else verb_label(current)
		_key.cost = P0Logic.key_ready(float(current.ready_in_ms)) if current.refusal == REGROWING \
			else "Move closer" if current.refusal == TOO_FAR else _price()
	elif current.verb == "feed":
		_key.verb = VERBS.feed
		_key.cost = str(current.key_text) if refused else _price()
	else:
		_key.verb = verb_label(current)
		# SEN-C-780: a gold seed below the golden pumpkin's level says the level (`Farming Lv11 needed`).
		_key.cost = ProcessingCopy.SKILL_NEEDED % [Skills.NAMES.farming, int(current.need)] if current.refusal == Space.FARMING_LOW else REFUSALS.get(current.refusal, _price())
	var badge := _key_badge()
	if _keys.tool_icon != badge: _keys.tool_icon = badge
	_key.state = UiSceneAction.State.UNAVAILABLE if refused else UiSceneAction.State.INSUFFICIENT if key_short \
		else UiSceneAction.State.DEFAULT

## What the key does on cell `at` with `cell` tapped (null none) and `chosen` the tapped outer object (-1 none); {} nothing.
func resolve(at: Vector2i, cell, chosen: int) -> Dictionary:
	if farm.is_empty(): return {}
	var action := Space.action(rules, _data, _path, _obstacles, farm, at, server_now(), sow_seed)
	# C-154: a coop's floor is never farmed (no key there); at its feeder the key feeds.
	# C-171: a tapped cell with a step to do (Fill at a well, Till) wins over the feeder, as a tapped object does.
	if livestock != null:
		var on_coop := livestock.covers(at)
		if on_coop: action = {}
		var feeder := livestock.feeder_near(_player, FEED_REACH_M) if _placed else {}
		# C-175: a tapped coop floor cell offers the feeder nearest to it, walked up to on the press.
		if feeder.is_empty() and on_coop and cell != null and _placed:
			feeder = livestock.feeder_near(_walk.point(at), FEED_TAP_M)
			if not feeder.is_empty(): feeder.approach = true
		if not feeder.is_empty() and (cell == null or action.is_empty() or not str(action.refusal).is_empty()):
			action = _feed_action(feeder)
	# A tapped object wins; a nearby one only when no cell was tapped and the cell in front has no step to do.
	var object := _gather_target(chosen)
	if object >= 0 and (chosen >= 0 or (cell == null and (action.is_empty() or not str(action.refusal).is_empty()))):
		action = _gather_action(object)
	if action.get("verb") == "clear":
		var kind := core_kind(at)
		# C-307: a refreshed thing is chopped, broken or pulled as the yard obstacle of its clearing role.
		if action.command.get("type") == "clear_wild": kind = str(GatherFx.core(wild_role(str(action.command.kind))).get("kind", ""))
		if not kind.is_empty(): action.kind = kind
		# C-290: the role rides on the command (its Energy on the key, its drop from the server) when the rules give one.
		var role := core_role(at)
		if not ParcelFarm.clear_drop(rules, role).is_empty(): action.command.role = role
	return action

## Where the target frame stands for `action` on cell `at`: the cell, an outer object's cell, a feeder.
func _marker_spot(action: Dictionary, at: Vector2i) -> Vector3:
	var spot: Vector3 = _walk.point(at)
	if action.has("object"): spot = _walk.point(_walk.cell_at(gatherables[action.object].origin))
	if action.has("feeder"): spot = action.feeder
	return spot + Vector3(0, marker_lift(_walk.cell_at(spot)) if not action.has("feeder") else MARKER_LIFT, 0)

## C-619 (C-610#4): while something is being done, a tap on another thing moves the target frame there (red when it
## cannot be done); the key goes on showing what is being done. True when it placed the frame.
func _mark_selection() -> bool:
	if doing.is_empty() or farm.is_empty() or (picked == null and picked_object < 0): return false
	if _is_doing({"cell": picked, "object": picked_object}): return false
	var at: Vector2i = picked if picked != null else target
	var chosen := resolve(at, picked, picked_object)
	_marker.visible = not chosen.is_empty()
	if _marker.visible: _place_marker(_marker_spot(chosen, at), not str(chosen.refusal).is_empty())
	return true

## C-302: shows the second action `action` ({} hides it) on its capsule: the hoe and `Flatten` (C-292's verb).
func _show_second(action: Dictionary) -> void:
	second = action
	if _second == null: return
	var shown := not action.is_empty() and str(action.get("refusal", "")).is_empty()
	if shown:
		_second.verb = str(VERBS.get(action.verb, ""))
		# SEN-C-775: Fertilize shows the fertilizer, Flatten the hoe.
		_second.glyph = P0Logic.icon("fertilizer") if action.verb == "fertilize" else item_icon(_hoe_id())
	if _second.visible != shown:
		_second.visible = shown
		if shown: _place_bar()

## C-302: the second action's capsule pressed: Flatten (a sown cell asks first, C-292), as the main key works.
func _on_second() -> void:
	if held or busy or swinging or second.is_empty() or not str(second.get("refusal", "")).is_empty(): return
	var action := second
	if not str(action.get("crop", "")).is_empty(): ask_flatten(target, action)
	else: await work(target, action)

## The key's second line for a priced action: `3 Energy`, short of it `Need 3 Energy` (LOCK-10); free: none.
func _price() -> String:
	if key_cost <= 0: return ""
	return ("Need %d Energy" if key_short else "%d Energy") % key_cost

func _on_key() -> void:
	if held: return
	_key_held = true
	# C-236: a press during a hit asks for one more after it (the key held down keeps going on its own).
	if swinging:
		_queued = true
		return
	if unavailable and not busy:
		await enter()
		return
	if busy or current.is_empty(): return
	if key_short:
		# Short of Energy: the press opens the Energy card and sends nothing (LOCK-09 / LOCK-10). C-236: before the first hit,
		# for the object's whole price.
		open_energy_card(key_cost, verb_label(current))
		return
	if not str(current.refusal).is_empty():
		# The whole sentence where the key shows a shorter one (the feeder's `Need 2 more Carrot`, C-192).
		var refusal := "Not ripe yet" if current.refusal == Space.NOT_RIPE else "Not ready yet" if current.refusal == REGROWING \
			else str(current.get("refusal_text", _key.cost))
		_toast.show_toast(refusal, ToastLayer.Severity.REFUSED)
		return
	if current.verb == "gather": await gather(current)
	elif current.verb == "feed": await feed(current)
	else: await work(target, current)

## One gather press (C-60): the object is already in reach, so the player only faces it (no walk). C-236: each press is
## one hit (`strike_down`), the last one sends the `gather`; it replaces MS-08's two rocks and the grey (SEN-Q-345 Q6).
func gather(action: Dictionary) -> Dictionary:
	var object: Dictionary = gatherables[action.object]
	var index := int(object.index)
	var item: Dictionary = _outer_layout[index] if index < _outer_layout.size() else {}
	return await strike_down({"key": object.id, "model": object.asset, "kind": str(action.get("kind", "tree")),
		"hits": int(object.get("hits", 1)), "rest": item.get("transform", Transform3D(Basis(), object.origin)),
		"drawn": _outer_instance(index), "cells": [_walk.cell_at(object.origin)], "outer": index, "item": object.item},
		action.command)

## C-236: the hits on one object (`t`: key, model, kind, hits, rest, drawn, cells, outer (layout index, -1 in the yard),
## item) until it is done, the stick moves, or the key is let go. A hit plays its clip; the stick before its contact
## takes it back (nothing counted), after it only skips the follow-through. Hits are remembered for 30 s (`damage`); the
## one that finishes the object sends `command` and plays the fall, the breaking or the pull while the reply comes.
## Without the 3D scene (headless stores) one press settles at once, as before.
func strike_down(t: Dictionary, command: Dictionary) -> Dictionary:
	if gather_stage == null or _body == null or not _body.has_method("gesture"): return await send(command)
	if gather_stage.key() != t.key:
		if not gather_stage.key().is_empty(): damage.forget(gather_stage.key())
		var drawn: Array = t.get("drawn", [])
		gather_stage.focus(t.key, t.model, t.kind, t.rest, drawn, _player, _instance_tint(drawn), _instance_mesh(drawn, t.kind),
			_bloom(str(t.model), (t.rest as Transform3D).origin))
	swinging = true
	var result := {"ok": false, "code": "CANCELLED"}
	var hits := maxi(1, int(t.hits))
	# C-246 (V-786): a herb or weed is pulled from right beside it, facing it (not from up to a metre off).
	var toward = null
	if t.kind in PULLED and _body.has_method("step_to_plant"):
		toward = await _body.step_to_plant((t.rest as Transform3D).origin)
		if not is_inside_tree() or (toward as Vector3).is_zero_approx():
			swinging = false
			return result
	while is_inside_tree():
		_queued = false
		var done: int = damage.done(t.key, Time.get_ticks_msec())
		var last := done + 1 >= hits
		# SEN-Q-342 §5 / C-236#14: two hits land at least 0.9 s apart; a quicker press or the held key waits a beat first.
		var gap_ms := int(GatherFx.common().get("min_hit_interval_ms", 900))
		var wait := (_last_contact_ms + gap_ms - Time.get_ticks_msec()) / 1000.0 - GatherFx.contact_s(t.kind)
		if wait > 0.0 and not await _hold(wait): break
		# C-246 (V-770 ①): the herb is gripped with the gesture itself, after the wait: the stick during the wait leaves it
		# standing as it was, and it leaves the ground at the clip's contact, as it comes into the hand (SEN-C-234 §5).
		if last and t.kind in PULLED: gather_stage.begin_pull()
		var length: float = _body.gesture(t.kind, t.cells, toward)
		var contact := minf(GatherFx.contact_s(t.kind), length)
		if not await _hold(contact):
			# Wound up and let go: this hit never landed (a pulled herb drops back where it was).
			_body.cut_labour()
			if last and t.kind in PULLED: gather_stage.refuse()
			break
		_last_contact_ms = Time.get_ticks_msec()
		contacts.append(_last_contact_ms)
		done = damage.hit(t.key, Time.get_ticks_msec())
		if done >= hits:
			result = await _settle(t, command)
			break
		gather_stage.strike(done, hits)
		_hitstop()
		if not await _hold(length - contact): _body.cut_labour()
		if not is_inside_tree(): break
		result = {"ok": true, "code": "HIT", "done": done, "hits": hits}
		# C-619: a second tap's doing goes on as the held key does, until a stop is asked for.
		if not (_key_held or _queued or _auto) or _steering_now or _cut: break
		# The key held down: the next hit, as long as the object is still the key's and nothing else holds the screen.
		if held or current.is_empty() or str(current.get("refusal", "")) != "" or key_short: break
	swinging = false
	return result

## Waits `seconds` of the hit; false when the stick moved meanwhile (the caller cuts the hit short). C-619: as false
## when a second tap elsewhere asks for a stop.
func _hold(seconds: float) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		if not is_inside_tree(): return false
		if _steering_now or _cut: return false
	return true

## The approved 40 ms hit-stop on contact (not under reduced motion): the gatherer's clip holds for a beat.
func _hitstop() -> void:
	var ms := int(GatherFx.common().get("hitstop_ms", 40))
	if UiMotion.reduced or ms <= 0 or not _body.has_method("hitstop"): return
	_body.hitstop(ms)

## The finishing hit: the object goes (fall / pieces / pull) while `command` goes out; what it gave shows no sooner
## than the picture says and never before the reply (`common.reward_gate`): a log or a stone pops out where the tree
## fell or the rock broke, its `+2 Timber` and `−3 Energy` rise from it, it flies into the player and on into the bar;
## a herb's icon pops from the player's head (`max(700 ms, reply)`). Refused, the object comes back and nothing is given.
func _settle(t: Dictionary, command: Dictionary) -> Dictionary:
	var kind := str(t.kind)
	var outer := int(t.get("outer", -1))
	if kind in PULLED: _body.hold_plant(t.model, true, _instance_mesh(t.get("drawn", []), kind))
	var picture_s: float = gather_stage.finish(UiMotion.reduced)
	var shown_at := Time.get_ticks_msec() + int(picture_s * 1000.0)
	if outer >= 0: _presenting[outer] = true
	var energy_before := energy_value()
	_held_bag = farm.get("bag", {}).duplicate()
	_held_energy = energy_before
	# C-663 (vivo S10, a first run): the finishing hit's frame already has the clip, the burst and the haptic (the
	# phone's first vibration, 26 ms); with the local store's reply (15–18 ms) and the redraw it brings (about 45 ms,
	# half of it the yard layer built again for a cleared obstacle) in it too it stood 100–210 ms. The command goes out
	# a frame later; nothing of the reply shows before `shown_at` anyway.
	await get_tree().process_frame
	if not is_inside_tree(): return {"ok": false, "code": "CANCELLED"}
	var result := await send(command, 0.0, false)
	if not is_inside_tree(): return result
	if Time.get_ticks_msec() < shown_at:
		await get_tree().create_timer((shown_at - Time.get_ticks_msec()) / 1000.0).timeout
		if not is_inside_tree(): return result
	damage.forget(t.key)
	_held_bag = null
	_held_energy = -1
	_draw_bag()
	if not result.get("ok", false):
		gather_stage.refuse()
		if kind in PULLED: _body.hold_plant(t.model, false, null, true)
		await get_tree().create_timer(UiMotion.secs(float(GatherFx.common().get("refuse_rewind_ms", 300)))).timeout
		if outer >= 0: _presenting.erase(outer)
		if is_inside_tree(): gather_stage.release()
		return result
	var gains: Dictionary = result.get("gains", {})
	var spent := energy_before - energy_value()
	var pickup: Dictionary = GatherFx.config().get("pickup", {})
	if kind in PULLED:
		# A herb: the icon pops from over the player's head and flies on into the bar with the floats.
		var head := _player_screen()
		_gather_floats(gains, spent, head, true)
		gather_stage.picked_up()
		# C-246 (V-858 ②, D-558 figure 4): the herb stays in the hand, held up to the chest, while its icon pops over the
		# head; it is put away only once the icon has fully popped and the gatherer has risen (not in the pop's frame,
		# when the icon is still too small to see).
		var keep := maxf(_herb_pop_s(), _body.labour_left() if _body.has_method("labour_left") else 0.0)
		if keep > 0.0:
			await get_tree().create_timer(keep).timeout
			if not is_inside_tree(): return result
		_body.hold_plant(t.model, false)
	else:
		var drop: Node3D = gather_stage.reward(str(t.get("item", ""))) if not gains.is_empty() else null
		var from: Vector2 = _body.screen_point(drop.global_position, 0.3) if drop != null else _gain_screen(command)
		_gather_floats(gains, spent, from, false)
		if drop != null:
			var drop_rule: Dictionary = GatherFx.kind(kind).get("drop", {})
			await get_tree().create_timer(UiMotion.secs(float(drop_rule.get("pop_ms", 360)) + float(drop_rule.get("hold_ms", 200)))).timeout
			if not is_inside_tree(): return result
			gather_stage.pull_drop(func() -> Vector3: return _body.player_position() + Vector3(0, 0.9, 0))
			await get_tree().create_timer(UiMotion.secs(float(pickup.get("magnet_ms", 320)))).timeout
			if not is_inside_tree(): return result
		fly_gains(_player_screen())
	# The outer object stays the stage's until its last clip has played (the crown sinks and fades), then its stump or
	# scree joins the spent batch; a yard obstacle fades out whole (nothing is left where it was cleared).
	if outer >= 0:
		await get_tree().create_timer(_clip_left()).timeout
		if not is_inside_tree(): return result
		_presenting.erase(outer)
		_redraw_gathered = true
		_draw_gathered()
		gather_stage.release(true)
	else:
		await get_tree().create_timer(_clip_left()).timeout
		# C-246: the key goes on reading the obstacle until it has faded out, then turns to what the cell offers next.
		if not is_inside_tree(): return result
		gather_stage.vanish()
		await get_tree().create_timer(UiMotion.secs(GatherStage.VANISH_MS)).timeout
	return result

## The gathering's two lines (V-774, design figure 2): `+2 Timber` on top, `−3 Energy` under it, a line apart from the
## first frame. The stack grows upward, so the Energy goes first (line 0) and the items above it (line 1 on).
func _gather_floats(gains: Dictionary, spent: int, from: Vector2, fly: bool) -> void:
	_float_batch = {}
	from = float_clear_of_guide(from, float_lines(gains) + (1 if spent != 0 else 0))   # C-683
	announce_energy(-spent, from)
	announce_gains(gains, from, false, fly, 1 if spent != 0 else 0, false)   # the gather stage chimes its own pickup

## How long a herb's icon takes to pop to its full size over the head (MS-05's pop, 200 ms; none under reduced motion).
func _herb_pop_s() -> float:
	return 0.0 if UiMotion.reduced else UiRewardFly.pop_s()

## How long the object's last clip still plays (s).
func _clip_left() -> float:
	var target: Node = gather_stage.get_node_or_null("GatherTarget")
	var anim := target.get_node_or_null("AnimationPlayer") as AnimationPlayer if target != null else null
	if anim == null or not anim.is_playing(): return 0.0
	return maxf(0.0, anim.current_animation_length - anim.current_animation_position) / maxf(anim.speed_scale, 0.01)

## The batch colour of a drawn instance (the autumn trees' tint), white without one.
func _instance_tint(drawn: Array) -> Color:
	if drawn.size() < 2 or not is_instance_valid(drawn[0]): return Color.WHITE
	var mm: MultiMesh = (drawn[0] as MultiMeshInstance3D).multimesh
	return mm.get_instance_color(drawn[1]) if mm.use_colors and int(drawn[1]) < mm.instance_count else Color.WHITE

## A plant's recoloured batch mesh (C-235: the same on the ground and in the hand), null for trees and rocks.
func _instance_mesh(drawn: Array, kind: String) -> Mesh:
	if not kind in PULLED or drawn.size() < 2 or not is_instance_valid(drawn[0]): return null
	return (drawn[0] as MultiMeshInstance3D).multimesh.mesh

## V-723: a herb's petal colour, the brightest colour its palette variant paints (the lilac-white, the white).
func _bloom(asset: String, origin: Vector3) -> Color:
	var palette: Dictionary = _recipe.get("prop_palette", {}) if _recipe is Dictionary else {}
	var variants = palette.get("assets", {}).get(asset)
	var pick := Palette.pick(palette, asset, origin) if variants is Array else -1
	if pick < 0 or pick >= variants.size(): return GatherStage.PETAL_PINK
	var best := GatherStage.PETAL_PINK
	var lightest := -1.0
	for value in variants[pick].get("map", {}).values():
		var c := Color("#" + str(value))
		if c.get_luminance() > lightest:
			lightest = c.get_luminance()
			best = c
	return best

## The batch drawing outer object `index` and its instance there: [MultiMeshInstance3D, i], or [] (not drawn, gone).
func _outer_instance(index: int) -> Array:
	var at: Array = _outer_drawn.get(index, [])
	if at.is_empty() or not is_instance_valid(at[0]) or (at[0] as Node).is_queued_for_deletion(): return []
	return at

## The key at a livestock building's feeder (C-154): Feed, or why not (`Need 1 Carrot`, the art's `Hens are fed` /
## `Pick up eggs first`); {verb, refusal, refusal_text, key_text, command, feeder}. `refusal_text` is the whole
## sentence (the tap's toast); `key_text` is what the key's second line shows: the same where it fits, else its shorter
## form (C-192, P0's keys: `Need 2 more Carrot` → `Need 2 more`; the art's `full_short` / `fed_short`).
## SEN-C-775 (R16): one press fills the trough: as many meals as it has room for and the bag has portions, no more than the
## Energy there is (at least one, so a press short of Energy still opens the Energy card); the key's price is that many.
func _feed_action(near: Dictionary) -> Dictionary:
	var b: Dictionary = near.building
	var refusal := ParcelFarm.feed_refusal(rules, farm, b, server_now())
	var rule := ParcelFarm.livestock_of(rules, b)
	var copy: Dictionary = LivestockArt.building_art(str(b.type)).get("copy", {})
	var text := ""
	var short := ""
	match refusal:
		"NO_FEED":
			var have := int(farm.get("bag", {}).get(str(rule.get("feed", "")), 0))
			text = feed_gap(rule, have)
			short = feed_gap(rule, have, true)
		"TROUGH_FULL":
			# The trough holds the meals on their way and the products not picked up (SEN-C-775): with some laid the key
			# asks to pick them up; while none is laid yet there is nothing to pick up: the key says they are fed.
			var now := server_now()
			if ParcelFarm.drops_in(farm, int(b.id)).any(func(d: Dictionary): return int(d.ready_at) <= now):
				text = str(copy.get("full", "Pick up eggs first"))
				short = str(copy.get("full_short", ""))
			else:
				text = str(copy.get("fed", "Hens are fed"))
				short = str(copy.get("fed_short", ""))
		"NO_ANIMALS": text = str(copy.get("empty", "No animals yet"))
		"NOT_LIVESTOCK": text = "That didn't work."
	var meals := clampi(ParcelFarm.feed_room(rules, farm, b, energy_value()), 1, ParcelFarm.MAX_FEED_COUNT)
	return {"verb": "feed", "refusal": refusal, "refusal_text": text, "key_text": key_copy(text, short),
		"feed_item": str(rule.get("feed", "")),
		"command": {"type": "feed", "building": int(b.id), "count": meals} if refusal.is_empty() else {}, "feeder": near.point,
		"stand": near.get("stand"), "approach": bool(near.get("approach", false))}

## The main key's second line for `text`: itself when it shows whole on the key, else `short` (when there is one).
static func key_copy(text: String, short: String) -> String:
	return text if short.is_empty() or UiSceneAction.cost_fits(text) else short

## The key's reason when the bag has `have` of the feed and a feeding takes the rule's `feed_amount` (C-181): `Need 1
## Carrot` with none for one (the coop, as before), else P0's `Need N more <item>` (the barn: `Need 2 more Carrot`).
## `short`: without the item (`Need 2 more`), what the key shows where the whole one does not fit (C-192).
func feed_gap(rule: Dictionary, have: int, short := false) -> String:
	var feed := str(rule.get("feed", ""))
	var name_ := str(_names.get(feed, ParcelItems.name_of(feed)))
	var need := int(rule.get("feed_amount", 1))
	if need == 1 and have <= 0: return "Need 1" if short else "Need 1 %s" % name_
	return "Need %d more" % (need - have) if short else "Need %d more %s" % [need - have, name_]

## One feed press (C-154): the feeder is already in reach, so the player faces it and plays the labour clip while
## the command goes out; the fed hen then comes to peck (ParcelLivestock). C-175: offered for a tapped coop floor cell,
## the player first walks up beside the feeder (as `work` does); C-202: to where the feeder is filled from, when its art
## says (`stand`, the barn trough's right end).
func feed(action: Dictionary) -> Dictionary:
	_fed_at[str(action.get("feed_item", ""))] = Time.get_ticks_msec()   # C-302 (D3): the bar keeps the latest feeds
	if _body == null: return await send(action.command)
	var cells: Array[Vector2i] = [_walk.cell_at(action.feeder)]
	if action.get("approach", false):
		busy = true
		var stand = action.get("stand")
		var reached: String = await _body.approach(cells, {_walk.cell_at(stand): 0.0} if stand is Vector3 else {})
		if not is_inside_tree(): return {"ok": false, "code": "LEFT"}
		if reached != "ok":
			busy = false
			if reached == "unreachable": _toast.show_toast(UNREACHABLE, ToastLayer.Severity.REFUSED)
			return {"ok": false, "code": reached.to_upper()}
	_body.labour("harvest", cells, LABOUR_S)
	return await send(action.command, LABOUR_S)

## Picks up the drops in reach (C-154): each flies into the player as the pick_up goes out; with the reply the items
## fly on into the Bag (`+1 Egg`, one float and flight per item, merged as ×N). A refused or lost pickup puts the
## drops back; they are taken again only after the player steps away (no retry loop while standing there).
func pick_up(ids: Array) -> void:
	if ids.is_empty() or busy: return
	_picking = ids.duplicate()
	for id: int in ids: livestock.fly(id, _player)
	var started := Time.get_ticks_msec()
	var before: Dictionary = farm.get("bag", {}).duplicate()
	busy = true
	var result: Dictionary = await store.send(farm_version, ids.map(func(id): return {"type": "pick_up", "drop": id}))
	busy = false
	if not is_inside_tree(): return
	# The gain lands once the drops reach the player (the flight's first half), however fast the reply came.
	var flight_ms := int(float(LivestockArt.pickup().flight_s) * 1000.0)
	if Time.get_ticks_msec() - started < flight_ms:
		await get_tree().create_timer((flight_ms - (Time.get_ticks_msec() - started)) / 1000.0).timeout
		if not is_inside_tree(): return
	_adopt(result)
	var ok: bool = result.get("ok", false)
	livestock.settle(ids, not ok and result.get("code") != "VERSION_CONFLICT")
	_picking = []
	if ok:
		var gains := {}
		for id: String in farm.bag:
			var gained := int(farm.bag.get(id, 0)) - int(before.get(id, 0))
			if gained > 0: gains[id] = gained
		announce_gains(gains, _player_screen(), true)

## One press on `cell` (C-73): walk beside it, face it, play the labour clip and send the command
## with it. Nothing is sent when the player cannot get there or steers away first.
func work(cell: Vector2i, action: Dictionary) -> Dictionary:
	if _body == null: return await send(action.command)
	busy = true
	job = cell
	var cells := work_cells(cell, action)
	var reached: String = await _body.approach(cells)
	if not is_inside_tree(): return {"ok": false, "code": "LEFT"}
	if reached != "ok":
		busy = false
		job = null
		if reached == "unreachable": _toast.show_toast(UNREACHABLE, ToastLayer.Severity.REFUSED)
		return {"ok": false, "code": reached.to_upper()}
	# C-236 (SEN-Q-345 Q4): a yard obstacle is chopped, broken or pulled like the outer ones; its last hit sends the clear.
	if action.get("verb") == "clear" and not str(action.get("kind", "")).is_empty() and _body.has_method("gesture"):
		busy = false
		var anchor = _obstacles.get(cell)
		var index: int = _anchors.get(anchor, -1) if anchor != null else -1
		if index >= 0:
			var item: Dictionary = _core_plan.layout[index]
			var hits := int(GatherFx.core(str(item.get("role", ""))).get("hits", 1))
			# C-290: the role's drop (Timber, Stone) pops from it as an outer object's does; a weed's herb is pulled.
			var drop_item := str(ParcelFarm.clear_drop(rules, action.command.get("role")).get("item", ""))
			var outcome := await strike_down({"key": "core:%s" % ParcelFarm.key(anchor), "model": item.asset, "kind": action.kind,
				"hits": hits, "rest": item.transform, "drawn": _core_drawn.get(index, []), "cells": cells, "outer": -1,
				"item": drop_item}, action.command)
			job = null
			return outcome
		# C-307: a refreshed thing, the same way: its clearing role's hits and drop.
		var wild: Dictionary = _wild_items.get(cell, {})
		if action.command.get("type") == "clear_wild" and not wild.is_empty():
			var role := wild_role(str(action.command.kind))
			var outcome := await strike_down({"key": "wild:%s" % ParcelFarm.key(cell), "model": wild.asset, "kind": action.kind,
				"hits": int(GatherFx.core(role).get("hits", 1)), "rest": wild.transform, "drawn": _wild_drawn.get(cell, []),
				"cells": cells, "outer": -1, "item": str(ParcelFarm.clear_drop(rules, role).get("item", ""))}, action.command)
			job = null
			return outcome
	# C-151: Fill and Water play C-153's pail actions, as long as they last (the scene's labour_seconds).
	# C-292: Flatten plays the hoe's till clip. SEN-C-775: Pick plays the harvest one, Fertilize the sowing one.
	var clip := "till" if action.verb == "flatten" else "harvest" if action.verb == "pick" else "sow" if action.verb == "fertilize" \
		else str(action.verb)
	var seconds: float = _body.labour_seconds(clip, LABOUR_S) if _body.has_method("labour_seconds") else LABOUR_S
	_body.labour(clip, cells, seconds)
	# SEN-C-777 (R20): a sickle harvests, a seed bag sows, the cells around this one in the same press (SEN-C-830: a sprinkler waters).
	var extra := tool_extras(cell, action)
	var result := await send(action.command, seconds, true, extra)
	job = null
	# C-606: the pail stays in hand while it holds water, to the next cell; the Water that empties it puts it away.
	if action.verb in ["fill", "water"] and is_inside_tree() and _body.has_method("keep_pail"):
		_body.keep_pail(int(farm.get("pail_water", 0)) > 0 or ParcelFarm.has_pump(rules, farm.get("bag", {})))
	# MS-07 (C-185 §3.2): the reply's new soil springs up with a puff of dust, a sown seedling grows from its root, a
	# watered cell's soil darkens to wet as drops splash off it (C-211).
	if bool(result.get("ok", false)) and _crop_art != null:
		if action.verb == "till":
			_crop_art.pop(cell, &"soil")
			_crop_art.dust(cell)
		elif action.verb == "sow":
			_crop_art.pop(cell, &"plant")
			for c: Dictionary in extra: _crop_art.pop(ParcelFarm.parse_key(c.cell), &"plant")
		elif action.verb == "flatten": _crop_art.dust(cell)   # C-292: the soil block goes with a puff of dust
		elif action.verb == "water":
			_crop_art.wet_in(cell)
			for c: Dictionary in extra: _crop_art.wet_in(ParcelFarm.parse_key(c.cell))   # SEN-C-830: the sprinkler's cells
	# C-691 (SEN-C-690 §2.2): the work's own sound in the same frame (the key's press makes none): the spade into the
	# soil (Till, Flatten), the seed, the three drops, the pail filled at the well, the crop pulled up (its icon's landing
	# on the bar chimes later, announce_gains).
	if bool(result.get("ok", false)) and WORK_SOUNDS.has(action.verb): Sfx.play(WORK_SOUNDS[action.verb])
	return result

## SEN-C-777 (R20; C-748 final §8): with a sickle (3, 4, 5 or 9 cells) a Harvest also takes the ripe crops nearest `cell` (the
## cells next to it first, the sides, then the corners, then further out); with a seed bag a Sow also sows the empty tilled
## cells of its row (the same seed; “一排 3 格”, SEN-C-777#31): left and right, side by side; SEN-C-830: with the sprinkler a Water
## also waters the dry sown cells of the 3×3 around `cell` (“一组盖住种地的格子”; the sides first, then the corners), as long as the
## pail holds water (the pump: always). As many as the best tool in the bag works. Each is its own `harvest` / `sow` / `water` command in the same
## batch, priced and checked as one press each; the batch is tried on the save first and cut to what goes through (the server
## takes a batch whole or not at all). [] for any other verb or without the tool.
func tool_extras(cell: Vector2i, action: Dictionary) -> Array:
	var verb := str(action.get("verb", ""))
	if not verb in Processing.TOOL_VERBS or not action.get("command") is Dictionary or action.command.is_empty(): return []
	var n := Processing.tool_cells(rules, farm, verb) - 1
	if n <= 0: return []
	var now := server_now()
	var near: Array = []
	for r in range(1, 2 if verb == "water" else 3):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r: near.append(cell + Vector2i(dx, dy))
	near.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := (a - cell).length_squared()
		var db := (b - cell).length_squared()
		return da < db if da != db else (a.y < b.y or (a.y == b.y and a.x < b.x)))
	var extra: Array = []
	if verb == "sow":
		# R20 “一排 3 格” (SEN-C-777#31): the seed bag sows one row, the tapped cell's left and right neighbours outward, a row
		# side stopping at its first cell not empty tilled ground (so the cells sown stay side by side).
		var open := func(at: Vector2i) -> bool:
			return farm.crops.get(ParcelFarm.key(at)) == null and ParcelFarm.key(at) in farm.tilled
		var reach := {-1: true, 1: true}
		for d in range(1, n + 1):
			for side: int in [-1, 1]:
				if extra.size() >= n or not reach[side]: continue
				var at := cell + Vector2i(side * d, 0)
				reach[side] = open.call(at)
				if reach[side]: extra.append({"type": "sow", "cell": ParcelFarm.key(at), "crop": action.command.crop})
		near = []
	for at: Vector2i in near:
		if extra.size() >= n: break
		var key := ParcelFarm.key(at)
		var crop = farm.crops.get(key)
		if verb == "harvest" and crop is Dictionary and not ParcelFarm.is_dry(crop) and now >= int(crop.ripe_at):
			extra.append({"type": "harvest", "cell": key})
		elif verb == "water" and crop is Dictionary and ParcelFarm.is_dry(crop): extra.append({"type": "water", "cell": key})
	while not extra.is_empty() and not bool(ParcelFarm.apply(rules, farm, [action.command] + extra, now).get("ok", false)): extra.pop_back()
	return extra

## The cells one press works: the whole block of an obstacle (a tree covers four), else the cell.
func work_cells(cell: Vector2i, action: Dictionary) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	# Fill (C-151): the well's own cells, so the player walks up beside the well. SEN-C-775: Pick, the tree's.
	if action.get("verb") in ["fill", "pick"]:
		var under := Space.well_cells(rules, farm) if action.verb == "fill" else Space.tree_cells(rules, farm)
		for at: Vector2i in under:
			if under[at] == action.get("building"): cells.append(at)
	if action.get("verb") == "clear" and _obstacles.has(cell):
		for at: Vector2i in _obstacles:
			if _obstacles[at] == _obstacles[cell]: cells.append(at)
	if cells.is_empty(): cells.append(cell)
	return cells

## Sends one command; the store's reply replaces the local farm either way. `hold_s`: the reply is
## shown no sooner than this after sending (the labour clip's length). `announce` false (C-236): the caller shows the
## gains itself, later (they are in the result's `gains`); refusals are shown here either way.
## SEN-C-777: `extra` commands go in the same batch after it (a sickle's or seed bag's other cells, tool_extras).
func send(command: Dictionary, hold_s := 0.0, announce := true, extra: Array = []) -> Dictionary:
	busy = true
	var shown_at := Time.get_ticks_msec() + int(hold_s * 1000.0)
	var before: Dictionary = farm.get("bag", {}).duplicate()
	var energy_before := energy_value()
	var result: Dictionary = await store.send(farm_version, [command] + extra)
	if is_inside_tree() and Time.get_ticks_msec() < shown_at:
		await get_tree().create_timer((shown_at - Time.get_ticks_msec()) / 1000.0).timeout
	busy = false
	if not is_inside_tree(): return result
	_adopt(result)
	if result.get("ok", false):
		var gains := {}
		for id: String in farm.bag:
			var gained := int(farm.bag.get(id, 0)) - int(before.get(id, 0))
			if gained > 0: gains[id] = gained
		result["gains"] = gains
		if not announce: return result
		var gives: bool = command.type in ["harvest", "gather", "clear_obstacle", "clear_wild", "pick_fruit"]
		var cost := ParcelFarm.energy_cost(rules, command, before)
		for c: Dictionary in extra: cost += ParcelFarm.energy_cost(rules, c, before)
		var energy: int = -cost if cost > 0 else energy_value() - energy_before if command.type in ["eat", "drink_coffee"] else 0
		# C-683: the item lines and the Energy under them, as one group clear of the guide bar.
		var from := float_clear_of_guide(_gain_screen(command), (float_lines(gains) if gives else 0) + (1 if energy != 0 else 0))
		if gives: announce_gains(gains, from)
		announce_energy(energy, from)
	elif result.get("code") == "NO_ENERGY":
		# The server's clock disagreed with the key's: the same card as a short key (LOCK-09).
		var detail: Dictionary = result.get("detail", {})
		var label := verb_label(current) if current.get("command") == command else str(VERBS.get(_verb_of(command), ""))
		open_energy_card(int(detail.get("need", ParcelFarm.energy_cost(rules, command, farm.get("bag", {})))), label)
	elif result.get("code") == "VERSION_CONFLICT":
		_toast.show_toast("Your farm was updated. Try again.", ToastLayer.Severity.INFO)
	elif result.get("code") == "NOT_RESPAWNED":
		_toast.show_toast("Not ready yet", ToastLayer.Severity.REFUSED)
	elif result.get("code") == "ENERGY_FULL" and command.type in ["eat", "drink_coffee"]:
		_toast.show_toast(Coffee.FULL, ToastLayer.Severity.REFUSED)
	elif command.type == "drink_coffee":
		# SEN-C-629: the Coffee gone from the bag meanwhile (NO_COFFEE) redraws from the answered save; else say so once.
		if result.get("code") != "NO_COFFEE": _toast.show_toast(Coffee.DRINK_FAILED, ToastLayer.Severity.REFUSED)
	elif result.get("code") in POUR_REFUSALS:
		_toast.show_toast(REFUSALS[POUR_REFUSALS[result.code]], ToastLayer.Severity.REFUSED)
	elif result.get("code") in ["NO_LAND", "OUTSIDE_LAND"]:
		_toast.show_toast(land_toast(str(result.code), farm), ToastLayer.Severity.REFUSED)
	elif command.type in ["place_animal", "stow_animal"]:
		pass   # SEN-C-816: the Animals page's own lines (_place_animal, _stow_animal)
	elif command.type in ["process", "collect_goods", "craft"]:
		# SEN-C-777 (copy SEN-C-777#26): a workshop's refusal the panel did not foresee.
		_toast.show_toast(ProcessingCopy.FAILED, ToastLayer.Severity.REFUSED)
	else:
		_toast.show_toast("That didn't work.", ToastLayer.Severity.REFUSED)
	return result

# ------------------------------------------------------------------ Energy (C-148)

## The farm's Energy now (server time), settled on a copy; 0 before the save is read.
func energy_now() -> Dictionary:
	if farm.is_empty() or rules.is_empty(): return {}
	var probe := farm.duplicate()
	var now := server_now()
	var e := ParcelFarm.settle_energy(rules, probe, now)
	return {"value": int(e.value), "max": ParcelFarm.max_energy(rules, probe), "next_in": ParcelFarm.next_tick_in(rules, probe, now),
		"regen_ms": ParcelFarm.regen_ms(rules, probe, now), "blessing_left": ParcelFarm.blessing_left(rules, probe, now)}

func energy_value() -> int:
	return int(energy_now().get("value", 0))

## The facts P0's Energy views read (P0Logic.energy_card / energy_panel / hud_state), from the parcel's own save:
## its Energy, the dishes and the day's meals, the Newcomer time; no fish or tea here (those tiles stay greyed, as P0's).
## SEN-C-629: no Rest (SEN-C-628 took it out); the card's Coffee tile is read from the save (ParcelCoffee.energy_tile).
func energy_view() -> Dictionary:
	var e := energy_now()
	# C-224: the dishes in the bag (the Eat tile) and the day's meals against their cap (the Meals tile).
	var dishes: Array = []
	for id: String in farm.get("bag", {}): if Kitchen.parse_dish(id).size() > 0: dishes.append({"id": id, "qty": int(farm.bag[id])})
	var view := {"energy": {"value": e.get("value", 0), "max": e.get("max", 200), "next_in": e.get("next_in"),
		"regen_ms": e.get("regen_ms", 240000)}, "bag": {"slots": dishes}, "coins": int(farm.get("coins", 0))}
	if int(e.get("blessing_left", 0)) > 0:
		view.blessing = {"left": e.blessing_left, "regen_mult": float(rules.energy.blessing.regen_mult)}
	if not rules.get("kitchen", {}).is_empty():
		var day := ParcelFarm.day_key(rules, server_now())
		view.meals = {"used": Kitchen.eaten_today(farm, day), "cap": Kitchen.meal_cap(rules.kitchen, farm)}
	return view

## The top bar's chip follows the settled value every frame: `+1 in 2:41` ticks locally between replies (§3.7.1).
func _refresh_energy() -> void:
	if energy_chip == null: return
	var e := energy_now()
	energy_chip.visible = not e.is_empty()
	if e.is_empty(): return
	# The HUD's third line as P0Logic.hud_state words it: `+1 in 2:41`, or `Full`.
	var regen := "Full" if e.next_in == null else "+1 in " + P0Logic.duration(float(e.next_in))
	energy_chip.show_energy(_held_energy if _held_energy >= 0 else int(e.value), int(e.max), regen, key_cost if key_short else 0)

## P0's Energy card (LOCK-09) for an action short of Energy: facts, the RECOVER tiles that only guide, and the one
## button `Free to do now` that closes it. SEN-C-629 (LOCK-09 复议, SEN-Q-976): the fourth tile, Rest's before, is
## Jasmine's Coffee (ParcelCoffee.energy_tile): `Open bag` opens the bag on the Coffee; `Show on map` leaves for the map,
## which opens on Washington Square's pin (the farm's `show_on_map`); it never moves the player or takes the Coffee.
func open_energy_card(need: int, verb: String) -> void:
	Sfx.play(Sfx.ERROR)   # C-691 (SEN-C-690 U3): short of Energy is a refusal
	close_energy()
	var facts := P0Logic.energy_card(energy_view(), need, verb, ParcelFarm.has_home(farm))
	for t: Dictionary in facts.tiles: t.icon = P0Logic.icon(str(t.icon))
	Coffee.with_coffee_tile(facts, rules, farm, server_now(), ParcelItems.icon_of(Coffee.item(rules)))
	var card := UiEnergyCard.card(facts)
	card.name = "EnergyCard"
	card.free_pressed.connect(close_energy)
	card.tile_pressed.connect(func(go: String):
		close_energy()
		if go == "bag": open_bag()
		elif go == Coffee.GO_BAG: open_bag(Coffee.item(rules))
		elif go == Coffee.GO_JASMINE and _body != null and _body.has_method("show_on_map"): _body.show_on_map())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	_open_energy_layer(center, UiTokens.COLOR_SCRIM_MODAL)
	energy_modal = "card"

## Tapping the Energy chip: P0's Energy panel under it (LOCK-09): the pool, the day's meals (C-224: with cooking, eaten
## against the day's cap), the Newcomer Blessing. SEN-C-629: no Rest count (Rest is gone; the Coffee has no daily count).
func open_energy_panel() -> void:
	if farm.is_empty(): return
	close_energy()
	var facts := P0Logic.energy_panel(energy_view())
	var meals := energy_view().has("meals")
	facts.uses = facts.uses.filter(func(u: Dictionary): return u.name != "Rest" and (meals or u.name != "Meals"))
	for u: Dictionary in facts.uses: u.icon = P0Logic.icon(str(u.icon))
	if not facts.blessing.is_empty():
		facts.blessing.detail = "Energy returns %s× faster" % str(snappedf(float(rules.energy.blessing.regen_mult), 0.1))
	var panel := UiEnergyCard.panel(facts)
	panel.name = "EnergyPanel"
	var chip := energy_chip.visual_rect()
	var width := _ui.size.x
	var x := clampf(chip.position.x - UiTokens.SPACE_WITHIN, UiTokens.SIZE_HUD_X, maxf(UiTokens.SIZE_HUD_X, width - UiTokens.SIZE_ENERGY_PANEL_W - UiTokens.SIZE_HUD_X))
	panel.position = Vector2(x, chip.end.y + UiTokens.SPACE_ROW)
	panel.pointer_x = chip.get_center().x - x
	_open_energy_layer(panel, Color(UiTokens.COLOR_SCRIM_MODAL, 0.0))
	energy_modal = "panel"

func _open_energy_layer(content: Control, scrim: Color) -> void:
	_bar.cancel_drag()
	# G-02: the bag and the phone close, the drop-down folds; the quick bar slides away (M-16), the guide hides.
	close_bag()
	close_phone()
	if drop_down != null: drop_down.fold()
	_energy_layer = Control.new()
	_energy_layer.name = "EnergyLayer"
	_energy_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_energy_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var veil := ColorRect.new()
	veil.name = "Scrim"
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = scrim
	veil.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed: close_energy())
	_energy_layer.add_child(veil)
	_energy_layer.add_child(content)
	_ui.add_child(_energy_layer)
	_ui.move_child(_toast, -1)
	# MS-11 / M-04: the scrim fades in, the card or panel grows 0.88 → 1 (the card from its centre, the panel from its
	# pointer at the chip).
	UiMotion.panel_in(content, veil, Vector2(0.5, 0.5) if content is CenterContainer else Vector2(0.15, 0.0))
	if _bar.visible: UiMotion.bar_shown(_bar, false, _bar.position.y)
	_refresh_tip()

## C-292: Flatten on a sown cell asks first (the crop is lost, no seed back): `Flatten this plot?`, what is lost, then
## Cancel / Flatten, on the Energy card's layer (a scrim tap or Back is Cancel). Flatten sends the press with `crop: true`.
func ask_flatten(cell: Vector2i, action: Dictionary) -> void:
	close_energy()
	var card := PanelContainer.new()
	card.name = "FlattenCard"
	card.theme = UiKit.theme()
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.custom_minimum_size.x = FLATTEN_CARD_W
	card.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE, UiTokens.RADIUS_CARD)
		.with_margins(UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE))
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", UiTokens.SPACE_S8)
	card.add_child(col)
	var title := UiKit.label(FLATTEN_ASK, UiTokens.STYLE_ROW_TITLE_XB15)
	title.name = "Question"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var loss := UiKit.label(FLATTEN_LOSS % item_name(str(action.crop)), UiTokens.STYLE_BODY_B14, UiTokens.COLOR_TEXT_SECONDARY)
	loss.name = "Loss"
	loss.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loss.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(loss)
	var keys := HBoxContainer.new()
	keys.add_theme_constant_override(&"separation", 8)
	col.add_child(keys)
	var cancel := UiCommandButton.new(FLATTEN_CANCEL, UiCommandButton.Kind.SECONDARY)
	cancel.name = "Cancel"
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.activated.connect(close_energy)
	keys.add_child(cancel)
	var ok := UiCommandButton.new(VERBS.flatten, UiCommandButton.Kind.DESTRUCTIVE)
	ok.name = "FlattenConfirm"
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var confirmed := action.duplicate(true)
	confirmed.command.crop = true
	ok.activated.connect(func():
		close_energy()
		if busy or held or farm.is_empty(): return
		await work(cell, confirmed))
	keys.add_child(ok)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	_open_energy_layer(center, UiTokens.COLOR_SCRIM_MODAL)
	energy_modal = "flatten"

## SEN-C-829 (R37): back on the farm at least the rules' time (ParcelAway.min_ms) after this device last marked it, the card
## says what the farm made meanwhile; sooner, with no mark or nothing made, nothing shows. The time is marked now either way.
## The owner's farm only, once loaded: entering it, or the app coming back to it (_notification).
func welcome_back() -> void:
	if visiting or farm.is_empty(): return
	var block := str(_data.get("block_id", ""))
	var now := server_now()
	var since := Away.seen(away_path, block)
	Away.mark(away_path, block, now)
	_away_mark_left = Away.MARK_S
	var made := Away.made(rules, farm, since, now)
	if not made.is_empty(): show_away_card(made)

## Marks now as the time last on this farm (ParcelAway.mark): while it is open, when it is put away or left, and when the
## app goes to the background. The owner's farm only, once loaded.
func mark_away() -> void:
	if visiting or farm.is_empty(): return
	Away.mark(away_path, str(_data.get("block_id", "")), server_now())

## SEN-C-829: the while-away card on the Energy card's layer (the level-up card's look, UiRewardMoment: the home over it,
## `While you were away`, one row per item made with its icon and count, the most first within crops, fruit, the line,
## animals, goods and fish; past ParcelAway.MAX_ROWS the rest as `Other items` with the bag's icon) and OK. OK, a scrim tap
## or Back closes it; nothing is collected.
func show_away_card(made: Array) -> void:
	close_energy()
	var m := UiRewardMoment.new()
	m.name = "AwayCard"
	m.tone = UiRewardMoment.Tone.REWARD
	m.event = AWAY_LINES.title
	m.hero = UiArt.hero("home")
	m.rows = Away.rows(made).map(func(r: Array) -> Dictionary:
		var id := str(r[0])
		var other := id == Away.OTHER
		var label := AWAY_LINES.other if other else item_name(id)
		return {"icon": UiArt.bag_end() if other else item_icon(id), "label": label if label != "" else id.capitalize(),
			"value": AWAY_LINES.count % int(r[1])})
	m.primary = AWAY_LINES.ok
	m.primary_pressed.connect(close_energy)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(m)
	_open_energy_layer(center, UiTokens.COLOR_SCRIM_MODAL)
	energy_modal = "away"
	away_card = m

## SEN-C-829: the app going to the background or the farm leaving the tree marks the time, the app coming back to the farm may
## show the card; both only while the farm is the page (the scene's suspend() marks it when another page goes over it).
func _notification(what: int) -> void:
	if (what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_EXIT_TREE) and can_process(): mark_away()
	elif what == NOTIFICATION_APPLICATION_RESUMED and can_process(): welcome_back()

## Closes the Energy card or panel (M-05; touches go through at once); false when neither was open.
func close_energy() -> bool:
	if _energy_layer == null: return false
	var layer := _energy_layer
	_energy_layer = null
	energy_modal = ""
	away_card = null
	var veil := layer.get_node_or_null("Scrim") as Control
	if veil != null: veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var content := layer.get_child(layer.get_child_count() - 1) as Control
	content.propagate_call(&"set_mouse_filter", [Control.MOUSE_FILTER_IGNORE])
	if layer.is_inside_tree() and content != veil: UiMotion.panel_out(content, veil, layer.queue_free)
	else: layer.queue_free()
	if not farm.is_empty() and not held and _bag == null and phone == null:
		_place_bar()   # back at its rest (M-16 left it 24 lower), as close_bag does
		var rest := _bar.position.y
		_bar.position.y = rest + UiMotion.BAR_HIDE_Y
		UiMotion.bar_shown(_bar, true, rest)
	_refresh_tip()
	return true

## The Energy a reply spent or gave as one float over what it was spent on: `−3 Energy` / `+60 Energy` (P0's tones).
## C-185 MS-06: it joins the same stack as the reply's item lines, last (not apart, 80 up).
func announce_energy(delta: int, from: Vector2) -> void:
	if delta == 0: return
	var line := UiGainFloat.new(("+%d Energy" if delta > 0 else "−%d Energy") % absi(delta),
		UiGainFloat.Tone.ENERGY_GAIN if delta > 0 else UiGainFloat.Tone.ENERGY_COST)
	line.name = "EnergyFloat"
	line.theme = UiKit.theme()
	_ui.add_child(line)
	var index := 0
	if not _float_batch.is_empty() and Time.get_ticks_msec() - int(_float_batch.ms) <= ENERGY_JOINS_MS:
		index = mini(int(_float_batch.lines), UiTokens.MOTION_LIMIT_FLOAT_LINES - 1)
	_float_batch = {}
	line.play(from - Vector2(0, FLOAT_ABOVE), index)

## The key's verb for a command (the Energy card's `Sow needs 3 Energy`).
static func _verb_of(command: Dictionary) -> String:
	return {"clear_obstacle": "clear", "clear_wild": "clear", "till": "till", "sow": "sow", "gather": "gather", "feed": "feed",
		"draw_water": "fill", "water": "water", "flatten": "flatten", "pick_fruit": "pick", "fertilize": "fertilize"}.get(command.get("type", ""), "")

func _adopt(result: Dictionary) -> void:
	var next := ParcelFarm.normalize(result.get("farm"))
	if next.is_empty(): return
	if result.get("server_time") is int or result.get("server_time") is float:
		_clock_offset_ms = int(result.server_time) - int(Time.get_unix_time_from_system() * 1000.0)
	# SEN-C-775 / SEN-C-797 (R2): a skill level that opens something or gives a gift says so once
	# (`Farming Lv4 · Beet, Tomato, Soybean`, `Ranching Lv2 · +5 Carrot Seeds`); others say nothing.
	if not visiting and not farm.is_empty() and _toast != null:
		for up: Dictionary in Skills.level_ups(rules, farm, next, item_names()):
			_toast.show_toast(Skills.level_up_line(up, item_name), ToastLayer.Severity.SUCCESS)
	var animals_were = farm.get("bag_animals")
	farm = next
	if farm.get("bag_animals") != animals_were: _refresh_bag_disc()   # SEN-C-816: new animals light the Bag end
	farm_version = int(result.get("farm_version", farm_version))
	_sync_land()
	_drop_cleared()
	_draw_wild()
	_draw_crops()
	_draw_gathered()
	if livestock != null: livestock.sync(farm, rules, server_now())
	if not visiting: _draw_bag()   # C-391: no bag on another's farm (nor its seen-marks kept on this device)
	if workshop != null: workshop.refresh(farm)   # SEN-C-777
	_refresh_tip()
	_refresh_tasks()
	state_changed.emit(farm.duplicate(true))

## SEN-C-793 (R29): the land's rectangles follow the steps bought (only they change it); the owner's farm only.
func _sync_land() -> void:
	if visiting or farm.is_empty() or _data.is_empty(): return
	var steps := Land.steps_of(farm)
	if steps == _land_steps: return
	_land_steps = steps
	land_rects = Land.zone_of(rules.get("land", {}), _data, _path, farm)
	if land_rects.is_empty():
		_data.erase("land_zone")
	else:
		_data["land_zone"] = Land.core_cells_in(land_rects, _data)
	_draw_land_edge()

## The outline: along every side of a land cell whose neighbour is not land, a LAND_EDGE_WIDTH band inside the cell.
func _draw_land_edge() -> void:
	if land_edge != null:
		land_edge.queue_free()
		land_edge = null
	var cells: Dictionary = _data.get("land_zone", {})
	if cells.is_empty(): return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var half := float(_data.cell_m) * 0.5
	var w := LAND_EDGE_WIDTH
	# Grid +x is world +X, grid +y world −Z (FarmWalk.point).
	for cell: Vector2i in cells:
		var c: Vector3 = _walk.point(cell)
		var x0 := c.x - half
		var x1 := c.x + half
		var z0 := c.z - half
		var z1 := c.z + half
		if not cells.has(cell + Vector2i.RIGHT): _band(st, x1 - w, x1, z0, z1)
		if not cells.has(cell + Vector2i.LEFT): _band(st, x0, x0 + w, z0, z1)
		if not cells.has(cell + Vector2i.DOWN): _band(st, x0, x1, z0, z0 + w)   # grid +y: world −Z
		if not cells.has(cell + Vector2i.UP): _band(st, x0, x1, z1 - w, z1)
	land_edge = MeshInstance3D.new()
	land_edge.name = "LandEdge"
	land_edge.mesh = st.commit()
	land_edge.material_override = _land_material(LAND_EDGE_COLOR)
	land_edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	land_edge.position.y = LAND_EDGE_LIFT
	add_child(land_edge)
	# The wash: one square a cell, under the band.
	var fill := SurfaceTool.new()
	fill.begin(Mesh.PRIMITIVE_TRIANGLES)
	fill.set_normal(Vector3.UP)
	for cell: Vector2i in cells:
		var c: Vector3 = _walk.point(cell)
		_band(fill, c.x - half, c.x + half, c.z - half, c.z + half)
	var wash := MeshInstance3D.new()
	wash.name = "Wash"
	wash.mesh = fill.commit()
	wash.material_override = _land_material(LAND_FILL_COLOR)
	wash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wash.position.y = -LAND_EDGE_LIFT * 0.5
	land_edge.add_child(wash)

## Unshaded, alpha-blended, two-sided: FarmWarmup's `contact_shadow` set-up, so its shader is made ahead.
static func _land_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	return material

static func _band(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float) -> void:
	for v: Vector3 in [Vector3(x0, 0, z0), Vector3(x1, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z0), Vector3(x1, 0, z1), Vector3(x0, 0, z1)]:
		st.add_vertex(v)

## Cleared obstacles leave the walk and the art (the layer is redrawn without them).
func _drop_cleared() -> void:
	var gone := {}
	for key: String in farm.cleared:
		var cell = ParcelFarm.parse_key(key)
		if cell != null and _anchors.has(cell) and not _removed.has(cell): gone[cell] = true
	if gone.is_empty(): return
	var remaining := {"layout": _core_plan.layout.filter(func(item): return not _removed.has(item.cell) and not gone.has(item.cell))}
	var art := Scenery.build(remaining, _walk, _recipe, false)
	if not art.ok: return
	# Release the walk only once the redrawn art exists, so art and walk never disagree.
	for cell: Vector2i in gone:
		var proxy = _proxies[_anchors[cell]]
		if proxy != null: _walk.remove_prop(proxy)
		_removed[cell] = true
	# C-236: where each remaining obstacle is drawn now (a yard target hides its own instance in the new batches).
	_core_drawn = {}
	var kept := 0
	for i in _core_plan.layout.size():
		var item: Dictionary = _core_plan.layout[i]
		if _removed.has(item.cell) or gone.has(item.cell): continue
		if kept < art.drawn.size(): _core_drawn[i] = art.drawn[kept]
		kept += 1
	art.root.name = _core_root.name
	var parent := _core_root.get_parent()
	var index := _core_root.get_index()
	parent.remove_child(_core_root)
	_core_root.free()
	parent.add_child(art.root)
	parent.move_child(art.root, index)
	_core_root = art.root
	for cell: Vector2i in _obstacles.keys():
		if _removed.has(_obstacles[cell]): _obstacles.erase(cell)

## C-307: a refresh due while the farm is open (8 h periods) is settled here as the server will settle it with the next
## command or entry (ParcelRegrow, the same code and cases), so what came up shows without a round trip.
func _settle_regrow() -> void:
	if farm.is_empty() or not farm.has("regrow") or rules.get("regrow", {}).is_empty(): return
	var now := server_now()
	if Regrow.period_of(rules, now) <= int(farm.regrow.at): return
	var next := farm.duplicate(true)
	if not ParcelFarm.settle_regrow(rules, next, now, _data.block_id): return
	farm = next
	_draw_wild()
	state_changed.emit(farm.duplicate(true))

## C-307: the refreshed things' layer, redrawn when the save's `wild` changes. The solid ones (stones, twigs, small and
## big trees) block the walk with their models' profiles; one that comes up where the player stands blocks only from
## the next redraw, so nobody is shut in. Art and walk change together, after the new art exists.
func _draw_wild() -> void:
	if _wild_root == null or farm.is_empty(): return
	var wild: Dictionary = farm.get("wild", {})
	if _wild_shown != null and not _wild_deferred and wild == _wild_shown: return
	var layout := WildArt.layout(wild, _walk, rules.get("regrow", {}))
	var art := Scenery.build({"layout": layout}, _walk, _recipe, false)
	if not art.ok: return
	for proxy in _wild_proxies: _walk.remove_prop(proxy)
	_wild_proxies = []
	_wild_deferred = false
	_wild_items = {}
	_wild_drawn = {}
	for child in _wild_root.get_children():
		_wild_root.remove_child(child)
		child.queue_free()
	for child in art.root.get_children():
		art.root.remove_child(child)
		_wild_root.add_child(child)
	art.root.free()
	for i in layout.size():
		var item: Dictionary = layout[i]
		_wild_items[item.cell] = item
		if i < art.drawn.size(): _wild_drawn[item.cell] = art.drawn[i]
		if not item.solid: continue
		var record: Dictionary = WildArt.model_record(item.asset)
		if not record.get("collision_proxy") is Dictionary: continue
		var proxy := Proxy.new(record.collision_proxy, item.transform, WildArt.fit_fraction())
		if not proxy.solid: continue
		if _placed and proxy.touches(_player, _walk.BODY_RADIUS):
			_wild_deferred = true   # bound at a later redraw, once the player has stepped off
			continue
		_walk.add_prop(proxy)
		_wild_proxies.append(proxy)
	_wild_shown = wild.duplicate(true)

## Redraws the outer layer when the set of gathered objects changes. C-236: a felled tree leaves its stump, a broken rock
## its scree (C-235's pieces, one batch per model, in the tree's tint), a pulled herb nothing at all (C-234#50: no root,
## no leaves); all come back once grown. An object whose last hit is still playing is GatherStage's and drawn by none
## of these. Art only: the walk keeps every profile bound at load, so reach and collision never change.
func _draw_gathered() -> void:
	if _outer_root == null or farm.is_empty(): return
	var now := server_now()
	var spent := {}
	for object: Dictionary in gatherables:
		if Gather.ready_at(_gather, farm, object.id, now) > 0: spent[object.index] = true
	if not _redraw_gathered and _drawn_alike(spent): return
	var fresh := []
	var fresh_at := []
	var pieces := {}   # model -> [transforms, tints]
	for i in _outer_layout.size():
		var item: Dictionary = _outer_layout[i]
		if not spent.has(i) and not _presenting.has(i):
			fresh.append(item)
			fresh_at.append(i)
		elif spent.has(i) and not _presenting.has(i) and item.solid:
			if not pieces.has(item.asset): pieces[item.asset] = [[], []]
			pieces[item.asset][0].append(item.transform)
			pieces[item.asset][1].append(_spent_tint(i))
	var art := Scenery.build({"layout": fresh}, _walk, _recipe, false)
	if not art.ok: return
	_spent = spent
	_redraw_gathered = false
	var tints := {}
	for i: int in _outer_drawn: tints[i] = _instance_tint(_outer_drawn[i])
	_spent_tints.merge(tints, true)
	_outer_drawn = {}
	for k in fresh_at.size(): _outer_drawn[fresh_at[k]] = art.drawn[k]
	for child in _outer_root.get_children():
		_outer_root.remove_child(child)
		child.queue_free()
	for child in art.root.get_children():
		art.root.remove_child(child)
		_outer_root.add_child(child)
	art.root.free()
	for model: String in pieces:
		var piece: Dictionary = GatherStage.spent_piece(model)
		if piece.is_empty(): continue
		var batch := MultiMeshInstance3D.new()
		batch.name = "Spent_" + model
		batch.multimesh = MultiMesh.new()
		batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		batch.multimesh.use_colors = true
		batch.multimesh.mesh = piece.mesh
		batch.multimesh.instance_count = pieces[model][0].size()
		for j in pieces[model][0].size():
			batch.multimesh.set_instance_transform(j, pieces[model][0][j])
			batch.multimesh.set_instance_color(j, pieces[model][1][j])
		batch.material_override = piece.material
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_outer_root.add_child(batch)

## C-659: whether gathered objects `spent` draw as the batches do now (`_spent`): the same but for objects GatherStage is
## presenting (each drawn by the stage, its instance in the batch hidden meanwhile). A reply settling the one being
## gathered so does not build the outer layer again in its frame (a phone's debug build: 25–47 ms); it is built once its
## clip has played (`_redraw_gathered`), as before.
func _drawn_alike(spent: Dictionary) -> bool:
	if spent == _spent: return true
	for i: int in spent: if not _spent.has(i) and not _presenting.has(i): return false
	for i: int in _spent: if not spent.has(i) and not _presenting.has(i): return false
	return true

## The colour an outer object was drawn in while it grew (the autumn trees), for its stump.
var _spent_tints := {}
func _spent_tint(index: int) -> Color:
	if _outer_drawn.has(index): return _instance_tint(_outer_drawn[index])
	return _spent_tints.get(index, Color.WHITE)

## Crop sway on or off (C-141; QA compares the two). Off draws the carrots still, as before.
func set_sway(on: bool) -> void:
	sway = on
	_sway_from = null
	_sway_inside.clear()
	_sway_last.clear()
	sway_triggers = 0
	_crop_art.set_sway(on)

## Design §3.1: a plant shakes when the walking player comes within SWAY_TRIGGER_M of it, once per entry and not
## again within SWAY_COOLDOWN_S, away from the player plus half the walking direction. Only the 3×3 cells round the
## player are looked at. Tapped routes and the stick both move the player, so both shake by the same rule.
func _update_sway(delta: float) -> void:
	_sway_clock += delta
	_crop_art.set_clock(_sway_clock)
	if not _placed or farm.is_empty():
		_sway_from = null
		return
	var move := Vector2.ZERO
	if _sway_from is Vector3: move = Vector2(_player.x - _sway_from.x, _player.z - _sway_from.z)
	_sway_from = _player
	var walking := delta > 0.0 and move.length() / delta > SWAY_MIN_SPEED
	var here: Vector2i = _walk.cell_at(_player)
	var inside := {}
	var now := server_now()
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cell := here + Vector2i(dx, dy)
			var crop = farm.crops.get(ParcelFarm.key(cell))
			if not CropArt.drawn(crop): continue
			var at: Vector3 = _walk.point(cell)
			var away := Vector2(at.x - _player.x, at.z - _player.z)
			if away.length() >= SWAY_TRIGGER_M: continue
			inside[cell] = true
			if _sway_inside.has(cell) or not walking or _sway_clock - float(_sway_last.get(cell, -100.0)) <= SWAY_COOLDOWN_S:
				continue
			var push := away.normalized() if away.length() > 0.05 else move.normalized()
			push = (push + move.normalized() * 0.5).normalized()
			_crop_art.shake(cell, push * float(SWAY_STAGE_AMP[CropArt.stage_of(crop, now)]))
			_sway_last[cell] = _sway_clock
			sway_triggers += 1
	_sway_inside = inside

## C-265: the save as the crops were last drawn ([tilled, crops, wet preview, server time]); redrawing waits until it
## changes or a carrot reaches its next stage (ParcelCropArt.next_change_ms), so a still field costs a comparison.
var _crops_drawn: Array = []
## C-267: the save dictionary last found to match `_crops_drawn`. A save is replaced whole (_adopt; ParcelFarm works on
## copies), never edited in place, so while `farm` is still that dictionary the deep comparison (781 crops: about
## 1.2 ms on the steamdeck, four times a second) is not repeated.
var _farm_matched: Dictionary = {}

func _draw_crops() -> void:
	if farm.is_empty(): return
	var now := server_now()
	if not _crops_drawn.is_empty() and wet_soil_preview == _crops_drawn[2] and now >= int(_crops_drawn[3]) \
			and now < _crop_art.next_change_ms and _matches_drawn():
		return
	var soil := {}
	# C-151: a watered crop's cell is wet; tilled soil with nothing sown, or a crop not watered yet, is dry.
	for key: String in farm.tilled:
		var crop = farm.crops.get(key)
		var wet: bool = crop is Dictionary and not ParcelFarm.is_dry(crop)
		soil[key] = CropArt.WET if wet or wet_soil_preview else CropArt.DRY
	_crop_art.sync(soil, farm.crops, now)
	_crops_drawn = [(farm.tilled as Array).duplicate(true), (farm.crops as Dictionary).duplicate(true), wet_soil_preview, now]
	_farm_matched = farm

## The save's tilled cells and crops are what was last drawn (C-267: the same save dictionary is not compared again).
func _matches_drawn() -> bool:
	if is_same(farm, _farm_matched): return true
	if farm.tilled != _crops_drawn[0] or farm.crops != _crops_drawn[1]: return false
	_farm_matched = farm
	return true

## The bag's items in bar order: the farming items first, then anything else with a name, in the order it came into the
## bag (C-262: ParcelItems.bag_order, as the cottage's bag; a reply's sorted keys no longer move them).
func bag_ids() -> Array:
	return ParcelItems.bag_order(shown_bag()).filter(func(id: String) -> bool: return BAG_ORDER.has(id) or _names.has(id))

## The bag as the bar and the drawer show it: the save's, except while a gathering's reply waits for its drop to show
## (C-236 `common.reward_gate`: the counts roll only as the gain appears), when it is the bag from before.
func shown_bag() -> Dictionary:
	return _held_bag if _held_bag is Dictionary else farm.get("bag", {})

## Quick bar and bag drawer follow the save: counts change as each reply lands.
func _draw_bag() -> void:
	var ids := bag_ids()
	var slots := []
	# C-186 (C-185 §3.1 D, C-185#79): the seed the key sows sits on the Seeds end, not in a middle slot.
	var seed := seed_shown(ids)
	# C-302 (SEN-C-294 R3 / D3): the middle slots hold only the tools and the feeds; produce, materials, other seeds and
	# blueprints stay in the bag (C-228: blueprints on the bag's Blueprints page).
	for id: String in bar_items():
		slots.append({"id": id, "icon": item_icon(id), "title": _names.get(id, id), "quantity": int(shown_bag()[id])})
	# C-644: the bar is redrawn only when what it shows changes. Each setter redraws the whole bar (about 1 ms on a
	# desktop, some 10 on a phone), and most replies (a Water, a Fill) leave the bar as it was.
	if slots != _bar.slots: _bar.slots = slots
	# C-287 (G10): the seed's name and count; without one, the seed last picked (else the carrot's) dimmed, at ×0.
	var seeds_item := {"icon": item_icon(sow_seed if not sow_seed.is_empty() else Guide.SEED)} if seed.is_empty() \
		else {"id": seed, "icon": item_icon(seed), "title": item_name(seed), "quantity": int(shown_bag()[seed])}
	if seeds_item != _bar.seeds_item: _bar.seeds_item = seeds_item
	if _bag == null and phone == null and _energy_layer == null and workshop == null: _bar.visible = not farm.is_empty() and not held
	# C-246: while an object is being gathered the key keeps its tool (`_refresh_key`); a reply does not swap it.
	if not swinging: _keys.tool_icon = _key_badge()
	if _bag != null and _slots != null: _draw_bag_slots(ids)
	# SEN-C-816: a new save redraws the Animals page, unless an animal is in hand or its command is out (that answer does).
	if animals_page != null and is_instance_valid(animals_page) and animals_page.pending.is_empty() and animals_page.lifted.is_empty():
		animals_page.refresh(animals_model())

## C-302 (SEN-C-294 R3 / D3, owner SEN-Q-462): the quick bar's middle slots, at most its slot count: the tools the bag
## holds (the hoe, the pail) first, then the feeds it holds (every livestock rule's feed: carrot, corn, wild herb) in the
## rules' order; when they do not all fit, the feeds fed most recently this visit come first.
func bar_items() -> Array:
	var bag := shown_bag()
	var out := []
	for id: String in tool_items():
		if int(bag.get(id, 0)) > 0 and not out.has(id): out.append(id)
	var feeds := feed_items().filter(func(id: String) -> bool: return int(bag.get(id, 0)) > 0 and not out.has(id))
	if out.size() + feeds.size() > _bar.slot_count:
		var order := feeds.duplicate()
		feeds.sort_custom(func(a: String, b: String) -> bool:
			var ta := int(_fed_at.get(a, -1))
			var tb := int(_fed_at.get(b, -1))
			return ta > tb if ta != tb else order.find(a) < order.find(b))
	for id: String in feeds:
		if out.size() >= _bar.slot_count: break
		out.append(id)
	return out

## C-302: the farming tools, in the bar's order: the hoe (till tool), then the pail.
func tool_items() -> Array:
	return [str(rules.get("till_tool", "")), str(rules.get("watering", {}).get("pail", ""))].filter(func(id: String) -> bool: return not id.is_empty())

## C-302: every livestock building's feed in the rules' order, each once (the coop's carrot, the barn's corn, the pen's herb).
func feed_items() -> Array:
	var out := []
	for rule in rules.get("buildings", {}).values():
		if not rule is Dictionary or not rule.get("livestock") is Dictionary: continue
		var feed := str(rule.livestock.get("feed", ""))
		if not feed.is_empty() and not out.has(feed): out.append(feed)
	return out

## The rules' crop seeds (item id -> true): only the one the key sows shows, on the Seeds end (C-231).
func seed_items() -> Dictionary:
	var out := {}
	for rule in rules.get("crops", {}).values():
		if rule is Dictionary and rule.get("seed") is String: out[rule.seed] = true
	return out

## The rules' building blueprints (item id -> true): kept off the quick bar (C-228).
func blueprint_items() -> Dictionary:
	var out := {}
	for rule in rules.get("buildings", {}).values():
		if rule is Dictionary and rule.get("blueprint") is String: out[rule.blueprint] = true
	return out

## The seed the Seeds end shows (the one the key sows): the seed picked in the bag while the bag holds it (C-231),
## else the first of the rules' crops' seeds the bag holds, else the bag's first seed, else "".
func seed_shown(ids: Array) -> String:
	if sow_seed in ids: return sow_seed
	for crop: Dictionary in rules.get("crops", {}).values():
		if str(crop.get("seed", "")) in ids: return str(crop.seed)
	for id: String in ids:
		if id.begins_with("seed_"): return id
	return ""

## C-292: the hoe's item id (the rules' till tool).
func _hoe_id() -> String:
	return str(rules.get("till_tool", ""))

## C-302 (SEN-C-294 figure 2's table, owner SEN-Q-462 R4): the bag item the key's press uses or uses up, "" for none:
## Till the hoe, Sow the seed it sows, Water and Fill the pail, Feed the feed; Harvest, gathering (its tool is
## no item) and a refused key use none. The quick bar frames the same item in gold.
func key_item() -> String:
	if current.is_empty() or farm.is_empty() or not str(current.get("refusal", "")).is_empty(): return ""
	match str(current.get("verb", "")):
		"till": return _hoe_id()
		"sow":
			var crop: Dictionary = rules.get("crops", {}).get(str(current.get("command", {}).get("crop", "")), {})
			return str(crop.get("seed", ""))
		"water", "fill": return str(rules.get("watering", {}).get("pail", ""))
		"feed": return str(current.get("feed_item", ""))
	return ""

## The key's badge (LOCK-02's top-left disc) is the thing the press uses (C-302: key_item's icon); C-236: the axe at a
## tree or bush, the pick at a rock, the hand at a herb or weed; nothing for Harvest or a refused key.
func _key_badge() -> Texture2D:
	if current.has("kind") and current.get("verb") in ["gather", "clear"]:
		return GatherFx.tool_icon(str(current.kind)) if str(current.get("refusal", "")).is_empty() or swinging else null
	var item := key_item()
	return item_icon(item) if not item.is_empty() else null

## The bag panel's slots follow the save: one per item in the bag's order, then empty ones to fill the rows. C-302 (R2):
## blueprints are on the Blueprints page, not in the slots. SEN-C-641 (C-640 §2.1, §3): the slots show the page
## `bag_page` picks (All: the tools first, then as before; a category: its own items), and there are always as many rows
## as All needs, so changing pages moves neither the panel nor the rows above the slots.
func _draw_bag_slots(ids: Array) -> void:
	var blueprints := blueprint_items()
	ids = ids.filter(func(id: String) -> bool: return not blueprints.has(id))
	var count := BagPages.slot_count(ids.size(), BAG_COLUMNS, BAG_MIN_SLOTS)
	ids = BagPages.page_ids(_bag_cats, ids, bag_page if not bag_page.is_empty() else BagPages.ALL)
	_page_empty = ids.is_empty()
	while _slots.get_child_count() < count:
		var slot := UiBagSlot.new()
		slot.tapped.connect(_on_bag_slot)
		slot.held.connect(open_lock)   # SEN-C-818: a long press on what Jasmine buys
		_slots.add_child(slot)
	while _slots.get_child_count() > count:
		var extra := _slots.get_child(_slots.get_child_count() - 1)
		_slots.remove_child(extra)
		extra.queue_free()
	_bag_slots = {}
	for i in count:
		var slot := _slots.get_child(i) as UiBagSlot
		if i < ids.size():
			var id: String = ids[i]
			slot.name = "Slot_" + id
			slot.item = {"id": id, "icon": item_icon(id), "qty": int(shown_bag()[id])}
			slot.is_new = bag_fresh.has(id)
			# SEN-C-818: the lock pill, and a long press where the item can be locked (the owner's own farm).
			slot.locked = ParcelFarm.locked(farm, id)
			slot.holdable = not visiting and ParcelFarm.lockable(rules, id)
			_bag_slots[id] = slot
		else:
			slot.name = "Slot_%d" % i
			slot.item = {}
			slot.is_new = false
			slot.locked = 0
			slot.holdable = false
			# C-640 §8 ⑥ (V-2230): the ring follows the item; a slot left empty (another page, an item used up) drops it.
			slot.state = UiBagSlot.State.EMPTY
	if not _bag_slots.has(bag_selected): bag_selected = ""
	_show_selected()

## A tap selects an item (its ring, its name under the slots); the same one again clears it.
func _on_bag_slot(id: String) -> void:
	select_bag_item("" if id == bag_selected else id)

func select_bag_item(id: String) -> void:
	bag_selected = id if _bag_slots.has(id) else ""
	# C-231: a crop's seed picked in the bag becomes the one the key sows and the Seeds end shows.
	if not Space.sow_crop(rules, farm, bag_selected).is_empty() and sow_seed != bag_selected:
		sow_seed = bag_selected
		_draw_bag()
		_refresh_key()
	_show_selected()
	if bag_selected != "" and _bag != null: _bag.reveal(_bag_slots[bag_selected])   # C-280: in view as the Eat key shows

func _show_selected() -> void:
	for id: String in _bag_slots:
		(_bag_slots[id] as UiBagSlot).state = UiBagSlot.State.SELECTED if id == bag_selected else UiBagSlot.State.FILLED
	if _picked_name != null:
		# C-224: a dish names its quality (`Carrot Cake · Perfect`).
		var name: String = _names.get(bag_selected, bag_selected)
		var line := Meals.dish_line(bag_selected, name)
		_picked_name.text = "" if bag_selected == "" else "%s ×%d" % [line if line != "" else name,
			int(farm.get("bag", {}).get(bag_selected, 0))]
		# SEN-C-818 (T11): a locked item says so after its count (`Egg ×12 · 5 locked`).
		if bag_selected != "" and ParcelFarm.locked(farm, bag_selected) > 0:
			_picked_name.text = LockCard.COPY.name_locked % [_picked_name.text, ParcelFarm.locked(farm, bag_selected)]
		# SEN-C-775 (R3): a seed or a crop says how much Farming its harvest gives now (`Carrot Seeds ×3 · Mid XP`).
		var tag := Skills.xp_tag(rules, farm, Space.sow_crop(rules, farm, bag_selected) if not rules.get("crops", {}).has(bag_selected) else bag_selected)
		if bag_selected != "" and tag != "": _picked_name.text += " · " + tag
		# SEN-C-641 (C-640 §5): an empty category page says so on the name line (`No fish`); an empty All says nothing.
		if bag_selected == "" and _page_empty: _picked_name.text = str(BagPages.EMPTY.get(bag_page, ""))
	_show_eat()

## An item's icon: the parcel's adapter (ParcelItems, C-59: blueprints show the recipe card), else the main farm's.
func item_icon(id: String) -> Texture2D:
	return KitchenCopy.item_icon(id) if id.begins_with("dish_") else ParcelItems.icon_of(id)

## An item's name as the bag shows it (C-181: the Build key's `Need N more Timber`).
## C-358: the cottage's blueprint page names its materials by the same table (item_names, passed in at its door).
func item_name(id: String) -> String:
	return ParcelItems.display_name(_names, id)

## The bag's item names (id -> name: P0's content table, the parcel's own, the kitchen's dishes), as item_name reads them.
func item_names() -> Dictionary:
	return _names

## A short notice over the scene (C-181: a tap on the Build key while materials are short says why).
func show_notice(text: String) -> void:
	if _toast != null: _toast.show_toast(text, ToastLayer.Severity.INFO)

## A gain (the welcome gift, a harvest, a gather, a pickup; C-185 MS-04 / MS-06, C-186): one float per item rising from
## `from` (screen point of what gave it) and the item's icon flying (UiRewardFly) to where it lands on the quick bar
## (`landing_for`: the slot holding it, else the Bag end), which bumps as it lands. One icon per kind, 60 apart, at
## most five; a float for the same item still up adds to it (`+3 Carrot`); past four lines a kind joins the newest
## line. With the bag or the phone open, or the bar away, nothing flies: the float only, and the Bag end bumps once
## when the bar comes back (land_pending). `pickup`: the egg / milk path, the icon flies at once (MS-05).
## Items without a name or icon in the content table are skipped. `fly` false (C-236): the floats only; `fly_gains` sends
## the icons later, from where the gathered drop reached the player. C-691 (SEN-C-690 R1): each icon chimes `item_pickup`
## as it lands (60 apart, at most five); with nothing flying it chimes once at once. `chime` false: gathering's own
## pickup sound (GatherStage) has already said it.
func announce_gains(gains: Dictionary, from: Vector2, pickup := false, fly := true, first_line := 0, chime := true) -> void:
	last_gains = {}
	var lines := first_line
	var flights := 0
	var newest: UiGainFloat = null
	var on_screen := _bag == null and phone == null and _bar.is_visible_in_tree()
	for id: String in gains:
		var count := int(gains[id])
		if count <= 0 or not _names.has(id): continue
		last_gains[id] = count
	if last_gains.is_empty(): return
	_draw_bag()   # the bar holds the new counts (and a new item's slot) before anything lands on it
	for id: String in last_gains:
		var count: int = last_gains[id]
		var icon := item_icon(id)
		var live: Dictionary = _gain_lines.get(id, {})
		if not live.is_empty() and is_instance_valid(live.line) and (live.line as UiGainFloat).showing():
			live.count = int(live.count) + count
			(live.line as UiGainFloat).text = "+%d %s" % [live.count, _names[id]]
		elif lines >= UiTokens.MOTION_LIMIT_FLOAT_LINES and newest != null:
			newest.text += " · +%d %s" % [count, _names[id]]
		else:
			var line := UiGainFloat.new("+%d %s" % [count, _names[id]], UiGainFloat.Tone.ITEM, icon)
			line.name = "Gain_" + id
			line.theme = UiKit.theme()
			_ui.add_child(line)
			line.play(from - Vector2(0, FLOAT_ABOVE), lines)
			_gain_lines[id] = {"line": line, "count": count}
			newest = line
			lines += 1
		if not fly: continue
		if not on_screen:
			_land_waiting = true
		elif flights < UiTokens.MOTION_LIMIT_REWARD_ICONS:
			var to := landing_for(id)
			var landed := func():
				UiMotion.land(to)
				if chime: Sfx.play(Sfx.PICKUP)
			if UiRewardFly.launch(_ui, from, to, icon, UiRewardFly.stagger_s(flights), landed, pickup) != null:
				flights += 1
	if fly and chime and flights == 0: Sfx.play(Sfx.PICKUP)
	_float_batch = {"ms": Time.get_ticks_msec(), "lines": lines}

## C-683 (C-236's V-832: a tree near the top of the screen sent `+2 Timber` up over the guide bar): where a group of
## `lines` floats starts from instead of `from`, so that its top line, once risen, stays FLOAT_GUIDE_GAP under the guide
## bar's bottom; lower only when needed, `from` itself without the bar. The floats still rise from there as before.
func float_clear_of_guide(from: Vector2, lines: int) -> Vector2:
	if _tip == null or not _tip.is_visible_in_tree() or lines <= 0: return from
	var n := mini(lines, UiTokens.MOTION_LIMIT_FLOAT_LINES)
	var bar_bottom := _tip_box.offset_top + _tip.size.y
	var lowest := bar_bottom + FLOAT_GUIDE_GAP + UiTokens.MOTION_FLOAT_TEXT_RISE + FLOAT_ABOVE \
		+ UiGainFloat.LINE_HEIGHT * n + UiTokens.SPACE_S1 * (n - 1)
	return Vector2(from.x, maxf(from.y, lowest))

## How many item lines announce_gains shows for `gains` (named items only, at most MOTION_LIMIT_FLOAT_LINES).
func float_lines(gains: Dictionary) -> int:
	var n := 0
	for id: String in gains:
		if int(gains[id]) > 0 and _names.has(id): n += 1
	return mini(n, UiTokens.MOTION_LIMIT_FLOAT_LINES)

## C-236: the last gain's icons (`last_gains`) fly from `from` into the quick bar now (MS-05's path, as a pickup).
func fly_gains(from: Vector2) -> void:
	var on_screen := _bag == null and phone == null and _bar.is_visible_in_tree()
	var flights := 0
	for id: String in last_gains:
		if not on_screen:
			_land_waiting = true
			continue
		if flights >= UiTokens.MOTION_LIMIT_REWARD_ICONS: break
		var to := landing_for(id)
		if UiRewardFly.launch(_ui, from, to, item_icon(id), UiRewardFly.stagger_s(flights), func(): UiMotion.land(to), true) != null:
			flights += 1

func _player_screen() -> Vector2:
	if _body != null and _body.has_method("screen_point"): return _body.screen_point(_body.player_position(), 1.9)
	return _ui.size * Vector2(0.5, 0.42)

## Where a command's gain rises from: the harvested cell, the gathered object (C-60), else the player.
func _gain_screen(command: Dictionary) -> Vector2:
	if command.has("cell"):
		var cell = ParcelFarm.parse_key(str(command.cell))
		if cell != null: return _cell_screen(cell)
	if command.has("object") and _body != null and _body.has_method("screen_point"):
		for object: Dictionary in gatherables:
			if object.id == command.object: return _body.screen_point(object.origin, 0.6)
	return _player_screen()

func _cell_screen(cell: Vector2i) -> Vector2:
	if _body != null and _body.has_method("screen_point"): return _body.screen_point(_walk.point(cell), 0.3)
	return _player_screen()

## Opens the bag (UI v3 C-P1–C-P7, C-L4): the modal panel over the scrim; the quick bar slides away (M-16) and comes back
## on close. ✕, a tap on the scrim or Android Back (the host asks close_modal() first) close it. C-302 (SEN-C-294 R2 / D1,
## owner SEN-Q-462): its band has the `Items · Blueprints` tabs (UiPanelTabs) in the tag's place. Items: the bag's items
## in round slots, three to a row (blueprints not among them); a tap on a slot selects it and names it under the slots.
## Blueprints: the blueprint book (the scene's blueprint_page). `tab` "items" / "blueprints" opens that page; "" decides:
## `focus` (the Seeds end, a quick bar slot) opens Items on it, the Bag end opens Blueprints while blueprints that can be
## placed are new to this device's Blueprints page (blueprints_fresh), else Items. SEN-C-641: the Items page opens on
## `page` (BagPages.PAGES), "" decides: Seeds when `focus` is a seed (the Seeds end), else All (C-640 §4).
func open_bag(focus := "", tab := "", page := "") -> void:
	if _bag != null or farm.is_empty(): return
	_bar.cancel_drag()
	close_workshop()   # SEN-C-777: one overlay at a time
	# G-02 (C-185 §3.5): one overlay at a time; the task drop-down folds first.
	close_phone()
	close_energy()
	if drop_down != null: drop_down.fold()
	if tab.is_empty(): tab = TAB_BLUEPRINTS if focus.is_empty() and blueprints_fresh() else TAB_ITEMS
	if tab == TAB_BLUEPRINTS and not _has_blueprint_page(): tab = TAB_ITEMS
	_bag = UiModalPanel.new("Bag", BAG_HERO)
	_bag.name = "BagPanel"
	_bag.close_requested.connect(close_bag)
	_bag.clear_top = maxf(hud_bottom, 0.0)   # SEN-C-665: the Eat key's taller panel off the Energy on a 640 high screen
	if _has_blueprint_page():
		_tabs = UiPanelTabs.new([TAB_ITEMS_TITLE, TAB_BLUEPRINTS_TITLE])
		_tabs.tab_selected.connect(func(i: int): show_bag_tab(TAB_ITEMS if i == 0 else TAB_BLUEPRINTS))
		_bag.set_tabs(_tabs)
	# SEN-C-641 (C-640 §2, §4): the Items page's second row on top of its body, outside the scrolling slots (on a short
	# screen it stays with the band); the Seeds end opens it on Seeds, anything else on All.
	# SEN-C-816 (C-784 §2): animals new in the bag open it on Animals (new blueprints still first, a focus still its page).
	bag_page = page if BagPages.PAGES.has(page) else BagPages.page_for(_bag_cats, focus, animals_new > 0)
	_sub_tabs = UiSubTabs.new(BagPages.PAGES)
	_sub_tabs.selected = BagPages.PAGES.find(bag_page)
	_sub_tabs.bleed = UiModalPanel.SCROLL_BLEED   # SEN-C-816 (V-2958): a scrolling row shows to the panel's edges
	_sub_tabs.tab_selected.connect(func(i: int): show_bag_page(BagPages.PAGES[i]))
	_bag.body.add_child(_sub_tabs)
	_slots = GridContainer.new()
	_slots.name = "BagSlots"
	_slots.columns = BAG_COLUMNS
	_slots.add_theme_constant_override(&"h_separation", int(UiTokens.SIZE_PANEL_SLOT_GAP))
	_slots.add_theme_constant_override(&"v_separation", int(UiTokens.SIZE_PANEL_ROW_GAP))
	_bag.scrolling(_slots)   # C-280: on a short screen the slots scroll; Bag, ✕ and the Eat key stay on it
	_picked_name = UiKit.label("", UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
	_picked_name.name = "PickedName"
	_picked_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bag.body.add_child(_picked_name)
	# C-224: a dish eats from the bag (P0's dish card and bag: `Eat · +N Energy`, greyed `Energy full`).
	_eat = UiCommandButton.new("Eat", UiCommandButton.Kind.PRIMARY, true)
	_eat.name = "Eat"
	_eat.visible = false
	_eat.activated.connect(eat_selected)
	_bag.body.add_child(_eat)
	_ui.add_child(_bag)
	_ui.move_child(_toast, -1)
	bag_selected = ""
	bag_fresh = _take_bag_fresh()   # C-185 P-01: the items new since the bag was last opened carry a dot this time
	_refresh_bag_disc()
	_draw_bag()
	_refresh_tab_dot()
	show_bag_tab(tab)
	if focus != "" and bag_tab == TAB_ITEMS: select_bag_item(focus)
	_bag.open()
	_bag.stagger((_slots.get_children() if animals_page == null else [animals_page]) if bag_tab == TAB_ITEMS \
		else blueprint_page.get("cards") if blueprint_page != null else [])   # M-06
	UiMotion.bar_shown(_bar, false, _bar.position.y)
	_refresh_tip()

## C-302: shows the bag's page `tab` (TAB_ITEMS / TAB_BLUEPRINTS). Items keeps its slots, name line and Eat key; Blueprints
## asks the scene for a fresh blueprint book (its cards as the bag holds them now) and marks these blueprints seen (D1).
func show_bag_tab(tab: String) -> void:
	if _bag == null: return
	if tab == TAB_BLUEPRINTS and not _has_blueprint_page(): tab = TAB_ITEMS
	bag_tab = tab
	var items := tab == TAB_ITEMS
	if _tabs != null: _tabs.selected = 0 if items else 1
	# the second-row tabs (SEN-C-641), the slots' scroll box and the name line
	for part: Control in [_sub_tabs, _bag.scroll_box(), _picked_name]: part.visible = items
	if not items:
		bag_selected = ""
		_show_selected()
	_eat.visible = _eat.visible and items
	_show_animals(items and bag_page == BagPages.ANIMALS)
	if blueprint_page != null:
		blueprint_page.queue_free()
		blueprint_page = null
	if not items:
		blueprint_page = _body.blueprint_page()
		_bag.body.add_child(blueprint_page)
		_mark_blueprints_seen()
	_refresh_tip()

## SEN-C-641 (C-640 §2.1, §4): shows the Items page's `page` (BagPages.PAGES) in this opening: only the slots change
## (All's rows, so the panel, the band and the row stay put), back at their top, fading in as on opening (M-06). The item
## picked stays picked while the page shows it, else it is let go (its name line and Eat key with it).
## SEN-C-816: Animals shows the Animals page in the slots' place (their box's height), the item picked let go.
func show_bag_page(page: String) -> void:
	if _bag == null or _slots == null or not BagPages.PAGES.has(page): return
	bag_page = page
	if _sub_tabs != null: _sub_tabs.selected = BagPages.PAGES.find(page)
	if page == BagPages.ANIMALS:
		bag_selected = ""
		_show_selected()
		_show_animals(true)
		_bag.stagger_items([animals_page])
		return
	_show_animals(false)
	_draw_bag_slots(bag_ids())
	_bag.scroll_to_top()
	if bag_selected != "": _bag.reveal(_bag_slots[bag_selected])
	_bag.stagger_items(_slots.get_children())

func _has_blueprint_page() -> bool:
	return _body != null and _body.has_method("blueprint_page")

## Closes the bag (M-05, input released at once); the quick bar comes back (M-16). C-302 (D5): `fade` (into a placement
## or the arrange mode) fades it out in BAG_FADE_MS instead, the scene taking the screen.
func close_bag(fade := false) -> bool:
	if _bag == null: return false
	close_lock(true)   # SEN-C-818: nothing saved
	var bag := _bag
	if fade and not UiMotion.reduced and bag.is_inside_tree():
		bag.closing = true
		bag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bag.scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bag.frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if blueprint_page != null: blueprint_page.set("closing", true)
		var tw := UiMotion.tween(bag, UiTokens.MOTION_EASING_STANDARD)
		tw.tween_property(bag, "modulate:a", 0.0, UiMotion.secs(BAG_FADE_MS))
		tw.tween_callback(bag.queue_free)
	else:
		bag.close()
	_bag = null
	_tabs = null
	_sub_tabs = null
	bag_page = ""
	_page_empty = false
	blueprint_page = null
	bag_tab = ""
	_slots = null
	_bag_slots = {}
	_picked_name = null
	_eat = null
	bag_selected = ""
	animals_page = null
	_animals_box = null
	_refresh_bag_disc()
	_place_bar()
	if not farm.is_empty() and not held:
		var rest := _bar.position.y
		_bar.position.y = rest + UiMotion.BAR_HIDE_Y
		UiMotion.bar_shown(_bar, true, rest)
	_refresh_tip()
	land_pending()
	return true

func bag_open() -> bool: return _bag != null

# ------------------------------------------------------------------ SEN-C-818 locks
## The lock card for `id` over the open bag (design SEN-C-799 v4 §1): the bag stays open under it, at its page and scroll.
## Lock / Save / Unlock save at once (send_silent); the answer redraws the slots' pills, a toast says what was saved.
func open_lock(id: String) -> void:
	if _bag == null or lock_card != null or visiting or busy or not ParcelFarm.lockable(rules, id): return
	lock_card = LockCard.new(id, item_name(id), item_icon(id), int(farm.get("bag", {}).get(id, 0)), ParcelFarm.locked(farm, id),
		ParcelFarm.lock_max(rules), func(c: Dictionary) -> Dictionary: return await send_silent(c))
	lock_card.saved.connect(func(item: String, count: int): _toast.show_toast(lock_toast(item, count), ToastLayer.Severity.SUCCESS, "",
		0.0, item_icon(item)))
	var card := lock_card
	lock_card.closed.connect(func(): if lock_card == card: lock_card = null)
	_ui.add_child(lock_card)
	_ui.move_child(_toast, -1)

## A saved lock's toast: `Egg ×5 locked`, or `Egg unlocked` for 0 (T9, T10).
func lock_toast(id: String, count: int) -> String:
	return LockCard.COPY.locked_toast % [item_name(id), count] if count > 0 else LockCard.COPY.unlocked_toast % item_name(id)

## Back: the lock card closes with nothing saved (a save out waits for its answer); false when there is none. `now` (the
## bag closing) closes it whatever is out.
func close_lock(now := false) -> bool:
	if lock_card == null or not is_instance_valid(lock_card):
		lock_card = null
		return false
	if now: lock_card.close()
	else: lock_card.back()
	return true

# ------------------------------------------------------------------ SEN-C-777 processing buildings
## A processing building's panel (WorkshopPanel) over the farm, as the bag is: one overlay at a time (the bag, the phone and
## the drop-down close first). Its keys send `process`, `collect_goods` and `craft`; the answer redraws it.
func open_workshop(id: int) -> void:
	if workshop != null or farm.is_empty() or visiting or held: return
	close_bag()
	close_phone()
	close_energy()
	if drop_down != null: drop_down.fold()
	workshop = WorkshopPanel.new(farm, id, server_now)
	workshop.close_requested.connect(close_workshop)
	workshop.command_requested.connect(workshop_command)
	workshop.clear_top = maxf(hud_bottom, 0.0)
	_ui.add_child(workshop)
	_ui.move_child(_toast, -1)
	workshop.open()
	workshop.stagger(workshop.entering())
	UiMotion.bar_shown(_bar, false, _bar.position.y)
	_refresh_tip()

func workshop_open() -> bool: return workshop != null

func close_workshop() -> bool:
	if workshop == null: return false
	workshop.close()
	workshop = null
	# The quick bar back as close_bag brings it (M-16).
	_place_bar()
	if not farm.is_empty() and not held:
		var rest := _bar.position.y
		_bar.position.y = rest + UiMotion.BAR_HIDE_Y
		UiMotion.bar_shown(_bar, true, rest)
	_refresh_tip()
	return true

## Sends a panel's command; what came into the bag rises as floats (collected goods, a crafted tool), what was queued says so.
func workshop_command(command: Dictionary) -> Dictionary:
	if busy: return {}
	if command.type == "process": WorkshopPanel.last_recipe[int(command.building)] = str(command.recipe)
	var result := await send(command, 0.0, false)
	if not result.get("ok", false) or not is_inside_tree(): return result
	var gains: Dictionary = result.get("gains", {})
	if command.type == "process":
		_toast.show_toast(ProcessingCopy.QUEUED % [ParcelItems.name_of(str(command.recipe)), int(command.count)], ToastLayer.Severity.SUCCESS, "", 0.0,
			ParcelItems.icon_of(str(command.recipe)))
	elif not gains.is_empty():
		announce_gains(gains, get_viewport().get_visible_rect().size * Vector2(0.5, 0.35))
	return result

## C-224: the selected dish's Eat key (Meals.eat_state); SEN-C-629: the Coffee's Drink key in its place
## (ParcelCoffee.drink_state); hidden for anything else.
func _show_eat() -> void:
	if _eat == null: return
	var eat := _eat_state(bag_selected)
	_eat.visible = not eat.is_empty()
	if eat.is_empty(): return
	_eat.label = str(eat.text)
	_eat.reason = str(eat.reason)

## What the bag's Eat key does for `id`: a dish's Eat (C-224), the Coffee's Drink (SEN-C-629), else {}.
func _eat_state(id: String) -> Dictionary:
	if id == "": return {}
	var drink := Coffee.drink_state(rules, farm, id, server_now())
	return drink if not drink.is_empty() else Meals.eat_state(rules, farm, id, server_now())

## Eats the selected dish (C-224), or drinks the Coffee (SEN-C-629); the Energy it gives floats up.
func eat_selected() -> void:
	var eat := _eat_state(bag_selected)
	if eat.is_empty() or str(eat.reason) != "" or busy: return
	await send(eat.command)
	_show_selected()

## SEN-C-800: one command whose caller says how it went (the edit mode's Save: above its bar, not in a toast): the store's
## reply replaces the local farm either way, nothing is announced.
func send_silent(command: Dictionary) -> Dictionary:
	busy = true
	var result: Dictionary = await store.send(farm_version, [command])
	busy = false
	if is_inside_tree(): _adopt(result)
	return result

## SEN-C-800: the save read now, a send still out or not (the edit mode's Save with no answer, SEN-C-783 README §4);
## a read save is applied unless older than the one held.
func read_now() -> Dictionary:
	if store == null: return {"ok": false, "code": "NETWORK"}
	var result: Dictionary = await store.read()
	# A send answered meanwhile may have brought a newer save than this read: that one stays.
	if is_inside_tree() and result.get("ok", false) and int(result.get("farm_version", -1)) >= farm_version: _adopt(result)
	return result

## Reads the save again (C-224: back from the cottage, whose commands moved the save on) and applies it. SEN-C-598: the
## phone's record too, which the cottage's phone button may have moved on.
func reload() -> void:
	if store == null: return
	_seen_read = false
	while busy and is_inside_tree(): await get_tree().process_frame
	busy = true
	var result: Dictionary = await store.read()
	busy = false
	if is_inside_tree() and result.get("ok", false): _adopt(result)

func _item_names() -> Dictionary:
	var content := P0Logic.content()
	var names := {}
	for crop: Dictionary in content.get("crops", []):
		names[str(crop.get("id", ""))] = str(crop.get("name", ""))
		names[str(crop.get("seed", ""))] = str(crop.get("seed_name", ""))
	names.merge(content.get("tools", {}).get("names", {}))
	for id: String in content.get("materials", {}):
		names[id] = str(content.materials[id].get("name", ""))
	var wanted := {}
	var gathered_items := []
	for source: Dictionary in _gather.get("sources", {}).values(): gathered_items.append(source.item)
	for id: String in BAG_ORDER + rules.get("welcome_gift", {}).keys() + gathered_items:
		if names.has(id) and not str(names[id]).is_empty(): wanted[id] = names[id]
	for id: String in ParcelItems.NAMES: wanted[id] = ParcelItems.NAMES[id]
	# SEN-C-641 (C-640 §8 ①): the pier's fish, rods and baits and Jasmine's Coffee, which the bag left out for want of a
	# name, by the names the game already gives them (ParcelItems.name_of: P0's content; copy per SEN-C-45).
	var fishing: Dictionary = rules.get("fishing", {})
	var more: Array = fishing.get("fish", {}).keys() + fishing.get("baits", {}).keys()
	for rod in fishing.get("rods", []): if rod is Dictionary: more.append(rod.get("id", ""))
	more.append(rules.get("coffee", {}).get("item", ""))
	for id in more:
		if id is String and not wanted.has(id) and not ParcelItems.name_of(id).is_empty(): wanted[id] = ParcelItems.name_of(id)
	# C-224: the kitchen's dishes, each quality its own bag item (P0's ids: dish_x, dish_x@good, dish_x@perfect).
	for recipe: String in rules.get("kitchen", {}).get("recipes", {}):
		for q in 3: wanted[Kitchen.dish_id(recipe, q)] = KitchenCopy.dish_name(recipe)
	return wanted

## MS-09 (C-185 §3.2, C-W4): the target cell is a white dashed outline (0.92, its inside white 0.10), the danger red
## when the key refuses; a new target's frame fades in over 120 while the old one fades out. Reduced motion keeps this
## cross-fade (C-678: it is the 120 fade already).
func _place_marker(at: Vector3, refused: bool) -> void:
	var tint := UiTokens.COLOR_ACTION_DANGER if refused else Color.WHITE
	var moved := not _marker.position.is_equal_approx(at)
	var alpha := float(_marker_material.get_shader_parameter("alpha"))
	if moved and _marker.visible and _marker_shown and is_inside_tree():
		var old := _marker.duplicate() as MeshInstance3D
		old.name = "TargetCellOld"
		var old_material := _marker_material.duplicate() as ShaderMaterial
		old.material_override = old_material
		add_child(old)
		var out := create_tween()
		out.tween_property(old_material, "shader_parameter/alpha", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
		out.tween_callback(old.queue_free)
		_marker_material.set_shader_parameter("tint", tint)
		_marker_material.set_shader_parameter("alpha", 0.0)
		var fade := create_tween()
		fade.tween_property(_marker_material, "shader_parameter/alpha", 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
	else:
		_marker_material.set_shader_parameter("tint", tint)
		if not (alpha < 1.0 and not moved): _marker_material.set_shader_parameter("alpha", 1.0)
	_marker.position = at
	_marker_shown = true

## C-288 (G06): how high the target frame stands over `cell`'s ground: over the soil block's top on a tilled cell,
## else MARKER_LIFT.
func marker_lift(cell: Vector2i) -> float:
	if _crop_art != null and _crop_art.has_soil(cell): return maxf(MARKER_LIFT, _crop_art.soil_top() + MARKER_CLEARANCE)
	return MARKER_LIFT

func _build_marker() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * _data.cell_m * 0.94
	_marker_material = ShaderMaterial.new()
	_marker_material.shader = MARKER_SHADER
	_marker_material.set_shader_parameter("min_line_px", MARKER_MIN_LINE_PX)
	_marker_material.set_shader_parameter("rim_px", MARKER_RIM_PX)
	_marker_material.set_shader_parameter("alpha", 1.0)
	# Drawn after the other see-through things on the ground (C-288: it reads over them).
	_marker_material.render_priority = 1
	_marker = MeshInstance3D.new()
	_marker.name = "TargetCell"
	_marker.mesh = plane
	_marker.material_override = _marker_material
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.visible = false
	add_child(_marker)

func _build_ui(canvas: CanvasLayer) -> void:
	ui_parts = [["start", Time.get_ticks_usec()]]
	# Over the world and the stick, under the scene's header (Back) and the farming UI.
	_cover = ColorRect.new()
	_cover.name = "LoadingCover"
	_cover.theme = UiKit.theme()
	_cover.color = UiTokens.COLOR_SURFACE
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.add_child(_cover)
	canvas.move_child(_cover, mini(1, canvas.get_child_count() - 1))
	_cover_label = UiKit.label(LOADING, UiTokens.STYLE_BODY_B14)
	_cover_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cover_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cover.add_child(_cover_label)
	ui_parts.append(["cover", Time.get_ticks_usec()])
	# The main farm's world controls (P0Ui._build_bar / _build_fab), on the UI kit theme.
	_ui = Control.new()
	_ui.name = "FarmingUi"
	_ui.theme = UiKit.theme()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_ui)
	# C-287: the guide's arrow over the world (raised over the bottom controls below, under the guide's card).
	pointer = GuidePointer.new()
	_ui.add_child(pointer)
	_bar = UiQuickBar.new(true)   # C-186: Seeds end + 4 frosted slots + Bag end (C-185 §3.1 D)
	_bar.bag_icon = UiArt.bag_end()   # C-211: the coloured bag (C-185 §3.1 D)
	_bar.name = "QuickBar"
	_bar.haptics = OS.has_feature("mobile")
	_bar.visible = false
	_bar.slot_tapped.connect(func(id: String): open_bag(id))
	_bar.ghost_tapped.connect(func(_i: int): open_bag())
	_bar.bag_requested.connect(func(): open_bag())
	_bar.close_requested.connect(close_bag)
	# SEN-C-641 (C-640 §4): the Seeds end opens Items on Seeds (its seed picked); with no seed, on Seeds all the same.
	_bar.seeds_pressed.connect(func():
		var seed := str(_bar.seeds_item.get("id", ""))
		open_bag(seed, TAB_ITEMS if seed.is_empty() else "", BagPages.SEEDS))
	# The bar follows the bag's order and the parcel save keeps no bar layout, so the main farm's long-press drag
	# (swap, Pin, Remove) has nothing to change here: the cells' drag gestures are not passed to the bar (C-74#39).
	# Taps still select, and a swipe up still opens the bag.
	for cell: UiItemCell in _bar.cells():
		for connection: Dictionary in cell.get_signal_connection_list(&"gesture"):
			if (connection.callable as Callable).get_object() == _bar: cell.gesture.disconnect(connection.callable)
		cell.gesture.connect(func(outcome: Dictionary): if outcome.get("kind") == &"swipe_up": open_bag())
	ui_parts.append(["bar", Time.get_ticks_usec()])
	_ui.add_child(_bar)
	ui_parts.append(["bar_in", Time.get_ticks_usec()])
	_keys = UiActionKey.new(true)   # C-186: the clay key (owner Q-285, C-185 §3.7)
	_keys.name = "ActionKey"
	_keys.switch_visible = false   # one action here: no switch key, no radial
	_keys.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_ui.add_child(_keys)
	_key = _keys.key()
	_key.name = "MainKey"
	_key.pressed_down.connect(_on_key)
	_key.released.connect(func(): _key_held = false)   # C-236: hits go on while the key is held
	# C-302 (SEN-C-294 R4): the second action's capsule, left of the main key (placed with it in _place_bar).
	_second = UiSecondAction.new()
	_second.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_second.pressed.connect(_on_second)
	_ui.add_child(_second)
	ui_parts.append(["key", Time.get_ticks_usec()])
	# C-148: the main HUD's Energy chip; the scene puts it in its top bar (it is not under _ui).
	energy_chip = UiEnergyChip.new(true)   # C-186: the clay capsule (C-185 §3.1 A)
	energy_chip.name = "Energy"
	energy_chip.theme = UiKit.theme()
	energy_chip.visible = false
	energy_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	energy_chip.pressed.connect(open_energy_panel)
	# C-107: the task button (C-H3; the scene puts it in its top bar), its drop-down under the bar (C-T1) and the phone
	# button at the right above the action key (C-L3).
	task_button = UiTaskButton.new()
	task_button.name = "Tasks"
	task_button.visible = false
	task_button.pressed.connect(toggle_tasks)
	drop_down = UiTaskDropDown.new()
	drop_down.name = "TaskDropDown"
	drop_down.more_pressed.connect(func(): open_phone(Phone.TASKS_TAB))
	drop_down.folded.connect(_refresh_tip)
	_ui.add_child(drop_down)
	phone_button = UiGlassButton.new(UiArt.sys("phone"))
	phone_button.name = "PhoneButton"
	phone_button.visible = false
	phone_button.pressed.connect(func(): open_phone())
	_ui.add_child(phone_button)
	ui_parts.append(["buttons", Time.get_ticks_usec()])
	_toast = ToastLayer.new()
	_toast.name = "Toast"
	_ui.add_child(_toast)
	_toast.anchor_above(_bar)
	# C-524: the friends' lines (a request arriving, one accepted) show here while the farm is on top.
	var friends: Node = load("res://modules/dynamic_farm/parcel_friends.gd").service()
	if friends != null: friends.push_sink(_toast)
	ui_parts.append(["toast", Time.get_ticks_usec()])
	# Centred under the top bar in a container, which lays the wrapping sentence out at the card's width.
	_tip_box = CenterContainer.new()
	_tip_box.name = "TipRow"
	_tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_ui.add_child(_tip_box)
	_tip = UiTipCard.new()
	_tip.name = "Tip"
	_tip.set_glass()   # C-186: the dark glass guide bar (C-185 §3.1 C)
	_tip.visible = false
	_tip.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_tip.tapped.connect(func():
		_tip_closed = tip_step
		_refresh_tip())
	_tip_box.add_child(_tip)
	# C-287 (V-995): over the key, the bar and the phone button, so none of them hides it; under the card and the toast.
	_ui.move_child(pointer, -1)
	_ui.move_child(_tip_box, -1)
	_ui.move_child(_toast, -1)
	_ui.resized.connect(_place_bar)
	_place_bar.call_deferred()
	if visiting:   # C-391: none of the farm's controls on another player's farm, and no `your farm` on the cover
		_ui.visible = false
		_cover_label.text = ""
		# The scene puts these in its top bar on one's own farm; here they stay under the hidden controls.
		_ui.add_child(energy_chip)
		_ui.add_child(task_button)
	ui_parts.append(["tip", Time.get_ticks_usec()])
	var parts := []
	for i in range(1, ui_parts.size()): parts.append([ui_parts[i][0], int(ui_parts[i][1] - ui_parts[i - 1][1])])
	print("FARM_UI_BUILD ", JSON.stringify({"us": int(ui_parts[-1][1] - ui_parts[0][1]), "parts": parts}))

## Bottom controls as the main farm's (BAR-1, P0Ui._place_controls): the bar at x 12, 24 above the safe bottom; the
## action key 16 from the right, 40 above the bar.
func _place_bar() -> void:
	if not is_inside_tree(): return
	var bottom := UiTokens.SIZE_QUICK_BAR_BOTTOM + _safe_bottom()
	_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_bar.offset_left = UiTokens.SIZE_QUICK_BAR_X
	_bar.offset_right = UiTokens.SIZE_QUICK_BAR_X + UiTokens.SIZE_QUICK_BAR_W
	_bar.offset_bottom = -bottom
	_bar.offset_top = -bottom - UiTokens.SIZE_QUICK_BAR_H
	# C-186: the clay key's bottom 10 above the bar, 8 from the right (C-185 §3.7, the owner's attachment-1820).
	var key_bottom := bottom + UiTokens.SIZE_QUICK_BAR_H + UiTokens.SIZE_CLAY_KEY_ABOVE_BAR
	var group := _keys.get_combined_minimum_size()
	# C-302 (SEN-C-294 figure 2 ⑤): the second action's capsule SECOND_GAP left of the key group, its middle on the main
	# key's (the key's lower 96 of the group); nothing sits bottom-left (LOCK-01, R1: that corner is the stick's).
	var second_w := _second.custom_minimum_size.x
	var second_mid := key_bottom + UiTokens.SIZE_CLAY_KEY_H * 0.5
	_second.offset_right = -UiTokens.SIZE_CLAY_KEY_RIGHT - group.x - SECOND_GAP
	_second.offset_left = _second.offset_right - second_w
	_second.offset_bottom = -second_mid + UiTokens.SIZE_TOUCH_MIN * 0.5
	_second.offset_top = _second.offset_bottom - UiTokens.SIZE_TOUCH_MIN
	_keys.offset_right = -UiTokens.SIZE_CLAY_KEY_RIGHT
	_keys.offset_left = -UiTokens.SIZE_CLAY_KEY_RIGHT - group.x
	_keys.offset_bottom = -key_bottom
	_keys.offset_top = -key_bottom - group.y
	# C-107: the phone button right-aligned 12 (its Ø36 glass, in a 44 hit area) above the action key (C-L3).
	var inset := (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
	var phone_bottom := key_bottom + group.y + PHONE_BUTTON_GAP - inset
	phone_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	phone_button.offset_right = -UiTokens.SIZE_SCREEN_EDGE + inset
	phone_button.offset_left = phone_button.offset_right - UiTokens.SIZE_TOUCH_MIN
	phone_button.offset_bottom = -phone_bottom
	phone_button.offset_top = -phone_bottom - UiTokens.SIZE_TOUCH_MIN
	drop_down.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_place_drop_down()
	if phone != null: _place_phone()

## The guide's card (C-35): the current step's sentence while nothing else holds the screen. A tap closes it until
## the next step; finishing the step moves it on.
## The guide's card (the dark glass guide bar), or null before build_ui: what the visit notice stays under (C-402).
func guide_card() -> Control: return _tip

## SEN-C-542: the scene moved `tip_top` or changed `tip_yield`; the guide's card follows. Before the farm is read the
## first refresh picks them up (refreshing earlier would read the device's seen task before its path is set).
func place_tip() -> void:
	if loaded(): _refresh_tip()

func _refresh_tip() -> void:
	if _tip == null or visiting: return
	# C-190: past every task row on this device, the sheep's feeding is not taught again once their wool was sold.
	var step := "" if unavailable else Guide.step(farm, server_now(), Tasks.done_count(farm, server_now(), _reached()) >= Tasks.TASKS.size())
	# C-287 (V-987): a parcel with no tree or rock to gather (an outer layout from another recipe version) skips that step.
	if step == "gather" and not gatherables.any(func(o: Dictionary) -> bool: return str(o.kind) in TEACH_GATHER):
		step = Guide.step_past_water(farm, server_now())
	var was_visible := _tip.visible
	var changed := step != tip_step
	_aim(step)
	if changed:
		tip_step = step
		if step != _tip_closed: _tip_closed = ""
		if not step.is_empty(): _tip.show_tip(_tip_line(step))
	# C-281: a seed picked in the bag changes the Sow line while the step stays; C-287: the Harvest and gather lines
	# follow the key (walk up to it, then press).
	elif not step.is_empty() and _tip.tip != _tip_line(step): _tip.show_tip(_tip_line(step))
	_tip.visible = not tip_step.is_empty() and tip_step != _tip_closed and not held and _bag == null and phone == null and workshop == null \
		and not (drop_down != null and drop_down.showing) and _energy_layer == null and not tip_yield
	# Under the top bar (the main farm puts its TipCard under the HUD, clear of the key and the bar).
	if _tip.visible: _tip_box.offset_top = tip_top if tip_top >= 0.0 else TIP_TOP + _safe_top()
	# MS-19: a new step slides in from 8 above (160); the bar fades back in (120) when an overlay closes.
	if _tip.visible and (changed or not was_visible): _tip_in(changed and was_visible)
	_place_pointer()

## The guide's sentence for `step`; C-281: Sow names the seed the key sows (the Seeds end's), as the bag names it.
## C-287 (G09): Harvest says to walk up to the ripe crop until the key reads Harvest; (G03) gather names the marked tree
## or rock, what it gives and its Energy, then the key's verb once it reads it.
func _tip_line(step: String) -> String:
	match step:
		"harvest":
			if key_does(step): return Guide.text_for(step, farm, server_now(), "", ParcelFarm.key(target))
			return Guide.harvest_walk_text(farm, server_now(), str(guide_target.get("cell", "")))
		"gather": return _gather_line()
		"sow": return Guide.text_for(step, farm, server_now(), str(_names.get(seed_shown(bag_ids()), "")))
	return Guide.text_for(step, farm, server_now())

## C-287: the key reads the guide's step now: Harvest on a ripe crop (G09), a gathering it can do (G03).
func key_does(step: String) -> bool:
	if current.is_empty() or not str(current.get("refusal", "")).is_empty(): return false
	match step:
		"harvest", "gather": return current.get("verb") == step
	return false

## C-287 (G03): the gather line for the object the key gathers now, else for the marked one (Guide.text without one).
func _gather_line() -> String:
	var press := key_does("gather")
	var index := int(current.get("object", -1)) if press else int(guide_target.get("object", -1))
	if index < 0 or index >= gatherables.size(): return Guide.text("gather")
	var object: Dictionary = gatherables[index]
	var kind := str(object.kind)
	var energy := ParcelFarm.energy_cost(rules, {"type": "gather", "object": object.id})
	return Guide.gather_text(kind, GatherFx.verb(str(GatherFx.OUTER.get(kind, kind))), item_name(str(object.item)),
		int(object.amount), energy, press)

## C-287: picks what the guide marks for `step` (guide_target): the ripe crop nearest the player for Harvest, the ready
## tree or rock nearest the player for gather; one already marked stays while it still fits.
func _aim(step: String) -> void:
	var now := server_now()
	match step:
		"harvest":
			var crops: Dictionary = farm.get("crops", {})
			var cell := str(guide_target.get("cell", ""))
			if crops.has(cell) and Guide.is_ripe(crops[cell], now): return
			var best := ""
			var nearest := INF
			for key: String in crops:
				var at = ParcelFarm.parse_key(key)
				if at == null or not Guide.is_ripe(crops[key], now): continue
				var d := _player.distance_squared_to(_walk.point(at))
				if d < nearest:
					nearest = d
					best = key
			guide_target = {} if best.is_empty() else {"cell": best}
		"gather":
			var index := int(guide_target.get("object", -1))
			if index >= 0 and index < gatherables.size() and Gather.ready_at(_gather, farm, gatherables[index].id, now) == 0: return
			var best := -1
			var nearest := INF
			for i in gatherables.size():
				if not str(gatherables[i].kind) in TEACH_GATHER or Gather.ready_at(_gather, farm, gatherables[i].id, now) > 0: continue
				var d := gap(i)
				if d < nearest:
					nearest = d
					best = i
			guide_target = {} if best < 0 else {"object": best}
		_:
			guide_target = {}

## C-287: the guide's arrow over its target while the card shows and the key does not read the step yet, kept between
## the card and the bottom controls' row (the action key and the capsule beside it; V-995: an arrow waiting at the
## bottom edge stood behind the key). C-302 (SEN-C-294 figure 3 ①, V-991 S3): a step that places a blueprint points at
## the quick bar's Bag end instead, a point on the screen (not in the world): the arrow stands on the Bag end's top.
func _place_pointer() -> void:
	if pointer == null: return
	if _tip.visible and tip_step in Guide.PLACE_STEPS and _bar.is_visible_in_tree():
		var end := _bar.bag_end().get_global_rect()
		var origin_ := _ui.get_global_rect().position
		var tip := Vector2(end.get_center().x, end.position.y + UiTokens.SIZE_QUICK_SLOT_H - UiTokens.SIZE_QUICK_SLOT_SURFACE_H) - origin_
		pointer.point_at(tip, Rect2(Vector2.ZERO, _ui.size))
		return
	if not _tip.visible or guide_target.is_empty() or key_does(tip_step):
		pointer.visible = false
		return
	var spot: Vector3
	if guide_target.has("cell"):
		var at = ParcelFarm.parse_key(str(guide_target.cell))
		if at == null:
			pointer.visible = false
			return
		spot = _walk.point(at) + Vector3(0, POINT_CROP_M, 0)
	else:
		var box: AABB = gatherables[int(guide_target.object)].box
		spot = Vector3(box.get_center().x, box.position.y + minf(box.size.y, POINT_OBJECT_MAX_M) + POINT_OVER_M, box.get_center().z)
	var top := _tip_box.offset_top + _tip.size.y
	var bottom := _ui.size.y - (UiTokens.SIZE_QUICK_BAR_BOTTOM + _safe_bottom() + UiTokens.SIZE_QUICK_BAR_H)
	var origin := _ui.get_global_rect().position
	for control: Control in [_keys, _second]:
		if is_instance_valid(control) and control.is_visible_in_tree():
			bottom = minf(bottom, control.get_global_rect().position.y - origin.y)
	var at_screen: Vector2 = _body.screen_point(spot) if _body != null and _body.has_method("screen_point") else _ui.size * 0.5
	pointer.point_at(at_screen, Rect2(0.0, top, _ui.size.x, maxf(0.0, bottom - top)))

## MS-19: the guide bar comes in — a new step from y −8 (160, after the old one's 120 fade), or a 120 fade back.
## Reduced (C-678): a new step too is just the 120 fade, where the bar stands.
func _tip_in(new_step: bool) -> void:
	if not _tip.is_inside_tree():
		_tip.modulate.a = 1.0
		return
	if UiMotion.reduced: new_step = false
	if _tip.has_meta(&"_tip_tw"):
		var old = _tip.get_meta(&"_tip_tw")
		if old is Tween and (old as Tween).is_valid(): (old as Tween).kill()
	var tw := UiMotion.tween(_tip, UiTokens.MOTION_EASING_STANDARD)
	_tip.modulate.a = 0.0
	if new_step:
		tw.tween_interval(UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
		var rest := _tip_box.offset_top
		tw.tween_callback(func(): _tip_box.offset_top = rest - UiTokens.MOTION_OFFSET_GUIDE_ENTER)
		tw.tween_property(_tip_box, "offset_top", rest, UiMotion.secs(UiTokens.MOTION_DURATION_QUICK_MS))
		tw.parallel().tween_property(_tip, "modulate:a", 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_QUICK_MS))
	else:
		tw.tween_property(_tip, "modulate:a", 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
	_tip.set_meta(&"_tip_tw", tw)

# ------------------------------------------------------------------ Tasks and the phone (C-107)

## The drop-down's rows: up to three ending at the current task (the two before it done), so the next step is in view;
## `More…` opens the phone for the rest. {rows: [{title, state}], done: rows done above the window, start}.
func drop_rows() -> Dictionary:
	var rows := Tasks.rows(farm, server_now(), _reached())
	var done := Tasks.done_count(farm, server_now(), _reached())
	var start := clampi(done - (UiTaskDropDown.MAX_ROWS - 1), 0, maxi(0, rows.size() - UiTaskDropDown.MAX_ROWS))
	var shown := []
	for row: Dictionary in rows.slice(start, start + UiTaskDropDown.MAX_ROWS):
		shown.append({"title": row.title, "key": row.key, "state": UiTaskRow.State.DONE if row.state == "done"
			else UiTaskRow.State.CURRENT if row.state == "current" else UiTaskRow.State.TODO})
	return {"rows": shown, "done": done, "start": start, "more": rows.size() > UiTaskDropDown.MAX_ROWS}

## The task button: drops the rows under the top bar (no scrim, the scene plays on), or folds them.
func toggle_tasks() -> void:
	if drop_down.showing:
		drop_down.fold()
		return
	if farm.is_empty() or held: return
	_open_drop_down()
	_mark_seen()

func _open_drop_down() -> void:
	var view := drop_rows()
	_drop_done = view.done
	_place_drop_down()
	drop_down.open(view.rows, view.more)
	_refresh_tip()

## The drop-down's rows from the bar's left edge, 10 under it (C-T1).
func _place_drop_down() -> void:
	drop_down.offset_left = UiTokens.SIZE_SCREEN_EDGE
	var top := bar_bottom if bar_bottom >= 0.0 else TIP_TOP - UiTokens.SPACE_PAGE + _safe_top()
	drop_down.offset_top = top + DROP_DOWN_GAP

## Opens the phone on `tab` (M-08 from its button; the quick bar slides away, M-16): Tasks, Inbox or Collection.
func open_phone(tab := Phone.TASKS_TAB) -> void:
	if phone != null or farm.is_empty() or held: return
	close_bag()
	close_workshop()
	close_energy()
	drop_down.fold()
	_bar.cancel_drag()
	phone = Phone.new()
	phone.close_requested.connect(close_phone)
	phone.task_pressed.connect(_on_task_pressed)
	_ui.add_child(phone)
	_ui.move_child(_toast, -1)
	phone.refresh(Tasks.rows(farm, server_now(), _reached()), {}, [])
	_place_phone()
	phone.show_tab(tab)
	phone.open()
	_mark_seen()
	UiMotion.bar_shown(_bar, false, _bar.position.y)
	_refresh_tip()

## Closes the phone (M-09, input released at once); the quick bar comes back (M-16). False when it was not open.
func close_phone() -> bool:
	if phone == null: return false
	phone.close()
	phone = null
	_place_bar()
	if not farm.is_empty() and not held and _bag == null:
		var rest := _bar.position.y
		_bar.position.y = rest + UiMotion.BAR_HIDE_Y
		UiMotion.bar_shown(_bar, true, rest)
	_refresh_tip()
	land_pending()
	return true

func phone_open() -> bool: return phone != null

# ---------------------------------------------------------------- C-604: the keyboard (PlayKeys), as taps on the controls
## Space / E: the main key pressed and let go as a finger does (hidden, it takes no press).
func key_press(down: bool) -> void:
	if _key != null: _key.key_press(down)

## 1–5: the quick bar's tile `index` from the left (the Seeds end, then the slots), as tapped.
func key_slot(index: int) -> void:
	if _bar != null: _bar.key_tile(index)

## B: the Bag end as tapped (the bar slides away under the bag): again, the bag closes.
func key_bag() -> void:
	if close_bag(): return
	if _bar != null and _bar.is_visible_in_tree(): _bar.end_button().pressed.emit()

## Tab: the phone button as tapped; again, the phone closes.
func key_phone() -> void:
	if close_phone(): return
	if phone_button != null and phone_button.is_visible_in_tree(): open_phone()

## C-L5: right 14, its bottom 8 above the phone button; on a short screen it may cover the top bar (under its scrim),
## never past the safe top.
func _place_phone() -> void:
	var glass_top := phone_button.position.y + (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
	phone.place(Vector2(_ui.size.x - PHONE_RIGHT, glass_top - PHONE_ABOVE_BUTTON), UiTokens.SIZE_SCREEN_SAFE_INSET + _safe_top())

## The current row tapped in the phone: the phone closes and the guide's tip for it shows again (C-85 ⑧-B), nothing
## more. C-175: a row is a milestone and the tip its next step (Feed a hen may first ask to sow a carrot), so the row
## is matched against the current row, not the tip.
func _on_task_pressed(key: String) -> void:
	close_phone()
	if key == Tasks.current(farm, server_now(), _reached()):
		_tip_closed = ""
		tip_step = ""
		_refresh_tip()

## Buttons follow the save: shown once it is read and nothing holds the screen; a task not yet seen marks both. A step
## done while the drop-down is up plays its finishing beat there, and the rows move on a second later.
func _refresh_tasks() -> void:
	if task_button == null or visiting: return
	var ready := not farm.is_empty() and not held
	task_button.visible = ready
	phone_button.visible = ready
	if not ready: return
	var done := Tasks.done_count(farm, server_now(), _reached())
	# Follows the count both ways: it holds itself up only on Sell an egg (C-175), so a lower count is a reset parcel.
	if done != tasks_reached:
		tasks_reached = done
		_keep_local()
	var current := Tasks.current(farm, server_now(), _reached())
	var fresh := not current.is_empty() and current != _seen()
	task_button.badge = fresh
	phone_button.badge = fresh
	if drop_down.showing and _drop_done >= 0 and done > _drop_done:
		# The finished row is the one that was current in the rows still showing.
		var index := _drop_done - _drop_start()
		_drop_done = done
		drop_down.complete(index, _open_drop_down)
		_mark_seen()
	elif done != _drop_done:
		_drop_done = done
	if phone != null:
		var rows := Tasks.rows(farm, server_now(), _reached())
		if rows != phone.tasks: phone.refresh(rows, {}, [])

## Where the drop-down's showing rows start in the task list (its rows were built from the last count).
func _drop_start() -> int:
	return clampi(_drop_done - (UiTaskDropDown.MAX_ROWS - 1), 0, maxi(0, Tasks.TASKS.size() - UiTaskDropDown.MAX_ROWS))

func _seen() -> String:
	_read_local()
	return seen_task

func _reached() -> int:
	_read_local()
	return tasks_reached

func _read_local() -> void:
	if _seen_read: return
	_seen_read = true
	var local := PhoneSeen.read(phone_seen_path, str(_data.get("block_id", "")))
	seen_task = local.seen
	tasks_reached = local.reached

## The current task has been seen (the drop-down or the phone opened on it): the buttons' dots go.
func _mark_seen() -> void:
	var current := Tasks.current(farm, server_now(), _reached())
	if current.is_empty() or current == _seen(): return
	seen_task = current
	_keep_local()
	task_button.badge = false
	phone_button.badge = false

func _keep_local() -> void:
	PhoneSeen.write(phone_seen_path, str(_data.get("block_id", "")), seen_task, tasks_reached)

## Places a scene button (the house's Build Cottage, C-33) at the left on the action key's baseline, so it never
## covers the quick bar or the key; it keeps its own `custom_minimum_size`.
## Top system inset (status bar, notch) in UI units; 0 on desktop (as P0Ui.safe_top).
func _safe_top() -> float:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0).y

## Bottom system inset (gesture bar) in UI units; 0 on desktop (as P0Ui.safe_bottom).
func _safe_bottom() -> float:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0).w

# ------------------------------------------------------------------ Reward feedback and the bag's new dot (C-186)

## The Energy float joins the item lines of a reply announced this recently (send() announces both at once).
const ENERGY_JOINS_MS := 50
## Which items the bag held when it was last opened, per parcel on this device: an item whose count grew since shows
## C-185 P-01's `badge/unread` dot until the bag is opened again. Local only, never in the save (as PHONE_SEEN_PATH).
## C-358: the cottage's bag reads and writes the same record (BagSeen).
const BAG_SEEN_PATH := BagSeen.PATH
var bag_seen_path := BAG_SEEN_PATH
## Items marked new in the bag open now (id -> true).
var bag_fresh := {}
## Item float lines still up (id -> {line, count}): another gain of the item adds to it (MS-06).
var _gain_lines := {}
## The last reply's item lines (for the Energy line to queue after them).
var _float_batch := {}
## A gain came while nothing could fly (the bag or the phone open): the Bag end bumps when the bar is back.
var _land_waiting := false

## Where an item's flight lands (MS-04): the quick bar's `landing_for` (the slot holding it, the Seeds end for seeds,
## else the Bag end); before the bar has it, the slot holding it, else the Bag end.
func landing_for(id: String) -> Control:
	if _bar.has_method(&"landing_for"):
		var at = _bar.call(&"landing_for", id)
		if at is Control: return at
	var cell := _bar.cell_for(id)
	return cell if cell != null else _bar.bag_end()

## Call when the quick bar comes back (the bag or the phone closed): a gain that could not fly while they were open
## bumps the Bag end once, after the bar's slide back (M-16, 260).
func land_pending() -> void:
	if not _land_waiting or not is_inside_tree(): return
	_land_waiting = false
	var bag := _bar.bag_end()
	get_tree().create_timer(UiMotion.secs(UiTokens.MOTION_DURATION_MODERATE_MS)).timeout.connect(func():
		if is_instance_valid(bag) and bag.is_visible_in_tree(): UiMotion.land(bag))

## C-302 (SEN-C-294 D2 / D1, V-991 S2): the scene's count of blueprints that can be placed now: the Bag end's disc
## (none at 0; it pops when the number changes) and the Blueprints tab's dot.
func set_blueprints_ready(n: int) -> void:
	blueprints_ready = maxi(0, n)
	_refresh_bag_disc()
	_refresh_tab_dot()
	_lower_blueprints_seen()

## V-1178: a blueprint no longer kept leaves the seen record, so getting it again counts as new (D1). SEN-C-776: blueprints
## are kept for good (not used up by building), so this only follows a save that lost one (another device, a reset).
func _lower_blueprints_seen() -> void:
	if farm.is_empty() or _data.is_empty() or not FileAccess.file_exists(blueprints_seen_path): return
	var seen := _blueprints_seen()
	var kept := kept_blueprints()
	var lowered := false
	for id: String in seen.keys():
		if not kept.has(id):
			seen.erase(id)
			lowered = true
	if lowered: _write_blueprints_seen(seen)

## SEN-C-776: the blueprints the farm keeps (from the start or claimed), as their items -> 1.
func kept_blueprints() -> Dictionary:
	var out := {}
	if farm.is_empty(): return out
	for type: String in rules.get("buildings", {}):
		if ParcelFarm.blueprint_owned(rules, farm, type): out[str(rules.buildings[type].blueprint)] = 1
	return out

func _refresh_tab_dot() -> void:
	if _tabs != null: _tabs.set_dot(1, blueprints_ready > 0)

## Which blueprints (item -> count) this device's Blueprints page last showed, per parcel. Local only (as BAG_SEEN_PATH).
const BLUEPRINTS_SEEN_PATH := "user://dynamic_farm_local/blueprints_seen.json"
var blueprints_seen_path := BLUEPRINTS_SEEN_PATH

## C-302 (D1 with V-991 S2): the Bag end opens on Blueprints while blueprints can be placed and the farm keeps a blueprint
## the Blueprints page has not shown here yet (SEN-C-776: kept for good, not bag items); once seen, the same blueprints no
## longer make it the first page.
func blueprints_fresh() -> bool:
	if blueprints_ready <= 0: return false
	var seen := _blueprints_seen()
	for id: String in kept_blueprints():
		if int(seen.get(id, 0)) <= 0: return true
	return false

func _blueprints_seen() -> Dictionary:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(blueprints_seen_path)) if FileAccess.file_exists(blueprints_seen_path) else null
	var seen = raw.get(str(_data.get("block_id", ""))) if raw is Dictionary else null
	return seen if seen is Dictionary else {}

## Records the blueprints the farm keeps now as seen on the Blueprints page.
func _mark_blueprints_seen() -> void:
	_write_blueprints_seen(kept_blueprints())

func _write_blueprints_seen(counts: Dictionary) -> void:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(blueprints_seen_path)) if FileAccess.file_exists(blueprints_seen_path) else null
	var all: Dictionary = raw if raw is Dictionary else {}
	all[str(_data.get("block_id", ""))] = counts
	DirAccess.make_dir_recursive_absolute(blueprints_seen_path.get_base_dir())
	var file := FileAccess.open(blueprints_seen_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(all))
		file.close()

## The items whose count grew since the bag was last opened here, on the farm or in the cottage (BagSeen, C-358: one rule
## and one record for both bags), and records the counts now; the dots stay for this opening.
## SEN-C-816: the bag's animals by kind are in the same record (`animal:coop`), their slots' dots and the landing page.
func _take_bag_fresh() -> Dictionary:
	return BagSeen.take_fresh(bag_seen_path, str(_data.get("block_id", "")), AnimalsPage.seen_counts(farm.get("bag", {}), farm.get("bag_animals", {})))

# ------------------------------------------------------------------ animals in the bag (SEN-C-816)

## SEN-C-816 (C-784 A0): the Bag end's blue disc counts the animal kinds new in the bag with the blueprints that can be
## placed (C-302); none while the bag is open (it has just been seen).
func _refresh_bag_disc() -> void:
	animals_new = 0
	if _bag == null and not farm.is_empty() and not visiting:
		var counts := AnimalsPage.seen_counts({}, farm.get("bag_animals", {}))
		if not counts.is_empty(): animals_new = AnimalsPage.fresh_kinds(BagSeen.peek_fresh(bag_seen_path, str(_data.get("block_id", "")), counts)).size()
	if _bar != null: _bar.blueprints = blueprints_ready + animals_new

## What the Animals page shows for the save now (AnimalsPage.model_of): the bag's animals, this parcel's houses.
func animals_model() -> Dictionary:
	return AnimalsPage.model_of(rules, farm.get("bag_animals", {}), ParcelFarm.buildings_of(farm), not visiting,
		AnimalsPage.fresh_kinds(bag_fresh))

## Shows (`on`) or takes away the Animals page in the item slots' place, as high as their box (All's rows: the panel,
## its band and the tabs stay where they are); the slots' box shows again when it goes.
func _show_animals(on: bool) -> void:
	if _bag == null: return
	if not on:
		if _animals_box != null: _animals_box.queue_free()
		_animals_box = null
		animals_page = null
		_bag.scroll_box().visible = bag_tab == TAB_ITEMS
		return
	if _animals_box == null:
		var h := _bag.scroll_height()   # All's rows, or less where the panel gives way on a short screen
		animals_page = AnimalsPage.new(animals_model(), animal_picture, house_picture)
		animals_page.place_requested.connect(_place_animal)
		animals_page.stow_requested.connect(_stow_animal)
		_animals_box = AnimalsPage.holder(animals_page, h)
		_bag.body.add_child(_animals_box)
		_bag.body.move_child(_animals_box, _bag.scroll_box().get_index() + 1)
	_bag.scroll_box().visible = false
	if _eat != null: _eat.visible = false

## An animal's picture (the scene's BlueprintThumbs), null without the scene.
func animal_picture(look: String) -> Texture2D:
	return _body.animal_picture(look) if _body != null and _body.has_method("animal_picture") else null

## A house's picture (the blueprint book's), null without the scene.
func house_picture(type: String) -> Texture2D:
	return _body.house_picture(type) if _body != null and _body.has_method("house_picture") else null

## C-784 B5: once an animal has been placed or taken back, the new-animal dots have been seen (the items' stay).
func _animals_seen() -> void:
	for id: String in bag_fresh.keys():
		if id.begins_with(AnimalsPage.SEEN_PREFIX): bag_fresh.erase(id)

## The page let an animal of `kind` go on house `building` (C-784 §4): one place_animal; `Chicken placed in Coop`, or
## (a failed send) `Couldn't place. Try again.` with the animal back; a refusal from a changed save says nothing.
func _place_animal(kind: String, building: int) -> void:
	var looks: Array = farm.get("bag_animals", {}).get(kind, [])
	var icon := animal_picture(str(looks[0])) if not looks.is_empty() else null
	await _animal_command({"type": "place_animal", "building": building}, AnimalsPage.placed_line(kind), AnimalsPage.COPY.place_failed, icon)

## The page took one of house `building`'s animals back (C-784 §5): one stow_animal; `Chicken moved to Bag · +1 Egg`
## (what it had laid comes along), or `Couldn't move. Try again.`.
func _stow_animal(building: int) -> void:
	var house := {}
	for b: Dictionary in ParcelFarm.buildings_of(farm):
		if int(b.get("id", 0)) == building: house = b
	var herd: Array = house.get("animals", [])
	var kind := str(house.get("type", ""))
	var icon := animal_picture(str(herd.back())) if not herd.is_empty() else null
	await _animal_command({"type": "stow_animal", "building": building}, "", AnimalsPage.COPY.move_failed, icon, kind)

func _animal_command(command: Dictionary, done: String, failed: String, icon: Texture2D, stowed := "") -> void:
	while busy and is_inside_tree(): await get_tree().process_frame
	if not is_inside_tree(): return
	var result := await send(command, 0.0, false)
	if not is_inside_tree(): return
	var page := animals_page
	var stale: bool = str(result.get("code", "")) in AnimalsPage.STALE_CODES
	if result.get("ok", false):
		var line := done if stowed == "" else AnimalsPage.moved_line(stowed, result.get("gains", {}), item_name)
		_toast.show_toast(line, ToastLayer.Severity.SUCCESS, "", 0.0, icon)
		_animals_seen()
	elif not stale:
		_toast.show_toast(failed, ToastLayer.Severity.REFUSED)
	if page != null and is_instance_valid(page):
		if result.get("ok", false) or stale: page.refresh(animals_model())
		else: page.fail()
