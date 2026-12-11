package com.sensen.map

import com.google.gson.JsonArray
import com.google.gson.JsonObject
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * C-716 (W-2458 on V-2621's screenshots): the claim-coloured shell over a building the city bakes in (a candidate, the
 * claimable pick), as a model rather than a fill-extrusion. Under the dusk lights, shadows still darkened the box at
 * emissive strength 1 (selected yellow #F3D386 came out #D0B472 on top, #A58F5B on the side), while the city's own
 * models at emissive 1 show their colours exactly. So the shell is a model drawn unlit, each face in its colour as the
 * game's own lights paint the grey layer when the city is not there ([light]): its top the colour itself, its walls
 * as shaded as before.
 */
internal object CityShell {
    /** The wall shading of ParcelPayload.LIGHTS (ambient + sun × cos, linear) for a face's outward unit normal (east, north, up). */
    fun light(e: Double, n: Double, u: Double): Double {
        val polar = Math.toRadians(ParcelPayload.SUN_POLAR_DEG); val azimuth = Math.toRadians(ParcelPayload.SUN_AZIMUTH_DEG)
        val toSun = e * Math.sin(polar) * Math.sin(azimuth) + n * Math.sin(polar) * Math.cos(azimuth) + u * Math.cos(polar)
        return minOf(1.0, ParcelPayload.AMBIENT_INTENSITY + ParcelPayload.SUN_INTENSITY * maxOf(0.0, toSun))
    }

    /** sRGB `#rrggbb` to linear (glTF colour factors are linear). */
    fun linear(hex: String): DoubleArray = DoubleArray(3) { i ->
        val v = hex.substring(1 + 2 * i, 3 + 2 * i).toInt(16) / 255.0
        if (v <= 0.04045) v / 12.92 else Math.pow((v + 0.055) / 1.055, 2.4)
    }

    /** A shell: where it stands (lon, lat) and its GLB. */
    class Built(val anchor: Pair<Double, Double>, val glb: ByteArray)

    /**
     * The shell of a parcel's footprints ([rings]: lon, lat interleaved, open or closed), each grown by [inflate] metres,
     * from the ground to [height] metres, in [color]. Null without a usable ring.
     */
    fun build(rings: List<DoubleArray>, height: Double, color: String, inflate: Double = CityPayload.STATE_INFLATE_M): Built? {
        if (!height.isFinite() || height <= 0.0) return null
        val grown = rings.mapNotNull { CityPayload.inflate(it, inflate) }.filter { r -> r.all { it.isFinite() } }
        if (grown.isEmpty()) return null
        val lon0 = grown.sumOf { r -> (0 until r.size / 2).sumOf { r[2 * it] } } / grown.sumOf { it.size / 2 }
        val lat0 = grown.sumOf { r -> (0 until r.size / 2).sumOf { r[2 * it + 1] } } / grown.sumOf { it.size / 2 }
        val mx = 111_320.0 * Math.cos(Math.toRadians(lat0)); val my = 111_320.0
        val faces = linkedMapOf<Long, Faces>() // By shade, one material each.
        fun faces(shade: Double) = faces.getOrPut(Math.round(shade * 1000)) { Faces() }
        for (ring in grown) {
            var xs = DoubleArray(ring.size / 2) { (ring[2 * it] - lon0) * mx }; var ys = DoubleArray(ring.size / 2) { (ring[2 * it + 1] - lat0) * my }
            if (area(xs, ys) < 0) { xs = xs.reversedArray(); ys = ys.reversedArray() } // Counter-clockwise: outside on the right.
            val n = xs.size
            for (i in 0 until n) {
                val j = (i + 1) % n
                val dx = xs[j] - xs[i]; val dy = ys[j] - ys[i]; val len = Math.hypot(dx, dy)
                if (len < 1e-6) continue
                val ne = dy / len; val nn = -dx / len
                faces(light(ne, nn, 0.0)).add(
                    listOf(doubleArrayOf(xs[i], ys[i], 0.0), doubleArrayOf(xs[j], ys[j], 0.0), doubleArrayOf(xs[j], ys[j], height), doubleArrayOf(xs[i], ys[i], height)),
                    intArrayOf(0, 1, 2, 0, 2, 3), doubleArrayOf(ne, nn, 0.0))
            }
            val tris = triangulate(xs, ys) ?: continue
            faces(light(0.0, 0.0, 1.0)).add(List(n) { doubleArrayOf(xs[it], ys[it], height) }, tris, doubleArrayOf(0.0, 0.0, 1.0))
        }
        if (faces.isEmpty() || faces.values.any { it.count > 65_535 }) return null
        val base = linear(color)
        return Built(lon0 to lat0, glb(faces.map { (shade, f) -> f to DoubleArray(3) { base[it] * shade / 1000.0 } }))
    }

    /**
     * The shells of the parcels to colour ([CityShellCache.shells]): rings (lon, lat interleaved), height, colour. C-724:
     * a [plate] is not grown (its top is the colour itself, as every shell's: [light] of a top is 1).
     */
    class Spec(val rings: List<DoubleArray>, val height: Double, val color: String, val plate: Boolean = false) {
        fun same(other: Spec): Boolean = height == other.height && color == other.color && plate == other.plate &&
            rings.size == other.rings.size && rings.indices.all { rings[it].contentEquals(other.rings[it]) }
    }

    /** Twice the signed area (positive counter-clockwise). */
    private fun area(xs: DoubleArray, ys: DoubleArray): Double =
        xs.indices.sumOf { i -> val j = (i + 1) % xs.size; xs[i] * ys[j] - xs[j] * ys[i] }

    /** Ear clipping of a simple counter-clockwise polygon: index triples, counter-clockwise. Null if it does not come apart. */
    fun triangulate(xs: DoubleArray, ys: DoubleArray): IntArray? {
        val left = xs.indices.toMutableList()
        val out = mutableListOf<Int>()
        fun cross(a: Int, b: Int, c: Int) = (xs[b] - xs[a]) * (ys[c] - ys[a]) - (ys[b] - ys[a]) * (xs[c] - xs[a])
        var guard = 0
        while (left.size > 3 && guard++ < 10_000) {
            var clipped = false
            for (k in left.indices) {
                val a = left[(k - 1 + left.size) % left.size]; val b = left[k]; val c = left[(k + 1) % left.size]
                if (cross(a, b, c) <= 1e-12) continue // Reflex or flat.
                val inside = left.any { p -> p != a && p != b && p != c && cross(a, b, p) >= 0 && cross(b, c, p) >= 0 && cross(c, a, p) >= 0 }
                if (inside) continue
                out += listOf(a, b, c); left.removeAt(k); clipped = true; break
            }
            if (!clipped) return null
        }
        if (left.size == 3) {
            if (cross(left[0], left[1], left[2]) > 1e-12) out += left
        } else if (left.size > 3) return null
        return out.toIntArray()
    }

    private class Faces {
        val pos = mutableListOf<Double>(); val nrm = mutableListOf<Double>(); val idx = mutableListOf<Int>()
        val count get() = pos.size / 3
        /** One flat face ([points] east, north, up metres), its triangles and its normal (east, north, up). */
        fun add(points: List<DoubleArray>, tris: IntArray, normal: DoubleArray) {
            val start = count
            for (p in points) {
                pos += listOf(p[0], p[2], -p[1]) // glTF +X east, +Y up, +Z south, as tools/city3d/glb.mjs.
                nrm += listOf(normal[0], normal[2], -normal[1])
            }
            for (i in tris) idx += start + i
        }
    }

    /** One mesh, a primitive per shade with its own unlit-looking material (metallic 0, rough 1). */
    private fun glb(parts: List<Pair<Faces, DoubleArray>>): ByteArray {
        val bin = java.io.ByteArrayOutputStream()
        val views = JsonArray(); val accessors = JsonArray(); val materials = JsonArray(); val primitives = JsonArray()
        fun view(bytes: ByteArray, target: Int): Int {
            views.add(JsonObject().apply { addProperty("buffer", 0); addProperty("byteOffset", bin.size()); addProperty("byteLength", bytes.size); addProperty("target", target) })
            bin.write(bytes); while (bin.size() % 4 != 0) bin.write(0)
            return views.size() - 1
        }
        fun accessor(view: Int, type: Int, count: Int, kind: String, minMax: Pair<List<Float>, List<Float>>? = null): Int {
            accessors.add(JsonObject().apply {
                addProperty("bufferView", view); addProperty("componentType", type); addProperty("count", count); addProperty("type", kind)
                minMax?.let { (lo, hi) -> add("min", JsonArray().apply { lo.forEach { add(it) } }); add("max", JsonArray().apply { hi.forEach { add(it) } }) }
            })
            return accessors.size() - 1
        }
        fun floats(values: List<Double>) = ByteBuffer.allocate(values.size * 4).order(ByteOrder.LITTLE_ENDIAN).apply { values.forEach { putFloat(it.toFloat()) } }.array()
        for ((faces, color) in parts) {
            val p = faces.pos.map { it.toFloat() }
            val lo = (0..2).map { a -> p.filterIndexed { i, _ -> i % 3 == a }.min() }; val hi = (0..2).map { a -> p.filterIndexed { i, _ -> i % 3 == a }.max() }
            val position = accessor(view(floats(faces.pos), 34962), 5126, faces.count, "VEC3", lo to hi)
            val normal = accessor(view(floats(faces.nrm), 34962), 5126, faces.count, "VEC3")
            val indices = accessor(view(ByteBuffer.allocate(faces.idx.size * 2).order(ByteOrder.LITTLE_ENDIAN).apply { faces.idx.forEach { putShort(it.toShort()) } }.array(), 34963), 5123, faces.idx.size, "SCALAR")
            materials.add(JsonObject().apply {
                add("pbrMetallicRoughness", JsonObject().apply {
                    add("baseColorFactor", JsonArray().apply { color.forEach { add(it) }; add(1.0) })
                    addProperty("metallicFactor", 0); addProperty("roughnessFactor", 1)
                })
            })
            primitives.add(JsonObject().apply {
                add("attributes", JsonObject().apply { addProperty("POSITION", position); addProperty("NORMAL", normal) })
                addProperty("indices", indices); addProperty("material", materials.size() - 1)
            })
        }
        val body = bin.toByteArray()
        val gltf = JsonObject().apply {
            add("asset", JsonObject().apply { addProperty("version", "2.0"); addProperty("generator", "sensen city shell (C-716)") })
            addProperty("scene", 0)
            add("scenes", JsonArray().apply { add(JsonObject().apply { add("nodes", JsonArray().apply { add(0) }) }) })
            add("nodes", JsonArray().apply { add(JsonObject().apply { addProperty("mesh", 0) }) })
            add("meshes", JsonArray().apply { add(JsonObject().apply { add("primitives", primitives) }) })
            add("materials", materials); add("accessors", accessors); add("bufferViews", views)
            add("buffers", JsonArray().apply { add(JsonObject().apply { addProperty("byteLength", body.size) }) })
        }
        var json = gltf.toString().toByteArray(Charsets.UTF_8)
        json += ByteArray((4 - json.size % 4) % 4) { 0x20 }
        return ByteBuffer.allocate(12 + 8 + json.size + 8 + body.size).order(ByteOrder.LITTLE_ENDIAN).apply {
            putInt(0x46546C67); putInt(2); putInt(12 + 8 + json.size + 8 + body.size)
            putInt(json.size); putInt(0x4E4F534A); put(json)
            putInt(body.size); putInt(0x004E4942); put(body)
        }.array()
    }
}

/**
 * C-724 (C-716#160): the shells built for the coloured parcels, kept by parcel with what they were built from. Each
 * repaint used to build every shell again on the main thread; now only a parcel whose footprints, height or colour
 * changed is built again ([build], CityShell.build by default), and a parcel no longer coloured is forgotten.
 */
internal class CityShellCache(
    private val build: (CityShell.Spec) -> CityShell.Built? = {
        CityShell.build(it.rings, it.height, it.color, inflate = if (it.plate) 0.0 else CityPayload.STATE_INFLATE_M)
    },
) {
    /** A built shell: its model id (the parcel and its content), where it stands and its GLB. */
    class Shell(val id: String, val anchor: Pair<Double, Double>, val glb: ByteArray)
    private class Entry(val spec: CityShell.Spec, val shell: Shell?)
    private val entries = mutableMapOf<String, Entry>()

    /** The shells of [wanted] by parcel (a parcel without a usable shell left out), built only where the spec changed. */
    fun shells(wanted: Map<String, CityShell.Spec>): Map<String, Shell> {
        entries.keys.retainAll(wanted.keys)
        val out = linkedMapOf<String, Shell>()
        for ((parcel, spec) in wanted) {
            val known = entries[parcel]
            val entry = if (known != null && known.spec.same(spec)) known else Entry(spec, build(spec)?.let { built ->
                Shell(CityPayload.shellModel(parcel, CityChunkCache.sha256(built.glb).take(16)), built.anchor, built.glb)
            }).also { entries[parcel] = it }
            entry.shell?.let { out[parcel] = it }
        }
        return out
    }

    fun clear() = entries.clear()
}
