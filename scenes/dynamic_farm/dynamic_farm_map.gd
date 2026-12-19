extends Control
## Dynamic farm map. Its only server write is the C-32 first-home claim (and, in internal test packages,
## giving that home up); no choose_home or old-farm state writes. Internal test packages and the invite-only
## release package (C-98) also open the player's own parcel for farming from "Enter my farm"
## (`sensen/dynamic_farm/own_farm`, C-34 Q-72); everywhere else that button opens the same read-only 3D preview.
## C-115 (C-103#17, replacing C-59's Market and Carpenter buttons): one fixed place pin in San Francisco, farm-dev's
## Washington Square Travel Post (town_entry.gd), opens its place card; Go opens the 3D room (parcel_outpost.tscn) where
## Jasmine (Market) and Scott (Carpenter) trade through the home's parcel save. Like "Enter my farm" it is only in
## packages with `own_farm` (C-59#29): internal test packages and the release package (C-98).
## C-232 (0.4.7): a second fixed place pin, the Aquatic Park pier (TownEntry.pier()), carded and travelled to the same
## way; Go opens the pier (parcel_pier.tscn), where the player fishes into the home's parcel save. One place card at a time.
## C-438 (SEN-C-431, LOCK-19 增补 Q-698): a third, the North Beach Pizzeria (TownEntry.pizzeria()), shown from the rules'
## `pizza.min_level` (1 since SEN-Q-1231: from the start) by the home's save as last read, giving way to Washington Square's pin where they would overlap;
## Go opens parcel_pizzeria.tscn, where the pizzaiolo greets (Work).
## C-110: the map frames the player's home on entry and has a "My home" key; the account chip (Sign in, or the name
## with Sign out behind it) stays at the top right whether or not a parcel is selected.
## The guide (C-35, C-61) gives the next step: in the hint under the top row with nothing selected, on the home's card.
## C-112: farm-dev's camera feel (geo_native_camera.gd) and its round locate key, over the bottom card at the right;
## My home, San Francisco and the locate key fly there. Only buildings are coloured (ParcelMapController.kt).
## C-130: with the server's starter zone on, the map lands there for a player without a home (San Francisco and the
## locate key go there too), marks it with its own native layer and offers claiming only inside it.
## C-128 (0.4.4): a round profile key at the left, level with the locate key, opens the main farm's profile over the
## map, and from it Settings and the dressing room (parcel_profile.gd).
## C-106: the UI v3 look of the owner-approved C-85 page ⑤ (map_ui.gd); states, actions and lines are unchanged.
## C-188 (owner on Q-283, after C-187's design D-437): the player's avatar stands on the map (map_travel.gd) and walks a
## curved route from home to the Washington Square pin on Go, and back home on Enter my farm; an iris closes on the place
## before its scene opens and opens from it on the way back. Preview in 3D keeps its plain cut (C-188#13).
## C-146 (owner 11-25: "移除游客模式, 必须要注册/有账号才能玩"): no guest entry. A package that signs in
## (`sensen/dynamic_farm/account_restore`: the internal and release packages) opens the map only with an account: without
## one the sign-in panel stands over an empty screen with no way past it (no ✕) until the player signs in or signs up;
## signing out puts it back and takes the map and its parcels away.
## C-286 (playtest G01, G04, G08, SEN-C-285): a player without a home lands, the first time the map frames, on one
## claimable starter-zone house (config.json first_home, tools/map/first_home_examples.py) close enough to tell the houses
## apart, with a glowing ring on it (first_home_marker.gd) and a welcome card saying why the game starts in San Francisco;
## a claim the server accepts is celebrated with a card whose primary key enters the farm. The parcel card's cell counts
## say what each kind of cell allows (core: farm and build; extension: walk only).
## C-243 (Google Play: deletion in the app): Settings › Delete account on the profile, over the map or the parcel
## (parcel_profile.gd), deletes the account; the sign-in panel then comes back as after Sign out, saying so
## (ACCOUNT_DELETED). Deleted over the parcel, the parcel goes back to the map, which shows the panel instead of reloading.
## C-293 (owner's 0.4.6 notes ④⑤⑥, SEN-C-277#2): the account chip at the top right is the one way to the profile (the
## round profile key at the bottom left is gone) and Sign out is the last thing in the profile's Settings; the map is
## the first page, so it has no Back key and Android Back asks QUIT_ASK before leaving; the locate key is the same dark
## glass key as My home (LOCK-24: its look only; where it is and what it does are unchanged).
## C-314 (SEN-C-303#3, docs/plans/C-314.md): tilted, every claimed parcel the server sent a C-312 `mini` for stands as a
## miniature of its farm (the C-313 parts) in place of its 3D building; nothing changes flat, nor for parcels nobody owns.
## C-391 (SEN-C-305 §2.3; C-327 D-819 4A, 4B, 4F; the server SEN-C-390): signed in, in a package that enters one's own
## farm, another player's parcel card has `Visit farm` in place of `Preview in 3D`. The server decides on the tap
## (parcel_visit.gd view(): the farm as a visitor sees it): let in, the farm opens read only and joins its room
## (dynamic_farm.gd `visit`); full, the map stays and says `<owner>'s farm is full · try again later`; visits off or a
## block between the two (one answer), `Can't visit this farm right now`, and that card offers `Preview in 3D` for
## VISIT_REFUSED_MS. The key shows • • • while the server answers. Back from a visit the room ended (`The visit has
## ended`) or refused at its door, the map says so once (parcel_visit.gd notice).
## C-432: any other failure (a 404, a timeout, no network) stays on the map and says `Couldn't visit. Try again.`; the
## card keeps Visit farm for another tap.
## C-531 (SEN-C-513, SEN-Q-835 D4): with `sensen/dynamic_farm/age_gate` on (off by default until the second batch), the
## first time the map opens on a phone (a new install or an older one updated) the age page (age_gate.gd, P0's AGE
## without consent) stands over everything (C-718: after the sign-in panel); only its yes / no is kept. Back closes its
## Born in …? card, else leaves the app as on the sign-in panel.
## C-718 (SEN-Q-871 point 6, SEN-C-717 §7 ①): in a package that signs in, the player signs in first and the server's
## answer for the account (ParcelAgeApi.status(), kept since SEN-C-541) is taken before the page: another
## phone of the same account is not asked again. No answer there (a new account; an older server with its voice off) or nothing
## back (no network): the page as before, its yes / no then sent to the server too.
## SEN-C-720: the answer is read and sent on /v1/parcels/age (ParcelAgeApi), kept on the server whether voice is on or
## not; the server asks it before every private message and room channel line. A phone that answered before (or whose
## send did not get there) sends its answer when the server has none, and takes the server's no, in the background as
## the map opens (ParcelAgeApi.sync).
## SEN-C-805 (owner SEN-Q-1233 ①, A): after the farm wipe an old player may move their home once, for free, to a free
## starter-zone house (Claims.repick, from the server). The map asks once a visit as it frames the home (REPICK_TITLE):
## REPICK_GO lets the player pick one as a first home is picked (the free starter-zone houses offer MOVE_KEY),
## REPICK_KEEP declines it for good. The home's card has the same choice while it lasts, and Enter my farm
## asks first (entering the farm keeps the home). The server decides the move and celebrates it as a claim.
## SEN-C-614 (SEN-C-609: one device per account): signed in on another device, Net's card (NetService.session_lost) stands
## over everything; its OK clears the account and takes the scenes over the map away (AppRouter.pop_to_root): the map
## then closes the profile, its dialogs, place cards and a trip under way and puts up the sign-in panel, as after Sign out.
const Api := preload("res://modules/dynamic_farm/map/geo_api.gd")
const Selection := preload("res://modules/dynamic_farm/map/selection_controller.gd")
const CameraInput := preload("res://modules/dynamic_farm/map/geo_native_camera.gd")
const Claims := preload("res://modules/dynamic_farm/map/claim_controller.gd")
const ParcelPlots := preload("res://modules/dynamic_farm/parcel_plots.gd")
## SEN-C-779: item names on the card; loaded when used (it reaches the P0 item tables, which need the autoloads).
const ITEMS_PATH := "res://modules/dynamic_farm/parcel_items.gd"
const ClaimApi := preload("res://modules/dynamic_farm/map/claim_api.gd")
## C-314: the claimed parcels' miniatures on the tilted map (parcel_miniatures.gd).
const Miniatures := preload("res://modules/dynamic_farm/map/parcel_miniatures.gd")
const FakeParcelServer := preload("res://modules/dynamic_farm/map/fake_parcel_server.gd")
const Geo := preload("res://modules/dynamic_farm/map/geo_math.gd")
const CONFIG := "res://modules/dynamic_farm/map/config.json"
const HOST := "res://scenes/dynamic_farm/dynamic_farm_host.tscn"
## The parcel scene HOST opens (dynamic_farm_host.VIEW_SCENE).
const FARM_VIEW := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LoadingLayer := preload("res://modules/ui/loading_overlay.gd")
const ACCOUNT_PANEL := "res://scenes/account/account_panel.gd"
## The 3D space the Washington Square pin opens (C-115).
const ROOM := "res://scenes/dynamic_farm/parcel_outpost.tscn"
const TownEntry := preload("res://scenes/dynamic_farm/town_entry.gd")
const MapTravel := preload("res://scenes/dynamic_farm/map_travel.gd")
const Visit := preload("res://modules/dynamic_farm/parcel_visit.gd")
## C-391: a card the server just answered "can't visit" for offers `Preview in 3D` this long (ms), then Visit farm again.
const VISIT_REFUSED_MS := 60000
## The Washington Square pin's place in the avatar's trips (C-188).
const TOWN := "town"
## C-232: the Aquatic Park pier's pin (town_entry.gd pier()), its 3D space and its place in the trips.
const PIER_ROOM := "res://scenes/dynamic_farm/parcel_pier.tscn"
const PIER := "pier"
## C-438: the North Beach Pizzeria's pin (town_entry.gd pizzeria()), its 3D space and its place in the trips.
const PIZZERIA_ROOM := "res://scenes/dynamic_farm/parcel_pizzeria.tscn"
const PIZZERIA := "pizzeria"
## C-438: the farm level the pizzeria opens at when the rules do not say (`pizza.min_level`, SEN-C-437; owner Q-697).
## SEN-C-753: 1 since LOCK-19's review (SEN-Q-1231): the pizzeria is open from the start.
const PIZZERIA_MIN_LEVEL := 1
const RULES_PATH := "res://assets/farm/data/dynamic_farm.json"
const FriendUi = preload("res://scenes/dynamic_farm/friend_ui.gd")
const FriendsService = preload("res://modules/dynamic_farm/parcel_friends.gd")
const LayoutJob := preload("res://modules/dynamic_farm/farm_layout_job.gd")
const LocalFarmStore := preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RemoteFarmStore := preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
const ParcelFarm := preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelLand := preload("res://modules/dynamic_farm/parcel_land.gd")
const ParcelCoins := preload("res://modules/dynamic_farm/parcel_coins.gd")
const Guide := preload("res://modules/dynamic_farm/parcel_guide.gd")
const FarmWarmup := preload("res://modules/dynamic_farm/farm_warmup.gd")
const AgeGate := preload("res://modules/dynamic_farm/age_gate.gd")
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
const RulesSource := preload("res://modules/dynamic_farm/parcel_rules_source.gd")
## C-718, SEN-C-720: the server's age answer (GET / POST /v1/parcels/age; an older server's voice routes).
const AgeApi := preload("res://modules/dynamic_farm/parcel_age_api.gd")
## C-531: the age page's layer, over the sign-in panel's (account_panel.gd, 70).
const AGE_LAYER := 71
## C-376: the pier's fishing kit, drawn on the map after FarmWarmup (pier_kit_warmup.gd).
const PierKitWarmup := preload("res://scenes/dynamic_farm/pier_kit_warmup.gd")
## SEN-C-856: then an outfit's looks (avatar_fx_warmup.gd), built only while the map is quiet (_kit_warm_idle).
const AvatarFxWarmup := preload("res://modules/avatar/avatar_fx_warmup.gd")
## SEN-C-871: the profile's script, loaded on a loader thread once the map is quiet (profile_warmup.gd): the first tap on
## the account chip found it unloaded and stood 4.4–5.1 s on a phone. No threaded load of the map's runs beside it.
const ProfileWarmup := preload("res://scenes/dynamic_farm/profile_warmup.gd")
## SEN-C-598: the farm's phone button, here and in the spaces the map opens (its save handed under PhoneKey.ARG).
const PhoneKey := preload("res://scenes/dynamic_farm/phone_key.gd")
const LOCAL_SAVE_SETTING := "sensen/dynamic_farm/local_farm_save"
const OCCLUSION_COLOR := "#E7F0DF" # Existing scene BG_COLOR(.906, .941, .875), opaque RGB.
const AREA_REFRESH_SECONDS := 0.8
## The bottom card's line with nothing selected (C-35: the next step in a package that enters one's own farm).
const PICK_PREVIEW := "Choose a parcel to explore in 3D."
const PICK_FIRST := "Tap a building to choose your first home."
const PICK_HOME := "Tap your green parcel, then Enter my farm."
## C-286: player-visible copy, finalised by PM (C-45). The hint while a house is lit; the welcome card; the celebration
## card after a claim; the parcel card's cell counts (core cells farm and build, extension cells only walk).
const PICK_LIT := "Tap the glowing house to make it your first home."
const WELCOME_TITLE := "Welcome to San Francisco"
const WELCOME_LINE := "San Francisco is the first city open for farming."
const WELCOME_GO := "Find my home"
const CLAIMED_TITLE := "Welcome home!"
const CLAIMED_LINE := "This house is yours. Your farm is ready."
const CLAIMED_LATER := "Later"
const CELLS_LINE := "%d farm & build tiles · %d walk-only tiles"
## SEN-C-793 (final plan SEN-C-748 §10 R31; LOCK-24 card lines, SEN-Q-1231): the most land this parcel can open (its
## cap: ParcelLand.cap, the server's landCap), with no comparison; copy finalised by PM (SEN-C-793#22, C-45).
const LAND_LINE := "Land up to %d tiles"
## The first framing for a player without a home: on the lit house at this zoom, where single houses read clearly;
## config.json first_home.zoom overrides (clamped to the camera's 13–21). Parcels can be picked from minzoom (16).
const FIRST_HOME_ZOOM := 18.0
const FirstHomeMarker := preload("res://scenes/dynamic_farm/first_home_marker.gd")
## Camera zoom when the map moves to the player's home (C-110); the parcel and its address labels show from 18.
const HOME_ZOOM := 18.0
const MY_HOME := "My home"
## The Washington Square pin stays above this fraction of the screen's height while its card is open (C-115).
const PIN_CLEAR_OF_CARD := 0.55
## The locate key: farm-dev's MapLocateButton (LOCK-24) in its place over the bottom card, drawn since C-293 as My home
## is (the owner's ⑥ on SEN-C-277#2): the dark glass disc with the white v3 locate glyph. It flies back to the player's
## home, or to the dataset's area without one.
const LOCATE_GAP := 12.0
## The account glyph on the signed-out chip's `Sign in`.
const PROFILE_ICON := "res://assets/ui/icons/lucide/user-round.svg"
## How long a profile tap waits for the saved outfit's parts at most (C-135), in seconds; then the profile opens all the
## same and its figure may show late or stay blank. 5 s: a cold start's load took ~3 s on the phone (C-133), and a
## stuck loader must not keep the profile and Settings out of reach. Overridden by the project setting below.
const PROFILE_WAIT_SECONDS := 5.0
const PROFILE_WAIT_SETTING := "sensen/dynamic_farm/profile_outfit_wait_seconds"
## SEN-C-879: the longest a build's first start keeps its loading layer up for the profile's script (_hold_for_profile),
## in ms: a phone's load there took 3.0–3.3 s (vivo S10), beside the parcel's warm-up up to 6 s; a load that never ends
## lets the map show all the same, and a tap then waits for it with the chip held.
const PROFILE_HOLD_MS := 15000
## SEN-C-880: the longest a tap waits for the profile's script still loading on the loader's thread (_open_profile), in
## ms: a phone's load took up to 6 s beside the parcel's warm-up (V-3160). A load that never ends gives the chip back
## then, the profile not opened (taking the load would stand the map still until it ends); the next tap waits again.
const PROFILE_LOAD_WAIT_MS := 15000
## SEN-C-879: frames in a row this short (ms) before the profile's script loads behind the sign-in panel.
const PROFILE_CALM_FRAMES := 3
const PROFILE_CALM_MS := 50
const SIGNED_IN_NO_NAME := "Signed in"
## C-293: Android Back on the map, the first page, asks before leaving the game (new copy, for PM to settle under C-45).
const QUIT_ASK := "Quit game?"
const QUIT_KEY := "Quit"
## The saved account was kept because the server could not confirm it (5xx, rate limit or no network).
const ACCOUNT_KEPT := "Can't reach the server. You're still signed in."
## The sign-in panel's line after Settings › Delete account (C-243).
const ACCOUNT_DELETED := "Your account has been deleted."
## UI v3 (C-106, C-85 ⑤ as approved in Q-124): the pieces, the board's copy and the art.
const MapUi := preload("res://scenes/dynamic_farm/map_ui.gd")
const CITY := "San Francisco"
const CITY_ICON := "res://assets/ui/icons/lucide/compass.svg"
const HOME_ICON := "res://assets/ui/icons/lucide/house.svg"
const ALERT_ICON := "res://assets/ui/icons/lucide/circle-alert.svg"
## The signed-in chip's avatar: the avatar photo of the saved look (SEN-C-322, AvatarPhoto); the existing player portrait
## (the board's stand-in, C-85 README §5) only until the first photo exists.
const AVATAR_IMAGE := "res://assets/ui/kit_images/player_portrait.png"
const ACCOUNT_AVATAR_LEFT := 4.0  # C-85 ⑤ .acct padding-left
const ACCOUNT_MAX_W := 160.0      # a long name cuts with … and leaves the city chip its room
const TOP_INSET := 28.0           # the map's top edge before C-106, kept as the least inset
const CREDIT_H := 24.0
const BUSY_DOTS := "• • •"
const PARCEL_TAG := "Parcel"
const HOME_TAG := "Your home"
const NOT_CLAIMED := "Not claimed"
## SEN-C-721: while the player's home is still being read (the map asks again by itself after a failure) and once it
## failed Claims.NOTICE_AFTER times in a row (on the load-failure card, with Retry).
const LOADING_HOME := "Loading your home…"
const HOME_FAILED := "Could not load your home."
const CLAIM_ASK := "Claim this parcel?"
const CLAIM_NOTE := "You can only have one home."
const CLAIMING := "Claiming…"
## SEN-C-779 (LOCK-24 per SEN-Q-1231: the parcel card's lines): a bought parcel's line on its card, the buy key and its
## dialog, the line's collect key, giving a bought parcel up. English first drafts; PM finalises them per SEN-C-45.
const PLOT_LINE := "Your %s farm · %s"
const BUY_KEY := "Buy as %s farm"
const BUY_LEVEL := "Farm Lv%d needed"
const BUY_ASK := "Buy as your %s farm?"
const BUY_PRICE := "%d tiles · %s"
const BUY_LINE := "%s · %d %s a day"
const COLLECT_KEY := "Collect %d %s"
const COLLECT_WAIT := "Next batch in %s"
const COLLECTED := "+%d %s"
const PLOT_GIVE_UP := "Give up this farm"
const PLOT_GIVE_UP_ASK := "Give up your %s farm?"
const PLOT_GIVE_UP_NOTE := "Crops are lost."
const PLOT_GIVE_UP_KEY := "Give up"
const NOT_NOW := "Not now"
## SEN-C-805: the one free re-pick after the farm wipe: the question, the home card's key while it lasts, the hint and
## keys while choosing, the move's confirm; finalised by PM per SEN-C-45 (LOCK-23) in SEN-C-805#6.
const REPICK_TITLE := "Move your home?"
const REPICK_LINE := "Free, one time only."
const REPICK_GO := "Move home"
const REPICK_KEEP := "Stay here"
const PICK_NEW := "Tap a house to move there."
const MOVE_KEY := "Move here"
const MOVE_ASK := "Move here?"
const MOVE_NOTE := "Only once."
const PREVIEW_NOTE := "Explore and walk. Farming actions come later."
const READY_TO_PREVIEW := "Ready to preview this farm."
const CHOOSE_PREVIEW := "Choose a parcel to preview."
## Development stand-in for the C-31 server, shared by map visits in one run.
static var _fake_server: RefCounted
var _selector: Node
var _claims: Node
var _minis: Node
var _camera: Control
var _bridge: MapBridge
var _hud: Control
var _top: VBoxContainer
var _city: Button
var _hint: PanelContainer
## The hint line (map progress, the next step); `_preview_note` the preview package's second line.
var _message: Label
var _preview_note: Label
## The card's owner line ("Your home", "Claimed by …", "Not claimed", …).
var _details: Label
var _card: Control
var _card_hero: TextureRect
var _card_tag: UiTagPill
var _card_name: Label
var _card_cells: Label
var _card_land: Label
var _owner_row: HBoxContainer
var _owner_dot: Panel
var _guide: Label
var _error_card: PanelContainer
var _error_line: Label
var _claim_toast: PanelContainer
var _claim_note: Label
var _open: Button
var _claim: Button
## C-391: `Visit farm` on another player's parcel; the parcel whose visit the server is answering (""); the view it let
## in, until its farm opens; parcels it refused (id → msec).
var _visit_key: Button
var _visit_asking := ""
var _visit_view := {}
var _visit_refused := {}
var _toasts: ToastLayer
## Tests: the visit's server answer (parcel_visit.gd `request`: (path) -> {ok, status, json}); unset, the server's.
var visit_request := Callable()
var _confirm: Control
## SEN-C-805: the re-pick's question, its move confirm and the home card's key (REPICK_GO / REPICK_KEEP).
var _repick_dialog: Control
var _move_confirm: Control
var _repick_key: Button
## Asked once a map visit and account (SEN-C-870: the next account signed in on the same map is asked too); Enter my
## farm asked it (and enters once the home is kept).
var _repick_asked := false
var _repick_then_enter := false
## SEN-C-779: the buy key and its dialog (made for the offer it shows), the line's collect key, giving a bought parcel up.
var _buy_key: Button
var _buy_dialog: Control
var _collect_key: Button
var _collecting := ""
var _plot_give_up: Button
var _plot_give_up_dialog: Control
var _enter: Button
var _reselect: Button
var _account_button: Button # The account chip: the name, "Sign in", or • • • while checking
var _avatar: Control
var _account_styled := false
## The account chip's width for its text (at most ACCOUNT_MAX_W), before the coins take their room (SEN-C-623).
var _account_w := 0.0
## SEN-C-623 (design SEN-C-622 图 1, owner SEN-Q-971, LOCK-06): the farm's coins capsule on the top row between the city
## chip and the account chip, with a home only (none before the first one is claimed), following the save's replies.
var _coins: ParcelCoins.Capsule
## The QUIT_ASK dialog (C-293).
var _quit_confirm: Control
var _account_toast: PanelContainer
## C-524: the friends' unread dot on the account chip's avatar.
var _unread_dot: Control
var _account_note: Label
var _home: Button
var _locate: Button
## SEN-C-598: the phone button (phone_key.gd) on the home's save as last read.
var phone_key: Control
var _bottom: VBoxContainer
var _entry: Control # The Washington Square pin and its place card (TownEntry).
var _pier: Control # C-232: the Aquatic Park pier's pin and card (TownEntry.pier()).
var _pizza: Control # C-438: the North Beach Pizzeria's pin and card (TownEntry.pizzeria()).
## The avatar and its trips (C-188, map_travel.gd); the parcel card hidden while a trip has taken it away; the farm read
## for Enter my farm, opened once the iris has closed on home; a farm read whose trip was cancelled (Back), not opened;
## the place whose scene is open (the iris opens from it on the way back); the scene a trip preloads (T-02).
var _travel: Control
var _travel_card := false
var _farm_waiting := {}
var _drop_farm := false
var _inside := ""
var _preloading := ""
## C-289: the parcel's own scene (FARM_VIEW) on the loader's threads since Enter, and once taken, held until back here.
var _view_loading := false
## C-300: the parcel's scene is to load once the layout's scripts are in (farm_layout_job.warm), never alongside them.
var _view_queued := false
var _farm_view: PackedScene
## C-300: the parcel whose layout this map started ahead (_lay_out_ahead) until the host has it, else {}.
var _ahead_farm := {}
## The profile and the pages opened from it, over the map (parcel_profile.gd), else null.
var _profile: Control
## A tap on the account chip waiting for the saved outfit's parts to load (C-133); the chip is held meanwhile.
var _profile_waiting := false
## The most a profile tap waits for the outfit (PROFILE_WAIT_SECONDS).
var profile_wait_seconds := float(ProjectSettings.get_setting(PROFILE_WAIT_SETTING, PROFILE_WAIT_SECONDS))
## The most a build's first start holds the map for the profile's script (PROFILE_HOLD_MS; tests set their own).
var profile_hold_ms := PROFILE_HOLD_MS
## The most a tap waits for the profile's script still loading (PROFILE_LOAD_WAIT_MS; tests set their own).
var profile_load_wait_ms := PROFILE_LOAD_WAIT_MS
## SEN-C-880: Android Back while a tap waits for the profile (_profile_waiting) called it off.
var _profile_called_off := false
## SEN-C-879: the profile's script may load before the map is made (a build's first start: _hold_for_profile).
var _profile_ahead := false
## The home's parcel save as last read or seen (the guide's line) and the parcel it belongs to; read again after
## a visit to the parcel.
var home_farm := {}
var _farm_parcel := ""
var _farm_fresh := false
## Server time minus this device's clock at the home's last read (C-264).
var _farm_clock_offset_ms := 0
var _farm_reading := false
## SEN-C-873: the home's save moved while a read of it was out (a buy, a give-up): read it again once that read is back.
var _farm_again := false
## SEN-C-721: a failed read of the home's save (the coins, the guide's line) is asked again by itself, as the home is
## (Claims.retry_seconds); failures in a row.
var _farm_retry: Timer
var _farm_failures := 0
var _area_timer: Timer
var _area_generation := -1
var _retry: Button
var _choices: VBoxContainer
var _candidate_ids: Array[String] = []
var _entering := "" # Parcel whose load was started from "Enter my farm".
var _framed := false
var _leaving := false
var _opening := false
var _suspended := false
var _presentation_epoch := 0
## C-451: the longest presentation JSON on one line, under Android's 1024-byte log entry with its prefix.
const PRESENTATION_LINE_BYTES := 960
## C-451: a covered map writes its presentation line again this long after, once the 3D scene has settled.
var _presentation_settle_s := 2.0
var _last_presentation: Dictionary = {}
var _surface_opaque_requested := false
var _restoring := false # Reloading the saved account before the first ownership read.
var _framed_home := "" # Parcel the camera was moved to automatically; "" until the home is framed.
var _gated := false # The sign-in panel stands over the map: no account yet (C-146).
var _player_moved := false # The player moved the camera since the last account change.
## C-286: the lit house's ring, the welcome card (shown once per map visit without a home) and the celebration card.
var _marker: Control
var _welcome: Control
var _welcomed := false
var _celebration: Control
## C-531: the age page (P0AccAge) while it is up, else null.
var _age_page: Control
## C-718 tests: the age answer's server (a ParcelAgeApi with its `request` set); null: the signed-in account's.
var age_api: RefCounted

