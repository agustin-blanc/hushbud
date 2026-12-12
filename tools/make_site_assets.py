#!/usr/bin/env python3
"""Images for the website (docs/assets), drawn from the app icon.

Needs numpy, opencv-python and Pillow (see make_menubar_icons.py). Run from the
repository root:  python3 tools/make_site_assets.py
"""
from pathlib import Path
import shutil
import sys

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_menubar_icons as icons  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "docs/assets"


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    # The four menu bar states as large masks (used with CSS mask-image, so the
    # page can colour them for light and dark).
    names = {"MenuBarIdle": "state-idle", "MenuBarOn": "state-live",
             "MenuBarMuted": "state-muted", "MenuBarBroken": "state-offline"}
    for name, mask in icons.masks().items():
        alpha = Image.fromarray(mask).resize((256, 256), Image.LANCZOS)
        image = Image.new("RGBA", alpha.size, (0, 0, 0, 0))
        image.putalpha(alpha)
        image.save(OUT / f"{names[name]}.png", optimize=True)
    app = Image.open(ROOT / "Assets/AppIcon-1024.png").convert("RGBA")
    for size, name in ((512, "icon-512.png"), (180, "apple-touch-icon.png"), (64, "favicon-64.png")):
        app.resize((size, size), Image.LANCZOS).save(OUT / name, optimize=True)
    shutil.copy(ROOT / "store/social-preview-1280x640.png", OUT / "social-preview.png")
    print("Wrote", ", ".join(sorted(p.name for p in OUT.iterdir())))


if __name__ == "__main__":
    main()
