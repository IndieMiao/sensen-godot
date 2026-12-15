package com.sensen.map

import com.google.gson.JsonParser
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.cos
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** C-360: a tap on a miniature building picks its own parcel, not the ground behind it. */
class ParcelMiniaturePickTest {
    // Near Nb097's parcel (401 Columbus Ave); offsets in metres east / north of it.
    private val lng0 = -122.4075
    private val lat0 = 37.8
    private val perDegree = 6378137.0 * Math.PI / 180.0
    private fun lng(east: Double) = lng0 + east / (perDegree * cos(Math.toRadians(lat0)))
    private fun lat(north: Double) = lat0 + north / perDegree
    /** A part at (east, north) metres; C-355's cottage at building_scale 5 on a 0.5 m cell is 2.5 m a unit. */
    private fun part(model: String, east: Double, north: Double, yaw: Double = 0.0, s: Double = 2.5, lift: Double = 0.5) =
        MiniaturePart(model, lng(east), lat(north), yaw, listOf(s, s, s), lift)
    private fun pick(list: List<ParcelMiniature>, ground: Pair<Double, Double>, camera: Triple<Double, Double, Double>, own: Set<String> = emptySet()) =
        ParcelMiniaturePick.pick(list, lng(ground.first), lat(ground.second), lng(camera.first), lat(camera.second), camera.third, own)
    /** A base on a [long] × [short] metre rectangle, its long side on model x (parcel_miniatures.gd parts()). */
    private fun base(east: Double, north: Double, long: Double, short: Double, yaw: Double = 0.0) =
        MiniaturePart("base_2", lng(east), lat(north), yaw, listOf(long / 16.0, short / 16.0, short / 16.0), 0.0)

    @Test fun aTallCottageCoversTheGroundBehindItAndPicksItsOwnParcel() {
        // V-1259: the camera looks north, tilted; the finger is on the cottage's roof, the ground under it 5 m behind the
        // cottage's north wall (3.5 m from its middle), in the small parcel behind.
        val list = listOf(
            ParcelMiniature("p-0131026", listOf(part("base_2", 0.0, 0.0, s = 1.0, lift = 0.0), part("cottage", 0.0, 0.0))),
            ParcelMiniature("p-behind", listOf(part("cottage", 0.0, 14.0, s = 0.5))),
        )
        val hit = assertNotNull(pick(list, 0.0 to 5.0, Triple(0.0, -300.0, 300.0)))
        assertEquals("p-0131026", hit.id)
        assertEquals("cottage", hit.part.model)
        // Straight from above the same ground point meets nothing: the ground rule stays.
        assertNull(pick(list, 0.0 to 5.0, Triple(0.0, 5.0, 400.0)))
        // Past the roof (higher on screen) the line clears it: the ground behind is tapped as before.
        assertNull(pick(list, 0.0 to 13.0, Triple(0.0, -300.0, 300.0)))
    }

    @Test fun theBuildingNearestTheCameraWins() {
        val list = listOf(
            ParcelMiniature("p-back", listOf(part("cottage", 0.0, 0.0))),
            ParcelMiniature("p-front", listOf(part("barn", 0.0, -10.0, s = 1.0, lift = 0.0))),
        )
        // The ground point is inside the back cottage; low over the ground, the line also passes through the front barn.
        assertEquals("p-front", pick(list, 0.0 to 1.0, Triple(0.0, -300.0, 100.0))?.id)
        // Higher, it passes over the barn (3 m) and meets only the cottage.
        assertEquals("p-back", pick(list, 0.0 to 1.0, Triple(0.0, -300.0, 400.0))?.id)
    }

    @Test fun boxesTurnWithTheModel() {
        // A barn 10.9 m long on model x, 5.9 m deep, seen straight from above.
        val east = listOf(ParcelMiniature("p-barn", listOf(part("barn", 0.0, 0.0, yaw = 0.0, s = 1.0))))
        val turned = listOf(ParcelMiniature("p-barn", listOf(part("barn", 0.0, 0.0, yaw = 90.0, s = 1.0))))
        assertNotNull(pick(east, 5.0 to 0.0, Triple(5.0, 0.0, 300.0)))
        assertNull(pick(east, 0.0 to 5.0, Triple(0.0, 5.0, 300.0)))
        assertNull(pick(turned, 5.0 to 0.0, Triple(5.0, 0.0, 300.0)))
        assertNotNull(pick(turned, 0.0 to 5.0, Triple(0.0, 5.0, 300.0)))
        // Mapbox's model-rotation turns clockwise seen from above: at 30° the long side points east-southeast.
        val thirty = listOf(ParcelMiniature("p-barn", listOf(part("barn", 0.0, 0.0, yaw = 30.0, s = 1.0))))
        val ese = 5.0 * cos(Math.toRadians(30.0)) to -5.0 * Math.sin(Math.toRadians(30.0))
        val ene = ese.first to -ese.second
        assertNotNull(pick(thirty, ese, Triple(ese.first, ese.second, 300.0)))
        assertNull(pick(thirty, ene, Triple(ene.first, ene.second, 300.0)))
        // The footprint ring turns the same way: closed, its long side north-south when turned a quarter.
        val ring = ParcelMiniaturePick.footprint(turned[0].parts[0])
        assertEquals(5, ring.size); assertEquals(ring.first(), ring.last())
        val norths = ring.map { (it.second - lat0) * perDegree }
        val easts = ring.map { (it.first - lng0) * perDegree * cos(Math.toRadians(lat0)) }
        assertTrue(abs(norths.max() - 5.47) < 0.01 && abs(norths.min() + 5.47) < 0.01, "$norths")
        assertTrue(abs(easts.max() - 2.96) < 0.01 && abs(easts.min() + 2.96) < 0.01, "$easts")
    }