## SEN-C-687 (owner SEN-Q-1076 "改为方案C"): the dynamic farm draws its own primary (UiPalette), on before anything of
## the package is built and off again when the map goes (P0 and a test after this map keep P0's).
func _enter_tree() -> void:
	UiPalette.use_dynamic_farm(true)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_warm_outfit()
	var net := get_node_or_null("/root/Net")
	if net != null and net.has_signal("replaced_confirmed"): net.replaced_confirmed.connect(_on_replaced)
	# The isolated build must set this BEFORE Net's autoload _ready, not from this scene.
	if not bool(ProjectSettings.get_setting("sensen/network/online_qa", false)):
		_set_hint("Use the isolated Dynamic Farm preview build."); return
	var parser := JSON.new()
	if not FileAccess.file_exists(CONFIG) or parser.parse(FileAccess.get_file_as_string(CONFIG)) != OK or not parser.data is Dictionary:
		_set_hint("This preview service is not configured."); return
	var token := FileAccess.get_file_as_string("res://mapbox_token.txt").strip_edges() if FileAccess.file_exists("res://mapbox_token.txt") else ""
	# SEN-C-884: the platform's native map (Android's GodotMap plugin, iOS's MapUnderlay); none on the desktop.
	var bridge := MapBridgeFactory.make() if not token.is_empty() else null
	if bridge == null:
		_set_hint("This preview needs the Android parcel map."); return
	MapUsage.restore()   # Map data's `Share anonymous map usage` off stays off after a restart (C-272)
	_bridge = bridge
	_bridge.set_godot_surface_opaque(false) # A fresh map scene always requests the transparent mode.
	# C-750: the server's rules kept by an earlier run are used from here on (else the package's own).
	RulesSource.start()
	# SEN-C-871: the profile's script, on a loader thread once the map is quiet and loads nothing of its own; SEN-C-879: a
	# build's first start, before the map is made (_profile_ahead).
	ProfileWarmup.start(self, _profile_warm_idle)
	# C-146: no account, no map. Nothing of the map (native view, parcels, claims) is created before the player is signed
	# in. Then the age page (C-531) unless this phone or, C-718, the server already has this account's answer.
	if not await signed_in_first(): return
	sync_rules()
	if not await age_first(): return
	if not await _hold_for_profile(): return
	_camera = CameraInput.new(); add_child(_camera); move_child(_camera, 0)
	_camera.user_moved.connect(func(): _player_moved = true)
	_selector = Selection.new(); _selector.config = parser.data; _selector.bridge = _bridge
	var api := Api.new(); add_child(api); _selector.api = api; add_child(_selector)
	_selector.changed.connect(_render)
	_claims = Claims.new(); _claims.bridge = _bridge; _claims.api = _claim_api()
	_claims.examples = first_home_examples(parser.data)
	_claims.claimed.connect(_celebrate)
	_claims.reselect = bool(ProjectSettings.get_setting("sensen/dynamic_farm/reselect", false))
	_claims.changed.connect(_render); add_child(_claims)
	_minis = Miniatures.new(); _minis.api = api; _minis.bridge = _bridge; _minis.selector = _selector
	_minis.configure(parser.data); add_child(_minis)
	_selector.candidates_found.connect(_show_candidates)
	_selector.farm_ready.connect(_open_host)
	_camera.tapped.connect(_on_map_tap)
	_camera.camera_changed.connect(func(): _selector.camera_changed(_camera.zoom))
	_camera.camera_changed.connect(func(): _area_timer.start(AREA_REFRESH_SECONDS))
	_camera.setup_map(_bridge, token)
	_selector.activate()
	_start_claims()
	# C-352: the parcel's shaders compile while the map shows, not when a farm first opens (an install's first entry).
	FarmWarmup.start()
	# C-376: then the pier's fishing kit (packages with the pier), drawn only while the map is quiet (_kit_warm_idle).
	if _own_farm_entry():
		var kit_warm := PierKitWarmup.start(self, _kit_warm_idle)
		if kit_warm != null: _camera.camera_changed.connect(kit_warm.touched)
	# SEN-C-856: then an outfit's effects, after the kit, also only while the map is quiet.
	var fx_warm := AvatarFxWarmup.start(self, _kit_warm_idle)
	if fx_warm != null: _camera.camera_changed.connect(fx_warm.touched)

## C-376: the pier's kit warm-up may draw (under GLES3 a step builds its program in its own frame): the map shows with
## nothing opening, travelling or over it.
func _kit_warm_idle() -> bool:
	return not _suspended and not _gated and not _opening and not _traveling() and _profile == null

## SEN-C-871: the profile's script may load on a loader thread (profile_warmup.gd): the map is quiet and none of its own
## threaded loads is under way (a trip's scene, the parcel's, the layout's scripts). SEN-C-879: once the map is made and
## the parcel's warm-up too (FarmWarmup.parcel_pending()), as before; at once for a tap waiting for it (_open_profile);
## before the map is made on a build's first start (_profile_ahead): the sign-in panel or the loading layer up, the map
## loading no script of its own meanwhile (profile_warmup.gd: a script the main thread loads waits for all of the
## profile's).
func _profile_warm_idle() -> bool:
	if _suspended or _opening or _traveling() or _profile != null or not _preloading.is_empty() or _view_loading: return false
	if _view_queued or LayoutJob.warming(): return false
	return _profile_ahead or _profile_waiting or (_camera != null and not _gated and not FarmWarmup.parcel_pending())

## SEN-C-879: the first start of this build (a new install, cleared data, an update: ProfileWarmup.first_start()) loads the
## profile's script before the map is made: from the sign-in panel's first frames (_sign_in_gate), else here behind a
## loading layer (the owner on C-871#63: “第一次可以增加loading时间”), PROFILE_HOLD_MS at most; so a tap on the account
## chip as soon as the map shows opens the profile at once. On a phone's first run the parcel's warm-up compiles as the map
## shows: the script's load beside it took up to 6 s, after it 9–10 s in (V-3160). Here, before the map and its warm-up
## start, the layer stood 3.0 s after an update from 0.4.13 (vivo S10); after a new install the script was in behind the
## sign-in panel. Later starts show the map as before. False if the map went meanwhile.
func _hold_for_profile() -> bool:
	if not ProfileWarmup.pending() or not ProfileWarmup.first_start():
		_profile_ahead = false
		return true
	_profile_ahead = true
	var cover := LoadingLayer.new()
	cover.name = "ProfileHold"
	cover.english = true
	add_child(cover)
	var start := Time.get_ticks_msec()
	while is_inside_tree() and ProfileWarmup.pending() and Time.get_ticks_msec() - start < profile_hold_ms:
		await get_tree().process_frame
	print("PROFILE_HOLD ", JSON.stringify({"ms": Time.get_ticks_msec() - start, "kept": ProfileWarmup.kept != null}))
	cover.queue_free()
	_profile_ahead = false   # not in yet (PROFILE_HOLD_MS): it waits for the map and its parcel's warm-up, as later starts
	return is_inside_tree()

## SEN-C-879: on a build's first start, the profile's script behind the sign-in panel once its first frames are drawn and
## the frames have settled (PROFILE_CALM_FRAMES under PROFILE_CALM_MS in a row): those load the panel's own scripts and
## fonts, and started beside them the sign-in panel stood 2.2 s on a phone. A player who signs in before it is in waits
## for the rest under _hold_for_profile's layer (or, loading a script meanwhile, on the frame it loads it).
## SEN-C-880: only before the map is made (_hold_for_profile then lets it go): the sign-in panel again after Sign out
## left _profile_ahead set, the profile's script loading beside the parcel's warm-up.
func _profile_behind_panel(panel: Node) -> void:
	if _camera != null or not ProfileWarmup.pending() or not ProfileWarmup.first_start(): return
	var calm := 0
	var last := Time.get_ticks_msec()
	while calm < PROFILE_CALM_FRAMES and is_instance_valid(panel) and panel.is_inside_tree() and is_inside_tree():
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		calm = calm + 1 if now - last < PROFILE_CALM_MS else 0
		last = now
	if is_inside_tree() and is_instance_valid(panel) and panel.is_inside_tree(): _profile_ahead = true

