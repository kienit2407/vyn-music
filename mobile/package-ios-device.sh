#!/bin/bash
# Package a device build using an existing development profile and identity.
# Does not create/download a profile, change signing settings, or install an app.
set -euo pipefail
if [ "$#" -ne 3 ]; then
    echo "Usage: $0 /path/to/profile.mobileprovision DEVELOPMENT_CERT_SHA1 DEVICE_UDID" >&2
    exit 2
fi
profile="$1"
identity="$(printf '%s' "$2" | tr '[:lower:]' '[:upper:]')"
device="$3"
[[ -f "$profile" && "$identity" =~ ^[0-9A-F]{40}$ && -n "$device" ]] || { echo "Invalid required argument(s)" >&2; exit 2; }
mobile_dir="$(cd "$(dirname "$0")" && pwd)"
bundle_id="dev.ytm-rs.mobile-prototype"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$mobile_dir/target}"
export IPHONEOS_DEPLOYMENT_TARGET=17.0
# Refuse unless a locally available valid Apple Development identity is explicitly supplied.
security find-identity -v -p codesigning | grep -F "$identity " | grep -F 'Apple Development:' >/dev/null || { echo "No valid matching Apple Development signing identity." >&2; exit 1; }
rustup target list --installed | grep -x aarch64-apple-ios >/dev/null || { echo "Missing Rust device target. Install only after authorization: rustup target add aarch64-apple-ios" >&2; exit 1; }
xcrun --sdk iphoneos --show-sdk-path >/dev/null
mkdir -p "$CARGO_TARGET_DIR"
work="$(mktemp -d "$CARGO_TARGET_DIR/ios-device.XXXXXXXX")"
app="$work/YT Music.app"
mkdir "$app"
security cms -D -i "$profile" > "$work/profile.plist"
python3 -I - "$work/profile.plist" "$mobile_dir/Info.plist" "$bundle_id" "$identity" "$device" "$work/entitlements.plist" <<'PY'
import datetime, fnmatch, hashlib, plistlib, sys
profile, info, bundle, identity, device, output = sys.argv[1:]
with open(profile, "rb") as f: p = plistlib.load(f)
with open(info, "rb") as f: i = plistlib.load(f)
ent = p.get("Entitlements", {})
application_identifier = ent.get("application-identifier", "")
prefix, _, pattern = application_identifier.partition(".")
team = ent.get("com.apple.developer.team-identifier")
assert i.get("CFBundleIdentifier") == bundle, "Bundle ID changed"
assert p.get("ExpirationDate", datetime.datetime.min) > datetime.datetime.utcnow(), "Expired profile"
assert "iOS" in p.get("Platform", []), "Not an iOS profile"
assert team and team in p.get("TeamIdentifier", []), "Missing or inconsistent team"
assert prefix in p.get("ApplicationIdentifierPrefix", []), "Invalid application identifier prefix"
assert fnmatch.fnmatchcase(bundle, pattern), "Profile does not allow this bundle ID"
assert device.lower() in [d.lower() for d in p.get("ProvisionedDevices", [])], "Profile does not include selected device"
assert ent.get("get-task-allow") is True, "Not a development profile"
assert identity in {hashlib.sha1(c).hexdigest().upper() for c in p.get("DeveloperCertificates", [])}, "Certificate not authorized by this profile"
# Request only the standard development entitlements needed by this app.
with open(output, "wb") as f:
    plistlib.dump({"application-identifier": f"{prefix}.{bundle}",
        "com.apple.developer.team-identifier": team, "get-task-allow": True}, f)
PY
# Keep dependencies locked to the committed mobile lockfile. Set CARGO_NET_OFFLINE=true to use cached crates only.
cargo build --locked --manifest-path "$mobile_dir/Cargo.toml" --target aarch64-apple-ios
cp "$CARGO_TARGET_DIR/aarch64-apple-ios/debug/ytm-mobile" "$app/ytm-mobile"
# Confirm it is a device executable, not the arm64 IOSSimulator variant.
otool -l "$app/ytm-mobile" | awk '/LC_BUILD_VERSION/{s=1} s&&/platform/{if ($NF=="2" || $NF=="IOS" || $NF=="ios") ok=1;s=0} END{exit !ok}'
cp "$mobile_dir/Info.plist" "$app/Info.plist"
YTM_IOS_PLATFORM=iphoneos python3 "$mobile_dir/icon-assets.py" ios "$app"
cp "$mobile_dir/assets/launch-mark.png" "$app/LaunchMark.png"
xcrun --sdk iphoneos ibtool --compile "$app/LaunchScreen.storyboardc" \
    --target-device iphone --target-device ipad --minimum-deployment-target "$IPHONEOS_DEPLOYMENT_TARGET" \
    "$mobile_dir/ios/LaunchScreen.storyboard"
cp "$profile" "$app/embedded.mobileprovision"
if [ -n "${VYN_GOOGLE_FRAMEWORK:-}" ]; then
    python3 "$mobile_dir/google-auth/ios/embed-framework.py" "$app" "$VYN_GOOGLE_FRAMEWORK" --sign "$identity"
fi
codesign --force --sign "$identity" --entitlements "$work/entitlements.plist" --generate-entitlement-der "$app"
codesign --verify --deep --strict --verbose=2 "$app"
printf 'Device .app built and signature verified: %s\n' "$app"
printf 'Install explicitly on your authorized device: xcrun devicectl device install app --device <UDID> <APP_PATH>\n'
