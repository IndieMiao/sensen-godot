package com.sensen.map

import com.google.gson.JsonArray
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** C-716: one chunk file's header (tools/city3d/city.mjs): what it bakes in and its trees and lamps. */
internal data class CityChunk(
    val key: String, val parcels: List<String>, val excluded: List<String>, val tops: Map<String, Double>,
    val trees: List<DoubleArray>, val lamps: List<DoubleArray>, val tileBytes: Int, val gearBytes: Int,
)
/** C-716: manifest.json: the grid origin and every chunk's current content hash. */
internal data class CityManifest(val origin: Pair<Double, Double>, val chunkM: Double, val chunks: Map<String, String>)

/**
 * C-716 (SEN-Q-1150 scheme B, SEN-Q-1151 palette 乙, SEN-Q-1154 OSS + CDN): the city's stylized buildings, roof gear,
 * trees and lamps, downloaded chunk by chunk (tools/city3d) and drawn while the map is tilted in place of the DataSF
 * buildings' grey 3D layer. Pure helpers: the manifest and chunk formats, the chunk grid, the layers and the lights.
 */
internal object CityPayload {
    const val DEFAULT_CACHE_MB = 200
    val CACHE_MB_RANGE = 16..4096
    /** Chunks load and draw from this zoom (the parcel layers' own minimum is 16-17); below it a screen holds too many. */
    const val MIN_ZOOM = 16.0
    /** Scheme B (C-584 §5 SRCZ 16): the point sources' maxzoom; above it Mapbox overscales instead of cutting new tiles. */
    const val SOURCE_MAX_ZOOM = 16
    /** Roof gear and the full-detail trees from zoom 18 (C-563 GEARZ, TREEHIZ). */
    const val DETAIL_ZOOM = 18.0
    /** Chunks around the screen's edge loaded ahead (C-712 §3.1: one ring), and the most one view asks for. */
    const val WINDOW_MARGIN = 1
    const val MAX_WINDOW = 80
    /**
     * V-2621: how far from the screen's centre chunks load, in metres at [WINDOW_REACH_ZOOM] (half as far each level in):
     * just past the far edge of a 60° view at 17.5 (C-712 §3.1: 689 m). A map pushed up to 70° sees to the horizon; past
     * this the chunks are a few pixels each and the grey buildings stand in, as for any chunk not loaded.
     */
    const val WINDOW_REACH_M = 750.0
    const val WINDOW_REACH_ZOOM = 17.5
    /** The most chunk models kept registered with the style; the farthest from the screen go first. */
    const val MAX_REGISTERED = 120
    const val MAX_MANIFEST_BYTES = 4 * 1024 * 1024
    const val MAX_CHUNK_BYTES = 16 * 1024 * 1024
    /** A failed manifest is asked for again after this long (the map keeps its grey buildings meanwhile). */
    const val MANIFEST_RETRY_MS = 60_000L
    const val MANIFEST_REFRESH_MS = 10 * 60_000L

    const val ANCHORS = "gensen-city-chunks"
    const val TREES = "gensen-city-trees"
    const val LAMPS = "gensen-city-lamps"
    const val STATE = "gensen-city-state"
    const val GLOW = "gensen-city-lamp-glow"
    const val BUILDINGS = "gensen-city-buildings"
    const val GEAR = "gensen-city-gear"
    const val TREES_LO = "gensen-city-trees-lo"
    const val TREES_HI = "gensen-city-trees-hi"
    const val LAMP_MODELS = "gensen-city-lamp-models"
    /** Our layers, bottom to top: the flat lamp glow before every model (C-575: a flat layer after a model paints over it). */
    val LAYERS = listOf(GLOW, BUILDINGS, GEAR, TREES_LO, TREES_HI, LAMP_MODELS, STATE)
    val MODEL_LAYERS = listOf(BUILDINGS, GEAR, TREES_LO, TREES_HI, LAMP_MODELS)
    val SOURCES = listOf(ANCHORS, TREES, LAMPS, STATE)
    /** The shared models packaged by setup_android_build.sh (tools/android/overlay/city_models). */
    val SHARED_MODELS = (listOf("hi", "lo").flatMap { lvl -> (0..2).map { "tree_${lvl}_$it" } } + "lamp")
        .associate { "gensen-city-$it".replace('_', '-') to "gensen_city_$it.glb" }

