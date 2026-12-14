# Dynamic farm 3D art preview

This scene consumes one verified schema4 payload. It does not fetch data, claim a parcel or call P0Runtime. Only with `own_parcel` (below) does it farm and save. The host owns map visibility, dataset/identity checks, loading/error panels and navigation.

Instantiate `dynamic_farm.tscn`, call `setup({farm, dataset, block_id, preview_only:true, return_context})`, connect `preview_ready(summary)`, `preview_error(message)` and `back_requested`, then add it to the tree. The ready summary uses `dataset` and `block_id`; it is emitted only after the player mesh and scenery/shadow preparation are ready. The scene has its own ready-state Back button. Back emits once; the host pops its wrapper. `suspend()` / `resume()` yield and restore this scene's input, canvas, camera and environment.

Grid coordinates remain local to the generated orientation. A single origin/centre translation is applied consistently to the ground, props, masks and actor. Normal framing uses the existing 43° pitch / 14.5° yaw / KEEP_WIDTH and player scale. `set_review_overview()` is a diagnostic capture hook, not a replacement for the normal player camera. Pinch zoom runs from 0.8 to at least 1.4 and on until the whole yard (every core cell) fits around the view's middle, capped at 12 (C-288, `zoom_out_limit()`); in the placement / Move preview and the arrange mode two fingers pan and zoom the camera and never move the preview or pick a building (details `docs/plans/C-288.md`).

Shared `modules/dynamic_farm/farm_data.gd` is byte-identical to the r4 2D integration head `a0b842fe3677c749d7adcd03dba0cb8d9a29214a`. It validates RLE, capabilities, protected corridors, counts and budgets; geometric agreement/IoU against the public source is a producer responsibility. The sparse walker keeps outside cells impassable and checks the full body circle at corners. Full-mesh boxes with body clearance reserve space for layout and connectivity only. Walking uses the fixed 0.3m avatar disc against the final instances’ inventory cylinders, lying capsules or oriented boxes; on contact it keeps the movement along the touched face and drops only the inward part. Tree profiles fit the low trunk (pine_03: the smallest cylinder covering its three buttress roots); flowers and grasses do not block. All scenery layers bind the same profiles through `Scenery.build(plan, walk)`. Adjust `collision_fit_fraction` in the inventory (0.8–1.0 of the fitted primitive). Inspect the actual walker shapes with `--debug-collisions`. Placement rejects blocked connectivity instead of editing masks.

Art comes from the approved inventory/recipe in `assets/dynamic_farm`. Only the 13 listed existing `assets/farm/art/wild_pz_*.glb` files are used, with original pivots, uniform 0.85–1.0 scale, role caps, deterministic xorshift32 seeds and spatial batches. Extension scenery still avoids core/protected cells. Since C-20 it is grouped (`outer_groves` in the recipe): rear-half tree groves with overlapping canopies and young pines, shrub thickets, rock piles with smaller companion stones and flowers, and flower clumps; trees stay in the rear half and solid props use quarter-turn yaw so their reservation stays tight. Group members may share their own group's reserved cells. The placement budget replays the previous approved scatter (`499-v2-schema4`, solid models only) on a separate walker; the new layout never reserves more cells than that layout did on the same parcel. Per Q-19 a previously walkable cell may only be lost under a new blocking prop's own fitted profile; every other cell, the spawn, entry, core and protected corridors stay reachable and the walkable total does not shrink. Placement keeps the full-flood semantics but checks connectivity incrementally (only the clear neighbours of newly reserved cells must still reach one another). The summary reports groups and budget under `outer`. Nothing is harvestable yet. A separate layer places weeds, stones, bushes and trees inside distinct core cells (12.5% of core cells as instances by default), excluding the spawn/entry neighbourhoods. Since C-44 a core tree (`wild_pz_pine_03`) takes a 2×2 block at the outer grove tree scale (0.85–1.0, quarter-turn yaw), centred on the block; its crown stays over the block and a ring of open core cells that no other prop takes, so it never covers another prop or leaves the core. Per Q-16 its stones, bushes and trees block with the same model-fitted profiles, scaled with the model; weeds do not. A blocking one only takes cells surrounded by open ground whose loss leaves every other cell connected to spawn. Its random stream is keyed by block ID and layer version. The preview summary reports its roles, batches, triangle count and layout hash under `core_obstacles`, separately from the original extension metrics. Cells, farming permissions and saves are unchanged. Ground/grid/skirt meshes are assembled from occupied cells; there are no custom shader changes. Existing meadow and GroundShade shaders are reused; since C-44 the backdrop's cumulus groups drift sideways (`CLOUD_DRIFT`, screen widths per second, advanced by the scene rather than shader `TIME`, so it holds still while the scene is suspended and has no hourly `TIME` rollover jump), each group wrapping while off-screen, with bounded per-chunk GLES masks and the existing no-real-time-sun-shadow rule. No interior water or new cliff obstacle is inferred from geo hints.

Colours (C-21) follow the owner's design image (C-43 attachment-210) first and image 1 (C-12 attachment-57) second: warm yellow-green grass, sand-yellow core soil, warm brown cliffs, a slightly warmer sun and a light sky without deep blue, so nothing reads as water. Ground colours, the grass mottle and the core grid colour are in the recipe's `surface`; values are albedos solved for this scene's sun and ambient. The 13 models are recoloured at runtime from the recipe's `prop_palette` (`farm_palette.gd`): only vertex colours change, the shared FarmArt material, geometry, collision profiles and layouts do not. Each placed instance picks a weighted variant (canopies green / yellow-green / gold / orange-red, two pine and shrub greens, pink or cream petals, warm grey rocks) from SHA256(asset|x_cm|z_cm), so a parcel shows the same colours on every opening; variants split batches by about a quarter more. A batch is one model colour variant in one 32-cell chunk (`Scenery.batch_key`); the review-only edge decor (`edge_decor_preview`) budgets its at most 4 new batches with the same key, so its planned count equals what is drawn. `Scenery.build` takes the recipe already read by `Scenery.plan` (`plan.recipe`), so one farm load reads `499-art-recipe.json` once. `tests/dynamic_farm/test_palette.gd` checks the mapping covers every model colour, adds no water blue and leaves layouts unchanged; it always includes the synthetic fixture parcel, and its reopen check compares outer and core props together and requires at least one drawn instance.

Packaging must include the scene, all `modules/dynamic_farm` scripts, both art JSON files, and the existing dynamically loaded inventory assets/imports plus existing avatar/farm/shader dependencies. Do not export only statically discoverable scene dependencies and accidentally omit JSON-driven GLBs. No new GLB/image bytes were authored.

Offline preparation: `python3 tools/dev/dynamic_farm/prepare_preview.py --output <temporary-directory> --cache-root <existing-imported-worktree>`. This stages an isolated user directory and existing imported resources; it never invokes editor/import. The AppRouter QA stub provides only the avatar loader's sync-load switch, not routing or network behavior. Run Godot only in a registered resource window, with an absolute deadline and per-PID cleanup.

Checks/tools: `tests/dynamic_farm/test_walk.gd`, `preview_probe.gd`, `lifecycle_probe.gd`, `motion_probe.gd`. Render the probe with `--script` after autoload initialization via its runtime `load()`, not a preload of the scene before autoloads exist. Movie Maker output is a fixed-step normal-speed art replay with scripted joystick input; use separate live frame measurements, and do not label it phone touch or GPU performance evidence.

The first review package contains ordinary 328/424 scenes in Mobile and Compatibility, repeatability/permission/placement checks over seven real plus two labelled synthetic samples, a concave-corner negative control, lifecycle checks and a protected-route walk. Complex-parcel rendered captures, Android host/map integration and device acceptance remain separate review gates. Technical art review: Shangguan; visual review: Huowu. No merge to PR-A or the pre-Nov-25 submission candidate is authorized by this scene.

## Own parcel farming (C-34)

`setup({..., own_parcel:true, farm_store?})` opens the owner's parcel for farming instead of a preview (the host passes both keys through; `preview_only` is then not required). `ParcelFarming` (`parcel_farming.gd`) adds the main key, the bag row, toasts, tilled soil and carrots (`parcel_crop_art.gd`, C-138, below) and a target-cell marker. The target is the cell in front of the player; a short tap on the ground picks a cell until the player moves. One press clears a core obstacle, tills, sows or harvests (owner decision Q-39, C-34#14): no Energy or coins; carrots ripen 60 s after watering (C-151; after sowing before it) by the store's clock; the first entry grants 1 Starter Spade (`hoe_starter`, named and drawn as the spade since C-649) and 3 Carrot Seeds once. The scene asks the store to enter only after `preview_ready` (building the scene blocks the main thread for seconds, which timed out a request started earlier, V-123); a lost request is retried once before the key shows Retry. A cleared obstacle leaves the walker and is redrawn out of the core layer (`Scenery.build(..., bind=false)`, `Walk.remove_prop`).

