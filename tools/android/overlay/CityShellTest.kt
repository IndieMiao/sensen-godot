package com.sensen.map

import com.google.gson.JsonParser
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class CityShellTest {
    private fun near(expected: Double, actual: Double, tolerance: Double = 1e-6) = assertTrue(Math.abs(expected - actual) <= tolerance, "$actual is not $expected")
    private fun json(glb: ByteArray) = ByteBuffer.wrap(glb).order(ByteOrder.LITTLE_ENDIAN).let { b ->
        assertEquals(0x46546C67, b.getInt(0)); assertEquals(glb.size, b.getInt(8))
        JsonParser.parseString(String(glb, 20, b.getInt(12), Charsets.UTF_8).trim()).asJsonObject
    }

    @Test fun theShadesAreTheGameLights() {
        near(1.0, CityShell.light(0.0, 0.0, 1.0), 1e-3) // A top: ambient 0.5 + sun 0.6528 × cos 40° (ParcelPayload.LIGHTS).
        val polar = Math.toRadians(ParcelPayload.SUN_POLAR_DEG)
        val az = Math.toRadians(ParcelPayload.SUN_AZIMUTH_DEG)
        near(0.5 + 0.6528 * Math.sin(polar), CityShell.light(Math.sin(az), Math.cos(az), 0.0)) // The wall facing the sun.
        near(0.5, CityShell.light(-Math.sin(az), -Math.cos(az), 0.0)) // Its back: ambient only.
        near(Math.pow((0xF3 / 255.0 + 0.055) / 1.055, 2.4), CityShell.linear("#F3D386")[0])
    }

    @Test fun anLShapedFootprintComesApartIntoTriangles() {
        val xs = doubleArrayOf(0.0, 20.0, 20.0, 10.0, 10.0, 0.0); val ys = doubleArrayOf(0.0, 0.0, 10.0, 10.0, 20.0, 20.0)
        val tris = assertNotNull(CityShell.triangulate(xs, ys))
        assertEquals(12, tris.size, "six corners, four triangles")
        var area = 0.0
        for (t in tris.indices step 3) {
            val (a, b, c) = Triple(tris[t], tris[t + 1], tris[t + 2])
            val cross = (xs[b] - xs[a]) * (ys[c] - ys[a]) - (ys[b] - ys[a]) * (xs[c] - xs[a])
            assertTrue(cross > 0, "counter-clockwise, seen from above"); area += cross / 2
        }
        near(300.0, area)
    }

    @Test fun aShellIsAGlbOfItsTopAndShadedWalls() {
        // A 20 m square (clockwise, closed, as DataSF rings can come) near the grid origin.
        val lon = -122.435177; val lat = 37.7719954; val dLon = 20 / (111_320.0 * Math.cos(Math.toRadians(lat))); val dLat = 20 / 111_320.0
        val ring = doubleArrayOf(lon, lat, lon, lat + dLat, lon + dLon, lat + dLat, lon + dLon, lat, lon, lat)
        val built = assertNotNull(CityShell.build(listOf(ring), 12.9, "#F3D386"))
        near(lon + dLon / 2, built.anchor.first, 1e-9); near(lat + dLat / 2, built.anchor.second, 1e-9)
        val gltf = json(built.glb)
        val primitives = gltf.getAsJsonArray("meshes")[0].asJsonObject.getAsJsonArray("primitives")
        val materials = gltf.getAsJsonArray("materials").map { m -> m.asJsonObject.getAsJsonObject("pbrMetallicRoughness").getAsJsonArray("baseColorFactor").map { it.asDouble } }
        assertEquals(primitives.size(), materials.size, "a material per shade")
        val base = CityShell.linear("#F3D386")
        assertTrue(materials.any { m -> (0..2).all { Math.abs(m[it] - base[it]) < 1e-3 } }, "the top in the colour itself")
        assertTrue(materials.all { m -> (0..2).all { m[it] <= base[it] + 1e-3 } }, "walls no brighter than the top")
        assertEquals(4, materials.size, "the top, the south and west walls each lit its own way, north and east by the ambient light only")
        val position = gltf.getAsJsonArray("accessors")[0].asJsonObject
        near(12.9, position.getAsJsonArray("max")[1].asDouble, 1e-4) // glTF +Y up.
        near(10.4, position.getAsJsonArray("max")[0].asDouble, 1e-3) // Grown 0.4 m out of a 20 m square around its middle.
        assertNull(CityShell.build(listOf(ring), 0.0, "#F3D386"))
        assertNull(CityShell.build(listOf(doubleArrayOf(lon, lat, lon, lat)), 12.9, "#F3D386"))
    }

    @Test fun aPlateIsTheFlatColourJustOverTheGround() {
        // C-724 (V-2646): the plate under a claimed building, built as CityShellCache builds it.
        val lon = -122.435177; val lat = 37.7719954; val dLon = 20 / (111_320.0 * Math.cos(Math.toRadians(lat))); val dLat = 20 / 111_320.0
        val ring = doubleArrayOf(lon, lat, lon + dLon, lat, lon + dLon, lat + dLat, lon, lat + dLat)
        val shell = CityShellCache().shells(mapOf(CityPayload.plateKey("p-1") to CityShell.Spec(listOf(ring), CityPayload.PLATE_HEIGHT_M, "#8DBE95", plate = true)))
        val gltf = json(shell.getValue(CityPayload.plateKey("p-1")).glb)
        val materials = gltf.getAsJsonArray("materials").map { m -> m.asJsonObject.getAsJsonObject("pbrMetallicRoughness").getAsJsonArray("baseColorFactor").map { it.asDouble } }
        val green = CityShell.linear("#8DBE95")
        assertTrue(materials.any { m -> (0..2).all { Math.abs(m[it] - green[it]) < 1e-9 } }, "the top exactly the flat colour")
        val position = gltf.getAsJsonArray("accessors")[0].asJsonObject
        near(CityPayload.PLATE_HEIGHT_M, position.getAsJsonArray("max")[1].asDouble, 1e-6)
        near(10.0, position.getAsJsonArray("max")[0].asDouble, 1e-3) // Not grown: the footprint itself.
    }
}

