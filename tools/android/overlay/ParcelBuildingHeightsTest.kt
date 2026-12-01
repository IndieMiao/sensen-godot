package com.sensen.map

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** C-311: each parcel's 3D buildings take the height of the Mapbox building they stand on. */
class ParcelBuildingHeightsTest {
    /** A closed rectangle [x0,y0]-[x1,y1] in degrees. */
    private fun box(x0: Double, y0: Double, x1: Double, y1: Double) =
        ParcelBuildingHeights.Shape(doubleArrayOf(x0, y0, x1, y0, x1, y1, x0, y1, x0, y0))
    private fun mapbox(height: Double, x0: Double, y0: Double, x1: Double, y1: Double) = ParcelBuildingHeights.Building(box(x0, y0, x1, y1), height)
    private fun datasf(parcel: String, x0: Double, y0: Double, x1: Double, y1: Double) = ParcelBuildingHeights.Footprint(parcel, box(x0, y0, x1, y1))

    @Test fun shapesKnowTheirInsideAndCentre() {
        val s = box(-122.4072, 37.7991, -122.4070, 37.7993)
        assertTrue(s.contains(-122.4071, 37.7992))
        assertFalse(s.contains(-122.4069, 37.7992))
        assertTrue(Math.abs(s.centre.first + 122.4071) < 1e-12 && Math.abs(s.centre.second - 37.7992) < 1e-12)
        val l = ParcelBuildingHeights.Shape(doubleArrayOf(0.0, 0.0, 2.0, 0.0, 2.0, 1.0, 1.0, 1.0, 1.0, 2.0, 0.0, 2.0)) // L, open ring
        assertTrue(l.contains(0.5, 1.5)); assertFalse(l.contains(1.5, 1.5))
    }

    @Test fun aParcelTakesTheHeightOfTheMapboxBuildingItStandsOn() {
        val h = ParcelBuildingHeights(); h.reset("gensen-buildings-datasf-1")
        // The OSM outline sits ~1 m off the DataSF one, as in San Francisco; a second parcel next door has a taller one.
        val changed = h.update(
            listOf(mapbox(11.5, -122.40721, 37.79911, -122.40699, 37.79931), mapbox(24.0, -122.40691, 37.79911, -122.40671, 37.79931)),
            listOf(datasf("p-0132028", -122.4072, 37.7991, -122.4070, 37.7993), datasf("p-0132046", -122.4069, 37.7991, -122.4067, 37.7993),
                datasf("p-0131009", -122.4080, 37.7991, -122.4078, 37.7993)),
        )
        assertEquals(mapOf("p-0132028" to 12.0, "p-0132046" to 24.0), changed, "whole metres: few match branches")
        assertNull(h.height("p-0131009"), "no Mapbox building there: the parcel keeps the default height")
    }

    @Test fun aParcelOfSeveralFootprintsTakesItsTallestBuilding() {
        val h = ParcelBuildingHeights(); h.reset("a")
        val changed = h.update(
            listOf(mapbox(8.0, 0.0, 0.0, 0.0002, 0.0002), mapbox(15.0, 0.0003, 0.0, 0.0005, 0.0002)),
            listOf(datasf("p-1", 0.0, 0.0, 0.0002, 0.0002), datasf("p-1", 0.0003, 0.0, 0.0005, 0.0002)),
        )
        assertEquals(mapOf("p-1" to 15.0), changed)
    }

    @Test fun aSmallFootprintInsideALargeMapboxBuildingCountsToo() {
        // The Mapbox building's centre is outside the small DataSF footprint, but the footprint's centre is inside it.
        val h = ParcelBuildingHeights(); h.reset("a")
        assertEquals(mapOf("p-2" to 30.0), h.update(listOf(mapbox(30.0, 0.0, 0.0, 0.001, 0.001)), listOf(datasf("p-2", 0.0001, 0.0001, 0.0002, 0.0002))))
    }

    @Test fun onlyNewOrTallerHeightsAreSetAgain() {
        val h = ParcelBuildingHeights(); h.reset("a")
        val footprint = listOf(datasf("p-3", 0.0, 0.0, 0.0002, 0.0002))
        assertEquals(mapOf("p-3" to 10.0), h.update(listOf(mapbox(10.0, 0.0, 0.0, 0.0002, 0.0002)), footprint))
        assertEquals(emptyMap(), h.update(listOf(mapbox(10.0, 0.0, 0.0, 0.0002, 0.0002)), footprint), "nothing new: the expression stays")
        assertEquals(emptyMap(), h.update(listOf(mapbox(10.3, 0.0, 0.0, 0.0002, 0.0002)), footprint), "nor for a fraction of a metre")
        assertEquals(emptyMap(), h.update(listOf(mapbox(6.0, 0.0, 0.0, 0.0002, 0.0002)), footprint))
        assertEquals(mapOf("p-3" to 12.0), h.update(listOf(mapbox(12.0, 0.0, 0.0, 0.0002, 0.0002)), footprint))
    }

    @Test fun missingOrBadHeightsAndANewBuildingCopyStartOver() {
        val h = ParcelBuildingHeights(); h.reset("a")
        val footprint = listOf(datasf("p-4", 0.0, 0.0, 0.0002, 0.0002))
        assertEquals(emptyMap(), h.update(listOf(mapbox(0.0, 0.0, 0.0, 0.0002, 0.0002), mapbox(Double.NaN, 0.0, 0.0, 0.0002, 0.0002)), footprint))
        h.update(listOf(mapbox(9.4, 0.0, 0.0, 0.0002, 0.0002)), footprint)
        h.reset("a"); assertEquals(9.0, h.height("p-4"), "the same copy keeps its heights")
        h.reset("b"); assertNull(h.height("p-4"), "a replaced copy has none")
        assertEquals("b", h.source)
    }

    @Test fun keepsAtMostItsLimit() {
        val h = ParcelBuildingHeights(limit = 1); h.reset("a")
        val changed = h.update(listOf(mapbox(7.0, 0.0, 0.0, 0.0002, 0.0002), mapbox(8.0, 0.0003, 0.0, 0.0005, 0.0002)),
            listOf(datasf("p-5", 0.0, 0.0, 0.0002, 0.0002), datasf("p-6", 0.0003, 0.0, 0.0005, 0.0002)))
        assertEquals(1, changed.size); assertEquals(1, h.size)
    }

    @Test fun newParcelsInViewForgetThoseOutOfViewFirst() {
        val h = ParcelBuildingHeights(limit = 2); h.reset("a")
        h.update(listOf(mapbox(7.0, 0.0, 0.0, 0.0002, 0.0002), mapbox(8.0, 0.0003, 0.0, 0.0005, 0.0002)),
            listOf(datasf("p-5", 0.0, 0.0, 0.0002, 0.0002), datasf("p-6", 0.0003, 0.0, 0.0005, 0.0002)))
        // Panned on: p-6 still in view, p-7 new, p-5 gone.
        val changed = h.update(listOf(mapbox(8.0, 0.0003, 0.0, 0.0005, 0.0002), mapbox(20.0, 0.0006, 0.0, 0.0008, 0.0002)),
            listOf(datasf("p-6", 0.0003, 0.0, 0.0005, 0.0002), datasf("p-7", 0.0006, 0.0, 0.0008, 0.0002)))
        assertEquals(mapOf("p-7" to 20.0), changed)
        assertEquals(mapOf("p-6" to 8.0, "p-7" to 20.0), h.all())
    }
}
