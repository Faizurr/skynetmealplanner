#!/usr/bin/env python3
"""Generates a random abstract app icon and a matching SwiftUI palette.

Usage: python3 Scripts/make_icon.py [--seed N]

Writes:
  EmberKoi/Assets.xcassets/AppIcon.appiconset/AppIcon.png  (1024², opaque; watchOS masks it to a circle)
  EmberKoi/Assets.xcassets/Emblem.imageset/Emblem.png      (256², used in-app)
  EmberKoi/Assets.xcassets/AccentColor.colorset/Contents.json
  EmberKoi/Design/Palette.swift
Requires Pillow and NumPy.
"""
import argparse
import colorsys
import json
import os
import secrets

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "EmberKoi", "Assets.xcassets")
SIZE = 1024


def hsv(h, s, v):
    return tuple(colorsys.hsv_to_rgb(h % 1.0, max(0, min(1, s)), max(0, min(1, v))))


def render(seed: int) -> tuple[Image.Image, dict]:
    rng = np.random.default_rng(seed)
    base = rng.random()
    spread = rng.uniform(0.06, 0.16) * rng.choice([-1, 1])

    accent = hsv(base, rng.uniform(0.68, 0.82), 1.0)
    accent2 = hsv(base + spread, rng.uniform(0.5, 0.7), 1.0)
    deep_top = hsv(base + 0.5 + rng.uniform(-0.08, 0.08), 0.55, 0.16)
    deep_bottom = hsv(base - spread, 0.75, 0.05)

    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / SIZE

    # Background: diagonal two-tone wash with a vignette.
    t = np.clip(x * 0.35 + y * 0.65, 0, 1)[..., None]
    img = np.array(deep_top) * (1 - t) + np.array(deep_bottom) * t
    vignette = np.clip(1.15 - np.hypot(x - 0.5, y - 0.5) * 1.1, 0, 1)[..., None]
    img *= vignette

    # Glowing liquid blobs orbiting the centre (metaballs).
    field = np.zeros((SIZE, SIZE), np.float32)
    weights = np.zeros((SIZE, SIZE), np.float32)
    blob_color = np.zeros((SIZE, SIZE, 3), np.float32)
    count = int(rng.integers(3, 6))
    angle0 = rng.random() * 2 * np.pi
    palette_stops = [accent, accent2, hsv(base + spread * 2, 0.45, 1.0)]
    for i in range(count):
        a = angle0 + i * 2 * np.pi / count + rng.uniform(-0.35, 0.35)
        r = rng.uniform(0.16, 0.25)
        cx, cy = 0.5 + np.cos(a) * r, 0.5 + np.sin(a) * r
        radius = rng.uniform(0.10, 0.145) * (1.25 if i == 0 else 1.0)
        contribution = radius ** 2 / ((x - cx) ** 2 + (y - cy) ** 2 + 1e-5)
        field += contribution
        w = contribution ** 4                      # sharp colour regions per blob
        weights += w
        blob_color += w[..., None] * np.array(palette_stops[i % len(palette_stops)])
    blob_color /= np.maximum(weights[..., None], 1e-12)

    body = np.clip((field - 1.0) / 0.05, 0, 1)[..., None]           # crisp metaball edge
    depth = np.clip((field - 1.0) / 2.5, 0, 1)[..., None]           # 0 at rim, 1 deep inside
    shaded = blob_color * (0.78 + 0.3 * depth)
    glow = (np.clip(field, 0, 1) ** 6)[..., None] * 0.45            # tight halo

    # Specular sheen along the upper-left of each shape.
    gy, gx = np.gradient(field)
    sheen = np.clip(-(gx + gy) * 40, 0, 1)[..., None] * body * np.clip(1 - depth * 5, 0, 1) * 0.5

    img = img * (1 - body) + shaded * body
    img += blob_color * glow * (1 - body)
    img += sheen

    grain = rng.normal(0, 0.012, (SIZE, SIZE, 1)).astype(np.float32)
    img = np.clip(img + grain, 0, 1)

    icon = Image.fromarray((img * 255).astype(np.uint8), "RGB").filter(ImageFilter.SMOOTH)
    palette = {"accent": accent, "accent2": accent2, "deep": deep_bottom, "seed": seed}
    return icon, palette


def write_json(path, payload):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(payload, f, indent=2)
        f.write("\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seed", type=int, default=secrets.randbits(31))
    args = parser.parse_args()

    icon, palette = render(args.seed)

    appicon_dir = os.path.join(ASSETS, "AppIcon.appiconset")
    os.makedirs(appicon_dir, exist_ok=True)
    icon.save(os.path.join(appicon_dir, "AppIcon.png"), optimize=True)
    write_json(os.path.join(appicon_dir, "Contents.json"), {
        "images": [{"filename": "AppIcon.png", "idiom": "universal", "platform": "watchos", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    })

    emblem_dir = os.path.join(ASSETS, "Emblem.imageset")
    os.makedirs(emblem_dir, exist_ok=True)
    icon.resize((256, 256), Image.LANCZOS).save(os.path.join(emblem_dir, "Emblem.png"), optimize=True)
    write_json(os.path.join(emblem_dir, "Contents.json"), {
        "images": [{"filename": "Emblem.png", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
    })

    # iPhone carrier app: same icon and emblem.
    phone_assets = os.path.join(ROOT, "Phone", "Assets.xcassets")
    phone_icon_dir = os.path.join(phone_assets, "AppIcon.appiconset")
    os.makedirs(phone_icon_dir, exist_ok=True)
    icon.save(os.path.join(phone_icon_dir, "AppIcon.png"), optimize=True)
    write_json(os.path.join(phone_icon_dir, "Contents.json"), {
        "images": [{"filename": "AppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    })
    phone_emblem_dir = os.path.join(phone_assets, "Emblem.imageset")
    os.makedirs(phone_emblem_dir, exist_ok=True)
    icon.resize((256, 256), Image.LANCZOS).save(os.path.join(phone_emblem_dir, "Emblem.png"), optimize=True)
    write_json(os.path.join(phone_emblem_dir, "Contents.json"), {
        "images": [{"filename": "Emblem.png", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
    })
    write_json(os.path.join(phone_assets, "Contents.json"), {"info": {"author": "xcode", "version": 1}})

    r, g, b = palette["accent"]
    write_json(os.path.join(ASSETS, "AccentColor.colorset", "Contents.json"), {
        "colors": [{"idiom": "universal", "color": {"color-space": "srgb", "components": {
            "red": f"{r:.3f}", "green": f"{g:.3f}", "blue": f"{b:.3f}", "alpha": "1.000"}}}],
        "info": {"author": "xcode", "version": 1},
    })
    write_json(os.path.join(ASSETS, "Contents.json"), {"info": {"author": "xcode", "version": 1}})

    def swift_color(c):
        return f"Color(red: {c[0]:.3f}, green: {c[1]:.3f}, blue: {c[2]:.3f})"

    with open(os.path.join(ROOT, "EmberKoi", "Design", "Palette.swift"), "w") as f:
        f.write(f"""// Generated by Scripts/make_icon.py (seed {args.seed}). Do not edit; re-run the script.
import SwiftUI

nonisolated enum Palette {{
    static let accent = {swift_color(palette["accent"])}
    static let accent2 = {swift_color(palette["accent2"])}
    static let deep = {swift_color(palette["deep"])}
}}
""")
    print(f"icon + palette generated (seed {args.seed})")


if __name__ == "__main__":
    main()