    /** Lamp glow (乙: #FFCF80, opacity 0.35, as the prototype). */
    const val GLOW_COLOR = "#FFCF80"
    const val GLOW_OPACITY = 0.35
    /**
     * Dusk (乙's suggested start, to be tuned on the phone): ambient #9690C0 0.50, a low sun #FFCC98 0.50 from the west,
     * shadows 0.45. On only while the city is drawn; otherwise the game's own lights (ParcelPayload.LIGHTS).
     */
    const val LIGHTS = """[{"id":"gensen-ambient","type":"ambient","properties":{"color":"#9690C0","intensity":0.5}},""" +
        """{"id":"gensen-sun","type":"directional","properties":{"color":"#FFCC98","intensity":0.5,"direction":[260,60],"cast-shadows":true,"shadow-intensity":0.45}}]"""
    /**
     * V-2613: the lights [t] of the way from the game's own to dusk, t the 3D layers' fade-in (ParcelPayload.extrusionOpacity,
     * in tenths): a map only just tilted is only just dusky, as its buildings are only just there.
     */
    fun lights(t: Double): String = LIGHT_STEPS[Math.round(t.coerceIn(0.0, 1.0) * 10).toInt()]
    private val LIGHT_STEPS = (0..10).map { step ->
        val k = step / 10.0
        fun mix(a: Double, b: Double) = Math.round((a + (b - a) * k) * 10_000) / 10_000.0
        fun color(a: String, b: String) = "#" + (1..5 step 2).joinToString("") { i ->
            "%02X".format(Math.round(mix(a.substring(i, i + 2).toInt(16).toDouble(), b.substring(i, i + 2).toInt(16).toDouble())).toInt())
        }
        when (step) {
            0 -> ParcelPayload.LIGHTS
            10 -> LIGHTS
            else -> """[{"id":"gensen-ambient","type":"ambient","properties":{"color":"${color("#FFFFFF", "#9690C0")}","intensity":${mix(ParcelPayload.AMBIENT_INTENSITY, 0.5)}}},""" +
                """{"id":"gensen-sun","type":"directional","properties":{"color":"${color("#FFFFFF", "#FFCC98")}","intensity":${mix(ParcelPayload.SUN_INTENSITY, 0.5)},""" +
                """"direction":[${mix(210.0, 260.0)},${mix(ParcelPayload.SUN_POLAR_DEG, 60.0)}],"cast-shadows":true,"shadow-intensity":${mix(0.0, 0.45)}}}]"""
        }
    }
    /**
     * The claim colours stay themselves under the dusk lights (W-2458 on V-2612's screenshots: at 0.6 the selected yellow
     * #F3D386 came out #BD9D66 on top, close to 乙's warm stone wall): the 3D buildings and the coloured boxes over baked
     * buildings are this emissive while the city draws, i.e. unlit, as the city's own models are.
     */
    const val PARCEL_EMISSIVE = 1.0
    /** A coloured parcel box over a baked building: its footprint grown this much and its top this far above the building. */
    const val STATE_INFLATE_M = 0.4
    const val STATE_TOP_MARGIN_M = 0.5

    private val keyPattern = Regex("-?[0-9]{1,6}_-?[0-9]{1,6}")
    private val hashPattern = Regex("[0-9a-f]{16}")

    fun manifest(raw: String): CityManifest {
        require(raw.length <= MAX_MANIFEST_BYTES)
        val input = JsonParser.parseString(raw).asJsonObject
        require(input.get("format")?.asInt == 1) { "city_format" }
        val origin = input.getAsJsonArray("origin").also { require(it.size() == 2) }.map { it.asDouble }
        require(origin.all { it.isFinite() } && origin[0] in -180.0..180.0 && origin[1] in -85.0..85.0)
        val chunkM = input.get("chunk_m").asDouble.also { require(it.isFinite() && it in 10.0..10_000.0) }
        val chunks = input.getAsJsonObject("chunks").entrySet().associate { (k, v) ->
            require(keyPattern.matches(k) && v.isJsonPrimitive && hashPattern.matches(v.asString)); k to v.asString
        }
        require(chunks.size <= 200_000)
        return CityManifest(origin[0] to origin[1], chunkM, chunks)
    }
    fun chunkUrl(base: String, key: String, hash: String) = "${base}c/$key.$hash.bin"

