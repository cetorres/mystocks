"""MyStocks app icon: green squircle with a white rising chart on axes.

Writes:
  <out>/MyStocks/Assets.xcassets/...             asset catalog with every macOS AppIcon size
  <out>/Design/AppIcon/MyStocks-icon.svg         full icon source
  <out>/Design/AppIcon/MyStocks-icon-small.svg   bolder drawing used for 16 and 32 px
  <out>/Design/AppIcon/MyStocks-icon-1024.png    full icon preview
  <out>/Design/AppIcon/layers/*.svg              unmasked background and glyph, for Icon Composer

Usage, from the project folder:
  pip install playwright && playwright install chromium
  python3 Design/AppIcon/make_icon.py .
Set CHROME=/path/to/chrome to render with an installed Chrome instead of Playwright's.
"""
import json
import os
import math
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
CANVAS, BODY = 1024, 824
ORIGIN = (CANVAS - BODY) / 2

TOP, BOTTOM = "#29B86B", "#0D734D"     # green gradient, same as the About tab placeholder


def squircle_path(n=5.0, steps=720):
    a = BODY / 2
    c = ORIGIN + a
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        x = c + a * math.copysign(abs(math.cos(t)) ** (2 / n), math.cos(t))
        y = c + a * math.copysign(abs(math.sin(t)) ** (2 / n), math.sin(t))
        pts.append(f"{x:.2f},{y:.2f}")
    return "M" + " L".join(pts) + " Z"


def glyph(small=False):
    """Axes plus a rising line. `small` is a bolder, simpler drawing for 16 and 32 px."""
    if small:
        axes = "M300,300 L300,712 L724,712"
        trend = "M392,600 L512,470 L584,546 L716,352"
        axis_width, line_width = 92, 104
    else:
        axes = "M318,316 L318,700 L710,700"
        trend = "M402,596 L500,484 L572,552 L700,374"
        axis_width, line_width = 48, 56
    return f"""
    <g fill="none" stroke="#fff" stroke-linecap="round" stroke-linejoin="round" filter="url(#glyphShadow)">
      <path d="{axes}" stroke-width="{axis_width}"/>
      <path d="{trend}" stroke-width="{line_width}"/>
    </g>"""


GLYPH_DEFS = """
    <filter id="glyphShadow" x="-20%" y="-20%" width="140%" height="140%">
      <feDropShadow dx="0" dy="6" stdDeviation="8" flood-color="#023322" flood-opacity="0.30"/>
    </filter>"""

BG_DEF = f"""
    <linearGradient id="bg" x1="0" y1="0" x2="0.35" y2="1">
      <stop offset="0" stop-color="{TOP}"/>
      <stop offset="1" stop-color="{BOTTOM}"/>
    </linearGradient>"""


def icon_svg(small=False):
    path = squircle_path()
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {CANVAS} {CANVAS}" width="{CANVAS}" height="{CANVAS}">
  <defs>{BG_DEF}{GLYPH_DEFS}
    <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#fff" stop-opacity="0.20"/>
      <stop offset="0.45" stop-color="#fff" stop-opacity="0"/>
    </linearGradient>
    <clipPath id="shape"><path d="{path}"/></clipPath>
    <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">
      <feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#000" flood-opacity="0.32"/>
    </filter>
  </defs>
  <path d="{path}" fill="url(#bg)" filter="url(#shadow)"/>
  <g clip-path="url(#shape)">
    <rect width="{CANVAS}" height="{CANVAS}" fill="url(#sheen)"/>
    {glyph(small)}
  </g>
  <path d="{path}" fill="none" stroke="#fff" stroke-opacity="0.10" stroke-width="2"/>
</svg>"""


def layer_background_svg():
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {CANVAS} {CANVAS}" width="{CANVAS}" height="{CANVAS}">
  <defs>{BG_DEF}</defs>
  <rect width="{CANVAS}" height="{CANVAS}" fill="url(#bg)"/>
</svg>"""


def layer_glyph_svg():
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {CANVAS} {CANVAS}" width="{CANVAS}" height="{CANVAS}">
  <defs>{GLYPH_DEFS}</defs>
  {glyph()}
</svg>"""


# macOS AppIcon slots: (point size, scale) -> pixel size
SLOTS = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]


def main():
    catalog = OUT / "MyStocks" / "Assets.xcassets"
    appiconset = catalog / "AppIcon.appiconset"
    design = OUT / "Design" / "AppIcon"
    layers = design / "layers"
    for folder in (appiconset, layers):
        folder.mkdir(parents=True, exist_ok=True)

    full, small = icon_svg(), icon_svg(small=True)
    (design / "MyStocks-icon.svg").write_text(full)
    (design / "MyStocks-icon-small.svg").write_text(small)
    (layers / "background.svg").write_text(layer_background_svg())
    (layers / "glyph.svg").write_text(layer_glyph_svg())

    images = []
    with sync_playwright() as p:
        chrome = os.environ.get("CHROME")
        browser = p.chromium.launch(executable_path=chrome) if chrome else p.chromium.launch()
        page = browser.new_page(device_scale_factor=1)

        def render(svg, size, dest):
            sized = svg.replace(f'width="{CANVAS}" height="{CANVAS}"', f'width="{size}" height="{size}"', 1)
            page.set_viewport_size({"width": size, "height": size})
            page.set_content(f'<html><body style="margin:0;background:transparent">{sized}</body></html>')
            page.screenshot(path=str(dest), omit_background=True, clip={"x": 0, "y": 0, "width": size, "height": size})

        for points, scale in SLOTS:
            pixels = points * scale
            name = f"icon_{points}x{points}{'@2x' if scale == 2 else ''}.png"
            render(small if pixels <= 32 else full, pixels, appiconset / name)
            images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{points}x{points}"})

        render(full, 1024, design / "MyStocks-icon-1024.png")
        render(layer_glyph_svg(), 1024, layers / "glyph-1024.png")
        render(layer_background_svg(), 1024, layers / "background-1024.png")
        browser.close()

    info = {"author": "xcode", "version": 1}
    (appiconset / "Contents.json").write_text(json.dumps({"images": images, "info": info}, indent=2) + "\n")
    (catalog / "Contents.json").write_text(json.dumps({"info": info}, indent=2) + "\n")
    print("done:", sorted(p.name for p in appiconset.iterdir()))


if __name__ == "__main__":
    main()
