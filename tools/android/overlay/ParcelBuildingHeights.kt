package com.sensen.map

/**
 * C-311 (SEN-C-200 §二 做法 A, §九): the DataSF footprints carry no height, so each parcel's 3D buildings take the height
 * of the Mapbox Streets building (OpenStreetMap, 1–2 m off DataSF) they stand on. A Mapbox building counts for a parcel
 * when its centre lies inside one of the parcel's footprints, or the footprint's centre lies inside it; the parcel takes
 * the tallest, in whole metres. Unmatched parcels keep [ParcelPayload.DEFAULT_HEIGHT_M] and are tried again once more
 * tiles have loaded. Mapbox-free so JVM tests drive it; the controller feeds it one rendered query of the visible map.
 *
 * V-1129 (W-1100, MRR-W39): the first version wrote each parcel's height as its own feature state after every idle,
 * and every write made the render thread rework the building buffers: the tilted map stalled for seconds after each
 * pan. The heights now go into the 3D layer's height expression ([ParcelPayload.extrusionHeight]) in one update.
 */
internal class ParcelBuildingHeights(private val limit: Int = 3000) {
    /** One polygon's outer ring as lng, lat pairs (closing point optional), with its bounds. */
    class Shape(val ring: DoubleArray) {
        val minX: Double; val minY: Double; val maxX: Double; val maxY: Double
        init {
            require(ring.size >= 6 && ring.size % 2 == 0)
            var a = Double.MAX_VALUE; var b = Double.MAX_VALUE; var c = -Double.MAX_VALUE; var d = -Double.MAX_VALUE
            for (i in ring.indices step 2) { a = minOf(a, ring[i]); c = maxOf(c, ring[i]); b = minOf(b, ring[i + 1]); d = maxOf(d, ring[i + 1]) }
            minX = a; minY = b; maxX = c; maxY = d
        }
        /** Vertex average without a repeated closing point: inside for the convex and near-convex shapes of houses. */
        val centre: Pair<Double, Double> by lazy {
            val n = if (ring[0] == ring[ring.size - 2] && ring[1] == ring[ring.size - 1]) ring.size / 2 - 1 else ring.size / 2
            var x = 0.0; var y = 0.0
            for (i in 0 until n) { x += ring[2 * i]; y += ring[2 * i + 1] }
            x / n to y / n
        }
        fun contains(x: Double, y: Double): Boolean {
            if (x < minX || x > maxX || y < minY || y > maxY) return false
            var inside = false
            val n = ring.size / 2
            var j = n - 1
            for (i in 0 until n) {
                val xi = ring[2 * i]; val yi = ring[2 * i + 1]; val xj = ring[2 * j]; val yj = ring[2 * j + 1]
                if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) inside = !inside
                j = i
            }
            return inside
        }
    }
    class Building(val shape: Shape, val height: Double)
    class Footprint(val parcel: String, val shape: Shape)

    /** The building copy (source id) the heights were matched on: a new copy (C-124) may be other data, so they start over. */
    var source: String? = null; private set
    private val heights = HashMap<String, Double>()
    val size: Int get() = heights.size
    fun height(parcel: String): Double? = heights[parcel]
    /** Every kept parcel's height, for the 3D layer's height expression. */
    fun all(): Map<String, Double> = heights
    fun reset(next: String?) { if (next != source) { source = next; heights.clear() } }

    /**
     * Matches this view's [buildings] (Mapbox, height > 0) to its [footprints] (DataSF, by parcel) and returns the
     * parcels whose height (whole metres, at least 1) is new or taller than before; empty means the expression stays.
     * At most [limit] parcels are kept (the expression's size): new parcels in view first forget those out of view.
     */
    fun update(buildings: List<Building>, footprints: List<Footprint>): Map<String, Double> {
        val usable = buildings.filter { it.height.isFinite() && it.height > 0.0 }
        if (usable.isEmpty() || footprints.isEmpty()) return emptyMap()
        val found = HashMap<String, Double>()
        fun take(parcel: String, height: Double) {
            val metres = Math.round(height).toDouble().coerceAtLeast(1.0)
            if (metres > (found[parcel] ?: 0.0)) found[parcel] = metres
        }
        val byFootprint = Grid(footprints) { it.shape }
        for (b in usable) {
            val (x, y) = b.shape.centre
            byFootprint.at(x, y) { f -> if (f.shape.contains(x, y)) take(f.parcel, b.height) }
        }
        val byBuilding = Grid(usable) { it.shape }
        for (f in footprints) {
            val (x, y) = f.shape.centre
            byBuilding.at(x, y) { b -> if (b.shape.contains(x, y)) take(f.parcel, b.height) }
        }
        if (heights.size + found.keys.count { it !in heights } > limit) heights.keys.retainAll(found.keys)
        val changed = LinkedHashMap<String, Double>()
        for ((parcel, height) in found) {
            val known = heights[parcel]
            if (known != null && height <= known) continue
            if (known == null && heights.size >= limit) continue
            heights[parcel] = height; changed[parcel] = height
        }
        return changed
    }

    /** A coarse cell index (~100 m) over shape bounds; [at] visits each item whose bounds cover a cell holding the point. */
    private class Grid<T>(items: List<T>, shape: (T) -> Shape) {
        private val cells = HashMap<Long, MutableList<T>>()
        init {
            for (item in items) {
                val s = shape(item)
                if (cell(s.maxX) - cell(s.minX) > MAX_SPAN || cell(s.maxY) - cell(s.minY) > MAX_SPAN) continue // Not a building.
                for (cx in cell(s.minX)..cell(s.maxX)) for (cy in cell(s.minY)..cell(s.maxY)) cells.getOrPut(key(cx, cy)) { mutableListOf() }.add(item)
            }
        }
        fun at(x: Double, y: Double, visit: (T) -> Unit) { cells[key(cell(x), cell(y))]?.forEach(visit) }
        private fun cell(v: Double): Long = Math.floor(v / CELL).toLong()
        private fun key(x: Long, y: Long): Long = (x shl 32) xor (y and 0xffffffffL)
        companion object { const val CELL = 0.001; const val MAX_SPAN = 32 }
    }
}