## Isolated test builds skip Net's boot. Internal and release packages reload the saved account token
## (`sensen/dynamic_farm/account_restore`); there is no guest sign-in any more (C-146).
## Only an explicit 401 drops the saved account (Net._resume_account); a server error, rate limit or lost network
## keeps it and the top panel says so (C-110).
func _start_claims() -> void:
	if _restoring: return
	var net := get_node_or_null("/root/Net")
	if net != null and not _fake_claims():
		_restoring = true; _render()
		await net.dynamic_farm_sign_in(_account_restore())
		_restoring = false
		_sync_guest()
	if is_inside_tree() and not _suspended and not _gated: _claims.start()
	if is_inside_tree(): _render()

func _account_restore() -> bool:
	return bool(ProjectSettings.get_setting("sensen/dynamic_farm/account_restore", false))

## C-146: a package that signs in (account_restore, with Net and the real server) needs an account for the map.
func account_required() -> bool:
	return get_node_or_null("/root/Net") != null and not _fake_claims() and _account_restore()

## C-531: the age page until it is answered, the first time on this phone (AgeGate.needs_asking); the map's own keys
## are hidden meanwhile. Only the yes / no is kept. True once answered (or not asked); false if the map left meanwhile.
## C-718: signed in, the server's answer for the account first (_age_from_server); the page only without one.
func age_first() -> bool:
	var api := _age_api()
	if not AgeGate.needs_asking():
		if api != null: _sync_age(api)   # SEN-C-720: not waited for
		return true
	if api != null:
		var from_server := await _age_from_server(api)
		if not is_inside_tree(): return false
		if from_server: return true
	_hud.hide()
	var layer := CanvasLayer.new()
	layer.name = "AgeLayer"
	layer.layer = AGE_LAYER
	var page := AgeGate.page()
	_age_page = page
	layer.add_child(page)
	add_child(layer)
	var ok: bool = await page.agreed
	AgeGate.keep(ok)
	_age_page = null
	layer.queue_free()
	if api != null: _send_age(api, ok)
	if not is_inside_tree(): return false
	_hud.show()
	return true

## C-718: the server the age answer is read from and sent to: the signed-in account's (null when not signed in, in a
## package without Net or with fake claims), or the tests' age_api.
func _age_api() -> RefCounted:
	if age_api != null: return age_api
	var net := get_node_or_null("/root/Net")
	if net == null or _fake_claims() or net.get("account") == null or not net.account.signed_in(): return null
	return AgeApi.new(net.client) if net.get("client") is ApiClient else null

## C-718 (SEN-Q-871 point 6): the server's answer for this account, kept on this phone (AgeGate.adopt). False when the
## server has none (a new account), refuses or nothing came back (no network): the page is asked.
func _age_from_server(api: RefCounted) -> bool:
	_restoring = true; _render()
	var got = await api.status()
	_restoring = false
	if is_inside_tree(): _render()
	if not (got is Dictionary) or not (got.get("age_ok") is bool): return false
	AgeGate.adopt(got.age_ok)
	return true

## C-718: the page's answer to the server too, so another phone of this account is not asked and (SEN-C-720) the
## server lets this account chat; not waited for. If it does not get there, the next launch sends it (_sync_age), and so
## does a chat the server refused with AGE_GATE (ParcelAgeApi.sync_signed_in).
func _send_age(api: RefCounted, ok: bool) -> void:
	await api.age(ok)

## SEN-C-720: answered on this phone: the server's answer taken (a no holds here too), or this phone's sent when the
## server has none (answered before SEN-C-720 with voice off, or a send that did not get there). Not waited for.
func _sync_age(api: RefCounted) -> void:
	await AgeApi.sync(api)

## Entry (C-146): the saved account, else the sign-in panel until the player signs in or signs up. True once signed in
## (or when the package needs no account); false if the map left meanwhile.
func signed_in_first() -> bool:
	if not account_required(): return true
	var net := get_node("/root/Net")
	_restoring = true; _render()
	var signed_in: bool = await net.dynamic_farm_sign_in(true)
	_restoring = false
	if not is_inside_tree(): return false
	_render()
	if signed_in: return true
	return await _sign_in_gate()

## The sign-in panel with no ✕ (AccountPanel.set_gate) over the map's empty screen; the map's own keys are hidden. It closes
## only once signed in (sign-up signs in too).
func _sign_in_gate(notice := "") -> bool:
	_gated = true
	_hud.hide()
	if _camera != null: _camera.input_enabled = false
	# the v3 look (C-85 ④), in English (C-144)
	var panel: CanvasLayer = load(ACCOUNT_PANEL).open(self, "sign_in", "", true, true, notice)
	panel.set_gate(true)
	_profile_behind_panel(panel)
	var signed_in: bool = await panel.closed
	_gated = false
	if not is_inside_tree(): return false
	_hud.show()
	_render()
	return signed_in

## Without an account the player is this installation's guest (or signed out): no give-up entry (Q-156).
func _sync_guest() -> void:
	var net := get_node_or_null("/root/Net")
	if _claims != null and net != null and not _fake_claims(): _claims.guest = not net.account.signed_in()
	# SEN-C-322: signed in (or restored): the avatar photo's server copy catches up (nothing is sent with the switch off).
	var photo := AvatarPhoto.service()
	if photo != null and net != null and net.account.signed_in(): photo.sync()

## SEN-C-322: a new avatar photo (an outfit saved, or the account's photo taken from the server) in the account chip;
## null (none any more): the stand-in portrait.
func _show_photo(texture: Texture2D) -> void:
	var face := _avatar.get_node_or_null("Face") as TextureRect if _avatar != null else null
	if face != null: face.texture = texture if texture != null else load(AVATAR_IMAGE)

func _own_farm_entry() -> bool:
	return bool(ProjectSettings.get_setting("sensen/dynamic_farm/own_farm", false))

## C-750: once signed in, the server's rules table if its version is not the one in use (ParcelRulesSource.sync); not
## waited for: until it comes, and if it never does, the rules in use (the package's, or the last kept) hold. Once per map
## opening (the rules are the same for every account: signing in again on the map asks nothing more).
func sync_rules() -> void:
	var net := get_node_or_null("/root/Net")
	if net == null or _fake_claims() or not (net.get("client") is ApiClient): return
	if await RulesSource.sync(net.client): print("dynamic farm rules from the server: ", RulesSource.version().left(12))

func _fake_claims() -> bool:
	return bool(ProjectSettings.get_setting("sensen/dynamic_farm/fake_claims", false))

## Claims carry the configured release (config.json dataset_version), the same one the map and farms use.
func _claim_api() -> RefCounted:
	var dataset := str(_selector.config.get("dataset_version", ""))
	if _fake_claims():
		if _fake_server == null: _fake_server = FakeParcelServer.new()
		_fake_server.dataset = dataset
		return ClaimApi.new(_fake_server.client(str(ProjectSettings.get_setting("sensen/dynamic_farm/fake_player", "fake-a"))), dataset)
	var net := get_node_or_null("/root/Net")
	return ClaimApi.new(net.client if net != null else null, dataset)

## The v3 map UI (C-106, after the owner-approved C-85 page ⑤, D-201 / Q-124): a top row of glass keys (the city chip,
## the account chip; no Back since C-293), one hint capsule under it, the parcel card at the bottom and two glass keys on
## its right (locate, My home above it). The states, actions and lines are the ones the map had; only where they are
## drawn changed (map_ui.gd).
func _build_ui() -> void:
	_hud = Control.new(); _hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE; _hud.theme = MapUi.theme(); add_child(_hud)
	var safe := _safe_margins()
	_top = VBoxContainer.new(); _top.name = "Top"; _top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_top.offset_left = UiTokens.SIZE_SCREEN_EDGE - (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
	_top.offset_right = -UiTokens.SIZE_SCREEN_EDGE; _top.offset_top = maxf(TOP_INSET, safe.y + UiTokens.SIZE_SCREEN_SAFE_INSET)
	_top.add_theme_constant_override("separation", int(UiTokens.SPACE_S4)); _hud.add_child(_top)
	var row := HBoxContainer.new(); row.name = "TopRow"; row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", int(UiTokens.SPACE_S3)); _top.add_child(row)
	_city = MapUi.glass_pill(CITY, load(CITY_ICON)); _city.name = "City"; _city.pressed.connect(_reset_area.bind(true))
	row.add_child(_city)
	var spacer := Control.new(); spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(spacer)
	_coins = ParcelCoins.Capsule.new(true); _coins.allowed = false; row.add_child(_coins)
	_coins.visibility_changed.connect(_fit_account); _coins.resized.connect(_fit_account); _hud.resized.connect(_fit_account)
	_account_button = MapUi.glass_pill("Sign in"); _account_button.name = "Account"
	# SEN-C-623: the … always shows on a cut name (plain TRIM_ELLIPSIS adds it only with 6 letters left before it, and
	# beside the coins on a 360 screen a long name keeps about 5).
	_account_button.clip_text = true; _account_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS_FORCE
	_account_button.pressed.connect(_account_action); row.add_child(_account_button)
	var photo := AvatarPhoto.service()
	_avatar = MapUi.avatar(photo.texture if photo != null and photo.texture != null else load(AVATAR_IMAGE)); _avatar.name = "Avatar"
	if photo != null: photo.changed.connect(_show_photo)
	_avatar.position = Vector2(ACCOUNT_AVATAR_LEFT, (UiTokens.SIZE_TOUCH_MIN - MapUi.AVATAR) * 0.5); _account_button.add_child(_avatar)
	# C-524 (SEN-Q-835 R3, D-1388 1A): the friends' unread dot at the avatar's top right while it shows; no key is added.
	var dot: Control = FriendUi.Dot.new(FriendsService.service(), func(): return _avatar.visible and _account_signed_in())
	dot.position = _avatar.position + Vector2(MapUi.AVATAR - dot.size.x * 0.5 - 2.0, -dot.size.y * 0.5 + 2.0)
	_account_button.add_child(dot)
	_unread_dot = dot
	# The saved account was kept although the server could not confirm it (C-110): an amber toast with Retry.
	_account_toast = PanelContainer.new(); _account_toast.name = "AccountKept"; _account_toast.hide()
	_account_toast.add_theme_stylebox_override("panel", MapUi.toast_box(UiTokens.COLOR_AMBER)); _top.add_child(_account_toast)
	var kept := HBoxContainer.new(); kept.add_theme_constant_override("separation", int(UiTokens.SPACE_S4)); _account_toast.add_child(kept)
	_account_note = MapUi.wrap(MapUi.label(ACCOUNT_KEPT, UiTokens.STYLE_TYPE_CAPTION)); _account_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_account_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; kept.add_child(_account_note)
	var kept_retry := MapUi.command("Retry", UiTokens.BUTTON_CMD_SECONDARY, true); kept_retry.name = "AccountRetry"
	kept_retry.size_flags_horizontal = Control.SIZE_SHRINK_END; kept_retry.custom_minimum_size.x = 72
	kept_retry.pressed.connect(_retry_map); kept.add_child(kept_retry)
	# One line for where to go next or what the map is doing; it replaces the old top panel's status line and the bottom
	# card's empty-state line, which said the same thing twice with no home (C-88#5).
	_hint = PanelContainer.new(); _hint.name = "Hint"; _hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hint.add_theme_stylebox_override("panel", MapUi.hint_box()); _top.add_child(_hint)
	var lines := VBoxContainer.new(); lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation", 0); _hint.add_child(lines)
	_message = MapUi.wrap(MapUi.label("Loading dynamic farm map…", UiTokens.STYLE_TYPE_LABEL_ON_DARK))
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; lines.add_child(_message)
	# Only the preview package still cannot farm; one that enters one's own farm drops the line (C-35).
	if not _own_farm_entry():
		_preview_note = MapUi.wrap(MapUi.label(PREVIEW_NOTE, UiTokens.STYLE_TYPE_CAPTION_ON_DARK, UiTokens.COLOR_TEXT_ON_DARK_MUTED))
		_preview_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; lines.add_child(_preview_note)
	# SEN-C-823: a wrapping label in the shrunk capsule has no width of its own; without its line width the first
	# "Loading dynamic farm map…" (up until the map first renders) stood one letter per line.
	_set_hint(_message.text)
	_bottom = VBoxContainer.new(); _bottom.name = "Bottom"; _bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE); _bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bottom.offset_left = UiTokens.SIZE_SCREEN_EDGE; _bottom.offset_right = -UiTokens.SIZE_SCREEN_EDGE
	_bottom.offset_bottom = -maxf(UiTokens.SPACE_S2, safe.w)
	_bottom.add_theme_constant_override("separation", int(UiTokens.SPACE_S4)); _hud.add_child(_bottom)
	# Claiming… on glass while the claim is sent (the card steps aside), a claim or give-up failure on white with a red bar.
	_claim_toast = PanelContainer.new(); _claim_toast.name = "ClaimToast"; _claim_toast.hide()
	_claim_toast.size_flags_horizontal = Control.SIZE_SHRINK_CENTER; _bottom.add_child(_claim_toast)
	_claim_note = MapUi.wrap(MapUi.label("", UiTokens.STYLE_TYPE_CAPTION)); _claim_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_claim_toast.add_child(_claim_note)
	# A map or parcel read that failed: the line and Retry on a white card, as the board's load-failure state.
	_error_card = PanelContainer.new(); _error_card.name = "LoadFailed"; _error_card.hide()
	_error_card.add_theme_stylebox_override("panel", MapUi.card_box(UiTokens.SPACE_S6)); _bottom.add_child(_error_card)
	var failed := VBoxContainer.new(); failed.alignment = BoxContainer.ALIGNMENT_CENTER
	failed.add_theme_constant_override("separation", int(UiTokens.SPACE_S4)); _error_card.add_child(failed)
	var alert := UiKit.icon(load(ALERT_ICON), 24); alert.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	alert.modulate = UiTokens.COLOR_AMBER; failed.add_child(alert)
	_error_line = MapUi.wrap(MapUi.label("", UiTokens.STYLE_TYPE_BODY_BOLD)); _error_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	failed.add_child(_error_line)
	_retry = MapUi.command("Retry", UiTokens.BUTTON_CMD_SECONDARY, true); _retry.name = "Retry"
	_retry.size_flags_horizontal = Control.SIZE_SHRINK_CENTER; _retry.custom_minimum_size.x = 88
	_retry.pressed.connect(_retry_map); _retry.disabled = true; failed.add_child(_retry)
	_build_card()
	var credits := HBoxContainer.new(); credits.name = "Credits"; credits.mouse_filter = Control.MOUSE_FILTER_IGNORE
	credits.add_theme_constant_override("separation", int(UiTokens.SPACE_S3)); _bottom.add_child(credits)
	for item in [["© Mapbox", "https://www.mapbox.com/about/maps/"], ["© OpenStreetMap", "https://www.openstreetmap.org/copyright"]]:
		var credit := MapUi.link(item[0], UiTokens.COLOR_TEXT_SECONDARY); credit.custom_minimum_size.y = CREDIT_H
		credit.add_theme_font_size_override("font_size", MapUi.theme().get_font_size("font_size", UiTokens.STYLE_TYPE_MICRO))
		credit.pressed.connect(ExternalLink.open.bind(item[1])); credits.add_child(credit)
	# r8 fills buildings DataSF lacks from OpenStreetMap (C-113): ODbL asks for "© OpenStreetMap contributors" on the map.
	# The longer line wraps beside the two links instead of widening the row past a portrait screen.
	var data := MapUi.wrap(MapUi.label("Parcels: DataSF · PDDL / CC0 · Buildings: DataSF, © OpenStreetMap contributors · ODbL",
		UiTokens.STYLE_TYPE_MICRO, UiTokens.COLOR_TEXT_SECONDARY))
	data.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	data.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; data.custom_minimum_size.y = CREDIT_H; credits.add_child(data)
	# Side keys over the card: the locate key (C-112, LOCK-24) at the right with My home (C-110) above it, both dark glass
	# (C-293). Market and Carpenter are in the Washington Square room now (C-115).
	_locate = UiGlassButton.new(UiArt.sys("locate")); _locate.name = "MapLocate"; _locate.tooltip_text = "Locate"
	_locate.disabled = true; _locate.pressed.connect(_locate_player); _hud.add_child(_locate)
	_home = UiGlassButton.new(UiArt.sys("home")); _home.name = "MyHome"; _home.tooltip_text = MY_HOME
	_home.hide(); _home.pressed.connect(_go_home); _hud.add_child(_home)
	# SEN-C-598 (design SEN-C-597 D-1630 frames 1, 2): the farm's phone button at the farm's height, in the side keys'
	# column, 8 over them when a raised card lifts them higher; its tip under the top row, as the toasts.
	phone_key = PhoneKey.new(); phone_key.map_tips = true; phone_key.yield_top = side_keys_top; phone_key.hide()
	_hud.add_child(phone_key)
	phone_key.place_tip(_top.offset_top, [_top])
	_entry = TownEntry.new(); _entry.visible = false; _hud.add_child(_entry); _hud.move_child(_entry, 0)
	_entry.go_requested.connect(_open_town)
	_entry.card_changed.connect(func(open: bool): _on_entry_card(open, _entry))
	_pier = TownEntry.pier(); _pier.visible = false; _hud.add_child(_pier); _hud.move_child(_pier, 0)
	_pier.go_requested.connect(_open_pier)
	_pier.card_changed.connect(func(open: bool): _on_entry_card(open, _pier))
	_pizza = TownEntry.pizzeria(); _pizza.visible = false; _pizza.yields_to = _entry; _hud.add_child(_pizza); _hud.move_child(_pizza, 0)
	_pizza.go_requested.connect(_open_pizzeria)
	_pizza.card_changed.connect(func(open: bool): _on_entry_card(open, _pizza))
	# Over the pins, under the panels and keys; its iris over everything (added last below).
	_travel = MapTravel.new(); _hud.add_child(_travel); _hud.move_child(_travel, 3)   # over the three pins (C-232, C-438)
	_travel.fade_in.assign([_top])
	_travel.closed.connect(_travel_closed)
	_travel.cancelled.connect(_travel_cancelled)
	_travel.card_gone.connect(_travel_card_gone)
	_travel.settled.connect(_render)
	_confirm = _dialog("ClaimConfirm", CLAIM_ASK, CLAIM_NOTE, UiArt.hero("parcel"),
		[["Claim", UiTokens.BUTTON_CMD_PRIMARY, _claim_selection], ["Cancel", UiTokens.BUTTON_CMD_SECONDARY, _cancel_claim]], _cancel_claim)
	_move_confirm = _dialog("MoveConfirm", MOVE_ASK, MOVE_NOTE, UiArt.hero("home"),
		[["Move", UiTokens.BUTTON_CMD_PRIMARY, _claim_selection], ["Cancel", UiTokens.BUTTON_CMD_SECONDARY, _cancel_claim]], _cancel_claim)
	_repick_dialog = _dialog("Repick", REPICK_TITLE, REPICK_LINE, UiArt.hero("home"),
		[[REPICK_GO, UiTokens.BUTTON_CMD_PRIMARY, _start_repick], [REPICK_KEEP, UiTokens.BUTTON_CMD_SECONDARY, _keep_home]], _close_repick)
	_quit_confirm = _dialog("QuitConfirm", QUIT_ASK, "", null,
		[[QUIT_KEY, UiTokens.BUTTON_CMD_PRIMARY, _quit], ["Cancel", UiTokens.BUTTON_CMD_SECONDARY, _cancel_quit]], _cancel_quit)
	_welcome = _dialog("Welcome", WELCOME_TITLE, WELCOME_LINE, UiArt.hero("parcel"),
		[[WELCOME_GO, UiTokens.BUTTON_CMD_PRIMARY, _close_welcome]], _close_welcome)
	_celebration = _dialog("HomeClaimed", CLAIMED_TITLE, CLAIMED_LINE, UiArt.hero("home"),
		[["Enter my farm", UiTokens.BUTTON_CMD_PRIMARY, _enter_from_celebration], [CLAIMED_LATER, UiTokens.BUTTON_CMD_SECONDARY, _close_celebration]],
		_close_celebration)
	# Under the place pins and the panels: added last and moved to the bottom of the HUD.
	_marker = FirstHomeMarker.new(); _hud.add_child(_marker); _hud.move_child(_marker, 0)
	# C-391: the visit's answers (full, can't visit, ended). C-402 (SEN-C-327 D-819 4B, 4F; C-391#58): the dark glass pill
	# under the top bar and its lines, one line, clear of the bottom card and its flag.
	_toasts = ToastLayer.new(); _toasts.name = "Toasts"; _toasts.theme = UiKit.theme(); _hud.add_child(_toasts)
	var friends := FriendsService.service()   # C-524: the friends' lines show here while the map is on top
	if friends != null: friends.push_sink(_toasts)
	_toasts.anchor_pill(_top.offset_top, [_top])
	# SEN-C-542 (D-1453 2F): a voice team invitation's card under the map's top bar (the scene row is not on the map).
	var team: Node = load("res://modules/dynamic_farm/parcel_voice_team.gd").service()
	if team != null:
		var invites := Control.new()
		invites.name = "VoiceInvites"
		invites.theme = UiKit.theme()
		invites.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		invites.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hud.add_child(invites)
		var top_bar := _top
		team.push_host(invites, func() -> float: return top_bar.get_rect().end.y + UiTokens.SPACE_S4 if is_instance_valid(top_bar) else 88.0)
	_hud.add_child(_travel.make_iris())
	_area_timer = Timer.new(); _area_timer.one_shot = true; _area_timer.timeout.connect(_refresh_area); add_child(_area_timer)
	_farm_retry = Timer.new(); _farm_retry.name = "FarmRetry"; _farm_retry.one_shot = true
	_farm_retry.timeout.connect(func(): _farm_fresh = false; _render()); add_child(_farm_retry)
	for node in [_bottom, _hud]: node.item_rect_changed.connect(_place_locate)
	_hud.resized.connect(_place_locate)
	_home.visibility_changed.connect(_place_locate)
	_render_account()

