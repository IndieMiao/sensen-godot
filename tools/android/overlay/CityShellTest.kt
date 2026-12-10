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
}
