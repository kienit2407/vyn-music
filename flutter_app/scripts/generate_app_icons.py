#!/usr/bin/env python3
"""Generates Vyn Flutter launcher icon assets from the canonical source art.

Outputs (all derived from repo source art, no redrawn glyphs):
- flutter_app/assets/app_icons/<id>.png (128px UI previews)
- flutter_app/android/app/src/main/res/mipmap-<density>/ic_launcher_<id>.png
  for all 14 catalog IDs plus the primary ic_launcher.png
- flutter_app/ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png (primary)
- flutter_app/ios/Runner/Assets.xcassets/AppIcon-<id>.appiconset/*.png for the
  13 iOS alternate icons (`vyn` is primary).

Requires Pillow (`PIL`). Matches the canonical order in
`mobile/src/mobile_icon.rs` and `docs/migration/ICON_INVENTORY.md`.
"""

from pathlib import Path
import json
from PIL import Image

SCRIPT_DIR = Path(__file__).resolve().parent
FLUTTER = SCRIPT_DIR.parent
REPO = FLUTTER.parent
MOBILE_ASSETS = REPO / "mobile" / "assets"
ICON_DIR = REPO / "assets" / "icon"

IDS = [
    "vyn", "classic", "official", "smilering", "gear",
    "wave", "vinyl", "lyrics", "duet", "kawarp", "fluent",
    "retro_disc", "retro_tape", "retro_meter",
]
IOS_ALTERNATES = IDS[1:]
RETRO = {"retro_disc", "retro_tape", "retro_meter"}
ANDROID_DENSITIES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}


def load_source(icon_id: str) -> Image.Image:
    if icon_id == "vyn":
        path = MOBILE_ASSETS / "vyn.png"
    elif icon_id in RETRO:
        path = MOBILE_ASSETS / f"{icon_id}.png"
    elif icon_id == "classic":
        path = ICON_DIR / "icon.ico"
    else:
        path = ICON_DIR / "variants" / f"{icon_id}.ico"
    if not path.exists():
        raise SystemExit(f"Missing source art for {icon_id}: {path}")
    image = Image.open(path)
    # ICO files expose their largest embedded frame when decoded by Pillow.
    return image.convert("RGBA")


def save_resized(image: Image.Image, size: int, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    resized = image.resize((size, size), Image.Resampling.LANCZOS)
    if destination.suffix.lower() == ".png":
        resized.save(destination, format="PNG", optimize=True)
    else:
        resized.save(destination)


def generate_previews(sources: dict[str, Image.Image]) -> None:
    out = FLUTTER / "assets" / "app_icons"
    out.mkdir(parents=True, exist_ok=True)
    for icon_id in IDS:
        save_resized(sources[icon_id], 128, out / f"{icon_id}.png")


def generate_android(sources: dict[str, Image.Image]) -> None:
    res = FLUTTER / "android" / "app" / "src" / "main" / "res"
    for density, size in ANDROID_DENSITIES.items():
        folder = res / density
        folder.mkdir(parents=True, exist_ok=True)
        for icon_id in IDS:
            save_resized(sources[icon_id], size, folder / f"ic_launcher_{icon_id}.png")
        # Keep the base application icon in sync with the primary Vyn art.
        save_resized(sources["vyn"], size, folder / "ic_launcher.png")


def generate_ios(sources: dict[str, Image.Image]) -> None:
    assets = FLUTTER / "ios" / "Runner" / "Assets.xcassets"

    primary_dir = assets / "AppIcon.appiconset"
    contents_path = primary_dir / "Contents.json"
    contents = json.loads(contents_path.read_text())
    for entry in contents.get("images", []):
        filename = entry.get("filename")
        if not filename:
            continue
        size = float(entry["size"].split("x")[0])
        scale = int(entry["scale"].rstrip("x"))
        pixels = int(round(size * scale))
        save_resized(sources["vyn"], pixels, primary_dir / filename)

    metadata = {"author": "xcode", "version": 1}
    for icon_id in IOS_ALTERNATES:
        icon_dir = assets / f"AppIcon-{icon_id}.appiconset"
        icon_dir.mkdir(parents=True, exist_ok=True)
        save_resized(sources[icon_id], 1024, icon_dir / "icon.png")
        icon_contents = {
            "images": [
                {
                    "filename": "icon.png",
                    "idiom": "universal",
                    "platform": "ios",
                    "size": "1024x1024",
                }
            ],
            "info": metadata,
        }
        (icon_dir / "Contents.json").write_text(
            json.dumps(icon_contents, indent=2) + "\n"
        )


def main() -> None:
    sources = {icon_id: load_source(icon_id) for icon_id in IDS}
    generate_previews(sources)
    generate_android(sources)
    generate_ios(sources)
    print(f"Generated Vyn icons for {len(IDS)} identities (1 primary + {len(IOS_ALTERNATES)} iOS alternates)")


if __name__ == "__main__":
    main()