## The parcel card (C-85 ⑤ A / C): the band with the hero and its tag, the address, the cell counts, whose it is, the
## guide's next step at home, the overlapping parcels to pick from, and the actions the map had.
func _build_card() -> void:
	_card = Control.new(); _card.name = "Card"; _card.hide(); _card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bottom.add_child(_card)
	var box := PanelContainer.new(); box.name = "Surface"; box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_STOP; box.add_theme_stylebox_override("panel", MapUi.card_box()); _card.add_child(box)
	box.minimum_size_changed.connect(func(): _card.custom_minimum_size.y = box.get_combined_minimum_size().y)
	_card.add_child(MapUi.band())
	_card_hero = UiKit.icon(UiArt.hero("parcel"), MapUi.HERO); _card_hero.name = "Hero"
	_card_hero.position = Vector2(UiTokens.SPACE_S5, -MapUi.HERO * 0.5); _card.add_child(_card_hero)
	_card_tag = UiTagPill.new(PARCEL_TAG); _card_tag.name = "Tag"
	_card_tag.position = Vector2(MapUi.TAG_LEFT, (MapUi.BAND_H - UiTokens.SIZE_TAG_H) * 0.5); _card.add_child(_card_tag)
	var column := VBoxContainer.new(); column.add_theme_constant_override("separation", int(UiTokens.SPACE_S2)); box.add_child(column)
	_card_name = MapUi.wrap(MapUi.label("", UiTokens.STYLE_TYPE_HEADLINE)); _card_name.name = "Name"; column.add_child(_card_name)
	_card_cells = MapUi.wrap(MapUi.label("", UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_MUTED)); _card_cells.name = "Cells"; column.add_child(_card_cells)
	_card_land = MapUi.wrap(MapUi.label("", UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_MUTED)); _card_land.name = "Land"; column.add_child(_card_land)
	_owner_row = HBoxContainer.new(); _owner_row.name = "Owner"; _owner_row.add_theme_constant_override("separation", int(UiTokens.SPACE_S3))
	column.add_child(_owner_row)
	_owner_dot = MapUi.dot(); _owner_dot.name = "Dot"; _owner_row.add_child(_owner_dot)
	_details = MapUi.wrap(MapUi.label("", UiTokens.STYLE_TYPE_LABEL)); _details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_owner_row.add_child(_details)
	_guide = MapUi.wrap(MapUi.label("", UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)); _guide.name = "Guide"
	column.add_child(_guide)
	_choices = VBoxContainer.new(); _choices.name = "Choices"; _choices.hide()
	_choices.add_theme_constant_override("separation", 1); column.add_child(_choices)
	var actions := VBoxContainer.new(); actions.add_theme_constant_override("separation", int(UiTokens.SPACE_S4))
	column.add_child(_gap(UiTokens.SPACE_S4)); column.add_child(actions)
	_claim = MapUi.command("Make this my first home", UiTokens.BUTTON_CMD_PRIMARY); _claim.name = "MakeHome"
	MapUi.set_icon(_claim, load(HOME_ICON), 18); _claim.hide(); _claim.pressed.connect(_ask_claim); actions.add_child(_claim)
	_enter = MapUi.command("Enter my farm", UiTokens.BUTTON_CMD_PRIMARY); _enter.name = "EnterFarm"
	_enter.hide(); _enter.pressed.connect(_enter_farm); actions.add_child(_enter)
	_visit_key = MapUi.command(Visit.VISIT_FARM, UiTokens.BUTTON_CMD_PRIMARY); _visit_key.name = "VisitFarm"
	_visit_key.hide(); _visit_key.pressed.connect(_visit); actions.add_child(_visit_key)
	_open = MapUi.command("Preview in 3D", UiTokens.BUTTON_CMD_SECONDARY); _open.name = "Preview"
	_open.disabled = true; _open.pressed.connect(_preview); actions.add_child(_open)
	_reselect = MapUi.link("Give up and choose again", UiTokens.COLOR_ACTION_DANGER); _reselect.name = "GiveUp"
	_reselect.hide(); _reselect.pressed.connect(_abandon); actions.add_child(_reselect)
	_buy_key = MapUi.command("", UiTokens.BUTTON_CMD_PRIMARY); _buy_key.name = "BuyPlot"
	_buy_key.hide(); _buy_key.pressed.connect(_ask_buy); actions.add_child(_buy_key)
	actions.move_child(_buy_key, 0)
	_collect_key = MapUi.command("", UiTokens.BUTTON_CMD_SECONDARY); _collect_key.name = "CollectLine"
	_collect_key.hide(); _collect_key.pressed.connect(_collect_line); actions.add_child(_collect_key)
	_plot_give_up = MapUi.link(PLOT_GIVE_UP, UiTokens.COLOR_ACTION_DANGER); _plot_give_up.name = "GiveUpPlot"
	_plot_give_up.hide(); _plot_give_up.pressed.connect(_ask_plot_give_up); actions.add_child(_plot_give_up)
	_repick_key = MapUi.link(REPICK_GO, UiPalette.primary()); _repick_key.name = "Repick"
	_repick_key.hide(); _repick_key.pressed.connect(_repick_pressed); actions.add_child(_repick_key)

static func _gap(height: float) -> Control:
	var gap := Control.new(); gap.custom_minimum_size.y = height; gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap

## A centred confirm dialog over a modal scrim (the claim confirm of ⑤ B, the quit confirm of C-293): an optional
## hero over the top edge, the question, an optional second line and full-width keys. A scrim tap is `cancel`.
func _dialog(node_name: String, title: String, line: String, hero: Texture2D, keys: Array, cancel: Callable) -> Control:
	var overlay := Control.new(); overlay.name = node_name; overlay.hide()
	# Over the place pins' names (UiMapDestination.NAME_Z, drawn over every disc) and their cards (z 2), so the Aquatic
	# Park name no longer prints over a dialog's keys (C-256); the travel iris (z 3, added later) still covers it.
	overlay.z_index = UiMapDestination.NAME_Z + 2
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); _hud.add_child(overlay)
	var scrim := ColorRect.new(); scrim.name = "Scrim"; scrim.color = UiTokens.COLOR_SCRIM_MODAL
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
			scrim.accept_event(); cancel.call())
	overlay.add_child(scrim)
	var center := CenterContainer.new(); center.name = "Center"; center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE; overlay.add_child(center)
	var frame := Control.new(); frame.name = "Panel"; frame.custom_minimum_size.x = MapUi.DIALOG_W; center.add_child(frame)
	var box := PanelContainer.new(); box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_stylebox_override("panel", MapUi.card_box(MapUi.HERO * 0.5 + UiTokens.SPACE_S5 if hero != null else UiTokens.SPACE_S7, UiTokens.SPACE_S7))
	frame.add_child(box)
	box.minimum_size_changed.connect(func(): frame.custom_minimum_size.y = box.get_combined_minimum_size().y)
	var column := VBoxContainer.new(); column.add_theme_constant_override("separation", int(UiTokens.SPACE_S4)); box.add_child(column)
	var heading := MapUi.wrap(MapUi.label(title, UiTokens.STYLE_TYPE_HEADLINE)); heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	if not line.is_empty():
		var second := MapUi.wrap(MapUi.label(line, UiTokens.STYLE_TYPE_BODY, UiTokens.COLOR_TEXT_SECONDARY))
		second.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; column.add_child(second)
	column.add_child(_gap(UiTokens.SPACE_S2))
	for key in keys:
		var b := MapUi.command(key[0], key[1]); b.pressed.connect(key[2]); column.add_child(b)
	if hero != null:
		var art := UiKit.icon(hero, MapUi.HERO); art.name = "Hero"
		art.position = Vector2((MapUi.DIALOG_W - MapUi.HERO) * 0.5, -MapUi.HERO * 0.5); frame.add_child(art)
	return overlay

func _show_dialog(dialog: Control) -> void:
	if dialog.visible: return
	dialog.show()
	UiMotion.panel_in(dialog.get_node("Center/Panel"), dialog.get_node("Scrim"))

func _ask_claim() -> void:
	_show_dialog(_move_confirm if _claims.repicking else _confirm); _render()

func _cancel_claim() -> void:
	_confirm.hide(); _move_confirm.hide(); _render()

## SEN-C-805: the home card's key: the question while not choosing, REPICK_KEEP while choosing.
func _repick_pressed() -> void:
	if _claims == null: return
	if _claims.repicking: _keep_home()
	else: _repick_then_enter = false; _show_dialog(_repick_dialog); _render()

func _close_repick() -> void:
	_repick_then_enter = false; _repick_dialog.hide(); _render()

## REPICK_GO: free starter-zone houses offer MOVE_KEY.
func _start_repick() -> void:
	_repick_then_enter = false; _repick_dialog.hide()
	_claims.start_repick()
	_render()

## REPICK_KEEP: the server forgets the re-pick; asked from Enter my farm, the farm opens then.
func _keep_home() -> void:
	var enter := _repick_then_enter
	_repick_then_enter = false; _repick_dialog.hide(); _render()
	if await _claims.decline_repick() and enter and is_inside_tree(): _enter_farm()
	_render()

func _cancel_quit() -> void:
	_quit_confirm.hide(); _render()

## QUIT_ASK's Quit: the map leaves as Back used to (the task goes to the background, else the game quits).
func _quit() -> void:
	_quit_confirm.hide(); _leave()

## Top system inset (status bar, notch) and bottom (gesture bar) in UI units; zero on desktop (as dynamic_farm.gd).
func _safe_margins() -> Vector4:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return Vector4.ZERO
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0)

## Side keys over whatever the bottom column shows (the card, a toast, the credits): locate at the right with My home
## above it. Both glass keys draw a Ø36 disc in a 44 px box; the discs keep where the keys were before C-293: locate's
## outer edge on the margin and its foot LOCATE_GAP over the column, My home's disc 8 over locate's.
func _place_locate() -> void:
	if _locate == null or _bottom == null: return
	var nudge := (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5 # the glass disc's edge in its box
	var right := _hud.size.x - UiTokens.SIZE_SCREEN_EDGE + nudge
	var y := _bottom.position.y - LOCATE_GAP - _locate.size.y + nudge
	_locate.position = Vector2(right - _locate.size.x, y)
	if _home.visible: _home.position = Vector2(right - _home.size.x, y - _home.size.y)

## SEN-C-598 (D-1630 §1.4): the top of the side keys' glass (My home's, else locate's) the phone button stays 8 over;
## INF with neither showing.
func side_keys_top() -> float:
	var nudge := (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
	for key: Control in [_home, _locate]:
		if key != null and key.visible: return key.position.y + nudge
	return INF

## SEN-C-598: the phone button with the home's save as last read (another parcel's, or none: hidden), under the place
## cards as the side keys are.
func _render_phone() -> void:
	if phone_key == null: return
	phone_key.visible = not _phone_save().is_empty() and not _place_card_open()

## SEN-C-598: the home's save as last read, for the phone button here and in the space opened over the map (PhoneKey.ARG);
## {} without one.
func _phone_save() -> Dictionary:
	if not _own_farm_entry() or home_farm.is_empty() or _claims == null or not _claims.has_home(): return {}
	if str(_claims.mine.get("parcel_id", "")) != _farm_parcel: return {}
	return PhoneKey.save_arg(_farm_parcel, home_farm, farm_now())

func _render() -> void:
	_render_account()
	_render_phone()
	if _selector == null or _suspended or _leaving: return
	_frame_on_entry()
	_retry.disabled = _selector.busy or _opening or (_home_failed() and _claims._reading_mine)
	var id := str(_selector.selection.get("block_id", ""))
	if _selector.generation > 0: _claims.show_zone(_selector.generation) # Before the parcel layers load (C-130 V-362).
	if _selector.map_ready and _selector.generation > 0:
		_claims.attach(_selector.generation, id)
		if _minis != null: _minis.sync(_selector.generation, _claims, id) # The view's centre only on area reads (recenter).
		if _area_generation != _selector.generation:
			_area_generation = _selector.generation; _area_timer.start(0.1)
	var state: String = _claims.status(id)
	var idle: bool = not _selector.busy and _selector.map_ready and not _opening and not _claims.busy and not _traveling()
	_open.disabled = not idle or id.is_empty()
	# A trip keeps the map draggable (D-437 §5) while its farm loads: a tap skips the walk instead of picking.
	_camera.input_enabled = (not _selector.busy or _traveling()) and not _opening and not _claims.busy and _profile == null and not _gated
	_render_card(id, state)
	_render_first_home(id)
	var moving: bool = _claims.movable(id)
	var claimable: bool = moving or (state == "none" and _claims.mine_known and not _claims.has_home() and _claims.in_zone(id))
	if not claimable or not idle or moving: _confirm.hide()
	if not moving or not idle: _move_confirm.hide()
	_claim.visible = claimable and not _confirm.visible and not _move_confirm.visible; _claim.disabled = not idle
	_claim.text = MOVE_KEY if moving else "Make this my first home"
	# SEN-C-805: the re-pick's key on the home's card while it lasts.
	_repick_key.visible = state == "mine" and _claims.repick and not _claims.bought(id) and _own_farm_entry(); _repick_key.disabled = not idle
	_repick_key.text = REPICK_KEEP if _claims.repicking else REPICK_GO
	if not _claims.repick: _repick_dialog.hide()
	_enter.visible = state == "mine"; _enter.disabled = not idle
	var visitable := state == "other" and visits_on() and not refused_visit(id)
	_visit_key.visible = visitable; _visit_key.disabled = not idle or not _visit_asking.is_empty()
	_visit_key.text = BUSY_DOTS if _visit_asking == id and not id.is_empty() else Visit.VISIT_FARM
	_open.visible = state != "mine" and not visitable
	_reselect.visible = state == "mine" and _claims.can_give_up() and not _claims.bought(id); _reselect.disabled = not idle
	_render_plot_keys(id, state, idle)
	_home.visible = _claims.has_home() and not _place_card_open()
	_home.disabled = _selector.manifest.is_empty() or _opening or _traveling()
	_locate.disabled = _home.disabled
	_render_entry()
	_render_travel()
	if not _selector.busy:
		_drop_farm = false
		# Enter my farm's read failed (its card says so): the trip home is called off.
		if _travel != null and _travel.heading(MapTravel.HOME) and _travel.phase != MapTravel.Phase.CLOSED and _farm_waiting.is_empty():
			_travel.cancel.call_deferred(false)
	if _own_farm_entry() and _claims.has_home(): _read_farm()
	if _selector._options.is_empty(): _choices.hide()
	_render_feedback(id)
	_place_locate.call_deferred()

## SEN-C-779: the bought parcel's keys (collect its line, give it up) and the buy key on a free parcel outside the starter zone
## (from the server's offer; greyed below its farm level).
func _render_plot_keys(id: String, state: String, idle: bool) -> void:
	var buyable: bool = state == "none" and _own_farm_entry() and _claims.buyable(id)
	if buyable: _claims.read_offer(id)
	var read: Dictionary = _claims.offers.get(id, {}) if buyable else {}
	var offer: Dictionary = read.get("offer", {})
	_buy_key.visible = not offer.is_empty() and not _confirm.visible
	if not offer.is_empty():
		var short := int(read.get("level", 0)) < int(offer.min_level)
		_buy_key.text = (BUY_LEVEL % int(offer.min_level)) if short else (BUY_KEY % ordinal(int(offer.nth) + 1))
		_buy_key.disabled = short or not idle
	var row: Dictionary = _claims.plot_row(id)
	var bought: bool = state == "mine" and _claims.bought(id) and _own_farm_entry()
	var line: Dictionary = row.get("line", {}) if row.get("line") is Dictionary else {}
	_collect_key.visible = bought and not line.is_empty()
	if _collect_key.visible:
		var wait := int(line.get("ready_at", 0)) - farm_now()
		_collect_key.text = BUSY_DOTS if _collecting == id else (COLLECT_KEY % [int(line.get("per_day", 0)) * maxi(1, int(line.get("batches", 1))),
			load(ITEMS_PATH).name_of(str(line.get("item", "")))]
			if wait <= 0 else COLLECT_WAIT % wait_text(wait))
		_collect_key.disabled = wait > 0 or not idle or not _collecting.is_empty()
	_plot_give_up.visible = bought; _plot_give_up.disabled = not idle

## "2nd", "3rd" (the player's parcels: the first is home).
static func ordinal(n: int) -> String:
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n, "th")]