    @Test fun basesAndOddInputsPickNothing() {
        val base = listOf(ParcelMiniature("p-base", listOf(part("base_3", 0.0, 0.0, s = 2.0, lift = 0.0))))
        assertNull(pick(base, 0.0 to 0.0, Triple(0.0, -300.0, 300.0)))
        val cottage = listOf(ParcelMiniature("p-c", listOf(part("cottage", 0.0, 0.0))))
        assertNull(ParcelMiniaturePick.pick(cottage, Double.NaN, lat0, lng0, lat0, 300.0))
        assertNull(ParcelMiniaturePick.pick(cottage, lng0, lat0, lng0, lat0, 0.0))
        assertNull(pick(emptyList(), 0.0 to 0.0, Triple(0.0, -300.0, 300.0)))
    }

    @Test fun ownBaseSelectsOwnParcelOthersDoNot() {
        // Q-587 (所有者 2026-12-02): a tap on one's own base, open ground with no building on it, selects one's own parcel.
        val list = listOf(
            ParcelMiniature("p-home", listOf(base(0.0, 0.0, 30.0, 20.0), part("cottage", -10.0, 0.0))),
            ParcelMiniature("p-other", listOf(base(0.0, 40.0, 30.0, 20.0), part("cottage", -10.0, 40.0))),
        )
        val tilted = Triple(0.0, -300.0, 300.0)
        val hit = assertNotNull(pick(list, 8.0 to 3.0, tilted, own = setOf("p-home")))
        assertEquals("p-home", hit.id); assertEquals("base_2", hit.part.model)
        // Someone else's base is still the ground rule (q336), and so is one's own when it is not marked own.
        assertNull(pick(list, 8.0 to 43.0, tilted, own = setOf("p-home")))
        assertNull(pick(list, 8.0 to 3.0, tilted))
        // Past the base's far edge (10 m north of its middle) the ground point is off it: nothing.
        assertNull(pick(list, 8.0 to 11.0, tilted, own = setOf("p-home")))
        // A base turned a quarter: 30 m north-south, 20 m east-west.
        val turned = listOf(ParcelMiniature("p-home", listOf(base(0.0, 0.0, 30.0, 20.0, yaw = 90.0))))
        assertNotNull(pick(turned, 0.0 to 13.0, tilted, own = setOf("p-home")))
        assertNull(pick(turned, 13.0 to 0.0, tilted, own = setOf("p-home")))
        // Someone else's building standing in front of one's own base still wins: it is what the finger is on.
        val blocked = listOf(
            ParcelMiniature("p-home", listOf(base(0.0, 0.0, 30.0, 20.0))),
            ParcelMiniature("p-front", listOf(part("barn", 0.0, -16.0, s = 2.0, lift = 0.0))),
        )
        assertEquals("p-front", pick(blocked, 0.0 to -6.0, Triple(0.0, -300.0, 60.0), own = setOf("p-home"))?.id)
        assertEquals("p-home", pick(blocked, 0.0 to -6.0, Triple(0.0, -300.0, 600.0), own = setOf("p-home"))?.id)
        // The base's footprint ring is its rectangle.
        val ring = ParcelMiniaturePick.footprint(list[0].parts[0])
        val easts = ring.map { (it.first - lng0) * perDegree * cos(Math.toRadians(lat0)) }
        val norths = ring.map { (it.second - lat0) * perDegree }
        assertTrue(abs(easts.max() - 15.0) < 0.01 && abs(norths.max() - 10.0) < 0.01, "$easts $norths")
    }

