"""Builds AppIcon.appiconset (iOS/iPadOS 1024 light/dark/tinted + macOS sizes) from the Android launcher foreground.

Usage: python -I make_appiconset.py <foreground.xml> <appiconset_dir>
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).parent))
from render_launcher import color, load_shapes, render  # noqa: E402

OFF_WHITE = color("#F0EFEB")
LOGO_FRACTION = 0.66
MAC_SIZES = [16, 32, 128, 256, 512]


def mac_master(shapes, size=1024, ss=2):
    """macOS icon: rounded square (824 pt on a 1024 canvas) with a soft shadow, logo inside."""
    big = size * ss
    canvas = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    inset, side = 100 * ss, 824 * ss
    radius = 185 * ss

    shadow = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [inset, inset + 12 * ss, inset + side, inset + side + 12 * ss], radius=radius, fill=(0, 0, 0, 90))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(14 * ss)))

    tile = render(shapes, OFF_WHITE, LOGO_FRACTION, size=side, supersample=2)
    mask = Image.new("L", (side, side), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, side - 1, side - 1], radius=radius, fill=255)
    layer = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    layer.paste(tile, (inset, inset), mask)
    canvas = Image.alpha_composite(canvas, layer)
    return canvas.resize((size, size), Image.LANCZOS)


def main():
    shapes = load_shapes(sys.argv[1])
    out = Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    images = []

    # iOS / iPadOS: the system masks the corners, so the images are full squares.
    light = render(shapes, OFF_WHITE, LOGO_FRACTION).convert("RGB")  # no alpha for the App Store
    light.save(out / "AppIcon-1024.png")
    dark = render(shapes, (0, 0, 0, 0), LOGO_FRACTION)  # transparent: the system draws the dark background
    dark.save(out / "AppIcon-1024-dark.png")
    tinted = render(shapes, (0, 0, 0, 255), LOGO_FRACTION).convert("L")  # grayscale, the system tints it
    tinted.save(out / "AppIcon-1024-tinted.png")

    base = {"idiom": "universal", "platform": "ios", "size": "1024x1024"}
    images.append({**base, "filename": "AppIcon-1024.png"})
    images.append({**base, "filename": "AppIcon-1024-dark.png",
                   "appearances": [{"appearance": "luminosity", "value": "dark"}]})
    images.append({**base, "filename": "AppIcon-1024-tinted.png",
                   "appearances": [{"appearance": "luminosity", "value": "tinted"}]})

    # macOS: the shape and margin are part of the image.
    master = mac_master(shapes)
    for pt in MAC_SIZES:
        for scale in (1, 2):
            px = pt * scale
            name = f"AppIcon-mac-{pt}@{scale}x.png"
            master.resize((px, px), Image.LANCZOS).save(out / name)
            images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{pt}x{pt}"})

    contents = {"images": images, "info": {"author": "xcode", "version": 1}}
    (out / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")
    print(len(images), "images written to", out)


if __name__ == "__main__":
    main()
