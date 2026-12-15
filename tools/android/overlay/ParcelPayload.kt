package com.sensen.map

import com.google.gson.JsonArray
import com.google.gson.JsonElement
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.google.gson.JsonPrimitive
import java.net.URI

internal data class ParcelSourceConfig(
    val parcelUrl: String, val buildingsUrl: String, val minZoom: Double, val addressMinZoom: Double,
    val sourceType: String = "geojson", val tiles: List<String> = emptyList(), val sourceLayer: String? = null,
    val sourceMinZoom: Int = 0, val sourceMaxZoom: Int = 22,
    val buildingSource: String = "datasf", val mapboxBuildingLayers: List<String> = listOf("building"),
    /** C-124: set by the player's Retry or the building load timeout; a building copy still loading is fetched again. */
    val refetchBuildings: Boolean = false,
    /** C-716: where the scheme B city chunks are (manifest.json and c/, https, ending in "/"); "" draws none. */
    val cityUrl: String = "",
    /** C-716: the most the downloaded city chunks may take on the device, MB. */
    val cityCacheMb: Int = CityPayload.DEFAULT_CACHE_MB,
    /** C-716: test data put on the phone may stand in for [cityUrl] (never in the release package; Godot decides). */
    val cityLocal: Boolean = false,
)
/** C-130: the dynamic farm starter zone marker, its own layer: the zone's boundary ring ([lng, lat], closed) and style. */
internal data class StarterZoneMarker(
    val ring: List<Pair<Double, Double>>, val lineColor: String, val lineWidth: Double, val maskColor: String, val maskOpacity: Double,
)
/** C-314: one part of a parcel's miniature, already placed by Godot (parcel_miniatures.gd). */
internal data class MiniaturePart(val model: String, val lng: Double, val lat: Double, val yaw: Double, val scale: List<Double>, val lift: Double)
internal data class ParcelMiniature(val id: String, val parts: List<MiniaturePart>)
internal object ParcelPayload {
    const val EMPTY_COLLECTION = "{\"type\":\"FeatureCollection\",\"features\":[]}"
    private val idPattern = Regex("p-[A-Za-z0-9._:*-]{1,126}")
    val propertyKeys = setOf("block_id", "parcel_id", "selection_unit", "name", "address", "address_count", "center", "center_lon", "center_lat", "bbox", "cell_count", "core_cell_count", "extension_cell_count", "total_cell_count", "farm_path", "source_area_m2", "inset_area_m2", "building_count")
    fun validId(id: String): Boolean = idPattern.matches(id)
    fun config(raw: String): ParcelSourceConfig {
        require(raw.length <= 16384)
        val input = JsonParser.parseString(raw).asJsonObject
        require(input.get("promote_id")?.asString == "block_id") { "promote_id_must_be_block_id" }
        fun url(text: String, template: Boolean = false): String {
            var parsed = text
            if (template) {
                for (key in listOf("{z}", "{x}", "{y}")) {
                    require(parsed.split(key).size == 2) { "xyz_template_required" }
                    parsed = parsed.replace(key, "0")
                }
            }
            val uri = URI(parsed)
            require(uri.scheme == "https" && !uri.host.isNullOrBlank() && uri.rawUserInfo == null && uri.fragment == null) { "https_source_required" }
            return text
        }
        val type = input.get("source_type")?.asString ?: "geojson"
        val building = input.get("building_source")?.asString ?: "datasf"
        require(type in listOf("geojson", "vector") && building in listOf("mapbox", "datasf"))
        val parcelUrl = input.get("parcel_url")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        val tiles = input.getAsJsonArray("parcel_tiles")?.map { url(it.asString, true) }.orEmpty()
        require(tiles.size <= 4)
        val layer = input.get("parcel_source_layer")?.takeUnless { it.isJsonNull }?.asString
        val sourceMin = if (type == "vector") input.get("source_minzoom")?.asInt ?: 15 else 0
        val sourceMax = if (type == "vector") input.get("source_maxzoom")?.asInt ?: 18 else 22
        if (type == "vector") {
            require((parcelUrl.isNotEmpty()) != tiles.isNotEmpty()) { "one_tile_locator_required" }
            require(layer != null && Regex("[A-Za-z0-9_-]{1,64}").matches(layer)) { "source_layer_required" }
            require(sourceMin in 0..sourceMax && sourceMax <= 22)
        } else require(parcelUrl.isNotEmpty() && tiles.isEmpty())
        if (parcelUrl.isNotEmpty()) url(parcelUrl)
        val buildingsUrl = input.get("buildings_url")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        if (building == "datasf") url(buildingsUrl)
        val layers = input.getAsJsonArray("mapbox_building_layers")?.map { it.asString } ?: listOf("building")
        require(layers.size in 1..8 && layers.distinct().size == layers.size && layers.all { Regex("[A-Za-z0-9_-]{1,80}").matches(it) })
        val min = input.get("min_zoom").asDouble; val address = input.get("address_min_zoom").asDouble
        require(min.isFinite() && address.isFinite() && min in 0.0..22.0 && address in min..22.0)
        val refetch = input.get("refetch_buildings")?.let { require(it.isJsonPrimitive && it.asJsonPrimitive.isBoolean); it.asBoolean } ?: false
        // C-716: optional; the city chunks need the DataSF buildings (they replace those buildings' 3D layer).
        val city = input.get("city_url")?.takeUnless { it.isJsonNull }?.let { require(it.isJsonPrimitive && it.asJsonPrimitive.isString); it.asString }.orEmpty()
        if (city.isNotEmpty()) { url(city); require(city.endsWith("/") && '?' !in city && building == "datasf") { "city_url_invalid" } }
        val cacheMb = input.get("city_cache_mb")?.let { require(it.isJsonPrimitive && it.asJsonPrimitive.isNumber); it.asInt } ?: CityPayload.DEFAULT_CACHE_MB
        require(cacheMb in CityPayload.CACHE_MB_RANGE) { "city_cache_mb_out_of_range" }
        val local = input.get("city_local")?.let { require(it.isJsonPrimitive && it.asJsonPrimitive.isBoolean); it.asBoolean } ?: false
        return ParcelSourceConfig(parcelUrl, buildingsUrl, min, address, type, tiles, layer, sourceMin, sourceMax, building, layers, refetch, city, cacheMb, local)
    }
    fun states(raw: String): Map<String, ParcelVisualState> {
        require(raw.length <= 1024 * 1024)
        val batch = JsonParser.parseString(raw).asJsonArray
        require(batch.size() <= 3000)
        val result = linkedMapOf<String, ParcelVisualState>()
        for (entry in batch) {
            val item = entry.asJsonObject
            val idValue = item.get("block_id") ?: error("block_id_required")
            require(idValue.isJsonPrimitive && idValue.asJsonPrimitive.isString)
            val id = idValue.asString
            require(validId(id) && !result.containsKey(id))
            fun bit(name: String): Boolean {
                val value = item.get(name) ?: error("state_field_missing")
                require(value.isJsonPrimitive && value.asJsonPrimitive.isBoolean)
                return value.asBoolean
            }
            // C-311: "candidate" is optional (false when absent), so a batch without it keeps its meaning.
            val candidate = item.get("candidate")?.let { require(it.isJsonPrimitive && it.asJsonPrimitive.isBoolean); it.asBoolean } ?: false
            result[id] = ParcelVisualState(bit("selected"), bit("claimed"), bit("own"), candidate)
        }
        return result
    }
    /** Claimer names keyed by parcel. Nicknames stay plain strings: they become string literals, never expressions. */
    fun claims(raw: String): Map<String, String> {
        require(raw.length <= 1024 * 1024)
        val input = JsonParser.parseString(raw).asJsonArray
        require(input.size() <= 3000)
        val names = linkedMapOf<String, String>()
        for (entry in input) {
            val item = entry.asJsonObject
            val id = item.get("block_id").asString; require(validId(id) && !names.containsKey(id))
            val nickname = item.get("nickname").asString; require(nickname.length in 1..80)
            names[id] = nickname
        }
        return names
    }
    /** text-field for the parcel source: each claimed block_id maps to its claimer's name, everything else to "". */
    fun claimLabel(names: Map<String, String>): String {
        if (names.isEmpty()) return JsonPrimitive("").toString()
        return JsonArray().apply {
            add("match"); add(JsonArray().apply { add("get"); add("block_id") })
            for ((id, nickname) in names) { add(id); add(nickname) }
            add("")
        }.toString()
    }
    /** Only claimed parcels are labelled; an empty filter list still parses as a valid expression. */
    fun claimFilter(names: Map<String, String>): String = JsonArray().apply {
        add("in"); add(JsonArray().apply { add("get"); add("block_id") })
        add(JsonArray().apply { add("literal"); add(JsonArray().apply { names.keys.forEach { add(it) } }) })
    }.toString()
    // C-112 (C-103#18): the buildings of one's own parcel green, of someone else's red, deeper while selected; others
    // are not drawn. Claimable yellow is the selected building's highlight (C-28).
    const val OWN_COLOR = "#3E9B55"
    const val TAKEN_COLOR = "#D2493F"
    const val CLAIMABLE_COLOR = "#FFD15C"
    const val OWN_OPACITY = 0.55
    const val OWN_SELECTED_OPACITY = 0.75
    const val TAKEN_OPACITY = 0.5
    const val TAKEN_SELECTED_OPACITY = 0.7
    /**
     * `["match", ["get","block_id"], [ids…], value, …, fallback]`: a hash lookup per building however many parcels are
     * owned. Empty groups are left out; with none left a never-matching "" (given the fallback) keeps it a valid,
     * feature-dependent expression, so the layer stays hit-tested when nothing is owned.
     */
    private fun byParcel(groups: List<Pair<Collection<String>, Any>>, fallback: Any): String = JsonArray().apply {
        fun put(value: Any) = if (value is Number) add(value) else add(value.toString())
        add("match"); add(JsonArray().apply { add("get"); add("block_id") })
        val used = groups.filter { it.first.isNotEmpty() }
        if (used.isEmpty()) { add(""); put(fallback) }
        for ((ids, value) in used) { add(JsonArray().apply { ids.forEach { add(it) } }); put(value) }
        put(fallback)
    }.toString()
    private fun ids(states: Map<String, ParcelVisualState>, test: (ParcelVisualState) -> Boolean) = states.filterValues(test).keys
    /** fill-color of the DataSF building layer. */
    fun buildingColor(states: Map<String, ParcelVisualState>): String = byParcel(listOf(ids(states) { it.own } to OWN_COLOR), TAKEN_COLOR)
    /** fill-opacity of the DataSF building layer: 0 for every building whose parcel is neither own nor someone else's. */
    fun buildingOpacity(states: Map<String, ParcelVisualState>): String = byParcel(listOf(
        ids(states) { it.own && !it.selected } to OWN_OPACITY, ids(states) { it.own && it.selected } to OWN_SELECTED_OPACITY,
        ids(states) { it.claimed && !it.own && !it.selected } to TAKEN_OPACITY, ids(states) { it.claimed && !it.own && it.selected } to TAKEN_SELECTED_OPACITY,
    ), 0.0)

