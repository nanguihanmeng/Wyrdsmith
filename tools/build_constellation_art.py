"""Build the original constellation sprites. Run with Python 3 from any directory."""

from math import cos, exp, pi, sin
from pathlib import Path
from struct import pack
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

BANK = "rf_constellation"
CELL = 64
ATLAS = 512
BOUNDS = (0, 0, 40, 40)
THREAD_FRAMES = 32
CLIPS = {"gem": 1, "spark": 1, "thread": THREAD_FRAMES}


def star(x, y, gem):
    # The silhouette alternates short shoulders and long points.
    # Four asymmetric facets make each gem legible even with a pale tint.
    ax, ay = abs(x), abs(y)
    point_x, point_y, shoulder = (17, 21, 6.5) if gem else (17, 22, 4.2)
    boundary = min(
        ay / point_y + ax * (1 / shoulder - 1 / point_y),
        ax / point_x + ay * (1 / shoulder - 1 / point_x),
    )
    edge = min(1, max(0, (1 - boundary) * shoulder + 0.5))
    glow = 0.42 * exp(-((x / 14) ** 2 + (y / 14) ** 2) * 1.70)
    facet = 1.0 if x * y <= 0 else (0.67 if x > 0 else 0.48)
    if gem:
        facet += (1 - facet) * 0.85 * exp(-(x * x + y * y) / 29)
    else:
        facet = 0.93
    alpha = edge + (1 - edge) * glow
    light = edge * facet + (1 - edge) * glow * 0.9
    return round(255 * light), round(255 * alpha)


def thread(x, y, frame):
    angle = frame * pi / THREAD_FRAMES
    along = abs(x * cos(angle) + y * sin(angle))
    across = abs(y * cos(angle) - x * sin(angle))
    # Leave a little air between the line and each jewel.
    length = CELL * 0.4
    taper = min(1, max(0, (length - along) / 5))
    glow = taper * exp(-0.9 * across * across) * (0.48 + 0.43 * along / length)
    component = round(255 * glow)
    return component, component


