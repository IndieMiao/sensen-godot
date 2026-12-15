package com.sensen.map

import com.google.gson.JsonParser
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertFails
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ParcelPayloadTest {
    private val config = """{"parcel_url":"https://demo.example/r2/index.geojson","buildings_url":"https://demo.example/r2/buildings.geojson","min_zoom":17,"address_min_zoom":18,"promote_id":"block_id"}"""
    @Test fun usesNativeUrlSourcesAndCanonicalPrefixedIdContract() {
        val c = ParcelPayload.config(config)
        assertEquals("https://demo.example/r2/index.geojson", c.parcelUrl)
        assertEquals(17.0, c.minZoom); assertEquals(18.0, c.addressMinZoom)
        assertFails { ParcelPayload.config(config.replace("block_id", "parcel_id")) }
    }
    @Test fun refetchBuildingsIsAnOptionalBoolean() {
        assertFalse(ParcelPayload.config(config).refetchBuildings)
        assertTrue(ParcelPayload.config(config.replace("}", ",\"refetch_buildings\":true}")).refetchBuildings)
        assertFails { ParcelPayload.config(config.replace("}", ",\"refetch_buildings\":\"true\"}")) }
    }
    @Test fun theCityIsAnOptionalHttpsDirectoryOverDataSfBuildings() {
        val plain = ParcelPayload.config(config)
        assertEquals("", plain.cityUrl); assertEquals(CityPayload.DEFAULT_CACHE_MB, plain.cityCacheMb); assertFalse(plain.cityLocal)
        val city = ParcelPayload.config(config.replace("}", ",\"city_url\":\"https://cdn.example/city3d/sf-r8/\",\"city_cache_mb\":120,\"city_local\":true}"))
        assertEquals("https://cdn.example/city3d/sf-r8/", city.cityUrl); assertEquals(120, city.cityCacheMb); assertTrue(city.cityLocal)
        for (bad in listOf("\"city_url\":\"http://cdn.example/c/\"", "\"city_url\":\"https://cdn.example/c\"", "\"city_url\":\"https://cdn.example/c/?v=1\"",
            "\"city_url\":\"file:///sdcard/c/\"", "\"city_cache_mb\":8", "\"city_cache_mb\":\"200\"", "\"city_local\":\"true\"")) {
            assertFails(bad) { ParcelPayload.config(config.replace("}", ",$bad}")) }
        }
        val mapbox = config.replace("\"buildings_url\":\"https://demo.example/r2/buildings.geojson\",", "\"building_source\":\"mapbox\",")
        assertFails("the city replaces the DataSF buildings' 3D layer") { ParcelPayload.config(mapbox.replace("}", ",\"city_url\":\"https://cdn.example/c/\"}")) }
    }
    @Test fun rejectsLocalFileCleartextCredentialAndInvalidZoomSources() {
        for (url in listOf("file:///tmp/index.geojson", "http://demo.example/index.geojson", "https://name:secret@demo.example/index.geojson")) {
            assertFails { ParcelPayload.config(config.replace("https://demo.example/r2/index.geojson", url)) }
        }
        assertFails { ParcelPayload.config(config.replace("\"address_min_zoom\":18", "\"address_min_zoom\":16")) }
    }
    @Test fun statesUseBlockIdAndRequireExplicitBooleans() {
        val row = """{"block_id":"p-3139010","selected":false,"claimed":true,"own":false}"""
        assertTrue(ParcelPayload.states("[$row]").getValue("p-3139010").claimed)
        assertFails { ParcelPayload.states("[${row.replace("block_id", "parcel_id") }]") }
        assertFails { ParcelPayload.states("[${row.replace("p-3139010", "3139010") }]") }
        assertFails { ParcelPayload.states("[${row.replace("\"selected\":false", "\"selected\":\"false\"") }]") }
    }
    @Test fun refusesDuplicateAndPartialStateRatherThanSilentClearing() {
        val row = """{"block_id":"p-3139010","selected":false,"claimed":false,"own":false}"""
        assertFails { ParcelPayload.states("[$row,$row]") }
        assertFails { ParcelPayload.states("""[{"block_id":"p-3139010","selected":true}]""") }
        assertTrue(ParcelPayload.states("[$row]").values.single().empty)
    }
    @Test fun claimNicknameIsDataNotAnExpressionAndNoDeviceIdentityIsForwarded() {
        val raw = """[{"block_id":"p-3139010","nickname":"[\"get\",\"secret\"] 小猫","center":[-122.45,37.73],"device_id":"never-export"}]"""
        val names = ParcelPayload.claims(raw)
        assertEquals(mapOf("p-3139010" to "[\"get\",\"secret\"] 小猫"), names)
        val label = JsonParser.parseString(ParcelPayload.claimLabel(names)).asJsonArray
        assertEquals("match", label[0].asString)
        assertEquals("p-3139010", label[2].asString)
        assertTrue(label[3].isJsonPrimitive && label[3].asJsonPrimitive.isString) // never an array/expression
        assertEquals("[\"get\",\"secret\"] 小猫", label[3].asString)
        assertEquals("", label[4].asString)
        assertFalse(ParcelPayload.claimLabel(names).contains("never-export"))
    }
    @Test fun emptyClaimsClearLabelsAndBadRowsAreRefused() {
        assertTrue(ParcelPayload.claims("[]").isEmpty())
        assertEquals("\"\"", ParcelPayload.claimLabel(emptyMap()))
        val filter = JsonParser.parseString(ParcelPayload.claimFilter(emptyMap())).asJsonArray
        assertEquals("in", filter[0].asString); assertEquals(0, filter[2].asJsonArray[1].asJsonArray.size())
        assertEquals("p-a", JsonParser.parseString(ParcelPayload.claimFilter(mapOf("p-a" to "A"))).asJsonArray[2].asJsonArray[1].asJsonArray[0].asString)
        assertFails { ParcelPayload.claims("""[{"block_id":"p-a","nickname":""}]""") }
        assertFails { ParcelPayload.claims("""[{"block_id":"3139010","nickname":"a"}]""") }
        assertFails { ParcelPayload.claims("""[{"block_id":"p-a","nickname":"a"},{"block_id":"p-a","nickname":"b"}]""") }
    }
    @Test fun datasfHighlightFilterMatchesOneParcelsFootprintsAndNothingForBadIds() {
        assertEquals("""["==",["get","block_id"],"p-3250003"]""", ParcelPayload.buildingFilter("p-3250003"))
        assertEquals("""["==",["get","block_id"],""]""", ParcelPayload.buildingFilter(""))
        assertEquals("""["==",["get","block_id"],""]""", ParcelPayload.buildingFilter("3250003"))
        assertEquals("""["==",["get","block_id"],""]""", ParcelPayload.buildingFilter("p-a\"]"))
    }
    @Test fun buildingPaintColoursOnlyOwnedParcelsBuildings() {
        val states = mapOf("p-own" to ParcelVisualState(own = true), "p-taken" to ParcelVisualState(claimed = true),
            "p-chosen" to ParcelVisualState(selected = true, claimed = true))
        assertEquals("""["match",["get","block_id"],["p-own"],"#3E9B55","#D2493F"]""", ParcelPayload.buildingColor(states))
        // Own 0.55, someone else's 0.5, deeper while selected; every other building is not drawn.
        assertEquals("""["match",["get","block_id"],["p-own"],0.55,["p-taken"],0.5,["p-chosen"],0.7,0.0]""", ParcelPayload.buildingOpacity(states))
        val mine = mapOf("p-own" to ParcelVisualState(own = true, selected = true))
        assertEquals("""["match",["get","block_id"],["p-own"],0.75,0.0]""", ParcelPayload.buildingOpacity(mine))
    }
    @Test fun buildingPaintWithoutStatesStaysAValidFeatureDependentMatch() {
        // A constant 0 could drop the layer from Mapbox's hit index, and match needs at least one label: a
        // never-matching "" that takes the fallback value.
        assertEquals("""["match",["get","block_id"],"","#D2493F","#D2493F"]""", ParcelPayload.buildingColor(emptyMap()))
        assertEquals("""["match",["get","block_id"],"",0.0,0.0]""", ParcelPayload.buildingOpacity(emptyMap()))
        assertEquals("""["match",["get","block_id"],"",0.0,0.0]""", ParcelPayload.buildingOpacity(mapOf("p-a" to ParcelVisualState(selected = true))))
    }
    @Test fun onlyWhitelistedOwnSourcePropertiesAreReturned() {
        val input = JsonParser.parseString("""{"block_id":"p-3139010","parcel_id":"3139010","address":null,"center":[-122,37],"geometry":{"type":"Polygon"},"device_id":"secret","other":"omit"}""").asJsonObject
        val output = ParcelPayload.publicProperties(input)!!
        assertEquals("p-3139010", output.get("block_id").asString)
        assertEquals("3139010", output.get("parcel_id").asString)
        assertTrue(output.get("address").isJsonNull); assertNotNull(output.get("center"))
        assertFalse(output.has("geometry")); assertFalse(output.has("device_id")); assertFalse(output.has("other"))
    }
    @Test fun aMiniaturesParcelIsReadFromTheSourceByItsId() {
        // C-860: the parcel source's features from its loaded tiles, in no particular order; one parcel can come in pieces.
        val features = listOf(
            """{"block_id":"p-0146016","address":"625 VALLEJO ST"}""",
            """{"parcel_id":"0146017"}""", // a bare parcel id never selects
            """{"block_id":"p-0146017","parcel_id":"0146017","address":"627 VALLEJO ST","device_id":"secret"}""",
            """{"block_id":"p-0146017","parcel_id":"0146017","address":"627 VALLEJO ST"}""",
        ).map { JsonParser.parseString(it).asJsonObject }
        val found = assertNotNull(ParcelPayload.parcelProperties("p-0146017", features))
        assertEquals("627 VALLEJO ST", found.get("address").asString)
        assertFalse(found.has("device_id")) // still only the public properties
        assertNull(ParcelPayload.parcelProperties("p-0146018", features)) // not loaded: the tap falls back to the ground point
        assertNull(ParcelPayload.parcelProperties("p-0146017", emptyList()))
        // The source query's filter is the one-parcel filter.
        assertEquals("""["==",["get","block_id"],"p-0146017"]""", ParcelPayload.buildingFilter("p-0146017"))
    }
    @Test fun aTapOnTheGreenOffItsLotAnswersTheBuildingsFarm() {
        // C-867 (C-860#35, attachment-10352): flat, QaSquare's p-0146017 (627 Vallejo St). The green is its whole building
        // (r8 buildings.geojson, block_id p-0146017); the parcel fill is its DataSF lot, a 5.6 m strip on the building's west
        // side (r8 tile z18/41937/101302). Taps on the middle and east of the green found no parcel fill under the finger.
        val building = ParcelBuildingHeights.Shape(doubleArrayOf(
            -122.407951, 37.798417, -122.407944, 37.79838, -122.408189, 37.798349, -122.408231, 37.798556,
            -122.407971, 37.798589, -122.407936, 37.798419, -122.407951, 37.798417,
        ))
        val lot = ParcelBuildingHeights.Shape(doubleArrayOf(
            -122.40817129611969, 37.79838930982542, -122.40820448845625, 37.798555683096254,
            -122.40814112126827, 37.798563630854595, -122.40810792893171, 37.79839725760165,
        ))
        val middle = -122.40808 to 37.79847; val east = -122.40796 to 37.7985; val strip = -122.408155 to 37.79847
        for ((x, y) in listOf(middle, east, strip)) assertTrue(building.contains(x, y), "$x,$y on the green")
        assertFalse(lot.contains(middle.first, middle.second)); assertFalse(lot.contains(east.first, east.second))
        assertTrue(lot.contains(strip.first, strip.second))
        val square = JsonParser.parseString("""{"block_id":"p-0146017","parcel_id":"0146017","address":"627 VALLEJO ST","device_id":"secret"}""").asJsonObject
        val neighbour = JsonParser.parseString("""{"block_id":"p-0146016","address":"625 VALLEJO ST"}""").asJsonObject
        fun fills(x: Double, y: Double) = if (lot.contains(x, y)) mapOf("p-0146017" to ParcelPayload.publicProperties(square)!!) else emptyMap()
        // The original problem: off the strip no parcel fill is under the finger, only the building: building_without_parcel.
        assertTrue(fills(middle.first, middle.second).isEmpty()); assertTrue(fills(east.first, east.second).isEmpty())
        // Now the building's farm answers, read from the parcel source where its fill is not under the finger.
        val farm = assertNotNull(ParcelPayload.buildingParcel(JsonParser.parseString("""{"block_id":"p-0146017"}""").asJsonObject))
        for ((x, y) in listOf(middle, east, strip)) {
            val answer = ParcelPayload.groundParcels(fills(x, y), farm, ParcelPayload.parcelProperties(farm, listOf(neighbour, square)))
            assertEquals(listOf("p-0146017"), answer.keys.toList(), "$x,$y")
            assertEquals("627 VALLEJO ST", answer.getValue("p-0146017").get("address").asString)
            assertFalse(answer.getValue("p-0146017").has("device_id"))
        }
    }
    @Test fun aDataSfBuildingAnswersOnlyItsOwnFarm() {
        fun props(id: String) = JsonParser.parseString("""{"block_id":"$id"}""").asJsonObject
        val own = props("p-0146017"); val other = props("p-0146022")
        // Another lot's fill under the building (it overhangs the lot): still the building's farm, alone.
        assertEquals(mapOf("p-0146017" to own), ParcelPayload.groundParcels(mapOf("p-0146022" to other), "p-0146017", own))
        assertEquals(mapOf("p-0146017" to own), ParcelPayload.groundParcels(linkedMapOf("p-0146022" to other, "p-0146017" to own), "p-0146017", null))
        // No building (open ground: Q-587, someone else's empty lot stays a parcel tap) or a Mapbox building: the fills, as before.
        val fills = linkedMapOf("p-0146022" to other, "p-0146017" to own)
        assertEquals(fills, ParcelPayload.groundParcels(fills, null, null))
        // The farm in no loaded tile, or the source answering another parcel: the fills (none: building_without_parcel).
        assertEquals(fills, ParcelPayload.groundParcels(fills, "p-0146018", null))
        assertEquals(emptyMap(), ParcelPayload.groundParcels(emptyMap(), "p-0146018", other))
        // The farm id comes only from a valid block_id string.
        assertEquals("p-0146017", ParcelPayload.buildingParcel(own))
        for (bad in listOf("""{}""", """{"block_id":17}""", """{"block_id":"0146017"}""", """{"block_id":["p-0146017"]}""")) {
            assertNull(ParcelPayload.buildingParcel(JsonParser.parseString(bad).asJsonObject), bad)
        }
        assertNull(ParcelPayload.buildingParcel(null))
    }
    @Test fun bareParcelIdsCannotBeUsedAsClaimOrSelectionIds() {
        assertNull(ParcelPayload.publicProperties(JsonParser.parseString("""{"parcel_id":"3139010"}""").asJsonObject))
        assertNull(ParcelPayload.publicProperties(JsonParser.parseString("""{"block_id":"3139010"}""").asJsonObject))
    }
    // C-130: the starter zone marker.
    private val zone = """{"boundary":[[-122.409,37.800],[-122.406,37.801],[-122.405,37.798],[-122.408,37.797],[-122.409,37.800]],"line_color":"#3E7D43","line_width":3.0,"mask_color":"#FBF8F1","mask_opacity":0.45}"""
    @Test fun aBuildingIsOutsideTheZoneByItsFootprintsCentre() {
        // C-724 (V-2638): 430 Staples (qa-d's home) lies outside the starter zone, under its wash.
        val ring = ParcelPayload.starterZone(zone)!!.ring
        val inside = doubleArrayOf(-122.4075, 37.7990, -122.4070, 37.7990, -122.4070, 37.7995, -122.4075, 37.7995)
        val outside = doubleArrayOf(-122.4400, 37.7300, -122.4395, 37.7300, -122.4395, 37.7305, -122.4400, 37.7305)
        assertFalse(ParcelPayload.outsideZone(ring, inside))
        assertTrue(ParcelPayload.outsideZone(ring, outside))
        assertTrue(ParcelPayload.outsideZone(ring.reversed(), outside), "either winding")
        // A footprint crossing the edge goes by its centre.
        assertFalse(ParcelPayload.outsideZone(ring, doubleArrayOf(-122.4085, 37.7990, -122.4040, 37.7990, -122.4040, 37.7995, -122.4085, 37.7995)))
        assertFalse(ParcelPayload.outsideZone(ring, DoubleArray(0)))
    }
    @Test fun theUnderlayRepeatsTheFlatLookUnderTheClaimColours() {
        // C-724 (V-2638): measured flat on the emulator, zone style as claim_controller.gd sends it.
        val wash = ParcelPayload.starterZone(zone.replace("0.45", "0.55"))!!
        val washed = ParcelPayload.washedBuilding(wash)
        assertEquals("#EEE9E4", washed, "the neighbours of 430 Staples, flat")
        assertEquals("#8DBE95", ParcelPayload.over(ParcelPayload.OWN_COLOR, ParcelPayload.OWN_OPACITY, washed), "own green outside the zone")
        assertEquals("#D89089", ParcelPayload.over(ParcelPayload.TAKEN_COLOR, ParcelPayload.TAKEN_OPACITY, ParcelPayload.BUILDING_3D_COLOR), "QA293 inside")
        assertEquals("""["match",["get","block_id"],["p-1"],"#EEE9E4","#DED7D3"]""", ParcelPayload.underColor(listOf("p-1", "bad id"), washed))
        assertEquals("""["match",["get","block_id"],"","#DED7D3","#DED7D3"]""", ParcelPayload.underColor(emptyList(), washed))
        assertEquals("""["match",["get","block_id"],["p-1","p-2"],true,false]""", ParcelPayload.parcelsFilter(listOf("p-1", "p-2", "p-1")))
        assertEquals("""["match",["get","block_id"],[""],true,false]""", ParcelPayload.parcelsFilter(emptyList()))
        // C-724 (V-2646): the plates repeat the same flat colours, state by state.
        val base = ParcelPayload.BUILDING_3D_COLOR
        assertEquals("#8DBE95", ParcelPayload.plateColor(ParcelVisualState(own = true, claimed = true), washed))
        assertEquals("#D89089", ParcelPayload.plateColor(ParcelVisualState(claimed = true), base))
        assertEquals(ParcelPayload.over(ParcelPayload.OWN_COLOR, ParcelPayload.OWN_SELECTED_OPACITY, base), ParcelPayload.plateColor(ParcelVisualState(own = true, selected = true), base))
        assertEquals(ParcelPayload.over(ParcelPayload.TAKEN_COLOR, ParcelPayload.TAKEN_SELECTED_OPACITY, base), ParcelPayload.plateColor(ParcelVisualState(claimed = true, selected = true), base))
        assertNull(ParcelPayload.plateColor(ParcelVisualState(candidate = true), base))
        assertNull(ParcelPayload.plateColor(ParcelVisualState(selected = true), base))
    }
    @Test fun starterZoneIsAClosedRingWithAStyleOrNothing() {
        assertNull(ParcelPayload.starterZone(""))
        val marker = ParcelPayload.starterZone(zone)!!
        assertEquals(5, marker.ring.size); assertEquals("#3E7D43", marker.lineColor); assertEquals(0.45, marker.maskOpacity)
        assertFails { ParcelPayload.starterZone(zone.replace("[-122.409,37.800]]", "[-122.409,37.801]]")) } // Open ring.
        assertFails { ParcelPayload.starterZone(zone.replace("#3E7D43", "red")) }
        assertFails { ParcelPayload.starterZone(zone.replace("0.45", "1.5")) }
        assertFails { ParcelPayload.starterZone(zone.replace("\"line_width\":3.0,", "")) }
        assertFails { ParcelPayload.starterZone(zone.replace("37.797", "95.0")) }
        assertFails { ParcelPayload.starterZone("[]") }
    }
    @Test fun starterZoneMaskHasTheZoneAsAnOppositelyWoundHoleAndAnEdgeLine() {
        for (raw in listOf(zone, zone.replace("[[-122.409,37.800],[-122.406,37.801],[-122.405,37.798],[-122.408,37.797],[-122.409,37.800]]",
                "[[-122.409,37.800],[-122.408,37.797],[-122.405,37.798],[-122.406,37.801],[-122.409,37.800]]"))) {
            val features = JsonParser.parseString(ParcelPayload.starterZoneGeoJson(ParcelPayload.starterZone(raw)!!)).asJsonObject.getAsJsonArray("features")
            val mask = features[0].asJsonObject; val edge = features[1].asJsonObject
            assertEquals("mask", mask.getAsJsonObject("properties").get("kind").asString)
            val rings = mask.getAsJsonObject("geometry").getAsJsonArray("coordinates").map { r -> r.asJsonArray.map { p -> p.asJsonArray[0].asDouble to p.asJsonArray[1].asDouble } }
            assertEquals(2, rings.size)
            assertTrue(ParcelPayload.signedArea(rings[0]) > 0 && ParcelPayload.signedArea(rings[1]) < 0, "world outer ring and zone hole wind oppositely")
            assertEquals("edge", edge.getAsJsonObject("properties").get("kind").asString)
            assertEquals("LineString", edge.getAsJsonObject("geometry").get("type").asString)
        }
    }
    @Test fun mapboxBuildingsFadeOnlyFromTheParcelZoom() {
        assertEquals("""["interpolate",["linear"],["zoom"],15,0,16.0,0.3]""", ParcelPayload.mapboxBuildingOpacity(16.0))
        assertEquals("""["interpolate",["linear"],["zoom"],15,0,15.5,0.3]""", ParcelPayload.mapboxBuildingOpacity(12.0))
    }

    // C-311: the 3D buildings.
    @Test fun candidateIsAnOptionalBoolean() {
        val row = """{"block_id":"p-0132028","selected":false,"claimed":false,"own":false}"""
        assertFalse(ParcelPayload.states("[$row]").getValue("p-0132028").candidate)
        assertTrue(ParcelPayload.states("[${row.replace("}", ",\"candidate\":true}")}]").getValue("p-0132028").candidate)
        assertFails { ParcelPayload.states("[${row.replace("}", ",\"candidate\":1}")}]") }
        assertFalse(ParcelVisualState(candidate = true).empty, "an offered house is kept like any coloured one")
    }
    @Test fun extrudedBuildingsKeepTheirFlatColourAndOfferedHousesGetTheirOwn() {
        val states = mapOf(
            "p-1" to ParcelVisualState(own = true), "p-2" to ParcelVisualState(claimed = true),
            "p-3" to ParcelVisualState(candidate = true), "p-4" to ParcelVisualState(candidate = true),
            "p-5" to ParcelVisualState(selected = true, claimed = true),
        )
        val color = JsonParser.parseString(ParcelPayload.extrusionColor(states, "p-4")).asJsonArray
        fun colorOf(id: String): String {
            for (i in 2 until color.size() - 1 step 2) if (color[i].asJsonArray.any { it.asString == id }) return color[i + 1].asString
            return color[color.size() - 1].asString
        }
        val base = ParcelPayload.BUILDING_3D_COLOR
        assertEquals(ParcelPayload.over(ParcelPayload.OWN_COLOR, ParcelPayload.OWN_OPACITY, base), colorOf("p-1"))
        assertEquals(ParcelPayload.over(ParcelPayload.TAKEN_COLOR, ParcelPayload.TAKEN_OPACITY, base), colorOf("p-2"))
        assertEquals(ParcelPayload.CANDIDATE_COLOR, colorOf("p-3"), "an offered free house has its own colour")
        assertEquals(ParcelPayload.over(ParcelPayload.CLAIMABLE_COLOR, 0.65, base), colorOf("p-4"), "picked, it turns the claimable yellow")
        assertEquals(ParcelPayload.over(ParcelPayload.TAKEN_COLOR, ParcelPayload.TAKEN_SELECTED_OPACITY, base), colorOf("p-5"))
        assertEquals(base, colorOf("p-9"), "everything else stands in the building paint")
        val labels = (2 until color.size() - 1 step 2).flatMap { i -> color[i].asJsonArray.map { it.asString } }
        assertEquals(labels.distinct(), labels, "each parcel in one branch only (Mapbox refuses repeated match labels)")
        val colours = setOf(colorOf("p-1"), colorOf("p-2"), colorOf("p-3"), colorOf("p-4"), colorOf("p-5"), base)
        assertEquals(6, colours.size, "own, someone else's, offered, claimable, selected and plain all differ")
    }
    @Test fun theSelectedParcelStandsTaller() {
        val states = mapOf("p-1" to ParcelVisualState(selected = true, own = true), "p-2" to ParcelVisualState(own = true), "p-3" to ParcelVisualState(candidate = true))
        assertEquals(setOf("p-1"), ParcelPayload.raised(states, ""))
        assertEquals(setOf("p-1", "p-3"), ParcelPayload.raised(states, "p-3"))
        assertEquals(setOf("p-1"), ParcelPayload.raised(states, "not-an-id"))
        val height = JsonParser.parseString(ParcelPayload.extrusionHeight(states, "p-3")).asJsonArray
        assertEquals("+", height[0].asString)
        assertEquals("""["match",["get","block_id"],"",9.0,9.0]""", height[1].toString(), "no matched height yet: 9 m")
        val raise = height[2].asJsonArray
        assertEquals(listOf("p-1", "p-3"), raise[2].asJsonArray.map { it.asString }); assertEquals(ParcelPayload.SELECTED_RAISE_M, raise[3].asDouble)
        assertEquals(0.0, raise[4].asDouble)
        val none = JsonParser.parseString(ParcelPayload.extrusionHeight(emptyMap(), "")).asJsonArray[2].asJsonArray
        assertEquals("""["match",["get","block_id"],"",0.0,0.0]""", none.toString(), "still a valid expression with nothing selected")
    }
    @Test fun matchedHeightsGoIntoOneExpressionGroupedByHeight() {
        // V-1129: one style update for all heights, not a feature state per parcel.
        val heights = mapOf("p-1" to 12.0, "p-2" to 24.0, "p-3" to 12.0, "bad id" to 30.0, "p-4" to Double.NaN)
        val height = JsonParser.parseString(ParcelPayload.extrusionHeight(emptyMap(), "", heights)).asJsonArray[1].asJsonArray
        assertEquals("""["match",["get","block_id"],["p-1","p-3"],12.0,["p-2"],24.0,9.0]""", height.toString())
        val labels = (2 until height.size() - 1 step 2).flatMap { i -> height[i].asJsonArray.map { it.asString } }
        assertEquals(labels.distinct(), labels, "each parcel in one branch only")
        val many = (0 until 3000).associate { "p-$it" to (1 + it % 120).toDouble() }
        val big = JsonParser.parseString(ParcelPayload.extrusionHeight(emptyMap(), "", many)).asJsonArray[1].asJsonArray
        assertEquals(2 + 120 * 2 + 1, big.size(), "3000 parcels, 120 heights: 120 branches")
    }
    @Test fun theBuildingsStandOnlyWhileTheMapIsTilted() {
        assertEquals(0.0, ParcelPayload.extrusionOpacity(0.0), "default flat map: no 3D layer")
        assertEquals(0.0, ParcelPayload.extrusionOpacity(0.5))
        assertEquals(0.1, ParcelPayload.extrusionOpacity(1.0))
        assertEquals(0.5, ParcelPayload.extrusionOpacity(5.5))
        assertEquals(1.0, ParcelPayload.extrusionOpacity(10.0)); assertEquals(1.0, ParcelPayload.extrusionOpacity(70.0))
        assertEquals(0.0, ParcelPayload.extrusionOpacity(Double.NaN))
        val steps = (0..700).map { ParcelPayload.extrusionOpacity(it / 10.0) }.distinct()
        assertTrue(steps.size <= 11, "a pinch restyles the layer at most 11 times: $steps")
    }
    @Test fun lightsHaveNoShadowsAndLeaveFlatGroundAsItWas() {
        val lights = JsonParser.parseString(ParcelPayload.LIGHTS).asJsonArray
        val ambient = lights.first { it.asJsonObject.get("type").asString == "ambient" }.asJsonObject.getAsJsonObject("properties")
        val sun = lights.first { it.asJsonObject.get("type").asString == "directional" }.asJsonObject.getAsJsonObject("properties")
        assertFalse(sun.get("cast-shadows").asBoolean, "SEN-C-200 F: shadows turned the map black; off")
        val polar = Math.toRadians(sun.getAsJsonArray("direction")[1].asDouble)
        // Mapbox lights the flat map (normal straight up) in linear colour: ambient + directional × cos(polar).
        fun srgb(linear: Double) = Math.round(255 * Math.pow(linear.coerceAtMost(1.0), 1 / 2.2)).toInt()
        assertEquals(248, srgb(0.5 + 0.58 * Math.cos(Math.toRadians(40.0))), "V-1129's phone reading of white under the first lights")
        val ground = ambient.get("intensity").asDouble + sun.get("intensity").asDouble * Math.cos(polar)
        assertTrue(ground >= 1.0 && ground < 1.0005, "flat ground lit exactly 1: $ground")
    }
    @Test fun heightsAreReadAgainOnceTheCameraHasMovedHalfAScreen() {
        assertFalse(ParcelPayload.heightsMoved(100.0, 100.0, 1080.0, 1920.0, 0.2), "a short pan: the same buildings in view")
        assertTrue(ParcelPayload.heightsMoved(400.0, 400.0, 1080.0, 1920.0, 0.0), "half the shorter side away")
        assertTrue(ParcelPayload.heightsMoved(0.0, 0.0, 1080.0, 1920.0, -0.5), "zoomed out half a level: more parcels in view")
        assertTrue(ParcelPayload.heightsMoved(Double.NaN, 0.0, 1080.0, 1920.0, 0.0), "no answer for the old centre: read again")
    }
    @Test fun flatAgainTheStylesOwnLightsComeBack() {
        // V-1129: "[]" left our lights on. Streets v12 has none of its own: the classic flat light, 3D layers only.
        val none = JsonParser.parseString(ParcelPayload.restoreLights(emptyList())).asJsonArray
        assertEquals(1, none.size()); assertEquals("flat", none[0].asJsonObject.get("type").asString)
        val own = JsonParser.parseString(ParcelPayload.restoreLights(listOf(
            Triple("sun", "flat", mapOf("intensity" to JsonParser.parseString("0.4"), "anchor" to JsonParser.parseString("\"map\""))),
        ))).asJsonArray
        assertEquals("""[{"id":"sun","type":"flat","properties":{"intensity":0.4,"anchor":"map"}}]""", own.toString())
        assertTrue(ParcelPayload.LIGHTS.contains("\"ambient\"") && ParcelPayload.LIGHT_PROPERTIES.keys.containsAll(listOf("flat", "ambient", "directional")))
    }
    @Test fun tiltedTheBuildingsGoUnderTheFirstBaseMapTextAboveItsBuildings() {
        val layers = listOf("land" to "background", "water-label-low" to "symbol", "building" to "fill", "gensen-parcel-building-base" to "fill",
            "road-number-shield" to "symbol", "road-label" to "symbol", "gensen-parcel-addresses" to "symbol", "poi-label" to "symbol")
        val text = setOf("water-label-low", "road-label", "gensen-parcel-addresses", "poi-label")
        assertEquals("road-label", ParcelPayload.firstBaseLabel(layers) { it in text }, "a text label above the buildings, not a shield, not ours")
        assertNull(ParcelPayload.firstBaseLabel(layers.filter { it.first != "road-label" && it.first != "poi-label" }) { it in text })
        assertEquals("water-label-low", ParcelPayload.firstBaseLabel(layers.filter { it.first != "building" }) { it in text }, "no building layer: the first text label")
    }
    @Test fun miniaturesGoOverTheHouseNumbers() {
        // C-355 (V-1259): Streets v12 as read on the device check: building (15), building-entrance (110, text ["get","ref"]),
        // building-number-label (111, ["get","house_num"]), block-number-label (112), road-label (113).
        val layers = listOf("building" to "fill", "gensen-parcel-miniatures" to "model", "building-entrance" to "symbol",
            "building-number-label" to "symbol", "block-number-label" to "symbol", "road-label" to "symbol", "poi-label" to "symbol")
        val text = setOf("building-entrance", "building-number-label", "block-number-label", "road-label", "poi-label")
        val fields = mapOf("building-entrance" to "[\"get\",\"ref\"]", "building-number-label" to "[\"get\",\"house_num\"]",
            "block-number-label" to "[\"get\",\"name\"]", "road-label" to "[\"get\",\"name\"]")
        val number = { id: String -> ParcelPayload.numberLabel(id, fields[id]) }
        assertEquals("building-entrance", ParcelPayload.firstBaseLabel(layers) { it in text }, "the 3D buildings stay where C-311 put them")
        assertEquals("road-label", ParcelPayload.labelOverNumbers(layers, number) { it in text },
            "the miniatures go over the entrances and every number, and under the road names")
        // An older style: the number only known by its house_num text, after the first road label.
        val older = listOf("building" to "fill", "road-label" to "symbol", "old-numbers" to "symbol", "poi-label" to "symbol")
        assertEquals("poi-label", ParcelPayload.labelOverNumbers(older, { ParcelPayload.numberLabel(it, if (it == "old-numbers") "{house_num}" else null) }) { true })
        // No number layer at all: the same anchor as the 3D buildings; nothing above the numbers: none.
        assertEquals("road-label", ParcelPayload.labelOverNumbers(layers.filter { !number(it.first) && it.first != "building-entrance" }, number) { it in text })
        assertNull(ParcelPayload.labelOverNumbers(layers.dropLast(2), number) { it in text })
    }
    @Test fun blendsAColourOverTheBuildingPaint() {
        assertEquals("#DED7D3", ParcelPayload.BUILDING_3D_COLOR, "Streets v12 building paint hsl(20, 15%, 85%)")
        assertEquals("#3E9B55", ParcelPayload.over(ParcelPayload.OWN_COLOR, 1.0, ParcelPayload.BUILDING_3D_COLOR))
        assertEquals("#DED7D3", ParcelPayload.over(ParcelPayload.OWN_COLOR, 0.0, ParcelPayload.BUILDING_3D_COLOR))
        assertEquals("#808080", ParcelPayload.over("#FFFFFF", 0.5, "#000000"))
        // hsl(20, 15%, 85%) by the CSS formula.
        val c = (1 - Math.abs(2 * 0.85 - 1)) * 0.15; val x = c * (1 - Math.abs((20.0 / 60) % 2 - 1)); val m = 0.85 - c / 2
        assertEquals("#%02X%02X%02X".format(Math.round((c + m) * 255), Math.round((x + m) * 255), Math.round(m * 255)), ParcelPayload.BUILDING_3D_COLOR)
    }

    // C-314: the parcel miniatures as Godot (parcel_miniatures.gd) sends them.
    private val miniature = """{"parcels":[{"block_id":"p-0132028","parts":[["base_2",-122.4070723,37.7990966,351.162,[2.97,1.69,1.69],0.0],""" +
        """["cottage",-122.4071,37.7991,81.162,[0.5,0.5,0.5],0.84]]},{"block_id":"p-0131009","parts":[["base_1",-122.4077,37.7990,0.0,[1.0,1.0,1.0],0.0]]}]}"""
    @Test fun miniaturesAreTheC313PartsPlacedByGodot() {
        val list = ParcelPayload.miniatures(miniature)
        assertEquals(listOf("p-0132028", "p-0131009"), list.map { it.id })
        val cottage = list[0].parts[1]
        assertEquals("cottage", cottage.model); assertEquals(81.162, cottage.yaw); assertEquals(listOf(0.5, 0.5, 0.5), cottage.scale); assertEquals(0.84, cottage.lift)
        assertTrue(ParcelPayload.miniatures("""{"parcels":[]}""").isEmpty(), "an empty batch clears them")
        assertEquals(7, ParcelPayload.MINIATURE_MODELS.size)
        assertEquals("gensen_mini_sheep_pen.glb", ParcelPayload.miniatureAsset("sheep_pen"))
    }
    @Test fun aMalformedMiniatureBatchIsRefusedWhole() {
        for (bad in listOf(
            miniature.replace("\"cottage\"", "\"placeholder\""), // only the owner-approved C-313 parts
            miniature.replace("p-0131009", "p-0132028"), // a parcel twice
            miniature.replace("p-0131009", "0131009"),
            miniature.replace("[0.5,0.5,0.5]", "[0.5,0.5]"),
            miniature.replace("[0.5,0.5,0.5]", "[0.5,0.0,0.5]"),
            miniature.replace("0.84]", "51.0]"),
            miniature.replace("-122.4077", "\"-122.4077\""),
            miniature.replace("37.7990,", "95.0,"),
            """{"parcels":[{"block_id":"p-1","parts":[]}]}""",
        )) assertFails("refused: $bad") { ParcelPayload.miniatures(bad) }
        val tooMany = (0 until 236).joinToString(",") { i ->
            """{"block_id":"p-$i","parts":[${(0 until 17).joinToString(",") { """["coop",-122.4,37.79,0,[1,1,1],0]""" }}]}"""
        }
        assertFails("over ${ParcelPayload.MAX_MINIATURE_PARTS} parts") { ParcelPayload.miniatures("""{"parcels":[$tooMany]}""") }
    }
    @Test fun eachPartIsAPointWithItsOwnModelAndTransform() {
        val json = JsonParser.parseString(ParcelPayload.miniatureGeoJson(ParcelPayload.miniatures(miniature))).asJsonObject
        val features = json.getAsJsonArray("features")
        assertEquals(1, features.size(), "C-850: the bases are sent but not drawn")
        val cottage = features[0].asJsonObject
        assertEquals("""{"type":"Point","coordinates":[-122.4071,37.7991]}""", cottage.get("geometry").toString())
        val p = cottage.getAsJsonObject("properties")
        assertEquals("p-0132028", p.get("block_id").asString); assertEquals("gensen-mini-cottage", p.get("model").asString)
        assertEquals("[0.0,0.0,81.162]", p.get("rotation").toString(), "turned about the vertical only")
        assertEquals("[0.5,0.5,0.5]", p.get("scale").toString()); assertEquals("[0.0,0.0,0.84]", p.get("translation").toString(), "lifted as sent")
        val layer = JsonParser.parseString(ParcelPayload.miniatureLayer("m", "s", 16.0)).asJsonObject
        assertEquals("model", layer.get("type").asString); assertEquals(16.0, layer.get("minzoom").asDouble)
        assertEquals("none", layer.getAsJsonObject("layout").get("visibility").asString, "hidden until the map tilts, like the 3D buildings")
        assertEquals("""["get","model"]""", layer.getAsJsonObject("layout").get("model-id").toString())
        val paint = layer.getAsJsonObject("paint")
        assertEquals("""["array","number",3,["get","scale"]]""", paint.get("model-scale").toString())
        assertFalse(paint.get("model-cast-shadows").asBoolean, "no shadows (SEN-C-200 F)")
    }
    @Test fun aParcelShownAsAMiniatureLosesItsOwn3dBuilding() {
        val filter = JsonParser.parseString(ParcelPayload.withoutMiniatures(listOf("p-0132028", "bad id"))).asJsonArray
        assertEquals("""["!",["in",["get","block_id"],["literal",["p-0132028"]]]]""", filter.toString())
        assertEquals("""["!",["in",["get","block_id"],["literal",[]]]]""", ParcelPayload.withoutMiniatures(emptyList()), "none: every building stands")
    }
}
