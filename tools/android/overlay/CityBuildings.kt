package com.sensen.map

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.google.gson.JsonArray
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.mapbox.bindgen.Value
import com.mapbox.geojson.Feature
import com.mapbox.geojson.Point
import com.mapbox.maps.LayerPosition
import com.mapbox.maps.MapView
import com.mapbox.maps.MapboxExperimental
import com.mapbox.maps.ScreenCoordinate
import com.mapbox.maps.Style
import java.io.File
import java.util.concurrent.Executors

/**
 * C-716: the scheme B city (CityPayload) on the map. While the map is tilted it keeps the chunks around the view
 * downloaded ([CityChunkCache]) and registered with the style: each chunk's buildings and roof gear as two style
 * models anchored at its centre, its trees and lamps as points of the shared models. A chunk that bakes in a parcel
 * claimed since it was generated is not drawn (the grey buildings stand in until the chunk is regenerated); a chunk
 * that is not on the device and cannot be downloaded is not drawn either, so the map falls back to the grey 3D
 * buildings wherever the city is missing ([covered] tells ParcelMapController which parcels the city draws).
 *
 * Test data: outside the release package (ParcelSourceConfig.cityLocal), `<external files>/city3d/manifest.json` with
 * its `c/` files (put there with adb push, docs/plans/C-716.md §6) replaces the configured address.
 */
@OptIn(MapboxExperimental::class)
internal class CityBuildings(private val view: MapView, private val changed: () -> Unit) {
    private val handler = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor { r -> Thread(r, "gensen-city").apply { isDaemon = true } }
    private var base = ""
    private var cacheMb = 0
    private var cache: CityChunkCache? = null
    private var manifest: CityManifest? = null
    private var manifestAt = 0L
    private var manifestLoading = false
    private var manifestFailedAt = -CityPayload.MANIFEST_RETRY_MS
    private val registered = linkedMapOf<String, CityLoaded>() // In the style now, by chunk key.
    private val wanted = mutableSetOf<String>() // The last view's chunks.
    private var claimed: Set<String> = emptySet()
    private var installed = false
    private var shown = false
    private var opacity = 0.0
    private var minZoom = CityPayload.MIN_ZOOM // The parcel layers' own when higher: the city and the grey layer start together.
    private var closed = false
    private var changePending = false
    private val arrivals = ArrayDeque<CityLoaded>() // Downloaded or read, waiting their turn on the main thread.
    private var verbose = false
    private val shells = mutableMapOf<String, String>() // The coloured shells in the style: parcel -> model id.
    private val shellCache = CityShellCache() // What they were built from, so an unchanged one is not built again.
    private var shellData = "" // Their anchors last sent.
    private val map get() = view.mapboxMap

    /** Drawing some of the city: dusk lights and the claim colours' emissive strength follow it. With nothing to draw
     *  (offline with an empty cache, no data uploaded) the tilted map stays exactly as before. */
    val active: Boolean get() = installed && registered.isNotEmpty()
    /** [active] and the camera close enough for the city's layers to draw (V-2613: under it the map shows none of them). */
    val drawing: Boolean get() = active && map.isValid() && map.cameraState.zoom >= minZoom
    /** The parcels the drawn chunks show. */
    val covered: Set<String> get() = CityPayload.covered(registered.values.map { it.chunk })
    /** Their highest points, for the coloured boxes over them. */
    val tops: Map<String, Double> get() = registered.values.flatMap { it.chunk.tops.entries }.associate { it.key to it.value }

    /** The configured address and cache size ("" turns the city off); a new address starts over. */
    fun configure(url: String, cacheMb: Int, allowLocal: Boolean) {
        if (closed) return
        verbose = allowLocal
        val context = view.context
        val local = context.getExternalFilesDir(null)?.let { File(it, "city3d") }
        val next = if (url.isNotEmpty() && allowLocal && local != null && File(local, "manifest.json").isFile) "file://${local.absolutePath}/" else url
        if (next == base && cacheMb == this.cacheMb) return
        if (next != url) log("local test data at $next")
        base = next; this.cacheMb = cacheMb
        cache?.close()
        cache = if (next.isEmpty()) null else CityChunkCache(File(context.cacheDir, "city3d"), cacheMb * 1024L * 1024L, io, { handler.post(it) }) { log(it) }
        manifest = null; manifestAt = 0L; manifestFailedAt = -CityPayload.MANIFEST_RETRY_MS
        manifestLoading = false // The closed cache never answers; a late answer for the old address is dropped anyway.
    }

