package com.sensen.map

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.google.gson.JsonArray
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.mapbox.bindgen.Value
import com.mapbox.common.Cancelable
import com.mapbox.geojson.Feature
import com.mapbox.geojson.FeatureCollection
import com.mapbox.geojson.Geometry
import com.mapbox.geojson.Point
import com.mapbox.geojson.Polygon
import com.mapbox.geojson.MultiPolygon
import com.mapbox.maps.LayerPosition
import com.mapbox.maps.MapView
import com.mapbox.maps.MapboxExperimental
import com.mapbox.maps.RenderedQueryGeometry
import com.mapbox.maps.RenderedQueryOptions
import com.mapbox.maps.ScreenBox
import com.mapbox.maps.ScreenCoordinate
import com.mapbox.maps.SourceQueryOptions
import com.mapbox.maps.SourceDataLoadedType
import com.mapbox.maps.Style
import com.mapbox.maps.StylePropertyValueKind

/** Optional dynamic-farm native overlay. Mapbox owns URL loading, geometry projection, rendering and hit testing. */
@OptIn(MapboxExperimental::class) // C-314: style models (addStyleModel) for the parcel miniatures.
internal class ParcelMapController(
    private val view: MapView,
    private val ready: (Long, Long, String) -> Unit,
    private val result: (Long, Long, Long, String) -> Unit,
    private val error: (Long, Long, String) -> Unit,
) {
    private val state = ParcelLayerState()
    private val handler = Handler(Looper.getMainLooper())
    private var config: ParcelSourceConfig? = null
    private var claims: Map<String, String> = emptyMap()
    private val sources = linkedMapOf<String, String>()
    private val loaded = mutableSetOf<String>()
    private var query: Cancelable? = null
    private val waiting = ParcelIdleWait<WaitingQuery>()
    private val settle = ParcelQuerySettle()
    private val buildingSelection = ParcelBuildingSelection()
    private val buildingSource = ParcelBuildingsSource(BUILDINGS_SOURCE)
    private var buildingSourceAddedAt = 0L
    private var cameraRevision = 0L
    private var mapIdle = false
    private var mapboxLoadFailed = false
    private var closed = false
    private val subscriptions = mutableListOf<Cancelable>()
    private val hiddenPlaces = linkedMapOf<String, Value>() // Place icon layer -> its visibility before we hid it.
    private var fadedBuildings: Value? = null // Mapbox's building fill-opacity before the DataSF buildings went over it.
    private var zone: StarterZoneMarker? = null // C-130: this generation's starter zone marker, drawn by installZone().
    private val sourceTimeout = ParcelSourceTimeout() // C-130 (V-362): counts only while the parcel layers are drawn.
    // C-311: the 3D buildings. The claimable selection's parcel (its yellow highlight), the layer's current opacity
    // (0 = hidden, the map flat), whether our lights are on, and each parcel's matched Mapbox height.
    private var claimable = ""
    private var extrusionOpacity = 0.0
    private var lightsOn = false
    private var styleLights: String? = null // The style's own lights, read before ours went on (ParcelPayload.restoreLights).
    private val heights = ParcelBuildingHeights()
    private var heightQuery: Cancelable? = null
    private var heightTurn = 0L // Identifies the running height query, so a cancelled one's late answer is dropped.
    // V-1133/V-1134: where the last read looked. Panning over tiles already loaded brings no tile event, so a camera moved
    // far enough from there (ParcelPayload.heightsMoved) reads again; otherwise new parcels in view kept 9 m.
    private var heightsAt: Point? = null
    private var heightsZoom = 0.0
    // V-1129: read the heights again only after new tiles of either building source have loaded (or the buildings
    // stood up), never just because the map went idle: an idle after a pan over loaded tiles costs nothing.
    private var heightsDirty = true
    // C-314: the parcel miniatures Godot placed (ParcelPayload.miniatures), and whether their model layer is up (the
    // C-313 parts packaged and accepted by Mapbox): only then do those parcels lose their own 3D building.
    private var miniatures: List<ParcelMiniature> = emptyList()
    private var miniatureLayer = false
    // C-716: the scheme B city, drawn while tilted in place of the grey 3D buildings it covers; the footprints of the
    // parcels in view (from the height read) for the coloured boxes over the parcels it bakes in.
    private val city = CityBuildings(view) { cityChanged() }
    private var footprints: Map<String, List<DoubleArray>> = emptyMap()
    private var lightsJson = ""
    private var emissiveLit: Boolean? = null // What applyEmissive last set; null: not since the layers were (re)made.
    // C-724: by claimed parcel, whether its building lies outside the starter zone (for this zone; from footprints).
    private val zoneSides = HashMap<String, Boolean>()
    private var underApplied: String? = null // What applyUnder last set; null: not since the layers were (re)made.
    private val miniatureAssets: Boolean by lazy {
        val packaged = runCatching { view.context.assets.list("")?.toSet() }.getOrNull().orEmpty()
        val missing = ParcelPayload.MINIATURE_MODELS.map { ParcelPayload.miniatureAsset(it) }.filter { it !in packaged }
        if (missing.isNotEmpty()) Log.w("GodotMapPlugin", "DYNAMIC_MINIATURES assets missing: $missing")
        missing.isEmpty()
    }
    private val map get() = view.mapboxMap

    companion object {
        const val FILL = "gensen-parcel-fill"
        const val BUILDING_FILL = "gensen-parcel-building-fill"
        /** C-118: one source for the life of the map, unlike the per-generation parcel sources (see ParcelBuildingsSource).
         *  C-124: the prefix of its id; every new copy gets the next number. */
        const val BUILDINGS_SOURCE = "gensen-buildings-datasf"
        const val HIGHLIGHT_FILL = "gensen-selected-building-fill"
        /**
         * C-311 (SEN-C-303#3, SEN-C-200 做法 A): the DataSF buildings standing up in 3D, coloured own / someone else's /
         * selected / offered (C-286) like the flat fills under them, the selected parcel raised. Shown only while the map
         * is tilted ([ParcelPayload.extrusionOpacity]): the default flat map stays exactly as before. Never hit-tested:
         * taps keep picking the ground point under the finger (the parcel fill and flat building fill), the same point the
         * Godot pins, avatar and C-286's ring are drawn at, so the ring picks its house even behind a taller building.
         */
        const val BUILDING_3D = "gensen-parcel-building-3d"
        /**
         * C-314: the claimed parcels' miniatures (one model per part, see ParcelPayload.miniatureLayer), shown and faded with
         * [BUILDING_3D]; a parcel drawn here is filtered out of [BUILDING_3D]. Not hit-tested by Mapbox; C-360: a tap first
         * tests the line from the camera against the shown buildings' (and one's own bases') boxes (ParcelMiniaturePick).
         */
        const val MINIATURES = "gensen-parcel-miniatures"
        const val MINIATURE_SOURCE = "gensen-parcel-miniature-parts"
        /** Mapbox Streets' composite source, whose `building` layer ([MAPBOX_BUILDINGS]) gives the heights (ParcelBuildingHeights). */
        const val MAPBOX_SOURCE = "composite"
        const val ADDRESSES = "gensen-parcel-addresses"
        const val CLAIM_NAMES = "gensen-parcel-claim-names"
        /** C-130 (C-129#6): the DataSF buildings as the map's visible buildings, in Mapbox's own building paint, right
         *  above Mapbox's `building` layer, so the selected/own/other fills sit exactly on a visible building. */
        const val BUILDING_BASE = "gensen-parcel-building-base"
        /**
         * C-724 (V-2638): while the city draws (dusk lights), an opaque, unlit underlay right under [BUILDING_FILL] for the
         * claimed buildings, in the paint the flat map shows under their colour: outside the starter zone that is the
         * zone's wash ([ZONE_MASK], lit like the ground so the dusk ground stays as it is) over the building paint, which
         * darkened the translucent own green there (#8DBE95 came out #658F78). Hidden otherwise, so the flat map is unchanged.
         */
        const val BUILDING_UNDER = "gensen-parcel-building-under"
        /** Mapbox Streets' building layer: lighter while the DataSF buildings are drawn over it (restored afterwards). */
        const val MAPBOX_BUILDINGS = "building"
        /** C-130: the starter zone marker, its own source and layers (not part of the parcel layers' colouring). */
        const val ZONE_SOURCE = "gensen-starter-zone"
        const val ZONE_MASK = "gensen-starter-zone-mask"
        const val ZONE_EDGE = "gensen-starter-zone-edge"
        val ZONE_LAYERS = listOf(ZONE_MASK, ZONE_EDGE)
        /** The claim-coloured layers unlit while the city draws (applyEmissive), with their emissive property. The flat
         *  colours are a fill over the opaque building paint ([BUILDING_BASE]): both go unlit, or the paint shows dark through. */
        val EMISSIVE_LAYERS = listOf(BUILDING_BASE to "fill-emissive-strength", BUILDING_UNDER to "fill-emissive-strength", BUILDING_FILL to "fill-emissive-strength", HIGHLIGHT_FILL to "fill-emissive-strength",
            BUILDING_3D to "fill-extrusion-emissive-strength", MINIATURES to "model-emissive-strength")
        // C-112 (C-103#18): no parcel fill or outline and no dark building frames. Only buildings are coloured
        // (own green, someone else's red, claimable yellow when selected), and only by fills, so no colour leaves them.
        val LAYERS = listOf(FILL, BUILDING_BASE, BUILDING_UNDER, BUILDING_FILL, HIGHLIGHT_FILL, BUILDING_3D, MINIATURES, ADDRESSES, CLAIM_NAMES)
        /** Never drawn, still hit-tested: a feature-dependent 0, as the parcel fill's unclaimed case always was
         *  (C-28/C-32 picked parcels through it). A constant 0 may let Mapbox leave the layer out of its hit index. */
        private const val HIT_ONLY = """["case",["boolean",["feature-state","selected"],false],0.0,0.0]"""
        /** C-112 (C-103#17): Mapbox's own place icons (shops, schools, stations, airports, peaks) while parcels show. */
        val PLACE_ICON_LAYERS = listOf("poi-label", "transit-label", "airport-label", "natural-point-label")
        /** A tap right after a pan waits this long for map idle before answering "loading". */
        const val IDLE_WAIT_MS = 4000L
        /** The parcel source not loaded this long while its layers are drawn (camera at or above the selectable zoom). */
        const val SOURCE_TIMEOUT_MS = 20000L
    }
    private class WaitingQuery(val requestId: Long, val generation: Long, val x: Double, val y: Double, val ticket: ParcelTicket, val revision: Long)
    init {
        subscriptions += map.subscribeStyleLoaded {
            if (!closed && !state.active && hiddenPlaces.isNotEmpty()) {
                // C-145: icons held hidden through clear() stay hidden in the new style too (its own layers, own values).
                hiddenPlaces.clear(); map.style?.let { hidePlaceIcons(it) }
            }
            if (!closed && state.active) {
                query?.cancel(); query = null; waiting.drop(); hiddenPlaces.clear(); fadedBuildings = null // A new style has its own icons and buildings.
                state.reloading(); mapIdle = false; mapboxLoadFailed = false; buildingSelection.clear(); sources.clear(); loaded.clear()
                buildingSource.dropped() // The new style has none of our sources.
                lightsOn = false; lightsJson = ""; styleLights = null; extrusionOpacity = 0.0; cancelHeights(); heights.reset(null) // Nor our lights or heights.
                settle.reset(emptySet())
                install()
            }
        }
        subscriptions += map.subscribeCameraChanged {
            cameraRevision++; mapIdle = false; settle.cameraChanged()
            if (!closed && state.active) watchSourceTimeout() // Also retires a count once the source has loaded.
            if (!closed && state.active) applyTilt()
        }
        subscriptions += map.subscribeMapIdle {
            if (!closed) { mapIdle = true; if (state.active) emitReady(); resumeWaiting(); refreshHeights(); city.refresh() }
        }
        // C-83: our own sources can be ready for this camera while map-wide idle still waits on unrelated requests.
        subscriptions += map.subscribeRenderFrameFinished {
            if (!closed && settle.frameRendered()) { if (state.active) emitReady(); resumeWaiting() }
        }
        subscriptions += map.subscribeSourceDataLoaded { event ->
            if (!closed && event.type == SourceDataLoadedType.TILE) settle.tileLoaded(event.sourceId, event.loaded)
            if (!closed && event.sourceId == "composite" && event.loaded == true) mapboxLoadFailed = false
            if (!closed && event.type == SourceDataLoadedType.TILE && event.loaded == true &&
                (event.sourceId == MAPBOX_SOURCE || event.sourceId == sources["buildings"])) heightsDirty = true
            if (!closed && event.loaded == true) when {
                buildingSource.markLoaded(event.sourceId) -> buildingsLog("LOADED ms=${SystemClock.uptimeMillis() - buildingSourceAddedAt}")
                buildingSource.stale(event.sourceId) -> buildingsLog("STALE LOADED")
            }
            if (!closed && state.active && sources.containsValue(event.sourceId) && event.loaded == true) {
                val changed = loaded.add(event.sourceId)
                val becameReady = !state.ready && sources["parcels"] in loaded && state.loaded(state.epoch)
                if (changed || becameReady) emitReady()
                resumeWaiting()
            }
        }
        subscriptions += map.subscribeMapLoadingError { event ->
            if (!closed) when {
                buildingSource.markFailed(event.sourceId) -> buildingsLog("FAILED")
                buildingSource.stale(event.sourceId) -> buildingsLog("STALE FAILED")
            }
            if (!closed && config?.buildingSource == "mapbox" && event.sourceId == "composite") {
                mapboxLoadFailed = true
                if (state.active) { emitReady(); error(state.generation, state.epoch, "building_load_failed") }
            }
            if (!closed && state.active && sources.containsValue(event.sourceId)) {
                loaded.remove(event.sourceId)
                val kind = sources.entries.first { it.value == event.sourceId }.key
                if (kind == "parcels") state.unavailable()
                emitReady(); error(state.generation, state.epoch, "${kind}_source_load_failed")
            }
        }
    }

    fun setSources(generation: Long, raw: String) {
        if (closed || generation < state.generation) return
        val next = runCatching { ParcelPayload.config(raw) }.getOrElse {
            error(generation, state.epoch, "invalid_source_config"); return
        }
        val oldGeneration = state.generation
        if (state.begin(generation) == null) return
        if (oldGeneration != generation) { claims = emptyMap(); miniatures = emptyList() }
        query?.cancel(); query = null; waiting.drop()
        removeLayers(); config = next; mapIdle = false; mapboxLoadFailed = false; settle.reset(emptySet())
        if (oldGeneration != generation) { zone = null; zoneSides.clear() } // Godot sends the zone again for every new generation.
        install()
    }
    private fun install() {
        val cfg = config ?: return
        if (closed || !state.active || !map.isValid()) return
        val style = map.style ?: return
        val turn = state.epoch
        removeLayers(style)
        val prefix = "gensen-parcels-${state.generation}-$turn"
        sources.putAll(mapOf("parcels" to prefix, "highlight" to "$prefix-highlight"))
        if (cfg.buildingSource != "datasf") dropBuildings(style)
        val parcel = sources.getValue("parcels"); val highlight = sources.getValue("highlight")
        fun geoSource(id: String, data: Value): Boolean = !style.addStyleSource(id, Value(hashMapOf("type" to Value("geojson"), "data" to data))).isError
        fun layer(json: String): Boolean = !style.addStyleLayer(value(json), null).isError
        val parcelSource = hashMapOf("type" to Value(cfg.sourceType), "maxzoom" to Value(cfg.sourceMaxZoom.toLong()))
        if (cfg.sourceType == "vector") {
            parcelSource["minzoom"] = Value(cfg.sourceMinZoom.toLong())
            if (cfg.tiles.isNotEmpty()) parcelSource["tiles"] = Value(cfg.tiles.map { Value(it) }) else parcelSource["url"] = Value(cfg.parcelUrl)
            parcelSource["promoteId"] = Value(hashMapOf(cfg.sourceLayer!! to Value("block_id")))
        } else {
            parcelSource["data"] = Value(cfg.parcelUrl); parcelSource["tolerance"] = Value(0.1)
            parcelSource["promoteId"] = Value("block_id")
        }
        val sourceLayer = if (cfg.sourceType == "vector") ",\"source-layer\":\"${cfg.sourceLayer}\"" else ""
        // C-112: the parcel layer is never drawn, owned or not (C-103#18 replaces C-32's parcel colours).
        // Do not set visibility:none or remove FILL: queryAt still uses its feature index.
        var ok = !style.addStyleSource(parcel, Value(parcelSource)).isError && geoSource(highlight, value(ParcelPayload.EMPTY_COLLECTION)) &&
            layer("""{"id":"$FILL","type":"fill","source":"$parcel"$sourceLayer,"minzoom":${cfg.minZoom},"paint":{"fill-color":"#3B7757","fill-opacity":$HIT_ONLY}}""")
        // DataSF: the yellow highlight filters the building source to the chosen parcel's footprints (C-43 V-199).
        var highlightSource = "\"source\":\"$highlight\""
        if (ok && cfg.buildingSource == "datasf") {
            val buildings = installBuildings(style, cfg.buildingsUrl, cfg.refetchBuildings)
            ok = buildings != null
            if (buildings != null) {
                sources["buildings"] = buildings
                // C-43 V-199: drawn from the selectable zoom. A source no layer draws never reports loaded, so taps below
                // the address zoom waited for it forever.
                val drawn = "\"source\":\"$buildings\",\"minzoom\":${cfg.minZoom}"
                highlightSource = "$drawn,\"filter\":${ParcelPayload.buildingFilter("")}"
                // C-112: the buildings are hit-tested and coloured here only by their parcel's state (own, someone else's).
                val states = state.replay()
                ok = layer("""{"id":"$BUILDING_FILL","type":"fill",$drawn,"paint":{"fill-color":${ParcelPayload.buildingColor(states)},"fill-opacity":${ParcelPayload.buildingOpacity(states)}}}""") &&
                    installBuildingBase(style, buildings, cfg.minZoom)
                if (ok) installUnder(style, buildings, cfg.minZoom)
            }
        }
        // C-83: the sources a tap queries, by the current building copy's id (C-124), so a replaced copy's late tile
        // events cannot settle a tap. A reused copy still waits for its own tile events: Mapbox lays its tiles out
        // again for the re-added fill layer, and a query before that would miss the building.
        settle.reset(ParcelQuerySettle.sourcesFor(parcel, cfg.buildingSource == "datasf", sources["buildings"]))
        ok = ok && layer("""{"id":"$HIGHLIGHT_FILL","type":"fill",$highlightSource,"paint":{"fill-color":"${ParcelPayload.CLAIMABLE_COLOR}","fill-opacity":0.65}}""")
        // C-311: above the flat fills (they lie under its footprints), under our labels. A refused 3D layer leaves the
        // flat map as it was: logged, not a parcel error.
        sources["buildings"]?.let { buildings ->
            if (ok && !layer(extrusionJson(buildings, cfg.minZoom))) Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D layer refused")
        }
        if (ok) installMiniatures(style, cfg.minZoom)
        if (ok) installCity(style, cfg)
        ok = ok &&
            layer("""{"id":"$ADDRESSES","type":"symbol","source":"$parcel"$sourceLayer,"minzoom":${cfg.addressMinZoom},"layout":{"text-field":["coalesce",["get","address"],""],"text-size":11,"text-max-width":8,"text-allow-overlap":false},"paint":{"text-color":"#37463B","text-halo-color":"#FFFFFF","text-halo-width":1.2}}""") &&
            layer("""{"id":"$CLAIM_NAMES","type":"symbol","source":"$parcel"$sourceLayer,"minzoom":${cfg.minZoom},"filter":${ParcelPayload.claimFilter(claims)},"layout":{"text-field":${ParcelPayload.claimLabel(claims)},"text-size":13,"text-max-width":8,"text-allow-overlap":false},"paint":{"text-color":"#7A2620","text-halo-color":"#FFFFFF","text-halo-width":1.5}}""")
        if (!ok) {
            removeLayers(style); state.unavailable()
            error(state.generation, turn, "layer_install_failed"); return
        }
        hidePlaceIcons(style)
        installZone(style)
        extrusionOpacity = 0.0; emissiveLit = null; applyTilt()
        emitReady() // source_ready gates picking on parcel data; hidden building layers must not block z17 selection.
        sourceTimeout.reset(); watchSourceTimeout()
    }
    /**
     * C-130 (V-362): the parcel source loads only where a layer draws it, from the selectable zoom ([ParcelSourceConfig.minZoom]).
     * Entering the map below it (the starter zone's landing view) loads nothing, so its load timeout counts only while
     * the camera is at or above that zoom; zooming out again before it loads stops the count, zooming in starts it anew.
     */
    private fun watchSourceTimeout() {
        val cfg = config ?: return
        if (closed || !map.isValid()) return
        val turn = state.epoch
        val token = sourceTimeout.update(state.active && !state.ready, map.cameraState.zoom >= cfg.minZoom) ?: return
        handler.postDelayed({
            if (!closed && sourceTimeout.fires(token) && state.accepts(turn) && !state.ready) error(state.generation, turn, "source_timeout")
        }, SOURCE_TIMEOUT_MS)
    }
    /** C-118: reuse the loaded or still-loading building source; fetch again only for a new URL, a failure or a new style.
     *  C-124: [refetch] also replaces a copy still loading. Returns the copy's source id, null if Mapbox refused it. */
    private fun installBuildings(style: Style, url: String, refetch: Boolean): String? {
        val current = buildingSource.id
        val plan = buildingSource.plan(url, current != null && style.styleSourceExists(current), refetch)
        buildingsLog("$plan loaded=${buildingSource.loaded} refetch=$refetch")
        when (plan) {
            ParcelBuildingsSource.Plan.REUSE -> { if (buildingSource.loaded) loaded.add(current!!); return current }
            ParcelBuildingsSource.Plan.REPLACE -> style.removeStyleSource(current!!) // Its layer went in removeLayers.
            ParcelBuildingsSource.Plan.ADD -> Unit
        }
        val id = buildingSource.added(url); buildingSourceAddedAt = SystemClock.uptimeMillis()
        val source = hashMapOf("type" to Value("geojson"), "data" to Value(url))
        return id.takeUnless { style.addStyleSource(id, Value(source)).isError }
    }
    private fun dropBuildings(style: Style? = if (map.isValid()) map.style else null) {
        val id = buildingSource.id
        if (style != null && id != null && style.styleSourceExists(id)) style.removeStyleSource(id)
        buildingSource.dropped()
    }
    /** Counted by tools/dev/dynamic_farm/crash_repro.sh: one ADD per run, then only REUSE. */
    private fun buildingsLog(text: String) = Log.i("GodotMapPlugin", "DYNAMIC_BUILDINGS_SOURCE $text")
    private fun emitReady() = ready(state.generation, state.epoch, JsonObject().apply {
        addProperty("source_ready", state.ready)
        addProperty("parcel_source_ready", sources["parcels"] in loaded)
        addProperty("buildings_source_ready", sources["buildings"] in loaded)
        addProperty("building_query_ready", settled() && !mapboxLoadFailed && buildingLayers()?.isNotEmpty() == true)
    }.toString())

    fun setStates(generation: Long, raw: String) {
        if (closed || !state.active || generation != state.generation) return
        val batch = runCatching { ParcelPayload.states(raw) }.getOrElse {
            error(generation, state.epoch, "invalid_states"); return
        }
        val changed = runCatching { state.update(generation, batch) }.getOrElse {
            error(generation, state.epoch, "state_limit"); return
        }
        if (changed.isNotEmpty()) applyStates()
    }
    /** Repaints the building fill from every parcel's state; install() paints the latest states itself. */
    private fun applyStates() {
        val style = if (map.isValid()) map.style else null
        if (style == null || !style.styleLayerExists(BUILDING_FILL)) return
        val states = state.replay()
        if (style.setStyleLayerProperty(BUILDING_FILL, "fill-color", value(ParcelPayload.buildingColor(states))).isError ||
            style.setStyleLayerProperty(BUILDING_FILL, "fill-opacity", value(ParcelPayload.buildingOpacity(states))).isError) error(state.generation, state.epoch, "states_update_failed")
        city.setClaimed(claimedParcels(states))
        applyExtrusion(style)
    }
    /** C-311: the 3D layer, hidden until the map tilts; its colours and heights follow every state and the claimable pick. */
    private fun extrusionJson(buildings: String, minZoom: Double): String {
        val states = state.replay()
        return """{"id":"$BUILDING_3D","type":"fill-extrusion","source":"$buildings","minzoom":$minZoom,"layout":{"visibility":"none"},""" +
            """"filter":${ParcelPayload.withoutMiniatures(emptyList())},""" +
            """"paint":{"fill-extrusion-color":${ParcelPayload.extrusionColor(states, claimable)},"fill-extrusion-height":${ParcelPayload.extrusionHeight(states, claimable, heights.all())},""" +
            """"fill-extrusion-base":0,"fill-extrusion-opacity":1}}"""
    }
    private fun applyExtrusion(style: Style? = if (map.isValid()) map.style else null) {
        if (style == null || !style.styleLayerExists(BUILDING_3D)) return
        val states = state.replay()
        val replaced = if (miniatureLayer) miniatures.map { it.id } else emptyList()
        // C-716: nor do the parcels the city draws (a coloured one among them gets its box from applyCityState).
        val covered = city.covered
        val filter = if (covered.isEmpty()) ParcelPayload.withoutMiniatures(replaced) else CityPayload.withoutParcels(replaced + covered)
        if (style.setStyleLayerProperty(BUILDING_3D, "filter", value(filter)).isError) {
            Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D filter refused")
        }
        if (style.setStyleLayerProperty(BUILDING_3D, "fill-extrusion-color", value(ParcelPayload.extrusionColor(states, claimable))).isError ||
            style.setStyleLayerProperty(BUILDING_3D, "fill-extrusion-height", value(ParcelPayload.extrusionHeight(states, claimable, heights.all()))).isError) {
            Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D paint refused")
        }
        applyEmissive(style) // And the coloured shells and plates (applyCityState).
    }
    /**
     * C-716: while the city draws (dusk lights), the claim colours are unlit: the 3D buildings, W-2458 on W-2482's
     * screenshots the miniatures (their grass #A1B966 came out #6A6A40 at dusk), C-724 the flat fills under them and
     * the building paint they lie over (own green #8DBE95 came out #4F5F57, C-716#178). C-724: on the same condition as the lights ([setLights]: tilted and the city
     * drawing, i.e. not under its lowest zoom), set again whenever that changes ([applyTilt]); otherwise 0, as before.
     */
    private fun applyEmissive(style: Style) {
        val lit = extrusionOpacity > 0.0 && city.drawing
        emissiveLit = lit
        val strength = Value(if (lit) CityPayload.PARCEL_EMISSIVE else 0.0)
        for ((id, property) in EMISSIVE_LAYERS) {
            if (style.styleLayerExists(id) && style.setStyleLayerProperty(id, property, strength).isError) Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D $property of $id refused")
        }
        applyUnder(style)
        applyCityState(style) // C-724: the plates follow the same condition.
    }
    /** C-724: [BUILDING_UNDER], hidden until [applyUnder] shows it. Refused, the claim colours stay as before (logged). */
    private fun installUnder(style: Style, buildings: String, minZoom: Double) {
        val json = """{"id":"$BUILDING_UNDER","type":"fill","source":"$buildings","minzoom":$minZoom,"layout":{"visibility":"none"},""" +
            """"filter":${ParcelPayload.parcelsFilter(emptyList())},"paint":{"fill-color":"${ParcelPayload.BUILDING_3D_COLOR}","fill-opacity":1}}"""
        if (style.addStyleLayer(value(json), LayerPosition(null, BUILDING_FILL, null)).isError) Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D underlay refused")
        underApplied = null
    }
    /**
     * C-724: while the claim colours are unlit ([applyEmissive]), [BUILDING_UNDER] under the claimed buildings whose side
     * of the starter zone is known: a building's side comes from its footprint in the last screen query ([refreshHeights]),
     * kept for this zone. Until then a building keeps the look it had before C-724; with no zone every claimed building is inside.
     */
    private fun applyUnder(style: Style) {
        if (!style.styleLayerExists(BUILDING_UNDER)) return
        val (shown, outside) = claimedSides(if (emissiveLit == true) claimedParcels(state.replay()) else emptySet())
        val filter = ParcelPayload.parcelsFilter(shown)
        val color = ParcelPayload.underColor(outside, washed())
        val next = "${shown.isNotEmpty()}|$filter|$color"
        if (next == underApplied) return
        underApplied = next
        if (style.setStyleLayerProperty(BUILDING_UNDER, "filter", value(filter)).isError ||
            style.setStyleLayerProperty(BUILDING_UNDER, "fill-color", value(color)).isError ||
            style.setStyleLayerProperty(BUILDING_UNDER, "visibility", Value(if (shown.isNotEmpty()) "visible" else "none")).isError) {
            Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D underlay refused"); underApplied = null
        }
    }
    /**
     * C-724: of [claimed], those whose side of the starter zone is known (all of them without a zone) and, among them,
     * those outside it. A building's side comes from its footprint in the last screen query, kept for this zone.
     */
    private fun claimedSides(claimed: Set<String>): Pair<List<String>, Set<String>> {
        val marker = zone ?: return claimed.toList() to emptySet()
        for (parcel in claimed) {
            if (parcel !in zoneSides) footprints[parcel]?.firstOrNull()?.let { zoneSides[parcel] = ParcelPayload.outsideZone(marker.ring, it) }
        }
        val shown = claimed.filter { it in zoneSides }
        return shown to shown.filterTo(mutableSetOf()) { zoneSides[it] == true }
    }
    /** C-724: what the flat map shows under a claim colour outside the zone (the zone's wash over the building paint). */
    private fun washed() = zone?.let { ParcelPayload.washedBuilding(it) } ?: ParcelPayload.BUILDING_3D_COLOR
    /** C-716: the city for this generation, under the grey 3D layer (orderForTilt puts it in place when the map tilts). */
    private fun installCity(style: Style, cfg: ParcelSourceConfig) {
        city.configure(cfg.cityUrl, cfg.cityCacheMb, cfg.cityLocal)
        if (cfg.cityUrl.isEmpty() || !style.styleLayerExists(BUILDING_3D)) { city.remove(style); return }
        val states = state.replay()
        if (!city.install(style, BUILDING_3D, cfg.minZoom)) {
            Log.w("GodotMapPlugin", "DYNAMIC_CITY not installed; the grey buildings stay"); return
        }
        city.setClaimed(claimedParcels(states))
    }
    private fun claimedParcels(states: Map<String, ParcelVisualState>) = states.filterValues { it.own || it.claimed }.keys
    /** C-716: what the city draws changed: the grey layer's filter, the coloured boxes, the lights. */
    private fun cityChanged() {
        if (closed || !map.isValid()) return
        val style = map.style ?: return
        applyExtrusion(style)
        if (lightsOn) setLights(style, true)
    }
    /**
     * C-716: the coloured shells over the coloured parcels the city bakes in (CityPayload.stateLayer, CityShell). C-724
     * (V-2646): while the claim colours are unlit ([applyEmissive]), a plate under each claimed building whose side of the
     * zone is known ([claimedSides]), in the colour the flat map shows there; the dusk shadows darken the fills, not it.
     */
    private fun applyCityState(style: Style) {
        if (!style.styleLayerExists(CityPayload.STATE)) return
        val states = state.replay()
        val colors = ParcelPayload.extrusionColors(states, claimable)
        val raised = ParcelPayload.raised(states, claimable)
        val tops = city.tops
        val wanted = CityPayload.stateParcels(states, claimable, city.covered).mapNotNull { parcel ->
            val rings = footprints[parcel] ?: return@mapNotNull null
            val top = tops[parcel] ?: return@mapNotNull null
            parcel to CityShell.Spec(rings, CityPayload.shellHeight(top, parcel in raised), colors[parcel] ?: ParcelPayload.BUILDING_3D_COLOR)
        }.toMap(LinkedHashMap())
        if (emissiveLit == true) {
            val (shown, outside) = claimedSides(claimedParcels(states))
            val washed = washed()
            for (parcel in shown) {
                val rings = footprints[parcel] ?: continue
                val color = ParcelPayload.plateColor(states[parcel] ?: continue, if (parcel in outside) washed else ParcelPayload.BUILDING_3D_COLOR) ?: continue
                wanted[CityPayload.plateKey(parcel)] = CityShell.Spec(rings, CityPayload.PLATE_HEIGHT_M, color, plate = true)
            }
        }
        city.setShells(style, wanted)
    }
    /**
     * C-311: the buildings stand up only while the map is tilted (SEN-C-303#3: default flat, two fingers up to see them).
     * Flat, the layer is hidden and our lights are off, so the default map renders exactly as before. V-1129: on the
     * phone the lights stayed after "[]", so they light the flat map exactly as unlit (ParcelPayload.LIGHTS) either way.
     */
    private fun applyTilt() {
        if (closed || !map.isValid()) return
        val style = map.style ?: return
        if (!style.styleLayerExists(BUILDING_3D)) { setLights(style, false); return }
        val next = ParcelPayload.extrusionOpacity(map.cameraState.pitch)
        if (next == extrusionOpacity) { // C-716: the city in or out of zoom.
            if (next > 0.0) setLights(style, true)
            if (emissiveLit != (next > 0.0 && city.drawing)) applyEmissive(style)
            return
        }
        val shown = next > 0.0
        val models = style.styleLayerExists(MINIATURES)
        if (shown != (extrusionOpacity > 0.0)) {
            style.setStyleLayerProperty(BUILDING_3D, "visibility", Value(if (shown) "visible" else "none"))
            if (models) style.setStyleLayerProperty(MINIATURES, "visibility", Value(if (shown) "visible" else "none"))
            if (shown) heightsDirty = true // Tiles loaded while flat were never read.
            orderForTilt(style, shown)
        }
        if (shown) style.setStyleLayerProperty(BUILDING_3D, "fill-extrusion-opacity", Value(next))
        if (shown && models) style.setStyleLayerProperty(MINIATURES, "model-opacity", Value(next))
        extrusionOpacity = next
        city.setShown(style, next)
        setLights(style, shown)
        if (emissiveLit != (shown && city.drawing)) applyEmissive(style)
    }
    /**
     * C-311#31 第 3 条: tilted, the coloured fills and the 3D buildings sit under the base map's first text label, so
     * road and place names lie over the buildings (the fills move too, or they would paint over the buildings in
     * front). Flat, the fills go back under our address labels, on top of Mapbox's labels as before C-311.
     * C-355: tilted, the miniatures go one step further up, over the house numbers (ParcelPayload.NUMBER_LABELS).
     */
    private fun orderForTilt(style: Style, tilted: Boolean) {
        // C-716 (as C-575): flat layers (the lamp glow, the fills) before every model layer, or they paint over the models.
        val moving = (listOf(CityPayload.GLOW, BUILDING_UNDER, BUILDING_FILL, HIGHLIGHT_FILL) + CityPayload.MODEL_LAYERS + listOf(BUILDING_3D, CityPayload.STATE, MINIATURES))
            .filter { style.styleLayerExists(it) }
        val layers = style.styleLayers.map { it.id to it.type }
        val hasText = { id: String -> style.getStyleLayerProperty(id, "text-field").kind != StylePropertyValueKind.UNDEFINED }
        val anchor = if (tilted) ParcelPayload.firstBaseLabel(layers, hasText) else ADDRESSES.takeIf { style.styleLayerExists(it) }
        if (anchor == null) { Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D no label to go under (tilted=$tilted)"); return }
        val overNumbers = if (tilted) {
            ParcelPayload.labelOverNumbers(layers, { ParcelPayload.numberLabel(it, style.getStyleLayerProperty(it, "text-field").value.toString()) }, hasText)
        } else null
        for (id in moving) {
            val moved = style.moveStyleLayer(id, LayerPosition(null, if (id == MINIATURES) overNumbers ?: anchor else anchor, null))
            if (moved.isError) Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D move $id refused: ${moved.error}")
        }
    }
    /** V-1129: flat again, the style's own lights come back ("[]" left ours on); LIGHTS also light the 2D map as unlit. */
    private fun setLights(style: Style, on: Boolean) {
        // C-716: dusk while the city draws, as far as the buildings have faded in (V-2613).
        val lights = if (on && city.drawing) CityPayload.lights(extrusionOpacity) else ParcelPayload.LIGHTS
        if (on == lightsOn && (!on || lights == lightsJson)) return
        if (on && styleLights == null) styleLights = ParcelPayload.restoreLights(style.getStyleLights().map { info ->
            val names = ParcelPayload.LIGHT_PROPERTIES[info.type].orEmpty()
            Triple(info.id, info.type, names.mapNotNull { name ->
                val property = style.getStyleLightProperty(info.id, name)
                if (property.kind == StylePropertyValueKind.UNDEFINED) null
                else runCatching { JsonParser.parseString(property.value.toJson()) }.getOrNull()?.let { name to it }
            }.toMap())
        })
        val result = style.setStyleLights(value(if (on) lights else styleLights ?: "[${ParcelPayload.FLAT_LIGHT}]"))
        if (result.isError) Log.w("GodotMapPlugin", "DYNAMIC_BUILDINGS_3D lights refused: ${result.error}")
        lightsOn = on; lightsJson = if (on) lights else ""
    }
    /**
     * C-311: once the map is idle with the 3D buildings shown and new building tiles have loaded, read the visible
     * Mapbox buildings' heights and DataSF footprints in one rendered query of the screen, and put the newly matched
     * parcels' heights into the 3D layer's height expression in one update. V-1129: the first version read every loaded
     * tile of both sources after every idle and wrote one feature state per parcel, stalling the tilted map for seconds.
     */
    private fun refreshHeights() {
        val cfg = config ?: return
        if (closed || !state.active || cfg.buildingSource != "datasf" || extrusionOpacity <= 0.0 || heightQuery != null || !map.isValid()) return
        val last = heightsAt
        if (!heightsDirty && last != null) {
            val seen = map.pixelForCoordinate(last)
            val moved = ParcelPayload.heightsMoved(seen.x - view.width / 2.0, seen.y - view.height / 2.0, view.width.toDouble(),
                view.height.toDouble(), map.cameraState.zoom - heightsZoom)
            if (moved) heightsDirty = true
        }
        if (!heightsDirty) return
        val style = map.style ?: return
        val source = sources["buildings"] ?: return
        if (source !in loaded || map.cameraState.zoom < cfg.minZoom || !style.styleLayerExists(BUILDING_FILL)) return
        val layers = listOfNotNull(MAPBOX_BUILDINGS.takeIf { style.styleLayerExists(it) }, BUILDING_FILL)
        heights.reset(source)
        heightsDirty = false
        heightsAt = map.cameraState.center; heightsZoom = map.cameraState.zoom
        val turn = state.epoch
        val mine = ++heightTurn
        val screen = RenderedQueryGeometry(ScreenBox(ScreenCoordinate(0.0, 0.0), ScreenCoordinate(view.width.toDouble(), view.height.toDouble())))
        heightQuery = map.queryRenderedFeatures(screen, RenderedQueryOptions(layers, null)) { response ->
            if (mine != heightTurn) return@queryRenderedFeatures
            heightQuery = null
            if (closed || !state.accepts(turn) || sources["buildings"] != source || heights.source != source || !map.isValid()) return@queryRenderedFeatures
            if (response.isError) { heightsDirty = true; return@queryRenderedFeatures }
            val mapbox = mutableListOf<ParcelBuildingHeights.Building>()
            val footprints = mutableListOf<ParcelBuildingHeights.Footprint>()
            for (hit in response.value.orEmpty()) {
                val feature = hit.queriedFeature.feature
                if (hit.queriedFeature.source == source && BUILDING_FILL in hit.layers) {
                    val parcel = runCatching { feature.getStringProperty("block_id") }.getOrNull()
                    if (parcel == null || !ParcelPayload.validId(parcel)) continue
                    shapes(feature.geometry()).mapTo(footprints) { ParcelBuildingHeights.Footprint(parcel, it) }
                } else if (hit.queriedFeature.source == MAPBOX_SOURCE && MAPBOX_BUILDINGS in hit.layers) {
                    val height = runCatching { feature.getNumberProperty("height")?.toDouble() }.getOrNull() ?: continue
                    shapes(feature.geometry()).mapTo(mapbox) { ParcelBuildingHeights.Building(it, height) }
                }
            }
            this.footprints = footprints.groupBy({ it.parcel }, { it.shape.ring })
            if (heights.update(mapbox, footprints).isNotEmpty()) applyExtrusion() else {
                val style = map.style ?: return@queryRenderedFeatures
                applyCityState(style); applyUnder(style) // C-724: the newly seen buildings' sides of the zone.
            }
        }
    }
    /** Each polygon's outer ring; holes do not change which building a centre falls in for these footprints. */
    private fun shapes(geometry: Geometry?): List<ParcelBuildingHeights.Shape> {
        val rings = when (geometry) {
            is Polygon -> listOfNotNull(geometry.coordinates().firstOrNull())
            is MultiPolygon -> geometry.coordinates().mapNotNull { it.firstOrNull() }
            else -> emptyList()
        }
        return rings.filter { it.size >= 3 }.map { ring ->
            ParcelBuildingHeights.Shape(DoubleArray(ring.size * 2) { i -> if (i % 2 == 0) ring[i / 2].longitude() else ring[i / 2].latitude() })
        }
    }
    private fun cancelHeights() { heightTurn++; heightQuery?.cancel(); heightQuery = null; heightsDirty = true; heightsAt = null }
    /**
     * C-130 (C-129#6): 0.4.2 drew every DataSF building with a dark frame, so the visible building was the very footprint
     * the yellow/green/red fills use. C-112 removed that frame and left Mapbox's own buildings (OpenStreetMap, 1–2 m off
     * DataSF) as the visible ones, so the fills looked shifted. The DataSF buildings are drawn again, in Mapbox's own
     * building paint (no dark frame), right above Mapbox's building layer, which turns lighter beneath them.
     */
    private fun installBuildingBase(style: Style, buildings: String, minZoom: Double): Boolean {
        val mapbox = style.styleLayerExists(MAPBOX_BUILDINGS)
        val json = """{"id":"$BUILDING_BASE","type":"fill","source":"$buildings","minzoom":$minZoom,"paint":{"fill-opacity":1}}"""
        val position = if (mapbox) LayerPosition(MAPBOX_BUILDINGS, null, null) else LayerPosition(null, BUILDING_FILL, null)
        if (style.addStyleLayer(value(json), position).isError) return false
        fun copy(property: String, fallback: String) {
            val own = if (mapbox) style.getStyleLayerProperty(MAPBOX_BUILDINGS, property) else null
            val paint = own?.takeIf { it.kind != StylePropertyValueKind.UNDEFINED }?.value ?: Value(fallback)
            if (style.setStyleLayerProperty(BUILDING_BASE, property, paint).isError) style.setStyleLayerProperty(BUILDING_BASE, property, Value(fallback))
        }
        copy("fill-color", ParcelPayload.BUILDING_BASE_COLOR)
        copy("fill-outline-color", ParcelPayload.BUILDING_BASE_OUTLINE)
        if (mapbox && fadedBuildings == null) {
            fadedBuildings = style.getStyleLayerProperty(MAPBOX_BUILDINGS, "fill-opacity").value
            style.setStyleLayerProperty(MAPBOX_BUILDINGS, "fill-opacity", value(ParcelPayload.mapboxBuildingOpacity(minZoom)))
        }
        return true
    }
    private fun restoreMapboxBuildings(style: Style?) {
        val original = fadedBuildings ?: return
        if (style != null && style.styleLayerExists(MAPBOX_BUILDINGS)) style.setStyleLayerProperty(MAPBOX_BUILDINGS, "fill-opacity", original)
        fadedBuildings = null
    }
    /** C-130: the starter zone marker for this generation; "" removes it. A malformed zone is reported and not drawn. */
    fun setStarterZone(generation: Long, raw: String) {
        if (closed || !state.active || generation != state.generation) return
        zoneSides.clear() // C-724: the sides of the zone belong to the zone.
        zone = runCatching { ParcelPayload.starterZone(raw) }.getOrElse {
            zone = null; installZone(); refreshUnder(); error(generation, state.epoch, "invalid_starter_zone"); return
        }
        installZone(); refreshUnder()
    }
    private fun refreshUnder() { if (map.isValid()) map.style?.let { applyUnder(it); applyCityState(it) } }
    /**
     * The zone's own source and layers: the map outside it washed in the panel tone, its edge a dashed line. Both sit
     * just under the base style's labels, so street names stay readable and every building colour (our layers on top)
     * stays as it is. They are not hit-tested: taps still go to the parcel and building layers.
     */
    private fun installZone(style: Style? = if (map.isValid()) map.style else null) {
        if (style == null) return
        removeZone(style)
        val marker = zone ?: return
        // Inline GeoJSON as an object (a plain string would be read as a URL), as the highlight source does.
        if (style.addStyleSource(ZONE_SOURCE, Value(hashMapOf("type" to Value("geojson"), "data" to value(ParcelPayload.starterZoneGeoJson(marker))))).isError) {
            error(state.generation, state.epoch, "starter_zone_failed"); return
        }
        // Above the base style's last non-label layer (roads, boundaries), i.e. under its label block. Streets also has
        // a few early symbol layers (building entrances); going under the first symbol would leave the roads unwashed.
        val ours = LAYERS + ZONE_LAYERS + CityPayload.LAYERS
        val ground = style.styleLayers.lastOrNull { it.type != "symbol" && it.id !in ours }?.id
        val position = if (ground != null) LayerPosition(ground, null, null) else LayerPosition(null, null, 0)
        val mask = """{"id":"$ZONE_MASK","type":"fill","source":"$ZONE_SOURCE","filter":["==",["get","kind"],"mask"],"paint":{"fill-color":"${marker.maskColor}","fill-opacity":${marker.maskOpacity}}}"""
        val edge = """{"id":"$ZONE_EDGE","type":"line","source":"$ZONE_SOURCE","filter":["==",["get","kind"],"edge"],"layout":{"line-join":"round","line-cap":"round"},"paint":{"line-color":"${marker.lineColor}","line-width":${marker.lineWidth},"line-dasharray":[2,1.5]}}"""
        if (style.addStyleLayer(value(mask), position).isError || style.addStyleLayer(value(edge), LayerPosition(ZONE_MASK, null, null)).isError) {
            removeZone(style); error(state.generation, state.epoch, "starter_zone_failed")
        }
    }
    private fun removeZone(style: Style?) {
        if (style == null) return
        for (layer in ZONE_LAYERS.reversed()) if (style.styleLayerExists(layer)) style.removeStyleLayer(layer)
        if (style.styleSourceExists(ZONE_SOURCE)) style.removeStyleSource(ZONE_SOURCE)
    }
    private fun hidePlaceIcons(style: Style) {
        for (id in PLACE_ICON_LAYERS) {
            if (hiddenPlaces.containsKey(id) || !style.styleLayerExists(id)) continue
            hiddenPlaces[id] = style.getStyleLayerProperty(id, "visibility").value
            style.setStyleLayerProperty(id, "visibility", Value("none"))
        }
    }
    /**
     * C-145 (C-103#17 "地图上不放poi"): the place icons stay hidden while the parcel layers are cleared (a 3D room or the
     * dressing room over the map) and come back only on [close] or [releasePlaceIcons]. Restored on clear(), they showed
     * on the way back to the map until the next sources were set (a client manifest request later), e.g. Coit Tower.
     */
    fun releasePlaceIcons() {
        if (closed || state.active) return
        restorePlaceIcons(if (map.isValid()) map.style else null)
    }
    private fun restorePlaceIcons(style: Style?) {
        if (style != null) for ((id, visibility) in hiddenPlaces) if (style.styleLayerExists(id)) style.setStyleLayerProperty(id, "visibility", visibility)
        hiddenPlaces.clear()
    }
    /** C-314: the parcel miniatures for this generation (an empty list clears them). A malformed batch is reported. */
    fun setMiniatures(generation: Long, raw: String) {
        if (closed || !state.active || generation != state.generation) return
        val next = runCatching { ParcelPayload.miniatures(raw) }.getOrElse {
            error(generation, state.epoch, "invalid_miniatures"); return
        }
        if (next == miniatures) return
        miniatures = next
        val style = if (map.isValid()) map.style else null
        if (style == null || !miniatureLayer || !style.styleSourceExists(MINIATURE_SOURCE)) return // install() applies them.
        if (style.setStyleSourceProperty(MINIATURE_SOURCE, "data", value(ParcelPayload.miniatureGeoJson(miniatures))).isError) {
            Log.w("GodotMapPlugin", "DYNAMIC_MINIATURES data refused")
        }
        applyExtrusion(style)
    }
    /**
     * C-314: the C-313 parts as style models, their source and the model layer right above the 3D buildings, hidden until
     * the map tilts. Without the packaged parts (an Android build set up before C-314) or if Mapbox refuses any of it, no
     * layer: the parcels keep their 3D buildings, logged, not a parcel error.
     */
    private fun installMiniatures(style: Style, minZoom: Double) {
        miniatureLayer = false
        if (!style.styleLayerExists(BUILDING_3D) || !miniatureAssets) return
        for (name in ParcelPayload.MINIATURE_MODELS - ParcelPayload.UNDRAWN_MINIATURES) { // C-850: no base is drawn.
            val id = ParcelPayload.miniatureModelId(name)
            if (style.hasStyleModel(id)) continue
            val added = style.addStyleModel(id, "asset://${ParcelPayload.miniatureAsset(name)}")
            if (added.isError) { Log.w("GodotMapPlugin", "DYNAMIC_MINIATURES model $name refused: ${added.error}"); return }
        }
        val data = value(ParcelPayload.miniatureGeoJson(miniatures))
        if (style.addStyleSource(MINIATURE_SOURCE, Value(hashMapOf("type" to Value("geojson"), "data" to data))).isError) {
            Log.w("GodotMapPlugin", "DYNAMIC_MINIATURES source refused"); return
        }
        val added = style.addStyleLayer(value(ParcelPayload.miniatureLayer(MINIATURES, MINIATURE_SOURCE, minZoom)), LayerPosition(BUILDING_3D, null, null))
        if (added.isError) {
            Log.w("GodotMapPlugin", "DYNAMIC_MINIATURES layer refused: ${added.error}")
            style.removeStyleSource(MINIATURE_SOURCE); return
        }
        // Optional: keep every part (Mapbox may thin out models far away, as for its own trees); older SDKs lack it.
        style.setStyleLayerProperty(MINIATURES, "model-allow-density-reduction", Value(false))
        miniatureLayer = true
        applyExtrusion(style)
    }
    fun setClaims(generation: Long, raw: String) {
        if (closed || !state.active || generation != state.generation) return
        val next = runCatching { ParcelPayload.claims(raw) }.getOrElse {
            error(generation, state.epoch, "invalid_claims"); return
        }
        if (next == claims) return
        claims = next
        val style = if (map.isValid()) map.style else null
        if (style == null || !style.styleLayerExists(CLAIM_NAMES)) return // install() applies the latest names.
        if (style.setStyleLayerProperty(CLAIM_NAMES, "filter", value(ParcelPayload.claimFilter(claims))).isError ||
            style.setStyleLayerProperty(CLAIM_NAMES, "text-field", value(ParcelPayload.claimLabel(claims))).isError) error(generation, state.epoch, "claims_update_failed")
    }
    private fun buildingLayers(): List<String>? {
        val cfg = config ?: return null
        val style = if (map.isValid()) map.style else null
        if (style == null) return null
        val ids = if (cfg.buildingSource == "mapbox") cfg.mapboxBuildingLayers else listOf(BUILDING_FILL)
        return ids.takeIf { list -> list.all { id -> style.styleLayers.any { it.id == id && it.type in listOf("fill", "fill-extrusion") } } }
    }
    fun setBuildingHighlight(generation: Long, key: String, parcelId: String = "") {
        if (closed || !state.active || generation != state.generation || !map.isValid()) return
        val geometry = if (key.isEmpty()) null else buildingSelection.lookup(generation, state.epoch, key)
        if (key.isNotEmpty() && geometry == null) { error(generation, state.epoch, "stale_building_key"); return }
        val id = sources["highlight"] ?: return
        val style = map.style ?: return
        val failed = if (config?.buildingSource == "datasf") {
            val picked = if (geometry == null || !ParcelPayload.validId(parcelId)) "" else parcelId
            if (picked != claimable) { claimable = picked; applyExtrusion(style) }
            style.setStyleLayerProperty(HIGHLIGHT_FILL, "filter", value(ParcelPayload.buildingFilter(picked))).isError
        } else {
            val data = if (geometry == null) ParcelPayload.EMPTY_COLLECTION else FeatureCollection.fromFeature(Feature.fromGeometry(geometry)).toJson()
            style.setStyleSourceProperty(id, "data", value(data)).isError
        }
        if (failed) error(generation, state.epoch, "highlight_failed")
        if (key.isEmpty()) buildingSelection.clear()
    }
    fun queryAt(requestId: Long, generation: Long, x: Double, y: Double) {
        if (closed || !state.active || generation != state.generation) return
        val cfg = config ?: return
        query?.cancel(); query = null; waiting.drop(); state.invalidateQueries()
        setBuildingHighlight(generation, "")
        if (!x.isFinite() || !y.isFinite() || x !in 0.0..1.0 || y !in 0.0..1.0 || view.width <= 0 || view.height <= 0) { failQuery(requestId, generation, "invalid_point"); return }
        val ticket = state.query(generation) ?: run { failQuery(requestId, generation, "loading"); return }
        val tap = WaitingQuery(requestId, generation, x, y, ticket, cameraRevision)
        if (queryReady(cfg)) { runQuery(tap); return }
        // C-27: tiles of a just-panned view are still settling. Answer once the map is idle instead of failing the tap.
        waiting.park(tap)
        handler.postDelayed({
            if (waiting.expire(tap) && !closed && state.current(ticket)) failQuery(requestId, generation, "loading")
        }, IDLE_WAIT_MS)
    }
    private fun settled(): Boolean = mapIdle || settle.settled
    private fun queryReady(cfg: ParcelSourceConfig): Boolean = settled() && (cfg.buildingSource != "datasf" || sources["buildings"] in loaded)
    private fun resumeWaiting() {
        val cfg = config ?: return
        val tap = waiting.resume(queryReady(cfg)) ?: return
        if (!closed && state.current(tap.ticket)) runQuery(tap)
    }
    private fun failQuery(requestId: Long, generation: Long, code: String) {
        val source = config?.buildingSource.orEmpty()
        result(requestId, generation, state.epoch, "{\"parcel_ids\":[],\"properties\":[],\"kind\":\"none\",\"building_key\":\"\",\"building_source\":\"$source\",\"error\":\"$code\"}")
    }
    private fun runQuery(tap: WaitingQuery) {
        val cfg = config ?: return
        fun fail(code: String) = failQuery(tap.requestId, tap.generation, code)
        if (tap.revision != cameraRevision) { fail("camera_changed"); return }
        if (cfg.buildingSource == "mapbox" && mapboxLoadFailed) { fail("building_load_failed"); return }
        val buildingIds = buildingLayers() ?: run { fail("building_layer_unavailable"); return }
        val source = sources["parcels"] ?: return
        val screen = ScreenCoordinate(tap.x * view.width, tap.y * view.height)
        // C-360: tilted, a miniature building in front of the finger picks its own parcel (ParcelMiniaturePick).
        val hit = miniatureHit(screen)
        if (hit != null) { queryMiniature(tap, cfg, hit, source); return }
        queryGround(tap, cfg, buildingIds, source, screen)
    }
    /** The shown miniature building (or own base, Q-587) the line from the camera through [screen] meets first; null flat or on a miss. */
    private fun miniatureHit(screen: ScreenCoordinate): ParcelMiniaturePick.Hit? {
        if (!miniatureLayer || extrusionOpacity <= 0.0 || miniatures.isEmpty()) return null
        val style = map.style ?: return null
        if (!style.styleLayerExists(MINIATURES) || map.cameraState.zoom < (config?.minZoom ?: 0.0)) return null
        val ground = map.coordinateForPixel(screen)
        // Over the horizon Mapbox clamps the ground point: it is not under the finger then, so no line to test.
        val back = map.pixelForCoordinate(ground)
        if (Math.hypot(back.x - screen.x, back.y - screen.y) > 2.0) return null
        val camera = map.getFreeCameraOptions()
        val eye = camera.getLocation() ?: return null
        val altitude = camera.getAltitude() ?: return null
        val own = state.replay().filterValues { it.own }.keys // Q-587: one's own base selects one's own parcel.
        return ParcelMiniaturePick.pick(miniatures, ground.longitude(), ground.latitude(), eye.longitude(), eye.latitude(), altitude, own)
    }
    /**
     * C-360: the hit miniature's parcel, answered as a building tap (q336: a building selects; Q-587: so does one's own
     * base) whose volatile geometry is the part's footprint. C-860: its properties come from the parcel source's loaded
     * tiles by its id (ParcelPayload.parcelProperties), not from the parcel fill under the building on screen: the farm's
     * core is its whole OSM building, wider than the DataSF lot on condo lots (627 Vallejo St), so a coop filling the core
     * could stand off the lot's fill entirely and the tap fell back to the city building behind it (building_without_parcel,
     * "No selectable parcel here"). Only if the parcel is in no loaded tile does the tap fall back to the ground point
     * under the finger as before.
     */
    private fun queryMiniature(tap: WaitingQuery, cfg: ParcelSourceConfig, hit: ParcelMiniaturePick.Hit, source: String) {
        val requestId = tap.requestId; val generation = tap.generation; val ticket = tap.ticket; val revision = tap.revision
        fun fail(code: String) = failQuery(requestId, generation, code)
        val ring = ParcelMiniaturePick.footprint(hit.part)
        val layers = if (cfg.sourceType == "vector") listOfNotNull(cfg.sourceLayer) else null
        query = map.querySourceFeatures(source, SourceQueryOptions(layers, value(ParcelPayload.buildingFilter(hit.id)))) { response ->
            if (closed || !state.current(ticket) || sources["parcels"] != source) return@querySourceFeatures
            if (revision != cameraRevision) { fail("camera_changed"); return@querySourceFeatures }
            if (response.isError) { fail("query_failed"); return@querySourceFeatures }
            val found = ParcelPayload.parcelProperties(hit.id, response.value.orEmpty().mapNotNull { it.queriedFeature.feature.properties() })
            if (found == null) {
                Log.w("GodotMapPlugin", "DYNAMIC_MINIATURE_PICK ${hit.id} not in the loaded parcel tiles; ground point instead")
                val buildingIds = buildingLayers() ?: run { fail("building_layer_unavailable"); return@querySourceFeatures }
                queryGround(tap, cfg, buildingIds, source, ScreenCoordinate(tap.x * view.width, tap.y * view.height)); return@querySourceFeatures
            }
            Log.i("GodotMapPlugin", "DYNAMIC_MINIATURE_PICK ${hit.id} ${hit.part.model}")
            val geometry = Polygon.fromLngLats(listOf(ring.map { Point.fromLngLat(it.first, it.second) }))
            val key = buildingSelection.remember(ticket, geometry)
            result(requestId, generation, ticket.epoch, JsonObject().apply {
                add("parcel_ids", JsonArray().apply { add(hit.id) })
                add("properties", JsonArray().apply { add(found) })
                addProperty("kind", "building")
                addProperty("building_source", cfg.buildingSource); addProperty("building_key", key); addProperty("error", "")
            }.toString())
        }
    }
    private fun queryGround(tap: WaitingQuery, cfg: ParcelSourceConfig, buildingIds: List<String>, source: String, screen: ScreenCoordinate) {
        val requestId = tap.requestId; val generation = tap.generation; val ticket = tap.ticket; val revision = tap.revision
        fun fail(code: String) = failQuery(requestId, generation, code)
        // One rendered-query snapshot: same pixel/camera for building priority and its game parcel candidates.
        query = map.queryRenderedFeatures(RenderedQueryGeometry(screen), RenderedQueryOptions(listOf(FILL) + buildingIds, null)) { response ->
            if (closed || !state.current(ticket) || sources["parcels"] != source) return@queryRenderedFeatures
            if (revision != cameraRevision) { fail("camera_changed"); return@queryRenderedFeatures }
            if (response.isError) { fail("query_failed"); return@queryRenderedFeatures }
            val found = linkedMapOf<String, JsonObject>()
            var building: Geometry? = null
            var farm: String? = null
            for (hit in response.value.orEmpty()) {
                val feature = hit.queriedFeature.feature
                if (hit.queriedFeature.source == source && hit.layers.contains(FILL) && (cfg.sourceType != "vector" || hit.queriedFeature.sourceLayer == cfg.sourceLayer)) {
                    val properties = feature.properties() ?: continue
                    val safe = ParcelPayload.publicProperties(properties) ?: continue
                    found[safe.get("block_id").asString] = safe
                } else if (building == null && hit.layers.any { it in buildingIds } &&
                    (cfg.buildingSource == "mapbox" || hit.queriedFeature.source == sources["buildings"])) {
                    val geometry = feature.geometry()
                    if (geometry is Polygon || geometry is MultiPolygon) {
                        building = geometry
                        // C-867: a DataSF building is one farm's; Mapbox's own buildings are no farm's.
                        if (cfg.buildingSource == "datasf") farm = ParcelPayload.buildingParcel(feature.properties())
                    }
                }
            }
            val tapped = building
            val owner = farm
            if (owner == null || owner in found) { answerGround(tap, cfg, tapped, ParcelPayload.groundParcels(found, owner, null)); return@queryRenderedFeatures }
            // C-867: the building's farm is not under the finger (its lot covers only part of the building): read it from
            // the parcel source's loaded tiles by its id, as C-860 does for a miniature.
            val layers = if (cfg.sourceType == "vector") listOfNotNull(cfg.sourceLayer) else null
            query = map.querySourceFeatures(source, SourceQueryOptions(layers, value(ParcelPayload.buildingFilter(owner)))) { sourced ->
                if (closed || !state.current(ticket) || sources["parcels"] != source) return@querySourceFeatures
                if (revision != cameraRevision) { fail("camera_changed"); return@querySourceFeatures }
                if (sourced.isError) { fail("query_failed"); return@querySourceFeatures }
                val own = ParcelPayload.parcelProperties(owner, sourced.value.orEmpty().mapNotNull { it.queriedFeature.feature.properties() })
                if (own == null) Log.w("GodotMapPlugin", "DYNAMIC_BUILDING_PICK $owner not in the loaded parcel tiles; the parcels under the finger instead")
                else Log.i("GodotMapPlugin", "DYNAMIC_BUILDING_PICK $owner off its lot")
                answerGround(tap, cfg, tapped, ParcelPayload.groundParcels(found, owner, own))
            }
        }
    }
    /** A ground tap's answer: a building tap if a building is under the finger (q336), else the parcels under it, if any. */
    private fun answerGround(tap: WaitingQuery, cfg: ParcelSourceConfig, building: Geometry?, found: Map<String, JsonObject>) {
        val requestId = tap.requestId; val generation = tap.generation; val ticket = tap.ticket
        if (found.size > 32) { failQuery(requestId, generation, "too_many_candidates"); return }
        if (building != null && found.isEmpty()) { failQuery(requestId, generation, "building_without_parcel"); return }
        val key = building?.let { buildingSelection.remember(ticket, it) }.orEmpty()
        result(requestId, generation, ticket.epoch, JsonObject().apply {
            add("parcel_ids", JsonArray().apply { found.keys.forEach { add(it) } })
            add("properties", JsonArray().apply { found.values.forEach { add(it) } })
            addProperty("kind", if (building != null) "building" else if (found.isNotEmpty()) "parcel" else "none")
            addProperty("building_source", cfg.buildingSource); addProperty("building_key", key); addProperty("error", "")
        }.toString())
    }
    fun setInteractive(value: Boolean) {
        state.setInteractive(value)
        if (!value) {
            query?.cancel(); query = null; waiting.drop()
            if (state.active) setBuildingHighlight(state.generation, "")
        }
    }
    fun clear(generation: Long) {
        if (closed || !state.clear(generation)) return
        query?.cancel(); query = null; waiting.drop(); config = null; claims = emptyMap(); zone = null; miniatures = emptyList()
        removeLayers()
    }
    private fun removeLayers(style: Style? = if (map.isValid()) map.style else null) {
        if (style != null) {
            for (layer in LAYERS.reversed()) if (style.styleLayerExists(layer)) style.removeStyleLayer(layer)
            // The building source outlives its layer (C-118); only close() or a new URL/style drops it.
            for ((kind, id) in sources) if (kind != "buildings" && style.styleSourceExists(id)) style.removeStyleSource(id)
            if (style.styleSourceExists(MINIATURE_SOURCE)) style.removeStyleSource(MINIATURE_SOURCE) // Its models stay with the style.
        }
        miniatureLayer = false
        city.remove(style); footprints = emptyMap()
        removeZone(style)
        if (style != null) setLights(style, false)
        claimable = ""; extrusionOpacity = 0.0; emissiveLit = null; underApplied = null; cancelHeights()
        restoreMapboxBuildings(style) // Place icons stay hidden (C-145): only close() and releasePlaceIcons() restore them.
        sources.clear(); loaded.clear(); buildingSelection.clear(); settle.reset(emptySet()); sourceTimeout.reset()
    }
    fun close() {
        if (closed) return
        state.clear(state.generation)
        closed = true; query?.cancel(); query = null; waiting.drop()
        subscriptions.forEach { it.cancel() }; subscriptions.clear()
        handler.removeCallbacksAndMessages(null); config = null; claims = emptyMap()
        removeLayers(); dropBuildings(); restorePlaceIcons(if (map.isValid()) map.style else null)
        city.close()
    }
    private fun value(json: String): Value = requireNotNull(Value.fromJson(json).value)
}
