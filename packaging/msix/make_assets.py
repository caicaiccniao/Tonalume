# -*- coding: utf-8 -*-
"""生成 MSIX 所需的图标资源（从 assets/icon.png 派生）。"""
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ICON = os.path.join(ROOT, "assets", "icon.png")
OUT = os.path.join(HERE, "layout", "Assets")
os.makedirs(OUT, exist_ok=True)


def load_master():
    im = Image.open(ICON).convert("RGBA")
    # 统一到 1024 主图，保证各尺寸资源清晰
    return im.resize((1024, 1024), Image.LANCZOS)


def bg(size, top=(26, 28, 40), bottom=(44, 34, 70)):
    """生成暗色渐变背景（与 App 主题一致）。"""
    w, h = size
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    for y in range(h):
        t = y / max(1, h - 1)
        r = int(top[0] + (bottom[0] - top[0]) * t)
        g = int(top[1] + (bottom[1] - top[1]) * t)
        b = int(top[2] + (bottom[2] - top[2]) * t)
        for x in range(w):
            px[x, y] = (r, g, b, 255)
    # 圆角遮罩
    mask = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(mask)
    rad = int(min(w, h) * 0.22)
    d.rounded_rectangle([0, 0, w - 1, h - 1], radius=rad, fill=255)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out


def logo(master, w, h):
    # 横向 tile：左侧图标 + 右侧文字感装饰（简单用图标居中偏左 + 大留白）
    base = bg((w, h))
    hh = int(min(h * 0.72, w * 0.72))
    ic = master.resize((hh, hh), Image.LANCZOS)
    base.alpha_composite(ic, ((w - hh) // 2, (h - hh) // 2))
    return base


def square_logo(master, size):
    base = bg((size, size))
    s = int(size * 0.68)
    ic = master.resize((s, s), Image.LANCZOS)
    base.alpha_composite(ic, ((size - s) // 2, (size - s) // 2))
    return base


def main():
    master = load_master()
    for scale in (1, 2):
        sfx = "" if scale == 1 else f".scale-{scale * 100}"
        square_logo(master, 44 * scale).save(os.path.join(OUT, f"Square44x44Logo{sfx}.png"))
        square_logo(master, 150 * scale).save(os.path.join(OUT, f"Square150x150Logo{sfx}.png"))
        square_logo(master, 310 * scale).save(os.path.join(OUT, f"Square310x310Logo{sfx}.png"))
        logo(master, 310 * scale, 150 * scale).save(os.path.join(OUT, f"Wide310x150Logo{sfx}.png"))
        square_logo(master, 50 * scale).save(os.path.join(OUT, f"StoreLogo{sfx}.png"))
    # 目标尺寸图标（optional，但推荐）
    master.resize((256, 256), Image.LANCZOS).save(os.path.join(OUT, "Square44x44Logo.targetsize-256.png"))
    print("assets written to", OUT)
    for f in sorted(os.listdir(OUT)):
        print(" ", f)


if __name__ == "__main__":
    main()