    /** Our models, sources and (hidden) layers, under [below]; after a new style too (its models start empty). */
    fun install(style: Style, below: String?, minZoom: Double): Boolean {
        remove(style)
        if (closed || cache == null) return false
        clearOldShells()
        this.minZoom = maxOf(CityPayload.MIN_ZOOM, minZoom)
        for ((id, asset) in CityPayload.SHARED_MODELS) {
            if (style.hasStyleModel(id)) continue
            val added = style.addStyleModel(id, "asset://$asset")
            if (added.isError) { log("model $id refused: ${added.error}"); return false }
        }
        for (id in CityPayload.SOURCES) {
            if (style.addStyleSource(id, value(CityPayload.source())).isError) { log("source $id refused"); remove(style); return false }
        }
        val position = below?.let { LayerPosition(null, it, null) }
        for (json in CityPayload.layers() + CityPayload.stateLayer(this.minZoom)) {
            val layer = JsonParser.parseString(json).asJsonObject
            if (layer.get("minzoom").asDouble < this.minZoom) layer.addProperty("minzoom", this.minZoom)
            val added = style.addStyleLayer(value(layer.toString()), position)
            if (added.isError) { log("layer ${layer.get("id").asString} refused: ${added.error}"); remove(style); return false }
        }
        installed = true; shown = false; opacity = 0.0
        return true // The manifest is asked for the first time the map tilts (refresh).
    }

    fun remove(style: Style?) {
        if (style != null) {
            for (id in CityPayload.LAYERS.reversed()) if (style.styleLayerExists(id)) style.removeStyleLayer(id)
            for (id in CityPayload.SOURCES) if (style.styleSourceExists(id)) style.removeStyleSource(id)
            for (loaded in registered.values) removeModels(style, loaded)
            for (id in shells.values) if (style.hasStyleModel(id)) style.removeStyleModel(id)
        }
        for (id in shells.values) File(shellDir, "$id.glb").delete()
        shells.clear(); shellData = ""; shellCache.clear()
        val wasActive = active
        registered.clear(); wanted.clear(); arrivals.clear(); installed = false; shown = false
        cache?.pin(emptySet())
        if (wasActive) changed()
    }

    /** Tilted: shown at [next] opacity (fading in like the grey layer); flat: hidden. */
    fun setShown(style: Style, next: Double) {
        if (!installed) return
        val visible = next > 0.0
        if (visible != shown) for (id in CityPayload.LAYERS) style.setStyleLayerProperty(id, "visibility", Value(if (visible) "visible" else "none"))
        if (visible && next != opacity) {
            for (id in CityPayload.MODEL_LAYERS) style.setStyleLayerProperty(id, "model-opacity", Value(next))
            style.setStyleLayerProperty(CityPayload.GLOW, "circle-opacity", Value(CityPayload.GLOW_OPACITY * next))
            style.setStyleLayerProperty(CityPayload.STATE, "model-opacity", Value(next))
        }
        val appeared = visible && !shown
        shown = visible; opacity = next
        if (appeared) refresh()
    }

    /**
     * The coloured shells over baked buildings (CityPayload.stateLayer), by parcel: its footprints (lon, lat rings), the
     * shell's height and colour. A shell is a small GLB in the cache directory, named by its content, so an unchanged
     * one is neither written nor registered again; C-724: nor built again ([CityShellCache]).
     */
    fun setShells(style: Style, wanted: Map<String, CityShell.Spec>) {
        if (closed || !installed || !style.styleSourceExists(CityPayload.STATE)) return
        val anchors = linkedMapOf<String, Pair<String, Pair<Double, Double>>>()
        val next = mutableMapOf<String, String>()
        for ((parcel, built) in shellCache.shells(wanted)) {
            val id = built.id
            if (!style.hasStyleModel(id)) {
                val file = File(shellDir, "$id.glb")
                val written = runCatching { shellDir.mkdirs(); file.writeBytes(built.glb) }.isSuccess
                val added = if (written) style.addStyleModel(id, "file://${file.absolutePath}") else null
                if (added == null || added.isError) { log("shell $parcel refused: ${added?.error ?: "write"}"); file.delete(); continue }
            }
            next[parcel] = id; anchors[parcel] = id to built.anchor
        }
        val data = CityPayload.stateGeoJson(anchors)
        if (data != shellData) {
            if (style.setStyleSourceProperty(CityPayload.STATE, "data", value(data)).isError) log("shells refused") else shellData = data
        }
        for (id in shells.values.toSet() - next.values.toSet()) {
            if (style.hasStyleModel(id)) style.removeStyleModel(id)
            File(shellDir, "$id.glb").delete()
        }
        shells.clear(); shells.putAll(next)
    }
    private val shellDir get() = File(view.context.cacheDir, "city3d-shells")
    /**
     * C-724 (C-716#160): shells are deleted when they go, but a killed process leaves its last ones behind. The first
     * city of a process starts with an empty directory (later ones keep it: the shells in it are this process's own).
     */
    private fun clearOldShells() {
        if (!shellsCleared.compareAndSet(false, true)) return
        val old = shellDir.listFiles().orEmpty()
        val gone = old.count { it.isFile && it.delete() }
        if (old.isNotEmpty()) log("old shells cleared $gone of ${old.size}")
    }

