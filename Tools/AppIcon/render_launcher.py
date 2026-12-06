"""Renders the Android adaptive launcher icon (ic_launcher_foreground.xml) as square app icons.

Usage: python -I render_launcher.py <foreground.xml> <out_dir>
"""
import math
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageDraw

ANDROID = "{http://schemas.android.com/apk/res/android}"
TOKEN = re.compile(r"[MmLlHhVvCcAaZz]|-?\d*\.?\d+(?:[eE][-+]?\d+)?")


def parse_path(d):
    """Returns a list of subpaths, each a list of (x, y) points (curves and arcs flattened)."""
    tokens = TOKEN.findall(d)
    i, cmd = 0, None
    x = y = sx = sy = 0.0
    subpaths, current = [], []

    def num():
        nonlocal i
        v = float(tokens[i])
        i += 1
        return v

    while i < len(tokens):
        if tokens[i].isalpha():
            cmd = tokens[i]
            i += 1
        rel = cmd.islower()
        c = cmd.upper()
        if c == "Z":
            if current:
                subpaths.append(current)
            current = []
            x, y = sx, sy
            continue
        if c == "M":
            nx, ny = num(), num()
            if rel:
                nx, ny = x + nx, y + ny
            if current:
                subpaths.append(current)
            x, y, sx, sy = nx, ny, nx, ny
            current = [(x, y)]
            cmd = "l" if rel else "L"  # extra pairs after M are line-tos
        elif c == "L":
            nx, ny = num(), num()
            x, y = (x + nx, y + ny) if rel else (nx, ny)
            current.append((x, y))
        elif c == "H":
            nx = num()
            x = x + nx if rel else nx
            current.append((x, y))
        elif c == "V":
            ny = num()
            y = y + ny if rel else ny
            current.append((x, y))
        elif c == "C":
            pts = [num() for _ in range(6)]
            if rel:
                pts = [p + (x if k % 2 == 0 else y) for k, p in enumerate(pts)]
            x1, y1, x2, y2, ex, ey = pts
            for s in range(1, 25):
                t = s / 24
                mt = 1 - t
                current.append((
                    mt**3 * x + 3 * mt**2 * t * x1 + 3 * mt * t**2 * x2 + t**3 * ex,
                    mt**3 * y + 3 * mt**2 * t * y1 + 3 * mt * t**2 * y2 + t**3 * ey,
                ))
            x, y = ex, ey
        elif c == "A":
            rx, ry, rot, large, sweep, ex, ey = (num() for _ in range(7))
            if rel:
                ex, ey = x + ex, y + ey
            current.extend(arc_points(x, y, rx, ry, rot, int(large), int(sweep), ex, ey))
            x, y = ex, ey
        else:
            raise ValueError(f"unsupported command {cmd}")
    if current:
        subpaths.append(current)
    return subpaths


def arc_points(x1, y1, rx, ry, rot, large, sweep, x2, y2, steps=32):
    # SVG arc endpoint to center parameterization (rotation is 0 in this icon).
    phi = math.radians(rot)
    cos_p, sin_p = math.cos(phi), math.sin(phi)
    dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
    x1p = cos_p * dx + sin_p * dy
    y1p = -sin_p * dx + cos_p * dy
    lam = (x1p**2) / rx**2 + (y1p**2) / ry**2
    if lam > 1:
        rx, ry = rx * math.sqrt(lam), ry * math.sqrt(lam)
    num_ = rx**2 * ry**2 - rx**2 * y1p**2 - ry**2 * x1p**2
    den = rx**2 * y1p**2 + ry**2 * x1p**2
    coef = math.sqrt(max(0, num_ / den)) * (-1 if large == sweep else 1)
    cxp, cyp = coef * rx * y1p / ry, -coef * ry * x1p / rx
    cx = cos_p * cxp - sin_p * cyp + (x1 + x2) / 2
    cy = sin_p * cxp + cos_p * cyp + (y1 + y2) / 2
    a1 = math.atan2((y1p - cyp) / ry, (x1p - cxp) / rx)
    a2 = math.atan2((-y1p - cyp) / ry, (-x1p - cxp) / rx)
    delta = a2 - a1
    if sweep and delta < 0:
        delta += 2 * math.pi
    if not sweep and delta > 0:
        delta -= 2 * math.pi
    pts = []
    for s in range(1, steps + 1):
        a = a1 + delta * s / steps
        px, py = rx * math.cos(a), ry * math.sin(a)
        pts.append((cos_p * px - sin_p * py + cx, sin_p * px + cos_p * py + cy))
    return pts


