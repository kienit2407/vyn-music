#!/usr/bin/env python3
"""Offline integrity check for the phase-0 register. Not native/device QA."""
import hashlib
import json
import plistlib
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET


BASE = "c4d2b3235a829e02ae1ecddc76b78ca999632435"
TAG_OBJECT = "bc20cd0610f08daf9a6f59f25c7d9cdf4259868a"
PLAN_SHA = "d8e6c3dc78cc74e6877dc272c634062c7cf02a6896a30f9a2e624cc34da9cf08"
DOC = Path(__file__).resolve().parent
ROOT = DOC.parent.parent


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def stable(path):
    return git("show", BASE + ":" + path).decode()


def variants(file, enum):
    lines = stable(file).splitlines()
    i = next(i for i, s in enumerate(lines) if re.search(r"\benum " + enum + r"\s*\{", s))
    j = next(k for k in range(i + 1, len(lines)) if lines[k].startswith("}"))
    return [(k + 1, m[1]) for k in range(i + 1, j)
            if (m := re.match(r"^    ([A-Z]\w*)\s*(?:,|\{|\(|$)", lines[k]))]


def check(label, ok):
    if not ok:
        raise SystemExit("FAIL: " + label)
    print("PASS: " + label)


def main():
    check("annotated tag and peeled stable commit",
          git("rev-parse", "v1.0.3").decode().strip() == TAG_OBJECT
          and git("rev-parse", "v1.0.3^{commit}").decode().strip() == BASE)
    git("merge-base", "--is-ancestor", BASE, "HEAD")
    expected = {"MIGRATION_PLAN", "FEATURE_PARITY", "UPSTREAM_PARITY", "ICON_INVENTORY",
                "MOTION_SPEC", "RESPONSIVE_SPEC", "BRIDGE_CONTRACT", "QA_REPORT"}
    check("eight required docs exist", expected <= {p.stem for p in DOC.glob("*.md")})
    plan = (DOC / "MIGRATION_PLAN.md").read_bytes()
    check("verbatim approved 69,314-byte plan",
          len(plan) == 69314 and hashlib.sha256(plan).hexdigest() == PLAN_SHA)
    feature = (DOC / "FEATURE_PARITY.md").read_text()
    bridge = (DOC / "BRIDGE_CONTRACT.md").read_text()
    icons = (DOC / "ICON_INVENTORY.md").read_text()
    specs = {"src/ui/mod.rs": {"Page": 13, "LibTab": 9, "NpTab": 5, "Dialog": 12, "Action": 71},
             "src/ui/actions.rs": {"DeviceAction": 5}, "src/ui/pages.rs": {"SettingsTab": 19}}
    for path, entries in specs.items():
        for enum, n in entries.items():
            vals = variants(path, enum)
            check(f"{enum}: {n} unique declarations individually anchored",
                  len({s for _, s in vals}) == n and all(
                      f"`{enum}::{s}` | `{path}:{line}`" in feature for line, s in vals))
    for name, n in [("Req", 78), ("Resp", 79)]:
        vals = variants("src/backend.rs", name)
        check(f"{name}: {n} declared adapter candidates anchored",
              len(vals) == n and all(f"`{s}` (L{line})" in bridge for line, s in vals))
    details = variants("src/ui/mobile/device_library.rs", "Detail")
    check("7 device library detail kinds", [s for _, s in details] ==
          ["Playlist", "LegacyImports", "Album", "Artist", "Recap", "Cached", "Recognized"])
    for file, pattern, count in [
            ("src/theme.rs", r"^    pub const ([A-Z_0-9]+): char", 55),
            ("src/ui/pages.rs", r"^    pub const ([A-Z_0-9]+): &str", 10)]:
        items = [(n, m[1]) for n, line in enumerate(stable(file).splitlines(), 1)
                 if (m := re.match(pattern, line))]
        check(f"{count} icon declarations in {file}", len(items) == count and all(
              f"`{file}:{n}` | `{key}`" in icons for n, key in items))
    tracked = git("ls-tree", "-r", "--name-only", BASE).decode().splitlines()
    presets = [p for p in tracked if p.startswith("assets/themes/presets/") and p.endswith(".json")]
    check("30 valid JSON theme files named in inventory", len(presets) == 30 and all(
        isinstance(json.loads(stable(p)), dict) and f"`{Path(p).stem}`" in icons for p in presets))
    families = {Path(p).name.split("-")[0] for p in tracked
                if p.startswith("assets/fonts/") and p.endswith(".ttf") and "-" in Path(p).name}
    check("5 text-font families distinct from icon font", families ==
          {"DMSans", "Figtree", "GoogleSansFlex", "InstrumentSans", "Inter"})
    manifest = ET.fromstring(stable("mobile/AndroidManifest.xml"))
    ns = "{http://schemas.android.com/apk/res/android}"
    aliases = [a.get(ns + "name") for a in manifest.findall(".//activity-alias")]
    api = manifest.find("uses-sdk")
    check("Android package, API 26/36 and 14 aliases", manifest.get("package") ==
          "dev.ytmrs.mobile" and manifest.get(ns + "versionCode") == "10003"
          and api.get(ns + "minSdkVersion") == "26" and api.get(ns + "targetSdkVersion") == "36"
          and len(set(aliases)) == 14 and all(f"`{s}`" in icons for s in aliases))
    plist = plistlib.loads(stable("mobile/Info.plist").encode())
    alternates = plist["CFBundleIcons"]["CFBundleAlternateIcons"]
    check("iOS 17.0, 1.0.3/100.3 and 13 alternates + primary", plist["MinimumOSVersion"] ==
          "17.0" and plist["CFBundleShortVersionString"] == "1.0.3" and
          plist["CFBundleVersion"] == "100.3" and plist["CFBundleIdentifier"] ==
          "dev.ytm-rs.mobile-prototype" and len(alternates) == 13 and
          all(f"`{s}`" in icons for s in alternates))
    check("no tracked media extensions in pinned tag; file names only", not any(
        Path(p).suffix.lower() in {".mp3", ".m4a", ".aac", ".opus", ".ogg", ".wav",
                                  ".flac", ".mp4", ".m4v", ".mov", ".webm"} for p in tracked))
    check("ownership / visual gates documented", all(v in bridge for v in
          ["shutdown", "generation", "revision", "4–10 Hz", "frontend-design", "impeccable"]))
    print("Source/docs assertions only; no runtime, frame, audio or build pass implied.")


if __name__ == "__main__":
    main()
