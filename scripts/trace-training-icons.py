"""Trace the six glyphs in shared/icons/training/reference.png.

Requires Pillow, numpy, and opencv-python. Run from any directory with:
    python3 scripts/trace-training-icons.py

The SVG and Android VectorDrawable paths share the same normalized 256-unit
coordinates. Backgrounds become transparent; nested contours preserve holes.
"""

from pathlib import Path
import xml.etree.ElementTree as ET

import cv2
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "shared/icons/training"
DRAWABLES = ROOT / "android/core/designsystem/src/main/res/drawable"
ANDROID = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID)


def trace(mask):
    ys, xs = np.where(mask)
    mask = mask[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    height, width = mask.shape
    ratio = 216 / max(width, height)
    width, height = round(width * ratio), round(height * ratio)
    scaled = cv2.resize(mask.astype(np.uint8) * 255, (width, height), interpolation=cv2.INTER_AREA)
    canvas = np.zeros((256, 256), dtype=np.uint8)
    x, y = (256 - width) // 2, (256 - height) // 2
    canvas[y:y + height, x:x + width] = (scaled > 127) * 255
    contours, _ = cv2.findContours(canvas, cv2.RETR_TREE, cv2.CHAIN_APPROX_SIMPLE)
    paths = []
    for contour in contours:
        if abs(cv2.contourArea(contour)) < 3:
            continue
        points = cv2.approxPolyDP(contour, 1.0, True).reshape(-1, 2).astype(float)
        # Round the small raster steps with short quadratic joins. Straight
        # segments and corners remain within two pixels of the source contour.
        before = points * 0.6 + np.roll(points, 1, axis=0) * 0.4
        after = points * 0.6 + np.roll(points, -1, axis=0) * 0.4
        def xy(point):
            return f"{point[0]:.1f},{point[1]:.1f}"
        path = f"M{xy(before[0])}"
        for index, point in enumerate(points):
            if index:
                path += f" L{xy(before[index])}"
            path += f" Q{xy(point)} {xy(after[index])}"
        paths.append(path + " Z")
    return " ".join(paths)


def main():
    image = np.asarray(Image.open(OUTPUT / "reference.png").convert("RGB"))
    height, width = image.shape[:2]
    icons = [
        ("flame", "#FF5000", 0, 0, "warm"),
        ("deadlift", "#009BFF", 0, 1, "blue"),
        ("flag", "#00C91B", 0, 2, "green"),
        ("calendar", "#333333", 1, 0, "dark"),
        ("bed", "#8E8E93", 1, 1, "gray"),
        ("bolt", "#00C400", 1, 2, "green"),
    ]
    for name, color, row, column, kind in icons:
        cell = image[row * height // 3:(row + 1) * height // 3,
                     column * width // 3:(column + 1) * width // 3].astype(int)
        r, g, b = cell[:, :, 0], cell[:, :, 1], cell[:, :, 2]
        masks = {
            "warm": (r > 180) & (g < 160) & (b < 80),
            "blue": (b > 150) & (r < 80) & (g > 70),
            "green": (g > 100) & (r < 80) & (b < 100),
            "dark": cell.max(axis=2) < 150,
            "gray": (cell.max(axis=2) < 200) & (cell.max(axis=2) - cell.min(axis=2) < 30),
        }
        path = trace(masks[kind])
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">\n'
               f'  <path fill="{color}" fill-rule="evenodd" d="{path}"/>\n</svg>\n')
        (OUTPUT / f"{name}.svg").write_text(svg)
        vector = ET.Element("vector", {f"{{{ANDROID}}}{key}": value for key, value in {
            "width": "24dp", "height": "24dp", "viewportWidth": "256", "viewportHeight": "256",
        }.items()})
        ET.SubElement(vector, "path", {f"{{{ANDROID}}}{key}": value for key, value in {
            "fillColor": color, "fillType": "evenOdd", "pathData": path,
        }.items()})
        ET.indent(vector, space="    ")
        (DRAWABLES / f"ic_training_{name}.xml").write_text(ET.tostring(vector, encoding="unicode") + "\n")
        print(f"Traced {name}")


if __name__ == "__main__":
    main()
