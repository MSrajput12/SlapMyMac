#!/usr/bin/env python3
"""Regenerates every image asset from the supplied logo.

The artwork is never redrawn, recoloured, cropped or stretched. The only change
is that the noisy backdrop outside the rounded-square outline is made fully
transparent; every pixel inside the outline keeps its original colour.

Usage: python3 scripts/make_assets.py   (needs Pillow)
"""
import json
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ORIGINAL = ROOT / "Resources/AppIcon/SlapMyMac-logo-original.png"
MASTER = ROOT / "Resources/AppIcon/SlapMyMac-icon-master.png"
ASSETS = ROOT / "Resources/Assets.xcassets"
INFO = {"author": "xcode", "version": 1}


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n")


def master_image():
    source = Image.open(ORIGINAL).convert("RGBA")
    alpha = source.getchannel("A")
    # The icon body is the opaque region connected to the centre.
    solid = alpha.point(lambda v: 255 if v >= 245 else 0)
    ImageDraw.floodfill(solid, (source.width // 2, source.height // 2), 128, thresh=0)
    body = solid.point(lambda v: 255 if v == 128 else 0)
    # Smooth the outline and keep a soft one-to-two pixel edge.
    edge = body.filter(ImageFilter.GaussianBlur(2.0)).point(
        lambda v: max(0, min(255, int((v - 128) * 2.4 + 128))))
    result = source.copy()
    result.putalpha(ImageChops.darker(alpha, edge))
    return result


def resized(image, size):
    # Premultiplied resampling avoids fringes around transparent edges.
    return image.convert("RGBa").resize((size, size), Image.LANCZOS).convert("RGBA")


def app_icon(master):
    folder = ASSETS / "AppIcon.appiconset"
    folder.mkdir(parents=True, exist_ok=True)
    images = []
    for points in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            pixels = points * scale
            name = f"icon_{points}x{points}@{scale}x.png"
            resized(master, pixels).save(folder / name)
            images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x",
                           "size": f"{points}x{points}"})
    write_json(folder / "Contents.json", {"images": images, "info": INFO})


def image_set(name, renderer, base, template=False):
    folder = ASSETS / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    images = []
    for scale in (1, 2):
        filename = f"{name}@{scale}x.png"
        renderer(base * scale).save(folder / filename)
        images.append({"filename": filename, "idiom": "universal", "scale": f"{scale}x"})
    data = {"images": images, "info": INFO}
    if template:
        data["properties"] = {"template-rendering-intent": "template"}
    write_json(folder / "Contents.json", data)


def symbol(active):
    """Monochrome menu bar glyph based on the logo's sound bars and impact rays."""
    def render(pixels):
        big = 18 * 16
        canvas = Image.new("L", (big, big), 0)
        draw = ImageDraw.Draw(canvas)
        u = big / 18
        level = 255 if active else 150
        for x, height in ((1.5, 3), (4.2, 7), (6.9, 12), (9.6, 7), (12.3, 3)):
            draw.rounded_rectangle(
                [x * u, (11 - height / 2) * u, (x + 1.6) * u, (11 + height / 2) * u],
                radius=0.8 * u, fill=level)
        if active:
            for start, end in (((11.6, 5.4), (11.6, 1.6)), ((13.6, 6.2), (16.4, 3.0)),
                               ((14.6, 8.2), (17.2, 7.4))):
                draw.line([start[0] * u, start[1] * u, end[0] * u, end[1] * u],
                          fill=255, width=int(1.4 * u))
        else:
            draw.line([2 * u, 17 * u, 16 * u, 3 * u], fill=255, width=int(1.5 * u))
        black = Image.new("RGBA", (pixels, pixels), (0, 0, 0, 0))
        black.putalpha(canvas.resize((pixels, pixels), Image.LANCZOS))
        return black
    return render


def main():
    master = master_image()
    master.save(MASTER)
    write_json(ASSETS / "Contents.json", {"info": INFO})
    app_icon(master)
    image_set("Logo", lambda p: resized(master, p), 256)
    image_set("MenuBarLogo", lambda p: resized(master, p), 18)
    image_set("MenuBarSymbolActive", symbol(True), 18, template=True)
    image_set("MenuBarSymbolInactive", symbol(False), 18, template=True)
    colours = [({"red": "0.455", "green": "0.220", "blue": "0.870", "alpha": "1.000"}, None),
               ({"red": "0.690", "green": "0.520", "blue": "1.000", "alpha": "1.000"}, "dark")]
    entries = []
    for components, appearance in colours:
        entry = {"idiom": "universal",
                 "color": {"color-space": "srgb", "components": components}}
        if appearance:
            entry["appearances"] = [{"appearance": "luminosity", "value": appearance}]
        entries.append(entry)
    write_json(ASSETS / "AccentColor.colorset/Contents.json", {"colors": entries, "info": INFO})


if __name__ == "__main__":
    main()