    @Test fun aCoopOffItsLotStillPicksItsParcel() {
        // C-860 (C-850#197): QaSquare's p-0146017 (627 Vallejo St). Its farm core is the whole OSM building (46 × 46 cells of
        // 0.5 m); the DataSF lot the parcel fill draws is a 5.6 m strip on its west side (r8 tiles z18/41937/101302, ring
        // below). The parts are parcel_miniatures.gd parts() on the r8 farm file for a square yard (cottage and coop south,
        // barn and sheep pen north): the coop fills the core's south-east, entirely off the lot.
        val lot = listOf(
            -122.40817129611969 to 37.79838930982542, -122.40820448845625 to 37.798555683096254,
            -122.40814112126827 to 37.798563630854595, -122.40810792893171 to 37.79839725760165,
        )
        fun built(model: String, lng: Double, lat: Double, s: Double) = MiniaturePart(model, lng, lat, 350.514, listOf(s, s, s), 0.0)
        val coop = built("coop", -122.408024186503, 37.7984226009112, 1.61164274322169)
        val square = listOf(ParcelMiniature("p-0146017", listOf(
            MiniaturePart("base_3", -122.408088326822, 37.798468594443, 260.514, listOf(1.4375, 1.34375, 1.34375), 0.0),
            built("cottage", -122.408142441627, 37.7983958553968, 3.06212121212121), coop,
            built("barn", -122.408145229697, 37.7985340268859, 1.19515079834417),
            built("sheep_pen", -122.408020355087, 37.798528065555, 1.19515079834418),
        )))
        // Tilted, looking north, the finger on the coop's roof: the ground under it is 6 m north of the coop's middle.
        val metresEast = perDegree * cos(Math.toRadians(coop.lat))
        val ground = coop.lng to coop.lat + 6.0 / perDegree
        val hit = assertNotNull(ParcelMiniaturePick.pick(square, ground.first, ground.second, coop.lng, coop.lat - 300.0 / perDegree, 300.0))
        assertEquals("p-0146017", hit.id); assertEquals("coop", hit.part.model)
        // The original problem: the coop's whole footprint lies east of the lot (more than a metre from its east edge), so
        // the C-360 query of the parcel fill under the building found nothing and the tap fell back to the ground point.
        val footprint = ParcelMiniaturePick.footprint(hit.part)
        val gap = (footprint.minOf { it.first } - lot.maxOf { it.first }) * metresEast
        assertTrue(gap > 1.0, "coop footprint ${"%.2f".format(gap)} m east of the lot")
        // Now its properties come from the parcel source by its id, wherever its lot lies (ParcelMapController.queryMiniature).
        val tile = listOf(
            JsonParser.parseString("""{"block_id":"p-0146016","address":"625 VALLEJO ST"}""").asJsonObject,
            JsonParser.parseString("""{"block_id":"p-0146017","parcel_id":"0146017","address":"627 VALLEJO ST"}""").asJsonObject,
        )
        assertEquals("627 VALLEJO ST", ParcelPayload.parcelProperties(hit.id, tile)?.get("address")?.asString)
    }

    @Test fun lowerFloorsAndLiftCount() {
        // A cottage standing on a 3 m deck: a line passing under its floor misses it.
        val raised = listOf(ParcelMiniature("p-r", listOf(part("cottage", 0.0, 0.0, s = 1.0, lift = 3.0))))
        assertNull(pick(raised, 0.0 to 2.0, Triple(0.0, -300.0, 100.0))) // at the cottage the line is under 1 m up
        assertNotNull(pick(raised, 0.0 to 12.0, Triple(0.0, -300.0, 100.0))) // here it crosses it 3.4–4.3 m up
    }

    /** The bounds are the packaged GLBs' own (setup_android_build.sh copies them into map_models/). */
    @Test fun boundsMatchThePackagedModels() {
        for ((name, bounds) in ParcelMiniaturePick.BOUNDS + ParcelMiniaturePick.BASES) {
            val file = listOf(File("map_models/${ParcelPayload.miniatureAsset(name)}"), File("../../assets/dynamic_farm/map_miniatures/$name.glb"))
                .firstOrNull { it.isFile }
            val glb = ByteBuffer.wrap(assertNotNull(file, "no packaged $name.glb").readBytes()).order(ByteOrder.LITTLE_ENDIAN)
            assertEquals(0x46546C67, glb.getInt(0)) // "glTF"
            val length = glb.getInt(12)
            assertEquals(0x4E4F534A, glb.getInt(16)) // JSON chunk
            val json = JsonParser.parseString(String(glb.array(), 20, length, Charsets.UTF_8)).asJsonObject
            for (node in json.getAsJsonArray("nodes")) for (key in listOf("matrix", "translation", "rotation", "scale"))
                assertTrue(!node.asJsonObject.has(key), "$name: node $key would move the bounds")
            val lo = DoubleArray(3) { Double.MAX_VALUE }; val hi = DoubleArray(3) { -Double.MAX_VALUE }
            val accessors = json.getAsJsonArray("accessors")
            for (mesh in json.getAsJsonArray("meshes")) for (p in mesh.asJsonObject.getAsJsonArray("primitives")) {
                val a = accessors[p.asJsonObject.getAsJsonObject("attributes").get("POSITION").asInt].asJsonObject
                for (i in 0..2) {
                    lo[i] = minOf(lo[i], a.getAsJsonArray("min")[i].asDouble); hi[i] = maxOf(hi[i], a.getAsJsonArray("max")[i].asDouble)
                }
            }
            val expected = doubleArrayOf(maxOf(-lo[0], hi[0]), maxOf(-lo[2], hi[2]), hi[1])
            assertTrue(abs(lo[1]) < 0.01, "$name stands on y=0")
            for (i in 0..2) assertTrue(abs(expected[i] - bounds[i]) < 0.01, "$name bound $i: ${expected[i]} vs ${bounds[i]}")
        }
    }
}