## A line's name on the card and in the buy dialog.
static func line_name(id: String) -> String:
	return ParcelPlots.LINE_NAMES.get(id, id.capitalize())

## The offer's land and price: "200 cells · 5,000 Coins · 40 Timber · 40 Stone".
static func price_line(offer: Dictionary) -> String:
	var parts := ["%s Coins" % grouped(int(offer.coins))] if int(offer.get("coins", 0)) > 0 else []
	for item: String in offer.get("items", {}): parts.append("%d %s" % [int(offer.items[item]), load(ITEMS_PATH).name_of(item)])
	return BUY_PRICE % [int(offer.cells), " · ".join(parts)]

## 5000 → "5,000".
static func grouped(n: int) -> String:
	var digits := str(n)
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0: out += ","
		out += digits[i]
	return out

## What a collection brought, from the bag before and after it (C-779#133: what the server gave, not the day's estimate):
## "+20 Crab".
static func collected_line(before: Variant, after: Variant, item: String) -> String:
	var had := int((before as Dictionary).get("bag", {}).get(item, 0)) if before is Dictionary else 0
	var has := int((after as Dictionary).get("bag", {}).get(item, 0)) if after is Dictionary else 0
	return COLLECTED % [has - had, load(ITEMS_PATH).name_of(item)] if has > had else ""

## A give-up's refund: "+1,000 Coins · 8 Timber · 8 Stone" ("" when nothing came back).
static func refund_line(refund: Dictionary) -> String:
	var parts := ["%s Coins" % grouped(int(refund.coins))] if int(refund.get("coins", 0)) > 0 else []
	var items: Dictionary = refund.get("items", {}) if refund.get("items") is Dictionary else {}
	for item: String in items: parts.append("%d %s" % [int(items[item]), load(ITEMS_PATH).name_of(item)])
	return "+" + " · ".join(parts) if not parts.is_empty() else ""

## Hours and minutes (or minutes) until the line's next batch.
static func wait_text(ms: int) -> String:
	var minutes := int(ceil(ms / 60000.0))
	return "%dh %dm" % [minutes / 60, minutes % 60] if minutes >= 60 else "%dm" % minutes

func _ask_buy() -> void:
	var id := str(_selector.selection.get("block_id", ""))
	var offer: Dictionary = _claims.offers.get(id, {}).get("offer", {})
	if offer.is_empty() or _claims.busy: return
	if _buy_dialog != null: _buy_dialog.queue_free()
	var keys := []
	for line: String in offer.get("lines", {}):
		var l: Dictionary = offer.lines[line]
		keys.append([BUY_LINE % [line_name(line), int(l.per_day), load(ITEMS_PATH).name_of(str(l.item))], UiTokens.BUTTON_CMD_PRIMARY, _buy.bind(line)])
	keys.append([NOT_NOW, UiTokens.BUTTON_CMD_SECONDARY, _cancel_buy])
	_buy_dialog = _dialog("BuyPlotConfirm", BUY_ASK % ordinal(int(offer.nth) + 1), price_line(offer), UiArt.hero("parcel"), keys, _cancel_buy)
	_show_dialog(_buy_dialog); _render()

func _cancel_buy() -> void:
	if _buy_dialog != null: _buy_dialog.hide()
	_render()

func _buy(line: String) -> void:
	_cancel_buy()
	if await _claims.buy_plot(_selector.selection, line): _home_save_moved()

func _ask_plot_give_up() -> void:
	var id := str(_selector.selection.get("block_id", ""))
	if not _claims.bought(id): return
	if _plot_give_up_dialog != null: _plot_give_up_dialog.queue_free()
	_plot_give_up_dialog = _dialog("GiveUpPlotConfirm", PLOT_GIVE_UP_ASK % ordinal(int(_claims.plot_row(id).nth) + 1), PLOT_GIVE_UP_NOTE, null,
		[[PLOT_GIVE_UP_KEY, UiTokens.BUTTON_CMD_DESTRUCTIVE, _plot_give_up_now.bind(id)], [NOT_NOW, UiTokens.BUTTON_CMD_SECONDARY, _cancel_plot_give_up]],
		_cancel_plot_give_up)
	_show_dialog(_plot_give_up_dialog); _render()

func _cancel_plot_give_up() -> void:
	if _plot_give_up_dialog != null: _plot_give_up_dialog.hide()
	_render()

func _plot_give_up_now(id: String) -> void:
	_cancel_plot_give_up()
	_claims.refunded = {}
	var gone: bool = await _claims.abandon_plot(id)
	if _claims == null: return
	if gone: _home_save_moved()
	# What came back, as a result line (C-779#124): "+1,000 Coins · 8 Timber · 8 Stone".
	if not _claims.refunded.is_empty(): show_toast(refund_line(_claims.refunded))
	_claims.start() # the refund went into the home's save

## SEN-C-779: collects the bought parcel's line through its own save (the parcel scene's store), then reads the parcels again.
func _collect_line() -> void:
	var id := str(_selector.selection.get("block_id", ""))
	var row: Dictionary = _claims.plot_row(id)
	if row.is_empty() or not _collecting.is_empty(): return
	_collecting = id; _render()
	var store := _farm_store(id, str(row.get("dataset_version", _selector.manifest.get("dataset_version", ""))))
	var read: Dictionary = await store.read()
	var r: Dictionary = await store.send(int(read.get("farm_version", -1)), [{"type": "collect_line"}]) if read.get("ok") == true else read
	_collecting = ""
	if not is_inside_tree() or _claims == null: return
	var line: Dictionary = row.get("line", {})
	if r.get("ok") == true: show_toast(collected_line(read.get("farm"), r.get("farm"), str(line.get("item", ""))))
	_claims.start()
	_render()

## The card for the selected parcel (or the list of overlapping ones): name, counts, whose it is and the next step.
func _render_card(id: String, state: String) -> void:
	var claiming: bool = _claims.busy and _claims.message in [CLAIMING, Claims.BUYING, Claims.MOVING]
	_card.visible = (not id.is_empty() or _choices.visible) and not claiming and not _travel_card
	var mine := state == "mine"
	_card_tag.text = HOME_TAG if mine and not _claims.bought(id) else PARCEL_TAG
	_card_hero.texture = UiArt.hero("home" if mine else "parcel")
	for node in [_card_name, _card_cells, _card_land]: node.visible = not id.is_empty()
	_guide.text = guide_line() if mine else ""
	_guide.visible = not _guide.text.is_empty()
	if id.is_empty():
		_details.text = ""; _owner_row.hide(); return
	var p: Dictionary = _selector.selection
	_card_name.text = str(p.name)
	_card_cells.text = CELLS_LINE % [p.core_cell_count, p.extension_cell_count]
	var line := ""
	var color := UiTokens.COLOR_ACTION_DISABLED_INK
	var row: Dictionary = _claims.plot_row(id)
	var offer: Dictionary = _claims.offers.get(id, {}).get("offer", {})
	# SEN-C-779: a second or third parcel (bought, or offered to buy) is open whole: its land is its cells.
	var whole := int(row.get("cells", 0)) if mine and _claims.bought(id) else int(offer.get("cells", 0)) if state == "none" else 0
	_card_land.text = LAND_LINE % whole if whole > 0 else land_line(int(p.core_cell_count))
	_card_land.visible = not _card_land.text.is_empty()
	if mine and _claims.bought(id):
		line = PLOT_LINE % [ordinal(int(row.nth) + 1), line_name(str(row.get("line", {}).get("id", "")))]; color = UiPalette.primary()
	elif mine: line = "Your home"; color = UiPalette.primary()
	elif state == "other":
		var owner: String = _claims.owner_name(id)
		line = ("Claimed by %s" % owner) if not owner.is_empty() else Claims.NO_NAME
		color = UiTokens.COLOR_BADGE_UNREAD
	elif state == "none" and _claims.repicking: line = NOT_CLAIMED if _claims.in_zone(id) else Claims.OUTSIDE_ZONE
	elif state == "none" and _claims.has_home() and not offer.is_empty(): line = price_line(offer)
	elif state == "none" and _claims.has_home(): line = "You already have a home."
	elif _claims.signed_out: line = "Sign in to claim a home."
	elif state == "none" and not _claims.in_zone(id): line = Claims.OUTSIDE_ZONE
	elif state == "none": line = NOT_CLAIMED
	_details.text = line; MapUi.set_dot(_owner_dot, color); _owner_row.visible = not line.is_empty()
	ChatFont.fit_name(_details, line, &"bold")   # C-894: `Claimed by 测试D` on iOS, Noto Sans SC behind Nunito (it drew boxes)

## SEN-C-793 (R31): the parcel card's land line for a parcel of `core` core cells; "" when the rules have no land.
static func land_line(core: int) -> String:
	var land: Dictionary = ParcelFarm.rules().get("land", {})
	if land.is_empty() or core < 1: return ""
	return LAND_LINE % ParcelLand.cap(land, core)

## The hint line, the load-failure card and the claim toast.
func _render_feedback(id: String) -> void:
	var failed := _failed()
	_error_card.visible = failed
	_error_line.text = (_selector.message if _selector_failed() else HOME_FAILED) if failed else ""
	_set_hint(hint_line())
	var note: String = _claims.message
	_claim_toast.visible = not note.is_empty()
	if note == CLAIMING or note == Claims.BUYING or note == Claims.MOVING:
		_claim_note.text = "• • •  " + note
		_claim_note.theme_type_variation = UiTokens.STYLE_TYPE_LABEL_ON_DARK
		_claim_toast.add_theme_stylebox_override("panel", MapUi.hint_box())
	elif not note.is_empty():
		_claim_note.text = note
		_claim_note.theme_type_variation = UiTokens.STYLE_TYPE_CAPTION
		_claim_toast.add_theme_stylebox_override("panel", MapUi.toast_box(UiTokens.COLOR_ACTION_DANGER))
	_claim_note.custom_minimum_size.x = _line_width(_claim_note)

## A selector line that failed and has Retry (map, parcel or farm read), or the player's home that could not be read
## (SEN-C-721); shown on the load-failure card.
func _failed() -> bool:
	return _selector_failed() or _home_failed()

## SEN-C-721: the player's home could not be read (Claims.home_failed), in a package that enters one's own farm.
func _home_failed() -> bool:
	return _selector != null and _claims != null and _own_farm_entry() and _claims.home_failed()

func _selector_failed() -> bool:
	if _selector == null or _selector.busy: return false
	var text: String = _selector.message
	return text.contains("Retry") or text.to_lower().contains("try again")

## The one hint line under the top row: with nothing selected the next step (C-35) in place of the idle "Tap a building"
## prompt, so a player without a home reads it once (C-88#5); while busy or after a tap that found nothing, what the map
## says; over a selected parcel nothing but its load ("Loading dynamic farm…"); a failure goes on its card instead.
func hint_line() -> String:
	if _selector == null: return _message.text
	if _failed(): return ""
	# SEN-C-884: a map without parcel layers (none ships since SEN-C-885): no step that asks for a tap on a building.
	if not _selector.parcels: return ""
	var text: String = _selector.message
	if not _selector.selection.is_empty(): return text if _selector.busy else ""
	if _choices.visible: return text
	if text in ["", Selection.PROMPT, READY_TO_PREVIEW, CHOOSE_PREVIEW]: return _no_selection()
	return text

func _set_hint(text: String) -> void:
	_message.text = text
	if _hint == null: return
	_hint.visible = not text.is_empty()
	_message.custom_minimum_size.x = _line_width(_message)
	if _preview_note != null:
		_preview_note.custom_minimum_size.x = _line_width(_preview_note)
		_message.custom_minimum_size.x = maxf(_message.custom_minimum_size.x, _preview_note.custom_minimum_size.x)

## A label's one-line width, held to the screen less its margins (the label wraps beyond that).
func _line_width(l: Label) -> float:
	var font := l.get_theme_font("font")
	var size := l.get_theme_font_size("font_size")
	var widest := maxf(_hud.size.x, 360.0) - 2.0 * UiTokens.SIZE_SCREEN_EDGE - 2.0 * UiTokens.SPACE_S6 - MapUi.TOAST_BAR
	if font == null: return widest
	return minf(ceilf(font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x) + 1.0, widest)

## First framing after the map loads: the player's home if they have one, else the starter zone (C-130), else the
## dataset's area. It waits while the saved account, the home and the zone are still being read, and never moves a
## camera the player has already moved. A home that only becomes known later (sign-in, a retried read) is framed once,
## the same way.
func _frame_on_entry() -> void:
	if _selector.manifest.is_empty() or _claims == null: return
	if not _framed:
		if _restoring or _claims._reading_mine or _claims._reading_zone or _selector.busy: return
		# C-286: without a home, wait for the house to light up and land on it.
		if _claims.mine_known and not _claims.has_home(): _claims.pick_example()
		if _claims.reading_example(): return
		_framed = true
		if _claims.mine_known and not _claims.has_home() and not _claims.signed_out and not _welcomed:
			_welcomed = true; _show_dialog(_welcome)
		_ask_repick()
		if _player_moved: return
		if not _frame_home() and not _frame_example(): _reset_area()
	elif _framed_home.is_empty() and not _player_moved and _claims.has_home():
		_frame_home()
	if _framed: _ask_repick()

## SEN-C-805: the re-pick's question, once a map visit, as soon as the home and its offer are known (a package that
## enters one's own farm).
func _ask_repick() -> void:
	if _repick_asked or not _own_farm_entry() or not _claims.has_home() or not _claims.repick or _claims.repicking: return
	_repick_asked = true; _show_dialog(_repick_dialog)

## Moves the camera to the player's home (the centre the server stored at claim time); `fly` for the buttons.
func _frame_home(fly := false) -> bool:
	if _camera == null or _claims == null or not _claims.has_home() or _opening: return false
	var center = _claims.mine.get("center")
	if not Geo.valid_point(center): return false
	_framed_home = str(_claims.mine.get("parcel_id", ""))
	if fly: _camera.fly_to(float(center[0]), float(center[1]), HOME_ZOOM)
	else: _camera.frame_center(float(center[0]), float(center[1]), HOME_ZOOM)
	return true

## C-286: lands on the lit house (a player without a home, first framing only); false without one.
func _frame_example() -> bool:
	if _camera == null or _claims == null or _claims.has_home() or _claims.example.is_empty(): return false
	var center: Array = _claims.example.center
	_camera.frame_center(float(center[0]), float(center[1]), first_home_zoom())
	return true

## config.json first_home.zoom, else FIRST_HOME_ZOOM; within the camera's range.
func first_home_zoom() -> float:
	var config = _selector.get("config") if _selector != null else null
	var first = config.get("first_home") if config is Dictionary else null
	var zoom = first.get("zoom") if first is Dictionary else null
	return clampf(float(zoom), CameraInput.MIN_ZOOM, CameraInput.MAX_ZOOM) if (zoom is float or zoom is int) and is_finite(float(zoom)) else FIRST_HOME_ZOOM

## config.json first_home.examples: [[parcel_id, lng, lat], ...], malformed rows dropped (claim_controller.gd).
static func first_home_examples(config: Variant) -> Array:
	var first = config.get("first_home") if config is Dictionary else null
	var rows = first.get("examples") if first is Dictionary else null
	return rows.filter(func(row): return Claims.valid_example(row)) if rows is Array else []