/** C-724 (C-716#160): repainting with nothing changed builds no shell again; only a changed parcel is rebuilt. */
class CityShellCacheTest {
    private val lat = 37.7719954
    private fun square(lon: Double) = doubleArrayOf(lon, lat, lon, lat + 1e-4, lon + 1e-4, lat + 1e-4, lon + 1e-4, lat)

    @Test fun anUnchangedParcelIsNotBuiltAgain() {
        val built = mutableListOf<String>()
        val cache = CityShellCache { spec -> built += spec.color; CityShell.build(spec.rings, spec.height, spec.color) }
        // Fresh arrays every time, as each height read hands the footprints over anew.
        fun wanted(secondColor: String, vararg parcels: String) = parcels.mapIndexed { n, p ->
            p to CityShell.Spec(listOf(square(-122.435 + n * 1e-3)), 12.9, if (n == 1) secondColor else "#F3D386")
        }.toMap()
        val first = cache.shells(wanted("#C8B0E0", "p-1", "p-2"))
        assertEquals(listOf("#F3D386", "#C8B0E0"), built)
        assertEquals(setOf("p-1", "p-2"), first.keys)
        val again = cache.shells(wanted("#C8B0E0", "p-1", "p-2"))
        assertEquals(2, built.size, "same footprints, height and colour: nothing built")
        assertEquals(first.mapValues { it.value.id }, again.mapValues { it.value.id })
        val recoloured = cache.shells(wanted("#8DBE95", "p-1", "p-2"))
        assertEquals(listOf("#F3D386", "#C8B0E0", "#8DBE95"), built, "only the recoloured parcel is built again")
        assertEquals(first.getValue("p-1").id, recoloured.getValue("p-1").id)
        assertTrue(first.getValue("p-2").id != recoloured.getValue("p-2").id, "a new colour, a new model")
        cache.shells(mapOf("p-1" to CityShell.Spec(listOf(square(-122.435)), 20.9, "#F3D386")))
        assertEquals(4, built.size, "raised (a new height): built again")
        cache.shells(wanted("#8DBE95", "p-1", "p-2"))
        assertEquals(6, built.size, "p-1 lowered again and p-2, forgotten while not coloured, both built")
        val plate = CityShell.Spec(listOf(square(-122.435)), 12.9, "#F3D386", plate = true)
        assertTrue(!plate.same(CityShell.Spec(listOf(square(-122.435)), 12.9, "#F3D386")), "a plate is not its shell")
    }

    @Test fun aParcelWithoutAShellIsNotRetriedUntilItChanges() {
        var builds = 0
        val cache = CityShellCache { spec -> builds++; CityShell.build(spec.rings, spec.height, spec.color) }
        val flat = mapOf("p-1" to CityShell.Spec(listOf(square(-122.435)), 0.0, "#F3D386"))
        assertTrue(cache.shells(flat).isEmpty())
        assertTrue(cache.shells(flat).isEmpty())
        assertEquals(1, builds)
        cache.clear()
        cache.shells(flat)
        assertEquals(2, builds, "cleared (the style went): built again")
    }
}
