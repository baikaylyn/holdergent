#!/usr/bin/env python3
"""HolderGent 应用图标渲染器。

设计：深色玻璃底板（工作空间面板）+ 顶部三枚分类标签 + 3×3 图标网格，
左缘一枚青色药丸拉手（屏幕边小条的隐喻，也是这个 App 的独特入口）。

全部用几何绘制，1024 画布按 4 倍超采样再降采样，保证小尺寸边缘干净。
注意：PIL 的 ImageDraw 对 RGBA 填充是「覆盖」而非混合，所有半透明形状
都必须先画到独立图层再 alpha_composite，否则会变成实心白块。

用法：python3 tools/make_icon.py [输出目录，默认 assets]
产物：AppIcon-1024.png、AppIcon.iconset/、HolderGent.icns、AppIcon-preview.png
"""

import os
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter

SS = 4                      # 超采样倍数
SIZE = 1024                 # 最终边长
C = SIZE * SS               # 超采样画布边长

# ---- 取自 App 内实际配色 ----
BODY_TOP = (44, 50, 58)
BODY_BOTTOM = (12, 14, 18)
CARD_TOP = (38, 44, 52)
CARD_BOTTOM = (19, 23, 28)
TILE_TOP = (74, 82, 94)
TILE_BOTTOM = (54, 61, 71)
TEAL = (56, 205, 191)
TEAL_DEEP = (24, 148, 138)
ORANGE = (242, 100, 62)
ORANGE_DEEP = (193, 64, 37)


def s(v):
    """1024 设计尺寸 → 超采样像素"""
    return int(round(v * SS))


def vgradient(box, top, bottom, radius, gamma=0.85):
    """竖直渐变 + 圆角遮罩，返回 (图层, 左上角)"""
    x0, y0, x1, y1 = [s(v) for v in box]
    w, h = x1 - x0, y1 - y0
    strip = Image.new("RGB", (1, h))
    px = strip.load()
    for y in range(h):
        t = (y / max(1, h - 1)) ** gamma
        px[0, y] = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
    grad = strip.resize((w, h), Image.BILINEAR).convert("RGBA")

    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, h - 1], radius=s(radius), fill=255)
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    layer.paste(grad, (0, 0), mask)
    return layer, (x0, y0)


def overlay(canvas, painter):
    """在独立图层上画半透明形状，再整体合成（避免 PIL 覆盖式填充）"""
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    painter(ImageDraw.Draw(layer))
    canvas.alpha_composite(layer)


def rim(canvas, box, radius, alpha=30, width=1.6):
    """内侧一圈细边高光，模拟玻璃边缘反光"""
    x0, y0, x1, y1 = [s(v) for v in box]
    overlay(canvas, lambda d: d.rounded_rectangle(
        [x0, y0, x1, y1], radius=s(radius),
        outline=(255, 255, 255, alpha), width=max(1, s(width))))


def squircle_mask(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [s(inset), s(inset), size - s(inset) - 1, size - s(inset) - 1],
        radius=s(radius), fill=255)
    return mask


def blur_layer(canvas, painter, radius):
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    painter(ImageDraw.Draw(layer))
    canvas.alpha_composite(layer.filter(ImageFilter.GaussianBlur(s(radius))))


