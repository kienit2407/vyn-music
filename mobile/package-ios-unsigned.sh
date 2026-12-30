#!/usr/bin/env bash
set -euo pipefail
# Run from the root of the clean public source checkout. No credentials.
repo="$(pwd -P)"
mobile="$repo/mobile"
version="${VYN_RUST_TOOLCHAIN:-1.100.1}"
: "${RUNNER_TEMP:?Use an isolated build runner}"
: "${VYN_IOS_OUTPUT:?Set a new absolute output directory}"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$RUNNER_TEMP/vyn-ios-target}"
export IPHONEOS_DEPLOYMENT_TARGET=17.0
export CARGO_INCREMENTAL=0
unset VYN_GOOGLE_FRAMEWORK YTM_LASTFM_API_KEY YTM_LASTFM_API_SECRET
stage="$(mktemp -d "$RUNNER_TEMP/vyn-ipa.XXXXXXXX")"
app="$stage/Payload/Vyn.app"
mkdir -p "$app" "$VYN_IOS_OUTPUT"
archive="$VYN_IOS_OUTPUT/Vyn-iOS-unsigned.ipa"
[[ ! -e "$archive" ]]
rustup toolchain install "$version" --profile minimal --target aarch64-apple-ios
cargo +"$version" build --locked --release --manifest-path "$mobile/Cargo.toml" --target aarch64-apple-ios -j 2
cp "$CARGO_TARGET_DIR/aarch64-apple-ios/release/ytm-mobile" "$app/ytm-mobile"
chmod 0755 "$app/ytm-mobile"
cp "$mobile/Info.plist" "$app/Info.plist"
YTM_IOS_PLATFORM=iphoneos python3 "$mobile/icon-assets.py" ios "$app"
cp "$mobile/assets/launch-mark.png" "$app/LaunchMark.png"
xcrun --sdk iphoneos ibtool --compile "$app/LaunchScreen.storyboardc" --target-device iphone --target-device ipad --minimum-deployment-target 17.0 "$mobile/ios/LaunchScreen.storyboard"
# Some Apple linkers produce ad-hoc signatures. Strip a signature from this new copy only.
if codesign -d "$app/ytm-mobile" >/dev/null 2>&1; then
  codesign --remove-signature "$app/ytm-mobile"
fi
if codesign -d "$app/ytm-mobile" >/dev/null 2>&1; then
  echo 'Unexpected retained executable signature' >&2; exit 1
fi
[[ "$(xcrun lipo -archs "$app/ytm-mobile")" == arm64 ]]
python3 - "$app/ytm-mobile" <<'VERIFY_MACH'
import re, subprocess, sys
out = subprocess.check_output(['xcrun','vtool','-show-build',sys.argv[1]],text=True)
assert set(re.findall(r'^\s*platform\s+(\S+)\s*$',out,re.M)) == {'IOS'}
assert set(re.findall(r'^\s*minos\s+(\S+)\s*$',out,re.M)) == {'17.0'}
VERIFY_MACH
(cd "$stage" && zip -q -r -X "$archive" Payload)
python3 - "$archive" "$mobile/Info.plist" <<'VERIFY_IPA'
import plistlib, stat, sys, zipfile
from pathlib import PurePosixPath
with zipfile.ZipFile(sys.argv[1]) as z:
    assert z.testzip() is None
    names=z.namelist(); assert len(names)==len(set(names))
    assert all(n=='Payload/' or n.startswith('Payload/Vyn.app/') for n in names)
    forbidden={'_CodeSignature','embedded.mobileprovision','GoogleService-Info.plist','Frameworks','__MACOSX','.DS_Store'}
    assert all(not forbidden.intersection(PurePosixPath(n).parts) and '..' not in PurePosixPath(n).parts for n in names)
    assert not any(n.lower().endswith(('.p12','.mobileprovision','.mobiledevicepairing','.keystore','.mp3','.m4a','.opus','.wav','.flac')) for n in names)
    p='Payload/Vyn.app/'
    for required in ('ytm-mobile','Info.plist','Assets.car','LaunchMark.png'):
        assert p+required in names
    info=plistlib.loads(z.read(p+'Info.plist'))
    assert info['CFBundleExecutable']=='ytm-mobile' and info['CFBundlePackageType']=='APPL'
    assert info['CFBundleIdentifier']=='dev.ytm-rs.mobile-prototype'
    with open(sys.argv[2], 'rb') as f: expected=plistlib.load(f)
    assert info['CFBundleShortVersionString']==expected['CFBundleShortVersionString']
    assert info['CFBundleVersion']==expected['CFBundleVersion']
    print('iOS version:', info['CFBundleShortVersionString'], 'build:', info['CFBundleVersion'])
    assert info.get('MinimumOSVersion')=='17.0' and info.get('CADisableMinimumFrameDurationOnPhone') is True
    assert not any(k.startswith('GID') for k in info)
    assert all(s=='vyn' for row in info.get('CFBundleURLTypes',[]) for s in row.get('CFBundleURLSchemes',[]))
    mode=z.getinfo(p+'ytm-mobile').external_attr>>16
    assert stat.S_ISREG(mode) and mode & stat.S_IXUSR
    print('Unsigned IPA layout, metadata, file modes, no personal signing configuration: PASS')
VERIFY_IPA
shasum -a 256 "$archive"
