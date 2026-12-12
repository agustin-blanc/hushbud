#!/usr/bin/env python3
"""Draws the menu bar icons (Assets/MenuBar*.png) from the app icon's glyph.

Needs Python 3 with numpy, opencv-python and Pillow:
    pip3 install numpy opencv-python pillow
Run from the repository root:
    python3 tools/make_menubar_icons.py

Four template images, 18 pt plus @2x (black on transparent; macOS tints them):
    MenuBarIdle    outline         Hushbud running, no Meet call
    MenuBarOn      filled          in a call, mic on
    MenuBarMuted   filled + "/"    in a call, muted
    MenuBarBroken  outline + x     not connected to Chrome
"""
import math
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
S = 2048  # Working size; downscaled at the end.


def glyph_from_app_icon() -> np.ndarray:
    """The white earbud of Assets/AppIcon-1024.png, centred on an S x S canvas."""
    icon = np.array(Image.open(ROOT / "Assets/AppIcon-1024.png").convert("RGBA"))
    mask = ((icon[..., 3] > 200) & (icon[..., :3].min(axis=2) > 215)).astype(np.uint8) * 255
    ys, xs = np.nonzero(mask)
    mask = mask[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    h = int(S * 0.86)
    w = int(mask.shape[1] * h / mask.shape[0])
    glyph = cv2.resize(mask, (w, h), interpolation=cv2.INTER_CUBIC)
    canvas = np.zeros((S, S), np.uint8)
    x0, y0 = (S - w) // 2, (S - h) // 2
    canvas[y0:y0 + h, x0:x0 + w] = glyph
    canvas = cv2.GaussianBlur(canvas, (0, 0), 3)
    return np.where(canvas > 127, 255, 0).astype(np.uint8), (x0, y0, x0 + w, y0 + h)


def line(image: Image.Image, p0, p1, width, value):
    draw = ImageDraw.Draw(image)
    draw.line([p0, p1], fill=value, width=int(width))
    for x, y in (p0, p1):
        draw.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2], fill=value)


def slash(base: np.ndarray, p0, p1, width=S * 0.075, gap=S * 0.05) -> np.ndarray:
    """A stroke over the shape, with a clear gap around it."""
    image = Image.fromarray(base).copy()
    line(image, p0, p1, width + 2 * gap, 0)
    line(image, p0, p1, width, 255)
    return np.array(image)


def masks() -> dict:
    """The four icon shapes as S x S masks, keyed by asset name."""
    filled, (x0, y0, x1, y1) = glyph_from_app_icon()

    # Outline: a uniform-width stroke along the inside of the glyph's edge.
    distance = cv2.distanceTransform((filled > 0).astype(np.uint8), cv2.DIST_L2, 5)
    outline = np.where((filled > 0) & (distance <= S * 0.065), 255, 0).astype(np.uint8)

    # Muted: a "/" through the centre at 135 degrees.
    cx, cy, half = (x0 + x1) / 2, (y0 + y1) / 2, S * 0.47
    angle = math.radians(135)
    dx, dy = math.cos(angle) * half, math.sin(angle) * half
    muted = slash(filled, (cx - dx, cy - dy), (cx + dx, cy + dy))

    # Not connected: the outline with a small x on the free side, left of the stem.
    broken = Image.fromarray(outline).copy()
    bx, by, k = x0 + S * 0.10, y1 - S * 0.16, S * 0.09
    line(broken, (bx - k, by - k), (bx + k, by + k), S * 0.07, 255)
    line(broken, (bx + k, by - k), (bx - k, by + k), S * 0.07, 255)
    broken = np.array(broken)

    return {"MenuBarIdle": outline, "MenuBarOn": filled, "MenuBarMuted": muted, "MenuBarBroken": broken}


def main():
    for name, mask in masks().items():
        for size, suffix in ((18, ""), (36, "@2x")):
            alpha = Image.fromarray(mask).resize((size, size), Image.LANCZOS)
            image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
            image.putalpha(alpha)
            image.save(ROOT / f"Assets/{name}{suffix}.png")
    print("Wrote Assets/MenuBar{Idle,On,Muted,Broken}{,@2x}.png")


if __name__ == "__main__":
    main()
