#!/usr/bin/env python3
"""C-296: the pier deck compass's centre flickered (z-fighting).

The compass rose on the Aquatic Park pier (assets/aquatic_park/muni_pier.glb, node "Dock fittings", SEN-C-233) is
16 flat triangles meeting at its centre: 4 cardinal points and 4 diagonal points, each split into a dark teal and a
gold half. All 16 lay at the same height (y 0.010 m in the model), and near the centre each diagonal point's halves
overlap the neighbouring cardinal points' halves (8 overlapping pairs of different colours, about 247 cm2). Coplanar
overlapping triangles z-fight: which colour a pixel shows there changes with each sub-pixel camera move, so the
centre flickered as the walking camera followed the player.

This moves the 24 vertices of the 8 diagonal-point triangles down by DROP_M (to y 0.009 m: between the brass disc
under the star at 0.008 m and the cardinal points at 0.010 m), so the cardinal points lie over the diagonal ones as
on a printed compass rose. Nothing else in the file changes (same size, every other byte as it was). The vertices are
not shared with any other triangle. Running it again finds nothing at the old height and changes nothing.

    python3 -I tools/art/pier_compass_layers.py assets/aquatic_park/muni_pier.glb          # apply
    python3 -I tools/art/pier_compass_layers.py --check assets/aquatic_park/muni_pier.glb  # report only
"""
import json
import math
import struct
import sys

NODE = "Dock fittings"
STAR_Y = 0.010     # the star's height in the model (node translation included)
DROP_M = 0.001
REACH_M = 0.6      # the star's points reach 0.42 m from its centre
DIAG_TIP_M = 0.1909


def load(path):
    data = bytearray(open(path, "rb").read())
    magic, _version, _length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        raise SystemExit("not a binary glTF: %s" % path)
    json_len, json_type = struct.unpack_from("<I4s", data, 12)
    if json_type != b"JSON":
        raise SystemExit("first chunk is not JSON")
    doc = json.loads(bytes(data[20:20 + json_len]))
    bin_at = 20 + json_len
    bin_len, bin_type = struct.unpack_from("<I4s", data, bin_at)
    if bin_type != b"BIN\x00":
        raise SystemExit("second chunk is not BIN")
    return data, doc, bin_at + 8


def accessor(doc, data, bin_start, index):
    acc = doc["accessors"][index]
    view = doc["bufferViews"][acc["bufferView"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
    fmt, size = {5126: ("f", 4), 5125: ("I", 4), 5123: ("H", 2), 5121: ("B", 1)}[acc["componentType"]]
    start = bin_start + view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    stride = view.get("byteStride", size * width)
    offsets = [start + k * stride for k in range(acc["count"])]
    values = [struct.unpack_from("<" + fmt * width, data, at) for at in offsets]
    return offsets, values


def main(argv):
    check = "--check" in argv
    paths = [a for a in argv if not a.startswith("--")]
    if len(paths) != 1:
        raise SystemExit(__doc__)
    path = paths[0]
    data, doc, bin_start = load(path)
    node = next(n for n in doc["nodes"] if n.get("name") == NODE)
    t = node.get("translation", [0.0, 0.0, 0.0])
    prim = doc["meshes"][node["mesh"]]["primitives"][0]
    pos_at, pos = accessor(doc, data, bin_start, prim["attributes"]["POSITION"])
    _, idx = accessor(doc, data, bin_start, prim["indices"])
    idx = [i[0] for i in idx]
    tris = [tuple(idx[k:k + 3]) for k in range(0, len(idx), 3)]
    world = [(p[0] + t[0], p[1] + t[1], p[2] + t[2]) for p in pos]

    def flat_at(tri, y):
        return all(abs(world[i][1] - y) < 2e-5 for i in tri)

    star = [tri for tri in tris if flat_at(tri, STAR_Y)]
    lowered = [tri for tri in tris if flat_at(tri, STAR_Y - DROP_M)]
    centre_of = star or lowered
    if not centre_of:
        raise SystemExit("no compass star found in %s" % NODE)
    verts = {i for tri in centre_of for i in tri}
    cx = sum(world[i][0] for i in verts) / len(verts)
    cz = sum(world[i][2] for i in verts) / len(verts)

    def near(tri):
        return all(math.hypot(world[i][0] - cx, world[i][2] - cz) < REACH_M for i in tri)

    def diagonal(tri):
        return any(abs(abs(world[i][0] - cx) - DIAG_TIP_M) < 2e-3 and abs(abs(world[i][2] - cz) - DIAG_TIP_M) < 2e-3
                   for i in tri)

    star = [tri for tri in star if near(tri)]
    todo = [tri for tri in star if diagonal(tri)]
    done = [tri for tri in lowered if near(tri) and diagonal(tri)]
    print("compass centre (%.4f, %.4f): %d star triangles at y %.3f, %d diagonal ones to lower, %d already at y %.3f"
          % (cx, cz, len(star), STAR_Y, len(todo), len(done), STAR_Y - DROP_M))
    if not todo:
        return 0
    move = {i for tri in todo for i in tri}
    others = {i for tri in tris if tri not in todo for i in tri}
    if move & others:
        raise SystemExit("diagonal-point vertices are shared with other triangles; not editing")
    if check:
        return 1
    for i in sorted(move):
        x, y, z = pos[i]
        struct.pack_into("<f", data, pos_at[i] + 4, y - DROP_M)
    open(path, "wb").write(bytes(data))
    print("lowered %d vertices of %d triangles by %.3f m" % (len(move), len(todo), DROP_M))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