def atlas_pixels():
    pixels = [(0, 0)] * (ATLAS * ATLAS)
    clips = [("gem", 0), ("spark", 0)] + [("thread", i) for i in range(THREAD_FRAMES)]
    for index, (clip, frame) in enumerate(clips):
        left = index % (ATLAS // CELL) * CELL
        top = index // (ATLAS // CELL) * CELL
        for y in range(CELL):
            for x in range(CELL):
                sx, sy = x + 0.5 - CELL / 2, y + 0.5 - CELL / 2
                pixel = thread(sx, sy, frame) if clip == "thread" else star(sx, sy, clip == "gem")
                pixels[(top + y) * ATLAS + left + x] = pixel
    return pixels


def nearest_indices(values, palette, bits):
    return sum(
        min(range(len(palette)), key=lambda i: abs(value - palette[i])) << (index * bits)
        for index, value in enumerate(values)
    )


def gray_565(value):
    red_blue = round(value * 31 / 255)
    green = round(value * 63 / 255)
    word = (red_blue << 11) | (green << 5) | red_blue
    expanded = (2 * red_blue * 255 / 31 + green * 255 / 63) / 3
    return word, expanded


def bc3_block(pixels):
    """Encode one block of premultiplied grayscale art for the KTEX atlas."""
    lights, alphas = zip(*pixels)
    high, low = max(alphas), min(alphas)
    alpha_palette = [high, low] + [((7 - i) * high + i * low) / 7 for i in range(1, 7)]
    alpha_bits = nearest_indices(alphas, alpha_palette, 3)
    bright, bright_gray = gray_565(max(lights))
    dark, dark_gray = gray_565(min(lights))
    light_palette = [bright_gray, dark_gray, (2 * bright_gray + dark_gray) / 3, (bright_gray + 2 * dark_gray) / 3]
    light_bits = nearest_indices(lights, light_palette, 2)
    return pack("<BB", high, low) + alpha_bits.to_bytes(6, "little") + pack("<HHI", bright, dark, light_bits)


def ktex(pixels):
    width = ATLAS
    headers, payloads = [], []
    while True:
        blocks = bytearray()
        for y in range(0, width, 4):
            for x in range(0, width, 4):
                # KTEX rows are bottom-up and the last small mip is block padded.
                block = [
                    pixels[(width - 1 - min(y + dy, width - 1)) * width + min(x + dx, width - 1)]
                    for dy in range(4)
                    for dx in range(4)
                ]
                blocks.extend(bc3_block(block))
        headers.append(pack("<HHHI", width, width, ((width + 3) // 4) * 16, len(blocks)))
        payloads.append(blocks)
        if width == 1:
            break
        pixels = [
            tuple(sum(pixels[(y + dy) * width + x + dx][channel] for dy in range(2) for dx in range(2)) // 4
                  for channel in range(2))
            for y in range(0, width, 2)
            for x in range(0, width, 2)
        ]
        width //= 2
    flags = (0xfffd8220 & ~(31 << 13)) | (len(headers) << 13)
    return b"KTEX" + pack("<I", flags) + b"".join(headers) + b"".join(payloads)


def name_id(name):
    value = 0
    for byte in name.encode("ascii"):
        value = (byte + value * 65599) & 0xffffffff
    return value


def name_bytes(name):
    data = name.encode("ascii")
    return pack("<I", len(data)) + data


def name_table(*names):
    return pack("<I", len(names)) + b"".join(pack("<I", name_id(name)) + name_bytes(name) for name in names)


def animation():
    symbol = name_id("shard")
    frames = sum(CLIPS.values())
    anim = bytearray(b"ANIM" + pack("<5I", 4, frames, frames, 0, len(CLIPS)))
    build = bytearray(b"BILD" + pack("<3I", 6, 1, frames) + name_bytes(BANK) + pack("<I", 1))
    build.extend(name_bytes("atlas-0.tex") + pack("<II", symbol, frames))
    vertices = bytearray()
    index = 0
    for clip, length in CLIPS.items():
        anim.extend(name_bytes(clip) + pack("<BIfI", 255, name_id(BANK), 30, length))
        for _ in range(length):
            anim.extend(pack("<4f2I", *BOUNDS, 0, 1))
            anim.extend(pack("<3I7f", symbol, index, symbol, 1, 0, 0, 1, 0, 0, -5))
            build.extend(pack("<2I4f2I", index, 1, *BOUNDS, index * 6, 6))
            u0 = (index % (ATLAS // CELL)) * CELL / ATLAS
            v0 = 1 - (index // (ATLAS // CELL)) * CELL / ATLAS
            u1, v1 = u0 + CELL / ATLAS, v0 - CELL / ATLAS
            for sx, sy, u, v in ((-1, -1, u0, v0), (1, -1, u1, v0), (-1, 1, u0, v1),
                                 (1, -1, u1, v0), (1, 1, u1, v1), (-1, 1, u0, v1)):
                vertices.extend(pack("<6f", sx * BOUNDS[2] / 2, sy * BOUNDS[3] / 2, 0, u, v, 0))
            index += 1
    build.extend(pack("<I", frames * 6) + vertices)
    return anim + name_table(BANK, "shard", *CLIPS), build + name_table("shard")


def main():
    target = Path(__file__).resolve().parents[1] / "wyrdsmith" / "anim" / f"{BANK}.zip"
    target.parent.mkdir(parents=True, exist_ok=True)
    anim, build = animation()
    with ZipFile(target, "w") as archive:
        for name, data in (("anim.bin", anim), ("build.bin", build), ("atlas-0.tex", ktex(atlas_pixels()))):
            archive.writestr(ZipInfo(name), data, compress_type=ZIP_DEFLATED)


if __name__ == "__main__":
    main()
