package com.sensen.map

import com.google.gson.JsonParser
import java.util.Base64
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFails
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class CityPayloadTest {
    private fun near(expected: Double, actual: Double, tolerance: Double = 1e-6) = assertTrue(Math.abs(expected - actual) <= tolerance, "$actual is not $expected")
    /** tools/city3d/city.mjs pack() + gzip -9 of a small chunk (tile "glTF-tile", gear "glTF-gear!"), hash cfe408cfa41e6d42. */
    private val generated = "H4sIAAAAAAACE1WNQQrCMBREexVn/Rvyf2JjslU8gTspUjSKmGKpFRTxtF5EoiK6G968YaZmxo+iKG7YHvu2GRCYcIhXBJhVKSB0Tb+O6YSwRFdqNqJlkvE7mzFqQrys03kTN1+Jtfa5GI7dCeH2swwsyv7Og1fuThj6GPPJsmQRZbXjij0Zp5z3IpUlrcbE5HVdE1LTdn+yWPdxJ5XlrAz7FBE8YRebHoH1fZcW8zLjV8h49ARYv//u/gAAAA=="
    private val manifest = """{"format":1,"dataset":"sf-dynamic-farm-20261125-r8","origin":[-122.435177,37.7719954],"chunk_m":150,"chunks":{"0_0":"0123456789abcdef","1_0":"fedcba9876543210","-1_-1":"00000000000000aa","30_30":"00000000000000bb"}}"""

    @Test fun theGeneratorsChunkFileReadsBack() {
        val raw = CityChunkCache.gunzip(Base64.getDecoder().decode(generated))
        assertTrue(CityChunkCache.sha256(raw).startsWith("cfe408cfa41e6d42"))
        val (chunk, tile, gear) = CityPayload.unpack(raw)
        assertEquals("3_-2", chunk.key)
        assertEquals(listOf("p-0132028", "p-0132035"), chunk.parcels)
        assertEquals(listOf("p-0131009"), chunk.excluded)
        assertEquals(12.4, chunk.tops["p-0132028"])
        assertEquals(1, chunk.trees.size); assertEquals(90.0, chunk.trees[0][4])
        assertEquals(-122.407247, chunk.lamps[0][0])
        assertTrue("glTF-tile".toByteArray().contentEquals(tile))
        assertTrue("glTF-gear!".toByteArray().contentEquals(gear))
        assertFails { CityPayload.unpack(raw.copyOf(raw.size - 1)) }
        assertFails { CityPayload.unpack("NOPE1234".toByteArray()) }
    }

    @Test fun manifestKeysAndHashesAreChecked() {
        val m = CityPayload.manifest(manifest)
        assertEquals(4, m.chunks.size)
        assertEquals(150.0, m.chunkM)
        assertEquals("https://cdn.example/city/c/1_0.fedcba9876543210.bin", CityPayload.chunkUrl("https://cdn.example/city/", "1_0", m.chunks.getValue("1_0")))
        assertFails { CityPayload.manifest(manifest.replace("\"format\":1", "\"format\":2")) }
        assertFails { CityPayload.manifest(manifest.replace("0123456789abcdef", "../../etc")) }
        assertFails { CityPayload.manifest(manifest.replace("\"0_0\"", "\"0_0/..\"")) }
    }

    @Test fun theGridMatchesTheGenerator() {
        val m = CityPayload.manifest(manifest)
        // tools/city3d/city.mjs: chunk (i, j) covers [150 i, 150 (i + 1)) east and north of the origin.
        val (lon, lat) = CityPayload.anchor(m, "0_0")
        val (x, y) = CityPayload.toMetres(m, lon, lat)
        near(75.0, x); near(75.0, y)
        val (back, _) = CityPayload.toLonLat(m, 0.0, 0.0)
        near(-122.435177, back, 1e-9)
    }

    /** Screen corners (east, north metres from the grid origin) as lon/lat, as CityBuildings reads them off the map. */
    private fun ground(m: CityManifest, vararg corners: Pair<Double, Double>) = corners.map { CityPayload.toLonLat(m, it.first, it.second) }

    @Test fun theWindowTakesTheViewPlusOneRingNearestFirst() {
        val m = CityPayload.manifest(manifest)
        val view = ground(m, 10.0 to 20.0, 20.0 to 20.0, 20.0 to 10.0, 10.0 to 10.0)
        val center = CityPayload.toLonLat(m, 15.0, 15.0)
        val keys = CityPayload.window(m, view, center, 17.5)
        assertEquals(listOf("0_0", "-1_-1", "1_0"), keys, "chunk 0_0 and the ring around it that the manifest has, nearest first")
        assertEquals(listOf("0_0"), CityPayload.window(m, view, center, 17.5, max = 1))
        assertTrue(CityPayload.window(m, view.drop(1) + (Double.NaN to 0.0), center, 17.5).isEmpty())
        assertTrue(CityPayload.window(m, view, center, Double.NaN).isEmpty())
    }

    /** V-2621: pushed up to 70° the screen reaches the horizon; chunks load as far as the reach and inside the trapezoid only. */
    @Test fun aTiltedViewLoadsItsTrapezoidAsFarAsTheReach() {
        val column = (-1..40).associate { "0_$it" to "%016x".format(it + 100) } + ("-3_0" to "00000000000000cc")
        val m = CityManifest(CityPayload.manifest(manifest).origin, 150.0, column)
        // Narrow at the bottom (60 m wide, 200 m behind the centre), 1.5 km wide 5 km ahead, as a 70° view at 17.5.
        val view = ground(m, -675.0 to 5000.0, 825.0 to 5000.0, 105.0 to -200.0, 45.0 to -200.0)
        val center = CityPayload.toLonLat(m, 75.0, 10.0)
        near(750.0, CityPayload.reach(17.5)); near(375.0, CityPayload.reach(18.5))
        assertEquals((-1..6).map { "0_$it" }.toSet(), CityPayload.window(m, view, center, 17.5).toSet(),
            "chunks 0_0 to 0_5 start within 750 m, plus the ring; -3_0 is in the view's bounding box but off the trapezoid")
        assertEquals((-1..3).map { "0_$it" }.toSet(), CityPayload.window(m, view, center, 18.5).toSet(), "a level in, half the reach")
        assertEquals("0_0", CityPayload.window(m, view, center, 17.5).first())
        val world = ground(m, -1e6 to 1e6, 1e6 to 1e6, 1e6 to -1e6, -1e6 to -1e6)
        assertEquals((-1..6).map { "0_$it" }.toSet() + "-3_0", CityPayload.window(m, world, center, 17.5).toSet(), "a view of the whole world: only the reach")
    }

    /**
     * C-724 (C-716#203): zoomed out under 17.5 a first tilt loads what the same view loads at 17.5 (the zoom the costs
     * were reckoned at), not the 80 chunks of a reach doubled each level.
     */
    @Test fun underTheReachZoomTheWindowIsTheSameViewsAtThatZoom() {
        val grid = (-40..40).flatMap { i -> (-40..40).map { j -> CityPayload.keyOf(i, j) } }.associateWith { "0123456789abcdef" }
        val m = CityManifest(CityPayload.manifest(manifest).origin, 150.0, grid)
        // A 70° view at 17.5 (as aTiltedViewLoadsItsTrapezoidAsFarAsTheReach) and the same view at [zoom]: its ground 2^(17.5 - zoom) as large.
        val centre = 75.0 to 10.0
        val corners = listOf(-675.0 to 5000.0, 825.0 to 5000.0, 105.0 to -200.0, 45.0 to -200.0)
        fun view(zoom: Double): List<Pair<Double, Double>> {
            val k = Math.pow(2.0, 17.5 - zoom)
            return ground(m, *corners.map { (x, y) -> centre.first + (x - centre.first) * k to centre.second + (y - centre.second) * k }.toTypedArray())
        }
        val center = CityPayload.toLonLat(m, centre.first, centre.second)
        val at17_5 = CityPayload.window(m, view(17.5), center, 17.5)
        assertEquals(46, at17_5.size, "the narrow trapezoid to 750 m, plus the ring")
        for (zoom in listOf(16.0, 16.1, 16.5, 17.0, 17.49)) {
            assertEquals(at17_5, CityPayload.window(m, view(zoom), center, zoom), "z$zoom")
        }
        val at18_5 = CityPayload.window(m, view(18.5), center, 18.5)
        assertTrue(at18_5.size < at17_5.size && at17_5.containsAll(at18_5), "zoomed in: half the reach, as before")
    }

    @Test fun aChunkBakingInAClaimedParcelStepsAside() {
        val chunk = CityChunk("0_0", listOf("p-1", "p-2"), listOf("p-9"), emptyMap(), emptyList(), emptyList(), 0, 0)
        assertTrue(CityPayload.usable(chunk, setOf("p-9")), "claimed when it was built: left out already")
        assertFalse(CityPayload.usable(chunk, setOf("p-2")), "claimed since: the grey building stands in")
        assertEquals(setOf("p-1", "p-2"), CityPayload.covered(listOf(chunk)))
    }

    @Test fun theGreyLayerLeavesOutWhatTheCityDraws() {
        val filter = CityPayload.withoutParcels(listOf("p-0132028", "p-0132035", "p-0132028", "bad id"))
        assertEquals("""["match",["get","block_id"],["p-0132028","p-0132035"],false,true]""", filter)
        assertEquals(ParcelPayload.withoutMiniatures(emptyList()), CityPayload.withoutParcels(emptyList()))
    }

    @Test fun colouredParcelsTheCityBakesInGetAShellOverTheirBuilding() {
        val states = mapOf("p-1" to ParcelVisualState(candidate = true), "p-2" to ParcelVisualState(), "p-3" to ParcelVisualState(own = true))
        assertEquals(setOf("p-1", "p-4"), CityPayload.stateParcels(states, "p-4", setOf("p-1", "p-2", "p-4")))
        near(12.9, CityPayload.shellHeight(12.4, false)); near(20.9, CityPayload.shellHeight(12.4, true))
        val layer = JsonParser.parseString(CityPayload.stateLayer(17.0)).asJsonObject
        assertEquals("model", layer.get("type").asString)
        assertEquals("none", layer.getAsJsonObject("layout").get("visibility").asString)
        val paint = layer.getAsJsonObject("paint")
        assertEquals(1.0, paint.get("model-emissive-strength").asDouble, "unlit, as the city's own models")
        assertFalse(paint.get("model-receive-shadows").asBoolean, "V-2621 round: shadows darkened the claim colours")
        val geo = JsonParser.parseString(CityPayload.stateGeoJson(mapOf("p-1" to ("gensen-city-shell-p-1-0123" to (-122.4 to 37.8))))).asJsonObject
        val feature = geo.getAsJsonArray("features")[0].asJsonObject
        assertEquals("gensen-city-shell-p-1-0123", feature.getAsJsonObject("properties").get("model").asString)
        assertEquals(-122.4, feature.getAsJsonObject("geometry").getAsJsonArray("coordinates")[0].asDouble)
        // C-724 (V-2646): a plate sits beside the parcel's shell under its own key, still the parcel's building.
        val plate = CityPayload.plateKey("p-1")
        assertFalse(ParcelPayload.validId(plate), "never a parcel's own key")
        assertEquals("p-1", CityPayload.parcelOf(plate)); assertEquals("p-1", CityPayload.parcelOf("p-1"))
        val both = JsonParser.parseString(CityPayload.stateGeoJson(linkedMapOf("p-1" to ("shell" to (-122.4 to 37.8)), plate to ("plate" to (-122.4 to 37.8))))).asJsonObject
        assertEquals(listOf("p-1" to "shell", "p-1" to "plate"), both.getAsJsonArray("features").map {
            it.asJsonObject.getAsJsonObject("properties").let { p -> p.get("block_id").asString to p.get("model").asString }
        })
    }

    @Test fun inflateMovesEveryEdgeOutward() {
        // A 10 m square (counter-clockwise, then clockwise): every corner moves 0.4 m out along both axes.
        val mx = 111_320.0 * Math.cos(Math.toRadians(37.8)); val my = 111_320.0
        val ccw = doubleArrayOf(0.0, 37.8, 10 / mx, 37.8, 10 / mx, 37.8 + 10 / my, 0.0, 37.8 + 10 / my, 0.0, 37.8)
        for (ring in listOf(ccw, ccw.toList().chunked(2).reversed().flatten().toDoubleArray())) {
            val out = CityPayload.inflate(ring, 0.4)!!
            assertEquals(8, out.size, "closed rings come back open")
            val xs = (0 until 4).map { out[2 * it] * mx }; val ys = (0 until 4).map { (out[2 * it + 1] - 37.8) * my }
            near(-0.4, xs.minOrNull()!!); near(10.4, xs.maxOrNull()!!)
            near(-0.4, ys.minOrNull()!!); near(10.4, ys.maxOrNull()!!)
        }
        assertNull(CityPayload.inflate(doubleArrayOf(0.0, 0.0, 1.0, 1.0), 0.4))
    }

    @Test fun layersAreHiddenUntilTiltedAndGlowComesFirst() {
        val layers = CityPayload.layers().map { JsonParser.parseString(it).asJsonObject }
        assertEquals(CityPayload.LAYERS.dropLast(1), layers.map { it.get("id").asString })
        assertTrue(layers.all { it.getAsJsonObject("layout").get("visibility").asString == "none" })
        assertEquals("circle", layers.first().get("type").asString, "the flat glow before every model")
        assertEquals(18.0, layers.first { it.get("id").asString == CityPayload.GEAR }.get("minzoom").asDouble)
        // A literal [0, 0, x] holding an expression is not an expression: Mapbox refuses the layer (the miniatures' pattern instead).
        for (layer in layers.filter { it.get("type").asString == "model" }) {
            val rotation = layer.getAsJsonObject("paint").get("model-rotation").asJsonArray
            assertTrue(rotation[0].isJsonPrimitive && (rotation[0].asJsonPrimitive.isString || rotation.all { it.isJsonPrimitive }), "${layer.get("id")}: $rotation")
        }
        val source = JsonParser.parseString(CityPayload.source()).asJsonObject
        assertEquals(16, source.get("maxzoom").asInt, "scheme B: point sources at maxzoom 16")
        val lights = JsonParser.parseString(CityPayload.LIGHTS).asJsonArray
        assertEquals("#9690C0", lights[0].asJsonObject.getAsJsonObject("properties").get("color").asString)
        assertEquals(0.45, lights[1].asJsonObject.getAsJsonObject("properties").get("shadow-intensity").asDouble)
        assertEquals(7, CityPayload.SHARED_MODELS.size)
        assertEquals("gensen_city_tree_hi_0.glb", CityPayload.SHARED_MODELS["gensen-city-tree-hi-0"])
    }

    /** V-2613: a map tilted a degree or two (the buildings at a tenth) is a tenth of the way to dusk, not dusk. */
    @Test fun theDuskComesInWithTheBuildings() {
        assertEquals(ParcelPayload.LIGHTS, CityPayload.lights(0.0))
        assertEquals(CityPayload.LIGHTS, CityPayload.lights(1.0))
        assertEquals(CityPayload.LIGHTS, CityPayload.lights(1.4))
        fun props(t: Double) = JsonParser.parseString(CityPayload.lights(t)).asJsonArray.map { it.asJsonObject.getAsJsonObject("properties") }
        val (ambient, sun) = props(0.1)
        assertEquals("#F5F4F9", ambient.get("color").asString) // White a tenth of the way to #9690C0.
        near(0.5, ambient.get("intensity").asDouble)
        near(ParcelPayload.SUN_INTENSITY - (ParcelPayload.SUN_INTENSITY - 0.5) * 0.1, sun.get("intensity").asDouble, 1e-4)
        near(0.045, sun.get("shadow-intensity").asDouble)
        assertEquals(listOf(215.0, 42.0), sun.getAsJsonArray("direction").map { it.asDouble })
        val half = props(0.5)
        assertEquals("#CBC8E0", half[0].get("color").asString)
        assertEquals("#FFE6CC", half[1].get("color").asString)
        assertEquals(CityPayload.lights(0.3), CityPayload.lights(0.30000000000000004), "the fade-in's tenths")
    }
}