## The lit house's ring: a player without a home, nothing selected or listed, no place card, while the map shows. A taken
## house is replaced by the next free one (claim_controller.gd pick_example).
func _render_first_home(id: String) -> void:
	if _marker == null: return
	var lit: bool = _claims != null and _claims.mine_known and not _claims.has_home() and not _claims.example.is_empty() \
		and id.is_empty() and not _choices.visible and not _place_card_open() and not _gated and not _traveling()
	if _claims != null and _framed and _claims.mine_known and not _claims.has_home(): _claims.pick_example()
	if lit: _marker.show_at(_claims.example.center, _camera)
	else: _marker.hide()

func _close_welcome() -> void:
	_welcome.hide(); _render()

## C-286 (G04): the server accepted the claim. The card's primary key enters the farm in one tap; Later or a tap
## outside keeps the map, where the home's card still has Enter my farm.
func _celebrate() -> void:
	if _celebration == null or not is_inside_tree(): return
	_welcome.hide(); _repick_dialog.hide()
	_show_dialog(_celebration)
	var hero: Control = _celebration.get_node("Center/Panel/Hero")
	var half := Vector2(MapUi.HERO, MapUi.HERO) * 0.5
	hero.pivot_offset = half
	hero.scale = Vector2(0.4, 0.4)
	var pop := hero.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(hero, "scale", Vector2.ONE, 0.42)
	FirstHomeMarker.burst(_celebration.get_node("Center/Panel"), hero.position + half)
	_render()

func _close_celebration() -> void:
	_celebration.hide(); _render()

func _enter_from_celebration() -> void:
	_celebration.hide()
	if _claims != null and _claims.has_home() and _claims.status(str(_selector.selection.get("block_id", ""))) == "mine": _enter_farm()
	else: _go_home()
	_render()

func _go_home() -> void:
	if _selector == null or _selector.manifest.is_empty() or _opening or _traveling(): return
	if not _frame_home(true): return
	# A home claimed on an earlier release opens in that release's farm (Q-172), which the map's release may not draw.
	if not _own_farm_entry(): return
	var release := _home_release()
	if release != str(_selector.manifest.get("dataset_version", "")): _selector.select_home(str(_claims.mine.parcel_id), release)

## The release the player's own farm opens in: the one the home was claimed on while it still serves its farms.
func _home_release() -> String:
	return _selector.home_release(str(_claims.mine.get("dataset_version", ""))) if _claims.has_home() else str(_selector.manifest.get("dataset_version", ""))

## The locate key: back to the player, who lives at their home; without a home, back to the starter zone (C-130) or the
## dataset's area.
func _locate_player() -> void:
	if _selector == null or _selector.manifest.is_empty() or _opening or _traveling(): return
	if not _frame_home(true): _reset_area(true)

## The account chip at the top right (C-110, C-85 ⑤ D): signed in, the avatar and the name, a tap opens the profile
## (C-293: the map's one way to it; it is held as the profile key was while the profile opens or the map loads); signed
## out, "Sign in" in the action colour; while the saved account is checked, the avatar and • • •.
## Development builds on the in-memory claim stand-in have no account and hide it.
func _render_account() -> void:
	if _account_button == null: return
	var net := get_node_or_null("/root/Net")
	var shown := net != null and not _fake_claims()
	_account_button.visible = shown
	if _coins != null: _coins.allowed = _claims != null and _claims.has_home() and _own_farm_entry()
	_fit_account()
	if not shown:
		_account_toast.hide(); return
	var signed_in: bool = net.account.signed_in()
	# SEN-C-879: • • • too while a tap waits for the profile (_open_profile), as while the account is checked.
	var waiting := _restoring or (signed_in and _profile_waiting)
	var text := BUSY_DOTS if waiting else _account_name(net.account) if signed_in else "Sign in"
	_style_account(signed_in or waiting, text)
	var profile_held: bool = _profile != null or _profile_waiting or (_selector != null and _selector.busy)
	_account_button.disabled = waiting or _opening or (_claims != null and _claims.busy) or _traveling() or (signed_in and profile_held)
	_account_toast.visible = signed_in and not _restoring and not str(net.restore_error).is_empty()

func _account_signed_in() -> bool:
	var net := get_node_or_null("/root/Net")
	return net != null and net.account.signed_in()

func _style_account(with_avatar: bool, text: String) -> void:
	if is_instance_valid(_unread_dot): _unread_dot.call_deferred("sync")
	if _account_button.text == text and _avatar.visible == with_avatar and _account_styled: return
	_account_styled = true
	_account_button.text = text
	# C-888: a Chinese name in Nunito with Noto Sans SC behind it where the system has no Chinese face (iOS), measured so too
	var name_font := ChatFont.name_font(text, &"extrabold")
	_account_button.add_theme_font_override(&"font", name_font if name_font != null else UiKit.font(&"extrabold"))
	_avatar.visible = with_avatar
	if with_avatar:
		MapUi.glass_look(_account_button); _account_button.icon = null
	else:
		MapUi.primary_pill(_account_button); MapUi.set_icon(_account_button, load(PROFILE_ICON), 16)
	for state in ["normal", "hover", "focus", "disabled", "pressed", "hover_pressed"]:
		var box := _account_button.get_theme_stylebox(state).duplicate() as UiStyleBox
		box.content_margin_left = ACCOUNT_AVATAR_LEFT + MapUi.AVATAR + UiTokens.SPACE_S3 if with_avatar else UiTokens.SPACE_S5
		box.content_margin_right = UiTokens.SPACE_S5
		_account_button.add_theme_stylebox_override(state, box)
	var font := _account_button.get_theme_font("font")
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _account_button.get_theme_font_size("font_size")).x
	width += (ACCOUNT_AVATAR_LEFT + MapUi.AVATAR + UiTokens.SPACE_S3 if with_avatar else UiTokens.SPACE_S5 + 16 + UiTokens.SPACE_S3) + UiTokens.SPACE_S5
	_account_w = minf(ceilf(width) + 1.0, ACCOUNT_MAX_W)
	_fit_account()

## The account chip's width: its text's (at most ACCOUNT_MAX_W), and no more than the row leaves it beside the city chip
## and the coins (SEN-C-623, design SEN-C-622 §3.3: neither of them shrinks; a long name cuts with … as before, the
## avatar stays). A short name is as wide as it was.
func _fit_account() -> void:
	if _account_button == null or _account_w <= 0.0: return
	var row := _account_button.get_parent() as HBoxContainer
	var room := INF
	# The row's width as its anchors give it (a row whose keys ask for more grows past it, so not row.size).
	var width := _top.get_parent_area_size().x * (_top.anchor_right - _top.anchor_left) + _top.offset_right - _top.offset_left \
		if _top != null and _top.is_inside_tree() else 0.0
	if row != null and width > 0.0:
		var gap := float(row.get_theme_constant("separation"))
		var taken := 0.0
		var shown := 0
		for child in row.get_children():
			var c := child as Control
			if c == null or not c.visible: continue
			shown += 1
			if c != _account_button: taken += c.get_combined_minimum_size().x
		room = width - taken - gap * maxf(shown - 1, 0)
	var w := minf(_account_w, floorf(room))
	if not is_equal_approx(_account_button.custom_minimum_size.x, w): _account_button.custom_minimum_size.x = w

## The chip's name: the account's display name, else its email, else "Signed in".
static func _account_name(account: AccountSession) -> String:
	var name := account.display_name if not account.display_name.is_empty() else account.email
	return name.left(40) if not name.is_empty() else SIGNED_IN_NO_NAME

func _account_action() -> void:
	var net := get_node_or_null("/root/Net")
	if net == null or _restoring: return
	if net.account.signed_in(): _open_profile()
	else: _open_sign_in()

## After Settings › Sign out or Delete account on the profile (parcel_profile.gd, which revoked the phone's token and
## cleared the saved account; nothing signs in as a guest, C-146): where the map needs an account, it goes away with the
## account: the parcels are cleared and the native map hidden, and the sign-in panel (with `notice`) comes back until
## someone signs in, then the map loads again for that account.
func _signed_out(notice := "") -> void:
	_account_changed()
	if account_gone():
		_drop_over_map()   # SEN-C-614
		await _gate_map(notice)

## SEN-C-614: OK on Net's signed-in-on-another-device card with the map on top (under a scene, resume() does this).
func _on_replaced() -> void:
	if not is_inside_tree() or _gated or _suspended or _leaving or not account_gone(): return
	_signed_out()

## SEN-C-614: what stands over the map for the signed-in account goes before the sign-in panel: the profile (back from
## the dressing room it opens again), an open dialog, a trip under way.
func _drop_over_map() -> void:
	if is_instance_valid(_profile): _profile.close()
	for dialog in [_quit_confirm, _confirm, _move_confirm, _repick_dialog, _celebration, _welcome]:
		if dialog != null: dialog.hide()
	if _traveling(): _travel.cancel()

## A package that needs an account has none (signed out, or deleted on the parcel's profile: C-243).
func account_gone() -> bool:
	var net := get_node_or_null("/root/Net")
	return account_required() and net != null and not net.account.signed_in()

## Takes the map away for the sign-in panel and brings it back for the account that signs in.
func _gate_map(notice := "") -> void:
	_gated = true # before the parcels are cleared, so nothing redrawn meanwhile lets the map move
	if _camera != null: _camera.stop()
	if _selector != null: _selector.pause() # clears the parcel layers and hides the native map
	if _claims != null: _claims.pause(); _claims.forget()
	if _minis != null: _minis.pause()
	for e: Control in _places(): e.close_card()
	if not await _sign_in_gate(notice): return
	_account_changed()
	if _suspended or _leaving: return # resume() loads the map again
	# Google's account picker leaves the app while the panel is up: that pause made the Godot viewport opaque and
	# resume() kept it so behind the panel. Undone here, or the map stays grey until the next trip to the background (C-175).
	_presentation_epoch += 1
	if _bridge != null:
		get_viewport().transparent_bg = true
		_restore_surface_mode()
		_bridge.set_map_visible(true)
	if _camera != null: _camera._changed()
	if _selector != null: _selector.activate()
	if _claims != null: _claims.start()
	_render()
	_record_presentation("map", _presentation_epoch)

## Ownership, the framed home and the re-pick's question were relative to the previous account.
func _account_changed() -> void:
	_framed_home = ""; _player_moved = false; _visit_refused = {}; _visit_view = {}
	_repick_asked = false; _repick_then_enter = false
	_sync_guest()
	if _claims != null: _claims.forget()
	_render()

## With nothing selected: where to go next (C-35) in a package that enters one's own farm, once the player's own
## parcel is known; otherwise the preview's line.
## SEN-C-721: while the home is not known yet (read again by itself after a failure) the line says it is loading, not
## the preview's "Choose a parcel".
func _no_selection() -> String:
	if not _own_farm_entry(): return PICK_PREVIEW
	if not _claims.mine_known: return PICK_PREVIEW if _claims.signed_out else LOADING_HOME
	if not _claims.has_home(): return PICK_LIT if not _claims.example.is_empty() else PICK_FIRST
	if _claims.repicking: return PICK_NEW
	return PICK_HOME if guide_line().is_empty() else guide_line()

## The guide's step done off the parcel (C-61: Market, Carpenter, back to gather) for the home's save, or "". C-264: while
## the parcel would ask for Harvest or Water first, the step after them when that one is done off the parcel
## (ParcelGuide.map_step).
func guide_line() -> String:
	if not _own_farm_entry() or _claims == null or not _claims.has_home(): return ""
	if str(_claims.mine.get("parcel_id", "")) != _farm_parcel: return ""
	return Guide.map_text(Guide.map_step(home_farm, farm_now()))

## C-264: the server's clock as the home's last read gave it (as the parcel's `server_now`), so the map and the parcel
## judge a carrot ripe at the same moment whatever this device's clock says.
func farm_now() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0) + _farm_clock_offset_ms

## SEN-C-873 (SEN-C-864#95): a buy or a give-up of a bought parcel took the coins (and Timber and Stone) from the home's
## save, or paid some back into it, on the server; the home's save is read again at once, so the coins capsule (and the
## guide's line) show the server's new number now, not only after a visit to the farm.
func _home_save_moved() -> void:
	if _claims == null or not is_inside_tree(): return
	if _farm_reading: _farm_again = true
	_farm_fresh = false
	_read_farm()

## Reads the home's parcel save for the guide's line (no welcome gift), once per return to the map. Only with the
## native map running (tests set `home_farm` themselves).
func _read_farm() -> void:
	if _farm_reading or _bridge == null or not _own_farm_entry() or _claims == null or not _claims.has_home(): return
	var parcel := str(_claims.mine.parcel_id)
	if _farm_fresh and parcel == _farm_parcel: return
	_farm_reading = true
	var result: Dictionary = await _farm_store(parcel, str(_claims.mine.get("dataset_version", ""))).read()
	_farm_reading = false
	if _farm_again and is_inside_tree():
		_farm_again = false
		_read_farm() # SEN-C-873: this answer may be from before the buy or give-up; the next one is after it.
		return
	if not is_inside_tree() or not _claims.has_home() or str(_claims.mine.parcel_id) != parcel: return
	_farm_fresh = true # A failed read keeps the line it had; it is read again after a while (SEN-C-721) or on return.
	var read := ParcelFarm.normalize(result.get("farm"))
	if read.is_empty():
		_farm_failures += 1
		var seconds: Array = _claims.retry_seconds
		if _farm_retry != null and not seconds.is_empty() and (_claims.retry_limit <= 0 or _farm_failures <= _claims.retry_limit):
			_farm_retry.start(float(seconds[mini(_farm_failures, seconds.size()) - 1]))
		return
	_farm_failures = 0
	home_farm = read; _farm_parcel = parcel
	if result.get("server_time") is int: _farm_clock_offset_ms = int(result.server_time) - int(Time.get_unix_time_from_system() * 1000.0)
	phone_key.show_save(parcel, home_farm, farm_now())
	_render()

## Overlapping parcels (up to six) as a one-pick list in the card (C-85 ⑤ "多个地块重叠"); a row picks that parcel.
func _show_candidates(rows: Array) -> void:
	for child in _choices.get_children(): _choices.remove_child(child); child.queue_free()
	_candidate_ids.clear()
	for row in rows.slice(0, 6):
		_candidate_ids.append(str(row.block_id))
		var pick := MapUi.command(str(row.name), UiTokens.BUTTON_NAV_ROW); pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pick.pressed.connect(func(): _selector.choose(str(row.block_id)); _choices.hide(); _render())
		_choices.add_child(pick)
	_choices.show(); _render()

## The default area: the server's starter zone when it has one on (C-130), else the dataset's centre.
func _reset_area(fly := false) -> void:
	if _selector == null or _selector.busy or _selector.manifest.is_empty() or _opening or (fly and _traveling()): return
	var native: Dictionary = _selector.manifest.native_map
	var center: Array = native.center
	var level := clampf(float(native.get("initial_zoom", 17.5)), 13, 21)
	if _claims != null and not _claims.zone.is_empty():
		center = _claims.zone.center; level = _claims.zone.zoom
	if fly: _camera.fly_to(float(center[0]), float(center[1]), level)
	else: _camera.frame_center(float(center[0]), float(center[1]), level)

func _retry_map() -> void:
	if _selector != null and not _selector.busy and not _opening: _selector.retry()
	# The saved account could not be confirmed, or the home could not be read: ask the server again.
	var net := get_node_or_null("/root/Net")
	if _claims == null or _restoring: return
	if net != null and not _fake_claims() and net.account.signed_in() and not str(net.restore_error).is_empty(): _start_claims()
	elif not _claims.mine_known and not _claims.signed_out and not _claims._reading_mine: _claims.start()

func _preview() -> void:
	if _selector != null and not _opening:
		_entering = ""; _visit_view = {}; _preload_farm_view(); _selector.open_farm()
		_settle_unread()

func _enter_farm() -> void:
	# SEN-C-805: entering the farm keeps the home, so with the re-pick still open the question comes first.
	if _claims != null and _claims.repick and _own_farm_entry() and _selector != null \
			and _claims.status(str(_selector.selection.get("block_id", ""))) == "mine" and not _claims.bought(str(_selector.selection.get("block_id", ""))):
		_repick_then_enter = true; _show_dialog(_repick_dialog); _render(); return
	if _selector != null and not _opening and not _traveling():
		_entering = str(_selector.selection.get("block_id", "")); _visit_view = {}
		var mine: bool = _claims != null and _claims.status(_entering) == "mine"
		# SEN-C-779: a bought parcel opens on the release its own claim is on; the trip home is the first parcel's only.
		var bought: bool = mine and _claims.bought(_entering)
		_preload_farm_view()
		_selector.open_farm(_selector.home_release(str(_claims.plot_row(_entering).get("dataset_version", ""))) if bought else _home_release() if mine else "")
		_settle_unread()
		# C-188: the avatar walks home meanwhile (or stays there) and the iris closes on it once the farm is read.
		if mine and not bought and _selector.busy and _travel != null and _own_farm_entry() and _travel.depart(MapTravel.HOME, _card):
			_travel.hold = true; _preload_scene(HOST); _render()

## C-391: visits are offered signed in (the server's account), in a package that enters one's own farm.
func visits_on() -> bool:
	if not _own_farm_entry() or _fake_claims() or _claims == null or _claims.signed_out: return false
	var net := get_node_or_null("/root/Net")
	return net != null and net.get("client") is ApiClient and not str(net.client.token).is_empty()

## The server said "can't visit" for this parcel within VISIT_REFUSED_MS: its card offers Preview in 3D meanwhile.
func refused_visit(id: String) -> bool:
	return _visit_refused.has(id) and Time.get_ticks_msec() - int(_visit_refused[id]) < VISIT_REFUSED_MS

