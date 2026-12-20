# -*- coding: utf-8 -*-
"""生成 Tonalume · 玻璃音匣 应用图标。

设计：玻璃质感的圆角方块 + 内发光；中央 5 根从青(#6FE3FF)到紫(#A78BFA)再到近白的光柱，
象征「音色 + 光」。输出 1024 主图 + 256 运行图 + 多尺寸 .ico。
"""
import os
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SIZE = 1024
RADIUS = 226


def _lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def _squircle_mask(size, radius):
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    return m


def _diag_gradient(size, tl, br):
    img = Image.new("RGBA", (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * (size - 1))
            c = _lerp(tl, br, t)
            px[x, y] = (c[0], c[1], c[2], 255)
    return img


def _bar_gradient(w, h):
    img = Image.new("RGBA", (w, h))
    px = img.load()
    top = (244, 242, 255)
    mid = (167, 139, 250)
    bot = (111, 227, 255)
    for y in range(h):
        t = y / max(1, h - 1)
        if t < 0.5:
            c = _lerp(mid, top, (t / 0.5))
        else:
            c = _lerp(bot, mid, ((t - 0.5) / 0.5))
        for x in range(w):
            px[x, y] = (c[0], c[1], c[2], 255)
    return img


def build():
    base = _diag_gradient(SIZE, (53, 39, 94), (24, 18, 48))

    # 右上角柔光
    glow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([SIZE * 0.45, -SIZE * 0.3, SIZE * 1.25, SIZE * 0.5], fill=(124, 92, 240, 90))
    gd.ellipse([SIZE * 0.55, SIZE * 0.5, SIZE * 1.2, SIZE * 1.1], fill=(64, 46, 160, 80))
    glow = glow.filter(ImageFilter.GaussianBlur(120))
    base = Image.alpha_composite(base, glow)

    # 光柱（均衡器频谱）
    fracs = [0.56, 0.88, 1.0, 0.72, 0.44]
    n = len(fracs)
    bar_w = 96
    gap = 52
    total_w = n * bar_w + (n - 1) * gap
    x0 = (SIZE - total_w) // 2
    max_h = 540
    y_base = (SIZE + max_h) // 2

    bars = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bars)
    positions = []
    for i, f in enumerate(fracs):
        h = int(max_h * f)
        x = x0 + i * (bar_w + gap)
        y = y_base - h
        positions.append((x, y, bar_w, h))
        bd.rounded_rectangle([x, y, x + bar_w, y + h], radius=bar_w // 2,
                             fill=(167, 139, 250, 255))

    # 光晕
    halo = bars.filter(ImageFilter.GaussianBlur(36))
    base = Image.alpha_composite(base, halo)

    # 实心渐变光柱
    for (x, y, w, h) in positions:
        g = _bar_gradient(w, h)
        gmask = Image.new("L", (w, h), 0)
        ImageDraw.Draw(gmask).rounded_rectangle([0, 0, w - 1, h - 1], radius=w // 2, fill=255)
        base.paste(g, (x, y), gmask)

    # 玻璃顶部高光
    hl = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hl)
    hd.polygon([(0, 0), (SIZE, 0), (SIZE, int(SIZE * 0.55)), (0, int(SIZE * 0.28))],
               fill=(255, 255, 255, 22))
    hl = hl.filter(ImageFilter.GaussianBlur(60))
    base = Image.alpha_composite(base, hl)

    # 玻璃描边
    edge = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle([0, 0, SIZE - 1, SIZE - 1], radius=RADIUS,
                                           outline=(255, 255, 255, 46), width=14)
    base = Image.alpha_composite(base, edge)

    # 圆角遮罩
    mask = _squircle_mask(SIZE, RADIUS)
    out = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    out.paste(base, (0, 0), mask)
    return out


def main():
    master = build()
    assets_dir = os.path.join(ROOT, "assets")
    ui_dir = os.path.join(ROOT, "ui")
    for d in (assets_dir, ui_dir):
        os.makedirs(d, exist_ok=True)

    master.save(os.path.join(assets_dir, "icon.png"))
    master.resize((256, 256), Image.LANCZOS).save(os.path.join(ui_dir, "icon.png"))

    ico_sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    master.save(os.path.join(assets_dir, "icon.ico"), sizes=ico_sizes)
    master.resize((256, 256), Image.LANCZOS).save(os.path.join(ui_dir, "icon.ico"), sizes=ico_sizes)

    print("icon written:")
    for p in (os.path.join(assets_dir, "icon.png"), os.path.join(ui_dir, "icon.png"),
              os.path.join(assets_dir, "icon.ico"), os.path.join(ui_dir, "icon.ico")):
        print("  ", p, os.path.getsize(p), "bytes")


if __name__ == "__main__":
    main()