    private const val R = 6378137.0
    private val K = Math.PI / 180
    /** East/north metres from the grid origin (tools/city3d/city.mjs projector). */
    fun toMetres(m: CityManifest, lon: Double, lat: Double): Pair<Double, Double> =
        (lon - m.origin.first) * K * R * Math.cos(m.origin.second * K) to (lat - m.origin.second) * K * R
    fun toLonLat(m: CityManifest, x: Double, y: Double): Pair<Double, Double> =
        m.origin.first + x / (K * R * Math.cos(m.origin.second * K)) to m.origin.second + y / (K * R)
    fun keyOf(i: Int, j: Int) = "${i}_$j"
    /** Where a chunk's models are anchored: its centre. */
    fun anchor(m: CityManifest, key: String): Pair<Double, Double> {
        val (i, j) = key.split('_').map { it.toInt() }
        return toLonLat(m, (i + 0.5) * m.chunkM, (j + 0.5) * m.chunkM)
    }
    fun reach(zoom: Double) = WINDOW_REACH_M * Math.pow(2.0, WINDOW_REACH_ZOOM - zoom)
    /**
     * The chunks of the manifest a view needs: those meeting the ground the screen shows ([ground]: lon/lat of the screen's
     * corners in turn, a trapezoid when tilted) no farther than [reach] from [center], grown by [WINDOW_MARGIN] chunks,
     * nearest to [center] first, at most [max]. V-2621: the trapezoid itself, not its bounding box, whose sides near the
     * camera are chunks off the screen.
     */
    fun window(m: CityManifest, ground: List<Pair<Double, Double>>, center: Pair<Double, Double>, zoom: Double, max: Int = MAX_WINDOW): List<String> {
        if (ground.size < 3 || (ground + center).any { !it.first.isFinite() || !it.second.isFinite() } || !zoom.isFinite()) return emptyList()
        val quad = ground.map { toMetres(m, it.first, it.second) }
        val (cx, cy) = toMetres(m, center.first, center.second)
        val r = reach(zoom)
        val i0 = Math.floor(maxOf(quad.minOf { it.first }, cx - r) / m.chunkM).toInt(); val i1 = Math.floor(minOf(quad.maxOf { it.first }, cx + r) / m.chunkM).toInt()
        val j0 = Math.floor(maxOf(quad.minOf { it.second }, cy - r) / m.chunkM).toInt(); val j1 = Math.floor(minOf(quad.maxOf { it.second }, cy + r) / m.chunkM).toInt()
        if (i1 < i0 || j1 < j0 || (i1 - i0 + 1).toLong() * (j1 - j0 + 1) > 40_000) return emptyList() // Far too wide a view: nothing to load.
        val keys = mutableMapOf<String, Double>()
        for (i in i0..i1) for (j in j0..j1) {
            val x0 = i * m.chunkM; val y0 = j * m.chunkM
            val nearest = Math.hypot(cx.coerceIn(x0, x0 + m.chunkM) - cx, cy.coerceIn(y0, y0 + m.chunkM) - cy)
            if (nearest > r || !meets(x0, y0, x0 + m.chunkM, y0 + m.chunkM, quad)) continue
            for (a in -WINDOW_MARGIN..WINDOW_MARGIN) for (b in -WINDOW_MARGIN..WINDOW_MARGIN) {
                val key = keyOf(i + a, j + b)
                if (key in m.chunks) keys[key] = Math.hypot((i + a + 0.5) * m.chunkM - cx, (j + b + 0.5) * m.chunkM - cy)
            }
        }
        return keys.entries.sortedBy { it.value }.take(max).map { it.key }
    }
    /** Whether the box [x0, x1] × [y0, y1] meets the convex polygon [poly] (separating axes: the box's and each edge's normal). */
    private fun meets(x0: Double, y0: Double, x1: Double, y1: Double, poly: List<Pair<Double, Double>>): Boolean {
        val box = listOf(x0 to y0, x1 to y0, x1 to y1, x0 to y1)
        val axes = listOf(1.0 to 0.0, 0.0 to 1.0) + poly.indices.map { n ->
            val (ax, ay) = poly[n]; val (bx, by) = poly[(n + 1) % poly.size]; (by - ay) to (ax - bx)
        }
        return axes.all { (ux, uy) ->
            val a = box.map { it.first * ux + it.second * uy }; val b = poly.map { it.first * ux + it.second * uy }
            a.max() >= b.min() && b.max() >= a.min()
        }
    }

