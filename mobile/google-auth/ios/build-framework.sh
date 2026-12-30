#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
sdk="${1:-iphonesimulator}"
case "$sdk" in iphonesimulator) destination='generic/platform=iOS Simulator';; iphoneos) destination='generic/platform=iOS';; *) echo "Expected iphonesimulator or iphoneos" >&2; exit 2;; esac
work="${VYN_GOOGLE_BUILD_DIR:-$here/../../target/google-auth-$sdk}"
mkdir -p "$work"; work="$(cd "$work" && pwd)"
cp "$here"/{Podfile,create_project.rb,VynGoogleIdentity.m} "$work/"
cd "$work"
ruby create_project.rb
COCOAPODS_DISABLE_STATS=true pod install --no-repo-update
xcodebuild -workspace VynGoogleIdentity.xcworkspace -scheme VynGoogleIdentity \
  -configuration Release -sdk "$sdk" -destination "$destination" -derivedDataPath "$work/derived" \
  -jobs 2 CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO build
echo "$work/derived/Build/Products/Release-$sdk/VynGoogleIdentity.framework"
