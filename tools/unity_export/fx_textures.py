"""生成第四批着色器用的三张自制贴图（SEN-C-460），进基础包：

- modules/avatar/shaders/crystal_env.png：水晶着色器的环境图（镜面球布局）。Unity 水晶材质的立方体环境贴图在快照里认不出是
  哪张，用它代替：上面天空（亮蓝到地平线白），下面地面（暖灰），斜上方一个柔和的亮斑。
- modules/avatar/shaders/wpo_noise.png：顶点飘动的噪声。Unity 那张（所有 WPO 材质共用）也认不出文件，换成可平铺的平滑噪声，
  只用 R 通道。
- modules/avatar/shaders/fx_dot.png：粒子特效的默认贴图（柔光点，RGB 和 A 都是由中心往外衰减），认不出 Unity 粒子材质的
  贴图时用；skin30 付费素材在仓库里的占位图也是它（convert.py 的 PrivateFiles）。

只用标准库，结果逐字节固定：python tools/unity_export/fx_textures.py <仓库根目录>
"""
import math
import random
import struct
import sys
import zlib
from pathlib import Path


def png(path: Path, w: int, h: int, rows) -> None:
    """rows：每行 w×3（RGB）或 w×4（RGBA）个 0..255。"""
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    kind = 6 if len(rows[0]) == w * 4 else 2
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, kind, 0, 0, 0)) + \
        chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(data)


def tga(path: Path, w: int, h: int, rows) -> None:
    """不压缩的 TGA（BGR 或 BGRA，左上角起），付费素材里 .tga 的占位图用（SEN-C-461）。rows 同 png()。"""
    n = 4 if len(rows[0]) == w * 4 else 3
    head = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, n * 8, (8 if n == 4 else 0) | 0x20)
    body = bytearray()
    for r in rows:
        for i in range(0, w * n, n):
            body += bytes((r[i + 2], r[i + 1], r[i])) + bytes(r[i + 3:i + n])
    path.write_bytes(head + bytes(body))


def env_color(d):
    """世界方向（y 朝上）的环境色，0..1 sRGB。"""
    x, y, z = d
    if y >= 0:
        t = y ** 0.6
        c = [0.93 + (0.55 - 0.93) * t, 0.95 + (0.75 - 0.95) * t, 0.98 + (0.98 - 0.98) * t]
    else:
        t = min(1.0, -y * 3.0)
        c = [0.93 + (0.55 - 0.93) * t, 0.92 + (0.50 - 0.92) * t, 0.88 + (0.42 - 0.88) * t]
    sun = (0.45, 0.75, 0.48)
    k = max(0.0, x * sun[0] + y * sun[1] + z * sun[2]) ** 24
    return [min(1.0, v + k * 0.9) for v in c]


def crystal_env(size=256):
    rows = []
    for j in range(size):
        row = []
        for i in range(size):
            u = (i + 0.5) / size * 2 - 1
            v = 1 - (j + 0.5) / size * 2
            r2 = u * u + v * v
            if r2 > 1.0:
                u, v = u / math.sqrt(r2), v / math.sqrt(r2)
                r2 = 1.0
            nz = math.sqrt(max(0.0, 1 - r2))
            # 视线 (0, 0, -1) 在法线 (u, v, nz) 上的反射
            d = (2 * nz * u, 2 * nz * v, 2 * nz * nz - 1)
            row += [round(c * 255) for c in env_color(d)]
        rows.append(row)
    return rows


def noise(size=256, cells=8, seed=460):
    rnd = random.Random(seed)
    grid = [[rnd.random() for _ in range(cells)] for _ in range(cells)]
    smooth = lambda t: t * t * (3 - 2 * t)
    rows = []
    for j in range(size):
        row = []
        for i in range(size):
            fx, fy = i / size * cells, j / size * cells
            x0, y0 = int(fx), int(fy)
            tx, ty = smooth(fx - x0), smooth(fy - y0)
            g = lambda a, b: grid[b % cells][a % cells]
            top = g(x0, y0) + (g(x0 + 1, y0) - g(x0, y0)) * tx
            bot = g(x0, y0 + 1) + (g(x0 + 1, y0 + 1) - g(x0, y0 + 1)) * tx
            n = round((top + (bot - top) * ty) * 255)
            row += [n, n, n]
        rows.append(row)
    return rows


def dot(size=64):
    rows = []
    for j in range(size):
        row = []
        for i in range(size):
            r = math.hypot((i + 0.5) / size * 2 - 1, (j + 0.5) / size * 2 - 1)
            v = round(max(0.0, 1.0 - r) ** 2 * 255)
            row += [v, v, v, v]
        rows.append(row)
    return rows


def main(root: Path) -> None:
    out = root / "modules/avatar/shaders"
    png(out / "crystal_env.png", 256, 256, crystal_env())
    png(out / "wpo_noise.png", 256, 256, noise())
    png(out / "fx_dot.png", 64, 64, dot())


if __name__ == "__main__":
    main(Path(sys.argv[1] if len(sys.argv) > 1 else "."))