    // C-311 (SEN-C-303#3, SEN-C-200 做法 A): the DataSF buildings standing up in 3D once the player tilts the map.
    // Each colour is what the flat map shows for that building (its fill over the building paint), so a building keeps
    // its colour when it stands up; a still-free house the starter offer lights (C-286) gets a colour of its own.
    /** A selected building stands this much taller than its height (SEN-C-303#3 选中地块变 3D: 拉高变色). */
    const val SELECTED_RAISE_M = 8.0
    /** A building without a matched Mapbox height (see ParcelBuildingHeights): about three storeys. */
    const val DEFAULT_HEIGHT_M = 9.0
    /** C-286's offered houses in 3D: the deep gold of the ring on the lit house (UiTokens.COLOR_GOLD_DEEP family). */
    const val CANDIDATE_COLOR = "#E9B43C"
    /** The map stays flat (no 3D layer, no lights) below this pitch, and the buildings fade in up to [EXTRUSION_FULL_PITCH]. */
    const val EXTRUSION_MIN_PITCH = 1.0
    const val EXTRUSION_FULL_PITCH = 10.0
    /** `#rrggbb` of [color] at [opacity] over [under] (both `#rrggbb`). */
    fun over(color: String, opacity: Double, under: String): String {
        fun rgb(hex: String) = listOf(1, 3, 5).map { hex.substring(it, it + 2).toInt(16) }
        val top = rgb(color); val bottom = rgb(under)
        return "#" + top.indices.joinToString("") { "%02X".format(Math.round(top[it] * opacity + bottom[it] * (1 - opacity)).toInt()) }
    }
    /** Streets v12's building paint, hsl(20, 15%, 85%) as `#rrggbb`: the neutral 3D building and what the fills lie over. */
    const val BUILDING_3D_COLOR = "#DED7D3"
    /** One look per building, by priority: the claimable selection, own (deeper when selected), someone else's (deeper
     *  when selected), an offered free house. Match labels must be unique, so each parcel lands in one group only. */
    private fun extrusionGroups(states: Map<String, ParcelVisualState>, claimable: String): List<Pair<Set<String>, String>> {
        val picked = if (validId(claimable)) claimable else ""
        val groups = linkedMapOf(
            "claimable" to mutableSetOf<String>(), "own_selected" to mutableSetOf(), "own" to mutableSetOf(),
            "taken_selected" to mutableSetOf(), "taken" to mutableSetOf(), "candidate" to mutableSetOf(),
        )
        if (picked.isNotEmpty()) groups.getValue("claimable").add(picked)
        for ((id, s) in states) {
            if (id == picked) continue
            val group = when {
                s.own -> if (s.selected) "own_selected" else "own"
                s.claimed -> if (s.selected) "taken_selected" else "taken"
                s.candidate -> "candidate"
                else -> null
            }
            if (group != null) groups.getValue(group).add(id)
        }
        val base = BUILDING_3D_COLOR
        val colors = mapOf(
            "claimable" to over(CLAIMABLE_COLOR, 0.65, base), "own_selected" to over(OWN_COLOR, OWN_SELECTED_OPACITY, base),
            "own" to over(OWN_COLOR, OWN_OPACITY, base), "taken_selected" to over(TAKEN_COLOR, TAKEN_SELECTED_OPACITY, base),
            "taken" to over(TAKEN_COLOR, TAKEN_OPACITY, base), "candidate" to CANDIDATE_COLOR,
        )
        return groups.map { (name, ids) -> ids to colors.getValue(name) }
    }
    /** fill-extrusion-color of the 3D building layer; [claimable] is the claimable selection's parcel ("" for none). */
    fun extrusionColor(states: Map<String, ParcelVisualState>, claimable: String): String =
        byParcel(extrusionGroups(states, claimable).map { it.first to it.second as Any }, BUILDING_3D_COLOR)
    /** The same colours by parcel (the coloured ones only). */
    fun extrusionColors(states: Map<String, ParcelVisualState>, claimable: String): Map<String, String> =
        extrusionGroups(states, claimable).flatMap { (ids, color) -> ids.map { it to color } }.toMap()
    /** The parcels standing taller: the selected one (claimable, own or someone else's). */
    fun raised(states: Map<String, ParcelVisualState>, claimable: String): Set<String> =
        (states.filterValues { it.selected && (it.own || it.claimed) }.keys + listOfNotNull(claimable.takeIf { validId(it) })).toSet()
    /**
     * fill-extrusion-height: the parcel's matched Mapbox height ([heights], whole metres, see ParcelBuildingHeights) or
     * [DEFAULT_HEIGHT_M], raised while selected. One match branch per height, so the expression stays small and the
     * whole set changes in one style update (V-1129: per-parcel feature states stalled the tilted map).
     */
    fun extrusionHeight(states: Map<String, ParcelVisualState>, claimable: String, heights: Map<String, Double> = emptyMap()): String {
        val byHeight = heights.entries.filter { validId(it.key) && it.value.isFinite() && it.value > 0.0 }
            .groupBy({ it.value }, { it.key }).toSortedMap()
        val height = byParcel(byHeight.map { (metres, ids) -> ids to metres as Any }, DEFAULT_HEIGHT_M)
        return """["+",$height,${byParcel(listOf(raised(states, claimable) to SELECTED_RAISE_M), 0.0)}]"""
    }
    /** fill-extrusion-opacity for a camera pitch: 0 (layer hidden) while flat, fading in to 1 by [EXTRUSION_FULL_PITCH],
     *  in steps of 0.1 so a pinch does not restyle the layer every frame. */
    fun extrusionOpacity(pitch: Double): Double {
        if (!pitch.isFinite() || pitch < EXTRUSION_MIN_PITCH) return 0.0
        val t = (pitch - EXTRUSION_MIN_PITCH) / (EXTRUSION_FULL_PITCH - EXTRUSION_MIN_PITCH)
        return (Math.round(t.coerceIn(0.0, 1.0) * 10) / 10.0).coerceAtLeast(0.1)
    }
    /**
     * The 3D lights while the buildings stand (no shadows: SEN-C-200 F, the map went black with them). Mapbox lights
     * the flat map (ground, roads, labels) too, in linear colour: ambient + directional × cos(sun's angle from vertical).
     * V-1129 measured the first values on a phone: 0.5 + 0.58 × cos 40° = 0.944, i.e. white 255 → 248 and the base
     * (241,237,227) → (235,231,221), and the lights stayed after flattening. [SUN_INTENSITY] makes that sum exactly 1,
     * so the 2D map keeps its colours tilted and flat alike, while walls turn from about 0.90 (towards the sun) to 0.42
     * (away), linear.
     */
    const val AMBIENT_INTENSITY = 0.5
    const val SUN_POLAR_DEG = 40.0
    const val SUN_AZIMUTH_DEG = 210.0
    /** (1 − ambient) / cos 40°, rounded up so the ground is never darker than before. */
    const val SUN_INTENSITY = 0.6528
    const val LIGHTS = """[{"id":"gensen-ambient","type":"ambient","properties":{"color":"#ffffff","intensity":$AMBIENT_INTENSITY}},""" +
        """{"id":"gensen-sun","type":"directional","properties":{"color":"#ffffff","intensity":$SUN_INTENSITY,"direction":[$SUN_AZIMUTH_DEG,$SUN_POLAR_DEG],"cast-shadows":false}}]"""