    private const val MAGIC = "C3D1"
    /** Splits an (already gunzipped) chunk file into its header, buildings GLB and roof gear GLB. */
    fun unpack(bytes: ByteArray): Triple<CityChunk, ByteArray, ByteArray> {
        require(bytes.size >= 8 && String(bytes, 0, 4, Charsets.ISO_8859_1) == MAGIC) { "city_chunk_magic" }
        val n = ByteBuffer.wrap(bytes, 4, 4).order(ByteOrder.LITTLE_ENDIAN).int
        require(n in 2..(bytes.size - 8))
        val chunk = header(String(bytes, 8, n, Charsets.UTF_8))
        require(8L + n + chunk.tileBytes + chunk.gearBytes == bytes.size.toLong()) { "city_chunk_length" }
        val tile = bytes.copyOfRange(8 + n, 8 + n + chunk.tileBytes)
        val gear = bytes.copyOfRange(8 + n + chunk.tileBytes, bytes.size)
        return Triple(chunk, tile, gear)
    }
    fun header(raw: String): CityChunk {
        val h = JsonParser.parseString(raw).asJsonObject
        require(h.get("format")?.asInt == 1) { "city_format" }
        val key = h.get("key").asString.also { require(keyPattern.matches(it)) }
        fun ids(name: String) = h.getAsJsonArray(name)?.map { it.asString.also { id -> require(ParcelPayload.validId(id)) } }.orEmpty()
        fun points(name: String, size: Int) = h.getAsJsonArray(name)?.map { p ->
            p.asJsonArray.also { require(it.size() == size) }.map { it.asDouble }.toDoubleArray().also { v ->
                require(v.all { it.isFinite() } && v[0] in -180.0..180.0 && v[1] in -85.0..85.0)
            }
        }.orEmpty()
        val tops = h.getAsJsonObject("tops")?.entrySet()?.associate { (k, v) ->
            require(ParcelPayload.validId(k)); k to v.asDouble.also { require(it.isFinite() && it in 0.0..1000.0) }
        }.orEmpty()
        val tile = h.get("tile").asInt; val gear = h.get("gear").asInt
        require(tile in 0..MAX_CHUNK_BYTES && gear in 0..MAX_CHUNK_BYTES)
        return CityChunk(key, ids("parcels"), ids("excluded"), tops, points("trees", 5), points("lamps", 2), tile, gear)
    }

    /** A chunk can stand in for the grey buildings only while none of the parcels it bakes in is claimed now. */
    fun usable(chunk: CityChunk, claimed: Set<String>): Boolean = chunk.parcels.none { it in claimed }
    /** The parcels the drawn chunks show (the grey 3D layer leaves them out). */
    fun covered(chunks: Collection<CityChunk>): Set<String> = chunks.flatMapTo(mutableSetOf()) { it.parcels }