def build_icon():
    canvas = Image.new("RGBA", (C, C), (0, 0, 0, 0))

    # ---------- 底板投影 ----------
    blur_layer(canvas, lambda d: d.rounded_rectangle(
        [s(104), s(122), C - s(104), C - s(100)], radius=s(184), fill=(0, 0, 0, 115)), 28)

    # ---------- 底板 ----------
    body = Image.new("RGBA", (C, C), (0, 0, 0, 0))
    layer, pos = vgradient((100, 100, 924, 924), BODY_TOP, BODY_BOTTOM, 184)
    body.alpha_composite(layer, pos)
    blur_layer(body, lambda d: d.ellipse(
        [s(60), s(20), s(600), s(520)], fill=(*TEAL, 30)), 80)
    body.putalpha(Image.composite(body.getchannel("A"),
                                  Image.new("L", (C, C), 0),
                                  squircle_mask(C, 100, 184)))
    rim(body, (100, 100, 924, 924), 184, alpha=34, width=1.8)
    canvas.alpha_composite(body)

    # ---------- 面板卡片（略偏右上，像从左边拉出） ----------
    card_box = (196, 166, 900, 858)
    blur_layer(canvas, lambda d: d.rounded_rectangle(
        [s(196), s(180), s(900), s(872)], radius=s(72), fill=(0, 0, 0, 120)), 16)
    layer, pos = vgradient(card_box, CARD_TOP, CARD_BOTTOM, 72)
    canvas.alpha_composite(layer, pos)
    # 顶部一层很淡的玻璃高光，避免纯色塑料感
    sheen = Image.new("RGBA", (C, C), (0, 0, 0, 0))
    ImageDraw.Draw(sheen).rounded_rectangle(
        [s(196), s(166), s(900), s(470)], radius=s(72), fill=(255, 255, 255, 14))
    sheen = sheen.filter(ImageFilter.GaussianBlur(s(30)))
    mask = Image.new("L", (C, C), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [s(196), s(166), s(900), s(858)], radius=s(72), fill=255)
    sheen.putalpha(Image.composite(sheen.getchannel("A"), Image.new("L", (C, C), 0), mask))
    canvas.alpha_composite(sheen)
    rim(canvas, card_box, 72, alpha=38, width=1.5)

    # ---------- 顶部标签：选中一枚 + 两枚暗态 ----------
    tab_h, tab_y = 42, 212
    tabs = [(246, 338, True), (354, 428, False), (444, 518, False)]
    for x0, x1, active in tabs:
        if active:
            layer, pos = vgradient((x0, tab_y, x1, tab_y + tab_h), TEAL, TEAL_DEEP, 21)
            canvas.alpha_composite(layer, pos)
        else:
            overlay(canvas, lambda d, x0=x0, x1=x1: d.rounded_rectangle(
                [s(x0), s(tab_y), s(x1), s(tab_y + tab_h)],
                radius=s(21), fill=(255, 255, 255, 26)))

    # ---------- 图标网格 3×3 ----------
    tile, gap = 140, 46
    grid_w = 3 * tile + 2 * gap
    gx = 196 + (900 - 196 - grid_w) // 2
    gy = 300
    accents = {(0, 0): (TEAL, TEAL_DEEP), (2, 2): (ORANGE, ORANGE_DEEP)}
    for r in range(3):
        for c in range(3):
            x0 = gx + c * (tile + gap)
            y0 = gy + r * (tile + gap)
            palette = accents.get((r, c))
            if palette:
                layer, pos = vgradient((x0, y0, x0 + tile, y0 + tile),
                                       palette[0], palette[1], 32)
            else:
                layer, pos = vgradient((x0, y0, x0 + tile, y0 + tile),
                                       TILE_TOP, TILE_BOTTOM, 32)
            canvas.alpha_composite(layer, pos)
            # 格子顶部一道细高光，模仿玻璃卡片
            overlay(canvas, lambda d, x0=x0, y0=y0: d.rounded_rectangle(
                [s(x0 + 9), s(y0 + 7), s(x0 + tile - 9), s(y0 + 22)],
                radius=s(8), fill=(255, 255, 255, 18)))

    # ---------- 左缘药丸拉手 ----------
    handle_box = (150, 434, 212, 590)
    blur_layer(canvas, lambda d: d.rounded_rectangle(
        [s(150), s(446), s(212), s(602)], radius=s(31), fill=(0, 0, 0, 145)), 15)
    blur_layer(canvas, lambda d: d.rounded_rectangle(
        [s(140), s(424), s(222), s(600)], radius=s(41), fill=(*TEAL, 76)), 22)
    layer, pos = vgradient(handle_box, (96, 234, 220), TEAL_DEEP, 31)
    canvas.alpha_composite(layer, pos)
    rim(canvas, handle_box, 31, alpha=90, width=1.2)
    # 拉手上的三道抓痕，暗示「可以拉」
    overlay(canvas, lambda d: [d.rounded_rectangle(
        [s(175), s(y), s(187), s(y + 16)], radius=s(6), fill=(6, 66, 61, 90))
        for y in (464, 494, 524)])

    return canvas.resize((SIZE, SIZE), Image.LANCZOS)


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "assets"
    os.makedirs(out_dir, exist_ok=True)

    icon = build_icon()
    png = os.path.join(out_dir, "AppIcon-1024.png")
    icon.save(png)

    iconset = os.path.join(out_dir, "AppIcon.iconset")
    os.makedirs(iconset, exist_ok=True)
    for base in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = base * scale
            suffix = "@2x" if scale == 2 else ""
            icon.resize((px, px), Image.LANCZOS).save(
                os.path.join(iconset, f"icon_{base}x{base}{suffix}.png"))
    icns = os.path.join(out_dir, "HolderGent.icns")
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", icns], check=True)

    # 尺寸预览：检查 16 / 32 像素下是否还认得出
    tiles = [256, 128, 64, 32, 16]
    pad = 28
    preview = Image.new("RGBA",
                        (sum(tiles) + pad * (len(tiles) + 1), max(tiles) + pad * 2),
                        (24, 26, 30, 255))
    x = pad
    for t in tiles:
        preview.alpha_composite(icon.resize((t, t), Image.LANCZOS),
                                (x, (preview.height - t) // 2))
        x += t + pad
    preview.save(os.path.join(out_dir, "AppIcon-preview.png"))

    print("png ", png)
    print("icns", icns, os.path.getsize(icns), "bytes")
    print("prev", os.path.join(out_dir, "AppIcon-preview.png"))


if __name__ == "__main__":
    main()