    /** The parcels claimed now (own or someone else's): chunks baking any of them in step aside. */
    fun setClaimed(next: Set<String>) {
        if (next == claimed) return
        claimed = next
        val style = if (map.isValid()) map.style else null
        val stale = registered.values.filter { !CityPayload.usable(it.chunk, claimed) }
        if (style != null) for (loaded in stale) unregister(style, loaded.chunk.key)
        if (stale.isNotEmpty()) { pinRegistered(); changed() }
        refresh()
    }

    /** On map idle and whenever data arrives: load and draw the chunks around the view, drop the farthest. */
    fun refresh() {
        if (closed || !installed || !shown || !map.isValid()) return
        val m = manifest ?: run { loadManifest(); return }
        if (SystemClock.uptimeMillis() - manifestAt > CityPayload.MANIFEST_REFRESH_MS) loadManifest()
        val camera = map.cameraState
        if (camera.zoom < minZoom) return
        // The ground under the screen's corners (over the horizon Mapbox clamps it to the farthest it draws).
        val w = view.width.toDouble(); val h = view.height.toDouble()
        val ground = listOf(0.0 to 0.0, w to 0.0, w to h, 0.0 to h).map { (x, y) ->
            map.coordinateForPixel(ScreenCoordinate(x, y)).let { it.longitude() to it.latitude() }
        }
        val center = camera.center.longitude() to camera.center.latitude()
        val keys = CityPayload.window(m, ground, center, camera.zoom)
        if (keys.toSet() != wanted) log("window ${keys.size} chunks at z${"%.2f".format(camera.zoom)} pitch ${"%.1f".format(camera.pitch)}")
        wanted.clear(); wanted.addAll(keys)
        val style = map.style ?: return
        val store = cache ?: return
        var drawn = false
        for (key in keys) {
            val hash = m.chunks[key] ?: continue
            if (registered[key]?.hash == hash) continue
            store.fetch(base, key, hash) { loaded -> if (loaded != null) arrived(loaded) } // From the device if it is there.
        }
        // Over the limit: the farthest chunks no longer in view go.
        val extra = registered.size - CityPayload.MAX_REGISTERED
        if (extra > 0) {
            val far = registered.keys.filter { it !in wanted }.sortedByDescending { distance(m, it, center) }.take(extra)
            for (key in far) unregister(style, key)
            drawn = drawn || far.isNotEmpty()
        }
        if (drawn) { pinRegistered(); changed() }
    }

    /**
     * V-2613: one chunk into the style per main-thread message. Registering a burst of chunks at once held the main
     * thread long enough for the touches of a tilt under way to arrive in lumps.
     */
    private fun arrived(loaded: CityLoaded) {
        if (closed || !installed) return
        arrivals.addLast(loaded)
        if (arrivals.size == 1) handler.post { registerNext() }
    }
    private fun registerNext() {
        val loaded = arrivals.removeFirstOrNull() ?: return
        if (arrivals.isNotEmpty()) handler.post { registerNext() }
        if (closed || !installed || !map.isValid()) return
        val m = manifest ?: return
        val key = loaded.chunk.key
        if (key !in wanted || m.chunks[key] != loaded.hash || registered[key]?.hash == loaded.hash) return
        val style = map.style ?: return
        if (register(style, loaded)) { pinRegistered(); changedSoon() }
    }
    /** Chunks arrive one by one: the grey layer's filter (a rebuild of its tiles) changes once per burst, not per chunk. */
    private fun changedSoon() {
        if (changePending) return
        changePending = true
        handler.postDelayed({ changePending = false; if (!closed) changed() }, CHANGE_BATCH_MS)
    }

