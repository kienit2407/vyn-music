#!/usr/bin/env python3
"""Stage one official SDK framework + public client configuration into an unsigned app."""
import argparse
import mmap
import os
import re
import plistlib
import shutil
import subprocess
from pathlib import Path

CLI = os.environ.get("VYN_GOOGLE_IOS_CLIENT_ID", "")
if not re.fullmatch(r"[0-9]+-[A-Za-z0-9_-]+\.apps\.googleusercontent\.com", CLI):
    raise SystemExit("Set VYN_GOOGLE_IOS_CLIENT_ID to your registered iOS OAuth client ID.")
SCHEME = ".".join(reversed(CLI.split(".")))
parser = argparse.ArgumentParser()
parser.add_argument("app", type=Path)
parser.add_argument("framework", type=Path)
parser.add_argument("--sign", required=True, help="Same signing identity used for parent app; '-' simulator")
args = parser.parse_args()
info = args.app / "Info.plist"
with info.open("rb") as f:
    plist = plistlib.load(f)
if plist.get("CFBundleIdentifier") != "dev.ytm-rs.mobile-prototype":
    raise SystemExit("OAuth is registered only for the original Vyn bundle ID.")
source = args.framework
if source.name != "VynGoogleIdentity.framework" or not (source / "VynGoogleIdentity").is_file():
    raise SystemExit("Supply the framework built by google-auth/ios/build-framework.sh.")
with (source / "Info.plist").open("rb") as f:
    if plistlib.load(f).get("CFBundleIdentifier") != "dev.ytm-rs.google-identity":
        raise SystemExit("Unexpected Google wrapper bundle; rebuild from current source.")

# A signed framework can still be stale or for the wrong Apple platform. Fail
# before copying it: matching the bundle ID alone does not validate the C ABI.
ABI = ("vyn_google_start_v4", "vyn_google_handle_url")
app_executable = args.app / plist["CFBundleExecutable"]
framework_executable = source / "VynGoogleIdentity"
def mach_platforms(executable):
    result = subprocess.run(["xcrun", "vtool", "-show-build", str(executable)],
                            check=True, capture_output=True, text=True)
    return set(re.findall(r"^\s*platform\s+(\S+)\s*$", result.stdout, re.MULTILINE))

app_platforms = mach_platforms(app_executable)
framework_platforms = mach_platforms(framework_executable)
if app_platforms not in ({"IOS"}, {"IOSSIMULATOR"}) or app_platforms != framework_platforms:
    raise SystemExit("Google framework platform mismatch; build for the app's iOS or iOS Simulator target.")
symbols = subprocess.run(["xcrun", "nm", "-gU", str(framework_executable)],
                         check=True, capture_output=True, text=True).stdout
exported = {line.split()[-1] for line in symbols.splitlines() if line.split()}
if not all("_" + name in exported for name in ABI):
    raise SystemExit("Stale Google framework: missing current wrapper ABI v4; rebuild the SDK framework.")
with app_executable.open("rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as binary:
    if not all(binary.find(name.encode() + b"\x00") >= 0 for name in ABI):
        raise SystemExit("Stale Vyn app executable: rebuild the app with the current Google wrapper ABI v4.")

dest = args.app / "Frameworks" / source.name
if dest.resolve() == source.resolve():
    raise SystemExit("Supply an external generated framework.")
if dest.exists():
    shutil.rmtree(dest)  # only generated staging framework, never app data
dest.parent.mkdir(exist_ok=True)
shutil.copytree(source, dest, symlinks=True)
subprocess.run(["codesign", "--force", "--sign", args.sign, str(dest)], check=True)
plist["GIDClientID"] = CLI
url_types = plist.setdefault("CFBundleURLTypes", [])
url_types[:] = [u for u in url_types if SCHEME not in u.get("CFBundleURLSchemes", [])]
url_types.append({"CFBundleURLName": "dev.ytm-rs.mobile-prototype.google", "CFBundleURLSchemes": [SCHEME]})
with info.open("wb") as f:
    plistlib.dump(plist, f, sort_keys=False)
# Caller signs parent app after embedding; existing vyn:// URL and all icons remain.
