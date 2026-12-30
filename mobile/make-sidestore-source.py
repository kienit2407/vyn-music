#!/usr/bin/env python3
"""Generate a SideStore/AltStore Classic source from a verified release IPA.

Run only in the release workflow after the two platform artifacts have passed
validation. No placeholder URLs, private identifiers, or network requests.
"""
import argparse
import datetime
import hashlib
import json
import plistlib
import re
from pathlib import Path
import zipfile

REPO = "kienit2407/vyn-music"
IPA_NAME = "Vyn-iOS-unsigned.ipa"
FEED_NAME = "vyn-sidestore.json"
BUNDLE = "dev.ytm-rs.mobile-prototype"
WEBSITE = "https://kienit2407.github.io/vyn-music/"


def file_hash(path: Path) -> str:
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def source_for(ipa: Path, tag: str, sums: Path) -> dict:
    if not re.fullmatch(r"v(0|[1-9][0-9]*)[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*)", tag):
        raise ValueError("Expected a stable vMAJOR.MINOR.PATCH release tag")
    if ipa.name != IPA_NAME or ipa.stat().st_size <= 0:
        raise ValueError("Expected the verified unsigned Vyn IPA")
    digest = file_hash(ipa)
    matches = [
        line for line in sums.read_text(encoding="ascii").splitlines()
        if line.split(maxsplit=1)[-1:] == [IPA_NAME]
    ]
    if matches != [f"{digest}  {IPA_NAME}"]:
        raise ValueError("IPA checksum does not match release SHA256SUMS.txt")
    with zipfile.ZipFile(ipa) as z:
        names = z.namelist()
        if len(names) != len(set(names)) or z.testzip() is not None:
            raise ValueError("Invalid IPA archive")
        if not all(n == "Payload/" or n.startswith("Payload/Vyn.app/") for n in names):
            raise ValueError("Unexpected archive entries")
        if any(
            name.rsplit("/", 1)[-1] == "embedded.mobileprovision"
            or "_CodeSignature" in name.split("/")
            or "Frameworks" in name.split("/")
            for name in names
        ):
            raise ValueError("Unexpected private signing/SDK content")
        info = plistlib.loads(z.read("Payload/Vyn.app/Info.plist"))
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    minimum = info["MinimumOSVersion"]
    if (
        info["CFBundleIdentifier"] != BUNDLE
        or info["CFBundleExecutable"] != "ytm-mobile"
        or info["CFBundlePackageType"] != "APPL"
        or version != tag[1:]
        or not all(isinstance(x, str) for x in (version, build, minimum))
        or not re.fullmatch(r"[0-9]+(?:[.][0-9]+){0,2}", build)
        or not re.fullmatch(r"[0-9]+(?:[.][0-9]+){0,2}", minimum)
        or any(k.startswith("GID") for k in info)
    ):
        raise ValueError("Release tag and IPA metadata do not agree")
    privacy = {
        k: v for k, v in info.items() if k.endswith("UsageDescription")
    }
    if not all(isinstance(v, str) and v.strip() for v in privacy.values()):
        raise ValueError("Invalid privacy usage descriptions")
    date = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")
    icon = f"https://raw.githubusercontent.com/{REPO}/{tag}/mobile/assets/vyn.png"
    version_entry = {
        "version": version,
        "buildVersion": build,
        "date": date,
        "localizedDescription": "Vyn public mobile sideload release. See release notes for build and installation details.",
        "downloadURL": f"https://github.com/{REPO}/releases/download/{tag}/{IPA_NAME}",
        "size": ipa.stat().st_size,
        "sha256": digest,
        "minOSVersion": minimum,
    }
    return {
        "name": "Vyn",
        "subtitle": "Native music player",
        "description": "Official Vyn releases for SideStore and AltStore Classic.",
        "website": WEBSITE,
        "iconURL": icon,
        "tintColor": "#8A73D7",
        "apps": [{
            "name": "Vyn",
            "bundleIdentifier": BUNDLE,
            "developerName": "Vyn Music",
            "subtitle": "Music, in your element.",
            "localizedDescription": "Native music player with local audio import, timed lyrics, queues and themes. Public sideload builds do not configure Google sign-in.",
            "iconURL": icon,
            "tintColor": "#8A73D7",
            "category": "entertainment",
            "versions": [version_entry],
            "appPermissions": {"entitlements": [], "privacy": privacy},
        }],
        "news": [],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("tag")
    parser.add_argument("sums", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.name != FEED_NAME:
        raise ValueError(f"Expected output filename {FEED_NAME}")
    feed = source_for(args.ipa, args.tag, args.sums)
    with args.output.open("x", encoding="utf-8") as f:
        json.dump(feed, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print("SideStore source built from verified IPA metadata and SHA-256")


if __name__ == "__main__":
    main()