    /**
     * filter of the grey 3D layer while the city draws: neither the parcels the city covers nor those shown as miniatures.
     * A `match` (one hash lookup per building) rather than ParcelPayload.withoutMiniatures' `in`, which scans a list of
     * thousands of covered parcels for every building.
     */
    fun withoutParcels(ids: Collection<String>): String {
        val valid = ids.filter { ParcelPayload.validId(it) }.distinct()
        if (valid.isEmpty()) return ParcelPayload.withoutMiniatures(emptyList())
        return JsonArray().apply {
            add("match"); add(JsonArray().apply { add("get"); add("block_id") })
            add(JsonArray().apply { valid.forEach { add(it) } }); add(false); add(true)
        }.toString()
    }
    fun tileModel(key: String) = "gensen-city-tile-$key"
    fun gearModel(key: String) = "gensen-city-gear-$key"
    /** The point sources (scheme B: maxzoom 16), empty until chunks come in. */
    fun source(): String = """{"type":"geojson","maxzoom":$SOURCE_MAX_ZOOM,"data":${ParcelPayload.EMPTY_COLLECTION}}"""
    /** Every layer hidden until the map tilts; the models lit at dusk (emissive windows), casting and taking shadows. */
    fun layers(): List<String> {
        val lit = """"model-type":"common-3d","model-cast-shadows":true,"model-receive-shadows":true,"model-emissive-strength":1,"model-ambient-occlusion-intensity":0.6"""
        val rotation = """"model-rotation":["array","number",3,["get","rot"]]""" // [0, 0, degrees] per point (CityBuildings)
        val trees = """{$lit,$rotation,"model-scale":["interpolate",["linear"],["get","size"],0,["literal",[0.667,0.667,0.667]],1,["literal",[1.333,1.333,1.333]]]}"""
        fun tree(level: String) = """["match",["get","v"],0,"gensen-city-tree-$level-0",1,"gensen-city-tree-$level-1","gensen-city-tree-$level-2"]"""
        val hidden = """"visibility":"none""""
        return listOf(
            """{"id":"$GLOW","type":"circle","source":"$LAMPS","minzoom":$MIN_ZOOM,"layout":{$hidden},"paint":{"circle-color":"$GLOW_COLOR","circle-opacity":$GLOW_OPACITY,"circle-blur":1,"circle-pitch-alignment":"map","circle-radius":["interpolate",["exponential",2],["zoom"],15,3,18,26],"circle-emissive-strength":1}}""",
            """{"id":"$BUILDINGS","type":"model","source":"$ANCHORS","minzoom":$MIN_ZOOM,"layout":{$hidden,"model-id":["get","model"]},"paint":{$lit,"model-scale":[1,1,1],"model-rotation":[0,0,0]}}""",
            """{"id":"$GEAR","type":"model","source":"$ANCHORS","minzoom":$DETAIL_ZOOM,"filter":["has","gear"],"layout":{$hidden,"model-id":["get","gear"]},"paint":{$lit,"model-scale":[1,1,1],"model-rotation":[0,0,0]}}""",
            """{"id":"$TREES_LO","type":"model","source":"$TREES","minzoom":$MIN_ZOOM,"maxzoom":$DETAIL_ZOOM,"layout":{$hidden,"model-id":${tree("lo")}},"paint":$trees}""",
            """{"id":"$TREES_HI","type":"model","source":"$TREES","minzoom":$DETAIL_ZOOM,"layout":{$hidden,"model-id":${tree("hi")}},"paint":$trees}""",
            """{"id":"$LAMP_MODELS","type":"model","source":"$LAMPS","minzoom":$MIN_ZOOM,"layout":{$hidden,"model-id":"gensen-city-lamp"},"paint":{"model-type":"common-3d","model-scale":[1,1,1],$rotation,"model-emissive-strength":1,"model-cast-shadows":false}}""",
        )
    }
    /**
     * The coloured parcels whose buildings a drawn chunk bakes in (an offered house, the claimable pick): boxes a little
     * wider and taller than the stylized building (footprint grown by [STATE_INFLATE_M], top [STATE_TOP_MARGIN_M] over
     * its highest point, raised like the grey layer when selected), so the claim colour covers it whole, lit windows
     * included, instead of fighting its walls.
     */
    fun stateLayer(states: Map<String, ParcelVisualState>, claimable: String, minZoom: Double): String =
        """{"id":"$STATE","type":"fill-extrusion","source":"$STATE","minzoom":$minZoom,"layout":{"visibility":"none"},""" +
            """"paint":{"fill-extrusion-color":${ParcelPayload.extrusionColor(states, claimable)},"fill-extrusion-height":${stateHeight(states, claimable)},""" +
            """"fill-extrusion-base":0,"fill-extrusion-opacity":1,"fill-extrusion-emissive-strength":$PARCEL_EMISSIVE}}"""
    fun stateHeight(states: Map<String, ParcelVisualState>, claimable: String): String {
        val raised = ParcelPayload.raised(states, claimable).filter { ParcelPayload.validId(it) }
        val raise = if (raised.isEmpty()) "0" else JsonArray().apply {
            add("match"); add(JsonArray().apply { add("get"); add("block_id") })
            add(JsonArray().apply { raised.forEach { add(it) } }); add(ParcelPayload.SELECTED_RAISE_M); add(0)
        }.toString()
        return """["+",["get","top"],$STATE_TOP_MARGIN_M,$raise]"""
    }
    /** The parcels that get a coloured box: coloured now (claimable pick or a state) and baked into a drawn chunk. */
    fun stateParcels(states: Map<String, ParcelVisualState>, claimable: String, covered: Set<String>): Set<String> =
        (states.filter { (_, s) -> s.own || s.claimed || s.candidate || s.selected }.keys + listOfNotNull(claimable.takeIf { ParcelPayload.validId(it) }))
            .filterTo(mutableSetOf()) { it in covered }
    /** Their boxes: each footprint (outer ring, lon/lat pairs) grown by [STATE_INFLATE_M], with the building's top. */
    fun stateGeoJson(footprints: Map<String, List<DoubleArray>>, tops: Map<String, Double>): String = JsonObject().apply {
        addProperty("type", "FeatureCollection")
        add("features", JsonArray().apply {
            for ((parcel, rings) in footprints) {
                val top = tops[parcel] ?: continue
                for (ring in rings) {
                    val grown = inflate(ring, STATE_INFLATE_M) ?: continue
                    add(JsonObject().apply {
                        addProperty("type", "Feature")
                        add("properties", JsonObject().apply { addProperty("block_id", parcel); addProperty("top", top) })
                        add("geometry", JsonObject().apply {
                            addProperty("type", "Polygon")
                            add("coordinates", JsonArray().apply { add(JsonArray().apply {
                                for (i in 0 until grown.size / 2) add(JsonArray().apply { add(grown[2 * i]); add(grown[2 * i + 1]) })
                                add(JsonArray().apply { add(grown[0]); add(grown[1]) })
                            }) })
                        })
                    })
                }
            }
        })
    }.toString()
    /**
     * A ring (lon, lat interleaved, open or closed) moved [metres] outward along each corner's bisector (mitre clamped
     * at 2.5 times, as the generator's inset). Null for fewer than three corners.
     */
    fun inflate(ring: DoubleArray, metres: Double): DoubleArray? {
        var n = ring.size / 2
        if (n >= 2 && ring[0] == ring[2 * n - 2] && ring[1] == ring[2 * n - 1]) n--
        if (n < 3) return null
        val lat0 = (0 until n).sumOf { ring[2 * it + 1] } / n
        val mx = 111_320.0 * Math.cos(lat0 * K); val my = 111_320.0
        val xs = DoubleArray(n) { ring[2 * it] * mx }; val ys = DoubleArray(n) { ring[2 * it + 1] * my }
        val area = (0 until n).sumOf { i -> val j = (i + 1) % n; xs[i] * ys[j] - xs[j] * ys[i] }
        val out = if (area > 0) 1.0 else -1.0 // Counter-clockwise: the outward normal of an edge is (dy, -dx).
        val result = DoubleArray(2 * n)
        for (i in 0 until n) {
            val p = (i - 1 + n) % n; val q = (i + 1) % n
            val e1x = xs[i] - xs[p]; val e1y = ys[i] - ys[p]; val e2x = xs[q] - xs[i]; val e2y = ys[q] - ys[i]
            val l1 = Math.hypot(e1x, e1y).takeIf { it > 1e-9 } ?: 1.0; val l2 = Math.hypot(e2x, e2y).takeIf { it > 1e-9 } ?: 1.0
            val n1x = out * e1y / l1; val n1y = -out * e1x / l1; val n2x = out * e2y / l2; val n2y = -out * e2x / l2
            val bx = n1x + n2x; val by = n1y + n2y; val bl = Math.hypot(bx, by).takeIf { it > 1e-9 } ?: 1.0
            val cos = (bx * n1x + by * n1y) / bl
            val k = minOf(metres / maxOf(cos, 0.35), metres * 2.5)
            result[2 * i] = (xs[i] + bx / bl * k) / mx; result[2 * i + 1] = (ys[i] + by / bl * k) / my
        }
        return result
    }
}