## Visit farm: the server decides (the visitor's view, parcel_visit.gd). Let in, the parcel's farm is read as a preview's
## is (from the release its owner's save belongs to, when still served) and opens as a visit; refused, the map stays and
## says why.
func _visit() -> void:
	if _selector == null or _opening or _traveling() or not _visit_asking.is_empty() or _claims == null: return
	var id := str(_selector.selection.get("block_id", ""))
	if id.is_empty() or _claims.status(id) != "other": return
	_visit_asking = id; _render()
	var net := get_node_or_null("/root/Net")
	var api := Visit.new(net.client if net != null else null, str(_claims.api.get("dataset")))
	api.request = visit_request
	var r: Dictionary = await api.view(id)
	_visit_asking = ""
	if not is_inside_tree() or _leaving: return
	if _suspended or str(_selector.selection.get("block_id", "")) != id or _opening:
		_render(); return # the map moved on meanwhile: nothing opens
	if not r.ok:
		if r.code == Visit.UNAVAILABLE: _visit_refused[id] = Time.get_ticks_msec()
		show_toast(Visit.refusal_line(str(r.code), _owner_line(id)))
		_render(); return
	_visit_view = r.view
	_entering = ""
	_preload_farm_view()
	_selector.open_farm(_selector.home_release(str((r.view.parcel as Dictionary).get("dataset_version", ""))))
	_settle_unread()

## The owner as the full line names them: their nickname, else the parcel's name.
func _owner_line(id: String) -> String:
	var owner: String = _claims.owner_name(id) if _claims != null else ""
	return owner if not owner.is_empty() else str(_selector.selection.get("name", ""))

## One toast, the pill under the top bar (ToastLayer: a new one replaces the one showing).
func show_toast(text: String) -> void:
	if _toasts != null and not text.is_empty(): _toasts.show_toast(text, ToastLayer.Severity.INFO)

func _claim_selection() -> void:
	_confirm.hide(); _move_confirm.hide()
	if _selector != null and not _selector.selection.is_empty():
		_framed_home = str(_selector.selection.block_id) # The player is already looking at the parcel they claim.
		if _claims.repicking: _claims.repick_to(_selector.selection)
		else: _claims.claim(_selector.selection)

func _open_sign_in() -> void:
	if _claims == null or find_children("*", "AccountPanel", true, false).size() > 0: return
	# Loaded at run time: the panel uses the Net autoload, which scripts preloading this scene may not have yet.
	var panel: CanvasLayer = load(ACCOUNT_PANEL).open(self, "sign_in", "", true, true) # the v3 look (C-85 ④), in English (C-144)
	_camera.input_enabled = false
	var signed_in: bool = await panel.closed
	if not is_inside_tree(): return
	if signed_in: _account_changed()
	else: _render()

## The Washington Square pin (C-115): in packages that enter one's own farm, once the map shows; the card's Distance and Go
## need the home. Its card stands over the map's panels while it is open.
## C-232: the Aquatic Park pin likewise. C-438: the pizzeria's too, once the home's save (as last read) is at its level.
func _render_entry() -> void:
	if _entry == null: return
	var center = _claims.mine.get("center") if _claims != null and _claims.has_home() else null
	for e: Control in _places():
		e.camera = _camera
		e.visible = _own_farm_entry() and not _selector.manifest.is_empty() and not _suspended and not _leaving \
			and (e != _pizza or pizzeria_open())
		# SEN-C-721: a home still being read is not "no home"; an open card takes the home once it is read.
		e.set_home(center if Geo.valid_point(center) else [], _claims == null or _claims.mine_known or _claims.signed_out)
		if not e.visible: e.close_card()
	# SEN-C-629: the farm's Energy card asked for Jasmine (`Show on map`): Washington Square's card, once its pin shows
	# and the map is still. Back from the farm the iris opens first (a trip's way back, _traveling()); the ask waits for
	# it and is taken only when the card opens (V-2237: taken earlier, it was lost to the iris).
	if _focus_ready() and TownEntry.focus_asked(): _focus_town.call_deferred()

func _focus_ready() -> bool:
	return _entry != null and _entry.visible and not _suspended and not _leaving and not _traveling()

## SEN-C-629 (LOCK-08): opens Washington Square's place card and flies the map to its pin when it is off screen or
## under the card, as a tap on the pin does. Nothing walks or travels; Go stays the player's. The farm's ask is taken
## here, once; while the map is not ready it stays for the next render (the trip's `settled` renders again).
func _focus_town() -> void:
	if not _focus_ready() or not TownEntry.take_focus(): return
	for other: Control in _places(): if other != _entry: other.close_card()
	_entry.open_card()
	var at: Vector2 = _entry.screen_point()
	if at == Vector2.INF or not Rect2(Vector2.ZERO, _camera.size).has_point(at) or at.y > _camera.size.y * PIN_CLEAR_OF_CARD:
		_camera.fly_to(TownEntry.LON, TownEntry.LAT, _camera.zoom)

## The map's place pins that exist (Washington Square's, the pier's, the pizzeria's).
func _places() -> Array[Control]:
	var out: Array[Control] = []
	for e: Control in [_entry, _pier, _pizza]: if e != null: out.append(e)
	return out

## C-438 (LOCK-19 增补, Q-698): the pizzeria shows from the rules' farm level, judged by the home's save as last read
## (no save read yet, or another parcel's: hidden).
func pizzeria_open() -> bool:
	if home_farm.is_empty() or _claims == null or not _claims.has_home(): return false
	if str(_claims.mine.get("parcel_id", "")) != _farm_parcel: return false
	return int(home_farm.get("level", 1)) >= pizzeria_level()

static func pizzeria_level() -> int:
	var pizza = RulesSource.raw().get("pizza")   # C-750: the rules in use (the server's when it sent them)
	var level = pizza.get("min_level") if pizza is Dictionary else null
	return int(level) if (level is float or level is int) and int(level) >= 1 else PIZZERIA_MIN_LEVEL

## A place card (Washington Square's, the pier's or the pizzeria's) is open.
func _place_card_open() -> bool:
	return _places().any(func(e: Control): return e.is_open())

## A tap on the map: the Washington Square pin first (farm-dev's city map takes a pin's tap before the ground), else the
## building under it.
func _on_map_tap(point: Vector2) -> void:
	if _traveling(): # a tap while walking skips to the end (C-188, D-437 ④); nothing is picked meanwhile
		if _travel.walking(): _travel.skip()
		return
	for e: Control in _places():
		if e.visible and not _opening and e.hit(point * _camera.size):
			e.open_card(); return
	_selector.tap(point, _camera.zoom)

## While the card is open it stands over the map's panels and side keys; a pin low on the screen, where the card would
## cover it, flies to the middle first.
func _on_entry_card(open: bool, entry: Control = null) -> void:
	if entry == null: entry = _entry
	if open:   # one place card at a time (C-232: the pier's and Washington Square's; C-438: the pizzeria's)
		for other: Control in _places():
			if other != entry and other.is_open(): other.close_card()
	_hud.move_child(entry, -1 if open else 0)
	open = _place_card_open()
	_bottom.visible = not open; _locate.visible = not open
	_home.visible = not open and _claims != null and _claims.has_home()
	_render_phone()
	if not open or not entry.is_open(): return
	_camera.stop()
	var at: Vector2 = entry.screen_point()
	if at == Vector2.INF or at.y > _camera.size.y * PIN_CLEAR_OF_CARD:
		_camera.fly_to(entry.lon, entry.lat, _camera.zoom)

## Go on the Washington Square card: the 3D room above the map (AppRouter, as "Enter my farm"), trading through the home's
## parcel save. Back or the room's door returns here; the map then reads the save again for the guide's line.
## C-188: the avatar walks there first (map_travel.gd) while the room loads; the room opens once the iris has closed.
func _open_town() -> void:
	if not _own_farm_entry() or _claims == null or not _claims.has_home() or _opening or _profile != null or _traveling(): return
	var card: Control = _entry.card if _entry.is_open() else null
	if _travel != null and _travel.depart(TOWN, card, card.get_node_or_null("Sheet") if card != null else null):
		_preload_scene(ROOM); _render(); return
	_entry.close_card()
	await _enter_town()

func _enter_town() -> void:
	await _enter_place(ROOM)

## C-232: Go on the Aquatic Park card: the pier above the map (parcel_pier.tscn), fishing into the home's parcel save; the
## avatar walks there first as to Washington Square.
func _open_pier() -> void:
	if not _own_farm_entry() or _claims == null or not _claims.has_home() or _opening or _profile != null or _traveling(): return
	var card: Control = _pier.card if _pier.is_open() else null
	if _travel != null and _travel.depart(PIER, card, card.get_node_or_null("Sheet") if card != null else null):
		_preload_scene(PIER_ROOM); _render(); return
	_pier.close_card()
	await _enter_place(PIER_ROOM)

## C-438: Go on the North Beach Pizzeria card: the pizzeria above the map (parcel_pizzeria.tscn); the avatar walks there
## first as to Washington Square.
func _open_pizzeria() -> void:
	if not _own_farm_entry() or _claims == null or not _claims.has_home() or _opening or _profile != null or _traveling(): return
	var card: Control = _pizza.card if _pizza.is_open() else null
	if _travel != null and _travel.depart(PIZZERIA, card, card.get_node_or_null("Sheet") if card != null else null):
		_preload_scene(PIZZERIA_ROOM); _render(); return
	_pizza.close_card()
	await _enter_place(PIZZERIA_ROOM)

## One of the map's 3D spaces (the Washington Square room, the pier, the pizzeria) over the map, trading through the home's save.
## SEN-C-598: the room and the pier get the home's save for their phone button; the pizzeria has none (SEN-C-591#4).
func _enter_place(path: String) -> void:
	if _claims == null or not _claims.has_home(): _travel_back(); return
	var home: Dictionary = _claims.mine
	var args := {"store": _farm_store(str(home.parcel_id), str(home.get("dataset_version", ""))),
		"parcel_id": str(home.parcel_id), "return_context": {"center": Array(_camera.center), "zoom": _camera.zoom}}
	if path != PIZZERIA_ROOM: args[PhoneKey.ARG] = _phone_save()
	await _open_scene(path, args)

func _traveling() -> bool:
	return _travel != null and _travel.busy()

## The avatar's places (home's point, the Washington Square pin) and whether it shows: a package that enters its own farm,
## with a home. A new home (or none) puts it at home.
func _render_travel() -> void:
	if _travel == null: return
	_travel.camera = _camera
	var places := {}
	var center = _claims.mine.get("center") if _claims != null and _claims.has_home() else null
	if Geo.valid_point(center): places[MapTravel.HOME] = {"geo": center, "pin": null}
	if _entry != null and _entry.visible: places[TOWN] = {"geo": [TownEntry.LON, TownEntry.LAT], "pin": _entry}
	if _pier != null and _pier.visible: places[PIER] = {"geo": [_pier.lon, _pier.lat], "pin": _pier}
	if _pizza != null and _pizza.visible: places[PIZZERIA] = {"geo": [_pizza.lon, _pizza.lat], "pin": _pizza}
	_travel.places = places
	var parcel := str(_claims.mine.get("parcel_id", "")) if places.has(MapTravel.HOME) else ""
	if parcel != MapTravel.home_parcel:
		MapTravel.home_parcel = parcel; MapTravel.at = MapTravel.HOME
	_travel.shown = _own_farm_entry() and places.has(MapTravel.HOME)

## The card faded out as the trip set off: the place card closes, the parcel card steps aside until the trip is over.
func _travel_card_gone() -> void:
	if _travel.destination() == TOWN: _entry.close_card()
	elif _travel.destination() == PIER: _pier.close_card()
	elif _travel.destination() == PIZZERIA: _pizza.close_card()
	else: _travel_card = true; _render()

## The iris has closed on the place: its scene opens (the farm once read).
func _travel_closed(place: String) -> void:
	if place == TOWN: await _enter_town()
	elif place == PIER: await _enter_place(PIER_ROOM)
	elif place == PIZZERIA: await _enter_place(PIZZERIA_ROOM)
	elif not _farm_waiting.is_empty():
		var farm := _farm_waiting; _farm_waiting = {}
		await _open_farm_scene(farm)

## Back while walking, or the farm read failed: the avatar is back where it left; the scene's preload is dropped.
func _travel_cancelled(_place: String) -> void:
	_drop_preload()
	if _travel.destination() == MapTravel.HOME and _farm_waiting.is_empty() and _selector != null and _selector.busy: _drop_farm = true
	_farm_waiting = {}; _entering = ""
	_show_card()

## The place could not open (or the map came back): the iris opens from it and the avatar goes back where it left.
func _travel_back() -> void:
	if _travel == null or _travel.phase != MapTravel.Phase.CLOSED: return
	_drop_preload()
	_travel.come_back(_travel.destination(), _travel.origin())
	_show_card()

func _show_card() -> void:
	_travel_card = false
	if _card != null: _card.modulate.a = 1.0
	_render()

## T-02: the scene a trip goes to starts loading on the loader's thread as it sets off. Not where AppRouter loads on the
## main thread (sync_loads: the Compatibility renderer).
func _preload_scene(path: String) -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router == null or router.get("sync_loads") == true or not _preloading.is_empty(): return
	if ProfileWarmup.loading(): return   # SEN-C-871: not beside it (V-1294); the scene loads as it opens
	if ResourceLoader.load_threaded_request(path, "PackedScene") == OK: _preloading = path

## The preloaded scene when it is ready, else null; one still loading (or failed) is left to AppRouter to take (C-125).
func _take_preload(path: String) -> PackedScene:
	if _preloading.is_empty() or _preloading != path: return null
	_preloading = ""
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED:
		return ResourceLoader.load_threaded_get(path) as PackedScene
	var router := get_node_or_null("/root/AppRouter")
	if router != null and router.has_method("adopt_threaded_load"): router.adopt_threaded_load(path)
	return null

func _drop_preload() -> void:
	if not _preloading.is_empty(): _take_preload(_preloading)
	_settle_farm_view(false)
	_drop_ahead()

## C-300: the parcel's layout starts on a worker thread as soon as its data is read (farm_layout_job.gd), alongside the
## parcel's scene's load while the walk home ends; the parcel takes it once its scene is up. Not under sync_loads
## (LayoutJob.available; C-301: there the parcel starts its layout on a worker thread once its scene is up).
func _lay_out_ahead(farm: Dictionary) -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router == null or router.get("sync_loads") == true: return
	if not _ahead_farm.is_empty(): LayoutJob.drop(_ahead_farm) # another parcel's; the script warm gave is kept
	_ahead_farm = farm.duplicate(true)
	LayoutJob.start(_ahead_farm)

## The parcel started ahead will not open from here (its trip called off, the host never opened, the map gone).
func _drop_ahead() -> void:
	if not _ahead_farm.is_empty(): LayoutJob.drop(_ahead_farm)
	_ahead_farm = {}
	LayoutJob.release()

## C-289: the parcel's own scene, most of entering a farm (about 1.8 s of loading on a desktop, many times that on a
## phone), starts loading as the farm is asked for, alongside its read and the walk home, instead of once the host has
## opened. The host then finds it loaded, or joins the load still under way. Under sync_loads too, unlike
## _preload_scene (C-301: there a threaded load finishes as on Vulkan, AppRouter.sync_loads).
## C-300: the layout's scripts first, on their own (farm_layout_job.warm: never loaded alongside this scene, V-1294), so
## the layout started on the farm's read has them; the scene then (_request_farm_view). Under sync_loads warm has
## nothing to load (no layout is started ahead there), the scene at once.
func _preload_farm_view() -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router == null or _view_loading or _view_queued or _farm_view != null: return
	if ProfileWarmup.loading(): return   # SEN-C-871: not beside it (V-1294); the host loads the scene as it opens
	_view_queued = true
	if not LayoutJob.warm(_request_farm_view): _request_farm_view()

## The parcel's scene starts loading, unless it was called off (or the host took over) while the layout's scripts loaded.
func _request_farm_view() -> void:
	if not _view_queued: return
	_view_queued = false
	_view_loading = ResourceLoader.load_threaded_request(FARM_VIEW, "PackedScene") == OK

## The farm opens (`keep`: held until back on the map, so the host's own request finds it loaded) or was called off.
## A load still under way is left to AppRouter to take (C-125); `hand_over` false keeps it here meanwhile (the host has
## not asked for it yet: AppRouter would drop it once done, and the host load it all again).
func _settle_farm_view(keep: bool, hand_over := true) -> void:
	if not keep: _farm_view = null
	# Not asked for yet (the layout's scripts still loading): called off, or left to the host's own request once up.
	if hand_over or not keep: _view_queued = false
	if not _view_loading: return
	if ResourceLoader.load_threaded_get_status(FARM_VIEW) == ResourceLoader.THREAD_LOAD_LOADED:
		_view_loading = false
		var packed := ResourceLoader.load_threaded_get(FARM_VIEW) as PackedScene
		if keep: _farm_view = packed
		return
	if not hand_over: return
	_view_loading = false
	var router := get_node_or_null("/root/AppRouter")
	if router != null and router.has_method("adopt_threaded_load"): router.adopt_threaded_load(FARM_VIEW)

## Nothing was asked for (the selector was busy, nothing selected): the early load is called off.
func _settle_unread() -> void:
	if not _selector.busy and not _opening and not _suspended: _settle_farm_view(false)

func _exit_tree() -> void:
	_drop_preload()
	UiPalette.use_dynamic_farm(false)
	if _profile != null or _profile_waiting: FarmWarmup.paused = false   # SEN-C-879: the profile goes with the map

## The map has no player of its own, so after a cold start nothing had loaded the saved outfit and the profile's figure
## stayed blank ~3 s on its first open (C-133): its parts start loading on the loader's threads as the map opens.
func _warm_outfit() -> void:
	var avatar := get_node_or_null("/root/Avatar")
	if avatar != null: avatar.warm_saved_outfit()