Rules and numbers: `assets/farm/data/dynamic_farm.json` (shared with the C-31 server; separate from the main farm) is read by `modules/dynamic_farm/parcel_farm.gd`, a copy of the server's farm state v1 and its commands. `parcel_space.gd` keeps the spatial rules on the client (C-37: the server checks the same core and protected path against its own copy of the parcel geometry): tilling only on core cells, refused outside the core (`Not farmland`), under a building (`House here`) and on the protected path (`On the path`). Schema 4 marks every core cell as reserved, so the protected path inside the core is derived: the shortest walk from the entry to the spawn widened by `PATH_HALF_WIDTH` (1) cell, plus the spawn's `SPAWN_CLEARANCE` (1) ring.

`farm_store` answers `enter()` and `send(base_version, commands)` with the farm, its version and `server_time`. By default the scene uses `parcel_farm_remote_store.gd`: C-31 `POST /parcels/mine/enter` (naming the dataset of the farm being opened, so a claim on an older dataset moves onto it: C-136) and `/parcels/mine/commands` through `Net.client` (it needs a signed-in client; a reply about another parcel is refused). `parcel_farm_local_store.gd` keeps the save in `user://dynamic_farm_local/` with the device clock; it is used only by tests or with the development setting `sensen/dynamic_farm/local_farm_save`, and is not save or server-time evidence.

Walking up and labour (C-73): a press walks the player beside the target before anything is sent. `modules/dynamic_farm/farm_path.gd` routes on the walker's own grid: a cell is open when the body fits at its centre (`Walk.clear_position`, the same parcel outline and fitted prop profiles the stick collides with) and a step between neighbouring centres, diagonals included, is taken only if the body fits all along it; legs are straightened where it still fits. The player stands on one of the 8 neighbours (sides preferred; for a tree, around its whole 2×2 block), faces the target and plays the main farm's labour clip for the verb (`AnimPlaceholders.clip_for`: `labour_clear`, `labour_till`, `labour_sow`, `labour_harvest`) for `ParcelFarming.LABOUR_S` (1.2 s), holding still. The command is sent as the clip starts and its result is shown as it ends. No route, or a walk that stalls, toasts `Can't reach it` and sends nothing; the stick cancels a walk. The parcel stays under a loading cover (`Loading your farm…`, or `Could not open your farm.` with Retry) until the save is applied, so cleared obstacles never show first. `tests/dynamic_farm/test_farm_path.gd` covers routes on a synthetic grid and on the r4 parcels.

