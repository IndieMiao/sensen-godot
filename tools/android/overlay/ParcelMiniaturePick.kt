package com.sensen.map

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * C-360 (V-1259, C-355 attachment-3548 第 2 行): tilted, a miniature building stands up to five times its size
 * (C-355 building_scale; C-850 has them fill the parcel), so its walls and roof cover ground behind it. A tap used to pick
 * only the ground point under the finger (C-311), which there belongs to the parcel behind: tapping Nb097's cottage
 * selected the small parcel behind it. Now the line from the camera through the finger is tested against each shown
 * miniature building's box first; the building it meets nearest the camera picks its own parcel. Taps that meet none stay
 * exactly as before.
 *
 * The buildings (cottage, coop, barn, sheep pen) of every shown miniature are tested. Q-587 (所有者 2026-12-02, replacing
 * q336 for one's own parcel): a tap anywhere on one's OWN base, its open ground too, selects one's own parcel, so the
 * player's own bases are tested as well (C-850: no longer drawn but still sent, so the same ground still selects one's
 * own parcel). Someone else's base still answers by the ground point (q336: only a building's footprint selects). Pure
 * geometry, no Mapbox: [ParcelMapController.runQuery] gives it the ground point under the finger
 * and the camera, both from Mapbox's own camera.
 */
internal object ParcelMiniaturePick {
    /**
     * The C-313 buildings' bounds in model units: half width (model x), half depth (model z), height (model y, from the
     * ground). Read from the GLB files' POSITION bounds (one node each, no transform); ParcelMiniaturePickTest reads the
     * packaged files back so a new model cannot leave them behind.
     */
    val BOUNDS: Map<String, DoubleArray> = mapOf(
        "cottage" to doubleArrayOf(1.39, 1.40, 2.713),
        "coop" to doubleArrayOf(3.49, 2.49, 2.657),
        "barn" to doubleArrayOf(5.47, 2.96, 3.02),
        "sheep_pen" to doubleArrayOf(2.985, 2.985, 2.56),
    )
    /** The bases (C-313: 16 × 16 units, deck at 0.5), all three tiers alike. */
    val BASES: Map<String, DoubleArray> = listOf("base_1", "base_2", "base_3").associateWith { doubleArrayOf(8.0, 8.0, 0.5) }
    private const val METRES_PER_DEGREE = 6378137.0 * Math.PI / 180.0
    private const val EPS = 1e-9

    /** The building part hit, its parcel and where along the line (0 at the ground point, 1 at the camera) it is entered. */
    data class Hit(val id: String, val part: MiniaturePart, val along: Double)

    /**
     * The miniature building the line from the camera ([cameraLng], [cameraLat], [cameraAltitude] metres) down to the
     * ground point under the finger ([groundLng], [groundLat]) meets first, or null; the bases of the parcels in [own]
     * count too (Q-587). Local metres around the ground point (a few hundred metres at most at the selectable zoom).
     */
    fun pick(list: List<ParcelMiniature>, groundLng: Double, groundLat: Double, cameraLng: Double, cameraLat: Double, cameraAltitude: Double,
             own: Set<String> = emptySet()): Hit? {
        if (!groundLng.isFinite() || !groundLat.isFinite() || !cameraLng.isFinite() || !cameraLat.isFinite() || !(cameraAltitude > 0.0)) return null
        val east = METRES_PER_DEGREE * cos(Math.toRadians(groundLat))
        val north = METRES_PER_DEGREE
        val dx = (cameraLng - groundLng) * east
        val dy = (cameraLat - groundLat) * north
        val dz = cameraAltitude
        var best: Hit? = null
        for (parcel in list) for (part in parcel.parts) {
            val box = BOUNDS[part.model] ?: (if (parcel.id in own) BASES[part.model] else null) ?: continue
            // model-scale [x, y, z]: Godot sends a building the same scale on all three and a base [long, short, short]
            // (parcel_miniatures.gd), so the depth and the height take the short side's whichever axis order Mapbox uses.
            val bx = (part.lng - groundLng) * east
            val by = (part.lat - groundLat) * north
            val along = enter(dx, dy, dz, bx, by, part.yaw, box[0] * part.scale[0], box[1] * part.scale[1], part.lift,
                part.lift + box[2] * part.scale[2]) ?: continue
            if (best == null || along > best.along) best = Hit(parcel.id, part, along)
        }
        return best
    }

    /**
     * Where the segment from the ground point (origin) to the camera ([dx], [dy], [dz]) first meets, seen from the camera,
     * the box centred on ([bx], [by]), turned [yaw] degrees clockwise seen from above (Mapbox's model-rotation z: model x
     * east and model z south at 0), [halfX] × [halfZ] metres and between heights [bottom] and [top]. Null if it misses.
     */
    fun enter(dx: Double, dy: Double, dz: Double, bx: Double, by: Double, yaw: Double, halfX: Double, halfZ: Double, bottom: Double, top: Double): Double? {
        val r = Math.toRadians(yaw)
        val ux = cos(r); val uy = -sin(r) // model x on the ground
        val vx = -sin(r); val vy = -cos(r) // model z on the ground
        var low = 0.0
        var high = 1.0
        fun clip(k: Double, offset: Double, from: Double, to: Double): Boolean {
            // from <= t * k - offset <= to
            if (abs(k) < EPS) return offset + from <= 0.0 + EPS && 0.0 <= offset + to + EPS
            val a = (from + offset) / k
            val b = (to + offset) / k
            low = max(low, min(a, b)); high = min(high, max(a, b))
            return low <= high
        }
        if (!clip(dx * ux + dy * uy, bx * ux + by * uy, -halfX, halfX)) return null
        if (!clip(dx * vx + dy * vy, bx * vx + by * vy, -halfZ, halfZ)) return null
        if (!clip(dz, 0.0, bottom, top)) return null
        return high
    }

    /** The part's footprint on the ground as a closed [lng, lat] ring (the selection's volatile geometry). */
    fun footprint(part: MiniaturePart): List<Pair<Double, Double>> {
        val box = BOUNDS[part.model] ?: BASES[part.model] ?: return emptyList()
        val r = Math.toRadians(part.yaw)
        val east = METRES_PER_DEGREE * cos(Math.toRadians(part.lat))
        val corners = listOf(-1.0 to -1.0, 1.0 to -1.0, 1.0 to 1.0, -1.0 to 1.0, -1.0 to -1.0)
        return corners.map { (i, j) ->
            val x = i * box[0] * part.scale[0]; val z = j * box[1] * part.scale[1]
            val e = x * cos(r) - z * sin(r)
            val n = -x * sin(r) - z * cos(r)
            Pair(part.lng + e / east, part.lat + n / METRES_PER_DEGREE)
        }
    }
}