## The profile over the map (C-128; from the account chip since C-293): the map's panels hide and its camera holds still
## until it closes. A tap while the saved outfit is still loading (just after a cold start) holds the chip until it has loaded, frame
## by frame, so the profile opens with its figure, never with an empty frame for it (C-133). It waits
## profile_wait_seconds at most: a load that never ends opens the profile all the same (C-135).
## SEN-C-879: so does the profile's script while its warm-up has not got it in (profile_warmup.gd): until its load on the
## loader's thread is done, else as long as the outfit at most. Taken or loaded on this thread meanwhile, it stood the map
## still 4–9 s on a phone's first run (V-3160). And so does a model the farm's warm-up is reading (FarmWarmup.reading(),
## one at a time) or a figure's shader it has made still compiling (FarmWarmup.figures_compiling()); it pauses from the
## tap until the profile closes (FarmWarmup.paused). The profile's first frame waited for them on a phone's first run,
## 11–13 s after the map showed: 1.7–1.8 s against 0.3 s.
## SEN-C-880: the script's load waited for profile_load_wait_ms at most: still loading then, the chip comes back and the
## profile does not open. Android Back meanwhile calls the profile off (it asked Quit game? and the profile then opened
## over it).
func _open_profile() -> void:
	if _profile != null or _opening or _leaving or _suspended or _profile_waiting: return
	FarmWarmup.paused = true
	var avatar := get_node_or_null("/root/Avatar")
	var outfit := func() -> bool: return avatar != null and avatar.warming()
	var warming := func() -> bool:
		return outfit.call() or ProfileWarmup.pending() or FarmWarmup.reading() or FarmWarmup.figures_compiling()
	if warming.call():
		_profile_waiting = true; _profile_called_off = false; _render()
		var start := Time.get_ticks_msec()
		var limit := int(profile_wait_seconds * 1000.0)
		var waited := func() -> int: return Time.get_ticks_msec() - start
		while is_inside_tree() and not _profile_called_off and (warming.call() and waited.call() < limit
				or ProfileWarmup.loading() and waited.call() < profile_load_wait_ms):
			await get_tree().process_frame
		_profile_waiting = false
		var timed_out: bool = is_inside_tree() and outfit.call()
		var loading := ProfileWarmup.loading()
		print("PARCEL_PROFILE_WAIT ", JSON.stringify({"ms": waited.call(), "timed_out": timed_out, "loading": loading,
			"called_off": _profile_called_off}))
		if not is_inside_tree(): return
		_render()
		if _profile != null or _opening or _leaving or _suspended or _profile_called_off or loading:
			FarmWarmup.paused = _profile != null
			return
	var view := Vector3.ZERO
	if _camera != null: view = Vector3(float(_camera.center[1]), float(_camera.center[0]), float(_camera.zoom))
	_profile = ProfileWarmup.profile().open(self, view, _profile_home())
	_profile.closed.connect(_profile_closed)
	_profile.account_deleted.connect(_signed_out.bind(ACCOUNT_DELETED))
	_profile.signed_out.connect(_signed_out) # Settings › Sign out (C-293)
	_hud.hide()
	if _camera != null: _camera.input_enabled = false
	_render_account() # the chip is held while the profile is open

## The profile's `My farm` (C-108, ①): the player's home once there is one; its card flies the map home (My home).
func _profile_home() -> Dictionary:
	if _claims == null or not _claims.has_home(): return {}
	# SEN-C-754: the home's save as last read, for the profile's skills (none yet, or another parcel's: no skills).
	var farm := home_farm if str(_claims.mine.get("parcel_id", "")) == _farm_parcel else {}
	return {"name": "Your Home", "pressed": _go_home, "farm": farm}

func _profile_closed() -> void:
	_profile = null
	FarmWarmup.paused = false
	if _suspended or _leaving or _gated: return   # the sign-in panel shows the keys again once someone signs in
	_hud.show(); _render()

## The same save the parcel scene uses: the server, or the device stand-in with the development setting.
func _farm_store(block_id: String, dataset: String) -> RefCounted:
	if bool(ProjectSettings.get_setting(LOCAL_SAVE_SETTING, false)): return LocalFarmStore.new(block_id)
	var net := get_node_or_null("/root/Net")
	return RemoteFarmStore.new(net.client if net != null else null, block_id, dataset)

func _abandon() -> void:
	if _claims == null: return
	await _claims.abandon()
	# SEN-C-623: given up, the home's coins go; a new claim's save starts its versions again.
	if _claims != null and not _claims.has_home(): ParcelCoins.forget()

func _refresh_area() -> void:
	if _selector == null or _suspended or not _selector.map_ready or _selector.manifest.is_empty(): return
	if _camera.zoom < float(_selector.manifest.native_map.get("minzoom", 16)): return
	_claims.refresh_area(area_bbox(_camera))
	if _minis != null: _minis.recenter(_camera.center) # With more parts than allowed, the nearest are shown.

## The ground the camera sees as [west, south, east, north]. Tilted, the far edge reaches towards the horizon, so the
## box is held to the claim API's span around the centre (the near parcels, where the buildings are drawn).
static func area_bbox(camera: Control) -> Array:
	var west := INF; var south := INF; var east := -INF; var north := -INF
	for corner in [Vector2.ZERO, Vector2(camera.size.x, 0), Vector2(0, camera.size.y), camera.size]:
		var point: PackedFloat64Array = camera.screen_geo(corner)
		west = minf(west, point[0]); east = maxf(east, point[0]); south = minf(south, point[1]); north = maxf(north, point[1])
	var half := ClaimApi.MAX_BBOX_SPAN * 0.49 # Under the span after rounding.
	return [maxf(west, camera.center[0] - half), maxf(south, camera.center[1] - half), minf(east, camera.center[0] + half), minf(north, camera.center[1] + half)]

func _open_host(farm: Dictionary) -> void:
	if _leaving or _suspended or _opening: return
	if _drop_farm: _drop_farm = false; _render(); return # its trip was cancelled with Back (C-188)
	_lay_out_ahead(farm)
	# C-188: on the way home the farm opens once the iris has closed on it.
	if _travel != null and _travel.heading(MapTravel.HOME) and _travel.phase != MapTravel.Phase.CLOSED:
		_farm_waiting = farm; _travel.hold = false; return
	await _open_farm_scene(farm)

func _open_farm_scene(farm: Dictionary) -> void:
	if _leaving or _suspended or _opening: _drop_ahead(); _travel_back(); return
	# Only the player's own parcel, opened from "Enter my farm", in a package with `own_farm` is farmable.
	var own: bool = _own_farm_entry() and _entering == str(farm.block_id) and _claims != null and _claims.status(_entering) == "mine"
	_entering = ""
	# C-391: a parcel the server just let the player visit opens as a visit (read only, its room), else as a preview.
	var visit: Dictionary = _visit_view if not own and str(_visit_view.get("parcel", {}).get("parcel_id", "")) == str(farm.block_id) else {}
	_visit_view = {}
	_settle_farm_view(true, false)
	var args := {"farm": farm, "dataset": farm.dataset_version, "block_id": farm.block_id,
		"return_context": {"center": Array(_camera.center), "zoom": _camera.zoom}}
	if own: args.own_parcel = true
	elif not visit.is_empty():
		args.visit = visit
		args[PhoneKey.ARG] = _phone_save() # SEN-C-598: the visitor's own phone on another player's farm
	else: args.preview_only = true
	await _open_scene(HOST, args)
	_settle_farm_view(_suspended) # the host is up with its own request now (held), or it never opened (let go)
	if _suspended: _ahead_farm = {} # the host has it now (it drops it if it goes before taking it)
	else: _drop_ahead()

## C-401: Localization's Chinese warm-up still reading the system's font list (AppRouter.font_list_read).
func _font_list_reading() -> bool:
	var l10n := get_node_or_null(^"/root/Localization")
	return l10n != null and l10n.has_method(&"cjk_warming") and l10n.cjk_warming()

## Opens a 3D scene above the map through AppRouter: the parcel (dynamic_farm_host) or the Washington Square room. The map's
## occlusion colour is set first; the map goes opaque only once the router really pushes the scene (suspend).
## C-188: after a trip (the iris closed on `place`) a scene preloaded in time is pushed at once; else its loading layer
## stands on the iris's colour. Back on the map the iris opens from the place (resume); a scene that never opened sends
## the avatar back where it left.
func _open_scene(path: String, args: Dictionary) -> void:
	var place: String = _travel.destination() if _travel != null and _travel.phase == MapTravel.Phase.CLOSED else ""
	if _bridge == null or not _bridge.supports_surface_opacity() or not _bridge.set_map_occlusion_color(OCCLUSION_COLOR):
		_travel_back(); _render()
		_set_hint("Use the latest Dynamic Farm preview build."); return
	var router := get_node_or_null("/root/AppRouter")
	if router == null or not router.has_method("open_instance"):
		_travel_back()
		_set_hint("This preview is missing its scene router."); return
	_opening = true; _render()
	var english_args := args.duplicate()
	english_args[LoadingLayer.ENGLISH_UI] = true # its loading layer in English as well (C-144)
	_inside = place
	# SEN-C-871: the profile's script still loading on its thread goes first (V-1294); SEN-C-878: waited for by the router
	# under the scene's loading layer, not on the map with nothing over it. No preload meanwhile. SEN-C-880: the router
	# asks ProfileWarmup itself, so a map gone meanwhile does not let the load start beside it.
	var profile_loading := ProfileWarmup.loading()
	var packed := _take_preload(path) if not place.is_empty() and not profile_loading else null
	# C-401: not pushed at once while the system's font list is still being read (AppRouter.font_list_read): opened
	# through the router then, which waits for it under its loading layer.
	var reading: bool = router.has_method("font_list_read") and _font_list_reading()
	if packed != null and not reading and router.has_method("push_packed") and router.push_packed(packed, english_args) != null: pass
	else:
		# C-289 (the owner's C-289#6): the farm loads on the map picture, as its own loading layer (the host's) goes on.
		if not place.is_empty() and path != HOST: english_args[LoadingLayer.BACKDROP] = Color(OCCLUSION_COLOR)
		await router.open_instance(path, english_args, ProfileWarmup.loading)
	_opening = false
	if not _suspended:
		# Loading cancelled/failed before a host became top, or Back already returned here.
		_restore_surface_mode()
		_inside = ""; _travel_back()
		_render()

func suspend() -> void:
	# AppRouter invokes this when it actually pushes another scene.
	_suspend_map(_opening)

func _suspend_map(committing_preview: bool) -> void:
	_suspended = true
	_presentation_epoch += 1
	if _travel != null and not committing_preview: _travel.reset() # a walk (or its arrival) left for the background is called off
	if _camera != null: _camera.stop()
	get_viewport().transparent_bg = false
	if _bridge != null: _bridge.set_map_occlusion_color(OCCLUSION_COLOR)
	if committing_preview and _bridge != null:
		_surface_opaque_requested = _bridge.set_godot_surface_opaque(true)
	if _selector != null: _selector.pause()
	if _claims != null: _claims.pause()
	if _minis != null: _minis.pause()
	_hud.hide(); process_mode = Node.PROCESS_MODE_DISABLED
	_record_presentation("covered", _presentation_epoch)

func resume() -> void:
	if _leaving: return
	_suspended = false; process_mode = Node.PROCESS_MODE_INHERIT
	if _gated: return # Back to the sign-in panel; the map loads once someone signs in (C-146).
	_hud.visible = _profile == null # Back from the dressing room: the profile is still over the map.
	_farm_fresh = false # Back from the parcel: its save has moved on.
	_farm_view = null
	# C-188 (R-01..R-03): back from a trip's scene the iris opens from its place, where the avatar now stands.
	if _travel != null and not _inside.is_empty():
		_travel.come_back(_inside, _inside); _inside = ""; _show_card()
	# C-243: the account went while the parcel was open (deleted on its profile): the sign-in panel, not the map for no one.
	if account_gone():
		_signed_out(ACCOUNT_DELETED if get_node("/root/Net").deleted_here else ""); return
	_presentation_epoch += 1
	if _bridge != null:
		get_viewport().transparent_bg = true
		_restore_surface_mode()
		_bridge.set_map_visible(true); _camera._changed()
	if _selector != null: _selector.activate()
	# Re-reads the player's parcel; a guest sign-in that failed earlier (offline, rate limited) is retried here.
	if _claims != null: _start_claims()
	_record_presentation("map", _presentation_epoch)
	show_toast(Visit.take_notice()) # C-391: back from a visit the room ended or refused at its door

func _restore_surface_mode() -> void:
	if _surface_opaque_requested and _bridge != null:
		_bridge.set_godot_surface_opaque(false)
	_surface_opaque_requested = false

func _record_presentation(stage: String, epoch: int, settle := 0.0) -> void:
	if _bridge == null: return
	if settle > 0.0:
		await get_tree().create_timer(settle).timeout
		if not is_inside_tree() or epoch != _presentation_epoch or _bridge == null: return
	_bridge.map_visibility_state() # Ask UI thread to refresh; its old return value is not an ACK.
	await get_tree().create_timer(0.2).timeout
	if not is_inside_tree() or epoch != _presentation_epoch: return
	var parser := JSON.new()
	var native: Dictionary = {}
	if parser.parse(_bridge.map_visibility_state()) == OK and parser.data is Dictionary: native = parser.data
	var state := {"stage": stage, "viewport_transparent": get_viewport().transparent_bg, "surface_opaque_requested": _surface_opaque_requested, "native": native}
	var router := get_node_or_null("/root/AppRouter")
	var top = router.top_instance() if router != null else null
	if is_instance_valid(top) and top.has_method("presentation_state"): state["host"] = top.presentation_state()
	# No parcel, player, credential or coordinates. Snapshot freshness is sample_uptime_ms, not a frame guarantee.
	_last_presentation = state
	for line in presentation_lines(state): print(line)
	# C-451: a dim that stays under the 3D scene (C-450) shows in this later line, not in the one taken mid-switch.
	if stage in ["covered", "covered_foreground"]: _record_presentation(stage + "_settled", epoch, _presentation_settle_s)

## C-451: Android keeps only the first 1024 bytes of a log line, so a snapshot is written as several lines, each a whole
## JSON object with its stage: the summary, then `native` (the plugin's state), `godot_view_chain` (the Godot picture's
## views up to the window) and `surfaces` (the map's). A part still too long goes out in numbered pieces.
static func presentation_lines(state: Dictionary) -> Array[String]:
	var stage = state.get("stage")
	var summary := state.duplicate(); summary.erase("native")
	var native: Dictionary = state.get("native", {}).duplicate()
	var parts := [["", summary], ["native", native]]
	for key in ["godot_view_chain", "surfaces"]:
		if native.has(key):
			parts.append([key, {"stage": stage, key: native[key]}]); native.erase(key)
	native["stage"] = stage
	var lines: Array[String] = []
	for part in parts:
		var prefix: String = "DYNAMIC_MAP_PRESENTATION " + ("" if part[0] == "" else part[0] + " ")
		var text := JSON.stringify(part[1])
		if text.to_utf8_buffer().size() <= PRESENTATION_LINE_BYTES:
			lines.append(prefix + text); continue
		var pieces: Array[String] = [""]
		var bytes := 0
		for character in text:
			var size := character.to_utf8_buffer().size()
			if bytes + size > PRESENTATION_LINE_BYTES - 16: pieces.append(""); bytes = 0
			pieces[-1] += character; bytes += size
		for index in pieces.size():
			lines.append("%s%d/%d %s" % [prefix, index + 1, pieces.size(), pieces[index]])
	return lines

func _leave() -> void:
	if _leaving or _opening: return
	if _traveling(): _travel.cancel(); return # Back while walking calls the trip off (C-188); later it waits
	_leaving = true
	suspend()
	_finish_leave.call_deferred()

func _finish_leave() -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router != null and router.top_instance() == self: router.pop_instance()
	elif _bridge != null and _bridge.move_task_to_back():
		_leaving = false
		# Remain paused until APPLICATION_RESUMED, rather than reloading behind the departing task.
	else: _quit_preview()

func _quit_preview() -> void:
	get_tree().quit()

func is_back_navigation_locked() -> bool:
	if is_instance_valid(_age_page): # C-531: Back closes Born in …?, else leaves the app as on the sign-in panel
		if _age_page.get("confirm") != null: _age_page.call("_change")
		elif _bridge == null or not _bridge.move_task_to_back(): _quit_preview()
		return true
	if _gated: # Back on the sign-in panel leaves the app (C-146); the map behind it never opened.
		if _bridge == null or not _bridge.move_task_to_back(): _quit_preview()
		return true
	if is_instance_valid(_profile):
		_profile.back()
		return true
	if _profile_waiting: # SEN-C-880: Back while a tap waits for the profile calls it off (_open_profile)
		_profile_called_off = true; return true
	if phone_key != null and phone_key.close_phone(): return true # SEN-C-598: the phone closes first, as on the farm
	if _traveling(): # Back while walking calls the trip off (C-188); past the arrival it waits for the scene
		_travel.cancel(); return true
	for e: Control in _places():
		if e.is_open():
			e.close_card(); return true
	# C-293: an open dialog goes first, as its Cancel (or Later) would; then, on the first page, QUIT_ASK before leaving.
	for dialog in [[_quit_confirm, _cancel_quit], [_confirm, _cancel_claim], [_move_confirm, _cancel_claim], [_repick_dialog, _close_repick],
			[_celebration, _close_celebration], [_welcome, _close_welcome]]:
		if dialog[0] != null and dialog[0].visible:
			dialog[1].call(); return true
	if _leaves_app() and _quit_confirm != null and not _leaving and not _opening:
		_show_dialog(_quit_confirm); _render(); return true
	_leave(); return true

## Back here leaves the game, not a page pushed over another (the map is the package's first page; development runs may
## push it over another scene, which Back goes back to as before).
func _leaves_app() -> bool:
	var router := get_node_or_null("/root/AppRouter")
	return router == null or router.top_instance() != self

func _notification(what: int) -> void:
	if not is_node_ready() or _selector == null: return
	if what == NOTIFICATION_APPLICATION_PAUSED and not _suspended: _suspend_map(false)
	elif what == NOTIFICATION_APPLICATION_RESUMED and _suspended:
		var router := get_node_or_null("/root/AppRouter")
		if router == null or router.top_instance() in [null, self]: resume()
		else: _record_presentation("covered_foreground", _presentation_epoch)
