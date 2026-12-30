"""Stage the mobile brand and the original desktop icon variants, without editing source art."""
import json
import os
import pathlib
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile

MOBILE = pathlib.Path(__file__).resolve().parent
ROOT = MOBILE.parent
IDS = "classic official smilering gear wave vinyl lyrics duet kawarp fluent".split()
RETRO_IDS = ["retro_disc", "retro_tape", "retro_meter"]
IDS += RETRO_IDS
mode, destination = sys.argv[1:]
destination = pathlib.Path(destination)
def extract_png(path):
    ico = path.read_bytes()
    count = struct.unpack_from("<H", ico, 4)[0]
    entries = [struct.unpack_from("<BBBBHHII", ico, 6 + i*16) for i in range(count)]
    width, _, _, _, _, _, length, offset = max(entries, key=lambda e: e[0] or 256)
    png = ico[offset:offset+length]
    assert png.startswith(b"\x89PNG\r\n\x1a\n"), path
    return png

primary = MOBILE / "assets/vyn.png"
assert primary.read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
if mode == "android":
    dst = destination / "mipmap"
    dst.mkdir(parents=True, exist_ok=True)
    adaptive = destination / "mipmap-anydpi-v26"
    adaptive.mkdir(parents=True, exist_ok=True)
    foregrounds = destination / "drawable-nodpi"
    foregrounds.mkdir(parents=True, exist_ok=True)
    values = destination / "values"
    values.mkdir(parents=True, exist_ok=True)
    backgrounds = dict(zip(RETRO_IDS, ["#301D24", "#342E25", "#6F4931"]))
    (values / "vyn_retro_icon_colors.xml").write_text(
        "<resources>" + "".join(
            f'<color name="ic_{id}_bg">{color}</color>' for id, color in backgrounds.items()
        ) + "</resources>")
    shutil.copyfile(primary, dst / "ic_launcher.png")
    for id in IDS:
        if id in RETRO_IDS:
            shutil.copyfile(MOBILE / f"assets/{id}.png", dst / f"ic_{id}.png")
            shutil.copyfile(MOBILE / f"assets/{id}_android.png", foregrounds / f"ic_{id}_fg.png")
            (adaptive / f"ic_{id}.xml").write_text(
                '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">'
                f'<background android:drawable="@color/ic_{id}_bg"/>'
                f'<foreground android:drawable="@drawable/ic_{id}_fg"/>'
                '</adaptive-icon>')
        else:
            source = ROOT / "assets/icon" / ("icon.ico" if id == "classic" else f"variants/{id}.ico")
            (dst / f"ic_{id}.png").write_bytes(extract_png(source))
elif mode == "ios":
    # Prefer Apple's compiled icon catalog for alternate Home Screen icons.
    # Use actool's own plist output so the OS lookup names match the catalog.
    destination.mkdir(parents=True, exist_ok=True)
    info = destination / "Info.plist"
    bundle = plistlib.loads(info.read_bytes())
    platform = os.environ.get("YTM_IOS_PLATFORM")
    if not platform:
        platform = "iphoneos" if "iphoneos" in os.environ.get("SDKROOT", "").lower() else "iphonesimulator"
    assert platform in ("iphoneos", "iphonesimulator")
    with tempfile.TemporaryDirectory(prefix="vyn-icons-") as scratch:
        stage = pathlib.Path(scratch)
        catalog = stage / "Icons.xcassets"
        catalog.mkdir()
        metadata = {"author": "xcode", "version": 1}
        (catalog / "Contents.json").write_text(json.dumps({"info": metadata}))
        for id in ["AppIcon"] + IDS:
            icon = catalog / (id + ".appiconset")
            icon.mkdir()
            if id == "AppIcon":
                source = primary
            elif id in RETRO_IDS:
                source = MOBILE / f"assets/{id}.png"
            else:
                ico = ROOT / "assets/icon" / ("icon.ico" if id == "classic" else f"variants/{id}.ico")
                source = stage / (id + ".png")
                source.write_bytes(extract_png(ico))
            subprocess.run(["sips", "-z", "1024", "1024", str(source),
                            "--out", str(icon / "icon.png")],
                           check=True, stdout=subprocess.DEVNULL)
            (icon / "Contents.json").write_text(json.dumps({
                "images": [{"filename": "icon.png", "idiom": "universal",
                            "platform": "ios", "size": "1024x1024"}],
                "info": metadata,
            }))
        compiled = stage / "compiled"
        compiled.mkdir()
        partial = stage / "partial.plist"
        command = ["xcrun", "--sdk", platform, "actool", "--compile", str(compiled),
                   "--platform", platform, "--minimum-deployment-target", "17.0",
                   "--target-device", "iphone", "--target-device", "ipad",
                   "--app-icon", "AppIcon", "--output-partial-info-plist", str(partial)]
        for id in IDS:
            command += ["--alternate-app-icon", id]
        subprocess.run(command + [str(catalog)], check=True)
        generated = plistlib.loads(partial.read_bytes())
        for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
            icons = generated[key]
            assert set(icons["CFBundleAlternateIcons"]) == set(IDS)
            assert all(icons["CFBundleAlternateIcons"][id]["CFBundleIconName"] == id
                       for id in IDS)
            bundle[key] = icons
        assert (compiled / "Assets.car").stat().st_size > 0
        for asset in compiled.iterdir():
            shutil.copyfile(asset, destination / asset.name)
        info.write_bytes(plistlib.dumps(bundle, sort_keys=False))
else:
    raise ValueError(mode)