    /**
     * V-1133/V-1134: read the building heights again once the camera has moved this far from the last read: the last
     * read's centre [dx], [dy] pixels off the screen centre by more than half the shorter side, or the zoom changed by
     * half a level. Over loaded tiles a pan brings no tile event, so without this new parcels in view kept 9 m.
     */
    fun heightsMoved(dx: Double, dy: Double, width: Double, height: Double, dZoom: Double): Boolean {
        if (!dx.isFinite() || !dy.isFinite() || !dZoom.isFinite()) return true
        return Math.hypot(dx, dy) > 0.5 * minOf(width, height) || Math.abs(dZoom) >= 0.5
    }
    /**
     * The 2D lighting to put back when the map goes flat, from the style's own lights (`getStyleLights`, id and type,
     * with each light's set properties): V-1129 found that "[]" left our lights on. A style without lights (Streets
     * v12) gets the classic "flat" light, which lights only 3D layers, as before our lights.
     */
    fun restoreLights(own: List<Triple<String, String, Map<String, JsonElement>>>): String = JsonArray().apply {
        if (own.isEmpty()) add(JsonParser.parseString(FLAT_LIGHT))
        for ((id, type, properties) in own) add(JsonObject().apply {
            addProperty("id", id); addProperty("type", type)
            add("properties", JsonObject().apply { properties.forEach { (k, v) -> add(k, v) } })
        })
    }.toString()
    const val FLAT_LIGHT = """{"id":"gensen-flat","type":"flat","properties":{}}"""
    /** Each light type's properties to read back with getStyleLightProperty (Mapbox style spec, `lights`). */
    val LIGHT_PROPERTIES = mapOf(
        "flat" to listOf("anchor", "color", "intensity", "position"),
        "ambient" to listOf("color", "intensity"),
        "directional" to listOf("color", "intensity", "direction", "cast-shadows", "shadow-intensity"),
    )
    /**
     * C-311 (C-311#31 第 3 条): while tilted, the coloured fills and the 3D buildings go under the base map's first text
     * label above its buildings, so road and place names lie over the buildings; flat, the fills go back on top of the
     * labels (as before C-311). [layers] is the style's layer stack bottom-up as id to type; null if it has no such label.
     */
    fun firstBaseLabel(layers: List<Pair<String, String>>, hasText: (String) -> Boolean): String? =
        labelAfter(layers, layers.indexOfFirst { it.first == "building" }, hasText)
    /**
     * C-355 (V-1211, V-1259): the base map's house and block numbers (Streets v12; housenum-label in older styles), which
     * covered half a miniature's cottage. Tilted, the miniatures go under the first text label above the last of them, so
     * over every number (and Streets v12's building-entrance refs just below them) and still under the road and place
     * names; the parcel's own number belongs to the building the miniature replaced. A label whose text is the tiles'
     * house_num counts too. No number layer: the same label as firstBaseLabel.
     */
    fun labelOverNumbers(layers: List<Pair<String, String>>, isNumber: (String) -> Boolean, hasText: (String) -> Boolean): String? {
        val after = maxOf(layers.indexOfFirst { it.first == "building" }, layers.indexOfLast { it.second == "symbol" && isNumber(it.first) })
        return labelAfter(layers, after, hasText)
    }
    val NUMBER_LABELS = setOf("building-number-label", "block-number-label", "housenum-label")
    fun numberLabel(id: String, textField: String?): Boolean = id in NUMBER_LABELS || textField?.contains("house_num") == true
    private fun labelAfter(layers: List<Pair<String, String>>, after: Int, hasText: (String) -> Boolean): String? =
        layers.withIndex().firstOrNull { (i, layer) ->
            i > after && layer.second == "symbol" && !layer.first.startsWith("gensen-") && hasText(layer.first)
        }?.value?.first