def color(hex_):
    hex_ = hex_.lstrip("#")
    return tuple(int(hex_[k:k + 2], 16) for k in (0, 2, 4)) + (255,)


def load_shapes(xml_path):
    """Top-level <path> elements as (subpaths, fill, stroke, stroke_width). Skips clip groups (hairlines)."""
    root = ET.parse(xml_path).getroot()
    shapes = []
    for el in root:
        if el.tag != "path":
            continue
        shapes.append((
            parse_path(el.get(ANDROID + "pathData")),
            el.get(ANDROID + "fillColor"),
            el.get(ANDROID + "strokeColor"),
            float(el.get(ANDROID + "strokeWidth", "0")),
        ))
    return shapes


def draw_shapes(draw, shapes, transform, scale, fill_override=None):
    for subpaths, fill, stroke, stroke_w in shapes:
        pts = [[transform(p) for p in sp] for sp in subpaths]
        if stroke and stroke_w:
            # Centered stroke on a closed shape: paint the stroke first as a thick outline.
            w = max(1, round(stroke_w * scale))
            stroke_color = fill_override or color(stroke)
            for sp in pts:
                draw.line(sp + [sp[0]], fill=stroke_color, width=w, joint="curve")
                r = w / 2
                for px, py in sp:
                    draw.ellipse([px - r, py - r, px + r, py + r], fill=stroke_color)
        if fill:
            fill_color = color(fill)
            if fill_override and fill.upper() != "#FFCB20":
                fill_color = fill_override
            for sp in pts:
                draw.polygon(sp, fill=fill_color)


def logo_bounds(shapes):
    xs, ys = [], []
    for subpaths, _, _, sw in shapes:
        for sp in subpaths:
            for x, y in sp:
                xs += [x - sw / 2, x + sw / 2]
                ys += [y - sw / 2, y + sw / 2]
    return min(xs), min(ys), max(xs), max(ys)


def render(shapes, background, logo_fraction, size=1024, supersample=4, fill_override=None):
    big = size * supersample
    im = Image.new("RGBA", (big, big), background)
    x0, y0, x1, y1 = logo_bounds(shapes)
    scale = big * logo_fraction / (x1 - x0)
    ox = (big - (x1 - x0) * scale) / 2 - x0 * scale
    oy = (big - (y1 - y0) * scale) / 2 - y0 * scale
    draw_shapes(ImageDraw.Draw(im), shapes, lambda p: (ox + p[0] * scale, oy + p[1] * scale), scale, fill_override)
    return im.resize((size, size), Image.LANCZOS)


def sheet(images, path):
    tile = 300
    out = Image.new("RGBA", (tile * len(images) + 40 * (len(images) + 1), tile + 80), (242, 242, 247, 255))
    mask = Image.new("L", (tile, tile), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, tile - 1, tile - 1], radius=67, fill=255)
    for k, im in enumerate(images):
        out.paste(im.resize((tile, tile), Image.LANCZOS), (40 + k * (tile + 40), 40), mask)
    out.save(path)


if __name__ == "__main__":
    shapes = load_shapes(sys.argv[1])
    out = Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    options = {
        "a-offwhite": (color("#F0EFEB"), 0.66),
        "b-black": ((0, 0, 0, 255), 0.66),
        "c-yellow": (color("#FFCB20"), 0.66),
    }
    images = []
    for name, (bg, frac) in options.items():
        im = render(shapes, bg, frac)
        im.save(out / f"{name}.png")
        images.append(im)
    sheet(images, out / "launcher-options-sheet.png")
    print("bounds", [round(v) for v in logo_bounds(shapes)])
