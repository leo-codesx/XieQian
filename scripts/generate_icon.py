"""Generate the XieQian application icon (V1.2.8 · Ink Jade & Gold).

A deep ink-jade rounded plate with a warm gold rim, a luminous four-point
"签" sparkle and one companion sparkle, plus a small cinnabar seal dot.
Rendered at 2x and downsampled with Lanczos for clean antialiased edges.
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ICON_PATH = ROOT / "assets" / "app.ico"
UI_ICON_PATH = ROOT / "ui" / "assets" / "app-icon-512.png"

SIZES = (16, 32, 48, 64, 128, 256)
MASTER_SIZE = 1024
SUPERSAMPLE = 2
CANVAS = MASTER_SIZE * SUPERSAMPLE

INK_TOP = (0x0B, 0x21, 0x1F)
INK_BOTTOM = (0x17, 0x44, 0x3D)
JADE = (0x3F, 0xB3, 0x9B)
GOLD = (0xF2, 0xD0, 0x8C)
GOLD_DEEP = (0xC0, 0x8F, 0x4B)
CINNABAR = (0xBD, 0x47, 0x36)
PLATE_RADIUS_RATIO = 0.235


def lerp(start, end, amount):
    return tuple(round(a + (b - a) * amount) for a, b in zip(start, end))


def diagonal_gradient(size, top, bottom, jade):
    """Radial-ish aurora gradient: ink base + jade glow from lower-left."""
    image = Image.new("RGB", (size, size))
    pixels = image.load()
    for y in range(size):
        for x in range(size):
            nx = x / max(1, size - 1)
            ny = y / max(1, size - 1)
            base = lerp(top, bottom, ny * 0.85 + nx * 0.15)
            glow = max(0.0, 1.0 - math.hypot(nx - 0.18, ny - 0.82) / 0.78) ** 2
            pixels[x, y] = lerp(base, jade, glow * 0.32)
    return image


def sparkle_mask(size, center, horizontal, vertical, points=240):
    mask = Image.new("L", (size, size), 0)
    outline = []
    for step in range(points):
        angle = 2 * math.pi * step / points
        outline.append((
            center[0] + horizontal * math.cos(angle) ** 3,
            center[1] + vertical * math.sin(angle) ** 3,
        ))
    ImageDraw.Draw(mask).polygon(outline, fill=255)
    return mask


def filled(mask, gradient, alpha=255):
    layer = gradient.convert("RGBA")
    layer.putalpha(mask.point(lambda value: value * alpha // 255))
    return layer


def rounded_mask(size, radius_ratio=PLATE_RADIUS_RATIO):
    mask = Image.new("L", (size, size), 0)
    radius = round(size * radius_ratio)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    return mask


def build_master():
    size = CANVAS
    center = size / 2
    plate = diagonal_gradient(size, INK_TOP, INK_BOTTOM, JADE).convert("RGBA")
    plate.putalpha(rounded_mask(size))

    # 内侧金线：距离边缘约 5%
    inset = round(size * 0.052)
    radius = round(size * PLATE_RADIUS_RATIO) - inset
    gold_layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gold_draw = ImageDraw.Draw(gold_layer)
    gold_draw.rounded_rectangle(
        [inset, inset, size - 1 - inset, size - 1 - inset],
        radius=max(1, radius),
        outline=GOLD_DEEP + (190,),
        width=max(3, round(size * 0.006)),
    )
    # 四角细金点
    for (cx, cy) in ((0.18, 0.18), (0.82, 0.18), (0.18, 0.82), (0.82, 0.82)):
        r = max(2, round(size * 0.009))
        gold_draw.ellipse([cx * size - r, cy * size - r, cx * size + r, cy * size + r],
                          fill=GOLD + (210,))
    plate.alpha_composite(gold_layer)

    # 主光晕
    halo = sparkle_mask(size, (center, center), 0.245 * size, 0.305 * size)
    halo = halo.filter(ImageFilter.GaussianBlur(0.050 * size))
    halo_gradient = Image.new("RGB", (size, size), GOLD)
    plate.alpha_composite(filled(halo, halo_gradient, 80))

    # 香槟金 → 青玉的主星芒（用一张水平渐变作为填充）
    star_gradient = Image.new("RGB", (size, size), GOLD)
    draw = ImageDraw.Draw(star_gradient)
    for x in range(size):
        color = lerp(GOLD, JADE, max(0.0, min(1.0, (x / size - 0.18) / 0.64)))
        draw.line([(x, 0), (x, size - 1)], fill=color)

    star = sparkle_mask(size, (center, center), 0.205 * size, 0.255 * size)
    plate.alpha_composite(filled(star, star_gradient, 255))

    companion = sparkle_mask(size, (0.752 * size, 0.275 * size),
                             0.064 * size, 0.082 * size)
    plate.alpha_composite(filled(companion, star_gradient, 235))

    # 右下朱砂小印
    seal = round(size * 0.086)
    seal_box = [round(0.745 * size), round(0.700 * size),
                round(0.745 * size) + seal, round(0.700 * size) + seal]
    seal_layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    seal_draw = ImageDraw.Draw(seal_layer)
    seal_draw.rounded_rectangle(seal_box, radius=round(seal * 0.24),
                                fill=CINNABAR + (235,))
    seal_draw.rounded_rectangle([seal_box[0] + 5, seal_box[1] + 5,
                                 seal_box[2] - 5, seal_box[3] - 5],
                                radius=round(seal * 0.18),
                                outline=GOLD + (180,), width=max(2, round(size * 0.004)))
    plate.alpha_composite(seal_layer)

    return plate.resize((MASTER_SIZE, MASTER_SIZE), Image.Resampling.LANCZOS)


def main():
    master = build_master()

    UI_ICON_PATH.parent.mkdir(parents=True, exist_ok=True)
    master.resize((512, 512), Image.Resampling.LANCZOS).save(UI_ICON_PATH)

    ICON_PATH.parent.mkdir(parents=True, exist_ok=True)
    # 32-bit BMP entries keep the ICO compatible with rc.exe and Inno Setup.
    master.save(ICON_PATH, format="ICO", sizes=[(size, size) for size in SIZES],
                bitmap_format="bmp")

    print(f"wrote {ICON_PATH} ({ICON_PATH.stat().st_size} bytes)")
    print(f"wrote {UI_ICON_PATH} ({UI_ICON_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