    // C-314 (SEN-C-200 3b/3c, owner SEN-C-303#3): the claimed parcels' miniatures, put together in Godot
    // (parcel_miniatures.gd) from the owner-approved C-313 parts and drawn by one Mapbox model layer while the map is tilted.
    /** The C-313 parts, packaged as Android assets `gensen_mini_<name>.glb` by tools/android/setup_android_build.sh. */
    val MINIATURE_MODELS = listOf("base_1", "base_2", "base_3", "cottage", "coop", "barn", "sheep_pen")
    fun miniatureAsset(name: String) = "gensen_mini_$name.glb"
    fun miniatureModelId(name: String) = "gensen-mini-$name"
    /** At most this many parts in one batch (Godot sends at most its configurable max_parts, 2000 at the very most). */
    const val MAX_MINIATURE_PARTS = 4000
    /**
     * `{"parcels":[{"block_id","parts":[[model, lng, lat, yaw, [sx, sy, sz], lift], …]}]}`. Yaw is Mapbox's model-rotation
     * z in degrees, scale its model-scale, lift metres above the ground (a building on its base's deck). Anything malformed
     * refuses the whole batch, so a bad one never half-draws.
     */
    fun miniatures(raw: String): List<ParcelMiniature> {
        require(raw.length <= 2 * 1024 * 1024)
        val list = JsonParser.parseString(raw).asJsonObject.getAsJsonArray("parcels")
        require(list.size() <= 3000)
        val seen = mutableSetOf<String>()
        var total = 0
        return list.map { entry ->
            val item = entry.asJsonObject
            val id = item.get("block_id").let { require(it.isJsonPrimitive && it.asJsonPrimitive.isString); it.asString }
            require(validId(id) && seen.add(id))
            val parts = item.getAsJsonArray("parts")
            require(parts.size() in 1..17)
            total += parts.size(); require(total <= MAX_MINIATURE_PARTS)
            ParcelMiniature(id, parts.map { p ->
                val part = p.asJsonArray
                require(part.size() == 6)
                fun number(i: Int, range: ClosedFloatingPointRange<Double>) = part[i].also { require(it.isJsonPrimitive && it.asJsonPrimitive.isNumber) }
                    .asDouble.also { require(it.isFinite() && it in range) }
                val model = part[0].also { require(it.isJsonPrimitive && it.asJsonPrimitive.isString) }.asString
                require(model in MINIATURE_MODELS)
                val scale = part[4].asJsonArray.also { require(it.size() == 3) }.map {
                    require(it.isJsonPrimitive && it.asJsonPrimitive.isNumber); it.asDouble.also { s -> require(s.isFinite() && s > 0.0 && s <= 100.0) }
                }
                MiniaturePart(model, number(1, -180.0..180.0), number(2, -85.0..85.0), number(3, -360.0..360.0), scale, number(5, 0.0..50.0))
            })
        }
    }
    /**
     * C-850 (owner C-850#55 “不花耕地”): the bases, stretched to the parcel, looked pulled out of shape on long and wide
     * parcels, so they are no longer drawn; Godot still sends them for one's own base's tap (Q-587, ParcelMiniaturePick)
     * and the selection's footprint. The files stay packaged (the miniatures' asset check).
     */
    val UNDRAWN_MINIATURES = setOf("base_1", "base_2", "base_3")
    /** The model layer's source: one point per drawn part, its model id and transform as properties the layer reads. */
    fun miniatureGeoJson(list: List<ParcelMiniature>): String = JsonObject().apply {
        addProperty("type", "FeatureCollection")
        add("features", JsonArray().apply {
            for (parcel in list) for (part in parcel.parts) if (part.model !in UNDRAWN_MINIATURES) add(JsonObject().apply {
                addProperty("type", "Feature")
                add("properties", JsonObject().apply {
                    addProperty("block_id", parcel.id); addProperty("model", miniatureModelId(part.model))
                    add("rotation", JsonArray().apply { add(0.0); add(0.0); add(part.yaw) })
                    add("scale", JsonArray().apply { part.scale.forEach { add(it) } })
                    add("translation", JsonArray().apply { add(0.0); add(0.0); add(part.lift) })
                })
                add("geometry", JsonObject().apply {
                    addProperty("type", "Point"); add("coordinates", JsonArray().apply { add(part.lng); add(part.lat) })
                })
            })
        })
    }.toString()
    /** The model layer: each point's own model and transform. No shadows (SEN-C-200 F), lit like the 3D buildings. */
    fun miniatureLayer(id: String, source: String, minZoom: Double): String =
        """{"id":"$id","type":"model","source":"$source","minzoom":$minZoom,"layout":{"visibility":"none","model-id":["get","model"]},""" +
            """"paint":{"model-type":"common-3d","model-rotation":["array","number",3,["get","rotation"]],"model-scale":["array","number",3,["get","scale"]],""" +
            """"model-translation":["array","number",3,["get","translation"]],"model-opacity":1,"model-cast-shadows":false,"model-receive-shadows":false}}"""
    /** filter of the 3D building layer: a parcel shown as a miniature has no 3D building of its own. */
    fun withoutMiniatures(ids: Collection<String>): String = JsonArray().apply {
        add("!"); add(JsonArray().apply {
            add("in"); add(JsonArray().apply { add("get"); add("block_id") })
            add(JsonArray().apply { add("literal"); add(JsonArray().apply { ids.filter { validId(it) }.forEach { add(it) } }) })
        })
    }.toString()