Farming UI (C-74) reuses the main farm's UI kit read-only, without P0Ui, P0Runtime or Energy. The top bar (UI v3 since C-105) is a Ø36 glass Back (`UiGlassButton`, 44 hit area) and a glass capsule with the parcel's name over its status (`UiGlassCapsule`), 12 from the screen's sides at safe top + 8; on one's own parcel the parcel's coins (C-59) follow at its right in the v3 glass coin capsule, updated from each reply. `ParcelFarming` places the main farm's `UiQuickBar` and `UiActionKey` (switch key hidden: one action) exactly as `P0Ui._place_controls`; the key's tool badge shows the hoe while the bag holds it. Item, coin, Bag-end and bag-hero art is C-86's UI v3 art (`UiArt`, `assets/ui/v3`, C-105). The bar lists the bag (hoe, seeds, carrots, then any other named item) with live counts from each reply; Bag or a slot opens the UI v3 bag panel (C-105, `UiModalPanel`): a `Bag` tag, the bag's items in round `UiBagSlot`s three to a row (at least three rows), the tapped one ringed and named under them; the quick bar slides away while it is open (M-16). ✕, a scrim tap or Android Back (the host asks `close_modal()` first) close it (M-05). The bar follows the bag's order; its long-press drag (swap, Pin, Remove) is not supported here — the cells' drag gestures are not passed to the bar (C-74#39) — while taps and a swipe up still work. `announce_gains(gains, from)` shows one v3 `UiGainFloat` line per item (`+3 Carrot Seeds`) and flies each item into the Bag (`UiItemFly`, which bumps as it lands): the first-entry gift from the player, a harvest from its cell, an outer gather (C-60) from the picked object. Later gains in the parcel scene should call it rather than add their own. Items take their names from the P0 content table; parcel-only items are named in C-59's adapter `modules/dynamic_farm/parcel_items.gd` (the blueprints: `Cottage Blueprint`, C-74#33 / #34, and `Coop Blueprint`, with the existing recipe-card icon as a placeholder); icons come from the UI v3 item art where it has the item (`ParcelItems.ART`), else P0's; items with no name anywhere are skipped. While the house is being placed (`held`), the quick bar and the action key are hidden and the bag closes; the C-33 `Build Cottage` button is placed by `place_side_button` at the left on the action key's baseline, clear of the key and the bar. Refusals and errors stay toasts, above the bar. C-302 (SEN-C-294, owner SEN-Q-462) removes that side button (the Blueprints key since C-228) and `place_side_button`: the bottom-left above the bar is the stick's alone (LOCK-01 R1). The bag's band carries `Items · Blueprints` tabs (`UiPanelTabs`, LOCK-12 R2); the Blueprints page is the blueprint book (`blueprint_book.gd`, built by the scene's `blueprint_page()`), the Items page no longer lists blueprints. The bar's middle slots hold only the tools and the feeds, the key's tool badge is what the press uses and the bar frames it in gold, the Bag end's blue disc counts the blueprints that can be placed (LOCK-04 R3, LOCK-02 R4); tilled soil's Flatten is the second action's capsule left of the key (`UiSecondAction`).

Packaging must also include `assets/farm/data/dynamic_farm.json` and the P0 content table (`assets/p0/p0_content.json`, item names) with the P0 item icons; JSON is not found by static scene dependencies.

Tests: `tests/dynamic_farm/test_parcel_farming.gd` (rules, commands, spatial rules, local save) and `test_parcel_farming_scene.gd` (the real scene; optional `-- <farm.json>`), both headless in the private preview project. `test_parcel_farming_server.gd -- <base …/v1> <owner token> <farm.json>` runs the scene against a running C-31 server on its real clock (~70 s; the owner has claimed that parcel and not entered it yet).

Soil and carrot stages (C-138): `modules/dynamic_farm/parcel_crop_art.gd` draws every tilled cell as its own 1×1 soil block, dry or wet (wet is darker), and the carrot in seven stages after the owner's reference (C-134 attachment-1052, answer C-134#5 question 3): tilled soil (nothing sown), sowing, emergence, leaf growth, root shoulders, root thickening, maturity. Sowing to root thickening take a fifth of the growing time each (12 s of 60 s); maturity starts at `ripe_at`, exactly when Harvest opens. Stages come from the save's `planted_at` / `ripe_at` only, so the save format is unchanged and a carrot sown before the change lands in its stage. Seeds, growing time, yield and price are unchanged. Since watering (C-151, below) a watered carrot's cell is wet, tilled soil with nothing sown or a carrot not watered yet dry, and a carrot grows from its `watered_at`; the development setting `sensen/dynamic_farm/preview_wet_soil` draws every cell wet (`GATHER_QA_WET_SOIL=1` turns it on in the emulator QA package). The shapes are placeholders from the main farm's carrot meshes until C-139's art. Review captures: `tools/dev/dynamic_farm/crop_stages_probe.gd` (also writes a seeded save for the emulator package); notes in `docs/plans/C-138.md`.

## Well and pail (C-151, 0.4.5)

The owner's SEN-C-137#6 and #15: watering keeps a farm's crops together. A sown carrot sits on dry soil and counts no
time (`watered_at` null, `ripe_at` the server's `NEVER`); watered, it grows from that moment (the carrot's 60 s, the
seven stages of C-138) and its soil turns wet. Every farm gets one Well Blueprint and one Pail once
(`grants.watering` in `assets/farm/data/dynamic_farm.json`): a new player with the first-entry gift, an older farm on
its next entry; the save records it in `grants`. The well is a building type (C-150): 1×1 as P0's well, `well.glb`,
one at level 1 (more with farm levels, SEN-C-152), placed with `Build Well` like the cottage. At the well the key reads
`Fill` · `2 Energy` and draws a full pail (`draw_water`, `watering.pail_uses` 3, the save's `pail_water`; `Pail full`
when full); on a dry carrot it reads `Water` and uses one (`water`, free), `Pail empty` once the pail is spent, until
it is filled at the well again. Only the client knows the player stands at the well (the press walks there); the
server checks the well, the pail, its water, that the cell is sown and not watered, and Energy. A carrot sown before
watering (no `watered_at`) counts as watered and ripens on its own time. Fill and Water play SEN-C-153's
`draw` and `pour` with the pail in the right hand (`bucket_gesture.tscn`, `bucket_actions.tres` as the rig's `pail`
library), for their own lengths; the pail is put away when they end. The guide asks for the well and then
for water while a dry carrot waits. Shared cases: `tests/dynamic_farm/fixtures/watering_cases.json` (server and client).
Notes: `docs/plans/C-151.md`.

## Flatten (C-292)

The owner's SEN-C-277#2 item 1 and #9: tilled soil, sown or not, can be turned back into plain ground. The hoe picked in
the bag (the quick bar's hoe opens the bag on it) is in hand, as a seed picked there is the one the key sows (C-231);
then every tilled cell reads `Flatten` (free, so no price on the key; Till's earth colour and shovel). Picking the hoe
again, or a seed, puts it down. An empty cell flattens on the press (the till clip, a puff of dust); a sown one asks
first: `Flatten this plot?`, `The <Crop> here will be lost.`, `Cancel` / `Flatten` on the Energy card's
layer (a scrim tap or Back cancels). The server's `flatten` command needs the hoe and a tilled cell, costs no Energy and
gives none back for the tilling; a crop on the cell goes with no seed back, and only with `crop: true` (`HAS_CROP`
otherwise, so a stale screen never flattens a crop the player did not see). The ground can be tilled again. Shared
cases: `tests/dynamic_farm/fixtures/flatten_cases.json` (`tools/dev/dynamic_farm/flatten_cases.ts`); scene test
`tests/dynamic_farm/test_flatten.gd`.

## Farm levels (C-152, 0.4.5)

As P0's Homestead levels, Lv1 to Lv7 for now (`farm_levels` in `assets/farm/data/dynamic_farm.json`; Lv2–5 cost 100 /
300 / 600 / 1,000 coins since owner decision SEN-Q-282 (C-198, 0.4.6), materials as on SEN-C-152#14; a farm upgraded at
the earlier 40 / 60 / 70 / 80 keeps its level and coins; C-309 (0.4.8, SEN-C-306 §4.3, owner SEN-Q-468) adds Lv6 for 1,500
coins, 26 Timber and 20 Stone and Lv7 for 2,000, 32 and 24, which only raise Max Energy and open the 0.4.8 seeds: pineapple
and sweet potato from Lv5, strawberry Lv6, melon Lv7). Scott's greeting has `Upgrade Farm`, which opens the upgrade
sheet (`parcel_upgrade.gd`, P0's HOME-1 in the kit: NEED-TILEs for Timber, Stone and Coins in four equal columns, What
changes, the Upgrade key; short of anything it is a grey `Upgrade` and the amber tile shows the gap, C-704 / SEN-Q-1125);
Upgrade sends `upgrade_farm`. The server takes the next level's coins and materials (no
Energy) or refuses the whole batch (`NOT_ENOUGH` naming the first short material, then `NOT_ENOUGH_COINS`; `MAX_LEVEL`
at the top). Each level adds `energy.per_level` (10) to Max Energy; wells are 1 at Lv1, 2 from Lv3 and 3 from Lv5 (a
level's `buildings`), and Lv3 and Lv5 put one Well Blueprint in the bag (`gift`), which `Build Well` uses. Tilled cells
have no cap (owner SEN-C-137#10). The save's `level` is absent on older saves (Lv1) and kept across dataset moves.
Shared cases: `tests/dynamic_farm/fixtures/level_cases.json` (server and client). Notes: `docs/plans/C-152.md`.

## Market and carpenter (C-59)

Jasmine and Scott (`parcel_town.gd`) first opened over the map from two fixed entries, `Market` and `Carpenter`; since C-115 they stand in the Washington Square room (below). Both read and write that home's parcel save through the same store as the parcel scene: `read()` (`GET /parcels/mine`, no welcome gift) and `send()`. Jasmine introduces coins once per parcel on this device (`user://dynamic_farm_local/town.json`), then her `Sell` counter (`parcel_counter.gd`, built from the main counter's kit pieces; the main `P0CounterDrawer` is untouched) sells with the C-58 `sell` command at the rules' prices. Scott gives one Coop Blueprint with `claim_blueprint` once the parcel has sold something. Their looks are existing avatar parts, drawn by `P0KeeperPortraits.register_look`. The parcel's coins show in its top bar (C-74). Details and the copy draft: `docs/plans/C-59.md`; tests: `tests/dynamic_farm/test_parcel_town.gd`; review pictures: `tools/dev/dynamic_farm/town_shots.gd`.

## Outer gathering (C-60)

The outer trees, flowers and rocks of one's own parcel (the C-20 outer groves) can be picked by hand, as the owner answered C-30#29 question 4 (recorded C-30#36): no tool, one Timber (`wood`) per tree, one Wild Herb (`wild_herb`) per flower and one Stone (`stone`) per rock, back after 24 h of server time. Items, amounts, the respawn time and each kind's cap are `economy.gather` in `assets/farm/data/dynamic_farm.json`, which the C-58 server validates; `modules/dynamic_farm/parcel_gather.gd` reads the same block. Names and icons are the main farm's existing materials (`Timber`, `Wild Herb`, `Stone`); no item is new.

When the cell in front has no step to do and no cell was tapped, the main key turns to the outer object nearest the player (within `GATHER_REACH_M`, 1.2 m of its bounds on the ground, about a cell and a half) that the player faces most; a tap whose ray meets an object's bounds picks that object. The key reads `Gather` and the item name, `Gather · Move closer` for a tapped object out of reach, or `Regrowing · Ready in …` until it grows back. A press sends `{type:"gather", object}` without walking (the object is already in reach): with C-73's body the player faces it and plays the main farm's `harvest` labour clip, and the gain (`+1 Timber`) shows as the clip ends. Picked trees and rocks are redrawn faded (same model and pose, `gathered_prop.gdshader` washes out the vertex colours) and picked flowers, which never block, are hidden; the outer layer is redrawn when the picked set changes (`Scenery.build(..., bind=false)`), so the walk, the layout and collision stay exactly as loaded.

C-236 (SEN-C-234 design D-558, owner SEN-Q-345; numbers SEN-Q-342) replaces the single press, the `harvest` clip, MS-08's rock and the faded grey. The key reads `Chop` (tree), `Break` (rock) or `Pick` (wild herb) with the object's whole price (`Chop · 3 Energy`) and the axe, pick or hand badge. A press is one hit: C-235's `gather/labour_chop` / `labour_break` / `labour_pluck` clip with the tool in `GatherGrip`, and `GatherStage` stands the object's own gathering scene (`assets/dynamic_farm/gathering/*.tscn`) in for its batch instance: sways, scar stages (`>=` the approved thresholds), chips, leaves, shards, sparks, synthesised sounds (`assets/audio/gather`, from `tools/audio/gather_sfx.py`) and haptics. A tree takes 3 hits, a rock 2, a herb 1 (`economy.gather.sources.<kind>.hits`); holding the key keeps hitting. Hits before the last send nothing and are kept on the device for 30 s; the stick before a hit's contact takes it back. The last hit sends the one `gather` (its kind's whole `energy`, all its drops) while the tree falls away from the player, the rock breaks into four or the herb is pulled up whole. The log or stone pops out and the floats rise only once both the picture and the reply allow (`common.reward_gate`); the drop is pulled into the player, then flies into the quick bar. A refused last hit rewinds the object and gives nothing. Spent trees and rocks leave C-235's stump and scree (one `Spent_<model>` batch each); a picked herb leaves nothing (C-234#50). The yard's obstacles (Q4) are chopped, broken or pulled the same way (hits in `gather_presentation.json` `core_obstacles`); their last hit sends the unchanged `clear_obstacle`, and they fade out whole. All presentation numbers are in `assets/farm/data/gather_presentation.json`.

C-619 (LOCK-02 复议: owner SEN-C-610, its addition C-610#4 and the confirmed plan C-610#5) adds a second tap. The scene's tap goes to `ParcelFarming.tap`: the first tap on a thing only selects it, as before (`pick`: the dashed frame, the key showing it); a tap on the thing already selected, however much later, walks the player up to it and does it whole (`go`), then stops: a tree chopped down and a rock broken hit after hit (as with the key held), a yard obstacle cleared, a cell's one step (Till, Sow, Water, Harvest, Fill), a feeder's animals fed one by one until none is waiting. Another cell of the same yard obstacle or building counts as the same thing (`same_thing`). A tap within `RETAP_MS` (700 ms) of the last one and `RETAP_PX` (28, the double tap's recentre distance) of it on the screen is on what that one was on (the scene keeps its ray): while walking, the camera following the player and the double tap's recentre move the ground under a finger tapping twice in one place (V-2196). An outer object is walked up to a cell within reach of its bounds (`gather_stands`, 0.8 × `GATHER_REACH_M`). While something is being done (`doing`), a tap on another thing only moves the frame there and the key goes on showing what is being done; a second tap on it stops the walk at once, or the hits before the next one lands (nothing spent before the last hit), or waits for a command already out (priced once, as it lands), and then does the new thing. What cannot be done now is not walked to and stops what was under way, as at the pond's gathering points: the toast says why in the key's words (`Regrowing · 3h 12m`, `Growing · Ready in 4h`, `Pail empty`); where there is nothing to do (not farmland, the path, a house) a second tap does nothing. Short of Energy the player walks up and does nothing; the key reads `Need N Energy` (no Energy card). The stick stops it all. The main key works as before; the bag holds any amount, so there is no bag-full case on the farm. Prices and server commands are unchanged; the mine and fishing are not touched. Test: `tests/dynamic_farm/test_double_tap_scene.gd`.

Object ids follow C-58's contract (`docs/plans/C-58.md`): `<block id>:<outer_groves.version>:<model>:<x>,<y>:<ordinal>`, the origin's grid cell and the same model's ordinal in that cell in the drawn layout order. The ids lock the recipe's `outer_groves.version` (`outer-groves-v2`); a recipe whose version differs from `economy.gather.recipe_version` offers nothing to gather. `tools/dev/dynamic_farm/gather_qa_apk.sh` builds an emulator QA package (x86_64 or arm64-v8a, default the host architecture, `GATHER_QA_ABI` overrides; also runs on macOS) that opens one r4 parcel straight into one's own farm on the device save (`own_parcel_qa.tscn`); it is never a delivered package.

## First house (C-33, Q-40)

Built on the own-parcel farm above (Q-44: one entry, save and protected path for both). The welcome gift's
`blueprint_cottage` comes with the first entry only. C-150 (0.4.5) makes this any building type: the save keeps a
`buildings` list (type, lowest cell, quarter turns 0–3, the footprint it was built with, an id) and the rules'
`buildings` give each type its model name, blueprint, unturned footprint and limit per parcel; the client's
`modules/dynamic_farm/farm_building.gd` `KINDS` gives each type its model asset, wall profile and name. Only the
cottage (3×3, one per parcel) exists so far. While the bag holds a type's blueprint and the type is under its limit,
`Build <name>` (`Build Cottage`) opens placement (the farming key is held meanwhile): a press or drag moves the
see-through model (its middle cell under the finger); its cells fill green or red, grid lines fade over three core
cells round it, and the protected path's cells in reach show sand. The bottom is the shared `UiPlaceBar`
(`Cancel · Rotate · Build`, the three-key bar P0's Decorate uses); Rotate turns the preview a quarter in place
(0, 90, 180, 270°, the owner's SEN-C-134#22 question 3), a turn swapping the footprint's width and depth; the reason a
spot is refused shows above the bar. The preview starts unturned on the valid spot nearest the player, else turned (C-175). A fresh yard often has no room
for the 7×5 coop until some trees, bushes, rocks and weeds are cleared: with no valid spot the preview starts on the one
needing the fewest of them cleared (`FarmBuilding.start_spot`), and a spot refused only for core obstacles reads
`Clear the plants and rocks here first` instead of `Space taken`. Build sends
`place_building` (type, cell, turn) through `ParcelFarming.send`; it stands at once (no construction time). A refused
Build (`CELL_OCCUPIED`, `BUILDING_OVERLAP`) keeps the preview, judged again on the farm the reply brought. A
successful Build (C-114) pops the building in and puffs dust with the main farm's look-swap effect (`P0Fence.pop_in` /
`P0Fence.dust`, read-only): one puff at the middle and one at each corner and edge middle of the footprint
(`FarmBuilding.rim`), each `HOUSE_DUST_SCALE` (4) times the main farm's size. Buildings that come with the save
(reopening, a refused Build) just stand there.

Rules (`modules/dynamic_farm/farm_building.gd`, a building's `x/y` is the footprint's lowest cell): every cell core
(`Outside your yard`); none under an uncleared core obstacle (`ParcelFarming.obstacle_cells()`, every role, weeds
too), another building, a tilled cell or a crop (`Space taken`); none on `ParcelFarming.protected_path()` (the same
path tilling keeps clear), and every other walk cell still reaching spawn with the standing buildings counted
(`Keep the path clear`). The server (`server/src/parcels/farm.ts`) checks the same buildings, tilled cells and crops
and, with the parcel geometry (C-37), the core, the protected path and the yard's uncleared obstacles, with the turned footprint. The walls block through a model-fitted profile per type (the
cottage: walls and plinth below the eaves; C-19's walker), turned with the model, so the player walks along them and
stops at contact; the eaves, bench, woodpile and doorstep are not walls. A player standing where the walls go steps
out to the nearest clear point. Tilling is refused under every building (`House here`). A save from before C-150 has
only `house`: it reads as cottage 1 where it stood and facing as it did, and the server keeps `house` as the cottage's
mirror for 0.4.4 and older clients (their `place_house` is still the cottage). Without `own_parcel` (the art preview)
nothing of this shows.

`tools/dev/dynamic_farm/building_probe.gd` drives the real scene on the local save: entry, a valid spot turned
through the four turns, each refused spot, Build turned (three pop frames), the wall, reopen (`--headless`: states only).

## Coop, feeding and eggs (C-154, 0.4.5)

The coop is a building type of the C-150 rules: 7×5, one per parcel, for Scott's Coop Blueprint only, placed whole in
any of the four turns (`Build Coop`). The rules' `livestock` (in `dynamic_farm.json`, shared with the server) give its
three hens, the feed (one carrot, `energy.costs.feed` 1), the product (an egg `produce_seconds` 120 later), at most
`max_ground` 6 on the ground and the laying spots. The save's `drops` hold every egg, laid or due, with its hen, spot
and `ready_at`; `feed` writes one, `pick_up` takes a laid one into the bag once (ids from `drop_seq`, never reused).
The client's art is `assets/farm/data/dynamic_farm_art.json` (`modules/dynamic_farm/farm_livestock.gd`): the yard's
scene (SEN-C-155's `chicken_yard.tscn`; a placeholder of the parts and fence until it exists), its parts and fence
(walls; the front's opening is the entry, its walls pulled back so the player's centre passes `entry_clear_m`, 0.4 m), the hens' models and clips (SEN-C-156) and the egg's model. The yard's cells
are never farmed. `scenes/dynamic_farm/parcel_livestock.gd` walks the hens on the open floor (walk, peck, idle; they
step away from the player; a fed hen pecks at a feeder; a hen walks to her spot before her egg is due) and draws laid
eggs. Near a feeder the key reads `Feed` · `1 Energy`, unless a tapped cell has a step to do (the well's `Fill`, `Till`;
SEN-C-171, `test_parcel_farming_scene.gd`). An egg within 0.8 m of the player hops into them and flies on
into the Bag (`+1 Egg`). Numbers, the pickup and the copy await the owner (SEN-C-154#19); details in
`docs/plans/C-154.md`. Tests: `tests/dynamic_farm/test_coop.gd` (shared cases `fixtures/coop_cases.json` with the
server, walls, hens, pickup); captures: `tools/dev/dynamic_farm/coop_probe.gd`.

## Request Board (C-191, 0.4.6)

P0's system board at the Washington Square Travel Post: the room's board on the left wall (the kit's Fare Board,
`use_fee_board`) is a facility named `Request Board` (LOCK-07 v2). Tapping it walks there and opens the board drawer
(`parcel_board.gd`, through `parcel_town.gd` with no greeting): the page facts and one P0 `UiBoardCard` per request —
Track (`accept_request`), Deliver (`deliver_request`, tracked or not, once the bag holds enough) or the gap on the key
(LOCK-10) — and the request sheets after P0's BOARD-1 / 3 / DROPPED (`drop_request`). The rules are the `requests` of
`dynamic_farm.json` (server `server/src/parcels/requests.ts`, client `parcel_farm.gd`): 2 slots, refilled at once after
a delivery and 8 h after a drop, an open request swapped after 72 h, at most 6 a player day and 100 coins of completion
bonus; pay is Jasmine's price × count plus the completion bonus (C-197, owner SEN-Q-281 over SEN-Q-278: `floor_percent`
100); count and bonus by item and farm level (Lv3 and below / Lv4 on, `item_tiers`; a template may still carry its own
`tiers`, an item with none takes the shared ones); eggs only with a coop. The save's `board` and `requests_done` (the
sheep pen's unlock). Draws are a shared hash of the slot's own time, so a read and the next command see the same
requests. Copy: SEN-C-191#29; notes in `docs/plans/C-191.md` and `docs/plans/C-197.md`. Tests:
`tests/dynamic_farm/test_parcel_board.gd` (shared cases `fixtures/request_cases.json` with the server); emulator
package: `gather_qa_apk.sh` with `GATHER_QA_ENTRY=board`.

Seed aid (C-197, SEN-Q-281): with too few coins for one carrot seed, no seeds and no crops (bag or ground), opening
Jasmine's greeting sends `claim_seed_aid` once; the server gives 3 Carrot Seeds once a player day (`seed_aid` in
`dynamic_farm.json`, save `seed_aid_day`). Her greeting line says so; Trade stays her one key. Tests:
`tests/dynamic_farm/test_parcel_town.gd` (shared cases `fixtures/seed_aid_cases.json`); emulator package:
`GATHER_QA_ENTRY=aid`.

## First-visit guide (C-35, 0.4.2; C-61, 0.4.3)

`modules/dynamic_farm/parcel_guide.gd` reads the next step of the first ten minutes from the save alone, so a parcel
reopened halfway picks up at the same step: a Cottage Blueprint and no house -> `build`, a house and seeds ->
`till`, tilled soil with nothing on it -> `sow`, a dry carrot -> `well` (while its blueprint waits) or `water` (C-151,
before any other step and on any farm, so older farms hear of it too), a ripe carrot -> `harvest`; nothing while the carrot grows and
nothing once a carrot is in the bag or one has been sold. `ParcelFarming` shows it as the main farm's TipCard
(`UiTipCard`), centred under the top bar; it hides while the house is placed or the bag is open, and a tap closes it
until the next step. On the map, a package that enters one's own farm (`own_farm`) says where to go with nothing
selected (`Tap a building to choose your first home.` / `Tap your green parcel, then Enter my farm.`) and no longer
shows the preview's `Explore and walk. Farming actions come later.` Copy and screenshots: `docs/plans/C-35.md`.

0.4.3 (C-61) goes on from the first carrot, still from the save alone: a carrot in the bag and nothing sold yet ->
`sell` (at the Market); sold once and nothing gathered -> `gather`; something gathered in the bag that the Market buys
-> `sell_gathered`; gathered and sold -> `blueprint` (the Carpenter's coop blueprint); nothing once it is claimed. The
parcel's card says where to go; the map reads the home's save (`GET /parcels/mine`, no gift) on each return, and its
bottom card names the step done off the parcel (`Tap Washington Square to sell your carrot.` … since C-115), with nothing
selected or added under `Your home`. Copy and screenshots: `docs/plans/C-61.md`.

0.4.5 (C-175, the run-through of 0.4.5's content) replaces C-61's gathering loop after the first sale, since selling
what was gathered sold the Timber and Stone the farm upgrade needs: sold -> `blueprint`; the coop blueprint in the bag
-> `coop`; a coop never fed -> `feed` (with no carrot in the bag: `sow` / `till` with seeds, `buy_seeds` without);
a hen fed or an egg in the bag on a Lv1 farm -> `egg` (laid or not) / `sell_egg`; then `gather_upgrade` until the bag
holds Lv2's Timber and Stone, `upgrade` (at Scott's) after; nothing once the farm is past Lv1. A ripe carrot asks for
`harvest` before anything, a dry one with water left in the pail for `water_pail`. `ParcelGuide.stage` is the milestone
the phone's task rows follow (`ParcelTasks`: GET STARTED, TOWN, YOUR FARM). A tap on the coop's floor offers the
nearest feeder's Feed and walks there on the press. Copy: `docs/plans/C-175.md`.

0.4.6 (C-190, the run-through of 0.4.6's content) goes on past Lv1: no request delivered yet -> `request` (the Request
Board in Washington Square); then the barn: short of its 600 coins -> `barn_coins`, else `barn_blueprint` (Scott), the
blueprint in the bag -> `gather_barn` until its Timber and Stone are there, then `barn` (Blueprints); then the sheep pen:
its blueprint in the bag -> `gather_pen` / `sheep_pen`; else `feed_cows` first whenever the cows give nothing and the bag
holds their feed (the barn's `livestock.feed`, 5 corn since C-231), then short of 15 requests -> `pen_requests`, below Lv3 -> the upgrade's steps, short of 1,200
coins -> `pen_coins`, else `pen_blueprint`; a pen with no wool from it yet -> `gather_herbs` / `feed_sheep`; nothing once there is wool.
Sold wool leaves no trace, so the parcel drops that step once the device saw every row done. The phone adds REQUESTS &
ANIMALS (`Deliver a request`, `Build the Barn`, `Build the Sheep Pen`, `Feed the sheep`). Copy: `docs/plans/C-190.md`.

## Blueprint book (C-228, 0.4.7)

The owner's SEN-C-214 (building was linear, one `Build <name>` key at the bottom left, the rules' first type whose
blueprint is in the bag) and design SEN-C-227 D-555, accepted with R1, R2 and D1–D5 (SEN-Q-344). The key in the same
place and size (180 × 48 clay side key) is now `Blueprints` (`blueprint_book.gd` opens from it): the book's rolled
blueprint (`assets/ui/v3/hero/hero_blueprints.png`, also the book's hero) and a cream disc with the blueprints in the
bag, none drawn at 0; a change pops the disc (1 → 1.15 → 1 in 200). It shows on one's own loaded parcel while a
blueprint is in the bag or a building stands (R2), and hides under the book and a placement. The book is the bag's UI v3
modal panel (`Blueprints` tag, the hero, ✕, scrim, Back): one 248 × 128 card per type of the rules' `buildings` in that
order whose blueprint the bag holds (`book_entries()`), the list scrolling past 80 % of the screen. A card shows the
building drawn once at the farm's 43° / 14.5° angle (`blueprint_thumbs.gd`, a SubViewport per type) on blueprint paper with
`×N`, its name, its `materials` as NEED-TILE S in two equal columns and one key: `Place`, a grey `Place` when a material is
short (C-704 / SEN-Q-1125: the amber tile shows the gap; `build_gap` still words it) or `Farm Lv3 needed` (the level
whose limit allows one more; a type at a limit no level raises is left out). A grey key shakes and
flashes the short tile, nothing more. `No blueprints` alone when the bag has none. Place fades the book (120) into that
type's placement (`begin_placement(type)`), with the type's name in a dark glass chip under the avatar; Rotate turns
the model over 160 ms ease-out (the spot is judged at once). Build lands back on the farm; Cancel and Android Back in a
preview go back to the book where it was scrolled; Back in the book closes it. The camera and the player stay as they
are while placing (R1). Blueprints are no longer on the quick bar (D4; still in the bag). The guide's build, well, coop,
barn and sheep pen lines point at Blueprints (draft copy, PM finalises it, C-45). The server already took any blueprint in any order;
`server/test/parcels/farm.test.ts` and `parcels.test.ts` pin it and that a missing blueprint, a taken spot and short
materials refuse the whole batch with the save unchanged. The Arrange key, moving and storing: SEN-C-229, below.
Tests: `tests/dynamic_farm/test_blueprint_book.gd`; emulator package `GATHER_QA_ENTRY=book`. Notes: `docs/plans/C-228.md`.

## Moving and storing buildings (C-229, 0.4.7)

Design SEN-C-227 D-555 README §5 (figure 3), accepted with D1–D3 (SEN-Q-344). The server's `move_building {building,
x, y, rotation}` checks the new spot as `place_building` does, the building's own old cells not counting, and keeps its
animals, drops (saved by spot, so they go with it) and timers; `store_building {building}` gives back the blueprint and
the rules' `materials` (D1) and puts its laid drops in the bag; never the cottage (D3, `CANNOT_STORE`), never while a drop
is on its way (D2, `PRODUCING {ready_at}`). Both are free and owner only; `parcel_farm.gd` has the same rules
(`store_refusal`, `store_returns`), with the shared cases in `tests/dynamic_farm/fixtures/arrange_cases.json`
(`tools/dev/dynamic_farm/arrange_cases.ts`). While a building stands the book has a full-width `Arrange` key at the
bottom; it starts the arrange mode (`building_arrange.gd`): the farming UI away (M-16, the phone too), a marker over each
building (LOCK-07 icon button sizes, a four-way arrow, gold while selected), one `Done`; a drag pans. A tap on a marker or
a building's cells slides its card up: its picture, name, `3 Hens` / `1 Egg on the ground`, `Store` and `Move` (the
cottage: `Move`), Store greyed `Ready in …` while a drop is on its way. Store asks `Store <name>?` with what goes back
into the bag; stored, the building shrinks away with dust and a toast says `<name> stored`. Move hides the building and
its yard behind the placement preview (`Cancel · Rotate · Move`, its old outline in white dashes, its own cells free);
moved, it lands with the Build pop. Back folds the card, then ends the mode, as Done does.
Tests: `tests/dynamic_farm/test_building_arrange.gd`; captures `tools/dev/dynamic_farm/arrange_shots.gd`; emulator package
`GATHER_QA_ENTRY=arrange`. Notes: `docs/plans/C-229.md`.
C-247 (V-779): the card's facts follow the clock (a drop laid with the card up shows within the second); the farm's clock
goes on under a placement or Move preview (Energy `+1 in m:ss`, animals); a building put down over the player steps them
out to the nearest clear point the camera sees them at, not behind its roof (`seen`). Notes: `docs/plans/C-247.md`.

### The edit mode (SEN-C-800)

Design SEN-C-783 v3 (README attachment-9167), owner SEN-Q-1264 A; demolishing SEN-Q-1254 A. Storing is gone
(`store_building` retired): the arrange mode is the farm's edit mode, entered from the same `Arrange` key. What is moved,
turned or demolished is a draft on the phone (`building_arrange.gd` `moves` / `demolished`, drawn by the scene through
`ParcelFarm.layout_draft`): a building put down gets an amber dot on its marker; the card has `Demolish` (secondary) beside
`Move` (the cottage: `Move` only; SEN-C-816: a shed with animals is demolished too, its question lists them, e.g. `3 Hens`, and they go into the bag), a shed's name reads
`Coop · Lv 1`. Demolish asks `Demolish <name>?` with what comes into the bag (a fifth of building it again, the laid
drops; a fruit tree: `economy.demolish.sapling` of its sapling's price then and its ripe fruit, owner SEN-Q-1296 A) and, in grey,
what is on its way and will be lost; demolished, its place keeps a dashed outline and a restore
marker (grey while something stands there: `Space taken`). The bottom is `Done` with nothing changed, else
`Cancel · Save`; Cancel or Back with changes asks `Discard changes?` (`Keep editing` / `Discard`). Save sends one
`save_layout {moves: [{building, x, y, rotation}], demolish: [ids]}`, which the server judges as the final layout (two
buildings may swap) and applies whole or not at all; a refusal names the `building`. Not reached: the draft stays with
`Couldn't save. Try again.` above the bar; no answer in 10 s: the parcel is read; refused: the save's buildings back,
`Couldn't save · <reason>` and the refused building's marker ringed red. A Save still out after the read (it found nothing) holds the draft still until it answers (V-2849). Leaving the page or losing the room's connection
lets the draft go (`Changes not saved` once back). In the Move preview a finger on the preview drags it, one elsewhere
pans; two pinch (the owner on SEN-Q-1264). Tests: `tests/dynamic_farm/test_building_arrange.gd`, the shared
`arrange_cases.json`; captures `tools/dev/dynamic_farm/edit_mode_shots.gd`.

## Washington Square room (C-115)

The owner on C-103#17: no place icons on the map, one fixed 3D space entry in San Francisco, its look and interaction
after farm-dev. The C-59 `Market` and `Carpenter` buttons are gone. `town_entry.gd` draws farm-dev's Travel Post pin at
Washington Square Park in North Beach (37.8008, -122.4103, the park's centre; moved there from farm-dev's own Union
Square spot on C-115#30, beside C-130's starter area; `UiMapDestination` with the post's i-travel glyph and the short
name `Washington Square`), placed each frame through `geo_native_camera.gd`'s `geo_screen` (screen_geo's inverse, tilted too).
The map takes a tap on the pin before its building pick and opens the place card farm-dev opens for an outpost
(P0PlaceSheet's layout from the same kit pieces, without P0Ui): `Washington Square Travel Post`, `Market · Carpenter`, the
Distance from home and `Go`, × above its corner, a tap outside or Back closes it; the pin grows while selected. Without a
home the card says `Claim a home first.` and has no Go. Only in packages with `own_farm`.

Go opens `parcel_outpost.tscn` through AppRouter, as Enter my farm opens the parcel (the map goes opaque only once the
router pushes it). The room extends farm-dev's `P0Outpost` read only, with `use_runtime = false`: the post_office kit, the
post anchors, the door, the room camera and walking are farm-dev's (its top bar names it after the pin); no P0Runtime, P0Ui, session, online room or
voice starts, and no file of the main farm changes. Jasmine stands behind the counter (`npc_keeper`) and Scott where Sam
stands (`npc_sam`), in their C-59 looks; nobody else. The room drives itself: P0Ui's scene touchpad rebuilt on
`GestureArbiter` (stick, tap, double tap recenter, pinch), `p0_frame` each frame and the world prompts (UiNpcNameTag over
the heads, the door's i-door button opening into its `Map` strip; one open at a time, LOCK-07 v2). A tap on Jasmine or her
counter walks to the counter and opens her greeting (LOCK-16), Sell her counter; a tap on Scott walks to him and opens his
greeting; both trade through the home's parcel save as before (`store`). Back closes a greeting first, then walks out
through the door (farm-dev's rule); the door or the top bar's back returns to the map, which reads the save again.
Lock scope (C-115#9): LOCK-07 / 16 as on the main farm; Scott is no resident (no dialogue bar, LOCK-18) and the room
holds both roles (LOCK-19 is the main farm's). Tests: `tests/dynamic_farm/test_parcel_outpost.gd`, the map's pin and card
in `test_claim_controller.gd`, `geo_screen` in `test_map_camera.gd`.

## Aquatic Park pier (C-232)

The map's second place pin (`town_entry.gd` `pier()`: P0's coast pond glyph, short name `Aquatic Park`, card
`Aquatic Park Pier`, Distance, Go; copy as PM finalised it on C-232#28) at the Municipal Pier's foot (37.8066, -122.4242); one place card at a
time, Go travels there as to Washington Square (C-188) and opens `parcel_pier.tscn`. The pier reads SEN-C-233's model
(`scenes/aquatic_park/aquatic_park_pier.tscn`): its root's `Entrance` and the metadata contours `walk_polygon`,
`stand_polygon`, `fish_edge` and `water_polygon` (local x/z metres, C-233#72), the water height from its `Bay`; without
the model a straight stand-in pier with the same contours. The farm's camera (LOCK-24 ①), the room's touchpad (stick,
tap, double tap, pinch). A tap on the water walks to the spot that fishes nearest to the player and casts toward the
tap when it lies in front, else straight out (C-297, the owner on SEN-C-291: any edge near enough to the water, no fixed
spot; players may stand together, SEN-Q-465; `fishing.pier` in `dynamic_farm.json`, the server checks the cast's `spot`, details in
`docs/plans/C-297.md`, pictures `tools/dev/dynamic_farm/nearest_spot_shots.gd`); P0's FishingPresentation and fishing panel take over
(`parcel_fishing_panel.gd`, on the parcel save: `cast_line`, the reel on the cast's seed, `reel_line` replayed by the
server, `cancel_line`). The first visit sends `visit_pier` (the Starter Rod). The bait chip (bottom left, only with bait
in the bag) picks the next cast's bait. Jasmine buys the fish; since SEN-C-778 the rods and baits are sold at the pier's
own tackle stall (below). Rules and numbers: `docs/plans/C-232.md`; tests: `tests/dynamic_farm/test_parcel_fishing.gd`
(shared `fixtures/fishing_cases.json`), `test_parcel_pier.gd`, the pin in `test_claim_controller.gd` and
`test_map_travel.gd`, the shelf in `test_parcel_town.gd`; review pictures: `tools/dev/dynamic_farm/pier_shots.gd`.

## North Beach Pizzeria (C-438)

The map's third place pin (`town_entry.gd` `pizzeria()`: SEN-C-436's glyph, short name `Pizzeria`, card `North Beach
Pizzeria`, Distance, Go; copy as PM finalised it on C-438#15) on Columbus Ave (37.7993, -122.4079, C-431#19), the
dynamic farm's sixth outpost (LOCK-19 增补, the owner's SEN-Q-698). It shows once the home's save, as the map last read
it, is at the rules' `pizza.min_level` (1 since LOCK-19's review, SEN-Q-1231: from the start; SEN-C-437 had 2; 1 is also the default when the rules lack it), and gives way to Washington
Square's pin wherever the two would overlap on screen (`yields_to`; a pin that gave way takes no tap). Go travels there as
to the other two (C-188) and opens `parcel_pizzeria.tscn`: the Washington Square room's way of running (it extends
`parcel_outpost.gd`: touchpad, name tags, the door's i-door + `Map`, top bar, Back walking out) on SEN-C-436's room
(`scenes/north_beach_pizzeria/north_beach_pizzeria.tscn`: walk grid from its colliders, the pizzaiolo the art's own
Shopkeeper). Its camera, sun and ambience are the art's signed view (`assets/dynamic_farm/north_beach_pizzeria/layout.json`,
linear tone mapping), pitched to the rooms' 33°; anchors in `pizzeria.anchors.json`. A tap on the pizzaiolo or the order
counter walks to the order point and opens his greeting (`pizzeria_greeting.gd`; LOCK-16 增补 SEN-Q-698: the same NPC card,
one primary key `Work`, no counter drawer). Work closes it and emits `work_requested`; `pizza_shift.tscn` (C-439, below)
opens over the room (store, parcel_id, client). No server room yet (`parcels/online.ts` knows
`df-pier` / `df-post` only): the pizzeria is one player's, no people pill. Tests: `test_parcel_pizzeria.gd`, the pin in
`test_claim_controller.gd` and `test_map_travel.gd`.

## The pizza shift (C-439, C-440, C-479, C-480)

The pizzaiolo's Work opens `pizza_shift.tscn` over the pizzeria: SEN-C-435 v2's portrait flow on SEN-C-441's stations
(`assets/pizzeria/service/stations`) and SEN-C-437's commands on the home's save. 01 the counter: `Open shop` (with the
rules' Energy; short of it, the Energy card) is `pizza_open`, which takes 40 Energy once for a shift of five (SEN-C-478,
docs/plans/C-478.md). The shift then runs by itself (SEN-C-479, docs/plans/C-479.md): after the result or a let go
the customer walks out and 1.5 s after they are out of the door (`next_gap_s`) the next of the shift walks in; no key
calls them and nothing counts the five; the order's number is its place in the shift (01–05); after the fifth the
shift's summary (each customer, the coins, the tips), then Open shop again. The customer is a shared rig dressed from the order's `look_seed`
(SeededOutfit, `pizza_customer.gd`) behind the counter art; once they stand at it they say their order in their own words
(SEN-C-480, docs/plans/C-480.md: `pizza_talk.gd` builds every line from the server's order; a speech card in the NPC
card's look, `pizza_cards.gd` TalkCard): Okay! takes it (the words fly into the ticket, which reads them back on a tap,
Receipt), What? has it said again plainly (sauce, cheese, toppings, halves; a vague order's `pizza_ask`), Let customer
go. 02 the bench: every tray the player's pizza level has opened (Shop.bench; SEN-C-753), nothing marked, dimmed or counted (GEN-007/008/009);
sauce and cheese brushed on (the art's whole-pizza layers shown through the paint's mask, `pizza_dough.gd`), toppings
tapped or dragged on, dragged off to remove, the halves' divider for a half and half order, undo and hold-to-clear; a
customer who changes their mind (`twist`) says so once the sauce is on, or at Bake. SEN-C-781 (docs/plans/C-781.md): from
pizza level 11 a step after the oven (`dress`, the after-the-oven trays only), drawn ingredients (bacon, the cheese crust,
balsamic: one stroke a piece) and scattered ones (parmesan, truffle), the trays before the oven in two tabs past 13, a
finger showing each ingredient's gesture the first time it is taken up. 03 the oven: one bake is the rules' `bake_ms` (the server judges the count: one is right since
SEN-C-478, an order from before says its own), the gauge and the stamps say how the bakes stand against the order. 06 the hand-over: the whole pizza goes once as `pizza_serve` (the 36
cells and points of `pizza_work.gd`, docs/plans/C-437.md), sent only past the server's shortest time; the customer
reacts and says what they think (by the tier and the part the server marked lowest), then the result card shows
`pizza.last` as the server settled it (grade, the pizza's name, coins, tip; no part marks since SEN-C-480; no item since
SEN-C-478; no keys since SEN-C-479).
04 the cutting board and 05 the box (C-440, on because the rules' `pizza.steps` list `slices` and `box`): a swipe from
off the pizza across its middle to off it is a cut through the centre, snapped onto the order's lines (one along
the halves' divide; not drawn since SEN-C-480), the slices cut counted on the card (`4 slices`, no target) the way the
server counts cuts;
undo, hold to clear; Box it up puts the pizza in SEN-C-441's box, a swipe down closes the lid (undo opens it), Seal the
box presses the wax and a second later the box is at the counter; the cuts and the box go with the hand-over and the
server scores them (`slices` 10, `box` 5 of 100). Without those steps in the rules the oven's Serve leads straight to the
hand-over. Leaving: the pause key or Back
opens the pause layer (Resume, Start over, Leave shop, Let customer go = `pizza_drop`, no Energy back); Leave shop with a
shift open asks first (`Close the shop?`, the Energy not given back) and sends `pizza_close`; going to the background,
a lost network or the app dying is no leaving: the pizza is kept in `user://pizza_shift/<parcel>.json` and continued
from the S09b card, and a shift opened here that ended while away shows its summary on the next visit
(`<parcel>.shift.json`); an opening whose answer was lost reads the save before opening again; a failed hand-over stays
on S08 (Retry reads the save first and sends the same pizza; Later leaves and hands it over on the next visit). Copy:
PM's C-45 final (C-439#15, #16; the cutting board's and the box's C-440#10; opening, closing and the summary C-479#11; the customers' words SEN-Q-790). Tests: `test_pizza_shop.gd` (logic), `test_pizza_talk.gd` (the words), `test_pizza_shift.gd` (the page
on a stand-in for the server); desktop end to end on this checkout's own server: `tools/dev/dynamic_farm/pizza_shift_server_e2e.gd`;
device QA entry on that server: `tools/dev/dynamic_farm/pizza_shift_qa.tscn`. Notes: `docs/plans/C-439.md`, `docs/plans/C-440.md`,
`docs/plans/C-479.md`, `docs/plans/C-480.md`.

## Kitchen upgrades (SEN-C-225, 0.4.7)

Scott sells the cottage kitchen's three upgrades (the owner's table SEN-C-223 §4.3, SEN-Q-342; `kitchen.upgrades` in
the rules): the Spice Rack (800 coins, 10 Timber, 10 Stone, Lv3), the Warming Cabinet (1,500, 20, 15, Lv4) and the
Kitchen Wing (3,000, 40, 30, Lv5). His greeting's last key, `Kitchen` (secondary), opens `kitchen_upgrades.gd`: one card
each a HAND-IN row (C-704 / SEN-Q-1125: `Buy` top right, its NEED-TILEs in four equal columns under it): `Buy`, a gate
(`Cottage needed`, `Farm Lv3 needed`) or, short of materials or coins, a grey `Buy` (the amber tile shows the gap), as
the server refuses; `buy_kitchen_upgrade` builds it at once (nothing to place) and a bought
card reads `Built`. In the cottage (`parcel_cottage.gd`) the wing's range replaces the hearth (two burners), the rack
stands with its four jars and the cabinet with a plate per dish it keeps; the cabinet is a facility (`Warming Cabinet` ·
`2/6`) whose sheet (`cabinet_sheet.gd`, P0's COOK-P0-6) eats from it (`eat` from `cabinet`) or takes one into the bag
(`cabinet_take`). With the cabinet a collected dish goes into it while it has room (6), else the bag. Notes:
`docs/plans/C-225.md`; tests: `test_kitchen.gd` (shared `fixtures/kitchen_cases.json`), `test_parcel_town.gd`,
`test_cottage.gd`; emulator package `GATHER_QA_ENTRY=upgrades`.

## Buying animals (SEN-C-601, after SEN-C-600)

A new coop, barn or sheep pen brings one animal; Scott sells more (the owner's table SEN-Q-957, `livestock.buy` in the
rules: hens 60–140 coins + 5 Carrot up to 6, cows 200–400 + 10 Corn up to 4, sheep 100–280 + 6 Wild Herb up to 8). His
greeting's last key, `Animals` (secondary, after `Kitchen`; LOCK-16 reconsidered in SEN-Q-959), opens `animals_sheet.gd`
(design SEN-C-599 D-1624): Chicken, Cow and Sheep always, each with `now/most`, the next one's feed and coins as
NEED-TILEs in four equal columns and `Buy` top right (C-704 / SEN-Q-1125), or a gate as the server refuses (`Coop needed`,
`Max reached` since SEN-C-816); short of feed or coins a grey `Buy` (the amber tile shows the gap). `buy_animal` goes out with every Buy held still; the answer redraws the sheet and says
`Chicken added to Bag` (SEN-C-816). A refusal because the save changed says nothing (the grey key does); any other failure says
`Couldn't buy. Try again.`. The pictures are the animals' models drawn once (`blueprint_thumbs.gd` `animal`); the farm
draws a yard again when its herd grows (`parcel_livestock.gd`). Tests: `test_animals_sheet.gd` (shared
`fixtures/animal_buy_cases.json`, generated by `tools/dev/dynamic_farm/animal_buy_cases.ts`, also run by
`server/test/parcels/livestock_buy.test.ts`).

## Animals in the bag (SEN-C-816, design SEN-C-784 v5)

A bought animal goes into the bag (`bag_animals` in the save, per house type, first in first out; `Chicken added to Bag`).
Scott's count is every one of the kind, in its houses on every parcel (`other_animals` from the server) and in the bag, over
the quota (`livestock.buy.max`; `Max reached`), the price by that count; a full house no longer stops a purchase. A house
takes what its own level holds (SEN-C-795: a Lv1 coop 6, `Lv 1 · 4/6` under its slot; a kind's houses highest level first,
then as built; opened, `‹  Coop · Lv 2`). The bag's Items page has a fifth tab, `Animals`
(`bag_animals_page.gd`, in the farm's and the cottage's bag): `In Bag` over `On this farm`, 3 × 2 round slots a page with
page dots; drag (or tap, then tap) an animal onto a house to place it (`place_animal`), open a house and drag one up into
`In Bag` to take it back (`stow_animal`: what it laid comes along, its meal in progress is lost). A demolished house's
animals all go into the bag (even one), and so do those of a bought parcel given up (SEN-C-779); SEN-C-600's `stored_animals`
are read into the bag. New animals light the Bag end's
disc and open the bag on Animals. Tests: `test_bag_animals_page.gd` (shared `fixtures/animal_bag_cases.json`, generated by
`tools/dev/dynamic_farm/animal_bag_cases.ts`, also run by `server/test/parcels/livestock_bag.test.ts`); review frames:
`tools/dev/dynamic_farm/c816_animal_bag_shots.gd`.

## Visiting another player's farm (C-391, the visitor's side)

The server is SEN-C-390 (`docs/plans/C-390.md`); the design SEN-C-327 D-819 4A, 4B, 4C, 4F with C-327#33's copy.
Signed in, in a package that enters one's own farm, the map's card for someone else's parcel has `Visit farm` in place of
`Preview in 3D`. A tap asks the server for the visitor's view (`modules/dynamic_farm/parcel_visit.gd`,
`GET /v1/parcels/visit`); the key shows `• • •` meanwhile. Full: the map stays and says `<owner>'s farm is full · try
again later`. Visits off or a block between the two (one answer): `Can't visit this farm right now`, and that card offers
`Preview in 3D` for a minute. Let in, the parcel's farm is read from the release its owner's save belongs to and opens
with `setup({..., visit: <view>})`.

Visiting, `ParcelFarming` runs with `visiting` and parcel_visit.gd's read-only store: the farm is drawn as its owner sees
it (buildings, fields and crops, landed drops, the yard, what was gathered; animals walk), and none of the farm's controls
show (no key, quick bar, bag, phone, tasks, guide, Energy, coins or cottage door). A tap picks nothing; every command is
refused by the store without asking the server, which only ever writes the player's own parcel. The player walks.

The farm's room (`farm_room.gd`) joins the view's `df-farm:<community>:<parcel>` once the farm is up: the others and the
owner through `OnlineCrowd` with their name tags (the owner's with a small house), the people pill left of the place chip
(its drawer `<owner>'s farm`, Block / Report) and the name card on a tap on someone (room_safety.gd, SEN-C-330). Positions
on the wire are metres from the parcel grid's corner (x east, z south negative), inside the server's `online.farm.bounds`
for every parcel size. A join refused at the door (full, can't visit) or the server ending the visit
(`{t:"departed"}`, P0Online `departed`) goes back to the map, which says the line once (`The visit has ended`).
`tests/dynamic_farm/test_farm_visit.gd`; desktop captures `tools/dev/dynamic_farm/visit_shots.gd`.

## The phone button everywhere (SEN-C-598)

The owner on SEN-C-591 ("手机icon快捷入口应当在map和其他3D空间也常驻"), as SEN-C-597's design D-1630 draws it (owner
SEN-Q-964, which also settles the locked-component reconsideration: LOCK-06 in `docs/governance/locked-components.md`).
`phone_key.gd` is the farm's phone button (the Ø36 glass in a 44 hit area, the white phone, `badge/notify`) for the map,
Washington Square, the pier, another player's farm and the cottage with its kitchen; one's own farm keeps its own
(ParcelFarming), and the pizzeria has none (the owner's answer on SEN-C-591#4 left it out: `with_phone` off). It stands where the farm's does: the glass 12 from the right, the hit area 258 over the safe
bottom (`FARM_BOTTOM`, the farm's height over its action key). Where a control at the right reaches higher the glass
stands 8 over it and comes back once it is gone: the map's My home / locate column under a raised card, the kitchen's
drawer. The pier keeps it on its own layer (31) over the fishing panel's input shield (30), so the phone opens with a
line out and its scrim takes every touch, the Hook key's too; the reel gauge keeps its right edge at most the screen's
less 60 (`P0FishingPanel.gauge_right`). A tap opens the same phone (ParcelPhone) on the player's own save as last read:
the map's, handed to the spaces it opens under `phone_save` (`PhoneKey.save_arg`), then each space's own reads. The dot
is the farm's rule on the farm's record (`parcel_phone_seen.gd`, `user://dynamic_farm_local/phone.json`), so a task seen
in one place is seen in all (the farm reads it again back from the cottage). The current row closes the phone and shows
that step's tip again in a pill under the top bar (the map's line for it on the map; with no guide line, as Build Cottage
before the first visit hands out the blueprint, the map's `Tap your green parcel, then Enter my farm.`, except in the
cottage); nothing takes the player back to the farm. The host's panels cover it (a greeting, the safety layer's drawers
and cards, the bag; the cabinet's sheet takes it away), but the open phone goes over everything its host drew after the
key (the kitchen's drawer and dish card) until it has closed (V-2206). Back closes the phone first, and the full-screen pages (the dressing room, the profile,
sign-in, the loading layer) leave it out with the host's HUD. Tests: `tests/dynamic_farm/test_phone_key.gd`, the map's in
`test_map_travel.gd`, the visit's in `test_farm_visit.gd`, the farm's place and record in `test_parcel_phone.gd`.

## The stalls off Jasmine's counter (SEN-C-778)

Final plan §14 (R47, R48; owner SEN-Q-1201) with LOCK-17 and LOCK-19 reconsidered on SEN-Q-1231: who sells what is the
rules' `economy.shops` in `dynamic_farm.json` (server `rules.ts` ShopRule). The home stall (`home_stall`) sells the three
starter seeds and Timber and Stone (20 each a player day, the save's `shop_bought`); the tackle stall (`tackle_stall`) the
rods and baits (their limits still `fishing.goods`); what no stall sells is Jasmine's (`market`: the seeds from planting
level 2 on). A `buy` names its stall (`shop`) and the server refuses one it does not sell there (`NOT_FOR_SALE`). Both
stalls are unmanned (LOCK-17: no keeper, no greeting): `stall_key.gd` is their world key (LOCK-07 v2: the icon button
within 8 m, the name strip in reach, a tap on either or on the stall walks the player up), and their panel is
`parcel_counter.gd` without the keeper bar or the Bag half (`Counter.stall()`), opened by `parcel_town.gd` as the board
is (`HOME_STALL`, `TACKLE_STALL`; closing it leaves). `home_stall.gd` stands a produce crate and basket in the cottage's
own footprint at its front right (one's own farm only); `tackle_stall.gd` the market's fish stall on the pier's deck by
the way in, its footprint taken out of the walk grid. Jasmine's counter keeps its shell, keeper bar, Bag half and buying
(LOCK-15 unchanged). Tests: `tests/dynamic_farm/test_parcel_town.gd` (the shelves, the limits),
`test_stalls.gd` (the stalls in the farm and the pier), `test_crops.gd`; the server's in `server/test/parcels/farm.test.ts`
and `parcels.test.ts`.

## While you were away (SEN-C-829)

Final plan SEN-C-748 §11 R37: back on one's own farm after a while away, one card first says what the farm made meanwhile
(`modules/dynamic_farm/parcel_away.gd`). The device keeps, per parcel, the server time the owner was last on that farm
(`user://dynamic_farm_local/away.json`; local only, never in the save): marked on entering, every 30 s while it is open, when
it is put away (another page over it) or left, and when the app goes to the background. Entering the farm, or the app coming
back to it, at least the rules' `away.min_minutes` (30) after the mark shows the card; sooner, with no mark (a first entry on
this device), with nothing made or on another's farm, nothing. What it counts became ready to collect after the mark and is
still there, as collecting it puts it in the bag: ripe crops (with the fertilizer's share), fruit ripened, a bought parcel's
line, what the animals laid, the processing buildings' goods and, on the first parcel only, the pier's traps. Nothing is
collected for the player. The card is the level-up card's look (`UiRewardMoment`: the home over it, `While you were away`, a
row per item with its icon and `×N`, the most first within crops, fruit, the line, animals, goods and fish; past six rows the
rest as `Other items` with the bag's icon; no subtitle, SEN-C-829#14) and OK, on the Energy card's layer
(`energy_modal` `away`): OK, a scrim tap or Back closes it. Tests: `tests/dynamic_farm/test_away_summary.gd`; pictures
`tools/dev/dynamic_farm/c829_away_shots.gd`.
