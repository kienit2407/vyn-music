#!/bin/bash
set -euo pipefail

mobile_dir="$(cd "$(dirname "$0")" && pwd)"
device="${YTM_SIMULATOR_DEVICE:-booted}"
bundle_id="dev.ytm-rs.mobile-prototype"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$mobile_dir/target}"
export IPHONEOS_DEPLOYMENT_TARGET=17.0

cargo build --locked --manifest-path "$mobile_dir/Cargo.toml" --target aarch64-apple-ios-sim

mkdir -p "$CARGO_TARGET_DIR"
stage="$(mktemp -d "$CARGO_TARGET_DIR/ios-app.XXXXXXXX")"
app="$stage/YT Music.app"
mkdir "$app"
cp "$CARGO_TARGET_DIR/aarch64-apple-ios-sim/debug/ytm-mobile" "$app/ytm-mobile"
cp "$mobile_dir/Info.plist" "$app/Info.plist"
python3 "$mobile_dir/icon-assets.py" ios "$app"
cp "$mobile_dir/assets/launch-mark.png" "$app/LaunchMark.png"
xcrun --sdk iphonesimulator ibtool --compile "$app/LaunchScreen.storyboardc" \
    --target-device iphone --target-device ipad --minimum-deployment-target "$IPHONEOS_DEPLOYMENT_TARGET" \
    "$mobile_dir/ios/LaunchScreen.storyboard"
if [ -n "${VYN_GOOGLE_FRAMEWORK:-}" ]; then
    python3 "$mobile_dir/google-auth/ios/embed-framework.py" "$app" "$VYN_GOOGLE_FRAMEWORK" --sign -
fi
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
printf 'Simulator app: %s\n' "$app"
if [ "${VYN_PACKAGE_ONLY:-0}" = 1 ]; then exit 0; fi
xcrun simctl install "$device" "$app"
if [ "$#" -gt 0 ]; then
    python3 "$mobile_dir/import-library.py" --device "$device" "$@"
fi
xcrun simctl launch --terminate-running-process "$device" "$bundle_id"