    /** C-130 (C-129#6): drawn under the DataSF buildings at the parcel zooms, so the visible building is the DataSF
     *  footprint that every colour fills; buildings outside the dataset stay visible, lighter. */
    const val MAPBOX_BUILDING_UNDER_DATASF = 0.3
    /** Mapbox Streets v12 `building` paint, if the style has none to copy. */
    const val BUILDING_BASE_COLOR = "hsl(20, 15%, 85%)"
    const val BUILDING_BASE_OUTLINE = "hsl(20, 10%, 79%)"
    /** Mapbox's building fill-opacity while parcels show: its own fade-in up to the parcel zoom, then [MAPBOX_BUILDING_UNDER_DATASF]. */
    fun mapboxBuildingOpacity(minZoom: Double): String =
        """["interpolate",["linear"],["zoom"],15,0,${maxOf(15.5, minZoom)},$MAPBOX_BUILDING_UNDER_DATASF]"""

    private val colorPattern = Regex("#[0-9A-Fa-f]{6}")
    /** C-130 starter zone: "" clears the marker (null); anything malformed fails, so a bad zone never half-draws. */
    fun starterZone(raw: String): StarterZoneMarker? {
        if (raw.isEmpty()) return null
        require(raw.length <= 65536)
        val input = JsonParser.parseString(raw).asJsonObject
        val ring = input.getAsJsonArray("boundary").map { point ->
            val pair = point.asJsonArray
            require(pair.size() == 2)
            val lng = pair[0].asDouble; val lat = pair[1].asDouble
            require(lng.isFinite() && lat.isFinite() && lng in -180.0..180.0 && lat in -85.0..85.0)
            lng to lat
        }
        require(ring.size in 4..512 && ring.first() == ring.last()) { "closed_ring_required" }
        fun color(key: String) = input.get(key).asString.also { require(colorPattern.matches(it)) }
        fun number(key: String, range: ClosedFloatingPointRange<Double>) = input.get(key).asDouble.also { require(it.isFinite() && it in range) }
        return StarterZoneMarker(ring, color("line_color"), number("line_width", 0.5..12.0), color("mask_color"), number("mask_opacity", 0.0..1.0))
    }
    /** Twice the signed area in degrees (positive = counter-clockwise with north up). */
    internal fun signedArea(ring: List<Pair<Double, Double>>): Double =
        ring.zipWithNext().sumOf { (a, b) -> a.first * b.second - b.first * a.second }
    /**
     * C-724 (V-2638): whether a building lies outside the zone, i.e. under its wash: its footprint's centre (the mean of
     * its outer ring's points, lng/lat interleaved) tested against the zone ring (even-odd). A footprint without points
     * counts as inside.
     */
    fun outsideZone(zone: List<Pair<Double, Double>>, footprint: DoubleArray): Boolean {
        val points = footprint.size / 2
        if (points == 0) return false
        val x = (0 until points).sumOf { footprint[it * 2] } / points
        val y = (0 until points).sumOf { footprint[it * 2 + 1] } / points
        var inside = false
        for ((a, b) in zone.zipWithNext()) {
            if ((a.second > y) != (b.second > y) && x < a.first + (y - a.second) * (b.first - a.first) / (b.second - a.second)) inside = !inside
        }
        return !inside
    }
    /** C-724: the zone's wash over the building paint, `#rrggbb`: what a claim colour lies over outside the zone. */
    fun washedBuilding(zone: StarterZoneMarker): String = over(zone.maskColor, zone.maskOpacity, BUILDING_3D_COLOR)
    /**
     * C-724 (V-2646): a claimed building's plate colour (CityPayload.PLATE_HEIGHT_M): its fill ([buildingColor] at
     * [buildingOpacity]) over [under], the paint the flat map shows under it ([washedBuilding] outside the zone, else
     * [BUILDING_3D_COLOR]). Null for a parcel that is not claimed.
     */
    fun plateColor(state: ParcelVisualState, under: String): String? = when {
        state.own -> over(OWN_COLOR, if (state.selected) OWN_SELECTED_OPACITY else OWN_OPACITY, under)
        state.claimed -> over(TAKEN_COLOR, if (state.selected) TAKEN_SELECTED_OPACITY else TAKEN_OPACITY, under)
        else -> null
    }
    /** C-724: fill-color of the claimed buildings' unlit underlay: [washed] for those outside the zone, else the building paint. */
    fun underColor(outside: Collection<String>, washed: String): String =
        byParcel(listOf(outside.filter { validId(it) } to washed), BUILDING_3D_COLOR)
    /** C-724: filter of the underlay: exactly these parcels' buildings (none for an empty list). */
    fun parcelsFilter(ids: Collection<String>): String = JsonArray().apply {
        val valid = ids.filter { validId(it) }.distinct()
        add("match"); add(JsonArray().apply { add("get"); add("block_id") })
        add(JsonArray().apply { if (valid.isEmpty()) add("") else valid.forEach { add(it) } }); add(true); add(false)
    }.toString()
    /**
     * The zone's two features: "mask" washes everything outside the zone (a world polygon with the zone as its hole,
     * wound opposite to the outer ring so Mapbox reads it as a hole) and "edge" is the boundary line.
     */
    fun starterZoneGeoJson(zone: StarterZoneMarker): String {
        fun ring(points: List<Pair<Double, Double>>) = JsonArray().apply { points.forEach { (x, y) -> add(JsonArray().apply { add(x); add(y) }) } }
        val world = listOf(-180.0 to -85.0, 180.0 to -85.0, 180.0 to 85.0, -180.0 to 85.0, -180.0 to -85.0) // Counter-clockwise.
        val hole = if (signedArea(zone.ring) > 0) zone.ring.reversed() else zone.ring // Clockwise.
        fun feature(kind: String, type: String, coordinates: JsonArray) = JsonObject().apply {
            addProperty("type", "Feature")
            add("properties", JsonObject().apply { addProperty("kind", kind) })
            add("geometry", JsonObject().apply { addProperty("type", type); add("coordinates", coordinates) })
        }
        return JsonObject().apply {
            addProperty("type", "FeatureCollection")
            add("features", JsonArray().apply {
                add(feature("mask", "Polygon", JsonArray().apply { add(ring(world)); add(ring(hole)) }))
                add(feature("edge", "LineString", ring(zone.ring)))
            })
        }.toString()
    }
    /** DataSF highlight: every footprint of one parcel, since its farm core is all of them (C-43 V-199). "" matches none. */
    fun buildingFilter(parcelId: String): String = JsonArray().apply {
        add("=="); add(JsonArray().apply { add("get"); add("block_id") }); add(if (validId(parcelId)) parcelId else "")
    }.toString()
    /**
     * C-860: parcel [id]'s public properties among [features] (the parcel source's features from its loaded tiles, any piece
     * of the parcel in any tile), or null if it is not among them. Where its geometry lies does not matter: a farm's core is
     * its whole building (OSM), wider than the DataSF lot on condo lots (627 Vallejo St: a 5.6 m strip under a 23 m
     * building), so a building filling the core can stand off the lot's fill entirely.
     */
    fun parcelProperties(id: String, features: List<JsonObject>): JsonObject? =
        features.firstNotNullOfOrNull { properties -> publicProperties(properties)?.takeIf { it.get("block_id").asString == id } }
    /** C-867: the farm a DataSF building feature belongs to (its block_id, dynamic_farm_gen buildings.ts), or null. */
    fun buildingParcel(properties: JsonObject?): String? {
        val id = properties?.get("block_id") ?: return null
        return if (id.isJsonPrimitive && id.asJsonPrimitive.isString && validId(id.asString)) id.asString else null
    }
    /**
     * C-867: the parcels a ground tap answers, from the parcel [fills] under the finger and the tapped DataSF building's
     * farm ([building], [buildingParcel]). The generator gives each footprint to one farm, whose core is the whole building
     * (the green or red fill), while the parcel fill is its DataSF lot, on condo lots only a strip under it (627 Vallejo St:
     * the west 5.6 m of the building). So a building answers its own farm alone, from the fills or else from the parcel source
     * ([sourced], [parcelProperties]); only when neither has it (or Mapbox's buildings, which belong to no farm) do the
     * fills answer, as before. Flat, a tap on the green off the strip found no fill: building_without_parcel.
     */
    fun groundParcels(fills: Map<String, JsonObject>, building: String?, sourced: JsonObject?): Map<String, JsonObject> {
        if (building == null) return fills
        val own = fills[building] ?: sourced?.takeIf { it.get("block_id")?.asString == building } ?: return fills
        return mapOf(building to own)
    }
    /** Copy only our public selection metadata; never geometry, device identity or arbitrary properties. */
    fun publicProperties(properties: JsonObject): JsonObject? {
        val id = properties.get("block_id") ?: return null
        if (!id.isJsonPrimitive || !id.asJsonPrimitive.isString || !validId(id.asString)) return null
        return JsonObject().apply {
            for (key in propertyKeys) properties.get(key)?.let { add(key, it) }
            if (!has("center") && properties.get("center_lon")?.isJsonPrimitive == true && properties.get("center_lat")?.isJsonPrimitive == true) {
                val lon = runCatching { properties.get("center_lon").asDouble }.getOrNull()
                val lat = runCatching { properties.get("center_lat").asDouble }.getOrNull()
                if (lon != null && lat != null && lon.isFinite() && lat.isFinite() && lon in -180.0..180.0 && lat in -90.0..90.0) {
                    add("center", JsonArray().apply { add(lon); add(lat) })
                }
            }
        }
    }
}