    /** One chunk into the style (its older version out first). False if it bakes in a claimed parcel or was refused. */
    private fun register(style: Style, loaded: CityLoaded): Boolean {
        val m = manifest ?: return false
        val key = loaded.chunk.key
        if (!CityPayload.usable(loaded.chunk, claimed)) return false
        if (registered.containsKey(key)) unregister(style, key)
        val tile = loaded.tile?.let { modelId(CityPayload.tileModel(key), loaded.hash) }
        val gear = loaded.gear?.let { modelId(CityPayload.gearModel(key), loaded.hash) }
        for ((id, file) in listOfNotNull(tile?.to(loaded.tile), gear?.to(loaded.gear))) {
            val added = style.addStyleModel(id, "file://${file.absolutePath}")
            if (added.isError) { log("model $id refused: ${added.error}"); removeModels(style, loaded); return false }
        }
        val (lon, lat) = CityPayload.anchor(m, key)
        val anchors = if (tile == null) emptyList() else listOf(Feature.fromGeometry(Point.fromLngLat(lon, lat), JsonObject().apply {
            addProperty("model", tile); gear?.let { addProperty("gear", it) }
        }, key))
        val trees = loaded.chunk.trees.mapIndexed { n, t -> Feature.fromGeometry(Point.fromLngLat(t[0], t[1]), JsonObject().apply {
            addProperty("size", t[2]); addProperty("v", t[3].toInt()); add("rot", rotation(t[4]))
        }, "$key:$n") }
        // Lamps turn by where they stand, so neighbours differ and a chunk looks the same every time.
        val lamps = loaded.chunk.lamps.mapIndexed { n, p -> Feature.fromGeometry(Point.fromLngLat(p[0], p[1]), JsonObject().apply {
            add("rot", rotation(Math.floorMod((p[0] * 1e7).toLong() xor (p[1] * 1e7).toLong(), 360L).toDouble()))
        }, "$key:$n") }
        for ((source, features) in listOf(CityPayload.ANCHORS to anchors, CityPayload.TREES to trees, CityPayload.LAMPS to lamps)) {
            if (features.isNotEmpty() && style.addGeoJSONSourceFeatures(source, key, features).isError) log("$source features of $key refused")
        }
        registered[key] = loaded
        return true
    }

    private fun unregister(style: Style, key: String) {
        val loaded = registered.remove(key) ?: return
        val ids = listOf(listOf(key), loaded.chunk.trees.indices.map { "$key:$it" }, loaded.chunk.lamps.indices.map { "$key:$it" })
        for ((source, list) in listOf(CityPayload.ANCHORS, CityPayload.TREES, CityPayload.LAMPS).zip(ids)) {
            if (list.isNotEmpty() && style.styleSourceExists(source)) style.removeGeoJSONSourceFeatures(source, key, list)
        }
        removeModels(style, loaded)
    }

    private fun removeModels(style: Style, loaded: CityLoaded) {
        val key = loaded.chunk.key
        for (id in listOf(modelId(CityPayload.tileModel(key), loaded.hash), modelId(CityPayload.gearModel(key), loaded.hash))) {
            if (style.hasStyleModel(id)) style.removeStyleModel(id)
        }
    }

    private fun loadManifest() {
        val store = cache ?: return
        if (manifestLoading || closed) return
        if (manifest == null && SystemClock.uptimeMillis() - manifestFailedAt < CityPayload.MANIFEST_RETRY_MS) return
        manifestLoading = true
        val from = base
        store.manifest(from) { raw ->
            manifestLoading = false
            if (closed || from != base) return@manifest
            val next = raw?.let { runCatching { CityPayload.manifest(it) }.onFailure { e -> log("manifest refused: ${e.message}") }.getOrNull() }
            if (next == null) { manifestFailedAt = SystemClock.uptimeMillis(); return@manifest }
            manifest = next; manifestAt = SystemClock.uptimeMillis()
            log("manifest ${next.chunks.size} chunks")
            refresh()
        }
    }

    private fun pinRegistered() { cache?.pin(registered.values.map { "${it.chunk.key}.${it.hash}" }) }
    private fun distance(m: CityManifest, key: String, center: Pair<Double, Double>): Double {
        val (lon, lat) = CityPayload.anchor(m, key)
        val (x0, y0) = CityPayload.toMetres(m, center.first, center.second); val (x1, y1) = CityPayload.toMetres(m, lon, lat)
        return Math.hypot(x1 - x0, y1 - y0)
    }
    private fun modelId(prefix: String, hash: String) = "$prefix-$hash"
    private fun rotation(degrees: Double) = JsonArray().apply { add(0.0); add(0.0); add(degrees) }

    fun close() {
        if (closed) return
        remove(if (map.isValid()) map.style else null)
        closed = true; cache?.close(); cache = null
        handler.removeCallbacksAndMessages(null)
        io.shutdownNow()
    }

    /** Outside the release package at error level: some phones (vivo) keep only that by default (V-2613). */
    private fun log(text: String) { if (verbose) Log.e("GodotMapPlugin", "DYNAMIC_CITY $text") else Log.i("GodotMapPlugin", "DYNAMIC_CITY $text") }
    private companion object {
        const val CHANGE_BATCH_MS = 300L
        val shellsCleared = java.util.concurrent.atomic.AtomicBoolean(false)
    }
    private fun value(json: String): Value = requireNotNull(Value.fromJson(json).value)
}
