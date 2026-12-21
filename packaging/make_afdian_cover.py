# -*- coding: utf-8 -*-
"""生成爱发电主页封面图（800x400 / 1440x720）。"""
import os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ICON = os.path.join(ROOT, "assets", "icon.png")
OUT_DIR = os.path.join(ROOT, "assets")


def _font(size, bold=True):
    for p in ((r"C:\Windows\Fonts\msyhbd.ttc" if bold else r"C:\Windows\Fonts\msyh.ttc"),
              r"C:\Windows\Fonts\msyh.ttc",
              r"C:\Windows\Fonts\simhei.ttf"):
        if os.path.isfile(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def _lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def make(w, h):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    for y in range(h):
        for x in range(w):
            t = (x / max(1, w - 1)) * 0.55 + (y / max(1, h - 1)) * 0.45
            c = _lerp((30, 23, 56), (58, 42, 107), t)
            px[x, y] = (c[0], c[1], c[2], 255)

    # 右上柔光
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([int(w * 0.55), -int(h * 0.5), int(w * 1.25), int(h * 0.75)],
                                 fill=(124, 92, 240, 90))
    glow = glow.filter(ImageFilter.GaussianBlur(int(w * 0.08)))
    img = Image.alpha_composite(img, glow)

    d = ImageDraw.Draw(img)
    # 图标
    icon = Image.open(ICON).convert("RGBA")
    isz = int(h * 0.56)
    icon = icon.resize((isz, isz), Image.LANCZOS)
    ix, iy = int(w * 0.075), (h - isz) // 2
    img.alpha_composite(icon, (ix, iy))

    # 文字
    tx = ix + isz + int(w * 0.045)
    title_f = _font(int(h * 0.15), bold=True)
    sub_f = _font(int(h * 0.085), bold=False)
    tag_f = _font(int(h * 0.052), bold=False)

    d.text((tx, int(h * 0.24)), "Tonalume", font=title_f, fill=(255, 255, 255, 255))
    d.text((tx, int(h * 0.42)), "玻璃音匣", font=sub_f, fill=(196, 178, 255, 255))
    d.text((tx, int(h * 0.60)), "看得见声音、摸得着质感的本地 HiFi 音乐播放器",
           font=tag_f, fill=(210, 210, 230, 230))
    d.text((tx, int(h * 0.75)), "github.com/caicaiccniao/Tonalume",
           font=tag_f, fill=(150, 150, 180, 220))
    return img.convert("RGB")


def main():
    for w, h in ((800, 400), (1440, 720), (1440, 360)):
        p = os.path.join(OUT_DIR, "afdian_cover_%dx%d.png" % (w, h))
        make(w, h).save(p)
        print("saved", p, os.path.getsize(p), "bytes")


if __name__ == "__main__":
    main()
